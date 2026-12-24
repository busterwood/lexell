#define _GNU_SOURCE
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "lexlink_display.h"

#define SYS_LEXELL_SET_ENCLAVE 1452
#define SYS_LEXELL_SET_QOS     SYS_LEXELL_SET_ENCLAVE
#define SYS_LEXELL_VM_CREATE   1469
#define SYS_LEXELL_VM_MAP_MEM  1470
#define SYS_LEXELL_VM_RUN      1471
#define SYS_LEXELL_VM_DESTROY  1472

#define QOS_CRITICAL_SYS 0
#define QOS_LATENCY_SLA  1
#define QOS_INTERACTIVE  2
#define QOS_BATCH_BG     3

#define VMEXIT_INTR     0x060ULL
#define VMEXIT_PAUSE    0x077ULL
#define VMEXIT_HLT      0x078ULL
#define VMEXIT_IOIO     0x07bULL
#define VMEXIT_SHUTDOWN 0x07fULL
#define VMEXIT_VMMCALL  0x081ULL
#define VMEXIT_NPF      0x400ULL
#define VMEXIT_INVALID  0xffffffffffffffffULL

/* Gate 46 self-test guest layout */
#define GUEST_RAM_BYTES (1024u * 1024u)
#define GUEST_PML4_GPA  0x01000ULL
#define GUEST_PDPT_GPA  0x02000ULL
#define GUEST_PD_GPA    0x03000ULL
#define GUEST_CODE_GPA  0x10000ULL
#define GUEST_MSG_GPA   0x18000ULL
#define GUEST_RING_GPA  0x20000ULL
#define GUEST_RSP_GPA   0x80000ULL
#define GUEST_FAULT_GPA 0x20000000ULL

/* Linux x86-64 LPAR boot protocol layout */
#define LPAR_DEFAULT_RAM_BYTES (128ULL * 1024ULL * 1024ULL)
#define LPAR_MAX_RAM_BYTES     (1024ULL * 1024ULL * 1024ULL)
#define LPAR_MAX_MAP_PAGES     1024ULL
#define LPAR_PML4_GPA          0x00001000ULL
#define LPAR_PDPT_GPA          0x00002000ULL
#define LPAR_PD_GPA            0x00003000ULL
#define LPAR_BOOT_PARAMS_GPA   0x00010000ULL
#define LPAR_CMDLINE_GPA       0x00020000ULL
#define LPAR_CMDLINE_MAX       4096u
#define LPAR_STACK_GPA         0x00090000ULL
#define LPAR_KERNEL_GPA        0x00100000ULL
#define LPAR_ENTRY64_OFFSET    0x200ULL
#define LPAR_MAX_FILE_BYTES    (64u * 1024u * 1024u)

#define COM1_DATA_PORT 0x03f8u
#define COM1_LSR_PORT  0x03fdu
#define COM2_DATA_PORT 0x02f8u
#define COM2_LSR_PORT  0x02fdu
#define COM2_LINE_MAX  256u

struct LexVmRunState {
    uint64_t rax;
    uint64_t rbx;
    uint64_t rcx;
    uint64_t rdx;
    uint64_t rsi;
    uint64_t rdi;
    uint64_t rbp;
    uint64_t r8;
    uint64_t r9;
    uint64_t r10;
    uint64_t r11;
    uint64_t r12;
    uint64_t r13;
    uint64_t r14;
    uint64_t r15;
    uint64_t rip;
    uint64_t rsp;
    uint64_t rflags;
    uint64_t cr3;
    uint64_t exitCode;
    uint64_t exitInfo1;
    uint64_t exitInfo2;
    uint64_t nRip;
};

struct LexLinkRing {
    volatile uint32_t req_seq;
    volatile uint32_t resp_seq;
    volatile uint64_t req_payload;
    volatile uint64_t resp_checksum;
};

struct Com2Bridge {
    char buf[COM2_LINE_MAX];
    size_t len;
    int overflow;
    int lexlink_fd;
    uint64_t rx_lines;
    uint64_t parsed_ok;
    uint64_t fwd_ok;
    uint64_t fwd_err;
    uint64_t rejected;
};

struct LinuxBzImageInfo {
    uint32_t setup_sects;
    uint32_t setup_bytes;
    uint16_t protocol_ver;
    uint8_t loadflags;
    uint32_t initrd_addr_max;
    uint32_t kernel_alignment;
    uint16_t xloadflags;
    uint32_t init_size;
    size_t payload_offset;
    size_t payload_size;
};

struct LparConfig {
    const char *kernel_path;
    const char *initrd_path;
    const char *vfio_bdf;
    const char *lexlink_path;
    int qos_code;
    int dry_run;
};

static long raw_syscall4(long nr, long a1, long a2, long a3, long a4) {
    long ret;
    register long r10 __asm__("r10") = a4;
    __asm__ volatile(
        "syscall"
        : "=a"(ret)
        : "a"(nr), "D"(a1), "S"(a2), "d"(a3), "r"(r10)
        : "rcx", "r11", "memory"
    );
    return ret;
}

static long lexvm_create(void) {
    return raw_syscall4(SYS_LEXELL_VM_CREATE, 0, 0, 0, 0);
}

static long lexvm_map_mem(long vm_id, uint64_t user_va, uint64_t gpa, uint64_t page_count) {
    return raw_syscall4(SYS_LEXELL_VM_MAP_MEM, vm_id, (long)user_va, (long)gpa, (long)page_count);
}

static long lexvm_map_mem_chunked(long vm_id, uint8_t *ram, size_t ram_bytes) {
    uint64_t total_pages = (uint64_t)(ram_bytes / 4096u);
    uint64_t mapped = 0;
    while (mapped < total_pages) {
        uint64_t chunk = total_pages - mapped;
        if (chunk > LPAR_MAX_MAP_PAGES) chunk = LPAR_MAX_MAP_PAGES;
        uint64_t off = mapped * 4096ULL;
        long rc = lexvm_map_mem(vm_id, (uint64_t)(uintptr_t)(ram + off), off, chunk);
        if (rc != 0) return rc;
        mapped += chunk;
    }
    return 0;
}

static long lexvm_run(long vm_id, struct LexVmRunState *st) {
    return raw_syscall4(SYS_LEXELL_VM_RUN, vm_id, (long)(uintptr_t)st, 0, 0);
}

static long lexvm_destroy(long vm_id) {
    return raw_syscall4(SYS_LEXELL_VM_DESTROY, vm_id, 0, 0, 0);
}

static void apply_qos_best_effort(int qos_code) {
    if (access("/proc/lexkernel", F_OK) != 0) {
        return;
    }
    long rc = raw_syscall4(SYS_LEXELL_SET_QOS, (long)qos_code, 0, 0, 0);
    if (rc < 0) {
        fprintf(stderr, "[lexvmm] WARN: SYS_LEXELL_SET_QOS(%d) returned %ld\n", qos_code, rc);
    }
}

static uint16_t rd_le16(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}

static uint32_t rd_le32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) |
           ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static void wr_le16(uint8_t *p, uint16_t v) {
    p[0] = (uint8_t)(v & 0xffu);
    p[1] = (uint8_t)((v >> 8) & 0xffu);
}

static void wr_le32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xffu);
    p[1] = (uint8_t)((v >> 8) & 0xffu);
    p[2] = (uint8_t)((v >> 16) & 0xffu);
    p[3] = (uint8_t)((v >> 24) & 0xffu);
}

static void wr_le64(uint8_t *p, uint64_t v) {
    for (int i = 0; i < 8; i++) {
        p[i] = (uint8_t)((v >> (i * 8)) & 0xffu);
    }
}

static uint64_t align_up_u64(uint64_t val, uint64_t align) {
    return (val + align - 1ULL) & ~(align - 1ULL);
}

