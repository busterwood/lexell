#!/usr/bin/env python3
"""Phase 0 Gate 0: Verify Lexell-emitted kernel C struct layouts against boot/trap/userspace ABI."""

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
OBJCOPY = os.environ.get("OBJCOPY") or "objcopy"

CFLAGS = [
    "-m64", "-std=gnu11", "-O2", "-ffreestanding", "-fno-stack-protector",
    "-fno-pic", "-fno-pie", "-mno-red-zone", "-mgeneral-regs-only", "-mcmodel=kernel",
]

PROBE_LXL = """\
import "./ring"
import "./pmm"
import "./tcb"
import "./cold"
import "./lexring"
import "./virtio_blk"
import "./wlm"
import "./ffdc"
import "./vfio"
import "./lexfs"
import "./pty"
import "./lexvm"
import "./net"
import "./vfs"
import "./diskq"
import "./txq"
import "./cpuq"
import "./hotswap"
import "./telemetry"
import "./netwatch"
import "./nvme"

pub fn bspMain(
    a: &ring.KernelMsg,
    b: mut &ring.SpscRing,
    c: &tcb.BootInfo,
    d: &tcb.SavedRegs,
    e: &tcb.Tcb,
    f: &tcb.CoreLocal,
    g: &lexring.RingCtrlPage,
    h: &lexring.SqEntry,
    i: &lexring.CqEntry,
    j: &virtio_blk.VirtqDesc,
    k: &virtio_blk.VirtqUsedElem,
    l: &virtio_blk.VirtioBlkReqHdr,
    m: &pmm.FramePool,
    n: &wlm.EnclaveTag,
    o: &ffdc.FfdcRecord,
    p: &ffdc.FfdcRing,
    p2: &ffdc.FfdcLbrRecord,
    p3: &ffdc.FfdcLbrRing,
    p4: &ffdc.UserCrashRecord,
    p5: &ffdc.UserCrashRing,
    q: &vfio.VfioDeviceInfo,
    r: &vfio.VfioFaultInfo,
    s: &lexfs.LexFsShmHdr,
    wt: &tcb.WaitTracker,
    as0: &tcb.AddressSpace,
    wh0: &ring.WaitHead,
    we0: &tcb.WatchExtra,
    t: &tcb.EpollWatchNode,
    t2: &tcb.EpollInst,
    u: &pty.PtySlot,
    v: &lexvm.LexVmRunState,
    w: &lexvm.LexVmSlot,
    x2: &lexvm.LexVmTable,
    y2: &net.TcpSocket,
    y3: &net.VipRouteEntry,
    y4: &net.SockLw,
    rp0: &tcb.ReusePortEntry,
    hs0: &hotswap.SwapBlock,
    z2: &vfs.VfsNode,
    sc: &tcb.ServiceCtx,
    ee: &tcb.EevdfEnt,
    cm: &tcb.CoreMask,
    cp: &tcb.CorePeerTable,
    cs: &cold.CoreColdState,
    c01: &ring.PipeWriteCmd,
    c02: &ring.PipeAckCmd,
    c03: &ring.VqHandoffCmd,
    c04: &ring.SpawnThreadCmd,
    c07: &ring.FutexWaitCmd,
    c08: &ring.FutexWakeCmd,
    c09: &ring.FutexRequeueCmd,
    c10: &ring.FutexWakeTcbCmd,
    c11: &ring.FutexWakeOpCmd,
    c12: &ring.FutexRequeueAddCmd,
    c13: &ring.FutexRequeueBarrierCmd,
    c14: &ring.FutexRequeueNotifyCmd,
    c15: &ring.FutexCancelCmd,
    c16: &ring.GetRobustReqCmd,
    c17: &ring.RpcAckCmd,
    c18: &ring.ThreadExitedCmd,
    c19: &ring.TlbShootdownCmd,
    c20: &ring.TlbAckCmd,
    c21: &ring.CloneThreadReqCmd,
    c23: &ring.HotswapCoreCmd,
    c25: &ring.VfioIrqCmd,
    c26: &ring.FdProxyReqCmd,
    c27: &ring.FdProxyAckCmd,
    q1: &lexfs.LexFsChanState,
    q2: &lexfs.LexFsOvPage,
    q3: &diskq.Acct,
    th0: &telemetry.TelemetryHdr,
    tr0: &telemetry.TelemetryRecord,
    tc0: &telemetry.TelemetryCtrlPage,
    ct0: &telemetry.CoreTelemetry,
    lh0: &netwatch.LatencyHist,
    fe0: &netwatch.FlowEdgeEntry,
    sw0: &netwatch.SockWatchSlot,
    ws0: &netwatch.WlmSvcSlot,
    ns0: &netwatch.NetWatchSlab,
    cn0: &netwatch.CoreNetWatch,
    nvNs0: &nvme.NvmeNsInfo,
    nvExt0: &nvme.NvmeCtrlExt,
    nvTbl0: &nvme.NvmeCoreTable,
    ext6: &lexfs.LexFsShmExtV6,
    fro0: &cold.FileRoObj,
    bls0: &cold.BlkLeaseSlot,
    sfm0: &cold.SharedFileMap,
    fext0: &cold.FdLexFsExt,
    oie0: &cold.LexFsOpenInoEntry,
    me0: &vfs.MountEntry,
    mt0: &vfs.MountTable,
    tm0: &tcb.TeamMask,
    txs0: &txq.State,
    cpq0: &cpuq.Page
): u64 {
    let x = match b.tryPop() { Some(msg) { u64(msg.opcode) } None { 0 } }
    return x + u64(a.opcode) + u64(c.hhdmBase) + u64(d.rax) + u64(e.mm.brkBase) + u64(as0.brkBase) +
        u64(wh0.flags) + u64(we0.objKind) +
        u64(f.ticks) + u64(g.sqTail) + u64(h.opcode) + u64(i.coroPtr) +
        u64(j.addr) + u64(k.id) + u64(l.reqType) + m.livePages() +
        u64(n.qosClass) + o.tick + u64(p.writeSeq) +
        u64(p2.pairCount) + u64(p2.pairs[0].fromRip) + u64(p3.writeSeq) +
        p4.tick + u64(p4.sig) + u64(p5.writeSeq) +
        q.bar0Va + r.faultCount + u64(s.magic) + t.data + u.bufPhys +
        v.exitCode + w.vmcbPhys + u64(w.nptEpoch) + u64(w.lastNptEpoch) + w.tscOffset +
        u64(w.cleanBits) + u64(w.cleanValid) + u64(w.lastCore) + u64(c.cpuid8000000aEdx) +
        u64(c.cpuid7Ebx) + u64(c.cpuid80000001Edx) + u64(c.padBootInfo) +
        u64(c.cpuid80000022Eax) + u64(c.cpuid80000022Ebx) + u64(c.padBootInfo2[0]) +
        u64(f.svmFeatures) + u64(f.curCos) + u64(f.hasInvpcid) + u64(f.hasPdpe1gb) +
        u64(f.hasLbrV2) + u64(f.lbrV2StackSize) + u64(f.lbrPmcFreeze) + u64(f.lbrV2Enabled) +
        x2.hostVmcbPhys + u64(y2.state) + u64(y3.vipIp) + u64(z2.size) + u64(sc.serviceId) +
        ee.vruntime + cm.words[0] + u64(cp.apicIds[0]) + u64(cs.ffdc.writeSeq) + u64(cs.ffdcLbr.writeSeq) +
        u64(cs.userCrashes.writeSeq) +
        c01.physSrc + c02.coroPtr + c03.page0Phys + c04.handoffPhys +
        c07.physAddr + c08.physAddr + c09.physAddr1 + u64(c10.tcbIdx) + c11.physAddr2 +
        c12.physAddr + u64(c13.callerTcbIdx) + c14.physAddr2 + u64(c15.tcbIdx) +
        u64(c16.callerSlot) + c17.status + c18.cr3 + c19.cr3 + c20.epoch +
        c21.childRsp + u64(c23.seq) + u64(c25.vec) +
        c26.cr3 + c27.retRax + u64(q1.share.lastKey) + q2.next + q3.present +
        th0.timestampNs + u64(tr0.hdr.recType) + u64(tc0.magic) + u64(ct0.active) +
        u64(lh0.buckets[0]) + fe0.connsTotal + sw0.startNs + u64(ws0.inflightInbound) +
        u64(ns0.edgeCount) + u64(cn0.active) +
        u64(nvNs0.nsid) + u64(nvExt0.maxTransferBytes) + u64(nvTbl0.ctrlCount) +
        ext6.ino64 + fro0.ino64 + bls0.expiryTsc + sfm0.ino + fext0.ino64 + oie0.ino +
        u64(me0.datasetId) + u64(mt0.highSlot) + tm0.words[0] + txs0.magic + cpq0.used[0]
}
"""

