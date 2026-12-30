#!/usr/bin/env python3
"""Phase 4 KVM Gate: Pure-Lexell Ring-3 lexbtrfsd.lxl LexFS v5 Daemon, btrfsctl.lxl,
Zero-Copy SHARE_RO mmap, Dual ext4+btrfs Mounts & Hard Power-Loss SIGKILL Durability.

Verifies all 4 Phase 4 gates in live 2-vCPU QEMU/KVM boots:
  0. Static ELF & Zero Borrow Warnings Gate:
     - `lxlc --borrow-report` == 0 warnings on `lexbtrfsd.lxl` and `btrfsctl.lxl`.
     - `readelf -l` confirms 100% static ELFs (`no PT_INTERP`, `no PT_DYNAMIC`) on both
       `lexbtrfsd.elf` and `btrfsctl.elf`.
  1. Boot 1 — Primary `/mnt` Btrfs Boot (`lexbtrfsd.elf` loaded directly as `mod3` on a
     128 MiB `mkfs.btrfs v7.3` disk with Zstd compression):
     - `statfs("/mnt")`, `fstatfs`, and `btrfsctl.elf statfs /mnt` == `0x9123683e` (`BTRFS_SUPER_MAGIC`).
     - Full POSIX + SMP Core 0 & AP Core 1 (`pthread` + `sched_setaffinity`) workout:
       `open` (`O_CREAT`/`O_EXCL`/`O_TRUNC`), `read`/`write` (inline, multi-extent, >512 KiB
       768 KiB `BULK_WR`/`BULK_RD`), `fallocate` (`0`, `KEEP_SIZE`, `PUNCH_HOLE`), `mkdir`/`rmdir`
       (`ENOTEMPTY`), `symlink`/`readlink`, `link` hardlinks, `renameat2` (`NOREPLACE` & `EXCHANGE`),
       `chmod`/`chown`/`utimensat`, `setxattr`/`getxattr`/`listxattr`/`removexattr`, `fchdir`+`getcwd`
       (`OP_BUILD_DIR_PATH`), open-unlinked file read-after-unlink + cleanup on `close`, and
       blocking `flock` + `fcntl(F_SETLKW)` wakeup across `fork()`ed child processes.
     - Zero-copy `SHARE_RO` `mmap(PROT_READ)` & `execve` off Zstd-compressed Btrfs:
       - Write static ELF `/mnt/bin/hello_btrfs` and `execve` directly off Zstd-compressed Btrfs.
       - `mmap(PROT_READ, MAP_PRIVATE)` multi-page Zstd-compressed file, catch `SIGSEGV` via
         `sigaction` + `sigsetjmp`/`siglongjmp` on RO write attempt without corrupting cached
         plaintext, and verify writable `mmap(PROT_READ|PROT_WRITE, MAP_SHARED)` + `msync(MS_SYNC)`
         persists across VM shutdown into `btrfs restore`!
     - `btrfsctl.elf` subvolumes (`@app`), Slot-0 `CoreLexFsCache` `OP_OPEN_CREATE` cold+warm
       unique `(st_dev, st_ino)` across Core 0 & Core 1, read-only (`@snap_ro`, `-EROFS`) and
       writable (`@snap_rw`) snapshots, `btrfsctl.elf reflink` + `FICLONERANGE` + partial CoW!
     - Clean shutdown: `live_pages == 22`, `btrfs check --readonly` == 0, `btrfs restore -S -s -m -x` == 0.
  2. Boot 2 — Dual VirtIO-Blk `ext4` (`/mnt` on `/dev/vda`) + `btrfs` (`/btrfs` on `/dev/vdb`)
     & Self-Healing Ring-3 `SIGKILL` Crash Recovery:
     - Cross-mount `FICLONE` between `/mnt` (ext4) and `/btrfs` (btrfs) returns `EXDEV`.
     - Sync committed files, reflinks, subvolume & snapshot + open-unlinked orphan file (`ORPHAN_ITEM`),
       then `kill(lexbtrfsd_pid, SIGKILL)`, respawn `lexbtrfsd.elf --mount /btrfs /dev/vdb`,
       verify millisecond remount, automatic startup orphan purge, 100% intact committed state,
       clean `SIGTERM` daemon shutdown, `live_pages == 22`, `e2fsck -fn` == 0, `btrfs check --readonly` == 0.
  3. Boots 3..6 — Hard Power-Loss `SIGKILL` Durability Gate (3 randomized `QEMU SIGKILL` rounds):
     - Continuous file writes + `fsync` + `FICLONE` reflinks + periodic read-only snapshots +
       uncommitted background churn across 3 consecutive `SIGKILL`s of `qemu-system-x86_64`.
     - Run `/usr/bin/btrfs check --readonly` == 0 on raw disk image after EVERY `SIGKILL` before
       next boot, verify 0 lost committed records/snapshots/reflinks, and verify `live_pages == 22`
       + `btrfs check --readonly` == 0 on final clean boot.
"""

from __future__ import annotations

import io
import os
from pathlib import Path
import random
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

