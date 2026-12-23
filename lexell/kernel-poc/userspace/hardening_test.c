#define _GNU_SOURCE
#include <arpa/inet.h>
#include <cpuid.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/auxv.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#ifndef SYS_getrandom
#define SYS_getrandom 318
#endif
#define SYS_LEXELL_SET_ENCLAVE 1452
#define SYS_LEXELL_KEXEC_CORE  1456
#define SYS_LEXELL_VFIO_CLAIM  1460
#define SYS_LEXELL_FS_MOUNT    1465
#define SYS_LEXELL_DROP_CAPS   1468

#define CAP_SYS_HOTSWAP (1ULL << 0)
#define CAP_HW_VFIO     (1ULL << 1)
#define CAP_SYS_MOUNT   (1ULL << 2)
#define CAP_NET_PRIV    (1ULL << 3)
#define CAP_WLM_ADMIN   (1ULL << 4)
#define CAP_ALL         0xffffffffffffffffULL

#ifndef MAP_HUGETLB
#define MAP_HUGETLB 0x40000
#endif

static uint64_t raw_syscall1(uint64_t n, uint64_t a1) {
    uint64_t ret;
    __asm__ volatile("syscall"
                     : "=a"(ret)
                     : "a"(n), "D"(a1)
                     : "rcx", "r11", "memory");
    return ret;
}

