#!/usr/bin/env python3
"""lxl conformance test runner. See README.md for the test file format.

usage: run.py [--compiler PATH] [-v] [--live] [filters...]
`// error: a|b` accepts either word; an empty `// error:` accepts any failure.
A filter is a substring of the test's path relative to the tests directory.
Tests with `_live` in the name need a service and are skipped unless --live.
"""
import argparse, glob, os, re, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'tools'))
import bundle  # noqa: E402
import cbuild  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
DIRECTIVE = re.compile(r'^\s*//\s*(expect|stderr|exit|stdin|error|line|timeout|serial):(.*)$')
NEEDS = re.compile(r'^\s*//\s*needs:\s*(\S+)')
LIBDIRS = ['/usr/lib/x86_64-linux-gnu', '/lib/x86_64-linux-gnu', '/usr/lib64', '/usr/lib', '/usr/local/lib', '/lib']
SKIP_EXIT = 77     # a run test that exits 77 (and does not expect it) is skipped: a live service is missing
SKIP = 'skip'


def missing_lib(path):
    """The first `// needs: name` C library of a test that is not installed (no lib<name>.so*), or None."""
    with open(path, encoding='utf-8', errors='replace') as f:
        for line in f:
            m = NEEDS.match(line)
            if m and not any(glob.glob(os.path.join(d, 'lib%s.so*' % m.group(1))) for d in LIBDIRS):
                return m.group(1)
    return None
COMPILE_TIMEOUT = 90         # gcc 16 takes ~25 s on a lexdb test (4.5 MB of C) when the cache misses
RUN_TIMEOUT = 10


def is_live(path):
    """A live test needs a database or another service that is not part of the build.

    Those tests exit 77 when the service is missing; the name carries `_live`
    for most of them, and the exit is the reliable marker for the rest."""
    if '_live' in os.path.basename(path):
        return True
    try:
        with open(path, encoding='utf-8', errors='replace') as f:
            return 'exit(77)' in f.read()
    except OSError:
        return False


def find_tests(live=False):
    tests = []
    for kind in ('run', 'error'):
        root = os.path.join(HERE, kind)
        for dirpath, dirnames, filenames in os.walk(root):
            dirnames.sort()
            if 'main.lxl' in filenames:
                path = os.path.join(dirpath, 'main.lxl')
                if live or not is_live(path):
                    tests.append((kind, path))
                dirnames[:] = []          # a directory with main.lxl is one test
                continue
            for f in sorted(filenames):
                path = os.path.join(dirpath, f)
                if f.endswith('.lxl') and (live or not is_live(path)):
                    tests.append((kind, path))
    return tests


def parse_directives(path):
    d = {'expect': [], 'stderr': [], 'exit': 0, 'stdin': [], 'error': [], 'line': None, 'timeout': None,
         'serial': False}
    with open(path, encoding='utf-8', errors='replace') as f:
        for raw in f:
            m = DIRECTIVE.match(raw.rstrip('\n').rstrip('\r'))
            if not m:
                continue
            key, val = m.group(1), m.group(2)
            if val.startswith(' '):
                val = val[1:]
            if key == 'expect':
                d['expect'].append(val)
            elif key == 'stderr':
                d['stderr'].append(val)
            elif key == 'stdin':
                d['stdin'].append(val)
            elif key == 'exit':
                d['exit'] = int(val.strip())
            elif key == 'error':
                d['error'].append(val.strip())
            elif key == 'line':
                d['line'] = int(val.strip())
            elif key == 'timeout':
                d['timeout'] = float(val.strip())
            elif key == 'serial':
                # a test that measures time, not a result: run its two builds' four programs one
                # after another (tests/run_native.py runs them at once, which is noise to it)
                d['serial'] = val.strip().lower() not in ('', '0', 'false', 'no')
    return d


def compiler_cmd(compiler):
    if os.sep in compiler:
        compiler = os.path.abspath(compiler)
    if compiler.endswith('.py'):
        return [sys.executable, compiler]
    return [compiler]