LXLC = Path(os.environ.get("LEXELLC") or os.environ.get("LXLC") or (REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"))
LXL_LIB = REPO_ROOT / "lexell" / "lib"
BTRFS_DIR = KERNEL_POC / "userspace" / "btrfs"
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
QEMU = os.environ.get("QEMU") or "qemu-system-x86_64"
XORRISO = os.environ.get("XORRISO") or "xorriso"
LIMINE = os.environ.get("LIMINE") or "limine"
LIMINE_DIR = Path(os.environ.get("LIMINE_DIR") or "/usr/share/limine")
MKFS_BTRFS = Path("/usr/bin/mkfs.btrfs")
BTRFS_BIN = Path("/usr/bin/btrfs")


def run_checked(
    cmd: list[str],
    *,
    cwd: Path | None = None,
    env: dict[str, str] | None = None,
    timeout: int = 180,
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


def assert_static_elf(elf_path: Path) -> None:
    res = run_checked(["readelf", "-l", str(elf_path)])
    ph = res.stdout
    if "INTERP" in ph or "DYNAMIC" in ph:
        raise RuntimeError(f"{elf_path.name} is NOT a static ELF (found INTERP/DYNAMIC):\n{ph}")
    if "Elf file type is EXEC" not in ph:
        raise RuntimeError(f"{elf_path.name} expected ET_EXEC static ELF:\n{ph}")


def assert_zero_borrow_warnings(lxl_src: Path, scratch_out: Path) -> None:
    res = run_checked(
        [str(LXLC), str(lxl_src), "--borrow-report", "-L", str(LXL_LIB), "-o", str(scratch_out)],
        cwd=REPO_ROOT,
    )
    combined = (res.stdout + res.stderr).strip()
    if combined:
        raise RuntimeError(f"Borrow-report warnings on {lxl_src.name}:\n{combined}")


def assert_btrfs_check(img_path: Path, label: str) -> None:
    res = subprocess.run(
        [str(BTRFS_BIN), "check", "--readonly", str(img_path)],
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=60,
        check=False,
    )
    if res.returncode != 0:
        raise RuntimeError(
            f"[{label}] btrfs check --readonly FAILED (rc={res.returncode}) on {img_path}:\n"
            f"--- stdout ---\n{res.stdout}\n--- stderr ---\n{res.stderr}"
        )


def create_btrfs_image(img_path: Path, label: str, size_mb: int = 128) -> None:
    with open(img_path, "wb") as f:
        f.truncate(size_mb * 1024 * 1024)
    run_checked([str(MKFS_BTRFS), "-q", "-f", "-L", label, str(img_path)])
    assert_btrfs_check(img_path, f"mkfs:{label}")


def add_tar_bytes(tf: tarfile.TarFile, arcname: str, data: bytes, mode: int = 0o755) -> None:
    ti = tarfile.TarInfo(name=arcname)
    ti.size = len(data)
    ti.mode = mode
    ti.uid = 0
    ti.gid = 0
    ti.mtime = 1700000000
    tf.addfile(ti, io.BytesIO(data))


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


def qemu_base_cmd(
    iso_path: Path,
    vda_img: Path,
    *,
    vdb_img: Path | None = None,
    smp: int = 2,
    mem_mb: int = 512,
) -> list[str]:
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
        "-drive", f"file={vda_img},if=none,id=vda,format=raw",
        "-device", "virtio-blk-pci,drive=vda,num-queues=2,vectors=3,disable-legacy=on",
    ]
    if vdb_img is not None:
        cmd.extend([
            "-drive", f"file={vdb_img},if=none,id=vdb,format=raw",
            "-device", "virtio-blk-pci,drive=vdb,disable-legacy=on",
        ])
    cmd.extend(["-cdrom", str(iso_path)])
    return cmd


def run_boot(
    iso_path: Path,
    vda_img: Path,
    *,
    vdb_img: Path | None = None,
    smp: int = 2,
    mem_mb: int = 512,
    timeout: int = 90,
) -> tuple[int, str, float]:
    t0 = time.monotonic()
    cmd = qemu_base_cmd(iso_path, vda_img, vdb_img=vdb_img, smp=smp, mem_mb=mem_mb)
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
        out_s = (exc.stdout.decode(errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")).replace("\r", "")
        err_s = (exc.stderr.decode(errors="replace") if isinstance(exc.stderr, bytes) else (exc.stderr or "")).replace("\r", "")
        raise RuntimeError(f"QEMU timed out after {timeout}s:\n--- stdout ---\n{out_s}\n--- stderr ---\n{err_s}") from exc
    elapsed = time.monotonic() - t0
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")
    return res.returncode, log, elapsed


def check_live_pages(log: str, label: str, expected: int = 22) -> int:
    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"{label}: missing telemetry line\n{log}")
    live_pages = int(tel_m.group(5))
    if live_pages != expected:
        raise RuntimeError(f"{label}: expected live_pages == {expected} (0 leaked frames), got {live_pages}\n{log}")
    return live_pages


HELLO_BTRFS_C = r"""
#include <stdio.h>
#include <string.h>

int main(int argc, char **argv) {
    const char *arg = (argc > 1 && argv[1]) ? argv[1] : "none";
    printf("[hello_btrfs] EXEC_OFF_ZSTD_BTRFS_OK arg=%s\n", arg);
    fflush(stdout);
    return (strcmp(arg, "zstd-exec") == 0) ? 42 : 1;
}
"""


BOOT1_INIT_C = r"""
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <setjmp.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <sys/xattr.h>
#include <time.h>
#include <unistd.h>

#define BTRFS_SUPER_MAGIC_VAL   0x9123683eULL
#define FICLONE_CMD             0x40049409UL
#define FICLONERANGE_CMD        0x4020940dUL
#define BTRFS_IOC_SNAP_CREATE_V2_CMD   0x50009417UL
#define BTRFS_IOC_SUBVOL_CREATE_V2_CMD 0x50009418UL

#ifndef O_PATH
#define O_PATH                  02000000
#endif

#ifndef FALLOC_FL_KEEP_SIZE
#define FALLOC_FL_KEEP_SIZE     0x01
#endif
#ifndef FALLOC_FL_PUNCH_HOLE
#define FALLOC_FL_PUNCH_HOLE    0x02
#endif
#ifndef RENAME_NOREPLACE
#define RENAME_NOREPLACE        (1U << 0)
#endif
#ifndef RENAME_EXCHANGE
#define RENAME_EXCHANGE         (1U << 1)
#endif
#ifndef __NR_renameat2
#define __NR_renameat2          316
#endif

struct file_clone_range_arg {
    int64_t  src_fd;
    uint64_t src_offset;
    uint64_t src_length;
    uint64_t dest_offset;
};

struct boot1_vol_args_v2 {
    int64_t  fd;
    uint64_t transid;
    uint64_t flags;
    uint64_t unused[4];
    char     name[4040];
};

static int g_fails = 0;

#define CHECK(cond, fmt, ...) do { \
    if (!(cond)) { \
        fprintf(stderr, "[boot1 FAIL line %d] " fmt " (errno=%d)\n", __LINE__, ##__VA_ARGS__, errno); \
        g_fails++; \
    } \
} while (0)

static int wait_for_mount(const char *needle, int timeout_ms) {
    static char buf[4096];
    for (int ms = 0; ms < timeout_ms; ms += 10) {
        int fd = open("/proc/self/mountinfo", O_RDONLY);
        if (fd >= 0) {
            ssize_t n = read(fd, buf, sizeof(buf) - 1);
            close(fd);
            if (n > 0) {
                buf[n] = '\0';
                if (strstr(buf, needle)) return 0;
            }
        }
        usleep(10000);
    }
    return -1;
}

static int run_cmd_capture(char *const argv[], char *out, size_t out_cap) {
    int pfd[2];
    if (pipe(pfd) != 0) return -1;
    pid_t pid = fork();
    if (pid < 0) {
        close(pfd[0]);
        close(pfd[1]);
        return -1;
    }
    if (pid == 0) {
        close(pfd[0]);
        dup2(pfd[1], STDOUT_FILENO);
        dup2(pfd[1], STDERR_FILENO);
        close(pfd[1]);
        char *const envp[] = { "PATH=/boot:/bin:/usr/bin", NULL };
        execve(argv[0], argv, envp);
        _exit(127);
    }
    close(pfd[1]);
    size_t pos = 0;
    while (pos + 1 < out_cap) {
        ssize_t n = read(pfd[0], out + pos, out_cap - 1 - pos);
        if (n <= 0) break;
        pos += (size_t)n;
    }
    if (out_cap > 0) out[pos] = '\0';
    close(pfd[0]);
    int wst = 0;
    if (waitpid(pid, &wst, 0) != pid) return -1;
    if (!WIFEXITED(wst)) return -1;
    return WEXITSTATUS(wst);
}

static uint8_t bulk_byte_at(size_t i) {
    /* Compressible structured pattern with distinct page index markers */
    size_t pg = i >> 12;
    size_t off = i & 4095U;
    if (off < 32U) {
        return (uint8_t)((pg * 37U + off * 13U + 0x5aU) & 0xffU);
    }
    return (uint8_t)(((pg & 0x1fU) ^ (off >> 5)) + 'A');
}

struct ap_cache_ctx {
    const char *path;
    uint64_t exp_dev;
    uint64_t exp_ino;
    off_t exp_size;
    int ok;
};

static void *ap_core1_worker(void *arg) {
    struct ap_cache_ctx *ctx = (struct ap_cache_ctx *)arg;
    cpu_set_t set;
    CPU_ZERO(&set);
    CPU_SET(1, &set);
    if (sched_setaffinity(0, sizeof(set), &set) != 0) {
        ctx->ok = 0;
        return NULL;
    }
    /* 1. Exercise SMP Core-1 file create/write/read/stat/readdir on Btrfs */
    if (mkdir("/mnt/smp_c1", 0755) != 0 && errno != EEXIST) {
        ctx->ok = 0;
        return NULL;
    }
    for (int i = 0; i < 8; i++) {
        char p[128], body[64], rb[64];
        snprintf(p, sizeof(p), "/mnt/smp_c1/f_%d.txt", i);
        int len = snprintf(body, sizeof(body), "AP_CORE1_BTRFS_ITEM_%d", i);
        int fd = open(p, O_CREAT | O_RDWR | O_TRUNC, 0644);
        if (fd < 0) { ctx->ok = 0; return NULL; }
        if (write(fd, body, (size_t)len) != len) { close(fd); ctx->ok = 0; return NULL; }
        close(fd);
        int rfd = open(p, O_RDONLY);
        if (rfd < 0) { ctx->ok = 0; return NULL; }
        ssize_t rn = read(rfd, rb, sizeof(rb));
        close(rfd);
        if (rn != len || memcmp(rb, body, (size_t)len) != 0) { ctx->ok = 0; return NULL; }
    }
    DIR *d = opendir("/mnt/smp_c1");
    if (!d) { ctx->ok = 0; return NULL; }
    int count = 0;
    struct dirent *de;
    while ((de = readdir(d)) != NULL) {
        if (strcmp(de->d_name, ".") != 0 && strcmp(de->d_name, "..") != 0) count++;
    }
    closedir(d);
    if (count != 8) { ctx->ok = 0; return NULL; }

    /* 2. Warm Slot-0 CoreLexFsCache stat hit on AP Core 1 for subvolume inode */
    if (ctx->path) {
        for (int k = 0; k < 4; k++) {
            struct stat st;
            if (stat(ctx->path, &st) != 0) { ctx->ok = 0; return NULL; }
            if ((uint64_t)st.st_dev != ctx->exp_dev ||
                (uint64_t)st.st_ino != ctx->exp_ino ||
                st.st_size != ctx->exp_size) {
                ctx->ok = 0;
                return NULL;
            }
        }
    }
    ctx->ok = 1;
    return NULL;
}

static sigjmp_buf g_segv_jmp;
static volatile sig_atomic_t g_segv_count = 0;

static void segv_handler(int sig) {
    (void)sig;
    g_segv_count++;
    siglongjmp(g_segv_jmp, 1);
}

static void test_locks_across_fork(void) {
    int fd = open("/mnt/lockfile.dat", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(fd >= 0, "open lockfile.dat");
    if (fd < 0) return;
    CHECK(write(fd, "LOCKDATA01234567", 16) == 16, "seed lockfile");

    /* 1. Blocking flock(LOCK_EX) across fork */
    CHECK(flock(fd, LOCK_EX | LOCK_NB) == 0, "parent flock LOCK_EX");
    int p1[2];
    CHECK(pipe(p1) == 0, "pipe flock");
    pid_t c1 = fork();
    if (c1 == 0) {
        close(p1[0]);
        int cfd = open("/mnt/lockfile.dat", O_RDWR);
        if (cfd < 0) _exit(10);
        if (flock(cfd, LOCK_EX | LOCK_NB) == 0 || errno != EAGAIN) _exit(11);
        char rdy = 'R';
        if (write(p1[1], &rdy, 1) != 1) _exit(12);
        if (flock(cfd, LOCK_EX) != 0) _exit(13);
        char got = 'G';
        if (write(p1[1], &got, 1) != 1) _exit(14);
        flock(cfd, LOCK_UN);
        close(cfd);
        close(p1[1]);
        _exit(0);
    }
    close(p1[1]);
    char ch = 0;
    CHECK(read(p1[0], &ch, 1) == 1 && ch == 'R', "child observed EAGAIN and about to block in flock");
    usleep(25000);
    CHECK(flock(fd, LOCK_UN) == 0, "parent flock LOCK_UN wakes child");
    CHECK(read(p1[0], &ch, 1) == 1 && ch == 'G', "child woke from blocking flock");
    close(p1[0]);
    int wst = 0;
    CHECK(waitpid(c1, &wst, 0) == c1 && WIFEXITED(wst) && WEXITSTATUS(wst) == 0, "flock child exit=0");

    /* 2. Blocking byte-range fcntl(F_SETLKW) across fork */
    struct flock fl;
    memset(&fl, 0, sizeof(fl));
    fl.l_type = F_WRLCK;
    fl.l_whence = SEEK_SET;
    fl.l_start = 4;
    fl.l_len = 8;
    CHECK(fcntl(fd, F_SETLK, &fl) == 0, "parent fcntl F_SETLK [4..11]");

    int p2[2];
    CHECK(pipe(p2) == 0, "pipe fcntl");
    pid_t c2 = fork();
    if (c2 == 0) {
        close(p2[0]);
        int cfd = open("/mnt/lockfile.dat", O_RDWR);
        if (cfd < 0) _exit(20);
        struct flock cfl;
        memset(&cfl, 0, sizeof(cfl));
        cfl.l_type = F_WRLCK;
        cfl.l_whence = SEEK_SET;
        cfl.l_start = 8;
        cfl.l_len = 8;
        if (fcntl(cfd, F_GETLK, &cfl) != 0 || cfl.l_type != F_WRLCK) _exit(21);
        cfl.l_type = F_WRLCK;
        cfl.l_whence = SEEK_SET;
        cfl.l_start = 8;
        cfl.l_len = 8;
        if (fcntl(cfd, F_SETLK, &cfl) == 0 || (errno != EAGAIN && errno != EACCES)) _exit(22);
        char rdy = 'R';
        if (write(p2[1], &rdy, 1) != 1) _exit(23);
        if (fcntl(cfd, F_SETLKW, &cfl) != 0) _exit(24);
        char got = 'G';
        if (write(p2[1], &got, 1) != 1) _exit(25);
        cfl.l_type = F_UNLCK;
        fcntl(cfd, F_SETLK, &cfl);
        close(cfd);
        close(p2[1]);
        _exit(0);
    }
    close(p2[1]);
    ch = 0;
    CHECK(read(p2[0], &ch, 1) == 1 && ch == 'R', "child observed fcntl conflict and about to block in F_SETLKW");
    usleep(25000);
    fl.l_type = F_UNLCK;
    CHECK(fcntl(fd, F_SETLK, &fl) == 0, "parent fcntl F_UNLCK wakes child");
    CHECK(read(p2[0], &ch, 1) == 1 && ch == 'G', "child woke from blocking fcntl(F_SETLKW)");
    close(p2[0]);
    CHECK(waitpid(c2, &wst, 0) == c2 && WIFEXITED(wst) && WEXITSTATUS(wst) == 0, "fcntl child exit=0");

    close(fd);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    CHECK(wait_for_mount(" /mnt ", 8000) == 0, "/mnt appeared in mountinfo");

    /* 1. statfs / fstatfs / btrfsctl statfs == BTRFS_SUPER_MAGIC (0x9123683e) */
    struct statfs sf, fsf;
    CHECK(statfs("/mnt", &sf) == 0 && (uint64_t)sf.f_type == BTRFS_SUPER_MAGIC_VAL,
          "statfs(/mnt) f_type=0x%llx", (unsigned long long)sf.f_type);
    int mnt_fd = open("/mnt", O_RDONLY | O_DIRECTORY);
    CHECK(mnt_fd >= 0 && fstatfs(mnt_fd, &fsf) == 0 && (uint64_t)fsf.f_type == BTRFS_SUPER_MAGIC_VAL,
          "fstatfs(/mnt) f_type=0x%llx", (unsigned long long)fsf.f_type);
    if (mnt_fd >= 0) close(mnt_fd);

    struct stat root_st;
    CHECK(stat("/mnt", &root_st) == 0, "stat(/mnt)");

    char cmd_out[512];
    char *const stfs_argv[] = { "/boot/btrfsctl.elf", "statfs", "/mnt", NULL };
    CHECK(run_cmd_capture(stfs_argv, cmd_out, sizeof(cmd_out)) == 0 &&
          strstr(cmd_out, "f_type=0x9123683e") != NULL,
          "btrfsctl statfs output: %s", cmd_out);
    printf("[boot1] PASS: statfs/fstatfs/btrfsctl BTRFS_SUPER_MAGIC (0x9123683e)\n");

    /* 2. Full POSIX file, bulk >512 KiB I/O, fallocate+PUNCH_HOLE, dirs, links, renameat2, xattrs, fchdir, orphan, locks */
    const char *inl_msg = "INLINE_ZSTD_BTRFS_47_BYTES_PAYLOAD_VERIFIED_OK!";
    int ifd = open("/mnt/inline.txt", O_CREAT | O_EXCL | O_RDWR, 0644);
    CHECK(ifd >= 0, "open O_CREAT|O_EXCL inline.txt");
    CHECK(open("/mnt/inline.txt", O_CREAT | O_EXCL | O_RDWR, 0644) < 0 && errno == EEXIST,
          "O_CREAT|O_EXCL duplicate rejected with EEXIST");
    CHECK(write(ifd, inl_msg, 47) == 47, "write 47B inline");
    char ibuf[64] = {0};
    CHECK(pread(ifd, ibuf, 47, 0) == 47 && memcmp(ibuf, inl_msg, 47) == 0, "pread inline");
    close(ifd);

    /* 768 KiB (> 512 KiB) single-syscall BULK_WR & BULK_RD */
    const size_t bulk_sz = 768U * 1024U;
    uint8_t *wbulk = malloc(bulk_sz);
    uint8_t *rbulk = malloc(bulk_sz);
    CHECK(wbulk != NULL && rbulk != NULL, "alloc 768 KiB buffers");
    for (size_t i = 0; i < bulk_sz; i++) wbulk[i] = bulk_byte_at(i);
    int bfd = open("/mnt/bulk768k.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(bfd >= 0, "open bulk768k.bin");
    ssize_t bw = write(bfd, wbulk, bulk_sz);
    CHECK(bw == (ssize_t)bulk_sz, "768 KiB single-syscall BULK_WR wrote=%ld", (long)bw);
    CHECK(fsync(bfd) == 0, "fsync bulk768k.bin");
    close(bfd);

    bfd = open("/mnt/bulk768k.bin", O_RDONLY);
    CHECK(bfd >= 0, "reopen bulk768k.bin");
    memset(rbulk, 0, bulk_sz);
    ssize_t br = read(bfd, rbulk, bulk_sz);
    CHECK(br == (ssize_t)bulk_sz && memcmp(wbulk, rbulk, bulk_sz) == 0,
          "768 KiB single-syscall BULK_RD read=%ld exact match", (long)br);
    close(bfd);

    /* fallocate + KEEP_SIZE + PUNCH_HOLE */
    int ffd = open("/mnt/falloc_hole.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(ffd >= 0, "open falloc_hole.bin");
    CHECK(fallocate(ffd, 0, 0, 16384) == 0, "fallocate 16 KiB");
    CHECK(fallocate(ffd, FALLOC_FL_KEEP_SIZE, 16384, 8192) == 0, "fallocate KEEP_SIZE");
    struct stat fst;
    CHECK(fstat(ffd, &fst) == 0 && fst.st_size == 16384, "KEEP_SIZE preserved st_size=16384");
    static uint8_t pat16k[16384];
    memset(pat16k, 0xCC, sizeof(pat16k));
    CHECK(pwrite(ffd, pat16k, sizeof(pat16k), 0) == (ssize_t)sizeof(pat16k), "fill 16 KiB 0xCC");
    CHECK(fallocate(ffd, FALLOC_FL_PUNCH_HOLE | FALLOC_FL_KEEP_SIZE, 4096, 4096) == 0, "fallocate PUNCH_HOLE [4K..8K)");
    static uint8_t got16k[16384];
    CHECK(pread(ffd, got16k, sizeof(got16k), 0) == (ssize_t)sizeof(got16k), "read punched file");
    int hole_ok = 1;
    for (size_t i = 0; i < 16384; i++) {
        uint8_t exp = (i >= 4096 && i < 8192) ? 0x00 : 0xCC;
        if (got16k[i] != exp) { hole_ok = 0; break; }
    }
    CHECK(hole_ok, "PUNCH_HOLE zeroed [4K..8K) and preserved [0..4K)+[8K..16K)");
    close(ffd);

    /* mkdir/rmdir (ENOTEMPTY), symlink/readlink, hardlink, renameat2 (NOREPLACE & EXCHANGE) */
    CHECK(mkdir("/mnt/dirA", 0755) == 0 && mkdir("/mnt/dirA/nested", 0755) == 0, "mkdir nested");
    int nfd = open("/mnt/dirA/nested/a.txt", O_CREAT | O_RDWR, 0644);
    CHECK(nfd >= 0 && write(nfd, "ALPHA", 5) == 5, "write a.txt");
    close(nfd);
    CHECK(rmdir("/mnt/dirA") < 0 && errno == ENOTEMPTY, "rmdir non-empty -> ENOTEMPTY");

    CHECK(symlink("nested/a.txt", "/mnt/dirA/sym_a") == 0, "symlink");
    char rl[64] = {0};
    CHECK(readlink("/mnt/dirA/sym_a", rl, sizeof(rl) - 1) == 12 && strcmp(rl, "nested/a.txt") == 0, "readlink");
    int sfd = open("/mnt/dirA/sym_a", O_RDONLY);
    char sbuf[16] = {0};
    CHECK(sfd >= 0 && read(sfd, sbuf, 5) == 5 && memcmp(sbuf, "ALPHA", 5) == 0, "read through symlink");
    if (sfd >= 0) close(sfd);

    CHECK(link("/mnt/dirA/nested/a.txt", "/mnt/dirA/hard_a.txt") == 0, "link hardlink");
    struct stat hst;
    CHECK(stat("/mnt/dirA/hard_a.txt", &hst) == 0 && hst.st_nlink == 2, "hardlink nlink == 2");

    int b2fd = open("/mnt/dirA/b.txt", O_CREAT | O_RDWR, 0644);
    CHECK(b2fd >= 0 && write(b2fd, "BRAVO_SWAPPED", 13) == 13, "write b.txt");
    close(b2fd);
    CHECK(syscall(__NR_renameat2, AT_FDCWD, "/mnt/dirA/hard_a.txt", AT_FDCWD, "/mnt/dirA/b.txt", RENAME_NOREPLACE) < 0 &&
          errno == EEXIST, "RENAME_NOREPLACE -> EEXIST");
    CHECK(syscall(__NR_renameat2, AT_FDCWD, "/mnt/dirA/hard_a.txt", AT_FDCWD, "/mnt/dirA/b.txt", RENAME_EXCHANGE) == 0,
          "RENAME_EXCHANGE swapped hard_a.txt <-> b.txt");
    char exbuf[32] = {0};
    int exfd = open("/mnt/dirA/hard_a.txt", O_RDONLY);
    CHECK(exfd >= 0 && read(exfd, exbuf, 13) == 13 && memcmp(exbuf, "BRAVO_SWAPPED", 13) == 0,
          "RENAME_EXCHANGE verified new hard_a.txt content");
    if (exfd >= 0) close(exfd);

    /* chmod / chown / utimensat / xattrs */
    CHECK(chmod("/mnt/dirA/b.txt", 0640) == 0, "chmod 0640");
    CHECK(chown("/mnt/dirA/b.txt", 1000, 1000) == 0, "chown 1000:1000");
    struct timespec ts[2];
    ts[0].tv_sec = 1711111111; ts[0].tv_nsec = 123456789;
    ts[1].tv_sec = 1722222222; ts[1].tv_nsec = 987654321;
    CHECK(utimensat(AT_FDCWD, "/mnt/dirA/b.txt", ts, 0) == 0, "utimensat");
    CHECK(stat("/mnt/dirA/b.txt", &hst) == 0 &&
          (hst.st_mode & 0777) == 0640 && hst.st_uid == 1000 && hst.st_gid == 1000 &&
          hst.st_mtim.tv_sec == 1722222222 && hst.st_mtim.tv_nsec == 987654321,
          "stat verified chmod/chown/utimensat ns");
    CHECK(chown("/mnt/dirA/b.txt", 0, 0) == 0, "chown back to 0:0 for unprivileged host unshare -r restore -m");

    CHECK(setxattr("/mnt/dirA/b.txt", "user.flavor", "zstd-btrfs", 10, XATTR_CREATE) == 0, "setxattr user.flavor");
    CHECK(setxattr("/mnt/dirA/b.txt", "user.tier", "ring3", 5, XATTR_CREATE) == 0, "setxattr user.tier");
    CHECK(getxattr("/mnt/dirA/b.txt", "user.flavor", NULL, 0) == 10, "getxattr size query");
    char xval[32] = {0};
    CHECK(getxattr("/mnt/dirA/b.txt", "user.flavor", xval, 4) < 0 && errno == ERANGE, "getxattr ERANGE");
    CHECK(getxattr("/mnt/dirA/b.txt", "user.flavor", xval, sizeof(xval)) == 10 &&
          memcmp(xval, "zstd-btrfs", 10) == 0, "getxattr value");
    char xlist[128] = {0};
    ssize_t xllen = listxattr("/mnt/dirA/b.txt", xlist, sizeof(xlist));
    CHECK(xllen > 0, "listxattr len=%ld", (long)xllen);
    CHECK(removexattr("/mnt/dirA/b.txt", "user.tier") == 0, "removexattr");
    CHECK(getxattr("/mnt/dirA/b.txt", "user.tier", xval, sizeof(xval)) < 0 && errno == ENODATA,
          "getxattr after removexattr -> ENODATA");

    /* fchdir + getcwd (OP_BUILD_DIR_PATH) */
    int dfd = open("/mnt/dirA/nested", O_RDONLY | O_DIRECTORY);
    char cwd_buf[256] = {0};
    CHECK(dfd >= 0 && fchdir(dfd) == 0 && getcwd(cwd_buf, sizeof(cwd_buf)) != NULL &&
          strcmp(cwd_buf, "/mnt/dirA/nested") == 0,
          "fchdir+getcwd OP_BUILD_DIR_PATH got '%s'", cwd_buf);
    if (dfd >= 0) close(dfd);
    CHECK(chdir("/") == 0, "chdir /");

    /* Open-unlinked file read-after-unlink + cleanup on close */
    int ofd = open("/mnt/open_unlinked.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    static uint8_t obuf[12288], orbuf[12288];
    for (size_t i = 0; i < sizeof(obuf); i++) obuf[i] = (uint8_t)((i * 7U + 3U) & 0xffU);
    CHECK(ofd >= 0 && write(ofd, obuf, sizeof(obuf)) == (ssize_t)sizeof(obuf), "write open_unlinked.bin");
    CHECK(unlink("/mnt/open_unlinked.bin") == 0, "unlink while open");
    CHECK(stat("/mnt/open_unlinked.bin", &hst) < 0 && errno == ENOENT, "unlinked path -> ENOENT");
    CHECK(pread(ofd, orbuf, sizeof(orbuf), 0) == (ssize_t)sizeof(orbuf) &&
          memcmp(obuf, orbuf, sizeof(obuf)) == 0, "pread open-unlinked 12 KiB intact");
    close(ofd);

    /* Blocking flock + fcntl(F_SETLKW) across fork */
    test_locks_across_fork();
    printf("[boot1] PASS: POSIX lifecycle, 768 KiB BULK_WR/RD, fallocate+PUNCH_HOLE, xattrs, fchdir, orphan, flock+fcntl\n");

    /* 3. Zero-copy SHARE_RO mmap(PROT_READ), SIGSEGV RO protection, MAP_SHARED msync & execve off Zstd Btrfs */
    CHECK(mkdir("/mnt/bin", 0755) == 0, "mkdir /mnt/bin");
    int src_elf = open("/boot/hello_btrfs.elf", O_RDONLY);
    int dst_elf = open("/mnt/bin/hello_btrfs", O_CREAT | O_WRONLY | O_TRUNC, 0755);
    CHECK(src_elf >= 0 && dst_elf >= 0, "open hello_btrfs src/dst");
    static uint8_t cpbuf[32768];
    ssize_t cpn;
    while ((cpn = read(src_elf, cpbuf, sizeof(cpbuf))) > 0) {
        CHECK(write(dst_elf, cpbuf, (size_t)cpn) == cpn, "copy hello_btrfs chunk");
    }
    CHECK(fsync(dst_elf) == 0, "fsync /mnt/bin/hello_btrfs");
    close(src_elf);
    close(dst_elf);

    char *const exec_argv[] = { "/mnt/bin/hello_btrfs", "zstd-exec", NULL };
    int exec_rc = run_cmd_capture(exec_argv, cmd_out, sizeof(cmd_out));
    CHECK(exec_rc == 42 && strstr(cmd_out, "[hello_btrfs] EXEC_OFF_ZSTD_BTRFS_OK arg=zstd-exec") != NULL,
          "execve off Zstd-compressed Btrfs rc=%d out=%s", exec_rc, cmd_out);

    /* Multi-page Zstd-compressed SHARE_RO mmap + SIGSEGV guard */
    const size_t ro_sz = 65536U;
    uint8_t *ro_exp = malloc(ro_sz);
    for (size_t i = 0; i < ro_sz; i++) ro_exp[i] = (uint8_t)(((i >> 12) * 19U + (i & 63U) + '0') & 0xffU);
    int zfd = open("/mnt/zstd_ro.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(zfd >= 0 && write(zfd, ro_exp, ro_sz) == (ssize_t)ro_sz && fsync(zfd) == 0, "create zstd_ro.bin");
    close(zfd);

    zfd = open("/mnt/zstd_ro.bin", O_RDONLY);
    uint8_t *ro_map = mmap(NULL, ro_sz, PROT_READ, MAP_PRIVATE, zfd, 0);
    CHECK(ro_map != MAP_FAILED, "mmap PROT_READ zstd_ro.bin");
    if (ro_map != MAP_FAILED) {
        CHECK(memcmp(ro_map, ro_exp, ro_sz) == 0, "SHARE_RO mmap 64 KiB Zstd content match");

        struct sigaction sa, old_sa;
        memset(&sa, 0, sizeof(sa));
        sa.sa_handler = segv_handler;
        sigemptyset(&sa.sa_mask);
        CHECK(sigaction(SIGSEGV, &sa, &old_sa) == 0, "install SIGSEGV handler");
        uint8_t orig_byte = ro_map[4123];
        g_segv_count = 0;
        if (sigsetjmp(g_segv_jmp, 1) == 0) {
            *(volatile uint8_t *)(ro_map + 4123) = (uint8_t)(orig_byte ^ 0xffU);
            CHECK(0, "write to PROT_READ SHARE_RO mapping MUST fault with SIGSEGV!");
        }
        sigaction(SIGSEGV, &old_sa, NULL);
        CHECK(g_segv_count == 1, "caught SIGSEGV on RO write");
        CHECK(ro_map[4123] == orig_byte, "SHARE_RO page remained uncorrupted in mapping");
        uint8_t verify_b = 0;
        CHECK(pread(zfd, &verify_b, 1, 4123) == 1 && verify_b == orig_byte,
              "cached Btrfs page remained uncorrupted for subsequent readers");
        munmap(ro_map, ro_sz);
    }
    close(zfd);
    free(ro_exp);

    /* Writable MAP_SHARED + msync(MS_SYNC) persistence */
    int msfd = open("/mnt/mmap_shared_persist.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    static uint8_t init8k[8192];
    memset(init8k, '.', sizeof(init8k));
    CHECK(msfd >= 0 && write(msfd, init8k, sizeof(init8k)) == (ssize_t)sizeof(init8k), "seed mmap_shared_persist.bin");
    char *sh_map = mmap(NULL, 8192, PROT_READ | PROT_WRITE, MAP_SHARED, msfd, 0);
    CHECK(sh_map != MAP_FAILED, "mmap PROT_READ|PROT_WRITE MAP_SHARED");
    if (sh_map != MAP_FAILED) {
        memcpy(sh_map + 0, "PAGE0_MSYNC_PERSISTED_ON_BTRFS!", 31);
        memcpy(sh_map + 4096, "PAGE1_MSYNC_PERSISTED_ON_BTRFS!", 31);
        CHECK(msync(sh_map, 8192, MS_SYNC) == 0, "msync(MS_SYNC) 8 KiB");
        munmap(sh_map, 8192);
    }
    CHECK(fsync(msfd) == 0, "fsync mmap_shared_persist.bin");
    close(msfd);

    /* Opportunistic LEXFS_READ_F_WANT_PIN (0x00010000) LexFsDataCache pin -> warm read -> CoW overwrite invalidation */
    static uint8_t wp_init[16384], wp_r1[16384], wp_r2[16384], wp_r3[16384], wp_q[4096];
    memset(wp_init, 'P', sizeof(wp_init));
    memset(wp_q, 'Q', sizeof(wp_q));
    int wp_wfd = open("/mnt/want_pin_probe.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(wp_wfd >= 0 && write(wp_wfd, wp_init, sizeof(wp_init)) == (ssize_t)sizeof(wp_init) &&
          fsync(wp_wfd) == 0, "create want_pin_probe.bin");
    close(wp_wfd);

    int wp_rfd = open("/mnt/want_pin_probe.bin", O_RDONLY);
    CHECK(wp_rfd >= 0, "open O_RDONLY want_pin_probe.bin");
    CHECK(pread(wp_rfd, wp_r1, sizeof(wp_r1), 0) == (ssize_t)sizeof(wp_r1) &&
          memcmp(wp_r1, wp_init, sizeof(wp_init)) == 0, "cold page-aligned read populates LEXFS_READ_F_WANT_PIN");
    CHECK(pread(wp_rfd, wp_r2, sizeof(wp_r2), 0) == (ssize_t)sizeof(wp_r2) &&
          memcmp(wp_r2, wp_init, sizeof(wp_init)) == 0, "warm pinned LexFsDataCache read");

    wp_wfd = open("/mnt/want_pin_probe.bin", O_WRONLY);
    CHECK(wp_wfd >= 0 && pwrite(wp_wfd, wp_q, sizeof(wp_q), 4096) == 4096, "overwrite middle page [4K..8K) of pinned file");
    close(wp_wfd);

    memcpy(wp_init + 4096, wp_q, 4096);
    CHECK(pread(wp_rfd, wp_r3, sizeof(wp_r3), 0) == (ssize_t)sizeof(wp_r3) &&
          memcmp(wp_r3, wp_init, sizeof(wp_init)) == 0,
          "post-overwrite read invalidated LexFsDataCache & detached pinned PageCache page cleanly");
    close(wp_rfd);
    printf("[boot1] PASS: execve off Zstd Btrfs + SHARE_RO mmap + SIGSEGV RO protection + MAP_SHARED msync + WANT_PIN\n");

    /* 4. btrfsctl.elf Subvolumes, Slot-0 CoreLexFsCache OP_OPEN_CREATE (st_dev, st_ino), Snapshots & Reflinks */
    char *const sub_argv[] = { "/boot/btrfsctl.elf", "subvol", "create", "/mnt/@app", NULL };
    CHECK(run_cmd_capture(sub_argv, cmd_out, sizeof(cmd_out)) == 0, "btrfsctl subvol create /mnt/@app: %s", cmd_out);

    /* Open /mnt/@app/cache_probe.txt via O_CREAT BEFORE any stat() so CoreLexFsCache is populated by OP_OPEN_CREATE! */
    int cp_fd = open("/mnt/@app/cache_probe.txt", O_CREAT | O_RDWR, 0644);
    CHECK(cp_fd >= 0, "open O_CREAT /mnt/@app/cache_probe.txt");
    struct stat cp_fstat1, cp_stat1, cp_fstat2, cp_stat2;
    CHECK(fstat(cp_fd, &cp_fstat1) == 0, "immediate fstat after OP_OPEN_CREATE");
    CHECK(stat("/mnt/@app/cache_probe.txt", &cp_stat1) == 0, "warm CoreLexFsCache stat after OP_OPEN_CREATE");
    CHECK((uint64_t)cp_fstat1.st_dev != (uint64_t)root_st.st_dev &&
          (uint64_t)cp_fstat1.st_dev == (uint64_t)cp_stat1.st_dev &&
          (uint64_t)cp_fstat1.st_ino == (uint64_t)cp_stat1.st_ino &&
          (uint64_t)cp_fstat1.st_ino >= 256ULL,
          "Slot-0 CoreLexFsCache preserved subvol st_dev=0x%llx (!= root 0x%llx) st_ino=%llu",
          (unsigned long long)cp_fstat1.st_dev, (unsigned long long)root_st.st_dev,
          (unsigned long long)cp_fstat1.st_ino);

    /* Write + read on cp_fd to trigger CoreLexFsCache size updates (putIno) and verify st_dev/st_ino STILL preserved! */
    CHECK(write(cp_fd, "SUBVOL_CACHE_OK", 15) == 15, "write cache_probe.txt");
    char cpr[32] = {0};
    CHECK(pread(cp_fd, cpr, 15, 0) == 15 && memcmp(cpr, "SUBVOL_CACHE_OK", 15) == 0, "pread cache_probe.txt");
    CHECK(fstat(cp_fd, &cp_fstat2) == 0 && stat("/mnt/@app/cache_probe.txt", &cp_stat2) == 0 &&
          (uint64_t)cp_fstat2.st_dev == (uint64_t)cp_fstat1.st_dev &&
          (uint64_t)cp_stat2.st_dev == (uint64_t)cp_fstat1.st_dev &&
          (uint64_t)cp_stat2.st_ino == (uint64_t)cp_fstat1.st_ino &&
          cp_stat2.st_size == 15,
          "Slot-0 CoreLexFsCache preserved subvol (st_dev, st_ino) across OP_WRITE/OP_READ");
    close(cp_fd);

    /* Run AP Core 1 pthread to verify SMP operations + warm AP CoreLexFsCache subvol stat hit */
    struct ap_cache_ctx ap_ctx = {
        .path = "/mnt/@app/cache_probe.txt",
        .exp_dev = (uint64_t)cp_fstat1.st_dev,
        .exp_ino = (uint64_t)cp_fstat1.st_ino,
        .exp_size = 15,
        .ok = 0,
    };
    pthread_t th;
    CHECK(pthread_create(&th, NULL, ap_core1_worker, &ap_ctx) == 0, "pthread_create Core 1");
    pthread_join(th, NULL);
    CHECK(ap_ctx.ok == 1, "AP Core 1 SMP Btrfs + warm CoreLexFsCache subvol stat verified");

    /* fchdir + getcwd inside nested subvolume directory */
    CHECK(mkdir("/mnt/@app/sub", 0755) == 0, "mkdir /mnt/@app/sub");
    int sub_dfd = open("/mnt/@app/sub", O_RDONLY | O_DIRECTORY);
    memset(cwd_buf, 0, sizeof(cwd_buf));
    CHECK(sub_dfd >= 0 && fchdir(sub_dfd) == 0 && getcwd(cwd_buf, sizeof(cwd_buf)) != NULL &&
          strcmp(cwd_buf, "/mnt/@app/sub") == 0,
          "fchdir+getcwd across subvolume boundary got '%s'", cwd_buf);
    if (sub_dfd >= 0) close(sub_dfd);
    chdir("/");

    /* Populate /mnt/@app/v1.txt, take RO & RW snapshots via btrfsctl.elf */
    int v1_fd = open("/mnt/@app/v1.txt", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(v1_fd >= 0 && write(v1_fd, "APP_V1_PAYLOAD", 14) == 14, "write /mnt/@app/v1.txt");
    close(v1_fd);

    char *const snap_ro_argv[] = { "/boot/btrfsctl.elf", "subvol", "snapshot", "-r", "/mnt/@app", "/mnt/@snap_ro", NULL };
    char *const snap_rw_argv[] = { "/boot/btrfsctl.elf", "subvol", "snapshot", "/mnt/@app", "/mnt/@snap_rw", NULL };
    CHECK(run_cmd_capture(snap_ro_argv, cmd_out, sizeof(cmd_out)) == 0, "btrfsctl snapshot -r @snap_ro: %s", cmd_out);
    CHECK(run_cmd_capture(snap_rw_argv, cmd_out, sizeof(cmd_out)) == 0, "btrfsctl snapshot @snap_rw: %s", cmd_out);

    CHECK(open("/mnt/@snap_ro/forbid.txt", O_CREAT | O_WRONLY, 0644) < 0 && errno == EROFS,
          "create in RDONLY snapshot -> EROFS");
    CHECK(unlink("/mnt/@snap_ro/v1.txt") < 0 && errno == EROFS,
          "unlink in RDONLY snapshot -> EROFS");

    /* Mutate @app and @snap_rw independently; verify @snap_ro untouched */
    v1_fd = open("/mnt/@app/v1.txt", O_WRONLY | O_TRUNC);
    CHECK(v1_fd >= 0 && write(v1_fd, "APP_LIVE_V2_UPDATED", 19) == 19, "update @app/v1.txt");
    close(v1_fd);

    int rw_fd = open("/mnt/@snap_rw/v1.txt", O_WRONLY | O_TRUNC);
    CHECK(rw_fd >= 0 && write(rw_fd, "SNAP_RW_DIVERGED_OK", 19) == 19, "update @snap_rw/v1.txt");
    close(rw_fd);

    char snap_rb[32] = {0};
    int ro_fd = open("/mnt/@snap_ro/v1.txt", O_RDONLY);
    CHECK(ro_fd >= 0 && read(ro_fd, snap_rb, sizeof(snap_rb)) == 14 &&
          memcmp(snap_rb, "APP_V1_PAYLOAD", 14) == 0, "RDONLY snapshot isolated: '%s'", snap_rb);
    if (ro_fd >= 0) close(ro_fd);

    /* btrfsctl.elf reflink (FICLONE) + FICLONERANGE + CoW partial 4 KiB overwrite */
    char *const refl_argv[] = { "/boot/btrfsctl.elf", "reflink", "/mnt/bulk768k.bin", "/mnt/reflink_whole.bin", NULL };
    CHECK(run_cmd_capture(refl_argv, cmd_out, sizeof(cmd_out)) == 0, "btrfsctl reflink: %s", cmd_out);

    int cfd = open("/mnt/reflink_whole.bin", O_RDWR);
    static uint8_t cow_page[4096];
    memset(cow_page, 'Z', sizeof(cow_page));
    CHECK(cfd >= 0 && pwrite(cfd, cow_page, sizeof(cow_page), 8192) == 4096, "CoW overwrite [8K..12K) on reflink");
    close(cfd);

    /* Verify original bulk768k.bin is 100% untouched, and reflink_whole.bin has 'Z' only in [8K..12K) */
    bfd = open("/mnt/bulk768k.bin", O_RDONLY);
    CHECK(bfd >= 0 && read(bfd, rbulk, bulk_sz) == (ssize_t)bulk_sz && memcmp(wbulk, rbulk, bulk_sz) == 0,
          "original bulk768k.bin 100%% untouched after CoW overwrite on reflink");

    int rrng_fd = open("/mnt/reflink_range.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    struct file_clone_range_arg cra = {
        .src_fd = bfd,
        .src_offset = 65536ULL,
        .src_length = 32768ULL,
        .dest_offset = 4096ULL,
    };
    CHECK(rrng_fd >= 0 && ioctl(rrng_fd, FICLONERANGE_CMD, &cra) == 0, "ioctl FICLONERANGE [64K..96K) -> +4K");
    static uint8_t rrng_buf[36864];
    CHECK(pread(rrng_fd, rrng_buf, sizeof(rrng_buf), 0) == (ssize_t)sizeof(rrng_buf), "read reflink_range.bin");
    int rng_zero_ok = 1;
    for (size_t i = 0; i < 4096; i++) if (rrng_buf[i] != 0) rng_zero_ok = 0;
    CHECK(rng_zero_ok && memcmp(rrng_buf + 4096, wbulk + 65536, 32768) == 0,
          "FICLONERANGE sparse hole [0..4K) + cloned [4K..36K) exact match");
    close(rrng_fd);
    close(bfd);

    cfd = open("/mnt/reflink_whole.bin", O_RDONLY);
    CHECK(cfd >= 0 && read(cfd, rbulk, bulk_sz) == (ssize_t)bulk_sz, "read reflink_whole.bin");
    close(cfd);
    memcpy(wbulk + 8192, cow_page, 4096);
    CHECK(memcmp(wbulk, rbulk, bulk_sz) == 0, "reflink_whole.bin CoW slice + shared 764 KiB exact match");

    /* Unprivileged UID/GID 1000 DAC enforcement on OP_BUILD_DIR_PATH (fchdir) & OP_IOCTL (SUBVOL_CREATE_V2 / SNAP_CREATE_V2) */
    CHECK(mkdir("/mnt/root_secret", 0700) == 0, "mkdir /mnt/root_secret 0700");
    int secret_opath_fd = open("/mnt/root_secret", O_PATH | O_DIRECTORY);
    CHECK(secret_opath_fd >= 0, "open O_PATH /mnt/root_secret");
    CHECK(mkdir("/mnt/u1000_dir", 0755) == 0 && chown("/mnt/u1000_dir", 1000, 1000) == 0,
          "mkdir+chown /mnt/u1000_dir 1000:1000");

    pid_t dac_pid = fork();
    CHECK(dac_pid >= 0, "fork unprivileged DAC child");
    if (dac_pid == 0) {
        if (setresgid(1000, 1000, 1000) != 0 || setresuid(1000, 1000, 1000) != 0) _exit(30);
        /* 1. fchdir on O_PATH FD to 0700 0:0 dir MUST fail with EACCES */
        if (fchdir(secret_opath_fd) == 0 || errno != EACCES) _exit(31);

        /* 2. BTRFS_IOC_SUBVOL_CREATE_V2 & BTRFS_IOC_SNAP_CREATE_V2 on /mnt (0755, 0:0) MUST fail with EACCES */
        int r_mnt_fd = open("/mnt", O_RDONLY | O_DIRECTORY);
        int r_app_fd = open("/mnt/@app", O_RDONLY | O_DIRECTORY);
        if (r_mnt_fd < 0 || r_app_fd < 0) _exit(32);

        static struct boot1_vol_args_v2 varg;
        memset(&varg, 0, sizeof(varg));
        strcpy(varg.name, "@forbid_sub");
        if (ioctl(r_mnt_fd, BTRFS_IOC_SUBVOL_CREATE_V2_CMD, &varg) == 0 || errno != EACCES) _exit(33);

        memset(&varg, 0, sizeof(varg));
        varg.fd = r_app_fd;
        strcpy(varg.name, "@forbid_snap");
        if (ioctl(r_mnt_fd, BTRFS_IOC_SNAP_CREATE_V2_CMD, &varg) == 0 || errno != EACCES) _exit(34);
        close(r_app_fd);
        close(r_mnt_fd);

        /* 3. BTRFS_IOC_SUBVOL_CREATE_V2 on /mnt/u1000_dir (0755, 1000:1000) MUST succeed with 1000:1000 ownership */
        int u_dir_fd = open("/mnt/u1000_dir", O_RDONLY | O_DIRECTORY);
        if (u_dir_fd < 0) _exit(35);
        memset(&varg, 0, sizeof(varg));
        strcpy(varg.name, "@user_sub");
        if (ioctl(u_dir_fd, BTRFS_IOC_SUBVOL_CREATE_V2_CMD, &varg) != 0) _exit(36);
        close(u_dir_fd);

        struct stat ust;
        if (stat("/mnt/u1000_dir/@user_sub", &ust) != 0 || ust.st_uid != 1000 || ust.st_gid != 1000) _exit(37);
        _exit(0);
    }
    if (dac_pid > 0) {
        int dac_wst = 0;
        CHECK(waitpid(dac_pid, &dac_wst, 0) == dac_pid && WIFEXITED(dac_wst) && WEXITSTATUS(dac_wst) == 0,
              "unprivileged UID 1000 fchdir & OP_IOCTL DAC child wst=0x%x (exit=%d)",
              dac_wst, WEXITSTATUS(dac_wst));
    }
    if (secret_opath_fd >= 0) close(secret_opath_fd);
    /* Reset ownership back to 0:0 so unprivileged host `unshare -r btrfs restore -m` maps cleanly */
    CHECK(chown("/mnt/u1000_dir/@user_sub", 0, 0) == 0 && chown("/mnt/u1000_dir", 0, 0) == 0,
          "chown /mnt/u1000_dir/@user_sub & /mnt/u1000_dir back to 0:0");

    char *const sync_argv[] = { "/boot/btrfsctl.elf", "sync", "/mnt", NULL };
    CHECK(run_cmd_capture(sync_argv, cmd_out, sizeof(cmd_out)) == 0, "btrfsctl sync /mnt: %s", cmd_out);

    free(wbulk);
    free(rbulk);

    if (g_fails != 0) {
        fprintf(stderr, "[boot1] FAILED with %d error(s)\n", g_fails);
        return 1;
    }
    printf("[boot1] PASS: btrfsctl subvolumes, Slot-0 CoreLexFsCache (st_dev,st_ino), RO/RW snapshots & reflinks\n");
    printf("[boot1] ALL BOOT1 BTRFS CHECKS PASS\n");
    return 0;
}
"""


BOOT2_INIT_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define EXT4_SUPER_MAGIC_VAL    0xef53ULL
#define BTRFS_SUPER_MAGIC_VAL   0x9123683eULL
#define FICLONE_CMD             0x40049409UL

static int g_fails = 0;

#define CHECK(cond, fmt, ...) do { \
    if (!(cond)) { \
        fprintf(stderr, "[boot2 FAIL line %d] " fmt " (errno=%d)\n", __LINE__, ##__VA_ARGS__, errno); \
        g_fails++; \
    } \
} while (0)

static uint64_t mono_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)(ts.tv_nsec / 1000000ULL);
}

static int wait_for_mount_magic(const char *path, uint64_t magic, int timeout_ms) {
    for (int ms = 0; ms < timeout_ms; ms += 5) {
        struct statfs sf;
        if (statfs(path, &sf) == 0 && (uint64_t)sf.f_type == magic) {
            return 0;
        }
        usleep(5000);
    }
    return -1;
}

static pid_t spawn_lexbtrfsd(void) {
    pid_t pid = fork();
    if (pid == 0) {
        char *const argv[] = {
            "/boot/lexbtrfsd.elf", "--mount", "/btrfs", "--compress", "zstd", "/dev/vdb", NULL
        };
        char *const envp[] = { "PATH=/boot:/bin:/usr/bin", NULL };
        execve("/boot/lexbtrfsd.elf", argv, envp);
        _exit(127);
    }
    return pid;
}

static int run_btrfsctl(char *const argv[]) {
    pid_t pid = fork();
    if (pid < 0) return -1;
    if (pid == 0) {
        char *const envp[] = { "PATH=/boot:/bin:/usr/bin", NULL };
        execve(argv[0], argv, envp);
        _exit(127);
    }
    int wst = 0;
    if (waitpid(pid, &wst, 0) != pid || !WIFEXITED(wst)) return -1;
    return WEXITSTATUS(wst);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    /* 1. Verify /mnt is ext4 on /dev/vda */
    CHECK(wait_for_mount_magic("/mnt", EXT4_SUPER_MAGIC_VAL, 8000) == 0,
          "/mnt mounted as ext4 (0xef53)");
    int efd = open("/mnt/ext4_file.txt", O_CREAT | O_RDWR | O_TRUNC, 0644);
    const char *ext4_msg = "EXT4_ON_VDA_SIDE_BY_SIDE_WITH_BTRFS_ON_VDB!";
    CHECK(efd >= 0 && write(efd, ext4_msg, strlen(ext4_msg)) == (ssize_t)strlen(ext4_msg) &&
          fsync(efd) == 0, "seed /mnt/ext4_file.txt");

    /* 2. Mount /btrfs on /dev/vdb via Ring-3 lexbtrfsd.elf */
    CHECK(mkdir("/btrfs", 0755) == 0 || errno == EEXIST, "mkdir /btrfs");
    pid_t bpid1 = spawn_lexbtrfsd();
    CHECK(bpid1 > 0, "spawn lexbtrfsd #1 pid=%d", (int)bpid1);
    CHECK(wait_for_mount_magic("/btrfs", BTRFS_SUPER_MAGIC_VAL, 8000) == 0,
          "/btrfs mounted as Btrfs (0x9123683e)");

    /* 3. Cross-filesystem FICLONE between ext4 (/mnt) and btrfs (/btrfs) MUST return EXDEV */
    int bfd = open("/btrfs/btrfs_file.txt", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(bfd >= 0, "open /btrfs/btrfs_file.txt");
    CHECK(ioctl(bfd, FICLONE_CMD, (unsigned long)efd) < 0 && errno == EXDEV,
          "cross-mount FICLONE ext4 -> btrfs rejected with EXDEV");
    CHECK(ioctl(efd, FICLONE_CMD, (unsigned long)bfd) < 0 && errno == EXDEV,
          "cross-mount FICLONE btrfs -> ext4 rejected with EXDEV");

    /* Copy ext4 -> btrfs, reflink, create subvolume + snapshot, and commit durable state */
    CHECK(write(bfd, ext4_msg, strlen(ext4_msg)) == (ssize_t)strlen(ext4_msg) && fsync(bfd) == 0,
          "copy payload to /btrfs/btrfs_file.txt");
    close(bfd);
    close(efd);

    char *const refl_argv[] = { "/boot/btrfsctl.elf", "reflink", "/btrfs/btrfs_file.txt", "/btrfs/cloned.txt", NULL };
    char *const sub_argv[]  = { "/boot/btrfsctl.elf", "subvol", "create", "/btrfs/@vault", NULL };
    CHECK(run_btrfsctl(refl_argv) == 0, "btrfsctl reflink on /btrfs");
    CHECK(run_btrfsctl(sub_argv) == 0, "btrfsctl subvol create /btrfs/@vault");

    int vfd = open("/btrfs/@vault/secret.txt", O_CREAT | O_RDWR | O_TRUNC, 0644);
    const char *vmsg = "SURVIVES_RING3_DAEMON_SIGKILL_100_PERCENT!";
    CHECK(vfd >= 0 && write(vfd, vmsg, strlen(vmsg)) == (ssize_t)strlen(vmsg) && fsync(vfd) == 0,
          "write /btrfs/@vault/secret.txt");
    close(vfd);

    char *const snap_argv[] = { "/boot/btrfsctl.elf", "subvol", "snapshot", "-r", "/btrfs/@vault", "/btrfs/@vault_snap", NULL };
    CHECK(run_btrfsctl(snap_argv) == 0, "btrfsctl snapshot -r /btrfs/@vault_snap");

    /* Create an open-unlinked orphan file and commit its ORPHAN_ITEM to disk before SIGKILL! */
    int orph_fd = open("/btrfs/crash_orphan.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    static uint8_t obuf[32768];
    memset(obuf, 0xA5, sizeof(obuf));
    CHECK(orph_fd >= 0 && write(orph_fd, obuf, sizeof(obuf)) == (ssize_t)sizeof(obuf), "write crash_orphan.bin");
    CHECK(unlink("/btrfs/crash_orphan.bin") == 0, "unlink crash_orphan.bin while FD stays open");

    char *const sync_argv[] = { "/boot/btrfsctl.elf", "sync", "/btrfs", NULL };
    CHECK(run_btrfsctl(sync_argv) == 0, "btrfsctl sync /btrfs (committing ORPHAN_ITEM & snapshot)");

    /* Also leave an uncommitted scratch write in memory right before SIGKILL */
    int ufd = open("/btrfs/uncommitted_inflight.tmp", O_CREAT | O_WRONLY, 0644);
    if (ufd >= 0) {
        (void)write(ufd, "UNCOMMITTED", 11);
        close(ufd);
    }
    printf("[boot2] PASS: dual ext4(/mnt)+btrfs(/btrfs) & cross-mount EXDEV verified; injecting SIGKILL into lexbtrfsd\n");

    /* 4. Self-Healing Ring-3 Crash Test: kill(bpid1, SIGKILL) -> respawn -> verify recovery! */
    uint64_t t0 = mono_ms();
    CHECK(kill(bpid1, SIGKILL) == 0, "kill(lexbtrfsd, SIGKILL)");
    int wst = 0;
    CHECK(waitpid(bpid1, &wst, 0) == bpid1 && WIFSIGNALED(wst) && WTERMSIG(wst) == SIGKILL,
          "reaped SIGKILLed lexbtrfsd wst=0x%x", wst);
    close(orph_fd);

    /* Wait until VFS unregisters crashed /btrfs mount so /btrfs falls back to root VFS */
    for (int i = 0; i < 200; i++) {
        struct statfs sf;
        if (statfs("/btrfs", &sf) == 0 && (uint64_t)sf.f_type != BTRFS_SUPER_MAGIC_VAL) break;
        usleep(2000);
    }

    pid_t bpid2 = spawn_lexbtrfsd();
    CHECK(bpid2 > 0, "respawned lexbtrfsd #2 pid=%d", (int)bpid2);
    CHECK(wait_for_mount_magic("/btrfs", BTRFS_SUPER_MAGIC_VAL, 8000) == 0,
          "respawned lexbtrfsd remounted /btrfs");
    uint64_t heal_ms = mono_ms() - t0;
    printf("[boot2] Self-healed Ring-3 lexbtrfsd crash in %llu ms!\n", (unsigned long long)heal_ms);

    /* Verify committed files, reflink, subvolume & RDONLY snapshot survived 100% intact */
    char rbuf[128] = {0};
    int r1 = open("/btrfs/cloned.txt", O_RDONLY);
    CHECK(r1 >= 0 && read(r1, rbuf, sizeof(rbuf)) == (ssize_t)strlen(ext4_msg) &&
          memcmp(rbuf, ext4_msg, strlen(ext4_msg)) == 0, "post-heal /btrfs/cloned.txt intact");
    if (r1 >= 0) close(r1);

    memset(rbuf, 0, sizeof(rbuf));
    int r2 = open("/btrfs/@vault_snap/secret.txt", O_RDONLY);
    CHECK(r2 >= 0 && read(r2, rbuf, sizeof(rbuf)) == (ssize_t)strlen(vmsg) &&
          memcmp(rbuf, vmsg, strlen(vmsg)) == 0, "post-heal /btrfs/@vault_snap/secret.txt intact");
    if (r2 >= 0) close(r2);

    /* Write a post-recovery durable file on /btrfs and verify ext4 /mnt never blinked */
    int pfd = open("/btrfs/post_heal.txt", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(pfd >= 0 && write(pfd, "HEALED_OK", 9) == 9 && fsync(pfd) == 0, "write post_heal.txt");
    close(pfd);

    memset(rbuf, 0, sizeof(rbuf));
    int er = open("/mnt/ext4_file.txt", O_RDONLY);
    CHECK(er >= 0 && read(er, rbuf, sizeof(rbuf)) == (ssize_t)strlen(ext4_msg) &&
          memcmp(rbuf, ext4_msg, strlen(ext4_msg)) == 0, "ext4 /mnt completely unaffected by btrfs crash");
    if (er >= 0) close(er);

    /* Cleanly stop secondary lexbtrfsd via SIGTERM so all user pages are reaped (live_pages == 22) */
    CHECK(kill(bpid2, SIGTERM) == 0, "kill(lexbtrfsd #2, SIGTERM)");
    wst = 0;
    CHECK(waitpid(bpid2, &wst, 0) == bpid2 && WIFEXITED(wst) && WEXITSTATUS(wst) == 0,
          "lexbtrfsd #2 clean SIGTERM exit wst=0x%x", wst);

    if (g_fails != 0) {
        fprintf(stderr, "[boot2] FAILED with %d error(s)\n", g_fails);
        return 1;
    }
    printf("[boot2] PASS: Ring-3 SIGKILL recovery + startup orphan purge + clean SIGTERM unmount\n");
    printf("[boot2] ALL BOOT2 DUAL-MOUNT & SELF-HEAL CHECKS PASS\n");
    return 0;
}
"""


PWRLOSS_BTRFS_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <unistd.h>

#define BTRFS_SUPER_MAGIC_VAL        0x9123683eULL
#define FICLONE_CMD                  0x40049409UL
#define BTRFS_IOC_SNAP_CREATE_V2_CMD 0x50009417UL
#define BTRFS_IOC_SUBVOL_CREATE_V2_CMD 0x50009418UL
#define BTRFS_SUBVOL_RDONLY_FL       2ULL

#define MAX_RECORDS                  45
#define REC_SIZE                     6144U

struct btrfs_ioctl_vol_args_v2_raw {
    int64_t  fd;
    uint64_t transid;
    uint64_t flags;
    uint64_t unused[4];
    char     name[4040];
};

static void fill_record(int k, uint8_t *buf) {
    uint32_t seed = (uint32_t)k * 2654435761U ^ 0x9e3779b9U;
    int hdr = snprintf((char *)buf, 64, "BTRFS_PWRLOSS_REC_%04d_MAGIC_A55A:", k);
    for (size_t i = (size_t)hdr; i < REC_SIZE - 8U; i++) {
        seed = seed * 1664525U + 1013904223U;
        buf[i] = (uint8_t)(((seed >> 16) & 0x3fU) + 0x30U);
    }
    uint32_t csum = 0x811c9dc5U;
    for (size_t i = 0; i < REC_SIZE - 8U; i++) {
        csum ^= buf[i];
        csum *= 0x01000193U;
    }
    snprintf((char *)(buf + REC_SIZE - 8U), 8, "%07x", csum & 0x0fffffffU);
}

static int verify_record_file(const char *path, int k) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return (errno == ENOENT) ? 0 : -1;
    static uint8_t got[REC_SIZE], exp[REC_SIZE];
    ssize_t n = read(fd, got, sizeof(got));
    close(fd);
    if (n != (ssize_t)REC_SIZE) {
        printf("[btrfs-pwrloss] CORRUPT size path=%s k=%d n=%ld\n", path, k, (long)n);
        return -1;
    }
    fill_record(k, exp);
    if (memcmp(got, exp, REC_SIZE) != 0) {
        printf("[btrfs-pwrloss] CORRUPT content path=%s k=%d\n", path, k);
        return -1;
    }
    return 1;
}

static int wait_for_btrfs_mnt(void) {
    for (int ms = 0; ms < 8000; ms += 10) {
        struct statfs sf;
        if (statfs("/mnt", &sf) == 0 && (uint64_t)sf.f_type == BTRFS_SUPER_MAGIC_VAL) {
            return 0;
        }
        usleep(10000);
    }
    return -1;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    if (wait_for_btrfs_mnt() != 0) {
        printf("[btrfs-pwrloss] FAIL /mnt Btrfs mount timeout\n");
        return 1;
    }

    int mnt_fd = open("/mnt", O_RDONLY | O_DIRECTORY);
    if (mnt_fd < 0) {
        printf("[btrfs-pwrloss] FAIL open /mnt errno=%d\n", errno);
        return 1;
    }

    /* Ensure /mnt/@work subvolume & /mnt/scratch exist */
    struct stat st;
    if (stat("/mnt/@work", &st) != 0) {
        struct btrfs_ioctl_vol_args_v2_raw sub_arg;
        memset(&sub_arg, 0, sizeof(sub_arg));
        strcpy(sub_arg.name, "@work");
        if (ioctl(mnt_fd, BTRFS_IOC_SUBVOL_CREATE_V2_CMD, &sub_arg) != 0) {
            printf("[btrfs-pwrloss] FAIL create @work errno=%d\n", errno);
            return 1;
        }
    }
    mkdir("/mnt/@work/committed", 0755);
    mkdir("/mnt/scratch", 0755);

    /* Audit all committed records 1..MAX_RECORDS, ensures zero gaps and zero torn files/snapshots/reflinks */
    int contig = 0;
    int saw_gap = 0;
    for (int k = 1; k <= MAX_RECORDS; k++) {
        char rpath[128];
        snprintf(rpath, sizeof(rpath), "/mnt/@work/committed/rec_%04d.bin", k);
        int rc = verify_record_file(rpath, k);
        if (rc < 0) return 1;
        if (rc == 0) {
            saw_gap = 1;
            continue;
        }
        if (saw_gap) {
            printf("[btrfs-pwrloss] GAP before record %d (contig=%d)\n", k, contig);
            return 1;
        }
        contig = k;

        /* If a clone or snapshot for k exists on disk, verify it is 100% byte-exact too! */
        if ((k % 3) == 0) {
            char cpath[128];
            snprintf(cpath, sizeof(cpath), "/mnt/@work/committed/clone_%04d.bin", k);
            int crc = verify_record_file(cpath, k);
            if (crc < 0) return 1;
        }
        if ((k % 5) == 0) {
            char sdir[128];
            snprintf(sdir, sizeof(sdir), "/mnt/@snap_%04d", k);
            if (stat(sdir, &st) == 0) {
                char spath[160], snext[160];
                snprintf(spath, sizeof(spath), "/mnt/@snap_%04d/committed/rec_%04d.bin", k, k);
                if (verify_record_file(spath, k) != 1) {
                    printf("[btrfs-pwrloss] FAIL snapshot %s missing rec_%04d\n", sdir, k);
                    return 1;
                }
                snprintf(snext, sizeof(snext), "/mnt/@snap_%04d/committed/rec_%04d.bin", k, k + 1);
                if (stat(snext, &st) == 0) {
                    printf("[btrfs-pwrloss] FAIL snapshot %s leaked future rec_%04d!\n", sdir, k + 1);
                    return 1;
                }
            }
        }
    }

    printf("[btrfs-pwrloss] VERIFIED_CONTIG=%d\n", contig);

    int work_fd = open("/mnt/@work", O_RDONLY | O_DIRECTORY);
    int cdir_fd = open("/mnt/@work/committed", O_RDONLY | O_DIRECTORY);
    if (work_fd < 0 || cdir_fd < 0) {
        printf("[btrfs-pwrloss] FAIL open @work dirs errno=%d\n", errno);
        return 1;
    }

    static uint8_t rec_buf[REC_SIZE];
    static uint8_t churn_buf[8192];
    memset(churn_buf, 0x5E, sizeof(churn_buf));

    for (int k = contig + 1; k <= MAX_RECORDS; k++) {
        /* Uncommitted background churn (never fsynced directly) */
        char churn_p[128];
        snprintf(churn_p, sizeof(churn_p), "/mnt/scratch/churn_%02d.tmp", k % 7);
        int ch_fd = open(churn_p, O_CREAT | O_RDWR | O_TRUNC, 0644);
        if (ch_fd >= 0) {
            (void)write(ch_fd, churn_buf, sizeof(churn_buf));
            close(ch_fd);
        }

        /* Stage record k -> fsync -> atomic rename */
        fill_record(k, rec_buf);
        int sfd = open("/mnt/@work/stage.tmp", O_CREAT | O_RDWR | O_TRUNC, 0644);
        if (sfd < 0 || write(sfd, rec_buf, REC_SIZE) != (ssize_t)REC_SIZE || fsync(sfd) != 0) {
            printf("[btrfs-pwrloss] FAIL write/fsync stage k=%d errno=%d\n", k, errno);
            return 1;
        }
        close(sfd);

        char rpath[128];
        snprintf(rpath, sizeof(rpath), "/mnt/@work/committed/rec_%04d.bin", k);
        if (rename("/mnt/@work/stage.tmp", rpath) != 0) {
            printf("[btrfs-pwrloss] FAIL rename k=%d errno=%d\n", k, errno);
            return 1;
        }

        /* Every 3rd record: O(1) FICLONE reflink */
        if ((k % 3) == 0) {
            char cpath[128];
            snprintf(cpath, sizeof(cpath), "/mnt/@work/committed/clone_%04d.bin", k);
            int src_fd = open(rpath, O_RDONLY);
            int dst_fd = open(cpath, O_CREAT | O_WRONLY | O_TRUNC, 0644);
            if (src_fd < 0 || dst_fd < 0 || ioctl(dst_fd, FICLONE_CMD, (unsigned long)src_fd) != 0) {
                printf("[btrfs-pwrloss] FAIL FICLONE k=%d errno=%d\n", k, errno);
                return 1;
            }
            close(dst_fd);
            close(src_fd);
        }

        /* Every 5th record: O(1) read-only point-in-time snapshot /mnt/@snap_%04d */
        if ((k % 5) == 0) {
            char sdir[128];
            snprintf(sdir, sizeof(sdir), "/mnt/@snap_%04d", k);
            if (stat(sdir, &st) != 0) {
                struct btrfs_ioctl_vol_args_v2_raw snap_arg;
                memset(&snap_arg, 0, sizeof(snap_arg));
                snap_arg.fd = work_fd;
                snap_arg.flags = BTRFS_SUBVOL_RDONLY_FL;
                snprintf(snap_arg.name, sizeof(snap_arg.name), "@snap_%04d", k);
                if (ioctl(mnt_fd, BTRFS_IOC_SNAP_CREATE_V2_CMD, &snap_arg) != 0) {
                    printf("[btrfs-pwrloss] FAIL SNAP_CREATE_V2 k=%d errno=%d\n", k, errno);
                    return 1;
                }
            }
        }

        /* Durable transaction commit via fsync */
        if (fsync(cdir_fd) != 0 || fsync(mnt_fd) != 0) {
            printf("[btrfs-pwrloss] FAIL fsync dir k=%d errno=%d\n", k, errno);
            return 1;
        }
        printf("[btrfs-pwrloss] COMMIT %d\n", k);

        /* Fire more post-commit uncommitted churn right as host races to SIGKILL QEMU! */
        int ch2 = open("/mnt/scratch/inflight_after_commit.tmp", O_CREAT | O_RDWR | O_TRUNC, 0644);
        if (ch2 >= 0) {
            (void)write(ch2, churn_buf, 4096);
            close(ch2);
        }
    }

    close(cdir_fd);
    close(work_fd);
    close(mnt_fd);
    printf("[btrfs-pwrloss] ALL_DONE %d\n", MAX_RECORDS);
    return 0;
}
"""


def run_until_commit_then_sigkill(
    iso_path: Path,
    btrfs_img: Path,
    expect_min_k: int,
    target_k: int,
    round_idx: int,
    timeout: int = 90,
) -> tuple[int, int, str]:
    t0 = time.monotonic()
    proc = subprocess.Popen(
        qemu_base_cmd(iso_path, btrfs_img, smp=2, mem_mb=512),
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    assert proc.stdout is not None
    lines: list[str] = []
    verified_k: int | None = None
    killed_at_k: int | None = None
    try:
        while True:
            if time.monotonic() - t0 > timeout:
                proc.kill()
                raise RuntimeError(f"Power-loss round {round_idx}: timeout waiting for COMMIT {target_k}\n" + "".join(lines))
            line = proc.stdout.readline()
            if not line:
                break
            clean = line.replace("\r", "")
            lines.append(clean)
            if "[btrfs-pwrloss] CORRUPT" in clean or "[btrfs-pwrloss] GAP" in clean or "[btrfs-pwrloss] FAIL" in clean:
                proc.kill()
                raise RuntimeError(f"Power-loss round {round_idx}: durability failure:\n" + "".join(lines))
            m_ver = re.search(r"\[btrfs-pwrloss\] VERIFIED_CONTIG=(\d+)", clean)
            if m_ver:
                verified_k = int(m_ver.group(1))
                if verified_k < expect_min_k:
                    proc.kill()
                    raise RuntimeError(
                        f"Power-loss round {round_idx}: lost committed records! verified={verified_k} < expected={expect_min_k}\n"
                        + "".join(lines)
                    )
            m_com = re.search(r"\[btrfs-pwrloss\] COMMIT (\d+)", clean)
            if m_com:
                k = int(m_com.group(1))
                if k >= target_k:
                    killed_at_k = k
                    proc.kill()  # Hard SIGKILL on entire qemu-system-x86_64!
                    break
    finally:
        proc.wait(timeout=15)
    log = "".join(lines)
    if verified_k is None or killed_at_k is None:
        raise RuntimeError(
            f"Power-loss round {round_idx}: QEMU exited early (rc={proc.returncode}, verified={verified_k}, killed_at={killed_at_k})\n{log}"
        )
    return verified_k, killed_at_k, log


def main() -> int:
    t_suite = time.monotonic()
    with tempfile.TemporaryDirectory(prefix="lexell-kvm-btrfs-p4-") as tmp:
        tmpdir = Path(tmp)

        # =====================================================================
        # GATE 0: Zero Borrow Warnings + 100% Static ELF Verification
        # =====================================================================
        print("[Btrfs-KVM Gate 0] Verifying 0 borrow warnings & static ELFs (lexbtrfsd.elf, btrfsctl.elf)...")
        lexbtrfsd_src = BTRFS_DIR / "lexbtrfsd.lxl"
        btrfsctl_src = BTRFS_DIR / "btrfsctl.lxl"
        assert_zero_borrow_warnings(btrfsctl_src, tmpdir / "btrfsctl.br")
        assert_zero_borrow_warnings(lexbtrfsd_src, tmpdir / "lexbtrfsd.br")

        btrfsctl_elf = tmpdir / "btrfsctl.elf"
        lexbtrfsd_elf = tmpdir / "lexbtrfsd.elf"
        run_checked([str(LXLC), str(btrfsctl_src), "-O", "-L", str(LXL_LIB), "-o", str(btrfsctl_elf)], cwd=REPO_ROOT)
        run_checked([str(LXLC), str(lexbtrfsd_src), "-O", "-L", str(LXL_LIB), "-o", str(lexbtrfsd_elf)], cwd=REPO_ROOT)
        assert_static_elf(btrfsctl_elf)
        assert_static_elf(lexbtrfsd_elf)
        print(
            f"  PASS Gate 0: 0 borrow warnings, static ET_EXEC ELFs verified "
            f"(lexbtrfsd.elf={lexbtrfsd_elf.stat().st_size // 1024} KiB, "
            f"btrfsctl.elf={btrfsctl_elf.stat().st_size // 1024} KiB)"
        )

        # Build kernel.elf + lexfsd.elf + C guest binaries
        kbuild = tmpdir / "kernel_build"
        print("[Btrfs-KVM] Building kernel.elf (--link-only) & guest test binaries...")
        run_checked(
            [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
            env={"BUILD_DIR": str(kbuild), "LEXELLC": str(LXLC)},
        )
        kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"

        lexfsd_elf = tmpdir / "lexfsd.elf"
        hello_elf = tmpdir / "hello_btrfs.elf"
        boot1_elf = tmpdir / "btrfs_boot1_init.elf"
        boot2_elf = tmpdir / "btrfs_boot2_init.elf"
        pwrloss_elf = tmpdir / "btrfs_pwrloss_init.elf"

        (tmpdir / "hello_btrfs.c").write_text(HELLO_BTRFS_C)
        (tmpdir / "boot1_init.c").write_text(BOOT1_INIT_C)
        (tmpdir / "boot2_init.c").write_text(BOOT2_INIT_C)
        (tmpdir / "pwrloss_btrfs.c").write_text(PWRLOSS_BTRFS_C)

        run_checked([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
                     str(KERNEL_POC / "userspace" / "lexfsd.c"), "-o", str(lexfsd_elf)])
        run_checked([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
                     str(tmpdir / "hello_btrfs.c"), "-o", str(hello_elf)])
        run_checked([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-pthread",
                     str(tmpdir / "boot1_init.c"), "-o", str(boot1_elf)])
        run_checked([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
                     str(tmpdir / "boot2_init.c"), "-o", str(boot2_elf)])
        run_checked([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
                     str(tmpdir / "pwrloss_btrfs.c"), "-o", str(pwrloss_elf)])

        # =====================================================================
        # GATE 1 (Boot 1): Primary /mnt Btrfs Boot (lexbtrfsd.elf as mod3)
        # =====================================================================
        print("[Btrfs-KVM Gate 1] Boot 1: Primary /mnt Btrfs (mod3 --compress zstd, SMP, SHARE_RO mmap, execve, btrfsctl)...")
        iso1_root = tmpdir / "iso1_root"
        boot1_dir = iso1_root / "boot"
        boot1_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(kernel_elf, boot1_dir / "kernel.elf")
        shutil.copy2(lexbtrfsd_elf, boot1_dir / "lexbtrfsd.elf")
        shutil.copy2(boot1_elf, boot1_dir / "btrfs_boot1_init.elf")

        with tarfile.open(boot1_dir / "initrd.tar", "w", format=tarfile.USTAR_FORMAT) as tf:
            add_tar_bytes(tf, "boot/btrfsctl.elf", btrfsctl_elf.read_bytes(), 0o755)
            add_tar_bytes(tf, "boot/hello_btrfs.elf", hello_elf.read_bytes(), 0o755)

        (boot1_dir / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexbtrfsd.elf\n"
            "    module_cmdline: lexfsd --compress zstd\n"
            "    module_path: boot():/boot/btrfs_boot1_init.elf\n"
            "    module_cmdline: btrfs_boot1_init\n"
            "    module_path: boot():/boot/initrd.tar\n"
            "    module_cmdline: initrd\n"
        )
        iso1_path = tmpdir / "btrfs_boot1.iso"
        build_limine_iso(iso1_root, iso1_path)

        boot1_img = tmpdir / "boot1.btrfs"
        create_btrfs_image(boot1_img, "lexbtrfs1", size_mb=128)

        rc1, log1, el1 = run_boot(iso1_path, boot1_img, smp=2, mem_mb=512, timeout=90)
        req1 = [
            "[lexbtrfsd] mounted persistent btrfs filesystem at /mnt",
            "compress=zstd",
            "[boot1] PASS: statfs/fstatfs/btrfsctl BTRFS_SUPER_MAGIC (0x9123683e)",
            "[boot1] PASS: POSIX lifecycle, 768 KiB BULK_WR/RD, fallocate+PUNCH_HOLE, xattrs, fchdir, orphan, flock+fcntl",
            "[boot1] PASS: execve off Zstd Btrfs + SHARE_RO mmap + SIGSEGV RO protection + MAP_SHARED msync + WANT_PIN",
            "[boot1] PASS: btrfsctl subvolumes, Slot-0 CoreLexFsCache (st_dev,st_ino), RO/RW snapshots & reflinks",
            "[boot1] ALL BOOT1 BTRFS CHECKS PASS",
            "[core 0] process exited cleanly with status 0",
        ]
        missing1 = [m for m in req1 if m not in log1]
        if rc1 != 33 or missing1:
            print(log1)
            raise RuntimeError(f"Boot 1 failed (rc={rc1}, missing={missing1})")
        lp1 = check_live_pages(log1, "Boot 1 (/mnt Btrfs)")
        assert_btrfs_check(boot1_img, "Boot 1 post-shutdown")

        restore1_dir = tmpdir / "restore1"
        restore1_dir.mkdir(parents=True, exist_ok=True)
        run_checked(["unshare", "-r", str(BTRFS_BIN), "restore", "-S", "-s", "-m", "-x", str(boot1_img), str(restore1_dir)])
        msync_bytes = (restore1_dir / "mmap_shared_persist.bin").read_bytes()
        if len(msync_bytes) != 8192 or not msync_bytes[:31].startswith(b"PAGE0_MSYNC_PERSISTED_ON_BTRFS!") or not msync_bytes[4096:4127].startswith(b"PAGE1_MSYNC_PERSISTED_ON_BTRFS!"):
            raise RuntimeError("Boot 1 btrfs restore: MAP_SHARED msync bytes mismatch!")
        if (restore1_dir / "@app" / "v1.txt").read_bytes() != b"APP_LIVE_V2_UPDATED":
            raise RuntimeError("Boot 1 btrfs restore: @app/v1.txt mismatch!")
        if (restore1_dir / "@snap_ro" / "v1.txt").read_bytes() != b"APP_V1_PAYLOAD":
            raise RuntimeError("Boot 1 btrfs restore: @snap_ro/v1.txt mismatch!")
        if (restore1_dir / "@snap_rw" / "v1.txt").read_bytes() != b"SNAP_RW_DIVERGED_OK":
            raise RuntimeError("Boot 1 btrfs restore: @snap_rw/v1.txt mismatch!")
        if (restore1_dir / "reflink_whole.bin").read_bytes()[8192:12288] != (b"Z" * 4096):
            raise RuntimeError("Boot 1 btrfs restore: reflink_whole.bin CoW slice mismatch!")
        print(
            f"  PASS Gate 1: Boot 1 /mnt Btrfs ({el1:.2f}s, live_pages={lp1}, "
            f"btrfs check --readonly == 0, btrfs restore -S -s -m -x == 0)"
        )

        # =====================================================================
        # GATE 2 (Boot 2): Side-by-Side ext4 (/mnt) + btrfs (/btrfs) + SIGKILL Self-Heal
        # =====================================================================
        print("[Btrfs-KVM Gate 2] Boot 2: Dual VirtIO-Blk ext4(/mnt)+btrfs(/btrfs), EXDEV & Ring-3 SIGKILL Self-Heal...")
        iso2_root = tmpdir / "iso2_root"
        boot2_dir = iso2_root / "boot"
        boot2_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(kernel_elf, boot2_dir / "kernel.elf")
        shutil.copy2(lexfsd_elf, boot2_dir / "lexfsd.elf")
        shutil.copy2(boot2_elf, boot2_dir / "btrfs_boot2_init.elf")

        with tarfile.open(boot2_dir / "initrd.tar", "w", format=tarfile.USTAR_FORMAT) as tf:
            add_tar_bytes(tf, "boot/lexbtrfsd.elf", lexbtrfsd_elf.read_bytes(), 0o755)
            add_tar_bytes(tf, "boot/btrfsctl.elf", btrfsctl_elf.read_bytes(), 0o755)

        (boot2_dir / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexfsd.elf\n"
            "    module_cmdline: lexfsd --mount /mnt /dev/vda\n"
            "    module_path: boot():/boot/btrfs_boot2_init.elf\n"
            "    module_cmdline: btrfs_boot2_init\n"
            "    module_path: boot():/boot/initrd.tar\n"
            "    module_cmdline: initrd\n"
        )
        iso2_path = tmpdir / "btrfs_boot2.iso"
        build_limine_iso(iso2_root, iso2_path)

        vda_ext4 = tmpdir / "boot2_vda.ext4"
        vda_ext4.write_bytes(b"\0" * (32 * 1024 * 1024))
        run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lexvda", str(vda_ext4)])
        vdb_btrfs = tmpdir / "boot2_vdb.btrfs"
        create_btrfs_image(vdb_btrfs, "lexvdb", size_mb=128)

        rc2, log2, el2 = run_boot(iso2_path, vda_ext4, vdb_img=vdb_btrfs, smp=2, mem_mb=512, timeout=90)
        req2 = [
            "[lexfsd] mounted persistent ext4 filesystem at /mnt",
            "[lexbtrfsd] mounted persistent btrfs filesystem at /btrfs",
            "[lexbtrfsd] purged 1 orphan inode(s) from prior unclean shutdown",
            "[boot2] PASS: dual ext4(/mnt)+btrfs(/btrfs) & cross-mount EXDEV verified; injecting SIGKILL into lexbtrfsd",
            "[boot2] PASS: Ring-3 SIGKILL recovery + startup orphan purge + clean SIGTERM unmount",
            "[boot2] ALL BOOT2 DUAL-MOUNT & SELF-HEAL CHECKS PASS",
            "[core 0] process exited cleanly with status 0",
        ]
        missing2 = [m for m in req2 if m not in log2]
        if rc2 != 33 or missing2:
            print(log2)
            raise RuntimeError(f"Boot 2 failed (rc={rc2}, missing={missing2})")
        # Dual VirtIO-Blk (/dev/vda + /dev/vdb) permanently holds 22 + 2 (blkQueueB virtq) = 24 baseline frames
        lp2 = check_live_pages(log2, "Boot 2 (ext4+btrfs & SIGKILL heal)", expected=24)
        run_checked(["e2fsck", "-fn", str(vda_ext4)])
        assert_btrfs_check(vdb_btrfs, "Boot 2 /dev/vdb post-heal")
        print(
            f"  PASS Gate 2: Dual ext4+btrfs & Ring-3 SIGKILL self-heal ({el2:.2f}s, "
            f"live_pages={lp2}, e2fsck -fn == 0, btrfs check --readonly == 0)"
        )

        # =====================================================================
        # GATE 3 (Boots 3..6): Hard Power-Loss QEMU SIGKILL x 3 Rounds + Final Boot
        # =====================================================================
        rng = random.Random(20261230)
        k1 = rng.randint(6, 12)
        k2 = rng.randint(k1 + 6, k1 + 12)
        k3 = rng.randint(k2 + 6, k2 + 12)
        targets = [k1, k2, k3]
        print(f"[Btrfs-KVM Gate 3] Hard Power-Loss QEMU SIGKILL Durability (targets={targets} -> final 45)...")

        iso3_root = tmpdir / "iso3_root"
        boot3_dir = iso3_root / "boot"
        boot3_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(kernel_elf, boot3_dir / "kernel.elf")
        shutil.copy2(lexbtrfsd_elf, boot3_dir / "lexbtrfsd.elf")
        shutil.copy2(pwrloss_elf, boot3_dir / "btrfs_pwrloss_init.elf")

        (boot3_dir / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexbtrfsd.elf\n"
            "    module_cmdline: lexfsd --compress zstd\n"
            "    module_path: boot():/boot/btrfs_pwrloss_init.elf\n"
            "    module_cmdline: btrfs_pwrloss_init\n"
        )
        iso3_path = tmpdir / "btrfs_pwrloss.iso"
        build_limine_iso(iso3_root, iso3_path)

        pwr_img = tmpdir / "pwrloss.btrfs"
        create_btrfs_image(pwr_img, "lexpwr", size_mb=128)

        expect_min = 0
        for ridx, target_k in enumerate(targets, start=1):
            ver_k, killed_k, _rlog = run_until_commit_then_sigkill(
                iso3_path, pwr_img, expect_min, target_k, ridx
            )
            # Mandatory on-disk consistency check IMMEDIATELY after raw QEMU SIGKILL!
            assert_btrfs_check(pwr_img, f"Power-loss round {ridx} post-SIGKILL at COMMIT {killed_k}")
            print(
                f"  -> Round {ridx}/3: verified 1..{ver_k}, SIGKILLed QEMU at COMMIT {killed_k}, "
                f"raw post-SIGKILL `btrfs check --readonly` == 0"
            )
            expect_min = killed_k

        rc_fin, log_fin, el_fin = run_boot(iso3_path, pwr_img, smp=2, mem_mb=512, timeout=120)
        if "[btrfs-pwrloss] CORRUPT" in log_fin or "[btrfs-pwrloss] GAP" in log_fin or "[btrfs-pwrloss] FAIL" in log_fin:
            print(log_fin)
            raise RuntimeError("Final power-loss boot reported durability failure")
        m_ver = re.search(r"\[btrfs-pwrloss\] VERIFIED_CONTIG=(\d+)", log_fin)
        if not m_ver or int(m_ver.group(1)) < expect_min:
            print(log_fin)
            raise RuntimeError(f"Final power-loss boot lost records (expected >= {expect_min})")
        if rc_fin != 33 or "[btrfs-pwrloss] ALL_DONE 45" not in log_fin or "[core 0] process exited cleanly with status 0" not in log_fin:
            print(log_fin)
            raise RuntimeError(f"Final power-loss boot did not exit cleanly (rc={rc_fin})")
        lp_fin = check_live_pages(log_fin, "Final power-loss boot")
        assert_btrfs_check(pwr_img, "Final power-loss clean shutdown")
        print(
            f"  PASS Gate 3: 3x QEMU SIGKILL power-loss durability + final boot "
            f"(verified>={expect_min} -> 45, {el_fin:.2f}s, live_pages={lp_fin}, btrfs check --readonly == 0)"
        )

        total_el = time.monotonic() - t_suite
        print(
            f"PASS: Phase 4 Pure-Lexell Ring-3 lexbtrfsd + btrfsctl Live KVM & Power-Loss Suite "
            f"({total_el:.2f}s total, 0 leaked Ring-0 frames [lp1={lp1}, lp2={lp2}/2-blk, lp_fin={lp_fin}], all btrfs check --readonly == 0)"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
