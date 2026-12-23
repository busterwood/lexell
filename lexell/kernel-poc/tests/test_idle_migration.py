#!/usr/bin/env python3
"""Milestone 8B live multi-core KVM gate: Lock-Free Push-On-Overload Idle-Core Thread Migration.

Boots -smp 4 (Core 0 Service Core, AP1, AP2, AP3) with real ext4 + Ring-3 lexfsd,
piles CPU-bound pthread workers onto one AP core while peer AP cores go idle, and verifies:
  1. /proc/lexkernel reports thread_migrations >= 1.
  2. Migrated thread(s) observe getcpu() changing to a different CPU core mid-execution.
  3. XMM/SSE floating-point registers, %fs TLS (__thread), %gs TLS (ARCH_SET_GS + %gs:0),
     and integer loop accumulators survive migration byte-exact.
  4. All threads join cleanly, live_pages == 22 (0 leaked frames), e2fsck -fn == 0.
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
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

import test_kvm_e2e as e2e  # noqa: E402
import test_languages as tlang  # noqa: E402

IDLE_MIG_TEST_C = r"""
#define _GNU_SOURCE
#include <emmintrin.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#ifndef ARCH_SET_GS
#define ARCH_SET_GS 0x1001
#endif
#ifndef ARCH_GET_GS
#define ARCH_GET_GS 0x1004
#endif

#define N_THREADS 9
#define MAX_CPUS  16

static int cur_cpu(void) {
    unsigned cpu = 0, node = 0;
    if (syscall(SYS_getcpu, &cpu, &node, NULL) != 0) return -1;
    return (int)cpu;
}

static uint64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)ts.tv_nsec / 1000000ULL;
}

static int parse_kv(const char *buf, const char *key, uint64_t *out) {
    const char *p = strstr(buf, key);
    if (!p) return -1;
    p += strlen(key);
    char *end = NULL;
    *out = strtoull(p, &end, 10);
    return (end != p) ? 0 : -1;
}

static uint64_t read_thread_migrations(char *out_buf, size_t out_sz) {
    int fd = open("/proc/lexkernel", O_RDONLY);
    if (fd < 0) return 0;
    ssize_t n = read(fd, out_buf, out_sz - 1);
    close(fd);
    if (n <= 0) return 0;
    out_buf[n] = '\0';
    uint64_t val = 0;
    if (parse_kv(out_buf, "thread_migrations=", &val) != 0) return 0;
    return val;
}

struct gs_slot {
    uint64_t magic;
    uint64_t tid_tag;
    uint64_t pad[6];
} __attribute__((aligned(64)));

static struct gs_slot g_gs_slots[N_THREADS];
static __thread uint64_t tls_fs_tag;

static volatile int g_ready_cnt = 0;
static volatile int g_release = 0;
static volatile int g_victim_cpu = -1;
static volatile int g_cpu_counts[MAX_CPUS];

struct worker_res {
    int id;
    int start_cpu;
    int end_cpu;
    int stayed_heavy;
    int migrated;
    int tls_ok;
    int gs_ok;
    int fpu_ok;
    int int_ok;
    uint64_t iters;
};

static struct worker_res g_res[N_THREADS];

