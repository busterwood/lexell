/* userspace/lexlogin.c -- Native framebuffer login manager & session launcher for LexOS.
 *
 * Build (static):
 *   musl-gcc -static -O2 -Wall -Wextra -Werror lexlogin.c -o lexlogin
 *
 * Host self-test:
 *   ./lexlogin --selftest
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#ifndef SYS_getrandom
#define SYS_getrandom 318
#endif

#define FBIOGET_VSCREENINFO 0x4600UL
#define FBIOGET_FSCREENINFO 0x4602UL

#define LEX_INPUT_KEY_DOWN 1
#define LEX_MOD_SHIFT      1

struct lex_input_event {
    uint8_t  kind;
    uint8_t  mods;
    uint16_t code;
    int32_t  x_or_cp;
    int32_t  y_or_wheel;
    uint32_t msec;
};

struct passwd_entry {
    char     name[64];
    uint32_t uid;
    uint32_t gid;
    char     home[256];
    char     shell[256];
};

static volatile sig_atomic_t g_stop = 0;
static volatile pid_t        g_child_pid = -1;

static void handle_stop_signal(int sig) {
    (void)sig;
    g_stop = 1;
    pid_t p = g_child_pid;
    if (p > 0) {
        (void)kill(p, SIGTERM);
    }
}

static void secure_wipe(void *ptr, size_t len) {
    volatile uint8_t *p = (volatile uint8_t *)ptr;
    while (len--) {
        *p++ = 0;
    }
}

static int const_time_eq(const uint8_t *a, const uint8_t *b, size_t len) {
    volatile uint8_t diff = 0;
    for (size_t i = 0; i < len; i++) {
        diff |= (uint8_t)(a[i] ^ b[i]);
    }
    return diff == 0;
}

/* =========================================================================
 * Pure-C SHA-256, HMAC-SHA256, and PBKDF2-HMAC-SHA256 (FIPS 180-4 / RFC 2898)
 * ========================================================================= */

struct sha256_ctx {
    uint32_t h[8];
    uint64_t total_len;
    uint8_t  buf[64];
    size_t   buf_len;
};

static const uint32_t SHA256_K[64] = {
    0x428a2f98u, 0x71374491u, 0xb5c0fbcfu, 0xe9b5dba5u,
    0x3956c25bu, 0x59f111f1u, 0x923f82a4u, 0xab1c5ed5u,
    0xd807aa98u, 0x12835b01u, 0x243185beu, 0x550c7dc3u,
    0x72be5d74u, 0x80deb1feu, 0x9bdc06a7u, 0xc19bf174u,
    0xe49b69c1u, 0xefbe4786u, 0x0fc19dc6u, 0x240ca1ccu,
    0x2de92c6fu, 0x4a7484aau, 0x5cb0a9dcu, 0x76f988dau,
    0x983e5152u, 0xa831c66du, 0xb00327c8u, 0xbf597fc7u,
    0xc6e00bf3u, 0xd5a79147u, 0x06ca6351u, 0x14292967u,
    0x27b70a85u, 0x2e1b2138u, 0x4d2c6dfcu, 0x53380d13u,
    0x650a7354u, 0x766a0abbu, 0x81c2c92eu, 0x92722c85u,
    0xa2bfe8a1u, 0xa81a664bu, 0xc24b8b70u, 0xc76c51a3u,
    0xd192e819u, 0xd6990624u, 0xf40e3585u, 0x106aa070u,
    0x19a4c116u, 0x1e376c08u, 0x2748774cu, 0x34b0bcb5u,
    0x391c0cb3u, 0x4ed8aa4au, 0x5b9cca4fu, 0x682e6ff3u,
    0x748f82eeu, 0x78a5636fu, 0x84c87814u, 0x8cc70208u,
    0x90befffau, 0xa4506cebu, 0xbef9a3f7u, 0xc67178f2u,
};

static inline uint32_t rotr32(uint32_t x, unsigned n) {
    return (x >> n) | (x << (32u - n));
}

static inline uint32_t load_be32(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) |
           ((uint32_t)p[2] << 8)  | ((uint32_t)p[3]);
}

static inline void store_be32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v >> 24);
    p[1] = (uint8_t)(v >> 16);
    p[2] = (uint8_t)(v >> 8);
    p[3] = (uint8_t)(v);
}

static void sha256_init(struct sha256_ctx *c) {
    c->h[0] = 0x6a09e667u;
    c->h[1] = 0xbb67ae85u;
    c->h[2] = 0x3c6ef372u;
    c->h[3] = 0xa54ff53au;
    c->h[4] = 0x510e527fu;
    c->h[5] = 0x9b05688cu;
    c->h[6] = 0x1f83d9abu;
    c->h[7] = 0x5be0cd19u;
    c->total_len = 0;
    c->buf_len = 0;
}

static void sha256_compress(struct sha256_ctx *c, const uint8_t block[64]) {
    uint32_t w[64];
    for (int i = 0; i < 16; i++) {
        w[i] = load_be32(block + i * 4);
    }
    for (int i = 16; i < 64; i++) {
        uint32_t s0 = rotr32(w[i - 15], 7) ^ rotr32(w[i - 15], 18) ^ (w[i - 15] >> 3);
        uint32_t s1 = rotr32(w[i - 2], 17) ^ rotr32(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }
    uint32_t a = c->h[0], b = c->h[1], cc = c->h[2], d = c->h[3];
    uint32_t e = c->h[4], f = c->h[5], g = c->h[6], h = c->h[7];
    for (int i = 0; i < 64; i++) {
        uint32_t S1 = rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25);
        uint32_t ch = (e & f) ^ ((~e) & g);
        uint32_t temp1 = h + S1 + ch + SHA256_K[i] + w[i];
        uint32_t S0 = rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22);
        uint32_t maj = (a & b) ^ (a & cc) ^ (b & cc);
        uint32_t temp2 = S0 + maj;

        h = g;
        g = f;
        f = e;
        e = d + temp1;
        d = cc;
        cc = b;
        b = a;
        a = temp1 + temp2;
    }
    c->h[0] += a; c->h[1] += b; c->h[2] += cc; c->h[3] += d;
    c->h[4] += e; c->h[5] += f; c->h[6] += g;  c->h[7] += h;
}

static void sha256_update(struct sha256_ctx *c, const uint8_t *data, size_t len) {
    c->total_len += (uint64_t)len;
    size_t off = 0;
    if (c->buf_len > 0) {
        size_t take = 64 - c->buf_len;
        if (take > len) take = len;
        memcpy(c->buf + c->buf_len, data, take);
        c->buf_len += take;
        off += take;
        if (c->buf_len == 64) {
            sha256_compress(c, c->buf);
            c->buf_len = 0;
        }
    }
    while (off + 64 <= len) {
        sha256_compress(c, data + off);
        off += 64;
    }
    if (off < len) {
        memcpy(c->buf, data + off, len - off);
        c->buf_len = len - off;
    }
}

static void sha256_final(struct sha256_ctx *c, uint8_t out[32]) {
    uint64_t bit_len = c->total_len * 8u;
    c->buf[c->buf_len++] = 0x80u;
    if (c->buf_len > 56) {
        memset(c->buf + c->buf_len, 0, 64 - c->buf_len);
        sha256_compress(c, c->buf);
        c->buf_len = 0;
    }
    memset(c->buf + c->buf_len, 0, 56 - c->buf_len);
    for (int i = 0; i < 8; i++) {
        c->buf[56 + i] = (uint8_t)(bit_len >> (56 - i * 8));
    }
    sha256_compress(c, c->buf);
    for (int i = 0; i < 8; i++) {
        store_be32(out + i * 4, c->h[i]);
    }
    secure_wipe(c, sizeof(*c));
}

static void sha256(const uint8_t *data, size_t len, uint8_t out[32]) {
    struct sha256_ctx c;
    sha256_init(&c);
    sha256_update(&c, data, len);
    sha256_final(&c, out);
}

static void hmac_sha256(const uint8_t *key, size_t key_len,
                        const uint8_t *msg, size_t msg_len,
                        uint8_t out[32]) {
    uint8_t kblock[64];
    uint8_t ipad[64], opad[64];
    uint8_t inner[32];
    memset(kblock, 0, sizeof(kblock));
    if (key_len > 64) {
        sha256(key, key_len, kblock);
    } else if (key_len > 0) {
        memcpy(kblock, key, key_len);
    }
    for (int i = 0; i < 64; i++) {
        ipad[i] = (uint8_t)(kblock[i] ^ 0x36u);
        opad[i] = (uint8_t)(kblock[i] ^ 0x5cu);
    }
    struct sha256_ctx c;
    sha256_init(&c);
    sha256_update(&c, ipad, 64);
    sha256_update(&c, msg, msg_len);
    sha256_final(&c, inner);

    sha256_init(&c);
    sha256_update(&c, opad, 64);
    sha256_update(&c, inner, 32);
    sha256_final(&c, out);

    secure_wipe(kblock, sizeof(kblock));
    secure_wipe(ipad, sizeof(ipad));
    secure_wipe(opad, sizeof(opad));
    secure_wipe(inner, sizeof(inner));
}

static void pbkdf2_hmac_sha256_32(const uint8_t *pass, size_t pass_len,
                                  const uint8_t *salt, size_t salt_len,
                                  uint32_t iters, uint8_t out[32]) {
    /* Pre-hash ipad/opad key state once so inner iterations are fast. */
    uint8_t kblock[64];
    uint8_t ipad[64], opad[64];
    memset(kblock, 0, sizeof(kblock));
    if (pass_len > 64) {
        sha256(pass, pass_len, kblock);
    } else if (pass_len > 0) {
        memcpy(kblock, pass, pass_len);
    }
    for (int i = 0; i < 64; i++) {
        ipad[i] = (uint8_t)(kblock[i] ^ 0x36u);
        opad[i] = (uint8_t)(kblock[i] ^ 0x5cu);
    }
    struct sha256_ctx ictx_base, octx_base;
    sha256_init(&ictx_base);
    sha256_update(&ictx_base, ipad, 64);
    sha256_init(&octx_base);
    sha256_update(&octx_base, opad, 64);

    uint8_t u[32], acc[32], inner[32];
    uint8_t ctr[4] = {0, 0, 0, 1};

    struct sha256_ctx ic = ictx_base;
    sha256_update(&ic, salt, salt_len);
    sha256_update(&ic, ctr, 4);
    sha256_final(&ic, inner);

    struct sha256_ctx oc = octx_base;
    sha256_update(&oc, inner, 32);
    sha256_final(&oc, u);

    memcpy(acc, u, 32);
    for (uint32_t it = 1; it < iters; it++) {
        ic = ictx_base;
        sha256_update(&ic, u, 32);
        sha256_final(&ic, inner);
        oc = octx_base;
        sha256_update(&oc, inner, 32);
        sha256_final(&oc, u);
        for (int j = 0; j < 32; j++) {
            acc[j] ^= u[j];
        }
    }
    memcpy(out, acc, 32);

    secure_wipe(kblock, sizeof(kblock));
    secure_wipe(ipad, sizeof(ipad));
    secure_wipe(opad, sizeof(opad));
    secure_wipe(&ictx_base, sizeof(ictx_base));
    secure_wipe(&octx_base, sizeof(octx_base));
    secure_wipe(u, sizeof(u));
    secure_wipe(acc, sizeof(acc));
    secure_wipe(inner, sizeof(inner));
}

