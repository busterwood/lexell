/* userspace/grant_consumer.c
 * Core 0 static musl consumer for Phase B Milestone B3 (Gate 18):
 * Zero-copy arena page transfer IPC (SYS_LEXELL_RECV_GRANT / SYS_LEXELL_RELEASE_GRANT).
 */
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <unistd.h>

#define SYS_LEXELL_RECV_GRANT    453
#define SYS_LEXELL_RELEASE_GRANT 454

#define GRANT_MODE_SHARE_RO      0U
#define GRANT_MODE_MOVE          1U
#define EXPECTED_GRANT_VADDR     0x0000610000000000ULL

struct GrantInfo {
    uint64_t userVaddr;
    uint32_t byteLen;
    uint32_t mode;
    uint32_t grantSeq;
    uint32_t pageCount;
    uint64_t reserved;
};

_Static_assert(sizeof(struct GrantInfo) == 32, "GrantInfo sizeof mismatch");

static inline int64_t raw_syscall2(uint64_t n, uint64_t a1, uint64_t a2) {
    int64_t ret;
    __asm__ volatile("syscall" : "=a"(ret) : "a"(n), "D"(a1), "S"(a2) : "rcx", "r11", "memory");
    return ret;
}

static inline int64_t raw_syscall0(uint64_t n) {
    int64_t ret;
    __asm__ volatile("syscall" : "=a"(ret) : "a"(n) : "rcx", "r11", "memory");
    return ret;
}

static uint32_t crc32c_buf(const uint8_t *data, size_t len) {
    uint32_t crc = 0xffffffffU;
    for (size_t i = 0; i < len; i++) {
        crc ^= (uint32_t)data[i];
        for (int bit = 0; bit < 8; bit++) {
            uint32_t mask = (crc & 1U) ? 0x82F63B78U : 0U;
            crc = (crc >> 1) ^ mask;
        }
    }
    return crc ^ 0xffffffffU;
}

static uint32_t expected_crc32c_blocks(uint32_t start_blk, uint32_t num_blks) {
    uint32_t crc = 0xffffffffU;
    for (uint32_t b = 0; b < num_blks; b++) {
        uint32_t blk_idx = start_blk + b;
        for (uint32_t i = 0; i < 4096U; i++) {
            uint8_t val = (uint8_t)((blk_idx * 37U + i * 13U + 7U) & 0xffU);
            crc ^= (uint32_t)val;
            for (int bit = 0; bit < 8; bit++) {
                uint32_t mask = (crc & 1U) ? 0x82F63B78U : 0U;
                crc = (crc >> 1) ^ mask;
            }
        }
    }
    return crc ^ 0xffffffffU;
}

