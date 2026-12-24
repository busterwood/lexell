#!/usr/bin/env python3
"""Live KVM probe: is the Ring-0 tenant network policy enforced on every connect/send path?

A team-2 tenant (ServiceCtx.teamId = 2, SVC_ISO_NET) tries destinations that
`resolveTenantDst` must refuse, over IPv4 and IPv6, from its main thread and from
threads on other cores (own socket, and a socket owned by the main thread's core).
Each case prints `CASE <name> want=<errno> got=<errno>`; any mismatch fails the test.
"""

from __future__ import annotations

import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

import test_kvm_e2e as e2e  # noqa: E402
import test_languages as tlang  # noqa: E402

PROBE_C = r"""
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#define NR_DROP_CAPS   @DROP_CAPS@
#define NR_SET_VIP     @SET_VIP@
#define NR_SET_SVC     @SET_SVC@
#define SVC_EXT_MAGIC  0x53564358ffffffffULL

struct vip {
    uint32_t vip_ip; uint16_t vip_port, flags;
    uint32_t target_ip; uint16_t target_port; uint8_t qos, enclave;
    uint32_t service_id, generation; uint16_t weight, owner_team;
    uint32_t rsv; uint64_t teams;
};
_Static_assert(sizeof(struct vip) == 40, "VipRouteEntry ABI");

static int bad;
static void report(const char *name, int want, int got) {
    printf("CASE %-34s want=%-3d got=%-3d %s\n", name, want, got, want == got ? "ok" : "MISMATCH");
    if (want != got) __atomic_add_fetch(&bad, 1, __ATOMIC_RELAXED);
}

static int cpu(void) { unsigned c = 0; syscall(SYS_getcpu, &c, NULL, NULL); return (int)c; }

static int finish(int fd, int rc) {
    if (rc == 0) return 0;
    if (errno != EINPROGRESS) return errno;
    struct pollfd p = { .fd = fd, .events = POLLOUT };
    if (poll(&p, 1, 1500) <= 0) return ETIMEDOUT;
    int e = 0; socklen_t l = sizeof e;
    getsockopt(fd, SOL_SOCKET, SO_ERROR, &e, &l);
    return e;
}
static int conn4_fd(int fd, const char *ip, int port) {
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(port) };
    inet_pton(AF_INET, ip, &a.sin_addr);
    return finish(fd, connect(fd, (void *)&a, sizeof a));
}
static int conn6_fd(int fd, const char *ip, int port) {
    struct sockaddr_in6 a = { .sin6_family = AF_INET6, .sin6_port = htons(port) };
    inet_pton(AF_INET6, ip, &a.sin6_addr);
    return finish(fd, connect(fd, (void *)&a, sizeof a));
}
static int conn4(const char *ip, int port) {
    int fd = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0);
    int e = conn4_fd(fd, ip, port); close(fd); return e;
}
static int conn6(const char *ip, int port) {
    int fd = socket(AF_INET6, SOCK_STREAM | SOCK_NONBLOCK, 0);
    int e = conn6_fd(fd, ip, port); close(fd); return e;
}
static int udp4_fd(int fd, const char *ip, int port) {
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(port) };
    inet_pton(AF_INET, ip, &a.sin_addr);
    return sendto(fd, "PING", 4, 0, (void *)&a, sizeof a) < 0 ? errno : 0;
}

static int main_cpu, shared[5], ran_remote;
static volatile int gate;

static void *worker(void *arg) {
    (void)arg;
    int c = cpu();
    if (c == main_cpu) return NULL;
    if (__atomic_exchange_n(&gate, 1, __ATOMIC_ACQ_REL)) return NULL;
    ran_remote = 1;
    printf("INFO worker cpu=%d main cpu=%d\n", c, main_cpu);
    /* sockets created by the main thread: FD_OP_CONNECT / FD_OP_SENDTO proxy */
    report("proxied-v4-mgmt-9442",    EACCES, conn4_fd(shared[0], "127.0.0.1", 9442));
    report("proxied-v4-wire-30007",   EACCES, conn4_fd(shared[1], "127.0.0.1", 30007));
    report("proxied-v4-denied-vip",   EACCES, conn4_fd(shared[2], "100.64.0.10", 8080));
    report("proxied-v4-allowed-vip",  0,      conn4_fd(shared[3], "100.64.0.11", 8080));
    report("proxied-udp-gossip-9441", EACCES, udp4_fd(shared[4], "127.0.0.1", 9441));
    /* sockets created on this core */
    report("remote-v4-mgmt-9442",     EACCES, conn4("127.0.0.1", 9442));
    report("remote-v4-denied-vip",    EACCES, conn4("100.64.0.10", 8080));
    report("remote-v4-allowed-vip",   0,      conn4("100.64.0.11", 8080));
    return NULL;
}

static int listen_on(int fam, int port) {
    int fd = socket(fam, SOCK_STREAM, 0), rc;
    if (fam == AF_INET) {
        struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(port) };
        rc = bind(fd, (void *)&a, sizeof a);
    } else {
        struct sockaddr_in6 a = { .sin6_family = AF_INET6, .sin6_port = htons(port), .sin6_addr = in6addr_any };
        rc = bind(fd, (void *)&a, sizeof a);
    }
    if (rc || listen(fd, 64)) { printf("SETUP listen %d errno=%d\n", port, errno); exit(3); }
    return fd;
}

static int tenant(void) {
    unsigned char x[36] = {0};
    uint32_t svc = 7, gen = 1, uid = 21001; uint16_t tasks = 64, iso = 7, team = 2;
    memcpy(x, &svc, 4); memcpy(x + 4, &gen, 4); memcpy(x + 20, &uid, 4); memcpy(x + 24, &uid, 4);
    memcpy(x + 28, &tasks, 2); memcpy(x + 30, &iso, 2); memcpy(x + 34, &team, 2);
    if (syscall(NR_SET_SVC, SVC_EXT_MAGIC, x, 36, 0, 0)) { printf("SETUP svc errno=%d\n", errno); return 3; }
    syscall(NR_DROP_CAPS, ~0UL);

    report("main-v4-mgmt-9442",       EACCES, conn4("127.0.0.1", 9442));
    report("main-v4-wire-30007",      EACCES, conn4("127.0.0.1", 30007));
    report("main-v4-denied-vip",      EACCES, conn4("100.64.0.10", 8080));
    report("main-v4-allowed-vip",     0,      conn4("100.64.0.11", 8080));
    report("main-v6mapped-wire-30007", EACCES, conn6("::ffff:127.0.0.1", 30007));
    report("main-v6-wire-30007",      EACCES, conn6("::1", 30007));
    report("main-v6-mgmt-9440",       EACCES, conn6("::1", 9440));

    main_cpu = cpu();
    for (int i = 0; i < 4; i++) shared[i] = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0);
    shared[4] = socket(AF_INET, SOCK_DGRAM, 0);
    pthread_t t[8];
    for (int i = 0; i < 8; i++) if (pthread_create(&t[i], NULL, worker, NULL)) { printf("SETUP pthread\n"); return 3; }
    for (int i = 0; i < 8; i++) pthread_join(t[i], NULL);
    if (!ran_remote) { printf("SETUP no worker left cpu %d\n", main_cpu); return 3; }
    printf("PROBE_DONE mismatches=%d\n", bad);
    fflush(stdout);
    return bad ? 1 : 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    listen_on(AF_INET, 9442);
    listen_on(AF_INET6, 9440);
    listen_on(AF_INET6, 30007);
    int u = socket(AF_INET, SOCK_DGRAM, 0);
    struct sockaddr_in ua = { .sin_family = AF_INET, .sin_port = htons(9441) };
    bind(u, (void *)&ua, sizeof ua);

    struct vip v[2] = {
        { 0x6440000a, 8080, 0, 0x0a00020f, 30007, 1, 0, 11, 1, 1000, 1, 0, 0x3 },  /* teams 0,1 */
        { 0x6440000b, 8080, 0, 0x0a00020f, 30007, 1, 0, 11, 1, 1000, 1, 0, 0x7 },  /* teams 0,1,2 */
    };
    long rc = syscall(NR_SET_VIP, v, 2);
    printf("INFO parent cpu=%d set_vip=%ld\n", cpu(), rc);
    pid_t p = fork();
    if (p == 0) _exit(tenant());
    int st = 0; waitpid(p, &st, 0);
    char b[8]; int n = recv(u, b, sizeof b, MSG_DONTWAIT);
    printf("INFO gossip socket got %d bytes from the tenant\n", n);
    return 0;
}
"""


