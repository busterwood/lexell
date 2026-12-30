#!/usr/bin/env python3
"""Host-side WAN packet-parser fuzzer for kernel/net.lxl.

Compiles kernel/net.lxl + mock arch + pmm.FramePool via lxlc (--kernel --emit-c)
with bounds checks and overflow checks active, then feeds 60,000+ deterministic
adversarial edge-case and PRNG-mutated Ethernet frames directly into
core0.net.rxFrame(mut &core0.pool, pm, &frame) against CLOSED, LISTEN,
SYN_RCVD, SYN_SENT, ESTABLISHED (IPv4 & IPv6), UDP (IPv4 & IPv6), and RAW ICMP
(IPv4 & IPv6) sockets.

Asserts:
  - Bounds-check panic trap (rt_kernel_panic, exit=98) is active in the build
  - 0 panics / OOB traps / integer overflows / infinite loops across all frames
  - 0 leaked physical frames in core0.pool after releasing all sockets
  - LXL_CHECK=1 clean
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

FUZZ_HARNESS_LXL = """\
import "arch"
import "./pmm"
import "./net"

const GUEST_IP: u32   = 0x0a00_020f
const PEER_IP: u32    = 0x0a00_0205
const GW_IP: u32      = 0x0a00_0202
const USABLE_BASE: u64 = 0x0001_0000
const USABLE_LEN: u64  = 0x01ff_0000
const SOCKETS_PHYS: u64 = 0x0200_0000
const CTRL_PHYS: u64   = 0x0206_0000
const TX_BASE: u64     = 0x0207_0000
const RX_BASE: u64     = 0x0208_0000

const PORT_LISTEN_V4: u16        = 8080
const PORT_LISTEN_COOKIE_V4: u16 = 8081
const PORT_LISTEN_V6: u16        = 9090
const PORT_LISTEN_V6ONLY: u16    = 9091
const PORT_EST_V4_LOCAL: u16     = 4444
const PORT_EST_V4_PEER: u16      = 55555
const PORT_EST_V6_LOCAL: u16     = 4445
const PORT_EST_V6_PEER: u16      = 55556
const PORT_SYNSENT_V4: u16       = 4446
const PORT_UDP_V4: u16           = 5353
const PORT_UDP_DNS: u16          = 53
const PORT_UDP_V6: u16           = 5354

pub type FuzzState = value record {
    pub net: net.CoreNet
    pub pool: pmm.FramePool
    pub hhdm: u64
    pub baseline: u64
    pub guestIp6: net.Ipv6Addr
    pub llIp6: net.Ipv6Addr
    pub peerIp6: net.Ipv6Addr
    pub estV4: int
    pub estV6: int
    pub udpV4: int
    pub udpDns: int
    pub udpV6: int
    pub rawV4: int
    pub rawV6: int
}

fn putU16BE(buf: mut &[byte], off: int, v: u16) {
    buf[off]     = byte((v >> 8) & 0xff)
    buf[off + 1] = byte(v & 0xff)
}

fn putU32BE(buf: mut &[byte], off: int, v: u32) {
    buf[off]     = byte((v >> 24) & 0xff)
    buf[off + 1] = byte((v >> 16) & 0xff)
    buf[off + 2] = byte((v >> 8) & 0xff)
    buf[off + 3] = byte(v & 0xff)
}

fn drainTx(pm: arch.PhysMapper) {
    let ctrl = pm.sliceMut[net.NetBridgeCtrl](CTRL_PHYS, 1)
    let tail = ctrl[0].txTail
    arch.storeReleaseU32(mut &ctrl[0].txHead, tail)
}

fn ipv4HdrCsum(hdr: &[byte]): u16 {
    var sum: u32 = 0
    var i = 0
    while i + 1 < len(hdr) {
        sum += (u32(hdr[i]) << 8) | u32(hdr[i + 1])
        i += 2
    }
    while (sum >> 16) != 0 {
        sum = (sum & 0xffff) + (sum >> 16)
    }
    return u16(~sum & 0xffff)
}

fn writeEthV4Tcp(
    dst: mut &[byte],
    srcIp: u32, dstIp: u32,
    srcPort: u16, dstPort: u16,
    seq: u32, ack: u32,
    flags: byte,
    opts: &[byte]
): int {
    dst[0] = 0x52; dst[1] = 0x54; dst[2] = 0x00; dst[3] = 0x12; dst[4] = 0x34; dst[5] = 0x56
    dst[6] = 0xaa; dst[7] = 0xbb; dst[8] = 0xcc; dst[9] = 0xdd; dst[10] = 0xee; dst[11] = 0x01
    putU16BE(dst, 12, u16(0x0800))
    let dataOff = 20 + len(opts)
    let totLen = 20 + dataOff
    dst[14] = 0x45; dst[15] = 0
    putU16BE(dst, 16, u16(totLen))
    putU16BE(dst, 18, 0); putU16BE(dst, 20, 0x4000)
    dst[22] = 64; dst[23] = byte(6)
    putU16BE(dst, 24, 0)
    putU32BE(dst, 26, srcIp); putU32BE(dst, 30, dstIp)
    putU16BE(dst, 24, ipv4HdrCsum(&dst[14..34]))
    putU16BE(dst, 34, srcPort); putU16BE(dst, 36, dstPort)
    putU32BE(dst, 38, seq); putU32BE(dst, 42, ack)
    dst[46] = byte((dataOff / 4) << 4)
    dst[47] = flags
    putU16BE(dst, 48, 0xffff)
    putU16BE(dst, 50, 0); putU16BE(dst, 52, 0)
    for i in 0..len(opts) { dst[54 + i] = opts[i] }
    return 14 + totLen
}

pub fn fuzzInit(st: mut &FuzzState, hhdmBase: u64): i32 {
    st.hhdm = hhdmBase
    let pm = arch.PhysMapper.new(hhdmBase)
    st.pool = pmm.FramePool.init(USABLE_BASE, USABLE_BASE + USABLE_LEN)
    st.net.hhdmBase = hhdmBase
    st.net.socketsPhys = SOCKETS_PHYS
    st.net.initSockets()
    st.net.ready = true
    st.net.guestIp = GUEST_IP
    st.net.gatewayIp = GW_IP
    st.net.netmask = 0xffff_ff00
    st.net.mac[0] = 0x52; st.net.mac[1] = 0x54; st.net.mac[2] = 0x00
    st.net.mac[3] = 0x12; st.net.mac[4] = 0x34; st.net.mac[5] = 0x56
    st.llIp6 = net.ipv6FromMacEui64(&st.net.mac)
    let pfx = net.ipv6FromU64BE(0x2001_0db8_abcd_0001, 0)
    st.guestIp6 = net.ipv6SlaacFromPrefix(pfx, &st.net.mac)
    st.peerIp6 = net.ipv6FromU64BE(0x2001_0db8_abcd_0001, 0x99)
    st.net.linkLocalIp6 = st.llIp6
    st.net.guestIp6 = st.guestIp6
    st.net.guestIp6PrefixLen = byte(64)
    st.net.hasSlaacIp6 = true
    st.net.gatewayIp6 = net.ipv6FromU64BE(0xfe80_0000_0000_0000, 1)
    st.net.gatewayMac6[0] = 0xaa; st.net.gatewayMac6[1] = 0xbb; st.net.gatewayMac6[2] = 0xcc
    st.net.gatewayMac6[3] = 0xdd; st.net.gatewayMac6[4] = 0xee; st.net.gatewayMac6[5] = 0x01
    st.net.hasGatewayMac6 = true
    st.net.synCookiesForce = false

    st.net.bridge = net.NetBridge.empty()
    st.net.bridge.active = true
    st.net.bridge.mtu = 1500
    st.net.bridge.numDataPages = 8
    st.net.bridge.ringMask = 15
    st.net.bridge.ctrlPhys = CTRL_PHYS
    for i in 0..8 {
        st.net.bridge.txPages[i] = TX_BASE + u64(i * 4096)
        st.net.bridge.rxPages[i] = RX_BASE + u64(i * 4096)
    }
    let ctrl = pm.sliceMut[net.NetBridgeCtrl](CTRL_PHYS, 1)
    ctrl[0].ringSlots = 16
    ctrl[0].slotStride = 2048
    ctrl[0].mtu = 1500

    st.estV4 = -1; st.estV6 = -1
    st.udpV4 = -1; st.udpDns = -1; st.udpV6 = -1
    st.rawV4 = -1; st.rawV6 = -1
    st.baseline = st.pool.livePages()
    return 0
}

