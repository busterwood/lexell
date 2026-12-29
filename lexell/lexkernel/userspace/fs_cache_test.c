/* userspace/fs_cache_test.c -- Gate 41: Ring-3 Clock-LRU FS Cache, SHARE_RO mmap & SIGKILL Durability */
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

#define PAYLOAD_BYTES (256U * 1024U)

static inline uint64_t rdtsc_ordered(void) {
    uint32_t lo, hi;
    __asm__ volatile("lfence\n\trdtsc" : "=a"(lo), "=d"(hi) :: "memory");
    return ((uint64_t)hi << 32) | lo;
}

static int fail(const char *msg) {
    printf("[fs_cache_test @ core 0] FAIL: %s (errno=%d: %s)\n", msg, errno, strerror(errno));
    return 1;
}

static pid_t spawn_lexfsd(void) {
    pid_t pid = fork();
    if (pid < 0) return -1;
    if (pid == 0) {
        char *const argv[] = { "/sbin/lexfsd", NULL };
        char *const envp[] = { NULL };
        execve("/sbin/lexfsd", argv, envp);
        _exit(127);
    }
    return pid;
}

static int wait_for_file(const char *path) {
    struct stat st;
    for (int i = 0; i < 400; i++) {
        if (stat(path, &st) == 0) return 0;
        usleep(10000);
    }
    return -1;
}

static int read_proc_file(const char *path, char *buf, size_t cap) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    size_t off = 0;
    while (off + 1 < cap) {
        ssize_t n = read(fd, buf + off, cap - 1 - off);
        if (n <= 0) break;
        off += (size_t)n;
    }
    close(fd);
    buf[off] = '\0';
    return 0;
}

static int parse_u64_key(const char *hay, const char *key, uint64_t *out) {
    const char *p = strstr(hay, key);
    if (!p) return -1;
    p += strlen(key);
    while (*p == ' ' || *p == '\t') p++;
    *out = strtoull(p, NULL, 10);
    return 0;
}

static int read_payload(const char *path, uint8_t *buf, size_t len, uint64_t *out_cyc) {
    uint64_t t0 = rdtsc_ordered();
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    size_t off = 0;
    while (off < len) {
        ssize_t n = read(fd, buf + off, len - off);
        if (n <= 0) {
            close(fd);
            return -1;
        }
        off += (size_t)n;
    }
    close(fd);
    uint64_t t1 = rdtsc_ordered();
    *out_cyc = (t1 > t0) ? (t1 - t0) : 1ULL;
    return 0;
}