static void *worker_fn(void *arg) {
    int id = (int)(uintptr_t)arg;
    struct worker_res *r = &g_res[id];
    memset(r, 0, sizeof(*r));
    r->id = id;

    int sc = cur_cpu();
    r->start_cpu = sc;
    r->end_cpu = sc;
    if (sc >= 0 && sc < MAX_CPUS) {
        __atomic_fetch_add(&g_cpu_counts[sc], 1, __ATOMIC_RELAXED);
    }

    /* Unique %fs TLS variable */
    uint64_t expected_fs = 0xF5B0000000000000ULL ^ ((uint64_t)(id + 1) * 0x9E3779B97F4A7C15ULL);
    tls_fs_tag = expected_fs;

    /* Unique %gs base + %gs:0 magic */
    uint64_t expected_gs = 0x65B0000000000000ULL ^ ((uint64_t)(id + 1) * 0xBF58476D1CE4E5B9ULL);
    g_gs_slots[id].magic = expected_gs;
    g_gs_slots[id].tid_tag = (uint64_t)(id + 1);
    if (syscall(SYS_arch_prctl, ARCH_SET_GS, (unsigned long)&g_gs_slots[id]) != 0) {
        return NULL;
    }

    __atomic_fetch_add(&g_ready_cnt, 1, __ATOMIC_RELEASE);
    while (__atomic_load_n(&g_release, __ATOMIC_ACQUIRE) == 0) {
        struct timespec ts = {0, 1000000L};
        nanosleep(&ts, NULL);
    }

    int vc = __atomic_load_n(&g_victim_cpu, __ATOMIC_ACQUIRE);
    if (sc != vc) {
        /* Exit immediately so peer AP cores become completely idle. */
        return NULL;
    }

    r->stayed_heavy = 1;
    r->tls_ok = 1;
    r->gs_ok = 1;
    r->fpu_ok = 1;
    r->int_ok = 1;

    /* Keep live SSE/XMM state in registers across preemptions and migration. */
    double fa = 1.25 + (double)id * 0.5;
    double fb = 2.75 + (double)id * 0.25;
    register __m128d xmm_const = _mm_set_pd(fb, fa);
    uint64_t acc = 0x123456789ABCDEF0ULL ^ (uint64_t)id;
    uint64_t expected_acc = acc;

    /* Give peer AP cores a few ms to finish exiting and go idle, then burn ~250 ms. */
    uint64_t t_end = now_ms() + 250;
    uint64_t it = 0;
    while (now_ms() < t_end) {
        /* Tight CPU + SSE + integer step */
        for (int k = 0; k < 2000; k++) {
            __m128d tmp = _mm_add_pd(xmm_const, _mm_set_pd(0.0, 0.0));
            double lo = _mm_cvtsd_f64(tmp);
            double hi = _mm_cvtsd_f64(_mm_unpackhi_pd(tmp, tmp));
            if (lo != fa || hi != fb) {
                r->fpu_ok = 0;
            }
            acc = acc * 6364136223846793005ULL + 1442695040888963407ULL;
            expected_acc = expected_acc * 6364136223846793005ULL + 1442695040888963407ULL;
            if (acc != expected_acc) {
                r->int_ok = 0;
            }
        }
        it++;
        if (tls_fs_tag != expected_fs) {
            r->tls_ok = 0;
        }
        unsigned long got_gs = 0;
        uint64_t gs_magic = 0;
        if (syscall(SYS_arch_prctl, ARCH_GET_GS, (unsigned long)&got_gs) != 0 ||
            got_gs != (unsigned long)&g_gs_slots[id]) {
            r->gs_ok = 0;
        }
        __asm__ volatile("movq %%gs:0, %0" : "=r"(gs_magic));
        if (gs_magic != expected_gs) {
            r->gs_ok = 0;
        }
        int nc = cur_cpu();
        if (nc >= 0 && nc != sc) {
            r->migrated = 1;
            r->end_cpu = nc;
        }
    }
    r->iters = it;
    return NULL;
}

