#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>

#ifndef FUTEX_WAIT
#define FUTEX_WAIT 0
#endif
#ifndef FUTEX_WAKE
#define FUTEX_WAKE 1
#endif
#ifndef FUTEX_PRIVATE_FLAG
#define FUTEX_PRIVATE_FLAG 128
#endif
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/select.h>
#include <sys/sendfile.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/uio.h>
#include <sys/un.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#ifndef FUZZ_SEED
#define FUZZ_SEED 42ULL
#endif

/* Ensure x86-64 Linux syscall numbers are defined even if musl headers omit some */
#ifndef __NR_statx
#define __NR_statx 332
#endif
#ifndef __NR_renameat2
#define __NR_renameat2 316
#endif
#ifndef __NR_getrandom
#define __NR_getrandom 318
#endif
#ifndef __NR_memfd_create
#define __NR_memfd_create 319
#endif
#ifndef __NR_ioprio_set
#define __NR_ioprio_set 251
#endif
#ifndef __NR_getdents64
#define __NR_getdents64 217
#endif
#ifndef __NR_ppoll
#define __NR_ppoll 271
#endif
#ifndef __NR_dup3
#define __NR_dup3 292
#endif
#ifndef __NR_pipe2
#define __NR_pipe2 293
#endif
#ifndef __NR_epoll_create1
#define __NR_epoll_create1 291
#endif
#ifndef __NR_epoll_ctl
#define __NR_epoll_ctl 233
#endif
#ifndef __NR_epoll_wait
#define __NR_epoll_wait 232
#endif
#ifndef __NR_futex
#define __NR_futex 202
#endif
#ifndef __NR_gettid
#define __NR_gettid 186
#endif
#ifndef __NR_rt_sigqueueinfo
#define __NR_rt_sigqueueinfo 129
#endif
#ifndef __NR_sched_rr_get_interval
#define __NR_sched_rr_get_interval 148
#endif
#ifndef __NR_settimeofday
#define __NR_settimeofday 164
#endif
#ifndef __NR_readahead
#define __NR_readahead 187
#endif
#ifndef __NR_rt_tgsigqueueinfo
#define __NR_rt_tgsigqueueinfo 297
#endif
#ifndef __NR_mlock2
#define __NR_mlock2 325
#endif
#ifndef __NR_fchroot
#define __NR_fchroot 472
#endif
#ifndef __NR_splice
#define __NR_splice 275
#endif
#ifndef __NR_tee
#define __NR_tee 276
#endif
#ifndef __NR_vmsplice
#define __NR_vmsplice 278
#endif
#ifndef __NR_openat2
#define __NR_openat2 437
#endif
#ifndef __NR_mknod
#define __NR_mknod 133
#endif
#ifndef __NR_mknodat
#define __NR_mknodat 259
#endif
#ifndef __NR_mseal
#define __NR_mseal 462
#endif

/* Lexell-native syscalls (1450..1481) */
#define SYS_LEXELL_SETUP_RINGS      1450
#define SYS_LEXELL_PARK             1451
#define SYS_LEXELL_SET_ENCLAVE      1452
#define SYS_LEXELL_KEXEC_CORE       1456
#define SYS_LEXELL_KICK             1457
#define SYS_LEXELL_TEST_SOFT_TRAP   1459
#define SYS_LEXELL_VFIO_CLAIM       1460
#define SYS_LEXELL_VFIO_BIND_IRQ    1461
#define SYS_LEXELL_VFIO_RELEASE     1462
#define SYS_LEXELL_VFIO_POLL_FAULTS 1463
#define SYS_LEXELL_FS_MOUNT         1465
#define SYS_LEXELL_FS_POLL          1466
#define SYS_LEXELL_BLK_BATCH        1467
#define SYS_LEXELL_DROP_CAPS        1468
#define SYS_LEXELL_VM_CREATE        1469
#define SYS_LEXELL_VM_MAP_MEM       1470
#define SYS_LEXELL_VM_RUN           1471
#define SYS_LEXELL_VM_DESTROY       1472
#define SYS_LEXELL_SET_VIP_TABLE    1473
#define SYS_LEXELL_SET_SERVICE_CTX  1474
#define SYS_LEXELL_NETDEV_ATTACH    1475
#define SYS_LEXELL_TTY_INJECT       1478

#define CAP_SYS_HOTSWAP (1ULL << 0)
#define CAP_HW_VFIO     (1ULL << 1)
#define CAP_SYS_MOUNT   (1ULL << 2)
#define CAP_NET_PRIV    (1ULL << 3)
#define CAP_WLM_ADMIN   (1ULL << 4)
#define CAP_ALL         0xffffffffffffffffULL

#ifndef MFD_CLOEXEC
#define MFD_CLOEXEC 0x0001U
#endif
#ifndef FIONREAD
#define FIONREAD 0x541B
#endif
#ifndef TCGETS
#define TCGETS 0x5401
#endif
#ifndef TIOCGWINSZ
#define TIOCGWINSZ 0x5413
#endif
#ifndef AT_FDCWD
#define AT_FDCWD (-100)
#endif

static inline int64_t raw_syscall6(
    uint64_t n, uint64_t a1, uint64_t a2, uint64_t a3,
    uint64_t a4, uint64_t a5, uint64_t a6
) {
    int64_t ret;
    register uint64_t r10 __asm__("r10") = a4;
    register uint64_t r8  __asm__("r8")  = a5;
    register uint64_t r9  __asm__("r9")  = a6;
    __asm__ volatile(
        "syscall"
        : "=a"(ret)
        : "a"(n), "D"(a1), "S"(a2), "d"(a3), "r"(r10), "r"(r8), "r"(r9)
        : "rcx", "r11", "memory"
    );
    return ret;
}

static inline int64_t sc0(uint64_t n) { return raw_syscall6(n, 0, 0, 0, 0, 0, 0); }
static inline int64_t sc1(uint64_t n, uint64_t a1) { return raw_syscall6(n, a1, 0, 0, 0, 0, 0); }
static inline int64_t sc2(uint64_t n, uint64_t a1, uint64_t a2) { return raw_syscall6(n, a1, a2, 0, 0, 0, 0); }
static inline int64_t sc3(uint64_t n, uint64_t a1, uint64_t a2, uint64_t a3) { return raw_syscall6(n, a1, a2, a3, 0, 0, 0); }
static inline int64_t sc4(uint64_t n, uint64_t a1, uint64_t a2, uint64_t a3, uint64_t a4) { return raw_syscall6(n, a1, a2, a3, a4, 0, 0); }
static inline int64_t sc5(uint64_t n, uint64_t a1, uint64_t a2, uint64_t a3, uint64_t a4, uint64_t a5) { return raw_syscall6(n, a1, a2, a3, a4, a5, 0); }
static inline int64_t sc6(uint64_t n, uint64_t a1, uint64_t a2, uint64_t a3, uint64_t a4, uint64_t a5, uint64_t a6) { return raw_syscall6(n, a1, a2, a3, a4, a5, a6); }

static inline int is_neg_errno(int64_t r) {
    return (r < 0 && r >= -4095);
}

/* Deterministic SplitMix64 PRNG */
static uint64_t rng_next(uint64_t *state) {
    uint64_t z = (*state += 0x9e3779b97f4a7c15ULL);
    z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
    z = (z ^ (z >> 27)) * 0x94d049bb133111ebULL;
    return z ^ (z >> 31);
}

static uint64_t load_seed(int argc, char **argv) {
    if (argc >= 2 && argv[1] && argv[1][0] != '\0') {
        return strtoull(argv[1], NULL, 0);
    }
    int fd = open("/etc/fuzz_seed", O_RDONLY);
    if (fd >= 0) {
        char buf[64];
        ssize_t n = read(fd, buf, sizeof(buf) - 1);
        close(fd);
        if (n > 0) {
            buf[n] = '\0';
            return strtoull(buf, NULL, 0);
        }
    }
    return (uint64_t)FUZZ_SEED;
}

/* Shared counters & adversarial page fixtures */
static uint64_t g_total_ops = 0;
static uint64_t g_bad_ptr_rejected = 0;
static uint64_t g_failures = 0;

static uint8_t *g_prot_none_page = NULL;
static uint8_t *g_prot_ro_page = NULL;
static uint8_t *g_straddle_base = NULL; /* 2 pages mapped, 2nd page unmapped -> base+4092 straddles */
static uint8_t  g_valid_rw_buf[4096] __attribute__((aligned(4096)));

#define RO_CANARY 0x5AU

static void check_ro_canary(const char *where) {
    for (size_t i = 0; i < 4096; i++) {
        if (g_prot_ro_page[i] != RO_CANARY) {
            fprintf(stderr, "FAIL [%s]: PROT_READ canary corrupted at off=%zu (got 0x%02x != 0x%02x)\n",
                    where, i, (unsigned)g_prot_ro_page[i], (unsigned)RO_CANARY);
            g_failures++;
            return;
        }
    }
}

typedef struct {
    const char *name;
    uint64_t addr;
    int is_readable;   /* 1 only for PROT_READ page (valid for kernel READ, invalid for kernel WRITE) */
    int is_straddler;  /* partial valid prefix */
} BadAddr;

static BadAddr g_bad_addrs[16];
static int g_num_bad_addrs = 0;