static int verify_blocks_direct(const uint8_t *ptr, uint32_t start_blk, uint32_t num_blks) {
    for (uint32_t b = 0; b < num_blks; b++) {
        uint32_t blk_idx = start_blk + b;
        for (uint32_t i = 0; i < 4096U; i++) {
            uint8_t exp = (uint8_t)((blk_idx * 37U + i * 13U + 7U) & 0xffU);
            uint8_t got = ptr[b * 4096U + i];
            if (got != exp) {
                fprintf(stderr, "FAIL: byte mismatch blk=%u off=%u got=0x%02x exp=0x%02x\n",
                        blk_idx, i, got, exp);
                return -1;
            }
        }
    }
    uint32_t got_crc = crc32c_buf(ptr, (size_t)num_blks * 4096U);
    uint32_t exp_crc = expected_crc32c_blocks(start_blk, num_blks);
    if (got_crc != exp_crc) {
        fprintf(stderr, "FAIL: CRC32C mismatch got=0x%08x exp=0x%08x\n", got_crc, exp_crc);
        return -1;
    }
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    /* 1. Receive SHARE_RO grant (65536 bytes, seq=1) */
    struct GrantInfo g1;
    int64_t r1 = raw_syscall2(SYS_LEXELL_RECV_GRANT, (uint64_t)(uintptr_t)&g1, 0);
    if (r1 != 0) {
        fprintf(stderr, "FAIL: RECV_GRANT #1 returned %ld\n", (long)r1);
        return 1;
    }
    if (g1.userVaddr != EXPECTED_GRANT_VADDR ||
        g1.byteLen != 65536U ||
        g1.mode != GRANT_MODE_SHARE_RO ||
        g1.grantSeq != 1U ||
        g1.pageCount != 16U) {
        fprintf(stderr, "FAIL: unexpected GrantInfo #1 va=0x%llx len=%u mode=%u seq=%u pages=%u\n",
                (unsigned long long)g1.userVaddr, g1.byteLen, g1.mode, g1.grantSeq, g1.pageCount);
        return 2;
    }

    /* 2. Verify all 65,536 bytes directly at 0x6100_0000_0000 (zero read()/memcpy()!) */
    const uint8_t *ro_ptr = (const uint8_t *)(uintptr_t)g1.userVaddr;
    if (verify_blocks_direct(ro_ptr, 0U, 16U) != 0) {
        return 3;
    }

    /* 3. Fork probe child to prove hardware RO page protection triggers SIGSEGV */
    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "FAIL: fork failed\n");
        return 4;
    }
    if (pid == 0) {
        *(volatile unsigned char *)EXPECTED_GRANT_VADDR = 0xAA;
        _exit(99);
    }
    int st = 0;
    if (waitpid(pid, &st, 0) != pid) {
        fprintf(stderr, "FAIL: waitpid failed\n");
        return 5;
    }
    if (!WIFSIGNALED(st) || WTERMSIG(st) != SIGSEGV) {
        fprintf(stderr, "FAIL: expected child SIGSEGV on RO write, got status=0x%x\n", st);
        return 6;
    }

    /* 4. Release SHARE_RO grant */
    int64_t rel1 = raw_syscall0(SYS_LEXELL_RELEASE_GRANT);
    if (rel1 != 0) {
        fprintf(stderr, "FAIL: RELEASE_GRANT #1 returned %ld\n", (long)rel1);
        return 7;
    }

    /* 5. Receive MOVE grant (32768 bytes, seq=2) */
    struct GrantInfo g2;
    int64_t r2 = raw_syscall2(SYS_LEXELL_RECV_GRANT, (uint64_t)(uintptr_t)&g2, 0);
    if (r2 != 0) {
        fprintf(stderr, "FAIL: RECV_GRANT #2 returned %ld\n", (long)r2);
        return 8;
    }
    if (g2.userVaddr != EXPECTED_GRANT_VADDR ||
        g2.byteLen != 32768U ||
        g2.mode != GRANT_MODE_MOVE ||
        g2.grantSeq != 2U ||
        g2.pageCount != 8U) {
        fprintf(stderr, "FAIL: unexpected GrantInfo #2 va=0x%llx len=%u mode=%u seq=%u pages=%u\n",
                (unsigned long long)g2.userVaddr, g2.byteLen, g2.mode, g2.grantSeq, g2.pageCount);
        return 9;
    }

    /* 6. Verify all 32,768 bytes directly, mutate first & last byte in-place, and release */
    volatile uint8_t *rw_ptr = (volatile uint8_t *)(uintptr_t)g2.userVaddr;
    if (verify_blocks_direct((const uint8_t *)(uintptr_t)g2.userVaddr, 16U, 8U) != 0) {
        return 10;
    }
    uint8_t first_orig = rw_ptr[0];
    uint8_t last_orig  = rw_ptr[32767];
    rw_ptr[0]     = (uint8_t)(first_orig ^ 0xffU);
    rw_ptr[32767] = (uint8_t)(last_orig ^ 0xffU);
    if (rw_ptr[0] != (uint8_t)(first_orig ^ 0xffU) ||
        rw_ptr[32767] != (uint8_t)(last_orig ^ 0xffU)) {
        fprintf(stderr, "FAIL: in-place RW mutation verification failed\n");
        return 11;
    }

    int64_t rel2 = raw_syscall0(SYS_LEXELL_RELEASE_GRANT);
    if (rel2 != 0) {
        fprintf(stderr, "FAIL: RELEASE_GRANT #2 returned %ld\n", (long)rel2);
        return 12;
    }

    printf("[grant_consumer @ core 0] PASS: share_ro_sigsegv=1 move_rw=1 zero_copy=1\n");
    printf("PHASE_B3_GATE18_PASS\n");
    return 0;
}
