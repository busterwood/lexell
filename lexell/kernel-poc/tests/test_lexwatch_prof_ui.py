#!/usr/bin/env python3
"""LexWatch Phase 5 deterministic local test suite:
   1. Zero-Lock Gate on cold.emitProfileTick & telemetry.lxl
   2. Tier-1 Ring-0 safe non-faulting %rbp walk (4-frame RAM stack + MMIO/omitted-FP REC_F_TRUNCATED)
   3. Tier-2 User-Space pre-parsed ELF64 .eh_frame flat table on a real -O2 -fomit-frame-pointer C binary
   4. Calm LexView Triage UI validation using the real lexview/engine/lexsh.lxl & lexd.lxl parsers
"""

import os
import re
import subprocess
import sys
import tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
LXLC = os.path.join(ROOT, "lexell", "compiler", "out", "lxlc")
KDIR = os.path.join(ROOT, "lexell", "kernel-poc", "kernel")
PROF_LXL = os.path.join(ROOT, "lexell", "kernel-poc", "user", "lexwatch_prof.lxl")
UI_LXL = os.path.join(ROOT, "lexell", "kernel-poc", "user", "lexwatch_ui.lxl")
LEXWATCH_LEXSH = os.path.join(ROOT, "lexview", "web", "demos", "lexwatch.lexsh")
LEXVIEW_ENGINE = os.path.join(ROOT, "lexview", "engine")