static int hex_nibble(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static int hex_decode(const char *hex, size_t hex_len, uint8_t *out, size_t max_out) {
    if ((hex_len & 1u) != 0) return -1;
    size_t n = hex_len / 2;
    if (n > max_out) return -1;
    for (size_t i = 0; i < n; i++) {
        int hi = hex_nibble(hex[i * 2]);
        int lo = hex_nibble(hex[i * 2 + 1]);
        if (hi < 0 || lo < 0) return -1;
        out[i] = (uint8_t)((hi << 4) | lo);
    }
    return (int)n;
}

static void hex_encode(const uint8_t *in, size_t len, char *out) {
    static const char HEX[] = "0123456789abcdef";
    for (size_t i = 0; i < len; i++) {
        out[i * 2]     = HEX[in[i] >> 4];
        out[i * 2 + 1] = HEX[in[i] & 0x0fu];
    }
    out[len * 2] = '\0';
}

static int parse_strict_u32(const char *s, uint32_t min_v, uint32_t max_v, uint32_t *out) {
    if (!s || !s[0]) return -1;
    uint64_t val = 0;
    for (size_t i = 0; s[i]; i++) {
        unsigned char c = (unsigned char)s[i];
        if (c < '0' || c > '9') return -1;
        val = val * 10u + (uint64_t)(c - '0');
        if (val > (uint64_t)max_v) return -1;
    }
    if (val < (uint64_t)min_v || val > (uint64_t)max_v) return -1;
    *out = (uint32_t)val;
    return 0;
}

/* Verify password against "$lexpbkdf2$<iters>$<salt_hex>$<hash_hex>" in constant time. */
static int verify_shadow_hash(const char *password, const char *hash_field) {
    const char *prefix = "$lexpbkdf2$";
    size_t plen = strlen(prefix);
    if (!password || !hash_field || strncmp(hash_field, prefix, plen) != 0) {
        return 0;
    }
    const char *p = hash_field + plen;
    const char *d1 = strchr(p, '$');
    if (!d1 || d1 == p) return 0;
    const char *d2 = strchr(d1 + 1, '$');
    if (!d2 || d2 == d1 + 1) return 0;
    const char *hash_hex = d2 + 1;
    if (strchr(hash_hex, '$') != NULL) return 0;

    char itbuf[16];
    size_t itlen = (size_t)(d1 - p);
    if (itlen == 0 || itlen >= sizeof(itbuf)) return 0;
    memcpy(itbuf, p, itlen);
    itbuf[itlen] = '\0';
    uint32_t iters_u32 = 0;
    if (parse_strict_u32(itbuf, 1u, 1000000u, &iters_u32) != 0) return 0;

    uint8_t salt[64];
    int salt_len = hex_decode(d1 + 1, (size_t)(d2 - (d1 + 1)), salt, sizeof(salt));
    if (salt_len < 8 || salt_len > 64) return 0;

    uint8_t expected[32];
    if (strlen(hash_hex) != 64 || hex_decode(hash_hex, 64, expected, 32) != 32) {
        return 0;
    }

    uint8_t derived[32];
    pbkdf2_hmac_sha256_32((const uint8_t *)password, strlen(password),
                          salt, (size_t)salt_len, iters_u32, derived);
    int ok = const_time_eq(derived, expected, 32);
    secure_wipe(derived, sizeof(derived));
    secure_wipe(expected, sizeof(expected));
    secure_wipe(salt, sizeof(salt));
    return ok;
}

/* =========================================================================
 * Account Database Parsing (/etc/passwd & /etc/shadow)
 * ========================================================================= */

static void sanitize_username(const char *in, char *out, size_t out_sz) {
    if (out_sz == 0) return;
    size_t j = 0;
    for (size_t i = 0; in && in[i] && j + 1 < out_sz; i++) {
        unsigned char c = (unsigned char)in[i];
        if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
            (c >= '0' && c <= '9') || c == '_' || c == '-' || c == '.') {
            out[j++] = (char)c;
        } else {
            out[j++] = '?';
        }
    }
    if (j == 0 && out_sz >= 8) {
        memcpy(out, "(empty)", 8);
    } else {
        out[j] = '\0';
    }
}

static int valid_username(const char *u) {
    if (!u || !u[0]) return 0;
    size_t n = 0;
    for (; u[n]; n++) {
        unsigned char c = (unsigned char)u[n];
        if (n >= 63) return 0;
        if (c < 0x21 || c > 0x7e || c == ':' || c == '/') return 0;
    }
    return 1;
}

static FILE *open_with_fallback(const char *primary, const char *fallback) {
    FILE *f = NULL;
    if (primary && primary[0]) {
        f = fopen(primary, "r");
        if (f) return f;
    }
    if (fallback && fallback[0] && (!primary || strcmp(primary, fallback) != 0)) {
        f = fopen(fallback, "r");
    }
    return f;
}

static int lookup_passwd(const char *path, const char *fallback,
                         const char *user, struct passwd_entry *out) {
    if (!valid_username(user)) return -1;
    FILE *f = open_with_fallback(path, fallback);
    if (!f) return -1;

    char line[1024];
    int found = -1;
    while (fgets(line, sizeof(line), f)) {
        size_t len = strlen(line);
        while (len > 0 && (line[len - 1] == '\n' || line[len - 1] == '\r')) {
            line[--len] = '\0';
        }
        if (len == 0 || line[0] == '#') continue;

        char *fields[7];
        char *p = line;
        int nf = 0;
        while (nf < 7) {
            fields[nf++] = p;
            char *col = strchr(p, ':');
            if (!col) break;
            *col = '\0';
            p = col + 1;
        }
        if (nf < 7) continue;
        if (strcmp(fields[0], user) != 0) continue;

        uint32_t uid = 0, gid = 0;
        if (parse_strict_u32(fields[2], 0u, 65535u, &uid) != 0 ||
            parse_strict_u32(fields[3], 0u, 65535u, &gid) != 0) {
            continue;
        }
        memset(out, 0, sizeof(*out));
        snprintf(out->name, sizeof(out->name), "%s", fields[0]);
        out->uid = uid;
        out->gid = gid;
        snprintf(out->home, sizeof(out->home), "%s", fields[5][0] ? fields[5] : "/");
        snprintf(out->shell, sizeof(out->shell), "%s", fields[6][0] ? fields[6] : "/bin/sh");
        found = 0;
        break;
    }
    fclose(f);
    return found;
}

static int lookup_shadow_hash(const char *path, const char *fallback,
                              const char *user, char *hash_out, size_t hash_sz) {
    if (!valid_username(user) || hash_sz == 0) return -1;
    FILE *f = open_with_fallback(path, fallback);
    if (!f) return -1;

    char line[1024];
    int found = -1;
    while (fgets(line, sizeof(line), f)) {
        size_t len = strlen(line);
        while (len > 0 && (line[len - 1] == '\n' || line[len - 1] == '\r')) {
            line[--len] = '\0';
        }
        if (len == 0 || line[0] == '#') continue;

        char *c1 = strchr(line, ':');
        if (!c1) continue;
        *c1 = '\0';
        if (strcmp(line, user) != 0) continue;

        char *h = c1 + 1;
        char *c2 = strchr(h, ':');
        if (c2) *c2 = '\0';
        if (strlen(h) >= hash_sz) continue;
        strcpy(hash_out, h);
        found = 0;
        break;
    }
    secure_wipe(line, sizeof(line));
    fclose(f);
    return found;
}

static int authenticate_user(const char *passwd_path, const char *shadow_path,
                             const char *user, const char *password,
                             struct passwd_entry *pw_out) {
    char hash_buf[256];
    memset(hash_buf, 0, sizeof(hash_buf));
    int has_pw = (lookup_passwd(passwd_path, "/etc/passwd", user, pw_out) == 0);
    int has_sh = (lookup_shadow_hash(shadow_path, "/etc/shadow", user, hash_buf, sizeof(hash_buf)) == 0);

    int ok = 0;
    if (has_pw && has_sh) {
        ok = verify_shadow_hash(password, hash_buf);
    } else {
        /* Perform dummy PBKDF2 to avoid user-existence timing oracle. */
        static const uint8_t dummy_salt[16] = {
            0x4c, 0x65, 0x78, 0x4f, 0x53, 0x5f, 0x64, 0x75,
            0x6d, 0x6d, 0x79, 0x5f, 0x73, 0x61, 0x6c, 0x74
        };
        uint8_t dummy_dk[32];
        pbkdf2_hmac_sha256_32((const uint8_t *)(password ? password : ""),
                              password ? strlen(password) : 0,
                              dummy_salt, sizeof(dummy_salt), 10000, dummy_dk);
        secure_wipe(dummy_dk, sizeof(dummy_dk));
        ok = 0;
    }
    secure_wipe(hash_buf, sizeof(hash_buf));
    if (!ok) {
        secure_wipe(pw_out, sizeof(*pw_out));
    }
    return ok;
}

/* =========================================================================
 * Embedded 8x8 ASCII Bitmap Font (rendered at 8x16 or 16x16 on framebuffer)
 * ========================================================================= */

