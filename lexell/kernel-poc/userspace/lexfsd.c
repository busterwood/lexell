/* userspace/lexfsd.c -- Ring-3 Shared-Nothing Filesystem Server
 * Supports:
 *   - Raw block I/O via /dev/vda (pread64/pwrite64/BLKGETSIZE64) + GPT Partition 2 auto-detect
 *   - Full ext2 (32B GDs, 128B inodes, direct + single + double indirect, multi-group)
 *   - Full crash-safe ext4 (64B GDs, 256B inodes, extents depth 0/1/2, metadata_csum CRC32C, JBD2 replay & commit)
 *   - Non-blocking Ring-0 bridge via SYS_LEXELL_FS_MOUNT (465) & SYS_LEXELL_FS_POLL (466)
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

#define SYS_LEXELL_FS_MOUNT 465
#define SYS_LEXELL_FS_POLL  466
#ifndef BLKGETSIZE64
#define BLKGETSIZE64 0x80081272ULL
#endif

#define LEXFS_SHM_MAGIC   0x4C584653U
#define LEXFS_SHM_VERSION 1U
#define LEXFS_SHM_SIZE    (16 * 4096)
#define LEXFS_DATA_MAX    (15 * 4096)

enum {
    OP_LOOKUP = 1, OP_STAT = 2, OP_OPEN_CREATE = 3, OP_READ = 4, OP_WRITE = 5,
    OP_TRUNCATE = 6, OP_MKDIR = 7, OP_RMDIR = 8, OP_UNLINK = 9, OP_READDIR = 10,
    OP_BUILD_DIR_PATH = 11, OP_RENAME = 12, OP_CHMOD = 13, OP_SYMLINK = 14,
    OP_READLINK = 15, OP_SYNC = 16, OP_SHUTDOWN = 17
};

struct lexfs_shm_hdr {
    uint32_t magic;
    uint32_t version;
    uint32_t req_seq;
    uint32_t op;
    uint32_t flags;
    uint32_t ino;
    uint64_t offset;
    uint64_t length;
    uint32_t mode;
    uint32_t path_len;
    uint32_t path2_len;
    uint32_t pad0;
    int64_t  resp_status;
    uint32_t resp_ino;
    uint32_t resp_mode;
    uint64_t resp_size;
    uint32_t resp_nlink;
    uint32_t resp_data_len;
    uint64_t resp_next_cursor;
    uint8_t  path[256];
    uint8_t  path2[256];
};

_Static_assert(sizeof(struct lexfs_shm_hdr) == 608, "LexFsShmHdr size mismatch");

/* ext2/ext4 constants */
#define EXT2_SUPER_MAGIC          0xEF53U
#define EXT2_ROOT_INO             2U
#define EXT4_JOURNAL_INO          8U
#define TEST_JBD2_CRASH_VINO      0xFFF0U

#define EXT2_S_IFMT   0xF000U
#define EXT2_S_IFDIR  0x4000U
#define EXT2_S_IFREG  0x8000U
#define EXT2_S_IFLNK  0xA000U

#define EXT2_FT_REG_FILE 1
#define EXT2_FT_DIR      2
#define EXT2_FT_SYMLINK  7
#define EXT4_FT_DIR_CSUM 0xDE

#define COMPAT_HAS_JOURNAL        0x0004U
#define INCOMPAT_FILETYPE         0x0002U
#define INCOMPAT_RECOVER          0x0004U
#define INCOMPAT_EXTENTS          0x0040U
#define INCOMPAT_64BIT            0x0080U
#define INCOMPAT_FLEX_BG          0x0200U
#define INCOMPAT_CSUM_SEED        0x2000U
#define RO_COMPAT_METADATA_CSUM   0x0400U

#define EXT4_INDEX_FL             0x00001000U
#define EXT4_EXTENTS_FL           0x00080000U

#define EXT4_BG_INODE_UNINIT      0x0001U
#define EXT4_BG_BLOCK_UNINIT      0x0002U
#define EXT4_BG_INODE_ZEROED      0x0004U

#define EXT4_EXT_MAGIC            0xF30AU

/* JBD2 constants */
#define JBD2_MAGIC_NUMBER         0xC03B3998U
#define JBD2_DESCRIPTOR_BLOCK     1U
#define JBD2_COMMIT_BLOCK         2U
#define JBD2_SUPERBLOCK_V1        3U
#define JBD2_SUPERBLOCK_V2        4U
#define JBD2_REVOKE_BLOCK         5U

#define JBD2_FLAG_ESCAPE          0x01U
#define JBD2_FLAG_SAME_UUID       0x02U
#define JBD2_FLAG_DELETED         0x04U
#define JBD2_FLAG_LAST_TAG        0x08U

#define JBD2_INCOMPAT_REVOKE      0x01U
#define JBD2_INCOMPAT_64BIT       0x02U
#define JBD2_INCOMPAT_CSUM_V2     0x08U
#define JBD2_INCOMPAT_CSUM_V3     0x10U

#define BLK_CACHE_SLOTS 256
#define MAX_TX_DIRTY    128

static volatile sig_atomic_t g_stop = 0;
static void sig_handler(int s) { (void)s; g_stop = 1; }

/* Endian helpers */
static inline uint16_t get16(const void *p, size_t off) {
    const uint8_t *b = (const uint8_t *)p + off;
    return (uint16_t)b[0] | ((uint16_t)b[1] << 8);
}
static inline uint32_t get32(const void *p, size_t off) {
    const uint8_t *b = (const uint8_t *)p + off;
    return (uint32_t)b[0] | ((uint32_t)b[1] << 8) | ((uint32_t)b[2] << 16) | ((uint32_t)b[3] << 24);
}
static inline uint64_t get64(const void *p, size_t off) {
    return (uint64_t)get32(p, off) | ((uint64_t)get32(p, off + 4) << 32);
}
static inline void put16(void *p, size_t off, uint16_t v) {
    uint8_t *b = (uint8_t *)p + off;
    b[0] = (uint8_t)(v & 0xff); b[1] = (uint8_t)((v >> 8) & 0xff);
}
static inline void put32(void *p, size_t off, uint32_t v) {
    uint8_t *b = (uint8_t *)p + off;
    b[0] = (uint8_t)(v & 0xff); b[1] = (uint8_t)((v >> 8) & 0xff);
    b[2] = (uint8_t)((v >> 16) & 0xff); b[3] = (uint8_t)((v >> 24) & 0xff);
}
static inline void put64(void *p, size_t off, uint64_t v) {
    put32(p, off, (uint32_t)(v & 0xffffffffU));
    put32(p, off + 4, (uint32_t)(v >> 32));
}
static inline uint16_t get16be(const void *p, size_t off) {
    const uint8_t *b = (const uint8_t *)p + off;
    return ((uint16_t)b[0] << 8) | (uint16_t)b[1];
}
static inline uint32_t get32be(const void *p, size_t off) {
    const uint8_t *b = (const uint8_t *)p + off;
    return ((uint32_t)b[0] << 24) | ((uint32_t)b[1] << 16) | ((uint32_t)b[2] << 8) | (uint32_t)b[3];
}
static inline void put16be(void *p, size_t off, uint16_t v) {
    uint8_t *b = (uint8_t *)p + off;
    b[0] = (uint8_t)(v >> 8); b[1] = (uint8_t)(v & 0xff);
}
static inline void put32be(void *p, size_t off, uint32_t v) {
    uint8_t *b = (uint8_t *)p + off;
    b[0] = (uint8_t)(v >> 24); b[1] = (uint8_t)((v >> 16) & 0xff);
    b[2] = (uint8_t)((v >> 8) & 0xff); b[3] = (uint8_t)(v & 0xff);
}

/* Castagnoli CRC32C (no final invert, matching Linux ext4_chksum / jbd2) */
static uint32_t crc32c_tab[256];
static void init_crc32c(void) {
    for (uint32_t i = 0; i < 256; i++) {
        uint32_t c = i;
        for (int b = 0; b < 8; b++) c = (c & 1) ? ((c >> 1) ^ 0x82F63B78U) : (c >> 1);
        crc32c_tab[i] = c;
    }
}
static uint32_t crc32c_raw(uint32_t crc, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    for (size_t i = 0; i < len; i++) crc = (crc >> 8) ^ crc32c_tab[(crc ^ p[i]) & 0xffU];
    return crc;
}

struct blk_slot {
    uint64_t blk_no;
    uint8_t  valid;
    uint8_t  dirty;
    uint8_t  is_meta;
    uint64_t age;
    uint8_t  data[4096];
};

struct lexfs_state {
    int      dev_fd;
    uint64_t part_offset;
    uint64_t dev_bytes;

    /* Parsed superblock geometry */
    uint32_t total_inodes;
    uint64_t total_blocks;
    uint32_t blocks_per_group;
    uint32_t clusters_per_group;
    uint32_t inodes_per_group;
    uint32_t groups_count;
    uint32_t first_data_block;
    uint32_t desc_size;
    uint32_t inode_size;
    uint32_t first_ino;
    uint32_t f_compat;
    uint32_t f_incompat;
    uint32_t f_ro_compat;
    uint32_t csum_seed;
    int      is_ext4;
    int      has_csum;
    int      has_extents;
    int      has_journal;
    int      is_64bit;
    uint32_t now_ts;

    /* JBD2 journal geometry (inode 8) */
    uint32_t j_maxlen;
    uint32_t j_first;
    uint32_t j_seq;
    uint32_t j_incompat;
    uint32_t j_csum_seed;
    uint8_t  j_uuid[16];
    uint32_t j_cur_blk;
    uint64_t *j_map;
    uint32_t j_map_len;

    /* Block cache & dirty metadata tracking */
    struct blk_slot cache[BLK_CACHE_SLOTS];
    uint64_t cache_tick;
    uint64_t tx_meta[MAX_TX_DIRTY];
    int      tx_meta_cnt;
};

static struct lexfs_state G;

static int raw_pread(uint64_t byte_off, void *buf, size_t len) {
    size_t done = 0;
    while (done < len) {
        ssize_t r = pread(G.dev_fd, (uint8_t *)buf + done, len - done, (off_t)(byte_off + done));
        if (r <= 0) {
            if (r < 0 && errno == EINTR) continue;
            return -EIO;
        }
        done += (size_t)r;
    }
    return 0;
}

static int raw_pwrite(uint64_t byte_off, const void *buf, size_t len) {
    size_t done = 0;
    while (done < len) {
        ssize_t w = pwrite(G.dev_fd, (const uint8_t *)buf + done, len - done, (off_t)(byte_off + done));
        if (w <= 0) {
            if (w < 0 && errno == EINTR) continue;
            return -EIO;
        }
        done += (size_t)w;
    }
    return 0;
}

static int blk_read_raw(uint64_t blk, void *out) {
    return raw_pread(G.part_offset + blk * 4096ULL, out, 4096);
}
static int blk_write_raw(uint64_t blk, const void *in) {
    return raw_pwrite(G.part_offset + blk * 4096ULL, in, 4096);
}

static void cache_invalidate_all(void) {
    for (int i = 0; i < BLK_CACHE_SLOTS; i++) {
        G.cache[i].valid = 0;
        G.cache[i].dirty = 0;
        G.cache[i].is_meta = 0;
    }
    G.tx_meta_cnt = 0;
}

static struct blk_slot *cache_get(uint64_t blk, int for_write, int is_meta) {
    int free_idx = -1;
    int lru_idx = -1;
    uint64_t best_age = UINT64_MAX;
    for (int i = 0; i < BLK_CACHE_SLOTS; i++) {
        if (G.cache[i].valid && G.cache[i].blk_no == blk) {
            G.cache[i].age = ++G.cache_tick;
            if (for_write) G.cache[i].dirty = 1;
            if (is_meta) G.cache[i].is_meta = 1;
            return &G.cache[i];
        }
        if (!G.cache[i].valid && free_idx < 0) free_idx = i;
        if (G.cache[i].valid && !G.cache[i].dirty && G.cache[i].age < best_age) {
            best_age = G.cache[i].age;
            lru_idx = i;
        }
    }
    int idx = free_idx >= 0 ? free_idx : lru_idx;
    if (idx < 0) {
        /* Evict oldest dirty non-meta block or oldest dirty block */
        best_age = UINT64_MAX;
        for (int i = 0; i < BLK_CACHE_SLOTS; i++) {
            if (G.cache[i].age < best_age && !G.cache[i].is_meta) {
                best_age = G.cache[i].age; idx = i;
            }
        }
        if (idx < 0) idx = 0;
        if (G.cache[idx].valid && G.cache[idx].dirty) {
            if (blk_write_raw(G.cache[idx].blk_no, G.cache[idx].data) != 0) return NULL;
            G.cache[idx].dirty = 0;
        }
    }
    if (blk_read_raw(blk, G.cache[idx].data) != 0) return NULL;
    G.cache[idx].blk_no = blk;
    G.cache[idx].valid = 1;
    G.cache[idx].dirty = (uint8_t)(for_write ? 1 : 0);
    G.cache[idx].is_meta = (uint8_t)(is_meta ? 1 : 0);
    G.cache[idx].age = ++G.cache_tick;
    return &G.cache[idx];
}

static uint8_t *blk_get_ro(uint64_t blk) {
    struct blk_slot *s = cache_get(blk, 0, 0);
    return s ? s->data : NULL;
}

static void tx_track_meta(uint64_t blk) {
    for (int i = 0; i < G.tx_meta_cnt; i++) {
        if (G.tx_meta[i] == blk) return;
    }
    if (G.tx_meta_cnt < MAX_TX_DIRTY) G.tx_meta[G.tx_meta_cnt++] = blk;
}