pub fn fuzzSetupSockets(st: mut &FuzzState): i32 {
    let pm = arch.PhysMapper.new(st.hhdm)
    var peerMac: [6]byte = [0; 6]
    peerMac[0] = 0xaa; peerMac[1] = 0xbb; peerMac[2] = 0xcc
    peerMac[3] = 0xdd; peerMac[4] = 0xee; peerMac[5] = 0x01
    var arp: [42]byte = [0; 42]
    for i in 0..6 { arp[i] = st.net.mac[i]; arp[6 + i] = peerMac[i]; arp[22 + i] = peerMac[i]; arp[32 + i] = st.net.mac[i] }
    putU16BE(mut &arp, 12, u16(0x0806)); putU16BE(mut &arp, 14, u16(1)); putU16BE(mut &arp, 16, u16(0x0800))
    arp[18] = 6; arp[19] = 4; putU16BE(mut &arp, 20, u16(2))
    putU32BE(mut &arp, 28, PEER_IP); putU32BE(mut &arp, 38, GUEST_IP)
    st.net.rxFrame(mut &st.pool, pm, &arp)
    putU32BE(mut &arp, 28, GW_IP)
    st.net.rxFrame(mut &st.pool, pm, &arp)
    st.net.learnNdp(st.peerIp6, &peerMac)

    // 1. IPv4 LISTEN socket on 8080
    let lst4 = st.net.allocSocket(mut &st.pool, pm)
    if lst4 < 0 { return -1 }
    st.net.sockPtr(lst4)[0].localIp = GUEST_IP
    st.net.sockPtr(lst4)[0].localPort = PORT_LISTEN_V4
    st.net.sockPtr(lst4)[0].state = net.SOCK_LISTEN

    // 2. IPv4 LISTEN socket on 8081 (for SYN-cookie storm)
    let lst4c = st.net.allocSocket(mut &st.pool, pm)
    if lst4c < 0 { return -2 }
    st.net.sockPtr(lst4c)[0].localIp = GUEST_IP
    st.net.sockPtr(lst4c)[0].localPort = PORT_LISTEN_COOKIE_V4
    st.net.sockPtr(lst4c)[0].state = net.SOCK_LISTEN

    // 3. IPv6 dual-stack LISTEN on 9090
    let lst6 = st.net.allocSocketV6(mut &st.pool, pm, net.SOCK_KIND_TCP)
    if lst6 < 0 { return -3 }
    let _b6 = st.net.bindSocket6(mut &st.pool, pm, lst6, net.ipv6Zero(), PORT_LISTEN_V6)
    st.net.sockPtr(lst6)[0].state = net.SOCK_LISTEN

    // 4. IPv6 v6only LISTEN on 9091
    let lst6o = st.net.allocSocketV6(mut &st.pool, pm, net.SOCK_KIND_TCP)
    if lst6o < 0 { return -4 }
    st.net.setSockV6Only(lst6o, true)
    let _b6o = st.net.bindSocket6(mut &st.pool, pm, lst6o, net.ipv6Zero(), PORT_LISTEN_V6ONLY)
    st.net.sockPtr(lst6o)[0].state = net.SOCK_LISTEN

    // 5. IPv4 SYN_RCVD socket via real incoming SYN on 8080
    var synBuf: [96]byte = [0; 96]
    var synOpts: [12]byte = [0; 12]
    synOpts[0] = 2; synOpts[1] = 4; synOpts[2] = 0x05; synOpts[3] = 0xb4
    synOpts[4] = 4; synOpts[5] = 2; synOpts[6] = 8; synOpts[7] = 10
    synOpts[11] = 1
    let synLen = writeEthV4Tcp(mut &synBuf, PEER_IP, GUEST_IP, 40001, PORT_LISTEN_V4, 0x1000_0000, 0, byte(0x02), &synOpts)
    st.net.rxFrame(mut &st.pool, pm, &synBuf[0..synLen])
    drainTx(pm)

    // 6. IPv4 SYN_SENT socket via real tcpConnect
    let ss4 = st.net.allocSocket(mut &st.pool, pm)
    if ss4 < 0 { return -5 }
    st.net.sockPtr(ss4)[0].localIp = GUEST_IP
    st.net.sockPtr(ss4)[0].localPort = PORT_SYNSENT_V4
    let _sc = st.net.tcpConnect(mut &st.pool, pm, ss4, PEER_IP, 12345)
    drainTx(pm)

    // 7. IPv4 ESTABLISHED socket with MSS + WScale + SACK_PERM + TS enabled
    let est4 = st.net.allocSocket(mut &st.pool, pm)
    if est4 < 0 { return -6 }
    if !st.net.ensureSockExt(mut &st.pool, pm, est4) { return -6 }
    if true {
        let e4 = st.net.sockPtr(est4)
        e4[0].state = net.SOCK_ESTABLISHED
        e4[0].sockKind = net.SOCK_KIND_TCP
        e4[0].localIp = GUEST_IP
        e4[0].localPort = PORT_EST_V4_LOCAL
        e4[0].remoteIp = PEER_IP
        e4[0].remotePort = PORT_EST_V4_PEER
        e4[0].rcvNxt = 0x2000_0000
        e4[0].sndUna = 0x3000_0000
        e4[0].sndNxt = 0x3000_0000
        e4[0].sndWriteSeq = 0x3000_0000
        e4[0].peerWnd = 65535
        for m in 0..6 { e4[0].remoteMac[m] = peerMac[m] }
    }
    if true {
        let x4 = st.net.sockExtPtr(est4)
        x4[0].tcpOptFlags = net.TCP_OPT_F_SACK_PERM | net.TCP_OPT_F_TS | net.TCP_OPT_F_WSCALE
        x4[0].tsRecent = 100
        x4[0].tsOffset = 50
        x4[0].peerMss = 1448
    }
    st.net.initCubicState(est4, false)
    var txSeed: [64]byte = [0; 64]
    for k in 0..64 { txSeed[k] = byte(k) }
    let _ts4 = st.net.tcpQueueData(mut &st.pool, pm, est4, &txSeed)
    st.net.txDrain(pm, est4)
    drainTx(pm)
    st.estV4 = est4

    // 8. IPv6 ESTABLISHED socket with full TCP options
    let est6 = st.net.allocSocketV6(mut &st.pool, pm, net.SOCK_KIND_TCP)
    if est6 < 0 { return -7 }
    if true {
        let e6 = st.net.sockPtr(est6)
        e6[0].state = net.SOCK_ESTABLISHED
        e6[0].sockFlags = e6[0].sockFlags | net.SOCK_F_IPV6_WIRE
        e6[0].localPort = PORT_EST_V6_LOCAL
        e6[0].remotePort = PORT_EST_V6_PEER
        e6[0].rcvNxt = 0x4000_0000
        e6[0].sndUna = 0x5000_0000
        e6[0].sndNxt = 0x5000_0000
        e6[0].sndWriteSeq = 0x5000_0000
        e6[0].peerWnd = 65535
        for m in 0..6 { e6[0].remoteMac[m] = peerMac[m] }
    }
    let g6 = st.guestIp6
    let p6 = st.peerIp6
    if true {
        let x6 = st.net.sockExtPtr(est6)
        x6[0].localIp6 = g6
        x6[0].remoteIp6 = p6
        x6[0].tcpOptFlags = net.TCP_OPT_F_SACK_PERM | net.TCP_OPT_F_TS | net.TCP_OPT_F_WSCALE
        x6[0].tsRecent = 0xffff_fff0
        x6[0].tsOffset = 10
        x6[0].peerMss = 1428
    }
    st.net.initCubicState(est6, true)
    let _ts6 = st.net.tcpQueueData(mut &st.pool, pm, est6, &txSeed)
    st.net.txDrain(pm, est6)
    drainTx(pm)
    st.estV6 = est6

    // 9. UDP IPv4 (5353 and 53) & UDP IPv6 (5354)
    let u4 = st.net.allocSocketWithKind(mut &st.pool, pm, net.SOCK_KIND_UDP)
    if u4 < 0 { return -8 }
    st.net.sockPtr(u4)[0].localIp = GUEST_IP
    st.net.sockPtr(u4)[0].localPort = PORT_UDP_V4
    st.net.sockPtr(u4)[0].state = net.SOCK_BOUND
    st.udpV4 = u4

    let ud = st.net.allocSocketWithKind(mut &st.pool, pm, net.SOCK_KIND_UDP)
    if ud < 0 { return -9 }
    st.net.sockPtr(ud)[0].localIp = GUEST_IP
    st.net.sockPtr(ud)[0].localPort = PORT_UDP_DNS
    st.net.sockPtr(ud)[0].state = net.SOCK_BOUND
    st.udpDns = ud

    let u6 = st.net.allocSocketV6(mut &st.pool, pm, net.SOCK_KIND_UDP)
    if u6 < 0 { return -10 }
    let _bu6 = st.net.bindSocket6(mut &st.pool, pm, u6, net.ipv6Zero(), PORT_UDP_V6)
    st.udpV6 = u6

    // 9b. Dual-stack UDP reconnect regression: IPv4-mapped connect followed by IPv6 connect
    // must clear localIp/remoteIp and set SOCK_F_IPV6_WIRE without cross-family confusion.
    let uDual = st.net.allocSocketV6(mut &st.pool, pm, net.SOCK_KIND_UDP)
    if uDual < 0 { return -13 }
    let _du4 = st.net.tcpConnect6(mut &st.pool, pm, uDual, net.ipv6FromV4(PEER_IP), PORT_UDP_V4)
    if (st.net.sockPtrRo(uDual)[0].sockFlags & net.SOCK_F_IPV6_WIRE) != 0 { return -14 }
    let _du6 = st.net.tcpConnect6(mut &st.pool, pm, uDual, st.peerIp6, 5355)
    if st.net.sockPtrRo(uDual)[0].localIp != 0 || st.net.sockPtrRo(uDual)[0].remoteIp != 0 { return -15 }
    if (st.net.sockPtrRo(uDual)[0].sockFlags & net.SOCK_F_IPV6_WIRE) == 0 { return -16 }
    st.net.releaseSocket(mut &st.pool, pm, uDual)

    // 10. RAW ICMPv4 & ICMPv6 sockets (exercises deliverRawIcmp4/6 + rawEnqueueParts!)
    let r4 = st.net.allocSocketWithKind(mut &st.pool, pm, net.SOCK_KIND_RAW)
    if r4 < 0 { return -11 }
    if true {
        let s4 = st.net.sockPtr(r4)
        s4[0].state = net.SOCK_BOUND
        s4[0].remotePort = u16(net.IP_PROTO_ICMP)
        s4[0].reusePort = byte(3)
    }
    st.rawV4 = r4

    let r6 = st.net.allocSocketV6(mut &st.pool, pm, net.SOCK_KIND_RAW)
    if r6 < 0 { return -12 }
    if true {
        let s6 = st.net.sockPtr(r6)
        s6[0].state = net.SOCK_BOUND
        s6[0].remotePort = u16(net.IP_PROTO_ICMPV6)
        s6[0].reusePort = byte(3)
    }
    st.rawV6 = r6

    return 0
}

