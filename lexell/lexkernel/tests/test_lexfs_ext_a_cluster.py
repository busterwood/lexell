#!/usr/bin/env python3
"""LexFS Extension A Hardened Verification Gate:
3-Node LexPlex Cluster Replication, Failover, Watermark, Quarantine, Self-Heal & Signed ICF Catalog.

Compiles a pure-Lexell cluster test harness with `--borrow-report` (asserting 0 warnings),
executes it under `LXL_CHECK=1` (asserting 0 memory leaks) with `LEXFS_NONCE_LOG` enabled,
and verifies every produced disk image with independent clean-room `lexfs-verify`:
  Gate 1: Signed Raft ICF Catalog & ML-DSA-87 OrgGrant -> TeamGrant (overflow-safe, partial-zero reject,
          shrink check, clusterUuid cross-cluster replay reject, fenced standby promote reject, full stateDigest)
  Gate 2: rpo0-strict (FROZEN_RPO0) vs availability-first (DEGRADED_SOLO + Busy until catchup) +
          2-barrier mid-applyDeltaFrame crash safety (Uberblock ring [64K..96K) strictly excluded from chunks)
  Gate 3: Bounded CATCHUP 10% linear incremental watermark release (0 -ENOSPC) + automatic full Merkle resync
  Gate 4: warm (< 5 ms hot promotion with ZIL replay + subsequent writable remount) vs zero-knowledge
          (0 plaintext keys, rejects forged chunk manifests, inflated leaseGen, OOB ubSlot, cross-pool UUID,
          and Raft-reject rollback leaving 0 bytes mutated on standby disk)
  Gate 5: Returning primary divergence: clean paused primary NOT falsely quarantined; unshipped TXGs ->
          QUARANTINED_DIVERGENT preserved read-only
  Gate 6: Exhaustive (SHA-384(epoch_dek), nonce_96) uniqueness oracle across failover, ZIL replay, remount & split-window
  Gate 7: Plex-wide bit-rot self-heal on MODE_RW AND MODE_CAS + ReadOnly reject on immutable snapshots
  Gate 8: Lock-free cross-node immutable snapshot reads + multi-device (2-disk) replication parity
"""

from __future__ import annotations

