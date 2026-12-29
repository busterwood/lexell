#!/usr/bin/env python3
"""Elastic ("Borrowable") Service Core live KVM verification across 2, 4, and 8 vCPUs.

Verifies for every SMP configuration (N = 2, 4, 8) with real ext4 + Ring-3 lexfsd:
  1. QOS_BATCH_BG exclusion: batch threads stay strictly off Core 0 (all land on APs 1..N-1).
  2. Zero-IPI adaptive service-core polling: uncontested Core 0 catches AP FS bursts
     without sleeping/IPI (service_core_poll_hits > 0).
  3. Soft reservation + elastic borrowing: N-1 interactive threads fill AP cores 1..N-1 first
     (service_core_borrows == 0), while saturated workloads cleanly borrow Core 0 for 100%
     N-core utilization (service_core_borrows > 0, all N cores active).
  4. Instant service-core reclaim: while borrowed interactive CPU-hog threads saturate all N
     cores (including Core 0), lexfsd immediately reclaims Core 0 to serve AP ext4 I/O with
     low latency (service_core_reclaims > 0).
  5. Strict invariants: live_pages == 22 and e2fsck -fn == 0 on every config.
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

ELASTIC_TEST_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define SYS_LEXELL_SET_ENCLAVE 1452
#define QOS_LATENCY_SLA        1
#define QOS_INTERACTIVE        2
#define QOS_BATCH_BG           3

struct sc_stats {
    uint64_t cpus;
    uint64_t borrows;
    uint64_t reclaims;
    uint64_t poll_hits;
    uint64_t poll_spins;
    uint64_t poll_misses;
};

static int cur_cpu(void) {
    unsigned cpu = 0, node = 0;
    if (syscall(SYS_getcpu, &cpu, &node, NULL) != 0) return -1;
    return (int)cpu;
}

static uint64_t now_us(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000ULL + (uint64_t)ts.tv_nsec / 1000ULL;
}

static int parse_kv(const char *buf, const char *key, uint64_t *out) {
    const char *p = strstr(buf, key);
    if (!p) return -1;
    p += strlen(key);
    char *end = NULL;
    *out = strtoull(p, &end, 10);
    return (end != p) ? 0 : -1;
}

static int read_sc_stats(struct sc_stats *st) {
    int fd = open("/proc/lexkernel", O_RDONLY);
    if (fd < 0) return -1;
    char buf[1536];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    if (parse_kv(buf, "cpus=", &st->cpus) != 0) return -1;
    if (parse_kv(buf, "service_core_borrows=", &st->borrows) != 0) return -1;
    if (parse_kv(buf, "service_core_reclaims=", &st->reclaims) != 0) return -1;
    if (parse_kv(buf, "service_core_poll_hits=", &st->poll_hits) != 0) return -1;
    if (parse_kv(buf, "service_core_poll_spins=", &st->poll_spins) != 0) return -1;
    if (parse_kv(buf, "service_core_poll_misses=", &st->poll_misses) != 0) return -1;
    return 0;
}

struct barrier_arg {
    int id;
    int cpu;
    volatile int *ready_cnt;
    volatile int *release_flag;
    int spin_busy;
};

static void *barrier_worker(void *p) {
    struct barrier_arg *a = (struct barrier_arg *)p;
    a->cpu = cur_cpu();
    __atomic_fetch_add(a->ready_cnt, 1, __ATOMIC_RELEASE);
    volatile uint64_t acc = 0;
    while (__atomic_load_n(a->release_flag, __ATOMIC_ACQUIRE) == 0) {
        if (a->spin_busy) {
            for (int k = 0; k < 2000; k++) acc += (uint64_t)k;
        } else {
            struct timespec ts = {0, 1000000L}; /* 1 ms */
            nanosleep(&ts, NULL);
        }
    }
    (void)acc;
    return NULL;
}

struct poll_arg {
    int cpu;
    int ok;
};

static void *poll_burst_worker(void *p) {
    struct poll_arg *a = (struct poll_arg *)p;
    a->cpu = cur_cpu();
    a->ok = 0;
    char wbuf[64];
    char rbuf[64];
    for (int i = 0; i < 120; i++) {
        int fd = open("/mnt/poll_burst.dat", O_CREAT | O_RDWR | O_TRUNC, 0644);
        if (fd < 0) return NULL;
        int len = snprintf(wbuf, sizeof(wbuf), "elastic-poll-%04d\n", i);
        if (write(fd, wbuf, (size_t)len) != len) { close(fd); return NULL; }
        if (pread(fd, rbuf, (size_t)len, 0) != len || memcmp(wbuf, rbuf, (size_t)len) != 0) {
            close(fd);
            return NULL;
        }
        close(fd);
        struct stat st;
        if (stat("/mnt/poll_burst.dat", &st) != 0 || st.st_size != len) return NULL;
    }
    a->ok = 1;
    return NULL;
}

struct fs_probe_arg {
    int cpu;
    int ok;
    uint64_t elapsed_us;
};

static void *fs_probe_worker(void *p) {
    struct fs_probe_arg *a = (struct fs_probe_arg *)p;
    syscall(SYS_LEXELL_SET_ENCLAVE, QOS_LATENCY_SLA, 0, 0);
    a->cpu = cur_cpu();
    a->ok = 0;
    uint64_t t0 = now_us();
    char wbuf[64];
    char rbuf[64];
    for (int i = 0; i < 40; i++) {
        int fd = open("/mnt/reclaim_probe.dat", O_CREAT | O_RDWR | O_TRUNC, 0644);
        if (fd < 0) return NULL;
        int len = snprintf(wbuf, sizeof(wbuf), "reclaim-check-%04d\n", i);
        if (write(fd, wbuf, (size_t)len) != len) { close(fd); return NULL; }
        if (pread(fd, rbuf, (size_t)len, 0) != len || memcmp(wbuf, rbuf, (size_t)len) != 0) {
            close(fd);
            return NULL;
        }
        close(fd);
    }
    a->elapsed_us = now_us() - t0;
    a->ok = 1;
    return NULL;
}

static int wait_for_lexfs(void) {
    for (int i = 0; i < 200; i++) {
        struct stat st;
        if (stat("/mnt/ready.txt", &st) == 0) return 0;
        struct timespec ts = {0, 10000000L}; /* 10 ms */
        nanosleep(&ts, NULL);
    }
    return -1;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    if (wait_for_lexfs() != 0) {
        fprintf(stderr, "[elastic_test] FAIL: /mnt/ready.txt did not appear\n");
        return 1;
    }

    struct sc_stats s0;
    if (read_sc_stats(&s0) != 0 || s0.cpus < 2) {
        fprintf(stderr, "[elastic_test] FAIL: bad /proc/lexkernel stats (cpus=%llu)\n",
                (unsigned long long)s0.cpus);
        return 2;
    }
    int ncpus = (int)s0.cpus;
    printf("[elastic_test @ core %d] starting on %d vCPUs (borrows=%llu reclaims=%llu poll_hits=%llu)\n",
           cur_cpu(), ncpus,
           (unsigned long long)s0.borrows,
           (unsigned long long)s0.reclaims,
           (unsigned long long)s0.poll_hits);

    /* ---- Phase 1: QOS_BATCH_BG exclusion from Core 0 ---- */
    struct sc_stats sb_before, sb_after;
    if (read_sc_stats(&sb_before) != 0) return 3;

    pid_t bpid = fork();
    if (bpid < 0) return 4;
    if (bpid == 0) {
        if (syscall(SYS_LEXELL_SET_ENCLAVE, QOS_BATCH_BG, 0, 0) != 0) _exit(10);
        int nbatch = ncpus * 2;
        if (nbatch > 32) nbatch = 32;
        pthread_t ths[32];
        struct barrier_arg args[32];
        volatile int ready_cnt = 0;
        volatile int release_flag = 0;
        for (int i = 0; i < nbatch; i++) {
            args[i].id = i;
            args[i].cpu = -1;
            args[i].ready_cnt = &ready_cnt;
            args[i].release_flag = &release_flag;
            args[i].spin_busy = 0;
            if (pthread_create(&ths[i], NULL, barrier_worker, &args[i]) != 0) _exit(11);
        }
        while (__atomic_load_n(&ready_cnt, __ATOMIC_ACQUIRE) < nbatch) {
            struct timespec ts = {0, 1000000L};
            nanosleep(&ts, NULL);
        }
        __atomic_store_n(&release_flag, 1, __ATOMIC_RELEASE);
        uint32_t mask = 0;
        int on_core0 = 0;
        for (int i = 0; i < nbatch; i++) {
            pthread_join(ths[i], NULL);
            if (args[i].cpu == 0) on_core0++;
            if (args[i].cpu >= 0 && args[i].cpu < 32) mask |= (1u << args[i].cpu);
        }
        uint32_t expected_ap_mask = ((1u << ncpus) - 1u) & ~1u;
        if (on_core0 != 0 || (mask & expected_ap_mask) != expected_ap_mask) {
            fprintf(stderr, "[elastic_test] FAIL phase1 batch: on_core0=%d mask=0x%x expected_ap=0x%x\n",
                    on_core0, mask, expected_ap_mask);
            _exit(12);
        }
        printf("[elastic_test] PASS phase1 QOS_BATCH_BG exclusion: %d batch threads, core0=0, ap_mask=0x%x\n",
               nbatch, mask);
        _exit(0);
    }
    int bst = 0;
    if (waitpid(bpid, &bst, 0) != bpid || !WIFEXITED(bst) || WEXITSTATUS(bst) != 0) {
        fprintf(stderr, "[elastic_test] FAIL phase1 child status=0x%x\n", bst);
        return 5;
    }
    if (read_sc_stats(&sb_after) != 0) return 6;
    if (sb_after.borrows != sb_before.borrows) {
        fprintf(stderr, "[elastic_test] FAIL phase1 borrows incremented for BATCH_BG: %llu -> %llu\n",
                (unsigned long long)sb_before.borrows, (unsigned long long)sb_after.borrows);
        return 7;
    }

    /* ---- Phase 2: Uncontested zero-IPI adaptive service-core polling ---- */
    struct sc_stats sp_before, sp_after;
    if (read_sc_stats(&sp_before) != 0) return 8;

    pthread_t poll_th;
    struct poll_arg pa = { .cpu = -1, .ok = 0 };
    if (pthread_create(&poll_th, NULL, poll_burst_worker, &pa) != 0) return 9;
    pthread_join(poll_th, NULL);
    if (!pa.ok || pa.cpu <= 0) {
        fprintf(stderr, "[elastic_test] FAIL phase2 poll worker ok=%d cpu=%d\n", pa.ok, pa.cpu);
        return 10;
    }
    if (read_sc_stats(&sp_after) != 0) return 11;
    uint64_t poll_hits_delta = sp_after.poll_hits - sp_before.poll_hits;
    if (poll_hits_delta == 0) {
        fprintf(stderr, "[elastic_test] FAIL phase2 expected service_core_poll_hits > 0, got 0\n");
        return 12;
    }
    printf("[elastic_test] PASS phase2 zero-IPI polling: ap_cpu=%d poll_hits_delta=%llu poll_spins_delta=%llu poll_misses_delta=%llu\n",
           pa.cpu,
           (unsigned long long)poll_hits_delta,
           (unsigned long long)(sp_after.poll_spins - sp_before.poll_spins),
           (unsigned long long)(sp_after.poll_misses - sp_before.poll_misses));

    /* ---- Phase 3A: Light interactive load (N-1 threads) stays off Core 0 ---- */
    struct sc_stats sl_before, sl_after;
    if (read_sc_stats(&sl_before) != 0) return 13;
    {
        int nlight = ncpus - 1;
        pthread_t ths[32];
        struct barrier_arg args[32];
        volatile int ready_cnt = 0;
        volatile int release_flag = 0;
        for (int i = 0; i < nlight; i++) {
            args[i].id = i;
            args[i].cpu = -1;
            args[i].ready_cnt = &ready_cnt;
            args[i].release_flag = &release_flag;
            args[i].spin_busy = 0;
            if (pthread_create(&ths[i], NULL, barrier_worker, &args[i]) != 0) return 14;
        }
        while (__atomic_load_n(&ready_cnt, __ATOMIC_ACQUIRE) < nlight) {
            struct timespec ts = {0, 1000000L};
            nanosleep(&ts, NULL);
        }
        __atomic_store_n(&release_flag, 1, __ATOMIC_RELEASE);
        int on_core0 = 0;
        uint32_t mask = 0;
        for (int i = 0; i < nlight; i++) {
            pthread_join(ths[i], NULL);
            if (args[i].cpu == 0) on_core0++;
            if (args[i].cpu >= 0 && args[i].cpu < 32) mask |= (1u << args[i].cpu);
        }
        if (read_sc_stats(&sl_after) != 0) return 15;
        uint32_t expected_ap_mask = ((1u << ncpus) - 1u) & ~1u;
        if (on_core0 != 0 || mask != expected_ap_mask || sl_after.borrows != sl_before.borrows) {
            fprintf(stderr, "[elastic_test] FAIL phase3A light: on_core0=%d mask=0x%x expected=0x%x borrows=%llu->%llu\n",
                    on_core0, mask, expected_ap_mask,
                    (unsigned long long)sl_before.borrows, (unsigned long long)sl_after.borrows);
            return 16;
        }
        printf("[elastic_test] PASS phase3A light interactive (%d threads): core0=0, ap_mask=0x%x, borrows_delta=0\n",
               nlight, mask);
    }

    /* ---- Phase 3B + Phase 4: Saturated borrowing + instant Core-0 reclaim under saturation ---- */
    struct sc_stats ss_before, ss_after;
    if (read_sc_stats(&ss_before) != 0) return 17;
    {
        int nsat = ncpus * 2;
        if (nsat > 32) nsat = 32;
        pthread_t ths[32];
        struct barrier_arg args[32];
        volatile int ready_cnt = 0;
        volatile int release_flag = 0;
        for (int i = 0; i < nsat; i++) {
            args[i].id = i;
            args[i].cpu = -1;
            args[i].ready_cnt = &ready_cnt;
            args[i].release_flag = &release_flag;
            args[i].spin_busy = 1;
            if (pthread_create(&ths[i], NULL, barrier_worker, &args[i]) != 0) return 18;
        }
        while (__atomic_load_n(&ready_cnt, __ATOMIC_ACQUIRE) < nsat) {
            struct timespec ts = {0, 1000000L};
            nanosleep(&ts, NULL);
        }

        /* All N cores (including Core 0!) are now actively saturated by spinning user threads.
         * Launch an FS probe thread that exercises lexfsd on Core 0 under full saturation. */
        pthread_t probe_th;
        struct fs_probe_arg fp = { .cpu = -1, .ok = 0, .elapsed_us = 0 };
        if (pthread_create(&probe_th, NULL, fs_probe_worker, &fp) != 0) return 19;
        pthread_join(probe_th, NULL);

        __atomic_store_n(&release_flag, 1, __ATOMIC_RELEASE);
        uint32_t mask = 0;
        int on_core0 = 0;
        for (int i = 0; i < nsat; i++) {
            pthread_join(ths[i], NULL);
            if (args[i].cpu == 0) on_core0++;
            if (args[i].cpu >= 0 && args[i].cpu < 32) mask |= (1u << args[i].cpu);
        }
        if (read_sc_stats(&ss_after) != 0) return 20;

        uint32_t expected_all_mask = (1u << ncpus) - 1u;
        uint64_t borrows_delta = ss_after.borrows - ss_before.borrows;
        uint64_t reclaims_delta = ss_after.reclaims - ss_before.reclaims;
        uint64_t fs_ms = fp.elapsed_us / 1000ULL;

        if (!fp.ok || on_core0 == 0 || mask != expected_all_mask ||
            borrows_delta == 0 || reclaims_delta == 0 || fs_ms > 500) {
            fprintf(stderr,
                    "[elastic_test] FAIL phase3B/4: ok=%d on_core0=%d mask=0x%x expected=0x%x "
                    "borrows_delta=%llu reclaims_delta=%llu fs_ms=%llu\n",
                    fp.ok, on_core0, mask, expected_all_mask,
                    (unsigned long long)borrows_delta,
                    (unsigned long long)reclaims_delta,
                    (unsigned long long)fs_ms);
            return 21;
        }
        printf("[elastic_test] PASS phase3B/4 saturated borrow+reclaim: "
               "cpus=%d mask=0x%x core0_threads=%d borrows=%llu reclaims=%llu poll_hits=%llu "
               "fs_40ops_under_sat_us=%llu (%llu ms) poll_spins=%llu poll_misses=%llu\n",
               ncpus, mask, on_core0,
               (unsigned long long)ss_after.borrows,
               (unsigned long long)ss_after.reclaims,
               (unsigned long long)ss_after.poll_hits,
               (unsigned long long)fp.elapsed_us,
               (unsigned long long)fs_ms,
               (unsigned long long)ss_after.poll_spins,
               (unsigned long long)ss_after.poll_misses);
    }

    unlink("/mnt/poll_burst.dat");
    unlink("/mnt/reclaim_probe.dat");
    printf("[elastic_test @ core %d] ALL ELASTIC SERVICE CORE CHECKS PASSED (cpus=%d)!\n",
           cur_cpu(), ncpus);
    return 0;
}
"""


