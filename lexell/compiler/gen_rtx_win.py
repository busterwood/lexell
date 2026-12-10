#!/usr/bin/env python3
"""Builds the Windows x64 native runtime (native/rt_win.c and native/math.c)
and writes compiler/rtx_win.lxl: COFF sections, relocations, symbols, external
KERNEL32 imports, and native/lxlrt.h for --target win64.

    python3 lexell/compiler/gen_rtx_win.py
    python3 lexell/compiler/gen_rtx_win.py --check
"""
import ast
import os
import re
import struct
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
NAT = os.path.join(HERE, 'native')
OUT = os.path.join(HERE, 'rtx_win.lxl')
CC = 'x86_64-w64-mingw32-gcc'

CFLAGS = [
    '-O2', '-march=x86-64-v3', '-mmove-max=128', '-mstore-max=128',
    '-ffp-contract=off', '-falign-functions=64', '-falign-loops=32',
    '-std=gnu11', '-ffreestanding', '-fno-builtin', '-nostdlib', '-fno-pic',
    '-fno-stack-protector', '-fno-asynchronous-unwind-tables',
    '-fno-tree-loop-distribute-patterns', '-mno-stack-arg-probe',
    '-fno-common', '-ffunction-sections', '-fdata-sections',
    '-Wall', '-Wno-builtin-declaration-mismatch', '-Werror',
]

TEXT_ADDR = 0x401000
DATA_ADDR = 0x40000000  # placeholder; win64 link lays out data right after .idata

# The DLL each imported function comes from: Winsock's socket calls, and everything else
# KERNEL32 (the runtime is freestanding and uses no other library).
WS2 = {'WSAStartup', 'WSACleanup', 'WSAGetLastError', 'socket', 'connect', 'bind', 'listen',
       'accept', 'send', 'recv', 'shutdown', 'closesocket', 'setsockopt', 'getsockopt',
       'getpeername', 'getsockname', 'ioctlsocket', 'getaddrinfo', 'freeaddrinfo',
       'select', 'setsockopt', 'getsockopt', 'bind', 'listen', 'accept', 'connect', 'send',
       'recv', 'sendto', 'recvfrom', 'shutdown', 'closesocket', 'WSAGetLastError'}
DLL_NAMES = ['KERNEL32.dll', 'WS2_32.dll', 'advapi32.dll']

ADVAPI32 = {'SystemFunction036'}

def dll_index(name):
    if name in WS2:
        return 1
    if name in ADVAPI32:
        return 2
    return 0

K_CODE, K_RODATA, K_DATA, K_BSS = 0, 1, 2, 3
R_64, R_PC32, R_32, R_32S = 1, 2, 10, 11

# COFF flags & relocations
IMAGE_FILE_AMD64 = 0x8664
SCN_CNT_CODE = 0x00000020
SCN_CNT_INIT = 0x00000040
SCN_CNT_UNINIT = 0x00000080
SCN_LNK_INFO = 0x00000200
SCN_LNK_REMOVE = 0x00000800
SCN_LNK_NRELOC_OVFL = 0x01000000
SCN_MEM_DISCARDABLE = 0x02000000
SCN_MEM_EXEC = 0x20000000
SCN_MEM_READ = 0x40000000
SCN_MEM_WRITE = 0x80000000

SYM_CLASS_EXTERNAL = 2
SYM_CLASS_STATIC = 3
SYM_CLASS_WEAK_EXT = 105

REL_ADDR64 = 1
REL_ADDR32 = 2
REL_ADDR32NB = 3
REL_REL32 = 4
REL_REL32_1 = 5
REL_REL32_2 = 6
REL_REL32_3 = 7
REL_REL32_4 = 8
REL_REL32_5 = 9

DROP_PREFIX = ('.pdata', '.xdata', '.eh_frame', '.comment', '.drectve', '.debug', '.llvm_addrsig')


def fail(msg):
    sys.exit('gen_rtx_win.py: ' + msg)


def run(cmd):
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        fail(f"{' '.join(cmd)} failed:\n{r.stdout}{r.stderr}")
    return r.stdout