HARNESS_LXL = r"""
import "arch"
import "./pmm"
import "./vm"
import "./tcb"
import "./cold"
import "./telemetry"
import "./ring"

const KERNEL_CR3_PHYS: u64 = 0x0010_0000
const RAM_BASE: u64        = 0x0100_0000
const RAM_LEN: u64         = 0x0100_0000

fn setupTestCore(pool: mut &pmm.FramePool, pm: arch.PhysMapper, hhdm: u64, core: mut &tcb.CoreLocal): bool {
    let coldPhys = match pool.allocOrderZeroed(pm, 3) { Some(p) { p } None { return false } }
    core.coldVa = hhdm + coldPhys
    var pinned: [25]u64 = [0; 25]
    for i in 0..25 {
        pinned[i] = match pool.allocZeroed(pm) { Some(p) { p } None { return false } }
    }
    let cd = arch.virtSliceMut[cold.CoreColdState](core.coldVa, 1)
    if !telemetry.attachPinned(mut &cd[0].telemetry, pool, pm, u64(0), &pinned, byte(0), u16(7)) {
        return false
    }
    return true
}

fn teardownTestCore(pool: mut &pmm.FramePool, pm: arch.PhysMapper, hhdm: u64, core: mut &tcb.CoreLocal) {
    let cd = arch.virtSliceMut[cold.CoreColdState](core.coldVa, 1)
    telemetry.detach(mut &cd[0].telemetry, pool, pm)
    let coldPhys = core.coldVa - hhdm
    pool.freeOrder(pm, coldPhys, 3)
    core.coldVa = 0
}

fn writeU64(dst: mut &[byte], off: int, v: u64) {
    for k in 0..8 { dst[off + k] = byte((v >> (k * 8)) & u64(0xff)) }
}

fn readU64(src: &[byte], off: int): u64 {
    var v: u64 = 0
    for k in 0..8 { v = v | (u64(src[off + k]) << (k * 8)) }
    return v
}

pub fn runP5KernelTests(hhdm: u64, core: mut &tcb.CoreLocal): i32 {
    let pm = arch.PhysMapper.new(hhdm)
    var pool: pmm.FramePool = pmm.FramePool.init(RAM_BASE, RAM_BASE + RAM_LEN)
    pool.enableCow(pm)

    let baseline = pool.livePages()
    if !setupTestCore(mut &pool, pm, hhdm, core) { return 101 }

    // 1. Build a real user page table with a 4-frame valid %rbp chain in user RAM!
    let cr3 = match vm.newUserPml4(mut &pool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 102 } }
    let stackVa: u64 = 0x0000_7000_0000_0000
    let stackPhys = match pool.allocZeroed(pm) { Some(p) { p } None { return 103 } }
    match vm.mapUserPage(mut &pool, pm, cr3, stackVa, stackPhys, vm.PTE_WRITABLE | vm.PTE_NX) {
        Ok(_) {}
        Err(_) { return 104 }
    }
    let stBytes = pm.sliceMut[byte](stackPhys, 4096)
    // Frame chain: rbp0 (+0x100) -> rbp1 (+0x140) -> rbp2 (+0x180) -> rbp3 (+0x1c0) -> 0
    writeU64(stBytes, 0x100, stackVa + u64(0x140)); writeU64(stBytes, 0x108, u64(0x401100))
    writeU64(stBytes, 0x140, stackVa + u64(0x180)); writeU64(stBytes, 0x148, u64(0x401200))
    writeU64(stBytes, 0x180, stackVa + u64(0x1c0)); writeU64(stBytes, 0x188, u64(0x401300))
    writeU64(stBytes, 0x1c0, u64(0));               writeU64(stBytes, 0x1c8, u64(0x401400))

    // Map an MMIO page to verify Tier-1 %rbp walk safely refuses BAR pages!
    let mmioVa: u64 = 0x0000_7000_0000_2000
    match vm.mapUserPage(mut &pool, pm, cr3, mmioVa, u64(0xf000_0000), vm.PTE_WRITABLE | vm.PTE_MMIO | vm.PTE_NX) {
        Ok(_) {}
        Err(_) { return 105 }
    }

    // Configure TCB slot 0 with valid %rbp chain.
    let tcbFrame = match pool.allocOrderZeroed(pm, 1) { Some(p) { p } None { return 106 } }
    core.hhdmBase = hhdm
    core.tcbsPhys = tcbFrame
    core.tcbCap = u16(4)
    core.tcbHighWater = u16(1)
    let t0 = core.tcbPtr(0)
    t0[0].id = 55
    t0[0].tgid = 55
    t0[0].regs.cr3 = cr3
    t0[0].regs.rip = u64(0x401010)
    t0[0].regs.rsp = stackVa + u64(0xf0)
    t0[0].regs.rbp = stackVa + u64(0x100)

    let preSamplePages = pool.livePages()
    cold.emitProfileTick(core, pm, 0)
    // Zero hot-path allocations!
    if pool.livePages() != preSamplePages { return 107 }

    let cd = arch.virtSliceMut[cold.CoreColdState](core.coldVa, 1)
    var rTick = telemetry.TelemetryRecord.empty()
    var rStack = telemetry.TelemetryRecord.empty()
    if !cd[0].telemetry.popSample(pm, mut &rTick) { return 108 }
    if rTick.hdr.recType != telemetry.REC_PROFILE_TICK { return 109 }
    if (rTick.hdr.flags & telemetry.REC_F_TRUNCATED) != u16(0) { return 110 }
    if !cd[0].telemetry.popSample(pm, mut &rStack) { return 111 }
    if rStack.hdr.recType != telemetry.REC_PROFILE_STACK || rStack.hdr.payloadLen != byte(32) { return 112 }
    if readU64(&rStack.payload, 0)  != u64(0x401100) { return 113 }
    if readU64(&rStack.payload, 8)  != u64(0x401200) { return 114 }
    if readU64(&rStack.payload, 16) != u64(0x401300) { return 115 }
    if readU64(&rStack.payload, 24) != u64(0x401400) { return 116 }

    // 2. Omitted-FP / MMIO %rbp -> MUST NOT fault, MUST set REC_F_TRUNCATED to trigger Tier-2 .eh_frame!
    let t0b = core.tcbPtr(0)
    t0b[0].regs.rbp = mmioVa
    cold.emitProfileTick(core, pm, 0)
    if pool.livePages() != preSamplePages { return 117 }

    var rMmio = telemetry.TelemetryRecord.empty()
    if !cd[0].telemetry.popSample(pm, mut &rMmio) { return 118 }
    if rMmio.hdr.recType != telemetry.REC_PROFILE_TICK { return 119 }
    if (rMmio.hdr.flags & telemetry.REC_F_TRUNCATED) == u16(0) { return 120 }

    // 3. Garbage non-aligned %rbp (typical -fomit-frame-pointer) -> REC_F_TRUNCATED set!
    let t0c = core.tcbPtr(0)
    t0c[0].regs.rbp = u64(0xdead_beef)
    cold.emitProfileTick(core, pm, 0)
    var rOmit = telemetry.TelemetryRecord.empty()
    if !cd[0].telemetry.popSample(pm, mut &rOmit) { return 121 }
    if (rOmit.hdr.flags & telemetry.REC_F_TRUNCATED) == u16(0) { return 122 }

    // Teardown & verify 0 leaked frames.
    core.tcbsPhys = 0
    core.tcbCap = u16(0)
    core.tcbHighWater = u16(0)
    pool.freeOrder(pm, tcbFrame, 1)
    let _f = vm.freeUserAddressSpace(mut &pool, pm, cr3)
    teardownTestCore(mut &pool, pm, hhdm, core)
    if pool.livePages() != baseline { return 123 }
    return 0
}

pub fn bspMain(hhdm: u64, coreVa: u64): i32 {
    let cores = arch.virtSliceMut[tcb.CoreLocal](coreVa, 1)
    return runP5KernelTests(hhdm, mut &cores[0])
}
"""