pub fn fuzzRx(st: mut &FuzzState, frameVa: u64, frameLen: u32, forceCookies: u32) {
    let pm = arch.PhysMapper.new(st.hhdm)
    st.net.synCookiesForce = (forceCookies != 0)
    let frame = arch.virtSlice[byte](frameVa, int(frameLen))
    st.net.rxFrame(mut &st.pool, pm, frame)
    drainTx(pm)
}

pub fn fuzzTickAndDrain(st: mut &FuzzState, step: u32) {
    let pm = arch.PhysMapper.new(st.hhdm)
    st.net.tick = st.net.tick +% 10
    if (step & 15) == 0 {
        st.net.tickRetransmit(mut &st.pool, pm)
        drainTx(pm)
    }
    var rbuf: [256]byte = [0; 256]
    if st.estV4 >= 0 {
        let _r = st.net.tcpRead(pm, st.estV4, mut &rbuf)
        if st.net.sockPtrRo(st.estV4)[0].state == net.SOCK_CLOSED ||
           st.net.sockPtrRo(st.estV4)[0].state == net.SOCK_CLOSE_WAIT {
            let s = st.net.sockPtr(st.estV4)
            s[0].state = net.SOCK_ESTABLISHED
            s[0].peerFin = false
            s[0].pendingErr = 0
        }
    }
    if st.estV6 >= 0 {
        let _r = st.net.tcpRead(pm, st.estV6, mut &rbuf)
        if st.net.sockPtrRo(st.estV6)[0].state == net.SOCK_CLOSED ||
           st.net.sockPtrRo(st.estV6)[0].state == net.SOCK_CLOSE_WAIT {
            let s = st.net.sockPtr(st.estV6)
            s[0].state = net.SOCK_ESTABLISHED
            s[0].peerFin = false
            s[0].pendingErr = 0
        }
    }
    var dummyIp: u32 = 0
    var dummyPort: u16 = 0
    var dummyIp6: net.Ipv6Addr = net.ipv6Zero()
    if st.udpV4 >= 0 { let _u = st.net.udpRecvFrom(pm, st.udpV4, mut &rbuf, mut &dummyIp, mut &dummyPort) }
    if st.udpDns >= 0 { let _u = st.net.udpRecvFrom(pm, st.udpDns, mut &rbuf, mut &dummyIp, mut &dummyPort) }
    if st.udpV6 >= 0 { let _u = st.net.udpRecvFrom6(pm, st.udpV6, mut &rbuf, mut &dummyIp6, mut &dummyPort) }
    if st.rawV4 >= 0 {
        let s = st.net.sockPtr(st.rawV4)
        s[0].rxHead = s[0].rxTail
    }
    if st.rawV6 >= 0 {
        let s = st.net.sockPtr(st.rawV6)
        s[0].rxHead = s[0].rxTail
    }
}

