#!/usr/bin/env python3
"""Deterministic single-machine Phase 1 test suite for LexWatch split-channel telemetry rings.

Validates:
  1. Zero LOCK-prefixed instructions in compiled kernel/telemetry.lxl (zero-lock invariant).
  2. Hot-path safety: zero page allocations during 100,000 sample + 1,000 control emits,
     and pure no-op when unattached.
  3. shmpin pinning security & zero-leak lifecycle: rejects private/RO/MMIO pages;
     detach and collector-exit auto-detach return FramePool.livePages() to exact baseline.
  4. Zero-drop LifecycleControlRing isolation under 100,000-sample TelemetrySampleRing flood
     while consumer is frozen (BatchBg lag simulation) with deterministic virtual clocks.
  5. LifecycleControlRing saturation safety (never stalls on dead consumer, preserves FIFO).
  6. Multi-core (4-core) shared-nothing producer isolation & end-to-end cold.* hook emission
     (ProcessExit, CrashSignal, PolicyDeny, VipLeaseFlip, ProfileTick) + user/lexwatch.lxl selftest.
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
OBJDUMP = os.environ.get("OBJDUMP") or "objdump"

HARNESS_LXL = """\
import "arch"
import "./pmm"
import "./vm"
import "./ring"
import "./wlm"
import "./tcb"
import "./cold"
import "./telemetry"

const KERNEL_CR3_PHYS: u64 = 0x0000_2000
const USABLE_BASE: u64     = 0x0001_0000
const USABLE_LEN: u64      = 0x01ff_0000
const USER_WIN_VA: u64     = 0x0000_4000_0000_0000

fn initTestCore(
    core: mut &tcb.CoreLocal,
    coldPtr: mut &cold.CoreColdState,
    hhdm: u64,
    coreId: byte,
    poolBase: u64,
    poolLen: u64
) {
    let pm = arch.PhysMapper.new(hhdm)
    cold.bind(core, arch.addrOf[cold.CoreColdState](coldPtr))
    core.coreId      = coreId
    core.hhdmBase    = hhdm
    core.kernelCr3   = KERNEL_CR3_PHYS
    core.ticks       = 1000
    core.bootTsc     = 0
    core.tscPerMs    = 0
    core.pvclockActive = 0
    core.pool = pmm.FramePool.init(poolBase, poolBase + poolLen)
    core.pool.enableCow(pm)
    coldPtr.telemetry.reset()
}

fn mapUserWindow(
    pool: mut &pmm.FramePool,
    pm: arch.PhysMapper,
    cr3: u64,
    vaBase: u64,
    nPages: int,
    pteFlags: u64
): bool {
    for p in 0..nPages {
        let frame = match pool.allocZeroed(pm) { Some(f) { f } None { return false } }
        match vm.mapUserPage(pool, pm, cr3, vaBase + u64(p) * pmm.PAGE_SIZE, frame, pteFlags) {
            Ok(_) {}
            Err(_) { pool.freeFrame(pm, frame); return false }
        }
    }
    return true
}

