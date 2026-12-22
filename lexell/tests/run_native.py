#!/usr/bin/env python3
"""Differential test of the native backend (design/native.md, section 7).

usage: run_native.py [--compiler PATH] [--lib] [--redteam] [--live] [--all] [--expect] [-j N] [-v] [filters...]

-j is the number of tests at once (default a quarter of the CPUs): each test runs its C build and
its native build, with and without LXL_CHECK=1, all four at once.

For every run test and every test of tests/native (C libraries through dynamic linking; a
test with `// needs: name` is skipped when lib<name>.so* is not installed), with --lib also
lib/tests/run, with --redteam the red-team programs that are meant to compile, builds the
program with the C backend
(cached by tools/cbuild.py) and with `lxlc --native`, runs both with the test's stdin, with
and without LXL_CHECK=1, and compares stdout, stderr and the exit code. Each test is
  pass         identical in both runs
  unsupported  the native backend refused it cleanly (`native: unsupported: ...`)
  differ       anything else: a different result, a crash, a failed native build
  skip         (red team) the C build fails too: a program meant to be rejected;
               a library it needs (`// needs: name`) is not installed; or both builds
               exit 77 (a live service the test needs is missing)
--all compares three native variants against the one C build: the default, -O, and the default
under LXL_URING=0 (epoll). That is what three runs with --opt and LXL_URING=0 did, with one gcc
build a test in place of three.

--expect compares each native variant with the test's own directives (stdout, exit, and stderr
when the test states it) and builds no C: what the gate runs, at a small fraction of the cost.
A test with // error: lines must fail to build. With it the library tests of an area are linked
into one binary for each set of build flags (tools/bundle.py; --no-bundle builds each alone); a
test that fails that way is built alone and judged by that. The other tests exercise the compiler
and are always built alone. Without --expect the C build is the reference,
which is what checks the C backend.

Only differ fails (exit 1). -v lists the unsupported tests with their reasons. Without filters
it also builds the small programs of PARTS natively and checks which runtime functions their
maps list and how large they are (the runtime is linked by the sections a program reaches).
"""
import argparse, collections, glob, os, re, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'tools'))
import bundle  # noqa: E402
import cbuild  # noqa: E402
import run as runpy  # noqa: E402  (tests/run.py: test discovery and directives)

LXLC = os.path.normpath(os.path.join(HERE, '..', 'compiler', 'out', 'lxlc'))
LIB_TESTS = os.path.normpath(os.path.join(HERE, '..', 'lib', 'tests', 'run'))
REDTEAM = os.path.normpath(os.path.join(HERE, '..', 'redteam'))
NATIVE = os.path.join(HERE, 'native')
LIBDIRS = ['/usr/lib/x86_64-linux-gnu', '/lib/x86_64-linux-gnu', '/usr/lib64', '/usr/lib', '/usr/local/lib', '/lib']
TIMEOUT = 10
# The native sides compared with the C build: (label, build flags, environment of its runs).
# Variants with the same flags share a binary.
VARIANTS = [('', (), {})]
EXPECT = False       # compare with the tests' directives, building no C
BUNDLED = {}         # (build flags, test path) -> the argv that runs it in its bundle
os.environ.setdefault('LXL_LIB', os.path.normpath(os.path.join(HERE, '..', 'lib')))   # for compilers outside out/
os.environ.setdefault('LXL_CC', '1')   # this runner needs the C backend; it may use the cache


def redteam():
    out = []
    for d in ('', 'round2', 'round3', 'round4', 'round5'):
        root = os.path.join(REDTEAM, d)
        for sub in ('cases', ''):
            p = os.path.join(root, sub)
            if os.path.isdir(p):
                out += [os.path.join(p, f) for f in sorted(os.listdir(p)) if f.endswith('.lxl')]
        for dirpath, dirnames, filenames in sorted(os.walk(root)):
            dirnames[:] = sorted(x for x in dirnames if x != 'build')
            if 'main.lxl' in filenames:
                out.append(os.path.join(dirpath, 'main.lxl'))
                dirnames[:] = []
    return sorted(set(out))


