#!/usr/bin/env python3
"""Live SMP QEMU/KVM Verification Gate for Issue #3:
Lift Ring-0 Storage ABI Limits Blocking Multi-Org LexFS Scale.

Proves all 6 Issue #3 acceptance criteria end-to-end on live 2-vCPU QEMU/KVM:
  Boot 1 (Multi-Shard / Multi-Dataset / 64-bit Inode / OP_STATFS / Multi-Org):
    AC1: Full 64-bit ino: u64 end-to-end (colliding low-32 & low-16 bits:
         0x11223344_00010101 vs 0x55667788_00010101) across open, pread, pwrite,
         stat/fstat/statx, dup/dup2, fork, SCM_RIGHTS, flock, MAP_PRIVATE lazy
         PTE_FILE_RO (FileRoObj faulted from Core 0 AND AP Core 1), and OP_CLOSE_INODE.
    AC2: Live OP_STATFS (36) / REQ_STATFS (41) routed via statfs/fstatfs to v6
         server returning distinct per-dataset f_type, f_blocks, quota-adjusted
         f_bavail, and f_fsid, plus v5 SHM Page 0 +1664 fallback compatibility.
    AC3: >64 teams (teams 70, 71, 72 in Org 1 vs team 120 in Org 2) via
         SVC_CTX_EXT_MAGIC (44 B with orgId + teamId >= 64), v6 sidecar caller
         (orgId, teamId) propagation with zero aliasing, anti-team-splitting
         Org -> Team -> WLM fairness in diskq (ORG_SHARES + TEAM_SHARES), and
         VIP_F_HAS_TEAM_MASK256 acceptance in SYS_LEXELL_SET_VIP_TABLE.
    AC4: >= 128 concurrently mounted multiplexed datasets (130 datasets over 1
         Ring-3 shard via LEXFS_MOUNT_F_DATASET_ATTACH = 8), distinct datasetId
         routing, live OP_STATFS per dataset, and clean teardown on shard exit.
    AC5: Multi-shard CoreLexFsCache on Core 0 slot > 0 (slot 2) AND AP Core 1
         shard (slot 0 on Core 1), keyed by (datasetId, ino64): warm cache hits
         (0 extra Ring-3 OP_STAT/OP_OPEN calls) from both Core 0 and AP Core 1
         with zero cross-dataset aliasing for identical ino64 across datasets.
    Leak gate: live_pages == 22 on clean shutdown.

  Boot 2 (VFIO Large DMA Aperture on q35 + intel-iommu, 2-vCPU KVM):
    AC6: SYS_LEXELL_VFIO_CLAIM with reqDmaBytes = 2 MiB and 16 MiB (4096 pages)
         on Core 0 + simultaneous 4 MiB remote AP Core 1 claim (multi-page PFN
         directory), verifying 64 MiB VA stride separation (VFIO_DMA_SLOT_STRIDE),
         read/write across full DMA span, -EINVAL for > 16 MiB, and 0 leaked
         Ring-0 PMM frames vs baseline boot.
"""

from __future__ import annotations

import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
KERNEL_POC = TESTS_DIR.parent
REPO_ROOT = KERNEL_POC.parent.parent