pub fn fuzzCleanup(st: mut &FuzzState): int {
    let pm = arch.PhysMapper.new(st.hhdm)
    let sEnd = st.net.sockLoopEnd()
    for i in 0..sEnd {
        if st.net.sockPtrRo(i)[0].state != net.SOCK_FREE && !st.net.sockPtrRo(i)[0].isOrphan() {
            st.net.sockPtr(i)[0].refCount = byte(1)
            st.net.releaseSocket(mut &st.pool, pm, i)
        }
    }
    st.net.purgeOrphans(mut &st.pool, pm)       // closed, still owed something
    st.net.freeVipAndLwTables(mut &st.pool, pm)
    st.net.reclaimSockExt(mut &st.pool, pm)
    return int(st.pool.livePages()) - int(st.baseline)
}

pub fn fuzzTriggerBoundsTrap(idx: i32): i32 {
    var arr: [4]i32 = [0; 4]
    return arr[int(idx)]
}

pub fn bspMain(st: mut &FuzzState, op: u32, a: u64, b: u32, c: u32): int {
    if op == 0 { return int(fuzzInit(st, a)) }
    if op == 1 { return int(fuzzSetupSockets(st)) }
    if op == 2 { fuzzRx(st, a, b, c); return 0 }
    if op == 3 { fuzzTickAndDrain(st, b); return 0 }
    if op == 4 { return fuzzCleanup(st) }
    if op == 5 { return int(fuzzTriggerBoundsTrap(i32(b))) }
    return -1
}
"""

HOST_C_DRIVER = """\
#include <assert.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>

#define RAM_BYTES (36u * 1024u * 1024u)

extern int32_t __FN_INIT__(struct __STATE_TYPE__ *st, uint64_t hhdmBase);
extern int32_t __FN_SETUP__(struct __STATE_TYPE__ *st);
extern void __FN_RX__(struct __STATE_TYPE__ *st, uint64_t frameVa, uint32_t frameLen, uint32_t forceCookies);
extern void __FN_TICK__(struct __STATE_TYPE__ *st, uint32_t step);
extern int64_t __FN_CLEANUP__(struct __STATE_TYPE__ *st);
extern int32_t __FN_TRAP__(int32_t idx);
#define fuzzInit __FN_INIT__
#define fuzzSetupSockets __FN_SETUP__
#define fuzzRx __FN_RX__
#define fuzzTickAndDrain __FN_TICK__
#define fuzzCleanup __FN_CLEANUP__
#define fuzzTriggerBoundsTrap __FN_TRAP__

static struct __STATE_TYPE__ g_state;

void syscall_entry(void) {}
_Noreturn void lxl_resume_tcb(uint64_t core, uint64_t tcb) {
    (void)core; (void)tcb; exit(99);
}
_Noreturn void rt_kernel_panic(const uint8_t *msg, size_t len, const char *where) {
    fprintf(stderr, "FUZZ KERNEL PANIC: %.*s at %s\\n", (int)len, (const char *)msg, where ? where : "?");
    exit(98);
}

static uint64_t g_rng = 0x9e3779b97f4a7c15ULL;
static inline uint64_t xorshift64(void) {
    uint64_t x = g_rng;
    x ^= x >> 12;
    x ^= x << 25;
    x ^= x >> 27;
    g_rng = x;
    return x * 0x2545f4914f6cdd1dULL;
}

static const uint8_t GUEST_MAC[6] = {0x52, 0x54, 0x00, 0x12, 0x34, 0x56};
static const uint8_t PEER_MAC[6]  = {0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0x01};
static const uint8_t GUEST_IP4[4] = {10, 0, 2, 15};
static const uint8_t PEER_IP4[4]  = {10, 0, 2, 5};
static const uint8_t GUEST_IP6[16] = {
    0x20,0x01,0x0d,0xb8,0xab,0xcd,0x00,0x01,
    0x50,0x54,0x00,0xff,0xfe,0x12,0x34,0x56
};
static const uint8_t PEER_IP6[16] = {
    0x20,0x01,0x0d,0xb8,0xab,0xcd,0x00,0x01,
    0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x99
};

static inline void put_u16be(uint8_t *p, uint16_t v) {
    p[0] = (uint8_t)(v >> 8); p[1] = (uint8_t)(v & 0xff);
}
static inline void put_u32be(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v >> 24); p[1] = (uint8_t)(v >> 16);
    p[2] = (uint8_t)(v >> 8);  p[3] = (uint8_t)(v & 0xff);
}

static size_t g_total_frames = 0;
static size_t g_phase_counts[8] = {0};

static void feed(const uint8_t *buf, uint32_t len, uint32_t force_cookies, int phase) {
    fuzzRx(&g_state, (uint64_t)(uintptr_t)buf, len, force_cookies);
    g_total_frames++;
    if (phase >= 0 && phase < 8) g_phase_counts[phase]++;
    if ((g_total_frames & 31u) == 0) {
        fuzzTickAndDrain(&g_state, (uint32_t)(g_total_frames >> 5));
    }
}

static void build_eth(uint8_t *f, uint16_t ethertype) {
    memcpy(f, GUEST_MAC, 6);
    memcpy(f + 6, PEER_MAC, 6);
    put_u16be(f + 12, ethertype);
}

static uint32_t build_v4_base(uint8_t *f, uint8_t ihl_words, uint16_t total_len, uint8_t proto, uint16_t frag) {
    build_eth(f, 0x0800);
    f[14] = (uint8_t)(0x40 | (ihl_words & 0x0f));
    f[15] = 0;
    put_u16be(f + 16, total_len);
    put_u16be(f + 18, 0x1234);
    put_u16be(f + 20, frag);
    f[22] = 64;
    f[23] = proto;
    put_u16be(f + 24, 0);
    memcpy(f + 26, PEER_IP4, 4);
    memcpy(f + 30, GUEST_IP4, 4);
    return 14u + (uint32_t)(ihl_words * 4u);
}

static void build_v6_base(uint8_t *f, uint16_t pay_len, uint8_t next_hdr, uint8_t hop_limit) {
    build_eth(f, 0x86dd);
    f[14] = 0x60; f[15] = 0; f[16] = 0; f[17] = 0;
    put_u16be(f + 18, pay_len);
    f[20] = next_hdr;
    f[21] = hop_limit;
    memcpy(f + 22, PEER_IP6, 16);
    memcpy(f + 38, GUEST_IP6, 16);
}

