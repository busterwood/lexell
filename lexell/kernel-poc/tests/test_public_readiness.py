#!/usr/bin/env python3
"""Milestone 1B Gate: Writable MAP_SHARED file mmap writeback & real SYS_MSYNC on ext4/LexFS."""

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
        raise RuntimeError(f"{label}: expected live_pages == 22, got {live_pages}\n{log}")
    return live_pages


CACHE_RECLAIM_TEST_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysinfo.h>
#include <unistd.h>

#define NUM_FILES   20
#define FILE_SIZE   (2 * 1024 * 1024)
#define CHUNK_SIZE  (64 * 1024)

static uint8_t g_buf[CHUNK_SIZE];

static void fill_chunk(uint8_t *dst, int file_id, int pass, size_t off) {
    uint32_t seed = (uint32_t)(file_id * 131 + pass * 977 + (int)(off >> 12) * 31);
    for (size_t i = 0; i < CHUNK_SIZE; i++) {
        dst[i] = (uint8_t)((seed + i * 17U) & 0xFFU);
    }
}

static int verify_file(int file_id, int pass) {
    char path[64];
    snprintf(path, sizeof(path), "/mnt/cr_%02d.bin", file_id);
    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        printf("[cache_reclaim] FAIL open read %s errno=%d\n", path, errno);
        return -1;
    }
    for (size_t off = 0; off < FILE_SIZE; off += CHUNK_SIZE) {
        size_t got = 0;
        while (got < CHUNK_SIZE) {
            ssize_t n = read(fd, g_buf + got, CHUNK_SIZE - got);
            if (n <= 0) {
                printf("[cache_reclaim] FAIL read %s off=%zu errno=%d\n", path, off + got, errno);
                close(fd);
                return -1;
            }
            got += (size_t)n;
        }
        uint32_t seed = (uint32_t)(file_id * 131 + pass * 977 + (int)(off >> 12) * 31);
        for (size_t i = 0; i < CHUNK_SIZE; i++) {
            uint8_t want = (uint8_t)((seed + i * 17U) & 0xFFU);
            if (g_buf[i] != want) {
                printf("[cache_reclaim] FAIL mismatch %s off=%zu got=%u want=%u\n",
                       path, off + i, g_buf[i], want);
                close(fd);
                return -1;
            }
        }
    }
    close(fd);
    return 0;
}

static int write_file(int file_id, int pass) {
    char path[64];
    snprintf(path, sizeof(path), "/mnt/cr_%02d.bin", file_id);
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) {
        printf("[cache_reclaim] FAIL open write %s errno=%d\n", path, errno);
        return -1;
    }
    for (size_t off = 0; off < FILE_SIZE; off += CHUNK_SIZE) {
        fill_chunk(g_buf, file_id, pass, off);
        size_t put = 0;
        while (put < CHUNK_SIZE) {
            ssize_t n = write(fd, g_buf + put, CHUNK_SIZE - put);
            if (n <= 0) {
                printf("[cache_reclaim] FAIL write %s off=%zu errno=%d\n", path, off + put, errno);
                close(fd);
                return -1;
            }
            put += (size_t)n;
        }
    }
    if ((file_id & 3) == 3) {
        if (fsync(fd) != 0) {
            printf("[cache_reclaim] FAIL fsync %s errno=%d\n", path, errno);
            close(fd);
            return -1;
        }
    }
    close(fd);
    return 0;
}