def run_test(kind, path, compiler):
    rel = os.path.relpath(path, HERE)
    d = parse_directives(path)
    if kind == 'run' and missing_lib(path):
        return rel, SKIP
    with tempfile.TemporaryDirectory(prefix='lxltest_') as tmp:
        out = os.path.join(tmp, 'out')
        try:
            # native by default; LXL_CC=1 builds through C and the cache (tools/cbuild.py)
            c = subprocess.CompletedProcess([], *cbuild.build_lxl(
                path, out, lxlc=os.path.abspath(compiler), timeout=COMPILE_TIMEOUT, cwd=tmp))
        except subprocess.TimeoutExpired:
            return rel, 'compile timeout'
        except OSError as e:
            return rel, 'cannot run compiler: %s' % e
        msg = (c.stdout or '') + (c.stderr or '')
        if kind == 'error':
            if c.returncode == 0:
                return rel, 'compiled, but an error was expected'
            low = msg.lower()
            for want in d['error']:
                alts = [w.strip().lower() for w in want.split('|')]
                if not any(w in low for w in alts):
                    return rel, 'message lacks %r; got: %s' % (want, msg.strip()[:200])
            if d['line'] is not None and (':%d:' % d['line']) not in msg:
                return rel, 'message lacks line :%d:; got: %s' % (d['line'], msg.strip()[:200])
            return rel, None
        if c.returncode != 0:
            return rel, 'compile failed: %s' % msg.strip()[:300]
        return judge(rel, d, [out], tmp)


def judge(rel, d, argv, tmp):
    """Runs a built test (argv, in tmp) against its directives: (rel, failure or None or SKIP)."""
    env = dict(os.environ, LXL_CHECK='1')
    stdin = ''.join(l + '\n' for l in d['stdin'])
    try:
        r = subprocess.run(argv, input=stdin, capture_output=True, text=True,
                           errors='replace', timeout=d['timeout'] or RUN_TIMEOUT, env=env, cwd=tmp)
    except subprocess.TimeoutExpired:
        return rel, 'run timeout'
    if r.returncode == SKIP_EXIT and d['exit'] != SKIP_EXIT:
        return rel, SKIP
    want = ''.join(l + '\n' for l in d['expect'])
    if r.stdout != want:
        return rel, 'stdout differs\n  want: %r\n  got:  %r\n  stderr: %s' % (
            want, r.stdout, r.stderr.strip()[:200])
    if r.returncode != d['exit']:
        return rel, 'exit code %d, want %d (stderr: %s)' % (
            r.returncode, d['exit'], r.stderr.strip()[:200])
    werr = ''.join(l + '\n' for l in d['stderr'])
    if d['stderr'] and r.stderr != werr:
        return rel, 'stderr differs\n  want: %r\n  got:  %r' % (werr, r.stderr)
    return rel, None


def run_bundled(tests, compiler, jobs):
    """The run tests, linked by area (tools/bundle.py). One that fails that way is built alone
    and judged by that, so a bundle cannot make a test fail."""
    paths = [p for k, p in tests if k == 'run' and not missing_lib(p)]
    bundles, _ = bundle.groups(paths)
    results = {}
    with tempfile.TemporaryDirectory(prefix='lxlbundle_') as tmp:
        lxlc = os.path.abspath(compiler)
        with ThreadPoolExecutor(max_workers=jobs) as ex:
            built = [t for ts in ex.map(lambda ps: bundle.build(ps, lxlc, tmp), bundles) for t in ts if t[1]]

        def one(t):
            path, exe, i = t
            with tempfile.TemporaryDirectory(prefix='lxltest_') as cwd:
                return path, judge(os.path.relpath(path, HERE), parse_directives(path), [exe, str(i)], cwd)

        with ThreadPoolExecutor(max_workers=jobs) as ex:
            for path, (rel, err) in ex.map(one, built):
                if err is None or err == SKIP:
                    results[path] = rel, err
    return results


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--compiler', default=cbuild.LXLC)
    ap.add_argument('-j', type=int, default=os.cpu_count() or 4)
    ap.add_argument('--live', action='store_true', help='also the tests that need a live service')
    ap.add_argument('--bundle', action=argparse.BooleanOptionalAction, default=False,
                    help='link the run tests of an area into one binary')
    ap.add_argument('filters', nargs='*')
    a = ap.parse_args()
    all_tests = find_tests(True)
    if a.filters:
        all_tests = [t for t in all_tests
                     if any(f in os.path.relpath(t[1], HERE) for f in a.filters)]
    tests = all_tests if a.live else [t for t in all_tests if not is_live(t[1])]
    live_skipped = len(all_tests) - len(tests)
    done = run_bundled(tests, a.compiler, a.j) if a.bundle and not cbuild.enabled() else {}
    with ThreadPoolExecutor(max_workers=a.j) as ex:
        results = list(ex.map(lambda t: done.get(t[1]) or run_test(t[0], t[1], a.compiler), tests))
    failed = skipped = 0
    for rel, err in results:
        if err == SKIP:
            skipped += 1
        elif err:
            failed += 1
            print('FAIL %s: %s' % (rel, err))
    print('%d passed, %d failed%s%s' % (
        len(results) - failed - skipped, failed,
        ', %d skipped (a library or service missing)' % skipped if skipped else '',
        ', %d live not run (use --live)' % live_skipped if live_skipped else ''))
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
