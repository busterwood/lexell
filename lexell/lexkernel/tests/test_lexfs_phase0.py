#!/usr/bin/env python3
"""Phase 0 KVM Gate: Ring-0 Kernel Prep for Btrfs & Large-Inode LexFS.

Verifies all 4 Phase 0 deliverables in live 2-vCPU QEMU/KVM boots:
  1. Full 32-bit LexFS FD inode handles (> 65535, colliding low-16 bits 0x00010101 vs 0x00020101)
     across inline FDs, fdTableL0Phys (>= 32), dup/dup2, fork, SCM_RIGHTS, pthread + Core-1
     sched_setaffinity, Ring-0 cache open hits, FD reuse (clearing hi16), and OP_CLOSE_INODE.
  2. True 64-bit user-visible st_ino + optional virtual st_dev via LEXFS_STAT_EXT64_MAGIC
     across stat, fstat, and statx on both cold Ring-3 calls and warm CoreLexFsCache hits
     (Core 0 and AP Core 1), with 100% backward compatibility for lexfsd (ext4).
  3. Dynamic per-mount statfs / fstatfs via SHM Page 0 +1664 (LEXFS_STATFS_MAGIC, BTRFS_SUPER_MAGIC
     0x9123683e + live block/inode/fsid updates), falling back to 0xef53 when absent.
  4. Filesystem OP_IOCTL + caller-FD translation (FICLONE by value, FICLONERANGE,
     BTRFS_IOC_SNAP_CREATE, BTRFS_IOC_SNAP_CREATE_V2) without mutating caller user memory,
     cross-mount EXDEV / invalid-FD EBADF / self-clone EINVAL, fast Ring-0 -ENOTTY for isatty(),
     CoreLexFsCache invalidation on OP_IOCTL, and 0 leaked Ring-0 frames (live_pages == 22).
"""

from __future__ import annotations

import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
KERNEL_POC = TESTS_DIR.parent
REPO_ROOT = KERNEL_POC.parent.parent

LXLC = Path(os.environ.get("LEXELLC") or os.environ.get("LXLC") or (REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"))
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
QEMU = os.environ.get("QEMU") or "qemu-system-x86_64"
XORRISO = os.environ.get("XORRISO") or "xorriso"
LIMINE = os.environ.get("LIMINE") or "limine"
LIMINE_DIR = Path(os.environ.get("LIMINE_DIR") or "/usr/share/limine")


def run_checked(cmd: list[str], *, cwd: Path | None = None, env: dict[str, str] | None = None,
                timeout: int = 120) -> subprocess.CompletedProcess[str]:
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


def run_boot(iso_path: Path, ext4_img: Path, smp: int = 2, mem_mb: int = 512, timeout: int = 60) -> tuple[int, str, float]:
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
        "-drive", f"file={ext4_img},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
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


def check_live_pages(log: str, label: str) -> int:
    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"{label}: missing telemetry line\n{log}")
    live_pages = int(tel_m.group(5))
    if live_pages != 22:
        raise RuntimeError(f"{label}: expected live_pages == 22 (0 leaked frames), got {live_pages}\n{log}")
    return live_pages


MOCK_COMMON_H = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/sysmacros.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#define SYS_LEXELL_FS_MOUNT     1465
#define SYS_LEXELL_FS_POLL      1466
#ifndef __NR_statx
#define __NR_statx              332
#endif

#define LEXFS_SHM_V4_PAGES      7U
#define LEXFS_SHM_V4_SIZE       (LEXFS_SHM_V4_PAGES * 4096U)
#define LEXFS_CHAN_SLOTS        32U
#define LEXFS_PATH_SLOT_SPAN    8192U
#define LEXFS_DATA_SLOT_SPAN    65536U
#define LEXFS_BULK_SLOT_SPAN    (2U * 1024U * 1024U)
#define LEXFS_MOUNT_F_V4        4UL

#define LEXFS_STAT_TIMES_MAGIC  0x54534D50U
#define LEXFS_STAT_EXT64_MAGIC  0x53543634U
#define LEXFS_STATFS_OFF        1664U
#define LEXFS_STATFS_MAGIC      0x53465335U

#define BTRFS_SUPER_MAGIC_VAL   0x9123683eULL

#define FICLONE_CMD             0x40049409UL
#define FICLONERANGE_CMD        0x4020940dUL
#define BTRFS_IOC_SNAP_CREATE_CMD    0x50009401UL
#define BTRFS_IOC_SNAP_CREATE_V2_CMD 0x50009417UL
#define MOCK_IOC_GET_STATS      _IOR(0x94, 0xf0, struct mock_daemon_stats)
#define MOCK_IOC_BUMP_STATFS    _IO(0x94, 0xf1)
#define MOCK_IOC_QUIT           _IO(0x94, 0xfe)

/* Colliding low-16-bit 32-bit FD handles (> 65535) + small inode with same low 16 bits! */
#define INO_ROOT_DIR            256U
#define INO_FILE_A              0x00010101U
#define INO_FILE_B              0x00020101U
#define INO_FILE_SMALL          0x00000101U
#define INO_FILE_UNLINK         0x00050101U
#define INO_SUBVOL_SRC          0x00030202U
#define INO_SUBVOL_DST          0x00040202U
#define INO_FILE_C              0x00030102U

#define EXT_INO64_A             0x1122334455667788ULL
#define EXT_INO64_B             0x99AABBCCDDEEFF00ULL
#define EXT_INO64_C             0xCAFEBABE12345678ULL
#define EXT_DEV_MAJ             0U
#define EXT_DEV_MIN             77U

enum {
    OP_LOOKUP = 1, OP_STAT = 2, OP_OPEN_CREATE = 3, OP_READ = 4, OP_WRITE = 5,
    OP_TRUNCATE = 6, OP_MKDIR = 7, OP_RMDIR = 8, OP_UNLINK = 9, OP_READDIR = 10,
    OP_BUILD_DIR_PATH = 11, OP_RENAME = 12, OP_CHMOD = 13, OP_SYMLINK = 14,
    OP_READLINK = 15, OP_SYNC = 16, OP_SHUTDOWN = 17, OP_GET_CACHE_PAGES = 18,
    OP_LINK = 19, OP_FLOCK = 20, OP_FCNTL_LK = 21, OP_CLOSE_INODE = 22,
    OP_FS_PROC_EXIT = 23, OP_IOCTL = 29
};

struct lexfs_chan_ctrl {
    uint32_t req_head;
    uint32_t req_tail;
    uint32_t resp_head;
    uint32_t resp_tail;
    uint32_t wake_head;
    uint32_t wake_tail;
    uint64_t path_arena_va;
    uint64_t data_arena_va;
    uint64_t bulk_wr_va;
    uint64_t bulk_rd_va;
    uint32_t shutdown_flag;
    uint32_t pad;
    uint32_t req_ring[32];
    uint32_t resp_ring[32];
    uint64_t wake_tokens[64];
};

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
    uint8_t  path[256];
    uint8_t  path2[256];
    uint64_t cache_bytes;
    uint64_t cache_hits;
    uint64_t cache_misses;
    uint64_t pinned_ro_pages;
};

struct lexfs_statfs_shm {
    uint32_t magic;
    uint32_t namelen;
    uint64_t f_type;
    uint64_t bsize;
    uint64_t blocks;
    uint64_t bfree;
    uint64_t bavail;
    uint64_t files;
    uint64_t ffree;
    uint32_t fsid[2];
    uint64_t frsize;
};
_Static_assert(sizeof(struct lexfs_statfs_shm) == 80, "statfs shm size");

struct file_clone_range_u {
    int64_t  src_fd;
    uint64_t src_offset;
    uint64_t src_length;
    uint64_t dest_offset;
};

struct btrfs_ioctl_vol_args_u {
    int64_t fd;
    char    name[4088];
};
_Static_assert(sizeof(struct btrfs_ioctl_vol_args_u) == 4096, "vol_args size");

struct btrfs_ioctl_vol_args_v2_u {
    int64_t  fd;
    uint64_t transid;
    uint64_t flags;
    uint64_t unused[4];
    char     name[4040];
};
_Static_assert(sizeof(struct btrfs_ioctl_vol_args_v2_u) == 4096, "vol_args_v2 size");

struct mock_daemon_stats {
    uint32_t stat_ops;
    uint32_t open_ops;
    uint32_t ioctl_ops;
    uint32_t close_inode_ops;
    uint32_t last_ioctl_cmd;
    uint32_t last_ioctl_dst_ino;
    uint64_t last_ioctl_src_ino;
    uint64_t last_src_off;
    uint64_t last_src_len;
    uint64_t last_dst_off;
    uint32_t closed_inos[8];
    uint32_t closed_flags[8];
    char     last_snap_name[16];
};
_Static_assert(sizeof(struct mock_daemon_stats) == 136, "stats size");

struct linux_statx_ts {
    int64_t  tv_sec;
    uint32_t tv_nsec;
    int32_t  __reserved;
};

struct linux_statx {
    uint32_t stx_mask;
    uint32_t stx_blksize;
    uint64_t stx_attributes;
    uint32_t stx_nlink;
    uint32_t stx_uid;
    uint32_t stx_gid;
    uint16_t stx_mode;
    uint16_t __spare0[1];
    uint64_t stx_ino;
    uint64_t stx_size;
    uint64_t stx_blocks;
    uint64_t stx_attributes_mask;
    struct linux_statx_ts stx_atime;
    struct linux_statx_ts stx_btime;
    struct linux_statx_ts stx_ctime;
    struct linux_statx_ts stx_mtime;
    uint32_t stx_rdev_major;
    uint32_t stx_rdev_minor;
    uint32_t stx_dev_major;
    uint32_t stx_dev_minor;
    uint64_t __spare2[14];
};
_Static_assert(sizeof(struct linux_statx) == 256, "statx size");