def lexfs_const(name: str) -> int:
    src = (KERNEL_POC / "kernel" / "lexfs.lxl").read_text()
    m = re.search(rf"^pub const {name}: \w+\s*= (\d+)", src, re.MULTILINE)
    if not m:
        raise RuntimeError(f"no constant {name} in kernel/lexfs.lxl")
    return int(m[1])


ABI_SPECS = [
    ("EnclaveTag", "wlm_EnclaveTag", 4, None, {
        "f_qosClass": 0,
        "f_flags": 1,
        "f_deadlineTicks": 2,
    }),
    ("FfdcRecord", "ffdc_FfdcRecord", 200, None, {
        "f_tick": 0,
        "f_coreId": 8,
        "f_activeTcbIdx": 9,
        "f_trapCode": 10,
        "f_qosClass": 11,
        "f_tcbId": 12,
        "f_tcbGeneration": 14,
        "f_lastSyscallNo": 16,
        "f_userRip": 24,
        "f_userRsp": 32,
        "f_faultArg0": 40,
        "f_faultArg1": 48,
        "f_whereText": 56,
        "f_msgText": 120,
    }),
    ("FfdcRing", "ffdc_FfdcRing", 3208, None, {
        "f_writeSeq": 0,
        "f_entries": 8,
    }),
    ("FfdcLbrPair", "ffdc_FfdcLbrPair", 16, None, {
        "f_fromRip": 0,
        "f_toRip": 8,
    }),
    ("FfdcLbrRecord", "ffdc_FfdcLbrRecord", 168, None, {
        "f_tick": 0,
        "f_userRip": 8,
        "f_userRsp": 16,
        "f_tcbId": 24,
        "f_tcbGeneration": 26,
        "f_coreId": 28,
        "f_activeTcbIdx": 29,
        "f_trapCode": 30,
        "f_hasLbrV2": 31,
        "f_lbrV2Enabled": 32,
        "f_lbrPmcFreeze": 33,
        "f_stackSize": 34,
        "f_captureMode": 35,
        "f_pairCount": 36,
        "f_pad0": 37,
        "f_pairs": 40,
    }),
    ("FfdcLbrRing", "ffdc_FfdcLbrRing", 1352, None, {
        "f_writeSeq": 0,
        "f_pad": 4,
        "f_entries": 8,
    }),
    ("UserCrashRecord", "ffdc_UserCrashRecord", 288, None, {
        "f_tick": 0,
        "f_cr2": 8,
        "f_rax": 16,
        "f_rbx": 24,
        "f_rcx": 32,
        "f_rdx": 40,
        "f_rsi": 48,
        "f_rdi": 56,
        "f_rbp": 64,
        "f_rsp": 72,
        "f_r8": 80,
        "f_r9": 88,
        "f_r10": 96,
        "f_r11": 104,
        "f_r12": 112,
        "f_r13": 120,
        "f_r14": 128,
        "f_r15": 136,
        "f_rip": 144,
        "f_rflags": 152,
        "f_fsBase": 160,
        "f_gsBase": 168,
        "f_frames": 176,
        "f_pid": 240,
        "f_tid": 244,
        "f_sig": 248,
        "f_coreId": 249,
        "f_frameCount": 250,
        "f_commLen": 251,
        "f_faultCode": 252,
        "f_comm": 256,
        "f_stackTop": 272,
    }),
    ("UserCrashRing", "ffdc_UserCrashRing", 1160, None, {
        "f_writeSeq": 0,
        "f_pad": 4,
        "f_entries": 8,
    }),
    ("KernelMsg", "ring_KernelMsg", 64, None, {
        "f_opcode": 0,
        "f_senderCore": 4,
        "f_payloadLen": 5,
        "f_flags": 6,
        "f_logMode": 7,
        "f_tick": 8,
        "f_enclave": 12,
        "f_payload": 16,
    }),
    ("PipeWriteCmd", "ring_PipeWriteCmd", None, 48, {}),
    ("PipeAckCmd", "ring_PipeAckCmd", None, 48, {
        "f_coroPtr": 0,
        "f_res": 8,
    }),
    ("VqHandoffCmd", "ring_VqHandoffCmd", None, 48, {}),
    ("SpawnThreadCmd", "ring_SpawnThreadCmd", None, 48, {
        "f_handoffPhys": 0,
        "f_pages": 8,
    }),
    ("FutexWaitCmd", "ring_FutexWaitCmd", None, 48, {}),
    ("FutexWakeCmd", "ring_FutexWakeCmd", None, 48, {}),
    ("FutexRequeueCmd", "ring_FutexRequeueCmd", None, 48, {}),
    ("FutexWakeTcbCmd", "ring_FutexWakeTcbCmd", None, 48, {}),
    ("FutexWakeOpCmd", "ring_FutexWakeOpCmd", None, 48, {}),
    ("FutexRequeueAddCmd", "ring_FutexRequeueAddCmd", None, 48, {}),
    ("FutexRequeueBarrierCmd", "ring_FutexRequeueBarrierCmd", None, 48, {}),
    ("FutexRequeueNotifyCmd", "ring_FutexRequeueNotifyCmd", None, 48, {}),
    ("FutexCancelCmd", "ring_FutexCancelCmd", None, 48, {
        "f_tcbIdx": 0,
        "f_waitSeq": 4,
    }),
    ("GetRobustReqCmd", "ring_GetRobustReqCmd", None, 48, {}),
    ("RpcAckCmd", "ring_RpcAckCmd", 48, 48, {
        "f_seq": 0,
        "f_callerSlot": 4,
        "f_kind": 6,
        "f_flags": 7,
        "f_status": 8,
        "f_aux0": 16,
        "f_aux1": 24,
        "f_aux2": 32,
        "f_aux3": 40,
    }),
    ("ThreadExitedCmd", "ring_ThreadExitedCmd", None, 48, {}),
    ("TlbShootdownCmd", "ring_TlbShootdownCmd", None, 48, {}),
    ("TlbAckCmd", "ring_TlbAckCmd", None, 48, {
        "f_epoch": 0,
    }),
    ("CloneThreadReqCmd", "ring_CloneThreadReqCmd", None, 48, {}),
    ("HotswapCoreCmd", "ring_HotswapCoreCmd", None, 48, {}),
    ("VfioIrqCmd", "ring_VfioIrqCmd", None, 48, {
        "f_vec": 0,
    }),
    ("FdProxyReqCmd", "ring_FdProxyReqCmd", 48, 48, {}),
    ("FdProxyAckCmd", "ring_FdProxyAckCmd", None, 48, {}),
    ("SpscRing", "ring_SpscRing", 16576, None, {
        "f_head": 0,
        "f_cachedTail": 4,
        "f_pendingBytePtr": 8,
        "f_ringMask": 16,
        "f_tail": 64,
        "f_cachedHead": 68,
        "f_consumerSleeping": 128,
        "f_consumerApicId": 132,
        "f_consumerBusyKicked": 136,
        "f_consumerUserFlagPtr": 144,
        "f_consumerWakeSeqPtr": 152,
        "f_slots": 192,
    }),
    ("BootInfo", "tcb_BootInfo", 496, None, {
        "f_hhdmBase": 0,
        "f_kernelCr3": 8,
        "f_usablePhysBase": 16,
        "f_usablePhysLen": 24,
        "f_mod0Vaddr": 32,
        "f_mod0Size": 40,
        "f_mod1Vaddr": 48,
        "f_mod1Size": 56,
        "f_bspApicId": 64,
        "f_ap1ApicId": 65,
        "f_mod2Vaddr": 72,
        "f_mod2Size": 80,
        "f_cpuCount": 88,
        "f_ap2ApicId": 92,
        "f_ap3ApicId": 93,
        "f_padCpu": 94,
        "f_dynArenaBase": 96,
        "f_dynRingBase": 104,
        "f_fbAddr": 112,
        "f_fbWidth": 120,
        "f_fbHeight": 124,
        "f_fbPitch": 128,
        "f_fbBpp": 132,
        "f_catCapable": 134,
        "f_catCbmLen": 135,
        "f_apicIds": 136,
        "f_rsdpPhys": 152,
        "f_mod3Vaddr": 160,
        "f_mod3Size": 168,
        "f_hwEntropy": 216,
        "f_hasSmep": 248,
        "f_hasUmip": 249,
        "f_hasPcid": 250,
        "f_hasRdrand": 251,
        "f_hasRdseed": 252,
        "f_hasPge": 253,
        "f_svmCapable": 254,
        "f_catCosCount": 255,
        "f_fbCount": 256,
        "f_fbSimCount": 260,
        "f_fbHeads": 264,
        "f_memmapRespVaddr": 392,
        "f_carvedPhysBase": 400,
        "f_l3Shift": 408,
        "f_hasRdtscp": 409,
        "f_hasXsaveopt": 410,
        "f_smtShift": 411,
        "f_l2Shift": 412,
        "f_hasHybrid": 413,
        "f_dynPeerBase": 416,
        "f_peerStride": 424,
        "f_ringSlots": 428,
        "f_ringStride": 432,
        "f_vdsoVvarVaddr": 440,
        "f_vdsoCodeVaddr": 448,
        "f_cpuid7Ecx": 456,
        "f_cpuid80000001Ecx": 460,
        "f_cpuid8000000aEdx": 464,
        "f_cpuid7Ebx": 468,
        "f_cpuid80000001Edx": 472,
        "f_padBootInfo": 476,
        "f_cpuid80000022Eax": 480,
        "f_cpuid80000022Ebx": 484,
        "f_padBootInfo2": 488,
    }),
    ("FbHeadInfo", "tcb_FbHeadInfo", 32, None, {
        "f_physBase": 0,
        "f_width": 8,
        "f_height": 12,
        "f_pitch": 16,
        "f_bpp": 20,
        "f_redShift": 22,
        "f_greenShift": 23,
        "f_blueShift": 24,
    }),
    ("SavedRegs", "tcb_SavedRegs", 160, None, {
        "f_rax": 0,
        "f_rbx": 8,
        "f_rcx": 16,
        "f_rdx": 24,
        "f_rsi": 32,
        "f_rdi": 40,
        "f_rbp": 48,
        "f_r8": 56,
        "f_r9": 64,
        "f_r10": 72,
        "f_r11": 80,
        "f_r12": 88,
        "f_r13": 96,
        "f_r14": 104,
        "f_r15": 112,
        "f_rip": 120,
        "f_rsp": 128,
        "f_rflags": 136,
        "f_fsBase": 144,
        "f_cr3": 152,
    }),
    ("EevdfEnt", "tcb_EevdfEnt", 32, None, {
        "f_vruntime": 0,
        "f_vdeadline": 8,
        "f_sliceTicks": 16,
        "f_baseWeight": 18,
        "f_donatedWeight": 20,
        "f_readyPos": 22,
        "f_inReady": 24,
        "f_runTicksInSlice": 25,
        "f_qosTier": 26,
        "f_initialized": 27,
        "f_donatedSlice": 28,
        "f_donatedLeaseTicks": 30,
    }),
    ("AddressSpace", "tcb_AddressSpace", 64, 64, {
        "f_brkBase": 0,
        "f_brkCurrent": 8,
        "f_mmapNext": 16,
        "f_memLimitPages": 24,
        "f_memUsedPages": 28,
        "f_reserved": 32,
    }),
    ("Tcb", "tcb_Tcb", 2048, 2048, {
        "f_regs": 0,
        "f_entryMode": 160,
        "f_fpuUsed": 161,
        "f_generation": 162,
        "f_id": 164,
        "f_fpuStatePtr": 192,
        "f_pcidValid": 201,
        "f_pcid": 202,
        "f_gsBase": 608,
    }),
    ("FdEntry", "tcb_FdEntry", 8, None, {}),
    ("ServiceCtx", "tcb_ServiceCtx", 88, 128, {
        "f_serviceId": 0,
        "f_serviceGen": 4,
        "f_virtualIp": 8,
        "f_wirePort": 12,
        "f_rootLen": 14,
        "f_uid": 64,
        "f_gid": 68,
        "f_maxTasks": 72,
        "f_isolationFlags": 74,
        "f_logicalPort": 76,
        "f_auxPort": 78,
        "f_teamId": 80,
        "f_svcSlot": 82,
        "f_orgId": 84,
    }),
    ("TeamMask", "tcb_TeamMask", 32, 32, {
        "f_words": 0,
    }),
    ("VipRouteEntry", "net_VipRouteEntry", 40, None, {
        "f_vipIp": 0,
        "f_vipPort": 4,
        "f_flags": 6,
        "f_targetIp": 8,
        "f_targetPort": 12,
        "f_qosClass": 14,
        "f_enclaveId": 15,
        "f_serviceId": 16,
        "f_generation": 20,
        "f_weight": 24,
        "f_ownerTeamId": 26,
        "f_rsv": 28,
        "f_allowedTeamsMask": 32,
    }),
    ("WaitHead", "ring_WaitHead", 8, 8, {
        "f_nodeIdx": 0,
        "f_gen": 4,
        "f_core": 6,
        "f_flags": 7,
    }),
    ("WatchExtra", "tcb_WatchExtra", 16, 16, {
        "f_used": 0,
        "f_objKind": 1,
        "f_epollCore": 2,
        "f_objIdx": 4,
        "f_epollGen": 6,
        "f_epollNodeIdx": 8,
        "f_objAux": 12,
    }),
    ("EpollWatchNode", "tcb_EpollWatchNode", 64, None, {}),
    ("EpollInst", "tcb_EpollInst", 64, None, {}),
    ("CoreMask", "tcb_CoreMask", 32, None, {
        "f_words": 0,
    }),
    ("CorePeerTable", "tcb_CorePeerTable", None, 24576, {
        "f_apicIds": 0,
        "f_peerTxPtrs": 1024,
        "f_peerRxPtrs": 3072,
        "f_tlbReqCr3": 5120,
        "f_tlbReqSeq": 7168,
        "f_tlbSeenSeq": 9216,
        "f_tlbAckSeq": 11264,
        "f_corePoolStart": 13312,
        "f_corePoolEnd": 15360,
        "f_coreLoads": 17408,
        "f_coreNumaNode": 17920,
        "f_coreL3Group": 18432,
        "f_inboundPending": 18944,
        "f_srat": 19200,
        "f_tlbReqVa": 21032,
        "f_activeUserCr3": 23080,
        "f_corePhysId": 23088,
        "f_coreL2Group": 23600,
        "f_coreTopoFlags": 24112,
        "f_wakeSeq": 24448,
    }),
    ("CoreLocal", "tcb_CoreLocal", None, 20480, {
        "f_ticks": 0,
        "f_kernelRsp": 8,
        "f_activeTcbPtr": 16,
        "f_scratchUserRsp": 24,
        "f_activeCr3": 32,
        "f_activeFsBase": 40,
        "f_txRingPtr": 48,
        "f_rxRingPtr": 56,
        "f_lastFpuTcbPtr": 64,
        "f_fpuPoolPtr": 72,
        "f_coreId": 140,
        "f_activeIdx": 142,
        "f_bootCoreId": 143,
        "f_schemaVersion": 144,
        "f_inRecovery": 148,
        "f_inCommitSection": 149,
        "f_lastSyscallNo": 152,
        "f_softTrapMsgPtr": 160,
        "f_softTrapMsgLen": 168,
        "f_softTrapWherePtr": 176,
        "f_idtVaddr": 184,
        "f_hotswapEnterRip": 192,
        "f_hotswapSyscallRip": 200,
        "f_hotswapTimerRip": 208,
        "f_hotswapBlkRip": 216,
        "f_hotswapUpdateIdt": 224,
        "f_kernelVersion": 228,
        "f_hotswapCount": 232,
        "f_hotswapMappedPages": 236,
        "f_nvmeIrqs": 240,
        "f_hasXsaveopt": 252,
        "f_coreType": 253,
        "f_vfioIrqPending": 254,
        "f_hasPcid": 255,
        "f_vfioIrqs": 264,
        "f_lastTsc": 272,
        "f_nextQuantumTsc": 280,
        "f_mwaitAddr": 288,
        "f_mwaitHint": 296,
        "f_mwaitExpected": 300,
        "f_armedDeadlineTsc": 304,
        "f_tcbsPhys": 312,
        "f_socketsPhys": 320,
        "f_vfsNodesPhys": 328,
        "f_peerTableVa": 336,
        "f_dynPeerBase": 344,
        "f_peerStride": 352,
        "f_ringStride": 356,
        "f_hotswapAckedMask": 360,
        "f_sharedCr3Mask": 392,
        "f_hhdmBase": 112,
        "f_inUserMode": 424,
        "f_muxWaiterCount": 428,
        "f_pendingInvlpgCr3": 432,
        "f_pendingInvlpgVa": 440,
        "f_pendingInvlpgCount": 568,
        "f_ipiNeedsSched": 572,
        "f_fastClkVcpuVa": 576,
        "f_fastClkBootNs": 584,
        "f_fastClkLastNs": 592,
        "f_sigFpuHva0": 600,
        "f_sigFpuHva1": 608,
        "f_lexVmTablePhys": 616,
        "f_lexVmExits": 624,
        "f_inputIrqPending": 632,
        "f_lexVmPendingExit": 633,
        "f_inboundPendingReady": 634,
        "f_activeGsBase": 640,
        "f_resumeTsc": 648,
        "f_fsCache": 704,
        "f_eevdfVclock": 1024,
        "f_eevdfTierReady": 1084,
        "f_mountTablePhys": 1112,
        "f_pathScratchPhys": 1120,
        "f_lockedInoBloom": 1128,
        "f_coldVa": 1160,
        "f_waits": 1216,
        "f_curCos": 10030,
        "f_hasInvpcid": 20208,
        "f_hasPdpe1gb": 20209,
        "f_hasLbrV2": 20210,
        "f_lbrV2StackSize": 20211,
        "f_lbrPmcFreeze": 20212,
        "f_lbrV2Enabled": 20213,
        "f_padEnd": 20214,
    }),
    ("CoreColdState", "cold_CoreColdState", None, 32768, {
        "f_ffdc": 0,
        "f_ffdcLbr": 26368,
        "f_userCrashes": 28752,
    }),
    ("CoreLexFsCache", "lexfs_CoreLexFsCache", 320, 320, {
        "f_seq": 0,
        "f_metaPhys": 8,
        "f_dataPhys": 16,
        "f_inoGen": 24,
        "f_pathGen": 28,
        "f_negGen": 32,
        "f_sizeGen": 36,
        "f_dataGen": 40,
        "f_cleanSynced": 44,
        "f_unlinkPending": 48,
        "f_execDirNext": 52,
        "f_execDirPhys": 64,
        "f_execDirFetchLen": 96,
        "f_execDirIno": 128,
        "f_execDirGen": 160,
        "f_execDirDs": 176,
        "f_dataInoBits": 192,
    }),
    ("WaitTracker", "tcb_WaitTracker", 64, 64, {
        "f_counts": 0,
        "f_totalWaiting": 20,
        "f_highWaiting": 22,
        "f_reserved": 24,
        "f_mask": 32,
    }),
    ("TcpSocket", "net_TcpSocket", None, 128, {}),
    ("SockLw", "net_SockLw", 32, 32, {
        "f_netNs": 20,
        "f_ownerSvcSlot": 24,
    }),
    ("ReusePortEntry", "tcb_ReusePortEntry", 16, 16, {
        "f_sockIdx": 0,
        "f_port": 2,
        "f_ownerCore": 4,
        "f_active": 5,
        "f_netNs": 8,
    }),
    ("VfsNode", "vfs_VfsNode", None, 128, {}),
    ("PtySlot", "pty_PtySlot", None, 256, {}),
    ("LexVmRunState", "lexvm_LexVmRunState", 184, None, {
        "f_rax": 0,
        "f_rip": 120,
        "f_rsp": 128,
        "f_rflags": 136,
        "f_cr3": 144,
        "f_exitCode": 152,
        "f_exitInfo1": 160,
        "f_exitInfo2": 168,
        "f_nRip": 176,
    }),
    ("LexVmSlot", "lexvm_LexVmSlot", 184, None, {
        "f_gprs": 0,
        "f_vmcbPhys": 128,
        "f_iopmPhys": 136,
        "f_nptRootPhys": 144,
        "f_ownerGen": 152,
        "f_ownerTcbIdx": 154,
        "f_used": 155,
        "f_pad": 156,
        "f_nptEpoch": 160,
        "f_lastNptEpoch": 164,
        "f_tscOffset": 168,
        "f_cleanBits": 176,
        "f_cleanValid": 180,
        "f_lastCore": 181,
        "f_pad2": 182,
    }),
    ("LexVmTable", "lexvm_LexVmTable", 768, None, {
        "f_activeVmcbPhys": 0,
        "f_activeGprsVa": 8,
        "f_hostVmcbPhys": 16,
        "f_slots": 32,
    }),
    ("RingCtrlPage", "lexring_RingCtrlPage", None, None, {
        "f_sqTail": 0,
        "f_needWakeup": 4,
        "f_defaultPipeHandle": 8,
        "f_sqHead": 64,
        "f_cqTail": 68,
        "f_kernelAwake": 72,
        "f_cqHead": 128,
    }),
    ("SqEntry", "lexring_SqEntry", 64, None, {
        "f_opcode": 0,
        "f_handleIdx": 4,
        "f_arenaOffset": 8,
        "f_byteLen": 12,
        "f_sectorOrArg": 16,
        "f_coroPtr": 24,
        "f_enclave": 32,
        "f_flags": 36,
    }),
    ("CqEntry", "lexring_CqEntry", 16, None, {
        "f_coroPtr": 0,
        "f_result": 8,
        "f_flags": 12,
    }),
    ("FramePool", "pmm_FramePool", 144, None, {
        "f_bumpNext": 0,
        "f_bumpEnd": 8,
        "f_freeHeads": 16,
        "f_freeCount": 96,
        "f_allocPages": 104,
        "f_freedPages": 112,
        "f_refBase": 120,
        "f_dataBase": 128,
        "f_refCountCap": 136,
    }),
    # trap.S's trampoline and hotswap.lxl's waiting loops use these offsets.
    ("SwapBlock", "hotswap_SwapBlock", 1280, 2048, {
        "f_seq": 0, "f_cpus": 4, "f_pdVa": 8, "f_newPd": 16, "f_enterRip": 80, "f_syscallRip": 88,
        "f_idtrLimit": 96, "f_go": 112, "f_abort": 116, "f_switched": 120, "f_oldPd": 128, "f_startTsc": 192,
        "f_arrived": 256, "f_flushed": 512, "f_held": 768, "f_leaving": 1024,
    }),
    ("VirtqDesc", "virtio_blk_VirtqDesc", 16, None, {}),
    ("VirtqUsedElem", "virtio_blk_VirtqUsedElem", 8, None, {}),
    ("VirtioBlkReqHdr", "virtio_blk_VirtioBlkReqHdr", 16, None, {}),
    ("VfioDeviceInfo", "vfio_VfioDeviceInfo", 64, None, {
        "f_bar0Va": 0,
        "f_bar0Size": 8,
        "f_dmaVa": 16,
        "f_dmaIova": 24,
        "f_dmaSize": 32,
        "f_handle": 36,
        "f_bdf": 40,
        "f_vendorId": 42,
        "f_deviceId": 44,
        "f_generation": 46,
        "f_classCode": 48,
        "f_hasMsix": 52,
        "f_hasFlr": 53,
        "f_domainId": 54,
        "f_bar0Mapped": 56,
    }),
    ("VfioFaultInfo", "vfio_VfioFaultInfo", 32, None, {
        "f_faultCount": 0,
        "f_lastFaultAddr": 8,
        "f_irqCount": 16,
        "f_flrCount": 24,
        "f_lastFaultSid": 28,
        "f_lastFaultReason": 30,
        "f_iommuEnabled": 31,
    }),
    ("LexFsShmHdr", "lexfs_LexFsShmHdr", 640, None, {
        "f_magic": 0,
        "f_version": 4,
        "f_reqSeq": 8,
        "f_op": 12,
        "f_flags": 16,
        "f_ino": 20,
        "f_offset": 24,
        "f_length": 32,
        "f_mode": 40,
        "f_pathLen": 44,
        "f_path2Len": 48,
        "f_pad0": 52,
        "f_respStatus": 56,
        "f_respIno": 64,
        "f_respMode": 68,
        "f_respSize": 72,
        "f_respNlink": 80,
        "f_respDataLen": 84,
        "f_respNextCursor": 88,
        "f_path": 96,
        "f_path2": 352,
        "f_cacheBytes": 608,
        "f_cacheHits": 616,
        "f_cacheMisses": 624,
        "f_pinnedRoPages": 632,
    }),
    ("LexFsShmExtV6", "lexfs_LexFsShmExtV6", 64, 64, {
        "f_ino64": 0,
        "f_respIno64": 8,
        "f_datasetId": 16,
        "f_respGen": 20,
        "f_dirfd1Ino64": 24,
        "f_dirfd2Ino64": 32,
        "f_callerOrgId": 40,
        "f_callerTeamId": 44,
        "f_extFlags": 46,
        "f_respStDev": 48,
        "f_reserved": 56,
    }),
    ("FileRoObj", "cold_FileRoObj", 16, 16, {
        "f_ino64": 0,
        "f_datasetId": 8,
        "f_lid": 12,
        "f_ownerCore": 14,
        "f_ownerSlot": 15,
    }),
    ("BlkLeaseSlot", "cold_BlkLeaseSlot", 32, 32, {
        "f_expiryTsc": 0,
        "f_leaseGen": 8,
        "f_fencedWrites": 16,
        "f_armed": 24,
    }),
    ("SharedFileMap", "cold_SharedFileMap", 64, 64, {}),
    ("FdLexFsExt", "cold_FdLexFsExt", 16, 16, {}),
    ("LexFsOpenInoEntry", "cold_LexFsOpenInoEntry", 16, 16, {}),
    ("MountEntry", "vfs_MountEntry", 256, 256, {}),
    ("MountTable", "vfs_MountTable", None, 8192, {}),
    ("TxqState", "txq_State", None, 262144, {}),
    ("CpuqPage", "cpuq_Page", None, 16384, {}),
    # The file server's queue: each in the pages that are allocated for it (kernel/lexfs.lxl).
    ("LexFsChanState", "lexfs_LexFsChanState", None, lexfs_const("LEXFS_CHAN_STATE_PAGES") * 4096, {}),
    ("LexFsOvPage", "lexfs_LexFsOvPage", None, 4096, {}),
    ("DiskqAcct", "diskq_Acct", None, lexfs_const("LEXFS_ACCT_PAGES") * 4096, {}),
    ("TelemetryHdr", "telemetry_TelemetryHdr", 32, 32, {
        "f_timestampNs": 0,
        "f_serviceId": 8,
        "f_instanceId": 12,
        "f_seq": 16,
        "f_nodeId": 20,
        "f_recType": 22,
        "f_schemaVer": 24,
        "f_coreId": 26,
        "f_qosClass": 27,
        "f_channel": 28,
        "f_payloadLen": 29,
        "f_flags": 30,
    }),
    ("TelemetryRecord", "telemetry_TelemetryRecord", 64, 64, {
        "f_hdr": 0,
        "f_payload": 32,
    }),
    ("TelemetryCtrlPage", "telemetry_TelemetryCtrlPage", 320, 4096, {
        "f_magic": 0,
        "f_schemaVer": 4,
        "f_coreId": 6,
        "f_nodeId": 8,
        "f_sampleCap": 12,
        "f_controlCap": 16,
        "f_recordBytes": 20,
        "f_sampleWriteSeq": 64,
        "f_sampleDroppedProd": 72,
        "f_sampleEmitted": 80,
        "f_sampleReadSeq": 128,
        "f_sampleDroppedCons": 136,
        "f_controlWriteIdx": 192,
        "f_controlDropped": 200,
        "f_controlEmitted": 208,
        "f_controlReadIdx": 256,
        "f_wakeNeeded": 260,
    }),
    ("CoreTelemetry", "telemetry_CoreTelemetry", 72, 72, {
        "f_active": 0,
        "f_coreId": 1,
        "f_nodeId": 2,
        "f_sampleMask": 4,
        "f_controlMask": 8,
        "f_sampleSeq": 12,
        "f_controlWriteIdx": 16,
        "f_sampleDropApprox": 24,
        "f_controlDropped": 32,
        "f_cr3": 40,
        "f_ctrlPhys": 48,
        "f_dirPhys": 56,
        "f_totalPages": 64,
        "f_samplePages": 68,
        "f_controlPages": 70,
    }),
    ("LatencyHist", "netwatch_LatencyHist", 128, 128, {
        "f_buckets": 0,
    }),
    ("FlowEdgeEntry", "netwatch_FlowEdgeEntry", 256, 256, {
        "f_srcServiceId": 0,
        "f_dstServiceId": 4,
        "f_dstPort": 8,
        "f_connsTotal": 16,
        "f_bytesTx": 24,
        "f_bytesRx": 32,
        "f_drops": 40,
        "f_policyDenies": 48,
        "f_l7ReqCount": 56,
        "f_l7Err4xx": 64,
        "f_l7Err5xx": 72,
        "f_l7SqlErrs": 80,
        "f_lastTraceHi": 104,
        "f_lastTraceLo": 112,
        "f_hist": 128,
    }),
    ("SockWatchSlot", "netwatch_SockWatchSlot", 40, 40, {
        "f_startNs": 0,
        "f_traceHi": 8,
        "f_traceLo": 16,
        "f_srcServiceId": 24,
        "f_dstServiceId": 28,
        "f_port": 32,
        "f_dir": 34,
        "f_flags": 35,
        "f_l7Proto": 36,
    }),
    ("WlmSvcSlot", "netwatch_WlmSvcSlot", 64, 64, {
        "f_serviceId": 0,
        "f_inflightInbound": 8,
        "f_inflightOutbound": 12,
        "f_inflightNvme": 16,
        "f_cpuRunTicks": 24,
        "f_cpuQueueTicks": 28,
        "f_netDownstreamTicks": 32,
        "f_nvmeTicks": 36,
        "f_lockTicks": 40,
        "f_idleSkippedTicks": 44,
    }),
    ("NetWatchSlab", "netwatch_NetWatchSlab", 31872, 32768, {
        "f_edgeCount": 0,
        "f_l7Ports": 32,
        "f_edges": 128,
        "f_wlmSvcs": 8320,
        "f_socks": 11392,
    }),
    ("CoreNetWatch", "netwatch_CoreNetWatch", 24, 24, {
        "f_active": 0,
        "f_coreId": 1,
        "f_slabPhys": 8,
        "f_cr3": 16,
    }),
    ("NvmeNsInfo", "nvme_NvmeNsInfo", 16, 16, {
        "f_nsid": 0,
        "f_sectorSize": 4,
        "f_numBlocks4k": 8,
    }),
    ("NvmeCtrlExt", "nvme_NvmeCtrlExt", 160, 160, {
        "f_maxTransferBytes": 0,
        "f_sgls": 4,
        "f_nn": 8,
        "f_mdts": 12,
        "f_mpsMin": 13,
        "f_nsCount": 14,
        "f_active": 15,
        "f_prpBasePhys": 16,
        "f_syncPrpPhys": 24,
        "f_ns": 32,
    }),
    ("NvmeCoreTable", "nvme_NvmeCoreTable", None, 8192, {
        "f_ctrlCount": 0,
        "f_exts": 8,
    }),
]