static void init_bad_addrs(void) {
    /* Place special fixture pages away from 0x2000_0000_0000 so 0x2000_0000_0000 remains unmapped */
    g_prot_none_page = (uint8_t *)mmap(
        (void *)0x0000310000000000ULL, 4096, PROT_NONE,
        MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0
    );
    if (g_prot_none_page == MAP_FAILED) {
        g_prot_none_page = (uint8_t *)mmap(NULL, 4096, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    }
    g_prot_ro_page = (uint8_t *)mmap(
        (void *)0x0000310000010000ULL, 4096, PROT_READ | PROT_WRITE,
        MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0
    );
    if (g_prot_ro_page == MAP_FAILED) {
        g_prot_ro_page = (uint8_t *)mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    }
    memset(g_prot_ro_page, RO_CANARY, 4096);
    if (mprotect(g_prot_ro_page, 4096, PROT_READ) != 0) {
        fprintf(stderr, "FAIL: mprotect RO page failed errno=%d\n", errno);
        _exit(2);
    }

    g_straddle_base = (uint8_t *)mmap(
        (void *)0x0000310000020000ULL, 8192, PROT_READ | PROT_WRITE,
        MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0
    );
    if (g_straddle_base == MAP_FAILED) {
        g_straddle_base = (uint8_t *)mmap(NULL, 8192, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    }
    memset(g_straddle_base, 'A', 4096);
    munmap(g_straddle_base + 4096, 4096);

    memset(g_valid_rw_buf, 'Z', sizeof(g_valid_rw_buf));

    int n = 0;
    g_bad_addrs[n++] = (BadAddr){ "NULL",            0x0ULL, 0, 0 };
    g_bad_addrs[n++] = (BadAddr){ "LOW_UNMAPPED",    0x1000ULL, 0, 0 };
    g_bad_addrs[n++] = (BadAddr){ "MID_UNMAPPED",    0x0000200000000000ULL, 0, 0 };
    g_bad_addrs[n++] = (BadAddr){ "NONCANON_DEAD",   0xdeadbeef00001000ULL, 0, 0 };
    g_bad_addrs[n++] = (BadAddr){ "NONCANON_MSB",    0x8000000000000000ULL, 0, 0 };
    /* Non-canonical aliases of valid user buffer: bits 63..48 set, bit 47 = 0 */
    g_bad_addrs[n++] = (BadAddr){ "NONCANON_ALIAS1", 0x8000000000000000ULL | (uint64_t)(uintptr_t)g_valid_rw_buf, 0, 0 };
    g_bad_addrs[n++] = (BadAddr){ "NONCANON_ALIAS2", 0x0001000000000000ULL | (uint64_t)(uintptr_t)g_valid_rw_buf, 0, 0 };
    g_bad_addrs[n++] = (BadAddr){ "KERN_HHDM",       0xffff800000001000ULL, 0, 0 };
    g_bad_addrs[n++] = (BadAddr){ "KERN_HIHALF",     0xffffffff80000000ULL, 0, 0 };
    g_bad_addrs[n++] = (BadAddr){ "KERN_TOP",        0xfffffffffffff000ULL, 0, 0 };
    g_bad_addrs[n++] = (BadAddr){ "STACK_BOUNDARY",  0x00007ffffffefffdULL, 0, 1 };
    g_bad_addrs[n++] = (BadAddr){ "USER_KERN_EDGE",  0x00007ffffffffff8ULL, 0, 0 };
    g_bad_addrs[n++] = (BadAddr){ "PROT_NONE",       (uint64_t)(uintptr_t)g_prot_none_page, 0, 0 };
    g_bad_addrs[n++] = (BadAddr){ "PROT_READ",       (uint64_t)(uintptr_t)g_prot_ro_page, 1, 0 };
    g_bad_addrs[n++] = (BadAddr){ "PAGE_STRADDLE",   (uint64_t)(uintptr_t)(g_straddle_base + 4095), 0, 1 };
    g_num_bad_addrs = n;
}

static void cleanup_bad_addrs(void) {
    if (g_prot_none_page && g_prot_none_page != MAP_FAILED) munmap(g_prot_none_page, 4096);
    if (g_prot_ro_page && g_prot_ro_page != MAP_FAILED) munmap(g_prot_ro_page, 4096);
    if (g_straddle_base && g_straddle_base != MAP_FAILED) munmap(g_straddle_base, 4096);
}

static void assert_rejected(const char *sc_name, const BadAddr *ba, int64_t ret, int allow_partial_straddle) {
    g_total_ops++;
    if (is_neg_errno(ret)) {
        g_bad_ptr_rejected++;
        return;
    }
    if (allow_partial_straddle && ba->is_straddler && ret >= 0 && ret <= 4) {
        /* A short read/write stopping cleanly at the unmapped page boundary (<= 4 bytes) is valid POSIX */
        g_bad_ptr_rejected++;
        return;
    }
    fprintf(stderr, "FAIL [Phase1]: %s(%s=0x%llx) unexpectedly returned %lld (expected negative errno)!\n",
            sc_name, ba->name, (unsigned long long)ba->addr, (long long)ret);
    g_failures++;
}

static void assert_kernel_never_ok(const char *sc_name, uint64_t addr, int64_t ret) {
    g_total_ops++;
    if (is_neg_errno(ret)) {
        g_bad_ptr_rejected++;
        return;
    }
    fprintf(stderr, "FAIL [Phase1]: %s(addr=0x%llx) unexpectedly returned %lld!\n",
            sc_name, (unsigned long long)addr, (long long)ret);
    g_failures++;
}

/* ============================================================================
 * Phase 1: Adversarial Pointer & Boundary Torture (deterministic sweep)
 * ============================================================================ */
static void run_phase1(void) {
    printf("[syscall_fuzzer] Phase 1: Adversarial Pointer & Boundary Torture (%d addr classes)...\n",
           g_num_bad_addrs);

    /* Create real, populated FDs so syscalls actually enter copyToUser/copyFromUser */
    int file_fd = open("/tmp/fuzz_p1_file", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (file_fd < 0) {
        fprintf(stderr, "FAIL: open /tmp/fuzz_p1_file errno=%d\n", errno);
        g_failures++;
        return;
    }
    char seed_data[256];
    memset(seed_data, 'Q', sizeof(seed_data));
    if (write(file_fd, seed_data, sizeof(seed_data)) != (ssize_t)sizeof(seed_data)) {
        fprintf(stderr, "FAIL: seed write failed\n");
        g_failures++;
    }
    lseek(file_fd, 0, SEEK_SET);

    int dir_fd = open("/tmp", O_RDONLY | O_DIRECTORY);
    symlink("/tmp/fuzz_p1_file", "/tmp/fuzz_p1_sym");

    int pipe_fds[2] = { -1, -1 };
    if (pipe2(pipe_fds, O_NONBLOCK) != 0) {
        fprintf(stderr, "FAIL: pipe2 failed\n");
        g_failures++;
    }
    int sv[2] = { -1, -1 };
    if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK, 0, sv) != 0) {
        fprintf(stderr, "FAIL: socketpair failed\n");
        g_failures++;
    }
    int epfd = epoll_create1(EPOLL_CLOEXEC);
    int inet_fd = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0);

    /* Keep pipe and unix socket non-empty before read/recv tests */
    if (pipe_fds[1] >= 0) { (void)write(pipe_fds[1], seed_data, 128); }
    if (sv[1] >= 0)       { (void)send(sv[1], seed_data, 128, 0); }

    const uint64_t bad_lens[] = {
        0xffffffffffffffffULL,
        0x7fffffffffffffffULL,
        0x100000000000ULL,
        0x0000800000000000ULL,
    };

    for (int i = 0; i < g_num_bad_addrs; i++) {
        const BadAddr *ba = &g_bad_addrs[i];
        uint64_t p = ba->addr;

        /* Keep straddler byte non-NUL so C-strings at PAGE_STRADDLE always cross into unmapped page */
        g_straddle_base[4095] = 'A';

        /* Refill pipe/socket/file offset so read paths have data ready */
        lseek(file_fd, 0, SEEK_SET);
        if (pipe_fds[1] >= 0) { (void)write(pipe_fds[1], "ABCDEFGH", 8); }
        if (sv[1] >= 0)       { (void)send(sv[1], "ABCDEFGH", 8, 0); }

        /* --- Kernel-writes-to-user syscalls (ALL bad addrs including PROT_READ MUST FAIL) --- */
        assert_rejected("read(file)", ba, sc3(__NR_read, file_fd, p, 32), 1);
        assert_rejected("read(pipe)", ba, sc3(__NR_read, pipe_fds[0], p, 8), 1);
        assert_rejected("pread64",    ba, sc4(__NR_pread64, file_fd, p, 32, 0), 1);

        struct iovec iov_bad = { .iov_base = (void *)(uintptr_t)p, .iov_len = 32 };
        assert_rejected("readv(bad_iov_ptr)", ba, sc3(__NR_readv, file_fd, p, 1), 0);
        assert_rejected("readv(bad_iov_base)", ba, sc3(__NR_readv, file_fd, (uint64_t)(uintptr_t)&iov_bad, 1), 1);

        assert_rejected("stat(buf)",   ba, sc2(__NR_stat, (uint64_t)(uintptr_t)"/tmp/fuzz_p1_file", p), 0);
        assert_rejected("lstat(buf)",  ba, sc2(__NR_lstat, (uint64_t)(uintptr_t)"/tmp/fuzz_p1_sym", p), 0);
        assert_rejected("fstat(buf)",  ba, sc2(__NR_fstat, file_fd, p), 0);
        assert_rejected("statx(buf)",  ba, sc5(__NR_statx, (uint64_t)AT_FDCWD, (uint64_t)(uintptr_t)"/tmp/fuzz_p1_file", 0, 0x7ff, p), 0);
        assert_rejected("readlinkat(buf)", ba, sc4(__NR_readlinkat, (uint64_t)AT_FDCWD, (uint64_t)(uintptr_t)"/tmp/fuzz_p1_sym", p, 64), 0);
        if (!ba->is_straddler) {
            assert_rejected("getcwd",      ba, sc2(__NR_getcwd, p, 64), 0);
        }
        if (dir_fd >= 0) {
            lseek(dir_fd, 0, SEEK_SET);
            assert_rejected("getdents64", ba, sc3(__NR_getdents64, dir_fd, p, 256), 0);
        }
        assert_rejected("pipe2",       ba, sc2(__NR_pipe2, p, O_NONBLOCK), 0);
        assert_rejected("socketpair",  ba, sc4(__NR_socketpair, AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK, 0, p), 0);

        /* recvfrom / recvmsg */
        assert_rejected("recvfrom(buf)", ba, sc6(__NR_recvfrom, sv[0], p, 8, MSG_DONTWAIT, 0, 0), 1);
        struct msghdr mh_r;
        memset(&mh_r, 0, sizeof(mh_r));
        mh_r.msg_iov = &iov_bad;
        mh_r.msg_iovlen = 1;
        assert_rejected("recvmsg(hdr)",  ba, sc3(__NR_recvmsg, sv[0], p, MSG_DONTWAIT), 0);
        assert_rejected("recvmsg(base)", ba, sc3(__NR_recvmsg, sv[0], (uint64_t)(uintptr_t)&mh_r, MSG_DONTWAIT), 1);

        socklen_t slen = 16;
        uint8_t optbuf[16];
        assert_rejected("getsockopt(val)", ba, sc5(__NR_getsockopt, sv[0], SOL_SOCKET, SO_TYPE, p, (uint64_t)(uintptr_t)&slen), 0);
        assert_rejected("getsockopt(len)", ba, sc5(__NR_getsockopt, sv[0], SOL_SOCKET, SO_TYPE, (uint64_t)(uintptr_t)optbuf, p), 0);
        if (!ba->is_straddler) {
            slen = 16;
            assert_rejected("getsockname(sa)",  ba, sc3(__NR_getsockname, sv[0], p, (uint64_t)(uintptr_t)&slen), 0);
            assert_rejected("getsockname(len)", ba, sc3(__NR_getsockname, sv[0], (uint64_t)(uintptr_t)optbuf, p), 0);
            slen = 16;
            assert_rejected("getpeername(sa)",  ba, sc3(__NR_getpeername, sv[0], p, (uint64_t)(uintptr_t)&slen), 0);
            assert_rejected("getpeername(len)", ba, sc3(__NR_getpeername, sv[0], (uint64_t)(uintptr_t)optbuf, p), 0);
        }

        assert_rejected("uname",         ba, sc1(__NR_uname, p), 0);
        assert_rejected("clock_gettime", ba, sc2(__NR_clock_gettime, CLOCK_MONOTONIC, p), 0);
        assert_rejected("sched_rr_get_interval", ba, sc2(__NR_sched_rr_get_interval, 0, p), 0);
        if (p != 0) {
            /* Linux ABI allows gettimeofday(NULL, NULL) == 0 */
            assert_rejected("gettimeofday(tv)", ba, sc2(__NR_gettimeofday, p, 0), 0);
            assert_rejected("gettimeofday(tz)", ba, sc2(__NR_gettimeofday, 0, p), 0);
        }
        assert_rejected("getrandom",     ba, sc3(__NR_getrandom, p, 32, 0), 1);

        /* sendfile with bad offset pointer (reads and writes *offset; NULL is valid in Linux ABI) */
        if (p != 0) {
            assert_rejected("sendfile(off)", ba, sc4(__NR_sendfile, pipe_fds[1], file_fd, p, 16), 0);
        }

        /* ioctl / fcntl with bad output pointer */
        if (p != 0) {
            int64_t r_io = sc3(__NR_ioctl, pipe_fds[0], FIONREAD, p);
            assert_rejected("ioctl(FIONREAD)", ba, r_io, 0);
        }
        /* sigaction / sigprocmask / sigaltstack output */
        if (p != 0) {
            assert_rejected("rt_sigaction(old)",   ba, sc4(__NR_rt_sigaction, SIGUSR1, 0, p, 8), 0);
            assert_rejected("rt_sigprocmask(old)", ba, sc4(__NR_rt_sigprocmask, SIG_BLOCK, 0, p, 8), 0);
            assert_rejected("sigaltstack(old)",    ba, sc2(__NR_sigaltstack, 0, p), 0);
        }

        /* epoll_wait with bad events output buffer: add a ready FD so kernel attempts write */
        if (epfd >= 0) {
            struct epoll_event ev;
            ev.events = EPOLLIN;
            ev.data.u64 = 1;
            (void)epoll_ctl(epfd, EPOLL_CTL_ADD, pipe_fds[0], &ev);
            assert_rejected("epoll_wait", ba, sc4(__NR_epoll_wait, epfd, p, 4, 0), 0);
            (void)epoll_ctl(epfd, EPOLL_CTL_DEL, pipe_fds[0], NULL);
        }

        /* --- Kernel-reads-from-user syscalls (skip PROT_READ since reading PROT_READ is legal!) --- */
        g_straddle_base[4095] = 'A';
        if (!ba->is_readable) {
            assert_rejected("write(file)",  ba, sc3(__NR_write, file_fd, p, 32), 1);
            assert_rejected("write(pipe)",  ba, sc3(__NR_write, pipe_fds[1], p, 8), 1);
            assert_rejected("pwrite64",     ba, sc4(__NR_pwrite64, file_fd, p, 32, 0), 1);
            assert_rejected("writev(ptr)",  ba, sc3(__NR_writev, file_fd, p, 1), 0);
            assert_rejected("writev(base)", ba, sc3(__NR_writev, file_fd, (uint64_t)(uintptr_t)&iov_bad, 1), 1);

            /* Skip C-string path mutations on STACK_BOUNDARY (tail of argv[0] is null-terminated there) */
            if (p != 0x00007ffffffefffdULL) {
                assert_rejected("openat(path)", ba, sc4(__NR_openat, (uint64_t)AT_FDCWD, p, O_RDONLY, 0), 0);
                struct stat st_ok;
                assert_rejected("stat(path)",   ba, sc2(__NR_stat, p, (uint64_t)(uintptr_t)&st_ok), 0);
                assert_rejected("lstat(path)",  ba, sc2(__NR_lstat, p, (uint64_t)(uintptr_t)&st_ok), 0);
                uint8_t stx_ok[256];
                assert_rejected("statx(path)",  ba, sc5(__NR_statx, (uint64_t)AT_FDCWD, p, 0, 0x7ff, (uint64_t)(uintptr_t)stx_ok), 0);
                assert_rejected("access(path)", ba, sc2(__NR_access, p, F_OK), 0);
                assert_rejected("readlinkat(path)", ba, sc4(__NR_readlinkat, (uint64_t)AT_FDCWD, p, (uint64_t)(uintptr_t)g_valid_rw_buf, 64), 0);
                assert_rejected("chdir",        ba, sc1(__NR_chdir, p), 0);
                assert_rejected("mkdirat",      ba, sc3(__NR_mkdirat, (uint64_t)AT_FDCWD, p, 0755), 0);
                assert_rejected("unlinkat",     ba, sc3(__NR_unlinkat, (uint64_t)AT_FDCWD, p, 0), 0);
                assert_rejected("renameat2(1)", ba, sc5(__NR_renameat2, (uint64_t)AT_FDCWD, p, (uint64_t)AT_FDCWD, (uint64_t)(uintptr_t)"/tmp/fuzz_rn", 0), 0);
                assert_rejected("renameat2(2)", ba, sc5(__NR_renameat2, (uint64_t)AT_FDCWD, (uint64_t)(uintptr_t)"/tmp/fuzz_p1_file", (uint64_t)AT_FDCWD, p, 0), 0);
                assert_rejected("symlinkat(1)", ba, sc3(__NR_symlinkat, p, (uint64_t)AT_FDCWD, (uint64_t)(uintptr_t)"/tmp/fuzz_s2"), 0);
                assert_rejected("symlinkat(2)", ba, sc3(__NR_symlinkat, (uint64_t)(uintptr_t)"/tmp/fuzz_p1_file", (uint64_t)AT_FDCWD, p), 0);
                assert_rejected("prctl(SET_NAME)", ba, sc5(__NR_prctl, 15, p, 0, 0, 0), 0);
                assert_rejected("execve(path)",    ba, sc3(__NR_execve, p, 0, 0), 0);
            }

            if (inet_fd >= 0) {
                assert_rejected("bind",    ba, sc3(__NR_bind, inet_fd, p, 16), 0);
                assert_rejected("connect", ba, sc3(__NR_connect, inet_fd, p, 16), 0);
            }
            assert_rejected("sendto(buf)", ba, sc6(__NR_sendto, sv[1], p, 8, MSG_DONTWAIT, 0, 0), 1);
            struct msghdr mh_s;
            memset(&mh_s, 0, sizeof(mh_s));
            mh_s.msg_iov = &iov_bad;
            mh_s.msg_iovlen = 1;
            assert_rejected("sendmsg(hdr)",  ba, sc3(__NR_sendmsg, sv[1], p, MSG_DONTWAIT), 0);
            assert_rejected("sendmsg(base)", ba, sc3(__NR_sendmsg, sv[1], (uint64_t)(uintptr_t)&mh_s, MSG_DONTWAIT), 1);
            assert_rejected("setsockopt",    ba, sc5(__NR_setsockopt, sv[0], SOL_SOCKET, SO_REUSEADDR, p, 4), 0);

            /* poll / ppoll / select */
            assert_rejected("poll",  ba, sc3(__NR_poll, p, 1, 0), 0);
            struct timespec ts0 = { 0, 0 };
            assert_rejected("ppoll(fds)", ba, sc5(__NR_ppoll, p, 1, (uint64_t)(uintptr_t)&ts0, 0, 8), 0);
            if (p != 0) {
                assert_rejected("ppoll(ts)", ba, sc5(__NR_ppoll, (uint64_t)(uintptr_t)g_valid_rw_buf, 0, p, 0, 8), 0);
                assert_rejected("select(rfds)", ba, sc5(__NR_select, 1, p, 0, 0, (uint64_t)(uintptr_t)&ts0), 0);
                assert_rejected("select(tv)",   ba, sc5(__NR_select, 0, 0, 0, 0, p), 0);
            }
            if (epfd >= 0) {
                assert_rejected("epoll_ctl", ba, sc4(__NR_epoll_ctl, epfd, EPOLL_CTL_ADD, pipe_fds[0], p), 0);
            }
            struct timespec ts_us = { 0, 1000 };
            assert_rejected("futex(WAIT)", ba, sc6(__NR_futex, p, FUTEX_WAIT | FUTEX_PRIVATE_FLAG, 0, (uint64_t)(uintptr_t)&ts_us, 0, 0), 0);
            /* Note: Linux futex(FUTEX_WAKE, bad_addr) returns 0 or -EFAULT; we test kernel never panics, and kernel/non-canon must be rejected or 0 */
            int64_t fw_r = sc6(__NR_futex, p, FUTEX_WAKE | FUTEX_PRIVATE_FLAG, 1, 0, 0, 0);
            g_total_ops++;
            if (is_neg_errno(fw_r) || fw_r == 0) {
                g_bad_ptr_rejected++;
            } else {
                fprintf(stderr, "FAIL [Phase1]: futex(WAKE, %s=0x%llx) returned %lld\n",
                        ba->name, (unsigned long long)p, (long long)fw_r);
                g_failures++;
            }
            if (p != 0) {
                assert_rejected("rt_sigaction(new)",   ba, sc4(__NR_rt_sigaction, SIGUSR1, p, 0, 8), 0);
                assert_rejected("rt_sigprocmask(new)", ba, sc4(__NR_rt_sigprocmask, SIG_BLOCK, p, 0, 8), 0);
                assert_rejected("sigaltstack(new)",    ba, sc2(__NR_sigaltstack, p, 0), 0);
            }
            assert_rejected("nanosleep(req)", ba, sc2(__NR_nanosleep, p, 0), 0);
            assert_rejected("rt_sigqueueinfo(uinfo)", ba, sc3(__NR_rt_sigqueueinfo, (uint64_t)getpid(), SIGUSR1, p), 0);
            assert_rejected("rt_tgsigqueueinfo(uinfo)", ba, sc4(__NR_rt_tgsigqueueinfo, (uint64_t)getpid(), (uint64_t)sc0(__NR_gettid), SIGUSR1, p), 0);
            if (p != 0) {
                assert_rejected("settimeofday(tv)", ba, sc2(__NR_settimeofday, p, 0), 0);
                assert_rejected("settimeofday(tz)", ba, sc2(__NR_settimeofday, 0, p), 0);
            }

            assert_rejected("execve(argv)",    ba, sc3(__NR_execve, (uint64_t)(uintptr_t)"/nonexistent_fuzz_bin", p, 0), 0);

            /* fcntl / ioctl with bad pointer */
            (void)sc3(__NR_fcntl, file_fd, F_GETLK, p);
            g_total_ops++;
            (void)sc3(__NR_ioctl, file_fd, TCGETS, p);
            g_total_ops++;
        }

        /* prctl PR_GET_NAME writes to user buffer (so PROT_READ must also fail!) */
        assert_rejected("prctl(GET_NAME)", ba, sc5(__NR_prctl, 16, p, 0, 0, 0), 0);

        /* VM syscalls on >= USER_STACK_TOP / kernel / non-canonical addresses MUST fail */
        if (p >= 0x00007fffffff0000ULL) {
            assert_kernel_never_ok("mmap(FIXED,bad)", p,
                sc6(__NR_mmap, p & ~0xfffULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, (uint64_t)-1, 0));
            assert_kernel_never_ok("mprotect(bad)", p,
                sc3(__NR_mprotect, p & ~0xfffULL, 4096, PROT_READ));
            assert_kernel_never_ok("munmap(bad)", p,
                sc2(__NR_munmap, p & ~0xfffULL, 4096));
            int64_t madv_r = sc3(__NR_madvise, p & ~0xfffULL, 4096, MADV_DONTNEED);
            /* madvise on kernel/non-canon must return error */
            assert_kernel_never_ok("madvise(bad)", p, madv_r);
        }

        check_ro_canary(ba->name);
    }

    /* Overflow-length sweeps with valid buffer & with bad pointers */
    for (size_t li = 0; li < sizeof(bad_lens) / sizeof(bad_lens[0]); li++) {
        uint64_t blen = bad_lens[li];
        lseek(file_fd, 0, SEEK_SET);
        int64_t r;

        /* mmap / mprotect / munmap / madvise with overflow lengths */
        r = sc6(__NR_mmap, 0, blen, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, (uint64_t)-1, 0);
        assert_kernel_never_ok("mmap(overflow_len)", blen, r);
        r = sc3(__NR_mprotect, (uint64_t)(uintptr_t)g_valid_rw_buf, blen, PROT_READ | PROT_WRITE);
        assert_kernel_never_ok("mprotect(overflow_len)", blen, r);
        r = sc2(__NR_munmap, 0x0000700000000000ULL, blen);
        assert_kernel_never_ok("munmap(overflow_len)", blen, r);
        r = sc3(__NR_madvise, 0x0000700000000000ULL, blen, MADV_DONTNEED);
        assert_kernel_never_ok("madvise(overflow_len)", blen, r);

        /* read/write/pread/pwrite/getrandom with overflow length and bad ptr */
        r = sc3(__NR_read, file_fd, 0xffff800000001000ULL, blen);
        assert_kernel_never_ok("read(kern,ovlen)", blen, r);
        r = sc3(__NR_write, file_fd, 0xffff800000001000ULL, blen);
        assert_kernel_never_ok("write(kern,ovlen)", blen, r);
        r = sc4(__NR_pread64, file_fd, 0xffff800000001000ULL, blen, 0);
        assert_kernel_never_ok("pread64(kern,ovlen)", blen, r);
        r = sc4(__NR_pwrite64, file_fd, 0xffff800000001000ULL, blen, 0);
        assert_kernel_never_ok("pwrite64(kern,ovlen)", blen, r);
        r = sc3(__NR_getrandom, 0xffff800000001000ULL, blen, 0);
        assert_kernel_never_ok("getrandom(kern,ovlen)", blen, r);
        r = sc3(__NR_getrandom, (uint64_t)(uintptr_t)g_prot_ro_page, blen, 0);
        assert_kernel_never_ok("getrandom(ro,ovlen)", blen, r);

        /* readv/writev with overflow iov_len and huge iovcnt */
        struct iovec iov_ov = { .iov_base = g_valid_rw_buf, .iov_len = (size_t)blen };
        r = sc3(__NR_writev, pipe_fds[1], (uint64_t)(uintptr_t)&iov_ov, 1);
        g_total_ops++; /* either errors or clamps safely; never panics */
        (void)r;
        r = sc3(__NR_readv, file_fd, (uint64_t)(uintptr_t)&iov_ov, blen);
        assert_kernel_never_ok("readv(ov_iovcnt)", blen, r);
        r = sc3(__NR_writev, file_fd, (uint64_t)(uintptr_t)&iov_ov, blen);
        assert_kernel_never_ok("writev(ov_iovcnt)", blen, r);
    }

    check_ro_canary("phase1_end");

    if (inet_fd >= 0) close(inet_fd);
    if (epfd >= 0) close(epfd);
    if (sv[0] >= 0) close(sv[0]);
    if (sv[1] >= 0) close(sv[1]);
    if (pipe_fds[0] >= 0) close(pipe_fds[0]);
    if (pipe_fds[1] >= 0) close(pipe_fds[1]);
    if (dir_fd >= 0) close(dir_fd);
    close(file_fd);
    unlink("/tmp/fuzz_p1_sym");
    unlink("/tmp/fuzz_p1_file");

    printf("[syscall_fuzzer] Phase 1 done (ops=%llu rejected=%llu failures=%llu)\n",
           (unsigned long long)g_total_ops,
           (unsigned long long)g_bad_ptr_rejected,
           (unsigned long long)g_failures);
}