def cstr(b, off):
    return b[off:b.index(b'\0', off)].decode('utf-8', errors='replace')


class CoffObj:
    def __init__(self, name, b):
        self.name = name
        mach, nsec, _ts, sym_off, nsym, opt_sz, _chars = struct.unpack_from('<HHIIIHH', b, 0)
        if mach != IMAGE_FILE_AMD64:
            fail(f'{name}: not an AMD64 COFF object (machine={mach:#x})')
        strtab_off = sym_off + nsym * 18
        strtab = b[strtab_off:] if strtab_off < len(b) else b'\x04\x00\x00\x00'

        def read_name(raw):
            if raw[:4] == b'\x00\x00\x00\x00':
                off = struct.unpack_from('<I', raw, 4)[0]
                return cstr(strtab, off)
            return raw.split(b'\0', 1)[0].decode('utf-8', errors='replace')

        self.secs = []
        sh_off = 20 + opt_sz
        for i in range(nsec):
            nm_raw, vsz, _va, rsz, roff, rel_off, _ln_off, nrel, _nln, chars = struct.unpack_from(
                '<8sIIIIIIHHI', b, sh_off + i * 40
            )
            sname = read_name(nm_raw)
            al_bits = (chars >> 20) & 0xF
            align = 1 << (al_bits - 1) if al_bits > 0 else 16
            is_bss = (chars & SCN_CNT_UNINIT) != 0 and (chars & (SCN_CNT_CODE | SCN_CNT_INIT)) == 0
            size = rsz if is_bss or vsz == 0 else vsz
            if is_bss:
                data = bytearray()
            else:
                data = bytearray(b[roff:roff + rsz])
                if len(data) < size:
                    data.extend(b'\x00' * (size - len(data)))

            rels = []
            if rel_off != 0 and nrel > 0:
                cnt = nrel
                rpos = rel_off
                if (chars & SCN_LNK_NRELOC_OVFL) and nrel == 0xFFFF:
                    cnt, _, _ = struct.unpack_from('<IIH', b, rpos)
                    rpos += 10
                    cnt -= 1
                for j in range(cnt):
                    va, symi, rty = struct.unpack_from('<IIH', b, rpos + j * 10)
                    rels.append((va, rty, symi))

            self.secs.append(dict(
                name=sname, chars=chars, align=align, size=size, data=data, rels=rels, is_bss=is_bss
            ))

        self.syms = [None] * nsym
        j = 0
        while j < nsym:
            nm_raw, val, shndx, ty, sclass, naux = struct.unpack_from('<8sIhhBB', b, sym_off + j * 18)
            self.syms[j] = dict(
                name=read_name(nm_raw), value=val, shndx=shndx, type=ty, sclass=sclass
            )
            j += 1 + naux

    def defines(self):
        return [
            y['name'] for y in self.syms
            if y is not None and y['sclass'] == SYM_CLASS_EXTERNAL and y['shndx'] > 0
        ]

    def undefined(self):
        return [
            y['name'] for y in self.syms
            if y is not None and y['sclass'] == SYM_CLASS_EXTERNAL and y['shndx'] == 0
            and y['name'] and not y['name'].startswith('__imp_')
        ]


def archive(path):
    b = open(path, 'rb').read()
    if b[:8] != b'!<arch>\n':
        fail(f'{path}: not an ar archive')
    out = []
    longnames = b''
    p = 8
    while p + 60 <= len(b):
        h = b[p:p + 60]
        name = h[:16].decode().rstrip()
        size = int(h[48:58].decode().strip())
        data = b[p + 60:p + 60 + size]
        p += 60 + size + (size & 1)
        if name in ('/', '/SYM64/'):
            continue
        if name == '//':
            longnames = data
            continue
        if name.startswith('/'):
            o = int(name[1:])
            name = longnames[o:longnames.index(b'/\n', o)].decode()
        out.append((name.rstrip('/'), data))
    return out