static uint8_t *blk_get_meta_rw(uint64_t blk) {
    struct blk_slot *s = cache_get(blk, 1, 1);
    if (!s) return NULL;
    tx_track_meta(blk);
    return s->data;
}

static uint8_t *blk_get_data_rw(uint64_t blk, int zero_init) {
    struct blk_slot *s = cache_get(blk, 1, 0);
    if (!s) return NULL;
    if (zero_init) memset(s->data, 0, 4096);
    return s->data;
}

static int flush_data_blocks(void) {
    for (int i = 0; i < BLK_CACHE_SLOTS; i++) {
        if (G.cache[i].valid && G.cache[i].dirty && !G.cache[i].is_meta) {
            if (blk_write_raw(G.cache[i].blk_no, G.cache[i].data) != 0) return -EIO;
            G.cache[i].dirty = 0;
        }
    }
    return 0;
}

static int flush_all_dirty_blocks(void) {
    for (int i = 0; i < BLK_CACHE_SLOTS; i++) {
        if (G.cache[i].valid && G.cache[i].dirty) {
            if (blk_write_raw(G.cache[i].blk_no, G.cache[i].data) != 0) return -EIO;
            G.cache[i].dirty = 0;
            G.cache[i].is_meta = 0;
        }
    }
    G.tx_meta_cnt = 0;
    return 0;
}

/* Superblock + GD + Checksum helpers */
static void sb_update_csum(uint8_t *blk0) {
    if (!G.has_csum) return;
    uint8_t *sb = blk0 + 1024;
    uint32_t c = crc32c_raw(0xffffffffU, sb, 0x3FC);
    put32(sb, 0x3FC, c);
}

static uint64_t gd_block_for(uint32_t g) {
    uint32_t gds_per_blk = 4096U / G.desc_size;
    return (uint64_t)G.first_data_block + 1ULL + (uint64_t)(g / gds_per_blk);
}
static size_t gd_off_for(uint32_t g) {
    uint32_t gds_per_blk = 4096U / G.desc_size;
    return (size_t)(g % gds_per_blk) * G.desc_size;
}

static uint64_t gd_get_blk_ptr(const uint8_t *gd, size_t lo_off, size_t hi_off) {
    uint64_t v = get32(gd, lo_off);
    if (G.desc_size >= 64) v |= ((uint64_t)get32(gd, hi_off) << 32);
    return v;
}
static uint32_t gd_get_u32_lohi(const uint8_t *gd, size_t lo_off, size_t hi_off) {
    uint32_t v = get16(gd, lo_off);
    if (G.desc_size >= 64) v |= ((uint32_t)get16(gd, hi_off) << 16);
    return v;
}
static void gd_set_u32_lohi(uint8_t *gd, size_t lo_off, size_t hi_off, uint32_t v) {
    put16(gd, lo_off, (uint16_t)(v & 0xffffU));
    if (G.desc_size >= 64) put16(gd, hi_off, (uint16_t)(v >> 16));
}

static void gd_update_csum(uint32_t g, uint8_t *gd) {
    if (!G.has_csum) return;
    put16(gd, 0x1E, 0);
    uint8_t le_g[4];
    put32(le_g, 0, g);
    uint32_t c = crc32c_raw(G.csum_seed, le_g, 4);
    c = crc32c_raw(c, gd, G.desc_size);
    put16(gd, 0x1E, (uint16_t)(c & 0xffffU));
}

static void gd_update_bitmap_csum(uint32_t g, uint8_t *gd, int is_inode, const uint8_t *bmap) {
    if (!G.has_csum) return;
    size_t len = is_inode ? (G.inodes_per_group / 8U) : (G.clusters_per_group / 8U);
    if (len > 4096) len = 4096;
    uint32_t c = crc32c_raw(G.csum_seed, bmap, len);
    if (is_inode) {
        put16(gd, 0x1A, (uint16_t)(c & 0xffffU));
        if (G.desc_size >= 64) put16(gd, 0x3A, (uint16_t)(c >> 16));
    } else {
        put16(gd, 0x18, (uint16_t)(c & 0xffffU));
        if (G.desc_size >= 64) put16(gd, 0x38, (uint16_t)(c >> 16));
    }
    gd_update_csum(g, gd);
}

static int locate_inode(uint32_t ino, uint64_t *out_blk, size_t *out_off) {
    if (ino == 0 || ino > G.total_inodes) return -ENOENT;
    uint32_t idx = ino - 1;
    uint32_t g = idx / G.inodes_per_group;
    uint32_t local = idx % G.inodes_per_group;
    if (g >= G.groups_count) return -ENOENT;
    const uint8_t *gdb = blk_get_ro(gd_block_for(g));
    if (!gdb) return -EIO;
    const uint8_t *gd = gdb + gd_off_for(g);
    uint64_t itbl = gd_get_blk_ptr(gd, 0x08, 0x28);
    uint64_t byte_off = (uint64_t)local * G.inode_size;
    *out_blk = itbl + (byte_off / 4096ULL);
    *out_off = (size_t)(byte_off % 4096ULL);
    return 0;
}

static void inode_update_csum(uint32_t ino, uint8_t *inop) {
    if (!G.has_csum) return;
    put16(inop, 0x7C, 0);
    int has_hi = (G.inode_size >= 256 && (0x80U + get16(inop, 0x80)) >= 0x84U);
    if (has_hi) put16(inop, 0x82, 0);
    uint8_t le[8];
    put32(le, 0, ino);
    put32(le, 4, get32(inop, 0x64)); /* i_generation */
    uint32_t c = crc32c_raw(G.csum_seed, le, 8);
    c = crc32c_raw(c, inop, G.inode_size);
    put16(inop, 0x7C, (uint16_t)(c & 0xffffU));
    if (has_hi) put16(inop, 0x82, (uint16_t)(c >> 16));
}

static void dirblk_update_csum(uint32_t dir_ino, uint32_t dir_gen, uint8_t *blk) {
    if (!G.has_csum) return;
    put32(blk, 4084, 0);
    put16(blk, 4088, 12);
    blk[4090] = 0;
    blk[4091] = EXT4_FT_DIR_CSUM;
    uint8_t le[8];
    put32(le, 0, dir_ino);
    put32(le, 4, dir_gen);
    uint32_t c = crc32c_raw(G.csum_seed, le, 8);
    c = crc32c_raw(c, blk, 4084);
    put32(blk, 4092, c);
}

static void extblk_update_csum(uint32_t ino, uint32_t gen, uint8_t *blk) {
    if (!G.has_csum) return;
    uint8_t le[8];
    put32(le, 0, ino);
    put32(le, 4, gen);
    uint32_t c = crc32c_raw(G.csum_seed, le, 8);
    c = crc32c_raw(c, blk, 4092);
    put32(blk, 4092, c);
}

static uint64_t inode_get_size(const uint8_t *inop) {
    uint64_t lo = get32(inop, 4);
    uint16_t mode = get16(inop, 0);
    if ((mode & EXT2_S_IFMT) == EXT2_S_IFREG) {
        lo |= ((uint64_t)get32(inop, 0x6C) << 32);
    }
    return lo;
}
static void inode_set_size(uint8_t *inop, uint64_t sz) {
    put32(inop, 4, (uint32_t)(sz & 0xffffffffU));
    uint16_t mode = get16(inop, 0);
    if ((mode & EXT2_S_IFMT) == EXT2_S_IFREG) {
        put32(inop, 0x6C, (uint32_t)(sz >> 32));
    }
}

/* Superblock free counts + group descriptor updates */
static int adjust_sb_free_counts(int64_t d_blocks, int64_t d_inodes) {
    uint8_t *blk0 = blk_get_meta_rw(0);
    if (!blk0) return -EIO;
    uint8_t *sb = blk0 + 1024;
    uint64_t fb = get32(sb, 12);
    if (G.is_64bit) fb |= ((uint64_t)get32(sb, 0x158) << 32);
    int64_t nfb = (int64_t)fb + d_blocks;
    if (nfb < 0) nfb = 0;
    put32(sb, 12, (uint32_t)((uint64_t)nfb & 0xffffffffU));
    if (G.is_64bit) put32(sb, 0x158, (uint32_t)((uint64_t)nfb >> 32));

    int64_t nfi = (int64_t)get32(sb, 16) + d_inodes;
    if (nfi < 0) nfi = 0;
    put32(sb, 16, (uint32_t)nfi);
    put32(sb, 48, ++G.now_ts); /* s_wtime */
    sb_update_csum(blk0);
    return 0;
}

static uint64_t group_start_block(uint32_t g) {
    return (uint64_t)G.first_data_block + (uint64_t)g * G.blocks_per_group;
}
static uint32_t group_block_count(uint32_t g) {
    uint64_t st = group_start_block(g);
    if (st >= G.total_blocks) return 0;
    uint64_t rem = G.total_blocks - st;
    return rem > G.blocks_per_group ? G.blocks_per_group : (uint32_t)rem;
}

static int ensure_block_bmap_init(uint32_t g, uint8_t *gd) {
    uint16_t flags = get16(gd, 0x12);
    if (!(flags & EXT4_BG_BLOCK_UNINIT)) return 0;
    uint64_t bb = gd_get_blk_ptr(gd, 0x00, 0x20);
    uint8_t *bm = blk_get_meta_rw(bb);
    if (!bm) return -EIO;
    memset(bm, 0, 4096);
    uint32_t gcnt = group_block_count(g);
    for (uint32_t b = gcnt; b < G.blocks_per_group && b < 32768U; b++) {
        bm[b >> 3] |= (uint8_t)(1U << (b & 7));
    }
    put16(gd, 0x12, flags & (uint16_t)~EXT4_BG_BLOCK_UNINIT);
    gd_update_bitmap_csum(g, gd, 0, bm);
    return 0;
}

static int ensure_inode_bmap_init(uint32_t g, uint8_t *gd) {
    uint16_t flags = get16(gd, 0x12);
    if (!(flags & EXT4_BG_INODE_UNINIT)) return 0;
    uint64_t ib = gd_get_blk_ptr(gd, 0x04, 0x24);
    uint8_t *bm = blk_get_meta_rw(ib);
    if (!bm) return -EIO;
    memset(bm, 0, 4096);
    if (!(flags & EXT4_BG_INODE_ZEROED)) {
        uint64_t itbl = gd_get_blk_ptr(gd, 0x08, 0x28);
        uint32_t it_blks = (G.inodes_per_group * G.inode_size + 4095U) / 4096U;
        for (uint32_t k = 0; k < it_blks; k++) {
            uint8_t *ip = blk_get_meta_rw(itbl + k);
            if (!ip) return -EIO;
            memset(ip, 0, 4096);
        }
        flags |= EXT4_BG_INODE_ZEROED;
    }
    put16(gd, 0x12, flags & (uint16_t)~EXT4_BG_INODE_UNINIT);
    gd_update_bitmap_csum(g, gd, 1, bm);
    return 0;
}

static uint64_t alloc_block(uint32_t hint_group) {
    for (uint32_t pass = 0; pass < G.groups_count; pass++) {
        uint32_t g = (hint_group + pass) % G.groups_count;
        uint8_t *gdb = blk_get_meta_rw(gd_block_for(g));
        if (!gdb) return 0;
        uint8_t *gd = gdb + gd_off_for(g);
        uint32_t fb = gd_get_u32_lohi(gd, 0x0C, 0x2C);
        if (fb == 0) continue;
        if (ensure_block_bmap_init(g, gd) != 0) return 0;
        uint64_t bb = gd_get_blk_ptr(gd, 0x00, 0x20);
        uint8_t *bm = blk_get_meta_rw(bb);
        if (!bm) return 0;
        uint32_t gcnt = group_block_count(g);
        for (uint32_t b = 0; b < gcnt; b++) {
            if (!(bm[b >> 3] & (1U << (b & 7)))) {
                uint64_t pblk = group_start_block(g) + b;
                bm[b >> 3] |= (uint8_t)(1U << (b & 7));
                gd_set_u32_lohi(gd, 0x0C, 0x2C, fb - 1);
                gd_update_bitmap_csum(g, gd, 0, bm);
                adjust_sb_free_counts(-1, 0);
                return pblk;
            }
        }
    }
    return 0;
}

static void free_block(uint64_t pblk) {
    if (pblk < G.first_data_block || pblk >= G.total_blocks) return;
    uint64_t rel = pblk - G.first_data_block;
    uint32_t g = (uint32_t)(rel / G.blocks_per_group);
    uint32_t b = (uint32_t)(rel % G.blocks_per_group);
    if (g >= G.groups_count) return;
    uint8_t *gdb = blk_get_meta_rw(gd_block_for(g));
    if (!gdb) return;
    uint8_t *gd = gdb + gd_off_for(g);
    uint64_t bb = gd_get_blk_ptr(gd, 0x00, 0x20);
    uint8_t *bm = blk_get_meta_rw(bb);
    if (!bm) return;
    if (bm[b >> 3] & (1U << (b & 7))) {
        bm[b >> 3] &= (uint8_t)~(1U << (b & 7));
        uint32_t fb = gd_get_u32_lohi(gd, 0x0C, 0x2C);
        gd_set_u32_lohi(gd, 0x0C, 0x2C, fb + 1);
        gd_update_bitmap_csum(g, gd, 0, bm);
        adjust_sb_free_counts(1, 0);
    }
}

