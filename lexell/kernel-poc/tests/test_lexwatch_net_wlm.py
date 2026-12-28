#!/usr/bin/env python3
"""Deterministic single-machine Phase 2 test suite for LexWatch:
  1. Zero LOCK / memory XCHG gate in kernel/netwatch.lxl & cold.watch*.
  2. Order-3 NetWatchSlab zero-leak lifecycle & zero hot-path allocations.
  3. Per-(SrcServiceID, DstServiceID, Port) L4 golden signals + HDR latency histograms (p50/p95/p99).
  4. Plaintext intra-cluster L7 inspection (HTTP/1.x status + W3C traceparent, PostgreSQL v3 ErrorResponse SQLSTATE, port opt-in).
  5. M:N green-thread safe queue-correlated WLM delay attribution (idle pool gate, Wait_LexNet_Downstream, Wait_NVMe, CPU_RunQueueWait, Wait_Lock).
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

HARNESS_LXL = r"""
import "arch"
import "./pmm"
import "./vm"
import "./ring"
import "./wlm"
import "./tcb"
import "./cold"
import "./telemetry"
import "./netwatch"

const KERNEL_CR3_PHYS: u64 = 0x0000_2000
const USABLE_BASE: u64     = 0x0001_0000
const USABLE_LEN: u64      = 0x01ff_0000
const USER_WIN_VA: u64     = 0x0000_4000_0000_0000

fn initCore(core: mut &tcb.CoreLocal, coldPtr: mut &cold.CoreColdState, hhdm: u64) {
    let pm = arch.PhysMapper.new(hhdm)
    cold.bind(core, arch.addrOf[cold.CoreColdState](coldPtr))
    core.coreId = 0
    core.hhdmBase = hhdm
    core.kernelCr3 = KERNEL_CR3_PHYS
    core.ticks = 1000
    core.bootTsc = 0
    core.tscPerMs = 0
    core.pvclockActive = 0
    core.pool = pmm.FramePool.init(USABLE_BASE, USABLE_BASE + USABLE_LEN)
    core.pool.enableCow(pm)
    coldPtr.telemetry.reset()
    coldPtr.netwatch.reset()
}

fn attachBoth(core: mut &tcb.CoreLocal, coldPtr: mut &cold.CoreColdState, pm: arch.PhysMapper): u64 {
    let cr3 = match vm.newUserPml4(mut &core.pool, pm, KERNEL_CR3_PHYS) { Ok(c) { c } Err(_) { return 0 } }
    for p in 0..telemetry.TOTAL_WINDOW_PAGES {
        let frame = match core.pool.allocZeroed(pm) { Some(f) { f } None { return 0 } }
        match vm.mapUserPage(mut &core.pool, pm, cr3, USER_WIN_VA + u64(p) * pmm.PAGE_SIZE, frame, vm.PTE_WRITABLE | vm.PTE_SHARED | vm.PTE_NX) {
            Ok(_) {}
            Err(_) { return 0 }
        }
    }
    if !telemetry.attachFromUser(mut &coldPtr.telemetry, mut &core.pool, pm, cr3, USER_WIN_VA, 0, u16(5)) { return 0 }
    if !netwatch.initSlab(mut &coldPtr.netwatch, mut &core.pool, pm, 0, cr3) { return 0 }
    return cr3
}

