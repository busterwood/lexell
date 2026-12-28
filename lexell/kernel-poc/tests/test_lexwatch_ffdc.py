#!/usr/bin/env python3
"""Deterministic single-machine Phase 3 test suite for LexWatch (DAE + FFDC):
  1. Kernel ELF64 PT_NOTE NT_GNU_BUILD_ID extraction (+ computeZeroCopyFetchLen PT_NOTE + hash fallback).
  2. Kernel uaccess.copyFromUserRamNoAlloc strictly rejecting PTE_MMIO & PTE_DEMAND while reading RAM.
  3. Kernel CorePipe.peekUnreadTail non-destructive synchronous tail snapshot before FD close.
  4. Native user/lexwatch_ffdc.lxl selftest (64 KiB FlightRecorder, real crashing child sync stderr flush,
     wrapper-stripped Smart SymptomHash, exponential DAE #1/#10/#100/#1000 + hourly + manual override).
"""

from __future__ import annotations

import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

KERNEL_POC = Path(__file__).resolve().parent.parent
REPO_ROOT = KERNEL_POC.parent.parent
LXLC = Path(os.environ.get("LXLC") or (REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"))
CC = os.environ.get("CC") or "cc"

HARNESS_LXL = r"""
import "arch"
import "./pmm"
import "./vm"
import "./ring"
import "./elf"
import "./uaccess"
import "./pipe"

const KERNEL_CR3_PHYS: u64 = 0x0000_2000
const USABLE_BASE: u64     = 0x0001_0000
const USABLE_LEN: u64      = 0x01ff_0000

fn put16(b: mut &[byte], off: int, v: u16) { ring.putU16LE(b, off, v) }
fn put32(b: mut &[byte], off: int, v: u32) { ring.putU32LE(b, off, v) }
fn put64(b: mut &[byte], off: int, v: u64) { ring.putU64LE(b, off, v) }

// Build a minimal valid ELF64 image with PT_LOAD + optional PT_NOTE (NT_GNU_BUILD_ID, 20 bytes).
fn buildSynthElf(buf: mut &[byte], includeNote: bool) {
    for i in 0..len(buf) { buf[i] = 0 }
    // Elf64_Ehdr (64 bytes)
    buf[0] = 0x7f; buf[1] = byte('E'); buf[2] = byte('L'); buf[3] = byte('F')
    buf[4] = 2; buf[5] = 1; buf[6] = 1
    put16(buf, 16, u16(2))  // ET_EXEC
    put16(buf, 18, u16(62)) // EM_X86_64
    put32(buf, 20, u32(1))
    put64(buf, 24, u64(0x401000))
    put64(buf, 32, u64(64)) // e_phoff
    put16(buf, 52, u16(64)) // e_ehsize
    put16(buf, 54, u16(56)) // e_phentsize
    put16(buf, 56, if includeNote { u16(2) } else { u16(1) })

    // Phdr 0: PT_LOAD at offset 256, filesz 64
    let ph0 = 64
    put32(buf, ph0 + 0, u32(1))        // PT_LOAD
    put32(buf, ph0 + 4, u32(5))        // PF_R | PF_X
    put64(buf, ph0 + 8, u64(256))      // p_offset
    put64(buf, ph0 + 16, u64(0x401000))
    put64(buf, ph0 + 32, u64(64))      // p_filesz
    put64(buf, ph0 + 40, u64(64))      // p_memsz

    if includeNote {
        // Phdr 1: PT_NOTE at offset 320, filesz 36 (12 hdr + 4 "GNU\0" + 20 SHA-1 build id)
        let ph1 = 64 + 56
        put32(buf, ph1 + 0, elf.PT_NOTE)
        put32(buf, ph1 + 4, u32(4))
        put64(buf, ph1 + 8, u64(320))
        put64(buf, ph1 + 16, u64(0x401140))
        put64(buf, ph1 + 32, u64(36))
        put64(buf, ph1 + 40, u64(36))

        let nOff = 320
        put32(buf, nOff + 0, u32(4))                  // n_namesz = 4 ("GNU\0")
        put32(buf, nOff + 4, u32(20))                 // n_descsz = 20
        put32(buf, nOff + 8, elf.NT_GNU_BUILD_ID)     // n_type = 3
        buf[nOff + 12] = byte('G'); buf[nOff + 13] = byte('N'); buf[nOff + 14] = byte('U'); buf[nOff + 15] = 0
        for k in 0..20 {
            buf[nOff + 16 + k] = byte(0xa0 + k)
        }
    }
}

fn testElfBuildId(): i32 {
    var img: [512]byte = [0; 512]
    buildSynthElf(mut &img, true)

    var outId: [32]byte = [0; 32]
    let n = elf.extractBuildId(&img, mut &outId)
    if n != 20 { return 101 }
    for k in 0..20 {
        if outId[k] != byte(0xa0 + k) { return 102 }
    }
    // computeZeroCopyFetchLen must include PT_NOTE end (320 + 36 = 356 > PT_LOAD end 320)!
    let fetchLen = elf.computeZeroCopyFetchLen(&img, u64(512))
    if fetchLen != u64(356) { return 103 }

    // Stripped ELF without PT_NOTE: extractBuildId == 0, extractBuildIdOrHash == 8 deterministic bytes.
    buildSynthElf(mut &img, false)
    if elf.extractBuildId(&img, mut &outId) != 0 { return 104 }
    var h1: [32]byte = [0; 32]
    var h2: [32]byte = [0; 32]
    if elf.extractBuildIdOrHash(&img, mut &h1) != 8 { return 105 }
    if elf.extractBuildIdOrHash(&img, mut &h2) != 8 { return 106 }
    var nonZero = false
    for k in 0..8 {
        if h1[k] != h2[k] { return 107 }
        if h1[k] != 0 { nonZero = true }
    }
    if !nonZero { return 108 }
    return 0
}

fn testSafeRamWalk(pool: mut &pmm.FramePool, pm: arch.PhysMapper): i32 {
    let baseline = pool.livePages()
    let cr3 = match vm.newUserPml4(pool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 201 } }

    // 1. Normal present RAM page -> copyFromUserRamNoAlloc succeeds.
    let ramVa: u64 = 0x0000_1000_0000_0000
    let ramPhys = match pool.allocZeroed(pm) { Some(p) { p } None { return 202 } }
    let ramBytes = pm.sliceMut[byte](ramPhys, 4096)
    for k in 0..16 { ramBytes[k] = byte(0x30 + k) }
    match vm.mapUserPage(pool, pm, cr3, ramVa, ramPhys, vm.PTE_WRITABLE | vm.PTE_NX) {
        Ok(_) {}
        Err(_) { return 203 }
    }
    var dst: [16]byte = [0; 16]
    if !uaccess.copyFromUserRamNoAlloc(pm, cr3, ramVa, mut &dst) { return 204 }
    for k in 0..16 { if dst[k] != byte(0x30 + k) { return 205 } }

    // 2. PTE_MMIO page -> MUST be rejected (prevents BAR side-effects during %rbp walk!).
    let mmioVa: u64 = 0x0000_1000_0000_1000
    match vm.mapUserPage(pool, pm, cr3, mmioVa, u64(0xf000_0000), vm.PTE_WRITABLE | vm.PTE_MMIO | vm.PTE_NX) {
        Ok(_) {}
        Err(_) { return 206 }
    }
    if uaccess.copyFromUserRamNoAlloc(pm, cr3, mmioVa, mut &dst) { return 207 }

    // 3. PTE_DEMAND page -> MUST be rejected (no zero synthesis / no allocation).
    let demVa: u64 = 0x0000_1000_0000_2000
    match vm.mapDemandPage(pool, pm, cr3, demVa, vm.PTE_DEMAND | vm.PTE_DEMAND_W | vm.PTE_DEMAND_NX) {
        Ok(_) {}
        Err(_) { return 208 }
    }
    if uaccess.copyFromUserRamNoAlloc(pm, cr3, demVa, mut &dst) { return 209 }

    // 4. Null / kernel non-canonical addresses -> MUST be rejected.
    if uaccess.copyFromUserRamNoAlloc(pm, cr3, u64(0), mut &dst) { return 210 }
    if uaccess.copyFromUserRamNoAlloc(pm, cr3, (u64(0xffff_8000) << 32), mut &dst) { return 211 }

    let _f = vm.freeUserAddressSpace(pool, pm, cr3)
    if pool.livePages() != baseline { return 212 }
    return 0
}

fn testPipeSyncTailPeek(pool: mut &pmm.FramePool, pm: arch.PhysMapper): i32 {
    let baseline = pool.livePages()
    var p = match pipe.CorePipe.create(pool, pm, u16(1)) { Ok(x) { x } Err(_) { return 301 } }

    let srcPhys = match pool.allocZeroed(pm) { Some(f) { f } None { return 302 } }
    let msg: &str = "panic: runtime error: index out of range [5] with length 3\n"
    let mb = msg.bytes()
    let srcSl = pm.sliceMut[byte](srcPhys, 4096)
    for i in 0..len(mb) { srcSl[i] = mb[i] }

    var woken: u32 = 0
    let _w = p.localWrite(pm, srcPhys, u32(len(mb)), mut &woken)
    let beforeAvail = p.bufferedBytes()
    if beforeAvail != u32(len(mb)) { return 303 }

    // Non-destructive peek captures the final unread panic tail while leaving readPos untouched!
    var tail: [32]byte = [0; 32]
    let got = p.peekUnreadTail(pm, mut &tail)
    if got != 32 { return 304 }
    if p.bufferedBytes() != beforeAvail { return 305 }
    let expectStart = len(mb) - 32
    for i in 0..32 {
        if tail[i] != mb[expectStart + i] { return 306 }
    }

    pool.freeFrame(pm, srcPhys)
    p.destroy(pool, pm)
    if pool.livePages() != baseline { return 307 }
    return 0
}

pub fn bspMain(hhdm: u64): i32 {
    let pm = arch.PhysMapper.new(hhdm)
    var pool = pmm.FramePool.init(USABLE_BASE, USABLE_BASE + USABLE_LEN)
    pool.enableCow(pm)

    let r1 = testElfBuildId()
    if r1 != 0 { return r1 }

    let r2 = testSafeRamWalk(mut &pool, pm)
    if r2 != 0 { return r2 }

    let r3 = testPipeSyncTailPeek(mut &pool, pm)
    if r3 != 0 { return r3 }

    return 0
}
"""

HOST_C = r"""
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <unistd.h>
#include <sys/mman.h>

extern int32_t bspMain(uint64_t hhdm);

_Noreturn void rt_kernel_panic(const uint8_t *msg, size_t len, const char *where) {
    fprintf(stderr, "HOST KERNEL PANIC: %.*s at %s\n", (int)len, (const char *)msg, where ? where : "?");
    _exit(98);
}

int main(void) {
    const size_t RAM_BYTES = 32ULL * 1024ULL * 1024ULL;
    uint8_t *ram = mmap(NULL, RAM_BYTES, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (ram == MAP_FAILED) { perror("mmap"); return 1; }
    int32_t rc = bspMain((uint64_t)(uintptr_t)ram);
    munmap(ram, RAM_BYTES);
    if (rc != 0) {
        fprintf(stderr, "FAIL: LexWatch Phase 3 kernel host suite failed rc=%d\n", rc);
        return 1;
    }
    printf("PASS LexWatch Phase 3 Kernel Suite:\n");
    printf("  - ELF64 PT_NOTE NT_GNU_BUILD_ID extraction, zero-copy fetchLen & stripped hash fallback\n");
    printf("  - uaccess.copyFromUserRamNoAlloc rejects PTE_MMIO, PTE_DEMAND & non-canonical pointers\n");
    printf("  - CorePipe.peekUnreadTail non-destructively snapshots final unread stderr bytes\n");
    return 0;
}
"""


def main() -> int:
    if not LXLC.exists():
        print(f"FAIL: compiler not found at {LXLC}", file=sys.stderr)
        return 1
    lib_dir = KERNEL_POC / "lib"
    env = os.environ.copy()
    env.setdefault("LXL_LIB", str(REPO_ROOT / "lexell" / "lib"))

    with tempfile.TemporaryDirectory(prefix="lxl-watch-p3-") as tmp:
        tmpdir = Path(tmp)
        for src in (KERNEL_POC / "kernel").glob("*.lxl"):
            shutil.copy2(src, tmpdir / src.name)
        test_lxl = tmpdir / "watch_p3_tests.lxl"
        test_lxl.write_text(HARNESS_LXL)

        emit = subprocess.run(
            [str(LXLC), str(test_lxl), "--kernel", "--emit-c", "-L", str(lib_dir)],
            capture_output=True, text=True, env=env, check=False,
        )
        if emit.returncode != 0:
            print(f"FAIL: lxlc --kernel failed:\n{emit.stderr}", file=sys.stderr)
            return 1

        combined_c = tmpdir / "watch_p3_host.c"
        host_bin = tmpdir / "watch_p3_host"
        combined_c.write_text(emit.stdout + "\n" + HOST_C)

        cc_res = subprocess.run(
            [CC, "-std=gnu11", "-O2", "-Wall", "-Wextra", "-Wno-unused-function",
             str(combined_c), "-o", str(host_bin)],
            capture_output=True, text=True, check=False,
        )
        if cc_res.returncode != 0:
            print(f"FAIL: host C compile failed:\n{cc_res.stderr}", file=sys.stderr)
            return 1

        res = subprocess.run([str(host_bin)], check=False)
        if res.returncode != 0:
            return res.returncode

        # Compile and run user/lexwatch_ffdc.lxl natively with -O!
        ffdc_bin = tmpdir / "lexwatch_ffdc"
        b_res = subprocess.run(
            [str(LXLC), str(KERNEL_POC / "user" / "lexwatch_ffdc.lxl"), "-O", "-o", str(ffdc_bin)],
            capture_output=True, text=True, env=env, check=False,
        )
        if b_res.returncode != 0:
            print(f"FAIL: building user/lexwatch_ffdc.lxl:\n{b_res.stderr}", file=sys.stderr)
            return 1

        f_run = subprocess.run([str(ffdc_bin), "--selftest"], check=False)
        if f_run.returncode != 0:
            return f_run.returncode

    return 0


if __name__ == "__main__":
    sys.exit(main())