static int verify_payload_bytes(const uint8_t *buf, size_t len) {
    for (size_t i = 0; i < len; i++) {
        uint8_t expect = (uint8_t)((i * 131U + (i >> 8)) & 0xffU);
        if (buf[i] != expect) return -1;
    }
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    printf("[fs_cache_test @ core 0] spawning /sbin/lexfsd...\n");
    pid_t fs_pid = spawn_lexfsd();
    if (fs_pid < 0) return fail("fork /sbin/lexfsd");
    if (wait_for_file("/mnt/payload.bin") != 0) return fail("timeout waiting for /mnt/payload.bin");

    uint8_t *buf = malloc(PAYLOAD_BYTES);
    if (!buf) return fail("malloc payload");

    /* Test 1: Cold vs. Warm 0-IOPS Cache Hit Proof */
    uint64_t cold_cyc = 0, warm_cyc = 0;
    if (read_payload("/mnt/payload.bin", buf, PAYLOAD_BYTES, &cold_cyc) != 0) {
        return fail("cold read /mnt/payload.bin");
    }
    if (verify_payload_bytes(buf, PAYLOAD_BYTES) != 0) {
        return fail("cold read byte mismatch");
    }

    char proc_buf[2048];
    uint64_t cached_kb = 0, hits1 = 0, misses1 = 0, pinned1 = 0;
    if (read_proc_file("/proc/meminfo", proc_buf, sizeof(proc_buf)) != 0) return fail("read /proc/meminfo");
    if (parse_u64_key(proc_buf, "Cached:", &cached_kb) != 0 || cached_kb == 0) {
        return fail("Cached: in /proc/meminfo <= 0");
    }
    if (read_proc_file("/proc/lexkernel", proc_buf, sizeof(proc_buf)) != 0) return fail("read /proc/lexkernel 1");
    if (parse_u64_key(proc_buf, "fs_cache_hits=", &hits1) != 0 ||
        parse_u64_key(proc_buf, "fs_cache_misses=", &misses1) != 0 ||
        parse_u64_key(proc_buf, "fs_pinned_ro_pages=", &pinned1) != 0) {
        return fail("parse /proc/lexkernel 1");
    }
    if (misses1 == 0) return fail("expected fs_cache_misses > 0 after cold read");

    memset(buf, 0, PAYLOAD_BYTES);
    if (read_payload("/mnt/payload.bin", buf, PAYLOAD_BYTES, &warm_cyc) != 0) {
        return fail("warm read /mnt/payload.bin");
    }
    if (verify_payload_bytes(buf, PAYLOAD_BYTES) != 0) {
        return fail("warm read byte mismatch");
    }

    uint64_t hits2 = 0, misses2 = 0;
    if (read_proc_file("/proc/lexkernel", proc_buf, sizeof(proc_buf)) != 0) return fail("read /proc/lexkernel 2");
    if (parse_u64_key(proc_buf, "fs_cache_hits=", &hits2) != 0 ||
        parse_u64_key(proc_buf, "fs_cache_misses=", &misses2) != 0) {
        return fail("parse /proc/lexkernel 2");
    }
    if (misses2 != misses1) {
        printf("[fs_cache_test @ core 0] FAIL: warm read caused misses %llu -> %llu\n",
               (unsigned long long)misses1, (unsigned long long)misses2);
        return 1;
    }
    if (hits2 < hits1 + 64ULL) {
        printf("[fs_cache_test @ core 0] FAIL: hits1=%llu hits2=%llu (< +64)\n",
               (unsigned long long)hits1, (unsigned long long)hits2);
        return 1;
    }
    if (warm_cyc >= cold_cyc) {
        printf("[fs_cache_test @ core 0] FAIL: warm_cyc=%llu >= cold_cyc=%llu\n",
               (unsigned long long)warm_cyc, (unsigned long long)cold_cyc);
        return 1;
    }
    printf("[fs_cache_test @ core 0] TEST1_CACHE_HIT_PASS cached_kb=%llu cold_cyc=%llu warm_cyc=%llu hits=%llu->%llu misses=%llu\n",
           (unsigned long long)cached_kb, (unsigned long long)cold_cyc, (unsigned long long)warm_cyc,
           (unsigned long long)hits1, (unsigned long long)hits2, (unsigned long long)misses2);

    /* Test 2: Zero-Copy SHARE_RO mmap & Hardware SIGSEGV Proof */
    int mfd = open("/mnt/payload.bin", O_RDONLY);
    if (mfd < 0) return fail("open /mnt/payload.bin for mmap");
    uint8_t *mapped = mmap(NULL, PAYLOAD_BYTES, PROT_READ, MAP_PRIVATE, mfd, 0);
    if (mapped == MAP_FAILED) return fail("mmap SHARE_RO failed");
    if (verify_payload_bytes(mapped, PAYLOAD_BYTES) != 0) return fail("parent SHARE_RO mmap mismatch");

    uint64_t pinned2 = 0;
    if (read_proc_file("/proc/lexkernel", proc_buf, sizeof(proc_buf)) != 0) return fail("read /proc/lexkernel 3");
    if (parse_u64_key(proc_buf, "fs_pinned_ro_pages=", &pinned2) != 0 || pinned2 < 64ULL) {
        printf("[fs_cache_test @ core 0] FAIL: expected fs_pinned_ro_pages >= 64, got %llu\n",
               (unsigned long long)pinned2);
        return 1;
    }

    pid_t child = fork();
    if (child < 0) return fail("fork SHARE_RO child");
    if (child == 0) {
        if (verify_payload_bytes(mapped, PAYLOAD_BYTES) != 0) _exit(98);
        volatile uint8_t *vm = (volatile uint8_t *)mapped;
        vm[0] = 0xFFU; /* Must trap with hardware SIGSEGV! */
        _exit(99);
    }
    int cstatus = 0;
    if (waitpid(child, &cstatus, 0) != child) return fail("waitpid SHARE_RO child");
    if (!WIFSIGNALED(cstatus) || WTERMSIG(cstatus) != SIGSEGV) {
        printf("[fs_cache_test @ core 0] FAIL: expected child SIGSEGV (11), got status=0x%x\n", cstatus);
        return 1;
    }
    if (mapped[0] != 0 || verify_payload_bytes(mapped, PAYLOAD_BYTES) != 0) {
        return fail("parent SHARE_RO mapping corrupted after child write trap");
    }
    munmap(mapped, PAYLOAD_BYTES);
    close(mfd);
    free(buf);
    printf("[fs_cache_test @ core 0] TEST2_SHARE_RO_SIGSEGV_PASS pinned_ro_pages=%llu child_sig=%d\n",
           (unsigned long long)pinned2, WTERMSIG(cstatus));

    /* Test 3: SIGKILL Crash-Restart Durability */
    const char *dur_msg = "GATE41_SIGKILL_DURABLE_OK\n";
    int dfd = open("/mnt/after_cache.txt", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (dfd < 0) return fail("open /mnt/after_cache.txt");
    if (write(dfd, dur_msg, strlen(dur_msg)) != (ssize_t)strlen(dur_msg)) return fail("write /mnt/after_cache.txt");
    if (fsync(dfd) != 0) return fail("fsync /mnt/after_cache.txt");
    close(dfd);

    if (kill(fs_pid, SIGKILL) != 0) return fail("SIGKILL lexfsd");
    int fstatus = 0;
    if (waitpid(fs_pid, &fstatus, 0) != fs_pid) return fail("waitpid SIGKILL lexfsd");

    fs_pid = spawn_lexfsd();
    if (fs_pid < 0) return fail("respawn /sbin/lexfsd");
    if (wait_for_file("/mnt/after_cache.txt") != 0) return fail("timeout waiting for /mnt/after_cache.txt");

    int rfd = open("/mnt/after_cache.txt", O_RDONLY);
    if (rfd < 0) return fail("open /mnt/after_cache.txt after respawn");
    char rbuf[64];
    ssize_t rn = read(rfd, rbuf, sizeof(rbuf) - 1);
    close(rfd);
    if (rn <= 0) return fail("read /mnt/after_cache.txt");
    rbuf[rn] = '\0';
    if (strcmp(rbuf, dur_msg) != 0) return fail("after_cache.txt content mismatch");
    printf("[fs_cache_test @ core 0] TEST3_SIGKILL_DURABILITY_PASS\n");

    kill(fs_pid, SIGTERM);
    waitpid(fs_pid, &fstatus, 0);
    printf("[fs_cache_test @ core 0] ALL GATE 41 CHECKS PASSED!\n");
    return 0;
}
