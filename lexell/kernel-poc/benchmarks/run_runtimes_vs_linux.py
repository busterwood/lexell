#!/usr/bin/env python3
"""Apples-to-Apples Real-World Runtimes Head-to-Head KVM Benchmark Suite.

Compares LexellKernel (LexKernel) against host Linux (vmlinuz) on identical
QEMU/KVM virtual hardware and identical ext4 disk images across 8 unmodified
production runtimes:

  1. go127       - Go 1.27.4 net/http server + concurrent client (25,000 reqs)
  2. postgres18  - PostgreSQL 18.7 initdb + multi-process postgres + psql ACID txns on ext4
  3. node26      - Node.js v26.14 V8 JIT + libuv + HTTP (2,500 JIT + 500 SHA-256 fs.promises) on ext4
  4. rust_tokio  - Rust tokio + axum + rustls TLS 1.3 (1,000 reqs) + ext4 + LexDB
  5. ruby34_yjit - Ruby 3.4 --yjit + OpenSSL TLS 1.3 (800 reqs) + ext4 flock
  6. python314   - Python 3.14.10 asyncio + OpenSSL 3.5 TLS 1.3 + sqlite3 (200 reqs)
  7. openjdk21   - OpenJDK 21 LTS HotSpot C1/C2 + G1GC + Virtual Threads + 1,000 reqs + 240 NPE SIGSEGV + LexDB
  8. dotnet10    - .NET 10.0.14 CoreCLR + RyuJIT + Server GC + ASP.NET Core Kestrel 1,000 reqs + 50 ext4 ops

Reports BOTH:
  - workload_ms: pure in-guest CLOCK_MONOTONIC execution time (excluding kernel boot)
  - total_vm_ms: full host-measured cold VM boot + workload + shutdown

Saves machine-readable JSON to benchmarks/runtime_results_latest.json and prints
a clean Markdown comparison table.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import datetime
import json
import os
from pathlib import Path
import re
import shutil
import statistics
import subprocess
import sys
import tarfile
import tempfile
import time

BENCH_DIR = Path(__file__).resolve().parent
KERNEL_POC = BENCH_DIR.parent
TESTS_DIR = KERNEL_POC / "tests"
TOOLS_DIR = KERNEL_POC / "tools"

for _p in (str(BENCH_DIR), str(TESTS_DIR), str(TOOLS_DIR)):
    if _p not in sys.path:
        sys.path.insert(0, _p)

import test_kvm_e2e as e2e  # noqa: E402
import test_server_software as tss  # noqa: E402
import test_languages as tlang  # noqa: E402
import run_vs_linux as rvl  # noqa: E402

ALL_BENCHES = (
    "go127",
    "postgres18",
    "node26",
    "rust_tokio",
    "ruby34_yjit",
    "python314",
    "openjdk21",
    "dotnet10",
)

BENCH_LABELS = {
    "go127": "Go 1.27.4 (`net/http` 25,000 reqs)",
    "postgres18": "PostgreSQL 18.7 (`initdb` + ACID SQL)",
    "node26": "Node.js v26.14 (2,500 V8 JIT + 500 `fs.promises`)",
    "rust_tokio": "Rust (`tokio` + `axum` + `rustls` 1,000 reqs + `LexDB`)",
    "ruby34_yjit": "Ruby 3.4 `--yjit` (800 HTTP/TLS 1.3 + `flock`)",
    "python314": "Python 3.14.10 (`asyncio` + TLS 1.3 + `sqlite3`)",
    "openjdk21": "OpenJDK 21 LTS (G1GC + VThreads + 1,000 reqs + NPE)",
    "dotnet10": ".NET 10.0.14 (Kestrel + Server GC + 1,000 reqs)",
}


# ---------------------------------------------------------------------------
# In-guest clients for Go 1.27 and Node.js 26 (exercising the unmodified
# Gate 53 apps/go_server and Gate 55 apps/node_server over loopback TCP).
# ---------------------------------------------------------------------------

GO127_CLIENT_GO = r"""package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

type healthResp struct {
	Status     string `json:"status"`
	GoVersion  string `json:"go_version"`
	Gomaxprocs int    `json:"gomaxprocs"`
	Goroutines int    `json:"goroutines"`
}

type computeResp struct {
	N       int `json:"n"`
	Sum     int `json:"sum"`
	Workers int `json:"workers"`
}

type echoResp struct {
	Len    int    `json:"len"`
	Sha256 string `json:"sha256"`
	Body   string `json:"body"`
}

func main() {
	base := "http://127.0.0.1:8080"
	tr := &http.Transport{
		MaxIdleConns:        32,
		MaxIdleConnsPerHost: 32,
		IdleConnTimeout:     30 * time.Second,
	}
	client := &http.Client{Transport: tr, Timeout: 10 * time.Second}

	// Wait for server /health
	ready := false
	for i := 0; i < 500; i++ {
		resp, err := client.Get(base + "/health")
		if err == nil {
			body, _ := io.ReadAll(resp.Body)
			resp.Body.Close()
			if resp.StatusCode == 200 {
				var h healthResp
				if json.Unmarshal(body, &h) == nil && h.Status == "ok" && strings.HasPrefix(h.GoVersion, "go1.27") {
					ready = true
					break
				}
			}
		}
		time.Sleep(10 * time.Millisecond)
	}
	if !ready {
		fmt.Fprintf(os.Stderr, "[go_client] timeout waiting for %s/health\n", base)
		os.Exit(1)
	}

	const (
		totalReqs   = 25000
		concurrency = 12
		expectedSum = 2870 // sum(i*i for i in 1..20)
	)
	payload := []byte("lexell-shared-nothing-go127-sha256-payload-0123456789abcdef-bench")
	sumBytes := sha256.Sum256(payload)
	expectedSha := hex.EncodeToString(sumBytes[:])

	jobs := make(chan int, totalReqs)
	for i := 0; i < totalReqs; i++ {
		jobs <- i
	}
	close(jobs)

	var okTotal, okCompute, okEcho, okHealth, errCount atomic.Int64
	var errMu sync.Mutex
	var firstErr string

	var wg sync.WaitGroup
	wg.Add(concurrency)
	for w := 0; w < concurrency; w++ {
		go func() {
			defer wg.Done()
			for idx := range jobs {
				var err error
				switch idx % 5 {
				case 0, 1, 2:
					resp, rerr := client.Get(base + "/compute?n=20")
					if rerr != nil {
						err = rerr
					} else {
						body, berr := io.ReadAll(resp.Body)
						resp.Body.Close()
						if berr != nil || resp.StatusCode != 200 {
							err = fmt.Errorf("compute status=%d err=%v", resp.StatusCode, berr)
						} else {
							var c computeResp
							if uerr := json.Unmarshal(body, &c); uerr != nil || c.Sum != expectedSum || c.Workers != 4 || c.N != 20 {
								err = fmt.Errorf("compute mismatch: %+v err=%v", c, uerr)
							} else {
								okCompute.Add(1)
							}
						}
					}
				case 3:
					resp, rerr := client.Post(base+"/echo", "application/octet-stream", bytes.NewReader(payload))
					if rerr != nil {
						err = rerr
					} else {
						body, berr := io.ReadAll(resp.Body)
						resp.Body.Close()
						if berr != nil || resp.StatusCode != 200 {
							err = fmt.Errorf("echo status=%d err=%v", resp.StatusCode, berr)
						} else {
							var e echoResp
							if uerr := json.Unmarshal(body, &e); uerr != nil || e.Len != len(payload) || e.Sha256 != expectedSha {
								err = fmt.Errorf("echo mismatch: %+v err=%v", e, uerr)
							} else {
								okEcho.Add(1)
							}
						}
					}
				default:
					resp, rerr := client.Get(base + "/health")
					if rerr != nil {
						err = rerr
					} else {
						body, berr := io.ReadAll(resp.Body)
						resp.Body.Close()
						if berr != nil || resp.StatusCode != 200 {
							err = fmt.Errorf("health status=%d err=%v", resp.StatusCode, berr)
						} else {
							var h healthResp
							if uerr := json.Unmarshal(body, &h); uerr != nil || h.Status != "ok" {
								err = fmt.Errorf("health mismatch: %+v err=%v", h, uerr)
							} else {
								okHealth.Add(1)
							}
						}
					}
				}
				if err != nil {
					errCount.Add(1)
					errMu.Lock()
					if firstErr == "" {
						firstErr = fmt.Sprintf("req %d: %v", idx, err)
					}
					errMu.Unlock()
				} else {
					okTotal.Add(1)
				}
			}
		}()
	}
	wg.Wait()

	if errCount.Load() != 0 || okTotal.Load() != totalReqs {
		fmt.Fprintf(os.Stderr, "[go_client] failed ok=%d/%d errs=%d first=%s\n",
			okTotal.Load(), totalReqs, errCount.Load(), firstErr)
		os.Exit(2)
	}

	resp, err := client.Post(base+"/shutdown", "application/json", nil)
	if err != nil {
		fmt.Fprintf(os.Stderr, "[go_client] shutdown err=%v\n", err)
		os.Exit(3)
	}
	_, _ = io.ReadAll(resp.Body)
	resp.Body.Close()
	if resp.StatusCode != 200 {
		fmt.Fprintf(os.Stderr, "[go_client] shutdown status=%d\n", resp.StatusCode)
		os.Exit(4)
	}

	fmt.Printf("[go_client] GO127_BENCH_CLIENT_PASS total=%d ok=%d compute=%d echo=%d health=%d\n",
		totalReqs, okTotal.Load(), okCompute.Load(), okEcho.Load(), okHealth.Load())
}
"""


NODE26_CLIENT_JS = r"""'use strict';

const http = require('node:http');
const crypto = require('node:crypto');

const HOST = '127.0.0.1';
const PORT = 3000;
const agent = new http.Agent({ keepAlive: true, maxSockets: 16 });

function httpReq(method, path, bodyBuf = null) {
  return new Promise((resolve, reject) => {
    const headers = {};
    if (bodyBuf !== null) {
      headers['Content-Type'] = 'application/octet-stream';
      headers['Content-Length'] = bodyBuf.length;
    }
    const req = http.request({ host: HOST, port: PORT, method, path, headers, agent }, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => {
        try {
          const text = Buffer.concat(chunks).toString('utf8');
          resolve({ status: res.statusCode, json: JSON.parse(text) });
        } catch (e) {
          reject(e);
        }
      });
    });
    req.on('error', reject);
    req.setTimeout(15000, () => req.destroy(new Error('timeout')));
    if (bodyBuf !== null) req.write(bodyBuf);
    req.end();
  });
}

function sleep(ms) {
  return new Promise((r) => setTimeout(r, ms));
}

function expectedSieve(n) {
  const isPrime = new Uint8Array(n + 1);
  isPrime.fill(1);
  isPrime[0] = 0;
  isPrime[1] = 0;
  for (let i = 2; i * i <= n; i++) {
    if (isPrime[i]) {
      for (let j = i * i; j <= n; j += i) isPrime[j] = 0;
    }
  }
  let primes = 0;
  let checksum = 0;
  for (let p = 2; p <= n; p++) {
    if (isPrime[p]) {
      primes++;
      checksum = (Math.imul(checksum, 131) + p) >>> 0;
    }
  }
  return { primes, checksum };
}

