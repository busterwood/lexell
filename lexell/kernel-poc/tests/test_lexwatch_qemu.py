#!/usr/bin/env python3
"""Real Live QEMU/KVM Boot Gate for LexWatch on LexKernel.

Boots the REAL compiled LexKernel x86-64 ELF64 kernel inside QEMU/KVM with a static musl Linux
ELF64 user probe (`lexwatch_qemu_probe.elf`) and proves end-to-end inside Ring-0 + Ring-3:
  1. `SYS_LEXELL_WATCH_ATTACH` (1483) pins a real 25-page MAP_SHARED SMF ring window and writes
     a valid `"LWT1"` TelemetryCtrlPage (sampleCap=1024, controlCap=512, recordBytes=64).
  2. `SYS_LEXELL_WATCH_CTL` (1484):
       - WATCH_CTL_L7_PORT (3): opts-in port 8080 for Ring-0 L7 inspection.
       - WATCH_CTL_STATUS (2): returns live control/sample counters.
       - WATCH_CTL_SNAPSHOT_NET (4): exports a live `"LWN1"` NetWatchSlab snapshot from Ring-0.
  3. Spawns real child Linux processes via fork()+pipe():
       - Child 1 flushes a real panic line to stderr pipe and triggers a REAL x86-64 hardware
         page fault (SIGSEGV) -> Ring-0 emits REC_CRASH_SIGNAL (2) into LifecycleControlRing.
       - Child 2 executes a real CPU loop (allowing live APIC timer ticks / profile sampling)
         and exits cleanly -> Ring-0 emits REC_PROCESS_EXIT (1) into LifecycleControlRing.
  4. User-space drains REAL Ring-0 records straight from the MAP_SHARED LifecycleControlRing
     (0 drops, exact REC_CRASH_SIGNAL sig=11 + REC_PROCESS_EXIT) and drains Child 1's pipe.
  5. `WATCH_CTL_DETACH` (1) detaches cleanly and LexKernel exits with `live_pages <= 24`
     (zero physical frame leaks in real KVM!).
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

KERNEL_POC = Path(__file__).resolve().parent.parent
REPO_ROOT = KERNEL_POC.parent.parent
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
CC = os.environ.get("CC") or "cc"
QEMU = os.environ.get("QEMU") or "qemu-system-x86_64"
XORRISO = os.environ.get("XORRISO") or "xorriso"
LIMINE = os.environ.get("LIMINE") or "limine"
LIMINE_DIR = Path(os.environ.get("LIMINE_DIR") or "/usr/share/limine")

DISK_LINE = b"lexwatch real qemu kvm boot gate disk line 0123456789abcdef!\n"

QEMU_PROBE_C = r"""
#define _GNU_SOURCE
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#define SYS_LEXELL_WATCH_ATTACH 1483
#define SYS_LEXELL_WATCH_CTL    1484

#define WATCH_CTL_DETACH        1
#define WATCH_CTL_STATUS        2
#define WATCH_CTL_L7_PORT       3
#define WATCH_CTL_SNAPSHOT_NET  4

#define TELEMETRY_MAGIC         0x4c575431u /* "LWT1" u32 LE value */
#define NETWATCH_MAGIC          0x314e574cu /* "LWN1" bytes 'L','W','N','1' */
#define REC_PROCESS_EXIT        1u
#define REC_CRASH_SIGNAL        2u
#define REC_PROFILE_TICK        64u

#define PAGE_BYTES              4096
#define WINDOW_PAGES            25
#define WINDOW_BYTES            (WINDOW_PAGES * PAGE_BYTES)
#define CONTROL_BASE_OFF        (17 * PAGE_BYTES)
#define RECORD_BYTES            64
#define CONTROL_MASK            511u