// Test 1: Unattached no-op + shmpin rejection of private/RO/MMIO + zero-leak attach/detach/exit.
fn testPinAndLifecycle(core: mut &tcb.CoreLocal, coldPtr: mut &cold.CoreColdState, pm: arch.PhysMapper): i32 {
    let baseline = core.pool.livePages()
    let zPayload: [32]byte = [0; 32]

    // Unattached emit must be a pure no-op with 0 allocations.
    if coldPtr.telemetry.emitSample(pm, 100, 1, 1, wlm.QOS_INTERACTIVE, telemetry.REC_PROFILE_TICK, 0, 8, zPayload) { return 101 }
    if coldPtr.telemetry.emitControl(pm, 100, 1, 1, wlm.QOS_CRITICAL_SYS, telemetry.REC_PROCESS_EXIT, 0, 8, zPayload) { return 102 }
    if core.pool.livePages() != baseline { return 103 }

    // 1a. Reject private (missing PTE_SHARED) mapping.
    let cr3Priv = match vm.newUserPml4(mut &core.pool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 104 } }
    if !mapUserWindow(mut &core.pool, pm, cr3Priv, USER_WIN_VA, telemetry.TOTAL_WINDOW_PAGES, vm.PTE_WRITABLE | vm.PTE_NX) { return 105 }
    if telemetry.attachFromUser(mut &coldPtr.telemetry, mut &core.pool, pm, cr3Priv, USER_WIN_VA, 0, 7) { return 106 }
    let _f1 = vm.freeUserAddressSpace(mut &core.pool, pm, cr3Priv)
    if core.pool.livePages() != baseline { return 107 }

    // 1b. Reject read-only (missing PTE_WRITABLE) mapping.
    let cr3Ro = match vm.newUserPml4(mut &core.pool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 108 } }
    if !mapUserWindow(mut &core.pool, pm, cr3Ro, USER_WIN_VA, telemetry.TOTAL_WINDOW_PAGES, vm.PTE_SHARED | vm.PTE_NX) { return 109 }
    if telemetry.attachFromUser(mut &coldPtr.telemetry, mut &core.pool, pm, cr3Ro, USER_WIN_VA, 0, 7) { return 110 }
    let _f2 = vm.freeUserAddressSpace(mut &core.pool, pm, cr3Ro)
    if core.pool.livePages() != baseline { return 111 }

    // 1c. Reject MMIO mapping (MMIO PTEs map device BAR physical addresses, not PMM frames).
    let cr3Mmio = match vm.newUserPml4(mut &core.pool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 112 } }
    for p in 0..telemetry.TOTAL_WINDOW_PAGES {
        match vm.mapUserPage(mut &core.pool, pm, cr3Mmio, USER_WIN_VA + u64(p) * pmm.PAGE_SIZE, u64(0xf000_0000) + u64(p) * pmm.PAGE_SIZE, vm.PTE_WRITABLE | vm.PTE_SHARED | vm.PTE_MMIO | vm.PTE_NX) {
            Ok(_) {}
            Err(_) { return 113 }
        }
    }
    if telemetry.attachFromUser(mut &coldPtr.telemetry, mut &core.pool, pm, cr3Mmio, USER_WIN_VA, 0, 7) { return 114 }
    let _f3 = vm.freeUserAddressSpace(mut &core.pool, pm, cr3Mmio)
    if core.pool.livePages() != baseline { return 115 }

    // 1d. Valid 25-page PTE_SHARED|PTE_WRITABLE window attaches cleanly, double-attach is rejected,
    //     and collector exit auto-detach + freeUserAddressSpace leaves 0 leaked pages.
    let cr3Ok = match vm.newUserPml4(mut &core.pool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 116 } }
    if !mapUserWindow(mut &core.pool, pm, cr3Ok, USER_WIN_VA, telemetry.TOTAL_WINDOW_PAGES, vm.PTE_WRITABLE | vm.PTE_SHARED | vm.PTE_NX) { return 117 }
    if !telemetry.attachFromUser(mut &coldPtr.telemetry, mut &core.pool, pm, cr3Ok, USER_WIN_VA, 0, 42) { return 118 }
    if coldPtr.telemetry.active != 1 { return 119 }
    // Second attach while active must fail.
    if telemetry.attachFromUser(mut &coldPtr.telemetry, mut &core.pool, pm, cr3Ok, USER_WIN_VA, 0, 42) { return 120 }
    // Verify control page immutable metadata.
    let ctrl = pm.sliceMut[telemetry.TelemetryCtrlPage](coldPtr.telemetry.ctrlPhys, 1)
    if ctrl[0].magic != telemetry.TELEMETRY_MAGIC || ctrl[0].schemaVer != telemetry.TELEMETRY_VER ||
       ctrl[0].nodeId != u16(42) || ctrl[0].sampleCap != telemetry.SAMPLE_SLOTS ||
       ctrl[0].controlCap != telemetry.CONTROL_SLOTS || ctrl[0].recordBytes != telemetry.RECORD_BYTES {
        return 121
    }
    // Simulated collector exit detaches cleanly.
    cold.detachTelemetryForCr3(core, pm, cr3Ok)
    if coldPtr.telemetry.active != 0 { return 122 }
    let _f4 = vm.freeUserAddressSpace(mut &core.pool, pm, cr3Ok)
    if core.pool.livePages() != baseline { return 123 }
    return 0
}

