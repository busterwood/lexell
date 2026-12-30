/* userspace/lexfsd.c -- Ring-3 Shared-Nothing Filesystem Server
 * Supports:
 *   - Raw block I/O via /dev/vda (pread64/pwrite64/BLKGETSIZE64) + GPT Partition 2 auto-detect
 *   - Full ext2 (32B GDs, 128B inodes, direct + single + double indirect, multi-group)
 *   - Full crash-safe ext4 (64B GDs, 256B inodes, extents depth 0/1/2, metadata_csum CRC32C, JBD2 replay & commit)
 *   - Non-blocking Ring-0 bridge via SYS_LEXELL_FS_MOUNT (1465) & SYS_LEXELL_FS_POLL (1466)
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
#include <sys/sysinfo.h>
#include <x86intrin.h>
#include <unistd.h>

#ifndef ENODATA
#define ENODATA 61
#endif

#define SYS_LEXELL_FS_MOUNT  1465
#define SYS_LEXELL_FS_POLL   1466
#define SYS_LEXELL_BLK_BATCH 1467

#define QOS_CRITICAL_SYS     0U
#define QOS_LATENCY_SLA      1U
#define QOS_INTERACTIVE      2U
#define QOS_BATCH_BG         3U
#ifndef BLKGETSIZE64
#define BLKGETSIZE64 0x80081272ULL
#endif
#ifndef BLKSSZGET
#define BLKSSZGET 0x1268
#endif

#define LEXFS_SHM_MAGIC       0x4C584653U
#define LEXFS_SHM_VERSION     2U
#define LEXFS_SHM_VERSION_V3  3U
#define LEXFS_SHM_VERSION_V4  4U
#define LEXFS_SHM_VERSION_V5  5U  /* and says how long each request took */
/* In the first page, after the channel control: by slot, the time its last request took,
 * in units of 1024 TSC ticks. The kernel charges it to who asked. */
#define LEXFS_COST_OFF        1472
#define LEXFS_UNWRITTEN_OFF   1600  /* data blocks written by nobody's sync yet */
#define LEXFS_SHM_PAGES       17
#define LEXFS_SHM_V3_PAGES    19
#define LEXFS_SHM_V4_PAGES    7
#define LEXFS_SHM_SIZE        (LEXFS_SHM_V3_PAGES * 4096)
#define LEXFS_SHM_V4_SIZE     (LEXFS_SHM_V4_PAGES * 4096)
#define LEXFS_CHAN_SLOTS      32U
#define LEXFS_PATH_SLOT_SPAN  8192U
#define LEXFS_DATA_SLOT_SPAN  65536U
#define LEXFS_DATA_MAX        (16 * 4096)
#define LEXFS_BULK_MAX        (2U * 1024U * 1024U)
#define LEXFS_PATH_MAX        4096
#define LEXFS_SLOT_F_BULK_WR  0x80000000U
#define LEXFS_SLOT_F_BULK_RD  0x40000000U
#define LEXFS_SLOT_F_WRITE_OUT 0x20000000U /* OP_WRITE: write the unwritten data out too */
#define LEXFS_READ_F_WANT_PIN 0x00010000U
#define LEXFS_STATUS_LOCK_PENDING (-1001)

#define EXT4_XATTR_MAGIC      0xEA020000U
#define XATTR_CREATE_FL       1U
#define XATTR_REPLACE_FL      2U

#define LOCK_SH_FL            1U
#define LOCK_EX_FL            2U
#define LOCK_NB_FL            4U
#define LOCK_UN_FL            8U
#define F_GETLK_CMD           5U
#define F_SETLK_CMD           6U
#define F_SETLKW_CMD          7U
#define F_RDLCK_TP            0U
#define F_WRLCK_TP            1U
#define F_UNLCK_TP            2U

static const char *g_mount_point = "/mnt";

enum {
    OP_LOOKUP = 1, OP_STAT = 2, OP_OPEN_CREATE = 3, OP_READ = 4, OP_WRITE = 5,
    OP_TRUNCATE = 6, OP_MKDIR = 7, OP_RMDIR = 8, OP_UNLINK = 9, OP_READDIR = 10,
    OP_BUILD_DIR_PATH = 11, OP_RENAME = 12, OP_CHMOD = 13, OP_SYMLINK = 14,
    OP_READLINK = 15, OP_SYNC = 16, OP_SHUTDOWN = 17, OP_GET_CACHE_PAGES = 18,
    OP_LINK = 19,
    OP_FLOCK = 20, OP_FCNTL_LK = 21, OP_CLOSE_INODE = 22, OP_FS_PROC_EXIT = 23,
    OP_GETXATTR = 24, OP_SETXATTR = 25, OP_LISTXATTR = 26, OP_REMOVEXATTR = 27,
    OP_FS_CANCEL_WAIT = 28, OP_IOCTL = 29, OP_POLL = 30, OP_CHOWN = 31,
    OP_MKNOD_SOCK = 32, OP_SHRINK_CACHE = 33, OP_UTIME = 34, OP_MKNOD = 35
};

struct lexfs_chan_ctrl {
    uint32_t req_head;
    uint32_t req_tail;
    uint32_t resp_head;
    uint32_t resp_tail;
    uint32_t wake_head;
    uint32_t wake_tail;
    uint64_t path_arena_va;
    uint64_t data_arena_va;
    uint64_t bulk_wr_va;
    uint64_t bulk_rd_va;
    uint32_t shutdown_flag;
    uint32_t pad;
    uint32_t req_ring[32];
    uint32_t resp_ring[32];
    uint64_t wake_tokens[64];
};
_Static_assert(sizeof(struct lexfs_chan_ctrl) == 832, "LexFsChanCtrl size mismatch");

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
    uint64_t cache_bytes;
    uint64_t cache_hits;
    uint64_t cache_misses;
    uint64_t pinned_ro_pages;
};

_Static_assert(sizeof(struct lexfs_shm_hdr) == 640, "LexFsShmHdr size mismatch");

/* ext2/ext4 constants */
#define EXT2_SUPER_MAGIC          0xEF53U
#define EXT2_ROOT_INO             2U
#define EXT4_JOURNAL_INO          8U
#define TEST_JBD2_CRASH_VINO      0xFFF0U

#define EXT2_S_IFMT   0xF000U
#define EXT2_S_IFIFO  0x1000U
#define EXT2_S_IFCHR  0x2000U
#define EXT2_S_IFDIR  0x4000U
#define EXT2_S_IFBLK  0x6000U
#define EXT2_S_IFREG  0x8000U
#define EXT2_S_IFLNK  0xA000U
#define EXT2_S_IFSOCK 0xC000U

#define EXT2_FT_REG_FILE 1
#define EXT2_FT_DIR      2
#define EXT2_FT_CHRDEV   3
#define EXT2_FT_BLKDEV   4
#define EXT2_FT_FIFO     5
#define EXT2_FT_SOCK     6
#define EXT2_FT_SYMLINK  7
#define EXT4_FT_DIR_CSUM 0xDE

static uint8_t mode_to_ext2_ft(uint16_t mode) {
    switch (mode & EXT2_S_IFMT) {
        case EXT2_S_IFREG:  return EXT2_FT_REG_FILE;
        case EXT2_S_IFDIR:  return EXT2_FT_DIR;
        case EXT2_S_IFCHR:  return EXT2_FT_CHRDEV;
        case EXT2_S_IFBLK:  return EXT2_FT_BLKDEV;
        case EXT2_S_IFIFO:  return EXT2_FT_FIFO;
        case EXT2_S_IFSOCK: return EXT2_FT_SOCK;
        case EXT2_S_IFLNK:  return EXT2_FT_SYMLINK;
        default:            return EXT2_FT_REG_FILE;
    }
}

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

#define DEFAULT_CACHE_MB 0U
#define MAX_TX_DIRTY     224
#define MAX_TX_REVOKE    2000   /* blocks one transaction can revoke; past that it checkpoints */
#define REVOKE_BLKS      4      /* journal blocks that hold them, at 8 bytes a block number */
#define MAX_BLK_BATCH    512
#define MAX_BLK_PREFETCH 4096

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
    uint64_t acc = crc;
    while (len >= 8 && (((uintptr_t)p) & 7U) != 0) {
        __asm__ volatile("crc32b %1, %0" : "+r"(acc) : "rm"(*p));
        p++; len--;
    }
    while (len >= 8) {
        uint64_t v;
        memcpy(&v, p, 8);
        __asm__ volatile("crc32q %1, %0" : "+r"(acc) : "rm"(v));
        p += 8; len -= 8;
    }
    while (len > 0) {
        __asm__ volatile("crc32b %1, %0" : "+r"(acc) : "rm"(*p));
        p++; len--;
    }
    return (uint32_t)acc;
}

struct cache_slot_meta {
    uint64_t blk_no;
    uint32_t pin_count;
    int32_t  hash_next;
    uint32_t dirty_pos;
    uint32_t owner_ino;
    uint8_t  valid;
    uint8_t  dirty;
    uint8_t  is_meta;
    uint8_t  ref_bit;
    uint8_t  in_tx;
};

#define DIRTY_INO_BUCKETS   2048U
#define DIRTY_INO_MASK      (DIRTY_INO_BUCKETS - 1U)
#define INO_DIRTY_META_TX   1U
#define INO_DIRTY_MTIME_TX  2U
#define INO_NEEDS_DEV_FLUSH 4U

struct blk_batch_req {
    uint64_t byte_off;
    uint64_t buf_va;
    uint32_t is_write;
    uint32_t pad;
};

struct lexfs_state {
    int      dev_fd;
    int      use_blk_batch;
    int      strict_barrier;
    int      dev_stale;
    int      dev_needs_flush;
    uint32_t cur_qos;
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
    int      jsb_valid;

    /* O(1) Hashed Bounded Clock-LRU Block Cache & JBD2 DMA scratch */
    uint8_t  *cache_arena;
    struct cache_slot_meta *cache_meta;
    int32_t  *hash_buckets;
    uint32_t *dirty_list;
    uint32_t num_slots;
    uint32_t hash_size;
    uint32_t hash_mask;
    uint32_t clock_hand;
    uint32_t valid_slots;
    uint64_t cache_hits;
    uint64_t cache_misses;
    uint64_t pinned_ro_pages;

    uint8_t  *jbuf_arena;
    _Alignas(4096) uint8_t jsb_buf[4096];
    _Alignas(4096) uint8_t j_desc_buf[4096];
    _Alignas(4096) uint8_t j_comm_buf[4096];

    /* A block that the journal holds a copy of, freed: without a revoke record,
     * replay would write that copy over whatever the block holds by then. */
    _Alignas(4096) uint8_t j_rev_buf[REVOKE_BLKS * 4096];
    uint64_t *j_logged;          /* home block + 1 of every copy since the last checkpoint */
    uint32_t j_logged_cap;       /* a power of two, twice the journal's blocks or more */
    uint64_t revoke[MAX_TX_REVOKE];
    int      revoke_cnt;
    int      revoke_overflow;

    uint64_t tx_meta[MAX_TX_DIRTY];
    int      tx_meta_cnt;
    uint32_t dirty_count;
    uint32_t dirty_data_count;
    uint32_t j_used_blks;
    int      j_has_uncheckpointed;
    int      tx_dirty;
    int      in_tx_commit;
    uint64_t dirty_bb_csum_mask;
    uint64_t dirty_ib_csum_mask;
    uint8_t  dirty_sb_csum;

    /* Per-inode dirty metadata & flush tracking */
    uint32_t dirty_ino_keys[DIRTY_INO_BUCKETS];
    uint8_t  dirty_ino_flags[DIRTY_INO_BUCKETS];
    uint32_t dirty_ino_cnt;
    uint8_t  tx_ino_overflow;
    uint8_t  flush_ino_overflow;
};

static uint32_t g_cache_mb_cfg = DEFAULT_CACHE_MB;
static struct lexfs_state G;

static inline uint32_t dirty_ino_hash(uint32_t ino) {
    uint32_t x = ino * 2654435761U;
    return (x ^ (x >> 16)) & DIRTY_INO_MASK;
}

static void dirty_ino_mark(uint32_t ino, uint8_t bits) {
    if (ino == 0) return;
    if (G.dirty_ino_cnt >= 1536U) {
        if (bits & (INO_DIRTY_META_TX | INO_DIRTY_MTIME_TX)) G.tx_ino_overflow = 1;
        if (bits & INO_NEEDS_DEV_FLUSH) G.flush_ino_overflow = 1;
        return;
    }
    uint32_t idx = dirty_ino_hash(ino);
    for (uint32_t step = 0; step < 32U; step++) {
        uint32_t pos = (idx + step) & DIRTY_INO_MASK;
        uint32_t k = G.dirty_ino_keys[pos];
        if (k == ino) {
            G.dirty_ino_flags[pos] |= bits;
            return;
        }
        if (k == 0) {
            G.dirty_ino_keys[pos] = ino;
            G.dirty_ino_flags[pos] = bits;
            G.dirty_ino_cnt++;
            return;
        }
    }
    if (bits & (INO_DIRTY_META_TX | INO_DIRTY_MTIME_TX)) G.tx_ino_overflow = 1;
    if (bits & INO_NEEDS_DEV_FLUSH) G.flush_ino_overflow = 1;
}

static uint8_t dirty_ino_get(uint32_t ino) {
    uint8_t f = 0;
    if (G.tx_ino_overflow) f |= (INO_DIRTY_META_TX | INO_DIRTY_MTIME_TX);
    if (G.flush_ino_overflow) f |= INO_NEEDS_DEV_FLUSH;
    if (ino == 0 || (G.tx_ino_overflow && G.flush_ino_overflow)) return f;
    uint32_t idx = dirty_ino_hash(ino);
    for (uint32_t step = 0; step < 32U; step++) {
        uint32_t pos = (idx + step) & DIRTY_INO_MASK;
        uint32_t k = G.dirty_ino_keys[pos];
        if (k == ino) return (uint8_t)(f | G.dirty_ino_flags[pos]);
        if (k == 0) break;
    }
    return f;
}

static void dirty_ino_clear_tx_bits(void) {
    for (uint32_t i = 0; i < DIRTY_INO_BUCKETS; i++) {
        G.dirty_ino_flags[i] &= (uint8_t)~(INO_DIRTY_META_TX | INO_DIRTY_MTIME_TX);
    }
    G.tx_ino_overflow = 0;
}

static void dirty_ino_clear_flush_bits(void) {
    if (G.tx_meta_cnt == 0 && !G.tx_dirty && !G.tx_ino_overflow) {
        if (G.dirty_ino_cnt > 0) {
            memset(G.dirty_ino_keys, 0, sizeof(G.dirty_ino_keys));
            memset(G.dirty_ino_flags, 0, sizeof(G.dirty_ino_flags));
            G.dirty_ino_cnt = 0;
        }
        G.flush_ino_overflow = 0;
        return;
    }
    for (uint32_t i = 0; i < DIRTY_INO_BUCKETS; i++) {
        G.dirty_ino_flags[i] &= (uint8_t)~INO_NEEDS_DEV_FLUSH;
    }
    G.flush_ino_overflow = 0;
}

static void dirty_ino_reset_all(void) {
    memset(G.dirty_ino_keys, 0, sizeof(G.dirty_ino_keys));
    memset(G.dirty_ino_flags, 0, sizeof(G.dirty_ino_flags));
    G.dirty_ino_cnt = 0;
    G.tx_ino_overflow = 0;
    G.flush_ino_overflow = 0;
}

static int raw_pread(uint64_t byte_off, void *buf, size_t len) {
    if (G.dev_stale) return -EIO;
    size_t done = 0;
    while (done < len) {
        ssize_t r = pread(G.dev_fd, (uint8_t *)buf + done, len - done, (off_t)(byte_off + done));
        if (r <= 0) {
            if (r < 0 && errno == EINTR) continue;
            if (r < 0 && errno == ESTALE) G.dev_stale = 1;
            return -EIO;
        }
        done += (size_t)r;
    }
    return 0;
}