LXLC = Path(
    os.environ.get("LEXELLC")
    or os.environ.get("LXLC")
    or (REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc")
)
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
QEMU = os.environ.get("QEMU") or "qemu-system-x86_64"
XORRISO = os.environ.get("XORRISO") or "xorriso"
LIMINE = os.environ.get("LIMINE") or "limine"
LIMINE_DIR = Path(os.environ.get("LIMINE_DIR") or "/usr/share/limine")


def run_checked(
    cmd: list[str],
    *,
    cwd: Path | None = None,
    env: dict[str, str] | None = None,
    timeout: int = 120,
) -> subprocess.CompletedProcess[str]:
    merged = os.environ.copy()
    if env:
        merged.update(env)
    res = subprocess.run(
        cmd,
        cwd=cwd or KERNEL_POC,
        env=merged,
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    if res.returncode != 0:
        raise RuntimeError(
            f"Command failed (rc={res.returncode}): {' '.join(cmd)}\n"
            f"--- stdout ---\n{res.stdout}\n--- stderr ---\n{res.stderr}"
        )
    return res


def build_limine_iso(iso_root: Path, iso_out: Path) -> None:
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(LIMINE_DIR / "limine-bios.sys", boot_dir / "limine-bios.sys")
    shutil.copy2(LIMINE_DIR / "limine-bios-cd.bin", boot_dir / "limine-bios-cd.bin")
    run_checked([
        XORRISO, "-as", "mkisofs",
        "-b", "boot/limine-bios-cd.bin",
        "-no-emul-boot", "-boot-load-size", "4", "-boot-info-table",
        str(iso_root), "-o", str(iso_out),
    ])
    subprocess.run(
        [LIMINE, "bios-install", str(iso_out)],
        stdin=subprocess.DEVNULL,
        capture_output=True,
        check=False,
    )


def parse_live_pages(log: str, label: str) -> int:
    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"{label}: missing telemetry line\n{log}")
    return int(tel_m.group(5))


def run_boot1_qemu(iso_path: Path, smp: int = 2, mem_mb: int = 512, timeout: int = 30) -> tuple[int, str, float]:
    t0 = time.monotonic()
    cmd = [
        QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", str(smp),
        "-m", f"{mem_mb}M",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-cdrom", str(iso_path),
    ]
    try:
        res = subprocess.run(
            cmd,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
    except subprocess.TimeoutExpired as exc:
        out = (exc.stdout.decode(errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")).replace("\r", "")
        raise RuntimeError(f"Boot 1 QEMU timed out after {timeout}s:\n{out}") from exc
    elapsed = time.monotonic() - t0
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")
    return res.returncode, log, elapsed


def run_vfio_q35_qemu(
    iso_path: Path,
    img0: Path,
    img1: Path,
    timeout: int = 60,
) -> tuple[int, str, float]:
    t0 = time.monotonic()
    cmd = [
        QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "2",
        "-m", "512M",
        "-machine", "q35,kernel-irqchip=split",
        "-device", "intel-iommu,intremap=on",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-device", "pcie-root-port,id=rp1,slot=1,chassis=1,bus=pcie.0,addr=0x10",
        "-device", "nvme,id=nvme0,serial=LEXVFIO0,bus=rp1,mdts=7",
        "-drive", f"file={img0},if=none,id=d0n1,format=raw",
        "-device", "nvme-ns,drive=d0n1,bus=nvme0,nsid=1",
        "-device", "pcie-root-port,id=rp2,slot=2,chassis=2,bus=pcie.0,addr=0x11",
        "-device", "nvme,id=nvme1,serial=LEXVFIO1,bus=rp2,mdts=7",
        "-drive", f"file={img1},if=none,id=d1n1,format=raw",
        "-device", "nvme-ns,drive=d1n1,bus=nvme1,nsid=1",
        "-cdrom", str(iso_path),
    ]
    res = subprocess.run(
        cmd,
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    elapsed = time.monotonic() - t0
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")
    return res.returncode, log, elapsed


BOOT1_TEST_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#define SYS_LEXELL_FS_MOUNT        1465L
#define SYS_LEXELL_FS_POLL         1466L
#define SYS_LEXELL_SET_VIP_TABLE   1473L
#define SYS_LEXELL_SET_SERVICE_CTX 1474L

#define LEXFS_MOUNT_F_V4             4U
#define LEXFS_MOUNT_F_DATASET_ATTACH 8U

#define LEXFS_SHM_V4_SIZE    28672
#define LEXFS_CHAN_SLOTS     32
#define LEXFS_PATH_SLOT_SPAN 8192
#define LEXFS_DATA_SLOT_SPAN 65536
#define LEXFS_CTRL_OFF       640
#define LEXFS_COST_OFF       1472
#define LEXFS_STATFS_OFF     1664
#define LEXFS_V6_EXT_OFF     1792

#define LEXFS_SHM_VERSION_V5   5U
#define LEXFS_SHM_VERSION_V6   6U
#define LEXFS_STATFS_MAGIC     0x53465335U
#define LEXFS_STAT_TIMES_MAGIC 0x54534D50U
#define LEXFS_STAT_EXT64_MAGIC 0x53543634U
#define LEXFS_SUPER_MAGIC      0x4c455846ULL
#define V5_CUSTOM_MAGIC        0x56355635ULL

#define LEXFS_READ_F_WANT_PIN  0x00010000U

#define OP_LOOKUP          1U
#define OP_STAT            2U
#define OP_OPEN_CREATE     3U
#define OP_READ            4U
#define OP_WRITE           5U
#define OP_SYNC            16U
#define OP_SHUTDOWN        17U
#define OP_GET_CACHE_PAGES 18U
#define OP_FLOCK           20U
#define OP_CLOSE_INODE     22U
#define OP_FS_PROC_EXIT    23U
#define OP_STATFS          36U

#define SVC_CTX_EXT_MAGIC  0x53564358ffffffffULL
#define VIP_F_HAS_TEAM_MASK256 0x0004U

#define INO64_A 0x1122334400010101ULL
#define INO64_B 0x5566778800010101ULL
#define INO64_SHARED_SLOT2 0x1000000000000042ULL
#define INO64_SHARED_AP1   0x2000000000000099ULL
#define BIG_FILE_SIZE      65536U
#define NUM_MUX_DATASETS   130

struct lexfs_chan_ctrl {
    volatile uint32_t req_head;
    volatile uint32_t req_tail;
    volatile uint32_t resp_head;
    volatile uint32_t resp_tail;
    volatile uint32_t wake_head;
    volatile uint32_t wake_tail;
    uint64_t path_arena_va;
    uint64_t data_arena_va;
    uint64_t bulk_wr_va;
    uint64_t bulk_rd_va;
    volatile uint32_t shutdown_flag;
    volatile uint32_t server_version;
    uint32_t req_ring[32];
    uint32_t resp_ring[32];
    uint64_t wake_tokens[64];
};
_Static_assert(sizeof(struct lexfs_chan_ctrl) == 832, "ctrl size");

struct lexfs_shm_hdr {
    uint32_t magic;
    uint32_t version;
    uint32_t req_seq;
    uint32_t op;
    uint32_t flags;
    uint32_t ino;
    uint64_t offset;
    uint64_t length;
    uint32_t mode;
    uint32_t path_len;
    uint32_t path2_len;
    uint32_t pad0;
    int64_t  resp_status;
    uint32_t resp_ino;
    uint32_t resp_mode;
    uint64_t resp_size;
    uint32_t resp_nlink;
    uint32_t resp_data_len;
    uint64_t resp_next_cursor;
    char     path[256];
    char     path2[256];
    uint64_t cache_bytes;
    uint64_t cache_hits;
    uint64_t cache_misses;
    uint64_t pinned_ro_pages;
};
_Static_assert(sizeof(struct lexfs_shm_hdr) == 640, "hdr size");

struct lexfs_shm_ext_v6 {
    uint64_t ino64;
    uint64_t resp_ino64;
    uint32_t dataset_id;
    uint32_t resp_gen;
    uint64_t dirfd1_ino64;
    uint64_t dirfd2_ino64;
    uint32_t caller_org_id;
    uint16_t caller_team_id;
    uint16_t ext_flags;
    uint64_t resp_st_dev;
    uint64_t reserved;
};
_Static_assert(sizeof(struct lexfs_shm_ext_v6) == 64, "ext_v6 size");

struct lexfs_statfs_shm {
    uint32_t magic;
    uint32_t namelen;
    uint64_t f_type;
    uint64_t f_bsize;
    uint64_t f_blocks;
    uint64_t f_bfree;
    uint64_t f_bavail;
    uint64_t f_files;
    uint64_t f_ffree;
    uint32_t fsid0;
    uint32_t fsid1;
    uint64_t f_frsize;
};
_Static_assert(sizeof(struct lexfs_statfs_shm) == 80, "statfs size");

struct shared_state {
    volatile uint32_t shard_a_ready;
    volatile uint32_t shard_v5_ready;
    volatile uint32_t shard_b_ready;
    volatile uint32_t shard_c_ready;
    volatile uint32_t shard_c_cpu;
    volatile uint32_t stop_all;
    volatile uint32_t shard_a_close_a_seen;
    volatile uint32_t shard_a_close_b_seen;
    volatile uint32_t shard_a_statfs_ops;
    volatile uint32_t shard_a_org_team_seen[4]; /* 0:(1,70), 1:(1,71), 2:(1,72), 3:(2,120) */
    volatile uint32_t shard_a_write_a_seen;
    volatile uint32_t shard_a_write_b_seen;
    volatile uint32_t shard_a_flock_a_held;
    volatile uint32_t shard_a_flock_b_held;
    volatile uint32_t shard_a_cost_mode;
    volatile uint32_t shard_b_stat_ops;
    volatile uint32_t shard_b_open_ops;
    volatile uint32_t shard_c_stat_ops;
    volatile uint32_t shard_c_open_ops;
    volatile uint32_t fairness_stop;
    volatile uint64_t fairness_ops[4];
};

static struct shared_state *g_sh;
static int g_fails = 0;

#define CHECK(cond, fmt, ...) do { \
    if (!(cond)) { \
        printf("[abi_scale] FAIL line %d: " fmt "\n", __LINE__, ##__VA_ARGS__); \
        g_fails++; \
    } \
} while (0)

static void pin_to_cpu(int cpu) {
    cpu_set_t set;
    CPU_ZERO(&set);
    CPU_SET(cpu, &set);
    (void)sched_setaffinity(0, sizeof(set), &set);
}

static struct lexfs_shm_hdr *slot_hdr(uint8_t *shm, uint32_t s) {
    return (struct lexfs_shm_hdr *)(shm + (1U + (s / 6U)) * 4096U + (s % 6U) * 640U);
}

static struct lexfs_shm_ext_v6 *slot_ext(uint8_t *shm, uint32_t s) {
    return (struct lexfs_shm_ext_v6 *)(shm + LEXFS_V6_EXT_OFF + s * 64U);
}

static void write_stat_meta(struct lexfs_shm_hdr *h, uint64_t st_dev, uint64_t st_ino, uint32_t gen) {
    uint8_t *p2 = (uint8_t *)h->path2;
    memset(p2, 0, 80);
    uint64_t ts = 1700000000ULL;
    memcpy(p2 + 0, &ts, 8);
    memcpy(p2 + 8, &ts, 8);
    memcpy(p2 + 16, &ts, 8);
    uint32_t tm = LEXFS_STAT_TIMES_MAGIC;
    memcpy(p2 + 36, &tm, 4);
    uint32_t em = LEXFS_STAT_EXT64_MAGIC;
    memcpy(p2 + 48, &em, 4);
    memcpy(p2 + 52, &gen, 4);
    memcpy(p2 + 56, &st_dev, 8);
    memcpy(p2 + 64, &st_ino, 8);
}

static void fill_statfs_payload(struct lexfs_statfs_shm *sf, uint64_t ftype, uint32_t dsid) {
    memset(sf, 0, sizeof(*sf));
    sf->magic    = LEXFS_STATFS_MAGIC;
    sf->namelen  = 255U;
    sf->f_type   = ftype;
    sf->f_bsize  = 4096ULL;
    sf->f_blocks = 10000ULL + (uint64_t)dsid;
    sf->f_bfree  = 7000ULL + (uint64_t)dsid;
    sf->f_bavail = 5000ULL + (uint64_t)dsid;
    sf->f_files  = 100000ULL;
    sf->f_ffree  = 99000ULL;
    sf->fsid0    = 0x4C455800U | (dsid & 0xffU);
    sf->fsid1    = 0xD5000000U | dsid;
    sf->f_frsize = 4096ULL;
}

static void push_resp(struct lexfs_chan_ctrl *ctrl, uint32_t s) {
    uint32_t rt = ctrl->resp_tail;
    ctrl->resp_ring[rt & 31U] = s;
    __sync_synchronize();
    ctrl->resp_tail = rt + 1U;
}

/* ----------------------------------------------------------------
 * Shard A (Core 0, slot 0): v6 server + 130 multiplexed datasets
 *   - Primary mount /ds_primary (datasetId = 100)
 *   - 130 attached datasets /ds/d001../ds/d130 (datasetId = 101..230)
 * ---------------------------------------------------------------- */
static void run_shard_a(void) {
    pin_to_cpu(0);
    uint8_t *shm  = mmap(NULL, LEXFS_SHM_V4_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    uint8_t *path = mmap(NULL, LEXFS_CHAN_SLOTS * LEXFS_PATH_SLOT_SPAN, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *data = mmap(NULL, LEXFS_CHAN_SLOTS * LEXFS_DATA_SLOT_SPAN, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *bwr  = mmap(NULL, LEXFS_CHAN_SLOTS * 2097152UL, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *brd  = mmap(NULL, LEXFS_CHAN_SLOTS * 2097152UL, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *bufA = mmap(NULL, BIG_FILE_SIZE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *bufB = mmap(NULL, BIG_FILE_SIZE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (shm == MAP_FAILED || path == MAP_FAILED || data == MAP_FAILED || bwr == MAP_FAILED || brd == MAP_FAILED || bufA == MAP_FAILED || bufB == MAP_FAILED) _exit(10);
    memset(shm, 0, LEXFS_SHM_V4_SIZE);

    for (uint32_t i = 0; i < BIG_FILE_SIZE; i++) {
        bufA[i] = (uint8_t)('A' + ((i >> 12) & 15));
        bufB[i] = (uint8_t)('a' + ((i >> 12) & 15));
    }

    struct lexfs_chan_ctrl *ctrl = (struct lexfs_chan_ctrl *)(shm + LEXFS_CTRL_OFF);
    ctrl->path_arena_va  = (uint64_t)(uintptr_t)path;
    ctrl->data_arena_va  = (uint64_t)(uintptr_t)data;
    ctrl->bulk_wr_va     = (uint64_t)(uintptr_t)bwr;
    ctrl->bulk_rd_va     = (uint64_t)(uintptr_t)brd;
    ctrl->server_version = LEXFS_SHM_VERSION_V6;
    fill_statfs_payload((struct lexfs_statfs_shm *)(shm + LEXFS_STATFS_OFF), LEXFS_SUPER_MAGIC, 100U);

    long handle = syscall(SYS_LEXELL_FS_MOUNT, (long)"/ds_primary", (long)shm, (long)LEXFS_MOUNT_F_V4, 100L);
    if (handle < 0) {
        printf("[shard_a] FAIL primary mount rc=%ld errno=%d\n", handle, errno);
        _exit(11);
    }

    /* Attach 130 multiplexed datasets onto Shard A's single Ring-3 handle */
    for (int d = 1; d <= NUM_MUX_DATASETS; d++) {
        char mp[32];
        snprintf(mp, sizeof(mp), "/ds/d%03d", d);
        long lid = syscall(SYS_LEXELL_FS_MOUNT, (long)mp, handle,
                           (long)(LEXFS_MOUNT_F_V4 | LEXFS_MOUNT_F_DATASET_ATTACH), (long)(100 + d));
        if (lid < 0) {
            printf("[shard_a] FAIL attach %s d=%d rc=%ld errno=%d\n", mp, d, lid, errno);
            _exit(12);
        }
    }

    __sync_synchronize();
    g_sh->shard_a_ready = 1U;

    uint32_t *costs = (uint32_t *)(shm + LEXFS_COST_OFF);
    long poll_rc = syscall(SYS_LEXELL_FS_POLL, handle, 0L, 0L);
    while (!g_sh->stop_all && poll_rc > 0) {
        uint32_t head = ctrl->req_head;
        uint32_t tail = ctrl->req_tail;
        __sync_synchronize();
        int got_shutdown = 0;
        while (head != tail) {
            uint32_t s = ctrl->req_ring[head & 31U];
            head++;
            if (s >= LEXFS_CHAN_SLOTS) continue;
            struct lexfs_shm_hdr *h = slot_hdr(shm, s);
            struct lexfs_shm_ext_v6 *ext = slot_ext(shm, s);
            uint8_t *dp = data + s * LEXFS_DATA_SLOT_SPAN;
            uint32_t op = h->op;
            uint64_t ino64 = (ext->ino64 != 0ULL) ? ext->ino64 : (uint64_t)h->ino;
            uint32_t dsid  = ext->dataset_id ? ext->dataset_id : 100U;

            /* Record observed v6 sidecar (orgId, teamId) */
            if (ext->caller_org_id == 1U && ext->caller_team_id == 70U) g_sh->shard_a_org_team_seen[0]++;
            if (ext->caller_org_id == 1U && ext->caller_team_id == 71U) g_sh->shard_a_org_team_seen[1]++;
            if (ext->caller_org_id == 1U && ext->caller_team_id == 72U) g_sh->shard_a_org_team_seen[2]++;
            if (ext->caller_org_id == 2U && ext->caller_team_id == 120U) g_sh->shard_a_org_team_seen[3]++;

            h->resp_status = 0;
            h->resp_ino = 0;
            h->resp_mode = 0;
            h->resp_size = 0;
            h->resp_nlink = 0;
            h->resp_data_len = 0;
            h->resp_next_cursor = 0;
            ext->resp_ino64 = 0ULL;
            ext->resp_gen = 0U;

            if (op == OP_SHUTDOWN) {
                got_shutdown = 1;
            } else if (op == OP_STATFS) {
                g_sh->shard_a_statfs_ops++;
                struct lexfs_statfs_shm sf;
                fill_statfs_payload(&sf, LEXFS_SUPER_MAGIC, dsid);
                memcpy(dp, &sf, sizeof(sf));
                memcpy(h->path2, &sf, sizeof(sf));
                h->resp_data_len = (uint32_t)sizeof(sf);
            } else if (op == OP_STAT || op == OP_LOOKUP || op == OP_OPEN_CREATE) {
                uint64_t target_ino = ino64;
                uint64_t target_sz = 0;
                uint32_t target_mode = 0100644U;
                if (target_ino == 0ULL) {
                    if (h->path_len == 0U || strcmp(h->path, "") == 0) {
                        target_ino = 1ULL;
                        target_mode = 0040755U;
                    } else if (dsid == 100U && strcmp(h->path, "hi_a") == 0) {
                        target_ino = INO64_A;
                        target_sz = BIG_FILE_SIZE;
                    } else if (dsid == 100U && strcmp(h->path, "hi_b") == 0) {
                        target_ino = INO64_B;
                        target_sz = BIG_FILE_SIZE;
                    } else if (dsid == 100U && strcmp(h->path, "fair") == 0) {
                        target_ino = 0x3300000000000001ULL;
                        target_sz = 4096U;
                    } else if (dsid >= 101U && dsid <= (uint32_t)(100 + NUM_MUX_DATASETS) && strcmp(h->path, "id") == 0) {
                        target_ino = (0x77000000ULL << 32) | (uint64_t)dsid;
                        target_sz = 16U;
                    } else {
                        h->resp_status = -ENOENT;
                    }
                } else {
                    if (target_ino == 1ULL) {
                        target_mode = 0040755U;
                    } else if (target_ino == INO64_A || target_ino == INO64_B) {
                        target_sz = BIG_FILE_SIZE;
                    } else if (target_ino == 0x3300000000000001ULL) {
                        target_sz = 4096U;
                    } else if ((target_ino >> 32) == 0x77000000ULL) {
                        target_sz = 16U;
                    } else {
                        h->resp_status = -ENOENT;
                    }
                }
                if (h->resp_status == 0) {
                    h->resp_ino = (uint32_t)(target_ino & 0xffffffffULL);
                    ext->resp_ino64 = target_ino;
                    ext->resp_gen = 42U;
                    h->resp_mode = target_mode;
                    h->resp_size = target_sz;
                    h->resp_nlink = 1U | 0x80000000U;
                    if (op == OP_STAT || op == OP_OPEN_CREATE) {
                        write_stat_meta(h, (uint64_t)dsid, target_ino, 42U);
                    }
                }
            } else if (op == OP_READ) {
                if (ino64 == INO64_A || ino64 == INO64_B) {
                    uint8_t *src = (ino64 == INO64_A) ? bufA : bufB;
                    uint64_t off = h->offset;
                    uint64_t take = (off < BIG_FILE_SIZE) ? (BIG_FILE_SIZE - off) : 0ULL;
                    if (take > h->length) take = h->length;
                    if (take > LEXFS_DATA_SLOT_SPAN) take = LEXFS_DATA_SLOT_SPAN;
                    if (take > 0ULL) memcpy(dp, src + off, (size_t)take);
                    h->resp_status = (int64_t)take;
                    h->resp_data_len = (uint32_t)take;
                    h->resp_size = BIG_FILE_SIZE;
                    if (h->flags & LEXFS_READ_F_WANT_PIN) {
                        h->resp_ino = (uint32_t)(ino64 & 0xffffffffULL);
                        ext->resp_ino64 = ino64;
                        h->resp_mode = 0100644U | (1U << 16);
                    }
                } else if (ino64 == 0x3300000000000001ULL) {
                    if (g_sh->shard_a_cost_mode) {
                        /* Deterministic work loop so diskq cost accounting is cleanly measurable */
                        for (volatile int k = 0; k < 2000; k++) {}
                    }
                    uint64_t take = (h->length > 64ULL) ? 64ULL : h->length;
                    memset(dp, 'F', (size_t)take);
                    h->resp_status = (int64_t)take;
                    h->resp_data_len = (uint32_t)take;
                    h->resp_size = 4096U;
                } else if ((ino64 >> 32) == 0x77000000ULL) {
                    char tmp[32];
                    int n = snprintf(tmp, sizeof(tmp), "DS-%03u", (unsigned)dsid);
                    if ((uint64_t)n > h->length) n = (int)h->length;
                    memcpy(dp, tmp, (size_t)n);
                    h->resp_status = n;
                    h->resp_data_len = (uint32_t)n;
                    h->resp_size = 16U;
                } else {
                    h->resp_status = -ENOENT;
                }
            } else if (op == OP_WRITE) {
                if (ino64 == INO64_A) {
                    g_sh->shard_a_write_a_seen++;
                    uint64_t off = h->offset;
                    uint64_t take = (off < BIG_FILE_SIZE) ? (BIG_FILE_SIZE - off) : 0ULL;
                    if (take > h->length) take = h->length;
                    if (take > LEXFS_DATA_SLOT_SPAN) take = LEXFS_DATA_SLOT_SPAN;
                    if (take > 0ULL) memcpy(bufA + off, dp, (size_t)take);
                    h->resp_status = (int64_t)take;
                    h->resp_ino = (uint32_t)(ino64 & 0xffffffffULL);
                    ext->resp_ino64 = ino64;
                    h->resp_mode = 0100644U;
                    h->resp_size = BIG_FILE_SIZE;
                    h->resp_nlink = 1U;
                    h->resp_next_cursor = off + take;
                } else if (ino64 == INO64_B) {
                    g_sh->shard_a_write_b_seen++;
                    uint64_t off = h->offset;
                    uint64_t take = (off < BIG_FILE_SIZE) ? (BIG_FILE_SIZE - off) : 0ULL;
                    if (take > h->length) take = h->length;
                    if (take > LEXFS_DATA_SLOT_SPAN) take = LEXFS_DATA_SLOT_SPAN;
                    if (take > 0ULL) memcpy(bufB + off, dp, (size_t)take);
                    h->resp_status = (int64_t)take;
                    h->resp_ino = (uint32_t)(ino64 & 0xffffffffULL);
                    ext->resp_ino64 = ino64;
                    h->resp_mode = 0100644U;
                    h->resp_size = BIG_FILE_SIZE;
                    h->resp_nlink = 1U;
                    h->resp_next_cursor = off + take;
                } else {
                    h->resp_status = -ENOENT;
                }
            } else if (op == OP_GET_CACHE_PAGES) {
                uint8_t *src = (ino64 == INO64_A) ? bufA : (ino64 == INO64_B ? bufB : NULL);
                if (!src) {
                    h->resp_status = -ENOENT;
                } else {
                    uint32_t npgs = (uint32_t)(h->length / 4096ULL);
                    if (npgs > 16U) npgs = 16U;
                    uint64_t *vas = (uint64_t *)dp;
                    for (uint32_t p = 0; p < npgs; p++) {
                        uint64_t foff = h->offset + (uint64_t)p * 4096ULL;
                        vas[p] = (foff < BIG_FILE_SIZE) ? (uint64_t)(uintptr_t)(src + foff) : 0ULL;
                    }
                    h->resp_status = 0;
                    h->resp_ino = (uint32_t)(ino64 & 0xffffffffULL);
                    ext->resp_ino64 = ino64;
                    h->resp_mode = 0100644U;
                    h->resp_size = BIG_FILE_SIZE;
                    h->resp_nlink = 1U;
                    h->resp_data_len = npgs * 8U;
                }
            } else if (op == OP_FLOCK) {
                uint32_t fl = h->flags;
                volatile uint32_t *held = (ino64 == INO64_A) ? &g_sh->shard_a_flock_a_held
                                        : (ino64 == INO64_B) ? &g_sh->shard_a_flock_b_held : NULL;
                if (!held) {
                    h->resp_status = -ENOENT;
                } else if (fl & 8U) { /* LOCK_UN */
                    *held = 0U;
                    h->resp_status = 0;
                } else if (*held != 0U) {
                    h->resp_status = -EAGAIN;
                } else {
                    *held = 1U;
                    h->resp_status = 0;
                }
            } else if (op == OP_CLOSE_INODE) {
                if (ino64 == INO64_A) {
                    g_sh->shard_a_close_a_seen++;
                    if (h->flags & 1U) g_sh->shard_a_flock_a_held = 0U;
                } else if (ino64 == INO64_B) {
                    g_sh->shard_a_close_b_seen++;
                    if (h->flags & 1U) g_sh->shard_a_flock_b_held = 0U;
                }
                h->resp_status = 0;
            } else if (op == OP_SYNC || op == OP_FS_PROC_EXIT) {
                h->resp_status = 0;
                h->resp_nlink = 1U;
            } else {
                h->resp_status = -ENOSYS;
            }
            costs[s] = g_sh->shard_a_cost_mode ? 500U : 2U;
            push_resp(ctrl, s);
        }
        ctrl->req_head = head;
        if (got_shutdown) break;
        poll_rc = syscall(SYS_LEXELL_FS_POLL, handle, 1L, 0L);
    }
    _exit(0);
}

/* ----------------------------------------------------------------
 * Shard V5 (Core 0, slot 1): legacy v5 server testing SHM Page 0
 * +1664 statfs fallback compatibility (serverVersion = 5).
 * ---------------------------------------------------------------- */
static void run_shard_v5(void) {
    pin_to_cpu(0);
    uint8_t *shm  = mmap(NULL, LEXFS_SHM_V4_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    uint8_t *path = mmap(NULL, LEXFS_CHAN_SLOTS * LEXFS_PATH_SLOT_SPAN, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *data = mmap(NULL, LEXFS_CHAN_SLOTS * LEXFS_DATA_SLOT_SPAN, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *bwr  = mmap(NULL, LEXFS_CHAN_SLOTS * 2097152UL, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *brd  = mmap(NULL, LEXFS_CHAN_SLOTS * 2097152UL, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (shm == MAP_FAILED || path == MAP_FAILED || data == MAP_FAILED || bwr == MAP_FAILED || brd == MAP_FAILED) _exit(20);
    memset(shm, 0, LEXFS_SHM_V4_SIZE);

    struct lexfs_chan_ctrl *ctrl = (struct lexfs_chan_ctrl *)(shm + LEXFS_CTRL_OFF);
    ctrl->path_arena_va  = (uint64_t)(uintptr_t)path;
    ctrl->data_arena_va  = (uint64_t)(uintptr_t)data;
    ctrl->bulk_wr_va     = (uint64_t)(uintptr_t)bwr;
    ctrl->bulk_rd_va     = (uint64_t)(uintptr_t)brd;
    ctrl->server_version = LEXFS_SHM_VERSION_V5;
    fill_statfs_payload((struct lexfs_statfs_shm *)(shm + LEXFS_STATFS_OFF), V5_CUSTOM_MAGIC, 55U);

    long handle = syscall(SYS_LEXELL_FS_MOUNT, (long)"/v5_mnt", (long)shm, (long)LEXFS_MOUNT_F_V4, 0L);
    if (handle < 0) _exit(21);
    __sync_synchronize();
    g_sh->shard_v5_ready = 1U;

    long poll_rc = syscall(SYS_LEXELL_FS_POLL, handle, 0L, 0L);
    while (!g_sh->stop_all && poll_rc > 0) {
        uint32_t head = ctrl->req_head;
        uint32_t tail = ctrl->req_tail;
        __sync_synchronize();
        int got_shutdown = 0;
        while (head != tail) {
            uint32_t s = ctrl->req_ring[head & 31U];
            head++;
            if (s >= LEXFS_CHAN_SLOTS) continue;
            struct lexfs_shm_hdr *h = slot_hdr(shm, s);
            uint32_t op = h->op;
            h->resp_status = 0;
            if (op == OP_SHUTDOWN) {
                got_shutdown = 1;
            } else if (op == OP_STAT || op == OP_LOOKUP) {
                h->resp_ino = 1U;
                h->resp_mode = 0040755U;
                h->resp_nlink = 2U | 0x80000000U;
                write_stat_meta(h, 55ULL, 1ULL, 1U);
            } else if (op == OP_SYNC || op == OP_FS_PROC_EXIT) {
                h->resp_status = 0;
            } else {
                h->resp_status = -ENOSYS;
            }
            push_resp(ctrl, s);
        }
        ctrl->req_head = head;
        if (got_shutdown) break;
        poll_rc = syscall(SYS_LEXELL_FS_POLL, handle, 1L, 0L);
    }
    _exit(0);
}

/* ----------------------------------------------------------------
 * Generic multi-dataset cache shard:
 *   - Runs on Core 0 slot 2 (Shard B) or AP Core 1 slot 0 (Shard C)
 *   - Mounts primary ds1 + attached ds2, BOTH serving the exact same
 *     64-bit inode number with different sizes & payloads!
 * ---------------------------------------------------------------- */
struct cache_shard_cfg {
    int cpu;
    const char *mp1;
    const char *mp2;
    uint32_t ds1;
    uint32_t ds2;
    uint64_t shared_ino;
    const char *fname;
    const char *payload1;
    const char *payload2;
    volatile uint32_t *ready_flag;
    volatile uint32_t *stat_cnt;
    volatile uint32_t *open_cnt;
};

static void run_cache_shard(const struct cache_shard_cfg *cfg) {
    pin_to_cpu(cfg->cpu);
    uint8_t *shm  = mmap(NULL, LEXFS_SHM_V4_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    uint8_t *path = mmap(NULL, LEXFS_CHAN_SLOTS * LEXFS_PATH_SLOT_SPAN, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *data = mmap(NULL, LEXFS_CHAN_SLOTS * LEXFS_DATA_SLOT_SPAN, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *bwr  = mmap(NULL, LEXFS_CHAN_SLOTS * 2097152UL, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *brd  = mmap(NULL, LEXFS_CHAN_SLOTS * 2097152UL, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (shm == MAP_FAILED || path == MAP_FAILED || data == MAP_FAILED || bwr == MAP_FAILED || brd == MAP_FAILED) _exit(30);
    memset(shm, 0, LEXFS_SHM_V4_SIZE);

    struct lexfs_chan_ctrl *ctrl = (struct lexfs_chan_ctrl *)(shm + LEXFS_CTRL_OFF);
    ctrl->path_arena_va  = (uint64_t)(uintptr_t)path;
    ctrl->data_arena_va  = (uint64_t)(uintptr_t)data;
    ctrl->bulk_wr_va     = (uint64_t)(uintptr_t)bwr;
    ctrl->bulk_rd_va     = (uint64_t)(uintptr_t)brd;
    ctrl->server_version = LEXFS_SHM_VERSION_V6;
    fill_statfs_payload((struct lexfs_statfs_shm *)(shm + LEXFS_STATFS_OFF), LEXFS_SUPER_MAGIC, cfg->ds1);

    long handle = syscall(SYS_LEXELL_FS_MOUNT, (long)cfg->mp1, (long)shm, (long)LEXFS_MOUNT_F_V4, (long)cfg->ds1);
    if (handle < 0) {
        printf("[cache_shard cpu=%d] FAIL primary mount %s rc=%ld errno=%d\n", cfg->cpu, cfg->mp1, handle, errno);
        _exit(31);
    }
    long lid2 = syscall(SYS_LEXELL_FS_MOUNT, (long)cfg->mp2, handle,
                        (long)(LEXFS_MOUNT_F_V4 | LEXFS_MOUNT_F_DATASET_ATTACH), (long)cfg->ds2);
    if (lid2 < 0) {
        printf("[cache_shard cpu=%d] FAIL attach %s rc=%ld errno=%d\n", cfg->cpu, cfg->mp2, lid2, errno);
        _exit(32);
    }

    __sync_synchronize();
    *(cfg->ready_flag) = 1U;

    size_t len1 = strlen(cfg->payload1);
    size_t len2 = strlen(cfg->payload2);
    long poll_rc = syscall(SYS_LEXELL_FS_POLL, handle, 0L, 0L);
    while (!g_sh->stop_all && poll_rc > 0) {
        uint32_t head = ctrl->req_head;
        uint32_t tail = ctrl->req_tail;
        __sync_synchronize();
        int got_shutdown = 0;
        while (head != tail) {
            uint32_t s = ctrl->req_ring[head & 31U];
            head++;
            if (s >= LEXFS_CHAN_SLOTS) continue;
            struct lexfs_shm_hdr *h = slot_hdr(shm, s);
            struct lexfs_shm_ext_v6 *ext = slot_ext(shm, s);
            uint8_t *dp = data + s * LEXFS_DATA_SLOT_SPAN;
            uint32_t op = h->op;
            uint64_t ino64 = (ext->ino64 != 0ULL) ? ext->ino64 : (uint64_t)h->ino;
            uint32_t dsid  = ext->dataset_id ? ext->dataset_id : cfg->ds1;
            int is_ds2 = (dsid == cfg->ds2);
            const char *pay = is_ds2 ? cfg->payload2 : cfg->payload1;
            size_t plen = is_ds2 ? len2 : len1;

            h->resp_status = 0;
            h->resp_ino = 0;
            h->resp_mode = 0;
            h->resp_size = 0;
            h->resp_nlink = 0;
            h->resp_data_len = 0;
            ext->resp_ino64 = 0ULL;
            ext->resp_gen = 0U;

            if (op == OP_SHUTDOWN) {
                got_shutdown = 1;
            } else if (op == OP_STATFS) {
                struct lexfs_statfs_shm sf;
                fill_statfs_payload(&sf, LEXFS_SUPER_MAGIC, dsid);
                memcpy(dp, &sf, sizeof(sf));
                memcpy(h->path2, &sf, sizeof(sf));
                h->resp_data_len = (uint32_t)sizeof(sf);
            } else if (op == OP_STAT || op == OP_LOOKUP || op == OP_OPEN_CREATE) {
                if (op == OP_STAT) __sync_fetch_and_add(cfg->stat_cnt, 1U);
                if (op == OP_OPEN_CREATE) __sync_fetch_and_add(cfg->open_cnt, 1U);
                if (ino64 == cfg->shared_ino || (ino64 == 0ULL && strcmp(h->path, cfg->fname) == 0)) {
                    h->resp_ino = (uint32_t)(cfg->shared_ino & 0xffffffffULL);
                    ext->resp_ino64 = cfg->shared_ino;
                    ext->resp_gen = is_ds2 ? 202U : 101U;
                    h->resp_mode = 0100644U;
                    h->resp_size = (uint64_t)plen;
                    h->resp_nlink = 1U | 0x80000000U;
                    write_stat_meta(h, (uint64_t)dsid, cfg->shared_ino, ext->resp_gen);
                } else if (ino64 == 1ULL || (ino64 == 0ULL && h->path_len == 0U)) {
                    h->resp_ino = 1U;
                    ext->resp_ino64 = 1ULL;
                    h->resp_mode = 0040755U;
                    h->resp_nlink = 2U | 0x80000000U;
                    write_stat_meta(h, (uint64_t)dsid, 1ULL, 1U);
                } else {
                    h->resp_status = -ENOENT;
                }
            } else if (op == OP_READ) {
                if (ino64 == cfg->shared_ino) {
                    uint64_t off = h->offset;
                    uint64_t take = (off < plen) ? (plen - off) : 0ULL;
                    if (take > h->length) take = h->length;
                    if (take > 0ULL) memcpy(dp, pay + off, (size_t)take);
                    h->resp_status = (int64_t)take;
                    h->resp_data_len = (uint32_t)take;
                    h->resp_size = (uint64_t)plen;
                } else {
                    h->resp_status = -ENOENT;
                }
            } else if (op == OP_SYNC || op == OP_CLOSE_INODE || op == OP_FS_PROC_EXIT) {
                h->resp_status = 0;
                h->resp_nlink = 1U;
            } else {
                h->resp_status = -ENOSYS;
            }
            push_resp(ctrl, s);
        }
        ctrl->req_head = head;
        if (got_shutdown) break;
        poll_rc = syscall(SYS_LEXELL_FS_POLL, handle, 1L, 0L);
    }
    _exit(0);
}

/* AP thread verifying lazy PTE_FILE_RO (FileRoObj) and warm CoreLexFsCache on Core 1 */
struct ap_check_arg {
    const uint8_t *map_a;
    const uint8_t *map_b;
    int err;
};

static void *ap_verify_thread(void *arg) {
    struct ap_check_arg *a = (struct ap_check_arg *)arg;
    pin_to_cpu(1);
    a->err = 0;
    /* Touch middle + tail pages of colliding 64-bit inodes via lazy PTE_FILE_RO on AP Core 1 */
    for (uint32_t pg = 8; pg < 16; pg++) {
        uint8_t expA = (uint8_t)('A' + (pg & 15));
        uint8_t expB = (uint8_t)('a' + (pg & 15));
        if (a->map_a[pg * 4096U + 123] != expA) { a->err = 1; return NULL; }
        if (a->map_b[pg * 4096U + 123] != expB) { a->err = 2; return NULL; }
    }
    /* Warm stat on Core 0 slot 2 shard AND AP Core 1 shard from AP Core 1 */
    struct stat s1, s2, a1, a2;
    if (stat("/slot2_ds1/same", &s1) != 0 || s1.st_size != 16 || (uint64_t)s1.st_ino != INO64_SHARED_SLOT2) { a->err = 3; return NULL; }
    if (stat("/slot2_ds2/same", &s2) != 0 || s2.st_size != 29 || (uint64_t)s2.st_ino != INO64_SHARED_SLOT2) { a->err = 4; return NULL; }
    if (stat("/ap1_ds1/apfile", &a1) != 0 || a1.st_size != 12 || (uint64_t)a1.st_ino != INO64_SHARED_AP1) { a->err = 5; return NULL; }
    if (stat("/ap1_ds2/apfile", &a2) != 0 || a2.st_size != 24 || (uint64_t)a2.st_ino != INO64_SHARED_AP1) { a->err = 6; return NULL; }
    return NULL;
}

static int read_shard_c_stats(uint32_t *out_cpu, uint32_t *out_stat, uint32_t *out_open) {
    int fd = open("/ap1_ds1/stats", O_RDONLY);
    if (fd < 0) return -1;
    char buf[64];
    memset(buf, 0, sizeof(buf));
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    unsigned c = 0, st = 0, op = 0;
    if (sscanf(buf, "%u %u %u", &c, &st, &op) != 3) return -1;
    *out_cpu = c;
    *out_stat = st;
    *out_open = op;
    return 0;
}

static int set_svc_org_team(uint32_t svc_id, uint32_t org_id, uint16_t team_id) {
    uint8_t ext[44];
    memset(ext, 0, sizeof(ext));
    uint32_t gen = 1U;
    uint16_t max_tasks = 64U;
    memcpy(ext + 0, &svc_id, 4);
    memcpy(ext + 4, &gen, 4);
    memcpy(ext + 28, &max_tasks, 2);
    memcpy(ext + 34, &team_id, 2);
    memcpy(ext + 40, &org_id, 4);
    return (int)syscall(SYS_LEXELL_SET_SERVICE_CTX, (long)SVC_CTX_EXT_MAGIC, (long)ext, 44L, 0L, 0L);
}

struct fair_thr_arg {
    int idx;
    int fd;
};

static void *fairness_thr_fn(void *arg) {
    struct fair_thr_arg *fa = (struct fair_thr_arg *)arg;
    char buf[64];
    while (!g_sh->fairness_stop) {
        ssize_t n = pread(fa->fd, buf, sizeof(buf), 0);
        if (n > 0) __sync_fetch_and_add(&g_sh->fairness_ops[fa->idx], 1ULL);
    }
    return NULL;
}

static void run_fairness_worker(int idx, uint32_t org_id, uint16_t team_id) {
    if (set_svc_org_team(500U + (uint32_t)idx, org_id, team_id) != 0) _exit(40 + idx);
    int fd = open("/ds_primary/fair", O_RDONLY);
    if (fd < 0) _exit(50 + idx);
    /* 12 threads per team (48 total > 32 SHM slots) so diskq.pick() actively arbitrates! */
    pthread_t th[12];
    pthread_attr_t attr;
    pthread_attr_init(&attr);
    pthread_attr_setstacksize(&attr, 65536);
    struct fair_thr_arg fa = { .idx = idx, .fd = fd };
    for (int t = 0; t < 12; t++) {
        if (pthread_create(&th[t], &attr, fairness_thr_fn, &fa) != 0) _exit(60 + idx);
    }
    for (int t = 0; t < 12; t++) pthread_join(th[t], NULL);
    close(fd);
    _exit(0);
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    pin_to_cpu(0);

    g_sh = mmap(NULL, sizeof(*g_sh), PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    if (g_sh == MAP_FAILED) { printf("[abi_scale] mmap shared failed\n"); return 1; }
    memset(g_sh, 0, sizeof(*g_sh));

    /* Launch Shard A (Core 0 slot 0), Shard V5 (Core 0 slot 1), Shard B (Core 0 slot 2), Shard C (Core 1 slot 0) */
    pid_t pid_a = fork();
    if (pid_a == 0) run_shard_a();
    while (!g_sh->shard_a_ready) usleep(1000);
    printf("[abi_scale] shard_a ready\n");

    pid_t pid_v5 = fork();
    if (pid_v5 == 0) run_shard_v5();
    while (!g_sh->shard_v5_ready) usleep(1000);
    printf("[abi_scale] shard_v5 ready\n");

    struct cache_shard_cfg cfg_b = {
        .cpu = 0, .mp1 = "/slot2_ds1", .mp2 = "/slot2_ds2",
        .ds1 = 301U, .ds2 = 302U, .shared_ino = INO64_SHARED_SLOT2, .fname = "same",
        .payload1 = "SLOT2-DS301-DATA",
        .payload2 = "SLOT2-DS302-DIFFERENT-PAYLOAD",
        .ready_flag = &g_sh->shard_b_ready,
        .stat_cnt = &g_sh->shard_b_stat_ops,
        .open_cnt = &g_sh->shard_b_open_ops,
    };
    pid_t pid_b = fork();
    if (pid_b == 0) run_cache_shard(&cfg_b);
    while (!g_sh->shard_b_ready) usleep(1000);
    printf("[abi_scale] shard_b ready\n");

    /* Launch Shard C as an independent process migrated to AP Core 1 via execve("/bin/shard_c") */
    pid_t pid_c = fork();
    if (pid_c == 0) {
        (void)set_svc_org_team(777U, 0U, 0U);
        pin_to_cpu(1);
        char *const argv[] = { "/bin/shard_c", NULL };
        char *const envp[] = { NULL };
        execve(argv[0], argv, envp);
        printf("[abi_scale] FAIL execve /bin/shard_c errno=%d\n", errno);
        _exit(39);
    }
    uint32_t sc_cpu = 99U, sc_st0 = 0U, sc_op0 = 0U;
    for (int tries = 0; tries < 200; tries++) {
        if (read_shard_c_stats(&sc_cpu, &sc_st0, &sc_op0) == 0) break;
        int st_c = 0;
        if (waitpid(pid_c, &st_c, WNOHANG) == pid_c) {
            printf("[abi_scale] FAIL shard_c exited early st=0x%x\n", st_c);
            return 1;
        }
        usleep(5000);
    }
    printf("[abi_scale] shard_c ready on cpu=%u\n", sc_cpu);
    CHECK(sc_cpu == 1U, "Shard C must run on AP Core 1 (got cpu=%u)", sc_cpu);

    /* === AC1: Full 64-bit ino: u64 end-to-end (colliding low-32 & low-16 bits) === */
    struct stat stA, stB, fstA, fstB;
    CHECK(stat("/ds_primary/hi_a", &stA) == 0 && (uint64_t)stA.st_ino == INO64_A && stA.st_size == BIG_FILE_SIZE,
          "stat hi_a ino=0x%llx sz=%lld", (unsigned long long)stA.st_ino, (long long)stA.st_size);
    CHECK(stat("/ds_primary/hi_b", &stB) == 0 && (uint64_t)stB.st_ino == INO64_B && stB.st_size == BIG_FILE_SIZE,
          "stat hi_b ino=0x%llx sz=%lld", (unsigned long long)stB.st_ino, (long long)stB.st_size);

    int fdA = open("/ds_primary/hi_a", O_RDWR);
    int fdB = open("/ds_primary/hi_b", O_RDWR);
    CHECK(fdA >= 0 && fdB >= 0, "open hi_a=%d hi_b=%d", fdA, fdB);
    CHECK(fstat(fdA, &fstA) == 0 && (uint64_t)fstA.st_ino == INO64_A, "fstat fdA ino=0x%llx", (unsigned long long)fstA.st_ino);
    CHECK(fstat(fdB, &fstB) == 0 && (uint64_t)fstB.st_ino == INO64_B, "fstat fdB ino=0x%llx", (unsigned long long)fstB.st_ino);

    /* pread / pwrite distinct colliding 64-bit inodes */
    uint8_t ra[16], rb[16];
    CHECK(pread(fdA, ra, 16, 0) == 16 && ra[0] == 'A', "pread fdA[0]=0x%x", ra[0]);
    CHECK(pread(fdB, rb, 16, 0) == 16 && rb[0] == 'a', "pread fdB[0]=0x%x", rb[0]);
    CHECK(pwrite(fdA, "A", 1, 0) == 1 && g_sh->shard_a_write_a_seen == 1U && g_sh->shard_a_write_b_seen == 0U,
          "pwrite fdA routed strictly to INO64_A");
    CHECK(pwrite(fdB, "a", 1, 0) == 1 && g_sh->shard_a_write_b_seen == 1U,
          "pwrite fdB routed strictly to INO64_B");

    /* dup/dup2 + flock isolation across colliding low-32 bits */
    int dupA = dup(fdA);
    CHECK(dupA >= 0, "dup fdA=%d", dupA);
    CHECK(flock(fdA, LOCK_EX | LOCK_NB) == 0, "flock EX fdA");
    CHECK(flock(fdB, LOCK_EX | LOCK_NB) == 0, "flock EX fdB must not collide with fdA");
    CHECK(flock(fdA, LOCK_UN) == 0 && flock(fdB, LOCK_UN) == 0, "flock UN");
    close(dupA);

    /* SCM_RIGHTS passing both colliding 64-bit inode FDs */
    int sp[2];
    CHECK(socketpair(AF_UNIX, SOCK_STREAM, 0, sp) == 0, "socketpair");
    {
        int send_fds[2] = { fdA, fdB };
        char cbuf[CMSG_SPACE(sizeof(send_fds))];
        memset(cbuf, 0, sizeof(cbuf));
        char dummy = 'X';
        struct iovec iov = { .iov_base = &dummy, .iov_len = 1 };
        struct msghdr msg;
        memset(&msg, 0, sizeof(msg));
        msg.msg_iov = &iov; msg.msg_iovlen = 1;
        msg.msg_control = cbuf; msg.msg_controllen = sizeof(cbuf);
        struct cmsghdr *cm = CMSG_FIRSTHDR(&msg);
        cm->cmsg_level = SOL_SOCKET; cm->cmsg_type = SCM_RIGHTS; cm->cmsg_len = CMSG_LEN(sizeof(send_fds));
        memcpy(CMSG_DATA(cm), send_fds, sizeof(send_fds));
        CHECK(sendmsg(sp[0], &msg, 0) == 1, "sendmsg SCM_RIGHTS 64-bit inos");

        char rbuf[CMSG_SPACE(sizeof(send_fds))];
        memset(rbuf, 0, sizeof(rbuf));
        char rch = 0;
        struct iovec riov = { .iov_base = &rch, .iov_len = 1 };
        struct msghdr rmsg;
        memset(&rmsg, 0, sizeof(rmsg));
        rmsg.msg_iov = &riov; rmsg.msg_iovlen = 1;
        rmsg.msg_control = rbuf; rmsg.msg_controllen = sizeof(rbuf);
        CHECK(recvmsg(sp[1], &rmsg, 0) == 1, "recvmsg SCM_RIGHTS");
        struct cmsghdr *rcm = CMSG_FIRSTHDR(&rmsg);
        int recv_fds[2] = { -1, -1 };
        if (rcm) memcpy(recv_fds, CMSG_DATA(rcm), sizeof(recv_fds));
        struct stat srA, srB;
        uint8_t rca = 0, rcb = 0;
        CHECK(recv_fds[0] >= 0 && fstat(recv_fds[0], &srA) == 0 && (uint64_t)srA.st_ino == INO64_A &&
              pread(recv_fds[0], &rca, 1, 0) == 1 && rca == 'A',
              "SCM_RIGHTS recv fdA ino=0x%llx ch=%c", (unsigned long long)srA.st_ino, rca);
        CHECK(recv_fds[1] >= 0 && fstat(recv_fds[1], &srB) == 0 && (uint64_t)srB.st_ino == INO64_B &&
              pread(recv_fds[1], &rcb, 1, 0) == 1 && rcb == 'a',
              "SCM_RIGHTS recv fdB ino=0x%llx ch=%c", (unsigned long long)srB.st_ino, rcb);
        if (recv_fds[0] >= 0) close(recv_fds[0]);
        if (recv_fds[1] >= 0) close(recv_fds[1]);
    }
    close(sp[0]); close(sp[1]);

    /* fork() inheritance of colliding 64-bit inode FDs */
    pid_t fp = fork();
    if (fp == 0) {
        uint8_t ca = 0, cb = 0;
        if (pread(fdA, &ca, 1, 4096) != 1 || ca != 'B') _exit(1);
        if (pread(fdB, &cb, 1, 4096) != 1 || cb != 'b') _exit(2);
        _exit(0);
    }
    int fst = 0;
    CHECK(waitpid(fp, &fst, 0) == fp && WIFEXITED(fst) && WEXITSTATUS(fst) == 0, "fork 64-bit FD read st=%d", fst);

    /* MAP_PRIVATE lazy PTE_FILE_RO (FileRoObj) across colliding 64-bit inodes on Core 0 + AP Core 1 */
    uint8_t *mapA = mmap(NULL, BIG_FILE_SIZE, PROT_READ, MAP_PRIVATE, fdA, 0);
    uint8_t *mapB = mmap(NULL, BIG_FILE_SIZE, PROT_READ, MAP_PRIVATE, fdB, 0);
    CHECK(mapA != MAP_FAILED && mapB != MAP_FAILED, "mmap lazy PTE_FILE_RO");
    if (mapA != MAP_FAILED && mapB != MAP_FAILED) {
        for (uint32_t pg = 0; pg < 8; pg++) {
            CHECK(mapA[pg * 4096U + 7] == (uint8_t)('A' + (pg & 15)), "Core 0 PTE_FILE_RO mapA pg=%u", pg);
            CHECK(mapB[pg * 4096U + 7] == (uint8_t)('a' + (pg & 15)), "Core 0 PTE_FILE_RO mapB pg=%u", pg);
        }
    }

    /* === AC5: Multi-shard CoreLexFsCache on Core 0 slot 2 AND AP Core 1 shard === */
    struct stat sb1, sb2, sc1, sc2;
    CHECK(stat("/slot2_ds1/same", &sb1) == 0 && sb1.st_size == 16 && (uint64_t)sb1.st_ino == INO64_SHARED_SLOT2,
          "cold stat slot2_ds1 sz=%lld ino=0x%llx", (long long)sb1.st_size, (unsigned long long)sb1.st_ino);
    CHECK(stat("/slot2_ds2/same", &sb2) == 0 && sb2.st_size == 29 && (uint64_t)sb2.st_ino == INO64_SHARED_SLOT2,
          "cold stat slot2_ds2 sz=%lld ino=0x%llx", (long long)sb2.st_size, (unsigned long long)sb2.st_ino);
    CHECK(stat("/ap1_ds1/apfile", &sc1) == 0 && sc1.st_size == 12 && (uint64_t)sc1.st_ino == INO64_SHARED_AP1,
          "cold stat ap1_ds1 sz=%lld ino=0x%llx", (long long)sc1.st_size, (unsigned long long)sc1.st_ino);
    CHECK(stat("/ap1_ds2/apfile", &sc2) == 0 && sc2.st_size == 24 && (uint64_t)sc2.st_ino == INO64_SHARED_AP1,
          "cold stat ap1_ds2 sz=%lld ino=0x%llx", (long long)sc2.st_size, (unsigned long long)sc2.st_ino);

    /* Snapshot Ring-3 OP_STAT/OP_OPEN counters, then verify warm hits from Core 0 AND AP Core 1! */
    uint32_t sb_stat_pre = g_sh->shard_b_stat_ops, sb_open_pre = g_sh->shard_b_open_ops;
    uint32_t sc_stat_pre = 0U, sc_open_pre = 0U, sc_cpu_chk = 0U;
    CHECK(read_shard_c_stats(&sc_cpu_chk, &sc_stat_pre, &sc_open_pre) == 0, "read shard_c stats pre");
    for (int rep = 0; rep < 4; rep++) {
        CHECK(stat("/slot2_ds1/same", &sb1) == 0 && sb1.st_size == 16, "warm stat slot2_ds1");
        CHECK(stat("/slot2_ds2/same", &sb2) == 0 && sb2.st_size == 29, "warm stat slot2_ds2");
        CHECK(stat("/ap1_ds1/apfile", &sc1) == 0 && sc1.st_size == 12, "warm stat ap1_ds1");
        CHECK(stat("/ap1_ds2/apfile", &sc2) == 0 && sc2.st_size == 24, "warm stat ap1_ds2");
    }
    /* Run AP Core 1 thread for both lazy PTE_FILE_RO tail pages AND warm CoreLexFsCache hits! */
    struct ap_check_arg ap_arg = { .map_a = mapA, .map_b = mapB, .err = -1 };
    pthread_t th;
    CHECK(pthread_create(&th, NULL, ap_verify_thread, &ap_arg) == 0, "pthread_create AP");
    CHECK(pthread_join(th, NULL) == 0 && ap_arg.err == 0, "AP verify err=%d", ap_arg.err);

    /* Warm cached opens on Core 0 slot 2 shard and read distinct payloads despite identical ino64 */
    int s2f1 = open("/slot2_ds1/same", O_RDONLY);
    int s2f2 = open("/slot2_ds2/same", O_RDONLY);
    char b1[64] = {0}, b2[64] = {0};
    CHECK(s2f1 >= 0 && pread(s2f1, b1, sizeof(b1) - 1, 0) == 16 && strcmp(b1, "SLOT2-DS301-DATA") == 0,
          "slot2_ds1 cached open+read '%s'", b1);
    CHECK(s2f2 >= 0 && pread(s2f2, b2, sizeof(b2) - 1, 0) == 29 && strcmp(b2, "SLOT2-DS302-DIFFERENT-PAYLOAD") == 0,
          "slot2_ds2 cached open+read '%s'", b2);
    close(s2f1); close(s2f2);

    int apf1 = open("/ap1_ds1/apfile", O_RDONLY);
    int apf2 = open("/ap1_ds2/apfile", O_RDONLY);
    char a1buf[64] = {0}, a2buf[64] = {0};
    CHECK(apf1 >= 0 && pread(apf1, a1buf, sizeof(a1buf) - 1, 0) == 12 && strcmp(a1buf, "AP1-DS401-OK") == 0,
          "ap1_ds1 read '%s'", a1buf);
    CHECK(apf2 >= 0 && pread(apf2, a2buf, sizeof(a2buf) - 1, 0) == 24 && strcmp(a2buf, "AP1-DS402-DISTINCT-VALUE") == 0,
          "ap1_ds2 read '%s'", a2buf);
    close(apf1); close(apf2);

    uint32_t sc_stat_post = 0U, sc_open_post = 0U;
    CHECK(read_shard_c_stats(&sc_cpu_chk, &sc_stat_post, &sc_open_post) == 0, "read shard_c stats post");
    CHECK(g_sh->shard_b_stat_ops == sb_stat_pre && g_sh->shard_b_open_ops == sb_open_pre,
          "Core 0 slot 2 warm cache hits (stat %u==%u, open %u==%u)",
          g_sh->shard_b_stat_ops, sb_stat_pre, g_sh->shard_b_open_ops, sb_open_pre);
    CHECK(sc_stat_post == sc_stat_pre && sc_open_post == sc_open_pre,
          "AP Core 1 shard warm cache hits (stat %u==%u, open %u==%u)",
          sc_stat_post, sc_stat_pre, sc_open_post, sc_open_pre);
    printf("[abi_scale] PASS AC5: multi-shard CoreLexFsCache on slot 2 & AP Core 1 (0 extra Ring-3 ops, 0 cross-dataset aliasing)\n");

    if (mapA != MAP_FAILED) munmap(mapA, BIG_FILE_SIZE);
    if (mapB != MAP_FAILED) munmap(mapB, BIG_FILE_SIZE);

    /* Close both colliding 64-bit inode FDs (with flock previously used -> OP_CLOSE_INODE) */
    close(fdA);
    close(fdB);
    usleep(20000);
    printf("[abi_scale] PASS AC1: full 64-bit ino: u64 end-to-end (colliding lo32/lo16 across stat/open/rw/dup/fork/SCM_RIGHTS/flock/PTE_FILE_RO Core0+AP1)\n");

    /* === AC2 & AC4: 130 multiplexed datasets + live per-dataset OP_STATFS + v5 fallback === */
    uint32_t sf_pre = g_sh->shard_a_statfs_ops;
    for (int d = 1; d <= NUM_MUX_DATASETS; d++) {
        char p[48], rdb[32], exp[32];
        snprintf(p, sizeof(p), "/ds/d%03d/id", d);
        int fd = open(p, O_RDONLY);
        CHECK(fd >= 0, "open mux dataset %s", p);
        memset(rdb, 0, sizeof(rdb));
        ssize_t n = (fd >= 0) ? read(fd, rdb, sizeof(rdb) - 1) : -1;
        snprintf(exp, sizeof(exp), "DS-%03d", 100 + d);
        CHECK(n == 6 && strcmp(rdb, exp) == 0, "mux dataset %d got '%s' exp '%s'", d, rdb, exp);
        if (d == 1 || d == 65 || d == NUM_MUX_DATASETS) {
            struct statfs sf_p, sf_f;
            char mp[32];
            snprintf(mp, sizeof(mp), "/ds/d%03d", d);
            CHECK(statfs(mp, &sf_p) == 0 && (uint64_t)sf_p.f_type == LEXFS_SUPER_MAGIC &&
                  (uint64_t)sf_p.f_blocks == (uint64_t)(10000 + 100 + d) &&
                  (uint64_t)sf_p.f_bavail == (uint64_t)(5000 + 100 + d),
                  "live OP_STATFS(%s) blocks=%llu bavail=%llu", mp,
                  (unsigned long long)sf_p.f_blocks, (unsigned long long)sf_p.f_bavail);
            CHECK(fd >= 0 && fstatfs(fd, &sf_f) == 0 &&
                  sf_f.f_blocks == sf_p.f_blocks && sf_f.f_bavail == sf_p.f_bavail,
                  "live fstatfs(d%03d) mismatch", d);
        }
        if (fd >= 0) close(fd);
    }
    CHECK(g_sh->shard_a_statfs_ops >= sf_pre + 6U, "OP_STATFS routed live to v6 server (%u >= %u)",
          g_sh->shard_a_statfs_ops, sf_pre + 6U);

    struct statfs sf_v5;
    CHECK(statfs("/v5_mnt", &sf_v5) == 0 && (uint64_t)sf_v5.f_type == V5_CUSTOM_MAGIC &&
          (uint64_t)sf_v5.f_blocks == 10055ULL,
          "v5 SHM Page 0 +1664 fallback statfs type=0x%llx blocks=%llu",
          (unsigned long long)sf_v5.f_type, (unsigned long long)sf_v5.f_blocks);
    printf("[abi_scale] PASS AC2+AC4: 130 multiplexed datasets on 1 shard + live OP_STATFS + v5 fallback\n");

    /* === AC3: >64 teams (70, 71, 72 in Org 1 vs 120 in Org 2) + Org -> Team -> WLM fairness === */
    struct { uint16_t team, share, pct, org_id; } tcfg[4] = {
        { 70, 100, 25, 1 },
        { 71, 100, 25, 1 },
        { 72, 100, 25, 1 },
        { 120, 100, 25, 2 },
    };
    struct { uint16_t org_id, share; uint32_t pad; } ocfg[2] = {
        { 1, 100, 0 },
        { 2, 100, 0 },
    };
    CHECK(syscall(SYS_LEXELL_SET_VIP_TABLE, (long)tcfg, 4L, 0L, 7L << 8) == 0, "TEAM_SHARES (>63 teams + orgId)");
    CHECK(syscall(SYS_LEXELL_SET_VIP_TABLE, (long)ocfg, 2L, 0L, 10L << 8) == 0, "ORG_SHARES (Org 1 & Org 2)");

    /* Verify VIP_F_HAS_TEAM_MASK256 policy table publication accepts >63 teams cleanly */
    struct {
        uint32_t vip_ip;
        uint16_t vip_port;
        uint16_t flags;
        uint32_t target_ip;
        uint16_t target_port;
        uint8_t  qos_class;
        uint8_t  enclave_id;
        uint32_t service_id;
        uint32_t generation;
        uint16_t weight;
        uint16_t owner_team_id;
        uint32_t rsv;
        uint64_t allowed_teams_mask;
    } vip_row;
    memset(&vip_row, 0, sizeof(vip_row));
    vip_row.vip_ip = 0x0a000001U;
    vip_row.vip_port = 8080U;
    vip_row.flags = VIP_F_HAS_TEAM_MASK256;
    vip_row.target_ip = 0x0a000002U;
    vip_row.target_port = 8080U;
    vip_row.service_id = 900U;
    vip_row.generation = 1U;
    vip_row.weight = 100U;
    vip_row.owner_team_id = 120U;
    uint8_t pol_row[96];
    memset(pol_row, 0, sizeof(pol_row));
    /* Bit 120 in 256-bit mask at offset +64 of policy row */
    uint64_t mask256[4] = { 0ULL, 1ULL << (120 - 64), 0ULL, 0ULL };
    memcpy(pol_row + 64, mask256, 32);
    CHECK(syscall(SYS_LEXELL_SET_VIP_TABLE, (long)&vip_row, 1L, (long)pol_row, 0L) == 0,
          "VIP_F_HAS_TEAM_MASK256 publish with owner_team=120");
    /* Clear VIP table cleanly */
    CHECK(syscall(SYS_LEXELL_SET_VIP_TABLE, 0L, 0L, 0L, 0L) == 0, "clear VIP table");

    /* Run anti-team-splitting Org fairness burst: 3 workers in Org 1 (teams 70,71,72) vs 1 in Org 2 (team 120) */
    g_sh->shard_a_cost_mode = 1U;
    pid_t wp[4];
    uint32_t w_org[4]  = { 1U, 1U, 1U, 2U };
    uint16_t w_team[4] = { 70U, 71U, 72U, 120U };
    for (int i = 0; i < 4; i++) {
        wp[i] = fork();
        if (wp[i] == 0) run_fairness_worker(i, w_org[i], w_team[i]);
    }
    usleep(600000);
    g_sh->fairness_stop = 1U;
    for (int i = 0; i < 4; i++) {
        int wst = 0;
        CHECK(waitpid(wp[i], &wst, 0) == wp[i] && WIFEXITED(wst) && WEXITSTATUS(wst) == 0, "fairness worker %d st=%d", i, wst);
    }
    g_sh->shard_a_cost_mode = 0U;

    uint64_t org1_ops = g_sh->fairness_ops[0] + g_sh->fairness_ops[1] + g_sh->fairness_ops[2];
    uint64_t org2_ops = g_sh->fairness_ops[3];
    uint64_t tot_ops = org1_ops + org2_ops;
    unsigned org2_pct = (tot_ops > 0ULL) ? (unsigned)((org2_ops * 100ULL) / tot_ops) : 0U;
    CHECK(g_sh->shard_a_org_team_seen[0] > 0U && g_sh->shard_a_org_team_seen[1] > 0U &&
          g_sh->shard_a_org_team_seen[2] > 0U && g_sh->shard_a_org_team_seen[3] > 0U,
          "v6 sidecar propagated all (orgId, teamId>63): seen=[%u,%u,%u,%u]",
          g_sh->shard_a_org_team_seen[0], g_sh->shard_a_org_team_seen[1],
          g_sh->shard_a_org_team_seen[2], g_sh->shard_a_org_team_seen[3]);
    CHECK(org1_ops > 20ULL && org2_ops > 20ULL && org2_pct >= 35U && org2_pct <= 65U,
          "Org -> Team -> WLM anti-splitting fairness: org1(3 teams)=%llu org2(1 team)=%llu (org2=%u%%, want 35..65%%)",
          (unsigned long long)org1_ops, (unsigned long long)org2_ops, org2_pct);
    printf("[abi_scale] PASS AC3: >64 teams (70,71,72 vs 120) + Org -> Team -> WLM fairness (org1=%llu org2=%llu -> %u%%) + VIP_F_HAS_TEAM_MASK256\n",
           (unsigned long long)org1_ops, (unsigned long long)org2_ops, org2_pct);

    /* Cleanly stop all 4 shards so Ring-0 tears down all 135+ mounts & caches with 0 leaked pages */
    g_sh->stop_all = 1U;
    kill(pid_a, SIGTERM);
    kill(pid_v5, SIGTERM);
    kill(pid_b, SIGTERM);
    kill(pid_c, SIGTERM);
    int st_d = 0;
    waitpid(pid_a, &st_d, 0);
    waitpid(pid_v5, &st_d, 0);
    waitpid(pid_b, &st_d, 0);
    waitpid(pid_c, &st_d, 0);

    if (g_fails != 0) {
        printf("[abi_scale] BOOT1 FAILED (%d failures)\n", g_fails);
        return 1;
    }
    printf("[abi_scale] BOOT1 ALL CHECKS PASS\n");
    return 0;
}
"""

SHARD_C_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <unistd.h>

#define SYS_LEXELL_FS_MOUNT        1465L
#define SYS_LEXELL_FS_POLL         1466L
#define LEXFS_MOUNT_F_V4             4U
#define LEXFS_MOUNT_F_DATASET_ATTACH 8U
#define LEXFS_SHM_V4_SIZE    28672
#define LEXFS_CHAN_SLOTS     32
#define LEXFS_PATH_SLOT_SPAN 8192
#define LEXFS_DATA_SLOT_SPAN 65536
#define LEXFS_CTRL_OFF       640
#define LEXFS_STATFS_OFF     1664
#define LEXFS_V6_EXT_OFF     1792
#define LEXFS_SHM_VERSION_V6   6U
#define LEXFS_STATFS_MAGIC     0x53465335U
#define LEXFS_STAT_TIMES_MAGIC 0x54534D50U
#define LEXFS_STAT_EXT64_MAGIC 0x53543634U
#define LEXFS_SUPER_MAGIC      0x4c455846ULL
#define OP_LOOKUP      1U
#define OP_STAT        2U
#define OP_OPEN_CREATE 3U
#define OP_READ        4U
#define OP_SYNC        16U
#define OP_SHUTDOWN    17U
#define OP_CLOSE_INODE 22U
#define OP_FS_PROC_EXIT 23U
#define OP_STATFS      36U
#define INO64_SHARED_AP1 0x2000000000000099ULL
#define INO64_STATS      0x2000000000000002ULL

struct lexfs_chan_ctrl {
    volatile uint32_t req_head, req_tail, resp_head, resp_tail, wake_head, wake_tail;
    uint64_t path_arena_va, data_arena_va, bulk_wr_va, bulk_rd_va;
    volatile uint32_t shutdown_flag, server_version;
    uint32_t req_ring[32], resp_ring[32];
    uint64_t wake_tokens[64];
};
struct lexfs_shm_hdr {
    uint32_t magic, version, req_seq, op, flags, ino;
    uint64_t offset, length;
    uint32_t mode, path_len, path2_len, pad0;
    int64_t  resp_status;
    uint32_t resp_ino, resp_mode;
    uint64_t resp_size;
    uint32_t resp_nlink, resp_data_len;
    uint64_t resp_next_cursor;
    char     path[256], path2[256];
    uint64_t cache_bytes, cache_hits, cache_misses, pinned_ro_pages;
};
struct lexfs_shm_ext_v6 {
    uint64_t ino64, resp_ino64;
    uint32_t dataset_id, resp_gen;
    uint64_t dirfd1_ino64, dirfd2_ino64;
    uint32_t caller_org_id;
    uint16_t caller_team_id, ext_flags;
    uint64_t resp_st_dev, reserved;
};
struct lexfs_statfs_shm {
    uint32_t magic, namelen;
    uint64_t f_type, f_bsize, f_blocks, f_bfree, f_bavail, f_files, f_ffree;
    uint32_t fsid0, fsid1;
    uint64_t f_frsize;
};

static volatile sig_atomic_t g_stop = 0;
static void on_term(int sig) { (void)sig; g_stop = 1; }

static void write_stat_meta(struct lexfs_shm_hdr *h, uint64_t st_dev, uint64_t st_ino, uint32_t gen) {
    uint8_t *p2 = (uint8_t *)h->path2;
    memset(p2, 0, 80);
    uint64_t ts = 1700000000ULL;
    memcpy(p2 + 0, &ts, 8); memcpy(p2 + 8, &ts, 8); memcpy(p2 + 16, &ts, 8);
    uint32_t tm = LEXFS_STAT_TIMES_MAGIC, em = LEXFS_STAT_EXT64_MAGIC;
    memcpy(p2 + 36, &tm, 4); memcpy(p2 + 48, &em, 4);
    memcpy(p2 + 52, &gen, 4); memcpy(p2 + 56, &st_dev, 8); memcpy(p2 + 64, &st_ino, 8);
}

int main(void) {
    signal(SIGTERM, on_term);
    uint32_t my_cpu = (uint32_t)sched_getcpu();
    uint8_t *shm  = mmap(NULL, LEXFS_SHM_V4_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    uint8_t *path = mmap(NULL, LEXFS_CHAN_SLOTS * LEXFS_PATH_SLOT_SPAN, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *data = mmap(NULL, LEXFS_CHAN_SLOTS * LEXFS_DATA_SLOT_SPAN, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *bwr  = mmap(NULL, LEXFS_CHAN_SLOTS * 2097152UL, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *brd  = mmap(NULL, LEXFS_CHAN_SLOTS * 2097152UL, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (shm == MAP_FAILED || path == MAP_FAILED || data == MAP_FAILED || bwr == MAP_FAILED || brd == MAP_FAILED) return 30;
    memset(shm, 0, LEXFS_SHM_V4_SIZE);

    struct lexfs_chan_ctrl *ctrl = (struct lexfs_chan_ctrl *)(shm + LEXFS_CTRL_OFF);
    ctrl->path_arena_va  = (uint64_t)(uintptr_t)path;
    ctrl->data_arena_va  = (uint64_t)(uintptr_t)data;
    ctrl->bulk_wr_va     = (uint64_t)(uintptr_t)bwr;
    ctrl->bulk_rd_va     = (uint64_t)(uintptr_t)brd;
    ctrl->server_version = LEXFS_SHM_VERSION_V6;

    long handle = syscall(SYS_LEXELL_FS_MOUNT, (long)"/ap1_ds1", (long)shm, (long)LEXFS_MOUNT_F_V4, 401L);
    if (handle < 0) {
        printf("[shard_c cpu=%u] FAIL primary mount rc=%ld errno=%d\n", my_cpu, handle, errno);
        return 31;
    }
    long lid2 = syscall(SYS_LEXELL_FS_MOUNT, (long)"/ap1_ds2", handle,
                        (long)(LEXFS_MOUNT_F_V4 | LEXFS_MOUNT_F_DATASET_ATTACH), 402L);
    if (lid2 < 0) {
        printf("[shard_c cpu=%u] FAIL attach /ap1_ds2 rc=%ld errno=%d\n", my_cpu, lid2, errno);
        return 32;
    }

    const char *p1 = "AP1-DS401-OK";
    const char *p2 = "AP1-DS402-DISTINCT-VALUE";
    size_t l1 = strlen(p1), l2 = strlen(p2);
    uint32_t stat_ops = 0, open_ops = 0;

    long poll_rc = syscall(SYS_LEXELL_FS_POLL, handle, 0L, 0L);
    while (!g_stop && poll_rc > 0) {
        uint32_t head = ctrl->req_head, tail = ctrl->req_tail;
        __sync_synchronize();
        int got_shutdown = 0;
        while (head != tail) {
            uint32_t s = ctrl->req_ring[head & 31U];
            head++;
            if (s >= LEXFS_CHAN_SLOTS) continue;
            struct lexfs_shm_hdr *h = (struct lexfs_shm_hdr *)(shm + (1U + (s / 6U)) * 4096U + (s % 6U) * 640U);
            struct lexfs_shm_ext_v6 *ext = (struct lexfs_shm_ext_v6 *)(shm + LEXFS_V6_EXT_OFF + s * 64U);
            uint8_t *dp = data + s * LEXFS_DATA_SLOT_SPAN;
            uint32_t op = h->op;
            uint64_t ino64 = (ext->ino64 != 0ULL) ? ext->ino64 : (uint64_t)h->ino;
            uint32_t dsid = ext->dataset_id ? ext->dataset_id : 401U;
            int is_ds2 = (dsid == 402U);
            h->resp_status = 0; h->resp_ino = 0; h->resp_mode = 0; h->resp_size = 0;
            h->resp_nlink = 0; h->resp_data_len = 0; ext->resp_ino64 = 0ULL; ext->resp_gen = 0U;

            if (op == OP_SHUTDOWN) {
                got_shutdown = 1;
            } else if (op == OP_STATFS) {
                struct lexfs_statfs_shm sf;
                memset(&sf, 0, sizeof(sf));
                sf.magic = LEXFS_STATFS_MAGIC; sf.namelen = 255U; sf.f_type = LEXFS_SUPER_MAGIC;
                sf.f_bsize = 4096ULL; sf.f_frsize = 4096ULL;
                sf.f_blocks = 10000ULL + dsid; sf.f_bfree = 7000ULL + dsid; sf.f_bavail = 5000ULL + dsid;
                memcpy(dp, &sf, sizeof(sf)); memcpy(h->path2, &sf, sizeof(sf));
                h->resp_data_len = (uint32_t)sizeof(sf);
            } else if (op == OP_STAT || op == OP_LOOKUP || op == OP_OPEN_CREATE) {
                if (ino64 == INO64_STATS || (ino64 == 0ULL && strcmp(h->path, "stats") == 0)) {
                    h->resp_ino = (uint32_t)(INO64_STATS & 0xffffffffULL);
                    ext->resp_ino64 = INO64_STATS;
                    h->resp_mode = 0100644U;
                    h->resp_size = 32ULL;
                    h->resp_nlink = 1U; /* no worldX and no times -> never cached */
                    memset(h->path2, 0, 80);
                } else if (ino64 == INO64_SHARED_AP1 || (ino64 == 0ULL && strcmp(h->path, "apfile") == 0)) {
                    if (op == OP_STAT) stat_ops++;
                    if (op == OP_OPEN_CREATE) open_ops++;
                    h->resp_ino = (uint32_t)(INO64_SHARED_AP1 & 0xffffffffULL);
                    ext->resp_ino64 = INO64_SHARED_AP1;
                    ext->resp_gen = is_ds2 ? 202U : 101U;
                    h->resp_mode = 0100644U;
                    h->resp_size = is_ds2 ? (uint64_t)l2 : (uint64_t)l1;
                    h->resp_nlink = 1U | 0x80000000U;
                    write_stat_meta(h, (uint64_t)dsid, INO64_SHARED_AP1, ext->resp_gen);
                } else if (ino64 == 1ULL || (ino64 == 0ULL && h->path_len == 0U)) {
                    h->resp_ino = 1U; ext->resp_ino64 = 1ULL;
                    h->resp_mode = 0040755U; h->resp_nlink = 2U | 0x80000000U;
                    write_stat_meta(h, (uint64_t)dsid, 1ULL, 1U);
                } else {
                    h->resp_status = -ENOENT;
                }
            } else if (op == OP_READ) {
                if (ino64 == INO64_STATS) {
                    char tmp[64];
                    int n = snprintf(tmp, sizeof(tmp), "%u %u %u\n", my_cpu, stat_ops, open_ops);
                    if ((uint64_t)n > h->length) n = (int)h->length;
                    memcpy(dp, tmp, (size_t)n);
                    h->resp_status = n; h->resp_data_len = (uint32_t)n; h->resp_size = (uint64_t)n;
                } else if (ino64 == INO64_SHARED_AP1) {
                    const char *pay = is_ds2 ? p2 : p1;
                    size_t plen = is_ds2 ? l2 : l1;
                    uint64_t off = h->offset;
                    uint64_t take = (off < plen) ? (plen - off) : 0ULL;
                    if (take > h->length) take = h->length;
                    if (take > 0ULL) memcpy(dp, pay + off, (size_t)take);
                    h->resp_status = (int64_t)take; h->resp_data_len = (uint32_t)take; h->resp_size = (uint64_t)plen;
                } else {
                    h->resp_status = -ENOENT;
                }
            } else if (op == OP_SYNC || op == OP_CLOSE_INODE || op == OP_FS_PROC_EXIT) {
                h->resp_status = 0; h->resp_nlink = 1U;
            } else {
                h->resp_status = -ENOSYS;
            }
            uint32_t rt = ctrl->resp_tail;
            ctrl->resp_ring[rt & 31U] = s;
            __sync_synchronize();
            ctrl->resp_tail = rt + 1U;
        }
        ctrl->req_head = head;
        if (got_shutdown) break;
        poll_rc = syscall(SYS_LEXELL_FS_POLL, handle, 1L, 0L);
    }
    return 0;
}
"""

VFIO_TEST_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <unistd.h>

#define SYS_LEXELL_VFIO_CLAIM   1460L
#define SYS_LEXELL_VFIO_RELEASE 1462L

#define VFIO_DMA_SLOT_STRIDE    0x04000000ULL /* 64 MiB */
#define MB(n)                   ((uint64_t)(n) * 1024ULL * 1024ULL)

struct VfioDeviceInfo {
    uint64_t bar0Va;
    uint64_t bar0Size;
    uint64_t dmaVa;
    uint64_t dmaIova;
    uint32_t dmaSize;
    uint32_t handle;
    uint16_t bdf;
    uint16_t vendorId;
    uint16_t deviceId;
    uint16_t generation;
    uint32_t classCode;
    uint8_t  hasMsix;
    uint8_t  hasFlr;
    uint16_t domainId;
    uint64_t bar0Mapped;
};
_Static_assert(sizeof(struct VfioDeviceInfo) == 64, "VfioDeviceInfo size");

static int find_nvme_bdfs(uint32_t out_bdfs[4]) {
    int fd = open("/proc/pci", O_RDONLY);
    if (fd < 0) return 0;
    char buf[4096];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return 0;
    buf[n] = '\0';
    int found = 0;
    char *line = buf;
    while (line && *line && found < 4) {
        char *nl = strchr(line, '\n');
        if (nl) *nl = '\0';
        if (strstr(line, "class=0x010802") && strstr(line, "msix=1") && strstr(line, "flr=1")) {
            unsigned int bus = 0, dev = 0, func = 0;
            if (sscanf(line, "bdf=%x:%x.%x", &bus, &dev, &func) == 3) {
                out_bdfs[found++] = ((bus & 0xffU) << 16) | ((dev & 0xffU) << 8) | (func & 0xffU);
            }
        }
        line = nl ? (nl + 1) : NULL;
    }
    return found;
}

struct ap_vfio_arg {
    uint32_t bdf;
    struct VfioDeviceInfo info;
    long handle;
    volatile int claimed;
    volatile int release_go;
    int err;
};

static void *ap_vfio_claim_thread(void *arg) {
    struct ap_vfio_arg *a = (struct ap_vfio_arg *)arg;
    cpu_set_t set;
    CPU_ZERO(&set);
    CPU_SET(1, &set);
    (void)sched_setaffinity(0, sizeof(set), &set);

    memset(&a->info, 0, sizeof(a->info));
    a->handle = syscall(SYS_LEXELL_VFIO_CLAIM, (long)a->bdf, (long)&a->info, (long)MB(4));
    if (a->handle < 0) {
        a->err = -1;
        a->claimed = 1;
        return NULL;
    }
    if (a->info.dmaSize != MB(4)) {
        a->err = -2;
        a->claimed = 1;
        return NULL;
    }
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)a->info.dmaVa;
    p[0] = 0x5AU;
    p[MB(2)] = 0xA5U;
    p[MB(4) - 1] = 0x3CU;
    if (p[0] != 0x5AU || p[MB(2)] != 0xA5U || p[MB(4) - 1] != 0x3CU) {
        a->err = -3;
        a->claimed = 1;
        return NULL;
    }
    a->err = 0;
    __sync_synchronize();
    a->claimed = 1;
    while (!a->release_go) usleep(1000);
    if (syscall(SYS_LEXELL_VFIO_RELEASE, (long)a->info.handle) != 0) {
        a->err = -4;
    }
    return NULL;
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    cpu_set_t set;
    CPU_ZERO(&set);
    CPU_SET(0, &set);
    (void)sched_setaffinity(0, sizeof(set), &set);

    uint32_t bdfs[4];
    int n = find_nvme_bdfs(bdfs);
    if (n < 2) {
        printf("[vfio_scale] FAIL expected >= 2 NVMe PCI devices, found %d\n", n);
        return 1;
    }

    struct VfioDeviceInfo info0;
    memset(&info0, 0, sizeof(info0));

    /* 1. Oversized request (> 16 MiB) must fail cleanly with -EINVAL */
    long bad = syscall(SYS_LEXELL_VFIO_CLAIM, (long)bdfs[0], (long)&info0, (long)(MB(16) + 4096ULL));
    if (bad >= 0 || errno != EINVAL) {
        printf("[vfio_scale] FAIL >16MiB claim expected -EINVAL got rc=%ld errno=%d\n", bad, errno);
        return 2;
    }

    /* 2. 2 MiB claim on Core 0 */
    long h2m = syscall(SYS_LEXELL_VFIO_CLAIM, (long)bdfs[0], (long)&info0, (long)MB(2));
    if (h2m < 0 || info0.dmaSize != MB(2)) {
        printf("[vfio_scale] FAIL 2MiB claim rc=%ld errno=%d dmaSize=%u\n", h2m, errno, info0.dmaSize);
        return 3;
    }
    volatile uint8_t *p2 = (volatile uint8_t *)(uintptr_t)info0.dmaVa;
    p2[0] = 0x11U;
    p2[MB(2) - 1] = 0x22U;
    if (p2[0] != 0x11U || p2[MB(2) - 1] != 0x22U) return 4;
    if (syscall(SYS_LEXELL_VFIO_RELEASE, (long)info0.handle) != 0) return 5;

    /* 3. 16 MiB claim on Core 0 + simultaneous 4 MiB remote AP Core 1 claim on device 1 */
    memset(&info0, 0, sizeof(info0));
    long h16m = syscall(SYS_LEXELL_VFIO_CLAIM, (long)bdfs[0], (long)&info0, (long)MB(16));
    if (h16m < 0 || info0.dmaSize != MB(16)) {
        printf("[vfio_scale] FAIL 16MiB claim rc=%ld errno=%d dmaSize=%u\n", h16m, errno, info0.dmaSize);
        return 6;
    }
    volatile uint8_t *p16 = (volatile uint8_t *)(uintptr_t)info0.dmaVa;
    p16[0] = 0xC1U;
    p16[MB(8)] = 0xC2U;
    p16[MB(16) - 1] = 0xC3U;
    if (p16[0] != 0xC1U || p16[MB(8)] != 0xC2U || p16[MB(16) - 1] != 0xC3U) return 7;

    struct ap_vfio_arg ap = { .bdf = bdfs[1], .handle = -1, .claimed = 0, .release_go = 0, .err = -99 };
    pthread_t th;
    if (pthread_create(&th, NULL, ap_vfio_claim_thread, &ap) != 0) return 8;
    while (!ap.claimed) usleep(1000);
    if (ap.err != 0) {
        printf("[vfio_scale] FAIL AP Core 1 4MiB remote claim err=%d handle=%ld\n", ap.err, ap.handle);
        ap.release_go = 1;
        pthread_join(th, NULL);
        return 9;
    }

    uint64_t diff = (ap.info.dmaVa > info0.dmaVa) ? (ap.info.dmaVa - info0.dmaVa) : (info0.dmaVa - ap.info.dmaVa);
    if (diff != VFIO_DMA_SLOT_STRIDE) {
        printf("[vfio_scale] FAIL VA stride diff=0x%llx != 0x%llx\n",
               (unsigned long long)diff, (unsigned long long)VFIO_DMA_SLOT_STRIDE);
        ap.release_go = 1;
        pthread_join(th, NULL);
        return 10;
    }

    ap.release_go = 1;
    pthread_join(th, NULL);
    if (ap.err != 0) return 11;
    if (syscall(SYS_LEXELL_VFIO_RELEASE, (long)info0.handle) != 0) return 12;

    printf("[vfio_scale] PASS AC6: VFIO 2MiB + 16MiB Core0 + 4MiB AP-Core1 remote PFN dir + 64MiB VA stride + >16MiB -EINVAL\n");
    return 0;
}
"""

VFIO_BASELINE_C = r"""
#include <stdio.h>
int main(void) {
    printf("[vfio_scale] BASELINE_PASS\n");
    return 0;
}
"""


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-abi-scale-") as tmp:
        tmpdir = Path(tmp)
        kbuild = tmpdir / "kernel_build"
        print("[ABI-Scale] Building kernel.elf (--link-only)...")
        run_checked(
            [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
            env={"BUILD_DIR": str(kbuild), "LEXELLC": str(LXLC)},
        )
        kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"

        def make_iso(name: str, src_c: str, pthread: bool = True, initrd_files: dict[str, Path] | None = None) -> Path:
            src_p = tmpdir / f"{name}.c"
            elf_p = tmpdir / f"{name}.elf"
            src_p.write_text(src_c)
            cmd = [MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra"]
            if pthread:
                cmd.append("-pthread")
            cmd += [str(src_p), "-o", str(elf_p)]
            run_checked(cmd)
            iso_root = tmpdir / f"iso_{name}"
            boot_dir = iso_root / "boot"
            boot_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(kernel_elf, boot_dir / "kernel.elf")
            shutil.copy2(elf_p, boot_dir / f"{name}.elf")
            extra_mod = ""
            if initrd_files:
                tar_p = boot_dir / "initrd.tar"
                with tarfile.open(tar_p, "w") as tf:
                    for arcname, fpath in initrd_files.items():
                        ti = tf.gettarinfo(str(fpath), arcname=arcname)
                        ti.mode = 0o755
                        with open(fpath, "rb") as fh:
                            tf.addfile(ti, fh)
                extra_mod = (
                    "    module_path: boot():/boot/initrd.tar\n"
                    "    module_cmdline: initrd\n"
                )
            (boot_dir / "limine.conf").write_text(
                "timeout: 0\n\n"
                "/LexellKernel\n"
                "    protocol: limine\n"
                "    kernel_path: boot():/boot/kernel.elf\n"
                f"    module_path: boot():/boot/{name}.elf\n"
                f"    module_cmdline: {name}\n"
                f"{extra_mod}"
            )
            iso_out = tmpdir / f"{name}.iso"
            build_limine_iso(iso_root, iso_out)
            return iso_out

        shard_c_src = tmpdir / "shard_c.c"
        shard_c_elf = tmpdir / "shard_c.elf"
        shard_c_src.write_text(SHARD_C_C)
        run_checked([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", str(shard_c_src), "-o", str(shard_c_elf)])

        iso_boot1 = make_iso("abi_scale_boot1", BOOT1_TEST_C, pthread=True, initrd_files={"bin/shard_c": shard_c_elf})
        iso_vfio = make_iso("abi_scale_vfio", VFIO_TEST_C, pthread=True)
        iso_base = make_iso("abi_scale_base", VFIO_BASELINE_C, pthread=False)

        print("[ABI-Scale] Boot 1: 64-bit ino + OP_STATFS + 130 mux datasets + multi-shard cache + >64 teams / Org fairness...")
        rc1, log1, el1 = run_boot1_qemu(iso_boot1, smp=2)
        req1 = [
            "[abi_scale] PASS AC5: multi-shard CoreLexFsCache on slot 2 & AP Core 1",
            "[abi_scale] PASS AC1: full 64-bit ino: u64 end-to-end",
            "[abi_scale] PASS AC2+AC4: 130 multiplexed datasets on 1 shard + live OP_STATFS + v5 fallback",
            "[abi_scale] PASS AC3: >64 teams (70,71,72 vs 120) + Org -> Team -> WLM fairness",
            "[abi_scale] BOOT1 ALL CHECKS PASS",
            "[core 0] process exited cleanly with status 0",
        ]
        missing1 = [m for m in req1 if m not in log1]
        if rc1 != 33 or missing1:
            print(log1)
            raise RuntimeError(f"Boot 1 failed (rc={rc1}, missing={missing1})")
        lp1 = parse_live_pages(log1, "ABI-Scale Boot 1")
        rc1_b, log1_b, _ = run_boot1_qemu(iso_base, smp=2)
        if rc1_b != 33 or "[vfio_scale] BASELINE_PASS" not in log1_b:
            print(log1_b)
            raise RuntimeError(f"Boot 1 baseline failed (rc={rc1_b})")
        lp1_base = parse_live_pages(log1_b, "ABI-Scale Boot 1 Baseline")
        if lp1 > lp1_base:
            print(log1)
            raise RuntimeError(f"Boot 1 PMM leak: live_pages={lp1} > baseline {lp1_base}")
        for ln in log1.splitlines():
            if ln.startswith("[abi_scale]"):
                print(f"  {ln}")
        print(f"  -> Boot 1 clean shutdown ({el1:.2f}s, live_pages={lp1} <= baseline {lp1_base}, 0 leaks)")

        print("[ABI-Scale] Boot 2: VFIO large DMA aperture (2 MiB, 16 MiB Core 0, 4 MiB AP Core 1, 64 MiB stride)...")
        img0 = tmpdir / "nv0.img"
        img1 = tmpdir / "nv1.img"
        img0.write_bytes(b"\0" * (4 * 1024 * 1024))
        img1.write_bytes(b"\0" * (4 * 1024 * 1024))
        rc2, log2, el2 = run_vfio_q35_qemu(iso_vfio, img0, img1)
        req2 = [
            "[vfio_scale] PASS AC6: VFIO 2MiB + 16MiB Core0 + 4MiB AP-Core1 remote PFN dir + 64MiB VA stride + >16MiB -EINVAL",
            "[core 0] process exited cleanly with status 0",
        ]
        missing2 = [m for m in req2 if m not in log2]
        if rc2 != 33 or missing2:
            print(log2)
            raise RuntimeError(f"Boot 2 VFIO failed (rc={rc2}, missing={missing2})")
        lp2 = parse_live_pages(log2, "ABI-Scale Boot 2 VFIO")

        rc_b, log_b, _ = run_vfio_q35_qemu(iso_base, img0, img1)
        if rc_b != 33 or "[vfio_scale] BASELINE_PASS" not in log_b:
            print(log_b)
            raise RuntimeError(f"VFIO baseline boot failed (rc={rc_b})")
        lp_base = parse_live_pages(log_b, "ABI-Scale Boot 2 Baseline")
        if lp2 != lp_base:
            print(log2)
            raise RuntimeError(f"Boot 2 VFIO PMM leak: live_pages={lp2} != baseline {lp_base}")
        for ln in log2.splitlines():
            if ln.startswith("[vfio_scale]"):
                print(f"  {ln}")
        print(f"  -> Boot 2 clean shutdown ({el2:.2f}s, live_pages={lp2}=={lp_base}, 0 leaks)")
        print(f"PASS: Issue #3 Ring-0 Multi-Org Storage ABI Scale Gate (boot1={el1:.2f}s lp={lp1}, boot2={el2:.2f}s lp={lp2})")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