// Test 2: Zero-drop LifecycleControlRing isolation under 100,000-sample TelemetrySampleRing flood
//         while consumer is frozen, + zero hot-path allocations.
fn testFloodIsolation(core: mut &tcb.CoreLocal, coldPtr: mut &cold.CoreColdState, pm: arch.PhysMapper): i32 {
    let baseline = core.pool.livePages()
    let cr3 = match vm.newUserPml4(mut &core.pool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 201 } }
    if !mapUserWindow(mut &core.pool, pm, cr3, USER_WIN_VA, telemetry.TOTAL_WINDOW_PAGES, vm.PTE_WRITABLE | vm.PTE_SHARED | vm.PTE_NX) { return 202 }
    if !telemetry.attachFromUser(mut &coldPtr.telemetry, mut &core.pool, pm, cr3, USER_WIN_VA, 0, 9) { return 203 }

    let liveAfterAttach = core.pool.livePages()
    let totalSamples: u32 = 100_000
    var ctlEmitted: u32 = 0
    var vClockNs: u64 = 1_000_000_000

    for i in 1..(int(totalSamples) + 1) {
        vClockNs = vClockNs +% u64(10_000) // deterministic +10 us virtual clock
        let sPay = telemetry.encodeProfileTick(u32(1000 + (i & 255)), u32(2000 + (i & 255)), u64(0x400000 + i * 16), u64(0x7fff_0000), u64(0x7fff_0100))
        if !coldPtr.telemetry.emitSample(
            pm, vClockNs, u32(10 + (i & 7)), telemetry.makeInstanceId(u32(3), u32(1000 + (i & 255))),
            wlm.QOS_INTERACTIVE, telemetry.REC_PROFILE_TICK, u16(0), byte(32), sPay
        ) {
            return 204
        }
        // Interleave 200 high-value lifecycle events across all 4 control event types (every 500 samples).
        if (i % 500) == 0 {
            let kindIdx = int(ctlEmitted) & 3
            var recType: u16 = telemetry.REC_PROCESS_EXIT
            var cPay: [32]byte = [0; 32]
            var pLen: byte = 24
            var qos: byte = wlm.QOS_LATENCY_SLA
            if kindIdx == 0 {
                recType = telemetry.REC_PROCESS_EXIT
                cPay = telemetry.encodeProcessExit(u32(300 + ctlEmitted), u32(300 + ctlEmitted), u32(0), u32(0), u32(42), u32(128))
                pLen = 24
            } else if kindIdx == 1 {
                recType = telemetry.REC_CRASH_SIGNAL
                cPay = telemetry.encodeCrashSignal(u32(400 + ctlEmitted), u32(400 + ctlEmitted), u32(11), i32(1), u64(0x401234), u64(0xdeadbeef))
                pLen = 32
            } else if kindIdx == 2 {
                recType = telemetry.REC_POLICY_DENY
                cPay = telemetry.encodePolicyDeny(u16(2), u16(5), byte(6), byte(1), u16(5432), u32(0x6440_000a), u32(77), u32(13))
                pLen = 20
                qos = wlm.QOS_CRITICAL_SYS
            } else {
                recType = telemetry.REC_VIP_LEASE_FLIP
                cPay = telemetry.encodeVipLeaseFlip(ctlEmitted +% u32(1), u32(12), u32(0), u32(0))
                pLen = 16
                qos = wlm.QOS_CRITICAL_SYS
            }
            if !coldPtr.telemetry.emitControl(
                pm, vClockNs +% u64(1), u32(500) +% ctlEmitted, telemetry.makeInstanceId(u32(1), ctlEmitted),
                qos, recType, u16(0), pLen, cPay
            ) {
                return 205
            }
            ctlEmitted = ctlEmitted +% u32(1)
        }
    }

    // Hot-path zero-allocation check: live page count MUST be completely unchanged!
    if core.pool.livePages() != liveAfterAttach { return 206 }
    if ctlEmitted != u32(200) { return 207 }

    // Verify producer-side counters before consumer drains.
    let ctrl = pm.sliceMut[telemetry.TelemetryCtrlPage](coldPtr.telemetry.ctrlPhys, 1)
    let expectedDrops = u64(totalSamples - telemetry.SAMPLE_SLOTS)
    if ctrl[0].sampleEmitted != u64(totalSamples) { return 208 }
    if ctrl[0].sampleDroppedProd != expectedDrops { return 209 }
    if ctrl[0].controlEmitted != u64(200) { return 210 }
    if ctrl[0].controlDropped != u64(0) { return 211 }

    // Consumer wakes up and drains via strict-priority popNextPriority.
    // All 200 control records MUST drain first in exact FIFO order with 0 drops,
    // followed by the exact latest 1,024 sample records (seq 98,977..100,000).
    var rec = telemetry.TelemetryRecord.empty()
    var gotCtl: u32 = 0
    var gotSmp: u32 = 0
    var prevSmpTs: u64 = 0
    var prevCtlTs: u64 = 0
    while coldPtr.telemetry.popNextPriority(pm, mut &rec) {
        if rec.hdr.schemaVer != telemetry.TELEMETRY_VER || rec.hdr.nodeId != u16(9) { return 212 }
        if rec.hdr.channel == telemetry.RING_CH_CONTROL {
            if gotSmp != u32(0) { return 213 } // priority violation!
            if rec.hdr.seq != (gotCtl +% u32(1)) { return 214 }
            if rec.hdr.serviceId != (u32(500) +% gotCtl) { return 215 }
            if rec.hdr.timestampNs <= prevCtlTs { return 216 }
            prevCtlTs = rec.hdr.timestampNs
            let kindIdx = int(gotCtl) & 3
            if kindIdx == 0 {
                if rec.hdr.recType != telemetry.REC_PROCESS_EXIT || ring.getU32LE(&rec.payload, 0) != (u32(300) +% gotCtl) { return 217 }
            } else if kindIdx == 1 {
                if rec.hdr.recType != telemetry.REC_CRASH_SIGNAL || ring.getU64LE(&rec.payload, 24) != u64(0xdeadbeef) { return 218 }
            } else if kindIdx == 2 {
                if rec.hdr.recType != telemetry.REC_POLICY_DENY || ring.getU16LE(&rec.payload, 6) != u16(5432) || ring.getU32LE(&rec.payload, 16) != u32(13) { return 219 }
            } else {
                if rec.hdr.recType != telemetry.REC_VIP_LEASE_FLIP || ring.getU32LE(&rec.payload, 0) != (gotCtl +% u32(1)) { return 220 }
            }
            gotCtl = gotCtl +% u32(1)
        } else if rec.hdr.channel == telemetry.RING_CH_SAMPLE {
            let expectedSeq = (totalSamples - telemetry.SAMPLE_SLOTS) +% u32(1) +% gotSmp
            if rec.hdr.seq != expectedSeq { return 221 }
            if rec.hdr.recType != telemetry.REC_PROFILE_TICK { return 222 }
            if rec.hdr.timestampNs <= prevSmpTs { return 223 }
            prevSmpTs = rec.hdr.timestampNs
            let expectedRip = u64(0x400000) +% u64(expectedSeq) * u64(16)
            if ring.getU64LE(&rec.payload, 8) != expectedRip { return 224 }
            gotSmp = gotSmp +% u32(1)
        } else {
            return 225
        }
    }

    if gotCtl != u32(200) { return 226 }
    if gotSmp != telemetry.SAMPLE_SLOTS { return 227 }
    if ctrl[0].sampleDroppedCons != expectedDrops { return 228 }
    if ctrl[0].controlDropped != u64(0) { return 229 }

    telemetry.detach(mut &coldPtr.telemetry, mut &core.pool, pm)
    let _f = vm.freeUserAddressSpace(mut &core.pool, pm, cr3)
    if core.pool.livePages() != baseline { return 230 }
    return 0
}

