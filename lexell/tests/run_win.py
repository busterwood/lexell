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

A test in lexell/tests/win64-known-fail.txt (`--known-fail`) is one the port is known to fail
(design/win64.md, "Known gaps"): it is reported and does not fail the run, and one that passes
is reported and does, so the file cannot go stale. Any other failure fails the run.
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

# what the runtime loads by name (or test tooling invokes), per `// needs:` tag (see native/rt_win.c)
DLLS = {
    'ssl': ('openssl.exe',),  # runtime TLS/crypto are pure Lexell; `// needs: ssl` tests spawn openssl CLI
    'sqlite3': ('sqlite3.dll', 'winsqlite3.dll'),
    'z': ('zlib1.dll', 'zlib.dll'),
    'zstd': ('zstd.dll', 'libzstd.dll'),
}
# a tag that names a service rather than a library is skipped whatever is installed
SERVICES = {'live': 'a service', 'pq': 'a PostgreSQL server', 'odbc': 'an ODBC driver'}

POSIX = re.compile(r'^\s*//\s*posix:\s*(\S.*)$')
NEEDS = re.compile(r'^\s*//\s*needs:\s*(\S+)')

KNOWN_FAIL = os.path.join(ROOT, 'lexell', 'tests', 'win64-known-fail.txt')


def wine_dirs():
    dirs = [os.path.expanduser('~/.wine/drive_c/windows/system32')]
    dirs += [d for d in os.environ.get('WINEPATH', '').split(';') if d]
    return dirs


def installed(names):
    return any(os.path.exists(os.path.join(d, n)) for d in wine_dirs() for n in names)


def needs_names(path):
    """Every `// needs:` tag of the test: each library has to be there."""
    with open(path, encoding='utf-8') as f:
        return [m.group(1) for m in map(NEEDS.match, f) if m]


def posix_reason(path):
    for line in open(path, encoding='utf-8'):
        m = POSIX.match(line)
        if m:
            return m.group(1).strip()
    return None


def known_failures(path):
    """The tests this port is known to fail, from a file of paths relative to lexell/ (one per
    line, `#` starts a comment). A failure in the file is reported and does not fail the run; a
    test in the file that passes is, since the file must keep up with the port."""
    out = set()
    if not path or not os.path.exists(path):
        return out
    for line in open(path, encoding='utf-8'):
        line = line.split('#', 1)[0].strip()
        if line:
            out.add(line)
    return out


def flaky_failures(path):
    """The tests of the known-fail file that say `flaky`: they fail under parallel load and pass
    serially (or the other way about), so either result is reported and neither fails the run."""
    out = set()
    if not path or not os.path.exists(path):
        return out
    for line in open(path, encoding='utf-8'):
        line = line.split('#', 1)[0].strip()
        w = line.split()
        if len(w) == 2 and w[1] == 'flaky':
            out.add(w[0])
    return out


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
    ap.add_argument('--known-fail', default=KNOWN_FAIL,
                    help='tests known to fail, one path relative to lexell/ per line '
                         '(default: lexell/tests/win64-known-fail.txt; /dev/null for none)')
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
        for need in needs_names(p):
            if need in SERVICES:
                return rel, 'skip (needs %s: %s)' % (need, SERVICES[need])
            names = DLLS.get(need)
            if names is None or not installed(names):
                return rel, 'skip (needs %s: no %s for Wine)' % (need, (names or (need,))[0])
        r = w.run_test(p, compiler, 'wine')
        if r[1] == 'run timeout':      # under load Wine's start can take longer than the timeout
            r = w.run_test(p, compiler, 'wine')
        return rel, r[1]               # the path relative to lexell/, as the known-fail file has it

    with ThreadPoolExecutor(max_workers=a.jobs) as ex:
        res = list(ex.map(one, ts))
    known = known_failures(a.known_fail)
    flaky = flaky_failures(a.known_fail)
    bad = [(t, e) for t, e in res if e is not None and not e.startswith('skip')]
    skipped = [(t, e) for t, e in res if e is not None and e.startswith('skip')]
    unexpected = [(t, e) for t, e in bad if t not in known and t not in flaky]
    knownBad = [(t, e) for t, e in bad if t in known and t not in flaky]
    flakyBad = [t for t, e in bad if t in flaky]
    ran = {t for t, e in res if e is None or not e.startswith('skip')}
    healed = sorted(((known | flaky) & ran) - {t for t, e in bad} - flaky)
    if a.verbose:
        for t, e in skipped:
            print('skip', t, '--', e)
    for t, e in knownBad:
        reason = str(e).splitlines()[0] if str(e) else ''
        print('KNOWN', t, '--', reason[:200])
    for t in flakyBad:
        print('FLAKY', t, '-- fails under load, passes serially')
    for t, e in unexpected:
        print('FAIL', t)
        print('   ' + str(e).replace('\n', '\n   ')[:600])
    for t in healed:
        print('FIXED', t, '-- passes now: remove it from', os.path.relpath(a.known_fail, ROOT))
    print('%d passed, %d known failed, %d flaky, %d failed, %d skipped of %d'
          % (len(res) - len(bad) - len(skipped), len(knownBad), len(flakyBad), len(unexpected),
             len(skipped), len(res)))
    return 1 if unexpected or healed else 0


if __name__ == '__main__':
    sys.exit(main())