// Test 1: L4 golden signals, HDR histogram percentiles (p50/p95/p99), drops & policy denies.
fn testL4AndHistogram(core: mut &tcb.CoreLocal, coldPtr: mut &cold.CoreColdState, pm: arch.PhysMapper): i32 {
    let baseline = core.pool.livePages()
    let cr3 = attachBoth(core, coldPtr, pm)
    if cr3 == 0 { return 101 }
    let liveAfterAttach = core.pool.livePages()

    let srcSvc: u32 = 10
    let dstSvc: u32 = 20
    let port: u16 = 8080
    var nowNs: u64 = 10_000_000_000
    let emptyBuf: [1]byte = [0; 1]

    // Connect 1,000 requests with known latency distribution:
    //   900 fast @ 200 us, 90 medium @ 2,000 us, 10 tail spikes @ 50,000 us
    netwatch.onConnectStart(&coldPtr.netwatch, pm, nowNs, 7, srcSvc, dstSvc, port, byte(6), wlm.QOS_LATENCY_SLA, false)
    nowNs += u64(300_000) // 300 us connect RTT
    netwatch.onConnectComplete(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, 7, true)

    for i in 0..1000 {
        let latUs: u64 = if i < 900 { u64(200) } else if i < 990 { u64(2000) } else { u64(50_000) }
        netwatch.onSockWrite(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, 7, u64(128), &emptyBuf[0..0])
        nowNs += latUs * u64(1000)
        netwatch.onSockRead(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, 7, u64(512), &emptyBuf[0..0])
    }

    // Record 3 drops (failed connects) and 5 policy denies on same edge.
    for _d in 0..3 {
        netwatch.onConnectStart(&coldPtr.netwatch, pm, nowNs, 8, srcSvc, dstSvc, port, byte(6), wlm.QOS_LATENCY_SLA, false)
        netwatch.onConnectComplete(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs + u64(50_000), 8, false)
    }
    for _p in 0..5 {
        cold.emitPolicyDeny(core, pm, srcSvc, u32(1), wlm.QOS_LATENCY_SLA, u16(1), u16(2), byte(6), true, port, u32(0x6440_0001), dstSvc, ~u64(12))
    }

    // Zero hot-path allocations!
    if core.pool.livePages() != liveAfterAttach { return 102 }

    let slab = pm.sliceMut[netwatch.NetWatchSlab](coldPtr.netwatch.slabPhys, 1)
    let eIdx = netwatch.findEdgeRo(&slab[0], srcSvc, dstSvc, port, byte(6))
    if eIdx < 0 { return 103 }
    let e = slab[0].edges[eIdx]
    if e.connsTotal != u64(4) { return 104 }
    if e.bytesTx != u64(1000 * 128) || e.bytesRx != u64(1000 * 512) { return 105 }
    if e.drops != u64(3) || e.policyDenies != u64(5) { return 106 }
    if e.hist.totalCount() != u64(1001) { return 107 } // 1 connect RTT + 1000 reqs

    let p50 = e.hist.percentileUs(u32(500))
    let p95 = e.hist.percentileUs(u32(950))
    let p99 = e.hist.percentileUs(u32(990))
    if p50 < u64(192) || p50 > u64(256) { return 108 }
    if p95 < u64(2000) || p95 > u64(2560) { return 109 }
    if p99 < u64(2048) || p99 > u64(65536) { return 110 }
    let p995 = e.hist.percentileUs(u32(995))
    if p995 < u64(49152) || p995 > u64(65536) { return 111 }

    // Verify all 5 PolicyDeny events landed in LifecycleControlRing with 0 drops despite 1001 flow samples!
    var ctlRec = telemetry.TelemetryRecord.empty()
    var denyGot = 0
    while coldPtr.telemetry.popControl(pm, mut &ctlRec) {
        if ctlRec.hdr.recType != telemetry.REC_POLICY_DENY { return 112 }
        denyGot += 1
    }
    if denyGot != 5 { return 113 }

    cold.detachTelemetryForCr3(core, pm, cr3)
    let _f = vm.freeUserAddressSpace(mut &core.pool, pm, cr3)
    if core.pool.livePages() != baseline { return 114 }
    return 0
}