static int is_hex_str(const char *s, size_t n) {
    for (size_t i = 0; i < n; i++) {
        if (!isxdigit((unsigned char)s[i])) return 0;
    }
    return 1;
}

/* Accepts BB:DD.F (7 chars) or SSSS:BB:DD.F (12 chars), function 0..7. */
static int validate_vfio_bdf(const char *bdf) {
    if (!bdf) return -1;
    size_t len = strlen(bdf);
    if (len == 7) {
        if (!is_hex_str(bdf, 2) || bdf[2] != ':' ||
            !is_hex_str(bdf + 3, 2) || bdf[5] != '.' ||
            bdf[6] < '0' || bdf[6] > '7') {
            return -1;
        }
        return 0;
    }
    if (len == 12) {
        if (!is_hex_str(bdf, 4) || bdf[4] != ':' ||
            !is_hex_str(bdf + 5, 2) || bdf[7] != ':' ||
            !is_hex_str(bdf + 8, 2) || bdf[10] != '.' ||
            bdf[11] < '0' || bdf[11] > '7') {
            return -1;
        }
        return 0;
    }
    return -1;
}

static int parse_u64_strict(const char *s, int base, uint64_t *out) {
    if (!s || *s == '\0') return -1;
    if (base == 10) {
        for (const char *p = s; *p; p++) {
            if (!isdigit((unsigned char)*p)) return -1;
        }
    } else if (base == 16) {
        if (s[0] != '0' || (s[1] != 'x' && s[1] != 'X')) return -1;
        s += 2;
        if (*s == '\0') return -1;
        size_t digits = 0;
        for (const char *p = s; *p; p++) {
            if (!isxdigit((unsigned char)*p)) return -1;
            digits++;
        }
        if (digits > 16) return -1;
    } else {
        return -1;
    }
    errno = 0;
    char *end = NULL;
    unsigned long long v = strtoull(s, &end, base);
    if (errno != 0 || !end || *end != '\0') return -1;
    *out = (uint64_t)v;
    return 0;
}

/*
 * Strict parser for guest COM2 LexLink descriptor frames:
 *   LEXLINK_DESC head=<n> width=<w> height=<h> pitch=<p> phys=0x<hex> flags=<f>
 *
 * Enforces identical bounds to kernel/lpar.lxl:
 *   - head < 4
 *   - detach (flags & LEXLINK_FLAG_DETACH) or (w==0 && h==0): requires 0 geometry/phys
 *   - active: 8 <= w <= 16384, 10 <= h <= 16384, pitch >= w*4, pitch <= 65536
 *   - phys page-aligned (and non-zero unless LEXLINK_FLAG_ALLOC or DETACH)
 */
static int parse_lexlink_desc_line(const char *line, struct lexlink_head_desc *out) {
    if (!line || !out) return -1;
    size_t len = strlen(line);
    if (len < 13 || len >= COM2_LINE_MAX) return -1;
    if (strncmp(line, "LEXLINK_DESC ", 13) != 0) return -1;

    char copy[COM2_LINE_MAX];
    memcpy(copy, line + 13, len - 13 + 1);
    while (len > 13 && (copy[len - 14] == '\n' || copy[len - 14] == '\r' ||
                        copy[len - 14] == ' ' || copy[len - 14] == '\t')) {
        copy[len - 14] = '\0';
        len--;
    }

    uint64_t head = 0, width = 0, height = 0, pitch = 0, phys = 0, flags = 0;
    unsigned seen = 0;
    enum {
        SEEN_HEAD   = 1u << 0,
        SEEN_WIDTH  = 1u << 1,
        SEEN_HEIGHT = 1u << 2,
        SEEN_PITCH  = 1u << 3,
        SEEN_PHYS   = 1u << 4,
        SEEN_FLAGS  = 1u << 5,
        SEEN_ALL    = 0x3fu
    };

    char *p = copy;
    while (*p) {
        while (*p == ' ' || *p == '\t') p++;
        if (*p == '\0') break;
        char *tok = p;
        while (*p && *p != ' ' && *p != '\t') p++;
        if (*p) *p++ = '\0';

        char *eq = strchr(tok, '=');
        if (!eq || eq == tok || eq[1] == '\0') return -1;
        *eq = '\0';
        const char *k = tok;
        const char *v = eq + 1;

        if (strcmp(k, "head") == 0) {
            if ((seen & SEEN_HEAD) || parse_u64_strict(v, 10, &head) != 0) return -1;
            seen |= SEEN_HEAD;
        } else if (strcmp(k, "width") == 0) {
            if ((seen & SEEN_WIDTH) || parse_u64_strict(v, 10, &width) != 0) return -1;
            seen |= SEEN_WIDTH;
        } else if (strcmp(k, "height") == 0) {
            if ((seen & SEEN_HEIGHT) || parse_u64_strict(v, 10, &height) != 0) return -1;
            seen |= SEEN_HEIGHT;
        } else if (strcmp(k, "pitch") == 0) {
            if ((seen & SEEN_PITCH) || parse_u64_strict(v, 10, &pitch) != 0) return -1;
            seen |= SEEN_PITCH;
        } else if (strcmp(k, "phys") == 0) {
            if ((seen & SEEN_PHYS) || parse_u64_strict(v, 16, &phys) != 0) return -1;
            seen |= SEEN_PHYS;
        } else if (strcmp(k, "flags") == 0) {
            if ((seen & SEEN_FLAGS) || parse_u64_strict(v, 10, &flags) != 0) return -1;
            seen |= SEEN_FLAGS;
        } else {
            return -1;
        }
    }

    if (seen != SEEN_ALL) return -1;
    if (head >= LEXLINK_MAX_HEADS) return -1;
    if ((flags & ~(uint64_t)(LEXLINK_FLAG_ALLOC | LEXLINK_FLAG_DETACH)) != 0) return -1;

    int is_detach = ((flags & LEXLINK_FLAG_DETACH) != 0) || (width == 0 && height == 0);
    if (is_detach) {
        if (width != 0 || height != 0 || pitch != 0 || phys != 0) return -1;
        memset(out, 0, sizeof(*out));
        out->head_idx = (uint32_t)head;
        out->flags = (uint32_t)(flags | LEXLINK_FLAG_DETACH);
        return 0;
    }

    if (width < 8 || width > 16384) return -1;
    if (height < 10 || height > 16384) return -1;
    if (pitch < width * 4ULL || pitch > 65536ULL) return -1;
    if ((flags & LEXLINK_FLAG_ALLOC) == 0) {
        if (phys == 0 || (phys & 0xfffULL) != 0) return -1;
    } else {
        if ((phys & 0xfffULL) != 0) return -1;
    }

    memset(out, 0, sizeof(*out));
    out->head_idx = (uint32_t)head;
    out->width = (uint32_t)width;
    out->height = (uint32_t)height;
    out->pitch = (uint32_t)pitch;
    out->host_phys_base = phys;
    out->flags = (uint32_t)flags;
    out->seq = 0;
    return 0;
}

static void com2_bridge_init(struct Com2Bridge *br, int lexlink_fd) {
    memset(br, 0, sizeof(*br));
    br->lexlink_fd = lexlink_fd;
}

static void com2_bridge_feed_byte(struct Com2Bridge *br, char ch) {
    if (ch == '\r') return;
    if (ch == '\n') {
        if (br->overflow) {
            br->rejected++;
            br->len = 0;
            br->overflow = 0;
            return;
        }
        if (br->len == 0) return;
        br->buf[br->len] = '\0';
        br->rx_lines++;
        struct lexlink_head_desc desc;
        if (parse_lexlink_desc_line(br->buf, &desc) == 0) {
            br->parsed_ok++;
            if (br->lexlink_fd >= 0) {
                ssize_t w = write(br->lexlink_fd, &desc, sizeof(desc));
                if (w == (ssize_t)sizeof(desc)) {
                    br->fwd_ok++;
                } else {
                    br->fwd_err++;
                }
            }
        } else {
            br->rejected++;
        }
        br->len = 0;
        return;
    }

    if (!br->overflow) {
        if (br->len + 1 < COM2_LINE_MAX) {
            br->buf[br->len++] = ch;
        } else {
            br->overflow = 1;
        }
    }
}

