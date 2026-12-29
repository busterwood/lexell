#!/usr/bin/env python3
"""Live QEMU/KVM browser sandbox gate test for LexKernel.

Verifies end-to-end:
  1. Verified sealed memfd (MFD_CLOEXEC, MFD_ALLOW_SEALING, EBUSY on live
     MAP_SHARED PROT_WRITE, F_SEAL_SHRINK|GROW|WRITE|SEAL enforcement on
     write/ftruncate/F_ADD_SEALS/mmap/mprotect, MAP_PRIVATE CoW isolation).
  2. AF_UNIX SOCK_SEQPACKET binary IPC framing + SCM_RIGHTS FD transfer
     (socketpair + bind/listen/connect/accept + EPROTOTYPE mismatch +
     in-flight refcount survival after sender close + 0-byte frame + poll
     POLLIN + MSG_TRUNC discard + exact boundary preservation + SOCK_STREAM
     SCM_RIGHTS).
  3. MADV_DONTNEED (anonymous MAP_PRIVATE zero re-fault + MAP_SHARED memfd
     non-destructive preservation).
  4. Child-process seccomp-bpf (PR_SET_NO_NEW_PRIVS, SECCOMP_GET_ACTION_AVAIL,
     SYS_seccomp SECCOMP_SET_MODE_FILTER with x86-64 cBPF inspecting arch, nr,
     and openat flags, PR_GET_SECCOMP, PR_SET_SECCOMP + fork inheritance +
     SECCOMP_RET_KILL_PROCESS -> SIGSYS, and filter preservation across execve).
  5. Kernel ELF invariants (0 LOCK, 0 mem-xchg, 0 XMM/YMM/ZMM, CVE-2012-0217)
     and exact zero-leak live_pages telemetry baseline.
"""

from __future__ import annotations

from pathlib import Path
import re
import shutil
import sys
import tarfile
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
KERNEL_POC = TESTS_DIR.parent

sys.path.insert(0, str(TESTS_DIR))

import test_kvm_e2e as e2e  # noqa: E402


BROWSER_SANDBOX_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/types.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

#ifndef SYS_memfd_create
#define SYS_memfd_create 319
#endif
#ifndef SYS_seccomp
#define SYS_seccomp 317
#endif
#ifndef SYS_socket
#define SYS_socket 41
#endif
#ifndef SYS_clone
#define SYS_clone 56
#endif
#ifndef SYS_fork
#define SYS_fork 57
#endif
#ifndef SYS_vfork
#define SYS_vfork 58
#endif
#ifndef SYS_execve
#define SYS_execve 59
#endif
#ifndef SYS_openat
#define SYS_openat 257
#endif

#ifndef MFD_CLOEXEC
#define MFD_CLOEXEC 0x0001U
#endif
#ifndef MFD_ALLOW_SEALING
#define MFD_ALLOW_SEALING 0x0002U
#endif

#ifndef F_ADD_SEALS
#define F_ADD_SEALS 1033
#endif
#ifndef F_GET_SEALS
#define F_GET_SEALS 1034
#endif
#ifndef F_SEAL_SEAL
#define F_SEAL_SEAL 0x0001
#endif
#ifndef F_SEAL_SHRINK
#define F_SEAL_SHRINK 0x0002
#endif
#ifndef F_SEAL_GROW
#define F_SEAL_GROW 0x0004
#endif
#ifndef F_SEAL_WRITE
#define F_SEAL_WRITE 0x0008
#endif
#ifndef F_SEAL_FUTURE_WRITE
#define F_SEAL_FUTURE_WRITE 0x0010
#endif

#ifndef PR_GET_SECCOMP
#define PR_GET_SECCOMP 21
#endif
#ifndef PR_SET_SECCOMP
#define PR_SET_SECCOMP 22
#endif
#ifndef PR_SET_NO_NEW_PRIVS
#define PR_SET_NO_NEW_PRIVS 38
#endif
#ifndef PR_GET_NO_NEW_PRIVS
#define PR_GET_NO_NEW_PRIVS 39
#endif

#ifndef SECCOMP_MODE_FILTER
#define SECCOMP_MODE_FILTER 2
#endif
#ifndef SECCOMP_SET_MODE_FILTER
#define SECCOMP_SET_MODE_FILTER 1
#endif
#ifndef SECCOMP_GET_ACTION_AVAIL
#define SECCOMP_GET_ACTION_AVAIL 2
#endif

#ifndef SECCOMP_RET_KILL_PROCESS
#define SECCOMP_RET_KILL_PROCESS 0x80000000U
#endif
#ifndef SECCOMP_RET_ERRNO
#define SECCOMP_RET_ERRNO 0x00050000U
#endif
#ifndef SECCOMP_RET_ALLOW
#define SECCOMP_RET_ALLOW 0x7fff0000U
#endif
#ifndef SECCOMP_RET_DATA
#define SECCOMP_RET_DATA 0x0000ffffU
#endif

#ifndef AUDIT_ARCH_X86_64
#define AUDIT_ARCH_X86_64 0xc000003eU
#endif

#ifndef BPF_LD
#define BPF_LD   0x00
#endif
#ifndef BPF_JMP
#define BPF_JMP  0x05
#endif
#ifndef BPF_RET
#define BPF_RET  0x06
#endif
#ifndef BPF_W
#define BPF_W    0x00
#endif
#ifndef BPF_ABS
#define BPF_ABS  0x20
#endif
#ifndef BPF_JEQ
#define BPF_JEQ  0x10
#endif
#ifndef BPF_JSET
#define BPF_JSET 0x40
#endif
#ifndef BPF_K
#define BPF_K    0x00
#endif

struct lxl_sock_filter {
    uint16_t code;
    uint8_t jt;
    uint8_t jf;
    uint32_t k;
};

struct lxl_sock_fprog {
    uint16_t len;
    struct lxl_sock_filter *filter;
};

struct lxl_seccomp_data {
    int nr;
    uint32_t arch;
    uint64_t instruction_pointer;
    uint64_t args[6];
};

#define LXL_BPF_STMT(code, k) { (uint16_t)(code), 0, 0, (uint32_t)(k) }
#define LXL_BPF_JUMP(code, k, jt, jf) { (uint16_t)(code), (uint8_t)(jt), (uint8_t)(jf), (uint32_t)(k) }

#define FB_SIZE 65536
#define ALL_FOUR_SEALS (F_SEAL_SHRINK | F_SEAL_GROW | F_SEAL_WRITE | F_SEAL_SEAL)