def load(rt_o, math_o, libgcc):
    objs = [CoffObj('rt_win.obj', open(rt_o, 'rb').read()), CoffObj('math.obj', open(math_o, 'rb').read())]
    if objs[1].undefined():
        fail(f"math.c calls outside itself ({', '.join(objs[1].undefined())})")
    members = [CoffObj(n, d) for n, d in archive(libgcc)]
    defined = set(objs[0].defines()) | set(objs[1].defines())
    taken = set()
    while True:
        need = [n for o in objs for n in o.undefined() if n not in defined]
        if not need:
            return objs
        name = need[0]
        m = next((m for m in members if m.name not in taken and name in m.defines()), None)
        if m is None:
            fail(f"undefined symbol '{name}' (not in rt_win.c nor libgcc)")
        taken.add(m.name)
        objs.append(m)
        defined.update(m.defines())


def keep_sec(s):
    if s['name'].startswith(DROP_PREFIX):
        return False
    if s['chars'] & (SCN_LNK_INFO | SCN_LNK_REMOVE | SCN_MEM_DISCARDABLE):
        return False
    return (s['chars'] & (SCN_CNT_CODE | SCN_CNT_INIT | SCN_CNT_UNINIT)) != 0


def kind_of(s):
    if s['is_bss']:
        return K_BSS
    if s['chars'] & SCN_MEM_EXEC:
        return K_CODE
    if s['chars'] & SCN_MEM_WRITE:
        return K_DATA
    return K_RODATA


def collect(objs):
    secs = []
    where = {}
    for oi, o in enumerate(objs):
        for si, s in enumerate(o.secs):
            if not keep_sec(s):
                continue
            # COFF sections are 1-based in Symbol.SectionNumber
            secs.append(dict(
                obj=oi, idx=si + 1, name=s['name'], kind=kind_of(s),
                align=s['align'], size=s['size'], data=s['data'], raw_rels=s['rels']
            ))
    secs.sort(key=lambda x: x['kind'])
    for n, x in enumerate(secs):
        where[(x['obj'], x['idx'])] = n

    glob = {}
    for oi, o in enumerate(objs):
        for y in o.syms:
            if y is None or y['sclass'] != SYM_CLASS_EXTERNAL or y['shndx'] <= 0:
                continue
            if (oi, y['shndx']) not in where:
                fail(f"{o.name}: '{y['name']}' is not in a kept section")
            if y['name'] in glob:
                fail(f"'{y['name']}' is defined twice")
            glob[y['name']] = (where[(oi, y['shndx'])], y['value'])

    ext_map = {}
    ext_names = []
    rels = []
    for sec_idx, sec in enumerate(secs):
        oi = sec['obj']
        o = objs[oi]
        d = sec['data']
        for off, rty, symi in sec['raw_rels']:
            y = o.syms[symi]
            if y is None:
                fail(f"{o.name}: relocation references auxiliary symbol {symi}")
            if rty == REL_ADDR64:
                ty = R_64
                imp = struct.unpack_from('<q', d, off)[0]
                bias = 0
            elif rty == REL_ADDR32:
                ty = R_32
                imp = struct.unpack_from('<i', d, off)[0]
                bias = 0
            elif REL_REL32 <= rty <= REL_REL32_5:
                ty = R_PC32
                imp = struct.unpack_from('<i', d, off)[0]
                bias = rty - REL_REL32
            else:
                fail(f"{o.name}: {sec['name']}+{off:#x}: unsupported COFF reloc type {rty}")

            if y['shndx'] == 0:
                nm = y['name']
                if nm.startswith('__imp_'):
                    dll_sym = nm[6:]
                    if ty != R_PC32:
                        fail(f"{o.name}: __imp_ reloc {nm} is not REL32")
                    if dll_sym not in ext_map:
                        ext_map[dll_sym] = len(ext_names)
                        ext_names.append(dll_sym)
                    ei = ext_map[dll_sym]
                    rels.append((sec_idx, off, ty, -(ei + 1), imp - 4 - bias))
                    continue
                if nm not in glob:
                    fail(f"{o.name}: undefined symbol '{nm}'")
                tgt, val = glob[nm]
            elif y['sclass'] == SYM_CLASS_EXTERNAL and y['name'] in glob:
                tgt, val = glob[y['name']]
            else:
                if (oi, y['shndx']) not in where:
                    fail(f"{o.name}: reloc against '{y['name']}' in dropped section {y['shndx']}")
                tgt, val = where[(oi, y['shndx'])], y['value']

            add = imp - 4 - bias if ty == R_PC32 else imp
            rels.append((sec_idx, off, ty, tgt, val + add))

    rels.sort(key=lambda r: (r[0], r[1]))
    for x in secs:
        o = objs[x['obj']]
        best = None
        for y in o.syms:
            if y is not None and y['shndx'] == x['idx'] and y['value'] == 0 and y['name'] and not y['name'].startswith('.'):
                rank = (y['sclass'] == SYM_CLASS_EXTERNAL,)
                if best is None or rank > best[0]:
                    best = (rank, y['name'])
        x['label'] = best[1] if best else x['name']
    syms = sorted((nm, s, v) for nm, (s, v) in glob.items())
    return secs, syms, rels, ext_names


