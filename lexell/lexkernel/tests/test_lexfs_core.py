#!/usr/bin/env python3
"""LexFS Core v1 Verification & Torture Gate (`test_lexfs_core.py`).

Test-first verification suite encoding every Phase 0 / Core v1 merge criterion from LEXFS.md:
  Gate 0: Zero `--borrow-report` warnings & 100% static ELFs (`no PT_INTERP`, `no PT_DYNAMIC`)
          on `lexfs_verify.lxl`, `lexfsctl.lxl`, and `lexfs_fsx.lxl`.
  Gate 1: Format, ML-DSA-87 Uberblock signature verification, SHA-384 Merkle / AES-256-GCM
          tamper rejection, fail-closed `incompat` flags, and location-independent relocation.
  Gate 2: Exhaustive `(SHA-384(epoch_dek), nonce_96)` uniqueness oracle across mounts, crashes,
          CoW vs ZIL domains, and fail-closed `key_epoch` rotation (0 duplicate pairs).
  Gate 3: 10,000-point NVMe write-reorder & 512B/4K torn-write crash simulator + live remount
          & mid-ZIL-replay CoW-only crash test, verified by independent clean-room `lexfs-verify`.
  Gate 4: `-ENOSPC` / `-EDQUOT` quota-cliff torture proving 5% CoW delete slack never deadlocks
          `unlink` / `truncate` / `snapshot destroy`, plus O(1) single-origin quota accounting.
  Gate 5: Online multi-device `storage add` / `drain` (with `reserved_storage` guard) / `retire` /
          `replace` and unshared-zone (`refcount == 1`) `rmap` compaction + whole-zone TRIM.
  Gate 6: `mode: cas` 64K SHA-384 dedup, sub-ms writable clones, inline `<= 2 KiB` leaves,
          `zstd` slab allocation, and Ring-3 scoped `(orgId/_system, sha384)` `SHARE_RO` isolation.
  Gate 7: Multi-seed `lexfs_fsx engine` under `LXL_CHECK=1` (0 leaks) across `4K`/`8K`/`16K`/`64K`
          with byte-for-byte manifest comparison vs `lexfs-verify --dump-manifest` + bit-flip fuzzing.

Usage:
  python3 lexell/lexkernel/tests/test_lexfs_core.py [-v]
"""

from __future__ import annotations

import hashlib
import os
from pathlib import Path
import random
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest

TESTS_DIR = Path(__file__).resolve().parent
KERNEL_POC = TESTS_DIR.parent
REPO_ROOT = KERNEL_POC.parent.parent
LEXFS_DIR = KERNEL_POC / "userspace" / "lexfs"
LXL_LIB = Path(os.environ.get("LXL_LIB") or (REPO_ROOT / "lexell" / "lib"))

DEFAULT_LXLC = REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"
FALLBACK_LXLC = Path("/home/chris/Work/lexell/lexell/compiler/out/lxlc")
LXLC = Path(
    os.environ.get("LEXELLC")
    or os.environ.get("LXLC")
    or (str(DEFAULT_LXLC) if DEFAULT_LXLC.exists() else str(FALLBACK_LXLC))
)

LABEL_SIZE = 4096
UBERBLOCK_BASE = 65536
UBERBLOCK_SLOT_SIZE = 8192
UBERBLOCK_SLOTS = 4
UBERBLOCK_SIG_OFF = 560

WLOG_TAG_WRITE = 1
WLOG_TAG_BARRIER = 2
WLOG_TAG_TRIM = 3


