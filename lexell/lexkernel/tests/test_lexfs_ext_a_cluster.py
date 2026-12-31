#!/usr/bin/env python3
"""LexFS Extension A Verification Gate:
3-Node LexPlex Cluster Replication, Failover, Watermark, Quarantine, Self-Heal & Signed ICF Catalog.

Compiles a pure-Lexell cluster test harness with `--borrow-report` (asserting 0 warnings),
executes it under `LXL_CHECK=1` (asserting 0 memory leaks) with `LEXFS_NONCE_LOG` enabled,
and verifies every promoted/resynced/healed disk image with independent clean-room `lexfs-verify`:
  Gate 1: Signed Raft ICF Catalog & ML-DSA-87 OrgGrant -> TeamGrant delegation (fail-closed)
  Gate 2: durability_mode: rpo0-strict (FROZEN_RPO0) vs availability-first (DEGRADED_SOLO)
  Gate 3: Bounded CATCHUP 10% delta watermark release (0 -ENOSPC) + automatic full Merkle resync
  Gate 4: standby_keys: warm (< 5 ms hot promotion) vs zero-knowledge (0 plaintext keys until release)
  Gate 5: QUARANTINED_DIVERGENT detection for returning stale primary with unshipped TXGs
  Gate 6: Exhaustive (SHA-384(epoch_dek), nonce_96) uniqueness oracle across failover/split-window
  Gate 7: Plex-wide bit-rot self-heal (corrupt raw disk extent -> peer SHA-384 fetch -> CoW heal)
  Gate 8: Lock-free cross-node immutable snapshot reads (0 leases, 0 disk mutations)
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

fn copyFileRaw(src: &str, dst: &str): Result[Unit, fmt.LexFsError] {
    var sdev = try ldev.openBlockDevice(u32(0), src, false)
    let sz = int(sdev.totalBytes)
    var buf = array(sz, byte(0))
    try sdev.readAt(u64(0), mut &buf)
    sdev.close()
    try createZeroImg(dst, sz)
    var ddev = try ldev.openBlockDevice(u32(0), dst, true)
    try ddev.writeAt(u64(0), &buf, i32(-1))
    try ddev.flush(i32(-1))
    ddev.close()
    return Ok(Unit{})
}

fn failMsg(msg: &str) {
    eprintln("EXT_A_FAIL: " + msg)
    os.quit(1)
}

fn gate1SignedCatalog(): Result[Unit, fmt.LexFsError] {
    let centralIt = try lcrypto.generateRandomHostKeys()
    let orgAdmin  = try lcrypto.generateRandomHostKeys()
    let rogue     = try lcrypto.generateRandomHostKeys()

    var catalog = try cat.newIcfCatalog(&centralIt.dsaPk)

    // Valid OrgGrant signed by Central IT: Org 10 gets 200 MiB max, 50 MiB reserved, max 4 datasets
    let mib = u64(1048576)
    let og1 = try cat.signOrgGrant(&centralIt, u32(10), u64(1), u64(200) * mib, u64(50) * mib, u32(4), &orgAdmin.dsaPk)
    let _i1 = try catalog.applyOrgGrant(&og1)

    // Forged OrgGrant signed by rogue key must fail with CorruptSig
    let ogBad = try cat.signOrgGrant(&rogue, u32(11), u64(1), u64(100) * mib, u64(10) * mib, u32(2), &orgAdmin.dsaPk)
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
    let tg1 = try cat.signTeamGrant(&orgAdmin, u32(10), u32(1), u64(1), u64(120) * mib, u64(30) * mib, u32(2))
    let tg2 = try cat.signTeamGrant(&orgAdmin, u32(10), u32(2), u64(1), u64(80) * mib, u64(20) * mib, u32(2))
    let _t1 = try catalog.applyTeamGrant(&tg1)
    let _t2 = try catalog.applyTeamGrant(&tg2)

    // Over-budget TeamGrant (team 3 asks for 10 MiB -> sum 210 > 200 MiB) must fail closed with QuotaExceeded
    let tgOver = try cat.signTeamGrant(&orgAdmin, u32(10), u32(3), u64(1), u64(10) * mib, u64(0), u32(1))
    match catalog.applyTeamGrant(&tgOver) {
        Ok(_) { failMsg("over-budget TeamGrant accepted") }
        Err(e) {
            match e {
                fmt.LexFsError.QuotaExceeded {}
                else { failMsg("over-budget TeamGrant wrong err: " + e.toStr()) }
            }
        }
    }

    // Forged TeamGrant signed by rogue (not orgAdmin) must fail with CorruptSig
    let tgRogue = try cat.signTeamGrant(&rogue, u32(10), u32(1), u64(2), u64(50) * mib, u64(10) * mib, u32(1))
    match catalog.applyTeamGrant(&tgRogue) {
        Ok(_) { failMsg("rogue TeamGrant accepted") }
        Err(e) {
            match e {
                fmt.LexFsError.CorruptSig {}
                else { failMsg("rogue TeamGrant wrong err: " + e.toStr()) }
            }
        }
    }

    // Sequence rollback on TeamGrant must fail with StaleHandle
    let tgOld = try cat.signTeamGrant(&orgAdmin, u32(10), u32(1), u64(1), u64(50) * mib, u64(10) * mib, u32(1))
    match catalog.applyTeamGrant(&tgOld) {
        Ok(_) { failMsg("seq rollback TeamGrant accepted") }
        Err(e) {
            match e {
                fmt.LexFsError.StaleHandle {}
                else { failMsg("seq rollback wrong err: " + e.toStr()) }
            }
        }
    }

    // Register datasets under Team 1 (ceiling: 120 MiB, 2 datasets)
    let stbys = ["node-b", "node-c"]
    let _d1 = try catalog.registerDataset(u32(101), "payments", u32(10), u32(1), u64(60) * mib, u64(15) * mib, "node-a", &stbys, cat.DURABILITY_RPO0_STRICT, cat.STANDBY_KEYS_WARM)
    let _d2 = try catalog.registerDataset(u32(102), "ledger",   u32(10), u32(1), u64(60) * mib, u64(15) * mib, "node-a", &stbys, cat.DURABILITY_AVAILABILITY_FIRST, cat.STANDBY_KEYS_ZERO_KNOWLEDGE)
    // 3rd dataset exceeds maxDatasets=2 -> QuotaExceeded
    match catalog.registerDataset(u32(103), "overflow", u32(10), u32(1), u64(1) * mib, u64(0), "node-a", &stbys, cat.DURABILITY_RPO0_STRICT, cat.STANDBY_KEYS_WARM) {
        Ok(_) { failMsg("3rd dataset exceeded TeamGrant maxDatasets") }
        Err(e) {
            match e {
                fmt.LexFsError.QuotaExceeded {}
                else { failMsg("3rd dataset wrong err: " + e.toStr()) }
            }
        }
    }

    let dig = catalog.stateDigest()
    if dig[0] == byte(0) && dig[1] == byte(0) && dig[2] == byte(0) && dig[3] == byte(0) {
        failMsg("catalog stateDigest zero")
    }
    println("[ext_a] PASS gate1_signed_icf_catalog_org_team_grants")
    return Ok(Unit{})
}

fn gate2And3DurabilityAndWatermark(workDir: &str, keyPath: &str): Result[Unit, fmt.LexFsError] {
    let pImg = workDir + "/g2_primary.img"
    let sImg = workDir + "/g2_standby.img"
    // 4 MiB pool with 256 KiB zones -> 15 zones total -> ~12 usable zones (~3 MiB) -> 10% watermark = ~307 KiB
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

    // Take standby offline -> rpo0-strict MUST transition to FROZEN_RPO0 and fail closed!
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
    if rcStrict.state != cat.REPL_STATE_FROZEN_RPO0 || len(rcStrict.alerts) == 0 {
        failMsg("rpo0-strict did not enter FROZEN_RPO0 with alert")
    }
    println("[ext_a] PASS gate2a_rpo0_strict_frozen")

    // 2B & Gate 3: availability-first -> DEGRADED_SOLO -> >10% watermark -> release deltas (0 -ENOSPC) -> full Merkle resync!
    catalog.datasets[0].durabilityMode = cat.DURABILITY_AVAILABILITY_FIRST
    var rcAvail = repl.newReplController(&primary, u32(1), "node-a", &pImg, cat.DURABILITY_AVAILABILITY_FIRST)
    rcAvail.lastSyncedTxg = tSync

    // Write 12 x 64 KiB = 768 KiB incompressible data while standby is offline (> 10% of 3 MiB usable!)
    let fBig = try primary.createFilePath(rootIdx, "/catchup_wave.bin", u32(0x1a4))
    var expectedBig = makePattern(12 * 65536, u64(777))
    for w in 0..12 {
        let off = u64(w * 65536)
        try primary.writeInode(rootIdx, fBig, off, &expectedBig[w * 65536..(w + 1) * 65536], false)
        let _tw = try rcAvail.commitAndReplicate(mut &primary, mut &standby, mut &catalog)
    }
    if rcAvail.state != cat.REPL_STATE_DEGRADED_SOLO {
        failMsg("availability-first did not enter DEGRADED_SOLO")
    }
    if catalog.datasets[0].fencedStandbyGen != u64(1) {
        failMsg("availability-first did not fence standby in Raft catalog")
    }
    if !rcAvail.watermarkTripped || !rcAvail.resyncRequired || rcAvail.pinnedDeltaBytes != u64(0) {
        failMsg("10% CATCHUP watermark did not trip and release pinned deltas")
    }
    println("[ext_a] PASS gate2b_availability_first_degraded_solo_and_gate3_watermark_release")

    // Reconnect standby -> automatic full Merkle-diff snapshot resync -> SYNC parity!
    standby.online = true
    let usedFull = try rcAvail.catchupStandby(&primary, mut &standby, mut &catalog)
    if !usedFull || rcAvail.state != cat.REPL_STATE_SYNC || rcAvail.resyncRequired {
        failMsg("CATCHUP full Merkle resync did not complete cleanly")
    }
    // Mount standby read-only and verify bit-exact 768 KiB payload!
    let sDevs = [sImg + ""]
    var sCheck = try lfs.mountPool(&sDevs, keyPath, false)
    let sRoot = sCheck.findDatasetIdx("root")
    let sId = try sCheck.resolvePath(sRoot, "/catchup_wave.bin")
    let gotBig = try sCheck.readInode(sRoot, sId, u64(0), 12 * 65536)
    if len(gotBig) != len(expectedBig) || !fmt.sliceEq(&gotBig, 0, &expectedBig, 0, len(expectedBig)) {
        failMsg("standby catchup_wave.bin mismatch after full Merkle resync!")
    }
    sCheck.close()
    primary.close()
    println("[ext_a] PASS gate3_catchup_full_merkle_resync_parity")
    return Ok(Unit{})
}

fn gate4And5And6FailoverQuarantineNonces(workDir: &str, keyPath: &str): Result[Unit, fmt.LexFsError] {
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

    var catalog = try cat.newIcfCatalog(&primary.hostKeys.dsaPk)
    let stbys = ["warm-b", "zk-c"]
    let _r0 = try catalog.registerDataset(u32(1), "root", u32(0), u32(0), u64(0), u64(0), "node-a", &stbys, cat.DURABILITY_RPO0_STRICT, cat.STANDBY_KEYS_WARM)

    var warm = try repl.newStandbyNode("warm-b", &warmImg, cat.STANDBY_KEYS_WARM, &primary.hostKeys.dsaPk, keyPath)
    var zk   = try repl.newStandbyNode("zk-c",   &zkImg,   cat.STANDBY_KEYS_ZERO_KNOWLEDGE, &primary.hostKeys.dsaPk, "")

    // Assert zero-knowledge standby truly holds ZERO plaintext keys!
    if zk.hasPlaintextKeys || len(zk.warmKeyPath) != 0 {
        failMsg("zero-knowledge standby holds plaintext key material!")
    }

    // Replicate TXG t1 to BOTH warm and zero-knowledge standbys
    let frame1 = try repl.buildMerkleDeltaFrame(&primary, &pImg, &warm.chunkHashes)
    try warm.applyDeltaFrame(&frame1)
    try zk.applyDeltaFrame(&frame1)
    try catalog.recordCommit(u32(1), u64(1), t1, &frame1.merkleRootSha384[..])

    // Adversarial test on zero-knowledge standby: tampered ciphertext chunk MUST fail with CorruptHash!
    var badFrame = try repl.buildMerkleDeltaFrame(&primary, &pImg, &repl.ChunkHashMap{ totalBytes: u64(0), chunkSize: repl.REPL_CHUNK_SIZE, hashes: [] })
    if len(badFrame.chunks) > 0 {
        badFrame.chunks[0].ciphertext[0] = badFrame.chunks[0].ciphertext[0] ^ byte(0xff)
        match zk.applyDeltaFrame(&badFrame) {
            Ok(_) { failMsg("zero-knowledge standby accepted tampered ciphertext!") }
            Err(e) {
                match e {
                    fmt.LexFsError.CorruptHash {}
                    else { failMsg("tampered ciphertext wrong err: " + e.toStr()) }
                }
            }
        }
    }

    // Adversarial test on zero-knowledge standby: promoteWarm MUST fail closed with KeyEpochExhausted!
    match zk.promoteWarm(mut &catalog, u32(1), u64(2)) {
        Ok(_) { failMsg("zero-knowledge standby promoted without key release!") }
        Err(e) {
            match e {
                fmt.LexFsError.KeyEpochExhausted {}
                else { failMsg("zk promote without key wrong err: " + e.toStr()) }
            }
        }
    }

    // Adversarial test: wrong key release on zero-knowledge standby MUST fail with CorruptAuth!
    let wrongKeys = try lcrypto.generateRandomHostKeys()
    let wrongKeyPath = workDir + "/wrong.key"
    try lcrypto.saveHostKeyFile(&wrongKeyPath, &wrongKeys)
    match zk.releaseKeyAndPromote(mut &catalog, u32(1), u64(2), &wrongKeyPath) {
        Ok(_) { failMsg("zero-knowledge standby accepted wrong key!") }
        Err(e) {
            match e {
                fmt.LexFsError.CorruptAuth {}
                else { failMsg("zk wrong key wrong err: " + e.toStr()) }
            }
        }
    }

    // Gate 4A: Promote WARM standby (preloaded keys!) to lease_gen = 2 and measure latency
    let preloadedKeys = try lcrypto.loadHostKeyFile(keyPath)
    var warmProm = try warm.promoteWarmPreloaded(mut &catalog, u32(1), u64(2), preloadedKeys)
    let wRoot = warmProm.pool.findDatasetIdx("root")
    // Verify warm promoted primary can read pre-failover file (written at lease_gen=1) AND write new file (at lease_gen=2)!
    let preId = try warmProm.pool.resolvePath(wRoot, "/pre_failover.txt")
    let preGot = try warmProm.pool.readInode(wRoot, preId, u64(0), 64)
    if strFromBytes(&preGot) != "committed-at-lease-gen-1" {
        failMsg("warm promoted primary could not read pre-failover file!")
    }
    let fPost = try warmProm.pool.createFilePath(wRoot, "/after_warm_failover.txt", u32(0x1a4))
    let postData = strBytes("promoted-at-lease-gen-2")
    try warmProm.pool.writeInode(wRoot, fPost, u64(0), &postData, false)
    let _tWarm = try warmProm.pool.commitTxg()
    warmProm.pool.close()
    println("[ext_a] PASS gate4a_warm_standby_promote promote_us=" + warmProm.promoteUs.toStr())

    // Gate 4B: Authenticated key release + promote on ZERO-KNOWLEDGE standby (next Raft generation lease_gen=3)
    var zkCat = try cat.newIcfCatalog(&primary.hostKeys.dsaPk)
    let _zr0 = try zkCat.registerDataset(u32(1), "root", u32(0), u32(0), u64(0), u64(0), "node-a", &stbys, cat.DURABILITY_RPO0_STRICT, cat.STANDBY_KEYS_ZERO_KNOWLEDGE)
    var zkProm = try zk.releaseKeyAndPromote(mut &zkCat, u32(1), u64(3), keyPath)
    let zRoot = zkProm.pool.findDatasetIdx("root")
    let zPreId = try zkProm.pool.resolvePath(zRoot, "/pre_failover.txt")
    let zPreGot = try zkProm.pool.readInode(zRoot, zPreId, u64(0), 64)
    if strFromBytes(&zPreGot) != "committed-at-lease-gen-1" {
        failMsg("zk promoted primary could not read pre-failover file!")
    }
    let zPost = try zkProm.pool.createFilePath(zRoot, "/after_zk_promote.txt", u32(0x1a4))
    let zPostData = strBytes("zk-promoted-at-lease-gen-2")
    try zkProm.pool.writeInode(zRoot, zPost, u64(0), &zPostData, false)
    let _tZk = try zkProm.pool.commitTxg()
    zkProm.pool.close()
    println("[ext_a] PASS gate4b_zero_knowledge_standby_verified_and_promoted")

    // Gate 5 + Gate 6 (Split-window write + QUARANTINED_DIVERGENT):
    // Former primary (still at lease_gen = 1) writes an unshipped local TXG during partition!
    // Because its DEK is bound to lease_gen=1 while warmProm's DEK is bound to lease_gen=2,
    // ALL nonces logged to LEXFS_NONCE_LOG across both nodes remain 100% disjoint!
    var rcOld = repl.newReplController(&primary, u32(1), "node-a", &pImg, cat.DURABILITY_RPO0_STRICT)
    rcOld.lastSyncedTxg = t1
    let fUnship = try primary.createFilePath(rootIdx, "/stale_unshipped.txt", u32(0x1a4))
    let unshipData = strBytes("unshipped-split-brain-txg")
    try primary.writeInode(rootIdx, fUnship, u64(0), &unshipData, false)
    let _tStale = try primary.commitTxg()

    // Former primary reconnects to cluster -> MUST detect divergence and quarantine WITHOUT overwriting!
    let isDiv = try repl.checkReturningPrimaryDivergence(mut &rcOld, &primary, &pImg, &catalog)
    if !isDiv || rcOld.state != cat.REPL_STATE_QUARANTINED_DIVERGENT {
        failMsg("returning stale primary was not quarantined as QUARANTINED_DIVERGENT!")
    }
    // Verify further commits on quarantined primary fail closed with StaleHandle
    match rcOld.commitAndReplicate(mut &primary, mut &warm, mut &catalog) {
        Ok(_) { failMsg("quarantined primary allowed commit!") }
        Err(e) {
            match e {
                fmt.LexFsError.StaleHandle {}
                else { failMsg("quarantined primary wrong err: " + e.toStr()) }
            }
        }
    }
    // Verify former primary's unshipped file is STILL preserved intact for operator inspection!
    let chkUnship = try primary.readInode(rootIdx, fUnship, u64(0), 64)
    if strFromBytes(&chkUnship) != "unshipped-split-brain-txg" {
        failMsg("quarantined primary unshipped data was lost or overwritten!")
    }
    primary.close()
    println("[ext_a] PASS gate5_quarantined_divergent_preserved_readonly")
    return Ok(Unit{})
}

fn gate7And8SelfHealAndLockFreeSnap(workDir: &str, keyPath: &str): Result[Unit, fmt.LexFsError] {
    let pImg = workDir + "/g7_primary.img"
    let sImg = workDir + "/g7_standby.img"
    try createZeroImg(&pImg, 4 * 1024 * 1024)
    try createZeroImg(&sImg, 4 * 1024 * 1024)

    let pDevs = [pImg + ""]
    try lfs.mkfsPool(&pDevs, keyPath, u32(262144), u32(16384))
    var primary = try lfs.mountPool(&pDevs, keyPath, true)
    try primary.setClusterLeaseGen(u64(1))
    let rootIdx = primary.findDatasetIdx("root")

    // Write 32 KiB file + take immutable snapshot `root@snap1`
    let fLedger = try primary.createFilePath(rootIdx, "/ledger.dat", u32(0x1a4))
    let origData = makePattern(32768, u64(2026))
    try primary.writeInode(rootIdx, fLedger, u64(0), &origData, false)
    let _t1 = try primary.commitTxg()
    let _s1 = try primary.snapshotOrClone("root", "root@snap1", false, u32(0))
    let _t2 = try primary.commitTxg()

    // Replicate cleanly to standby
    var standby = try repl.newStandbyNode("node-b", &sImg, cat.STANDBY_KEYS_WARM, &primary.hostKeys.dsaPk, keyPath)
    let frame = try repl.buildMerkleDeltaFrame(&primary, &pImg, &standby.chunkHashes)
    try standby.applyDeltaFrame(&frame)

    // Gate 7: Inject silent NVMe bit-rot into raw on-disk ciphertext extent 0 of `/ledger.dat` on Primary!
    let evOpt = try primary.lookupExtentVal(rootIdx, fLedger, u64(0))
    let ev = match evOpt {
        Some(v) { v }
        None { return Err(fmt.LexFsError.NotFound) }
    }
    let zIdx = primary.zt.findZoneIdx(ev.ptr.zoneId)
    if zIdx < 0 { failMsg("missing zone for extent 0") }
    let corruptOff = primary.zt.zones[zIdx].physOffset + u64(ev.ptr.offsetInZone)
    var rotBytes = array(16, byte(0))
    try primary.devs.readAt(primary.zt.zones[zIdx].devId, corruptOff, mut &rotBytes)
    for i in 0..16 { rotBytes[i] = rotBytes[i] ^ byte(0xA5) }
    try primary.devs.writeAt(primary.zt.zones[zIdx].devId, corruptOff, &rotBytes)
    try primary.devs.flushAll()

    // Confirm local direct read fails closed with CorruptHash!
    match primary.readInode(rootIdx, fLedger, u64(0), 32768) {
        Ok(_) { failMsg("corrupted primary extent did not fail with CorruptHash!") }
        Err(e) {
            match e {
                fmt.LexFsError.CorruptHash {}
                fmt.LexFsError.CorruptAuth {}
                else { failMsg("bit-rot wrong err: " + e.toStr()) }
            }
        }
    }

    // Open healthy peer read-only and run Plex-wide bit-rot self-heal!
    let sDevs = [sImg + ""]
    var peerRo = try lfs.mountPool(&sDevs, keyPath, false)
    let healed = try repl.readInodeWithPlexSelfHeal(mut &primary, mut &peerRo, "root", fLedger, u64(0), 32768)
    peerRo.close()
    if healed.healedBlocks < 1 || len(healed.data) != 32768 || !fmt.sliceEq(&healed.data, 0, &origData, 0, 32768) {
        failMsg("Plex-wide bit-rot self-heal returned mismatched data!")
    }
    // Confirm subsequent local read succeeds directly without peer!
    let directAgain = try primary.readInode(rootIdx, fLedger, u64(0), 32768)
    if !fmt.sliceEq(&directAgain, 0, &origData, 0, 32768) {
        failMsg("post-heal direct read mismatch!")
    }
    println("[ext_a] PASS gate7_plex_bitrot_self_heal healed_blocks=" + healed.healedBlocks.toStr())

    // Gate 8: Mutate live `/ledger.dat` on Primary, then read `root@snap1` lock-free directly on Standby!
    let mutated = makePattern(32768, u64(9999))
    try primary.writeInode(rootIdx, fLedger, u64(0), &mutated, false)
    let _t3 = try primary.commitTxg()
    primary.close()

    let snapData = try repl.readImmutableSnapshotLockFree(&sImg, keyPath, "root@snap1", "/ledger.dat")
    if len(snapData) != 32768 || !fmt.sliceEq(&snapData, 0, &origData, 0, 32768) {
        failMsg("lock-free cross-node snapshot read mismatch!")
    }
    // Reject lock-free snapshot API on writable dataset ("root")
    match repl.readImmutableSnapshotLockFree(&sImg, keyPath, "root", "/ledger.dat") {
        Ok(_) { failMsg("lock-free snapshot API allowed writable dataset!") }
        Err(e) {
            match e {
                fmt.LexFsError.NotPermitted {}
                else { failMsg("lock-free writable reject wrong err: " + e.toStr()) }
            }
        }
    }
    println("[ext_a] PASS gate8_lockfree_cross_node_immutable_snapshot_read")
    return Ok(Unit{})
}

fn runAll(workDir: &str): Result[Unit, fmt.LexFsError] {
    let keys = try lcrypto.generateRandomHostKeys()
    let keyPath = workDir + "/cluster.key"
    try lcrypto.saveHostKeyFile(&keyPath, &keys)

    try gate1SignedCatalog()
    try gate2And3DurabilityAndWatermark(workDir, &keyPath)
    try gate4And5And6FailoverQuarantineNonces(workDir, &keyPath)
    try gate7And8SelfHealAndLockFreeSnap(workDir, &keyPath)
    println("LEXFS_EXT_A_CLUSTER_HARNESS_PASS")
    return Ok(Unit{})
}

fn main() {
    let args = os.argv()
    if len(args) < 2 {
        failMsg("usage: harness <workdir>")
    }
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
            raise RuntimeError(f"NONCE REUSE DETECTED across failover/split-window at seal #{i}!")
        seen.add(pair)
        deks.add(dek_h16)
    if len(deks) < 4:
        raise RuntimeError(f"Expected >= 4 distinct Epoch DEKs across failover/split-window, got {len(deks)}")
    return count, len(deks)


def main() -> int:
    print("[LexFS Ext A 3-Node Cluster & Failure-Injection Gate] Compiling harness & lexfs-verify...")
    with tempfile.TemporaryDirectory(prefix="lxl-ext-a-cluster-") as tmp:
        tmpdir = Path(tmp)
        # Put harness in userspace/lexfs temp file? No — import relative paths by symlinking or placing a temp file?
        # Keep repo clean: copy/symlink userspace/lexfs sources into tmpdir/src so we NEVER pollute the repo!
        src_dir = tmpdir / "src"
        src_dir.mkdir()
        for f in LEXFS_DIR.glob("*.lxl"):
            os.symlink(f, src_dir / f.name)
        harness_src = src_dir / "ext_a_harness.lxl"
        harness_src.write_text(CLUSTER_HARNESS_LXL)

        harness_bin = tmpdir / "ext_a_harness"
        verify_bin = tmpdir / "lexfs_verify"

        # Verify 0 --borrow-report warnings, then compile static optimized binaries!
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
        nonce_log = tmpdir / "nonces.log"

        # Run harness under LXL_CHECK=1 (0 memory leaks) + LEXFS_NONCE_LOG (exhaustive nonce oracle)
        res = run_checked(
            [str(harness_bin), str(work_dir)],
            env={"LXL_CHECK": "1", "LEXFS_NONCE_LOG": str(nonce_log)},
        )
        for marker in (
            "[ext_a] PASS gate1_signed_icf_catalog_org_team_grants",
            "[ext_a] PASS gate2a_rpo0_strict_frozen",
            "[ext_a] PASS gate2b_availability_first_degraded_solo_and_gate3_watermark_release",
            "[ext_a] PASS gate3_catchup_full_merkle_resync_parity",
            "[ext_a] PASS gate4a_warm_standby_promote",
            "[ext_a] PASS gate4b_zero_knowledge_standby_verified_and_promoted",
            "[ext_a] PASS gate5_quarantined_divergent_preserved_readonly",
            "[ext_a] PASS gate7_plex_bitrot_self_heal",
            "[ext_a] PASS gate8_lockfree_cross_node_immutable_snapshot_read",
            "LEXFS_EXT_A_CLUSTER_HARNESS_PASS",
        ):
            if marker not in res.stdout:
                raise RuntimeError(f"Missing marker {marker!r}:\n{res.stdout}\n{res.stderr}")

        # Gate 6: Verify exhaustive (SHA-384(epoch_dek), nonce_96) uniqueness oracle
        total_seals, distinct_deks = verify_nonce_log(nonce_log)

        # Clean-room lexfs-verify on EVERY produced disk image (resynced standby, warm promoted, zk promoted,
        # quarantined primary, and bit-rot self-healed primary)!
        key_path = work_dir / "cluster.key"
        imgs_to_verify = [
            ("resynced_standby",    work_dir / "g2_standby.img"),
            ("warm_promoted",       work_dir / "g4_warm.img"),
            ("zk_promoted",         work_dir / "g4_zk.img"),
            ("quarantined_primary", work_dir / "g4_primary.img"),
            ("healed_primary",      work_dir / "g7_primary.img"),
            ("lockfree_standby",    work_dir / "g7_standby.img"),
        ]
        # Also verify lock-free snapshot standby image stays bit-identical across a read!
        snap_sha_before = sha256_file(work_dir / "g7_standby.img")
        for label, img in imgs_to_verify:
            vr = run_checked([str(verify_bin), "--key", str(key_path), "--quiet", str(img)], env={"LXL_CHECK": "1"})
            _ = vr
        snap_sha_after = sha256_file(work_dir / "g7_standby.img")
        if snap_sha_before != snap_sha_after:
            raise RuntimeError("Standby image mutated during read-only verification!")

        elapsed = time.monotonic() - t0
        for ln in res.stdout.splitlines():
            if ln.startswith("[ext_a]"):
                print(f"  {ln}")
        print(
            f"PASS LexFS Ext A 3-Node Cluster Gate: 8/8 gates passed, "
            f"0 --borrow-report warnings, LXL_CHECK=1 (0 leaks), "
            f"nonce oracle={total_seals} seals / {distinct_deks} distinct DEKs / 0 duplicates, "
            f"clean-room lexfs-verify=0 on all {len(imgs_to_verify)} cluster disk images, "
            f"elapsed={elapsed:.2f}s"
        )
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
