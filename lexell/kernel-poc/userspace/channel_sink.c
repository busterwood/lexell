/* userspace/channel_sink.c
 * Core 0 static musl consumer for Gate 17B chained SQ channel program test.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static uint32_t crc32c_buf(const uint8_t *data, size_t len) {
    uint32_t crc = 0xffffffffU;
    for (size_t i = 0; i < len; i++) {
        crc ^= (uint32_t)data[i];
        for (int bit = 0; bit < 8; bit++) {
            uint32_t mask = (crc & 1U) ? 0x82F63B78U : 0U;
            crc = (crc >> 1) ^ mask;
        }
    }
    return crc ^ 0xffffffffU;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    const size_t expected_total = 10U * 4096U;
    uint8_t *buf = malloc(expected_total + 4096U);
    if (!buf) {
        fprintf(stderr, "FAIL: malloc\n");
        return 1;
    }

    size_t total = 0;
    for (;;) {
        ssize_t n = read(0, buf + total, 4096U);
        if (n < 0) {
            fprintf(stderr, "FAIL: read(0) returned %zd\n", n);
            free(buf);
            return 2;
        }
        if (n == 0) {
            break;
        }
        total += (size_t)n;
        if (total > expected_total + 4096U) {
            fprintf(stderr, "FAIL: received too many bytes (%zu)\n", total);
            free(buf);
            return 3;
        }
    }

    if (total != expected_total) {
        fprintf(stderr, "FAIL: expected %zu bytes (10 * 4096), got %zu\n", expected_total, total);
        free(buf);
        return 4;
    }

    /* Verify exact payload of blocks 0..7 and 9..10 (block 8 was aborted by -EBADMSG) */
    uint8_t *exp = malloc(expected_total);
    if (!exp) {
        free(buf);
        return 5;
    }
    for (size_t chunk = 0; chunk < 10U; chunk++) {
        uint32_t blk_idx = (uint32_t)(chunk < 8U ? chunk : chunk + 1U);
        for (size_t i = 0; i < 4096U; i++) {
            uint8_t b = (uint8_t)((blk_idx * 37U + i * 13U + 7U) & 0xffU);
            exp[chunk * 4096U + i] = b;
            if (buf[chunk * 4096U + i] != b) {
                fprintf(stderr, "FAIL: byte mismatch at chunk=%zu (blk=%u) off=%zu\n",
                        chunk, blk_idx, i);
                free(exp);
                free(buf);
                return 6;
            }
        }
    }

    uint32_t got_crc = crc32c_buf(buf, total);
    uint32_t exp_crc = crc32c_buf(exp, expected_total);
    free(exp);
    free(buf);

    if (got_crc != exp_crc) {
        fprintf(stderr, "FAIL: stream CRC32C mismatch got=0x%08x exp=0x%08x\n", got_crc, exp_crc);
        return 7;
    }

    printf("[channel_sink @ core 0] received %zu bytes (10 valid 4K blocks, 0 from aborted blk 8) crc32c=0x%08x\n",
           total, got_crc);
    printf("CHANNEL_CHAIN_PASS\n");
    return 0;
}
