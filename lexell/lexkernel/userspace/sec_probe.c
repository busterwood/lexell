#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <sys/xattr.h>
#include <unistd.h>

#define SYS_LEXELL_SETUP_RINGS      1450
#define SYS_LEXELL_SET_ENCLAVE      1452
#define SYS_LEXELL_TEST_SOFT_TRAP   1459
#define SYS_LEXELL_VFIO_BIND_IRQ    1461
#define SYS_LEXELL_VFIO_RELEASE     1462
#define SYS_LEXELL_VFIO_POLL_FAULTS 1463
#define SYS_LEXELL_DROP_CAPS        1468
#define SYS_LEXELL_SET_SANDBOX      1480
#define SYS_LEXELL_GET_SANDBOX      1481

#define CAP_PRIV_MASK               0x1fULL
#define SANDBOX_APP_PROFILE         0x0fULL

#ifndef TIOCSPGRP
#define TIOCSPGRP 0x5410UL
#endif

#ifndef SO_PEERCRED
#define SO_PEERCRED 17
#endif

#ifndef TIOCGPTN
#define TIOCGPTN   0x80045430UL
#endif
#ifndef TIOCSPTLCK
#define TIOCSPTLCK 0x40045431UL
#endif

struct my_ucred {
    int32_t  pid;
    uint32_t uid;
    uint32_t gid;
};

static int g_fails = 0;

static inline uint64_t raw_syscall1(uint64_t nr, uint64_t a1) {
    uint64_t ret;
    __asm__ volatile("syscall" : "=a"(ret) : "a"(nr), "D"(a1) : "rcx", "r11", "memory");
    return ret;
}

static void fail_msg(const char *what, int got, int err) {
    printf("[sec_probe] FAIL: %s (got=%d errno=%d)\n", what, got, err);
    fflush(stdout);
    g_fails++;
}

#define CHECK(cond, msg) do { \
    if (!(cond)) { fail_msg(msg, 0, errno); } \
} while (0)

#define CHECK_ERR(expr, exp_err, msg) do { \
    errno = 0; \
    long _r = (long)(expr); \
    int _e = errno; \
    if (_r != -1 || _e != (exp_err)) { \
        printf("[sec_probe] FAIL: %s (ret=%ld errno=%d expected_errno=%d)\n", msg, _r, _e, (exp_err)); \
        fflush(stdout); \
        g_fails++; \
    } \
} while (0)

static int wait_child_ok(pid_t pid, const char *label) {
    int st = 0;
    if (waitpid(pid, &st, 0) < 0) {
        fail_msg(label, -1, errno);
        return -1;
    }
    if (!WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        printf("[sec_probe] FAIL: child %s exited status=0x%x\n", label, st);
        fflush(stdout);
        g_fails++;
        return -1;
    }
    return 0;
}

/* =========================================================================
 * 1 & 2. Credentials, cap drop, signals, sethostname, cross-core pthreads
 * ========================================================================= */
struct thread_res {
    int      cpu;
    int      ok;
    uint64_t caps;
    uid_t    r, e, s;
    int      host_err;
    int      kill_err;
    int      ro_write_err;
    int      priv_bind_err;
};

static int g_ro_fd = -1;

static void *unpriv_thread_fn(void *arg) {
    struct thread_res *res = (struct thread_res *)arg;
    memset(res, 0, sizeof(*res));
    res->cpu = sched_getcpu();
    res->caps = raw_syscall1(SYS_LEXELL_DROP_CAPS, 0ULL);
    int gr = getresuid(&res->r, &res->e, &res->s);
    errno = 0;
    long hr = syscall(SYS_sethostname, "pwn2", 4);
    res->host_err = (hr == -1) ? errno : 0;
    errno = 0;
    long kr = kill(1, SIGTERM);
    res->kill_err = (kr == -1) ? errno : 0;
    errno = 0;
    ssize_t wr = write(g_ro_fd, "x", 1);
    res->ro_write_err = (wr == -1) ? errno : 0;
    int sfd = socket(AF_INET, SOCK_STREAM, 0);
    if (sfd >= 0) {
        struct sockaddr_in sin;
        memset(&sin, 0, sizeof(sin));
        sin.sin_family = AF_INET;
        sin.sin_port = htons(80);
        sin.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        errno = 0;
        int br = bind(sfd, (struct sockaddr *)&sin, sizeof(sin));
        res->priv_bind_err = (br == -1) ? errno : 0;
        close(sfd);
    }
    res->ok = (gr == 0 && res->caps == 0ULL &&
               res->r == 1000 && res->e == 1000 && res->s == 1000 &&
               res->host_err == EPERM && res->kill_err == EPERM &&
               res->ro_write_err == EBADF && res->priv_bind_err == EPERM);
    return NULL;
}

static void test_creds_and_crosscore(pid_t parent_pid) {
    pid_t pid = fork();
    CHECK(pid >= 0, "fork creds");
    if (pid == 0) {
        g_fails = 0;
        uid_t r = 99, e = 99, s = 99;
        gid_t gr = 99, ge = 99, gs = 99;
        CHECK(getresuid(&r, &e, &s) == 0 && r == 0 && e == 0 && s == 0, "init getresuid 0");
        CHECK(getresgid(&gr, &ge, &gs) == 0 && gr == 0 && ge == 0 && gs == 0, "init getresgid 0");

        /* 16-bit UID/GID ceiling: 65536 and -1 must return -EINVAL (never wrap to root 0!) */
        CHECK_ERR(setuid(65536), EINVAL, "setuid(65536) EINVAL");
        CHECK_ERR(setgid(65536), EINVAL, "setgid(65536) EINVAL");
        CHECK_ERR(setuid((uid_t)-1), EINVAL, "setuid(-1) EINVAL");
        CHECK_ERR(setgid((gid_t)-1), EINVAL, "setgid(-1) EINVAL");
        CHECK_ERR(setresuid(65536, 65536, 65536), EINVAL, "setresuid(65536) EINVAL");
        CHECK_ERR(setresgid(65536, 65536, 65536), EINVAL, "setresgid(65536) EINVAL");
        CHECK_ERR(setreuid(65536, 0), EINVAL, "setreuid(65536,0) EINVAL");
        CHECK_ERR(setregid(65536, 0), EINVAL, "setregid(65536,0) EINVAL");

        CHECK(setresgid(1000, 1000, 1000) == 0, "setresgid(1000)");
        CHECK(setresuid(1000, 1000, 1000) == 0, "setresuid(1000)");
        CHECK(getresuid(&r, &e, &s) == 0 && r == 1000 && e == 1000 && s == 1000, "getresuid 1000");
        CHECK(getresgid(&gr, &ge, &gs) == 0 && gr == 1000 && ge == 1000 && gs == 1000, "getresgid 1000");

        /* Full cap clear on root -> non-root transition */
        uint64_t caps = raw_syscall1(SYS_LEXELL_DROP_CAPS, 0ULL);
        CHECK(caps == 0ULL, "all caps cleared on uid drop");

        CHECK_ERR(setuid(0), EPERM, "setuid(0) denied");
        CHECK_ERR(setresuid(0, (uid_t)-1, (uid_t)-1), EPERM, "setresuid(0) denied");
        CHECK_ERR(setreuid(0, 0), EPERM, "setreuid(0,0) denied");
        CHECK_ERR(syscall(SYS_sethostname, "pwned", 5), EPERM, "sethostname denied");
        CHECK_ERR(kill(1, SIGTERM), EPERM, "kill(1, SIGTERM) denied");
        CHECK_ERR(kill(parent_pid, SIGTERM), EPERM, "kill(parent, SIGTERM) denied");
        CHECK_ERR(setpgid(parent_pid, parent_pid), EPERM, "setpgid(parent) denied");
        CHECK(kill(getpid(), 0) == 0, "self kill(0) allowed");

        /* Unprivileged privileged-syscall lockdown checks */
        CHECK_ERR(syscall(SYS_LEXELL_SETUP_RINGS), EPERM, "unpriv SETUP_RINGS EPERM");
        CHECK_ERR(syscall(SYS_LEXELL_TEST_SOFT_TRAP, 0, 0), EPERM, "unpriv TEST_SOFT_TRAP EPERM");
        CHECK_ERR(syscall(SYS_LEXELL_VFIO_BIND_IRQ, 0, 0, 0), EPERM, "unpriv VFIO_BIND_IRQ EPERM");
        CHECK_ERR(syscall(SYS_LEXELL_VFIO_RELEASE, 0, 0), EPERM, "unpriv VFIO_RELEASE EPERM");
        uint64_t dummy_fault[4] = {0};
        CHECK_ERR(syscall(SYS_LEXELL_VFIO_POLL_FAULTS, (long)dummy_fault), EPERM, "unpriv VFIO_POLL_FAULTS EPERM");
        CHECK_ERR(open("/mnt/.lexfs_test_jbd2_crash", O_RDWR), EPERM, "unpriv .lexfs_test_jbd2_crash EPERM");

        /* Open an O_RDONLY VFS file before spawning cross-core threads to test proxy accmode check */
        int tmp_w = open("/tmp/ro_proxy_test", O_CREAT | O_RDWR | O_TRUNC, 0600);
        CHECK(tmp_w >= 0, "create /tmp/ro_proxy_test");
        if (tmp_w >= 0) {
            CHECK(write(tmp_w, "abc", 3) == 3, "seed /tmp/ro_proxy_test");
            close(tmp_w);
        }
        g_ro_fd = open("/tmp/ro_proxy_test", O_RDONLY);
        CHECK(g_ro_fd >= 0, "open /tmp/ro_proxy_test O_RDONLY");

        pthread_t th[4];
        struct thread_res tr[4];
        for (int i = 0; i < 4; i++) {
            CHECK(pthread_create(&th[i], NULL, unpriv_thread_fn, &tr[i]) == 0, "pthread_create");
        }
        int saw_ap = 0;
        for (int i = 0; i < 4; i++) {
            CHECK(pthread_join(th[i], NULL) == 0, "pthread_join");
            if (!tr[i].ok) {
                printf("[sec_probe] FAIL: thread %d cpu=%d caps=0x%llx uid=%u/%u/%u host_err=%d kill_err=%d ro_wr=%d bind80=%d\n",
                       i, tr[i].cpu, (unsigned long long)tr[i].caps,
                       tr[i].r, tr[i].e, tr[i].s, tr[i].host_err, tr[i].kill_err,
                       tr[i].ro_write_err, tr[i].priv_bind_err);
                g_fails++;
            }
            if (tr[i].cpu > 0) saw_ap = 1;
        }
        CHECK(saw_ap == 1, "at least one pthread ran on AP core");
        if (g_ro_fd >= 0) close(g_ro_fd);
        unlink("/tmp/ro_proxy_test");
        _exit(g_fails ? 1 : 0);
    }
    wait_child_ok(pid, "creds_and_crosscore");
    printf("[sec_probe] PASS: creds, cap drop, signals, sethostname, cross-core threads\n");
    fflush(stdout);
}

