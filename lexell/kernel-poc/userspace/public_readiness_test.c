#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static int g_fails = 0;

#define CHECK(cond, msg)                                                       \
    do {                                                                       \
        if (!(cond)) {                                                         \
            printf("[pub_ready] FAIL: %s (errno=%d)\n", (msg), errno);         \
            fflush(stdout);                                                    \
            g_fails++;                                                         \
        }                                                                      \
    } while (0)

static int write_all_pwrite(int fd, const void *buf, size_t len, off_t off) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t done = 0;
    while (done < len) {
        ssize_t n = pwrite(fd, p + done, len - done, off + (off_t)done);
        if (n <= 0) return -1;
        done += (size_t)n;
    }
    return 0;
}

static int read_all_pread(int fd, void *buf, size_t len, off_t off) {
    uint8_t *p = (uint8_t *)buf;
    size_t done = 0;
    while (done < len) {
        ssize_t n = pread(fd, p + done, len - done, off + (off_t)done);
        if (n <= 0) return -1;
        done += (size_t)n;
    }
    return 0;
}

static void run_boot1(void) {
    /* 1. Multi-page MAP_SHARED writeback + msync(MS_SYNC) + pread cache coherence */
    const char *multi_path = "/mnt/mmap_multi.bin";
    int mfd = open(multi_path, O_RDWR | O_CREAT | O_TRUNC, 0644);
    CHECK(mfd >= 0, "open multi_path O_RDWR");
    if (mfd >= 0) {
        uint8_t init_buf[12288];
        memset(init_buf, 'A', sizeof(init_buf));
        CHECK(write_all_pwrite(mfd, init_buf, sizeof(init_buf), 0) == 0, "seed multi_path");

        /* Prime LexFsDataCache with a pread before mmap */
        uint8_t warm[16];
        CHECK(read_all_pread(mfd, warm, sizeof(warm), 0) == 0 && warm[0] == 'A', "warm cache multi_path");

        uint8_t *p = (uint8_t *)mmap(NULL, 12288, PROT_READ | PROT_WRITE, MAP_SHARED, mfd, 0);
        CHECK(p != MAP_FAILED, "mmap multi_path MAP_SHARED");
        if (p != MAP_FAILED) {
            CHECK(p[0] == 'A' && p[4096] == 'A' && p[8192] == 'A', "initial mapped contents A");
            memcpy(p + 0, "MSYNC_PAGE0_DATA", 16);
            memcpy(p + 4096, "MSYNC_PAGE1_DATA", 16);
            memcpy(p + 8192, "MSYNC_PAGE2_DATA", 16);
            CHECK(msync(p, 12288, MS_SYNC) == 0, "msync multi_path MS_SYNC");

            uint8_t check[16];
            CHECK(read_all_pread(mfd, check, 16, 0) == 0 && memcmp(check, "MSYNC_PAGE0_DATA", 16) == 0,
                  "pread sees msync page 0");
            CHECK(read_all_pread(mfd, check, 16, 4096) == 0 && memcmp(check, "MSYNC_PAGE1_DATA", 16) == 0,
                  "pread sees msync page 1");
            CHECK(read_all_pread(mfd, check, 16, 8192) == 0 && memcmp(check, "MSYNC_PAGE2_DATA", 16) == 0,
                  "pread sees msync page 2");

            /* Partial middle-page munmap split test */
            memcpy(p + 16, "SPLIT_HEAD_00001", 16);
            memcpy(p + 4096 + 16, "SPLIT_MID_000002", 16);
            memcpy(p + 8192 + 16, "SPLIT_TAIL_00003", 16);
            CHECK(munmap(p + 4096, 4096) == 0, "munmap middle page without msync");
            CHECK(read_all_pread(mfd, check, 16, 4096 + 16) == 0 && memcmp(check, "SPLIT_MID_000002", 16) == 0,
                  "pread sees flushed middle page after partial munmap");

            CHECK(msync(p, 4096, MS_SYNC) == 0, "msync head after middle munmap");
            CHECK(msync(p + 8192, 4096, MS_SYNC) == 0, "msync tail after middle munmap");
            CHECK(read_all_pread(mfd, check, 16, 16) == 0 && memcmp(check, "SPLIT_HEAD_00001", 16) == 0,
                  "pread sees head after split msync");
            CHECK(read_all_pread(mfd, check, 16, 8192 + 16) == 0 && memcmp(check, "SPLIT_TAIL_00003", 16) == 0,
                  "pread sees tail after split msync");

            CHECK(munmap(p, 4096) == 0, "munmap head");
            CHECK(munmap(p + 8192, 4096) == 0, "munmap tail");
        }
        close(mfd);
        printf("[pub_ready] PASS: msync(MS_SYNC) multi-page + partial munmap split + pread coherence\n");
        fflush(stdout);
    }

    /* 2. munmap without msync + EOF writeCap preservation on 256-byte file */
    const char *small_path = "/mnt/mmap_small.bin";
    int sfd = open(small_path, O_RDWR | O_CREAT | O_TRUNC, 0644);
    CHECK(sfd >= 0, "open small_path O_RDWR");
    if (sfd >= 0) {
        uint8_t sbuf[256];
        memset(sbuf, 'S', sizeof(sbuf));
        CHECK(write_all_pwrite(sfd, sbuf, sizeof(sbuf), 0) == 0, "seed small_path 256B");

        uint8_t *sp = (uint8_t *)mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_SHARED, sfd, 0);
        CHECK(sp != MAP_FAILED, "mmap small_path 4096B MAP_SHARED");
        if (sp != MAP_FAILED) {
            memcpy(sp + 16, "MUNMAP_NO_MSYNC!", 16);
            /* Write past EOF inside the mapped page: must NOT extend file size */
            sp[300] = 'X';
            sp[2048] = 'Y';
            CHECK(munmap(sp, 4096) == 0, "munmap small_path without msync");
        }

        struct stat st;
        CHECK(fstat(sfd, &st) == 0 && st.st_size == 256, "small_path size stays 256 after munmap");
        uint8_t scheck[16];
        CHECK(read_all_pread(sfd, scheck, 16, 16) == 0 && memcmp(scheck, "MUNMAP_NO_MSYNC!", 16) == 0,
              "pread sees munmap writeback on small_path");
        close(sfd);
        printf("[pub_ready] PASS: munmap writeback without msync + EOF writeCap preserved (256B)\n");
        fflush(stdout);
    }

    /* 3. Child writes MAP_SHARED and calls _exit(0) without msync/munmap */
    const char *child_path = "/mnt/mmap_child.bin";
    int cfd = open(child_path, O_RDWR | O_CREAT | O_TRUNC, 0644);
    CHECK(cfd >= 0, "open child_path O_RDWR");
    if (cfd >= 0) {
        uint8_t cbuf[8192];
        memset(cbuf, 'C', sizeof(cbuf));
        CHECK(write_all_pwrite(cfd, cbuf, sizeof(cbuf), 0) == 0, "seed child_path");
        close(cfd);

        pid_t pid = fork();
        CHECK(pid >= 0, "fork child");
        if (pid == 0) {
            int f = open(child_path, O_RDWR);
            if (f < 0) _exit(10);
            uint8_t *cp = (uint8_t *)mmap(NULL, 8192, PROT_READ | PROT_WRITE, MAP_SHARED, f, 0);
            if (cp == MAP_FAILED) _exit(11);
            memcpy(cp + 0, "CHILD_EXIT_OK!!0", 16);
            memcpy(cp + 4096, "CHILD_EXIT_PG1!!", 16);
            _exit(0);
        }
        int status = 0;
        CHECK(waitpid(pid, &status, 0) == pid && WIFEXITED(status) && WEXITSTATUS(status) == 0,
              "child exited cleanly");

        cfd = open(child_path, O_RDONLY);
        CHECK(cfd >= 0, "reopen child_path O_RDONLY");
        if (cfd >= 0) {
            uint8_t cc[16];
            CHECK(read_all_pread(cfd, cc, 16, 0) == 0 && memcmp(cc, "CHILD_EXIT_OK!!0", 16) == 0,
                  "parent pread sees child exit writeback page 0");
            CHECK(read_all_pread(cfd, cc, 16, 4096) == 0 && memcmp(cc, "CHILD_EXIT_PG1!!", 16) == 0,
                  "parent pread sees child exit writeback page 1");
            close(cfd);
        }
        printf("[pub_ready] PASS: child _exit(0) MAP_SHARED writeback visible to parent\n");
        fflush(stdout);
    }

    /* 4. Writable MAP_SHARED on O_RDONLY FD must return -EACCES */
    int rfd = open(small_path, O_RDONLY);
    CHECK(rfd >= 0, "open small_path O_RDONLY");
    if (rfd >= 0) {
        errno = 0;
        void *rp = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_SHARED, rfd, 0);
        CHECK(rp == MAP_FAILED && errno == EACCES, "MAP_SHARED PROT_WRITE on O_RDONLY returns EACCES");
        if (rp != MAP_FAILED) munmap(rp, 4096);
        close(rfd);
        printf("[pub_ready] PASS: writable MAP_SHARED on O_RDONLY rejected with EACCES\n");
        fflush(stdout);
    }

    /* Drop marker for boot 2 persistence verification */
    int mk = open("/mnt/pub_boot2_marker", O_WRONLY | O_CREAT | O_TRUNC, 0644);
    CHECK(mk >= 0, "create boot2 marker");
    if (mk >= 0) {
        CHECK(write(mk, "ok\n", 3) == 3, "write boot2 marker");
        close(mk);
    }
    sync();
    if (g_fails == 0) {
        printf("[pub_ready] BOOT1 PASS\n");
        fflush(stdout);
    }
}