#define CHECK(cond, fmt, ...)                                                        \
    do {                                                                             \
        if (!(cond)) {                                                               \
            fprintf(stderr, "[browser_sandbox] FAIL (%s:%d): " fmt " (errno=%d)\n",  \
                    __FILE__, __LINE__, ##__VA_ARGS__, errno);                       \
            fflush(stderr);                                                          \
            _exit(1);                                                                \
        }                                                                            \
    } while (0)

static int sys_memfd_create(const char *name, unsigned int flags) {
    return (int)syscall(SYS_memfd_create, name, flags);
}

static uint64_t fnv1a_64(const uint8_t *data, size_t n) {
    uint64_t h = 14695981039346656037ULL;
    for (size_t i = 0; i < n; i++) {
        h ^= (uint64_t)data[i];
        h *= 1099511628211ULL;
    }
    return h;
}

static void fill_deterministic_fb(uint8_t *buf, size_t n) {
    uint32_t x = 0x13572468U;
    for (size_t i = 0; i < n; i++) {
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        buf[i] = (uint8_t)((x ^ (uint32_t)(i * 37U)) & 0xffU);
    }
}

static void write_all(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t off = 0;
    while (off < len) {
        ssize_t w = write(fd, p + off, len - off);
        CHECK(w > 0, "write_all failed at off=%zu/%zu ret=%zd", off, len, w);
        off += (size_t)w;
    }
}

static void read_all(int fd, void *buf, size_t len) {
    uint8_t *p = (uint8_t *)buf;
    size_t off = 0;
    while (off < len) {
        ssize_t r = read(fd, p + off, len - off);
        CHECK(r > 0, "read_all failed at off=%zu/%zu ret=%zd", off, len, r);
        off += (size_t)r;
    }
}

static int run_post_exec_mode(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    setvbuf(stderr, NULL, _IONBF, 0);

    int nnp = prctl(PR_GET_NO_NEW_PRIVS, 0, 0, 0, 0);
    CHECK(nnp == 1, "post-exec PR_GET_NO_NEW_PRIVS expected 1, got %d", nnp);

    int sc = prctl(PR_GET_SECCOMP, 0, 0, 0, 0);
    CHECK(sc == SECCOMP_MODE_FILTER, "post-exec PR_GET_SECCOMP expected 2, got %d", sc);

    errno = 0;
    int s = (int)syscall(SYS_socket, AF_INET, SOCK_STREAM, 0);
    CHECK(s == -1 && errno == EPERM, "post-exec socket expected -1/EPERM, got ret=%d errno=%d", s, errno);

    printf("[browser_sandbox] post_exec: PR_GET_SECCOMP=2 socket=EPERM OK\n");
    return 0;
}

static void test_unix_seqpacket_listen_accept_and_mismatch(void) {
    const char *sock_path = "/tmp/browser_seq.sock";
    (void)unlink(sock_path);

    int srv = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
    CHECK(srv >= 0, "socket(AF_UNIX, SOCK_SEQPACKET) failed");

    int so_type = 0;
    socklen_t optlen = sizeof(so_type);
    CHECK(getsockopt(srv, SOL_SOCKET, SO_TYPE, &so_type, &optlen) == 0 && so_type == SOCK_SEQPACKET,
          "srv SO_TYPE expected %d, got %d", SOCK_SEQPACKET, so_type);

    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    strncpy(addr.sun_path, sock_path, sizeof(addr.sun_path) - 1);

    CHECK(bind(srv, (struct sockaddr *)&addr, sizeof(addr)) == 0, "bind(%s) failed", sock_path);
    CHECK(listen(srv, 4) == 0, "listen(%s) failed", sock_path);

    /* SOCK_STREAM client connecting to SOCK_SEQPACKET listener must fail with EPROTOTYPE */
    int bad_cli = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    CHECK(bad_cli >= 0, "socket(SOCK_STREAM) failed");
    errno = 0;
    int bad_rc = connect(bad_cli, (struct sockaddr *)&addr, sizeof(addr));
    CHECK(bad_rc == -1 && errno == EPROTOTYPE,
          "SOCK_STREAM connect to SOCK_SEQPACKET expected -1/EPROTOTYPE(%d), got rc=%d errno=%d",
          EPROTOTYPE, bad_rc, errno);
    CHECK(close(bad_cli) == 0, "close(bad_cli) failed");

    /* Matching SOCK_SEQPACKET client */
    int cli = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
    CHECK(cli >= 0, "socket(SOCK_SEQPACKET client) failed");
    CHECK(connect(cli, (struct sockaddr *)&addr, sizeof(addr)) == 0, "connect(SEQPACKET) failed");

    int acc = accept(srv, NULL, NULL);
    CHECK(acc >= 0, "accept(SEQPACKET) failed");

    so_type = 0;
    optlen = sizeof(so_type);
    CHECK(getsockopt(acc, SOL_SOCKET, SO_TYPE, &so_type, &optlen) == 0 && so_type == SOCK_SEQPACKET,
          "acc SO_TYPE expected %d, got %d", SOCK_SEQPACKET, so_type);

    const uint8_t ping[12] = { 0xDE, 0xAD, 0xBE, 0xEF, 1, 2, 3, 4, 5, 6, 7, 8 };
    uint8_t rx[32];
    memset(rx, 0, sizeof(rx));
    CHECK(send(cli, ping, sizeof(ping), 0) == (ssize_t)sizeof(ping), "send(SEQPACKET cli) failed");
    ssize_t rn = recv(acc, rx, sizeof(rx), 0);
    CHECK(rn == (ssize_t)sizeof(ping) && memcmp(rx, ping, sizeof(ping)) == 0,
          "recv(SEQPACKET acc) mismatch rn=%zd", rn);

    CHECK(close(cli) == 0, "close(cli)");
    CHECK(close(acc) == 0, "close(acc)");
    CHECK(close(srv) == 0, "close(srv)");
    CHECK(unlink(sock_path) == 0, "unlink(%s)", sock_path);
    printf("[browser_sandbox] unix_seqpacket_bind_listen_accept_eprototype=OK\n");
}

static void test_unix_stream_scm_rights(void) {
    int sv[2];
    CHECK(socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, sv) == 0,
          "socketpair(SOCK_STREAM) failed");

    int pfd[2];
    CHECK(pipe(pfd) == 0, "pipe() failed");
    const char token[] = "STREAM_SCM_RIGHTS_OK";
    write_all(pfd[1], token, sizeof(token));
    CHECK(close(pfd[1]) == 0, "close(pfd[1])");

    char payload[8] = { 'S', 'T', 'R', 'M', 0x11, 0x22, 0x33, 0x44 };
    struct iovec iov = { .iov_base = payload, .iov_len = sizeof(payload) };
    union {
        char buf[CMSG_SPACE(sizeof(int))];
        struct cmsghdr align;
    } cbuf;
    memset(&cbuf, 0, sizeof(cbuf));

    struct msghdr msg;
    memset(&msg, 0, sizeof(msg));
    msg.msg_iov = &iov;
    msg.msg_iovlen = 1;
    msg.msg_control = cbuf.buf;
    msg.msg_controllen = CMSG_SPACE(sizeof(int));

    struct cmsghdr *cmsg = CMSG_FIRSTHDR(&msg);
    CHECK(cmsg != NULL, "CMSG_FIRSTHDR(stream send) NULL");
    cmsg->cmsg_level = SOL_SOCKET;
    cmsg->cmsg_type = SCM_RIGHTS;
    cmsg->cmsg_len = CMSG_LEN(sizeof(int));
    memcpy(CMSG_DATA(cmsg), &pfd[0], sizeof(int));

    ssize_t sn = sendmsg(sv[0], &msg, 0);
    CHECK(sn == (ssize_t)sizeof(payload), "SOCK_STREAM sendmsg failed sn=%zd", sn);
    /* Close sender's copy immediately to prove in-flight refcount survival on SOCK_STREAM too */
    CHECK(close(pfd[0]) == 0, "close(pfd[0]) after SOCK_STREAM sendmsg");

    char rpay[16];
    memset(rpay, 0, sizeof(rpay));
    struct iovec riov = { .iov_base = rpay, .iov_len = sizeof(rpay) };
    union {
        char buf[CMSG_SPACE(sizeof(int))];
        struct cmsghdr align;
    } rcbuf;
    memset(&rcbuf, 0, sizeof(rcbuf));

    struct msghdr rmsg;
    memset(&rmsg, 0, sizeof(rmsg));
    rmsg.msg_iov = &riov;
    rmsg.msg_iovlen = 1;
    rmsg.msg_control = rcbuf.buf;
    rmsg.msg_controllen = sizeof(rcbuf.buf);

    ssize_t rn = recvmsg(sv[1], &rmsg, MSG_CMSG_CLOEXEC);
    CHECK(rn == (ssize_t)sizeof(payload) && memcmp(rpay, payload, sizeof(payload)) == 0,
          "SOCK_STREAM recvmsg payload mismatch rn=%zd", rn);

    struct cmsghdr *rc = CMSG_FIRSTHDR(&rmsg);
    CHECK(rc != NULL && rc->cmsg_level == SOL_SOCKET && rc->cmsg_type == SCM_RIGHTS,
          "SOCK_STREAM missing SCM_RIGHTS cmsg");
    int rx_fd = -1;
    memcpy(&rx_fd, CMSG_DATA(rc), sizeof(int));
    CHECK(rx_fd >= 0, "SOCK_STREAM invalid rx_fd=%d", rx_fd);

    int fdflags = fcntl(rx_fd, F_GETFD);
    CHECK(fdflags >= 0 && (fdflags & FD_CLOEXEC) != 0,
          "SOCK_STREAM rx_fd missing FD_CLOEXEC flags=0x%x", fdflags);

    char got[sizeof(token)];
    memset(got, 0, sizeof(got));
    read_all(rx_fd, got, sizeof(got));
    CHECK(memcmp(got, token, sizeof(token)) == 0, "SOCK_STREAM pipe data mismatch");

    CHECK(close(rx_fd) == 0, "close(rx_fd)");
    CHECK(close(sv[0]) == 0, "close(sv[0])");
    CHECK(close(sv[1]) == 0, "close(sv[1])");
    printf("[browser_sandbox] unix_stream_scm_rights=OK\n");
}