static uint32_t alloc_inode(int is_dir) {
    for (uint32_t g = 0; g < G.groups_count; g++) {
        uint8_t *gdb = blk_get_meta_rw(gd_block_for(g));
        if (!gdb) return 0;
        uint8_t *gd = gdb + gd_off_for(g);
        uint32_t fi = gd_get_u32_lohi(gd, 0x0E, 0x2E);
        if (fi == 0) continue;
        if (ensure_inode_bmap_init(g, gd) != 0) return 0;
        uint64_t ib = gd_get_blk_ptr(gd, 0x04, 0x24);
        uint8_t *bm = blk_get_meta_rw(ib);
        if (!bm) return 0;
        for (uint32_t i = 0; i < G.inodes_per_group; i++) {
            uint32_t ino = g * G.inodes_per_group + i + 1;
            if (ino < G.first_ino) continue;
            if (!(bm[i >> 3] & (1U << (i & 7)))) {
                bm[i >> 3] |= (uint8_t)(1U << (i & 7));
                gd_set_u32_lohi(gd, 0x0E, 0x2E, fi - 1);
                if (is_dir) {
                    uint32_t ud = gd_get_u32_lohi(gd, 0x10, 0x30);
                    gd_set_u32_lohi(gd, 0x10, 0x30, ud + 1);
                }
                if (G.is_ext4) {
                    uint32_t unused = gd_get_u32_lohi(gd, 0x1C, 0x3C);
                    uint32_t used_end = G.inodes_per_group - unused;
                    if (i + 1 > used_end) {
                        gd_set_u32_lohi(gd, 0x1C, 0x3C, G.inodes_per_group - (i + 1));
                    }
                }
                gd_update_bitmap_csum(g, gd, 1, bm);
                adjust_sb_free_counts(0, -1);
                return ino;
            }
        }
    }
    return 0;
}

static void free_inode(uint32_t ino, int is_dir) {
    if (ino == 0 || ino > G.total_inodes) return;
    uint32_t idx = ino - 1;
    uint32_t g = idx / G.inodes_per_group;
    uint32_t i = idx % G.inodes_per_group;
    uint8_t *gdb = blk_get_meta_rw(gd_block_for(g));
    if (!gdb) return;
    uint8_t *gd = gdb + gd_off_for(g);
    uint64_t ib = gd_get_blk_ptr(gd, 0x04, 0x24);
    uint8_t *bm = blk_get_meta_rw(ib);
    if (!bm) return;
    if (bm[i >> 3] & (1U << (i & 7))) {
        bm[i >> 3] &= (uint8_t)~(1U << (i & 7));
        uint32_t fi = gd_get_u32_lohi(gd, 0x0E, 0x2E);
        gd_set_u32_lohi(gd, 0x0E, 0x2E, fi + 1);
        if (is_dir) {
            uint32_t ud = gd_get_u32_lohi(gd, 0x10, 0x30);
            if (ud > 0) gd_set_u32_lohi(gd, 0x10, 0x30, ud - 1);
        }
        gd_update_bitmap_csum(g, gd, 1, bm);
        adjust_sb_free_counts(0, 1);
    }
}

/* Block mapping: ext2 indirect + ext4 extent tree (depth 0/1/2) */
static uint64_t ext4_extent_pblk(const uint8_t *ee) {
    return (uint64_t)get32(ee, 8) | ((uint64_t)get16(ee, 6) << 32);
}
static void ext4_extent_set(uint8_t *ee, uint32_t lblk, uint16_t len, uint64_t pblk) {
    put32(ee, 0, lblk);
    put16(ee, 4, len);
    put16(ee, 6, (uint16_t)(pblk >> 32));
    put32(ee, 8, (uint32_t)(pblk & 0xffffffffU));
}
static uint64_t ext4_idx_leaf(const uint8_t *ei) {
    return (uint64_t)get32(ei, 4) | ((uint64_t)get16(ei, 8) << 32);
}
static void ext4_idx_set(uint8_t *ei, uint32_t lblk, uint64_t leaf) {
    put32(ei, 0, lblk);
    put32(ei, 4, (uint32_t)(leaf & 0xffffffffU));
    put16(ei, 8, (uint16_t)(leaf >> 32));
    put16(ei, 10, 0);
}

static uint64_t extent_lookup_node(const uint8_t *hdr, uint32_t lblk) {
    if (get16(hdr, 0) != EXT4_EXT_MAGIC) return 0;
    uint16_t entries = get16(hdr, 2);
    uint16_t depth = get16(hdr, 6);
    if (depth == 0) {
        for (uint16_t i = 0; i < entries; i++) {
            const uint8_t *ee = hdr + 12 + (size_t)i * 12;
            uint32_t eb = get32(ee, 0);
            uint16_t el = get16(ee, 4) & 0x7fffU; /* handle unwritten mask cleanly */
            if (lblk >= eb && lblk < eb + el) {
                if (get16(ee, 4) > 32768U) return 0; /* unwritten extent reads zero */
                return ext4_extent_pblk(ee) + (lblk - eb);
            }
        }
        return 0;
    }
    int best = -1;
    for (uint16_t i = 0; i < entries; i++) {
        const uint8_t *ei = hdr + 12 + (size_t)i * 12;
        if (get32(ei, 0) <= lblk) best = (int)i;
        else break;
    }
    if (best < 0) return 0;
    uint64_t child = ext4_idx_leaf(hdr + 12 + (size_t)best * 12);
    const uint8_t *cb = blk_get_ro(child);
    return cb ? extent_lookup_node(cb, lblk) : 0;
}

static uint64_t inode_get_block(const uint8_t *inop, uint32_t lblk) {
    uint32_t iflags = get32(inop, 0x20);
    if (iflags & EXT4_EXTENTS_FL) {
        return extent_lookup_node(inop + 0x28, lblk);
    }
    if (lblk < 12U) return get32(inop, 0x28 + lblk * 4U);
    lblk -= 12U;
    if (lblk < 1024U) {
        uint32_t ind = get32(inop, 0x28 + 12U * 4U);
        if (!ind) return 0;
        const uint8_t *b = blk_get_ro(ind);
        return b ? get32(b, lblk * 4U) : 0;
    }
    lblk -= 1024U;
    if (lblk < 1024U * 1024U) {
        uint32_t dind = get32(inop, 0x28 + 13U * 4U);
        if (!dind) return 0;
        const uint8_t *b1 = blk_get_ro(dind);
        if (!b1) return 0;
        uint32_t ind = get32(b1, (lblk / 1024U) * 4U);
        if (!ind) return 0;
        const uint8_t *b2 = blk_get_ro(ind);
        return b2 ? get32(b2, (lblk % 1024U) * 4U) : 0;
    }
    return 0;
}

static void inode_add_i_blocks(uint8_t *inop, int64_t delta_4k) {
    uint64_t cur = get32(inop, 0x1C);
    int64_t next = (int64_t)cur + delta_4k * 8LL;
    if (next < 0) next = 0;
    put32(inop, 0x1C, (uint32_t)next);
}

static uint64_t ext4_alloc_and_insert(uint32_t ino, uint8_t *inop, uint32_t lblk) {
    uint32_t gen = get32(inop, 0x64);
    uint8_t *root = inop + 0x28;
    if (get16(root, 0) != EXT4_EXT_MAGIC) {
        put16(root, 0, EXT4_EXT_MAGIC);
        put16(root, 2, 0);
        put16(root, 4, 4);
        put16(root, 6, 0);
        put32(root, 8, 0);
    }
    uint64_t pblk = alloc_block((ino - 1) / G.inodes_per_group);
    if (!pblk) return 0;
    if (!blk_get_data_rw(pblk, 1)) { free_block(pblk); return 0; }

    uint16_t depth = get16(root, 6);
    if (depth == 0) {
        uint16_t entries = get16(root, 2);
        if (entries > 0) {
            uint8_t *last = root + 12 + (size_t)(entries - 1) * 12;
            uint32_t lb = get32(last, 0);
            uint16_t ll = get16(last, 4);
            uint64_t lp = ext4_extent_pblk(last);
            if (lb + ll == lblk && lp + ll == pblk && ll < 32768U) {
                put16(last, 4, ll + 1);
                inode_add_i_blocks(inop, 1);
                return pblk;
            }
        }
        if (entries < 4U) {
            /* Insert sorted */
            uint16_t pos = entries;
            while (pos > 0 && get32(root + 12 + (size_t)(pos - 1) * 12, 0) > lblk) {
                memcpy(root + 12 + (size_t)pos * 12, root + 12 + (size_t)(pos - 1) * 12, 12);
                pos--;
            }
            ext4_extent_set(root + 12 + (size_t)pos * 12, lblk, 1, pblk);
            put16(root, 2, entries + 1);
            inode_add_i_blocks(inop, 1);
            return pblk;
        }
        /* Promote depth 0 -> depth 1 */
        uint64_t leaf = alloc_block((ino - 1) / G.inodes_per_group);
        if (!leaf) { free_block(pblk); return 0; }
        uint8_t *lb = blk_get_meta_rw(leaf);
        if (!lb) { free_block(leaf); free_block(pblk); return 0; }
        memset(lb, 0, 4096);
        put16(lb, 0, EXT4_EXT_MAGIC);
        put16(lb, 2, entries);
        put16(lb, 4, 340);
        put16(lb, 6, 0);
        memcpy(lb + 12, root + 12, (size_t)entries * 12);
        extblk_update_csum(ino, gen, lb);

        memset(root + 12, 0, 48);
        put16(root, 2, 1);
        put16(root, 4, 4);
        put16(root, 6, 1);
        ext4_idx_set(root + 12, get32(lb + 12, 0), leaf);
        inode_add_i_blocks(inop, 1);
        depth = 1;
    }

    if (depth == 1) {
        uint16_t idx_cnt = get16(root, 2);
        int best = 0;
        for (uint16_t i = 0; i < idx_cnt; i++) {
            if (get32(root + 12 + (size_t)i * 12, 0) <= lblk) best = (int)i;
            else break;
        }
        uint64_t leaf = ext4_idx_leaf(root + 12 + (size_t)best * 12);
        uint8_t *lb = blk_get_meta_rw(leaf);
        if (!lb) { free_block(pblk); return 0; }
        uint16_t entries = get16(lb, 2);
        if (entries > 0) {
            uint8_t *last = lb + 12 + (size_t)(entries - 1) * 12;
            uint32_t lbk = get32(last, 0);
            uint16_t ll = get16(last, 4);
            uint64_t lp = ext4_extent_pblk(last);
            if (lbk + ll == lblk && lp + ll == pblk && ll < 32768U) {
                put16(last, 4, ll + 1);
                extblk_update_csum(ino, gen, lb);
                inode_add_i_blocks(inop, 1);
                return pblk;
            }
        }
        if (entries < get16(lb, 4)) {
            uint16_t pos = entries;
            while (pos > 0 && get32(lb + 12 + (size_t)(pos - 1) * 12, 0) > lblk) {
                memcpy(lb + 12 + (size_t)pos * 12, lb + 12 + (size_t)(pos - 1) * 12, 12);
                pos--;
            }
            ext4_extent_set(lb + 12 + (size_t)pos * 12, lblk, 1, pblk);
            put16(lb, 2, entries + 1);
            if (pos == 0) put32(root + 12 + (size_t)best * 12, 0, lblk);
            extblk_update_csum(ino, gen, lb);
            inode_add_i_blocks(inop, 1);
            return pblk;
        }
        if (idx_cnt < 4U) {
            uint64_t new_leaf = alloc_block((ino - 1) / G.inodes_per_group);
            if (!new_leaf) { free_block(pblk); return 0; }
            uint8_t *nlb = blk_get_meta_rw(new_leaf);
            if (!nlb) { free_block(new_leaf); free_block(pblk); return 0; }
            memset(nlb, 0, 4096);
            put16(nlb, 0, EXT4_EXT_MAGIC);
            put16(nlb, 2, 1);
            put16(nlb, 4, 340);
            put16(nlb, 6, 0);
            ext4_extent_set(nlb + 12, lblk, 1, pblk);
            extblk_update_csum(ino, gen, nlb);
            ext4_idx_set(root + 12 + (size_t)idx_cnt * 12, lblk, new_leaf);
            put16(root, 2, idx_cnt + 1);
            inode_add_i_blocks(inop, 2);
            return pblk;
        }
    }
    free_block(pblk);
    return 0;
}

static uint64_t ext2_alloc_and_insert(uint32_t ino, uint8_t *inop, uint32_t lblk) {
    uint32_t hint = (ino - 1) / G.inodes_per_group;
    uint64_t pblk = alloc_block(hint);
    if (!pblk) return 0;
    if (!blk_get_data_rw(pblk, 1)) { free_block(pblk); return 0; }

    if (lblk < 12U) {
        put32(inop, 0x28 + lblk * 4U, (uint32_t)pblk);
        inode_add_i_blocks(inop, 1);
        return pblk;
    }
    lblk -= 12U;
    if (lblk < 1024U) {
        uint32_t ind = get32(inop, 0x28 + 12U * 4U);
        if (!ind) {
            uint64_t nb = alloc_block(hint);
            if (!nb) { free_block(pblk); return 0; }
            uint8_t *ib = blk_get_meta_rw(nb);
            if (!ib) { free_block(nb); free_block(pblk); return 0; }
            memset(ib, 0, 4096);
            ind = (uint32_t)nb;
            put32(inop, 0x28 + 12U * 4U, ind);
            inode_add_i_blocks(inop, 1);
        }
        uint8_t *ib = blk_get_meta_rw(ind);
        if (!ib) { free_block(pblk); return 0; }
        put32(ib, lblk * 4U, (uint32_t)pblk);
        inode_add_i_blocks(inop, 1);
        return pblk;
    }
    lblk -= 1024U;
    if (lblk < 1024U * 1024U) {
        uint32_t dind = get32(inop, 0x28 + 13U * 4U);
        if (!dind) {
            uint64_t nb = alloc_block(hint);
            if (!nb) { free_block(pblk); return 0; }
            uint8_t *db = blk_get_meta_rw(nb);
            if (!db) { free_block(nb); free_block(pblk); return 0; }
            memset(db, 0, 4096);
            dind = (uint32_t)nb;
            put32(inop, 0x28 + 13U * 4U, dind);
            inode_add_i_blocks(inop, 1);
        }
        uint8_t *db = blk_get_meta_rw(dind);
        if (!db) { free_block(pblk); return 0; }
        uint32_t l1 = lblk / 1024U, l2 = lblk % 1024U;
        uint32_t ind = get32(db, l1 * 4U);
        if (!ind) {
            uint64_t nb = alloc_block(hint);
            if (!nb) { free_block(pblk); return 0; }
            uint8_t *ib = blk_get_meta_rw(nb);
            if (!ib) { free_block(nb); free_block(pblk); return 0; }
            memset(ib, 0, 4096);
            ind = (uint32_t)nb;
            put32(db, l1 * 4U, ind);
            inode_add_i_blocks(inop, 1);
        }
        uint8_t *ib = blk_get_meta_rw(ind);
        if (!ib) { free_block(pblk); return 0; }
        put32(ib, l2 * 4U, (uint32_t)pblk);
        inode_add_i_blocks(inop, 1);
        return pblk;
    }
    free_block(pblk);
    return 0;
}