int main(void) {
    pthread_t ths[N_THREADS];
    for (int i = 0; i < N_THREADS; i++) {
        if (pthread_create(&ths[i], NULL, worker_fn, (void *)(uintptr_t)i) != 0) {
            fprintf(stderr, "[idle_mig] FAIL pthread_create %d errno=%d\n", i, errno);
            return 1;
        }
    }

    while (__atomic_load_n(&g_ready_cnt, __ATOMIC_ACQUIRE) < N_THREADS) {
        struct timespec ts = {0, 1000000L};
        nanosleep(&ts, NULL);
    }

    int vc = -1;
    printf("[idle_mig] initial cpu counts:");
    for (int c = 0; c < 4; c++) {
        int cnt = __atomic_load_n(&g_cpu_counts[c], __ATOMIC_RELAXED);
        printf(" c%d=%d", c, cnt);
        if (c >= 1 && cnt >= 2 && vc < 0) {
            vc = c;
        }
    }
    printf(" -> victim_cpu=%d\n", vc);
    if (vc < 1) {
        fprintf(stderr, "[idle_mig] FAIL no AP core received >= 2 threads\n");
        __atomic_store_n(&g_victim_cpu, -1, __ATOMIC_RELEASE);
        __atomic_store_n(&g_release, 1, __ATOMIC_RELEASE);
        for (int i = 0; i < N_THREADS; i++) pthread_join(ths[i], NULL);
        return 2;
    }

    __atomic_store_n(&g_victim_cpu, vc, __ATOMIC_RELEASE);
    __atomic_store_n(&g_release, 1, __ATOMIC_RELEASE);

    for (int i = 0; i < N_THREADS; i++) {
        pthread_join(ths[i], NULL);
    }

    int heavy_cnt = 0;
    int mig_cnt = 0;
    for (int i = 0; i < N_THREADS; i++) {
        if (!g_res[i].stayed_heavy) continue;
        heavy_cnt++;
        printf("[idle_mig] heavy tid_idx=%d start_cpu=%d end_cpu=%d migrated=%d tls=%d gs=%d fpu=%d int=%d iters=%llu\n",
               i, g_res[i].start_cpu, g_res[i].end_cpu, g_res[i].migrated,
               g_res[i].tls_ok, g_res[i].gs_ok, g_res[i].fpu_ok, g_res[i].int_ok,
               (unsigned long long)g_res[i].iters);
        if (!g_res[i].tls_ok || !g_res[i].gs_ok || !g_res[i].fpu_ok || !g_res[i].int_ok) {
            fprintf(stderr, "[idle_mig] FAIL state corruption on tid_idx=%d\n", i);
            return 3;
        }
        if (g_res[i].migrated && g_res[i].end_cpu != g_res[i].start_cpu) {
            mig_cnt++;
        }
    }

    char proc_buf[2048];
    uint64_t k_migs = read_thread_migrations(proc_buf, sizeof(proc_buf));
    printf("[idle_mig] /proc/lexkernel: %s", proc_buf);
    printf("[idle_mig] heavy_cnt=%d observed_migrated=%d kernel_thread_migrations=%llu\n",
           heavy_cnt, mig_cnt, (unsigned long long)k_migs);

    if (k_migs < 1) {
        fprintf(stderr, "[idle_mig] FAIL expected kernel thread_migrations >= 1, got %llu\n",
                (unsigned long long)k_migs);
        return 4;
    }
    if (mig_cnt < 1) {
        fprintf(stderr, "[idle_mig] FAIL no worker observed getcpu() change across migration\n");
        return 5;
    }

    printf("[idle_mig] IDLE_MIGRATION_PASS (migs=%llu observed=%d)\n",
           (unsigned long long)k_migs, mig_cnt);
    return 0;
}
"""


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-idle-mig-") as td:
        tmpdir = Path(td)
        print("Building LexellKernel + lexfsd...")
        kbuild = tlang.build_kernel_and_lexfsd(tmpdir)

        cdir = tmpdir / "idle_mig_4cpu"
        iso_root = cdir / "iso_root"
        boot_dir = iso_root / "boot"
        ext4_root = cdir / "ext4_root"
        boot_dir.mkdir(parents=True, exist_ok=True)
        ext4_root.mkdir(parents=True, exist_ok=True)
        (ext4_root / "ready.txt").write_text("ok\n")

        shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
        shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

        test_c = cdir / "idle_mig.c"
        test_c.write_text(IDLE_MIG_TEST_C)
        test_elf = boot_dir / "idle_mig.elf"
        e2e.run_checked([
            e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
            "-msse2", str(test_c), "-o", str(test_elf),
        ])

        (boot_dir / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/idle_mig.elf\n"
            "    module_cmdline: idle_mig\n"
            "    module_path: boot():/boot/lexfsd.elf\n"
            "    module_cmdline: lexfsd\n"
        )

        ext4_img = cdir / "ext4_idle_mig.img"
        tlang.build_ext4_image_from_dir(ext4_root, ext4_img, size_mb=32, label="idlemig")

        iso_path = cdir / "idle_mig.iso"
        e2e.build_limine_iso(iso_root, iso_path)

        cmd = [
            e2e.QEMU,
            "-enable-kvm",
            "-cpu", "host",
            "-smp", "4",
            "-m", "512M",
            "-serial", "stdio",
            "-no-reboot",
            "-display", "none",
            "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
            "-drive", f"file={ext4_img},if=none,id=nvm,format=raw",
            "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
            "-cdrom", str(iso_path),
        ]

        t0 = time.monotonic()
        res = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
        elapsed = time.monotonic() - t0
        log = res.stdout.replace("\r", "")
        if res.stderr.strip():
            log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")

        for line in log.splitlines():
            if line.startswith("[idle_mig]") or line.startswith("[core 0] telemetry:") or line.startswith("[core 0] process exited"):
                print(f"  {line}")

        if res.returncode != 33:
            raise RuntimeError(f"QEMU exited with {res.returncode} (expected 33)\n{log}")

        if "IDLE_MIGRATION_PASS" not in log:
            raise RuntimeError(f"Missing IDLE_MIGRATION_PASS marker:\n{log}")
        if "[core 0] process exited cleanly with status 0" not in log:
            raise RuntimeError(f"Missing clean process exit:\n{log}")

        tel_m = re.search(
            r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
            log,
            re.MULTILINE,
        )
        if not tel_m:
            raise RuntimeError(f"Missing telemetry line:\n{log}")
        live_pages = int(tel_m.group(5))
        if live_pages != 22:
            raise RuntimeError(f"Frame leak detected: live_pages={live_pages} (expected 22)\n{log}")

        fsck_out = tlang.run_e2fsck(ext4_img, "idle_mig_4cpu")
        print(f"  [idle_mig e2fsck -fn] {fsck_out}")
        print(f"PASS test_idle_migration (-smp 4, live_pages={live_pages}, e2fsck -fn == 0, {elapsed:.2f}s)")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