def lit(b):
    out = []
    for x in b:
        c = chr(x)
        if c == '"' or c == '\\':
            out.append('\\' + c)
        elif 32 <= x < 127:
            out.append(c)
        else:
            out.append('\\x%02x' % x)
    return '"' + ''.join(out) + '"'


def strlit(s):
    return '"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'


def chunks(b, n=48):
    return [b[i:i + n] for i in range(0, len(b), n)]


def ints(name, xs, per=12):
    o = [f"pub const {name}: []i32 = ["]
    for i in range(0, len(xs), per):
        o.append('    ' + ' '.join(f'{x},' for x in xs[i:i + per]))
    return o + ["]", ""]


def strs(name, xs):
    return [f"pub const {name}: []str = ["] + [f"    {strlit(x)}," for x in xs] + ["]", ""]


def parse_const(text, name):
    m = re.search(rf'^pub const {name}: \[\](?:str|i32) = (\[.*?^\])', text, re.M | re.S)
    if not m:
        fail(f"rtx_win.lxl is missing {name}")
    return ast.literal_eval(m.group(1))


def check_rtx_win(objs, syms, ext_names, fp_keep, header):
    if not os.path.exists(OUT):
        fail("rtx_win.lxl is missing: run lexell/compiler/gen_rtx_win.py")
    old = open(OUT).read()
    old_header = parse_const(old, 'HEADER')
    if old_header != header:
        fail("rtx_win.lxl HEADER is stale vs native/lxlrt.h: run lexell/compiler/gen_rtx_win.py")
    old_fp = parse_const(old, 'FP_KEEP')
    if old_fp != fp_keep:
        fail("rtx_win.lxl FP_KEEP is stale vs native/math.c: run lexell/compiler/gen_rtx_win.py")
    old_syms = parse_const(old, 'SYM_NAMES')
    rt_defs = sorted(set(objs[0].defines()) | set(objs[1].defines()))
    missing_defs = [s for s in rt_defs if s not in set(old_syms)]
    if missing_defs:
        fail(f"rtx_win.lxl SYM_NAMES is missing runtime symbols ({', '.join(missing_defs[:5])}): run lexell/compiler/gen_rtx_win.py")
    new_non_gcc = sorted(s for s, _, _ in syms if not s.startswith('__'))
    old_non_gcc = sorted(s for s in old_syms if not s.startswith('__'))
    if old_non_gcc != new_non_gcc:
        fail("rtx_win.lxl SYM_NAMES differs from native/rt_win.c + native/math.c: run lexell/compiler/gen_rtx_win.py")
    old_ext = parse_const(old, 'EXT_NAMES')
    old_ext_dll = parse_const(old, 'EXT_DLL')
    old_dlls = parse_const(old, 'DLL_NAMES')
    old_imp = {n: old_dlls[i] for n, i in zip(old_ext, old_ext_dll)}
    new_imp = {n: DLL_NAMES[dll_index(n)] for n in ext_names}
    if old_imp != new_imp:
        fail("rtx_win.lxl DLL imports differ from native/rt_win.c: run lexell/compiler/gen_rtx_win.py")