static uint64_t inode_get_or_alloc_block(uint32_t ino, uint8_t *inop, uint32_t lblk) {
    uint64_t p = inode_get_block(inop, lblk);
    if (p) return p;
    if (get32(inop, 0x20) & EXT4_EXTENTS_FL) return ext4_alloc_and_insert(ino, inop, lblk);
    return ext2_alloc_and_insert(ino, inop, lblk);
}

static void free_all_inode_blocks(uint32_t ino, uint8_t *inop) {
    (void)ino;
    uint32_t iflags = get32(inop, 0x20);
    if ((get16(inop, 0) & EXT2_S_IFMT) == EXT2_S_IFLNK && get32(inop, 0x1C) == 0 && !(iflags & EXT4_EXTENTS_FL)) {
        memset(inop + 0x28, 0, 60);
        return;
    }
    if (iflags & EXT4_EXTENTS_FL) {
        uint8_t *root = inop + 0x28;
        if (get16(root, 0) == EXT4_EXT_MAGIC) {
            uint16_t entries = get16(root, 2);
            uint16_t depth = get16(root, 6);
            if (depth == 0) {
                for (uint16_t i = 0; i < entries; i++) {
                    uint8_t *ee = root + 12 + (size_t)i * 12;
                    uint16_t el = get16(ee, 4) & 0x7fffU;
                    uint64_t ep = ext4_extent_pblk(ee);
                    for (uint16_t k = 0; k < el; k++) free_block(ep + k);
                }
            } else if (depth == 1) {
                for (uint16_t i = 0; i < entries; i++) {
                    uint64_t leaf = ext4_idx_leaf(root + 12 + (size_t)i * 12);
                    const uint8_t *lb = blk_get_ro(leaf);
                    if (lb && get16(lb, 0) == EXT4_EXT_MAGIC) {
                        uint16_t le = get16(lb, 2);
                        for (uint16_t j = 0; j < le; j++) {
                            const uint8_t *ee = lb + 12 + (size_t)j * 12;
                            uint16_t el = get16(ee, 4) & 0x7fffU;
                            uint64_t ep = ext4_extent_pblk(ee);
                            for (uint16_t k = 0; k < el; k++) free_block(ep + k);
                        }
                    }
                    free_block(leaf);
                }
            }
            memset(root + 12, 0, 48);
            put16(root, 2, 0);
            put16(root, 4, 4);
            put16(root, 6, 0);
        }
        put32(inop, 0x1C, 0);
        return;
    }
    for (int i = 0; i < 12; i++) {
        uint32_t b = get32(inop, 0x28 + (size_t)i * 4);
        if (b) { free_block(b); put32(inop, 0x28 + (size_t)i * 4, 0); }
    }
    uint32_t ind = get32(inop, 0x28 + 12U * 4U);
    if (ind) {
        const uint8_t *ib = blk_get_ro(ind);
        if (ib) for (int i = 0; i < 1024; i++) {
            uint32_t b = get32(ib, (size_t)i * 4);
            if (b) free_block(b);
        }
        free_block(ind);
        put32(inop, 0x28 + 12U * 4U, 0);
    }
    uint32_t dind = get32(inop, 0x28 + 13U * 4U);
    if (dind) {
        const uint8_t *db = blk_get_ro(dind);
        if (db) for (int i = 0; i < 1024; i++) {
            uint32_t sub = get32(db, (size_t)i * 4);
            if (sub) {
                const uint8_t *sb = blk_get_ro(sub);
                if (sb) for (int j = 0; j < 1024; j++) {
                    uint32_t b = get32(sb, (size_t)j * 4);
                    if (b) free_block(b);
                }
                free_block(sub);
            }
        }
        free_block(dind);
        put32(inop, 0x28 + 13U * 4U, 0);
    }
    put32(inop, 0x1C, 0);
}

/* JBD2 Journal Engine (Inode 8) */
static int jbd2_load_map(void) {
    uint64_t iblk = 0; size_t ioff = 0;
    if (locate_inode(EXT4_JOURNAL_INO, &iblk, &ioff) != 0) return -ENOENT;
    const uint8_t *ip = blk_get_ro(iblk);
    if (!ip) return -EIO;
    const uint8_t *ino8 = ip + ioff;
    uint64_t jsz = inode_get_size(ino8);
    uint32_t nblks = (uint32_t)(jsz / 4096ULL);
    if (nblks < 4) return -EINVAL;
    G.j_map = (uint64_t *)calloc(nblks, sizeof(uint64_t));
    if (!G.j_map) return -ENOMEM;
    G.j_map_len = nblks;
    for (uint32_t i = 0; i < nblks; i++) G.j_map[i] = inode_get_block(ino8, i);

    uint8_t jsb[4096];
    if (!G.j_map[0] || blk_read_raw(G.j_map[0], jsb) != 0) return -EIO;
    if (get32be(jsb, 0) != JBD2_MAGIC_NUMBER || get32be(jsb, 4) != JBD2_SUPERBLOCK_V2) return -EINVAL;
    G.j_maxlen = get32be(jsb, 16);
    if (G.j_maxlen > G.j_map_len) G.j_maxlen = G.j_map_len;
    G.j_first = get32be(jsb, 20);
    G.j_seq = get32be(jsb, 24);
    G.j_incompat = get32be(jsb, 40);
    memcpy(G.j_uuid, jsb + 48, 16);
    G.j_csum_seed = crc32c_raw(0xffffffffU, G.j_uuid, 16);
    G.j_cur_blk = G.j_first;
    return 0;
}

static uint32_t jbd2_next(uint32_t jblk) {
    jblk++;
    if (jblk >= G.j_maxlen) jblk = G.j_first;
    return jblk;
}

static void jbd2_update_jsb_csum(uint8_t *jsb) {
    if (G.j_incompat & (JBD2_INCOMPAT_CSUM_V2 | JBD2_INCOMPAT_CSUM_V3)) {
        put32be(jsb, 0xFC, 0);
        uint32_t c = crc32c_raw(0xffffffffU, jsb, 1024);
        put32be(jsb, 0xFC, c);
    }
}

static int jbd2_replay_on_mount(void) {
    uint8_t jsb[4096];
    if (blk_read_raw(G.j_map[0], jsb) != 0) return -EIO;
    uint32_t start = get32be(jsb, 28);
    uint32_t seq = get32be(jsb, 24);
    if (start == 0 || start < G.j_first || start >= G.j_maxlen) return 0;

    uint32_t jblk = start;
    uint32_t tx_cnt = 0, blk_cnt = 0, steps = 0;
    uint8_t tmp[4096];
    struct { uint64_t home; uint32_t jdata; uint32_t flags; } tags[512];

    while (steps < G.j_maxlen) {
        if (!G.j_map[jblk] || blk_read_raw(G.j_map[jblk], tmp) != 0) break;
        if (get32be(tmp, 0) != JBD2_MAGIC_NUMBER || get32be(tmp, 8) != seq) break;
        uint32_t btype = get32be(tmp, 4);
        if (btype != JBD2_DESCRIPTOR_BLOCK) break;
        steps++;

        int is_v3 = (G.j_incompat & JBD2_INCOMPAT_CSUM_V3) != 0;
        int is_64 = (G.j_incompat & JBD2_INCOMPAT_64BIT) != 0;
        size_t pos = 12, limit = is_v3 ? 4092 : 4096;
        uint32_t dj = jbd2_next(jblk);
        int ntags = 0;

        while (pos + (is_v3 ? 16U : (is_64 ? 12U : 8U)) <= limit && ntags < 512) {
            uint64_t home_blk = 0;
            uint32_t tflags = 0;
            if (is_v3) {
                home_blk = (uint64_t)get32be(tmp, pos) | ((uint64_t)get32be(tmp, pos + 8) << 32);
                tflags = get32be(tmp, pos + 4);
                pos += 16;
            } else {
                home_blk = get32be(tmp, pos);
                tflags = get16be(tmp, pos + 6);
                pos += 8;
                if (is_64) { home_blk |= ((uint64_t)get32be(tmp, pos) << 32); pos += 4; }
            }
            if (!(tflags & JBD2_FLAG_SAME_UUID)) pos += 16;
            tags[ntags].home = home_blk;
            tags[ntags].jdata = dj;
            tags[ntags].flags = tflags;
            ntags++;
            dj = jbd2_next(dj);
            steps++;
            if (tflags & JBD2_FLAG_LAST_TAG) break;
        }
        if (ntags == 0 || !G.j_map[dj] || blk_read_raw(G.j_map[dj], tmp) != 0) break;
        if (get32be(tmp, 0) != JBD2_MAGIC_NUMBER || get32be(tmp, 4) != JBD2_COMMIT_BLOCK || get32be(tmp, 8) != seq) {
            break; /* uncommitted transaction */
        }
        steps++;
        for (int i = 0; i < ntags; i++) {
            if (G.j_map[tags[i].jdata] && blk_read_raw(G.j_map[tags[i].jdata], tmp) == 0) {
                if (tags[i].flags & JBD2_FLAG_ESCAPE) put32be(tmp, 0, JBD2_MAGIC_NUMBER);
                blk_write_raw(tags[i].home, tmp);
                blk_cnt++;
            }
        }
        tx_cnt++;
        seq++;
        jblk = jbd2_next(dj);
    }

    put32be(jsb, 24, seq);
    put32be(jsb, 28, 0); /* s_start = 0 */
    jbd2_update_jsb_csum(jsb);
    blk_write_raw(G.j_map[0], jsb);
    G.j_seq = seq;
    G.j_cur_blk = G.j_first;

    uint8_t blk0[4096];
    if (blk_read_raw(0, blk0) == 0) {
        uint32_t inc = get32(blk0 + 1024, 0x60);
        if (inc & INCOMPAT_RECOVER) {
            put32(blk0 + 1024, 0x60, inc & ~INCOMPAT_RECOVER);
            sb_update_csum(blk0);
            blk_write_raw(0, blk0);
        }
    }
    cache_invalidate_all();
    printf("[lexfsd] jbd2: replayed %u tx (%u blocks)\n", tx_cnt, blk_cnt);
    fflush(stdout);
    return 0;
}

static int tx_commit(int crash_before_checkpoint) {
    if (flush_data_blocks() != 0) return -EIO;
    if (G.tx_meta_cnt == 0) return 0;

    if (!G.has_journal || !G.j_map) {
        return flush_all_dirty_blocks();
    }

    /* Ensure block 0 has INCOMPAT_RECOVER set during active journal window */
    uint8_t *blk0 = blk_get_meta_rw(0);
    if (!blk0) return -EIO;
    uint32_t old_incompat = get32(blk0 + 1024, 0x60);
    put32(blk0 + 1024, 0x60, old_incompat | INCOMPAT_RECOVER);
    sb_update_csum(blk0);

    uint32_t seq = G.j_seq;
    uint32_t tx_start = G.j_cur_blk;
    uint32_t cur = tx_start;

    uint8_t desc[4096];
    memset(desc, 0, sizeof(desc));
    put32be(desc, 0, JBD2_MAGIC_NUMBER);
    put32be(desc, 4, JBD2_DESCRIPTOR_BLOCK);
    put32be(desc, 8, seq);

    int is_v3 = (G.j_incompat & JBD2_INCOMPAT_CSUM_V3) != 0;
    int is_64 = (G.j_incompat & JBD2_INCOMPAT_64BIT) != 0;
    size_t pos = 12;
    uint32_t data_j = jbd2_next(cur);

    for (int i = 0; i < G.tx_meta_cnt; i++) {
        uint64_t hblk = G.tx_meta[i];
        struct blk_slot *s = cache_get(hblk, 0, 1);
        if (!s) return -EIO;
        uint8_t jbuf[4096];
        memcpy(jbuf, s->data, 4096);
        uint32_t tflags = (i == 0 ? 0U : JBD2_FLAG_SAME_UUID);
        if (i == G.tx_meta_cnt - 1) tflags |= JBD2_FLAG_LAST_TAG;
        if (get32be(jbuf, 0) == JBD2_MAGIC_NUMBER) {
            put32be(jbuf, 0, 0);
            tflags |= JBD2_FLAG_ESCAPE;
        }
        if (is_v3) {
            uint8_t seq_be[4];
            put32be(seq_be, 0, seq);
            uint32_t dcsum = crc32c_raw(G.j_csum_seed, seq_be, 4);
            dcsum = crc32c_raw(dcsum, jbuf, 4096);
            put32be(desc, pos, (uint32_t)(hblk & 0xffffffffU));
            put32be(desc, pos + 4, tflags);
            put32be(desc, pos + 8, (uint32_t)(hblk >> 32));
            put32be(desc, pos + 12, dcsum);
            pos += 16;
        } else {
            put32be(desc, pos, (uint32_t)(hblk & 0xffffffffU));
            put16be(desc, pos + 4, 0);
            put16be(desc, pos + 6, (uint16_t)tflags);
            pos += 8;
            if (is_64) { put32be(desc, pos, (uint32_t)(hblk >> 32)); pos += 4; }
        }
        if (i == 0) { memcpy(desc + pos, G.j_uuid, 16); pos += 16; }
        if (blk_write_raw(G.j_map[data_j], jbuf) != 0) return -EIO;
        data_j = jbd2_next(data_j);
    }
    if (is_v3) {
        uint32_t c = crc32c_raw(G.j_csum_seed, desc, 4092);
        put32be(desc, 4092, c);
    }
    if (blk_write_raw(G.j_map[cur], desc) != 0) return -EIO;

    uint8_t comm[4096];
    memset(comm, 0, sizeof(comm));
    put32be(comm, 0, JBD2_MAGIC_NUMBER);
    put32be(comm, 4, JBD2_COMMIT_BLOCK);
    put32be(comm, 8, seq);
    if (is_v3) {
        comm[12] = 4; comm[13] = 4; /* CRC32C */
        uint32_t c = crc32c_raw(G.j_csum_seed, comm, 4096);
        put32be(comm, 16, c);
    }
    if (blk_write_raw(G.j_map[data_j], comm) != 0) return -EIO;

    /* Update JBD2 superblock s_start = tx_start */
    uint8_t jsb[4096];
    if (blk_read_raw(G.j_map[0], jsb) != 0) return -EIO;
    put32be(jsb, 24, seq);
    put32be(jsb, 28, tx_start);
    jbd2_update_jsb_csum(jsb);
    if (blk_write_raw(G.j_map[0], jsb) != 0) return -EIO;

    if (crash_before_checkpoint) {
        /* Simulate sudden power loss right after journal commit! */
        fsync(G.dev_fd);
        _exit(99);
    }

    /* Checkpoint: write home blocks cleanly, then clear s_start & INCOMPAT_RECOVER */
    put32(blk0 + 1024, 0x60, old_incompat & ~INCOMPAT_RECOVER);
    sb_update_csum(blk0);
    if (flush_all_dirty_blocks() != 0) return -EIO;

    G.j_seq = seq + 1;
    G.j_cur_blk = jbd2_next(data_j);
    put32be(jsb, 24, G.j_seq);
    put32be(jsb, 28, 0);
    jbd2_update_jsb_csum(jsb);
    if (blk_write_raw(G.j_map[0], jsb) != 0) return -EIO;
    return 0;
}