static void run_deterministic_corpus(uint8_t *buf) {
    /* Phase 0: Truncated/empty/oversized Ethernet frames (0..2048) */
    for (uint32_t l = 0; l <= 2048; l++) {
        memset(buf, (int)(l & 0xff), l);
        feed(buf, l, 0, 0);
    }

    /* Phase 1: Malformed ARP packets */
    for (uint16_t op = 0; op < 6; op++) {
        for (uint8_t hlen = 0; hlen <= 8; hlen += 2) {
            for (uint8_t plen = 0; plen <= 8; plen += 2) {
                memset(buf, 0, 64);
                build_eth(buf, 0x0806);
                put_u16be(buf + 14, 1);
                put_u16be(buf + 16, 0x0800);
                buf[18] = hlen; buf[19] = plen;
                put_u16be(buf + 20, op);
                memcpy(buf + 22, PEER_MAC, 6);
                memcpy(buf + 28, PEER_IP4, 4);
                memcpy(buf + 38, GUEST_IP4, 4);
                feed(buf, 42, 0, 1);
                feed(buf, 41, 0, 1);
                feed(buf, 14, 0, 1);
            }
        }
    }
    for (uint32_t i = 0; i < 64; i++) {
        memset(buf, 0, 64);
        build_eth(buf, 0x0806);
        put_u16be(buf + 14, (uint16_t)i);
        put_u16be(buf + 16, (uint16_t)(i == 0 ? 0x86dd : 0x0800));
        buf[18] = 6; buf[19] = 4;
        put_u16be(buf + 20, (uint16_t)(i * 13));
        feed(buf, 42 + (i % 20), 0, 1);
    }

    /* Phase 2: Malformed IPv4 (IHL < 5, IHL > len, total_len < header, frags, protos, LexWire) */
    uint8_t protos[] = {0, 1, 2, 6, 17, 41, 47, 50, 51, 58, 89, 132, 255};
    uint16_t frags[] = {0x0000, 0x4000, 0x2000, 0x0001, 0x2001, 0x1fff, 0x3fff, 0xffff};
    for (uint8_t ihl = 0; ihl < 16; ihl++) {
        uint16_t lens[] = {0, 1, 19, 20, (uint16_t)(ihl * 4), (uint16_t)(ihl * 4 + 4), 60, 1500, 65535};
        for (size_t li = 0; li < sizeof(lens)/sizeof(lens[0]); li++) {
            for (size_t pi = 0; pi < sizeof(protos)/sizeof(protos[0]); pi++) {
                memset(buf, 0, 256);
                build_v4_base(buf, ihl, lens[li], protos[pi], frags[(ihl + li + pi) % 8]);
                feed(buf, 14 + (uint32_t)(li * 12), 0, 2);
                feed(buf, 128, 0, 2);
            }
        }
    }
    /* LexWire-over-UDP encapsulation edge cases (real port 9445, magic 0x4c58) */
    uint8_t lw_flags[] = {0x00, 0x01, 0x02, 0x80, 0xff};
    uint16_t lw_ulens[] = {0, 8, 23, 24, 25, 43, 44, 60, 80, 65535};
    for (size_t ui = 0; ui < sizeof(lw_ulens)/sizeof(lw_ulens[0]); ui++) {
        for (size_t fi = 0; fi < sizeof(lw_flags)/sizeof(lw_flags[0]); fi++) {
            memset(buf, 0, 256);
            uint32_t off = build_v4_base(buf, 5, (uint16_t)(20 + 80), 17, 0);
            put_u16be(buf + off, 9445); put_u16be(buf + off + 2, 9445);
            put_u16be(buf + off + 4, lw_ulens[ui]);
            put_u16be(buf + off + 8, 0x4c58);
            buf[off + 10] = lw_flags[fi];
            /* Inner TCP header at off+24 */
            put_u16be(buf + off + 24, 55555);
            put_u16be(buf + off + 26, 8080);
            buf[off + 36] = 0x50; /* dataOff=5 */
            buf[off + 37] = 0x02; /* SYN */
            feed(buf, off + 80, 0, 2);
            /* Truncated at off+30 */
            feed(buf, off + 30, 0, 2);
        }
    }

    /* Phase 3: Malformed IPv6 + deep/cyclic/truncated extension headers */
    uint8_t ext_types[] = {0, 43, 44, 50, 51, 60, 58, 6, 17, 59, 255};
    for (uint32_t depth = 0; depth <= 8; depth++) {
        for (size_t ei = 0; ei < sizeof(ext_types)/sizeof(ext_types[0]); ei++) {
            memset(buf, 0, 1024);
            uint16_t pay = (uint16_t)(depth * 16 + 32);
            build_v6_base(buf, pay, ext_types[ei], 255);
            uint32_t off = 54;
            for (uint32_t d = 0; d < depth; d++) {
                buf[off] = (d + 1 == depth) ? ext_types[(ei + 3) % 11] : ext_types[d % 6];
                buf[off + 1] = (uint8_t)((d == depth - 1) ? 0xff : (d & 3));
                off += 8 * (uint32_t)((d & 1) + 1);
            }
            feed(buf, 54 + pay, 0, 3);
            if (pay > 8) feed(buf, 54 + pay - 5, 0, 3);
            feed(buf, 53, 0, 3);
            feed(buf, 54, 0, 3);
        }
    }
    for (uint8_t ver = 0; ver < 16; ver++) {
        memset(buf, 0, 128);
        build_v6_base(buf, 0xffff, 58, 64);
        buf[14] = (uint8_t)(ver << 4);
        feed(buf, 128, 0, 3);
    }

    /* Phase 4: Malformed ICMPv4 & ICMPv6 / NDP (zero-length opt_len==0 loop trap!) */
    uint8_t icmp4_types[] = {0, 3, 4, 5, 8, 11, 12, 13, 14, 255};
    for (size_t ti = 0; ti < sizeof(icmp4_types)/sizeof(icmp4_types[0]); ti++) {
        for (uint32_t ilen = 0; ilen <= 1520; ilen = (ilen < 32 ? ilen + 4 : ilen + 250)) {
            memset(buf, 0, 1600);
            uint32_t off = build_v4_base(buf, 5, (uint16_t)(20 + ilen), 1, 0);
            buf[off] = icmp4_types[ti];
            buf[off + 1] = 0;
            feed(buf, off + ilen, 0, 4);
        }
    }
    uint8_t ndp_types[] = {128, 129, 133, 134, 135, 136, 137, 255};
    uint8_t opt_lens[] = {0, 1, 2, 3, 4, 255};
    uint8_t opt_types[] = {0, 1, 2, 3, 4, 5, 25, 255};
    for (size_t ti = 0; ti < sizeof(ndp_types)/sizeof(ndp_types[0]); ti++) {
        for (size_t ol = 0; ol < sizeof(opt_lens)/sizeof(opt_lens[0]); ol++) {
            for (size_t ot = 0; ot < sizeof(opt_types)/sizeof(opt_types[0]); ot++) {
                memset(buf, 0, 256);
                uint16_t ilen = 64;
                build_v6_base(buf, ilen, 58, 255);
                buf[54] = ndp_types[ti];
                buf[55] = 0;
                if (ndp_types[ti] == 134) {
                    put_u16be(buf + 60, (ol & 1) ? 0 : 0xffff);
                    buf[70] = opt_types[ot];
                    buf[71] = opt_lens[ol];
                    buf[72] = 64; buf[73] = 0xc0;
                    put_u32be(buf + 74, (ot & 1) ? 0 : 3600);
                    feed(buf, 72, 0, 4);
                    feed(buf, 78, 0, 4);
                    feed(buf, 54 + ilen, 0, 4);
                } else {
                    memcpy(buf + 62, GUEST_IP6, 16);
                    buf[78] = opt_types[ot];
                    buf[79] = opt_lens[ol];
                    feed(buf, 80, 0, 4);
                    feed(buf, 54 + ilen, 0, 4);
                }
            }
        }
    }

    /* Phase 5: Malformed UDP & DNS packets (v4 & v6) */
    uint16_t udp_ports[] = {53, 5353, 5354, 12345};
    uint16_t udp_lens[] = {0, 1, 7, 8, 9, 20, 512, 1500, 65535};
    for (size_t pi = 0; pi < sizeof(udp_ports)/sizeof(udp_ports[0]); pi++) {
        for (size_t li = 0; li < sizeof(udp_lens)/sizeof(udp_lens[0]); li++) {
            memset(buf, 0, 2048);
            uint32_t off = build_v4_base(buf, 5, (uint16_t)(20 + 64), 17, 0);
            put_u16be(buf + off, 54321);
            put_u16be(buf + off + 2, udp_ports[pi]);
            put_u16be(buf + off + 4, udp_lens[li]);
            put_u16be(buf + off + 6, 0);
            buf[off + 10] = 0x81; buf[off + 11] = 0x80;
            put_u16be(buf + off + 12, 0xffff);
            feed(buf, off + 64, 0, 5);

            memset(buf, 0, 2048);
            build_v6_base(buf, 64, 17, 64);
            put_u16be(buf + 54, 54321);
            put_u16be(buf + 56, udp_ports[pi]);
            put_u16be(buf + 58, udp_lens[li]);
            put_u16be(buf + 60, 0);
            feed(buf, 118, 0, 5);
        }
    }

    /* Phase 6: Malformed TCP (IPv4 & IPv6) against closed, LISTEN, SYN_RCVD, SYN_SENT, ESTABLISHED */
    uint16_t tcp_dsts[] = {9999, 8080, 8081, 4444, 4446};
    uint16_t tcp_srcs[] = {12345, 40001, 55555, 55556};
    uint8_t tcp_flags[] = {0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x11, 0x12, 0x14, 0x18, 0x29, 0x3f, 0xff};
    uint8_t opt_kinds[] = {0, 1, 2, 3, 4, 5, 8, 255};
    uint8_t tcp_olens[] = {0, 1, 2, 3, 4, 10, 18, 34, 255};

    for (uint8_t doff = 0; doff < 16; doff++) {
        for (size_t di = 0; di < sizeof(tcp_dsts)/sizeof(tcp_dsts[0]); di++) {
            for (size_t fi = 0; fi < sizeof(tcp_flags)/sizeof(tcp_flags[0]); fi++) {
                memset(buf, 0, 256);
                uint32_t off = build_v4_base(buf, 5, 80, 6, 0);
                put_u16be(buf + off, tcp_srcs[di % 4]);
                put_u16be(buf + off + 2, tcp_dsts[di]);
                put_u32be(buf + off + 4, 0x20000000u);
                put_u32be(buf + off + 8, 0x30000000u);
                buf[off + 12] = (uint8_t)(doff << 4);
                buf[off + 13] = tcp_flags[fi];
                put_u16be(buf + off + 14, 65535);
                buf[off + 20] = opt_kinds[(doff + fi) % 8];
                buf[off + 21] = tcp_olens[(doff + fi) % 9];
                feed(buf, off + 60, 0, 6);
            }
        }
    }

    for (size_t ki = 0; ki < sizeof(opt_kinds)/sizeof(opt_kinds[0]); ki++) {
        for (size_t oi = 0; oi < sizeof(tcp_olens)/sizeof(tcp_olens[0]); oi++) {
            for (uint32_t is_v6 = 0; is_v6 < 2; is_v6++) {
                memset(buf, 0, 256);
                uint32_t off;
                if (!is_v6) {
                    off = build_v4_base(buf, 5, 80, 6, 0);
                    put_u16be(buf + off, 55555); put_u16be(buf + off + 2, 4444);
                    put_u32be(buf + off + 4, 0x20000000u);
                    put_u32be(buf + off + 8, 0x30000000u);
                } else {
                    build_v6_base(buf, 60, 6, 64);
                    off = 54;
                    put_u16be(buf + off, 55556); put_u16be(buf + off + 2, 4445);
                    put_u32be(buf + off + 4, 0x40000000u);
                    put_u32be(buf + off + 8, 0x50000000u);
                }
                buf[off + 12] = 0xf0;
                buf[off + 13] = 0x12;
                buf[off + 20] = 1;
                buf[off + 21] = opt_kinds[ki];
                buf[off + 22] = tcp_olens[oi];
                buf[off + 23] = 0xff;
                buf[off + 24] = opt_kinds[(ki + 4) % 8];
                buf[off + 25] = tcp_olens[(oi + 2) % 9];
                feed(buf, off + 60, 0, 6);
                buf[off + 13] = 0x10;
                feed(buf, off + 60, 0, 6);
                put_u16be(buf + off + 2, is_v6 ? 9090 : 8080);
                buf[off + 13] = 0x02;
                feed(buf, off + 60, 0, 6);
            }
        }
    }

    /* SYN-cookie storm (IPv4 & IPv6) */
    for (uint32_t i = 0; i < 600; i++) {
        memset(buf, 0, 128);
        uint32_t off = build_v4_base(buf, 5, 44, 6, 0);
        put_u16be(buf + off, (uint16_t)(1024 + (i % 60000)));
        put_u16be(buf + off + 2, 8081);
        put_u32be(buf + off + 4, i * 1000u);
        buf[off + 12] = 0x60; buf[off + 13] = 0x02;
        buf[off + 20] = 2; buf[off + 21] = 4; put_u16be(buf + off + 22, (uint16_t)(i & 1 ? 0 : 1460));
        feed(buf, off + 24, 1, 6);
        buf[off + 12] = 0x50; buf[off + 13] = 0x10;
        put_u32be(buf + off + 8, i * 2654435761u);
        feed(buf, off + 20, 1, 6);

        memset(buf, 0, 128);
        build_v6_base(buf, 24, 6, 64);
        put_u16be(buf + 54, (uint16_t)(1024 + (i % 60000)));
        put_u16be(buf + 56, 9090);
        put_u32be(buf + 58, i * 1000u);
        buf[66] = 0x60; buf[67] = 0x02;
        buf[74] = 2; buf[75] = 4; put_u16be(buf + 76, 1428);
        feed(buf, 78, 1, 6);
        buf[66] = 0x50; buf[67] = 0x10;
        put_u32be(buf + 62, i * 2654435761u);
        feed(buf, 74, 1, 6);
    }

    /* ConfusedTCP / dual-stack cross-family ICMP & SYN-cookie mixup vectors */
    for (uint32_t ci = 0; ci < 6; ci++) {
        memset(buf, 0, 256);
        uint32_t off = build_v4_base(buf, 5, 56, 1, 0); /* ICMPv4 Dest Unreachable / Frag Needed */
        buf[off + 0] = 3;
        buf[off + 1] = 4;
        put_u16be(buf + off + 6, (uint16_t)(68 + ci * 128));
        /* Embedded quoted IPv4 packet carrying 127.0.0.6 / listener 9090 / 4445 */
        buf[off + 8] = 0x45;
        put_u16be(buf + off + 10, 40);
        buf[off + 17] = 6; /* TCP */
        memcpy(buf + off + 20, PEER_IP4, 4);
        buf[off + 24] = 127; buf[off + 25] = 0; buf[off + 26] = 0; buf[off + 27] = 6;
        put_u16be(buf + off + 28, (uint16_t)(ci & 1 ? 55556 : 55555));
        put_u16be(buf + off + 30, (uint16_t)(ci == 0 ? 9090 : (ci == 1 ? 9091 : 4445)));
        feed(buf, off + 48, 0, 4);

        /* ICMPv6 Packet Too Big quoting IPv6/IPv4-mapped endpoints */
        memset(buf, 0, 256);
        build_v6_base(buf, 56, 58, 64);
        buf[54] = 2; /* Packet Too Big */
        buf[55] = 0;
        put_u32be(buf + 58, 1280u);
        buf[62] = 0x60;
        buf[68] = 6; /* TCP */
        memcpy(buf + 70, buf + 22, 16);
        memset(buf + 86, 0, 10); buf[96] = 0xff; buf[97] = 0xff;
        buf[98] = 127; buf[99] = 0; buf[100] = 0; buf[101] = 6;
        put_u16be(buf + 102, 55556);
        put_u16be(buf + 104, 4445);
        feed(buf, 110, 0, 4);
    }

    /* PAWS / timestamp wraparound & overlapping OOO/SACK segment floods */
    uint32_t seq_deltas[] = {
        0u, 1u, 0xffffffffu, 0x80000000u, 0x7fffffffu,
        10u, 50u, 100u, 500u, 1448u, 4096u, 32768u, 65535u, 65536u
    };
    uint32_t ts_vals[] = {0u, 1u, 99u, 100u, 101u, 0x7fffffffu, 0x80000000u, 0xfffffffeu, 0xffffffffu};
    for (size_t si = 0; si < sizeof(seq_deltas)/sizeof(seq_deltas[0]); si++) {
        for (size_t ti = 0; ti < sizeof(ts_vals)/sizeof(ts_vals[0]); ti++) {
            memset(buf, 0x41, 256);
            uint32_t off = build_v4_base(buf, 5, 132, 6, 0);
            put_u16be(buf + off, 55555); put_u16be(buf + off + 2, 4444);
            put_u32be(buf + off + 4, 0x20000000u + seq_deltas[si]);
            put_u32be(buf + off + 8, 0x30000000u + (si * 64u));
            buf[off + 12] = 0x80;
            buf[off + 13] = (ti == 0 ? 0x11 : 0x18);
            put_u16be(buf + off + 14, (uint16_t)(ti * 1024));
            buf[off + 20] = 1; buf[off + 21] = 1;
            buf[off + 22] = 8; buf[off + 23] = 10;
            put_u32be(buf + off + 24, ts_vals[ti]);
            put_u32be(buf + off + 28, 50u + ti);
            feed(buf, off + 112, 0, 6);

            memset(buf, 0x42, 256);
            build_v6_base(buf, 112, 6, 64);
            put_u16be(buf + 54, 55556); put_u16be(buf + 56, 4445);
            put_u32be(buf + 58, 0x40000000u + seq_deltas[si]);
            put_u32be(buf + 62, 0x50000000u + (si * 64u));
            buf[66] = 0xc0;
            buf[67] = 0x10;
            put_u16be(buf + 68, 32768);
            buf[74] = 8; buf[75] = 10;
            put_u32be(buf + 76, ts_vals[ti]);
            put_u32be(buf + 80, 10u + ti);
            buf[84] = 5; buf[85] = 18;
            put_u32be(buf + 86, 0x50000100u);
            put_u32be(buf + 90, 0x50000200u);
            put_u32be(buf + 94, 0x50000180u);
            put_u32be(buf + 98, 0x50000300u);
            feed(buf, 166, 0, 6);
        }
    }
}

