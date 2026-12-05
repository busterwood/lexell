#!/usr/bin/env python3
"""The library's run tests as Windows x64 programs: build every lib/tests/run test with
`lxlc --target win64` and run it under Wine, comparing stdout, stderr and the exit status
with its directives, as win64check.py does for the conformance suite.

usage: run_win.py [-j N] [filters...]

A test that says `// needs: x` runs when that library is installed as a DLL where Wine's loader
looks for it (the prefix's system32, then `WINEPATH`) and is skipped when it is not; one that says
`// posix: <why>` is skipped always: it tests what Windows has no equivalent of (signals,
fork, POSIX mode strings, a POSIX path convention). Live tests (`_live` in the name, or `//
needs: live`) need a service and are not run here.
"""
import argparse
import glob
import os
import re
import sys
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(ROOT, 'lexell', 'tools'))
sys.path.insert(0, HERE)
import run as lxlrun  # noqa: E402
import win64check as w  # noqa: E402

# what the runtime loads by name, per `// needs:` tag (see native/rt_win.c)
DLLS = {
    'ssl': ('libssl-3-x64.dll', 'libssl-3.dll', 'libssl-1_1-x64.dll'),
    'crypto': ('libcrypto-3-x64.dll', 'libcrypto-3.dll', 'libcrypto-1_1-x64.dll'),
    'sqlite3': ('sqlite3.dll', 'winsqlite3.dll'),
    'z': ('zlib1.dll', 'zlib.dll'),
    'zstd': ('zstd.dll', 'libzstd.dll'),
}
# a tag that names a service rather than a library is skipped whatever is installed
SERVICES = {'live': 'a service', 'pq': 'a PostgreSQL server', 'odbc': 'an ODBC driver'}

POSIX = re.compile(r'^\s*//\s*posix:\s*(\S.*)$')
NEEDS = re.compile(r'^\s*//\s*needs:\s*(\S+)')


def wine_dirs():
    dirs = [os.path.expanduser('~/.wine/drive_c/windows/system32')]
    dirs += [d for d in os.environ.get('WINEPATH', '').split(';') if d]
    return dirs


def installed(names):
    return any(os.path.exists(os.path.join(d, n)) for d in wine_dirs() for n in names)


def needs_name(path):
    for line in open(path, encoding='utf-8'):
        m = NEEDS.match(line)
        if m:
            return m.group(1)
    return None


def posix_reason(path):
    for line in open(path, encoding='utf-8'):
        m = POSIX.match(line)
        if m:
            return m.group(1).strip()
    return None


def tests(root):
    out = []
    for pattern in ('lib/tests/run/*.lxl', 'lib/tests/run/*/main.lxl'):
        for p in glob.glob(os.path.join(root, 'lexell', pattern)):
            out.append(p)
    return sorted(out)


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument('-j', '--jobs', type=int, default=max(1, (os.cpu_count() or 4) // 4))
    ap.add_argument('-v', '--verbose', action='store_true')
    ap.add_argument('filters', nargs='*')
    a = ap.parse_args(argv)
    compiler = os.path.join(ROOT, 'lexell', 'compiler', 'out', 'lxlc')
    ts = tests(ROOT)
    if a.filters:
        ts = [t for t in ts if any(f in t for f in a.filters)]

    def one(p):
        rel = os.path.relpath(p, os.path.join(ROOT, 'lexell'))
        if '_live' in rel:
            return rel, 'skip (live)'
        why = posix_reason(p)
        if why:
            return rel, 'skip (posix: %s)' % why
        # a C library here is a DLL on Windows: the test runs when the DLL is where Wine's
        # loader finds it, and says so and is skipped when it is not (the runtime reports a
        # library's absence as an error rather than a crash; see design/win64.md)
        need = needs_name(p)
        if need:
            if need in SERVICES:
                return rel, 'skip (needs %s: %s)' % (need, SERVICES[need])
            names = DLLS.get(need)
            if names is None or not installed(names):
                return rel, 'skip (needs %s: no %s for Wine)' % (need, (names or (need,))[0])
        r = w.run_test(p, compiler, 'wine')
        if r[1] == 'run timeout':      # under load Wine's start can take longer than the timeout
            r = w.run_test(p, compiler, 'wine')
        return r

    with ThreadPoolExecutor(max_workers=a.jobs) as ex:
        res = list(ex.map(one, ts))
    bad = [(t, e) for t, e in res if e is not None and not e.startswith('skip')]
    skipped = [(t, e) for t, e in res if e is not None and e.startswith('skip')]
    if a.verbose:
        for t, e in skipped:
            print('skip', t, '--', e)
    for t, e in bad:
        print('FAIL', t)
        print('   ' + str(e).replace('\n', '\n   ')[:600])
    print('%d passed, %d failed, %d skipped of %d' % (len(res) - len(bad) - len(skipped),
                                                      len(bad), len(skipped), len(res)))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