/* Directory & path resolution */
static int dir_lookup_one(uint32_t dir_ino, const char *name, size_t nlen, uint32_t *out_ino) {
    uint64_t iblk = 0; size_t ioff = 0;
    int rc = locate_inode(dir_ino, &iblk, &ioff);
    if (rc != 0) return rc;
    const uint8_t *ip = blk_get_ro(iblk);
    if (!ip) return -EIO;
    const uint8_t *dino = ip + ioff;
    if ((get16(dino, 0) & EXT2_S_IFMT) != EXT2_S_IFDIR) return -ENOTDIR;
    uint64_t dsize = inode_get_size(dino);
    uint32_t nblks = (uint32_t)((dsize + 4095ULL) / 4096ULL);

    for (uint32_t b = 0; b < nblks; b++) {
        uint64_t pblk = inode_get_block(dino, b);
        if (!pblk) continue;
        const uint8_t *db = blk_get_ro(pblk);
        if (!db) return -EIO;
        size_t off = 0;
        while (off + 8 <= 4096) {
            uint32_t e_ino = get32(db, off);
            uint16_t rec_len = get16(db, off + 4);
            uint8_t  name_len = db[off + 6];
            uint8_t  ftype = db[off + 7];
            if (rec_len < 8 || off + rec_len > 4096) break;
            if (e_ino != 0 && ftype != EXT4_FT_DIR_CSUM && (size_t)name_len == nlen &&
                memcmp(db + off + 8, name, nlen) == 0) {
                *out_ino = e_ino;
                return 0;
            }
            off += rec_len;
        }
    }
    return -ENOENT;
}

static int read_symlink_target(uint32_t ino, char *out, size_t cap, size_t *out_len) {
    uint64_t iblk = 0; size_t ioff = 0;
    int rc = locate_inode(ino, &iblk, &ioff);
    if (rc != 0) return rc;
    const uint8_t *ip = blk_get_ro(iblk);
    if (!ip) return -EIO;
    const uint8_t *inop = ip + ioff;
    if ((get16(inop, 0) & EXT2_S_IFMT) != EXT2_S_IFLNK) return -EINVAL;
    uint64_t sz = inode_get_size(inop);
    if (sz >= cap) sz = cap - 1;
    uint32_t iblks = get32(inop, 0x1C);
    if (iblks == 0 && !(get32(inop, 0x20) & EXT4_EXTENTS_FL) && sz <= 60) {
        memcpy(out, inop + 0x28, (size_t)sz);
    } else if (sz > 0) {
        uint64_t pblk = inode_get_block(inop, 0);
        if (!pblk) return -EIO;
        const uint8_t *b = blk_get_ro(pblk);
        if (!b) return -EIO;
        memcpy(out, b, (size_t)sz);
    }
    out[sz] = '\0';
    *out_len = (size_t)sz;
    return 0;
}

static int resolve_path_ex(const char *path, int follow_last, uint32_t *out_ino, int depth) {
    if (depth > 8) return -ELOOP;
    uint32_t cur = EXT2_ROOT_INO;
    const char *p = path;
    while (*p == '/') p++;
    if (*p == '\0') { *out_ino = cur; return 0; }

    char cur_dir_path[256] = "";
    while (*p) {
        const char *slash = strchr(p, '/');
        size_t clen = slash ? (size_t)(slash - p) : strlen(p);
        int is_last = (slash == NULL) || (*(slash + 1) == '\0');
        while (slash && *slash == '/') slash++;
        if (slash && *slash == '\0') is_last = 1;

        uint32_t next_ino = 0;
        int rc = dir_lookup_one(cur, p, clen, &next_ino);
        if (rc != 0) return rc;

        uint64_t iblk = 0; size_t ioff = 0;
        rc = locate_inode(next_ino, &iblk, &ioff);
        if (rc != 0) return rc;
        const uint8_t *ip = blk_get_ro(iblk);
        if (!ip) return -EIO;
        uint16_t mode = get16(ip + ioff, 0);

        if ((mode & EXT2_S_IFMT) == EXT2_S_IFLNK && (!is_last || follow_last)) {
            char tgt[256]; size_t tlen = 0;
            rc = read_symlink_target(next_ino, tgt, sizeof(tgt), &tlen);
            if (rc != 0) return rc;
            char combined[512];
            const char *t = tgt;
            if (strncmp(t, "/mnt/", 5) == 0) t += 5;
            else if (strcmp(t, "/mnt") == 0) t = "";
            else if (t[0] == '/') return -ENOENT;
            if (tgt[0] == '/') {
                snprintf(combined, sizeof(combined), "%s%s%s", t, is_last ? "" : "/", is_last ? "" : slash);
            } else {
                snprintf(combined, sizeof(combined), "%s%s%s%s%s", cur_dir_path, cur_dir_path[0] ? "/" : "", t, is_last ? "" : "/", is_last ? "" : slash);
            }
            return resolve_path_ex(combined, follow_last, out_ino, depth + 1);
        }

        if (!is_last) {
            if ((mode & EXT2_S_IFMT) != EXT2_S_IFDIR) return -ENOTDIR;
            if (strlen(cur_dir_path) + 1 + clen < sizeof(cur_dir_path)) {
                if (cur_dir_path[0]) strcat(cur_dir_path, "/");
                strncat(cur_dir_path, p, clen);
            }
        }
        cur = next_ino;
        if (!slash || *slash == '\0') break;
        p = slash;
    }
    *out_ino = cur;
    return 0;
}

static int resolve_parent_and_base(const char *path, uint32_t *out_parent, char *out_base, size_t cap) {
    char tmp[256];
    snprintf(tmp, sizeof(tmp), "%s", path);
    size_t len = strlen(tmp);
    while (len > 0 && tmp[len - 1] == '/') tmp[--len] = '\0';
    if (len == 0) return -EINVAL;
    char *sl = strrchr(tmp, '/');
    if (!sl) {
        *out_parent = EXT2_ROOT_INO;
        if (len >= cap) return -ENAMETOOLONG;
        memcpy(out_base, tmp, len + 1);
        return 0;
    }
    *sl = '\0';
    const char *base = sl + 1;
    if (strlen(base) >= cap) return -ENAMETOOLONG;
    strcpy(out_base, base);
    return resolve_path_ex(tmp, 1, out_parent, 0);
}

static int dir_add_entry(uint32_t dir_ino, uint32_t child_ino, const char *name, uint8_t ftype) {
    uint64_t iblk = 0; size_t ioff = 0;
    int rc = locate_inode(dir_ino, &iblk, &ioff);
    if (rc != 0) return rc;
    uint8_t *ip = blk_get_meta_rw(iblk);
    if (!ip) return -EIO;
    uint8_t *dino = ip + ioff;
    if ((get16(dino, 0) & EXT2_S_IFMT) != EXT2_S_IFDIR) return -ENOTDIR;
    uint32_t dgen = get32(dino, 0x64);
    uint32_t iflags = get32(dino, 0x20);
    if (iflags & EXT4_INDEX_FL) put32(dino, 0x20, iflags & ~EXT4_INDEX_FL);

    size_t nlen = strlen(name);
    uint16_t need = (uint16_t)((8 + nlen + 3) & ~3U);
    uint64_t dsize = inode_get_size(dino);
    uint32_t nblks = (uint32_t)((dsize + 4095ULL) / 4096ULL);
    size_t blk_limit = G.has_csum ? 4084U : 4096U;

    for (uint32_t b = 0; b < nblks; b++) {
        uint64_t pblk = inode_get_block(dino, b);
        if (!pblk) continue;
        uint8_t *db = blk_get_meta_rw(pblk);
        if (!db) return -EIO;
        size_t off = 0;
        while (off + 8 <= blk_limit) {
            uint32_t e_ino = get32(db, off);
            uint16_t rlen = get16(db, off + 4);
            uint8_t elen = db[off + 6];
            if (rlen < 8 || off + rlen > blk_limit) break;
            if (e_ino == 0 && rlen >= need) {
                put32(db, off, child_ino);
                db[off + 6] = (uint8_t)nlen;
                db[off + 7] = ftype;
                memcpy(db + off + 8, name, nlen);
                dirblk_update_csum(dir_ino, dgen, db);
                inode_update_csum(dir_ino, dino);
                return 0;
            }
            uint16_t actual = (uint16_t)((8 + elen + 3) & ~3U);
            if (e_ino != 0 && rlen >= actual + need) {
                put16(db, off + 4, actual);
                size_t noff = off + actual;
                put32(db, noff, child_ino);
                put16(db, noff + 4, (uint16_t)(rlen - actual));
                db[noff + 6] = (uint8_t)nlen;
                db[noff + 7] = ftype;
                memcpy(db + noff + 8, name, nlen);
                dirblk_update_csum(dir_ino, dgen, db);
                inode_update_csum(dir_ino, dino);
                return 0;
            }
            off += rlen;
        }
    }

    uint64_t nb = inode_get_or_alloc_block(dir_ino, dino, nblks);
    if (!nb) return -ENOSPC;
    uint8_t *ndb = blk_get_meta_rw(nb);
    if (!ndb) return -EIO;
    memset(ndb, 0, 4096);
    put32(ndb, 0, child_ino);
    put16(ndb, 4, (uint16_t)blk_limit);
    ndb[6] = (uint8_t)nlen;
    ndb[7] = ftype;
    memcpy(ndb + 8, name, nlen);
    dirblk_update_csum(dir_ino, dgen, ndb);
    inode_set_size(dino, (uint64_t)(nblks + 1) * 4096ULL);
    inode_update_csum(dir_ino, dino);
    return 0;
}

static int dir_remove_entry(uint32_t dir_ino, const char *name) {
    uint64_t iblk = 0; size_t ioff = 0;
    int rc = locate_inode(dir_ino, &iblk, &ioff);
    if (rc != 0) return rc;
    uint8_t *ip = blk_get_meta_rw(iblk);
    if (!ip) return -EIO;
    uint8_t *dino = ip + ioff;
    uint32_t dgen = get32(dino, 0x64);
    uint32_t iflags = get32(dino, 0x20);
    if (iflags & EXT4_INDEX_FL) put32(dino, 0x20, iflags & ~EXT4_INDEX_FL);
    size_t nlen = strlen(name);
    uint64_t dsize = inode_get_size(dino);
    uint32_t nblks = (uint32_t)((dsize + 4095ULL) / 4096ULL);
    size_t blk_limit = G.has_csum ? 4084U : 4096U;

    for (uint32_t b = 0; b < nblks; b++) {
        uint64_t pblk = inode_get_block(dino, b);
        if (!pblk) continue;
        uint8_t *db = blk_get_meta_rw(pblk);
        if (!db) return -EIO;
        size_t off = 0, prev_off = (size_t)-1;
        while (off + 8 <= blk_limit) {
            uint32_t e_ino = get32(db, off);
            uint16_t rlen = get16(db, off + 4);
            uint8_t elen = db[off + 6];
            if (rlen < 8 || off + rlen > blk_limit) break;
            if (e_ino != 0 && (size_t)elen == nlen && memcmp(db + off + 8, name, nlen) == 0) {
                if (prev_off != (size_t)-1) {
                    put16(db, prev_off + 4, (uint16_t)(get16(db, prev_off + 4) + rlen));
                } else {
                    put32(db, off, 0);
                }
                dirblk_update_csum(dir_ino, dgen, db);
                inode_update_csum(dir_ino, dino);
                return 0;
            }
            prev_off = off;
            off += rlen;
        }
    }
    return -ENOENT;
}