static void run_renderer_child(int ipc_fd, int sync_rd_fd, uint64_t expected_fb_hash,
                               const uint8_t frame1_hdr[24],
                               const uint8_t frame3_data[64],
                               const uint8_t frame4_data[16]) {
    /* Wait until parent has queued all 4 frames AND closed its FDs + mapping */
    char go = 0;
    read_all(sync_rd_fd, &go, 1);
    CHECK(go == 'G', "bad sync token 0x%02x", (unsigned)(uint8_t)go);
    CHECK(close(sync_rd_fd) == 0, "child close(sync_rd_fd)");

    /* --- Frame 1: 24-byte header + SCM_RIGHTS [sealed_memfd, pipe_wr_fd] --- */
    uint8_t rx_hdr[32];
    memset(rx_hdr, 0, sizeof(rx_hdr));
    struct iovec iov1 = { .iov_base = rx_hdr, .iov_len = sizeof(rx_hdr) };
    union {
        char buf[CMSG_SPACE(sizeof(int) * 2)];
        struct cmsghdr align;
    } cbuf1;
    memset(&cbuf1, 0, sizeof(cbuf1));

    struct msghdr msg1;
    memset(&msg1, 0, sizeof(msg1));
    msg1.msg_iov = &iov1;
    msg1.msg_iovlen = 1;
    msg1.msg_control = cbuf1.buf;
    msg1.msg_controllen = sizeof(cbuf1.buf);

    ssize_t n1 = recvmsg(ipc_fd, &msg1, MSG_CMSG_CLOEXEC);
    CHECK(n1 == 24, "Frame 1 recvmsg expected 24, got %zd", n1);
    CHECK((msg1.msg_flags & MSG_TRUNC) == 0, "Frame 1 unexpected MSG_TRUNC");
    CHECK(memcmp(rx_hdr, frame1_hdr, 24) == 0, "Frame 1 payload mismatch");

    struct cmsghdr *cmsg = CMSG_FIRSTHDR(&msg1);
    CHECK(cmsg != NULL, "Frame 1 CMSG_FIRSTHDR NULL");
    CHECK(cmsg->cmsg_level == SOL_SOCKET && cmsg->cmsg_type == SCM_RIGHTS,
          "Frame 1 unexpected cmsg level=%d type=%d", cmsg->cmsg_level, cmsg->cmsg_type);
    CHECK(cmsg->cmsg_len >= CMSG_LEN(sizeof(int) * 2),
          "Frame 1 cmsg_len=%zu too small", (size_t)cmsg->cmsg_len);

    int rx_fds[2] = { -1, -1 };
    memcpy(rx_fds, CMSG_DATA(cmsg), sizeof(rx_fds));
    int rx_memfd = rx_fds[0];
    int rx_pipe_wr = rx_fds[1];
    CHECK(rx_memfd >= 0 && rx_pipe_wr >= 0 && rx_memfd != rx_pipe_wr,
          "Frame 1 invalid rx_fds [%d, %d]", rx_memfd, rx_pipe_wr);

    int fl0 = fcntl(rx_memfd, F_GETFD);
    int fl1 = fcntl(rx_pipe_wr, F_GETFD);
    CHECK(fl0 >= 0 && (fl0 & FD_CLOEXEC) != 0, "rx_memfd missing FD_CLOEXEC (0x%x)", fl0);
    CHECK(fl1 >= 0 && (fl1 & FD_CLOEXEC) != 0, "rx_pipe_wr missing FD_CLOEXEC (0x%x)", fl1);

    int seals = fcntl(rx_memfd, F_GET_SEALS);
    CHECK(seals == ALL_FOUR_SEALS, "rx_memfd F_GET_SEALS expected 0x%x, got 0x%x", ALL_FOUR_SEALS, seals);

    errno = 0;
    void *bad_rw = mmap(NULL, FB_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, rx_memfd, 0);
    CHECK(bad_rw == MAP_FAILED && errno == EPERM,
          "child mmap(PROT_WRITE, MAP_SHARED) on sealed memfd expected EPERM, got ptr=%p errno=%d",
          bad_rw, errno);

    void *ro_memfd_map = mmap(NULL, FB_SIZE, PROT_READ, MAP_SHARED, rx_memfd, 0);
    CHECK(ro_memfd_map != MAP_FAILED, "child mmap(PROT_READ, MAP_SHARED) failed");
    uint64_t child_hash = fnv1a_64((const uint8_t *)ro_memfd_map, FB_SIZE);
    CHECK(child_hash == expected_fb_hash,
          "child sealed memfd hash mismatch got=0x%llx exp=0x%llx",
          (unsigned long long)child_hash, (unsigned long long)expected_fb_hash);

    const char pipe_marker[16] = "SANDBOX_PIPE_OK";
    write_all(rx_pipe_wr, pipe_marker, sizeof(pipe_marker));
    CHECK(close(rx_pipe_wr) == 0, "child close(rx_pipe_wr)");

    /* --- Frame 2: 0-byte binary frame + poll(POLLIN) --- */
    struct pollfd pfd;
    pfd.fd = ipc_fd;
    pfd.events = POLLIN;
    pfd.revents = 0;
    int prc = poll(&pfd, 1, 2000);
    CHECK(prc == 1 && (pfd.revents & POLLIN) != 0,
          "Frame 2 poll(POLLIN) expected 1/POLLIN, got rc=%d revents=0x%x", prc, pfd.revents);

    uint8_t rx2[16];
    struct iovec iov2 = { .iov_base = rx2, .iov_len = sizeof(rx2) };
    struct msghdr msg2;
    memset(&msg2, 0, sizeof(msg2));
    msg2.msg_iov = &iov2;
    msg2.msg_iovlen = 1;
    ssize_t n2 = recvmsg(ipc_fd, &msg2, 0);
    CHECK(n2 == 0, "Frame 2 (0-byte) expected 0, got %zd", n2);
    CHECK((msg2.msg_flags & MSG_TRUNC) == 0, "Frame 2 unexpected MSG_TRUNC");

    /* --- Frame 3: 64-byte frame received into 32-byte buffer -> 32 + MSG_TRUNC --- */
    uint8_t rx3[32];
    memset(rx3, 0, sizeof(rx3));
    struct iovec iov3 = { .iov_base = rx3, .iov_len = sizeof(rx3) };
    struct msghdr msg3;
    memset(&msg3, 0, sizeof(msg3));
    msg3.msg_iov = &iov3;
    msg3.msg_iovlen = 1;
    ssize_t n3 = recvmsg(ipc_fd, &msg3, 0);
    CHECK(n3 == 32, "Frame 3 expected 32, got %zd", n3);
    CHECK((msg3.msg_flags & MSG_TRUNC) != 0, "Frame 3 expected MSG_TRUNC flag, got 0x%x", msg3.msg_flags);
    CHECK(memcmp(rx3, frame3_data, 32) == 0, "Frame 3 prefix 32 bytes mismatch");

    /* --- Frame 4: 16-byte frame proving exact boundary after Frame 3 truncation --- */
    uint8_t rx4[32];
    memset(rx4, 0, sizeof(rx4));
    struct iovec iov4 = { .iov_base = rx4, .iov_len = sizeof(rx4) };
    struct msghdr msg4;
    memset(&msg4, 0, sizeof(msg4));
    msg4.msg_iov = &iov4;
    msg4.msg_iovlen = 1;
    ssize_t n4 = recvmsg(ipc_fd, &msg4, 0);
    CHECK(n4 == 16, "Frame 4 expected 16, got %zd", n4);
    CHECK((msg4.msg_flags & MSG_TRUNC) == 0, "Frame 4 unexpected MSG_TRUNC");
    CHECK(memcmp(rx4, frame4_data, 16) == 0, "Frame 4 payload mismatch");

    printf("[browser_sandbox] seqpacket_4frames_scm_rights=OK\n");

    /* --- Group 3: MADV_DONTNEED --- */
    uint8_t *anon = mmap(NULL, FB_SIZE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(anon != MAP_FAILED, "child anonymous mmap(64KiB) failed");
    memset(anon, 0xA5, FB_SIZE);
    CHECK(anon[0] == 0xA5 && anon[FB_SIZE - 1] == 0xA5, "anon pattern check failed");

    CHECK(madvise(anon, FB_SIZE, MADV_DONTNEED) == 0, "madvise(anon, MADV_DONTNEED) failed");
    for (size_t i = 0; i < FB_SIZE; i++) {
        CHECK(anon[i] == 0x00, "anon byte[%zu] expected 0x00 after MADV_DONTNEED, got 0x%02x",
              i, (unsigned)anon[i]);
    }
    CHECK(munmap(anon, FB_SIZE) == 0, "munmap(anon) failed");

    CHECK(madvise(ro_memfd_map, FB_SIZE, MADV_DONTNEED) == 0,
          "madvise(ro_memfd_map, MADV_DONTNEED) failed");
    uint64_t hash_after_madv = fnv1a_64((const uint8_t *)ro_memfd_map, FB_SIZE);
    CHECK(hash_after_madv == expected_fb_hash,
          "MAP_SHARED memfd corrupted after MADV_DONTNEED got=0x%llx exp=0x%llx",
          (unsigned long long)hash_after_madv, (unsigned long long)expected_fb_hash);
    CHECK(munmap(ro_memfd_map, FB_SIZE) == 0, "munmap(ro_memfd_map) failed");
    CHECK(close(rx_memfd) == 0, "close(rx_memfd) failed");
    printf("[browser_sandbox] madv_dontneed_anon_and_shared_memfd=OK\n");

    /* --- Group 4: Child-process seccomp-bpf via SYS_seccomp --- */
    CHECK(prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) == 0, "PR_SET_NO_NEW_PRIVS failed");
    CHECK(prctl(PR_GET_NO_NEW_PRIVS, 0, 0, 0, 0) == 1, "PR_GET_NO_NEW_PRIVS != 1");

    uint32_t act_errno = SECCOMP_RET_ERRNO;
    CHECK(syscall(SYS_seccomp, SECCOMP_GET_ACTION_AVAIL, 0, &act_errno) == 0,
          "SECCOMP_GET_ACTION_AVAIL(SECCOMP_RET_ERRNO) failed");

    struct lxl_sock_filter renderer_filter[] = {
        /* 0: */ LXL_BPF_STMT(BPF_LD | BPF_W | BPF_ABS, (uint32_t)offsetof(struct lxl_seccomp_data, arch)),
        /* 1: */ LXL_BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AUDIT_ARCH_X86_64, 1, 0),
        /* 2: */ LXL_BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
        /* 3: */ LXL_BPF_STMT(BPF_LD | BPF_W | BPF_ABS, (uint32_t)offsetof(struct lxl_seccomp_data, nr)),
        /* 4: */ LXL_BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_socket, 8, 0),
        /* 5: */ LXL_BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_clone,  7, 0),
        /* 6: */ LXL_BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_fork,   6, 0),
        /* 7: */ LXL_BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_vfork,  5, 0),
        /* 8: */ LXL_BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_execve, 4, 0),
        /* 9: */ LXL_BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_openat, 0, 2),
        /* 10:*/ LXL_BPF_STMT(BPF_LD | BPF_W | BPF_ABS, (uint32_t)offsetof(struct lxl_seccomp_data, args[2])),
        /* 11:*/ LXL_BPF_JUMP(BPF_JMP | BPF_JSET | BPF_K, (uint32_t)(O_WRONLY | O_RDWR | O_CREAT | O_TRUNC), 1, 0),
        /* 12:*/ LXL_BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
        /* 13:*/ LXL_BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | (EPERM & SECCOMP_RET_DATA)),
    };
    struct lxl_sock_fprog prog = {
        .len = (uint16_t)(sizeof(renderer_filter) / sizeof(renderer_filter[0])),
        .filter = renderer_filter,
    };
    CHECK(syscall(SYS_seccomp, SECCOMP_SET_MODE_FILTER, 0, &prog) == 0,
          "SYS_seccomp(SECCOMP_SET_MODE_FILTER) failed");
    CHECK(prctl(PR_GET_SECCOMP, 0, 0, 0, 0) == SECCOMP_MODE_FILTER,
          "PR_GET_SECCOMP expected 2");

    /* Blocked syscalls must ALL return -1 with errno == EPERM */
    errno = 0;
    CHECK(socket(AF_INET, SOCK_STREAM, 0) == -1 && errno == EPERM,
          "seccomp socket(AF_INET) did not fail EPERM");

    errno = 0;
    CHECK(socket(AF_UNIX, SOCK_SEQPACKET, 0) == -1 && errno == EPERM,
          "seccomp socket(AF_UNIX, SOCK_SEQPACKET) did not fail EPERM");

    errno = 0;
    CHECK(syscall(SYS_openat, AT_FDCWD, "/tmp/x", O_WRONLY | O_CREAT, 0600) == -1 && errno == EPERM,
          "seccomp openat(O_WRONLY|O_CREAT) did not fail EPERM");

    errno = 0;
    CHECK(syscall(SYS_openat, AT_FDCWD, "/tmp/x", O_RDWR, 0) == -1 && errno == EPERM,
          "seccomp openat(O_RDWR) did not fail EPERM");

    errno = 0;
    CHECK(syscall(SYS_fork) == -1 && errno == EPERM,
          "seccomp SYS_fork did not fail EPERM");

    errno = 0;
    CHECK(syscall(SYS_vfork) == -1 && errno == EPERM,
          "seccomp SYS_vfork did not fail EPERM");

    errno = 0;
    CHECK(syscall(SYS_clone, SIGCHLD, 0, 0, 0, 0) == -1 && errno == EPERM,
          "seccomp SYS_clone did not fail EPERM");

    char *const sh_argv[] = { "/bin/sh", NULL };
    char *const sh_envp[] = { NULL };
    errno = 0;
    CHECK(execve("/bin/sh", sh_argv, sh_envp) == -1 && errno == EPERM,
          "seccomp execve(/bin/sh) did not fail EPERM");

    /* Allowed syscalls must still succeed */
    int null_fd = (int)syscall(SYS_openat, AT_FDCWD, "/dev/null", O_RDONLY, 0);
    CHECK(null_fd >= 0, "seccomp allowed openat(/dev/null, O_RDONLY) failed");
    CHECK(close(null_fd) == 0, "close(/dev/null) failed");

    uint8_t *sc_page = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(sc_page != MAP_FAILED, "seccomp allowed mmap failed");
    sc_page[0] = 0x5A;
    sc_page[4095] = 0xA5;
    CHECK(madvise(sc_page, 4096, MADV_DONTNEED) == 0, "seccomp allowed madvise(MADV_DONTNEED) failed");
    CHECK(sc_page[0] == 0x00 && sc_page[4095] == 0x00, "seccomp allowed MADV_DONTNEED zero check failed");
    CHECK(munmap(sc_page, 4096) == 0, "seccomp allowed munmap failed");

    /* Send final status reply back to parent over sv[1] */
    char reply[] = "RENDERER_SANDBOX_OK";
    struct iovec riov = { .iov_base = reply, .iov_len = sizeof(reply) - 1 };
    struct msghdr rmsg;
    memset(&rmsg, 0, sizeof(rmsg));
    rmsg.msg_iov = &riov;
    rmsg.msg_iovlen = 1;
    CHECK(sendmsg(ipc_fd, &rmsg, 0) == (ssize_t)(sizeof(reply) - 1),
          "seccomp allowed sendmsg(reply) failed");

    CHECK(close(ipc_fd) == 0, "child close(ipc_fd)");
    printf("[browser_sandbox] renderer_seccomp_bpf_enforced=OK\n");
    _exit(0);
}