// Test 2: Plaintext L7 HTTP/1.x (W3C traceparent + 4xx/5xx) & PostgreSQL v3 ErrorResponse SQLSTATE + opt-in port gate.
fn testPlaintextL7(core: mut &tcb.CoreLocal, coldPtr: mut &cold.CoreColdState, pm: arch.PhysMapper): i32 {
    let baseline = core.pool.livePages()
    let cr3 = attachBoth(core, coldPtr, pm)
    if cr3 == 0 { return 201 }
    let liveAfterAttach = core.pool.livePages()
    var nowNs: u64 = 20_000_000_000

    // 2a. HTTP/1.1 request with W3C traceparent + 503 response on opted-in port 8080.
    let httpReq: &str = "GET /v1/orders HTTP/1.1\r\nHost: orders.lex\r\nTraceparent: 00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01\r\n\r\n"
    let http503: &str = "HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\n\r\n"
    let http404: &str = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n"
    netwatch.onConnectStart(&coldPtr.netwatch, pm, nowNs, 12, u32(100), u32(200), u16(8080), byte(6), wlm.QOS_LATENCY_SLA, true)
    netwatch.onSockWrite(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, 12, u64(len(httpReq.bytes())), httpReq.bytes())
    nowNs += u64(4_500_000) // 4.5 ms
    netwatch.onSockRead(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, 12, u64(len(http503.bytes())), http503.bytes())
    // Second request -> 404
    netwatch.onSockWrite(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, 12, u64(len(httpReq.bytes())), httpReq.bytes())
    nowNs += u64(1_200_000)
    netwatch.onSockRead(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, 12, u64(len(http404.bytes())), http404.bytes())

    let slab = pm.sliceMut[netwatch.NetWatchSlab](coldPtr.netwatch.slabPhys, 1)
    let eHttp = netwatch.findEdgeRo(&slab[0], u32(100), u32(200), u16(8080), byte(6))
    if eHttp < 0 { return 202 }
    if slab[0].edges[eHttp].l7Err5xx != u64(1) || slab[0].edges[eHttp].l7Err4xx != u64(1) { return 203 }
    let expectLo: u64 = (u64(0xa3ce_929d) << 32) | u64(0x0e0e_4736)
    if slab[0].edges[eHttp].lastTraceHi != u64(0x4bf9_2f35_77b3_4da6) ||
       slab[0].edges[eHttp].lastTraceLo != expectLo {
        return 204
    }

    // Drain TelemetrySampleRing and verify 503 flow sample carries traceHi + status 503.
    var rec = telemetry.TelemetryRecord.empty()
    if !coldPtr.telemetry.popSample(pm, mut &rec) { return 205 }
    if rec.hdr.recType != telemetry.REC_FLOW_SAMPLE { return 206 }
    if ring.getU16LE(&rec.payload, 8) != u16(503) { return 207 }
    if ring.getU64LE(&rec.payload, 20) != u64(0x4bf9_2f35_77b3_4da6) { return 208 }
    if !coldPtr.telemetry.popSample(pm, mut &rec) { return 209 }
    if ring.getU16LE(&rec.payload, 8) != u16(404) { return 210 }

    // 2b. PostgreSQL wire v3 Query ('Q') + ErrorResponse ('E') with SQLSTATE '42P01' on port 5432.
    var pgQuery: [20]byte = [0; 20]
    pgQuery[0] = byte('Q')
    pgQuery[1] = 0; pgQuery[2] = 0; pgQuery[3] = 0; pgQuery[4] = 19
    let qStr: &str = "SELECT * FROM x"
    let qTxt = qStr.bytes()
    for k in 0..len(qTxt) { pgQuery[5 + k] = qTxt[k] }

    // Build PG ErrorResponse: 'E', len(BE), 'S', "ERROR\0", 'C', "42P01\0", 0
    var pgErr: [24]byte = [0; 24]
    pgErr[0] = byte('E')
    pgErr[1] = 0; pgErr[2] = 0; pgErr[3] = 0; pgErr[4] = 19
    pgErr[5] = byte('S')
    pgErr[6] = byte('E'); pgErr[7] = byte('R'); pgErr[8] = byte('R'); pgErr[9] = byte('O'); pgErr[10] = byte('R'); pgErr[11] = 0
    pgErr[12] = byte('C')
    pgErr[13] = byte('4'); pgErr[14] = byte('2'); pgErr[15] = byte('P'); pgErr[16] = byte('0'); pgErr[17] = byte('1'); pgErr[18] = 0
    pgErr[19] = 0

    netwatch.onConnectStart(&coldPtr.netwatch, pm, nowNs, 15, u32(200), u32(300), u16(5432), byte(6), wlm.QOS_LATENCY_SLA, true)
    netwatch.onSockWrite(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, 15, u64(20), &pgQuery)
    nowNs += u64(800_000) // 800 us
    netwatch.onSockRead(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, 15, u64(20), &pgErr[0..20])

    let ePg = netwatch.findEdgeRo(&slab[0], u32(200), u32(300), u16(5432), byte(6))
    if ePg < 0 { return 211 }
    if slab[0].edges[ePg].l7SqlErrs != u64(1) { return 212 }
    let packedSql = slab[0].edges[ePg].lastSqlState
    if byte(packedSql & 0xff) != byte('4') || byte((packedSql >> 8) & 0xff) != byte('2') ||
       byte((packedSql >> 16) & 0xff) != byte('P') || byte((packedSql >> 24) & 0xff) != byte('0') ||
       byte((packedSql >> 32) & 0xff) != byte('1') {
        return 213
    }
    if !coldPtr.telemetry.popSample(pm, mut &rec) { return 214 }
    if ring.getU16LE(&rec.payload, 8) != u16(0xffff) { return 215 } // SQL error sentinel

    // 2c. Non-opted-in port 9999 must skip L7 parsing until explicitly opted in.
    netwatch.onConnectStart(&coldPtr.netwatch, pm, nowNs, 16, u32(100), u32(400), u16(9999), byte(6), wlm.QOS_INTERACTIVE, true)
    netwatch.onSockWrite(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, 16, u64(len(httpReq.bytes())), httpReq.bytes())
    netwatch.onSockRead(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs + u64(100_000), 16, u64(len(http503.bytes())), http503.bytes())
    let eNoOpt = netwatch.findEdgeRo(&slab[0], u32(100), u32(400), u16(9999), byte(6))
    if eNoOpt < 0 || slab[0].edges[eNoOpt].l7Err5xx != u64(0) { return 216 }

    // Now opt-in port 9999 as HTTP and verify inspection activates cleanly.
    if !coldPtr.netwatch.setL7Port(pm, u16(9999), netwatch.L7_PROTO_HTTP) { return 217 }
    netwatch.onConnectStart(&coldPtr.netwatch, pm, nowNs, 17, u32(100), u32(400), u16(9999), byte(6), wlm.QOS_INTERACTIVE, true)
    netwatch.onSockWrite(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, 17, u64(len(httpReq.bytes())), httpReq.bytes())
    netwatch.onSockRead(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs + u64(100_000), 17, u64(len(http503.bytes())), http503.bytes())
    if slab[0].edges[eNoOpt].l7Err5xx != u64(1) { return 218 }

    if core.pool.livePages() != liveAfterAttach { return 219 }
    cold.detachTelemetryForCr3(core, pm, cr3)
    let _f = vm.freeUserAddressSpace(mut &core.pool, pm, cr3)
    if core.pool.livePages() != baseline { return 220 }
    return 0
}