int main(void) {
    struct sysinfo si0, si1;
    memset(&si0, 0, sizeof(si0));
    memset(&si1, 0, sizeof(si1));
    (void)sysinfo(&si0);

    for (int i = 0; i < NUM_FILES; i++) {
        if (write_file(i, 1) != 0) return 1;
    }
    sync();
    for (int i = 0; i < NUM_FILES; i++) {
        if (verify_file(i, 1) != 0) return 2;
    }
    /* Overwrite first half with pass=2 to force dirty-write + clean-evict churn */
    for (int i = 0; i < NUM_FILES / 2; i++) {
        if (write_file(i, 2) != 0) return 3;
    }
    sync();
    for (int i = 0; i < NUM_FILES; i++) {
        int pass = (i < NUM_FILES / 2) ? 2 : 1;
        if (verify_file(i, pass) != 0) return 4;
    }
    (void)sysinfo(&si1);
    printf("[cache_reclaim] PASS: %d files x 2MB (40MB unique + 20MB overwrite) free_before=%lluMB free_after=%lluMB total=%lluMB\n",
           NUM_FILES,
           (unsigned long long)(si0.freeram / (1024ULL * 1024ULL)),
           (unsigned long long)(si1.freeram / (1024ULL * 1024ULL)),
           (unsigned long long)(si1.totalram / (1024ULL * 1024ULL)));
    fflush(stdout);
    return 0;
}
"""

OOM_GATE_TEST_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#define SYS_LEXELL_SET_ENCLAVE 1452
#define QOS_LATENCY_SLA 1
#define QOS_BATCH_BG    3

static int set_qos(int qos) {
    return (int)syscall(SYS_LEXELL_SET_ENCLAVE, (long)qos, 0L, 0L);
}

int main(void) {
    int p2s[2], s2p[2];
    if (pipe(p2s) != 0 || pipe(s2p) != 0) {
        printf("[oom_gate] FAIL pipe errno=%d\n", errno);
        return 1;
    }

    /* Protect parent as QOS_LATENCY_SLA so hog (QOS_BATCH_BG) is strictly lowest priority */
    if (set_qos(QOS_LATENCY_SLA) != 0) {
        printf("[oom_gate] WARN parent set_qos(1) errno=%d (falling back to interactive)\n", errno);
    }

    /* Spawn protected sentinel child */
    pid_t sent_pid = fork();
    if (sent_pid < 0) {
        printf("[oom_gate] FAIL fork sentinel errno=%d\n", errno);
        return 2;
    }
    if (sent_pid == 0) {
        close(p2s[1]);
        close(s2p[0]);
        (void)set_qos(QOS_LATENCY_SLA);
        size_t ssz = 1024 * 1024;
        uint8_t *buf = (uint8_t *)mmap(NULL, ssz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (buf == MAP_FAILED) _exit(10);
        for (size_t i = 0; i < ssz; i += 4096) buf[i] = 0xA5;
        char ready = 'R';
        if (write(s2p[1], &ready, 1) != 1) _exit(11);
        char go = 0;
        if (read(p2s[0], &go, 1) != 1 || go != 'G') _exit(12);
        for (size_t i = 0; i < ssz; i += 4096) {
            if (buf[i] != 0xA5) _exit(13);
        }
        /* Confirm sentinel can allocate and touch fresh memory after hog is killed */
        size_t esz = 2 * 1024 * 1024;
        uint8_t *extra = (uint8_t *)mmap(NULL, esz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (extra == MAP_FAILED) _exit(14);
        for (size_t i = 0; i < esz; i += 4096) extra[i] = 0x5A;
        const char ok[] = "OK";
        if (write(s2p[1], ok, 2) != 2) _exit(15);
        munmap(extra, esz);
        munmap(buf, ssz);
        _exit(0);
    }

    close(p2s[0]);
    close(s2p[1]);
    char ready = 0;
    if (read(s2p[0], &ready, 1) != 1 || ready != 'R') {
        printf("[oom_gate] FAIL sentinel did not signal ready\n");
        return 3;
    }

    /* Spawn QOS_BATCH_BG memory hog that exhausts physical RAM */
    pid_t hog_pid = fork();
    if (hog_pid < 0) {
        printf("[oom_gate] FAIL fork hog errno=%d\n", errno);
        return 4;
    }
    if (hog_pid == 0) {
        close(p2s[1]);
        close(s2p[0]);
        if (set_qos(QOS_BATCH_BG) != 0) _exit(20);
        for (int round = 0; round < 64; round++) {
            size_t chunk = 4 * 1024 * 1024;
            uint8_t *p = (uint8_t *)mmap(NULL, chunk, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
            if (p == MAP_FAILED) _exit(21);
            for (size_t off = 0; off < chunk; off += 4096) {
                p[off] = (uint8_t)((round ^ (off >> 12)) & 0xFF);
            }
        }
        _exit(22); /* Should never finish on -m 96M */
    }

    int hst = 0;
    pid_t wp = waitpid(hog_pid, &hst, 0);
    if (wp != hog_pid || !WIFSIGNALED(hst) || WTERMSIG(hst) != 9) {
        printf("[oom_gate] FAIL hog status wp=%d raw=0x%x signaled=%d sig=%d exited=%d code=%d\n",
               (int)wp, hst, WIFSIGNALED(hst), WTERMSIG(hst), WIFEXITED(hst), WEXITSTATUS(hst));
        return 5;
    }
    printf("[oom_gate] PASS: QOS_BATCH_BG hog pid=%d terminated with SIGKILL(9)\n", (int)hog_pid);
    fflush(stdout);

    /* Verify /proc/ffdc recorded TRAP_OOM (15) / where=oom_kill */
    int ffd = open("/proc/ffdc", O_RDONLY);
    if (ffd < 0) {
        printf("[oom_gate] FAIL open /proc/ffdc errno=%d\n", errno);
        return 6;
    }
    char fbuf[4096];
    ssize_t fn = read(ffd, fbuf, sizeof(fbuf) - 1);
    close(ffd);
    if (fn <= 0) {
        printf("[oom_gate] FAIL read /proc/ffdc fn=%zd errno=%d\n", fn, errno);
        return 7;
    }
    fbuf[fn] = '\0';
    printf("[oom_gate] ffdc:\n%s", fbuf);
    if (!strstr(fbuf, "trap=15") || !strstr(fbuf, "where=oom_kill")) {
        printf("[oom_gate] FAIL missing trap=15 / where=oom_kill in /proc/ffdc\n");
        return 8;
    }
    printf("[oom_gate] PASS: /proc/ffdc recorded trap=15 where=oom_kill\n");
    fflush(stdout);

    /* Wake sentinel and verify it survived and can allocate fresh memory */
    char go = 'G';
    if (write(p2s[1], &go, 1) != 1) {
        printf("[oom_gate] FAIL wake sentinel\n");
        return 9;
    }
    char okbuf[4] = {0};
    if (read(s2p[0], okbuf, 2) != 2 || strcmp(okbuf, "OK") != 0) {
        printf("[oom_gate] FAIL sentinel reply '%s'\n", okbuf);
        return 10;
    }
    int sst = 0;
    if (waitpid(sent_pid, &sst, 0) != sent_pid || !WIFEXITED(sst) || WEXITSTATUS(sst) != 0) {
        printf("[oom_gate] FAIL sentinel exit raw=0x%x\n", sst);
        return 11;
    }
    printf("[oom_gate] PASS: protected QOS_LATENCY_SLA sentinel survived and allocated cleanly\n");
    printf("[pub_ready] M2B OOM GATE PASS\n");
    fflush(stdout);
    sync();
    return 0;
}
"""