def find_struct_name(c_src: str, suffix: str) -> str:
    matches = sorted(set(re.findall(rf"\bstruct\s+(S\d+_{re.escape(suffix)})\b", c_src)))
    if len(matches) != 1:
        raise RuntimeError(f"Expected 1 emitted C struct for *_{suffix}, found: {matches}")
    return matches[0]


def verify_assembly_constants() -> None:
    trap_s = (KERNEL_POC / "boot" / "trap.S").read_text()
    trap_equs = {
        name: int(val, 0)
        for name, val in re.findall(r"\.equ\s+([A-Z0-9_]+)\s*,\s*(0x[0-9a-fA-F]+|[0-9]+)", trap_s)
    }
    expected_trap = {
        "CL_TICKS": 0, "CL_KERNEL_RSP": 8, "CL_ACTIVE_TCB": 16, "CL_SCRATCH_RSP": 24,
        "CL_ACTIVE_CR3": 32, "CL_ACTIVE_FS": 40, "CL_TX_RING_PTR": 48, "CL_RX_RING_PTR": 56,
        "CL_LAST_FPU_TCB": 64, "CL_FPU_POOL_PTR": 72, "CL_CORE_ID": 140,
        "CL_ACTIVE_IDX": 142, "CL_BOOT_CORE_ID": 143, "CL_SCHEMA_VERSION": 144,
        "CL_IN_RECOVERY": 148, "CL_IN_COMMIT_SECTION": 149, "CL_LAST_SYSCALL_NO": 152, "CL_SOFT_TRAP_MSG_PTR": 160,
        "CL_SOFT_TRAP_MSG_LEN": 168, "CL_SOFT_TRAP_WHERE_PTR": 176,
        "CL_IDT_VADDR": 184, "CL_HOTSWAP_ENTER_RIP": 192,
        "CL_HOTSWAP_SYSCALL_RIP": 200, "CL_HOTSWAP_TIMER_RIP": 208,
        "CL_HOTSWAP_BLK_RIP": 216, "CL_HOTSWAP_UPDATE_IDT": 224,
        "CL_NVME_IRQS": 240, "CL_HAS_XSAVEOPT": 252, "CL_VFIO_IRQ_PENDING": 254, "CL_HAS_PCID": 255, "CL_VFIO_IRQS": 264,
        "CL_LAST_TSC": 272, "CL_NEXT_QUANTUM_TSC": 280, "CL_MWAIT_ADDR": 288,
        "CL_MWAIT_HINT": 296, "CL_MWAIT_EXPECTED": 300, "CL_ARMED_DEADLINE_TSC": 304,
        "CL_HHDM_BASE": 112,
        "CL_IN_USER_MODE": 424,
        "CL_PENDING_INVLPG_CR3": 432, "CL_PENDING_INVLPG_VA": 440, "CL_PENDING_INVLPG_CNT": 568,
        "CL_FAST_CLK_VCPU_VA": 576, "CL_FAST_CLK_BOOT_NS": 584, "CL_FAST_CLK_LAST_NS": 592,
        "CL_SIG_FPU_HVA0": 600, "CL_SIG_FPU_HVA1": 608,
        "CL_LEXVM_TABLE_PHYS": 616, "CL_LEXVM_VMEXITS": 624,
        "CL_INPUT_IRQ_PENDING": 632, "CL_LEXVM_PENDING_EXIT": 633, "CL_ACTIVE_GS": 640,
        "CL_RESUME_TSC": 648,
        "REG_RAX": 0, "REG_RBX": 8, "REG_RCX": 16, "REG_RDX": 24,
        "REG_RSI": 32, "REG_RDI": 40, "REG_RBP": 48, "REG_R8": 56,
        "REG_R9": 64, "REG_R10": 72, "REG_R11": 80, "REG_R12": 88,
        "REG_R13": 96, "REG_R14": 104, "REG_R15": 112, "REG_RIP": 120,
        "REG_RSP": 128, "REG_RFLAGS": 136, "REG_FSBASE": 144, "REG_CR3": 152,
        "TCB_ENTRY_MODE": 160, "TCB_FPU_USED": 161, "TCB_FPU_PTR": 192,
        "TCB_PCID_VALID": 201, "TCB_PCID": 202, "TCB_GSBASE": 608,
    }
    for k, v in expected_trap.items():
        if trap_equs.get(k) != v:
            raise RuntimeError(f"boot/trap.S {k}={trap_equs.get(k)} != expected {v}")
    for k, v in trap_equs.items():
        if k.startswith("CL_") and v >= 1024:
            raise RuntimeError(f"Page-0 hot-prefix gate violation: boot/trap.S {k}={v} >= 1024")

    boot_s = (KERNEL_POC / "boot" / "boot.S").read_text()
    boot_equs = {
        name: int(val, 0)
        for name, val in re.findall(r"\.equ\s+([A-Z0-9_]+)\s*,\s*(0x[0-9a-fA-F]+|[0-9]+)", boot_s)
    }
    expected_boot_cl = {
        "CL_KERNEL_RSP": 8, "CL_ACTIVE_TCB": 16, "CL_TX_RING_PTR": 48, "CL_RX_RING_PTR": 56,
        "CL_FPU_POOL_PTR": 72, "CL_ACTIVE_IDX": 142, "CL_BOOT_CORE_ID": 143,
        "CL_SCHEMA_VERSION": 144, "CL_IN_RECOVERY": 148, "CL_LAST_SYSCALL_NO": 152,
        "CL_SOFT_TRAP_MSG_PTR": 160, "CL_SOFT_TRAP_MSG_LEN": 168, "CL_SOFT_TRAP_WHERE_PTR": 176,
        "CL_IDT_VADDR": 184, "CL_HOTSWAP_ENTER_RIP": 192, "CL_HOTSWAP_SYSCALL_RIP": 200,
        "CL_HOTSWAP_TIMER_RIP": 208, "CL_HOTSWAP_BLK_RIP": 216, "CL_HOTSWAP_UPDATE_IDT": 224,
        "CL_TCBS_PHYS": 312, "CL_SOCKETS_PHYS": 320, "CL_VFS_NODES_PHYS": 328,
        "CL_PEER_TABLE_VA": 336, "CL_IN_USER_MODE": 424, "PEER_TABLE_STRIDE": 24576,
        "TCB_SLAB_BYTES": 0x80000, "SOCK_SLAB_BYTES": 0x10000, "VFS_SLAB_BYTES": 0x10000,
        "FPU_SLAB_BYTES": 0x40000, "SLAB_PER_CORE": 0xe0000,
    }
    for k, v in expected_boot_cl.items():
        if boot_equs.get(k) != v:
            raise RuntimeError(f"boot/boot.S {k}={boot_equs.get(k)} != expected {v}")
    for k, v in boot_equs.items():
        if k.startswith("CL_") and v >= 1024:
            raise RuntimeError(f"Page-0 hot-prefix gate violation: boot/boot.S {k}={v} >= 1024")
    for sym, expected_skip in [
        ("boot_stack_bottom", 4096),
        ("KernelBootInfo", 512),
    ]:
        m = re.search(rf"{sym}:\s*\n\s*\.skip\s+([0-9]+)", boot_s)
        if not m or int(m.group(1)) != expected_skip:
            raise RuntimeError(f"boot/boot.S {sym} .skip mismatch: {m.group(1) if m else None} != {expected_skip}")
    for req_label in ("limine_fb_req:", "limine_rsdp_req:", "_start_ap:"):
        if req_label not in boot_s:
            raise RuntimeError(f"boot/boot.S missing {req_label}")


