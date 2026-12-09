#!/usr/bin/env python3
"""lib/xml.lxl against the W3C / OASIS XML Conformance Test Suite (XMLTS).

    python3 lexell/tests/xmlsuite.py [--c] [--suite DIR] [-v]

The suite is not in the repository: --suite names an unpacked `xmlconf`
directory (from https://www.w3.org/XML/Test/xmlts20130923.tar.gz), else it is
downloaded into a temporary directory and removed afterwards.

A small Lexell checker built with compiler/out/lxlc (native, or C with --c)
runs under LXL_CHECK=1 on each XML 1.0 / Namespaces 1.0 test case:
- `not-wf` cases must return an error (no crash/panic/leak).
- `valid` cases with standalone/internal entities (`ENTITIES="none"` or internal
  only) must parse cleanly and re-parse after `writeDoc` (no crash/panic/leak).
- External-entity-dependent `valid` cases (`ENTITIES` requiring external DTDs
  and XML 1.1 / NS 1.1 cases) are counted separately as skipped since external
  entity resolution is intentionally disabled by default for XXE safety."""
import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import tarfile
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
LEXELL = os.path.dirname(HERE)
LXLC = os.environ.get('LXLC') or os.path.join(LEXELL, 'compiler', 'out', 'lxlc')
XMLTS_URL = 'https://www.w3.org/XML/Test/xmlts20130923.tar.gz'

CHECK = r'''
import "xml"
import "io"
import "os"

fn main() {
    let args = os.arguments()
    if len(args) < 1 { return }
    let mode = if len(args) >= 2 { args[1].clone() } else { "ns" }
    match io.read(&args[0]) {
        Ok(b) {
            var opts = xml.parseDefaults()
            if mode == "nons" { opts.namespaces = false }
            match xml.parseWith(&b, &opts) {
                Ok(doc) {
                    let out = xml.writeDoc(&doc, &xml.compact())
                    match xml.parseWith(&out, &opts) {
                        Ok(_) { println("ok") }
                        Err(e) { println("roundtrip fails: " + e.toStr()) }
                    }
                }
                Err(e) { println("error " + e.toStr()) }
            }
        }
        Err(_) { println("unreadable") }
    }
}
'''

SUBCAT_RE = re.compile(r'<!ENTITY\s+\S+\s+SYSTEM\s+["\']([^"\']+)["\']')
INC_RE = re.compile(r'&([A-Za-z0-9_.-]+);')


def iter_testcases(suite_dir):
    """Walk xmlconf.xml and its referenced sub-catalogs without resolving XXE."""
    root_cat = os.path.join(suite_dir, 'xmlconf.xml')
    if not os.path.exists(root_cat):
        raise FileNotFoundError(f'missing xmlconf.xml in {suite_dir}')

    raw = open(root_cat, 'r', encoding='utf-8', errors='replace').read()
    # Extract SYSTEM sub-catalog paths in order
    sub_paths = SUBCAT_RE.findall(raw)
    if not sub_paths:
        # Direct tests in xmlconf.xml
        sub_paths = ['xmlconf.xml']

    seen = set()
    for rel_cat in sub_paths:
        cat_path = os.path.normpath(os.path.join(suite_dir, rel_cat))
        if cat_path in seen or not os.path.exists(cat_path):
            continue
        seen.add(cat_path)
        cat_dir = os.path.dirname(cat_path)
        try:
            tree = ET.parse(cat_path)
        except ET.ParseError:
            # Strip any DTD wrapper if sub-catalog has entity refs
            txt = open(cat_path, 'r', encoding='utf-8', errors='replace').read()
            txt = re.sub(r'<!DOCTYPE[^\[>]*(\[[^\]]*\])?\s*>', '', txt, flags=re.S)
            txt = INC_RE.sub('', txt)
            try:
                tree = ET.fromstring(txt)
            except ET.ParseError:
                continue
        root = tree.getroot() if hasattr(tree, 'getroot') else tree
        yield from _walk_tests(root, cat_dir, '')