def run_cache_reclaim_gate(tmpdir: Path, kernel_elf: Path, lexfsd_elf: Path) -> None:
    print("[M2A] Compiling cache_reclaim_test and running low-RAM gate (-m 128M, 64MB ext4)...")
    cdir = tmpdir / "m2a_cache_reclaim"
    boot_dir = cdir / "iso_root" / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kernel_elf, boot_dir / "kernel.elf")
    shutil.copy2(lexfsd_elf, boot_dir / "lexfsd.elf")

    c_src = cdir / "cache_reclaim_test.c"
    c_src.write_text(CACHE_RECLAIM_TEST_C)
    run_checked([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", str(c_src), "-o", str(boot_dir / "cache_reclaim_test.elf")])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
        "    module_path: boot():/boot/cache_reclaim_test.elf\n"
        "    module_cmdline: cache_reclaim_test\n"
    )
    ext4_img = cdir / "m2a_ext4.img"
    ext4_img.write_bytes(b"\0" * (64 * 1024 * 1024))
    run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lexm2a", str(ext4_img)])

    iso_path = cdir / "m2a.iso"
    build_limine_iso(cdir / "iso_root", iso_path)

    rc, log, elapsed = run_boot(iso_path, ext4_img, smp=2, mem_mb=128, timeout=90)
    if rc != 33 or "[cache_reclaim] PASS:" not in log or "[core 0] process exited cleanly with status 0" not in log:
        print(log)
        raise RuntimeError(f"M2A cache reclaim gate failed (rc={rc})")
    lp = check_live_pages(log, "M2A Cache Reclaim")
    run_checked(["e2fsck", "-fn", str(ext4_img)])
    line = next(l for l in log.splitlines() if "[cache_reclaim] PASS:" in l)
    print(f"  {line} ({elapsed:.2f}s, live_pages={lp}, e2fsck=0)")


def run_oom_gate(tmpdir: Path, kernel_elf: Path, lexfsd_elf: Path) -> None:
    print("[M2B] Compiling oom_gate_test and running deterministic OOM gate (-m 96M, -smp 1)...")
    odir = tmpdir / "m2b_oom_gate"
    boot_dir = odir / "iso_root" / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kernel_elf, boot_dir / "kernel.elf")
    shutil.copy2(lexfsd_elf, boot_dir / "lexfsd.elf")

    c_src = odir / "oom_gate_test.c"
    c_src.write_text(OOM_GATE_TEST_C)
    run_checked([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", str(c_src), "-o", str(boot_dir / "oom_gate_test.elf")])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
        "    module_path: boot():/boot/oom_gate_test.elf\n"
        "    module_cmdline: oom_gate_test\n"
    )
    ext4_img = odir / "m2b_ext4.img"
    ext4_img.write_bytes(b"\0" * (16 * 1024 * 1024))
    run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lexm2b", str(ext4_img)])

    iso_path = odir / "m2b.iso"
    build_limine_iso(odir / "iso_root", iso_path)

    rc, log, elapsed = run_boot(iso_path, ext4_img, smp=1, mem_mb=96, timeout=60)
    req = [
        "[oom_gate] PASS: QOS_BATCH_BG hog",
        "[oom_gate] PASS: /proc/ffdc recorded trap=15 where=oom_kill",
        "[oom_gate] PASS: protected QOS_LATENCY_SLA sentinel survived and allocated cleanly",
        "[pub_ready] M2B OOM GATE PASS",
        "[core 0] process exited cleanly with status 0",
    ]
    missing = [m for m in req if m not in log]
    if rc != 33 or missing:
        print(log)
        raise RuntimeError(f"M2B OOM gate failed (rc={rc}, missing={missing})")
    lp = check_live_pages(log, "M2B OOM Gate")
    run_checked(["e2fsck", "-fn", str(ext4_img)])
    print(f"  [pub_ready] M2B OOM GATE PASS ({elapsed:.2f}s, live_pages={lp}, e2fsck=0)")


def run_lexkernel_run_gate(tmpdir: Path, kernel_elf: Path, lexfsd_elf: Path) -> None:
    print("[M4B] Compiling dynamic glibc hello binary and running via lexkernel-run...")
    rdir = tmpdir / "m4b_lexkernel_run"
    rdir.mkdir(parents=True, exist_ok=True)
    src = rdir / "dyn_hello.c"
    src.write_text(
        '#include <stdio.h>\n'
        'int main(int argc, char **argv) {\n'
        '    printf("[lexkernel-run] dynamic hello argc=%d arg1=%s\\n", argc, argc > 1 ? argv[1] : "none");\n'
        '    return 0;\n'
        '}\n'
    )
    bin_path = rdir / "dyn_hello"
    gcc = os.environ.get("CC") or "gcc"
    run_checked([gcc, "-O2", str(src), "-o", str(bin_path)])

    cache_dir = rdir / "cache"
    cache_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(lexfsd_elf, cache_dir / "lexfsd.elf")

    t0 = time.monotonic()
    res = run_checked(
        [
            str(KERNEL_POC / "scripts" / "lexkernel-run"),
            "--cpus", "2",
            "--mem", "512M",
            "--timeout", "60",
            "--kernel-elf", str(kernel_elf),
            "--",
            str(bin_path),
            "hello-lexkernel",
        ],
        env={"LEXKERNEL_CACHE_DIR": str(cache_dir)},
    )
    elapsed = time.monotonic() - t0
    expected = "[lexkernel-run] dynamic hello argc=2 arg1=hello-lexkernel"
    if expected not in res.stdout:
        raise RuntimeError(f"M4B lexkernel-run missing output {expected!r}\n--- stdout ---\n{res.stdout}\n--- stderr ---\n{res.stderr}")
    print(f"  {expected} ({elapsed:.2f}s)")


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-m1b-mmap-") as tmp:
        tmpdir = Path(tmp)
        kbuild = tmpdir / "kernel_build"
        print("[M1B] Building kernel.elf (--link-only)...")
        run_checked(
            [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
            env={"BUILD_DIR": str(kbuild), "LEXELLC": str(LXLC)},
        )

        iso_root = tmpdir / "iso_root"
        boot_dir = iso_root / "boot"
        boot_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

        print("[M1B] Compiling lexfsd.c and public_readiness_test.c...")
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
            str(KERNEL_POC / "userspace" / "lexfsd.c"),
            "-o", str(boot_dir / "lexfsd.elf"),
        ])
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
            str(KERNEL_POC / "userspace" / "public_readiness_test.c"),
            "-o", str(boot_dir / "public_readiness_test.elf"),
        ])

        (boot_dir / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexfsd.elf\n"
            "    module_cmdline: lexfsd\n"
            "    module_path: boot():/boot/public_readiness_test.elf\n"
            "    module_cmdline: public_readiness_test\n"
        )

        ext4_img = tmpdir / "m1b_ext4.img"
        ext4_img.write_bytes(b"\0" * (16 * 1024 * 1024))
        run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lexm1b", str(ext4_img)])

        iso_path = tmpdir / "m1b.iso"
        build_limine_iso(iso_root, iso_path)

        print("[M1B] Boot 1: MAP_SHARED writeback, msync, munmap, child _exit, EACCES...")
        rc1, log1, elapsed1 = run_boot(iso_path, ext4_img)
        req1 = [
            "[pub_ready] PASS: msync(MS_SYNC) multi-page + partial munmap split + pread coherence",
            "[pub_ready] PASS: munmap writeback without msync + EOF writeCap preserved (256B)",
            "[pub_ready] PASS: child _exit(0) MAP_SHARED writeback visible to parent",
            "[pub_ready] PASS: writable MAP_SHARED on O_RDONLY rejected with EACCES",
            "[pub_ready] PASS: ARCH_SET_GS/GET_GS/GET_FS + %gs:0 isolation across fork & switches",
            "[pub_ready] BOOT1 PASS",
            "[core 0] process exited cleanly with status 0",
        ]
        missing1 = [m for m in req1 if m not in log1]
        if rc1 != 33 or missing1:
            print(log1)
            raise RuntimeError(f"M1B Boot 1 failed (rc={rc1}, missing={missing1})")
        lp1 = check_live_pages(log1, "M1B Boot 1")

        print("[M1B] Running e2fsck -fn after Boot 1...")
        run_checked(["e2fsck", "-fn", str(ext4_img)])

        print("[M1B] Boot 2: Reboot persistence verification on same ext4 image...")
        rc2, log2, elapsed2 = run_boot(iso_path, ext4_img)
        req2 = [
            "[pub_ready] BOOT2 PERSIST PASS",
            "[core 0] process exited cleanly with status 0",
        ]
        missing2 = [m for m in req2 if m not in log2]
        if rc2 != 33 or missing2:
            print(log2)
            raise RuntimeError(f"M1B Boot 2 failed (rc={rc2}, missing={missing2})")
        lp2 = check_live_pages(log2, "M1B Boot 2")

        print("[M1B] Running e2fsck -fn after Boot 2...")
        run_checked(["e2fsck", "-fn", str(ext4_img)])

        for m in req1[:-1]:
            print(f"  {m}")
        print(f"  [pub_ready] BOOT2 PERSIST PASS")
        print(
            f"PASS: Milestone 1B writable MAP_SHARED & msync "
            f"(boot1={elapsed1:.2f}s live_pages={lp1}, boot2={elapsed2:.2f}s live_pages={lp2}, e2fsck=0)"
        )

        run_cache_reclaim_gate(tmpdir, boot_dir / "kernel.elf", boot_dir / "lexfsd.elf")
        run_oom_gate(tmpdir, boot_dir / "kernel.elf", boot_dir / "lexfsd.elf")
        run_lexkernel_run_gate(tmpdir, boot_dir / "kernel.elf", boot_dir / "lexfsd.elf")
        print("PASS: All public readiness gates (M1B + M2A + M2B + M4B)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
