#!/usr/bin/env python3
"""Head-to-head live 2-vCPU KVM filesystem benchmark: ext4 (lexfsd) vs btrfs (lexbtrfsd) vs LexFS (lexfsd_native).

Runs the exact same static musl C benchmark binary inside QEMU/KVM (`lexkernel-run --fs <fs>`)
and emits a reproducible JSON + human-readable comparison table.

Usage:
  flock ~/tpch/.bench.lock env LEXELLC=/path/to/lxlc python3 benchmarks/bench_lexfs.py [--fs ext4,btrfs,lexfs] [--runs 1]
"""

from __future__ import annotations

import argparse
import json
import os
import re
import statistics
import subprocess
import sys
import tempfile
from pathlib import Path

KERNEL_DIR = Path(__file__).resolve().parent.parent
LEXKERNEL_RUN = KERNEL_DIR / "scripts" / "lexkernel-run"
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"

BENCH_GUEST_C = r"""
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define N_SMALL_FILES   32U
#define SMALL_SIZE      4096U
#define BIG_SIZE        (4U * 1024U * 1024U)
#define IO_CHUNK        65536U
#define RAND_RD_OPS     512U
#define RAND_WR_OPS     32U
#define STAT_OPS        256U
#define READDIR_OPS     64U
#define PG_SIZE         8192U

static inline uint64_t rdtsc_ordered(void) {
    uint32_t lo, hi;
    __asm__ volatile("lfence\n\trdtsc" : "=a"(lo), "=d"(hi) :: "memory");
    return ((uint64_t)hi << 32) | lo;
}

static uint64_t ts_ns(struct timespec ts) {
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static void wait_tick_edge(struct timespec *out_ts, uint64_t *out_tsc) {
    struct timespec prev, cur;
    clock_gettime(CLOCK_MONOTONIC, &prev);
    do {
        clock_gettime(CLOCK_MONOTONIC, &cur);
    } while (cur.tv_sec == prev.tv_sec && cur.tv_nsec == prev.tv_nsec);
    *out_tsc = rdtsc_ordered();
    *out_ts = cur;
}

static double calibrate_tsc_per_us(void) {
    struct timespec ts0, ts1;
    uint64_t c0 = 0, c1 = 0;
    wait_tick_edge(&ts0, &c0);
    struct timespec req = {0, 25000000L};
    nanosleep(&req, NULL);
    wait_tick_edge(&ts1, &c1);
    uint64_t dt_ns = ts_ns(ts1) - ts_ns(ts0);
    if (dt_ns == 0 || c1 <= c0) return 3800.0;
    return (double)(c1 - c0) / ((double)dt_ns / 1000.0);
}

static int cmp_u64(const void *a, const void *b) {
    uint64_t va = *(const uint64_t *)a;
    uint64_t vb = *(const uint64_t *)b;
    return (va < vb) ? -1 : (va > vb ? 1 : 0);
}

static double cyc_to_us(uint64_t cyc, double tsc_per_us) {
    return (double)cyc / tsc_per_us;
}

static uint64_t xorshift64(uint64_t *s) {
    uint64_t x = *s;
    x ^= x << 13;
    x ^= x >> 7;
    x ^= x << 17;
    *s = x;
    return x;
}

static void fill_incompressible(uint8_t *buf, size_t len, uint64_t seed) {
    uint64_t s = seed;
    size_t i = 0;
    for (; i + 8 <= len; i += 8) {
        uint64_t v = xorshift64(&s);
        memcpy(buf + i, &v, 8);
    }
    for (; i < len; i++) buf[i] = (uint8_t)xorshift64(&s);
}

static int write_full(int fd, const uint8_t *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        size_t chunk = len - off;
        if (chunk > IO_CHUNK) chunk = IO_CHUNK;
        ssize_t n = write(fd, buf + off, chunk);
        if (n < 0) { if (errno == EINTR) continue; return -1; }
        off += (size_t)n;
    }
    return 0;
}

static int read_full(int fd, uint8_t *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        size_t chunk = len - off;
        if (chunk > IO_CHUNK) chunk = IO_CHUNK;
        ssize_t n = read(fd, buf + off, chunk);
        if (n <= 0) { if (n < 0 && errno == EINTR) continue; return -1; }
        off += (size_t)n;
    }
    return 0;
}

static void die(const char *msg) {
    fprintf(stderr, "BENCH_FAIL: %s (errno=%d: %s)\n", msg, errno, strerror(errno));
    fflush(stderr);
    exit(1);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    double tpu = calibrate_tsc_per_us();

    if (mkdir("/mnt/bench", 0755) != 0 && errno != EEXIST) die("mkdir /mnt/bench");

    /* 1. Small-file durable create: 32 x (open + 4 KiB write + fsync + close) */
    uint8_t small_buf[SMALL_SIZE];
    fill_incompressible(small_buf, sizeof(small_buf), 0x123456789abcdef0ULL);
    uint64_t lat_create[N_SMALL_FILES];
    char path[128];

    uint64_t t_all0 = rdtsc_ordered();
    for (uint32_t i = 0; i < N_SMALL_FILES; i++) {
        snprintf(path, sizeof(path), "/mnt/bench/sm_%02u.dat", i);
        uint64_t t0 = rdtsc_ordered();
        int fd = open(path, O_CREAT | O_WRONLY | O_TRUNC, 0644);
        if (fd < 0) die("create open");
        if (write_full(fd, small_buf, SMALL_SIZE) != 0) die("create write");
        if (fsync(fd) != 0) die("create fsync");
        if (close(fd) != 0) die("create close");
        lat_create[i] = rdtsc_ordered() - t0;
    }
    uint64_t create_total_cyc = rdtsc_ordered() - t_all0;
    qsort(lat_create, N_SMALL_FILES, sizeof(uint64_t), cmp_u64);
    double create_p50_us = cyc_to_us(lat_create[N_SMALL_FILES / 2], tpu);
    double create_p99_us = cyc_to_us(lat_create[(N_SMALL_FILES * 99) / 100], tpu);
    double create_ms = cyc_to_us(create_total_cyc, tpu) / 1000.0;

    /* 2. Sequential 4 MiB incompressible write + fsync */
    uint8_t *wbuf = malloc(BIG_SIZE);
    uint8_t *rbuf = malloc(BIG_SIZE);
    if (!wbuf || !rbuf) die("malloc 4M");
    fill_incompressible(wbuf, BIG_SIZE, 0xdeadbeefcafebabeULL);

    uint64_t tw0 = rdtsc_ordered();
    int bfd = open("/mnt/bench/big_4m.dat", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (bfd < 0) die("big open");
    if (write_full(bfd, wbuf, BIG_SIZE) != 0) die("big write");
    if (fsync(bfd) != 0) die("big fsync");
    uint64_t tw1 = rdtsc_ordered();
    double seq_wr_ms = cyc_to_us(tw1 - tw0, tpu) / 1000.0;
    double seq_wr_mbs = (4.0 * 1000.0) / (seq_wr_ms > 0.001 ? seq_wr_ms : 0.001);

    /* 3. Sequential 4 MiB read (first read + warm read average of 4 passes) */
    uint64_t trc0 = rdtsc_ordered();
    if (lseek(bfd, 0, SEEK_SET) != 0) die("big lseek 0");
    if (read_full(bfd, rbuf, BIG_SIZE) != 0) die("big read 1");
    uint64_t trc1 = rdtsc_ordered();
    if (memcmp(wbuf, rbuf, BIG_SIZE) != 0) die("big verify mismatch");
    double seq_rd1_ms = cyc_to_us(trc1 - trc0, tpu) / 1000.0;
    double seq_rd1_mbs = (4.0 * 1000.0) / (seq_rd1_ms > 0.001 ? seq_rd1_ms : 0.001);

    uint64_t trw0 = rdtsc_ordered();
    for (int p = 0; p < 4; p++) {
        if (lseek(bfd, 0, SEEK_SET) != 0) die("big lseek warm");
        if (read_full(bfd, rbuf, BIG_SIZE) != 0) die("big read warm");
    }
    uint64_t trw1 = rdtsc_ordered();
    double seq_rdw_ms = cyc_to_us(trw1 - trw0, tpu) / (1000.0 * 4.0);
    double seq_rdw_mbs = (4.0 * 1000.0) / (seq_rdw_ms > 0.001 ? seq_rdw_ms : 0.001);

    /* 4. Random 8 KiB DB reads: 512 x pread across 4 MiB file */
    uint8_t pg[PG_SIZE];
    uint64_t rng = 0x9e3779b97f4a7c15ULL;
    uint32_t max_pgs = BIG_SIZE / PG_SIZE;
    uint64_t lat_rrd[RAND_RD_OPS];
    uint64_t trr0 = rdtsc_ordered();
    for (uint32_t i = 0; i < RAND_RD_OPS; i++) {
        uint64_t off = (xorshift64(&rng) % max_pgs) * PG_SIZE;
        uint64_t t0 = rdtsc_ordered();
        ssize_t n = pread(bfd, pg, PG_SIZE, (off_t)off);
        if (n != (ssize_t)PG_SIZE) die("rand pread");
        lat_rrd[i] = rdtsc_ordered() - t0;
        if (memcmp(pg, wbuf + off, 64) != 0) die("rand pread verify");
    }
    uint64_t rrd_tot = rdtsc_ordered() - trr0;
    qsort(lat_rrd, RAND_RD_OPS, sizeof(uint64_t), cmp_u64);
    double rrd_p50_us = cyc_to_us(lat_rrd[RAND_RD_OPS / 2], tpu);
    double rrd_p99_us = cyc_to_us(lat_rrd[(RAND_RD_OPS * 99) / 100], tpu);
    double rrd_iops = (double)RAND_RD_OPS / (cyc_to_us(rrd_tot, tpu) / 1e6);

    /* 5. Random 8 KiB DB durable writes: 32 x (pwrite + fdatasync) */
    uint64_t lat_rwr[RAND_WR_OPS];
    uint64_t trw_all0 = rdtsc_ordered();
    for (uint32_t i = 0; i < RAND_WR_OPS; i++) {
        uint64_t off = (xorshift64(&rng) % max_pgs) * PG_SIZE;
        fill_incompressible(pg, PG_SIZE, 0x5555ULL + i);
        uint64_t t0 = rdtsc_ordered();
        if (pwrite(bfd, pg, PG_SIZE, (off_t)off) != (ssize_t)PG_SIZE) die("rand pwrite");
        if (fdatasync(bfd) != 0) die("rand fdatasync");
        lat_rwr[i] = rdtsc_ordered() - t0;
        memcpy(wbuf + off, pg, PG_SIZE);
    }
    uint64_t rwr_tot = rdtsc_ordered() - trw_all0;
    qsort(lat_rwr, RAND_WR_OPS, sizeof(uint64_t), cmp_u64);
    double rwr_p50_us = cyc_to_us(lat_rwr[RAND_WR_OPS / 2], tpu);
    double rwr_p99_us = cyc_to_us(lat_rwr[(RAND_WR_OPS * 99) / 100], tpu);
    double rwr_iops = (double)RAND_WR_OPS / (cyc_to_us(rwr_tot, tpu) / 1e6);

    /* 6. mmap(PROT_READ, MAP_PRIVATE) SHARE_RO 4 MiB sequential scan */
    uint64_t tm0 = rdtsc_ordered();
    const uint8_t *mp = mmap(NULL, BIG_SIZE, PROT_READ, MAP_PRIVATE, bfd, 0);
    if (mp == MAP_FAILED) die("mmap ro");
    volatile uint64_t acc = 0;
    for (size_t off = 0; off < BIG_SIZE; off += 64) {
        acc += mp[off];
    }
    uint64_t tm1 = rdtsc_ordered();
    /* Verify checksum matches wbuf */
    uint64_t exp_acc = 0;
    for (size_t off = 0; off < BIG_SIZE; off += 64) exp_acc += wbuf[off];
    if (acc != exp_acc) die("mmap verify mismatch");
    munmap((void *)mp, BIG_SIZE);
    close(bfd);
    double mmap_ms = cyc_to_us(tm1 - tm0, tpu) / 1000.0;
    double mmap_mbs = (4.0 * 1000.0) / (mmap_ms > 0.001 ? mmap_ms : 0.001);

    /* 7. Metadata storm: 256x stat + 64x readdir + 32x unlink */
    uint64_t lat_stat[STAT_OPS];
    for (uint32_t i = 0; i < STAT_OPS; i++) {
        snprintf(path, sizeof(path), "/mnt/bench/sm_%02u.dat", i % N_SMALL_FILES);
        struct stat st;
        uint64_t t0 = rdtsc_ordered();
        if (stat(path, &st) != 0 || st.st_size != SMALL_SIZE) die("meta stat");
        lat_stat[i] = rdtsc_ordered() - t0;
    }
    qsort(lat_stat, STAT_OPS, sizeof(uint64_t), cmp_u64);
    double stat_p50_us = cyc_to_us(lat_stat[STAT_OPS / 2], tpu);
    double stat_p99_us = cyc_to_us(lat_stat[(STAT_OPS * 99) / 100], tpu);

    uint64_t lat_rd[READDIR_OPS];
    for (uint32_t i = 0; i < READDIR_OPS; i++) {
        uint64_t t0 = rdtsc_ordered();
        DIR *dp = opendir("/mnt/bench");
        if (!dp) die("opendir");
        int cnt = 0;
        while (readdir(dp) != NULL) cnt++;
        closedir(dp);
        lat_rd[i] = rdtsc_ordered() - t0;
        if (cnt < (int)N_SMALL_FILES) die("readdir count");
    }
    qsort(lat_rd, READDIR_OPS, sizeof(uint64_t), cmp_u64);
    double readdir_p50_us = cyc_to_us(lat_rd[READDIR_OPS / 2], tpu);

    uint64_t lat_unl[N_SMALL_FILES];
    for (uint32_t i = 0; i < N_SMALL_FILES; i++) {
        snprintf(path, sizeof(path), "/mnt/bench/sm_%02u.dat", i);
        uint64_t t0 = rdtsc_ordered();
        if (unlink(path) != 0) die("unlink");
        lat_unl[i] = rdtsc_ordered() - t0;
    }
    qsort(lat_unl, N_SMALL_FILES, sizeof(uint64_t), cmp_u64);
    double unlink_p50_us = cyc_to_us(lat_unl[N_SMALL_FILES / 2], tpu);
    unlink("/mnt/bench/big_4m.dat");
    sync();

    free(wbuf);
    free(rbuf);

    printf("BENCH_JSON={\"create_p50_us\":%.1f,\"create_p99_us\":%.1f,\"create_ms\":%.2f,"
           "\"seq_wr_mbs\":%.2f,\"seq_wr_ms\":%.2f,"
           "\"seq_rd1_mbs\":%.2f,\"seq_rd1_ms\":%.2f,"
           "\"seq_rdw_mbs\":%.2f,\"seq_rdw_ms\":%.2f,"
           "\"rrd_iops\":%.1f,\"rrd_p50_us\":%.1f,\"rrd_p99_us\":%.1f,"
           "\"rwr_iops\":%.1f,\"rwr_p50_us\":%.1f,\"rwr_p99_us\":%.1f,"
           "\"mmap_mbs\":%.2f,\"mmap_ms\":%.2f,"
           "\"stat_p50_us\":%.1f,\"stat_p99_us\":%.1f,"
           "\"readdir_p50_us\":%.1f,\"unlink_p50_us\":%.1f}\n",
           create_p50_us, create_p99_us, create_ms,
           seq_wr_mbs, seq_wr_ms,
           seq_rd1_mbs, seq_rd1_ms,
           seq_rdw_mbs, seq_rdw_ms,
           rrd_iops, rrd_p50_us, rrd_p99_us,
           rwr_iops, rwr_p50_us, rwr_p99_us,
           mmap_mbs, mmap_ms,
           stat_p50_us, stat_p99_us,
           readdir_p50_us, unlink_p50_us);
    return 0;
}
"""