def find(lib, red, live=False):
    tests = [p for k, p in runpy.find_tests() if k == 'run' and (live or not runpy.is_live(p))]
    tests += [os.path.join(NATIVE, f) for f in sorted(os.listdir(NATIVE)) if f.endswith('.lxl')]
    if red:
        tests += redteam()
    if lib:
        for dirpath, dirnames, filenames in sorted(os.walk(LIB_TESTS)):
            dirnames.sort()
            if 'main.lxl' in filenames:
                path = os.path.join(dirpath, 'main.lxl')
                if live or not runpy.is_live(path):
                    tests.append(path)
                dirnames[:] = []
                continue
            for f in sorted(filenames):
                path = os.path.join(dirpath, f)
                if f.endswith('.lxl') and (live or not runpy.is_live(path)):
                    tests.append(path)
    return tests


def execute(exe, stdin, check, cwd, timeout=None, extra=None):
    env = dict(os.environ, **(extra or {}))
    env.pop('LXL_CHECK', None)
    if check:
        env['LXL_CHECK'] = '1'
    try:
        r = subprocess.run([exe] if isinstance(exe, str) else exe, input=stdin.encode(), capture_output=True,
                           timeout=timeout or TIMEOUT, env=env, cwd=cwd)
        return r.returncode, r.stdout, r.stderr
    except subprocess.TimeoutExpired:
        return 'timeout', b'', b''


def want(d, r):
    """Whether a run's (exit, stdout, stderr) matches the test's directives."""
    return r[0] == d['exit'] and r[1] == ''.join(l + '\n' for l in d['expect']).encode()


def short(b):
    s = b.decode('utf-8', 'replace') if isinstance(b, bytes) else str(b)
    return repr(s if len(s) < 300 else s[:300] + '...')


def missing_lib(path):
    """The first `// needs: name` library of a test that is not installed, or None."""
    with open(path, encoding='utf-8') as f:
        for line in f:
            m = re.match(r'\s*//\s*needs:\s*(\S+)', line)
            if m and not any(glob.glob(os.path.join(d, 'lib%s.so*' % m.group(1))) for d in LIBDIRS):
                return m.group(1)
    return None


def lines(b):
    """Output with any line end as \n, which is what tests/run.py compares."""
    return b.replace(b'\r\n', b'\n').replace(b'\r', b'\n')


def judge(rel, d, got):
    """--expect: every run of every variant against the directives."""
    werr = ''.join(l + '\n' for l in d['stderr']).encode()
    for i, (label, flags, env) in enumerate(VARIANTS):
        for check in (0, 1):
            code, out, err = got['v%d_%d' % (i, check)]
            r = code, lines(out), lines(err)
            if r[0] == runpy.SKIP_EXIT and d['exit'] != runpy.SKIP_EXIT:
                return rel, 'skip', ''       # a live service is missing
            if want(d, r) and (not d['stderr'] or r[2] == werr):
                continue
            where = ('%s: ' % label if label else '') + ('LXL_CHECK=1: ' if check else '')
            return rel, 'differ', where + 'exit %s (want %s), stdout %s, stderr %s' % (
                r[0], d['exit'], short(r[1]), short(r[2]))
    return rel, 'pass', ''


def rejected(rel, d, r):
    """--expect on a program that states // error: lines: its build must fail with them."""
    if r is None:
        return rel, 'differ', 'native build timeout'
    if r.returncode == 0:
        return rel, 'differ', 'compiled, but an error was expected'
    msg = (r.stdout + r.stderr).lower()
    for want_words in d['error']:
        if not any(w.strip().lower() in msg for w in want_words.split('|')):
            return rel, 'differ', 'the error lacks %r: %s' % (want_words, (r.stdout + r.stderr).strip()[:200])
    return rel, 'pass', ''