/* =========================================================================
 * 3. PR_SET_NO_NEW_PRIVS & SYS_LEXELL_SET_SANDBOX / GET_SANDBOX
 * ========================================================================= */
static void test_nnp_and_sandbox(void) {
    pid_t pid = fork();
    CHECK(pid >= 0, "fork nnp");
    if (pid == 0) {
        g_fails = 0;
        CHECK(prctl(PR_GET_NO_NEW_PRIVS, 0, 0, 0, 0) == 0, "init nnp == 0");
        CHECK_ERR(prctl(PR_SET_NO_NEW_PRIVS, 0, 0, 0, 0), EINVAL, "nnp(0) EINVAL");
        CHECK(prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) == 0, "nnp(1) ok");
        CHECK(prctl(PR_GET_NO_NEW_PRIVS, 0, 0, 0, 0) == 1, "nnp == 1");
        CHECK_ERR(prctl(PR_SET_NO_NEW_PRIVS, 0, 0, 0, 0), EINVAL, "cannot clear nnp");
        CHECK(prctl(PR_GET_NO_NEW_PRIVS, 0, 0, 0, 0) == 1, "nnp still 1");

        /* Inherited across fork */
        pid_t gc1 = fork();
        CHECK(gc1 >= 0, "fork gc1");
        if (gc1 == 0) {
            CHECK(prctl(PR_GET_NO_NEW_PRIVS, 0, 0, 0, 0) == 1, "nnp inherited across fork");
            _exit(g_fails ? 1 : 0);
        }
        wait_child_ok(gc1, "nnp_grandchild");

        /* Sandbox as root blocks sethostname and raw dev open */
        CHECK(syscall(SYS_LEXELL_GET_SANDBOX) == 0, "init sandbox == 0");
        CHECK(syscall(SYS_LEXELL_SET_SANDBOX, SANDBOX_APP_PROFILE) == 0, "set sandbox");
        CHECK(syscall(SYS_LEXELL_GET_SANDBOX) == (long)SANDBOX_APP_PROFILE, "get sandbox == 0x0f");
        CHECK_ERR(syscall(SYS_sethostname, "sbhost", 6), EPERM, "sandbox blocks sethostname for root");
        CHECK_ERR(open("/dev/vda", O_RDONLY), EPERM, "sandbox blocks /dev/vda for root");
        CHECK_ERR(open("/dev/fb0", O_RDWR), EPERM, "sandbox blocks /dev/fb0 for root");

        /* Sandbox inherited across fork */
        pid_t gc2 = fork();
        CHECK(gc2 >= 0, "fork gc2");
        if (gc2 == 0) {
            CHECK(syscall(SYS_LEXELL_GET_SANDBOX) == (long)SANDBOX_APP_PROFILE, "sandbox inherited");
            CHECK_ERR(syscall(SYS_sethostname, "sb2", 3), EPERM, "child sandbox blocks sethostname");
            _exit(g_fails ? 1 : 0);
        }
        wait_child_ok(gc2, "sandbox_grandchild");
        _exit(g_fails ? 1 : 0);
    }
    wait_child_ok(pid, "nnp_and_sandbox");

    /* Unprivileged user requires no_new_privs before setting sandbox */
    pid_t p2 = fork();
    CHECK(p2 >= 0, "fork unpriv sandbox");
    if (p2 == 0) {
        g_fails = 0;
        CHECK(setresgid(1000, 1000, 1000) == 0, "unpriv sb setresgid");
        CHECK(setresuid(1000, 1000, 1000) == 0, "unpriv sb setresuid");
        CHECK_ERR(syscall(SYS_LEXELL_SET_SANDBOX, SANDBOX_APP_PROFILE), EPERM, "sandbox requires nnp for non-root");
        CHECK(prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) == 0, "unpriv nnp(1)");
        CHECK(syscall(SYS_LEXELL_SET_SANDBOX, SANDBOX_APP_PROFILE) == 0, "unpriv set sandbox after nnp");
        CHECK(syscall(SYS_LEXELL_GET_SANDBOX) == (long)SANDBOX_APP_PROFILE, "unpriv get sandbox");
        _exit(g_fails ? 1 : 0);
    }
    wait_child_ok(p2, "unpriv_sandbox");
    printf("[sec_probe] PASS: PR_SET_NO_NEW_PRIVS & SYS_LEXELL_SET_SANDBOX\n");
    fflush(stdout);
}

/* =========================================================================
 * 4. VFS and LexFS (/mnt) DAC, chown, real stat uid/gid, sticky bit
 * ========================================================================= */