async function main() {
  let health = null;
  for (let i = 0; i < 600; i++) {
    try {
      const r = await httpReq('GET', '/health');
      if (r.status === 200 && r.json && r.json.status === 'ok') {
        health = r.json;
        break;
      }
    } catch (_) {
      // still starting
    }
    await sleep(15);
  }
  if (!health) {
    throw new Error('timeout waiting for node_server /health');
  }
  if (health.arch !== 'x64' || Number(health.totalmem) <= 0 || Number(health.cpus) < 1) {
    throw new Error('bad /health response: ' + JSON.stringify(health));
  }

  const exp = expectedSieve(5000);
  const runJit = async () => {
    const r = await httpReq('GET', '/jit?n=5000');
    if (r.status !== 200 || r.json.n !== 5000 || r.json.primes !== exp.primes || r.json.checksum !== exp.checksum) {
      throw new Error('bad /jit response: ' + JSON.stringify(r));
    }
  };

  // Warmup + 2499 concurrent V8 JIT invocations (4 workers) = 2500 total /jit requests
  await runJit();
  let nextIdx = 0;
  const jitTotal = 2499;
  const workers = Array.from({ length: 4 }, async () => {
    while (true) {
      const cur = nextIdx++;
      if (cur >= jitTotal) break;
      await runJit();
    }
  });
  await Promise.all(workers);

  // 500 sequential /hash requests exercising fs.promises write/read/unlink + SHA-256 on ext4
  const hashTotal = 500;
  const payload = Buffer.from('lexell-node26-v8-libuv-fspromises-sha256-payload-0123456789abcdef-'.repeat(96));
  const expSha = crypto.createHash('sha256').update(payload).digest('hex');
  for (let i = 0; i < hashTotal; i++) {
    const r = await httpReq('POST', '/hash', payload);
    if (r.status !== 200 || r.json.len !== payload.length || r.json.sha256 !== expSha) {
      throw new Error(`bad /hash[${i}] response: ` + JSON.stringify(r));
    }
  }

  const sd = await httpReq('POST', '/shutdown', Buffer.alloc(0));
  if (sd.status !== 200 || sd.json.status !== 'shutting_down') {
    throw new Error('bad /shutdown response: ' + JSON.stringify(sd));
  }

  agent.destroy();
  process.stdout.write(`[node_client] NODE26_BENCH_CLIENT_PASS jit=${jitTotal + 1} hash=${hashTotal} version=${health.node_version}\n`);
}

main().catch((err) => {
  process.stderr.write(`[node_client] FAIL: ${err && err.stack ? err.stack : err}\n`);
  process.exit(1);
});
"""


# ---------------------------------------------------------------------------
# Single Dual-OS Static musl Benchmark Launcher
# Detects uname().sysname ("Linux" vs "LexellKernel"), sets up an identical
# guest environment on both OSes, measures CLOCK_MONOTONIC around the pure
# runtime workload, prints RUNTIME_BENCH_PASS, and cleanly shuts down Linux.
# ---------------------------------------------------------------------------

RUNTIME_BENCH_LAUNCHER_C = r"""
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <net/if.h>
#include <netinet/in.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define BENCH_GO127       1
#define BENCH_POSTGRES18  2
#define BENCH_NODE26      3
#define BENCH_RUST_TOKIO  4
#define BENCH_RUBY34_YJIT 5
#define BENCH_PYTHON314   6
#define BENCH_OPENJDK21   7
#define BENCH_DOTNET10    8

#ifndef BENCH_TARGET
#error "BENCH_TARGET must be defined"
#endif

#ifndef CLONE_NEWCGROUP
#define CLONE_NEWCGROUP 0x02000000
#endif

#ifndef SYS_LEXELL_SET_SERVICE_CTX
#define SYS_LEXELL_SET_SERVICE_CTX 1474
#endif
#define SVC_CTX_EXT_MAGIC 0x53564358ffffffffULL
#define SVC_ISO_PROC   1
#define SVC_ISO_SIGNAL 2
#define SVC_ISO_NET    4

struct lexell_svc_ctx_ext {
    uint32_t service_id;
    uint32_t service_gen;
    uint32_t virtual_ip;
    uint16_t wire_port;
    uint16_t logical_port;
    uint32_t mem_limit_pages;
    uint32_t uid;
    uint32_t gid;
    uint16_t max_tasks;
    uint16_t isolation_flags;
    uint16_t aux_port;
    uint16_t team_id;
};

static int g_is_linux = 0;
static char g_chroot_mounted[256] = {0};

static double mono_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec / 1000000.0;
}

static int write_str_file(const char *path, const char *s) {
    int fd = open(path, O_WRONLY | O_TRUNC);
    if (fd < 0) return -1;
    size_t len = strlen(s);
    ssize_t n = write(fd, s, len);
    int saved = errno;
    close(fd);
    errno = saved;
    return (n == (ssize_t)len) ? 0 : -1;
}

static int bring_up_loopback_linux(void) {
    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    if (fd < 0) return -1;

    struct ifreq ifr;
    memset(&ifr, 0, sizeof(ifr));
    strncpy(ifr.ifr_name, "lo", IFNAMSIZ - 1);

    struct sockaddr_in *sin = (struct sockaddr_in *)&ifr.ifr_addr;
    sin->sin_family = AF_INET;
    sin->sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (ioctl(fd, SIOCSIFADDR, &ifr) != 0) {
        int saved = errno;
        close(fd);
        errno = saved;
        return -1;
    }

    memset(&ifr, 0, sizeof(ifr));
    strncpy(ifr.ifr_name, "lo", IFNAMSIZ - 1);
    sin = (struct sockaddr_in *)&ifr.ifr_netmask;
    sin->sin_family = AF_INET;
    sin->sin_addr.s_addr = htonl(0xff000000U);
    (void)ioctl(fd, SIOCSIFNETMASK, &ifr);

    memset(&ifr, 0, sizeof(ifr));
    strncpy(ifr.ifr_name, "lo", IFNAMSIZ - 1);
    if (ioctl(fd, SIOCGIFFLAGS, &ifr) != 0) {
        int saved = errno;
        close(fd);
        errno = saved;
        return -1;
    }
    ifr.ifr_flags |= IFF_UP | IFF_RUNNING;
    if (ioctl(fd, SIOCSIFFLAGS, &ifr) != 0) {
        int saved = errno;
        close(fd);
        errno = saved;
        return -1;
    }
    close(fd);
    return 0;
}

static int init_linux_guest(void) {
    mkdir("/proc", 0755);
    mkdir("/sys", 0755);
    mkdir("/dev", 0755);
    mkdir("/tmp", 01777);
    mkdir("/run", 0755);
    mkdir("/mnt", 0755);

    if (mount("proc", "/proc", "proc", 0, NULL) != 0 && errno != EBUSY) {
        fprintf(stderr, "[bench] mount /proc failed errno=%d (%s)\n", errno, strerror(errno));
        return -1;
    }
    if (mount("sysfs", "/sys", "sysfs", 0, NULL) != 0 && errno != EBUSY) {
        fprintf(stderr, "[bench] mount /sys failed errno=%d (%s)\n", errno, strerror(errno));
        return -1;
    }
    if (mount("devtmpfs", "/dev", "devtmpfs", 0, NULL) != 0 && errno != EBUSY) {
        fprintf(stderr, "[bench] mount /dev failed errno=%d (%s)\n", errno, strerror(errno));
        return -1;
    }
    mkdir("/dev/pts", 0755);
    (void)mount("devpts", "/dev/pts", "devpts", 0, NULL);
    mkdir("/dev/shm", 01777);
    (void)mount("tmpfs", "/dev/shm", "tmpfs", 0, "mode=1777");
    (void)chmod("/dev/shm", 01777);
    (void)mount("tmpfs", "/tmp", "tmpfs", 0, "mode=1777");
    (void)chmod("/tmp", 01777);
    (void)mount("tmpfs", "/run", "tmpfs", 0, "mode=755");

    mkdir("/sys/fs/cgroup", 0755);
    if (mount("cgroup2", "/sys/fs/cgroup", "cgroup2", 0, NULL) != 0 && errno != EBUSY) {
        fprintf(stderr, "[bench] warn: mount cgroup2 failed errno=%d (%s)\n", errno, strerror(errno));
    } else {
        (void)write_str_file("/sys/fs/cgroup/cgroup.subtree_control", "+memory\n");
    }

    if (bring_up_loopback_linux() != 0) {
        fprintf(stderr, "[bench] bring_up_loopback failed errno=%d (%s)\n", errno, strerror(errno));
        return -1;
    }

    int mounted = 0;
    for (int i = 0; i < 300; i++) {
        if (mount("/dev/vda", "/mnt", "ext4", 0, NULL) == 0) {
            mounted = 1;
            break;
        }
        usleep(10000);
    }
    if (!mounted) {
        fprintf(stderr, "[bench] mount /dev/vda -> /mnt failed errno=%d (%s)\n", errno, strerror(errno));
        return -1;
    }
    return 0;
}

static int wait_lexkernel_mnt(const char *marker_path) {
    struct stat st;
    for (int i = 0; i < 500; i++) {
        if (stat("/mnt/lost+found", &st) == 0 && stat(marker_path, &st) == 0) {
            return 0;
        }
        usleep(10000);
    }
    fprintf(stderr, "[bench] timeout waiting for %s\n", marker_path);
    return -1;
}

__attribute__((unused)) static int replace_with_symlink(const char *target, const char *linkpath) {
    if (g_is_linux) {
        (void)umount2(linkpath, MNT_DETACH);
    }
    (void)unlink(linkpath);
    (void)rmdir(linkpath);
    if (symlink(target, linkpath) != 0) {
        fprintf(stderr, "[bench] symlink %s -> %s failed errno=%d (%s)\n",
                linkpath, target, errno, strerror(errno));
        return -1;
    }
    return 0;
}

__attribute__((unused)) static int prepare_linux_chroot(const char *root_dir) {
    if (!g_is_linux) return 0;
    char p[320];

    snprintf(p, sizeof(p), "%s/proc", root_dir);
    mkdir(p, 0755);
    if (mount("/proc", p, NULL, MS_BIND | MS_REC, NULL) != 0) {
        fprintf(stderr, "[bench] bind mount %s failed errno=%d (%s)\n", p, errno, strerror(errno));
        return -1;
    }

    snprintf(p, sizeof(p), "%s/dev", root_dir);
    mkdir(p, 0755);
    if (mount("/dev", p, NULL, MS_BIND | MS_REC, NULL) != 0) {
        fprintf(stderr, "[bench] bind mount %s failed errno=%d (%s)\n", p, errno, strerror(errno));
        return -1;
    }

    snprintf(p, sizeof(p), "%s/sys", root_dir);
    mkdir(p, 0755);
    if (mount("sysfs", p, "sysfs", 0, NULL) != 0) {
        fprintf(stderr, "[bench] mount sysfs %s failed errno=%d (%s)\n", p, errno, strerror(errno));
        return -1;
    }

    snprintf(p, sizeof(p), "%s/tmp", root_dir);
    mkdir(p, 01777);
    (void)chmod(p, 01777);

    snprintf(p, sizeof(p), "%s/mnt", root_dir);
    mkdir(p, 0755);
    snprintf(p, sizeof(p), "%s/mnt/data", root_dir);
    mkdir(p, 0777);
    (void)chown(p, 1000, 1000);
    (void)chmod(p, 0777);

    snprintf(p, sizeof(p), "%s/etc/ssl/private/server.key", root_dir);
    (void)chown(p, 1000, 1000);
    snprintf(p, sizeof(p), "%s/etc/ssl/private/keystore.p12", root_dir);
    (void)chown(p, 1000, 1000);

    snprintf(g_chroot_mounted, sizeof(g_chroot_mounted), "%s", root_dir);
    return 0;
}

__attribute__((unused)) static void setup_linux_cgroup(const char *cg_name, uint64_t mem_bytes) {
    if (!g_is_linux) return;
    char dirp[256], maxp[300], val[64];
    snprintf(dirp, sizeof(dirp), "/sys/fs/cgroup/%s", cg_name);
    mkdir(dirp, 0755);
    snprintf(maxp, sizeof(maxp), "%s/memory.max", dirp);
    snprintf(val, sizeof(val), "%llu\n", (unsigned long long)mem_bytes);
    if (write_str_file(maxp, val) != 0) {
        fprintf(stderr, "[bench] warn: write %s failed errno=%d (%s)\n", maxp, errno, strerror(errno));
    }
}

