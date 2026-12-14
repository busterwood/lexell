#!/usr/bin/env python3
"""Host functional integration tests for LexellKernel Stages 3-6."""

from __future__ import annotations

import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import tempfile

KERNEL_POC = Path(__file__).resolve().parent.parent
REPO_ROOT = KERNEL_POC.parent.parent
LXLC = Path(os.environ.get("LXLC") or (REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"))
CC = os.environ.get("CC") or "cc"

SUBSYS_TESTS_LXL = """\
import "arch"
import "./pmm"
import "./vm"
import "./elf"
import "./virtio_blk"
import "./lexring"
import "./pipe"
import "./ring"
import "./tcb"
import "./uart"
import "./wlm"
import "./sched"
import "./vfs"
import "./kbd"
import "./fb"
import "./uaccess"
import "./iommu"
import "./vfio"
import "./acpi"
import "./ext2"

const REPORT_CR3: int          = 0
const REPORT_ENTRY_RIP: int    = 1
const REPORT_INITIAL_RSP: int  = 2
const REPORT_INITIAL_BRK: int  = 3
const REPORT_ENTRY_PHYS: int   = 4
const REPORT_VQ0_P0: int       = 5
const REPORT_VQ0_P1: int       = 6
const REPORT_VQ1_P0: int       = 7
const REPORT_VQ1_P1: int       = 8
const REPORT_CTRL_PHYS: int    = 9
const REPORT_SQ_PHYS: int      = 10
const REPORT_CQ_PHYS: int      = 11
const REPORT_ARENA_PHYS: int   = 12
const REPORT_STAGE_DONE: int   = 13

const KERNEL_CR3_PHYS: u64     = 0x0000_2000
const POSIX_READER_PHYS: u64   = 0x0000_3000
const STAGE4_DATA_PHYS: u64    = 0x0000_4000
const USABLE_BASE: u64         = 0x0001_0000
const USABLE_LEN: u64          = 0x00ff_0000

fn initQueueDescriptors(pm: arch.PhysMapper, p0: u64) {
    let descs = pm.sliceMut[virtio_blk.VirtqDesc](p0 + virtio_blk.OFF_DESC, virtio_blk.QUEUE_SIZE)
    for s in 0..virtio_blk.MAX_SLOTS {
        let d0 = s * 3
        let d1 = d0 + 1
        let d2 = d0 + 2
        descs[d0] = virtio_blk.VirtqDesc{
            addr: p0 + virtio_blk.OFF_HDRS + u64(s * 16),
            len: 16,
            flags: 1,
            next: u16(d1)
        }
        descs[d1] = virtio_blk.VirtqDesc{
            addr: 0,
            len: 4096,
            flags: 3,
            next: u16(d2)
        }
        descs[d2] = virtio_blk.VirtqDesc{
            addr: p0 + virtio_blk.OFF_STATUS + u64(s),
            len: 1,
            flags: 2,
            next: 0
        }
    }
}

fn checkI32RoundTrip(buf: mut &[byte], v: i32): bool {
    ring.putI32LE(buf, 0, v)
    return ring.getI32LE(buf, 0) == v
}

fn copyLit(dst: mut &[byte], off: int, s: &str) {
    let raw = s.bytes()
    for i in 0..len(raw) {
        dst[off + i] = raw[i]
    }
}

fn runStep10Vfs(
    core0: mut &tcb.CoreLocal,
    pm: arch.PhysMapper
): i32 {
    // Rung 1A: CoreVfs.rename/chmod/truncateTo + 128 KiB tmpfs growth zero-leak
    let baseline = core0.pool.livePages()
    core0.vfs.init()

    // 1. 128 KiB tmpfs growth zero-leak + truncateTo (extend, shrink, zero)
    let bigIdx = core0.vfs.createFile("/tmp/big.bin".bytes(), 0x81a4)
    if bigIdx < 0 { return 1001 }
    let chunkPhys = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 1001 } }
    let chunk = pm.sliceMut[byte](chunkPhys, 4096)
    for i in 0..4096 { chunk[i] = byte((i * 7 + 3) & 0xff) }
    // Write 128 KiB (32 pages) in 4 KiB increments
    for blk in 0..32 {
        chunk[0] = byte(blk)
        let wres = core0.vfs.writeFile(mut &core0.pool, pm, bigIdx, u32(blk * 4096), chunk)
        if wres != 4096 {
            core0.pool.freeFrame(pm, chunkPhys)
            return 1002
        }
    }
    core0.pool.freeFrame(pm, chunkPhys)
    if core0.vfs.nodes[bigIdx].size != 131072 { return 1003 }
    if core0.vfs.nodes[bigIdx].capBytes != 131072 { return 1004 }
    if core0.pool.livePages() != baseline + 32 { return 1005 }

    // Verify contents across the 128 KiB file
    var rblk: [64]byte = [0; 64]
    for blk in 0..32 {
        if core0.vfs.readFile(pm, bigIdx, u32(blk * 4096), mut &rblk) != 64 { return 1006 }
        if rblk[0] != byte(blk) || rblk[1] != byte(10) { return 1007 }
    }

    // chmod check
    if core0.vfs.chmod("/tmp/big.bin".bytes(), 0x1ed) != 0 { return 1008 }
    if (core0.vfs.nodes[bigIdx].mode & 0x0fff) != 0x1ed { return 1009 }
    if core0.vfs.chmod("/tmp/missing".bytes(), 0x1a4) != -2 { return 1010 }

    // truncateTo shrink + re-extend zero check + truncate to 0 frees pages
    if core0.vfs.truncateTo(mut &core0.pool, pm, bigIdx, 100) != 0 { return 1011 }
    if core0.vfs.nodes[bigIdx].size != 100 { return 1012 }
    if core0.vfs.truncateTo(mut &core0.pool, pm, bigIdx, 200) != 0 { return 1013 }
    if core0.vfs.readFile(pm, bigIdx, 100, mut &rblk) != 64 { return 1014 }
    for k in 0..64 {
        if rblk[k] != 0 { return 1015 }
    }
    if core0.vfs.truncateTo(mut &core0.pool, pm, bigIdx, 0) != 0 { return 1016 }
    if core0.pool.livePages() != baseline { return 1017 }

    // 2. rename checks (file rename, overwrite, dir rename updating children, error cases)
    if core0.vfs.createDir("/tmp/d1".bytes(), 0x41ed) < 0 { return 1018 }
    let f1 = core0.vfs.createFile("/tmp/d1/a.txt".bytes(), 0x81a4)
    if f1 < 0 { return 1019 }
    var msg: [4]byte = [0; 4]
    copyLit(mut &msg, 0, "test")
    if core0.vfs.writeFile(mut &core0.pool, pm, f1, 0, &msg) != 4 { return 1020 }

    if core0.vfs.rename(mut &core0.pool, pm, "/tmp/d1/a.txt".bytes(), "/tmp/d1/b.txt".bytes()) != 0 { return 1021 }
    if core0.vfs.find("/tmp/d1/a.txt".bytes()) >= 0 { return 1022 }
    if core0.vfs.find("/tmp/d1/b.txt".bytes()) < 0 { return 1023 }

    // Overwrite existing file (/tmp/big.bin -> /tmp/d1/b.txt frees old f1 page!)
    if core0.vfs.rename(mut &core0.pool, pm, "/tmp/big.bin".bytes(), "/tmp/d1/b.txt".bytes()) != 0 { return 1024 }
    if core0.vfs.find("/tmp/big.bin".bytes()) >= 0 { return 1025 }
    if core0.pool.livePages() != baseline { return 1026 }

    // Rename directory /tmp/d1 -> /tmp/d2 (must update child /tmp/d1/b.txt -> /tmp/d2/b.txt)
    if core0.vfs.rename(mut &core0.pool, pm, "/tmp/d1".bytes(), "/tmp/d2".bytes()) != 0 { return 1027 }
    if core0.vfs.find("/tmp/d2".bytes()) < 0 { return 1028 }
    if core0.vfs.find("/tmp/d2/b.txt".bytes()) < 0 { return 1029 }
    if core0.vfs.rename(mut &core0.pool, pm, "/tmp/nope".bytes(), "/tmp/x".bytes()) != -2 { return 1030 }
    if core0.vfs.unlink(mut &core0.pool, pm, "/tmp/d2/b.txt".bytes(), false) != 0 { return 1031 }
    if core0.vfs.unlink(mut &core0.pool, pm, "/tmp/d2".bytes(), true) != 0 { return 1032 }
    if core0.pool.livePages() != baseline { return 1033 }
    return 0
}

fn runStep10(
    core0: mut &tcb.CoreLocal,
    pm: arch.PhysMapper,
    elfVaddr: u64,
    elfSize: u64
): i32 {
    let baseline = core0.pool.livePages()

    // 3. vm.detachUserPage (zero-copy remap + zero-leak free)
    let uCr3 = match vm.newUserPml4(mut &core0.pool, pm, KERNEL_CR3_PHYS) {
        Ok(c)  { c }
        Err(_) { return 1034 }
    }
    let pg = match core0.pool.allocZeroed(pm) { Some(f) { f } None { return 1035 } }
    let pgWords = pm.sliceMut[u64](pg, 512)
    pgWords[0] = 0xcafe_babe_1122_3344
    let _m1 = match vm.mapUserPage(mut &core0.pool, pm, uCr3, 0x0000_2000_0000_0000, pg, vm.PTE_WRITABLE | vm.PTE_NX) {
        Ok(_)  { true }
        Err(_) { return 1036 }
    }
    let liveBeforeDetach = core0.pool.livePages()
    let detached = match vm.detachUserPage(pm, uCr3, 0x0000_2000_0000_0000) {
        Some(e) { e }
        None    { return 1037 }
    }
    if core0.pool.livePages() != liveBeforeDetach { return 1038 }
    if (detached & vm.PTE_ADDR_MASK) != pg { return 1039 }
    match vm.lookupUserPage(pm, uCr3, 0x0000_2000_0000_0000) {
        Some(_) { return 1040 }
        None    {}
    }
    let _m2 = match vm.mapUserPage(
        mut &core0.pool, pm, uCr3, 0x0000_2000_0001_0000,
        detached & vm.PTE_ADDR_MASK, detached & (vm.PTE_WRITABLE | vm.PTE_NX)
    ) {
        Ok(_)  { true }
        Err(_) { return 1041 }
    }
    let lookedUp = match vm.lookupUserPage(pm, uCr3, 0x0000_2000_0001_0000) {
        Some(p) { p }
        None    { return 1042 }
    }
    if lookedUp != pg { return 1043 }
    let _f4 = vm.freeUserAddressSpace(mut &core0.pool, pm, uCr3)
    if core0.pool.livePages() != baseline { return 1044 }

    // 4. elf.loadStaticElfArgvEnvp stack layout + zero-leak
    var aBuf: [512]byte = [0; 512]
    var aLens: [8]u16   = [0; 8]
    copyLit(mut &aBuf, 0, "/bin/app")
    aLens[0] = 8
    copyLit(mut &aBuf, 8, "--flag")
    aLens[1] = 6

    var eBuf: [512]byte = [0; 512]
    var eLens: [8]u16   = [0; 8]
    copyLit(mut &eBuf, 0, "PATH=/bin")
    eLens[0] = 9
    copyLit(mut &eBuf, 9, "HOME=/")
    eLens[1] = 6

    let modBytes = arch.bootModuleSlice(elfVaddr, elfSize)
    let loaded4 = match elf.loadStaticElfArgvEnvp(
        mut &core0.pool, pm, KERNEL_CR3_PHYS, modBytes, &aBuf, &aLens, 2, &eBuf, &eLens, 2
    ) {
        Ok(l)  { l }
        Err(_) { return 1045 }
    }
    if (loaded4.initialRsp & 0xf) != 0 { return 1046 }
    let spPhys4 = match vm.lookupUserPage(pm, loaded4.cr3, loaded4.initialRsp & pmm.PAGE_MASK) {
        Some(p) { p }
        None    { return 1047 }
    }
    let spW = pm.sliceMut[u64](spPhys4 + (loaded4.initialRsp & 0xfff), 16)
    // [0]=argc(2), [1]=argv0, [2]=argv1, [3]=0, [4]=envp0, [5]=envp1, [6]=0, [7]=AT_PAGESZ(6)
    if spW[0] != 2 || spW[3] != 0 || spW[4] == 0 || spW[5] == 0 || spW[6] != 0 || spW[7] != 6 {
        return 1048
    }
    let _f5 = vm.freeUserAddressSpace(mut &core0.pool, pm, loaded4.cr3)
    if core0.pool.livePages() != baseline { return 1049 }

    return 0
}

pub fn bspMain(
    step: u32,
    core0: mut &tcb.CoreLocal,
    core1: mut &tcb.CoreLocal,
    r01: mut &ring.SpscRing,
    r10: mut &ring.SpscRing,
    hhdmBase: u64,
    elfVaddr: u64,
    elfSize: u64,
    db0Va: u64,
    db1Va: u64,
    reportPhys: u64
): i32 {
    let pm  = arch.PhysMapper.new(hhdmBase)
    let rep = pm.sliceMut[u64](reportPhys, 512)

    if step == 1 {
        // Stage 3: PMM + 4-level VM + real static ELF64 loader
        core0.coreId    = 0
        core0.hasSerial = true
        core0.activeIdx = 0xff
        core0.hhdmBase  = hhdmBase
        core0.serial    = uart.Uart16550.initCom1()
        core0.serial.writeStr("[host-test] Stage 3 starting\\n")

        core1.coreId    = 1
        core1.hasSerial = false
        core1.activeIdx = 0xff
        core1.hhdmBase  = hhdmBase

        let halfLen = (USABLE_LEN / 2) & pmm.PAGE_MASK
        core0.pool = pmm.FramePool.init(USABLE_BASE, USABLE_BASE + halfLen)
        core1.pool = pmm.FramePool.init(USABLE_BASE + halfLen, USABLE_BASE + USABLE_LEN)

        // Populate higher-half kernel PML4 entries 256..511 with sentinels
        let kPml4 = pm.sliceMut[u64](KERNEL_CR3_PHYS, 512)
        for i in 256..512 {
            kPml4[i] = 0x0000_cafe_0000_0003 + u64(i) * pmm.PAGE_SIZE
        }

        // PMM allocZeroed / freeFrame / freelist reuse + re-zeroing
        let f1 = match core0.pool.allocZeroed(pm) {
            Some(f) { f }
            None { return 101 }
        }
        let f1Words = pm.sliceMut[u64](f1, 512)
        for i in 0..512 {
            f1Words[i] = 0xdead_beef_0000_0000 + u64(i)
        }
        core0.pool.freeFrame(pm, f1)
        if core0.pool.freeCount != 1 { return 102 }

        let f2 = match core0.pool.allocZeroed(pm) {
            Some(f) { f }
            None { return 103 }
        }
        if f2 != f1 || core0.pool.freeCount != 0 { return 104 }
        let f2Words = pm.sliceMut[u64](f2, 512)
        for i in 0..512 {
            if f2Words[i] != 0 { return 105 }
        }
        core0.pool.freeFrame(pm, f2)

        // PMM allocContiguousZeroed
        let c0 = match core0.pool.allocContiguousZeroed(pm, 4) {
            Some(f) { f }
            None { return 106 }
        }
        for p in 0..4 {
            let cw = pm.sliceMut[u64](c0 + u64(p) * pmm.PAGE_SIZE, 512)
            for i in 0..512 {
                if cw[i] != 0 { return 107 }
            }
        }

        // VM higher-half safety check
        match vm.mapUserPage(mut &core0.pool, pm, KERNEL_CR3_PHYS, 0xffff_8000_0000_0000, c0, vm.PTE_WRITABLE) {
            Ok(_)  { return 108 }
            Err(_) {}
        }

        // Load real compiled lexell_ring_worker.elf
        let modBytes = arch.bootModuleSlice(elfVaddr, elfSize)
        let loaded = match elf.loadStaticElf(mut &core0.pool, pm, KERNEL_CR3_PHYS, modBytes, "lexell_ring_worker") {
            Ok(l)  { l }
            Err(_) { return 109 }
        }

        if (loaded.initialRsp & 0xf) != 0 { return 110 }

        // Verify higher-half entries copied into user PML4, and no PTE_USER on higher half
        let uPml4 = pm.sliceMut[u64](loaded.cr3, 512)
        for i in 256..512 {
            if uPml4[i] != kPml4[i] { return 111 }
        }
        match vm.lookupUserPage(pm, loaded.cr3, 0xffff_8000_0000_0000) {
            Some(_) { return 112 }
            None {}
        }

        let entryPhys = match vm.lookupUserPage(pm, loaded.cr3, loaded.entryRip & pmm.PAGE_MASK) {
            Some(p) { p }
            None    { return 113 }
        }

        rep[REPORT_CR3]         = loaded.cr3
        rep[REPORT_ENTRY_RIP]   = loaded.entryRip
        rep[REPORT_INITIAL_RSP] = loaded.initialRsp
        rep[REPORT_INITIAL_BRK] = loaded.initialBrk
        rep[REPORT_ENTRY_PHYS]  = entryPhys

        // Verify spawnLoadedElf initializes TCB slot 0 properly
        sched.spawnLoadedElf(core0, 0, loaded)
        if core0.tcbs[0].regs.rip != loaded.entryRip { return 114 }
        if core0.tcbs[0].regs.rsp != loaded.initialRsp { return 115 }
        if core0.tcbs[0].regs.cr3 != loaded.cr3 { return 116 }
        if core0.tcbs[0].regs.rflags != 0x0202 { return 117 }
        match core0.popReady() {
            Some(slot) { if slot != 0 { return 118 } }
            None       { return 119 }
        }

        rep[REPORT_STAGE_DONE] = 3
        return 0
    }

    if step == 2 {
        // Stage 4a: VirtIO-Blk queue setup & 4 KiB read submission
        let p0 = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 201 } }
        let p1 = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 202 } }
        initQueueDescriptors(pm, p0)

        core0.blkQueue.initFromHandoff(p0, p1, db0Va, 0)
        core0.tcbs[3].state = tcb.TaskState.Waiting
        core0.tcbs[3].cont  = tcb.SyscallCont.WaitVirtioBlk{physDst: STAGE4_DATA_PHYS, len: 4096}

        let waiter = virtio_blk.IoWaiter.PosixTcb{tcbIdx: 3, byteLen: 4096, enclave: wlm.EnclaveTag.defaultInteractive()}
        if !core0.blkQueue.trySubmit4k(pm, false, 17, STAGE4_DATA_PHYS, waiter, wlm.EnclaveTag.defaultInteractive()) {
            return 203
        }
        if !core0.blkQueue.pendingDoorbell { return 204 }
        if core0.blkQueue.availIdx != 1 { return 205 }
        if core0.blkQueue.freeSlotMask != 0xffff_fffe { return 206 }

        core0.blkQueue.flushDoorbellIfNeeded()
        if core0.blkQueue.pendingDoorbell { return 207 }

        rep[REPORT_VQ0_P0] = p0
        rep[REPORT_VQ0_P1] = p1
        return 0
    }

    if step == 3 {
        // Stage 4b: VirtIO-Blk completion wakes TCB 3 onto readyRing with rax == 4096
        sched.completeVirtioUsedRing(core0, r01, pm)

        if core0.blkQueue.lastUsedIdx != 1 { return 301 }
        if core0.blkQueue.freeSlotMask != 0xffff_ffff { return 302 }
        if core0.tcbs[3].regs.rax != 4096 { return 303 }
        match core0.tcbs[3].cont {
            tcb.SyscallCont.None {}
            else { return 304 }
        }
        match core0.popReady() {
            Some(s) { if s != 3 { return 305 } }
            None    { return 306 }
        }
        rep[REPORT_STAGE_DONE] = 4
        return 0
    }

    if step == 4 {
        // Stage 5a: LexRing SQ/CQ + 2 MiB DMA arena setup & SQ LXL_OP_BLK_READ_4K submission
        let packedPipe0: u32 = (u32(1) << 16) | 0
        match pipe.CorePipe.initInPlace(mut &core0.pipes[0], mut &core0.pool, pm, 1) {
            Ok(_) {
                core0.defaultPipeHandle = packedPipe0
            }
            Err(_) { return 401 }
        }

        let q1P0 = match core1.pool.allocZeroed(pm) { Some(p) { p } None { return 402 } }
        let q1P1 = match core1.pool.allocZeroed(pm) { Some(p) { p } None { return 403 } }
        initQueueDescriptors(pm, q1P0)
        core1.blkQueue.initFromHandoff(q1P0, q1P1, db1Va, 1)
        core1.defaultPipeHandle = packedPipe0

        let workerCr3 = match vm.newUserPml4(mut &core1.pool, pm, KERNEL_CR3_PHYS) {
            Ok(c)  { c }
            Err(_) { return 404 }
        }
        let attached = match lexring.setupRingsForTask(mut &core1.pool, pm, workerCr3, 0, packedPipe0) {
            Ok(a)  { a }
            Err(_) { return 405 }
        }
        core1.nativeRing = attached

        // Verify page mappings for ring pages & end of 2 MiB arena
        match vm.lookupUserPage(pm, workerCr3, lexring.USER_RING_VADDR + 0x0000) {
            Some(p) { if p != attached.ctrlPhys { return 406 } }
            None    { return 407 }
        }
        match vm.lookupUserPage(pm, workerCr3, lexring.USER_RING_VADDR + 0x1000) {
            Some(p) { if p != attached.sqPhys { return 408 } }
            None    { return 409 }
        }
        match vm.lookupUserPage(pm, workerCr3, lexring.USER_RING_VADDR + 0x2000) {
            Some(p) { if p != attached.cqPhys { return 410 } }
            None    { return 411 }
        }
        match vm.lookupUserPage(pm, workerCr3, lexring.USER_ARENA_VADDR + 511 * pmm.PAGE_SIZE) {
            Some(p) { if p != attached.arenaPhysBase + 511 * pmm.PAGE_SIZE { return 412 } }
            None    { return 413 }
        }

        let ctrl = pm.sliceMut[lexring.RingCtrlPage](attached.ctrlPhys, 1)
        if ctrl[0].defaultPipeHandle != packedPipe0 { return 414 }

        // Push LXL_OP_BLK_READ_4K into SqEntry[0]
        let sq = pm.sliceMut[lexring.SqEntry](attached.sqPhys, lexring.SQ_RING_SIZE)
        sq[0] = lexring.SqEntry{
            opcode: lexring.LXL_OP_BLK_READ_4K,
            handleIdx: 0,
            arenaOffset: 4096,
            byteLen: 4096,
            sectorOrArg: 42,
            coroPtr: 0x1234_5678_9abc_def0,
            enclave: wlm.EnclaveTag.defaultInteractive(),
            flags: 0,
            pad: [0; 24]
        }
        arch.storeReleaseU32(mut &ctrl[0].sqTail, 1)

        var noSockMap: [32]byte = [0xff; 32]
        let _w0 = lexring.drainNativeSq(mut &core1.nativeRing, mut &core1.blkQueue, r10, pm, wlm.EnclaveTag.defaultInteractive(), mut &core1.net, &noSockMap)
        if ctrl[0].sqHead != 1 { return 415 }
        if core1.blkQueue.availIdx != 1 { return 416 }

        rep[REPORT_VQ1_P0]     = q1P0
        rep[REPORT_VQ1_P1]     = q1P1
        rep[REPORT_CTRL_PHYS]  = attached.ctrlPhys
        rep[REPORT_SQ_PHYS]    = attached.sqPhys
        rep[REPORT_CQ_PHYS]    = attached.cqPhys
        rep[REPORT_ARENA_PHYS] = attached.arenaPhysBase
        return 0
    }

    if step == 5 {
        // Stage 5b: VirtIO completion on Core 1 posts CqEntry[0] and wakes parked native worker
        let ctrl = pm.sliceMut[lexring.RingCtrlPage](core1.nativeRing.ctrlPhys, 1)
        arch.storeReleaseU32(mut &ctrl[0].needWakeup, 1)

        sched.completeVirtioUsedRing(core1, r10, pm)

        if ctrl[0].cqTail != 1 { return 501 }
        if ctrl[0].needWakeup != 0 { return 502 }

        let cq = pm.sliceMut[lexring.CqEntry](core1.nativeRing.cqPhys, lexring.CQ_RING_SIZE)
        if cq[0].coroPtr != 0x1234_5678_9abc_def0 { return 503 }
        if cq[0].result != 4096 { return 504 }

        match core1.popReady() {
            Some(s) { if s != 0 { return 505 } }
            None    { return 506 }
        }
        rep[REPORT_STAGE_DONE] = 5
        return 0
    }

    if step == 6 {
        // Stage 6: Cross-core pipe direct rendezvous + buffered drain + backpressure + -EPIPE + EOF
        let packedPipe0 = core1.defaultPipeHandle
        let ctrl = pm.sliceMut[lexring.RingCtrlPage](core1.nativeRing.ctrlPhys, 1)
        let sq   = pm.sliceMut[lexring.SqEntry](core1.nativeRing.sqPhys, lexring.SQ_RING_SIZE)
        let cq   = pm.sliceMut[lexring.CqEntry](core1.nativeRing.cqPhys, lexring.CQ_RING_SIZE)

        // Test putI32LE / getI32LE boundary values first
        var tmpBuf: [8]byte = [0; 8]
        if !checkI32RoundTrip(mut &tmpBuf, -1) { return 600 }
        if !checkI32RoundTrip(mut &tmpBuf, -11) { return 601 }
        if !checkI32RoundTrip(mut &tmpBuf, -32) { return 602 }
        if !checkI32RoundTrip(mut &tmpBuf, -2147483648) { return 603 }
        if !checkI32RoundTrip(mut &tmpBuf, 0) { return 604 }
        if !checkI32RoundTrip(mut &tmpBuf, 2147483647) { return 605 }

        // 6a. Direct rendezvous: park Core 0 POSIX reader on Pipe 0
        match core0.pipes[0].posixRead(pm, r01, 2, POSIX_READER_PHYS, 4096) {
            pipe.PipeReadResult.ParkCaller {}
            pipe.PipeReadResult.ImmediateBytes(_) { return 606 }
        }

        // Core 1 writes 4096 bytes of patterned data into its DMA arena at offset 8192
        let srcBuf = pm.sliceMut[byte](core1.nativeRing.arenaPhysBase + 8192, 4096)
        for i in 0..4096 {
            srcBuf[i] = byte((i * 13 + 7) & 0xff)
        }

        var sqT = ctrl[0].sqTail
        sq[int(sqT) & lexring.SQ_RING_MASK] = lexring.SqEntry{
            opcode: lexring.LXL_OP_PIPE_WRITE,
            handleIdx: packedPipe0,
            arenaOffset: 8192,
            byteLen: 4096,
            sectorOrArg: 0,
            coroPtr: 0xfeed_0001,
            enclave: wlm.EnclaveTag.defaultInteractive(),
            flags: 0,
            pad: [0; 24]
        }
        sqT = sqT +% 1
        arch.storeReleaseU32(mut &ctrl[0].sqTail, sqT)
        var noSockMap: [32]byte = [0xff; 32]
        let _w1 = lexring.drainNativeSq(mut &core1.nativeRing, mut &core1.blkQueue, r10, pm, wlm.EnclaveTag.defaultInteractive(), mut &core1.net, &noSockMap)

        // Core 0 pops OP_PIPE_WRITE from r10 -> direct rendezvous into POSIX_READER_PHYS
        let wMsg = match r10.tryPop() { Some(m) { m } None { return 607 } }
        if wMsg.opcode != ring.OP_PIPE_WRITE { return 608 }
        let wCmd = wMsg.decodePipeWrite()
        var wokenBytes: u32 = 0
        match core0.pipes[0].onRemoteWrite(pm, r01, wMsg.senderCore, wCmd, mut &wokenBytes) {
            Some(tid) { if tid != 2 || wokenBytes != 4096 { return 609 } }
            None      { return 610 }
        }

        // Verify direct-copied bytes in Core 0's POSIX_READER_PHYS
        let dstBuf = pm.sliceMut[byte](POSIX_READER_PHYS, 4096)
        for i in 0..4096 {
            if dstBuf[i] != byte((i * 13 + 7) & 0xff) { return 611 }
        }

        // Core 1 pops OP_PIPE_ACK(0xfeed_0001, 4096) from r01
        let ack1 = match r01.tryPop() { Some(m) { m } None { return 612 } }
        if ack1.opcode != ring.OP_PIPE_ACK { return 613 }
        if ring.getU64LE(&ack1.payload, 0) != 0xfeed_0001 { return 614 }
        if ring.getI32LE(&ack1.payload, 8) != 4096 { return 615 }
        let _cq1 = lexring.postNativeCq(&core1.nativeRing, pm, 0xfeed_0001, 4096)

        // 6b. Buffered write + posixRead drain
        let srcBuf2 = pm.sliceMut[byte](core1.nativeRing.arenaPhysBase + 12288, 4096)
        for i in 0..4096 {
            srcBuf2[i] = byte((i * 29 + 3) & 0xff)
        }
        sq[int(sqT) & lexring.SQ_RING_MASK] = lexring.SqEntry{
            opcode: lexring.LXL_OP_PIPE_WRITE,
            handleIdx: packedPipe0,
            arenaOffset: 12288,
            byteLen: 4096,
            sectorOrArg: 0,
            coroPtr: 0xfeed_0002,
            enclave: wlm.EnclaveTag.defaultInteractive(),
            flags: 0,
            pad: [0; 24]
        }
        sqT = sqT +% 1
        arch.storeReleaseU32(mut &ctrl[0].sqTail, sqT)
        let _w2 = lexring.drainNativeSq(mut &core1.nativeRing, mut &core1.blkQueue, r10, pm, wlm.EnclaveTag.defaultInteractive(), mut &core1.net, &noSockMap)

        let wMsg2 = match r10.tryPop() { Some(m) { m } None { return 616 } }
        var woken2: u32 = 0
        match core0.pipes[0].onRemoteWrite(pm, r01, wMsg2.senderCore, wMsg2.decodePipeWrite(), mut &woken2) {
            Some(_) { return 617 }
            None    {}
        }
        let ack2 = match r01.tryPop() { Some(m) { m } None { return 618 } }
        if ring.getI32LE(&ack2.payload, 8) != 4096 { return 619 }

        match core0.pipes[0].posixRead(pm, r01, 2, POSIX_READER_PHYS, 4096) {
            pipe.PipeReadResult.ImmediateBytes(got) { if got != 4096 { return 620 } }
            pipe.PipeReadResult.ParkCaller          { return 621 }
        }
        for i in 0..4096 {
            if dstBuf[i] != byte((i * 29 + 3) & 0xff) { return 622 }
        }

        // 6c. Backpressure: fill 64 KiB pipe buffer (16 * 4096), then send 17th write (parks!)
        for k in 0..16 {
            let off = u32((k + 4) * 4096)
            let fillSlice = pm.sliceMut[byte](core1.nativeRing.arenaPhysBase + u64(off), 4096)
            fillSlice[0] = byte(k + 1)
            sq[int(sqT) & lexring.SQ_RING_MASK] = lexring.SqEntry{
                opcode: lexring.LXL_OP_PIPE_WRITE,
                handleIdx: packedPipe0,
                arenaOffset: off,
                byteLen: 4096,
                sectorOrArg: 0,
                coroPtr: 0xbeef_0000 + u64(k),
                enclave: wlm.EnclaveTag.defaultInteractive(),
                flags: 0,
                pad: [0; 24]
            }
            sqT = sqT +% 1
            arch.storeReleaseU32(mut &ctrl[0].sqTail, sqT)
            let _w3 = lexring.drainNativeSq(mut &core1.nativeRing, mut &core1.blkQueue, r10, pm, wlm.EnclaveTag.defaultInteractive(), mut &core1.net, &noSockMap)

            let wm = match r10.tryPop() { Some(m) { m } None { return 623 } }
            var wb: u32 = 0
            let _wake = core0.pipes[0].onRemoteWrite(pm, r01, wm.senderCore, wm.decodePipeWrite(), mut &wb)
            let ak = match r01.tryPop() { Some(m) { m } None { return 624 } }
            if ring.getI32LE(&ak.payload, 8) != 4096 { return 625 }
        }
        if core0.pipes[0].freeSpace() != 0 { return 626 }

        // 17th write -> must park without ack
        let parkSlice = pm.sliceMut[byte](core1.nativeRing.arenaPhysBase + 20 * 4096, 4096)
        parkSlice[0] = 0x77
        sq[int(sqT) & lexring.SQ_RING_MASK] = lexring.SqEntry{
            opcode: lexring.LXL_OP_PIPE_WRITE,
            handleIdx: packedPipe0,
            arenaOffset: 20 * 4096,
            byteLen: 4096,
            sectorOrArg: 0,
            coroPtr: 0xbeef_0010,
            enclave: wlm.EnclaveTag.defaultInteractive(),
            flags: 0,
            pad: [0; 24]
        }
        sqT = sqT +% 1
        arch.storeReleaseU32(mut &ctrl[0].sqTail, sqT)
        let _w4 = lexring.drainNativeSq(mut &core1.nativeRing, mut &core1.blkQueue, r10, pm, wlm.EnclaveTag.defaultInteractive(), mut &core1.net, &noSockMap)

        let wm17 = match r10.tryPop() { Some(m) { m } None { return 627 } }
        var wb17: u32 = 0
        let _wake17 = core0.pipes[0].onRemoteWrite(pm, r01, wm17.senderCore, wm17.decodePipeWrite(), mut &wb17)
        match r01.tryPop() {
            Some(_) { return 628 }
            None    {}
        }

        // Core 0 reads 4096 -> frees space -> drainParkedWriters finishes 17th write & sends ack!
        match core0.pipes[0].posixRead(pm, r01, 2, POSIX_READER_PHYS, 4096) {
            pipe.PipeReadResult.ImmediateBytes(g) { if g != 4096 || dstBuf[0] != 1 { return 629 } }
            pipe.PipeReadResult.ParkCaller        { return 630 }
        }
        let ak17 = match r01.tryPop() { Some(m) { m } None { return 631 } }
        if ring.getU64LE(&ak17.payload, 0) != 0xbeef_0010 { return 632 }
        if ring.getI32LE(&ak17.payload, 8) != 4096 { return 633 }

        // Drain remaining 16 * 4096 bytes from pipe
        for k in 1..17 {
            match core0.pipes[0].posixRead(pm, r01, 2, POSIX_READER_PHYS, 4096) {
                pipe.PipeReadResult.ImmediateBytes(g) {
                    if g != 4096 { return 634 }
                    let expectedByte: byte = if k == 16 { 0x77 } else { byte(k + 1) }
                    if dstBuf[0] != expectedByte { return 635 }
                }
                pipe.PipeReadResult.ParkCaller { return 636 }
            }
        }
        if core0.pipes[0].bufferedBytes() != 0 { return 637 }

        // 6d. Invalid generation -> negative -32 (-EPIPE) round-trip through putI32LE/getI32LE
        let badHandle: u32 = (u32(99) << 16) | 0
        sq[int(sqT) & lexring.SQ_RING_MASK] = lexring.SqEntry{
            opcode: lexring.LXL_OP_PIPE_WRITE,
            handleIdx: badHandle,
            arenaOffset: 8192,
            byteLen: 64,
            sectorOrArg: 0,
            coroPtr: 0xbad_0001,
            enclave: wlm.EnclaveTag.defaultInteractive(),
            flags: 0,
            pad: [0; 24]
        }
        sqT = sqT +% 1
        arch.storeReleaseU32(mut &ctrl[0].sqTail, sqT)
        let _w5 = lexring.drainNativeSq(mut &core1.nativeRing, mut &core1.blkQueue, r10, pm, wlm.EnclaveTag.defaultInteractive(), mut &core1.net, &noSockMap)

        let badMsg = match r10.tryPop() { Some(m) { m } None { return 638 } }
        var wbBad: u32 = 0
        let _wakeBad = core0.pipes[0].onRemoteWrite(pm, r01, badMsg.senderCore, badMsg.decodePipeWrite(), mut &wbBad)
        let badAck = match r01.tryPop() { Some(m) { m } None { return 639 } }
        if badAck.opcode != ring.OP_PIPE_ACK { return 640 }
        let badRes = ring.getI32LE(&badAck.payload, 8)
        if badRes != -32 { return 641 }

        let _cqBad = lexring.postNativeCq(&core1.nativeRing, pm, ring.getU64LE(&badAck.payload, 0), badRes)
        let badCqIdx = int(ctrl[0].cqTail -% 1) & lexring.CQ_RING_MASK
        if cq[badCqIdx].coroPtr != 0xbad_0001 || cq[badCqIdx].result != -32 { return 642 }

        // 6e. EOF via LXL_OP_PIPE_CLOSE -> OP_PIPE_EOF -> onRemoteCloseWrite wakes parked reader
        match core0.pipes[0].posixRead(pm, r01, 4, POSIX_READER_PHYS, 4096) {
            pipe.PipeReadResult.ParkCaller {}
            pipe.PipeReadResult.ImmediateBytes(_) { return 643 }
        }
        sq[int(sqT) & lexring.SQ_RING_MASK] = lexring.SqEntry{
            opcode: lexring.LXL_OP_PIPE_CLOSE,
            handleIdx: packedPipe0,
            arenaOffset: 0,
            byteLen: 0,
            sectorOrArg: 0,
            coroPtr: 0xfeed_0099,
            enclave: wlm.EnclaveTag.defaultInteractive(),
            flags: 0,
            pad: [0; 24]
        }
        sqT = sqT +% 1
        arch.storeReleaseU32(mut &ctrl[0].sqTail, sqT)
        let _w6 = lexring.drainNativeSq(mut &core1.nativeRing, mut &core1.blkQueue, r10, pm, wlm.EnclaveTag.defaultInteractive(), mut &core1.net, &noSockMap)

        let eofMsg = match r10.tryPop() { Some(m) { m } None { return 644 } }
        if eofMsg.opcode != ring.OP_PIPE_EOF { return 645 }
        match core0.pipes[0].onRemoteCloseWrite() {
            Some(tid) { if tid != 4 { return 646 } }
            None      { return 647 }
        }
        match core0.pipes[0].posixRead(pm, r01, 4, POSIX_READER_PHYS, 4096) {
            pipe.PipeReadResult.ImmediateBytes(g) { if g != 0 { return 648 } }
            pipe.PipeReadResult.ParkCaller        { return 649 }
        }

        rep[REPORT_STAGE_DONE] = 6
        return 0
    }

    if step == 7 {
        // Trigger a checked bounds trap to verify rt_kernel_panic fires cleanly
        var tiny: [4]byte = [0; 4]
        return i32(tiny[99])
    }

    if step == 8 {
        // Phase 7A: verify unmapUserPage + freeUserAddressSpace returns pool.livePages() to exact baseline
        let baseline = core0.pool.livePages()
        let uCr3 = match vm.newUserPml4(mut &core0.pool, pm, KERNEL_CR3_PHYS) {
            Ok(c)  { c }
            Err(_) { return 801 }
        }
        let fA = match core0.pool.allocZeroed(pm) { Some(f) { f } None { return 802 } }
        let fB = match core0.pool.allocZeroed(pm) { Some(f) { f } None { return 803 } }
        let fC = match core0.pool.allocZeroed(pm) { Some(f) { f } None { return 804 } }
        let fD = match core0.pool.allocZeroed(pm) { Some(f) { f } None { return 805 } }

        let _mA = match vm.mapUserPage(mut &core0.pool, pm, uCr3, 0x0000_2000_0000_0000, fA, vm.PTE_WRITABLE | vm.PTE_NX) { Ok(_) { true } Err(_) { return 806 } }
        let _mB = match vm.mapUserPage(mut &core0.pool, pm, uCr3, 0x0000_2000_0000_1000, fB, vm.PTE_WRITABLE | vm.PTE_NX) { Ok(_) { true } Err(_) { return 807 } }
        let _mC = match vm.mapUserPage(mut &core0.pool, pm, uCr3, 0x0000_2000_0020_0000, fC, vm.PTE_WRITABLE | vm.PTE_NX) { Ok(_) { true } Err(_) { return 808 } }
        let _mD = match vm.mapUserPage(mut &core0.pool, pm, uCr3, 0x0000_0080_0000_0000, fD, vm.PTE_WRITABLE | vm.PTE_NX) { Ok(_) { true } Err(_) { return 809 } }

        // Also attach a native ring + 512-page contiguous DMA arena into uCr3
        let _nr = match lexring.setupRingsForTask(mut &core0.pool, pm, uCr3, 5, 0) {
            Ok(a)  { a }
            Err(_) { return 810 }
        }

        if core0.pool.livePages() <= baseline { return 811 }

        // unmapUserPage safety & exact accounting checks
        if vm.unmapUserPage(mut &core0.pool, pm, uCr3, 0xffff_8000_0000_0000) { return 812 }
        if vm.unmapUserPage(mut &core0.pool, pm, uCr3, 0x0000_2000_0000_9000) { return 813 }

        let beforeUnmap = core0.pool.livePages()
        if !vm.unmapUserPage(mut &core0.pool, pm, uCr3, 0x0000_2000_0000_1000) { return 814 }
        if core0.pool.livePages() != (beforeUnmap - 1) { return 815 }
        match vm.lookupUserPage(pm, uCr3, 0x0000_2000_0000_1000) {
            Some(_) { return 816 }
            None    {}
        }
        if vm.unmapUserPage(mut &core0.pool, pm, uCr3, 0x0000_2000_0000_1000) { return 817 }

        // Full address space teardown must return livePages() to exact baseline
        let freed = vm.freeUserAddressSpace(mut &core0.pool, pm, uCr3)
        if freed == 0 { return 818 }
        if core0.pool.livePages() != baseline { return 819 }

        // Higher-half kernel PML4 entries must remain intact
        let kPml4 = pm.sliceMut[u64](KERNEL_CR3_PHYS, 512)
        for i in 256..512 {
            if kPml4[i] != (0x0000_cafe_0000_0003 + u64(i) * pmm.PAGE_SIZE) { return 820 }
        }

        // Phase 7B: cloneUserAddressSpace deep copy + isolation + zero-leak cleanup
        let srcCr3 = match vm.newUserPml4(mut &core0.pool, pm, KERNEL_CR3_PHYS) {
            Ok(c)  { c }
            Err(_) { return 821 }
        }
        let srcPage = match core0.pool.allocZeroed(pm) { Some(f) { f } None { return 822 } }
        let srcW = pm.sliceMut[u64](srcPage, 512)
        srcW[0]   = 0xdead_beef_cafe_babe
        srcW[511] = 0x1234_5678_9abc_def0
        let _ms = match vm.mapUserPage(mut &core0.pool, pm, srcCr3, 0x0000_0000_0040_0000, srcPage, vm.PTE_WRITABLE | vm.PTE_NX) {
            Ok(_)  { true }
            Err(_) { return 823 }
        }
        let dstCr3 = match vm.cloneUserAddressSpace(mut &core0.pool, pm, KERNEL_CR3_PHYS, srcCr3) {
            Ok(c)  { c }
            Err(_) { return 824 }
        }
        let dstPage = match vm.lookupUserPage(pm, dstCr3, 0x0000_0000_0040_0000) {
            Some(p) { p }
            None    { return 825 }
        }
        if dstPage == srcPage { return 826 }
        let dstW = pm.sliceMut[u64](dstPage, 512)
        if dstW[0] != 0xdead_beef_cafe_babe || dstW[511] != 0x1234_5678_9abc_def0 { return 827 }
        dstW[0] = 0xaaaa_bbbb_cccc_dddd
        if srcW[0] != 0xdead_beef_cafe_babe { return 828 }
        let _f1 = vm.freeUserAddressSpace(mut &core0.pool, pm, dstCr3)
        let _f2 = vm.freeUserAddressSpace(mut &core0.pool, pm, srcCr3)
        if core0.pool.livePages() != baseline { return 829 }

        return 0
    }

    if step == 9 {
        // Phase 8A: CoreVfs init + normalizePath + loadTarArchive + tmpfs create/write/grow/read/unlink zero-leak
        let baseline = core0.pool.livePages()
        core0.vfs.init()
        if core0.vfs.find("/".bytes()) < 0 { return 901 }
        if core0.vfs.find("/bin".bytes()) < 0 { return 902 }
        if core0.vfs.find("/dev".bytes()) < 0 { return 903 }
        if core0.vfs.find("/etc".bytes()) < 0 { return 904 }
        if core0.vfs.find("/tmp".bytes()) < 0 { return 905 }

        var norm: [64]byte = [0; 64]
        let n1 = vfs.CoreVfs.normalizePath("/tmp".bytes(), "../etc//./motd/".bytes(), mut &norm)
        if n1 != 9 { return 906 }
        if norm[0] != byte('/') || norm[1] != byte('e') || norm[8] != byte('d') { return 907 }

        // Build a valid 3-block (1536-byte) ustar archive in low RAM at phys 0x5000
        let tarPhys: u64 = 0x5000
        let tarVaddr = hhdmBase + tarPhys
        let tar = pm.sliceMut[byte](tarPhys, 2048)
        for z in 0..2048 { tar[z] = 0 }
        // Entry 0: "./etc/motd", mode="0000644\0", size="00000000014\0" (12 bytes), typeflag='0'
        copyLit(mut &tar, 0, "./etc/motd")
        copyLit(mut &tar, 100, "0000644")
        copyLit(mut &tar, 124, "00000000014")
        tar[156] = byte('0')
        copyLit(mut &tar, 257, "ustar")
        copyLit(mut &tar, 512, "hello_lexell")

        core0.vfs.loadTarArchive(tar, tarVaddr)
        let motdIdx = core0.vfs.find("/etc/motd".bytes())
        if motdIdx < 0 { return 908 }
        if !core0.vfs.nodes[motdIdx].isInitrd { return 909 }
        if core0.vfs.nodes[motdIdx].dataAddr != tarVaddr + 512 { return 910 }
        if core0.vfs.nodes[motdIdx].size != 12 { return 911 }

        var rbuf: [32]byte = [0; 32]
        let gotMotd = core0.vfs.readFile(pm, motdIdx, 0, mut &rbuf)
        if gotMotd != 12 { return 912 }
        let msgLit: &str = "hello_lexell"
        let msg = msgLit.bytes()
        for i in 0..12 {
            if rbuf[i] != msg[i] { return 913 }
        }

        // Tmpfs mkdir + createFile + writeFile (1 page -> grow to 2 pages) + readFile + unlink zero-leak
        if core0.vfs.createDir("/tmp/sub".bytes(), 0x41ed) < 0 { return 914 }
        let fIdx = core0.vfs.createFile("/tmp/sub/data.bin".bytes(), 0x81a4)
        if fIdx < 0 { return 915 }

        var w1: [256]byte = [0; 256]
        for i in 0..256 { w1[i] = byte(i ^ 0x55) }
        if core0.vfs.writeFile(mut &core0.pool, pm, fIdx, 0, &w1) != 256 { return 916 }
        if core0.pool.livePages() != baseline + 1 { return 917 }

        // Grow past 4 KiB (offset 5000 -> 2 pages = 8192 capBytes, freeing old 1 page!)
        var w2: [128]byte = [0; 128]
        for i in 0..128 { w2[i] = byte(i + 0x11) }
        if core0.vfs.writeFile(mut &core0.pool, pm, fIdx, 5000, &w2) != 128 { return 918 }
        if core0.pool.livePages() != baseline + 2 { return 919 }
        if core0.vfs.nodes[fIdx].size != 5128 { return 920 }

        var rcheck: [256]byte = [0; 256]
        if core0.vfs.readFile(pm, fIdx, 0, mut &rcheck) != 256 { return 921 }
        for i in 0..256 {
            if rcheck[i] != byte(i ^ 0x55) { return 922 }
        }
        if core0.vfs.readFile(pm, fIdx, 5000, mut &rcheck[0..128]) != 128 { return 923 }
        for i in 0..128 {
            if rcheck[i] != byte(i + 0x11) { return 924 }
        }

        // Non-empty dir unlink must return -ENOTEMPTY (-39)
        if core0.vfs.unlink(mut &core0.pool, pm, "/tmp/sub".bytes(), true) != -39 { return 925 }
        // File unlink with expectDir=true must return -ENOTDIR (-20)
        if core0.vfs.unlink(mut &core0.pool, pm, "/tmp/sub/data.bin".bytes(), true) != -20 { return 926 }
        // Dir unlink with expectDir=false must return -EISDIR (-21)
        if core0.vfs.unlink(mut &core0.pool, pm, "/tmp/sub".bytes(), false) != -21 { return 927 }

        if core0.vfs.unlink(mut &core0.pool, pm, "/tmp/sub/data.bin".bytes(), false) != 0 { return 928 }
        if core0.vfs.unlink(mut &core0.pool, pm, "/tmp/sub".bytes(), true) != 0 { return 929 }
        if core0.pool.livePages() != baseline { return 930 }

        // Multi-arg ELF loader + freeUserAddressSpace zero-leak check
        var aBuf: [512]byte = [0; 512]
        var aLens: [8]u16 = [0; 8]
        copyLit(mut &aBuf, 0, "/bin/w")
        aLens[0] = 6
        copyLit(mut &aBuf, 6, "-l")
        aLens[1] = 2
        copyLit(mut &aBuf, 8, "/etc/motd")
        aLens[2] = 9

        let modBytes = arch.bootModuleSlice(elfVaddr, elfSize)
        let loaded3 = match elf.loadStaticElfArgv(mut &core0.pool, pm, KERNEL_CR3_PHYS, modBytes, &aBuf, &aLens, 3) {
            Ok(l)  { l }
            Err(_) { return 931 }
        }
        if (loaded3.initialRsp & 0xf) != 0 { return 932 }
        let spPhys = match vm.lookupUserPage(pm, loaded3.cr3, loaded3.initialRsp & pmm.PAGE_MASK) {
            Some(p) { p }
            None    { return 933 }
        }
        let spWords = pm.sliceMut[u64](spPhys + (loaded3.initialRsp & 0xfff), 8)
        if spWords[0] != 3 || spWords[4] != 0 || spWords[5] != 0 { return 934 }
        let _f3 = vm.freeUserAddressSpace(mut &core0.pool, pm, loaded3.cr3)
        if core0.pool.livePages() != baseline { return 935 }

        // Local pipe create + localWrite + destroy zero-leak check
        match pipe.CorePipe.initInPlace(mut &core0.pipes[2], mut &core0.pool, pm, 1) {
            Ok(_)  {}
            Err(_) { return 936 }
        }
        core0.pipes[2].isLocal = true
        core0.pipes[2].readers = 1
        core0.pipes[2].writers = 1
        let srcPhys: u64 = 0x6000
        let srcBytes = pm.sliceMut[byte](srcPhys, 16)
        for i in 0..16 { srcBytes[i] = byte(0x41 + i) }
        var wb: u32 = 0
        let _w = core0.pipes[2].localWrite(pm, srcPhys, 16, mut &wb)
        if core0.pipes[2].bufferedBytes() != 16 { return 937 }
        core0.pipes[2].destroy(mut &core0.pool, pm)
        if core0.pipes[2].allocated || core0.pool.livePages() != baseline { return 938 }

        return 0
    }

    if step == 10 {
        let rc10 = runStep10Vfs(core0, pm)
        if rc10 != 0 { return rc10 }
        return runStep10(core0, pm, elfVaddr, elfSize)
    }

    if step == 11 {
        // Phase B (B1 + B2): CRC32C test vector, VirtIO 8-slot headroom, Tiered WLM rings + 32ms floor, and SQE_F_IO_LINK chain
        // 1. Castagnoli CRC32C test vector: "123456789" -> 0xe3069283
        let tv: &str = "123456789"
        if lexring.crc32cBytes(tv.bytes()) != 0xe306_9283 {
            return 1101
        }

        // 2. VirtIO-Blk 8-slot DMA headroom reservation
        let hqP0 = match core1.pool.allocZeroed(pm) { Some(p) { p } None { return 1102 } }
        let hqP1 = match core1.pool.allocZeroed(pm) { Some(p) { p } None { return 1103 } }
        initQueueDescriptors(pm, hqP0)
        core1.blkQueue.initFromHandoff(hqP0, hqP1, db1Va, 1)
        let batchEnc = wlm.EnclaveTag{qosClass: wlm.QOS_BATCH_BG, flags: 0, deadlineTicks: 0}
        let slaEnc   = wlm.EnclaveTag{qosClass: wlm.QOS_LATENCY_SLA, flags: 0, deadlineTicks: 5}

        for k in 0..24 {
            let w = virtio_blk.IoWaiter.PosixTcb{tcbIdx: byte(k), byteLen: 4096, enclave: batchEnc}
            if !core1.blkQueue.trySubmit4k(pm, true, u64(k * 8), STAGE4_DATA_PHYS, w, batchEnc) {
                return 1104
            }
        }
        if core1.blkQueue.batchDeferredCount != 0 { return 1105 }
        // 25th QOS_BATCH_BG request must be deferred to preserve 8 headroom slots
        let w25 = virtio_blk.IoWaiter.PosixTcb{tcbIdx: 24, byteLen: 4096, enclave: batchEnc}
        if core1.blkQueue.trySubmit4k(pm, true, 192, STAGE4_DATA_PHYS, w25, batchEnc) {
            return 1106
        }
        if core1.blkQueue.batchDeferredCount != 1 { return 1107 }

        // 8 QOS_LATENCY_SLA requests must succeed into the 8 reserved slots (24..31)
        for k in 0..8 {
            let ws = virtio_blk.IoWaiter.PosixTcb{tcbIdx: byte(24 + k), byteLen: 4096, enclave: slaEnc}
            if !core1.blkQueue.trySubmit4k(pm, false, u64((24 + k) * 8), STAGE4_DATA_PHYS, ws, slaEnc) {
                return 1108
            }
        }
        if core1.blkQueue.freeSlotMask != 0 { return 1109 }
        // 9th QOS_LATENCY_SLA fails because all 32 slots are genuinely full
        let ws9 = virtio_blk.IoWaiter.PosixTcb{tcbIdx: 32, byteLen: 4096, enclave: slaEnc}
        if core1.blkQueue.trySubmit4k(pm, false, 256, STAGE4_DATA_PHYS, ws9, slaEnc) {
            return 1110
        }

        // 3. Tiered CoreLocal run rings + 32 ms starvation floor
        while true {
            match core0.popReady() { Some(_) {} None { break } }
        }
        core0.ticks = 10
        core0.lastBatchRunTick = 10
        core0.tcbs[10].enclave = batchEnc
        core0.tcbs[11].enclave = wlm.EnclaveTag.defaultInteractive()
        core0.tcbs[12].enclave = slaEnc
        core0.tcbs[13].enclave = wlm.EnclaveTag.criticalSys()

        core0.enqueueReady(10)
        core0.enqueueReady(11)
        core0.enqueueReady(12)
        core0.enqueueReady(13)

        match core0.popReady() { Some(s) { if s != 12 { return 1111 } } None { return 1112 } }
        match core0.popReady() { Some(s) { if s != 13 { return 1113 } } None { return 1114 } }
        match core0.popReady() { Some(s) { if s != 11 { return 1115 } } None { return 1116 } }
        match core0.popReady() { Some(s) { if s != 10 { return 1117 } } None { return 1118 } }
        match core0.popReady() { Some(_) { return 1119 } None {} }

        // Starvation floor check: < 32 ms favors interRing; >= 32 ms promotes batchRing (unless critRing non-empty)
        core0.enqueueReady(10)
        core0.enqueueReady(11)
        core0.ticks = 41
        match core0.popReady() { Some(s) { if s != 11 { return 1120 } } None { return 1121 } }
        core0.enqueueReady(11)
        core0.ticks = 42
        match core0.popReady() { Some(s) { if s != 10 { return 1122 } } None { return 1123 } }
        if core0.lastBatchRunTick != 42 { return 1124 }
        match core0.popReady() { Some(s) { if s != 11 { return 1125 } } None { return 1126 } }

        // Even after >= 32 ms, critRing always beats batchRing!
        core0.enqueueReady(10)
        core0.enqueueReady(12)
        core0.ticks = 100
        match core0.popReady() { Some(s) { if s != 12 { return 1127 } } None { return 1128 } }
        match core0.popReady() { Some(s) { if s != 10 { return 1129 } } None { return 1130 } }

        // 4. Chained SQ channel program: BLK_READ_4K -> VERIFY_CRC32C -> PIPE_WRITE & -EBADMSG abort
        match pipe.CorePipe.initInPlace(mut &core0.pipes[1], mut &core0.pool, pm, 2) {
            Ok(_)  {}
            Err(_) { return 1131 }
        }
        let chainPipeHandle: u32 = (u32(2) << 16) | 1

        // Reset core1.blkQueue to clean queue for chain test
        let cqP0 = match core1.pool.allocZeroed(pm) { Some(p) { p } None { return 1132 } }
        let cqP1 = match core1.pool.allocZeroed(pm) { Some(p) { p } None { return 1133 } }
        initQueueDescriptors(pm, cqP0)
        core1.blkQueue.initFromHandoff(cqP0, cqP1, db1Va, 1)

        // Drain any leftover messages on r10/r01
        while true { match r10.tryPop() { Some(_) {} None { break } } }
        while true { match r01.tryPop() { Some(_) {} None { break } } }

        let ctrl = pm.sliceMut[lexring.RingCtrlPage](core1.nativeRing.ctrlPhys, 1)
        let sq   = pm.sliceMut[lexring.SqEntry](core1.nativeRing.sqPhys, lexring.SQ_RING_SIZE)
        let cq   = pm.sliceMut[lexring.CqEntry](core1.nativeRing.cqPhys, lexring.CQ_RING_SIZE)

        let arenaOff: u32 = 30 * 4096
        let blkData = pm.sliceMut[byte](core1.nativeRing.arenaPhysBase + u64(arenaOff), 4096)
        for i in 0..4096 { blkData[i] = byte((i * 17 + 5) & 0xff) }
        let goodCrc = lexring.crc32cBytes(blkData)

        var sqT = ctrl[0].sqTail
        let cqBefore = ctrl[0].cqTail
        // Chain 1: valid 3-SQE chain
        sq[int(sqT) & lexring.SQ_RING_MASK] = lexring.SqEntry{
            opcode: lexring.LXL_OP_BLK_READ_4K,
            handleIdx: 0,
            arenaOffset: arenaOff,
            byteLen: 4096,
            sectorOrArg: 8,
            coroPtr: 0xc001_0001,
            enclave: slaEnc,
            flags: lexring.SQE_F_IO_LINK,
            pad: [0; 24]
        }
        sqT = sqT +% 1
        sq[int(sqT) & lexring.SQ_RING_MASK] = lexring.SqEntry{
            opcode: lexring.LXL_OP_VERIFY_CRC32C,
            handleIdx: 0,
            arenaOffset: arenaOff,
            byteLen: 4096,
            sectorOrArg: u64(goodCrc),
            coroPtr: 0xc001_0001,
            enclave: slaEnc,
            flags: lexring.SQE_F_IO_LINK,
            pad: [0; 24]
        }
        sqT = sqT +% 1
        sq[int(sqT) & lexring.SQ_RING_MASK] = lexring.SqEntry{
            opcode: lexring.LXL_OP_PIPE_WRITE,
            handleIdx: chainPipeHandle,
            arenaOffset: arenaOff,
            byteLen: 4096,
            sectorOrArg: 0,
            coroPtr: 0xc001_0001,
            enclave: slaEnc,
            flags: 0,
            pad: [0; 24]
        }
        sqT = sqT +% 1
        arch.storeReleaseU32(mut &ctrl[0].sqTail, sqT)

        // Drain submits SQE[0] only and stalls chain until VirtIO IRQ completes
        var noSockMap: [32]byte = [0xff; 32]
        let _wc0 = lexring.drainNativeSq(mut &core1.nativeRing, mut &core1.blkQueue, r10, pm, slaEnc, mut &core1.net, &noSockMap)
        if !core1.nativeRing.chainStalled { return 1134 }
        if ctrl[0].sqHead != (sqT -% 2) { return 1135 }

        // Simulate VirtIO completion of slot 0
        let statusArr = pm.sliceMut[byte](cqP0 + virtio_blk.OFF_STATUS, virtio_blk.MAX_SLOTS)
        let usedHdr   = pm.sliceMut[u16](cqP1, 2)
        let usedRing  = pm.sliceMut[virtio_blk.VirtqUsedElem](cqP1 + 4, virtio_blk.QUEUE_SIZE)
        statusArr[0] = 0
        usedRing[0] = virtio_blk.VirtqUsedElem{id: 0, len: 4096}
        usedHdr[1] = 1

        sched.completeVirtioUsedRing(core1, r10, pm)
        if core1.nativeRing.chainStalled { return 1136 }
        if ctrl[0].sqHead != sqT { return 1137 }
        if ctrl[0].cqTail != cqBefore { return 1138 } // No intermediate CQE emitted!

        // Core 0 must have received OP_PIPE_WRITE
        let pipeMsg = match r10.tryPop() { Some(m) { m } None { return 1139 } }
        if pipeMsg.opcode != ring.OP_PIPE_WRITE { return 1140 }
        var wbChain: u32 = 0
        let _wk = core0.pipes[1].onRemoteWrite(pm, r01, pipeMsg.senderCore, pipeMsg.decodePipeWrite(), mut &wbChain)
        if core0.pipes[1].bufferedBytes() != 4096 { return 1141 }
        let ackChain = match r01.tryPop() { Some(m) { m } None { return 1142 } }
        if ackChain.opcode != ring.OP_PIPE_ACK { return 1143 }
        let _pcq = lexring.postNativeCq(&core1.nativeRing, pm, ring.getU64LE(&ackChain.payload, 0), ring.getI32LE(&ackChain.payload, 8))
        if ctrl[0].cqTail != (cqBefore +% 1) { return 1144 }
        if cq[int(cqBefore) & lexring.CQ_RING_MASK].result != 4096 { return 1145 }

        // Chain 2: corrupt CRC32C -> aborts at SQE[1] with -74 (-EBADMSG) and skips SQE[2] PIPE_WRITE!
        let cqBeforeBad = ctrl[0].cqTail
        sq[int(sqT) & lexring.SQ_RING_MASK] = lexring.SqEntry{
            opcode: lexring.LXL_OP_BLK_READ_4K,
            handleIdx: 0,
            arenaOffset: arenaOff,
            byteLen: 4096,
            sectorOrArg: 8,
            coroPtr: 0xc001_bad1,
            enclave: slaEnc,
            flags: lexring.SQE_F_IO_LINK,
            pad: [0; 24]
        }
        sqT = sqT +% 1
        sq[int(sqT) & lexring.SQ_RING_MASK] = lexring.SqEntry{
            opcode: lexring.LXL_OP_VERIFY_CRC32C,
            handleIdx: 0,
            arenaOffset: arenaOff,
            byteLen: 4096,
            sectorOrArg: u64(goodCrc ^ 0xffff_ffff),
            coroPtr: 0xc001_bad1,
            enclave: slaEnc,
            flags: lexring.SQE_F_IO_LINK,
            pad: [0; 24]
        }
        sqT = sqT +% 1
        sq[int(sqT) & lexring.SQ_RING_MASK] = lexring.SqEntry{
            opcode: lexring.LXL_OP_PIPE_WRITE,
            handleIdx: chainPipeHandle,
            arenaOffset: arenaOff,
            byteLen: 4096,
            sectorOrArg: 0,
            coroPtr: 0xc001_bad1,
            enclave: slaEnc,
            flags: 0,
            pad: [0; 24]
        }
        sqT = sqT +% 1
        arch.storeReleaseU32(mut &ctrl[0].sqTail, sqT)

        let _wc1 = lexring.drainNativeSq(mut &core1.nativeRing, mut &core1.blkQueue, r10, pm, slaEnc, mut &core1.net, &noSockMap)
        statusArr[0] = 0
        usedRing[1] = virtio_blk.VirtqUsedElem{id: 0, len: 4096}
        usedHdr[1] = 2

        sched.completeVirtioUsedRing(core1, r10, pm)
        if ctrl[0].sqHead != sqT { return 1146 }
        if core1.nativeRing.abortChain { return 1147 }
        if ctrl[0].cqTail != (cqBeforeBad +% 1) { return 1148 }
        let badCqe = cq[int(cqBeforeBad) & lexring.CQ_RING_MASK]
        if badCqe.coroPtr != 0xc001_bad1 || badCqe.result != -74 { return 1149 }
        match r10.tryPop() {
            Some(_) { return 1150 } // SQE[2] PIPE_WRITE must NOT have executed!
            None    {}
        }

        return 0
    }

    if step == 12 {
        // Phase 17: COW cloneUserAddressSpace + resolveCowPage + refcount zero-leak
        var cowPool = pmm.FramePool.init(core0.pool.bumpNext, core0.pool.bumpEnd)
        cowPool.enableCow(pm)
        if cowPool.refBase == 0 { return 1201 }
        let baseline = cowPool.livePages()
        if baseline != 0 { return 1231 }

        let srcCr3 = match vm.newUserPml4(mut &cowPool, pm, KERNEL_CR3_PHYS) {
            Ok(c)  { c }
            Err(_) { return 1202 }
        }
        let rwPage = match cowPool.allocZeroed(pm) { Some(f) { f } None { return 1203 } }
        let roPage = match cowPool.allocZeroed(pm) { Some(f) { f } None { return 1204 } }
        let rwWords = pm.sliceMut[u64](rwPage, 512)
        rwWords[0]   = 0xdead_beef_cafe_babe
        rwWords[511] = 0x1234_5678_9abc_def0
        let roWords = pm.sliceMut[u64](roPage, 512)
        roWords[0]   = 0xface_b00c_dead_c0de

        let _m1 = match vm.mapUserPage(mut &cowPool, pm, srcCr3, 0x0000_0000_0040_0000, rwPage, vm.PTE_WRITABLE | vm.PTE_NX) {
            Ok(_)  { true }
            Err(_) { return 1205 }
        }
        let _m2 = match vm.mapUserPage(mut &cowPool, pm, srcCr3, 0x0000_0000_0040_1000, roPage, vm.PTE_NX) {
            Ok(_)  { true }
            Err(_) { return 1206 }
        }
        if cowPool.getRef(pm, rwPage) != 1 || cowPool.getRef(pm, roPage) != 1 { return 1207 }

        let dstCr3 = match vm.cloneUserAddressSpace(mut &cowPool, pm, KERNEL_CR3_PHYS, srcCr3) {
            Ok(c)  { c }
            Err(_) { return 1208 }
        }
        let dstRwPage = match vm.lookupUserPage(pm, dstCr3, 0x0000_0000_0040_0000) {
            Some(p) { p }
            None    { return 1209 }
        }
        if dstRwPage != rwPage { return 1210 }
        if cowPool.getRef(pm, rwPage) != 2 || cowPool.getRef(pm, roPage) != 2 { return 1211 }

        let sRwPte = match vm.lookupUserPte(pm, srcCr3, 0x0000_0000_0040_0000) { Some(v) { v } None { return 1212 } }
        let dRwPte = match vm.lookupUserPte(pm, dstCr3, 0x0000_0000_0040_0000) { Some(v) { v } None { return 1213 } }
        if (sRwPte & vm.PTE_COW) == 0 || (sRwPte & vm.PTE_WRITABLE) != 0 { return 1214 }
        if (dRwPte & vm.PTE_COW) == 0 || (dRwPte & vm.PTE_WRITABLE) != 0 { return 1215 }

        let dRoPte = match vm.lookupUserPte(pm, dstCr3, 0x0000_0000_0040_1000) { Some(v) { v } None { return 1216 } }
        if (dRoPte & vm.PTE_COW) != 0 || (dRoPte & vm.PTE_WRITABLE) != 0 { return 1217 }
        if vm.resolveCowPage(mut &cowPool, pm, dstCr3, 0x0000_0000_0040_1000) { return 1218 }

        // Resolve COW write fault in dstCr3 -> allocates new private frame and decrements rwPage refcount to 1
        if !vm.resolveCowPage(mut &cowPool, pm, dstCr3, 0x0000_0000_0040_0100) { return 1219 }
        let newDstRwPage = match vm.lookupUserPage(pm, dstCr3, 0x0000_0000_0040_0000) {
            Some(p) { p }
            None    { return 1220 }
        }
        if newDstRwPage == rwPage { return 1221 }
        if cowPool.getRef(pm, rwPage) != 1 || cowPool.getRef(pm, newDstRwPage) != 1 { return 1222 }
        let newDstW = pm.sliceMut[u64](newDstRwPage, 512)
        if newDstW[0] != 0xdead_beef_cafe_babe || newDstW[511] != 0x1234_5678_9abc_def0 { return 1223 }
        newDstW[0] = 0xaaaa_bbbb_cccc_dddd
        if rwWords[0] != 0xdead_beef_cafe_babe { return 1224 }

        // Resolve COW write fault in srcCr3 (sole owner, ref==1) -> in-place upgrade without new frame
        if !vm.resolveCowPage(mut &cowPool, pm, srcCr3, 0x0000_0000_0040_0000) { return 1225 }
        let srcRwAfter = match vm.lookupUserPage(pm, srcCr3, 0x0000_0000_0040_0000) { Some(p) { p } None { return 1226 } }
        if srcRwAfter != rwPage { return 1227 }
        let sRwPteAfter = match vm.lookupUserPte(pm, srcCr3, 0x0000_0000_0040_0000) { Some(v) { v } None { return 1228 } }
        if (sRwPteAfter & vm.PTE_COW) != 0 || (sRwPteAfter & vm.PTE_WRITABLE) == 0 { return 1229 }

        let _f1 = vm.freeUserAddressSpace(mut &cowPool, pm, dstCr3)
        let _f2 = vm.freeUserAddressSpace(mut &cowPool, pm, srcCr3)
        if cowPool.livePages() != baseline { return 1230 }

        return 0
    }

    if step == 13 {
        // Phase 19: LXL_OP_NET_RECV + LXL_OP_NET_SEND + pollPendingNetRecv over socket pair
        var s0: int = -1
        var s1: int = -1
        if !core0.net.createUnixPair(mut &core0.pool, pm, mut &s0, mut &s1) { return 1301 }
        var sockMap: [32]byte = [0xff; 32]
        sockMap[4] = byte(s0)
        sockMap[5] = byte(s1)

        let nrCr3 = match vm.newUserPml4(mut &core0.pool, pm, KERNEL_CR3_PHYS) {
            Ok(c)  { c }
            Err(_) { return 1302 }
        }
        var nr = match lexring.setupRingsForTask(mut &core0.pool, pm, nrCr3, 0, 0) {
            Ok(r)  { r }
            Err(_) { return 1303 }
        }
        let ctrl = pm.sliceMut[lexring.RingCtrlPage](nr.ctrlPhys, 1)
        let sq   = pm.sliceMut[lexring.SqEntry](nr.sqPhys, lexring.SQ_RING_SIZE)
        let cq   = pm.sliceMut[lexring.CqEntry](nr.cqPhys, lexring.CQ_RING_SIZE)
        let enc  = wlm.EnclaveTag.defaultInteractive()

        // 13a. Post LXL_OP_NET_RECV on fd=5 before data arrives -> parks waiter
        arch.storeReleaseU32(mut &ctrl[0].needWakeup, 1)
        sq[0] = lexring.SqEntry{
            opcode: lexring.LXL_OP_NET_RECV,
            handleIdx: 5,
            arenaOffset: 0x0000,
            byteLen: 64,
            sectorOrArg: 0,
            coroPtr: 0x1901,
            enclave: enc,
            flags: 0,
            pad: [0; 24]
        }
        arch.storeReleaseU32(mut &ctrl[0].sqTail, 1)
        if lexring.drainNativeSq(mut &nr, mut &core0.blkQueue, r01, pm, enc, mut &core0.net, &sockMap) {
            return 1304
        }
        if !nr.netRecvWaiting { return 1305 }
        if ctrl[0].cqTail != 0 { return 1306 }

        // 13b. Send 11 bytes via LXL_OP_NET_SEND on fd=4 -> pollPendingNetRecv delivers to fd=5!
        let txSlice = pm.sliceMut[byte](nr.arenaPhysBase + 0x1000, 11)
        let msgStr: &str = "GET_BLOCK_0"
        let msg = msgStr.bytes()
        for i in 0..11 {
            txSlice[i] = msg[i]
        }
        sq[1] = lexring.SqEntry{
            opcode: lexring.LXL_OP_NET_SEND,
            handleIdx: 4,
            arenaOffset: 0x1000,
            byteLen: 11,
            sectorOrArg: 0,
            coroPtr: 0x1902,
            enclave: enc,
            flags: 0,
            pad: [0; 24]
        }
        arch.storeReleaseU32(mut &ctrl[0].sqTail, 2)
        if !lexring.drainNativeSq(mut &nr, mut &core0.blkQueue, r01, pm, enc, mut &core0.net, &sockMap) {
            return 1307
        }
        if ctrl[0].cqTail != 1 { return 1308 }
        if cq[0].coroPtr != 0x1902 || cq[0].result != 11 { return 1309 }

        arch.storeReleaseU32(mut &ctrl[0].needWakeup, 1)
        if !lexring.pollPendingNetRecv(mut &nr, mut &core0.net, pm) { return 1310 }
        if nr.netRecvWaiting { return 1311 }
        if ctrl[0].cqTail != 2 { return 1312 }
        if cq[1].coroPtr != 0x1901 || cq[1].result != 11 { return 1313 }

        let rxSlice = pm.sliceMut[byte](nr.arenaPhysBase + 0x0000, 11)
        for i in 0..11 {
            if rxSlice[i] != msg[i] { return 1314 }
        }

        // 13c. Invalid FD -> -EBADF (-9)
        sq[2] = lexring.SqEntry{
            opcode: lexring.LXL_OP_NET_SEND,
            handleIdx: 7,
            arenaOffset: 0x1000,
            byteLen: 4,
            sectorOrArg: 0,
            coroPtr: 0x1903,
            enclave: enc,
            flags: 0,
            pad: [0; 24]
        }
        arch.storeReleaseU32(mut &ctrl[0].sqTail, 3)
        let _wb = lexring.drainNativeSq(mut &nr, mut &core0.blkQueue, r01, pm, enc, mut &core0.net, &sockMap)
        if ctrl[0].cqTail != 3 { return 1315 }
        if cq[2].coroPtr != 0x1903 || cq[2].result != -9 { return 1316 }

        nr.reset()
        core0.net.releaseSocket(mut &core0.pool, pm, s0)
        core0.net.releaseSocket(mut &core0.pool, pm, s1)
        let _freedNr = vm.freeUserAddressSpace(mut &core0.pool, pm, nrCr3)
        return 0
    }

    if step == 14 {
        // Phase 20: CoreKbd.translateScancode (Shift, Ctrl-C, Enter, Backspace, symbols) & CoreFb.glyphRow
        var k = kbd.CoreKbd{shiftHeld: false, ctrlHeld: false, e0Prefix: false, pad: [0; 5], keysRead: 0}
        if k.translateScancode(0x1e) != byte('a') { return 1401 }
        if k.translateScancode(0x9e) != 0 { return 1402 } // break ignored
        if k.translateScancode(0x2a) != 0 { return 1403 } // LShift make
        if k.translateScancode(0x1e) != byte('A') { return 1404 }
        if k.translateScancode(0x02) != byte('!') { return 1405 } // Shift+1
        if k.translateScancode(0x35) != byte('?') { return 1406 } // Shift+/
        if k.translateScancode(0xaa) != 0 { return 1407 } // LShift break
        if k.translateScancode(0x02) != byte('1') { return 1408 }
        if k.translateScancode(0x1d) != 0 { return 1409 } // LCtrl make
        if k.translateScancode(0x2e) != 0x03 { return 1410 } // Ctrl-C
        if k.translateScancode(0x9d) != 0 { return 1411 } // LCtrl break
        if k.translateScancode(0x1c) != byte('\\n') { return 1412 } // Enter
        if k.translateScancode(0x0e) != 0x08 { return 1413 } // Backspace
        if k.keysRead != 8 { return 1414 }

        var fbInst = core0.fb
        if fb.CoreFb.glyphRow(byte(' '), 0) != 0x00 { return 1420 }
        if fb.CoreFb.glyphRow(byte('A'), 0) != 0x18 { return 1421 }
        if fb.CoreFb.glyphRow(byte('A'), 4) != 0x7e { return 1422 }
        if fb.CoreFb.glyphRow(byte('0'), 0) != 0x3c { return 1423 }
        if fb.CoreFb.glyphRow(byte('#'), 2) != 0x7f { return 1424 }

        // Render a string into a 32x20x32 synthetic framebuffer (2560 B <= 1 page) and verify pixels + /proc/fb
        var fbPhys: u64 = 0
        match core0.pool.allocZeroed(pm) {
            Some(p) { fbPhys = p }
            None { return 1424 }
        }
        let fbVa = pm.hhdmBase + fbPhys
        fbInst.initRaw(fbVa, 32, 20, 32 * 4, 32)
        if !fbInst.ready || fbInst.cols != 4 || fbInst.rows != 2 {
            core0.pool.freeFrame(pm, fbPhys)
            return 1425
        }
        fbInst.writeStr("A\\n")
        if fbInst.charsDrawn != 1 || fbInst.curX != 0 || fbInst.curY != 1 {
            core0.pool.freeFrame(pm, fbPhys)
            return 1426
        }
        let px = pm.sliceMut[u32](fbPhys, 32 * 20)
        // Row 0 col 3,4 of 'A' (0x18 = 00011000) should be FG=0x00e6edf3, col 0 should be BG=0x000d1117
        if px[0] != 0x000d_1117 || px[3] != 0x00e6_edf3 || px[4] != 0x00e6_edf3 {
            core0.pool.freeFrame(pm, fbPhys)
            return 1427
        }
        var sbuf: [128]byte = [0; 128]
        let slen = fbInst.formatStatus(mut &sbuf)
        core0.pool.freeFrame(pm, fbPhys)
        if !uaccess.bytesEqStr(&sbuf[0..slen], "width=32 height=20 bpp=32 pitch=128 chars=1\\n") {
            return 1428
        }
        return 0
    }

    if step == 15 {
        // Test 3-level (AW=1) and 4-level (AW=2) VT-d SLPT map/unmap/free zero-leak + VFIO DMA revoke
        let baseline = core0.pool.livePages()
        var iom = iommu.CoreIommu.empty()
        for levelMode in 1..3 {
            iom.aw = byte(levelMode)
            let root = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 1501 } }
            let leaf0 = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 1502 } }
            let leaf1 = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 1503 } }
            if !iom.mapSlptPage(mut &core0.pool, pm, root, 0x1000_0000, leaf0, true) { return 1504 }
            if !iom.mapSlptPage(mut &core0.pool, pm, root, 0x1000_1000, leaf1, false) { return 1505 }
            if !iom.unmapSlptPage(pm, root, 0x1000_1000) { return 1506 }
            if iom.unmapSlptPage(pm, root, 0x1000_1000) { return 1507 }
            iom.freeSlptTables(mut &core0.pool, pm, root)
            core0.pool.freeFrame(pm, leaf0)
            core0.pool.freeFrame(pm, leaf1)
            if core0.pool.livePages() != baseline { return 1508 }
        }
        // Verify 3-level rejects IOVA >= 512 GiB while 4-level accepts it
        iom.aw = 1
        let root3 = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 1509 } }
        if iom.mapSlptPage(mut &core0.pool, pm, root3, u64(1) << 39, 0x2000, true) { return 1510 }
        iom.freeSlptTables(mut &core0.pool, pm, root3)
        if core0.pool.livePages() != baseline { return 1511 }

        // Test revokeDmaFrameIfOwned unmaps SLPT entry and clears dmaFramePhys slot
        iom.aw = 2
        core0.vfio.initEmpty()
        let vRoot = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 1512 } }
        let dFrame = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 1513 } }
        if !iom.mapSlptPage(mut &core0.pool, pm, vRoot, 0x1000_0000, dFrame, true) { return 1514 }
        core0.vfio.devs[0].inUse = true
        core0.vfio.devs[0].ownerTcbIdx = 3
        core0.vfio.devs[0].dmaIovaBase = 0x1000_0000
        core0.vfio.devs[0].dmaPages = 1
        core0.vfio.devs[0].slptRootPhys = vRoot
        core0.vfio.devs[0].dmaFramePhys[0] = dFrame
        vfio.revokeDmaFrameIfOwned(mut &core0.vfio, mut &iom, pm, 3, dFrame)
        if core0.vfio.devs[0].dmaFramePhys[0] != 0 { return 1515 }
        if iom.unmapSlptPage(pm, vRoot, 0x1000_0000) { return 1516 }
        iom.freeSlptTables(mut &core0.pool, pm, vRoot)
        core0.pool.freeFrame(pm, dFrame)
        core0.vfio.initEmpty()
        if core0.pool.livePages() != baseline { return 1517 }
        return 0
    }

    if step == 16 {
        // Gate 31 (P2): AMD-Vi IVRS discovery (parseIvrs + valid checksum + formatProcAcpi) & VFIO bindIrq affinity check
        var ivrs: [72]byte = [0; 72]
        copyLit(mut &ivrs, 0, "IVRS")
        ring.putU32LE(mut &ivrs, 4, 72)
        ivrs[8] = 2 // Revision
        // IVHD block at +48: type=0x10, flags=0, length=24, mmioBase at +8 = 0xfeb80000
        ivrs[48] = 0x10
        ring.putU16LE(mut &ivrs, 50, 24)
        ring.putU64LE(mut &ivrs, 56, 0xfeb8_0000)
        // Compute valid ACPI checksum at byte +9
        var sum: u32 = 0
        for i in 0..72 {
            sum = sum +% u32(ivrs[i])
        }
        ivrs[9] = byte((256 - (sum & 0xff)) & 0xff)
        var verSum: u32 = 0
        for i in 0..72 {
            verSum = verSum +% u32(ivrs[i])
        }
        if (verSum & 0xff) != 0 { return 1601 }

        var ac = acpi.AcpiInfo.empty()
        acpi.parseIvrs(mut &ac, &ivrs)
        if !ac.ivrsFound || ac.ivhdCount != 1 || ac.ivhdPhys[0] != 0xfeb8_0000 {
            return 1602
        }

        var procBuf: [384]byte = [0; 384]
        let plen = ac.formatProcAcpi(0, 0, 0, 0, 5, 2, 3, 0x0007_0406_0007_0406, mut &procBuf)
        if plen <= 0 { return 1603 }
        var hasIvrs = false
        var hasVfio = false
        for i in 0..(plen - 20) {
            if uaccess.bytesEqStr(&procBuf[i..(i + 21)], "ivrs=1 ivrs0=0xfeb800") {
                hasIvrs = true
            }
            if uaccess.bytesEqStr(&procBuf[i..(i + 31)], "vfio_irqs=5 vfio_c0=2 vfio_c1=3") {
                hasVfio = true
            }
        }
        if !hasIvrs || !hasVfio { return 1604 }

        // Check bindIrq rejects targetCore >= cpuCount with -EINVAL (-22)
        core0.vfio.initEmpty()
        core0.vfio.cpuCount = 2
        core0.vfio.devs[0].inUse = true
        core0.vfio.devs[0].ownerTcbIdx = 0
        core0.vfio.devs[0].generation = 1
        core0.vfio.devs[0].hasMsix = true
        core0.vfio.devs[0].msixCapOff = 0x50
        let badRes = core0.vfio.bindIrq(mut &core0.pool, pm, mut &ac, KERNEL_CR3_PHYS, pm.hhdmBase, 0, 0x0001_0000, (u64(2) << 16), 0x1234)
        core0.vfio.initEmpty()
        if badRes != -22 { return 1605 }
        return 0
    }

    if step == 17 {
        let p0 = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 1701 } }
        let p1 = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 1702 } }
        initQueueDescriptors(pm, p0)
        core0.blkQueue.initFromHandoff(p0, p1, db0Va, 0)
        rep[REPORT_VQ0_P0] = p0
        rep[REPORT_VQ0_P1] = p1
        return 0
    }

    if step == 18 {
        if !core0.ext2.tryMount(mut &core0.pool, mut &core0.blkQueue, pm) { return 1801 }
        if !core0.ext2.mounted || core0.ext2.partStartSector != 16 { return 1802 }
        let ino = core0.ext2.lookupPath(mut &core0.blkQueue, pm, "gpt_ok.txt".bytes())
        if ino != 11 { return 1803 }
        var rbuf: [32]byte = [0; 32]
        let rlen = core0.ext2.readFile(mut &core0.blkQueue, pm, ino, 0, mut &rbuf[0..14])
        if rlen != 14 || !uaccess.bytesEqStr(&rbuf[0..14], "GPT_PART2_OK!\\n") { return 1804 }

        let nIno = core0.ext2.createFile(mut &core0.blkQueue, pm, "p3.txt".bytes(), 0x1a4)
        if nIno == 0 { return 1805 }
        var wbuf: [12]byte = [0; 12]
        copyLit(mut &wbuf, 0, "WRITE_PART2\\n")
        if core0.ext2.writeFile(mut &core0.blkQueue, pm, nIno, 0, &wbuf) != 12 { return 1806 }
        var rbuf2: [16]byte = [0; 16]
        if core0.ext2.readFile(mut &core0.blkQueue, pm, nIno, 0, mut &rbuf2[0..12]) != 12 { return 1807 }
        if !uaccess.bytesEqStr(&rbuf2[0..12], "WRITE_PART2\\n") { return 1808 }

        core0.pool.freeFrame(pm, core0.ext2.scratchPhys)
        core0.pool.freeFrame(pm, core0.ext2.scratch2Phys)
        core0.ext2.mounted = false
        core0.pool.freeFrame(pm, core0.blkQueue.page0Phys)
        core0.pool.freeFrame(pm, core0.blkQueue.page1Phys)
        core0.blkQueue.ready = false
        return 0
    }

    return 999
}
"""

HOST_C_DRIVER = """\
#include <assert.h>
#include <elf.h>
#include <pthread.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>

#define RAM_BYTES        (16u * 1024u * 1024u)
#define REPORT_PHYS      0x00001000ULL
#define STAGE4_DATA_PHYS 0x00004000ULL

static uint8_t g_com1_lcr = 0;
static char g_com1_buf[65536];
static size_t g_com1_len = 0;

static uint8_t host_com1_inb(uint16_t port) {
    if (port == 0x3fd) return 0x60;
    return 0;
}

static void host_com1_outb(uint16_t port, uint8_t val) {
    if (port == 0x3fb) {
        g_com1_lcr = val;
        return;
    }
    if (port == 0x3f8 && (g_com1_lcr & 0x80) == 0) {
        if (g_com1_len + 1 < sizeof(g_com1_buf)) {
            g_com1_buf[g_com1_len++] = (char)val;
            g_com1_buf[g_com1_len] = '\\0';
        }
    }
}

void syscall_entry(void) {}

_Noreturn void lxl_resume_tcb(uint64_t core, uint64_t tcb) {
    (void)core;
    (void)tcb;
    fprintf(stderr, "unexpected lxl_resume_tcb call in host subsystem test\\n");
    exit(99);
}

_Noreturn void rt_kernel_panic(const uint8_t *msg, size_t len, const char *where) {
    fprintf(stderr, "HOST KERNEL PANIC: %.*s at %s\\n", (int)len, (const char *)msg, where ? where : "?");
    exit(98);
}

extern int32_t bspMain(
    uint32_t step,
    struct __CORE_TYPE__ *core0,
    struct __CORE_TYPE__ *core1,
    struct __RING_TYPE__ *r01,
    struct __RING_TYPE__ *r10,
    uint64_t hhdmBase,
    uint64_t elfVaddr,
    uint64_t elfSize,
    uint64_t db0Va,
    uint64_t db1Va,
    uint64_t reportPhys
);

static struct __CORE_TYPE__ g_core0;
static struct __CORE_TYPE__ g_core1;
static struct __RING_TYPE__ g_ring0to1;
static struct __RING_TYPE__ g_ring1to0;

struct GptBlkWorkerArg {
    uint8_t *ram;
    uint64_t p0;
    uint64_t p1;
    uint8_t *disk;
    size_t disk_bytes;
    volatile int stop;
};

static void *gpt_blk_worker(void *arg_p) {
    struct GptBlkWorkerArg *w = (struct GptBlkWorkerArg *)arg_p;
    uint16_t last_avail = 0;
    const volatile uint16_t *avail_hdr = (const volatile uint16_t *)(w->ram + w->p0 + 2048);
    const uint16_t *avail_ring = (const uint16_t *)(w->ram + w->p0 + 2052);
    const struct { uint64_t addr; uint32_t len; uint16_t flags; uint16_t next; } *descs =
        (const void *)(w->ram + w->p0);
    const struct { uint32_t type; uint32_t res; uint64_t sector; } *hdrs =
        (const void *)(w->ram + w->p0 + 2560);
    uint8_t *status = w->ram + w->p0 + 3072;
    volatile uint16_t *used_hdr = (volatile uint16_t *)(w->ram + w->p1);
    uint32_t *used_ring = (uint32_t *)(w->ram + w->p1 + 4);

    while (!__atomic_load_n(&w->stop, __ATOMIC_ACQUIRE)) {
        uint16_t aidx = __atomic_load_n(&avail_hdr[1], __ATOMIC_ACQUIRE);
        if (last_avail == aidx) {
            usleep(50);
            continue;
        }
        uint16_t head = avail_ring[last_avail & 255u];
        uint16_t slot = head / 3u;
        uint64_t byte_off = hdrs[slot].sector * 512ULL;
        uint8_t *dma_ptr = w->ram + descs[head + 1].addr;
        if (byte_off + 4096ULL <= w->disk_bytes) {
            if (hdrs[slot].type == 1u) {
                memcpy(w->disk + byte_off, dma_ptr, 4096);
            } else {
                memcpy(dma_ptr, w->disk + byte_off, 4096);
            }
            status[slot] = 0;
        } else {
            status[slot] = 1;
        }
        used_ring[(last_avail & 255u) * 2u + 0u] = head;
        used_ring[(last_avail & 255u) * 2u + 1u] = 4096u;
        last_avail++;
        __atomic_store_n(&used_hdr[1], last_avail, __ATOMIC_RELEASE);
    }
    return NULL;
}

static uint64_t host_walk_user_page(const uint8_t *ram, uint64_t cr3, uint64_t va, uint64_t *out_pte) {
    uint64_t pml4_idx = (va >> 39) & 511u;
    uint64_t pdpt_idx = (va >> 30) & 511u;
    uint64_t pd_idx   = (va >> 21) & 511u;
    uint64_t pt_idx   = (va >> 12) & 511u;
    assert(pml4_idx < 256u);

    const uint64_t *pml4 = (const uint64_t *)(ram + cr3);
    uint64_t e4 = pml4[pml4_idx];
    assert((e4 & 1u) && (e4 & 4u));

    const uint64_t *pdpt = (const uint64_t *)(ram + (e4 & 0x000ffffffffff000ULL));
    uint64_t e3 = pdpt[pdpt_idx];
    assert((e3 & 1u) && (e3 & 4u));

    const uint64_t *pd = (const uint64_t *)(ram + (e3 & 0x000ffffffffff000ULL));
    uint64_t e2 = pd[pd_idx];
    assert((e2 & 1u) && (e2 & 4u));

    const uint64_t *pt = (const uint64_t *)(ram + (e2 & 0x000ffffffffff000ULL));
    uint64_t e1 = pt[pt_idx];
    assert((e1 & 1u) && (e1 & 4u));
    if (out_pte) *out_pte = e1;
    return e1 & 0x000ffffffffff000ULL;
}

int main(int argc, char **argv) {
    assert(argc == 2);
    FILE *fp = fopen(argv[1], "rb");
    assert(fp != NULL);
    assert(fseek(fp, 0, SEEK_END) == 0);
    long elf_len_l = ftell(fp);
    assert(elf_len_l > 64);
    rewind(fp);
    size_t elf_len = (size_t)elf_len_l;
    uint8_t *elf_bytes = (uint8_t *)malloc(elf_len);
    assert(elf_bytes != NULL);
    assert(fread(elf_bytes, 1, elf_len, fp) == elf_len);
    fclose(fp);

    uint8_t *ram = (uint8_t *)mmap(NULL, RAM_BYTES, PROT_READ | PROT_WRITE,
                                   MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    assert(ram != MAP_FAILED);
    uint64_t hhdm = (uint64_t)(uintptr_t)ram;

    volatile uint16_t db0 = 0xffffu;
    volatile uint16_t db1 = 0xffffu;
    uint64_t *rep = (uint64_t *)(ram + REPORT_PHYS);

    memset(&g_core0, 0, sizeof(g_core0));
    memset(&g_core1, 0, sizeof(g_core1));
    memset(&g_ring0to1, 0, sizeof(g_ring0to1));
    memset(&g_ring1to0, 0, sizeof(g_ring1to0));

    _Static_assert(offsetof(struct __CORE_TYPE__, f_inCommitSection) == 149, "CoreLocal.inCommitSection != 149");
    _Static_assert(offsetof(struct __CORE_TYPE__, f_padRec) == 150, "CoreLocal.padRec != 150");
    _Static_assert(sizeof(struct __CORE_TYPE__) == 133992, "CoreLocal sizeof changed unexpectedly");
    assert(g_core0.f_inCommitSection == 0);
    assert(g_core1.f_inCommitSection == 0);
    printf("PASS CoreLocal.inCommitSection ABI/default: offset=149, sizeof=133992, default=0\\n");

    /* ---- Step 1: Stage 3 (PMM + 4-level VM + real ELF64 loader) ---- */
    int32_t rc = bspMain(1, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                         hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                         (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 1 failed rc=%d\\n", rc); return 1; }
    assert(rep[13] == 3);
    assert(strstr(g_com1_buf, "[host-test] Stage 3 starting") != NULL);

    uint64_t user_cr3   = rep[0];
    uint64_t entry_rip  = rep[1];
    uint64_t init_rsp   = rep[2];
    uint64_t init_brk   = rep[3];
    uint64_t entry_phys = rep[4];

    const Elf64_Ehdr *eh = (const Elf64_Ehdr *)elf_bytes;
    const Elf64_Phdr *ph = (const Elf64_Phdr *)(elf_bytes + eh->e_phoff);
    uint64_t base_bias = (eh->e_type == ET_DYN && eh->e_entry < 0x400000ULL) ? 0x400000ULL : 0ULL;
    assert(entry_rip == eh->e_entry + base_bias);
    assert((init_rsp & 0xfULL) == 0);
    assert((init_brk & 0xfffULL) == 0 && init_brk > entry_rip);

    /* Independently walk page table for entryRip & verify code bytes match ELF file */
    uint64_t entry_pte = 0;
    uint64_t walked_entry_phys = host_walk_user_page(ram, user_cr3, entry_rip & ~0xfffULL, &entry_pte);
    assert(walked_entry_phys == entry_phys);
    assert((entry_pte & (1ULL << 63)) == 0); /* Executable page: NX == 0 */

    int found_entry_seg = 0;
    for (uint16_t i = 0; i < eh->e_phnum; i++) {
        if (ph[i].p_type != PT_LOAD) continue;
        uint64_t seg_va = ph[i].p_vaddr + base_bias;
        if (entry_rip >= seg_va && entry_rip + 16 <= seg_va + ph[i].p_filesz) {
            uint64_t foff = ph[i].p_offset + (entry_rip - seg_va);
            assert(memcmp(ram + walked_entry_phys + (entry_rip & 0xfffULL),
                          elf_bytes + foff, 16) == 0);
            found_entry_seg = 1;
        }
    }
    assert(found_entry_seg == 1);

    /* Independently inspect mapped stack top page for argc/argv/auxv */
    uint64_t stack_pte = 0;
    uint64_t stack_top_phys = host_walk_user_page(ram, user_cr3, init_rsp & ~0xfffULL, &stack_pte);
    assert((stack_pte & 2ULL) != 0 && (stack_pte & (1ULL << 63)) != 0); /* RW + NX */

    const uint64_t *sp = (const uint64_t *)(ram + stack_top_phys + (init_rsp & 0xfffULL));
    assert(sp[0] == 1); /* argc == 1 */
    uint64_t argv0_va = sp[1];
    uint64_t argv0_phys = host_walk_user_page(ram, user_cr3, argv0_va & ~0xfffULL, NULL);
    assert(strcmp((const char *)(ram + argv0_phys + (argv0_va & 0xfffULL)), "lexell_ring_worker") == 0);
    assert(sp[2] == 0); /* argv[1] == NULL */
    assert(sp[3] == 0); /* envp[0] == NULL */

    assert(sp[4] == AT_PAGESZ && sp[5] == 4096);
    assert(sp[6] == AT_PHDR   && sp[7] != 0);
    assert(sp[8] == AT_PHENT  && sp[9] == eh->e_phentsize);
    assert(sp[10] == AT_PHNUM && sp[11] == eh->e_phnum);
    assert(sp[12] == AT_ENTRY && sp[13] == entry_rip);
    assert(sp[14] == AT_RANDOM && sp[15] >= (init_rsp & ~0xfffULL) && sp[15] < ((init_rsp & ~0xfffULL) + 4096));
    assert(sp[16] == AT_NULL  && sp[17] == 0);
    printf("PASS Stage 3: PMM + 4-level VM + real ELF64 loader (entry=0x%llx, rsp=0x%llx, phnum=%u)\\n",
           (unsigned long long)entry_rip, (unsigned long long)init_rsp, eh->e_phnum);

    /* ---- Step 2 & 3: Stage 4 (VirtIO-Blk submit + device completion + TCB wake) ---- */
    rc = bspMain(2, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 2 failed rc=%d\\n", rc); return 1; }
    assert(db0 == 0);

    uint64_t vq0_p0 = rep[5];
    uint64_t vq0_p1 = rep[6];
    const uint16_t *avail_hdr0  = (const uint16_t *)(ram + vq0_p0 + 2048);
    const uint16_t *avail_ring0 = (const uint16_t *)(ram + vq0_p0 + 2052);
    assert(avail_hdr0[1] == 1);
    assert(avail_ring0[0] == 0);
    assert(*(const uint8_t *)(ram + vq0_p0 + 3072) == 0xff);

    /* Simulate device DMA + used ring completion */
    uint8_t *s4_buf = ram + STAGE4_DATA_PHYS;
    for (size_t i = 0; i < 4096; i++) s4_buf[i] = (uint8_t)(0x5a ^ (i & 0xff));
    *(uint8_t *)(ram + vq0_p0 + 3072) = 0; /* VIRTIO_BLK_S_OK */
    uint32_t *used_ring0 = (uint32_t *)(ram + vq0_p1 + 4);
    used_ring0[0] = 0;    /* id = slot 0 * 3 */
    used_ring0[1] = 4096; /* len */
    *(volatile uint16_t *)(ram + vq0_p1 + 2) = 1; /* used->idx = 1 */

    rc = bspMain(3, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 3 failed rc=%d\\n", rc); return 1; }
    assert(rep[13] == 4);
    printf("PASS Stage 4: VirtIO-Blk queue submission, doorbell, used-ring completion & TCB wake\\n");

    /* ---- Step 4 & 5: Stage 5 (LexRing SQ/CQ + 2 MiB DMA arena) ---- */
    rc = bspMain(4, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 4 failed rc=%d\\n", rc); return 1; }
    assert(db1 == 1);

    uint64_t vq1_p0     = rep[7];
    uint64_t vq1_p1     = rep[8];
    uint64_t cq_phys    = rep[11];
    uint64_t arena_phys = rep[12];
    const struct { uint64_t addr; uint32_t len; uint16_t flags; uint16_t next; } *d1 =
        (const void *)(ram + vq1_p0);
    assert(d1[1].addr == arena_phys + 4096ULL);
    assert(d1[1].len == 4096U);

    /* Simulate VirtIO completion for Core 1's LexRing read */
    *(uint8_t *)(ram + vq1_p0 + 3072) = 0;
    uint32_t *used_ring1 = (uint32_t *)(ram + vq1_p1 + 4);
    used_ring1[0] = 0;
    used_ring1[1] = 4096;
    *(volatile uint16_t *)(ram + vq1_p1 + 2) = 1;

    rc = bspMain(5, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 5 failed rc=%d\\n", rc); return 1; }
    assert(rep[13] == 5);

    const struct { uint64_t coroPtr; int32_t result; uint32_t flags; } *cqe =
        (const void *)(ram + cq_phys);
    assert(cqe[0].coroPtr == 0x123456789abcdef0ULL);
    assert(cqe[0].result == 4096);
    printf("PASS Stage 5: LexRing SQ/CQ + 2 MiB DMA arena + VirtIO->CQ completion & worker wake\\n");

    /* ---- Step 6: Stage 6 (Cross-core POSIX pipe + rendezvous + backpressure + -EPIPE + EOF) ---- */
    rc = bspMain(6, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 6 failed rc=%d\\n", rc); return 1; }
    assert(rep[13] == 6);
    printf("PASS Stage 6: Cross-core pipe rendezvous, 64 KiB ring, backpressure, -EPIPE(-32) & EOF\\n");

    /* ---- Step 8: Phase 7A VM reclamation (unmapUserPage + freeUserAddressSpace) ---- */
    rc = bspMain(8, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 8 failed rc=%d\\n", rc); return 1; }
    printf("PASS Phase 7A/7B VM reclamation & clone: unmapUserPage + freeUserAddressSpace + cloneUserAddressSpace returned livePages() to exact baseline\\n");

    /* ---- Step 9: Phase 8A CoreVfs + loadStaticElfArgv + CorePipe.destroy zero-leak ---- */
    rc = bspMain(9, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 9 failed rc=%d\\n", rc); return 1; }
    printf("PASS Phase 8A VFS (ustar initrd + tmpfs grow/read/unlink) + multi-arg ELF + local pipe destroy zero-leak\\n");

    /* ---- Step 10: Rung 1A CoreVfs.rename/chmod/truncateTo + 128 KiB tmpfs + detachUserPage + envp ELF ---- */
    rc = bspMain(10, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 10 failed rc=%d\\n", rc); return 1; }
    printf("PASS Rung 1A VFS (rename/chmod/truncateTo/128KiB zero-leak) + vm.detachUserPage + envp ELF\\n");

    /* ---- Step 11: Phase B (B1 + B2): CRC32C, VirtIO 8-slot headroom, Tiered WLM rings, SQE_F_IO_LINK ---- */
    rc = bspMain(11, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 11 failed rc=%d\\n", rc); return 1; }
    printf("PASS Phase B B1+B2: crc32c(\\"123456789\\")==0xe3069283, 8-slot DMA headroom, tiered WLM + 32ms floor, SQE_F_IO_LINK & -EBADMSG\\n");

    /* ---- Step 12: Phase 17 COW cloneUserAddressSpace + resolveCowPage + refcount zero-leak ---- */
    rc = bspMain(12, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 12 failed rc=%d\\n", rc); return 1; }
    printf("PASS Phase 17 COW: cloneUserAddressSpace shared-frame refcounting + resolveCowPage + zero-leak\\n");

    /* ---- Step 13: Phase 19 LXL_OP_NET_RECV / LXL_OP_NET_SEND + pollPendingNetRecv ---- */
    rc = bspMain(13, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 13 failed rc=%d\\n", rc); return 1; }
    printf("PASS Phase 19 NetRing: LXL_OP_NET_RECV + pollPendingNetRecv + LXL_OP_NET_SEND + -EBADF\\n");

    /* ---- Step 14: Phase 20 CoreKbd.translateScancode & CoreFb.glyphRow/initRaw/writeStr/formatStatus ---- */
    rc = bspMain(14, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 14 failed rc=%d\\n", rc); return 1; }
    printf("PASS Phase 20 Kbd+Fb: Set-1 scancodes (Shift/Ctrl-C/Enter/BS) + 8x8 glyphRow + pixel render + /proc/fb\\n");

    /* ---- Step 15: Driver M2 VT-d 3/4-level SLPT zero-leak & VFIO GRANT_MODE_MOVE revocation ---- */
    rc = bspMain(15, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 15 failed rc=%d\\n", rc); return 1; }
    printf("PASS Driver M2 IOMMU+VFIO: 3/4-level SLPT map/unmap/free zero-leak + revokeDmaFrameIfOwned\\n");

    /* ---- Step 16: Gate 31 (P2) AMD-Vi IVRS discovery & /proc/acpi + VFIO targetCore validation ---- */
    rc = bspMain(16, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 16 failed rc=%d\\n", rc); return 1; }
    printf("PASS P2 Gate 31 Host: IVRS parseIvrs (ivrs=1 ivrs0=0xfeb80000) + vfio_irqs/c0/c1 + bindIrq targetCore validation\\n");

    /* ---- Step 17 & 18: Gate 32 (P3) CoreExt2 GPT Partition 2 discovery + read/write ---- */
    rc = bspMain(17, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 17 failed rc=%d\\n", rc); return 1; }
    {
        size_t disk_sz = 128u * 1024u;
        uint8_t *gpt_disk = (uint8_t *)calloc(1, disk_sz);
        assert(gpt_disk != NULL);
        /* GPT header at LBA 1 (offset 512) */
        memcpy(gpt_disk + 512, "EFI PART", 8);
        *(uint64_t *)(gpt_disk + 512 + 72) = 2ULL;   /* partEntryLba */
        *(uint32_t *)(gpt_disk + 512 + 80) = 4U;     /* numEntries */
        *(uint32_t *)(gpt_disk + 512 + 84) = 128U;   /* entrySize */
        /* Entry 0 (ESP at LBA 8) */
        const uint8_t esp_guid[16] = { 0x28,0x73,0x2a,0xc1,0x1f,0xf8,0xd2,0x11,0xba,0x4b,0x00,0xa0,0xc9,0x3e,0xc9,0x3b };
        memcpy(gpt_disk + 1024, esp_guid, 16);
        *(uint64_t *)(gpt_disk + 1024 + 32) = 8ULL;
        *(uint64_t *)(gpt_disk + 1024 + 40) = 15ULL;
        /* Entry 1 (Linux Filesystem GUID at LBA 16 -> byte 8192) */
        const uint8_t lnx_guid[16] = { 0xaf,0x3d,0xc6,0x0f,0x83,0x84,0x72,0x47,0x8e,0x79,0x3d,0x69,0xd8,0x47,0x7d,0xe4 };
        memcpy(gpt_disk + 1024 + 128, lnx_guid, 16);
        *(uint64_t *)(gpt_disk + 1024 + 128 + 32) = 16ULL;
        *(uint64_t *)(gpt_disk + 1024 + 128 + 40) = 127ULL;

        size_t p2 = 16u * 512u;
        /* Ext2 superblock at p2 + 1024 */
        *(uint32_t *)(gpt_disk + p2 + 1024 + 0)  = 16U;
        *(uint32_t *)(gpt_disk + p2 + 1024 + 4)  = 16U;
        *(uint32_t *)(gpt_disk + p2 + 1024 + 12) = 9U;
        *(uint32_t *)(gpt_disk + p2 + 1024 + 16) = 5U;
        *(uint32_t *)(gpt_disk + p2 + 1024 + 24) = 2U; /* 4 KiB blocks */
        *(uint32_t *)(gpt_disk + p2 + 1024 + 32) = 16U;
        *(uint32_t *)(gpt_disk + p2 + 1024 + 40) = 16U;
        *(uint16_t *)(gpt_disk + p2 + 1024 + 56) = 0xef53U;
        *(uint32_t *)(gpt_disk + p2 + 1024 + 76) = 1U;
        *(uint32_t *)(gpt_disk + p2 + 1024 + 84) = 11U;
        *(uint16_t *)(gpt_disk + p2 + 1024 + 88) = 128U;
        /* BG0 descriptor at p2 + 4096 */
        *(uint32_t *)(gpt_disk + p2 + 4096 + 0)  = 2U;
        *(uint32_t *)(gpt_disk + p2 + 4096 + 4)  = 3U;
        *(uint32_t *)(gpt_disk + p2 + 4096 + 8)  = 4U;
        *(uint16_t *)(gpt_disk + p2 + 4096 + 12) = 9U;
        *(uint16_t *)(gpt_disk + p2 + 4096 + 14) = 5U;
        *(uint16_t *)(gpt_disk + p2 + 4096 + 16) = 1U;
        /* Block & inode bitmaps */
        gpt_disk[p2 + 2u * 4096u] = 0x7fU;
        gpt_disk[p2 + 3u * 4096u] = 0xffU;
        gpt_disk[p2 + 3u * 4096u + 1u] = 0x07U;
        /* Inode 2 (root dir) & Inode 11 (gpt_ok.txt) in block 4 */
        size_t itbl = p2 + 4u * 4096u;
        *(uint16_t *)(gpt_disk + itbl + 128 + 0)  = 0x41edU;
        *(uint32_t *)(gpt_disk + itbl + 128 + 4)  = 4096U;
        *(uint16_t *)(gpt_disk + itbl + 128 + 26) = 2U;
        *(uint32_t *)(gpt_disk + itbl + 128 + 28) = 8U;
        *(uint32_t *)(gpt_disk + itbl + 128 + 40) = 5U;
        *(uint16_t *)(gpt_disk + itbl + 10u * 128u + 0)  = 0x81a4U;
        *(uint32_t *)(gpt_disk + itbl + 10u * 128u + 4)  = 14U;
        *(uint16_t *)(gpt_disk + itbl + 10u * 128u + 26) = 1U;
        *(uint32_t *)(gpt_disk + itbl + 10u * 128u + 28) = 8U;
        *(uint32_t *)(gpt_disk + itbl + 10u * 128u + 40) = 6U;
        /* Root dir block 5 */
        size_t rdir = p2 + 5u * 4096u;
        *(uint32_t *)(gpt_disk + rdir + 0) = 2U; *(uint16_t *)(gpt_disk + rdir + 4) = 12U;
        gpt_disk[rdir + 6] = 1; gpt_disk[rdir + 7] = 2; gpt_disk[rdir + 8] = '.';
        *(uint32_t *)(gpt_disk + rdir + 12) = 2U; *(uint16_t *)(gpt_disk + rdir + 16) = 12U;
        gpt_disk[rdir + 18] = 2; gpt_disk[rdir + 19] = 2; gpt_disk[rdir + 20] = '.'; gpt_disk[rdir + 21] = '.';
        *(uint32_t *)(gpt_disk + rdir + 24) = 11U; *(uint16_t *)(gpt_disk + rdir + 28) = 4072U;
        gpt_disk[rdir + 30] = 10; gpt_disk[rdir + 31] = 1; memcpy(gpt_disk + rdir + 32, "gpt_ok.txt", 10);
        memcpy(gpt_disk + p2 + 6u * 4096u, "GPT_PART2_OK!\\n", 14);

        struct GptBlkWorkerArg w = { ram, rep[5], rep[6], gpt_disk, disk_sz, 0 };
        pthread_t thr;
        assert(pthread_create(&thr, NULL, gpt_blk_worker, &w) == 0);
        rc = bspMain(18, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                     hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                     (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
        __atomic_store_n(&w.stop, 1, __ATOMIC_RELEASE);
        pthread_join(thr, NULL);
        if (rc != 0) { fprintf(stderr, "Step 18 failed rc=%d\\n", rc); return 1; }
        /* Verify partition 1 (LBA 8..15) untouched and write landed inside partition 2 */
        for (size_t z = 0; z < 8u * 512u; z++) { assert(gpt_disk[8u * 512u + z] == 0); }
        int found_write = 0;
        for (size_t off = p2; off + 12 <= disk_sz; off++) {
            if (memcmp(gpt_disk + off, "WRITE_PART2\\n", 12) == 0) { found_write = 1; break; }
        }
        assert(found_write == 1);
        free(gpt_disk);
    }
    printf("PASS P3 Gate 32 Host: CoreExt2 GPT Partition 2 discovery (LBA 16) + read/write isolation\\n");

    /* ---- Step 7: Verify rt_kernel_panic fires on bounds trap in child ---- */
    fflush(stdout);
    fflush(stderr);
    int pipefd[2];
    assert(pipe(pipefd) == 0);
    pid_t pid = fork();
    assert(pid >= 0);
    if (pid == 0) {
        close(pipefd[0]);
        dup2(pipefd[1], STDERR_FILENO);
        close(pipefd[1]);
        bspMain(7, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
        _exit(0);
    }
    close(pipefd[1]);
    char pbuf[512];
    ssize_t pn = read(pipefd[0], pbuf, sizeof(pbuf) - 1);
    close(pipefd[0]);
    pbuf[pn > 0 ? pn : 0] = '\\0';
    int status = 0;
    assert(waitpid(pid, &status, 0) == pid);
    assert(WIFEXITED(status) && WEXITSTATUS(status) == 98);
    assert(strstr(pbuf, "HOST KERNEL PANIC: index out of range") != NULL);
    printf("PASS Panic trap: rt_kernel_panic caught bounds trap cleanly (exit=98)\\n");

    munmap(ram, RAM_BYTES);
    free(elf_bytes);
    return 0;
}
"""


def find_one(pattern: str, text: str, label: str) -> str:
    matches = sorted(set(re.findall(pattern, text)))
    if len(matches) != 1:
        raise RuntimeError(f"Expected 1 match for {label} ({pattern}), got {matches}")
    return matches[0]


def patch_port_io(c_src: str) -> str:
    inb_pat = re.compile(
        r"static inline uint8_t lxl_inb\(uint16_t port\)\s*\{[^}]*\}",
        re.MULTILINE,
    )
    outb_pat = re.compile(
        r"static inline void lxl_outb\(uint16_t port, uint8_t val\)\s*\{[^}]*\}",
        re.MULTILINE,
    )
    c_src, n_in = inb_pat.subn(
        "static uint8_t host_com1_inb(uint16_t port);\n"
        "static inline uint8_t lxl_inb(uint16_t port) { return host_com1_inb(port); }",
        c_src,
    )
    c_src, n_out = outb_pat.subn(
        "static void host_com1_outb(uint16_t port, uint8_t val);\n"
        "static inline void lxl_outb(uint16_t port, uint8_t val) { host_com1_outb(port, val); }",
        c_src,
    )
    if n_in != 1 or n_out != 1:
        raise RuntimeError(f"Expected 1 lxl_inb and 1 lxl_outb replacement, got {n_in}, {n_out}")
    return c_src


def main() -> int:
    if not LXLC.exists():
        print(f"FAIL: compiler not found at {LXLC}", file=sys.stderr)
        return 1

    lib_dir = KERNEL_POC / "lib"
    env = os.environ.copy()
    env.setdefault("LXL_LIB", str(REPO_ROOT / "lexell" / "lib"))

    with tempfile.TemporaryDirectory(prefix="lxl-subsys-test-") as tmp:
        tmpdir = Path(tmp)

        # 1. Compile userspace/lexell_ring_worker.c to freestanding static ELF64
        worker_elf = tmpdir / "lexell_ring_worker.elf"
        w_res = subprocess.run(
            [
                CC, "-nostdlib", "-static", "-O2", "-fno-pie", "-no-pie",
                str(KERNEL_POC / "userspace" / "lexell_ring_worker.c"),
                "-o", str(worker_elf),
            ],
            capture_output=True, text=True, check=False,
        )
        if w_res.returncode != 0:
            print(f"FAIL: compiling lexell_ring_worker.c:\n{w_res.stderr}", file=sys.stderr)
            return 1

        # 2. Copy kernel/*.lxl + write subsys_tests.lxl and emit freestanding C
        for src in (KERNEL_POC / "kernel").glob("*.lxl"):
            shutil.copy2(src, tmpdir / src.name)
        test_lxl = tmpdir / "subsys_tests.lxl"
        test_lxl.write_text(SUBSYS_TESTS_LXL)

        emit = subprocess.run(
            [str(LXLC), str(test_lxl), "--kernel", "--emit-c", "-L", str(lib_dir)],
            capture_output=True, text=True, env=env, check=False,
        )
        if emit.returncode != 0:
            print(f"FAIL: lxlc failed:\n{emit.stderr}", file=sys.stderr)
            return 1

        c_src = patch_port_io(emit.stdout)
        core_type = find_one(r"\bstruct\s+(S\d+_tcb_CoreLocal)\b", c_src, "CoreLocal")
        ring_type = find_one(r"\bstruct\s+(S\d+_ring_SpscRing)\b", c_src, "SpscRing")

        driver = (
            HOST_C_DRIVER
            .replace("__CORE_TYPE__", core_type)
            .replace("__RING_TYPE__", ring_type)
        )

        combined_c = tmpdir / "subsys_host.c"
        combined_c.write_text(c_src + "\n" + driver)

        host_bin = tmpdir / "subsys_host"
        cc_res = subprocess.run(
            [CC, "-std=gnu11", "-O2", "-Wall", "-Wextra", "-Wno-unused-function",
             str(combined_c), "-lpthread", "-o", str(host_bin)],
            capture_output=True, text=True, check=False,
        )
        if cc_res.returncode != 0:
            print(f"FAIL: host C compilation failed:\n{cc_res.stderr}", file=sys.stderr)
            return 1

        # 3. Execute host integration test binary
        run_res = subprocess.run([str(host_bin), str(worker_elf)], check=False)
        return run_res.returncode


if __name__ == "__main__":
    sys.exit(main())
