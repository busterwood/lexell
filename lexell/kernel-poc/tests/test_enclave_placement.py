#!/usr/bin/env python3
"""Live KVM verification of Declarative EnclaveTag PlacementHint (HiperDispatch Cache-Coupling Policy).

Verifies:
  1. SYS_LEXELL_SET_ENCLAVE (1452) encoding & /proc introspection:
     - Sets PLACE_PACK_CACHE (0x4), PLACE_SPREAD_BW (0x8), PLACE_ISOLATE_REACTOR (0xc), PLACE_AUTO (0x0)
     - /proc/self/enclave reports placement=packed|spread|reactor|auto
     - /proc/self/status reports Placement:\tpacked|spread|reactor|auto
     - setpriority() / nice & ioprio_set() preserve existing placement bits while updating qosClass
  2. Live 2-Node NUMA -smp 8 (2x4 cores) KVM test:
     - PLACE_PACK_CACHE packs 3 concurrent threads strictly inside the caller's NUMA node (Node 0)
     - PLACE_SPREAD_BW spreads 4 concurrent threads across BOTH NUMA nodes (Node 0 + Node 1)
  3. Live 4-vCPU KVM test:
     - PLACE_ISOLATE_REACTOR from Core 0 keeps Core 0 clear and offloads workers onto AP cores {1,2,3}
     - PLACE_SPREAD_BW execve migrates cleanly off Core 0 onto an AP core (preserving placement=spread),
       then switching to PLACE_ISOLATE_REACTOR keeps BOTH the AP reactor core AND Service Core 0
       completely clear while offloading 4 workers onto sibling App Cores
  4. Strict invariants on every run:
     - live_pages == 22 and e2fsck -fn == 0
"""

from __future__ import annotations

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