// Test 3: Control-ring saturation safety (dead consumer -> non-blocking, FIFO preserved, exact drop count).
fn testControlSaturation(core: mut &tcb.CoreLocal, coldPtr: mut &cold.CoreColdState, pm: arch.PhysMapper): i32 {
    let baseline = core.pool.livePages()
    let cr3 = match vm.newUserPml4(mut &core.pool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 301 } }
    if !mapUserWindow(mut &core.pool, pm, cr3, USER_WIN_VA, telemetry.TOTAL_WINDOW_PAGES, vm.PTE_WRITABLE | vm.PTE_SHARED | vm.PTE_NX) { return 302 }
    if !telemetry.attachFromUser(mut &coldPtr.telemetry, mut &core.pool, pm, cr3, USER_WIN_VA, 0, 3) { return 303 }

    let extra: u32 = 64
    let total = telemetry.CONTROL_SLOTS +% extra
    var okCount: u32 = 0
    var failCount: u32 = 0
    for i in 0..int(total) {
        let pay = telemetry.encodeVipLeaseFlip(u32(i + 1), u32(1), u32(0), u32(0))
        if coldPtr.telemetry.emitControl(pm, u64(i + 1) * 1000, u32(i + 1), u32(1), wlm.QOS_CRITICAL_SYS, telemetry.REC_VIP_LEASE_FLIP, 0, 16, pay) {
            okCount = okCount +% u32(1)
        } else {
            failCount = failCount +% u32(1)
        }
    }
    if okCount != telemetry.CONTROL_SLOTS || failCount != extra { return 304 }
    let ctrl = pm.sliceMut[telemetry.TelemetryCtrlPage](coldPtr.telemetry.ctrlPhys, 1)
    if ctrl[0].controlDropped != u64(extra) || ctrl[0].controlEmitted != u64(telemetry.CONTROL_SLOTS) { return 305 }

    // Oldest 512 events (1..512) must remain completely intact (non-overwrite FIFO).
    var rec = telemetry.TelemetryRecord.empty()
    var drained: u32 = 0
    while coldPtr.telemetry.popControl(pm, mut &rec) {
        drained = drained +% u32(1)
        if rec.hdr.seq != drained || ring.getU32LE(&rec.payload, 0) != drained { return 306 }
    }
    if drained != telemetry.CONTROL_SLOTS { return 307 }

    // Once drained, control ring accepts new events immediately again.
    let payAfter = telemetry.encodeVipLeaseFlip(u32(9999), u32(4), u32(1), u32(0))
    if !coldPtr.telemetry.emitControl(pm, u64(999_999), u32(88), u32(1), wlm.QOS_CRITICAL_SYS, telemetry.REC_VIP_LEASE_FLIP, 0, 16, payAfter) { return 308 }
    if !coldPtr.telemetry.popControl(pm, mut &rec) { return 309 }
    if ring.getU32LE(&rec.payload, 0) != u32(9999) { return 310 }

    telemetry.detach(mut &coldPtr.telemetry, mut &core.pool, pm)
    let _f = vm.freeUserAddressSpace(mut &core.pool, pm, cr3)
    if core.pool.livePages() != baseline { return 311 }
    return 0
}

