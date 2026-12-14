#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define SYS_LEXELL_LPAR_CREATE  469
#define SYS_LEXELL_LPAR_MAP_MEM 470
#define SYS_LEXELL_LPAR_RUN     471
#define SYS_LEXELL_LPAR_DESTROY 472

#define VMEXIT_INTR     0x060ULL
#define VMEXIT_HLT      0x078ULL
#define VMEXIT_IOIO     0x07bULL
#define VMEXIT_SHUTDOWN 0x07fULL
#define VMEXIT_VMMCALL  0x081ULL
#define VMEXIT_NPF      0x400ULL
#define VMEXIT_INVALID  0xffffffffffffffffULL

#define GUEST_RAM_BYTES (1024u * 1024u)
#define GUEST_PML4_GPA  0x01000ULL
#define GUEST_PDPT_GPA  0x02000ULL
#define GUEST_PD_GPA    0x03000ULL
#define GUEST_CODE_GPA  0x10000ULL
#define GUEST_MSG_GPA   0x18000ULL
#define GUEST_RING_GPA  0x20000ULL
#define GUEST_RSP_GPA   0x80000ULL
#define GUEST_FAULT_GPA 0x20000000ULL

struct LparRunState {
    uint64_t rax;
    uint64_t rbx;
    uint64_t rcx;
    uint64_t rdx;
    uint64_t rsi;
    uint64_t rdi;
    uint64_t rbp;
    uint64_t r8;
    uint64_t r9;
    uint64_t r10;
    uint64_t r11;
    uint64_t r12;
    uint64_t r13;
    uint64_t r14;
    uint64_t r15;
    uint64_t rip;
    uint64_t rsp;
    uint64_t rflags;
    uint64_t cr3;
    uint64_t exitCode;
    uint64_t exitInfo1;
    uint64_t exitInfo2;
    uint64_t nRip;
};

struct HiperSocketRing {
    volatile uint32_t req_seq;
    volatile uint32_t resp_seq;
    volatile uint64_t req_payload;
    volatile uint64_t resp_checksum;
};

static long raw_syscall4(long nr, long a1, long a2, long a3, long a4) {
    long ret;
    register long r10 __asm__("r10") = a4;
    __asm__ volatile(
        "syscall"
        : "=a"(ret)
        : "a"(nr), "D"(a1), "S"(a2), "d"(a3), "r"(r10)
        : "rcx", "r11", "memory"
    );
    return ret;
}

static long lpar_create(void) {
    return raw_syscall4(SYS_LEXELL_LPAR_CREATE, 0, 0, 0, 0);
}

static long lpar_map_mem(long vm_id, uint64_t user_va, uint64_t gpa, uint64_t page_count) {
    return raw_syscall4(SYS_LEXELL_LPAR_MAP_MEM, vm_id, (long)user_va, (long)gpa, (long)page_count);
}

static long lpar_run(long vm_id, struct LparRunState *st) {
    return raw_syscall4(SYS_LEXELL_LPAR_RUN, vm_id, (long)(uintptr_t)st, 0, 0);
}

static long lpar_destroy(long vm_id) {
    return raw_syscall4(SYS_LEXELL_LPAR_DESTROY, vm_id, 0, 0, 0);
}

static uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static int cmp_u64(const void *a, const void *b) {
    uint64_t va = *(const uint64_t *)a;
    uint64_t vb = *(const uint64_t *)b;
    if (va < vb) return -1;
    if (va > vb) return 1;
    return 0;
}

static const uint8_t GUEST_MICROKERNEL[] = {
    0xbe, 0x00, 0x80, 0x01, 0x00,
    0xb9, 0x14, 0x00, 0x00, 0x00,
    0x66, 0xba, 0xf8, 0x03,
    0xac,
    0xee,
    0xff, 0xc9,
    0x75, 0xfa,
    0x41, 0xbc, 0x01, 0x00, 0x00, 0x00,
    0x41, 0xbd, 0x00, 0x00, 0x02, 0x00,
    0x49, 0xbe, 0x00, 0x00, 0x34, 0x12, 0xbe, 0xba, 0xfe, 0xca,
    0x49, 0xbf, 0x00, 0x00, 0x00, 0x00, 0x5a, 0x5a, 0xa5, 0xa5,
    0x45, 0x89, 0x65, 0x00,
    0x4c, 0x89, 0xe0,
    0x48, 0xc1, 0xe0, 0x20,
    0x4c, 0x31, 0xf0,
    0x4c, 0x01, 0xe0,
    0x49, 0x89, 0x45, 0x08,
    0x48, 0x89, 0xc3,
    0x0f, 0x01, 0xd9,
    0x41, 0x8b, 0x45, 0x04,
    0x44, 0x39, 0xe0,
    0x75, 0x22,
    0x4c, 0x31, 0xfb,
    0x4c, 0x01, 0xe3,
    0x49, 0x39, 0x5d, 0x10,
    0x75, 0x16,
    0x41, 0xff, 0xc4,
    0x41, 0x83, 0xfc, 0x64,
    0x7e, 0xc7,
    0x48, 0xc7, 0xc3, 0x00, 0x00, 0x00, 0x20,
    0x48, 0x8b, 0x03,
    0x31, 0xc0,
    0xf4,
    0xb8, 0xad, 0xde, 0x00, 0x00,
    0xf4
};