PLACEMENT_TEST_C = r"""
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

#define ENCLAVE_F_TRACE        (1u << 1)
#define PLACE_SHIFT            2u
#define PLACE_AUTO             0u
#define PLACE_PACK_CACHE       1u
#define PLACE_SPREAD_BW        2u
#define PLACE_ISOLATE_REACTOR  3u

static int cur_cpu(void) {
    unsigned cpu = 0, node = 0;
    if (syscall(SYS_getcpu, &cpu, &node, NULL) != 0) return -1;
    return (int)cpu;
}

static int read_text(const char *path, char *buf, size_t cap) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    ssize_t n = read(fd, buf, cap - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    return (int)n;
}

static int wait_for_lexfs(void) {
    for (int i = 0; i < 200; i++) {
        struct stat st;
        if (stat("/mnt/ready.txt", &st) == 0) return 0;
        struct timespec ts = {0, 10000000L};
        nanosleep(&ts, NULL);
    }
    return -1;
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

static int popcount32(uint32_t x) {
    int n = 0;
    while (x) {
        n += (int)(x & 1u);
        x >>= 1;
    }
    return n;
}

static int spawn_and_mask(int nthreads, uint32_t *out_mask, int *out_cpus) {
    pthread_t ths[16];
    struct bar_arg args[16];
    volatile int ready = 0;
    volatile int release = 0;
    for (int i = 0; i < nthreads; i++) {
        args[i].cpu = -1;
        args[i].ready_cnt = &ready;
        args[i].release_flag = &release;
        if (pthread_create(&ths[i], NULL, bar_worker, &args[i]) != 0) return -1;
    }
    for (int tries = 0; tries < 5000 && __atomic_load_n(&ready, __ATOMIC_ACQUIRE) < nthreads; tries++) {
        struct timespec ts = {0, 1000000L};
        nanosleep(&ts, NULL);
    }
    __atomic_store_n(&release, 1, __ATOMIC_RELEASE);
    uint32_t m = 0;
    for (int i = 0; i < nthreads; i++) {
        pthread_join(ths[i], NULL);
        if (out_cpus) out_cpus[i] = args[i].cpu;
        if (args[i].cpu >= 0 && args[i].cpu < 32) m |= (1u << args[i].cpu);
    }
    *out_mask = m;
    return 0;
}

static int test_proc_and_priority_preservation(void) {
    const unsigned modes[4] = { PLACE_PACK_CACHE, PLACE_SPREAD_BW, PLACE_ISOLATE_REACTOR, PLACE_AUTO };
    const char *names[4]    = { "packed", "spread", "reactor", "auto" };
    char enc[1024], st[1024];

    for (int i = 0; i < 4; i++) {
        unsigned flags = (modes[i] << PLACE_SHIFT) | (i == 0 ? ENCLAVE_F_TRACE : 0u);
        if (syscall(SYS_LEXELL_SET_ENCLAVE, QOS_INTERACTIVE, 0, flags) != 0) {
            fprintf(stderr, "[place_test] FAIL set_enclave mode=%u errno=%d\n", modes[i], errno);
            return 1;
        }
        if (read_text("/proc/self/enclave", enc, sizeof(enc)) <= 0 ||
            read_text("/proc/self/status", st, sizeof(st)) <= 0) {
            fprintf(stderr, "[place_test] FAIL reading /proc/self/*\n");
            return 1;
        }
        char exp_enc[64], exp_st[64];
        snprintf(exp_enc, sizeof(exp_enc), "placement=%s\n", names[i]);
        snprintf(exp_st, sizeof(exp_st), "Placement:\t%s\n", names[i]);
        if (!strstr(enc, exp_enc) || !strstr(st, exp_st)) {
            fprintf(stderr, "[place_test] FAIL mismatch for %s:\n%s\n%s\n", names[i], enc, st);
            return 1;
        }
    }

    /* Verify setpriority() and ioprio_set() preserve placement=packed across qosClass changes */
    if (syscall(SYS_LEXELL_SET_ENCLAVE, QOS_INTERACTIVE, 0, (PLACE_PACK_CACHE << PLACE_SHIFT)) != 0) return 1;
    if (syscall(SYS_setpriority, 0, 0, 15) != 0) return 1;
    if (read_text("/proc/self/enclave", enc, sizeof(enc)) <= 0 ||
        !strstr(enc, "qos: 3 (batch-bg)\n") || !strstr(enc, "placement=packed\n")) {
        fprintf(stderr, "[place_test] FAIL setpriority(15) dropped placement=packed:\n%s\n", enc);
        return 1;
    }
    if (syscall(SYS_setpriority, 0, 0, -5) != 0) return 1;
    if (read_text("/proc/self/enclave", enc, sizeof(enc)) <= 0 ||
        !strstr(enc, "qos: 1 (latency-sla)\n") || !strstr(enc, "placement=packed\n")) {
        fprintf(stderr, "[place_test] FAIL setpriority(-5) dropped placement=packed:\n%s\n", enc);
        return 1;
    }
    if (syscall(SYS_ioprio_set, 1, 0, (3L << 13)) != 0) return 1;
    if (read_text("/proc/self/enclave", enc, sizeof(enc)) <= 0 ||
        !strstr(enc, "qos: 3 (batch-bg)\n") || !strstr(enc, "placement=packed\n")) {
        fprintf(stderr, "[place_test] FAIL ioprio_set dropped placement=packed:\n%s\n", enc);
        return 1;
    }
    /* Restore nice=0 + auto */
    if (syscall(SYS_setpriority, 0, 0, 0) != 0) return 1;
    if (syscall(SYS_LEXELL_SET_ENCLAVE, QOS_INTERACTIVE, 0, 0) != 0) return 1;
    printf("[place_test] PASS SYS_LEXELL_SET_ENCLAVE + /proc/self/enclave + setpriority/ioprio preservation\n");
    return 0;
}

static int run_reactor_ap_child(void) {
    int my_cpu = cur_cpu();
    char enc[1024];
    if (read_text("/proc/self/enclave", enc, sizeof(enc)) <= 0) {
        fprintf(stderr, "[place_test] FAIL reactor_ap read enclave\n");
        return 41;
    }
    if (my_cpu <= 0) {
        fprintf(stderr, "[place_test] FAIL PLACE_SPREAD_BW exec did not migrate off Core 0 (cpu=%d)\n", my_cpu);
        return 42;
    }
    if (!strstr(enc, "placement=spread\n")) {
        fprintf(stderr, "[place_test] FAIL MIGRATE_EXEC did not preserve placement=spread:\n%s\n", enc);
        return 43;
    }
    if (syscall(SYS_LEXELL_SET_ENCLAVE, QOS_INTERACTIVE, 0, (PLACE_ISOLATE_REACTOR << PLACE_SHIFT)) != 0) {
        fprintf(stderr, "[place_test] FAIL reactor_ap set_enclave errno=%d\n", errno);
        return 44;
    }
    if (read_text("/proc/self/enclave", enc, sizeof(enc)) <= 0 || !strstr(enc, "placement=reactor\n")) {
        fprintf(stderr, "[place_test] FAIL reactor_ap enclave missing placement=reactor:\n%s\n", enc);
        return 45;
    }
    uint32_t mask = 0;
    int cpus[4] = {-1, -1, -1, -1};
    if (spawn_and_mask(4, &mask, cpus) != 0) return 46;
    uint32_t expected = 0x0fu & ~1u & ~(1u << my_cpu);
    if ((mask & (1u << my_cpu)) != 0 || (mask & 1u) != 0 || mask != expected) {
        fprintf(stderr, "[place_test] FAIL reactor_ap mask=0x%x expected=0x%x reactor_cpu=%d cpus=[%d,%d,%d,%d]\n",
                mask, expected, my_cpu, cpus[0], cpus[1], cpus[2], cpus[3]);
        return 47;
    }
    printf("[place_test] PASS AP-core PLACE_ISOLATE_REACTOR (reactor_cpu=%d workers=[%d,%d,%d,%d] mask=0x%x)\n",
           my_cpu, cpus[0], cpus[1], cpus[2], cpus[3], mask);
    return 0;
}

static int run_numa8_mode(void) {
    char lk[2048];
    if (read_text("/proc/lexkernel", lk, sizeof(lk)) <= 0 ||
        !strstr(lk, "cpus=8 ") || !strstr(lk, "numa_nodes=2")) {
        fprintf(stderr, "[place_test] FAIL expected cpus=8 numa_nodes=2:\n%s\n", lk);
        return 1;
    }
    if (test_proc_and_priority_preservation() != 0) return 1;

    /* 1. PLACE_PACK_CACHE: 3 threads spawned from Core 0 (Node 0) must stay strictly on Node 0 (cores 0..3) */
    pid_t p1 = fork();
    if (p1 < 0) return 1;
    if (p1 == 0) {
        if (syscall(SYS_LEXELL_SET_ENCLAVE, QOS_INTERACTIVE, 0, (PLACE_PACK_CACHE << PLACE_SHIFT)) != 0) _exit(10);
        uint32_t mask = 0;
        int cpus[3] = {-1, -1, -1};
        if (spawn_and_mask(3, &mask, cpus) != 0) _exit(11);
        if ((mask & 0xf0u) != 0 || popcount32(mask & 0x0fu) != 3) {
            fprintf(stderr, "[place_test] FAIL PACK_CACHE leaked to Node 1: mask=0x%x cpus=[%d,%d,%d]\n",
                    mask, cpus[0], cpus[1], cpus[2]);
            _exit(12);
        }
        printf("[place_test] PASS 2-NUMA-8 PLACE_PACK_CACHE: node0_only mask=0x%x cpus=[%d,%d,%d]\n",
               mask, cpus[0], cpus[1], cpus[2]);
        _exit(0);
    }
    int st = 0;
    if (waitpid(p1, &st, 0) != p1 || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        fprintf(stderr, "[place_test] FAIL PACK_CACHE child status=0x%x\n", st);
        return 1;
    }

    /* 2. PLACE_SPREAD_BW: 4 threads spawned from Core 0 (Node 0) must spread across BOTH Node 0 & Node 1 */
    pid_t p2 = fork();
    if (p2 < 0) return 1;
    if (p2 == 0) {
        if (syscall(SYS_LEXELL_SET_ENCLAVE, QOS_INTERACTIVE, 0, (PLACE_SPREAD_BW << PLACE_SHIFT)) != 0) _exit(20);
        uint32_t mask = 0;
        int cpus[4] = {-1, -1, -1, -1};
        if (spawn_and_mask(4, &mask, cpus) != 0) _exit(21);
        int n0 = popcount32(mask & 0x0fu);
        int n1 = popcount32(mask & 0xf0u);
        if (n0 == 0 || n1 == 0 || popcount32(mask) != 4) {
            fprintf(stderr, "[place_test] FAIL SPREAD_BW did not span both NUMA nodes: mask=0x%x n0=%d n1=%d cpus=[%d,%d,%d,%d]\n",
                    mask, n0, n1, cpus[0], cpus[1], cpus[2], cpus[3]);
            _exit(22);
        }
        printf("[place_test] PASS 2-NUMA-8 PLACE_SPREAD_BW: both_nodes mask=0x%x (node0=%d node1=%d) cpus=[%d,%d,%d,%d]\n",
               mask, n0, n1, cpus[0], cpus[1], cpus[2], cpus[3]);
        _exit(0);
    }
    if (waitpid(p2, &st, 0) != p2 || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        fprintf(stderr, "[place_test] FAIL SPREAD_BW child status=0x%x\n", st);
        return 1;
    }

    printf("[place_test] ALL 2-NUMA-8 PLACEMENT CHECKS PASSED!\n");
    return 0;
}

static int run_reactor4_mode(void) {
    char lk[2048];
    if (read_text("/proc/lexkernel", lk, sizeof(lk)) <= 0 || !strstr(lk, "cpus=4 ")) {
        fprintf(stderr, "[place_test] FAIL expected cpus=4:\n%s\n", lk);
        return 1;
    }
    if (test_proc_and_priority_preservation() != 0) return 1;

    /* 1. Core-0 reactor offloads 3 workers onto AP cores {1,2,3} (0 on Core 0) */
    pid_t p1 = fork();
    if (p1 < 0) return 1;
    if (p1 == 0) {
        if (syscall(SYS_LEXELL_SET_ENCLAVE, QOS_INTERACTIVE, 0, (PLACE_ISOLATE_REACTOR << PLACE_SHIFT)) != 0) _exit(30);
        uint32_t mask = 0;
        int cpus[3] = {-1, -1, -1};
        if (spawn_and_mask(3, &mask, cpus) != 0) _exit(31);
        if ((mask & 1u) != 0 || mask != 0x0eu) {
            fprintf(stderr, "[place_test] FAIL Core-0 reactor mask=0x%x cpus=[%d,%d,%d]\n",
                    mask, cpus[0], cpus[1], cpus[2]);
            _exit(32);
        }
        printf("[place_test] PASS Core-0 PLACE_ISOLATE_REACTOR: mask=0x%x cpus=[%d,%d,%d]\n",
               mask, cpus[0], cpus[1], cpus[2]);
        _exit(0);
    }
    int st = 0;
    if (waitpid(p1, &st, 0) != p1 || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        fprintf(stderr, "[place_test] FAIL Core-0 reactor child status=0x%x\n", st);
        return 1;
    }

    /* 2. Fork+exec with PLACE_SPREAD_BW -> migrates cleanly to AP core, then tests PLACE_ISOLATE_REACTOR on AP */
    pid_t p2 = fork();
    if (p2 < 0) return 1;
    if (p2 == 0) {
        if (syscall(SYS_LEXELL_SET_ENCLAVE, QOS_INTERACTIVE, 0, (PLACE_SPREAD_BW << PLACE_SHIFT)) != 0) _exit(40);
        char *argv[] = { "/mnt/place_test", "--reactor-ap", NULL };
        char *envp[] = { NULL };
        execve("/mnt/place_test", argv, envp);
        fprintf(stderr, "[place_test] FAIL execve /mnt/place_test errno=%d\n", errno);
        _exit(49);
    }
    if (waitpid(p2, &st, 0) != p2 || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        fprintf(stderr, "[place_test] FAIL AP reactor child status=0x%x\n", st);
        return 1;
    }

    printf("[place_test] ALL 4-VCPU REACTOR PLACEMENT CHECKS PASSED!\n");
    return 0;
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    if (argc >= 2 && strcmp(argv[1], "--reactor-ap") == 0) {
        return run_reactor_ap_child();
    }
    if (wait_for_lexfs() != 0) {
        fprintf(stderr, "[place_test] FAIL /mnt/ready.txt did not appear\n");
        return 1;
    }
    char lk[2048];
    if (read_text("/proc/lexkernel", lk, sizeof(lk)) <= 0) {
        fprintf(stderr, "[place_test] FAIL read /proc/lexkernel\n");
        return 1;
    }
    if (strstr(lk, "cpus=8 ") && strstr(lk, "numa_nodes=2")) {
        return run_numa8_mode();
    }
    return run_reactor4_mode();
}
"""