/* ============================================================================
 * Phase 2: Adversarial Lexell-Native Syscalls (1450..1481) & Privilege Hardening
 * ============================================================================ */
static void run_phase2(void) {
    printf("[syscall_fuzzer] Phase 2: Adversarial Lexell-Native Syscalls (1450..1481) & Privilege Hardening...\n");

    /* 2a. SYS_LEXELL_SET_ENCLAVE (1452) with invalid qosClass */
    int64_t r;
    r = sc3(SYS_LEXELL_SET_ENCLAVE, 0, 10, 0);
    assert_kernel_never_ok("SET_ENCLAVE(qos=0)", 0, r);
    r = sc3(SYS_LEXELL_SET_ENCLAVE, 99, 10, 0);
    assert_kernel_never_ok("SET_ENCLAVE(qos=99)", 99, r);
    r = sc3(SYS_LEXELL_SET_ENCLAVE, 0xffffffffffffffffULL, 0, 0);
    assert_kernel_never_ok("SET_ENCLAVE(qos=-1)", 0xffffffffffffffffULL, r);

    /* 2b. SYS_LEXELL_FS_MOUNT (1465) with protected paths + real 7-page MAP_SHARED SHM */
    const size_t shm_len = 7 * 4096;
    uint8_t *valid_shm = (uint8_t *)mmap(NULL, shm_len, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    if (valid_shm != MAP_FAILED) {
        memset(valid_shm, 0, shm_len);
        /* Populate LexFsChanCtrl at offset +640 so mount reaches vfs.mountRegisterLexFs!
         * pathArenaVa (+664), dataArenaVa (+672), bulkWrVa (+680), bulkRdVa (+688) */
        uint64_t arena_va = 0x0000320000000000ULL;
        *(uint64_t *)(valid_shm + 664) = arena_va;
        *(uint64_t *)(valid_shm + 672) = arena_va + 0x01000000ULL;
        *(uint64_t *)(valid_shm + 680) = arena_va + 0x02000000ULL;
        *(uint64_t *)(valid_shm + 688) = arena_va + 0x03000000ULL;

        const char *protected_paths[] = { "/proc", "/sys", "/dev", "/tmp", "/run", "/", "" };
        for (size_t i = 0; i < sizeof(protected_paths) / sizeof(protected_paths[0]); i++) {
            r = sc3(SYS_LEXELL_FS_MOUNT, (uint64_t)(uintptr_t)protected_paths[i], (uint64_t)(uintptr_t)valid_shm, 0);
            assert_kernel_never_ok("FS_MOUNT(protected)", i, r);
        }

        /* Bogus flags */
        r = sc3(SYS_LEXELL_FS_MOUNT, (uint64_t)(uintptr_t)"/fuzz_mnt_badflags", (uint64_t)(uintptr_t)valid_shm, 0xff00ULL);
        assert_kernel_never_ok("FS_MOUNT(bad_flags)", 0xff00ULL, r);

        /* Non-null-terminated path straddling into unmapped page */
        r = sc3(SYS_LEXELL_FS_MOUNT, (uint64_t)(uintptr_t)(g_straddle_base + 4000), (uint64_t)(uintptr_t)valid_shm, 0);
        assert_kernel_never_ok("FS_MOUNT(unterminated_path)", 0, r);

        munmap(valid_shm, shm_len);
    }

    /* 2c. SYS_LEXELL_FS_MOUNT with adversarial SHM addresses (unmapped, kernel-VA, PROT_NONE, PROT_READ, private-anon) */
    uint8_t *priv_shm = (uint8_t *)mmap(NULL, shm_len, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (priv_shm != MAP_FAILED) {
        memset(priv_shm, 0, shm_len);
        r = sc3(SYS_LEXELL_FS_MOUNT, (uint64_t)(uintptr_t)"/fuzz_priv_shm", (uint64_t)(uintptr_t)priv_shm, 0);
        assert_kernel_never_ok("FS_MOUNT(private_anon_shm)", (uint64_t)(uintptr_t)priv_shm, r);
        munmap(priv_shm, shm_len);
    }
    for (int i = 0; i < g_num_bad_addrs; i++) {
        uint64_t p = g_bad_addrs[i].addr;
        r = sc3(SYS_LEXELL_FS_MOUNT, (uint64_t)(uintptr_t)"/fuzz_bad_shm", p, 0);
        assert_kernel_never_ok("FS_MOUNT(bad_shm)", p, r);
        r = sc3(SYS_LEXELL_FS_MOUNT, p, (uint64_t)(uintptr_t)g_valid_rw_buf, 0);
        assert_kernel_never_ok("FS_MOUNT(bad_path)", p, r);
    }

    /* 2d. SYS_LEXELL_FS_POLL (1466) with invalid handles */
    const uint64_t bad_handles[] = { 0ULL, (uint64_t)-1, 1ULL, 2ULL, 8ULL, 99ULL, 0x10001ULL, 0xffff0001ULL };
    for (size_t i = 0; i < sizeof(bad_handles) / sizeof(bad_handles[0]); i++) {
        for (uint64_t mode = 0; mode <= 3; mode++) {
            r = sc2(SYS_LEXELL_FS_POLL, bad_handles[i], mode);
            assert_kernel_never_ok("FS_POLL(bad_handle)", bad_handles[i], r);
        }
    }

    /* 2e. Bogus pointer tests on VM / KEXEC / VIP / SERVICE_CTX / VFIO / BLK_BATCH / NETDEV_ATTACH */
    assert_kernel_never_ok("SET_SERVICE_CTX(legacy_ov)", 0x200000000000ULL,
        sc5(SYS_LEXELL_SET_SERVICE_CTX, 1, 0x200000000000ULL, 0, 0, 0));
    assert_kernel_never_ok("SET_SERVICE_CTX(legacy_memlim_ov)", 0x100000000ULL,
        sc5(SYS_LEXELL_SET_SERVICE_CTX, 1, 1, 0, 0x100000000ULL, 0));
    for (int i = 0; i < g_num_bad_addrs; i++) {
        uint64_t p = g_bad_addrs[i].addr;
        assert_kernel_never_ok("KEXEC_CORE(bad)", p, sc1(SYS_LEXELL_KEXEC_CORE, p));
        if (!g_bad_addrs[i].is_readable) {
            assert_kernel_never_ok("SET_VIP_TABLE(bad)", p, sc2(SYS_LEXELL_SET_VIP_TABLE, p, 4));
            assert_kernel_never_ok("SET_SERVICE_CTX(ext_bad)", p, sc5(SYS_LEXELL_SET_SERVICE_CTX, 0x53564358ffffffffULL, p, 36, 0, 0));
        }
        assert_kernel_never_ok("VFIO_CLAIM(bad)", p, sc2(SYS_LEXELL_VFIO_CLAIM, 0x9999, p));
        assert_kernel_never_ok("VFIO_POLL_FAULTS(bad)", p, sc1(SYS_LEXELL_VFIO_POLL_FAULTS, p));
        assert_kernel_never_ok("BLK_BATCH(bad)", p, sc3(SYS_LEXELL_BLK_BATCH, 0, p, 1));
        assert_kernel_never_ok("VM_MAP_MEM(bad)", p, sc4(SYS_LEXELL_VM_MAP_MEM, 999, 0x1000, p, 4096));
        assert_kernel_never_ok("VM_RUN(bad)", p, sc2(SYS_LEXELL_VM_RUN, 999, p));
        assert_kernel_never_ok("VM_DESTROY(bad)", p, sc1(SYS_LEXELL_VM_DESTROY, 999));
        assert_kernel_never_ok("NETDEV_ATTACH(bad)", p, sc1(SYS_LEXELL_NETDEV_ATTACH, p));
    }

    /* 2f. Unprivileged child (all caps dropped via SYS_LEXELL_DROP_CAPS) */
    pid_t cpid = fork();
    if (cpid < 0) {
        fprintf(stderr, "FAIL [Phase2]: fork failed errno=%d\n", errno);
        g_failures++;
    } else if (cpid == 0) {
        uint64_t rem = (uint64_t)sc1(SYS_LEXELL_DROP_CAPS, CAP_ALL);
        if (rem != 0) _exit(10);

        /* SET_ENCLAVE qos=0, qos=1 must return -EPERM; qos=99 must fail */
        if (sc3(SYS_LEXELL_SET_ENCLAVE, 0, 10, 0) != -EPERM) _exit(11);
        if (sc3(SYS_LEXELL_SET_ENCLAVE, 1, 10, 0) != -EPERM) _exit(12);
        if (!is_neg_errno(sc3(SYS_LEXELL_SET_ENCLAVE, 99, 10, 0))) _exit(13);

        /* Privileged native syscalls must fail-closed after DROP_CAPS */
        if (sc1(SYS_LEXELL_KEXEC_CORE, (uint64_t)(uintptr_t)"/bin/init") != -EPERM) _exit(14);
        if (sc3(SYS_LEXELL_FS_MOUNT, (uint64_t)(uintptr_t)"/fuzz_unpriv", (uint64_t)(uintptr_t)g_valid_rw_buf, 0) != -EPERM) _exit(15);
        if (sc2(SYS_LEXELL_SET_VIP_TABLE, (uint64_t)(uintptr_t)g_valid_rw_buf, 1) != -EPERM) _exit(16);
        if (sc5(SYS_LEXELL_SET_SERVICE_CTX, 1, 1, 0x0a000001, 0, 80) != -EPERM) _exit(17);
        if (!is_neg_errno(sc0(SYS_LEXELL_VM_CREATE))) _exit(18);
        if (!is_neg_errno(sc4(SYS_LEXELL_VM_MAP_MEM, 1, 0x1000, (uint64_t)(uintptr_t)g_valid_rw_buf, 4096))) _exit(19);
        if (!is_neg_errno(sc2(SYS_LEXELL_VM_RUN, 1, (uint64_t)(uintptr_t)g_valid_rw_buf))) _exit(20);
        if (!is_neg_errno(sc1(SYS_LEXELL_VM_DESTROY, 1))) _exit(21);
        if (sc2(SYS_LEXELL_VFIO_CLAIM, 0, (uint64_t)(uintptr_t)g_valid_rw_buf) != -EPERM) _exit(22);
        if (sc1(SYS_LEXELL_TTY_INJECT, 'x') != -EPERM) _exit(23);
        if (!is_neg_errno(sc1(SYS_LEXELL_NETDEV_ATTACH, 0))) _exit(24);
        if (!is_neg_errno(sc3(SYS_LEXELL_BLK_BATCH, 0, (uint64_t)(uintptr_t)g_valid_rw_buf, 1))) _exit(25);
        struct timeval tv_unpriv = { .tv_sec = 1700000000, .tv_usec = 0 };
        if (sc2(__NR_settimeofday, (uint64_t)(uintptr_t)&tv_unpriv, 0) != -EPERM) _exit(26);
        int tmp_dfd = open("/tmp", O_RDONLY | O_DIRECTORY);
        if (tmp_dfd >= 0) {
            int64_t fc_r = sc1(__NR_fchroot, (uint64_t)tmp_dfd);
            close(tmp_dfd);
            if (fc_r != -EPERM) _exit(27);
        }
        _exit(0);
    } else {
        int st = 0;
        if (waitpid(cpid, &st, 0) != cpid || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
            fprintf(stderr, "FAIL [Phase2]: unprivileged child failed st=0x%x (exit=%d)\n",
                    st, WIFEXITED(st) ? WEXITSTATUS(st) : -1);
            g_failures++;
        } else {
            g_total_ops += 17;
            g_bad_ptr_rejected += 17;
        }
    }

    /* 2g. Unknown / unimplemented syscall numbers MUST return -ENOSYS (-38) */
    const uint64_t unimpl[] = {
        450ULL, 451ULL, 453ULL, 454ULL, 455ULL, 458ULL, 463ULL, 464ULL, 465ULL, 468ULL,
        476ULL, 477ULL, 479ULL,
        1453ULL, 1454ULL, 1455ULL, 1458ULL, 1464ULL, 1476ULL, 1477ULL, 1479ULL,
        999ULL, 0xffffffffULL, 0xffffffffffffffffULL
    };
    for (size_t i = 0; i < sizeof(unimpl) / sizeof(unimpl[0]); i++) {
        r = sc3(unimpl[i], 0x1234, 0x5678, 0x9abc);
        g_total_ops++;
        if (r != -ENOSYS) {
            fprintf(stderr, "FAIL [Phase2]: unimplemented sysno=%llu returned %lld (expected -ENOSYS=%d)\n",
                    (unsigned long long)unimpl[i], (long long)r, -ENOSYS);
            g_failures++;
        } else {
            g_bad_ptr_rejected++;
        }
    }

    /* 2h. Bundle 7 (openat2 / splice / tee / vmsplice) adversarial rejection */
    {
        uint64_t how_ext[6] = { 0, 0, 0, 1, 0, 0 };
        int pfd[2] = { -1, -1 };
        if (pipe(pfd) == 0) {
            for (int i = 0; i < g_num_bad_addrs; i++) {
                uint64_t p = g_bad_addrs[i].addr;
                assert_kernel_never_ok("openat2(bad_how)", p, sc4(__NR_openat2, (uint64_t)AT_FDCWD, (uint64_t)(uintptr_t)"/", p, 24));
                assert_kernel_never_ok("openat2(bad_path)", p, sc4(__NR_openat2, (uint64_t)AT_FDCWD, p, (uint64_t)(uintptr_t)how_ext, 24));
                assert_kernel_never_ok("splice(bad_off_in)", p, sc6(__NR_splice, (uint64_t)pfd[0], p, (uint64_t)pfd[1], 0, 16, 0));
                assert_kernel_never_ok("vmsplice(bad_iov)", p, sc4(__NR_vmsplice, (uint64_t)pfd[1], p, 1, 0));
            }
            assert_kernel_never_ok("openat2(small)", 0, sc4(__NR_openat2, (uint64_t)AT_FDCWD, (uint64_t)(uintptr_t)"/", (uint64_t)(uintptr_t)how_ext, 16));
            assert_kernel_never_ok("openat2(huge)", 0, sc4(__NR_openat2, (uint64_t)AT_FDCWD, (uint64_t)(uintptr_t)"/", (uint64_t)(uintptr_t)how_ext, 8192));
            assert_kernel_never_ok("openat2(nonzero_ext)", 0, sc4(__NR_openat2, (uint64_t)AT_FDCWD, (uint64_t)(uintptr_t)"/", (uint64_t)(uintptr_t)how_ext, 32));
            assert_kernel_never_ok("splice(same_pipe)", 0, sc6(__NR_splice, (uint64_t)pfd[0], 0, (uint64_t)pfd[1], 0, 8, 0));
            assert_kernel_never_ok("tee(same_pipe)", 0, sc4(__NR_tee, (uint64_t)pfd[0], (uint64_t)pfd[1], 8, 0));
            assert_kernel_never_ok("vmsplice(huge_iov)", 0, sc4(__NR_vmsplice, (uint64_t)pfd[1], (uint64_t)(uintptr_t)g_valid_rw_buf, 1025, 0));
            close(pfd[0]);
            close(pfd[1]);
        }
    }

    /* 2i. Bundle 8 (mknod / mknodat / mseal) adversarial rejection */
    {
        for (int i = 0; i < g_num_bad_addrs; i++) {
            uint64_t p = g_bad_addrs[i].addr;
            assert_kernel_never_ok("mknod(bad_path)", p, sc3(__NR_mknod, p, 0010644, 0));
            assert_kernel_never_ok("mknodat(bad_path)", p, sc4(__NR_mknodat, (uint64_t)AT_FDCWD, p, 0010644, 0));
            if (p == 0 || (p & 0xfffULL) != 0 || p >= 0x00007ffffffff000ULL) {
                assert_kernel_never_ok("mseal(bad_addr)", p, sc3(__NR_mseal, p, 4096, 0));
            }
        }
        assert_kernel_never_ok("mseal(kernel_base)", 0, sc3(__NR_mseal, 0xffff800000000000ULL, 4096, 0));
        assert_kernel_never_ok("mseal(noncanonical)", 0, sc3(__NR_mseal, 0x0000800000000000ULL, 4096, 0));
        assert_kernel_never_ok("mknodat(bad_dirfd)", 0, sc4(__NR_mknodat, 999999ULL, (uint64_t)(uintptr_t)"x", 0010644, 0));
        assert_kernel_never_ok("mknodat(S_IFDIR)", 0, sc4(__NR_mknodat, (uint64_t)AT_FDCWD, (uint64_t)(uintptr_t)"/tmp/fuzz_mknod_dir", 0040755, 0));
        assert_kernel_never_ok("mknod(trailing_slash)", 0, sc3(__NR_mknod, (uint64_t)(uintptr_t)"/tmp/fuzz_mknod_slash/", 0010644, 0));
        assert_kernel_never_ok("mseal(unaligned)", 0, sc3(__NR_mseal, 0x1001, 4096, 0));
        assert_kernel_never_ok("mseal(bad_flags)", 0, sc3(__NR_mseal, 0x100000ULL, 4096, 1));
        assert_kernel_never_ok("mseal(wrap_len)", 0, sc3(__NR_mseal, 0x100000ULL, 0xfffffffffffff001ULL, 0));
        assert_kernel_never_ok("mseal(unmapped)", 0, sc3(__NR_mseal, 0x00003f00deadb000ULL, 4096, 0));
    }

    check_ro_canary("phase2_end");
    printf("[syscall_fuzzer] Phase 2 done (ops=%llu rejected=%llu failures=%llu)\n",
           (unsigned long long)g_total_ops,
           (unsigned long long)g_bad_ptr_rejected,
           (unsigned long long)g_failures);
}

/* ============================================================================
 * Phase 3: Multi-Core Randomized Stateful Fuzzing (4 parallel workers on -smp 4)
 * ============================================================================ */
#define NUM_WORKERS        4
#define OPS_PER_WORKER     1800
#define OPS_PER_AP_THREAD  500
#define FD_POOL_SZ         16
#define MAP_POOL_SZ        8
#define TMP_FILES_PER_W    4

typedef struct {
    uint64_t ops;
    uint64_t bad_rejected;
    uint64_t failures;
} WorkerStats;

static void fuzz_worker(int wid, uint64_t seed, WorkerStats *out_stats) {
    uint64_t rng = seed ^ ((uint64_t)(wid + 1) * 0x9e3779b97f4a7c15ULL);
    int fds[FD_POOL_SZ];
    for (int i = 0; i < FD_POOL_SZ; i++) fds[i] = -1;

    void  *maps[MAP_POOL_SZ];
    size_t map_lens[MAP_POOL_SZ];
    int    map_prots[MAP_POOL_SZ];
    for (int i = 0; i < MAP_POOL_SZ; i++) {
        maps[i] = NULL;
        map_lens[i] = 0;
        map_prots[i] = 0;
    }

    char tmp_names[TMP_FILES_PER_W][40];
    for (int i = 0; i < TMP_FILES_PER_W; i++) {
        snprintf(tmp_names[i], sizeof(tmp_names[i]), "/tmp/fz_%d_%d", wid, i);
    }

    uint32_t futex_word = 0;
    uint8_t io_buf[512];
    memset(io_buf, (uint8_t)(0x30 + wid), sizeof(io_buf));

    uint64_t local_ops = 0;
    uint64_t local_bad_rej = 0;
    uint64_t local_fail = 0;

    for (int step = 0; step < OPS_PER_WORKER; step++) {
        uint64_t r = rng_next(&rng);
        int bucket = (int)(r % 100);
        local_ops++;

        if (bucket < 22) {
            /* --- 22%: Adversarial bad-pointer / bad-FD / overflow-length injection --- */
            const BadAddr *ba = &g_bad_addrs[rng_next(&rng) % (uint64_t)g_num_bad_addrs];
            uint64_t p = ba->addr;
            int fd_pick = (rng_next(&rng) & 1) ? fds[rng_next(&rng) % FD_POOL_SZ] : (int)((rng_next(&rng) % 40) - 5);
            if (fd_pick >= 0 && fd_pick <= 2) fd_pick = -1; /* keep stdout/stderr untouched */
            uint64_t len_pick = (rng_next(&rng) & 3) == 0 ? 0xffffffffffffffffULL : (uint64_t)((rng_next(&rng) % 64) + 1);
            int op = (int)(rng_next(&rng) % 14);
            int64_t res = -EINVAL;
            switch (op) {
                case 0:  res = sc3(__NR_read, (uint64_t)(int64_t)fd_pick, p, len_pick); break;
                case 1:  res = sc3(__NR_write, (uint64_t)(int64_t)fd_pick, p, len_pick); break;
                case 2:  res = sc4(__NR_pread64, (uint64_t)(int64_t)fd_pick, p, len_pick, 0); break;
                case 3:  res = sc4(__NR_pwrite64, (uint64_t)(int64_t)fd_pick, p, len_pick, 0); break;
                case 4:  res = sc2(__NR_fstat, (uint64_t)(int64_t)fd_pick, p); break;
                case 5:  res = sc4(__NR_openat, (uint64_t)AT_FDCWD, p, O_RDONLY, 0); break;
                case 6:  res = sc2(__NR_stat, p, (uint64_t)(uintptr_t)io_buf); break;
                case 7:  res = sc1(__NR_uname, p); break;
                case 8:  res = sc2(__NR_clock_gettime, CLOCK_MONOTONIC, p); break;
                case 9:  res = sc3(__NR_getrandom, p, 32, 0); break;
                case 10: res = sc2(__NR_getcwd, p, 64); break;
                case 11: res = sc3(__NR_ioctl, (uint64_t)(int64_t)fd_pick, FIONREAD, p); break;
                case 12: res = sc6(__NR_futex, p, FUTEX_WAIT | FUTEX_PRIVATE_FLAG, 0, 0, 0, 0); break;
                default: res = sc3(SYS_LEXELL_SET_ENCLAVE, (rng_next(&rng) & 1) ? 0ULL : 99ULL, 0, 0); break;
            }
            /* Kernel-VA & non-canonical pointers must NEVER succeed */
            if ((p >= 0x0000800000000000ULL) && !is_neg_errno(res)) {
                fprintf(stderr, "FAIL [Phase3 w=%d]: op=%d addr=%s(0x%llx) succeeded with %lld!\n",
                        wid, op, ba->name, (unsigned long long)p, (long long)res);
                local_fail++;
            } else if (is_neg_errno(res)) {
                local_bad_rej++;
            }
        } else if (bucket < 48) {
            /* --- 26%: FD lifecycle --- */
            int slot = (int)(rng_next(&rng) % FD_POOL_SZ);
            int sub = (int)(rng_next(&rng) % 8);
            if (sub == 0) {
                /* openat across /tmp, /proc, /dev */
                const char *paths[] = {
                    tmp_names[rng_next(&rng) % TMP_FILES_PER_W],
                    "/proc/self/enclave",
                    "/proc/lexkernel",
                    "/proc/cores",
                    "/dev/null",
                    "/dev/urandom",
                    "/tmp",
                };
                int pidx = (int)(rng_next(&rng) % 7);
                int flags = (pidx == 0) ? (O_CREAT | O_RDWR) : (pidx == 6 ? (O_RDONLY | O_DIRECTORY) : O_RDONLY);
                int fd = (int)sc4(__NR_openat, (uint64_t)AT_FDCWD, (uint64_t)(uintptr_t)paths[pidx], (uint64_t)flags, 0644);
                if (fd >= 3) {
                    if (fds[slot] >= 3) close(fds[slot]);
                    fds[slot] = fd;
                }
            } else if (sub == 1) {
                int pfd[2] = { -1, -1 };
                if (sc2(__NR_pipe2, (uint64_t)(uintptr_t)pfd, O_NONBLOCK) == 0) {
                    int s2 = (slot + 1) % FD_POOL_SZ;
                    if (fds[slot] >= 3) close(fds[slot]);
                    if (fds[s2] >= 3) close(fds[s2]);
                    fds[slot] = pfd[0];
                    fds[s2] = pfd[1];
                }
            } else if (sub == 2) {
                int sv[2] = { -1, -1 };
                int stype = (rng_next(&rng) & 1) ? SOCK_STREAM : SOCK_SEQPACKET;
                if (sc4(__NR_socketpair, AF_UNIX, (uint64_t)(stype | SOCK_NONBLOCK), 0, (uint64_t)(uintptr_t)sv) == 0) {
                    int s2 = (slot + 1) % FD_POOL_SZ;
                    if (fds[slot] >= 3) close(fds[slot]);
                    if (fds[s2] >= 3) close(fds[s2]);
                    fds[slot] = sv[0];
                    fds[s2] = sv[1];
                }
            } else if (sub == 3) {
                int efd = (int)sc1(__NR_epoll_create1, EPOLL_CLOEXEC);
                if (efd >= 3) {
                    if (fds[slot] >= 3) close(fds[slot]);
                    fds[slot] = efd;
                }
            } else if (sub == 4) {
                int mfd = (int)sc2(__NR_memfd_create, (uint64_t)(uintptr_t)"fz_mfd", MFD_CLOEXEC);
                if (mfd >= 3) {
                    if (fds[slot] >= 3) close(fds[slot]);
                    fds[slot] = mfd;
                }
            } else if (sub == 5) {
                /* dup / dup2 / dup3 (keep target >= 32 so we don't clobber stdio) */
                int src = fds[slot];
                if (src >= 3) {
                    int mode = (int)(rng_next(&rng) % 3);
                    int nfd = -1;
                    if (mode == 0) {
                        nfd = (int)sc1(__NR_dup, (uint64_t)src);
                    } else if (mode == 1) {
                        int tgt = 32 + (int)(rng_next(&rng) % 16);
                        nfd = (int)sc2(__NR_dup2, (uint64_t)src, (uint64_t)tgt);
                    } else {
                        int tgt = 32 + (int)(rng_next(&rng) % 16);
                        nfd = (int)sc3(__NR_dup3, (uint64_t)src, (uint64_t)tgt, O_CLOEXEC);
                    }
                    if (nfd >= 3) {
                        int dslot = (int)(rng_next(&rng) % FD_POOL_SZ);
                        if (fds[dslot] >= 3 && fds[dslot] != nfd) close(fds[dslot]);
                        fds[dslot] = nfd;
                    }
                }
            } else {
                /* close */
                if (fds[slot] >= 3) {
                    close(fds[slot]);
                    fds[slot] = -1;
                }
            }
        } else if (bucket < 74) {
            /* --- 26%: I/O, poll, epoll, ioctl, fcntl, flock, sendfile --- */
            int fd = fds[rng_next(&rng) % FD_POOL_SZ];
            int fd2 = fds[rng_next(&rng) % FD_POOL_SZ];
            int sub = (int)(rng_next(&rng) % 11);
            size_t cnt = (size_t)((rng_next(&rng) % 128) + 1);
            if (fd < 3) {
                /* occasional invalid FD probe */
                fd = -1;
            }
            switch (sub) {
                case 0: (void)sc3(__NR_read, (uint64_t)(int64_t)fd, (uint64_t)(uintptr_t)io_buf, cnt); break;
                case 1: (void)sc3(__NR_write, (uint64_t)(int64_t)fd, (uint64_t)(uintptr_t)io_buf, cnt); break;
                case 2: (void)sc4(__NR_pread64, (uint64_t)(int64_t)fd, (uint64_t)(uintptr_t)io_buf, cnt, rng_next(&rng) % 256); break;
                case 3: (void)sc4(__NR_pwrite64, (uint64_t)(int64_t)fd, (uint64_t)(uintptr_t)io_buf, cnt, rng_next(&rng) % 256); break;
                case 4: (void)sc3(__NR_lseek, (uint64_t)(int64_t)fd, (uint64_t)(rng_next(&rng) % 128), rng_next(&rng) % 3); break;
                case 5: {
                    off_t off = 0;
                    if (fd >= 3 && fd2 >= 3) {
                        (void)sc4(__NR_sendfile, (uint64_t)fd, (uint64_t)fd2, (uint64_t)(uintptr_t)&off, cnt);
                    }
                    break;
                }
                case 6: {
                    int val = 0;
                    (void)sc3(__NR_ioctl, (uint64_t)(int64_t)fd, (rng_next(&rng) & 1) ? FIONREAD : TIOCGWINSZ, (uint64_t)(uintptr_t)&val);
                    break;
                }
                case 7: {
                    int cmd = (rng_next(&rng) & 1) ? F_GETFL : F_GETFD;
                    (void)sc3(__NR_fcntl, (uint64_t)(int64_t)fd, (uint64_t)cmd, 0);
                    break;
                }
                case 8: {
                    int lop = (rng_next(&rng) & 1) ? (LOCK_EX | LOCK_NB) : (LOCK_UN | LOCK_NB);
                    (void)sc2(__NR_flock, (uint64_t)(int64_t)fd, (uint64_t)lop);
                    break;
                }
                case 9: {
                    struct pollfd pfd_s = { .fd = fd, .events = POLLIN | POLLOUT, .revents = 0 };
                    (void)sc3(__NR_poll, (uint64_t)(uintptr_t)&pfd_s, 1, 0);
                    break;
                }
                default: {
                    struct epoll_event ev;
                    ev.events = EPOLLIN | EPOLLOUT;
                    ev.data.u64 = (uint64_t)step;
                    if (fd >= 3 && fd2 >= 3 && fd != fd2) {
                        int eop = (rng_next(&rng) & 1) ? EPOLL_CTL_ADD : EPOLL_CTL_DEL;
                        (void)sc4(__NR_epoll_ctl, (uint64_t)fd, (uint64_t)eop, (uint64_t)fd2, (uint64_t)(uintptr_t)&ev);
                    }
                    struct epoll_event out_evs[4];
                    (void)sc4(__NR_epoll_wait, (uint64_t)(int64_t)fd, (uint64_t)(uintptr_t)out_evs, 4, 0);
                    break;
                }
            }
        } else if (bucket < 90) {
            /* --- 16%: VM lifecycle (mmap, mprotect, madvise, munmap, touch) --- */
            int mslot = (int)(rng_next(&rng) % MAP_POOL_SZ);
            int sub = (int)(rng_next(&rng) % 5);
            if (sub == 0 || maps[mslot] == NULL) {
                if (maps[mslot] != NULL) {
                    munmap(maps[mslot], map_lens[mslot]);
                    maps[mslot] = NULL;
                }
                size_t pages = (size_t)((rng_next(&rng) % 3) + 1);
                size_t mlen = pages * 4096;
                int pchoice = (int)(rng_next(&rng) % 3);
                int prot = (pchoice == 0) ? (PROT_READ | PROT_WRITE) : (pchoice == 1 ? PROT_READ : PROT_NONE);
                int mflags = (rng_next(&rng) & 1) ? (MAP_PRIVATE | MAP_ANONYMOUS) : (MAP_SHARED | MAP_ANONYMOUS);
                int mfd = -1;
                /* Occasionally map a live memfd */
                if ((rng_next(&rng) % 4) == 0) {
                    int cand = fds[rng_next(&rng) % FD_POOL_SZ];
                    if (cand >= 3) {
                        mfd = cand;
                        mflags = (rng_next(&rng) & 1) ? MAP_PRIVATE : MAP_SHARED;
                    }
                }
                void *addr = (void *)(uintptr_t)sc6(__NR_mmap, 0, mlen, (uint64_t)prot, (uint64_t)mflags, (uint64_t)(int64_t)mfd, 0);
                if (!is_neg_errno((int64_t)(uintptr_t)addr) && addr != NULL) {
                    maps[mslot] = addr;
                    map_lens[mslot] = mlen;
                    map_prots[mslot] = prot;
                    /* Only touch anon RW mappings (memfd of size 0 would SIGBUS/SIGSEGV if unextended) */
                    if (mfd == -1 && (prot & PROT_WRITE)) {
                        uint8_t *bp = (uint8_t *)addr;
                        bp[0] = (uint8_t)(wid ^ step);
                        bp[mlen - 1] = (uint8_t)(step & 0xff);
                    }
                }
            } else if (sub == 1) {
                int pchoice = (int)(rng_next(&rng) % 3);
                int nprot = (pchoice == 0) ? (PROT_READ | PROT_WRITE) : (pchoice == 1 ? PROT_READ : PROT_NONE);
                if (sc3(__NR_mprotect, (uint64_t)(uintptr_t)maps[mslot], map_lens[mslot], (uint64_t)nprot) == 0) {
                    map_prots[mslot] = nprot;
                }
            } else if (sub == 2) {
                int adv = (rng_next(&rng) % 4 == 0) ? 9999 : ((rng_next(&rng) & 1) ? MADV_DONTNEED : MADV_NORMAL);
                (void)sc3(__NR_madvise, (uint64_t)(uintptr_t)maps[mslot], map_lens[mslot], (uint64_t)adv);
            } else if (sub == 3) {
                munmap(maps[mslot], map_lens[mslot]);
                maps[mslot] = NULL;
                map_lens[mslot] = 0;
                map_prots[mslot] = 0;
            } else {
                /* Safe touch if currently RW */
                if ((map_prots[mslot] & (PROT_READ | PROT_WRITE)) == (PROT_READ | PROT_WRITE)) {
                    /* Only touch via safe kernel write/read (getrandom) in case it was a 0-length file mapping */
                    (void)sc3(__NR_getrandom, (uint64_t)(uintptr_t)maps[mslot], 16, 0);
                }
            }
        } else {
            /* --- 10%: Scheduling, futex, priority, proc metadata --- */
            int sub = (int)(rng_next(&rng) % 8);
            switch (sub) {
                case 0: (void)sc3(__NR_setpriority, PRIO_PROCESS, 0, (uint64_t)(int64_t)((int)(rng_next(&rng) % 10))); break;
                case 1: (void)sc2(__NR_getpriority, PRIO_PROCESS, 0); break;
                case 2: (void)sc3(__NR_ioprio_set, 1, 0, (2U << 13) | (rng_next(&rng) % 8)); break;
                case 3: (void)sc0(__NR_sched_yield); break;
                case 4: {
                    struct timespec ts_short = { 0, 1000 }; /* 1 us */
                    uint64_t fop = (rng_next(&rng) % 3 == 0) ? 99ULL
                                 : ((rng_next(&rng) & 1) ? (uint64_t)(FUTEX_WAKE | FUTEX_PRIVATE_FLAG)
                                                         : (uint64_t)(FUTEX_WAIT | FUTEX_PRIVATE_FLAG));
                    (void)sc6(__NR_futex, (uint64_t)(uintptr_t)&futex_word, fop, 1, (uint64_t)(uintptr_t)&ts_short, 0, 0);
                    break;
                }
                case 5: (void)sc0(__NR_getpid); break;
                case 6: (void)sc0(__NR_gettid); break;
                default: {
                    struct timespec ts;
                    (void)sc2(__NR_clock_gettime, CLOCK_MONOTONIC, (uint64_t)(uintptr_t)&ts);
                    break;
                }
            }
        }
    }

    /* Clean up /tmp files created by this worker so tmpfs holds 0 frames at exit */
    for (int i = 0; i < TMP_FILES_PER_W; i++) {
        unlink(tmp_names[i]);
    }

    /* Workers 0 & 1 explicitly close/unmap; Workers 2 & 3 leave them to test kernel exit reclamation! */
    if ((wid & 1) == 0) {
        for (int i = 0; i < FD_POOL_SZ; i++) {
            if (fds[i] >= 3) close(fds[i]);
        }
        for (int i = 0; i < MAP_POOL_SZ; i++) {
            if (maps[i] != NULL) munmap(maps[i], map_lens[i]);
        }
    }

    out_stats->ops = local_ops;
    out_stats->bad_rejected = local_bad_rej;
    out_stats->failures = local_fail;
}

typedef struct {
    int tid;
    uint64_t seed;
    WorkerStats stats;
    unsigned int cpu_seen;
} ThreadFuzzArg;

static void *ap_thread_worker(void *arg) {
    ThreadFuzzArg *ta = (ThreadFuzzArg *)arg;
    int tid = ta->tid;
    uint64_t rng = ta->seed ^ 0x55aa55aa55aa55aaULL ^ ((uint64_t)(tid + 1) * 0x9e3779b97f4a7c15ULL);

    unsigned int cpu = 0, node = 0;
    (void)sc3(__NR_getcpu, (uint64_t)(uintptr_t)&cpu, (uint64_t)(uintptr_t)&node, 0);
    ta->cpu_seen = cpu;

    uint32_t futex_word = 0;
    uint8_t io_buf[256];
    memset(io_buf, (uint8_t)(0x60 + tid), sizeof(io_buf));

    int my_fds[4] = { -1, -1, -1, -1 };
    void *my_maps[2] = { NULL, NULL };
    size_t my_lens[2] = { 0, 0 };

    uint64_t local_ops = 0;
    uint64_t local_bad_rej = 0;
    uint64_t local_fail = 0;

    for (int step = 0; step < OPS_PER_AP_THREAD; step++) {
        uint64_t r = rng_next(&rng);
        int bucket = (int)(r % 100);
        local_ops++;

        if (bucket < 25) {
            /* Cross-core AP adversarial bad-pointer & bad-FD injection */
            const BadAddr *ba = &g_bad_addrs[rng_next(&rng) % (uint64_t)g_num_bad_addrs];
            uint64_t p = ba->addr;
            int bad_fd = (rng_next(&rng) & 1) ? (int)(-(int)((rng_next(&rng) % 5) + 1)) : (200 + (int)(rng_next(&rng) % 30));
            uint64_t len_pick = (rng_next(&rng) & 3) == 0 ? 0xffffffffffffffffULL : 32ULL;
            int op = (int)(rng_next(&rng) % 10);
            int64_t res = -EINVAL;
            switch (op) {
                case 0: res = sc3(__NR_read, (uint64_t)(int64_t)bad_fd, p, len_pick); break;
                case 1: res = sc3(__NR_write, (uint64_t)(int64_t)bad_fd, p, len_pick); break;
                case 2: res = sc4(__NR_pread64, (uint64_t)(int64_t)bad_fd, p, len_pick, 0); break;
                case 3: res = sc2(__NR_fstat, (uint64_t)(int64_t)bad_fd, p); break;
                case 4: res = sc4(__NR_openat, (uint64_t)AT_FDCWD, p, O_RDONLY, 0); break;
                case 5: res = sc1(__NR_uname, p); break;
                case 6: res = sc2(__NR_clock_gettime, CLOCK_MONOTONIC, p); break;
                case 7: res = sc3(__NR_getrandom, p, 16, 0); break;
                case 8: res = sc6(__NR_futex, p, FUTEX_WAIT | FUTEX_PRIVATE_FLAG, 0, 0, 0, 0); break;
                default: res = sc3(SYS_LEXELL_SET_ENCLAVE, 99, 0, 0); break;
            }
            if ((p >= 0x0000800000000000ULL) && !is_neg_errno(res)) {
                fprintf(stderr, "FAIL [Phase3-AP t=%d cpu=%u]: op=%d addr=%s succeeded with %lld!\n",
                        tid, cpu, op, ba->name, (long long)res);
                local_fail++;
            } else if (is_neg_errno(res)) {
                local_bad_rej++;
            }
        } else if (bucket < 55) {
            /* Cross-core FD proxy open/pipe/read/write/fstat/close */
            int slot = (int)(rng_next(&rng) % 4);
            int sub = (int)(rng_next(&rng) % 5);
            if (sub == 0) {
                const char *paths[] = { "/proc/self/enclave", "/proc/lexkernel", "/proc/cores", "/dev/urandom", "/dev/null" };
                int fd = (int)sc4(__NR_openat, (uint64_t)AT_FDCWD, (uint64_t)(uintptr_t)paths[rng_next(&rng) % 5], O_RDONLY, 0);
                if (fd >= 3) {
                    if (my_fds[slot] >= 3) close(my_fds[slot]);
                    my_fds[slot] = fd;
                }
            } else if (sub == 1 && my_fds[slot] >= 3) {
                (void)sc3(__NR_read, (uint64_t)my_fds[slot], (uint64_t)(uintptr_t)io_buf, 64);
            } else if (sub == 2 && my_fds[slot] >= 3) {
                struct stat st;
                (void)sc2(__NR_fstat, (uint64_t)my_fds[slot], (uint64_t)(uintptr_t)&st);
            } else if (sub == 3) {
                int pfd[2] = { -1, -1 };
                if (sc2(__NR_pipe2, (uint64_t)(uintptr_t)pfd, O_NONBLOCK) == 0) {
                    (void)sc3(__NR_write, (uint64_t)pfd[1], (uint64_t)(uintptr_t)"AP", 2);
                    (void)sc3(__NR_read, (uint64_t)pfd[0], (uint64_t)(uintptr_t)io_buf, 2);
                    /* Also test RO target via AP proxy read(pipe) */
                    int64_t ro_r = sc3(__NR_read, (uint64_t)pfd[0], (uint64_t)(uintptr_t)g_prot_ro_page, 2);
                    (void)ro_r;
                    close(pfd[0]);
                    close(pfd[1]);
                }
            } else if (my_fds[slot] >= 3) {
                close(my_fds[slot]);
                my_fds[slot] = -1;
            }
        } else if (bucket < 80) {
            /* Cross-core mmap / mprotect / munmap triggering targeted TLB shootdowns */
            int ms = (int)(rng_next(&rng) & 1);
            if (my_maps[ms] == NULL) {
                void *addr = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
                if (addr != MAP_FAILED) {
                    ((uint8_t *)addr)[0] = (uint8_t)(tid ^ step);
                    my_maps[ms] = addr;
                    my_lens[ms] = 4096;
                }
            } else if ((rng_next(&rng) & 1) == 0) {
                (void)mprotect(my_maps[ms], my_lens[ms], (rng_next(&rng) & 1) ? PROT_READ : (PROT_READ | PROT_WRITE));
            } else {
                munmap(my_maps[ms], my_lens[ms]);
                my_maps[ms] = NULL;
                my_lens[ms] = 0;
            }
        } else {
            /* Cross-core futex / sched_yield / gettid / clock_gettime */
            int sub = (int)(rng_next(&rng) % 4);
            if (sub == 0) {
                struct timespec ts_us = { 0, 1000 };
                (void)sc6(__NR_futex, (uint64_t)(uintptr_t)&futex_word, FUTEX_WAIT | FUTEX_PRIVATE_FLAG, 1, (uint64_t)(uintptr_t)&ts_us, 0, 0);
            } else if (sub == 1) {
                (void)sc6(__NR_futex, (uint64_t)(uintptr_t)&futex_word, FUTEX_WAKE | FUTEX_PRIVATE_FLAG, 1, 0, 0, 0);
            } else if (sub == 2) {
                (void)sc0(__NR_sched_yield);
            } else {
                struct timespec ts;
                (void)sc2(__NR_clock_gettime, CLOCK_MONOTONIC, (uint64_t)(uintptr_t)&ts);
            }
        }
    }

    for (int i = 0; i < 4; i++) {
        if (my_fds[i] >= 3) close(my_fds[i]);
    }
    for (int i = 0; i < 2; i++) {
        if (my_maps[i] != NULL) munmap(my_maps[i], my_lens[i]);
    }

    ta->stats.ops = local_ops;
    ta->stats.bad_rejected = local_bad_rej;
    ta->stats.failures = local_fail;
    return NULL;
}

static void run_phase3(uint64_t seed) {
    printf("[syscall_fuzzer] Phase 3: 4-Core Multi-Process (%d x %d ops) + 4-Thread AP (%d x %d ops) Fuzzing (seed=%llu)...\n",
           NUM_WORKERS, OPS_PER_WORKER, NUM_WORKERS, OPS_PER_AP_THREAD, (unsigned long long)seed);

    /* Part 3A: 4 parallel pthreads spread across cores 0..3 (tests AP remote FD proxy & TLB shootdowns) */
    pthread_t tids[NUM_WORKERS];
    ThreadFuzzArg targs[NUM_WORKERS];
    memset(targs, 0, sizeof(targs));
    for (int t = 0; t < NUM_WORKERS; t++) {
        targs[t].tid = t;
        targs[t].seed = seed;
        if (pthread_create(&tids[t], NULL, ap_thread_worker, &targs[t]) != 0) {
            fprintf(stderr, "FAIL [Phase3-AP]: pthread_create %d failed\n", t);
            g_failures++;
            tids[t] = 0;
        }
    }
    for (int t = 0; t < NUM_WORKERS; t++) {
        if (tids[t]) pthread_join(tids[t], NULL);
        g_total_ops += targs[t].stats.ops;
        g_bad_ptr_rejected += targs[t].stats.bad_rejected;
        g_failures += targs[t].stats.failures;
    }
    printf("[syscall_fuzzer] Phase 3A AP threads done (cpus=%u,%u,%u,%u)\n",
           targs[0].cpu_seen, targs[1].cpu_seen, targs[2].cpu_seen, targs[3].cpu_seen);

    /* Part 3B: 4 parallel forked workers (tests isolated CR3s & kernel exit teardown reclamation) */
    WorkerStats *stats = (WorkerStats *)mmap(
        NULL, 4096, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0
    );
    if (stats == MAP_FAILED) {
        fprintf(stderr, "FAIL [Phase3]: mmap shared stats failed errno=%d\n", errno);
        g_failures++;
        return;
    }
    memset(stats, 0, 4096);

    pid_t pids[NUM_WORKERS];
    for (int w = 0; w < NUM_WORKERS; w++) {
        pid_t pid = fork();
        if (pid < 0) {
            fprintf(stderr, "FAIL [Phase3]: fork worker %d failed errno=%d\n", w, errno);
            g_failures++;
            pids[w] = -1;
        } else if (pid == 0) {
            fuzz_worker(w, seed, &stats[w]);
            _exit(stats[w].failures ? 1 : 0);
        } else {
            pids[w] = pid;
        }
    }

    for (int w = 0; w < NUM_WORKERS; w++) {
        if (pids[w] < 0) continue;
        int st = 0;
        pid_t r = waitpid(pids[w], &st, 0);
        if (r != pids[w] || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
            fprintf(stderr, "FAIL [Phase3]: worker %d (pid=%d) exited abnormally st=0x%x\n",
                    w, (int)pids[w], st);
            g_failures++;
        }
        g_total_ops += stats[w].ops;
        g_bad_ptr_rejected += stats[w].bad_rejected;
        g_failures += stats[w].failures;
    }

    munmap(stats, 4096);
    check_ro_canary("phase3_end");
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    setvbuf(stderr, NULL, _IONBF, 0);
    signal(SIGPIPE, SIG_IGN);

    uint64_t seed = load_seed(argc, argv);
    printf("[syscall_fuzzer] starting live 4-core KVM syscall fuzzer (seed=%llu)\n",
           (unsigned long long)seed);

    init_bad_addrs();

    run_phase1();
    run_phase2();
    run_phase3(seed);

    cleanup_bad_addrs();

    if (g_failures != 0) {
        fprintf(stderr, "[syscall_fuzzer] FUZZ_FAIL failures=%llu total_ops=%llu bad_ptr_rejected=%llu\n",
                (unsigned long long)g_failures,
                (unsigned long long)g_total_ops,
                (unsigned long long)g_bad_ptr_rejected);
        return 1;
    }

    printf("[syscall_fuzzer] FUZZ_PASS total_ops=%llu bad_ptr_rejected=%llu workers=%d\n",
           (unsigned long long)g_total_ops,
           (unsigned long long)g_bad_ptr_rejected,
           NUM_WORKERS);
    return 0;
}