static const uint8_t FONT8X8[96][8] = {
    /* 0x20 ' ' */ {0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00},
    /* 0x21 '!' */ {0x18,0x3c,0x3c,0x18,0x18,0x00,0x18,0x00},
    /* 0x22 '"' */ {0x36,0x36,0x14,0x00,0x00,0x00,0x00,0x00},
    /* 0x23 '#' */ {0x36,0x36,0x7f,0x36,0x7f,0x36,0x36,0x00},
    /* 0x24 '$' */ {0x0c,0x3e,0x03,0x1e,0x30,0x1f,0x0c,0x00},
    /* 0x25 '%' */ {0x00,0x63,0x33,0x18,0x0c,0x66,0x63,0x00},
    /* 0x26 '&' */ {0x1c,0x36,0x1c,0x6e,0x3b,0x33,0x6e,0x00},
    /* 0x27 ''' */ {0x18,0x18,0x0c,0x00,0x00,0x00,0x00,0x00},
    /* 0x28 '(' */ {0x18,0x0c,0x06,0x06,0x06,0x0c,0x18,0x00},
    /* 0x29 ')' */ {0x06,0x0c,0x18,0x18,0x18,0x0c,0x06,0x00},
    /* 0x2a '*' */ {0x00,0x66,0x3c,0xff,0x3c,0x66,0x00,0x00},
    /* 0x2b '+' */ {0x00,0x18,0x18,0x7e,0x18,0x18,0x00,0x00},
    /* 0x2c ',' */ {0x00,0x00,0x00,0x00,0x00,0x18,0x18,0x0c},
    /* 0x2d '-' */ {0x00,0x00,0x00,0x7e,0x00,0x00,0x00,0x00},
    /* 0x2e '.' */ {0x00,0x00,0x00,0x00,0x00,0x18,0x18,0x00},
    /* 0x2f '/' */ {0x60,0x30,0x18,0x0c,0x06,0x03,0x01,0x00},
    /* 0x30 '0' */ {0x3e,0x63,0x73,0x7b,0x6f,0x67,0x3e,0x00},
    /* 0x31 '1' */ {0x0c,0x0e,0x0c,0x0c,0x0c,0x0c,0x3f,0x00},
    /* 0x32 '2' */ {0x1e,0x33,0x30,0x1c,0x06,0x33,0x3f,0x00},
    /* 0x33 '3' */ {0x1e,0x33,0x30,0x1c,0x30,0x33,0x1e,0x00},
    /* 0x34 '4' */ {0x38,0x3c,0x36,0x33,0x7f,0x30,0x78,0x00},
    /* 0x35 '5' */ {0x3f,0x03,0x1f,0x30,0x30,0x33,0x1e,0x00},
    /* 0x36 '6' */ {0x1c,0x06,0x03,0x1f,0x33,0x33,0x1e,0x00},
    /* 0x37 '7' */ {0x3f,0x33,0x30,0x18,0x0c,0x0c,0x0c,0x00},
    /* 0x38 '8' */ {0x1e,0x33,0x33,0x1e,0x33,0x33,0x1e,0x00},
    /* 0x39 '9' */ {0x1e,0x33,0x33,0x3e,0x30,0x18,0x0e,0x00},
    /* 0x3a ':' */ {0x00,0x18,0x18,0x00,0x00,0x18,0x18,0x00},
    /* 0x3b ';' */ {0x00,0x18,0x18,0x00,0x00,0x18,0x18,0x0c},
    /* 0x3c '<' */ {0x18,0x0c,0x06,0x03,0x06,0x0c,0x18,0x00},
    /* 0x3d '=' */ {0x00,0x00,0x7e,0x00,0x00,0x7e,0x00,0x00},
    /* 0x3e '>' */ {0x06,0x0c,0x18,0x30,0x18,0x0c,0x06,0x00},
    /* 0x3f '?' */ {0x1e,0x33,0x30,0x18,0x0c,0x00,0x0c,0x00},
    /* 0x40 '@' */ {0x3e,0x63,0x7b,0x7b,0x7b,0x03,0x1e,0x00},
    /* 0x41 'A' */ {0x0c,0x1e,0x33,0x33,0x3f,0x33,0x33,0x00},
    /* 0x42 'B' */ {0x3f,0x66,0x66,0x3e,0x66,0x66,0x3f,0x00},
    /* 0x43 'C' */ {0x3c,0x66,0x03,0x03,0x03,0x66,0x3c,0x00},
    /* 0x44 'D' */ {0x1f,0x36,0x66,0x66,0x66,0x36,0x1f,0x00},
    /* 0x45 'E' */ {0x7f,0x46,0x16,0x1e,0x16,0x46,0x7f,0x00},
    /* 0x46 'F' */ {0x7f,0x46,0x16,0x1e,0x16,0x06,0x0f,0x00},
    /* 0x47 'G' */ {0x3c,0x66,0x03,0x03,0x73,0x66,0x7c,0x00},
    /* 0x48 'H' */ {0x33,0x33,0x33,0x3f,0x33,0x33,0x33,0x00},
    /* 0x49 'I' */ {0x1e,0x0c,0x0c,0x0c,0x0c,0x0c,0x1e,0x00},
    /* 0x4a 'J' */ {0x78,0x30,0x30,0x30,0x33,0x33,0x1e,0x00},
    /* 0x4b 'K' */ {0x67,0x66,0x36,0x1e,0x36,0x66,0x67,0x00},
    /* 0x4c 'L' */ {0x0f,0x06,0x06,0x06,0x46,0x66,0x7f,0x00},
    /* 0x4d 'M' */ {0x63,0x77,0x7f,0x7f,0x6b,0x63,0x63,0x00},
    /* 0x4e 'N' */ {0x63,0x67,0x6f,0x7b,0x73,0x63,0x63,0x00},
    /* 0x4f 'O' */ {0x1c,0x36,0x63,0x63,0x63,0x36,0x1c,0x00},
    /* 0x50 'P' */ {0x3f,0x66,0x66,0x3e,0x06,0x06,0x0f,0x00},
    /* 0x51 'Q' */ {0x1e,0x33,0x33,0x33,0x3b,0x1e,0x38,0x00},
    /* 0x52 'R' */ {0x3f,0x66,0x66,0x3e,0x36,0x66,0x67,0x00},
    /* 0x53 'S' */ {0x1e,0x33,0x07,0x0e,0x38,0x33,0x1e,0x00},
    /* 0x54 'T' */ {0x3f,0x2d,0x0c,0x0c,0x0c,0x0c,0x1e,0x00},
    /* 0x55 'U' */ {0x33,0x33,0x33,0x33,0x33,0x33,0x3f,0x00},
    /* 0x56 'V' */ {0x33,0x33,0x33,0x33,0x33,0x1e,0x0c,0x00},
    /* 0x57 'W' */ {0x63,0x63,0x63,0x6b,0x7f,0x77,0x63,0x00},
    /* 0x58 'X' */ {0x63,0x63,0x36,0x1c,0x1c,0x36,0x63,0x00},
    /* 0x59 'Y' */ {0x33,0x33,0x33,0x1e,0x0c,0x0c,0x1e,0x00},
    /* 0x5a 'Z' */ {0x7f,0x63,0x31,0x18,0x4c,0x66,0x7f,0x00},
    /* 0x5b '[' */ {0x1e,0x06,0x06,0x06,0x06,0x06,0x1e,0x00},
    /* 0x5c '\' */ {0x03,0x06,0x0c,0x18,0x30,0x60,0x40,0x00},
    /* 0x5d ']' */ {0x1e,0x18,0x18,0x18,0x18,0x18,0x1e,0x00},
    /* 0x5e '^' */ {0x08,0x1c,0x36,0x63,0x00,0x00,0x00,0x00},
    /* 0x5f '_' */ {0x00,0x00,0x00,0x00,0x00,0x00,0x00,0xff},
    /* 0x60 '`' */ {0x0c,0x0c,0x18,0x00,0x00,0x00,0x00,0x00},
    /* 0x61 'a' */ {0x00,0x00,0x1e,0x30,0x3e,0x33,0x6e,0x00},
    /* 0x62 'b' */ {0x07,0x06,0x06,0x3e,0x66,0x66,0x3b,0x00},
    /* 0x63 'c' */ {0x00,0x00,0x1e,0x33,0x03,0x33,0x1e,0x00},
    /* 0x64 'd' */ {0x38,0x30,0x30,0x3e,0x33,0x33,0x6e,0x00},
    /* 0x65 'e' */ {0x00,0x00,0x1e,0x33,0x3f,0x03,0x1e,0x00},
    /* 0x66 'f' */ {0x1c,0x36,0x06,0x0f,0x06,0x06,0x0f,0x00},
    /* 0x67 'g' */ {0x00,0x00,0x6e,0x33,0x33,0x3e,0x30,0x1f},
    /* 0x68 'h' */ {0x07,0x06,0x36,0x6e,0x66,0x66,0x67,0x00},
    /* 0x69 'i' */ {0x0c,0x00,0x0e,0x0c,0x0c,0x0c,0x1e,0x00},
    /* 0x6a 'j' */ {0x30,0x00,0x30,0x30,0x30,0x33,0x33,0x1e},
    /* 0x6b 'k' */ {0x07,0x06,0x66,0x36,0x1e,0x36,0x67,0x00},
    /* 0x6c 'l' */ {0x0e,0x0c,0x0c,0x0c,0x0c,0x0c,0x1e,0x00},
    /* 0x6d 'm' */ {0x00,0x00,0x33,0x7f,0x7f,0x6b,0x63,0x00},
    /* 0x6e 'n' */ {0x00,0x00,0x1f,0x33,0x33,0x33,0x33,0x00},
    /* 0x6f 'o' */ {0x00,0x00,0x1e,0x33,0x33,0x33,0x1e,0x00},
    /* 0x70 'p' */ {0x00,0x00,0x3b,0x66,0x66,0x3e,0x06,0x0f},
    /* 0x71 'q' */ {0x00,0x00,0x6e,0x33,0x33,0x3e,0x30,0x78},
    /* 0x72 'r' */ {0x00,0x00,0x3b,0x6e,0x66,0x06,0x0f,0x00},
    /* 0x73 's' */ {0x00,0x00,0x3e,0x03,0x1e,0x30,0x1f,0x00},
    /* 0x74 't' */ {0x08,0x0c,0x3e,0x0c,0x0c,0x2c,0x18,0x00},
    /* 0x75 'u' */ {0x00,0x00,0x33,0x33,0x33,0x33,0x6e,0x00},
    /* 0x76 'v' */ {0x00,0x00,0x33,0x33,0x33,0x1e,0x0c,0x00},
    /* 0x77 'w' */ {0x00,0x00,0x63,0x6b,0x7f,0x7f,0x36,0x00},
    /* 0x78 'x' */ {0x00,0x00,0x63,0x36,0x1c,0x36,0x63,0x00},
    /* 0x79 'y' */ {0x00,0x00,0x33,0x33,0x33,0x3e,0x30,0x1f},
    /* 0x7a 'z' */ {0x00,0x00,0x3f,0x19,0x0c,0x26,0x3f,0x00},
    /* 0x7b '{' */ {0x38,0x0c,0x0c,0x07,0x0c,0x0c,0x38,0x00},
    /* 0x7c '|' */ {0x18,0x18,0x18,0x00,0x18,0x18,0x18,0x00},
    /* 0x7d '}' */ {0x07,0x0c,0x0c,0x38,0x0c,0x0c,0x07,0x00},
    /* 0x7e '~' */ {0x6e,0x3b,0x00,0x00,0x00,0x00,0x00,0x00},
    /* 0x7f     */ {0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00},
};

/* =========================================================================
 * Framebuffer Greeter Renderer
 * ========================================================================= */

struct fb_ctx {
    int      fd;
    uint8_t *mem;
    size_t   map_len;
    int      w;
    int      h;
    uint32_t pitch;
};

static inline uint32_t rgb_to_bgrx(uint32_t rgb) {
    /* LexKernel GOP/BGRX framebuffer: byte0=B, byte1=G, byte2=R, byte3=0. */
    return rgb & 0x00ffffffu;
}

static void fb_fill_rect(struct fb_ctx *fb, int x, int y, int w, int h, uint32_t rgb) {
    if (!fb->mem) return;
    int x0 = x < 0 ? 0 : x;
    int y0 = y < 0 ? 0 : y;
    int x1 = x + w > fb->w ? fb->w : x + w;
    int y1 = y + h > fb->h ? fb->h : y + h;
    uint32_t px = rgb_to_bgrx(rgb);
    for (int py = y0; py < y1; py++) {
        uint32_t *row = (uint32_t *)(fb->mem + (size_t)py * (size_t)fb->pitch);
        for (int pxx = x0; pxx < x1; pxx++) {
            row[pxx] = px;
        }
    }
}

static void fb_stroke_rect(struct fb_ctx *fb, int x, int y, int w, int h, int t, uint32_t rgb) {
    fb_fill_rect(fb, x, y, w, t, rgb);
    fb_fill_rect(fb, x, y + h - t, w, t, rgb);
    fb_fill_rect(fb, x, y, t, h, rgb);
    fb_fill_rect(fb, x + w - t, y, t, h, rgb);
}

static void fb_draw_char(struct fb_ctx *fb, int x, int y, char ch, uint32_t fg, int sx, int sy) {
    unsigned char uc = (unsigned char)ch;
    if (uc < 0x20 || uc > 0x7e) uc = '?';
    const uint8_t *glyph = FONT8X8[uc - 0x20];
    uint32_t px = rgb_to_bgrx(fg);
    for (int row = 0; row < 8; row++) {
        uint8_t bits = glyph[row];
        for (int col = 0; col < 8; col++) {
            if ((bits & (1u << col)) == 0) continue;
            for (int dy = 0; dy < sy; dy++) {
                int py = y + row * sy + dy;
                if (py < 0 || py >= fb->h) continue;
                uint32_t *dst = (uint32_t *)(fb->mem + (size_t)py * (size_t)fb->pitch);
                for (int dx = 0; dx < sx; dx++) {
                    int pxx = x + col * sx + dx;
                    if (pxx >= 0 && pxx < fb->w) {
                        dst[pxx] = px;
                    }
                }
            }
        }
    }
}

