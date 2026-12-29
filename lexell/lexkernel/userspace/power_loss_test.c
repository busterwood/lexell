/* userspace/power_loss_test.c -- Hard Power-Loss Durability Gate workload
 *
 * Protocol:
 *   1. On startup, scans /mnt/rec_0001.dat .. /mnt/rec_0060.dat (contiguous).
 *      Verifies header magic, record id, exact size, and full CRC32 on every
 *      existing committed file. Prints "VERIFIED_CONTIG=<max_ok>" to stdout.
 *   2. Removes any leftover uncommitted /mnt/tmp_*.dat files.
 *   3. Loops k = max_ok + 1 .. TOTAL_RECORDS:
 *      - Writes un-flushed churn to /mnt/scratch_churn.dat (no fsync)
 *      - Writes /mnt/tmp_<k>.dat, fsync(tmp_fd), close(tmp_fd)
 *      - Renames /mnt/tmp_<k>.dat -> /mnt/rec_<k>.dat
 *      - Calls fsync(dir_fd) so the rename + metadata are JBD2-committed
 *      - Prints "COMMIT <k>\n" and flushes stdout (harness may SIGKILL QEMU!)
 *   4. On reaching TOTAL_RECORDS, prints "ALL_DONE <TOTAL_RECORDS>\n", syncs,
 *      and exits 0.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define TOTAL_RECORDS 60
#define REC_MAGIC     0x5057524CU /* "PWRL" */
#define MAX_PAYLOAD   24576

struct rec_hdr {
    uint32_t magic;
    uint32_t rec_id;
    uint32_t payload_len;
    uint32_t crc32;
};

static uint32_t g_crc_tab[256];

static void crc32_init(void) {
    for (uint32_t i = 0; i < 256; i++) {
        uint32_t c = i;
        for (int b = 0; b < 8; b++) {
            c = (c & 1U) ? (0xEDB88320U ^ (c >> 1)) : (c >> 1);
        }
        g_crc_tab[i] = c;
    }
}

static uint32_t crc32_calc(const void *data, size_t len) {
    const uint8_t *p = (const uint8_t *)data;
    uint32_t c = 0xFFFFFFFFU;
    for (size_t i = 0; i < len; i++) {
        c = g_crc_tab[(c ^ p[i]) & 0xFFU] ^ (c >> 8);
    }
    return c ^ 0xFFFFFFFFU;
}

static uint32_t record_payload_len(uint32_t id) {
    static const uint32_t sizes[4] = { 256U, 4096U, 12288U, 24576U };
    return sizes[id & 3U];
}

static void fill_pattern(uint8_t *buf, uint32_t len, uint32_t id) {
    uint32_t x = id * 2654435761U ^ 0xA5A55A5AU;
    for (uint32_t i = 0; i < len; i++) {
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        buf[i] = (uint8_t)(x & 0xFFU);
    }
}

static int write_all(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t done = 0;
    while (done < len) {
        ssize_t n = write(fd, p + done, len - done);
        if (n <= 0) {
            if (n < 0 && errno == EINTR) continue;
            return -1;
        }
        done += (size_t)n;
    }
    return 0;
}

static int read_all(int fd, void *buf, size_t len) {
    uint8_t *p = (uint8_t *)buf;
    size_t done = 0;
    while (done < len) {
        ssize_t n = read(fd, p + done, len - done);
        if (n <= 0) {
            if (n < 0 && errno == EINTR) continue;
            return -1;
        }
        done += (size_t)n;
    }
    return 0;
}

static uint8_t g_buf[MAX_PAYLOAD];
static uint8_t g_churn[8192];

static int verify_one(uint32_t id, int *out_exists) {
    char path[64];
    snprintf(path, sizeof(path), "/mnt/rec_%04u.dat", id);
    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        if (errno == ENOENT) {
            *out_exists = 0;
            return 0;
        }
        printf("[pwrloss] CORRUPT open %s errno=%d\n", path, errno);
        fflush(stdout);
        return -1;
    }
    *out_exists = 1;
    struct stat st;
    uint32_t want_len = record_payload_len(id);
    uint32_t want_total = (uint32_t)sizeof(struct rec_hdr) + want_len;
    if (fstat(fd, &st) != 0 || (uint32_t)st.st_size != want_total) {
        printf("[pwrloss] CORRUPT size %s got=%lld want=%u\n",
               path, (long long)st.st_size, want_total);
        fflush(stdout);
        close(fd);
        return -1;
    }
    struct rec_hdr hdr;
    if (read_all(fd, &hdr, sizeof(hdr)) != 0) {
        printf("[pwrloss] CORRUPT hdr %s\n", path);
        fflush(stdout);
        close(fd);
        return -1;
    }
    if (hdr.magic != REC_MAGIC || hdr.rec_id != id || hdr.payload_len != want_len) {
        printf("[pwrloss] CORRUPT fields %s magic=0x%x id=%u len=%u\n",
               path, hdr.magic, hdr.rec_id, hdr.payload_len);
        fflush(stdout);
        close(fd);
        return -1;
    }
    if (read_all(fd, g_buf, want_len) != 0) {
        printf("[pwrloss] CORRUPT payload_read %s\n", path);
        fflush(stdout);
        close(fd);
        return -1;
    }
    close(fd);
    uint32_t got_crc = crc32_calc(g_buf, want_len);
    if (got_crc != hdr.crc32) {
        printf("[pwrloss] CORRUPT crc %s got=0x%08x want=0x%08x\n",
               path, got_crc, hdr.crc32);
        fflush(stdout);
        return -1;
    }
    uint8_t expect_byte_0 = (uint8_t)((id * 2654435761U ^ 0xA5A55A5AU));
    (void)expect_byte_0;
    /* Recompute expected pattern for full byte-exact verification */
    uint32_t x = id * 2654435761U ^ 0xA5A55A5AU;
    for (uint32_t i = 0; i < want_len; i++) {
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        if (g_buf[i] != (uint8_t)(x & 0xFFU)) {
            printf("[pwrloss] CORRUPT byte %s off=%u got=0x%02x want=0x%02x\n",
                   path, i, g_buf[i], (uint8_t)(x & 0xFFU));
            fflush(stdout);
            return -1;
        }
    }
    return 0;
}

