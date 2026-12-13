/* userspace/driver_m1_test.c
 * Gate 26 (Driver M1):
 *   1. Multi-queue MSI-X NVMe (/dev/nvme0n1): 8x4KiB pwrite/pread (even->Q1/Core0, odd->Q2/Core1)
 *   2. Static ACPI + ECAM + PAT + NVMe IRQ verification via /proc/acpi
 *   3. /dev/fb0 ioctl (FBIOGET_VSCREENINFO/FSCREENINFO) + WC mmap + pixel write/readback + munmap
 */
#include <errno.h>
#include <fcntl.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#define FBIOGET_VSCREENINFO 0x4600
#define FBIOGET_FSCREENINFO 0x4602

struct fb_bitfield {
    uint32_t offset;
    uint32_t length;
    uint32_t msb_right;
};

struct fb_var_screeninfo {
    uint32_t xres;
    uint32_t yres;
    uint32_t xres_virtual;
    uint32_t yres_virtual;
    uint32_t xoffset;
    uint32_t yoffset;
    uint32_t bits_per_pixel;
    uint32_t grayscale;
    struct fb_bitfield red;
    struct fb_bitfield green;
    struct fb_bitfield blue;
    struct fb_bitfield transp;
    uint32_t nonstd;
    uint32_t activate;
    uint32_t height;
    uint32_t width;
    uint32_t accel_flags;
    uint32_t pixclock;
    uint32_t left_margin;
    uint32_t right_margin;
    uint32_t upper_margin;
    uint32_t lower_margin;
    uint32_t hsync_len;
    uint32_t vsync_len;
    uint32_t sync;
    uint32_t vmode;
    uint32_t rotate;
    uint32_t colorspace;
    uint32_t reserved[4];
};

struct fb_fix_screeninfo {
    char id[16];
    unsigned long smem_start;
    uint32_t smem_len;
    uint32_t type;
    uint32_t type_aux;
    uint32_t visual;
    uint16_t xpanstep;
    uint16_t ypanstep;
    uint16_t ywrapstep;
    uint32_t line_length;
    unsigned long mmio_start;
    uint32_t mmio_len;
    uint32_t accel;
    uint16_t capabilities;
    uint16_t reserved[2];
};

_Static_assert(sizeof(struct fb_var_screeninfo) == 160, "fb_var_screeninfo size");
_Static_assert(offsetof(struct fb_var_screeninfo, bits_per_pixel) == 24, "bpp offset");
_Static_assert(sizeof(struct fb_fix_screeninfo) == 80, "fb_fix_screeninfo size");
_Static_assert(offsetof(struct fb_fix_screeninfo, smem_len) == 24, "smem_len offset");
_Static_assert(offsetof(struct fb_fix_screeninfo, line_length) == 48, "line_length offset");

#define NVME_BLOCKS 8
#define BLK_BYTES   4096

static uint8_t pattern_byte(int blk, int off) {
    return (uint8_t)(((blk * 97) + (off * 29) + 0x3c) & 0xff);
}

