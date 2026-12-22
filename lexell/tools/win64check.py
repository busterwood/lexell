#!/usr/bin/env python3
"""The conformance suite as Windows x64 programs: build every tests/run test with
`lxlc --target win64` and run it under Wine, comparing stdout, stderr and the exit
status with the directives, as lexell/tests/run.py does for Linux.

usage: win64check.py [--compiler PATH] [--runner "wine"] [-j N] [-v] [filters...]

Needs mingw-w64 (for lexell/compiler/gen_rtx_win.py, run once per runtime change) and
Wine. The runtime module rtx_win.lxl is checked in, so a plain run needs no mingw.

A test that says `// posix: <why>` is skipped: it tests what Windows has no equivalent of
(signals and their dispositions, RLIMIT_NOFILE, the epoll set and signalfd at the top of the
fd range). lexell/tests/run_win.py skips the library tests the same way.
"""
import argparse
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
TESTS = os.path.join(ROOT, 'lexell', 'tests')
sys.path.insert(0, TESTS)
import run as lxlrun  # noqa: E402  (its directives, find_tests and missing_lib)

COMPILE_TIMEOUT = 120
RUN_TIMEOUT = 60

POSIX = re.compile(r'^\s*//\s*posix:\s*(\S.*)$')


def posix_reason(path):
    for line in open(path, encoding='utf-8'):
        m = POSIX.match(line)
        if m:
            return m.group(1).strip()
    return None


def env_for_wine():
    """Wine's crash dialog and debugger are noise in a test run: no dialog, no winedbg."""
    e = dict(os.environ, LXL_CHECK='1', WINEDEBUG='-all', WINEDLLOVERRIDES='winedbg.exe=d')
    return e


def run_test(path, compiler, runner):
    rel = os.path.relpath(path, os.path.join(TESTS, 'run'))
    d = lxlrun.parse_directives(path)
    with tempfile.TemporaryDirectory(prefix='lxlwin_') as tmp:
        exe = os.path.join(tmp, 't.exe')
        env = dict(os.environ, LXL_LIB=os.path.join(ROOT, 'lexell', 'lib'))
        try:
            c = subprocess.run([compiler, path, '--target', 'win64', '-o', exe], env=env,
                               capture_output=True, text=True, timeout=COMPILE_TIMEOUT)
        except subprocess.TimeoutExpired:
            return rel, 'compile timeout'
        if c.returncode != 0:
            return rel, 'compile failed: %s' % ((c.stdout or '') + (c.stderr or '')).strip()[:300]
        stdin = ''.join(l + '\n' for l in d['stdin'])
        for attempt in range(2):
            try:
                r = subprocess.run(runner.split() + [exe], input=stdin, capture_output=True,
                                   text=True, errors='replace', timeout=d['timeout'] or RUN_TIMEOUT,
                                   env=env_for_wine(), cwd=tmp)
            except subprocess.TimeoutExpired:
                return rel, 'run timeout'
            if attempt == 0 and 'recvmsg: Connection reset by peer' in (r.stderr or ''):
                continue
            break
    # a Windows console writes CRLF; the directives are one line each
    out = r.stdout.replace('\r\n', '\n')
    # Wine's own lines ("wine: created the configuration directory ...") are not the program's
    err = ''.join(l for l in r.stderr.replace('\r\n', '\n').splitlines(True)
                  if not l.startswith('wine: ') and not l.startswith('wineboot: '))
    if r.returncode == 77 and d['exit'] != 77:        # as tests/run.py: the service is not there
        return rel, 'skip (exit 77: a service is missing)'
    want = ''.join(l + '\n' for l in d['expect'])
    if out != want:
        # from the first line that differs: a long output's start says nothing, and is cut off
        w, g = want.split('\n'), out.split('\n')
        n = next((i for i, (a, b) in enumerate(zip(w, g)) if a != b), min(len(w), len(g)))
        return rel, 'stdout differs at line %d\n  want: %s\n  got:  %s\n  stderr: %s' % (
            n + 1, repr('\n'.join(w[n:n + 3]))[:200], repr('\n'.join(g[n:n + 3]))[:200], err.strip()[:120])
    if r.returncode != d['exit']:
        return rel, 'exit code %d, want %d (stderr: %s)' % (r.returncode, d['exit'], err.strip()[:300])
    werr = ''.join(l + '\n' for l in d['stderr'])
    if d['stderr'] and err != werr:
        return rel, 'stderr differs\n  want: %r\n  got:  %r' % (werr, err)
    return rel, None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--compiler', default=os.path.join(ROOT, 'lexell', 'compiler', 'out', 'lxlc'))
    ap.add_argument('--runner', default='wine', help='how to run a .exe (default: wine)')
    ap.add_argument('-j', type=int, default=min(8, os.cpu_count() or 4))
    ap.add_argument('-v', action='store_true', help='print the passing tests too')
    ap.add_argument('filters', nargs='*')
    a = ap.parse_args()
    compiler = os.path.abspath(a.compiler)
    if not os.path.exists(compiler):
        sys.exit('win64check: no compiler at %s (build it: lexell/compiler/build.sh)' % compiler)
    tests = [p for kind, p in lxlrun.find_tests() if kind == 'run' and not lxlrun.missing_lib(p)]
    if a.filters:
        tests = [p for p in tests
                 if any(f in os.path.relpath(p, os.path.join(TESTS, 'run')) for f in a.filters)]
    skipped = [p for p in tests if posix_reason(p)]
    tests = [p for p in tests if not posix_reason(p)]
    def one(p):
        r = run_test(p, compiler, a.runner)
        if r[1] == 'run timeout':     # under load Wine's start can take longer than the timeout
            r = run_test(p, compiler, a.runner)
        return r

    with ThreadPoolExecutor(max_workers=a.j) as ex:
        results = list(ex.map(one, tests))
    failed = 0
    for rel, err in results:
        if err:
            failed += 1
            print('FAIL %s: %s' % (rel, err))
        elif a.v:
            print('ok   %s' % rel)
    if a.v:
        for p in skipped:
            print('skip %s -- posix: %s' % (os.path.relpath(p, os.path.join(TESTS, 'run')), posix_reason(p)))
    print('%d passed, %d failed, %d skipped (Windows x64, run with %s)'
          % (len(results) - failed, failed, len(skipped), a.runner))
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
