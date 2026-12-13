/* userspace/phase20_hw_test.c
 * Gate 25B: PCIe NVMe (/dev/nvme0n1) 4 KiB pwrite64/pread64 + Limine Framebuffer (/proc/fb)
 */
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define NVME_BLOCKS 4
#define BLK_BYTES 4096

static uint8_t pattern_byte(int blk, int off) {
    return (uint8_t)(((blk * 131) + (off * 17) + 0x5a) & 0xff);
}

int main(void) {
    int nvfd = open("/dev/nvme0n1", O_RDWR);
    if (nvfd < 0) {
        printf("[phase20_hw] FAIL: open(/dev/nvme0n1) failed\n");
        return 1;
    }

    struct stat st;
    if (fstat(nvfd, &st) != 0 || st.st_size < NVME_BLOCKS * BLK_BYTES) {
        printf("[phase20_hw] FAIL: fstat(/dev/nvme0n1) size=%ld\n", (long)st.st_size);
        close(nvfd);
        return 1;
    }

    off_t end_off = lseek(nvfd, 0, SEEK_END);
    if (end_off != st.st_size) {
        printf("[phase20_hw] FAIL: lseek(SEEK_END)=%ld != %ld\n", (long)end_off, (long)st.st_size);
        close(nvfd);
        return 1;
    }

    uint8_t *wbuf = NULL;
    uint8_t *rbuf = NULL;
    if (posix_memalign((void **)&wbuf, 4096, NVME_BLOCKS * BLK_BYTES) != 0 ||
        posix_memalign((void **)&rbuf, 4096, NVME_BLOCKS * BLK_BYTES) != 0) {
        printf("[phase20_hw] FAIL: posix_memalign failed\n");
        close(nvfd);
        return 1;
    }

    for (int b = 0; b < NVME_BLOCKS; b++) {
        for (int i = 0; i < BLK_BYTES; i++) {
            wbuf[b * BLK_BYTES + i] = pattern_byte(b, i);
        }
        ssize_t w = pwrite(nvfd, wbuf + b * BLK_BYTES, BLK_BYTES, (off_t)b * BLK_BYTES);
        if (w != BLK_BYTES) {
            printf("[phase20_hw] FAIL: pwrite block %d returned %ld\n", b, (long)w);
            free(wbuf);
            free(rbuf);
            close(nvfd);
            return 1;
        }
    }

    memset(rbuf, 0, NVME_BLOCKS * BLK_BYTES);
    for (int b = 0; b < NVME_BLOCKS; b++) {
        ssize_t r = pread(nvfd, rbuf + b * BLK_BYTES, BLK_BYTES, (off_t)b * BLK_BYTES);
        if (r != BLK_BYTES) {
            printf("[phase20_hw] FAIL: pread block %d returned %ld\n", b, (long)r);
            free(wbuf);
            free(rbuf);
            close(nvfd);
            return 1;
        }
        if (memcmp(wbuf + b * BLK_BYTES, rbuf + b * BLK_BYTES, BLK_BYTES) != 0) {
            printf("[phase20_hw] FAIL: block %d data mismatch\n", b);
            free(wbuf);
            free(rbuf);
            close(nvfd);
            return 1;
        }
    }
    free(wbuf);
    free(rbuf);
    close(nvfd);

    int fbfd = open("/proc/fb", O_RDONLY);
    if (fbfd < 0) {
        printf("[phase20_hw] FAIL: open(/proc/fb) failed\n");
        return 1;
    }
    char fbbuf[256];
    ssize_t fbn = read(fbfd, fbbuf, sizeof(fbbuf) - 1);
    close(fbfd);
    if (fbn <= 0) {
        printf("[phase20_hw] FAIL: read(/proc/fb) returned %ld\n", (long)fbn);
        return 1;
    }
    fbbuf[fbn] = '\0';

    unsigned long width = 0, height = 0, bpp = 0, pitch = 0, chars = 0;
    if (sscanf(fbbuf, "width=%lu height=%lu bpp=%lu pitch=%lu chars=%lu",
               &width, &height, &bpp, &pitch, &chars) != 5) {
        printf("[phase20_hw] FAIL: unexpected /proc/fb format: %s\n", fbbuf);
        return 1;
    }
    if (width < 640 || height < 480 || bpp != 32 || chars == 0) {
        printf("[phase20_hw] FAIL: invalid fb params: %s\n", fbbuf);
        return 1;
    }

    printf("[phase20_hw @ core 0] nvme_4k_blocks=4 nvme_bytes=16384 fb=%lux%lux%lu chars=%lu\n",
           width, height, bpp, chars);
    printf("PHASE20_HW_PASS\n");
    fflush(stdout);
    return 0;
}
