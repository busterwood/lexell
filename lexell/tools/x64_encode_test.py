#!/usr/bin/env python3
"""Checks the native backend's x86-64 encoder (compiler/x64.lxl) against GNU as.

    python3 lexell/tools/x64_encode_test.py [--n 4000] [--seed 1] [--lxlc PATH]

Makes random instructions of every form the encoder has, in the encoder's test format,
encodes them with `lxlc --encode-test` and assembles the same instructions (Intel syntax)
with `as`; the bytes must be identical. On a difference it prints the first instruction
that differs, with both encodings.
"""
import argparse
import os
import random
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
LXLC = os.path.normpath(os.path.join(HERE, '..', 'compiler', 'out', 'lxlc'))

R64 = ['rax', 'rcx', 'rdx', 'rbx', 'rsp', 'rbp', 'rsi', 'rdi', 'r8', 'r9', 'r10', 'r11', 'r12', 'r13', 'r14', 'r15']
R32 = ['eax', 'ecx', 'edx', 'ebx', 'esp', 'ebp', 'esi', 'edi'] + [f'r{i}d' for i in range(8, 16)]
R16 = ['ax', 'cx', 'dx', 'bx', 'sp', 'bp', 'si', 'di'] + [f'r{i}w' for i in range(8, 16)]
R8 = ['al', 'cl', 'dl', 'bl', 'spl', 'bpl', 'sil', 'dil'] + [f'r{i}b' for i in range(8, 16)]
REGS = {8: R64, 4: R32, 2: R16, 1: R8}
PTR = {8: 'qword', 4: 'dword', 2: 'word', 1: 'byte'}
XMM = [f'xmm{i}' for i in range(32)]
YMM = [f'ymm{i}' for i in range(32)]
ZMM = [f'zmm{i}' for i in range(32)]
VEC = {0: XMM, 1: YMM, 2: ZMM}          # EVEX lengths 128/256/512
PTR_V = {0: 'xmmword', 1: 'ymmword', 2: 'zmmword'}
ALU = ['add', 'or', 'adc', 'sbb', 'and', 'sub', 'xor', 'cmp']
CC = ['o', 'no', 'b', 'ae', 'e', 'ne', 'be', 'a', 's', 'ns', 'p', 'np', 'l', 'ge', 'le', 'g']
SSE = ['addsd', 'mulsd', 'subsd', 'divsd', 'sqrtsd', 'movsd']


def rnd_imm(r, bits=32):
    k = r.random()
    if k < 0.3:
        return r.randint(-128, 127)
    if k < 0.5:
        return r.choice([0, 1, -1, 127, -128, 128, -129, 2**31 - 1, -2**31])
    return r.randint(-2**(bits - 1), 2**(bits - 1) - 1)


def rnd_mem(r):
    k = r.random()
    disp = r.choice([0, 0, 8, -8, 127, -128, 128, 4096, -4096, r.randint(-2**31, 2**31 - 1)])
    if k < 0.08:
        return (-1, -1, 1, r.randint(0, 2**31 - 1))
    if k < 0.12:
        return (-2, -1, 1, disp)
    base = r.randint(0, 15)
    if k < 0.55:
        return (base, -1, 1, disp)
    index = r.choice([i for i in range(16) if i != 4])
    scale = r.choice([1, 2, 4, 8])
    if k < 0.62:
        return (-1, index, scale, disp)
    return (base, index, scale, disp)


def mem_text(m):
    b, i, s, d = m
    if b == -2:
        return f'm:{b},{i},{s},{d}', f'[rip{d:+d}]'
    if b < 0 and i < 0:
        return f'm:-1,-1,1,{d}', f'[{d}]'
    parts = []
    if b >= 0:
        parts.append(R64[b])
    if i >= 0:
        parts.append(f'{R64[i]}*{s}')
    t = '+'.join(parts)
    if d or (b < 0):
        t += f'{d:+d}'
    return f'm:{b},{i},{s},{d}', f'[{t}]'


# ---------------------------------------------------------------- EVEX (AVX-512)

BIN_OPS = [('vpaddq', 8), ('vpsubq', 8), ('vpmullq', 8),
           ('vpaddd', 4), ('vpsubd', 4), ('vpmulld', 4),
           ('vpermi2q', 8), ('vpmadd52luq', 8), ('vpmadd52huq', 8),
           ('vaddpd', 8), ('vsubpd', 8), ('vmulpd', 8), ('vdivpd', 8),
           ('vminpd', 8), ('vmaxpd', 8), ('vpxorq', 8)]
CMP_OPS = ['vpcmpq', 'vpcmpuq', 'vcmppd']
UN_OPS = ['vsqrtpd']
IMM_OPS = [('vpternlogq', 8), ('vpternlogd', 4), ('vpshldq', 8), ('vpshrdq', 8)]
ROT_OPS = [('vprolq', 8), ('vprold', 4)]
CRYPTO_OPS = ['vaesenc', 'vaesenclast', 'vaesdec', 'vaesdeclast']
PB_OPS = [('vpbroadcastb', 'byte', 1), ('vpbroadcastw', 'word', 2),
          ('vpbroadcastd', 'dword', 4), ('vpbroadcastq', 'qword', 8),
          ('vbroadcastsd', 'qword', 8)]
MOV_OPS = ['vmovdqu8', 'vmovdqu16', 'vmovdqu32', 'vmovdqu64', 'vmovupd']


def rnd_vec(r):
    """A register 0..31, biased towards zmm16..31 scratch vectors."""
    return r.randint(16, 31) if r.random() < 0.5 else r.randint(0, 31)


def rnd_mask(r, allow_z=True):
    """(mask, z): k0 (no mask) never with z (design/hw-accel.md 2)."""
    if r.random() < 0.25:
        return 0, 0
    m = r.randint(1, 7)
    return m, (1 if allow_z and r.random() < 0.5 else 0)


def ev_deco(mask, z):
    if mask == 0:
        return ''
    return f'{{k{mask}}}{{z}}' if z else f'{{k{mask}}}'


def ev_k(kd, mask):
    return f'k{kd}' + (f'{{k{mask}}}' if mask else '')


def ev_mem_text(m):
    """mem_text, with ds: on absolute addresses (GAS needs it with EVEX decorators)."""
    mt, ma = mem_text(m)
    if m[0] == -1 and m[1] == -1:
        ma = 'ds:' + ma
    return mt, ma