def verify_import_graph() -> None:
    """Section 4 guardrail: enforce strictly acyclic kernel/*.lxl import DAG and tier boundaries."""
    kdir = KERNEL_POC / "kernel"
    graph: dict[str, list[str]] = {}
    for p in sorted(kdir.glob("*.lxl")):
        txt = p.read_text()
        imps = re.findall(r'^import\s+"\./([A-Za-z0-9_]+)"', txt, re.M)
        graph[p.stem] = imps

    # 1. Verify strict DAG (0 cycles) via Kahn's algorithm.
    indeg = {m: 0 for m in graph}
    rev: dict[str, list[str]] = {m: [] for m in graph}
    for m, imps in graph.items():
        for dep in imps:
            if dep not in graph:
                raise RuntimeError(f"Import graph error: {m}.lxl imports missing module ./{dep}")
            indeg[m] += 1
            rev[dep].append(m)
    ready = sorted(m for m, d in indeg.items() if d == 0)
    visited = 0
    while ready:
        cur = ready.pop(0)
        visited += 1
        for nxt in rev[cur]:
            indeg[nxt] -= 1
            if indeg[nxt] == 0:
                ready.append(nxt)
        ready.sort()
    if visited != len(graph):
        cyc = sorted(m for m, d in indeg.items() if d > 0)
        raise RuntimeError(f"Import graph cycle detected among kernel modules: {cyc}")

    # 2. Prevent tcb.lxl fan-in regressions (cold/device structs must live in cold.lxl).
    tcb_imps = set(graph.get("tcb", []))
    if len(tcb_imps) > 10:
        raise RuntimeError(f"tcb.lxl import fan-in regression: {len(tcb_imps)} > 10 ({sorted(tcb_imps)})")
    forbidden_tcb = {"ffdc", "vfio", "iommu", "nvme", "virtio_blk", "cold", "proc", "sched", "syscall", "fdops"}
    bad_tcb = sorted(tcb_imps & forbidden_tcb)
    if bad_tcb:
        raise RuntimeError(f"tcb.lxl must not import cold/upper modules: {bad_tcb}")

    # 3. Leaf/device/substrate tier must never import CoreLocal/cold or upper kernel orchestration.
    lower_tier = {
        "pmm", "vm", "vm_ept", "uart", "wlm", "ffdc", "ring", "acpi",
        "iommu", "vfio", "nvme", "virtio_blk", "virtio_net", "net",
        "pipe", "vfs", "lexfs", "lexring", "elf", "uaccess", "shmpin", "netpol", "telemetry", "netwatch", "rng",
    }
    upper_tier = {
        "tcb", "cold", "proc", "sched", "syscall", "syscall_net",
        "fdops", "boot", "desktop_mod", "virt_mod", "hotswap", "procfs", "vippub",
    }
    for m in sorted(lower_tier):
        if m in graph:
            bad = sorted(set(graph[m]) & upper_tier)
            if bad:
                raise RuntimeError(f"Module tier violation: lower-tier {m}.lxl imports {bad}")

    # 4. cold.lxl must remain strictly below desktop/orchestration modules.
    cold_forbidden = {"proc", "sched", "syscall", "syscall_net", "fdops", "boot", "desktop_mod", "virt_mod", "fb", "lpar", "ps2"}
    bad_cold = sorted(set(graph.get("cold", [])) & cold_forbidden)
    if bad_cold:
        raise RuntimeError(f"Module tier violation: cold.lxl imports upper-tier {bad_cold}")

    print(f"PASS import-graph DAG ({len(graph)} modules, 0 cycles, tcb fan-in={len(tcb_imps)} <= 10, tier boundaries clean)")