def run_one(fs_type: str, bench_bin: Path, timeout_s: int) -> dict[str, float]:
    cmd = [
        sys.executable, str(LEXKERNEL_RUN),
        "--fs", fs_type,
        "--cpus", "2",
        "--mem", "512M",
        "--timeout", str(timeout_s),
        "--", str(bench_bin),
    ]
    res = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout_s + 60, check=False)
    m = re.search(r"BENCH_JSON=(\{[^\n]+\})", res.stdout)
    if res.returncode != 0 or not m:
        raise RuntimeError(
            f"bench_lexfs failed for fs={fs_type} rc={res.returncode}\n"
            f"STDOUT:\n{res.stdout[-2000:]}\nSTDERR:\n{res.stderr[-1000:]}"
        )
    return json.loads(m.group(1))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--fs", default="ext4,btrfs,lexfs", help="Comma-separated filesystems to benchmark")
    ap.add_argument("--runs", type=int, default=1, help="Number of timed runs per filesystem (median reported)")
    ap.add_argument("--timeout", type=int, default=120, help="Per-run KVM timeout seconds")
    ap.add_argument("--out-json", default="", help="Optional path to save raw JSON results")
    args = ap.parse_args()

    fs_list = [x.strip() for x in args.fs.split(",") if x.strip()]
    with tempfile.TemporaryDirectory(prefix="bench_lexfs_") as td:
        td_p = Path(td)
        c_src = td_p / "bench_lexfs.c"
        bench_bin = td_p / "bench_lexfs.elf"
        c_src.write_text(BENCH_GUEST_C, encoding="utf-8")
        subprocess.run([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", str(c_src), "-o", str(bench_bin)], check=True)

        results: dict[str, dict[str, float]] = {}
        for fs in fs_list:
            samples = []
            for r in range(args.runs):
                print(f"[bench_lexfs] running fs={fs} ({r+1}/{args.runs})...", file=sys.stderr, flush=True)
                samples.append(run_one(fs, bench_bin, args.timeout))
            med: dict[str, float] = {}
            for k in samples[0]:
                med[k] = statistics.median([s[k] for s in samples])
            results[fs] = med

    metrics = [
        ("create_p50_us",  "Create 4K + fsync P50 (us)  [lower=better]"),
        ("create_p99_us",  "Create 4K + fsync P99 (us)  [lower=better]"),
        ("seq_wr_mbs",     "Seq Write 4M + fsync (MB/s) [higher=better]"),
        ("seq_rd1_mbs",    "Seq Read 4M cold (MB/s)     [higher=better]"),
        ("seq_rdw_mbs",    "Seq Read 4M warm (MB/s)     [higher=better]"),
        ("rrd_iops",       "Rand Read 8K DB (IOPS)      [higher=better]"),
        ("rrd_p50_us",     "Rand Read 8K P50 (us)       [lower=better]"),
        ("rwr_iops",       "Rand Write 8K+fdatasync IOPS[higher=better]"),
        ("rwr_p50_us",     "Rand Write 8K+fdatasync P50 [lower=better]"),
        ("mmap_mbs",       "mmap SHARE_RO 4M (MB/s)     [higher=better]"),
        ("stat_p50_us",    "stat() P50 (us)             [lower=better]"),
        ("readdir_p50_us", "readdir() P50 (us)          [lower=better]"),
        ("unlink_p50_us",  "unlink() P50 (us)           [lower=better]"),
    ]

    hdr = f"{'Metric':<45}" + "".join(f"{fs:>14}" for fs in fs_list)
    print("\n" + "=" * len(hdr))
    print(hdr)
    print("-" * len(hdr))
    for key, label in metrics:
        row = f"{label:<45}"
        for fs in fs_list:
            row += f"{results[fs][key]:>14.1f}"
        print(row)
    print("=" * len(hdr))

    if args.out_json:
        Path(args.out_json).write_text(json.dumps(results, indent=2) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