def ev_disp(r, unit):
    """A displacement around the disp8*N boundaries for tuple scale unit."""
    q = r.choice([0, 1, -1, 2, -2, 127, -128, 128, -129,
                  r.randint(-128, 127), r.randint(-3000, 3000), r.randint(-2**20, 2**20)])
    d = q * unit
    k = r.random()
    if k < 0.18:
        d += r.choice([1, -1])
    elif k < 0.28:
        d += (unit // 2) if unit > 1 else 1
    return d


def rnd_ev_mem(r, unit, ptr, suffix=''):
    """(encoder mem, as operand text) across base/index/scale and disp boundaries."""
    k = r.random()
    if k < 0.05:
        b, i, s = -1, -1, 1
        d = r.choice([0, 1, 16, 64, 4096, r.randint(0, 2**31 - 1)])
    elif k < 0.10:
        b, i, s = -2, -1, 1
        d = r.choice([0, 1, 8, -8, 64, -64, 128, 4096, r.randint(-2**31, 2**31 - 1)])
    else:
        b = r.choice([4, 5, 12, 13]) if r.random() < 0.25 else r.randint(0, 15)
        if r.random() < 0.25:
            i, s = -1, 1
        else:
            i = r.choice([x for x in range(16) if x != 4])
            s = r.choice([1, 2, 4, 8])
        d = ev_disp(r, unit)
    mt, ma = ev_mem_text((b, i, s, d))
    return mt, f'{ptr} ptr {ma}{suffix}'


def ev_full_mem(l, elem, bcast):
    unit = elem if bcast else (16 << l)
    if bcast:
        ptr = 'qword' if elem == 8 else 'dword'
        suffix = f'{{1to{(16 << l) // elem}}}'
    else:
        ptr, suffix = PTR_V[l], ''
    return unit, ptr, suffix


def pair_bin(op, dst, s1, s2, l, z=0, mask=0):
    return (f'evex {op} {dst} {s1} {s2} {l} {z} {mask}',
            f'{op} {VEC[l][dst]}{ev_deco(mask, z)}, {VEC[l][s1]}, {VEC[l][s2]}')


def pair_bin_mem(op, dst, s1, mt, mas, l, z=0, mask=0, bcast=0):
    return (f'evex {op}mem {dst} {s1} {mt} {l} {z} {mask} {bcast}',
            f'{op} {VEC[l][dst]}{ev_deco(mask, z)}, {VEC[l][s1]}, {mas}')


def pair_imm(op, dst, s1, s2, imm, l, z=0, mask=0):
    return (f'evex {op} {dst} {s1} {s2} {imm} {l} {z} {mask}',
            f'{op} {VEC[l][dst]}{ev_deco(mask, z)}, {VEC[l][s1]}, {VEC[l][s2]}, {imm}')


def pair_imm_mem(op, dst, s1, mt, mas, imm, l, z=0, mask=0, bcast=0):
    return (f'evex {op}mem {dst} {s1} {mt} {imm} {l} {z} {mask} {bcast}',
            f'{op} {VEC[l][dst]}{ev_deco(mask, z)}, {VEC[l][s1]}, {mas}, {imm}')


def pair_rot(op, dst, src, imm, l, z=0, mask=0):
    return (f'evex {op} {dst} {src} {imm} {l} {z} {mask}',
            f'{op} {VEC[l][dst]}{ev_deco(mask, z)}, {VEC[l][src]}, {imm}')


def pair_rot_mem(op, dst, mt, mas, imm, l, z=0, mask=0, bcast=0):
    return (f'evex {op}mem {dst} {mt} {imm} {l} {z} {mask} {bcast}',
            f'{op} {VEC[l][dst]}{ev_deco(mask, z)}, {mas}, {imm}')


def pair_cmp(op, kd, s1, s2, imm, l, mask=0):
    return (f'evex {op} {kd} {s1} {s2} {imm} {l} {mask}',
            f'{op} {ev_k(kd, mask)}, {VEC[l][s1]}, {VEC[l][s2]}, {imm}')


def pair_cmp_mem(op, kd, s1, mt, mas, imm, l, mask=0, bcast=0):
    return (f'evex {op}mem {kd} {s1} {mt} {imm} {l} {mask} {bcast}',
            f'{op} {ev_k(kd, mask)}, {VEC[l][s1]}, {mas}, {imm}')


def pair_unary(op, dst, src, l, z=0, mask=0):
    return (f'evex {op} {dst} {src} {l} {z} {mask}',
            f'{op} {VEC[l][dst]}{ev_deco(mask, z)}, {VEC[l][src]}')


def pair_unary_mem(op, dst, mt, mas, l, z=0, mask=0, bcast=0):
    return (f'evex {op}mem {dst} {mt} {l} {z} {mask} {bcast}',
            f'{op} {VEC[l][dst]}{ev_deco(mask, z)}, {mas}')


def pair_popcnt(dst, src, l, z=0, mask=0):
    return (f'evex vpopcntq {dst} {src} {l} {z} {mask}',
            f'vpopcntq {VEC[l][dst]}{ev_deco(mask, z)}, {VEC[l][src]}')


def pair_popcnt_mem(dst, mt, mas, l, z=0, mask=0, bcast=0):
    return (f'evex vpopcntqmem {dst} {mt} {l} {z} {mask} {bcast}',
            f'vpopcntq {VEC[l][dst]}{ev_deco(mask, z)}, {mas}')


def pair_compress(dst, src, l, z=0, mask=0):
    return (f'evex vpcompressq {dst} {src} {l} {z} {mask}',
            f'vpcompressq {VEC[l][dst]}{ev_deco(mask, z)}, {VEC[l][src]}')


def pair_movm2q(dst, ksrc, l):
    return (f'evex vpmovm2q {dst} {ksrc} {l}',
            f'vpmovm2q {VEC[l][dst]}, k{ksrc}')


def pair_movq2m(kdst, src, l):
    return (f'evex vpmovq2m {kdst} {src} {l}',
            f'vpmovq2m k{kdst}, {VEC[l][src]}')


def pair_moveload(op, dst, mt, mas, l, z=0, mask=0):
    return (f'evex {op}load {dst} {mt} {l} {z} {mask}',
            f'{op} {VEC[l][dst]}{ev_deco(mask, z)}, {mas}')


def pair_movestore(op, mt, mas, src, l, mask=0):
    d = f'{{k{mask}}}' if mask else ''
    return (f'evex {op}store {mt} {src} {l} {mask}',
            f'{op} {mas}{d}, {VEC[l][src]}')


def pair_moverr(op, dst, src, l, z=0, mask=0):
    return (f'evex {op}rr {dst} {src} {l} {z} {mask}',
            f'{op} {VEC[l][dst]}{ev_deco(mask, z)}, {VEC[l][src]}')


def pair_crypto(op, dst, s1, s2, l):
    return (f'evex {op} {dst} {s1} {s2} {l}',
            f'{op} {VEC[l][dst]}, {VEC[l][s1]}, {VEC[l][s2]}')


def pair_crypto_mem(op, dst, s1, mt, mas, l):
    return (f'evex {op}mem {dst} {s1} {mt} {l}',
            f'{op} {VEC[l][dst]}, {VEC[l][s1]}, {mas}')


def pair_pclmul(dst, s1, s2, imm, l):
    return (f'evex vpclmulqdq {dst} {s1} {s2} {imm} {l}',
            f'vpclmulqdq {VEC[l][dst]}, {VEC[l][s1]}, {VEC[l][s2]}, {imm}')


def pair_pclmul_mem(dst, s1, mt, mas, imm, l):
    return (f'evex vpclmulqdqmem {dst} {s1} {mt} {imm} {l}',
            f'vpclmulqdq {VEC[l][dst]}, {VEC[l][s1]}, {mas}, {imm}')


def pair_pbcast(op, dst, srcx, l, z=0, mask=0):
    return (f'evex {op} {dst} {srcx} {l} {z} {mask}',
            f'{op} {VEC[l][dst]}{ev_deco(mask, z)}, xmm{srcx}')


def pair_pbcast_mem(op, dst, mt, mas, l, z=0, mask=0):
    return (f'evex {op}mem {dst} {mt} {l} {z} {mask}',
            f'{op} {VEC[l][dst]}{ev_deco(mask, z)}, {mas}')


def gen_evex_bin(r, op, elem):
    l = r.choice([0, 1, 2, 2])
    dst, s1, s2 = rnd_vec(r), rnd_vec(r), rnd_vec(r)
    mask, z = rnd_mask(r)
    if r.random() < 0.45:
        return pair_bin(op, dst, s1, s2, l, z, mask)
    bcast = 1 if r.random() < 0.45 else 0
    unit, ptr, suf = ev_full_mem(l, elem, bcast)
    mt, mas = rnd_ev_mem(r, unit, ptr, suf)
    return pair_bin_mem(op, dst, s1, mt, mas, l, z, mask, bcast)


def gen_evex_imm(r, op, elem):
    l = r.choice([0, 1, 2, 2])
    dst, s1, s2 = rnd_vec(r), rnd_vec(r), rnd_vec(r)
    mask, z = rnd_mask(r)
    imm = r.choice([0, 1, 5, 7, 0x96, 0xff, r.randint(0, 255)])
    if r.random() < 0.45:
        return pair_imm(op, dst, s1, s2, imm, l, z, mask)
    bcast = 1 if r.random() < 0.45 else 0
    unit, ptr, suf = ev_full_mem(l, elem, bcast)
    mt, mas = rnd_ev_mem(r, unit, ptr, suf)
    return pair_imm_mem(op, dst, s1, mt, mas, imm, l, z, mask, bcast)


def gen_evex_rot(r, op, elem):
    l = r.choice([0, 1, 2, 2])
    dst, src = rnd_vec(r), rnd_vec(r)
    mask, z = rnd_mask(r)
    imm = r.choice([0, 1, 5, 31, 63, 255, r.randint(0, 255)])
    if r.random() < 0.45:
        return pair_rot(op, dst, src, imm, l, z, mask)
    bcast = 1 if r.random() < 0.45 else 0
    unit, ptr, suf = ev_full_mem(l, elem, bcast)
    mt, mas = rnd_ev_mem(r, unit, ptr, suf)
    return pair_rot_mem(op, dst, mt, mas, imm, l, z, mask, bcast)


def gen_evex_cmp(r, op):
    l = r.choice([0, 1, 2, 2])
    kd = r.randint(0, 7)
    s1, s2 = rnd_vec(r), rnd_vec(r)
    mask = 0 if r.random() < 0.3 else r.randint(1, 7)
    imm = r.choice([0, 1, 2, 3, 4, 5, 6, 7, r.randint(0, 255)])
    if r.random() < 0.45:
        return pair_cmp(op, kd, s1, s2, imm, l, mask)
    bcast = 1 if r.random() < 0.45 else 0
    unit, ptr, suf = ev_full_mem(l, 8, bcast)
    mt, mas = rnd_ev_mem(r, unit, ptr, suf)
    return pair_cmp_mem(op, kd, s1, mt, mas, imm, l, mask, bcast)


def gen_evex_unary(r, op):
    l = r.choice([0, 1, 2, 2])
    dst, src = rnd_vec(r), rnd_vec(r)
    mask, z = rnd_mask(r)
    if r.random() < 0.5:
        return pair_unary(op, dst, src, l, z, mask)
    bcast = 1 if r.random() < 0.45 else 0
    unit, ptr, suf = ev_full_mem(l, 8, bcast)
    mt, mas = rnd_ev_mem(r, unit, ptr, suf)
    return pair_unary_mem(op, dst, mt, mas, l, z, mask, bcast)


def gen_evex_popcnt(r):
    l = r.choice([0, 1, 2, 2])
    dst, src = rnd_vec(r), rnd_vec(r)
    mask, z = rnd_mask(r)
    if r.random() < 0.45:
        return pair_popcnt(dst, src, l, z, mask)
    bcast = 1 if r.random() < 0.45 else 0
    unit, ptr, suf = ev_full_mem(l, 8, bcast)
    mt, mas = rnd_ev_mem(r, unit, ptr, suf)
    return pair_popcnt_mem(dst, mt, mas, l, z, mask, bcast)


def gen_evex_compress(r):
    l = r.choice([0, 1, 2, 2])
    dst, src = rnd_vec(r), rnd_vec(r)
    if r.random() < 0.2:
        mask, z = 0, 0
    else:
        mask = r.randint(1, 7)
        z = 1 if r.random() < 0.5 else 0
    return pair_compress(dst, src, l, z, mask)


def gen_evex_movm(r):
    l = r.choice([0, 1, 2, 2])
    if r.random() < 0.5:
        return pair_movm2q(rnd_vec(r), r.randint(0, 7), l)
    return pair_movq2m(r.randint(0, 7), rnd_vec(r), l)


def gen_evex_move(r, op):
    l = r.choice([0, 1, 2, 2])
    k = r.random()
    if k < 0.35:
        mask, z = rnd_mask(r)
        return pair_moverr(op, rnd_vec(r), rnd_vec(r), l, z, mask)
    if k < 0.68:
        mask, z = rnd_mask(r)
        mt, mas = rnd_ev_mem(r, 16 << l, PTR_V[l])
        return pair_moveload(op, rnd_vec(r), mt, mas, l, z, mask)
    mask = 0 if r.random() < 0.25 else r.randint(1, 7)
    mt, mas = rnd_ev_mem(r, 16 << l, PTR_V[l])
    return pair_movestore(op, mt, mas, rnd_vec(r), l, mask)


def gen_evex_crypto(r, op):
    l = r.choice([0, 1, 2, 2])
    dst, s1, s2 = rnd_vec(r), rnd_vec(r), rnd_vec(r)
    if r.random() < 0.5:
        return pair_crypto(op, dst, s1, s2, l)
    mt, mas = rnd_ev_mem(r, 16 << l, PTR_V[l])
    return pair_crypto_mem(op, dst, s1, mt, mas, l)


def gen_evex_pclmul(r):
    l = r.choice([0, 1, 2, 2])
    dst, s1, s2 = rnd_vec(r), rnd_vec(r), rnd_vec(r)
    imm = r.choice([0, 1, 0x10, 0x11, 0xff, r.randint(0, 255)])
    if r.random() < 0.5:
        return pair_pclmul(dst, s1, s2, imm, l)
    mt, mas = rnd_ev_mem(r, 16 << l, PTR_V[l])
    return pair_pclmul_mem(dst, s1, mt, mas, imm, l)


def gen_evex_pbcast(r, op, ptr, elem):
    l = r.choice([1, 2, 2]) if op == 'vbroadcastsd' else r.choice([0, 1, 2, 2])
    dst = rnd_vec(r)
    mask, z = rnd_mask(r)
    if r.random() < 0.5:
        return pair_pbcast(op, dst, r.randint(0, 31), l, z, mask)
    mt, mas = rnd_ev_mem(r, elem, ptr)
    return pair_pbcast_mem(op, dst, mt, mas, l, z, mask)


def gen_evex(r):
    """One random EVEX instruction: (encoder test line, as text)."""
    k = r.randint(0, 13)
    if k <= 1:
        return gen_evex_move(r, r.choice(MOV_OPS))
    if k == 2:
        return gen_evex_bin(r, *r.choice(BIN_OPS))
    if k == 3:
        return gen_evex_cmp(r, r.choice(CMP_OPS))
    if k == 4:
        return gen_evex_rot(r, *r.choice(ROT_OPS))
    if k == 5:
        return gen_evex_imm(r, *r.choice(IMM_OPS))
    if k == 6:
        return gen_evex_popcnt(r)
    if k == 7:
        return gen_evex_compress(r)
    if k == 8:
        return gen_evex_movm(r)
    if k == 9:
        return gen_evex_pclmul(r)
    if k == 10:
        return gen_evex_crypto(r, r.choice(CRYPTO_OPS))
    if k == 11:
        return gen_evex_pbcast(r, *r.choice(PB_OPS))
    if k == 12:
        return gen_evex_unary(r, r.choice(UN_OPS))
    return gen_evex_bin(r, *r.choice(BIN_OPS))


def gen(r):
    """One instruction: (encoder test line, as text)."""
    if r.random() < 0.6:
        return gen_evex(r)
    k = r.randint(0, 42)
    size = r.choice([1, 2, 4, 8])
    a, b = r.randint(0, 15), r.randint(0, 15)
    if k == 0:
        op = r.randint(0, 7)
        return f'alu {ALU[op]} {size} {a} {b}', f'{ALU[op]} {REGS[size][a]}, {REGS[size][b]}'
    if k == 1:
        op, sz = r.randint(0, 7), r.choice([4, 8])
        v = rnd_imm(r)
        # the encoder writes `cmp r, 0` as `test r, r` (same flags), so its bytes differ from as's
        if op == 7 and v == 0:
            v = 1
        return f'alui {ALU[op]} {sz} {a} {v}', f'{ALU[op]} {REGS[sz][a]}, {v}'
    if k == 2:
        op = r.randint(0, 7)
        mt, ma = mem_text(rnd_mem(r))
        return f'alum {ALU[op]} {size} {a} {mt}', f'{ALU[op]} {REGS[size][a]}, {PTR[size]} ptr {ma}'
    if k == 3:
        return f'test {size} {a} {b}', f'test {REGS[size][a]}, {REGS[size][b]}'
    if k == 4:
        return f'mov {size} {a} {b}', f'mov {REGS[size][a]}, {REGS[size][b]}'
    if k == 5:
        mt, ma = mem_text(rnd_mem(r))
        return f'load {size} {a} {mt}', f'mov {REGS[size][a]}, {PTR[size]} ptr {ma}'
    if k == 6:
        mt, ma = mem_text(rnd_mem(r))
        return f'store {size} {mt} {a}', f'mov {PTR[size]} ptr {ma}, {REGS[size][a]}'
    if k == 7:
        mt, ma = mem_text(rnd_mem(r))
        v = rnd_imm(r, 8 * min(size, 4))
        return f'storei {size} {mt} {v}', f'mov {PTR[size]} ptr {ma}, {v}'
    if k == 8:
        mt, ma = mem_text(rnd_mem(r))
        sz = r.choice([1, 2, 4, 8])
        if sz in (1, 2):
            return f'loadzx {sz} {a} {mt}', f'movzx {R32[a]}, {PTR[sz]} ptr {ma}'
        return f'loadzx {sz} {a} {mt}', f'mov {REGS[sz][a]}, {PTR[sz]} ptr {ma}'
    if k == 9:
        mt, ma = mem_text(rnd_mem(r))
        sz = r.choice([1, 2, 4, 8])
        if sz == 4:
            return f'loadsx {sz} {a} {mt}', f'movsxd {R64[a]}, dword ptr {ma}'
        if sz == 8:
            return f'loadsx {sz} {a} {mt}', f'mov {R64[a]}, qword ptr {ma}'
        return f'loadsx {sz} {a} {mt}', f'movsx {R64[a]}, {PTR[sz]} ptr {ma}'
    if k == 10:
        sz = r.choice([1, 2, 4])
        if sz == 4:
            return f'zx 4 {a} {b}', f'mov {R32[a]}, {R32[b]}'
        return f'zx {sz} {a} {b}', f'movzx {R32[a]}, {REGS[sz][b]}'
    if k == 11:
        sz = r.choice([1, 2, 4])
        if sz == 4:
            return f'sx 4 {a} {b}', f'movsxd {R64[a]}, {R32[b]}'
        return f'sx {sz} {a} {b}', f'movsx {R64[a]}, {REGS[sz][b]}'
    if k == 12:
        mt, ma = mem_text(rnd_mem(r))
        return f'lea {a} {mt}', f'lea {R64[a]}, {ma}'
    if k == 13:
        v = r.choice([rnd_imm(r), r.randint(0, 2**32 - 1), r.randint(-2**63, 2**63 - 1)])
        if 0 <= v < 2**32:
            return f'movri {a} {v}', f'mov {R32[a]}, {v}'
        if -2**31 <= v < 2**31:
            return f'movri {a} {v}', f'mov {R64[a]}, {v}'
        return f'movri {a} {v}', f'movabs {R64[a]}, {v}'
    if k == 14:
        sz = r.choice([4, 8])
        if r.random() < 0.5:
            v = rnd_imm(r)
            return f'imuli {sz} {a} {b} {v}', f'imul {REGS[sz][a]}, {REGS[sz][b]}, {v}'
        return f'imul {sz} {a} {b}', f'imul {REGS[sz][a]}, {REGS[sz][b]}'
    if k == 15:
        op = r.choice(['not', 'neg', 'mul', 'imul', 'div', 'idiv'])
        sz = r.choice([4, 8])
        return f'un {op} {sz} {a}', f'{op} {REGS[sz][a]}'
    if k == 16:
        op, sz = r.choice(['shl', 'shr', 'sar']), r.choice([4, 8])
        return f'shcl {op} {sz} {a}', f'{op} {REGS[sz][a]}, cl'
    if k == 17:
        op, sz = r.choice(['shl', 'shr', 'sar']), r.choice([4, 8])
        n = r.randint(1, 31 if sz == 4 else 63)
        return f'shi {op} {sz} {a} {n}', f'{op} {REGS[sz][a]}, {n}'
    if k == 18:
        c = r.randint(0, 15)
        return f'setcc {c} {a}', f'set{CC[c]} {R8[a]}'
    if k == 19:
        c = r.randint(0, 15)
        return f'cmov {c} {a} {b}', f'cmov{CC[c]} {R64[a]}, {R64[b]}'
    if k == 20:
        return f'push {a}', f'push {R64[a]}'
    if k == 21:
        return f'pop {a}', f'pop {R64[a]}'
    if k == 22:
        return f'callr {a}', f'call {R64[a]}'
    if k == 23:
        return f'jmpr {a}', f'jmp {R64[a]}'
    if k == 24:
        w = r.choice([('ret', 'ret'), ('leave', 'leave'), ('cqo', 'cqo'), ('cdq', 'cdq'), ('movsb', 'rep movsb'), ('stosb', 'rep stosb'),
                      ('stos 1', 'rep stosb'), ('stos 2', 'rep stosw'), ('stos 4', 'rep stosd'), ('stos 8', 'rep stosq'),
                      ('ud2', 'ud2')])
        return w
    if k == 25:
        op = r.choice(SSE)
        return f'sse {op} {a} {b}', f'{op} xmm{a}, xmm{b}'
    if k == 26:
        return f'ucomisd {a} {b}', f'ucomisd xmm{a}, xmm{b}'
    if k == 27:
        return f'xorpd {a} {b}', f'xorpd xmm{a}, xmm{b}'
    if k == 28:
        mt, ma = mem_text(rnd_mem(r))
        return f'movsdload {a} {mt}', f'movsd xmm{a}, qword ptr {ma}'
    if k == 29:
        mt, ma = mem_text(rnd_mem(r))
        return f'movsdstore {mt} {a}', f'movsd qword ptr {ma}, xmm{a}'
    if k == 30:
        return f'movqxr {a} {b}', f'movq xmm{a}, {R64[b]}'
    if k == 31:
        return f'movqrx {a} {b}', f'movq {R64[a]}, xmm{b}'
    if k == 33:
        op = r.randint(0, 7)
        mt, ma = mem_text(rnd_mem(r))
        v = rnd_imm(r, 8 * min(size, 4))
        return f'alumi {ALU[op]} {size} {mt} {v}', f'{ALU[op]} {PTR[size]} ptr {ma}, {v}'
    if k == 36:
        mt, ma = mem_text(rnd_mem(r))
        return f'movdquload {a} {mt}', f'movdqu xmm{a}, xmmword ptr {ma}'
    if k == 37:
        mt, ma = mem_text(rnd_mem(r))
        return f'movdqustore {mt} {a}', f'movdqu xmmword ptr {ma}, xmm{a}'
    if k == 35:
        op = r.randint(0, 7)
        mt, ma = mem_text(rnd_mem(r))
        return f'alumr {ALU[op]} {size} {mt} {a}', f'{ALU[op]} {PTR[size]} ptr {ma}, {REGS[size][a]}'
    if k == 32:
        return (f'cvtsi2sd {a} {b}', f'cvtsi2sd xmm{a}, {R64[b]}') if r.random() < 0.5 else \
               (f'cvttsd2si {a} {b}', f'cvttsd2si {R64[a]}, xmm{b}')
    if k == 38:
        op, oname = r.choice([('shl', 'shlx'), ('shr', 'shrx'), ('sar', 'sarx')])
        sz = r.choice([4, 8])
        d, s, c = r.randint(0, 15), r.randint(0, 15), r.randint(0, 15)
        if r.random() < 0.3:
            mt, ma = mem_text(rnd_mem(r))
            return f'shxm {op} {sz} {d} {mt} {c}', f'{oname} {REGS[sz][d]}, {PTR[sz]} ptr {ma}, {REGS[sz][c]}'
        return f'shx {op} {sz} {d} {s} {c}', f'{oname} {REGS[sz][d]}, {REGS[sz][s]}, {REGS[sz][c]}'
    if k == 39:
        sz = r.choice([4, 8])
        d, s1, s2 = r.randint(0, 15), r.randint(0, 15), r.randint(0, 15)
        if r.random() < 0.35:
            mt, ma = mem_text(rnd_mem(r))
            return f'andnm {sz} {d} {s1} {mt}', f'andn {REGS[sz][d]}, {REGS[sz][s1]}, {PTR[sz]} ptr {ma}'
        return f'andn {sz} {d} {s1} {s2}', f'andn {REGS[sz][d]}, {REGS[sz][s1]}, {REGS[sz][s2]}'
    if k == 40:
        sz = r.choice([4, 8])
        d, s, ix = r.randint(0, 15), r.randint(0, 15), r.randint(0, 15)
        if r.random() < 0.35:
            mt, ma = mem_text(rnd_mem(r))
            return f'bzhim {sz} {d} {mt} {ix}', f'bzhi {REGS[sz][d]}, {PTR[sz]} ptr {ma}, {REGS[sz][ix]}'
        return f'bzhi {sz} {d} {s} {ix}', f'bzhi {REGS[sz][d]}, {REGS[sz][s]}, {REGS[sz][ix]}'
    if k == 41:
        sz = r.choice([2, 4, 8])
        d = r.randint(0, 15)
        mt, ma = mem_text(rnd_mem(r))
        return f'movbe {sz} {d} {mt}', f'movbe {REGS[sz][d]}, {PTR[sz]} ptr {ma}'
    if k == 42:
        typ = r.choice([0, 1, 2, 3, r.randint(0, 15)])
        mt, ma = mem_text(rnd_mem(r))
        return f'invpcid {typ} {mt}', f'invpcid {R64[typ]}, xmmword ptr {ma}'
    if r.random() < 0.5:
        n = r.randint(0, 63)
        return (f'shldi {a} {b} {n}', f'shld {R64[a]}, {R64[b]}, {n}') if r.random() < 0.5 else \
               (f'shrdi {a} {b} {n}', f'shrd {R64[a]}, {R64[b]}, {n}')
    return (f'shld {a} {b}', f'shld {R64[a]}, {R64[b]}, cl') if r.random() < 0.5 else \
           (f'shrd {a} {b}', f'shrd {R64[a]}, {R64[b]}, cl')


def explicit_cases():
    """Fixed edge cases for the BMI/MOVBE encoders: high registers, memory operands, REX/66."""
    cases = []
    mems = [
        (0, -1, 1, 0), (6, 2, 4, 8), (-1, -1, 1, 4096), (-2, -1, 1, -8),
        (15, 14, 8, 16), (4, -1, 1, -128), (5, 3, 2, 128), (13, 12, 1, 0),
    ]
    memtexts = [mem_text(m) for m in mems]
    for op, oname in (('shl', 'shlx'), ('shr', 'shrx'), ('sar', 'sarx')):
        for sz in (4, 8):
            regs = REGS[sz]
            for d, s, c in [(0, 1, 2), (15, 14, 13), (8, 9, 10), (0, 15, 8),
                            (5, 4, 5), (1, 0, 15), (12, 11, 10), (7, 6, 3)]:
                cases.append((f'shx {op} {sz} {d} {s} {c}',
                              f'{oname} {regs[d]}, {regs[s]}, {regs[c]}'))
            for mt, ma in memtexts:
                for d, c in [(0, 1), (15, 0), (8, 15), (5, 14)]:
                    cases.append((f'shxm {op} {sz} {d} {mt} {c}',
                                  f'{oname} {regs[d]}, {PTR[sz]} ptr {ma}, {regs[c]}'))
    for sz in (4, 8):
        regs = REGS[sz]
        for d, s1, s2 in [(0, 1, 2), (15, 14, 13), (8, 9, 10), (0, 15, 8),
                          (5, 4, 5), (1, 0, 15), (12, 11, 10), (7, 6, 3)]:
            cases.append((f'andn {sz} {d} {s1} {s2}',
                          f'andn {regs[d]}, {regs[s1]}, {regs[s2]}'))
        for mt, ma in memtexts:
            for d, s1 in [(0, 1), (15, 14), (8, 9), (7, 0)]:
                cases.append((f'andnm {sz} {d} {s1} {mt}',
                              f'andn {regs[d]}, {regs[s1]}, {PTR[sz]} ptr {ma}'))
        for d, s, ix in [(0, 1, 2), (15, 14, 13), (8, 9, 10), (0, 15, 8),
                         (5, 4, 5), (1, 0, 15), (12, 11, 10), (7, 6, 3)]:
            cases.append((f'bzhi {sz} {d} {s} {ix}',
                          f'bzhi {regs[d]}, {regs[s]}, {regs[ix]}'))
        for mt, ma in memtexts:
            for d, ix in [(0, 1), (15, 8), (8, 15), (5, 14)]:
                cases.append((f'bzhim {sz} {d} {mt} {ix}',
                              f'bzhi {regs[d]}, {PTR[sz]} ptr {ma}, {regs[ix]}'))
    for sz in (2, 4, 8):
        regs = REGS[sz]
        for mt, ma in memtexts:
            for d in (0, 5, 8, 15):
                cases.append((f'movbe {sz} {d} {mt}',
                              f'movbe {regs[d]}, {PTR[sz]} ptr {ma}'))
    # INVPCID type register forms (66 0F 38 82 /r) with 16-byte memory descriptors.
    for mt, ma in memtexts:
        for typ in (0, 1, 2, 3, 8, 15):
            cases.append((f'invpcid {typ} {mt}',
                          f'invpcid {R64[typ]}, xmmword ptr {ma}'))
    return cases


def evex_explicit_cases():
    """Fixed EVEX edge cases: every instruction, high registers, masks k0..k7, z,
    broadcast, k-destination compares, vpcompressq register form and disp8*N boundaries."""
    cases = []
    PAT3 = [(0, 0, 0), (31, 31, 31), (16, 17, 18), (24, 8, 16), (8, 24, 31),
            (1, 0, 15), (15, 14, 13), (16, 0, 31), (31, 16, 0)]
    MZ = [(0, 0), (1, 0), (7, 1), (4, 0), (3, 1)]       # (mask, z); k0 never with z
    SHAPES = [
        (0, -1, 1), (5, -1, 1), (4, -1, 1), (13, -1, 1), (12, -1, 1), (15, -1, 1),
        (0, 12, 8), (12, 13, 8), (5, 12, 1), (13, 14, 4), (4, 13, 2), (15, 15, 1),
        (-1, 9, 8), (-1, 12, 4), (-2, -1, 1), (-1, -1, 1),
    ]
    EDGE_MEMS = [
        (0, -1, 1, 64), (0, -1, 1, 8), (0, -1, 1, 4), (0, -1, 1, 0),
        (12, 13, 8, 64), (5, 12, 1, -64), (4, 13, 2, 8), (13, 14, 4, -8),
        (0, -1, 1, 8192), (0, -1, 1, 8128), (0, -1, 1, -8192),
        (-2, -1, 1, 64), (-1, -1, 1, 4096), (-1, 12, 8, 64), (15, 15, 1, 65),
    ]

    def disp_edges(unit):
        return [0, unit, -unit, 2 * unit, -2 * unit, 127 * unit, -128 * unit,
                128 * unit, -129 * unit, 127 * unit + 1, -128 * unit - 1, -256 * unit]

    # All binary vector ops: register patterns, lengths and masks/zeroing.
    for op, elem in BIN_OPS:
        for l in (0, 1, 2):
            for dst, s1, s2 in PAT3:
                for mask, z in MZ:
                    cases.append(pair_bin(op, dst, s1, s2, l, z, mask))
    # Immediate ops (vpternlog*, vpshl*/vpshr*).
    for op, elem in IMM_OPS:
        for l in (0, 1, 2):
            for dst, s1, s2 in PAT3[:5]:
                for imm in (0, 7, 0xf0, 0xff):
                    for mask, z in ((0, 0), (1, 0), (7, 1)):
                        cases.append(pair_imm(op, dst, s1, s2, imm, l, z, mask))
    # Rotates (destination in vvvv).
    for op, elem in ROT_OPS:
        for l in (0, 1, 2):
            for dst, src in [(0, 0), (31, 31), (16, 17), (24, 8), (8, 24)]:
                for imm in (0, 1, 31, 63, 255):
                    for mask, z in ((0, 0), (1, 0), (7, 1)):
                        cases.append(pair_rot(op, dst, src, imm, l, z, mask))
    # k-destination compares: all predicates 0..7 plus an out-of-range imm, k0/k1/k7.
    for op in CMP_OPS:
        for l in (0, 1, 2):
            for kd in (0, 1, 7):
                for s1, s2 in [(0, 0), (31, 31), (17, 18), (16, 31)]:
                    for imm in list(range(8)) + [8, 255]:
                        for mask in (0, 1, 7):
                            cases.append(pair_cmp(op, kd, s1, s2, imm, l, mask))
    # vsqrtpd unary and EVEX vmovq/vmovd xmm, r; KMOVQ k<->r.
    for op in UN_OPS:
        for l in (0, 1, 2):
            for dst, src in [(0, 0), (31, 31), (16, 17), (24, 8)]:
                for mask, z in MZ:
                    cases.append(pair_unary(op, dst, src, l, z, mask))
        for l in (0, 1, 2):
            for m in EDGE_MEMS:
                mt, ma = ev_mem_text(m)
                cases.append(pair_unary_mem(op, 17, mt, f'{PTR_V[l]} ptr {ma}', l, 1, 3, 0))
                n = (16 << l) // 8
                cases.append(pair_unary_mem(op, 17, mt, f'qword ptr {ma}{{1to{n}}}', l, 0, 5, 1))
    for x in (0, 16, 17, 31):
        for r in (0, 5, 15):
            cases.append((f'evex vmovq {x} {r}', f'vmovq xmm{x}, {R64[r]}'))
            cases.append((f'evex vmovd {x} {r}', f'vmovd xmm{x}, {R32[r]}'))
    for kr in range(8):
        for r in (0, 1, 2, 7, 8, 15):
            cases.append((f'kmovq {kr} {r}', f'kmovq k{kr}, {R64[r]}'))
            cases.append((f'kmovqr {r} {kr}', f'kmovq {R64[r]}, k{kr}'))
    # vpopcntq, vpcompressq (register form only), vpmovm2q/vpmovq2m.
    for l in (0, 1, 2):
        for dst, src in [(0, 0), (31, 31), (16, 17), (24, 8)]:
            for mask, z in MZ:
                cases.append(pair_popcnt(dst, src, l, z, mask))
    for l in (0, 1, 2):
        for dst, src in [(0, 0), (31, 31), (16, 17), (5, 17), (17, 5), (24, 8)]:
            for mask, z in [(0, 0), (1, 0), (1, 1), (7, 0), (7, 1), (3, 1)]:
                cases.append(pair_compress(dst, src, l, z, mask))
    for l in (0, 1, 2):
        for i in range(8):
            cases.append(pair_movm2q((i * 4 + 3) % 32, i, l))
            cases.append(pair_movq2m(i, (i * 5 + 7) % 32, l))
    # vpmovzxbq register forms, with masks/zeroing.
    for l in (0, 1, 2):
        for dst, src in [(0, 0), (31, 31), (16, 17), (24, 8), (8, 24)]:
            for mask, z in MZ:
                cases.append((f'evex vpmovzxbq {dst} {src} {l} {z} {mask}',
                              f'vpmovzxbq {VEC[l][dst]}{ev_deco(mask, z)}, xmm{src}'))
    # Moves: register forms and (below) all memory forms.
    for op in MOV_OPS:
        for l in (0, 1, 2):
            for dst, src in [(0, 0), (31, 31), (16, 17), (24, 8), (8, 24)]:
                for mask, z in MZ:
                    cases.append(pair_moverr(op, dst, src, l, z, mask))
    # Crypto and vpclmulqdq register forms (not maskable).
    for op in CRYPTO_OPS:
        for l in (0, 1, 2):
            for dst, s1, s2 in PAT3:
                cases.append(pair_crypto(op, dst, s1, s2, l))
    for l in (0, 1, 2):
        for dst, s1, s2 in PAT3[:5]:
            for imm in (0, 1, 0x10, 0x11, 0xff):
                cases.append(pair_pclmul(dst, s1, s2, imm, l))
    # vpbroadcast*/vbroadcastsd register forms (vbroadcastsd has no 128-bit form).
    for op, ptr, elem in PB_OPS:
        for l in (0, 1, 2):
            if op == 'vbroadcastsd' and l == 0:
                continue
            for dst in (0, 16, 31):
                for mask, z in ((0, 0), (1, 0), (7, 1)):
                    cases.append(pair_pbcast(op, dst, (dst * 3 + 1) % 32, l, z, mask))

    # Full-vector compressed disp8*64/32/16 boundaries across base/index/scale shapes.
    for l, unit in ((2, 64), (1, 32), (0, 16)):
        for b, i, s in SHAPES:
            for d in disp_edges(unit):
                mt, ma = ev_mem_text((b, i, s, d))
                operand = f'{PTR_V[l]} ptr {ma}'
                cases.append(pair_moveload('vmovdqu64', 17, mt, operand, l, 1, 5))
                cases.append(pair_movestore('vmovdqu64', mt, operand, 24, l, 6))
                cases.append(pair_bin_mem('vpaddq', 17, 18, mt, operand, l, 0, 2, 0))
    # Broadcast compressed disp8*8 (qword) and disp8*4 (dword) boundaries.
    for l in (0, 1, 2):
        n = (16 << l) // 8
        for b, i, s in SHAPES[:8]:
            for d in disp_edges(8):
                mt, ma = ev_mem_text((b, i, s, d))
                operand = f'qword ptr {ma}{{1to{n}}}'
                cases.append(pair_bin_mem('vpaddq', 17, 18, mt, operand, l, 1, 3, 1))
                cases.append(pair_popcnt_mem(16, mt, operand, l, 0, 1, 1))
                cases.append(pair_cmp_mem('vpcmpq', 7, 16, mt, operand, 2, l, 1, 1))
    for b, i, s in SHAPES[:6]:
        for d in disp_edges(4):
            mt, ma = ev_mem_text((b, i, s, d))
            operand = f'dword ptr {ma}{{1to16}}'
            cases.append(pair_bin_mem('vpaddd', 17, 18, mt, operand, 2, 1, 4, 1))
            cases.append(pair_rot_mem('vprold', 17, mt, operand, 9, 2, 0, 2, 1))
            cases.append(pair_imm_mem('vpternlogd', 17, 18, mt, operand, 0x5a, 2, 1, 1, 1))
    # Scalar broadcast disp8*1/2/4/8 boundaries.
    for op, ptr, elem in PB_OPS:
        for l in (0, 1, 2):
            if op == 'vbroadcastsd' and l == 0:
                continue
            for b, i, s in SHAPES[:6]:
                for d in disp_edges(elem)[:8]:
                    mt, ma = ev_mem_text((b, i, s, d))
                    cases.append(pair_pbcast_mem(op, 17, mt, f'{ptr} ptr {ma}', l, 1, 2))
    # Every memory form at an edge operand set (base/index/scale, disp8 vs disp32, RIP/abs).
    for op in MOV_OPS:
        for l in (0, 1, 2):
            for m in EDGE_MEMS:
                mt, ma = ev_mem_text(m)
                operand = f'{PTR_V[l]} ptr {ma}'
                cases.append(pair_moveload(op, 31, mt, operand, l, 1, 7))
                cases.append(pair_movestore(op, mt, operand, 16, l, 7))
    for op, elem in BIN_OPS:
        for m in EDGE_MEMS:
            mt, ma = ev_mem_text(m)
            cases.append(pair_bin_mem(op, 17, 18, mt, f'zmmword ptr {ma}', 2, 1, 3, 0))
            ptr = 'qword' if elem == 8 else 'dword'
            n = 64 // elem
            cases.append(pair_bin_mem(op, 17, 18, mt, f'{ptr} ptr {ma}{{1to{n}}}', 2, 0, 5, 1))
    for op in CMP_OPS:
        for m in EDGE_MEMS:
            mt, ma = ev_mem_text(m)
            cases.append(pair_cmp_mem(op, 7, 16, mt, f'zmmword ptr {ma}', 2, 2, 3, 0))
            cases.append(pair_cmp_mem(op, 0, 17, mt, f'qword ptr {ma}{{1to8}}', 5, 2, 1, 1))
    for op, elem in ROT_OPS:
        for m in EDGE_MEMS:
            mt, ma = ev_mem_text(m)
            cases.append(pair_rot_mem(op, 17, mt, f'zmmword ptr {ma}', 9, 2, 1, 2, 0))
            ptr = 'qword' if elem == 8 else 'dword'
            n = 64 // elem
            cases.append(pair_rot_mem(op, 17, mt, f'{ptr} ptr {ma}{{1to{n}}}', 9, 2, 0, 4, 1))
    for op, elem in IMM_OPS:
        for m in EDGE_MEMS:
            mt, ma = ev_mem_text(m)
            cases.append(pair_imm_mem(op, 17, 18, mt, f'zmmword ptr {ma}', 0xa5, 2, 1, 2, 0))
            ptr = 'qword' if elem == 8 else 'dword'
            n = 64 // elem
            cases.append(pair_imm_mem(op, 17, 18, mt, f'{ptr} ptr {ma}{{1to{n}}}', 0xa5, 2, 0, 5, 1))
    for m in EDGE_MEMS:
        mt, ma = ev_mem_text(m)
        cases.append(pair_popcnt_mem(17, mt, f'zmmword ptr {ma}', 2, 1, 5, 0))
        cases.append(pair_popcnt_mem(17, mt, f'qword ptr {ma}{{1to8}}', 2, 0, 6, 1))
    for op in CRYPTO_OPS:
        for l in (0, 1, 2):
            for m in EDGE_MEMS[:8]:
                mt, ma = ev_mem_text(m)
                cases.append(pair_crypto_mem(op, 17, 18, mt, f'{PTR_V[l]} ptr {ma}', l))
    for l in (0, 1, 2):
        for m in EDGE_MEMS[:8]:
            mt, ma = ev_mem_text(m)
            cases.append(pair_pclmul_mem(17, 18, mt, f'{PTR_V[l]} ptr {ma}', 0x11, l))

    # Raw evexRR/evexRM helper checks covering every disp8*N tuple scale 1..64 and disp32.
    cases += [
        ('evex evexrr 1 1 1 2 3 212 17 31 1 5 0',
         'vpaddq zmm17{k5}{z}, zmm3, zmm31'),
        ('evex evexrm 1 1 1 2 3 212 17 m:0,-1,1,64 1 5 0 64',
         'vpaddq zmm17{k5}{z}, zmm3, zmmword ptr [rax+64]'),
        ('evex evexrm 1 1 1 1 3 212 17 m:0,-1,1,32 1 5 0 32',
         'vpaddq ymm17{k5}{z}, ymm3, ymmword ptr [rax+32]'),
        ('evex evexrm 1 1 1 0 3 212 17 m:0,-1,1,16 1 5 0 16',
         'vpaddq xmm17{k5}{z}, xmm3, xmmword ptr [rax+16]'),
        ('evex evexrm 1 1 1 2 3 212 17 m:0,-1,1,8192 1 5 0 64',
         'vpaddq zmm17{k5}{z}, zmm3, zmmword ptr [rax+8192]'),
        ('evex evexrm 1 1 1 2 3 212 17 m:0,-1,1,8 1 5 1 8',
         'vpaddq zmm17{k5}{z}, zmm3, qword ptr [rax+8]{1to8}'),
        ('evex evexrm 1 1 0 2 3 254 17 m:0,-1,1,4 1 5 1 4',
         'vpaddd zmm17{k5}{z}, zmm3, dword ptr [rax+4]{1to16}'),
        ('evex evexrm 1 2 0 2 0 121 17 m:0,-1,1,2 1 2 0 2',
         'vpbroadcastw zmm17{k2}{z}, word ptr [rax+2]'),
        ('evex evexrm 1 2 0 2 0 120 17 m:0,-1,1,1 1 2 0 1',
         'vpbroadcastb zmm17{k2}{z}, byte ptr [rax+1]'),
    ]
    return cases


def assemble(lines, t):
    s = os.path.join(t, 'x.s')
    o = os.path.join(t, 'x.o')
    b = os.path.join(t, 'x.bin')
    with open(s, 'w') as f:
        f.write('.intel_syntax noprefix\n.text\n' + '\n'.join(lines) + '\n')
    r = subprocess.run(['as', '-o', o, s], capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit('as failed:\n' + r.stderr[:3000])
    subprocess.run(['objcopy', '-O', 'binary', '-j', '.text', o, b], check=True)
    return open(b, 'rb').read().hex()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--n', type=int, default=4000)
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--lxlc', default=LXLC)
    args = ap.parse_args()
    r = random.Random(args.seed)
    cases = explicit_cases() + evex_explicit_cases() + [gen(r) for _ in range(args.n)]
    # {evex} forces GAS to choose EVEX even for 128/256-bit encodings that also have a VEX form.
    asm_lines = [('{evex} ' + c[1]) if c[0].startswith('evex ') else c[1] for c in cases]
    with tempfile.TemporaryDirectory() as t:
        inp = os.path.join(t, 'in.txt')
        with open(inp, 'w') as f:
            f.write('\n'.join(c[0] for c in cases) + '\n')
        p = subprocess.run([args.lxlc, '--encode-test', inp], capture_output=True, text=True)
        if p.returncode != 0:
            sys.exit('lxlc --encode-test failed:\n' + p.stderr[:3000])
        mine = p.stdout.split('\n')[:len(cases)]
        theirs = assemble(asm_lines, t)
        if ''.join(mine) == theirs:
            print(f'x64 encoder: {len(cases)} instructions identical to as')
            return
        for c, line, m in zip(cases, asm_lines, mine):
            a = assemble([line], t)
            if a != m:
                print(f'x64 encoder: differs on {c[0]!r} ({c[1]}): lxlc {m}, as {a}')
                sys.exit(1)
        print('x64 encoder: the byte streams differ but no single instruction does')
        sys.exit(1)


if __name__ == '__main__':
    main()