static void test_fs_dac(const char *tag, const char *base_dir, const char *sticky_dir) {
    char f_root[128], d_root[128], f_inside[128], f_u1000[128], f_sticky[128], f_sticky2[128];
    snprintf(f_root, sizeof(f_root), "%s/sec_root_0600", base_dir);
    snprintf(d_root, sizeof(d_root), "%s/sec_root_0700", base_dir);
    snprintf(f_inside, sizeof(f_inside), "%s/sec_root_0700/inside", base_dir);
    snprintf(f_u1000, sizeof(f_u1000), "%s/sec_u1000_0600", base_dir);
    snprintf(f_sticky, sizeof(f_sticky), "%s/sec_sticky_u1000", sticky_dir);
    snprintf(f_sticky2, sizeof(f_sticky2), "%s/sec_sticky_u1000_mv", sticky_dir);

    umask(0);
    int fd = open(f_root, O_CREAT | O_RDWR | O_TRUNC, 0600);
    CHECK(fd >= 0, "create root_0600");
    if (fd >= 0) {
        CHECK(write(fd, "root-secret", 11) == 11, "write root_0600");
        close(fd);
    }
    CHECK(chmod(f_root, 0600) == 0, "chmod root_0600");

    CHECK(mkdir(d_root, 0700) == 0 || errno == EEXIST, "mkdir root_0700");
    CHECK(chmod(d_root, 0700) == 0, "chmod root_0700");
    fd = open(f_inside, O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(fd >= 0, "create inside");
    if (fd >= 0) {
        CHECK(write(fd, "hidden", 6) == 6, "write inside");
        close(fd);
    }

    fd = open(f_u1000, O_CREAT | O_RDWR | O_TRUNC, 0600);
    CHECK(fd >= 0, "create u1000_file");
    if (fd >= 0) {
        CHECK(write(fd, "user1000-ok", 11) == 11, "write u1000_file");
        close(fd);
    }
    CHECK(chown(f_u1000, 1000, 1000) == 0, "chown u1000_file 1000:1000");

    struct stat st;
    CHECK(stat(f_u1000, &st) == 0, "root stat u1000_file");
    CHECK(st.st_uid == 1000 && st.st_gid == 1000, "root stat sees real 1000:1000");

    /* Child uid=1000 checks */
    pid_t p1 = fork();
    CHECK(p1 >= 0, "fork u1000 dac");
    if (p1 == 0) {
        g_fails = 0;
        CHECK(setresgid(1000, 1000, 1000) == 0, "u1000 setresgid");
        CHECK(setresuid(1000, 1000, 1000) == 0, "u1000 setresuid");

        struct stat st2;
        CHECK(stat(f_root, &st2) == 0 && st2.st_uid == 0 && st2.st_gid == 0, "u1000 stat sees real 0:0");
        CHECK(stat(f_u1000, &st2) == 0 && st2.st_uid == 1000 && st2.st_gid == 1000, "u1000 stat sees 1000:1000");

        int ufd = open(f_u1000, O_RDONLY);
        CHECK(ufd >= 0, "u1000 opens own 0600 file");
        if (ufd >= 0) {
            char buf[32] = {0};
            CHECK(read(ufd, buf, sizeof(buf)) == 11 && memcmp(buf, "user1000-ok", 11) == 0, "u1000 reads own file");
            close(ufd);
        }

        CHECK_ERR(open(f_root, O_RDONLY), EACCES, "u1000 blocked from root 0600 file");
        CHECK_ERR(access(f_root, R_OK), EACCES, "u1000 access(R_OK) blocked on root 0600");
        CHECK_ERR(open(f_inside, O_RDONLY), EACCES, "u1000 blocked traversing root 0700 dir");
        CHECK_ERR(chdir(d_root), EACCES, "u1000 chdir blocked on root 0700 dir");
        CHECK_ERR(chmod(f_root, 0666), EPERM, "u1000 chmod on root file EPERM");
        CHECK_ERR(chown(f_root, 1000, 1000), EPERM, "u1000 chown on root file EPERM");
        CHECK_ERR(chown(f_u1000, 0, (gid_t)-1), EPERM, "u1000 chown to root EPERM");
        CHECK_ERR(truncate(f_root, 0), EACCES, "u1000 truncate root file EACCES");

        /* Create sticky file owned by uid=1000 */
        int sfd = open(f_sticky, O_CREAT | O_RDWR | O_TRUNC, 0600);
        CHECK(sfd >= 0, "u1000 creates file in sticky dir");
        if (sfd >= 0) {
            CHECK(write(sfd, "mine", 4) == 4, "write sticky file");
            close(sfd);
        }
        CHECK(stat(f_sticky, &st2) == 0 && st2.st_uid == 1000 && st2.st_gid == 1000, "sticky file owned by 1000:1000");
        _exit(g_fails ? 1 : 0);
    }
    wait_child_ok(p1, tag);

    /* Child uid=1001 checks */
    pid_t p2 = fork();
    CHECK(p2 >= 0, "fork u1001 dac");
    if (p2 == 0) {
        g_fails = 0;
        CHECK(setresgid(1001, 1001, 1001) == 0, "u1001 setresgid");
        CHECK(setresuid(1001, 1001, 1001) == 0, "u1001 setresuid");
        CHECK_ERR(open(f_u1000, O_RDONLY), EACCES, "u1001 blocked from u1000 0600 file");
        CHECK_ERR(open(f_sticky, O_RDONLY), EACCES, "u1001 blocked from u1000 sticky file");
        CHECK_ERR(unlink(f_sticky), EACCES, "u1001 blocked unlinking u1000 file in sticky dir");
        CHECK_ERR(rename(f_sticky, f_sticky2), EACCES, "u1001 blocked renaming u1000 file in sticky dir");
        _exit(g_fails ? 1 : 0);
    }
    wait_child_ok(p2, tag);

    /* Owner uid=1000 CAN unlink own sticky file */
    pid_t p3 = fork();
    CHECK(p3 >= 0, "fork u1000 unlink");
    if (p3 == 0) {
        g_fails = 0;
        CHECK(setresgid(1000, 1000, 1000) == 0, "u1000b setresgid");
        CHECK(setresuid(1000, 1000, 1000) == 0, "u1000b setresuid");
        CHECK(unlink(f_sticky) == 0, "u1000 unlinks own sticky file");
        _exit(g_fails ? 1 : 0);
    }
    wait_child_ok(p3, tag);

    printf("[sec_probe] PASS: %s DAC, chown, stat uid/gid, traversal, sticky bit\n", tag);
    fflush(stdout);
}

/* =========================================================================
 * 5. /dev/* lockdown + FD_FLAG_HW_AUTH pre-opened FD mmap + /dev/pts/N
 * ========================================================================= */
static void test_dev_and_pty(void) {
    /* Unpriv cannot open raw hardware devices */
    pid_t p1 = fork();
    CHECK(p1 >= 0, "fork dev unpriv");
    if (p1 == 0) {
        g_fails = 0;
        CHECK(setresgid(1000, 1000, 1000) == 0, "dev setresgid");
        CHECK(setresuid(1000, 1000, 1000) == 0, "dev setresuid");
        CHECK_ERR(open("/dev/ps2raw", O_RDONLY), EACCES, "u1000 /dev/ps2raw EACCES");
        CHECK_ERR(open("/dev/fb0", O_RDWR), EACCES, "u1000 /dev/fb0 O_RDWR EACCES");
        CHECK_ERR(open("/dev/fb0", O_RDONLY), EACCES, "u1000 /dev/fb0 O_RDONLY EACCES");
        CHECK_ERR(open("/dev/lexlink0", O_RDONLY), EACCES, "u1000 /dev/lexlink0 EACCES");
        CHECK_ERR(open("/dev/vda", O_RDONLY), EACCES, "u1000 /dev/vda EACCES");
        _exit(g_fails ? 1 : 0);
    }
    wait_child_ok(p1, "dev_unpriv");

    /* Pre-opened /dev/fb0 and /dev/ps2raw acquired as root STILL work after dropping privs */
    pid_t p2 = fork();
    CHECK(p2 >= 0, "fork dev hw_auth");
    if (p2 == 0) {
        g_fails = 0;
        int fb_fd = open("/dev/fb0", O_RDWR);
        int in_fd = open("/dev/ps2raw", O_RDONLY | O_NONBLOCK);
        int ll_fd = open("/dev/lexlink0", O_RDONLY);
        CHECK(in_fd >= 0, "root open /dev/ps2raw");
        CHECK(ll_fd >= 0, "root open /dev/lexlink0");

        CHECK(setresgid(1000, 1000, 1000) == 0, "hw_auth setresgid");
        CHECK(setresuid(1000, 1000, 1000) == 0, "hw_auth setresuid");

        /* Confirm fresh opens are now denied */
        CHECK_ERR(open("/dev/ps2raw", O_RDONLY), EACCES, "re-open /dev/ps2raw denied after drop");
        CHECK_ERR(open("/dev/lexlink0", O_RDONLY), EACCES, "re-open /dev/lexlink0 denied after drop");

        /* Confirm retained pre-opened /dev/ps2raw FD still allows non-blocking read after priv drop */
        uint8_t pbuf[4];
        errno = 0;
        ssize_t pr = read(in_fd, pbuf, sizeof(pbuf));
        CHECK(pr >= 0 || errno == EAGAIN, "retained /dev/ps2raw FD still allows read after priv drop");

        if (fb_fd >= 0) {
            CHECK_ERR(open("/dev/fb0", O_RDWR), EACCES, "re-open /dev/fb0 denied after drop");
            void *fb_map = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_SHARED, fb_fd, 0);
            CHECK(fb_map != MAP_FAILED, "retained /dev/fb0 FD still allows mmap after priv drop");
            if (fb_map != MAP_FAILED) munmap(fb_map, 4096);
            close(fb_fd);
        }
        close(in_fd);
        close(ll_fd);
        _exit(g_fails ? 1 : 0);
    }
    wait_child_ok(p2, "dev_hw_auth");

    /* PTY /dev/pts/N owner isolation */
    int pfd[2];
    CHECK(pipe(pfd) == 0, "pty pipe");
    pid_t pm = fork();
    CHECK(pm >= 0, "fork pty master");
    if (pm == 0) {
        g_fails = 0;
        close(pfd[0]);
        CHECK(setresgid(1000, 1000, 1000) == 0, "pty master setresgid");
        CHECK(setresuid(1000, 1000, 1000) == 0, "pty master setresuid");
        int mfd = open("/dev/ptmx", O_RDWR);
        CHECK(mfd >= 0, "u1000 open /dev/ptmx");
        int unlock = 0;
        uint32_t ptn = 0;
        CHECK(ioctl(mfd, TIOCSPTLCK, &unlock) == 0, "unlock pty");
        CHECK(ioctl(mfd, TIOCGPTN, &ptn) == 0, "get ptn");
        char pts_path[32];
        snprintf(pts_path, sizeof(pts_path), "/dev/pts/%u", ptn);
        int sfd = open(pts_path, O_RDWR);
        CHECK(sfd >= 0, "owner u1000 opens own /dev/pts/N");
        if (sfd >= 0) close(sfd);
        CHECK(write(pfd[1], &ptn, sizeof(ptn)) == (ssize_t)sizeof(ptn), "send ptn");
        /* Keep master open while parent tests uid=1001 */
        usleep(150000);
        close(mfd);
        _exit(g_fails ? 1 : 0);
    }
    close(pfd[1]);
    uint32_t ptn = 0;
    CHECK(read(pfd[0], &ptn, sizeof(ptn)) == (ssize_t)sizeof(ptn), "recv ptn");
    close(pfd[0]);

    pid_t pu = fork();
    CHECK(pu >= 0, "fork pty intruder");
    if (pu == 0) {
        g_fails = 0;
        CHECK(setresgid(1001, 1001, 1001) == 0, "pty intruder setresgid");
        CHECK(setresuid(1001, 1001, 1001) == 0, "pty intruder setresuid");
        char pts_path[32];
        snprintf(pts_path, sizeof(pts_path), "/dev/pts/%u", ptn);
        CHECK_ERR(open(pts_path, O_RDWR), EACCES, "u1001 blocked from u1000 /dev/pts/N");
        _exit(g_fails ? 1 : 0);
    }
    wait_child_ok(pu, "pty_intruder");
    wait_child_ok(pm, "pty_master");

    printf("[sec_probe] PASS: /dev/* lockdown, FD_FLAG_HW_AUTH mmap retention, /dev/pts/N isolation\n");
    fflush(stdout);
}