__attribute__((unused)) static int apply_svc_ctx(uint32_t service_id, uint32_t uid, uint16_t team_id,
                         uint16_t wire_port, uint16_t logical_port,
                         uint32_t mem_limit_pages, uint16_t max_tasks,
                         const char *root_dir, const char *cg_name) {
    if (!g_is_linux) {
        struct lexell_svc_ctx_ext ext;
        memset(&ext, 0, sizeof(ext));
        ext.service_id = service_id;
        ext.service_gen = 1;
        ext.wire_port = wire_port;
        ext.logical_port = logical_port;
        ext.mem_limit_pages = mem_limit_pages;
        ext.uid = uid;
        ext.gid = uid;
        ext.max_tasks = max_tasks;
        ext.isolation_flags = SVC_ISO_PROC | SVC_ISO_SIGNAL | SVC_ISO_NET;
        ext.team_id = team_id;
        if (syscall(SYS_LEXELL_SET_SERVICE_CTX, SVC_CTX_EXT_MAGIC, &ext, sizeof(ext), 0, 0) != 0) {
            fprintf(stderr, "[bench] SYS_LEXELL_SET_SERVICE_CTX(svc=%u) failed errno=%d\n", service_id, errno);
            return -1;
        }
        if (chroot(root_dir) != 0) {
            fprintf(stderr, "[bench] chroot(%s) failed errno=%d\n", root_dir, errno);
            return -1;
        }
        if (chdir("/") != 0) {
            fprintf(stderr, "[bench] chdir(/) failed errno=%d\n", errno);
            return -1;
        }
        return 0;
    }

    /* Linux: place process into its cgroup2 slice with identical memory.max,
     * unshare mount + cgroup namespaces, mount cgroup2 at <root>/sys/fs/cgroup,
     * chroot, and drop to uid/gid. */
    if (cg_name && cg_name[0]) {
        char procsp[300], pids[32];
        snprintf(procsp, sizeof(procsp), "/sys/fs/cgroup/%s/cgroup.procs", cg_name);
        snprintf(pids, sizeof(pids), "%d\n", (int)getpid());
        if (write_str_file(procsp, pids) != 0) {
            fprintf(stderr, "[bench] warn: write %s failed errno=%d (%s)\n", procsp, errno, strerror(errno));
        }
        if (unshare(CLONE_NEWNS | CLONE_NEWCGROUP) != 0) {
            fprintf(stderr, "[bench] unshare(NEWNS|NEWCGROUP) failed errno=%d (%s)\n", errno, strerror(errno));
            return -1;
        }
        (void)mount(NULL, "/", NULL, MS_REC | MS_PRIVATE, NULL);
        char cgdst[320];
        snprintf(cgdst, sizeof(cgdst), "%s/sys/fs/cgroup", root_dir);
        if (mount("cgroup2", cgdst, "cgroup2", 0, NULL) != 0) {
            fprintf(stderr, "[bench] mount cgroup2 -> %s failed errno=%d (%s)\n", cgdst, errno, strerror(errno));
            return -1;
        }
    }

    if (chroot(root_dir) != 0) {
        fprintf(stderr, "[bench] chroot(%s) failed errno=%d (%s)\n", root_dir, errno, strerror(errno));
        return -1;
    }
    if (chdir("/") != 0) {
        fprintf(stderr, "[bench] chdir(/) failed errno=%d (%s)\n", errno, strerror(errno));
        return -1;
    }
    if (setresgid(uid, uid, uid) != 0 || setresuid(uid, uid, uid) != 0) {
        fprintf(stderr, "[bench] setresuid/gid(%u) failed errno=%d (%s)\n", uid, errno, strerror(errno));
        return -1;
    }
    return 0;
}

static int exit_guest(int rc) {
    fflush(stdout);
    fflush(stderr);
    if (g_is_linux) {
        if (g_is_linux) sync();
        if (g_chroot_mounted[0]) {
            char p[320];
            snprintf(p, sizeof(p), "%s/sys", g_chroot_mounted);
            (void)umount2(p, MNT_DETACH);
            snprintf(p, sizeof(p), "%s/dev", g_chroot_mounted);
            (void)umount2(p, MNT_DETACH);
            snprintf(p, sizeof(p), "%s/proc", g_chroot_mounted);
            (void)umount2(p, MNT_DETACH);
        }
        if (umount("/mnt") != 0) {
            (void)umount2("/mnt", MNT_DETACH);
        }
        if (g_is_linux) sync();
        fflush(stdout);
        fflush(stderr);
        reboot(RB_POWER_OFF);
    }
    return rc;
}

static void emit_pass(const char *bench_name, double workload_ms, const char *detail) {
    printf("RUNTIME_BENCH_PASS os=%s bench=%s workload_ms=%.2f detail=%s\n",
           g_is_linux ? "linux" : "lexkernel", bench_name, workload_ms, detail);
    fflush(stdout);
}

__attribute__((unused)) static void dump_ffdc_if_lex(void) {
    if (g_is_linux) return;
    int ffd = open("/proc/ffdc", O_RDONLY);
    if (ffd >= 0) {
        char fbuf[4096];
        ssize_t fn = read(ffd, fbuf, sizeof(fbuf) - 1);
        if (fn > 0) {
            fbuf[fn] = 0;
            fprintf(stderr, "[ffdc]\n%s\n", fbuf);
        }
        close(ffd);
    }
}

/* ========================= 1. Go 1.27 ========================= */
#if BENCH_TARGET == BENCH_GO127
static char *const GO_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "GOMAXPROCS=4",
    "LISTEN_ADDR=127.0.0.1:8080",
    NULL
};

static int run_bench(void) {
    if (!g_is_linux) {
        if (wait_lexkernel_mnt("/mnt/go_server") != 0) return 1;
        if (wait_lexkernel_mnt("/mnt/go_client") != 0) return 1;
    }

    double t0 = mono_ms();

    pid_t srv_pid = fork();
    if (srv_pid < 0) return 2;
    if (srv_pid == 0) {
        char *const argv[] = { "/mnt/go_server", "-addr", "127.0.0.1:8080", NULL };
        execve("/mnt/go_server", argv, GO_ENVP);
        fprintf(stderr, "[go127] execve go_server errno=%d\n", errno);
        _exit(127);
    }

    pid_t cli_pid = fork();
    if (cli_pid < 0) { kill(srv_pid, SIGKILL); return 3; }
    if (cli_pid == 0) {
        char *const argv[] = { "/mnt/go_client", NULL };
        execve("/mnt/go_client", argv, GO_ENVP);
        fprintf(stderr, "[go127] execve go_client errno=%d\n", errno);
        _exit(127);
    }

    int wst_cli = 0, wst_srv = 0;
    if (waitpid(cli_pid, &wst_cli, 0) != cli_pid || !WIFEXITED(wst_cli) || WEXITSTATUS(wst_cli) != 0) {
        fprintf(stderr, "[go127] go_client failed: 0x%x\n", wst_cli);
        kill(srv_pid, SIGKILL);
        waitpid(srv_pid, &wst_srv, 0);
        return 4;
    }
    if (waitpid(srv_pid, &wst_srv, 0) != srv_pid || !WIFEXITED(wst_srv) || WEXITSTATUS(wst_srv) != 0) {
        fprintf(stderr, "[go127] go_server failed: 0x%x\n", wst_srv);
        return 5;
    }

    double t1 = mono_ms();
    emit_pass("go127", t1 - t0, "reqs=25000");
    return 0;
}
#endif

/* ========================= 2. PostgreSQL 18.7 ========================= */
#if BENCH_TARGET == BENCH_POSTGRES18
static char *const PG_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/mnt/pgdata",
    "USER=postgres",
    "LOGNAME=postgres",
    "LD_LIBRARY_PATH=/lib:/usr/lib",
    "LANG=C",
    "LC_ALL=C",
    "TZ=UTC",
    NULL
};

static int run_pg_cmd_capture(char *const argv[], char *out_buf, size_t out_cap, size_t *out_len, int quiet_err) {
    int pfd[2];
    if (pipe(pfd) != 0) return -1;
    pid_t pid = fork();
    if (pid < 0) {
        close(pfd[0]); close(pfd[1]);
        return -1;
    }
    if (pid == 0) {
        close(pfd[0]);
        dup2(pfd[1], STDOUT_FILENO);
        if (quiet_err) {
            int nfd = open("/dev/null", O_WRONLY);
            if (nfd >= 0) { dup2(nfd, STDERR_FILENO); close(nfd); }
        }
        close(pfd[1]);
        if (setresgid(1000, 1000, 1000) != 0 || setresuid(1000, 1000, 1000) != 0) {
            if (setgid(1000) != 0 || setuid(1000) != 0) _exit(124);
        }
        execve(argv[0], argv, PG_ENVP);
        fprintf(stderr, "[postgres18] execve %s failed errno=%d\n", argv[0], errno);
        _exit(127);
    }
    close(pfd[1]);
    size_t pos = 0;
    for (;;) {
        char tmp[512];
        ssize_t n = read(pfd[0], tmp, sizeof(tmp));
        if (n < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (n == 0) break;
        if (!quiet_err) fwrite(tmp, 1, (size_t)n, stdout);
        if (out_buf && pos + 1 < out_cap) {
            size_t take = (size_t)n;
            if (take > out_cap - 1 - pos) take = out_cap - 1 - pos;
            memcpy(out_buf + pos, tmp, take);
            pos += take;
        }
    }
    close(pfd[0]);
    if (out_buf && out_cap > 0) out_buf[pos] = '\0';
    if (out_len) *out_len = pos;
    int wst = 0;
    if (waitpid(pid, &wst, 0) != pid) return -1;
    if (!WIFEXITED(wst)) return -1;
    return WEXITSTATUS(wst);
}

static int run_bench(void) {
    if (!g_is_linux) {
        if (wait_lexkernel_mnt("/mnt/usr/bin/initdb") != 0) return 1;
    }

    if (replace_with_symlink("/mnt/usr", "/usr") != 0) return 2;
    if (replace_with_symlink("/mnt/usr/lib", "/lib") != 0) return 2;
    if (replace_with_symlink("/mnt/etc", "/etc") != 0) return 2;
    if (replace_with_symlink("/mnt/tmp", "/tmp") != 0) return 2;

    if (mkdir("/mnt/pgdata", 0700) != 0 && errno != EEXIST) {
        fprintf(stderr, "[postgres18] mkdir /mnt/pgdata errno=%d\n", errno);
        return 3;
    }
    if (mkdir("/run", 0755) != 0 && errno != EEXIST) {
        fprintf(stderr, "[postgres18] mkdir /run errno=%d\n", errno);
        return 3;
    }
    if (mkdir("/run/pgsock", 0755) != 0 && errno != EEXIST) {
        fprintf(stderr, "[postgres18] mkdir /run/pgsock errno=%d\n", errno);
        return 3;
    }
    (void)chown("/mnt/pgdata", 1000, 1000);
    (void)chmod("/mnt/pgdata", 0700);
    (void)chown("/run/pgsock", 1000, 1000);
    (void)chmod("/run/pgsock", 0755);
    (void)chmod("/mnt/tmp", 01777);

    double t0 = mono_ms();

    /* Step A: initdb */
    pid_t init_pid = fork();
    if (init_pid < 0) return 4;
    if (init_pid == 0) {
        if (setresgid(1000, 1000, 1000) != 0 || setresuid(1000, 1000, 1000) != 0) {
            if (setgid(1000) != 0 || setuid(1000) != 0) _exit(124);
        }
        char *const argv[] = {
            "/usr/bin/initdb", "-D", "/mnt/pgdata",
            "--no-locale", "--encoding=UTF8", "-A", "trust", "-U", "postgres", NULL
        };
        execve("/usr/bin/initdb", argv, PG_ENVP);
        fprintf(stderr, "[postgres18] execve initdb errno=%d\n", errno);
        _exit(127);
    }
    int wst = 0;
    if (waitpid(init_pid, &wst, 0) != init_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[postgres18] initdb failed wstatus=0x%x\n", wst);
        return 5;
    }

    /* Step B: start postgres postmaster */
    pid_t pg_pid = fork();
    if (pg_pid < 0) return 6;
    if (pg_pid == 0) {
        if (setresgid(1000, 1000, 1000) != 0 || setresuid(1000, 1000, 1000) != 0) {
            if (setgid(1000) != 0 || setuid(1000) != 0) _exit(124);
        }
        char *const argv[] = {
            "/usr/bin/postgres",
            "-D", "/mnt/pgdata",
            "-k", "/run/pgsock",
            "-h", "127.0.0.1",
            "-p", "5432",
            "-c", "shared_buffers=4MB",
            "-c", "max_connections=8",
            "-c", "dynamic_shared_memory_type=mmap",
            "-c", "io_method=sync",
            "-c", "autovacuum=off",
            "-c", "max_wal_size=64MB",
            "-c", "min_wal_size=32MB",
            NULL
        };
        execve("/usr/bin/postgres", argv, PG_ENVP);
        fprintf(stderr, "[postgres18] execve postgres errno=%d\n", errno);
        _exit(127);
    }

    int ready = 0;
    for (int i = 0; i < 300; i++) {
        int st_check = 0;
        if (waitpid(pg_pid, &st_check, WNOHANG) == pg_pid) {
            fprintf(stderr, "[postgres18] postgres exited prematurely 0x%x\n", st_check);
            return 7;
        }
        char probe_buf[256];
        size_t probe_len = 0;
        char *const probe_argv[] = {
            "/usr/bin/psql", "-h", "127.0.0.1", "-p", "5432", "-U", "postgres", "-d", "postgres",
            "-At", "-c", "SELECT 1;", NULL
        };
        int prc = run_pg_cmd_capture(probe_argv, probe_buf, sizeof(probe_buf), &probe_len, 1);
        if (prc == 0 && strstr(probe_buf, "1") != NULL) {
            ready = 1;
            break;
        }
        usleep(20000);
    }
    if (!ready) {
        fprintf(stderr, "[postgres18] timeout waiting for postgres\n");
        kill(pg_pid, SIGTERM);
        waitpid(pg_pid, &wst, 0);
        return 8;
    }

    /* Step C: ACID SQL transaction */
    static const char SQL_TX[] =
        "SELECT version();\n"
        "BEGIN;\n"
        "CREATE TABLE accounts(id INT PRIMARY KEY, owner TEXT, balance INT);\n"
        "INSERT INTO accounts VALUES (1,'alice',1000),(2,'bob',500);\n"
        "UPDATE accounts SET balance=balance-200 WHERE id=1;\n"
        "UPDATE accounts SET balance=balance+200 WHERE id=2;\n"
        "COMMIT;\n"
        "SELECT id, owner, balance FROM accounts ORDER BY id;\n"
        "SELECT sum(balance) FROM accounts;\n";
    char sql_out[4096];
    size_t sql_out_len = 0;
    char *const psql_argv[] = {
        "/usr/bin/psql", "-h", "127.0.0.1", "-p", "5432", "-U", "postgres", "-d", "postgres",
        "-v", "ON_ERROR_STOP=1", "-At", "-c", (char *)SQL_TX, NULL
    };
    int qrc = run_pg_cmd_capture(psql_argv, sql_out, sizeof(sql_out), &sql_out_len, 0);
    if (qrc != 0 ||
        !strstr(sql_out, "PostgreSQL 18.7") ||
        !strstr(sql_out, "1|alice|800") ||
        !strstr(sql_out, "2|bob|700") ||
        !strstr(sql_out, "1500")) {
        fprintf(stderr, "[postgres18] psql failed rc=%d out=%s\n", qrc, sql_out);
        kill(pg_pid, SIGTERM);
        waitpid(pg_pid, &wst, 0);
        return 9;
    }

    /* Step D: clean checkpoint shutdown */
    if (kill(pg_pid, SIGTERM) != 0) return 10;
    if (waitpid(pg_pid, &wst, 0) != pg_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[postgres18] shutdown abnormal 0x%x\n", wst);
        return 11;
    }
    if (g_is_linux) sync();

    double t1 = mono_ms();
    emit_pass("postgres18", t1 - t0, "initdb+acid_tx+shutdown");
    return 0;
}
#endif

/* ========================= 3. Node.js 26 ========================= */
#if BENCH_TARGET == BENCH_NODE26
static char *const NODE_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/lib:/usr/lib",
    "HOST=127.0.0.1",
    "PORT=3000",
    "TZ=UTC",
    NULL
};