static void test_seccomp_prctl_fork_kill(void) {
    pid_t pid = fork();
    CHECK(pid >= 0, "fork(kill_test) failed");
    if (pid == 0) {
        CHECK(prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) == 0, "kill_test PR_SET_NO_NEW_PRIVS");
        struct lxl_sock_filter kill_filter[] = {
            LXL_BPF_STMT(BPF_LD | BPF_W | BPF_ABS, (uint32_t)offsetof(struct lxl_seccomp_data, arch)),
            LXL_BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AUDIT_ARCH_X86_64, 1, 0),
            LXL_BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
            LXL_BPF_STMT(BPF_LD | BPF_W | BPF_ABS, (uint32_t)offsetof(struct lxl_seccomp_data, nr)),
            LXL_BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_socket, 1, 0),
            LXL_BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
            LXL_BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
        };
        struct lxl_sock_fprog prog = {
            .len = (uint16_t)(sizeof(kill_filter) / sizeof(kill_filter[0])),
            .filter = kill_filter,
        };
        CHECK(prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &prog) == 0,
              "prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER) failed");
        CHECK(prctl(PR_GET_SECCOMP, 0, 0, 0, 0) == SECCOMP_MODE_FILTER,
              "kill_test PR_GET_SECCOMP != 2");

        /* Verify inheritance across fork() */
        pid_t gpid = fork();
        CHECK(gpid >= 0, "kill_test grandchild fork failed");
        if (gpid == 0) {
            CHECK(prctl(PR_GET_SECCOMP, 0, 0, 0, 0) == SECCOMP_MODE_FILTER,
                  "grandchild did not inherit seccomp filter");
            (void)syscall(SYS_socket, AF_INET, SOCK_STREAM, 0);
            _exit(99);
        }

        int gst = 0;
        pid_t wg = wait4(gpid, &gst, 0, NULL);
        CHECK(wg == gpid && WIFSIGNALED(gst) && WTERMSIG(gst) == SIGSYS,
              "grandchild expected SIGSYS(%d), got wg=%d status=0x%x sig=%d",
              SIGSYS, (int)wg, gst, WIFSIGNALED(gst) ? WTERMSIG(gst) : -1);

        /* Now child itself triggers SECCOMP_RET_KILL_PROCESS for parent wait4 */
        (void)syscall(SYS_socket, AF_INET, SOCK_STREAM, 0);
        _exit(98);
    }

    int cst = 0;
    pid_t wc = wait4(pid, &cst, 0, NULL);
    CHECK(wc == pid && WIFSIGNALED(cst) && WTERMSIG(cst) == SIGSYS,
          "parent wait4(kill_test) expected SIGSYS(%d), got wc=%d status=0x%x sig=%d",
          SIGSYS, (int)wc, cst, WIFSIGNALED(cst) ? WTERMSIG(cst) : -1);
    printf("[browser_sandbox] seccomp_prctl_fork_kill_sigsys=OK\n");
}