/* =========================================================================
 * 6. Real Unix Domain Socket SO_PEERCRED & Path/Mode DAC
 * ========================================================================= */
static void test_unix_peercred_and_dac(void) {
    const char *srv_path = "/run/sec_test.sock";
    unlink(srv_path);

    int lfd = socket(AF_UNIX, SOCK_STREAM, 0);
    CHECK(lfd >= 0, "unix server socket");
    struct sockaddr_un sa;
    memset(&sa, 0, sizeof(sa));
    sa.sun_family = AF_UNIX;
    strcpy(sa.sun_path, srv_path);
    CHECK(bind(lfd, (struct sockaddr *)&sa, sizeof(sa)) == 0, "bind /run/sec_test.sock");
    CHECK(listen(lfd, 4) == 0, "listen /run/sec_test.sock");
    CHECK(chmod(srv_path, 0666) == 0, "chmod /run/sec_test.sock 0666");

    struct stat sst;
    CHECK(stat(srv_path, &sst) == 0, "stat /run/sec_test.sock");
    CHECK((sst.st_mode & 0777) == 0666 && sst.st_uid == 0 && sst.st_gid == 0,
          "stat unix sock reports real mode 0666 and uid/gid 0:0");

    pid_t srv_pid = getpid();
    pid_t cli_pid = fork();
    CHECK(cli_pid >= 0, "fork unix client");
    if (cli_pid == 0) {
        g_fails = 0;
        close(lfd);
        CHECK(setresgid(1000, 1000, 1000) == 0, "unix cli setresgid");
        CHECK(setresuid(1000, 1000, 1000) == 0, "unix cli setresuid");

        int cfd = socket(AF_UNIX, SOCK_STREAM, 0);
        CHECK(cfd >= 0, "unix client socket");
        CHECK(connect(cfd, (struct sockaddr *)&sa, sizeof(sa)) == 0, "u1000 connect 0666 sock");

        struct my_ucred cred;
        socklen_t clen = sizeof(cred);
        memset(&cred, 0xff, sizeof(cred));
        CHECK(getsockopt(cfd, SOL_SOCKET, SO_PEERCRED, &cred, &clen) == 0, "client getsockopt SO_PEERCRED");
        CHECK(cred.uid == 0 && cred.gid == 0 && cred.pid == (int32_t)srv_pid,
              "client sees server SO_PEERCRED uid=0");

        char ok = 'K';
        CHECK(write(cfd, &ok, 1) == 1, "client write");
        close(cfd);
        _exit(g_fails ? 1 : 0);
    }

    int afd = accept(lfd, NULL, NULL);
    CHECK(afd >= 0, "server accept");
    if (afd >= 0) {
        struct my_ucred cred;
        socklen_t clen = sizeof(cred);
        memset(&cred, 0xff, sizeof(cred));
        CHECK(getsockopt(afd, SOL_SOCKET, SO_PEERCRED, &cred, &clen) == 0, "server getsockopt SO_PEERCRED");
        if (cred.uid != 1000 || cred.gid != 1000 || cred.pid != (int32_t)cli_pid) {
            printf("[sec_probe] FAIL: server SO_PEERCRED got pid=%d uid=%u gid=%u expected pid=%d uid=1000 gid=1000\n",
                   cred.pid, cred.uid, cred.gid, (int)cli_pid);
            g_fails++;
        }
        char ch = 0;
        CHECK(read(afd, &ch, 1) == 1 && ch == 'K', "server read client byte");
        close(afd);
    }
    wait_child_ok(cli_pid, "unix_client");
    close(lfd);
    unlink(srv_path);

    /* Now u1000 binds /tmp/u1000.sock (0600) and u1001 must get -EACCES */
    const char *u_path = "/tmp/u1000.sock";
    unlink(u_path);
    int sync_p[2];
    CHECK(pipe(sync_p) == 0, "sock sync pipe");

    pid_t u_srv = fork();
    CHECK(u_srv >= 0, "fork u1000 sock server");
    if (u_srv == 0) {
        g_fails = 0;
        close(sync_p[0]);
        CHECK(setresgid(1000, 1000, 1000) == 0, "u_srv setresgid");
        CHECK(setresuid(1000, 1000, 1000) == 0, "u_srv setresuid");

        /* Unpriv bind in root-owned 0755 /run must fail with EACCES */
        int bad_fd = socket(AF_UNIX, SOCK_STREAM, 0);
        struct sockaddr_un bsa;
        memset(&bsa, 0, sizeof(bsa));
        bsa.sun_family = AF_UNIX;
        strcpy(bsa.sun_path, "/run/u1000_denied.sock");
        CHECK_ERR(bind(bad_fd, (struct sockaddr *)&bsa, sizeof(bsa)), EACCES, "u1000 bind in /run EACCES");
        close(bad_fd);

        int sfd = socket(AF_UNIX, SOCK_STREAM, 0);
        CHECK(sfd >= 0, "u1000 sock");
        struct sockaddr_un usa;
        memset(&usa, 0, sizeof(usa));
        usa.sun_family = AF_UNIX;
        strcpy(usa.sun_path, u_path);
        CHECK(bind(sfd, (struct sockaddr *)&usa, sizeof(usa)) == 0, "u1000 bind /tmp/u1000.sock");
        CHECK(listen(sfd, 4) == 0, "u1000 listen");
        CHECK(chmod(u_path, 0600) == 0, "u1000 chmod 0600");

        char ready = 'R';
        CHECK(write(sync_p[1], &ready, 1) == 1, "signal u1000 sock ready");
        usleep(150000);
        close(sfd);
        unlink(u_path);
        _exit(g_fails ? 1 : 0);
    }
    close(sync_p[1]);
    char rdy = 0;
    CHECK(read(sync_p[0], &rdy, 1) == 1 && rdy == 'R', "wait u1000 sock ready");
    close(sync_p[0]);

    pid_t u_cli = fork();
    CHECK(u_cli >= 0, "fork u1001 sock intruder");
    if (u_cli == 0) {
        g_fails = 0;
        CHECK(setresgid(1001, 1001, 1001) == 0, "u_cli setresgid");
        CHECK(setresuid(1001, 1001, 1001) == 0, "u_cli setresuid");
        int cfd = socket(AF_UNIX, SOCK_STREAM, 0);
        struct sockaddr_un usa;
        memset(&usa, 0, sizeof(usa));
        usa.sun_family = AF_UNIX;
        strcpy(usa.sun_path, u_path);
        CHECK_ERR(connect(cfd, (struct sockaddr *)&usa, sizeof(usa)), EACCES, "u1001 connect u1000 0600 sock EACCES");
        CHECK_ERR(chmod(u_path, 0666), EPERM, "u1001 chmod u1000 sock EPERM");
        CHECK_ERR(unlink(u_path), EACCES, "u1001 unlink u1000 sock in sticky /tmp EACCES");
        close(cfd);
        _exit(g_fails ? 1 : 0);
    }
    wait_child_ok(u_cli, "unix_u1001_intruder");
    wait_child_ok(u_srv, "unix_u1000_server");

    /* socketpair SO_PEERCRED */
    int sp[2];
    CHECK(socketpair(AF_UNIX, SOCK_STREAM, 0, sp) == 0, "socketpair");
    struct my_ucred spc;
    socklen_t spl = sizeof(spc);
    CHECK(getsockopt(sp[0], SOL_SOCKET, SO_PEERCRED, &spc, &spl) == 0, "socketpair SO_PEERCRED");
    CHECK(spc.pid == (int32_t)getpid() && spc.uid == 0 && spc.gid == 0, "socketpair cred matches");
    /* Wrong protocol level for SO_PEERCRED must fail with ENOPROTOOPT */
    spl = sizeof(spc);
    CHECK_ERR(getsockopt(sp[0], IPPROTO_TCP, SO_PEERCRED, &spc, &spl), ENOPROTOOPT, "IPPROTO_TCP SO_PEERCRED ENOPROTOOPT");
    close(sp[0]);
    close(sp[1]);

    /* Shadowing existing VFS/LexFS file & unprivileged bind under root-owned /mnt must be rejected */
    int vf = open("/tmp/sec_vfs_shadow", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(vf >= 0, "create /tmp/sec_vfs_shadow");
    if (vf >= 0) close(vf);
    unlink("/mnt/sec_lexfs_shadow");
    int lf = open("/mnt/sec_lexfs_shadow", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(lf >= 0, "create /mnt/sec_lexfs_shadow");
    if (lf >= 0) close(lf);
    mkdir("/mnt/sockdir", 01777);
    chmod("/mnt/sockdir", 01777);

    /* Root bind shadowing existing /mnt file -> EADDRINUSE; missing parent -> ENOENT */
    {
        int sr = socket(AF_UNIX, SOCK_STREAM, 0);
        struct sockaddr_un sar;
        memset(&sar, 0, sizeof(sar));
        sar.sun_family = AF_UNIX;
        strcpy(sar.sun_path, "/mnt/sec_lexfs_shadow");
        CHECK_ERR(bind(sr, (struct sockaddr *)&sar, sizeof(sar)), EADDRINUSE, "unix bind shadowing LexFS file EADDRINUSE");
        strcpy(sar.sun_path, "/mnt/no_such_dir/a.sock");
        CHECK_ERR(bind(sr, (struct sockaddr *)&sar, sizeof(sar)), ENOENT, "unix bind missing LexFS parent ENOENT");
        close(sr);
    }

    pid_t ub = fork();
    CHECK(ub >= 0, "fork unix bind bypass checks");
    if (ub == 0) {
        g_fails = 0;
        CHECK(setresgid(1000, 1000, 1000) == 0, "ub setresgid");
        CHECK(setresuid(1000, 1000, 1000) == 0, "ub setresuid");
        int s1 = socket(AF_UNIX, SOCK_STREAM, 0);
        struct sockaddr_un sa1;
        memset(&sa1, 0, sizeof(sa1));
        sa1.sun_family = AF_UNIX;
        strcpy(sa1.sun_path, "/tmp/sec_vfs_shadow");
        CHECK_ERR(bind(s1, (struct sockaddr *)&sa1, sizeof(sa1)), EADDRINUSE, "unix bind shadowing VFS file EADDRINUSE");
        strcpy(sa1.sun_path, "/mnt/bad_lexfs.sock");
        CHECK_ERR(bind(s1, (struct sockaddr *)&sa1, sizeof(sa1)), EACCES, "unix bind under root-owned /mnt EACCES");
        strcpy(sa1.sun_path, "/tmp/sec_rebind.sock");
        CHECK(bind(s1, (struct sockaddr *)&sa1, sizeof(sa1)) == 0, "first bind ok");
        strcpy(sa1.sun_path, "/tmp/sec_rebind2.sock");
        CHECK_ERR(bind(s1, (struct sockaddr *)&sa1, sizeof(sa1)), EINVAL, "double bind EINVAL");
        close(s1);
        unlink("/tmp/sec_rebind.sock");
        _exit(g_fails ? 1 : 0);
    }
    wait_child_ok(ub, "unix_bind_bypass");
    unlink("/tmp/sec_vfs_shadow");
    unlink("/mnt/sec_lexfs_shadow");

    /* Full persistent LexFS (/mnt/sockdir) AF_UNIX lifecycle + DAC + sticky unlink + data + SO_PEERCRED */
    const char *m_sock = "/mnt/sockdir/app.sock";
    unlink(m_sock);
    int lp1[2], lp2[2];
    CHECK(pipe(lp1) == 0 && pipe(lp2) == 0, "lexfs sock sync pipes");
    pid_t l_srv = fork();
    CHECK(l_srv >= 0, "fork lexfs unix server");
    if (l_srv == 0) {
        g_fails = 0;
        close(lp1[0]); close(lp2[1]);
        CHECK(setresgid(1000, 1000, 1000) == 0, "l_srv setresgid");
        CHECK(setresuid(1000, 1000, 1000) == 0, "l_srv setresuid");
        int sfd = socket(AF_UNIX, SOCK_STREAM, 0);
        CHECK(sfd >= 0, "l_srv socket");
        struct sockaddr_un lsa;
        memset(&lsa, 0, sizeof(lsa));
        lsa.sun_family = AF_UNIX;
        strcpy(lsa.sun_path, m_sock);
        CHECK(bind(sfd, (struct sockaddr *)&lsa, sizeof(lsa)) == 0, "u1000 bind /mnt/sockdir/app.sock");
        struct stat st_s;
        CHECK(stat(m_sock, &st_s) == 0 && S_ISSOCK(st_s.st_mode) && st_s.st_uid == 1000, "stat /mnt/sockdir/app.sock S_ISSOCK");
        CHECK_ERR(open(m_sock, O_RDONLY), ENXIO, "open S_IFSOCK on LexFS ENXIO");
        CHECK(listen(sfd, 4) == 0, "l_srv listen");
        CHECK(chmod(m_sock, 0600) == 0, "l_srv chmod 0600");
        char b = '1';
        CHECK(write(lp1[1], &b, 1) == 1, "signal l_srv 0600 ready");
        CHECK(read(lp2[0], &b, 1) == 1 && b == '2', "wait intruder checks done");
        CHECK(chmod(m_sock, 0666) == 0, "l_srv chmod 0666");
        b = '3';
        CHECK(write(lp1[1], &b, 1) == 1, "signal l_srv 0666 ready");
        int afd = accept(sfd, NULL, NULL);
        CHECK(afd >= 0, "l_srv accept");
        if (afd >= 0) {
            struct my_ucred lc;
            socklen_t lcl = sizeof(lc);
            CHECK(getsockopt(afd, SOL_SOCKET, SO_PEERCRED, &lc, &lcl) == 0 && lc.uid == 1001, "l_srv SO_PEERCRED uid==1001");
            char msg[8] = {0};
            CHECK(read(afd, msg, 4) == 4 && memcmp(msg, "PING", 4) == 0, "l_srv read PING");
            CHECK(write(afd, "PONG", 4) == 4, "l_srv write PONG");
            close(afd);
        }
        close(sfd);
        CHECK(unlink(m_sock) == 0, "l_srv unlink /mnt/sockdir/app.sock");
        CHECK_ERR(stat(m_sock, &st_s), ENOENT, "stat after unlink ENOENT");
        close(lp1[1]); close(lp2[0]);
        _exit(g_fails ? 1 : 0);
    }
    close(lp1[1]); close(lp2[0]);
    char sigb = 0;
    CHECK(read(lp1[0], &sigb, 1) == 1 && sigb == '1', "wait l_srv 0600 ready");

    pid_t l_cli = fork();
    CHECK(l_cli >= 0, "fork lexfs unix u1001 client");
    if (l_cli == 0) {
        g_fails = 0;
        CHECK(setresgid(1001, 1001, 1001) == 0, "l_cli setresgid");
        CHECK(setresuid(1001, 1001, 1001) == 0, "l_cli setresuid");
        int cfd = socket(AF_UNIX, SOCK_STREAM, 0);
        struct sockaddr_un lsa;
        memset(&lsa, 0, sizeof(lsa));
        lsa.sun_family = AF_UNIX;
        strcpy(lsa.sun_path, m_sock);
        CHECK_ERR(connect(cfd, (struct sockaddr *)&lsa, sizeof(lsa)), EACCES, "u1001 connect /mnt 0600 sock EACCES");
        CHECK_ERR(chmod(m_sock, 0666), EPERM, "u1001 chmod /mnt u1000 sock EPERM");
        CHECK_ERR(unlink(m_sock), EACCES, "u1001 unlink /mnt sticky sock EACCES");
        char b2 = '2';
        CHECK(write(lp2[1], &b2, 1) == 1, "signal l_srv open perms");
        CHECK(read(lp1[0], &b2, 1) == 1 && b2 == '3', "wait l_srv 0666 ready");
        CHECK(connect(cfd, (struct sockaddr *)&lsa, sizeof(lsa)) == 0, "u1001 connect /mnt 0666 sock ok");
        CHECK(write(cfd, "PING", 4) == 4, "l_cli write PING");
        char resp[8] = {0};
        CHECK(read(cfd, resp, 4) == 4 && memcmp(resp, "PONG", 4) == 0, "l_cli read PONG");
        close(cfd);
        _exit(g_fails ? 1 : 0);
    }
    close(lp1[0]); close(lp2[1]);
    wait_child_ok(l_cli, "lexfs_unix_u1001_client");
    wait_child_ok(l_srv, "lexfs_unix_u1000_server");
    CHECK(rmdir("/mnt/sockdir") == 0, "rmdir /mnt/sockdir");

    printf("[sec_probe] PASS: real Unix SO_PEERCRED & path/mode DAC (VFS + persistent LexFS ext4)\n");
    fflush(stdout);
}

/* =========================================================================
 * 7. Adversarial Security Review Regression Suite
 * ========================================================================= */
static void test_adversarial_regressions(pid_t parent_pid) {
    umask(0);
    const char fake_elf[64] = "\x7f""ELF\x02\x01\x01\x00";

    /* 7a. chown(65536) rejected on VFS and LexFS */
    CHECK_ERR(chown("/run/sec_root_0600", 65536, 0), EINVAL, "VFS chown 65536 EINVAL");
    CHECK_ERR(chown("/mnt/sec_root_0600", 65536, 0), EINVAL, "LexFS chown 65536 EINVAL");

    /* 7b. Explicit mode=0 preserved on O_CREAT (both VFS & LexFS) */
    unlink("/tmp/sec_mode0_vfs");
    unlink("/mnt/sec_mode0_lexfs");
    int m0v = open("/tmp/sec_mode0_vfs", O_CREAT | O_RDWR, 0);
    CHECK(m0v >= 0, "create VFS mode 0");
    if (m0v >= 0) close(m0v);
    int m0l = open("/mnt/sec_mode0_lexfs", O_CREAT | O_RDWR, 0);
    CHECK(m0l >= 0, "create LexFS mode 0");
    if (m0l >= 0) close(m0l);
    struct stat st0;
    CHECK(stat("/tmp/sec_mode0_vfs", &st0) == 0 && (st0.st_mode & 0777) == 0, "VFS mode 0 preserved");
    CHECK(stat("/mnt/sec_mode0_lexfs", &st0) == 0 && (st0.st_mode & 0777) == 0, "LexFS mode 0 preserved");
    unlink("/tmp/sec_mode0_vfs");
    unlink("/mnt/sec_mode0_lexfs");

    /* 7c. Prepare binaries & 0444 dirs & xattrs for unpriv execve / fchdir / xattr / hardlink checks */
    const char *exec_paths[4] = {
        "/tmp/sec_exec_0700", "/tmp/sec_exec_0600",
        "/mnt/sec_exec_0700", "/mnt/sec_exec_0600"
    };
    const mode_t exec_modes[4] = { 0700, 0600, 0700, 0600 };
    for (int i = 0; i < 4; i++) {
        unlink(exec_paths[i]);
        int efd = open(exec_paths[i], O_CREAT | O_RDWR | O_TRUNC, exec_modes[i]);
        CHECK(efd >= 0, "create exec test bin");
        if (efd >= 0) {
            CHECK(write(efd, fake_elf, sizeof(fake_elf)) == (ssize_t)sizeof(fake_elf), "write exec bin");
            close(efd);
        }
        CHECK(chmod(exec_paths[i], exec_modes[i]) == 0, "chmod exec bin");
    }
    /* Shebang script on VFS pointing to root-only 0700 interpreter */
    unlink("/tmp/sec_shebang");
    int sfd = open("/tmp/sec_shebang", O_CREAT | O_RDWR | O_TRUNC, 0755);
    CHECK(sfd >= 0, "create shebang script");
    if (sfd >= 0) {
        const char *sb = "#!/tmp/sec_exec_0700\n";
        CHECK(write(sfd, sb, strlen(sb)) == (ssize_t)strlen(sb), "write shebang");
        close(sfd);
    }
    CHECK(chmod("/tmp/sec_shebang", 0755) == 0, "chmod shebang 0755");

    /* 0444 dirs on VFS and LexFS for fchdir X check */
    mkdir("/tmp/sec_dir_0444", 0755);
    CHECK(chmod("/tmp/sec_dir_0444", 0444) == 0, "chmod VFS dir 0444");
    mkdir("/mnt/sec_dir_0444", 0755);
    CHECK(chmod("/mnt/sec_dir_0444", 0444) == 0, "chmod LexFS dir 0444");

    /* Root sets user.rootkey on /mnt/sec_root_0600 and creates u1000 xattr test file */
    CHECK(setxattr("/mnt/sec_root_0600", "user.rootkey", "topsec", 6, 0) == 0, "root setxattr user.rootkey");
    unlink("/mnt/sec_u1000_xattr");
    int xf = open("/mnt/sec_u1000_xattr", O_CREAT | O_RDWR | O_TRUNC, 0600);
    CHECK(xf >= 0, "create u1000 xattr file");
    if (xf >= 0) close(xf);
    CHECK(chown("/mnt/sec_u1000_xattr", 1000, 1000) == 0, "chown u1000 xattr file");
    CHECK(setxattr("/mnt/sec_u1000_xattr", "trusted.hidden", "sec", 3, 0) == 0, "root setxattr trusted.hidden on u1000 file");

    /* 7d. Hardlink rename UAF check on LexFS */
    unlink("/mnt/hl_a"); unlink("/mnt/hl_b"); unlink("/mnt/hl_src");
    int hfa = open("/mnt/hl_a", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(hfa >= 0, "create /mnt/hl_a");
    if (hfa >= 0) { CHECK(write(hfa, "KEEPDATA", 8) == 8, "write hl_a"); close(hfa); }
    CHECK(link("/mnt/hl_a", "/mnt/hl_b") == 0, "link hl_a -> hl_b");
    int hfs = open("/mnt/hl_src", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(hfs >= 0, "create /mnt/hl_src");
    if (hfs >= 0) { CHECK(write(hfs, "REPLACED", 8) == 8, "write hl_src"); close(hfs); }
    CHECK(rename("/mnt/hl_src", "/mnt/hl_b") == 0, "rename hl_src over hl_b");
    hfa = open("/mnt/hl_a", O_RDONLY);
    CHECK(hfa >= 0, "reopen hl_a after rename over hl_b");
    if (hfa >= 0) {
        char hbuf[16] = {0};
        CHECK(read(hfa, hbuf, 8) == 8 && memcmp(hbuf, "KEEPDATA", 8) == 0, "hl_a data intact (no UAF)");
        close(hfa);
    }
    unlink("/mnt/hl_a"); unlink("/mnt/hl_b");

    /* 7e. O_RDONLY /dev/fb0 mmap + mprotect write/exec upgrade & /dev/ps2raw O_RDWR must fail with EACCES */
    int fb_ro = open("/dev/fb0", O_RDONLY);
    if (fb_ro >= 0) {
        errno = 0;
        void *m = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_SHARED, fb_ro, 0);
        CHECK(m == MAP_FAILED && errno == EACCES, "O_RDONLY /dev/fb0 PROT_WRITE MAP_SHARED EACCES");
        if (m != MAP_FAILED) munmap(m, 4096);
        void *mro = mmap(NULL, 4096, PROT_READ, MAP_SHARED, fb_ro, 0);
        CHECK(mro != MAP_FAILED, "O_RDONLY /dev/fb0 PROT_READ MAP_SHARED ok");
        if (mro != MAP_FAILED) {
            CHECK_ERR(mprotect(mro, 4096, PROT_READ | PROT_WRITE), EACCES, "mprotect RO /dev/fb0 -> RW EACCES");
            CHECK_ERR(mprotect(mro, 4096, PROT_READ | PROT_EXEC), EACCES, "mprotect RO /dev/fb0 -> RX EACCES");
            munmap(mro, 4096);
        }
        close(fb_ro);
    }
    CHECK_ERR(open("/dev/ps2raw", O_RDWR), EACCES, "/dev/ps2raw O_RDWR denied EACCES");

    /* 7f. Chroot openat(dirfd, "../../..") escape test (both VFS and LexFS) */
    mkdir("/tmp/sec_jail", 0755);
    mkdir("/mnt/sec_jail", 0755);
    pid_t jc = fork();
    CHECK(jc >= 0, "fork chroot test");
    if (jc == 0) {
        g_fails = 0;
        CHECK(chroot("/tmp/sec_jail") == 0, "chroot /tmp/sec_jail");
        int dfd = open("/", O_RDONLY | O_DIRECTORY);
        CHECK(dfd >= 0, "open chroot /");
        CHECK_ERR(openat(dfd, "../../../../run/sec_root_0600", O_RDONLY), ENOENT, "chroot openat(dirfd, ..) clamped");
        if (dfd >= 0) close(dfd);
        _exit(g_fails ? 1 : 0);
    }
    wait_child_ok(jc, "chroot_dirfd_escape");

    pid_t jc2 = fork();
    CHECK(jc2 >= 0, "fork lexfs chroot test");
    if (jc2 == 0) {
        g_fails = 0;
        CHECK(chroot("/mnt/sec_jail") == 0, "chroot /mnt/sec_jail");
        int dfd = open("/", O_RDONLY | O_DIRECTORY);
        CHECK(dfd >= 0, "open lexfs chroot /");
        CHECK_ERR(openat(dfd, "../../sec_root_0600", O_RDONLY), ENOENT, "lexfs chroot openat(dirfd, ..) clamped");
        if (dfd >= 0) close(dfd);
        _exit(g_fails ? 1 : 0);
    }
    wait_child_ok(jc2, "lexfs_chroot_dirfd_escape");

    /* 7g. Unprivileged child testing execve X, xattr DAC, hardlink protection, fchdir X, and PTY TIOCSPGRP */
    pid_t uc = fork();
    CHECK(uc >= 0, "fork adversarial unpriv");
    if (uc == 0) {
        g_fails = 0;
        CHECK(setresgid(1000, 1000, 1000) == 0, "adv setresgid");
        CHECK(setresuid(1000, 1000, 1000) == 0, "adv setresuid");

        /* execve X DAC on VFS (0700, 0600, shebang->0700) and LexFS (0700, 0600) */
        char *argv[] = { "x", NULL };
        char *envp[] = { NULL };
        for (int i = 0; i < 4; i++) {
            CHECK_ERR(execve(exec_paths[i], argv, envp), EACCES, "unpriv execve root bin EACCES");
        }
        CHECK_ERR(execve("/tmp/sec_shebang", argv, envp), EACCES, "unpriv execve shebang root interp EACCES");

        /* LexFS xattr DAC & privileged namespace isolation */
        char xbuf[32];
        CHECK_ERR(getxattr("/mnt/sec_root_0600", "user.rootkey", xbuf, sizeof(xbuf)), EACCES, "unpriv getxattr root 0600 EACCES");
        CHECK_ERR(listxattr("/mnt/sec_root_0600", xbuf, sizeof(xbuf)), EACCES, "unpriv listxattr root 0600 EACCES");
        CHECK_ERR(setxattr("/mnt/sec_root_0600", "user.pwn", "1", 1, 0), EPERM, "unpriv setxattr root 0600 EPERM");
        CHECK_ERR(removexattr("/mnt/sec_root_0600", "user.rootkey"), EPERM, "unpriv removexattr root 0600 EPERM");
        CHECK_ERR(setxattr("/mnt/sec_u1000_xattr", "security.test", "1", 1, 0), EPERM, "unpriv setxattr security.* EPERM");
        CHECK_ERR(setxattr("/mnt/sec_u1000_xattr", "trusted.test", "1", 1, 0), EPERM, "unpriv setxattr trusted.* EPERM");
        CHECK(setxattr("/mnt/sec_u1000_xattr", "user.ok", "hi", 2, 0) == 0, "u1000 setxattr own user.ok");
        CHECK(getxattr("/mnt/sec_u1000_xattr", "user.ok", xbuf, sizeof(xbuf)) == 2 && memcmp(xbuf, "hi", 2) == 0, "u1000 getxattr own user.ok");
        /* listxattr as non-root must NOT leak trusted.hidden */
        char lbuf[64] = {0};
        ssize_t ll = listxattr("/mnt/sec_u1000_xattr", lbuf, sizeof(lbuf));
        CHECK(ll == 8 && memcmp(lbuf, "user.ok", 8) == 0, "u1000 listxattr hides trusted.*");
        CHECK(removexattr("/mnt/sec_u1000_xattr", "user.ok") == 0, "u1000 removexattr own user.ok");

        /* Protected hardlinks on LexFS */
        CHECK_ERR(link("/mnt/sec_root_0600", "/mnt/tmp/sec_hl_pwn"), EPERM, "unpriv link root 0600 EPERM");

        /* fchdir X permission on 0444 dirs (VFS & LexFS) */
        int vd = open("/tmp/sec_dir_0444", O_RDONLY | O_DIRECTORY);
        CHECK(vd >= 0, "open VFS 0444 dir O_RDONLY");
        if (vd >= 0) {
            CHECK_ERR(fchdir(vd), EACCES, "VFS fchdir 0444 dir EACCES");
            close(vd);
        }
        int ld = open("/mnt/sec_dir_0444", O_RDONLY | O_DIRECTORY);
        CHECK(ld >= 0, "open LexFS 0444 dir O_RDONLY");
        if (ld >= 0) {
            CHECK_ERR(fchdir(ld), EACCES, "LexFS fchdir 0444 dir EACCES");
            close(ld);
        }

        /* PTY TIOCSPGRP cross-UID signal injection blocked */
        int pm = open("/dev/ptmx", O_RDWR);
        CHECK(pm >= 0, "adv open /dev/ptmx");
        int unl = 0; uint32_t pn = 0;
        CHECK(ioctl(pm, TIOCSPTLCK, &unl) == 0, "adv unlock pty");
        CHECK(ioctl(pm, TIOCGPTN, &pn) == 0, "adv get ptn");
        char ppath[32];
        snprintf(ppath, sizeof(ppath), "/dev/pts/%u", pn);
        int ps = open(ppath, O_RDWR);
        CHECK(ps >= 0, "adv open slave");
        int target_pg = (int)getpgid(parent_pid);
        if (target_pg <= 0) target_pg = (int)parent_pid;
        CHECK_ERR(ioctl(ps, TIOCSPGRP, &target_pg), EPERM, "unpriv PTY TIOCSPGRP to mixed/root pgid EPERM");
        CHECK(setsid() > 0, "adv setsid");
        CHECK_ERR(ioctl(ps, TIOCSPGRP, &target_pg), EPERM, "unpriv PTY TIOCSPGRP to pure root pgid EPERM");
        int own_pg = (int)getpid();
        CHECK(ioctl(ps, TIOCSPGRP, &own_pg) == 0, "unpriv PTY TIOCSPGRP to own pgid allowed");
        char ctrl_c = 0x03;
        signal(SIGINT, SIG_IGN);
        CHECK(write(pm, &ctrl_c, 1) == 1, "write Ctrl-C to master");
        if (ps >= 0) close(ps);
        if (pm >= 0) close(pm);
        _exit(g_fails ? 1 : 0);
    }
    wait_child_ok(uc, "adversarial_unpriv");

    /* Cleanup */
    for (int i = 0; i < 4; i++) unlink(exec_paths[i]);
    unlink("/tmp/sec_shebang");
    rmdir("/tmp/sec_dir_0444");
    rmdir("/mnt/sec_dir_0444");
    rmdir("/tmp/sec_jail");
    rmdir("/mnt/sec_jail");
    unlink("/mnt/sec_u1000_xattr");

    printf("[sec_probe] PASS: adversarial security review regressions\n");
    fflush(stdout);
}

/* =========================================================================
 * 3b. Relocated Lexell-native ABI (1450..1481) leaves Linux 450..481 unshadowed
 * ========================================================================= */
static void test_syscall_abi_decollision(void) {
    /* Linux x86-64 numbers formerly shadowed by Lexell-native syscalls must return -ENOSYS */
    const long linux_nums[] = {450, 451, 459, 463 /* setxattrat */, 465, 468};
    for (size_t i = 0; i < sizeof(linux_nums) / sizeof(linux_nums[0]); i++) {
        CHECK_ERR(syscall(linux_nums[i], 0L, 0L, 0L, 0L, 0L, 0L), ENOSYS,
                  "former native slot returns ENOSYS");
    }
    /* Relocated Lexell-native syscalls (1452, 1468) succeed (use raw_syscall1 since CAP_ALL == ~0ULL == -1) */
    uint64_t caps = raw_syscall1(SYS_LEXELL_DROP_CAPS, 0ULL);
    CHECK(caps == ~0ULL, "SYS_LEXELL_DROP_CAPS (1468) returns CAP_ALL");
    CHECK(syscall(SYS_LEXELL_SET_ENCLAVE, 2L, 0L, 0L) == 0, "SYS_LEXELL_SET_ENCLAVE (1452) succeeds");
    printf("[sec_probe] PASS: Linux syscalls 450..468 return -ENOSYS; native 1452/1468 succeed\n");
    fflush(stdout);
}

int main(void) {
    printf("[sec_probe] starting Phase 5A kernel security verification (pid=%d)...\n", (int)getpid());
    fflush(stdout);

    /* Wait briefly for /mnt (lexfsd) to finish mounting */
    for (int i = 0; i < 100; i++) {
        struct stat st;
        if (stat("/mnt/host_marker", &st) == 0) break;
        usleep(20000);
    }

    test_creds_and_crosscore(getpid());
    test_syscall_abi_decollision();
    test_nnp_and_sandbox();

    /* VFS DAC (/run + sticky /tmp) */
    test_fs_dac("VFS", "/run", "/tmp");

    /* LexFS DAC (/mnt + sticky /mnt/tmp) */
    CHECK(mkdir("/mnt/tmp", 0777) == 0 || errno == EEXIST, "mkdir /mnt/tmp");
    CHECK(chmod("/mnt/tmp", 01777) == 0, "chmod /mnt/tmp 01777");
    test_fs_dac("LexFS", "/mnt", "/mnt/tmp");

    test_dev_and_pty();
    test_unix_peercred_and_dac();
    test_adversarial_regressions(getpid());

    if (g_fails == 0) {
        printf("[sec_probe] ALL PHASE 5A SECURITY CHECKS PASSED!\n");
        fflush(stdout);
        return 0;
    }
    printf("[sec_probe] FAILED (%d failures)\n", g_fails);
    fflush(stdout);
    return 1;
}