static void run_prng_fuzz(uint8_t *buf, uint32_t iterations) {
    uint8_t tmpl[7][128];
    uint32_t tlen[7];
    memset(tmpl, 0, sizeof(tmpl));

    build_eth(tmpl[0], 0x0806);
    put_u16be(tmpl[0] + 14, 1); put_u16be(tmpl[0] + 16, 0x0800);
    tmpl[0][18] = 6; tmpl[0][19] = 4; put_u16be(tmpl[0] + 20, 1);
    memcpy(tmpl[0] + 22, PEER_MAC, 6); memcpy(tmpl[0] + 28, PEER_IP4, 4);
    memcpy(tmpl[0] + 38, GUEST_IP4, 4);
    tlen[0] = 42;

    {
        uint32_t off = build_v4_base(tmpl[1], 5, 80, 6, 0);
        put_u16be(tmpl[1] + off, 55555); put_u16be(tmpl[1] + off + 2, 4444);
        put_u32be(tmpl[1] + off + 4, 0x20000000u); put_u32be(tmpl[1] + off + 8, 0x30000000u);
        tmpl[1][off + 12] = 0x80; tmpl[1][off + 13] = 0x10;
        tlen[1] = off + 60;
    }
    {
        uint32_t off = build_v4_base(tmpl[2], 5, 60, 17, 0);
        put_u16be(tmpl[2] + off, 43210); put_u16be(tmpl[2] + off + 2, 53);
        put_u16be(tmpl[2] + off + 4, 40);
        tlen[2] = off + 40;
    }
    {
        uint32_t off = build_v4_base(tmpl[3], 5, 48, 1, 0);
        tmpl[3][off] = 8; tmpl[3][off + 1] = 0;
        tlen[3] = off + 28;
    }
    {
        build_v6_base(tmpl[4], 60, 6, 64);
        put_u16be(tmpl[4] + 54, 55556); put_u16be(tmpl[4] + 56, 4445);
        put_u32be(tmpl[4] + 58, 0x40000000u); put_u32be(tmpl[4] + 62, 0x50000000u);
        tmpl[4][66] = 0x80; tmpl[4][67] = 0x10;
        tlen[4] = 114;
    }
    {
        build_v6_base(tmpl[5], 40, 17, 64);
        put_u16be(tmpl[5] + 54, 43210); put_u16be(tmpl[5] + 56, 5354);
        put_u16be(tmpl[5] + 58, 40);
        tlen[5] = 94;
    }
    {
        build_v6_base(tmpl[6], 56, 58, 255);
        tmpl[6][54] = 134; tmpl[6][55] = 0; put_u16be(tmpl[6] + 60, 1800);
        tmpl[6][70] = 3; tmpl[6][71] = 4; tmpl[6][72] = 64; tmpl[6][73] = 0xc0;
        tlen[6] = 110;
    }

    for (uint32_t i = 0; i < iterations; i++) {
        uint64_t r = xorshift64();
        uint32_t mode = (uint32_t)(r & 7u);
        uint32_t len;
        if (mode == 0) {
            len = (uint32_t)((r >> 8) % 2049u);
            for (uint32_t j = 0; j < len; j += 8) {
                uint64_t v = xorshift64();
                uint32_t rem = len - j;
                memcpy(buf + j, &v, rem < 8 ? rem : 8);
            }
            if ((r & 16u) && len >= 14) {
                uint16_t ets[3] = {0x0800, 0x0806, 0x86dd};
                put_u16be(buf + 12, ets[(r >> 24) % 3]);
            }
        } else {
            uint32_t ti = (uint32_t)((r >> 4) % 7u);
            len = tlen[ti];
            memcpy(buf, tmpl[ti], len);
            if ((r & 0x100u) && len < 1600) {
                uint32_t grow = (uint32_t)((r >> 12) % 1400u);
                for (uint32_t j = len; j < len + grow; j += 8) {
                    uint64_t v = xorshift64();
                    uint32_t rem = len + grow - j;
                    memcpy(buf + j, &v, rem < 8 ? rem : 8);
                }
                len += grow;
            }
            uint32_t flips = 1u + (uint32_t)((r >> 20) & 7u);
            for (uint32_t k = 0; k < flips && len > 14; k++) {
                uint64_t m = xorshift64();
                uint32_t pos = 14u + (uint32_t)(m % (len - 14u));
                if (m & 1u) {
                    buf[pos] ^= (uint8_t)(1u << ((m >> 8) & 7u));
                } else if (m & 2u) {
                    buf[pos] = (uint8_t)(m >> 16);
                } else {
                    static const uint8_t specials[] = {0, 1, 2, 4, 5, 8, 15, 20, 60, 128, 255};
                    buf[pos] = specials[(m >> 24) % sizeof(specials)];
                }
            }
            if ((r & 0x200u) && len > 0) {
                len = (uint32_t)(xorshift64() % len);
            }
        }
        uint32_t force_cookies = ((i & 63u) == 0) ? 1u : 0u;
        feed(buf, len, force_cookies, 7);
    }
}