static void com2_bridge_feed_str(struct Com2Bridge *br, const char *s) {
    for (; *s; s++) {
        com2_bridge_feed_byte(br, *s);
    }
}

static int parse_bzimage_header(const uint8_t *img, size_t len, struct LinuxBzImageInfo *info) {
    if (!img || !info || len < 0x268) return -1;
    if (img[0x1fe] != 0x55 || img[0x1ff] != 0xaa) return -1;
    if (memcmp(img + 0x202, "HdrS", 4) != 0) return -1;

    uint32_t setup_sects = img[0x1f1];
    if (setup_sects == 0) setup_sects = 4;
    uint32_t setup_bytes = (setup_sects + 1u) * 512u;
    if (setup_bytes >= len) return -1;
    size_t payload_size = len - setup_bytes;
    if (payload_size < LPAR_ENTRY64_OFFSET) return -1;

    uint16_t proto = rd_le16(img + 0x206);
    if (proto < 0x0206) return -1;

    memset(info, 0, sizeof(*info));
    info->setup_sects = setup_sects;
    info->setup_bytes = setup_bytes;
    info->protocol_ver = proto;
    info->loadflags = img[0x211];
    info->initrd_addr_max = rd_le32(img + 0x22c);
    if (info->initrd_addr_max == 0) {
        info->initrd_addr_max = 0x37ffffffu;
    }
    info->kernel_alignment = rd_le32(img + 0x230);
    info->xloadflags = (proto >= 0x020c) ? rd_le16(img + 0x236) : 0;
    info->init_size = (proto >= 0x020a) ? rd_le32(img + 0x260) : 0;
    if (info->init_size == 0) {
        info->init_size = (payload_size <= UINT32_MAX) ? (uint32_t)payload_size : UINT32_MAX;
    }
    info->payload_offset = setup_bytes;
    info->payload_size = payload_size;
    return 0;
}

static int load_linux_lpar_image(uint8_t *ram, size_t ram_bytes,
                                 const uint8_t *kbuf, size_t klen,
                                 const uint8_t *ibuf, size_t ilen,
                                 const char *cmdline,
                                 uint64_t *entry_gpa_out,
                                 uint64_t *boot_params_gpa_out) {
    struct LinuxBzImageInfo hdr;
    if (parse_bzimage_header(kbuf, klen, &hdr) != 0) return -1;
    if (ram_bytes < (4u * 1024u * 1024u) || ram_bytes > LPAR_MAX_RAM_BYTES) return -1;

    /* 64-bit 2 MiB identity page tables covering guest RAM (up to 1 GiB). */
    uint64_t *pml4 = (uint64_t *)(ram + LPAR_PML4_GPA);
    uint64_t *pdpt = (uint64_t *)(ram + LPAR_PDPT_GPA);
    uint64_t *pd   = (uint64_t *)(ram + LPAR_PD_GPA);
    memset(pml4, 0, 4096);
    memset(pdpt, 0, 4096);
    memset(pd, 0, 4096);
    pml4[0] = LPAR_PDPT_GPA | 0x07ULL;
    pdpt[0] = LPAR_PD_GPA | 0x07ULL;
    size_t num_2m = (ram_bytes + (2u * 1024u * 1024u) - 1u) / (2u * 1024u * 1024u);
    if (num_2m > 512) num_2m = 512;
    for (size_t i = 0; i < num_2m; i++) {
        pd[i] = ((uint64_t)i * (2ULL * 1024ULL * 1024ULL)) | 0x83ULL;
    }

    /* Copy protected-mode / 64-bit kernel payload at 1 MiB, reserving init_size. */
    uint64_t kernel_span = (uint64_t)hdr.payload_size;
    if ((uint64_t)hdr.init_size > kernel_span) kernel_span = (uint64_t)hdr.init_size;
    if ((uint64_t)hdr.payload_size > (uint64_t)ram_bytes ||
        LPAR_KERNEL_GPA > (uint64_t)ram_bytes - (uint64_t)hdr.payload_size) {
        return -1;
    }
    if (kernel_span > (uint64_t)ram_bytes ||
        LPAR_KERNEL_GPA > (uint64_t)ram_bytes - kernel_span) {
        return -1;
    }
    uint64_t kernel_reserved_end = align_up_u64(LPAR_KERNEL_GPA + kernel_span, 0x1000ULL);
    if (kernel_reserved_end < LPAR_KERNEL_GPA || kernel_reserved_end > (uint64_t)ram_bytes) {
        return -1;
    }
    memcpy(ram + LPAR_KERNEL_GPA, kbuf + hdr.payload_offset, hdr.payload_size);

    /* Place initrd near the top of guest RAM below min(ram_bytes, initrd_addr_max+1),
     * page-aligned down, above the kernel's decompressed init_size span. */
    uint64_t initrd_gpa = 0;
    if (ibuf && ilen > 0) {
        uint64_t max_excl = (uint64_t)hdr.initrd_addr_max + 1ULL;
        uint64_t top = ((uint64_t)ram_bytes < max_excl) ? (uint64_t)ram_bytes : max_excl;
        if ((uint64_t)ilen > top) return -1;
        initrd_gpa = (top - (uint64_t)ilen) & ~0xfffULL;
        if (initrd_gpa < kernel_reserved_end) return -1;
        if ((uint64_t)ilen > (uint64_t)ram_bytes ||
            initrd_gpa > (uint64_t)ram_bytes - (uint64_t)ilen) {
            return -1;
        }
        memcpy(ram + initrd_gpa, ibuf, ilen);
    }

    /* Copy kernel command line. */
    size_t cmdlen = cmdline ? strlen(cmdline) : 0;
    if (cmdlen >= LPAR_CMDLINE_MAX) return -1;
    memset(ram + LPAR_CMDLINE_GPA, 0, LPAR_CMDLINE_MAX);
    if (cmdlen > 0) {
        memcpy(ram + LPAR_CMDLINE_GPA, cmdline, cmdlen);
    }

    /* Populate Linux zero-page boot_params. */
    uint8_t *bp = ram + LPAR_BOOT_PARAMS_GPA;
    memset(bp, 0, 4096);
    size_t hdr_end = 0x202u + (size_t)kbuf[0x201];
    if (hdr_end < 0x268u) hdr_end = 0x268u;
    if (hdr_end > klen) hdr_end = klen;
    if (hdr_end > 0x2d0u) hdr_end = 0x2d0u;
    memcpy(bp + 0x1f1, kbuf + 0x1f1, hdr_end - 0x1f1);

    bp[0x210] = 0xff; /* type_of_loader: undefined/custom VMM */
    bp[0x211] = (uint8_t)(hdr.loadflags | 0x81u); /* LOADED_HIGH | CAN_USE_HEAP */
    wr_le16(bp + 0x224, 0xfe00u); /* heap_end_ptr */
    wr_le32(bp + 0x228, (uint32_t)LPAR_CMDLINE_GPA);
    wr_le32(bp + 0x218, (uint32_t)initrd_gpa);
    wr_le32(bp + 0x21c, (uint32_t)ilen);

    /* E820 memory map: low conventional RAM + extended RAM above 1 MiB. */
    bp[0x1e8] = 2;
    uint8_t *e820 = bp + 0x2d0;
    wr_le64(e820 + 0,  0x00000000ULL);
    wr_le64(e820 + 8,  0x0009fc00ULL);
    wr_le32(e820 + 16, 1u);
    wr_le64(e820 + 20, 0x00100000ULL);
    wr_le64(e820 + 28, (uint64_t)ram_bytes - 0x00100000ULL);
    wr_le32(e820 + 36, 1u);

    if (entry_gpa_out) *entry_gpa_out = LPAR_KERNEL_GPA + LPAR_ENTRY64_OFFSET;
    if (boot_params_gpa_out) *boot_params_gpa_out = LPAR_BOOT_PARAMS_GPA;
    return 0;
}