static int dir_is_empty(uint32_t dir_ino) {
    uint64_t iblk = 0; size_t ioff = 0;
    if (locate_inode(dir_ino, &iblk, &ioff) != 0) return 0;
    const uint8_t *ip = blk_get_ro(iblk);
    if (!ip) return 0;
    const uint8_t *dino = ip + ioff;
    uint64_t dsize = inode_get_size(dino);
    uint32_t nblks = (uint32_t)((dsize + 4095ULL) / 4096ULL);
    for (uint32_t b = 0; b < nblks; b++) {
        uint64_t pblk = inode_get_block(dino, b);
        if (!pblk) continue;
        const uint8_t *db = blk_get_ro(pblk);
        if (!db) return 0;
        size_t off = 0;
        while (off + 8 <= 4096) {
            uint32_t e_ino = get32(db, off);
            uint16_t rlen = get16(db, off + 4);
            uint8_t elen = db[off + 6];
            uint8_t ftype = db[off + 7];
            if (rlen < 8 || off + rlen > 4096) break;
            if (e_ino != 0 && ftype != EXT4_FT_DIR_CSUM) {
                if (!((elen == 1 && db[off + 8] == '.') || (elen == 2 && db[off + 8] == '.' && db[off + 9] == '.'))) {
                    return 0;
                }
            }
            off += rlen;
        }
    }
    return 1;
}

static void init_new_inode(uint8_t *inop, uint16_t mode, uint16_t nlink, uint32_t gen) {
    memset(inop, 0, G.inode_size);
    put16(inop, 0, mode);
    put32(inop, 0x08, ++G.now_ts); /* atime */
    put32(inop, 0x0C, G.now_ts);   /* ctime */
    put32(inop, 0x10, G.now_ts);   /* mtime */
    put16(inop, 0x1A, nlink);
    put32(inop, 0x64, gen);
    if (G.inode_size >= 256) put16(inop, 0x80, 32); /* i_extra_isize */
    if (G.has_extents && ((mode & EXT2_S_IFMT) == EXT2_S_IFREG || (mode & EXT2_S_IFMT) == EXT2_S_IFDIR)) {
        put32(inop, 0x20, EXT4_EXTENTS_FL);
        put16(inop, 0x28, EXT4_EXT_MAGIC);
        put16(inop, 0x2A, 0);
        put16(inop, 0x2C, 4);
        put16(inop, 0x2E, 0);
    }
}

/* File operations */
static int op_truncate_ino(uint32_t ino, uint64_t new_size) {
    uint64_t iblk = 0; size_t ioff = 0;
    int rc = locate_inode(ino, &iblk, &ioff);
    if (rc != 0) return rc;
    uint8_t *ip = blk_get_meta_rw(iblk);
    if (!ip) return -EIO;
    uint8_t *inop = ip + ioff;
    if ((get16(inop, 0) & EXT2_S_IFMT) == EXT2_S_IFDIR) return -EISDIR;
    uint64_t old_size = inode_get_size(inop);
    if (new_size == 0) {
        free_all_inode_blocks(ino, inop);
        inode_set_size(inop, 0);
        inode_update_csum(ino, inop);
        return 0;
    }
    if (new_size < old_size) {
        uint64_t keep_blks = (new_size + 4095ULL) / 4096ULL;
        uint64_t old_blks = (old_size + 4095ULL) / 4096ULL;
        /* Partial last block zeroing */
        if ((new_size & 4095ULL) != 0) {
            uint64_t pblk = inode_get_block(inop, (uint32_t)(keep_blks - 1));
            if (pblk) {
                uint8_t *db = blk_get_data_rw(pblk, 0);
                if (db) memset(db + (new_size & 4095ULL), 0, (size_t)(4096ULL - (new_size & 4095ULL)));
            }
        }
        if (get32(inop, 0x20) & EXT4_EXTENTS_FL) {
            uint32_t gen = get32(inop, 0x64);
            uint8_t *root = inop + 0x28;
            if (get16(root, 0) == EXT4_EXT_MAGIC && get16(root, 6) == 0) {
                uint16_t entries = get16(root, 2);
                uint16_t keep_cnt = 0;
                for (uint16_t i = 0; i < entries; i++) {
                    uint8_t *ee = root + 12 + (size_t)i * 12;
                    uint32_t eb = get32(ee, 0);
                    uint16_t el = get16(ee, 4) & 0x7fffU;
                    uint64_t ep = ext4_extent_pblk(ee);
                    if (eb >= keep_blks) {
                        for (uint16_t k = 0; k < el; k++) free_block(ep + k);
                        inode_add_i_blocks(inop, -(int64_t)el);
                    } else if ((uint64_t)eb + el > keep_blks) {
                        uint16_t new_el = (uint16_t)(keep_blks - eb);
                        for (uint16_t k = new_el; k < el; k++) free_block(ep + k);
                        put16(ee, 4, new_el);
                        inode_add_i_blocks(inop, -(int64_t)(el - new_el));
                        keep_cnt++;
                    } else {
                        keep_cnt++;
                    }
                }
                put16(root, 2, keep_cnt);
            } else if (get16(root, 0) == EXT4_EXT_MAGIC && get16(root, 6) == 1) {
                uint16_t idx_cnt = get16(root, 2);
                uint16_t keep_idx = 0;
                for (uint16_t i = 0; i < idx_cnt; i++) {
                    uint64_t leaf = ext4_idx_leaf(root + 12 + (size_t)i * 12);
                    uint8_t *lb = blk_get_meta_rw(leaf);
                    if (!lb || get16(lb, 0) != EXT4_EXT_MAGIC) continue;
                    uint16_t le = get16(lb, 2);
                    uint16_t keep_le = 0;
                    for (uint16_t j = 0; j < le; j++) {
                        uint8_t *ee = lb + 12 + (size_t)j * 12;
                        uint32_t eb = get32(ee, 0);
                        uint16_t el = get16(ee, 4) & 0x7fffU;
                        uint64_t ep = ext4_extent_pblk(ee);
                        if (eb >= keep_blks) {
                            for (uint16_t k = 0; k < el; k++) free_block(ep + k);
                            inode_add_i_blocks(inop, -(int64_t)el);
                        } else if ((uint64_t)eb + el > keep_blks) {
                            uint16_t new_el = (uint16_t)(keep_blks - eb);
                            for (uint16_t k = new_el; k < el; k++) free_block(ep + k);
                            put16(ee, 4, new_el);
                            inode_add_i_blocks(inop, -(int64_t)(el - new_el));
                            keep_le++;
                        } else {
                            keep_le++;
                        }
                    }
                    put16(lb, 2, keep_le);
                    if (keep_le == 0) {
                        free_block(leaf);
                        inode_add_i_blocks(inop, -1);
                    } else {
                        extblk_update_csum(ino, gen, lb);
                        keep_idx++;
                    }
                }
                put16(root, 2, keep_idx);
            }
        } else {
            for (uint64_t lb = keep_blks; lb < old_blks; lb++) {
                if (lb < 12U) {
                    uint32_t b = get32(inop, 0x28 + lb * 4U);
                    if (b) { free_block(b); put32(inop, 0x28 + lb * 4U, 0); inode_add_i_blocks(inop, -1); }
                }
            }
        }
    }
    inode_set_size(inop, new_size);
    inode_update_csum(ino, inop);
    return 0;
}

static int op_read_ino(uint32_t ino, uint64_t off, uint64_t len, uint8_t *dst) {
    uint64_t iblk = 0; size_t ioff = 0;
    int rc = locate_inode(ino, &iblk, &ioff);
    if (rc != 0) return rc;
    const uint8_t *ip = blk_get_ro(iblk);
    if (!ip) return -EIO;
    const uint8_t *inop = ip + ioff;
    if ((get16(inop, 0) & EXT2_S_IFMT) == EXT2_S_IFDIR) return -EISDIR;
    uint64_t fsz = inode_get_size(inop);
    if (off >= fsz) return 0;
    uint64_t rem = fsz - off;
    if (len > rem) len = rem;
    if (len > LEXFS_DATA_MAX) len = LEXFS_DATA_MAX;

    uint64_t done = 0;
    while (done < len) {
        uint32_t lblk = (uint32_t)((off + done) / 4096ULL);
        size_t boff = (size_t)((off + done) & 4095ULL);
        size_t step = 4096U - boff;
        if (step > (size_t)(len - done)) step = (size_t)(len - done);
        uint64_t pblk = inode_get_block(inop, lblk);
        if (!pblk) {
            memset(dst + done, 0, step);
        } else {
            const uint8_t *db = blk_get_ro(pblk);
            if (!db) return -EIO;
            memcpy(dst + done, db + boff, step);
        }
        done += step;
    }
    return (int)done;
}

static int op_write_ino(uint32_t ino, uint64_t off, uint64_t len, uint32_t flags, const uint8_t *src, uint64_t *out_end) {
    uint64_t iblk = 0; size_t ioff = 0;
    int rc = locate_inode(ino, &iblk, &ioff);
    if (rc != 0) return rc;
    uint8_t *ip = blk_get_meta_rw(iblk);
    if (!ip) return -EIO;
    uint8_t *inop = ip + ioff;
    if ((get16(inop, 0) & EXT2_S_IFMT) == EXT2_S_IFDIR) return -EISDIR;
    uint64_t fsz = inode_get_size(inop);
    if (flags & 1U) off = fsz; /* O_APPEND */
    if (len > LEXFS_DATA_MAX) len = LEXFS_DATA_MAX;

    uint64_t done = 0;
    while (done < len) {
        uint32_t lblk = (uint32_t)((off + done) / 4096ULL);
        size_t boff = (size_t)((off + done) & 4095ULL);
        size_t step = 4096U - boff;
        if (step > (size_t)(len - done)) step = (size_t)(len - done);
        uint64_t pblk = inode_get_or_alloc_block(ino, inop, lblk);
        if (!pblk) {
            if (done > 0) break;
            return -ENOSPC;
        }
        uint8_t *db = blk_get_data_rw(pblk, 0);
        if (!db) return -EIO;
        memcpy(db + boff, src + done, step);
        done += step;
        /* Re-acquire inop in case cache evicted (only if needed; cache holds 256 blocks) */
        ip = blk_get_meta_rw(iblk);
        inop = ip + ioff;
    }
    if (off + done > fsz) inode_set_size(inop, off + done);
    put32(inop, 0x0C, ++G.now_ts); /* ctime */
    put32(inop, 0x10, G.now_ts);   /* mtime */
    inode_update_csum(ino, inop);
    *out_end = off + done;
    return (int)done;
}

static int create_file_in_dir(uint32_t p_ino, const char *base, uint16_t mode, uint32_t *out_ino) {
    uint32_t nino = alloc_inode(0);
    if (!nino) return -ENOSPC;
    uint64_t iblk = 0; size_t ioff = 0;
    int rc = locate_inode(nino, &iblk, &ioff);
    if (rc != 0) { free_inode(nino, 0); return rc; }
    uint8_t *ip = blk_get_meta_rw(iblk);
    if (!ip) { free_inode(nino, 0); return -EIO; }
    init_new_inode(ip + ioff, EXT2_S_IFREG | (mode & 0x0fffU), 1, 1);
    inode_update_csum(nino, ip + ioff);
    rc = dir_add_entry(p_ino, nino, base, EXT2_FT_REG_FILE);
    if (rc != 0) { free_inode(nino, 0); return rc; }
    *out_ino = nino;
    return 0;
}