def main():
    check_only = '--check' in sys.argv[1:]
    with tempfile.TemporaryDirectory() as t:
        obj = os.path.join(t, 'rt_win.obj')
        run([CC] + CFLAGS + ['-I', NAT, '-c', os.path.join(NAT, 'rt_win.c'), '-o', obj])
        mobj = os.path.join(t, 'math.obj')
        run([CC] + CFLAGS + ['-I', NAT, '-c', os.path.join(NAT, 'math.c'), '-o', mobj])
        libgcc = run([CC, '-print-libgcc-file-name']).strip()
        objs = load(obj, mobj, libgcc)
    fp_keep = sorted(objs[1].defines())
    secs, syms, rels, ext_names = collect(objs)
    header = open(os.path.join(NAT, 'lxlrt.h')).read().split('\n')
    if check_only:
        check_rtx_win(objs, syms, ext_names, fp_keep, header)
        print(f"rtx_win.lxl: up to date ({len(syms)} symbols, {len(ext_names)} DLL imports, header matches lxlrt.h)")
        return
    blob = bytearray()
    offs = []
    for x in secs:
        offs.append(len(blob))
        blob += x['data']
    first = []
    r = 0
    for n in range(len(secs) + 1):
        while r < len(rels) and rels[r][0] < n:
            r += 1
        first.append(r)
    size = {k: sum(x['size'] for x in secs if x['kind'] == k) for k in range(4)}
    o = [
        "// Generated by gen_rtx_win.py from native/rt_win.c, native/math.c, libgcc and lxlrt.h: do not edit.",
        "",
        f"pub const TEXT_ADDR = {TEXT_ADDR}",
        f"pub const DATA_ADDR = {DATA_ADDR}",
        "",
        f"pub const K_CODE = {K_CODE}",
        f"pub const K_RODATA = {K_RODATA}",
        f"pub const K_DATA = {K_DATA}",
        f"pub const K_BSS = {K_BSS}",
        "",
        f"pub const R_64 = {R_64}",
        f"pub const R_PC32 = {R_PC32}",
        f"pub const R_32 = {R_32}",
        f"pub const R_32S = {R_32S}",
        "",
    ]
    o += strs("SEC_NAMES", [x['label'] for x in secs])
    o += ints("SEC_KIND", [x['kind'] for x in secs])
    o += ints("SEC_ALIGN", [x['align'] for x in secs])
    o += ints("SEC_SIZE", [x['size'] for x in secs])
    o += ints("SEC_OFF", offs)
    o += ints("SEC_REL", first)
    o += ints("REL_OFF", [x[1] for x in rels])
    o += ints("REL_TYPE", [x[2] for x in rels])
    o += ints("REL_TARGET", [x[3] for x in rels])
    o += ints("REL_ADDEND", [x[4] for x in rels])
    o += strs("SYM_NAMES", [n for n, s, v in syms])
    o += ints("SYM_SECS", [s for n, s, v in syms])
    o += ints("SYM_OFFS", [v for n, s, v in syms])
    o += strs("EXT_NAMES", ext_names)
    o += ints("EXT_DLL", [dll_index(n) for n in ext_names])
    o += strs("DLL_NAMES", DLL_NAMES)
    o += strs("FP_KEEP", fp_keep)
    o += ["pub const BYTES: []str = ["]
    o += [f"    {lit(c)}," for c in chunks(bytes(blob))]
    o += ["]", ""]
    o += strs("HEADER", header)
    text_out = '\n'.join(o)
    old = open(OUT).read() if os.path.exists(OUT) else None
    if text_out != old:
        with open(OUT, 'w') as f:
            f.write(text_out)
    print(f"rtx_win.lxl: {len(secs)} sections from {len(objs)} objects (code {size[K_CODE]} bytes, rodata "
          f"{size[K_RODATA]}, data {size[K_DATA]}, bss {size[K_BSS]}), {len(rels)} relocations, "
          f"{len(syms)} symbols, {len(ext_names)} DLL imports ({', '.join(ext_names)})")


if __name__ == '__main__':
    main()
