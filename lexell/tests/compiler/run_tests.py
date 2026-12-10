#!/usr/bin/env python3
"""Runs the compiler tests (run, error, unit here) with the conformance runner
(../run.py, same directives); pass --conformance to run the conformance suite
as well. Extra arguments are filters. The compiler is $LXLC, else
compiler/out/lxlc.

These were the reference compiler's own tests (compiler choices and runtime
limits rather than the spec), kept when ref was retired (archive/obx-ref/).
unit/ holds run tests that need C flags (`// cflags: -DRT_STR_MAX=64` lowers a
runtime limit so that a test does not need gigabytes; `// cflags: -msse4.1` builds
for a newer CPU); one whose `// needs:` library is missing passes. They are built here
through tools/cbuild.py (lxlc --emit-c-json, extra flags, cached gcc)."""
import importlib.util, os, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
import cbuild  # noqa: E402
spec = importlib.util.spec_from_file_location('conformance', os.path.join(HERE, '..', 'run.py'))
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


def unit(path):
    if runner.missing_lib(path):
        return None
    d = runner.parse_directives(path)
    flags = [w for l in open(path) if l.startswith('// cflags:') for w in l.split(':', 1)[1].split()]
    with tempfile.TemporaryDirectory(prefix='lxlunit_') as tmp:
        exe = os.path.join(tmp, 'p')
        rc, _, err = cbuild.build_lxl(path, exe, cflags=flags)
        if rc:
            return f"build failed: {err.strip()[:300]}"
        r = subprocess.run([exe], capture_output=True, text=True, timeout=10,
                           env=dict(os.environ, LXL_CHECK='1'))
    want = ''.join(l + '\n' for l in d['expect'])
    if r.stdout != want or r.returncode != d['exit']:
        return f"exit {r.returncode} (want {d['exit']}), stdout {r.stdout!r} (want {want!r}): {r.stderr[:200]}"


args = [a for a in sys.argv[1:] if a != '--conformance']
status = 0
roots = [HERE] + ([runner.HERE] if '--conformance' in sys.argv else [])
for root in roots:
    runner.HERE = root
    sys.argv = [sys.argv[0], '--compiler', cbuild.LXLC] + args
    print(f"== {os.path.relpath(root, os.path.join(HERE, '..', '..'))}")
    try:
        runner.main()
    except SystemExit as e:
        status = status or e.code
udir = os.path.join(HERE, 'unit')
units = sorted(f for f in os.listdir(udir)
               if f.endswith('.lxl') and (not args or any(a in 'unit/' + f for a in args)))
bad = [(f, m) for f in units for m in [unit(os.path.join(udir, f))] if m]
for f, m in bad:
    print(f"FAIL unit/{f}: {m}")
print(f"== tests/compiler/unit: {len(units) - len(bad)} passed, {len(bad)} failed")


def cli():
    """--help and -h: the full help on stdout, exit 0; a usage error: stderr, exit 1, points at --help."""
    bad = []
    for flag in ('--help', '-h'):
        r = subprocess.run([cbuild.LXLC, flag], capture_output=True, text=True)
        need = ['usage: lxlc', '-Os', '--run', '--emit-c-json', '--borrow-report', '-L dir', 'LXL_LIB', 'TMPDIR', 'LXL_NOBORROW',
                'LXL_RCSTAT', 'LXL_NATIVE_IR', 'LXL_NATIVE_MAP', 'LXL_INLINE', 'LXL_CSE', 'LXL_LOOPS', 'LXL_STRS',
                'LXL_PAR', 'LXL_URING', 'LXL_HELPERS', 'LXL_CHECK', 'LXL_HASH_SEED', 'LXL_SPIN_US', 'LXL_THP', 'LXL_NOCACHE']
        miss = [w for w in need if w not in r.stdout]
        if r.returncode or r.stderr or miss:
            bad.append(f"{flag}: exit {r.returncode}, stderr {r.stderr[:80]!r}, missing {miss}")
    r = subprocess.run([cbuild.LXLC], capture_output=True, text=True)
    if r.returncode != 1 or r.stdout or '--help' not in r.stderr:
        bad.append(f"no arguments: exit {r.returncode}, stdout {r.stdout[:80]!r}, stderr {r.stderr[:80]!r}")
    return bad