static void fb_draw_text(struct fb_ctx *fb, int x, int y, const char *s, uint32_t fg, int sx, int sy) {
    if (!fb->mem || !s) return;
    int cx = x;
    for (size_t i = 0; s[i]; i++) {
        fb_draw_char(fb, cx, y, s[i], fg, sx, sy);
        cx += 8 * sx;
    }
}

static int fb_open(struct fb_ctx *fb, const char *path) {
    memset(fb, 0, sizeof(*fb));
    fb->fd = open(path, O_RDWR | O_CLOEXEC);
    if (fb->fd < 0) return -1;

    uint8_t vinfo[160];
    uint8_t finfo[80];
    memset(vinfo, 0, sizeof(vinfo));
    memset(finfo, 0, sizeof(finfo));
    if (ioctl(fb->fd, FBIOGET_VSCREENINFO, vinfo) != 0) {
        close(fb->fd);
        fb->fd = -1;
        return -1;
    }
    uint32_t w = (uint32_t)vinfo[0] | ((uint32_t)vinfo[1] << 8) |
                 ((uint32_t)vinfo[2] << 16) | ((uint32_t)vinfo[3] << 24);
    uint32_t h = (uint32_t)vinfo[4] | ((uint32_t)vinfo[5] << 8) |
                 ((uint32_t)vinfo[6] << 16) | ((uint32_t)vinfo[7] << 24);
    if (w == 0 || h == 0 || w > 8192 || h > 8192) {
        close(fb->fd);
        fb->fd = -1;
        return -1;
    }
    uint32_t pitch = w * 4u;
    uint32_t smem_len = 0;
    if (ioctl(fb->fd, FBIOGET_FSCREENINFO, finfo) == 0) {
        smem_len = (uint32_t)finfo[24] | ((uint32_t)finfo[25] << 8) |
                   ((uint32_t)finfo[26] << 16) | ((uint32_t)finfo[27] << 24);
        uint32_t p = (uint32_t)finfo[48] | ((uint32_t)finfo[49] << 8) |
                     ((uint32_t)finfo[50] << 16) | ((uint32_t)finfo[51] << 24);
        if (p != 0) {
            if (p < w * 4u || p > w * 8u || (p & 3u) != 0) {
                close(fb->fd);
                fb->fd = -1;
                return -1;
            }
            pitch = p;
        }
    }
    size_t len = (size_t)pitch * (size_t)h;
    if (smem_len > 0 && len > (size_t)smem_len) {
        close(fb->fd);
        fb->fd = -1;
        return -1;
    }
    void *m = mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_SHARED, fb->fd, 0);
    if (m == MAP_FAILED) {
        close(fb->fd);
        fb->fd = -1;
        return -1;
    }
    fb->mem = (uint8_t *)m;
    fb->map_len = len;
    fb->w = (int)w;
    fb->h = (int)h;
    fb->pitch = pitch;
    return 0;
}

static void fb_close(struct fb_ctx *fb) {
    if (fb->mem && fb->map_len > 0) {
        munmap(fb->mem, fb->map_len);
    }
    if (fb->fd >= 0) {
        close(fb->fd);
    }
    fb->mem = NULL;
    fb->map_len = 0;
    fb->fd = -1;
}

static void render_greeter(struct fb_ctx *fb, const char *username, size_t pass_len,
                           int focus_field, const char *status, int is_error) {
    /* Catppuccin Mocha palette */
    const uint32_t COL_BG      = 0x1e1e2eu;
    const uint32_t COL_CARD    = 0x181825u;
    const uint32_t COL_INPUT   = 0x11111bu;
    const uint32_t COL_BORDER  = 0x45475au;
    const uint32_t COL_ACCENT  = 0x89b4fau;
    const uint32_t COL_TEXT    = 0xcdd6f4u;
    const uint32_t COL_SUBTEXT = 0xa6adc8u;
    const uint32_t COL_ERR     = 0xf38ba8u;
    const uint32_t COL_OK      = 0xa6e3a1u;

    fb_fill_rect(fb, 0, 0, fb->w, fb->h, COL_BG);

    int card_w = fb->w < 540 ? fb->w - 32 : 480;
    int card_h = 330;
    int cx = (fb->w - card_w) / 2;
    int cy = (fb->h - card_h) / 2;

    fb_fill_rect(fb, cx, cy, card_w, card_h, COL_CARD);
    fb_stroke_rect(fb, cx, cy, card_w, card_h, 2, COL_ACCENT);

    fb_draw_text(fb, cx + 32, cy + 28, "LexOS Login", COL_ACCENT, 2, 2);
    fb_draw_text(fb, cx + 32, cy + 64, "Sign in to start your desktop session", COL_SUBTEXT, 1, 2);

    /* Username field */
    fb_draw_text(fb, cx + 32, cy + 102, "Username", COL_TEXT, 1, 2);
    int box_x = cx + 32;
    int box_w = card_w - 64;
    int u_y = cy + 124;
    fb_fill_rect(fb, box_x, u_y, box_w, 34, COL_INPUT);
    fb_stroke_rect(fb, box_x, u_y, box_w, 34, 2, focus_field == 0 ? COL_ACCENT : COL_BORDER);
    char udisp[80];
    snprintf(udisp, sizeof(udisp), "%s%s", username, focus_field == 0 ? "_" : "");
    fb_draw_text(fb, box_x + 10, u_y + 9, udisp, COL_TEXT, 1, 2);

    /* Password field */
    fb_draw_text(fb, cx + 32, cy + 172, "Password", COL_TEXT, 1, 2);
    int p_y = cy + 194;
    fb_fill_rect(fb, box_x, p_y, box_w, 34, COL_INPUT);
    fb_stroke_rect(fb, box_x, p_y, box_w, 34, 2, focus_field == 1 ? COL_ACCENT : COL_BORDER);
    char stars[80];
    size_t shown = pass_len < 48 ? pass_len : 48;
    for (size_t i = 0; i < shown; i++) stars[i] = '*';
    if (focus_field == 1 && shown + 1 < sizeof(stars)) {
        stars[shown++] = '_';
    }
    stars[shown] = '\0';
    fb_draw_text(fb, box_x + 10, p_y + 9, stars, COL_TEXT, 1, 2);

    /* Status / error line */
    if (status && status[0]) {
        fb_draw_text(fb, cx + 32, cy + 248, status, is_error ? COL_ERR : COL_OK, 1, 2);
    }

    fb_draw_text(fb, cx + 32, cy + card_h - 32, "Tab: switch field   Enter: submit", COL_SUBTEXT, 1, 2);
}

static char evdev_to_ascii(uint16_t code, int shift) {
    static const char row1[] = "1234567890-=";
    static const char row1_s[] = "!@#$%^&*()_+";
    static const char row2[] = "qwertyuiop[]";
    static const char row2_s[] = "QWERTYUIOP{}";
    static const char row3[] = "asdfghjkl;'`";
    static const char row3_s[] = "ASDFGHJKL:\"~";
    static const char row4[] = "zxcvbnm,./";
    static const char row4_s[] = "ZXCVBNM<>?";

    if (code >= 2 && code <= 13) return shift ? row1_s[code - 2] : row1[code - 2];
    if (code >= 16 && code <= 27) return shift ? row2_s[code - 16] : row2[code - 16];
    if (code >= 30 && code <= 41) return shift ? row3_s[code - 30] : row3[code - 30];
    if (code == 43) return shift ? '|' : '\\';
    if (code >= 44 && code <= 53) return shift ? row4_s[code - 44] : row4[code - 44];
    if (code == 57) return ' ';
    return 0;
}

static void sleep_ms_interruptible(int ms) {
    int left = ms;
    while (left > 0 && !g_stop) {
        int step = left > 50 ? 50 : left;
        struct timespec ts;
        ts.tv_sec = step / 1000;
        ts.tv_nsec = (long)(step % 1000) * 1000000L;
        nanosleep(&ts, NULL);
        left -= step;
    }
}

/* =========================================================================
 * Session Runtime Dir, Token Generation, & Compositor Launch
 * ========================================================================= */

static int read_random_bytes(uint8_t *buf, size_t len) {
    size_t got = 0;
    while (got < len) {
        long r = syscall(SYS_getrandom, buf + got, len - got, 0);
        if (r < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (r == 0) return -1;
        got += (size_t)r;
    }
    return 0;
}

static int ensure_dir_exact(const char *path, mode_t mode, uid_t uid, gid_t gid) {
    if (mkdir(path, mode) != 0 && errno != EEXIST) {
        return -1;
    }
    int dfd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (dfd < 0) return -1;
    struct stat st;
    if (fstat(dfd, &st) != 0 || !S_ISDIR(st.st_mode)) {
        close(dfd);
        return -1;
    }
    if (fchown(dfd, uid, gid) != 0 || fchmod(dfd, mode) != 0) {
        close(dfd);
        return -1;
    }
    if (fstat(dfd, &st) != 0 || !S_ISDIR(st.st_mode) ||
        st.st_uid != uid || st.st_gid != gid ||
        (st.st_mode & 0777) != (mode & 0777)) {
        close(dfd);
        return -1;
    }
    close(dfd);
    return 0;
}

static int write_token_file(const char *path, const char *hex_token, uid_t uid, gid_t gid) {
    (void)unlink(path);
    int fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd < 0) return -1;
    if (fchown(fd, uid, gid) != 0) {
        close(fd);
        (void)unlink(path);
        return -1;
    }
    if (fchmod(fd, 0600) != 0) {
        close(fd);
        (void)unlink(path);
        return -1;
    }
    size_t len = strlen(hex_token);
    size_t off = 0;
    while (off < len) {
        ssize_t w = write(fd, hex_token + off, len - off);
        if (w <= 0) {
            if (w < 0 && errno == EINTR) continue;
            close(fd);
            (void)unlink(path);
            return -1;
        }
        off += (size_t)w;
    }
    if (close(fd) != 0) {
        (void)unlink(path);
        return -1;
    }
    return 0;
}

static void resolve_exec_path(char *out, size_t sz, const char *primary, const char *fallback) {
    if (access(primary, X_OK) == 0) {
        snprintf(out, sz, "%s", primary);
    } else {
        snprintf(out, sz, "%s", fallback);
    }
}

static void resolve_home_dir(const char *raw_home, char *out, size_t sz) {
    struct stat st;
    if (raw_home && raw_home[0] && stat(raw_home, &st) == 0 && S_ISDIR(st.st_mode)) {
        snprintf(out, sz, "%s", raw_home);
        return;
    }
    if (raw_home && raw_home[0] == '/' && strncmp(raw_home, "/mnt/", 5) != 0) {
        char mnt[300];
        snprintf(mnt, sizeof(mnt), "/mnt%s", raw_home);
        if (stat(mnt, &st) == 0 && S_ISDIR(st.st_mode)) {
            snprintf(out, sz, "%s", mnt);
            return;
        }
    }
    snprintf(out, sz, "%s", (raw_home && raw_home[0]) ? raw_home : "/");
}