def run_elastic_config(tmpdir: Path, kbuild: Path, smp: int) -> dict[str, int]:
    cdir = tmpdir / f"elastic_smp{smp}"
    iso_root = cdir / "iso_root"
    boot_dir = iso_root / "boot"
    ext4_root = cdir / "ext4_root"
    boot_dir.mkdir(parents=True, exist_ok=True)
    ext4_root.mkdir(parents=True, exist_ok=True)
    (ext4_root / "ready.txt").write_text("ok\n")

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    test_c = cdir / "elastic_test.c"
    test_c.write_text(ELASTIC_TEST_C)
    test_elf = boot_dir / "elastic_test.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(test_c), "-o", str(test_elf),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/elastic_test.elf\n"
        "    module_cmdline: elastic_test\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
    )

    ext4_img = cdir / f"ext4_smp{smp}.img"
    tlang.build_ext4_image_from_dir(ext4_root, ext4_img, size_mb=32, label=f"el{smp}")

    iso_path = cdir / f"elastic_smp{smp}.iso"
    e2e.build_limine_iso(iso_root, iso_path)

    cmd = [
        e2e.QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", str(smp),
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

    if res.returncode != 33:
        raise RuntimeError(f"[smp={smp}] QEMU exited with {res.returncode} (expected 33)\n{log}")

    for marker in (
        f"[core 0] LexellKernel booting (shared-nothing, {smp} x 16 KiB stacks, 0 kworkers)",
        "[elastic_test] PASS phase1 QOS_BATCH_BG exclusion:",
        "[elastic_test] PASS phase2 zero-IPI polling:",
        "[elastic_test] PASS phase3A light interactive",
        "[elastic_test] PASS phase3B/4 saturated borrow+reclaim:",
        f"ALL ELASTIC SERVICE CORE CHECKS PASSED (cpus={smp})!",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"[smp={smp}] Missing marker {marker!r}:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"[smp={smp}] Missing telemetry line:\n{log}")
    live_pages = int(tel_m.group(5))
    if live_pages != 22:
        raise RuntimeError(f"[smp={smp}] Frame leak! Expected live_pages == 22, got {live_pages}\n{log}")

    sat_m = re.search(
        r"borrows=(\d+)\s+reclaims=(\d+)\s+poll_hits=(\d+)\s+fs_40ops_under_sat_us=(\d+)",
        log,
    )
    if not sat_m:
        raise RuntimeError(f"[smp={smp}] Missing summary metrics:\n{log}")
    borrows, reclaims, poll_hits, fs_us = (int(x) for x in sat_m.groups())

    fsck_out = tlang.run_e2fsck(ext4_img, f"elastic_smp{smp}")
    for line in log.splitlines():
        if line.startswith("[elastic_test") or line.startswith("[core 0] telemetry:"):
            print(f"  {line}")
    print(f"  [smp={smp} e2fsck -fn] {fsck_out}")
    print(
        f"  PASS Elastic Service Core (smp={smp}): borrows={borrows}, reclaims={reclaims}, "
        f"poll_hits={poll_hits}, fs_40ops_under_sat={fs_us / 1000.0:.2f}ms, "
        f"live_pages={live_pages} (== 22), e2fsck=0, elapsed={elapsed:.2f}s"
    )
    return {
        "smp": smp,
        "borrows": borrows,
        "reclaims": reclaims,
        "poll_hits": poll_hits,
        "fs_40ops_us": fs_us,
        "live_pages": live_pages,
    }


SMT_TEST_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define SYS_LEXELL_SET_ENCLAVE 1452
#define QOS_LATENCY_SLA        1
#define QOS_INTERACTIVE        2
#define QOS_BATCH_BG           3

static int cur_cpu(void) {
    unsigned cpu = 0, node = 0;
    if (syscall(SYS_getcpu, &cpu, &node, NULL) != 0) return -1;
    return (int)cpu;
}

struct topo_entry {
    int core;
    int apic;
    int numa;
    int l3;
    int l2;
    int phys;
    int smt;
};

static int read_proc_cores(struct topo_entry *out, int cap) {
    int fd = open("/proc/cores", O_RDONLY);
    if (fd < 0) return -1;
    char buf[4096];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    int cnt = 0;
    char *line = buf;
    while (line && *line && cnt < cap) {
        char *nl = strchr(line, '\n');
        if (nl) *nl = '\0';
        struct topo_entry e;
        memset(&e, 0, sizeof(e));
        if (sscanf(line, "core=%d apic=%d numa=%d l3=%d l2=%d phys=%d smt=%d",
                   &e.core, &e.apic, &e.numa, &e.l3, &e.l2, &e.phys, &e.smt) == 7) {
            out[cnt++] = e;
        }
        line = nl ? nl + 1 : NULL;
    }
    return cnt;
}

struct bar_arg {
    int cpu;
    volatile int *ready_cnt;
    volatile int *release_flag;
};

static void *bar_worker(void *p) {
    struct bar_arg *a = (struct bar_arg *)p;
    a->cpu = cur_cpu();
    __atomic_fetch_add(a->ready_cnt, 1, __ATOMIC_RELEASE);
    while (__atomic_load_n(a->release_flag, __ATOMIC_ACQUIRE) == 0) {
        struct timespec ts = {0, 1000000L};
        nanosleep(&ts, NULL);
    }
    return NULL;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    for (int i = 0; i < 200; i++) {
        struct stat st;
        if (stat("/mnt/ready.txt", &st) == 0) break;
        struct timespec ts = {0, 10000000L};
        nanosleep(&ts, NULL);
    }

    struct topo_entry topo[16];
    int n = read_proc_cores(topo, 16);
    if (n != 8) {
        fprintf(stderr, "[smt_test] FAIL: expected 8 entries in /proc/cores, got %d\n", n);
        return 1;
    }
    int c0_phys = topo[0].phys;
    int svc_sib = -1;
    int primary_count = 0;
    int sibling_count = 0;
    uint32_t app_primary_mask = 0;
    for (int i = 0; i < n; i++) {
        printf("[smt_test] core=%d apic=%d l3=%d l2=%d phys=%d smt=%d\n",
               topo[i].core, topo[i].apic, topo[i].l3, topo[i].l2, topo[i].phys, topo[i].smt);
        if (topo[i].smt == 0) primary_count++;
        else sibling_count++;
        if (i != 0 && topo[i].phys == c0_phys) svc_sib = i;
        if (i != 0 && topo[i].smt == 0) app_primary_mask |= (1u << i);
    }
    if (primary_count != 4 || sibling_count != 4 || svc_sib < 0) {
        fprintf(stderr, "[smt_test] FAIL: bad 4c/8t topology prim=%d sib=%d svc_sib=%d\n",
                primary_count, sibling_count, svc_sib);
        return 2;
    }
    printf("[smt_test] PASS topology probe: 4 physical cores, 4 SMT siblings, core0_phys=%d svc_sib=%d app_prim_mask=0x%x\n",
           c0_phys, svc_sib, app_primary_mask);

    /* 1. 3 interactive threads must land on the 3 distinct non-service PHYSICAL primaries! */
    {
        pthread_t ths[3];
        struct bar_arg args[3];
        volatile int ready_cnt = 0;
        volatile int rel = 0;
        for (int i = 0; i < 3; i++) {
            args[i].cpu = -1; args[i].ready_cnt = &ready_cnt; args[i].release_flag = &rel;
            if (pthread_create(&ths[i], NULL, bar_worker, &args[i]) != 0) return 3;
        }
        while (__atomic_load_n(&ready_cnt, __ATOMIC_ACQUIRE) < 3) {
            struct timespec ts = {0, 1000000L}; nanosleep(&ts, NULL);
        }
        __atomic_store_n(&rel, 1, __ATOMIC_RELEASE);
        uint32_t m = 0;
        for (int i = 0; i < 3; i++) {
            pthread_join(ths[i], NULL);
            if (args[i].cpu >= 0) m |= (1u << args[i].cpu);
        }
        if (m != app_primary_mask) {
            fprintf(stderr, "[smt_test] FAIL 3-thread physical-core-first: mask=0x%x expected=0x%x\n",
                    m, app_primary_mask);
            return 4;
        }
        printf("[smt_test] PASS physical-core-first (3 threads): mask=0x%x (0 SMT siblings, 0 Core-0)\n", m);
    }

    /* 2. 4 interactive threads must fill 3 App physical cores + borrow Core 0 (all 4 physical cores, 0 SMT siblings)! */
    {
        pthread_t ths[4];
        struct bar_arg args[4];
        volatile int ready_cnt = 0;
        volatile int rel = 0;
        for (int i = 0; i < 4; i++) {
            args[i].cpu = -1; args[i].ready_cnt = &ready_cnt; args[i].release_flag = &rel;
            if (pthread_create(&ths[i], NULL, bar_worker, &args[i]) != 0) return 5;
        }
        while (__atomic_load_n(&ready_cnt, __ATOMIC_ACQUIRE) < 4) {
            struct timespec ts = {0, 1000000L}; nanosleep(&ts, NULL);
        }
        __atomic_store_n(&rel, 1, __ATOMIC_RELEASE);
        uint32_t m = 0;
        for (int i = 0; i < 4; i++) {
            pthread_join(ths[i], NULL);
            if (args[i].cpu >= 0) m |= (1u << args[i].cpu);
        }
        uint32_t all_prim = app_primary_mask | 1u;
        if (m != all_prim) {
            fprintf(stderr, "[smt_test] FAIL 4-thread borrow-core0-before-SMT: mask=0x%x expected=0x%x\n",
                    m, all_prim);
            return 6;
        }
        printf("[smt_test] PASS borrow Core-0 physical core before SMT siblings (4 threads): mask=0x%x\n", m);
    }

    /* 3. QOS_BATCH_BG (12 threads) must avoid BOTH Core 0 AND Core 0's SMT sibling! */
    pid_t bpid = fork();
    if (bpid < 0) return 7;
    if (bpid == 0) {
        if (syscall(SYS_LEXELL_SET_ENCLAVE, QOS_BATCH_BG, 0, 0) != 0) _exit(20);
        pthread_t ths[12];
        struct bar_arg args[12];
        volatile int ready_cnt = 0;
        volatile int rel = 0;
        for (int i = 0; i < 12; i++) {
            args[i].cpu = -1; args[i].ready_cnt = &ready_cnt; args[i].release_flag = &rel;
            if (pthread_create(&ths[i], NULL, bar_worker, &args[i]) != 0) _exit(21);
        }
        while (__atomic_load_n(&ready_cnt, __ATOMIC_ACQUIRE) < 12) {
            struct timespec ts = {0, 1000000L}; nanosleep(&ts, NULL);
        }
        __atomic_store_n(&rel, 1, __ATOMIC_RELEASE);
        uint32_t m = 0;
        int hit_svc = 0;
        for (int i = 0; i < 12; i++) {
            pthread_join(ths[i], NULL);
            if (args[i].cpu == 0 || args[i].cpu == svc_sib) hit_svc++;
            if (args[i].cpu >= 0) m |= (1u << args[i].cpu);
        }
        uint32_t expected_non_svc = 0xffu & ~(1u | (1u << svc_sib));
        if (hit_svc != 0 || m != expected_non_svc) {
            fprintf(stderr, "[smt_test] FAIL batch svc+sibling exclusion: hit_svc=%d mask=0x%x expected=0x%x\n",
                    hit_svc, m, expected_non_svc);
            _exit(22);
        }
        printf("[smt_test] PASS QOS_BATCH_BG excludes Core 0 + SMT sibling %d: mask=0x%x\n", svc_sib, m);
        _exit(0);
    }
    int bst = 0;
    if (waitpid(bpid, &bst, 0) != bpid || !WIFEXITED(bst) || WEXITSTATUS(bst) != 0) {
        fprintf(stderr, "[smt_test] FAIL batch child status=0x%x\n", bst);
        return 8;
    }

    /* 4. 8 saturated interactive threads utilize all 8 logical CPUs (0xff) */
    {
        pthread_t ths[8];
        struct bar_arg args[8];
        volatile int ready_cnt = 0;
        volatile int rel = 0;
        for (int i = 0; i < 8; i++) {
            args[i].cpu = -1; args[i].ready_cnt = &ready_cnt; args[i].release_flag = &rel;
            if (pthread_create(&ths[i], NULL, bar_worker, &args[i]) != 0) return 9;
        }
        while (__atomic_load_n(&ready_cnt, __ATOMIC_ACQUIRE) < 8) {
            struct timespec ts = {0, 1000000L}; nanosleep(&ts, NULL);
        }
        __atomic_store_n(&rel, 1, __ATOMIC_RELEASE);
        uint32_t m = 0;
        for (int i = 0; i < 8; i++) {
            pthread_join(ths[i], NULL);
            if (args[i].cpu >= 0) m |= (1u << args[i].cpu);
        }
        if (m != 0xffu) {
            fprintf(stderr, "[smt_test] FAIL 8-thread full saturation: mask=0x%x expected=0xff\n", m);
            return 10;
        }
        printf("[smt_test] PASS 8-thread full SMT saturation: mask=0x%x\n", m);
    }

    printf("[smt_test @ core %d] ALL SMT 4c/8t TOPOLOGY CHECKS PASSED!\n", cur_cpu());
    return 0;
}
"""


def run_smt_topology_test(tmpdir: Path, kbuild: Path) -> None:
    cdir = tmpdir / "elastic_smt_4c8t"
    iso_root = cdir / "iso_root"
    boot_dir = iso_root / "boot"
    ext4_root = cdir / "ext4_root"
    boot_dir.mkdir(parents=True, exist_ok=True)
    ext4_root.mkdir(parents=True, exist_ok=True)
    (ext4_root / "ready.txt").write_text("ok\n")

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    test_c = cdir / "smt_test.c"
    test_c.write_text(SMT_TEST_C)
    test_elf = boot_dir / "smt_test.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(test_c), "-o", str(test_elf),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/smt_test.elf\n"
        "    module_cmdline: smt_test\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
    )

    ext4_img = cdir / "ext4_smt.img"
    tlang.build_ext4_image_from_dir(ext4_root, ext4_img, size_mb=32, label="elsmt")

    iso_path = cdir / "elastic_smt.iso"
    e2e.build_limine_iso(iso_root, iso_path)

    cmd = [
        e2e.QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "8,cores=4,threads=2",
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

    if res.returncode != 33:
        raise RuntimeError(f"[smt 4c/8t] QEMU exited with {res.returncode} (expected 33)\n{log}")

    for marker in (
        "[smt_test] PASS topology probe: 4 physical cores, 4 SMT siblings",
        "[smt_test] PASS physical-core-first (3 threads):",
        "[smt_test] PASS borrow Core-0 physical core before SMT siblings (4 threads):",
        "[smt_test] PASS QOS_BATCH_BG excludes Core 0 + SMT sibling",
        "[smt_test] PASS 8-thread full SMT saturation: mask=0xff",
        "ALL SMT 4c/8t TOPOLOGY CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"[smt 4c/8t] Missing marker {marker!r}:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m or int(tel_m.group(5)) != 22:
        raise RuntimeError(f"[smt 4c/8t] Frame leak or missing telemetry:\n{log}")

    fsck_out = tlang.run_e2fsck(ext4_img, "elastic_smt_4c8t")
    for line in log.splitlines():
        if line.startswith("[smt_test") or line.startswith("[core 0] telemetry:"):
            print(f"  {line}")
    print(f"  [smt 4c/8t e2fsck -fn] {fsck_out}")
    print(f"  PASS SMT 4c/8t Topology & Service-Core Sibling Protection: live_pages=22, e2fsck=0, elapsed={elapsed:.2f}s")


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-elastic-service-core-") as td:
        tmpdir = Path(td)
        print("Building LexellKernel + lexfsd...")
        kbuild = tlang.build_kernel_and_lexfsd(tmpdir)
        for smp in (2, 4, 8):
            print(f"\n=== Elastic Service Core Test ({smp} vCPUs) ===")
            run_elastic_config(tmpdir, kbuild, smp)
        print("\n=== SMT Topology Test (8 vCPUs: 4 cores x 2 threads) ===")
        run_smt_topology_test(tmpdir, kbuild)
    print("\nALL ELASTIC SERVICE CORE & SMT TOPOLOGY TESTS (2, 4, 8, 4c/8t) PASSED!")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