static void run_boot2(void) {
    uint8_t check[16];

    int mfd = open("/mnt/mmap_multi.bin", O_RDONLY);
    CHECK(mfd >= 0, "boot2 open mmap_multi.bin");
    if (mfd >= 0) {
        CHECK(read_all_pread(mfd, check, 16, 0) == 0 && memcmp(check, "MSYNC_PAGE0_DATA", 16) == 0,
              "boot2 page 0 msync persisted");
        CHECK(read_all_pread(mfd, check, 16, 16) == 0 && memcmp(check, "SPLIT_HEAD_00001", 16) == 0,
              "boot2 head split persisted");
        CHECK(read_all_pread(mfd, check, 16, 4096) == 0 && memcmp(check, "MSYNC_PAGE1_DATA", 16) == 0,
              "boot2 page 1 msync persisted");
        CHECK(read_all_pread(mfd, check, 16, 4096 + 16) == 0 && memcmp(check, "SPLIT_MID_000002", 16) == 0,
              "boot2 middle munmap split persisted");
        CHECK(read_all_pread(mfd, check, 16, 8192) == 0 && memcmp(check, "MSYNC_PAGE2_DATA", 16) == 0,
              "boot2 page 2 msync persisted");
        CHECK(read_all_pread(mfd, check, 16, 8192 + 16) == 0 && memcmp(check, "SPLIT_TAIL_00003", 16) == 0,
              "boot2 tail split persisted");
        close(mfd);
    }

    int sfd = open("/mnt/mmap_small.bin", O_RDONLY);
    CHECK(sfd >= 0, "boot2 open mmap_small.bin");
    if (sfd >= 0) {
        struct stat st;
        CHECK(fstat(sfd, &st) == 0 && st.st_size == 256, "boot2 small_path size still 256");
        CHECK(read_all_pread(sfd, check, 16, 16) == 0 && memcmp(check, "MUNMAP_NO_MSYNC!", 16) == 0,
              "boot2 small_path munmap persisted");
        close(sfd);
    }

    int cfd = open("/mnt/mmap_child.bin", O_RDONLY);
    CHECK(cfd >= 0, "boot2 open mmap_child.bin");
    if (cfd >= 0) {
        CHECK(read_all_pread(cfd, check, 16, 0) == 0 && memcmp(check, "CHILD_EXIT_OK!!0", 16) == 0,
              "boot2 child_path page 0 persisted");
        CHECK(read_all_pread(cfd, check, 16, 4096) == 0 && memcmp(check, "CHILD_EXIT_PG1!!", 16) == 0,
              "boot2 child_path page 1 persisted");
        close(cfd);
    }

    if (g_fails == 0) {
        printf("[pub_ready] BOOT2 PERSIST PASS\n");
        fflush(stdout);
    }
}

int main(void) {
    struct stat st;
    if (stat("/mnt/pub_boot2_marker", &st) == 0) {
        run_boot2();
    } else {
        run_boot1();
    }
    if (g_fails != 0) {
        printf("[pub_ready] FAILED (%d failures)\n", g_fails);
        fflush(stdout);
        return 1;
    }
    return 0;
}