static inline struct lexfs_shm_hdr *slot_hdr(uint8_t *shm, uint32_t cslot) {
    uint32_t page_idx = 1U + (cslot / 6U);
    uint32_t off = (cslot % 6U) * 640U;
    return (struct lexfs_shm_hdr *)(shm + page_idx * 4096U + off);
}

struct mock_obj {
    uint32_t ino;
    uint32_t mode;
    uint64_t ext_ino64;
    const char *path;
    uint8_t  data[512];
    size_t   size;
    int      unlinked;
};

static int run_btrfs_mock_server(const char *mount_path, int ready_wr_fd, volatile struct mock_daemon_stats *shared_st) {
    uint8_t *shm = mmap(NULL, LEXFS_SHM_V4_SIZE, PROT_READ | PROT_WRITE,
                        MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    uint8_t *path_arena = mmap(NULL, (size_t)LEXFS_CHAN_SLOTS * LEXFS_PATH_SLOT_SPAN,
                               PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *data_arena = mmap(NULL, (size_t)LEXFS_CHAN_SLOTS * LEXFS_DATA_SLOT_SPAN,
                               PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *bulk_wr = mmap(NULL, (size_t)LEXFS_CHAN_SLOTS * LEXFS_BULK_SLOT_SPAN,
                            PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *bulk_rd = mmap(NULL, (size_t)LEXFS_CHAN_SLOTS * LEXFS_BULK_SLOT_SPAN,
                            PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (shm == MAP_FAILED || path_arena == MAP_FAILED || data_arena == MAP_FAILED ||
        bulk_wr == MAP_FAILED || bulk_rd == MAP_FAILED) {
        fprintf(stderr, "[btrfs_mockd] mmap failed errno=%d\n", errno);
        return 10;
    }
    memset(shm, 0, LEXFS_SHM_V4_SIZE);

    struct lexfs_chan_ctrl *ctrl = (struct lexfs_chan_ctrl *)(shm + 640);
    ctrl->path_arena_va = (uint64_t)(uintptr_t)path_arena;
    ctrl->data_arena_va = (uint64_t)(uintptr_t)data_arena;
    ctrl->bulk_wr_va    = (uint64_t)(uintptr_t)bulk_wr;
    ctrl->bulk_rd_va    = (uint64_t)(uintptr_t)bulk_rd;

    /* Populate SHM Page 0 +1664 dynamic statfs superblock table BEFORE mounting */
    struct lexfs_statfs_shm *sfs = (struct lexfs_statfs_shm *)(shm + LEXFS_STATFS_OFF);
    sfs->magic   = LEXFS_STATFS_MAGIC;
    sfs->namelen = 255U;
    sfs->f_type  = BTRFS_SUPER_MAGIC_VAL;
    sfs->bsize   = 4096ULL;
    sfs->blocks  = 0x123456ULL;
    sfs->bfree   = 0xABCDEFULL;
    sfs->bavail  = 0x987654ULL;
    sfs->files   = 77777ULL;
    sfs->ffree   = 66666ULL;
    sfs->fsid[0] = 0xCAFE1234U;
    sfs->fsid[1] = 0xBEEF5678U;
    sfs->frsize  = 4096ULL;

    long handle = syscall(SYS_LEXELL_FS_MOUNT, mount_path, shm, LEXFS_MOUNT_F_V4);
    if (handle <= 0) {
        fprintf(stderr, "[btrfs_mockd] mount(%s) failed rc=%ld errno=%d\n", mount_path, handle, errno);
        return 11;
    }

    struct mock_obj objs[8];
    memset(objs, 0, sizeof(objs));
    objs[0] = (struct mock_obj){ .ino = INO_ROOT_DIR,   .mode = S_IFDIR | 0755U, .ext_ino64 = 256ULL,          .path = "" };
    objs[1] = (struct mock_obj){ .ino = INO_FILE_A,     .mode = S_IFREG | 0644U, .ext_ino64 = EXT_INO64_A,     .path = "fileA" };
    objs[2] = (struct mock_obj){ .ino = INO_FILE_B,     .mode = S_IFREG | 0644U, .ext_ino64 = EXT_INO64_B,     .path = "fileB" };
    objs[3] = (struct mock_obj){ .ino = INO_FILE_SMALL, .mode = S_IFREG | 0644U, .ext_ino64 = 0x00000101ULL,   .path = "small" };
    objs[4] = (struct mock_obj){ .ino = INO_FILE_UNLINK,.mode = S_IFREG | 0644U, .ext_ino64 = 0x555500050101ULL, .path = "unlinked_hi" };
    objs[5] = (struct mock_obj){ .ino = INO_SUBVOL_SRC, .mode = S_IFDIR | 0755U, .ext_ino64 = 257ULL,          .path = "subvol_src" };
    objs[6] = (struct mock_obj){ .ino = INO_SUBVOL_DST, .mode = S_IFDIR | 0755U, .ext_ino64 = 258ULL,          .path = "subvol_dst" };
    objs[7] = (struct mock_obj){ .ino = INO_FILE_C,     .mode = S_IFREG | 0644U, .ext_ino64 = EXT_INO64_C,     .path = "fileC" };

    strcpy((char *)objs[1].data, "ALPHA-FROM-0x00010101");
    objs[1].size = strlen((char *)objs[1].data);
    strcpy((char *)objs[2].data, "BRAVO-FROM-0x00020101");
    objs[2].size = strlen((char *)objs[2].data);
    strcpy((char *)objs[3].data, "SMALL-0x0101");
    objs[3].size = strlen((char *)objs[3].data);
    strcpy((char *)objs[4].data, "UNLINK-0x00050101");
    objs[4].size = strlen((char *)objs[4].data);
    strcpy((char *)objs[7].data, "CHARLIE-FROM-0x00030102");
    objs[7].size = strlen((char *)objs[7].data);

    struct mock_daemon_stats local_st;
    memset(&local_st, 0, sizeof(local_st));
    volatile struct mock_daemon_stats *st = shared_st ? shared_st : &local_st;
    int stats_tmp_fd = -1;
    if (!shared_st) {
        stats_tmp_fd = open("/tmp/btrfs_mock_stats", O_CREAT | O_RDWR | O_TRUNC, 0666);
        if (stats_tmp_fd >= 0) {
            (void)pwrite(stats_tmp_fd, (const void *)st, sizeof(*st), 0);
        }
    }

    if (ready_wr_fd >= 0) {
        char c = 'M';
        (void)write(ready_wr_fd, &c, 1);
        close(ready_wr_fd);
    }

    uint64_t custom_dev = (uint64_t)makedev(EXT_DEV_MAJ, EXT_DEV_MIN);
    int quit_req = 0;

    while (!quit_req) {
        long prc = syscall(SYS_LEXELL_FS_POLL, handle, 1L);
        if (prc < 0) break;

        while (ctrl->req_head != ctrl->req_tail) {
            uint32_t cslot = ctrl->req_ring[ctrl->req_head & 31U];
            ctrl->req_head++;
            struct lexfs_shm_hdr *hdr = slot_hdr(shm, cslot);
            uint8_t *dbuf = data_arena + (size_t)cslot * LEXFS_DATA_SLOT_SPAN;

            char pbuf[256];
            size_t plen = hdr->path_len < 255U ? hdr->path_len : 255U;
            memcpy(pbuf, hdr->path, plen);
            pbuf[plen] = '\0';

            struct mock_obj *found = NULL;
            if (hdr->ino != 0) {
                for (size_t i = 0; i < 8; i++) {
                    if (objs[i].ino == hdr->ino) { found = &objs[i]; break; }
                }
            } else {
                for (size_t i = 0; i < 8; i++) {
                    if (!objs[i].unlinked && strcmp(objs[i].path, pbuf) == 0) {
                        found = &objs[i];
                        break;
                    }
                }
            }

            hdr->resp_status = 0;
            hdr->resp_ino = found ? found->ino : 0;
            hdr->resp_mode = found ? found->mode : 0;
            hdr->resp_size = found ? (uint64_t)found->size : 0;
            hdr->resp_nlink = found ? (S_ISDIR(found->mode) ? 2U : 1U) : 1U;
            hdr->resp_data_len = 0;
            hdr->resp_next_cursor = 0;

            switch (hdr->op) {
            case OP_LOOKUP:
                if (!found) hdr->resp_status = -ENOENT;
                break;

            case OP_STAT: {
                st->stat_ops++;
                if (!found) {
                    hdr->resp_status = -ENOENT;
                } else {
                    uint64_t tsec = 1700000123ULL;
                    uint32_t tnsec = 456789000U;
                    uint32_t tmagic = LEXFS_STAT_TIMES_MAGIC;
                    memcpy(hdr->path2 + 0,  &tsec, 8);
                    memcpy(hdr->path2 + 8,  &tsec, 8);
                    memcpy(hdr->path2 + 16, &tsec, 8);
                    memcpy(hdr->path2 + 24, &tnsec, 4);
                    memcpy(hdr->path2 + 28, &tnsec, 4);
                    memcpy(hdr->path2 + 32, &tnsec, 4);
                    memcpy(hdr->path2 + 36, &tmagic, 4);

                    uint32_t emagic = LEXFS_STAT_EXT64_MAGIC;
                    uint64_t eino64 = found->ext_ino64;
                    memcpy(hdr->path2 + 48, &emagic, 4);
                    memcpy(hdr->path2 + 56, &custom_dev, 8);
                    memcpy(hdr->path2 + 64, &eino64, 8);
                }
                break;
            }

            case OP_OPEN_CREATE:
                st->open_ops++;
                if (!found) {
                    hdr->resp_status = -ENOENT;
                } else if ((hdr->flags & O_TRUNC) && S_ISREG(found->mode)) {
                    found->size = 0;
                    hdr->resp_size = 0;
                }
                break;

            case OP_READ:
                if (!found || S_ISDIR(found->mode)) {
                    hdr->resp_status = found ? -EISDIR : -ENOENT;
                } else if (hdr->offset >= found->size) {
                    hdr->resp_status = 0;
                    hdr->resp_data_len = 0;
                } else {
                    size_t avail = found->size - (size_t)hdr->offset;
                    size_t take = (size_t)hdr->length < avail ? (size_t)hdr->length : avail;
                    memcpy(dbuf, found->data + (size_t)hdr->offset, take);
                    hdr->resp_status = (int64_t)take;
                    hdr->resp_data_len = (uint32_t)take;
                }
                break;

            case OP_GET_CACHE_PAGES:
                /* Fallback to -ENOSYS / 0 pages or let OP_READ path serve: for non-pinned mock, return -ENOSYS?
                 * Wait: check REQ_MMAP_SHARE_RO completion in syscall.lxl! If resp_status < 0 or 0, let's check!
                 * Actually we don't even need mmap on /btrfs_mock unless we want it, or return -EOPNOTSUPP. */
                hdr->resp_status = -EOPNOTSUPP;
                break;

            case OP_WRITE: {
                if (!found || S_ISDIR(found->mode)) {
                    hdr->resp_status = found ? -EISDIR : -ENOENT;
                } else {
                    size_t off = (hdr->flags & 1U) ? found->size : (size_t)hdr->offset;
                    size_t n = (size_t)hdr->length;
                    if (off + n > sizeof(found->data)) {
                        n = off < sizeof(found->data) ? (sizeof(found->data) - off) : 0;
                    }
                    if (n > 0) {
                        memcpy(found->data + off, dbuf, n);
                        if (off + n > found->size) found->size = off + n;
                    }
                    hdr->resp_status = (int64_t)n;
                    hdr->resp_size = (uint64_t)found->size;
                    hdr->resp_next_cursor = (uint64_t)(off + n);
                }
                break;
            }

            case OP_UNLINK:
                if (!found || S_ISDIR(found->mode)) {
                    hdr->resp_status = -ENOENT;
                } else {
                    found->unlinked = 1;
                    hdr->resp_ino = found->ino;
                    hdr->resp_size = 1ULL; /* signals nlink == 0 orphan to Ring-0 openIno table */
                    hdr->resp_nlink = 0;
                    hdr->resp_status = 0;
                }
                break;

            case OP_FLOCK:
            case OP_FCNTL_LK:
            case OP_SYNC:
                hdr->resp_status = 0;
                break;

            case OP_BUILD_DIR_PATH:
                if (!found || !S_ISDIR(found->mode)) {
                    hdr->resp_status = -ENOTDIR;
                } else {
                    size_t dlen = strlen(found->path);
                    memcpy(dbuf, found->path, dlen);
                    hdr->resp_data_len = (uint32_t)dlen;
                    hdr->resp_status = (int64_t)dlen;
                }
                break;

            case OP_CLOSE_INODE: {
                uint32_t idx = st->close_inode_ops;
                if (idx < 8U) {
                    st->closed_inos[idx] = hdr->ino;
                    st->closed_flags[idx] = hdr->flags;
                }
                st->close_inode_ops = idx + 1U;
                hdr->resp_status = 0;
                break;
            }

            case OP_FS_PROC_EXIT:
                hdr->resp_status = 0;
                break;

            case OP_IOCTL: {
                uint32_t cmd = (uint32_t)hdr->offset;
                if (cmd == (uint32_t)MOCK_IOC_GET_STATS) {
                    struct mock_daemon_stats snap;
                    memcpy(&snap, (const void *)st, sizeof(snap));
                    memcpy(dbuf, &snap, sizeof(snap));
                    hdr->resp_data_len = (uint32_t)sizeof(snap);
                    hdr->resp_status = 0;
                    break;
                }
                if (cmd == (uint32_t)MOCK_IOC_BUMP_STATFS) {
                    sfs->bfree  -= 16ULL;
                    sfs->bavail -= 16ULL;
                    __atomic_thread_fence(__ATOMIC_RELEASE);
                    hdr->resp_status = 0;
                    break;
                }
                if (cmd == (uint32_t)MOCK_IOC_QUIT) {
                    quit_req = 1;
                    hdr->resp_status = 0;
                    break;
                }
                st->ioctl_ops++;
                st->last_ioctl_cmd = cmd;
                st->last_ioctl_dst_ino = hdr->ino;
                if (cmd == (uint32_t)FICLONE_CMD) {
                    st->last_ioctl_src_ino = hdr->length;
                    struct mock_obj *src_obj = NULL;
                    for (size_t i = 0; i < 8; i++) {
                        if (objs[i].ino == (uint32_t)hdr->length) { src_obj = &objs[i]; break; }
                    }
                    if (!found || !src_obj) {
                        hdr->resp_status = -EBADF;
                    } else {
                        memcpy(found->data, src_obj->data, src_obj->size);
                        found->size = src_obj->size;
                        hdr->resp_status = 0;
                    }
                } else if (cmd == (uint32_t)FICLONERANGE_CMD) {
                    uint64_t tr_ino = 0, s_off = 0, s_len = 0, d_off = 0;
                    memcpy(&tr_ino, dbuf + 0,  8);
                    memcpy(&s_off,  dbuf + 8,  8);
                    memcpy(&s_len,  dbuf + 16, 8);
                    memcpy(&d_off,  dbuf + 24, 8);
                    st->last_ioctl_src_ino = tr_ino;
                    st->last_src_off = s_off;
                    st->last_src_len = s_len;
                    st->last_dst_off = d_off;
                    hdr->resp_status = 0;
                } else if (cmd == (uint32_t)BTRFS_IOC_SNAP_CREATE_CMD) {
                    uint64_t tr_ino = 0;
                    memcpy(&tr_ino, dbuf + 0, 8);
                    st->last_ioctl_src_ino = tr_ino;
                    memcpy((void *)st->last_snap_name, dbuf + 8, 15);
                    st->last_snap_name[15] = '\0';
                    hdr->resp_status = 0;
                } else if (cmd == (uint32_t)BTRFS_IOC_SNAP_CREATE_V2_CMD) {
                    uint64_t tr_ino = 0;
                    memcpy(&tr_ino, dbuf + 0, 8);
                    st->last_ioctl_src_ino = tr_ino;
                    memcpy((void *)st->last_snap_name, dbuf + 56, 15);
                    st->last_snap_name[15] = '\0';
                    hdr->resp_status = 0;
                } else {
                    hdr->resp_status = -ENOTTY;
                }
                break;
            }

            case OP_SHUTDOWN:
                quit_req = 1;
                hdr->resp_status = 0;
                break;

            default:
                hdr->resp_status = -ENOSYS;
                break;
            }

            if (stats_tmp_fd >= 0) {
                struct mock_daemon_stats snap;
                memcpy(&snap, (const void *)st, sizeof(snap));
                (void)pwrite(stats_tmp_fd, &snap, sizeof(snap), 0);
            }
            ctrl->resp_ring[ctrl->resp_tail & 31U] = cslot;
            __atomic_store_n(&ctrl->resp_tail, ctrl->resp_tail + 1U, __ATOMIC_RELEASE);
        }

        if (quit_req) {
            if (stats_tmp_fd >= 0) {
                close(stats_tmp_fd);
                stats_tmp_fd = -1;
                (void)unlink("/tmp/btrfs_mock_stats");
            }
            (void)syscall(SYS_LEXELL_FS_POLL, handle, 2L);
            break;
        }
    }
    return 0;
}
"""


PHASE0_BOOT1_TEST_C = MOCK_COMMON_H + r"""
static int g_fails = 0;

#define CHECK(cond, fmt, ...)                                                      \
    do {                                                                           \
        if (!(cond)) {                                                             \
            printf("[phase0] FAIL line %d: " fmt " (errno=%d)\n",                  \
                   __LINE__, ##__VA_ARGS__, errno);                                \
            fflush(stdout);                                                        \
            g_fails++;                                                             \
        }                                                                          \
    } while (0)

static int read_live_pages(long *out_pages) {
    int fd = open("/proc/lexkernel", O_RDONLY);
    if (fd < 0) return -1;
    char buf[1024];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    const char *p = strstr(buf, "live_pages=");
    if (!p) return -1;
    *out_pages = strtol(p + 11, NULL, 10);
    return 0;
}

struct ap_worker_ctx {
    int shared_fd_a;
    int shared_fd_b;
    int err_line;
};

static void *ap_core1_thread(void *arg) {
    struct ap_worker_ctx *ctx = (struct ap_worker_ctx *)arg;
    cpu_set_t mask;
    CPU_ZERO(&mask);
    CPU_SET(1, &mask);
    if (sched_setaffinity(0, sizeof(mask), &mask) != 0) {
        ctx->err_line = __LINE__;
        return NULL;
    }
    usleep(2000);
    if (sched_getcpu() != 1) {
        ctx->err_line = __LINE__;
        return NULL;
    }

    /* 1. Read already-open shared FDs (migrated to fdTableL0Phys) from Core 1 */
    char bufA[64] = {0}, bufB[64] = {0};
    ssize_t na = pread(ctx->shared_fd_a, bufA, sizeof(bufA) - 1, 0);
    ssize_t nb = pread(ctx->shared_fd_b, bufB, sizeof(bufB) - 1, 0);
    if (na <= 0 || nb <= 0 || strncmp(bufA, "ALPHA-FROM-0x00010101", 21) != 0 ||
        strncmp(bufB, "BRAVO-FROM-0x00020101", 21) != 0) {
        ctx->err_line = __LINE__;
        return NULL;
    }

    /* 2. Open both colliding-low-16-bit files directly from Core 1 (tests remote ackAux tag 1 + FD_OP_INSERT) */
    int tfdA = open("/btrfs_mock/fileA", O_RDONLY);
    int tfdB = open("/btrfs_mock/fileB", O_RDWR);
    if (tfdA < 0 || tfdB < 0) {
        ctx->err_line = __LINE__;
        return NULL;
    }
    memset(bufA, 0, sizeof(bufA));
    memset(bufB, 0, sizeof(bufB));
    if (pread(tfdA, bufA, 21, 0) != 21 || pread(tfdB, bufB, 21, 0) != 21 ||
        strcmp(bufA, "ALPHA-FROM-0x00010101") != 0 || strcmp(bufB, "BRAVO-FROM-0x00020101") != 0) {
        ctx->err_line = __LINE__;
        close(tfdA); close(tfdB);
        return NULL;
    }

    /* 3. Verify fstat 64-bit st_ino and fstatfs BTRFS_SUPER_MAGIC from Core 1 */
    struct stat stA;
    struct statfs sfs;
    if (fstat(tfdA, &stA) != 0 || (uint64_t)stA.st_ino != EXT_INO64_A ||
        stA.st_dev != makedev(EXT_DEV_MAJ, EXT_DEV_MIN)) {
        ctx->err_line = __LINE__;
        close(tfdA); close(tfdB);
        return NULL;
    }
    if (fstatfs(tfdA, &sfs) != 0 || (uint64_t)sfs.f_type != BTRFS_SUPER_MAGIC_VAL) {
        ctx->err_line = __LINE__;
        close(tfdA); close(tfdB);
        return NULL;
    }

    /* 4. Execute FICLONERANGE from Core 1 thread without mutating caller struct */
    struct file_clone_range_u cr = {
        .src_fd = tfdA,
        .src_offset = 4096,
        .src_length = 8192,
        .dest_offset = 16384,
    };
    if (ioctl(tfdB, FICLONERANGE_CMD, &cr) != 0 || cr.src_fd != tfdA) {
        ctx->err_line = __LINE__;
        close(tfdA); close(tfdB);
        return NULL;
    }

    close(tfdA);
    close(tfdB);
    return NULL;
}

static int run_leak_probe_child(void) {
    pid_t p = fork();
    if (p < 0) return -1;
    if (p == 0) {
        int fa = open("/btrfs_mock/fileA", O_RDONLY);
        int fb = open("/btrfs_mock/fileB", O_RDONLY);
        if (fa < 0 || fb < 0) _exit(2);
        int hi = dup2(fa, 120);
        if (hi != 120) _exit(3);
        char b[32] = {0};
        if (pread(120, b, 21, 0) != 21 || strcmp(b, "ALPHA-FROM-0x00010101") != 0) _exit(4);
        _exit(0);
    }
    int wst = 0;
    if (waitpid(p, &wst, 0) != p || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) return -1;
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    volatile struct mock_daemon_stats *st = mmap(
        NULL, 4096, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    CHECK(st != MAP_FAILED, "mmap shared stats");
    memset((void *)st, 0, sizeof(*st));

    int rpipe[2];
    CHECK(pipe(rpipe) == 0, "pipe");

    pid_t dpid = fork();
    CHECK(dpid >= 0, "fork mock daemon");
    if (dpid == 0) {
        close(rpipe[0]);
        int rc = run_btrfs_mock_server("/btrfs_mock", rpipe[1], st);
        _exit(rc);
    }
    close(rpipe[1]);
    char rch = 0;
    CHECK(read(rpipe[0], &rch, 1) == 1 && rch == 'M', "wait mock daemon mount");
    close(rpipe[0]);

    /* Create a real ext4 file on /mnt and a tmpfs file on /tmp for cross-mount & compat checks */
    int ext4_fd = open("/mnt/ext4_compat.txt", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(ext4_fd >= 0, "open /mnt/ext4_compat.txt");
    CHECK(write(ext4_fd, "ext4-ok", 7) == 7, "write ext4");
    int tmpfs_fd = open("/tmp/tmpfs_probe.txt", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(tmpfs_fd >= 0, "open /tmp/tmpfs_probe.txt");
    CHECK(write(tmpfs_fd, "tmpfs-ok", 8) == 8, "write tmpfs");

    /* === Deliverable 1: 32-bit FD Inode Handles (colliding low-16 bits 0x00010101 vs 0x00020101) === */
    int fdA = open("/btrfs_mock/fileA", O_RDWR);
    int fdB = open("/btrfs_mock/fileB", O_RDWR);
    CHECK(fdA >= 0 && fdA < 32 && fdB >= 0 && fdB < 32, "inline open fdA=%d fdB=%d", fdA, fdB);

    char bufA[64] = {0}, bufB[64] = {0};
    CHECK(pread(fdA, bufA, 63, 0) == 21 && strcmp(bufA, "ALPHA-FROM-0x00010101") == 0,
          "inline pread fdA got '%s'", bufA);
    CHECK(pread(fdB, bufB, 63, 0) == 21 && strcmp(bufB, "BRAVO-FROM-0x00020101") == 0,
          "inline pread fdB got '%s'", bufB);

    /* Verify /proc/self/fd/<n> readlink exposes full 32-bit inode, not truncated 16-bit */
    char linkA[64] = {0}, linkB[64] = {0}, procPath[64];
    snprintf(procPath, sizeof(procPath), "/proc/self/fd/%d", fdA);
    CHECK(readlink(procPath, linkA, sizeof(linkA) - 1) > 0 && strstr(linkA, ":65793]") != NULL,
          "procfs fdA link='%s' expected :65793]", linkA);
    snprintf(procPath, sizeof(procPath), "/proc/self/fd/%d", fdB);
    CHECK(readlink(procPath, linkB, sizeof(linkB) - 1) > 0 && strstr(linkB, ":131329]") != NULL,
          "procfs fdB link='%s' expected :131329]", linkB);

    /* Independent write + read while still single-threaded inline (< 32) */
    CHECK(pwrite(fdA, "ALPHA-FROM-0x00010101+W1", 24, 0) == 24, "pwrite fdA");
    memset(bufB, 0, sizeof(bufB));
    CHECK(pread(fdB, bufB, 63, 0) == 21 && strcmp(bufB, "BRAVO-FROM-0x00020101") == 0,
          "fdB uncorrupted by fdA write: '%s'", bufB);
    /* Restore canonical 21B payload on fdA via ftruncate/reopen or pwrite */
    int fdAtr = open("/btrfs_mock/fileA", O_WRONLY | O_TRUNC);
    CHECK(fdAtr >= 0 && write(fdAtr, "ALPHA-FROM-0x00010101", 21) == 21, "restore fileA");
    close(fdAtr);

    /* Test fork() BEFORE fdTableL0Phys exists (tests cold.onForkTaskAux fdHighInoL0Phys deep clone!) */
    pid_t fpid = fork();
    CHECK(fpid >= 0, "fork inline");
    if (fpid == 0) {
        char ca[64] = {0}, cb[64] = {0};
        if (pread(fdA, ca, 63, 0) != 21 || strcmp(ca, "ALPHA-FROM-0x00010101") != 0) _exit(11);
        if (pread(fdB, cb, 63, 0) != 21 || strcmp(cb, "BRAVO-FROM-0x00020101") != 0) _exit(12);
        int cdup = dup(fdB);
        memset(cb, 0, sizeof(cb));
        if (cdup < 0 || pread(cdup, cb, 63, 0) != 21 || strcmp(cb, "BRAVO-FROM-0x00020101") != 0) _exit(13);
        close(cdup);
        _exit(0);
    }
    int fwst = 0;
    CHECK(waitpid(fpid, &fwst, 0) == fpid && WIFEXITED(fwst) && WEXITSTATUS(fwst) == 0,
          "inline fork child wst=0x%x", fwst);

    /* Test SCM_RIGHTS FD passing of 32-bit inodes while inline */
    int sv[2];
    CHECK(socketpair(AF_UNIX, SOCK_STREAM, 0, sv) == 0, "socketpair");
    {
        char pay = 'X';
        struct iovec iov = { .iov_base = &pay, .iov_len = 1 };
        union { char buf[CMSG_SPACE(2 * sizeof(int))]; struct cmsghdr align; } u;
        memset(&u, 0, sizeof(u));
        struct msghdr msg = { .msg_iov = &iov, .msg_iovlen = 1, .msg_control = u.buf, .msg_controllen = sizeof(u.buf) };
        struct cmsghdr *cmsg = CMSG_FIRSTHDR(&msg);
        cmsg->cmsg_level = SOL_SOCKET;
        cmsg->cmsg_type = SCM_RIGHTS;
        cmsg->cmsg_len = CMSG_LEN(2 * sizeof(int));
        int send_fds[2] = { fdA, fdB };
        memcpy(CMSG_DATA(cmsg), send_fds, sizeof(send_fds));
        CHECK(sendmsg(sv[0], &msg, 0) == 1, "sendmsg SCM_RIGHTS");

        memset(&u, 0, sizeof(u));
        char rpay = 0;
        struct iovec riov = { .iov_base = &rpay, .iov_len = 1 };
        struct msghdr rmsg = { .msg_iov = &riov, .msg_iovlen = 1, .msg_control = u.buf, .msg_controllen = sizeof(u.buf) };
        CHECK(recvmsg(sv[1], &rmsg, 0) == 1, "recvmsg SCM_RIGHTS");
        struct cmsghdr *rcmsg = CMSG_FIRSTHDR(&rmsg);
        int rfds[2] = { -1, -1 };
        if (rcmsg && rcmsg->cmsg_len == CMSG_LEN(2 * sizeof(int))) {
            memcpy(rfds, CMSG_DATA(rcmsg), sizeof(rfds));
        }
        CHECK(rfds[0] >= 0 && rfds[1] >= 0, "SCM_RIGHTS received fds %d,%d", rfds[0], rfds[1]);
        memset(bufA, 0, sizeof(bufA));
        memset(bufB, 0, sizeof(bufB));
        CHECK(pread(rfds[0], bufA, 63, 0) == 21 && strcmp(bufA, "ALPHA-FROM-0x00010101") == 0,
              "SCM_RIGHTS fdA '%s'", bufA);
        CHECK(pread(rfds[1], bufB, 63, 0) == 21 && strcmp(bufB, "BRAVO-FROM-0x00020101") == 0,
              "SCM_RIGHTS fdB '%s'", bufB);
        close(rfds[0]);
        close(rfds[1]);
    }
    close(sv[0]);
    close(sv[1]);

    /* Test FD slot reuse: close a dup of fdB (0x00020101) and immediately open "small" (0x00000101) into same slot! */
    int dupLow = dup(fdB);
    CHECK(dupLow >= 0 && dupLow < 32, "dup(fdB) inline=%d", dupLow);
    CHECK(close(dupLow) == 0, "close(dupLow)");
    int fdSmall = open("/btrfs_mock/small", O_RDONLY);
    CHECK(fdSmall == dupLow, "reused exact FD slot %d (got %d)", dupLow, fdSmall);
    char smallBuf[32] = {0};
    CHECK(pread(fdSmall, smallBuf, 31, 0) == 12 && strcmp(smallBuf, "SMALL-0x0101") == 0,
          "reused FD slot did NOT inherit stale hi16: got '%s'", smallBuf);
    close(fdSmall);

    /* Test dup2() to FD >= 32 (migrates inline FDs + fdHighIno16 into fdTableL0Phys packedTw!) */
    CHECK(dup2(fdA, 100) == 100, "dup2(fdA, 100)");
    CHECK(dup2(fdB, 101) == 101, "dup2(fdB, 101)");
    memset(bufA, 0, sizeof(bufA));
    memset(bufB, 0, sizeof(bufB));
    CHECK(pread(100, bufA, 63, 0) == 21 && strcmp(bufA, "ALPHA-FROM-0x00010101") == 0,
          "pread(100) after fdTableL0Phys migration: '%s'", bufA);
    CHECK(pread(101, bufB, 63, 0) == 21 && strcmp(bufB, "BRAVO-FROM-0x00020101") == 0,
          "pread(101) after fdTableL0Phys migration: '%s'", bufB);
    close(100);
    close(101);

    /* Test multi-thread pthread + sched_setaffinity on AP Core 1 */
    struct ap_worker_ctx ap_ctx = { .shared_fd_a = fdA, .shared_fd_b = fdB, .err_line = 0 };
    pthread_t th;
    CHECK(pthread_create(&th, NULL, ap_core1_thread, &ap_ctx) == 0, "pthread_create");
    CHECK(pthread_join(th, NULL) == 0 && ap_ctx.err_line == 0,
          "Core-1 pthread worker err_line=%d", ap_ctx.err_line);
    CHECK(st->last_ioctl_cmd == FICLONERANGE_CMD &&
          st->last_ioctl_dst_ino == INO_FILE_B &&
          st->last_ioctl_src_ino == INO_FILE_A &&
          st->last_src_off == 4096ULL && st->last_src_len == 8192ULL && st->last_dst_off == 16384ULL,
          "Core-1 FICLONERANGE delivered dst=0x%x src=0x%llx",
          st->last_ioctl_dst_ino, (unsigned long long)st->last_ioctl_src_ino);

    /* Test OP_CLOSE_INODE full 32-bit inode delivery (both flock+close and unlink-while-open+close) */
    uint32_t close_before = st->close_inode_ops;
    int fdLock = open("/btrfs_mock/fileA", O_RDONLY);
    CHECK(fdLock >= 0 && flock(fdLock, LOCK_SH) == 0, "flock(fileA)");
    CHECK(close(fdLock) == 0, "close locked fileA");

    int fdUnl1 = open("/btrfs_mock/unlinked_hi", O_RDONLY);
    CHECK(fdUnl1 >= 0, "open unlinked_hi");
    int fdUnl2 = dup(fdUnl1);
    CHECK(fdUnl2 >= 0, "dup unlinked_hi");
    CHECK(unlink("/btrfs_mock/unlinked_hi") == 0, "unlink while open");
    CHECK(close(fdUnl1) == 0, "close first ref of unlinked_hi");
    int premature_reclaim = 0;
    for (uint32_t i = close_before; i < st->close_inode_ops && i < 8U; i++) {
        if (st->closed_inos[i] == INO_FILE_UNLINK && st->closed_flags[i] == 2U) {
            premature_reclaim = 1;
        }
    }
    CHECK(!premature_reclaim, "unlinked OP_CLOSE_INODE (flags=2) not sent while dup ref still open");
    CHECK(close(fdUnl2) == 0, "close last ref of unlinked_hi");
    /* Wait briefly if async close-inode message is in flight */
    int saw_close_a = 0, saw_close_unl = 0;
    for (int spin = 0; spin < 50; spin++) {
        for (uint32_t i = close_before; i < st->close_inode_ops && i < 8U; i++) {
            if (st->closed_inos[i] == INO_FILE_A) saw_close_a = 1;
            if (st->closed_inos[i] == INO_FILE_UNLINK && st->closed_flags[i] == 2U) saw_close_unl = 1;
        }
        if (saw_close_a && saw_close_unl) break;
        usleep(1000);
    }
    CHECK(saw_close_a && saw_close_unl,
          "OP_CLOSE_INODE received full 32-bit inodes (sawA=%d sawUnl=%d cnt=%u)",
          saw_close_a, saw_close_unl, st->close_inode_ops);
    printf("[phase0] PASS: 32-bit LexFS FD handles (inline, >=32, dup, fork, SCM_RIGHTS, Core-1 pthread, OP_CLOSE_INODE)\n");

    /* === Deliverable 2: 64-bit st_ino + custom st_dev in stat, fstat, statx === */
    struct stat st_path, st_fd, st_ext4;
    CHECK(stat("/btrfs_mock/fileA", &st_path) == 0, "stat(/btrfs_mock/fileA)");
    CHECK((uint64_t)st_path.st_ino == EXT_INO64_A,
          "stat 64-bit st_ino=0x%llx", (unsigned long long)st_path.st_ino);
    CHECK(st_path.st_dev == makedev(EXT_DEV_MAJ, EXT_DEV_MIN),
          "stat custom st_dev=0x%llx", (unsigned long long)st_path.st_dev);

    CHECK(fstat(fdB, &st_fd) == 0, "fstat(fdB)");
    CHECK((uint64_t)st_fd.st_ino == EXT_INO64_B && st_fd.st_dev == makedev(EXT_DEV_MAJ, EXT_DEV_MIN),
          "fstat 64-bit st_ino=0x%llx dev=0x%llx",
          (unsigned long long)st_fd.st_ino, (unsigned long long)st_fd.st_dev);

    struct linux_statx sx_path, sx_fd;
    memset(&sx_path, 0, sizeof(sx_path));
    memset(&sx_fd, 0, sizeof(sx_fd));
    CHECK(syscall(__NR_statx, AT_FDCWD, "/btrfs_mock/fileA", 0, 0x07ffU, &sx_path) == 0, "statx path");
    CHECK(sx_path.stx_ino == EXT_INO64_A &&
          sx_path.stx_dev_major == EXT_DEV_MAJ && sx_path.stx_dev_minor == EXT_DEV_MIN,
          "statx path ino=0x%llx dev=%u:%u",
          (unsigned long long)sx_path.stx_ino, sx_path.stx_dev_major, sx_path.stx_dev_minor);
    CHECK(syscall(__NR_statx, fdB, "", AT_EMPTY_PATH, 0x07ffU, &sx_fd) == 0, "statx AT_EMPTY_PATH");
    CHECK(sx_fd.stx_ino == EXT_INO64_B &&
          sx_fd.stx_dev_major == EXT_DEV_MAJ && sx_fd.stx_dev_minor == EXT_DEV_MIN,
          "statx fd ino=0x%llx dev=%u:%u",
          (unsigned long long)sx_fd.stx_ino, sx_fd.stx_dev_major, sx_fd.stx_dev_minor);

    CHECK(fstat(ext4_fd, &st_ext4) == 0 && st_ext4.st_ino > 0 && st_ext4.st_ino < 65536 && st_ext4.st_dev == 0,
          "ext4 compat fstat st_ino=%llu st_dev=%llu",
          (unsigned long long)st_ext4.st_ino, (unsigned long long)st_ext4.st_dev);
    printf("[phase0] PASS: 64-bit st_ino + custom st_dev across stat, fstat, statx (+ ext4 compat)\n");

    /* === Deliverable 3: Dynamic Per-Mount statfs / fstatfs via SHM Page 0 +1664 === */
    struct statfs sfs_mp, sfs_file, sfs_fd, sfs_ext4;
    CHECK(statfs("/btrfs_mock", &sfs_mp) == 0, "statfs(/btrfs_mock)");
    CHECK(statfs("/btrfs_mock/fileA", &sfs_file) == 0, "statfs(/btrfs_mock/fileA)");
    CHECK(fstatfs(fdA, &sfs_fd) == 0, "fstatfs(fdA)");
    uint32_t fsid_words[2] = {0, 0};
    memcpy(fsid_words, &sfs_mp.f_fsid, 8);
    CHECK((uint64_t)sfs_mp.f_type == BTRFS_SUPER_MAGIC_VAL &&
          (uint64_t)sfs_file.f_type == BTRFS_SUPER_MAGIC_VAL &&
          (uint64_t)sfs_fd.f_type == BTRFS_SUPER_MAGIC_VAL &&
          (uint64_t)sfs_mp.f_bsize == 4096ULL &&
          (uint64_t)sfs_mp.f_blocks == 0x123456ULL &&
          (uint64_t)sfs_mp.f_bfree == 0xABCDEFULL &&
          (uint64_t)sfs_mp.f_bavail == 0x987654ULL &&
          (uint64_t)sfs_mp.f_files == 77777ULL &&
          (uint64_t)sfs_mp.f_ffree == 66666ULL &&
          fsid_words[0] == 0xCAFE1234U && fsid_words[1] == 0xBEEF5678U &&
          (uint64_t)sfs_mp.f_namelen == 255ULL &&
          (uint64_t)sfs_mp.f_frsize == 4096ULL,
          "statfs BTRFS values type=0x%llx blocks=0x%llx bfree=0x%llx",
          (unsigned long long)sfs_mp.f_type, (unsigned long long)sfs_mp.f_blocks,
          (unsigned long long)sfs_mp.f_bfree);

    /* Verify live SHM Page 0 +1664 updates reflect immediately without remount */
    CHECK(ioctl(fdA, MOCK_IOC_BUMP_STATFS, 0) == 0, "MOCK_IOC_BUMP_STATFS");
    CHECK(fstatfs(fdA, &sfs_fd) == 0 && (uint64_t)sfs_fd.f_bfree == (0xABCDEFULL - 16ULL),
          "live fstatfs bfree=0x%llx", (unsigned long long)sfs_fd.f_bfree);
    CHECK(statfs("/mnt", &sfs_ext4) == 0 && (uint64_t)sfs_ext4.f_type == 0xef53ULL,
          "ext4 fallback statfs type=0x%llx", (unsigned long long)sfs_ext4.f_type);
    printf("[phase0] PASS: dynamic SHM Page 0 +1664 statfs/fstatfs (0x9123683e + live update + 0xef53 fallback)\n");

    /* === Deliverable 4 & 5: isatty() fast -ENOTTY + FICLONE / FICLONERANGE / BTRFS_IOC_SNAP_CREATE* === */
    uint32_t ioc_before = st->ioctl_ops;
    errno = 0;
    CHECK(isatty(fdA) == 0 && errno == ENOTTY, "isatty(/btrfs_mock/fileA) errno=%d", errno);
    CHECK(st->ioctl_ops == ioc_before, "isatty() handled in Ring 0 with 0 Ring-3 round-trips");

    /* 1. FICLONE passing src_fd BY VALUE */
    CHECK(ioctl(fdB, FICLONE_CMD, (unsigned long)fdA) == 0, "ioctl(fdB, FICLONE, fdA)");
    CHECK(st->last_ioctl_cmd == FICLONE_CMD &&
          st->last_ioctl_dst_ino == INO_FILE_B &&
          st->last_ioctl_src_ino == INO_FILE_A,
          "FICLONE dst=0x%x src=0x%llx",
          st->last_ioctl_dst_ino, (unsigned long long)st->last_ioctl_src_ino);
    memset(bufB, 0, sizeof(bufB));
    CHECK(pread(fdB, bufB, 63, 0) == 21 && strcmp(bufB, "ALPHA-FROM-0x00010101") == 0,
          "FICLONE cloned payload into fileB: '%s'", bufB);

    /* 2. FICLONERANGE without mutating caller's user struct */
    struct file_clone_range_u cr = {
        .src_fd = fdA,
        .src_offset = 8192,
        .src_length = 16384,
        .dest_offset = 32768,
    };
    CHECK(ioctl(fdB, FICLONERANGE_CMD, &cr) == 0, "ioctl(FICLONERANGE)");
    CHECK(cr.src_fd == fdA && cr.src_offset == 8192 && cr.src_length == 16384 && cr.dest_offset == 32768,
          "caller FICLONERANGE struct NOT mutated (cr.src_fd=%lld expected %d)",
          (long long)cr.src_fd, fdA);
    CHECK(st->last_ioctl_cmd == FICLONERANGE_CMD &&
          st->last_ioctl_dst_ino == INO_FILE_B &&
          st->last_ioctl_src_ino == INO_FILE_A &&
          st->last_src_off == 8192ULL && st->last_src_len == 16384ULL && st->last_dst_off == 32768ULL,
          "FICLONERANGE translated srcIno=0x%llx", (unsigned long long)st->last_ioctl_src_ino);

    /* 3. BTRFS_IOC_SNAP_CREATE & BTRFS_IOC_SNAP_CREATE_V2 without mutating caller's 4096B struct */
    int srcSubFd = open("/btrfs_mock/subvol_src", O_RDONLY | O_DIRECTORY);
    int dstSubFd = open("/btrfs_mock/subvol_dst", O_RDONLY | O_DIRECTORY);
    CHECK(srcSubFd >= 0 && dstSubFd >= 0, "open subvol_src=%d subvol_dst=%d", srcSubFd, dstSubFd);

    struct btrfs_ioctl_vol_args_v2_u snap_v2;
    memset(&snap_v2, 0, sizeof(snap_v2));
    snap_v2.fd = srcSubFd;
    snap_v2.flags = 0x2ULL;
    strcpy(snap_v2.name, "snap_v2_ro");
    CHECK(ioctl(dstSubFd, BTRFS_IOC_SNAP_CREATE_V2_CMD, &snap_v2) == 0, "BTRFS_IOC_SNAP_CREATE_V2");
    CHECK(snap_v2.fd == srcSubFd, "caller snap_v2.fd NOT mutated (%lld)", (long long)snap_v2.fd);
    CHECK(st->last_ioctl_cmd == BTRFS_IOC_SNAP_CREATE_V2_CMD &&
          st->last_ioctl_dst_ino == INO_SUBVOL_DST &&
          st->last_ioctl_src_ino == INO_SUBVOL_SRC &&
          strcmp((const char *)st->last_snap_name, "snap_v2_ro") == 0,
          "SNAP_CREATE_V2 dst=0x%x src=0x%llx name='%s'",
          st->last_ioctl_dst_ino, (unsigned long long)st->last_ioctl_src_ino,
          (const char *)st->last_snap_name);

    struct btrfs_ioctl_vol_args_u snap_v1;
    memset(&snap_v1, 0, sizeof(snap_v1));
    snap_v1.fd = srcSubFd;
    strcpy(snap_v1.name, "snap_v1");
    CHECK(ioctl(dstSubFd, BTRFS_IOC_SNAP_CREATE_CMD, &snap_v1) == 0, "BTRFS_IOC_SNAP_CREATE");
    CHECK(snap_v1.fd == srcSubFd &&
          st->last_ioctl_cmd == BTRFS_IOC_SNAP_CREATE_CMD &&
          st->last_ioctl_dst_ino == INO_SUBVOL_DST &&
          st->last_ioctl_src_ino == INO_SUBVOL_SRC &&
          strcmp((const char *)st->last_snap_name, "snap_v1") == 0,
          "SNAP_CREATE_V1 translated src=0x%llx", (unsigned long long)st->last_ioctl_src_ino);

    /* 4. Error-code validation (EXDEV, EBADF, EINVAL, ENOTDIR, EFAULT) with 0 Ring-3 round-trips */
    ioc_before = st->ioctl_ops;
    errno = 0;
    CHECK(ioctl(fdB, FICLONE_CMD, (unsigned long)ext4_fd) == -1 && errno == EXDEV,
          "cross-LexFS FICLONE EXDEV (errno=%d)", errno);
    errno = 0;
    CHECK(ioctl(fdB, FICLONE_CMD, (unsigned long)tmpfs_fd) == -1 && errno == EXDEV,
          "tmpfs->LexFS FICLONE EXDEV (errno=%d)", errno);
    cr.src_fd = ext4_fd;
    errno = 0;
    CHECK(ioctl(fdB, FICLONERANGE_CMD, &cr) == -1 && errno == EXDEV,
          "cross-LexFS FICLONERANGE EXDEV (errno=%d)", errno);
    int mntDirFd = open("/mnt", O_RDONLY | O_DIRECTORY);
    CHECK(mntDirFd >= 0, "open /mnt dir");
    snap_v2.fd = mntDirFd;
    errno = 0;
    CHECK(ioctl(dstSubFd, BTRFS_IOC_SNAP_CREATE_V2_CMD, &snap_v2) == -1 && errno == EXDEV,
          "cross-LexFS SNAP_CREATE_V2 EXDEV (errno=%d)", errno);
    close(mntDirFd);

    int roDstFd = open("/btrfs_mock/fileB", O_RDONLY);
    int woSrcFd = open("/btrfs_mock/fileA", O_WRONLY);
    int opathFd = open("/btrfs_mock/fileA", O_PATH);
    CHECK(roDstFd >= 0 && woSrcFd >= 0 && opathFd >= 0, "open mode probe fds");
    errno = 0;
    CHECK(ioctl(fdB, FICLONE_CMD, (unsigned long)-1) == -1 && errno == EBADF, "FICLONE -1 EBADF");
    errno = 0;
    CHECK(ioctl(fdB, FICLONE_CMD, 9999UL) == -1 && errno == EBADF, "FICLONE 9999 EBADF");
    errno = 0;
    CHECK(ioctl(roDstFd, FICLONE_CMD, (unsigned long)fdA) == -1 && errno == EBADF, "FICLONE O_RDONLY dst EBADF");
    errno = 0;
    CHECK(ioctl(fdB, FICLONE_CMD, (unsigned long)woSrcFd) == -1 && errno == EBADF, "FICLONE O_WRONLY src EBADF");
    errno = 0;
    CHECK(ioctl(fdB, FICLONE_CMD, (unsigned long)opathFd) == -1 && errno == EBADF, "FICLONE O_PATH src EBADF");
    errno = 0;
    CHECK(ioctl(opathFd, FICLONE_CMD, (unsigned long)fdA) == -1 && errno == EBADF, "FICLONE O_PATH dst EBADF");
    errno = 0;
    CHECK(ioctl(fdA, FICLONE_CMD, (unsigned long)fdA) == -1 && errno == EINVAL, "FICLONE same inode EINVAL");
    errno = 0;
    CHECK(ioctl(fdB, FICLONERANGE_CMD, NULL) == -1 && errno == EFAULT, "FICLONERANGE NULL EFAULT");
    snap_v2.fd = fdA;
    errno = 0;
    CHECK(ioctl(dstSubFd, BTRFS_IOC_SNAP_CREATE_V2_CMD, &snap_v2) == -1 && errno == EBADF,
          "SNAP_CREATE_V2 non-dir src EBADF");
    snap_v2.fd = srcSubFd;
    errno = 0;
    CHECK(ioctl(fdB, BTRFS_IOC_SNAP_CREATE_V2_CMD, &snap_v2) == -1 && errno == ENOTDIR,
          "SNAP_CREATE_V2 non-dir dst ENOTDIR");
    CHECK(st->ioctl_ops == ioc_before, "all rejected ioctls stopped in Ring 0");
    printf("[phase0] PASS: OP_IOCTL + FICLONE/FICLONERANGE/SNAP_CREATE_V2 + EXDEV/EBADF/EINVAL/ENOTTY\n");

    close(roDstFd);
    close(woSrcFd);
    close(opathFd);
    close(srcSubFd);
    close(dstSubFd);
    close(ext4_fd);
    close(tmpfs_fd);
    CHECK(unlink("/tmp/tmpfs_probe.txt") == 0, "unlink /tmp/tmpfs_probe.txt");

    /* === Deliverable 6: Repeated large-inode subprocess runs leak 0 frames + clean unmount === */
    CHECK(run_leak_probe_child() == 0, "leak probe warmup");
    usleep(15000);
    long lp_run1 = -1, lp_run2 = -1;
    CHECK(read_live_pages(&lp_run1) == 0, "read live_pages 1");
    CHECK(run_leak_probe_child() == 0, "leak probe run 2");
    usleep(15000);
    CHECK(read_live_pages(&lp_run2) == 0, "read live_pages 2");
    CHECK(lp_run1 == lp_run2, "0 leaked frames across large-inode process lifecycle (%ld vs %ld)", lp_run1, lp_run2);

    close(fdB);
    CHECK(ioctl(fdA, MOCK_IOC_QUIT, 0) == 0, "MOCK_IOC_QUIT");
    close(fdA);
    int dwst = 0;
    CHECK(waitpid(dpid, &dwst, 0) == dpid && WIFEXITED(dwst) && WEXITSTATUS(dwst) == 0,
          "mock daemon clean exit wst=0x%x", dwst);
    munmap((void *)st, 4096);

    if (g_fails != 0) {
        printf("[phase0] BOOT1 FAILED (%d failures)\n", g_fails);
        return 1;
    }
    printf("[phase0] BOOT1 ALL CHECKS PASS\n");
    return 0;
}
"""


MOCK_SLOT0_DAEMON_C = MOCK_COMMON_H + r"""
int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    return run_btrfs_mock_server("/mnt", -1, NULL);
}
"""


PHASE0_BOOT2_CACHE_TEST_C = MOCK_COMMON_H + r"""
static int g_fails = 0;

#define CHECK(cond, fmt, ...)                                                      \
    do {                                                                           \
        if (!(cond)) {                                                             \
            printf("[phase0_cache] FAIL line %d: " fmt " (errno=%d)\n",            \
                   __LINE__, ##__VA_ARGS__, errno);                                \
            fflush(stdout);                                                        \
            g_fails++;                                                             \
        }                                                                          \
    } while (0)

static int get_daemon_stats(struct mock_daemon_stats *out) {
    memset(out, 0, sizeof(*out));
    int fd = open("/tmp/btrfs_mock_stats", O_RDONLY);
    if (fd < 0) return -1;
    ssize_t n = pread(fd, out, sizeof(*out), 0);
    close(fd);
    return (n == (ssize_t)sizeof(*out)) ? 0 : -1;
}

static void *ap_cache_reader(void *arg) {
    int *err_line = (int *)arg;
    cpu_set_t mask;
    CPU_ZERO(&mask);
    CPU_SET(1, &mask);
    if (sched_setaffinity(0, sizeof(mask), &mask) != 0) { *err_line = __LINE__; return NULL; }
    usleep(2000);
    if (sched_getcpu() != 1) { *err_line = __LINE__; return NULL; }

    struct stat stA;
    struct linux_statx sxA;
    memset(&sxA, 0, sizeof(sxA));
    if (stat("/mnt/fileA", &stA) != 0 || (uint64_t)stA.st_ino != EXT_INO64_A ||
        stA.st_dev != makedev(EXT_DEV_MAJ, EXT_DEV_MIN)) {
        *err_line = __LINE__;
        return NULL;
    }
    if (syscall(__NR_statx, AT_FDCWD, "/mnt/fileA", 0, 0x07ffU, &sxA) != 0 ||
        sxA.stx_ino != EXT_INO64_A || sxA.stx_dev_minor != EXT_DEV_MIN) {
        *err_line = __LINE__;
        return NULL;
    }

    /* Warm Ring-0 cached open on AP Core 1 (tryServeLexFsMetaCacheAp) for BOTH resident >65535 inodes! */
    int fa = open("/mnt/fileA", O_RDONLY);
    int fc = open("/mnt/fileC", O_RDONLY);
    if (fa < 0 || fc < 0) { *err_line = __LINE__; return NULL; }

    struct stat fstC;
    if (fstat(fc, &fstC) != 0 || (uint64_t)fstC.st_ino != EXT_INO64_C ||
        fstC.st_dev != makedev(EXT_DEV_MAJ, EXT_DEV_MIN)) {
        *err_line = __LINE__;
        close(fa); close(fc);
        return NULL;
    }

    char ba[64] = {0}, bc[64] = {0};
    if (pread(fa, ba, 21, 0) != 21 || strcmp(ba, "ALPHA-FROM-0x00010101") != 0 ||
        pread(fc, bc, 23, 0) != 23 || strcmp(bc, "CHARLIE-FROM-0x00030102") != 0) {
        *err_line = __LINE__;
        close(fa); close(fc);
        return NULL;
    }
    close(fa);
    close(fc);
    return NULL;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    int ctrl_fd = open("/mnt", O_RDONLY | O_DIRECTORY);
    CHECK(ctrl_fd >= 0, "open /mnt ctrl_fd");

    struct mock_daemon_stats s0, s1, s2;
    CHECK(get_daemon_stats(&s0) == 0, "get_daemon_stats s0");

    /* 1. Cold stat(/mnt/fileA) and stat(/mnt/fileC) populate CoreLexFsCache on slot 0 */
    struct stat stA_cold, stC_cold;
    CHECK(stat("/mnt/fileA", &stA_cold) == 0 && (uint64_t)stA_cold.st_ino == EXT_INO64_A &&
          stA_cold.st_dev == makedev(EXT_DEV_MAJ, EXT_DEV_MIN), "cold stat fileA");
    CHECK(stat("/mnt/fileC", &stC_cold) == 0 && (uint64_t)stC_cold.st_ino == EXT_INO64_C &&
          stC_cold.st_dev == makedev(EXT_DEV_MAJ, EXT_DEV_MIN), "cold stat fileC");
    CHECK(get_daemon_stats(&s1) == 0, "get_daemon_stats s1");
    CHECK(s1.stat_ops == s0.stat_ops + 2U, "cold stats hit Ring 3 (%u -> %u)", s0.stat_ops, s1.stat_ops);

    /* 2. Warm stat, statx, cached open(), and fstat() on Core 0 hit CoreLexFsCache (0 Ring-3 ops!) */
    struct stat stA_warm, fstA_warm, fstC_warm;
    struct linux_statx sxA_warm;
    memset(&sxA_warm, 0, sizeof(sxA_warm));
    CHECK(stat("/mnt/fileA", &stA_warm) == 0 &&
          (uint64_t)stA_warm.st_ino == EXT_INO64_A &&
          stA_warm.st_dev == stA_cold.st_dev, "warm stat fileA");
    CHECK(syscall(__NR_statx, AT_FDCWD, "/mnt/fileA", 0, 0x07ffU, &sxA_warm) == 0 &&
          sxA_warm.stx_ino == EXT_INO64_A &&
          sxA_warm.stx_dev_major == EXT_DEV_MAJ && sxA_warm.stx_dev_minor == EXT_DEV_MIN,
          "warm statx fileA");

    int cfdA = open("/mnt/fileA", O_RDONLY);
    int cfdC = open("/mnt/fileC", O_RDONLY);
    CHECK(cfdA >= 0 && cfdC >= 0, "warm cached open cfdA=%d cfdC=%d", cfdA, cfdC);
    CHECK(fstat(cfdA, &fstA_warm) == 0 && (uint64_t)fstA_warm.st_ino == EXT_INO64_A &&
          fstA_warm.st_dev == stA_cold.st_dev, "warm fstat cfdA");
    CHECK(fstat(cfdC, &fstC_warm) == 0 && (uint64_t)fstC_warm.st_ino == EXT_INO64_C &&
          fstC_warm.st_dev == stC_cold.st_dev, "warm fstat cfdC");

    CHECK(get_daemon_stats(&s2) == 0, "get_daemon_stats s2");
    CHECK(s2.stat_ops == s1.stat_ops && s2.open_ops == s1.open_ops,
          "Core-0 warm stat/statx/open/fstat served 100%% from CoreLexFsCache (stat %u==%u, open %u==%u)",
          s2.stat_ops, s1.stat_ops, s2.open_ops, s1.open_ops);

    /* 3. Warm CoreLexFsCache hits from AP Core 1 thread (seqlock reader tryServeLexFsMetaCacheAp) */
    int ap_err = 0;
    pthread_t th;
    struct mock_daemon_stats s_pre_ap, s_post_ap;
    CHECK(get_daemon_stats(&s_pre_ap) == 0, "stats pre AP");
    CHECK(pthread_create(&th, NULL, ap_cache_reader, &ap_err) == 0, "pthread_create AP cache");
    CHECK(pthread_join(th, NULL) == 0 && ap_err == 0, "AP cache reader err=%d", ap_err);
    CHECK(get_daemon_stats(&s_post_ap) == 0, "stats post AP");
    CHECK(s_post_ap.stat_ops == s_pre_ap.stat_ops && s_post_ap.open_ops == s_pre_ap.open_ops,
          "Core-1 AP warm stat/statx/open/fstat served 100%% from CoreLexFsCache (stat %u==%u, open %u==%u)",
          s_post_ap.stat_ops, s_pre_ap.stat_ops, s_post_ap.open_ops, s_pre_ap.open_ops);

    /* Prove the warm-cached open FDs preserved full 32-bit inodes (0x00010101 vs 0x00030102) via read! */
    char ba[64] = {0}, bc[64] = {0};
    CHECK(pread(cfdA, ba, 21, 0) == 21 && strcmp(ba, "ALPHA-FROM-0x00010101") == 0,
          "cached-open cfdA read '%s'", ba);
    CHECK(pread(cfdC, bc, 23, 0) == 23 && strcmp(bc, "CHARLIE-FROM-0x00030102") == 0,
          "cached-open cfdC read '%s'", bc);

    /* 3b. Verify colliding low-16-bit inode (0x00020101 vs cached 0x00010101 at inos[257]) never aliases! */
    struct stat stB_collide;
    CHECK(stat("/mnt/fileB", &stB_collide) == 0 && (uint64_t)stB_collide.st_ino == EXT_INO64_B,
          "colliding low-16-bit stat fileB");
    int cfdB = open("/mnt/fileB", O_RDONLY);
    char bb[64] = {0};
    CHECK(cfdB >= 0 && pread(cfdB, bb, 21, 0) == 21 && strcmp(bb, "BRAVO-FROM-0x00020101") == 0,
          "colliding low-16-bit cached open fileB read '%s'", bb);
    close(cfdB);

    /* 4. Verify OP_IOCTL (FICLONE) invalidates CoreLexFsCache so subsequent stat sees new size */
    int trB = open("/mnt/fileB", O_WRONLY | O_TRUNC);
    CHECK(trB >= 0 && write(trB, "SHORT", 5) == 5, "truncate+write 5B fileB");
    struct stat stB_5;
    CHECK(stat("/mnt/fileB", &stB_5) == 0 && stB_5.st_size == 5, "cached stat fileB size=5");
    CHECK(ioctl(trB, FICLONE_CMD, (unsigned long)cfdA) == 0, "FICLONE 21B fileA -> 5B fileB");
    close(trB);
    struct stat stB_after;
    CHECK(stat("/mnt/fileB", &stB_after) == 0 && stB_after.st_size == 21 &&
          (uint64_t)stB_after.st_ino == EXT_INO64_B,
          "post-FICLONE stat invalidated cache & returned size=%lld", (long long)stB_after.st_size);

    close(cfdA);
    close(cfdC);
    close(ctrl_fd);

    if (g_fails != 0) {
        printf("[phase0_cache] BOOT2 FAILED (%d failures)\n", g_fails);
        return 1;
    }
    printf("[phase0_cache] PASS: warm CoreLexFsCache 64-bit st_ino/st_dev & 32-bit open on Core 0 + Core 1 + OP_IOCTL invalidation\n");
    printf("[phase0_cache] BOOT2 ALL CHECKS PASS\n");
    return 0;
}
"""


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-phase0-btrfs-") as tmp:
        tmpdir = Path(tmp)
        kbuild = tmpdir / "kernel_build"
        print("[Phase0] Building kernel.elf (--link-only)...")
        run_checked(
            [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
            env={"BUILD_DIR": str(kbuild), "LEXELLC": str(LXLC)},
        )
        kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"

        # Compile userspace binaries
        print("[Phase0] Compiling lexfsd.c, mock Btrfs daemon, and Phase 0 test harnesses...")
        src_boot1 = tmpdir / "phase0_boot1_test.c"
        src_mockd = tmpdir / "btrfs_mockd.c"
        src_boot2 = tmpdir / "phase0_boot2_cache.c"
        src_boot1.write_text(PHASE0_BOOT1_TEST_C)
        src_mockd.write_text(MOCK_SLOT0_DAEMON_C)
        src_boot2.write_text(PHASE0_BOOT2_CACHE_TEST_C)

        lexfsd_elf = tmpdir / "lexfsd.elf"
        boot1_elf = tmpdir / "phase0_boot1_test.elf"
        mockd_elf = tmpdir / "btrfs_mockd.elf"
        boot2_elf = tmpdir / "phase0_boot2_cache.elf"

        run_checked([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
                     str(KERNEL_POC / "userspace" / "lexfsd.c"), "-o", str(lexfsd_elf)])
        run_checked([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-pthread",
                     str(src_boot1), "-o", str(boot1_elf)])
        run_checked([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
                     str(src_mockd), "-o", str(mockd_elf)])
        run_checked([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-pthread",
                     str(src_boot2), "-o", str(boot2_elf)])

        ext4_img = tmpdir / "phase0_ext4.img"
        ext4_img.write_bytes(b"\0" * (16 * 1024 * 1024))
        run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lexp0", str(ext4_img)])

        # --- Boot 1: lexfsd (/mnt) + mock Btrfs daemon (/btrfs_mock) ---
        iso1_root = tmpdir / "iso1_root"
        boot1_dir = iso1_root / "boot"
        boot1_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(kernel_elf, boot1_dir / "kernel.elf")
        shutil.copy2(lexfsd_elf, boot1_dir / "lexfsd.elf")
        shutil.copy2(boot1_elf, boot1_dir / "phase0_boot1_test.elf")
        (boot1_dir / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexfsd.elf\n"
            "    module_cmdline: lexfsd\n"
            "    module_path: boot():/boot/phase0_boot1_test.elf\n"
            "    module_cmdline: phase0_boot1_test\n"
        )
        iso1_path = tmpdir / "phase0_boot1.iso"
        build_limine_iso(iso1_root, iso1_path)

        print("[Phase0] Boot 1: /mnt (ext4) + /btrfs_mock (32-bit inodes, 64-bit stat, statfs, ioctls, SMP Core 1)...")
        rc1, log1, el1 = run_boot(iso1_path, ext4_img, smp=2)
        req1 = [
            "[phase0] PASS: 32-bit LexFS FD handles (inline, >=32, dup, fork, SCM_RIGHTS, Core-1 pthread, OP_CLOSE_INODE)",
            "[phase0] PASS: 64-bit st_ino + custom st_dev across stat, fstat, statx (+ ext4 compat)",
            "[phase0] PASS: dynamic SHM Page 0 +1664 statfs/fstatfs (0x9123683e + live update + 0xef53 fallback)",
            "[phase0] PASS: OP_IOCTL + FICLONE/FICLONERANGE/SNAP_CREATE_V2 + EXDEV/EBADF/EINVAL/ENOTTY",
            "[phase0] BOOT1 ALL CHECKS PASS",
            "[core 0] process exited cleanly with status 0",
        ]
        missing1 = [m for m in req1 if m not in log1]
        if rc1 != 33 or missing1:
            print(log1)
            raise RuntimeError(f"Phase 0 Boot 1 failed (rc={rc1}, missing={missing1})")
        lp1 = check_live_pages(log1, "Phase 0 Boot 1")
        for m in req1[:-1]:
            print(f"  {m}")
        print(f"  -> Boot 1 clean shutdown ({el1:.2f}s, live_pages={lp1})")

        # --- Boot 2: mock Btrfs daemon mounted directly on slot 0 (/mnt) for warm CoreLexFsCache verification ---
        iso2_root = tmpdir / "iso2_root"
        boot2_dir = iso2_root / "boot"
        boot2_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(kernel_elf, boot2_dir / "kernel.elf")
        shutil.copy2(mockd_elf, boot2_dir / "btrfs_mockd.elf")
        shutil.copy2(boot2_elf, boot2_dir / "phase0_boot2_cache.elf")
        (boot2_dir / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/btrfs_mockd.elf\n"
            "    module_cmdline: lexfsd\n"
            "    module_path: boot():/boot/phase0_boot2_cache.elf\n"
            "    module_cmdline: phase0_boot2_cache\n"
        )
        iso2_path = tmpdir / "phase0_boot2.iso"
        build_limine_iso(iso2_root, iso2_path)

        print("[Phase0] Boot 2: Slot-0 warm CoreLexFsCache hits (Core 0 + AP Core 1) & OP_IOCTL cache invalidation...")
        rc2, log2, el2 = run_boot(iso2_path, ext4_img, smp=2)
        req2 = [
            "[phase0_cache] PASS: warm CoreLexFsCache 64-bit st_ino/st_dev & 32-bit open on Core 0 + Core 1 + OP_IOCTL invalidation",
            "[phase0_cache] BOOT2 ALL CHECKS PASS",
            "[core 0] process exited cleanly with status 0",
        ]
        missing2 = [m for m in req2 if m not in log2]
        if rc2 != 33 or missing2:
            print(log2)
            raise RuntimeError(f"Phase 0 Boot 2 failed (rc={rc2}, missing={missing2})")
        lp2 = check_live_pages(log2, "Phase 0 Boot 2")
        for m in req2[:-1]:
            print(f"  {m}")
        print(f"  -> Boot 2 clean shutdown ({el2:.2f}s, live_pages={lp2})")

        print(f"PASS: Phase 0 Ring-0 Btrfs & Large-Inode LexFS Gate (boot1={el1:.2f}s lp={lp1}, boot2={el2:.2f}s lp={lp2})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