static void test_seccomp_preserved_across_execve(void) {
    pid_t pid = fork();
    CHECK(pid >= 0, "fork(execve_test) failed");
    if (pid == 0) {
        CHECK(prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) == 0, "execve_test PR_SET_NO_NEW_PRIVS");
        struct lxl_sock_filter exec_filter[] = {
            LXL_BPF_STMT(BPF_LD | BPF_W | BPF_ABS, (uint32_t)offsetof(struct lxl_seccomp_data, arch)),
            LXL_BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AUDIT_ARCH_X86_64, 1, 0),
            LXL_BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
            LXL_BPF_STMT(BPF_LD | BPF_W | BPF_ABS, (uint32_t)offsetof(struct lxl_seccomp_data, nr)),
            LXL_BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_socket, 1, 0),
            LXL_BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
            LXL_BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | (EPERM & SECCOMP_RET_DATA)),
        };
        struct lxl_sock_fprog prog = {
            .len = (uint16_t)(sizeof(exec_filter) / sizeof(exec_filter[0])),
            .filter = exec_filter,
        };
        CHECK(syscall(SYS_seccomp, SECCOMP_SET_MODE_FILTER, 0, &prog) == 0,
              "execve_test SYS_seccomp failed");

        char *const argv_post[] = { "/bin/browser_sandbox_test", "--post-exec", NULL };
        char *const envp_post[] = { NULL };
        execve("/bin/browser_sandbox_test", argv_post, envp_post);
        CHECK(0, "execve(/bin/browser_sandbox_test) failed");
    }

    int est = 0;
    pid_t we = waitpid(pid, &est, 0);
    CHECK(we == pid && WIFEXITED(est) && WEXITSTATUS(est) == 0,
          "execve_test child failed we=%d status=0x%x code=%d sig=%d",
          (int)we, est, WIFEXITED(est) ? WEXITSTATUS(est) : -1,
          WIFSIGNALED(est) ? WTERMSIG(est) : -1);
    printf("[browser_sandbox] seccomp_preserved_across_execve=OK\n");
}