static void resolve_shell_path(const char *raw_shell, char *out, size_t sz) {
    if (raw_shell && raw_shell[0] && access(raw_shell, X_OK) == 0) {
        snprintf(out, sz, "%s", raw_shell);
        return;
    }
    if (access("/mnt/bin/mini_sh", X_OK) == 0) {
        snprintf(out, sz, "%s", "/mnt/bin/mini_sh");
        return;
    }
    if (access("/mnt/bin/sh", X_OK) == 0) {
        snprintf(out, sz, "%s", "/mnt/bin/sh");
        return;
    }
    snprintf(out, sz, "%s", (raw_shell && raw_shell[0]) ? raw_shell : "/bin/sh");
}

/* =========================================================================
 * Private socketpair Lock Screen Auth Broker (uid=0 parent -> unpriv child)
 * Protocol:
 *   Req: [u8 op=1][u8 passLen (0..127)][u8 passBytes[passLen]]
 *   Rep: [u8 status (0x00=FAIL, 0x01=OK, 0x02=RATE_LIMIT)][u16 backoffMsLE]
 * ========================================================================= */

#define AUTH_BROKER_OP_VERIFY   1u
#define AUTH_BROKER_FAIL        0u
#define AUTH_BROKER_OK          1u
#define AUTH_BROKER_RATE_LIMIT  2u
#define AUTH_BROKER_MAX_PASS    127u

struct auth_broker {
    int      fd;
    uint8_t  rxbuf[130];
    size_t   rxlen;
    uint32_t fail_count;
    uint64_t cooldown_until_ms;
};

static uint64_t monotonic_ms(void) {
    struct timespec ts;
    memset(&ts, 0, sizeof(ts));
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        return 0;
    }
    return (uint64_t)ts.tv_sec * 1000u + (uint64_t)(ts.tv_nsec / 1000000L);
}

static void auth_broker_init(struct auth_broker *b, int fd) {
    memset(b, 0, sizeof(*b));
    b->fd = fd;
}

static int write_all_reply(int fd, const uint8_t *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t w = send(fd, buf + off, len - off, MSG_NOSIGNAL);
        if (w > 0) {
            off += (size_t)w;
            continue;
        }
        if (w < 0 && errno == EINTR) continue;
        if (w < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
            struct pollfd pfd;
            pfd.fd = fd;
            pfd.events = POLLOUT;
            pfd.revents = 0;
            int pr = poll(&pfd, 1, 500);
            if (pr < 0 && errno == EINTR) continue;
            if (pr <= 0) return -1;
            continue;
        }
        return -1;
    }
    return 0;
}

/* Returns 0 to keep broker open, -1 on EOF / invalid framing / fatal error. */
static int auth_broker_step(struct auth_broker *b, const char *user,
                            const char *passwd_path, const char *shadow_path) {
    if (b->fd < 0) return -1;

    int frames_handled = 0;
    for (;;) {
        if (g_stop || frames_handled >= 8) break;
        if (b->rxlen < sizeof(b->rxbuf)) {
            ssize_t n = read(b->fd, b->rxbuf + b->rxlen, sizeof(b->rxbuf) - b->rxlen);
            if (n > 0) {
                b->rxlen += (size_t)n;
            } else if (n == 0) {
                secure_wipe(b->rxbuf, sizeof(b->rxbuf));
                b->rxlen = 0;
                return -1;
            } else {
                if (errno == EINTR) continue;
                if (errno == EAGAIN || errno == EWOULDBLOCK) break;
                secure_wipe(b->rxbuf, sizeof(b->rxbuf));
                b->rxlen = 0;
                return -1;
            }
        }

        while (b->rxlen >= 2u && !g_stop && frames_handled < 8) {
            uint8_t op = b->rxbuf[0];
            uint8_t plen = b->rxbuf[1];
            if (op != AUTH_BROKER_OP_VERIFY || plen > AUTH_BROKER_MAX_PASS) {
                secure_wipe(b->rxbuf, sizeof(b->rxbuf));
                b->rxlen = 0;
                return -1;
            }
            size_t frame_len = 2u + (size_t)plen;
            if (b->rxlen < frame_len) {
                break;
            }

            char pass_buf[128];
            memset(pass_buf, 0, sizeof(pass_buf));
            if (plen > 0) {
                memcpy(pass_buf, b->rxbuf + 2, plen);
            }
            pass_buf[plen] = '\0';

            size_t rem_bytes = b->rxlen - frame_len;
            if (rem_bytes > 0) {
                memmove(b->rxbuf, b->rxbuf + frame_len, rem_bytes);
            }
            secure_wipe(b->rxbuf + rem_bytes, sizeof(b->rxbuf) - rem_bytes);
            b->rxlen = rem_bytes;

            /* Reject embedded NUL bytes rather than silently truncating password. */
            if (plen > 0 && memchr(pass_buf, '\0', plen) != NULL) {
                secure_wipe(pass_buf, sizeof(pass_buf));
                secure_wipe(b->rxbuf, sizeof(b->rxbuf));
                b->rxlen = 0;
                return -1;
            }

            frames_handled++;
            uint64_t now = monotonic_ms();
            uint8_t reply[3];
            if (b->cooldown_until_ms > now) {
                uint64_t remain = b->cooldown_until_ms - now;
                uint16_t rem16 = remain > 65535u ? 65535u : (uint16_t)remain;
                reply[0] = AUTH_BROKER_RATE_LIMIT;
                reply[1] = (uint8_t)(rem16 & 0xffu);
                reply[2] = (uint8_t)((rem16 >> 8) & 0xffu);
                secure_wipe(pass_buf, sizeof(pass_buf));
            } else {
                struct passwd_entry tmp_pw;
                memset(&tmp_pw, 0, sizeof(tmp_pw));
                int ok = authenticate_user(passwd_path, shadow_path, user, pass_buf, &tmp_pw);
                secure_wipe(pass_buf, sizeof(pass_buf));
                secure_wipe(&tmp_pw, sizeof(tmp_pw));
                if (ok) {
                    b->fail_count = 0;
                    b->cooldown_until_ms = 0;
                    reply[0] = AUTH_BROKER_OK;
                    reply[1] = 0;
                    reply[2] = 0;
                    fprintf(stderr, "[lexlogin] lock auth ok user=%s\n", user);
                    fflush(stderr);
                } else {
                    uint32_t shift = b->fail_count > 4u ? 4u : b->fail_count;
                    if (b->fail_count < 100u) b->fail_count++;
                    uint32_t cd = 600u * (1u << shift);
                    if (cd > 10000u) cd = 10000u;
                    b->cooldown_until_ms = monotonic_ms() + (uint64_t)cd;
                    uint16_t cd16 = (uint16_t)cd;
                    reply[0] = AUTH_BROKER_FAIL;
                    reply[1] = (uint8_t)(cd16 & 0xffu);
                    reply[2] = (uint8_t)((cd16 >> 8) & 0xffu);
                    fprintf(stderr, "[lexlogin] lock auth fail user=%s\n", user);
                    fflush(stderr);
                }
            }

            if (write_all_reply(b->fd, reply, sizeof(reply)) != 0) {
                secure_wipe(b->rxbuf, sizeof(b->rxbuf));
                b->rxlen = 0;
                return -1;
            }
        }

        if (b->rxlen < sizeof(b->rxbuf) && !g_stop && frames_handled < 8) {
            /* Drain until EAGAIN; break on next read returning EAGAIN. */
            continue;
        }
        break;
    }
    return 0;
}