// Test 4: 4-core shared-nothing isolation + cold.* helper hooks (ProcessExit, CrashSignal, PolicyDeny, VipLeaseFlip, ProfileTick).
fn testMultiCoreAndHooks(
    cores: mut &[tcb.CoreLocal],
    colds: mut &[cold.CoreColdState],
    hhdm: u64
): i32 {
    let pm = arch.PhysMapper.new(hhdm)
    var cr3s: [4]u64 = [0; 4]
    var baselines: [4]u64 = [0; 4]
    let stride: u64 = 0x0040_0000 // 4 MiB pool per core

    for c in 0..4 {
        initTestCore(mut &cores[c], mut &colds[c], hhdm, byte(c), USABLE_BASE + u64(c) * stride, stride)
        baselines[c] = cores[c].pool.livePages()
        // Minimal 1-slot TCB slab per core so cold.emit* hooks can read Tcb & ServiceCtx.
        let tcbFrame = match cores[c].pool.allocOrderZeroed(pm, 1) { Some(p) { p } None { return 401 } }
        cores[c].tcbsPhys = tcbFrame
        cores[c].tcbCap = u16(4)
        cores[c].tcbHighWater = u16(1)
        let svcFrame = match cores[c].pool.allocOrderZeroed(pm, 3) { Some(p) { p } None { return 402 } }
        cores[c].serviceCtxPhys = svcFrame
        let t = cores[c].tcbPtr(0)
        t[0].id = u16(100 + c)
        t[0].tgid = u16(100 + c)
        t[0].enclave = wlm.EnclaveTag{qosClass: byte(c & 3), flags: 0, deadlineTicks: 0}
        t[0].regs.rip = u64(0x40_1000 + c * 0x100)
        t[0].regs.rsp = u64(0x7fff_8000)
        t[0].regs.rbp = u64(0x7fff_8080)
        t[0].utimeTicks = u32(50 + c)
        t[0].mm.memUsedPages = u32(256 + c)
        var sctx = tcb.zeroServiceCtx()
        sctx.serviceId = u32(1000 + c)
        sctx.serviceGen = u32(2)
        sctx.teamId = u16(c + 1)
        sctx.svcSlot = u16(10 + c)
        if !cores[c].setServiceCtx(pm, 0, sctx) { return 403 }

        cr3s[c] = match vm.newUserPml4(mut &cores[c].pool, pm, KERNEL_CR3_PHYS) { Ok(x) { x } Err(_) { return 404 } }
        if !mapUserWindow(mut &cores[c].pool, pm, cr3s[c], USER_WIN_VA, telemetry.TOTAL_WINDOW_PAGES, vm.PTE_WRITABLE | vm.PTE_SHARED | vm.PTE_NX) { return 405 }
        if !telemetry.attachFromUser(mut &colds[c].telemetry, mut &cores[c].pool, pm, cr3s[c], USER_WIN_VA, byte(c), u16(11)) { return 406 }
    }

    // Flood each core's sample ring with 2,500 ticks via cold.emitProfileTick while firing all 4 control hooks.
    for tick in 0..2500 {
        for c in 0..4 {
            cores[c].ticks = u64(10_000 + tick)
            cold.emitProfileTick(mut &cores[c], pm, 0)
            if tick == 100 { cold.emitPolicyDeny(&cores[c], pm, u32(1000 + c), u32(c), byte(1), u16(c + 1), u16(10 + c), byte(6), true, u16(8080), u32(0x6440_0001), u32(2000), ~u64(12)) }
            if tick == 200 { cold.emitVipLeaseFlip(mut &cores[c], pm, u32(5 + c), u32(8), false, byte(c)) }
            if tick == 300 { cold.emitCrashSignal(mut &cores[c], pm, 0, u64(11), i32(1), u64(0xbad000 + c), false) }
            if tick == 400 { cold.emitProcessExit(mut &cores[c], pm, 0, u64(0), u64(11)) }
        }
    }

    // Single collector drains all 4 cores: each core must yield 4 control events (0 drops) then 1,024 samples.
    var rec = telemetry.TelemetryRecord.empty()
    for c in 0..4 {
        var ctlGot = 0
        var smpGot = 0
        while colds[c].telemetry.popNextPriority(pm, mut &rec) {
            if rec.hdr.coreId != byte(c) || rec.hdr.nodeId != u16(11) { return 410 }
            if rec.hdr.channel == telemetry.RING_CH_CONTROL {
                if smpGot != 0 { return 411 }
                if ctlGot == 0 && rec.hdr.recType != telemetry.REC_POLICY_DENY { return 412 }
                if ctlGot == 1 && rec.hdr.recType != telemetry.REC_VIP_LEASE_FLIP { return 413 }
                if ctlGot == 2 && (rec.hdr.recType != telemetry.REC_CRASH_SIGNAL || rec.hdr.serviceId != u32(1000 + c)) { return 414 }
                if ctlGot == 3 && (rec.hdr.recType != telemetry.REC_PROCESS_EXIT || rec.hdr.serviceId != u32(1000 + c)) { return 415 }
                ctlGot += 1
            } else {
                if rec.hdr.serviceId != u32(1000 + c) { return 416 }
                smpGot += 1
            }
        }
        if ctlGot != 4 || smpGot != int(telemetry.SAMPLE_SLOTS) { return 417 }
        let ctrl = pm.sliceMut[telemetry.TelemetryCtrlPage](colds[c].telemetry.ctrlPhys, 1)
        if ctrl[0].controlDropped != u64(0) || ctrl[0].sampleDroppedCons != u64(2500 - int(telemetry.SAMPLE_SLOTS)) { return 418 }
    }

    // Cleanup all 4 cores and verify zero leaks.
    for c in 0..4 {
        telemetry.detach(mut &colds[c].telemetry, mut &cores[c].pool, pm)
        let _f = vm.freeUserAddressSpace(mut &cores[c].pool, pm, cr3s[c])
        cores[c].pool.freeOrder(pm, cores[c].tcbsPhys, 1)
        cores[c].pool.freeOrder(pm, cores[c].serviceCtxPhys, 3)
        if cores[c].pool.livePages() != baselines[c] { return 419 }
    }
    return 0
}