DRIVER_C = r"""
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>

extern void rt_kernel_panic(const uint8_t *msg, size_t len, const char *where) __attribute__((noreturn));
void rt_kernel_panic(const uint8_t *msg, size_t len, const char *where) {
    fprintf(stderr, "KERNEL PANIC at %s: %.*s\n", where ? where : "?", (int)len, (const char *)msg);
    exit(99);
}

extern int32_t bspMain(uint64_t hhdm, uint64_t coreVa);

int main(void) {
    size_t arenaSize = 0x02400000;
    void *arena = mmap(NULL, arenaSize, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (arena == MAP_FAILED) { perror("mmap"); return 1; }
    memset(arena, 0, arenaSize);

    void *coreMem = aligned_alloc(4096, 65536);
    memset(coreMem, 0, 65536);

    int32_t rc = bspMain((uint64_t)(uintptr_t)arena, (uint64_t)(uintptr_t)coreMem);
    if (rc != 0) {
        fprintf(stderr, "FAIL: runP5KernelTests returned rc=%d\n", rc);
        return 1;
    }
    printf("PASS LexWatch Phase 5 Tier-1 Ring-0 Suite:\n");
    printf("  - Non-faulting %%rbp walk captured 4-frame stack (0 hot-path allocs, 0 leaked frames)\n");
    printf("  - MMIO & omitted-FP %%rbp safely rejected with REC_F_TRUNCATED for Tier-2 fallback\n");
    return 0;
}
"""

FIXTURE_NOFP_C = r"""
#include <stdint.h>
volatile uint64_t g_sink = 0;

__attribute__((noinline)) uint64_t leaf_work(uint64_t x) {
    volatile uint64_t buf[6];
    buf[0] = x * 3 + 7;
    buf[5] = buf[0] ^ 0x55aa;
    g_sink += buf[5];
    return buf[5];
}

__attribute__((noinline)) uint64_t mid_dispatch(uint64_t x) {
    volatile uint64_t tmp[4];
    tmp[0] = x + 11;
    return leaf_work(tmp[0]) + tmp[0];
}

__attribute__((noinline)) uint64_t top_handler(uint64_t x) {
    volatile uint64_t acc = x;
    return mid_dispatch(acc + 1) + acc;
}

int main(void) {
    return (int)(top_handler(42) & 0xff);
}
"""