static int run_session(const struct passwd_entry *pw,
                       const char *passwd_path, const char *shadow_path) {
    if (ensure_dir_exact("/run", 0755, 0, 0) != 0) {
        fprintf(stderr, "[lexlogin] failed to prepare /run: errno=%d\n", errno);
        return 1;
    }
    if (ensure_dir_exact("/run/user", 0755, 0, 0) != 0) {
        fprintf(stderr, "[lexlogin] failed to prepare /run/user: errno=%d\n", errno);
        return 1;
    }
    char runtime_dir[128];
    snprintf(runtime_dir, sizeof(runtime_dir), "/run/user/%u", pw->uid);
    if (ensure_dir_exact(runtime_dir, 0700, pw->uid, pw->gid) != 0) {
        fprintf(stderr, "[lexlogin] failed to prepare %s: errno=%d\n", runtime_dir, errno);
        return 1;
    }

    uint8_t raw_tok[32];
    if (read_random_bytes(raw_tok, sizeof(raw_tok)) != 0) {
        fprintf(stderr, "[lexlogin] getrandom failed: errno=%d\n", errno);
        return 1;
    }
    char hex_tok[65];
    hex_encode(raw_tok, sizeof(raw_tok), hex_tok);
    secure_wipe(raw_tok, sizeof(raw_tok));

    char tok_path[192];
    char sock_path[192];
    char aud_tok_path[192];
    char aud_sock_path[192];
    char aud_hex_tok[65];
    snprintf(tok_path, sizeof(tok_path), "%s/lexui.token", runtime_dir);
    snprintf(sock_path, sizeof(sock_path), "%s/lexui.sock", runtime_dir);
    snprintf(aud_tok_path, sizeof(aud_tok_path), "%s/lexaudio.token", runtime_dir);
    snprintf(aud_sock_path, sizeof(aud_sock_path), "%s/lexaudio.sock", runtime_dir);
    (void)unlink(sock_path);
    (void)unlink(aud_sock_path);

    if (write_token_file(tok_path, hex_tok, pw->uid, pw->gid) != 0) {
        fprintf(stderr, "[lexlogin] failed to write %s: errno=%d\n", tok_path, errno);
        secure_wipe(hex_tok, sizeof(hex_tok));
        return 1;
    }

    int have_aud_tok = 0;
    int have_aud_admin = 0;
    char aud_admin_hex[65];
    char env_aadmin[128];
    memset(aud_hex_tok, 0, sizeof(aud_hex_tok));
    memset(aud_admin_hex, 0, sizeof(aud_admin_hex));
    env_aadmin[0] = '\0';
    if (read_random_bytes(raw_tok, sizeof(raw_tok)) == 0) {
        hex_encode(raw_tok, sizeof(raw_tok), aud_hex_tok);
        secure_wipe(raw_tok, sizeof(raw_tok));
        if (write_token_file(aud_tok_path, aud_hex_tok, pw->uid, pw->gid) == 0) {
            have_aud_tok = 1;
        }
    }
    if (read_random_bytes(raw_tok, sizeof(raw_tok)) == 0) {
        hex_encode(raw_tok, sizeof(raw_tok), aud_admin_hex);
        secure_wipe(raw_tok, sizeof(raw_tok));
        snprintf(env_aadmin, sizeof(env_aadmin), "LEXAUDIO_ADMIN_TOKEN=%s", aud_admin_hex);
        have_aud_admin = 1;
    }

    /* Spawn privilege-separated session lexaudiod (unprivileged session UID/GID) */
    pid_t aud_pid = -1;
    char aud_bin[256];
    resolve_exec_path(aud_bin, sizeof(aud_bin), "/mnt/usr/bin/lexaudiod", "/usr/bin/lexaudiod");
    if (have_aud_tok && access(aud_bin, X_OK) == 0) {
        aud_pid = fork();
        if (aud_pid == 0) {
            signal(SIGTERM, SIG_DFL);
            signal(SIGINT, SIG_DFL);
            signal(SIGPIPE, SIG_DFL);
            if (pw->gid > 0 && setgid(pw->gid) != 0) _exit(126);
            if (pw->uid > 0 && setuid(pw->uid) != 0) _exit(126);
            for (int fd = 3; fd < 64; fd++) (void)close(fd);
            char *a_argv[] = { aud_bin, "--socket", aud_sock_path, "--token-file", aud_tok_path, NULL };
            char *a_envp[] = {
                "PATH=/mnt/usr/bin:/mnt/bin:/usr/bin:/bin",
                have_aud_admin ? env_aadmin : NULL,
                NULL
            };
            execve(aud_bin, a_argv, a_envp);
            _exit(127);
        }
    }

    char host_bin[256];
    char home_dir[300];
    char shell_path[256];
    resolve_exec_path(host_bin, sizeof(host_bin), "/mnt/usr/bin/lexui-host", "/usr/bin/lexui-host");
    resolve_home_dir(pw->home, home_dir, sizeof(home_dir));
    resolve_shell_path(pw->shell, shell_path, sizeof(shell_path));

    char uid_str[24], gid_str[24];
    snprintf(uid_str, sizeof(uid_str), "%u", pw->uid);
    snprintf(gid_str, sizeof(gid_str), "%u", pw->gid);

    char env_user[128], env_home[320], env_shell[280], env_xdg[160];
    char env_sock[224], env_tok[128], env_asock[224], env_atok[224];
    snprintf(env_user,  sizeof(env_user),  "USER=%s", pw->name);
    snprintf(env_home,  sizeof(env_home),  "HOME=%s", home_dir);
    snprintf(env_shell, sizeof(env_shell), "SHELL=%s", shell_path);
    snprintf(env_xdg,   sizeof(env_xdg),   "XDG_RUNTIME_DIR=%s", runtime_dir);
    snprintf(env_sock,  sizeof(env_sock),  "LEXUI_SOCKET=%s", sock_path);
    snprintf(env_tok,   sizeof(env_tok),   "LEXUI_TOKEN=%s", hex_tok);
    snprintf(env_asock, sizeof(env_asock), "LEXAUDIO_SOCKET=%s", aud_sock_path);
    snprintf(env_atok,  sizeof(env_atok),  "LEXAUDIO_TOKEN_FILE=%s", aud_tok_path);

    char *argv_child[14];
    int ai = 0;
    argv_child[ai++] = host_bin;
    argv_child[ai++] = "--desk";
    if (pw->uid > 0) {
        argv_child[ai++] = "--session-uid";
        argv_child[ai++] = uid_str;
        argv_child[ai++] = "--session-gid";
        argv_child[ai++] = gid_str;
    }
    argv_child[ai++] = "--socket";
    argv_child[ai++] = sock_path;
    argv_child[ai++] = "--auth-fd";
    argv_child[ai++] = "3";
    argv_child[ai]   = NULL;
    char *envp_child[] = {
        env_user,
        env_home,
        env_shell,
        env_xdg,
        env_sock,
        env_tok,
        env_asock,
        env_atok,
        "PATH=/mnt/usr/bin:/mnt/bin:/usr/bin:/bin",
        "LXL_LIB=/mnt/usr/lib/lexell/lib",
        "TERM=xterm-256color",
        have_aud_admin ? env_aadmin : NULL,
        NULL
    };

    int auth_sv[2] = {-1, -1};
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, auth_sv) != 0) {
        fprintf(stderr, "[lexlogin] socketpair failed: errno=%d\n", errno);
        if (aud_pid > 0) { (void)kill(aud_pid, SIGTERM); (void)waitpid(aud_pid, NULL, 0); }
        (void)unlink(tok_path);
        (void)unlink(aud_sock_path);
        (void)unlink(aud_tok_path);
        secure_wipe(hex_tok, sizeof(hex_tok));
        secure_wipe(aud_hex_tok, sizeof(aud_hex_tok));
        secure_wipe(aud_admin_hex, sizeof(aud_admin_hex));
        secure_wipe(env_aadmin, sizeof(env_aadmin));
        secure_wipe(env_tok, sizeof(env_tok));
        return 1;
    }

    fflush(stdout);
    fflush(stderr);

    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "[lexlogin] fork failed: errno=%d\n", errno);
        close(auth_sv[0]);
        close(auth_sv[1]);
        if (aud_pid > 0) { (void)kill(aud_pid, SIGTERM); (void)waitpid(aud_pid, NULL, 0); }
        (void)unlink(tok_path);
        (void)unlink(aud_sock_path);
        (void)unlink(aud_tok_path);
        secure_wipe(hex_tok, sizeof(hex_tok));
        secure_wipe(aud_hex_tok, sizeof(aud_hex_tok));
        secure_wipe(aud_admin_hex, sizeof(aud_admin_hex));
        secure_wipe(env_aadmin, sizeof(env_aadmin));
        secure_wipe(env_tok, sizeof(env_tok));
        return 1;
    }
    if (pid == 0) {
        signal(SIGTERM, SIG_DFL);
        signal(SIGINT, SIG_DFL);
        signal(SIGPIPE, SIG_DFL);
        close(auth_sv[0]);
        if (auth_sv[1] != 3) {
            if (dup2(auth_sv[1], 3) < 0) {
                _exit(126);
            }
            close(auth_sv[1]);
        }
        int fdf = fcntl(3, F_GETFD);
        if (fdf >= 0) {
            (void)fcntl(3, F_SETFD, fdf & ~FD_CLOEXEC);
        }
        for (int fd = 4; fd < 64; fd++) {
            (void)close(fd);
        }
        execve(host_bin, argv_child, envp_child);
        fprintf(stderr, "[lexlogin] execve(%s) failed: errno=%d\n", host_bin, errno);
        _exit(127);
    }

    close(auth_sv[1]);
    {
        int pfd_f = fcntl(auth_sv[0], F_GETFD);
        if (pfd_f >= 0) (void)fcntl(auth_sv[0], F_SETFD, pfd_f | FD_CLOEXEC);
        int pfl = fcntl(auth_sv[0], F_GETFL);
        if (pfl >= 0) (void)fcntl(auth_sv[0], F_SETFL, pfl | O_NONBLOCK);
    }

    struct auth_broker broker;
    auth_broker_init(&broker, auth_sv[0]);

    g_child_pid = pid;
    if (g_stop) {
        (void)kill(pid, SIGTERM);
    }

    int status = 0;
    int child_done = 0;
    int sent_stop = g_stop ? 1 : 0;
    while (!child_done) {
        if (g_stop && !sent_stop) {
            (void)kill(pid, SIGTERM);
            sent_stop = 1;
        }
        pid_t r = waitpid(pid, &status, WNOHANG);
        if (r == pid) {
            child_done = 1;
            break;
        }
        if (r < 0 && errno != EINTR) {
            break;
        }
        if (broker.fd >= 0) {
            struct pollfd pfd;
            pfd.fd = broker.fd;
            pfd.events = POLLIN;
            pfd.revents = 0;
            int pr = poll(&pfd, 1, 100);
            if (pr > 0) {
                if (pfd.revents & POLLIN) {
                    if (auth_broker_step(&broker, pw->name, passwd_path, shadow_path) < 0) {
                        close(broker.fd);
                        broker.fd = -1;
                    }
                } else if (pfd.revents & (POLLHUP | POLLERR | POLLNVAL)) {
                    secure_wipe(broker.rxbuf, sizeof(broker.rxbuf));
                    broker.rxlen = 0;
                    close(broker.fd);
                    broker.fd = -1;
                }
            }
        } else {
            sleep_ms_interruptible(50);
        }
    }
    if (broker.fd >= 0) {
        close(broker.fd);
        broker.fd = -1;
    }
    secure_wipe(&broker, sizeof(broker));
    g_child_pid = -1;

    if (aud_pid > 0) {
        (void)kill(aud_pid, SIGTERM);
        int astat = 0;
        bool reaped = false;
        for (int w = 0; w < 40; w++) {
            if (waitpid(aud_pid, &astat, WNOHANG) == aud_pid) { reaped = true; break; }
            sleep_ms_interruptible(25);
        }
        if (!reaped) {
            (void)kill(aud_pid, SIGKILL);
            (void)waitpid(aud_pid, &astat, 0);
        }
    }
    (void)unlink(sock_path);
    (void)unlink(tok_path);
    (void)unlink(aud_sock_path);
    (void)unlink(aud_tok_path);
    secure_wipe(hex_tok, sizeof(hex_tok));
    secure_wipe(aud_hex_tok, sizeof(aud_hex_tok));
    secure_wipe(env_tok, sizeof(env_tok));
    fprintf(stderr, "[lexlogin] cleaned up session runtime uid=%u\n", pw->uid);
    fflush(stderr);

    if (WIFEXITED(status)) return WEXITSTATUS(status);
    return 0;
}

static uint16_t ps2_scancode_to_evdev(uint8_t base, int ext) {
    if (ext) {
        if (base == 0x1c) return 96; /* KPENTER */
        return 0;
    }
    if (base == 0x01) return 1;
    if (base >= 0x02 && base <= 0x0b) return (uint16_t)base;
    if (base == 0x0c) return 12;
    if (base == 0x0d) return 13;
    if (base == 0x0e) return 14;
    if (base == 0x0f) return 15;
    if (base >= 0x10 && base <= 0x19) return (uint16_t)base;
    if (base == 0x1a) return 26;
    if (base == 0x1b) return 27;
    if (base == 0x1c) return 28;
    if (base >= 0x1e && base <= 0x26) return (uint16_t)base;
    if (base == 0x27) return 39;
    if (base == 0x28) return 40;
    if (base == 0x29) return 41;
    if (base == 0x2b) return 43;
    if (base >= 0x2c && base <= 0x32) return (uint16_t)base;
    if (base == 0x33) return 51;
    if (base == 0x34) return 52;
    if (base == 0x35) return 53;
    if (base == 0x39) return 57;
    return 0;
}

