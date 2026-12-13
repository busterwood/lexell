#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static const char *EXPECTED_README =
    "Hello from host ext2.img! LexellKernel persistent /mnt works.\n";

static const char *FROM_LEXELL_TEXT =
    "Line 1: written by static musl binary inside LexellKernel\n"
    "Line 2: persisted via VirtIO-Blk vq[0] ext2 driver!\n";

static void fail(const char *msg) {
    fprintf(stderr, "[ext2 test] FAIL: %s (errno=%d: %s)\n", msg, errno, strerror(errno));
    exit(1);
}

static int write_all(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t done = 0;
    while (done < len) {
        ssize_t n = write(fd, p + done, len - done);
        if (n <= 0) {
            return -1;
        }
        done += (size_t)n;
    }
    return 0;
}

static ssize_t read_all(int fd, void *buf, size_t cap) {
    uint8_t *p = (uint8_t *)buf;
    size_t done = 0;
    while (done < cap) {
        ssize_t n = read(fd, p + done, cap - done);
        if (n < 0) {
            return -1;
        }
        if (n == 0) {
            break;
        }
        done += (size_t)n;
    }
    return (ssize_t)done;
}

int main(void) {
    printf("[ext2 test @ core 0] starting Gate 10 persistent ext2 verification...\n");

    // 1. List /mnt via opendir + readdir, assert readme.txt is present
    DIR *dir = opendir("/mnt");
    if (!dir) {
        fail("opendir(/mnt)");
    }
    int saw_dot = 0;
    int saw_dotdot = 0;
    int saw_readme = 0;
    struct dirent *de;
    while ((de = readdir(dir)) != NULL) {
        if (strcmp(de->d_name, ".") == 0) saw_dot = 1;
        if (strcmp(de->d_name, "..") == 0) saw_dotdot = 1;
        if (strcmp(de->d_name, "readme.txt") == 0) saw_readme = 1;
    }
    closedir(dir);
    if (!saw_dot || !saw_dotdot || !saw_readme) {
        fprintf(stderr, "dir flags: dot=%d dotdot=%d readme=%d\n", saw_dot, saw_dotdot, saw_readme);
        fail("missing expected entries in /mnt");
    }
    printf("[ext2 test @ core 0] readdir(/mnt) found readme.txt\n");

    // 2. Open and read /mnt/readme.txt, assert exact host-written bytes
    int rfd = open("/mnt/readme.txt", O_RDONLY);
    if (rfd < 0) {
        fail("open(/mnt/readme.txt)");
    }
    struct stat st;
    if (fstat(rfd, &st) != 0) {
        fail("fstat(/mnt/readme.txt)");
    }
    if ((size_t)st.st_size != strlen(EXPECTED_README)) {
        fprintf(stderr, "readme size=%ld expected=%zu\n", (long)st.st_size, strlen(EXPECTED_README));
        fail("readme.txt size mismatch");
    }
    char rbuf[256];
    memset(rbuf, 0, sizeof(rbuf));
    ssize_t rn = read_all(rfd, rbuf, sizeof(rbuf) - 1);
    close(rfd);
    if (rn != (ssize_t)strlen(EXPECTED_README) || strcmp(rbuf, EXPECTED_README) != 0) {
        fail("readme.txt content mismatch");
    }
    printf("[ext2 test @ core 0] read /mnt/readme.txt OK (%zd bytes)\n", rn);

    // 3. Create /mnt/from_lexell.txt via O_CREAT|O_WRONLY|O_TRUNC, write multi-line text, verify readback
    int wfd = open("/mnt/from_lexell.txt", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (wfd < 0) {
        fail("open(/mnt/from_lexell.txt, O_CREAT)");
    }
    size_t fl_len = strlen(FROM_LEXELL_TEXT);
    if (write_all(wfd, FROM_LEXELL_TEXT, fl_len) != 0) {
        fail("write(/mnt/from_lexell.txt)");
    }
    close(wfd);

    rfd = open("/mnt/from_lexell.txt", O_RDONLY);
    if (rfd < 0) {
        fail("re-open(/mnt/from_lexell.txt)");
    }
    memset(rbuf, 0, sizeof(rbuf));
    rn = read_all(rfd, rbuf, sizeof(rbuf) - 1);
    close(rfd);
    if (rn != (ssize_t)fl_len || strcmp(rbuf, FROM_LEXELL_TEXT) != 0) {
        fail("from_lexell.txt readback mismatch");
    }
    printf("[ext2 test @ core 0] wrote & verified /mnt/from_lexell.txt (%zd bytes)\n", rn);

    // 4. Create /mnt/big.bin, write 60 KiB (61440 bytes > 48 KiB direct limit -> i_block[12] indirect!)
    enum { BIG_SIZE = 60 * 1024 };
    uint8_t *big_w = (uint8_t *)malloc(BIG_SIZE);
    uint8_t *big_r = (uint8_t *)malloc(BIG_SIZE);
    if (!big_w || !big_r) {
        fail("malloc 60 KiB");
    }
    for (size_t i = 0; i < BIG_SIZE; i++) {
        big_w[i] = (uint8_t)((i * 131u + (i >> 8)) & 0xffu);
    }

    int bfd = open("/mnt/big.bin", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (bfd < 0) {
        fail("open(/mnt/big.bin, O_CREAT)");
    }
    if (write_all(bfd, big_w, BIG_SIZE) != 0) {
        fail("write(/mnt/big.bin)");
    }
    close(bfd);

    if (stat("/mnt/big.bin", &st) != 0 || st.st_size != BIG_SIZE) {
        fail("stat(/mnt/big.bin) size != 61440");
    }
    bfd = open("/mnt/big.bin", O_RDONLY);
    if (bfd < 0) {
        fail("re-open(/mnt/big.bin)");
    }
    memset(big_r, 0, BIG_SIZE);
    rn = read_all(bfd, big_r, BIG_SIZE);
    close(bfd);
    if (rn != BIG_SIZE) {
        fprintf(stderr, "big.bin read %zd != %d\n", rn, BIG_SIZE);
        fail("big.bin short read");
    }
    for (size_t i = 0; i < BIG_SIZE; i++) {
        if (big_r[i] != big_w[i]) {
            fprintf(stderr, "big.bin mismatch at byte %zu: got=0x%02x expected=0x%02x\n",
                    i, big_r[i], big_w[i]);
            fail("big.bin byte verification failed");
        }
    }
    free(big_w);
    free(big_r);
    printf("[ext2 test @ core 0] wrote & verified /mnt/big.bin (61440 bytes, direct + single-indirect)\n");

    // 5. Create /mnt/temp_del.txt, write data, unlink it, confirm stat returns -1 (ENOENT)
    int tfd = open("/mnt/temp_del.txt", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (tfd < 0) {
        fail("open(/mnt/temp_del.txt)");
    }
    const char *tmp_msg = "temporary data to be unlinked from ext2\n";
    if (write_all(tfd, tmp_msg, strlen(tmp_msg)) != 0) {
        fail("write(/mnt/temp_del.txt)");
    }
    close(tfd);

    if (access("/mnt/temp_del.txt", F_OK) != 0) {
        fail("access(/mnt/temp_del.txt) before unlink");
    }
    if (unlink("/mnt/temp_del.txt") != 0) {
        fail("unlink(/mnt/temp_del.txt)");
    }
    errno = 0;
    if (stat("/mnt/temp_del.txt", &st) == 0 || errno != ENOENT) {
        fail("stat(/mnt/temp_del.txt) after unlink did not fail with ENOENT");
    }
    printf("[ext2 test @ core 0] unlinked /mnt/temp_del.txt -> ENOENT confirmed\n");

    printf("[ext2 test @ core 0] ALL GATE 10 PERSISTENT EXT2 CHECKS PASSED!\n");
    return 0;
}
