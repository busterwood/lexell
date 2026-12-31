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
import "./cold"
import "./uart"
import "./wlm"
import "./sched"
import "./vfs"
import "./ps2"
import "./fb"
import "./uaccess"
import "./netpol"
import "./iommu"
import "./vfio"
import "./acpi"
import "./lexfs"
import "./procfs"
import "./fdops"
import "./net"
import "./syscall_net"
import "./pty"
import "./vm_ept"
import "./shmpin"
import "./proc"
import "./nvme"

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
const USABLE_LEN: u64          = 0x01ff_0000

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
    if core0.vfs.nodes()[bigIdx].size != 131072 { return 1003 }
    if core0.vfs.nodes()[bigIdx].capBytes != 131072 { return 1004 }
    if core0.pool.livePages() != baseline + 32 { return 1005 }

    // Verify contents across the 128 KiB file
    var rblk: [64]byte = [0; 64]
    for blk in 0..32 {
        if core0.vfs.readFile(pm, bigIdx, u32(blk * 4096), mut &rblk) != 64 { return 1006 }
        if rblk[0] != byte(blk) || rblk[1] != byte(10) { return 1007 }
    }

    // chmod check
    if core0.vfs.chmod("/tmp/big.bin".bytes(), 0x1ed) != 0 { return 1008 }
    if (core0.vfs.nodes()[bigIdx].mode & 0x0fff) != 0x1ed { return 1009 }
    if core0.vfs.chmod("/tmp/missing".bytes(), 0x1a4) != -2 { return 1010 }

    // truncateTo shrink + re-extend zero check + truncate to 0 frees pages
    if core0.vfs.truncateTo(mut &core0.pool, pm, bigIdx, 100) != 0 { return 1011 }
    if core0.vfs.nodes()[bigIdx].size != 100 { return 1012 }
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
    var aBuf: [64]byte = [0; 64]
    var aLens: [8]u16   = [0; 8]
    copyLit(mut &aBuf, 0, "/bin/app")
    aLens[0] = 8
    copyLit(mut &aBuf, 8, "--flag")
    aLens[1] = 6

    var eBuf: [64]byte = [0; 64]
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

pub fn runStep17ShmPin(
    pm: arch.PhysMapper,
    fsPool: mut &pmm.FramePool,
    shmBase: u64
): i32 {
    // Shared-SHM page pinning security contract regressions
    // (exercise shmpin.pinSharedPages / shmpin.unpinSharedPages directly).
    let shmPages: int = 17
    var physArr: [17]u64 = [0; 17]

    // 1. Valid 17-page writable+shared window pins and unpins cleanly.
    let cr3Ok = match vm.newUserPml4(mut &fsPool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 1730 } }
    for p in 0..shmPages {
        let pagePhys = match fsPool.allocZeroed(pm) { Some(x) { x } None { return 1731 } }
        match vm.mapUserPage(mut &fsPool, pm, cr3Ok, shmBase + u64(p * 4096), pagePhys, vm.PTE_WRITABLE | vm.PTE_NX | vm.PTE_SHARED) {
            Ok(_) {}
            Err(_) { return 1732 }
        }
    }
    if !shmpin.pinSharedPages(mut &fsPool, pm, cr3Ok, shmBase, shmPages, mut &physArr) { return 1733 }
    if physArr[0] == 0 || physArr[shmPages - 1] == 0 { return 1734 }
    shmpin.unpinSharedPages(mut &fsPool, pm, mut &physArr, shmPages)
    if physArr[0] != 0 || physArr[shmPages - 1] != 0 { return 1734 }
    let _f4 = vm.freeUserAddressSpace(mut &fsPool, pm, cr3Ok)

    // 2. Reject private (non-PTE_SHARED) mapping.
    let cr3Priv = match vm.newUserPml4(mut &fsPool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 1735 } }
    for p in 0..shmPages {
        let pagePhys = match fsPool.allocZeroed(pm) { Some(x) { x } None { return 1736 } }
        match vm.mapUserPage(mut &fsPool, pm, cr3Priv, shmBase + u64(p * 4096), pagePhys, vm.PTE_WRITABLE | vm.PTE_NX) {
            Ok(_) {}
            Err(_) { return 1737 }
        }
    }
    if shmpin.pinSharedPages(mut &fsPool, pm, cr3Priv, shmBase, shmPages, mut &physArr) { return 1738 }
    let _f5 = vm.freeUserAddressSpace(mut &fsPool, pm, cr3Priv)

    // 3. Reject non-writable (read-only PTE_SHARED) mapping.
    let cr3Ro = match vm.newUserPml4(mut &fsPool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 1748 } }
    for p in 0..shmPages {
        let pagePhys = match fsPool.allocZeroed(pm) { Some(x) { x } None { return 1749 } }
        match vm.mapUserPage(mut &fsPool, pm, cr3Ro, shmBase + u64(p * 4096), pagePhys, vm.PTE_NX | vm.PTE_SHARED) {
            Ok(_) {}
            Err(_) { return 1750 }
        }
    }
    if shmpin.pinSharedPages(mut &fsPool, pm, cr3Ro, shmBase, shmPages, mut &physArr) { return 1751 }
    let _fRo = vm.freeUserAddressSpace(mut &fsPool, pm, cr3Ro)

    // 4. Reject 2 MiB huge-page mapping.
    let cr3Huge = match vm.newUserPml4(mut &fsPool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 1739 } }
    let hugeB = match fsPool.allocOrderZeroed(pm, 9) { Some(x) { x } None { return 1740 } }
    match vm.mapUserHugePage2M(mut &fsPool, pm, cr3Huge, shmBase, hugeB, vm.PTE_WRITABLE | vm.PTE_NX | vm.PTE_SHARED) {
        Ok(_) {}
        Err(_) { return 1741 }
    }
    if shmpin.pinSharedPages(mut &fsPool, pm, cr3Huge, shmBase, shmPages, mut &physArr) { return 1742 }
    let _f6 = vm.freeUserAddressSpace(mut &fsPool, pm, cr3Huge)

    // 5. Reject duplicate/aliased physical frame within the pinned window.
    let cr3Alias = match vm.newUserPml4(mut &fsPool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 1743 } }
    var firstPhys: u64 = 0
    for p in 0..shmPages {
        var pagePhys: u64 = 0
        if p == 0 {
            pagePhys = match fsPool.allocZeroed(pm) { Some(x) { x } None { return 1744 } }
            firstPhys = pagePhys
        } else if p == 16 {
            pagePhys = firstPhys
            fsPool.incRef(pm, pagePhys)
        } else {
            pagePhys = match fsPool.allocZeroed(pm) { Some(x) { x } None { return 1745 } }
        }
        match vm.mapUserPage(mut &fsPool, pm, cr3Alias, shmBase + u64(p * 4096), pagePhys, vm.PTE_WRITABLE | vm.PTE_NX | vm.PTE_SHARED) {
            Ok(_) {}
            Err(_) { return 1746 }
        }
    }
    if shmpin.pinSharedPages(mut &fsPool, pm, cr3Alias, shmBase, shmPages, mut &physArr) { return 1747 }
    let _f7 = vm.freeUserAddressSpace(mut &fsPool, pm, cr3Alias)
    return 0
}

fn runStep17Impl(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    let coldVa = core0.coldVa
    var fsPool = pmm.FramePool.init(core0.pool.bumpNext, core0.pool.bumpEnd)
    fsPool.enableCow(pm)
    if fsPool.refBase == 0 { return 1700 }
    let liveBefore = fsPool.livePages()
    let cr3Phys = match vm.newUserPml4(mut &fsPool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 1700 } }
    core0.lexfs.mounted = 0
    core0.lexfs.waitHead = 0
    core0.lexfs.waitTail = 0
    core0.lexfs.waitCount = 0
    core0.lexfs.activeMask = 0
    core0.lexfs.reqSeq = 0
    core0.lexfs.chanPagesPhys = 0
    core0.lexfs.chanPageCount = 0
    let shmBase: u64 = 0x0000_0040_0000
    let pathArenaBase: u64 = 0x0000_0050_0000
    let dataArenaBase: u64 = 0x0000_0060_0000
    for p in 0..lexfs.LEXFS_SHM_PAGES {
        let pagePhys = match fsPool.allocZeroed(pm) { Some(x) { x } None { return 1701 } }
        match vm.mapUserPage(mut &fsPool, pm, cr3Phys, shmBase + u64(p * 4096), pagePhys, vm.PTE_WRITABLE | vm.PTE_NX | vm.PTE_SHARED) {
            Ok(_) {}
            Err(_) { return 1702 }
        }
    }
    let pathPhys = match fsPool.allocZeroed(pm) { Some(x) { x } None { return 1701 } }
    match vm.mapUserPage(mut &fsPool, pm, cr3Phys, pathArenaBase, pathPhys, vm.PTE_WRITABLE | vm.PTE_NX) {
        Ok(_) {}
        Err(_) { return 1702 }
    }
    let dataPhys = match fsPool.allocZeroed(pm) { Some(x) { x } None { return 1701 } }
    match vm.mapUserPage(mut &fsPool, pm, cr3Phys, dataArenaBase, dataPhys, vm.PTE_WRITABLE | vm.PTE_NX) {
        Ok(_) {}
        Err(_) { return 1702 }
    }
    if !core0.lexfs.pinShmPages(mut &fsPool, pm, cr3Phys, shmBase) { return 1703 }
    core0.lexfs.pathArenaVa = pathArenaBase
    core0.lexfs.dataArenaVa = dataArenaBase
    var req = lexfs.emptyReq()
    req.used = true
    req.tcbIdx = 3
    req.op = lexfs.OP_OPEN_CREATE
    req.pathLen = 8
    copyLit(mut &req.path, 0, "seed.txt")
    if !core0.lexfs.pushWaiter(mut &fsPool, pm, &req, 3, 1, 0, 0) { return 1704 }
    var popped = lexfs.emptyReq()
    var popProxy: u64 = 0
    if !core0.lexfs.popWaiter(mut &fsPool, pm, mut &popped, mut &popProxy) { return 1705 }
    let cSlot = core0.lexfs.allocChanSlot()
    if cSlot != 0 { return 1705 }
    let cs = core0.lexfs.chanState(pm)
    cs.slots[cSlot] = popped
    if !lexfs.writeSlotReqToShm(mut &core0.lexfs, mut &fsPool, pm, cSlot, cr3Phys, popped.op, 0, 2, 0, 0, 0x1a4, true, 0, 0, 0, 0) { return 1706 }
    let hdr = core0.lexfs.slotHdr(pm, cSlot)
    if hdr.magic != lexfs.LEXFS_SHM_MAGIC || hdr.version != lexfs.LEXFS_SHM_VERSION || hdr.op != lexfs.OP_OPEN_CREATE || hdr.pathLen != 8 { return 1706 }
    var msg: [12]byte = [0; 12]
    copyLit(mut &msg, 0, "LEXFS_HOST_1")
    let dp = pm.sliceMut[byte](dataPhys, 4096)
    for i in 0..12 { dp[i] = msg[i] }
    var out: [12]byte = [0; 12]
    if lexfs.slotDataReadBytes(&core0.lexfs, pm, cSlot, cr3Phys, mut &out) != 12 { return 1707 }
    if !uaccess.bytesEqStr(&out, "LEXFS_HOST_1") { return 1708 }
    core0.lexfs.freeChanSlot(cSlot)
    if core0.lexfs.activeMask != 0 { return 1708 }
    var st: [144]byte = [0; 144]
    lexfs.fillStatBuf(11, 0x81a4, 4096, 1, mut &st)
    if ring.getU64LE(&st, 8) != 11 || ring.getU32LE(&st, 24) != 0x81a4 || ring.getU64LE(&st, 48) != 4096 { return 1709 }
    core0.lexfs.freeChanState(mut &fsPool, pm)
    core0.lexfs.unpinShmPages(mut &fsPool, pm)
    vm.freeUserAddressSpace(mut &fsPool, pm, cr3Phys)

    let cr3Bad = match vm.newUserPml4(mut &fsPool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 1711 } }
    for p in 0..lexfs.LEXFS_SHM_PAGES {
        let pagePhys = match fsPool.allocZeroed(pm) { Some(x) { x } None { return 1712 } }
        match vm.mapUserPage(mut &fsPool, pm, cr3Bad, shmBase + u64(p * 4096), pagePhys, vm.PTE_WRITABLE | vm.PTE_NX) {
            Ok(_) {}
            Err(_) { return 1713 }
        }
    }
    if core0.lexfs.pinShmPages(mut &fsPool, pm, cr3Bad, shmBase) { return 1714 }
    let _f1 = vm.freeUserAddressSpace(mut &fsPool, pm, cr3Bad)

    let cr3Huge = match vm.newUserPml4(mut &fsPool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 1715 } }
    let hugePhys = match fsPool.allocOrderZeroed(pm, 9) { Some(x) { x } None { return 1716 } }
    match vm.mapUserHugePage2M(mut &fsPool, pm, cr3Huge, shmBase, hugePhys, vm.PTE_WRITABLE | vm.PTE_NX | vm.PTE_SHARED) {
        Ok(_) {}
        Err(_) { return 1717 }
    }
    if core0.lexfs.pinShmPages(mut &fsPool, pm, cr3Huge, shmBase) { return 1718 }
    let _f2 = vm.freeUserAddressSpace(mut &fsPool, pm, cr3Huge)

    let cr3Alias = match vm.newUserPml4(mut &fsPool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 1719 } }
    var firstPhys: u64 = 0
    for p in 0..lexfs.LEXFS_SHM_PAGES {
        var pagePhys: u64 = 0
        if p == 0 {
            pagePhys = match fsPool.allocZeroed(pm) { Some(x) { x } None { return 1720 } }
            firstPhys = pagePhys
        } else if p == lexfs.LEXFS_SHM_PAGES - 1 {
            if firstPhys == 0 { return 1721 }
            pagePhys = firstPhys
            fsPool.incRef(pm, pagePhys)
        } else {
            pagePhys = match fsPool.allocZeroed(pm) { Some(x) { x } None { return 1722 } }
        }
        match vm.mapUserPage(mut &fsPool, pm, cr3Alias, shmBase + u64(p * 4096), pagePhys, vm.PTE_WRITABLE | vm.PTE_NX | vm.PTE_SHARED) {
            Ok(_) {}
            Err(_) { return 1723 }
        }
    }
    if core0.lexfs.pinShmPages(mut &fsPool, pm, cr3Alias, shmBase) { return 1724 }
    let _f3 = vm.freeUserAddressSpace(mut &fsPool, pm, cr3Alias)

    let bres = runStep17ShmPin(pm, mut &fsPool, shmBase)
    if bres != 0 { return bres }

    core0.hasSerial = false
    arch.virtSliceMut[cold.CoreColdState](coldVa, 1)[0].fb.ready = false
    arch.virtSliceMut[cold.CoreColdState](coldVa, 1)[0].interactiveMode = false
    arch.virtSliceMut[cold.CoreColdState](coldVa, 1)[0].ttyRxHead = u32(0)
    arch.virtSliceMut[cold.CoreColdState](coldVa, 1)[0].ttyRxTail = u32(0)
    arch.virtSliceMut[cold.CoreColdState](coldVa, 1)[0].ttyLineCount = u32(0)
    for i in 0..300 {
        sched.injectTtyByte(core0, pm, byte('a'))
    }
    if (arch.virtSliceMut[cold.CoreColdState](coldVa, 1)[0].ttyRxTail -% arch.virtSliceMut[cold.CoreColdState](coldVa, 1)[0].ttyRxHead) != 255 { return 1725 }
    sched.injectTtyByte(core0, pm, byte(0x7f))
    if (arch.virtSliceMut[cold.CoreColdState](coldVa, 1)[0].ttyRxTail -% arch.virtSliceMut[cold.CoreColdState](coldVa, 1)[0].ttyRxHead) != 254 { return 1726 }
    arch.virtSliceMut[cold.CoreColdState](coldVa, 1)[0].ttyRxHead = u32(0)
    arch.virtSliceMut[cold.CoreColdState](coldVa, 1)[0].ttyRxTail = u32(0)
    arch.virtSliceMut[cold.CoreColdState](coldVa, 1)[0].ttyLineCount = u32(0)
    core0.hasSerial = true

    if fsPool.livePages() != liveBefore { return 1710 }
    return 0
}

fn runSteps1to4(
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
    pm: arch.PhysMapper,
    rep: mut &[u64]
): i32 {
    if step == 1 {
        // Stage 3: PMM + 4-level VM + real static ELF64 loader
        cold.bindPipeQueues(core0)
        cold.bindPipeQueues(core1)
        core0.coreId       = 0
        core0.hasSerial    = true
        core0.activeIdx    = 0xff
        core0.hhdmBase     = hhdmBase
        core0.tcbsPhys     = 0x0200_0000
        core0.socketsPhys  = 0x0205_8000
        core0.vfsNodesPhys = 0x0206_8000
        core0.vfs.hhdmBase  = hhdmBase
        core0.vfs.nodesPhys = core0.vfsNodesPhys
        core0.net.hhdmBase  = hhdmBase
        core0.net.socketsPhys = core0.socketsPhys
        core0.net.initSockets()
        core0.serial       = uart.Uart16550.initCom1()
        core0.serial.writeStr("[host-test] Stage 3 starting\\n")

        core1.coreId       = 1
        core1.hasSerial    = false
        core1.activeIdx    = 0xff
        core1.hhdmBase     = hhdmBase
        core1.tcbsPhys     = 0x0207_8000
        core1.socketsPhys  = 0x020d_0000
        core1.vfsNodesPhys = 0x020e_0000
        core1.vfs.hhdmBase  = hhdmBase
        core1.vfs.nodesPhys = core1.vfsNodesPhys
        core1.net.hhdmBase  = hhdmBase
        core1.net.socketsPhys = core1.socketsPhys
        core1.net.initSockets()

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
        sched.setExecPath(core0, 0, "/usr/bin/lexinit")
        if core0.tcbs()[0].execPathLen != u16(16) { return 120 }
        if !uaccess.bytesEqStr(&core0.tcbs()[0].execPath[0..16], "/usr/bin/lexinit") { return 121 }
        if core0.tcbs()[0].execPath[16] != byte(0) { return 122 }
        if core0.tcbs()[0].regs.rip != loaded.entryRip { return 114 }
        if core0.tcbs()[0].regs.rsp != loaded.initialRsp { return 115 }
        if core0.tcbs()[0].regs.cr3 != loaded.cr3 { return 116 }
        if core0.tcbs()[0].regs.rflags != 0x0202 { return 117 }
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

        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].blkQueue.initFromHandoff(p0, p1, db0Va, 0)
        core0.tcbs()[3].state = tcb.TaskState.Waiting
        core0.tcbs()[3].cont  = tcb.SyscallCont.WaitVirtioBlk{physDst: STAGE4_DATA_PHYS, len: 4096}

        let waiter = virtio_blk.IoWaiter.PosixTcb{tcbIdx: 3, byteLen: 4096, enclave: wlm.EnclaveTag.defaultInteractive()}
        if !arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].blkQueue.trySubmit4k(pm, false, 17, STAGE4_DATA_PHYS, waiter, wlm.EnclaveTag.defaultInteractive()) {
            return 203
        }
        if !arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].blkQueue.pendingDoorbell { return 204 }
        if arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].blkQueue.availIdx != 1 { return 205 }
        if arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].blkQueue.freeSlotMask != 0xffff_fffe { return 206 }

        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].blkQueue.flushDoorbellIfNeeded()
        if arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].blkQueue.pendingDoorbell { return 207 }

        rep[REPORT_VQ0_P0] = p0
        rep[REPORT_VQ0_P1] = p1
        return 0
    }

    if step == 3 {
        // Stage 4b: VirtIO-Blk completion wakes TCB 3 onto readyRing with rax == 4096
        sched.completeVirtioUsedRing(core0, r01, pm)

        if arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].blkQueue.lastUsedIdx != 1 { return 301 }
        if arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].blkQueue.freeSlotMask != 0xffff_ffff { return 302 }
        if core0.tcbs()[3].regs.rax != 4096 { return 303 }
        match core0.tcbs()[3].cont {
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
        arch.virtSliceMut[cold.CoreColdState](core1.coldVa, 1)[0].blkQueue.initFromHandoff(q1P0, q1P1, db1Va, 1)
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

        let _w0 = lexring.drainNativeSq(mut &core1.nativeRing, mut &arch.virtSliceMut[cold.CoreColdState](core1.coldVa, 1)[0].blkQueue, r10, pm, wlm.EnclaveTag.defaultInteractive())
        if ctrl[0].sqHead != 1 { return 415 }
        if arch.virtSliceMut[cold.CoreColdState](core1.coldVa, 1)[0].blkQueue.availIdx != 1 { return 416 }

        rep[REPORT_VQ1_P0]     = q1P0
        rep[REPORT_VQ1_P1]     = q1P1
        rep[REPORT_CTRL_PHYS]  = attached.ctrlPhys
        rep[REPORT_SQ_PHYS]    = attached.sqPhys
        rep[REPORT_CQ_PHYS]    = attached.cqPhys
        rep[REPORT_ARENA_PHYS] = attached.arenaPhysBase
        return 0
    }
    return -1
}

fn runSteps5to6(
    step: u32,
    core0: mut &tcb.CoreLocal,
    core1: mut &tcb.CoreLocal,
    r01: mut &ring.SpscRing,
    r10: mut &ring.SpscRing,
    hhdmBase: u64,
    pm: arch.PhysMapper,
    rep: mut &[u64]
): i32 {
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
    return -1
}

fn runStep6(
    core0: mut &tcb.CoreLocal,
    core1: mut &tcb.CoreLocal,
    r01: mut &ring.SpscRing,
    r10: mut &ring.SpscRing,
    hhdmBase: u64,
    pm: arch.PhysMapper,
    rep: mut &[u64]
): i32 {
    if true {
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
        let _w1 = lexring.drainNativeSq(mut &core1.nativeRing, mut &arch.virtSliceMut[cold.CoreColdState](core1.coldVa, 1)[0].blkQueue, r10, pm, wlm.EnclaveTag.defaultInteractive())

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
        let _w2 = lexring.drainNativeSq(mut &core1.nativeRing, mut &arch.virtSliceMut[cold.CoreColdState](core1.coldVa, 1)[0].blkQueue, r10, pm, wlm.EnclaveTag.defaultInteractive())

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
            let _w3 = lexring.drainNativeSq(mut &core1.nativeRing, mut &arch.virtSliceMut[cold.CoreColdState](core1.coldVa, 1)[0].blkQueue, r10, pm, wlm.EnclaveTag.defaultInteractive())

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
        let _w4 = lexring.drainNativeSq(mut &core1.nativeRing, mut &arch.virtSliceMut[cold.CoreColdState](core1.coldVa, 1)[0].blkQueue, r10, pm, wlm.EnclaveTag.defaultInteractive())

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
        let _w5 = lexring.drainNativeSq(mut &core1.nativeRing, mut &arch.virtSliceMut[cold.CoreColdState](core1.coldVa, 1)[0].blkQueue, r10, pm, wlm.EnclaveTag.defaultInteractive())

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
        let _w6 = lexring.drainNativeSq(mut &core1.nativeRing, mut &arch.virtSliceMut[cold.CoreColdState](core1.coldVa, 1)[0].blkQueue, r10, pm, wlm.EnclaveTag.defaultInteractive())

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

        // 6f. Stale generation EOF must NOT close a reused pipe slot
        let staleGen = core0.pipes[0].generation
        let newGen = staleGen +% 1
        core0.pipes[0].generation = newGen
        core0.pipes[0].writeEndClosed = false
        match core0.pipes[0].onRemoteCloseWriteGen(staleGen) {
            Some(_) { return 650 }
            None    {}
        }
        if core0.pipes[0].writeEndClosed { return 651 }
        match core0.pipes[0].onRemoteCloseWriteGen(newGen) {
            Some(_) { return 652 }
            None    {}
        }
        if !core0.pipes[0].writeEndClosed { return 653 }

        rep[REPORT_STAGE_DONE] = 6
        return 0
    }
    return -1
}

fn runSteps7to8(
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
    pm: arch.PhysMapper,
    rep: mut &[u64]
): i32 {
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
    return -1
}

fn runSteps9to16(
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
    pm: arch.PhysMapper,
    rep: mut &[u64]
): i32 {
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
        if !core0.vfs.nodes()[motdIdx].isInitrd { return 909 }
        if core0.vfs.nodes()[motdIdx].dataAddr != tarVaddr + 512 { return 910 }
        if core0.vfs.nodes()[motdIdx].size != 12 { return 911 }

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
        if core0.vfs.nodes()[fIdx].size != 5128 { return 920 }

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
        // Phase B (B1): VirtIO 8-slot headroom & Tiered WLM rings + 32ms starvation floor
        // 1. VirtIO-Blk 8-slot DMA headroom reservation
        let hqP0 = match core1.pool.allocZeroed(pm) { Some(p) { p } None { return 1102 } }
        let hqP1 = match core1.pool.allocZeroed(pm) { Some(p) { p } None { return 1103 } }
        initQueueDescriptors(pm, hqP0)
        arch.virtSliceMut[cold.CoreColdState](core1.coldVa, 1)[0].blkQueue.initFromHandoff(hqP0, hqP1, db1Va, 1)
        let batchEnc = wlm.EnclaveTag{qosClass: wlm.QOS_BATCH_BG, flags: 0, deadlineTicks: 0}
        let slaEnc   = wlm.EnclaveTag{qosClass: wlm.QOS_LATENCY_SLA, flags: 0, deadlineTicks: 5}

        for k in 0..24 {
            let w = virtio_blk.IoWaiter.PosixTcb{tcbIdx: u16(k), byteLen: 4096, enclave: batchEnc}
            if !arch.virtSliceMut[cold.CoreColdState](core1.coldVa, 1)[0].blkQueue.trySubmit4k(pm, true, u64(k * 8), STAGE4_DATA_PHYS, w, batchEnc) {
                return 1104
            }
        }
        if arch.virtSliceMut[cold.CoreColdState](core1.coldVa, 1)[0].blkQueue.batchDeferredCount != 0 { return 1105 }
        // 25th QOS_BATCH_BG request must be deferred to preserve 8 headroom slots
        let w25 = virtio_blk.IoWaiter.PosixTcb{tcbIdx: 24, byteLen: 4096, enclave: batchEnc}
        if arch.virtSliceMut[cold.CoreColdState](core1.coldVa, 1)[0].blkQueue.trySubmit4k(pm, true, 192, STAGE4_DATA_PHYS, w25, batchEnc) {
            return 1106
        }
        if arch.virtSliceMut[cold.CoreColdState](core1.coldVa, 1)[0].blkQueue.batchDeferredCount != 1 { return 1107 }

        // 8 QOS_LATENCY_SLA requests must succeed into the 8 reserved slots (24..31)
        for k in 0..8 {
            let ws = virtio_blk.IoWaiter.PosixTcb{tcbIdx: u16(24 + k), byteLen: 4096, enclave: slaEnc}
            if !arch.virtSliceMut[cold.CoreColdState](core1.coldVa, 1)[0].blkQueue.trySubmit4k(pm, false, u64((24 + k) * 8), STAGE4_DATA_PHYS, ws, slaEnc) {
                return 1108
            }
        }
        if arch.virtSliceMut[cold.CoreColdState](core1.coldVa, 1)[0].blkQueue.freeSlotMask != 0 { return 1109 }
        // 9th QOS_LATENCY_SLA fails because all 32 slots are genuinely full
        let ws9 = virtio_blk.IoWaiter.PosixTcb{tcbIdx: 32, byteLen: 4096, enclave: slaEnc}
        if arch.virtSliceMut[cold.CoreColdState](core1.coldVa, 1)[0].blkQueue.trySubmit4k(pm, false, 256, STAGE4_DATA_PHYS, ws9, slaEnc) {
            return 1110
        }

        // 3. Per-core EEVDF scheduler ordering + zero batch starvation + CRITICAL_SYS priority
        while true {
            match core0.popReady() { Some(_) {} None { break } }
        }
        core0.ticks = 10
        core0.lastBatchRunTick = 10
        core0.eevdfVclock = 0
        core0.eevdfResetSlot(10)
        core0.eevdfResetSlot(11)
        core0.eevdfResetSlot(12)
        core0.eevdfResetSlot(13)
        core0.tcbs()[10].state = tcb.TaskState.Free
        core0.tcbs()[11].state = tcb.TaskState.Free
        core0.tcbs()[12].state = tcb.TaskState.Free
        core0.tcbs()[13].state = tcb.TaskState.Free
        core0.tcbs()[10].niceVal = i32(0)
        core0.tcbs()[11].niceVal = i32(0)
        core0.tcbs()[12].niceVal = i32(0)
        core0.tcbs()[13].niceVal = i32(0)
        core0.tcbs()[10].enclave = batchEnc
        core0.tcbs()[11].enclave = wlm.EnclaveTag.defaultInteractive()
        core0.tcbs()[12].enclave = slaEnc
        core0.tcbs()[13].enclave = wlm.EnclaveTag.criticalSys()

        core0.enqueueReady(10)
        core0.enqueueReady(11)
        core0.enqueueReady(12)
        core0.enqueueReady(13)

        // Strict QoS virtual-deadline order: CRITICAL_SYS (13) -> LATENCY_SLA (12) -> INTERACTIVE (11) -> BATCH_BG (10)
        match core0.popReady() { Some(s) { if s != 13 { return 1111 } } None { return 1112 } }
        match core0.popReady() { Some(s) { if s != 12 { return 1113 } } None { return 1114 } }
        match core0.popReady() { Some(s) { if s != 11 { return 1115 } } None { return 1116 } }
        match core0.popReady() { Some(s) { if s != 10 { return 1117 } } None { return 1118 } }
        match core0.popReady() { Some(_) { return 1119 } None {} }

        // Zero starvation check: interactive (w=1024, slice=4) vs batch (w=128, slice=8)
        core0.eevdfResetSlot(10)
        core0.eevdfResetSlot(11)
        core0.tcbs()[10].state = tcb.TaskState.Free
        core0.tcbs()[11].state = tcb.TaskState.Free
        core0.enqueueReady(10)
        core0.enqueueReady(11)
        var b1Inter = 0
        var b1Batch = 0
        for tk in 0..36 {
            core0.ticks = u64(11 + tk)
            match core0.popReady() {
                Some(s) {
                    if s == 11 { b1Inter += 1 }
                    else if s == 10 { b1Batch += 1 }
                    else { return 1120 }
                    core0.eevdfAccountTick(u16(s), 1)
                    core0.enqueueReady(s)
                }
                None { return 1121 }
            }
        }
        while true { match core0.popReady() { Some(_) {} None { break } } }
        if b1Batch == 0 || b1Inter <= b1Batch * 4 { return 1122 }

        // QOS_LATENCY_SLA always beats QOS_BATCH_BG on fresh wakeup
        core0.eevdfResetSlot(10)
        core0.eevdfResetSlot(12)
        core0.tcbs()[10].state = tcb.TaskState.Free
        core0.tcbs()[12].state = tcb.TaskState.Free
        core0.enqueueReady(10)
        core0.enqueueReady(12)
        core0.ticks = 100
        match core0.popReady() { Some(s) { if s != 12 { return 1127 } } None { return 1128 } }
        match core0.popReady() { Some(s) { if s != 10 { return 1129 } } None { return 1130 } }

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

    if step == 14 {
        // Phase 20: CorePs2 raw byte ring (push/pop/wrap/overflow) & CoreFb.glyphRow
        var ps2r = tcb.CorePs2{head: 0, tail: 0, mouseHasWheel: 1, pad: [0; 7], buf: [0; 128]}
        if ps2.hasData(&ps2r) { return 1401 }
        ps2.pushPair(mut &ps2r, ps2.PS2_SRC_KBD, 0x1e)
        ps2.pushPair(mut &ps2r, ps2.PS2_SRC_MOUSE4, 0x08)
        if !ps2.hasData(&ps2r) { return 1402 }
        var s0: byte = 0
        var b0: byte = 0
        if !ps2.popPair(mut &ps2r, mut &s0, mut &b0) || s0 != ps2.PS2_SRC_KBD || b0 != 0x1e { return 1403 }
        if !ps2.popPair(mut &ps2r, mut &s0, mut &b0) || s0 != ps2.PS2_SRC_MOUSE4 || b0 != 0x08 { return 1404 }
        if ps2.hasData(&ps2r) || ps2.popPair(mut &ps2r, mut &s0, mut &b0) { return 1405 }
        // Fill past 64-pair capacity and verify wraparound & drop-on-full
        for i in 0..70 {
            ps2.pushPair(mut &ps2r, byte(i & 1), byte(i))
        }
        for i in 0..64 {
            if !ps2.popPair(mut &ps2r, mut &s0, mut &b0) || s0 != byte(i & 1) || b0 != byte(i) { return 1406 }
        }
        if ps2.hasData(&ps2r) { return 1407 }

        var fbInst = arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].fb
        if fb.glyphRow(byte(' '), 0) != 0x00 { return 1420 }
        if fb.glyphRow(byte('A'), 0) != 0x18 { return 1421 }
        if fb.glyphRow(byte('A'), 4) != 0x7e { return 1422 }
        if fb.glyphRow(byte('0'), 0) != 0x3c { return 1423 }
        if fb.glyphRow(byte('#'), 2) != 0x7f { return 1424 }

        // Render a string into a 32x20x32 synthetic framebuffer (2560 B <= 1 page) and verify pixels + /proc/fb
        var fbPhys: u64 = 0
        match core0.pool.allocZeroed(pm) {
            Some(p) { fbPhys = p }
            None { return 1424 }
        }
        let fbVa = pm.hhdmBase + fbPhys
        fb.initRaw(mut &fbInst, fbVa, 32, 20, 32 * 4, 32)
        if !fbInst.ready || fbInst.cols != 4 || fbInst.rows != 2 {
            core0.pool.freeFrame(pm, fbPhys)
            return 1425
        }
        fb.writeStr(mut &fbInst, "A\\n")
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
        let slen = fb.formatStatus(&fbInst, mut &sbuf)
        core0.pool.freeFrame(pm, fbPhys)
        if slen != 81 ||
           !uaccess.bytesEqStr(&sbuf[0..56], "width=32 height=20 bpp=32 pitch=128 r=16 g=8 b=0 smem=0x") ||
           !uaccess.bytesEqStr(&sbuf[73..81], "chars=1\\n") {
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
        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.initEmpty()
        let vRoot = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 1512 } }
        let dFrame = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 1513 } }
        if !iom.mapSlptPage(mut &core0.pool, pm, vRoot, 0x1000_0000, dFrame, true) { return 1514 }
        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.devs[0].inUse = true
        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.devs[0].ownerTcbIdx = byte(3)
        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.devs[0].dmaIovaBase = u64(0x1000_0000)
        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.devs[0].dmaPages = u16(1)
        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.devs[0].slptRootPhys = vRoot
        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.devs[0].dmaFramePhys[0] = dFrame
        vfio.revokeDmaFrameIfOwned(mut &arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio, mut &iom, pm, 3, dFrame)
        if arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.devs[0].dmaFramePhys[0] != 0 { return 1515 }
        if iom.unmapSlptPage(pm, vRoot, 0x1000_0000) { return 1516 }
        iom.freeSlptTables(mut &core0.pool, pm, vRoot)
        core0.pool.freeFrame(pm, dFrame)
        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.initEmpty()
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
        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.initEmpty()
        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.cpuCount = byte(2)
        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.devs[0].inUse = true
        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.devs[0].ownerTcbIdx = byte(0)
        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.devs[0].generation = u16(1)
        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.devs[0].hasMsix = true
        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.devs[0].msixCapOff = byte(0x50)
        let badRes = arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.bindIrq(mut &core0.pool, pm, mut &ac, KERNEL_CR3_PHYS, pm.hhdmBase, 0, 0x0001_0000, (u64(2) << 16), 0x1234)
        arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].vfio.initEmpty()
        if badRes != -22 { return 1605 }
        return 0
    }
    return -1
}

fn bspMain(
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
    if step <= 4 {
        return runSteps1to4(step, core0, core1, r01, r10, hhdmBase, elfVaddr, elfSize, db0Va, db1Va, pm, rep)
    }
    if step == 5 {
        return runSteps5to6(step, core0, core1, r01, r10, hhdmBase, pm, rep)
    }
    if step == 6 {
        return runStep6(core0, core1, r01, r10, hhdmBase, pm, rep)
    }
    if step <= 8 {
        return runSteps7to8(step, core0, core1, r01, r10, hhdmBase, elfVaddr, elfSize, db0Va, db1Va, pm, rep)
    }
    if step <= 16 {
        return runSteps9to16(step, core0, core1, r01, r10, hhdmBase, elfVaddr, elfSize, db0Va, db1Va, pm, rep)
    }

    if step == 17 { return runStep17Impl(core0, pm) }

    if step == 18 { return runStep18(core0, pm) }

    if step == 19 { return runStep19Impl(core0, pm, rep) }

    if step == 20 { return runStep20(core0, mut &r01) }

    if step == 21 { return runStep21(core0, pm, KERNEL_CR3_PHYS) }
    if step == 22 { return runStep22(core0, pm, KERNEL_CR3_PHYS) }
    if step == 23 { return runStep23(core0, pm, KERNEL_CR3_PHYS) }
    if step == 24 { return runStep24(core0, pm) }
    if step == 25 { return runStep25(core0, pm) }
    if step == 26 { return runStep26(core0, pm, mut &r01) }
    if step == 27 { return runStep27(core0, pm) }
    if step == 28 { return runStep28(core0, r01, r10, pm) }
    if step == 29 { return runStep29(core0, pm) }
    if step == 30 { return runStep30(core0, r01, r10, pm) }
    if step == 31 { return runStep31(core0, pm) }
    if step == 32 { return runStep32(core0, pm) }
    if step == 33 { return runStep33(core0, pm) }
    if step == 34 { return runStep34(core0, pm) }
    if step == 35 { return runStep35(core0, pm) }
    if step == 36 { return runStep36(core0, core1, pm, rep) }
    if step == 37 { return runStep37(core0, pm) }
    if step == 38 { return runStep38(core0, pm) }
    if step == 39 { return runStep39(core0, pm) }
    if step == 40 { return runStep40(core0, pm) }
    if step == 41 { return runStep41(core0, r01, pm) }
    if step == 42 { return runStep42(core0, r01, pm) }

    return 999
}

fn runStep19Impl(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper, rep: mut &[u64]): i32 {
    if true {
        core0.cpuCount = 2
        core0.ticks = 5230
        core0.busyTicks = 1200
        core0.idleTicks = 3800
        core0.idleWakeups = 450
        core0.syscallsHandled = 300
        core0.timerPreempts = 120
        core0.kernelVersion = 1
        core0.hotswapCount = 0
        core0.schemaVersion = 3
        core0.eevdfTierReady[0] = 1
        core0.eevdfTierReady[1] = 2
        core0.eevdfTierReady[2] = 3
        core0.eevdfPicks = 0
        core0.eevdfPreempts = 0
        core0.eevdfVclock = 0
        core0.eevdfResetSlot(0)
        core0.eevdfResetSlot(1)
        core0.nextPid = 4
        core0.dynArenaBase = 0
        for t in 0..tcb.MAX_TCBS {
            core0.tcbs()[t].state = tcb.TaskState.Free
            core0.tcbs()[t].id = u16(0)
        }
        core0.tcbs()[0].state = tcb.TaskState.Running
        core0.tcbs()[0].id = u16(1)
        core0.tcbs()[0].tgid = u16(1)
        core0.tcbs()[0].pgid = u16(1)
        core0.tcbs()[0].parentIdx = byte(0xff)
        core0.tcbs()[0].generation = u16(1)
        core0.tcbs()[0].utimeTicks = u32(250)
        core0.tcbs()[0].mm.brkBase = u64(0x400000)
        core0.tcbs()[0].mm.brkCurrent = u64(0x410000)
        core0.tcbs()[0].enclave = wlm.EnclaveTag.defaultInteractive()
        core0.tcbs()[0].niceVal = i32(0)
        core0.tcbs()[0].ioprioVal = u16(0)
        core0.tcbs()[0].caps = u64(0x1234)
        core0.tcbs()[0].execPathLen = u16(9)
        copyLit(mut &core0.tcbs()[0].execPath, 0, "/bin/init")

        core0.tcbs()[1].state = tcb.TaskState.Waiting
        core0.tcbs()[1].id = u16(2)
        core0.tcbs()[1].tgid = u16(2)
        core0.tcbs()[1].pgid = u16(2)
        core0.tcbs()[1].parentIdx = byte(0)
        core0.tcbs()[1].generation = u16(2)
        core0.tcbs()[1].utimeTicks = u32(140)
        core0.tcbs()[1].mm.brkBase = u64(0x500000)
        core0.tcbs()[1].mm.brkCurrent = u64(0x520000)
        core0.tcbs()[1].enclave = wlm.EnclaveTag{qosClass: wlm.QOS_LATENCY_SLA, flags: 0, deadlineTicks: 5}
        core0.tcbs()[1].niceVal = i32(0)
        core0.tcbs()[1].ioprioVal = u16(0)
        core0.tcbs()[1].execPathLen = u16(9)
        copyLit(mut &core0.tcbs()[1].execPath, 0, "/bin/htop")

        // Verify lookupPath & expandSelfPath
        let mRoot = procfs.lookupPath(core0, 0, "/proc".bytes())
        if mRoot.kind != procfs.PROC_MATCH_ROOT { return 1901 }
        let mStat = procfs.lookupPath(core0, 0, "/proc/stat".bytes())
        if mStat.kind != procfs.PROC_MATCH_G_FILE || mStat.subkind != procfs.PROC_G_STAT { return 1902 }
        let mPidDir = procfs.lookupPath(core0, 0, "/proc/2".bytes())
        if mPidDir.kind != procfs.PROC_MATCH_PID_DIR || mPidDir.pid != 2 { return 1903 }
        let mPidStat = procfs.lookupPath(core0, 0, "/proc/2/stat".bytes())
        if mPidStat.kind != procfs.PROC_MATCH_P_FILE || mPidStat.subkind != procfs.PROC_P_STAT { return 1904 }
        let mPidEnc = procfs.lookupPath(core0, 0, "/proc/1/enclave".bytes())
        if mPidEnc.kind != procfs.PROC_MATCH_P_FILE || mPidEnc.subkind != procfs.PROC_P_ENCLAVE { return 1912 }
        let mDead = procfs.lookupPath(core0, 0, "/proc/99/stat".bytes())
        if mDead.kind != procfs.PROC_MATCH_NONE { return 1905 }
        var exp: [64]byte = [0; 64]
        let elen = procfs.expandSelfPath(2, "/proc/self/status".bytes(), mut &exp, true)
        if elen != 14 || !uaccess.bytesEqStr(&exp[0..elen], "/proc/2/status") { return 1906 }
        let elen2 = procfs.expandSelfPath(1, "/proc/self/enclave".bytes(), mut &exp, true)
        if elen2 != 15 || !uaccess.bytesEqStr(&exp[0..elen2], "/proc/1/enclave") { return 1913 }

        // Verify getdents on /proc and /proc/2 (zero-leak)
        let baseline = core0.pool.livePages()
        let dirCr3 = match vm.newUserPml4(mut &core0.pool, pm, KERNEL_CR3_PHYS) {
            Ok(c) { c } Err(_) { return 1908 }
        }
        let dirPhys = match core0.pool.allocZeroed(pm) {
            Some(p) { p } None { return 1908 }
        }
        match vm.mapUserPage(mut &core0.pool, pm, dirCr3, 0x400000, dirPhys, vm.PTE_WRITABLE | vm.PTE_NX) {
            Ok(_) {} Err(_) { return 1908 }
        }
        core0.tcbs()[0].regs.cr3 = dirCr3
        core0.tcbs()[0].fds[5] = tcb.makeSynthFd(0, tcb.SYNTH_PROC_DIR_BASE)
        let dRootLen = procfs.getdents(core0, pm, 0, 5, 0x400000, 4096)
        if dRootLen == 0 || dRootLen > 4096 { return 1909 }
        let dRootSlice = pm.sliceMut[byte](dirPhys, 4096)
        // Copy /proc dirents to STAGE4_DATA_PHYS + 13824 for C inspection
        let out = pm.sliceMut[byte](STAGE4_DATA_PHYS, 18432)
        for i in 0..18432 { out[i] = 0 }
        for i in 0..int(dRootLen) { out[13824 + i] = dRootSlice[i] }
        core0.tcbs()[0].fds[5] = tcb.makeSynthFd(0, tcb.SYNTH_PROC_DIR_BASE | 2)
        let dPidLen = procfs.getdents(core0, pm, 0, 5, 0x400000, 4096)
        if dPidLen == 0 || dPidLen > 1024 { return 1910 }
        for i in 0..int(dPidLen) { out[15360 + i] = dRootSlice[i] }
        vm.freeUserAddressSpace(mut &core0.pool, pm, dirCr3)
        if core0.pool.livePages() != baseline { return 1911 }

        // Write formatted files into STAGE4_DATA_PHYS + k*1536 for C verification
        let l0 = procfs.formatFile(core0, procfs.PROC_G_STAT, 0, mut &out[0..1536])
        let l1 = procfs.formatFile(core0, procfs.PROC_G_MEMINFO, 0, mut &out[1536..3072])
        let l2 = procfs.formatFile(core0, procfs.PROC_G_UPTIME, 0, mut &out[3072..4608])
        let l3 = procfs.formatFile(core0, procfs.PROC_G_LOADAVG, 0, mut &out[4608..6144])
        let l4 = procfs.formatFile(core0, procfs.PROC_G_LEXKERNEL, 0, mut &out[6144..7680])
        let l5 = procfs.formatFile(core0, procfs.PROC_P_STAT, 2, mut &out[7680..9216])
        let l6 = procfs.formatFile(core0, procfs.PROC_P_STATUS, 2, mut &out[9216..10752])
        let l7 = procfs.formatFile(core0, procfs.PROC_P_STATM, 2, mut &out[10752..12288])
        let l8 = procfs.formatFile(core0, procfs.PROC_P_CMDLINE, 2, mut &out[12288..13824])
        let l9 = procfs.formatFile(core0, procfs.PROC_P_ENCLAVE, 1, mut &out[16384..17920])
        core0.eevdfTierReady[0] = 0; core0.eevdfTierReady[1] = 0; core0.eevdfTierReady[2] = 0
        if l0 <= 0 || l1 <= 0 || l2 <= 0 || l3 <= 0 || l4 <= 0 || l5 <= 0 || l6 <= 0 || l7 <= 0 || l8 <= 0 || l9 <= 0 {
            return 1907
        }
        return 0
    }
    return 0
}

fn runStep18(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    let baseline = core0.pool.livePages()
    var iom = iommu.CoreIommu.empty()
    iom.kind = iommu.IOMMU_AMDVI
    iom.aw   = 2
    let root  = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 1801 } }
    let leaf0 = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 1802 } }
    let leaf1 = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 1803 } }
    let testIova: u64 = 0x1000_0000
    if !iom.mapSlptPage(mut &core0.pool, pm, root, testIova, leaf0, true) { return 1804 }
    if !iom.mapSlptPage(mut &core0.pool, pm, root, testIova + 0x1000, leaf1, false) { return 1805 }

    let irIwMask: u64 = 0x6000_0000_0000_0000
    let irOnly: u64   = 0x2000_0000_0000_0000
    let addrMask: u64 = 0x000f_ffff_ffff_f000
    let l4 = pm.sliceMut[u64](root, 512)
    let e4 = l4[int((testIova >> 39) & 511)]
    if (e4 & 1) == 0 || ((e4 >> 9) & 7) != 3 || (e4 & irIwMask) != irIwMask { return 1806 }
    let l3 = pm.sliceMut[u64](e4 & addrMask, 512)
    let e3 = l3[int((testIova >> 30) & 511)]
    if (e3 & 1) == 0 || ((e3 >> 9) & 7) != 2 || (e3 & irIwMask) != irIwMask { return 1807 }
    let l2 = pm.sliceMut[u64](e3 & addrMask, 512)
    let e2 = l2[int((testIova >> 21) & 511)]
    if (e2 & 1) == 0 || ((e2 >> 9) & 7) != 1 || (e2 & irIwMask) != irIwMask { return 1808 }
    let l1 = pm.sliceMut[u64](e2 & addrMask, 512)
    let e1w = l1[int((testIova >> 12) & 511)]
    let e1r = l1[int(((testIova + 0x1000) >> 12) & 511)]
    if (e1w & 1) == 0 || ((e1w >> 9) & 7) != 0 || (e1w & irIwMask) != irIwMask || (e1w & addrMask) != leaf0 { return 1809 }
    if (e1r & 1) == 0 || ((e1r >> 9) & 7) != 0 || (e1r & irIwMask) != irOnly   || (e1r & addrMask) != leaf1 { return 1810 }

    if !iom.unmapSlptPage(pm, root, testIova + 0x1000) { return 1811 }
    if iom.unmapSlptPage(pm, root, testIova + 0x1000) { return 1812 }
    iom.freeSlptTables(mut &core0.pool, pm, root)
    core0.pool.freeFrame(pm, leaf0)
    core0.pool.freeFrame(pm, leaf1)
    if core0.pool.livePages() != baseline { return 1813 }
    return 0
}

fn runStep20(core0: mut &tcb.CoreLocal, r01: mut &ring.SpscRing): i32 {
    let mp = arch.virtSliceMut[tcb.CorePeerTable](core0.peerTableVa, 1)
    let savedSleep = r01.consumerSleeping
    let savedApic = r01.consumerApicId
    let savedWakePtr = r01.consumerWakeSeqPtr
    let savedPb = r01.pendingBytePtr
    while true {
        match r01.tryPop() {
            Some(_) {}
            None { break }
        }
    }
    mp[0].wakeSeq = 7
    r01.consumerSleeping = ring.SLEEP_MWAIT
    r01.consumerApicId = 0x100 | 1
    r01.consumerWakeSeqPtr = arch.addrOf[u32](&mp[0].wakeSeq)
    r01.pendingBytePtr = 0
    if !r01.tryPush(ring.KernelMsg.tlbAck(1, 0x1234)) { return 2001 }
    if r01.consumerSleeping != ring.SLEEP_AWAKE { return 2002 }
    if mp[0].wakeSeq != 8 { return 2003 }
    if ring.SLEEP_AWAKE != 0 || ring.SLEEP_HLT != 1 || ring.SLEEP_MWAIT != 2 || ring.SLEEP_MWAIT_RING != 3 { return 2004 }
    while true {
        match r01.tryPop() {
            Some(_) {}
            None { break }
        }
    }
    mp[0].wakeSeq = 11
    r01.consumerSleeping = ring.SLEEP_MWAIT_RING
    r01.consumerApicId = 0x100 | 1
    r01.consumerWakeSeqPtr = arch.addrOf[u32](&mp[0].wakeSeq)
    r01.pendingBytePtr = 0
    if !r01.tryPush(ring.KernelMsg.tlbAck(1, 0x2345)) { return 2011 }
    if r01.consumerSleeping != ring.SLEEP_AWAKE { return 2012 }
    if mp[0].wakeSeq != 11 { return 2013 }
    match r01.tryPop() {
        Some(m) {
            if ring.getU64LE(&m.payload, 0) != 0x2345 { return 2014 }
        }
        None { return 2015 }
    }
    r01.consumerSleeping = savedSleep
    r01.consumerApicId = savedApic
    r01.consumerWakeSeqPtr = savedWakePtr
    r01.pendingBytePtr = savedPb
    r01.consumerSleeping = 1
    r01.consumerApicId = 0
    if r01.consumerSleeping != 1 { return 2005 }
    r01.pushSpin(ring.KernelMsg.tlbAck(1, 0x5678), byte(0), u32(0))
    match r01.tryPop() {
        Some(m) {
            if ring.getU64LE(&m.payload, 0) != 0x5678 { return 2006 }
        }
        None { return 2007 }
    }
    if arch.WAIT_PAUSE != byte(0) || arch.WAIT_MWAITX != byte(1) || arch.WAIT_UMWAIT != byte(2) { return 2008 }
    let savedTscPerUs = core0.tscPerUs
    core0.tscPerUs = u64(3800)
    if core0.ringWaitCycles() != u32(38000) { return 2009 }
    core0.tscPerUs = u64(0)
    if core0.ringWaitCycles() != u32(500) { return 2010 }
    core0.tscPerUs = savedTscPerUs
    let savedPollScale = core0.idlePollScale
    let savedPollDyn = core0.dynArenaBase
    let savedPollCpus = core0.cpuCount
    let savedPollAct = core0.activeTaskCount
    core0.dynArenaBase = 0
    core0.cpuCount = byte(2)
    core0.activeTaskCount = u32(0)
    core0.idlePollScale = u16(256)
    if sched.idlePollMaxSpins(core0, u32(2400)) != u32(2400) { return 2016 }
    core0.idlePollScale = u16(128)
    if sched.idlePollMaxSpins(core0, u32(2400)) != u32(1200) { return 2017 }
    core0.idlePollScale = u16(32)
    if sched.idlePollMaxSpins(core0, u32(600)) != u32(150) { return 2018 }
    core0.idlePollScale = u16(256)
    core0.activeTaskCount = u32(5)
    if sched.idlePollMaxSpins(core0, u32(2400)) != u32(300) { return 2019 }
    core0.activeTaskCount = u32(0)
    core0.idlePollScale = u16(32)
    sched.idlePollNoteResult(core0, false)
    if core0.idlePollScale != u16(32) { return 2020 }
    sched.idlePollNoteResult(core0, true)
    if core0.idlePollScale != u16(64) { return 2021 }
    sched.idlePollNoteResult(core0, true)
    if core0.idlePollScale != u16(128) { return 2022 }
    let savedMisses = core0.serviceCorePollMisses
    sched.idlePollNoteResult(core0, true)
    sched.idlePollNoteResult(core0, true)
    if core0.idlePollScale != u16(256) { return 2023 }
    if core0.serviceCorePollMisses != savedMisses { return 2024 }
    core0.idlePollScale = savedPollScale
    core0.dynArenaBase = savedPollDyn
    core0.cpuCount = savedPollCpus
    core0.activeTaskCount = savedPollAct
    var dsdt: [64]byte = [0; 64]
    dsdt[36] = 0x08; dsdt[37] = 0x5c
    dsdt[38] = 0x5f; dsdt[39] = 0x53; dsdt[40] = 0x35; dsdt[41] = 0x5f
    dsdt[42] = 0x12; dsdt[43] = 0x06; dsdt[44] = 0x04
    dsdt[45] = 0x0a; dsdt[46] = 0x05; dsdt[47] = 0x00; dsdt[48] = 0x00; dsdt[49] = 0x00
    var ac = acpi.AcpiInfo.empty()
    acpi.scanDsdtS5(mut &ac, &dsdt)
    if !ac.s5Valid || ac.s5SlpTypA != 5 || ac.s5SlpTypB != 0 { return 2002 }
    return 0
}

fn runStep21(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper, kernelCr3Phys: u64): i32 {
    // H1A Host: 100 consecutive Order-9 (2 MiB) alloc/free cycles + mixed splits/coalescing + hugepage COW
    var bPool = pmm.FramePool.init(core0.pool.bumpNext, core0.pool.bumpEnd)
    bPool.enableCow(pm)
    if bPool.refBase == 0 || bPool.refCountCap == 0 { return 2101 }
    let baseLive = bPool.livePages()
    if baseLive != 0 { return 2102 }

    let first2M = match bPool.allocOrderZeroed(pm, 9) { Some(p) { p } None { return 2103 } }
    if (first2M & (vm.HUGE_PAGE_SIZE - 1)) != 0 { return 2104 }
    if bPool.livePages() != 512 { return 2105 }
    let bumpAfterFirst = bPool.bumpNext
    bPool.freeOrder(pm, first2M, 9)
    if bPool.livePages() != 0 { return 2106 }

    for _c in 0..100 {
        let p2m = match bPool.allocOrderZeroed(pm, 9) { Some(p) { p } None { return 2107 } }
        if p2m != first2M || bPool.bumpNext != bumpAfterFirst { return 2108 }
        let w2m = pm.sliceMut[u64](p2m, 512)
        if w2m[0] != 0 || w2m[511] != 0 { return 2109 }
        w2m[0] = 0x1234_5678_9abc_def0
        bPool.freeOrder(pm, p2m, 9)
        if bPool.livePages() != 0 { return 2110 }
    }

    // Mixed Order-9 split -> Order-4 + Order-1 + Order-0, then free all & verify coalescing back to Order-9
    let blk9 = match bPool.allocOrderZeroed(pm, 9) { Some(p) { p } None { return 2111 } }
    bPool.freeOrder(pm, blk9, 9)
    let o4 = match bPool.allocOrderZeroed(pm, 4) { Some(p) { p } None { return 2112 } }
    let o1 = match bPool.allocOrderZeroed(pm, 1) { Some(p) { p } None { return 2113 } }
    let o0a = match bPool.allocZeroed(pm) { Some(p) { p } None { return 2114 } }
    let o0b = match bPool.allocZeroed(pm) { Some(p) { p } None { return 2115 } }
    if bPool.livePages() != (16 + 2 + 1 + 1) { return 2116 }
    bPool.freeFrame(pm, o0a)
    bPool.freeOrder(pm, o1, 1)
    bPool.freeFrame(pm, o0b)
    bPool.freeOrder(pm, o4, 4)
    if bPool.livePages() != 0 || bPool.freeHeads[9] == 0 { return 2117 }

    // mapUserHugePage2M + cloneUserAddressSpace (COW) + resolveCowPage + freeUserAddressSpace zero-leak
    let hCr3 = match vm.newUserPml4(mut &bPool, pm, kernelCr3Phys) { Ok(c) { c } Err(_) { return 2118 } }
    let hPhys = match bPool.allocOrderZeroed(pm, 9) { Some(p) { p } None { return 2119 } }
    let hw = pm.sliceMut[u64](hPhys, 512)
    hw[0] = 0xcafe_babe_0000_0042
    let _hm = match vm.mapUserHugePage2M(mut &bPool, pm, hCr3, 0x0000_2000_0020_0000, hPhys, vm.PTE_WRITABLE | vm.PTE_NX) {
        Ok(_) { true } Err(_) { return 2120 }
    }
    match vm.lookupUserPage(pm, hCr3, 0x0000_2000_0020_3000) {
        Some(p) { if p != hPhys + 0x3000 { return 2121 } }
        None { return 2122 }
    }
    let hChild = match vm.cloneUserAddressSpace(mut &bPool, pm, kernelCr3Phys, hCr3) {
        Ok(c) { c } Err(_) { return 2123 }
    }
    if bPool.getRef(pm, hPhys) != 2 { return 2124 }
    if !vm.resolveCowPage(mut &bPool, pm, hChild, 0x0000_2000_0020_3000) { return 2125 }
    if bPool.getRef(pm, hPhys) != 1 { return 2126 }
    let _fh1 = vm.freeUserAddressSpace(mut &bPool, pm, hCr3)
    let _fh2 = vm.freeUserAddressSpace(mut &bPool, pm, hChild)
    if bPool.livePages() != 0 { return 2127 }
    return 0
}

fn runStep22(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper, kernelCr3Phys: u64): i32 {
    // H1B Host: Unified 2-tier FD table (inline 0..31 -> TgidFdTable >= 32) clone/demote/free + EpollInst 256-watch zero-leak
    let baseLive = core0.pool.livePages()
    core0.tcbs()[0].fdTableL0Phys = u64(0)
    core0.tcbs()[0].fdMetaL0Phys  = u64(0)
    core0.tcbs()[1].fdTableL0Phys = u64(0)
    core0.tcbs()[1].fdMetaL0Phys  = u64(0)
    for f in 0..tcb.INLINE_FDS {
        core0.tcbs()[0].fds[f] = tcb.emptyFd()
        core0.tcbs()[1].fds[f] = tcb.emptyFd()
    }

    // 1. Inline FD (< 32) allocates 0 overflow frames
    if !core0.setFd(pm, 0, 5, tcb.makeSynthFd(0, tcb.SYNTH_DEV_NULL)) {
        return 2201
    }
    if core0.tcbs()[0].fdTableL0Phys != 0 || core0.pool.livePages() != baseLive { return 2202 }
    let _c5 = core0.setFd(pm, 0, 5, tcb.emptyFd())

    // 2. Overflow FD (>= 32) promotes directly to TgidFdTable (tL0 + mL0 + tL1[0] + mL1[0] = 4 frames)
    if !core0.setFd(pm, 0, 200, tcb.FdEntry{kind: tcb.FD_SYNTH, flags: 2, targetIdx: 77, offset: 1234}) {
        return 2203
    }
    if core0.tcbs()[0].fdTableL0Phys == 0 || core0.pool.livePages() != baseLive + 4 { return 2204 }
    let g200 = core0.getFd(pm, 0, 200)
    if g200.kind != tcb.FD_SYNTH || g200.targetIdx != 77 || g200.offset != 1234 { return 2205 }

    // 3. cloneExtraFds clones TgidFdTable + freeExtraFds frees cleanly
    if !core0.cloneExtraFds(pm, 1, 0) { return 2206 }
    if core0.tcbs()[1].fdTableL0Phys == 0 || core0.tcbs()[1].fdTableL0Phys == core0.tcbs()[0].fdTableL0Phys { return 2207 }
    if core0.pool.livePages() != baseLive + 8 { return 2208 }
    let c200 = core0.getFd(pm, 1, 200)
    if c200.kind != tcb.FD_SYNTH || c200.targetIdx != 77 || c200.offset != 1234 { return 2209 }
    core0.freeExtraFds(pm, 1)
    if core0.tcbs()[1].fdTableL0Phys != 0 || core0.pool.livePages() != baseLive + 4 { return 2210 }

    // 4. maybeFreeExtraFdsIfEmpty demotes back to inline and reclaims frames when all >= 32 FDs are cleared
    let _ = core0.setFd(pm, 0, 200, tcb.emptyFd())
    core0.maybeFreeExtraFdsIfEmpty(pm, 0)
    if core0.tcbs()[0].fdTableL0Phys != 0 || core0.pool.livePages() != baseLive { return 2211 }

    // 5. Open 200 FDs + EpollInst 256-watch frame + 180 epoll watches + closeAllFds zero-leak
    let uCr3 = match vm.newUserPml4(mut &core0.pool, pm, kernelCr3Phys) { Ok(c) { c } Err(_) { return 2212 } }
    let uPagePhys = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 2213 } }
    let _um = match vm.mapUserPage(mut &core0.pool, pm, uCr3, 0x0040_0000, uPagePhys, vm.PTE_WRITABLE | vm.PTE_NX) {
        Ok(_) { true } Err(_) { return 2214 }
    }
    core0.tcbs()[0].regs.cr3 = uCr3
    for f in 0..200 {
        let slot = fdops.allocAndSetFd(mut &core0, pm, 0, 0, tcb.makeSynthFd(0, tcb.SYNTH_DEV_NULL))
        if slot < 0 { return 2215 }
    }
    let epfd = syscall_net.sysEpollCreate(mut &core0, pm, 0, 0)
    if (epfd >> 63) != 0 || epfd != 200 { return 2216 }
    let evU8 = pm.sliceMut[byte](uPagePhys, 16)
    for w in 0..180 {
        ring.putU32LE(mut &evU8, 0, fdops.POLLIN)
        ring.putU64LE(mut &evU8, 4, u64(0x1000 + w))
        let ctlRc = syscall_net.sysEpollCtl(mut &core0, pm, 0, epfd, 1, u64(w), 0x0040_0000)
        if ctlRc != 0 { return 2217 }
    }
    // Close FD #149 -> auto-purges watch #149
    if fdops.closeFd(mut &core0, pm, 0, 149) != 0 { return 2218 }
    let eIdx = int(core0.getFd(pm, 0, int(epfd)).targetIdx)
    if core0.findEpollNodeForFd(pm, eIdx, i32(149)) >= 0 { return 2219 }

    fdops.closeAllFds(mut &core0, pm, 0)
    let _uf = vm.freeUserAddressSpace(mut &core0.pool, pm, uCr3)
    core0.tcbs()[0].regs.cr3 = u64(0)
    if core0.tcbs()[0].fdTableL0Phys != 0 || core0.epollValid(eIdx) || core0.epollWatchActive != 0 || core0.epollWatchDirPhys != 0 {
        return 2220
    }
    if core0.pool.livePages() != baseLive { return 2221 }
    return 0
}

fn runStep23(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper, kernelCr3Phys: u64): i32 {
    // G2 Host: pty.lxl slot alloc, unlock, m2s/s2m read/write, TIOCSWINSZ (SIGWINCH), Ctrl+C (SIGINT), Ctrl+D (EOF), zero-leak
    let baseLive = core0.pool.livePages()
    if core0.ptyTablePhys != 0 { return 2301 }

    let uCr3 = match vm.newUserPml4(mut &core0.pool, pm, kernelCr3Phys) { Ok(c) { c } Err(_) { return 2302 } }
    let uPagePhys = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 2303 } }
    let _um = match vm.mapUserPage(mut &core0.pool, pm, uCr3, 0x0040_0000, uPagePhys, vm.PTE_WRITABLE | vm.PTE_NX) {
        Ok(_) { true } Err(_) { return 2304 }
    }
    core0.tcbs()[0].id = u16(10); core0.tcbs()[0].pgid = u16(10); core0.tcbs()[0].regs.cr3 = uCr3; core0.tcbs()[0].state = tcb.TaskState.Running
    core0.tcbs()[1].id = u16(11); core0.tcbs()[1].pgid = u16(11); core0.tcbs()[1].regs.cr3 = uCr3; core0.tcbs()[1].state = tcb.TaskState.Ready
    core0.tcbs()[1].sigHandlers[27] = u64(0x1000)
    core0.tcbs()[1].sigHandlers[1] = u64(0x1000)
    core0.tcbs()[1].sigPending = u64(0)

    let slot = pty.openMaster(mut &core0, pm, 0)
    if slot != 0 || core0.ptyTablePhys == 0 { return 2305 }
    if pty.openSlave(mut &core0, pm, 1, 0) != -5 { return 2306 } // locked -> -EIO
    if pty.handleIoctl(mut &core0, pm, 0, 0, true, 0x4004_5431, 0) != 0 { return 2307 } // TIOCSPTLCK(0)
    if pty.openSlave(mut &core0, pm, 1, 0) != 0 { return 2308 }

    let _mfd = fdops.allocAndSetFd(mut &core0, pm, 0, 0, tcb.FdEntry{kind: tcb.FD_PTY_MASTER, flags: 2, targetIdx: 0, offset: 0})
    let _sfd = fdops.allocAndSetFd(mut &core0, pm, 1, 0, tcb.FdEntry{kind: tcb.FD_PTY_SLAVE, flags: 2, targetIdx: 0, offset: 0})

    let uBytes = pm.sliceMut[byte](uPagePhys, 256)
    // termios2 (glibc 2.42 tcsetattr) writes via TCSETS2/TCSETSW2/TCSETSF2.
    ring.putU32LE(mut &uBytes, 0, 0x0100); ring.putU32LE(mut &uBytes, 4, 0x0005)
    ring.putU32LE(mut &uBytes, 8, 0x00bf); ring.putU32LE(mut &uBytes, 12, 0x8a3b)
    if pty.handleIoctl(mut &core0, pm, 1, 0, false, 0x402c_542b, 0x0040_0000) != 0 { return 2334 }
    if pty.handleIoctl(mut &core0, pm, 1, 0, false, 0x402c_542c, 0x0040_0000) != 0 { return 2335 }
    if pty.handleIoctl(mut &core0, pm, 1, 0, false, 0x402c_542d, 0x0040_0000) != 0 { return 2336 }
    for k in 0..44 { uBytes[k] = 0 }
    if pty.handleIoctl(mut &core0, pm, 1, 0, false, 0x802c_542a, 0x0040_0000) != 0 { return 2337 }
    if ring.getU32LE(&uBytes, 12) != 0x8a3b { return 2338 }
    uBytes[0] = byte('h'); uBytes[1] = byte('i'); uBytes[2] = 10
    var wr: u32 = 0
    if pty.tryWriteUser(mut &core0, pm, 0, 0, true, 0x0040_0000, 3, mut &wr) != 3 { return 2309 }
    // Master reads echoed hi with ONLCR newline translation
    if pty.tryReadUser(mut &core0, pm, uCr3, 0, true, 0x0040_0040, 32) != 4 { return 2310 }
    if uBytes[64] != byte('h') || uBytes[65] != byte('i') || uBytes[66] != 13 || uBytes[67] != 10 { return 2311 }
    // Slave reads hi from m2s
    if pty.tryReadUser(mut &core0, pm, uCr3, 0, false, 0x0040_0080, 32) != 3 { return 2312 }
    if uBytes[128] != byte('h') || uBytes[129] != byte('i') || uBytes[130] != 10 { return 2313 }

    // Canonical erase (Backspace 0x7f): removes last buffered char and echoes BS-space-BS.
    uBytes[0] = byte('a'); uBytes[1] = byte('b'); uBytes[2] = 0x7f; uBytes[3] = 10
    wr = 0
    if pty.tryWriteUser(mut &core0, pm, 0, 0, true, 0x0040_0000, 4, mut &wr) != 4 { return 2328 }
    if pty.tryReadUser(mut &core0, pm, uCr3, 0, true, 0x0040_0040, 32) != 7 { return 2329 }
    if uBytes[64] != byte('a') || uBytes[65] != byte('b') || uBytes[66] != 8 ||
       uBytes[67] != byte(' ') || uBytes[68] != 8 || uBytes[69] != 13 || uBytes[70] != 10 { return 2331 }
    if pty.tryReadUser(mut &core0, pm, uCr3, 0, false, 0x0040_0080, 32) != 2 { return 2332 }
    if uBytes[128] != byte('a') || uBytes[129] != 10 { return 2333 }

    // Slave writes ok -> Master reads ok from s2m
    uBytes[0] = byte('o'); uBytes[1] = byte('k'); uBytes[2] = 10
    wr = 0
    if pty.tryWriteUser(mut &core0, pm, 1, 0, false, 0x0040_0000, 3, mut &wr) != 3 { return 2314 }
    if pty.tryReadUser(mut &core0, pm, uCr3, 0, true, 0x0040_00c0, 32) != 4 { return 2315 }
    if uBytes[192] != byte('o') || uBytes[193] != byte('k') || uBytes[194] != 13 || uBytes[195] != 10 { return 2316 }

    // TIOCSWINSZ -> 30x68 + SIGWINCH(28) queued on slave
    ring.putU16LE(mut &uBytes, 0, 30); ring.putU16LE(mut &uBytes, 2, 68)
    if pty.handleIoctl(mut &core0, pm, 0, 0, true, 0x5414, 0x0040_0000) != 0 { return 2317 }
    if (core0.tcbs()[1].sigPending & (u64(1) << 27)) == 0 { return 2318 }
    if pty.handleIoctl(mut &core0, pm, 1, 0, false, 0x5413, 0x0040_0010) != 0 { return 2319 }
    if uBytes[16] != 30 || uBytes[18] != 68 { return 2320 }

    // Ctrl+C (0x03) -> SIGINT(2) queued on slave + ^C echoed to master
    uBytes[0] = 0x03; wr = 0
    if pty.tryWriteUser(mut &core0, pm, 0, 0, true, 0x0040_0000, 1, mut &wr) != 1 { return 2321 }
    if (core0.tcbs()[1].sigPending & (u64(1) << 1)) == 0 { return 2322 }
    if pty.tryReadUser(mut &core0, pm, uCr3, 0, true, 0x0040_0040, 16) != 4 { return 2323 }
    if uBytes[64] != byte('^') || uBytes[65] != byte('C') || uBytes[66] != 13 || uBytes[67] != 10 { return 2324 }

    // Ctrl+D (0x04) -> slave read returns 0 (EOF)
    uBytes[0] = 0x04; wr = 0
    if pty.tryWriteUser(mut &core0, pm, 0, 0, true, 0x0040_0000, 1, mut &wr) != 1 { return 2325 }
    if pty.tryReadUser(mut &core0, pm, uCr3, 0, false, 0x0040_0080, 16) != 0 { return 2326 }

    fdops.closeAllFds(mut &core0, pm, 0)
    fdops.closeAllFds(mut &core0, pm, 1)
    let _uf = vm.freeUserAddressSpace(mut &core0.pool, pm, uCr3)
    core0.tcbs()[0].regs.cr3 = u64(0); core0.tcbs()[1].regs.cr3 = u64(0)
    core0.tcbs()[0].state = tcb.TaskState.Free; core0.tcbs()[1].state = tcb.TaskState.Free
    if core0.ptyTablePhys != 0 || core0.pool.livePages() != baseLive { return 2327 }
    return 0
}

fn runStep24(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    // V1 Host: 4-level AMD NPT & Intel EPT map/lookup/teardown (0 leaked table frames, guest RAM preserved)
    let baseLive = core0.pool.livePages()
    var gFrames: [4]u64 = [0; 4]
    for i in 0..4 {
        match core0.pool.allocZeroed(pm) {
            Some(p) { gFrames[i] = p }
            None    { return 2401 }
        }
    }
    if core0.pool.livePages() != baseLive + 4 { return 2402 }

    var gpas: [4]u64 = [0; 4]
    gpas[0] = 0x0000_0000_0000_0000
    gpas[1] = 0x0000_0000_0020_1000
    gpas[2] = 0x0000_0000_4000_2000
    gpas[3] = 0x0000_0080_0000_3000
    var wFlags: [4]bool = [true; 4]
    wFlags[1] = false; wFlags[3] = false
    var xFlags: [4]bool = [true; 4]
    xFlags[1] = false; xFlags[2] = false

    // 1. AMD NPT
    let nptRoot = match vm_ept.allocRoot(mut &core0.pool, pm) {
        Some(p) { p }
        None    { return 2403 }
    }
    for i in 0..4 {
        if !vm_ept.mapPage4k(mut &core0.pool, pm, nptRoot, gpas[i], gFrames[i], wFlags[i], xFlags[i], false) {
            return 2404
        }
    }
    for i in 0..4 {
        if vm_ept.lookupPage4k(pm, nptRoot, gpas[i], false) != gFrames[i] { return 2405 }
    }
    if vm_ept.lookupPage4k(pm, nptRoot, 0x2000_0000, false) != 0 { return 2406 }
    vm_ept.freeAllTables(mut &core0.pool, pm, nptRoot, false)
    if core0.pool.livePages() != baseLive + 4 { return 2407 }

    // 2. Intel EPT
    let eptRoot = match vm_ept.allocRoot(mut &core0.pool, pm) {
        Some(p) { p }
        None    { return 2408 }
    }
    for i in 0..4 {
        if !vm_ept.mapPage4k(mut &core0.pool, pm, eptRoot, gpas[i], gFrames[i], wFlags[i], xFlags[i], true) {
            return 2409
        }
    }
    for i in 0..4 {
        if vm_ept.lookupPage4k(pm, eptRoot, gpas[i], true) != gFrames[i] { return 2410 }
    }
    if vm_ept.lookupPage4k(pm, eptRoot, 0x2000_0000, true) != 0 { return 2411 }
    // Verify EPT leaf bits for entry 0 (R|W|X|WB = 0x37) and entry 1 (R|WB = 0x31)
    let ePml4 = pm.sliceMut[u64](eptRoot, 512)
    let ePdpt = pm.sliceMut[u64](ePml4[0] & vm_ept.ADDR_MASK, 512)
    let ePd   = pm.sliceMut[u64](ePdpt[0] & vm_ept.ADDR_MASK, 512)
    let ePt0  = pm.sliceMut[u64](ePd[0] & vm_ept.ADDR_MASK, 512)
    let ePt1  = pm.sliceMut[u64](ePd[1] & vm_ept.ADDR_MASK, 512)
    if (ePt0[0] & 0xfff) != 0x37 { return 2412 }
    if (ePt1[1] & 0xfff) != 0x31 { return 2413 }
    vm_ept.freeAllTables(mut &core0.pool, pm, eptRoot, true)
    if core0.pool.livePages() != baseLive + 4 { return 2414 }

    for i in 0..4 {
        core0.pool.freeFrame(pm, gFrames[i])
    }
    if core0.pool.livePages() != baseLive { return 2415 }
    return 0
}

fn runStep25(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    // P6 Host: PTE_DEMAND map/lookupRaw/copyFromUser/copyToUser/resolve/clone/unmap/free zero-leak
    let baseLive = core0.pool.livePages()
    let kCr3 = match vm.newUserPml4(mut &core0.pool, pm, core0.kernelCr3) {
        Ok(c) { c } Err(_) { return 2501 }
    }
    let uCr3 = match vm.newUserPml4(mut &core0.pool, pm, kCr3) {
        Ok(c) { c } Err(_) { return 2502 }
    }
    var lk: u64 = ~u64(0)
    var lp: u64 = 0
    let dFlags = vm.PTE_DEMAND | vm.PTE_DEMAND_W | vm.PTE_DEMAND_NX
    for i in 0..8 {
        match vm.mapDemandPageFast(mut &core0.pool, pm, uCr3, 0x2000_0000_0000 + u64(i * 4096), dFlags, mut &lk, mut &lp) {
            Ok(_) {} Err(_) { return 2503 }
        }
    }
    // Only 3 PT/PD/PDPT + 1 PML4 frames allocated for 8 demand pages (0 data frames!)
    if vm.lookupUserPage(pm, uCr3, 0x2000_0000_0000).isSome() { return 2504 }
    if vm.lookupUserPteRaw(pm, uCr3, 0x2000_0000_0000).isNone() { return 2505 }
    // copyFromUser on untouched demand page returns all zeros without allocating a data frame
    let liveBeforeRead = core0.pool.livePages()
    var rbuf: [16]byte = [0x55; 16]
    if !uaccess.copyFromUser(pm, uCr3, 0x2000_0000_0000, mut &rbuf) { return 2506 }
    for k in 0..16 { if rbuf[k] != 0 { return 2507 } }
    if core0.pool.livePages() != liveBeforeRead { return 2508 }
    // copyToUser on demand page allocates 1 frame and writes bytes
    var wmsg: [4]byte = [0x4c; 4]
    wmsg[1] = 0x58; wmsg[2] = 0x4c; wmsg[3] = 0x36
    if !uaccess.copyToUser(mut &core0.pool, pm, uCr3, 0x2000_0000_1000, &wmsg) { return 2509 }
    if core0.pool.livePages() != liveBeforeRead + 1 { return 2510 }
    // Direct fault resolution on page 2 (write+noexec allowed, exec denied)
    if vm.resolveDemandPage(mut &core0.pool, pm, uCr3, 0x2000_0000_2000, true, true) { return 2511 }
    if !vm.resolveDemandPage(mut &core0.pool, pm, uCr3, 0x2000_0000_2000, true, false) { return 2512 }
    // Clone preserves untouched PTE_DEMAND pages without allocating data frames
    let childCr3 = match vm.cloneUserAddressSpace(mut &core0.pool, pm, kCr3, uCr3) {
        Ok(c) { c } Err(_) { return 2513 }
    }
    if vm.lookupUserPage(pm, childCr3, 0x2000_0000_3000).isSome() { return 2514 }
    if vm.lookupUserPteRaw(pm, childCr3, 0x2000_0000_3000).isNone() { return 2515 }
    // Unmap 1 demand page & free both address spaces -> exact 0 leaked frames
    if !vm.unmapUserPage(mut &core0.pool, pm, childCr3, 0x2000_0000_3000) { return 2516 }
    if vm.lookupUserPteRaw(pm, childCr3, 0x2000_0000_3000).isSome() { return 2517 }
    let _f1 = vm.freeUserAddressSpace(mut &core0.pool, pm, childCr3)
    let _f2 = vm.freeUserAddressSpace(mut &core0.pool, pm, uCr3)
    let _f3 = vm.freeUserAddressSpace(mut &core0.pool, pm, kCr3)
    if core0.pool.livePages() != baseLive { return 2518 }
    return 0
}

fn runStep26BigRmrrt(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper, baseLive: u64): i32 {
    // RMRR/IVMD ranges larger than 16 MiB must map completely (4097 pages),
    // rather than being silently truncated to 4096 pages.
    arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].iommu.resetEmpty()
    arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].iommu.kind = iommu.IOMMU_VTD
    arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].iommu.aw = byte(2)
    let bigRoot = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 2614 } }
    let bigBase: u64 = 0x0100_0000
    let bigLimit: u64 = bigBase + u64(4097) * 4096 - 1
    if !arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].iommu.mapIdentityRange(mut &core0.pool, pm, bigRoot, bigBase, bigLimit) { return 2615 }
    let leafMask: u64 = 0x000f_ffff_ffff_f000
    let bPml4 = pm.sliceMut[u64](bigRoot, 512)
    let bPdpt = pm.sliceMut[u64](bPml4[0] & leafMask, 512)
    let bPd   = pm.sliceMut[u64](bPdpt[0] & leafMask, 512)
    let bFirstPt = pm.sliceMut[u64](bPd[8] & leafMask, 512)
    let bLastPt  = pm.sliceMut[u64](bPd[16] & leafMask, 512)
    if (bFirstPt[0] & leafMask) != 0x0100_0000 || (bFirstPt[0] & 3) != 3 { return 2616 }
    if (bLastPt[0] & leafMask) != 0x0200_0000 || (bLastPt[0] & 3) != 3 { return 2617 }
    arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].iommu.freeSlptTables(mut &core0.pool, pm, bigRoot)
    arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].iommu.resetEmpty()
    if core0.pool.livePages() != baseLive { return 2618 }
    return 0
}

fn checkDrhdParserHost(): i32 {
    // Multiple DRHDs: iGPU DRHD owns only 00:02.0, include-all PCH DRHD owns 00:14.0.
    var dmar: [88]byte = [0; 88]
    copyLit(mut &dmar, 0, "DMAR")
    ring.putU32LE(mut &dmar, 4, 88)
    dmar[36] = 47
    ring.putU16LE(mut &dmar, 48, 0); ring.putU16LE(mut &dmar, 50, 24)
    ring.putU64LE(mut &dmar, 56, 0xfed92000)
    dmar[64] = 1; dmar[65] = 8; dmar[69] = 0x00; dmar[70] = 0x02; dmar[71] = 0x00
    ring.putU16LE(mut &dmar, 72, 0); ring.putU16LE(mut &dmar, 74, 16)
    dmar[76] = 1; ring.putU64LE(mut &dmar, 80, 0xfed93000)
    var dsum: u32 = 0
    for i in 0..88 { dsum = dsum +% u32(dmar[i]) }
    dmar[9] = byte((256 - (dsum & 0xff)) & 0xff)
    var ac = acpi.AcpiInfo.empty()
    acpi.parseDmar(mut &ac, &dmar)
    if ac.drhdCount != 2 || (ac.drhdFlags[0] & 0x80) == 0 ||
       ac.drhdStartBus[0] != 0 || ac.drhdEndBus[0] != 0x10 { return 2606 }
    if ac.findDrhdForDevice(0, 0, 0x02, 0) != 0 ||
       ac.findDrhdForDevice(0, 0, 0x14, 0) != 1 ||
       ac.findDrhdForDevice(0, 0, 0x14, 1) != 1 { return 2607 }
    return 0
}

fn runStep26(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper, rTest: mut &ring.SpscRing): i32 {
    // BM1 Host: Multi-DRHD scope, DMAR RMRR + IVRS IVMD parsing, 1:1 mapIdentityRange zero-leak, u32 x2APIC IDs > 255
    let baseLive = core0.pool.livePages()

    // 1. DMAR with DRHD #0 (exact endpoint 01:00.0) + DRHD #1 (INCLUDE_ALL) + RMRR (type 1, bus 0x02)
    // Header=48B + DRHD#0(16+8=24B @48) + DRHD#1(16B @72) + RMRR(24+8=32B @88) = 120B
    var dmar: [120]byte = [0; 120]
    copyLit(mut &dmar, 0, "DMAR")
    ring.putU32LE(mut &dmar, 4, 120)
    dmar[36] = 47 // HAW=48 bits
    // DRHD #0 @ 48: type=0, len=24, flags=0, resv=0, seg=0, base=0xfed9_0000
    ring.putU16LE(mut &dmar, 48, 0)
    ring.putU16LE(mut &dmar, 50, 24)
    dmar[52] = 0
    ring.putU16LE(mut &dmar, 54, 0)
    ring.putU64LE(mut &dmar, 56, 0xfed9_0000)
    // Device scope @ 64: ACPI type=1 endpoint, len=8, startBus=0x01, dev=0 func=0
    dmar[64] = 1; dmar[65] = 8; dmar[69] = 0x01; dmar[70] = 0; dmar[71] = 0
    // DRHD #1 @ 72: type=0, len=16, flags=1 (INCLUDE_ALL), seg=0, base=0xfed9_1000
    ring.putU16LE(mut &dmar, 72, 0)
    ring.putU16LE(mut &dmar, 74, 16)
    dmar[76] = 1
    ring.putU16LE(mut &dmar, 78, 0)
    ring.putU64LE(mut &dmar, 80, 0xfed9_1000)
    // RMRR @ 88: type=1, len=32, seg=0, base=0x000a_0000, limit=0x000a_1fff
    ring.putU16LE(mut &dmar, 88, 1)
    ring.putU16LE(mut &dmar, 90, 32)
    ring.putU16LE(mut &dmar, 94, 0)
    ring.putU64LE(mut &dmar, 96, 0x000a_0000)
    ring.putU64LE(mut &dmar, 104, 0x000a_1fff)
    dmar[112] = 1; dmar[113] = 8; dmar[117] = 0x02; dmar[118] = 0; dmar[119] = 0
    var dsum: u32 = 0
    for i in 0..120 { dsum = dsum +% u32(dmar[i]) }
    dmar[9] = byte((256 - (dsum & 0xff)) & 0xff)

    var ac = acpi.AcpiInfo.empty()
    acpi.parseDmar(mut &ac, &dmar)
    if !ac.dmarFound || ac.drhdCount != 2 { return 2601 }
    if ac.drhdPhys[0] != 0xfed9_0000 || ac.drhdPhys[1] != 0xfed9_1000 { return 2602 }
    if ac.findDrhdForBdf(0, 1) != 0 || ac.findDrhdForBdf(0, 2) != 1 { return 2603 }
    if ac.rmrrCount != 1 || ac.rmrrBase[0] != 0x000a_0000 || ac.rmrrLimit[0] != 0x000a_1fff { return 2604 }
    if ac.rmrrScope[0] != 1 || ac.rmrrBdfStart[0] != 0x0200 { return 2605 }

    // 2. Verify 1:1 mapIdentityRange in VT-d 4-level SLPT with zero leaked frames
    arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].iommu.resetEmpty()
    arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].iommu.kind = iommu.IOMMU_VTD
    arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].iommu.aw = byte(2)
    let slptRoot = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 2609 } }
    if !arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].iommu.mapIdentityRange(mut &core0.pool, pm, slptRoot, ac.rmrrBase[0], ac.rmrrLimit[0]) { return 2610 }
    let mask: u64 = 0x000f_ffff_ffff_f000
    let sPml4 = pm.sliceMut[u64](slptRoot, 512)
    let sPdpt = pm.sliceMut[u64](sPml4[0] & mask, 512)
    let sPd   = pm.sliceMut[u64](sPdpt[0] & mask, 512)
    let sPt   = pm.sliceMut[u64](sPd[0] & mask, 512)
    if (sPt[0xa0] & mask) != 0x000a_0000 || (sPt[0xa0] & 3) != 3 { return 2611 }
    if (sPt[0xa1] & mask) != 0x000a_1000 || (sPt[0xa1] & 3) != 3 { return 2612 }
    arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].iommu.freeSlptTables(mut &core0.pool, pm, slptRoot)
    arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)[0].iommu.resetEmpty()
    if core0.pool.livePages() != baseLive { return 2613 }

    if runStep26BigRmrrt(core0, pm, baseLive) != 0 { return 2615 }

    // 3. IVRS with IVHD(0x10, 24B @48) + IVMD All(0x20, 32B @72) + IVMD Range(0x22, 32B @104) = 136B
    var ivrs: [136]byte = [0; 136]
    copyLit(mut &ivrs, 0, "IVRS")
    ring.putU32LE(mut &ivrs, 4, 136)
    ivrs[8] = 2
    ivrs[48] = 0x10; ring.putU16LE(mut &ivrs, 50, 24); ring.putU64LE(mut &ivrs, 56, 0xfeb8_0000)
    // IVMD type 0x20 @ 72 (length=32)
    ivrs[72] = 0x20; ring.putU16LE(mut &ivrs, 74, 32)
    ring.putU64LE(mut &ivrs, 88, 0x000b_0000); ring.putU64LE(mut &ivrs, 96, 8192)
    // IVMD type 0x22 @ 104 (length=32, devId=0x0200, end=0x0207)
    ivrs[104] = 0x22; ring.putU16LE(mut &ivrs, 106, 32)
    ring.putU16LE(mut &ivrs, 108, 0x0200); ring.putU16LE(mut &ivrs, 110, 0x0207)
    ring.putU64LE(mut &ivrs, 120, 0x000c_0000); ring.putU64LE(mut &ivrs, 128, 4096)
    var isum: u32 = 0
    for i in 0..136 { isum = isum +% u32(ivrs[i]) }
    ivrs[9] = byte((256 - (isum & 0xff)) & 0xff)

    ac = acpi.AcpiInfo.empty()
    acpi.parseIvrs(mut &ac, &ivrs)
    if !ac.ivrsFound || ac.ivhdCount != 1 || ac.rmrrCount != 2 { return 2606 }
    if ac.rmrrScope[0] != 0 || ac.rmrrBase[0] != 0x000b_0000 || ac.rmrrLimit[0] != 0x000b_1fff { return 2607 }
    if ac.rmrrScope[1] != 2 || ac.rmrrBdfStart[1] != 0x0200 || ac.rmrrBdfEnd[1] != 0x0207 { return 2608 }

    // 4. u32 x2APIC IDs > 255
    let mp = arch.virtSliceMut[tcb.CorePeerTable](core0.peerTableVa, 1)
    let oldA0 = mp[0].apicIds[0]
    let oldA1 = mp[0].apicIds[1]
    let oldCons = rTest.consumerApicId
    mp[0].apicIds[0] = 0x0123
    mp[0].apicIds[1] = 0x1042
    rTest.consumerApicId = 0x8000_0000 | mp[0].apicIds[1]
    let apicOk = mp[0].apicIds[0] == 0x0123 && mp[0].apicIds[1] == 0x1042 &&
                 (rTest.consumerApicId & 0x7fff_ffff) == 0x1042
    mp[0].apicIds[0] = oldA0
    mp[0].apicIds[1] = oldA1
    rTest.consumerApicId = oldCons
    if !apicOk { return 2614 }
    return 0
}

// netpol.decide for task idx under the identity the socket syscalls give it.
fn s27Verdict(core: &tcb.CoreLocal, pm: arch.PhysMapper, idx: int, ip: u32, port: u16): u64 {
    let who = syscall_net.netIdent(core, pm, idx)
    return match netpol.decide(&core.net, pm, who, netpol.dst4(ip, port)) {
        netpol.NetVerdict.Allow(_) { u64(0) }
        netpol.NetVerdict.Deny(e) { e }
    }
}

fn runStep27(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    let baseLive = core0.pool.livePages()
    let kCr3 = match vm.newUserPml4(mut &core0.pool, pm, core0.kernelCr3) {
        Ok(c) { c } Err(_) { return 2701 }
    }
    let uCr3 = match vm.newUserPml4(mut &core0.pool, pm, kCr3) {
        Ok(c) { c } Err(_) { return 2702 }
    }
    let uPg = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 2703 } }
    let _m0 = match vm.mapUserPage(mut &core0.pool, pm, uCr3, 0x0040_0000, uPg, vm.PTE_WRITABLE | vm.PTE_NX) {
        Ok(_) { true } Err(_) { return 2704 }
    }
    let uBytes = pm.sliceMut[byte](uPg, 4096)

    // Entry 0: 100.64.0.10:5432, ownerTeamId=1, allowedTeamsMask=(1<<0)|(1<<1)=0x3
    ring.putU32LE(mut &uBytes, 0, 0x6440_000a); ring.putU16LE(mut &uBytes, 4, 5432)
    ring.putU32LE(mut &uBytes, 8, 0x0a2a_000c); ring.putU16LE(mut &uBytes, 12, 15432)
    ring.putU32LE(mut &uBytes, 16, 1001); ring.putU32LE(mut &uBytes, 20, 1)
    ring.putU16LE(mut &uBytes, 24, 1000); ring.putU16LE(mut &uBytes, 26, 1)
    ring.putU64LE(mut &uBytes, 32, u64(0x3))

    // Entry 1: 100.64.0.11:8080, ownerTeamId=1, allowedTeamsMask=(1<<0)|(1<<1)|(1<<2)=0x7
    ring.putU32LE(mut &uBytes, 40, 0x6440_000b); ring.putU16LE(mut &uBytes, 44, 8080)
    ring.putU32LE(mut &uBytes, 48, 0x0a2a_000c); ring.putU16LE(mut &uBytes, 52, 18080)
    ring.putU32LE(mut &uBytes, 56, 1002); ring.putU32LE(mut &uBytes, 60, 1)
    ring.putU16LE(mut &uBytes, 64, 1000); ring.putU16LE(mut &uBytes, 66, 1)
    ring.putU64LE(mut &uBytes, 72, u64(0x7))

    // Entry 2: 100.64.0.12:9090, ownerTeamId=1, allowedTeamsMask=0 (fail-closed)
    ring.putU32LE(mut &uBytes, 80, 0x6440_000c); ring.putU16LE(mut &uBytes, 84, 9090)
    ring.putU32LE(mut &uBytes, 88, 0x0a2a_000c); ring.putU16LE(mut &uBytes, 92, 19090)
    ring.putU32LE(mut &uBytes, 96, 1003); ring.putU32LE(mut &uBytes, 100, 1)
    ring.putU16LE(mut &uBytes, 104, 1000); ring.putU16LE(mut &uBytes, 106, 1)
    ring.putU64LE(mut &uBytes, 112, u64(0))

    core0.tcbs()[0].caps = tcb.CAP_ALL
    core0.tcbs()[0].regs.cr3 = uCr3
    let oldPool = core0.net.vipTablePhys
    var setRv: u64 = 0
    if !syscall_net.sysSetVipTable(core0, pm, 0, 0x0040_0000, 3, 0, 0, 1, mut &setRv) || setRv != 0 { return 2705 }
    let _ = oldPool
    if core0.net.vipTablePhys == 0 || core0.net.vipCount != 3 { return 2706 }

    var sc0 = tcb.zeroServiceCtx(); sc0.teamId = 0
    var sc1 = tcb.zeroServiceCtx(); sc1.teamId = 1; sc1.serviceId = 1001
    var sc2 = tcb.zeroServiceCtx(); sc2.teamId = 2; sc2.serviceId = 2001
    var scBad = tcb.zeroServiceCtx(); scBad.teamId = 64; scBad.serviceId = 9999
    if !core0.setServiceCtx(pm, 0, sc0) { return 2707 }
    if !core0.setServiceCtx(pm, 1, sc1) { return 2708 }
    if !core0.setServiceCtx(pm, 2, sc2) { return 2709 }
    if !core0.setServiceCtx(pm, 3, scBad) { return 2710 }

    var ve = net.zeroVipRoute()
    if !core0.net.lookupVip(pm, 0x6440_000a, 5432, 0, mut &ve) { return 2711 }
    // 0 if netpol.decide lets task idx reach the address, else its errno. The deny cases
    // expect -EACCES, so that a route that failed to resolve does not pass for one.
    let eacces = ~u64(12)
    if s27Verdict(core0, pm, 0, 0x6440_000a, 5432) != 0 { return 2712 }
    if s27Verdict(core0, pm, 1, 0x6440_000a, 5432) != 0 { return 2713 }
    if s27Verdict(core0, pm, 2, 0x6440_000a, 5432) != eacces { return 2714 }
    if s27Verdict(core0, pm, 3, 0x6440_000a, 5432) != eacces { return 2715 }

    if !core0.net.lookupVip(pm, 0x6440_000b, 8080, 0, mut &ve) { return 2716 }
    if s27Verdict(core0, pm, 2, 0x6440_000b, 8080) != 0 { return 2717 }

    if !core0.net.lookupVip(pm, 0x6440_000c, 9090, 0, mut &ve) { return 2718 }
    if s27Verdict(core0, pm, 0, 0x6440_000c, 9090) != eacces { return 2719 }
    if s27Verdict(core0, pm, 1, 0x6440_000c, 9090) != eacces { return 2720 }
    if s27Verdict(core0, pm, 2, 0x6440_000c, 9090) != eacces { return 2721 }

    // Underlay port fencing checks (9440..9442 and 30000..39999), on a plain node address
    if s27Verdict(core0, pm, 0, 0x0a2a_000c, 9440) != 0 { return 2722 }
    if s27Verdict(core0, pm, 0, 0x0a2a_000c, 30001) != 0 { return 2723 }
    if s27Verdict(core0, pm, 2, 0x0a2a_000c, 9440) != eacces { return 2724 }
    if s27Verdict(core0, pm, 2, 0x0a2a_000c, 9442) != eacces { return 2725 }
    if s27Verdict(core0, pm, 2, 0x0a2a_000c, 30000) != eacces { return 2726 }
    if s27Verdict(core0, pm, 2, 0x0a2a_000c, 39999) != eacces { return 2727 }
    if s27Verdict(core0, pm, 2, 0x0a2a_000c, 8080) != 0 { return 2728 }

    if !syscall_net.sysSetVipTable(core0, pm, 0, 0, 0, 0, 0, 2, mut &setRv) || setRv != 0 { return 2729 }
    core0.freeServiceCtx(pm)
    let _f1 = vm.freeUserAddressSpace(mut &core0.pool, pm, uCr3)
    let _f2 = vm.freeUserAddressSpace(mut &core0.pool, pm, kCr3)
    core0.tcbs()[0].regs.cr3 = u64(0)
    if core0.pool.livePages() != baseLive { return 2730 }
    return 0
}

fn runStep28(
    core0: mut &tcb.CoreLocal,
    r01: mut &ring.SpscRing,
    r10: mut &ring.SpscRing,
    pm: arch.PhysMapper
): i32 {
    // Zero-lock pending-ring summary: SpscRing.pendingBytePtr + drainInboundSpsc fast 8-byte scan
    if !core0.hasPeers() { return 2800 }
    let pva = core0.peerTableVa
    let mp = arch.virtSliceMut[tcb.CorePeerTable](pva, 1)
    let savedCpuCount = core0.cpuCount
    let savedReady = core0.inboundPendingReady
    let savedRx1 = mp[0].peerRxPtrs[1]
    let savedRx11 = mp[0].peerRxPtrs[11]
    let savedEpoch = core0.tlbEpoch
    let savedAckCnt = core0.tlbAckCount
    let savedApic01 = r01.consumerApicId
    let savedApic10 = r10.consumerApicId

    // Drain any stale messages from earlier steps
    while true { match r01.tryPop() { Some(_) {} None { break } } }
    while true { match r10.tryPop() { Some(_) {} None { break } } }

    core0.coreId = 0
    core0.cpuCount = 16
    for j in 0..256 { mp[0].inboundPending[j] = byte(0) }
    let pendBase = arch.addrOf[byte](&mp[0].inboundPending[0])
    mp[0].peerRxPtrs[1] = arch.addrOf[ring.SpscRing](r10)
    mp[0].peerRxPtrs[11] = arch.addrOf[ring.SpscRing](r01)
    r10.consumerApicId = 0
    r01.consumerApicId = 0
    r10.pendingBytePtr = pendBase + u64(1)
    r01.pendingBytePtr = pendBase + u64(11)
    core0.tlbEpoch = 0x55aa_1234
    core0.tlbAckCount = 0
    core0.inboundPendingReady = byte(1)

    // Cold scan: no pending bytes -> no messages drained
    proc.drainInboundSpsc(core0, r01, r10, pm)
    if core0.tlbAckCount != 0 { return 2801 }

    // Push to peer 1 (word 0, lane 1) -> sets inboundPending[1] only
    if !r10.tryPush(ring.KernelMsg.tlbAck(1, 0x55aa_1234)) { return 2802 }
    if mp[0].inboundPending[1] != byte(1) { return 2803 }
    if mp[0].inboundPending[11] != byte(0) { return 2804 }

    // Push two chained messages to peer 11 (word 1, lane 3) -> sets inboundPending[11]
    if !r01.tryPush(ring.KernelMsg.tlbAck(11, 0x55aa_1234)) { return 2805 }
    if !r01.tryPush(ring.KernelMsg.tlbAck(11, 0x55aa_1234)) { return 2806 }
    if mp[0].inboundPending[11] != byte(1) { return 2807 }

    // Single drainInboundSpsc must drain both words, handle all 3 messages, and clear both bytes
    proc.drainInboundSpsc(core0, r01, r10, pm)
    if core0.tlbAckCount != 3 { return 2808 }
    if mp[0].inboundPending[1] != byte(0) || mp[0].inboundPending[11] != byte(0) { return 2809 }
    if !r10.isEmpty() || !r01.isEmpty() { return 2810 }

    // Subsequent push after clear must re-arm pending byte and drain cleanly
    if !r01.tryPush(ring.KernelMsg.tlbAck(11, 0x55aa_1234)) { return 2811 }
    if mp[0].inboundPending[11] != byte(1) { return 2812 }
    proc.drainInboundSpsc(core0, r01, r10, pm)
    if core0.tlbAckCount != 4 { return 2813 }
    if mp[0].inboundPending[11] != byte(0) || !r01.isEmpty() { return 2814 }

    // Restore state
    r10.pendingBytePtr = 0
    r01.pendingBytePtr = 0
    r01.consumerApicId = savedApic01
    r10.consumerApicId = savedApic10
    mp[0].peerRxPtrs[1] = savedRx1
    mp[0].peerRxPtrs[11] = savedRx11
    core0.tlbEpoch = savedEpoch
    core0.tlbAckCount = savedAckCnt
    core0.cpuCount = savedCpuCount
    core0.inboundPendingReady = savedReady
    return 0
}

fn runStep29(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    // Step 29: Synthetic ACPI SRAT (2 NUMA nodes, 4 CPUs: LAPIC Type-0 + x2APIC Type-2, 2 Memory Type-1) + /proc/cores
    // Total length = 48 (hdr) + 16 + 16 + 24 + 24 + 40 + 40 = 208 bytes
    var tbl: [208]byte = [0; 208]
    copyLit(mut &tbl, 0, "SRAT")
    ring.putU32LE(mut &tbl, 4, 208)
    tbl[8] = 3
    // Type 0 (LAPIC Affinity): APIC 0 -> node 0 (off 48, len 16)
    tbl[48] = 0; tbl[49] = 16; tbl[50] = 0; tbl[51] = 0; ring.putU32LE(mut &tbl, 52, 1)
    // Type 0 (LAPIC Affinity): APIC 1 -> node 0 (off 64, len 16)
    tbl[64] = 0; tbl[65] = 16; tbl[66] = 0; tbl[67] = 1; ring.putU32LE(mut &tbl, 68, 1)
    // Type 2 (x2APIC Affinity): APIC 2 -> node 1 (off 80, len 24)
    tbl[80] = 2; tbl[81] = 24; ring.putU32LE(mut &tbl, 84, 1); ring.putU32LE(mut &tbl, 88, 2); ring.putU32LE(mut &tbl, 92, 1)
    // Type 2 (x2APIC Affinity): APIC 3 -> node 1 (off 104, len 24)
    tbl[104] = 2; tbl[105] = 24; ring.putU32LE(mut &tbl, 108, 1); ring.putU32LE(mut &tbl, 112, 3); ring.putU32LE(mut &tbl, 116, 1)
    // Type 1 (Memory Affinity): node 0 [0x100000, +255 MiB) (off 128, len 40)
    tbl[128] = 1; tbl[129] = 40; ring.putU32LE(mut &tbl, 130, 0)
    ring.putU64LE(mut &tbl, 136, u64(0x0010_0000)); ring.putU64LE(mut &tbl, 144, u64(0x0ff0_0000))
    ring.putU32LE(mut &tbl, 156, 1)
    // Type 1 (Memory Affinity): node 1 [0x10000000, +256 MiB) (off 168, len 40)
    tbl[168] = 1; tbl[169] = 40; ring.putU32LE(mut &tbl, 170, 1)
    ring.putU64LE(mut &tbl, 176, u64(0x1000_0000)); ring.putU64LE(mut &tbl, 184, u64(0x1000_0000))
    ring.putU32LE(mut &tbl, 196, 1)
    // Compute checksum at byte 9
    var sum: u32 = 0
    for i in 0..208 { sum = sum +% u32(tbl[i]) }
    tbl[9] = byte((256 - (sum & 0xff)) & 0xff)

    let mp = arch.virtSliceMut[tcb.CorePeerTable](core0.peerTableVa, 1)
    mp[0].srat.reset()
    acpi.parseSrat(mut &mp[0].srat, &tbl)
    if mp[0].srat.numaNodeCount != 2 || mp[0].srat.numaCpuCount != 4 || mp[0].srat.numaMemCount != 2 { return 2901 }
    if mp[0].srat.numaNodeForApic(0) != 0 || mp[0].srat.numaNodeForApic(1) != 0 { return 2902 }
    if mp[0].srat.numaNodeForApic(2) != 1 || mp[0].srat.numaNodeForApic(3) != 1 { return 2903 }
    if mp[0].srat.numaNodeForApic(99) != 0 { return 2904 }
    if mp[0].srat.numaMemBase[0] != u64(0x0010_0000) || mp[0].srat.numaMemNode[0] != 0 { return 2905 }
    if mp[0].srat.numaMemBase[1] != u64(0x1000_0000) || mp[0].srat.numaMemNode[1] != 1 { return 2906 }

    // Verify /proc/cores lookup and formatting
    let mCores = procfs.lookupPath(core0, 0, "/proc/cores".bytes())
    if mCores.kind != procfs.PROC_MATCH_G_FILE || mCores.subkind != procfs.PROC_G_CORES { return 2907 }
    let savedCpus = core0.cpuCount
    let savedNodes = core0.numaNodeCount
    core0.coreId = 0
    core0.cpuCount = 4
    core0.numaNodeCount = 2
    for c in 0..4 {
        mp[0].apicIds[c] = u32(c)
        mp[0].coreNumaNode[c] = mp[0].srat.numaNodeForApic(u32(c))
        mp[0].coreL3Group[c] = mp[0].srat.numaNodeForApic(u32(c))
    }
    let out = pm.sliceMut[byte](STAGE4_DATA_PHYS, 2048)
    for i in 0..2048 { out[i] = 0 }
    let clen = procfs.formatFile(core0, procfs.PROC_G_CORES, 0, mut &out[0..2048])
    core0.cpuCount = savedCpus
    core0.numaNodeCount = savedNodes
    if clen <= 0 { return 2908 }
    return 0
}

fn runStep30(
    core0: mut &tcb.CoreLocal,
    r01: mut &ring.SpscRing,
    r10: mut &ring.SpscRing,
    pm: arch.PhysMapper
): i32 {
    // Step 30: MAX_CORES=255 scale tests (CoreMask, 64-slot adaptive SpscRing, high-word pending scan, 128-CPU SRAT)
    // 1. CoreMask across all 4 u64 words (bits 0, 63, 64, 127, 199, 254)
    var m1 = tcb.CoreMask.empty()
    if m1.any() { return 3001 }
    m1.set(0); m1.set(63); m1.set(64); m1.set(127); m1.set(199); m1.set(254)
    m1.set(-1); m1.set(255) // out-of-range sentinel ignored
    if !m1.any() { return 3002 }
    if !m1.test(0) || !m1.test(63) || !m1.test(64) || !m1.test(127) || !m1.test(199) || !m1.test(254) { return 3003 }
    if m1.test(1) || m1.test(65) || m1.test(255) { return 3004 }
    var m2 = tcb.CoreMask.empty()
    m2.set(64); m2.set(254)
    if !m1.containsAll(&m2) || m2.containsAll(&m1) { return 3005 }
    m1.andNot(&m2)
    if m1.test(64) || m1.test(254) || !m1.test(199) { return 3006 }
    m1.orWith(&m2)
    if !m1.test(64) || !m1.test(254) { return 3007 }
    m1.clear(199)
    if m1.test(199) { return 3008 }

    // 2. Adaptive 64-slot SpscRing (ringMask = 63) fill/overflow/wraparound FIFO check
    while true { match r10.tryPop() { Some(_) {} None { break } } }
    let savedMask10 = r10.ringMask
    let savedApic10 = r10.consumerApicId
    let savedPb10   = r10.pendingBytePtr
    r10.ringMask = 63
    r10.consumerApicId = 0
    r10.pendingBytePtr = 0
    for i in 0..64 {
        if !r10.tryPush(ring.KernelMsg.tlbAck(byte(i), u64(1000 + i))) { return 3010 }
    }
    if r10.tryPush(ring.KernelMsg.tlbAck(99, 9999)) { return 3011 }
    for i in 0..32 {
        match r10.tryPop() {
            Some(msg) { if ring.getU64LE(&msg.payload, 0) != u64(1000 + i) { return 3012 } }
            None { return 3013 }
        }
    }
    for i in 64..96 {
        if !r10.tryPush(ring.KernelMsg.tlbAck(byte(i), u64(1000 + i))) { return 3014 }
    }
    if r10.tryPush(ring.KernelMsg.tlbAck(99, 9999)) { return 3015 }
    for i in 32..96 {
        match r10.tryPop() {
            Some(msg) { if ring.getU64LE(&msg.payload, 0) != u64(1000 + i) { return 3016 } }
            None { return 3017 }
        }
    }
    if !r10.isEmpty() { return 3018 }
    r10.ringMask = savedMask10
    r10.consumerApicId = savedApic10
    r10.pendingBytePtr = savedPb10

    // 3. ringOffsetBytesWithStride for 128 and 255 cores (ringStride = 4288)
    let o01 = ring.ringOffsetBytesWithStride(0, 1, 255, 4288)
    let o10 = ring.ringOffsetBytesWithStride(1, 0, 255, 4288)
    let oLastLo = ring.ringOffsetBytesWithStride(253, 254, 255, 4288)
    let oLastHi = ring.ringOffsetBytesWithStride(254, 253, 255, 4288)
    let total255 = oLastHi + 4288
    if o01 != 0 || o10 != 4288 || oLastHi != oLastLo + 4288 { return 3019 }
    // 255*254/2 * 8576 = 277,733,760 bytes (~265 MiB)
    if total255 != u64(277733760) { return 3020 }

    // 4. High-word inboundPending scan (sender cores 70 [word 8] and 200 [word 25] with cpuCount=255)
    let pva = core0.peerTableVa
    let mp = arch.virtSliceMut[tcb.CorePeerTable](pva, 1)
    let savedCpuCount = core0.cpuCount
    let savedReady = core0.inboundPendingReady
    let savedEpoch = core0.tlbEpoch
    let savedAckCnt = core0.tlbAckCount
    while true { match r01.tryPop() { Some(_) {} None { break } } }
    for j in 0..256 { mp[0].inboundPending[j] = byte(0) }
    let pendBase = arch.addrOf[byte](&mp[0].inboundPending[0])
    mp[0].peerRxPtrs[70] = arch.addrOf[ring.SpscRing](r10)
    mp[0].peerRxPtrs[200] = arch.addrOf[ring.SpscRing](r01)
    r10.consumerApicId = 0; r01.consumerApicId = 0
    r10.pendingBytePtr = pendBase + u64(70)
    r01.pendingBytePtr = pendBase + u64(200)
    core0.coreId = 0; core0.cpuCount = 255
    core0.tlbEpoch = 0x77bb_5678; core0.tlbAckCount = 0
    core0.inboundPendingReady = byte(1)
    if !r10.tryPush(ring.KernelMsg.tlbAck(70, 0x77bb_5678)) { return 3021 }
    if !r01.tryPush(ring.KernelMsg.tlbAck(200, 0x77bb_5678)) { return 3022 }
    if mp[0].inboundPending[70] != byte(1) || mp[0].inboundPending[200] != byte(1) { return 3023 }
    proc.drainInboundSpsc(core0, r01, r10, pm)
    if core0.tlbAckCount != 2 || mp[0].inboundPending[70] != byte(0) || mp[0].inboundPending[200] != byte(0) { return 3024 }
    r10.pendingBytePtr = 0; r01.pendingBytePtr = 0
    mp[0].peerRxPtrs[70] = 0; mp[0].peerRxPtrs[200] = 0
    core0.cpuCount = savedCpuCount; core0.inboundPendingReady = savedReady
    core0.tlbEpoch = savedEpoch; core0.tlbAckCount = savedAckCnt

    // 5. SRAT with 128 x2APIC CPUs across 4 NUMA nodes (0..31->n0, 32..63->n1, 64..95->n2, 96..127->n3)
    // Total length = 48 + 128 * 24 = 3120 bytes (placed in STAGE4_DATA_PHYS to keep stack small)
    let tbl = pm.sliceMut[byte](STAGE4_DATA_PHYS, 3120)
    for i in 0..3120 { tbl[i] = 0 }
    tbl[0] = byte('S'); tbl[1] = byte('R'); tbl[2] = byte('A'); tbl[3] = byte('T')
    ring.putU32LE(tbl, 4, 3120)
    tbl[8] = 3
    for c in 0..128 {
        let off = 48 + c * 24
        tbl[off] = 2; tbl[off + 1] = 24
        ring.putU32LE(tbl, off + 4, u32(c >> 5))
        ring.putU32LE(tbl, off + 8, u32(c))
        ring.putU32LE(tbl, off + 12, 1)
    }
    mp[0].srat.reset()
    acpi.parseSrat(mut &mp[0].srat, tbl)
    if mp[0].srat.numaNodeCount != 4 || mp[0].srat.numaCpuCount != 128 { return 3025 }
    if mp[0].srat.numaNodeForApic(0) != 0 || mp[0].srat.numaNodeForApic(31) != 0 { return 3026 }
    if mp[0].srat.numaNodeForApic(32) != 1 || mp[0].srat.numaNodeForApic(63) != 1 { return 3027 }
    if mp[0].srat.numaNodeForApic(64) != 2 || mp[0].srat.numaNodeForApic(95) != 2 { return 3028 }
    if mp[0].srat.numaNodeForApic(96) != 3 || mp[0].srat.numaNodeForApic(127) != 3 { return 3029 }
    return 0
}

fn runStep31(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    // Dedicated EEVDF Host Test:
    // (a) Weighted fairness (QOS_INTERACTIVE vs QOS_BATCH_BG + nice 0 vs nice 5)
    // (b) Latency / short-slice deadline preference on wakeup
    // (c) Work-conserving lone QOS_BATCH_BG
    // (d) QOS_CRITICAL_SYS prompt dispatch + dynamic slot (>= 256) zero-leak
    let baseline = core0.pool.livePages()
    while true { match core0.popReady() { Some(_) {} None { break } } }
    core0.eevdfVclock = 0
    core0.eevdfPicks = 0
    core0.eevdfPreempts = 0
    core0.eevdfTotalWeight = 0
    core0.eevdfContinueSlotPlus1 = 0
    core0.eevdfPreemptCandPlus1 = 0

    // Verify weight table monotonicity and exact powers of two at nice=0
    let wCrit  = wlm.baseWeightFor(wlm.EnclaveTag.criticalSys(), 0)
    let wSla0  = wlm.baseWeightFor(wlm.EnclaveTag{qosClass: wlm.QOS_LATENCY_SLA, flags: 0, deadlineTicks: 0}, 0)
    let wSlaN5 = wlm.baseWeightFor(wlm.EnclaveTag{qosClass: wlm.QOS_LATENCY_SLA, flags: 0, deadlineTicks: 0}, -5)
    let wInt0  = wlm.baseWeightFor(wlm.EnclaveTag.defaultInteractive(), 0)
    let wInt5  = wlm.baseWeightFor(wlm.EnclaveTag.defaultInteractive(), 5)
    let wBat0  = wlm.baseWeightFor(wlm.EnclaveTag{qosClass: wlm.QOS_BATCH_BG, flags: 0, deadlineTicks: 0}, 0)
    let wBat10 = wlm.baseWeightFor(wlm.EnclaveTag{qosClass: wlm.QOS_BATCH_BG, flags: 0, deadlineTicks: 0}, 10)
    let wBat19 = wlm.baseWeightFor(wlm.EnclaveTag{qosClass: wlm.QOS_BATCH_BG, flags: 0, deadlineTicks: 0}, 19)
    if wCrit != 16384 || wSla0 != 4096 || wInt0 != 1024 || wBat0 != 128 { return 3101 }
    if !(wCrit > wSlaN5 && wSlaN5 > wSla0 && wSla0 > wInt0 && wInt0 > wInt5 && wInt5 > wBat0 && wBat0 > wBat10 && wBat10 > wBat19) {
        return 3102
    }

    // (a1) Weighted fairness: INTERACTIVE (slot 20, w=1024) vs BATCH_BG (slot 21, w=128) over 180 ticks -> ~8:1
    for sl in 20..24 {
        core0.eevdfResetSlot(u16(sl))
        core0.tcbs()[sl].state = tcb.TaskState.Free
        core0.tcbs()[sl].niceVal = i32(0)
    }
    core0.tcbs()[20].enclave = wlm.EnclaveTag.defaultInteractive()
    core0.tcbs()[21].enclave = wlm.EnclaveTag{qosClass: wlm.QOS_BATCH_BG, flags: 0, deadlineTicks: 0}
    core0.enqueueReadySlot(20)
    core0.enqueueReadySlot(21)
    var interTicks = 0
    var batchTicks = 0
    for tk in 0..180 {
        core0.ticks = u64(1000 + tk)
        match core0.popReadySlot() {
            Some(s) {
                if s == 20 { interTicks += 1 }
                else if s == 21 { batchTicks += 1 }
                else { return 3103 }
                core0.eevdfAccountTick(s, 1)
                core0.enqueueReadySlot(s)
            }
            None { return 3104 }
        }
    }
    while true { match core0.popReadySlot() { Some(_) {} None { break } } }
    // Expected ~160 interactive : ~20 batch (8:1 ratio), zero starvation
    if batchTicks < 16 || batchTicks > 24 || interTicks < 156 || interTicks > 164 {
        return 3105
    }
    if core0.eevdfPicks < 180 || core0.eevdfPreempts == 0 { return 3106 }

    // (a2) Nice weight modulation within QOS_INTERACTIVE: nice=0 (w=1024) vs nice=5 (w=525) over 150 ticks -> ~2:1
    core0.eevdfResetSlot(20)
    core0.eevdfResetSlot(21)
    core0.tcbs()[20].state = tcb.TaskState.Free
    core0.tcbs()[21].state = tcb.TaskState.Free
    core0.tcbs()[20].enclave = wlm.EnclaveTag.defaultInteractive()
    core0.tcbs()[21].enclave = wlm.EnclaveTag.defaultInteractive()
    core0.tcbs()[20].niceVal = i32(0)
    core0.tcbs()[21].niceVal = i32(5)
    core0.enqueueReadySlot(20)
    core0.enqueueReadySlot(21)
    var n0Ticks = 0
    var n5Ticks = 0
    for tk in 0..150 {
        core0.ticks = u64(2000 + tk)
        match core0.popReadySlot() {
            Some(s) {
                if s == 20 { n0Ticks += 1 }
                else if s == 21 { n5Ticks += 1 }
                else { return 3107 }
                core0.eevdfAccountTick(s, 1)
                core0.enqueueReadySlot(s)
            }
            None { return 3108 }
        }
    }
    while true { match core0.popReadySlot() { Some(_) {} None { break } } }
    // Expected ~99 : ~51 (~1.95:1)
    if n0Ticks < 88 || n0Ticks > 112 || n5Ticks < 38 || n5Ticks > 62 {
        return 3109
    }

    // (b) Latency / short-slice deadline preference: newly woken QOS_LATENCY_SLA preempts mid-slice QOS_INTERACTIVE
    core0.eevdfResetSlot(20)
    core0.eevdfResetSlot(22)
    core0.tcbs()[20].state = tcb.TaskState.Free
    core0.tcbs()[20].niceVal = i32(0)
    core0.tcbs()[20].enclave = wlm.EnclaveTag.defaultInteractive()
    core0.tcbs()[22].state = tcb.TaskState.Waiting
    core0.tcbs()[22].niceVal = i32(0)
    core0.tcbs()[22].enclave = wlm.EnclaveTag{qosClass: wlm.QOS_LATENCY_SLA, flags: 0, deadlineTicks: 2}
    core0.enqueueReadySlot(20)
    // Run interactive for 5 ticks so it is mid-slice (tick 1 of its 2nd 4-tick slice)
    for tk in 0..5 {
        match core0.popReadySlot() {
            Some(s) {
                if s != 20 { return 3110 }
                core0.eevdfAccountTick(s, 1)
                core0.enqueueReadySlot(s)
            }
            None { return 3111 }
        }
    }
    // Now wake QOS_LATENCY_SLA (Waiting -> Ready); it must immediately preempt mid-slice interactive!
    let preBefore = core0.eevdfPreempts
    core0.enqueueReadySlot(22)
    match core0.popReadySlot() {
        Some(s) { if s != 22 { return 3112 } }
        None    { return 3113 }
    }
    if core0.eevdfPreempts != preBefore + 1 { return 3114 }
    while true { match core0.popReadySlot() { Some(_) {} None { break } } }

    // (c) Work-conserving behavior: lone QOS_BATCH_BG runs 50/50 ticks
    core0.eevdfResetSlot(21)
    core0.tcbs()[21].state = tcb.TaskState.Free
    core0.tcbs()[21].niceVal = i32(19)
    core0.tcbs()[21].enclave = wlm.EnclaveTag{qosClass: wlm.QOS_BATCH_BG, flags: 0, deadlineTicks: 0}
    core0.enqueueReadySlot(21)
    for tk in 0..50 {
        match core0.popReadySlot() {
            Some(s) {
                if s != 21 { return 3115 }
                core0.eevdfAccountTick(s, 1)
                core0.enqueueReadySlot(s)
            }
            None { return 3116 }
        }
    }
    while true { match core0.popReadySlot() { Some(_) {} None { break } } }

    // (d) QOS_CRITICAL_SYS prompt dispatch under saturation + dynamic slot (>= 256) zero-leak
    core0.eevdfResetSlot(20)
    core0.eevdfResetSlot(22)
    core0.eevdfResetSlot(23)
    core0.tcbs()[20].state = tcb.TaskState.Free
    core0.tcbs()[22].state = tcb.TaskState.Free
    core0.tcbs()[23].state = tcb.TaskState.Free
    core0.tcbs()[20].enclave = wlm.EnclaveTag.defaultInteractive()
    core0.tcbs()[22].enclave = wlm.EnclaveTag{qosClass: wlm.QOS_LATENCY_SLA, flags: 0, deadlineTicks: 1}
    core0.tcbs()[23].enclave = wlm.EnclaveTag.criticalSys()
    core0.enqueueReadySlot(20)
    core0.enqueueReadySlot(22)
    core0.enqueueReadySlot(23)
    match core0.popReadySlot() { Some(s) { if s != 23 { return 3117 } } None { return 3118 } }
    while true { match core0.popReadySlot() { Some(_) {} None { break } } }

    // Dynamic slot (>= 256) test with schedQueuesPhys + eevdfDirPhys + reclaimDynamicTcbSlabs zero-leak
    let savedMaxCap = core0.tcbMaxCap
    let savedActiveCnt = core0.activeTaskCount
    core0.tcbMaxCap = u16(512)
    core0.activeTaskCount = u32(0)
    if !core0.ensureTcbSlot(pm, 260) { return 3119 }
    if core0.schedQueuesPhys == 0 || core0.eevdfDirPhys == 0 { return 3120 }
    core0.tcbPtr(260)[0].state = tcb.TaskState.Free
    core0.tcbPtr(260)[0].niceVal = i32(0)
    core0.tcbPtr(260)[0].enclave = wlm.EnclaveTag{qosClass: wlm.QOS_LATENCY_SLA, flags: 0, deadlineTicks: 1}
    core0.enqueueReadySlot(20)
    core0.enqueueReadySlot(260)
    match core0.popReadySlot() { Some(s) { if s != 260 { return 3121 } } None { return 3122 } }
    core0.eevdfAccountTick(260, 1)
    core0.tcbPtr(260)[0].state = tcb.TaskState.Free
    core0.eevdfRemoveSlot(260)
    while true { match core0.popReadySlot() { Some(_) {} None { break } } }
    for sl in 20..24 {
        core0.tcbs()[sl].state = tcb.TaskState.Free
        core0.eevdfResetSlot(u16(sl))
    }
    core0.reclaimDynamicTcbSlabs(pm)
    core0.tcbMaxCap = savedMaxCap
    core0.activeTaskCount = savedActiveCnt
    if core0.schedQueuesPhys != 0 || core0.eevdfDirPhys != 0 { return 3123 }
    if core0.pool.livePages() != baseline { return 3124 }
    return 0
}

fn runStep32(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    // Step 32: IPC Weight / Enclave Donation Host Test
    // (a) Direct eevdfDonateTo boosts QOS_BATCH_BG server above QOS_INTERACTIVE hog & eevdfClearDonation unwinds
    // (b) Exact leak-proof eevdfSyncLexFsDonation across local + remote cross-core callers & full drain to 0
    // (c) Lease-bounded eevdfDonateLeaseTo auto-expires after N ticks even without reply
    // (d) /proc/<pid>/enclave + /proc/lexkernel telemetry + 0 leaked frames
    let baseline = core0.pool.livePages()
    while true { match core0.popReadySlot() { Some(_) {} None { break } } }
    core0.eevdfVclock = 0
    core0.eevdfTotalWeight = 0
    core0.eevdfContinueSlotPlus1 = 0
    core0.eevdfPreemptCandPlus1 = 0
    let donStart = core0.eevdfDonations

    for sl in 20..24 {
        core0.eevdfResetSlot(u16(sl))
        core0.tcbs()[sl].state = tcb.TaskState.Free
        core0.tcbs()[sl].niceVal = i32(0)
        core0.tcbs()[sl].id = u16(3200 + sl)
        core0.tcbs()[sl].generation = u16(10 + sl)
        core0.tcbs()[sl].cont = tcb.SyscallCont.None
    }

    // (a) Direct donation: slot 20 = INTERACTIVE hog (w=1024), slot 21 = BATCH_BG server (w=128)
    core0.tcbs()[20].enclave = wlm.EnclaveTag.defaultInteractive()
    core0.tcbs()[21].enclave = wlm.EnclaveTag{qosClass: wlm.QOS_BATCH_BG, flags: 0, deadlineTicks: 0}
    core0.enqueueReadySlot(20)
    core0.enqueueReadySlot(21)
    // Run 6 ticks so INTERACTIVE runs 4 ticks, BATCH_BG runs 1 tick (vruntime=8192), then INTERACTIVE runs 1 tick mid-slice (vruntime=5120)
    for _tk in 0..6 {
        match core0.popReadySlot() {
            Some(s) {
                core0.eevdfAccountTick(s, 1)
                core0.enqueueReadySlot(s)
            }
            None { return 3202 }
        }
    }
    // Verify BATCH_BG server (vruntime=8192) is behind INTERACTIVE hog (vruntime=5120) before donation
    if core0.eevdfEntPtrRo(21)[0].vruntime <= core0.eevdfEntPtrRo(20)[0].vruntime { return 3201 }
    if core0.eevdfTotalWeight != u64(1024 + 128) { return 3203 }

    // Boost BATCH_BG server with QOS_LATENCY_SLA donor (w=4096, slice=2)
    core0.eevdfDonateTo(21, u64(wlm.WLM_WEIGHT_SLA), wlm.WLM_SLICE_SLA)
    if core0.eevdfEntPtrRo(21)[0].donatedWeight != u16(4096 - 128) { return 3204 }
    if core0.eevdfSlotWeight(21) != u64(4096) || core0.eevdfSlotSlice(21) != u16(2) { return 3205 }
    if core0.eevdfTotalWeight != u64(1024 + 4096) { return 3206 }
    if core0.eevdfDonations != donStart + 1 { return 3207 }

    // Boosted server must beat mid-slice interactive hog immediately
    match core0.popReadySlot() {
        Some(s) {
            if s != 21 { return 3208 }
            core0.eevdfAccountTick(s, 1)
            core0.enqueueReadySlot(s)
        }
        None { return 3209 }
    }

    // Clear donation -> restores base weight=128, slice=8, totalWeight=1152
    core0.eevdfClearDonation(21)
    if core0.eevdfEntPtrRo(21)[0].donatedWeight != u16(0) || core0.eevdfEntPtrRo(21)[0].donatedSlice != u16(0) { return 3210 }
    if core0.eevdfSlotWeight(21) != u64(128) || core0.eevdfSlotSlice(21) != u16(8) { return 3211 }
    if core0.eevdfTotalWeight != u64(1024 + 128) { return 3212 }
    match core0.popReadySlot() {
        Some(s) { if s != 20 { return 3213 } }
        None    { return 3214 }
    }
    while true { match core0.popReadySlot() { Some(_) {} None { break } } }

    // (b) Exact leak-proof eevdfSyncLexFsDonation across local + cross-core callers
    if !core0.lexfs.ensureChanState(mut &core0.pool, pm) { return 3215 }
    core0.lexfs.mounted = byte(1)
    core0.lexfs.serverTcbIdx = byte(21)
    core0.lexfs.serverGen = core0.tcbs()[21].generation
    core0.tcbs()[21].state = tcb.TaskState.Free
    core0.enqueueReadySlot(21)

    // Local callers: slot 22 (LATENCY_SLA, w=4096, sl=2) & slot 23 (INTERACTIVE, w=1024, sl=4)
    core0.tcbs()[22].enclave = wlm.EnclaveTag{qosClass: wlm.QOS_LATENCY_SLA, flags: 0, deadlineTicks: 2}
    core0.tcbs()[22].state = tcb.TaskState.Waiting
    core0.tcbs()[22].cont = tcb.SyscallCont.LexFsClientWait
    core0.tcbs()[23].enclave = wlm.EnclaveTag.defaultInteractive()
    core0.tcbs()[23].state = tcb.TaskState.Waiting
    core0.tcbs()[23].cont = tcb.SyscallCont.LexFsClientWait

    let cs0 = core0.lexfs.allocChanSlot()
    let cs1 = core0.lexfs.allocChanSlot()
    if cs0 < 0 || cs1 < 0 { return 3216 }
    let ch = pm.sliceMut[lexfs.LexFsChanState](core0.lexfs.chanPagesPhys, 1)
    ch[0].slots[cs0] = lexfs.emptyReq()
    ch[0].slots[cs0].used = true
    ch[0].slots[cs0].tcbIdx = byte(22)
    ch[0].slots[cs0].clientGen = core0.tcbs()[22].generation
    ch[0].slots[cs1] = lexfs.emptyReq()
    ch[0].slots[cs1].used = true
    ch[0].slots[cs1].tcbIdx = byte(23)
    ch[0].slots[cs1].clientGen = core0.tcbs()[23].generation

    // Also push a cross-core remote caller waiter with weight=5096, slice=1
    var remReq = lexfs.emptyReq()
    remReq.used = true
    remReq.proxyCorePlus1 = byte(2)
    remReq.donorWeight = u16(5096)
    remReq.donorSlice = u16(1)
    if !core0.lexfs.pushWaiterRemote(mut &core0.pool, pm, &remReq, u16(1), u64(0x10001), 0) { return 3217 }

    // Step b1: remote 5096 wins max
    core0.eevdfSyncLexFsSlot(0, pm)
    if core0.eevdfEntPtrRo(21)[0].donatedWeight != u16(5096 - 128) || core0.eevdfSlotSlice(21) != u16(1) { return 3218 }

    // Step b2: pop remote waiter -> drops cleanly to local SLA 4096 (slice=2)
    var popped = lexfs.emptyReq()
    var popMeta: u64 = 0
    if !core0.lexfs.popWaiter(mut &core0.pool, pm, mut &popped, mut &popMeta) { return 3219 }
    core0.eevdfSyncLexFsSlot(0, pm)
    if core0.eevdfEntPtrRo(21)[0].donatedWeight != u16(4096 - 128) || core0.eevdfSlotSlice(21) != u16(2) { return 3220 }

    // Format /proc/<pid>/enclave while boosted and verify it contains donated=3968
    let encBuf = pm.sliceMut[byte](STAGE4_DATA_PHYS, 1024)
    for i in 0..1024 { encBuf[i] = 0 }
    let eLen = procfs.formatFile(core0, procfs.PROC_P_ENCLAVE, core0.tcbs()[21].id, mut &encBuf[0..1024])
    if eLen <= 0 { return 3221 }

    // Step b3: complete SLA slot -> drops cleanly to local INTERACTIVE 1024 (slice=4)
    ch[0].slots[cs0].used = false
    core0.lexfs.freeChanSlot(cs0)
    core0.eevdfSyncLexFsSlot(0, pm)
    if core0.eevdfEntPtrRo(21)[0].donatedWeight != u16(1024 - 128) || core0.eevdfSlotSlice(21) != u16(4) { return 3222 }

    // Step b4: complete last slot -> drains to exact 0
    ch[0].slots[cs1].used = false
    core0.lexfs.freeChanSlot(cs1)
    core0.eevdfSyncLexFsSlot(0, pm)
    if core0.eevdfEntPtrRo(21)[0].donatedWeight != u16(0) || core0.eevdfEntPtrRo(21)[0].donatedSlice != u16(0) { return 3223 }
    if core0.eevdfSlotWeight(21) != u64(128) || core0.eevdfSlotSlice(21) != u16(8) { return 3224 }

    core0.lexfs.freeChanState(mut &core0.pool, pm)
    core0.lexfs.mounted = byte(0)

    // (c) Lease-bounded donation auto-expires cleanly after 3 ticks even without reply
    core0.eevdfDonateLeaseTo(21, u64(wlm.WLM_WEIGHT_SLA), wlm.WLM_SLICE_SLA, u16(3))
    if core0.eevdfEntPtrRo(21)[0].donatedWeight != u16(4096 - 128) || core0.eevdfEntPtrRo(21)[0].donatedLeaseTicks != u16(3) { return 3225 }
    core0.eevdfAccountTick(21, 1)
    if core0.eevdfEntPtrRo(21)[0].donatedWeight != u16(4096 - 128) || core0.eevdfEntPtrRo(21)[0].donatedLeaseTicks != u16(2) { return 3226 }
    core0.eevdfAccountTick(21, 1)
    if core0.eevdfEntPtrRo(21)[0].donatedWeight != u16(4096 - 128) || core0.eevdfEntPtrRo(21)[0].donatedLeaseTicks != u16(1) { return 3227 }
    core0.eevdfAccountTick(21, 1)
    if core0.eevdfEntPtrRo(21)[0].donatedWeight != u16(0) || core0.eevdfEntPtrRo(21)[0].donatedSlice != u16(0) || core0.eevdfEntPtrRo(21)[0].donatedLeaseTicks != u16(0) { return 3228 }
    if core0.eevdfSlotWeight(21) != u64(128) || core0.eevdfSlotSlice(21) != u16(8) { return 3229 }

    // Format /proc/lexkernel into STAGE4_DATA_PHYS + 1024 for C driver substring assertions
    let lkBuf = pm.sliceMut[byte](STAGE4_DATA_PHYS + 1024, 2048)
    for i in 0..2048 { lkBuf[i] = 0 }
    let lkLen = procfs.formatFile(core0, procfs.PROC_G_LEXKERNEL, 0, mut &lkBuf[0..2048])
    if lkLen <= 0 { return 3230 }

    // Cleanup all test slots and verify zero leaked frames
    while true { match core0.popReadySlot() { Some(_) {} None { break } } }
    for sl in 20..24 {
        core0.tcbs()[sl].state = tcb.TaskState.Free
        core0.tcbs()[sl].cont = tcb.SyscallCont.None
        core0.eevdfResetSlot(u16(sl))
    }
    if core0.eevdfTotalWeight != 0 { return 3231 }
    if core0.pool.livePages() != baseline { return 3232 }
    return 0
}

fn runStep33(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    // Step 33: Ring-3 Resource Manager Host Test
    // (a) /dev/lexres_test mount registration & longest-prefix match (/dev root still -EBUSY)
    // (b) OP_IOCTL header/data arena packing & round-trip copy
    // (c) LEXFS_WAKE_F_POLL_READY readiness cache, OP_POLL inflight dedup & epoll wakeup
    // (d) Clean unmount, immediate re-mount without lexfsId collision & 0 leaked frames
    let savedPool = core0.pool
    let prevMt = core0.mountTablePhys
    var fsPool = pmm.FramePool.init(savedPool.bumpNext, savedPool.bumpEnd)
    fsPool.enableCow(pm)
    if fsPool.refBase == 0 { return 3300 }
    core0.pool = fsPool
    let baseline = core0.pool.livePages()

    // Allocate temporary 2-page MountTable and 8-page scratch for resolvePath
    let mtPhys = match core0.pool.allocContiguousZeroed(pm, 2) {
        Some(p) { p }
        None    { return 3301 }
    }
    let scPhys = match core0.pool.allocContiguousZeroed(pm, 8) {
        Some(p) { p }
        None    { return 3302 }
    }
    vfs.initMountTable(mtPhys, pm, false)
    core0.mountTablePhys = mtPhys

    // (a) /dev root must return -EBUSY (-16), while /dev/lexres_test mounts cleanly
    let devRoot: &str = "/dev"
    if vfs.mountRegisterLexFs(mut &core0.pool, mtPhys, pm, devRoot.bytes(), 0, 1, 1, lexfs.LEXFS_MOUNT_F_RESMGR | lexfs.LEXFS_MOUNT_F_V4, u32(0)) != -16 {
        return 3303
    }
    let devRes: &str = "/dev/lexres_test"
    let lid = vfs.mountRegisterLexFs(mut &core0.pool, mtPhys, pm, devRes.bytes(), 0, 1, 1, lexfs.LEXFS_MOUNT_F_RESMGR | lexfs.LEXFS_MOUNT_F_V4, u32(0))
    if lid < 0 { return 3304 }

    var me = vfs.emptyMountEntry()
    if !vfs.mountLookupLongest(mtPhys, pm, devRes.bytes(), mut &me) { return 3305 }
    if me.kind != vfs.MOUNT_LEXFS || i32(me.lexfsId) != lid || (me.flags & lexfs.LEXFS_MOUNT_F_RESMGR) == 0 || me.pathLen != u16(16) {
        return 3306
    }
    let devSub: &str = "/dev/lexres_test/ctl"
    if !vfs.mountLookupLongest(mtPhys, pm, devSub.bytes(), mut &me) || me.kind != vfs.MOUNT_LEXFS || i32(me.lexfsId) != lid {
        return 3307
    }
    let devNull: &str = "/dev/null"
    if !vfs.mountLookupLongest(mtPhys, pm, devNull.bytes(), mut &me) || me.kind != vfs.MOUNT_DEVTMPFS {
        return 3308
    }
    // resolvePath must resolve /dev/lexres_test without an initramfs/devtmpfs VfsNode
    var resOut: [64]byte = [0; 64]
    let rlen = core0.vfs.resolvePath(pm, scPhys, devRes.bytes(), true, true, mtPhys, mut &resOut)
    if rlen != 16 { return 3309 }

    // (b) Extra CoreLexFs slot 1 + SHM + OP_IOCTL packing + data arena copy
    if !core0.ensureLexFsSlot(pm, 1) { return 3310 }
    let cr3 = match vm.newUserPml4(mut &core0.pool, pm, KERNEL_CR3_PHYS) {
        Ok(c)  { c }
        Err(_) { return 3311 }
    }
    let shmVa: u64    = 0x0000_5000_0000
    let dataVa: u64   = 0x0000_5010_0000
    let clientVa: u64 = 0x0000_5020_0000
    for p in 0..lexfs.LEXFS_SHM_PAGES {
        let f = match core0.pool.allocZeroed(pm) { Some(x) { x } None { return 3312 } }
        match vm.mapUserPage(mut &core0.pool, pm, cr3, shmVa + u64(p) * pmm.PAGE_SIZE, f, vm.PTE_WRITABLE | vm.PTE_SHARED | vm.PTE_NX) {
            Ok(_) {}
            Err(_) { return 3312 }
        }
    }
    let dataF = match core0.pool.allocZeroed(pm) { Some(x) { x } None { return 3313 } }
    match vm.mapUserPage(mut &core0.pool, pm, cr3, dataVa, dataF, vm.PTE_WRITABLE | vm.PTE_NX) {
        Ok(_) {}
        Err(_) { return 3313 }
    }
    let cliF = match core0.pool.allocZeroed(pm) { Some(x) { x } None { return 3314 } }
    match vm.mapUserPage(mut &core0.pool, pm, cr3, clientVa, cliF, vm.PTE_WRITABLE | vm.PTE_NX) {
        Ok(_) {}
        Err(_) { return 3314 }
    }

    let fss = arch.virtSliceMut[lexfs.CoreLexFs](core0.lexfsSlotVa(1), 1)
    if !fss[0].pinShmPages(mut &core0.pool, pm, cr3, shmVa) { return 3315 }
    if !fss[0].ensureChanState(mut &core0.pool, pm) { return 3316 }
    fss[0].mounted = byte(1)
    fss[0].lexfsId = u16(lid)
    fss[0].mountFlags = byte(lexfs.LEXFS_MOUNT_F_RESMGR | lexfs.LEXFS_MOUNT_F_V4)
    fss[0].dataArenaVa = dataVa
    fss[0].serverTcbIdx = byte(21)
    core0.tcbs()[21].regs.cr3 = cr3

    // Pack an _IOWR ioctl payload (8 bytes: 0x11223344, 0x55667788) and copy into slot 0 data arena
    var inPay: [8]byte = [0; 8]
    ring.putU32LE(mut &inPay, 0, 0x11223344)
    ring.putU32LE(mut &inPay, 4, 0x55667788)
    if !uaccess.copyToUser(mut &core0.pool, pm, cr3, clientVa, &inPay) { return 3317 }
    let cSlot = fss[0].allocChanSlot()
    if cSlot != 0 { return 3318 }
    if !lexfs.slotDataCopyUser(&fss[0], mut &core0.pool, pm, cSlot, cr3, cr3, clientVa, 8, false, scPhys) { return 3319 }
    let iocCmd: u64 = 0xc0084c04 // _IOWR('L', 4, uint64_t)
    if !lexfs.writeSlotReqToShm(mut &fss[0], mut &core0.pool, pm, cSlot, cr3, lexfs.OP_IOCTL, 2, 42, iocCmd, 8, 3, false, 100, 0, 3, clientVa) {
        return 3320
    }
    let sh = fss[0].slotHdr(pm, cSlot)
    if sh.op != lexfs.OP_IOCTL || sh.ino != 42 || sh.offset != iocCmd || sh.length != 8 || sh.mode != 3 {
        return 3321
    }
    var gotPay: [8]byte = [0; 8]
    if lexfs.slotDataReadBytes(&fss[0], pm, cSlot, cr3, mut &gotPay) != 8 { return 3322 }
    if ring.getU32LE(&gotPay, 0) != 0x11223344 || ring.getU32LE(&gotPay, 4) != 0x55667788 { return 3323 }
    fss[0].freeChanSlot(cSlot)

    // (c) Readiness cache, OP_POLL inflight dedup & LEXFS_WAKE_F_POLL_READY + epoll notification
    if fdops.lexfsPollEventsByLid(core0, pm, u16(lid), 42) != 0 { return 3324 }
    let cs = pm.sliceMut[lexfs.LexFsChanState](fss[0].chanPagesPhys, 1)
    if !lexfs.resPollTryMarkInflight(mut &cs[0], 42) { return 3325 }
    if lexfs.resPollTryMarkInflight(mut &cs[0], 42) { return 3326 } // dedup must reject 2nd inflight
    lexfs.resPollClearInflight(mut &cs[0], 42)

    let epIdx = core0.allocEpollSlot(pm)
    if epIdx < 0 { return 3327 }
    let wNode = core0.allocEpollWatch(pm)
    if wNode < 0 { return 3328 }
    let rid: u32 = fdops.LEXFS_RES_RID_FLAG | (u32(1) << 24) | (u32(lid) << 16) | u32(42)
    core0.epollWatchPtr(pm, wNode)[0].resKind = tcb.FD_LEXFS_FILE
    core0.epollWatchPtr(pm, wNode)[0].ownerCore = byte(0)
    core0.epollWatchPtr(pm, wNode)[0].events = fdops.POLLIN
    core0.epollWatchPtr(pm, wNode)[0].resId = rid
    core0.linkEpollInstNode(pm, epIdx, wNode)
    let wGen = core0.epollWatchPtr(pm, wNode)[0].watchGen
    let _whOk = fdops.attachLocalWaitHead(core0, pm, tcb.FD_LEXFS_FILE, rid, byte(0), wNode, wGen)
    if core0.epollPtr(pm, epIdx)[0].readyHead >= 0 { return 3329 }

    // Push LEXFS_WAKE_F_POLL_READY token with POLLIN | POLLOUT for ino=42
    let tok: u64 = lexfs.LEXFS_WAKE_F_POLL_READY | (u64(fdops.POLLIN | fdops.POLLOUT) << 32) | u64(42)
    if (tok & lexfs.LEXFS_WAKE_F_POLL_READY) == 0 { return 3330 }
    let wIno = u32(tok & 0xffff_ffff)
    let wRev = u16((tok >> 32) & 0xffff)
    lexfs.resReadySet(mut &cs[0], u64(wIno), wRev)
    fdops.notifyLexFsResEpoll(core0, pm, 1, wIno, u32(wRev))
    if fdops.lexfsPollEventsByLid(core0, pm, u16(lid), 42) != (fdops.POLLIN | fdops.POLLOUT) { return 3331 }
    if core0.epollPtr(pm, epIdx)[0].readyHead != wNode { return 3332 }

    // (d) Clean unmount & immediate re-mount without lexfsId collision + 0 leaked frames
    fdops.detachLocalWaitHead(core0, pm, tcb.FD_LEXFS_FILE, rid, byte(0), wNode, wGen)
    core0.unlinkAndFreeEpollNode(pm, wNode)
    core0.epollPtr(pm, epIdx)[0].used = false
    core0.epollPtr(pm, epIdx)[0].refCount = byte(0)
    core0.maybeFreeEpollChunks(pm)

    proc.cleanupLexFsServer(core0, pm, 21)
    if core0.extraLexFsSlots[0] != 0 { return 3333 }
    if fdops.lexfsPollEventsByLid(core0, pm, u16(lid), 42) != (fdops.POLLHUP | fdops.POLLERR) { return 3334 }
    if !vfs.mountLookupLongest(mtPhys, pm, devRes.bytes(), mut &me) || me.kind != vfs.MOUNT_DEVTMPFS { return 3335 }

    // Re-mount /dev/lexres_test immediately and verify clean registration + unregister
    let lid2 = vfs.mountRegisterLexFs(mut &core0.pool, mtPhys, pm, devRes.bytes(), 0, 1, 2, lexfs.LEXFS_MOUNT_F_RESMGR, u32(0))
    if lid2 < 0 { return 3336 }
    vfs.mountUnregisterLexFs(mtPhys, pm, u16(lid2), false)

    // Free CR3, scratch, and MountTable; verify 0 leaked frames
    core0.tcbs()[21].regs.cr3 = u64(0)
    let _fcr3 = vm.freeUserAddressSpace(mut &core0.pool, pm, cr3)
    for p in 0..8 { core0.pool.freeFrame(pm, scPhys + u64(p) * pmm.PAGE_SIZE) }
    for p in 0..2 { core0.pool.freeFrame(pm, mtPhys + u64(p) * pmm.PAGE_SIZE) }
    core0.mountTablePhys = prevMt
    let leakCheck = core0.pool.livePages()
    core0.pool = savedPool
    if leakCheck != baseline { return 3337 }
    return 0
}

fn s34GetU16BE(buf: &[byte], off: int): u16 {
    return (u16(buf[off]) << 8) | u16(buf[off + 1])
}

fn s34PutU16BE(buf: mut &[byte], off: int, v: u16) {
    buf[off + 0] = byte((v >> 8) & 0xff)
    buf[off + 1] = byte(v & 0xff)
}

fn s34PutU32BE(buf: mut &[byte], off: int, v: u32) {
    buf[off + 0] = byte((v >> 24) & 0xff)
    buf[off + 1] = byte((v >> 16) & 0xff)
    buf[off + 2] = byte((v >> 8) & 0xff)
    buf[off + 3] = byte(v & 0xff)
}

fn s34OnesComp(initSum: u32, data: &[byte]): u32 {
    var sum = initSum
    var i = 0
    let n = len(data)
    while i + 1 < n {
        sum += (u32(data[i]) << 8) | u32(data[i + 1])
        i += 2
    }
    if i < n { sum += (u32(data[i]) << 8) }
    return sum
}

fn s34FinishCsum(sIn: u32): u16 {
    var s = sIn
    while (s >> 16) != 0 { s = (s & 0xffff) + (s >> 16) }
    return u16((~s) & 0xffff)
}

fn s34WriteEthV6Hdr(
    pkt: mut &[byte],
    dstMac: &[byte],
    srcMac: &[byte],
    srcIp6: net.Ipv6Addr,
    dstIp6: net.Ipv6Addr,
    nextHdr: byte,
    payLen: int,
    hopLim: byte
) {
    for i in 0..6 {
        pkt[i]     = dstMac[i]
        pkt[6 + i] = srcMac[i]
    }
    s34PutU16BE(pkt, 12, net.ETHERTYPE_IPV6)
    pkt[14] = 0x60; pkt[15] = 0; pkt[16] = 0; pkt[17] = 0
    s34PutU16BE(pkt, 18, u16(payLen))
    pkt[20] = nextHdr
    pkt[21] = hopLim
    net.ipv6WriteBytes(pkt, 22, srcIp6)
    net.ipv6WriteBytes(pkt, 38, dstIp6)
}

fn s34BridgePushRx(pm: arch.PhysMapper, ctrlPhys: u64, rxPages: &[u64], frame: &[byte]) {
    let ctrl = pm.sliceMut[net.NetBridgeCtrl](ctrlPhys, 1)
    let rxT  = ctrl[0].rxTail
    let slot = rxT & 3
    let slotPhys = rxPages[int(slot >> 1)] + u64((slot & 1) * 2048)
    let flen = len(frame)
    let lw = pm.sliceMut[u32](slotPhys, 1)
    lw[0] = u32(flen)
    let dst = pm.sliceMut[byte](slotPhys + 16, flen)
    for i in 0..flen { dst[i] = frame[i] }
    arch.storeReleaseU32(mut &ctrl[0].rxTail, rxT +% 1)
}

fn s34BridgePopTx(pm: arch.PhysMapper, ctrlPhys: u64, txPages: &[u64], outBuf: mut &[byte]): int {
    let ctrl = pm.sliceMut[net.NetBridgeCtrl](ctrlPhys, 1)
    let txT  = arch.loadAcquireU32(&ctrl[0].txTail)
    let txH  = ctrl[0].txHead
    if txH == txT { return -1 }
    let slot = txH & 3
    let slotPhys = txPages[int(slot >> 1)] + u64((slot & 1) * 2048)
    let flen = int(pm.sliceMut[u32](slotPhys, 1)[0])
    let src  = pm.sliceMut[byte](slotPhys + 16, flen)
    let take = if flen < len(outBuf) { flen } else { len(outBuf) }
    for i in 0..take { outBuf[i] = src[i] }
    arch.storeReleaseU32(mut &ctrl[0].txHead, txH +% 1)
    return flen
}

fn s34TestAddrAndCsum(): i32 {
    let z6 = net.ipv6Zero()
    if !z6.isUnspecified() || z6.isLoopback() || z6.isLinkLocal() || z6.isMulticast() || z6.isV4Mapped() {
        return 3401
    }
    let lb6 = net.ipv6Loopback()
    if !lb6.isLoopback() || lb6.isUnspecified() || lb6.b[15] != 1 { return 3402 }
    let v4m = net.ipv6FromV4(net.LOOPBACK_IP)
    if !v4m.isV4Mapped() || v4m.toV4() != net.LOOPBACK_IP || v4m.b[10] != 0xff || v4m.b[11] != 0xff || v4m.b[12] != 127 || v4m.b[15] != 1 {
        return 3403
    }
    var myMac: [6]byte = [0; 6]
    myMac[0] = 0x52; myMac[1] = 0x54; myMac[2] = 0x00; myMac[3] = 0x12; myMac[4] = 0x34; myMac[5] = 0x56
    let ll6 = net.ipv6FromMacEui64(&myMac)
    if !ll6.isLinkLocal() || ll6.b[0] != 0xfe || ll6.b[1] != 0x80 ||
       ll6.b[8] != 0x50 || ll6.b[9] != 0x54 || ll6.b[10] != 0x00 ||
       ll6.b[11] != 0xff || ll6.b[12] != 0xfe || ll6.b[13] != 0x12 ||
       ll6.b[14] != 0x34 || ll6.b[15] != 0x56 {
        return 3404
    }
    let sn6 = ll6.solicitedNode()
    if !sn6.isMulticast() || sn6.b[0] != 0xff || sn6.b[1] != 0x02 || sn6.b[11] != 0x01 ||
       sn6.b[12] != 0xff || sn6.b[13] != 0x12 || sn6.b[14] != 0x34 || sn6.b[15] != 0x56 {
        return 3405
    }
    var snMac: [6]byte = [0; 6]
    net.ipv6MulticastMac(sn6, mut &snMac)
    if snMac[0] != 0x33 || snMac[1] != 0x33 || snMac[2] != 0xff ||
       snMac[3] != 0x12 || snMac[4] != 0x34 || snMac[5] != 0x56 {
        return 3406
    }
    let pfx = net.ipv6FromU64BE(0x2001_0db8_abcd_0001, 0)
    let slaac = net.ipv6SlaacFromPrefix(pfx, &myMac)
    if !net.ipv6PrefixMatch(slaac, pfx, 64) || slaac.b[8] != 0x50 || slaac.b[15] != 0x56 {
        return 3407
    }
    let otherPfx = net.ipv6FromU64BE(0x2001_0db8_abcd_0002, 0)
    if net.ipv6PrefixMatch(slaac, otherPfx, 64) || !net.ipv6PrefixMatch(slaac, otherPfx, 48) {
        return 3408
    }

    let cSrc = net.ipv6FromU64BE(0x2001_0db8_0000_0000, 1)
    let cDst = net.ipv6FromU64BE(0x2001_0db8_0000_0000, 2)
    // 0x2001+0x0db8+1 + 0x2001+0x0db8+2 + 20 + 6 = 0x5b75 + 0x1a = 0x5b8f
    if net.tcp6PseudoChecksum(cSrc, cDst, 20) != u16(0x5b8f) { return 3409 }
    // UDP proto=17 (+11 over TCP) = 0x5b9a
    if net.udp6PseudoChecksum(cSrc, cDst, 20) != u16(0x5b9a) { return 3410 }
    var icmpPay: [12]byte = [0; 12]
    icmpPay[0] = net.ICMPV6_ECHO_REQUEST
    icmpPay[4] = 0x12; icmpPay[5] = 0x34; icmpPay[6] = 0x00; icmpPay[7] = 0x01
    icmpPay[8] = 0x41; icmpPay[9] = 0x42; icmpPay[10] = 0x43; icmpPay[11] = 0x44
    let ck = net.icmpv6Checksum(cSrc, cDst, &icmpPay)
    if ck == 0 { return 3411 }
    s34PutU16BE(mut &icmpPay, 2, ck)
    if net.icmpv6Checksum(cSrc, cDst, &icmpPay) != 0 { return 3412 }
    return 0
}

fn s34TestNdpAndIcmp(
    core0: mut &tcb.CoreLocal,
    pm: arch.PhysMapper,
    ctrlPhys: u64,
    txPages: &[u64],
    rxPages: &[u64]
): i32 {
    var myMac: [6]byte = [0; 6]
    myMac[0] = 0x52; myMac[1] = 0x54; myMac[2] = 0x00; myMac[3] = 0x12; myMac[4] = 0x34; myMac[5] = 0x56
    let ll6 = net.ipv6FromMacEui64(&myMac)
    let pfx = net.ipv6FromU64BE(0x2001_0db8_abcd_0001, 0)
    let slaac = net.ipv6SlaacFromPrefix(pfx, &myMac)

    var txBuf: [128]byte = [0; 128]
    let f0 = s34BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    let f1 = s34BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    let f2 = s34BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if f0 != 42 || f1 != 42 || f2 != 70 { return 3415 }
    if s34GetU16BE(&txBuf, 12) != net.ETHERTYPE_IPV6 || txBuf[20] != net.IP_PROTO_ICMPV6 || txBuf[21] != 255 {
        return 3416
    }
    if txBuf[54] != net.ICMPV6_ROUTER_SOL || txBuf[62] != 1 || txBuf[63] != 1 { return 3417 }
    let rsSrc = net.ipv6FromBytes(&txBuf, 22)
    let rsDst = net.ipv6FromBytes(&txBuf, 38)
    if !net.ipv6Eq(rsSrc, ll6) || !net.ipv6Eq(rsDst, net.ipv6AllRoutersMulticast()) { return 3418 }
    if net.icmpv6Checksum(rsSrc, rsDst, &txBuf[54..70]) != 0 { return 3419 }

    // Inject RA (type 134) from fe80::1 advertising 2001:db8:abcd:1::/64
    var rtrMac: [6]byte = [0; 6]
    rtrMac[0] = 0xaa; rtrMac[1] = 0xbb; rtrMac[2] = 0xcc; rtrMac[3] = 0xdd; rtrMac[4] = 0xee; rtrMac[5] = 0x01
    let rtrLl = net.ipv6FromU64BE(0xfe80_0000_0000_0000, 1)
    var mcastAllMac: [6]byte = [0; 6]
    net.ipv6MulticastMac(net.ipv6AllNodesMulticast(), mut &mcastAllMac)
    var frame: [110]byte = [0; 110]
    s34WriteEthV6Hdr(mut &frame, &mcastAllMac, &rtrMac, rtrLl, net.ipv6AllNodesMulticast(), net.IP_PROTO_ICMPV6, 56, 255)
    frame[54] = net.ICMPV6_ROUTER_ADV
    frame[58] = 64
    s34PutU16BE(mut &frame, 60, 1800)
    frame[70] = 1; frame[71] = 1
    for i in 0..6 { frame[72 + i] = rtrMac[i] }
    frame[78] = 3; frame[79] = 4; frame[80] = 64; frame[81] = 0xc0
    s34PutU32BE(mut &frame, 82, 3600)
    s34PutU32BE(mut &frame, 86, 1800)
    net.ipv6WriteBytes(mut &frame, 94, pfx)
    s34PutU16BE(mut &frame, 56, net.icmpv6Checksum(rtrLl, net.ipv6AllNodesMulticast(), &frame[54..110]))
    s34BridgePushRx(pm, ctrlPhys, rxPages, &frame)
    if !core0.net.poll(mut &core0.pool, pm) { return 3420 }
    if !core0.net.hasSlaacIp6 || !net.ipv6Eq(core0.net.guestIp6, slaac) { return 3421 }
    if !core0.net.hasGatewayMac6 || !net.ipv6Eq(core0.net.gatewayIp6, rtrLl) || core0.net.gatewayMac6[5] != 0x01 {
        return 3422
    }

    // Inject ICMPv6 Echo Request -> Echo Reply
    let peerIp6 = net.ipv6FromU64BE(0x2001_0db8_abcd_0001, 0x99)
    var peerMac: [6]byte = [0; 6]
    peerMac[0] = 0xcc; peerMac[1] = 0xdd; peerMac[2] = 0xee; peerMac[3] = 0x00; peerMac[4] = 0x00; peerMac[5] = 0x99
    for i in 0..68 { frame[i] = 0 }
    s34WriteEthV6Hdr(mut &frame[0..68], &myMac, &peerMac, peerIp6, slaac, net.IP_PROTO_ICMPV6, 14, 64)
    frame[54] = net.ICMPV6_ECHO_REQUEST
    frame[58] = 0x00; frame[59] = 0x42; frame[60] = 0x00; frame[61] = 0x07
    frame[62] = 0x50; frame[63] = 0x49; frame[64] = 0x4e; frame[65] = 0x47; frame[66] = 0x36; frame[67] = 0x21
    s34PutU16BE(mut &frame[0..68], 56, net.icmpv6Checksum(peerIp6, slaac, &frame[54..68]))
    s34BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..68])
    let _p1 = core0.net.poll(mut &core0.pool, pm)
    let erLen = s34BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if erLen != 68 || txBuf[54] != net.ICMPV6_ECHO_REPLY || txBuf[55] != 0 || txBuf[62] != 0x50 || txBuf[67] != 0x21 {
        return 3423
    }
    if net.icmpv6Checksum(slaac, peerIp6, &txBuf[54..68]) != 0 { return 3424 }

    // Inject NDP Neighbor Solicitation -> Neighbor Advertisement
    let peer2Ip6 = net.ipv6FromU64BE(0x2001_0db8_abcd_0001, 0x77)
    peerMac[5] = 0x77
    let ourSn = slaac.solicitedNode()
    net.ipv6MulticastMac(ourSn, mut &mcastAllMac)
    for i in 0..86 { frame[i] = 0 }
    s34WriteEthV6Hdr(mut &frame[0..86], &mcastAllMac, &peerMac, peer2Ip6, ourSn, net.IP_PROTO_ICMPV6, 32, 255)
    frame[54] = net.ICMPV6_NEIGHBOR_SOL
    net.ipv6WriteBytes(mut &frame[0..86], 62, slaac)
    frame[78] = 1; frame[79] = 1
    for i in 0..6 { frame[80 + i] = peerMac[i] }
    s34PutU16BE(mut &frame[0..86], 56, net.icmpv6Checksum(peer2Ip6, ourSn, &frame[54..86]))
    s34BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..86])
    let _p2 = core0.net.poll(mut &core0.pool, pm)
    let naLen = s34BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if naLen != 86 || txBuf[21] != 255 || txBuf[54] != net.ICMPV6_NEIGHBOR_ADV || txBuf[58] != 0x60 {
        return 3425
    }
    if txBuf[78] != 2 || txBuf[79] != 1 || txBuf[80] != 0x52 || txBuf[85] != 0x56 { return 3426 }
    if net.icmpv6Checksum(slaac, peer2Ip6, &txBuf[54..86]) != 0 { return 3427 }
    return 0
}

fn s34TestDualStack(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    let z6 = net.ipv6Zero()
    let lb6 = net.ipv6Loopback()
    let v4m = net.ipv6FromV4(net.LOOPBACK_IP)
    var rBuf: [32]byte = [0; 32]

    let lstDual = core0.net.allocSocketV6(mut &core0.pool, pm, net.SOCK_KIND_TCP)
    if lstDual < 0 { return 3428 }
    if core0.net.bindSocket6(mut &core0.pool, pm, lstDual, z6, 9001) != 0 { return 3429 }
    core0.net.sockPtr(lstDual)[0].state = net.SOCK_LISTEN

    let cli6 = core0.net.allocSocketV6(mut &core0.pool, pm, net.SOCK_KIND_TCP)
    if cli6 < 0 { return 3430 }
    if core0.net.tcpConnect6(mut &core0.pool, pm, cli6, lb6, 9001) != 0 { return 3431 }
    let srv6 = core0.net.findReadyChild(lstDual)
    if srv6 < 0 || !core0.net.isIpv6Sock(srv6) || !core0.net.isIpv6Wire(srv6) { return 3432 }
    core0.net.sockPtr(srv6)[0].accepted = true
    let msgV6: &str = "hello-v6"
    if core0.net.tcpSendData(mut &core0.pool, pm, cli6, msgV6.bytes()) != 8 { return 3433 }
    if core0.net.tcpRead(pm, srv6, mut &rBuf) != 8 || rBuf[0] != 0x68 || rBuf[7] != 0x36 { return 3434 }

    let cli4 = core0.net.allocSocket(mut &core0.pool, pm)
    if cli4 < 0 { return 3435 }
    if core0.net.tcpConnect(mut &core0.pool, pm, cli4, net.LOOPBACK_IP, 9001) != 0 { return 3436 }
    let srv4on6 = core0.net.findReadyChild(lstDual)
    if srv4on6 < 0 || !core0.net.isIpv6Sock(srv4on6) || core0.net.isIpv6Wire(srv4on6) { return 3437 }
    if !net.ipv6Eq(core0.net.sockExtPtrRo(srv4on6)[0].remoteIp6, v4m) { return 3438 }
    core0.net.sockPtr(srv4on6)[0].accepted = true
    let msgDual: &str = "dual-v4"
    if core0.net.tcpSendData(mut &core0.pool, pm, cli4, msgDual.bytes()) != 7 { return 3439 }
    if core0.net.tcpRead(pm, srv4on6, mut &rBuf) != 7 || rBuf[0] != 0x64 || rBuf[6] != 0x34 { return 3440 }

    let lstV6Only = core0.net.allocSocketV6(mut &core0.pool, pm, net.SOCK_KIND_TCP)
    if lstV6Only < 0 { return 3441 }
    core0.net.setSockV6Only(lstV6Only, true)
    if core0.net.bindSocket6(mut &core0.pool, pm, lstV6Only, z6, 9002) != 0 { return 3442 }
    core0.net.sockPtr(lstV6Only)[0].state = net.SOCK_LISTEN
    let cli4Rej = core0.net.allocSocket(mut &core0.pool, pm)
    if cli4Rej < 0 { return 3443 }
    if core0.net.tcpConnect(mut &core0.pool, pm, cli4Rej, net.LOOPBACK_IP, 9002) != -111 { return 3444 }
    let cli6Only = core0.net.allocSocketV6(mut &core0.pool, pm, net.SOCK_KIND_TCP)
    if cli6Only < 0 { return 3445 }
    core0.net.setSockV6Only(cli6Only, true)
    if core0.net.tcpConnect6(mut &core0.pool, pm, cli6Only, v4m, 9001) != -101 { return 3446 }
    if core0.net.tcpConnect6(mut &core0.pool, pm, cli6Only, lb6, 9002) != 0 { return 3447 }
    let srv6Only = core0.net.findReadyChild(lstV6Only)
    if srv6Only < 0 { return 3448 }
    core0.net.sockPtr(srv6Only)[0].accepted = true

    core0.net.releaseSocket(mut &core0.pool, pm, cli6)
    core0.net.releaseSocket(mut &core0.pool, pm, srv6)
    core0.net.releaseSocket(mut &core0.pool, pm, cli4)
    core0.net.releaseSocket(mut &core0.pool, pm, srv4on6)
    core0.net.releaseSocket(mut &core0.pool, pm, cli4Rej)
    core0.net.releaseSocket(mut &core0.pool, pm, cli6Only)
    core0.net.releaseSocket(mut &core0.pool, pm, srv6Only)
    core0.net.releaseSocket(mut &core0.pool, pm, lstDual)
    core0.net.releaseSocket(mut &core0.pool, pm, lstV6Only)
    return 0
}

fn s34TestExtTcp6(
    core0: mut &tcb.CoreLocal,
    pm: arch.PhysMapper,
    ctrlPhys: u64,
    txPages: &[u64],
    rxPages: &[u64]
): i32 {
    var myMac: [6]byte = [0; 6]
    myMac[0] = 0x52; myMac[1] = 0x54; myMac[2] = 0x00; myMac[3] = 0x12; myMac[4] = 0x34; myMac[5] = 0x56
    let slaac = core0.net.guestIp6
    let z6 = net.ipv6Zero()
    let extDst = net.ipv6FromU64BE(0x2001_0db8_abcd_0001, 0x88)
    var extMac: [6]byte = [0; 6]
    extMac[0] = 0xcc; extMac[1] = 0xdd; extMac[2] = 0xee; extMac[3] = 0x00; extMac[4] = 0x00; extMac[5] = 0x88
    var txBuf: [128]byte = [0; 128]
    var frame: [96]byte = [0; 96]
    var rBuf: [32]byte = [0; 32]

    // Active open: NDP NS -> NA -> queued TCP6 SYN -> SYN-ACK -> DATA -> FIN
    let extCli = core0.net.allocSocketV6(mut &core0.pool, pm, net.SOCK_KIND_TCP)
    if extCli < 0 { return 3449 }
    if core0.net.tcpConnect6(mut &core0.pool, pm, extCli, extDst, 8080) != 1 { return 3450 }
    if core0.net.sockPtrRo(extCli)[0].synSent { return 3451 }
    let nsOutLen = s34BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if nsOutLen != 86 || txBuf[54] != net.ICMPV6_NEIGHBOR_SOL { return 3452 }

    for i in 0..86 { frame[i] = 0 }
    s34WriteEthV6Hdr(mut &frame[0..86], &myMac, &extMac, extDst, slaac, net.IP_PROTO_ICMPV6, 32, 255)
    frame[54] = net.ICMPV6_NEIGHBOR_ADV; frame[58] = 0x60
    net.ipv6WriteBytes(mut &frame[0..86], 62, extDst)
    frame[78] = 2; frame[79] = 1
    for i in 0..6 { frame[80 + i] = extMac[i] }
    s34PutU16BE(mut &frame[0..86], 56, net.icmpv6Checksum(extDst, slaac, &frame[54..86]))
    s34BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..86])
    let _p1 = core0.net.poll(mut &core0.pool, pm)
    if !core0.net.sockPtrRo(extCli)[0].synSent { return 3453 }
    let synLen = s34BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if synLen != 94 || s34GetU16BE(&txBuf, 12) != net.ETHERTYPE_IPV6 || txBuf[20] != 6 { return 3454 }
    let cliPort = s34GetU16BE(&txBuf, 54)
    let synSeq  = net.getU32BE(&txBuf, 58)
    if s34GetU16BE(&txBuf, 56) != 8080 || txBuf[67] != 0x02 { return 3455 }
    if s34FinishCsum(s34OnesComp(u32(net.tcp6PseudoChecksum(slaac, extDst, 40)), &txBuf[54..94])) != 0 {
        return 3456
    }

    for i in 0..74 { frame[i] = 0 }
    s34WriteEthV6Hdr(mut &frame[0..74], &myMac, &extMac, extDst, slaac, 6, 20, 64)
    s34PutU16BE(mut &frame[0..74], 54, 8080)
    s34PutU16BE(mut &frame[0..74], 56, cliPort)
    s34PutU32BE(mut &frame[0..74], 58, 0x5000_0001)
    s34PutU32BE(mut &frame[0..74], 62, synSeq +% 1)
    frame[66] = 0x50; frame[67] = 0x12
    s34PutU16BE(mut &frame[0..74], 68, 32768)
    s34BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..74])
    let _p2 = core0.net.poll(mut &core0.pool, pm)
    if core0.net.sockPtrRo(extCli)[0].state != net.SOCK_ESTABLISHED { return 3457 }
    let ackLen = s34BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if ackLen != 74 || txBuf[67] != 0x10 { return 3458 }

    let req6: &str = "GET /v6"
    if core0.net.tcpSendData(mut &core0.pool, pm, extCli, req6.bytes()) != 7 { return 3459 }
    let dataOutLen = s34BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if dataOutLen != 81 || txBuf[74] != 0x47 || txBuf[80] != 0x36 { return 3460 }
    if s34FinishCsum(s34OnesComp(u32(net.tcp6PseudoChecksum(slaac, extDst, 27)), &txBuf[54..81])) != 0 {
        return 3461
    }

    for i in 0..80 { frame[i] = 0 }
    s34WriteEthV6Hdr(mut &frame[0..80], &myMac, &extMac, extDst, slaac, 6, 26, 64)
    s34PutU16BE(mut &frame[0..80], 54, 8080)
    s34PutU16BE(mut &frame[0..80], 56, cliPort)
    s34PutU32BE(mut &frame[0..80], 58, 0x5000_0002)
    s34PutU32BE(mut &frame[0..80], 62, synSeq +% 8)
    frame[66] = 0x50; frame[67] = 0x19
    s34PutU16BE(mut &frame[0..80], 68, 32768)
    frame[74] = 0x32; frame[75] = 0x30; frame[76] = 0x30; frame[77] = 0x20; frame[78] = 0x4f; frame[79] = 0x4b
    s34BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..80])
    let _p3 = core0.net.poll(mut &core0.pool, pm)
    if core0.net.sockPtrRo(extCli)[0].state != net.SOCK_CLOSE_WAIT { return 3462 }
    if core0.net.tcpRead(pm, extCli, mut &rBuf) != 6 || rBuf[0] != 0x32 || rBuf[5] != 0x4b { return 3463 }
    let _t1 = s34BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    core0.net.releaseSocket(mut &core0.pool, pm, extCli)
    let finLen = s34BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if finLen != 74 || (txBuf[67] & 0x01) == 0 { return 3464 }

    // Passive open over external IPv6
    let extSrv = core0.net.allocSocketV6(mut &core0.pool, pm, net.SOCK_KIND_TCP)
    if extSrv < 0 { return 3480 }
    if core0.net.bindSocket6(mut &core0.pool, pm, extSrv, z6, 9080) != 0 { return 3481 }
    core0.net.sockPtr(extSrv)[0].state = net.SOCK_LISTEN
    let peer2Ip6 = net.ipv6FromU64BE(0x2001_0db8_abcd_0001, 0x77)
    extMac[5] = 0x77
    for i in 0..74 { frame[i] = 0 }
    s34WriteEthV6Hdr(mut &frame[0..74], &myMac, &extMac, peer2Ip6, slaac, 6, 20, 64)
    s34PutU16BE(mut &frame[0..74], 54, 55555)
    s34PutU16BE(mut &frame[0..74], 56, 9080)
    s34PutU32BE(mut &frame[0..74], 58, 0x7000_0001)
    frame[66] = 0x50; frame[67] = 0x02
    s34PutU16BE(mut &frame[0..74], 68, 32768)
    s34BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..74])
    let _p4 = core0.net.poll(mut &core0.pool, pm)
    let saOutLen = s34BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if saOutLen != 78 || txBuf[67] != 0x12 || s34GetU16BE(&txBuf, 54) != 9080 || s34GetU16BE(&txBuf, 56) != 55555 {
        return 3482
    }
    let srvIsn = net.getU32BE(&txBuf, 58)
    s34PutU32BE(mut &frame[0..74], 58, 0x7000_0002)
    s34PutU32BE(mut &frame[0..74], 62, srvIsn +% 1)
    frame[67] = 0x10
    s34BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..74])
    let _p5 = core0.net.poll(mut &core0.pool, pm)
    let extChild = core0.net.findReadyChild(extSrv)
    if extChild < 0 || !core0.net.isIpv6Wire(extChild) || !net.ipv6Eq(core0.net.sockExtPtrRo(extChild)[0].remoteIp6, peer2Ip6) {
        return 3483
    }
    core0.net.sockPtr(extChild)[0].accepted = true
    core0.net.releaseSocket(mut &core0.pool, pm, extChild)
    let _t2 = s34BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    core0.net.releaseSocket(mut &core0.pool, pm, extSrv)
    return 0
}

fn s34TestUdp6(
    core0: mut &tcb.CoreLocal,
    pm: arch.PhysMapper,
    ctrlPhys: u64,
    txPages: &[u64],
    rxPages: &[u64]
): i32 {
    var myMac: [6]byte = [0; 6]
    myMac[0] = 0x52; myMac[1] = 0x54; myMac[2] = 0x00; myMac[3] = 0x12; myMac[4] = 0x34; myMac[5] = 0x56
    var extMac: [6]byte = [0; 6]
    extMac[0] = 0xcc; extMac[1] = 0xdd; extMac[2] = 0xee; extMac[3] = 0x00; extMac[4] = 0x00; extMac[5] = 0x88
    let slaac  = core0.net.guestIp6
    let extDst = net.ipv6FromU64BE(0x2001_0db8_abcd_0001, 0x88)
    let z6     = net.ipv6Zero()
    let lb6    = net.ipv6Loopback()
    let v4m    = net.ipv6FromV4(net.LOOPBACK_IP)
    var rBuf: [32]byte = [0; 32]
    var txBuf: [96]byte = [0; 96]

    let uSrv  = core0.net.allocSocketV6(mut &core0.pool, pm, net.SOCK_KIND_UDP)
    let uCli  = core0.net.allocSocketV6(mut &core0.pool, pm, net.SOCK_KIND_UDP)
    let uCli4 = core0.net.allocSocketWithKind(mut &core0.pool, pm, net.SOCK_KIND_UDP)
    if uSrv < 0 || uCli < 0 || uCli4 < 0 { return 3465 }
    if core0.net.bindSocket6(mut &core0.pool, pm, uSrv, z6, 9053) != 0 { return 3466 }

    let d6: &str = "dns6"
    if core0.net.udpSendTo6(mut &core0.pool, pm, uCli, d6.bytes(), lb6, 9053) != 4 { return 3467 }
    var uSrc6 = net.ipv6Zero()
    var uSrcPort: u16 = 0
    if core0.net.udpRecvFrom6(pm, uSrv, mut &rBuf, mut &uSrc6, mut &uSrcPort) != 4 || !uSrc6.isLoopback() || rBuf[3] != 0x36 {
        return 3468
    }

    let d4: &str = "dns4"
    if core0.net.udpSendTo(mut &core0.pool, pm, uCli4, d4.bytes(), net.LOOPBACK_IP, 9053) != 4 { return 3469 }
    if core0.net.udpRecvFrom6(pm, uSrv, mut &rBuf, mut &uSrc6, mut &uSrcPort) != 4 || !net.ipv6Eq(uSrc6, v4m) || rBuf[3] != 0x34 {
        return 3470
    }

    let q6: &str = "qry6"
    if core0.net.udpSendTo6(mut &core0.pool, pm, uCli, q6.bytes(), extDst, 53) != 4 { return 3471 }
    let uOutLen = s34BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if uOutLen != 66 || txBuf[20] != 17 || s34GetU16BE(&txBuf, 56) != 53 || s34GetU16BE(&txBuf, 60) == 0 {
        return 3472
    }
    if s34FinishCsum(s34OnesComp(u32(net.udp6PseudoChecksum(slaac, extDst, 12)), &txBuf[54..66])) != 0 {
        return 3473
    }

    var uInFrame: [66]byte = [0; 66]
    s34WriteEthV6Hdr(mut &uInFrame, &myMac, &extMac, extDst, slaac, 17, 12, 64)
    s34PutU16BE(mut &uInFrame, 54, 53)
    s34PutU16BE(mut &uInFrame, 56, 9053)
    s34PutU16BE(mut &uInFrame, 58, 12)
    uInFrame[62] = 0x61; uInFrame[63] = 0x6e; uInFrame[64] = 0x73; uInFrame[65] = 0x36
    s34BridgePushRx(pm, ctrlPhys, rxPages, &uInFrame)
    let _p1 = core0.net.poll(mut &core0.pool, pm)
    if core0.net.udpRecvFrom6(pm, uSrv, mut &rBuf, mut &uSrc6, mut &uSrcPort) != 4 ||
       !net.ipv6Eq(uSrc6, extDst) || uSrcPort != 53 || rBuf[0] != 0x61 || rBuf[3] != 0x36 {
        return 3474
    }

    core0.net.releaseSocket(mut &core0.pool, pm, uSrv)
    core0.net.releaseSocket(mut &core0.pool, pm, uCli)
    core0.net.releaseSocket(mut &core0.pool, pm, uCli4)
    return 0
}

fn s34TestGrowReclaim(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    let idBuf = pm.sliceMut[u16](STAGE4_DATA_PHYS, 520)
    core0.net.sockMaxCap = u16(1024)
    for k in 0..520 {
        let s = if k == 0 || k == 33 || k == 515 {
            core0.net.allocSocketV6(mut &core0.pool, pm, net.SOCK_KIND_TCP)
        } else {
            core0.net.allocSocket(mut &core0.pool, pm)
        }
        if s < 0 { return 3476 }
        idBuf[k] = u16(s)
    }
    if core0.net.sockExtDirPhys == 0 || core0.net.extraSockDirPhys == 0 || core0.net.sockExtActiveCount != 3 {
        return 3477
    }
    for k in 0..520 {
        core0.net.releaseSocket(mut &core0.pool, pm, int(idBuf[k]))
    }
    if core0.net.activeCount != 0 || core0.net.sockExtActiveCount != 0 ||
       core0.net.sockExtDirPhys != 0 || core0.net.extraSockDirPhys != 0 {
        return 3478
    }
    return 0
}

fn runStep34(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    let r0 = s34TestAddrAndCsum()
    if r0 != 0 { return r0 }

    let savedPool = core0.pool
    let savedMaxCap = core0.net.sockMaxCap
    var netPool = pmm.FramePool.init(savedPool.bumpNext, savedPool.bumpEnd)
    netPool.enableCow(pm)
    if netPool.refBase == 0 { return 3400 }
    core0.pool = netPool
    let baseline = core0.pool.livePages()

    let ctrlPhys = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 3413 } }
    var txPages: [2]u64 = [0; 2]
    var rxPages: [2]u64 = [0; 2]
    for i in 0..2 {
        txPages[i] = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 3414 } }
        rxPages[i] = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 3414 } }
    }
    var myMac: [6]byte = [0; 6]
    myMac[0] = 0x52; myMac[1] = 0x54; myMac[2] = 0x00; myMac[3] = 0x12; myMac[4] = 0x34; myMac[5] = 0x56
    core0.net.initIpv6Defaults()
    core0.net.attachBridge(mut &core0.pool, pm, 0, 1, ctrlPhys, &txPages, &rxPages, 2, 4, 1500, &myMac)

    let r1 = s34TestNdpAndIcmp(core0, pm, ctrlPhys, &txPages, &rxPages)
    if r1 != 0 { return r1 }
    let r2 = s34TestDualStack(core0, pm)
    if r2 != 0 { return r2 }
    let r3 = s34TestExtTcp6(core0, pm, ctrlPhys, &txPages, &rxPages)
    if r3 != 0 { return r3 }
    let r4 = s34TestUdp6(core0, pm, ctrlPhys, &txPages, &rxPages)
    if r4 != 0 { return r4 }

    core0.net.detachBridge(mut &core0.pool, pm)
    core0.pool.freeFrame(pm, ctrlPhys)
    for i in 0..2 {
        core0.pool.freeFrame(pm, txPages[i])
        core0.pool.freeFrame(pm, rxPages[i])
    }
    if core0.net.activeCount != 0 || core0.net.sockExtActiveCount != 0 || core0.net.sockExtDirPhys != 0 {
        return 3475
    }

    let r5 = s34TestGrowReclaim(core0, pm)
    core0.net.sockMaxCap = savedMaxCap
    if r5 != 0 { return r5 }

    let leakCheck = core0.pool.livePages()
    core0.pool = savedPool
    if leakCheck != baseline { return 3479 }
    return 0
}

// =========================================================================
// Step 35: Stage 3 WAN-Grade TCP (Options, WScale, TS/PAWS, OOO/SACK/DSACK,
//          Sender SACK Selective Fast Recovery, Stateless SYN Cookies v4/v6)
// =========================================================================

fn s35WriteEthV4Hdr(
    buf: mut &[byte],
    dstMac: &[byte],
    srcMac: &[byte],
    srcIp: u32,
    dstIp: u32,
    proto: byte,
    ipPayloadLen: int
) {
    for i in 0..6 { buf[i] = dstMac[i]; buf[6 + i] = srcMac[i] }
    s34PutU16BE(buf, 12, 0x0800)
    buf[14] = 0x45; buf[15] = 0
    s34PutU16BE(buf, 16, u16(20 + ipPayloadLen))
    s34PutU16BE(buf, 18, 1)
    s34PutU16BE(buf, 20, 0x4000)
    buf[22] = 64; buf[23] = proto
    s34PutU16BE(buf, 24, 0)
    s34PutU32BE(buf, 26, srcIp)
    s34PutU32BE(buf, 30, dstIp)
    s34PutU16BE(buf, 24, s34FinishCsum(s34OnesComp(0, &buf[14..34])))
}

fn s35WriteTcp4Frame(
    buf: mut &[byte],
    dstMac: &[byte],
    srcMac: &[byte],
    srcIp: u32,
    dstIp: u32,
    srcPort: u16,
    dstPort: u16,
    seq: u32,
    ack: u32,
    flags: byte,
    win: u16,
    optBytes: &[byte],
    payBytes: &[byte]
): int {
    let optLen = len(optBytes)
    let payLen = len(payBytes)
    let tcpLen = 20 + optLen + payLen
    let totLen = 34 + tcpLen
    for i in 0..totLen { buf[i] = 0 }
    s35WriteEthV4Hdr(buf, dstMac, srcMac, srcIp, dstIp, 6, tcpLen)
    s34PutU16BE(buf, 34, srcPort)
    s34PutU16BE(buf, 36, dstPort)
    s34PutU32BE(buf, 38, seq)
    s34PutU32BE(buf, 42, ack)
    buf[46] = byte(((20 + optLen) >> 2) << 4)
    buf[47] = flags
    s34PutU16BE(buf, 48, win)
    for i in 0..optLen { buf[54 + i] = optBytes[i] }
    for i in 0..payLen { buf[54 + optLen + i] = payBytes[i] }
    let psum = s34OnesComp(u32(net.tcpPseudoChecksum(srcIp, dstIp, u16(tcpLen))), &buf[34..totLen])
    s34PutU16BE(buf, 50, s34FinishCsum(psum))
    return totLen
}

fn s35BridgePushRx(pm: arch.PhysMapper, ctrlPhys: u64, rxPages: &[u64], frame: &[byte]) {
    let ctrl = pm.sliceMut[net.NetBridgeCtrl](ctrlPhys, 1)
    let rxT  = ctrl[0].rxTail
    let slot = rxT & 15
    let slotPhys = rxPages[int(slot >> 1)] + u64((slot & 1) * 2048)
    let flen = len(frame)
    let lw = pm.sliceMut[u32](slotPhys, 1)
    lw[0] = u32(flen)
    let dst = pm.sliceMut[byte](slotPhys + 16, flen)
    for i in 0..flen { dst[i] = frame[i] }
    arch.storeReleaseU32(mut &ctrl[0].rxTail, rxT +% 1)
}

fn s35BridgePopTx(pm: arch.PhysMapper, ctrlPhys: u64, txPages: &[u64], outBuf: mut &[byte]): int {
    let ctrl = pm.sliceMut[net.NetBridgeCtrl](ctrlPhys, 1)
    let txT  = arch.loadAcquireU32(&ctrl[0].txTail)
    let txH  = ctrl[0].txHead
    if txH == txT { return 0 }
    let slot = txH & 15
    let slotPhys = txPages[int(slot >> 1)] + u64((slot & 1) * 2048)
    let flen = int(pm.sliceMut[u32](slotPhys, 1)[0])
    let src  = pm.sliceMut[byte](slotPhys + 16, flen)
    let take = if flen < len(outBuf) { flen } else { len(outBuf) }
    for i in 0..take { outBuf[i] = src[i] }
    arch.storeReleaseU32(mut &ctrl[0].txHead, txH +% 1)
    return flen
}

fn s35InjectArpReply(
    core0: mut &tcb.CoreLocal,
    pm: arch.PhysMapper,
    ctrlPhys: u64,
    rxPages: &[u64],
    peerIp: u32,
    peerMac: &[byte],
    myMac: &[byte]
) {
    var arp: [42]byte = [0; 42]
    for i in 0..6 {
        arp[i] = myMac[i]; arp[6 + i] = peerMac[i]
        arp[22 + i] = peerMac[i]; arp[32 + i] = myMac[i]
    }
    s34PutU16BE(mut &arp, 12, 0x0806)
    s34PutU16BE(mut &arp, 14, 1)
    s34PutU16BE(mut &arp, 16, 0x0800)
    arp[18] = 6; arp[19] = 4
    s34PutU16BE(mut &arp, 20, 2)
    s34PutU32BE(mut &arp, 28, peerIp)
    s34PutU32BE(mut &arp, 38, core0.net.guestIp)
    s35BridgePushRx(pm, ctrlPhys, rxPages, &arp)
    let _pa = core0.net.poll(mut &core0.pool, pm)
}

fn s35DrainTxRing(pm: arch.PhysMapper, ctrlPhys: u64, txPages: &[u64]) {
    var sink: [128]byte = [0; 128]
    for _k in 0..16 {
        if s35BridgePopTx(pm, ctrlPhys, txPages, mut &sink) == 0 { break }
    }
}

fn s35TestOptsRoundTrip(): i32 {
    // 1. SYN options: MSS(1400) + SACK_PERM + TS(0x11223344, 0x55667788) + NOP + WScale(20->clamped 14)
    var buf: [64]byte = [0; 64]
    buf[20] = 2; buf[21] = 4; s34PutU16BE(mut &buf, 22, 1400)
    buf[24] = 4; buf[25] = 2
    buf[26] = 8; buf[27] = 10
    s34PutU32BE(mut &buf, 28, 0x1122_3344)
    s34PutU32BE(mut &buf, 32, 0x5566_7788)
    buf[36] = 1
    buf[37] = 3; buf[38] = 3; buf[39] = 20
    let o1 = net.parseTcpOptions(&buf, 0, 40)
    if !o1.hasMss || o1.mss != 1400 { return 3501 }
    if !o1.hasSackPerm { return 3502 }
    if !o1.hasTs || o1.tsVal != 0x1122_3344 || o1.tsEcr != 0x5566_7788 { return 3503 }
    if !o1.hasWscale || o1.wscale != 14 { return 3504 }

    // 2. SACK option with 3 blocks + TSopt (40B options = 60B TCP header)
    var buf2: [64]byte = [0; 64]
    buf2[20] = 1; buf2[21] = 1; buf2[22] = 8; buf2[23] = 10
    s34PutU32BE(mut &buf2, 24, 9001); s34PutU32BE(mut &buf2, 28, 8002)
    buf2[32] = 1; buf2[33] = 1; buf2[34] = 5; buf2[35] = 26
    s34PutU32BE(mut &buf2, 36, 100); s34PutU32BE(mut &buf2, 40, 200)
    s34PutU32BE(mut &buf2, 44, 300); s34PutU32BE(mut &buf2, 48, 400)
    s34PutU32BE(mut &buf2, 52, 500); s34PutU32BE(mut &buf2, 56, 600)
    let o2 = net.parseTcpOptions(&buf2, 0, 60)
    if !o2.hasTs || o2.tsVal != 9001 || o2.tsEcr != 8002 { return 3505 }
    if o2.sackCount != 3 || o2.sackLeft[0] != 100 || o2.sackRight[2] != 600 { return 3506 }
    return 0
}

fn s35TestWscaleAndTsPaws(
    core0: mut &tcb.CoreLocal,
    pm: arch.PhysMapper,
    ctrlPhys: u64,
    txPages: &[u64],
    rxPages: &[u64],
    myMac: &[byte],
    peerMac: &[byte],
    peerIp: u32
): i32 {
    s35DrainTxRing(pm, ctrlPhys, txPages)
    let cli = core0.net.allocSocket(mut &core0.pool, pm)
    if cli < 0 { return 3510 }
    // Scale both RX and TX buffers to Order-6 = 256 KiB
    if core0.net.setSockBufSize(mut &core0.pool, pm, cli, false, 262144) != 0 { return 3511 }
    if core0.net.setSockBufSize(mut &core0.pool, pm, cli, true, 262144) != 0 { return 3512 }
    if core0.net.sockRxBufSize(cli) != 262144 || core0.net.sockTxBufSize(cli) != 262144 { return 3513 }

    if core0.net.tcpConnect(mut &core0.pool, pm, cli, peerIp, 8080) != 1 { return 3514 }
    var txBuf: [128]byte = [0; 128]
    let synLen = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if synLen != 74 || txBuf[46] != 0xa0 || txBuf[47] != 0x02 { return 3515 }
    // RFC 7323 §2.2: SYN window MUST be unscaled (65535 for 256 KiB buffer)
    if s34GetU16BE(&txBuf, 48) != 65535 { return 3516 }
    let synOpts = net.parseTcpOptions(&txBuf, 34, 40)
    if !synOpts.hasMss || synOpts.mss != 1400 || !synOpts.hasSackPerm || !synOpts.hasTs || !synOpts.hasWscale || synOpts.wscale != 4 {
        return 3517
    }
    let cliPort  = s34GetU16BE(&txBuf, 34)
    let cliIsn   = net.getU32BE(&txBuf, 38)
    let synTsVal = synOpts.tsVal

    // Peer sends SYN-ACK with WScale=4, SACK-Perm, TS(5000, synTsVal), rawWin=16384
    var saOpt: [20]byte = [0; 20]
    saOpt[0] = 2; saOpt[1] = 4; s34PutU16BE(mut &saOpt, 2, 1460)
    saOpt[4] = 4; saOpt[5] = 2
    saOpt[6] = 8; saOpt[7] = 10; s34PutU32BE(mut &saOpt, 8, 5000); s34PutU32BE(mut &saOpt, 12, synTsVal)
    saOpt[16] = 1; saOpt[17] = 3; saOpt[18] = 3; saOpt[19] = 4
    var frame: [128]byte = [0; 128]
    var noPay: [1]byte = [0; 1]
    let saLen = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8080, cliPort, 0x3000_0001, cliIsn +% 1, 0x12, 16384, &saOpt, &noPay[0..0])
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..saLen])
    let _p1 = core0.net.poll(mut &core0.pool, pm)
    if core0.net.sockPtrRo(cli)[0].state != net.SOCK_ESTABLISHED { return 3518 }
    // SYN-ACK window MUST remain unscaled (16384)
    if core0.net.sockPtrRo(cli)[0].peerWnd != 16384 { return 3519 }
    // Check outgoing 3rd-handshake ACK: TSopt (12B -> total 66B), TSecr == 5000, scaled window == 262144 >> 4 == 16384
    let ackLen = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if ackLen != 66 || txBuf[46] != 0x80 || s34GetU16BE(&txBuf, 48) != 16384 { return 3520 }
    let ackOpts = net.parseTcpOptions(&txBuf, 34, 32)
    if !ackOpts.hasTs || ackOpts.tsEcr != 5000 { return 3521 }

    // Peer sends established ACK with rawWin=16384 -> scaled peerWnd MUST be 16384 << 4 == 262144 (> 64 KiB!)
    var tsOpt: [12]byte = [0; 12]
    tsOpt[0] = 1; tsOpt[1] = 1; tsOpt[2] = 8; tsOpt[3] = 10
    s34PutU32BE(mut &tsOpt, 4, 5010); s34PutU32BE(mut &tsOpt, 8, ackOpts.tsVal)
    let wLen = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8080, cliPort, 0x3000_0002, cliIsn +% 1, 0x10, 16384, &tsOpt, &noPay[0..0])
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..wLen])
    let _p2 = core0.net.poll(mut &core0.pool, pm)
    if core0.net.sockPtrRo(cli)[0].peerWnd != 262144 { return 3522 }
    if core0.net.sockExtPtrRo(cli)[0].tsRecent != 5010 || core0.net.sockExtPtrRo(cli)[0].lastTsEcr != ackOpts.tsVal {
        return 3523
    }

    // PAWS: inject stale wrapped-TS segment (TSval = 4990 < 5010) -> MUST be dropped + dup-ACK emitted
    s34PutU32BE(mut &tsOpt, 4, 4990)
    let stalePay: &str = "OLD!"
    let stLen = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8080, cliPort, 0x3000_0002, cliIsn +% 1, 0x18, 16384, &tsOpt, stalePay.bytes())
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..stLen])
    let _p3 = core0.net.poll(mut &core0.pool, pm)
    if core0.net.sockPtrRo(cli)[0].rxTail != core0.net.sockPtrRo(cli)[0].rxHead { return 3524 }
    let dupLen = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if dupLen != 66 || net.getU32BE(&txBuf, 42) != 0x3000_0002 { return 3525 }
    let dupOpts = net.parseTcpOptions(&txBuf, 34, 32)
    if !dupOpts.hasTs || dupOpts.tsEcr != 5010 { return 3526 }

    // Valid TS segment (TSval = 5020) -> MUST be accepted and echoed
    core0.net.sockPtr(cli)[0].sockFlags |= net.SOCK_F_NODELAY
    s34PutU32BE(mut &tsOpt, 4, 5020)
    let okPay: &str = "NEW!"
    let okLen = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8080, cliPort, 0x3000_0002, cliIsn +% 1, 0x18, 16384, &tsOpt, okPay.bytes())
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..okLen])
    let _p4 = core0.net.poll(mut &core0.pool, pm)
    var rBuf: [8]byte = [0; 8]
    if core0.net.tcpRead(pm, cli, mut &rBuf) != 4 || rBuf[0] != 0x4e || rBuf[3] != 0x21 { return 3527 }
    let a2Len = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if a2Len != 66 || net.parseTcpOptions(&txBuf, 34, 32).tsEcr != 5020 { return 3528 }

    core0.net.releaseSocket(mut &core0.pool, pm, cli)
    s35DrainTxRing(pm, ctrlPhys, txPages)
    return 0
}

fn s35TestOooReassemblyAndDsack(
    core0: mut &tcb.CoreLocal,
    pm: arch.PhysMapper,
    ctrlPhys: u64,
    txPages: &[u64],
    rxPages: &[u64],
    myMac: &[byte],
    peerMac: &[byte],
    peerIp: u32
): i32 {
    s35DrainTxRing(pm, ctrlPhys, txPages)
    let cli = core0.net.allocSocket(mut &core0.pool, pm)
    if cli < 0 { return 3530 }
    if core0.net.tcpConnect(mut &core0.pool, pm, cli, peerIp, 8081) != 1 { return 3531 }
    var txBuf: [128]byte = [0; 128]
    let _sl = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    let cliPort = s34GetU16BE(&txBuf, 34)
    let cliIsn  = net.getU32BE(&txBuf, 38)
    let synTs   = net.parseTcpOptions(&txBuf, 34, 40).tsVal

    // Negotiate SACK-Perm + TSopt
    var saOpt: [16]byte = [0; 16]
    saOpt[0] = 2; saOpt[1] = 4; s34PutU16BE(mut &saOpt, 2, 1460)
    saOpt[4] = 4; saOpt[5] = 2
    saOpt[6] = 8; saOpt[7] = 10; s34PutU32BE(mut &saOpt, 8, 7000); s34PutU32BE(mut &saOpt, 12, synTs)
    var frame: [128]byte = [0; 128]
    var noPay: [1]byte = [0; 1]
    let baseSeq: u32 = 0x4000_0001
    let saLen = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8081, cliPort, baseSeq -% 1, cliIsn +% 1, 0x12, 32768, &saOpt, &noPay[0..0])
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..saLen])
    let _p0 = core0.net.poll(mut &core0.pool, pm)
    let _al = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)

    var tsOpt: [12]byte = [0; 12]
    tsOpt[0] = 1; tsOpt[1] = 1; tsOpt[2] = 8; tsOpt[3] = 10
    s34PutU32BE(mut &tsOpt, 4, 7010); s34PutU32BE(mut &tsOpt, 8, synTs)

    // Deliver Seg 2 ("BBBB" @ +4) out of order
    let s2: &str = "BBBB"
    let l2 = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8081, cliPort, baseSeq +% 4, cliIsn +% 1, 0x18, 32768, &tsOpt, s2.bytes())
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..l2])
    let _p1 = core0.net.poll(mut &core0.pool, pm)
    if core0.net.sockPtrRo(cli)[0].rxTail != core0.net.sockPtrRo(cli)[0].rxHead { return 3532 }
    let a1Len = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    let a1Opts = net.parseTcpOptions(&txBuf, 34, a1Len - 34)
    if net.getU32BE(&txBuf, 42) != baseSeq || a1Opts.sackCount != 1 ||
       a1Opts.sackLeft[0] != (baseSeq +% 4) || a1Opts.sackRight[0] != (baseSeq +% 8) {
        return 3533
    }
    let liveAfterFirstOoo = core0.pool.livePages()

    // Deliver Seg 4 ("DDDD" @ +12) -> 2 SACK blocks, newest [+12,+16) FIRST!
    s34PutU32BE(mut &tsOpt, 4, 7011)
    let s4: &str = "DDDD"
    let l4 = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8081, cliPort, baseSeq +% 12, cliIsn +% 1, 0x18, 32768, &tsOpt, s4.bytes())
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..l4])
    let _p2 = core0.net.poll(mut &core0.pool, pm)
    let a2Len = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    let a2Opts = net.parseTcpOptions(&txBuf, 34, a2Len - 34)
    if a2Opts.sackCount != 2 || a2Opts.sackLeft[0] != (baseSeq +% 12) || a2Opts.sackRight[0] != (baseSeq +% 16) ||
       a2Opts.sackLeft[1] != (baseSeq +% 4) || a2Opts.sackRight[1] != (baseSeq +% 8) {
        return 3534
    }

    // Deliver Seg 3 ("CCCC" @ +8) -> coalesces into single SACK block [+4,+16)
    s34PutU32BE(mut &tsOpt, 4, 7012)
    let s3: &str = "CCCC"
    let l3 = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8081, cliPort, baseSeq +% 8, cliIsn +% 1, 0x18, 32768, &tsOpt, s3.bytes())
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..l3])
    let _p3 = core0.net.poll(mut &core0.pool, pm)
    let a3Len = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    let a3Opts = net.parseTcpOptions(&txBuf, 34, a3Len - 34)
    if a3Opts.sackCount != 1 || a3Opts.sackLeft[0] != (baseSeq +% 4) || a3Opts.sackRight[0] != (baseSeq +% 16) {
        return 3535
    }

    // Deliver duplicate of Seg 2 -> DSACK block [+4,+8) FIRST, then [+4,+16)
    s34PutU32BE(mut &tsOpt, 4, 7013)
    let l2d = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8081, cliPort, baseSeq +% 4, cliIsn +% 1, 0x18, 32768, &tsOpt, s2.bytes())
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..l2d])
    let _p4 = core0.net.poll(mut &core0.pool, pm)
    let a4Len = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    let a4Opts = net.parseTcpOptions(&txBuf, 34, a4Len - 34)
    if a4Opts.sackCount != 2 || a4Opts.sackLeft[0] != (baseSeq +% 4) || a4Opts.sackRight[0] != (baseSeq +% 8) ||
       a4Opts.sackLeft[1] != (baseSeq +% 4) || a4Opts.sackRight[1] != (baseSeq +% 16) {
        return 3536
    }

    // Zero extra frame allocations during OOO buffering!
    if core0.pool.livePages() != liveAfterFirstOoo { return 3537 }

    // Deliver missing Seg 1 ("AAAA" @ +0) -> drains all 16 bytes contiguously with 0 extra copies/frames!
    s34PutU32BE(mut &tsOpt, 4, 7014)
    let s1: &str = "AAAA"
    let l1 = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8081, cliPort, baseSeq, cliIsn +% 1, 0x18, 32768, &tsOpt, s1.bytes())
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..l1])
    let _p5 = core0.net.poll(mut &core0.pool, pm)
    if core0.net.sockExtPtrRo(cli)[0].rxSackCount != 0 || core0.net.sockPtrRo(cli)[0].rcvNxt != (baseSeq +% 16) {
        return 3538
    }
    let a5Len = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if net.getU32BE(&txBuf, 42) != (baseSeq +% 16) || net.parseTcpOptions(&txBuf, 34, a5Len - 34).sackCount != 0 {
        return 3539
    }
    var outBuf: [16]byte = [0; 16]
    if core0.net.tcpRead(pm, cli, mut &outBuf) != 16 { return 3540 }
    if outBuf[0] != 0x41 || outBuf[3] != 0x41 || outBuf[4] != 0x42 || outBuf[8] != 0x43 || outBuf[12] != 0x44 || outBuf[15] != 0x44 {
        return 3541
    }

    // Old duplicate Seg 1 -> RFC 2883 DSACK [baseSeq, baseSeq+4)
    s34PutU32BE(mut &tsOpt, 4, 7015)
    let l1d = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8081, cliPort, baseSeq, cliIsn +% 1, 0x18, 32768, &tsOpt, s1.bytes())
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..l1d])
    let _p6 = core0.net.poll(mut &core0.pool, pm)
    let a6Len = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    let a6Opts = net.parseTcpOptions(&txBuf, 34, a6Len - 34)
    if a6Opts.sackCount != 1 || a6Opts.sackLeft[0] != baseSeq || a6Opts.sackRight[0] != (baseSeq +% 4) {
        return 3542
    }

    core0.net.releaseSocket(mut &core0.pool, pm, cli)
    s35DrainTxRing(pm, ctrlPhys, txPages)
    return 0
}

fn s35TestSenderSackFastRecovery(
    core0: mut &tcb.CoreLocal,
    pm: arch.PhysMapper,
    ctrlPhys: u64,
    txPages: &[u64],
    rxPages: &[u64],
    myMac: &[byte],
    peerMac: &[byte],
    peerIp: u32
): i32 {
    s35DrainTxRing(pm, ctrlPhys, txPages)
    let cli = core0.net.allocSocket(mut &core0.pool, pm)
    if cli < 0 { return 3550 }
    if core0.net.tcpConnect(mut &core0.pool, pm, cli, peerIp, 8082) != 1 { return 3551 }
    var txBuf: [1100]byte = [0; 1100]
    let _sl = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    let cliPort = s34GetU16BE(&txBuf, 34)
    let cliIsn  = net.getU32BE(&txBuf, 38)
    let synTs   = net.parseTcpOptions(&txBuf, 34, 40).tsVal

    // Peer advertises MSS=1012 (so with 12B TSopt, effMss == 1000!), SACK-Perm, TSopt
    var saOpt: [16]byte = [0; 16]
    saOpt[0] = 2; saOpt[1] = 4; s34PutU16BE(mut &saOpt, 2, 1012)
    saOpt[4] = 4; saOpt[5] = 2
    saOpt[6] = 8; saOpt[7] = 10; s34PutU32BE(mut &saOpt, 8, 9000); s34PutU32BE(mut &saOpt, 12, synTs)
    var frame: [128]byte = [0; 128]
    var noPay: [1]byte = [0; 1]
    let saLen = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8082, cliPort, 0x6000_0001, cliIsn +% 1, 0x12, 65535, &saOpt, &noPay[0..0])
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..saLen])
    let _p0 = core0.net.poll(mut &core0.pool, pm)
    let _al = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)

    // Send 6000 bytes (6 segments of 1000B each, tagged 0x30..0x35)
    let baseSeq = cliIsn +% 1
    let scratch = pm.sliceMut[byte](STAGE4_DATA_PHYS, 6000)
    for seg in 0..6 {
        for j in 0..1000 { scratch[seg * 1000 + j] = byte(0x30 + seg) }
    }
    if core0.net.tcpSendData(mut &core0.pool, pm, cli, &scratch[0..6000]) != 6000 { return 3552 }
    // Verify 6 segments of 1000B payload (66B hdr + 1000B = 1066B) transmitted
    for seg in 0..6 {
        let fl = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
        if fl != 1066 || net.getU32BE(&txBuf, 38) != (baseSeq +% u32(seg * 1000)) { return 3553 }
    }
    if s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf) != 0 { return 3554 }

    // Simulate dropping Seg 0 ([+0,+1000)) and Seg 3 ([+3000,+4000))
    // DupACK 1: SACK [+1000,+2000) -> no retransmit yet
    var dOpt1: [24]byte = [0; 24]
    dOpt1[0] = 1; dOpt1[1] = 1; dOpt1[2] = 8; dOpt1[3] = 10; s34PutU32BE(mut &dOpt1, 4, 9010); s34PutU32BE(mut &dOpt1, 8, synTs)
    dOpt1[12] = 1; dOpt1[13] = 1; dOpt1[14] = 5; dOpt1[15] = 10
    s34PutU32BE(mut &dOpt1, 16, baseSeq +% 1000); s34PutU32BE(mut &dOpt1, 20, baseSeq +% 2000)
    let dl1 = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8082, cliPort, 0x6000_0002, baseSeq, 0x10, 65535, &dOpt1, &noPay[0..0])
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..dl1])
    let _p1 = core0.net.poll(mut &core0.pool, pm)
    if s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf) != 0 { return 3555 }

    // DupACK 2: SACK [+1000,+3000) -> no retransmit yet
    s34PutU32BE(mut &dOpt1, 4, 9011)
    s34PutU32BE(mut &dOpt1, 20, baseSeq +% 3000)
    let dl2 = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8082, cliPort, 0x6000_0002, baseSeq, 0x10, 65535, &dOpt1, &noPay[0..0])
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..dl2])
    let _p2 = core0.net.poll(mut &core0.pool, pm)
    if s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf) != 0 { return 3556 }

    // DupACK 3: SACK [+4000,+5000), [+1000,+3000) -> MUST enter TCP_CA_RECOVERY and retransmit ONLY Seg 0!
    var dOpt2: [32]byte = [0; 32]
    dOpt2[0] = 1; dOpt2[1] = 1; dOpt2[2] = 8; dOpt2[3] = 10; s34PutU32BE(mut &dOpt2, 4, 9012); s34PutU32BE(mut &dOpt2, 8, synTs)
    dOpt2[12] = 1; dOpt2[13] = 1; dOpt2[14] = 5; dOpt2[15] = 18
    s34PutU32BE(mut &dOpt2, 16, baseSeq +% 4000); s34PutU32BE(mut &dOpt2, 20, baseSeq +% 5000)
    s34PutU32BE(mut &dOpt2, 24, baseSeq +% 1000); s34PutU32BE(mut &dOpt2, 28, baseSeq +% 3000)
    let dl3 = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8082, cliPort, 0x6000_0002, baseSeq, 0x10, 65535, &dOpt2, &noPay[0..0])
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..dl3])
    let _p3 = core0.net.poll(mut &core0.pool, pm)
    if core0.net.sockExtPtrRo(cli)[0].caState != net.TCP_CA_RECOVERY { return 3557 }
    let r0Len = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if r0Len != 1066 || net.getU32BE(&txBuf, 38) != baseSeq || txBuf[66] != 0x30 { return 3558 }
    if s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf) != 0 { return 3559 }

    // DupACK 4: SACK [+4000,+6000), [+1000,+3000) -> MUST skip SACKed Seg 1 & Seg 2 and selectively retransmit Seg 3!
    s34PutU32BE(mut &dOpt2, 4, 9013)
    s34PutU32BE(mut &dOpt2, 20, baseSeq +% 6000)
    let dl4 = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8082, cliPort, 0x6000_0002, baseSeq, 0x10, 65535, &dOpt2, &noPay[0..0])
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..dl4])
    let _p4 = core0.net.poll(mut &core0.pool, pm)
    let r3Len = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if r3Len != 1066 || net.getU32BE(&txBuf, 38) != (baseSeq +% 3000) || txBuf[66] != 0x33 { return 3560 }
    if s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf) != 0 { return 3561 }

    // Partial ACK: ack = baseSeq + 3000, SACK [+4000,+6000) -> Seg 3 already retransmitted, NO extra retransmit!
    s34PutU32BE(mut &dOpt1, 4, 9014)
    s34PutU32BE(mut &dOpt1, 16, baseSeq +% 4000); s34PutU32BE(mut &dOpt1, 20, baseSeq +% 6000)
    let pl1 = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8082, cliPort, 0x6000_0002, baseSeq +% 3000, 0x10, 65535, &dOpt1, &noPay[0..0])
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..pl1])
    let _p5 = core0.net.poll(mut &core0.pool, pm)
    if core0.net.sockExtPtrRo(cli)[0].caState != net.TCP_CA_RECOVERY { return 3562 }
    if s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf) != 0 { return 3563 }

    // Full ACK: ack = baseSeq + 6000 -> exit TCP_CA_RECOVERY cleanly without waiting for RTO!
    var tsOnly: [12]byte = [0; 12]
    tsOnly[0] = 1; tsOnly[1] = 1; tsOnly[2] = 8; tsOnly[3] = 10; s34PutU32BE(mut &tsOnly, 4, 9015); s34PutU32BE(mut &tsOnly, 8, synTs)
    let fl1 = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 8082, cliPort, 0x6000_0002, baseSeq +% 6000, 0x10, 65535, &tsOnly, &noPay[0..0])
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..fl1])
    let _p6 = core0.net.poll(mut &core0.pool, pm)
    if core0.net.sockExtPtrRo(cli)[0].caState != net.TCP_CA_OPEN ||
       core0.net.sockExtPtrRo(cli)[0].dupAckCount != 0 ||
       core0.net.sockExtPtrRo(cli)[0].sackBlockCount != 0 ||
       core0.net.sockPtrRo(cli)[0].txTimerActive {
        return 3564
    }

    core0.net.releaseSocket(mut &core0.pool, pm, cli)
    s35DrainTxRing(pm, ctrlPhys, txPages)
    return 0
}

fn s35TestSynCookiesV4AndV6(
    core0: mut &tcb.CoreLocal,
    pm: arch.PhysMapper,
    ctrlPhys: u64,
    txPages: &[u64],
    rxPages: &[u64],
    myMac: &[byte],
    peerMac: &[byte],
    peerIp: u32
): i32 {
    s35DrainTxRing(pm, ctrlPhys, txPages)
    core0.net.synCookiesForce = true
    var frame: [128]byte = [0; 128]
    var txBuf: [128]byte = [0; 128]
    var noPay: [1]byte = [0; 1]

    // --- IPv4 Stateless SYN Cookie ---
    let srv4 = core0.net.allocSocket(mut &core0.pool, pm)
    if srv4 < 0 { core0.net.synCookiesForce = false; return 3570 }
    core0.net.sockPtr(srv4)[0].localPort = u16(8884)
    core0.net.sockPtr(srv4)[0].state = net.SOCK_LISTEN
    let activeBefore4 = core0.net.activeCount

    var mssOpt4: [4]byte = [0; 4]
    mssOpt4[0] = 2; mssOpt4[1] = 4; s34PutU16BE(mut &mssOpt4, 2, 1280)
    let syn4Len = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 41234, 8884, 0x8100_0001, 0, 0x02, 32768, &mssOpt4, &noPay[0..0])
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..syn4Len])
    let _p1 = core0.net.poll(mut &core0.pool, pm)
    // Zero SOCK_SYN_RCVD slots allocated!
    if core0.net.activeCount != activeBefore4 { core0.net.synCookiesForce = false; return 3571 }
    let sa4Len = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if sa4Len != 58 || txBuf[47] != 0x12 || net.getU32BE(&txBuf, 42) != 0x8100_0002 {
        core0.net.synCookiesForce = false; return 3572
    }
    let cookie4 = net.getU32BE(&txBuf, 38)

    // Forged ACK -> MUST be rejected (0 sockets allocated!)
    let badAck4 = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 41234, 8884, 0x8100_0002, cookie4 +% 2, 0x10, 32768, &noPay[0..0], &noPay[0..0])
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..badAck4])
    let _p2 = core0.net.poll(mut &core0.pool, pm)
    if core0.net.activeCount != activeBefore4 || core0.net.findReadyChild(srv4) >= 0 {
        core0.net.synCookiesForce = false; return 3573
    }

    // Valid ACK -> MUST allocate SOCK_ESTABLISHED child with decoded MSS=1280
    let okAck4 = s35WriteTcp4Frame(mut &frame, myMac, peerMac, peerIp, core0.net.guestIp, 41234, 8884, 0x8100_0002, cookie4 +% 1, 0x10, 32768, &noPay[0..0], &noPay[0..0])
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..okAck4])
    let _p3 = core0.net.poll(mut &core0.pool, pm)
    let ch4 = core0.net.findReadyChild(srv4)
    if ch4 < 0 || core0.net.sockPtrRo(ch4)[0].state != net.SOCK_ESTABLISHED ||
       core0.net.sockExtPtrRo(ch4)[0].peerMss != 1280 ||
       (core0.net.sockExtPtrRo(ch4)[0].extFlags & net.EXT_F_SYN_COOKIE) == 0 {
        core0.net.synCookiesForce = false; return 3574
    }
    core0.net.sockPtr(ch4)[0].accepted = true
    core0.net.releaseSocket(mut &core0.pool, pm, ch4)
    core0.net.releaseSocket(mut &core0.pool, pm, srv4)
    s35DrainTxRing(pm, ctrlPhys, txPages)

    // --- IPv6 Stateless SYN Cookie ---
    let srv6 = core0.net.allocSocketV6(mut &core0.pool, pm, net.SOCK_KIND_TCP)
    if srv6 < 0 { core0.net.synCookiesForce = false; return 3575 }
    if core0.net.bindSocket6(mut &core0.pool, pm, srv6, net.ipv6Zero(), 8886) != 0 {
        core0.net.synCookiesForce = false; return 3576
    }
    core0.net.sockPtr(srv6)[0].state = net.SOCK_LISTEN
    let activeBefore6 = core0.net.activeCount
    let peerIp6 = net.ipv6FromU64BE(0x2001_0db8_abcd_0001, 0x99)
    let dstIp6  = core0.net.guestIp6

    // IPv6 SYN with MSS=1220 (total 78B)
    for i in 0..78 { frame[i] = 0 }
    s34WriteEthV6Hdr(mut &frame[0..78], myMac, peerMac, peerIp6, dstIp6, 6, 24, 64)
    s34PutU16BE(mut &frame[0..78], 54, 41236)
    s34PutU16BE(mut &frame[0..78], 56, 8886)
    s34PutU32BE(mut &frame[0..78], 58, 0x9200_0001)
    frame[66] = 0x60; frame[67] = 0x02
    s34PutU16BE(mut &frame[0..78], 68, 32768)
    frame[74] = 2; frame[75] = 4; s34PutU16BE(mut &frame[0..78], 76, 1220)
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..78])
    let _p4 = core0.net.poll(mut &core0.pool, pm)
    if core0.net.activeCount != activeBefore6 { core0.net.synCookiesForce = false; return 3577 }
    let sa6Len = s35BridgePopTx(pm, ctrlPhys, txPages, mut &txBuf)
    if sa6Len != 78 || txBuf[67] != 0x12 || net.getU32BE(&txBuf, 62) != 0x9200_0002 {
        core0.net.synCookiesForce = false; return 3578
    }
    let cookie6 = net.getU32BE(&txBuf, 58)

    // Forged IPv6 ACK -> rejected
    for i in 0..74 { frame[i] = 0 }
    s34WriteEthV6Hdr(mut &frame[0..74], myMac, peerMac, peerIp6, dstIp6, 6, 20, 64)
    s34PutU16BE(mut &frame[0..74], 54, 41236)
    s34PutU16BE(mut &frame[0..74], 56, 8886)
    s34PutU32BE(mut &frame[0..74], 58, 0x9200_0002)
    s34PutU32BE(mut &frame[0..74], 62, cookie6 +% 5)
    frame[66] = 0x50; frame[67] = 0x10
    s34PutU16BE(mut &frame[0..74], 68, 32768)
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..74])
    let _p5 = core0.net.poll(mut &core0.pool, pm)
    if core0.net.activeCount != activeBefore6 || core0.net.findReadyChild(srv6) >= 0 {
        core0.net.synCookiesForce = false; return 3579
    }

    // Valid IPv6 ACK with piggybacked "hi" payload -> SOCK_ESTABLISHED + readable data!
    for i in 0..76 { frame[i] = 0 }
    s34WriteEthV6Hdr(mut &frame[0..76], myMac, peerMac, peerIp6, dstIp6, 6, 22, 64)
    s34PutU16BE(mut &frame[0..76], 54, 41236)
    s34PutU16BE(mut &frame[0..76], 56, 8886)
    s34PutU32BE(mut &frame[0..76], 58, 0x9200_0002)
    s34PutU32BE(mut &frame[0..76], 62, cookie6 +% 1)
    frame[66] = 0x50; frame[67] = 0x18
    s34PutU16BE(mut &frame[0..76], 68, 32768)
    frame[74] = 0x68; frame[75] = 0x69
    s35BridgePushRx(pm, ctrlPhys, rxPages, &frame[0..76])
    let _p6 = core0.net.poll(mut &core0.pool, pm)
    let ch6 = core0.net.findReadyChild(srv6)
    if ch6 < 0 || !core0.net.isIpv6Wire(ch6) || core0.net.sockPtrRo(ch6)[0].state != net.SOCK_ESTABLISHED ||
       core0.net.sockExtPtrRo(ch6)[0].peerMss != 1220 {
        core0.net.synCookiesForce = false; return 3580
    }
    var r6: [4]byte = [0; 4]
    if core0.net.tcpRead(pm, ch6, mut &r6) != 2 || r6[0] != 0x68 || r6[1] != 0x69 {
        core0.net.synCookiesForce = false; return 3581
    }
    core0.net.sockPtr(ch6)[0].accepted = true
    core0.net.releaseSocket(mut &core0.pool, pm, ch6)
    core0.net.releaseSocket(mut &core0.pool, pm, srv6)
    core0.net.synCookiesForce = false
    s35DrainTxRing(pm, ctrlPhys, txPages)
    return 0
}

fn runStep35(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    let r0 = s35TestOptsRoundTrip()
    if r0 != 0 { return r0 }

    let savedPool = core0.pool
    var netPool = pmm.FramePool.init(savedPool.bumpNext, savedPool.bumpEnd)
    netPool.enableCow(pm)
    if netPool.refBase == 0 { return 3500 }
    core0.pool = netPool
    let baseline = core0.pool.livePages()

    let ctrlPhys = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 3507 } }
    var txPages: [8]u64 = [0; 8]
    var rxPages: [8]u64 = [0; 8]
    for i in 0..8 {
        txPages[i] = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 3508 } }
        rxPages[i] = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 3508 } }
    }
    var myMac: [6]byte = [0; 6]
    myMac[0] = 0x52; myMac[1] = 0x54; myMac[2] = 0x00; myMac[3] = 0x12; myMac[4] = 0x34; myMac[5] = 0x56
    var peerMac: [6]byte = [0; 6]
    peerMac[0] = 0xaa; peerMac[1] = 0xbb; peerMac[2] = 0xcc; peerMac[3] = 0x00; peerMac[4] = 0x00; peerMac[5] = 0x35
    let peerIp: u32 = 0x0a00_0235 // 10.0.2.53 (same subnet as 10.0.2.15/24)

    core0.net.initIpv6Defaults()
    core0.net.attachBridge(mut &core0.pool, pm, 0, 1, ctrlPhys, &txPages, &rxPages, 8, 16, 1500, &myMac)
    s35InjectArpReply(core0, pm, ctrlPhys, &rxPages, peerIp, &peerMac, &myMac)

    let r1 = s35TestWscaleAndTsPaws(core0, pm, ctrlPhys, &txPages, &rxPages, &myMac, &peerMac, peerIp)
    if r1 != 0 { return r1 }
    let r2 = s35TestOooReassemblyAndDsack(core0, pm, ctrlPhys, &txPages, &rxPages, &myMac, &peerMac, peerIp)
    if r2 != 0 { return r2 }
    let r3 = s35TestSenderSackFastRecovery(core0, pm, ctrlPhys, &txPages, &rxPages, &myMac, &peerMac, peerIp)
    if r3 != 0 { return r3 }
    let r4 = s35TestSynCookiesV4AndV6(core0, pm, ctrlPhys, &txPages, &rxPages, &myMac, &peerMac, peerIp)
    if r4 != 0 { return r4 }

    core0.net.detachBridge(mut &core0.pool, pm)
    core0.pool.freeFrame(pm, ctrlPhys)
    for i in 0..8 {
        core0.pool.freeFrame(pm, txPages[i])
        core0.pool.freeFrame(pm, rxPages[i])
    }
    if core0.net.activeCount != 0 || core0.net.sockExtActiveCount != 0 || core0.net.sockExtDirPhys != 0 {
        return 3590
    }
    let leakCheck = core0.pool.livePages()
    core0.pool = savedPool
    if leakCheck != baseline { return 3591 }
    return 0
}

// =========================================================================
// Step 36: Stage 4 RFC 6298 RTT/RTO + Integer-Only CUBIC (RFC 8312/9438) +
//          Deterministic 2-CoreNet WAN Simulator (20-tick RTT, loss & reorder)
// =========================================================================

fn s36TestIcbrt(): i32 {
    if net.icbrt64(0) != 0 { return 3601 }
    if net.icbrt64(1) != 1 { return 3602 }
    if net.icbrt64(7) != 1 { return 3603 }
    if net.icbrt64(8) != 2 { return 3604 }
    if net.icbrt64(26) != 2 { return 3605 }
    if net.icbrt64(27) != 3 { return 3606 }
    if net.icbrt64(1000) != 10 { return 3607 }
    if net.icbrt64(1_000_000_000) != 1000 { return 3608 }
    if net.icbrt64(1_000_000_000_000_000) != 100_000 { return 3609 }
    // 2^60 = (2^20)^3 = 1048576^3
    let p60 = u64(1) << 60
    if net.icbrt64(p60) != u32(1048576) { return 3610 }
    if net.icbrt64(p60 - u64(1)) != u32(1048575) { return 3611 }
    // CUBIC K for deltaSegs=30: cbrt(30 * 2.5e9) = cbrt(75e9) == 4217
    if net.icbrt64(u64(75_000_000_000)) != u32(4217) { return 3612 }
    return 0
}

fn s36TestCubicCurve(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    // Deterministic RFC 8312/9438 CUBIC curve test:
    // IW10 -> Slow Start -> Loss (0.70*Wmax) -> Concave (t < K) -> Plateau (t == K) -> Convex (t > K past Wmax!)
    let s = core0.net.allocSocket(mut &core0.pool, pm)
    if s < 0 { return 3670 }
    if core0.net.setSockBufSize(mut &core0.pool, pm, s, true, 262144) != 0 { return 3671 }
    core0.net.initCubicState(s, false)
    let mss: u32 = 1400
    core0.net.sockExtPtr(s)[0].peerMss = u16(1400)
    core0.net.sockExtPtr(s)[0].minRttUs = u32(20000) // 20 ms
    if core0.net.sockExtPtrRo(s)[0].cwnd != u32(14000) { return 3672 } // IW10

    // Slow start growth up to 100 MSS (140,000 B)
    core0.net.tick = u32(100)
    for _i in 0..90 {
        core0.net.onCubicAck(s, mss, mss)
    }
    let wmaxPre = core0.net.sockExtPtrRo(s)[0].cwnd
    if wmaxPre != u32(140000) { return 3673 }

    // 1st loss -> beta = 717/1024 (~0.70 * 140000 = 98027 B)
    core0.net.onCubicLoss(s, mss, false)
    let cwndLoss = core0.net.sockExtPtrRo(s)[0].cwnd
    let wmax1    = core0.net.sockExtPtrRo(s)[0].cubicWmax
    if wmax1 != u32(140000) || cwndLoss < u32(97000) || cwndLoss > u32(99000) { return 3674 }

    // Start epoch at t=100; advance to t = K/2 (~2100 ms): concave rise toward Wmax
    core0.net.onCubicAck(s, mss, mss)
    let kTicks = core0.net.sockExtPtrRo(s)[0].cubicK
    if kTicks < u32(4100) || kTicks > u32(4350) { return 3675 } // ~4217 ms

    core0.net.tick = u32(100) +% (kTicks >> 1)
    for _c in 0..80 { core0.net.onCubicAck(s, mss, mss) }
    let cwndConcave = core0.net.sockExtPtrRo(s)[0].cwnd
    if cwndConcave <= cwndLoss + u32(15000) || cwndConcave >= wmax1 { return 3676 }

    // Advance past K (t = K + 3000 ms): convex probing MUST push cwnd PAST Wmax (140,000 B)!
    core0.net.tick = u32(100) +% kTicks +% u32(3000)
    for _x in 0..200 { core0.net.onCubicAck(s, mss, mss) }
    let cwndConvex = core0.net.sockExtPtrRo(s)[0].cwnd
    if cwndConvex <= wmax1 + u32(4000) { return 3677 }

    // Fast convergence check: if loss occurs at cwnd < WlastMax, Wmax = 0.85 * cwnd
    core0.net.sockExtPtr(s)[0].cwnd = u32(120000)
    core0.net.onCubicLoss(s, mss, false)
    let fcWmax = core0.net.sockExtPtrRo(s)[0].cubicWmax
    // 120000 * (1024 + 717) / 2048 = 102011 (~0.85 * 120000)
    if fcWmax < u32(100000) || fcWmax > u32(104000) { return 3678 }

    core0.net.releaseSocket(mut &core0.pool, pm, s)
    return 0
}

// Wire queue backed by Order-6 PMM block (256 KiB = 128 slots of 2048 B)
// Slot layout: [0..4] used(u32), [4..8] deliverTick(u32), [8..12] flen(u32), [12..16] dir(u32: 0=A->B, 1=B->A), [16..2048] frame
fn s36WireEnqueue(pm: arch.PhysMapper, wirePhys: u64, dir: u32, deliverTick: u32, frame: &[byte], flen: int): bool {
    if flen <= 0 || flen > 2000 { return false }
    for slot in 0..128 {
        let base = wirePhys + u64(slot * 2048)
        let hdr  = pm.sliceMut[u32](base, 4)
        if hdr[0] == 0 {
            hdr[0] = u32(1)
            hdr[1] = deliverTick
            hdr[2] = u32(flen)
            hdr[3] = dir
            let dst = pm.sliceMut[byte](base + 16, flen)
            for i in 0..flen { dst[i] = frame[i] }
            return true
        }
    }
    return false
}

fn s36WireDeliverDue(
    pm: arch.PhysMapper,
    wirePhys: u64,
    curTick: u32,
    ctrlA: u64,
    rxA: &[u64],
    ctrlB: u64,
    rxB: &[u64]
): bool {
    var delivered = false
    for slot in 0..128 {
        let base = wirePhys + u64(slot * 2048)
        let hdr  = pm.sliceMut[u32](base, 4)
        if hdr[0] != 0 && net.seqLeq(hdr[1], curTick) {
            let flen = int(hdr[2])
            let dir  = hdr[3]
            let cPhys = if dir == 0 { ctrlB } else { ctrlA }
            let ctrl  = pm.sliceMut[net.NetBridgeCtrl](cPhys, 1)
            if (ctrl[0].rxTail -% arch.loadAcquireU32(&ctrl[0].rxHead)) >= u32(15) {
                continue
            }
            let src = pm.sliceMut[byte](base + 16, flen)
            if dir == 0 {
                s35BridgePushRx(pm, ctrlB, rxB, src)
            } else {
                s35BridgePushRx(pm, ctrlA, rxA, src)
            }
            hdr[0] = u32(0)
            delivered = true
        }
    }
    return delivered
}

fn s36WireClear(pm: arch.PhysMapper, wirePhys: u64) {
    for slot in 0..128 {
        pm.sliceMut[u32](wirePhys + u64(slot * 2048), 1)[0] = u32(0)
    }
}

fn s36IsTcpDataFrame(frame: &[byte], flen: int, isV6: bool): bool {
    let tcpOff = if isV6 { 54 } else { 34 }
    if flen < tcpOff + 20 { return false }
    let etype = s34GetU16BE(frame, 12)
    if isV6 {
        if etype != net.ETHERTYPE_IPV6 || frame[20] != 6 { return false }
        let payLen = int(s34GetU16BE(frame, 18))
        let doff   = int((frame[tcpOff + 12] >> 4) & 0x0f) * 4
        return payLen > doff
    }
    if etype != 0x0800 || frame[23] != 6 { return false }
    let totIp = int(s34GetU16BE(frame, 16))
    let doff  = int((frame[tcpOff + 12] >> 4) & 0x0f) * 4
    return totIp > (20 + doff)
}

fn s36PumpTxToWire(
    pm: arch.PhysMapper,
    wirePhys: u64,
    curTick: u32,
    oneWayDelay: u32,
    ctrlA: u64,
    txA: &[u64],
    ctrlB: u64,
    txB: &[u64],
    isV6: bool,
    enableLossReorder: bool,
    blackout: bool,
    dataPktNo: mut &u32,
    dropCnt: mut &u32,
    reorderCnt: mut &u32
) {
    let scratch = pm.sliceMut[byte](STAGE4_DATA_PHYS, 2048)
    // A -> B (with realistic bottleneck link serialization: 1 tick per 2 packets => ~22 Mbps @ 20ms RTT)
    var burstIdx: u32 = 0
    for _k in 0..16 {
        let flen = s35BridgePopTx(pm, ctrlA, txA, mut &scratch)
        if flen <= 0 { break }
        if blackout { continue }
        var extraDelay: u32 = 0
        if enableLossReorder && s36IsTcpDataFrame(&scratch[0..flen], flen, isV6) {
            dataPktNo += 1
            burstIdx += 1
            // Allow initial slow-start ramp (first 19 data packets), then drop ~6.7% (every 15th
            // during pkts 20..115 = 7 drops), then clean probing RTTs while reordering 20% throughout!
            if dataPktNo >= 20 && dataPktNo <= 115 && (dataPktNo % 15) == 5 {
                dropCnt += 1
                continue
            }
            extraDelay = burstIdx >> 1
            if dataPktNo >= 10 && (dataPktNo % 5) == 2 {
                reorderCnt += 1
                extraDelay += u32(1)
            }
        }
        let _q = s36WireEnqueue(pm, wirePhys, u32(0), curTick +% oneWayDelay +% extraDelay, &scratch[0..flen], flen)
    }
    // B -> A (ACKs / SYN-ACK / ARP / NDP)
    for _k2 in 0..16 {
        let flen = s35BridgePopTx(pm, ctrlB, txB, mut &scratch)
        if flen <= 0 { break }
        if blackout { continue }
        let _q2 = s36WireEnqueue(pm, wirePhys, u32(1), curTick +% oneWayDelay, &scratch[0..flen], flen)
    }
}

fn s36TestRttAndBackoff(
    core0: mut &tcb.CoreLocal,
    core1: mut &tcb.CoreLocal,
    pm: arch.PhysMapper,
    wirePhys: u64,
    ctrlA: u64, txA: &[u64], rxA: &[u64],
    ctrlB: u64, txB: &[u64], rxB: &[u64],
    rep: mut &[u64]
): i32 {
    s36WireClear(pm, wirePhys)
    s35DrainTxRing(pm, ctrlA, txA)
    s35DrainTxRing(pm, ctrlB, txB)

    let srv = core1.net.allocSocket(mut &core1.pool, pm)
    let cli = core0.net.allocSocket(mut &core0.pool, pm)
    if srv < 0 || cli < 0 { return 3620 }
    core1.net.sockPtr(srv)[0].localPort = u16(7700)
    core1.net.sockPtr(srv)[0].state     = net.SOCK_LISTEN
    core1.net.sockPtr(srv)[0].sockFlags |= net.SOCK_F_NODELAY
    core0.net.sockPtr(cli)[0].sockFlags |= net.SOCK_F_NODELAY

    var curTick: u32 = 100
    core0.net.tick = curTick
    core1.net.tick = curTick
    if core0.net.tcpConnect(mut &core0.pool, pm, cli, core1.net.guestIp, 7700) != 1 { return 3621 }

    var dPkt: u32 = 0
    var dDrop: u32 = 0
    var dReord: u32 = 0
    let oneWay: u32 = 10 // 20-tick RTT (20,000 us)

    // Handshake + 8 ping-pong data exchanges to converge SRTT to ~20 ms
    var child: int = -1
    var sentRounds: int = 0
    var pingBuf: [16]byte = [0; 16]
    pingBuf[0] = 0x50; pingBuf[1] = 0x49; pingBuf[2] = 0x4e; pingBuf[3] = 0x47
    var rxTmp: [64]byte = [0; 64]
    for _step in 0..400 {
        s36PumpTxToWire(pm, wirePhys, curTick, oneWay, ctrlA, txA, ctrlB, txB, false, false, false, mut &dPkt, mut &dDrop, mut &dReord)
        curTick += 1
        core0.net.tick = curTick
        core1.net.tick = curTick
        let _wd1 = s36WireDeliverDue(pm, wirePhys, curTick, ctrlA, rxA, ctrlB, rxB)
        let _pa = core0.net.poll(mut &core0.pool, pm)
        let _pb = core1.net.poll(mut &core1.pool, pm)
        core0.net.tickRetransmit(mut &core0.pool, pm)
        core1.net.tickRetransmit(mut &core1.pool, pm)
        if child < 0 {
            child = core1.net.findReadyChild(srv)
            if child >= 0 {
                core1.net.sockPtr(child)[0].accepted = true
                core1.net.sockPtr(child)[0].sockFlags |= net.SOCK_F_NODELAY
            }
        }
        if child >= 0 {
            let _rr = core1.net.tcpRead(pm, child, mut &rxTmp)
        }
        if core0.net.sockPtrRo(cli)[0].state == net.SOCK_ESTABLISHED &&
           core0.net.sockPtrRo(cli)[0].sndUna == core0.net.sockPtrRo(cli)[0].sndNxt &&
           sentRounds < 10 {
            let _ws = core0.net.tcpSendData(mut &core0.pool, pm, cli, &pingBuf[0..16])
            sentRounds += 1
        }
        if sentRounds >= 10 && core0.net.sockPtrRo(cli)[0].sndUna == core0.net.sockPtrRo(cli)[0].sndNxt {
            break
        }
    }
    if child < 0 || sentRounds < 10 { return 3622 }
    let srtt = core0.net.sockExtPtrRo(cli)[0].srttUs
    let rto0 = core0.net.sockExtPtrRo(cli)[0].rtoTicks
    // 20-tick RTT = 20,000 us (allow tolerance 18,000..23,000 us)
    if srtt < 18000 || srtt > 23000 { return 3623 }
    if rto0 < net.RTO_MIN_TICKS || rto0 > 60 { return 3624 }
    rep[0] = u64(srtt)
    rep[1] = u64(rto0)

    // Forced blackout: send 16 bytes, drop ALL packets, verify exponential RTO backoff!
    // 1st RTO fires at rto0 ticks, 2nd at +2*rto0 ticks, 3rd at +4*rto0 ticks
    let sendTick = curTick
    if core0.net.tcpSendData(mut &core0.pool, pm, cli, &pingBuf[0..16]) != 16 { return 3625 }
    s35DrainTxRing(pm, ctrlA, txA)
    var rtoTick1: u32 = 0
    var rtoTick2: u32 = 0
    var rtoTick3: u32 = 0
    var prevRetries: byte = 0
    for _b in 0..400 {
        curTick += 1
        core0.net.tick = curTick
        core0.net.tickRetransmit(mut &core0.pool, pm)
        s35DrainTxRing(pm, ctrlA, txA)
        let r = core0.net.sockPtrRo(cli)[0].txRetries
        if r != prevRetries {
            if r == 1 { rtoTick1 = curTick }
            else if r == 2 { rtoTick2 = curTick }
            else if r == 3 { rtoTick3 = curTick; break }
            prevRetries = r
        }
    }
    if rtoTick1 == 0 || rtoTick2 == 0 || rtoTick3 == 0 { return 3626 }
    let d1 = rtoTick1 -% sendTick
    let d2 = rtoTick2 -% rtoTick1
    let d3 = rtoTick3 -% rtoTick2
    if d1 != rto0 || d2 != (rto0 << 1) || d3 != (rto0 << 2) { return 3627 }
    // RTO must also have entered TCP_CA_LOSS and reset cwnd to 1 MSS
    if core0.net.sockExtPtrRo(cli)[0].caState != net.TCP_CA_LOSS { return 3628 }
    let effMss = u32(core0.net.effectiveMss(cli, false, false))
    if core0.net.sockExtPtrRo(cli)[0].cwnd != effMss { return 3629 }

    core0.net.releaseSocket(mut &core0.pool, pm, cli)
    core1.net.releaseSocket(mut &core1.pool, pm, child)
    core1.net.releaseSocket(mut &core1.pool, pm, srv)
    // The wire is torn down: what the closed connections still owe must not reach the next test.
    core0.net.purgeOrphans(mut &core0.pool, pm)
    core1.net.purgeOrphans(mut &core1.pool, pm)
    s36WireClear(pm, wirePhys)
    s35DrainTxRing(pm, ctrlA, txA)
    s35DrainTxRing(pm, ctrlB, txB)
    return 0
}

fn s36TestWanCubicTransfer(
    core0: mut &tcb.CoreLocal,
    core1: mut &tcb.CoreLocal,
    pm: arch.PhysMapper,
    wirePhys: u64,
    ctrlA: u64, txA: &[u64], rxA: &[u64],
    ctrlB: u64, txB: &[u64], rxB: &[u64],
    isV6: bool,
    port: u16,
    rep: mut &[u64],
    repBase: int
): i32 {
    s36WireClear(pm, wirePhys)
    s35DrainTxRing(pm, ctrlA, txA)
    s35DrainTxRing(pm, ctrlB, txB)

    let srv = if isV6 {
        core1.net.allocSocketV6(mut &core1.pool, pm, net.SOCK_KIND_TCP)
    } else {
        core1.net.allocSocket(mut &core1.pool, pm)
    }
    let cli = if isV6 {
        core0.net.allocSocketV6(mut &core0.pool, pm, net.SOCK_KIND_TCP)
    } else {
        core0.net.allocSocket(mut &core0.pool, pm)
    }
    if srv < 0 || cli < 0 { return 3630 }

    // 256 KiB Order-6 buffers (WScale=4) on both sides for high-BDP WAN transfer!
    if core1.net.setSockBufSize(mut &core1.pool, pm, srv, false, 262144) != 0 { return 3631 }
    if core0.net.setSockBufSize(mut &core0.pool, pm, cli, true, 262144) != 0 { return 3632 }
    if core0.net.setSockBufSize(mut &core0.pool, pm, cli, false, 262144) != 0 { return 3633 }

    if isV6 {
        if core1.net.bindSocket6(mut &core1.pool, pm, srv, net.ipv6Zero(), port) != 0 { return 3634 }
    } else {
        core1.net.sockPtr(srv)[0].localPort = port
    }
    core1.net.sockPtr(srv)[0].state = net.SOCK_LISTEN

    var curTick: u32 = 1000
    core0.net.tick = curTick
    core1.net.tick = curTick

    let crc = if isV6 {
        core0.net.tcpConnect6(mut &core0.pool, pm, cli, core1.net.guestIp6, port)
    } else {
        core0.net.tcpConnect(mut &core0.pool, pm, cli, core1.net.guestIp, port)
    }
    if crc != 1 { return 3635 }

    let totalBytes: u32 = 262144 // 256 KiB transfer
    var queuedBytes: u32 = 0
    var recvdBytes: u32  = 0
    var child: int = -1
    var dPkt: u32 = 0
    var dDrop: u32 = 0
    var dReord: u32 = 0
    let oneWay: u32 = 10 // 20-tick RTT

    var maxSlowStartCwnd: u32 = 0
    var sawRecovery = false
    var firstLossWmax: u32 = 0
    var firstLossSs: u32 = 0
    var lastLossSs: u32 = 0
    var postRecMaxCwnd: u32 = 0
    var rtoEvents: u32 = 0
    var prevCa: byte = net.TCP_CA_OPEN

    let chunkBuf = pm.sliceMut[byte](STAGE4_DATA_PHYS + 2048, 4096)
    let rxBuf    = pm.sliceMut[byte](STAGE4_DATA_PHYS + 6144, 4096)

    for _tick in 0..8000 {
        s36PumpTxToWire(pm, wirePhys, curTick, oneWay, ctrlA, txA, ctrlB, txB, isV6, true, false, mut &dPkt, mut &dDrop, mut &dReord)
        curTick += 1
        core0.net.tick = curTick
        core1.net.tick = curTick
        for _d in 0..6 {
            if !s36WireDeliverDue(pm, wirePhys, curTick, ctrlA, rxA, ctrlB, rxB) { break }
            let _pa = core0.net.poll(mut &core0.pool, pm)
            let _pb = core1.net.poll(mut &core1.pool, pm)
            s36PumpTxToWire(pm, wirePhys, curTick, oneWay, ctrlA, txA, ctrlB, txB, isV6, true, false, mut &dPkt, mut &dDrop, mut &dReord)
        }
        core0.net.tickRetransmit(mut &core0.pool, pm)
        core1.net.tickRetransmit(mut &core1.pool, pm)

        if child < 0 {
            child = core1.net.findReadyChild(srv)
            if child >= 0 { core1.net.sockPtr(child)[0].accepted = true }
        }

        // Feed sender up to 256 KiB
        if core0.net.sockPtrRo(cli)[0].state == net.SOCK_ESTABLISHED {
            let caNow   = core0.net.sockExtPtrRo(cli)[0].caState
            let cwndNow = core0.net.sockExtPtrRo(cli)[0].cwnd
            if !sawRecovery {
                if cwndNow > maxSlowStartCwnd { maxSlowStartCwnd = cwndNow }
                if caNow == net.TCP_CA_RECOVERY {
                    sawRecovery   = true
                    firstLossWmax = core0.net.sockExtPtrRo(cli)[0].cubicWmax
                    firstLossSs   = core0.net.sockExtPtrRo(cli)[0].ssthresh
                    lastLossSs    = firstLossSs
                }
            } else {
                if caNow == net.TCP_CA_RECOVERY && prevCa != net.TCP_CA_RECOVERY {
                    lastLossSs     = core0.net.sockExtPtrRo(cli)[0].ssthresh
                    postRecMaxCwnd = lastLossSs
                } else if caNow == net.TCP_CA_OPEN {
                    if cwndNow > postRecMaxCwnd { postRecMaxCwnd = cwndNow }
                }
            }
            if caNow == net.TCP_CA_LOSS && prevCa != net.TCP_CA_LOSS {
                rtoEvents += 1
            }
            prevCa = caNow

            if queuedBytes < totalBytes {
                let rem = totalBytes - queuedBytes
                let n   = if rem > 4096 { 4096 } else { int(rem) }
                for j in 0..n {
                    chunkBuf[j] = byte(((queuedBytes +% u32(j)) *% u32(31) +% u32(17)) & u32(0xff))
                }
                let q = core0.net.tcpSendData(mut &core0.pool, pm, cli, &chunkBuf[0..n])
                if q > 0 { queuedBytes += u32(q) }
            } else {
                core0.net.txDrain(pm, cli)
            }
        }

        // Drain receiver & verify 100% byte-for-byte integrity!
        if child >= 0 {
            for _r in 0..8 {
                let got = core1.net.tcpRead(pm, child, mut &rxBuf)
                if got <= 0 { break }
                for j in 0..int(got) {
                    let exp = byte(((recvdBytes +% u32(j)) *% u32(31) +% u32(17)) & u32(0xff))
                    if rxBuf[j] != exp { return 3640 }
                }
                recvdBytes += u32(got)
            }
        }

        if recvdBytes == totalBytes && core0.net.sockPtrRo(cli)[0].sndUna == core0.net.sockPtrRo(cli)[0].sndWriteSeq {
            break
        }
    }

    if recvdBytes != totalBytes { return 3641 }
    if child < 0 { return 3642 }

    let effMss = u32(core0.net.effectiveMss(cli, isV6, false))
    // 1. Slow start grew cleanly above IW10 (10 * effMss)
    if maxSlowStartCwnd <= u32(10) * effMss { return 3643 }
    // 2. Drops & reorders actually occurred and triggered SACK Fast Recovery (not pure RTO!)
    if dDrop < 5 || dReord < 15 || !sawRecovery { return 3644 }
    // 3. CUBIC multiplicative decrease dropped to ~0.70 * Wmax (NOT 0.5x and NOT 1 MSS!)
    let minExpSs = (firstLossWmax * u32(65)) / u32(100)
    let maxExpSs = (firstLossWmax * u32(75)) / u32(100)
    if firstLossSs < minExpSs || firstLossSs > maxExpSs { return 3645 }
    // 4. Post-recovery CUBIC growth climbed back above post-loss ssthresh!
    if postRecMaxCwnd <= lastLossSs { return 3646 }
    // 5. Verify fillTcpInfo diagnostics on live connection
    var tiBuf: [104]byte = [0; 104]
    let tiN = core0.net.fillTcpInfo(pm, cli, mut &tiBuf)
    if tiN != 104 || tiBuf[0] != 1 || tiBuf[5] != 7 { return 3647 } // ESTABLISHED + TS|SACK|WSCALE
    let tiRtt  = ring.getU32LE(&tiBuf, 68)
    let tiCwnd = ring.getU32LE(&tiBuf, 80)
    if tiRtt < 15000 || tiCwnd < 2 { return 3648 }

    rep[repBase + 0] = u64(maxSlowStartCwnd)
    rep[repBase + 1] = u64(firstLossSs)
    rep[repBase + 2] = u64(postRecMaxCwnd)
    rep[repBase + 3] = u64(dDrop)
    rep[repBase + 4] = u64(dReord)
    rep[repBase + 5] = u64(rtoEvents)

    core0.net.releaseSocket(mut &core0.pool, pm, cli)
    core1.net.releaseSocket(mut &core1.pool, pm, child)
    core1.net.releaseSocket(mut &core1.pool, pm, srv)
    // The wire is torn down: what the closed connections still owe must not reach the next test.
    core0.net.purgeOrphans(mut &core0.pool, pm)
    core1.net.purgeOrphans(mut &core1.pool, pm)
    s36WireClear(pm, wirePhys)
    s35DrainTxRing(pm, ctrlA, txA)
    s35DrainTxRing(pm, ctrlB, txB)
    return 0
}

fn runStep36(core0: mut &tcb.CoreLocal, core1: mut &tcb.CoreLocal, pm: arch.PhysMapper, rep: mut &[u64]): i32 {
    let r0 = s36TestIcbrt()
    if r0 != 0 { return r0 }

    let savedPool0 = core0.pool
    let savedPool1 = core1.pool
    // Split bump pool cleanly so core0 and core1 have disjoint PMM frame pools
    let midPhys = (savedPool0.bumpNext + ((savedPool0.bumpEnd - savedPool0.bumpNext) >> 1)) & ~u64(4095)
    var p0 = pmm.FramePool.init(savedPool0.bumpNext, midPhys)
    p0.enableCow(pm)
    var p1 = pmm.FramePool.init(midPhys, savedPool0.bumpEnd)
    p1.enableCow(pm)
    if p0.refBase == 0 || p1.refBase == 0 { return 3613 }
    core0.pool = p0
    core1.pool = p1
    let base0 = core0.pool.livePages()
    let base1 = core1.pool.livePages()

    // Ensure core1.net has its own socketsPhys slab if not initialized yet
    let savedS1Phys = core1.net.socketsPhys
    let savedS1Hhdm = core1.net.hhdmBase
    let savedS1Max  = core1.net.sockMaxCap
    var allocS1Phys: u64 = 0
    if core1.net.socketsPhys == 0 {
        allocS1Phys = match core1.pool.allocOrderZeroed(pm, 4) { Some(p) { p } None { return 3614 } }
        core1.net.socketsPhys = allocS1Phys
        core1.net.hhdmBase    = core0.net.hhdmBase
        core1.net.sockMaxCap  = u16(512)
        core1.net.initSockets()
    }

    // Allocate 2 bridges (16 slots each) + 128-slot wire delay queue (Order-6)
    let ctrlA = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 3615 } }
    let ctrlB = match core1.pool.allocZeroed(pm) { Some(p) { p } None { return 3615 } }
    let wirePhys = match core0.pool.allocOrderZeroed(pm, 6) { Some(p) { p } None { return 3616 } }
    var txA: [8]u64 = [0; 8]; var rxA: [8]u64 = [0; 8]
    var txB: [8]u64 = [0; 8]; var rxB: [8]u64 = [0; 8]
    for i in 0..8 {
        txA[i] = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 3617 } }
        rxA[i] = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 3617 } }
        txB[i] = match core1.pool.allocZeroed(pm) { Some(p) { p } None { return 3617 } }
        rxB[i] = match core1.pool.allocZeroed(pm) { Some(p) { p } None { return 3617 } }
    }

    var macA: [6]byte = [0; 6]
    macA[0] = 0x52; macA[1] = 0x54; macA[2] = 0x00; macA[3] = 0x12; macA[4] = 0x34; macA[5] = 0x0a
    var macB: [6]byte = [0; 6]
    macB[0] = 0x52; macB[1] = 0x54; macB[2] = 0x00; macB[3] = 0x12; macB[4] = 0x34; macB[5] = 0x0b

    core0.net.guestIp = 0x0a00_020f // 10.0.2.15
    core0.net.netmask = 0xffff_ff00
    core0.net.gatewayIp = 0x0a00_0202
    core0.net.initIpv6Defaults()
    core0.net.guestIp6 = net.ipv6FromU64BE(0xfec0_0000_0000_0000, 0x15)
    core0.net.attachBridge(mut &core0.pool, pm, 0, 1, ctrlA, &txA, &rxA, 8, 16, 1500, &macA)

    core1.net.guestIp = 0x0a00_0210 // 10.0.2.16
    core1.net.netmask = 0xffff_ff00
    core1.net.gatewayIp = 0x0a00_0202
    core1.net.initIpv6Defaults()
    core1.net.guestIp6 = net.ipv6FromU64BE(0xfec0_0000_0000_0000, 0x16)
    core1.net.attachBridge(mut &core1.pool, pm, 0, 1, ctrlB, &txB, &rxB, 8, 16, 1500, &macB)

    // Pre-populate ARP on both sides (NDP resolves naturally or via NS/NA across the wire!)
    s35InjectArpReply(core0, pm, ctrlA, &rxA, core1.net.guestIp, &macB, &macA)
    s35InjectArpReply(core1, pm, ctrlB, &rxB, core0.net.guestIp, &macA, &macB)

    let r1 = s36TestRttAndBackoff(core0, core1, pm, wirePhys, ctrlA, &txA, &rxA, ctrlB, &txB, &rxB, rep)
    if r1 != 0 { return r1 }
    let rC = s36TestCubicCurve(core0, pm)
    if rC != 0 { return rC }
    let r2 = s36TestWanCubicTransfer(core0, core1, pm, wirePhys, ctrlA, &txA, &rxA, ctrlB, &txB, &rxB, false, 7804, rep, 2)
    if r2 != 0 { return r2 }
    let r3 = s36TestWanCubicTransfer(core0, core1, pm, wirePhys, ctrlA, &txA, &rxA, ctrlB, &txB, &rxB, true, 7806, rep, 8)
    if r3 != 0 { return r3 }

    // Teardown & strict zero-leak verification on BOTH CoreNet endpoints!
    core0.net.detachBridge(mut &core0.pool, pm)
    core1.net.detachBridge(mut &core1.pool, pm)
    core0.pool.freeOrder(pm, wirePhys, 6)
    core0.pool.freeFrame(pm, ctrlA)
    core1.pool.freeFrame(pm, ctrlB)
    for i in 0..8 {
        core0.pool.freeFrame(pm, txA[i]); core0.pool.freeFrame(pm, rxA[i])
        core1.pool.freeFrame(pm, txB[i]); core1.pool.freeFrame(pm, rxB[i])
    }
    if allocS1Phys != 0 {
        core1.pool.freeOrder(pm, allocS1Phys, 4)
        core1.net.socketsPhys = savedS1Phys
        core1.net.hhdmBase    = savedS1Hhdm
        core1.net.sockMaxCap  = savedS1Max
    }
    if core0.net.activeCount != 0 || core0.net.sockExtActiveCount != 0 || core0.net.sockExtDirPhys != 0 ||
       core1.net.activeCount != 0 || core1.net.sockExtActiveCount != 0 || core1.net.sockExtDirPhys != 0 {
        return 3690
    }
    let leak0 = core0.pool.livePages()
    let leak1 = core1.pool.livePages()
    core0.pool = savedPool0
    core1.pool = savedPool1
    if leak0 != base0 || leak1 != base1 { return 3691 }
    return 0
}

fn s37MakeNlReq(buf: mut &[byte], msgLen: u32, msgType: u16, flags: u16, seq: u32, pid: u32) {
    ring.putU32LE(buf, 0, msgLen)
    ring.putU16LE(buf, 4, msgType)
    ring.putU16LE(buf, 6, flags)
    ring.putU32LE(buf, 8, seq)
    ring.putU32LE(buf, 12, pid)
}

fn runStep37(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    let savedPool = core0.pool
    var p0 = pmm.FramePool.init(savedPool.bumpNext, savedPool.bumpEnd)
    p0.enableCow(pm)
    if p0.refBase == 0 { return 3701 }
    core0.pool = p0
    let baseLive = core0.pool.livePages()

    let savedReady   = core0.net.ready
    let savedIp      = core0.net.guestIp
    let savedMask    = core0.net.netmask
    let savedGw      = core0.net.gatewayIp
    let savedMac     = core0.net.mac
    let savedIp6     = core0.net.guestIp6
    let savedPfx6    = core0.net.guestIp6PrefixLen
    let savedGw6     = core0.net.gatewayIp6
    let savedLl6     = core0.net.linkLocalIp6

    core0.net.ready = true
    core0.net.mac[0] = 0x52; core0.net.mac[1] = 0x54; core0.net.mac[2] = 0x00
    core0.net.mac[3] = 0x12; core0.net.mac[4] = 0x34; core0.net.mac[5] = 0x56
    core0.net.guestIp   = 0x0a00_020f // 10.0.2.15
    core0.net.netmask   = 0xffff_ff00 // /24
    core0.net.gatewayIp = 0x0a00_0202 // 10.0.2.2
    core0.net.initIpv6Defaults()
    core0.net.guestIp6  = net.ipv6FromU64BE(0xfec0_0000_0000_0000, 0x15)
    core0.net.guestIp6PrefixLen = byte(64)
    core0.net.gatewayIp6 = net.ipv6FromU64BE(0xfec0_0000_0000_0000, 0x02)

    let s0 = core0.net.allocSocketWithKind(mut &core0.pool, pm, net.SOCK_KIND_NETLINK)
    let s1 = core0.net.allocSocketWithKind(mut &core0.pool, pm, net.SOCK_KIND_NETLINK)
    let s2 = core0.net.allocSocketWithKind(mut &core0.pool, pm, net.SOCK_KIND_NETLINK)
    if s0 < 0 || s1 < 0 || s2 < 0 { return 3702 }

    // 1. Bind auto-pid + uniqueness + conflict checks + poll readiness
    if core0.net.netlinkBind(s0, u32(0), u32(0), u32(4242)) != 0 { return 3703 }
    if core0.net.sockPtrRo(s0)[0].localIp != u32(4242) { return 3704 }
    if core0.net.netlinkBind(s1, u32(0), u32(0), u32(4242)) != 0 { return 3705 }
    if core0.net.sockPtrRo(s1)[0].localIp == u32(0) || core0.net.sockPtrRo(s1)[0].localIp == u32(4242) { return 3706 }
    if core0.net.netlinkBind(s2, u32(4242), u32(0), u32(4242)) != -98 { return 3707 } // -EADDRINUSE
    if core0.net.hasRxOrEof(s0) { return 3708 }
    if !core0.net.hasTxSpaceOrClosed(s0) { return 3709 }

    let ifInfo = core0.net.snapshotNetlinkIfInfo()
    var rxBuf: [1024]byte = [0; 1024]
    var trunc = false

    // 2. RTM_GETLINK dump (lo + eth0 + NLMSG_DONE) + MSG_PEEK|MSG_TRUNC size probe
    var reqLink: [32]byte = [0; 32]
    s37MakeNlReq(mut &reqLink, u32(32), net.RTM_GETLINK, net.NLM_F_REQUEST | net.NLM_F_DUMP, u32(101), u32(0))
    if core0.net.netlinkProcessRequest(mut &core0.pool, pm, s0, &ifInfo, &reqLink, u32(4242)) != 32 { return 3710 }
    if !core0.net.hasRxOrEof(s0) { return 3711 }
    let probeLen = core0.net.netlinkRecv(pm, s0, mut &rxBuf[0..0], true, true, mut &trunc)
    if probeLen <= 60 || !trunc { return 3712 }
    let gotLink = core0.net.netlinkRecv(pm, s0, mut &rxBuf, false, false, mut &trunc)
    if gotLink != probeLen || trunc { return 3713 }
    var off = 0
    var seenLo = false
    var seenEth0 = false
    var seenDone = false
    while off + 16 <= int(gotLink) {
        let mLen   = int(ring.getU32LE(&rxBuf, off))
        let mType  = ring.getU16LE(&rxBuf, off + 4)
        let mFlags = ring.getU16LE(&rxBuf, off + 6)
        let mSeq   = ring.getU32LE(&rxBuf, off + 8)
        let mPid   = ring.getU32LE(&rxBuf, off + 12)
        if mLen < 16 || off + mLen > int(gotLink) { return 3714 }
        if mSeq != u32(101) || mPid != u32(4242) { return 3715 }
        if mType == net.RTM_NEWLINK {
            if (mFlags & net.NLM_F_MULTI) == 0 { return 3716 }
            let ifType = ring.getU16LE(&rxBuf, off + 18)
            let ifIdx  = ring.getU32LE(&rxBuf, off + 20)
            let ifFl   = ring.getU32LE(&rxBuf, off + 24)
            if ifIdx == u32(1) && ifType == net.ARPHRD_LOOPBACK && ifFl == u32(0x49) {
                seenLo = true
            } else if ifIdx == u32(2) && ifType == net.ARPHRD_ETHER && ifFl == u32(0x1043) {
                seenEth0 = true
            } else {
                return 3717
            }
        } else if mType == net.NLMSG_DONE {
            if mLen != 20 || ring.getU32LE(&rxBuf, off + 16) != u32(0) { return 3718 }
            seenDone = true
        }
        off += ((mLen + 3) >> 2) << 2
    }
    if !seenLo || !seenEth0 || !seenDone { return 3719 }
    if core0.net.hasRxOrEof(s0) { return 3720 }
    if core0.net.netlinkRecv(pm, s0, mut &rxBuf, false, false, mut &trunc) != -11 { return 3721 }

    // 3. Non-dump RTM_GETLINK by index (2 -> eth0, 99 -> -ENODEV)
    var reqSingle: [32]byte = [0; 32]
    s37MakeNlReq(mut &reqSingle, u32(32), net.RTM_GETLINK, net.NLM_F_REQUEST, u32(102), u32(0))
    ring.putU32LE(mut &reqSingle, 20, u32(2))
    let _u1 = core0.net.netlinkProcessRequest(mut &core0.pool, pm, s0, &ifInfo, &reqSingle, u32(4242))
    let gotSingle = core0.net.netlinkRecv(pm, s0, mut &rxBuf, false, false, mut &trunc)
    if gotSingle < 32 || ring.getU16LE(&rxBuf, 4) != net.RTM_NEWLINK || ring.getU32LE(&rxBuf, 20) != u32(2) || (ring.getU16LE(&rxBuf, 6) & net.NLM_F_MULTI) != 0 {
        return 3722
    }
    ring.putU32LE(mut &reqSingle, 20, u32(99))
    let _u2 = core0.net.netlinkProcessRequest(mut &core0.pool, pm, s0, &ifInfo, &reqSingle, u32(4242))
    let gotNoDev = core0.net.netlinkRecv(pm, s0, mut &rxBuf, false, false, mut &trunc)
    if gotNoDev != 36 || ring.getU16LE(&rxBuf, 4) != net.NLMSG_ERROR || ring.getI32LE(&rxBuf, 16) != -19 {
        return 3723
    }

    // 4. RTM_GETADDR (AF_INET, AF_INET6, AF_UNSPEC)
    var reqAddr: [24]byte = [0; 24]
    // 4a. AF_INET only -> 2 addrs + DONE
    s37MakeNlReq(mut &reqAddr, u32(24), net.RTM_GETADDR, net.NLM_F_REQUEST | net.NLM_F_DUMP, u32(201), u32(0))
    reqAddr[16] = 2 // AF_INET
    let _u3 = core0.net.netlinkProcessRequest(mut &core0.pool, pm, s0, &ifInfo, &reqAddr, u32(4242))
    let gotA4 = core0.net.netlinkRecv(pm, s0, mut &rxBuf, false, false, mut &trunc)
    var cA4 = 0; var doneA4 = false; off = 0
    while off + 16 <= int(gotA4) {
        let mLen = int(ring.getU32LE(&rxBuf, off))
        let mType = ring.getU16LE(&rxBuf, off + 4)
        if mType == net.RTM_NEWADDR {
            if rxBuf[off + 16] != 2 { return 3724 }
            cA4 += 1
        } else if mType == net.NLMSG_DONE { doneA4 = true }
        off += ((mLen + 3) >> 2) << 2
    }
    if cA4 != 2 || !doneA4 { return 3725 }

    // 4b. AF_INET6 only -> 3 addrs (::1, fec0::15, fe80::...) + DONE
    s37MakeNlReq(mut &reqAddr, u32(24), net.RTM_GETADDR, net.NLM_F_REQUEST | net.NLM_F_DUMP, u32(202), u32(0))
    reqAddr[16] = 10 // AF_INET6
    let _u4 = core0.net.netlinkProcessRequest(mut &core0.pool, pm, s0, &ifInfo, &reqAddr, u32(4242))
    let gotA6 = core0.net.netlinkRecv(pm, s0, mut &rxBuf, false, false, mut &trunc)
    var cA6 = 0; var doneA6 = false; off = 0
    while off + 16 <= int(gotA6) {
        let mLen = int(ring.getU32LE(&rxBuf, off))
        let mType = ring.getU16LE(&rxBuf, off + 4)
        if mType == net.RTM_NEWADDR {
            if rxBuf[off + 16] != 10 { return 3726 }
            cA6 += 1
        } else if mType == net.NLMSG_DONE { doneA6 = true }
        off += ((mLen + 3) >> 2) << 2
    }
    if cA6 != 3 || !doneA6 { return 3727 }

    // 4c. AF_UNSPEC -> 5 addrs + DONE, verified with SMALL 96-byte buffer pagination!
    s37MakeNlReq(mut &reqAddr, u32(24), net.RTM_GETADDR, net.NLM_F_REQUEST | net.NLM_F_DUMP, u32(203), u32(0))
    reqAddr[16] = 0 // AF_UNSPEC
    let _u5 = core0.net.netlinkProcessRequest(mut &core0.pool, pm, s0, &ifInfo, &reqAddr, u32(4242))
    var smallBuf: [96]byte = [0; 96]
    var pagCalls = 0
    var pagAddrs = 0
    var pagDone  = false
    while pagCalls < 16 {
        let n = core0.net.netlinkRecv(pm, s0, mut &smallBuf, false, false, mut &trunc)
        if n == -11 { break }
        if n < 16 || trunc { return 3728 }
        pagCalls += 1
        var pOff = 0
        while pOff + 16 <= int(n) {
            let mLen = int(ring.getU32LE(&smallBuf, pOff))
            let mType = ring.getU16LE(&smallBuf, pOff + 4)
            if mLen < 16 || pOff + mLen > int(n) { return 3729 }
            if mType == net.RTM_NEWADDR { pagAddrs += 1 }
            else if mType == net.NLMSG_DONE { pagDone = true }
            pOff += ((mLen + 3) >> 2) << 2
        }
        if pOff != int(n) { return 3730 }
    }
    if pagCalls < 4 || pagAddrs != 5 || !pagDone { return 3731 }

    // 5. RTM_GETROUTE (AF_UNSPEC): IPv4 default + on-link, IPv6 default + on-link + DONE
    var reqRt: [28]byte = [0; 28]
    s37MakeNlReq(mut &reqRt, u32(28), net.RTM_GETROUTE, net.NLM_F_REQUEST | net.NLM_F_DUMP, u32(301), u32(0))
    reqRt[16] = 0 // AF_UNSPEC
    let _u6 = core0.net.netlinkProcessRequest(mut &core0.pool, pm, s0, &ifInfo, &reqRt, u32(4242))
    let gotRt = core0.net.netlinkRecv(pm, s0, mut &rxBuf, false, false, mut &trunc)
    var seenDef4 = false; var seenSub4 = false; var seenDef6 = false; var seenSub6 = false; var doneRt = false
    off = 0
    while off + 16 <= int(gotRt) {
        let mLen = int(ring.getU32LE(&rxBuf, off))
        let mType = ring.getU16LE(&rxBuf, off + 4)
        if mType == net.RTM_NEWROUTE {
            let fam = rxBuf[off + 16]
            let dstLen = rxBuf[off + 17]
            let tbl = rxBuf[off + 20]
            let rtp = rxBuf[off + 23]
            if tbl != net.RT_TABLE_MAIN || rtp != net.RTN_UNICAST { return 3732 }
            if fam == 2 && dstLen == 0 { seenDef4 = true }
            else if fam == 2 && dstLen == 24 { seenSub4 = true }
            else if fam == 10 && dstLen == 0 { seenDef6 = true }
            else if fam == 10 && dstLen == 64 { seenSub6 = true }
        } else if mType == net.NLMSG_DONE {
            doneRt = true
        }
        off += ((mLen + 3) >> 2) << 2
    }
    if !seenDef4 || !seenSub4 || !seenDef6 || !seenSub6 || !doneRt { return 3733 }

    // 6. Unsupported nlmsg_type -> NLMSG_ERROR (-EOPNOTSUPP = -95)
    var reqBad: [16]byte = [0; 16]
    s37MakeNlReq(mut &reqBad, u32(16), u16(99), net.NLM_F_REQUEST, u32(404), u32(0))
    let _u7 = core0.net.netlinkProcessRequest(mut &core0.pool, pm, s0, &ifInfo, &reqBad, u32(4242))
    let gotErr = core0.net.netlinkRecv(pm, s0, mut &rxBuf, false, false, mut &trunc)
    if gotErr != 36 || ring.getU16LE(&rxBuf, 4) != net.NLMSG_ERROR ||
       ring.getU32LE(&rxBuf, 8) != u32(404) || ring.getI32LE(&rxBuf, 16) != -95 ||
       ring.getU16LE(&rxBuf, 24) != u16(99) {
        return 3734
    }

    // 7. Release all sockets & verify 0 leaked frames (including 64 KiB RX ring reclamation!)
    core0.net.releaseSocket(mut &core0.pool, pm, s0)
    core0.net.releaseSocket(mut &core0.pool, pm, s1)
    core0.net.releaseSocket(mut &core0.pool, pm, s2)
    let endLive = core0.pool.livePages()

    core0.net.ready = savedReady
    core0.net.guestIp = savedIp
    core0.net.netmask = savedMask
    core0.net.gatewayIp = savedGw
    core0.net.mac = savedMac
    core0.net.guestIp6 = savedIp6
    core0.net.guestIp6PrefixLen = savedPfx6
    core0.net.gatewayIp6 = savedGw6
    core0.net.linkLocalIp6 = savedLl6
    core0.pool = savedPool

    if core0.net.activeCount != 0 || endLive != baseLive { return 3735 }
    return 0
}

fn s38PutU16BE(buf: mut &[byte], off: int, v: u16) {
    buf[off]     = byte((v >> 8) & 0xff)
    buf[off + 1] = byte(v & 0xff)
}

fn s38PutU32BE(buf: mut &[byte], off: int, v: u32) {
    buf[off + 0] = byte((v >> 24) & 0xff)
    buf[off + 1] = byte((v >> 16) & 0xff)
    buf[off + 2] = byte((v >> 8) & 0xff)
    buf[off + 3] = byte(v & 0xff)
}

fn s38GetU16BE(buf: &[byte], off: int): u16 {
    return (u16(buf[off]) << 8) | u16(buf[off + 1])
}

fn s38Csum(data: &[byte]): u16 {
    var sum: u32 = 0
    var i = 0
    let n = len(data)
    while i + 1 < n {
        sum += (u32(data[i]) << 8) | u32(data[i + 1])
        i += 2
    }
    if i < n { sum += u32(data[i]) << 8 }
    while (sum >> 16) != 0 { sum = (sum & 0xffff) + (sum >> 16) }
    return u16((~sum) & 0xffff)
}

fn s38InjectIcmp4Frame(
    core0: mut &tcb.CoreLocal,
    pm: arch.PhysMapper,
    srcIp: u32,
    dstIp: u32,
    icmpType: byte,
    echoId: u16,
    echoSeq: u16,
    tagByte: byte
) {
    var f: [50]byte = [0; 50] // 14 Eth + 20 IPv4 + 16 ICMP
    for i in 0..6 { f[i] = core0.net.mac[i]; f[6 + i] = byte(0x20 + i) }
    s38PutU16BE(mut &f, 12, u16(0x0800))
    f[14] = 0x45; f[15] = 0
    s38PutU16BE(mut &f, 16, u16(36))
    s38PutU16BE(mut &f, 18, u16(1))
    s38PutU16BE(mut &f, 20, u16(0x4000))
    f[22] = 64; f[23] = net.IP_PROTO_ICMP
    s38PutU32BE(mut &f, 26, srcIp)
    s38PutU32BE(mut &f, 30, dstIp)
    s38PutU16BE(mut &f, 24, s38Csum(&f[14..34]))
    f[34] = icmpType; f[35] = 0
    s38PutU16BE(mut &f, 38, echoId)
    s38PutU16BE(mut &f, 40, echoSeq)
    for k in 0..8 { f[42 + k] = tagByte +% byte(k) }
    s38PutU16BE(mut &f, 36, s38Csum(&f[34..50]))
    core0.net.rxFrame(mut &core0.pool, pm, &f)
}

fn s38InjectIcmp6Frame(
    core0: mut &tcb.CoreLocal,
    pm: arch.PhysMapper,
    srcIp6: net.Ipv6Addr,
    dstIp6: net.Ipv6Addr,
    icmpType: byte,
    echoId: u16,
    echoSeq: u16,
    tagByte: byte
) {
    var f: [70]byte = [0; 70] // 14 Eth + 40 IPv6 + 16 ICMPv6
    for i in 0..6 { f[i] = core0.net.mac[i]; f[6 + i] = byte(0x30 + i) }
    s38PutU16BE(mut &f, 12, net.ETHERTYPE_IPV6)
    f[14] = 0x60
    s38PutU16BE(mut &f, 18, u16(16)) // payload len
    f[20] = net.IP_PROTO_ICMPV6
    f[21] = 64
    for i in 0..16 { f[22 + i] = srcIp6.b[i]; f[38 + i] = dstIp6.b[i] }
    f[54] = icmpType; f[55] = 0
    s38PutU16BE(mut &f, 58, echoId)
    s38PutU16BE(mut &f, 60, echoSeq)
    for k in 0..8 { f[62 + k] = tagByte +% byte(k) }
    s38PutU16BE(mut &f, 56, net.icmpv6Checksum(srcIp6, dstIp6, &f[54..70]))
    core0.net.rxFrame(mut &core0.pool, pm, &f)
}

fn runStep38(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    let savedPool = core0.pool
    var p0 = pmm.FramePool.init(savedPool.bumpNext, savedPool.bumpEnd)
    p0.enableCow(pm)
    if p0.refBase == 0 { return 3801 }
    core0.pool = p0
    let baseLive = core0.pool.livePages()

    let savedReady = core0.net.ready
    let savedIp    = core0.net.guestIp
    let savedMask  = core0.net.netmask
    let savedGw    = core0.net.gatewayIp
    let savedMac   = core0.net.mac
    let savedIp6   = core0.net.guestIp6
    let savedGw6   = core0.net.gatewayIp6
    let savedLl6   = core0.net.linkLocalIp6

    core0.net.ready = true
    core0.net.mac[0] = 0x52; core0.net.mac[1] = 0x54; core0.net.mac[2] = 0x00
    core0.net.mac[3] = 0x12; core0.net.mac[4] = 0x34; core0.net.mac[5] = 0x56
    core0.net.guestIp   = 0x0a00_020f
    core0.net.netmask   = 0xffff_ff00
    core0.net.gatewayIp = 0x0a00_0202
    core0.net.initIpv6Defaults()
    let v6Guest = net.ipv6FromU64BE(0xfec0_0000_0000_0000, 0x15)
    let v6Gw    = net.ipv6FromU64BE(0xfec0_0000_0000_0000, 0x02)
    core0.net.guestIp6   = v6Guest
    core0.net.gatewayIp6 = v6Gw

    let raw4 = core0.net.allocSocketWithKind(mut &core0.pool, pm, net.SOCK_KIND_RAW)
    let dg4  = core0.net.allocSocketWithKind(mut &core0.pool, pm, net.SOCK_KIND_RAW)
    let raw6 = core0.net.allocSocketV6(mut &core0.pool, pm, net.SOCK_KIND_RAW)
    let dg6  = core0.net.allocSocketV6(mut &core0.pool, pm, net.SOCK_KIND_RAW)
    if raw4 < 0 || dg4 < 0 || raw6 < 0 || dg6 < 0 { return 3802 }

    core0.net.sockPtr(raw4)[0].reusePort = byte(3); core0.net.sockPtr(raw4)[0].remotePort = u16(net.IP_PROTO_ICMP)
    core0.net.sockPtr(dg4)[0].reusePort  = byte(2); core0.net.sockPtr(dg4)[0].remotePort  = u16(net.IP_PROTO_ICMP)
    core0.net.sockPtr(raw6)[0].reusePort = byte(3); core0.net.sockPtr(raw6)[0].remotePort = u16(net.IP_PROTO_ICMPV6)
    core0.net.sockPtr(dg6)[0].reusePort  = byte(2); core0.net.sockPtr(dg6)[0].remotePort  = u16(net.IP_PROTO_ICMPV6)

    var rxBuf: [128]byte = [0; 128]
    var srcIp4: u32 = 0
    var srcIp6 = net.ipv6Zero()
    var trunc = false

    // 1. IPv4 SOCK_RAW Echo Request -> loopback reply (with 20B IPv4 header!)
    var pkt4: [16]byte = [0; 16]
    pkt4[0] = 8; pkt4[1] = 0 // Echo Request
    s38PutU16BE(mut &pkt4, 4, u16(0x1234))
    s38PutU16BE(mut &pkt4, 6, u16(1))
    for k in 0..8 { pkt4[8 + k] = byte(0x41 + k) }
    if core0.net.rawSendTo4(mut &core0.pool, pm, raw4, &pkt4, net.LOOPBACK_IP) != 16 { return 3803 }
    let nRaw4 = core0.net.rawRecvPacket(pm, raw4, mut &rxBuf, false, false, mut &srcIp4, mut &srcIp6, mut &trunc)
    if nRaw4 != 36 || trunc || srcIp4 != net.LOOPBACK_IP { return 3804 }
    if rxBuf[0] != 0x45 || rxBuf[9] != net.IP_PROTO_ICMP || s38Csum(&rxBuf[0..20]) != 0 { return 3805 }
    if rxBuf[20] != 0 || rxBuf[21] != 0 || s38GetU16BE(&rxBuf, 24) != u16(0x1234) || s38GetU16BE(&rxBuf, 26) != u16(1) { return 3806 }
    if s38Csum(&rxBuf[20..36]) != 0 || rxBuf[28] != 0x41 || rxBuf[35] != 0x48 { return 3807 }
    // SOCK_DGRAM ping should NOT have received raw4's reply (no localPort yet / mismatched ID)
    if core0.net.rawRecvPacket(pm, dg4, mut &rxBuf, false, false, mut &srcIp4, mut &srcIp6, mut &trunc) != -11 { return 3808 }

    // 2. IPv4 SOCK_DGRAM ping: non-Echo rejected, Echo auto-assigns ID & overwrites, NO IPv4 hdr
    var badDg4: [16]byte = [0; 16]
    badDg4[0] = 3 // Dest Unreachable -> rejected on SOCK_DGRAM ping
    if core0.net.rawSendTo4(mut &core0.pool, pm, dg4, &badDg4, net.LOOPBACK_IP) != -22 { return 3809 }
    s38PutU16BE(mut &pkt4, 4, u16(0xdead))
    s38PutU16BE(mut &pkt4, 6, u16(7))
    if core0.net.rawSendTo4(mut &core0.pool, pm, dg4, &pkt4, net.LOOPBACK_IP) != 16 { return 3810 }
    let dg4Id = core0.net.sockPtrRo(dg4)[0].localPort
    if dg4Id == 0 { return 3811 }
    let nDg4 = core0.net.rawRecvPacket(pm, dg4, mut &rxBuf, false, false, mut &srcIp4, mut &srcIp6, mut &trunc)
    if nDg4 != 16 || srcIp4 != net.LOOPBACK_IP || rxBuf[0] != 0 || rxBuf[1] != 0 { return 3812 }
    if s38GetU16BE(&rxBuf, 4) != dg4Id || s38GetU16BE(&rxBuf, 6) != u16(7) || s38Csum(&rxBuf[0..16]) != 0 { return 3813 }
    // Drain the loopback echo also delivered to raw4
    let _dr0 = core0.net.rawRecvPacket(pm, raw4, mut &rxBuf, false, false, mut &srcIp4, mut &srcIp6, mut &trunc)

    // 3. External IPv4 ICMP Echo Reply injection: ID filtering on dg4 + 20B hdr on raw4
    s38InjectIcmp4Frame(core0, pm, core0.net.gatewayIp, core0.net.guestIp, 0, dg4Id ^ u16(1), u16(9), 0x60)
    if core0.net.rawRecvPacket(pm, dg4, mut &rxBuf, false, false, mut &srcIp4, mut &srcIp6, mut &trunc) != -11 { return 3814 }
    let nExtRaw4 = core0.net.rawRecvPacket(pm, raw4, mut &rxBuf, false, false, mut &srcIp4, mut &srcIp6, mut &trunc)
    if nExtRaw4 != 36 || srcIp4 != core0.net.gatewayIp || rxBuf[20] != 0 || rxBuf[28] != 0x60 { return 3815 }

    s38InjectIcmp4Frame(core0, pm, core0.net.gatewayIp, core0.net.guestIp, 0, dg4Id, u16(10), 0x70)
    let nExtDg4 = core0.net.rawRecvPacket(pm, dg4, mut &rxBuf, false, false, mut &srcIp4, mut &srcIp6, mut &trunc)
    if nExtDg4 != 16 || srcIp4 != core0.net.gatewayIp || rxBuf[0] != 0 || s38GetU16BE(&rxBuf, 4) != dg4Id || s38GetU16BE(&rxBuf, 6) != u16(10) { return 3816 }
    let _dr1 = core0.net.rawRecvPacket(pm, raw4, mut &rxBuf, false, false, mut &srcIp4, mut &srcIp6, mut &trunc)

    // 4. Multi-packet FIFO queueing (3 sequential replies before reading)
    for seq in 1..4 {
        s38PutU16BE(mut &pkt4, 6, u16(100 + seq))
        pkt4[8] = byte(0x30 + seq)
        if core0.net.rawSendTo4(mut &core0.pool, pm, dg4, &pkt4, net.LOOPBACK_IP) != 16 { return 3817 }
    }
    for seq in 1..4 {
        let nQ = core0.net.rawRecvPacket(pm, dg4, mut &rxBuf, false, false, mut &srcIp4, mut &srcIp6, mut &trunc)
        if nQ != 16 || s38GetU16BE(&rxBuf, 6) != u16(100 + seq) || rxBuf[8] != byte(0x30 + seq) { return 3818 }
    }
    if core0.net.rawRecvPacket(pm, dg4, mut &rxBuf, false, false, mut &srcIp4, mut &srcIp6, mut &trunc) != -11 { return 3819 }

    // 5. IPv6 SOCK_RAW ICMPv6 Echo Request -> loopback reply (NO 40B IPv6 header, valid checksum)
    var pkt6: [16]byte = [0; 16]
    pkt6[0] = net.ICMPV6_ECHO_REQUEST; pkt6[1] = 0
    s38PutU16BE(mut &pkt6, 4, u16(0x5678))
    s38PutU16BE(mut &pkt6, 6, u16(2))
    for k in 0..8 { pkt6[8 + k] = byte(0x51 + k) }
    if core0.net.rawSendTo6(mut &core0.pool, pm, raw6, &pkt6, net.ipv6Loopback()) != 16 { return 3820 }
    let nRaw6 = core0.net.rawRecvPacket(pm, raw6, mut &rxBuf, false, false, mut &srcIp4, mut &srcIp6, mut &trunc)
    if nRaw6 != 16 || !srcIp6.isLoopback() || rxBuf[0] != net.ICMPV6_ECHO_REPLY || rxBuf[1] != 0 { return 3821 }
    if s38GetU16BE(&rxBuf, 4) != u16(0x5678) || s38GetU16BE(&rxBuf, 6) != u16(2) || rxBuf[8] != 0x51 { return 3822 }
    if net.icmpv6Checksum(net.ipv6Loopback(), net.ipv6Loopback(), &rxBuf[0..16]) != 0 { return 3823 }

    // 6. IPv6 SOCK_DGRAM ping6: auto-ID overwrite + external ID filtering
    s38PutU16BE(mut &pkt6, 4, u16(0xbeef))
    s38PutU16BE(mut &pkt6, 6, u16(3))
    if core0.net.rawSendTo6(mut &core0.pool, pm, dg6, &pkt6, net.ipv6Loopback()) != 16 { return 3824 }
    let dg6Id = core0.net.sockPtrRo(dg6)[0].localPort
    if dg6Id == 0 { return 3825 }
    let nDg6 = core0.net.rawRecvPacket(pm, dg6, mut &rxBuf, false, false, mut &srcIp4, mut &srcIp6, mut &trunc)
    if nDg6 != 16 || !srcIp6.isLoopback() || rxBuf[0] != net.ICMPV6_ECHO_REPLY || s38GetU16BE(&rxBuf, 4) != dg6Id { return 3826 }
    if net.icmpv6Checksum(net.ipv6Loopback(), net.ipv6Loopback(), &rxBuf[0..16]) != 0 { return 3827 }
    let _dr6 = core0.net.rawRecvPacket(pm, raw6, mut &rxBuf, false, false, mut &srcIp4, mut &srcIp6, mut &trunc)

    s38InjectIcmp6Frame(core0, pm, v6Gw, v6Guest, net.ICMPV6_ECHO_REPLY, dg6Id ^ u16(1), u16(11), 0x80)
    if core0.net.rawRecvPacket(pm, dg6, mut &rxBuf, false, false, mut &srcIp4, mut &srcIp6, mut &trunc) != -11 { return 3828 }
    let nExtRaw6 = core0.net.rawRecvPacket(pm, raw6, mut &rxBuf, false, false, mut &srcIp4, mut &srcIp6, mut &trunc)
    if nExtRaw6 != 16 || !net.ipv6Eq(srcIp6, v6Gw) || rxBuf[0] != net.ICMPV6_ECHO_REPLY || rxBuf[8] != 0x80 { return 3829 }

    s38InjectIcmp6Frame(core0, pm, v6Gw, v6Guest, net.ICMPV6_ECHO_REPLY, dg6Id, u16(12), 0x90)
    let nExtDg6 = core0.net.rawRecvPacket(pm, dg6, mut &rxBuf, false, false, mut &srcIp4, mut &srcIp6, mut &trunc)
    if nExtDg6 != 16 || !net.ipv6Eq(srcIp6, v6Gw) || rxBuf[0] != net.ICMPV6_ECHO_REPLY || s38GetU16BE(&rxBuf, 4) != dg6Id || s38GetU16BE(&rxBuf, 6) != u16(12) { return 3830 }

    // 7. Release all sockets & verify 0 leaked frames (including RX rings & SockExt slab!)
    core0.net.releaseSocket(mut &core0.pool, pm, raw4)
    core0.net.releaseSocket(mut &core0.pool, pm, dg4)
    core0.net.releaseSocket(mut &core0.pool, pm, raw6)
    core0.net.releaseSocket(mut &core0.pool, pm, dg6)
    let endLive = core0.pool.livePages()

    core0.net.ready = savedReady
    core0.net.guestIp = savedIp
    core0.net.netmask = savedMask
    core0.net.gatewayIp = savedGw
    core0.net.mac = savedMac
    core0.net.guestIp6 = savedIp6
    core0.net.gatewayIp6 = savedGw6
    core0.net.linkLocalIp6 = savedLl6
    core0.pool = savedPool

    if core0.net.activeCount != 0 || core0.net.sockExtActiveCount != 0 || core0.net.sockExtDirPhys != 0 || endLive != baseLive {
        return 3831
    }
    return 0
}

fn s39ResetLoads(core0: mut &tcb.CoreLocal, mp: mut &[tcb.CorePeerTable], nCpus: int) {
    for c in 0..nCpus { mp[0].coreLoads[c] = 0 }
    core0.nextThreadCore = 0
}

fn s39Enc(qos: byte): wlm.EnclaveTag {
    return wlm.EnclaveTag{qosClass: qos, flags: 0, deadlineTicks: 0}
}

fn runStep39(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    if !core0.hasPeers() { return 3901 }
    let mp = arch.virtSliceMut[tcb.CorePeerTable](core0.peerTableVa, 1)
    let emptySvc = tcb.zeroServiceCtx()

    // Save state we mutate
    let savedDynBase   = core0.dynArenaBase
    let savedCpuCount  = core0.cpuCount
    let savedCoreId    = core0.coreId
    let savedDaemonCnt = core0.daemonTaskCount
    let savedNumaCnt   = core0.numaNodeCount
    let savedL3Cnt     = core0.l3GroupCount
    let savedHasSmt    = core0.hasSmt
    let savedHasHybrid = core0.hasHybrid

    core0.dynArenaBase    = 0
    core0.cpuCount        = 8
    core0.coreId          = 0
    core0.daemonTaskCount = 1
    core0.numaNodeCount   = 1
    core0.numaNode        = 0
    core0.l3Group         = 0
    core0.l2Group         = 0
    core0.physCoreId      = 0

    // --- 39A: SMT 4c/8t physical-core-first + Core-0 SMT sibling protection ---
    core0.l3GroupCount = 1
    core0.hasSmt       = 1
    core0.hasHybrid    = 0
    for c in 0..8 {
        mp[0].apicIds[c]       = u32(c)
        mp[0].coreNumaNode[c]  = 0
        mp[0].coreL3Group[c]   = 0
        mp[0].corePhysId[c]    = u16(c >> 1)
        mp[0].coreL2Group[c]   = u16(c >> 1)
        var tf: byte = 0
        if (c & 1) == 1 {
            tf |= tcb.TOPO_F_SMT_SIBLING
            if c == 1 { tf |= tcb.TOPO_F_SVC_SIBLING }
        }
        mp[0].coreTopoFlags[c] = tf
    }
    s39ResetLoads(core0, mp, 8)
    var m3: u32 = 0
    for _i in 0..3 {
        let p = proc.pickLeastLoadedCore(core0, -1, emptySvc, s39Enc(wlm.QOS_INTERACTIVE), true)
        m3 |= (u32(1) << int(p))
    }
    if m3 != u32(0x54) { return 3910 } // must be App physical primaries {2, 4, 6}
    let p4 = proc.pickLeastLoadedCore(core0, -1, emptySvc, s39Enc(wlm.QOS_INTERACTIVE), true)
    if p4 != 0 { return 3911 } // 4th thread borrows Core 0 physical core before any SMT sibling
    var m567: u32 = 0
    for _i in 0..3 {
        let p = proc.pickLeastLoadedCore(core0, -1, emptySvc, s39Enc(wlm.QOS_INTERACTIVE), true)
        m567 |= (u32(1) << int(p))
    }
    if m567 != u32(0xa8) { return 3912 } // 5..7 fill App SMT siblings {3, 5, 7}
    let p8 = proc.pickLeastLoadedCore(core0, -1, emptySvc, s39Enc(wlm.QOS_INTERACTIVE), true)
    if p8 != 1 { return 3913 } // 8th thread borrows Core-0 SMT sibling last

    // QOS_BATCH_BG must avoid BOTH Core 0 and Core-0 SMT sibling (1)
    s39ResetLoads(core0, mp, 8)
    var mb: u32 = 0
    for _i in 0..12 {
        let p = proc.pickLeastLoadedCore(core0, -1, emptySvc, s39Enc(wlm.QOS_BATCH_BG), true)
        if p == 0 || p == 1 { return 3914 }
        mb |= (u32(1) << int(p))
    }
    if mb != u32(0xfc) { return 3915 }

    // --- 39B: Shared L2 cluster spread (!preferLocal) + 1-NUMA multi-CCD L3 locality (preferLocal) ---
    core0.hasSmt       = 0
    core0.hasHybrid    = 0
    core0.numaNodeCount = 1
    core0.l3GroupCount  = 2
    for c in 0..8 {
        mp[0].apicIds[c]       = u32(c)
        mp[0].coreNumaNode[c]  = 0
        mp[0].coreL3Group[c]   = if c < 4 { u16(0) } else { u16(1) }
        mp[0].corePhysId[c]    = u16(c)
        mp[0].coreL2Group[c]   = if c < 4 { u16(0) } else { u16(1) }
        mp[0].coreTopoFlags[c] = 0
    }
    // Spread (!preferLocal): 1st picks cluster 0 (c=1), 2nd must pick cluster 1 (c in 4..7)!
    s39ResetLoads(core0, mp, 8)
    let sp1 = proc.pickLeastLoadedCore(core0, -1, emptySvc, s39Enc(wlm.QOS_INTERACTIVE), false)
    let sp2 = proc.pickLeastLoadedCore(core0, -1, emptySvc, s39Enc(wlm.QOS_INTERACTIVE), false)
    if mp[0].coreL2Group[int(sp1)] == mp[0].coreL2Group[int(sp2)] { return 3920 }

    // 1-NUMA multi-CCD L3 locality (preferLocal=true, caller on Core 0 / CCD 0):
    // First 3 interactive threads must stay on CCD 0 ({1, 2, 3}) before touching CCD 1 ({4..7})!
    s39ResetLoads(core0, mp, 8)
    var mccd0: u32 = 0
    for _i in 0..3 {
        let p = proc.pickLeastLoadedCore(core0, -1, emptySvc, s39Enc(wlm.QOS_INTERACTIVE), true)
        mccd0 |= (u32(1) << int(p))
    }
    if mccd0 != u32(0x0e) { return 3921 }

    // --- 39C: Intel Hybrid P-core (0..3) / E-core (4..7) WLM mapping + /proc/cores ---
    core0.hasSmt       = 0
    core0.hasHybrid    = 1
    core0.l3GroupCount = 1
    for c in 0..8 {
        mp[0].apicIds[c]       = u32(c)
        mp[0].coreNumaNode[c]  = 0
        mp[0].coreL3Group[c]   = 0
        mp[0].corePhysId[c]    = u16(c)
        mp[0].coreL2Group[c]   = if c < 4 { u16(c) } else { u16(4) }
        mp[0].coreTopoFlags[c] = if c < 4 { tcb.TOPO_F_PCORE } else { tcb.TOPO_F_ECORE }
    }
    // LATENCY_SLA -> P-cores {1, 2, 3} first (0 E-cores)
    s39ResetLoads(core0, mp, 8)
    var msla: u32 = 0
    for _i in 0..3 {
        let p = proc.pickLeastLoadedCore(core0, -1, emptySvc, s39Enc(wlm.QOS_LATENCY_SLA), true)
        if p >= 4 { return 3930 }
        msla |= (u32(1) << int(p))
    }
    if msla != u32(0x0e) { return 3931 }

    // BATCH_BG -> E-cores {4, 5, 6, 7} first (0 P-cores, 0 Core 0)
    s39ResetLoads(core0, mp, 8)
    var mbg: u32 = 0
    for _i in 0..4 {
        let p = proc.pickLeastLoadedCore(core0, -1, emptySvc, s39Enc(wlm.QOS_BATCH_BG), true)
        if p < 4 { return 3932 }
        mbg |= (u32(1) << int(p))
    }
    if mbg != u32(0xf0) { return 3933 }

    // INTERACTIVE -> P-cores {1,2,3}, then borrow Core 0 (P-core!), then overflow to E-cores {4,5,6,7}
    s39ResetLoads(core0, mp, 8)
    var mip: u32 = 0
    for _i in 0..4 {
        let p = proc.pickLeastLoadedCore(core0, -1, emptySvc, s39Enc(wlm.QOS_INTERACTIVE), true)
        mip |= (u32(1) << int(p))
    }
    if mip != u32(0x0f) { return 3934 }
    var mie: u32 = 0
    for _i in 0..4 {
        let p = proc.pickLeastLoadedCore(core0, -1, emptySvc, s39Enc(wlm.QOS_INTERACTIVE), true)
        mie |= (u32(1) << int(p))
    }
    if mie != u32(0xf0) { return 3935 }

    // Format /proc/cores with hybrid P/E + L2 + phys + smt into STAGE4_DATA_PHYS for C driver assertion
    let outBuf = pm.sliceMut[byte](STAGE4_DATA_PHYS, 4096)
    let nOut = procfs.formatFile(core0, procfs.PROC_G_CORES, 0, outBuf)
    if nOut <= 0 || nOut >= 4095 { return 3936 }
    outBuf[nOut] = 0

    // Restore state
    core0.dynArenaBase    = savedDynBase
    core0.cpuCount        = savedCpuCount
    core0.coreId          = savedCoreId
    core0.daemonTaskCount = savedDaemonCnt
    core0.numaNodeCount   = savedNumaCnt
    core0.l3GroupCount    = savedL3Cnt
    core0.hasSmt          = savedHasSmt
    core0.hasHybrid       = savedHasHybrid
    return 0
}

fn runStep40(core0: mut &tcb.CoreLocal, pm: arch.PhysMapper): i32 {
    // Step 40: Declarative EnclaveTag PlacementHint (HiperDispatch-style cache-coupling policy)
    // on simulated 16-core 2-NUMA / 4-CCD / shared-L2 / SMT topologies.
    if !core0.hasPeers() { return 4001 }
    let mp = arch.virtSliceMut[tcb.CorePeerTable](core0.peerTableVa, 1)
    let emptySvc = tcb.zeroServiceCtx()

    // 40.0 Verify EnclaveTag bit encoding preserves ENCLAVE_F_TRACE and round-trips cleanly
    let baseTr = wlm.EnclaveTag{qosClass: wlm.QOS_INTERACTIVE, flags: wlm.ENCLAVE_F_TRACE, deadlineTicks: 5}
    if wlm.placementOf(baseTr) != wlm.PLACE_AUTO { return 4002 }
    let ePack  = wlm.withPlacement(baseTr, wlm.PLACE_PACK_CACHE)
    let eSprd  = wlm.withPlacement(baseTr, wlm.PLACE_SPREAD_BW)
    let eReact = wlm.withPlacement(baseTr, wlm.PLACE_ISOLATE_REACTOR)
    if wlm.placementOf(ePack) != wlm.PLACE_PACK_CACHE || (ePack.flags & wlm.ENCLAVE_F_TRACE) == 0 { return 4003 }
    if wlm.placementOf(eSprd) != wlm.PLACE_SPREAD_BW  || (eSprd.flags & wlm.ENCLAVE_F_TRACE) == 0 { return 4004 }
    if wlm.placementOf(eReact) != wlm.PLACE_ISOLATE_REACTOR || (eReact.flags & wlm.ENCLAVE_F_TRACE) == 0 { return 4005 }
    if ePack.qosClass != wlm.QOS_INTERACTIVE || ePack.deadlineTicks != 5 { return 4006 }

    // Save mutable core0 topology fields
    let savedDynBase   = core0.dynArenaBase
    let savedCpuCount  = core0.cpuCount
    let savedCoreId    = core0.coreId
    let savedDaemonCnt = core0.daemonTaskCount
    let savedNumaCnt   = core0.numaNodeCount
    let savedL3Cnt     = core0.l3GroupCount
    let savedNumaNode  = core0.numaNode
    let savedL3Group   = core0.l3Group
    let savedL2Group   = core0.l2Group
    let savedPhysId    = core0.physCoreId
    let savedHasSmt    = core0.hasSmt
    let savedHasHybrid = core0.hasHybrid
    let savedActCnt    = core0.activeTaskCount

    // --- Setup Topology A: 16-core, 2-NUMA (0..7, 8..15), 4-CCD (0..3, 4..7, 8..11, 12..15), 8 shared-L2 pairs ---
    core0.dynArenaBase    = 0
    core0.cpuCount        = 16
    core0.coreId          = 0
    core0.daemonTaskCount = 1
    core0.activeTaskCount = 0
    core0.numaNodeCount   = 2
    core0.l3GroupCount    = 4
    core0.numaNode        = 0
    core0.l3Group         = 0
    core0.l2Group         = 0
    core0.physCoreId      = 0
    core0.hasSmt          = 0
    core0.hasHybrid       = 0
    for c in 0..16 {
        mp[0].apicIds[c]       = u32(c)
        mp[0].coreNumaNode[c]  = u16(c >> 3)
        mp[0].coreL3Group[c]   = u16(c >> 2)
        mp[0].coreL2Group[c]   = u16(c >> 1)
        mp[0].corePhysId[c]    = u16(c)
        mp[0].coreTopoFlags[c] = 0
    }

    // 40A: PLACE_PACK_CACHE packs 4 threads strictly inside CCD 0 / Node 0 (filling same L2 first!)
    s39ResetLoads(core0, mp, 16)
    let packInter = wlm.withPlacement(s39Enc(wlm.QOS_INTERACTIVE), wlm.PLACE_PACK_CACHE)
    var packMask: u32 = 0
    let pk0 = proc.pickLeastLoadedCore(core0, -1, emptySvc, packInter, true)
    let pk1 = proc.pickLeastLoadedCore(core0, -1, emptySvc, packInter, true)
    let pk2 = proc.pickLeastLoadedCore(core0, -1, emptySvc, packInter, true)
    let pk3 = proc.pickLeastLoadedCore(core0, -1, emptySvc, packInter, true)
    // First 2 picks must fill L2_0 ({0, 1}), next 2 fill L2_1 ({2, 3}), all 4 strictly in CCD 0!
    if mp[0].coreL2Group[int(pk0)] != u16(0) || mp[0].coreL2Group[int(pk1)] != u16(0) { return 4010 }
    packMask = (u32(1) << int(pk0)) | (u32(1) << int(pk1)) | (u32(1) << int(pk2)) | (u32(1) << int(pk3))
    if packMask != u32(0x000f) { return 4011 }

    // QOS_BATCH_BG + PLACE_PACK_CACHE: avoids Core 0, stays strictly inside CCD 0 ({1, 2, 3})
    s39ResetLoads(core0, mp, 16)
    let packBatch = wlm.withPlacement(s39Enc(wlm.QOS_BATCH_BG), wlm.PLACE_PACK_CACHE)
    var packBatchMask: u32 = 0
    for _i in 0..4 {
        let p = proc.pickLeastLoadedCore(core0, -1, emptySvc, packBatch, true)
        if p == 0 || mp[0].coreL3Group[int(p)] != u16(0) { return 4012 }
        packBatchMask |= (u32(1) << int(p))
    }
    if packBatchMask != u32(0x000e) { return 4013 }

    // 40B: PLACE_SPREAD_BW spreads 4 threads across ALL 4 distinct L3 CCDs & BOTH NUMA nodes,
    // and next 4 threads hit ALL 8 distinct L2 clusters!
    s39ResetLoads(core0, mp, 16)
    let spreadInter = wlm.withPlacement(s39Enc(wlm.QOS_INTERACTIVE), wlm.PLACE_SPREAD_BW)
    var ccdMask: u32 = 0
    var l2Mask4: u32 = 0
    var node0Cnt = 0
    var node1Cnt = 0
    for _i in 0..4 {
        let p = proc.pickLeastLoadedCore(core0, -1, emptySvc, spreadInter, true)
        ccdMask |= (u32(1) << int(mp[0].coreL3Group[int(p)]))
        l2Mask4 |= (u32(1) << int(mp[0].coreL2Group[int(p)]))
        if mp[0].coreNumaNode[int(p)] == u16(0) { node0Cnt += 1 } else { node1Cnt += 1 }
    }
    if ccdMask != u32(0x0f) || node0Cnt != 2 || node1Cnt != 2 { return 4020 }
    var l2Mask8 = l2Mask4
    for _i in 0..4 {
        let p = proc.pickLeastLoadedCore(core0, -1, emptySvc, spreadInter, true)
        l2Mask8 |= (u32(1) << int(mp[0].coreL2Group[int(p)]))
    }
    if l2Mask8 != u32(0xff) { return 4021 }

    // 40C: PLACE_ISOLATE_REACTOR keeps Core 1 (the reactor) completely clear while offloading
    // 4 workers onto Cores 2..N without hitting Core 0 (QOS_BATCH_BG or daemon service core) or Core 1!
    core0.coreId     = 1
    core0.numaNode   = 0
    core0.l3Group    = 0
    core0.l2Group    = 0
    core0.physCoreId = 1
    s39ResetLoads(core0, mp, 16)
    let reactBatch = wlm.withPlacement(s39Enc(wlm.QOS_BATCH_BG), wlm.PLACE_ISOLATE_REACTOR)
    for _i in 0..4 {
        let p = proc.pickLeastLoadedCore(core0, -1, emptySvc, reactBatch, true)
        if p == 0 || p == 1 { return 4030 }
    }
    // Also interactive reactor on Core 1 with Core-0 services (on 4-core subset 0..3):
    // all 4 workers must land strictly on sibling App Cores {2, 3} (0 on Core 0, 0 on Core 1)!
    core0.cpuCount      = 4
    core0.numaNodeCount = 1
    core0.l3GroupCount  = 1
    s39ResetLoads(core0, mp, 4)
    let reactInter = wlm.withPlacement(s39Enc(wlm.QOS_INTERACTIVE), wlm.PLACE_ISOLATE_REACTOR)
    var reactMask: u32 = 0
    for _i in 0..4 {
        let p = proc.pickLeastLoadedCore(core0, -1, emptySvc, reactInter, true)
        if p == 0 || p == 1 { return 4031 }
        reactMask |= (u32(1) << int(p))
    }
    if reactMask != u32(0x0c) { return 4032 } // strictly {2, 3}

    // --- Setup Topology B: 16-CPU SMT (8 phys x 2 SMT), 2-NUMA, 4-CCD ---
    core0.cpuCount      = 16
    core0.numaNodeCount = 2
    core0.l3GroupCount  = 4
    core0.hasSmt        = 1
    for c in 0..16 {
        mp[0].apicIds[c]       = u32(c)
        mp[0].coreNumaNode[c]  = u16(c >> 3)
        mp[0].coreL3Group[c]   = u16(c >> 2)
        mp[0].coreL2Group[c]   = u16(c >> 2)
        mp[0].corePhysId[c]    = u16(c >> 1)
        var tf: byte = 0
        if (c & 1) == 1 {
            tf |= tcb.TOPO_F_SMT_SIBLING
            if c == 1 { tf |= tcb.TOPO_F_SVC_SIBLING }
        }
        mp[0].coreTopoFlags[c] = tf
    }
    // 40D: PLACE_PACK_CACHE on SMT (caller on Core 2, CCD 0) fills phys cores in CCD 0 then SMT siblings in CCD 0 BEFORE spilling to CCD 1!
    core0.coreId     = 2
    core0.numaNode   = 0
    core0.l3Group    = 0
    core0.l2Group    = 0
    core0.physCoreId = 1
    s39ResetLoads(core0, mp, 16)
    var smtPackMask: u32 = 0
    for _i in 0..4 {
        let p = proc.pickLeastLoadedCore(core0, -1, emptySvc, packInter, true)
        if mp[0].coreL3Group[int(p)] != u16(0) { return 4040 }
        smtPackMask |= (u32(1) << int(p))
    }
    if smtPackMask != u32(0x000f) { return 4041 }

    // 40E: PLACE_SPREAD_BW on SMT fills all 7 distinct App physical primaries {2,4,6,8,10,12,14} first (0 SMT siblings)!
    core0.coreId     = 0
    core0.numaNode   = 0
    core0.l3Group    = 0
    core0.l2Group    = 0
    core0.physCoreId = 0
    s39ResetLoads(core0, mp, 16)
    var smtSpreadMask: u32 = 0
    for _i in 0..7 {
        let p = proc.pickLeastLoadedCore(core0, -1, emptySvc, spreadInter, true)
        if (mp[0].coreTopoFlags[int(p)] & tcb.TOPO_F_SMT_SIBLING) != 0 || p == 0 { return 4042 }
        smtSpreadMask |= (u32(1) << int(p))
    }
    if smtSpreadMask != u32(0x5554) { return 4043 } // bits 2,4,6,8,10,12,14

    // 40F: PLACE_ISOLATE_REACTOR on SMT protects BOTH reactor Core 2 and its SMT sibling Core 3!
    core0.coreId     = 2
    core0.numaNode   = 0
    core0.l3Group    = 0
    core0.l2Group    = 0
    core0.physCoreId = 1
    s39ResetLoads(core0, mp, 16)
    for _i in 0..4 {
        let p = proc.pickLeastLoadedCore(core0, -1, emptySvc, reactBatch, true)
        if p == 0 || p == 1 || p == 2 || p == 3 { return 4044 }
    }

    // 40G: PLACE_AUTO matches existing default behavior cleanly on 16-CPU SMT (phys-first on CCD 0 -> CCD 1 -> Node 1)
    core0.coreId     = 0
    core0.numaNode   = 0
    core0.l3Group    = 0
    core0.l2Group    = 0
    core0.physCoreId = 0
    s39ResetLoads(core0, mp, 16)
    let autoP1 = proc.pickLeastLoadedCore(core0, -1, emptySvc, s39Enc(wlm.QOS_INTERACTIVE), true)
    if autoP1 != 2 { return 4045 } // App physical primary in CCD 0

    // 40H: Verify /proc/<pid>/enclave & /proc/<pid>/status format placement=packed|spread|reactor
    let savedEnc = core0.tcbs()[2].enclave
    let savedId  = core0.tcbs()[2].id
    let savedSt  = core0.tcbs()[2].state
    core0.tcbs()[2].id = u16(4040)
    core0.tcbs()[2].state = tcb.TaskState.Running
    core0.tcbs()[2].enclave = wlm.withPlacement(s39Enc(wlm.QOS_LATENCY_SLA), wlm.PLACE_SPREAD_BW)
    let pOut = pm.sliceMut[byte](STAGE4_DATA_PHYS, 2048)
    for i in 0..2048 { pOut[i] = 0 }
    let nEnc = procfs.formatFile(core0, procfs.PROC_P_ENCLAVE, u16(4040), mut &pOut[0..1024])
    let nSt  = procfs.formatFile(core0, procfs.PROC_P_STATUS,  u16(4040), mut &pOut[1024..2048])
    core0.tcbs()[2].enclave = savedEnc
    core0.tcbs()[2].id      = savedId
    core0.tcbs()[2].state   = savedSt
    if nEnc <= 0 || nSt <= 0 { return 4050 }

    // Restore state
    core0.dynArenaBase    = savedDynBase
    core0.cpuCount        = savedCpuCount
    core0.coreId          = savedCoreId
    core0.daemonTaskCount = savedDaemonCnt
    core0.numaNodeCount   = savedNumaCnt
    core0.l3GroupCount    = savedL3Cnt
    core0.numaNode        = savedNumaNode
    core0.l3Group         = savedL3Group
    core0.l2Group         = savedL2Group
    core0.physCoreId      = savedPhysId
    core0.hasSmt          = savedHasSmt
    core0.hasHybrid       = savedHasHybrid
    core0.activeTaskCount = savedActCnt
    return 0
}

fn runStep41(core0: mut &tcb.CoreLocal, txPeer: mut &ring.SpscRing, pm: arch.PhysMapper): i32 {
    // Step 41 (Issue #11): NVMe CID aliasing guard, sync-on-async-queue refusal,
    // !hasDsm / non-NVMe BLKDISCARD -EOPNOTSUPP, and async DSM rangePhys lifetime.
    let cd = arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)
    let savedNvme      = cd[0].nvme
    let savedTblPhys   = cd[0].nvmeTablePhys
    let savedFlushes   = cd[0].nvmeFlushes
    let savedDsms      = cd[0].nvmeDsms
    let savedFd2       = core0.tcbs()[2].fds[10]
    let savedFd3       = core0.tcbs()[2].fds[11]
    let savedFd4       = core0.tcbs()[2].fds[12]
    let savedTcb2St    = core0.tcbs()[2].state
    let savedTcb2Rax   = core0.tcbs()[2].regs.rax

    let liveBefore = core0.pool.livePages()
    let sqPhys   = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 4101 } }
    let cqPhys   = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 4102 } }
    let mmioPhys = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 4103 } }
    let mmio2    = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 4104 } }
    let _ = mmio2

    // Note: doorbells live at mmioBase + 0x1000 + mult*stride, so allocate an order-1 (8 KiB) block for mmioBase!
    core0.pool.freeFrame(pm, mmioPhys)
    core0.pool.freeFrame(pm, mmio2)
    let mmioOrd1 = match core0.pool.allocOrderZeroed(pm, 1) { Some(p) { p } None { return 4105 } }

    cd[0].nvmeTablePhys = u64(0)
    cd[0].nvmeFlushes   = u64(0)
    cd[0].nvmeDsms      = u64(0)
    cd[0].nvme.initFromHandoff(
        pm.hhdmBase + mmioOrd1,
        u64(64), sqPhys, cqPhys, u32(4), u32(512), u16(1), byte(0), byte(1),
        false, true, true
    )

    // 41A: CID aliasing guard (cid=64 must NOT alias onto async slot 0!)
    core0.tcbs()[2].state = tcb.TaskState.Waiting
    core0.setCont(2, tcb.SyscallCont.WaitVirtioBlk { physDst: 0, len: 0 })
    core0.tcbs()[2].regs.rax = u64(0xdeadbeef)
    let fSlot = cd[0].nvme.trySubmitFlushNs(
        pm, 1, virtio_blk.IoWaiter.PosixTcb { tcbIdx: u16(2), byteLen: 0, enclave: wlm.EnclaveTag.defaultInteractive() }
    )
    if fSlot != 0 { return 4110 }
    if (cd[0].nvme.freeSlotMask & u32(1)) != 0 { return 4111 }
    if (cd[0].nvme.flushSlotMask & u32(1)) == 0 { return 4112 }

    // 41B: Sync helpers MUST refuse to run while async slots are in flight (freeSlotMask != 0xffff_ffff)
    let extEmpty = nvme.NvmeCtrlExt.empty()
    if cd[0].nvme.syncFlushNs(pm, 1) { return 4113 }
    if cd[0].nvme.dsmDeallocateNs(mut &core0.pool, pm, 1, 0, 8) { return 4114 }
    if cd[0].nvme.ioPagesPreparedOnQueueNs(pm, &extEmpty, 0, false, false, 0, sqPhys, 0, 1) { return 4115 }

    // Inject CQE[0] with cid=64 (64 & 31 == 0!), phase=1, status=0
    let cqDw = pm.sliceMut[u32](cqPhys, 256)
    cqDw[0 * 4 + 3] = (u32(1) << 16) | u32(64)
    proc.completeNvmeCqs(core0, txPeer, pm)
    // cid=64 must be consumed (cqHead==1) WITHOUT touching slot 0 or waking TCB 2!
    if cd[0].nvme.cqHead != 1 { return 4120 }
    if (cd[0].nvme.freeSlotMask & u32(1)) != 0 { return 4121 }
    if (cd[0].nvme.flushSlotMask & u32(1)) == 0 { return 4122 }
    if cd[0].nvmeFlushes != 0 { return 4123 }
    if core0.tcbs()[2].regs.rax != u64(0xdeadbeef) { return 4124 }

    // Now inject real CQE[1] with cid=0, phase=1, status=0
    cqDw[1 * 4 + 3] = (u32(1) << 16) | u32(0)
    proc.completeNvmeCqs(core0, txPeer, pm)
    if cd[0].nvme.cqHead != 2 { return 4125 }
    if cd[0].nvme.freeSlotMask != 0xffff_ffff { return 4126 }
    if cd[0].nvme.flushSlotMask != 0 { return 4127 }
    if cd[0].nvmeFlushes != 1 { return 4128 }
    if core0.tcbs()[2].regs.rax != 0 { return 4129 }

    // 41C: Async trySubmitDsmNs with ext.prpBasePhys==0 allocates 1 rangePhys frame
    // and frees it ONLY when real matching CQE arrives (0 leaks, 0 DMA UAF).
    let livePreDsm = core0.pool.livePages()
    let dSlot = cd[0].nvme.trySubmitDsmNs(
        mut &core0.pool, pm, &extEmpty, 1, 8, 8, virtio_blk.IoWaiter.NvmeDsmSync { freePhys: u64(0) }
    )
    if dSlot != 0 { return 4130 }
    if core0.pool.livePages() != livePreDsm + 1 { return 4131 }
    // Inject mismatched cid=64 again — must NOT free rangePhys or increment nvmeDsms!
    cqDw[2 * 4 + 3] = (u32(1) << 16) | u32(64)
    proc.completeNvmeCqs(core0, txPeer, pm)
    if core0.pool.livePages() != livePreDsm + 1 { return 4132 }
    if cd[0].nvmeDsms != 0 { return 4133 }
    // Now inject real cid=0 CQE — must free rangePhys and increment nvmeDsms!
    cqDw[3 * 4 + 3] = (u32(1) << 16) | u32(0)
    proc.completeNvmeCqs(core0, txPeer, pm)
    if core0.pool.livePages() != livePreDsm { return 4134 }
    if cd[0].nvmeDsms != 1 { return 4135 }
    if cd[0].nvme.freeSlotMask != 0xffff_ffff { return 4136 }

    // 41D: !hasDsm and non-NVMe BLKDISCARD return -EOPNOTSUPP (~u64(94))
    cd[0].nvme.hasDsm = false
    if cd[0].nvme.trySubmitDsmNs(mut &core0.pool, pm, &extEmpty, 1, 0, 8, virtio_blk.IoWaiter.NvmeDsmSync { freePhys: u64(0) }) != -1 { return 4140 }
    if cd[0].nvme.dsmDeallocateNs(mut &core0.pool, pm, 1, 0, 8) { return 4141 }
    core0.tcbs()[2].fds[10] = tcb.FdEntry { kind: tcb.FD_NVME_DEV, flags: 2, targetIdx: 0, offset: 0 }
    core0.tcbs()[2].fds[11] = tcb.FdEntry { kind: tcb.FD_BLKDEV,   flags: 2, targetIdx: 0, offset: 0 }
    core0.tcbs()[2].fds[12] = tcb.FdEntry { kind: tcb.FD_BLKDEV_B, flags: 2, targetIdx: 0, offset: 0 }
    if fdops.sysIoctl(core0, pm, 2, 10, fdops.BLKDISCARD, 0x1000) != ~u64(94) { return 4142 }
    if fdops.sysIoctl(core0, pm, 2, 11, fdops.BLKDISCARD, 0x1000) != ~u64(94) { return 4143 }
    if fdops.sysIoctl(core0, pm, 2, 12, fdops.BLKDISCARD, 0x1000) != ~u64(94) { return 4144 }

    // Cleanup & verify 0 leaked frames
    core0.pool.freeFrame(pm, sqPhys)
    core0.pool.freeFrame(pm, cqPhys)
    core0.pool.freeOrder(pm, mmioOrd1, 1)
    cd[0].nvme            = savedNvme
    cd[0].nvmeTablePhys   = savedTblPhys
    cd[0].nvmeFlushes     = savedFlushes
    cd[0].nvmeDsms        = savedDsms
    core0.tcbs()[2].fds[10] = savedFd2
    core0.tcbs()[2].fds[11] = savedFd3
    core0.tcbs()[2].fds[12] = savedFd4
    core0.tcbs()[2].state   = savedTcb2St
    core0.tcbs()[2].regs.rax = savedTcb2Rax
    if core0.pool.livePages() != liveBefore { return 4150 }
    return 0
}

fn runStep42(core0: mut &tcb.CoreLocal, txPeer: mut &ring.SpscRing, pm: arch.PhysMapper): i32 {
    // Step 42 (Issue #12): clampBlkBatch hardening, VirtIO-Blk trySubmitContigWaiter nSegs>30
    // rejection for QOS_BATCH_BG, lexring QOS_BATCH_BG 64 KiB cap, and NVMe WaitBlkBatch
    // wakeup priority BEFORE redrainNativeRingIfActive.
    let liveBefore = core0.pool.livePages()

    // 42A: wlm.EnclaveTag.clampBlkBatch must preserve callerEnc.flags & callerEnc.deadlineTicks
    // and never adopt forged user flags/deadlines on escalation, invalid tag, or demotion.
    let bgCaller = wlm.EnclaveTag { qosClass: wlm.QOS_BATCH_BG, flags: byte(0x32), deadlineTicks: u16(7) }
    let c0 = wlm.EnclaveTag.clampBlkBatch(u32(0), bgCaller)
    if c0.qosClass != wlm.QOS_BATCH_BG || c0.flags != byte(0x32) || c0.deadlineTicks != u16(7) { return 4201 }
    // Escalation attempt with forged flags=0xff and deadlineTicks=1
    let escTag: u32 = (u32(1) << 16) | (u32(0xff) << 8) | u32(wlm.QOS_LATENCY_SLA)
    let c1 = wlm.EnclaveTag.clampBlkBatch(escTag, bgCaller)
    if c1.qosClass != wlm.QOS_BATCH_BG || c1.flags != byte(0x32) || c1.deadlineTicks != u16(7) { return 4202 }
    // CRITICAL_SYS (0) with forged deadline/flags
    let critTag: u32 = (u32(2) << 16) | (u32(0xaa) << 8) | u32(wlm.QOS_CRITICAL_SYS)
    let c2 = wlm.EnclaveTag.clampBlkBatch(critTag, bgCaller)
    if c2.qosClass != wlm.QOS_BATCH_BG || c2.flags != byte(0x32) || c2.deadlineTicks != u16(7) { return 4203 }
    // Invalid class 0xff with forged deadline/flags
    let badTag: u32 = (u32(9) << 16) | (u32(0x0c) << 8) | u32(0xff)
    let c3 = wlm.EnclaveTag.clampBlkBatch(badTag, bgCaller)
    if c3.qosClass != wlm.QOS_BATCH_BG || c3.flags != byte(0x32) || c3.deadlineTicks != u16(7) { return 4204 }
    // Valid demotion INTERACTIVE -> BATCH_BG still preserves callerEnc.flags & callerEnc.deadlineTicks
    let interCaller = wlm.EnclaveTag { qosClass: wlm.QOS_INTERACTIVE, flags: byte(0x24), deadlineTicks: u16(12) }
    let demTag: u32 = (u32(3) << 16) | (u32(0x02) << 8) | u32(wlm.QOS_BATCH_BG)
    let c4 = wlm.EnclaveTag.clampBlkBatch(demTag, interCaller)
    if c4.qosClass != wlm.QOS_BATCH_BG || c4.flags != byte(0x24) || c4.deadlineTicks != u16(12) { return 4205 }
    // Service ceiling enforcement (ceiling=QOS_INTERACTIVE blocks QOS_LATENCY_SLA even if caller is SLA)
    let ceilCaller = wlm.EnclaveTag { qosClass: wlm.QOS_LATENCY_SLA, flags: byte(0x20), deadlineTicks: u16(5) }
    let c5 = wlm.EnclaveTag.clampBlkBatch(u32(wlm.QOS_LATENCY_SLA), ceilCaller)
    if c5.qosClass != wlm.QOS_INTERACTIVE || c5.flags != byte(0x20) || c5.deadlineTicks != u16(5) { return 4206 }

    // 42B: VirtIO-Blk trySubmitContigWaiter rejects nSegs > 30 for QOS_BATCH_BG
    let cd = arch.virtSliceMut[cold.CoreColdState](core0.coldVa, 1)
    let savedBlkQ = cd[0].blkQueue
    let vqP0 = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 4210 } }
    let vqP1 = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 4211 } }
    let dbPhys = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 4212 } }
    initQueueDescriptors(pm, vqP0)
    cd[0].blkQueue.initFromHandoff(vqP0, vqP1, pm.hhdmBase + dbPhys, 0)
    var scattered: [31]u64 = [0; 31]
    for k in 0..31 {
        // Stride by 8 KiB (2 pages) so every single page is a distinct DMA segment (nSegs == 31)
        scattered[k] = u64(0x200000) + u64(k) * u64(8192)
    }
    let bgEnc = wlm.EnclaveTag { qosClass: wlm.QOS_BATCH_BG, flags: 0, deadlineTicks: 0 }
    let interEnc = wlm.EnclaveTag.defaultInteractive()
    if cd[0].blkQueue.trySubmitContigWaiter(pm, false, 0, &scattered, 31, virtio_blk.IoWaiter.SyncKernel, bgEnc) {
        return 4213
    }
    if cd[0].blkQueue.batchDeferredCount != 1 { return 4214 }
    if cd[0].blkQueue.freeSlotMask != 0xffff_ffff || cd[0].blkQueue.activeContigLen != 0 { return 4215 }
    // Same 31-segment request succeeds for QOS_INTERACTIVE on an idle queue
    if !cd[0].blkQueue.trySubmitContigWaiter(pm, false, 0, &scattered, 31, virtio_blk.IoWaiter.SyncKernel, interEnc) {
        return 4216
    }
    if cd[0].blkQueue.freeSlotMask != 0 || cd[0].blkQueue.activeContigLen != 31 { return 4217 }
    cd[0].blkQueue.restoreSlot0Next(pm, 31)
    cd[0].blkQueue = savedBlkQ
    core0.pool.freeFrame(pm, vqP0)
    core0.pool.freeFrame(pm, vqP1)
    core0.pool.freeFrame(pm, dbPhys)

    // 42C + 42D: lexring QOS_BATCH_BG 64 KiB cap & NVMe WaitBlkBatch priority BEFORE nativeRing redrain
    cd[0].blkQueue.ready = false
    let savedNvme     = cd[0].nvme
    let savedTblPhys  = cd[0].nvmeTablePhys
    let savedNR       = core0.nativeRing
    let savedTcb2St   = core0.tcbs()[2].state
    let savedTcb2Rax  = core0.tcbs()[2].regs.rax
    let savedTcb2Cr3  = core0.tcbs()[2].regs.cr3
    let savedTcb2Enc  = core0.tcbs()[2].enclave

    let sqPhys   = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 4220 } }
    let cqPhys   = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 4221 } }
    let mmioOrd1 = match core0.pool.allocOrderZeroed(pm, 1) { Some(p) { p } None { return 4222 } }
    let tblOrd1  = match core0.pool.allocOrderZeroed(pm, 1) { Some(p) { p } None { return 4223 } }
    let prpOrd5  = match core0.pool.allocOrderZeroed(pm, 5) { Some(p) { p } None { return 4224 } }
    let nrCtrl   = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 4225 } }
    let nrSq     = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 4226 } }
    let nrCq     = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 4227 } }
    let nrArena  = match core0.pool.allocOrderZeroed(pm, 5) { Some(p) { p } None { return 4228 } } // 128 KiB

    cd[0].nvme.initFromHandoff(
        pm.hhdmBase + mmioOrd1,
        u64(1024), sqPhys, cqPhys, u32(4), u32(512), u16(1), byte(0), byte(1),
        false, true, true
    )
    let tbl = pm.sliceMut[nvme.NvmeCoreTable](tblOrd1, 1)
    tbl[0].ctrlCount = u32(1)
    tbl[0].exts[0] = nvme.NvmeCtrlExt.empty()
    tbl[0].exts[0].active = true
    tbl[0].exts[0].nsCount = byte(1)
    tbl[0].exts[0].maxTransferBytes = u32(2 * 1024 * 1024)
    tbl[0].exts[0].prpBasePhys = prpOrd5
    tbl[0].exts[0].ns[0] = nvme.NvmeNsInfo { nsid: u32(1), sectorSize: u32(512), numBlocks4k: u64(1024) }
    cd[0].nvmeTablePhys = tblOrd1

    core0.nativeRing = lexring.AttachedNativeRing {
        active: true,
        ownerTcbIdx: byte(1),
        ctrlPhys: nrCtrl,
        sqPhys: nrSq,
        cqPhys: nrCq,
        arenaPhysBase: nrArena,
        ownerCr3: u64(0)
    }
    let savedTcb1Enc = core0.tcbs()[1].enclave
    core0.tcbs()[1].enclave = interEnc

    // 42C: Submit 128 KiB QOS_BATCH_BG via lexring -> must be rejected with CQE -22 (-EINVAL)
    // and submit 64 KiB QOS_BATCH_BG via lexring -> must succeed (occupies slot 0)!
    let rCtrl = pm.sliceMut[lexring.RingCtrlPage](nrCtrl, 1)
    let rSq   = pm.sliceMut[lexring.SqEntry](nrSq, lexring.SQ_RING_SIZE)
    let rCq   = pm.sliceMut[lexring.CqEntry](nrCq, lexring.CQ_RING_SIZE)
    rSq[0] = lexring.SqEntry {
        opcode: lexring.LXL_OP_BLK_READ_4K, handleIdx: 0, arenaOffset: 0, byteLen: 128 * 1024,
        sectorOrArg: 0, coroPtr: 0x42c1, enclave: bgEnc, flags: 0, pad: [0; 24]
    }
    rSq[1] = lexring.SqEntry {
        opcode: lexring.LXL_OP_BLK_READ_4K, handleIdx: 0, arenaOffset: 0, byteLen: 64 * 1024,
        sectorOrArg: 0, coroPtr: 0x42c2, enclave: bgEnc, flags: 0, pad: [0; 24]
    }
    rCtrl[0].sqTail = u32(2)
    var dummyFenced42c: u32 = 0
    let _w42c = lexring.drainNativeSqWithNvmeTable(
        mut &core0.nativeRing, mut &cd[0].blkQueue, mut &cd[0].nvme, tblOrd1, txPeer, pm, interEnc, u64(0), mut &dummyFenced42c
    )
    if rCtrl[0].sqHead != u32(2) { return 4230 }
    if rCtrl[0].cqTail != u32(1) { return 4231 }
    if rCq[0].coroPtr != u64(0x42c1) || rCq[0].result != -22 { return 4232 }
    if cd[0].nvme.inFlightCount() != 1 { return 4233 }
    rCtrl[0].cqHead = u32(1)

    // Complete slot 0 so queue is clean before 42D
    let cqDw = pm.sliceMut[u32](cqPhys, 256)
    cqDw[0 * 4 + 3] = (u32(1) << 16) | u32(0)
    proc.completeNvmeCqs(core0, txPeer, pm)
    if cd[0].nvme.inFlightCount() != 0 { return 4234 }
    if rCtrl[0].cqTail != u32(2) || rCq[1].coroPtr != u64(0x42c2) || rCq[1].result != 65536 { return 4235 }
    rCtrl[0].cqHead = u32(2)

    // 42D: Fill 24 NVMe slots (inFlight == 24), queue a pending QOS_BATCH_BG SQE in nativeRing,
    // AND park TCB 2 in deferred WaitBlkBatch(waitMask=0, deferBatch=1) with a real 1-entry user batch.
    let userCr3 = match vm.newUserPml4(mut &core0.pool, pm, core0.kernelCr3) {
        Ok(c) { c }
        Err(_) { return 4240 }
    }
    let entPhys = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 4241 } }
    let bufPhys = match core0.pool.allocZeroed(pm) { Some(p) { p } None { return 4242 } }
    let entVa: u64 = 0x0000_0000_4000_0000
    let bufVa: u64 = 0x0000_0000_4000_1000
    match vm.mapUserPage(mut &core0.pool, pm, userCr3, entVa, entPhys, vm.PTE_WRITABLE | vm.PTE_NX) {
        Ok(_) {} Err(_) { return 4243 }
    }
    match vm.mapUserPage(mut &core0.pool, pm, userCr3, bufVa, bufPhys, vm.PTE_WRITABLE | vm.PTE_NX) {
        Ok(_) {} Err(_) { return 4244 }
    }
    let entSl = pm.sliceMut[byte](entPhys, 4096)
    ring.putU64LE(mut &entSl, 0, u64(0))
    ring.putU64LE(mut &entSl, 8, bufVa)
    ring.putU32LE(mut &entSl, 16, u32(0))
    ring.putU32LE(mut &entSl, 20, u32(wlm.QOS_BATCH_BG))

    core0.tcbs()[2].regs.cr3 = userCr3
    core0.tcbs()[2].enclave = bgEnc
    core0.tcbs()[2].regs.rax = u64(0xdeadbeef)

    // Occupy slots 0..23 with 24 in-flight SyncKernel ops
    for k in 0..24 {
        let s = cd[0].nvme.trySubmit512(pm, false, u64(k * 8), bufPhys, virtio_blk.IoWaiter.SyncKernel, bgEnc)
        if s < 0 { return 4245 }
    }
    if cd[0].nvme.inFlightCount() != 24 { return 4246 }

    // Calling advanceNvmeBlkBatch while inFlight==24 must park TCB 2 with waitMask==0, deferBatch==1
    if !proc.advanceNvmeBlkBatch(core0, pm, 2, entVa, 1, 0, byte(0), 0, 0) { return 4247 }
    var parkedDeferred = false
    match core0.tcbPtrRo(2)[0].cont {
        tcb.SyscallCont.WaitBlkBatch(_, _, _, _, _, _, isNv, _, _, dB, wM) {
            if isNv == 1 && dB == 1 && wM == 0 { parkedDeferred = true }
        }
        else {}
    }
    if !parkedDeferred { return 4248 }

    // Now enqueue a competing QOS_BATCH_BG SQE in nativeRing (sq[2]) while inFlight==24
    rSq[2] = lexring.SqEntry {
        opcode: lexring.LXL_OP_BLK_READ_4K, handleIdx: 0, arenaOffset: 0, byteLen: 4096,
        sectorOrArg: 0, coroPtr: 0x42d0, enclave: bgEnc, flags: 0, pad: [0; 24]
    }
    rCtrl[0].sqTail = u32(3)

    // Complete slot 0 (1 slot freed -> inFlight drops 24 -> 23)!
    // completeNvmeCqs MUST wake parked WaitBlkBatch (TCB 2) FIRST, grabbing slot 0,
    // so nativeRing sqHead MUST remain 2 (cannot starve WaitBlkBatch!).
    cqDw[1 * 4 + 3] = (u32(1) << 16) | u32(0)
    proc.completeNvmeCqs(core0, txPeer, pm)
    if cd[0].nvme.inFlightCount() != 24 { return 4249 }
    if rCtrl[0].sqHead != u32(2) { return 4250 }
    var grabbedSlot0 = false
    match core0.tcbPtrRo(2)[0].cont {
        tcb.SyscallCont.WaitBlkBatch(_, _, _, _, _, _, isNv, _, _, _, wM) {
            if isNv == 1 && wM == u32(1) { grabbedSlot0 = true }
        }
        else {}
    }
    if !grabbedSlot0 { return 4251 }

    // Complete slot 0 again -> TCB 2 finishes (rax==1, cont==None) AND nativeRing now drains sq[2] into slot 0!
    cqDw[2 * 4 + 3] = (u32(1) << 16) | u32(0)
    proc.completeNvmeCqs(core0, txPeer, pm)
    if core0.tcbs()[2].regs.rax != u64(1) { return 4252 }
    if rCtrl[0].sqHead != u32(3) { return 4253 }
    core0.eevdfRemoveSlot(u16(2))

    // Cleanup all allocated frames & verify 0 leaks
    let _freed42 = vm.freeUserAddressSpace(mut &core0.pool, pm, userCr3)
    core0.pool.freeFrame(pm, sqPhys)
    core0.pool.freeFrame(pm, cqPhys)
    core0.pool.freeOrder(pm, mmioOrd1, 1)
    core0.pool.freeOrder(pm, tblOrd1, 1)
    core0.pool.freeOrder(pm, prpOrd5, 5)
    core0.pool.freeFrame(pm, nrCtrl)
    core0.pool.freeFrame(pm, nrSq)
    core0.pool.freeFrame(pm, nrCq)
    core0.pool.freeOrder(pm, nrArena, 5)
    cd[0].blkQueue          = savedBlkQ
    cd[0].nvme              = savedNvme
    cd[0].nvmeTablePhys     = savedTblPhys
    core0.nativeRing        = savedNR
    core0.tcbs()[1].enclave = savedTcb1Enc
    core0.tcbs()[2].state   = savedTcb2St
    core0.tcbs()[2].regs.rax = savedTcb2Rax
    core0.tcbs()[2].regs.cr3 = savedTcb2Cr3
    core0.tcbs()[2].enclave  = savedTcb2Enc
    if core0.pool.livePages() != liveBefore { return 4260 }
    return 0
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

#define RAM_BYTES        (36u * 1024u * 1024u)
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
static struct __COLD_TYPE__ g_cold0;
static struct __COLD_TYPE__ g_cold1;
static struct __PEER_TYPE__ g_peers0;
static struct __PEER_TYPE__ g_peers1;
static struct __RING_TYPE__ g_ring0to1;
static struct __RING_TYPE__ g_ring1to0;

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
    memset(&g_cold0, 0, sizeof(g_cold0));
    memset(&g_cold1, 0, sizeof(g_cold1));
    memset(&g_peers0, 0, sizeof(g_peers0));
    memset(&g_peers1, 0, sizeof(g_peers1));
    memset(&g_ring0to1, 0, sizeof(g_ring0to1));
    memset(&g_ring1to0, 0, sizeof(g_ring1to0));
    g_core0.f_coldVa = (uint64_t)(uintptr_t)&g_cold0;
    g_core1.f_coldVa = (uint64_t)(uintptr_t)&g_cold1;
    g_core0.f_peerTableVa = (uint64_t)(uintptr_t)&g_peers0;
    g_core1.f_peerTableVa = (uint64_t)(uintptr_t)&g_peers1;

    _Static_assert(offsetof(struct __CORE_TYPE__, f_inCommitSection) == 149, "CoreLocal.inCommitSection != 149");
    _Static_assert(offsetof(struct __CORE_TYPE__, f_padRec) == 150, "CoreLocal.padRec != 150");
    _Static_assert(offsetof(struct __CORE_TYPE__, f_peerTableVa) == 336, "CoreLocal.peerTableVa != 336");
    _Static_assert(offsetof(struct __CORE_TYPE__, f_inboundPendingReady) == 634, "CoreLocal.inboundPendingReady != 634");
    _Static_assert(sizeof(struct __PEER_TYPE__) <= 24576, "CorePeerTable sizeof exceeded 24576");
    _Static_assert(offsetof(struct __PEER_TYPE__, f_inboundPending) == 18944, "CorePeerTable.inboundPending != 18944");
    _Static_assert((offsetof(struct __PEER_TYPE__, f_inboundPending) % 64) == 0, "CorePeerTable.inboundPending not 64B aligned");
    _Static_assert(offsetof(struct __PEER_TYPE__, f_wakeSeq) == 24448, "CorePeerTable.wakeSeq != 24448");
    _Static_assert((offsetof(struct __PEER_TYPE__, f_wakeSeq) % 64) == 0, "CorePeerTable.wakeSeq not 64B aligned");
    _Static_assert(sizeof(struct __RING_TYPE__) == 16576, "SpscRing sizeof != 16576");
    _Static_assert(offsetof(struct __RING_TYPE__, f_pendingBytePtr) == 8, "SpscRing.pendingBytePtr != 8");
    _Static_assert(offsetof(struct __RING_TYPE__, f_ringMask) == 16, "SpscRing.ringMask != 16");
    _Static_assert(offsetof(struct __RING_TYPE__, f_tail) == 64, "SpscRing.tail != 64");
    _Static_assert(offsetof(struct __RING_TYPE__, f_consumerSleeping) == 128, "SpscRing.consumerSleeping != 128");
    _Static_assert(offsetof(struct __RING_TYPE__, f_consumerWakeSeqPtr) == 152, "SpscRing.consumerWakeSeqPtr != 152");
    _Static_assert(offsetof(struct __RING_TYPE__, f_slots) == 192, "SpscRing.slots != 192");
    _Static_assert(sizeof(struct __CORE_TYPE__) <= 20480, "CoreLocal sizeof exceeded 20480");
    _Static_assert(sizeof(struct __COLD_TYPE__) <= 32768, "CoreColdState sizeof exceeded 32768");
    assert(g_core0.f_inCommitSection == 0);
    assert(g_core1.f_inCommitSection == 0);
    printf("PASS CoreLocal.inCommitSection ABI/default: offset=149, sizeof=%zu, default=0\\n", sizeof(struct __CORE_TYPE__));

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

    /* ---- Step 11: Phase B (B1): VirtIO 8-slot headroom & Tiered WLM rings ---- */
    rc = bspMain(11, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 11 failed rc=%d\\n", rc); return 1; }
    printf("PASS Phase B B1: 8-slot DMA headroom, EEVDF QoS ordering & zero batch starvation\\n");

    /* ---- Step 12: Phase 17 COW cloneUserAddressSpace + resolveCowPage + refcount zero-leak ---- */
    rc = bspMain(12, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 12 failed rc=%d\\n", rc); return 1; }
    printf("PASS Phase 17 COW: cloneUserAddressSpace shared-frame refcounting + resolveCowPage + zero-leak\\n");

    /* ---- Step 14: Phase 20 CorePs2 raw ring & CoreFb.glyphRow/initRaw/writeStr/formatStatus ---- */
    rc = bspMain(14, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 14 failed rc=%d\\n", rc); return 1; }
    printf("PASS Phase 20 Ps2+Fb: CorePs2 raw 64-pair ring + 8x8 glyphRow + pixel render + /proc/fb\\n");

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

    /* ---- Step 17: Milestone F1 CoreLexFs Ring-0 SHM Bridge & Zero-Leak Pin/Unpin ---- */
    rc = bspMain(17, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 17 (CoreLexFs) failed rc=%d\\n", rc); return 1; }
    printf("PASS F1 Host: CoreLexFs 32-slot channel SHM pin/unpin, waiter queue, writeSlotReqToShm, slotDataReadBytes, fillStatBuf (0 leaked frames)\\n");

    /* ---- Step 18: Milestone D5 AMD-Vi 4-level v1 I/O Page-Table Layout & Zero-Leak ---- */
    rc = bspMain(18, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 18 (AMD-Vi v1 PT) failed rc=%d\\n", rc); return 1; }
    printf("PASS D5 Host: AMD-Vi 4-level v1 PT (PR=1, NextLevel=3/2/1/0, IR/IW) map/unmap/free (0 leaked frames)\\n");

    /* ---- Step 19: Milestone G1 /proc Virtual Filesystem Formatting & Lookup ---- */
    rc = bspMain(19, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 19 (/proc) failed rc=%d\\n", rc); return 1; }
    {
        const char *p_base = (const char *)(ram + STAGE4_DATA_PHYS);
        const char *p_stat = p_base + 0;
        const char *p_mem  = p_base + 1536;
        const char *p_up   = p_base + 3072;
        const char *p_load = p_base + 4608;
        const char *p_lk   = p_base + 6144;
        const char *p_pstat = p_base + 7680;
        const char *p_pstatus = p_base + 9216;
        const char *p_pstatm = p_base + 10752;
        const char *p_pcmd = p_base + 12288;
        const char *p_penc = p_base + 16384;

        assert(strstr(p_stat, "cpu  120 0 23 903 0 0 0 0 0 0\\n") != NULL);
        assert(strstr(p_stat, "cpu0 120 0 23 380 0 0 0 0 0 0\\n") != NULL);
        assert(strstr(p_stat, "cpu1 0 0 0 523 0 0 0 0 0 0\\n") != NULL);
        assert(strstr(p_stat, "ctxt 420\\nbtime 1700000000\\nprocesses 4\\nprocs_running 1\\nprocs_blocked 0\\n") != NULL);
        assert(strstr(p_mem, "MemTotal:") != NULL && strstr(p_mem, "MemFree:") != NULL && strstr(p_mem, "MemAvailable:") != NULL && strstr(p_mem, "SReclaimable:") != NULL);
        assert(strcmp(p_up, "5.23 9.03\\n") == 0);
        assert(strcmp(p_load, "0.10 0.05 0.02 1/2 3\\n") == 0);
        assert(strstr(p_lk, "version=0.1.0-shared-nothing cpus=2 ticks=5230 syscalls=300 preempts=120") != NULL);
        assert(strstr(p_lk, "busy_ticks=1200 idle_ticks=9030 idle_wakeups=450 tickless=0 tsc_mhz=0 hwp=0 c0_wakeups=450 c1_wakeups=0 fs_cache_hits=0 fs_cache_misses=0 fs_pinned_ro_pages=0 smep=0 umip=0 pcid=0 rdrand=0 rng_secure=0 svm=0 vmx=0 cat=0 lexvm_active=0 lexvm_vmexits=0 kernel_ver=1 hotswaps=0 schema=3 swap_refused=none extra_ports=256 wlm_crit=1 wlm_inter=2 wlm_batch=3 wlm_dma_reserved=8 numa_nodes=1 ring_slots=256 eevdf_picks=0 eevdf_preempts=0 eevdf_vclock=0 eevdf_donations=0 service_core_borrows=0 service_core_reclaims=0 service_core_poll_hits=0 service_core_poll_spins=0 service_core_poll_misses=0 sock_migrations=0 sock_mig_forwards=0 thread_migrations=0 nvme_flushes=0 nvme_dsm=0 nvme_batch_deferred=0 nvme_batch_max_inflight=0 nvme_max_inflight=0 nvme_ctrls=0 nvme_io_ops=0 blk_batch_deferred=0 blk_b_flushes=0\\n") != NULL);
        assert(strncmp(p_pstat, "2 (htop) S 1 2 2 0 -1 0 0 0 0 0 14 0 0 0 20 0 1 0 2 655360 160 ", 61) == 0);
        /* Count space-separated fields in /proc/2/stat -> must be exactly 52 */
        int fields = 0, in_tok = 0;
        for (const char *q = p_pstat; *q && *q != '\\n'; q++) {
            if (*q == ' ') { in_tok = 0; } else if (!in_tok) { in_tok = 1; fields++; }
        }
        assert(fields == 52);
        assert(strstr(p_pstatus, "Name:\\thtop\\nState:\\tS (sleeping)\\nTgid:\\t2\\nPid:\\t2\\nPPid:\\t1\\n") != NULL);
        assert(strstr(p_pstatus, "VmSize:\\t640 kB\\nVmRSS:\\t640 kB\\nThreads:\\t1\\n") != NULL);
        assert(strstr(p_pstatus, "Qos:\\t1\\nEnclave:\\tlatency-sla\\nPlacement:\\tauto\\n") != NULL);
        assert(strstr(p_penc, "qos: 2 (interactive)\\ndeadline_ticks: 0\\nflags: 0x0\\nnice: 0\\nioprio: 0x4004\\ncaps: 0x1234\\ncore: 0\\nservice_id: 0\\nteam_id: 0\\nisolation: 0x0\\nvip: 0.0.0.0\\neevdf: weight=1024 slice=4 vruntime=0 vdeadline=0 base_weight=1024 donated=0\\nplacement=auto\\n") != NULL);
        assert(strcmp(p_pstatm, "160 160 0 0 0 0 0\\n") == 0);
        assert(strcmp(p_pcmd, "/bin/htop") == 0);
        /* Verify /proc & /proc/2 getdents64 dirent names */
        const char *req_root[] = { ".", "..", "stat", "meminfo", "loadavg", "uptime", "lexkernel", "ffdc", "ffdc_lbr", "acpi", "pci", "fb", "self", "cores", "1", "2" };
        const uint8_t *d_root = (const uint8_t *)(p_base + 13824);
        int seen_root = 0;
        for (int off = 0; off < 1536; ) {
            uint16_t rl = (uint16_t)d_root[off + 16] | ((uint16_t)d_root[off + 17] << 8);
            if (rl == 0) break;
            const char *nm = (const char *)(d_root + off + 19);
            for (int k = 0; k < 16; k++) {
                if (strcmp(nm, req_root[k]) == 0) seen_root |= (1 << k);
            }
            off += rl;
        }
        assert(seen_root == ((1 << 16) - 1));
        const char *req_pid[] = { ".", "..", "stat", "statm", "cmdline", "status", "enclave" };
        const uint8_t *d_pid = (const uint8_t *)(p_base + 15360);
        int seen_pid = 0;
        for (int off = 0; off < 1024; ) {
            uint16_t rl = (uint16_t)d_pid[off + 16] | ((uint16_t)d_pid[off + 17] << 8);
            if (rl == 0) break;
            const char *nm = (const char *)(d_pid + off + 19);
            for (int k = 0; k < 7; k++) {
                if (strcmp(nm, req_pid[k]) == 0) seen_pid |= (1 << k);
            }
            off += rl;
        }
        assert(seen_pid == ((1 << 7) - 1));
    }
    printf("PASS G1 Host: /proc/stat, meminfo, uptime, loadavg, lexkernel, /proc/<pid>/* (52 fields) + getdents64 + lookup/self\\n");

    /* ---- Step 20: Milestone PM1 SpscRing wakeSeq doorbell + DSDT _S5_ scanner ---- */
    _Static_assert(sizeof(struct __RING_TYPE__) == 16576, "SpscRing sizeof != 16576");
    rc = bspMain(20, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 20 (PM1) failed rc=%d\\n", rc); return 1; }
    printf("PASS PM1 Host: SpscRing wakeSeq doorbell + ABI (sizeof==16576) + static DSDT _S5_ scanner (SLP_TYPa=5)\\n");

    /* ---- Step 21: H1A Order-9 Buddy PMM (100x 2 MiB cycles + splits/coalesce + 2M PTE_HUGE COW) ---- */
    rc = bspMain(21, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 21 (H1A) failed rc=%d\\n", rc); return 1; }
    printf("PASS H1A Host: 100x Order-9 (2 MiB) cycles, mixed splits/coalescing & PTE_HUGE COW (0 leaked frames)\\n");

    /* ---- Step 22: H1B 256-FD overflow frame + 256-watch epoll frame zero-leak ---- */
    rc = bspMain(22, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 22 (H1B) failed rc=%d\\n", rc); return 1; }
    printf("PASS H1B Host: Tcb 256-FD overflow frame alloc/clone/free + EpollInst 256-watch frame zero-leak\\n");

    /* ---- Step 23: G2 PTY slot alloc, unlock, m2s/s2m, SIGWINCH, Ctrl+C, Ctrl+D & zero-leak ---- */
    rc = bspMain(23, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 23 (G2 PTY) failed rc=%d\\n", rc); return 1; }
    printf("PASS G2 Host: pty.lxl slot alloc/unlock, m2s/s2m read/write, SIGWINCH/SIGINT/EOF, 0 leaked frames\\n");

    /* ---- Step 24: V1 4-level AMD NPT & Intel EPT map, lookup & zero-leak teardown ---- */
    rc = bspMain(24, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 24 (V1 NPT/EPT) failed rc=%d\\n", rc); return 1; }
    printf("PASS V1 Host: 4-level AMD NPT & Intel EPT map/lookup/teardown (0 leaked table frames, guest RAM preserved)\\n");

    /* ---- Step 25: P6 PTE_DEMAND map/read/write/fault/clone/unmap/free zero-leak ---- */
    rc = bspMain(25, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 25 (P6 PTE_DEMAND) failed rc=%d\\n", rc); return 1; }
    printf("PASS P6 Host: PTE_DEMAND alloc/fault/copyFromUser/copyToUser/clone/unmap/free (0 leaked frames)\\n");

    /* ---- Step 26: BM1 Host Multi-DRHD, DMAR RMRR, IVRS IVMD, 1:1 mapIdentityRange & u32 x2APIC > 255 ---- */
    rc = bspMain(26, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 26 (BM1 Multi-DRHD/RMRR/IVMD/x2APIC) failed rc=%d\\n", rc); return 1; }
    printf("PASS BM1 Host: Multi-DRHD scope, DMAR RMRR + IVRS IVMD, 1:1 mapIdentityRange (0 leaked frames) & u32 x2APIC > 255\\n");

    /* ---- Step 27: Gate 62a Host VipRouteEntry (40B/order-5) + Fail-Closed Team Fencing ---- */
    rc = bspMain(27, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 27 (Gate 62a VipRouteEntry/Team Fencing) failed rc=%d\\n", rc); return 1; }
    printf("PASS Gate 62a Host: VipRouteEntry 40B order-5 slab, fail-closed ACL bitmask & underlay port fencing (0 leaked frames)\\n");

    /* ---- Step 28: Zero-Lock Pending-Ring Summary (cold-ring skip + multi-word u64 scan) ---- */
    rc = bspMain(28, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 28 (Pending-Ring Summary) failed rc=%d\\n", rc); return 1; }
    printf("PASS Pending-Ring Summary Host: SpscRing.pendingBytePtr + 64B-aligned inboundPending 8-byte scan\\n");

    /* ---- Step 29: ACPI SRAT Parser (LAPIC/x2APIC + Memory Affinity) + /proc/cores ---- */
    rc = bspMain(29, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 29 (SRAT + /proc/cores) failed rc=%d\\n", rc); return 1; }
    {
        const char *p_cores = (const char *)(ram + STAGE4_DATA_PHYS);
        assert(strstr(p_cores, "core=0 apic=0 numa=0 l3=0 ") != NULL);
        assert(strstr(p_cores, "core=1 apic=1 numa=0 l3=0 ") != NULL);
        assert(strstr(p_cores, "core=2 apic=2 numa=1 l3=1 ") != NULL);
        assert(strstr(p_cores, "core=3 apic=3 numa=1 l3=1 ") != NULL);
        assert(strstr(p_cores, "total_pages=") != NULL);
        assert(strstr(p_cores, "tlb_shootdowns=") != NULL);
    }
    printf("PASS NUMA SRAT Host: parseSrat (2 nodes, LAPIC+x2APIC+Mem) + numaNodeForApic + /proc/cores\\n");

    /* ---- Step 30: MAX_CORES=255 Scale (CoreMask, 64-slot SpscRing, high-word pending scan, 128-CPU SRAT) ---- */
    rc = bspMain(30, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 30 (MAX_CORES=255 scale) failed rc=%d\\n", rc); return 1; }
    printf("PASS 255-Core Scale Host: CoreMask[4]u64, adaptive 64-slot SpscRing (261 MiB @ 255c), high-word pending scan & 128-CPU SRAT\\n");

    /* ---- Step 31: Per-Core EEVDF Scheduler (weighted fairness, nice, SLA preemption, work-conserving, dynamic slots zero-leak) ---- */
    rc = bspMain(31, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 31 (EEVDF Scheduler) failed rc=%d\\n", rc); return 1; }
    printf("PASS EEVDF Host: weighted fairness (8:1 inter/batch, ~2:1 nice 0/5), SLA wakeup preemption, work-conserving batch, CRITICAL_SYS & dynamic slots (0 leaked frames)\\n");

    /* ---- Step 32: IPC Weight / Enclave Donation (eevdfDonateTo, eevdfSyncLexFsDonation, lease expiry, telemetry) ---- */
    rc = bspMain(32, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 32 (IPC Weight Donation) failed rc=%d\\n", rc); return 1; }
    {
        const char *enc_s = (const char *)(ram + STAGE4_DATA_PHYS);
        const char *lk_s  = (const char *)(ram + STAGE4_DATA_PHYS + 1024);
        assert(strstr(enc_s, "weight=4096 slice=2 vruntime=") != NULL);
        assert(strstr(enc_s, "base_weight=128 donated=3968") != NULL);
        assert(strstr(lk_s, "eevdf_donations=") != NULL);
        const char *dp = strstr(lk_s, "eevdf_donations=");
        assert(dp != NULL && strtoull(dp + 16, NULL, 10) >= 3ULL);
    }
    printf("PASS IPC Donation Host: BATCH_BG server boosted to SLA (4096) beats INTERACTIVE hog, exact CoreLexFs sync & drain to 0, 3-tick lease auto-expiry, /proc telemetry (0 leaked frames)\\n");

    /* ---- Step 33: Ring-3 Resource Manager Host Test ---- */
    rc = bspMain(33, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 33 (Ring-3 Resource Manager) failed rc=%d\\n", rc); return 1; }
    printf("PASS Ring-3 ResMgr Host: /dev/lexres_test prefix mount (/dev -EBUSY), OP_IOCTL packing, LEXFS_WAKE_F_POLL_READY + epoll wake, clean unmount/remount (0 leaked frames)\\n");

    /* ---- Step 34: Stage 1 IPv6 Core Stack, NDP, Dual-Stack TCP/UDP & Lazy SockExt Slab ---- */
    _Static_assert(sizeof(struct __SOCKEXT_TYPE__) == 256, "SockExt sizeof != 256");
    rc = bspMain(34, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 34 (IPv6 Core Stack & SockExt) failed rc=%d\\n", rc); return 1; }
    printf("PASS Stage 1 IPv6 Host: addr helpers, v6/ICMPv6 csums, RS/RA SLAAC, Echo, NS->NA, ::1 & dual-stack TCP/UDP, V6ONLY, ext TCP6 handshake, 520-sock SockExt slab (sizeof==256, 0 leaked frames)\\n");

    /* ---- Step 35: Stage 3 WAN TCP (Options, WScale >64K, TS/PAWS, Zero-Copy OOO/SACK/DSACK, SACK Fast Recovery, SYN Cookies v4/v6) ---- */
    rc = bspMain(35, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 35 (WAN TCP Options/WScale/SACK/OOO/SYN Cookies) failed rc=%d\\n", rc); return 1; }
    printf("PASS Stage 3 WAN TCP Host: opts round-trip, WScale 256KiB, TS/PAWS, zero-copy OOO/SACK/DSACK, SACK selective fast recovery (2/6 holes), SYN cookies v4+v6 (0 leaked frames)\\n");

    /* ---- Step 36: Stage 4 RFC 6298 RTT/RTO + Integer-Only CUBIC + 2-CoreNet WAN Simulator (v4 + v6, 256 KiB w/ loss & reorder) ---- */
    rc = bspMain(36, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 36 (Stage 4 CUBIC & WAN Simulator) failed rc=%d\\n", rc); return 1; }
    {
        const uint64_t *r = (const uint64_t *)(ram + REPORT_PHYS);
        printf("PASS Stage 4 WAN CUBIC Host: icbrt64 exact, SRTT=%lluus RTO=%lluticks (+exp backoff), "
               "IPv4 256KiB (ss_max=%lluB beta_ss=%lluB post_rec=%lluB drops=%llu reorders=%llu rtos=%llu), "
               "IPv6 256KiB (ss_max=%lluB beta_ss=%lluB post_rec=%lluB drops=%llu reorders=%llu rtos=%llu), 0 leaked frames\\n",
               (unsigned long long)r[0], (unsigned long long)r[1],
               (unsigned long long)r[2], (unsigned long long)r[3], (unsigned long long)r[4],
               (unsigned long long)r[5], (unsigned long long)r[6], (unsigned long long)r[7],
               (unsigned long long)r[8], (unsigned long long)r[9], (unsigned long long)r[10],
               (unsigned long long)r[11], (unsigned long long)r[12], (unsigned long long)r[13]);
    }

    /* ---- Step 37: Stage 5 AF_NETLINK (NETLINK_ROUTE / rtnetlink) ---- */
    rc = bspMain(37, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 37 (Stage 5 AF_NETLINK / rtnetlink) failed rc=%d\\n", rc); return 1; }
    printf("PASS Stage 5 AF_NETLINK Host: bind auto-pid/conflict, RTM_GETLINK (lo+eth0+single+ENODEV), RTM_GETADDR (v4/v6/UNSPEC), RTM_GETROUTE (v4+v6), 96B multi-recv pagination, NLMSG_DONE, NLMSG_ERROR (-EOPNOTSUPP), 0 leaked frames\\n");

    /* ---- Step 38: Stage 6 SOCK_RAW & Unprivileged SOCK_DGRAM ICMP / ICMPv6 Ping Sockets ---- */
    rc = bspMain(38, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 38 (Stage 6 ICMP/ICMPv6 Ping) failed rc=%d\\n", rc); return 1; }
    printf("PASS Stage 6 ICMP/ICMPv6 Host: IPv4/IPv6 SOCK_RAW (20B v4 hdr / 0B v6 hdr) + SOCK_DGRAM ping (auto-ID overwrite, ID filter, FIFO x3), external frame RX, 0 leaked frames\\n");

    /* ---- Step 39: Elastic Service Core + Full Hardware Topology Placement (SMT, Core-0 Sibling, L2 Cluster, 1-NUMA Multi-CCD L3, Hybrid P/E) ---- */
    rc = bspMain(39, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 39 (Elastic Service Core + Hardware Topology) failed rc=%d\\n", rc); return 1; }
    {
        const char *p_cores = (const char *)(ram + STAGE4_DATA_PHYS);
        assert(strstr(p_cores, "core=0 apic=0 numa=0 l3=0 l2=0 phys=0 smt=0 type=P ") != NULL);
        assert(strstr(p_cores, "core=4 apic=4 numa=0 l3=0 l2=4 phys=4 smt=0 type=E ") != NULL);
    }
    printf("PASS Elastic Service Core & Topology Host: SMT 4c/8t phys-first + Core-0 sibling protection, L2 cluster spread, 1-NUMA multi-CCD L3 locality, Intel Hybrid P/E WLM + /proc/cores\\n");

    /* ---- Step 40: Declarative EnclaveTag PlacementHint (HiperDispatch Cache-Coupling Policy) ---- */
    rc = bspMain(40, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 40 (EnclaveTag PlacementHint) failed rc=%d\\n", rc); return 1; }
    {
        const char *p_enc = (const char *)(ram + STAGE4_DATA_PHYS);
        const char *p_st  = (const char *)(ram + STAGE4_DATA_PHYS + 1024);
        assert(strstr(p_enc, "flags: 0x8\\n") != NULL);
        assert(strstr(p_enc, "placement=spread\\n") != NULL);
        assert(strstr(p_st, "Enclave:\\tlatency-sla\\nPlacement:\\tspread\\n") != NULL);
    }
    printf("PASS EnclaveTag PlacementHint Host (Step 40): 16-core 2-NUMA/4-CCD/shared-L2/SMT PACK_CACHE, SPREAD_BW, ISOLATE_REACTOR, AUTO & /proc/enclave\\n");

    /* ---- Step 41: NVMe CID aliasing guard, sync-on-async refusal, !hasDsm -EOPNOTSUPP, async DSM frame lifetime ---- */
    rc = bspMain(41, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 41 (NVMe CID/DSM/sync guard) failed rc=%d\\n", rc); return 1; }
    printf("PASS NVMe Hardening Host (Step 41): CID>=64 guard, sync-on-async refusal, !hasDsm & non-NVMe BLKDISCARD -EOPNOTSUPP, async DSM rangePhys lifetime\\n");

    /* ---- Step 42: Issue #12 clampBlkBatch hardening, VirtIO nSegs>30 reject, lexring 64K cap & WaitBlkBatch anti-livelock ---- */
    rc = bspMain(42, &g_core0, &g_core1, &g_ring0to1, &g_ring1to0,
                 hhdm, (uint64_t)(uintptr_t)elf_bytes, (uint64_t)elf_len,
                 (uint64_t)(uintptr_t)&db0, (uint64_t)(uintptr_t)&db1, REPORT_PHYS);
    if (rc != 0) { fprintf(stderr, "Step 42 (Issue #12 QoS & WaitBlkBatch anti-livelock) failed rc=%d\\n", rc); return 1; }
    printf("PASS Issue #12 QoS Host (Step 42): clampBlkBatch hardening, VirtIO nSegs>30 reject, lexring 64KiB cap & WaitBlkBatch wakeup priority\\n");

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
        cold_type = find_one(r"\bstruct\s+(S\d+_cold_CoreColdState)\b", c_src, "CoreColdState")
        peer_type = find_one(r"\bstruct\s+(S\d+_tcb_CorePeerTable)\b", c_src, "CorePeerTable")
        ring_type = find_one(r"\bstruct\s+(S\d+_ring_SpscRing)\b", c_src, "SpscRing")
        sockext_type = find_one(r"\bstruct\s+(S\d+_net_SockExt)\b", c_src, "SockExt")

        driver = (
            HOST_C_DRIVER
            .replace("__CORE_TYPE__", core_type)
            .replace("__COLD_TYPE__", cold_type)
            .replace("__PEER_TYPE__", peer_type)
            .replace("__RING_TYPE__", ring_type)
            .replace("__SOCKEXT_TYPE__", sockext_type)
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

        # 3. Compile userspace/lexfsd.c cleanly with musl-gcc -static -O2 -Werror
        musl_gcc = shutil.which("musl-gcc") or CC
        lexfsd_elf = tmpdir / "lexfsd.elf"
        lexfsd_res = subprocess.run(
            [
                musl_gcc, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
                str(KERNEL_POC / "userspace" / "lexfsd.c"),
                "-o", str(lexfsd_elf),
            ],
            capture_output=True, text=True, check=False,
        )
        if lexfsd_res.returncode != 0:
            print(f"FAIL: compiling userspace/lexfsd.c:\n{lexfsd_res.stderr}", file=sys.stderr)
            return 1
        print(f"PASS F1 Host: userspace/lexfsd.c built cleanly ({lexfsd_elf.stat().st_size} bytes)")

        # 3a. Negative / malformed ext4 superblock & extent-tree regression suite against lexfsd.c
        lexfsd_neg_c = tmpdir / "lexfsd_neg_test.c"
        lexfsd_neg_c.write_text(
            '#define main lexfsd_orig_main\n'
            f'#include "{KERNEL_POC / "userspace" / "lexfsd.c"}"\n'
            '#undef main\n'
            '#include <assert.h>\n'
            'static void make_base_sb(uint8_t *blk0) {\n'
            '    memset(blk0, 0, 4096);\n'
            '    uint8_t *sb = blk0 + 1024;\n'
            '    put32(sb, 0, 64);\n'
            '    put32(sb, 4, 64);\n'
            '    put32(sb, 0x18, 2);\n'
            '    put32(sb, 0x20, 64);\n'
            '    put32(sb, 0x28, 64);\n'
            '    put16(sb, 0x38, EXT2_SUPER_MAGIC);\n'
            '    put32(sb, 0x4C, 1);\n'
            '    put32(sb, 0x54, 11);\n'
            '    put16(sb, 0x58, 256);\n'
            '}\n'
            'int main(void) {\n'
            '    char path[] = "/tmp/lexfsd_bad_XXXXXX";\n'
            '    int fd = mkstemp(path);\n'
            '    assert(fd >= 0);\n'
            '    assert(ftruncate(fd, 64 * 4096) == 0);\n'
            '    g_cache_mb_cfg = 1;\n'
            '    uint8_t blk0[4096];\n'
            '    /* 1. Zero blocks_per_group / inodes_per_group / total_inodes */\n'
            '    const uint32_t offs[3] = {0x20, 0x28, 0x00};\n'
            '    for (int k = 0; k < 3; k++) {\n'
            '        make_base_sb(blk0);\n'
            '        put32(blk0 + 1024, offs[k], 0);\n'
            '        assert(pwrite(fd, blk0, 4096, 0) == 4096);\n'
            '        int rc = mount_filesystem(path);\n'
            '        if (G.dev_fd >= 0) close(G.dev_fd);\n'
            '        assert(rc == -EINVAL);\n'
            '    }\n'
            '    /* 2. Non-power-of-two or oversized inode_size */\n'
            '    const uint16_t bad_isize[3] = {0, 3, 8192};\n'
            '    for (int k = 0; k < 3; k++) {\n'
            '        make_base_sb(blk0);\n'
            '        put16(blk0 + 1024, 0x58, bad_isize[k]);\n'
            '        assert(pwrite(fd, blk0, 4096, 0) == 4096);\n'
            '        int rc = mount_filesystem(path);\n'
            '        if (G.dev_fd >= 0) close(G.dev_fd);\n'
            '        assert(rc == -EINVAL);\n'
            '    }\n'
            '    /* 3. 64-bit invalid desc_size and blocks <= first_data_block */\n'
            '    make_base_sb(blk0);\n'
            '    put32(blk0 + 1024, 0x60, INCOMPAT_64BIT);\n'
            '    put16(blk0 + 1024, 0xFE, 99);\n'
            '    assert(pwrite(fd, blk0, 4096, 0) == 4096);\n'
            '    assert(mount_filesystem(path) == -EINVAL);\n'
            '    if (G.dev_fd >= 0) close(G.dev_fd);\n'
            '    make_base_sb(blk0);\n'
            '    put32(blk0 + 1024, 0x14, 64);\n'
            '    assert(pwrite(fd, blk0, 4096, 0) == 4096);\n'
            '    assert(mount_filesystem(path) == -EINVAL);\n'
            '    if (G.dev_fd >= 0) close(G.dev_fd);\n'
            '    close(fd);\n'
            '    unlink(path);\n'
            '    /* 4. Corrupted extent headers (excess entries, excess depth, uint32 wrap, OOB pblk/child) */\n'
            '    memset(&G, 0, sizeof(G));\n'
            '    G.total_blocks = 64;\n'
            '    G.first_data_block = 0;\n'
            '    uint8_t eh[60];\n'
            '    uint32_t run = 0;\n'
            '    memset(eh, 0, sizeof(eh));\n'
            '    put16(eh, 0, EXT4_EXT_MAGIC);\n'
            '    put16(eh, 2, 999); /* > 4 root cap */\n'
            '    put16(eh, 4, 4);\n'
            '    put16(eh, 6, 0);\n'
            '    assert(extent_lookup_node_span(eh, 0, &run) == 0);\n'
            '    put16(eh, 2, 1);\n'
            '    put16(eh, 6, 9); /* > max depth 5 */\n'
            '    assert(extent_lookup_node_span(eh, 0, &run) == 0);\n'
            '    put16(eh, 6, 0);\n'
            '    put32(eh + 12, 0, 0xffffff00U);\n'
            '    put16(eh + 12, 4, 512);\n'
            '    put32(eh + 12, 8, 10);\n'
            '    assert(extent_lookup_node_span(eh, 0xffffff10U, &run) == 10ULL + 0x10ULL);\n'
            '    put32(eh + 12, 8, 5000); /* >= G.total_blocks */\n'
            '    assert(extent_lookup_node_span(eh, 0xffffff10U, &run) == 0);\n'
            '    puts("PASS F1-hardening Host: malformed ext4 geometry & extent-tree checks passed");\n'
            '    return 0;\n'
            '}\n'
        )
        lexfsd_neg_elf = tmpdir / "lexfsd_neg_test.elf"
        neg_cc = subprocess.run(
            [
                musl_gcc, "-static", "-O2", "-Wall", "-Wextra", "-Werror", "-Wno-unused-function",
                str(lexfsd_neg_c), "-o", str(lexfsd_neg_elf),
            ],
            capture_output=True, text=True, check=False,
        )
        if neg_cc.returncode != 0:
            print(f"FAIL: compiling lexfsd negative test:\n{neg_cc.stderr}", file=sys.stderr)
            return 1
        neg_run = subprocess.run([str(lexfsd_neg_elf)], check=False)
        if neg_run.returncode != 0:
            print("FAIL: lexfsd negative test failed", file=sys.stderr)
            return neg_run.returncode

        # 3b. Verify the generated syscall compatibility map matches kernel dispatch.
        doc_res = subprocess.run(
            [sys.executable, str(KERNEL_POC / "tools" / "gen_syscall_compat.py"), "--check"],
            capture_output=True, text=True, check=False,
        )
        if doc_res.returncode != 0:
            print(f"FAIL: syscall compatibility map check:\n{doc_res.stdout}{doc_res.stderr}", file=sys.stderr)
            return 1
        print("PASS Syscall Host: compatibility map matches kernel/syscall.lxl and Linux x86-64 snapshot")

        # 4. Execute host integration test binary
        run_res = subprocess.run([str(host_bin), str(worker_elf)], check=False)
        return run_res.returncode


if __name__ == "__main__":
    sys.exit(main())