static void on_alarm(int sig) {
    (void)sig;
    const char *msg = "FUZZ TIMEOUT: possible infinite loop in kernel/net.lxl\\n";
    (void)write(STDERR_FILENO, msg, strlen(msg));
    _exit(97);
}

int main(void) {
    signal(SIGALRM, on_alarm);
    alarm(60);

    int pfd[2];
    assert(pipe(pfd) == 0);
    pid_t pid = fork();
    assert(pid >= 0);
    if (pid == 0) {
        close(pfd[0]);
        dup2(pfd[1], STDERR_FILENO);
        close(pfd[1]);
        volatile int32_t r = fuzzTriggerBoundsTrap(9);
        (void)r;
        _exit(0);
    }
    close(pfd[1]);
    char pbuf[256];
    ssize_t pn = read(pfd[0], pbuf, sizeof(pbuf) - 1);
    close(pfd[0]);
    pbuf[pn > 0 ? pn : 0] = '\\0';
    int status = 0;
    assert(waitpid(pid, &status, 0) == pid);
    assert(WIFEXITED(status) && WEXITSTATUS(status) == 98);
    assert(strstr(pbuf, "FUZZ KERNEL PANIC: index out of range") != NULL);
    printf("PASS fuzz bounds-check guard active (exit=98)\\n");

    uint8_t *ram = mmap(NULL, RAM_BYTES, PROT_READ | PROT_WRITE,
                        MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    assert(ram != MAP_FAILED);

    assert(fuzzInit(&g_state, (uint64_t)(uintptr_t)ram) == 0);
    assert(fuzzSetupSockets(&g_state) == 0);

    uint8_t *buf = calloc(1, 4096);
    assert(buf != NULL);

    run_deterministic_corpus(buf);
    run_prng_fuzz(buf, 52000u);

    int64_t leaked = fuzzCleanup(&g_state);
    assert(leaked == 0);

    free(buf);
    munmap(ram, RAM_BYTES);

    printf("PASS net_packet_fuzz: %zu total frames "
           "(eth=%zu arp=%zu ipv4=%zu ipv6=%zu icmp_ndp=%zu udp_dns=%zu tcp=%zu prng=%zu), "
           "0 panics, 0 loops, 0 leaked frames\\n",
           g_total_frames,
           g_phase_counts[0], g_phase_counts[1], g_phase_counts[2], g_phase_counts[3],
           g_phase_counts[4], g_phase_counts[5], g_phase_counts[6], g_phase_counts[7]);
    return 0;
}
"""


def find_one(pattern: str, text: str, label: str) -> str:
    matches = sorted(set(re.findall(pattern, text)))
    if len(matches) != 1:
        raise RuntimeError(f"Expected 1 match for {label} ({pattern}), got {matches}")
    return matches[0]


def main() -> int:
    if not LXLC.exists():
        print(f"FAIL: compiler not found at {LXLC}", file=sys.stderr)
        return 1

    lib_dir = KERNEL_POC / "lib"
    env = os.environ.copy()
    env.setdefault("LXL_LIB", str(REPO_ROOT / "lexell" / "lib"))
    env["LXL_CHECK"] = "1"

    with tempfile.TemporaryDirectory(prefix="lxl-net-fuzz-") as tmp:
        tmpdir = Path(tmp)
        for src in (KERNEL_POC / "kernel").glob("*.lxl"):
            shutil.copy2(src, tmpdir / src.name)
        harness = tmpdir / "fuzz_net.lxl"
        harness.write_text(FUZZ_HARNESS_LXL)

        emit = subprocess.run(
            [str(LXLC), str(harness), "--kernel", "--emit-c", "-L", str(lib_dir)],
            capture_output=True, text=True, env=env, check=False,
        )
        if emit.returncode != 0:
            print(f"FAIL: lxlc failed:\n{emit.stderr}", file=sys.stderr)
            return 1

        c_src = emit.stdout
        if "rt_kernel_panic" not in c_src:
            print("FAIL: emitted C lacks rt_kernel_panic bounds checks", file=sys.stderr)
            return 1

        state_type = find_one(r"\bstruct\s+(S\d+_[A-Za-z0-9_]*FuzzState)\b", c_src, "FuzzState")
        c_src = re.sub(
            r"static inline uint8_t lxl_inb\(uint16_t port\)\s*\{[^}]*\}",
            "static inline uint8_t lxl_inb(uint16_t port) { (void)port; return 0; }",
            c_src,
        )
        c_src = re.sub(
            r"static inline void lxl_outb\(uint16_t port, uint8_t val\)\s*\{[^}]*\}",
            "static inline void lxl_outb(uint16_t port, uint8_t val) { (void)port; (void)val; }",
            c_src,
        )

        driver = (
            HOST_C_DRIVER
            .replace("__STATE_TYPE__", state_type)
            .replace("__FN_INIT__", find_one(r"\b(f\d+_fuzz_net_fuzzInit)\b", c_src, "fuzzInit"))
            .replace("__FN_SETUP__", find_one(r"\b(f\d+_fuzz_net_fuzzSetupSockets)\b", c_src, "fuzzSetupSockets"))
            .replace("__FN_RX__", find_one(r"\b(f\d+_fuzz_net_fuzzRx)\b", c_src, "fuzzRx"))
            .replace("__FN_TICK__", find_one(r"\b(f\d+_fuzz_net_fuzzTickAndDrain)\b", c_src, "fuzzTickAndDrain"))
            .replace("__FN_CLEANUP__", find_one(r"\b(f\d+_fuzz_net_fuzzCleanup)\b", c_src, "fuzzCleanup"))
            .replace("__FN_TRAP__", find_one(r"\b(f\d+_fuzz_net_fuzzTriggerBoundsTrap)\b", c_src, "fuzzTriggerBoundsTrap"))
        )
        combined_c = tmpdir / "fuzz_net_host.c"
        combined_c.write_text(c_src + "\n" + driver)

        host_bin = tmpdir / "fuzz_net_host"
        cc_res = subprocess.run(
            [CC, "-std=gnu11", "-O2", "-Wall", "-Wextra", "-Wno-unused-function",
             str(combined_c), "-o", str(host_bin)],
            capture_output=True, text=True, check=False,
        )
        if cc_res.returncode != 0:
            print(f"FAIL: host C compile failed:\n{cc_res.stderr}", file=sys.stderr)
            return 1

        run_res = subprocess.run([str(host_bin)], env=env, check=False, timeout=90)
        return run_res.returncode


if __name__ == "__main__":
    sys.exit(main())