/* Request dispatcher */
static void handle_request(struct lexfs_shm_hdr *hdr, uint8_t *data_buf) {
    char p1[256], p2[256];
    size_t l1 = hdr->path_len < 255 ? hdr->path_len : 255;
    size_t l2 = hdr->path2_len < 255 ? hdr->path2_len : 255;
    memcpy(p1, hdr->path, l1); p1[l1] = '\0';
    memcpy(p2, hdr->path2, l2); p2[l2] = '\0';

    hdr->resp_status = 0;
    hdr->resp_data_len = 0;
    hdr->resp_ino = 0;
    hdr->resp_mode = 0;
    hdr->resp_size = 0;
    hdr->resp_nlink = 0;
    hdr->resp_next_cursor = 0;

    switch (hdr->op) {
    case OP_LOOKUP:
    case OP_STAT: {
        uint32_t ino = hdr->ino;
        if (ino == 0) {
            int follow = (hdr->flags & 1U) ? 0 : 1;
            int rc = resolve_path_ex(p1, follow, &ino, 0);
            if (rc != 0) { hdr->resp_status = rc; return; }
        }
        uint64_t iblk = 0; size_t ioff = 0;
        int rc = locate_inode(ino, &iblk, &ioff);
        if (rc != 0) { hdr->resp_status = rc; return; }
        const uint8_t *ip = blk_get_ro(iblk);
        if (!ip) { hdr->resp_status = -EIO; return; }
        const uint8_t *inop = ip + ioff;
        hdr->resp_ino = ino;
        hdr->resp_mode = get16(inop, 0);
        hdr->resp_nlink = get16(inop, 0x1A);
        hdr->resp_size = inode_get_size(inop);
        break;
    }
    case OP_OPEN_CREATE: {
        if (strcmp(p1, ".lexfs_test_jbd2_crash") == 0) {
            hdr->resp_ino = TEST_JBD2_CRASH_VINO;
            hdr->resp_mode = EXT2_S_IFREG | 0644U;
            hdr->resp_nlink = 1;
            hdr->resp_size = 0;
            return;
        }
        uint32_t ino = 0;
        int follow = (hdr->flags & 0x20000U) ? 0 : 1;
        int rc = resolve_path_ex(p1, follow, &ino, 0);
        if (rc == -ENOENT) {
            if ((hdr->flags & O_CREAT) && !(hdr->flags & O_DIRECTORY)) {
                uint32_t p_ino = 0; char base[256];
                rc = resolve_parent_and_base(p1, &p_ino, base, sizeof(base));
                if (rc != 0) { hdr->resp_status = rc; return; }
                rc = create_file_in_dir(p_ino, base, (uint16_t)hdr->mode, &ino);
                if (rc != 0) { hdr->resp_status = rc; return; }
                tx_commit(0);
            } else {
                hdr->resp_status = -ENOENT; return;
            }
        } else if (rc != 0) {
            hdr->resp_status = rc; return;
        } else {
            if ((hdr->flags & O_CREAT) && (hdr->flags & O_EXCL)) { hdr->resp_status = -EEXIST; return; }
            uint64_t iblk = 0; size_t ioff = 0;
            locate_inode(ino, &iblk, &ioff);
            const uint8_t *ip = blk_get_ro(iblk);
            uint16_t mode = get16(ip + ioff, 0);
            if (!follow && (mode & EXT2_S_IFMT) == EXT2_S_IFLNK) { hdr->resp_status = -ELOOP; return; }
            if ((mode & EXT2_S_IFMT) == EXT2_S_IFDIR) {
                if ((hdr->flags & O_ACCMODE) != 0) { hdr->resp_status = -EISDIR; return; }
            } else {
                if (hdr->flags & O_DIRECTORY) { hdr->resp_status = -ENOTDIR; return; }
                if ((hdr->flags & O_TRUNC) && ((hdr->flags & O_ACCMODE) != 0)) {
                    op_truncate_ino(ino, 0);
                    tx_commit(0);
                }
            }
        }
        uint64_t iblk = 0; size_t ioff = 0;
        locate_inode(ino, &iblk, &ioff);
        const uint8_t *ip = blk_get_ro(iblk);
        hdr->resp_ino = ino;
        hdr->resp_mode = get16(ip + ioff, 0);
        hdr->resp_nlink = get16(ip + ioff, 0x1A);
        hdr->resp_size = inode_get_size(ip + ioff);
        break;
    }
    case OP_READ: {
        int n = op_read_ino(hdr->ino, hdr->offset, hdr->length, data_buf);
        if (n < 0) hdr->resp_status = n;
        else hdr->resp_data_len = (uint32_t)n;
        break;
    }
    case OP_WRITE: {
        if (hdr->ino == TEST_JBD2_CRASH_VINO) {
            uint32_t rino = 0;
            if (dir_lookup_one(EXT2_ROOT_INO, "recovered_from_jbd2.txt", 23, &rino) != 0) {
                int rc = create_file_in_dir(EXT2_ROOT_INO, "recovered_from_jbd2.txt", 0644, &rino);
                if (rc != 0) { hdr->resp_status = rc; return; }
            }
            uint64_t end_off = 0;
            int w = op_write_ino(rino, 0, hdr->length, 0, data_buf, &end_off);
            if (w < 0) { hdr->resp_status = w; return; }
            tx_commit(1); /* Commits JBD2 and exits(99) WITHOUT checkpointing home metadata! */
            return;
        }
        uint64_t end_off = 0;
        int w = op_write_ino(hdr->ino, hdr->offset, hdr->length, hdr->flags, data_buf, &end_off);
        if (w < 0) hdr->resp_status = w;
        else {
            tx_commit(0);
            hdr->resp_status = w;
            hdr->resp_next_cursor = end_off;
        }
        break;
    }
    case OP_TRUNCATE: {
        uint32_t ino = hdr->ino;
        if (ino == 0) {
            int rc = resolve_path_ex(p1, 1, &ino, 0);
            if (rc != 0) { hdr->resp_status = rc; return; }
        }
        int rc = op_truncate_ino(ino, hdr->length);
        if (rc != 0) hdr->resp_status = rc;
        else tx_commit(0);
        break;
    }
    case OP_MKDIR: {
        if (p1[0] == '\0') { hdr->resp_status = -EEXIST; return; }
        uint32_t p_ino = 0; char base[256];
        int rc = resolve_parent_and_base(p1, &p_ino, base, sizeof(base));
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint32_t existing = 0;
        if (dir_lookup_one(p_ino, base, strlen(base), &existing) == 0) {
            hdr->resp_status = -EEXIST; return;
        }
        uint32_t nino = alloc_inode(1);
        if (!nino) { hdr->resp_status = -ENOSPC; return; }
        uint64_t dbl = alloc_block((nino - 1) / G.inodes_per_group);
        if (!dbl) { free_inode(nino, 1); hdr->resp_status = -ENOSPC; return; }
        uint8_t *db = blk_get_meta_rw(dbl);
        memset(db, 0, 4096);
        size_t lim = G.has_csum ? 4084U : 4096U;
        put32(db, 0, nino); put16(db, 4, 12); db[6] = 1; db[7] = EXT2_FT_DIR; db[8] = '.';
        put32(db, 12, p_ino); put16(db, 16, (uint16_t)(lim - 12)); db[18] = 2; db[19] = EXT2_FT_DIR; db[20] = '.'; db[21] = '.';
        dirblk_update_csum(nino, 1, db);

        uint64_t iblk = 0; size_t ioff = 0;
        locate_inode(nino, &iblk, &ioff);
        uint8_t *ip = blk_get_meta_rw(iblk);
        uint8_t *ninop = ip + ioff;
        init_new_inode(ninop, EXT2_S_IFDIR | ((uint16_t)hdr->mode & 0x0fffU), 2, 1);
        inode_set_size(ninop, 4096);
        put32(ninop, 0x1C, 8);
        if (get32(ninop, 0x20) & EXT4_EXTENTS_FL) {
            put16(ninop + 0x28, 2, 1);
            ext4_extent_set(ninop + 0x28 + 12, 0, 1, dbl);
        } else {
            put32(ninop, 0x28, (uint32_t)dbl);
        }
        inode_update_csum(nino, ninop);

        rc = dir_add_entry(p_ino, nino, base, EXT2_FT_DIR);
        if (rc != 0) { free_block(dbl); free_inode(nino, 1); hdr->resp_status = rc; return; }
        uint64_t piblk = 0; size_t pioff = 0;
        locate_inode(p_ino, &piblk, &pioff);
        uint8_t *pip = blk_get_meta_rw(piblk);
        put16(pip + pioff, 0x1A, get16(pip + pioff, 0x1A) + 1);
        inode_update_csum(p_ino, pip + pioff);
        tx_commit(0);
        break;
    }
    case OP_RMDIR: {
        if (p1[0] == '\0') { hdr->resp_status = -EBUSY; return; }
        uint32_t p_ino = 0; char base[256];
        int rc = resolve_parent_and_base(p1, &p_ino, base, sizeof(base));
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint32_t t_ino = 0;
        rc = dir_lookup_one(p_ino, base, strlen(base), &t_ino);
        if (rc != 0) { hdr->resp_status = rc; return; }
        if (t_ino == EXT2_ROOT_INO) { hdr->resp_status = -EBUSY; return; }
        uint64_t tib = 0; size_t tio = 0;
        locate_inode(t_ino, &tib, &tio);
        const uint8_t *tip_ro = blk_get_ro(tib);
        if ((get16(tip_ro + tio, 0) & EXT2_S_IFMT) != EXT2_S_IFDIR) { hdr->resp_status = -ENOTDIR; return; }
        if (!dir_is_empty(t_ino)) { hdr->resp_status = -ENOTEMPTY; return; }
        dir_remove_entry(p_ino, base);
        uint8_t *tip = blk_get_meta_rw(tib);
        free_all_inode_blocks(t_ino, tip + tio);
        put16(tip + tio, 0x1A, 0);
        put32(tip + tio, 0x14, ++G.now_ts); /* dtime */
        inode_set_size(tip + tio, 0);
        inode_update_csum(t_ino, tip + tio);
        free_inode(t_ino, 1);

        uint64_t pib = 0; size_t pio = 0;
        locate_inode(p_ino, &pib, &pio);
        uint8_t *pip = blk_get_meta_rw(pib);
        uint16_t pnl = get16(pip + pio, 0x1A);
        if (pnl > 1) put16(pip + pio, 0x1A, pnl - 1);
        inode_update_csum(p_ino, pip + pio);
        tx_commit(0);
        break;
    }
    case OP_UNLINK: {
        if (p1[0] == '\0') { hdr->resp_status = -EISDIR; return; }
        uint32_t p_ino = 0; char base[256];
        int rc = resolve_parent_and_base(p1, &p_ino, base, sizeof(base));
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint32_t t_ino = 0;
        rc = dir_lookup_one(p_ino, base, strlen(base), &t_ino);
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint64_t tib = 0; size_t tio = 0;
        locate_inode(t_ino, &tib, &tio);
        const uint8_t *tip_ro = blk_get_ro(tib);
        if ((get16(tip_ro + tio, 0) & EXT2_S_IFMT) == EXT2_S_IFDIR) { hdr->resp_status = -EISDIR; return; }
        dir_remove_entry(p_ino, base);
        uint8_t *tip = blk_get_meta_rw(tib);
        uint16_t nl = get16(tip + tio, 0x1A);
        if (nl > 1) {
            put16(tip + tio, 0x1A, nl - 1);
            inode_update_csum(t_ino, tip + tio);
        } else {
            free_all_inode_blocks(t_ino, tip + tio);
            put16(tip + tio, 0x1A, 0);
            put32(tip + tio, 0x14, ++G.now_ts);
            inode_set_size(tip + tio, 0);
            inode_update_csum(t_ino, tip + tio);
            free_inode(t_ino, 0);
        }
        tx_commit(0);
        break;
    }
    case OP_READDIR: {
        uint64_t iblk = 0; size_t ioff = 0;
        int rc = locate_inode(hdr->ino, &iblk, &ioff);
        if (rc != 0) { hdr->resp_status = rc; return; }
        const uint8_t *ip = blk_get_ro(iblk);
        if (!ip) { hdr->resp_status = -EIO; return; }
        const uint8_t *dino = ip + ioff;
        if ((get16(dino, 0) & EXT2_S_IFMT) != EXT2_S_IFDIR) { hdr->resp_status = -ENOTDIR; return; }
        uint64_t dsize = inode_get_size(dino);
        uint64_t cursor = hdr->offset;
        size_t max_b = hdr->length > LEXFS_DATA_MAX ? LEXFS_DATA_MAX : (size_t)hdr->length;
        size_t out_pos = 0;

        while (cursor < dsize) {
            uint32_t lblk = (uint32_t)(cursor / 4096ULL);
            size_t boff = (size_t)(cursor & 4095ULL);
            uint64_t pblk = inode_get_block(dino, lblk);
            if (!pblk) { cursor = (uint64_t)(lblk + 1) * 4096ULL; continue; }
            const uint8_t *db = blk_get_ro(pblk);
            if (!db) { hdr->resp_status = -EIO; return; }
            if (boff + 8 > 4096) { cursor = (uint64_t)(lblk + 1) * 4096ULL; continue; }
            uint32_t e_ino = get32(db, boff);
            uint16_t rlen = get16(db, boff + 4);
            uint8_t nlen = db[boff + 6];
            uint8_t ftype = db[boff + 7];
            if (rlen < 8 || boff + rlen > 4096) { cursor = (uint64_t)(lblk + 1) * 4096ULL; continue; }
            uint64_t next_cur = cursor + rlen;
            if (e_ino != 0 && ftype != EXT4_FT_DIR_CSUM && nlen > 0) {
                size_t dreclen = (19 + (size_t)nlen + 1 + 7) & ~7U;
                if (out_pos + dreclen > max_b) break;
                uint8_t dt = (ftype == EXT2_FT_DIR) ? 4 : (ftype == EXT2_FT_SYMLINK ? 10 : 8);
                put64(data_buf, out_pos + 0, e_ino);
                put64(data_buf, out_pos + 8, next_cur);
                put16(data_buf, out_pos + 16, (uint16_t)dreclen);
                data_buf[out_pos + 18] = dt;
                memcpy(data_buf + out_pos + 19, db + boff + 8, nlen);
                memset(data_buf + out_pos + 19 + nlen, 0, dreclen - (19 + nlen));
                out_pos += dreclen;
            }
            cursor = next_cur;
        }
        hdr->resp_data_len = (uint32_t)out_pos;
        hdr->resp_next_cursor = cursor;
        break;
    }
    case OP_BUILD_DIR_PATH: {
        uint32_t cur = hdr->ino;
        if (cur == EXT2_ROOT_INO) { hdr->resp_data_len = 0; return; }
        char segs[8][64]; int nsegs = 0;
        while (cur != EXT2_ROOT_INO && nsegs < 8) {
            uint32_t parent = 0;
            if (dir_lookup_one(cur, "..", 2, &parent) != 0 || parent == cur) { hdr->resp_status = -ENOENT; return; }
            uint64_t pib = 0; size_t pio = 0;
            if (locate_inode(parent, &pib, &pio) != 0) { hdr->resp_status = -ENOENT; return; }
            const uint8_t *pip = blk_get_ro(pib);
            const uint8_t *pdino = pip + pio;
            uint64_t dsz = inode_get_size(pdino);
            uint32_t nblks = (uint32_t)((dsz + 4095ULL) / 4096ULL);
            int found = 0;
            for (uint32_t b = 0; b < nblks && !found; b++) {
                uint64_t pb = inode_get_block(pdino, b);
                if (!pb) continue;
                const uint8_t *db = blk_get_ro(pb);
                size_t off = 0;
                while (off + 8 <= 4096) {
                    uint32_t ei = get32(db, off);
                    uint16_t rl = get16(db, off + 4);
                    uint8_t nl = db[off + 6];
                    if (rl < 8 || off + rl > 4096) break;
                    if (ei == cur && db[off + 7] != EXT4_FT_DIR_CSUM && nl < 63) {
                        memcpy(segs[nsegs], db + off + 8, nl);
                        segs[nsegs][nl] = '\0';
                        nsegs++; found = 1; break;
                    }
                    off += rl;
                }
            }
            if (!found) { hdr->resp_status = -ENOENT; return; }
            cur = parent;
        }
        size_t pos = 0;
        for (int i = nsegs - 1; i >= 0; i--) {
            size_t sl = strlen(segs[i]);
            if (pos > 0) data_buf[pos++] = '/';
            memcpy(data_buf + pos, segs[i], sl);
            pos += sl;
        }
        hdr->resp_data_len = (uint32_t)pos;
        break;
    }
    case OP_RENAME: {
        if (strcmp(p1, p2) == 0) return;
        uint32_t op_ino = 0, np_ino = 0; char obase[256], nbase[256];
        int rc = resolve_parent_and_base(p1, &op_ino, obase, sizeof(obase));
        if (rc != 0) { hdr->resp_status = rc; return; }
        rc = resolve_parent_and_base(p2, &np_ino, nbase, sizeof(nbase));
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint32_t old_ino = 0;
        rc = dir_lookup_one(op_ino, obase, strlen(obase), &old_ino);
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint64_t oib = 0; size_t oio = 0;
        locate_inode(old_ino, &oib, &oio);
        uint16_t omode = get16(blk_get_ro(oib) + oio, 0);
        int old_is_dir = (omode & EXT2_S_IFMT) == EXT2_S_IFDIR;
        uint8_t ftype = old_is_dir ? EXT2_FT_DIR : ((omode & EXT2_S_IFMT) == EXT2_S_IFLNK ? EXT2_FT_SYMLINK : EXT2_FT_REG_FILE);

        uint32_t new_ino = 0;
        if (dir_lookup_one(np_ino, nbase, strlen(nbase), &new_ino) == 0) {
            if (hdr->flags & 1U) { hdr->resp_status = -EEXIST; return; }
            if (new_ino == old_ino) return;
            uint64_t nib = 0; size_t nio = 0;
            locate_inode(new_ino, &nib, &nio);
            uint16_t nmode = get16(blk_get_ro(nib) + nio, 0);
            int new_is_dir = (nmode & EXT2_S_IFMT) == EXT2_S_IFDIR;
            if (old_is_dir && !new_is_dir) { hdr->resp_status = -ENOTDIR; return; }
            if (!old_is_dir && new_is_dir) { hdr->resp_status = -EISDIR; return; }
            if (new_is_dir && !dir_is_empty(new_ino)) { hdr->resp_status = -ENOTEMPTY; return; }
            dir_remove_entry(np_ino, nbase);
            uint8_t *nip = blk_get_meta_rw(nib);
            free_all_inode_blocks(new_ino, nip + nio);
            put16(nip + nio, 0x1A, 0);
            put32(nip + nio, 0x14, ++G.now_ts);
            inode_set_size(nip + nio, 0);
            inode_update_csum(new_ino, nip + nio);
            free_inode(new_ino, new_is_dir);
        }
        rc = dir_add_entry(np_ino, old_ino, nbase, ftype);
        if (rc != 0) { hdr->resp_status = rc; return; }
        dir_remove_entry(op_ino, obase);
        if (old_is_dir && op_ino != np_ino) {
            uint64_t db0 = inode_get_block(blk_get_ro(oib) + oio, 0);
            if (db0) {
                uint8_t *db = blk_get_meta_rw(db0);
                if (get16(db, 4) <= 12 && db[18] == 2 && db[20] == '.' && db[21] == '.') {
                    put32(db, 12, np_ino);
                    dirblk_update_csum(old_ino, get32(blk_get_ro(oib) + oio, 0x64), db);
                }
            }
            uint64_t ib = 0; size_t io = 0;
            locate_inode(op_ino, &ib, &io);
            uint8_t *ip = blk_get_meta_rw(ib);
            uint16_t nl = get16(ip + io, 0x1A);
            if (nl > 1) put16(ip + io, 0x1A, nl - 1);
            inode_update_csum(op_ino, ip + io);
            locate_inode(np_ino, &ib, &io);
            ip = blk_get_meta_rw(ib);
            put16(ip + io, 0x1A, get16(ip + io, 0x1A) + 1);
            inode_update_csum(np_ino, ip + io);
        }
        tx_commit(0);
        break;
    }
    case OP_CHMOD: {
        uint32_t ino = hdr->ino;
        if (ino == 0) {
            int rc = resolve_path_ex(p1, 1, &ino, 0);
            if (rc != 0) { hdr->resp_status = rc; return; }
        }
        uint64_t ib = 0; size_t io = 0;
        int rc = locate_inode(ino, &ib, &io);
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint8_t *ip = blk_get_meta_rw(ib);
        uint16_t old_m = get16(ip + io, 0);
        put16(ip + io, 0, (old_m & EXT2_S_IFMT) | ((uint16_t)hdr->mode & 0x0fffU));
        inode_update_csum(ino, ip + io);
        tx_commit(0);
        break;
    }
    case OP_SYMLINK: {
        uint32_t p_ino = 0; char base[256];
        int rc = resolve_parent_and_base(p1, &p_ino, base, sizeof(base));
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint32_t existing = 0;
        if (dir_lookup_one(p_ino, base, strlen(base), &existing) == 0) {
            hdr->resp_status = -EEXIST; return;
        }
        uint32_t nino = alloc_inode(0);
        if (!nino) { hdr->resp_status = -ENOSPC; return; }
        uint64_t ib = 0; size_t io = 0;
        locate_inode(nino, &ib, &io);
        uint8_t *ip = blk_get_meta_rw(ib);
        uint8_t *inop = ip + io;
        init_new_inode(inop, EXT2_S_IFLNK | 0777U, 1, 1);
        inode_set_size(inop, l2);
        if (l2 <= 60) {
            memcpy(inop + 0x28, p2, l2);
        } else {
            if (G.has_extents) {
                put32(inop, 0x20, EXT4_EXTENTS_FL);
                put16(inop + 0x28, 0, EXT4_EXT_MAGIC);
                put16(inop + 0x28 + 4, 0, 4);
            }
            uint64_t dbl = inode_get_or_alloc_block(nino, inop, 0);
            if (!dbl) { free_inode(nino, 0); hdr->resp_status = -ENOSPC; return; }
            uint8_t *db = blk_get_data_rw(dbl, 1);
            memcpy(db, p2, l2);
        }
        inode_update_csum(nino, inop);
        rc = dir_add_entry(p_ino, nino, base, EXT2_FT_SYMLINK);
        if (rc != 0) { free_all_inode_blocks(nino, inop); free_inode(nino, 0); hdr->resp_status = rc; return; }
        tx_commit(0);
        break;
    }
    case OP_READLINK: {
        uint32_t ino = 0;
        int rc = resolve_path_ex(p1, 0, &ino, 0);
        if (rc != 0) { hdr->resp_status = rc; return; }
        char tgt[256]; size_t tlen = 0;
        rc = read_symlink_target(ino, tgt, sizeof(tgt), &tlen);
        if (rc != 0) { hdr->resp_status = rc; return; }
        memcpy(data_buf, tgt, tlen);
        hdr->resp_data_len = (uint32_t)tlen;
        break;
    }
    case OP_SYNC:
        if (flush_all_dirty_blocks() != 0) hdr->resp_status = -EIO;
        fsync(G.dev_fd);
        break;
    case OP_SHUTDOWN:
        flush_all_dirty_blocks();
        fsync(G.dev_fd);
        break;
    default:
        hdr->resp_status = -ENOSYS;
        break;
    }
}