LEXVIEW_VALIDATOR_LXL = r"""
import "io"
import "os"
import "./lexsh"
import "./lexd"

fn main() {
    let args = os.arguments()
    if len(args) < 2 { eprintln("usage: validator <lexsh> <lexd>"); exit(2) }
    let shSrc = io.read(&args[0]).unwrap()
    let docSrc = io.read(&args[1]).unwrap()

    let sh = lexsh.parse(&shSrc)
    if sh.root < 0 || len(sh.nodes) < 15 || len(sh.params) < 4 || sh.bannedAttrDrops != 0 {
        eprintln("validator: lexwatch.lexsh failed parse: nodes=" + len(sh.nodes).toStr() +
                 " params=" + len(sh.params).toStr() + " banned=" + sh.bannedAttrDrops.toStr())
        exit(1)
    }
    let doc = lexd.parse(&docSrc)
    if len(doc.metaTitle) == 0 || len(doc.blocks) < 10 || len(doc.cells) < 15 {
        eprintln("validator: triage.lexd failed parse: blocks=" + len(doc.blocks).toStr() +
                 " cells=" + len(doc.cells).toStr())
        exit(2)
    }
    println("PASS LexView Engine Validation: lexwatch.lexsh (nodes=" + len(sh.nodes).toStr() +
            ", params=" + len(sh.params).toStr() + ", banned=0) & triage.lexd (blocks=" +
            len(doc.blocks).toStr() + ", table_cells=" + len(doc.cells).toStr() + ")")
}
"""