static uint8_t *read_file_all(const char *path, size_t max_bytes, size_t *len_out) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return NULL;
    struct stat st;
    if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size <= 0 ||
        (uint64_t)st.st_size > max_bytes) {
        close(fd);
        return NULL;
    }
    size_t sz = (size_t)st.st_size;
    uint8_t *buf = malloc(sz);
    if (!buf) {
        close(fd);
        return NULL;
    }
    size_t done = 0;
    while (done < sz) {
        ssize_t n = read(fd, buf + done, sz - done);
        if (n < 0) {
            if (errno == EINTR) continue;
            free(buf); close(fd);
            return NULL;
        }
        if (n == 0) break;
        done += (size_t)n;
    }
    close(fd);
    if (done != sz) {
        free(buf);
        return NULL;
    }
    *len_out = sz;
    return buf;
}

static uint64_t resolve_ram_host_phys(const void *va) {
    int pm = open("/proc/self/pagemap", O_RDONLY);
    if (pm < 0) return 0;
    uint64_t off = ((uint64_t)(uintptr_t)va / 4096ULL) * 8ULL;
    uint64_t ent = 0;
    uint64_t phys = 0;
    if (pread(pm, &ent, 8, (off_t)off) == 8 && (ent & (1ULL << 63))) {
        phys = (ent & ((1ULL << 55) - 1)) * 4096ULL;
    }
    close(pm);
    return phys;
}