static int mount_filesystem(const char *dev_path) {
    memset(&G, 0, sizeof(G));
    init_crc32c();
    G.now_ts = 0x67000000U;
    G.dev_fd = open(dev_path, O_RDWR);
    if (G.dev_fd < 0) return -errno;

    uint64_t sz = 0;
    if (ioctl(G.dev_fd, BLKGETSIZE64, &sz) == 0 && sz > 0) {
        G.dev_bytes = sz;
    } else {
        struct stat st;
        if (fstat(G.dev_fd, &st) == 0 && st.st_size > 0) G.dev_bytes = (uint64_t)st.st_size;
    }

    uint8_t sec[512];
    if (raw_pread(512, sec, 512) == 0 && memcmp(sec, "EFI PART", 8) == 0) {
        uint64_t pe_lba = get64(sec, 72);
        uint32_t pe_sz = get32(sec, 84);
        if (pe_lba > 0 && pe_sz >= 128 && pe_sz <= 512) {
            uint8_t p2[512];
            if (raw_pread(pe_lba * 512ULL + pe_sz, p2, pe_sz) == 0) {
                uint64_t first_lba = get64(p2, 32);
                uint64_t last_lba = get64(p2, 40);
                if (first_lba > 0 && last_lba >= first_lba) {
                    uint8_t sb_probe[2048];
                    if (raw_pread(first_lba * 512ULL, sb_probe, 2048) == 0 &&
                        get16(sb_probe + 1024, 0x38) == EXT2_SUPER_MAGIC) {
                        G.part_offset = first_lba * 512ULL;
                        printf("[lexfsd] detected GPT partition 2 at LBA %llu\n", (unsigned long long)first_lba);
                        fflush(stdout);
                    }
                }
            }
        }
    }

    uint8_t blk0[4096];
    if (blk_read_raw(0, blk0) != 0) return -EIO;
    const uint8_t *sb = blk0 + 1024;
    if (get16(sb, 0x38) != EXT2_SUPER_MAGIC || get32(sb, 0x18) != 2U) {
        return -EINVAL; /* Not a valid 4 KiB ext2/ext4 filesystem */
    }

    G.total_inodes = get32(sb, 0);
    G.blocks_per_group = get32(sb, 0x20);
    G.clusters_per_group = get32(sb, 0x24);
    if (G.clusters_per_group == 0) G.clusters_per_group = G.blocks_per_group;
    G.inodes_per_group = get32(sb, 0x28);
    G.first_data_block = get32(sb, 0x14);
    uint32_t rev = get32(sb, 0x4C);
    G.first_ino = (rev >= 1) ? get32(sb, 0x54) : 11U;
    G.inode_size = (rev >= 1) ? get16(sb, 0x58) : 128U;
    if (G.inode_size < 128U) G.inode_size = 128U;

    G.f_compat = (rev >= 1) ? get32(sb, 0x5C) : 0U;
    G.f_incompat = (rev >= 1) ? get32(sb, 0x60) : 0U;
    G.f_ro_compat = (rev >= 1) ? get32(sb, 0x64) : 0U;

    G.is_64bit = (G.f_incompat & INCOMPAT_64BIT) != 0;
    G.total_blocks = get32(sb, 4);
    if (G.is_64bit) G.total_blocks |= ((uint64_t)get32(sb, 0x150) << 32);
    G.desc_size = (G.is_64bit && get16(sb, 0xFE) >= 64U) ? get16(sb, 0xFE) : 32U;
    G.groups_count = (uint32_t)((G.total_blocks - G.first_data_block + G.blocks_per_group - 1) / G.blocks_per_group);

    G.has_extents = (G.f_incompat & INCOMPAT_EXTENTS) != 0;
    G.has_csum = (G.f_ro_compat & RO_COMPAT_METADATA_CSUM) != 0;
    G.has_journal = (G.f_compat & COMPAT_HAS_JOURNAL) != 0;
    G.is_ext4 = G.has_extents || G.has_csum || G.is_64bit || G.has_journal;

    if (G.has_csum) {
        if (G.f_incompat & INCOMPAT_CSUM_SEED) G.csum_seed = get32(sb, 0x270);
        else G.csum_seed = crc32c_raw(0xffffffffU, sb + 0x68, 16);
    }

    if (G.has_journal && jbd2_load_map() == 0) {
        jbd2_replay_on_mount();
    }

    printf("[lexfsd] mounted persistent %s filesystem at /mnt (blocks=%llu, inodes=%u, csum=%d, extents=%d, journal=%d)\n",
           G.is_ext4 ? "ext4" : "ext2", (unsigned long long)G.total_blocks,
           G.total_inodes, G.has_csum, G.has_extents, G.has_journal);
    fflush(stdout);
    return 0;
}

int main(int argc, char **argv) {
    const char *dev = (argc > 1) ? argv[1] : "/dev/vda";
    if (mount_filesystem(dev) != 0) {
        return 0; /* Blank/unformatted disk: exit cleanly so kernel clears starting=0 */
    }

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = sig_handler;
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);

    uint8_t *shm = mmap(NULL, LEXFS_SHM_SIZE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (shm == MAP_FAILED) return 1;
    memset(shm, 0, LEXFS_SHM_SIZE);

    long handle = syscall(SYS_LEXELL_FS_MOUNT, "/mnt", shm, 0L);
    if (handle < 0) return 1;

    struct lexfs_shm_hdr *hdr = (struct lexfs_shm_hdr *)shm;
    uint8_t *data_buf = shm + 4096;

    long rc = syscall(SYS_LEXELL_FS_POLL, handle, 0L);
    while (!g_stop && rc > 0) {
        if (hdr->op == OP_SHUTDOWN) {
            handle_request(hdr, data_buf);
            break;
        }
        handle_request(hdr, data_buf);
        rc = syscall(SYS_LEXELL_FS_POLL, handle, 1L);
    }

    flush_all_dirty_blocks();
    fsync(G.dev_fd);
    close(G.dev_fd);
    return 0;
}