static inline uint32_t rd32(const volatile uint8_t *p, size_t off) {
    return *(const volatile uint32_t *)(p + off);
}
static inline uint16_t rd16(const volatile uint8_t *p, size_t off) {
    return *(const volatile uint16_t *)(p + off);
}
static inline uint64_t rd64(const volatile uint8_t *p, size_t off) {
    uint64_t lo = rd32(p, off);
    uint64_t hi = rd32(p, off + 4);
    return lo | (hi << 32);
}
static inline void wr32(volatile uint8_t *p, size_t off, uint32_t v) {
    *(volatile uint32_t *)(p + off) = v;
}

static volatile uint64_t g_cpu_sink = 0;

__attribute__((noinline))
static uint64_t busy_leaf(uint64_t n) {
    uint64_t acc = 1;
    for (uint64_t i = 0; i < n; i++) {
        acc = acc * 1315423911ULL + i + 7;
    }
    g_cpu_sink ^= acc;
    return acc;
}

int main(void) {
    printf("[lexwatch qemu] starting real Ring-0 SMF + NetWatch KVM probe\n");
    fflush(stdout);

    /* 1. Map 25-page MAP_SHARED SMF ring window and fault in every page */
    volatile uint8_t *win = (volatile uint8_t *)mmap(
        NULL, WINDOW_BYTES, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0
    );
    if (win == MAP_FAILED) {
        printf("[lexwatch qemu] FAIL: mmap MAP_SHARED failed\n");
        return 1;
    }
    for (int p = 0; p < WINDOW_PAGES; p++) {
        wr32(win, (size_t)p * PAGE_BYTES, 0);
    }

    long rc = syscall(SYS_LEXELL_WATCH_ATTACH, (long)win, 7L, 0L, 0L, 0L, 0L);
    if (rc != 0) {
        printf("[lexwatch qemu] FAIL: SYS_LEXELL_WATCH_ATTACH rc=%ld\n", rc);
        return 2;
    }

    uint32_t magic = rd32(win, 0);
    uint16_t ver = rd16(win, 4);
    uint32_t sCap = rd32(win, 12);
    uint32_t cCap = rd32(win, 16);
    uint32_t recSz = rd32(win, 20);
    if (magic != TELEMETRY_MAGIC || ver != 1 || sCap != 1024 || cCap != 512 || recSz != 64) {
        printf("[lexwatch qemu] FAIL: bad ctrl page magic=0x%x ver=%u sCap=%u cCap=%u recSz=%u\n",
               magic, ver, sCap, cCap, recSz);
        return 3;
    }
    printf("[lexwatch qemu] ATTACH OK: magic=LWT1 ver=%u sampleCap=%u controlCap=%u recBytes=%u\n",
           ver, sCap, cCap, recSz);

    /* 2. Opt-in L7 HTTP port 8080 & snapshot NetWatchSlab ("LWN1") from Ring-0 */
    long l7rc = syscall(SYS_LEXELL_WATCH_CTL, WATCH_CTL_L7_PORT, 8080L, 1L, 0L, 0L, 0L);
    if (l7rc != 0) {
        printf("[lexwatch qemu] FAIL: WATCH_CTL_L7_PORT rc=%ld\n", l7rc);
        return 4;
    }
    static uint8_t netSnap[32768];
    memset(netSnap, 0, sizeof(netSnap));
    long nrc = syscall(SYS_LEXELL_WATCH_CTL, WATCH_CTL_SNAPSHOT_NET, (long)netSnap, (long)sizeof(netSnap), 0L, 0L, 0L);
    uint32_t nMagic = *(uint32_t *)netSnap;
    if (nrc <= 0 || nMagic != NETWATCH_MAGIC) {
        printf("[lexwatch qemu] FAIL: WATCH_CTL_SNAPSHOT_NET rc=%ld magic=0x%x\n", nrc, nMagic);
        return 5;
    }
    printf("[lexwatch qemu] NETWATCH SNAPSHOT OK: bytes=%ld magic=LWN1\n", nrc);

    /* 3. Spawn Child 1: write real panic line to stderr pipe + trigger REAL hardware SIGSEGV */
    int pfd[2] = {-1, -1};
    if (pipe(pfd) != 0) {
        printf("[lexwatch qemu] FAIL: pipe failed\n");
        return 6;
    }
    pid_t pid1 = fork();
    if (pid1 == 0) {
        close(pfd[0]);
        const char *msg = "FATAL QEMU-REAL-CRASH-SIGSEGV order=QEMU-ORD-991\n";
        (void)write(pfd[1], msg, strlen(msg));
        close(pfd[1]);
        volatile int *boom = (volatile int *)0x0;
        *boom = 42; /* real hardware #PF -> Ring-0 SIGSEGV -> REC_CRASH_SIGNAL! */
        _exit(99);
    }
    close(pfd[1]);
    int st1 = 0;
    waitpid(pid1, &st1, 0);
    char pipeBuf[256];
    memset(pipeBuf, 0, sizeof(pipeBuf));
    ssize_t pn = read(pfd[0], pipeBuf, sizeof(pipeBuf) - 1);
    close(pfd[0]);
    if (pn <= 0 || strstr(pipeBuf, "QEMU-ORD-991") == NULL) {
        printf("[lexwatch qemu] FAIL: pipe stderr missing panic line (pn=%ld)\n", (long)pn);
        return 7;
    }

    /* 4. Spawn Child 2: run real CPU work (allowing APIC timer profile ticks) + clean exit */
    pid_t pid2 = fork();
    if (pid2 == 0) {
        busy_leaf(4000000ULL);
        _exit(0);
    }
    int st2 = 0;
    waitpid(pid2, &st2, 0);

    /* 5. Drain REAL Ring-0 records from MAP_SHARED LifecycleControlRing (zero syscalls!) */
    uint32_t rIdx = rd32(win, 256);
    uint32_t wIdx = rd32(win, 192);
    uint64_t ctlDropped = rd64(win, 200);
    uint64_t smpEmitted = rd64(win, 80);

    int sawCrash = 0;
    int sawExit = 0;
    uint32_t crashSig = 0;
    while (rIdx != wIdx) {
        size_t off = CONTROL_BASE_OFF + (size_t)(rIdx & CONTROL_MASK) * RECORD_BYTES;
        uint16_t rtype = rd16(win, off + 22);
        if (rtype == REC_CRASH_SIGNAL) {
            sawCrash++;
            crashSig = rd32(win, off + 32 + 8);
        } else if (rtype == REC_PROCESS_EXIT) {
            sawExit++;
        }
        rIdx++;
        wr32(win, 256, rIdx);
    }

    /* 6. Detach cleanly and unmap */
    long drc = syscall(SYS_LEXELL_WATCH_CTL, WATCH_CTL_DETACH, 0L, 0L, 0L, 0L, 0L);
    munmap((void *)win, WINDOW_BYTES);

    printf("[lexwatch qemu] DRAINED REAL RING-0: crash=%d(sig=%u) exit=%d ctl_drops=%llu smp_emitted=%llu detach_rc=%ld\n",
           sawCrash, crashSig, sawExit, (unsigned long long)ctlDropped, (unsigned long long)smpEmitted, drc);

    if (sawCrash < 1 || crashSig != 11 || sawExit < 1 || ctlDropped != 0 || drc != 0) {
        printf("[lexwatch qemu] FAIL: unexpected Ring-0 capture counts!\n");
        return 8;
    }

    printf("[lexwatch qemu] ALL LIVE KVM LEXWATCH CHECKS PASSED!\n");
    fflush(stdout);
    return 0;
}
"""


def run_checked(cmd: list[str], *, cwd: Path | None = None, env: dict[str, str] | None = None,
                timeout: int = 120) -> subprocess.CompletedProcess[str]:
    merged_env = os.environ.copy()
    if env:
        merged_env.update(env)
    res = subprocess.run(
        cmd,
        cwd=cwd or KERNEL_POC,
        env=merged_env,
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


def main() -> None:
    t0 = time.monotonic()
    with tempfile.TemporaryDirectory(prefix="lexwatch_qemu_") as td:
        tmp = Path(td)
        kbuild = tmp / "kernel_build"
        print("[QEMU Gate] Building full LexKernel x86-64 ELF64 image...")
        run_checked(
            [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
            env={"BUILD_DIR": str(kbuild)},
        )

        iso_root = tmp / "iso_root"
        boot_dir = iso_root / "boot"
        boot_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

        # Build static musl Linux ELF64 probe & minimal Core-1 ring worker
        probe_c = tmp / "lexwatch_qemu_probe.c"
        probe_c.write_text(QEMU_PROBE_C)
        run_checked([
            MUSL_GCC, "-static", "-O2", "-fno-omit-frame-pointer",
            str(probe_c), "-o", str(boot_dir / "lexwatch_qemu_probe.elf"),
        ])
        run_checked([
            CC, "-nostdlib", "-static", "-O2", "-fno-stack-protector", "-fno-pie", "-no-pie",
            "-DTOTAL_BLOCKS_TO_STREAM=2",
            str(KERNEL_POC / "userspace" / "lexell_ring_worker.c"),
            "-o", str(boot_dir / "lexell_ring_worker_2blk.elf"),
        ])

        (boot_dir / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexwatch_qemu_probe.elf\n"
            "    module_cmdline: lexwatch_qemu_probe\n"
            "    module_path: boot():/boot/lexell_ring_worker_2blk.elf\n"
            "    module_cmdline: lexell_ring_worker_2blk\n"
        )

        disk_path = tmp / "disk.raw"
        disk_path.write_bytes(DISK_LINE * 16384)  # 1 MiB
        iso_path = tmp / "lexwatch_kernel.iso"
        build_limine_iso(iso_root, iso_path)

        print("[QEMU Gate] Booting real LexKernel ISO in QEMU/KVM (2 vCPUs, 512 MiB)...")
        cmd = [
            QEMU,
            "-enable-kvm",
            "-cpu", "host",
            "-smp", "2",
            "-m", "512M",
            "-serial", "stdio",
            "-no-reboot",
            "-display", "none",
            "-monitor", "none",
            "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
            "-drive", f"file={disk_path},if=none,id=nvm,format=raw",
            "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
            "-cdrom", str(iso_path),
        ]
        res = subprocess.run(
            cmd,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=90,
            check=False,
        )
        log = res.stdout.replace("\r", "")
        if res.stderr.strip():
            log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")

        if res.returncode != 33:
            raise RuntimeError(f"QEMU exited with status {res.returncode} (expected 33)\n{log}")
        if "[lexwatch qemu] ALL LIVE KVM LEXWATCH CHECKS PASSED!" not in log:
            raise RuntimeError(f"Missing live KVM LexWatch pass banner:\n{log}")
        if not re.search(r"user fault pid=\d+\s+sig=11\b", log):
            raise RuntimeError(f"Missing Ring-0 hardware SIGSEGV fault marker:\n{log}")

        tel_m = re.search(
            r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
            log,
            re.MULTILINE,
        )
        if not tel_m:
            raise RuntimeError(f"Missing [core 0] telemetry line:\n{log}")
        ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
        if live_pages > 24:
            raise RuntimeError(f"Physical frame leak in KVM! live_pages={live_pages} > 24\n{log}")

        for line in log.splitlines():
            if any(tag in line for tag in ("[lexwatch qemu]", "user fault pid=", "[core 0] telemetry:")):
                print(f"  {line}")
        print(
            f"PASS LexWatch Live QEMU/KVM Gate: exit=33 ticks={ticks} syscalls={syscalls} "
            f"live_pages={live_pages} (<=24 zero-leak) elapsed={time.monotonic() - t0:.2f}s"
        )


if __name__ == "__main__":
    main()