pub fn bspMain(
    coresBase: u64,
    coldsBase: u64,
    hhdm: u64
): i32 {
    let cores = arch.virtSliceMut[tcb.CoreLocal](coresBase, 4)
    let colds = arch.virtSliceMut[cold.CoreColdState](coldsBase, 4)
    let pm = arch.PhysMapper.new(hhdm)

    initTestCore(mut &cores[0], mut &colds[0], hhdm, 0, USABLE_BASE, USABLE_LEN)
    let r1 = testPinAndLifecycle(mut &cores[0], mut &colds[0], pm)
    if r1 != 0 { return r1 }

    let r2 = testFloodIsolation(mut &cores[0], mut &colds[0], pm)
    if r2 != 0 { return r2 }

    let r3 = testControlSaturation(mut &cores[0], mut &colds[0], pm)
    if r3 != 0 { return r3 }

    let r4 = testMultiCoreAndHooks(cores, colds, hhdm)
    if r4 != 0 { return r4 }

    return 0
}
"""

HOST_C = r"""
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <unistd.h>
#include <sys/mman.h>

static struct __CORE_TYPE__ g_cores[4];
static struct __COLD_TYPE__ g_colds[4];

extern int32_t bspMain(uint64_t coresBase, uint64_t coldsBase, uint64_t hhdm);