def link(paths, lxlc, into, jobs):
    """Builds the library tests' bundles for every set of build flags: fills BUNDLED."""
    groups, _ = bundle.groups([p for p in paths if p.startswith(LIB_TESTS + os.sep) and not missing_lib(p)])
    todo = [(flags, g) for flags in dict.fromkeys(v[1] for v in VARIANTS) for g in groups]
    with ThreadPoolExecutor(max_workers=jobs) as ex:
        for flags, built in ex.map(lambda t: (t[0], bundle.build(t[1], lxlc, into, t[0])), todo):
            for path, exe, i in built:
                if exe:
                    BUNDLED[flags, path] = [exe, str(i)]


def one(path, lxlc, alone=False):
    rel = os.path.relpath(path, os.path.join(HERE, '..', '..'))
    if missing_lib(path):
        return rel, 'skip', ''
    d = runpy.parse_directives(path)
    stdin = ''.join(l + '\n' for l in d['stdin'])
    with tempfile.TemporaryDirectory(prefix='lxlnat_') as tmp:
        cexe = os.path.join(tmp, 'c.out')
        # gcc is nearly all of this runner's time, and it is behaviour that is compared, not
        # speed: -O0 builds a test in a fifth of the time -O2 takes.
        cflags = ('-O0',)

        def build_c():
            try:
                return cbuild.build_lxl(path, cexe, cflags=cflags, lxlc=lxlc, timeout=180, cwd=tmp, backend='c')
            except subprocess.TimeoutExpired:
                return None

        linked = not alone and all((v[1], path) in BUNDLED for v in VARIANTS)

        def build_native(flags):
            if linked:
                return BUNDLED[flags, path], subprocess.CompletedProcess([], 0, '', '')
            exe = os.path.join(tmp, 'n%s.out' % ''.join(flags))
            try:
                return exe, subprocess.run([lxlc, path, '--native', *flags, '-o', exe],
                                           capture_output=True, text=True, timeout=60, cwd=tmp)
            except subprocess.TimeoutExpired:
                return exe, None

        # the C build and the native builds are independent: at once
        flagsets = list(dict.fromkeys(v[1] for v in VARIANTS))
        with ThreadPoolExecutor(max_workers=1 + len(flagsets)) as ex:
            cfut = None if EXPECT else ex.submit(build_c)
            natives = dict(zip(flagsets, ex.map(build_native, flagsets)))
            cres = (0, '', '') if EXPECT else cfut.result()
        if EXPECT and d['error']:
            return rejected(rel, d, next(iter(natives.values()))[1])
        if cres is None:
            return rel, 'differ', 'C build timeout'
        rc, out, err = cres
        if rc != 0:
            if REDTEAM in path:
                return rel, 'skip', ''
            return rel, 'differ', 'C build failed: ' + (out + err)[:300]
        for flags, (exe, r) in natives.items():
            tag = ''.join(' ' + f for f in flags)
            if r is None:
                return rel, 'differ', 'native%s build timeout' % tag
            if r.returncode != 0:
                msg = (r.stdout + r.stderr).strip()
                if 'native: unsupported:' in msg and r.returncode == 1:
                    return rel, 'unsupported', msg[msg.index('native: unsupported:') + 21:].splitlines()[0]
                return rel, 'differ', 'native%s build failed (%s): %s' % (tag, r.returncode, msg[:400])
        # The runs are independent (each in a directory of its own: a test that writes files
        # finds its own): the C build and each native variant, each with and without
        # LXL_CHECK=1. A test that waits on a timeout dominates its file's time, so they run
        # at once and the longest of them, not their sum, is what the suite pays. A test that
        # measures time says `// serial:` and gets the old one-after-another, since the
        # others are noise to it.
        runs = [] if EXPECT else [('c%d' % check, cexe, check, {}) for check in (0, 1)]
        for i, (label, flags, env) in enumerate(VARIANTS):
            runs += [('v%d_%d' % (i, check), natives[flags][0], check, env) for check in (0, 1)]

        def run1(which, exe, check, env):
            sub = os.path.join(tmp, which)
            os.makedirs(sub)
            return which, execute(exe, stdin, check, sub, d['timeout'], env)

        if d['serial']:
            got = dict(run1(*r) for r in runs)
        else:
            with ThreadPoolExecutor(max_workers=len(runs)) as ex:
                got = dict(ex.map(lambda r: run1(*r), runs))
        if EXPECT:
            res = judge(rel, d, got)
            return one(path, lxlc, True) if linked and res[1] == 'differ' else res
        note = ''
        for i, (label, flags, env) in enumerate(VARIANTS):
            for check in (0, 1):
                a = got['c%d' % check]
                b = got['v%d_%d' % (i, check)]
                if a != b and env:
                    # like for like: the C build under the same environment
                    a = run1('c%d_%d' % (i, check), cexe, check, env)[1]
                if a == b and a[0] == runpy.SKIP_EXIT and d['exit'] != runpy.SKIP_EXIT:
                    return rel, 'skip', ''       # both runs found a live service missing
                if a != b and want(d, b) and not want(d, a):
                    note = 'note: the C build differs from the directives; native matches them'
                elif a != b:
                    why = []
                    for name, x, y in zip(('exit', 'stdout', 'stderr'), a, b):
                        if x != y:
                            why.append('%s: C %s, native %s' % (name, short(x), short(y)))
                    where = ('%s: ' % label if label else '') + ('LXL_CHECK=1: ' if check else '')
                    return rel, 'differ', where + '; '.join(why)
    return rel, 'pass', note