def _walk_tests(elem, base_dir, rec_default):
    rec = elem.attrib.get('RECOMMENDATION', rec_default)
    xml_base = elem.attrib.get('{http://www.w3.org/XML/1998/namespace}base', '')
    cur_dir = os.path.normpath(os.path.join(base_dir, xml_base)) if xml_base else base_dir
    if elem.tag == 'TEST':
        uri = elem.attrib.get('URI', '')
        if uri:
            yield {
                'id': elem.attrib.get('ID', uri),
                'type': elem.attrib.get('TYPE', ''),
                'entities': elem.attrib.get('ENTITIES', 'none'),
                'version': elem.attrib.get('VERSION', ''),
                'edition': elem.attrib.get('EDITION', ''),
                'rec': rec,
                'path': os.path.normpath(os.path.join(cur_dir, uri)),
            }
    for child in elem:
        yield from _walk_tests(child, cur_dir, rec)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--c', action='store_true', help='build through C, not native')
    ap.add_argument('--suite', help='an unpacked xmlconf directory')
    ap.add_argument('-v', action='store_true', help='list failures verbosely')
    a = ap.parse_args()

    tmp = tempfile.mkdtemp(prefix='xmlsuite-')
    try:
        suite = a.suite
        if not suite:
            tgz = os.path.join(tmp, 'xmlts.tar.gz')
            try:
                urllib.request.urlretrieve(XMLTS_URL, tgz)
            except Exception as exc:
                print(f'cannot fetch W3C XMLTS ({exc}); give --suite DIR')
                return 2
            with tarfile.open(tgz, 'r:gz') as tf:
                tf.extractall(tmp)
            suite = os.path.join(tmp, 'xmlconf')

        src = os.path.join(tmp, 'check.lxl')
        with open(src, 'w') as f:
            f.write(CHECK)
        exe = os.path.join(tmp, 'check')
        cmd = [LXLC, src, '-o', exe] + (['--c'] if a.c else ['--native'])
        r = subprocess.run(cmd, capture_output=True, text=True)
        if r.returncode != 0:
            print('build failed:', r.stdout, r.stderr)
            return 1

        env = dict(os.environ, LXL_CHECK='1')
        passed = 0
        skipped = 0
        crashes = []
        fails = []

        for tc in iter_testcases(suite):
            ttype = tc['type']
            rec = tc['rec']
            ver = tc['version']
            # Focus on XML 1.0 and Namespaces 1.0 valid / not-wf cases
            if '1.1' in ver or '1.1' in rec:
                skipped += 1
                continue
            if tc['edition'] and '5' not in tc['edition'].split():
                # Legacy XML 1.0 1st-4th edition test superseded by 5th Edition
                skipped += 1
                continue
            if ttype not in ('valid', 'not-wf'):
                skipped += 1
                continue
            if tc['entities'] != 'none':
                # External/parameter entity cases intentionally disabled by default (XXE safety)
                skipped += 1
                continue
            if not os.path.exists(tc['path']):
                skipped += 1
                continue

            mode = 'ns' if 'NS' in rec else 'nons'
            r = subprocess.run([exe, tc['path'], mode], capture_output=True, env=env, timeout=10)
            out = r.stdout.decode('utf-8', 'replace').strip()
            if r.returncode != 0:
                crashes.append((tc['id'], f'exit {r.returncode}: {r.stderr.decode("utf-8", "replace").strip()[:160]}'))
                continue
            if ttype == 'valid':
                if out == 'ok':
                    passed += 1
                else:
                    fails.append((tc['id'], f'expected ok, got: {out[:160]}'))
            else:
                if out.startswith('error '):
                    passed += 1
                else:
                    fails.append((tc['id'], f'expected error for not-wf, got: {out[:160]}'))

        if a.v:
            for tid, why in crashes:
                print(f'CRASH {tid}: {why}')
            for tid, why in fails[:50]:
                print(f'FAIL  {tid}: {why}')
        total = passed + len(fails) + len(crashes)
        print(f'{passed}/{total} passed, {len(fails)} failed, {len(crashes)} crashed, {skipped} skipped ({("C" if a.c else "native")})')
        return 1 if crashes or fails else 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == '__main__':
    sys.exit(main())