static int run_interactive_greeter(const char *fb_path, const char *input_path,
                                   const char *passwd_path, const char *shadow_path) {
    while (!g_stop) {
        struct fb_ctx fb;
        if (fb_open(&fb, fb_path) != 0) {
            fprintf(stderr, "[lexlogin] failed to open framebuffer %s: errno=%d\n", fb_path, errno);
            return 1;
        }
        int in_fd = open(input_path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
        if (in_fd < 0) {
            fprintf(stderr, "[lexlogin] failed to open input %s: errno=%d\n", input_path, errno);
            fb_close(&fb);
            return 1;
        }

        char username[64];
        char password[64];
        size_t ulen = 0, plen = 0;
        memset(username, 0, sizeof(username));
        memset(password, 0, sizeof(password));
        int focus = 0;
        char status_msg[96];
        status_msg[0] = '\0';
        int is_error = 0;
        int logged_in = 0;
        struct passwd_entry pw;
        memset(&pw, 0, sizeof(pw));

        render_greeter(&fb, username, plen, focus, status_msg, is_error);
        fprintf(stderr, "[lexlogin] greeter ready fb=%dx%d\n", fb.w, fb.h);
        fflush(stderr);

        int ps2_e0 = 0;
        int ps2_shift = 0;

        while (!g_stop && !logged_in) {
            struct pollfd pfd;
            pfd.fd = in_fd;
            pfd.events = POLLIN;
            pfd.revents = 0;
            int pr = poll(&pfd, 1, 100);
            if (pr <= 0) continue;

            int need_redraw = 0;
            int submit = 0;
            for (;;) {
                uint8_t pair[2];
                ssize_t n = read(in_fd, pair, sizeof(pair));
                if (n < 2) break;
                if (pair[0] != 0) continue; /* ignore mouse bytes on login screen */
                uint8_t sc = pair[1];
                if (sc == 0xe0) { ps2_e0 = 1; continue; }
                int ext = ps2_e0;
                ps2_e0 = 0;
                int pressed = (sc & 0x80) == 0;
                uint8_t base = sc & 0x7f;
                if (!ext && (base == 0x2a || base == 0x36)) {
                    ps2_shift = pressed;
                    continue;
                }
                if (!pressed) continue;
                uint16_t code = ps2_scancode_to_evdev(base, ext);
                if (code == 0) continue;

                if (code == 15) { /* KEY_TAB */
                    focus = 1 - focus;
                    need_redraw = 1;
                } else if (code == 28 || code == 96) { /* KEY_ENTER / KPENTER */
                    if (focus == 0) {
                        if (ulen > 0) {
                            focus = 1;
                            need_redraw = 1;
                        }
                    } else {
                        submit = 1;
                        break;
                    }
                } else if (code == 14) { /* KEY_BACKSPACE */
                    if (focus == 0 && ulen > 0) {
                        username[--ulen] = '\0';
                        need_redraw = 1;
                    } else if (focus == 1 && plen > 0) {
                        password[--plen] = '\0';
                        need_redraw = 1;
                    }
                } else if (code == 1) { /* KEY_ESC */
                    if (focus == 0) {
                        ulen = 0;
                        username[0] = '\0';
                    } else {
                        secure_wipe(password, sizeof(password));
                        plen = 0;
                    }
                    need_redraw = 1;
                } else {
                    char ch = evdev_to_ascii(code, ps2_shift);
                    if (ch != 0) {
                        if (focus == 0 && ulen + 1 < sizeof(username)) {
                            username[ulen++] = ch;
                            username[ulen] = '\0';
                            status_msg[0] = '\0';
                            is_error = 0;
                            need_redraw = 1;
                        } else if (focus == 1 && plen + 1 < sizeof(password)) {
                            password[plen++] = ch;
                            password[plen] = '\0';
                            status_msg[0] = '\0';
                            is_error = 0;
                            need_redraw = 1;
                        }
                    }
                }
            }

            if (submit) {
                int ok = authenticate_user(passwd_path, shadow_path, username, password, &pw);
                secure_wipe(password, sizeof(password));
                plen = 0;
                if (ok) {
                    fprintf(stderr, "[lexlogin] auth ok user=%s uid=%u gid=%u\n",
                            pw.name, pw.uid, pw.gid);
                    fflush(stderr);
                    logged_in = 1;
                } else {
                    char san[64];
                    sanitize_username(username, san, sizeof(san));
                    fprintf(stderr, "[lexlogin] auth fail user=%s\n", san);
                    fflush(stderr);
                    snprintf(status_msg, sizeof(status_msg), "Authentication failed");
                    is_error = 1;
                    render_greeter(&fb, username, 0, focus, status_msg, 1);
                    sleep_ms_interruptible(600);
                    /* Drain any queued keys during rate-limit delay. */
                    struct lex_input_event dump;
                    while (read(in_fd, &dump, sizeof(dump)) == (ssize_t)sizeof(dump)) {}
                    need_redraw = 0;
                }
            } else if (need_redraw) {
                render_greeter(&fb, username, plen, focus, status_msg, is_error);
            }
        }

        secure_wipe(password, sizeof(password));
        close(in_fd);
        fb_close(&fb);

        if (g_stop) break;
        if (logged_in) {
            (void)run_session(&pw, passwd_path, shadow_path);
        }
    }
    return 0;
}

/* =========================================================================
 * Host Self-Test (--selftest)
 * ========================================================================= */

static int run_selftest(void) {
    /* 1. SHA-256("abc") FIPS 180-4 test vector */
    uint8_t digest[32];
    char hex[65];
    sha256((const uint8_t *)"abc", 3, digest);
    hex_encode(digest, 32, hex);
    if (strcmp(hex, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad") != 0) {
        fprintf(stderr, "[lexlogin] selftest FAIL: sha256(abc) = %s\n", hex);
        return 1;
    }

    /* 2. HMAC-SHA256 RFC 4231 test case 2 */
    hmac_sha256((const uint8_t *)"Jefe", 4,
                (const uint8_t *)"what do ya want for nothing?", 28, digest);
    hex_encode(digest, 32, hex);
    if (strcmp(hex, "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843") != 0) {
        fprintf(stderr, "[lexlogin] selftest FAIL: hmac_sha256 = %s\n", hex);
        return 1;
    }

    /* 3. PBKDF2-HMAC-SHA256 (password="password", salt="salt", c=1, dkLen=32) */
    pbkdf2_hmac_sha256_32((const uint8_t *)"password", 8,
                          (const uint8_t *)"salt", 4, 1, digest);
    hex_encode(digest, 32, hex);
    if (strcmp(hex, "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b") != 0) {
        fprintf(stderr, "[lexlogin] selftest FAIL: pbkdf2(c=1) = %s\n", hex);
        return 1;
    }

    /* 4. PBKDF2-HMAC-SHA256 (password="password", salt="salt", c=2, dkLen=32) */
    pbkdf2_hmac_sha256_32((const uint8_t *)"password", 8,
                          (const uint8_t *)"salt", 4, 2, digest);
    hex_encode(digest, 32, hex);
    if (strcmp(hex, "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43") != 0) {
        fprintf(stderr, "[lexlogin] selftest FAIL: pbkdf2(c=2) = %s\n", hex);
        return 1;
    }

    /* 5. verify_shadow_hash positive, negative, malformed */
    const uint8_t salt[16] = {0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15};
    char salt_hex[33];
    hex_encode(salt, 16, salt_hex);
    pbkdf2_hmac_sha256_32((const uint8_t *)"lexpass", 7, salt, 16, 1000, digest);
    hex_encode(digest, 32, hex);
    char shadow_field[200];
    snprintf(shadow_field, sizeof(shadow_field), "$lexpbkdf2$1000$%s$%s", salt_hex, hex);

    if (!verify_shadow_hash("lexpass", shadow_field)) {
        fprintf(stderr, "[lexlogin] selftest FAIL: valid password rejected\n");
        return 1;
    }
    if (verify_shadow_hash("wrongpass", shadow_field)) {
        fprintf(stderr, "[lexlogin] selftest FAIL: wrong password accepted\n");
        return 1;
    }
    if (verify_shadow_hash("lexpass", "$lexpbkdf2$0$0001020304050607$00")) {
        fprintf(stderr, "[lexlogin] selftest FAIL: malformed shadow accepted\n");
        return 1;
    }
    if (verify_shadow_hash("lexpass", "") || verify_shadow_hash("", "") ||
        verify_shadow_hash("lexpass", "*") || verify_shadow_hash("lexpass", "!") ||
        verify_shadow_hash("lexpass", "$lexpbkdf2$+1000$0001020304050607$000102030405060708090a0b0c0d0e0f000102030405060708090a0b0c0d0e0f")) {
        fprintf(stderr, "[lexlogin] selftest FAIL: locked/empty/signed shadow accepted\n");
        return 1;
    }

    /* 6. Passwd + shadow parsing via temp files */
    char pw_tmp[] = "/tmp/lexlogin_pw_XXXXXX";
    char sh_tmp[] = "/tmp/lexlogin_sh_XXXXXX";
    int fd_pw = mkstemp(pw_tmp);
    int fd_sh = mkstemp(sh_tmp);
    if (fd_pw < 0 || fd_sh < 0) {
        fprintf(stderr, "[lexlogin] selftest FAIL: mkstemp failed\n");
        return 1;
    }
    dprintf(fd_pw,
            "root:x:0:0:root:/root:/bin/sh\n"
            "lex:x:1000:1000:Lex:/mnt/home/lex:/bin/sh\n"
            "emptyhash:x:1002:1002:E:/tmp:/bin/sh\n"
            "starhash:x:1003:1003:S:/tmp:/bin/sh\n"
            "bob:x:::Bob:/home/bob:/bin/sh\n"
            "carol:x:+1004:1004:Carol:/home/carol:/bin/sh\n"
            "dave:x:1005: 1005:Dave:/home/dave:/bin/sh\n");
    dprintf(fd_sh,
            "root:!:19000:0:99999:7:::\n"
            "lex:%s:19000:0:99999:7:::\n"
            "emptyhash::19000:0:99999:7:::\n"
            "starhash:*:19000:0:99999:7:::\n"
            "bob:%s:19000:0:99999:7:::\n"
            "carol:%s:19000:0:99999:7:::\n"
            "dave:%s:19000:0:99999:7:::\n",
            shadow_field, shadow_field, shadow_field, shadow_field);
    close(fd_pw);
    close(fd_sh);

    struct passwd_entry pw, pw_dummy;
    int ok1 = authenticate_user(pw_tmp, sh_tmp, "lex", "lexpass", &pw);
    int ok2 = authenticate_user(pw_tmp, sh_tmp, "lex", "wrong", &pw_dummy);
    int ok3 = authenticate_user(pw_tmp, sh_tmp, "nobody", "lexpass", &pw_dummy);
    int ok4 = authenticate_user(pw_tmp, sh_tmp, "root", "lexpass", &pw_dummy);
    int ok5 = authenticate_user(pw_tmp, sh_tmp, "emptyhash", "", &pw_dummy);
    int ok6 = authenticate_user(pw_tmp, sh_tmp, "starhash", "lexpass", &pw_dummy);
    int ok7 = (lookup_passwd(pw_tmp, NULL, "bob", &pw_dummy) == 0);
    int ok8 = (lookup_passwd(pw_tmp, NULL, "carol", &pw_dummy) == 0);
    int ok9 = (lookup_passwd(pw_tmp, NULL, "dave", &pw_dummy) == 0);
    unlink(pw_tmp);
    unlink(sh_tmp);

    if (!ok1 || pw.uid != 1000 || pw.gid != 1000 || strcmp(pw.home, "/mnt/home/lex") != 0) {
        fprintf(stderr, "[lexlogin] selftest FAIL: authenticate_user valid failed\n");
        return 1;
    }
    if (ok2 || ok3 || ok4 || ok5 || ok6 || ok7 || ok8 || ok9) {
        fprintf(stderr, "[lexlogin] selftest FAIL: invalid passwd/shadow accepted (%d %d %d %d %d %d %d %d)\n",
                ok2, ok3, ok4, ok5, ok6, ok7, ok8, ok9);
        return 1;
    }

    /* 7. Sanitization */
    char san[32];
    sanitize_username("bad\nuser:1", san, sizeof(san));
    if (strcmp(san, "bad?user?1") != 0) {
        fprintf(stderr, "[lexlogin] selftest FAIL: sanitize=%s\n", san);
        return 1;
    }

    /* 8. Private socketpair auth-broker + partial read + rate-limit selftest */
    char pw_b[] = "/tmp/lexlogin_bpw_XXXXXX";
    char sh_b[] = "/tmp/lexlogin_bsh_XXXXXX";
    int fd_bpw = mkstemp(pw_b);
    int fd_bsh = mkstemp(sh_b);
    if (fd_bpw < 0 || fd_bsh < 0) {
        fprintf(stderr, "[lexlogin] selftest FAIL: broker mkstemp failed\n");
        return 1;
    }
    dprintf(fd_bpw, "lex:x:1000:1000:Lex:/mnt/home/lex:/bin/sh\n");
    dprintf(fd_bsh, "lex:%s:19000:0:99999:7:::\n", shadow_field);
    close(fd_bpw);
    close(fd_bsh);

    int sv[2] = {-1, -1};
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, sv) != 0) {
        unlink(pw_b);
        unlink(sh_b);
        fprintf(stderr, "[lexlogin] selftest FAIL: socketpair failed\n");
        return 1;
    }
    int sv0fl = fcntl(sv[0], F_GETFL);
    if (sv0fl >= 0) (void)fcntl(sv[0], F_SETFL, sv0fl | O_NONBLOCK);
    struct auth_broker br;
    auth_broker_init(&br, sv[0]);

    /* 8a. Partial-write valid password ("lexpass") */
    uint8_t req_ok[9] = { AUTH_BROKER_OP_VERIFY, 7, 'l','e','x','p','a','s','s' };
    if (write(sv[1], req_ok, 4) != 4 || auth_broker_step(&br, "lex", pw_b, sh_b) != 0 ||
        write(sv[1], req_ok + 4, 5) != 5 || auth_broker_step(&br, "lex", pw_b, sh_b) != 0) {
        fprintf(stderr, "[lexlogin] selftest FAIL: broker valid step failed\n");
        close(sv[0]); close(sv[1]); unlink(pw_b); unlink(sh_b);
        return 1;
    }
    uint8_t rep[3];
    if (read(sv[1], rep, 3) != 3 || rep[0] != AUTH_BROKER_OK || rep[1] != 0 || rep[2] != 0) {
        fprintf(stderr, "[lexlogin] selftest FAIL: broker valid reply=%u,%u,%u\n", rep[0], rep[1], rep[2]);
        close(sv[0]); close(sv[1]); unlink(pw_b); unlink(sh_b);
        return 1;
    }

    /* 8b. Wrong password -> FAIL + >= 600ms backoff */
    uint8_t req_bad[7] = { AUTH_BROKER_OP_VERIFY, 5, 'w','r','o','n','g' };
    if (write(sv[1], req_bad, sizeof(req_bad)) != (ssize_t)sizeof(req_bad) ||
        auth_broker_step(&br, "lex", pw_b, sh_b) != 0 ||
        read(sv[1], rep, 3) != 3) {
        fprintf(stderr, "[lexlogin] selftest FAIL: broker bad step failed\n");
        close(sv[0]); close(sv[1]); unlink(pw_b); unlink(sh_b);
        return 1;
    }
    uint16_t backoff_ms = (uint16_t)rep[1] | ((uint16_t)rep[2] << 8);
    if (rep[0] != AUTH_BROKER_FAIL || backoff_ms < 600u) {
        fprintf(stderr, "[lexlogin] selftest FAIL: broker bad reply=%u backoff=%u\n", rep[0], backoff_ms);
        close(sv[0]); close(sv[1]); unlink(pw_b); unlink(sh_b);
        return 1;
    }

    /* 8c. Immediate retry during cooldown -> RATE_LIMIT (0x02) even with correct password */
    if (write(sv[1], req_ok, sizeof(req_ok)) != (ssize_t)sizeof(req_ok) ||
        auth_broker_step(&br, "lex", pw_b, sh_b) != 0 ||
        read(sv[1], rep, 3) != 3) {
        fprintf(stderr, "[lexlogin] selftest FAIL: broker rate-limit step failed\n");
        close(sv[0]); close(sv[1]); unlink(pw_b); unlink(sh_b);
        return 1;
    }
    uint16_t rem_ms = (uint16_t)rep[1] | ((uint16_t)rep[2] << 8);
    if (rep[0] != AUTH_BROKER_RATE_LIMIT || rem_ms == 0) {
        fprintf(stderr, "[lexlogin] selftest FAIL: expected RATE_LIMIT got status=%u rem=%u\n", rep[0], rem_ms);
        close(sv[0]); close(sv[1]); unlink(pw_b); unlink(sh_b);
        return 1;
    }

    /* 8d. Wait past cooldown -> valid password succeeds and resets fail_count */
    sleep_ms_interruptible((int)backoff_ms + 80);
    if (write(sv[1], req_ok, sizeof(req_ok)) != (ssize_t)sizeof(req_ok) ||
        auth_broker_step(&br, "lex", pw_b, sh_b) != 0 ||
        read(sv[1], rep, 3) != 3 ||
        rep[0] != AUTH_BROKER_OK || br.fail_count != 0) {
        fprintf(stderr, "[lexlogin] selftest FAIL: post-cooldown auth failed status=%u fails=%u\n",
                rep[0], br.fail_count);
        close(sv[0]); close(sv[1]); unlink(pw_b); unlink(sh_b);
        return 1;
    }

    /* 8e. Invalid op -> broker rejects (-1) */
    uint8_t req_inv[2] = { 99, 0 };
    if (write(sv[1], req_inv, 2) != 2 || auth_broker_step(&br, "lex", pw_b, sh_b) != -1) {
        fprintf(stderr, "[lexlogin] selftest FAIL: invalid op not rejected\n");
        close(sv[0]); close(sv[1]); unlink(pw_b); unlink(sh_b);
        return 1;
    }
    close(sv[0]);
    close(sv[1]);

    /* 8f. plen = 128 (> MAX_PASS) -> broker rejects (-1) */
    int sv2[2] = {-1, -1};
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, sv2) != 0) {
        unlink(pw_b); unlink(sh_b);
        return 1;
    }
    int sv2fl = fcntl(sv2[0], F_GETFL);
    if (sv2fl >= 0) (void)fcntl(sv2[0], F_SETFL, sv2fl | O_NONBLOCK);
    auth_broker_init(&br, sv2[0]);
    uint8_t req_big[2] = { AUTH_BROKER_OP_VERIFY, 128 };
    if (write(sv2[1], req_big, 2) != 2 || auth_broker_step(&br, "lex", pw_b, sh_b) != -1) {
        fprintf(stderr, "[lexlogin] selftest FAIL: plen=128 not rejected\n");
        close(sv2[0]); close(sv2[1]); unlink(pw_b); unlink(sh_b);
        return 1;
    }
    close(sv2[0]);
    close(sv2[1]);

    /* 8g. Embedded NUL in password -> broker rejects (-1) without calling authenticate_user */
    int sv3[2] = {-1, -1};
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, sv3) != 0) {
        unlink(pw_b); unlink(sh_b);
        return 1;
    }
    int sv3fl = fcntl(sv3[0], F_GETFL);
    if (sv3fl >= 0) (void)fcntl(sv3[0], F_SETFL, sv3fl | O_NONBLOCK);
    auth_broker_init(&br, sv3[0]);
    uint8_t req_nul[10] = { AUTH_BROKER_OP_VERIFY, 8, 'l','e','x','p','a','s','s','\0' };
    if (write(sv3[1], req_nul, sizeof(req_nul)) != (ssize_t)sizeof(req_nul) ||
        auth_broker_step(&br, "lex", pw_b, sh_b) != -1) {
        fprintf(stderr, "[lexlogin] selftest FAIL: embedded NUL password not rejected\n");
        close(sv3[0]); close(sv3[1]); unlink(pw_b); unlink(sh_b);
        return 1;
    }
    close(sv3[0]);
    close(sv3[1]);

    /* 8h. Peer closed before reply -> SIGPIPE survival (send MSG_NOSIGNAL returns -1 cleanly) */
    int sv4[2] = {-1, -1};
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, sv4) != 0) {
        unlink(pw_b); unlink(sh_b);
        return 1;
    }
    int sv4fl = fcntl(sv4[0], F_GETFL);
    if (sv4fl >= 0) (void)fcntl(sv4[0], F_SETFL, sv4fl | O_NONBLOCK);
    auth_broker_init(&br, sv4[0]);
    if (write(sv4[1], req_ok, sizeof(req_ok)) != (ssize_t)sizeof(req_ok)) {
        close(sv4[0]); close(sv4[1]); unlink(pw_b); unlink(sh_b);
        return 1;
    }
    close(sv4[1]);
    if (auth_broker_step(&br, "lex", pw_b, sh_b) != -1) {
        fprintf(stderr, "[lexlogin] selftest FAIL: peer-closed reply did not fail cleanly\n");
        close(sv4[0]); unlink(pw_b); unlink(sh_b);
        return 1;
    }
    close(sv4[0]);

    unlink(pw_b);
    unlink(sh_b);

    printf("[lexlogin] selftest PASS (SHA-256, HMAC-SHA256, PBKDF2-HMAC-SHA256, shadow/passwd verify, auth-broker socketpair, rate-limit, NUL/plen/SIGPIPE)\n");
    return 0;
}

