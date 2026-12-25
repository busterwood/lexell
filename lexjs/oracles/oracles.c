/*
 * LexJS v5 Unified Mechanical-Sympathy Hardware Oracle Suite (28 archetypes)
 *
 * Compiles with: gcc -O3 -march=native -ffp-contract=off -lm -o build/oracles_c oracles.c
 * Usage:
 *   ./build/oracles_c [--runs N] [name1,name2,...]
 *
 * Output (machine-parseable, one line per oracle):
 *   ORACLE <name> <median_ms> <checksum>
 */
#define _GNU_SOURCE
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static inline double now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec * 1e3 + (double)ts.tv_nsec * 1e-6;
}

static int cmp_double(const void *a, const void *b) {
    double da = *(const double *)a, db = *(const double *)b;
    return (da > db) - (da < db);
}

static double median_ms(double *arr, int n) {
    qsort(arr, (size_t)n, sizeof(double), cmp_double);
    if (n & 1) return arr[n / 2];
    return 0.5 * (arr[n / 2 - 1] + arr[n / 2]);
}

static int should_run(const char *name, const char *filter) {
    if (!filter || filter[0] == '\0') return 1;
    const char *p = filter;
    size_t nlen = strlen(name);
    while (*p) {
        const char *comma = strchr(p, ',');
        size_t len = comma ? (size_t)(comma - p) : strlen(p);
        if (len == nlen && strncmp(p, name, nlen) == 0) return 1;
        if (!comma) break;
        p = comma + 1;
    }
    return 0;
}

static uint32_t g_som_seed = 74755u;
static inline uint32_t som_next(void) {
    g_som_seed = ((g_som_seed * 1309u) + 13849u) & 65535u;
    return g_som_seed;
}

static inline uint32_t ror32(uint32_t x, int k) {
    return (x >> k) | (x << (32 - k));
}

static volatile uint32_t g_sink_u32 = 0;
static volatile int g_opaque_i = 0;
static volatile uint32_t g_opaque_u = 0;
static inline void mem_barrier_u32(uint32_t v) { __asm__ __volatile__("" : : "r"(v) : "memory"); }

/* ============================================================
 * A1a: SHA-256 64-round compression core
 * ============================================================ */
__attribute__((noinline))
static void sha256_compress(uint32_t * restrict f, uint32_t * restrict b, const uint32_t * restrict g) {
    uint32_t h = f[0], k = f[1], l = f[2], n = f[3];
    uint32_t m = f[4], p = f[5], r = f[6], q = f[7];
    for (int c = 0; c < 64; c++) {
        uint32_t d;
        if (c < 16) {
            d = b[c];
        } else {
            uint32_t w0 = b[(c + 1) & 15];
            uint32_t w1 = b[(c + 14) & 15];
            d = b[c & 15] = (ror32(w0, 7) ^ ror32(w0, 18) ^ (w0 >> 3))
                          + (ror32(w1, 17) ^ ror32(w1, 19) ^ (w1 >> 10))
                          + b[c & 15] + b[(c + 9) & 15];
        }
        uint32_t s1 = ror32(m, 6) ^ ror32(m, 11) ^ ror32(m, 25);
        uint32_t ch = r ^ (m & (p ^ r));
        d = d + q + s1 + ch + g[c];
        q = r; r = p; p = m; m = n + d;
        n = l; l = k; k = h;
        uint32_t maj = (k & l) ^ (n & (k ^ l));
        uint32_t s0 = ror32(k, 2) ^ ror32(k, 13) ^ ror32(k, 22);
        h = d + maj + s0;
    }
    f[0] += h; f[1] += k; f[2] += l; f[3] += n;
    f[4] += m; f[5] += p; f[6] += r; f[7] += q;
}