int main(void) {
    crc32_init();

    uint32_t max_ok = 0;
    int saw_missing = 0;
    for (uint32_t id = 1; id <= TOTAL_RECORDS; id++) {
        int exists = 0;
        if (verify_one(id, &exists) != 0) {
            return 2;
        }
        if (exists) {
            if (saw_missing) {
                printf("[pwrloss] GAP detected before rec_%04u.dat\n", id);
                fflush(stdout);
                return 3;
            }
            max_ok = id;
        } else {
            saw_missing = 1;
        }
        /* Clean any stale uncommitted temp file */
        char tpath[64];
        snprintf(tpath, sizeof(tpath), "/mnt/tmp_%04u.dat", id);
        unlink(tpath);
    }

    printf("[pwrloss] VERIFIED_CONTIG=%u\n", max_ok);
    fflush(stdout);

    int dir_fd = open("/mnt", O_RDONLY | O_DIRECTORY);
    if (dir_fd < 0) {
        dir_fd = open("/mnt", O_RDONLY);
    }
    if (dir_fd < 0) {
        printf("[pwrloss] FAIL open /mnt errno=%d\n", errno);
        fflush(stdout);
        return 4;
    }

    for (uint32_t id = max_ok + 1; id <= TOTAL_RECORDS; id++) {
        /* Interleaved un-flushed churn writes */
        int cfd = open("/mnt/scratch_churn.dat", O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (cfd >= 0) {
            memset(g_churn, (int)(id & 0xFFU), sizeof(g_churn));
            (void)write_all(cfd, g_churn, sizeof(g_churn));
            close(cfd);
        }

        uint32_t plen = record_payload_len(id);
        fill_pattern(g_buf, plen, id);
        struct rec_hdr hdr;
        hdr.magic = REC_MAGIC;
        hdr.rec_id = id;
        hdr.payload_len = plen;
        hdr.crc32 = crc32_calc(g_buf, plen);

        char tpath[64], rpath[64];
        snprintf(tpath, sizeof(tpath), "/mnt/tmp_%04u.dat", id);
        snprintf(rpath, sizeof(rpath), "/mnt/rec_%04u.dat", id);

        int fd = open(tpath, O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (fd < 0) {
            printf("[pwrloss] FAIL create %s errno=%d\n", tpath, errno);
            fflush(stdout);
            close(dir_fd);
            return 5;
        }
        if (write_all(fd, &hdr, sizeof(hdr)) != 0 || write_all(fd, g_buf, plen) != 0) {
            printf("[pwrloss] FAIL write %s errno=%d\n", tpath, errno);
            fflush(stdout);
            close(fd);
            close(dir_fd);
            return 6;
        }
        if (fsync(fd) != 0) {
            printf("[pwrloss] FAIL fsync %s errno=%d\n", tpath, errno);
            fflush(stdout);
            close(fd);
            close(dir_fd);
            return 7;
        }
        close(fd);

        if (rename(tpath, rpath) != 0) {
            printf("[pwrloss] FAIL rename %s -> %s errno=%d\n", tpath, rpath, errno);
            fflush(stdout);
            close(dir_fd);
            return 8;
        }
        if (fsync(dir_fd) != 0) {
            printf("[pwrloss] FAIL fsync dir errno=%d\n", errno);
            fflush(stdout);
            close(dir_fd);
            return 9;
        }

        /* More un-flushed churn immediately after commit (races with kill!) */
        cfd = open("/mnt/scratch_churn.dat", O_WRONLY | O_CREAT | O_APPEND, 0644);
        if (cfd >= 0) {
            memset(g_churn, (int)((id ^ 0x5AU) & 0xFFU), 2048);
            (void)write_all(cfd, g_churn, 2048);
            close(cfd);
        }

        printf("[pwrloss] COMMIT %u\n", id);
        fflush(stdout);
    }

    close(dir_fd);
    sync();
    printf("[pwrloss] ALL_DONE %u\n", TOTAL_RECORDS);
    fflush(stdout);
    return 0;
}