static int run_bench(void) {
    if (!g_is_linux) {
        if (wait_lexkernel_mnt("/mnt/usr/bin/node") != 0) return 1;
        if (wait_lexkernel_mnt("/mnt/server.js") != 0) return 1;
        if (wait_lexkernel_mnt("/mnt/client.js") != 0) return 1;
    }

    if (replace_with_symlink("/mnt/usr", "/usr") != 0) return 2;
    if (replace_with_symlink("/mnt/usr/lib", "/lib") != 0) return 2;
    if (replace_with_symlink("/mnt/etc", "/etc") != 0) return 2;
    if (replace_with_symlink("/mnt/tmp", "/tmp") != 0) return 2;
    if (g_is_linux) {
        (void)chmod("/mnt/tmp", 01777);
    }

    double t0 = mono_ms();

    pid_t srv_pid = fork();
    if (srv_pid < 0) return 3;
    if (srv_pid == 0) {
        char *const argv[] = { "/usr/bin/node", "/mnt/server.js", NULL };
        execve("/usr/bin/node", argv, NODE_ENVP);
        fprintf(stderr, "[node26] execve node server errno=%d\n", errno);
        _exit(127);
    }

    pid_t cli_pid = fork();
    if (cli_pid < 0) { kill(srv_pid, SIGKILL); return 4; }
    if (cli_pid == 0) {
        char *const argv[] = { "/usr/bin/node", "/mnt/client.js", NULL };
        execve("/usr/bin/node", argv, NODE_ENVP);
        fprintf(stderr, "[node26] execve node client errno=%d\n", errno);
        _exit(127);
    }

    int wst_cli = 0, wst_srv = 0;
    if (waitpid(cli_pid, &wst_cli, 0) != cli_pid || !WIFEXITED(wst_cli) || WEXITSTATUS(wst_cli) != 0) {
        fprintf(stderr, "[node26] node client failed: 0x%x\n", wst_cli);
        kill(srv_pid, SIGKILL);
        waitpid(srv_pid, &wst_srv, 0);
        return 5;
    }
    if (waitpid(srv_pid, &wst_srv, 0) != srv_pid || !WIFEXITED(wst_srv) || WEXITSTATUS(wst_srv) != 0) {
        fprintf(stderr, "[node26] node server failed: 0x%x\n", wst_srv);
        return 6;
    }
    if (g_is_linux) sync();

    double t1 = mono_ms();
    emit_pass("node26", t1 - t0, "jit=2500,hash=500");
    return 0;
}
#endif

/* ========================= 4. Rust tokio+axum+rustls+LexDB ========================= */
#if BENCH_TARGET == BENCH_RUST_TOKIO
static char *const LEXDB_ENVP_LEX[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/mnt/lexdb/usr/lib:/mnt/lexdb/lib:/lib:/usr/lib",
    "LXL_URING=0",
    "LXL_LEXRING=1",
    "LXL_HELPERS=0",
    "LEXDB_CACHE_MB=16",
    "LEXDB_SEG_KB=512",
    "LEXDB_CKPT_KB=256",
    "LEXDB_AUTOANALYZE=off",
    "LEXDB_MV_FOLD=off",
    NULL
};

static char *const LEXDB_ENVP_LINUX[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/mnt/lexdb/usr/lib:/mnt/lexdb/lib:/lib:/usr/lib",
    "LXL_URING=0",
    "LXL_LEXRING=0",
    "LXL_HELPERS=0",
    "LEXDB_CACHE_MB=16",
    "LEXDB_SEG_KB=512",
    "LEXDB_CKPT_KB=256",
    "LEXDB_AUTOANALYZE=off",
    "LEXDB_MV_FOLD=off",
    NULL
};

static char *const RUST_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/usr/lib:/lib",
    "TOKIO_WORKERS=6",
    "RUST_BENCH_REQS=1000",
    "SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt",
    NULL
};

static int run_bench(void) {
    if (!g_is_linux) {
        if (wait_lexkernel_mnt("/mnt/svc_rust/bin/rust_tokio_srv") != 0) return 1;
        if (wait_lexkernel_mnt("/mnt/lexdb/bin/lexdb") != 0) return 1;
    }
    if (mkdir("/mnt/db", 0755) != 0 && errno != EEXIST) return 2;
    if (prepare_linux_chroot("/mnt/svc_rust") != 0) return 2;
    setup_linux_cgroup("svc_rust_srv", 256ULL * 1024ULL * 1024ULL);
    setup_linux_cgroup("svc_rust_cli", 256ULL * 1024ULL * 1024ULL);

    double t0 = mono_ms();

    pid_t db_pid = fork();
    if (db_pid < 0) return 3;
    if (db_pid == 0) {
        char *const argv[] = { "/mnt/lexdb/bin/lexdb", "/mnt/db", "127.0.0.1:5432", NULL };
        execve("/mnt/lexdb/bin/lexdb", argv, g_is_linux ? LEXDB_ENVP_LINUX : LEXDB_ENVP_LEX);
        fprintf(stderr, "[rust_tokio] execve /mnt/lexdb/bin/lexdb errno=%d\n", errno);
        _exit(127);
    }

    usleep(50000);

    pid_t srv_pid = fork();
    if (srv_pid < 0) { kill(db_pid, SIGTERM); return 4; }
    if (srv_pid == 0) {
        if (apply_svc_ctx(6401, 1000, 1, 8080, 8443, 65536, 96, "/mnt/svc_rust", "svc_rust_srv") != 0) _exit(125);
        char *const argv[] = { "/bin/rust_tokio_srv", NULL };
        execve("/bin/rust_tokio_srv", argv, RUST_ENVP);
        fprintf(stderr, "[rust_tokio] execve srv errno=%d\n", errno);
        _exit(127);
    }

    pid_t cli_pid = fork();
    if (cli_pid < 0) { kill(srv_pid, SIGKILL); kill(db_pid, SIGTERM); return 5; }
    if (cli_pid == 0) {
        if (apply_svc_ctx(6402, 1001, 2, 0, 0, 65536, 96, "/mnt/svc_rust", "svc_rust_cli") != 0) _exit(125);
        char *const argv[] = { "/bin/rust_tokio_srv", "--client", NULL };
        execve("/bin/rust_tokio_srv", argv, RUST_ENVP);
        fprintf(stderr, "[rust_tokio] execve cli errno=%d\n", errno);
        _exit(127);
    }

    int wst = 0;
    if (waitpid(cli_pid, &wst, 0) != cli_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[rust_tokio] client failed: 0x%x\n", wst);
        kill(srv_pid, SIGKILL);
        kill(db_pid, SIGTERM);
        return 6;
    }
    if (waitpid(srv_pid, &wst, 0) != srv_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[rust_tokio] server failed: 0x%x\n", wst);
        kill(db_pid, SIGTERM);
        return 7;
    }
    kill(db_pid, SIGTERM);
    if (waitpid(db_pid, &wst, 0) != db_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[rust_tokio] lexdb failed: 0x%x\n", wst);
        return 8;
    }
    if (g_is_linux) sync();

    double t1 = mono_ms();
    emit_pass("rust_tokio", t1 - t0, "reqs=1000,tls13=500,lexdb=101");
    return 0;
}
#endif

/* ========================= 5. Ruby 3.4 --yjit ========================= */
#if BENCH_TARGET == BENCH_RUBY34_YJIT
static char *const RUBY_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/usr/lib:/lib",
    "SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt",
    "RUBY_WORKERS=8",
    "RUBY_CLIENT_CONCURRENCY=10",
    "RUBY_BENCH_REQS=800",
    NULL
};

static int run_bench(void) {
    if (!g_is_linux) {
        if (wait_lexkernel_mnt("/mnt/svc_ruby/usr/bin/ruby") != 0) return 1;
    }
    if (prepare_linux_chroot("/mnt/svc_ruby") != 0) return 2;
    setup_linux_cgroup("svc_ruby_srv", 256ULL * 1024ULL * 1024ULL);
    setup_linux_cgroup("svc_ruby_cli", 256ULL * 1024ULL * 1024ULL);

    double t0 = mono_ms();

    pid_t srv_pid = fork();
    if (srv_pid < 0) return 3;
    if (srv_pid == 0) {
        if (apply_svc_ctx(6501, 1000, 1, 8081, 8444, 65536, 96, "/mnt/svc_ruby", "svc_ruby_srv") != 0) _exit(125);
        char *const argv[] = {
            "/usr/bin/ruby", "--yjit", "--yjit-call-threshold=5", "--yjit-stats=quiet", "/app/app.rb", NULL
        };
        execve("/usr/bin/ruby", argv, RUBY_ENVP);
        fprintf(stderr, "[ruby34_yjit] execve srv errno=%d\n", errno);
        _exit(127);
    }

    pid_t cli_pid = fork();
    if (cli_pid < 0) { kill(srv_pid, SIGKILL); return 4; }
    if (cli_pid == 0) {
        if (apply_svc_ctx(6502, 1001, 2, 0, 0, 65536, 96, "/mnt/svc_ruby", "svc_ruby_cli") != 0) _exit(125);
        char *const argv[] = {
            "/usr/bin/ruby", "--yjit", "--yjit-call-threshold=5", "--yjit-stats=quiet", "/app/app.rb", "--client", NULL
        };
        execve("/usr/bin/ruby", argv, RUBY_ENVP);
        fprintf(stderr, "[ruby34_yjit] execve cli errno=%d\n", errno);
        _exit(127);
    }

    int wst = 0;
    if (waitpid(cli_pid, &wst, 0) != cli_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[ruby34_yjit] client failed: 0x%x\n", wst);
        kill(srv_pid, SIGKILL);
        return 5;
    }
    if (waitpid(srv_pid, &wst, 0) != srv_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[ruby34_yjit] server failed: 0x%x\n", wst);
        return 6;
    }
    if (g_is_linux) sync();

    double t1 = mono_ms();
    emit_pass("ruby34_yjit", t1 - t0, "reqs=800,tls13=400,yjit=1");
    return 0;
}
#endif

