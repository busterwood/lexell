/* LexLink display handoff wire format (LexLPAR modeset_helper -> host LexDesk).
 * Mirrors kernel/lpar.lxl LparHeadDesc (32 bytes, little-endian). */
#ifndef LEXLINK_DISPLAY_H
#define LEXLINK_DISPLAY_H

#include <stdint.h>

#define LEXLINK_DISPLAY_DEVICE "/dev/lexlink0"
#define LEXLINK_MAX_HEADS 4
#define LEXLINK_DESC_BYTES 32
#define LEXLINK_FLAG_ALLOC 1u
#define LEXLINK_FLAG_DETACH 2u

struct lexlink_head_desc {
    uint32_t head_idx;
    uint32_t width;
    uint32_t height;
    uint32_t pitch;
    uint64_t host_phys_base;
    uint32_t flags;
    uint32_t seq;
} __attribute__((packed));

_Static_assert(sizeof(struct lexlink_head_desc) == LEXLINK_DESC_BYTES,
               "LexLink display descriptor must be 32 bytes");

#endif