static int parse_kv_flag(const char *buf, const char *key, int *out_val) {
    const char *p = strstr(buf, key);
    if (!p) return -1;
    p += strlen(key);
    if (*p != '0' && *p != '1') return -1;
    *out_val = *p - '0';
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    printf("[hardening_test @ core 0] starting Milestone H1A Gate 42...\n");

    /* 1. Verify /proc/lexkernel CPU security & TRNG flags */
    int lk_fd = open("/proc/lexkernel", O_RDONLY);
    if (lk_fd < 0) {
        fprintf(stderr, "FAIL: open /proc/lexkernel errno=%d\n", errno);
        return 1;
    }
    char lk_buf[1024];
    ssize_t lk_n = read(lk_fd, lk_buf, sizeof(lk_buf) - 1);
    close(lk_fd);
    if (lk_n <= 0) {
        fprintf(stderr, "FAIL: read /proc/lexkernel n=%zd\n", lk_n);
        return 1;
    }
    lk_buf[lk_n] = '\0';
    printf("[hardening_test @ core 0] /proc/lexkernel: %s", lk_buf);

    int smep = -1, umip = -1, pcid = -1, rdrand = -1;
    if (parse_kv_flag(lk_buf, "smep=", &smep) != 0 ||
        parse_kv_flag(lk_buf, "umip=", &umip) != 0 ||
        parse_kv_flag(lk_buf, "pcid=", &pcid) != 0 ||
        parse_kv_flag(lk_buf, "rdrand=", &rdrand) != 0) {
        fprintf(stderr, "FAIL: missing smep/umip/pcid/rdrand in /proc/lexkernel\n");
        return 1;
    }

    unsigned int max_leaf = __get_cpuid_max(0, NULL);
    unsigned int eax = 0, ebx = 0, ecx = 0, edx = 0;
    int exp_pcid = 0, exp_rdrand = 0, exp_smep = 0, exp_umip = 0;
    if (max_leaf >= 1 && __get_cpuid(1, &eax, &ebx, &ecx, &edx)) {
        exp_pcid = (ecx & (1u << 17)) ? 1 : 0;
        exp_rdrand = (ecx & (1u << 30)) ? 1 : 0;
    }
    if (max_leaf >= 7 && __get_cpuid_count(7, 0, &eax, &ebx, &ecx, &edx)) {
        exp_smep = (ebx & (1u << 7)) ? 1 : 0;
        exp_umip = (ecx & (1u << 2)) ? 1 : 0;
    }
    if (smep != exp_smep || umip != exp_umip || pcid != exp_pcid || rdrand != exp_rdrand) {
        fprintf(stderr,
                "FAIL: /proc/lexkernel mismatch got=(smep=%d umip=%d pcid=%d rdrand=%d) "
                "expected=(smep=%d umip=%d pcid=%d rdrand=%d)\n",
                smep, umip, pcid, rdrand, exp_smep, exp_umip, exp_pcid, exp_rdrand);
        return 1;
    }
    printf("[hardening_test @ core 0] TEST1_CPUID_FLAGS_PASS (smep=%d umip=%d pcid=%d rdrand=%d)\n",
           smep, umip, pcid, rdrand);

    /* 2. Verify getrandom(), /dev/urandom & AT_RANDOM high-entropy output */
    uint8_t r1[32] = {0}, r2[32] = {0}, r3[32] = {0};
    long g1 = syscall(SYS_getrandom, r1, sizeof(r1), 0);
    long g2 = syscall(SYS_getrandom, r2, sizeof(r2), 0);
    if (g1 != 32 || g2 != 32) {
        fprintf(stderr, "FAIL: getrandom returned %ld, %ld\n", g1, g2);
        return 1;
    }
    int ur_fd = open("/dev/urandom", O_RDONLY);
    if (ur_fd < 0 || read(ur_fd, r3, sizeof(r3)) != 32) {
        fprintf(stderr, "FAIL: /dev/urandom read failed\n");
        return 1;
    }
    close(ur_fd);
    int nz1 = 0, nz2 = 0, nz3 = 0;
    for (size_t i = 0; i < 32; i++) {
        if (r1[i]) nz1 = 1;
        if (r2[i]) nz2 = 1;
        if (r3[i]) nz3 = 1;
    }
    if (!nz1 || !nz2 || !nz3 || memcmp(r1, r2, 32) == 0 || memcmp(r1, r3, 32) == 0) {
        fprintf(stderr, "FAIL: RNG bytes invalid or repeated\n");
        return 1;
    }
    unsigned long at_rand = getauxval(AT_RANDOM);
    if (at_rand == 0) {
        fprintf(stderr, "FAIL: AT_RANDOM == 0\n");
        return 1;
    }
    printf("[hardening_test @ core 0] TEST2_ENTROPY_PASS\n");

    /* 3. Verify 64-bit Tcb.caps & SYS_LEXELL_DROP_CAPS (1468) */
    uint64_t initial_caps = raw_syscall1(SYS_LEXELL_DROP_CAPS, 0ULL);
    if (initial_caps != CAP_ALL) {
        fprintf(stderr, "FAIL: initial caps=0x%llx != CAP_ALL\n", (unsigned long long)initial_caps);
        return 1;
    }

    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "FAIL: fork errno=%d\n", errno);
        return 1;
    }
    if (pid == 0) {
        uint64_t drop_mask = CAP_SYS_HOTSWAP | CAP_HW_VFIO | CAP_SYS_MOUNT | CAP_WLM_ADMIN | CAP_NET_PRIV;
        uint64_t rem_caps = raw_syscall1(SYS_LEXELL_DROP_CAPS, drop_mask);
        if ((rem_caps & drop_mask) != 0) _exit(10);
        if (raw_syscall1(SYS_LEXELL_DROP_CAPS, 0ULL) != rem_caps) _exit(11);

        uint8_t dummy[64] = {0};
        errno = 0;
        if (syscall(SYS_LEXELL_KEXEC_CORE, "/bin/init") != -1 || errno != EPERM) _exit(12);
        errno = 0;
        if (syscall(SYS_LEXELL_VFIO_CLAIM, 0ULL, dummy) != -1 || errno != EPERM) _exit(13);
        errno = 0;
        if (syscall(SYS_LEXELL_FS_MOUNT, "/mnt", dummy) != -1 || errno != EPERM) _exit(14);
        errno = 0;
        if (syscall(SYS_LEXELL_SET_ENCLAVE, 1ULL, 5ULL, 0ULL) != -1 || errno != EPERM) _exit(15);
        errno = 0;
        if (syscall(SYS_LEXELL_SET_ENCLAVE, 0ULL, 5ULL, 0ULL) != -1 || errno != EPERM) _exit(16);
        errno = 0;
        if (syscall(SYS_reboot, 0xfee1deadUL, 0x28121969UL, 0x4321fedcUL, 0ULL) != -1 || errno != EPERM) _exit(17);

        int sfd = socket(AF_INET, SOCK_STREAM, 0);
        if (sfd < 0) _exit(18);
        struct sockaddr_in sa;
        memset(&sa, 0, sizeof(sa));
        sa.sin_family = AF_INET;
        sa.sin_port = htons(80);
        sa.sin_addr.s_addr = htonl(INADDR_ANY);
        errno = 0;
        if (bind(sfd, (struct sockaddr *)&sa, sizeof(sa)) != -1 || errno != EPERM) {
            close(sfd);
            _exit(19);
        }
        close(sfd);

        if (syscall(SYS_LEXELL_SET_ENCLAVE, 2ULL, 0ULL, 0ULL) != 0) _exit(20);
        if (syscall(SYS_LEXELL_SET_ENCLAVE, 3ULL, 0ULL, 0ULL) != 0) _exit(21);
        _exit(0);
    }

    int st = 0;
    if (waitpid(pid, &st, 0) != pid || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        fprintf(stderr, "FAIL: caps child failed st=0x%x (exit=%d)\n", st, WIFEXITED(st) ? WEXITSTATUS(st) : -1);
        return 1;
    }
    if (raw_syscall1(SYS_LEXELL_DROP_CAPS, 0ULL) != CAP_ALL) {
        fprintf(stderr, "FAIL: parent caps modified by child\n");
        return 1;
    }
    printf("[hardening_test @ core 0] TEST3_CAPS_ENFORCEMENT_PASS\n");

    /* 4. Verify 16 consecutive 2 MiB MAP_HUGETLB (PTE_HUGE) alloc/write/munmap cycles */
    const size_t HUGE_SZ = 2u * 1024u * 1024u;
    for (int cyc = 0; cyc < 16; cyc++) {
        uint8_t *hp = (uint8_t *)mmap(
            NULL, HUGE_SZ, PROT_READ | PROT_WRITE,
            MAP_PRIVATE | MAP_ANONYMOUS | MAP_HUGETLB, -1, 0
        );
        if (hp == MAP_FAILED) {
            fprintf(stderr, "FAIL: mmap MAP_HUGETLB cycle %d errno=%d\n", cyc, errno);
            return 1;
        }
        if (((uintptr_t)hp & (HUGE_SZ - 1u)) != 0) {
            fprintf(stderr, "FAIL: MAP_HUGETLB address not 2 MiB aligned: %p\n", (void *)hp);
            return 1;
        }
        for (size_t pg = 0; pg < 512; pg++) {
            uint8_t pat = (uint8_t)((cyc * 41 + pg) & 0xff);
            hp[pg * 4096u] = pat;
            hp[pg * 4096u + 4095u] = (uint8_t)(pat ^ 0xa5);
        }
        for (size_t pg = 0; pg < 512; pg++) {
            uint8_t pat = (uint8_t)((cyc * 41 + pg) & 0xff);
            if (hp[pg * 4096u] != pat || hp[pg * 4096u + 4095u] != (uint8_t)(pat ^ 0xa5)) {
                fprintf(stderr, "FAIL: MAP_HUGETLB verify mismatch cycle=%d pg=%zu\n", cyc, pg);
                return 1;
            }
        }
        if (munmap(hp, HUGE_SZ) != 0) {
            fprintf(stderr, "FAIL: munmap MAP_HUGETLB cycle %d errno=%d\n", cyc, errno);
            return 1;
        }
    }
    printf("[hardening_test @ core 0] TEST4_HUGETLB_16X2M_PASS (32 MiB recycled)\n");

    printf("[hardening_test @ core 0] ALL GATE 42 CHECKS PASSED!\n");
    return 0;
}
