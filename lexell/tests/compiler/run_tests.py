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
through tools/cbuild.py (lxlc --emit-c-json, extra flags, cached gcc).

cells() covers Linux x64 native --cells: tests/run/native_inline_alloc with LXL_CHECK on/off,
the gs:[RT_CTX_SELF] encoding,
tests/compiler/cells/*.lxl fixtures, native --cells restrictions and LXL_RCSTAT refusal."""
import glob, importlib.util, os, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
import cbuild  # noqa: E402
spec = importlib.util.spec_from_file_location('conformance', os.path.join(HERE, '..', 'run.py'))
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


def optimised():
    """opt/*.lxl: built -O natively and through C, with the inliner as it is and off (a callee
    that stays a call changes what the loop passes and the registers meet); each build must
    print the expected lines."""
    odir = os.path.join(HERE, 'opt')
    bad, n = [], 0
    for f in sorted(os.listdir(odir)):
        if not f.endswith('.lxl') or (args and not any(a in 'opt/' + f for a in args)):
            continue
        n += 1
        path = os.path.join(odir, f)
        want = ''.join(l + '\n' for l in runner.parse_directives(path)['expect'])
        with tempfile.TemporaryDirectory(prefix='lxlopt_') as tmp:
            exe = os.path.join(tmp, 'p')
            for flags, inline in [(['-O'], None), (['-O'], '0'), (['--c', '-O'], None), (['--c', '-O'], '0')]:
                env = dict(os.environ, LXL_NOCACHE='1')
                env.pop('LXL_INLINE', None)
                if inline is not None:
                    env['LXL_INLINE'] = inline
                how = f"{' '.join(flags)}{' LXL_INLINE=0' if inline else ''}"
                r = subprocess.run([cbuild.LXLC, path, *flags, '-o', exe], capture_output=True, text=True, env=env)
                if r.returncode:
                    bad.append(f"{f} ({how}): build failed: {r.stderr.strip()[:300]}")
                    continue
                r = subprocess.run([exe], capture_output=True, text=True, timeout=10, env=dict(env, LXL_CHECK='1'))
                if r.stdout != want or r.returncode:
                    bad.append(f"{f} ({how}): exit {r.returncode}, stdout {r.stdout!r} (want {want!r})")
    for m in bad:
        print(f"FAIL opt/{m}")
    print(f"== tests/compiler/opt: {n - len({m.split()[0] for m in bad})} passed, {len({m.split()[0] for m in bad})} failed")
    return bad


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
                'LXL_URING', 'LXL_HELPERS', 'LXL_CHECK', 'LXL_HASH_SEED', 'LXL_SPIN_US', 'LXL_MWAIT', 'LXL_THP', 'LXL_NOCACHE',
                '--cells']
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


def fixed_array_ast():
    """Keep the existing bracket forms distinct from fixed-array syntax."""
    path = os.path.join(HERE, 'ast', 'fixed_array.lxl')
    r = subprocess.run([cbuild.LXLC, '--dump-ast', path], capture_output=True, text=True)
    if r.returncode or r.stderr:
        return r.stderr.strip()[:300] or f'exit {r.returncode}'
    snippets = [
        'name=grow var=false\n          ty: arr -\n',
        'name=borrowed var=false\n          ty: ref - mut=false\n            t: arr -\n',
        'name=slice var=false\n          ty: slice - mut=false\n',
        'name=fixed var=false\n          ty: fixed 1\n',
        'name=ref var=false\n          ty: ref - mut=false\n            t: fixed 1\n',
        'count: int 1 v=2 neg=false',
        'e: arrlit 2\n              items: [2]',
        'e: repeat 3\n              e: bin 4 op=+',
        'count: int 5 v=3 neg=false',
    ]
    for snippet in snippets:
        if snippet not in r.stdout:
            return f'missing AST shape {snippet!r}'


def extern_record_layout():
    """Check an ABI record against the offsets and size used by an external caller."""
    path = os.path.join(HERE, '..', 'run', 's04_extern_value_record.lxl')
    r = subprocess.run([cbuild.LXLC, path, '--emit-c'], capture_output=True, text=True)
    if r.returncode:
        return r.stderr.strip()[:300]
    abi = 'struct S0_s04_extern_value_record_KernelAbiExample'
    asserts = '\n#include <stddef.h>\n'
    for field, off in [('marker', 0), ('counter', 8), ('flags', 16)]:
        asserts += f'_Static_assert(offsetof({abi}, f_{field}) == {off}, "{field} offset");\n'
    asserts += f'_Static_assert(sizeof({abi}) == 24 && _Alignof({abi}) == 8, "record layout");\n'
    r = subprocess.run(['gcc', '-std=gnu11', '-fsyntax-only', '-x', 'c', '-'],
                       input=r.stdout + asserts, capture_output=True, text=True)
    if r.returncode:
        return r.stderr.strip()[:300] or f'gcc exited {r.returncode}'


def extern_fixed_array_layout():
    """Verify C ABI sizeof/offsetof/alignof for extern value records containing [N]T fields."""
    import re
    src = """
pub type KernelMsg = extern value record {
    pub op: u32
    pub tag: byte
    pub payload: [48]byte
    pub cookie: u64
}
pub type SpscRing = extern value record {
    pub head: u32
    pub tail: u32
    pub pad: [56]byte
    pub slots: [256]KernelMsg
}
fn main() {
    let m = KernelMsg{op: 0, tag: byte(0), payload: [byte(0); 48], cookie: 0}
    let r = SpscRing{head: 0, tail: 0, pad: [byte(0); 56], slots: [m; 256]}
    let _ = r.slots[0].cookie
}
"""
    with tempfile.TemporaryDirectory(prefix='lxlextfixed_') as tmp:
        p = os.path.join(tmp, 'abi.lxl')
        with open(p, 'w') as f:
            f.write(src)
        r = subprocess.run([cbuild.LXLC, p, '--emit-c'], capture_output=True, text=True)
        if r.returncode:
            return r.stderr.strip()[:300]
    m_msg = re.search(r'struct (S\d+_\w+_KernelMsg)\s*\{', r.stdout)
    m_ring = re.search(r'struct (S\d+_\w+_SpscRing)\s*\{', r.stdout)
    if not m_msg or not m_ring:
        return "missing generated KernelMsg or SpscRing struct in emitted C"
    km = f"struct {m_msg.group(1)}"
    sr = f"struct {m_ring.group(1)}"
    # KernelMsg: op(0..4), tag(4..5), payload(5..53), pad(53..56), cookie(56..64) => sizeof 64, align 8
    # SpscRing: head(0..4), tail(4..8), pad(8..64), slots(64..64+256*64) => sizeof 16448, align 8
    asserts = (
        "\n#include <stddef.h>\n"
        f'_Static_assert(offsetof({km}, f_op) == 0, "km op");\n'
        f'_Static_assert(offsetof({km}, f_tag) == 4, "km tag");\n'
        f'_Static_assert(offsetof({km}, f_payload) == 5, "km payload");\n'
        f'_Static_assert(offsetof({km}, f_cookie) == 56, "km cookie");\n'
        f'_Static_assert(sizeof({km}) == 64 && _Alignof({km}) == 8, "km size/align");\n'
        f'_Static_assert(offsetof({sr}, f_head) == 0, "sr head");\n'
        f'_Static_assert(offsetof({sr}, f_tail) == 4, "sr tail");\n'
        f'_Static_assert(offsetof({sr}, f_pad) == 8, "sr pad");\n'
        f'_Static_assert(offsetof({sr}, f_slots) == 64, "sr slots");\n'
        f'_Static_assert(sizeof({sr}) == 64 + 256 * 64 && _Alignof({sr}) == 8, "sr size/align");\n'
    )
    res = subprocess.run(['gcc', '-std=gnu11', '-fsyntax-only', '-x', 'c', '-'],
                         input=r.stdout + asserts, capture_output=True, text=True)
    if res.returncode:
        return res.stderr.strip()[:300] or f'gcc exited {res.returncode}'


def bitmask_bounds_elision():
    """Verify via --emit-c that rt_idx is elided iff 0 <= MASK < N."""
    import re
    src = """
const MASK = 15
fn elided_lit(a: &[16]int, i: int): int { return a[i & 15] }
fn elided_rev(a: &[16]int, i: int): int { return a[15 & i] }
fn elided_const(a: &[16]int, i: int): int { return a[i & MASK] }
fn elided_expr(a: &[16]int, i: int): int { return a[i & ((1 << 4) - 1)] }
fn checked_ge(a: &[16]int, i: int): int { return a[i & 16] }
fn checked_neg(a: &[16]int, i: int): int { return a[i & -1] }
fn checked_shadow(a: &[16]int, i: int): int {
    var MASK = 3
    return a[i & MASK]
}
fn checked_zero(a: &[0]int, i: int): int { return a[i & 0] }
fn main() {
    let a = [0; 16]
    let z = [0; 0]
    let a0 = elided_lit(&a, 0) + elided_rev(&a, 0) + elided_const(&a, 0) + elided_expr(&a, 0)
    if false {
        let b0 = checked_ge(&a, 0) + checked_neg(&a, 0) + checked_shadow(&a, 0) + checked_zero(&z, 0)
        println(intToStr(a0 + b0))
    }
}
"""
    with tempfile.TemporaryDirectory(prefix='lxlmask_') as tmp:
        p = os.path.join(tmp, 'mask.lxl')
        with open(p, 'w') as f:
            f.write(src)
        r = subprocess.run([cbuild.LXLC, p, '--emit-c'], capture_output=True, text=True)
        if r.returncode:
            return r.stderr.strip()[:300]
    csrc = r.stdout
    for fn, want_elided in [
        ('elided_lit', True), ('elided_rev', True), ('elided_const', True), ('elided_expr', True),
        ('checked_ge', False), ('checked_neg', False), ('checked_shadow', False), ('checked_zero', False),
    ]:
        m = re.search(rf'static int64_t f\d+_\w+_{fn}\([^)]*\)\s*\{{(.*?)\n\}}', csrc, re.DOTALL)
        if not m:
            return f"missing emitted C function {fn}"
        has_rt_idx = 'rt_idx(' in m.group(1)
        if want_elided and has_rt_idx:
            return f"{fn}: expected rt_idx to be elided, got:\n{m.group(1)}"
        if not want_elided and not has_rt_idx:
            return f"{fn}: expected rt_idx to be emitted, got:\n{m.group(1)}"


bad_ast = fixed_array_ast()
if bad_ast:
    print(f"FAIL fixed_array_ast: {bad_ast}")
else:
    print("== tests/compiler/fixed_array_ast: passed")
bad_abi = extern_record_layout()
if bad_abi:
    print(f"FAIL extern_record_layout: {bad_abi}")
else:
    print("== tests/compiler/extern_record_layout: passed")
bad_fixed_abi = extern_fixed_array_layout()
if bad_fixed_abi:
    print(f"FAIL extern_fixed_array_layout: {bad_fixed_abi}")
else:
    print("== tests/compiler/extern_fixed_array_layout: passed")
bad_mask = bitmask_bounds_elision()
if bad_mask:
    print(f"FAIL bitmask_bounds_elision: {bad_mask}")
else:
    print("== tests/compiler/bitmask_bounds_elision: passed")


def cells():
    """Linux x64 native --cells: inline alloc/free under LXL_CHECK on/off, GS bytes."""
    if not (sys.platform.startswith('linux') and os.uname().machine in ('x86_64', 'amd64')):
        return None
    with tempfile.TemporaryDirectory(prefix='lxlcell_') as tmp:
        def build(src, name, *flags):
            try:
                return cbuild.build_lxl(src, os.path.join(tmp, name), extra_args=flags, lxlc=cbuild.LXLC,
                                        cwd=tmp, timeout=90, backend='native')
            except subprocess.TimeoutExpired:
                return 1, '', 'compile timeout'
        def run(name, check):
            return subprocess.run([os.path.join(tmp, name)], capture_output=True, text=True, timeout=30,
                                  env=dict(os.environ, LXL_CHECK=check))
        alloc = os.path.join(HERE, '..', 'run', 'native_inline_alloc.lxl')
        rc, out, err = build(alloc, 'a', '--cells', '-O')
        if rc:
            return [f"native_inline_alloc --cells build failed: {(out + err).strip()[:300]}"]
        if b'\x65\x48\x8b\x14\x25' not in open(os.path.join(tmp, 'a'), 'rb').read():
            return ["no gs:[RT_CTX_SELF] load (65 48 8b 14 25) in the --cells ELF"]
        d = runner.parse_directives(alloc)
        want = ''.join(l + '\n' for l in d['expect'])
        for check in ('1', '0'):
            r = run('a', check)
            if r.returncode != d['exit'] or r.stdout != want:
                return [f"native_inline_alloc LXL_CHECK={check}: exit {r.returncode}, stdout {r.stdout!r} (want {want!r}): {r.stderr.strip()[:200]}"]
        fails = []
        # tests/compiler/cells/*.lxl: // error: must be rejected by the default native
        # compile; otherwise inferred cell mode (no flag) with and without -O runs,
        # under LXL_CHECK=0, LXL_CHECK=1 and the keys/io_uring-off fallback.
        cdir = os.path.join(HERE, 'cells')
        fixtures = sorted(glob.glob(os.path.join(cdir, '*.lxl'))) if os.path.isdir(cdir) else []
        shadow = os.path.join(cdir, 'module_shadow')
        roots = {os.path.join(shadow, 'main.lxl'): shadow,
                 os.path.join(shadow, 'shadow_main.lxl'): os.path.join(shadow, 'shadow')}
        for path in fixtures + list(roots):
            lib_flags = ('-L', roots[path]) if path in roots else ()
            rel = os.path.relpath(path, HERE)
            d = runner.parse_directives(path)
            with tempfile.TemporaryDirectory(prefix='lxlcellfix_', dir=tmp) as ftmp:
                if d['error']:
                    rc, out, err = build(path, os.path.relpath(os.path.join(ftmp, 'p'), tmp), *lib_flags)
                    msg = (out or '') + (err or '')
                    if rc == 0:
                        fails.append(f"{rel}: compiled, but an error was expected")
                    elif rc != 1:
                        fails.append(f"{rel}: unexpected compiler exit {rc}: {msg.strip()[:200]}")
                    elif err.strip() == 'compile timeout' and not out:
                        fails.append(f"{rel}: compile timeout")
                    else:
                        low = msg.lower()
                        for want in d['error']:
                            alts = [w.strip().lower() for w in want.split('|')]
                            if not any(w in low for w in alts):
                                fails.append(f"{rel}: message lacks {want!r}; got: {msg.strip()[:200]}")
                    continue
                want = ''.join(l + '\n' for l in d['expect'])
                werr = ''.join(l + '\n' for l in d['stderr'])
                timeout = d['timeout'] or 10
                for tag, flags in (('', ()), ('-O', ('-O',))):
                    fname = 'p_O' if flags else 'p'
                    rc, out, err = build(path, os.path.relpath(os.path.join(ftmp, fname), tmp), *lib_flags, *flags)
                    if rc:
                        fails.append(f"{rel} {tag or 'default'}: build failed: {(out + err).strip()[:300]}")
                        continue
                    exe = os.path.join(ftmp, fname)
                    envs = [
                        ('LXL_CHECK=0', {'LXL_CHECK': '0'}),
                        ('LXL_CHECK=1', {'LXL_CHECK': '1'}),
                        ('LXL_CHECK=1 LXL_URING=0', {'LXL_CHECK': '1', 'LXL_URING': '0'}),
                        ('LXL_CHECK=1 LXL_MWAIT=0', {'LXL_CHECK': '1', 'LXL_MWAIT': '0'}),
                        ('LXL_CHECK=1 LXL_CELL_KEYS=0 LXL_URING=0',
                         {'LXL_CHECK': '1', 'LXL_CELL_KEYS': '0', 'LXL_URING': '0'}),
                    ]
                    if os.path.basename(path) == 'spin_multiwait.lxl':
                        envs += [
                            ('LXL_CHECK=1 LXL_MWAIT=1', {'LXL_CHECK': '1', 'LXL_MWAIT': '1'}),
                            ('LXL_CHECK=1 LXL_CPU=v3', {'LXL_CHECK': '1', 'LXL_CPU': 'v3'}),
                            ('LXL_CHECK=1 LXL_CPU=no-mwaitx', {'LXL_CHECK': '1', 'LXL_CPU': 'no-mwaitx'}),
                        ]
                    for env_name, extra in envs:
                        try:
                            r = subprocess.run([exe], capture_output=True, text=True, errors='replace',
                                               timeout=timeout, cwd=ftmp, env=dict(os.environ, **extra))
                        except subprocess.TimeoutExpired:
                            fails.append(f"{rel} {tag or 'default'} {env_name}: run timeout after {timeout}s")
                            continue
                        bad = None
                        if r.stdout != want:
                            bad = f"stdout {r.stdout!r} (want {want!r})"
                        elif r.returncode != d['exit']:
                            bad = f"exit {r.returncode} (want {d['exit']})"
                        elif d['stderr'] and r.stderr != werr:
                            bad = f"stderr {r.stderr!r} (want {werr!r})"
                        if bad:
                            detail = f": {r.stderr.strip()[:200]}" if bad.startswith(('stdout', 'exit')) and r.stderr.strip() else ''
                            fails.append(f"{rel} {tag or 'default'} {env_name}: {bad}{detail}")

        # CLI: --cells is native Linux x64 only, and LXL_RCSTAT is refused for a cell program.
        probe = os.path.join(tmp, 'probe.lxl')
        with open(probe, 'w') as f:
            f.write('fn main() { }\n')
        py = cbuild.lxlc_argv(cbuild.LXLC)
        def cli(args, env=None):
            try:
                return subprocess.run(py + args, capture_output=True, text=True, errors='replace',
                                      timeout=90, cwd=tmp, env=env)
            except subprocess.TimeoutExpired:
                return None
        for flag, extra in (
            ('--c', ('--c',)),
            ('--emit-c', ('--emit-c',)),
            ('--emit-c-json', ('--emit-c-json',)),
            ('--emit-obj', ('--emit-obj',)),
            ('--kernel', ('--kernel',)),
            ('--wasm', ('--wasm',)),
            ('--target win64', ('--target', 'win64')),
        ):
            r = cli([probe, '--cells', *extra, '-o', os.path.join(tmp, 'rejected')])
            if r is None:
                fails.append(f"cli --cells {flag}: compile timeout")
                continue
            msg = (r.stdout + r.stderr).lower()
            if r.returncode != 1 or 'requires the native linux backend' not in msg:
                fails.append(f"cli --cells {flag}: exit {r.returncode}, output {msg.strip()[:200]!r}")
        for mode in ('1', 'sites'):
            r = cli([probe, '--cells', '-o', os.path.join(tmp, 'rc_' + mode)],
                    env=dict(os.environ, LXL_RCSTAT=mode))
            if r is None:
                fails.append(f"cli LXL_RCSTAT={mode} --cells: compile timeout")
                continue
            msg = (r.stdout + r.stderr).lower()
            if r.returncode != 1 or 'lxl_rcstat cannot be used for a cell program' not in msg:
                fails.append(f"cli LXL_RCSTAT={mode} --cells: exit {r.returncode}, output {msg.strip()[:200]!r}")
        return fails

bad_cli = cli()
for m in bad_cli:
    print(f"FAIL cli {m}")
print(f"== tests/compiler/cli: {3 - len(bad_cli)} passed, {len(bad_cli)} failed")
bad_os = opt_size()
for m in bad_os:
    print(f"FAIL opt_size {m}")
print(f"== tests/compiler/opt_size: {1 - len(bad_os)} passed, {len(bad_os)} failed")
bad_opt = optimised()
bad_cells = cells()
if bad_cells is None:
    print("== tests/compiler/cells: skipped (Linux x64 only)")
else:
    for m in bad_cells:
        print(f"FAIL cells {m}")
    print(f"== tests/compiler/cells: {0 if bad_cells else 1} passed, {len(bad_cells)} failed")
sys.exit(status or (1 if bad or bad_cli or bad_os or bad_cells or bad_abi or bad_fixed_abi or bad_mask or bad_ast or bad_opt else 0))