static void run_A1a(int runs) {
    uint32_t f[8], b[16], g[64];
    for (int i = 0; i < 64; i++) g[i] = (uint32_t)(0x428a2f98u + (uint32_t)i * 0x1010101u);
    const int ITERS = 50000;
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        f[0] = 0x6a09e667u; f[1] = 0xbb67ae85u; f[2] = 0x3c6ef372u; f[3] = 0xa54ff53au;
        f[4] = 0x510e527fu; f[5] = 0x9b05688cu; f[6] = 0x1f83d9abu; f[7] = 0x5be0cd19u;
        for (int i = 0; i < 16; i++) b[i] = (uint32_t)i * 2654435761u;
        int n = (r < 0) ? 200 : ITERS;
        double t0 = now_ms();
        for (int it = 0; it < n; it++) sha256_compress(f, b, g);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = f[0]; }
    }
    printf("ORACLE A1a %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A1b: Crypto am3 BigInt mul-add
 * ============================================================ */
__attribute__((noinline))
static int32_t am3_kernel(const int32_t * restrict self, int i, int32_t x, int32_t * restrict w, int j, int32_t c, int n) {
    int32_t xl = x & 0x3fff, xh = x >> 14;
    while (--n >= 0) {
        int32_t l = self[i] & 0x3fff;
        int32_t h = self[i++] >> 14;
        int32_t m = xh * l + h * xl;
        l = xl * l + ((m & 0x3fff) << 14) + w[j] + c;
        c = (l >> 28) + (m >> 14) + xh * h;
        w[j++] = l & 0xfffffff;
    }
    return c;
}

static void run_A1b(int runs) {
    int32_t self[64], w[128];
    for (int i = 0; i < 64; i++) self[i] = (i * 1234567) & 0xfffffff;
    const int ITERS = 200000;
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        memset(w, 0, sizeof(w));
        int32_t acc = 0;
        int n = (r < 0) ? 200 : ITERS;
        double t0 = now_ms();
        for (int it = 0; it < n; it++) acc ^= am3_kernel(self, 0, 0x1234567 + (it & 255), w, 0, 0, 64);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = (uint32_t)(acc ^ w[32]); }
    }
    printf("ORACLE A1b %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A2: Polymorphic 3-shape OOP dispatch
 * ============================================================ */
typedef struct { uint32_t shape; uint32_t pad; double a, b, c; } PolyObj2;

__attribute__((noinline))
static double poly_dispatch2(PolyObj2 *objs, int n) {
    double sum = 0.0;
    for (int i = 0; i < n; i++) {
        PolyObj2 *o = &objs[i];
        if (o->shape == 1) { o->a += o->b * 0.5; sum += o->a; }
        else if (o->shape == 2) { o->b += o->c * 0.25; sum += o->b; }
        else { o->c += o->a * 0.125; sum += o->c; }
    }
    return sum;
}

static void run_A2(int runs) {
    const int N = 4096, ITERS = 4000;
    PolyObj2 *objs = (PolyObj2 *)calloc(N, sizeof(PolyObj2));
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        for (int i = 0; i < N; i++) {
            objs[i].shape = (uint32_t)((i % 3) + 1);
            objs[i].a = 1.0; objs[i].b = 2.0; objs[i].c = 3.0;
        }
        int iters = (r < 0) ? 10 : ITERS;
        double sum = 0.0;
        double t0 = now_ms();
        for (int it = 0; it < iters; it++) sum += poly_dispatch2(objs, N);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = (uint32_t)(int64_t)llround(sum); }
    }
    free(objs);
    printf("ORACLE A2 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A3: 2D Gauss-Seidel Stencil (NavierStokes lin_solve)
 * ============================================================ */
__attribute__((noinline))
static void set_bnd_dummy(double *x, int W) {
    x[0] = x[1];
    x[W + 1] = x[W];
}

__attribute__((noinline))
static void stencil_kernel(double * restrict x, const double * restrict x0, double a, double invC, int W, int H) {
    int rowSize = W + 2;
    for (int k = 0; k < 20; k++) {
        for (int j = 1; j <= H; j++) {
            int lastRow = (j - 1) * rowSize;
            int curRow = j * rowSize;
            int nextRow = (j + 1) * rowSize;
            double lastX = x[curRow];
            for (int i = 1; i <= W; i++) {
                lastX = x[curRow + i] = (x0[curRow + i] + a * (lastX + x[curRow + i + 1] + x[lastRow + i] + x[nextRow + i])) * invC;
            }
        }
        set_bnd_dummy(x, W);
    }
}

static void run_A3(int runs) {
    const int W = 128, H = 128, SZ = (W + 2) * (H + 2), ITERS = 20;
    double *x = (double *)malloc((size_t)SZ * sizeof(double));
    double *x0 = (double *)malloc((size_t)SZ * sizeof(double));
    for (int i = 0; i < SZ; i++) x0[i] = (i & 15) * 0.1;
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        memset(x, 0, (size_t)SZ * sizeof(double));
        int iters = (r < 0) ? 1 : ITERS;
        double t0 = now_ms();
        for (int it = 0; it < iters; it++) stencil_kernel(x, x0, 0.25, 0.5, W, H);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = (uint32_t)(int64_t)llround(x[65 * 130 + 65] * 10000.0); }
    }
    free(x); free(x0);
    printf("ORACLE A3 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A4: Shuffled Binary Tree Pointer-Chasing (32B Node64)
 * ============================================================ */
typedef struct Node64 {
    uint64_t hdr;
    struct Node64 *left;
    struct Node64 *right;
    double val;
} Node64;

__attribute__((noinline))
static uint32_t walk_tree64(const Node64 *root, const uint32_t *queries, int nq) {
    uint32_t sum = 0;
    for (int i = 0; i < nq; i++) {
        uint32_t q = queries[i];
        const Node64 *cur = root;
        for (int d = 0; d < 16; d++) {
            cur = (q & 1u) ? cur->right : cur->left;
            q >>= 1;
        }
        sum += (uint32_t)(int32_t)cur->val;
    }
    return sum;
}

static void run_A4(int runs) {
    const int N = (1 << 17) - 1;
    const int NQ = 400000;
    Node64 *t64 = (Node64 *)calloc((size_t)N, sizeof(Node64));
    uint32_t *perm = (uint32_t *)malloc((size_t)N * sizeof(uint32_t));
    for (int i = 0; i < N; i++) perm[i] = (uint32_t)i;
    uint32_t rng = 0x12345678u;
    for (int i = N - 1; i > 0; i--) {
        rng = rng * 1664525u + 1013904223u;
        uint32_t j = rng % (uint32_t)(i + 1);
        uint32_t tmp = perm[i]; perm[i] = perm[j]; perm[j] = tmp;
    }
    for (int i = 0; i < N; i++) {
        uint32_t pi = perm[i];
        t64[pi].val = (double)(i & 255);
        int l = 2 * i + 1, r = 2 * i + 2;
        if (l < N) t64[pi].left = &t64[perm[l]];
        if (r < N) t64[pi].right = &t64[perm[r]];
    }
    uint32_t *qs = (uint32_t *)malloc((size_t)NQ * sizeof(uint32_t));
    for (int i = 0; i < NQ; i++) {
        rng = rng * 1664525u + 1013904223u;
        qs[i] = rng & 0x7fffffffu;
    }
    const Node64 *root = &t64[perm[0]];
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        int nq = (r < 0) ? 1000 : NQ;
        double t0 = now_ms();
        uint32_t s = walk_tree64(root, qs, nq);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = s; }
    }
    free(t64); free(perm); free(qs);
    printf("ORACLE A4 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A5: Flat ASCII Scanner / Tokenizer
 * ============================================================ */
__attribute__((noinline))
static uint32_t scan_ascii(const uint8_t * restrict s, int n) {
    uint32_t toks = 0;
    for (int i = 0; i < n; i++) {
        uint8_t ch = s[i];
        switch (ch) {
            case '{': toks += 1; break;
            case '}': toks += 2; break;
            case '[': toks += 3; break;
            case ']': toks += 4; break;
            case ':': toks += 5; break;
            case ',': toks += 6; break;
            case '"': toks += 7; break;
            case ' ': case '\n': case '\t': break;
            default: toks += (ch & 7u); break;
        }
    }
    return toks;
}

static void run_A5(int runs) {
    const int SLEN = 100000, ITERS = 200;
    uint8_t *sbuf = (uint8_t *)malloc((size_t)SLEN);
    const char *pat = "{\"id\":12345,\"name\":\"alpha\",\"vals\":[1,2,3,4,5],\"ok\":true}\n";
    int plen = (int)strlen(pat);
    for (int i = 0; i < SLEN; i++) sbuf[i] = (uint8_t)pat[i % plen];
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        int iters = (r < 0) ? 2 : ITERS;
        uint32_t sum = 0;
        double t0 = now_ms();
        for (int it = 0; it < iters; it++) {
            uint32_t v = scan_ascii(sbuf, SLEN);
            sum += v;
            mem_barrier_u32(v);
        }
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = sum; }
    }
    free(sbuf);
    printf("ORACLE A5 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A6: Sieve of Eratosthenes (ideal byte-flag array)
 * ============================================================ */
__attribute__((noinline))
static int a6_sieve_byte(uint8_t *flags, int size) {
    int primeCount = 0;
    for (int i = 2; i <= size; i++) {
        if (flags[i - 1]) {
            primeCount++;
            int k = i + i;
            while (k <= size) {
                flags[k - 1] = 0;
                k += i;
            }
        }
    }
    return primeCount;
}

static void run_A6(int runs) {
    static uint8_t flags[5000];
    const int ITERS = 2000;
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        int iters = (r < 0) ? 10 : ITERS;
        uint32_t sum = 0;
        double t0 = now_ms();
        for (int it = 0; it < iters; it++) {
            memset(flags, 1, 5000);
            sum += (uint32_t)a6_sieve_byte(flags, 5000);
        }
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = sum; }
    }
    printf("ORACLE A6 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A7: OOP Diamond Field Updates (Bounce)
 * ============================================================ */
typedef struct { int32_t x, y, xVel, yVel; } Ball;
static inline int32_t iabs32(int32_t v) { return v < 0 ? -v : v; }

__attribute__((noinline))
static int a7_bounce_all(Ball *balls, int n, int steps) {
    int bounces = 0;
    for (int s = 0; s < steps; s++) {
        for (int i = 0; i < n; i++) {
            Ball *b = &balls[i];
            int bounced = 0;
            b->x += b->xVel;
            b->y += b->yVel;
            if (b->x > 500) { b->x = 500; b->xVel = -iabs32(b->xVel); bounced = 1; }
            if (b->x < 0)   { b->x = 0;   b->xVel =  iabs32(b->xVel); bounced = 1; }
            if (b->y > 500) { b->y = 500; b->yVel = -iabs32(b->yVel); bounced = 1; }
            if (b->y < 0)   { b->y = 0;   b->yVel =  iabs32(b->yVel); bounced = 1; }
            if (bounced) bounces++;
        }
    }
    return bounces;
}

static void run_A7(int runs) {
    Ball balls[100];
    const int ITERS = 1000;
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        int iters = (r < 0) ? 10 : ITERS;
        uint32_t sum = 0;
        double t0 = now_ms();
        for (int it = 0; it < iters; it++) {
            g_som_seed = 74755u;
            for (int i = 0; i < 100; i++) {
                balls[i].x = (int32_t)(som_next() % 500u);
                balls[i].y = (int32_t)(som_next() % 500u);
                balls[i].xVel = (int32_t)(som_next() % 300u) - 150;
                balls[i].yVel = (int32_t)(som_next() % 300u) - 150;
            }
            sum += (uint32_t)a7_bounce_all(balls, 100, 50);
        }
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = sum; }
    }
    printf("ORACLE A7 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A8: Bump-Pointer Small Array Allocation Tree (Storage)
 * ============================================================ */
static uint64_t g_bump_buf[1 << 20];
static size_t g_bump_top = 0;
static int g_storage_count = 0;
static int g_leaf_sum = 0;

__attribute__((noinline))
static uint64_t *a8_build_tree(int depth) {
    g_storage_count++;
    if (depth == 1) {
        int len = (int)(som_next() % 10u) + 1;
        g_leaf_sum += len;
        size_t words = 5 + (size_t)len;
        uint64_t *p = &g_bump_buf[g_bump_top];
        g_bump_top += words;
        p[0] = 1;
        p[1] = (uint64_t)len;
        for (int i = 0; i < len; i++) p[5 + i] = 0x7FFB000000000000ULL;
        return p;
    }
    uint64_t *arr = &g_bump_buf[g_bump_top];
    g_bump_top += 9;
    arr[0] = 1;
    arr[1] = 4;
    for (int i = 0; i < 4; i++) arr[5 + i] = (uint64_t)(uintptr_t)a8_build_tree(depth - 1);
    return arr;
}

static void run_A8(int runs) {
    const int ITERS = 200;
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        int iters = (r < 0) ? 2 : ITERS;
        uint32_t sum = 0;
        double t0 = now_ms();
        for (int it = 0; it < iters; it++) {
            g_bump_top = 0;
            g_som_seed = 74755u;
            g_storage_count = 0;
            g_leaf_sum = 0;
            (void)a8_build_tree(7);
            sum += (uint32_t)g_leaf_sum;
        }
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = sum; }
    }
    printf("ORACLE A8 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A9: 2D Closure-Captured Project Stencil (NavierStokes)
 * ============================================================ */
typedef struct { int width, height, rowSize; } FluidEnv;

__attribute__((noinline))
static void a9_project_pass(const FluidEnv *env, double *u, double *v, double *p, double *div) {
    int w = env->width, h = env->height, rs = env->rowSize;
    double scale = -0.5 / 128.0;
    for (int j = 1; j <= h; j++) {
        int row = j * rs;
        int prevRow = (j - 1) * rs;
        int prevVal = row - 1;
        int curRow = row;
        int nextVal = row + 1;
        int nextRow = (j + 1) * rs;
        for (int i = 1; i <= w; i++) {
            div[++curRow] = scale * (u[++nextVal] - u[++prevVal] + v[++nextRow] - v[++prevRow]);
            p[curRow] = 0.0;
        }
    }
}

static void run_A9(int runs) {
    FluidEnv env = {128, 128, 130};
    const int N = 130 * 130, ITERS = 1200;
    double *u = (double *)calloc((size_t)N, sizeof(double));
    double *v = (double *)calloc((size_t)N, sizeof(double));
    double *p = (double *)calloc((size_t)N, sizeof(double));
    double *div = (double *)calloc((size_t)N, sizeof(double));
    for (int i = 0; i < N; i++) { u[i] = (i & 7) * 0.1; v[i] = (i & 15) * 0.05; }
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        memset(p, 0, (size_t)N * sizeof(double));
        memset(div, 0, (size_t)N * sizeof(double));
        int iters = (r < 0) ? 10 : ITERS;
        double t0 = now_ms();
        for (int it = 0; it < iters; it++) a9_project_pass(&env, u, v, p, div);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = (uint32_t)(int64_t)llround(div[131] * 100000000.0); }
    }
    free(u); free(v); free(p); free(div);
    printf("ORACLE A9 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A10: zlib adler32 (bh) 16-unrolled Uint8Array
 * ============================================================ */
__attribute__((noinline))
static uint32_t a10_adler32(uint32_t a, const uint8_t *d, uint32_t b, uint32_t c) {
    uint32_t e = a >> 16;
    uint32_t f = a & 65535u;
    uint32_t i = f, j = b, l = c, k = e;
    if (c > 5551u) {
        do {
            l -= 5552u;
            uint32_t cnt = 347u;
            uint32_t g = k, o = j, m = i;
            uint32_t D = 0, E = 0;
            while (1) {
                uint32_t n = d[o] + m;
                uint32_t p = n + d[o + 1];
                uint32_t q = p + d[o + 2];
                uint32_t r = q + d[o + 3];
                uint32_t s = r + d[o + 4];
                uint32_t t = s + d[o + 5];
                uint32_t u = t + d[o + 6];
                uint32_t v = u + d[o + 7];
                uint32_t w = v + d[o + 8];
                uint32_t x = w + d[o + 9];
                uint32_t y = x + d[o + 10];
                uint32_t z = y + d[o + 11];
                uint32_t A = z + d[o + 12];
                uint32_t B = A + d[o + 13];
                uint32_t C = B + d[o + 14];
                D = C + d[o + 15];
                E = n + g + p + q + r + s + t + u + v + w + x + y + z + A + B + C + D;
                if (--cnt == 0) break;
                g = E; o += 16; m = D;
            }
            j += 5552u;
            i = D % 65521u;
            k = E % 65521u;
        } while (l > 5551u);
    }
    while (l >= 16u) {
        l -= 16u;
        uint32_t s0 = i + d[j]; uint32_t s1 = s0 + d[j+1]; uint32_t s2 = s1 + d[j+2]; uint32_t s3 = s2 + d[j+3];
        uint32_t s4 = s3 + d[j+4]; uint32_t s5 = s4 + d[j+5]; uint32_t s6 = s5 + d[j+6]; uint32_t s7 = s6 + d[j+7];
        uint32_t s8 = s7 + d[j+8]; uint32_t s9 = s8 + d[j+9]; uint32_t s10 = s9 + d[j+10]; uint32_t s11 = s10 + d[j+11];
        uint32_t s12 = s11 + d[j+12]; uint32_t s13 = s12 + d[j+13]; uint32_t s14 = s13 + d[j+14]; uint32_t s15 = s14 + d[j+15];
        k += s0+s1+s2+s3+s4+s5+s6+s7+s8+s9+s10+s11+s12+s13+s14+s15;
        i = s15; j += 16u;
    }
    while (l-- > 0u) { i += d[j++]; k += i; }
    return ((k % 65521u) << 16) | (i % 65521u);
}

static void run_A10(int runs) {
    uint8_t *buf = (uint8_t *)malloc(65536);
    for (int i = 0; i < 65536; i++) buf[i] = (uint8_t)((i * 73 + 19) & 255);
    const int ITERS = 1200;
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        int iters = (r < 0) ? 10 : ITERS;
        uint32_t s = 1;
        double t0 = now_ms();
        for (int it = 0; it < iters; it++) s = a10_adler32(s, buf, 0, 65536);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = s; }
    }
    free(buf);
    printf("ORACLE A10 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A11: Havlak-style Vector resize churn
 * ============================================================ */
__attribute__((noinline))
static uint32_t a11_resize_churn(int rounds) {
    uint32_t sum = 0;
    for (int r = 0; r < rounds; r++) {
        int cap = 16;
        int *arr = (int *)malloc((size_t)cap * sizeof(int));
        for (int i = 0; i < 600; i++) {
            if (i >= cap) {
                int ncap = cap * 2;
                int *na = (int *)malloc((size_t)ncap * sizeof(int));
                for (int k = 0; k < cap; k++) na[k] = arr[k];
                free(arr);
                arr = na;
                cap = ncap;
            }
            arr[i] = i ^ r;
        }
        sum += (uint32_t)arr[599];
        free(arr);
    }
    return sum;
}

static void run_A11(int runs) {
    const int ROUNDS = 3200;
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        int rounds = (r < 0) ? 20 : ROUNDS;
        double t0 = now_ms();
        uint32_t s = a11_resize_churn(rounds);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = s; }
    }
    printf("ORACLE A11 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A12: Richards Scheduler loop
 * ============================================================ */
typedef struct Task {
    struct Task *link;
    int id, holding, waiting, pending, count;
} Task;

__attribute__((noinline))
static uint32_t a12_richards_sched(Task *head, int iters) {
    uint32_t ran = 0;
    for (int r = 0; r < iters; r++) {
        head->count = 20000;
        head->holding = 0;
        Task *cur = head;
        while (cur != NULL) {
            if (cur->holding || (!cur->pending && cur->waiting)) {
                cur = cur->link;
                if (cur == head && head->holding) break;
            } else {
                ran++;
                cur->count--;
                if (cur->count <= 0) cur->holding = 1;
                cur = cur->link ? cur->link : head;
            }
        }
    }
    return ran;
}

static void run_A12(int runs) {
    const int ITERS = 150;
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        Task t3 = { NULL, 3, 1, 0, 0, 0 };
        Task t2 = { &t3, 2, 0, 1, 0, 0 };
        Task t1 = { &t2, 1, 0, 0, 1, 20000 };
        t3.link = &t1;
        int iters = (r < 0) ? 3 : ITERS;
        double t0 = now_ms();
        uint32_t ran = a12_richards_sched(&t1, iters);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = ran; }
    }
    printf("ORACLE A12 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A13: asm.js LZ77 longest_match + HEAP32[p>>2] + HEAPU8
 * ============================================================ */
__attribute__((noinline))
static uint32_t a13_lz77(const uint8_t *heap8, const int32_t *heap32, int32_t winBase, int32_t prevBase, int32_t n) {
    uint32_t total = 0;
    for (int32_t pos = 256; pos < n - 260; pos += 4) {
        int32_t cur = heap32[(prevBase + ((pos & 32767) << 2)) >> 2];
        int32_t best = 2;
        int32_t chain = 16;
        uint8_t s0 = heap8[winBase + pos];
        uint8_t s1 = heap8[winBase + pos + 1];
        uint8_t se = heap8[winBase + pos + best];
        while (cur > 0 && chain > 0) {
            int32_t m = winBase + cur;
            if (heap8[m + best] == se && heap8[m] == s0 && heap8[m + 1] == s1) {
                int32_t k = 2;
                while (k < 64 && heap8[winBase + pos + k] == heap8[m + k]) k++;
                if (k > best) {
                    best = k;
                    se = heap8[winBase + pos + best];
                    if (best >= 64) break;
                }
            }
            cur = heap32[(prevBase + ((cur & 32767) << 2)) >> 2];
            chain--;
        }
        total += (uint32_t)best;
    }
    return total;
}

static void run_A13(int runs) {
    uint8_t *heap = (uint8_t *)calloc(262144, 1);
    int32_t *heap32 = (int32_t *)heap;
    const int32_t winBase = 0, prevBase = 131072, n13 = 65536;
    for (int i = 0; i < n13; i++) heap[winBase + i] = (uint8_t)((i * 13 + (i >> 3) * 7) & 31);
    int32_t head[1024];
    memset(head, 0, sizeof(head));
    for (int i = 0; i < n13 - 2; i++) {
        int h = ((heap[i] << 5) ^ heap[i + 1]) & 1023;
        heap32[(prevBase + ((i & 32767) << 2)) >> 2] = head[h];
        head[h] = i;
    }
    const int ITERS = 30;
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        int iters = (r < 0) ? 1 : ITERS;
        uint32_t sum = 0;
        double t0 = now_ms();
        for (int it = 0; it < iters; it++) {
            uint32_t v = a13_lz77(heap, heap32, winBase, prevBase, n13);
            sum += v;
            mem_barrier_u32(v);
        }
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = sum; }
    }
    free(heap);
    printf("ORACLE A13 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A14: Box2D-style Vec2 temporaries (escape analysis / SR)
 * ============================================================ */
typedef struct { double x, y; } Vec2;
static inline Vec2 v_add(Vec2 a, Vec2 b) { return (Vec2){a.x + b.x, a.y + b.y}; }
static inline Vec2 v_sub(Vec2 a, Vec2 b) { return (Vec2){a.x - b.x, a.y - b.y}; }
static inline Vec2 v_scale(Vec2 a, double s) { return (Vec2){a.x * s, a.y * s}; }
static inline double v_dot(Vec2 a, Vec2 b) { return a.x * b.x + a.y * b.y; }

__attribute__((noinline))
static double a14_vec2_solver(double *px, double *py, double *vx, double *vy, int n, int iters) {
    double acc = 0.0;
    for (int it = 0; it < iters; it++) {
        for (int i = 0; i < n; i++) {
            Vec2 p = {px[i], py[i]};
            Vec2 v = {vx[i], vy[i]};
            Vec2 nrm = {0.6, 0.8};
            Vec2 dv = v_sub(v, v_scale(nrm, v_dot(v, nrm) * 0.05));
            Vec2 np = v_add(p, v_scale(dv, 0.016));
            px[i] = np.x; py[i] = np.y;
            vx[i] = dv.x; vy[i] = dv.y;
            acc += np.x + np.y;
        }
    }
    return acc;
}

static void run_A14(int runs) {
    const int N = 1024, ITERS = 4000;
    double *px = (double *)malloc((size_t)N * sizeof(double));
    double *py = (double *)malloc((size_t)N * sizeof(double));
    double *vx = (double *)malloc((size_t)N * sizeof(double));
    double *vy = (double *)malloc((size_t)N * sizeof(double));
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        for (int i = 0; i < N; i++) { px[i] = i * 0.1; py[i] = i * 0.2; vx[i] = 1.5; vy[i] = -0.5; }
        int iters = (r < 0) ? 10 : ITERS;
        double t0 = now_ms();
        double acc = a14_vec2_solver(px, py, vx, vy, N, iters);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = (uint32_t)(int64_t)llround(acc * 100.0); }
    }
    free(px); free(py); free(vx); free(vy);
    printf("ORACLE A14 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A14b: RayTrace/Box2D conditional-branch SR with live array guards
 * ============================================================ */
typedef struct { double x, y, z; } HitVec;
typedef struct { int isHit; double dist, nx, ny; } HitInfo;

__attribute__((noinline))
static double a14b_ray_hit(const double *px, const double *py, const double *pz,
                           const double *best, double *out, int n, int iters) {
    double acc = 0.0;
    const double cx = 1.5, cy = -0.5, cz = 2.0;
    for (int it = 0; it < iters; it++) {
        double shift = (double)(it & 7) * 0.25;
        for (int i = 0; i < n; i++) {
            HitVec d = { px[i] - cx + shift, py[i] - cy, pz[i] - cz };
            HitInfo info = { 0, 0.0, 0.0, 0.0 };
            double len2 = d.x * d.x + d.y * d.y + d.z * d.z;
            double t = len2 * 0.05;
            if (t > 0.0 && t < best[i]) {
                double inv = 1.0 / (t + 1.0);
                info.isHit = 1;
                info.dist = t;
                info.nx = d.x * inv;
                info.ny = d.y * inv;
            }
            if (info.isHit) {
                acc += info.dist + info.nx * d.x + info.ny * d.y;
                out[i] = info.dist;
            }
        }
    }
    return acc;
}

static void run_A14b(int runs) {
    const int N = 1024, ITERS = 3000;
    double *px = (double *)malloc((size_t)N * sizeof(double));
    double *py = (double *)malloc((size_t)N * sizeof(double));
    double *pz = (double *)malloc((size_t)N * sizeof(double));
    double *best = (double *)malloc((size_t)N * sizeof(double));
    double *out = (double *)malloc((size_t)N * sizeof(double));
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        for (int i = 0; i < N; i++) {
            px[i] = (double)(i & 31) * 0.25;
            py[i] = (double)((i >> 5) & 31) * 0.25;
            pz[i] = (double)(i & 7) * 0.5;
            best[i] = 1.0 + (double)(i & 15) * 0.2;
            out[i] = 0.0;
        }
        int iters = (r < 0) ? 10 : ITERS;
        double t0 = now_ms();
        double acc = a14b_ray_hit(px, py, pz, best, out, N, iters);
        for (int i = 0; i < N; i++) acc += out[i];
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = (uint32_t)(int64_t)llround(acc * 100.0); }
    }
    free(px); free(py); free(pz); free(best); free(out);
    printf("ORACLE A14b %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A15: 4-way polymorphic OOP execute() dispatch
 * ============================================================ */
typedef struct { int32_t tag, a, b, c; } Constraint;

__attribute__((noinline))
static uint32_t a15_poly_dispatch(Constraint *cs, int n, int iters) {
    uint32_t sum = 0;
    for (int it = 0; it < iters; it++) {
        for (int i = 0; i < n; i++) {
            Constraint *o = &cs[i];
            int32_t r;
            switch (o->tag) {
                case 0: o->c = o->a + o->b; r = o->c; break;
                case 1: o->c = o->a * 3 + o->b; r = o->c; break;
                case 2: o->c = o->a - o->b; r = o->c; break;
                default: o->c = (o->a ^ o->b) + 1; r = o->c; break;
            }
            o->a = (o->a + 1) & 1023;
            sum += (uint32_t)r;
        }
    }
    return sum;
}

static void run_A15(int runs) {
    const int N = 1024, ITERS = 4000;
    Constraint *cs = (Constraint *)malloc((size_t)N * sizeof(Constraint));
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        for (int i = 0; i < N; i++) cs[i] = (Constraint){i & 3, i, (i * 7) & 255, 0};
        int iters = (r < 0) ? 10 : ITERS;
        double t0 = now_ms();
        uint32_t s = a15_poly_dispatch(cs, N, iters);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = s; }
    }
    free(cs);
    printf("ORACLE A15 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A16: Generational aging-nursery graph churn
 * ============================================================ */
typedef struct { int32_t id, count, kids[4]; } ChurnNode;

__attribute__((noinline))
static uint32_t a16_churn(int rounds) {
    uint32_t sum = 0;
    ChurnNode *ring = (ChurnNode *)calloc(2048, sizeof(ChurnNode));
    for (int r = 0; r < rounds; r++) {
        for (int i = 0; i < 512; i++) {
            int slot = (r * 37 + i) & 2047;
            ring[slot].id = i;
            ring[slot].count = i & 3;
            ring[slot].kids[0] = i + r;
            ring[slot].kids[1] = i + 1 + r;
            ring[slot].kids[2] = i + 2 + r;
            ring[slot].kids[3] = i + 3 + r;
            sum += (uint32_t)ring[slot].kids[3];
        }
    }
    asm volatile("" : : "r"(ring) : "memory");
    free(ring);
    return sum;
}

static void run_A16(int runs) {
    const int ROUNDS = 2000;
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        int rounds = ((r < 0) ? 20 : ROUNDS) + g_opaque_i;
        double t0 = now_ms();
        uint32_t s = a16_churn(rounds);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = s; }
    }
    printf("ORACLE A16 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A17: Megamorphic AST Walk (8 distinct shapes + string-keyed lookup)
 * Models TypeScript / EarleyBoyer polymorphic+megamorphic visitors
 * ============================================================ */
typedef struct AstNode {
    int32_t kind;
    int32_t val;
    struct AstNode *left;
    struct AstNode *right;
    uint32_t tag_weight; /* C ideal for weights[node.tag] */
    int32_t extra;
} AstNode;

static uint32_t a17_build_rng = 0x9e3779b9u;
static inline uint32_t a17_rand(void) {
    a17_build_rng = a17_build_rng * 1664525u + 1013904223u;
    return a17_build_rng;
}

static AstNode *a17_build(AstNode *pool, int *idx, int depth) {
    static const uint32_t weights[8] = {1, 2, 3, 5, 7, 11, 13, 17};
    AstNode *nd = &pool[(*idx)++];
    int kind = (int)(a17_rand() & 7u);
    nd->kind = kind;
    nd->val = (int32_t)(a17_rand() & 255u);
    nd->tag_weight = weights[kind];
    nd->extra = (int32_t)((kind * 17 + nd->val) & 127);
    if (depth <= 0) {
        nd->left = NULL;
        nd->right = NULL;
    } else {
        nd->left = a17_build(pool, idx, depth - 1);
        nd->right = a17_build(pool, idx, depth - 1);
    }
    return nd;
}

__attribute__((noinline))
static uint32_t a17_walk(const AstNode *nd) {
    if (!nd) return 0u;
    uint32_t lv = a17_walk(nd->left);
    uint32_t rv = a17_walk(nd->right);
    uint32_t v = (uint32_t)nd->val;
    uint32_t w = nd->tag_weight;
    switch (nd->kind) {
        case 0: return v + w;
        case 1: return lv + rv + w + v;
        case 2: return (lv - rv) + w + (uint32_t)nd->extra;
        case 3: return lv * 3u + rv + w;
        case 4: return (0u - lv) + v + w;
        case 5: return (lv ^ rv) + w + (uint32_t)nd->extra;
        case 6: return (lv + v) ^ (rv + w);
        default: return ((v & 1u) ? lv : rv) + w + (uint32_t)nd->extra;
    }
}

static void run_A17(int runs) {
    const int NODES = (1 << 11) - 1; /* depth 10 => 2047 nodes */
    const int ITERS = 240;
    AstNode *pool = (AstNode *)calloc((size_t)NODES, sizeof(AstNode));
    a17_build_rng = 0x9e3779b9u;
    int idx = 0;
    AstNode *root = a17_build(pool, &idx, 10);
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        int iters = (r < 0) ? 4 : ITERS;
        uint32_t sum = 0;
        double t0 = now_ms();
        for (int it = 0; it < iters; it++) sum += a17_walk(root);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = sum; }
    }
    free(pool);
    printf("ORACLE A17 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A18: High-Pressure Large Loop + Rare Cold Branches (20+ live locals)
 * Models Mandreel / zlib inflate register pressure & live-range splitting
 * ============================================================ */
__attribute__((noinline))
static uint32_t a18_cold1(uint32_t acc, uint32_t a, uint32_t b, uint32_t c) {
    return (acc ^ (a * 2654435761u)) + ror32(b ^ c, 13) + 0x9e3779b9u;
}

__attribute__((noinline))
static uint32_t a18_cold2(uint32_t acc, uint32_t a, uint32_t b) {
    return (acc + (a ^ (b << 7))) * 2246822519u;
}

__attribute__((noinline))
static uint32_t a18_cold3(uint32_t acc, uint32_t x) {
    return ror32(acc + 0x85ebca6bu, 11) ^ (x * 3266489917u);
}

__attribute__((noinline))
static uint32_t a18_loop(const uint32_t * restrict a, const uint32_t * restrict b, int n) {
    uint32_t s0 = 1u, s1 = 2u, s2 = 3u, s3 = 4u;
    uint32_t s4 = 5u, s5 = 6u, s6 = 7u, s7 = 8u;
    uint32_t s8 = 9u, s9 = 10u, s10 = 11u, s11 = 12u;
    uint32_t s12 = 13u, s13 = 14u, s14 = 15u, s15 = 16u;
    uint32_t idx0 = 0u, idx1 = 17u, acc = 0x12345678u, mix = 0x9abcdef0u;
    for (int i = 0; i < n; i++) {
        uint32_t va = a[idx0 & 4095u];
        uint32_t vb = b[idx1 & 4095u];
        s0 = (s0 + va) ^ s15;
        s1 = (s1 + vb) ^ s0;
        s2 = (s2 + s1) + (va & 255u);
        s3 = (s3 ^ s2) + s14;
        s4 = (s4 + s3) ^ (vb >> 3);
        s5 = (s5 + s4) + s13;
        s6 = (s6 ^ s5) + va;
        s7 = (s7 + s6) ^ s12;
        s8 = (s8 + s7) + (vb & 511u);
        s9 = (s9 ^ s8) + s11;
        s10 = (s10 + s9) ^ (va >> 2);
        s11 = (s11 + s10) + s5;
        s12 = (s12 ^ s11) + vb;
        s13 = (s13 + s12) ^ s4;
        s14 = (s14 + s13) + s2;
        s15 = (s15 ^ s14) + s7;
        mix = mix + (s0 ^ s5 ^ s10 ^ s15);
        acc = acc + (s3 + s8 + s13) ^ mix;
        idx0 = idx0 + 3u + (va & 1u);
        idx1 = idx1 + 5u + (vb & 1u);
        if ((i & 0x3ffff) == 0x3ffff) {
            acc = a18_cold1(acc, s0, s7, s15);
        }
        if ((i & 0x7ffff) == 0x55555) {
            mix = a18_cold2(mix, s3, s11);
        }
        if ((i & 0xfffff) == 0xaaaaa) {
            acc = a18_cold3(acc, idx0 ^ idx1);
        }
    }
    return s0 ^ s1 ^ s2 ^ s3 ^ s4 ^ s5 ^ s6 ^ s7 ^
           s8 ^ s9 ^ s10 ^ s11 ^ s12 ^ s13 ^ s14 ^ s15 ^
           idx0 ^ idx1 ^ acc ^ mix;
}

static void run_A18(int runs) {
    uint32_t *a = (uint32_t *)malloc(4096 * sizeof(uint32_t));
    uint32_t *b = (uint32_t *)malloc(4096 * sizeof(uint32_t));
    for (int i = 0; i < 4096; i++) {
        a[i] = (uint32_t)i * 2654435761u + 17u;
        b[i] = (uint32_t)i * 2246822519u + 31u;
    }
    const int N = 750000;
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        int n = (r < 0) ? 10000 : N;
        double t0 = now_ms();
        uint32_t s = a18_loop(a, b, n);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = s; }
    }
    free(a); free(b);
    printf("ORACLE A18 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A19: Short-Lived Script Startup + Single-Call OSR Entry
 * 40 small helper functions called 5 times each + 1-call OSR loop
 * ============================================================ */
#define DEF_H(ID, K, S) \
    __attribute__((noinline)) static uint32_t a19_h##ID(uint32_t x) { \
        return ((x * (K##u)) + (S##u)) ^ (x >> ((ID) & 7)); \
    }

DEF_H(0,  1103515245, 12345) DEF_H(1,  1664525, 1013904223) DEF_H(2,  214013, 2531011)
DEF_H(3,  69069, 1)          DEF_H(4,  134775813, 1)        DEF_H(5,  1140671485, 12820163)
DEF_H(6,  22695477, 1)       DEF_H(7,  16807, 17)           DEF_H(8,  48271, 29)
DEF_H(9,  65539, 37)         DEF_H(10, 2654435761, 41)      DEF_H(11, 2246822519, 43)
DEF_H(12, 3266489917, 47)    DEF_H(13, 668265263, 53)       DEF_H(14, 374761393, 59)
DEF_H(15, 1274126177, 61)    DEF_H(16, 1597334677, 67)      DEF_H(17, 2039874611, 71)
DEF_H(18, 2584917313, 73)    DEF_H(19, 3141592653, 79)      DEF_H(20, 2718281829, 83)
DEF_H(21, 1414213563, 89)    DEF_H(22, 1732050809, 97)      DEF_H(23, 2236067979, 101)
DEF_H(24, 3628801, 103)      DEF_H(25, 39916801, 107)       DEF_H(26, 479001601, 109)
DEF_H(27, 1309, 13849)       DEF_H(28, 757, 113)            DEF_H(29, 1299709, 127)
DEF_H(30, 15485863, 131)     DEF_H(31, 32452843, 137)       DEF_H(32, 49979687, 139)
DEF_H(33, 67867967, 149)     DEF_H(34, 86028121, 151)       DEF_H(35, 104395301, 157)
DEF_H(36, 122949823, 163)    DEF_H(37, 141650939, 167)      DEF_H(38, 160481183, 173)
DEF_H(39, 179424673, 179)

__attribute__((noinline))
static uint32_t a19_call_helpers(uint32_t x) {
    for (int i = 0; i < 5; i++) {
        uint32_t v = x + (uint32_t)i;
        x = a19_h0(v) ^ a19_h1(x) ^ a19_h2(v) ^ a19_h3(x) ^ a19_h4(v)
          ^ a19_h5(x) ^ a19_h6(v) ^ a19_h7(x) ^ a19_h8(v) ^ a19_h9(x)
          ^ a19_h10(v) ^ a19_h11(x) ^ a19_h12(v) ^ a19_h13(x) ^ a19_h14(v)
          ^ a19_h15(x) ^ a19_h16(v) ^ a19_h17(x) ^ a19_h18(v) ^ a19_h19(x)
          ^ a19_h20(v) ^ a19_h21(x) ^ a19_h22(v) ^ a19_h23(x) ^ a19_h24(v)
          ^ a19_h25(x) ^ a19_h26(v) ^ a19_h27(x) ^ a19_h28(v) ^ a19_h29(x)
          ^ a19_h30(v) ^ a19_h31(x) ^ a19_h32(v) ^ a19_h33(x) ^ a19_h34(v)
          ^ a19_h35(x) ^ a19_h36(v) ^ a19_h37(x) ^ a19_h38(v) ^ a19_h39(x);
    }
    return x;
}

__attribute__((noinline))
static uint32_t a19_osr(int iters, uint32_t seed) {
    uint32_t a = seed, b = seed ^ 0x55aa55aau, c = 1234567u;
    uint32_t arr[64];
    for (int i = 0; i < 64; i++) arr[i] = (uint32_t)i * 31u + seed;
    for (int i = 0; i < iters; i++) {
        uint32_t idx = (uint32_t)i & 63u;
        uint32_t v = arr[idx];
        a = (a + v) ^ (b >> 3);
        b = (b * 1664525u + 1013904223u) ^ a;
        c = c + (a ^ b);
        arr[idx] = c;
    }
    return a ^ b ^ c ^ arr[31];
}

static void run_A19(int runs) {
    const int ITERS = 3000000 + g_opaque_i;
    uint32_t seed0 = 0x13579bdfu ^ g_opaque_u;
    double times[64];
    uint32_t chk = 0;
    for (int r = 0; r < runs; r++) {
        double t0 = now_ms();
        uint32_t s = a19_call_helpers(seed0);
        s ^= a19_osr(ITERS, s);
        mem_barrier_u32(s);
        double dt = now_ms() - t0;
        times[r] = dt;
        chk = s;
    }
    printf("ORACLE A19 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A20: Splay-Tree Working-Set Churn + Payload Arrays
 * Mechanical-sympathy ceiling: slab free-list recycling
 * ============================================================ */
typedef struct {
    int32_t arr[10];
    int32_t tag;
} A20Payload;

typedef struct A20Node {
    int32_t key;
    struct A20Node *left;
    struct A20Node *right;
    A20Payload payload;
} A20Node;

typedef struct {
    A20Node *pool;
    A20Node *free_list;
    size_t cap;
    size_t used;
    A20Node *root;
} A20Tree;

static void a20_tree_init(A20Tree *t, size_t cap) {
    t->pool = (A20Node *)malloc(cap * sizeof(A20Node));
    t->free_list = NULL;
    t->cap = cap;
    t->used = 0;
    t->root = NULL;
}

static void a20_tree_free(A20Tree *t) {
    free(t->pool);
    t->pool = NULL;
    t->free_list = NULL;
    t->root = NULL;
}

static inline A20Node *a20_alloc(A20Tree *t) {
    if (t->free_list) {
        A20Node *nd = t->free_list;
        t->free_list = nd->left;
        return nd;
    }
    return &t->pool[t->used++];
}

static inline void a20_release(A20Tree *t, A20Node *nd) {
    nd->left = t->free_list;
    t->free_list = nd;
}

static void a20_splay(A20Tree *t, int32_t key) {
    A20Node *root = t->root;
    if (!root) return;
    A20Node dummy;
    dummy.left = NULL;
    dummy.right = NULL;
    A20Node *left = &dummy;
    A20Node *right = &dummy;
    for (;;) {
        if (key < root->key) {
            if (!root->left) break;
            if (key < root->left->key) {
                A20Node *tmp = root->left;
                root->left = tmp->right;
                tmp->right = root;
                root = tmp;
                if (!root->left) break;
            }
            right->left = root;
            right = root;
            root = root->left;
        } else if (key > root->key) {
            if (!root->right) break;
            if (key > root->right->key) {
                A20Node *tmp = root->right;
                root->right = tmp->left;
                tmp->left = root;
                root = tmp;
                if (!root->right) break;
            }
            left->right = root;
            left = root;
            root = root->right;
        } else {
            break;
        }
    }
    left->right = root->left;
    right->left = root->right;
    root->left = dummy.right;
    root->right = dummy.left;
    t->root = root;
}

static inline void a20_fill_payload(A20Payload *p, int32_t tag) {
    for (int j = 0; j < 10; j++) p->arr[j] = j;
    p->arr[tag & 7] = (tag * 3) & 255;
    p->tag = tag;
}

static void a20_insert(A20Tree *t, int32_t key, int32_t tag) {
    if (!t->root) {
        A20Node *nd = a20_alloc(t);
        nd->key = key;
        nd->left = NULL;
        nd->right = NULL;
        a20_fill_payload(&nd->payload, tag);
        t->root = nd;
        return;
    }
    a20_splay(t, key);
    if (t->root->key == key) {
        a20_fill_payload(&t->root->payload, tag);
        return;
    }
    A20Node *nd = a20_alloc(t);
    nd->key = key;
    a20_fill_payload(&nd->payload, tag);
    if (key < t->root->key) {
        nd->left = t->root->left;
        nd->right = t->root;
        t->root->left = NULL;
    } else {
        nd->right = t->root->right;
        nd->left = t->root;
        t->root->right = NULL;
    }
    t->root = nd;
}

static void a20_remove(A20Tree *t, int32_t key) {
    if (!t->root) return;
    a20_splay(t, key);
    if (t->root->key != key) return;
    A20Node *removed = t->root;
    if (!t->root->left) {
        t->root = t->root->right;
    } else {
        A20Node *right_sub = t->root->right;
        t->root = t->root->left;
        a20_splay(t, key);
        t->root->right = right_sub;
    }
    a20_release(t, removed);
}

static uint32_t a20_checksum(A20Node *root) {
    if (!root) return 0;
    A20Node *stack[2048];
    int sp = 0;
    stack[sp++] = root;
    uint32_t chk = 0;
    while (sp > 0) {
        A20Node *nd = stack[--sp];
        uint32_t asum = 0;
        for (int j = 0; j < 10; j++) asum += (uint32_t)nd->payload.arr[j];
        chk += (uint32_t)nd->key + (uint32_t)nd->payload.tag + asum;
        if (nd->left) stack[sp++] = nd->left;
        if (nd->right) stack[sp++] = nd->right;
    }
    return chk;
}

__attribute__((noinline))
static uint32_t a20_workload(int tree_n, int iters, uint32_t seed) {
    A20Tree tree;
    a20_tree_init(&tree, (size_t)tree_n + 4);
    int32_t *live_keys = (int32_t *)malloc((size_t)tree_n * sizeof(int32_t));
    uint32_t rng = seed;
    for (int i = 0; i < tree_n; i++) {
        rng = rng * 1664525u + 1013904223u;
        int32_t key = (int32_t)(((rng & 0x0007ffffu) << 11) | (uint32_t)i);
        live_keys[i] = key;
        a20_insert(&tree, key, i);
    }
    for (int i = 0; i < iters; i++) {
        int slot = i & (tree_n - 1);
        int32_t old_key = live_keys[slot];
        a20_remove(&tree, old_key);
        rng = rng * 1664525u + 1013904223u;
        int32_t new_key = (int32_t)(((rng & 0x0007ffffu) << 11) | (uint32_t)slot);
        live_keys[slot] = new_key;
        a20_insert(&tree, new_key, tree_n + i);
    }
    uint32_t chk = a20_checksum(tree.root);
    free(live_keys);
    a20_tree_free(&tree);
    return chk;
}

static void run_A20(int runs) {
    const int TREE_N = 2048;
    const int ITERS = 30000 + g_opaque_i;
    uint32_t seed = 0x12345678u ^ g_opaque_u;
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        int iters = (r < 0) ? 500 : ITERS;
        double t0 = now_ms();
        uint32_t s = a20_workload(TREE_N, iters, seed);
        mem_barrier_u32(s);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = s; }
    }
    printf("ORACLE A20 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A21: PDF Stream Lexer + Array push/splice Token Buffer
 * ============================================================ */
typedef struct {
    int kind;
    int32_t val;
    int len;
} A21Tok;

typedef struct {
    int kind; /* 0 = raw, 1 = xor */
    const uint8_t *bytes;
    int pos;
    int end;
    uint8_t key;
} A21Stream;

static inline int a21_get_byte(A21Stream *s) {
    if (s->pos >= s->end) return -1;
    uint8_t b = s->bytes[s->pos++];
    return s->kind ? (int)(b ^ s->key) : (int)b;
}

static inline int a21_peek_byte(const A21Stream *s) {
    if (s->pos >= s->end) return -1;
    uint8_t b = s->bytes[s->pos];
    return s->kind ? (int)(b ^ s->key) : (int)b;
}

static const char * const A21_OPS = "|BT|ET|Tf|Td|Tj|cm|rg|RG|re|f|m|l|c|S|q|Q|";

static uint8_t *a21_build_buf(int size) {
    static const char * const snippets[5] = {
        "BT /F1 12 Tf 10 20 Td (ab) Tj ET ",
        "1 0 0 1 120 -45 cm 0 1 0 rg q Q ",
        "10 20 300 400 re f [1 2 3] m 5 6 l S ",
        "BT 24 Tf -15 80 Td 0 0 1 RG ET ",
        "q 2 0 0 2 -30 40 cm 99 100 c S Q "
    };
    uint8_t *buf = (uint8_t *)malloc((size_t)size);
    int pos = 0, si = 0;
    while (pos < size) {
        const char *s = snippets[si % 5];
        si++;
        for (int i = 0; s[i] && pos < size; i++) buf[pos++] = (uint8_t)s[i];
    }
    int half = size >> 1;
    for (int i = half; i < size; i++) buf[i] ^= 0x5au;
    return buf;
}

__attribute__((noinline))
static void a21_lex_stream(A21Stream *s, A21Tok *tokens, int *ntok, uint32_t *chk_io, int *batches_io) {
    uint32_t chk = *chk_io;
    int batches = *batches_io;
    int n = *ntok;
    for (;;) {
        int ch = a21_get_byte(s);
        while (ch >= 0 && ch <= 32) ch = a21_get_byte(s);
        if (ch < 0) break;

        if ((ch >= 48 && ch <= 57) || (ch == 45 && a21_peek_byte(s) >= 48 && a21_peek_byte(s) <= 57)) {
            int neg = 0, len = 1;
            if (ch == 45) {
                neg = 1;
                ch = a21_get_byte(s);
                len++;
            }
            uint32_t val = (uint32_t)(ch - 48);
            for (;;) {
                int pk = a21_peek_byte(s);
                if (pk >= 48 && pk <= 57) {
                    val = val * 10u + (uint32_t)(a21_get_byte(s) - 48);
                    len++;
                } else {
                    break;
                }
            }
            int32_t sval = neg ? (int32_t)(0u - val) : (int32_t)val;
            tokens[n].kind = 1;
            tokens[n].val = sval;
            tokens[n].len = len;
            n++;
        } else if ((ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || ch == 47) {
            char op[5];
            op[0] = (char)ch;
            int len = 1;
            for (int k = 1; k < 4; k++) {
                int pk = a21_peek_byte(s);
                if ((pk >= 65 && pk <= 90) || (pk >= 97 && pk <= 122) || (pk >= 48 && pk <= 57)) {
                    op[len++] = (char)a21_get_byte(s);
                } else {
                    break;
                }
            }
            op[len] = '\0';
            const char *found = strstr(A21_OPS, op);
            int idx = found ? (int)(found - A21_OPS) : -1;
            tokens[n].kind = 2;
            tokens[n].val = idx;
            tokens[n].len = len;
            n++;
        } else {
            tokens[n].kind = 3;
            tokens[n].val = ch;
            tokens[n].len = 1;
            n++;
        }

        if (n >= 16) {
            for (int j = 0; j < 4; j++) {
                A21Tok t = tokens[j];
                chk = chk * 1664525u + 1013904223u + (uint32_t)(t.kind << 8) + (uint32_t)t.val + (uint32_t)t.len;
            }
            memmove(tokens, tokens + 4, (size_t)(n - 4) * sizeof(A21Tok));
            n -= 4;
            batches++;
            if ((batches & 7) == 0 && n >= 8) {
                A21Tok mt = tokens[2];
                chk ^= (uint32_t)mt.val + (uint32_t)(mt.len << 4) + (uint32_t)mt.kind;
                memmove(tokens + 2, tokens + 3, (size_t)(n - 3) * sizeof(A21Tok));
                n--;
            }
        }
    }
    *ntok = n;
    *chk_io = chk;
    *batches_io = batches;
}

static void run_A21(int runs) {
    const int SZ = 65536;
    const int HALF = SZ >> 1;
    const int ITERS = 10 + g_opaque_i;
    uint8_t *buf = a21_build_buf(SZ);
    A21Tok tokens[64];
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        int iters = (r < 0) ? 1 : ITERS;
        double t0 = now_ms();
        uint32_t c = 0x2468ace1u ^ g_opaque_u;
        int batches = 0, ntok = 0;
        for (int it = 0; it < iters; it++) {
            A21Stream s0 = { 0, buf, 0, HALF, 0 };
            A21Stream s1 = { 1, buf, HALF, SZ, 0x5au };
            a21_lex_stream(&s0, tokens, &ntok, &c, &batches);
            a21_lex_stream(&s1, tokens, &ntok, &c, &batches);
        }
        for (int j = 0; j < ntok; j++) {
            A21Tok t = tokens[j];
            c = c * 1664525u + 1013904223u + (uint32_t)(t.kind << 8) + (uint32_t)t.val + (uint32_t)t.len;
        }
        mem_barrier_u32(c);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = c; }
    }
    free(buf);
    printf("ORACLE A21 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A22: Physics Contact Solver with Nested Object Field Chains
 * ============================================================ */
typedef struct {
    double x, y;
} A22Vec2;

typedef struct {
    A22Vec2 *vel;
    double inv_mass;
    double inv_i;
    double ang_vel;
} A22Body;

typedef struct {
    double rAx, rAy, rBx, rBy;
    double normal_mass;
    double tangent_mass;
    double normal_impulse;
    double tangent_impulse;
    double bias;
} A22Point;

typedef struct A22Contact {
    A22Body *bodyA;
    A22Body *bodyB;
    double nx, ny;
    double friction;
    A22Point *points[2];
    struct A22Contact *next;
} A22Contact;

__attribute__((noinline))
static void a22_solve(A22Contact *head, int iters) {
    for (int it = 0; it < iters; it++) {
        for (A22Contact *c = head; c != NULL; c = c->next) {
            double nx = c->nx;
            double ny = c->ny;
            double tx = ny;
            double ty = -nx;
            for (int p = 0; p < 2; p++) {
                A22Point *pt = c->points[p];
                double dvx = c->bodyB->vel->x - pt->rBy * c->bodyB->ang_vel - c->bodyA->vel->x + pt->rAy * c->bodyA->ang_vel;
                double dvy = c->bodyB->vel->y + pt->rBx * c->bodyB->ang_vel - c->bodyA->vel->y - pt->rAx * c->bodyA->ang_vel;
                double vt = dvx * tx + dvy * ty;
                double lambda = pt->tangent_mass * (-vt);
                double maxF = c->friction * pt->normal_impulse;
                double candT = pt->tangent_impulse + lambda;
                if (candT > maxF) candT = maxF;
                double newT = candT < -maxF ? -maxF : candT;
                lambda = newT - pt->tangent_impulse;
                pt->tangent_impulse = newT;
                double px = lambda * tx;
                double py = lambda * ty;
                c->bodyA->vel->x -= c->bodyA->inv_mass * px;
                c->bodyA->vel->y -= c->bodyA->inv_mass * py;
                c->bodyA->ang_vel -= c->bodyA->inv_i * (pt->rAx * py - pt->rAy * px);
                c->bodyB->vel->x += c->bodyB->inv_mass * px;
                c->bodyB->vel->y += c->bodyB->inv_mass * py;
                c->bodyB->ang_vel += c->bodyB->inv_i * (pt->rBx * py - pt->rBy * px);

                double dvx2 = c->bodyB->vel->x - pt->rBy * c->bodyB->ang_vel - c->bodyA->vel->x + pt->rAy * c->bodyA->ang_vel;
                double dvy2 = c->bodyB->vel->y + pt->rBx * c->bodyB->ang_vel - c->bodyA->vel->y - pt->rAx * c->bodyA->ang_vel;
                double vn = dvx2 * nx + dvy2 * ny;
                double nLambda = -pt->normal_mass * (vn - pt->bias);
                double newN = pt->normal_impulse + nLambda;
                if (newN < 0.0) newN = 0.0;
                nLambda = newN - pt->normal_impulse;
                pt->normal_impulse = newN;
                double qx = nLambda * nx;
                double qy = nLambda * ny;
                c->bodyA->vel->x -= c->bodyA->inv_mass * qx;
                c->bodyA->vel->y -= c->bodyA->inv_mass * qy;
                c->bodyA->ang_vel -= c->bodyA->inv_i * (pt->rAx * qy - pt->rAy * qx);
                c->bodyB->vel->x += c->bodyB->inv_mass * qx;
                c->bodyB->vel->y += c->bodyB->inv_mass * qy;
                c->bodyB->ang_vel += c->bodyB->inv_i * (pt->rBx * qy - pt->rBy * qx);
            }
        }
    }
}

static void run_A22(int runs) {
    const int N = 512;
    const int NB = N + 1;
    const int ITERS = 1200 + g_opaque_i;
    A22Vec2 *vels = (A22Vec2 *)malloc((size_t)NB * sizeof(A22Vec2));
    A22Body *bodies = (A22Body *)malloc((size_t)NB * sizeof(A22Body));
    A22Point *pts = (A22Point *)malloc((size_t)(N * 2) * sizeof(A22Point));
    A22Contact *contacts = (A22Contact *)malloc((size_t)N * sizeof(A22Contact));
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        for (int i = 0; i < NB; i++) {
            vels[i].x = ((i % 13) - 6) * 0.25;
            vels[i].y = ((i % 11) - 5) * 0.2;
            bodies[i].vel = &vels[i];
            bodies[i].inv_mass = (i == 0) ? 0.0 : (0.5 + (i % 5) * 0.1);
            bodies[i].inv_i = (i == 0) ? 0.0 : (0.25 + (i % 3) * 0.05);
            bodies[i].ang_vel = ((i % 7) - 3) * 0.1;
        }
        A22Contact *head = NULL;
        for (int i = N - 1; i >= 0; i--) {
            double ang = (i % 8) * 0.25;
            A22Point *p0 = &pts[i * 2];
            A22Point *p1 = &pts[i * 2 + 1];
            *p0 = (A22Point){ 0.2, -0.1, -0.2, 0.1, 0.4, 0.35, 0.0, 0.0, 0.01 };
            *p1 = (A22Point){ -0.15, 0.12, 0.15, -0.12, 0.38, 0.32, 0.0, 0.0, 0.0 };
            contacts[i].bodyA = &bodies[i];
            contacts[i].bodyB = &bodies[i + 1];
            contacts[i].nx = cos(ang);
            contacts[i].ny = sin(ang);
            contacts[i].friction = 0.3;
            contacts[i].points[0] = p0;
            contacts[i].points[1] = p1;
            contacts[i].next = head;
            head = &contacts[i];
        }
        int iters = (r < 0) ? 10 : ITERS;
        double t0 = now_ms();
        a22_solve(head, iters);
        double dt = now_ms() - t0;
        if (r >= 0) {
            double acc = 0.0;
            for (int i = 0; i < NB; i++) {
                acc += bodies[i].vel->x + bodies[i].vel->y + bodies[i].ang_vel;
            }
            uint32_t c = (uint32_t)(int64_t)llround(acc * 100.0);
            mem_barrier_u32(c);
            times[r] = dt;
            chk = c;
        }
    }
    free(vels); free(bodies); free(pts); free(contacts);
    printf("ORACLE A22 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A23: Compiler Scanner + Megamorphic AST + Dict Symbol Table
 * ============================================================ */
typedef struct A23Node {
    int kind;
    int32_t val;
    int32_t tag;
    int32_t op;
    int32_t cnt;
    int32_t line;
    int32_t name_len;
    struct A23Node *a;
    struct A23Node *b;
} A23Node;

typedef struct {
    const char *src;
    int start;
    int len;
    uint32_t hash;
    int32_t count;
} A23SymEntry;

static char *a23_build_source(int target_len) {
    static const char * const prefixes[8] = { "val", "node", "item", "count", "index", "state", "cache", "scope" };
    static const char * const kw[10] = { "function", "return", "const", "let", "class", "while", "switch", "if", "else", "for" };
    char names[80][16];
    for (int p = 0; p < 8; p++) {
        for (int s = 0; s < 10; s++) {
            snprintf(names[p * 10 + s], 16, "%s%d", prefixes[p], s);
        }
    }
    char *buf = (char *)malloc((size_t)target_len + 256);
    int len = 0, i = 0;
    while (len < target_len) {
        const char *a = names[i % 80];
        const char *b = names[(i * 7 + 3) % 80];
        const char *c = names[(i * 13 + 11) % 80];
        const char *k = kw[i % 10];
        int n1 = (i * 17 + 5) % 97;
        int n2 = (i * 29 + 1) % 53;
        int wrote = snprintf(buf + len, (size_t)(target_len + 256 - len),
                             "%s %s = %s(%d) + %s * %d; return %s - %s;\n",
                             k, a, b, n1, c, n2, a, b);
        if (wrote <= 0) break;
        len += wrote;
        i++;
    }
    buf[target_len] = '\0';
    return buf;
}

static int32_t a23_sym_inc(A23SymEntry *tab, int cap, const char *src, int start, int len) {
    uint32_t h = 2166136261u;
    for (int i = 0; i < len; i++) {
        h ^= (uint8_t)src[start + i];
        h *= 16777619u;
    }
    uint32_t idx = h & (uint32_t)(cap - 1);
    for (;;) {
        A23SymEntry *e = &tab[idx];
        if (e->len == 0) {
            e->src = src;
            e->start = start;
            e->len = len;
            e->hash = h;
            e->count = 1;
            return 1;
        }
        if (e->hash == h && e->len == len && memcmp(e->src + e->start, src + start, (size_t)len) == 0) {
            return ++e->count;
        }
        idx = (idx + 1u) & (uint32_t)(cap - 1);
    }
}

static uint32_t a23_eval(const A23Node *nd) {
    switch (nd->kind) {
        case 0: return (uint32_t)(nd->cnt * 3 + nd->name_len);
        case 1: return (uint32_t)(nd->val + nd->tag);
        case 2: return (a23_eval(nd->a) + a23_eval(nd->b)) ^ (uint32_t)nd->op;
        case 3: return a23_eval(nd->a) * 5u + a23_eval(nd->b);
        case 4: return (a23_eval(nd->a) + (uint32_t)nd->name_len) * 3u;
        default: return a23_eval(nd->a) + (uint32_t)nd->line;
    }
}

__attribute__((noinline))
static uint32_t a23_scan_parse(const char *src, int n, A23Node *pool, A23SymEntry *sym_tab) {
    memset(sym_tab, 0, 256 * sizeof(A23SymEntry));
    int pos = 0, used = 0;
    uint32_t tok_cnt = 0, op_cnt = 0, num_sum = 0, ast_sum = 0;
    int32_t line = 1, last_op = 43;
    A23Node *pending = NULL;

    while (pos < n) {
        int ch = (uint8_t)src[pos];
        switch (ch) {
            case 32: case 9: case 13:
                pos++;
                break;
            case 10:
                line++;
                pos++;
                break;
            case 43: case 45: case 42: case 47:
            case 61: case 60: case 62: case 38:
            case 124: case 94: case 33: case 58: case 63:
                last_op = ch;
                op_cnt++;
                tok_cnt++;
                pos++;
                break;
            case 40: case 41: case 123: case 125:
            case 91: case 93: case 44: case 59: case 46:
                tok_cnt++;
                if (ch == 59 && pending) {
                    A23Node ret_nd = { 5, 0, 0, 0, 0, line, 0, pending, NULL };
                    ast_sum += a23_eval(&ret_nd);
                    pending = NULL;
                    used = 0;
                }
                pos++;
                break;
            default:
                if (ch >= 48 && ch <= 57) {
                    uint32_t v = (uint32_t)(ch - 48);
                    pos++;
                    while (pos < n) {
                        int d = (uint8_t)src[pos];
                        if (d >= 48 && d <= 57) { v = v * 10u + (uint32_t)(d - 48); pos++; }
                        else break;
                    }
                    num_sum += v;
                    tok_cnt++;
                    A23Node *nd = &pool[used++];
                    nd->kind = 1; nd->val = (int32_t)v; nd->tag = (int32_t)(tok_cnt & 7u);
                    if (!pending) {
                        pending = nd;
                    } else {
                        A23Node *cn = &pool[used++];
                        cn->kind = 3; cn->a = pending; cn->b = nd;
                        pending = cn;
                    }
                } else if ((ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || ch == 95) {
                    int start = pos;
                    pos++;
                    while (pos < n) {
                        int c = (uint8_t)src[pos];
                        if ((c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 95) pos++;
                        else break;
                    }
                    int ilen = pos - start;
                    int32_t cnt = a23_sym_inc(sym_tab, 256, src, start, ilen);
                    tok_cnt++;
                    A23Node *idn = &pool[used++];
                    idn->kind = 0; idn->cnt = cnt; idn->name_len = ilen;
                    if (!pending) {
                        A23Node *as = &pool[used++];
                        as->kind = 4; as->a = idn; as->name_len = ilen;
                        pending = as;
                    } else {
                        A23Node *bn = &pool[used++];
                        bn->kind = 2; bn->op = last_op; bn->a = pending; bn->b = idn;
                        pending = bn;
                    }
                } else {
                    pos++;
                }
                break;
        }
    }
    if (pending) ast_sum += a23_eval(pending);
    uint32_t sym_sum = 0;
    for (int i = 0; i < 256; i++) sym_sum += (uint32_t)sym_tab[i].count;
    return (tok_cnt * 17u) ^ (op_cnt * 31u) ^ num_sum ^ ast_sum ^ (sym_sum * 13u);
}

static void run_A23(int runs) {
    const int LEN = 16384;
    const int ITERS = 24 + g_opaque_i;
    char *src = a23_build_source(LEN);
    A23Node *pool = (A23Node *)malloc(4096 * sizeof(A23Node));
    A23SymEntry *sym_tab = (A23SymEntry *)malloc(256 * sizeof(A23SymEntry));
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        int iters = (r < 0) ? 1 : ITERS;
        double t0 = now_ms();
        uint32_t s = 0x13572468u ^ g_opaque_u;
        for (int it = 0; it < iters; it++) {
            s = s * 1664525u + 1013904223u + a23_scan_parse(src, LEN, pool, sym_tab);
        }
        mem_barrier_u32(s);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = s; }
    }
    free(src); free(pool); free(sym_tab);
    printf("ORACLE A23 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * A24: RegExp exec / test Throughput (hand-rolled C scanners)
 * ============================================================ */
static char *a24_build_corpus(int target_len) {
    static const char * const lines[5] = {
        "visit http://alpha.example.com/v1/assets/app.js for function details; ",
        "docs at https://sub-2.domain.org/api_9/index.html return const class data. ",
        "note functional returned constant myclass meanwhile switched are not keywords! ",
        "while checking switch cases see http://cdn.net/pkg/core_1.2.min.js ok. ",
        "another https://mirror.io/docs/guide/ref-3.txt and function return const end.\n"
    };
    char *buf = (char *)malloc((size_t)target_len + 256);
    int len = 0, i = 0;
    while (len < target_len) {
        const char *ln = lines[i % 5];
        int l = (int)strlen(ln);
        memcpy(buf + len, ln, (size_t)l);
        len += l;
        i++;
    }
    buf[target_len] = '\0';
    return buf;
}

static inline int a24_is_word(unsigned char c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_';
}
static inline int a24_is_host(unsigned char c) {
    return (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '.' || c == '_' || c == '-';
}
static inline int a24_is_path(unsigned char c) {
    return a24_is_host(c) || c == '/';
}

__attribute__((noinline))
static uint32_t a24_workload(const char *corpus, int clen, const char * const *cands, const int *cand_lens, int nc, int iters) {
    static const char * const kws[6] = { "function", "return", "const", "class", "while", "switch" };
    static const int kwl[6] = { 8, 6, 5, 5, 5, 6 };
    uint32_t chk = 0;
    for (int it = 0; it < iters; it++) {
        /* Pattern 1: /https?:\/\/[a-z0-9._-]+\/[a-z0-9_\/.-]+/g */
        const char *p = corpus;
        const char *end = corpus + clen;
        while (p < end) {
            const char *h = (const char *)memchr(p, 'h', (size_t)(end - p));
            if (!h) break;
            if (end - h >= 9 && memcmp(h, "http", 4) == 0) {
                const char *q = h + 4;
                if (*q == 's') q++;
                if (end - q >= 5 && q[0] == ':' && q[1] == '/' && q[2] == '/') {
                    q += 3;
                    const char *hs = q;
                    while (q < end && a24_is_host((unsigned char)*q)) q++;
                    if (q > hs && q < end && *q == '/') {
                        q++;
                        const char *ps = q;
                        while (q < end && a24_is_path((unsigned char)*q)) q++;
                        if (q > ps) {
                            int mlen = (int)(q - h);
                            int midx = (int)(h - corpus);
                            chk += (uint32_t)(mlen * 3 + (midx & 1023));
                            p = q;
                            continue;
                        }
                    }
                }
            }
            p = h + 1;
        }
        /* Pattern 2: /\b(function|return|const|class|while|switch)\b/g */
        for (int i = 0; i < clen; i++) {
            unsigned char ch = (unsigned char)corpus[i];
            if (ch != 'f' && ch != 'r' && ch != 'c' && ch != 'w' && ch != 's') continue;
            if (i > 0 && a24_is_word((unsigned char)corpus[i - 1])) continue;
            for (int k = 0; k < 6; k++) {
                int l = kwl[k];
                if (corpus[i] == kws[k][0] && i + l <= clen &&
                    memcmp(corpus + i, kws[k], (size_t)l) == 0 &&
                    (i + l == clen || !a24_is_word((unsigned char)corpus[i + l]))) {
                    chk += (uint32_t)(l * 5 + (i & 511));
                    i += l - 1;
                    break;
                }
            }
        }
        /* Pattern 3: /^[a-zA-Z_][a-zA-Z0-9_]{2,24}$/ */
        int ok = 0;
        for (int j = 0; j < 10000; j++) {
            int ci = j % nc;
            const char *s = cands[ci];
            int l = cand_lens[ci];
            if (l >= 3 && l <= 25) {
                unsigned char c0 = (unsigned char)s[0];
                if ((c0 >= 'a' && c0 <= 'z') || (c0 >= 'A' && c0 <= 'Z') || c0 == '_') {
                    int good = 1;
                    for (int m = 1; m < l; m++) {
                        if (!a24_is_word((unsigned char)s[m])) { good = 0; break; }
                    }
                    if (good) ok++;
                }
            }
        }
        chk += (uint32_t)(ok * 7);
    }
    return chk;
}

static void run_A24(int runs) {
    static const char * const cands[20] = {
        "alpha_1", "_fooBar23", "x99", "1bad", "ab", "foo-bar",
        "too_long_identifier_name_exceeding_limit_123", "a$b",
        "Widget_42", "_x", "validName0", "z9_A", "9start", "ok_ok",
        "helloWorld", "A_B_C_1234567890", "has space", "sym#1", "id2", "Q__"
    };
    int cand_lens[20];
    for (int i = 0; i < 20; i++) cand_lens[i] = (int)strlen(cands[i]);
    const int LEN = 32768;
    const int ITERS = 60 + g_opaque_i;
    char *corpus = a24_build_corpus(LEN);
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        int iters = (r < 0) ? 2 : ITERS;
        double t0 = now_ms();
        uint32_t s = a24_workload(corpus, LEN, cands, cand_lens, 20, iters);
        mem_barrier_u32(s);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = s; }
    }
    free(corpus);
    printf("ORACLE A24 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * ORACLE1: DeltaBlue/Box2D Polymorphic Call ABI (ideal inlined)
 * ============================================================ */
typedef struct { uint32_t val; } O1Var;
typedef struct {
    uint32_t shape;
    O1Var *v1;
    O1Var *v2;
    int32_t dir;
    O1Var *sc;
    O1Var *of;
} O1Obj;

__attribute__((noinline))
static void o1_plan_exec_inlined(O1Obj **plan, int n) {
    for (int i = 0; i < n; i++) {
        O1Obj *c = plan[i];
        if (c->shape == 1) {
            if (c->dir == 1) c->v2->val = c->v1->val;
            else c->v1->val = c->v2->val;
        } else if (c->shape == 2) {
            if (c->dir == 1) {
                uint32_t r = c->v1->val * c->sc->val + c->of->val;
                c->v2->val = r;
            } else {
                int32_t r = ((int32_t)c->v2->val - (int32_t)c->of->val) / (int32_t)c->sc->val;
                c->v1->val = (uint32_t)r;
            }
        }
    }
}

static void run_ORACLE1(int runs) {
    const int N = 1000, REPS = 8000;
    O1Var *vars = (O1Var *)calloc((size_t)(N + 4), sizeof(O1Var));
    O1Obj *objs = (O1Obj *)calloc((size_t)N, sizeof(O1Obj));
    O1Obj **plan = (O1Obj **)calloc((size_t)N, sizeof(O1Obj *));
    O1Var sc = {3u}, of = {7u};
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        for (int i = 0; i < N + 4; i++) vars[i].val = (uint32_t)i;
        for (int i = 0; i < N; i++) {
            objs[i].shape = (i % 3 == 0) ? 2u : 1u;
            objs[i].v1 = &vars[i];
            objs[i].v2 = &vars[i + 1];
            objs[i].dir = 1;
            objs[i].sc = &sc;
            objs[i].of = &of;
            plan[i] = &objs[i];
        }
        int reps = (r < 0) ? 20 : REPS;
        double t0 = now_ms();
        for (int it = 0; it < reps; it++) o1_plan_exec_inlined(plan, N);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = vars[N].val; }
    }
    free(vars); free(objs); free(plan);
    printf("ORACLE ORACLE1 %.4f %u\n", median_ms(times, runs), chk);
}

/* ============================================================
 * ORACLE2: Shared ArrayBuffer Views (HEAPU8/HEAPU16/HEAP32)
 * ============================================================ */
__attribute__((noinline))
static uint32_t o2_shared_base(uint8_t *base, int iters) {
    uint32_t acc = 0;
    for (int i = 0; i < iters; i++) {
        uint32_t p = (uint32_t)(i & 0x3FFF);
        uint32_t b = base[p];
        uint32_t q = (p + b) & 0x3FFF;
        uint32_t h = *(uint16_t *)(base + (q << 1));
        uint32_t w = (h ^ p) & 0x3FFF;
        int32_t x = *(int32_t *)(base + (w << 2));
        acc += (uint32_t)x + b + h;
        *(uint16_t *)(base + (q << 1)) = (uint16_t)(acc & 0xFFFFu);
    }
    return acc;
}

static void run_ORACLE2(int runs) {
    const int BUFSZ = 4 * 1024 * 1024;
    const int REPS = 8000000;
    uint8_t *buf = (uint8_t *)malloc((size_t)BUFSZ);
    double times[64];
    uint32_t chk = 0;
    for (int r = -1; r < runs; r++) {
        memset(buf, 0, (size_t)BUFSZ);
        for (int i = 0; i < 65536; i++) buf[i] = (uint8_t)((i * 131 + 17) & 255);
        int reps = (r < 0) ? 20000 : REPS;
        double t0 = now_ms();
        uint32_t s = o2_shared_base(buf, reps);
        double dt = now_ms() - t0;
        if (r >= 0) { times[r] = dt; chk = s; }
    }
    free(buf);
    printf("ORACLE ORACLE2 %.4f %u\n", median_ms(times, runs), chk);
}

int main(int argc, char **argv) {
    int runs = 3;
    const char *filter = NULL;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--runs") == 0 && i + 1 < argc) {
            runs = atoi(argv[++i]);
            if (runs < 1) runs = 1;
            if (runs > 64) runs = 64;
        } else {
            filter = argv[i];
        }
    }
    if (should_run("A1a", filter))     run_A1a(runs);
    if (should_run("A1b", filter))     run_A1b(runs);
    if (should_run("A2", filter))      run_A2(runs);
    if (should_run("A3", filter))      run_A3(runs);
    if (should_run("A4", filter))      run_A4(runs);
    if (should_run("A5", filter))      run_A5(runs);
    if (should_run("A6", filter))      run_A6(runs);
    if (should_run("A7", filter))      run_A7(runs);
    if (should_run("A8", filter))      run_A8(runs);
    if (should_run("A9", filter))      run_A9(runs);
    if (should_run("A10", filter))     run_A10(runs);
    if (should_run("A11", filter))     run_A11(runs);
    if (should_run("A12", filter))     run_A12(runs);
    if (should_run("A13", filter))     run_A13(runs);
    if (should_run("A14", filter))     run_A14(runs);
    if (should_run("A14b", filter))    run_A14b(runs);
    if (should_run("A15", filter))     run_A15(runs);
    if (should_run("A16", filter))     run_A16(runs);
    if (should_run("A17", filter))     run_A17(runs);
    if (should_run("A18", filter))     run_A18(runs);
    if (should_run("A19", filter))     run_A19(runs);
    if (should_run("A20", filter))     run_A20(runs);
    if (should_run("A21", filter))     run_A21(runs);
    if (should_run("A22", filter))     run_A22(runs);
    if (should_run("A23", filter))     run_A23(runs);
    if (should_run("A24", filter))     run_A24(runs);
    if (should_run("ORACLE1", filter)) run_ORACLE1(runs);
    if (should_run("ORACLE2", filter)) run_ORACLE2(runs);
    return (int)g_sink_u32;
}