// Test 3: M:N green-thread safe queue-correlated WLM delay attribution (Go/Node/Java runtime model).
fn testWlmGreenThreadAttribution(core: mut &tcb.CoreLocal, coldPtr: mut &cold.CoreColdState, pm: arch.PhysMapper): i32 {
    let baseline = core.pool.livePages()
    let cr3 = attachBoth(core, coldPtr, pm)
    if cr3 == 0 { return 301 }
    let liveAfterAttach = core.pool.livePages()

    let svcId: u32 = 700
    let dbSvc: u32 = 701
    let qos: byte = wlm.QOS_LATENCY_SLA
    var nowNs: u64 = 30_000_000_000
    let httpReqStr: &str = "GET /checkout HTTP/1.1\r\nHost: api.lex\r\n\r\n"
    let http200Str: &str = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok"
    let httpReq = httpReqStr.bytes()
    let http200 = http200Str.bytes()
    let emptyBuf: [1]byte = [0; 1]

    // Accept inbound socket (idle until first request arrives).
    netwatch.onAcceptInbound(&coldPtr.netwatch, pm, nowNs, 20, svcId, u32(1), u16(8080), qos)

    // Case A: Idle Go/Node worker pool — 16 worker threads parked in futex/epoll, 0 in-flight requests.
    for _t in 0..50 {
        nowNs += u64(1_000_000)
        let st = netwatch.sampleWlmServiceTick(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, svcId, qos, u32(0), u32(0), u32(16), false)
        if st != netwatch.WLM_STATE_IDLE_SKIP { return 302 }
    }

    // Inbound request arrives on socket 20 -> inflightInbound becomes 1!
    netwatch.onSockRead(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, 20, u64(len(httpReq)), httpReq)

    // Case B: Active inbound request calls downstream Postgres on socket 21 while 15 worker threads stay in futex.
    netwatch.onConnectStart(&coldPtr.netwatch, pm, nowNs, 21, svcId, dbSvc, u16(5432), byte(6), qos, true)
    netwatch.onSockWrite(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, 21, u64(32), &emptyBuf[0..0])
    for _t in 0..20 {
        nowNs += u64(1_000_000)
        let st = netwatch.sampleWlmServiceTick(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, svcId, qos, u32(0), u32(0), u32(15), false)
        if st != netwatch.WLM_STATE_NET_DOWNSTREAM { return 303 }
    }
    // Downstream finishes -> inflightOutbound returns to 0.
    netwatch.onSockRead(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, 21, u64(64), &emptyBuf[0..0])

    // Case C: Active inbound request submits NVMe I/O while 15 idle worker threads stay parked in futex.
    netwatch.onNvmeSubmit(&coldPtr.netwatch, pm, svcId, qos)
    for _t in 0..15 {
        nowNs += u64(1_000_000)
        let st = netwatch.sampleWlmServiceTick(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, svcId, qos, u32(0), u32(0), u32(15), false)
        if st != netwatch.WLM_STATE_NVME { return 304 }
    }
    netwatch.onNvmeComplete(&coldPtr.netwatch, pm, svcId)

    // Case D: Noisy neighbor saturates CPU -> 2 goroutines runnable in EEVDF run queue, 0 running.
    for _t in 0..12 {
        nowNs += u64(1_000_000)
        let st = netwatch.sampleWlmServiceTick(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, svcId, qos, u32(0), u32(2), u32(10), false)
        if st != netwatch.WLM_STATE_CPU_QUEUE { return 305 }
    }

    // Case E: Running on CPU.
    for _t in 0..8 {
        nowNs += u64(1_000_000)
        let st = netwatch.sampleWlmServiceTick(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, svcId, qos, u32(1), u32(0), u32(10), false)
        if st != netwatch.WLM_STATE_CPU_RUN { return 306 }
    }

    // Case F: True internal lock contention (0 running, 0 runnable, 0 outbound, 0 NVMe, 3 futex waiters).
    for _t in 0..10 {
        nowNs += u64(1_000_000)
        let st = netwatch.sampleWlmServiceTick(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, svcId, qos, u32(0), u32(0), u32(3), _t == 9)
        if st != netwatch.WLM_STATE_LOCK { return 307 }
    }

    // Server writes HTTP 200 response -> inflightInbound returns to 0!
    netwatch.onSockWrite(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, 20, u64(len(http200)), http200)

    // Back to idle: 10 more ticks with 15 futex waiters must be skipped, NOT attributed to Wait_Lock!
    for _t in 0..10 {
        nowNs += u64(1_000_000)
        let st = netwatch.sampleWlmServiceTick(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs, svcId, qos, u32(0), u32(0), u32(15), false)
        if st != netwatch.WLM_STATE_IDLE_SKIP { return 308 }
    }

    let slab = pm.sliceMut[netwatch.NetWatchSlab](coldPtr.netwatch.slabPhys, 1)
    let wIdx = netwatch.findWlmSvcRo(&slab[0], svcId)
    if wIdx < 0 { return 309 }
    let ws = slab[0].wlmSvcs[wIdx]
    if ws.inflightInbound != u32(0) || ws.inflightOutbound != u32(0) || ws.inflightNvme != u32(0) { return 310 }
    if ws.idleSkippedTicks != u32(60) { return 311 }
    if ws.netDownstreamTicks != u32(20) || ws.nvmeTicks != u32(15) ||
       ws.cpuQueueTicks != u32(12) || ws.cpuRunTicks != u32(8) || ws.lockTicks != u32(10) {
        return 312
    }

    // Verify REC_WLM_DELAY records reached TelemetrySampleRing with exact final totals.
    var rec = telemetry.TelemetryRecord.empty()
    var lastCpuRun: u32 = 0
    var lastCpuQ: u32 = 0
    var lastNet: u32 = 0
    var lastNvme: u32 = 0
    var lastLock: u32 = 0
    var wlmRecs = 0
    while coldPtr.telemetry.popSample(pm, mut &rec) {
        if rec.hdr.recType == telemetry.REC_WLM_DELAY && rec.hdr.serviceId == svcId {
            wlmRecs += 1
            lastCpuRun = ring.getU32LE(&rec.payload, 12)
            lastCpuQ   = ring.getU32LE(&rec.payload, 16)
            lastNet    = ring.getU32LE(&rec.payload, 20)
            lastNvme   = ring.getU32LE(&rec.payload, 24)
            lastLock   = ring.getU32LE(&rec.payload, 28)
        }
    }
    if wlmRecs == 0 || lastCpuRun != u32(8) || lastCpuQ != u32(12) ||
       lastNet != u32(20) || lastNvme != u32(15) || lastLock != u32(10) {
        return 313
    }

    // H1 regression: sIdx >= 512 (600) + async connect + write + close must return inflightOutbound to exact 0!
    let reqStr: &str = "GET /health HTTP/1.1\r\nHost: svc\r\n\r\n"
    let reqB = reqStr.bytes()
    netwatch.onConnectStart(&coldPtr.netwatch, pm, nowNs, 600, svcId, u32(55), u16(8080), byte(6), qos, false)
    netwatch.onSockWrite(&coldPtr.netwatch, mut &coldPtr.telemetry, pm, nowNs + u64(500), 600, u64(len(reqB)), reqB)
    netwatch.onSockClose(&coldPtr.netwatch, pm, 600, false)
    let wsAfterClose = slab[0].wlmSvcs[wIdx]
    if wsAfterClose.inflightOutbound != u32(0) { return 316 }

    // C5 regression: snapshotSummaryBytes exports valid "LWN1" NetWatchSlab summary!
    var snapOut: [1024]byte = [0; 1024]
    let snapLen = netwatch.snapshotSummaryBytes(&coldPtr.netwatch, pm, mut &snapOut)
    if snapLen < 16 || snapOut[0] != byte('L') || snapOut[1] != byte('W') ||
       snapOut[2] != byte('N') || snapOut[3] != byte('1') {
        return 317
    }

    if core.pool.livePages() != liveAfterAttach { return 314 }
    cold.detachTelemetryForCr3(core, pm, cr3)
    let _f = vm.freeUserAddressSpace(mut &core.pool, pm, cr3)
    if core.pool.livePages() != baseline { return 315 }
    return 0
}