int main(void) {
    uint8_t *ram = mmap(NULL, GUEST_RAM_BYTES, PROT_READ | PROT_WRITE,
                        MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (ram == MAP_FAILED) {
        perror("mmap guest ram");
        return 1;
    }
    for (size_t off = 0; off < GUEST_RAM_BYTES; off += 4096) {
        ram[off] = 0;
    }

    uint64_t *pml4 = (uint64_t *)(ram + GUEST_PML4_GPA);
    uint64_t *pdpt = (uint64_t *)(ram + GUEST_PDPT_GPA);
    uint64_t *pd   = (uint64_t *)(ram + GUEST_PD_GPA);
    pml4[0] = GUEST_PDPT_GPA | 0x07ULL;
    pdpt[0] = GUEST_PD_GPA | 0x07ULL;
    pd[0]   = 0x00000000ULL | 0x83ULL;
    pd[256] = GUEST_FAULT_GPA | 0x83ULL;

    const char *hello = "LEXLPAR_GUEST_HELLO\n";
    memcpy(ram + GUEST_MSG_GPA, hello, strlen(hello));
    memcpy(ram + GUEST_CODE_GPA, GUEST_MICROKERNEL, sizeof(GUEST_MICROKERNEL));

    long vm_id = lpar_create();
    if (vm_id < 0) {
        fprintf(stderr, "lexvmm: lpar_create failed rc=%ld\n", vm_id);
        return 1;
    }
    long mrc = lpar_map_mem(vm_id, (uint64_t)(uintptr_t)ram, 0, GUEST_RAM_BYTES / 4096);
    if (mrc != 0) {
        fprintf(stderr, "lexvmm: lpar_map_mem failed rc=%ld\n", mrc);
        return 1;
    }

    struct LparRunState st;
    memset(&st, 0, sizeof(st));
    st.rip = GUEST_CODE_GPA;
    st.rsp = GUEST_RSP_GPA;
    st.rflags = 0x2;
    st.cr3 = GUEST_PML4_GPA;

    struct HiperSocketRing *hs = (struct HiperSocketRing *)(ram + GUEST_RING_GPA);
    char serial_buf[128];
    size_t serial_len = 0;
    uint64_t hs_ops = 0;
    uint64_t hs_lat_ns[100];
    uint64_t npf_caught = 0;
    uint64_t vmexits = 0;
    int halted = 0;

    for (int iter = 0; iter < 512 && !halted; iter++) {
        uint64_t t0 = now_ns();
        long rrc = lpar_run(vm_id, &st);
        uint64_t dt = now_ns() - t0;
        if (rrc != 0) {
            fprintf(stderr, "lexvmm: lpar_run failed rc=%ld\n", rrc);
            return 1;
        }
        vmexits++;

        if (st.exitCode == VMEXIT_INTR) {
            continue;
        } else if (st.exitCode == VMEXIT_IOIO) {
            uint16_t port = (uint16_t)(st.exitInfo1 >> 16);
            int is_in = (int)(st.exitInfo1 & 1ULL);
            if (!is_in && port == 0x03f8 && serial_len + 1 < sizeof(serial_buf)) {
                char ch = (char)(st.rax & 0xffULL);
                if (ch != '\n') {
                    serial_buf[serial_len++] = ch;
                    serial_buf[serial_len] = '\0';
                }
            }
            st.rip = (st.nRip > st.rip) ? st.nRip : (st.rip + 1);
        } else if (st.exitCode == VMEXIT_VMMCALL) {
            uint32_t seq = hs->req_seq;
            uint64_t payload = hs->req_payload;
            hs->resp_checksum = (payload ^ 0xa5a55a5a00000000ULL) + (uint64_t)seq;
            __asm__ volatile("" ::: "memory");
            hs->resp_seq = seq;
            if (hs_ops < 100) {
                hs_lat_ns[hs_ops] = dt;
            }
            hs_ops++;
            st.rip = (st.nRip > st.rip) ? st.nRip : (st.rip + 3);
        } else if (st.exitCode == VMEXIT_NPF) {
            if (st.exitInfo2 != GUEST_FAULT_GPA) {
                fprintf(stderr, "lexvmm: unexpected NPF exitInfo2=0x%llx\n",
                        (unsigned long long)st.exitInfo2);
                return 1;
            }
            npf_caught++;
            st.rip = (st.nRip > st.rip) ? st.nRip : (st.rip + 3);
        } else if (st.exitCode == VMEXIT_HLT) {
            if (st.rax != 0) {
                fprintf(stderr, "lexvmm: guest HLT with error rax=0x%llx\n",
                        (unsigned long long)st.rax);
                return 1;
            }
            halted = 1;
        } else {
            fprintf(stderr, "lexvmm: unexpected VMEXIT code=0x%llx info1=0x%llx info2=0x%llx rip=0x%llx\n",
                    (unsigned long long)st.exitCode,
                    (unsigned long long)st.exitInfo1,
                    (unsigned long long)st.exitInfo2,
                    (unsigned long long)st.rip);
            return 1;
        }
    }

    if (!halted || strcmp(serial_buf, "LEXLPAR_GUEST_HELLO") != 0 || hs_ops != 100 || npf_caught != 1) {
        fprintf(stderr, "lexvmm: verification failed halted=%d serial='%s' hs_ops=%llu npf=%llu\n",
                halted, serial_buf, (unsigned long long)hs_ops, (unsigned long long)npf_caught);
        return 1;
    }

    if (lpar_destroy(vm_id) != 0) {
        fprintf(stderr, "lexvmm: lpar_destroy failed\n");
        return 1;
    }
    munmap(ram, GUEST_RAM_BYTES);

    qsort(hs_lat_ns, 100, sizeof(uint64_t), cmp_u64);
    uint64_t sum_ns = 0;
    for (int i = 0; i < 100; i++) sum_ns += hs_lat_ns[i];
    uint64_t p50_us = hs_lat_ns[50] / 1000ULL;
    uint64_t avg_us = (sum_ns / 100ULL) / 1000ULL;

    int pfd[2];
    if (pipe(pfd) != 0) {
        perror("pipe");
        return 1;
    }
    pid_t child = fork();
    if (child < 0) {
        perror("fork");
        return 1;
    }
    if (child == 0) {
        close(pfd[0]);
        uint8_t *cram = mmap(NULL, 65536, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (cram == MAP_FAILED) _exit(2);
        for (size_t off = 0; off < 65536; off += 4096) cram[off] = 0x5a;
        long cvm = lpar_create();
        if (cvm < 0) _exit(3);
        if (lpar_map_mem(cvm, (uint64_t)(uintptr_t)cram, 0, 16) != 0) _exit(4);
        char b = 'R';
        if (write(pfd[1], &b, 1) != 1) _exit(5);
        for (;;) sleep(10);
    }
    close(pfd[1]);
    char sync_b = 0;
    if (read(pfd[0], &sync_b, 1) != 1 || sync_b != 'R') {
        fprintf(stderr, "lexvmm: child sync failed\n");
        kill(child, SIGKILL);
        waitpid(child, NULL, 0);
        return 1;
    }
    close(pfd[0]);
    if (kill(child, SIGKILL) != 0) {
        perror("kill SIGKILL");
        return 1;
    }
    int status = 0;
    if (waitpid(child, &status, 0) != child || !WIFSIGNALED(status) || WTERMSIG(status) != SIGKILL) {
        fprintf(stderr, "lexvmm: child waitpid status=0x%x\n", status);
        return 1;
    }

    int pkfd = open("/proc/lexkernel", O_RDONLY);
    if (pkfd >= 0) {
        char pbuf[1024];
        ssize_t n = read(pkfd, pbuf, sizeof(pbuf) - 1);
        close(pkfd);
        if (n > 0) {
            pbuf[n] = '\0';
            printf("[lexvmm] proc_lexkernel: %s", pbuf);
        }
    }

    printf("LEXLPAR_PASS guest_serial=\"%s\" hipersockets_ops=%llu p50_us=%llu avg_us=%llu npf_caught=%llu vmexits=%llu kill_reclaim=1\n",
           serial_buf,
           (unsigned long long)hs_ops,
           (unsigned long long)p50_us,
           (unsigned long long)avg_us,
           (unsigned long long)npf_caught,
           (unsigned long long)vmexits);
    fflush(stdout);
    return 0;
}