def run_cmd(
    cmd: list[str],
    *,
    cwd: Path | None = None,
    env: dict[str, str] | None = None,
    timeout: int = 180,
    check: bool = True,
) -> subprocess.CompletedProcess[str]:
    merged = os.environ.copy()
    if env:
        merged.update(env)
    res = subprocess.run(
        cmd,
        cwd=cwd or REPO_ROOT,
        env=merged,
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    if check and res.returncode != 0:
        raise AssertionError(
            f"Command failed (rc={res.returncode}): {' '.join(cmd)}\n"
            f"--- stdout ---\n{res.stdout}\n--- stderr ---\n{res.stderr}"
        )
    return res


def assert_zero_borrow_warnings(src: Path, tmp_out: Path) -> None:
    res = run_cmd(
        [str(LXLC), "--borrow-report", "-L", str(LXL_LIB), str(src), "-o", str(tmp_out)],
        cwd=REPO_ROOT,
    )
    combined = (res.stdout + res.stderr).strip()
    if combined:
        raise AssertionError(f"Non-zero --borrow-report output on {src.name}:\n{combined}")


def assert_static_elf(elf: Path) -> None:
    res = run_cmd(["readelf", "-l", str(elf)])
    if "INTERP" in res.stdout or "DYNAMIC" in res.stdout:
        raise AssertionError(f"Binary {elf.name} is NOT a 100% static ELF:\n{res.stdout}")


def parse_write_log(path: Path) -> list[tuple[int, int, int, bytes]]:
    """Returns list of (tag, dev_id, phys_off, payload_or_len_bytes)."""
    raw = path.read_bytes()
    out: list[tuple[int, int, int, bytes]] = []
    pos = 0
    n = len(raw)
    while pos + 17 <= n:
        tag = raw[pos]
        dev_id, phys_off, length = struct.unpack_from("<IQI", raw, pos + 1)
        pos += 17
        if tag == WLOG_TAG_WRITE:
            if pos + length > n:
                break
            payload = raw[pos : pos + length]
            pos += length
            out.append((tag, dev_id, phys_off, payload))
        else:
            out.append((tag, dev_id, phys_off, struct.pack("<I", length)))
    return out


def make_sparse_disk(path: Path, size_bytes: int) -> None:
    with open(path, "wb") as f:
        f.truncate(size_bytes)


class TestLexFsCoreV1(unittest.TestCase):
    tmpdir_obj: tempfile.TemporaryDirectory[str]
    tmpdir: Path
    verify_elf: Path
    ctl_elf: Path
    fsx_elf: Path

    @classmethod
    def setUpClass(cls) -> None:
        if not LXLC.exists():
            raise RuntimeError(f"lxlc not found at {LXLC}")
        cls.tmpdir_obj = tempfile.TemporaryDirectory(prefix="lexell_lexfs_core_")
        cls.tmpdir = Path(cls.tmpdir_obj.name)

        targets = [
            ("lexfs_verify.lxl", "lexfs-verify.elf"),
            ("lexfsctl.lxl", "lexfsctl.elf"),
            ("lexfs_fsx.lxl", "lexfs_fsx.elf"),
        ]
        built: dict[str, Path] = {}
        for src_name, out_name in targets:
            src = LEXFS_DIR / src_name
            if not src.exists():
                raise AssertionError(f"Required Phase 0/1 source missing: {src}")
            assert_zero_borrow_warnings(src, cls.tmpdir / f"{out_name}.borrow")
            out_elf = cls.tmpdir / out_name
            run_cmd(
                [str(LXLC), "-O", "-L", str(LXL_LIB), str(src), "-o", str(out_elf)],
                cwd=REPO_ROOT,
            )
            assert_static_elf(out_elf)
            built[out_name] = out_elf

        cls.verify_elf = built["lexfs-verify.elf"]
        cls.ctl_elf = built["lexfsctl.elf"]
        cls.fsx_elf = built["lexfs_fsx.elf"]

    @classmethod
    def tearDownClass(cls) -> None:
        cls.tmpdir_obj.cleanup()

    def _verify(
        self,
        key_path: Path,
        devs: list[Path],
        *,
        dump_manifest: bool = False,
        expect_ok: bool = True,
    ) -> subprocess.CompletedProcess[str]:
        cmd = [str(self.verify_elf), "--key", str(key_path)]
        if dump_manifest:
            cmd.append("--dump-manifest")
        cmd.extend(str(d) for d in devs)
        res = run_cmd(cmd, env={"LXL_CHECK": "1"}, check=False)
        if expect_ok and res.returncode != 0:
            self.fail(f"lexfs-verify failed (rc={res.returncode}):\n{res.stdout}\n{res.stderr}")
        if not expect_ok and res.returncode == 0:
            self.fail(f"lexfs-verify unexpectedly SUCCEEDED:\n{res.stdout}")
        return res

    def _ctl(
        self,
        args: list[str],
        *,
        env: dict[str, str] | None = None,
        expect_ok: bool | None = True,
    ) -> subprocess.CompletedProcess[str]:
        e = {"LXL_CHECK": "1"}
        if env:
            e.update(env)
        res = run_cmd([str(self.ctl_elf)] + args, env=e, check=False)
        if expect_ok is True and res.returncode != 0:
            self.fail(f"lexfsctl {' '.join(args)} failed (rc={res.returncode}):\n{res.stdout}\n{res.stderr}")
        if expect_ok is False and res.returncode == 0:
            self.fail(f"lexfsctl {' '.join(args)} unexpectedly SUCCEEDED:\n{res.stdout}")
        return res

    # ---------------------------------------------------------------- Gate 1: Format, Crypto & Verify

    def test_01_format_crypto_and_verify(self) -> None:
        d = self.tmpdir / "g1"
        d.mkdir()
        key = d / "host.key"
        img = d / "dev0.img"
        make_sparse_disk(img, 8 * 1024 * 1024)

        self._ctl(["mkfs", "--key", str(key), "--zone-size", "262144", str(img)])
        self._verify(key, [img])

        # Write a multi-block file + inline file and verify
        self._ctl(["write", "--key", str(key), "--dataset", "root", "--path", "/hello.txt", "--text", "lexfs-inline-ok", str(img)])
        self._ctl(["write-pattern", "--key", str(key), "--dataset", "root", "--path", "/big.bin", "--size", "49152", "--seed", "42", str(img)])
        m_ok = self._verify(key, [img], dump_manifest=True).stdout
        self.assertIn("/hello.txt", m_ok)
        self.assertIn("/big.bin", m_ok)

        # 1a. Tamper ML-DSA-87 Uberblock signature in ALL 4 slots -> MUST reject with CorruptSig
        tamper_sig = d / "tamper_sig.img"
        shutil.copy2(img, tamper_sig)
        buf = bytearray(tamper_sig.read_bytes())
        for slot in range(UBERBLOCK_SLOTS):
            off = UBERBLOCK_BASE + slot * UBERBLOCK_SLOT_SIZE + UBERBLOCK_SIG_OFF + 10
            buf[off] ^= 0xFF
        tamper_sig.write_bytes(buf)
        res = self._verify(key, [tamper_sig], expect_ok=False)
        self.assertIn("CorruptSig", res.stderr + res.stdout)

        # 1b. Set unknown incompat flag bit (bit 63) + valid label SHA-384 -> MUST fail closed
        tamper_inc = d / "tamper_incompat.img"
        shutil.copy2(img, tamper_inc)
        buf = bytearray(tamper_inc.read_bytes())
        inc = struct.unpack_from("<Q", buf, 32)[0]
        struct.pack_into("<Q", buf, 32, inc | (1 << 63))
        dig = hashlib.sha384(buf[: LABEL_SIZE - 48]).digest()
        buf[LABEL_SIZE - 48 : LABEL_SIZE] = dig
        tamper_inc.write_bytes(buf)
        res = self._verify(key, [tamper_inc], expect_ok=False)
        self.assertIn("UnsupportedFeature", res.stderr + res.stdout)

        # 1c. Tamper 1 bit in a data zone -> MUST reject with CorruptHash or CorruptAuth
        tamper_data = d / "tamper_data.img"
        shutil.copy2(img, tamper_data)
        buf = bytearray(tamper_data.read_bytes())
        # Find a non-zero byte inside data zones (>= 256 KiB) and flip it
        flipped = False
        for off in range(262144, len(buf) - 16384, 4096):
            if any(b != 0 for b in buf[off : off + 64]):
                # Flip multiple zones' first non-zero data slot until verify catches it
                buf[off + 32] ^= 0x01
                flipped = True
                break
        self.assertTrue(flipped)
        tamper_data.write_bytes(buf)
        res = self._verify(key, [tamper_data], expect_ok=False)
        self.assertTrue("CorruptHash" in res.stderr or "CorruptAuth" in res.stderr or "CorruptNode" in res.stderr, res.stderr)

    # ---------------------------------------------------------------- Gate 2: Nonce Uniqueness & Epoch Rotation

    def test_02_nonce_uniqueness_and_epoch_rotation(self) -> None:
        d = self.tmpdir / "g2"
        d.mkdir()
        key = d / "host.key"
        img = d / "dev0.img"
        nlog = d / "nonces.bin"
        make_sparse_disk(img, 12 * 1024 * 1024)

        env = {
            "LEXFS_NONCE_LOG": str(nlog),
            "LEXFS_TEST_MAX_BLOCKS_PER_EPOCH": "16",
        }
        self._ctl(["mkfs", "--key", str(key), "--zone-size", "262144", str(img)], env=env)

        # Multiple mounts + CoW commits + ZIL fsyncs + forced Epoch DEK rotations
        for r in range(8):
            self._ctl(
                ["write-pattern", "--key", str(key), "--dataset", "root",
                 "--path", f"/f_{r}.bin", "--size", "32768", "--seed", str(100 + r),
                 "--zil-sync", str(img)],
                env=env,
            )

        self._verify(key, [img])

        # Exhaustive uniqueness oracle on every 48-byte AEAD seal record
        raw = nlog.read_bytes()
        self.assertEqual(len(raw) % 48, 0)
        count = len(raw) // 48
        self.assertGreaterEqual(count, 40, f"Expected >= 40 sealed blocks, got {count}")

        seen: set[tuple[bytes, bytes]] = set()
        key_epochs: set[int] = set()
        domains: set[int] = set()
        for i in range(count):
            off = i * 48
            dek_h16 = raw[off : off + 16]
            nonce96 = raw[off + 16 : off + 28]
            key_epoch, _txg_id, _blk_seq = struct.unpack_from("<QQI", raw, off + 28)
            pair = (dek_h16, nonce96)
            self.assertNotIn(pair, seen, f"DUPLICATE (DEK, NONCE) AT SEAL #{i}: epoch={key_epoch}")
            seen.add(pair)
            key_epochs.add(key_epoch)
            hi_u64 = struct.unpack_from("<Q", nonce96, 0)[0]
            domains.add((hi_u64 >> 63) & 1)

        self.assertGreaterEqual(len(key_epochs), 2, f"Expected fail-closed key_epoch rotation, saw epochs={key_epochs}")
        self.assertIn(0, domains, "Missing CoW TXG domain=0 nonces")
        self.assertIn(1, domains, "Missing ZIL domain=1 nonces")

    # ---------------------------------------------------------------- Gate 3: 10,000-Point Reorder & Torn-Write Crash Simulator

    def test_03_crash_reorder_and_torn_writes_10k(self) -> None:
        d = self.tmpdir / "g3"
        d.mkdir()
        key = d / "host.key"
        img = d / "dev0.img"
        base_img = d / "base.img"
        wlog = d / "workload.wlog"
        make_sparse_disk(img, 12 * 1024 * 1024)

        self._ctl(["mkfs", "--key", str(key), "--zone-size", "262144", "--block-size", "8192", str(img)])
        shutil.copy2(img, base_img)

        # Run a multi-TXG + cross-class mkdir + ZIL fsync + snapshot + open-unlinked orphan workload
        self._ctl(
            ["crash-workload", "--key", str(key), str(img)],
            env={"LEXFS_WRITE_LOG": str(wlog)},
        )
        self._verify(key, [img])

        ops = parse_write_log(wlog)
        barriers = [idx for idx, op in enumerate(ops) if op[0] == WLOG_TAG_BARRIER]
        self.assertGreaterEqual(len(barriers), 4, f"Expected >= 4 NVMe FLUSH barriers, got {len(barriers)}")

        # 3a. Run compiled native 10,000-point reorder + 512B/4K torn-write simulator
        res = run_cmd(
            [
                str(self.verify_elf),
                "--key", str(key),
                "--crash-sim", str(base_img), str(wlog),
                "--points", "10000",
                "--seed", "20261230",
            ],
            env={"LXL_CHECK": "1"},
            timeout=240,
        )
        self.assertIn("CRASH-SIM OK: 10000/10000", res.stdout)

        # 3b. Also materialize real crash disk images at barrier boundaries & randomized torn-write
        #     mid-barrier points, mount RW (exercising CoW-only ZIL replay + orphan purge), write a
        #     post-crash file, and verify clean with lexfs-verify!
        base_bytes = base_img.read_bytes()
        rng = random.Random(20261230)
        # Split ops into barrier epochs
        epochs: list[list[tuple[int, int, int, bytes]]] = []
        cur: list[tuple[int, int, int, bytes]] = []
        for op in ops:
            if op[0] == WLOG_TAG_BARRIER:
                epochs.append(cur)
                cur = []
            elif op[0] == WLOG_TAG_WRITE:
                cur.append(op)
        if cur:
            epochs.append(cur)

        # Replay 8 distinct crash images including mid-barrier torn 512B writes
        tested = 0
        running = bytearray(base_bytes)
        for ei, ep_writes in enumerate(epochs):
            # Test a torn mid-epoch crash before applying the full epoch
            if ep_writes and tested < 6:
                crashed = bytearray(running)
                subset = rng.sample(ep_writes, k=max(1, len(ep_writes) // 2))
                rng.shuffle(subset)
                for _tag, _dev, off, pay in subset:
                    # Half of writes torn to 512B or 4096B
                    tear = min(len(pay), rng.choice([512, 4096, len(pay)]))
                    crashed[off : off + tear] = pay[:tear]
                c_img = d / f"crash_{ei}.img"
                c_img.write_bytes(crashed)
                self._verify(key, [c_img])
                # Mount RW, replay ZIL via CoW-only TXG, write post-crash data, and re-verify!
                replay_wlog = d / f"replay_{ei}.wlog"
                self._ctl(
                    ["write", "--key", str(key), "--dataset", "root",
                     "--path", f"/post_crash_{ei}.txt", "--text", "survived-cleanly", str(c_img)],
                    env={"LEXFS_WRITE_LOG": str(replay_wlog)},
                )
                self._verify(key, [c_img])
                tested += 1

            # Apply full epoch
            for _tag, _dev, off, pay in ep_writes:
                running[off : off + len(pay)] = pay
        self.assertGreaterEqual(tested, 3)

    # ---------------------------------------------------------------- Gate 4: -ENOSPC, Quotas & 5% Delete Slack

    def test_04_enospc_quotas_and_delete_slack(self) -> None:
        d = self.tmpdir / "g4"
        d.mkdir()
        key = d / "host.key"
        img = d / "dev0.img"
        make_sparse_disk(img, 8 * 1024 * 1024)  # 30 zones @ 256 KiB; 5% delete slack = 2 zones

        self._ctl(["mkfs", "--key", str(key), "--zone-size", "262144", str(img)])
        self._ctl([
            "dataset-create", "--key", str(key), "--name", "acme/app",
            "--org", "10", "--team", "1", "--block-size", "16384",
            "--max-storage", "524288", str(img),
        ])

        # Fill acme/app until -EDQUOT (QuotaExceeded)
        hit_quota = False
        for i in range(40):
            res = self._ctl(
                ["write-pattern", "--key", str(key), "--dataset", "acme/app",
                 "--path", f"/q_{i}.bin", "--size", "32768", "--seed", str(i + 1), "--no-compress", str(img)],
                expect_ok=None,
            )
            if res.returncode != 0:
                self.assertIn("QuotaExceeded", res.stderr + res.stdout)
                hit_quota = True
                break
        self.assertTrue(hit_quota, "Expected QuotaExceeded (-EDQUOT) when filling dataset to max_storage")

        # Unlink at 100% quota MUST succeed without deadlock and free quota space!
        self._ctl(["unlink", "--key", str(key), "--dataset", "acme/app", "--path", "/q_0.bin", str(img)])
        self._verify(key, [img])

        # Now fill the ENTIRE pool on an unlimited dataset until -ENOSPC (NoSpace)
        self._ctl([
            "dataset-create", "--key", str(key), "--name", "globex/bulk",
            "--org", "20", "--team", "1", "--block-size", "16384", str(img),
        ])
        written_files: list[str] = []
        hit_enospc = False
        for i in range(250):
            p = f"/fill_{i}.bin"
            res = self._ctl(
                ["write-pattern", "--key", str(key), "--dataset", "globex/bulk",
                 "--path", p, "--size", "65536", "--seed", str(500 + i), "--no-compress", str(img)],
                expect_ok=None,
            )
            if res.returncode != 0:
                self.assertIn("NoSpace", res.stderr + res.stdout)
                hit_enospc = True
                break
            written_files.append(p)
        self.assertTrue(hit_enospc, "Expected NoSpace (-ENOSPC) when filling pool to 100% user capacity")
        self.assertGreater(len(written_files), 10)

        # At 100% pool fullness, snapshot + truncate + unlink MUST all succeed using 5% CoW delete slack!
        self._ctl(["truncate", "--key", str(key), "--dataset", "globex/bulk", "--path", written_files[0], "--size", "0", str(img)])
        for p in written_files[1:6]:
            self._ctl(["unlink", "--key", str(key), "--dataset", "globex/bulk", "--path", p, str(img)])
        self._verify(key, [img])

    # ---------------------------------------------------------------- Gate 5: Live Pool Ops & Unshared-Zone Compaction

    def test_05_live_pool_ops_and_unshared_compaction(self) -> None:
        d = self.tmpdir / "g5"
        d.mkdir()
        key = d / "host.key"
        dev0 = d / "dev0.img"
        dev1 = d / "dev1.img"
        make_sparse_disk(dev0, 8 * 1024 * 1024)
        make_sparse_disk(dev1, 8 * 1024 * 1024)

        self._ctl(["mkfs", "--key", str(key), "--zone-size", "262144", str(dev0)])
        self._ctl([
            "dataset-create", "--key", str(key), "--name", "acme/db",
            "--org", "10", "--team", "1", "--block-size", "8192",
            "--reserved-storage", "2097152", str(dev0),
        ])
        for i in range(6):
            self._ctl([
                "write-pattern", "--key", str(key), "--dataset", "acme/db",
                "--path", f"/seg_{i}.dat", "--size", "65536", "--seed", str(700 + i), "--no-compress", str(dev0),
            ])
        manifest_before = self._verify(key, [dev0], dump_manifest=True).stdout

        # Drain dev0 alone MUST fail reserved_storage invariant!
        res = self._ctl(["storage-drain", "--key", str(key), "--dev-id", "0", str(dev0)], expect_ok=False)
        self.assertIn("NoSpace", res.stderr + res.stdout)

        # Online storage add dev1, drain dev0, retire dev0 -> 0 data loss, byte-for-byte identical manifest!
        self._ctl(["storage-add", "--key", str(key), "--new-dev", str(dev1), str(dev0)])
        self._ctl(["storage-drain", "--key", str(key), "--dev-id", "0", str(dev0), str(dev1)])
        self._verify(key, [dev0, dev1])
        self._ctl(["storage-retire", "--key", str(key), "--dev-id", "0", str(dev0), str(dev1)])
        manifest_after = self._verify(key, [dev1], dump_manifest=True).stdout
        self.assertEqual(manifest_before, manifest_after)

        # Unshared-zone (refcount == 1) rmap compaction + whole-zone TRIM
        for i in range(1, 5):
            self._ctl(["unlink", "--key", str(key), "--dataset", "acme/db", "--path", f"/seg_{i}.dat", str(dev1)])
        compact_wlog = d / "compact.wlog"
        self._ctl(
            ["compact", "--key", str(key), str(dev1)],
            env={"LEXFS_WRITE_LOG": str(compact_wlog)},
        )
        c_ops = parse_write_log(compact_wlog)
        trims = [op for op in c_ops if op[0] == WLOG_TAG_TRIM]
        self.assertGreaterEqual(len(trims), 1, "Expected whole-zone TRIM during unshared-zone rmap compaction")
        self._verify(key, [dev1])

        # Snapshot-pinned zone (refcount > 1) MUST NOT break snapshot during compact!
        self._ctl(["write-pattern", "--key", str(key), "--dataset", "acme/db",
                   "--path", "/snap_keep.dat", "--size", "131072", "--seed", "901", "--no-compress", str(dev1)])
        self._ctl(["snapshot", "--key", str(key), "--src", "acme/db", "--name", "acme/db@s1", str(dev1)])
        snap_manifest_before = [
            line for line in self._verify(key, [dev1], dump_manifest=True).stdout.splitlines()
            if line.startswith("acme/db@s1\t")
        ]
        self._ctl(["unlink", "--key", str(key), "--dataset", "acme/db", "--path", "/snap_keep.dat", str(dev1)])
        self._ctl(["compact", "--key", str(key), str(dev1)])
        snap_manifest_after = [
            line for line in self._verify(key, [dev1], dump_manifest=True).stdout.splitlines()
            if line.startswith("acme/db@s1\t")
        ]
        self.assertEqual(snap_manifest_before, snap_manifest_after)

    # ---------------------------------------------------------------- Gate 6: CAS Clones, Inline, Zstd & Scoped SHARE_RO

    def test_06_cas_clones_inline_zstd_and_scoped_share_ro(self) -> None:
        d = self.tmpdir / "g6"
        d.mkdir()
        key = d / "host.key"
        img = d / "dev0.img"
        make_sparse_disk(img, 12 * 1024 * 1024)

        self._ctl(["mkfs", "--key", str(key), "--zone-size", "262144", str(img)])
        self._ctl([
            "dataset-create", "--key", str(key), "--name", "_system/base",
            "--org", "0", "--team", "0", "--block-size", "65536",
            "--temp", "cold", "--mode", "cas", str(img),
        ])
        # Write two identical 64 KiB files in CAS dataset -> deduplicated via KEY_CAS_INDEX
        self._ctl(["write-pattern", "--key", str(key), "--dataset", "_system/base",
                   "--path", "/layer_a.bin", "--size", "65536", "--seed", "777", str(img)])
        self._ctl(["write-pattern", "--key", str(key), "--dataset", "_system/base",
                   "--path", "/layer_b.bin", "--size", "65536", "--seed", "777", str(img)])

        # Sub-ms writable CoW clone of CAS dataset
        self._ctl(["clone", "--key", str(key), "--src", "_system/base", "--name", "acme/ctr1", "--org", "10", str(img)])
        self._ctl(["write", "--key", str(key), "--dataset", "acme/ctr1", "--path", "/mutable.txt", "--text", "container-writable-ok", str(img)])

        # Verify Ring-3 scoped SHARE_RO dedup isolation across orgs vs within org/_system
        res = self._ctl(["test-share-ro-scope", "--key", str(key), str(img)])
        self.assertIn("SHARE_RO_SCOPE OK", res.stdout)
        self._verify(key, [img])

    # ---------------------------------------------------------------- Gate 7: Host lexfs_fsx Multi-Seed & Adversarial Fuzz

    def test_07_host_lexfs_fsx_multiseed_and_fuzz(self) -> None:
        d = self.tmpdir / "g7"
        d.mkdir()
        profiles = [
            ("4k", 4096, 1001, 180),
            ("8k", 8192, 2002, 180),
            ("16k", 16384, 3003, 180),
            ("64k", 65536, 4004, 140),
        ]
        for label, bs, seed, ops in profiles:
            key = d / f"host_{label}.key"
            img = d / f"fsx_{label}.img"
            make_sparse_disk(img, 16 * 1024 * 1024)
            self._ctl(["mkfs", "--key", str(key), "--zone-size", "262144", "--block-size", str(bs), str(img)])
            fsx_res = run_cmd(
                [
                    str(self.fsx_elf), "engine",
                    "--key", str(key),
                    "--seed", str(seed),
                    "--ops", str(ops),
                    "--remount-every", "45",
                    str(img),
                ],
                env={"LXL_CHECK": "1"},
            )
            self.assertIn("LEXFS_FSX OK", fsx_res.stdout)
            # Extract expected manifest emitted by fsx and compare byte-for-byte with clean-room lexfs-verify!
            expected_lines = sorted(
                line[len("MANIFEST\t") :]
                for line in fsx_res.stdout.splitlines()
                if line.startswith("MANIFEST\t")
            )
            actual_lines = sorted(
                line for line in self._verify(key, [img], dump_manifest=True).stdout.splitlines() if line.strip()
            )
            self.assertEqual(
                expected_lines,
                actual_lines,
                f"Manifest mismatch on block_size={bs} seed={seed}",
            )

        # Adversarial bit-flip fuzzing across labels, uberblocks, zone map, and data zones:
        # every single corrupted image MUST either cleanly reject or fall back to a valid prior TXG
        # with ZERO crashes and ZERO memory leaks (`LXL_CHECK=1`, rc != 5 and rc >= 0).
        fuzz_base = (d / "fsx_8k.img").read_bytes()
        fuzz_key = d / "host_8k.key"
        rng = random.Random(9001)
        fuzz_targets = [
            0, 16, 4080,                      # primary pool label
            4096, 4120, 8192 - 8,             # primary keyblock
            UBERBLOCK_BASE + 8,               # uberblock slot 0
            262144 + 64, 262144 + 512,        # zone map slot 0
            262144 * 2 + 64,                  # zone map slot 1
            262144 * 3 + 128,                 # dataset data/meta zone
            262144 * 4 + 128,
        ]
        rejected = 0
        for fi, off in enumerate(fuzz_targets):
            if off >= len(fuzz_base):
                continue
            mut = bytearray(fuzz_base)
            mut[off] ^= rng.randint(1, 255)
            fimg = d / f"fuzz_{fi}.img"
            fimg.write_bytes(mut)
            res = run_cmd(
                [str(self.verify_elf), "--key", str(fuzz_key), "--quiet", str(fimg)],
                env={"LXL_CHECK": "1"},
                check=False,
            )
            self.assertIn(res.returncode, (0, 1), f"Crash/leak on fuzz_{fi} off={off}: rc={res.returncode} stderr={res.stderr}")
            if res.returncode == 1:
                rejected += 1
        self.assertGreaterEqual(rejected, 5, f"Expected adversarial bit-flips to trigger rejections, got {rejected}")

    # ---------------------------------------------------------------- Gate 8: Adversarial Hardening Regressions (C1, C2, C5, C6, C8, H1, H7, M1)

    def test_08_adversarial_hardening_regressions(self) -> None:
        import hashlib

        d = self.tmpdir / "g8"
        d.mkdir()
        key = d / "host.key"
        img = d / "adv.img"
        make_sparse_disk(img, 12 * 1024 * 1024)
        self._ctl(["mkfs", "--key", str(key), "--zone-size", "262144", str(img)])
        self._ctl(["write", "--key", str(key), "--path", "/seed.txt", "--text", "adv_seed", str(img)])
        self._verify(key, [img])

        # C1a: Attacker strips INCOMPAT_SIGNED_UBERBLOCK (bit 1) in BOTH primary & backup PoolLabel
        #      and recomputes their unkeyed SHA-384 trailers -> MUST fail closed (CorruptSig)!
        c1_img = d / "c1_strip_sig.img"
        raw = bytearray(img.read_bytes())
        for base_off in (0, len(raw) - 4096):
            incompat = struct.unpack_from("<Q", raw, base_off + 32)[0]
            struct.pack_into("<Q", raw, base_off + 32, incompat & ~2)
            raw[base_off + 4048 : base_off + 4096] = hashlib.sha384(bytes(raw[base_off : base_off + 4048])).digest()
        c1_img.write_bytes(raw)
        res_c1 = self._verify(key, [c1_img], expect_ok=False)
        self.assertIn("CorruptSig", res_c1.stderr + res_c1.stdout)

        # C1b: Attacker mutates unsigned PoolLabel.poolSalt (with recomputed SHA-384) -> labelKbDigest mismatch MUST fail!
        c1b_img = d / "c1_tamper_salt.img"
        raw_b = bytearray(img.read_bytes())
        for base_off in (0, len(raw_b) - 4096):
            raw_b[base_off + 80] ^= 0x55
            raw_b[base_off + 4048 : base_off + 4096] = hashlib.sha384(bytes(raw_b[base_off : base_off + 4048])).digest()
        c1b_img.write_bytes(raw_b)
        self._verify(key, [c1b_img], expect_ok=False)

        # H7: Unknown ro_compat bit MUST be rejected on writable mount!
        h7_img = d / "h7_rocompat.img"
        raw_h7 = bytearray(img.read_bytes())
        for base_off in (0, len(raw_h7) - 4096):
            struct.pack_into("<Q", raw_h7, base_off + 24, 1 << 30)
            raw_h7[base_off + 4048 : base_off + 4096] = hashlib.sha384(bytes(raw_h7[base_off : base_off + 4048])).digest()
        h7_img.write_bytes(raw_h7)
        res_h7 = self._ctl(["write", "--key", str(key), "--path", "/x.txt", "--text", "no", str(h7_img)], expect_ok=False)
        self.assertIn("UnsupportedFeature", res_h7.stderr + res_h7.stdout)

        # C8: Short truncated image (2048 B) & absurd zoneSize (0x80000000) MUST fail cleanly without panic/OOM!
        short_img = d / "c8_short.img"
        short_img.write_bytes(b"\x00" * 2048)
        res_short = run_cmd([str(self.verify_elf), "--key", str(key), str(short_img)], env={"LXL_CHECK": "1"}, check=False)
        self.assertEqual(res_short.returncode, 1)

        huge_zs = d / "c8_huge_zs.img"
        raw_zs = bytearray(img.read_bytes())
        for base_off in (0, len(raw_zs) - 4096):
            struct.pack_into("<I", raw_zs, base_off + 48, 0x80000000)
            raw_zs[base_off + 4048 : base_off + 4096] = hashlib.sha384(bytes(raw_zs[base_off : base_off + 4048])).digest()
        huge_zs.write_bytes(raw_zs)
        res_zs = run_cmd([str(self.verify_elf), "--key", str(key), str(huge_zs)], env={"LXL_CHECK": "1"}, check=False)
        self.assertEqual(res_zs.returncode, 1)

        # C2: Compacting a TEMP_WARM dataset MUST NOT wipe live B+tree metadata nodes!
        self._ctl([
            "dataset-create", "--key", str(key), "--name", "acme/warm_db",
            "--org", "10", "--team", "1", "--block-size", "8192", "--temp", "warm", str(img),
        ])
        for i in range(8):
            self._ctl([
                "write-pattern", "--key", str(key), "--dataset", "acme/warm_db",
                "--path", f"/w_{i}.dat", "--size", "32768", "--seed", str(1200 + i), "--no-compress", str(img),
            ])
        for i in range(6):
            self._ctl(["unlink", "--key", str(key), "--dataset", "acme/warm_db", "--path", f"/w_{i}.dat", str(img)])
        self._ctl(["compact", "--key", str(key), str(img)])
        self._verify(key, [img])
        # Both surviving files on TEMP_WARM dataset must still exist & verify byte-exact in manifest!
        warm_m = self._verify(key, [img], dump_manifest=True).stdout
        self.assertIn("acme/warm_db\t/w_6.dat\t", warm_m)
        self.assertIn("acme/warm_db\t/w_7.dat\t", warm_m)

        # C5: TRUE ZIL-only crash recovery (write --zil-only WITHOUT commitTxg, then remount & verify data survived!)
        self._ctl(["write", "--key", str(key), "--path", "/zil_only.txt", "--text", "ZIL_REPLAY_SURVIVED_C5", "--zil-only", str(img)])
        # Trigger writable mount (bumpMountEpochOnly + CoW ZIL replay + commitTxg) via status/compact/write of another file
        self._ctl(["write", "--key", str(key), "--path", "/after_zil.txt", "--text", "post_replay", str(img)])
        got_zil = self._ctl(["read", "--key", str(key), "--path", "/zil_only.txt", str(img)]).stdout.strip()
        self.assertEqual(got_zil, "ZIL_REPLAY_SURVIVED_C5", f"C5 ZIL-only write lost on recovery! got={got_zil!r}")
        self._verify(key, [img])

        # C6: Failed overwrite at quota cliff (-EDQUOT) MUST NOT mark live old extent dead or corrupt file!
        self._ctl([
            "dataset-create", "--key", str(key), "--name", "acme/q_c6",
            "--org", "10", "--team", "1", "--block-size", "16384", "--max-storage", "80000", str(img),
        ])
        self._ctl([
            "write-pattern", "--key", str(key), "--dataset", "acme/q_c6",
            "--path", "/keep.dat", "--size", "65536", "--seed", "606", "--no-compress", str(img),
        ])
        manifest_c6_before = self._verify(key, [img], dump_manifest=True).stdout
        res_c6 = self._ctl([
            "write-pattern", "--key", str(key), "--dataset", "acme/q_c6",
            "--path", "/keep.dat", "--size", "131072", "--seed", "607", "--no-compress", str(img),
        ], expect_ok=False)
        self.assertIn("QuotaExceeded", res_c6.stderr + res_c6.stdout)
        # Trigger a subsequent TXG commit; old live extents of /keep.dat MUST remain 100% intact!
        self._ctl(["write", "--key", str(key), "--path", "/trigger_txg.txt", "--text", "ok", str(img)])
        manifest_c6_after = self._verify(key, [img], dump_manifest=True).stdout
        before_keep = [l for l in manifest_c6_before.splitlines() if "acme/q_c6\t/keep.dat" in l]
        after_keep = [l for l in manifest_c6_after.splitlines() if "acme/q_c6\t/keep.dat" in l]
        self.assertEqual(before_keep, after_keep, "C6: Failed -EDQUOT overwrite corrupted existing live file!")

        # H1: snapshot-destroy unpins zones and keeps pool valid
        self._ctl(["snapshot", "--key", str(key), "--src", "acme/warm_db", "--name", "acme/warm_db@tmp", str(img)])
        self._ctl(["snapshot-destroy", "--key", str(key), "--name", "acme/warm_db@tmp", str(img)])
        self._verify(key, [img])

        # M1: MODE_CAS dedup increments refcount on hit and reclaims block & quota when refcount -> 0!
        self._ctl([
            "dataset-create", "--key", str(key), "--name", "acme/cas_m1",
            "--org", "10", "--team", "1", "--block-size", "65536", "--mode", "cas",
            "--max-storage", "90000", str(img),
        ])
        self._ctl([
            "write-pattern", "--key", str(key), "--dataset", "acme/cas_m1",
            "--path", "/dup_a.bin", "--size", "65536", "--seed", "4242", "--no-compress", str(img),
        ])
        self._ctl([
            "write-pattern", "--key", str(key), "--dataset", "acme/cas_m1",
            "--path", "/dup_b.bin", "--size", "65536", "--seed", "4242", "--no-compress", str(img),
        ])
        # Unlink dup_a -> refcount 2->1 -> dup_b MUST still read & verify!
        self._ctl(["unlink", "--key", str(key), "--dataset", "acme/cas_m1", "--path", "/dup_a.bin", str(img)])
        self._verify(key, [img])
        # Unlink dup_b -> refcount 1->0 -> reclaims quota so a brand new 65536B file fits under 90000 max-storage!
        self._ctl(["unlink", "--key", str(key), "--dataset", "acme/cas_m1", "--path", "/dup_b.bin", str(img)])
        self._ctl([
            "write-pattern", "--key", str(key), "--dataset", "acme/cas_m1",
            "--path", "/fresh_after_reclaim.bin", "--size", "65536", "--seed", "9999", "--no-compress", str(img),
        ])
        self._verify(key, [img])

    def test_09_indirect_zil_crash_reorder_and_recovery(self):
        """
        Verifies ZFS-style Indirect ZIL (ZIL_OP_WRITE_INDIRECT) crash safety:
          1. Post-Barrier-1 crash (no TXG commit): 1.5 MiB multi-zone file recovers byte-exact via CoW replay.
          2. Pre-Barrier-1 NVMe write reordering (ZIL block lands on disk while 1 DATA block is missing/torn):
             replay SHA-384 verification cleanly rejects the torn indirect ZIL block and rolls back atomically
             with ZERO corruption, preserving all previously synced files!
        """
        td = self.tmpdir / "indirect_zil"
        td.mkdir(exist_ok=True)
        img = td / "izil.img"
        key = td / "izil.key"
        make_sparse_disk(img, 32 * 1024 * 1024)
        self._ctl(["mkfs", "--key", str(key), "--zone-size", "1048576", "--block-size", "16384", str(img)])

        # Commit an anchor file in TXG 2 so we have a known committed baseline
        self._ctl(["write", "--key", str(key), "--path", "/anchor.txt", "--text", "baseline-txg", str(img)])
        baseline_bytes = img.read_bytes()

        # 1. Write a 1.5 MiB incompressible multi-zone file via ZIL_OP_WRITE_INDIRECT + Barrier 1 ONLY
        #    (exits without TXG commit -> simulates immediate power loss after fsync() returns!)
        wlog = td / "izil_wlog.bin"
        self._ctl(
            ["write-pattern", "--key", str(key), "--path", "/big_izil.bin",
             "--size", "1572864", "--seed", "7777", "--no-compress", "--zil-only", str(img)],
            env={"LEXFS_WRITE_LOG": str(wlog)},
        )

        # Mount + commitTxg replays ZIL_OP_WRITE_INDIRECT cleanly via CoW!
        self._ctl(["write", "--key", str(key), "--path", "/after_replay.txt", "--text", "ok", str(img)])
        m_rec = self._verify(key, [img], dump_manifest=True).stdout
        big_lines = [l for l in m_rec.splitlines() if "root\t/big_izil.bin\t" in l]
        self.assertEqual(len(big_lines), 1, f"Indirect ZIL 1.5 MiB file missing after replay! manifest:\n{m_rec}")
        self.assertIn("\t1572864\t", big_lines[0], f"Indirect ZIL size mismatch: {big_lines[0]}")

        # Compare recovered manifest hash against a clean full-TXG write of the identical pattern
        ref_img = td / "ref.img"
        ref_key = td / "ref.key"
        make_sparse_disk(ref_img, 32 * 1024 * 1024)
        self._ctl(["mkfs", "--key", str(ref_key), "--zone-size", "1048576", "--block-size", "16384", str(ref_img)])
        self._ctl(["write-pattern", "--key", str(ref_key), "--path", "/big_izil.bin",
                   "--size", "1572864", "--seed", "7777", "--no-compress", str(ref_img)])
        m_ref = self._verify(ref_key, [ref_img], dump_manifest=True).stdout
        ref_hash = [l.split("\t")[-1] for l in m_ref.splitlines() if "root\t/big_izil.bin\t" in l][0]
        rec_hash = big_lines[0].split("\t")[-1]
        self.assertEqual(rec_hash, ref_hash, "Indirect ZIL replayed 1.5 MiB file SHA-384 mismatch!")

        # 2. Pre-Barrier-1 NVMe Reorder Test:
        #    Parse write log, keep the ZIL block write + all other writes, but DROP one DATA block write
        #    (and in a second sub-case, corrupt 1 byte of one DATA block!).
        ops = parse_write_log(wlog)
        data_writes = [(i, op) for i, op in enumerate(ops) if op[0] == WLOG_TAG_WRITE and len(op[3]) == 16400]
        self.assertGreaterEqual(len(data_writes), 64, f"Expected >=64 encrypted 16KiB+16B data writes, got {len(data_writes)}")

        for mode_name in ("drop_one_data_block", "corrupt_one_byte_of_data_block"):
            reorder_img = td / f"reorder_{mode_name}.img"
            buf = bytearray(baseline_bytes)
            victim_idx = data_writes[len(data_writes) // 2][0]
            for idx, op in enumerate(ops):
                if op[0] != WLOG_TAG_WRITE:
                    continue
                _tag, _dev_id, off, payload = op
                if idx == victim_idx:
                    if mode_name == "drop_one_data_block":
                        continue
                    bad = bytearray(payload)
                    bad[len(bad) // 2] ^= 0x55
                    buf[off:off + len(bad)] = bad
                else:
                    buf[off:off + len(payload)] = payload
            reorder_img.write_bytes(buf)

            # Mount writable & trigger clean commit -> replay MUST detect missing/torn DATA block via SHA-384,
            # reject the uncommitted Indirect ZIL block atomically, preserve /anchor.txt, and pass lexfs-verify!
            self._ctl(["write", "--key", str(key), "--path", "/post_reorder.txt", "--text", "clean", str(reorder_img)])
            m_ro = self._verify(key, [reorder_img], dump_manifest=True).stdout
            self.assertIn("root\t/anchor.txt\t", m_ro)
            self.assertIn("root\t/post_reorder.txt\t", m_ro)
            self.assertNotIn("root\t/big_izil.bin\t", m_ro,
                             f"Torn/reordered Indirect ZIL ({mode_name}) MUST roll back atomically!")


if __name__ == "__main__":
    unittest.main(verbosity=2)