int main(void) {
    /* 1. Multi-queue NVMe read/write exercising both Q1 (even) and Q2 (odd) */
    int nvfd = open("/dev/nvme0n1", O_RDWR);
    if (nvfd < 0) {
        printf("[driver_m1] FAIL: open(/dev/nvme0n1) errno=%d\n", errno);
        return 1;
    }

    struct stat nvst;
    if (fstat(nvfd, &nvst) != 0 || nvst.st_size < NVME_BLOCKS * BLK_BYTES) {
        printf("[driver_m1] FAIL: fstat(/dev/nvme0n1) size=%ld\n", (long)nvst.st_size);
        close(nvfd);
        return 1;
    }

    uint8_t *wbuf = NULL;
    uint8_t *rbuf = NULL;
    if (posix_memalign((void **)&wbuf, 4096, NVME_BLOCKS * BLK_BYTES) != 0 ||
        posix_memalign((void **)&rbuf, 4096, NVME_BLOCKS * BLK_BYTES) != 0) {
        printf("[driver_m1] FAIL: posix_memalign failed\n");
        close(nvfd);
        return 1;
    }

    for (int b = 0; b < NVME_BLOCKS; b++) {
        for (int i = 0; i < BLK_BYTES; i++) {
            wbuf[b * BLK_BYTES + i] = pattern_byte(b, i);
        }
        ssize_t w = pwrite(nvfd, wbuf + b * BLK_BYTES, BLK_BYTES, (off_t)b * BLK_BYTES);
        if (w != BLK_BYTES) {
            printf("[driver_m1] FAIL: pwrite block %d returned %ld (errno=%d)\n", b, (long)w, errno);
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
            printf("[driver_m1] FAIL: pread block %d returned %ld (errno=%d)\n", b, (long)r, errno);
            free(wbuf);
            free(rbuf);
            close(nvfd);
            return 1;
        }
        if (memcmp(wbuf + b * BLK_BYTES, rbuf + b * BLK_BYTES, BLK_BYTES) != 0) {
            printf("[driver_m1] FAIL: NVMe block %d mismatch\n", b);
            free(wbuf);
            free(rbuf);
            close(nvfd);
            return 1;
        }
    }
    free(wbuf);
    free(rbuf);
    close(nvfd);

    /* 2. Read & verify /proc/acpi */
    int acpifd = open("/proc/acpi", O_RDONLY);
    if (acpifd < 0) {
        printf("[driver_m1] FAIL: open(/proc/acpi) errno=%d\n", errno);
        return 1;
    }
    char acpibuf[512];
    ssize_t acpin = read(acpifd, acpibuf, sizeof(acpibuf) - 1);
    close(acpifd);
    if (acpin <= 0) {
        printf("[driver_m1] FAIL: read(/proc/acpi) returned %ld\n", (long)acpin);
        return 1;
    }
    acpibuf[acpin] = '\0';
    printf("[driver_m1 @ core 0] /proc/acpi: %s", acpibuf);

    unsigned long madt = 0, cpus = 0, mcfg = 0, ecam_reads = 0;
    unsigned long dmar = 0, haw = 0, fadt = 0, nvme_queues = 0;
    unsigned long nvme_irqs = 0, nvme_c0 = 0, nvme_c1 = 0;
    unsigned long long lapic = 0, ecam = 0, drhd0 = 0, pm_tmr = 0, pat = 0;

    int parsed = sscanf(
        acpibuf,
        "madt=%lu cpus=%lu lapic=0x%llx mcfg=%lu ecam=0x%llx ecam_reads=%lu "
        "dmar=%lu haw=%lu drhd0=0x%llx fadt=%lu pm_tmr=0x%llx pat=0x%llx "
        "nvme_queues=%lu nvme_irqs=%lu nvme_c0=%lu nvme_c1=%lu",
        &madt, &cpus, &lapic, &mcfg, &ecam, &ecam_reads,
        &dmar, &haw, &drhd0, &fadt, &pm_tmr, &pat,
        &nvme_queues, &nvme_irqs, &nvme_c0, &nvme_c1
    );
    if (parsed != 16) {
        printf("[driver_m1] FAIL: sscanf(/proc/acpi) parsed=%d != 16\n", parsed);
        return 1;
    }
    if (madt != 1 || cpus < 2 || lapic == 0 ||
        mcfg != 1 || ecam == 0 || ecam_reads == 0 ||
        dmar != 1 || haw == 0 || drhd0 == 0 ||
        fadt != 1 || pm_tmr == 0 ||
        strstr(acpibuf, "pat=0x0007010600070106") == NULL ||
        nvme_queues != 2 || nvme_irqs == 0 || nvme_c0 == 0 || nvme_c1 == 0) {
        printf("[driver_m1] FAIL: /proc/acpi invariant check failed\n");
        return 1;
    }

    /* 3. /dev/fb0 ioctl + WC mmap + pixel write/readback + munmap */
    int fbfd = open("/dev/fb0", O_RDWR);
    if (fbfd < 0) {
        printf("[driver_m1] FAIL: open(/dev/fb0) errno=%d\n", errno);
        return 1;
    }

    struct fb_var_screeninfo vinfo;
    struct fb_fix_screeninfo finfo;
    memset(&vinfo, 0, sizeof(vinfo));
    memset(&finfo, 0, sizeof(finfo));

    if (ioctl(fbfd, FBIOGET_VSCREENINFO, &vinfo) != 0) {
        printf("[driver_m1] FAIL: FBIOGET_VSCREENINFO errno=%d\n", errno);
        close(fbfd);
        return 1;
    }
    if (ioctl(fbfd, FBIOGET_FSCREENINFO, &finfo) != 0) {
        printf("[driver_m1] FAIL: FBIOGET_FSCREENINFO errno=%d\n", errno);
        close(fbfd);
        return 1;
    }
    if (vinfo.xres < 640 || vinfo.yres < 480 || vinfo.bits_per_pixel != 32 ||
        finfo.smem_len < vinfo.xres * vinfo.yres * 4 || finfo.line_length < vinfo.xres * 4) {
        printf("[driver_m1] FAIL: invalid fb geometry %ux%ux%u smem=%u pitch=%u\n",
               vinfo.xres, vinfo.yres, vinfo.bits_per_pixel, finfo.smem_len, finfo.line_length);
        close(fbfd);
        return 1;
    }

    for (int iter = 0; iter < 4; iter++) {
        void *map = mmap(NULL, finfo.smem_len, PROT_READ | PROT_WRITE, MAP_SHARED, fbfd, 0);
        if (map == MAP_FAILED) {
            printf("[driver_m1] FAIL: mmap(/dev/fb0) iter=%d errno=%d\n", iter, errno);
            close(fbfd);
            return 1;
        }
        volatile uint32_t *vram = (volatile uint32_t *)map;
        uint32_t stride_px = finfo.line_length / 4;
        uint32_t scanlines[4] = {0, 1, 64, 127};
        for (int s = 0; s < 4; s++) {
            uint32_t y = scanlines[s];
            if (y >= vinfo.yres) continue;
            for (uint32_t x = 0; x < 64 && x < vinfo.xres; x++) {
                uint32_t color = ((x ^ y ^ (uint32_t)iter) & 1U) ? 0x00112233U : 0x00aa55ccU;
                vram[y * stride_px + x] = color;
            }
        }
        __asm__ volatile("" ::: "memory");
        for (int s = 0; s < 4; s++) {
            uint32_t y = scanlines[s];
            if (y >= vinfo.yres) continue;
            for (uint32_t x = 0; x < 64 && x < vinfo.xres; x++) {
                uint32_t expected = ((x ^ y ^ (uint32_t)iter) & 1U) ? 0x00112233U : 0x00aa55ccU;
                uint32_t got = vram[y * stride_px + x];
                if (got != expected) {
                    printf("[driver_m1] FAIL: VRAM readback mismatch at (%u,%u) got=0x%08x expected=0x%08x\n",
                           x, y, got, expected);
                    munmap(map, finfo.smem_len);
                    close(fbfd);
                    return 1;
                }
            }
        }
        if (munmap(map, finfo.smem_len) != 0) {
            printf("[driver_m1] FAIL: munmap(/dev/fb0) iter=%d errno=%d\n", iter, errno);
            close(fbfd);
            return 1;
        }
    }
    close(fbfd);

    printf("[driver_m1 @ core 0] fb=%ux%ux%u pitch=%u smem=%u nvme_blocks=%d nvme_irqs=%lu (c0=%lu, c1=%lu)\n",
           vinfo.xres, vinfo.yres, vinfo.bits_per_pixel, finfo.line_length, finfo.smem_len,
           NVME_BLOCKS, nvme_irqs, nvme_c0, nvme_c1);
    printf("DRIVER_M1_GATE26_PASS\n");
    fflush(stdout);
    return 0;
}
