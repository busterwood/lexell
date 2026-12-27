#!/usr/bin/env python3
"""The file server's time between teams: shares, the urgent allowance, no refusals.

One guest with lexfsd serving an ext4 disk (its cache 4 MiB, the disk throttled). Team 1
behaves; team 2 has 120 threads that never stop asking.

  few     team 1's one thread reads and writes with fsync beside team 2 reading, writing with
          fsync and streaming: no call of either is refused and team 1 keeps working
  even    team 1 (16 threads) and team 2 read 4 KiB at random, shares 1:1: about half each
  three   the same, shares 3:1: about three quarters to team 1
  urgent  shares 9:1, team 2 urgent with an allowance of 25 %: team 2 has about that
  locks   team 1's one thread takes and gives up an fcntl lock, opens and closes, beside team 2
          of which a quarter use flock: team 1 does not wait behind team 2's backlog

The disk is checked with e2fsck after. LEXFS_KBUILD names a build directory with
iso_root/boot/kernel.elf and lexfsd.elf to run instead of building.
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

TESTS_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(TESTS_DIR))

import test_kvm_e2e as e2e  # noqa: E402
import test_languages as tlang  # noqa: E402

PROBE_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define DATA_MB 32
#define LOG_PAGES 256

static void die(const char *what) { printf("SETUP %s errno=%d\nPROBE_DONE\n", what, errno); _exit(1); }

struct team { volatile long ops, again, fail; };
struct shared { volatile int stop; struct team t[2]; };
static struct shared *sh;
static int me, mixed, data_fd, big_fd, log_fd;

// One call, made again while it is refused.
static int done(long r, long want) {
    if (r == want) return 1;
    if (r < 0 && errno == EAGAIN) {
        __atomic_add_fetch(&sh->t[me].again, 1, __ATOMIC_RELAXED);
        sched_yield();
        return 0;
    }
    if (__atomic_add_fetch(&sh->t[me].fail, 1, __ATOMIC_RELAXED) < 4) printf("INFO failed r=%ld errno=%d\n", r, errno);
    return 1;
}

// mixed: 0 reads 4 KiB at random; 1 team 1's turns of a read and a write with fsync;
// 2 the hostile team's threads, a third each of reads, writes with fsync and a stream;
// 3 team 1's turns of an fcntl lock and unlock and of an open and close of the file it has
// locked; 4 as 2, every fourth thread taking flock locks instead.
static void *worker(void *p) {
    int i = (int)(long)p;
    unsigned seed = 100 + i;
    int kind = mixed == 2 ? i % 3 : mixed == 4 ? (i % 4 == 3 ? 3 : i % 3) : mixed == 3 ? 4 : 0;
    int own = -1;
    if (kind == 3 && (own = open("/mnt/hlog", O_RDWR)) < 0) die("own");
    size_t size = kind == 2 ? 1 << 20 : 4096;
    char *buf = malloc(size);
    if (!buf) die("buf");
    memset(buf, i, size);
    for (long n = 0; !sh->stop; n++) {
        if (mixed == 1) kind = n & 1;
        if (mixed == 3) kind = 4 + (n & 1);
        if (kind == 3) {
            while (!done(flock(own, LOCK_SH), 0)) {}
            while (!done(flock(own, LOCK_UN), 0)) {}
        } else if (kind == 4) {
            struct flock l = {.l_type = F_WRLCK, .l_whence = SEEK_SET, .l_len = 1};
            while (!done(fcntl(log_fd, F_SETLKW, &l), 0)) {}
            l.l_type = F_UNLCK;
            while (!done(fcntl(log_fd, F_SETLKW, &l), 0)) {}
        } else if (kind == 5) {
            int fd;
            while ((fd = open("/mnt/log", O_RDWR)) < 0 && errno == EAGAIN) {}
            if (fd < 0) die("open log");
            while (!done(close(fd), 0)) {}
        } else if (kind == 0) {
            off_t off = (off_t)(rand_r(&seed) % (DATA_MB * 256)) * 4096;
            while (!done(pread(data_fd, buf, 4096, off), 4096)) {}
        } else if (kind == 1) {
            off_t off = (off_t)((i * 2 + n) % LOG_PAGES) * 4096;
            while (!done(pwrite(log_fd, buf, 4096, off), 4096)) {}
            while (!done(fsync(log_fd), 0)) {}
        } else {
            off_t off = (off_t)((i + n) % 16) << 20;
            while (!done(pread(big_fd, buf, size, off), (long)size)) {}
        }
        __atomic_add_fetch(&sh->t[me].ops, 1, __ATOMIC_RELAXED);
    }
    return 0;
}

static void team_main(int team, int threads, int kind, int urgent) {
    me = team - 1;
    mixed = kind;
    if (urgent && syscall(1452, 1, 0, 0, 0, 0)) die("class");
    unsigned char x[38] = {0};
    uint32_t id = 20 + team, gen = 1;
    uint16_t tasks = 200, t = team;
    memcpy(x, &id, 4); memcpy(x + 4, &gen, 4); memcpy(x + 28, &tasks, 2); memcpy(x + 34, &t, 2);
    if (syscall(1474, 0x53564358ffffffffULL, x, 38, 0, 0)) die("svc");
    data_fd = open(team == 1 ? "/mnt/data" : "/mnt/hdata", O_RDWR);
    big_fd = open(team == 1 ? "/mnt/big" : "/mnt/hbig", O_RDWR);
    log_fd = open(team == 1 ? "/mnt/log" : "/mnt/hlog", O_RDWR);
    if (data_fd < 0 || big_fd < 0 || log_fd < 0) die("open");
    static pthread_t th[128];
    pthread_attr_t a;
    pthread_attr_init(&a);
    pthread_attr_setstacksize(&a, 65536);
    for (int i = 0; i < threads; i++)
        if (pthread_create(&th[i], &a, worker, (void *)(long)i)) die("thread");
    for (int i = 0; i < threads; i++) pthread_join(th[i], 0);
    _exit(0);
}

static void shares(int a, int b, int pct) {
    struct { uint16_t team, share, pct, pad; } cfg[2] = {{1, a, pct, 0}, {2, b, pct, 0}};
    if (syscall(1473, cfg, 2L, 0L, 7L << 8)) die("shares");
}

// Both teams at once; after half a second, three seconds of theirs are counted.
static void phase(const char *name, int n1, int kind1, int kind2, int urgent2) {
    memset(sh, 0, sizeof *sh);
    int p1 = fork();
    if (!p1) team_main(1, n1, kind1, 0);
    int p2 = fork();
    if (!p2) team_main(2, 120, kind2, urgent2);
    if (p1 < 0 || p2 < 0) die("fork");
    usleep(500000);
    long a1 = sh->t[0].ops, a2 = sh->t[1].ops;
    usleep(3000000);
    long d1 = sh->t[0].ops - a1, d2 = sh->t[1].ops - a2;
    sh->stop = 1;
    int st1 = 0, st2 = 0;
    if (waitpid(p1, &st1, 0) != p1 || waitpid(p2, &st2, 0) != p2 || st1 || st2) die("team");
    printf("INFO %s ops1=%ld ops2=%ld again1=%ld again2=%ld fail=%ld\n", name, d1, d2,
           sh->t[0].again, sh->t[1].again, sh->t[0].fail + sh->t[1].fail);
}

static void makefile(const char *path, int mb) {
    static char b[1 << 20];
    memset(b, 'd', sizeof b);
    int fd = open(path, O_CREAT | O_RDWR, 0666);
    if (fd < 0) die(path);
    for (int i = 0; i < mb; i++)
        if (pwrite(fd, b, sizeof b, (off_t)i << 20) != sizeof b) die("fill");
    if (fsync(fd)) die("fill fsync");
    close(fd);
}

int main(void) {
    setvbuf(stdout, 0, _IOLBF, 0);
    int server = fork();
    if (server < 0) die("fork");
    if (!server) {
        char *const argv[] = {"/bin/lexfsd", "--mount", "/mnt", "--cache-mb", "4", "/dev/vda", 0};
        char *const envp[] = {0};
        execve(argv[0], argv, envp);
        die("exec");
    }
    for (int i = 0;; i++) {
        static char m[4096];
        int fd = open("/proc/self/mountinfo", O_RDONLY);
        long n = fd < 0 ? 0 : read(fd, m, sizeof m - 1);
        if (fd >= 0) close(fd);
        if (n > 0) { m[n] = 0; if (strstr(m, " /mnt ")) break; }
        if (i > 1000) die("no mount");
        usleep(10000);
    }
    sh = mmap(0, sizeof *sh, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    if (sh == MAP_FAILED) die("mmap");
    makefile("/mnt/data", DATA_MB);
    makefile("/mnt/big", 16);
    makefile("/mnt/log", 1);
    makefile("/mnt/hdata", DATA_MB);
    makefile("/mnt/hbig", 16);
    makefile("/mnt/hlog", 1);

    shares(100, 100, 25);
    phase("few", 1, 1, 2, 0);
    phase("even", 16, 0, 0, 0);
    shares(300, 100, 25);
    phase("three", 16, 0, 0, 0);
    shares(900, 100, 25);
    phase("urgent", 16, 0, 0, 1);
    shares(100, 100, 25);
    phase("locks", 1, 3, 4, 0);

    kill(server, SIGTERM);       // it writes out what it holds and unmounts
    int st = 0;
    if (waitpid(server, &st, 0) != server || !WIFEXITED(st) || WEXITSTATUS(st)) die("server exit");
    printf("PROBE_DONE\n");
    return 0;
}
"""


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-lexfs-shares-") as td:
        tmp = Path(td)
        kbuild = Path(os.environ["LEXFS_KBUILD"]) if "LEXFS_KBUILD" in os.environ else tlang.build_kernel_and_lexfsd(tmp)
        boot = tmp / "iso_root" / "boot"
        boot.mkdir(parents=True)
        shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot / "kernel.elf")
        (tmp / "probe.c").write_text(PROBE_C)
        e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror", "-pthread",
                         str(tmp / "probe.c"), "-o", str(boot / "probe.elf")])
        # Not as a boot module: that one is started with no arguments, and takes a large cache.
        with tarfile.open(boot / "initrd.tar", "w", format=tarfile.USTAR_FORMAT) as tf:
            e2e.add_tar_bytes(tf, "bin/lexfsd", (kbuild / "iso_root" / "boot" / "lexfsd.elf").read_bytes(), 0o755)
        (boot / "limine.conf").write_text(
            "timeout: 0\n\n/LexellKernel\n    protocol: limine\n    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/probe.elf\n    module_cmdline: probe\n"
            "    module_path: boot():/boot/initrd.tar\n    module_cmdline: initrd\n")
        iso = tmp / "probe.iso"
        e2e.build_limine_iso(tmp / "iso_root", iso)
        img = tmp / "disk.img"
        with img.open("wb") as f:
            f.truncate(256 << 20)
        e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", str(img)])
        serial = tmp / "serial.log"
        with serial.open("wb") as out:
            try:
                rc = subprocess.run([
                    e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "4", "-m", "1024M", "-serial", "stdio",
                    "-no-reboot", "-display", "none", "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                    "-drive", f"file={img},if=none,id=nvm,format=raw,throttling.iops-total=20000,"
                              "throttling.bps-total=400000000",
                    "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
                    "-cdrom", str(iso)], stdin=subprocess.DEVNULL, stdout=out, stderr=out, timeout=420).returncode
            except subprocess.TimeoutExpired:
                rc = "timeout"
        log = serial.read_text(errors="replace").replace("\r", "")
        for line in log.splitlines():
            if line.startswith(("INFO ", "SETUP ", "PROBE_DONE")):
                print("  " + line)
        if "PROBE_DONE" not in log or "SETUP " in log:
            raise RuntimeError(f"probe did not finish (qemu rc={rc})\n{log[-4000:]}")
        got = {m[1]: [int(x) for x in m.groups()[1:]]
               for m in re.finditer(r"INFO (\w+) ops1=(\d+) ops2=(\d+) again1=(\d+) again2=(\d+) fail=(\d+)", log)}
        wrong = []
        for name, (ops1, ops2, again1, again2, fail) in got.items():
            if again1 or again2 or fail:
                wrong.append(f"{name}: {again1} and {again2} calls refused, {fail} failed")
        # team 1's part of the calls, in percent
        part = {name: 100 * v[0] // max(v[0] + v[1], 1) for name, v in got.items()}
        print(f"  team 1's part of the calls: {part}")
        if got["few"][0] < 100:
            wrong.append(f"few: team 1 made {got['few'][0]} calls in 3 s")
        # Behind team 2's backlog they would take a tenth of a second each.
        if got["locks"][0] < 120:
            wrong.append(f"locks: team 1 made {got['locks'][0]} calls in 3 s")
        for name, low, high in (("even", 38, 62), ("three", 63, 87), ("urgent", 62, 85)):
            if not low <= part[name] <= high:
                wrong.append(f"{name}: team 1 had {part[name]} % of the calls, wanted {low} to {high}")
        fsck = subprocess.run(["e2fsck", "-fn", str(img)], capture_output=True, text=True)
        if fsck.returncode != 0:
            wrong.append(f"e2fsck:\n{fsck.stdout}{fsck.stderr}")
        if wrong:
            raise RuntimeError("\n".join(wrong))
        print("PASS test_lexfs_shares")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