def syscall_nr(name: str) -> str:
    for f in sorted((e2e.KERNEL_POC / "kernel").glob("*.lxl")):
        m = re.search(rf"const {name}: *u64 *= *(\d+)", f.read_text())
        if m:
            return m.group(1)
    raise RuntimeError(f"no syscall number for {name}")


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-lexnet-") as td:
        tmp = Path(td)
        kbuild = Path(os.environ["LEXNET_KBUILD"]) if "LEXNET_KBUILD" in os.environ else tlang.build_kernel_and_lexfsd(tmp)
        iso_root = tmp / "iso_root"
        boot = iso_root / "boot"
        boot.mkdir(parents=True)
        shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot / "kernel.elf")
        src = PROBE_C
        for tag, name in (("DROP_CAPS", "SYS_LEXELL_DROP_CAPS"), ("SET_VIP", "SYS_LEXELL_SET_VIP_TABLE"),
                          ("SET_SVC", "SYS_LEXELL_SET_SERVICE_CTX")):
            src = src.replace(f"@{tag}@", syscall_nr(name))
        (tmp / "probe.c").write_text(src)
        e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror", "-pthread",
                         str(tmp / "probe.c"), "-o", str(boot / "probe.elf")])
        (boot / "limine.conf").write_text(
            "timeout: 0\n\n/LexellKernel\n    protocol: limine\n    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/probe.elf\n    module_cmdline: probe\n")
        iso = tmp / "probe.iso"
        e2e.build_limine_iso(iso_root, iso)
        res = subprocess.run([
            e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "4", "-m", "512M", "-serial", "stdio",
            "-no-reboot", "-display", "none", "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
            "-netdev", "user,id=n0", "-device", "virtio-net-pci,netdev=n0,disable-legacy=on",
            "-cdrom", str(iso)], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
        log = res.stdout.replace("\r", "")
        for line in log.splitlines():
            if line.startswith(("CASE ", "INFO ", "SETUP ", "PROBE_DONE")):
                print("  " + line)
        m = re.search(r"PROBE_DONE mismatches=(\d+)", log)
        if not m:
            raise RuntimeError(f"probe did not finish (qemu rc={res.returncode})\n{log[-4000:]}")
        if m.group(1) != "0":
            raise RuntimeError(f"{m.group(1)} policy cases mismatched")
        print("PASS test_lexnet_policy")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
