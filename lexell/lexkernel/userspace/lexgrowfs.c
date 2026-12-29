/*
 * lexgrowfs: Self-contained offline GPT + ext4 auto-expander for LexOS disks.
 *
 * Safely expands a 3-partition LexOS GPT disk image or block device:
 *   p1: EFI System Partition (FAT32) - untouched
 *   p2: LexOSRoot (ext4)             - expanded to fill new space
 *   p3: LEXCFG (FAT32)               - relocated to end of usable disk
 *
 * Zero external library dependencies. Compiles cleanly with:
 *   musl-gcc -static -O2 -Wall -Wextra lexgrowfs.c -o lexgrowfs
 *   gcc -O2 -Wall -Wextra lexgrowfs.c -o lexgrowfs
 *
 * Usage:
 *   lexgrowfs [--check-only] [--dry-run] <block-device-or-image>
 */

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <unistd.h>

#ifdef __linux__
#ifndef BLKGETSIZE64
#define BLKGETSIZE64 _IOR(0x12, 114, size_t)
#endif
#endif

#define SECTOR_SIZE 512ULL
#define ALIGN_SECTORS 2048ULL /* 1 MiB */
#define COPY_CHUNK_BYTES (1024U * 1024U)

/* ext4 feature flags */
#define EXT4_FEATURE_COMPAT_RESIZE_INODE     0x0010U
#define EXT4_FEATURE_INCOMPAT_64BIT          0x0080U
#define EXT4_FEATURE_INCOMPAT_CSUM_SEED      0x2000U
#define EXT4_FEATURE_RO_COMPAT_SPARSE_SUPER  0x0001U
#define EXT4_FEATURE_RO_COMPAT_HUGE_FILE     0x0008U
#define EXT4_FEATURE_RO_COMPAT_GDT_CSUM      0x0010U
#define EXT4_FEATURE_RO_COMPAT_METADATA_CSUM 0x0400U

#define EXT4_SUPER_MAGIC 0xEF53U
#define EXT2_RESIZE_INO  7U
#define EXT2_DIND_BLOCK  13U

/* ---- Little-endian helpers ---- */

static uint16_t rd_u16(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}

static uint32_t rd_u32(const uint8_t *p) {
    return (uint32_t)p[0] |
           ((uint32_t)p[1] << 8) |
           ((uint32_t)p[2] << 16) |
           ((uint32_t)p[3] << 24);
}

static uint64_t rd_u64(const uint8_t *p) {
    return (uint64_t)rd_u32(p) | ((uint64_t)rd_u32(p + 4) << 32);
}

static void wr_u16(uint8_t *p, uint16_t v) {
    p[0] = (uint8_t)(v & 0xffU);
    p[1] = (uint8_t)((v >> 8) & 0xffU);
}

static void wr_u32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xffU);
    p[1] = (uint8_t)((v >> 8) & 0xffU);
    p[2] = (uint8_t)((v >> 16) & 0xffU);
    p[3] = (uint8_t)((v >> 24) & 0xffU);
}

static void wr_u64(uint8_t *p, uint64_t v) {
    wr_u32(p, (uint32_t)(v & 0xffffffffULL));
    wr_u32(p + 4, (uint32_t)(v >> 32));
}

/* ---- Checksums ---- */

static uint32_t crc32_ieee_tab[256];
static uint32_t crc32c_tab[256];
static int crc_tabs_init = 0;

static void init_crc_tables(void) {
    if (crc_tabs_init) return;
    for (uint32_t i = 0; i < 256; i++) {
        uint32_t c = i;
        for (int j = 0; j < 8; j++) {
            c = (c & 1U) ? ((c >> 1) ^ 0xEDB88320U) : (c >> 1);
        }
        crc32_ieee_tab[i] = c;

        uint32_t cc = i;
        for (int j = 0; j < 8; j++) {
            cc = (cc & 1U) ? ((cc >> 1) ^ 0x82F63B78U) : (cc >> 1);
        }
        crc32c_tab[i] = cc;
    }
    crc_tabs_init = 1;
}

static uint32_t crc32_ieee(const uint8_t *buf, size_t len) {
    init_crc_tables();
    uint32_t c = 0xFFFFFFFFU;
    for (size_t i = 0; i < len; i++) {
        c = (c >> 8) ^ crc32_ieee_tab[(c ^ buf[i]) & 0xFFU];
    }
    return c ^ 0xFFFFFFFFU;
}

/* Raw Castagnoli CRC32C (ext4 convention: init ~0U, NO final inversion). */
static uint32_t crc32c_raw(uint32_t crc, const uint8_t *buf, size_t len) {
    init_crc_tables();
    for (size_t i = 0; i < len; i++) {
        crc = (crc >> 8) ^ crc32c_tab[(crc ^ buf[i]) & 0xFFU];
    }
    return crc;
}

/* CRC16-T10/ext4 fallback for non-metadata_csum ext4 with GDT_CSUM. */
static uint16_t ext4_crc16(uint16_t crc, const uint8_t *buf, size_t len) {
    for (size_t i = 0; i < len; i++) {
        crc ^= buf[i];
        for (int b = 0; b < 8; b++) {
            crc = (crc & 1U) ? (uint16_t)((crc >> 1) ^ 0xA001U) : (uint16_t)(crc >> 1);
        }
    }
    return crc;
}

/* ---- Exact pread/pwrite helpers ---- */