int main(int argc, char **argv) {
    const char *autologin_user = NULL;
    const char *fb_path        = "/dev/fb0";
    const char *input_path     = "/dev/ps2raw";
    const char *shadow_path    = "/mnt/etc/shadow";
    const char *passwd_path    = "/mnt/etc/passwd";
    int require_login          = 0;
    int selftest               = 0;

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--selftest") == 0) {
            selftest = 1;
        } else if (strcmp(argv[i], "--require-login") == 0) {
            require_login = 1;
            autologin_user = NULL;
        } else if (strcmp(argv[i], "--autologin") == 0 && i + 1 < argc) {
            autologin_user = argv[++i];
            require_login = 0;
        } else if (strncmp(argv[i], "--autologin=", 12) == 0) {
            autologin_user = argv[i] + 12;
            require_login = 0;
        } else if (strcmp(argv[i], "--vt-fb") == 0 && i + 1 < argc) {
            fb_path = argv[++i];
        } else if (strncmp(argv[i], "--vt-fb=", 8) == 0) {
            fb_path = argv[i] + 8;
        } else if (strcmp(argv[i], "--input") == 0 && i + 1 < argc) {
            input_path = argv[++i];
        } else if (strncmp(argv[i], "--input=", 8) == 0) {
            input_path = argv[i] + 8;
        } else if (strcmp(argv[i], "--shadow") == 0 && i + 1 < argc) {
            shadow_path = argv[++i];
        } else if (strncmp(argv[i], "--shadow=", 9) == 0) {
            shadow_path = argv[i] + 9;
        } else if (strcmp(argv[i], "--passwd") == 0 && i + 1 < argc) {
            passwd_path = argv[++i];
        } else if (strncmp(argv[i], "--passwd=", 9) == 0) {
            passwd_path = argv[i] + 9;
        }
    }

    signal(SIGPIPE, SIG_IGN);

    if (selftest) {
        return run_selftest();
    }

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = handle_stop_signal;
    sigemptyset(&sa.sa_mask);
    sa.sa_flags = 0;
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);

    if (autologin_user && autologin_user[0] && !require_login) {
        struct passwd_entry pw;
        if (lookup_passwd(passwd_path, "/etc/passwd", autologin_user, &pw) != 0) {
            char san[64];
            sanitize_username(autologin_user, san, sizeof(san));
            fprintf(stderr, "[lexlogin] autologin user not found: %s\n", san);
            return 1;
        }
        fprintf(stderr, "[lexlogin] autologin user=%s uid=%u gid=%u\n", pw.name, pw.uid, pw.gid);
        fflush(stderr);
        return run_session(&pw, passwd_path, shadow_path);
    }

    return run_interactive_greeter(fb_path, input_path, passwd_path, shadow_path);
}