pub fn bspMain(coreBase: u64, coldBase: u64, hhdm: u64): i32 {
    let core = arch.virtSliceMut[tcb.CoreLocal](coreBase, 1)
    let coldPtr = arch.virtSliceMut[cold.CoreColdState](coldBase, 1)
    let pm = arch.PhysMapper.new(hhdm)

    initCore(mut &core[0], mut &coldPtr[0], hhdm)
    let r1 = testL4AndHistogram(mut &core[0], mut &coldPtr[0], pm)
    if r1 != 0 { return r1 }

    let r2 = testPlaintextL7(mut &core[0], mut &coldPtr[0], pm)
    if r2 != 0 { return r2 }

    let r3 = testWlmGreenThreadAttribution(mut &core[0], mut &coldPtr[0], pm)
    if r3 != 0 { return r3 }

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

static struct __CORE_TYPE__ g_core;
static struct __COLD_TYPE__ g_cold;

extern int32_t bspMain(uint64_t coreBase, uint64_t coldBase, uint64_t hhdm);

_Noreturn void rt_kernel_panic(const uint8_t *msg, size_t len, const char *where) {
    fprintf(stderr, "HOST KERNEL PANIC: %.*s at %s\n", (int)len, (const char *)msg, where ? where : "?");
    _exit(98);
}

int main(void) {
    const size_t RAM_BYTES = 32ULL * 1024ULL * 1024ULL;
    uint8_t *ram = mmap(NULL, RAM_BYTES, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (ram == MAP_FAILED) { perror("mmap"); return 1; }
    memset(&g_core, 0, sizeof(g_core));
    memset(&g_cold, 0, sizeof(g_cold));

    int32_t rc = bspMain((uint64_t)(uintptr_t)&g_core, (uint64_t)(uintptr_t)&g_cold, (uint64_t)(uintptr_t)ram);
    munmap(ram, RAM_BYTES);
    if (rc != 0) {
        fprintf(stderr, "FAIL: LexWatch Phase 2 host suite failed rc=%d\n", rc);
        return 1;
    }
    printf("PASS LexWatch Phase 2 Host Suite:\n");
    printf("  - Per-edge L4 golden signals, drops, policy denies & compact HDR histogram (p50/p95/p99/p99.5)\n");
    printf("  - Plaintext intra-cluster L7 HTTP/1.x (4xx/5xx + 128-bit W3C traceparent) & PG wire v3 (SQLSTATE 42P01)\n");
    printf("  - Opt-in port gate (unopted port skipped; dynamic setL7Port activates cleanly)\n");
    printf("  - M:N green-thread safe WLM attribution (60 idle futex ticks skipped; 20 NetDownstream, 15 NVMe, 12 CpuQueue, 8 CpuRun, 10 Lock)\n");
    printf("  - 0 hot-path allocations, 0 leaked frames on detach/exit\n");
    return 0;
}
"""


def find_one(pattern: str, text: str, label: str) -> str:
    matches = sorted(set(re.findall(pattern, text)))
    if len(matches) != 1:
        raise RuntimeError(f"Expected 1 match for {label} ({pattern}), got {matches}")
    return matches[0]


def verify_zero_lock(obj_path: Path) -> None:
    dis = subprocess.run([OBJDUMP, "-d", str(obj_path)], capture_output=True, text=True, check=True).stdout
    in_mod = False
    bad: list[str] = []
    for line in dis.splitlines():
        m_fn = re.match(r"^[0-9a-f]+\s+<([^>]+)>:", line)
        if m_fn:
            fn = m_fn.group(1)
            in_mod = ("netwatch_" in fn or "telemetry_" in fn or "cold_watch" in fn or "cold_emit" in fn)
            continue
        if in_mod and (re.search(r"\block\b", line) or re.search(r"\bxchg\b.*\(", line)):
            bad.append(line.strip())
    if bad:
        raise RuntimeError("Zero-lock violation in Phase 2 code:\n" + "\n".join(bad[:10]))
    print("PASS Zero-Lock Gate: 0 LOCK/memory-XCHG instructions in netwatch.lxl, telemetry.lxl & cold.watch*")


def main() -> int:
    if not LXLC.exists():
        print(f"FAIL: compiler not found at {LXLC}", file=sys.stderr)
        return 1
    lib_dir = KERNEL_POC / "lib"
    env = os.environ.copy()
    env.setdefault("LXL_LIB", str(REPO_ROOT / "lexell" / "lib"))

    with tempfile.TemporaryDirectory(prefix="lxl-watch-p2-") as tmp:
        tmpdir = Path(tmp)
        for src in (KERNEL_POC / "kernel").glob("*.lxl"):
            shutil.copy2(src, tmpdir / src.name)
        test_lxl = tmpdir / "watch_p2_tests.lxl"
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
        driver = HOST_C.replace("__CORE_TYPE__", core_type).replace("__COLD_TYPE__", cold_type)

        combined_c = tmpdir / "watch_p2_host.c"
        combined_o = tmpdir / "watch_p2_host.o"
        host_bin = tmpdir / "watch_p2_host"
        combined_c.write_text(c_src + "\n" + driver)

        cc_obj = subprocess.run(
            [CC, "-std=gnu11", "-O2", "-Wall", "-Wextra", "-Wno-unused-function",
             "-c", str(combined_c), "-o", str(combined_o)],
            capture_output=True, text=True, check=False,
        )
        if cc_obj.returncode != 0:
            print(f"FAIL: host C compilation failed:\n{cc_obj.stderr}", file=sys.stderr)
            return 1

        verify_zero_lock(combined_o)

        cc_link = subprocess.run(
            [CC, "-O2", str(combined_o), "-o", str(host_bin)],
            capture_output=True, text=True, check=False,
        )
        if cc_link.returncode != 0:
            print(f"FAIL: host C link failed:\n{cc_link.stderr}", file=sys.stderr)
            return 1

        return subprocess.run([str(host_bin)], check=False).returncode


if __name__ == "__main__":
    sys.exit(main())