_Noreturn void rt_kernel_panic(const uint8_t *msg, size_t len, const char *where) {
    fprintf(stderr, "HOST KERNEL PANIC: %.*s at %s\n", (int)len, (const char *)msg, where ? where : "?");
    _exit(98);
}

int main(void) {
    const size_t RAM_BYTES = 32ULL * 1024ULL * 1024ULL;
    uint8_t *ram = mmap(NULL, RAM_BYTES, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (ram == MAP_FAILED) { perror("mmap"); return 1; }
    memset(g_cores, 0, sizeof(g_cores));
    memset(g_colds, 0, sizeof(g_colds));

    int32_t rc = __RUN_FN__(
        (uint64_t)(uintptr_t)&g_cores[0],
        (uint64_t)(uintptr_t)&g_colds[0],
        (uint64_t)(uintptr_t)ram
    );
    munmap(ram, RAM_BYTES);
    if (rc != 0) {
        fprintf(stderr, "FAIL: LexWatch Phase 1 kernel ring test failed rc=%d\n", rc);
        return 1;
    }
    printf("PASS LexWatch Phase 1 Host Ring Suite:\n");
    printf("  - shmpin security reject (private/RO/MMIO) & zero-leak attach/detach/exit\n");
    printf("  - 100,000-sample flood with 0 hot-path allocations & exact drop accounting (98,976)\n");
    printf("  - 200 interleaved LifecycleControlRing events drained in FIFO order with 0 drops\n");
    printf("  - Control-ring saturation non-blocking FIFO preservation (512 kept, 64 dropped)\n");
    printf("  - 4-core shared-nothing isolation & cold.* ProcessExit/CrashSignal/PolicyDeny/VipLeaseFlip/ProfileTick hooks\n");
    return 0;
}
"""


def find_one(pattern: str, text: str, label: str) -> str:
    matches = sorted(set(re.findall(pattern, text)))
    if len(matches) != 1:
        raise RuntimeError(f"Expected 1 match for {label} ({pattern}), got {matches}")
    return matches[0]


def verify_zero_lock_telemetry(obj_path: Path) -> None:
    dis = subprocess.run(
        [OBJDUMP, "-d", str(obj_path)],
        capture_output=True, text=True, check=True,
    ).stdout
    in_tel = False
    bad: list[str] = []
    for line in dis.splitlines():
        m_fn = re.match(r"^[0-9a-f]+\s+<([^>]+)>:", line)
        if m_fn:
            fn = m_fn.group(1)
            in_tel = ("telemetry_" in fn or "cold_emit" in fn or "cold_telemetry" in fn)
            continue
        if in_tel and (re.search(r"\block\b", line) or re.search(r"\bxchg\b.*\(", line)):
            bad.append(line.strip())
    if bad:
        raise RuntimeError("Zero-lock violation in telemetry code:\n" + "\n".join(bad[:10]))
    print("PASS Zero-Lock Gate: 0 LOCK/XCHG instructions in kernel/telemetry.lxl & cold.emit*")


def main() -> int:
    if not LXLC.exists():
        print(f"FAIL: compiler not found at {LXLC}", file=sys.stderr)
        return 1

    lib_dir = KERNEL_POC / "lib"
    env = os.environ.copy()
    env.setdefault("LXL_LIB", str(REPO_ROOT / "lexell" / "lib"))

    with tempfile.TemporaryDirectory(prefix="lxl-watch-ring-") as tmp:
        tmpdir = Path(tmp)
        for src in (KERNEL_POC / "kernel").glob("*.lxl"):
            shutil.copy2(src, tmpdir / src.name)
        test_lxl = tmpdir / "watch_tests.lxl"
        test_lxl.write_text(HARNESS_LXL)

        emit = subprocess.run(
            [str(LXLC), str(test_lxl), "--kernel", "--emit-c", "-L", str(lib_dir)],
            capture_output=True, text=True, env=env, check=False,
        )
        if emit.returncode != 0:
            print(f"FAIL: lxlc --kernel failed:\n{emit.stderr}", file=sys.stderr)
            return 1

        c_src = emit.stdout
        core_type = find_one(r"\bstruct\s+(S\d+_tcb_CoreLocal)\b", c_src, "CoreLocal")
        cold_type = find_one(r"\bstruct\s+(S\d+_cold_CoreColdState)\b", c_src, "CoreColdState")
        run_fn = "bspMain"

        driver = (
            HOST_C
            .replace("__CORE_TYPE__", core_type)
            .replace("__COLD_TYPE__", cold_type)
            .replace("__RUN_FN__", run_fn)
        )
        combined_c = tmpdir / "watch_host.c"
        combined_o = tmpdir / "watch_host.o"
        host_bin = tmpdir / "watch_host"
        combined_c.write_text(c_src + "\n" + driver)

        cc_obj = subprocess.run(
            [CC, "-std=gnu11", "-O2", "-Wall", "-Wextra", "-Wno-unused-function",
             "-c", str(combined_c), "-o", str(combined_o)],
            capture_output=True, text=True, check=False,
        )
        if cc_obj.returncode != 0:
            print(f"FAIL: host C compilation failed:\n{cc_obj.stderr}", file=sys.stderr)
            return 1

        verify_zero_lock_telemetry(combined_o)

        cc_link = subprocess.run(
            [CC, "-O2", str(combined_o), "-o", str(host_bin)],
            capture_output=True, text=True, check=False,
        )
        if cc_link.returncode != 0:
            print(f"FAIL: host C link failed:\n{cc_link.stderr}", file=sys.stderr)
            return 1

        run_res = subprocess.run([str(host_bin)], check=False)
        if run_res.returncode != 0:
            return run_res.returncode

        # Also compile and run user/lexwatch.lxl natively via lxlc --selftest
        watch_bin = tmpdir / "lexwatch"
        w_build = subprocess.run(
            [str(LXLC), str(KERNEL_POC / "user" / "lexwatch.lxl"), "-O", "-o", str(watch_bin)],
            capture_output=True, text=True, env=env, check=False,
        )
        if w_build.returncode != 0:
            print(f"FAIL: building user/lexwatch.lxl:\n{w_build.stderr}", file=sys.stderr)
            return 1

        w_run = subprocess.run([str(watch_bin), "--selftest"], check=False)
        if w_run.returncode != 0:
            return w_run.returncode

    return 0


if __name__ == "__main__":
    sys.exit(main())