/* ========================= 6. Python 3.14 ========================= */
#if BENCH_TARGET == BENCH_PYTHON314
static char *const PY_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/usr/lib:/lib",
    "SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt",
    "PY_WORKERS=8",
    "PY_CLIENT_CONCURRENCY=12",
    NULL
};

static int run_bench(void) {
    if (!g_is_linux) {
        if (wait_lexkernel_mnt("/mnt/svc_py314/usr/bin/python3") != 0) return 1;
    }
    if (prepare_linux_chroot("/mnt/svc_py314") != 0) return 2;
    setup_linux_cgroup("svc_py_srv", 256ULL * 1024ULL * 1024ULL);
    setup_linux_cgroup("svc_py_cli", 256ULL * 1024ULL * 1024ULL);

    double t0 = mono_ms();

    pid_t srv_pid = fork();
    if (srv_pid < 0) return 3;
    if (srv_pid == 0) {
        if (apply_svc_ctx(6511, 1000, 1, 8082, 8445, 65536, 96, "/mnt/svc_py314", "svc_py_srv") != 0) _exit(125);
        char *const argv[] = { "/usr/bin/python3", "-u", "/app/app.py", NULL };
        execve("/usr/bin/python3", argv, PY_ENVP);
        fprintf(stderr, "[python314] execve srv errno=%d\n", errno);
        _exit(127);
    }

    pid_t cli_pid = fork();
    if (cli_pid < 0) { kill(srv_pid, SIGKILL); return 4; }
    if (cli_pid == 0) {
        if (apply_svc_ctx(6512, 1001, 2, 0, 0, 65536, 96, "/mnt/svc_py314", "svc_py_cli") != 0) _exit(125);
        char *const argv[] = { "/usr/bin/python3", "-u", "/app/app.py", "--client", NULL };
        execve("/usr/bin/python3", argv, PY_ENVP);
        fprintf(stderr, "[python314] execve cli errno=%d\n", errno);
        _exit(127);
    }

    int wst = 0;
    if (waitpid(cli_pid, &wst, 0) != cli_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[python314] client failed: 0x%x\n", wst);
        kill(srv_pid, SIGKILL);
        return 5;
    }
    if (waitpid(srv_pid, &wst, 0) != srv_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[python314] server failed: 0x%x\n", wst);
        return 6;
    }
    if (g_is_linux) sync();

    double t1 = mono_ms();
    emit_pass("python314", t1 - t0, "reqs=200,tls13=100,sqlite=50");
    return 0;
}
#endif

/* ========================= 7. OpenJDK 21 LTS ========================= */
#if BENCH_TARGET == BENCH_OPENJDK21
static char *const LEXDB_ENVP_LEX[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/mnt/lexdb/usr/lib:/mnt/lexdb/lib:/lib:/usr/lib",
    "LXL_URING=0",
    "LXL_LEXRING=1",
    "LXL_HELPERS=0",
    "LEXDB_CACHE_MB=16",
    "LEXDB_SEG_KB=512",
    "LEXDB_CKPT_KB=256",
    "LEXDB_AUTOANALYZE=off",
    "LEXDB_MV_FOLD=off",
    NULL
};

static char *const LEXDB_ENVP_LINUX[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/mnt/lexdb/usr/lib:/mnt/lexdb/lib:/lib:/usr/lib",
    "LXL_URING=0",
    "LXL_LEXRING=0",
    "LXL_HELPERS=0",
    "LEXDB_CACHE_MB=16",
    "LEXDB_SEG_KB=512",
    "LEXDB_CKPT_KB=256",
    "LEXDB_AUTOANALYZE=off",
    "LEXDB_MV_FOLD=off",
    NULL
};

static char *const JAVA_ENVP[] = {
    "PATH=/usr/lib/jvm/java-21-openjdk/bin:/bin:/usr/bin",
    "HOME=/tmp",
    "JAVA_HOME=/usr/lib/jvm/java-21-openjdk",
    "LD_LIBRARY_PATH=/usr/lib/jvm/java-21-openjdk/lib:/usr/lib/jvm/java-21-openjdk/lib/server:/usr/lib:/lib",
    "SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt",
    NULL
};

static int run_bench(void) {
    if (!g_is_linux) {
        if (wait_lexkernel_mnt("/mnt/svc_java/usr/lib/jvm/java-21-openjdk/bin/java") != 0) return 1;
        if (wait_lexkernel_mnt("/mnt/lexdb/bin/lexdb") != 0) return 1;
    }
    if (mkdir("/mnt/db", 0755) != 0 && errno != EEXIST) return 2;
    if (prepare_linux_chroot("/mnt/svc_java") != 0) return 2;
    setup_linux_cgroup("svc_java_srv", 512ULL * 1024ULL * 1024ULL);
    setup_linux_cgroup("svc_java_cli", 512ULL * 1024ULL * 1024ULL);

    double t0 = mono_ms();

    pid_t db_pid = fork();
    if (db_pid < 0) return 3;
    if (db_pid == 0) {
        char *const argv[] = { "/mnt/lexdb/bin/lexdb", "/mnt/db", "127.0.0.1:5432", NULL };
        execve("/mnt/lexdb/bin/lexdb", argv, g_is_linux ? LEXDB_ENVP_LINUX : LEXDB_ENVP_LEX);
        fprintf(stderr, "[openjdk21] execve /mnt/lexdb/bin/lexdb errno=%d\n", errno);
        _exit(127);
    }

    usleep(50000);

    pid_t srv_pid = fork();
    if (srv_pid < 0) { kill(db_pid, SIGTERM); return 4; }
    if (srv_pid == 0) {
        if (apply_svc_ctx(6601, 1000, 1, 8083, 8446, 131072, 160, "/mnt/svc_java", "svc_java_srv") != 0) _exit(125);
        char *const argv[] = {
            "/usr/lib/jvm/java-21-openjdk/bin/java", "-XX:+ErrorFileToStderr", "-XX:+UseG1GC",
            "-cp", "/app/app.jar", "App", NULL
        };
        execve("/usr/lib/jvm/java-21-openjdk/bin/java", argv, JAVA_ENVP);
        fprintf(stderr, "[openjdk21] execve java srv errno=%d\n", errno);
        _exit(127);
    }

    pid_t cli_pid = fork();
    if (cli_pid < 0) { kill(srv_pid, SIGKILL); kill(db_pid, SIGTERM); return 5; }
    if (cli_pid == 0) {
        if (apply_svc_ctx(6602, 1001, 2, 0, 0, 131072, 160, "/mnt/svc_java", "svc_java_cli") != 0) _exit(125);
        char *const argv[] = {
            "/usr/lib/jvm/java-21-openjdk/bin/java", "-XX:+ErrorFileToStderr", "-XX:+UseG1GC",
            "-cp", "/app/app.jar", "App", "--client", NULL
        };
        execve("/usr/lib/jvm/java-21-openjdk/bin/java", argv, JAVA_ENVP);
        fprintf(stderr, "[openjdk21] execve java cli errno=%d\n", errno);
        _exit(127);
    }

    int wst = 0;
    if (waitpid(cli_pid, &wst, 0) != cli_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[openjdk21] client failed: 0x%x\n", wst);
        dump_ffdc_if_lex();
        kill(srv_pid, SIGKILL);
        kill(db_pid, SIGTERM);
        return 6;
    }
    if (waitpid(srv_pid, &wst, 0) != srv_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[openjdk21] server failed: 0x%x\n", wst);
        kill(db_pid, SIGTERM);
        return 7;
    }
    kill(db_pid, SIGTERM);
    if (waitpid(db_pid, &wst, 0) != db_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[openjdk21] lexdb failed: 0x%x\n", wst);
        return 8;
    }
    if (g_is_linux) sync();

    double t1 = mono_ms();
    emit_pass("openjdk21", t1 - t0, "reqs=1000,tls13=500,npe=240,lexdb=61");
    return 0;
}
#endif

/* ========================= 8. .NET 10 Kestrel ========================= */
#if BENCH_TARGET == BENCH_DOTNET10
static char *const DOTNET_ENVP[] = {
    "PATH=/app:/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/app:/usr/lib:/lib",
    "SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt",
    "DOTNET_EnableDiagnostics=0",
    "DOTNET_CLI_TELEMETRY_OPTOUT=1",
    NULL
};