# The runtime parts a program links (design/native.md, "Reachability"): only the runtime
# sections reachable from what the program uses. (program, the most bytes its executable may
# have, runtime functions its map must list, ... must not list, its output)
PARTS = [
    ('fn main() {\n}\n', 18432, ['rt_init', 'rt_segv', 'rt_n_restore', 'rt_n_start'],
     ['rt_ctx_swap', 'rt_float_to_str', 'malloc', 'rt_str_concat'], ''),
    ('fn main() {\n    println("hello")\n}\n', 24576, ['rt_init', 'rt_write_fd'],
     ['rt_ctx_swap', 'rt_float_to_str'], 'hello\n'),
    ('import "task"\n\nfn inc(x: int): int {\n    task.sleep(1)\n    return x + 1\n}\n\n'
     'fn main() {\n    task.scope(fn(s: mut &task.Scope) { println(intToStr(s.start(inc, 41).wait().unwrap())) })\n}\n',
     65536, ['rt_ctx_swap', 'rt_init'], ['rt_float_to_str'], '42\n'),
    # dynamically linked (libm's tgamma; pow and the others are the runtime's own): libc's entry, so no rt_n_start; rt_n_libc kept
    ('extern "c" fn tgamma(x: float): float\n\nfn main() {\n    println(floatToStr(tgamma(5.0f)))\n}\n',
     65536, ['rt_init', 'rt_float_to_str'], ['rt_n_start', 'rt_ctx_swap'], '24\n'),
]