def main():
    with tempfile.TemporaryDirectory(prefix="lexwatch_p5_") as td:
        # 1. Kernel Tier-1 Ring-0 %rbp walk + Zero-Lock Gate
        harness_lxl = os.path.join(KDIR, "watch_p5_tests.lxl")
        c_gen = os.path.join(td, "watch_p5.c")
        obj_p = os.path.join(td, "watch_p5.o")
        drv_c = os.path.join(td, "drv.c")
        exe_k = os.path.join(td, "watch_p5_k")
        try:
            with open(harness_lxl, "w") as f:
                f.write(HARNESS_LXL)
            cp = subprocess.run([LXLC, harness_lxl, "--kernel", "--emit-c",
                                 "-L", os.path.join(ROOT, "lexell", "kernel-poc", "lib")],
                                capture_output=True, text=True)
            if cp.returncode != 0:
                print("FAIL: lxlc --kernel failed:\n" + cp.stdout + cp.stderr)
                sys.exit(1)
            with open(c_gen, "w") as f:
                f.write(cp.stdout)
        finally:
            if os.path.exists(harness_lxl):
                os.unlink(harness_lxl)

        cc = subprocess.run(["gcc", "-O2", "-c", "-o", obj_p, c_gen], capture_output=True, text=True)
        if cc.returncode != 0:
            print("FAIL: gcc watch_p5.c:\n" + cc.stderr)
            sys.exit(1)

        # Zero-lock gate on cold.emitProfileTick & telemetry
        od = subprocess.run(["objdump", "-d", obj_p], capture_output=True, text=True, check=True)
        in_watch = False
        bad_locks = []
        for line in od.stdout.splitlines():
            m = re.match(r"^[0-9a-f]+\s+<([^>]+)>:", line)
            if m:
                sym = m.group(1)
                in_watch = ("telemetry_" in sym) or ("emitProfileTick" in sym)
                continue
            if in_watch:
                low = line.lower()
                if re.search(r"\block\b", low) or re.search(r"\bxchg\b.*\(", low):
                    bad_locks.append(line.strip())
        if bad_locks:
            print("FAIL: LOCK/memory-XCHG found in profile tick hot path:\n" + "\n".join(bad_locks[:5]))
            sys.exit(1)
        print("PASS Zero-Lock Gate: 0 LOCK/memory-XCHG in cold.emitProfileTick & telemetry.lxl")

        with open(drv_c, "w") as f:
            f.write(DRIVER_C)
        lk = subprocess.run(["gcc", "-O2", "-o", exe_k, drv_c, obj_p], capture_output=True, text=True)
        if lk.returncode != 0:
            print("FAIL: link kernel test:\n" + lk.stderr)
            sys.exit(1)
        rk = subprocess.run([exe_k], capture_output=True, text=True)
        if rk.returncode != 0:
            print("FAIL: kernel Tier-1 test:\n" + rk.stdout + rk.stderr)
            sys.exit(1)
        print(rk.stdout.strip())

        # 2. Tier-2 User-Space .eh_frame flat table on real -O2 -fomit-frame-pointer ELF
        nofp_c = os.path.join(td, "fixture_nofp.c")
        nofp_bin = os.path.join(td, "fixture_nofp")
        with open(nofp_c, "w") as f:
            f.write(FIXTURE_NOFP_C)
        cf = subprocess.run(["gcc", "-O2", "-fomit-frame-pointer", "-fno-asynchronous-unwind-tables",
                             "-funwind-tables", "-o", nofp_bin, nofp_c], capture_output=True, text=True)
        if cf.returncode != 0:
            print("FAIL: compile fixture_nofp.c:\n" + cf.stderr)
            sys.exit(1)

        prof_bin = os.path.join(td, "lexwatch_prof")
        bp = subprocess.run([LXLC, "-O", "-o", prof_bin, PROF_LXL], capture_output=True, text=True)
        if bp.returncode != 0:
            print("FAIL: building lexwatch_prof.lxl:\n" + bp.stdout + bp.stderr)
            sys.exit(1)
        rp = subprocess.run([prof_bin, "--elf", nofp_bin], capture_output=True, text=True)
        if rp.returncode != 0:
            print("FAIL: lexwatch_prof selftest:\n" + rp.stdout + rp.stderr)
            sys.exit(1)
        print(rp.stdout.strip())

        # 3. Generate live LexView triage .lexd & validate both lexwatch.lexsh + triage.lexd via real LexView engine!
        ui_bin = os.path.join(td, "lexwatch_ui")
        bu = subprocess.run([LXLC, "-O", "-o", ui_bin, UI_LXL], capture_output=True, text=True)
        if bu.returncode != 0:
            print("FAIL: building lexwatch_ui.lxl:\n" + bu.stdout + bu.stderr)
            sys.exit(1)
        ru = subprocess.run([ui_bin, "--selftest"], capture_output=True, text=True)
        if ru.returncode != 0:
            print("FAIL: lexwatch_ui selftest:\n" + ru.stdout + ru.stderr)
            sys.exit(1)
        triage_doc_path = os.path.join(td, "triage.lexd")
        with open(triage_doc_path, "w") as f:
            f.write(ru.stdout)

        val_lxl = os.path.join(LEXVIEW_ENGINE, "_lexwatch_ui_val.lxl")
        val_bin = os.path.join(td, "lexview_validator")
        try:
            with open(val_lxl, "w") as f:
                f.write(LEXVIEW_VALIDATOR_LXL)
            bv = subprocess.run([LXLC, "-O", "-o", val_bin, val_lxl], capture_output=True, text=True)
            if bv.returncode != 0:
                print("FAIL: building LexView validator:\n" + bv.stdout + bv.stderr)
                sys.exit(1)
        finally:
            if os.path.exists(val_lxl):
                os.unlink(val_lxl)

        rv = subprocess.run([val_bin, LEXWATCH_LEXSH, triage_doc_path], capture_output=True, text=True)
        if rv.returncode != 0:
            print("FAIL: LexView engine validation:\n" + rv.stdout + rv.stderr)
            sys.exit(1)
        print(rv.stdout.strip())


if __name__ == "__main__":
    main()