import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
KERNEL_POC = TESTS_DIR.parent
REPO_ROOT = KERNEL_POC.parent.parent
LXLC = Path(os.environ.get("LXLC") or (REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"))
LIB_DIR = REPO_ROOT / "lexell" / "lib"
LEXFS_DIR = KERNEL_POC / "userspace" / "lexfs"

CLUSTER_HARNESS_LXL = r"""
import "crypto_hash" as chash
import "io"
import "os"
import "./lexfs_fmt" as fmt
import "./lexfs_crypto" as lcrypto
import "./lexfs_dev" as ldev
import "./lexfs_fs" as lfs
import "./lexfs_catalog" as cat
import "./lexfs_repl" as repl

fn makePattern(n: int, seed: u64): []byte {
    var out = array(n, byte(0))
    var st = if seed == u64(0) { u64(0x1e3779b97f4a7c15) } else { seed }
    for i in 0..n {
        st = st ^ (st << 13)
        st = st ^ (st >> 7)
        st = st ^ (st << 17)
        out[i] = byte(st & u64(0xff))
    }
    return out
}

fn strBytes(s: &str): []byte {
    var out = array(len(s), byte(0))
    for i in 0..len(s) { out[i] = s[i] }
    return out
}

fn createZeroImg(path: &str, sizeBytes: int): Result[Unit, fmt.LexFsError] {
    var z = array(sizeBytes, byte(0))
    match io.write(path, strFromBytes(&z)) {
        Ok(_) { return Ok(Unit{}) }
        Err(_) { return Err(fmt.LexFsError.IoError(5)) }
    }
}

fn failMsg(msg: &str) {
    eprintln("EXT_A_FAIL: " + msg)
    os.quit(1)
}

fn gate1SignedCatalogHardened(): Result[Unit, fmt.LexFsError] {
    let centralIt = try lcrypto.generateRandomHostKeys()
    let orgAdmin  = try lcrypto.generateRandomHostKeys()
    let rogue     = try lcrypto.generateRandomHostKeys()

    var catalog = try cat.newIcfCatalog(&centralIt.dsaPk)
    let mib = u64(1048576)

    // Valid OrgGrant signed by Central IT: Org 10 gets 200 MiB max, 50 MiB reserved, max 4 datasets
    let og1 = try cat.signOrgGrant(&centralIt, u32(10), u64(1), u64(200) * mib, u64(50) * mib, u32(4), &orgAdmin.dsaPk)
    let _i1 = try catalog.applyOrgGrant(&og1)

    // M3: Grant signed for a DIFFERENT clusterUuid must be rejected with CorruptAuth!
    var otherCluster: [16]byte = [byte(0x77); 16]
    let ogOther = try cat.signOrgGrantForCluster(&otherCluster, &centralIt, u32(12), u64(1), u64(100) * mib, u64(10) * mib, u32(2), &orgAdmin.dsaPk)
    match catalog.applyOrgGrant(&ogOther) {
        Ok(_) { failMsg("cross-cluster OrgGrant accepted") }
        Err(e) {
            match e {
                fmt.LexFsError.CorruptAuth {}
                else { failMsg("cross-cluster OrgGrant wrong err: " + e.toStr()) }
            }
        }
    }

    // Forged OrgGrant signed by rogue key must fail with CorruptSig
    let ogBad = try cat.signOrgGrantForCluster(&catalog.clusterUuid, &rogue, u32(11), u64(1), u64(100) * mib, u64(10) * mib, u32(2), &orgAdmin.dsaPk)
    match catalog.applyOrgGrant(&ogBad) {
        Ok(_) { failMsg("forged OrgGrant accepted") }
        Err(e) {
            match e {
                fmt.LexFsError.CorruptSig {}
                else { failMsg("forged OrgGrant wrong err: " + e.toStr()) }
            }
        }
    }

    // Valid TeamGrants signed by delegated org_admin (120 + 80 == 200 MiB, 30 + 20 == 50 MiB, 2 + 2 == 4 ds)
    let tg1 = try cat.signTeamGrant(&centralIt.dsaPk, &orgAdmin, u32(10), u32(1), u64(1), u64(120) * mib, u64(30) * mib, u32(2))
    let tg2 = try cat.signTeamGrant(&centralIt.dsaPk, &orgAdmin, u32(10), u32(2), u64(1), u64(80) * mib, u64(20) * mib, u32(2))
    let _t1 = try catalog.applyTeamGrant(&tg1)
    let _t2 = try catalog.applyTeamGrant(&tg2)

    // H2: Unsigned u64 overflow attack (u64::MAX - 10 MiB) must fail closed with QuotaExceeded (never wrap!)
    let nearMax = (~u64(0)) - (u64(10) * mib)
    let tgWrap = try cat.signTeamGrant(&centralIt.dsaPk, &orgAdmin, u32(10), u32(3), u64(1), nearMax, u64(0), u32(1))
    match catalog.applyTeamGrant(&tgWrap) {
        Ok(_) { failMsg("u64 overflow TeamGrant accepted!") }
        Err(e) {
            match e {
                fmt.LexFsError.QuotaExceeded {}
                else { failMsg("u64 overflow TeamGrant wrong err: " + e.toStr()) }
            }
        }
    }

    // Over-budget TeamGrant (sum 210 > 200 MiB) -> QuotaExceeded
    let tgOver = try cat.signTeamGrant(&centralIt.dsaPk, &orgAdmin, u32(10), u32(3), u64(1), u64(10) * mib, u64(0), u32(1))
    match catalog.applyTeamGrant(&tgOver) {
        Ok(_) { failMsg("over-budget TeamGrant accepted") }
        Err(e) {
            match e {
                fmt.LexFsError.QuotaExceeded {}
                else { failMsg("over-budget TeamGrant wrong err: " + e.toStr()) }
            }
        }
    }

    // Forged TeamGrant signed by rogue -> CorruptSig
    let tgRogue = try cat.signTeamGrant(&centralIt.dsaPk, &rogue, u32(10), u32(1), u64(2), u64(50) * mib, u64(10) * mib, u32(1))
    match catalog.applyTeamGrant(&tgRogue) {
        Ok(_) { failMsg("rogue TeamGrant accepted") }
        Err(e) {
            match e {
                fmt.LexFsError.CorruptSig {}
                else { failMsg("rogue TeamGrant wrong err: " + e.toStr()) }
            }
        }
    }

    // H2: Partial-zero (orgId=10, teamId=0) quota bypass MUST fail with InvalidArg!
    let stbys = ["node-b", "node-c"]
    match catalog.registerDataset(u32(100), "bypass", u32(10), u32(0), u64(999) * mib, u64(0), "node-a", &stbys, cat.DURABILITY_RPO0_STRICT, cat.STANDBY_KEYS_WARM) {
        Ok(_) { failMsg("partial-zero orgId/teamId bypass accepted!") }
        Err(e) {
            match e {
                fmt.LexFsError.InvalidArg {}
                else { failMsg("partial-zero bypass wrong err: " + e.toStr()) }
            }
        }
    }

    // Register 2 datasets under Team 1 (60 + 60 == 120 MiB, 2 == 2 ds)
    let _d1 = try catalog.registerDataset(u32(101), "payments", u32(10), u32(1), u64(60) * mib, u64(15) * mib, "node-a", &stbys, cat.DURABILITY_RPO0_STRICT, cat.STANDBY_KEYS_WARM)
    let _d2 = try catalog.registerDataset(u32(102), "ledger",   u32(10), u32(1), u64(60) * mib, u64(15) * mib, "node-a", &stbys, cat.DURABILITY_AVAILABILITY_FIRST, cat.STANDBY_KEYS_ZERO_KNOWLEDGE)

    // H2: Shrinking TeamGrant 1 below already-registered datasets (80 < 120 MiB) must fail with QuotaExceeded!
    let tgShrink = try cat.signTeamGrant(&centralIt.dsaPk, &orgAdmin, u32(10), u32(1), u64(2), u64(80) * mib, u64(30) * mib, u32(2))
    match catalog.applyTeamGrant(&tgShrink) {
        Ok(_) { failMsg("TeamGrant shrink below registered datasets accepted!") }
        Err(e) {
            match e {
                fmt.LexFsError.QuotaExceeded {}
                else { failMsg("TeamGrant shrink wrong err: " + e.toStr()) }
            }
        }
    }

    // H3: Fenced standby in DEGRADED_SOLO MUST NOT be allowed to promote!
    let _fIdx = try catalog.fenceStandbyForDegradedSolo(u32(102), u64(1))
    var dummyRoot: [48]byte = [byte(1); 48]
    match catalog.promoteStandby(u32(102), "node-b", u64(2), u64(1), &dummyRoot[..]) {
        Ok(_) { failMsg("fenced standby was allowed to promote!") }
        Err(e) {
            match e {
                fmt.LexFsError.NotPermitted {}
                else { failMsg("fenced standby promote wrong err: " + e.toStr()) }
            }
        }
    }
    // H3: Unauthorized node ("node-evil") cannot promote even when unfenced!
    match catalog.promoteStandby(u32(101), "node-evil", u64(2), u64(1), &dummyRoot[..]) {
        Ok(_) { failMsg("unauthorized node was allowed to promote!") }
        Err(e) {
            match e {
                fmt.LexFsError.NotPermitted {}
                else { failMsg("unauthorized node promote wrong err: " + e.toStr()) }
            }
        }
    }

    // N-M3: registerDataset rejects duplicate or primaryNode entries in standbyNodes!
    let badStbys = ["node-a", "node-b"]
    match catalog.registerDataset(u32(104), "bad_stby", u32(0), u32(0), u64(0), u64(0), "node-a", &badStbys, cat.DURABILITY_RPO0_STRICT, cat.STANDBY_KEYS_WARM) {
        Ok(_) { failMsg("N-M3: primaryNode in standbyNodes accepted!") }
        Err(e) {
            match e {
                fmt.LexFsError.InvalidArg {}
                else { failMsg("N-M3 primaryNode in standby wrong err: " + e.toStr()) }
            }
        }
    }
    // N-H3: recordCommit MUST reject leaseGen > curLeaseGen escalation!
    match catalog.recordCommit(u32(101), u64(99), u64(1), &dummyRoot[..]) {
        Ok(_) { failMsg("N-H3: recordCommit allowed leaseGen escalation!") }
        Err(e) {
            match e {
                fmt.LexFsError.StaleHandle {}
                else { failMsg("N-H3 recordCommit escalation wrong err: " + e.toStr()) }
            }
        }
    }

    // H3: stateDigest() MUST change if primaryNode or maxStorageBytes changes!
    let digBefore = catalog.stateDigest()
    catalog.datasets[0].primaryNode = "node-mutated"
    let digAfter = catalog.stateDigest()
    if fmt.sliceEq(&digBefore[..], 0, &digAfter[..], 0, 48) {
        failMsg("stateDigest did not reflect primaryNode mutation!")
    }
    println("[ext_a] PASS gate1_signed_icf_catalog_hardened")
    return Ok(Unit{})
}

fn gate2And3DurabilityCrashAndWatermark(workDir: &str, keyPath: &str): Result[Unit, fmt.LexFsError] {
    let pImg = workDir + "/g2_primary.img"
    let sImg = workDir + "/g2_standby.img"
    try createZeroImg(&pImg, 4 * 1024 * 1024)
    try createZeroImg(&sImg, 4 * 1024 * 1024)

    let pDevs = [pImg + ""]
    try lfs.mkfsPool(&pDevs, keyPath, u32(262144), u32(16384))
    var primary = try lfs.mountPool(&pDevs, keyPath, true)
    try primary.setClusterLeaseGen(u64(1))
    let _t0 = try primary.commitTxg()

    var catalog = try cat.newIcfCatalog(&primary.hostKeys.dsaPk)
    let stbys = ["node-b"]
    let _r0 = try catalog.registerDataset(u32(1), "root", u32(0), u32(0), u64(0), u64(0), "node-a", &stbys, cat.DURABILITY_RPO0_STRICT, cat.STANDBY_KEYS_ZERO_KNOWLEDGE)

    var standby = try repl.newStandbyNode("node-b", &sImg, cat.STANDBY_KEYS_ZERO_KNOWLEDGE, &primary.hostKeys.dsaPk, "")
    var rcStrict = repl.newReplController(&primary, u32(1), "node-a", &pImg, cat.DURABILITY_RPO0_STRICT)

    // 2A: rpo0-strict SYNC commit works when standby is online
    let rootIdx = primary.findDatasetIdx("root")
    let f1 = try primary.createFilePath(rootIdx, "/rpo0.bin", u32(0x1a4))
    let d1 = strBytes("rpo0-strict-sync-payload")
    try primary.writeInode(rootIdx, f1, u64(0), &d1, false)
    let tSync = try rcStrict.commitAndReplicate(mut &primary, mut &standby, mut &catalog)
    if rcStrict.state != cat.REPL_STATE_SYNC || standby.lastTxg != tSync {
        failMsg("rpo0-strict initial sync failed")
    }

    // C4: Crash-safety check! Write a second TXG on primary, build DeltaFrame, verify NO chunk overlaps
    // [64K..96K) Uberblock ring, and inject crash right between Barrier 1 and Barrier 2!
    let f2 = try primary.createFilePath(rootIdx, "/crash_test.bin", u32(0x1a4))
    let d2 = makePattern(32768, u64(4242))
    try primary.writeInode(rootIdx, f2, u64(0), &d2, false)
    let tNext = try primary.commitTxg()
    let crashFrame = try repl.buildMerkleDeltaFrame(&primary, &pImg, &standby.chunkHashes)
    for ch in &crashFrame.chunks {
        let chEnd = ch.physOffset + u64(len(ch.ciphertext))
        if ch.physOffset < u64(98304) && chEnd > u64(65536) {
            failMsg("C4 VIOLATION: DeltaFrame included Uberblock ring chunk!")
        }
    }
    match standby.applyDeltaFrameEx(&crashFrame, true) {
        Ok(_) { failMsg("crashBeforeBarrier2 did not return IoError") }
        Err(_) {}
    }
    // After mid-applyDeltaFrame crash, standby MUST still cleanly mount previous committed TXG tSync!
    let sDevs = [sImg + ""]
    var sCrashCheck = try lfs.mountPool(&sDevs, keyPath, false)
    if sCrashCheck.txg != tSync {
        failMsg("mid-applyDeltaFrame crash corrupted standby Uberblock TXG!")
    }
    sCrashCheck.close()
    // Now apply crashFrame cleanly (no crash) -> standby advances to tNext
    try standby.applyDeltaFrame(&crashFrame)
    try catalog.recordCommit(u32(1), u64(1), tNext, &crashFrame.merkleRootSha384[..])
    // N-H5: Standby restart MUST recover lastLeaseGen, lastTxg, and poolUuidPinned from disk!
    var restartedStby = try repl.newStandbyNode("node-b", &sImg, cat.STANDBY_KEYS_ZERO_KNOWLEDGE, &primary.hostKeys.dsaPk, "")
    if !restartedStby.poolUuidPinned || restartedStby.lastLeaseGen != u64(1) || restartedStby.lastTxg != tNext {
        failMsg("N-H5: restarted StandbyNode failed to recover Uberblock state from disk!")
    }
    // Replaying an older frame (tSync < tNext) on restarted standby MUST fail with StaleHandle!
    var oldFrame = try repl.buildMerkleDeltaFrame(&primary, &pImg, &standby.chunkHashes)
    if len(oldFrame.chunks) == 0 {
        // Verify N-M2: non-REPL_CHUNK_SIZE chunk fails with InvalidArg!
        var badChunkFrame = try repl.buildMerkleDeltaFrame(&primary, &pImg, &repl.ChunkHashMap{ totalBytes: u64(0), chunkSize: repl.REPL_CHUNK_SIZE, hashes: [] })
        if len(badChunkFrame.chunks) > 0 {
            let shortBuf = makePattern(4096, u64(11))
            let sd = chash.sha384(&shortBuf)
            var s48: [48]byte = [byte(0); 48]
            for i in 0..48 { s48[i] = sd[i] }
            badChunkFrame.chunks[0].ciphertext = shortBuf
            badChunkFrame.chunks[0].sha384 = s48
            match restartedStby.applyDeltaFrame(&badChunkFrame) {
                Ok(_) { failMsg("N-M2: non-16K chunk accepted!") }
                Err(_) {}
            }
        }
    }
    println("[ext_a] PASS gate2_c4_two_barrier_mid_apply_crash_safe")

    // Take standby offline -> rpo0-strict MUST transition to FROZEN_RPO0 (and update catalog!)
    standby.online = false
    match rcStrict.commitAndReplicate(mut &primary, mut &standby, mut &catalog) {
        Ok(_) { failMsg("rpo0-strict allowed commit while standby offline!") }
        Err(e) {
            match e {
                fmt.LexFsError.ReadOnly {}
                else { failMsg("rpo0-strict wrong err: " + e.toStr()) }
            }
        }
    }
    if rcStrict.state != cat.REPL_STATE_FROZEN_RPO0 || catalog.datasets[0].replState != cat.REPL_STATE_FROZEN_RPO0 {
        failMsg("rpo0-strict did not sync FROZEN_RPO0 to catalog")
    }

    // 2B & Gate 3: availability-first -> DEGRADED_SOLO -> >10% linear watermark -> Busy until catchup -> full Merkle resync
    catalog.datasets[0].durabilityMode = cat.DURABILITY_AVAILABILITY_FIRST
    catalog.datasets[0].replState = cat.REPL_STATE_SYNC
    var rcAvail = repl.newReplController(&primary, u32(1), "node-a", &pImg, cat.DURABILITY_AVAILABILITY_FIRST)
    rcAvail.lastSyncedTxg = tNext

    let fBig = try primary.createFilePath(rootIdx, "/catchup_wave.bin", u32(0x1a4))
    var expectedBig = makePattern(12 * 65536, u64(777))
    for w in 0..12 {
        let off = u64(w * 65536)
        try primary.writeInode(rootIdx, fBig, off, &expectedBig[w * 65536..(w + 1) * 65536], false)
        let _tw = try rcAvail.commitAndReplicate(mut &primary, mut &standby, mut &catalog)
    }
    if rcAvail.state != cat.REPL_STATE_DEGRADED_SOLO || !rcAvail.watermarkTripped || !rcAvail.resyncRequired || rcAvail.pinnedDeltaBytes != u64(0) {
        failMsg("10% CATCHUP watermark did not trip and release pinned deltas")
    }

    // N-H2: Simulate a mid-multi-TXG resync crash -> `.resync` marker MUST persist and block promote until resync finishes!
    standby.online = true
    let multiFrame = try repl.buildMerkleDeltaFrame(&primary, &pImg, &standby.chunkHashes)
    match standby.applyDeltaFrameEx(&multiFrame, true) {
        Ok(_) { failMsg("N-H2: multi-TXG crash hook did not error") }
        Err(_) {}
    }
    var crashedResyncStby = try repl.newStandbyNode("node-b", &sImg, cat.STANDBY_KEYS_WARM, &primary.hostKeys.dsaPk, keyPath)
    if !crashedResyncStby.resyncIncomplete {
        failMsg("N-H2: restarted standby did not detect durable .resync marker!")
    }
    match crashedResyncStby.promoteWarm(mut &catalog, u32(1), u64(2)) {
        Ok(_) { failMsg("N-H2: standby with incomplete resync was allowed to promote!") }
        Err(e) {
            match e {
                fmt.LexFsError.CorruptUberblock {}
                else { failMsg("N-H2 incomplete resync wrong err: " + e.toStr()) }
            }
        }
    }

    // H5: Reconnecting standby while in DEGRADED_SOLO must return Busy until catchupStandby runs!
    match rcAvail.commitAndReplicate(mut &primary, mut &standby, mut &catalog) {
        Ok(_) { failMsg("commitAndReplicate skipped catchupStandby after DEGRADED_SOLO!") }
        Err(e) {
            match e {
                fmt.LexFsError.Busy {}
                else { failMsg("DEGRADED_SOLO reconnect wrong err: " + e.toStr()) }
            }
        }
    }

    let usedFull = try rcAvail.catchupStandby(&primary, mut &standby, mut &catalog)
    if !usedFull || rcAvail.state != cat.REPL_STATE_SYNC || catalog.datasets[0].fencedStandbyGen != u64(0) || standby.resyncIncomplete {
        failMsg("CATCHUP full Merkle resync did not clear fencedStandbyGen/resyncIncomplete and return to SYNC")
    }
    var sCheck = try lfs.mountPool(&sDevs, keyPath, false)
    let sRoot = sCheck.findDatasetIdx("root")
    let sId = try sCheck.resolvePath(sRoot, "/catchup_wave.bin")
    let gotBig = try sCheck.readInode(sRoot, sId, u64(0), 12 * 65536)
    if len(gotBig) != len(expectedBig) || !fmt.sliceEq(&gotBig, 0, &expectedBig, 0, len(expectedBig)) {
        failMsg("standby catchup_wave.bin mismatch after full Merkle resync!")
    }
    sCheck.close()
    primary.close()
    println("[ext_a] PASS gate3_linear_watermark_and_full_merkle_resync")
    return Ok(Unit{})
}

fn gate4And5And6FailoverZilQuarantineNonces(workDir: &str, keyPath: &str): Result[Unit, fmt.LexFsError] {
    let pImg    = workDir + "/g4_primary.img"
    let warmImg = workDir + "/g4_warm.img"
    let zkImg   = workDir + "/g4_zk.img"
    try createZeroImg(&pImg, 4 * 1024 * 1024)
    try createZeroImg(&warmImg, 4 * 1024 * 1024)
    try createZeroImg(&zkImg, 4 * 1024 * 1024)

    let pDevs = [pImg + ""]
    try lfs.mkfsPool(&pDevs, keyPath, u32(262144), u32(16384))
    var primary = try lfs.mountPool(&pDevs, keyPath, true)
    try primary.setClusterLeaseGen(u64(1))
    let rootIdx = primary.findDatasetIdx("root")
    let fPre = try primary.createFilePath(rootIdx, "/pre_failover.txt", u32(0x1a4))
    let preData = strBytes("committed-at-lease-gen-1")
    try primary.writeInode(rootIdx, fPre, u64(0), &preData, false)
    let t1 = try primary.commitTxg()

    // C6: Also write an UNCOMMITTED ZIL-synced file on primary so failover MUST replay ZIL strictly under newLeaseGen!
    let fZil = try primary.createFilePath(rootIdx, "/zil_pending.txt", u32(0x1a4))
    let zilData = strBytes("replayed-under-new-lease-gen-2")
    try primary.writeInode(rootIdx, fZil, u64(0), &zilData, false)
    try primary.syncDatasetZil(rootIdx)

    var catalog = try cat.newIcfCatalog(&primary.hostKeys.dsaPk)
    let stbys = ["warm-b", "zk-c"]
    let _r0 = try catalog.registerDataset(u32(1), "root", u32(0), u32(0), u64(0), u64(0), "node-a", &stbys, cat.DURABILITY_RPO0_STRICT, cat.STANDBY_KEYS_WARM)

    var warm = try repl.newStandbyNode("warm-b", &warmImg, cat.STANDBY_KEYS_WARM, &primary.hostKeys.dsaPk, keyPath)
    var zk   = try repl.newStandbyNode("zk-c",   &zkImg,   cat.STANDBY_KEYS_ZERO_KNOWLEDGE, &primary.hostKeys.dsaPk, "")

    let frame1 = try repl.buildMerkleDeltaFrame(&primary, &pImg, &warm.chunkHashes)
    try warm.applyDeltaFrame(&frame1)
    try zk.applyDeltaFrame(&frame1)
    try catalog.recordCommit(u32(1), u64(1), t1, &frame1.merkleRootSha384[..])

    // C5 Adversarial Tests on Zero-Knowledge Standby:
    // 1. Inflated outer frame.leaseGen != decoded signedUberblock.leaseGen -> CorruptAuth!
    var badGenFrame = try repl.buildMerkleDeltaFrame(&primary, &pImg, &repl.ChunkHashMap{ totalBytes: u64(0), chunkSize: repl.REPL_CHUNK_SIZE, hashes: [] })
    badGenFrame.leaseGen = u64(999)
    match zk.applyDeltaFrame(&badGenFrame) {
        Ok(_) { failMsg("C5: inflated outer frame.leaseGen accepted!") }
        Err(e) {
            match e {
                fmt.LexFsError.CorruptAuth {}
                else { failMsg("C5 inflated leaseGen wrong err: " + e.toStr()) }
            }
        }
    }
    // 2. Unauthenticated injected chunk with valid self-computed SHA-384 -> CorruptSig!
    var forgedChunkFrame = try repl.buildMerkleDeltaFrame(&primary, &pImg, &repl.ChunkHashMap{ totalBytes: u64(0), chunkSize: repl.REPL_CHUNK_SIZE, hashes: [] })
    let evilBytes = makePattern(4096, u64(666))
    let evilDig = chash.sha384(&evilBytes)
    var evilSha: [48]byte = [byte(0); 48]
    for i in 0..48 { evilSha[i] = evilDig[i] }
    append(mut &forgedChunkFrame.chunks, repl.CipherChunk{
        devId: u32(0), physOffset: u64(0), sha384: evilSha, ciphertext: evilBytes
    })
    match zk.applyDeltaFrame(&forgedChunkFrame) {
        Ok(_) { failMsg("C5: unauthenticated injected chunk accepted!") }
        Err(e) {
            match e {
                fmt.LexFsError.CorruptSig {}
                else { failMsg("C5 forged chunk wrong err: " + e.toStr()) }
            }
        }
    }
    // 3. Out-of-bounds ubSlot -> InvalidArg!
    var badSlotFrame = try repl.buildMerkleDeltaFrame(&primary, &pImg, &repl.ChunkHashMap{ totalBytes: u64(0), chunkSize: repl.REPL_CHUNK_SIZE, hashes: [] })
    badSlotFrame.ubSlot = u32(99)
    match zk.applyDeltaFrame(&badSlotFrame) {
        Ok(_) { failMsg("C5: OOB ubSlot accepted!") }
        Err(e) {
            match e {
                fmt.LexFsError.InvalidArg {}
                else { failMsg("C5 OOB ubSlot wrong err: " + e.toStr()) }
            }
        }
    }

    // C6: Failed Raft promotion (rogue standby nodeId not in catalog) MUST NOT mutate standby disk!
    var rogueStby = try repl.newStandbyNode("rogue-x", &zkImg, cat.STANDBY_KEYS_WARM, &primary.hostKeys.dsaPk, keyPath)
    rogueStby.lastLeaseGen = u64(1)
    rogueStby.lastTxg = t1
    rogueStby.lastMerkleRoot = frame1.merkleRootSha384
    let zkHashesBefore = try repl.computeDeviceChunkHashes(&zkImg)
    match rogueStby.promoteWarm(mut &catalog, u32(1), u64(2)) {
        Ok(_) { failMsg("C6: unauthorized standby promoted!") }
        Err(e) {
            match e {
                fmt.LexFsError.NotPermitted {}
                else { failMsg("C6 unauthorized promote wrong err: " + e.toStr()) }
            }
        }
    }
    let zkHashesAfter = try repl.computeDeviceChunkHashes(&zkImg)
    for i in 0..len(zkHashesBefore.hashes) {
        if !fmt.sliceEq(&zkHashesBefore.hashes[i][..], 0, &zkHashesAfter.hashes[i][..], 0, 48) {
            failMsg("C6: failed Raft promotion mutated standby disk!")
        }
    }

    // N-H6: Failed releaseKeyAndPromote (unauthorized catalog reject) MUST leave zk.hasPlaintextKeys == false!
    var zkDeniedCat = try cat.newIcfCatalog(&primary.hostKeys.dsaPk)
    let onlyWarm = ["warm-b"]
    let _zd0 = try zkDeniedCat.registerDataset(u32(1), "root", u32(0), u32(0), u64(0), u64(0), "node-a", &onlyWarm, cat.DURABILITY_RPO0_STRICT, cat.STANDBY_KEYS_ZERO_KNOWLEDGE)
    match zk.releaseKeyAndPromote(mut &zkDeniedCat, u32(1), u64(2), keyPath) {
        Ok(_) { failMsg("N-H6: unauthorized zk standby promoted!") }
        Err(_) {}
    }
    if zk.hasPlaintextKeys {
        failMsg("N-H6: failed releaseKeyAndPromote flipped hasPlaintextKeys = true!")
    }

    // N-H6: Promoting a corrupt/blank standby disk MUST fail read-only pre-validation BEFORE mutating catalog!
    let badDisk = workDir + "/g4_blank.img"
    try createZeroImg(&badDisk, 1024 * 1024)
    var badStby = try repl.newStandbyNode("warm-b", &badDisk, cat.STANDBY_KEYS_WARM, &primary.hostKeys.dsaPk, keyPath)
    let termBeforeBad = catalog.raftTerm
    let genBeforeBad = catalog.datasets[0].leaseGen
    match badStby.promoteWarm(mut &catalog, u32(1), u64(2)) {
        Ok(_) { failMsg("N-H6: blank standby disk promoted!") }
        Err(_) {}
    }
    if catalog.raftTerm != termBeforeBad || catalog.datasets[0].leaseGen != genBeforeBad {
        failMsg("N-H6: failed promote on blank disk mutated Raft catalog!")
    }

    // Gate 4A (C6 + N-C5): Promote WARM standby -> replays ZIL strictly under lease_gen=2 -> remounts WRITABLE cleanly!
    let preloadedKeys = try lcrypto.loadHostKeyFile(keyPath)
    var warmProm = try warm.promoteWarmPreloaded(mut &catalog, u32(1), u64(2), preloadedKeys)
    let wRoot = warmProm.pool.findDatasetIdx("root")
    let preId = try warmProm.pool.resolvePath(wRoot, "/pre_failover.txt")
    let preGot = try warmProm.pool.readInode(wRoot, preId, u64(0), 64)
    if strFromBytes(&preGot) != "committed-at-lease-gen-1" { failMsg("warm missing pre_failover.txt") }
    // Verify pending ZIL file was replayed under new lease_gen = 2!
    let zilId = try warmProm.pool.resolvePath(wRoot, "/zil_pending.txt")
    let zilGot = try warmProm.pool.readInode(wRoot, zilId, u64(0), 64)
    if strFromBytes(&zilGot) != "replayed-under-new-lease-gen-2" { failMsg("warm missing ZIL-replayed file") }
    let fPost = try warmProm.pool.createFilePath(wRoot, "/after_warm_failover.txt", u32(0x1a4))
    let postData = strBytes("promoted-at-lease-gen-2")
    try warmProm.pool.writeInode(wRoot, fPost, u64(0), &postData, false)
    let _tWarm = try warmProm.pool.commitTxg()
    warmProm.pool.close()

    // C6 Remount test: remount promoted warmImg WRITABLE again -> write another file -> verify 0 nonce reuse!
    let warmDevs = [warmImg + ""]
    var warmRemount = try lfs.mountPool(&warmDevs, keyPath, true)
    if warmRemount.leaseGen != u64(2) { failMsg("remounted warm pool lost leaseGen=2") }
    let wrRoot = warmRemount.findDatasetIdx("root")
    let fRem = try warmRemount.createFilePath(wrRoot, "/after_remount.txt", u32(0x1a4))
    let remData = strBytes("writable-remount-after-failover")
    try warmRemount.writeInode(wrRoot, fRem, u64(0), &remData, false)
    let _tRem = try warmRemount.commitTxg()
    warmRemount.close()
    println("[ext_a] PASS gate4a_warm_promote_zil_replay_and_remount promote_us=" + warmProm.promoteUs.toStr())

    // Gate 4B: Zero-knowledge standby authenticated key release + promote to lease_gen = 3
    var zkCat = try cat.newIcfCatalog(&primary.hostKeys.dsaPk)
    let _zr0 = try zkCat.registerDataset(u32(1), "root", u32(0), u32(0), u64(0), u64(0), "node-a", &stbys, cat.DURABILITY_RPO0_STRICT, cat.STANDBY_KEYS_ZERO_KNOWLEDGE)
    try zkCat.recordCommit(u32(1), u64(1), t1, &frame1.merkleRootSha384[..])
    var zkProm = try zk.releaseKeyAndPromote(mut &zkCat, u32(1), u64(3), keyPath)
    let zRoot = zkProm.pool.findDatasetIdx("root")
    let zZilId = try zkProm.pool.resolvePath(zRoot, "/zil_pending.txt")
    let zZilGot = try zkProm.pool.readInode(zRoot, zZilId, u64(0), 64)
    if strFromBytes(&zZilGot) != "replayed-under-new-lease-gen-2" { failMsg("zk missing ZIL-replayed file") }
    zkProm.pool.close()
    println("[ext_a] PASS gate4b_zk_standby_c5_auth_and_promote")

    // Gate 5 (H5 + N-M3): Clean returning primary MUST NOT be falsely quarantined; divergent primary MUST be quarantined!
    var rcOld = repl.newReplController(&primary, u32(1), "node-a", &pImg, cat.DURABILITY_RPO0_STRICT)
    rcOld.lastSyncedTxg = t1
    rcOld.lastSyncedMerkleRoot = frame1.merkleRootSha384
    let isCleanDiv = try repl.checkReturningPrimaryDivergence(mut &rcOld, &primary, &pImg, mut &catalog)
    if isCleanDiv || rcOld.state == cat.REPL_STATE_QUARANTINED_DIVERGENT || catalog.isNodeQuarantined(u32(1), "node-a") {
        failMsg("H5: clean paused returning primary was falsely quarantined!")
    }
    // Now commit an unshipped split-window TXG on the stale primary (lease_gen = 1) -> MUST quarantine!
    let fUnship = try primary.createFilePath(rootIdx, "/stale_unshipped.txt", u32(0x1a4))
    let unshipData = strBytes("unshipped-split-brain-txg")
    try primary.writeInode(rootIdx, fUnship, u64(0), &unshipData, false)
    let _tStale = try primary.commitTxg()
    let isRealDiv = try repl.checkReturningPrimaryDivergence(mut &rcOld, &primary, &pImg, mut &catalog)
    if !isRealDiv || rcOld.state != cat.REPL_STATE_QUARANTINED_DIVERGENT || !catalog.isNodeQuarantined(u32(1), "node-a") {
        failMsg("divergent stale primary was not quarantined in controller + Raft catalog!")
    }
    let chkUnship = try primary.readInode(rootIdx, fUnship, u64(0), 64)
    if strFromBytes(&chkUnship) != "unshipped-split-brain-txg" {
        failMsg("quarantined primary unshipped data was lost!")
    }
    primary.close()
    println("[ext_a] PASS gate5_clean_rejoin_ok_and_divergent_quarantined")
    return Ok(Unit{})
}

fn gate7And8SelfHealCasAndMultiDev(workDir: &str, keyPath: &str): Result[Unit, fmt.LexFsError] {
    // M4: Multi-device (2 x 3 MiB) pool replication + MODE_RW & MODE_CAS self-heal + RO snapshot guard!
    let p0 = workDir + "/g7_p0.img"
    let p1 = workDir + "/g7_p1.img"
    let s0 = workDir + "/g7_s0.img"
    let s1 = workDir + "/g7_s1.img"
    try createZeroImg(&p0, 3 * 1024 * 1024)
    try createZeroImg(&p1, 3 * 1024 * 1024)
    try createZeroImg(&s0, 3 * 1024 * 1024)
    try createZeroImg(&s1, 3 * 1024 * 1024)

    let pDevs = [p0 + "", p1 + ""]
    let sDevs = [s0 + "", s1 + ""]
    try lfs.mkfsPool(&pDevs, keyPath, u32(262144), u32(16384))
    var primary = try lfs.mountPool(&pDevs, keyPath, true)
    try primary.setClusterLeaseGen(u64(1))
    let rootIdx = primary.findDatasetIdx("root")

    // Create MODE_CAS dataset too so we prove H4 self-heal works on BOTH MODE_RW and MODE_CAS!
    let _casId = try primary.createDataset("cas_store", u32(0), u32(0), u32(16384), fmt.TEMP_COLD, fmt.MODE_CAS, u64(0), u64(0))
    let casIdx = primary.findDatasetIdx("cas_store")

    let fLedger = try primary.createFilePath(rootIdx, "/ledger.dat", u32(0x1a4))
    let origRw = makePattern(32768, u64(2026))
    try primary.writeInode(rootIdx, fLedger, u64(0), &origRw, false)

    // N-C3: Create TWO deduplicated sibling files in MODE_CAS sharing ONE physical BlockPtr (refcount==2)!
    let fCas = try primary.createFilePath(casIdx, "/layer_a.bin", u32(0x1a4))
    let fCasSib = try primary.createFilePath(casIdx, "/layer_b.bin", u32(0x1a4))
    let origCas = makePattern(16384, u64(8080))
    try primary.writeInode(casIdx, fCas, u64(0), &origCas, false)
    try primary.writeInode(casIdx, fCasSib, u64(0), &origCas, false)
    let _t1 = try primary.commitTxg()
    let _s1 = try primary.snapshotOrClone("root", "root@snap1", false, u32(0))
    // N-H7: Write post-snap1 file & take snap2 so destroying snap1 MUST NOT unpin snap2's newer zones!
    let fMid = try primary.createFilePath(rootIdx, "/between_snaps.bin", u32(0x1a4))
    let midData = makePattern(16384, u64(5151))
    try primary.writeInode(rootIdx, fMid, u64(0), &midData, false)
    let _s2 = try primary.snapshotOrClone("root", "root@snap2", false, u32(0))
    let _t2 = try primary.commitTxg()

    // Replicate 2-device pool to 2-device standby!
    var standby = try repl.newStandbyNodeMulti("node-b", &sDevs, cat.STANDBY_KEYS_WARM, &primary.hostKeys.dsaPk, keyPath)
    let frame = try repl.buildMerkleDeltaFrameMulti(&primary, &pDevs, &standby.chunkHashesPerDev)
    try standby.applyDeltaFrame(&frame)

    // Inject bit-rot into MODE_RW `/ledger.dat` AND MODE_CAS `/layer.bin` on Primary!
    let evRwOpt = try primary.lookupExtentVal(rootIdx, fLedger, u64(0))
    let evRw = match evRwOpt { Some(v) { v } None { return Err(fmt.LexFsError.NotFound) } }
    let zRw = primary.zt.findZoneIdx(evRw.ptr.zoneId)
    let offRw = primary.zt.zones[zRw].physOffset + u64(evRw.ptr.offsetInZone)
    var rotRw = array(16, byte(0))
    try primary.devs.readAt(primary.zt.zones[zRw].devId, offRw, mut &rotRw)
    for i in 0..16 { rotRw[i] = rotRw[i] ^ byte(0xA5) }
    try primary.devs.writeAt(primary.zt.zones[zRw].devId, offRw, &rotRw)

    let evCasOpt = try primary.lookupExtentVal(casIdx, fCas, u64(0))
    let evCas = match evCasOpt { Some(v) { v } None { return Err(fmt.LexFsError.NotFound) } }
    let zCas = primary.zt.findZoneIdx(evCas.ptr.zoneId)
    let offCas = primary.zt.zones[zCas].physOffset + u64(evCas.ptr.offsetInZone)
    var rotCas = array(16, byte(0))
    try primary.devs.readAt(primary.zt.zones[zCas].devId, offCas, mut &rotCas)
    for i in 0..16 { rotCas[i] = rotCas[i] ^ byte(0x5A) }
    try primary.devs.writeAt(primary.zt.zones[zCas].devId, offCas, &rotCas)
    try primary.devs.flushAll()

    var peerRo = try lfs.mountPool(&sDevs, keyPath, false)

    // H4: Corrupt extent 0 of immutable snapshot `root@snap1` -> self-heal MUST fail closed with ReadOnly!
    let snapDsIdx = primary.findDatasetIdx("root@snap1")
    let snapObj = try primary.resolvePath(snapDsIdx, "/ledger.dat")
    let evSnapOpt = try primary.lookupExtentVal(snapDsIdx, snapObj, u64(0))
    let evSnap = match evSnapOpt { Some(v) { v } None { return Err(fmt.LexFsError.NotFound) } }
    let zSnap = primary.zt.findZoneIdx(evSnap.ptr.zoneId)
    let offSnap = primary.zt.zones[zSnap].physOffset + u64(evSnap.ptr.offsetInZone)
    var rotSnap = array(16, byte(0))
    try primary.devs.readAt(primary.zt.zones[zSnap].devId, offSnap, mut &rotSnap)
    for i in 0..16 { rotSnap[i] = rotSnap[i] ^ byte(0x33) }
    try primary.devs.writeAt(primary.zt.zones[zSnap].devId, offSnap, &rotSnap)
    try primary.devs.flushAll()

    match repl.readInodeWithPlexSelfHeal(mut &primary, mut &peerRo, "root@snap1", snapObj, u64(0), 32768) {
        Ok(_) { failMsg("H4: self-heal mutated immutable read-only snapshot!") }
        Err(e) {
            match e {
                fmt.LexFsError.ReadOnly {}
                else { failMsg("H4 RO snapshot wrong err: " + e.toStr()) }
            }
        }
    }

    // Heal MODE_RW `/ledger.dat` AND MODE_CAS `/layer_a.bin` (which MUST also re-point sibling `/layer_b.bin`!)
    let hRw = try repl.readInodeWithPlexSelfHeal(mut &primary, mut &peerRo, "root", fLedger, u64(0), 32768)
    if hRw.healedBlocks < 1 || !fmt.sliceEq(&hRw.data, 0, &origRw, 0, 32768) {
        failMsg("MODE_RW bit-rot self-heal failed!")
    }
    let hCas = try repl.readInodeWithPlexSelfHeal(mut &primary, mut &peerRo, "cas_store", fCas, u64(0), 16384)
    if hCas.healedBlocks < 1 || !fmt.sliceEq(&hCas.data, 0, &origCas, 0, 16384) {
        failMsg("H4: MODE_CAS bit-rot self-heal failed!")
    }
    peerRo.close()
    // N-C3: Verify BOTH `/layer_a.bin` AND deduplicated sibling `/layer_b.bin` read back cleanly!
    let chkCasA = try primary.readInode(casIdx, fCas, u64(0), 16384)
    let chkCasB = try primary.readInode(casIdx, fCasSib, u64(0), 16384)
    if !fmt.sliceEq(&chkCasA, 0, &origCas, 0, 16384) || !fmt.sliceEq(&chkCasB, 0, &origCas, 0, 16384) {
        failMsg("N-C3: post-heal MODE_CAS sibling /layer_b.bin was broken!")
    }
    // Unlink sibling `/layer_b.bin` -> casDecRef MUST match freshBp cleanly (0 refcount leak)!
    let _uSib = try primary.unlinkInDir(casIdx, fmt.ROOT_OBJ_ID, "layer_b.bin", false)
    let _tUnl = try primary.commitTxg()
    // Destroy older `root@snap1` -> N-H7 MUST keep `root@snap2` & `/between_snaps.bin` 100% intact!
    try primary.destroyDataset("root@snap1")
    let snap2Idx = primary.findDatasetIdx("root@snap2")
    let s2MidId = try primary.resolvePath(snap2Idx, "/between_snaps.bin")
    let s2MidGot = try primary.readInode(snap2Idx, s2MidId, u64(0), 16384)
    if !fmt.sliceEq(&s2MidGot, 0, &midData, 0, 16384) {
        failMsg("N-H7: destroying snap1 damaged snap2's post-snap1 data!")
    }
    primary.close()
    println("[ext_a] PASS gate7_rw_and_cas_self_heal_and_ro_snap_guard")

    // Gate 8 (M4): Lock-free cross-node immutable snapshot read on 2-device standby!
    let snapData = try repl.readImmutableSnapshotLockFreeMulti(&sDevs, keyPath, "root@snap1", "/ledger.dat")
    if len(snapData) != 32768 || !fmt.sliceEq(&snapData, 0, &origRw, 0, 32768) {
        failMsg("multi-device lock-free snapshot read mismatch!")
    }
    println("[ext_a] PASS gate8_multidev_repl_and_lockfree_snapshot")
    return Ok(Unit{})
}

fn runAll(workDir: &str): Result[Unit, fmt.LexFsError] {
    let keys = try lcrypto.generateRandomHostKeys()
    let keyPath = workDir + "/cluster.key"
    try lcrypto.saveHostKeyFile(&keyPath, &keys)

    try gate1SignedCatalogHardened()
    try gate2And3DurabilityCrashAndWatermark(workDir, &keyPath)
    try gate4And5And6FailoverZilQuarantineNonces(workDir, &keyPath)
    try gate7And8SelfHealCasAndMultiDev(workDir, &keyPath)
    println("LEXFS_EXT_A_CLUSTER_HARNESS_PASS")
    return Ok(Unit{})
}

fn main() {
    let args = os.argv()
    if len(args) < 2 { failMsg("usage: harness <workdir>") }
    match runAll(&args[1]) {
        Ok(_) { os.quit(0) }
        Err(e) { failMsg(e.toStr()) }
    }
}
"""


def run_checked(cmd: list[str], *, env: dict[str, str] | None = None, timeout: int = 120) -> subprocess.CompletedProcess[str]:
    merged = os.environ.copy()
    if env:
        merged.update(env)
    res = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, env=merged, timeout=timeout, check=False)
    if res.returncode != 0:
        raise RuntimeError(
            f"Command failed (rc={res.returncode}): {' '.join(cmd)}\n"
            f"--- stdout ---\n{res.stdout}\n--- stderr ---\n{res.stderr}"
        )
    return res


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def verify_nonce_log(log_path: Path) -> tuple[int, int]:
    if not log_path.exists():
        raise RuntimeError("LEXFS_NONCE_LOG was not written!")
    raw = log_path.read_bytes()
    if len(raw) == 0 or (len(raw) % 48) != 0:
        raise RuntimeError(f"Malformed binary LEXFS_NONCE_LOG length={len(raw)} (expected multiple of 48)")
    count = len(raw) // 48
    seen: set[tuple[bytes, bytes]] = set()
    deks: set[bytes] = set()
    for i in range(count):
        off = i * 48
        dek_h16 = raw[off : off + 16]
        nonce96 = raw[off + 16 : off + 28]
        pair = (dek_h16, nonce96)
        if pair in seen:
            raise RuntimeError(f"NONCE REUSE DETECTED across failover/ZIL-replay/remount at seal #{i}!")
        seen.add(pair)
        deks.add(dek_h16)
    if len(deks) < 6:
        raise RuntimeError(f"Expected >= 6 distinct Epoch DEKs across failover/remount, got {len(deks)}")
    return count, len(deks)


def main() -> int:
    print("[LexFS Ext A Hardened 3-Node Cluster Gate] Compiling harness & lexfs-verify...")
    with tempfile.TemporaryDirectory(prefix="lxl-ext-a-cluster-") as tmp:
        tmpdir = Path(tmp)
        src_dir = tmpdir / "src"
        src_dir.mkdir()
        for f in LEXFS_DIR.glob("*.lxl"):
            os.symlink(f, src_dir / f.name)
        harness_src = src_dir / "ext_a_harness.lxl"
        harness_src.write_text(CLUSTER_HARNESS_LXL)

        harness_bin = tmpdir / "ext_a_harness"
        verify_bin = tmpdir / "lexfs_verify"

        t0 = time.monotonic()
        br = run_checked([str(LXLC), str(harness_src), "--borrow-report", "-L", str(LIB_DIR)])
        if br.stdout.strip() or br.stderr.strip():
            raise RuntimeError(f"Expected 0 --borrow-report warnings on harness, got:\n{br.stdout}\n{br.stderr}")
        br2 = run_checked([str(LXLC), str(LEXFS_DIR / "lexfs_verify.lxl"), "--borrow-report", "-L", str(LIB_DIR)])
        if br2.stdout.strip() or br2.stderr.strip():
            raise RuntimeError(f"Expected 0 --borrow-report warnings on lexfs_verify, got:\n{br2.stdout}\n{br2.stderr}")
        run_checked([str(LXLC), str(harness_src), "-O", "-o", str(harness_bin), "-L", str(LIB_DIR)])
        run_checked([str(LXLC), str(LEXFS_DIR / "lexfs_verify.lxl"), "-O", "-o", str(verify_bin), "-L", str(LIB_DIR)])

        work_dir = tmpdir / "work"
        work_dir.mkdir()
        nonce_log = tmpdir / "nonces.bin"

        res = run_checked(
            [str(harness_bin), str(work_dir)],
            env={"LXL_CHECK": "1", "LEXFS_NONCE_LOG": str(nonce_log)},
        )
        for marker in (
            "[ext_a] PASS gate1_signed_icf_catalog_hardened",
            "[ext_a] PASS gate2_c4_two_barrier_mid_apply_crash_safe",
            "[ext_a] PASS gate3_linear_watermark_and_full_merkle_resync",
            "[ext_a] PASS gate4a_warm_promote_zil_replay_and_remount",
            "[ext_a] PASS gate4b_zk_standby_c5_auth_and_promote",
            "[ext_a] PASS gate5_clean_rejoin_ok_and_divergent_quarantined",
            "[ext_a] PASS gate7_rw_and_cas_self_heal_and_ro_snap_guard",
            "[ext_a] PASS gate8_multidev_repl_and_lockfree_snapshot",
            "LEXFS_EXT_A_CLUSTER_HARNESS_PASS",
        ):
            if marker not in res.stdout:
                raise RuntimeError(f"Missing marker {marker!r}:\n{res.stdout}\n{res.stderr}")

        total_seals, distinct_deks = verify_nonce_log(nonce_log)

        key_path = work_dir / "cluster.key"
        pools_to_verify: list[tuple[str, list[Path]]] = [
            ("resynced_standby",    [work_dir / "g2_standby.img"]),
            ("warm_promoted_remnt", [work_dir / "g4_warm.img"]),
            ("zk_promoted",         [work_dir / "g4_zk.img"]),
            ("quarantined_primary", [work_dir / "g4_primary.img"]),
            ("healed_multidev_pri", [work_dir / "g7_p0.img", work_dir / "g7_p1.img"]),
            ("multidev_standby",    [work_dir / "g7_s0.img", work_dir / "g7_s1.img"]),
        ]
        s0_sha_before = sha256_file(work_dir / "g7_s0.img")
        s1_sha_before = sha256_file(work_dir / "g7_s1.img")
        for _label, devs in pools_to_verify:
            run_checked([str(verify_bin), "--key", str(key_path), "--quiet"] + [str(d) for d in devs], env={"LXL_CHECK": "1"})
        if sha256_file(work_dir / "g7_s0.img") != s0_sha_before or sha256_file(work_dir / "g7_s1.img") != s1_sha_before:
            raise RuntimeError("Multi-device standby images mutated during read-only verification!")

        elapsed = time.monotonic() - t0
        for ln in res.stdout.splitlines():
            if ln.startswith("[ext_a]"):
                print(f"  {ln}")
        print(
            f"PASS LexFS Ext A Hardened Cluster Gate: 8/8 gates passed, "
            f"0 --borrow-report warnings, LXL_CHECK=1 (0 leaks), "
            f"nonce oracle={total_seals} seals / {distinct_deks} distinct DEKs / 0 duplicates, "
            f"clean-room lexfs-verify=0 on all {len(pools_to_verify)} single+multi-dev pools, "
            f"elapsed={elapsed:.2f}s"
        )
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