def run_placement_kvm(tmpdir: Path, kbuild: Path, name: str, smp: int, extra_qemu: list[str], markers: tuple[str, ...]) -> None:
    cdir = tmpdir / name
    iso_root = cdir / "iso_root"
    boot_dir = iso_root / "boot"
    ext4_root = cdir / "ext4_root"
    boot_dir.mkdir(parents=True, exist_ok=True)
    ext4_root.mkdir(parents=True, exist_ok=True)
    (ext4_root / "ready.txt").write_text("ok\n")

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    test_c = cdir / "place_test.c"
    test_c.write_text(PLACEMENT_TEST_C)
    test_elf = boot_dir / "place_test.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(test_c), "-o", str(test_elf),
    ])
    # Also place a copy inside /mnt/place_test for AP execve migration test
    shutil.copy2(test_elf, ext4_root / "place_test")

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/place_test.elf\n"
        "    module_cmdline: place_test\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
    )

    ext4_img = cdir / f"{name}.img"
    tlang.build_ext4_image_from_dir(ext4_root, ext4_img, size_mb=32, label="plctest")

    iso_path = cdir / f"{name}.iso"
    e2e.build_limine_iso(iso_root, iso_path)

    cmd = [
        e2e.QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", str(smp),
        "-m", "512M",
        *extra_qemu,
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
        raise RuntimeError(f"[{name}] QEMU exited with {res.returncode} (expected 33)\n{log}")

    for marker in markers:
        if marker not in log:
            raise RuntimeError(f"[{name}] Missing marker {marker!r}:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m or int(tel_m.group(5)) != 22:
        raise RuntimeError(f"[{name}] Frame leak or missing telemetry:\n{log}")

    fsck_out = tlang.run_e2fsck(ext4_img, name)
    for line in log.splitlines():
        if line.startswith("[place_test]") or line.startswith("[core 0] numa:") or line.startswith("[core 0] telemetry:"):
            print(f"  {line}")
    print(f"  [{name} e2fsck -fn] {fsck_out}")
    print(f"  PASS {name}: live_pages=22, e2fsck=0, elapsed={elapsed:.2f}s")


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-enclave-placement-") as td:
        tmpdir = Path(td)
        print("Building LexellKernel + lexfsd...")
        kbuild = tlang.build_kernel_and_lexfsd(tmpdir)

        print("\n=== Live KVM Test 1: 2-Node NUMA -smp 8 (2x4 cores) PACK_CACHE vs SPREAD_BW ===")
        run_placement_kvm(
            tmpdir,
            kbuild,
            "placement_numa8",
            smp=8,
            extra_qemu=[
                "-object", "memory-backend-ram,id=m0,size=256M",
                "-object", "memory-backend-ram,id=m1,size=256M",
                "-numa", "node,nodeid=0,cpus=0-3,memdev=m0",
                "-numa", "node,nodeid=1,cpus=4-7,memdev=m1",
            ],
            markers=(
                "[core 0] numa: nodes=2 local_pools=1",
                "[place_test] PASS SYS_LEXELL_SET_ENCLAVE + /proc/self/enclave + setpriority/ioprio preservation",
                "[place_test] PASS 2-NUMA-8 PLACE_PACK_CACHE: node0_only",
                "[place_test] PASS 2-NUMA-8 PLACE_SPREAD_BW: both_nodes",
                "[place_test] ALL 2-NUMA-8 PLACEMENT CHECKS PASSED!",
                "[core 0] process exited cleanly with status 0",
            ),
        )

        print("\n=== Live KVM Test 2: 4-vCPU ISOLATE_REACTOR (Core 0 + AP-core via SPREAD_BW execve) ===")
        run_placement_kvm(
            tmpdir,
            kbuild,
            "placement_reactor4",
            smp=4,
            extra_qemu=[],
            markers=(
                "[place_test] PASS SYS_LEXELL_SET_ENCLAVE + /proc/self/enclave + setpriority/ioprio preservation",
                "[place_test] PASS Core-0 PLACE_ISOLATE_REACTOR:",
                "[place_test] PASS AP-core PLACE_ISOLATE_REACTOR",
                "[place_test] ALL 4-VCPU REACTOR PLACEMENT CHECKS PASSED!",
                "[core 0] process exited cleanly with status 0",
            ),
        )

    print("\nALL ENCLAVE PLACEMENT HINT KVM GATES PASSED!")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