static int run_bench(void) {
    if (!g_is_linux) {
        if (wait_lexkernel_mnt("/mnt/svc_dotnet/app/dotnet10_kestrel_srv") != 0) return 1;
    }
    if (prepare_linux_chroot("/mnt/svc_dotnet") != 0) return 2;
    setup_linux_cgroup("svc_dotnet_srv", 512ULL * 1024ULL * 1024ULL);
    setup_linux_cgroup("svc_dotnet_cli", 512ULL * 1024ULL * 1024ULL);

    double t0 = mono_ms();

    pid_t srv_pid = fork();
    if (srv_pid < 0) return 3;
    if (srv_pid == 0) {
        if (apply_svc_ctx(6701, 1000, 1, 8084, 8447, 131072, 192, "/mnt/svc_dotnet", "svc_dotnet_srv") != 0) _exit(125);
        char *const argv[] = { "/app/dotnet10_kestrel_srv", NULL };
        execve("/app/dotnet10_kestrel_srv", argv, DOTNET_ENVP);
        fprintf(stderr, "[dotnet10] execve srv errno=%d\n", errno);
        _exit(127);
    }

    pid_t cli_pid = fork();
    if (cli_pid < 0) { kill(srv_pid, SIGKILL); return 4; }
    if (cli_pid == 0) {
        if (apply_svc_ctx(6702, 1001, 2, 0, 0, 131072, 192, "/mnt/svc_dotnet", "svc_dotnet_cli") != 0) _exit(125);
        char *const argv[] = { "/app/dotnet10_kestrel_srv", "--client", NULL };
        execve("/app/dotnet10_kestrel_srv", argv, DOTNET_ENVP);
        fprintf(stderr, "[dotnet10] execve cli errno=%d\n", errno);
        _exit(127);
    }

    int srv_done = 0, cli_done = 0;
    while (!srv_done || !cli_done) {
        int wst = 0;
        pid_t p = waitpid(-1, &wst, 0);
        if (p < 0) {
            if (errno == EINTR) continue;
            return 5;
        }
        if (p == cli_pid) {
            cli_done = 1;
            if (!WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
                fprintf(stderr, "[dotnet10] client failed: 0x%x\n", wst);
                dump_ffdc_if_lex();
                if (!srv_done) { kill(srv_pid, SIGKILL); waitpid(srv_pid, &wst, 0); }
                return 6;
            }
        } else if (p == srv_pid) {
            srv_done = 1;
            if (!WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
                fprintf(stderr, "[dotnet10] server failed: 0x%x\n", wst);
                dump_ffdc_if_lex();
                if (!cli_done) { kill(cli_pid, SIGKILL); waitpid(cli_pid, &wst, 0); }
                return 7;
            }
        }
    }
    if (g_is_linux) sync();

    double t1 = mono_ms();
    emit_pass("dotnet10", t1 - t0, "reqs=1000,tls13=500,ext4=50");
    return 0;
}
#endif

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    struct utsname uts;
    memset(&uts, 0, sizeof(uts));
    g_is_linux = (uname(&uts) == 0 && strcmp(uts.sysname, "Linux") == 0);

    if (g_is_linux) {
        if (init_linux_guest() != 0) {
            return exit_guest(1);
        }
    }

    int rc = run_bench();
    return exit_guest(rc);
}
"""


# ---------------------------------------------------------------------------
# Artifact Builders & VM Runners
# ---------------------------------------------------------------------------

@dataclass
class BenchBundle:
    name: str
    smp: int
    mem_mb: int
    timeout: int
    master_ext4: Path
    lex_iso: Path
    linux_initrd: Path
    required_markers: tuple[str, ...]


def compile_launcher(bench_macro: str, out_elf: Path, src_path: Path) -> Path:
    e2e.run_checked([
        e2e.MUSL_GCC,
        "-static",
        "-O2",
        "-Wall",
        "-Wextra",
        "-Werror",
        f"-DBENCH_TARGET={bench_macro}",
        str(src_path),
        "-o",
        str(out_elf),
    ])
    return out_elf


def build_initrd_tar_and_cpio(
    work_dir: Path,
    launcher_elf: Path,
    files: dict[str, tuple[bytes, int]],
    symlinks: dict[str, str],
) -> tuple[Path, Path]:
    """Build both LexKernel initrd.tar (USTAR) and Linux initrd.cpio.gz with identical files."""
    tar_path = work_dir / "initrd.tar"
    with tarfile.open(tar_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        for rel, (data, mode) in sorted(files.items()):
            e2e.add_tar_bytes(tf, rel, data, mode)
        for rel, target in sorted(symlinks.items()):
            e2e.add_tar_symlink(tf, rel, target)

    # Linux initramfs cpio.gz: include /init + minimal mountpoint dirs + parent dirs of files/symlinks
    dirs: set[str] = {"proc", "sys", "dev", "run", "mnt"}
    for rel in list(files.keys()) + list(symlinks.keys()):
        parts = Path(rel).parts[:-1]
        for i in range(1, len(parts) + 1):
            dirs.add("/".join(parts[:i]))

    entries: list[tuple[str, int, bytes]] = [
        ("init", 0o100755, launcher_elf.read_bytes()),
    ]
    for d in sorted(dirs):
        entries.append((d, 0o040755, b""))
    for rel, (data, mode) in sorted(files.items()):
        entries.append((rel, 0o100000 | mode, data))
    for rel, target in sorted(symlinks.items()):
        entries.append((rel, 0o120777, target.encode("utf-8")))

    cpio_path = work_dir / "linux_initrd.cpio.gz"
    cpio_path.write_bytes(rvl.build_cpio_newc_gz(entries))
    return tar_path, cpio_path


def make_lex_iso(
    work_dir: Path,
    kernel_elf: Path,
    lexfsd_elf: Path,
    launcher_elf: Path,
    launcher_name: str,
    initrd_tar: Path | None,
) -> Path:
    extra: list[tuple[Path, str]] = [(launcher_elf, launcher_name)]
    if initrd_tar is not None:
        extra.append((initrd_tar, "initrd"))
    return rvl.build_lexkernel_iso(
        work_dir / "lex_iso",
        kernel_elf,
        lexfsd_elf,
        "lexfsd",
        extra_modules=extra,
    )


def build_go127_bundle(work_dir: Path, kernel_elf: Path, lexfsd_elf: Path, launcher_src: Path) -> BenchBundle:
    print("  [Build go127] Compiling unmodified Go 1.27.4 server + Go 1.27.4 client onto ext4...")
    work_dir.mkdir(parents=True, exist_ok=True)
    ext4_root = work_dir / "ext4_root"
    ext4_root.mkdir(parents=True, exist_ok=True)

    go_srv = ext4_root / "go_server"
    e2e.run_checked(
        [tss.GO_BIN, "build", "-o", str(go_srv), "."],
        cwd=KERNEL_POC / "apps" / "go_server",
        env={"CGO_ENABLED": "0", "GOOS": "linux", "GOARCH": "amd64"},
    )
    os.chmod(go_srv, 0o755)

    cli_src_dir = work_dir / "go_client_src"
    cli_src_dir.mkdir(parents=True, exist_ok=True)
    (cli_src_dir / "go.mod").write_text("module go_bench_client\n\ngo 1.27\n")
    (cli_src_dir / "main.go").write_text(GO127_CLIENT_GO)
    go_cli = ext4_root / "go_client"
    e2e.run_checked(
        [tss.GO_BIN, "build", "-o", str(go_cli), "."],
        cwd=cli_src_dir,
        env={"CGO_ENABLED": "0", "GOOS": "linux", "GOARCH": "amd64"},
    )
    os.chmod(go_cli, 0o755)

    master_ext4 = work_dir / "master.img"
    tlang.build_ext4_image_from_dir(ext4_root, master_ext4, size_mb=64, label="b_go127")

    launcher_elf = compile_launcher("BENCH_GO127", work_dir / "bench_go127.elf", launcher_src)
    lex_iso = make_lex_iso(work_dir, kernel_elf, lexfsd_elf, launcher_elf, "bench_go127", None)

    linux_initrd = work_dir / "linux_initrd.cpio.gz"
    linux_initrd.write_bytes(rvl.build_cpio_newc_gz([("init", 0o100755, launcher_elf.read_bytes())]))

    return BenchBundle(
        name="go127",
        smp=4,
        mem_mb=1024,
        timeout=60,
        master_ext4=master_ext4,
        lex_iso=lex_iso,
        linux_initrd=linux_initrd,
        required_markers=(
            "GO127_BENCH_CLIENT_PASS total=25000 ok=25000",
            "[go_server] shutdown complete",
        ),
    )


def build_postgres18_bundle(work_dir: Path, kernel_elf: Path, lexfsd_elf: Path, launcher_src: Path) -> BenchBundle:
    print("  [Build postgres18] Packaging unmodified PostgreSQL 18.7 (initdb + postgres + psql) onto ext4...")
    work_dir.mkdir(parents=True, exist_ok=True)
    ext4_root = work_dir / "ext4_root"
    ext4_root.mkdir(parents=True, exist_ok=True)

    pg_bins = [Path("/usr/bin/initdb"), Path("/usr/bin/postgres"), Path("/usr/bin/psql")]
    for b in pg_bins:
        if not b.exists():
            raise RuntimeError(f"Missing host PostgreSQL binary: {b}")

    bb_bin = work_dir / "lexell_busybox"
    e2e._compile_cached_lxl_bin(
        e2e.REPO_ROOT / "lexell" / "busybox" / "busybox.lxl",
        "lexell_busybox",
        bb_bin,
        [e2e.REPO_ROOT / "lexell" / "busybox" / "busybox.lxl", e2e.LXLC],
    )

    host_libs = e2e.collect_host_ldd_libs(pg_bins + [bb_bin])
    for d in ("usr/bin", "usr/lib", "usr/share", "lib64", "etc", "tmp"):
        (ext4_root / d).mkdir(parents=True, exist_ok=True)
    os.chmod(ext4_root / "tmp", 0o1777)

    for b in pg_bins:
        dst = ext4_root / "usr" / "bin" / b.name
        shutil.copy2(b, dst)
        os.chmod(dst, 0o755)

    shutil.copytree(Path("/usr/share/postgresql"), ext4_root / "usr" / "share" / "postgresql", symlinks=False)
    pg_lib_dir = ext4_root / "usr" / "lib" / "postgresql"
    pg_lib_dir.mkdir(parents=True, exist_ok=True)
    for so_path in Path("/usr/lib/postgresql").glob("*.so"):
        dst = pg_lib_dir / so_path.name
        shutil.copy2(so_path, dst)
        os.chmod(dst, 0o755)

    ld_linux_real: Path | None = None
    for arcname, real_path in sorted(host_libs.items()):
        if arcname.endswith("ld-linux-x86-64.so.2"):
            ld_linux_real = real_path
            dst = ext4_root / "usr" / "lib" / "ld-linux-x86-64.so.2"
        else:
            dst = ext4_root / arcname
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(real_path, dst)
        os.chmod(dst, 0o755)
    assert ld_linux_real is not None
    os.symlink("../usr/lib/ld-linux-x86-64.so.2", ext4_root / "lib64" / "ld-linux-x86-64.so.2")

    (ext4_root / "etc" / "passwd").write_text(
        "root:x:0:0:root:/root:/bin/sh\n"
        "postgres:x:1000:1000:PostgreSQL:/mnt/pgdata:/bin/sh\n"
    )
    (ext4_root / "etc" / "group").write_text("root:x:0:\npostgres:x:1000:\n")
    (ext4_root / "etc" / "hosts").write_text("127.0.0.1 localhost\n")
    (ext4_root / "etc" / "nsswitch.conf").write_text("passwd: files\ngroup: files\nhosts: files\n")

    master_ext4 = work_dir / "master.img"
    tlang.build_ext4_image_from_dir(ext4_root, master_ext4, size_mb=192, label="b_pg18")

    launcher_elf = compile_launcher("BENCH_POSTGRES18", work_dir / "bench_postgres18.elf", launcher_src)
    initrd_tar, linux_initrd = build_initrd_tar_and_cpio(
        work_dir,
        launcher_elf,
        files={
            "lib64/ld-linux-x86-64.so.2": (ld_linux_real.read_bytes(), 0o755),
            "bin/sh": (bb_bin.read_bytes(), 0o755),
        },
        symlinks={},
    )
    lex_iso = make_lex_iso(work_dir, kernel_elf, lexfsd_elf, launcher_elf, "bench_postgres18", initrd_tar)

    return BenchBundle(
        name="postgres18",
        smp=4,
        mem_mb=1024,
        timeout=90,
        master_ext4=master_ext4,
        lex_iso=lex_iso,
        linux_initrd=linux_initrd,
        required_markers=(
            "PostgreSQL 18.7",
            "1|alice|800",
            "2|bob|700",
            "1500",
        ),
    )


def build_node26_bundle(work_dir: Path, kernel_elf: Path, lexfsd_elf: Path, launcher_src: Path) -> BenchBundle:
    node_bin, node_ver = tss._find_host_node()
    print(f"  [Build node26] Packaging unmodified Node.js {node_ver} + server.js + client.js onto ext4...")
    work_dir.mkdir(parents=True, exist_ok=True)
    ext4_root = work_dir / "ext4_root"
    ext4_root.mkdir(parents=True, exist_ok=True)

    host_libs = e2e.collect_host_ldd_libs([node_bin])
    for d in ("usr/bin", "usr/lib", "lib64", "etc", "tmp"):
        (ext4_root / d).mkdir(parents=True, exist_ok=True)
    os.chmod(ext4_root / "tmp", 0o1777)

    dst_node = ext4_root / "usr" / "bin" / "node"
    shutil.copy2(node_bin, dst_node)
    os.chmod(dst_node, 0o755)

    ld_linux_real: Path | None = None
    for arcname, real_path in sorted(host_libs.items()):
        if arcname.endswith("ld-linux-x86-64.so.2"):
            ld_linux_real = real_path
            dst = ext4_root / "usr" / "lib" / "ld-linux-x86-64.so.2"
        else:
            dst = ext4_root / arcname
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(real_path, dst)
        os.chmod(dst, 0o755)
    assert ld_linux_real is not None
    os.symlink("../usr/lib/ld-linux-x86-64.so.2", ext4_root / "lib64" / "ld-linux-x86-64.so.2")

    (ext4_root / "etc" / "passwd").write_text("root:x:0:0:root:/root:/bin/sh\n")
    (ext4_root / "etc" / "group").write_text("root:x:0:\n")
    (ext4_root / "etc" / "hosts").write_text("127.0.0.1 localhost\n")

    shutil.copy2(KERNEL_POC / "apps" / "node_server" / "server.js", ext4_root / "server.js")
    os.chmod(ext4_root / "server.js", 0o644)
    (ext4_root / "client.js").write_text(NODE26_CLIENT_JS)
    os.chmod(ext4_root / "client.js", 0o644)

    master_ext4 = work_dir / "master.img"
    tlang.build_ext4_image_from_dir(ext4_root, master_ext4, size_mb=256, label="b_node26")

    launcher_elf = compile_launcher("BENCH_NODE26", work_dir / "bench_node26.elf", launcher_src)
    initrd_tar, linux_initrd = build_initrd_tar_and_cpio(
        work_dir,
        launcher_elf,
        files={"lib64/ld-linux-x86-64.so.2": (ld_linux_real.read_bytes(), 0o755)},
        symlinks={},
    )
    lex_iso = make_lex_iso(work_dir, kernel_elf, lexfsd_elf, launcher_elf, "bench_node26", initrd_tar)

    return BenchBundle(
        name="node26",
        smp=4,
        mem_mb=1536,
        timeout=90,
        master_ext4=master_ext4,
        lex_iso=lex_iso,
        linux_initrd=linux_initrd,
        required_markers=(
            "NODE26_BENCH_CLIENT_PASS jit=2500 hash=500",
            "[node_server] shutdown complete",
        ),
    )


def _stage_lexdb_on_ext4(ext4_root: Path, lexdb_bin: Path) -> None:
    lexdb_root = ext4_root / "lexdb"
    (lexdb_root / "bin").mkdir(parents=True, exist_ok=True)
    dst_bin = lexdb_root / "bin" / "lexdb"
    shutil.copy2(lexdb_bin, dst_bin)
    os.chmod(dst_bin, 0o755)
    lexdb_libs = e2e.collect_host_ldd_libs([lexdb_bin])
    for arcname, real_path in sorted(lexdb_libs.items()):
        if arcname.endswith("ld-linux-x86-64.so.2"):
            continue
        dst = lexdb_root / arcname
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(real_path, dst)
        os.chmod(dst, 0o755)


def _minimal_initrd_entries(ld_linux_real: Path) -> tuple[dict[str, tuple[bytes, int]], dict[str, str]]:
    files = {
        "etc/passwd": (b"root:x:0:0:root:/root:/bin/sh\n", 0o644),
        "etc/group": (b"root:x:0:\n", 0o644),
        "usr/lib/ld-linux-x86-64.so.2": (ld_linux_real.read_bytes(), 0o755),
    }
    symlinks = {"lib64/ld-linux-x86-64.so.2": "../usr/lib/ld-linux-x86-64.so.2"}
    return files, symlinks


def build_rust_tokio_bundle(
    work_dir: Path, kernel_elf: Path, lexfsd_elf: Path, launcher_src: Path, lexdb_bin: Path
) -> BenchBundle:
    print("  [Build rust_tokio] Packaging unmodified Rust (tokio+axum+rustls TLS 1.3) + LexDB onto ext4...")
    work_dir.mkdir(parents=True, exist_ok=True)
    ext4_root = work_dir / "ext4_root"
    svc_root = ext4_root / "svc_rust"
    tls_bundle = tlang.generate_tls13_bundle(work_dir / "tls", common_name="localhost")
    rust_bin = tlang.compile_rust_tokio_srv()
    _, ld_linux_real, _ = tlang.build_wave2_rootfs(
        svc_root,
        app_bins={"bin/rust_tokio_srv": rust_bin},
        tls_bundle=tls_bundle,
    )
    (svc_root / "sys").mkdir(parents=True, exist_ok=True)
    _stage_lexdb_on_ext4(ext4_root, lexdb_bin)

    master_ext4 = work_dir / "master.img"
    tlang.build_ext4_image_from_dir(ext4_root, master_ext4, size_mb=128, label="b_rust")

    launcher_elf = compile_launcher("BENCH_RUST_TOKIO", work_dir / "bench_rust.elf", launcher_src)
    files, symlinks = _minimal_initrd_entries(ld_linux_real)
    initrd_tar, linux_initrd = build_initrd_tar_and_cpio(work_dir, launcher_elf, files, symlinks)
    lex_iso = make_lex_iso(work_dir, kernel_elf, lexfsd_elf, launcher_elf, "bench_rust", initrd_tar)

    return BenchBundle(
        name="rust_tokio",
        smp=4,
        mem_mb=1024,
        timeout=90,
        master_ext4=master_ext4,
        lex_iso=lex_iso,
        linux_initrd=linux_initrd,
        required_markers=(
            "GATE64_RUST_CLIENT_PASS total=1000 ok=1000 http=500 https_tls13=500",
            "[rust_tokio_srv] clean shutdown",
        ),
    )


def build_ruby34_bundle(work_dir: Path, kernel_elf: Path, lexfsd_elf: Path, launcher_src: Path) -> BenchBundle:
    print("  [Build ruby34_yjit] Packaging unmodified Ruby 3.4 (--yjit) + OpenSSL TLS 1.3 onto ext4...")
    work_dir.mkdir(parents=True, exist_ok=True)
    ext4_root = work_dir / "ext4_root"
    svc_root = ext4_root / "svc_ruby"
    tls_bundle = tlang.generate_tls13_bundle(work_dir / "tls", common_name="localhost")
    _, ld_linux_real, _, _ = tlang.prepare_ruby_rootfs(svc_root, tls_bundle=tls_bundle)
    (svc_root / "sys").mkdir(parents=True, exist_ok=True)

    master_ext4 = work_dir / "master.img"
    tlang.build_ext4_image_from_dir(ext4_root, master_ext4, size_mb=128, label="b_ruby34")

    launcher_elf = compile_launcher("BENCH_RUBY34_YJIT", work_dir / "bench_ruby.elf", launcher_src)
    files, symlinks = _minimal_initrd_entries(ld_linux_real)
    initrd_tar, linux_initrd = build_initrd_tar_and_cpio(work_dir, launcher_elf, files, symlinks)
    lex_iso = make_lex_iso(work_dir, kernel_elf, lexfsd_elf, launcher_elf, "bench_ruby", initrd_tar)

    return BenchBundle(
        name="ruby34_yjit",
        smp=4,
        mem_mb=1024,
        timeout=90,
        master_ext4=master_ext4,
        lex_iso=lex_iso,
        linux_initrd=linux_initrd,
        required_markers=(
            "GATE65A_RUBY_CLIENT_PASS total=800 ok=800 http=400 https_tls13=400 flock=200 yjit_enabled=true",
            "[ruby_yjit_srv] clean shutdown",
        ),
    )


def build_python314_bundle(work_dir: Path, kernel_elf: Path, lexfsd_elf: Path, launcher_src: Path) -> BenchBundle:
    print("  [Build python314] Packaging unmodified Python 3.14.10 (asyncio + TLS 1.3 + sqlite3) onto ext4...")
    work_dir.mkdir(parents=True, exist_ok=True)
    ext4_root = work_dir / "ext4_root"
    svc_root = ext4_root / "svc_py314"
    tls_bundle = tlang.generate_tls13_bundle(work_dir / "tls", common_name="localhost")
    _, ld_linux_real, _, _ = tlang.prepare_python314_rootfs(svc_root, tls_bundle=tls_bundle)
    (svc_root / "sys").mkdir(parents=True, exist_ok=True)

    master_ext4 = work_dir / "master.img"
    tlang.build_ext4_image_from_dir(ext4_root, master_ext4, size_mb=160, label="b_py314")

    launcher_elf = compile_launcher("BENCH_PYTHON314", work_dir / "bench_py314.elf", launcher_src)
    files, symlinks = _minimal_initrd_entries(ld_linux_real)
    initrd_tar, linux_initrd = build_initrd_tar_and_cpio(work_dir, launcher_elf, files, symlinks)
    lex_iso = make_lex_iso(work_dir, kernel_elf, lexfsd_elf, launcher_elf, "bench_py314", initrd_tar)

    return BenchBundle(
        name="python314",
        smp=4,
        mem_mb=1024,
        timeout=90,
        master_ext4=master_ext4,
        lex_iso=lex_iso,
        linux_initrd=linux_initrd,
        required_markers=(
            "GATE65B_PYTHON_CLIENT_PASS total=200 ok=200 http=100 https_tls13=100 db_rows=50 python_version=3.14.",
            "[python314_srv] clean shutdown",
        ),
    )


def build_openjdk21_bundle(
    work_dir: Path, kernel_elf: Path, lexfsd_elf: Path, launcher_src: Path, lexdb_bin: Path
) -> BenchBundle:
    print("  [Build openjdk21] Packaging unmodified OpenJDK 21 LTS (jlink + PKCS12 + App.jar) + LexDB onto ext4...")
    work_dir.mkdir(parents=True, exist_ok=True)
    ext4_root = work_dir / "ext4_root"
    svc_root = ext4_root / "svc_java"
    tls_dir = work_dir / "tls"
    java_work = work_dir / "java_build"
    java_work.mkdir(parents=True, exist_ok=True)

    jar_path = tlang.compile_openjdk21_app(java_work)
    tls_bundle = tlang.generate_tls13_bundle(tls_dir, common_name="localhost")
    _, ld_linux_real, _ = tlang.prepare_openjdk21_rootfs(svc_root, java_work, tls_bundle, tls_dir, jar_path)
    (svc_root / "sys").mkdir(parents=True, exist_ok=True)
    _stage_lexdb_on_ext4(ext4_root, lexdb_bin)

    master_ext4 = work_dir / "master.img"
    tlang.build_ext4_image_from_dir(ext4_root, master_ext4, size_mb=192, label="b_java21")

    launcher_elf = compile_launcher("BENCH_OPENJDK21", work_dir / "bench_java21.elf", launcher_src)
    files, symlinks = _minimal_initrd_entries(ld_linux_real)
    initrd_tar, linux_initrd = build_initrd_tar_and_cpio(work_dir, launcher_elf, files, symlinks)
    lex_iso = make_lex_iso(work_dir, kernel_elf, lexfsd_elf, launcher_elf, "bench_java21", initrd_tar)

    return BenchBundle(
        name="openjdk21",
        smp=8,
        mem_mb=2048,
        timeout=120,
        master_ext4=master_ext4,
        lex_iso=lex_iso,
        linux_initrd=linux_initrd,
        required_markers=(
            "GATE66_JAVA21_CLIENT_PASS total=1000 ok=1000 http=500 https_tls13=500",
            "[openjdk21_srv] clean shutdown",
        ),
    )


def build_dotnet10_bundle(work_dir: Path, kernel_elf: Path, lexfsd_elf: Path, launcher_src: Path) -> BenchBundle:
    print("  [Build dotnet10] Packaging unmodified .NET 10.0.14 (CoreCLR + Kestrel TLS 1.3) onto ext4...")
    work_dir.mkdir(parents=True, exist_ok=True)
    ext4_root = work_dir / "ext4_root"
    svc_root = ext4_root / "svc_dotnet"
    tls_bundle = tlang.generate_tls13_bundle(work_dir / "tls", common_name="localhost")
    pub_dir = tlang.compile_dotnet10_kestrel_srv()
    _, ld_linux_real, _ = tlang.prepare_dotnet10_rootfs(svc_root, pub_dir, tls_bundle)
    (svc_root / "sys").mkdir(parents=True, exist_ok=True)

    master_ext4 = work_dir / "master.img"
    tlang.build_ext4_image_from_dir(ext4_root, master_ext4, size_mb=384, label="b_dotnet")

    launcher_elf = compile_launcher("BENCH_DOTNET10", work_dir / "bench_dotnet10.elf", launcher_src)
    files, symlinks = _minimal_initrd_entries(ld_linux_real)
    initrd_tar, linux_initrd = build_initrd_tar_and_cpio(work_dir, launcher_elf, files, symlinks)
    lex_iso = make_lex_iso(work_dir, kernel_elf, lexfsd_elf, launcher_elf, "bench_dotnet10", initrd_tar)

    return BenchBundle(
        name="dotnet10",
        smp=8,
        mem_mb=2048,
        timeout=120,
        master_ext4=master_ext4,
        lex_iso=lex_iso,
        linux_initrd=linux_initrd,
        required_markers=(
            "GATE67_DOTNET10_CLIENT_PASS total=1000 ok=1000 http=500 https_tls13=500 ext4_ops=50 server_gc=1",
            "[dotnet10_srv] clean shutdown",
        ),
    )


def clone_ext4_disk(src: Path, dst: Path) -> None:
    if dst.exists():
        dst.unlink()
    subprocess.run(["cp", "--sparse=always", "--reflink=auto", str(src), str(dst)], check=True)


def run_single_vm(
    bundle: BenchBundle,
    os_name: str,
    vmlinuz: Path,
    disk_path: Path,
) -> dict[str, float | int | str]:
    cmd = [
        e2e.QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", str(bundle.smp),
        "-m", f"{bundle.mem_mb}M",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-drive", f"file={disk_path},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
    ]
    if os_name == "lexkernel":
        cmd.extend([
            "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
            "-cdrom", str(bundle.lex_iso),
        ])
        expected_rc = 33
    else:
        cmd.extend([
            "-kernel", str(vmlinuz),
            "-initrd", str(bundle.linux_initrd),
            "-append", "console=ttyS0 quiet rdinit=/init panic=-1",
        ])
        expected_rc = 0

    t0 = time.perf_counter()
    try:
        res = subprocess.run(
            cmd,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=bundle.timeout,
            check=False,
        )
    except subprocess.TimeoutExpired as exc:
        out_s = (exc.stdout.decode("utf-8", errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")).replace("\r", "")
        err_s = (exc.stderr.decode("utf-8", errors="replace") if isinstance(exc.stderr, bytes) else (exc.stderr or "")).replace("\r", "")
        raise RuntimeError(f"[{bundle.name} / {os_name}] QEMU timed out after {bundle.timeout}s\n{out_s}\n[stderr]\n{err_s}") from exc
    total_vm_ms = (time.perf_counter() - t0) * 1000.0

    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")

    if res.returncode != expected_rc:
        raise RuntimeError(f"[{bundle.name} / {os_name}] QEMU exited rc={res.returncode} (expected {expected_rc})\n{log}")

    for marker in bundle.required_markers:
        if marker not in log:
            raise RuntimeError(f"[{bundle.name} / {os_name}] Missing marker {marker!r}\n{log}")

    m = re.search(
        r"^RUNTIME_BENCH_PASS\s+os=(\w+)\s+bench=(\w+)\s+workload_ms=([0-9.]+)\s+detail=(\S+)\s*$",
        log,
        re.MULTILINE,
    )
    if not m or m.group(1) != os_name or m.group(2) != bundle.name:
        raise RuntimeError(f"[{bundle.name} / {os_name}] Missing or mismatched RUNTIME_BENCH_PASS\n{log}")

    out: dict[str, float | int | str] = {
        "workload_ms": round(float(m.group(3)), 2),
        "total_vm_ms": round(total_vm_ms, 2),
        "detail": m.group(4),
    }
    if os_name == "lexkernel":
        tel_m = re.search(
            r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
            log,
            re.MULTILINE,
        )
        if tel_m:
            live_pages = int(tel_m.group(5))
            if live_pages > 64:
                raise RuntimeError(f"[{bundle.name} / lexkernel] leaked physical frames! live_pages={live_pages}\n{log}")
            out["live_pages"] = live_pages
    return out


def median_numeric(runs: list[dict[str, float | int | str]]) -> dict[str, float | int]:
    out: dict[str, float | int] = {}
    for k in ("workload_ms", "total_vm_ms"):
        vals = [float(r[k]) for r in runs]
        out[k] = round(float(statistics.median(vals)), 2)
    return out


def format_ratio(lex_ms: float, lin_ms: float) -> str:
    if lex_ms <= 0 or lin_ms <= 0:
        return "n/a"
    if lex_ms <= lin_ms:
        return f"**{lin_ms / lex_ms:.2f}× faster**"
    return f"{lex_ms / lin_ms:.2f}× slower"


def format_markdown_table(results: dict[str, object]) -> str:
    linux_rel = str(results.get("linux_release", "Linux"))
    runs_n = results.get("runs_per_bench", 3)
    benches: dict[str, dict] = results["benchmarks"]  # type: ignore[assignment]

    lines = [
        "",
        f"### Real-World Runtimes Head-to-Head KVM Benchmark (Median of {runs_n} Runs, Identical QEMU/KVM Hardware)",
        "",
        f"| Runtime Workload | VM Config | LexKernel Workload (ms) | Linux `{linux_rel}` Workload (ms) | Workload Delta | LexKernel Total VM (ms) | Linux `{linux_rel}` Total VM (ms) | Total VM Delta |",
        "|---|---|---:|---:|---|---:|---:|---|",
    ]
    for name in ALL_BENCHES:
        if name not in benches:
            continue
        b = benches[name]
        lex_m = b["lexkernel"]["median"]
        lin_m = b["linux"]["median"]
        label = BENCH_LABELS.get(name, name)
        cfg = f"{b['smp']} vCPU / {b['mem_mb']}M"
        w_delta = format_ratio(lex_m["workload_ms"], lin_m["workload_ms"])
        t_delta = format_ratio(lex_m["total_vm_ms"], lin_m["total_vm_ms"])
        lines.append(
            f"| {label} | {cfg} | {lex_m['workload_ms']:.1f} | {lin_m['workload_ms']:.1f} | {w_delta} "
            f"| {lex_m['total_vm_ms']:.1f} | {lin_m['total_vm_ms']:.1f} | {t_delta} |"
        )
    lines.append("")
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description="Real-World Runtimes Head-to-Head KVM Benchmark Suite (LexKernel vs Linux)")
    parser.add_argument(
        "--only",
        type=str,
        default=None,
        help=f"Comma-separated subset of benchmarks to run (available: {','.join(ALL_BENCHES)})",
    )
    parser.add_argument(
        "--runs",
        type=int,
        default=int(os.environ.get("BENCH_RUNS") or "3"),
        help="Number of runs per OS per benchmark (default: 3)",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=BENCH_DIR / "runtime_results_latest.json",
        help="Path to write JSON results (default: benchmarks/runtime_results_latest.json)",
    )
    args = parser.parse_args()

    if args.only:
        selected = [x.strip() for x in args.only.split(",") if x.strip()]
        unknown = [x for x in selected if x not in ALL_BENCHES]
        if unknown:
            print(f"ERROR: unknown benchmark(s): {unknown}. Available: {list(ALL_BENCHES)}", file=sys.stderr)
            return 2
    else:
        selected = list(ALL_BENCHES)

    if args.runs < 1:
        print("ERROR: --runs must be >= 1", file=sys.stderr)
        return 2

    vmlinuz = rvl.find_linux_vmlinuz()
    print(f"Using Linux kernel: {vmlinuz}")

    boost_mode = os.environ.get("LXL_BOOST", "off").lower()
    restore_boost = False
    if boost_mode == "off" and rvl.BOOST_FILE.exists():
        if rvl.read_sysfs_str(rvl.BOOST_FILE) != "0":
            if rvl.CPU_BOOST_HELPER.exists():
                rc = subprocess.run(["sudo", "-n", str(rvl.CPU_BOOST_HELPER), "off"], check=False).returncode
                if rc == 0:
                    restore_boost = True
                else:
                    raise RuntimeError("Cannot turn CPU boost off; set LXL_BOOST=keep to override")
            else:
                raise RuntimeError(f"{rvl.CPU_BOOST_HELPER} missing; set LXL_BOOST=keep to override")

    bench_results: dict[str, object] = {}
    try:
        cpu_info = rvl.read_cpu_clock_info()
        print(
            f"Host CPU clock: boost={cpu_info['boost']} "
            f"max={cpu_info['clock_ghz']} GHz gov={cpu_info['scaling_governor']}"
        )

        with tempfile.TemporaryDirectory(prefix="lexell-runtimes-vs-linux-") as td:
            tmpdir = Path(td)
            print("Building LexellKernel + lexfsd...")
            kbuild = tlang.build_kernel_and_lexfsd(tmpdir)
            kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"
            lexfsd_elf = kbuild / "iso_root" / "boot" / "lexfsd.elf"

            launcher_src = tmpdir / "runtime_bench_launcher.c"
            launcher_src.write_text(RUNTIME_BENCH_LAUNCHER_C)

            lexdb_bin: Path | None = None
            if any(b in selected for b in ("rust_tokio", "openjdk21")):
                lexdb_watch = list((e2e.REPO_ROOT / "lexell" / "cmd").glob("lexdb*.lxl")) + [e2e.LXLC]
                lexdb_bin = e2e._compile_cached_lxl_bin(
                    e2e.REPO_ROOT / "lexell" / "cmd" / "lexdb.lxl",
                    "lexdb",
                    tmpdir / "lexdb",
                    lexdb_watch,
                )

            for name in selected:
                print(f"\n=== [{name}] {BENCH_LABELS[name]} ({args.runs} runs/OS) ===")
                bdir = tmpdir / f"bench_{name}"
                if name == "go127":
                    bundle = build_go127_bundle(bdir, kernel_elf, lexfsd_elf, launcher_src)
                elif name == "postgres18":
                    bundle = build_postgres18_bundle(bdir, kernel_elf, lexfsd_elf, launcher_src)
                elif name == "node26":
                    bundle = build_node26_bundle(bdir, kernel_elf, lexfsd_elf, launcher_src)
                elif name == "rust_tokio":
                    assert lexdb_bin is not None
                    bundle = build_rust_tokio_bundle(bdir, kernel_elf, lexfsd_elf, launcher_src, lexdb_bin)
                elif name == "ruby34_yjit":
                    bundle = build_ruby34_bundle(bdir, kernel_elf, lexfsd_elf, launcher_src)
                elif name == "python314":
                    bundle = build_python314_bundle(bdir, kernel_elf, lexfsd_elf, launcher_src)
                elif name == "openjdk21":
                    assert lexdb_bin is not None
                    bundle = build_openjdk21_bundle(bdir, kernel_elf, lexfsd_elf, launcher_src, lexdb_bin)
                elif name == "dotnet10":
                    bundle = build_dotnet10_bundle(bdir, kernel_elf, lexfsd_elf, launcher_src)
                else:
                    raise RuntimeError(f"Unhandled benchmark: {name}")

                lex_runs: list[dict[str, float | int | str]] = []
                lin_runs: list[dict[str, float | int | str]] = []
                run_disk = bdir / "run_disk.img"

                for r in range(args.runs):
                    clone_ext4_disk(bundle.master_ext4, run_disk)
                    lres = run_single_vm(bundle, "lexkernel", vmlinuz, run_disk)
                    if r == 0:
                        tlang.run_e2fsck(run_disk, f"{name}/lexkernel")
                    lex_runs.append(lres)
                    print(
                        f"  LexKernel run {r + 1}/{args.runs}: workload={lres['workload_ms']:.1f} ms "
                        f"total_vm={lres['total_vm_ms']:.1f} ms"
                        + (f" live_pages={lres['live_pages']}" if "live_pages" in lres else "")
                    )

                    clone_ext4_disk(bundle.master_ext4, run_disk)
                    nres = run_single_vm(bundle, "linux", vmlinuz, run_disk)
                    lin_runs.append(nres)
                    print(
                        f"  Linux     run {r + 1}/{args.runs}: workload={nres['workload_ms']:.1f} ms "
                        f"total_vm={nres['total_vm_ms']:.1f} ms"
                    )

                if run_disk.exists():
                    run_disk.unlink()

                lex_med = median_numeric(lex_runs)
                lin_med = median_numeric(lin_runs)
                bench_results[name] = {
                    "label": BENCH_LABELS[name],
                    "smp": bundle.smp,
                    "mem_mb": bundle.mem_mb,
                    "lexkernel": {"runs": lex_runs, "median": lex_med},
                    "linux": {"runs": lin_runs, "median": lin_med},
                }
                print(
                    f"  => Median [{name}]: "
                    f"workload LexKernel={lex_med['workload_ms']:.1f}ms vs Linux={lin_med['workload_ms']:.1f}ms | "
                    f"total_vm LexKernel={lex_med['total_vm_ms']:.1f}ms vs Linux={lin_med['total_vm_ms']:.1f}ms"
                )
    finally:
        if restore_boost:
            subprocess.run(["sudo", "-n", str(rvl.CPU_BOOST_HELPER), "on"], check=False)

    qemu_ver = subprocess.run([e2e.QEMU, "--version"], capture_output=True, text=True, check=False).stdout.splitlines()[0]
    results = {
        "timestamp_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "host_linux_vmlinuz": str(vmlinuz),
        "linux_release": vmlinuz.parent.name,
        "qemu_version": qemu_ver,
        "qemu_base_args": (
            "-enable-kvm -cpu host -smp <N> -m <M>M -serial stdio -no-reboot -display none -monitor none "
            "-drive file=<disk>,if=none,id=nvm,format=raw "
            "-device virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on"
        ),
        "cpu_clock": cpu_info,
        "runs_per_bench": args.runs,
        "benchmarks": bench_results,
    }

    args.output.write_text(json.dumps(results, indent=2) + "\n")
    print(f"\nSaved runtime benchmark results to {args.output}")
    print(format_markdown_table(results))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