static int pread_all(int fd, void *buf, size_t n, uint64_t off) {
    uint8_t *p = (uint8_t *)buf;
    size_t done = 0;
    while (done < n) {
        ssize_t r = pread(fd, p + done, n - done, (off_t)(off + done));
        if (r < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (r == 0) {
            errno = EIO;
            return -1;
        }
        done += (size_t)r;
    }
    return 0;
}

static int pwrite_all(int fd, const void *buf, size_t n, uint64_t off) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t done = 0;
    while (done < n) {
        ssize_t w = pwrite(fd, p + done, n - done, (off_t)(off + done));
        if (w < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (w == 0) {
            errno = EIO;
            return -1;
        }
        done += (size_t)w;
    }
    return 0;
}

static int get_device_size(int fd, uint64_t *bytes_out) {
    struct stat st;
    if (fstat(fd, &st) < 0) return -1;
#ifdef BLKGETSIZE64
    if (S_ISBLK(st.st_mode)) {
        uint64_t b = 0;
        if (ioctl(fd, BLKGETSIZE64, &b) < 0) return -1;
        *bytes_out = b;
        return 0;
    }
#endif
    if (S_ISREG(st.st_mode)) {
        *bytes_out = (uint64_t)st.st_size;
        return 0;
    }
    errno = EINVAL;
    return -1;
}

static uint64_t align_down(uint64_t val, uint64_t align) {
    return (val / align) * align;
}

static int is_power_of(uint32_t n, uint32_t base) {
    if (n == 0) return 0;
    while (n > 1) {
        if (n % base != 0) return 0;
        n /= base;
    }
    return 1;
}

static int has_backup_super(uint32_t group, int sparse_super) {
    if (group == 0) return 1;
    if (!sparse_super) return 1;
    if (group == 1) return 1;
    return is_power_of(group, 3) || is_power_of(group, 5) || is_power_of(group, 7);
}

static int entry_is_used(const uint8_t *ent) {
    for (int i = 0; i < 16; i++) {
        if (ent[i] != 0) return 1;
    }
    return 0;
}

static void set_bit(uint8_t *bm, uint32_t bit) {
    bm[bit >> 3] |= (uint8_t)(1U << (bit & 7U));
}

static void clear_bit(uint8_t *bm, uint32_t bit) {
    bm[bit >> 3] &= (uint8_t)~(1U << (bit & 7U));
}

/* ---- Partition relocation ---- */

static int relocate_region_up(int fd, uint64_t src_off, uint64_t dst_off, uint64_t size) {
    uint8_t *buf = (uint8_t *)malloc(COPY_CHUNK_BYTES);
    if (!buf) {
        fprintf(stderr, "[lexgrowfs] out of memory allocating copy buffer\n");
        return -1;
    }
    uint64_t remaining = size;
    while (remaining > 0) {
        size_t chunk = (remaining > COPY_CHUNK_BYTES) ? COPY_CHUNK_BYTES : (size_t)remaining;
        uint64_t off = remaining - chunk;
        if (pread_all(fd, buf, chunk, src_off + off) < 0) {
            fprintf(stderr, "[lexgrowfs] read failed during p3 relocation: %s\n", strerror(errno));
            free(buf);
            return -1;
        }
        if (pwrite_all(fd, buf, chunk, dst_off + off) < 0) {
            fprintf(stderr, "[lexgrowfs] write failed during p3 relocation: %s\n", strerror(errno));
            free(buf);
            return -1;
        }
        remaining -= chunk;
    }
    free(buf);
    return 0;
}

/* ---- ext4 group descriptor helpers ---- */

static uint64_t gd_get_blk_bm(const uint8_t *gd, int is64) {
    uint64_t v = rd_u32(gd + 0x00);
    if (is64) v |= ((uint64_t)rd_u32(gd + 0x20) << 32);
    return v;
}

static uint32_t gd_get_free_blocks(const uint8_t *gd, int is64) {
    uint32_t v = rd_u16(gd + 0x0c);
    if (is64) v |= ((uint32_t)rd_u16(gd + 0x2c) << 16);
    return v;
}

static void gd_set_free_blocks(uint8_t *gd, int is64, uint32_t v) {
    wr_u16(gd + 0x0c, (uint16_t)(v & 0xffffU));
    if (is64) wr_u16(gd + 0x2c, (uint16_t)(v >> 16));
}

static void gd_set_free_inodes(uint8_t *gd, int is64, uint32_t v) {
    wr_u16(gd + 0x0e, (uint16_t)(v & 0xffffU));
    if (is64) wr_u16(gd + 0x2e, (uint16_t)(v >> 16));
}

static void gd_set_blk_bm(uint8_t *gd, int is64, uint64_t v) {
    wr_u32(gd + 0x00, (uint32_t)(v & 0xffffffffULL));
    if (is64) wr_u32(gd + 0x20, (uint32_t)(v >> 32));
}

static void gd_set_ino_bm(uint8_t *gd, int is64, uint64_t v) {
    wr_u32(gd + 0x04, (uint32_t)(v & 0xffffffffULL));
    if (is64) wr_u32(gd + 0x24, (uint32_t)(v >> 32));
}

static void gd_set_ino_tbl(uint8_t *gd, int is64, uint64_t v) {
    wr_u32(gd + 0x08, (uint32_t)(v & 0xffffffffULL));
    if (is64) wr_u32(gd + 0x28, (uint32_t)(v >> 32));
}

static void gd_set_bb_csum(uint8_t *gd, int is64, uint32_t csum) {
    wr_u16(gd + 0x18, (uint16_t)(csum & 0xffffU));
    if (is64) wr_u16(gd + 0x38, (uint16_t)(csum >> 16));
}

static void gd_set_ib_csum(uint8_t *gd, int is64, uint32_t csum) {
    wr_u16(gd + 0x1a, (uint16_t)(csum & 0xffffU));
    if (is64) wr_u16(gd + 0x3a, (uint16_t)(csum >> 16));
}

static void gd_compute_csum(uint8_t *gd, uint32_t desc_size, uint32_t group,
                            uint32_t csum_seed, int has_meta_csum, int has_gdt_csum,
                            const uint8_t uuid[16]) {
    wr_u16(gd + 0x1e, 0);
    if (has_meta_csum) {
        uint8_t gbuf[4];
        wr_u32(gbuf, group);
        uint32_t c = crc32c_raw(csum_seed, gbuf, 4);
        c = crc32c_raw(c, gd, desc_size);
        wr_u16(gd + 0x1e, (uint16_t)(c & 0xffffU));
    } else if (has_gdt_csum) {
        uint8_t gbuf[4];
        wr_u32(gbuf, group);
        uint16_t c = ext4_crc16(0xffffU, uuid, 16);
        c = ext4_crc16(c, gbuf, 4);
        c = ext4_crc16(c, gd, 0x1e);
        if (desc_size > 0x20) {
            c = ext4_crc16(c, gd + 0x20, desc_size - 0x20);
        }
        wr_u16(gd + 0x1e, c);
    }
}

static int zero_blocks(int fd, uint64_t p2_off, uint64_t start_blk, uint64_t count,
                       uint32_t block_size, uint8_t *zero_buf, size_t zero_buf_blks) {
    uint64_t rem = count;
    uint64_t blk = start_blk;
    while (rem > 0) {
        size_t take = (rem > zero_buf_blks) ? zero_buf_blks : (size_t)rem;
        if (pwrite_all(fd, zero_buf, take * block_size, p2_off + blk * block_size) < 0) {
            return -1;
        }
        blk += take;
        rem -= take;
    }
    return 0;
}

static int expand_ext4_offline(int fd, uint64_t p2_off, uint64_t new_p2_bytes, int dry_run) {
    uint8_t sb[1024];
    if (pread_all(fd, sb, sizeof(sb), p2_off + 1024ULL) < 0) {
        fprintf(stderr, "[lexgrowfs] failed to read ext4 superblock: %s\n", strerror(errno));
        return -1;
    }
    if (rd_u16(sb + 0x38) != EXT4_SUPER_MAGIC) {
        fprintf(stderr, "[lexgrowfs] p2 is not a valid ext4 filesystem (bad magic)\n");
        return -1;
    }

    uint32_t log_bs = rd_u32(sb + 0x18);
    if (log_bs > 6) {
        fprintf(stderr, "[lexgrowfs] unsupported ext4 block size shift %u\n", log_bs);
        return -1;
    }
    uint32_t block_size = 1024U << log_bs;
    uint32_t first_data_block = rd_u32(sb + 0x14);
    uint32_t bpg = rd_u32(sb + 0x20);
    uint32_t ipg = rd_u32(sb + 0x28);
    uint32_t f_compat = rd_u32(sb + 0x5c);
    uint32_t f_incompat = rd_u32(sb + 0x60);
    uint32_t f_ro_compat = rd_u32(sb + 0x64);
    uint16_t rev_level_major = (uint16_t)rd_u32(sb + 0x4c);
    uint16_t inode_size = (rev_level_major >= 1) ? rd_u16(sb + 0x58) : 128;
    uint16_t res_gdt_blocks = rd_u16(sb + 0xce);
    uint16_t raw_desc_size = rd_u16(sb + 0xfe);

    int has_64bit = (f_incompat & EXT4_FEATURE_INCOMPAT_64BIT) != 0;
    int has_csum_seed = (f_incompat & EXT4_FEATURE_INCOMPAT_CSUM_SEED) != 0;
    int has_sparse_super = (f_ro_compat & EXT4_FEATURE_RO_COMPAT_SPARSE_SUPER) != 0;
    int has_meta_csum = (f_ro_compat & EXT4_FEATURE_RO_COMPAT_METADATA_CSUM) != 0;
    int has_gdt_csum = (f_ro_compat & EXT4_FEATURE_RO_COMPAT_GDT_CSUM) != 0;
    int has_resize_inode = (f_compat & EXT4_FEATURE_COMPAT_RESIZE_INODE) != 0;
    int has_huge_file = (f_ro_compat & EXT4_FEATURE_RO_COMPAT_HUGE_FILE) != 0;

    uint32_t desc_size = (has_64bit && raw_desc_size >= 64) ? raw_desc_size : 32U;
    if (bpg == 0 || ipg == 0 || block_size < 1024 || desc_size < 32 || (block_size % desc_size) != 0) {
        fprintf(stderr, "[lexgrowfs] invalid ext4 geometry\n");
        return -1;
    }

    uint8_t uuid[16];
    memcpy(uuid, sb + 0x68, 16);
    uint32_t csum_seed = has_csum_seed ? rd_u32(sb + 0x270) : crc32c_raw(0xFFFFFFFFU, uuid, 16);

    uint64_t old_blocks = rd_u32(sb + 0x04);
    uint64_t total_free_blocks = rd_u32(sb + 0x0c);
    if (has_64bit) {
        old_blocks |= ((uint64_t)rd_u32(sb + 0x150) << 32);
        total_free_blocks |= ((uint64_t)rd_u32(sb + 0x158) << 32);
    }
    uint64_t total_inodes = rd_u32(sb + 0x00);
    uint64_t total_free_inodes = rd_u32(sb + 0x10);

    uint64_t target_blocks = new_p2_bytes / block_size;
    if (target_blocks <= old_blocks) {
        printf("[lexgrowfs] ext4 already fills partition (%llu blocks)\n",
               (unsigned long long)old_blocks);
        return 0;
    }

    uint32_t old_groups = (uint32_t)((old_blocks - first_data_block + bpg - 1) / bpg);
    uint32_t desc_per_block = block_size / desc_size;
    uint32_t old_desc_blocks = (old_groups + desc_per_block - 1) / desc_per_block;
    uint32_t max_groups_in_gdt = old_desc_blocks * desc_per_block;
    uint64_t max_blocks_in_gdt = (uint64_t)first_data_block + (uint64_t)max_groups_in_gdt * bpg;

    uint64_t new_blocks = target_blocks;
    if (new_blocks > max_blocks_in_gdt) {
        fprintf(stderr,
                "[lexgrowfs] note: capping ext4 growth at GDT capacity %llu blocks (%llu MiB)\n",
                (unsigned long long)max_blocks_in_gdt,
                (unsigned long long)((max_blocks_in_gdt * block_size) / (1024ULL * 1024ULL)));
        new_blocks = max_blocks_in_gdt;
    }

    uint64_t it_blocks = ((uint64_t)ipg * inode_size + block_size - 1) / block_size;
    uint32_t new_groups = (uint32_t)((new_blocks - first_data_block + bpg - 1) / bpg);

    /* Ensure the final group has enough space for its own metadata + at least 16 free blocks. */
    if (new_groups > old_groups) {
        uint32_t lg = new_groups - 1;
        uint64_t lg_start = (uint64_t)first_data_block + (uint64_t)lg * bpg;
        uint64_t lg_blocks = new_blocks - lg_start;
        uint64_t lg_meta = (has_backup_super(lg, has_sparse_super)
                                ? (1ULL + old_desc_blocks + res_gdt_blocks)
                                : 0ULL) +
                           2ULL + it_blocks;
        if (lg_blocks < lg_meta + 16ULL) {
            new_blocks = lg_start;
            new_groups--;
        }
    }

    if (new_blocks <= old_blocks) {
        printf("[lexgrowfs] ext4 already at maximum safe size (%llu blocks)\n",
               (unsigned long long)old_blocks);
        return 0;
    }

    printf("[lexgrowfs] ext4 plan: %llu -> %llu blocks (%u -> %u groups, block_size=%u, desc_size=%u, meta_csum=%d)\n",
           (unsigned long long)old_blocks, (unsigned long long)new_blocks,
           old_groups, new_groups, block_size, desc_size, has_meta_csum);
    if (dry_run) return 0;

    uint32_t gdt_bytes = old_desc_blocks * block_size;
    uint8_t *gdt = (uint8_t *)calloc(1, gdt_bytes);
    uint8_t *bb = (uint8_t *)malloc(block_size);
    uint8_t *ib = (uint8_t *)malloc(block_size);
    size_t zero_buf_blks = 256; /* 1 MiB for 4 KiB blocks */
    uint8_t *zero_buf = (uint8_t *)calloc(zero_buf_blks, block_size);
    uint32_t max_new_backups = new_groups;
    uint64_t *new_backup_res_starts = (uint64_t *)calloc(max_new_backups, sizeof(uint64_t));
    uint32_t new_backup_count = 0;

    if (!gdt || !bb || !ib || !zero_buf || !new_backup_res_starts) {
        fprintf(stderr, "[lexgrowfs] out of memory\n");
        free(gdt); free(bb); free(ib); free(zero_buf); free(new_backup_res_starts);
        return -1;
    }

    uint64_t gdt_off = p2_off + (uint64_t)(first_data_block + 1U) * block_size;
    if (pread_all(fd, gdt, gdt_bytes, gdt_off) < 0) {
        fprintf(stderr, "[lexgrowfs] failed to read primary GDT: %s\n", strerror(errno));
        free(gdt); free(bb); free(ib); free(zero_buf); free(new_backup_res_starts);
        return -1;
    }

    /* 1. If the previous last group was partial, free its newly covered blocks. */
    uint32_t last_old_g = old_groups - 1;
    uint64_t last_old_start = (uint64_t)first_data_block + (uint64_t)last_old_g * bpg;
    uint64_t last_old_cap = last_old_start + bpg;
    uint64_t last_new_end = (new_blocks < last_old_cap) ? new_blocks : last_old_cap;
    if (last_new_end > old_blocks) {
        uint8_t *gd = gdt + (size_t)last_old_g * desc_size;
        uint64_t bb_blk = gd_get_blk_bm(gd, has_64bit);
        if (pread_all(fd, bb, block_size, p2_off + bb_blk * block_size) < 0) {
            fprintf(stderr, "[lexgrowfs] failed to read block bitmap for group %u: %s\n",
                    last_old_g, strerror(errno));
            free(gdt); free(bb); free(ib); free(zero_buf); free(new_backup_res_starts);
            return -1;
        }
        uint32_t b_from = (uint32_t)(old_blocks - last_old_start);
        uint32_t b_to = (uint32_t)(last_new_end - last_old_start);
        for (uint32_t bit = b_from; bit < b_to; bit++) {
            clear_bit(bb, bit);
        }
        uint32_t added = b_to - b_from;
        if (has_meta_csum) {
            uint32_t bb_csum = crc32c_raw(csum_seed, bb, bpg / 8);
            gd_set_bb_csum(gd, has_64bit, bb_csum);
        }
        gd_set_free_blocks(gd, has_64bit, gd_get_free_blocks(gd, has_64bit) + added);
        gd_compute_csum(gd, desc_size, last_old_g, csum_seed, has_meta_csum, has_gdt_csum, uuid);
        if (pwrite_all(fd, bb, block_size, p2_off + bb_blk * block_size) < 0) {
            fprintf(stderr, "[lexgrowfs] failed to write block bitmap for group %u: %s\n",
                    last_old_g, strerror(errno));
            free(gdt); free(bb); free(ib); free(zero_buf); free(new_backup_res_starts);
            return -1;
        }
        total_free_blocks += added;
    }

    /* 2. Initialize each newly added block group (self-contained metadata layout). */
    for (uint32_t g = old_groups; g < new_groups; g++) {
        uint64_t g_start = (uint64_t)first_data_block + (uint64_t)g * bpg;
        uint64_t g_end = (g_start + bpg < new_blocks) ? (g_start + bpg) : new_blocks;
        uint32_t g_blocks = (uint32_t)(g_end - g_start);
        int bkp = has_backup_super(g, has_sparse_super);

        uint64_t cur = g_start;
        if (bkp) {
            cur += 1ULL; /* backup superblock */
            cur += old_desc_blocks; /* backup GDT */
            uint64_t res_start = cur;
            if (res_gdt_blocks > 0) {
                if (zero_blocks(fd, p2_off, res_start, res_gdt_blocks, block_size,
                                zero_buf, zero_buf_blks) < 0) {
                    fprintf(stderr, "[lexgrowfs] failed zeroing reserved GDT in group %u: %s\n",
                            g, strerror(errno));
                    free(gdt); free(bb); free(ib); free(zero_buf); free(new_backup_res_starts);
                    return -1;
                }
                new_backup_res_starts[new_backup_count++] = res_start;
            }
            cur += res_gdt_blocks;
        }

        uint64_t bb_blk = cur++;
        uint64_t ib_blk = cur++;
        uint64_t it_blk = cur;
        cur += it_blocks;
        uint32_t meta_blocks = (uint32_t)(cur - g_start);

        if (zero_blocks(fd, p2_off, it_blk, it_blocks, block_size, zero_buf, zero_buf_blks) < 0) {
            fprintf(stderr, "[lexgrowfs] failed zeroing inode table in group %u: %s\n",
                    g, strerror(errno));
            free(gdt); free(bb); free(ib); free(zero_buf); free(new_backup_res_starts);
            return -1;
        }

        memset(bb, 0, block_size);
        for (uint32_t bit = 0; bit < meta_blocks; bit++) set_bit(bb, bit);
        for (uint32_t bit = g_blocks; bit < block_size * 8U; bit++) set_bit(bb, bit);

        memset(ib, 0, block_size);
        for (uint32_t bit = ipg; bit < block_size * 8U; bit++) set_bit(ib, bit);

        if (pwrite_all(fd, bb, block_size, p2_off + bb_blk * block_size) < 0 ||
            pwrite_all(fd, ib, block_size, p2_off + ib_blk * block_size) < 0) {
            fprintf(stderr, "[lexgrowfs] failed writing bitmaps for group %u: %s\n",
                    g, strerror(errno));
            free(gdt); free(bb); free(ib); free(zero_buf); free(new_backup_res_starts);
            return -1;
        }

        uint8_t *gd = gdt + (size_t)g * desc_size;
        memset(gd, 0, desc_size);
        gd_set_blk_bm(gd, has_64bit, bb_blk);
        gd_set_ino_bm(gd, has_64bit, ib_blk);
        gd_set_ino_tbl(gd, has_64bit, it_blk);
        uint32_t free_in_g = g_blocks - meta_blocks;
        gd_set_free_blocks(gd, has_64bit, free_in_g);
        gd_set_free_inodes(gd, has_64bit, ipg);
        if (has_meta_csum) {
            gd_set_bb_csum(gd, has_64bit, crc32c_raw(csum_seed, bb, bpg / 8));
            gd_set_ib_csum(gd, has_64bit, crc32c_raw(csum_seed, ib, ipg / 8));
        }
        gd_compute_csum(gd, desc_size, g, csum_seed, has_meta_csum, has_gdt_csum, uuid);

        total_free_blocks += free_in_g;
        total_inodes += ipg;
        total_free_inodes += ipg;
    }

    /* 3. Register new backup groups' reserved GDT blocks in resize_inode (inode 7). */
    if (new_backup_count > 0 && has_resize_inode && res_gdt_blocks > 0) {
        uint32_t prev_backups = 0;
        for (uint32_t g = 1; g < old_groups; g++) {
            if (has_backup_super(g, has_sparse_super)) prev_backups++;
        }
        uint64_t g0_it = (uint64_t)rd_u32(gdt + 0x08);
        if (has_64bit) g0_it |= ((uint64_t)rd_u32(gdt + 0x28) << 32);
        uint64_t ino7_off = p2_off + g0_it * block_size + (uint64_t)(EXT2_RESIZE_INO - 1U) * inode_size;
        uint8_t *ino7 = (uint8_t *)malloc(inode_size);
        uint8_t *dind_buf = (uint8_t *)malloc(block_size);
        uint8_t *ind_buf = (uint8_t *)malloc(block_size);
        if (!ino7 || !dind_buf || !ind_buf) {
            fprintf(stderr, "[lexgrowfs] out of memory updating resize_inode\n");
            free(ino7); free(dind_buf); free(ind_buf);
            free(gdt); free(bb); free(ib); free(zero_buf); free(new_backup_res_starts);
            return -1;
        }
        if (pread_all(fd, ino7, inode_size, ino7_off) < 0) {
            fprintf(stderr, "[lexgrowfs] failed to read resize_inode: %s\n", strerror(errno));
            free(ino7); free(dind_buf); free(ind_buf);
            free(gdt); free(bb); free(ib); free(zero_buf); free(new_backup_res_starts);
            return -1;
        }
        uint32_t dind_blk = rd_u32(ino7 + 0x28 + EXT2_DIND_BLOCK * 4U);
        if (dind_blk != 0 && pread_all(fd, dind_buf, block_size, p2_off + (uint64_t)dind_blk * block_size) == 0) {
            uint32_t ptrs = block_size / 4U;
            uint32_t added_refs = 0;
            for (uint32_t r = 0; r < res_gdt_blocks; r++) {
                uint32_t dind_idx = (first_data_block + old_desc_blocks + r) % ptrs;
                uint32_t ind_blk = rd_u32(dind_buf + dind_idx * 4U);
                if (ind_blk == 0) continue;
                if (pread_all(fd, ind_buf, block_size, p2_off + (uint64_t)ind_blk * block_size) < 0) {
                    fprintf(stderr, "[lexgrowfs] failed to read resize_inode IND block %u\n", ind_blk);
                    free(ino7); free(dind_buf); free(ind_buf);
                    free(gdt); free(bb); free(ib); free(zero_buf); free(new_backup_res_starts);
                    return -1;
                }
                for (uint32_t k = 0; k < new_backup_count; k++) {
                    uint32_t slot = prev_backups + k;
                    if (slot < ptrs) {
                        wr_u32(ind_buf + slot * 4U, (uint32_t)(new_backup_res_starts[k] + r));
                        added_refs++;
                    }
                }
                if (pwrite_all(fd, ind_buf, block_size, p2_off + (uint64_t)ind_blk * block_size) < 0) {
                    fprintf(stderr, "[lexgrowfs] failed to write resize_inode IND block %u\n", ind_blk);
                    free(ino7); free(dind_buf); free(ind_buf);
                    free(gdt); free(bb); free(ib); free(zero_buf); free(new_backup_res_starts);
                    return -1;
                }
            }
            if (added_refs > 0) {
                uint32_t i_flags = rd_u32(ino7 + 0x20);
                uint64_t i_blocks = rd_u32(ino7 + 0x1c);
                if (has_huge_file) {
                    i_blocks |= ((uint64_t)rd_u16(ino7 + 0x74) << 32);
                }
                uint64_t delta_blocks = (i_flags & 0x40000U)
                                            ? (uint64_t)added_refs
                                            : (uint64_t)added_refs * (block_size / 512U);
                i_blocks += delta_blocks;
                wr_u32(ino7 + 0x1c, (uint32_t)(i_blocks & 0xffffffffULL));
                if (has_huge_file) {
                    wr_u16(ino7 + 0x74, (uint16_t)(i_blocks >> 32));
                }
                if (has_meta_csum) {
                    wr_u16(ino7 + 0x7c, 0);
                    if (inode_size > 128 && rd_u16(ino7 + 0x80) >= 6) {
                        wr_u16(ino7 + 0x82, 0);
                    }
                    uint8_t idbuf[8];
                    wr_u32(idbuf, EXT2_RESIZE_INO);
                    wr_u32(idbuf + 4, rd_u32(ino7 + 0x64)); /* i_generation */
                    uint32_t c = crc32c_raw(csum_seed, idbuf, 8);
                    c = crc32c_raw(c, ino7, inode_size);
                    wr_u16(ino7 + 0x7c, (uint16_t)(c & 0xffffU));
                    if (inode_size > 128 && rd_u16(ino7 + 0x80) >= 6) {
                        wr_u16(ino7 + 0x82, (uint16_t)(c >> 16));
                    }
                }
                if (pwrite_all(fd, ino7, inode_size, ino7_off) < 0) {
                    fprintf(stderr, "[lexgrowfs] failed to write resize_inode: %s\n", strerror(errno));
                    free(ino7); free(dind_buf); free(ind_buf);
                    free(gdt); free(bb); free(ib); free(zero_buf); free(new_backup_res_starts);
                    return -1;
                }
            }
        }
        free(ino7); free(dind_buf); free(ind_buf);
    }

    /* 4. Update primary superblock and GDT. */
    uint64_t r_blocks = new_blocks / 20ULL; /* standard 5% reserve */
    wr_u32(sb + 0x00, (uint32_t)total_inodes);
    wr_u32(sb + 0x04, (uint32_t)(new_blocks & 0xffffffffULL));
    wr_u32(sb + 0x08, (uint32_t)(r_blocks & 0xffffffffULL));
    wr_u32(sb + 0x0c, (uint32_t)(total_free_blocks & 0xffffffffULL));
    wr_u32(sb + 0x10, (uint32_t)total_free_inodes);
    if (has_64bit) {
        wr_u32(sb + 0x150, (uint32_t)(new_blocks >> 32));
        wr_u32(sb + 0x154, (uint32_t)(r_blocks >> 32));
        wr_u32(sb + 0x158, (uint32_t)(total_free_blocks >> 32));
    }
    wr_u16(sb + 0x5a, 0); /* s_block_group_nr = 0 for primary */
    if (has_meta_csum) {
        wr_u32(sb + 0x3fc, crc32c_raw(0xFFFFFFFFU, sb, 0x3fc));
    }

    if (pwrite_all(fd, gdt, gdt_bytes, gdt_off) < 0 ||
        pwrite_all(fd, sb, sizeof(sb), p2_off + 1024ULL) < 0) {
        fprintf(stderr, "[lexgrowfs] failed to write primary ext4 superblock/GDT: %s\n", strerror(errno));
        free(gdt); free(bb); free(ib); free(zero_buf); free(new_backup_res_starts);
        return -1;
    }

    /* 5. Update all backup superblocks & GDT copies. */
    uint8_t sb_bkp[1024];
    for (uint32_t g = 1; g < new_groups; g++) {
        if (!has_backup_super(g, has_sparse_super)) continue;
        uint64_t g_start = (uint64_t)first_data_block + (uint64_t)g * bpg;
        memcpy(sb_bkp, sb, sizeof(sb_bkp));
        wr_u16(sb_bkp + 0x5a, (uint16_t)g);
        if (has_meta_csum) {
            wr_u32(sb_bkp + 0x3fc, crc32c_raw(0xFFFFFFFFU, sb_bkp, 0x3fc));
        }
        if (pwrite_all(fd, sb_bkp, sizeof(sb_bkp), p2_off + g_start * block_size) < 0 ||
            pwrite_all(fd, gdt, gdt_bytes, p2_off + (g_start + 1ULL) * block_size) < 0) {
            fprintf(stderr, "[lexgrowfs] failed to write backup superblock/GDT for group %u: %s\n",
                    g, strerror(errno));
            free(gdt); free(bb); free(ib); free(zero_buf); free(new_backup_res_starts);
            return -1;
        }
    }

    free(gdt);
    free(bb);
    free(ib);
    free(zero_buf);
    free(new_backup_res_starts);

    if (fsync(fd) < 0) {
        fprintf(stderr, "[lexgrowfs] fsync failed after ext4 expansion: %s\n", strerror(errno));
        return -1;
    }
    printf("[lexgrowfs] ext4 expanded: blocks=%llu free_blocks=%llu inodes=%llu\n",
           (unsigned long long)new_blocks,
           (unsigned long long)total_free_blocks,
           (unsigned long long)total_inodes);
    return 0;
}

static void usage(void) {
    printf("Usage: lexgrowfs [--check-only] [--dry-run] <block-device-or-image>\n");
    printf("\nSafely expands a 3-partition LexOS GPT disk (ESP, LexOSRoot ext4, LEXCFG)\n");
    printf("by relocating LEXCFG to the end of the disk, rewriting primary+backup GPT,\n");
    printf("and expanding the offline ext4 filesystem inside LexOSRoot.\n");
}

int main(int argc, char **argv) {
    int check_only = 0;
    int dry_run = 0;
    const char *path = NULL;

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--help") == 0 || strcmp(argv[i], "-h") == 0) {
            usage();
            return 0;
        } else if (strcmp(argv[i], "--check-only") == 0) {
            check_only = 1;
        } else if (strcmp(argv[i], "--dry-run") == 0) {
            dry_run = 1;
        } else if (argv[i][0] == '-') {
            fprintf(stderr, "[lexgrowfs] unknown option: %s\n", argv[i]);
            return 2;
        } else if (!path) {
            path = argv[i];
        } else {
            fprintf(stderr, "[lexgrowfs] unexpected extra argument: %s\n", argv[i]);
            return 2;
        }
    }

    if (!path) {
        usage();
        return 2;
    }

    int flags = (check_only || dry_run) ? O_RDONLY : O_RDWR;
    int fd = open(path, flags);
    if (fd < 0) {
        fprintf(stderr, "[lexgrowfs] failed to open %s: %s\n", path, strerror(errno));
        return 1;
    }

    uint64_t dev_bytes = 0;
    if (get_device_size(fd, &dev_bytes) < 0) {
        fprintf(stderr, "[lexgrowfs] failed to determine size of %s: %s\n", path, strerror(errno));
        close(fd);
        return 1;
    }
    uint64_t total_lbas = dev_bytes / SECTOR_SIZE;
    if (total_lbas < 100) {
        fprintf(stderr, "[lexgrowfs] disk too small (%llu sectors)\n", (unsigned long long)total_lbas);
        close(fd);
        return 1;
    }

    uint8_t pri_hdr[512];
    if (pread_all(fd, pri_hdr, sizeof(pri_hdr), SECTOR_SIZE) < 0) {
        fprintf(stderr, "[lexgrowfs] failed to read primary GPT header: %s\n", strerror(errno));
        close(fd);
        return 1;
    }
    if (memcmp(pri_hdr, "EFI PART", 8) != 0) {
        fprintf(stderr, "[lexgrowfs] missing primary GPT 'EFI PART' signature\n");
        close(fd);
        return 1;
    }
    uint32_t hdr_size = rd_u32(pri_hdr + 12);
    if (hdr_size < 92 || hdr_size > 512) {
        fprintf(stderr, "[lexgrowfs] invalid GPT header size %u\n", hdr_size);
        close(fd);
        return 1;
    }
    uint32_t saved_hdr_crc = rd_u32(pri_hdr + 16);
    wr_u32(pri_hdr + 16, 0);
    uint32_t calc_hdr_crc = crc32_ieee(pri_hdr, hdr_size);
    wr_u32(pri_hdr + 16, saved_hdr_crc);
    if (calc_hdr_crc != saved_hdr_crc) {
        fprintf(stderr, "[lexgrowfs] primary GPT header CRC32 mismatch\n");
        close(fd);
        return 1;
    }

    uint64_t part_lba = rd_u64(pri_hdr + 72);
    uint32_t num_entries = rd_u32(pri_hdr + 80);
    uint32_t ent_size = rd_u32(pri_hdr + 84);
    uint32_t saved_arr_crc = rd_u32(pri_hdr + 88);
    if (num_entries < 3 || ent_size < 128 || ent_size > 4096 || num_entries > 4096) {
        fprintf(stderr, "[lexgrowfs] invalid GPT partition table geometry\n");
        close(fd);
        return 1;
    }
    size_t arr_bytes = (size_t)num_entries * ent_size;
    size_t arr_sectors = (arr_bytes + 511U) / 512U;
    size_t arr_pad_bytes = arr_sectors * 512U;
    uint8_t *arr = (uint8_t *)calloc(1, arr_pad_bytes);
    if (!arr) {
        fprintf(stderr, "[lexgrowfs] out of memory\n");
        close(fd);
        return 1;
    }
    if (pread_all(fd, arr, arr_bytes, part_lba * SECTOR_SIZE) < 0) {
        fprintf(stderr, "[lexgrowfs] failed to read GPT partition array: %s\n", strerror(errno));
        free(arr);
        close(fd);
        return 1;
    }
    if (crc32_ieee(arr, arr_bytes) != saved_arr_crc) {
        fprintf(stderr, "[lexgrowfs] primary GPT partition array CRC32 mismatch\n");
        free(arr);
        close(fd);
        return 1;
    }

    uint8_t *p1 = arr + 0 * ent_size;
    uint8_t *p2 = arr + 1 * ent_size;
    uint8_t *p3 = arr + 2 * ent_size;
    if (!entry_is_used(p1) || !entry_is_used(p2) || !entry_is_used(p3)) {
        fprintf(stderr, "[lexgrowfs] expected 3 active GPT partitions (ESP, LexOSRoot, LEXCFG)\n");
        free(arr);
        close(fd);
        return 1;
    }
    uint64_t p1_last = rd_u64(p1 + 40);
    uint64_t p2_first = rd_u64(p2 + 32);
    uint64_t p2_last = rd_u64(p2 + 40);
    uint64_t p3_first = rd_u64(p3 + 32);
    uint64_t p3_last = rd_u64(p3 + 40);
    if (!(p1_last < p2_first && p2_first <= p2_last && p2_last < p3_first && p3_first <= p3_last)) {
        fprintf(stderr, "[lexgrowfs] unexpected GPT partition ordering\n");
        free(arr);
        close(fd);
        return 1;
    }

    uint64_t backup_hdr_lba = total_lbas - 1ULL;
    uint64_t backup_arr_lba = backup_hdr_lba - arr_sectors;
    uint64_t usable_last_lba = backup_arr_lba - 1ULL;

    if (usable_last_lba <= p3_last + ALIGN_SECTORS) {
        printf("[lexgrowfs] already expanded (usable_last_lba=%llu, p3_last=%llu)\n",
               (unsigned long long)usable_last_lba, (unsigned long long)p3_last);
        free(arr);
        close(fd);
        return 0;
    }

    uint64_t p3_sectors = p3_last - p3_first + 1ULL;
    uint64_t new_p3_first = align_down(usable_last_lba - p3_sectors + 1ULL, ALIGN_SECTORS);
    uint64_t new_p3_last = new_p3_first + p3_sectors - 1ULL;
    uint64_t new_p2_last = new_p3_first - 1ULL;
    uint64_t new_p2_sectors = new_p2_last - p2_first + 1ULL;

    if (new_p3_first <= p3_first || new_p2_last <= p2_last || new_p3_last > usable_last_lba) {
        printf("[lexgrowfs] already expanded (aligned p3 unchanged)\n");
        free(arr);
        close(fd);
        return 0;
    }

    printf("[lexgrowfs] GPT plan: p2 [%llu..%llu] -> [%llu..%llu] (%llu MiB), "
           "p3 [%llu..%llu] -> [%llu..%llu] (%llu MiB)\n",
           (unsigned long long)p2_first, (unsigned long long)p2_last,
           (unsigned long long)p2_first, (unsigned long long)new_p2_last,
           (unsigned long long)((new_p2_sectors * SECTOR_SIZE) / (1024ULL * 1024ULL)),
           (unsigned long long)p3_first, (unsigned long long)p3_last,
           (unsigned long long)new_p3_first, (unsigned long long)new_p3_last,
           (unsigned long long)((p3_sectors * SECTOR_SIZE) / (1024ULL * 1024ULL)));

    if (check_only) {
        free(arr);
        close(fd);
        return 0;
    }

    if (dry_run) {
        int rc = expand_ext4_offline(fd, p2_first * SECTOR_SIZE, new_p2_sectors * SECTOR_SIZE, 1);
        free(arr);
        close(fd);
        return (rc == 0) ? 0 : 1;
    }

    /* Step 1: Relocate Partition 3 (LEXCFG) to end of disk & fsync before mutating GPT. */
    if (relocate_region_up(fd, p3_first * SECTOR_SIZE, new_p3_first * SECTOR_SIZE,
                           p3_sectors * SECTOR_SIZE) < 0) {
        free(arr);
        close(fd);
        return 1;
    }
    if (fsync(fd) < 0) {
        fprintf(stderr, "[lexgrowfs] fsync after p3 relocation failed: %s\n", strerror(errno));
        free(arr);
        close(fd);
        return 1;
    }

    /* Step 2: Update partition entries and write backup then primary GPT headers/arrays. */
    wr_u64(p2 + 40, new_p2_last);
    wr_u64(p3 + 32, new_p3_first);
    wr_u64(p3 + 40, new_p3_last);
    uint32_t new_arr_crc = crc32_ieee(arr, arr_bytes);

    wr_u64(pri_hdr + 32, backup_hdr_lba);
    wr_u64(pri_hdr + 48, usable_last_lba);
    wr_u32(pri_hdr + 88, new_arr_crc);
    wr_u32(pri_hdr + 16, 0);
    wr_u32(pri_hdr + 16, crc32_ieee(pri_hdr, hdr_size));

    uint8_t bkp_hdr[512];
    memcpy(bkp_hdr, pri_hdr, sizeof(bkp_hdr));
    wr_u64(bkp_hdr + 24, backup_hdr_lba); /* current_lba */
    wr_u64(bkp_hdr + 32, 1ULL);           /* alternate_lba */
    wr_u64(bkp_hdr + 72, backup_arr_lba); /* part_entry_lba */
    wr_u32(bkp_hdr + 16, 0);
    wr_u32(bkp_hdr + 16, crc32_ieee(bkp_hdr, hdr_size));

    if (pwrite_all(fd, arr, arr_pad_bytes, backup_arr_lba * SECTOR_SIZE) < 0 ||
        pwrite_all(fd, bkp_hdr, sizeof(bkp_hdr), backup_hdr_lba * SECTOR_SIZE) < 0 ||
        fsync(fd) < 0) {
        fprintf(stderr, "[lexgrowfs] failed writing backup GPT: %s\n", strerror(errno));
        free(arr);
        close(fd);
        return 1;
    }

    if (pwrite_all(fd, arr, arr_pad_bytes, part_lba * SECTOR_SIZE) < 0 ||
        pwrite_all(fd, pri_hdr, sizeof(pri_hdr), SECTOR_SIZE) < 0 ||
        fsync(fd) < 0) {
        fprintf(stderr, "[lexgrowfs] failed writing primary GPT: %s\n", strerror(errno));
        free(arr);
        close(fd);
        return 1;
    }

    /* Update protective MBR (LBA 0) size_in_lba so sfdisk reports zero PMBR mismatch. */
    uint8_t mbr[512];
    if (pread_all(fd, mbr, sizeof(mbr), 0) == 0 &&
        mbr[510] == 0x55U && mbr[511] == 0xAAU && mbr[446 + 4] == 0xEEU) {
        uint64_t pmbr_sectors = total_lbas - 1ULL;
        uint32_t pmbr_sz = (pmbr_sectors > 0xFFFFFFFFULL) ? 0xFFFFFFFFU : (uint32_t)pmbr_sectors;
        wr_u32(mbr + 446 + 12, pmbr_sz);
        if (pwrite_all(fd, mbr, sizeof(mbr), 0) < 0 || fsync(fd) < 0) {
            fprintf(stderr, "[lexgrowfs] warning: failed updating PMBR size: %s\n", strerror(errno));
        }
    }

    free(arr);

    /* Step 3: Expand offline ext4 filesystem inside Partition 2. */
    if (expand_ext4_offline(fd, p2_first * SECTOR_SIZE, new_p2_sectors * SECTOR_SIZE, 0) < 0) {
        close(fd);
        return 1;
    }

    close(fd);
    return 0;
}