static int run_lpar(const struct LparConfig *cfg) {
    if (!cfg->kernel_path || !cfg->initrd_path) {
        fprintf(stderr, "lexvmm --lpar: --kernel and --initrd are required\n");
        return 2;
    }
    if (cfg->vfio_bdf && validate_vfio_bdf(cfg->vfio_bdf) != 0) {
        fprintf(stderr, "lexvmm --lpar: invalid --vfio-bdf '%s' (expected BB:DD.F or SSSS:BB:DD.F)\n",
                cfg->vfio_bdf);
        return 2;
    }

    size_t klen = 0, ilen = 0;
    uint8_t *kbuf = read_file_all(cfg->kernel_path, LPAR_MAX_FILE_BYTES, &klen);
    if (!kbuf) {
        fprintf(stderr, "lexvmm --lpar: failed to read kernel '%s' (errno=%d)\n",
                cfg->kernel_path, errno);
        return 1;
    }
    uint8_t *ibuf = read_file_all(cfg->initrd_path, LPAR_MAX_FILE_BYTES, &ilen);
    if (!ibuf) {
        fprintf(stderr, "lexvmm --lpar: failed to read initrd '%s' (errno=%d)\n",
                cfg->initrd_path, errno);
        free(kbuf);
        return 1;
    }

    struct LinuxBzImageInfo hdr;
    if (parse_bzimage_header(kbuf, klen, &hdr) != 0) {
        fprintf(stderr, "lexvmm --lpar: '%s' is not a valid Linux x86-64 bzImage\n",
                cfg->kernel_path);
        free(kbuf); free(ibuf);
        return 1;
    }

    uint64_t kernel_span = (uint64_t)hdr.payload_size;
    if ((uint64_t)hdr.init_size > kernel_span) kernel_span = (uint64_t)hdr.init_size;
    if (kernel_span > LPAR_MAX_RAM_BYTES || (uint64_t)ilen > LPAR_MAX_RAM_BYTES) {
        fprintf(stderr, "lexvmm --lpar: kernel/initrd exceeds 1 GiB guest RAM limit\n");
        free(kbuf); free(ibuf);
        return 1;
    }
    uint64_t min_needed_u64 = align_up_u64(LPAR_KERNEL_GPA + kernel_span + (uint64_t)ilen + (16ULL << 20),
                                           2ULL << 20);
    if (min_needed_u64 > LPAR_MAX_RAM_BYTES) {
        fprintf(stderr, "lexvmm --lpar: required guest RAM (%llu bytes) exceeds 1 GiB\n",
                (unsigned long long)min_needed_u64);
        free(kbuf); free(ibuf);
        return 1;
    }
    size_t ram_bytes = (size_t)LPAR_DEFAULT_RAM_BYTES;
    if (min_needed_u64 > (uint64_t)ram_bytes) ram_bytes = (size_t)min_needed_u64;
    if (cfg->dry_run && ram_bytes > (32u << 20) && min_needed_u64 <= (32ULL << 20)) {
        ram_bytes = 32u << 20;
    }

    uint8_t *ram = mmap(NULL, ram_bytes, PROT_READ | PROT_WRITE,
                        MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (ram == MAP_FAILED) {
        perror("lexvmm --lpar: mmap guest ram");
        free(kbuf); free(ibuf);
        return 1;
    }

    /* Fault guest RAM before resolving host physical base so /proc/self/pagemap
     * has present PFNs when formatting lexlpar.host_phys_base into cmdline. */
    if (cfg->dry_run) {
        volatile uint8_t b = ram[0];
        ram[0] = b;
    } else {
        for (size_t off = 0; off < ram_bytes; off += 4096) {
            volatile uint8_t b = ram[off];
            ram[off] = b;
        }
    }

    uint64_t host_phys_base = resolve_ram_host_phys(ram);
    char cmdline[512];
    snprintf(cmdline, sizeof(cmdline),
             "console=ttyS0 earlyprintk=serial,ttyS0,115200 "
             "lexlpar.host_phys_base=0x%llx lexlpar.transport=serial",
             (unsigned long long)host_phys_base);

    uint64_t entry_gpa = 0, bp_gpa = 0;
    if (load_linux_lpar_image(ram, ram_bytes, kbuf, klen, ibuf, ilen,
                              cmdline, &entry_gpa, &bp_gpa) != 0) {
        fprintf(stderr, "lexvmm --lpar: failed to stage Linux boot_params/kernel/initrd\n");
        munmap(ram, ram_bytes); free(kbuf); free(ibuf);
        return 1;
    }
    free(kbuf);
    free(ibuf);

    if (cfg->dry_run) {
        uint32_t rd_gpa = rd_le32(ram + bp_gpa + 0x218);
        printf("[lexvmm] lpar dry-run OK proto=0x%04x payload=%zu init_size=0x%x initrd=%zu@0x%x entry=0x%llx bp=0x%llx bdf=%s qos=%d\n",
               hdr.protocol_ver, hdr.payload_size, hdr.init_size, ilen, rd_gpa,
               (unsigned long long)entry_gpa, (unsigned long long)bp_gpa,
               cfg->vfio_bdf ? cfg->vfio_bdf : "none", cfg->qos_code);
        fflush(stdout);
        munmap(ram, ram_bytes);
        return 0;
    }

    apply_qos_best_effort(cfg->qos_code);

    long vm_id = lexvm_create();
    if (vm_id < 0) {
        fprintf(stderr, "lexvmm --lpar: lexvm_create failed rc=%ld\n", vm_id);
        munmap(ram, ram_bytes);
        return 1;
    }
    long mrc = lexvm_map_mem_chunked(vm_id, ram, ram_bytes);
    if (mrc != 0) {
        fprintf(stderr, "lexvmm --lpar: lexvm_map_mem_chunked failed rc=%ld\n", mrc);
        lexvm_destroy(vm_id);
        munmap(ram, ram_bytes);
        return 1;
    }

    const char *ll_path = cfg->lexlink_path ? cfg->lexlink_path : LEXLINK_DISPLAY_DEVICE;
    int ll_fd = open(ll_path, O_RDWR);
    if (ll_fd < 0) {
        fprintf(stderr, "[lexvmm] WARN: open(%s) failed errno=%d; COM2 LexLink forwarding disabled\n",
                ll_path, errno);
    }

    struct Com2Bridge bridge;
    com2_bridge_init(&bridge, ll_fd);

    struct LexVmRunState st;
    memset(&st, 0, sizeof(st));
    st.rip = entry_gpa;
    st.rsp = LPAR_STACK_GPA;
    st.rsi = bp_gpa;
    st.rflags = 0x2;
    st.cr3 = LPAR_PML4_GPA;

    printf("[lexvmm] LPAR started vm=%ld ram=%zuMiB entry=0x%llx bdf=%s qos=%d\n",
           vm_id, ram_bytes >> 20, (unsigned long long)entry_gpa,
           cfg->vfio_bdf ? cfg->vfio_bdf : "none", cfg->qos_code);
    fflush(stdout);

    int rc = 0;
    for (;;) {
        long rrc = lexvm_run(vm_id, &st);
        if (rrc != 0) {
            fprintf(stderr, "lexvmm --lpar: lexvm_run failed rc=%ld\n", rrc);
            rc = 1;
            break;
        }
        if (st.exitCode == VMEXIT_INTR) {
            continue;
        } else if (st.exitCode == VMEXIT_PAUSE) {
            st.rip = (st.nRip > st.rip) ? st.nRip : (st.rip + 2);
        } else if (st.exitCode == VMEXIT_IOIO) {
            uint16_t port = (uint16_t)(st.exitInfo1 >> 16);
            int is_in = (int)(st.exitInfo1 & 1ULL);
            if (!is_in && port == COM1_DATA_PORT) {
                char ch = (char)(st.rax & 0xffULL);
                ssize_t w = write(STDOUT_FILENO, &ch, 1);
                (void)w;
            } else if (!is_in && port == COM2_DATA_PORT) {
                char ch = (char)(st.rax & 0xffULL);
                com2_bridge_feed_byte(&bridge, ch);
            } else if (is_in && (port == COM1_LSR_PORT || port == COM2_LSR_PORT)) {
                st.rax = (st.rax & ~0xffULL) | 0x60ULL; /* THRE | TEMT */
            } else if (is_in) {
                st.rax = (st.rax & ~0xffULL);
            }
            st.rip = (st.nRip > st.rip) ? st.nRip : (st.rip + 1);
        } else if (st.exitCode == VMEXIT_HLT || st.exitCode == VMEXIT_SHUTDOWN) {
            break;
        } else {
            fprintf(stderr, "lexvmm --lpar: VMEXIT code=0x%llx info1=0x%llx info2=0x%llx rip=0x%llx\n",
                    (unsigned long long)st.exitCode,
                    (unsigned long long)st.exitInfo1,
                    (unsigned long long)st.exitInfo2,
                    (unsigned long long)st.rip);
            rc = 1;
            break;
        }
    }

    if (ll_fd >= 0) close(ll_fd);
    (void)lexvm_destroy(vm_id);
    munmap(ram, ram_bytes);
    printf("[lexvmm] LPAR exited rc=%d com2_lines=%llu parsed_ok=%llu fwd_ok=%llu fwd_err=%llu rejected=%llu\n",
           rc,
           (unsigned long long)bridge.rx_lines,
           (unsigned long long)bridge.parsed_ok,
           (unsigned long long)bridge.fwd_ok,
           (unsigned long long)bridge.fwd_err,
           (unsigned long long)bridge.rejected);
    fflush(stdout);
    return rc;
}

static int run_bridge_selftest(void) {
    struct lexlink_head_desc d;

    /* 1. Valid active attach descriptor */
    if (parse_lexlink_desc_line(
            "LEXLINK_DESC head=1 width=1920 height=1080 pitch=7680 phys=0x12340000 flags=0\n",
            &d) != 0 ||
        d.head_idx != 1 || d.width != 1920 || d.height != 1080 ||
        d.pitch != 7680 || d.host_phys_base != 0x12340000ULL || d.flags != 0) {
        fprintf(stderr, "selftest FAIL: valid active descriptor\n");
        return 1;
    }

    /* 2. Valid ALLOC descriptor */
    if (parse_lexlink_desc_line(
            "LEXLINK_DESC head=2 width=640 height=400 pitch=2560 phys=0x0 flags=1",
            &d) != 0 ||
        d.head_idx != 2 || d.width != 640 || d.height != 400 ||
        d.pitch != 2560 || d.host_phys_base != 0 || d.flags != LEXLINK_FLAG_ALLOC) {
        fprintf(stderr, "selftest FAIL: valid ALLOC descriptor\n");
        return 1;
    }

    /* 3. Valid DETACH descriptor */
    if (parse_lexlink_desc_line(
            "LEXLINK_DESC head=1 width=0 height=0 pitch=0 phys=0x0 flags=2\r\n",
            &d) != 0 ||
        d.head_idx != 1 || d.width != 0 || d.height != 0 ||
        d.pitch != 0 || d.host_phys_base != 0 || d.flags != LEXLINK_FLAG_DETACH) {
        fprintf(stderr, "selftest FAIL: valid DETACH descriptor\n");
        return 1;
    }

    /* 4. Reject invalid / malformed / out-of-range descriptors */
    const char *bad_lines[] = {
        "",
        "NOT_LEXLINK head=1 width=640 height=400 pitch=2560 phys=0x1000 flags=0",
        "LEXLINK_DESC head=4 width=640 height=400 pitch=2560 phys=0x1000 flags=0",
        "LEXLINK_DESC head=1 width=7 height=400 pitch=2560 phys=0x1000 flags=0",
        "LEXLINK_DESC head=1 width=640 height=9 pitch=2560 phys=0x1000 flags=0",
        "LEXLINK_DESC head=1 width=16385 height=400 pitch=65540 phys=0x1000 flags=0",
        "LEXLINK_DESC head=1 width=640 height=16385 pitch=2560 phys=0x1000 flags=0",
        "LEXLINK_DESC head=1 width=640 height=400 pitch=2556 phys=0x1000 flags=0",
        "LEXLINK_DESC head=1 width=640 height=400 pitch=65540 phys=0x1000 flags=0",
        "LEXLINK_DESC head=1 width=640 height=400 pitch=2560 phys=0x1001 flags=0",
        "LEXLINK_DESC head=1 width=640 height=400 pitch=2560 phys=0x0 flags=0",
        "LEXLINK_DESC head=1 width=640 height=400 pitch=2560 phys=1000 flags=0",
        "LEXLINK_DESC head=1 width=640 height=400 pitch=2560 phys=0x1000 flags=99",
        "LEXLINK_DESC head=1 width=640 height=0 pitch=0 phys=0x0 flags=2",
        "LEXLINK_DESC head=1 width=640 height=400 pitch=2560 phys=0x1000",
        "LEXLINK_DESC head=1 head=1 width=640 height=400 pitch=2560 phys=0x1000 flags=0",
        "LEXLINK_DESC head=1 width=640 height=400 pitch=2560 phys=0x1000 flags=0 extra=1",
        "LEXLINK_DESC head=-1 width=640 height=400 pitch=2560 phys=0x1000 flags=0",
    };
    for (size_t i = 0; i < sizeof(bad_lines) / sizeof(bad_lines[0]); i++) {
        if (parse_lexlink_desc_line(bad_lines[i], &d) == 0) {
            fprintf(stderr, "selftest FAIL: bad line %zu unexpectedly accepted: %s\n",
                    i, bad_lines[i]);
            return 1;
        }
    }

    /* 5. COM2 byte accumulator + overflow rejection + 32-byte binary forwarding */
    int pfd[2];
    if (pipe(pfd) != 0) {
        perror("selftest pipe");
        return 1;
    }
    struct Com2Bridge br;
    com2_bridge_init(&br, pfd[1]);
    com2_bridge_feed_str(&br, "LEXLINK_DESC head=1 width=2560 height=1440 pitch=10240 phys=0x80000000 flags=0\n");
    /* Feed an overlong line (>256 bytes) that must be rejected cleanly */
    for (int i = 0; i < 300; i++) com2_bridge_feed_byte(&br, 'A');
    com2_bridge_feed_byte(&br, '\n');
    /* Feed a malformed line */
    com2_bridge_feed_str(&br, "LEXLINK_DESC head=9 width=640 height=400 pitch=2560 phys=0x1000 flags=0\n");
    /* Feed a valid detach line after the overflow/bad lines */
    com2_bridge_feed_str(&br, "LEXLINK_DESC head=1 width=0 height=0 pitch=0 phys=0x0 flags=2\n");
    close(pfd[1]);

    struct lexlink_head_desc rx[2];
    ssize_t rn = read(pfd[0], rx, sizeof(rx));
    close(pfd[0]);
    if (rn != (ssize_t)sizeof(rx) || br.parsed_ok != 2 || br.fwd_ok != 2 ||
        br.fwd_err != 0 || br.rejected != 2) {
        fprintf(stderr, "selftest FAIL: bridge counts rn=%zd parsed=%llu fwd_ok=%llu fwd_err=%llu rejected=%llu\n",
                rn, (unsigned long long)br.parsed_ok, (unsigned long long)br.fwd_ok,
                (unsigned long long)br.fwd_err, (unsigned long long)br.rejected);
        return 1;
    }
    if (rx[0].head_idx != 1 || rx[0].width != 2560 || rx[0].height != 1440 ||
        rx[0].pitch != 10240 || rx[0].host_phys_base != 0x80000000ULL || rx[0].flags != 0 ||
        rx[1].head_idx != 1 || rx[1].width != 0 || rx[1].flags != LEXLINK_FLAG_DETACH) {
        fprintf(stderr, "selftest FAIL: forwarded binary descriptors corrupted\n");
        return 1;
    }

    /* 5b. With lexlink_fd == -1, parsed_ok increments but fwd_ok stays 0 */
    struct Com2Bridge br_nofd;
    com2_bridge_init(&br_nofd, -1);
    com2_bridge_feed_str(&br_nofd, "LEXLINK_DESC head=1 width=640 height=400 pitch=2560 phys=0x1000 flags=0\n");
    if (br_nofd.parsed_ok != 1 || br_nofd.fwd_ok != 0 || br_nofd.rejected != 0) {
        fprintf(stderr, "selftest FAIL: no-fd bridge counted fwd_ok=%llu\n",
                (unsigned long long)br_nofd.fwd_ok);
        return 1;
    }

    /* 6. VFIO BDF validation */
    if (validate_vfio_bdf("03:00.0") != 0 || validate_vfio_bdf("0000:c1:00.0") != 0 ||
        validate_vfio_bdf("zz:00.0") == 0 || validate_vfio_bdf("00:00.8") == 0 ||
        validate_vfio_bdf("bad") == 0) {
        fprintf(stderr, "selftest FAIL: validate_vfio_bdf\n");
        return 1;
    }

    /* 7. Linux bzImage header parser + init_size top-of-RAM initrd placement */
    uint8_t fake_bz[4096];
    memset(fake_bz, 0, sizeof(fake_bz));
    fake_bz[0x1f1] = 4;          /* setup_sects = 4 -> setup_bytes = 2560 */
    fake_bz[0x1fe] = 0x55;
    fake_bz[0x1ff] = 0xaa;
    fake_bz[0x201] = 0x66;
    memcpy(fake_bz + 0x202, "HdrS", 4);
    wr_le16(fake_bz + 0x206, 0x020f); /* protocol 2.15 */
    fake_bz[0x211] = 0x01;            /* LOADED_HIGH */
    wr_le32(fake_bz + 0x22c, 0x7fffffffu);
    wr_le32(fake_bz + 0x230, 0x200000u);
    wr_le16(fake_bz + 0x236, 0x0001u); /* XLF_KERNEL_64 */
    wr_le32(fake_bz + 0x260, 0x300000u); /* init_size = 3 MiB > payload_size */
    memset(fake_bz + 2560, 0x90, sizeof(fake_bz) - 2560);

    struct LinuxBzImageInfo hdr;
    if (parse_bzimage_header(fake_bz, sizeof(fake_bz), &hdr) != 0 ||
        hdr.setup_bytes != 2560 || hdr.payload_size != (sizeof(fake_bz) - 2560) ||
        hdr.protocol_ver != 0x020f || hdr.init_size != 0x300000u) {
        fprintf(stderr, "selftest FAIL: parse_bzimage_header valid\n");
        return 1;
    }

    /* Reject truncated payload < LPAR_ENTRY64_OFFSET (0x200) */
    if (parse_bzimage_header(fake_bz, 2560 + 0x100, &hdr) == 0) {
        fprintf(stderr, "selftest FAIL: parse_bzimage_header accepted payload < 0x200\n");
        return 1;
    }

    uint8_t bad_bz[4096];
    memcpy(bad_bz, fake_bz, sizeof(bad_bz));
    bad_bz[0x202] = 'X';
    if (parse_bzimage_header(bad_bz, sizeof(bad_bz), &hdr) == 0) {
        fprintf(stderr, "selftest FAIL: parse_bzimage_header accepted bad magic\n");
        return 1;
    }

    const size_t test_ram_sz = 8u * 1024u * 1024u;
    uint8_t *test_ram = mmap(NULL, test_ram_sz, PROT_READ | PROT_WRITE,
                             MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (test_ram == MAP_FAILED) {
        perror("selftest mmap");
        return 1;
    }
    const uint8_t fake_initrd[] = "070701FAKEINITRD";
    uint64_t entry_gpa = 0, bp_gpa = 0;
    const char *test_cmd = "console=ttyS0 lexlpar.host_phys_base=0x10000000";
    if (load_linux_lpar_image(test_ram, test_ram_sz, fake_bz, sizeof(fake_bz),
                              fake_initrd, sizeof(fake_initrd), test_cmd,
                              &entry_gpa, &bp_gpa) != 0) {
        fprintf(stderr, "selftest FAIL: load_linux_lpar_image\n");
        munmap(test_ram, test_ram_sz);
        return 1;
    }
    uint8_t *bp = test_ram + bp_gpa;
    uint32_t rd_img = rd_le32(bp + 0x218);
    uint32_t rd_sz = rd_le32(bp + 0x21c);
    uint32_t cmd_ptr = rd_le32(bp + 0x228);
    uint32_t expected_rd_img = (uint32_t)((test_ram_sz - sizeof(fake_initrd)) & ~0xfffu);
    uint64_t min_rd_gpa = align_up_u64(LPAR_KERNEL_GPA + (uint64_t)hdr.init_size, 0x1000ULL);
    if (entry_gpa != LPAR_KERNEL_GPA + LPAR_ENTRY64_OFFSET ||
        bp_gpa != LPAR_BOOT_PARAMS_GPA ||
        rd_sz != sizeof(fake_initrd) ||
        (rd_img & 0xfffu) != 0 ||
        rd_img != expected_rd_img ||
        (uint64_t)rd_img < min_rd_gpa ||
        memcmp(test_ram + rd_img, fake_initrd, sizeof(fake_initrd)) != 0 ||
        cmd_ptr != LPAR_CMDLINE_GPA ||
        strcmp((const char *)(test_ram + cmd_ptr), test_cmd) != 0 ||
        bp[0x1e8] != 2) {
        fprintf(stderr, "selftest FAIL: boot_params fields mismatch (rd_img=0x%x expected=0x%x min=0x%llx)\n",
                rd_img, expected_rd_img, (unsigned long long)min_rd_gpa);
        munmap(test_ram, test_ram_sz);
        return 1;
    }

    /* Verify oversized init_size colliding with initrd is rejected */
    uint8_t tight_bz[4096];
    memcpy(tight_bz, fake_bz, sizeof(tight_bz));
    wr_le32(tight_bz + 0x260, (uint32_t)(test_ram_sz - LPAR_KERNEL_GPA));
    if (load_linux_lpar_image(test_ram, test_ram_sz, tight_bz, sizeof(tight_bz),
                              fake_initrd, sizeof(fake_initrd), test_cmd,
                              &entry_gpa, &bp_gpa) == 0) {
        fprintf(stderr, "selftest FAIL: load_linux_lpar_image accepted init_size colliding with initrd\n");
        munmap(test_ram, test_ram_sz);
        return 1;
    }
    munmap(test_ram, test_ram_sz);

    printf("LEXVMM_BRIDGE_SELFTEST_PASS com2_fwd=2 com2_rejected=2 bzimage_proto=0x%04x init_size=0x%x initrd_gpa=0x%x entry=0x%llx\n",
           hdr.protocol_ver, hdr.init_size, rd_img, (unsigned long long)entry_gpa);
    fflush(stdout);
    return 0;
}

static uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static int cmp_u64(const void *a, const void *b) {
    uint64_t va = *(const uint64_t *)a;
    uint64_t vb = *(const uint64_t *)b;
    if (va < vb) return -1;
    if (va > vb) return 1;
    return 0;
}

static const uint8_t GUEST_MICROKERNEL[] = {
    0xbe, 0x00, 0x80, 0x01, 0x00,
    0xb9, 0x12, 0x00, 0x00, 0x00,
    0x66, 0xba, 0xf8, 0x03,
    0xac,
    0xee,
    0xff, 0xc9,
    0x75, 0xfa,
    0x41, 0xbc, 0x01, 0x00, 0x00, 0x00,
    0x41, 0xbd, 0x00, 0x00, 0x02, 0x00,
    0x49, 0xbe, 0x00, 0x00, 0x34, 0x12, 0xbe, 0xba, 0xfe, 0xca,
    0x49, 0xbf, 0x00, 0x00, 0x00, 0x00, 0x5a, 0x5a, 0xa5, 0xa5,
    0x45, 0x89, 0x65, 0x00,
    0x4c, 0x89, 0xe0,
    0x48, 0xc1, 0xe0, 0x20,
    0x4c, 0x31, 0xf0,
    0x4c, 0x01, 0xe0,
    0x49, 0x89, 0x45, 0x08,
    0x48, 0x89, 0xc3,
    0x0f, 0x01, 0xd9,
    0x41, 0x8b, 0x45, 0x04,
    0x44, 0x39, 0xe0,
    0x75, 0x22,
    0x4c, 0x31, 0xfb,
    0x4c, 0x01, 0xe3,
    0x49, 0x39, 0x5d, 0x10,
    0x75, 0x16,
    0x41, 0xff, 0xc4,
    0x41, 0x83, 0xfc, 0x64,
    0x7e, 0xc7,
    0x48, 0xc7, 0xc3, 0x00, 0x00, 0x00, 0x20,
    0x48, 0x8b, 0x03,
    0x31, 0xc0,
    0xf4,
    0xb8, 0xad, 0xde, 0x00, 0x00,
    0xf4
};

static int run_gate46_selftest(void) {
    uint8_t *ram = mmap(NULL, GUEST_RAM_BYTES, PROT_READ | PROT_WRITE,
                        MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (ram == MAP_FAILED) {
        perror("mmap guest ram");
        return 1;
    }
    for (size_t off = 0; off < GUEST_RAM_BYTES; off += 4096) {
        ram[off] = 0;
    }

    uint64_t *pml4 = (uint64_t *)(ram + GUEST_PML4_GPA);
    uint64_t *pdpt = (uint64_t *)(ram + GUEST_PDPT_GPA);
    uint64_t *pd   = (uint64_t *)(ram + GUEST_PD_GPA);
    pml4[0] = GUEST_PDPT_GPA | 0x07ULL;
    pdpt[0] = GUEST_PD_GPA | 0x07ULL;
    pd[0]   = 0x00000000ULL | 0x83ULL;
    pd[256] = GUEST_FAULT_GPA | 0x83ULL;

    const char *hello = "LEXVM_GUEST_HELLO\n";
    memcpy(ram + GUEST_MSG_GPA, hello, strlen(hello));
    memcpy(ram + GUEST_CODE_GPA, GUEST_MICROKERNEL, sizeof(GUEST_MICROKERNEL));

    long vm_id = lexvm_create();
    if (vm_id < 0) {
        fprintf(stderr, "lexvmm: lexvm_create failed rc=%ld\n", vm_id);
        return 1;
    }
    long mrc = lexvm_map_mem(vm_id, (uint64_t)(uintptr_t)ram, 0, GUEST_RAM_BYTES / 4096);
    if (mrc != 0) {
        fprintf(stderr, "lexvmm: lexvm_map_mem failed rc=%ld\n", mrc);
        return 1;
    }

    struct LexVmRunState st;
    memset(&st, 0, sizeof(st));
    st.rip = GUEST_CODE_GPA;
    st.rsp = GUEST_RSP_GPA;
    st.rflags = 0x2;
    st.cr3 = GUEST_PML4_GPA;

    struct LexLinkRing *ll = (struct LexLinkRing *)(ram + GUEST_RING_GPA);
    char serial_buf[128];
    size_t serial_len = 0;
    uint64_t ll_ops = 0;
    uint64_t ll_lat_ns[100];
    uint64_t npf_caught = 0;
    uint64_t vmexits = 0;
    int halted = 0;

    for (int iter = 0; iter < 512 && !halted; iter++) {
        uint64_t t0 = now_ns();
        long rrc = lexvm_run(vm_id, &st);
        uint64_t dt = now_ns() - t0;
        if (rrc != 0) {
            fprintf(stderr, "lexvmm: lexvm_run failed rc=%ld\n", rrc);
            return 1;
        }
        vmexits++;

        if (st.exitCode == VMEXIT_INTR) {
            continue;
        } else if (st.exitCode == VMEXIT_PAUSE) {
            st.rip = (st.nRip > st.rip) ? st.nRip : (st.rip + 2);
        } else if (st.exitCode == VMEXIT_IOIO) {
            uint16_t port = (uint16_t)(st.exitInfo1 >> 16);
            int is_in = (int)(st.exitInfo1 & 1ULL);
            if (!is_in && port == 0x03f8 && serial_len + 1 < sizeof(serial_buf)) {
                char ch = (char)(st.rax & 0xffULL);
                if (ch != '\n') {
                    serial_buf[serial_len++] = ch;
                    serial_buf[serial_len] = '\0';
                }
            }
            st.rip = (st.nRip > st.rip) ? st.nRip : (st.rip + 1);
        } else if (st.exitCode == VMEXIT_VMMCALL) {
            uint32_t seq = ll->req_seq;
            uint64_t payload = ll->req_payload;
            ll->resp_checksum = (payload ^ 0xa5a55a5a00000000ULL) + (uint64_t)seq;
            __asm__ volatile("" ::: "memory");
            ll->resp_seq = seq;
            if (ll_ops < 100) {
                ll_lat_ns[ll_ops] = dt;
            }
            ll_ops++;
            st.rip = (st.nRip > st.rip) ? st.nRip : (st.rip + 3);
        } else if (st.exitCode == VMEXIT_NPF) {
            if (st.exitInfo2 != GUEST_FAULT_GPA) {
                fprintf(stderr, "lexvmm: unexpected NPF exitInfo2=0x%llx\n",
                        (unsigned long long)st.exitInfo2);
                return 1;
            }
            npf_caught++;
            st.rip = (st.nRip > st.rip) ? st.nRip : (st.rip + 3);
        } else if (st.exitCode == VMEXIT_HLT) {
            if (st.rax != 0) {
                fprintf(stderr, "lexvmm: guest HLT with error rax=0x%llx\n",
                        (unsigned long long)st.rax);
                return 1;
            }
            halted = 1;
        } else {
            fprintf(stderr, "lexvmm: unexpected VMEXIT code=0x%llx info1=0x%llx info2=0x%llx rip=0x%llx\n",
                    (unsigned long long)st.exitCode,
                    (unsigned long long)st.exitInfo1,
                    (unsigned long long)st.exitInfo2,
                    (unsigned long long)st.rip);
            return 1;
        }
    }

    if (!halted || strcmp(serial_buf, "LEXVM_GUEST_HELLO") != 0 || ll_ops != 100 || npf_caught != 1) {
        fprintf(stderr, "lexvmm: verification failed halted=%d serial='%s' ll_ops=%llu npf=%llu\n",
                halted, serial_buf, (unsigned long long)ll_ops, (unsigned long long)npf_caught);
        return 1;
    }

    if (lexvm_destroy(vm_id) != 0) {
        fprintf(stderr, "lexvmm: lexvm_destroy failed\n");
        return 1;
    }
    munmap(ram, GUEST_RAM_BYTES);

    qsort(ll_lat_ns, 100, sizeof(uint64_t), cmp_u64);
    uint64_t sum_ns = 0;
    for (int i = 0; i < 100; i++) sum_ns += ll_lat_ns[i];
    uint64_t p50_us = ll_lat_ns[50] / 1000ULL;
    uint64_t avg_us = (sum_ns / 100ULL) / 1000ULL;

    int pfd[2];
    if (pipe(pfd) != 0) {
        perror("pipe");
        return 1;
    }
    pid_t child = fork();
    if (child < 0) {
        perror("fork");
        return 1;
    }
    if (child == 0) {
        close(pfd[0]);
        uint8_t *cram = mmap(NULL, 65536, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (cram == MAP_FAILED) _exit(2);
        for (size_t off = 0; off < 65536; off += 4096) cram[off] = 0x5a;
        long cvm = lexvm_create();
        if (cvm < 0) _exit(3);
        if (lexvm_map_mem(cvm, (uint64_t)(uintptr_t)cram, 0, 16) != 0) _exit(4);
        char b = 'R';
        if (write(pfd[1], &b, 1) != 1) _exit(5);
        for (;;) sleep(10);
    }
    close(pfd[1]);
    char sync_b = 0;
    if (read(pfd[0], &sync_b, 1) != 1 || sync_b != 'R') {
        fprintf(stderr, "lexvmm: child sync failed\n");
        kill(child, SIGKILL);
        waitpid(child, NULL, 0);
        return 1;
    }
    close(pfd[0]);
    if (kill(child, SIGKILL) != 0) {
        perror("kill SIGKILL");
        return 1;
    }
    int status = 0;
    if (waitpid(child, &status, 0) != child || !WIFSIGNALED(status) || WTERMSIG(status) != SIGKILL) {
        fprintf(stderr, "lexvmm: child waitpid status=0x%x\n", status);
        return 1;
    }

    int pkfd = open("/proc/lexkernel", O_RDONLY);
    if (pkfd >= 0) {
        char pbuf[1024];
        ssize_t n = read(pkfd, pbuf, sizeof(pbuf) - 1);
        close(pkfd);
        if (n > 0) {
            pbuf[n] = '\0';
            printf("[lexvmm] proc_lexkernel: %s", pbuf);
        }
    }

    printf("LEXVM_PASS guest_serial=\"%s\" lexlink_ops=%llu p50_us=%llu avg_us=%llu npf_caught=%llu vmexits=%llu kill_reclaim=1\n",
           serial_buf,
           (unsigned long long)ll_ops,
           (unsigned long long)p50_us,
           (unsigned long long)avg_us,
           (unsigned long long)npf_caught,
           (unsigned long long)vmexits);
    fflush(stdout);
    return 0;
}

static int parse_qos_arg(const char *s, int *out) {
    if (strcmp(s, "critical") == 0) { *out = QOS_CRITICAL_SYS; return 0; }
    if (strcmp(s, "sla") == 0 || strcmp(s, "latency-sla") == 0) { *out = QOS_LATENCY_SLA; return 0; }
    if (strcmp(s, "interactive") == 0) { *out = QOS_INTERACTIVE; return 0; }
    if (strcmp(s, "batch") == 0 || strcmp(s, "batch-bg") == 0) { *out = QOS_BATCH_BG; return 0; }
    return -1;
}

static void print_usage(void) {
    printf("usage:\n"
           "  lexvmm                                   # Gate 46 SVM self-test\n"
           "  lexvmm --selftest-bridge | --parse-test  # COM2 LexLink & bzImage self-test\n"
           "  lexvmm --lpar [--qos batch-bg|sla|critical|interactive]\n"
           "                --kernel <path> --initrd <path>\n"
           "                [--vfio-bdf <bdf>] [--lexlink <path>] [--dry-run]\n");
}

int main(int argc, char **argv) {
    if (argc == 1) {
        return run_gate46_selftest();
    }

    int is_lpar = 0;
    int do_selftest = 0;
    struct LparConfig cfg;
    memset(&cfg, 0, sizeof(cfg));
    cfg.qos_code = QOS_BATCH_BG;

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--lpar") == 0) {
            is_lpar = 1;
        } else if (strcmp(argv[i], "--selftest-bridge") == 0 ||
                   strcmp(argv[i], "--parse-test") == 0) {
            do_selftest = 1;
        } else if (strcmp(argv[i], "--dry-run") == 0) {
            cfg.dry_run = 1;
        } else if (strcmp(argv[i], "--qos") == 0) {
            if (i + 1 >= argc) {
                fprintf(stderr, "lexvmm: --qos requires a class\n");
                return 2;
            }
            if (parse_qos_arg(argv[++i], &cfg.qos_code) != 0) {
                fprintf(stderr, "lexvmm: invalid --qos '%s'\n", argv[i]);
                return 2;
            }
        } else if (strcmp(argv[i], "--kernel") == 0) {
            if (i + 1 >= argc) {
                fprintf(stderr, "lexvmm: --kernel requires PATH\n");
                return 2;
            }
            cfg.kernel_path = argv[++i];
        } else if (strcmp(argv[i], "--initrd") == 0) {
            if (i + 1 >= argc) {
                fprintf(stderr, "lexvmm: --initrd requires PATH\n");
                return 2;
            }
            cfg.initrd_path = argv[++i];
        } else if (strcmp(argv[i], "--vfio-bdf") == 0) {
            if (i + 1 >= argc) {
                fprintf(stderr, "lexvmm: --vfio-bdf requires BDF\n");
                return 2;
            }
            cfg.vfio_bdf = argv[++i];
        } else if (strcmp(argv[i], "--lexlink") == 0) {
            if (i + 1 >= argc) {
                fprintf(stderr, "lexvmm: --lexlink requires PATH\n");
                return 2;
            }
            cfg.lexlink_path = argv[++i];
        } else if (strcmp(argv[i], "--help") == 0 || strcmp(argv[i], "-h") == 0) {
            print_usage();
            return 0;
        } else {
            fprintf(stderr, "lexvmm: unknown option '%s'\n", argv[i]);
            return 2;
        }
    }

    if (do_selftest) {
        return run_bridge_selftest();
    }
    if (is_lpar) {
        return run_lpar(&cfg);
    }

    print_usage();
    return 2;
}