def main() -> int:
    verify_assembly_constants()
    verify_import_graph()
    lib_dir = KERNEL_POC / "lib"

    with tempfile.TemporaryDirectory(prefix="lxl-abi-verify-") as tmp:
        tmpdir = Path(tmp)
        for src in (KERNEL_POC / "kernel").glob("*.lxl"):
            shutil.copy2(src, tmpdir / src.name)
        probe_path = tmpdir / "abi_probe.lxl"
        probe_path.write_text(PROBE_LXL)

        emit = subprocess.run(
            [str(LXLC), str(probe_path), "--kernel", "--emit-c", "-L", str(lib_dir)],
            capture_output=True, text=True, check=False,
        )
        if emit.returncode != 0:
            print(f"FAIL: lxlc failed:\n{emit.stderr}", file=sys.stderr)
            return 1
        c_src = emit.stdout

        assertions = [
            "#include <stddef.h>",
            "#include <stdint.h>",
            "",
        ]
        resolved = []
        for label, suffix, exact_size, max_size, fields in ABI_SPECS:
            cname = find_struct_name(c_src, suffix)
            resolved.append((label, cname, exact_size, max_size, fields))
            if exact_size is not None:
                assertions.append(
                    f'_Static_assert(sizeof(struct {cname}) == {exact_size}, '
                    f'"{label} sizeof mismatch");'
                )
            if max_size is not None:
                assertions.append(
                    f'_Static_assert(sizeof(struct {cname}) <= {max_size}, '
                    f'"{label} exceeds reserved size {max_size}");'
                )
            for field, off in fields.items():
                assertions.append(
                    f'_Static_assert(offsetof(struct {cname}, {field}) == {off}, '
                    f'"{label}.{field} offset mismatch");'
                )

        # Task A3: verify zero raw function pointers or closures inside CoreLocal, CoreColdState, or VFS/FD state structs
        for suffix in ("tcb_CoreLocal", "cold_CoreColdState", "tcb_Tcb", "tcb_FdEntry", "vfs_CoreVfs", "vfs_VfsNode"):
            m_struct = re.search(
                rf"\bstruct\s+S\d+_{re.escape(suffix)}\s*\{{(.*?)\}};",
                c_src,
                re.DOTALL,
            )
            if m_struct:
                body = m_struct.group(1)
                if "(*" in body or "lxl_clo" in body:
                    raise RuntimeError(f"Task A3 violation: raw fn ptr/closure in {suffix}:\n{body}")

        # Verify WaitTracker choke-point invariant: zero direct `.cont =` writes outside kernel/tcb.lxl
        for lxl_path in sorted((Path(__file__).resolve().parent.parent / "kernel").glob("*.lxl")):
            if lxl_path.name == "tcb.lxl":
                continue
            for lineno, line in enumerate(lxl_path.read_text().splitlines(), 1):
                if re.search(r"\.cont\s*=", line):
                    raise RuntimeError(
                        f"WaitTracker violation: direct `.cont =` write in {lxl_path.name}:{lineno}; "
                        f"use core.setCont/clearCont/parkTask/wakeTask instead:\n  {line.strip()}"
                    )

        assertions.append(
            '__attribute__((section(".abi_sizes"), used)) '
            'const uint64_t abi_sizes[] = {'
        )
        for _, cname, _, _, _ in resolved:
            assertions.append(f"    sizeof(struct {cname}),")
        assertions.append("};")
        cname_map = {lbl: cn for lbl, cn, _, _, _ in resolved}
        assertions.append(
            f'_Static_assert(256 * sizeof(struct {cname_map["Tcb"]}) <= 0x80000, '
            f'"Tcb 256-slot slab exceeds TCB_SLAB_BYTES");'
        )
        assertions.append(
            f'_Static_assert(256 * sizeof(struct {cname_map["ServiceCtx"]}) <= 32768, '
            f'"ServiceCtx 256-slot slab exceeds order-3 32 KiB allocation");'
        )
        assertions.append(
            f'_Static_assert(2048 * sizeof(struct {cname_map["VipRouteEntry"]}) <= 131072, '
            f'"VipRouteEntry 2048-slot slab exceeds order-5 128 KiB allocation");'
        )
        assertions.append(
            f'_Static_assert(512 * sizeof(struct {cname_map["TcpSocket"]}) <= 0x10000, '
            f'"TcpSocket 512-slot slab exceeds SOCK_SLAB_BYTES");'
        )
        assertions.append(
            f'_Static_assert(480 * sizeof(struct {cname_map["VfsNode"]}) <= 0x10000, '
            f'"VfsNode 480-slot slab exceeds VFS_SLAB_BYTES");'
        )

        check_c = tmpdir / "abi_check.c"
        check_o = tmpdir / "abi_check.o"
        sizes_bin = tmpdir / "abi_sizes.bin"
        check_c.write_text(c_src + "\n/* --- Phase 0 Gate 0 ABI assertions --- */\n" + "\n".join(assertions) + "\n")

        cc_res = subprocess.run(
            [CC, *CFLAGS, "-c", str(check_c), "-o", str(check_o)],
            capture_output=True, text=True, check=False,
        )
        if cc_res.returncode != 0:
            print(f"FAIL: C _Static_assert compilation failed:\n{cc_res.stderr}", file=sys.stderr)
            return 1

        # Cross-check userspace/lexell_ring_worker.c against the same RingCtrlPage/SqEntry/CqEntry offsets.
        worker_c = (KERNEL_POC / "userspace" / "lexell_ring_worker.c").read_text()
        ring_check_c = tmpdir / "ring_worker_check.c"
        ring_check_o = tmpdir / "ring_worker_check.o"
        ring_defs = {}
        for sname in ("RingCtrlPage", "SqEntry", "CqEntry"):
            m = re.search(rf"(struct {sname}\s*\{{.*?\}};)", worker_c, re.DOTALL)
            if not m:
                raise RuntimeError(f"Could not find struct {sname} in userspace/lexell_ring_worker.c")
            ring_defs[sname] = m.group(1)
        ring_check_c.write_text(
            "#include <stddef.h>\n#include <stdint.h>\n"
            + "\n".join(ring_defs.values())
            + "\n_Static_assert(offsetof(struct RingCtrlPage, sqTail) == 0, \"worker sqTail\");\n"
            + "_Static_assert(offsetof(struct RingCtrlPage, needWakeup) == 4, \"worker needWakeup\");\n"
            + "_Static_assert(offsetof(struct RingCtrlPage, defaultPipeHandle) == 8, \"worker defaultPipeHandle\");\n"
            + "_Static_assert(offsetof(struct RingCtrlPage, sqHead) == 64, \"worker sqHead\");\n"
            + "_Static_assert(offsetof(struct RingCtrlPage, cqTail) == 68, \"worker cqTail\");\n"
            + "_Static_assert(offsetof(struct RingCtrlPage, kernelAwake) == 72, \"worker kernelAwake\");\n"
            + "_Static_assert(offsetof(struct RingCtrlPage, cqHead) == 128, \"worker cqHead\");\n"
            + "_Static_assert(sizeof(struct SqEntry) == 64, \"worker SqEntry sizeof\");\n"
            + "_Static_assert(offsetof(struct SqEntry, opcode) == 0, \"worker SqEntry.opcode\");\n"
            + "_Static_assert(offsetof(struct SqEntry, handleIdx) == 4, \"worker SqEntry.handleIdx\");\n"
            + "_Static_assert(offsetof(struct SqEntry, arenaOffset) == 8, \"worker SqEntry.arenaOffset\");\n"
            + "_Static_assert(offsetof(struct SqEntry, byteLen) == 12, \"worker SqEntry.byteLen\");\n"
            + "_Static_assert(offsetof(struct SqEntry, sectorOrArg) == 16, \"worker SqEntry.sectorOrArg\");\n"
            + "_Static_assert(offsetof(struct SqEntry, coroPtr) == 24, \"worker SqEntry.coroPtr\");\n"
            + "_Static_assert(offsetof(struct SqEntry, qosClass) == 32, \"worker SqEntry.qosClass\");\n"
            + "_Static_assert(offsetof(struct SqEntry, flags) == 36, \"worker SqEntry.flags\");\n"
            + "_Static_assert(sizeof(struct CqEntry) == 16, \"worker CqEntry sizeof\");\n"
            + "_Static_assert(offsetof(struct CqEntry, coroPtr) == 0, \"worker CqEntry.coroPtr\");\n"
            + "_Static_assert(offsetof(struct CqEntry, result) == 8, \"worker CqEntry.result\");\n"
            + "_Static_assert(offsetof(struct CqEntry, flags) == 12, \"worker CqEntry.flags\");\n"
        )
        rw_res = subprocess.run(
            [CC, *CFLAGS, "-c", str(ring_check_c), "-o", str(ring_check_o)],
            capture_output=True, text=True, check=False,
        )
        if rw_res.returncode != 0:
            print(f"FAIL: lexell_ring_worker.c ABI check failed:\n{rw_res.stderr}", file=sys.stderr)
            return 1

        subprocess.run(
            [OBJCOPY, "-O", "binary", "--only-section=.abi_sizes", str(check_o), str(sizes_bin)],
            check=True,
        )
        raw = sizes_bin.read_bytes()
        sizes = struct.unpack(f"<{len(resolved)}Q", raw)

        total_asserts = 0
        for (label, cname, exact_size, max_size, fields), sz in zip(resolved, sizes):
            cnt = len(fields) + (1 if exact_size is not None else 0) + (1 if max_size is not None else 0)
            total_asserts += cnt
            extra = ""
            if exact_size is not None:
                extra = f" == {exact_size}"
            elif max_size is not None:
                extra = f" <= {max_size}"
            print(f"PASS {label:16s} (struct {cname}): sizeof={sz}{extra}, {len(fields)} field offsets verified")

        print(f"PASS: Phase 0 Gate 0 ABI verification ({total_asserts} kernel _Static_asserts + boot.S/trap.S/worker checks)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