def runtime_parts(lxlc):
    """Failures of PARTS (the size of an executable, which runtime functions it has)."""
    bad = []
    with tempfile.TemporaryDirectory() as t:
        for i, (src, most, has, hasnt, out) in enumerate(PARTS):
            p = os.path.join(t, 'p%d.lxl' % i)
            exe = os.path.join(t, 'p%d' % i)
            mp = os.path.join(t, 'p%d.map' % i)
            with open(p, 'w') as f:
                f.write(src)
            r = subprocess.run([lxlc, p, '--native', *VARIANTS[0][1], '-o', exe], capture_output=True, text=True,
                               env=dict(os.environ, LXL_NATIVE_MAP=mp))
            if r.returncode != 0:
                bad.append('parts %d: the build failed: %s' % (i, r.stderr.strip()))
                continue
            names = {line.split()[2] for line in open(mp) if len(line.split()) == 3}
            size = os.path.getsize(exe)
            if size > most:
                bad.append('parts %d: %d bytes, more than %d' % (i, size, most))
            for n in has:
                if n not in names:
                    bad.append('parts %d: the runtime function %s is missing' % (i, n))
            for n in hasnt:
                if n in names:
                    bad.append('parts %d: the runtime function %s is linked, unused' % (i, n))
            r = subprocess.run([exe], capture_output=True, text=True, timeout=TIMEOUT,
                               env=dict(os.environ, LXL_CHECK='1'))
            if r.returncode != 0 or r.stdout != out:
                bad.append('parts %d: exit %d, output %r' % (i, r.returncode, r.stdout))
    return bad


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--compiler', default=LXLC)
    ap.add_argument('--lib', action='store_true', help='also the library tests')
    ap.add_argument('--redteam', action='store_true', help='also the red-team programs')
    ap.add_argument('--opt', action='store_true', help='build the native side with -O')
    ap.add_argument('--opt-size', action='store_true', help='build the native side with -Os')
    ap.add_argument('--all', action='store_true', help='native, native -O and epoll, in one pass')
    ap.add_argument('--expect', action='store_true', help="compare with the tests' directives, not with C")
    ap.add_argument('--live', action='store_true', help='also tests that need a live service')
    ap.add_argument('--no-bundle', action='store_true', help='with --expect: build every test alone')
    jdef = max(1, (os.cpu_count() or 4) // 4)     # four programs a test, four tests a core
    ap.add_argument('-j', type=int, default=jdef)
    ap.add_argument('-v', action='store_true')
    ap.add_argument('filters', nargs='*')
    a = ap.parse_args()
    global VARIANTS, EXPECT
    EXPECT = a.expect
    if a.all:
        VARIANTS = [('', (), {}), ('-O', ('-O',), {}), ('epoll', (), {'LXL_URING': '0'})]
    elif a.opt_size or a.opt:
        flags = ('-Os',) if a.opt_size else ('-O',)
        VARIANTS = [(flags[0], flags, {})]
    lxlc = os.path.abspath(a.compiler)
    tests = find(a.lib, a.redteam, a.live)
    if a.filters:
        tests = [t for t in tests if any(f in t for f in a.filters)]
    with tempfile.TemporaryDirectory(prefix='lxlbundle_') as linked:
        if EXPECT and not a.no_bundle:
            # a build takes one core where a test's runs take several: more builds at once
            link(tests, lxlc, linked, max(a.j, os.cpu_count() or 4) // 2 or 1)
        with ThreadPoolExecutor(max_workers=a.j) as ex:
            results = list(ex.map(lambda p: one(p, lxlc), tests))
    count = collections.Counter(r[1] for r in results)
    reasons = collections.Counter()
    for rel, kind, why in results:
        if kind == 'pass' and why:
            print('%s: %s' % (rel, why))
        if kind == 'differ':
            print('DIFFER %s: %s' % (rel, why))
        elif kind == 'unsupported':
            reasons[why.split(' (C line')[0].split(' (runtime header')[0]] += 1
            if a.v:
                print('unsupported %s: %s' % (rel, why))
    if reasons:
        print('unsupported, by reason:')
        for why, n in reasons.most_common(15):
            print('  %4d  %s' % (n, why))
    parts = [] if a.filters else runtime_parts(lxlc)
    for why in parts:
        print('DIFFER runtime parts: ' + why)
    print('native: %d pass, %d differ, %d unsupported, %d total%s' % (
        count['pass'], count['differ'], count['unsupported'], len(results) - count['skip'],
        ' (%d skipped: rejected by the compiler or a library missing)' % count['skip'] if count['skip'] else '')
        + ('; runtime parts: %s' % ('%d failed' % len(parts) if parts else 'ok') if not a.filters else ''))
    sys.exit(1 if count['differ'] or parts else 0)


if __name__ == '__main__':
    main()
