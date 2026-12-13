#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/sysinfo.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <unistd.h>

#ifndef SYS_statx
#define SYS_statx 332
#endif
#ifndef AT_EMPTY_PATH
#define AT_EMPTY_PATH 0x1000
#endif

extern int dyn_magic(void);
extern int dyn_fib(int n);
extern unsigned long dyn_checksum(const unsigned char *buf, size_t n);

struct k_statx {
    uint32_t stx_mask;
    uint32_t stx_blksize;
    uint64_t stx_attributes;
    uint32_t stx_nlink;
    uint32_t stx_uid;
    uint32_t stx_gid;
    uint16_t stx_mode;
    uint16_t __spare0[1];
    uint64_t stx_ino;
    uint64_t stx_size;
    uint64_t stx_blocks;
    uint64_t stx_attributes_mask;
    uint8_t  __rest[256 - 64];
};

static int fail(const char *msg) {
    fprintf(stderr, "[dyn_musl_test] FAIL: %s\n", msg);
    return 1;
}

int main(void) {
    /* 1. Direct shared library symbols from libdynmath.so */
    if (dyn_magic() != 0x1337CAFE) {
        return fail("dyn_magic mismatch");
    }
    int f15 = dyn_fib(15);
    if (f15 != 610) {
        return fail("dyn_fib(15) != 610");
    }

    /* 2. dlopen / dlsym test */
    void *handle = dlopen("/lib/libdynmath.so", RTLD_NOW);
    if (!handle) {
        return fail("dlopen(/lib/libdynmath.so) failed");
    }
    int (*sym_fib)(int) = (int (*)(int))dlsym(handle, "dyn_fib");
    if (!sym_fib || sym_fib(20) != 6765) {
        return fail("dlsym(dyn_fib)(20) != 6765");
    }

    /* 3. Create /tmp/dyn_mmap.dat, fsync/fdatasync, and test file-backed mmap + statx */
    const char *test_path = "/tmp/dyn_mmap.dat";
    const char *payload = "LexellKernel dynamic ELF + file-backed mmap + statx payload 0123456789!\n";
    size_t plen = strlen(payload);

    int fd = open(test_path, O_RDWR | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) {
        return fail("open /tmp/dyn_mmap.dat failed");
    }
    if (write(fd, payload, plen) != (ssize_t)plen) {
        close(fd);
        return fail("write /tmp/dyn_mmap.dat failed");
    }
    if (fdatasync(fd) != 0 || fsync(fd) != 0) {
        close(fd);
        return fail("fdatasync/fsync failed");
    }

    void *mapped = mmap(NULL, 4096, PROT_READ, MAP_PRIVATE, fd, 0);
    if (mapped == MAP_FAILED) {
        close(fd);
        return fail("file-backed mmap failed");
    }
    if (memcmp(mapped, payload, plen) != 0) {
        munmap(mapped, 4096);
        close(fd);
        return fail("file-backed mmap content mismatch");
    }
    /* Tail beyond EOF in same page must be zeroed */
    const unsigned char *mbytes = (const unsigned char *)mapped;
    for (size_t i = plen; i < 4096; i++) {
        if (mbytes[i] != 0) {
            munmap(mapped, 4096);
            close(fd);
            return fail("file-backed mmap tail not zeroed");
        }
    }
    unsigned long csum = dyn_checksum(mbytes, plen);
    munmap(mapped, 4096);

    /* 4. statx by path and by AT_EMPTY_PATH */
    struct k_statx sx;
    memset(&sx, 0, sizeof(sx));
    if (syscall(SYS_statx, AT_FDCWD, test_path, 0, 0x7ff, &sx) != 0) {
        close(fd);
        return fail("statx path failed");
    }
    if (sx.stx_size != plen || sx.stx_blksize != 4096) {
        close(fd);
        return fail("statx path size/blksize mismatch");
    }
    struct k_statx sx_fd;
    memset(&sx_fd, 0, sizeof(sx_fd));
    if (syscall(SYS_statx, fd, "", AT_EMPTY_PATH, 0x7ff, &sx_fd) != 0 || sx_fd.stx_size != plen) {
        close(fd);
        return fail("statx AT_EMPTY_PATH failed");
    }
    close(fd);
    unlink(test_path);

    /* 5. MAP_FIXED zeroing check */
    unsigned char *anon = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (anon == MAP_FAILED) {
        return fail("anon mmap failed");
    }
    memset(anon, 0xAB, 4096);
    unsigned char *fixed = mmap(anon, 4096, PROT_READ | PROT_WRITE,
                                MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0);
    if (fixed != anon) {
        return fail("MAP_FIXED mmap failed");
    }
    for (size_t i = 0; i < 4096; i++) {
        if (fixed[i] != 0) {
            return fail("MAP_FIXED did not zero reused physical page");
        }
    }
    munmap(fixed, 4096);

    /* 6. sched_getaffinity + gettimeofday + sysinfo + getrusage */
    cpu_set_t set;
    CPU_ZERO(&set);
    if (sched_getaffinity(0, sizeof(set), &set) != 0) {
        return fail("sched_getaffinity failed");
    }
    if (!CPU_ISSET(0, &set)) {
        return fail("CPU 0 not set in affinity mask");
    }
    struct timeval tv;
    if (gettimeofday(&tv, NULL) != 0) {
        return fail("gettimeofday failed");
    }
    struct sysinfo si;
    if (sysinfo(&si) != 0 || si.totalram == 0 || si.mem_unit != 1) {
        return fail("sysinfo failed");
    }
    struct rusage ru;
    if (getrusage(RUSAGE_SELF, &ru) != 0) {
        return fail("getrusage failed");
    }

    dlclose(handle);
    printf("[dyn_musl @ core 0] PASS: fib(15)=%d dlopen_fib(20)=6765 csum=0x%lx cpus=%d ram=%luMiB\n",
           f15, csum, CPU_COUNT(&set), (unsigned long)(si.totalram / (1024 * 1024)));
    fflush(stdout);
    return 0;
}