static int raw_pwrite(uint64_t byte_off, const void *buf, size_t len) {
    if (G.dev_stale) return -EIO;
    G.dev_needs_flush = 1;
    size_t done = 0;
    while (done < len) {
        ssize_t w = pwrite(G.dev_fd, (const uint8_t *)buf + done, len - done, (off_t)(byte_off + done));
        if (w <= 0) {
            if (w < 0 && errno == EINTR) continue;
            if (w < 0 && errno == ESTALE) G.dev_stale = 1;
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

static void sort_blk_batch(struct blk_batch_req *reqs, int count) {
    /* In-place Ciura-gap shell sort on <= 512 elements (zero heap alloc) */
    static const int gaps[] = { 301, 132, 57, 23, 10, 4, 1 };
    for (size_t g = 0; g < sizeof(gaps) / sizeof(gaps[0]); g++) {
        int gap = gaps[g];
        if (gap >= count) continue;
        for (int i = gap; i < count; i++) {
            struct blk_batch_req tmp = reqs[i];
            int j = i;
            while (j >= gap) {
                const struct blk_batch_req *prev = &reqs[j - gap];
                if (prev->is_write < tmp.is_write ||
                    (prev->is_write == tmp.is_write && prev->byte_off <= tmp.byte_off)) {
                    break;
                }
                reqs[j] = *prev;
                j -= gap;
            }
            reqs[j] = tmp;
        }
    }
}

static int blk_batch_submit(struct blk_batch_req *reqs, int count) {
    if (count <= 0) return 0;
    if (G.cur_qos != 0U) {
        for (int i = 0; i < count; i++) {
            if (reqs[i].pad == 0U) reqs[i].pad = G.cur_qos;
        }
    }
    if (count > 1) sort_blk_batch(reqs, count);
    if (reqs[count - 1].is_write) G.dev_needs_flush = 1;
    int off = 0;
    while (off < count) {
        int step = count - off;
        if (step > MAX_BLK_PREFETCH) step = MAX_BLK_PREFETCH;
        if (G.use_blk_batch) {
            long r = syscall(SYS_LEXELL_BLK_BATCH, (long)G.dev_fd, &reqs[off], (long)step);
            if (r == (long)step) {
                off += step;
                continue;
            }
            if (r < 0 && errno == ENOSYS) {
                G.use_blk_batch = 0;
            } else {
                if (r < 0 && errno == ESTALE) G.dev_stale = 1;
                return -EIO;
            }
        }
        for (int i = 0; i < step; i++) {
            struct blk_batch_req *rq = &reqs[off + i];
            int rc = rq->is_write
                ? raw_pwrite(rq->byte_off, (const void *)(uintptr_t)rq->buf_va, 4096)
                : raw_pread(rq->byte_off, (void *)(uintptr_t)rq->buf_va, 4096);
            if (rc != 0) return -EIO;
        }
        off += step;
    }
    return 0;
}

static inline uint32_t fast_hash_blk(uint64_t blk) {
    uint64_t x = blk + 0x9e3779b97f4a7c15ULL;
    x = (x ^ (x >> 30)) * 0xbf58476d1ce4e5b9ULL;
    x = (x ^ (x >> 27)) * 0x94d049bb133111ebULL;
    x ^= (x >> 31);
    return (uint32_t)(x & G.hash_mask);
}

static inline uint8_t *slot_ptr(uint32_t slot) {
    return G.cache_arena + ((size_t)slot << 12);
}

static uint32_t detect_cache_mb(void) {
    uint64_t total_mb = 0, free_mb = 0;
    struct sysinfo si;
    if (sysinfo(&si) == 0 && si.totalram > 0) {
        uint64_t unit = si.mem_unit ? (uint64_t)si.mem_unit : 1ULL;
        total_mb = (si.totalram * unit) / (1024ULL * 1024ULL);
        free_mb  = (si.freeram  * unit) / (1024ULL * 1024ULL);
    } else {
        FILE *fp = fopen("/proc/meminfo", "r");
        if (fp) {
            char line[128];
            while (fgets(line, sizeof(line), fp)) {
                unsigned long long kb = 0;
                if (sscanf(line, "MemTotal: %llu kB", &kb) == 1) total_mb = kb / 1024ULL;
                else if (sscanf(line, "MemAvailable: %llu kB", &kb) == 1) free_mb = kb / 1024ULL;
            }
            fclose(fp);
        }
    }
    if (total_mb == 0) return 16U;
    uint64_t max_mb = 64ULL;
    if (total_mb > 1152ULL) max_mb = 256ULL;
    else if (total_mb > 640ULL) max_mb = 128ULL;
    uint64_t target = total_mb / 4ULL; /* up to 25% of pool/guest RAM */
    if (free_mb > 8ULL && target > free_mb / 2ULL) target = free_mb / 2ULL;
    if (target < 4ULL) target = 4ULL;
    if (target > max_mb) target = max_mb;
    return (uint32_t)target;
}

static int init_cache_arena(uint32_t req_mb) {
    if (req_mb == 0U) req_mb = detect_cache_mb();
    if (req_mb < 1U) req_mb = 1U;
    if (req_mb > 256U) req_mb = 256U;
#ifndef MAP_POPULATE
#define MAP_POPULATE 0x8000
#endif

    uint32_t slots = req_mb * 256U;
    uint8_t *arena = mmap(NULL, (size_t)slots * 4096ULL, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_POPULATE, -1, 0);
    if (arena == MAP_FAILED && slots > 1024U) {
        slots = 1024U;
        arena = mmap(NULL, (size_t)slots * 4096ULL, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_POPULATE, -1, 0);
    }
    if (arena == MAP_FAILED) return -ENOMEM;

    uint32_t hsz = 1U;
    while (hsz < slots * 2U) hsz <<= 1;

    G.cache_meta = (struct cache_slot_meta *)calloc(slots, sizeof(struct cache_slot_meta));
    G.hash_buckets = (int32_t *)malloc((size_t)hsz * sizeof(int32_t));
    G.dirty_list = (uint32_t *)malloc((size_t)slots * sizeof(uint32_t));
    G.jbuf_arena = mmap(NULL, (size_t)MAX_TX_DIRTY * 4096ULL, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (!G.cache_meta || !G.hash_buckets || !G.dirty_list || G.jbuf_arena == MAP_FAILED) {
        munmap(arena, (size_t)slots * 4096ULL);
        free(G.cache_meta);
        free(G.hash_buckets);
        free(G.dirty_list);
        if (G.jbuf_arena && G.jbuf_arena != MAP_FAILED) munmap(G.jbuf_arena, (size_t)MAX_TX_DIRTY * 4096ULL);
        return -ENOMEM;
    }

    G.cache_arena = arena;
    G.num_slots = slots;
    G.hash_size = hsz;
    G.hash_mask = hsz - 1U;
    G.clock_hand = 0;
    G.valid_slots = 0;
    G.pinned_ro_pages = 0;
    memset(G.dirty_list, 0, (size_t)slots * sizeof(uint32_t));
    memset(G.jbuf_arena, 0, (size_t)MAX_TX_DIRTY * 4096ULL);
    for (uint32_t i = 0; i < hsz; i++) G.hash_buckets[i] = -1;
    for (uint32_t i = 0; i < slots; i++) G.cache_meta[i].hash_next = -1;
    return 0;
}

static void cache_hash_insert(uint32_t slot, uint64_t blk) {
    uint32_t b = fast_hash_blk(blk);
    G.cache_meta[slot].hash_next = G.hash_buckets[b];
    G.hash_buckets[b] = (int32_t)slot;
}

static void cache_hash_remove(uint32_t slot, uint64_t blk) {
    uint32_t b = fast_hash_blk(blk);
    int32_t cur = G.hash_buckets[b];
    int32_t prev = -1;
    while (cur >= 0) {
        if ((uint32_t)cur == slot) {
            if (prev < 0) G.hash_buckets[b] = G.cache_meta[slot].hash_next;
            else G.cache_meta[prev].hash_next = G.cache_meta[slot].hash_next;
            G.cache_meta[slot].hash_next = -1;
            return;
        }
        prev = cur;
        cur = G.cache_meta[cur].hash_next;
    }
}

static int32_t cache_lookup_slot(uint64_t blk) {
    uint32_t b = fast_hash_blk(blk);
    int32_t cur = G.hash_buckets[b];
    while (cur >= 0) {
        if (G.cache_meta[cur].valid && G.cache_meta[cur].blk_no == blk) {
            return cur;
        }
        cur = G.cache_meta[cur].hash_next;
    }
    return -1;
}

static inline void mark_slot_dirty(struct cache_slot_meta *m) {
    if (!m->dirty) {
        uint32_t slot = (uint32_t)(m - G.cache_meta);
        m->dirty = 1;
        m->dirty_pos = G.dirty_count;
        G.dirty_list[G.dirty_count] = slot;
        G.dirty_count++;
        if (!m->is_meta) G.dirty_data_count++;
    }
}

static inline void clear_slot_dirty(struct cache_slot_meta *m) {
    if (m->dirty) {
        uint32_t pos = m->dirty_pos;
        m->dirty = 0;
        m->owner_ino = 0;
        if (!m->is_meta && G.dirty_data_count > 0) G.dirty_data_count--;
        if (G.dirty_count > 0) {
            G.dirty_count--;
            if (pos < G.dirty_count) {
                uint32_t last_slot = G.dirty_list[G.dirty_count];
                G.dirty_list[pos] = last_slot;
                G.cache_meta[last_slot].dirty_pos = pos;
            }
        }
    }
}

static uint32_t j_logged_slot(uint64_t blk) {
    uint32_t i = (uint32_t)((blk * 0x9E3779B97F4A7C15ULL) >> 32) & (G.j_logged_cap - 1U);
    while (G.j_logged[i] != 0 && G.j_logged[i] != blk + 1U) i = (i + 1U) & (G.j_logged_cap - 1U);
    return i;
}

/* The journal holds no copy any more: nothing is left to revoke. */
static void j_logged_clear(void) {
    if (G.j_logged) memset(G.j_logged, 0, (size_t)G.j_logged_cap * sizeof(uint64_t));
    G.revoke_cnt = 0;
    G.revoke_overflow = 0;
}

static inline int fs_all_durable(void) {
    return G.dirty_data_count == 0 && G.tx_meta_cnt == 0 && !G.tx_dirty &&
           !G.dev_needs_flush && !G.dev_stale && G.dirty_ino_cnt == 0 &&
           !G.tx_ino_overflow && !G.flush_ino_overflow;
}

static int dev_flush_barrier(void);
static int tx_commit(int crash_before_checkpoint, int do_checkpoint, int flush_dev);
static void dcache_invalidate_all(void);

static void cache_invalidate_all(void) {
    dcache_invalidate_all();
    for (uint32_t i = 0; i < G.num_slots; i++) {
        G.cache_meta[i].valid = 0;
        G.cache_meta[i].dirty = 0;
        G.cache_meta[i].is_meta = 0;
        G.cache_meta[i].ref_bit = 0;
        G.cache_meta[i].in_tx = 0;
        G.cache_meta[i].pin_count = 0;
        G.cache_meta[i].owner_ino = 0;
        G.cache_meta[i].hash_next = -1;
    }
    for (uint32_t i = 0; i < G.hash_size; i++) G.hash_buckets[i] = -1;
    G.clock_hand = 0;
    G.valid_slots = 0;
    G.pinned_ro_pages = 0;
    G.tx_meta_cnt = 0;
    G.dirty_count = 0;
    G.dirty_data_count = 0;
    j_logged_clear();
    G.j_used_blks = 0;
    G.j_has_uncheckpointed = 0;
    G.tx_dirty = 0;
    G.in_tx_commit = 0;
    G.dirty_bb_csum_mask = 0;
    G.dirty_ib_csum_mask = 0;
    G.dirty_sb_csum = 0;
    dirty_ino_reset_all();
}

static uint64_t g_last_reclaim_miss = 0;

static uint32_t shrink_clean_cache_pages(uint32_t max_reclaim) {
    if (max_reclaim == 0U || G.valid_slots == 0U || !G.cache_arena || !G.cache_meta) {
        return 0U;
    }
    uint32_t limit = G.num_slots * 2U;
    uint32_t reclaimed = 0U;
    uint32_t run_start = 0U;
    uint32_t run_len = 0U;

    for (uint32_t step = 0; step < limit && reclaimed < max_reclaim; step++) {
        uint32_t s = G.clock_hand;
        G.clock_hand++;
        if (G.clock_hand >= G.num_slots) G.clock_hand = 0U;
        struct cache_slot_meta *m = &G.cache_meta[s];
        if (m->valid && !m->dirty && !m->is_meta && m->pin_count == 0U) {
            if (m->ref_bit) {
                m->ref_bit = 0U;
                if (run_len > 0U) {
                    (void)madvise(slot_ptr(run_start), (size_t)run_len * 4096ULL, MADV_DONTNEED);
                    run_len = 0U;
                }
                continue;
            }
            cache_hash_remove(s, m->blk_no);
            m->valid = 0U;
            m->is_meta = 0U;
            m->blk_no = 0ULL;
            if (G.valid_slots > 0U) G.valid_slots--;
            reclaimed++;
            if (run_len > 0U && s == run_start + run_len) {
                run_len++;
            } else {
                if (run_len > 0U) {
                    (void)madvise(slot_ptr(run_start), (size_t)run_len * 4096ULL, MADV_DONTNEED);
                }
                run_start = s;
                run_len = 1U;
            }
        } else if (run_len > 0U) {
            (void)madvise(slot_ptr(run_start), (size_t)run_len * 4096ULL, MADV_DONTNEED);
            run_len = 0U;
        }
    }
    if (run_len > 0U) {
        (void)madvise(slot_ptr(run_start), (size_t)run_len * 4096ULL, MADV_DONTNEED);
    }
    return reclaimed;
}

static void maybe_reclaim_cache(int force_check) {
    if (G.in_tx_commit || G.valid_slots == 0U || G.num_slots == 0U) return;
    if (!force_check && (G.valid_slots < (G.num_slots / 4U) || (G.cache_misses - g_last_reclaim_miss) < 256ULL)) return;
    g_last_reclaim_miss = G.cache_misses;

    int pressure = 0;
    struct sysinfo si;
    if (sysinfo(&si) == 0 && si.totalram > 0 && si.freeram < (si.totalram / 4ULL)) {
        pressure = 1;
    }
    if (pressure) {
        uint32_t target = G.valid_slots / 4U;
        if (target < 64U) target = 64U;
        (void)shrink_clean_cache_pages(target);
    }
}

static int32_t alloc_cache_slot(void) {
    uint32_t limit = G.num_slots * 2U + 4U;
    for (uint32_t step = 0; step < limit; step++) {
        uint32_t s = G.clock_hand;
        G.clock_hand++;
        if (G.clock_hand >= G.num_slots) G.clock_hand = 0;
        struct cache_slot_meta *m = &G.cache_meta[s];
        if (!m->valid) return (int32_t)s;
        if (m->pin_count > 0) continue;
        if (m->ref_bit) {
            m->ref_bit = 0;
            continue;
        }
        if (m->dirty) {
            if (m->is_meta) {
                if (G.in_tx_commit) continue;
                if (tx_commit(0, 1, 0) != 0) return -1;
                if (!m->valid) return (int32_t)s;
                if (m->pin_count > 0 || m->dirty) continue;
            } else {
                if (blk_write_raw(m->blk_no, slot_ptr(s)) != 0) return -1;
                clear_slot_dirty(m);
            }
        }
        cache_hash_remove(s, m->blk_no);
        m->valid = 0;
        m->is_meta = 0;
        if (G.valid_slots > 0) G.valid_slots--;
        return (int32_t)s;
    }
    return -1;
}

static uint8_t *cache_get_ex(uint64_t blk, int for_write, int is_meta, int skip_read, int pin_ro) {
    if (G.total_blocks > 0 && blk >= G.total_blocks) return NULL;
    int32_t slot = cache_lookup_slot(blk);
    if (slot >= 0) {
        G.cache_hits++;
        struct cache_slot_meta *m = &G.cache_meta[slot];
        if (for_write && m->pin_count > 0) {
            /* Pinned SHARE_RO frame is mapped directly via PTE_EXT_RO into live
             * processes; never mutate it in-place. Detach from block hash while
             * keeping valid=1 & pin_count>0 so it is never evicted or reused. */
            int32_t nslot = alloc_cache_slot();
            if (nslot < 0) return NULL;
            uint8_t *nbuf = slot_ptr((uint32_t)nslot);
            if (!skip_read) memcpy(nbuf, slot_ptr((uint32_t)slot), 4096);
            cache_hash_remove((uint32_t)slot, blk);
            clear_slot_dirty(m);
            m->blk_no = UINT64_MAX;
            m->is_meta = 0;
            struct cache_slot_meta *nm = &G.cache_meta[nslot];
            nm->blk_no = blk;
            nm->valid = 1;
            nm->dirty = 0;
            nm->is_meta = (uint8_t)(is_meta ? 1 : 0);
            mark_slot_dirty(nm);
            nm->ref_bit = 1;
            nm->in_tx = 0;
            nm->pin_count = 0;
            G.valid_slots++;
            cache_hash_insert((uint32_t)nslot, blk);
            return nbuf;
        }
        m->ref_bit = 1;
        if (is_meta) {
            if (!m->is_meta && m->dirty && G.dirty_data_count > 0) G.dirty_data_count--;
            m->is_meta = 1;
        }
        if (for_write) mark_slot_dirty(m);
        if (pin_ro) {
            if (m->pin_count == 0) G.pinned_ro_pages++;
            m->pin_count++;
        }
        return slot_ptr((uint32_t)slot);
    }
    G.cache_misses++;
    slot = alloc_cache_slot();
    if (slot < 0) return NULL;
    uint8_t *buf = slot_ptr((uint32_t)slot);
    if (!skip_read) {
        if (blk_read_raw(blk, buf) != 0) return NULL;
    }
    struct cache_slot_meta *m = &G.cache_meta[slot];
    m->blk_no = blk;
    m->valid = 1;
    m->dirty = 0;
    m->is_meta = (uint8_t)(is_meta ? 1 : 0);
    if (for_write) mark_slot_dirty(m);
    m->ref_bit = 1;
    m->in_tx = 0;
    m->pin_count = pin_ro ? 1U : 0U;
    if (pin_ro) G.pinned_ro_pages++;
    G.valid_slots++;
    cache_hash_insert((uint32_t)slot, blk);
    return buf;
}

static uint8_t *blk_get_ro(uint64_t blk) {
    return cache_get_ex(blk, 0, 0, 0, 0);
}

static uint8_t *blk_get_ro_pin(uint64_t blk) {
    return cache_get_ex(blk, 0, 0, 0, 1);
}

static void clear_tx_meta_flags(void) {
    for (int i = 0; i < G.tx_meta_cnt; i++) {
        int32_t s = cache_lookup_slot(G.tx_meta[i]);
        if (s >= 0) G.cache_meta[s].in_tx = 0;
    }
    G.tx_meta_cnt = 0;
}

static uint8_t *blk_get_meta_rw(uint64_t blk) {
    uint8_t *p = cache_get_ex(blk, 1, 1, 0, 0);
    if (!p) return NULL;
    uint32_t slot = (uint32_t)((p - G.cache_arena) >> 12);
    if (!G.cache_meta[slot].in_tx) {
        if (G.tx_meta_cnt < MAX_TX_DIRTY) {
            G.tx_meta[G.tx_meta_cnt++] = blk;
            G.cache_meta[slot].in_tx = 1;
        }
    }
    return p;
}

static uint8_t *blk_get_data_rw_ino(uint64_t blk, int zero_init, uint32_t ino) {
    uint8_t *p = cache_get_ex(blk, 1, 0, zero_init ? 1 : 0, 0);
    if (!p) return NULL;
    if (zero_init) memset(p, 0, 4096);
    uint32_t slot = (uint32_t)((p - G.cache_arena) >> 12);
    G.cache_meta[slot].owner_ino = ino;
    return p;
}

static uint8_t *blk_get_data_rw_overwrite_ino(uint64_t blk, uint32_t ino) {
    uint8_t *p = cache_get_ex(blk, 1, 0, 1, 0);
    if (!p) return NULL;
    uint32_t slot = (uint32_t)((p - G.cache_arena) >> 12);
    G.cache_meta[slot].owner_ino = ino;
    return p;
}

static uint8_t *blk_get_data_rw(uint64_t blk, int zero_init) {
    return blk_get_data_rw_ino(blk, zero_init, 0);
}

static int has_dirty_data_for_ino(uint32_t ino) {
    if (G.dirty_data_count == 0) return 0;
    for (uint32_t i = 0; i < G.dirty_count; i++) {
        uint32_t s = G.dirty_list[i];
        struct cache_slot_meta *m = &G.cache_meta[s];
        if (m->valid && m->dirty && !m->is_meta && (m->owner_ino == ino || m->owner_ino == 0)) {
            return 1;
        }
    }
    return 0;
}

static int flush_data_blocks_for_ino(uint32_t ino) {
    struct blk_batch_req reqs[MAX_BLK_BATCH];
    uint32_t slots[MAX_BLK_BATCH];
    int n = 0;
    int total_flushed = 0;
    uint32_t cur = G.dirty_count;
    while (cur > 0) {
        cur--;
        uint32_t s = G.dirty_list[cur];
        struct cache_slot_meta *m = &G.cache_meta[s];
        if (m->valid && m->dirty && !m->is_meta && (ino == 0 || m->owner_ino == ino || m->owner_ino == 0)) {
            reqs[n].byte_off = G.part_offset + m->blk_no * 4096ULL;
            reqs[n].buf_va = (uint64_t)(uintptr_t)slot_ptr(s);
            reqs[n].is_write = 1;
            reqs[n].pad = 0;
            slots[n] = s;
            n++;
            if (n == MAX_BLK_BATCH) {
                if (blk_batch_submit(reqs, n) != 0) return -EIO;
                for (int k = 0; k < n; k++) clear_slot_dirty(&G.cache_meta[slots[k]]);
                total_flushed += n;
                n = 0;
            }
        }
    }
    if (n > 0) {
        if (blk_batch_submit(reqs, n) != 0) return -EIO;
        for (int k = 0; k < n; k++) clear_slot_dirty(&G.cache_meta[slots[k]]);
        total_flushed += n;
    }
    return total_flushed;
}

static int flush_data_blocks(void) {
    int rc = flush_data_blocks_for_ino(0);
    return (rc < 0) ? rc : 0;
}

static void flush_deferred_csums(void);

static int flush_all_dirty_blocks(void) {
    flush_deferred_csums();
    struct blk_batch_req reqs[MAX_BLK_BATCH];
    uint32_t slots[MAX_BLK_BATCH];
    int n = 0;
    uint32_t cur = G.dirty_count;
    while (cur > 0) {
        cur--;
        uint32_t s = G.dirty_list[cur];
        struct cache_slot_meta *m = &G.cache_meta[s];
        if (m->valid && m->dirty) {
            reqs[n].byte_off = G.part_offset + m->blk_no * 4096ULL;
            reqs[n].buf_va = (uint64_t)(uintptr_t)slot_ptr(s);
            reqs[n].is_write = 1;
            reqs[n].pad = 0;
            slots[n] = s;
            n++;
            if (n == MAX_BLK_BATCH) {
                if (blk_batch_submit(reqs, n) != 0) return -EIO;
                for (int k = 0; k < n; k++) {
                    clear_slot_dirty(&G.cache_meta[slots[k]]);
                    G.cache_meta[slots[k]].is_meta = 0;
                }
                n = 0;
            }
        }
    }
    if (n > 0) {
        if (blk_batch_submit(reqs, n) != 0) return -EIO;
        for (int k = 0; k < n; k++) {
            clear_slot_dirty(&G.cache_meta[slots[k]]);
            G.cache_meta[slots[k]].is_meta = 0;
        }
    }
    clear_tx_meta_flags();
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

static void gd_defer_bitmap_csum(uint32_t g, uint8_t *gd, int is_inode, const uint8_t *bmap) {
    if (!G.has_csum) return;
    if (g < 64U) {
        if (is_inode) G.dirty_ib_csum_mask |= (1ULL << g);
        else G.dirty_bb_csum_mask |= (1ULL << g);
    } else {
        gd_update_bitmap_csum(g, gd, is_inode, bmap);
    }
}

static void dirblk_update_csum(uint32_t dir_ino, uint32_t dir_gen, uint8_t *blk);

#define MAX_DEFERRED_DIR_CSUM 64U
struct deferred_dir_csum {
    uint64_t pblk;
    uint32_t dir_ino;
    uint32_t dir_gen;
};
static struct deferred_dir_csum g_def_dir_csum[MAX_DEFERRED_DIR_CSUM];
static uint32_t g_def_dir_csum_cnt = 0;

static void dirblk_defer_csum(uint64_t pblk, uint32_t dir_ino, uint32_t dir_gen, uint8_t *blk) {
    dirty_ino_mark(dir_ino, INO_DIRTY_META_TX | INO_NEEDS_DEV_FLUSH);
    if (!G.has_csum) return;
    for (uint32_t i = 0; i < g_def_dir_csum_cnt; i++) {
        if (g_def_dir_csum[i].pblk == pblk) {
            g_def_dir_csum[i].dir_ino = dir_ino;
            g_def_dir_csum[i].dir_gen = dir_gen;
            return;
        }
    }
    if (g_def_dir_csum_cnt < MAX_DEFERRED_DIR_CSUM) {
        g_def_dir_csum[g_def_dir_csum_cnt].pblk = pblk;
        g_def_dir_csum[g_def_dir_csum_cnt].dir_ino = dir_ino;
        g_def_dir_csum[g_def_dir_csum_cnt].dir_gen = dir_gen;
        g_def_dir_csum_cnt++;
    } else {
        dirblk_update_csum(dir_ino, dir_gen, blk);
    }
}

static void dirblk_cancel_deferred_csum(uint64_t pblk) {
    for (uint32_t i = 0; i < g_def_dir_csum_cnt; i++) {
        if (g_def_dir_csum[i].pblk == pblk) {
            g_def_dir_csum[i] = g_def_dir_csum[--g_def_dir_csum_cnt];
            return;
        }
    }
}

static void flush_deferred_csums(void) {
    if (!G.has_csum) {
        G.dirty_bb_csum_mask = 0;
        G.dirty_ib_csum_mask = 0;
        G.dirty_sb_csum = 0;
        g_def_dir_csum_cnt = 0;
        return;
    }
    while (g_def_dir_csum_cnt > 0) {
        struct deferred_dir_csum e = g_def_dir_csum[--g_def_dir_csum_cnt];
        int32_t s = cache_lookup_slot(e.pblk);
        if (s >= 0 && G.cache_meta[s].valid && G.cache_meta[s].dirty) {
            dirblk_update_csum(e.dir_ino, e.dir_gen, G.cache_arena + ((size_t)s << 12));
        }
    }
    uint64_t bbm = G.dirty_bb_csum_mask;
    uint64_t ibm = G.dirty_ib_csum_mask;
    G.dirty_bb_csum_mask = 0;
    G.dirty_ib_csum_mask = 0;
    uint64_t all = bbm | ibm;
    while (all != 0ULL) {
        uint32_t g = (uint32_t)__builtin_ctzll(all);
        all &= all - 1ULL;
        if (g >= G.groups_count) continue;
        uint8_t *gdb = blk_get_meta_rw(gd_block_for(g));
        if (!gdb) continue;
        uint8_t *gd = gdb + gd_off_for(g);
        if (bbm & (1ULL << g)) {
            uint64_t bb = gd_get_blk_ptr(gd, 0x00, 0x20);
            const uint8_t *bm = blk_get_ro(bb);
            if (bm) {
                size_t len = G.clusters_per_group / 8U;
                if (len > 4096) len = 4096;
                uint32_t c = crc32c_raw(G.csum_seed, bm, len);
                put16(gd, 0x18, (uint16_t)(c & 0xffffU));
                if (G.desc_size >= 64) put16(gd, 0x38, (uint16_t)(c >> 16));
            }
        }
        if (ibm & (1ULL << g)) {
            uint64_t ib = gd_get_blk_ptr(gd, 0x04, 0x24);
            const uint8_t *bm = blk_get_ro(ib);
            if (bm) {
                size_t len = G.inodes_per_group / 8U;
                if (len > 4096) len = 4096;
                uint32_t c = crc32c_raw(G.csum_seed, bm, len);
                put16(gd, 0x1A, (uint16_t)(c & 0xffffU));
                if (G.desc_size >= 64) put16(gd, 0x3A, (uint16_t)(c >> 16));
            }
        }
        gd_update_csum(g, gd);
    }
    if (G.dirty_sb_csum) {
        G.dirty_sb_csum = 0;
        uint8_t *blk0 = blk_get_meta_rw(0);
        if (blk0) sb_update_csum(blk0);
    }
}

static void cache_prefetch_itable(uint64_t start_blk, uint64_t itbl_end) {
    if (!G.use_blk_batch || G.in_tx_commit || G.num_slots < 512U) return;
    if (G.valid_slots + 64U >= G.num_slots) return;
    uint64_t end = start_blk + 16ULL;
    if (end > itbl_end) end = itbl_end;
    if (end > G.total_blocks) end = G.total_blocks;
    uint64_t miss_blks[16];
    int32_t  miss_slots[16];
    struct blk_batch_req reqs[16];
    int n = 0;
    for (uint64_t b = start_blk; b < end && n < 16; b++) {
        if (cache_lookup_slot(b) >= 0) continue;
        int32_t s = alloc_cache_slot();
        if (s < 0) break;
        struct cache_slot_meta *m = &G.cache_meta[s];
        m->blk_no = UINT64_MAX;
        m->valid = 1;
        m->dirty = 0;
        m->is_meta = 1;
        m->ref_bit = 1;
        m->pin_count = 1;
        miss_blks[n] = b;
        miss_slots[n] = s;
        reqs[n].byte_off = G.part_offset + b * 4096ULL;
        reqs[n].buf_va   = (uint64_t)(uintptr_t)slot_ptr((uint32_t)s);
        reqs[n].is_write = 0;
        reqs[n].pad      = 0;
        n++;
    }
    if (n <= 0) return;
    int rc = blk_batch_submit(reqs, n);
    for (int i = 0; i < n; i++) {
        uint32_t s = (uint32_t)miss_slots[i];
        struct cache_slot_meta *m = &G.cache_meta[s];
        if (m->pin_count > 0) m->pin_count--;
        if (rc == 0 && cache_lookup_slot(miss_blks[i]) < 0) {
            m->blk_no = miss_blks[i];
            G.cache_misses++;
            G.valid_slots++;
            cache_hash_insert(s, miss_blks[i]);
        } else {
            m->valid = 0;
            m->blk_no = 0;
        }
    }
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
    uint64_t iblk = itbl + (byte_off / 4096ULL);
    if (itbl < G.first_data_block || iblk < itbl || iblk >= G.total_blocks) return -EIO;
    if (cache_lookup_slot(iblk) < 0) {
        uint64_t itbl_blocks = ((uint64_t)G.inodes_per_group * G.inode_size + 4095ULL) / 4096ULL;
        uint64_t end_blk = itbl + itbl_blocks;
        if (end_blk > G.total_blocks) end_blk = G.total_blocks;
        cache_prefetch_itable(iblk, end_blk);
    }
    *out_blk = iblk;
    *out_off = (size_t)(byte_off % 4096ULL);
    return 0;
}

static void inode_update_csum_ex(uint32_t ino, uint8_t *inop, int is_struct) {
    dirty_ino_mark(ino, (uint8_t)((is_struct ? INO_DIRTY_META_TX : INO_DIRTY_MTIME_TX) | INO_NEEDS_DEV_FLUSH));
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

static void inode_update_csum(uint32_t ino, uint8_t *inop) {
    inode_update_csum_ex(ino, inop, 1);
}

static void dirblk_update_csum(uint32_t dir_ino, uint32_t dir_gen, uint8_t *blk) {
    dirty_ino_mark(dir_ino, INO_DIRTY_META_TX | INO_NEEDS_DEV_FLUSH);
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
    G.dirty_sb_csum = 1;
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

static uint32_t blk_alloc_hint[32];
static uint32_t ino_alloc_hint[32];

static int find_first_zero_bit(const uint8_t *bm, uint32_t start, uint32_t limit) {
    uint32_t b = start;
    while (b < limit && (b & 63U) != 0U) {
        if (!(bm[b >> 3] & (1U << (b & 7U)))) return (int)b;
        b++;
    }
    while (b + 64U <= limit) {
        uint64_t w;
        memcpy(&w, bm + (b >> 3), 8);
        if (w != UINT64_MAX) {
            return (int)(b + (uint32_t)__builtin_ctzll(~w));
        }
        b += 64U;
    }
    while (b < limit) {
        if (!(bm[b >> 3] & (1U << (b & 7U)))) return (int)b;
        b++;
    }
    return -1;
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
        uint32_t start = (g < 32 && blk_alloc_hint[g] < gcnt) ? blk_alloc_hint[g] : 0;
        int found = find_first_zero_bit(bm, start, gcnt);
        if (found < 0 && start > 0) found = find_first_zero_bit(bm, 0, start);
        if (found >= 0) {
            uint32_t b = (uint32_t)found;
            uint64_t pblk = group_start_block(g) + b;
            bm[b >> 3] |= (uint8_t)(1U << (b & 7));
            if (g < 32) blk_alloc_hint[g] = b + 1;
            gd_set_u32_lohi(gd, 0x0C, 0x2C, fb - 1);
            gd_defer_bitmap_csum(g, gd, 0, bm);
            adjust_sb_free_counts(-1, 0);
            return pblk;
        }
    }
    return 0;
}

/* A block being freed may be handed out again as file data, which is not
 * journaled. Whatever the journal would still write there is withdrawn. */
static void journal_forget(uint64_t pblk) {
    int32_t cs = cache_lookup_slot(pblk);
    if (cs >= 0) {
        struct cache_slot_meta *m = &G.cache_meta[cs];
        clear_slot_dirty(m);
        if (m->in_tx) {
            for (int i = 0; i < G.tx_meta_cnt; i++) {
                if (G.tx_meta[i] == pblk) { G.tx_meta[i] = G.tx_meta[--G.tx_meta_cnt]; break; }
            }
            m->in_tx = 0;
        }
        m->is_meta = 0;
    }
    if (G.j_logged && G.j_logged[j_logged_slot(pblk)] != 0) {
        if (G.revoke_cnt < MAX_TX_REVOKE) G.revoke[G.revoke_cnt++] = pblk;
        else G.revoke_overflow = 1;
    }
}

static void free_block(uint64_t pblk) {
    if (pblk < G.first_data_block || pblk >= G.total_blocks) return;
    dirblk_cancel_deferred_csum(pblk);
    journal_forget(pblk);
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
        if (g < 32 && b < blk_alloc_hint[g]) blk_alloc_hint[g] = b;
        uint32_t fb = gd_get_u32_lohi(gd, 0x0C, 0x2C);
        gd_set_u32_lohi(gd, 0x0C, 0x2C, fb + 1);
        gd_defer_bitmap_csum(g, gd, 0, bm);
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
        uint32_t min_i = (g == 0 && G.first_ino > 1U) ? (G.first_ino - 1U) : 0U;
        uint32_t start = (g < 32 && ino_alloc_hint[g] >= min_i && ino_alloc_hint[g] < G.inodes_per_group)
            ? ino_alloc_hint[g] : min_i;
        int found = find_first_zero_bit(bm, start, G.inodes_per_group);
        if (found < 0 && start > min_i) found = find_first_zero_bit(bm, min_i, start);
        if (found >= 0) {
            uint32_t i = (uint32_t)found;
            uint32_t ino = g * G.inodes_per_group + i + 1;
            bm[i >> 3] |= (uint8_t)(1U << (i & 7));
            if (g < 32) ino_alloc_hint[g] = i + 1;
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
            gd_defer_bitmap_csum(g, gd, 1, bm);
            adjust_sb_free_counts(0, -1);
            return ino;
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
        if (g < 32 && i < ino_alloc_hint[g]) ino_alloc_hint[g] = i;
        uint32_t fi = gd_get_u32_lohi(gd, 0x0E, 0x2E);
        gd_set_u32_lohi(gd, 0x0E, 0x2E, fi + 1);
        if (is_dir) {
            uint32_t ud = gd_get_u32_lohi(gd, 0x10, 0x30);
            if (ud > 0) gd_set_u32_lohi(gd, 0x10, 0x30, ud - 1);
        }
        gd_defer_bitmap_csum(g, gd, 1, bm);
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

static uint64_t extent_lookup_node_span_at(const uint8_t *hdr, uint32_t lblk, uint32_t *out_run,
                                          uint16_t max_entries, int max_depth, int expected_depth) {
    *out_run = 1U;
    if (get16(hdr, 0) != EXT4_EXT_MAGIC) return 0;
    uint16_t entries = get16(hdr, 2);
    uint16_t depth = get16(hdr, 6);
    if (entries > max_entries || depth > (uint16_t)max_depth) return 0;
    if (expected_depth >= 0 && (int)depth != expected_depth) return 0;
    if (depth == 0) {
        for (uint16_t i = 0; i < entries; i++) {
            const uint8_t *ee = hdr + 12 + (size_t)i * 12;
            uint32_t eb = get32(ee, 0);
            uint16_t raw_el = get16(ee, 4);
            uint16_t el = raw_el & 0x7fffU; /* handle unwritten mask cleanly */
            if (lblk < eb) {
                *out_run = eb - lblk;
                return 0;
            }
            if ((uint64_t)lblk < (uint64_t)eb + el) {
                *out_run = (uint32_t)(((uint64_t)eb + el) - lblk);
                if (raw_el > 32768U) return 0; /* unwritten extent reads zero */
                uint64_t pblk = ext4_extent_pblk(ee) + (lblk - eb);
                if (pblk < G.first_data_block || (G.total_blocks > 0 && pblk >= G.total_blocks)) return 0;
                return pblk;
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
    if (child < G.first_data_block || (G.total_blocks > 0 && child >= G.total_blocks)) return 0;
    const uint8_t *cb = blk_get_ro(child);
    return cb ? extent_lookup_node_span_at(cb, lblk, out_run, 340U, max_depth, (int)depth - 1) : 0;
}

static uint64_t extent_lookup_node_span(const uint8_t *hdr, uint32_t lblk, uint32_t *out_run) {
    return extent_lookup_node_span_at(hdr, lblk, out_run, 4U, 5, -1);
}

static uint64_t inode_get_block_span(const uint8_t *inop, uint32_t lblk, uint32_t *out_run) {
    uint32_t iflags = get32(inop, 0x20);
    if (iflags & EXT4_EXTENTS_FL) {
        return extent_lookup_node_span(inop + 0x28, lblk, out_run);
    }
    *out_run = 1U;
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

static uint64_t inode_get_block(const uint8_t *inop, uint32_t lblk) {
    uint32_t run = 1U;
    return inode_get_block_span(inop, lblk, &run);
}

static void inode_add_i_blocks(uint8_t *inop, int64_t delta_4k) {
    uint64_t cur = get32(inop, 0x1C);
    int64_t next = (int64_t)cur + delta_4k * 8LL;
    if (next < 0) next = 0;
    put32(inop, 0x1C, (uint32_t)next);
}

static uint64_t inode_get_xattr_blk(const uint8_t *inop) {
    uint64_t blk = get32(inop, 0x68);
    if (G.desc_size >= 64) blk |= ((uint64_t)get16(inop, 0x76) << 32);
    return blk;
}

static void inode_set_xattr_blk(uint8_t *inop, uint64_t blk) {
    put32(inop, 0x68, (uint32_t)(blk & 0xffffffffU));
    if (G.desc_size >= 64) put16(inop, 0x76, (uint16_t)(blk >> 32));
}

static void xattr_blk_update_csum(uint64_t blk, uint8_t *buf) {
    if (!G.has_csum) return;
    put32(buf, 16, 0);
    uint8_t le[8];
    put64(le, 0, blk);
    uint32_t c = crc32c_raw(G.csum_seed, le, 8);
    c = crc32c_raw(c, buf, 4096);
    put32(buf, 16, c);
}

static void free_inode_xattr_block(uint8_t *inop) {
    uint64_t xblk = inode_get_xattr_blk(inop);
    if (!xblk) return;
    uint8_t *xb = blk_get_meta_rw(xblk);
    if (xb && get32(xb, 0) == EXT4_XATTR_MAGIC) {
        uint32_t rc = get32(xb, 4);
        if (rc > 1U) {
            put32(xb, 4, rc - 1U);
            xattr_blk_update_csum(xblk, xb);
        } else {
            free_block(xblk);
        }
    } else {
        free_block(xblk);
    }
    inode_set_xattr_blk(inop, 0);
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
    uint16_t ft_free = get16(inop, 0) & EXT2_S_IFMT;
    if (ft_free == EXT2_S_IFCHR || ft_free == EXT2_S_IFBLK || ft_free == EXT2_S_IFIFO || ft_free == EXT2_S_IFSOCK) {
        memset(inop + 0x28, 0, 60);
        put32(inop, 0x1C, 0);
        return;
    }
    if ((get16(inop, 0) & EXT2_S_IFMT) == EXT2_S_IFLNK && get32(inop, 0x1C) == 0 && !(iflags & EXT4_EXTENTS_FL)) {
        memset(inop + 0x28, 0, 60);
        return;
    }
    if (iflags & EXT4_EXTENTS_FL) {
        uint8_t *root = inop + 0x28;
        if (get16(root, 0) == EXT4_EXT_MAGIC) {
            uint16_t entries = get16(root, 2);
            if (entries > 4U) entries = 4U;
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
                    if (leaf < G.first_data_block || leaf >= G.total_blocks) continue;
                    const uint8_t *lb = blk_get_ro(leaf);
                    if (lb && get16(lb, 0) == EXT4_EXT_MAGIC && get16(lb, 6) == 0) {
                        uint16_t le = get16(lb, 2);
                        if (le > 340U) le = 340U;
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

    if (!G.j_map[0] || blk_read_raw(G.j_map[0], G.jsb_buf) != 0) return -EIO;
    const uint8_t *jsb = G.jsb_buf;
    if (get32be(jsb, 0) != JBD2_MAGIC_NUMBER || get32be(jsb, 4) != JBD2_SUPERBLOCK_V2) return -EINVAL;
    G.jsb_valid = 1;
    G.j_maxlen = get32be(jsb, 16);
    if (G.j_maxlen > G.j_map_len) G.j_maxlen = G.j_map_len;
    G.j_first = get32be(jsb, 20);
    G.j_seq = get32be(jsb, 24);
    G.j_incompat = get32be(jsb, 40);
    memcpy(G.j_uuid, jsb + 48, 16);
    G.j_csum_seed = crc32c_raw(0xffffffffU, G.j_uuid, 16);
    G.j_cur_blk = G.j_first;
    G.j_logged_cap = 1024U;
    while (G.j_logged_cap < 2U * G.j_maxlen) G.j_logged_cap *= 2U;
    free(G.j_logged);
    G.j_logged = (uint64_t *)calloc(G.j_logged_cap, sizeof(uint64_t));
    if (!G.j_logged) return -ENOMEM;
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

    uint32_t tx_cnt = 0, blk_cnt = 0;
    uint8_t tmp[4096];
    struct { uint64_t home; uint32_t jdata; uint32_t flags; uint32_t csum; } tags[512];
    /* The first pass collects what committed transactions revoke, the second
     * writes home every copy that no transaction from its own on revokes. */
    struct revoked { uint64_t blk; uint32_t seq; } *rev = NULL;
    size_t rev_cnt = 0, rev_cap = 0;
    uint32_t first_seq = seq;

    for (int pass = 0; pass < 2; pass++) {
    uint32_t jblk = start, steps = 0;
    size_t rev_committed = 0;
    seq = first_seq;
    tx_cnt = 0;
    while (steps < G.j_maxlen) {
        if (!G.j_map[jblk] || blk_read_raw(G.j_map[jblk], tmp) != 0) break;
        if (get32be(tmp, 0) != JBD2_MAGIC_NUMBER || get32be(tmp, 8) != seq) break;
        uint32_t btype = get32be(tmp, 4);
        steps++;
        if (btype == JBD2_REVOKE_BLOCK) {
            if ((G.j_incompat & JBD2_INCOMPAT_CSUM_V3) != 0) {
                uint32_t stored_rc = get32be(tmp, 4092);
                put32be(tmp, 4092, 0);
                if (crc32c_raw(G.j_csum_seed, tmp, 4096) != stored_rc) break;
            }
            size_t esz = (G.j_incompat & JBD2_INCOMPAT_64BIT) != 0 ? 8U : 4U;
            size_t end = get32be(tmp, 12);
            for (size_t at = 16; pass == 0 && at + esz <= end && at + esz <= 4096; at += esz) {
                if (rev_cnt == rev_cap) {
                    rev_cap = rev_cap ? rev_cap * 2 : 1024;
                    struct revoked *more = (struct revoked *)realloc(rev, rev_cap * sizeof(*rev));
                    if (!more) { free(rev); return -ENOMEM; }
                    rev = more;
                }
                rev[rev_cnt].blk = esz == 8 ? (((uint64_t)get32be(tmp, at) << 32) | get32be(tmp, at + 4)) : get32be(tmp, at);
                rev[rev_cnt].seq = seq;
                rev_cnt++;
            }
            jblk = jbd2_next(jblk);
            continue;
        }
        if (btype != JBD2_DESCRIPTOR_BLOCK) break;

        int is_v3 = (G.j_incompat & JBD2_INCOMPAT_CSUM_V3) != 0;
        int is_64 = (G.j_incompat & JBD2_INCOMPAT_64BIT) != 0;
        if (is_v3) {
            uint32_t stored_dc = get32be(tmp, 4092);
            uint32_t calc_dc = crc32c_raw(G.j_csum_seed, tmp, 4092);
            if (calc_dc != stored_dc) break;
        }
        size_t pos = 12, limit = is_v3 ? 4092 : 4096;
        uint32_t dj = jbd2_next(jblk);
        int ntags = 0;

        while (pos + (is_v3 ? 16U : (is_64 ? 12U : 8U)) <= limit && ntags < 512) {
            uint64_t home_blk = 0;
            uint32_t tflags = 0;
            uint32_t dcsum = 0;
            if (is_v3) {
                home_blk = (uint64_t)get32be(tmp, pos) | ((uint64_t)get32be(tmp, pos + 8) << 32);
                tflags = get32be(tmp, pos + 4);
                dcsum = get32be(tmp, pos + 12);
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
            tags[ntags].csum = dcsum;
            ntags++;
            dj = jbd2_next(dj);
            steps++;
            if (tflags & JBD2_FLAG_LAST_TAG) break;
        }
        if (ntags == 0 || !G.j_map[dj] || blk_read_raw(G.j_map[dj], tmp) != 0) break;
        if (get32be(tmp, 0) != JBD2_MAGIC_NUMBER || get32be(tmp, 4) != JBD2_COMMIT_BLOCK || get32be(tmp, 8) != seq) {
            break; /* uncommitted transaction */
        }
        if (is_v3) {
            uint32_t stored_cc = get32be(tmp, 16);
            put32be(tmp, 16, 0);
            uint32_t calc_cc = crc32c_raw(G.j_csum_seed, tmp, 4096);
            if (calc_cc != stored_cc) break;
            /* Verify every metadata block's v3 CRC32C before replaying any block */
            int all_ok = 1;
            uint8_t seq_be[4];
            put32be(seq_be, 0, seq);
            for (int i = 0; i < ntags; i++) {
                if (!G.j_map[tags[i].jdata] || blk_read_raw(G.j_map[tags[i].jdata], tmp) != 0) {
                    all_ok = 0; break;
                }
                uint32_t c = crc32c_raw(G.j_csum_seed, seq_be, 4);
                c = crc32c_raw(c, tmp, 4096);
                if (c != tags[i].csum) { all_ok = 0; break; }
            }
            if (!all_ok) break;
        }
        steps++;
        rev_committed = rev_cnt;
        for (int i = 0; pass == 1 && i < ntags; i++) {
            size_t r = 0;
            while (r < rev_cnt && !(rev[r].blk == tags[i].home && (int32_t)(rev[r].seq - seq) >= 0)) r++;
            if (r < rev_cnt) continue;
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
    if (pass == 0) rev_cnt = rev_committed;     /* not those of a transaction that never committed */
    }
    free(rev);

    put32be(jsb, 24, seq);
    put32be(jsb, 28, 0); /* s_start = 0 */
    jbd2_update_jsb_csum(jsb);
    blk_write_raw(G.j_map[0], jsb);
    memcpy(G.jsb_buf, jsb, 4096);
    G.jsb_valid = 1;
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
    fsync(G.dev_fd);
    G.dev_needs_flush = 0;
    cache_invalidate_all();
    printf("[lexfsd] jbd2: replayed %u tx (%u blocks)\n", tx_cnt, blk_cnt);
    fflush(stdout);
    return 0;
}

static int flush_tx_batch1(struct blk_batch_req *batch1, int *b1_cnt, int32_t *data_slots, int *d_cnt) {
    if (*b1_cnt <= 0) return 0;
    if (blk_batch_submit(batch1, *b1_cnt) != 0) return -EIO;
    for (int k = 0; k < *d_cnt; k++) {
        clear_slot_dirty(&G.cache_meta[data_slots[k]]);
    }
    *b1_cnt = 0;
    *d_cnt = 0;
    return 0;
}

static int checkpoint_journal(void) {
    if (!G.has_journal || !G.j_map) {
        int rc = flush_all_dirty_blocks();
        if (rc == 0) {
            G.j_has_uncheckpointed = 0;
            G.j_used_blks = 0;
        }
        return rc;
    }
    uint8_t *blk0 = blk_get_meta_rw(0);
    if (!blk0) return -EIO;
    uint32_t old_incompat = get32(blk0 + 1024, 0x60);
    put32(blk0 + 1024, 0x60, old_incompat & ~INCOMPAT_RECOVER);
    sb_update_csum(blk0);
    if (flush_all_dirty_blocks() != 0) return -EIO;
    /* Barrier: home blocks + clean superblock durable before clearing journal s_start */
    if (fsync(G.dev_fd) != 0) {
        if (errno == ESTALE) G.dev_stale = 1;
        return -EIO;
    }

    if (!G.jsb_valid) {
        if (blk_read_raw(G.j_map[0], G.jsb_buf) != 0) return -EIO;
        G.jsb_valid = 1;
    }
    put32be(G.jsb_buf, 24, G.j_seq);
    put32be(G.jsb_buf, 28, 0);
    jbd2_update_jsb_csum(G.jsb_buf);
    struct blk_batch_req batch4;
    batch4.byte_off = G.part_offset + G.j_map[0] * 4096ULL;
    batch4.buf_va = (uint64_t)(uintptr_t)G.jsb_buf;
    batch4.is_write = 1;
    batch4.pad = 0;
    if (blk_batch_submit(&batch4, 1) != 0) return -EIO;
    G.j_has_uncheckpointed = 0;
    G.j_used_blks = 0;
    j_logged_clear();
    return 0;
}

static int tx_commit(int crash_before_checkpoint, int do_checkpoint, int flush_dev) {
    flush_deferred_csums();
    if (G.tx_meta_cnt == 0) {
        int rc = flush_data_blocks();
        if (rc != 0) return rc;
        G.tx_dirty = 0;
        dirty_ino_clear_tx_bits();
        if (do_checkpoint && G.j_has_uncheckpointed) {
            G.in_tx_commit = 1;
            rc = checkpoint_journal();
            G.in_tx_commit = 0;
            return rc;
        }
        return 0;
    }

    if (!G.has_journal || !G.j_map) {
        int rc = flush_all_dirty_blocks();
        if (rc == 0) {
            G.tx_dirty = 0;
            dirty_ino_clear_tx_bits();
        }
        return rc;
    }

    G.in_tx_commit = 1;

    /* Ensure block 0 has INCOMPAT_RECOVER set during active journal window */
    if (!G.j_has_uncheckpointed) {
        uint8_t *blk0 = blk_get_meta_rw(0);
        if (!blk0) { G.in_tx_commit = 0; return -EIO; }
        uint32_t old_incompat = get32(blk0 + 1024, 0x60);
        put32(blk0 + 1024, 0x60, old_incompat | INCOMPAT_RECOVER);
        sb_update_csum(blk0);
    }

    uint32_t seq = G.j_seq;
    uint32_t tx_start = G.j_cur_blk;
    uint32_t cur = tx_start;

    uint8_t *desc = G.j_desc_buf;
    memset(desc, 0, 4096);
    put32be(desc, 0, JBD2_MAGIC_NUMBER);
    put32be(desc, 4, JBD2_DESCRIPTOR_BLOCK);
    put32be(desc, 8, seq);

    int is_v3 = (G.j_incompat & JBD2_INCOMPAT_CSUM_V3) != 0;
    int is_64 = (G.j_incompat & JBD2_INCOMPAT_64BIT) != 0;
    size_t pos = 12;

    /* Single sorted batch (with v3 CRC32C): dirty data + journal metadata + desc + commit (+ jsb) */
    struct blk_batch_req batch1[MAX_BLK_BATCH];
    int32_t data_slots[MAX_BLK_BATCH];
    int b1_cnt = 0;
    int d_cnt = 0;

    /* Revoke blocks come first. A block freed and then made metadata again in
     * this transaction is not revoked: the copy below is the current one. */
    int nrev = 0;
    for (int i = 0; i < G.revoke_cnt; i++) {
        int k = 0;
        while (k < G.tx_meta_cnt && G.tx_meta[k] != G.revoke[i]) k++;
        if (k == G.tx_meta_cnt) G.revoke[nrev++] = G.revoke[i];
    }
    uint32_t rev_blks = 0;
    size_t esz = is_64 ? 8U : 4U;
    for (int done = 0; done < nrev; ) {
        uint8_t *rb = G.j_rev_buf + (size_t)rev_blks * 4096U;
        memset(rb, 0, 4096);
        put32be(rb, 0, JBD2_MAGIC_NUMBER);
        put32be(rb, 4, JBD2_REVOKE_BLOCK);
        put32be(rb, 8, seq);
        size_t at = 16;
        while (done < nrev && at + esz <= 4092U) {
            if (is_64) { put32be(rb, at, (uint32_t)(G.revoke[done] >> 32)); put32be(rb, at + 4, (uint32_t)G.revoke[done]); }
            else put32be(rb, at, (uint32_t)G.revoke[done]);
            at += esz;
            done++;
        }
        put32be(rb, 12, (uint32_t)at);
        if (is_v3) put32be(rb, 4092, crc32c_raw(G.j_csum_seed, rb, 4096));
        batch1[b1_cnt].byte_off = G.part_offset + G.j_map[cur] * 4096ULL;
        batch1[b1_cnt].buf_va = (uint64_t)(uintptr_t)rb;
        batch1[b1_cnt].is_write = 1;
        batch1[b1_cnt].pad = 0;
        b1_cnt++;
        rev_blks++;
        cur = jbd2_next(cur);
    }
    uint32_t data_j = jbd2_next(cur);

    uint32_t dcur = G.dirty_count;
    while (dcur > 0) {
        dcur--;
        uint32_t s = G.dirty_list[dcur];
        struct cache_slot_meta *m = &G.cache_meta[s];
        if (m->valid && m->dirty && !m->is_meta) {
            batch1[b1_cnt].byte_off = G.part_offset + m->blk_no * 4096ULL;
            batch1[b1_cnt].buf_va = (uint64_t)(uintptr_t)slot_ptr(s);
            batch1[b1_cnt].is_write = 1;
            batch1[b1_cnt].pad = 0;
            b1_cnt++;
            data_slots[d_cnt++] = (int32_t)s;
            if (b1_cnt == MAX_BLK_BATCH) {
                if (flush_tx_batch1(batch1, &b1_cnt, data_slots, &d_cnt) != 0) {
                    G.in_tx_commit = 0;
                    return -EIO;
                }
            }
        }
    }

    for (int i = 0; i < G.tx_meta_cnt; i++) {
        uint64_t hblk = G.tx_meta[i];
        const uint8_t *src = blk_get_ro(hblk);
        if (!src) { G.in_tx_commit = 0; return -EIO; }
        uint8_t *jbuf = G.jbuf_arena + ((size_t)i << 12);
        memcpy(jbuf, src, 4096);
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

        batch1[b1_cnt].byte_off = G.part_offset + G.j_map[data_j] * 4096ULL;
        batch1[b1_cnt].buf_va = (uint64_t)(uintptr_t)jbuf;
        batch1[b1_cnt].is_write = 1;
        batch1[b1_cnt].pad = 0;
        b1_cnt++;
        if (b1_cnt == MAX_BLK_BATCH) {
            if (flush_tx_batch1(batch1, &b1_cnt, data_slots, &d_cnt) != 0) {
                G.in_tx_commit = 0;
                return -EIO;
            }
        }
        data_j = jbd2_next(data_j);
    }
    if (is_v3) {
        uint32_t c = crc32c_raw(G.j_csum_seed, desc, 4092);
        put32be(desc, 4092, c);
    }
    batch1[b1_cnt].byte_off = G.part_offset + G.j_map[cur] * 4096ULL;
    batch1[b1_cnt].buf_va = (uint64_t)(uintptr_t)desc;
    batch1[b1_cnt].is_write = 1;
    batch1[b1_cnt].pad = 0;
    b1_cnt++;

    /* Build JBD2 commit block (+ JBD2 superblock s_start = tx_start if first uncheckpointed tx) */
    uint8_t *comm = G.j_comm_buf;
    memset(comm, 0, 4096);
    put32be(comm, 0, JBD2_MAGIC_NUMBER);
    put32be(comm, 4, JBD2_COMMIT_BLOCK);
    put32be(comm, 8, seq);
    if (is_v3) {
        comm[12] = 4; comm[13] = 4; /* CRC32C */
        uint32_t c = crc32c_raw(G.j_csum_seed, comm, 4096);
        put32be(comm, 16, c);
    }

    int need_jsb = !G.j_has_uncheckpointed;
    if (need_jsb) {
        if (!G.jsb_valid) {
            if (blk_read_raw(G.j_map[0], G.jsb_buf) != 0) { G.in_tx_commit = 0; return -EIO; }
            G.jsb_valid = 1;
        }
        put32be(G.jsb_buf, 24, seq);
        put32be(G.jsb_buf, 28, tx_start);
        G.j_incompat |= JBD2_INCOMPAT_REVOKE;
        put32be(G.jsb_buf, 40, get32be(G.jsb_buf, 40) | JBD2_INCOMPAT_REVOKE);
        jbd2_update_jsb_csum(G.jsb_buf);
    }

    int need_split = (flush_dev && G.strict_barrier);
    if (is_v3 && !need_split) {
        /* JBD2 v3 checksums protect desc + every metadata block + commit: submit in 1 coalesced batch! */
        if (b1_cnt + (need_jsb ? 2 : 1) > MAX_BLK_BATCH) {
            if (flush_tx_batch1(batch1, &b1_cnt, data_slots, &d_cnt) != 0) {
                G.in_tx_commit = 0;
                return -EIO;
            }
        }
        batch1[b1_cnt].byte_off = G.part_offset + G.j_map[data_j] * 4096ULL;
        batch1[b1_cnt].buf_va = (uint64_t)(uintptr_t)comm;
        batch1[b1_cnt].is_write = 1;
        batch1[b1_cnt].pad = 0;
        b1_cnt++;
        if (need_jsb) {
            batch1[b1_cnt].byte_off = G.part_offset + G.j_map[0] * 4096ULL;
            batch1[b1_cnt].buf_va = (uint64_t)(uintptr_t)G.jsb_buf;
            batch1[b1_cnt].is_write = 1;
            batch1[b1_cnt].pad = 0;
            b1_cnt++;
        }
        if (flush_tx_batch1(batch1, &b1_cnt, data_slots, &d_cnt) != 0) {
            G.in_tx_commit = 0;
            return -EIO;
        }
    } else {
        if (flush_tx_batch1(batch1, &b1_cnt, data_slots, &d_cnt) != 0) {
            G.in_tx_commit = 0;
            return -EIO;
        }
        if (need_split) {
            /* Bare-metal NVMe ordered-data barrier: data + jbuf + desc durable before commit. */
            if (dev_flush_barrier() != 0) {
                G.in_tx_commit = 0;
                return -EIO;
            }
        }
        struct blk_batch_req batch2[2];
        int b2_cnt = 1;
        batch2[0].byte_off = G.part_offset + G.j_map[data_j] * 4096ULL;
        batch2[0].buf_va = (uint64_t)(uintptr_t)comm;
        batch2[0].is_write = 1;
        batch2[0].pad = 0;
        if (need_jsb) {
            batch2[1].byte_off = G.part_offset + G.j_map[0] * 4096ULL;
            batch2[1].buf_va = (uint64_t)(uintptr_t)G.jsb_buf;
            batch2[1].is_write = 1;
            batch2[1].pad = 0;
            b2_cnt = 2;
        }
        if (blk_batch_submit(batch2, b2_cnt) != 0) { G.in_tx_commit = 0; return -EIO; }
    }

    G.j_used_blks += (uint32_t)(2 + G.tx_meta_cnt) + rev_blks;
    for (int i = 0; i < G.tx_meta_cnt; i++) G.j_logged[j_logged_slot(G.tx_meta[i])] = G.tx_meta[i] + 1U;
    int checkpoint_now = do_checkpoint || G.revoke_overflow;    /* more than the records could name */
    G.revoke_cnt = 0;
    G.revoke_overflow = 0;
    G.j_seq = seq + 1;
    G.j_cur_blk = jbd2_next(data_j);
    G.j_has_uncheckpointed = 1;
    clear_tx_meta_flags();
    G.tx_dirty = 0;
    dirty_ino_clear_tx_bits();

    if (crash_before_checkpoint) {
        /* Simulate sudden power loss right after journal commit! */
        fsync(G.dev_fd);
        _exit(99);
    }

    uint32_t j_avail = (G.j_maxlen > G.j_first) ? (G.j_maxlen - G.j_first) : 0U;
    if (checkpoint_now || G.j_used_blks + (uint32_t)(MAX_TX_DIRTY + REVOKE_BLKS) + 32U >= j_avail || G.j_used_blks * 2U >= j_avail) {
        if (checkpoint_journal() != 0) { G.in_tx_commit = 0; return -EIO; }
    }

    G.in_tx_commit = 0;
    return 0;
}

static int mark_tx_dirty(void) {
    G.tx_dirty = 1;
    uint32_t unpinned = (G.num_slots > G.pinned_ro_pages) ? (uint32_t)(G.num_slots - G.pinned_ro_pages) : 0U;
    uint32_t dirty_thresh = (unpinned * 3U) / 4U;
    if (dirty_thresh < 512U) dirty_thresh = 512U;
    if (dirty_thresh > 16384U) dirty_thresh = 16384U;
    int meta_lim = MAX_TX_DIRTY - 16;
    if (G.has_journal && G.j_maxlen > G.j_first + 32U) {
        uint32_t j_safe = G.j_maxlen - G.j_first - 32U;
        if ((uint32_t)meta_lim > j_safe) meta_lim = (int)j_safe;
    }
    if (G.dirty_count >= dirty_thresh || G.tx_meta_cnt >= meta_lim) {
        return tx_commit(0, 0, 0);
    }
    return 0;
}

static int dev_flush_barrier(void) {
    if (G.dev_stale) return -EIO;
    if (fsync(G.dev_fd) != 0) {
        if (errno == ESTALE) G.dev_stale = 1;
        return -EIO;
    }
    G.dev_needs_flush = 0;
    dirty_ino_clear_flush_bits();
    return 0;
}

static int sync_tx(int do_checkpoint) {
    if (G.tx_dirty || G.tx_meta_cnt > 0 || (do_checkpoint && (G.dirty_count > 0 || G.j_has_uncheckpointed))) {
        int rc = tx_commit(0, do_checkpoint, 1);
        if (rc != 0) return rc;
    } else if (G.dirty_count > 0) {
        int rc = flush_data_blocks();
        if (rc != 0) return rc;
    }
    if (G.dev_stale) return -EIO;
    if (G.dev_needs_flush || do_checkpoint) {
        return dev_flush_barrier();
    }
    return 0;
}

static int sync_ino(uint32_t ino, int is_datasync) {
    if (ino == 0) return sync_tx(0);
    uint8_t flags = dirty_ino_get(ino);
    int has_data = has_dirty_data_for_ino(ino);
    int need_meta = ((flags & INO_DIRTY_META_TX) != 0) || (!is_datasync && (flags & INO_DIRTY_MTIME_TX) != 0);
    int need_flush = ((flags & INO_NEEDS_DEV_FLUSH) != 0);
    if (!has_data && !need_meta && !need_flush) {
        return 0; /* Inode data & metadata are already durable on disk! */
    }
    if (need_meta && (G.tx_dirty || G.tx_meta_cnt > 0)) {
        int rc = tx_commit(0, 0, 1);
        if (rc != 0) return rc;
    } else if (has_data) {
        int rc = (G.dirty_data_count <= 2048U) ? flush_data_blocks() : flush_data_blocks_for_ino(ino);
        if (rc < 0) return rc;
    }
    if (G.dev_stale) return -EIO;
    if (G.dev_needs_flush) {
        return dev_flush_barrier();
    }
    return 0;
}

/* Compact zero-malloc 2-way set-associative dentry hash cache (positive + negative -ENOENT) */
#define DCACHE_SETS     1024U /* 2048 entries total (~152 KiB BSS) */
#define DCACHE_SET_MASK (DCACHE_SETS - 1U)
#define DCACHE_NAME_MAX 64U

struct dcache_entry {
    uint32_t parent_ino;
    uint32_t child_ino; /* 0 = negative (-ENOENT) entry */
    uint8_t  valid;
    uint8_t  name_len;
    char     name[DCACHE_NAME_MAX];
};

static struct dcache_entry g_dcache[DCACHE_SETS][2];
static uint8_t g_dcache_rr[DCACHE_SETS];

static inline uint32_t dcache_hash(uint32_t parent_ino, const char *name, size_t nlen) {
    uint64_t h = 14695981039346656037ULL ^ (uint64_t)parent_ino;
    h *= 1099511628211ULL;
    for (size_t i = 0; i < nlen; i++) {
        h ^= (uint8_t)name[i];
        h *= 1099511628211ULL;
    }
    h ^= (h >> 33);
    return (uint32_t)(h & DCACHE_SET_MASK);
}

static void dcache_invalidate_all(void) {
    memset(g_dcache, 0, sizeof(g_dcache));
    memset(g_dcache_rr, 0, sizeof(g_dcache_rr));
}

static void dcache_invalidate_dir(uint32_t dir_ino) {
    for (uint32_t s = 0; s < DCACHE_SETS; s++) {
        if (g_dcache[s][0].valid && g_dcache[s][0].parent_ino == dir_ino) g_dcache[s][0].valid = 0;
        if (g_dcache[s][1].valid && g_dcache[s][1].parent_ino == dir_ino) g_dcache[s][1].valid = 0;
    }
}

static void dcache_invalidate_one(uint32_t dir_ino, const char *name, size_t nlen) {
    if (nlen == 0 || nlen > DCACHE_NAME_MAX) return;
    uint32_t s = dcache_hash(dir_ino, name, nlen);
    for (int w = 0; w < 2; w++) {
        struct dcache_entry *e = &g_dcache[s][w];
        if (e->valid && e->parent_ino == dir_ino && (size_t)e->name_len == nlen &&
            memcmp(e->name, name, nlen) == 0) {
            e->valid = 0;
        }
    }
}

static int dcache_lookup(uint32_t dir_ino, const char *name, size_t nlen, uint32_t *out_ino) {
    if (nlen == 0 || nlen > DCACHE_NAME_MAX) return 0;
    uint32_t s = dcache_hash(dir_ino, name, nlen);
    for (int w = 0; w < 2; w++) {
        const struct dcache_entry *e = &g_dcache[s][w];
        if (e->valid && e->parent_ino == dir_ino && (size_t)e->name_len == nlen &&
            memcmp(e->name, name, nlen) == 0) {
            *out_ino = e->child_ino;
            return 1;
        }
    }
    return 0;
}

static void dcache_put(uint32_t dir_ino, const char *name, size_t nlen, uint32_t child_ino) {
    if (nlen == 0 || nlen > DCACHE_NAME_MAX) return;
    uint32_t s = dcache_hash(dir_ino, name, nlen);
    int target = -1;
    for (int w = 0; w < 2; w++) {
        struct dcache_entry *e = &g_dcache[s][w];
        if (e->valid && e->parent_ino == dir_ino && (size_t)e->name_len == nlen &&
            memcmp(e->name, name, nlen) == 0) {
            e->child_ino = child_ino;
            return;
        }
        if (!e->valid && target < 0) target = w;
    }
    if (target < 0) {
        target = (int)(g_dcache_rr[s] & 1U);
        g_dcache_rr[s] ^= 1U;
    }
    struct dcache_entry *e = &g_dcache[s][target];
    e->parent_ino = dir_ino;
    e->child_ino = child_ino;
    e->name_len = (uint8_t)nlen;
    memcpy(e->name, name, nlen);
    e->valid = 1;
}

/* Directory & path resolution */
static int dir_lookup_one(uint32_t dir_ino, const char *name, size_t nlen, uint32_t *out_ino) {
    uint32_t cached_ino = 0;
    if (dcache_lookup(dir_ino, name, nlen, &cached_ino)) {
        if (cached_ino == 0) return -ENOENT;
        *out_ino = cached_ino;
        return 0;
    }
    uint64_t iblk = 0; size_t ioff = 0;
    int rc = locate_inode(dir_ino, &iblk, &ioff);
    if (rc != 0) return rc;
    const uint8_t *ip = blk_get_ro(iblk);
    if (!ip) return -EIO;
    uint8_t dino_snap[256];
    size_t icopy = G.inode_size <= sizeof(dino_snap) ? (size_t)G.inode_size : sizeof(dino_snap);
    memcpy(dino_snap, ip + ioff, icopy);
    const uint8_t *dino = dino_snap;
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
                dcache_put(dir_ino, name, nlen, e_ino);
                *out_ino = e_ino;
                return 0;
            }
            off += rec_len;
        }
    }
    dcache_put(dir_ino, name, nlen, 0);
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

static uint32_t g_req_uid = 0;
static uint32_t g_req_gid = 0;
static uint32_t g_req_supp_count = 0;
static uint32_t g_req_supp_gids[16];

static int ext4_has_gid(uint32_t gid) {
    if (gid == g_req_gid) return 1;
    for (uint32_t i = 0; i < g_req_supp_count; i++) {
        if (g_req_supp_gids[i] == gid) return 1;
    }
    return 0;
}

static inline uint32_t inode_get_uid(const uint8_t *inop) {
    return (uint32_t)get16(inop, 0x02) | ((uint32_t)get16(inop, 0x78) << 16);
}

static inline uint32_t inode_get_gid(const uint8_t *inop) {
    return (uint32_t)get16(inop, 0x18) | ((uint32_t)get16(inop, 0x7A) << 16);
}

static inline void inode_set_uid(uint8_t *inop, uint32_t uid) {
    put16(inop, 0x02, (uint16_t)(uid & 0xffffU));
    put16(inop, 0x78, (uint16_t)((uid >> 16) & 0xffffU));
}

static inline void inode_set_gid(uint8_t *inop, uint32_t gid) {
    put16(inop, 0x18, (uint16_t)(gid & 0xffffU));
    put16(inop, 0x7A, (uint16_t)((gid >> 16) & 0xffffU));
}

static int ext4_dac_check(uint32_t caller_uid, uint32_t caller_gid, const uint8_t *inop, uint32_t want_rwx) {
    if (want_rwx == 0U) return 1;
    uint16_t mode = get16(inop, 0);
    if (caller_uid == 0U) {
        if ((want_rwx & 1U) && (mode & EXT2_S_IFMT) != EXT2_S_IFDIR && (mode & 0111U) == 0U) {
            return 0;
        }
        return 1;
    }
    uint32_t i_uid = inode_get_uid(inop);
    uint32_t i_gid = inode_get_gid(inop);
    uint32_t shift = (caller_uid == i_uid) ? 6U : ((caller_gid == i_gid || ext4_has_gid(i_gid)) ? 3U : 0U);
    uint32_t perms = ((uint32_t)mode >> shift) & 7U;
    return (perms & want_rwx) == want_rwx;
}

static int g_resolve_world_x = 1;

static int ext4_traverse_check_ino(uint32_t caller_uid, uint32_t caller_gid, uint32_t ino) {
    uint64_t iblk = 0; size_t ioff = 0;
    int rc = locate_inode(ino, &iblk, &ioff);
    if (rc != 0) return rc;
    const uint8_t *ip = blk_get_ro(iblk);
    if (!ip) return -EIO;
    if ((get16(ip + ioff, 0) & 0111U) != 0111U) g_resolve_world_x = 0;
    return ext4_dac_check(caller_uid, caller_gid, ip + ioff, 1U) ? 0 : -EACCES;
}

static int ext4_dac_check_ino(uint32_t caller_uid, uint32_t caller_gid, uint32_t ino, uint32_t want_rwx) {
    uint64_t iblk = 0; size_t ioff = 0;
    int rc = locate_inode(ino, &iblk, &ioff);
    if (rc != 0) return rc;
    const uint8_t *ip = blk_get_ro(iblk);
    if (!ip) return -EIO;
    return ext4_dac_check(caller_uid, caller_gid, ip + ioff, want_rwx) ? 0 : -EACCES;
}

static int ext4_sticky_check(uint32_t caller_uid, uint32_t dir_ino, uint32_t target_ino) {
    if (caller_uid == 0U) return 0;
    uint64_t dib = 0; size_t dio = 0;
    int rc = locate_inode(dir_ino, &dib, &dio);
    if (rc != 0) return rc;
    const uint8_t *dip = blk_get_ro(dib);
    if (!dip) return -EIO;
    uint16_t dmode = get16(dip + dio, 0);
    if ((dmode & 01000U) == 0U) return 0;
    if (caller_uid == inode_get_uid(dip + dio)) return 0;
    uint64_t tib = 0; size_t tio = 0;
    rc = locate_inode(target_ino, &tib, &tio);
    if (rc != 0) return rc;
    const uint8_t *tip = blk_get_ro(tib);
    if (!tip) return -EIO;
    return (caller_uid == inode_get_uid(tip + tio)) ? 0 : -EACCES;
}

static int ext4_xattr_perm(uint32_t caller_uid, uint32_t caller_gid, uint32_t ino, const char *name, int is_write) {
    uint64_t ib = 0; size_t io = 0;
    int rc = locate_inode(ino, &ib, &io);
    if (rc != 0) return rc;
    const uint8_t *ip = blk_get_ro(ib);
    if (!ip) return -EIO;
    const uint8_t *inop = ip + io;
    if (name != NULL) {
        if (strncmp(name, "trusted.", 8) == 0 ||
            strncmp(name, "security.", 9) == 0 ||
            strncmp(name, "system.", 7) == 0) {
            if (caller_uid != 0U) return -EPERM;
            return 0;
        }
        if (strncmp(name, "user.", 5) == 0) {
            uint16_t ft = get16(inop, 0) & EXT2_S_IFMT;
            if (ft != EXT2_S_IFREG && ft != EXT2_S_IFDIR) return is_write ? -EPERM : -ENODATA;
            if (is_write) {
                if (caller_uid != 0U && caller_uid != inode_get_uid(inop)) return -EPERM;
                if (!ext4_dac_check(caller_uid, caller_gid, inop, 2U)) return -EACCES;
            } else {
                if (!ext4_dac_check(caller_uid, caller_gid, inop, 4U)) return -EACCES;
            }
            return 0;
        }
        return -EOPNOTSUPP;
    }
    if (!ext4_dac_check(caller_uid, caller_gid, inop, 4U)) return -EACCES;
    return 0;
}

static int count_rel_depth(const char *rel) {
    int d = 0;
    const char *p = rel;
    while (*p) {
        while (*p == '/') p++;
        if (!*p) break;
        const char *sl = strchr(p, '/');
        size_t clen = sl ? (size_t)(sl - p) : strlen(p);
        if (!(clen == 1 && p[0] == '.')) d++;
        if (!sl) break;
        p = sl;
    }
    return d;
}

static int resolve_rel_dir(const char *rel, uint32_t *out_ino) {
    uint32_t cur = EXT2_ROOT_INO;
    const char *p = rel;
    while (*p) {
        while (*p == '/') p++;
        if (!*p) break;
        const char *sl = strchr(p, '/');
        size_t clen = sl ? (size_t)(sl - p) : strlen(p);
        if (clen == 1 && p[0] == '.') {
            if (!sl) break;
            p = sl;
            continue;
        }
        int trc = ext4_traverse_check_ino(g_req_uid, g_req_gid, cur);
        if (trc != 0) return trc;
        uint32_t next_ino = 0;
        int rc = dir_lookup_one(cur, p, clen, &next_ino);
        if (rc != 0) return rc;
        uint64_t iblk = 0; size_t ioff = 0;
        rc = locate_inode(next_ino, &iblk, &ioff);
        if (rc != 0) return rc;
        const uint8_t *ip = blk_get_ro(iblk);
        if (!ip) return -EIO;
        if ((get16(ip + ioff, 0) & EXT2_S_IFMT) != EXT2_S_IFDIR) return -ENOTDIR;
        cur = next_ino;
        if (!sl) break;
        p = sl;
    }
    *out_ino = cur;
    return 0;
}

static int resolve_path_openat2_step(const char *anchor_rel, int anchor_in_mnt, const char *start_rel, const char *path, int follow_last, uint32_t resolve_flags, uint32_t *out_ino, int depth) {
    if (depth > 32) return -ELOOP;
    size_t orig_len = strlen(path);
    int trailing_slash = (orig_len > 0 && path[orig_len - 1] == '/');
    int anchor_depth = anchor_in_mnt ? count_rel_depth(anchor_rel) : -1;
    uint32_t cur = EXT2_ROOT_INO;
    char cur_dir_path[LEXFS_PATH_MAX];
    cur_dir_path[0] = '\0';
    if (start_rel && start_rel[0]) {
        int rrc = resolve_rel_dir(start_rel, &cur);
        if (rrc != 0) return rrc;
        snprintf(cur_dir_path, sizeof(cur_dir_path), "%s", start_rel);
    }
    int cur_depth = count_rel_depth(cur_dir_path);

    const char *p = path;
    while (*p == '/') p++;
    if (*p == '\0') { *out_ino = cur; return 0; }

    while (*p) {
        int trc = ext4_traverse_check_ino(g_req_uid, g_req_gid, cur);
        if (trc != 0) return trc;
        const char *slash = strchr(p, '/');
        size_t clen = slash ? (size_t)(slash - p) : strlen(p);
        if (clen > 255U) return -ENAMETOOLONG;
        int is_last = (slash == NULL) || (*(slash + 1) == '\0');
        while (slash && *slash == '/') slash++;
        if (slash && *slash == '\0') is_last = 1;

        if (clen == 1 && p[0] == '.') {
            if (!slash || *slash == '\0') break;
            p = slash;
            continue;
        }
        if (clen == 2 && p[0] == '.' && p[1] == '.') {
            if (anchor_in_mnt && cur_depth <= anchor_depth) {
                if (resolve_flags & 0x08U) return -EXDEV; /* RESOLVE_BENEATH */
                if (resolve_flags & 0x10U) {             /* RESOLVE_IN_ROOT */
                    if (!slash || *slash == '\0') break;
                    p = slash;
                    continue;
                }
            }
            if (cur_depth == 0) {
                if (resolve_flags & 0x01U) return -EXDEV; /* RESOLVE_NO_XDEV */
                if (resolve_flags & 0x08U) return -EXDEV; /* RESOLVE_BENEATH */
                return -EXDEV;
            }
            uint32_t parent_ino = EXT2_ROOT_INO;
            int lrc = dir_lookup_one(cur, "..", 2, &parent_ino);
            if (lrc != 0) return lrc;
            cur = parent_ino;
            char *last_sl = strrchr(cur_dir_path, '/');
            if (last_sl) *last_sl = '\0';
            else cur_dir_path[0] = '\0';
            cur_depth--;
            if (!slash || *slash == '\0') break;
            p = slash;
            continue;
        }

        uint32_t next_ino = 0;
        int rc = dir_lookup_one(cur, p, clen, &next_ino);
        if (rc != 0) return rc;

        uint64_t iblk = 0; size_t ioff = 0;
        rc = locate_inode(next_ino, &iblk, &ioff);
        if (rc != 0) return rc;
        const uint8_t *ip = blk_get_ro(iblk);
        if (!ip) return -EIO;
        uint16_t mode = get16(ip + ioff, 0);

        if ((mode & EXT2_S_IFMT) == EXT2_S_IFLNK && (!is_last || follow_last || trailing_slash)) {
            if (resolve_flags & 0x04U) return -ELOOP; /* RESOLVE_NO_SYMLINKS */
            char tgt[LEXFS_PATH_MAX]; size_t tlen = 0;
            rc = read_symlink_target(next_ino, tgt, sizeof(tgt), &tlen);
            if (rc != 0) return rc;
            char combined[LEXFS_PATH_MAX];
            const char *trail = (is_last && trailing_slash) ? "/" : "";
            if (tgt[0] == '/') {
                if (resolve_flags & 0x08U) return -EXDEV; /* RESOLVE_BENEATH */
                if (resolve_flags & 0x01U) return -EXDEV; /* RESOLVE_NO_XDEV */
                if ((resolve_flags & 0x10U) && anchor_in_mnt) {
                    const char *t = tgt;
                    while (*t == '/') t++;
                    int nfmt = snprintf(combined, sizeof(combined), "%s%s%s%s", t, is_last ? "" : "/", is_last ? "" : slash, trail);
                    if (nfmt < 0 || (size_t)nfmt >= sizeof(combined)) return -ENAMETOOLONG;
                    return resolve_path_openat2_step(anchor_rel, anchor_in_mnt, anchor_rel, combined, follow_last, resolve_flags, out_ino, depth + 1);
                }
                const char *t = tgt;
                size_t mplen = strlen(g_mount_point);
                if (mplen > 1 && strncmp(t, g_mount_point, mplen) == 0 && t[mplen] == '/') {
                    t += mplen + 1;
                } else if (mplen > 1 && strcmp(t, g_mount_point) == 0) {
                    t = "";
                } else {
                    return -ENOENT;
                }
                int nfmt = snprintf(combined, sizeof(combined), "%s%s%s%s", t, is_last ? "" : "/", is_last ? "" : slash, trail);
                if (nfmt < 0 || (size_t)nfmt >= sizeof(combined)) return -ENAMETOOLONG;
                return resolve_path_openat2_step(anchor_rel, anchor_in_mnt, "", combined, follow_last, resolve_flags, out_ino, depth + 1);
            } else {
                int nfmt = snprintf(combined, sizeof(combined), "%s%s%s%s", tgt, is_last ? "" : "/", is_last ? "" : slash, trail);
                if (nfmt < 0 || (size_t)nfmt >= sizeof(combined)) return -ENAMETOOLONG;
                return resolve_path_openat2_step(anchor_rel, anchor_in_mnt, cur_dir_path, combined, follow_last, resolve_flags, out_ino, depth + 1);
            }
        }

        if (!is_last || trailing_slash) {
            if ((mode & EXT2_S_IFMT) != EXT2_S_IFDIR) return -ENOTDIR;
        }
        if (!is_last) {
            size_t cdl = strlen(cur_dir_path);
            if (cdl + 1 + clen < sizeof(cur_dir_path)) {
                if (cdl > 0) cur_dir_path[cdl++] = '/';
                memcpy(cur_dir_path + cdl, p, clen);
                cur_dir_path[cdl + clen] = '\0';
                cur_depth++;
            }
        }
        cur = next_ino;
        if (!slash || *slash == '\0') break;
        p = slash;
    }
    *out_ino = cur;
    return 0;
}

static int resolve_parent_and_base_openat2(const char *anchor_rel, int anchor_in_mnt, const char *path, uint32_t resolve_flags, uint32_t *out_parent, char *out_base, size_t cap) {
    char tmp[LEXFS_PATH_MAX];
    size_t plen = strlen(path);
    if (plen >= sizeof(tmp)) return -ENAMETOOLONG;
    memcpy(tmp, path, plen + 1);
    size_t len = plen;
    while (len > 0 && tmp[len - 1] == '/') tmp[--len] = '\0';
    if (len == 0) return -EINVAL;
    char *sl = strrchr(tmp, '/');
    if (!sl) {
        if (strcmp(tmp, ".") == 0 || strcmp(tmp, "..") == 0) return -EINVAL;
        if (len >= cap) return -ENAMETOOLONG;
        memcpy(out_base, tmp, len + 1);
        return resolve_path_openat2_step(anchor_rel, anchor_in_mnt, anchor_in_mnt ? anchor_rel : "", "", 1, resolve_flags, out_parent, 0);
    }
    *sl = '\0';
    const char *base = sl + 1;
    if (strcmp(base, ".") == 0 || strcmp(base, "..") == 0) return -EINVAL;
    if (strlen(base) >= cap) return -ENAMETOOLONG;
    strcpy(out_base, base);
    int prc = resolve_path_openat2_step(anchor_rel, anchor_in_mnt, anchor_in_mnt ? anchor_rel : "", tmp, 1, resolve_flags, out_parent, 0);
    if (prc != 0) return prc;
    uint64_t pib = 0; size_t pio = 0;
    if (locate_inode(*out_parent, &pib, &pio) != 0) return -EIO;
    const uint8_t *pip = blk_get_ro(pib);
    if (!pip) return -EIO;
    if ((get16(pip + pio, 0) & EXT2_S_IFMT) != EXT2_S_IFDIR) return -ENOTDIR;
    return 0;
}

static int resolve_path_ex(const char *path, int follow_last, uint32_t *out_ino, int depth) {
    if (depth > 32) return -ELOOP;
    size_t orig_len = strlen(path);
    int trailing_slash = (orig_len > 0 && path[orig_len - 1] == '/');
    uint32_t cur = EXT2_ROOT_INO;
    const char *p = path;
    while (*p == '/') p++;
    if (*p == '\0') { *out_ino = cur; return 0; }

    char cur_dir_path[LEXFS_PATH_MAX];
    cur_dir_path[0] = '\0';
    while (*p) {
        int trc = ext4_traverse_check_ino(g_req_uid, g_req_gid, cur);
        if (trc != 0) return trc;
        const char *slash = strchr(p, '/');
        size_t clen = slash ? (size_t)(slash - p) : strlen(p);
        if (clen > 255U) return -ENAMETOOLONG;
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

        if ((mode & EXT2_S_IFMT) == EXT2_S_IFLNK && (!is_last || follow_last || trailing_slash)) {
            char tgt[LEXFS_PATH_MAX]; size_t tlen = 0;
            rc = read_symlink_target(next_ino, tgt, sizeof(tgt), &tlen);
            if (rc != 0) return rc;
            char combined[LEXFS_PATH_MAX];
            const char *t = tgt;
            size_t mplen = strlen(g_mount_point);
            if (mplen > 1 && strncmp(t, g_mount_point, mplen) == 0 && t[mplen] == '/') {
                t += mplen + 1;
            } else if (mplen > 1 && strcmp(t, g_mount_point) == 0) {
                t = "";
            } else if (t[0] == '/') {
                return -ENOENT;
            }
            int nfmt = 0;
            const char *trail = (is_last && trailing_slash) ? "/" : "";
            if (tgt[0] == '/') {
                nfmt = snprintf(combined, sizeof(combined), "%s%s%s%s", t, is_last ? "" : "/", is_last ? "" : slash, trail);
            } else {
                nfmt = snprintf(combined, sizeof(combined), "%s%s%s%s%s%s", cur_dir_path, cur_dir_path[0] ? "/" : "", t, is_last ? "" : "/", is_last ? "" : slash, trail);
            }
            if (nfmt < 0 || (size_t)nfmt >= sizeof(combined)) return -ENAMETOOLONG;
            return resolve_path_ex(combined, follow_last, out_ino, depth + 1);
        }

        if (!is_last || trailing_slash) {
            if ((mode & EXT2_S_IFMT) != EXT2_S_IFDIR) return -ENOTDIR;
        }
        if (!is_last) {
            size_t cdl = strlen(cur_dir_path);
            if (cdl + 1 + clen < sizeof(cur_dir_path)) {
                if (cdl > 0) cur_dir_path[cdl++] = '/';
                memcpy(cur_dir_path + cdl, p, clen);
                cur_dir_path[cdl + clen] = '\0';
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
    char tmp[LEXFS_PATH_MAX];
    size_t plen = strlen(path);
    if (plen >= sizeof(tmp)) return -ENAMETOOLONG;
    memcpy(tmp, path, plen + 1);
    size_t len = plen;
    while (len > 0 && tmp[len - 1] == '/') tmp[--len] = '\0';
    if (len == 0) return -EINVAL;
    char *sl = strrchr(tmp, '/');
    if (!sl) {
        if (strcmp(tmp, ".") == 0 || strcmp(tmp, "..") == 0) return -EINVAL;
        *out_parent = EXT2_ROOT_INO;
        if (len >= cap) return -ENAMETOOLONG;
        memcpy(out_base, tmp, len + 1);
        return 0;
    }
    *sl = '\0';
    const char *base = sl + 1;
    if (strcmp(base, ".") == 0 || strcmp(base, "..") == 0) return -EINVAL;
    if (strlen(base) >= cap) return -ENAMETOOLONG;
    strcpy(out_base, base);
    int prc = resolve_path_ex(tmp, 1, out_parent, 0);
    if (prc != 0) return prc;
    uint64_t pib = 0; size_t pio = 0;
    if (locate_inode(*out_parent, &pib, &pio) != 0) return -EIO;
    const uint8_t *pip = blk_get_ro(pib);
    if (!pip) return -EIO;
    if ((get16(pip + pio, 0) & EXT2_S_IFMT) != EXT2_S_IFDIR) return -ENOTDIR;
    return 0;
}

#define DIR_ADD_HINTS 16U
static uint32_t g_dir_hint_ino[DIR_ADD_HINTS];
static uint32_t g_dir_hint_blk[DIR_ADD_HINTS];

static uint32_t dir_hint_get(uint32_t dir_ino, uint32_t nblks) {
    uint32_t s = (dir_ino * 2654435761U) & (DIR_ADD_HINTS - 1U);
    if (g_dir_hint_ino[s] == dir_ino && g_dir_hint_blk[s] < nblks) return g_dir_hint_blk[s];
    return 0;
}

static void dir_hint_set(uint32_t dir_ino, uint32_t blk) {
    uint32_t s = (dir_ino * 2654435761U) & (DIR_ADD_HINTS - 1U);
    g_dir_hint_ino[s] = dir_ino;
    g_dir_hint_blk[s] = blk;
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
    uint32_t start_b = (nblks > 1U) ? dir_hint_get(dir_ino, nblks) : 0U;

    for (uint32_t step = 0; step < nblks; step++) {
        uint32_t b = start_b + step;
        if (b >= nblks) b -= nblks;
        uint64_t pblk = inode_get_block(dino, b);
        if (!pblk) continue;
        const uint8_t *db_ro = blk_get_ro(pblk);
        if (!db_ro) return -EIO;
        size_t off = 0;
        while (off + 8 <= blk_limit) {
            uint32_t e_ino = get32(db_ro, off);
            uint16_t rlen = get16(db_ro, off + 4);
            uint8_t elen = db_ro[off + 6];
            if (rlen < 8 || off + rlen > blk_limit) break;
            if (e_ino == 0 && rlen >= need) {
                uint8_t *db = blk_get_meta_rw(pblk);
                if (!db) return -EIO;
                put32(db, off, child_ino);
                db[off + 6] = (uint8_t)nlen;
                db[off + 7] = ftype;
                memcpy(db + off + 8, name, nlen);
                dirblk_defer_csum(pblk, dir_ino, dgen, db);
                ip = blk_get_meta_rw(iblk);
                if (!ip) return -EIO;
                dino = ip + ioff;
                inode_update_csum(dir_ino, dino);
                dcache_put(dir_ino, name, nlen, child_ino);
                dir_hint_set(dir_ino, b);
                return 0;
            }
            uint16_t actual = (uint16_t)((8 + elen + 3) & ~3U);
            if (e_ino != 0 && rlen >= actual + need) {
                uint8_t *db = blk_get_meta_rw(pblk);
                if (!db) return -EIO;
                put16(db, off + 4, actual);
                size_t noff = off + actual;
                put32(db, noff, child_ino);
                put16(db, noff + 4, (uint16_t)(rlen - actual));
                db[noff + 6] = (uint8_t)nlen;
                db[noff + 7] = ftype;
                memcpy(db + noff + 8, name, nlen);
                dirblk_defer_csum(pblk, dir_ino, dgen, db);
                ip = blk_get_meta_rw(iblk);
                if (!ip) return -EIO;
                dino = ip + ioff;
                inode_update_csum(dir_ino, dino);
                dcache_put(dir_ino, name, nlen, child_ino);
                dir_hint_set(dir_ino, b);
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
    dirblk_defer_csum(nb, dir_ino, dgen, ndb);
    dir_hint_set(dir_ino, nblks);
    inode_set_size(dino, (uint64_t)(nblks + 1) * 4096ULL);
    inode_update_csum(dir_ino, dino);
    dcache_put(dir_ino, name, nlen, child_ino);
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
        const uint8_t *db_ro = blk_get_ro(pblk);
        if (!db_ro) return -EIO;
        size_t off = 0, prev_off = (size_t)-1;
        while (off + 8 <= blk_limit) {
            uint32_t e_ino = get32(db_ro, off);
            uint16_t rlen = get16(db_ro, off + 4);
            uint8_t elen = db_ro[off + 6];
            if (rlen < 8 || off + rlen > blk_limit) break;
            if (e_ino != 0 && (size_t)elen == nlen && memcmp(db_ro + off + 8, name, nlen) == 0) {
                uint8_t *db = blk_get_meta_rw(pblk);
                if (!db) return -EIO;
                if (prev_off != (size_t)-1) {
                    put16(db, prev_off + 4, (uint16_t)(get16(db, prev_off + 4) + rlen));
                } else {
                    put32(db, off, 0);
                }
                dirblk_defer_csum(pblk, dir_ino, dgen, db);
                dir_hint_set(dir_ino, b);
                ip = blk_get_meta_rw(iblk);
                if (!ip) return -EIO;
                dino = ip + ioff;
                inode_update_csum(dir_ino, dino);
                dcache_invalidate_one(dir_ino, name, nlen);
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

static void ext4_apply_parent_sgid(uint32_t p_ino, uint16_t *io_mode, uint32_t *out_gid) {
    uint32_t gid = g_req_gid;
    uint64_t pib = 0; size_t pio = 0;
    if (p_ino != 0 && locate_inode(p_ino, &pib, &pio) == 0) {
        const uint8_t *pip = blk_get_ro(pib);
        if (pip) {
            uint16_t pmode = get16(pip + pio, 0);
            if (pmode & 02000U) {
                gid = inode_get_gid(pip + pio);
                if ((*io_mode & EXT2_S_IFMT) == EXT2_S_IFDIR) {
                    *io_mode |= 02000U;
                } else if (((*io_mode & EXT2_S_IFMT) == EXT2_S_IFREG) &&
                           ((*io_mode & 02010U) == 02010U) &&
                           g_req_uid != 0U && !ext4_has_gid(gid)) {
                    *io_mode &= (uint16_t)~02000U;
                }
            }
        }
    }
    *out_gid = gid;
}

static void ext4_strip_reg_priv_bits_inop(uint8_t *inop) {
    uint16_t m = get16(inop, 0);
    if ((m & EXT2_S_IFMT) != EXT2_S_IFREG) return;
    uint16_t next = (uint16_t)(m & ~04000U);
    if ((next & 02010U) == 02010U) next = (uint16_t)(next & ~02000U);
    if (next != m) put16(inop, 0, next);
}

static void ext4_strip_reg_priv_bits_ino(uint32_t ino) {
    uint64_t ib = 0; size_t io = 0;
    if (locate_inode(ino, &ib, &io) != 0) return;
    const uint8_t *ip_ro = blk_get_ro(ib);
    if (!ip_ro) return;
    uint16_t m = get16(ip_ro + io, 0);
    if ((m & EXT2_S_IFMT) != EXT2_S_IFREG) return;
    uint16_t next = (uint16_t)(m & ~04000U);
    if ((next & 02010U) == 02010U) next = (uint16_t)(next & ~02000U);
    if (next == m) return;
    uint8_t *ip = blk_get_meta_rw(ib);
    if (!ip) return;
    put16(ip + io, 0, next);
    put32(ip + io, 0x0C, ++G.now_ts);
    inode_update_csum(ino, ip + io);
}

static void init_new_inode(uint8_t *inop, uint16_t mode, uint16_t nlink, uint32_t gen) {
    memset(inop, 0, G.inode_size);
    put16(inop, 0, mode);
    inode_set_uid(inop, g_req_uid);
    inode_set_gid(inop, g_req_gid);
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
static int op_truncate_ino_ex(uint32_t ino, uint64_t new_size, int grow_only, int *changed_out) {
    if (changed_out) *changed_out = 0;
    uint64_t iblk = 0; size_t ioff = 0;
    int rc = locate_inode(ino, &iblk, &ioff);
    if (rc != 0) return rc;
    uint8_t *ip = blk_get_meta_rw(iblk);
    if (!ip) return -EIO;
    uint8_t *inop = ip + ioff;
    uint16_t tmode = get16(inop, 0) & EXT2_S_IFMT;
    if (tmode == EXT2_S_IFDIR) return -EISDIR;
    if (tmode != EXT2_S_IFREG) return -EINVAL;
    uint64_t old_size = inode_get_size(inop);
    if (grow_only && new_size <= old_size) {
        return 0;
    }
    if (new_size == 0) {
        free_all_inode_blocks(ino, inop);
        if (inode_get_xattr_blk(inop) != 0) inode_add_i_blocks(inop, 1);
        inode_set_size(inop, 0);
        inode_update_csum(ino, inop);
        if (changed_out) *changed_out = 1;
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
                if (entries > 4U) entries = 4U;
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
                if (idx_cnt > 4U) idx_cnt = 4U;
                uint16_t keep_idx = 0;
                for (uint16_t i = 0; i < idx_cnt; i++) {
                    uint64_t leaf = ext4_idx_leaf(root + 12 + (size_t)i * 12);
                    if (leaf < G.first_data_block || leaf >= G.total_blocks) continue;
                    uint8_t *lb = blk_get_meta_rw(leaf);
                    if (!lb || get16(lb, 0) != EXT4_EXT_MAGIC || get16(lb, 6) != 0) continue;
                    uint16_t le = get16(lb, 2);
                    if (le > 340U) le = 340U;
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
    if (changed_out) *changed_out = 1;
    return 0;
}

static int op_truncate_ino(uint32_t ino, uint64_t new_size) {
    return op_truncate_ino_ex(ino, new_size, 0, NULL);
}

static void cache_prefetch_range(const uint8_t *inop, uint64_t off, uint64_t len, uint32_t max_misses) {
    if (len == 0ULL || G.num_slots < 512U || max_misses == 0U) return;
    uint32_t unpinned = (G.num_slots > G.pinned_ro_pages) ? (uint32_t)(G.num_slots - G.pinned_ro_pages) : 0U;
    if (unpinned <= 64U) return;
    uint32_t avail_budget = unpinned - 64U;
    if (max_misses > avail_budget) max_misses = avail_budget;

    uint32_t lblk_start = (uint32_t)(off / 4096ULL);
    uint32_t lblk_end   = (uint32_t)((off + len - 1ULL) / 4096ULL);
    uint32_t cur = lblk_start;
    uint32_t total_fetched = 0U;
    uint32_t span_base = 0U, span_end = 0U;
    uint64_t span_pblk = 0ULL;
    while (cur <= lblk_end && total_fetched < max_misses) {
        static uint64_t miss_blks[MAX_BLK_PREFETCH];
        static int32_t  miss_slots[MAX_BLK_PREFETCH];
        static struct blk_batch_req reqs[MAX_BLK_PREFETCH];
        int n = 0;
        uint64_t max_pblk = 0ULL;
        uint32_t rem_budget = max_misses - total_fetched;
        int batch_lim = rem_budget < (uint32_t)MAX_BLK_PREFETCH ? (int)rem_budget : MAX_BLK_PREFETCH;
        while (cur <= lblk_end && n < batch_lim) {
            if (cur >= span_end) {
                uint32_t run = 1U;
                span_pblk = inode_get_block_span(inop, cur, &run);
                span_base = cur;
                span_end  = cur + (run > 0U ? run : 1U);
            }
            uint64_t pblk = span_pblk ? (span_pblk + (uint64_t)(cur - span_base)) : 0ULL;
            cur++;
            if (!pblk || cache_lookup_slot(pblk) >= 0) continue;
            int dup = 0;
            if (n > 0 && pblk <= max_pblk) {
                for (int j = 0; j < n; j++) {
                    if (miss_blks[j] == pblk) { dup = 1; break; }
                }
            }
            if (dup) continue;
            int32_t s = alloc_cache_slot();
            if (s < 0) break;
            struct cache_slot_meta *m = &G.cache_meta[s];
            m->blk_no = UINT64_MAX;
            m->valid = 1;
            m->dirty = 0;
            m->is_meta = 0;
            m->ref_bit = 1;
            m->pin_count = 1;
            if (pblk > max_pblk) max_pblk = pblk;
            miss_blks[n] = pblk;
            miss_slots[n] = s;
            reqs[n].byte_off = G.part_offset + pblk * 4096ULL;
            reqs[n].buf_va   = (uint64_t)(uintptr_t)slot_ptr((uint32_t)s);
            reqs[n].is_write = 0;
            reqs[n].pad      = 0;
            n++;
        }
        if (n == 0) break;
        int rc = blk_batch_submit(reqs, n);
        for (int i = 0; i < n; i++) {
            uint32_t s = (uint32_t)miss_slots[i];
            struct cache_slot_meta *m = &G.cache_meta[s];
            if (m->pin_count > 0) m->pin_count--;
            if (rc == 0 && cache_lookup_slot(miss_blks[i]) < 0) {
                m->blk_no = miss_blks[i];
                G.cache_misses++;
                G.valid_slots++;
                cache_hash_insert(s, miss_blks[i]);
            } else {
                m->valid = 0;
                m->blk_no = 0;
            }
        }
        total_fetched += (uint32_t)n;
        if (rc != 0) break;
    }
}

static int op_read_ino(uint32_t ino, uint64_t off, uint64_t len, uint8_t *dst, uint64_t max_len, struct lexfs_shm_hdr *pin_hdr, uint64_t *out_fsz) {
    uint64_t iblk = 0; size_t ioff = 0;
    int rc = locate_inode(ino, &iblk, &ioff);
    if (rc != 0) return rc;
    const uint8_t *ip = blk_get_ro(iblk);
    if (!ip) return -EIO;
    uint8_t ino_snap[256];
    size_t icopy = G.inode_size <= sizeof(ino_snap) ? (size_t)G.inode_size : sizeof(ino_snap);
    memcpy(ino_snap, ip + ioff, icopy);
    const uint8_t *inop = ino_snap;
    uint16_t imode = get16(inop, 0);
    if ((imode & EXT2_S_IFMT) == EXT2_S_IFDIR) return -EISDIR;
    uint64_t fsz = inode_get_size(inop);
    if (out_fsz) *out_fsz = fsz;
    int do_meta = (pin_hdr != NULL && (imode & EXT2_S_IFMT) == EXT2_S_IFREG);
    if (do_meta) {
        pin_hdr->resp_ino = ino;
        pin_hdr->resp_mode = (uint32_t)imode | ((uint32_t)get16(inop, 0x1A) << 16);
        pin_hdr->resp_size = fsz;
        pin_hdr->resp_nlink = 0;
        pin_hdr->resp_next_cursor = ((uint64_t)inode_get_gid(inop) << 32) | (uint64_t)inode_get_uid(inop);
    }
    if (off >= fsz) return 0;
    uint64_t rem = fsz - off;
    if (len > rem) len = rem;
    if (len > max_len) len = max_len;

    if (len > 0ULL) {
        uint32_t first_lblk = (uint32_t)(off / 4096ULL);
        uint64_t first_pblk = inode_get_block(inop, first_lblk);
        if (first_pblk && cache_lookup_slot(first_pblk) < 0) {
            uint64_t ra_target = (len >= 65536ULL) ? (1024ULL * 1024ULL) : (128ULL * 1024ULL);
            uint64_t ra_len = rem < ra_target ? rem : ra_target;
            uint32_t unpinned = (G.num_slots > G.pinned_ro_pages) ? (uint32_t)(G.num_slots - G.pinned_ro_pages) : 0U;
            uint64_t spec_cap = (uint64_t)(unpinned / 4U) * 4096ULL;
            if (ra_len > spec_cap) ra_len = spec_cap;
            if (len > ra_len) ra_len = len;
            uint32_t last_lblk = (uint32_t)((off + ra_len - 1ULL) / 4096ULL);
            if (last_lblk > first_lblk) {
                cache_prefetch_range(inop, off, ra_len, last_lblk - first_lblk + 1U);
            }
        } else if (len >= 8192ULL) {
            uint32_t last_lblk = (uint32_t)((off + len - 1ULL) / 4096ULL);
            cache_prefetch_range(inop, off, len, last_lblk - first_lblk + 1U);
        }
    }

    int can_pin = (do_meta && len > 0ULL && !has_dirty_data_for_ino(ino) &&
                   (G.pinned_ro_pages + 32ULL) < ((uint64_t)G.num_slots / 2ULL));
    uint32_t pin_cnt = 0;

    uint64_t done = 0;
    uint32_t r_span_base = 0U, r_span_end = 0U;
    uint64_t r_span_pblk = 0ULL;
    while (done < len) {
        uint32_t lblk = (uint32_t)((off + done) / 4096ULL);
        size_t boff = (size_t)((off + done) & 4095ULL);
        size_t step = 4096U - boff;
        if (step > (size_t)(len - done)) step = (size_t)(len - done);
        if (lblk < r_span_base || lblk >= r_span_end) {
            uint32_t run = 1U;
            r_span_pblk = inode_get_block_span(inop, lblk, &run);
            r_span_base = lblk;
            r_span_end  = lblk + (run > 0U ? run : 1U);
        }
        uint64_t pblk = r_span_pblk ? (r_span_pblk + (uint64_t)(lblk - r_span_base)) : 0ULL;
        if (!pblk) {
            memset(dst + done, 0, step);
            if (can_pin && pin_cnt < 32U) {
                uint64_t zva = 0ULL;
                memcpy(pin_hdr->path + (size_t)pin_cnt * 8U, &zva, 8U);
                pin_cnt++;
            }
        } else {
            const uint8_t *db = (can_pin && pin_cnt < 32U) ? blk_get_ro_pin(pblk) : blk_get_ro(pblk);
            if (!db) return -EIO;
            memcpy(dst + done, db + boff, step);
            if (can_pin && pin_cnt < 32U) {
                uint64_t sva = (uint64_t)(uintptr_t)db;
                memcpy(pin_hdr->path + (size_t)pin_cnt * 8U, &sva, 8U);
                pin_cnt++;
            }
        }
        done += step;
    }
    if (can_pin && pin_cnt > 0U && pin_cnt < 32U) {
        uint32_t next_lblk = (uint32_t)(off / 4096ULL) + pin_cnt;
        while (pin_cnt < 32U && (uint64_t)next_lblk * 4096ULL < fsz &&
               (G.pinned_ro_pages + 32ULL) < ((uint64_t)G.num_slots / 2ULL)) {
            if (next_lblk < r_span_base || next_lblk >= r_span_end) {
                uint32_t run = 1U;
                r_span_pblk = inode_get_block_span(inop, next_lblk, &run);
                r_span_base = next_lblk;
                r_span_end  = next_lblk + (run > 0U ? run : 1U);
            }
            uint64_t pblk = r_span_pblk ? (r_span_pblk + (uint64_t)(next_lblk - r_span_base)) : 0ULL;
            if (!pblk) {
                uint64_t zva = 0ULL;
                memcpy(pin_hdr->path + (size_t)pin_cnt * 8U, &zva, 8U);
                pin_cnt++;
                next_lblk++;
            } else {
                int32_t cs = cache_lookup_slot(pblk);
                if (cs < 0 || G.cache_meta[cs].dirty) break;
                const uint8_t *db = blk_get_ro_pin(pblk);
                if (!db) break;
                uint64_t sva = (uint64_t)(uintptr_t)db;
                memcpy(pin_hdr->path + (size_t)pin_cnt * 8U, &sva, 8U);
                pin_cnt++;
                next_lblk++;
            }
        }
    }
    if (can_pin && pin_cnt > 0U) {
        pin_hdr->resp_nlink = pin_cnt;
    }
    return (int)done;
}

static int op_write_ino(
    uint32_t ino, uint64_t off, uint64_t len, uint32_t flags, const uint8_t *src,
    uint64_t *out_end, uint64_t max_len, struct lexfs_shm_hdr *meta_hdr
) {
    uint64_t iblk = 0; size_t ioff = 0;
    int rc = locate_inode(ino, &iblk, &ioff);
    if (rc != 0) return rc;
    uint8_t *ip = blk_get_meta_rw(iblk);
    if (!ip) return -EIO;
    uint32_t ip_slot = (uint32_t)((ip - G.cache_arena) >> 12);
    uint8_t *inop = ip + ioff;
    uint16_t tmode = get16(inop, 0) & EXT2_S_IFMT;
    if (tmode == EXT2_S_IFDIR) return -EISDIR;
    if (tmode != EXT2_S_IFREG) return -EINVAL;
    uint64_t fsz = inode_get_size(inop);
    if (flags & 1U) off = fsz; /* O_APPEND */
    if (len > max_len) len = max_len;

    int allocated_or_extended = 0;
    uint64_t done = 0;
    uint32_t w_span_base = 0U, w_span_end = 0U;
    uint64_t w_span_pblk = 0ULL;
    while (done < len) {
        if (G.tx_meta_cnt >= MAX_TX_DIRTY - 16) {
            if (off + done > fsz) {
                fsz = off + done;
                inode_set_size(inop, fsz);
                allocated_or_extended = 1;
            }
            inode_update_csum_ex(ino, inop, allocated_or_extended);
            if (tx_commit(0, 0, 0) != 0) return -EIO;
            ip = blk_get_meta_rw(iblk);
            if (!ip) return -EIO;
            ip_slot = (uint32_t)((ip - G.cache_arena) >> 12);
            inop = ip + ioff;
        }
        uint32_t lblk = (uint32_t)((off + done) / 4096ULL);
        size_t boff = (size_t)((off + done) & 4095ULL);
        size_t step = 4096U - boff;
        if (step > (size_t)(len - done)) step = (size_t)(len - done);
        uint64_t pblk = 0;
        if (lblk >= w_span_base && lblk < w_span_end) {
            pblk = w_span_pblk ? (w_span_pblk + (uint64_t)(lblk - w_span_base)) : 0ULL;
        } else {
            uint32_t run = 1U;
            uint64_t sp = inode_get_block_span(inop, lblk, &run);
            if (sp != 0) {
                w_span_base = lblk;
                w_span_end  = lblk + (run > 0U ? run : 1U);
                w_span_pblk = sp;
                pblk = sp;
            }
        }
        int did_alloc = 0;
        if (!pblk) {
            pblk = inode_get_or_alloc_block(ino, inop, lblk);
            if (!pblk) {
                if (done > 0) break;
                return -ENOSPC;
            }
            allocated_or_extended = 1;
            did_alloc = 1;
            w_span_base = 0U; w_span_end = 0U; w_span_pblk = 0ULL;
        }
        uint8_t *db = (did_alloc || (boff == 0 && step == 4096))
            ? blk_get_data_rw_overwrite_ino(pblk, ino)
            : blk_get_data_rw_ino(pblk, 0, ino);
        if (!db) return -EIO;
        if (did_alloc && (boff != 0 || step != 4096)) {
            memset(db, 0, 4096);
        }
        memcpy(db + boff, src + done, step);
        done += step;
        if (did_alloc || !G.cache_meta[ip_slot].valid || G.cache_meta[ip_slot].blk_no != iblk || !G.cache_meta[ip_slot].in_tx) {
            ip = blk_get_meta_rw(iblk);
            if (!ip) return -EIO;
            ip_slot = (uint32_t)((ip - G.cache_arena) >> 12);
            inop = ip + ioff;
        }
    }
    if (off + done > fsz) {
        fsz = off + done;
        inode_set_size(inop, fsz);
        allocated_or_extended = 1;
    }
    put32(inop, 0x0C, ++G.now_ts); /* ctime */
    put32(inop, 0x10, G.now_ts);   /* mtime */
    if (done > 0 && g_req_uid != 0U) {
        ext4_strip_reg_priv_bits_inop(inop);
    }
    inode_update_csum_ex(ino, inop, allocated_or_extended);
    if (meta_hdr) {
        meta_hdr->resp_ino      = ino;
        meta_hdr->resp_mode     = get16(inop, 0);
        meta_hdr->resp_nlink    = get16(inop, 0x1A);
        meta_hdr->resp_size     = fsz;
        meta_hdr->resp_data_len = ((inode_get_gid(inop) & 0xffffU) << 16) | (inode_get_uid(inop) & 0xffffU);
    }
    *out_end = off + done;
    return (int)done;
}

static int create_file_in_dir(uint32_t p_ino, const char *base, uint16_t mode, uint32_t *out_ino) {
    uint16_t eff_mode = EXT2_S_IFREG | (mode & 0x0fffU);
    uint32_t eff_gid = g_req_gid;
    ext4_apply_parent_sgid(p_ino, &eff_mode, &eff_gid);
    uint32_t nino = alloc_inode(0);
    if (!nino) return -ENOSPC;
    uint64_t iblk = 0; size_t ioff = 0;
    int rc = locate_inode(nino, &iblk, &ioff);
    if (rc != 0) { free_inode(nino, 0); return rc; }
    uint8_t *ip = blk_get_meta_rw(iblk);
    if (!ip) { free_inode(nino, 0); return -EIO; }
    init_new_inode(ip + ioff, eff_mode, 1, 1);
    inode_set_gid(ip + ioff, eff_gid);
    inode_update_csum(nino, ip + ioff);
    rc = dir_add_entry(p_ino, nino, base, EXT2_FT_REG_FILE);
    if (rc != 0) { free_inode(nino, 0); return rc; }
    *out_ino = nino;
    return 0;
}

/* =========================================================================
 * Extended Attributes (ext4 external xattr block + inline read fallback)
 * ========================================================================= */
#define MAX_XATTR_ITEMS 128

struct xattr_item {
    uint8_t  idx;
    uint8_t  nlen;
    uint32_t vlen;
    uint8_t  name[256];
    uint8_t  val[4096];
};

static int xattr_parse_name(const char *full, uint8_t *out_idx, const char **out_rem, uint8_t *out_nlen) {
    if (!full || full[0] == '\0') return -EINVAL;
    uint8_t idx = 0;
    const char *rem = NULL;
    if (strcmp(full, "system.posix_acl_access") == 0) {
        idx = 2; rem = "";
    } else if (strcmp(full, "system.posix_acl_default") == 0) {
        idx = 3; rem = "";
    } else if (strncmp(full, "user.", 5) == 0) {
        idx = 1; rem = full + 5;
    } else if (strncmp(full, "trusted.", 8) == 0) {
        idx = 4; rem = full + 8;
    } else if (strncmp(full, "security.", 9) == 0) {
        idx = 6; rem = full + 9;
    } else if (strncmp(full, "system.", 7) == 0) {
        idx = 7; rem = full + 7;
    } else {
        return -EOPNOTSUPP;
    }
    size_t rlen = strlen(rem);
    if (idx != 2 && idx != 3 && rlen == 0) return -EINVAL;
    if (rlen > 255) return -ERANGE;
    *out_idx = idx;
    *out_rem = rem;
    *out_nlen = (uint8_t)rlen;
    return 0;
}

static const char *xattr_prefix_for_index(uint8_t idx) {
    switch (idx) {
    case 1: return "user.";
    case 2: return "system.posix_acl_access";
    case 3: return "system.posix_acl_default";
    case 4: return "trusted.";
    case 6: return "security.";
    case 7: return "system.";
    default: return NULL;
    }
}

static uint32_t ext4_xattr_entry_hash(const uint8_t *name, uint8_t name_len, const uint8_t *val, uint32_t val_size) {
    uint32_t hash = 0;
    for (uint8_t i = 0; i < name_len; i++) {
        hash = ((hash << 5) ^ (hash >> 27)) ^ (uint32_t)name[i];
    }
    if (val_size > 0 && val) {
        uint32_t words = (val_size + 3U) / 4U;
        for (uint32_t w = 0; w < words; w++) {
            uint32_t v = 0;
            for (uint32_t b = 0; b < 4; b++) {
                uint32_t ix = w * 4U + b;
                if (ix < val_size) v |= ((uint32_t)val[ix] << (b * 8U));
            }
            hash = ((hash << 16) ^ (hash >> 16)) ^ v;
        }
    }
    return hash;
}

static int xattr_cmp_item(const struct xattr_item *a, const struct xattr_item *b) {
    if (a->idx != b->idx) return (a->idx < b->idx) ? -1 : 1;
    if (a->nlen != b->nlen) return (a->nlen < b->nlen) ? -1 : 1;
    return memcmp(a->name, b->name, a->nlen);
}

static int xattr_load_from_region(
    const uint8_t *entries_base, size_t region_size, const uint8_t *val_base, size_t val_max,
    struct xattr_item *items, int *io_count
) {
    size_t pos = 0;
    while (pos + 4 <= region_size) {
        uint32_t tag = get32(entries_base, pos);
        if (tag == 0U) break;
        if (pos + 16 > region_size) return -EIO;
        uint8_t nlen = entries_base[pos + 0];
        uint8_t nidx = entries_base[pos + 1];
        uint16_t voffs = get16(entries_base, pos + 2);
        uint32_t vinum = get32(entries_base, pos + 4);
        uint32_t vsize = get32(entries_base, pos + 8);
        size_t esz = (16U + (size_t)nlen + 3U) & ~3U;
        if (pos + esz > region_size) return -EIO;
        if (vinum == 0U && xattr_prefix_for_index(nidx) != NULL && vsize <= 4096U) {
            if (vsize == 0U || ((size_t)voffs + vsize <= val_max)) {
                int dup = 0;
                for (int i = 0; i < *io_count; i++) {
                    if (items[i].idx == nidx && items[i].nlen == nlen &&
                        memcmp(items[i].name, entries_base + pos + 16, nlen) == 0) {
                        dup = 1;
                        break;
                    }
                }
                if (!dup && *io_count < MAX_XATTR_ITEMS) {
                    struct xattr_item *it = &items[*io_count];
                    it->idx = nidx;
                    it->nlen = nlen;
                    it->vlen = vsize;
                    memcpy(it->name, entries_base + pos + 16, nlen);
                    if (vsize > 0) memcpy(it->val, val_base + voffs, vsize);
                    (*io_count)++;
                }
            }
        }
        pos += esz;
    }
    return 0;
}

static int xattr_load_inode(const uint8_t *inop, struct xattr_item *items, int *out_count, uint64_t *out_ext_blk, uint32_t *out_refcnt) {
    *out_count = 0;
    *out_ext_blk = 0;
    *out_refcnt = 0;
    if (G.inode_size >= 256) {
        uint16_t extra = get16(inop, 0x80);
        size_t ib_off = 0x80U + (size_t)extra;
        if (ib_off + 4 <= G.inode_size && get32(inop, ib_off) == EXT4_XATTR_MAGIC) {
            size_t avail = G.inode_size - (ib_off + 4U);
            xattr_load_from_region(inop + ib_off + 4U, avail, inop + ib_off + 4U, avail, items, out_count);
        }
    }
    uint64_t xblk = inode_get_xattr_blk(inop);
    if (xblk != 0) {
        const uint8_t *xb = blk_get_ro(xblk);
        if (!xb) return -EIO;
        if (get32(xb, 0) != EXT4_XATTR_MAGIC) return -EIO;
        *out_ext_blk = xblk;
        *out_refcnt = get32(xb, 4);
        int rc = xattr_load_from_region(xb + 32, 4096U - 32U, xb, 4096U, items, out_count);
        if (rc != 0) return rc;
    }
    return 0;
}

static int xattr_serialize_block(const struct xattr_item *items, int count, uint8_t *blk_buf) {
    memset(blk_buf, 0, 4096);
    size_t epos = 32;
    size_t vpos = 4096;
    uint32_t h_hash = 0;
    for (int i = 0; i < count; i++) {
        const struct xattr_item *it = &items[i];
        size_t esz = (16U + (size_t)it->nlen + 3U) & ~3U;
        size_t vsz_pad = (it->vlen == 0U) ? 0U : (((size_t)it->vlen + 3U) & ~3U);
        if (epos + esz + 4U > vpos - vsz_pad) return -ENOSPC;
        uint16_t voffs = 0;
        if (it->vlen > 0U) {
            vpos -= vsz_pad;
            voffs = (uint16_t)vpos;
            memcpy(blk_buf + vpos, it->val, it->vlen);
        }
        blk_buf[epos + 0] = it->nlen;
        blk_buf[epos + 1] = it->idx;
        put16(blk_buf, epos + 2, voffs);
        put32(blk_buf, epos + 4, 0U);
        put32(blk_buf, epos + 8, it->vlen);
        uint32_t eh = ext4_xattr_entry_hash(it->name, it->nlen, it->val, it->vlen);
        put32(blk_buf, epos + 12, eh);
        memcpy(blk_buf + epos + 16, it->name, it->nlen);
        h_hash = ((h_hash << 16) ^ (h_hash >> 16)) ^ eh;
        epos += esz;
    }
    put32(blk_buf, 0, EXT4_XATTR_MAGIC);
    put32(blk_buf, 4, 1U); /* h_refcount */
    put32(blk_buf, 8, 1U); /* h_blocks */
    put32(blk_buf, 12, h_hash);
    return 0;
}

static void sb_ensure_ext_attr_compat(void) {
    uint8_t *blk0 = blk_get_meta_rw(0);
    if (!blk0) return;
    uint8_t *sb = blk0 + 1024;
    uint32_t compat = get32(sb, 0x5C);
    if (!(compat & 0x0008U)) {
        put32(sb, 0x5C, compat | 0x0008U);
        sb_update_csum(blk0);
    }
}

static int64_t xattr_op_get(uint32_t ino, const char *full_name, uint8_t *data_buf, uint64_t buf_sz, uint32_t *out_len) {
    uint8_t nidx = 0, nlen = 0;
    const char *rem = NULL;
    int rc = xattr_parse_name(full_name, &nidx, &rem, &nlen);
    if (rc != 0) return rc;
    uint64_t iblk = 0; size_t ioff = 0;
    rc = locate_inode(ino, &iblk, &ioff);
    if (rc != 0) return rc;
    const uint8_t *ip = blk_get_ro(iblk);
    if (!ip) return -EIO;
    uint8_t ino_snap[256];
    size_t icopy = G.inode_size <= sizeof(ino_snap) ? (size_t)G.inode_size : sizeof(ino_snap);
    memcpy(ino_snap, ip + ioff, icopy);

    static struct xattr_item items[MAX_XATTR_ITEMS];
    int count = 0; uint64_t xblk = 0; uint32_t refcnt = 0;
    rc = xattr_load_inode(ino_snap, items, &count, &xblk, &refcnt);
    if (rc != 0) return rc;
    for (int i = 0; i < count; i++) {
        if (items[i].idx == nidx && items[i].nlen == nlen && memcmp(items[i].name, rem, nlen) == 0) {
            if (buf_sz == 0ULL) return (int64_t)items[i].vlen;
            if (buf_sz < (uint64_t)items[i].vlen) return -ERANGE;
            if (items[i].vlen > 0U) memcpy(data_buf, items[i].val, items[i].vlen);
            *out_len = items[i].vlen;
            return (int64_t)items[i].vlen;
        }
    }
    return -ENODATA;
}

static int64_t xattr_op_list(uint32_t ino, uint8_t *data_buf, uint64_t buf_sz, uint32_t *out_len) {
    uint64_t iblk = 0; size_t ioff = 0;
    int rc = locate_inode(ino, &iblk, &ioff);
    if (rc != 0) return rc;
    const uint8_t *ip = blk_get_ro(iblk);
    if (!ip) return -EIO;
    uint8_t ino_snap[256];
    size_t icopy = G.inode_size <= sizeof(ino_snap) ? (size_t)G.inode_size : sizeof(ino_snap);
    memcpy(ino_snap, ip + ioff, icopy);

    static struct xattr_item items[MAX_XATTR_ITEMS];
    int count = 0; uint64_t xblk = 0; uint32_t refcnt = 0;
    rc = xattr_load_inode(ino_snap, items, &count, &xblk, &refcnt);
    if (rc != 0) return rc;

    uint64_t total = 0;
    for (int i = 0; i < count; i++) {
        if (items[i].idx == 4U && g_req_uid != 0U) continue;
        const char *pfx = xattr_prefix_for_index(items[i].idx);
        if (!pfx) continue;
        total += strlen(pfx) + (size_t)items[i].nlen + 1U;
    }
    if (buf_sz == 0ULL) return (int64_t)total;
    if (buf_sz < total) return -ERANGE;
    if (total > LEXFS_DATA_MAX) return -ERANGE;
    size_t off = 0;
    for (int i = 0; i < count; i++) {
        if (items[i].idx == 4U && g_req_uid != 0U) continue;
        const char *pfx = xattr_prefix_for_index(items[i].idx);
        if (!pfx) continue;
        size_t plen = strlen(pfx);
        memcpy(data_buf + off, pfx, plen); off += plen;
        if (items[i].nlen > 0) { memcpy(data_buf + off, items[i].name, items[i].nlen); off += items[i].nlen; }
        data_buf[off++] = '\0';
    }
    *out_len = (uint32_t)total;
    return (int64_t)total;
}

static int xattr_commit_ext_block(uint32_t ino, uint64_t iblk, size_t ioff, uint64_t old_xblk, uint32_t old_rc, const struct xattr_item *items, int count) {
    if (count == 0) {
        if (old_xblk != 0) {
            uint8_t *ip = blk_get_meta_rw(iblk);
            if (!ip) return -EIO;
            free_inode_xattr_block(ip + ioff);
            ip = blk_get_meta_rw(iblk);
            if (!ip) return -EIO;
            inode_add_i_blocks(ip + ioff, -1);
            put32(ip + ioff, 0x0C, ++G.now_ts);
            inode_update_csum(ino, ip + ioff);
            return mark_tx_dirty();
        }
        return 0;
    }
    static uint8_t xbuf[4096];
    int rc = xattr_serialize_block(items, count, xbuf);
    if (rc != 0) return rc;
    sb_ensure_ext_attr_compat();
    uint64_t dst_blk = old_xblk;
    if (old_xblk == 0 || old_rc > 1U) {
        dst_blk = alloc_block((ino - 1U) / G.inodes_per_group);
        if (!dst_blk) return -ENOSPC;
        if (old_xblk != 0 && old_rc > 1U) {
            uint8_t *oxb = blk_get_meta_rw(old_xblk);
            if (!oxb) { free_block(dst_blk); return -EIO; }
            put32(oxb, 4, old_rc - 1U);
            xattr_blk_update_csum(old_xblk, oxb);
        }
    }
    uint8_t *dxb = blk_get_meta_rw(dst_blk);
    if (!dxb) {
        if (old_xblk == 0) free_block(dst_blk);
        return -EIO;
    }
    memcpy(dxb, xbuf, 4096);
    xattr_blk_update_csum(dst_blk, dxb);
    uint8_t *ip = blk_get_meta_rw(iblk);
    if (!ip) return -EIO;
    uint8_t *inop = ip + ioff;
    if (old_xblk == 0) {
        inode_set_xattr_blk(inop, dst_blk);
        inode_add_i_blocks(inop, 1);
    } else if (dst_blk != old_xblk) {
        inode_set_xattr_blk(inop, dst_blk);
    }
    put32(inop, 0x0C, ++G.now_ts);
    inode_update_csum(ino, inop);
    return mark_tx_dirty();
}

static int xattr_op_set(uint32_t ino, const char *full_name, const uint8_t *val, uint32_t vlen, uint32_t flags) {
    if (vlen > 4096U) return -ENOSPC;
    uint8_t nidx = 0, nlen = 0;
    const char *rem = NULL;
    int rc = xattr_parse_name(full_name, &nidx, &rem, &nlen);
    if (rc != 0) return rc;
    uint64_t iblk = 0; size_t ioff = 0;
    rc = locate_inode(ino, &iblk, &ioff);
    if (rc != 0) return rc;
    const uint8_t *ip = blk_get_ro(iblk);
    if (!ip) return -EIO;
    uint8_t ino_snap[256];
    size_t icopy = G.inode_size <= sizeof(ino_snap) ? (size_t)G.inode_size : sizeof(ino_snap);
    memcpy(ino_snap, ip + ioff, icopy);

    static struct xattr_item items[MAX_XATTR_ITEMS];
    int count = 0; uint64_t xblk = 0; uint32_t refcnt = 0;
    rc = xattr_load_inode(ino_snap, items, &count, &xblk, &refcnt);
    if (rc != 0) return rc;

    int found = -1;
    for (int i = 0; i < count; i++) {
        if (items[i].idx == nidx && items[i].nlen == nlen && memcmp(items[i].name, rem, nlen) == 0) {
            found = i;
            break;
        }
    }
    if (found >= 0 && (flags & XATTR_CREATE_FL)) return -EEXIST;
    if (found < 0 && (flags & XATTR_REPLACE_FL)) return -ENODATA;
    if (found >= 0) {
        items[found].vlen = vlen;
        if (vlen > 0U) memcpy(items[found].val, val, vlen);
    } else {
        if (count >= MAX_XATTR_ITEMS) return -ENOSPC;
        struct xattr_item nit;
        memset(&nit, 0, sizeof(nit));
        nit.idx = nidx;
        nit.nlen = nlen;
        nit.vlen = vlen;
        memcpy(nit.name, rem, nlen);
        if (vlen > 0U) memcpy(nit.val, val, vlen);
        int ins = count;
        for (int i = 0; i < count; i++) {
            if (xattr_cmp_item(&nit, &items[i]) < 0) { ins = i; break; }
        }
        for (int i = count; i > ins; i--) items[i] = items[i - 1];
        items[ins] = nit;
        count++;
    }
    return xattr_commit_ext_block(ino, iblk, ioff, xblk, refcnt, items, count);
}

static int xattr_op_remove(uint32_t ino, const char *full_name) {
    uint8_t nidx = 0, nlen = 0;
    const char *rem = NULL;
    int rc = xattr_parse_name(full_name, &nidx, &rem, &nlen);
    if (rc != 0) return rc;
    uint64_t iblk = 0; size_t ioff = 0;
    rc = locate_inode(ino, &iblk, &ioff);
    if (rc != 0) return rc;
    const uint8_t *ip = blk_get_ro(iblk);
    if (!ip) return -EIO;
    uint8_t ino_snap[256];
    size_t icopy = G.inode_size <= sizeof(ino_snap) ? (size_t)G.inode_size : sizeof(ino_snap);
    memcpy(ino_snap, ip + ioff, icopy);

    static struct xattr_item items[MAX_XATTR_ITEMS];
    int count = 0; uint64_t xblk = 0; uint32_t refcnt = 0;
    rc = xattr_load_inode(ino_snap, items, &count, &xblk, &refcnt);
    if (rc != 0) return rc;
    int found = -1;
    for (int i = 0; i < count; i++) {
        if (items[i].idx == nidx && items[i].nlen == nlen && memcmp(items[i].name, rem, nlen) == 0) {
            found = i;
            break;
        }
    }
    if (found < 0) return -ENODATA;
    for (int i = found; i + 1 < count; i++) items[i] = items[i + 1];
    count--;
    return xattr_commit_ext_block(ino, iblk, ioff, xblk, refcnt, items, count);
}

/* =========================================================================
 * POSIX flock() & byte-range fcntl() Lock Manager (Ring 3, wait-token wake)
 * ========================================================================= */
#define MAX_FLOCK_ENTRIES 1024
#define MAX_FCNTL_LOCKS   1024
#define MAX_LOCK_WAITERS  512

struct flock_entry {
    uint8_t  used;
    uint8_t  type; /* LOCK_SH_FL or LOCK_EX_FL */
    uint16_t fd;
    uint32_t ino;
    uint32_t pid;
};

struct fcntl_lock_entry {
    uint8_t  used;
    uint8_t  type; /* F_RDLCK_TP or F_WRLCK_TP */
    uint32_t ino;
    uint32_t pid;
    uint64_t start;
    uint64_t end; /* inclusive; UINT64_MAX == EOF */
};

struct lock_waiter_entry {
    uint8_t  used;
    uint8_t  is_flock;
    uint16_t fd;
    uint32_t ino;
    uint32_t pid;
    uint32_t op_or_type;
    uint64_t start;
    uint64_t end;
    uint64_t wait_token;
    uint64_t seq;
};

static struct lexfs_chan_ctrl *g_chan_ctrl = NULL;
static struct flock_entry      g_flocks[MAX_FLOCK_ENTRIES];
static struct fcntl_lock_entry g_fcntl_locks[MAX_FCNTL_LOCKS];
static struct lock_waiter_entry g_lock_waiters[MAX_LOCK_WAITERS];
static uint64_t g_lock_waiter_seq = 0;

static void push_wake_token(uint64_t tok) {
    if (!g_chan_ctrl || tok == 0ULL) return;
    uint32_t h = *(volatile uint32_t *)&g_chan_ctrl->wake_head;
    uint32_t t = *(volatile uint32_t *)&g_chan_ctrl->wake_tail;
    if ((uint32_t)(t - h) >= 64U) return;
    g_chan_ctrl->wake_tokens[t & 63U] = tok;
    __asm__ volatile("" ::: "memory");
    *(volatile uint32_t *)&g_chan_ctrl->wake_tail = t + 1U;
}

static int flock_has_conflict(uint32_t ino, uint32_t pid, uint16_t fd, uint8_t req_type) {
    for (int i = 0; i < MAX_FLOCK_ENTRIES; i++) {
        struct flock_entry *e = &g_flocks[i];
        if (!e->used || e->ino != ino) continue;
        if (e->pid == pid && e->fd == fd) continue;
        if (req_type == LOCK_EX_FL || e->type == LOCK_EX_FL) return 1;
    }
    return 0;
}

static int flock_apply(uint32_t ino, uint32_t pid, uint16_t fd, uint32_t op) {
    if (op & LOCK_UN_FL) {
        for (int i = 0; i < MAX_FLOCK_ENTRIES; i++) {
            if (g_flocks[i].used && g_flocks[i].ino == ino && g_flocks[i].pid == pid && g_flocks[i].fd == fd) {
                g_flocks[i].used = 0;
            }
        }
        return 0;
    }
    uint8_t base = (uint8_t)(op & 3U);
    if (base != LOCK_SH_FL && base != LOCK_EX_FL) return -EINVAL;
    if (flock_has_conflict(ino, pid, fd, base)) return -EAGAIN;
    int empty = -1;
    for (int i = 0; i < MAX_FLOCK_ENTRIES; i++) {
        if (g_flocks[i].used && g_flocks[i].ino == ino && g_flocks[i].pid == pid && g_flocks[i].fd == fd) {
            g_flocks[i].type = base;
            return 0;
        }
        if (!g_flocks[i].used && empty < 0) empty = i;
    }
    if (empty < 0) return -ENOLCK;
    g_flocks[empty].used = 1;
    g_flocks[empty].type = base;
    g_flocks[empty].fd = fd;
    g_flocks[empty].ino = ino;
    g_flocks[empty].pid = pid;
    return 0;
}

static struct fcntl_lock_entry *fcntl_find_conflict(uint32_t ino, uint32_t pid, uint8_t l_type, uint64_t start, uint64_t end) {
    for (int i = 0; i < MAX_FCNTL_LOCKS; i++) {
        struct fcntl_lock_entry *e = &g_fcntl_locks[i];
        if (!e->used || e->ino != ino || e->pid == pid) continue;
        if (e->end < start || e->start > end) continue;
        if (l_type == F_WRLCK_TP || e->type == F_WRLCK_TP) return e;
    }
    return NULL;
}

static int fcntl_insert_piece(uint32_t ino, uint32_t pid, uint8_t type, uint64_t start, uint64_t end) {
    /* Try coalescing with adjacent/touching same-owner same-type piece */
    for (int i = 0; i < MAX_FCNTL_LOCKS; i++) {
        struct fcntl_lock_entry *e = &g_fcntl_locks[i];
        if (!e->used || e->ino != ino || e->pid != pid || e->type != type) continue;
        if (e->end != UINT64_MAX && e->end + 1ULL == start) { e->end = end; return 0; }
        if (end != UINT64_MAX && end + 1ULL == e->start) { e->start = start; return 0; }
    }
    for (int i = 0; i < MAX_FCNTL_LOCKS; i++) {
        if (!g_fcntl_locks[i].used) {
            g_fcntl_locks[i].used = 1;
            g_fcntl_locks[i].type = type;
            g_fcntl_locks[i].ino = ino;
            g_fcntl_locks[i].pid = pid;
            g_fcntl_locks[i].start = start;
            g_fcntl_locks[i].end = end;
            return 0;
        }
    }
    return -ENOLCK;
}

static int fcntl_apply_range(uint32_t ino, uint32_t pid, uint8_t l_type, uint64_t start, uint64_t end) {
    if (l_type != F_UNLCK_TP && fcntl_find_conflict(ino, pid, l_type, start, end) != NULL) {
        return -EAGAIN;
    }
    for (int i = 0; i < MAX_FCNTL_LOCKS; i++) {
        struct fcntl_lock_entry *e = &g_fcntl_locks[i];
        if (!e->used || e->ino != ino || e->pid != pid) continue;
        if (e->end < start || e->start > end) continue;
        uint64_t os = e->start, oe = e->end;
        uint8_t ot = e->type;
        if (os < start && oe > end) {
            e->end = start - 1ULL;
            int rc = fcntl_insert_piece(ino, pid, ot, end + 1ULL, oe);
            if (rc != 0) return rc;
        } else if (os < start) {
            e->end = start - 1ULL;
        } else if (oe > end) {
            e->start = end + 1ULL;
        } else {
            e->used = 0;
        }
    }
    if (l_type != F_UNLCK_TP) {
        return fcntl_insert_piece(ino, pid, l_type, start, end);
    }
    return 0;
}

static void wake_eligible_waiters(uint32_t ino) {
    /* Wake eligible lock waiters in strict FIFO enqueue order to prevent
     * lower-slot starvation under lock contention. */
    uint8_t skipped[MAX_LOCK_WAITERS];
    memset(skipped, 0, sizeof(skipped));
    for (;;) {
        int best = -1;
        uint64_t best_seq = UINT64_MAX;
        for (int i = 0; i < MAX_LOCK_WAITERS; i++) {
            struct lock_waiter_entry *w = &g_lock_waiters[i];
            if (!w->used || skipped[i]) continue;
            if (ino != 0U && w->ino != ino) continue;
            if (w->seq < best_seq) {
                best_seq = w->seq;
                best = i;
            }
        }
        if (best < 0) break;
        struct lock_waiter_entry *w = &g_lock_waiters[best];
        int rc = w->is_flock
            ? flock_apply(w->ino, w->pid, w->fd, w->op_or_type)
            : fcntl_apply_range(w->ino, w->pid, (uint8_t)w->op_or_type, w->start, w->end);
        if (rc == 0) {
            uint64_t tok = w->wait_token;
            w->used = 0;
            push_wake_token(tok);
        } else {
            skipped[best] = 1;
        }
    }
}

static int enqueue_lock_waiter(
    uint8_t is_flock, uint32_t ino, uint32_t pid, uint16_t fd,
    uint32_t op_or_type, uint64_t start, uint64_t end, uint64_t tok
) {
    for (int i = 0; i < MAX_LOCK_WAITERS; i++) {
        if (!g_lock_waiters[i].used) {
            g_lock_waiters[i].used = 1;
            g_lock_waiters[i].is_flock = is_flock;
            g_lock_waiters[i].fd = fd;
            g_lock_waiters[i].ino = ino;
            g_lock_waiters[i].pid = pid;
            g_lock_waiters[i].op_or_type = op_or_type;
            g_lock_waiters[i].start = start;
            g_lock_waiters[i].end = end;
            g_lock_waiters[i].wait_token = tok;
            g_lock_waiters[i].seq = ++g_lock_waiter_seq;
            return 0;
        }
    }
    return -ENOLCK;
}

static int fcntl_compute_range(uint32_t ino, uint16_t whence, int64_t l_start, int64_t l_len, uint64_t cur_off, uint64_t *out_s, uint64_t *out_e) {
    int64_t base = 0;
    if (whence == 0U) {
        base = 0;
    } else if (whence == 1U) {
        base = (int64_t)cur_off;
    } else if (whence == 2U) {
        uint64_t iblk = 0; size_t ioff = 0;
        int rc = locate_inode(ino, &iblk, &ioff);
        if (rc != 0) return rc;
        const uint8_t *ip = blk_get_ro(iblk);
        if (!ip) return -EIO;
        base = (int64_t)inode_get_size(ip + ioff);
    } else {
        return -EINVAL;
    }
    int64_t off = base + l_start;
    if (l_len >= 0) {
        if (off < 0) return -EINVAL;
        *out_s = (uint64_t)off;
        *out_e = (l_len == 0) ? UINT64_MAX : ((uint64_t)off + (uint64_t)l_len - 1ULL);
    } else {
        int64_t s = off + l_len;
        if (s < 0 || off < s + 1) return -EINVAL;
        *out_s = (uint64_t)s;
        *out_e = (uint64_t)(off - 1);
    }
    return 0;
}

static void lock_handle_close_inode(uint32_t ino, uint32_t pid, uint16_t fd, uint32_t flags, uint32_t ofd_tok) {
    if (ofd_tok != 0U) {
        for (int i = 0; i < MAX_LOCK_WAITERS; i++) {
            if (g_lock_waiters[i].used && g_lock_waiters[i].pid == ofd_tok) {
                g_lock_waiters[i].used = 0;
            }
        }
    }
    for (int i = 0; i < MAX_FCNTL_LOCKS; i++) {
        if (g_fcntl_locks[i].used && g_fcntl_locks[i].ino == ino && g_fcntl_locks[i].pid == pid) {
            g_fcntl_locks[i].used = 0;
        }
    }
    for (int i = 0; i < MAX_FLOCK_ENTRIES; i++) {
        if (!g_flocks[i].used || g_flocks[i].ino != ino) continue;
        if (ofd_tok != 0U && g_flocks[i].pid == ofd_tok) {
            g_flocks[i].used = 0;
            continue;
        }
        if (g_flocks[i].pid == pid && (!(flags & 1U) || g_flocks[i].fd == fd)) g_flocks[i].used = 0;
    }
    wake_eligible_waiters(ino);
}

static void lock_handle_proc_exit(uint32_t pid) {
    if (pid == 0U) return;
    for (int i = 0; i < MAX_LOCK_WAITERS; i++) {
        if (g_lock_waiters[i].used && g_lock_waiters[i].pid == pid) g_lock_waiters[i].used = 0;
    }
    for (int i = 0; i < MAX_FCNTL_LOCKS; i++) {
        if (g_fcntl_locks[i].used && g_fcntl_locks[i].pid == pid) g_fcntl_locks[i].used = 0;
    }
    for (int i = 0; i < MAX_FLOCK_ENTRIES; i++) {
        if (g_flocks[i].used && g_flocks[i].pid == pid) g_flocks[i].used = 0;
    }
    wake_eligible_waiters(0U);
}

static void lock_handle_cancel_wait(uint64_t tok) {
    if (tok == 0ULL) return;
    for (int i = 0; i < MAX_LOCK_WAITERS; i++) {
        if (g_lock_waiters[i].used && g_lock_waiters[i].wait_token == tok) g_lock_waiters[i].used = 0;
    }
}

static inline void ext4_decode_ts(const uint8_t *inop, size_t off, size_t extra_off, int has_extra, int64_t *out_sec, uint32_t *out_nsec) {
    int32_t lo = (int32_t)get32(inop, off);
    int64_t sec = (int64_t)lo;
    uint32_t nsec = 0;
    if (has_extra) {
        uint32_t ex = get32(inop, extra_off);
        sec += ((int64_t)(ex & 3U)) << 32;
        nsec = ex >> 2;
        if (nsec >= 1000000000U) nsec = 0;
    }
    *out_sec = sec;
    *out_nsec = nsec;
}

static inline void ext4_encode_ts(uint8_t *inop, size_t off, size_t extra_off, int has_extra, int64_t sec, uint32_t nsec) {
    uint32_t lo = (uint32_t)sec;
    put32(inop, off, lo);
    if (has_extra) {
        uint32_t hi = ((uint32_t)((sec - (int64_t)(int32_t)lo) >> 32)) & 3U;
        uint32_t ex = ((nsec % 1000000000U) << 2) | hi;
        put32(inop, extra_off, ex);
    }
}

/* Request dispatcher */
static inline struct lexfs_shm_hdr *slot_hdr(uint8_t *shm, uint32_t s) {
    return (struct lexfs_shm_hdr *)(shm + (size_t)(1U + s / 6U) * 4096ULL + (size_t)(s % 6U) * 640ULL);
}

#define MAX_ORPHAN_INOS 256U
static uint32_t g_orphan_inos[MAX_ORPHAN_INOS];
static uint32_t g_orphan_cnt = 0U;

static void orphan_add(uint32_t ino) {
    if (!ino) return;
    for (uint32_t i = 0; i < g_orphan_cnt; i++) {
        if (g_orphan_inos[i] == ino) return;
    }
    if (g_orphan_cnt < MAX_ORPHAN_INOS) {
        g_orphan_inos[g_orphan_cnt++] = ino;
    }
}

static void orphan_finalize_one(uint32_t ino) {
    if (!ino) return;
    int found = -1;
    for (uint32_t i = 0; i < g_orphan_cnt; i++) {
        if (g_orphan_inos[i] == ino) { found = (int)i; break; }
    }
    if (found >= 0) {
        g_orphan_inos[found] = g_orphan_inos[g_orphan_cnt - 1U];
        g_orphan_cnt--;
    }
    uint64_t tib = 0; size_t tio = 0;
    if (locate_inode(ino, &tib, &tio) != 0) return;
    uint8_t *tip = blk_get_meta_rw(tib);
    if (!tip) return;
    free_inode_xattr_block(tip + tio);
    free_all_inode_blocks(ino, tip + tio);
    put16(tip + tio, 0x1A, 0);
    put32(tip + tio, 0x14, ++G.now_ts);
    inode_set_size(tip + tio, 0);
    inode_update_csum(ino, tip + tio);
    free_inode(ino, 0);
    mark_tx_dirty();
}

static void orphan_finalize_all(void) {
    while (g_orphan_cnt > 0U) {
        orphan_finalize_one(g_orphan_inos[g_orphan_cnt - 1U]);
    }
}

static int create_dir_in_dir(uint32_t p_ino, const char *base, uint16_t mode, uint32_t *out_ino) {
    uint32_t nino = alloc_inode(1);
    if (!nino) return -ENOSPC;
    uint64_t dbl = alloc_block((nino - 1) / G.inodes_per_group);
    if (!dbl) { free_inode(nino, 1); return -ENOSPC; }
    uint8_t *db = blk_get_meta_rw(dbl);
    memset(db, 0, 4096);
    size_t lim = G.has_csum ? 4084U : 4096U;
    put32(db, 0, nino); put16(db, 4, 12); db[6] = 1; db[7] = EXT2_FT_DIR; db[8] = '.';
    put32(db, 12, p_ino); put16(db, 16, (uint16_t)(lim - 12)); db[18] = 2; db[19] = EXT2_FT_DIR; db[20] = '.'; db[21] = '.';
    dirblk_update_csum(nino, 1, db);

    uint16_t eff_dmode = EXT2_S_IFDIR | (mode & 0x0fffU);
    uint32_t eff_dgid = g_req_gid;
    ext4_apply_parent_sgid(p_ino, &eff_dmode, &eff_dgid);
    uint64_t iblk = 0; size_t ioff = 0;
    locate_inode(nino, &iblk, &ioff);
    uint8_t *ip = blk_get_meta_rw(iblk);
    uint8_t *ninop = ip + ioff;
    init_new_inode(ninop, eff_dmode, 2, 1);
    inode_set_gid(ninop, eff_dgid);
    inode_set_size(ninop, 4096);
    put32(ninop, 0x1C, 8);
    if (get32(ninop, 0x20) & EXT4_EXTENTS_FL) {
        put16(ninop + 0x28, 2, 1);
        ext4_extent_set(ninop + 0x28 + 12, 0, 1, dbl);
    } else {
        put32(ninop, 0x28, (uint32_t)dbl);
    }
    inode_update_csum(nino, ninop);
    dcache_invalidate_dir(nino);

    int rc = dir_add_entry(p_ino, nino, base, EXT2_FT_DIR);
    if (rc != 0) { free_block(dbl); free_inode(nino, 1); return rc; }
    uint64_t piblk = 0; size_t pioff = 0;
    locate_inode(p_ino, &piblk, &pioff);
    uint8_t *pip = blk_get_meta_rw(piblk);
    put16(pip + pioff, 0x1A, get16(pip + pioff, 0x1A) + 1);
    inode_update_csum(p_ino, pip + pioff);
    *out_ino = nino;
    return 0;
}

static void handle_request_inner(
    struct lexfs_shm_hdr *hdr, const uint8_t *path1_page, const uint8_t *path2_page,
    uint8_t *data_buf, const uint8_t *bulk_wr_buf, uint8_t *bulk_rd_buf
) {
    static char p1[LEXFS_PATH_MAX], p2[LEXFS_PATH_MAX];
    size_t l1 = 0, l2 = 0;
    if (hdr->version >= LEXFS_SHM_VERSION_V4) {
        l1 = hdr->path_len < (LEXFS_PATH_MAX - 1) ? hdr->path_len : (LEXFS_PATH_MAX - 1);
        l2 = hdr->path2_len < (LEXFS_PATH_MAX - 1) ? hdr->path2_len : (LEXFS_PATH_MAX - 1);
        const void *src1 = (l1 <= 255U || !path1_page) ? (const void *)hdr->path : (const void *)path1_page;
        const void *src2 = (l2 <= 255U || !path2_page) ? (const void *)hdr->path2 : (const void *)path2_page;
        memcpy(p1, src1, l1); p1[l1] = '\0';
        memcpy(p2, src2, l2); p2[l2] = '\0';
    } else if (hdr->version >= LEXFS_SHM_VERSION_V3 && path1_page && path2_page) {
        l1 = hdr->path_len < (LEXFS_PATH_MAX - 1) ? hdr->path_len : (LEXFS_PATH_MAX - 1);
        l2 = hdr->path2_len < (LEXFS_PATH_MAX - 1) ? hdr->path2_len : (LEXFS_PATH_MAX - 1);
        memcpy(p1, path1_page, l1); p1[l1] = '\0';
        memcpy(p2, path2_page, l2); p2[l2] = '\0';
    } else {
        l1 = hdr->path_len < 255 ? hdr->path_len : 255;
        l2 = hdr->path2_len < 255 ? hdr->path2_len : 255;
        memcpy(p1, hdr->path, l1); p1[l1] = '\0';
        memcpy(p2, hdr->path2, l2); p2[l2] = '\0';
    }

    if (hdr->op == OP_FLOCK || hdr->op == OP_FCNTL_LK || hdr->op == OP_CLOSE_INODE ||
        hdr->op == OP_FS_PROC_EXIT || hdr->op == OP_FS_CANCEL_WAIT ||
        hdr->op == OP_READ || hdr->op == OP_WRITE || hdr->op == OP_SHUTDOWN ||
        hdr->op == OP_BUILD_DIR_PATH || hdr->op == OP_GET_CACHE_PAGES || hdr->op == OP_SHRINK_CACHE ||
        hdr->op == OP_SYNC || hdr->op == OP_IOCTL || hdr->op == OP_POLL) {
        g_req_supp_count = 0;
    } else {
        uint64_t sc = (uint64_t)hdr->resp_status;
        if (sc > 16ULL) sc = 0ULL;
        g_req_supp_count = (uint32_t)sc;
        if (sc > 0ULL) {
            g_req_supp_gids[0]  = hdr->resp_ino & 0xffffU;
            g_req_supp_gids[1]  = (hdr->resp_ino >> 16) & 0xffffU;
            g_req_supp_gids[2]  = hdr->resp_mode & 0xffffU;
            g_req_supp_gids[3]  = (hdr->resp_mode >> 16) & 0xffffU;
            g_req_supp_gids[4]  = (uint32_t)(hdr->resp_size & 0xffffULL);
            g_req_supp_gids[5]  = (uint32_t)((hdr->resp_size >> 16) & 0xffffULL);
            g_req_supp_gids[6]  = (uint32_t)((hdr->resp_size >> 32) & 0xffffULL);
            g_req_supp_gids[7]  = (uint32_t)((hdr->resp_size >> 48) & 0xffffULL);
            g_req_supp_gids[8]  = hdr->resp_nlink & 0xffffU;
            g_req_supp_gids[9]  = (hdr->resp_nlink >> 16) & 0xffffU;
            g_req_supp_gids[10] = hdr->resp_data_len & 0xffffU;
            g_req_supp_gids[11] = (hdr->resp_data_len >> 16) & 0xffffU;
            g_req_supp_gids[12] = (uint32_t)(hdr->resp_next_cursor & 0xffffULL);
            g_req_supp_gids[13] = (uint32_t)((hdr->resp_next_cursor >> 16) & 0xffffULL);
            g_req_supp_gids[14] = (uint32_t)((hdr->resp_next_cursor >> 32) & 0xffffULL);
            g_req_supp_gids[15] = (uint32_t)((hdr->resp_next_cursor >> 48) & 0xffffULL);
        }
    }

    hdr->resp_status = 0;
    hdr->resp_data_len = 0;
    hdr->resp_ino = 0;
    hdr->resp_mode = 0;
    hdr->resp_size = 0;
    hdr->resp_nlink = 0;
    hdr->resp_next_cursor = 0;

    if (hdr->op == OP_FLOCK || hdr->op == OP_FCNTL_LK || hdr->op == OP_CLOSE_INODE || hdr->op == OP_FS_PROC_EXIT) {
        g_req_uid = 0;
        g_req_gid = 0;
    } else {
        g_req_uid = hdr->pad0 & 0xffffU;
        g_req_gid = (hdr->pad0 >> 16) & 0xffffU;
    }

    g_resolve_world_x = 1;
    switch (hdr->op) {
    case OP_LOOKUP:
    case OP_STAT: {
        uint32_t ino = hdr->ino;
        if (ino == 0) {
            int follow = (hdr->flags & 1U) ? 0 : 1;
            int rc = resolve_path_ex(p1, follow, &ino, 0);
            if (rc != 0) {
                hdr->resp_status = rc;
                if (g_resolve_world_x) hdr->resp_nlink = 0x80000000U;
                return;
            }
        }
        uint64_t iblk = 0; size_t ioff = 0;
        int rc = locate_inode(ino, &iblk, &ioff);
        if (rc != 0) { hdr->resp_status = rc; return; }
        const uint8_t *ip = blk_get_ro(iblk);
        if (!ip) { hdr->resp_status = -EIO; return; }
        const uint8_t *inop = ip + ioff;
        if (hdr->op == OP_LOOKUP && (hdr->mode & 7U) != 0U) {
            if (!ext4_dac_check(g_req_uid, g_req_gid, inop, hdr->mode & 7U)) {
                hdr->resp_status = -EACCES;
                return;
            }
        }
        hdr->resp_ino = ino;
        hdr->resp_mode = get16(inop, 0);
        hdr->resp_nlink = (uint32_t)get16(inop, 0x1A) | (g_resolve_world_x ? 0x80000000U : 0U);
        hdr->resp_size = inode_get_size(inop);
        hdr->resp_next_cursor = ((uint64_t)inode_get_gid(inop) << 32) | (uint64_t)inode_get_uid(inop);
        if (hdr->op == OP_STAT) {
            uint16_t eis = (G.inode_size >= 256U) ? get16(inop, 0x80) : 0U;
            int64_t a_sec = 0, m_sec = 0, c_sec = 0;
            uint32_t a_ns = 0, m_ns = 0, c_ns = 0;
            ext4_decode_ts(inop, 0x08, 0x8C, (G.inode_size >= 256U && (0x80U + eis) >= 0x90U), &a_sec, &a_ns);
            ext4_decode_ts(inop, 0x10, 0x88, (G.inode_size >= 256U && (0x80U + eis) >= 0x8CU), &m_sec, &m_ns);
            ext4_decode_ts(inop, 0x0C, 0x84, (G.inode_size >= 256U && (0x80U + eis) >= 0x88U), &c_sec, &c_ns);
            put64(hdr->path2, 0, (uint64_t)a_sec);
            put64(hdr->path2, 8, (uint64_t)m_sec);
            put64(hdr->path2, 16, (uint64_t)c_sec);
            put32(hdr->path2, 24, a_ns);
            put32(hdr->path2, 28, m_ns);
            put32(hdr->path2, 32, c_ns);
            put32(hdr->path2, 36, 0x54534D50U);
            uint64_t rdev = 0ULL;
            if ((hdr->resp_mode & EXT2_S_IFMT) == EXT2_S_IFCHR || (hdr->resp_mode & EXT2_S_IFMT) == EXT2_S_IFBLK) {
                uint32_t d0 = get32(inop, 0x28);
                uint32_t d1 = get32(inop, 0x2C);
                if (d0 != 0U) {
                    uint32_t maj = (d0 >> 8) & 0xffU;
                    uint32_t min = d0 & 0xffU;
                    rdev = ((uint64_t)maj << 8) | (uint64_t)min;
                } else {
                    uint32_t maj = (d1 >> 8) & 0xfffU;
                    uint32_t min = (d1 & 0xffU) | ((d1 >> 12) & ~0xffU);
                    rdev = ((uint64_t)maj << 8) | (uint64_t)(min & 0xffU) | ((uint64_t)(min & ~0xffU) << 12);
                }
            }
            put64(hdr->path2, 40, rdev);
        }
        break;
    }
    case OP_OPEN_CREATE: {
        if (strcmp(p1, ".lexfs_test_jbd2_crash") == 0) {
            if (g_req_uid != 0U) { hdr->resp_status = -EPERM; return; }
            hdr->resp_ino = TEST_JBD2_CRASH_VINO;
            hdr->resp_mode = EXT2_S_IFREG | 0644U;
            hdr->resp_nlink = 1;
            hdr->resp_size = 0;
            return;
        }
        uint32_t ino = hdr->ino;
        uint32_t resolve_flags = (uint32_t)(hdr->offset & 0x3fULL);
        int is_reg_only = (hdr->offset & 0x100ULL) != 0ULL;
        int is_opath = ((hdr->offset & 0x200ULL) != 0ULL) || ((hdr->flags & 0x200000U) != 0U);
        int anchor_in_mnt = (hdr->offset & 0x8000ULL) != 0ULL;
        const char *anchor_rel = p2;
        int follow = ((hdr->flags & 0x20000U) == 0U) && ((hdr->flags & (O_CREAT | O_EXCL)) != (O_CREAT | O_EXCL));
        int created_new = 0;
        int rc = 0;
        if (ino != 0) {
            rc = 0;
        } else if (hdr->flags & O_CREAT) {
            if ((hdr->flags & O_DIRECTORY) && !(hdr->flags & O_EXCL)) { hdr->resp_status = -EINVAL; return; }
            if (!(hdr->flags & O_DIRECTORY) && p1[0] != '\0' && p1[strlen(p1) - 1] == '/') {
                hdr->resp_status = -EISDIR; return;
            }
            char cur_cpath[LEXFS_PATH_MAX];
            size_t init_l = strlen(p1);
            if (init_l >= sizeof(cur_cpath)) { hdr->resp_status = -ENAMETOOLONG; return; }
            memcpy(cur_cpath, p1, init_l + 1);
            int cur_anc_in_mnt = anchor_in_mnt;
            int hops = 0;
            for (;;) {
                size_t cpl = strlen(cur_cpath);
                if (cpl > 0 && cur_cpath[cpl - 1] == '/') {
                    rc = (resolve_flags != 0U)
                        ? resolve_path_openat2_step(anchor_rel, cur_anc_in_mnt, cur_anc_in_mnt ? anchor_rel : "", cur_cpath, 1, resolve_flags, &ino, 0)
                        : resolve_path_ex(cur_cpath, 1, &ino, 0);
                    if (rc == -ENOENT && !(hdr->flags & O_DIRECTORY)) rc = -EISDIR;
                    if (rc != 0) { hdr->resp_status = rc; return; }
                    break;
                }
                uint32_t p_ino = 0; char base[256];
                if (resolve_flags != 0U) {
                    rc = resolve_parent_and_base_openat2(anchor_rel, cur_anc_in_mnt, cur_cpath, resolve_flags, &p_ino, base, sizeof(base));
                } else {
                    rc = resolve_parent_and_base(cur_cpath, &p_ino, base, sizeof(base));
                }
                if (rc != 0) { hdr->resp_status = rc; return; }
                size_t blen = strlen(base);
                rc = dir_lookup_one(p_ino, base, blen, &ino);
                if (rc == -ENOENT) {
                    rc = ext4_dac_check_ino(g_req_uid, g_req_gid, p_ino, 3U);
                    if (rc != 0) { hdr->resp_status = rc; return; }
                    if (hdr->flags & O_DIRECTORY) {
                        rc = create_dir_in_dir(p_ino, base, (uint16_t)hdr->mode, &ino);
                    } else {
                        rc = create_file_in_dir(p_ino, base, (uint16_t)hdr->mode, &ino);
                    }
                    if (rc != 0) { hdr->resp_status = rc; return; }
                    if (mark_tx_dirty() != 0) { hdr->resp_status = -EIO; return; }
                    created_new = 1;
                    break;
                }
                if (rc != 0) { hdr->resp_status = rc; return; }
                if (hops == 0 && (hdr->flags & O_EXCL)) { hdr->resp_status = -EEXIST; return; }
                int trc = ext4_traverse_check_ino(g_req_uid, g_req_gid, p_ino);
                if (trc != 0) { hdr->resp_status = trc; return; }
                uint64_t sib = 0; size_t sio = 0;
                locate_inode(ino, &sib, &sio);
                const uint8_t *sip = blk_get_ro(sib);
                if (!sip) { hdr->resp_status = -EIO; return; }
                if ((get16(sip + sio, 0) & EXT2_S_IFMT) != EXT2_S_IFLNK) {
                    break;
                }
                if (!follow || (resolve_flags & 0x04U)) { hdr->resp_status = -ELOOP; return; }
                if (++hops > 32) { hdr->resp_status = -ELOOP; return; }
                char tgt[LEXFS_PATH_MAX]; size_t tlen = 0;
                rc = read_symlink_target(ino, tgt, sizeof(tgt), &tlen);
                if (rc != 0) { hdr->resp_status = rc; return; }
                if (tlen == 0) { hdr->resp_status = -ENOENT; return; }
                char next_cpath[LEXFS_PATH_MAX];
                if (tgt[0] == '/') {
                    if (resolve_flags & 0x09U) { hdr->resp_status = -EXDEV; return; }
                    if ((resolve_flags & 0x10U) && cur_anc_in_mnt) {
                        const char *t = tgt;
                        while (*t == '/') t++;
                        if (*t == '\0') {
                            rc = resolve_path_openat2_step(anchor_rel, cur_anc_in_mnt, cur_anc_in_mnt ? anchor_rel : "", "", 1, resolve_flags, &ino, 0);
                            if (rc != 0) { hdr->resp_status = rc; return; }
                            break;
                        }
                        snprintf(next_cpath, sizeof(next_cpath), "%s", t);
                    } else {
                        size_t mplen = strlen(g_mount_point);
                        const char *t = tgt;
                        if (mplen > 1 && strncmp(t, g_mount_point, mplen) == 0 && t[mplen] == '/') {
                            t += mplen + 1;
                        } else if (mplen > 1 && strcmp(t, g_mount_point) == 0) {
                            ino = EXT2_ROOT_INO;
                            break;
                        } else {
                            hdr->resp_status = -ENOENT;
                            return;
                        }
                        snprintf(next_cpath, sizeof(next_cpath), "%s", t);
                        cur_anc_in_mnt = 0;
                    }
                } else {
                    char par_copy[LEXFS_PATH_MAX];
                    snprintf(par_copy, sizeof(par_copy), "%s", cur_cpath);
                    char *sl = strrchr(par_copy, '/');
                    int nfmt = 0;
                    if (sl) {
                        *sl = '\0';
                        nfmt = snprintf(next_cpath, sizeof(next_cpath), "%s/%s", par_copy, tgt);
                    } else {
                        nfmt = snprintf(next_cpath, sizeof(next_cpath), "%s", tgt);
                    }
                    if (nfmt < 0 || (size_t)nfmt >= sizeof(next_cpath)) { hdr->resp_status = -ENAMETOOLONG; return; }
                }
                snprintf(cur_cpath, sizeof(cur_cpath), "%s", next_cpath);
            }
        } else {
            rc = (resolve_flags != 0U)
                ? resolve_path_openat2_step(anchor_rel, anchor_in_mnt, anchor_in_mnt ? anchor_rel : "", p1, follow, resolve_flags, &ino, 0)
                : resolve_path_ex(p1, follow, &ino, 0);
        }
        if (!created_new && rc != 0) {
            hdr->resp_status = rc;
            if (rc == -ENOENT && g_resolve_world_x) hdr->resp_nlink = 0x80000000U;
            return;
        }
        if (!created_new) {
            if ((hdr->flags & O_CREAT) && (hdr->flags & O_EXCL)) { hdr->resp_status = -EEXIST; return; }
            uint64_t iblk = 0; size_t ioff = 0;
            locate_inode(ino, &iblk, &ioff);
            const uint8_t *ip = blk_get_ro(iblk);
            if (!ip) { hdr->resp_status = -EIO; return; }
            uint16_t mode = get16(ip + ioff, 0);
            if (!follow && (mode & EXT2_S_IFMT) == EXT2_S_IFLNK && !is_opath) { hdr->resp_status = -ELOOP; return; }
            if (is_reg_only && (mode & EXT2_S_IFMT) != EXT2_S_IFREG) { hdr->resp_status = -134; return; }
            if (!is_opath) {
                uint32_t acc = hdr->flags & 3U;
                uint32_t want = (acc == 0U) ? 4U : ((acc == 1U) ? 2U : 6U);
                if (hdr->flags & O_TRUNC) want |= 2U;
                if (!ext4_dac_check(g_req_uid, g_req_gid, ip + ioff, want)) {
                    hdr->resp_status = -EACCES;
                    return;
                }
            }
            if ((mode & EXT2_S_IFMT) == EXT2_S_IFSOCK ||
                (!is_opath && ((mode & EXT2_S_IFMT) == EXT2_S_IFCHR || (mode & EXT2_S_IFMT) == EXT2_S_IFBLK))) {
                hdr->resp_status = -ENXIO;
                return;
            }
            if ((mode & EXT2_S_IFMT) == EXT2_S_IFDIR) {
                if (!is_opath && (hdr->flags & 3U) != 0) { hdr->resp_status = -EISDIR; return; }
            } else if ((mode & EXT2_S_IFMT) == EXT2_S_IFREG) {
                if (hdr->flags & O_DIRECTORY) { hdr->resp_status = -ENOTDIR; return; }
                if (!is_opath && (hdr->flags & O_TRUNC) && ((hdr->flags & 3U) != 0)) {
                    op_truncate_ino(ino, 0);
                    if (g_req_uid != 0U) ext4_strip_reg_priv_bits_ino(ino);
                    if (mark_tx_dirty() != 0) { hdr->resp_status = -EIO; return; }
                }
            } else {
                if (hdr->flags & O_DIRECTORY) { hdr->resp_status = -ENOTDIR; return; }
            }
        }
        uint64_t iblk = 0; size_t ioff = 0;
        locate_inode(ino, &iblk, &ioff);
        const uint8_t *ip = blk_get_ro(iblk);
        if (!ip) { hdr->resp_status = -EIO; return; }
        hdr->resp_ino = ino;
        hdr->resp_mode = (uint32_t)get16(ip + ioff, 0) | (created_new ? 0x10000U : 0U);
        hdr->resp_nlink = (uint32_t)get16(ip + ioff, 0x1A) | (g_resolve_world_x ? 0x80000000U : 0U);
        hdr->resp_size = inode_get_size(ip + ioff);
        hdr->resp_next_cursor = ((uint64_t)inode_get_gid(ip + ioff) << 32) | (uint64_t)inode_get_uid(ip + ioff);
        break;
    }
    case OP_READ: {
        int is_bulk = (hdr->flags & LEXFS_SLOT_F_BULK_RD) && bulk_rd_buf != NULL;
        uint64_t max_len = is_bulk ? LEXFS_BULK_MAX : LEXFS_DATA_MAX;
        uint8_t *dst = is_bulk ? bulk_rd_buf : data_buf;
        struct lexfs_shm_hdr *pin_hdr = (!is_bulk && (hdr->flags & LEXFS_READ_F_WANT_PIN)) ? hdr : NULL;
        uint64_t fsz = 0;
        int n = op_read_ino(hdr->ino, hdr->offset, hdr->length, dst, max_len, pin_hdr, &fsz);
        if (n < 0) hdr->resp_status = n;
        else {
            hdr->resp_data_len = (uint32_t)n;
            hdr->resp_size = fsz;
        }
        break;
    }
    case OP_WRITE: {
        if (hdr->ino == TEST_JBD2_CRASH_VINO) {
            if (g_req_uid != 0U) { hdr->resp_status = -EPERM; return; }
            uint32_t rino = 0;
            if (dir_lookup_one(EXT2_ROOT_INO, "recovered_from_jbd2.txt", 23, &rino) != 0) {
                int rc = create_file_in_dir(EXT2_ROOT_INO, "recovered_from_jbd2.txt", 0644, &rino);
                if (rc != 0) { hdr->resp_status = rc; return; }
            }
            uint64_t end_off = 0;
            int w = op_write_ino(rino, 0, hdr->length, 0, data_buf, &end_off, LEXFS_DATA_MAX, NULL);
            if (w < 0) { hdr->resp_status = w; return; }
            tx_commit(1, 0, 1); /* Commits JBD2 and exits(99) WITHOUT checkpointing home metadata! */
            return;
        }
        int is_bulk = (hdr->flags & LEXFS_SLOT_F_BULK_WR) && bulk_wr_buf != NULL;
        uint64_t max_len = is_bulk ? LEXFS_BULK_MAX : LEXFS_DATA_MAX;
        const uint8_t *src = is_bulk ? bulk_wr_buf : data_buf;
        uint64_t end_off = 0;
        int w = op_write_ino(hdr->ino, hdr->offset, hdr->length, hdr->flags, src, &end_off, max_len, hdr);
        if (w < 0) hdr->resp_status = w;
        else if (mark_tx_dirty() != 0 ||
                 ((hdr->flags & LEXFS_SLOT_F_WRITE_OUT) && flush_data_blocks() != 0)) hdr->resp_status = -EIO;
        else {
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
            rc = ext4_dac_check_ino(g_req_uid, g_req_gid, ino, 2U);
            if (rc != 0) { hdr->resp_status = rc; return; }
        }
        if ((hdr->flags & 2U) != 0U) {
            uint64_t foff = hdr->offset;
            uint64_t flen = hdr->length;
            uint32_t fmode = hdr->mode;
            uint64_t end_off = foff + flen;
            uint64_t ib = 0; size_t io = 0;
            int rc = locate_inode(ino, &ib, &io);
            if (rc != 0) { hdr->resp_status = rc; return; }
            const uint8_t *ip_ro = blk_get_ro(ib);
            if (!ip_ro) { hdr->resp_status = -EIO; return; }
            if ((get16(ip_ro + io, 0) & EXT2_S_IFMT) == EXT2_S_IFDIR) { hdr->resp_status = -EISDIR; return; }
            uint64_t cur_sz = inode_get_size(ip_ro + io);
            int changed = 0;
            if (fmode == 0U) {
                rc = op_truncate_ino_ex(ino, end_off, 1, &changed);
                if (rc == 0 && g_req_uid != 0U) { ext4_strip_reg_priv_bits_ino(ino); changed = 1; }
                if (rc != 0) hdr->resp_status = rc;
                else if (changed && mark_tx_dirty() != 0) hdr->resp_status = -EIO;
            } else if (fmode == 1U) {
                if (g_req_uid != 0U) { ext4_strip_reg_priv_bits_ino(ino); if (mark_tx_dirty() != 0) hdr->resp_status = -EIO; }
                else hdr->resp_status = 0;
            } else if (fmode == 3U || fmode == 0x10U || fmode == 0x11U) {
                static uint8_t zbuf[4096];
                if (fmode == 0x10U && end_off > cur_sz) {
                    rc = op_truncate_ino_ex(ino, end_off, 1, &changed);
                    if (rc != 0) { hdr->resp_status = rc; return; }
                    cur_sz = end_off;
                }
                uint64_t zend = (end_off < cur_sz) ? end_off : cur_sz;
                uint64_t cur = foff;
                while (cur < zend) {
                    uint64_t rem = zend - cur;
                    uint64_t step = rem > 4096ULL ? 4096ULL : rem;
                    uint64_t dummy_end = 0;
                    int w = op_write_ino(ino, cur, step, 0U, zbuf, &dummy_end, 4096ULL, NULL);
                    if (w < 0) { hdr->resp_status = w; return; }
                    cur += (uint64_t)w;
                    changed = 1;
                }
                if (g_req_uid != 0U) { ext4_strip_reg_priv_bits_ino(ino); changed = 1; }
                if (changed && mark_tx_dirty() != 0) hdr->resp_status = -EIO;
            } else {
                hdr->resp_status = -EOPNOTSUPP;
            }
            break;
        }
        int changed = 0;
        int grow_only = (hdr->flags & 1U) != 0;
        int rc = op_truncate_ino_ex(ino, hdr->length, grow_only, &changed);
        if (rc == 0 && !grow_only && g_req_uid != 0U) {
            ext4_strip_reg_priv_bits_ino(ino);
            changed = 1;
        }
        if (rc != 0) hdr->resp_status = rc;
        else if (changed && mark_tx_dirty() != 0) hdr->resp_status = -EIO;
        break;
    }
    case OP_MKDIR: {
        if (p1[0] == '\0') { hdr->resp_status = -EEXIST; return; }
        uint32_t p_ino = 0; char base[256];
        int rc = resolve_parent_and_base(p1, &p_ino, base, sizeof(base));
        if (rc != 0) { hdr->resp_status = rc; return; }
        rc = ext4_dac_check_ino(g_req_uid, g_req_gid, p_ino, 1U);
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint32_t existing = 0;
        if (dir_lookup_one(p_ino, base, strlen(base), &existing) == 0) {
            hdr->resp_status = -EEXIST; return;
        }
        rc = ext4_dac_check_ino(g_req_uid, g_req_gid, p_ino, 3U);
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint32_t nino = 0;
        rc = create_dir_in_dir(p_ino, base, (uint16_t)hdr->mode, &nino);
        if (rc != 0) { hdr->resp_status = rc; return; }
        if (mark_tx_dirty() != 0) hdr->resp_status = -EIO;
        break;
    }
    case OP_RMDIR: {
        if (p1[0] == '\0') { hdr->resp_status = -EBUSY; return; }
        uint32_t p_ino = 0; char base[256];
        int rc = resolve_parent_and_base(p1, &p_ino, base, sizeof(base));
        if (rc != 0) { hdr->resp_status = rc; return; }
        rc = ext4_dac_check_ino(g_req_uid, g_req_gid, p_ino, 3U);
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint32_t t_ino = 0;
        rc = dir_lookup_one(p_ino, base, strlen(base), &t_ino);
        if (rc != 0) { hdr->resp_status = rc; return; }
        if (t_ino == EXT2_ROOT_INO) { hdr->resp_status = -EBUSY; return; }
        rc = ext4_sticky_check(g_req_uid, p_ino, t_ino);
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint64_t tib = 0; size_t tio = 0;
        locate_inode(t_ino, &tib, &tio);
        const uint8_t *tip_ro = blk_get_ro(tib);
        if ((get16(tip_ro + tio, 0) & EXT2_S_IFMT) != EXT2_S_IFDIR) { hdr->resp_status = -ENOTDIR; return; }
        if (!dir_is_empty(t_ino)) { hdr->resp_status = -ENOTEMPTY; return; }
        dir_remove_entry(p_ino, base);
        dcache_invalidate_dir(t_ino);
        uint8_t *tip = blk_get_meta_rw(tib);
        free_inode_xattr_block(tip + tio);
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
        if (mark_tx_dirty() != 0) hdr->resp_status = -EIO;
        break;
    }
    case OP_UNLINK: {
        if (p1[0] == '\0') { hdr->resp_status = -EISDIR; return; }
        int p1_slash = (p1[strlen(p1) - 1] == '/');
        uint32_t p_ino = 0; char base[256];
        int rc = resolve_parent_and_base(p1, &p_ino, base, sizeof(base));
        if (rc != 0) { hdr->resp_status = rc; return; }
        rc = ext4_dac_check_ino(g_req_uid, g_req_gid, p_ino, 3U);
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint32_t t_ino = 0;
        rc = dir_lookup_one(p_ino, base, strlen(base), &t_ino);
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint64_t tib = 0; size_t tio = 0;
        locate_inode(t_ino, &tib, &tio);
        const uint8_t *tip_ro = blk_get_ro(tib);
        uint16_t t_mode = get16(tip_ro + tio, 0);
        if ((t_mode & EXT2_S_IFMT) == EXT2_S_IFDIR) { hdr->resp_status = -EISDIR; return; }
        if (p1_slash) { hdr->resp_status = -ENOTDIR; return; }
        rc = ext4_sticky_check(g_req_uid, p_ino, t_ino);
        if (rc != 0) { hdr->resp_status = rc; return; }
        dir_remove_entry(p_ino, base);
        uint8_t *tip = blk_get_meta_rw(tib);
        uint16_t nl = get16(tip + tio, 0x1A);
        if (nl > 1) {
            put16(tip + tio, 0x1A, nl - 1);
            inode_update_csum(t_ino, tip + tio);
        } else if ((hdr->flags & 0x400U) != 0U) {
            put16(tip + tio, 0x1A, 0);
            put32(tip + tio, 0x0C, ++G.now_ts);
            inode_update_csum(t_ino, tip + tio);
            orphan_add(t_ino);
            hdr->resp_size = 1ULL;
        } else {
            free_inode_xattr_block(tip + tio);
            free_all_inode_blocks(t_ino, tip + tio);
            put16(tip + tio, 0x1A, 0);
            put32(tip + tio, 0x14, ++G.now_ts);
            inode_set_size(tip + tio, 0);
            inode_update_csum(t_ino, tip + tio);
            free_inode(t_ino, 0);
        }
        hdr->resp_ino = t_ino;
        hdr->resp_mode = t_mode;
        if (mark_tx_dirty() != 0) hdr->resp_status = -EIO;
        break;
    }
    case OP_READDIR: {
        uint64_t iblk = 0; size_t ioff = 0;
        int rc = locate_inode(hdr->ino, &iblk, &ioff);
        if (rc != 0) { hdr->resp_status = rc; return; }
        const uint8_t *ip = blk_get_ro(iblk);
        if (!ip) { hdr->resp_status = -EIO; return; }
        uint8_t dino_snap[256];
        size_t icopy = G.inode_size <= sizeof(dino_snap) ? (size_t)G.inode_size : sizeof(dino_snap);
        memcpy(dino_snap, ip + ioff, icopy);
        const uint8_t *dino = dino_snap;
        if ((get16(dino, 0) & EXT2_S_IFMT) != EXT2_S_IFDIR) { hdr->resp_status = -ENOTDIR; return; }
        uint64_t dsize = inode_get_size(dino);
        uint64_t cursor = hdr->offset;
        size_t max_b = hdr->length > LEXFS_DATA_MAX ? LEXFS_DATA_MAX : (size_t)hdr->length;
        if (max_b < 24U) { hdr->resp_status = -EINVAL; return; }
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
                if (out_pos + dreclen > max_b) {
                    if (out_pos == 0U) { hdr->resp_status = -EINVAL; return; }
                    break;
                }
                uint8_t dt = (ftype == EXT2_FT_DIR) ? 4 :
                             (ftype == EXT2_FT_SYMLINK ? 10 :
                             (ftype == EXT2_FT_SOCK ? 12 : 8));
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
        if (hdr->flags & 1U) {
            int trc = ext4_dac_check_ino(g_req_uid, g_req_gid, cur, 1U);
            if (trc != 0) { hdr->resp_status = trc; return; }
        }
        if (cur == EXT2_ROOT_INO) { hdr->resp_data_len = 0; return; }
        static char rev[LEXFS_PATH_MAX];
        size_t rev_pos = sizeof(rev);
        int hops = 0;
        while (cur != EXT2_ROOT_INO) {
            if (++hops > 2048) { hdr->resp_status = -ELOOP; return; }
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
                    if (ei == cur && db[off + 7] != EXT4_FT_DIR_CSUM && nl > 0) {
                        size_t need = (size_t)nl + (rev_pos < sizeof(rev) ? 1U : 0U);
                        if (need > rev_pos) { hdr->resp_status = -ENAMETOOLONG; return; }
                        if (rev_pos < sizeof(rev)) rev[--rev_pos] = '/';
                        rev_pos -= (size_t)nl;
                        memcpy(rev + rev_pos, db + off + 8, nl);
                        found = 1; break;
                    }
                    off += rl;
                }
            }
            if (!found) { hdr->resp_status = -ENOENT; return; }
            cur = parent;
        }
        size_t pos = sizeof(rev) - rev_pos;
        if (pos >= LEXFS_PATH_MAX) { hdr->resp_status = -ENAMETOOLONG; return; }
        memcpy(data_buf, rev + rev_pos, pos);
        hdr->resp_data_len = (uint32_t)pos;
        break;
    }
    case OP_RENAME: {
        uint32_t rflags = hdr->flags & ~0x400U;
        if ((rflags & ~3U) != 0U || (rflags & 3U) == 3U) { hdr->resp_status = -EINVAL; return; }
        int p1_slash = (p1[0] != '\0' && p1[strlen(p1) - 1] == '/');
        int p2_slash = (p2[0] != '\0' && p2[strlen(p2) - 1] == '/');
        if (strcmp(p1, p2) == 0 && !p1_slash) return;
        uint32_t op_ino = 0, np_ino = 0; char obase[256], nbase[256];
        int rc = resolve_parent_and_base(p1, &op_ino, obase, sizeof(obase));
        if (rc != 0) { hdr->resp_status = rc; return; }
        rc = ext4_dac_check_ino(g_req_uid, g_req_gid, op_ino, 3U);
        if (rc != 0) { hdr->resp_status = rc; return; }
        rc = resolve_parent_and_base(p2, &np_ino, nbase, sizeof(nbase));
        if (rc != 0) { hdr->resp_status = rc; return; }
        rc = ext4_dac_check_ino(g_req_uid, g_req_gid, np_ino, 3U);
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint32_t old_ino = 0;
        rc = dir_lookup_one(op_ino, obase, strlen(obase), &old_ino);
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint64_t oib = 0; size_t oio = 0;
        locate_inode(old_ino, &oib, &oio);
        uint16_t omode = get16(blk_get_ro(oib) + oio, 0);
        int old_is_dir = (omode & EXT2_S_IFMT) == EXT2_S_IFDIR;
        if (p1_slash && !old_is_dir) { hdr->resp_status = -ENOTDIR; return; }
        rc = ext4_sticky_check(g_req_uid, op_ino, old_ino);
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint8_t ftype = mode_to_ext2_ft(omode);

        if (old_is_dir) {
            uint32_t cur = np_ino; int hops = 0;
            while (cur != EXT2_ROOT_INO && ++hops < 2048) {
                if (cur == old_ino) { hdr->resp_status = -EINVAL; return; }
                uint32_t par = 0;
                if (dir_lookup_one(cur, "..", 2, &par) != 0 || par == cur) break;
                cur = par;
            }
            if (cur == old_ino) { hdr->resp_status = -EINVAL; return; }
        }

        uint32_t new_ino = 0;
        uint32_t replaced_info = 0;
        int has_dst = (dir_lookup_one(np_ino, nbase, strlen(nbase), &new_ino) == 0);
        if (has_dst && p2_slash) {
            uint64_t nib_c = 0; size_t nio_c = 0;
            locate_inode(new_ino, &nib_c, &nio_c);
            if ((get16(blk_get_ro(nib_c) + nio_c, 0) & EXT2_S_IFMT) != EXT2_S_IFDIR) {
                hdr->resp_status = -ENOTDIR; return;
            }
        } else if (!has_dst && p2_slash && !old_is_dir) {
            hdr->resp_status = -ENOTDIR; return;
        }
        if (rflags & 2U) {
            if (!has_dst) { hdr->resp_status = -ENOENT; return; }
            if (new_ino == old_ino) return;
            rc = ext4_sticky_check(g_req_uid, np_ino, new_ino);
            if (rc != 0) { hdr->resp_status = rc; return; }
            uint64_t nib = 0; size_t nio = 0;
            locate_inode(new_ino, &nib, &nio);
            uint16_t nmode = get16(blk_get_ro(nib) + nio, 0);
            int new_is_dir = (nmode & EXT2_S_IFMT) == EXT2_S_IFDIR;
            uint8_t nftype = mode_to_ext2_ft(nmode);
            if (new_is_dir) {
                uint32_t cur = op_ino; int hops = 0;
                while (cur != EXT2_ROOT_INO && ++hops < 2048) {
                    if (cur == new_ino) { hdr->resp_status = -EINVAL; return; }
                    uint32_t par = 0;
                    if (dir_lookup_one(cur, "..", 2, &par) != 0 || par == cur) break;
                    cur = par;
                }
                if (cur == new_ino) { hdr->resp_status = -EINVAL; return; }
            }
            dir_remove_entry(op_ino, obase);
            dir_remove_entry(np_ino, nbase);
            rc = dir_add_entry(np_ino, old_ino, nbase, ftype);
            if (rc == 0) rc = dir_add_entry(op_ino, new_ino, obase, nftype);
            if (rc != 0) { hdr->resp_status = rc; return; }
            if (op_ino != np_ino) {
                if (old_is_dir) {
                    locate_inode(old_ino, &oib, &oio);
                    uint64_t db0 = inode_get_block(blk_get_ro(oib) + oio, 0);
                    if (db0) {
                        uint8_t *db = blk_get_meta_rw(db0);
                        if (get16(db, 4) <= 12 && db[18] == 2 && db[20] == '.' && db[21] == '.') {
                            put32(db, 12, np_ino);
                            dirblk_update_csum(old_ino, get32(blk_get_ro(oib) + oio, 0x64), db);
                            dcache_invalidate_one(old_ino, "..", 2);
                        }
                    }
                }
                if (new_is_dir) {
                    locate_inode(new_ino, &nib, &nio);
                    uint64_t db0 = inode_get_block(blk_get_ro(nib) + nio, 0);
                    if (db0) {
                        uint8_t *db = blk_get_meta_rw(db0);
                        if (get16(db, 4) <= 12 && db[18] == 2 && db[20] == '.' && db[21] == '.') {
                            put32(db, 12, op_ino);
                            dirblk_update_csum(new_ino, get32(blk_get_ro(nib) + nio, 0x64), db);
                            dcache_invalidate_one(new_ino, "..", 2);
                        }
                    }
                }
                if (old_is_dir != new_is_dir) {
                    uint64_t ib = 0; size_t io = 0;
                    locate_inode(op_ino, &ib, &io);
                    uint8_t *ip = blk_get_meta_rw(ib);
                    uint16_t onl = get16(ip + io, 0x1A);
                    if (old_is_dir && onl > 1) put16(ip + io, 0x1A, onl - 1);
                    else if (new_is_dir) put16(ip + io, 0x1A, onl + 1);
                    inode_update_csum(op_ino, ip + io);
                    locate_inode(np_ino, &ib, &io);
                    ip = blk_get_meta_rw(ib);
                    uint16_t nnl = get16(ip + io, 0x1A);
                    if (new_is_dir && nnl > 1) put16(ip + io, 0x1A, nnl - 1);
                    else if (old_is_dir) put16(ip + io, 0x1A, nnl + 1);
                    inode_update_csum(np_ino, ip + io);
                }
            }
            hdr->resp_ino = 0;
            hdr->resp_mode = 0;
            hdr->resp_nlink = 0x7fffffffU;
            if (mark_tx_dirty() != 0) hdr->resp_status = -EIO;
            break;
        }
        int deferred_dst = 0;
        if (has_dst) {
            if (rflags & 1U) { hdr->resp_status = -EEXIST; return; }
            if (new_ino == old_ino) return;
            rc = ext4_sticky_check(g_req_uid, np_ino, new_ino);
            if (rc != 0) { hdr->resp_status = rc; return; }
            uint64_t nib = 0; size_t nio = 0;
            locate_inode(new_ino, &nib, &nio);
            uint16_t nmode = get16(blk_get_ro(nib) + nio, 0);
            int new_is_dir = (nmode & EXT2_S_IFMT) == EXT2_S_IFDIR;
            replaced_info = ((nmode & EXT2_S_IFMT) == EXT2_S_IFREG) ? new_ino : 0x7fffffffU;
            if (old_is_dir && !new_is_dir) { hdr->resp_status = -ENOTDIR; return; }
            if (!old_is_dir && new_is_dir) { hdr->resp_status = -EISDIR; return; }
            if (new_is_dir && !dir_is_empty(new_ino)) { hdr->resp_status = -ENOTEMPTY; return; }
            dir_remove_entry(np_ino, nbase);
            if (new_is_dir) dcache_invalidate_dir(new_ino);
            uint8_t *nip = blk_get_meta_rw(nib);
            uint16_t nnl = get16(nip + nio, 0x1A);
            if (!new_is_dir && nnl > 1U) {
                put16(nip + nio, 0x1A, (uint16_t)(nnl - 1U));
                put32(nip + nio, 0x0C, ++G.now_ts);
                inode_update_csum(new_ino, nip + nio);
            } else if (!new_is_dir && (hdr->flags & 0x400U) != 0U) {
                put16(nip + nio, 0x1A, 0);
                put32(nip + nio, 0x0C, ++G.now_ts);
                inode_update_csum(new_ino, nip + nio);
                orphan_add(new_ino);
                deferred_dst = 1;
            } else {
                free_inode_xattr_block(nip + nio);
                free_all_inode_blocks(new_ino, nip + nio);
                put16(nip + nio, 0x1A, 0);
                put32(nip + nio, 0x14, ++G.now_ts);
                inode_set_size(nip + nio, 0);
                inode_update_csum(new_ino, nip + nio);
                free_inode(new_ino, new_is_dir);
                if (new_is_dir) {
                    uint64_t np_ib = 0; size_t np_io = 0;
                    locate_inode(np_ino, &np_ib, &np_io);
                    uint8_t *np_ip = blk_get_meta_rw(np_ib);
                    uint16_t np_nl = get16(np_ip + np_io, 0x1A);
                    if (np_nl > 1U) put16(np_ip + np_io, 0x1A, (uint16_t)(np_nl - 1U));
                    inode_update_csum(np_ino, np_ip + np_io);
                }
            }
        }
        rc = dir_add_entry(np_ino, old_ino, nbase, ftype);
        if (rc != 0) { hdr->resp_status = rc; return; }
        dir_remove_entry(op_ino, obase);
        hdr->resp_ino = old_ino;
        hdr->resp_mode = omode;
        hdr->resp_nlink = replaced_info;
        if (deferred_dst) hdr->resp_size = 1ULL;
        if (old_is_dir && op_ino != np_ino) {
            uint64_t db0 = inode_get_block(blk_get_ro(oib) + oio, 0);
            if (db0) {
                uint8_t *db = blk_get_meta_rw(db0);
                if (get16(db, 4) <= 12 && db[18] == 2 && db[20] == '.' && db[21] == '.') {
                    put32(db, 12, np_ino);
                    dirblk_update_csum(old_ino, get32(blk_get_ro(oib) + oio, 0x64), db);
                    dcache_invalidate_one(old_ino, "..", 2);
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
        if (mark_tx_dirty() != 0) hdr->resp_status = -EIO;
        break;
    }
    case OP_LINK: {
        uint32_t old_ino = 0, np_ino = 0; char nbase[256];
        int rc = resolve_path_ex(p1, (hdr->flags & 0x400U) != 0, &old_ino, 0);
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint64_t oib = 0; size_t oio = 0;
        locate_inode(old_ino, &oib, &oio);
        const uint8_t *oip_ro = blk_get_ro(oib);
        if (!oip_ro) { hdr->resp_status = -EIO; return; }
        uint16_t omode = get16(oip_ro + oio, 0);
        if ((omode & EXT2_S_IFMT) == EXT2_S_IFDIR) { hdr->resp_status = -EPERM; return; }
        if (g_req_uid != 0U && g_req_uid != inode_get_uid(oip_ro + oio) &&
            !((omode & EXT2_S_IFMT) == EXT2_S_IFREG && (omode & 06000U) == 0U &&
              ext4_dac_check(g_req_uid, g_req_gid, oip_ro + oio, 6U))) {
            hdr->resp_status = -EPERM;
            return;
        }
        if (p2[0] != '\0' && p2[strlen(p2) - 1] == '/') {
            char stripped[LEXFS_PATH_MAX];
            size_t sl = strlen(p2);
            if (sl >= sizeof(stripped)) sl = sizeof(stripped) - 1;
            memcpy(stripped, p2, sl);
            while (sl > 1 && stripped[sl - 1] == '/') sl--;
            stripped[sl] = '\0';
            uint32_t ex = 0;
            hdr->resp_status = (resolve_path_ex(stripped, 0, &ex, 0) == 0) ? -EEXIST : -ENOENT;
            return;
        }
        rc = resolve_parent_and_base(p2, &np_ino, nbase, sizeof(nbase));
        if (rc != 0) { hdr->resp_status = rc; return; }
        rc = ext4_dac_check_ino(g_req_uid, g_req_gid, np_ino, 3U);
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint32_t existing = 0;
        if (dir_lookup_one(np_ino, nbase, strlen(nbase), &existing) == 0) { hdr->resp_status = -EEXIST; return; }
        uint8_t ftype = mode_to_ext2_ft(omode);
        rc = dir_add_entry(np_ino, old_ino, nbase, ftype);
        if (rc != 0) { hdr->resp_status = rc; return; }
        locate_inode(old_ino, &oib, &oio);
        uint8_t *oip = blk_get_meta_rw(oib);
        put16(oip + oio, 0x1A, get16(oip + oio, 0x1A) + 1);
        inode_update_csum(old_ino, oip + oio);
        if (mark_tx_dirty() != 0) hdr->resp_status = -EIO;
        break;
    }
    case OP_CHMOD: {
        uint32_t ino = hdr->ino;
        if (ino == 0) {
            int follow = (hdr->flags & 1U) ? 0 : 1;
            int rc = resolve_path_ex(p1, follow, &ino, 0);
            if (rc != 0) { hdr->resp_status = rc; return; }
        }
        uint64_t ib = 0; size_t io = 0;
        int rc = locate_inode(ino, &ib, &io);
        if (rc != 0) { hdr->resp_status = rc; return; }
        const uint8_t *ip_ro = blk_get_ro(ib);
        if (!ip_ro) { hdr->resp_status = -EIO; return; }
        if ((hdr->flags & 1U) && (get16(ip_ro + io, 0) & EXT2_S_IFMT) == EXT2_S_IFLNK) {
            hdr->resp_status = -EOPNOTSUPP;
            return;
        }
        if (g_req_uid != 0U && g_req_uid != inode_get_uid(ip_ro + io)) {
            hdr->resp_status = -EPERM;
            return;
        }
        uint8_t *ip = blk_get_meta_rw(ib);
        if (!ip) { hdr->resp_status = -EIO; return; }
        uint16_t old_m = get16(ip + io, 0);
        uint16_t req_m = (uint16_t)hdr->mode & 0x0fffU;
        if (g_req_uid != 0U && !ext4_has_gid(inode_get_gid(ip + io))) {
            req_m &= (uint16_t)~02000U;
        }
        put16(ip + io, 0, (old_m & EXT2_S_IFMT) | req_m);
        put32(ip + io, 0x0C, ++G.now_ts);
        inode_update_csum(ino, ip + io);
        if (mark_tx_dirty() != 0) hdr->resp_status = -EIO;
        break;
    }
    case OP_UTIME: {
        uint32_t ino = hdr->ino;
        if (ino == 0) {
            int follow = (hdr->flags & 1U) ? 0 : 1;
            int rc = resolve_path_ex(p1, follow, &ino, 0);
            if (rc != 0) { hdr->resp_status = rc; return; }
        }
        uint64_t ib = 0; size_t io = 0;
        int rc = locate_inode(ino, &ib, &io);
        if (rc != 0) { hdr->resp_status = rc; return; }
        const uint8_t *ip_ro = blk_get_ro(ib);
        if (!ip_ro) { hdr->resp_status = -EIO; return; }
        if ((hdr->flags & 6U) == 0U) {
            hdr->resp_ino = ino;
            break;
        }
        if (g_req_uid != 0U && g_req_uid != inode_get_uid(ip_ro + io)) {
            if ((hdr->flags & 8U) == 0U) {
                hdr->resp_status = -EPERM;
                return;
            }
            if (!ext4_dac_check(g_req_uid, g_req_gid, ip_ro + io, 2U)) {
                hdr->resp_status = -EACCES;
                return;
            }
        }
        uint8_t *ip = blk_get_meta_rw(ib);
        if (!ip) { hdr->resp_status = -EIO; return; }
        uint8_t *inop = ip + io;
        uint16_t eis = (G.inode_size >= 256U) ? get16(inop, 0x80) : 0U;
        if (hdr->flags & 2U) {
            ext4_encode_ts(inop, 0x08, 0x8C, (G.inode_size >= 256U && (0x80U + eis) >= 0x90U),
                           (int64_t)hdr->offset, hdr->mode);
        }
        if (hdr->flags & 4U) {
            ext4_encode_ts(inop, 0x10, 0x88, (G.inode_size >= 256U && (0x80U + eis) >= 0x8CU),
                           (int64_t)hdr->length, (uint32_t)(hdr->cache_bytes & 0xffffffffULL));
        }
        int64_t c_sec = (int64_t)hdr->cache_hits;
        uint32_t c_ns = (uint32_t)(hdr->cache_bytes >> 32);
        ext4_encode_ts(inop, 0x0C, 0x84, (G.inode_size >= 256U && (0x80U + eis) >= 0x88U), c_sec, c_ns);
        if (c_sec > 0) G.now_ts = (uint32_t)c_sec;
        hdr->resp_ino = ino;
        inode_update_csum(ino, inop);
        if (mark_tx_dirty() != 0) hdr->resp_status = -EIO;
        break;
    }
    case OP_CHOWN: {
        uint32_t ino = hdr->ino;
        if (ino == 0) {
            int follow = (hdr->flags & 1U) ? 0 : 1;
            int rc = resolve_path_ex(p1, follow, &ino, 0);
            if (rc != 0) { hdr->resp_status = rc; return; }
        }
        uint64_t ib = 0; size_t io = 0;
        int rc = locate_inode(ino, &ib, &io);
        if (rc != 0) { hdr->resp_status = rc; return; }
        const uint8_t *ip_ro = blk_get_ro(ib);
        if (!ip_ro) { hdr->resp_status = -EIO; return; }
        uint32_t cur_uid = inode_get_uid(ip_ro + io);
        uint32_t cur_gid = inode_get_gid(ip_ro + io);
        uint32_t new_uid = (uint32_t)(hdr->offset & 0xffffffffULL);
        uint32_t new_gid = (uint32_t)((hdr->offset >> 32) & 0xffffffffULL);
        if ((new_uid != 0xffffffffU && new_uid >= 65536U) ||
            (new_gid != 0xffffffffU && new_gid >= 65536U)) {
            hdr->resp_status = -EINVAL;
            return;
        }
        if (g_req_uid != 0U) {
            if (g_req_uid != cur_uid) { hdr->resp_status = -EPERM; return; }
            if (new_uid != 0xffffffffU && new_uid != cur_uid) { hdr->resp_status = -EPERM; return; }
            if (new_gid != 0xffffffffU && new_gid != cur_gid && !ext4_has_gid(new_gid)) { hdr->resp_status = -EPERM; return; }
        }
        uint8_t *ip = blk_get_meta_rw(ib);
        if (!ip) { hdr->resp_status = -EIO; return; }
        if (new_uid != 0xffffffffU) inode_set_uid(ip + io, new_uid);
        if (new_gid != 0xffffffffU) inode_set_gid(ip + io, new_gid);
        if (new_uid != 0xffffffffU || new_gid != 0xffffffffU) {
            ext4_strip_reg_priv_bits_inop(ip + io);
        }
        put32(ip + io, 0x0C, ++G.now_ts);
        inode_update_csum(ino, ip + io);
        if (mark_tx_dirty() != 0) hdr->resp_status = -EIO;
        break;
    }
    case OP_SYMLINK: {
        if (l2 > 4095) { hdr->resp_status = -ENAMETOOLONG; return; }
        if (p1[0] != '\0' && p1[strlen(p1) - 1] == '/') {
            char stripped[LEXFS_PATH_MAX];
            size_t sl = strlen(p1);
            if (sl >= sizeof(stripped)) sl = sizeof(stripped) - 1;
            memcpy(stripped, p1, sl);
            while (sl > 1 && stripped[sl - 1] == '/') sl--;
            stripped[sl] = '\0';
            uint32_t ex = 0;
            hdr->resp_status = (resolve_path_ex(stripped, 0, &ex, 0) == 0) ? -EEXIST : -ENOENT;
            return;
        }
        uint32_t p_ino = 0; char base[256];
        int rc = resolve_parent_and_base(p1, &p_ino, base, sizeof(base));
        if (rc != 0) { hdr->resp_status = rc; return; }
        rc = ext4_dac_check_ino(g_req_uid, g_req_gid, p_ino, 3U);
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint32_t existing = 0;
        if (dir_lookup_one(p_ino, base, strlen(base), &existing) == 0) {
            hdr->resp_status = -EEXIST; return;
        }
        uint16_t sym_mode = EXT2_S_IFLNK | 0777U;
        uint32_t sym_gid = g_req_gid;
        ext4_apply_parent_sgid(p_ino, &sym_mode, &sym_gid);
        uint32_t nino = alloc_inode(0);
        if (!nino) { hdr->resp_status = -ENOSPC; return; }
        uint64_t ib = 0; size_t io = 0;
        locate_inode(nino, &ib, &io);
        uint8_t *ip = blk_get_meta_rw(ib);
        uint8_t *inop = ip + io;
        init_new_inode(inop, sym_mode, 1, 1);
        inode_set_gid(inop, sym_gid);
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
        if (rc != 0) { free_inode_xattr_block(inop); free_all_inode_blocks(nino, inop); free_inode(nino, 0); hdr->resp_status = rc; return; }
        if (mark_tx_dirty() != 0) hdr->resp_status = -EIO;
        break;
    }
    case OP_MKNOD: {
        if (p1[0] == '\0') { hdr->resp_status = -ENOENT; return; }
        size_t plen = strlen(p1);
        if (p1[plen - 1] == '/') {
            char stripped[LEXFS_PATH_MAX];
            size_t sl = plen;
            if (sl >= sizeof(stripped)) sl = sizeof(stripped) - 1;
            memcpy(stripped, p1, sl);
            while (sl > 1 && stripped[sl - 1] == '/') sl--;
            stripped[sl] = '\0';
            uint32_t ex = 0;
            hdr->resp_status = (resolve_path_ex(stripped, 0, &ex, 0) == 0) ? -EEXIST : -ENOENT;
            return;
        }
        uint16_t ftype = (uint16_t)(hdr->mode & EXT2_S_IFMT);
        if (ftype == 0U) ftype = EXT2_S_IFREG;
        if (ftype != EXT2_S_IFREG && ftype != EXT2_S_IFIFO &&
            ftype != EXT2_S_IFCHR && ftype != EXT2_S_IFBLK && ftype != EXT2_S_IFSOCK) {
            hdr->resp_status = -EINVAL;
            return;
        }
        uint32_t p_ino = 0; char base[256];
        int rc = resolve_parent_and_base(p1, &p_ino, base, sizeof(base));
        if (rc != 0) { hdr->resp_status = rc; return; }
        size_t blen = strlen(base);
        if (blen == 0 || (blen == 1 && base[0] == '.') || (blen == 2 && base[0] == '.' && base[1] == '.')) {
            hdr->resp_status = -EEXIST; return;
        }
        rc = ext4_dac_check_ino(g_req_uid, g_req_gid, p_ino, 3U);
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint32_t existing = 0;
        if (dir_lookup_one(p_ino, base, blen, &existing) == 0) {
            hdr->resp_status = -EEXIST; return;
        }
        uint16_t nmode = ftype | ((uint16_t)hdr->mode & 0x0fffU);
        uint32_t ngid = g_req_gid;
        ext4_apply_parent_sgid(p_ino, &nmode, &ngid);
        uint32_t nino = alloc_inode(0);
        if (!nino) { hdr->resp_status = -ENOSPC; return; }
        uint64_t ib = 0; size_t io = 0;
        locate_inode(nino, &ib, &io);
        uint8_t *ip = blk_get_meta_rw(ib);
        if (!ip) { free_inode(nino, 0); hdr->resp_status = -EIO; return; }
        uint8_t *inop = ip + io;
        init_new_inode(inop, nmode, 1, 1);
        inode_set_gid(inop, ngid);
        if (ftype == EXT2_S_IFCHR || ftype == EXT2_S_IFBLK) {
            uint64_t rdev = hdr->offset;
            uint32_t maj = (uint32_t)((rdev >> 8) & 0xfffULL) | ((uint32_t)(rdev >> 32) & ~0xfffU);
            uint32_t min = (uint32_t)(rdev & 0xffULL) | ((uint32_t)(rdev >> 12) & ~0xffU);
            if (maj < 256U && min < 256U) {
                put32(inop, 0x28, (maj << 8) | min);
            } else {
                put32(inop, 0x28 + 4, (min & 0xffU) | (maj << 8) | ((min & ~0xffU) << 12));
            }
        }
        inode_update_csum(nino, inop);
        rc = dir_add_entry(p_ino, nino, base, mode_to_ext2_ft(nmode));
        if (rc != 0) {
            free_inode(nino, 0);
            hdr->resp_status = rc;
            return;
        }
        hdr->resp_ino = nino;
        hdr->resp_mode = nmode;
        hdr->resp_size = 0;
        hdr->resp_nlink = 1;
        hdr->resp_next_cursor = ((uint64_t)ngid << 32) | (uint64_t)g_req_uid;
        if (mark_tx_dirty() != 0) hdr->resp_status = -EIO;
        break;
    }
    case OP_MKNOD_SOCK: {
        if (p1[0] == '\0') { hdr->resp_status = -EINVAL; return; }
        uint32_t p_ino = 0; char base[256];
        int rc = resolve_parent_and_base(p1, &p_ino, base, sizeof(base));
        if (rc != 0) { hdr->resp_status = rc; return; }
        size_t blen = strlen(base);
        if (blen == 0 || (blen == 1 && base[0] == '.') || (blen == 2 && base[0] == '.' && base[1] == '.')) {
            hdr->resp_status = -EEXIST; return;
        }
        rc = ext4_dac_check_ino(g_req_uid, g_req_gid, p_ino, 3U);
        if (rc != 0) { hdr->resp_status = rc; return; }
        uint32_t existing = 0;
        if (dir_lookup_one(p_ino, base, blen, &existing) == 0) {
            hdr->resp_status = -EEXIST; return;
        }
        uint16_t smode = EXT2_S_IFSOCK | ((uint16_t)hdr->mode & 0x0fffU);
        uint32_t sgid = g_req_gid;
        ext4_apply_parent_sgid(p_ino, &smode, &sgid);
        uint32_t nino = alloc_inode(0);
        if (!nino) { hdr->resp_status = -ENOSPC; return; }
        uint64_t ib = 0; size_t io = 0;
        locate_inode(nino, &ib, &io);
        uint8_t *ip = blk_get_meta_rw(ib);
        if (!ip) { free_inode(nino, 0); hdr->resp_status = -EIO; return; }
        uint8_t *inop = ip + io;
        init_new_inode(inop, smode, 1, 1);
        inode_set_gid(inop, sgid);
        inode_update_csum(nino, inop);
        rc = dir_add_entry(p_ino, nino, base, EXT2_FT_SOCK);
        if (rc != 0) {
            free_inode(nino, 0);
            hdr->resp_status = rc;
            return;
        }
        hdr->resp_ino = nino;
        hdr->resp_mode = smode;
        hdr->resp_size = 0;
        hdr->resp_nlink = 1;
        hdr->resp_next_cursor = ((uint64_t)sgid << 32) | (uint64_t)g_req_uid;
        if (mark_tx_dirty() != 0) hdr->resp_status = -EIO;
        break;
    }
    case OP_READLINK: {
        uint32_t ino = 0;
        int rc = resolve_path_ex(p1, 0, &ino, 0);
        if (rc != 0) {
            hdr->resp_status = rc;
            if (g_resolve_world_x) hdr->resp_nlink = 0x80000000U;
            return;
        }
        static char tgt[LEXFS_PATH_MAX]; size_t tlen = 0;
        rc = read_symlink_target(ino, tgt, sizeof(tgt), &tlen);
        if (rc != 0) {
            hdr->resp_status = rc;
            if (g_resolve_world_x) hdr->resp_nlink = 0x80000000U;
            return;
        }
        memcpy(data_buf, tgt, tlen);
        hdr->resp_data_len = (uint32_t)tlen;
        if (g_resolve_world_x) hdr->resp_nlink = 0x80000000U;
        break;
    }
    case OP_SYNC:
        if (sync_ino(hdr->ino, (hdr->flags & 1U) != 0) != 0) {
            hdr->resp_status = -EIO;
        } else {
            if (fs_all_durable()) hdr->resp_nlink = 1U;
            if (G.valid_slots > (G.num_slots / 2U)) maybe_reclaim_cache(1);
        }
        break;
    case OP_SHRINK_CACHE: {
        uint32_t max_r = (hdr->length > 0ULL)
            ? (uint32_t)(hdr->length / 4096ULL)
            : (G.valid_slots / 2U);
        uint32_t reclaimed = shrink_clean_cache_pages(max_r);
        hdr->resp_data_len = 0U;
        hdr->resp_size = (uint64_t)reclaimed * 4096ULL;
        hdr->resp_status = 0;
        break;
    }
    case OP_SHUTDOWN:
        orphan_finalize_all();
        if (sync_tx(1) != 0) hdr->resp_status = -EIO;
        break;
    case OP_GET_CACHE_PAGES: {
        uint64_t iblk = 0; size_t ioff = 0;
        int rc = locate_inode(hdr->ino, &iblk, &ioff);
        if (rc != 0) { hdr->resp_status = rc; return; }
        const uint8_t *ip = blk_get_ro(iblk);
        if (!ip) { hdr->resp_status = -EIO; return; }
        uint8_t ino_snap[256];
        size_t icopy = G.inode_size <= sizeof(ino_snap) ? (size_t)G.inode_size : sizeof(ino_snap);
        memcpy(ino_snap, ip + ioff, icopy);
        const uint8_t *inop = ino_snap;
        if ((get16(inop, 0) & EXT2_S_IFMT) == EXT2_S_IFDIR) { hdr->resp_status = -EISDIR; return; }
        uint64_t fsz = inode_get_size(inop);
        hdr->resp_ino = hdr->ino;
        hdr->resp_mode = (uint32_t)get16(inop, 0);
        hdr->resp_size = fsz;
        hdr->resp_nlink = (uint32_t)get16(inop, 0x1A);
        hdr->resp_next_cursor = ((uint64_t)inode_get_gid(inop) << 32) | (uint64_t)inode_get_uid(inop);
        uint32_t npages = (uint32_t)(hdr->length / 4096ULL);
        if (npages > 4096U) npages = 4096U;
        uint64_t pin_cap = (uint64_t)G.num_slots / 2ULL;
        if (npages >= 2U && hdr->offset < fsz && G.pinned_ro_pages < pin_cap) {
            uint64_t read_len = (uint64_t)npages * 4096ULL;
            uint64_t rem = fsz - hdr->offset;
            if (fsz <= 8ULL * 1024ULL * 1024ULL && read_len < 1024ULL * 1024ULL) {
                uint64_t first_pblk = inode_get_block(inop, (uint32_t)(hdr->offset / 4096ULL));
                if (first_pblk && cache_lookup_slot(first_pblk) < 0) {
                    read_len = 1024ULL * 1024ULL;
                }
            }
            if (read_len > rem) read_len = rem;
            if (((hdr->offset + read_len - 1ULL) / 4096ULL) > (hdr->offset / 4096ULL)) {
                uint64_t pin_budget = pin_cap - G.pinned_ro_pages;
                uint32_t want_pgs = (uint32_t)((read_len + 4095ULL) / 4096ULL);
                uint32_t max_m = pin_budget > (uint64_t)want_pgs ? want_pgs : (uint32_t)pin_budget;
                cache_prefetch_range(inop, hdr->offset, read_len, max_m);
            }
        }
        uint64_t *out_vas = (uint64_t *)data_buf;
        uint32_t g_span_base = 0U, g_span_end = 0U;
        uint64_t g_span_pblk = 0ULL;
        for (uint32_t i = 0; i < npages; i++) {
            uint64_t foff = hdr->offset + (uint64_t)i * 4096ULL;
            if (foff >= fsz) {
                out_vas[i] = 0ULL;
                continue;
            }
            uint32_t lblk = (uint32_t)(foff / 4096ULL);
            if (lblk < g_span_base || lblk >= g_span_end) {
                uint32_t run = 1U;
                g_span_pblk = inode_get_block_span(inop, lblk, &run);
                g_span_base = lblk;
                g_span_end  = lblk + (run > 0U ? run : 1U);
            }
            uint64_t pblk = g_span_pblk ? (g_span_pblk + (uint64_t)(lblk - g_span_base)) : 0ULL;
            if (!pblk) {
                out_vas[i] = 0ULL;
                continue;
            }
            int32_t existing = cache_lookup_slot(pblk);
            if (existing >= 0) {
                struct cache_slot_meta *m = &G.cache_meta[existing];
                if (m->pin_count == 0) {
                    if (G.pinned_ro_pages >= pin_cap) { hdr->resp_status = -ENOMEM; return; }
                    G.pinned_ro_pages++;
                }
                m->pin_count++;
                m->ref_bit = 1;
                G.cache_hits++;
                out_vas[i] = (uint64_t)(uintptr_t)slot_ptr((uint32_t)existing);
            } else {
                if (G.pinned_ro_pages >= pin_cap) { hdr->resp_status = -ENOMEM; return; }
                uint8_t *slot_va = blk_get_ro_pin(pblk);
                if (!slot_va) { hdr->resp_status = -ENOMEM; return; }
                out_vas[i] = (uint64_t)(uintptr_t)slot_va;
            }
        }
        hdr->resp_data_len = npages * 8U;
        break;
    }
    case OP_FLOCK: {
        uint32_t pid = hdr->pad0;
        uint16_t fd  = (uint16_t)hdr->cache_hits;
        uint32_t op  = hdr->flags;
        int rc = flock_apply(hdr->ino, pid, fd, op);
        if (rc == 0 && (op & (LOCK_UN_FL | LOCK_SH_FL))) {
            wake_eligible_waiters(hdr->ino);
        } else if (rc == -EAGAIN && !(op & LOCK_NB_FL) && !(op & LOCK_UN_FL)) {
            int wrc = enqueue_lock_waiter(1, hdr->ino, pid, fd, op & 3U, 0ULL, 0ULL, hdr->cache_bytes);
            rc = (wrc == 0) ? LEXFS_STATUS_LOCK_PENDING : wrc;
        }
        hdr->resp_status = rc;
        break;
    }
    case OP_FCNTL_LK: {
        uint32_t cmd = hdr->flags;
        uint16_t l_type = (uint16_t)(hdr->mode & 0xffffU);
        uint16_t l_whence = (uint16_t)(hdr->mode >> 16);
        uint32_t pid = hdr->pad0;
        uint64_t start = 0, end = 0;
        int rc = fcntl_compute_range(hdr->ino, l_whence, (int64_t)hdr->offset, (int64_t)hdr->length, hdr->cache_misses, &start, &end);
        if (rc != 0) { hdr->resp_status = rc; break; }
        if (cmd == F_GETLK_CMD) {
            if (l_type != F_RDLCK_TP && l_type != F_WRLCK_TP) { hdr->resp_status = -EINVAL; break; }
            struct fcntl_lock_entry *c = fcntl_find_conflict(hdr->ino, pid, (uint8_t)l_type, start, end);
            if (c) {
                hdr->resp_mode = c->type;
                hdr->resp_ino  = c->pid;
                hdr->resp_size = c->start;
                hdr->resp_next_cursor = (c->end == UINT64_MAX) ? 0ULL : (c->end - c->start + 1ULL);
            } else {
                hdr->resp_mode = F_UNLCK_TP;
                hdr->resp_ino  = 0;
                hdr->resp_size = 0;
                hdr->resp_next_cursor = 0;
            }
            hdr->resp_status = 0;
        } else if (cmd == F_SETLK_CMD || cmd == F_SETLKW_CMD) {
            if (l_type != F_RDLCK_TP && l_type != F_WRLCK_TP && l_type != F_UNLCK_TP) {
                hdr->resp_status = -EINVAL;
                break;
            }
            rc = fcntl_apply_range(hdr->ino, pid, (uint8_t)l_type, start, end);
            if (rc == 0 && (l_type == F_UNLCK_TP || l_type == F_RDLCK_TP)) {
                wake_eligible_waiters(hdr->ino);
            } else if (rc == -EAGAIN && cmd == F_SETLKW_CMD) {
                int wrc = enqueue_lock_waiter(0, hdr->ino, pid, (uint16_t)hdr->cache_hits, l_type, start, end, hdr->cache_bytes);
                rc = (wrc == 0) ? LEXFS_STATUS_LOCK_PENDING : wrc;
            }
            hdr->resp_status = rc;
        } else {
            hdr->resp_status = -EINVAL;
        }
        break;
    }
    case OP_CLOSE_INODE: {
        lock_handle_close_inode(hdr->ino, hdr->pad0, (uint16_t)hdr->cache_hits, hdr->flags, (uint32_t)hdr->cache_misses);
        if ((hdr->flags & 2U) != 0U) {
            orphan_finalize_one(hdr->ino);
        }
        hdr->resp_status = 0;
        break;
    }
    case OP_FS_PROC_EXIT: {
        lock_handle_proc_exit(hdr->pad0 ? hdr->pad0 : hdr->ino);
        hdr->resp_status = 0;
        break;
    }
    case OP_FS_CANCEL_WAIT: {
        lock_handle_cancel_wait(hdr->cache_bytes);
        hdr->resp_status = 0;
        break;
    }
    case OP_GETXATTR: {
        uint32_t ino = hdr->ino;
        if (ino == 0) {
            int rc = resolve_path_ex(p1, (hdr->flags & 0x100U) == 0U, &ino, 0);
            if (rc != 0) { hdr->resp_status = rc; return; }
        }
        int prc = ext4_xattr_perm(g_req_uid, g_req_gid, ino, p2, 0);
        if (prc != 0) { hdr->resp_status = prc; return; }
        uint32_t dlen = 0;
        int64_t r = xattr_op_get(ino, p2, data_buf, hdr->length, &dlen);
        hdr->resp_status = r;
        hdr->resp_data_len = dlen;
        break;
    }
    case OP_SETXATTR: {
        uint32_t ino = hdr->ino;
        if (ino == 0) {
            int rc = resolve_path_ex(p1, (hdr->flags & 0x100U) == 0U, &ino, 0);
            if (rc != 0) { hdr->resp_status = rc; return; }
        }
        int prc = ext4_xattr_perm(g_req_uid, g_req_gid, ino, p2, 1);
        if (prc != 0) { hdr->resp_status = prc; return; }
        int rc = xattr_op_set(ino, p2, data_buf, (uint32_t)hdr->length, hdr->flags & 3U);
        hdr->resp_status = rc;
        break;
    }
    case OP_LISTXATTR: {
        uint32_t ino = hdr->ino;
        if (ino == 0) {
            int rc = resolve_path_ex(p1, (hdr->flags & 0x100U) == 0U, &ino, 0);
            if (rc != 0) { hdr->resp_status = rc; return; }
        }
        int prc = ext4_xattr_perm(g_req_uid, g_req_gid, ino, NULL, 0);
        if (prc != 0) { hdr->resp_status = prc; return; }
        uint32_t dlen = 0;
        int64_t r = xattr_op_list(ino, data_buf, hdr->length, &dlen);
        hdr->resp_status = r;
        hdr->resp_data_len = dlen;
        break;
    }
    case OP_REMOVEXATTR: {
        uint32_t ino = hdr->ino;
        if (ino == 0) {
            int rc = resolve_path_ex(p1, (hdr->flags & 0x100U) == 0U, &ino, 0);
            if (rc != 0) { hdr->resp_status = rc; return; }
        }
        int prc = ext4_xattr_perm(g_req_uid, g_req_gid, ino, p2, 1);
        if (prc != 0) { hdr->resp_status = prc; return; }
        int rc = xattr_op_remove(ino, p2);
        hdr->resp_status = rc;
        break;
    }
    default:
        hdr->resp_status = -ENOSYS;
        break;
    }
}

static void handle_request(
    struct lexfs_shm_hdr *hdr, const uint8_t *path1_page, const uint8_t *path2_page,
    uint8_t *data_buf, const uint8_t *bulk_wr_buf, uint8_t *bulk_rd_buf
) {
    if (G.dev_stale) {
        hdr->resp_status = -ESTALE;
        hdr->resp_data_len = 0;
        hdr->pinned_ro_pages = G.pinned_ro_pages;
        return;
    }
    handle_request_inner(hdr, path1_page, path2_page, data_buf, bulk_wr_buf, bulk_rd_buf);
    if (G.dev_stale) hdr->resp_status = -ESTALE;
    else maybe_reclaim_cache(0);
    hdr->cache_bytes = (uint64_t)G.valid_slots * 4096ULL;
    hdr->cache_hits = G.cache_hits;
    hdr->cache_misses = G.cache_misses;
    hdr->pinned_ro_pages = G.pinned_ro_pages;
}

static int lx_hex_nibble(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

/* Returns 1 valid, 0 absent, -1 malformed. */
static int read_root_identity(int *part_out, uint8_t guid_out[16]) {
    int fd = open("/etc/usb_root_id", O_RDONLY);
    if (fd < 0) return (errno == ENOENT) ? 0 : -1;
    char buf[256];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    int gotPart = 0, gotGuid = 0, part = 0;
    char *p = buf;
    while (*p) {
        while (*p == ' ' || *p == '\t' || *p == '\r' || *p == '\n') p++;
        if (!*p) break;
        if (strncmp(p, "part=", 5) == 0) {
            p += 5;
            if (*p < '0' || *p > '9') return -1;
            part = 0;
            int digits = 0;
            while (*p >= '0' && *p <= '9') {
                part = part * 10 + (*p - '0');
                if (++digits > 4) return -1;
                p++;
            }
            if (part < 1 || part > 128) return -1;
            gotPart = 1;
        } else if (strncmp(p, "guid=", 5) == 0) {
            p += 5;
            for (int i = 0; i < 16; i++) {
                int hi = lx_hex_nibble(p[0]);
                int lo = lx_hex_nibble(p[1]);
                if (hi < 0 || lo < 0) return -1;
                guid_out[i] = (uint8_t)((hi << 4) | lo);
                p += 2;
            }
            if (*p != '\0' && *p != '\r' && *p != '\n' && *p != ' ' && *p != '\t') return -1;
            gotGuid = 1;
        } else {
            return -1;
        }
        while (*p && *p != '\n') p++;
    }
    if (!gotPart || !gotGuid) return -1;
    *part_out = part;
    return 1;
}

static uint32_t lx_crc32_update(uint32_t crc, const uint8_t *buf, size_t len) {
    for (size_t i = 0; i < len; i++) {
        crc ^= (uint32_t)buf[i];
        for (int b = 0; b < 8; b++) {
            crc = (crc & 1U) ? ((crc >> 1) ^ 0xEDB88320U) : (crc >> 1);
        }
    }
    return crc;
}

/* Validate GPT header/entry CRC and locate the exact partition.  Returns 1 on
 * success, 0 when no GPT is present (legacy raw-filesystem allow only when
 * require_guid==0), and -1 on malformed/ambiguous/mismatched identity. */
static int locate_gpt_partition(uint32_t sec_sz, uint64_t dev_bytes, int want_part,
                                const uint8_t *want_guid, int require_guid,
                                uint64_t *lba_out, uint64_t *sectors_out) {
    if (sec_sz < 512U || sec_sz > 4096U) return -1;
    uint8_t sec[4096];
    memset(sec, 0, sizeof(sec));
    if (raw_pread((uint64_t)sec_sz, sec, sec_sz) != 0) return -1;
    if (memcmp(sec, "EFI PART", 8) != 0) {
        return require_guid ? -1 : 0;
    }
    if (require_guid && want_part <= 0) return -1;
    uint32_t hsz = get32(sec, 12);
    if (hsz < 92U || hsz > 512U || hsz > sec_sz) return -1;
    if (get32(sec, 8) != 0x00010000U) return -1;
    if (get64(sec, 24) != 1ULL) return -1;
    uint32_t hdrCrc = get32(sec, 16);
    uint8_t hdr[512];
    memcpy(hdr, sec, hsz);
    hdr[16] = hdr[17] = hdr[18] = hdr[19] = 0;
    uint32_t calc = lx_crc32_update(0xffffffffU, hdr, hsz) ^ 0xffffffffU;
    if (calc != hdrCrc) return -1;
    uint64_t firstUsable = get64(sec, 40);
    uint64_t lastUsable  = get64(sec, 48);
    uint64_t entryLba    = get64(sec, 72);
    uint32_t numEntries  = get32(sec, 80);
    uint32_t entrySize   = get32(sec, 84);
    uint32_t entryCrc    = get32(sec, 88);
    if (firstUsable > lastUsable || entryLba == 0ULL || numEntries == 0U ||
        numEntries > 128U || entrySize < 128U || entrySize > 512U || (entrySize & 7U) != 0U) {
        return -1;
    }
    uint64_t entryBytes = (uint64_t)numEntries * (uint64_t)entrySize;
    if (entryLba > dev_bytes / (uint64_t)sec_sz) return -1;
    uint64_t entryStart = entryLba * (uint64_t)sec_sz;
    if (entryStart > dev_bytes || entryBytes > dev_bytes - entryStart) return -1;

    uint32_t crc = 0xffffffffU;
    uint64_t cached = ~0ULL;
    for (uint64_t off = 0; off < entryBytes;) {
        uint64_t lba = entryLba + off / (uint64_t)sec_sz;
        uint32_t soff = (uint32_t)(off % (uint64_t)sec_sz);
        if (lba != cached) {
            if (raw_pread(lba * (uint64_t)sec_sz, sec, sec_sz) != 0) return -1;
            cached = lba;
        }
        uint32_t take = (uint32_t)(entryBytes - off);
        if (take > (uint32_t)(sec_sz - soff)) take = (uint32_t)(sec_sz - soff);
        crc = lx_crc32_update(crc, sec + soff, take);
        off += take;
    }
    if ((crc ^ 0xffffffffU) != entryCrc) return -1;

    cached = ~0ULL;
    int matches = 0;
    uint64_t mFirst = 0, mLast = 0;
    uint8_t zeroGuid[16];
    memset(zeroGuid, 0, sizeof(zeroGuid));
    int legacyPart = require_guid ? want_part : 2;
    for (uint32_t i = 0U; i < numEntries; i++) {
        uint8_t ent[512];
        uint64_t off = (uint64_t)i * (uint64_t)entrySize;
        uint32_t copied = 0U;
        while (copied < entrySize) {
            uint64_t lba = entryLba + (off + copied) / (uint64_t)sec_sz;
            uint32_t soff = (uint32_t)((off + copied) % (uint64_t)sec_sz);
            if (lba != cached) {
                if (raw_pread(lba * (uint64_t)sec_sz, sec, sec_sz) != 0) return -1;
                cached = lba;
            }
            uint32_t take = entrySize - copied;
            if (take > (uint32_t)(sec_sz - soff)) take = (uint32_t)(sec_sz - soff);
            memcpy(ent + copied, sec + soff, take);
            copied += take;
        }
        int isTarget = ((int)(i + 1U) == legacyPart);
        if (require_guid) {
            int guidMatch = (memcmp(ent + 16, want_guid, 16) == 0);
            if (guidMatch && !isTarget) return -1;
            if (isTarget && guidMatch) {
                if (memcmp(ent, zeroGuid, 16) == 0) return -1;
                uint64_t firstLba = get64(ent, 32);
                uint64_t lastLba  = get64(ent, 40);
                if (firstLba < firstUsable || lastLba > lastUsable || lastLba < firstLba) return -1;
                mFirst = firstLba; mLast = lastLba; matches++;
            }
        } else if (isTarget) {
            if (memcmp(ent, zeroGuid, 16) == 0) return 0;
            uint64_t firstLba = get64(ent, 32);
            uint64_t lastLba  = get64(ent, 40);
            if (firstLba < firstUsable || lastLba > lastUsable || lastLba < firstLba) return -1;
            mFirst = firstLba; mLast = lastLba; matches = 1;
        }
    }
    if (require_guid) {
        if (matches != 1) return -1;
    } else if (matches != 1) {
        return 0;
    }
    *lba_out = mFirst;
    *sectors_out = mLast - mFirst + 1ULL;
    return 1;
}

static int mount_filesystem(const char *dev_path) {
    memset(&G, 0, sizeof(G));
    dcache_invalidate_all();
    init_crc32c();
    G.now_ts = 0x67000000U;
    G.use_blk_batch = 1;
    {
        const char *sb = getenv("LEXFSD_STRICT_BARRIER");
        G.strict_barrier = (strncmp(dev_path, "/dev/nvme", 9) == 0) || (sb && sb[0] == '1');
    }
    if (init_cache_arena(g_cache_mb_cfg) != 0) return -ENOMEM;
    G.dev_fd = open(dev_path, O_RDWR);
    if (G.dev_fd < 0) return -errno;

    uint64_t sz = 0;
    if (ioctl(G.dev_fd, BLKGETSIZE64, &sz) == 0 && sz > 0) {
        G.dev_bytes = sz;
    } else {
        struct stat st;
        if (fstat(G.dev_fd, &st) == 0 && st.st_size > 0) G.dev_bytes = (uint64_t)st.st_size;
    }

    uint32_t sec_sz = 512U;
    int io_ss = 0;
    if (ioctl(G.dev_fd, BLKSSZGET, &io_ss) == 0 && io_ss >= 512 && io_ss <= 4096) sec_sz = (uint32_t)io_ss;
    int id_part = 0;
    uint8_t id_guid[16];
    memset(id_guid, 0, sizeof(id_guid));
    int id_res = read_root_identity(&id_part, id_guid);
    if (id_res < 0) return -EINVAL;
    uint64_t part_lba = 0, part_sectors = 0;
    int gpt_res = locate_gpt_partition(sec_sz, G.dev_bytes, id_part, id_guid, id_res == 1, &part_lba, &part_sectors);
    if (id_res == 1) {
        if (gpt_res != 1) {
            printf("[lexfsd] FAIL: boot identity partition %d not found/unique/valid in GPT\n", id_part);
            return -EINVAL;
        }
        G.part_offset = part_lba * (uint64_t)sec_sz;
        printf("[lexfsd] detected GPT partition %d at LBA %llu\n", id_part, (unsigned long long)part_lba);
        fflush(stdout);
    } else if (gpt_res < 0) {
        return -EINVAL;
    } else if (gpt_res == 1) {
        uint8_t sb_probe[2048];
        if (raw_pread(part_lba * (uint64_t)sec_sz, sb_probe, 2048) == 0 &&
            get16(sb_probe + 1024, 0x38) == EXT2_SUPER_MAGIC) {
            G.part_offset = part_lba * (uint64_t)sec_sz;
            printf("[lexfsd] detected GPT partition 2 at LBA %llu\n", (unsigned long long)part_lba);
            fflush(stdout);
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

    G.f_compat = (rev >= 1) ? get32(sb, 0x5C) : 0U;
    G.f_incompat = (rev >= 1) ? get32(sb, 0x60) : 0U;
    G.f_ro_compat = (rev >= 1) ? get32(sb, 0x64) : 0U;

    G.is_64bit = (G.f_incompat & INCOMPAT_64BIT) != 0;
    G.total_blocks = get32(sb, 4);
    if (G.is_64bit) G.total_blocks |= ((uint64_t)get32(sb, 0x150) << 32);
    uint16_t raw_desc_size = get16(sb, 0xFE);
    G.desc_size = (G.is_64bit && raw_desc_size > 32U) ? raw_desc_size : 32U;

    if (G.blocks_per_group == 0 || G.inodes_per_group == 0 || G.total_inodes == 0 ||
        G.total_blocks <= G.first_data_block ||
        G.inode_size < 128U || G.inode_size > 4096U || (G.inode_size & (G.inode_size - 1U)) != 0 ||
        G.desc_size < 32U || G.desc_size > 4096U || (G.desc_size & (G.desc_size - 1U)) != 0) {
        return -EINVAL;
    }
    uint64_t span_blocks = G.total_blocks - G.first_data_block;
    uint64_t gc = ((span_blocks - 1ULL) / G.blocks_per_group) + 1ULL;
    if (gc == 0 || gc > 0x7fffffffULL) return -EINVAL;
    G.groups_count = (uint32_t)gc;
    if (gd_block_for(G.groups_count - 1U) >= G.total_blocks) return -EINVAL;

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

    /* Batch-warm group descriptors & bitmaps for up to 8 groups (1 I/O batch). */
    if (G.use_blk_batch && G.num_slots >= 512U && G.groups_count > 0U) {
        uint32_t ng = G.groups_count < 8U ? G.groups_count : 8U;
        uint64_t gblks[32];
        int32_t  gslots[32];
        struct blk_batch_req greqs[32];
        int gn = 0;
        for (uint32_t g = 0; g < ng && gn < 32; g++) {
            uint64_t gdb_no = gd_block_for(g);
            if (gdb_no < G.total_blocks && cache_lookup_slot(gdb_no) < 0) {
                int dup = 0;
                for (int j = 0; j < gn; j++) if (gblks[j] == gdb_no) { dup = 1; break; }
                if (!dup) {
                    int32_t s = alloc_cache_slot();
                    if (s >= 0) {
                        G.cache_meta[s].blk_no = UINT64_MAX;
                        G.cache_meta[s].valid = 1; G.cache_meta[s].dirty = 0;
                        G.cache_meta[s].is_meta = 1; G.cache_meta[s].ref_bit = 1;
                        G.cache_meta[s].pin_count = 1;
                        gblks[gn] = gdb_no; gslots[gn] = s;
                        greqs[gn].byte_off = G.part_offset + gdb_no * 4096ULL;
                        greqs[gn].buf_va = (uint64_t)(uintptr_t)slot_ptr((uint32_t)s);
                        greqs[gn].is_write = 0; greqs[gn].pad = 0;
                        gn++;
                    }
                }
            }
        }
        if (gn > 0) {
            int grc = blk_batch_submit(greqs, gn);
            for (int i = 0; i < gn; i++) {
                struct cache_slot_meta *m = &G.cache_meta[gslots[i]];
                if (m->pin_count > 0) m->pin_count--;
                if (grc == 0 && cache_lookup_slot(gblks[i]) < 0) {
                    m->blk_no = gblks[i]; G.valid_slots++; cache_hash_insert((uint32_t)gslots[i], gblks[i]);
                } else { m->valid = 0; m->blk_no = 0; }
            }
        }
        gn = 0;
        for (uint32_t g = 0; g < ng && gn < 30; g++) {
            const uint8_t *gdb = blk_get_ro(gd_block_for(g));
            if (!gdb) continue;
            const uint8_t *gd = gdb + gd_off_for(g);
            uint64_t bms[2];
            bms[0] = gd_get_blk_ptr(gd, 0x00, 0x20);
            bms[1] = gd_get_blk_ptr(gd, 0x04, 0x24);
            for (int k = 0; k < 2 && gn < 32; k++) {
                uint64_t b = bms[k];
                if (!b || b >= G.total_blocks || cache_lookup_slot(b) >= 0) continue;
                int dup = 0;
                for (int j = 0; j < gn; j++) if (gblks[j] == b) { dup = 1; break; }
                if (dup) continue;
                int32_t s = alloc_cache_slot();
                if (s < 0) break;
                G.cache_meta[s].blk_no = UINT64_MAX;
                G.cache_meta[s].valid = 1; G.cache_meta[s].dirty = 0;
                G.cache_meta[s].is_meta = 1; G.cache_meta[s].ref_bit = 1;
                G.cache_meta[s].pin_count = 1;
                gblks[gn] = b; gslots[gn] = s;
                greqs[gn].byte_off = G.part_offset + b * 4096ULL;
                greqs[gn].buf_va = (uint64_t)(uintptr_t)slot_ptr((uint32_t)s);
                greqs[gn].is_write = 0; greqs[gn].pad = 0;
                gn++;
            }
        }
        if (gn > 0) {
            int grc = blk_batch_submit(greqs, gn);
            for (int i = 0; i < gn; i++) {
                struct cache_slot_meta *m = &G.cache_meta[gslots[i]];
                if (m->pin_count > 0) m->pin_count--;
                if (grc == 0 && cache_lookup_slot(gblks[i]) < 0) {
                    m->blk_no = gblks[i]; G.valid_slots++; cache_hash_insert((uint32_t)gslots[i], gblks[i]);
                } else { m->valid = 0; m->blk_no = 0; }
            }
        }
    }

    printf("[lexfsd] mounted persistent %s filesystem at %s (blocks=%llu, inodes=%u, csum=%d, extents=%d, journal=%d)\n",
           G.is_ext4 ? "ext4" : "ext2", g_mount_point, (unsigned long long)G.total_blocks,
           G.total_inodes, G.has_csum, G.has_extents, G.has_journal);
    fflush(stdout);
    return 0;
}

static uint32_t request_cost(uint64_t ticks) {
    ticks >>= 10;
    return ticks > 0x7fffffffULL ? 0x7fffffffU : (uint32_t)ticks;
}

int main(int argc, char **argv) {
    const char *dev = NULL;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--cache-mb") == 0 && (i + 1) < argc) {
            int mb = atoi(argv[++i]);
            if (mb >= 1 && mb <= 256) g_cache_mb_cfg = (uint32_t)mb;
        } else if (strcmp(argv[i], "--mount") == 0 && (i + 1) < argc) {
            const char *mp = argv[++i];
            if (mp[0] == '/' && strlen(mp) < 220) g_mount_point = mp;
        } else if (argv[i][0] != '-') {
            dev = argv[i];
        }
    }
    if (!dev) {
        int probe = open("/dev/vda", O_RDWR);
        if (probe >= 0) {
            close(probe);
            dev = "/dev/vda";
        } else if (access("/etc/usb_root_id", R_OK) == 0) {
            /* USB-booted LexOS: lexinit starts xhci_drv, which mounts the
             * boot stick at /dev/sda via the generic Ring-3 Resource Manager
             * (LEXFS_MOUNT_F_RESMGR). Wait for it. */
            printf("[lexfsd] waiting for USB boot block device /dev/sda\n");
            fflush(stdout);
            for (int i = 0; i < 800; i++) {
                probe = open("/dev/sda", O_RDWR);
                if (probe >= 0) {
                    close(probe);
                    dev = "/dev/sda";
                    break;
                }
                usleep(10000);
            }
            if (!dev) {
                fprintf(stderr, "[lexfsd] USB boot device timed out; refusing internal disk fallback\n");
                return 1;
            }
        } else {
            dev = "/dev/nvme0n1";
        }
    }
    if (mount_filesystem(dev) != 0) {
        return 0; /* Blank/unformatted disk: exit cleanly so kernel clears starting=0 */
    }

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = sig_handler;
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);

    uint8_t *shm = mmap(NULL, LEXFS_SHM_V4_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    if (shm == MAP_FAILED) return 1;
    memset(shm, 0, LEXFS_SHM_V4_SIZE);

    uint8_t *path_arena = mmap(NULL, (size_t)LEXFS_CHAN_SLOTS * LEXFS_PATH_SLOT_SPAN, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *data_arena = mmap(NULL, (size_t)LEXFS_CHAN_SLOTS * LEXFS_DATA_SLOT_SPAN, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *bulk_wr    = mmap(NULL, (size_t)LEXFS_CHAN_SLOTS * LEXFS_BULK_MAX,       PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *bulk_rd    = mmap(NULL, (size_t)LEXFS_CHAN_SLOTS * LEXFS_BULK_MAX,       PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (path_arena == MAP_FAILED || data_arena == MAP_FAILED || bulk_wr == MAP_FAILED || bulk_rd == MAP_FAILED) {
        return 1;
    }
    memset(path_arena, 0, (size_t)LEXFS_CHAN_SLOTS * LEXFS_PATH_SLOT_SPAN);
    memset(data_arena, 0, (size_t)LEXFS_CHAN_SLOTS * LEXFS_DATA_SLOT_SPAN);

    struct lexfs_chan_ctrl *ctrl = (struct lexfs_chan_ctrl *)(shm + 640);
    ctrl->path_arena_va = (uint64_t)(uintptr_t)path_arena;
    ctrl->data_arena_va = (uint64_t)(uintptr_t)data_arena;
    ctrl->bulk_wr_va    = (uint64_t)(uintptr_t)bulk_wr;
    ctrl->bulk_rd_va    = (uint64_t)(uintptr_t)bulk_rd;
    g_chan_ctrl = ctrl;

    long handle = syscall(SYS_LEXELL_FS_MOUNT, g_mount_point, shm, 4L);
    if (handle < 0) return 1;

    struct lexfs_shm_hdr *hdr = (struct lexfs_shm_hdr *)shm;
    hdr->cache_bytes = (uint64_t)G.valid_slots * 4096ULL;
    hdr->cache_hits = G.cache_hits;
    hdr->cache_misses = G.cache_misses;
    hdr->pinned_ro_pages = G.pinned_ro_pages;

    /* Tells the kernel that the times are written, which it then believes. */
    uint32_t *cost = (uint32_t *)(shm + LEXFS_COST_OFF);
    uint32_t *unwritten = (uint32_t *)(shm + LEXFS_UNWRITTEN_OFF);
    ctrl->pad = LEXFS_SHM_VERSION_V5;

    long rc = syscall(SYS_LEXELL_FS_POLL, handle, 0L);
    while (!g_stop && rc > 0 && !G.dev_stale) {
        uint32_t head = *(volatile uint32_t *)&ctrl->req_head;
        int got_shutdown = 0;
        uint32_t sync_slots[32];
        int sync_cnt = 0;
        for (int pass = 0; pass < 2 && !got_shutdown && !G.dev_stale; pass++) {
            uint32_t tail = *(volatile uint32_t *)&ctrl->req_tail;
            __asm__ volatile("" ::: "memory");
            if (head == tail) break;
            while (head != tail) {
                uint32_t s = ctrl->req_ring[head & 31U];
                head++;
                if (s < LEXFS_CHAN_SLOTS) {
                    struct lexfs_shm_hdr *sh = slot_hdr(shm, s);
                    if (sh->op == OP_SYNC && sync_cnt < 32) {
                        sync_slots[sync_cnt++] = s;
                        continue;
                    }
                    if (sh->op == OP_SHUTDOWN) {
                        got_shutdown = 1;
                        if (sync_cnt > 0) {
                            int grp_rc = (sync_cnt == 1)
                                ? sync_ino(slot_hdr(shm, sync_slots[0])->ino, (slot_hdr(shm, sync_slots[0])->flags & 1U) != 0)
                                : sync_tx(0);
                            int all_clean = (grp_rc == 0 && fs_all_durable());
                            if (grp_rc == 0 && G.valid_slots > (G.num_slots / 2U)) maybe_reclaim_cache(1);
                            for (int si = 0; si < sync_cnt; si++) {
                                struct lexfs_shm_hdr *ssh = slot_hdr(shm, sync_slots[si]);
                                ssh->resp_status = (grp_rc != 0) ? -EIO : 0;
                                ssh->resp_data_len = 0;
                                ssh->resp_nlink = all_clean ? 1U : 0U;
                                ssh->cache_bytes = (uint64_t)G.valid_slots * 4096ULL;
                                ssh->cache_hits = G.cache_hits;
                                ssh->cache_misses = G.cache_misses;
                                ssh->pinned_ro_pages = G.pinned_ro_pages;
                                uint32_t rt = *(volatile uint32_t *)&ctrl->resp_tail;
                                ctrl->resp_ring[rt & 31U] = sync_slots[si];
                                __asm__ volatile("" ::: "memory");
                                *(volatile uint32_t *)&ctrl->resp_tail = rt + 1U;
                            }
                            sync_cnt = 0;
                        }
                    }
                    uint64_t began = __rdtsc();
                    G.cur_qos = (uint32_t)(sh->pinned_ro_pages & 3ULL);
                    handle_request(
                        sh,
                        path_arena + (size_t)s * LEXFS_PATH_SLOT_SPAN,
                        path_arena + (size_t)s * LEXFS_PATH_SLOT_SPAN + 4096U,
                        data_arena + (size_t)s * LEXFS_DATA_SLOT_SPAN,
                        bulk_wr    + (size_t)s * LEXFS_BULK_MAX,
                        bulk_rd    + (size_t)s * LEXFS_BULK_MAX
                    );
                    G.cur_qos = 0U;
                    cost[s] = request_cost(__rdtsc() - began);
                    hdr->cache_bytes     = sh->cache_bytes;
                    hdr->cache_hits      = sh->cache_hits;
                    hdr->cache_misses    = sh->cache_misses;
                    hdr->pinned_ro_pages = sh->pinned_ro_pages;
                    uint32_t rt = *(volatile uint32_t *)&ctrl->resp_tail;
                    ctrl->resp_ring[rt & 31U] = s;
                    __asm__ volatile("" ::: "memory");
                    *(volatile uint32_t *)&ctrl->resp_tail = rt + 1U;
                }
            }
            if (sync_cnt == 0) break;
        }
        if (sync_cnt > 0 && !G.dev_stale) {
            uint64_t began = __rdtsc();
            uint32_t grp_qos = QOS_BATCH_BG;
            for (int si = 0; si < sync_cnt; si++) {
                uint32_t sq = (uint32_t)(slot_hdr(shm, sync_slots[si])->pinned_ro_pages & 3ULL);
                if (sq < grp_qos) grp_qos = sq;
            }
            G.cur_qos = grp_qos;
            int grp_rc = (sync_cnt == 1)
                ? sync_ino(slot_hdr(shm, sync_slots[0])->ino, (slot_hdr(shm, sync_slots[0])->flags & 1U) != 0)
                : sync_tx(0);
            G.cur_qos = 0U;
            int all_clean = (grp_rc == 0 && fs_all_durable());
            if (grp_rc == 0 && G.valid_slots > (G.num_slots / 2U)) maybe_reclaim_cache(1);
            /* The write was one: its time on one of them, and the kernel divides it. */
            for (int si = 0; si < sync_cnt; si++) cost[sync_slots[si]] = 0;
            cost[sync_slots[0]] = request_cost(__rdtsc() - began);
            for (int si = 0; si < sync_cnt; si++) {
                struct lexfs_shm_hdr *ssh = slot_hdr(shm, sync_slots[si]);
                ssh->resp_status = (grp_rc != 0) ? -EIO : 0;
                ssh->resp_data_len = 0;
                ssh->resp_nlink = all_clean ? 1U : 0U;
                ssh->cache_bytes = (uint64_t)G.valid_slots * 4096ULL;
                ssh->cache_hits = G.cache_hits;
                ssh->cache_misses = G.cache_misses;
                ssh->pinned_ro_pages = G.pinned_ro_pages;
                uint32_t rt = *(volatile uint32_t *)&ctrl->resp_tail;
                ctrl->resp_ring[rt & 31U] = sync_slots[si];
                __asm__ volatile("" ::: "memory");
                *(volatile uint32_t *)&ctrl->resp_tail = rt + 1U;
            }
            hdr->cache_bytes     = (uint64_t)G.valid_slots * 4096ULL;
            hdr->cache_hits      = G.cache_hits;
            hdr->cache_misses    = G.cache_misses;
            hdr->pinned_ro_pages = G.pinned_ro_pages;
        }
        *unwritten = G.dirty_data_count;
        __asm__ volatile("" ::: "memory");
        *(volatile uint32_t *)&ctrl->req_head = head;
        if (got_shutdown || G.dev_stale) break;
        rc = syscall(SYS_LEXELL_FS_POLL, handle, 1L);
    }
    if (rc < 0 && errno == ESTALE) G.dev_stale = 1;

    if (G.dev_stale) {
        printf("[lexfsd] FAIL: backing block device detached or replaced (stale); unmounting\n");
        fflush(stdout);
        close(G.dev_fd);
        return 2;
    }
    int sync_rc = sync_tx(1);
    close(G.dev_fd);
    if (G.dev_stale || sync_rc != 0) {
        printf("[lexfsd] FAIL: final sync failed rc=%d stale=%d\n", sync_rc, G.dev_stale);
        fflush(stdout);
        return 1;
    }
    return 0;
}