def opt_size():
    """Verify -Os compiles, matches -O output under LXL_CHECK=1, shrinks native binaries, and passes -Os to gcc."""
    lines = [
        'import "strings"',
        'fn tiny(a: int, b: int): int { return a + b }',
    ]
    for k in range(30):
        lines.append(
            f'fn f{k}(a: int, b: int, s: mut &str): int {{\n'
            f'    let v = tiny(a, {k}) + b\n'
            f'    if v % 2 == 0 {{ s.addByte(byte(65 + (v % 26))) }}\n'
            f'    return v * 3\n'
            f'}}'
        )
    stmts = []
    for k in range(30):
        for j in range(4):
            stmts.append(f'        let t_{k}_{j} = f{k}(i + {j}, i + {j + 1}, mut &s)')
            stmts.append(f'        total += t_{k}_{j}')
    lines.append(
        'fn main() {\n'
        '    var s = ""\n'
        '    var total = 0\n'
        '    for i in 0..10 {\n'
        + '\n'.join(stmts) + '\n'
        '    }\n'
        '    println(intToStr(total) + ":" + intToStr(len(s)))\n'
        '}'
    )
    src = '\n'.join(lines) + '\n'
    with tempfile.TemporaryDirectory(prefix='lxlos_') as tmp:
        p = os.path.join(tmp, 'p.lxl')
        with open(p, 'w') as f:
            f.write(src)
        b_o = os.path.join(tmp, 'p_O')
        b_os = os.path.join(tmp, 'p_Os')
        b_oss = os.path.join(tmp, 'p_Os_strip')
        for flag, out in (('-O', b_o), ('-Os', b_os), ('-Os', b_oss)):
            extra = ['--strip'] if out == b_oss else []
            r = subprocess.run([cbuild.LXLC, p, flag] + extra + ['-o', out], capture_output=True, text=True)
            if r.returncode != 0:
                return [f"build {flag} {extra} failed: {r.stderr.strip()[:200]}"]
        ro = subprocess.run([b_o], capture_output=True, text=True, env=dict(os.environ, LXL_CHECK='1'))
        ros = subprocess.run([b_os], capture_output=True, text=True, env=dict(os.environ, LXL_CHECK='1'))
        if ro.returncode != 0 or ros.returncode != 0 or ro.stdout != ros.stdout:
            return [f"run mismatch: -O ({ro.returncode}, {ro.stdout!r}) vs -Os ({ros.returncode}, {ros.stdout!r})"]
        so, sos, soss = os.path.getsize(b_o), os.path.getsize(b_os), os.path.getsize(b_oss)
        if not (soss < sos < so):
            return [f"expected stripped -Os < -Os < -O, got {soss} / {sos} / {so}"]
        rj = subprocess.run([cbuild.LXLC, p, '-Os', '--emit-c-json'], capture_output=True, text=True)
        if rj.returncode != 0 or '"-Os"' not in rj.stdout:
            return [f"--emit-c-json -Os missing -Os in cmd: {rj.returncode} {rj.stdout[:200]!r}"]
    return []


bad_cli = cli()
for m in bad_cli:
    print(f"FAIL cli {m}")
print(f"== tests/compiler/cli: {3 - len(bad_cli)} passed, {len(bad_cli)} failed")
bad_os = opt_size()
for m in bad_os:
    print(f"FAIL opt_size {m}")
print(f"== tests/compiler/opt_size: {1 - len(bad_os)} passed, {len(bad_os)} failed")
sys.exit(status or (1 if bad or bad_cli or bad_os else 0))