int main(int argc, char **argv) {
    if (argc >= 2 && strcmp(argv[1], "--post-exec") == 0) {
        return run_post_exec_mode();
    }

    setvbuf(stdout, NULL, _IONBF, 0);
    setvbuf(stderr, NULL, _IONBF, 0);
    printf("[browser_sandbox @ core 0] starting browser sandbox gate...\n");

    /* =====================================================================
     * 1. Verified sealed memfd
     * ===================================================================== */
    int noseal_fd = sys_memfd_create("noseal", MFD_CLOEXEC);
    CHECK(noseal_fd >= 0, "memfd_create(noseal) failed");
    int ns_fdflags = fcntl(noseal_fd, F_GETFD);
    CHECK(ns_fdflags >= 0 && (ns_fdflags & FD_CLOEXEC) != 0,
          "noseal_fd missing FD_CLOEXEC (0x%x)", ns_fdflags);
    int ns_seals = fcntl(noseal_fd, F_GET_SEALS);
    CHECK(ns_seals == F_SEAL_SEAL, "noseal F_GET_SEALS expected F_SEAL_SEAL(1), got 0x%x", ns_seals);
    errno = 0;
    CHECK(fcntl(noseal_fd, F_ADD_SEALS, F_SEAL_WRITE) == -1 && errno == EPERM,
          "noseal F_ADD_SEALS(F_SEAL_WRITE) expected -1/EPERM, errno=%d", errno);
    CHECK(close(noseal_fd) == 0, "close(noseal_fd)");

    int memfd = sys_memfd_create("browser_fb", MFD_CLOEXEC | MFD_ALLOW_SEALING);
    CHECK(memfd >= 0, "memfd_create(browser_fb) failed");
    CHECK(ftruncate(memfd, FB_SIZE) == 0, "ftruncate(memfd, 65536) failed");

    uint8_t *pattern = malloc(FB_SIZE);
    CHECK(pattern != NULL, "malloc(FB_SIZE) failed");
    fill_deterministic_fb(pattern, FB_SIZE);
    uint64_t expected_hash = fnv1a_64(pattern, FB_SIZE);
    write_all(memfd, pattern, FB_SIZE);

    /* Active PROT_READ|PROT_WRITE MAP_SHARED must block F_SEAL_WRITE with EBUSY */
    void *rw_map = mmap(NULL, FB_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, memfd, 0);
    CHECK(rw_map != MAP_FAILED, "mmap(rw, MAP_SHARED) failed");
    CHECK(fnv1a_64((const uint8_t *)rw_map, FB_SIZE) == expected_hash, "rw_map initial hash mismatch");

    errno = 0;
    CHECK(fcntl(memfd, F_ADD_SEALS, F_SEAL_WRITE) == -1 && errno == EBUSY,
          "F_ADD_SEALS(F_SEAL_WRITE) with live RW MAP_SHARED expected -1/EBUSY(%d), errno=%d",
          EBUSY, errno);

    /* Unmap RW mapping, create live RO MAP_SHARED across sealing, then seal all 4 flags */
    CHECK(munmap(rw_map, FB_SIZE) == 0, "munmap(rw_map) failed");
    void *pre_ro = mmap(NULL, FB_SIZE, PROT_READ, MAP_SHARED, memfd, 0);
    CHECK(pre_ro != MAP_FAILED, "mmap(pre_ro, MAP_SHARED) failed");
    CHECK(fnv1a_64((const uint8_t *)pre_ro, FB_SIZE) == expected_hash, "pre_ro initial hash mismatch");

    CHECK(fcntl(memfd, F_ADD_SEALS, ALL_FOUR_SEALS) == 0,
          "F_ADD_SEALS(SHRINK|GROW|WRITE|SEAL) failed");
    int got_seals = fcntl(memfd, F_GET_SEALS);
    CHECK(got_seals == ALL_FOUR_SEALS, "F_GET_SEALS expected 0x%x, got 0x%x", ALL_FOUR_SEALS, got_seals);

    /* Verify all post-seal restrictions */
    uint8_t one = 0x42;
    errno = 0;
    CHECK(write(memfd, &one, 1) == -1 && errno == EPERM, "write(sealed) expected EPERM");
    errno = 0;
    CHECK(ftruncate(memfd, 4096) == -1 && errno == EPERM, "ftruncate(4096) expected EPERM");
    errno = 0;
    CHECK(ftruncate(memfd, 131072) == -1 && errno == EPERM, "ftruncate(131072) expected EPERM");
    errno = 0;
    CHECK(fcntl(memfd, F_ADD_SEALS, F_SEAL_FUTURE_WRITE) == -1 && errno == EPERM,
          "F_ADD_SEALS(F_SEAL_FUTURE_WRITE) after F_SEAL_SEAL expected EPERM");
    errno = 0;
    CHECK(mmap(NULL, FB_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, memfd, 0) == MAP_FAILED && errno == EPERM,
          "mmap(RW, MAP_SHARED) after F_SEAL_WRITE expected EPERM");
    errno = 0;
    CHECK(mprotect(pre_ro, FB_SIZE, PROT_READ | PROT_WRITE) == -1 && errno == EACCES,
          "mprotect(pre_ro, RW) after F_SEAL_WRITE expected EACCES(%d), errno=%d", EACCES, errno);

    /* Verify MAP_PRIVATE CoW copy succeeds and mutation does NOT modify shared memfd */
    uint8_t *priv_map = mmap(NULL, FB_SIZE, PROT_READ | PROT_WRITE, MAP_PRIVATE, memfd, 0);
    CHECK(priv_map != MAP_FAILED, "mmap(RW, MAP_PRIVATE) on sealed memfd failed");
    CHECK(fnv1a_64(priv_map, FB_SIZE) == expected_hash, "priv_map initial hash mismatch");
    priv_map[0] ^= 0xFF;
    priv_map[4096] ^= 0xFF;
    priv_map[FB_SIZE - 1] ^= 0xFF;
    CHECK(fnv1a_64(priv_map, FB_SIZE) != expected_hash, "priv_map mutation did not take effect");
    CHECK(fnv1a_64((const uint8_t *)pre_ro, FB_SIZE) == expected_hash,
          "priv_map CoW mutation leaked into shared memfd!");
    CHECK(munmap(priv_map, FB_SIZE) == 0, "munmap(priv_map) failed");
    free(pattern);
    printf("[browser_sandbox] sealed_memfd_verified=OK hash=0x%llx\n", (unsigned long long)expected_hash);

    /* =====================================================================
     * 2. AF_UNIX SOCK_SEQPACKET bind/listen/connect/accept + EPROTOTYPE
     *    and SOCK_STREAM SCM_RIGHTS
     * ===================================================================== */
    test_unix_seqpacket_listen_accept_and_mismatch();
    test_unix_stream_scm_rights();

    /* =====================================================================
     * 2+3+4. Renderer child: SOCK_SEQPACKET 4-frame IPC + SCM_RIGHTS +
     *        MADV_DONTNEED + seccomp-bpf
     * ===================================================================== */
    int sv[2];
    CHECK(socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0, sv) == 0,
          "socketpair(SOCK_SEQPACKET) failed");
    int so_type = 0;
    socklen_t optlen = sizeof(so_type);
    CHECK(getsockopt(sv[0], SOL_SOCKET, SO_TYPE, &so_type, &optlen) == 0 && so_type == SOCK_SEQPACKET && so_type == 5,
          "sv[0] SO_TYPE expected SOCK_SEQPACKET(5), got %d", so_type);
    CHECK((fcntl(sv[0], F_GETFD) & FD_CLOEXEC) != 0, "sv[0] missing FD_CLOEXEC");

    int pfd[2];
    CHECK(pipe(pfd) == 0, "pipe() for SCM_RIGHTS failed");
    int sync_p[2];
    CHECK(pipe(sync_p) == 0, "sync pipe() failed");

    uint8_t frame1_hdr[24];
    for (int i = 0; i < 24; i++) frame1_hdr[i] = (uint8_t)(0xA0 + i);
    uint8_t frame3_data[64];
    for (int i = 0; i < 64; i++) frame3_data[i] = (uint8_t)(0x30 + i);
    uint8_t frame4_data[16];
    for (int i = 0; i < 16; i++) frame4_data[i] = (uint8_t)(0xC0 + i);

    pid_t rpid = fork();
    CHECK(rpid >= 0, "fork(renderer) failed");
    if (rpid == 0) {
        /* Renderer must not hold parent copies of memfd, pre_ro, or pipe FDs */
        CHECK(close(sv[0]) == 0, "child close(sv[0])");
        CHECK(close(pfd[0]) == 0, "child close(pfd[0])");
        CHECK(close(pfd[1]) == 0, "child close(pfd[1])");
        CHECK(close(sync_p[1]) == 0, "child close(sync_p[1])");
        CHECK(munmap(pre_ro, FB_SIZE) == 0, "child munmap(pre_ro)");
        CHECK(close(memfd) == 0, "child close(memfd)");
        run_renderer_child(sv[1], sync_p[0], expected_hash, frame1_hdr, frame3_data, frame4_data);
    }

    CHECK(close(sv[1]) == 0, "parent close(sv[1])");
    CHECK(close(sync_p[0]) == 0, "parent close(sync_p[0])");

    /* Send 4 back-to-back binary framed messages BEFORE child receives */
    /* Frame 1: 24-byte header + SCM_RIGHTS [memfd, pfd[1]] */
    struct iovec iov1 = { .iov_base = frame1_hdr, .iov_len = sizeof(frame1_hdr) };
    union {
        char buf[CMSG_SPACE(sizeof(int) * 2)];
        struct cmsghdr align;
    } cbuf1;
    memset(&cbuf1, 0, sizeof(cbuf1));
    struct msghdr msg1;
    memset(&msg1, 0, sizeof(msg1));
    msg1.msg_iov = &iov1;
    msg1.msg_iovlen = 1;
    msg1.msg_control = cbuf1.buf;
    msg1.msg_controllen = CMSG_SPACE(sizeof(int) * 2);
    struct cmsghdr *cmsg1 = CMSG_FIRSTHDR(&msg1);
    CHECK(cmsg1 != NULL, "parent CMSG_FIRSTHDR NULL");
    cmsg1->cmsg_level = SOL_SOCKET;
    cmsg1->cmsg_type = SCM_RIGHTS;
    cmsg1->cmsg_len = CMSG_LEN(sizeof(int) * 2);
    int send_fds[2] = { memfd, pfd[1] };
    memcpy(CMSG_DATA(cmsg1), send_fds, sizeof(send_fds));

    CHECK(sendmsg(sv[0], &msg1, 0) == 24, "parent Frame 1 sendmsg failed");

    /* Immediately close memfd, unmap pre_ro, and close pfd[1] to prove in-flight refcount survival */
    CHECK(munmap(pre_ro, FB_SIZE) == 0, "parent munmap(pre_ro)");
    CHECK(close(memfd) == 0, "parent close(memfd)");
    CHECK(close(pfd[1]) == 0, "parent close(pfd[1])");

    /* Frame 2: 0-byte binary frame */
    struct iovec iov2 = { .iov_base = NULL, .iov_len = 0 };
    struct msghdr msg2;
    memset(&msg2, 0, sizeof(msg2));
    msg2.msg_iov = &iov2;
    msg2.msg_iovlen = 1;
    CHECK(sendmsg(sv[0], &msg2, 0) == 0, "parent Frame 2 (0-byte) sendmsg failed");

    /* Frame 3: 64-byte binary frame */
    struct iovec iov3 = { .iov_base = frame3_data, .iov_len = sizeof(frame3_data) };
    struct msghdr msg3;
    memset(&msg3, 0, sizeof(msg3));
    msg3.msg_iov = &iov3;
    msg3.msg_iovlen = 1;
    CHECK(sendmsg(sv[0], &msg3, 0) == 64, "parent Frame 3 sendmsg failed");

    /* Frame 4: 16-byte binary frame */
    struct iovec iov4 = { .iov_base = frame4_data, .iov_len = sizeof(frame4_data) };
    struct msghdr msg4;
    memset(&msg4, 0, sizeof(msg4));
    msg4.msg_iov = &iov4;
    msg4.msg_iovlen = 1;
    CHECK(sendmsg(sv[0], &msg4, 0) == 16, "parent Frame 4 sendmsg failed");

    /* Release renderer child to consume all 4 frames */
    char go = 'G';
    write_all(sync_p[1], &go, 1);
    CHECK(close(sync_p[1]) == 0, "parent close(sync_p[1])");

    /* Read marker token written by renderer to the SCM_RIGHTS-transferred pipe_wr */
    char pipe_got[16];
    memset(pipe_got, 0, sizeof(pipe_got));
    read_all(pfd[0], pipe_got, sizeof(pipe_got));
    CHECK(memcmp(pipe_got, "SANDBOX_PIPE_OK", 16) == 0, "parent pipe marker mismatch");
    CHECK(close(pfd[0]) == 0, "parent close(pfd[0])");

    /* Receive final status reply from sandboxed renderer over sv[0] */
    char reply_buf[32];
    memset(reply_buf, 0, sizeof(reply_buf));
    struct iovec rpiov = { .iov_base = reply_buf, .iov_len = sizeof(reply_buf) };
    struct msghdr rpmsg;
    memset(&rpmsg, 0, sizeof(rpmsg));
    rpmsg.msg_iov = &rpiov;
    rpmsg.msg_iovlen = 1;
    ssize_t rpn = recvmsg(sv[0], &rpmsg, 0);
    CHECK(rpn == 19 && memcmp(reply_buf, "RENDERER_SANDBOX_OK", 19) == 0,
          "parent final reply mismatch rpn=%zd buf='%.19s'", rpn, reply_buf);
    CHECK(close(sv[0]) == 0, "parent close(sv[0])");

    int rst = 0;
    pid_t wr = waitpid(rpid, &rst, 0);
    CHECK(wr == rpid && WIFEXITED(rst) && WEXITSTATUS(rst) == 0,
          "renderer child failed wr=%d status=0x%x code=%d sig=%d",
          (int)wr, rst, WIFEXITED(rst) ? WEXITSTATUS(rst) : -1,
          WIFSIGNALED(rst) ? WTERMSIG(rst) : -1);

    /* =====================================================================
     * 4b & 4c. prctl(PR_SET_SECCOMP) + fork inheritance + KILL_PROCESS +
     *          seccomp filter preservation across execve
     * ===================================================================== */
    test_seccomp_prctl_fork_kill();
    test_seccomp_preserved_across_execve();

    printf("[browser_sandbox @ core 0] BROWSER_SANDBOX_GATE_PASS\n");
    return 0;
}
"""


def build_kernel(tmpdir: Path) -> Path:
    kbuild = tmpdir / "kernel_build"
    res = e2e.run_checked(
        [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
        env={"BUILD_DIR": str(kbuild)},
    )
    for line in res.stdout.splitlines():
        if line.startswith("VERIFIED:") or line.startswith("PASS:"):
            print(f"  {line}")
    kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"
    e2e.assert_no_locks_or_mem_xchg(
        kernel_elf,
        disasm_text=(kbuild / "kernel.disasm.txt").read_text(),
        label="browser_sandbox kernel.elf",
    )
    e2e.verify_kernel_elf_invariants(
        kernel_elf,
        kbuild / "kernel.disasm.txt",
        "browser_sandbox kernel.elf",
    )
    return kbuild


def run_browser_sandbox_gate(tmpdir: Path, kbuild: Path) -> None:
    print("[Browser Sandbox Gate] Building and running live QEMU/KVM browser sandbox test...")
    sdir = tmpdir / "browser_sandbox"
    iso_root = sdir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    test_c = sdir / "browser_sandbox_test.c"
    test_c.write_text(BROWSER_SANDBOX_C)
    test_elf = boot_dir / "browser_sandbox_test.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(test_c), "-o", str(test_elf),
    ])

    # Package the same static binary into initrd at /bin/browser_sandbox_test
    # so execve("/bin/browser_sandbox_test", ...) works for seccomp-across-execve.
    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, "bin/browser_sandbox_test", test_elf.read_bytes(), 0o755)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/browser_sandbox_test.elf\n"
        "    module_cmdline: browser_sandbox_test\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    disk_path = sdir / "disk.raw"
    disk_path.write_bytes(e2e.DISK_LINE * 16384)  # 1 MiB

    iso_path = sdir / "kernel.iso"
    e2e.build_limine_iso(iso_root, iso_path)

    t0 = time.monotonic()
    rc, log = e2e.run_qemu_iso(iso_path, disk_path, timeout=60, smp=2)
    elapsed = time.monotonic() - t0

    if rc != 33:
        raise RuntimeError(f"Browser Sandbox Gate QEMU exited with {rc} (expected 33)\n{log}")

    required_markers = (
        "[core 0] LexellKernel booting (shared-nothing, 2 x 16 KiB stacks, 0 kworkers)",
        "[core 0] mounted ustar initramfs",
        "[browser_sandbox] sealed_memfd_verified=OK",
        "[browser_sandbox] unix_seqpacket_bind_listen_accept_eprototype=OK",
        "[browser_sandbox] unix_stream_scm_rights=OK",
        "[browser_sandbox] seqpacket_4frames_scm_rights=OK",
        "[browser_sandbox] madv_dontneed_anon_and_shared_memfd=OK",
        "[browser_sandbox] renderer_seccomp_bpf_enforced=OK",
        "[browser_sandbox] seccomp_prctl_fork_kill_sigsys=OK",
        "[browser_sandbox] post_exec: PR_GET_SECCOMP=2 socket=EPERM OK",
        "[browser_sandbox] seccomp_preserved_across_execve=OK",
        "[browser_sandbox @ core 0] BROWSER_SANDBOX_GATE_PASS",
        "[core 0] process exited cleanly with status 0",
    )
    for marker in required_markers:
        if marker not in log:
            raise RuntimeError(f"Missing Browser Sandbox Gate marker {marker!r}:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Browser Sandbox Gate log:\n{log}")

    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 22:
        raise RuntimeError(
            f"Browser Sandbox Gate leaked physical frames! Expected live_pages == 22 (zero-leak baseline), "
            f"got live_pages={live_pages}\n{log}"
        )

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Browser Sandbox Gate: QEMU exit=33, ticks={ticks}, syscalls={syscalls}, "
        f"preempts={preempts}, virtio_irqs={virtio_irqs}, live_pages={live_pages} (== 22 baseline), "
        f"elapsed={elapsed:.2f}s"
    )


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-browser-sandbox-") as td:
        tmpdir = Path(td)
        kbuild = build_kernel(tmpdir)
        run_browser_sandbox_gate(tmpdir, kbuild)
    return 0


if __name__ == "__main__":
    sys.exit(main())
