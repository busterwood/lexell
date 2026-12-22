"""Many tests in one binary, by area (regex_*, http_*, ...), so what they import is compiled
once for the area in place of once a test. Each test still runs as a process of its own:
`bundle INDEX`. Used by lib/run_tests.py and tests/run_native.py.

A test goes in a bundle only if it can be turned into a module without changing what it
means: one `fn main() {`, no args(), no // error:, // serial: or // stderr: (a bundled module
has another file name, which a runtime error's message shows), and the libraries it // needs:
installed; tests are bundled only with others that need the same ones. The runner
must build a test that fails in a bundle on its own and judge it by that, so a bundle can
never make a test fail; what it can do is hide a failure that needs the program to be alone,
which is why the compiler's own tests are not bundled.
"""
import collections, glob, os, re, subprocess, tempfile

MAIN_LINE = re.compile(r'^\s*(?:pub\s+)?fn\s+main\b')
REL_IMPORT = re.compile(r'^(\s*import\s+")(\.\.?/[^"]+)(".*)$')
ALONE = re.compile(r'^\s*//\s*(error|serial|stderr):')
NEEDS = re.compile(r'^\s*//\s*needs:\s*(\S+)', re.M)
LIBDIRS = ['/usr/lib/x86_64-linux-gnu', '/lib/x86_64-linux-gnu', '/usr/lib64', '/usr/lib', '/usr/local/lib', '/lib']
ARGS = re.compile(r'\bargs\s*\(')
ENTRY = '_lxl_bundle_run'
MOST = 40           # tests in one binary: beyond this the areas would not build side by side
FEW = 4             # an area of fewer tests shares a binary with other small areas


def area(path):
    return os.path.basename(path)[:-len('.lxl')].split('_')[0]


def source(path):
    """The test's text if it can be bundled, else None."""
    if os.path.basename(path) == 'main.lxl':
        return None                                 # a program of several files
    with open(path, encoding='utf-8') as f:
        src = f.read()
    mains = 0
    for line in src.splitlines():
        if ALONE.match(line):
            return None
        if MAIN_LINE.match(line):
            if line.strip() != 'fn main() {':
                return None
            mains += 1
        elif not line.lstrip().startswith('//'):
            if ARGS.search(line) or (line.startswith('import "./') or line.startswith('import "../')) and not REL_IMPORT.match(line):
                return None
    return src if mains == 1 else None


def groups(paths):
    """(bundles, alone): lists of paths to link together, and the paths that cannot be."""
    by = collections.defaultdict(list)
    alone = []
    for p in sorted(paths):
        src = source(p)
        if src is None:
            alone.append(p)
            continue
        # a Cell program gets another runtime: its tests are not mixed with the rest
        cells = bool(re.search(r'^import "cell"', src, re.M))
        needs = tuple(sorted(NEEDS.findall(src)))
        if any(not any(glob.glob(os.path.join(d, 'lib%s.so*' % n)) for d in LIBDIRS) for n in needs):
            alone.append(p)                         # the runner skips it, as it does today
            continue
        by[((cells, needs), area(p))].append(p)
    small = collections.defaultdict(list)
    out = []
    for (kind, name), ps in sorted(by.items()):
        if len(ps) < FEW:
            small[kind] += ps
        else:
            out += [ps[i:i + MOST] for i in range(0, len(ps), MOST)]
    for ps in small.values():
        out += [ps[i:i + MOST] for i in range(0, len(ps), MOST)]
    return out, alone


def as_module(path, into):
    """The test as a module in directory `into`, its line numbers kept."""
    here = os.path.dirname(os.path.abspath(path))
    out = []
    for line in source(path).splitlines():
        if MAIN_LINE.match(line):
            line = line.replace('fn main() {', 'pub fn %s() {' % ENTRY, 1)
        m = REL_IMPORT.match(line)
        if m:
            rel = os.path.relpath(os.path.normpath(os.path.join(here, m.group(2))), into)
            line = m.group(1) + (rel if rel.startswith('..') else './' + rel) + m.group(3)
        out.append(line)
    return '\n'.join(out) + '\n'


def build(paths, lxlc, into, flags=(), timeout=600):
    """Links paths into binaries under `into`: a list of (path, exe, index). A set that does
    not build is halved until what is left does, or is one test: that one gets exe None."""
    if len(paths) == 1:
        return [(paths[0], None, 0)]
    d = tempfile.mkdtemp(prefix='b_', dir=into)
    driver = []
    calls = []
    for i, p in enumerate(paths):
        with open(os.path.join(d, 't%d.lxl' % i), 'w', encoding='utf-8') as f:
            f.write(as_module(p, d))
        driver.append('import "./t%d"' % i)
        calls.append('    if k == "%d" {\n        t%d.%s()\n        return\n    }' % (i, i, ENTRY))
    driver += ['', 'fn main() {', '    let argv = args()', '    let k = &argv[1]'] + calls + \
        ['    eprintln("bundle: no test " + k)', '    exit(2)', '}', '']
    main = os.path.join(d, 'driver.lxl')
    with open(main, 'w', encoding='utf-8') as f:
        f.write('\n'.join(driver))
    exe = os.path.join(d, 'bundle')
    try:
        ok = subprocess.run([lxlc, main, '--native', *flags, '-o', exe], capture_output=True,
                            timeout=timeout, cwd=d).returncode == 0
    except subprocess.TimeoutExpired:
        ok = False
    if ok:
        return [(p, exe, i) for i, p in enumerate(paths)]
    half = len(paths) // 2
    return build(paths[:half], lxlc, into, flags, timeout) + build(paths[half:], lxlc, into, flags, timeout)
