/* The Windows x64 native runtime: freestanding C over KERNEL32.dll, compiled by
   gen_rtx_win.py with x86_64-w64-mingw32-gcc into COFF objects and embedded in the
   compiler as rtx_win.lxl. Implements the lxlrt.h contract for pure-language
   programs and conformance tests (Milestone 1). */

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include "lxlrt.h"

/* Hardware capability contract (design/hw-accel.md 1): bit positions of rt_hw_caps. */
#define HW_AVX512 0
#define HW_AVX512_HEAVY_OK 1
#define HW_SHANI 2
#define HW_VAES512 3
#define HW_GFNI 4
#define HW_IFMA 5
#define HW_ADX 6
#define HW_FSRM 7
#define HW_CLZERO 8
#define HW_RDPID 9
#define HW_RDPRU 10
#define HW_MPK 11
#define HW_MWAITX 12
#define HW_WAITPKG 13
#define HW_AESNI 14
#define HW_BASE_V3 15
#define RT_HW_BIT(n) ((uint64_t)1 << (n))
#define RT_HW_OPT_MASK (RT_HW_BIT(15) - 1)     /* optional bits 0..14 */

/* The read-only capability mask, initialised once in rt_hw_init before any user code runs;
   bits 16..63 always read zero.  On Windows MPK and the MONITORX/MWAITX/WAITPKG wait bits stay
   clear (no Linux pkey syscalls or SIGILL/self-test), while the CPUID bits still apply. */
uint64_t rt_hw_caps;
uint64_t lxllib_hw_caps(void) { return rt_hw_caps; }
char* getenv(const char* name);

#define DLLIMP __declspec(dllimport)
#define WINAPI __stdcall

DLLIMP void* WINAPI GetStdHandle(uint32_t nStdHandle);
DLLIMP int WINAPI WriteFile(void* hFile, const void* lpBuffer, uint32_t nNumberOfBytesToWrite, uint32_t* lpNumberOfBytesWritten, void* lpOverlapped);
DLLIMP int WINAPI ReadFile(void* hFile, void* lpBuffer, uint32_t nNumberOfBytesToRead, uint32_t* lpNumberOfBytesRead, void* lpOverlapped);
DLLIMP void* WINAPI CreateFileW(const uint16_t* lpFileName, uint32_t dwDesiredAccess, uint32_t dwShareMode, void* lpSecurityAttributes, uint32_t dwCreationDisposition, uint32_t dwFlagsAndAttributes, void* hTemplateFile);
DLLIMP int WINAPI CloseHandle(void* hObject);
DLLIMP void* WINAPI VirtualAlloc(void* lpAddress, size_t dwSize, uint32_t flAllocationType, uint32_t flProtect);
DLLIMP int WINAPI VirtualFree(void* lpAddress, size_t dwSize, uint32_t dwFreeType);
DLLIMP __attribute__((noreturn)) void WINAPI ExitProcess(uint32_t uExitCode);
DLLIMP const uint16_t* WINAPI GetCommandLineW(void);
DLLIMP uint32_t WINAPI GetEnvironmentVariableW(const uint16_t* lpName, uint16_t* lpBuffer, uint32_t nSize);
DLLIMP uint32_t WINAPI GetLastError(void);
DLLIMP void* WINAPI AddVectoredExceptionHandler(uint32_t First, void* Handler);
DLLIMP int WINAPI TerminateProcess(void* hProcess, uint32_t uExitCode);
DLLIMP int WINAPI MultiByteToWideChar(uint32_t CodePage, uint32_t dwFlags, const char* lpMultiByteStr, int cbMultiByte, uint16_t* lpWideCharStr, int cchWideChar);
DLLIMP int WINAPI WideCharToMultiByte(uint32_t CodePage, uint32_t dwFlags, const uint16_t* lpWideCharStr, int cchWideChar, char* lpMultiByteStr, int cbMultiByte, const char* lpDefaultChar, int* lpUsedDefaultChar);
DLLIMP void* WINAPI CreateThread(void* lpThreadAttributes, size_t dwStackSize, uint32_t (WINAPI* lpStartAddress)(void*), void* lpParameter, uint32_t dwCreationFlags, uint32_t* lpThreadId);
DLLIMP uint32_t WINAPI WaitForSingleObject(void* hHandle, uint32_t dwMilliseconds);
DLLIMP void* WINAPI CreateSemaphoreW(void* lpSemaphoreAttributes, int32_t lInitialCount, int32_t lMaximumCount, const uint16_t* lpName);
DLLIMP int WINAPI ReleaseSemaphore(void* hSemaphore, int32_t lReleaseCount, int32_t* lpPreviousCount);
DLLIMP __attribute__((noreturn)) void WINAPI ExitThread(uint32_t dwExitCode);
DLLIMP uint32_t WINAPI GetActiveProcessorCount(uint16_t GroupNumber);
DLLIMP void* WINAPI GetProcessHeap(void);
DLLIMP void* WINAPI HeapAlloc(void* heap, uint32_t flags, size_t bytes);
DLLIMP int WINAPI HeapFree(void* heap, uint32_t flags, void* mem);
DLLIMP int WINAPI SetConsoleOutputCP(uint32_t cp);
DLLIMP int WINAPI SetConsoleCP(uint32_t cp);
DLLIMP int WINAPI PeekConsoleInputW(void* h, void* buf, uint32_t len, uint32_t* read);
DLLIMP int WINAPI ReadConsoleInputW(void* h, void* buf, uint32_t len, uint32_t* read);

static void* win_halloc(size_t n) { return HeapAlloc(GetProcessHeap(), 0, n ? n : 1); }
static void win_hfree(void* p) { if (p) HeapFree(GetProcessHeap(), 0, p); }

#define STD_INPUT_HANDLE  ((uint32_t)-10)
#define STD_OUTPUT_HANDLE ((uint32_t)-11)
#define STD_ERROR_HANDLE  ((uint32_t)-12)
#define INVALID_HANDLE    ((void*)(intptr_t)-1)
#define MEM_COMMIT        0x1000
#define MEM_RESERVE       0x2000
#define MEM_RELEASE       0x8000
#define PAGE_READWRITE    0x04
#define GENERIC_READ      0x80000000u
#define FILE_SHARE_READ   0x01
#define FILE_SHARE_WRITE  0x02
#define FILE_SHARE_DELETE 0x04
#define OPEN_EXISTING     3
#define FILE_ATTR_NORMAL  0x80
#define CP_UTF8           65001

/* The TEB's stack bounds (gs:0x08 the base, gs:0x10 the limit): Windows dispatches an exception,
   a stack overflow included, only when the faulting frame is inside them, so a task's stack has
   to be made the current one for as long as it runs, as a fiber's is. */
void rt_teb_stack(char* base, char* limit);
__asm__(".section .text.rt_teb_stack,\"x\"\n.p2align 4\n.globl rt_teb_stack\nrt_teb_stack:\n"
        "\tmovq %rcx, %gs:0x08\n\tmovq %rdx, %gs:0x10\n\tret\n");
char* rt_teb_base(void);
char* rt_teb_limit(void);
__asm__(".section .text.rt_teb_base,\"x\"\n.p2align 4\n.globl rt_teb_base\nrt_teb_base:\n"
        "\tmovq %gs:0x08, %rax\n\tret\n");
__asm__(".section .text.rt_teb_limit,\"x\"\n.p2align 4\n.globl rt_teb_limit\nrt_teb_limit:\n"
        "\tmovq %gs:0x10, %rax\n\tret\n");

static char* rt_teb_base0;              /* the main thread's, saved before the first switch */
static char* rt_teb_limit0;


static int rt_ended;
static void rt_cflush(void);            /* C's stdio buffer, flushed after the runtime's own */
static void rt_run_exit_hooks(void);    /* on_exit/atexit callbacks, then both buffers */
static void (*rt_rc_report)(void);
static void rt_rc_done(void) {
    static int done;
    if (rt_rc_report && !done) { done = 1; rt_rc_report(); }
}


__attribute__((noreturn, noinline)) static void rt_quit(int code) {
    rt_rc_done();
    rt_run_exit_hooks();
    rt_ended = 1;
    ExitProcess((uint32_t)code);
}

/* ---- freestanding memory/string basics */

void ___chkstk_ms(void) {}
void __chkstk_ms(void) {}

void* memcpy(void* d, const void* s, size_t n) {
    unsigned char* p = d;
    const unsigned char* q = s;
    while (n >= 8) { __builtin_memcpy(p, q, 8); p += 8; q += 8; n -= 8; }
    while (n--) *p++ = *q++;
    return d;
}
void* memmove(void* d, const void* s, size_t n) {
    unsigned char* p = d;
    const unsigned char* q = s;
    if (p <= q || p >= q + n) return memcpy(d, s, n);
    p += n; q += n; while (n--) *--p = *--q;
    return d;
}
void* memset(void* d, int c, size_t n) {
    unsigned char* p = d;
    unsigned char b = (unsigned char)c;
    if (n >= 8) {
        uint64_t w = (uint64_t)b * 0x0101010101010101ULL;
        while (n >= 8) { __builtin_memcpy(p, &w, 8); p += 8; n -= 8; }
    }
    while (n--) *p++ = b;
    return d;
}
#if defined(__SSE2__)
typedef char rt_v16 __attribute__((vector_size(16)));
static inline rt_v16 rt_v16_at(const void* p) { rt_v16 v; __builtin_memcpy(&v, p, 16); return v; }
static inline rt_v16 rt_v16_of(uint8_t c) { rt_v16 v = {0}; return v + (char)c; }
static inline unsigned rt_v16_mask(rt_v16 v) { return (unsigned)__builtin_ia32_pmovmskb128(v); }
#endif
#if defined(__AVX2__)
typedef char rt_v32 __attribute__((vector_size(32)));
static inline rt_v32 rt_v32_at(const void* p) { rt_v32 v; __builtin_memcpy(&v, p, 32); return v; }
static inline rt_v32 rt_v32_of(uint8_t c) { rt_v32 v = {0}; return v + (char)c; }
static inline unsigned rt_v32_mask(rt_v32 v) { return (unsigned)__builtin_ia32_pmovmskb256(v); }
#endif
int memcmp(const void* a, const void* b, size_t n) {
    const unsigned char* p = a;
    const unsigned char* q = b;
    for (; n >= 8; n -= 8, p += 8, q += 8) {
        uint64_t x, y;
        __builtin_memcpy(&x, p, 8);
        __builtin_memcpy(&y, q, 8);
        if (x != y) return __builtin_bswap64(x) < __builtin_bswap64(y) ? -1 : 1;
    }
    for (; n; n--, p++, q++)
        if (*p != *q) return *p < *q ? -1 : 1;
    return 0;
}
void* memchr(const void* s, int c, size_t n) {
    const unsigned char* p = s;
    const unsigned char* e = p + n;
    uint8_t b = (uint8_t)c;
    for (; p < e; p++)
        if (*p == b) return (void*)p;
    return 0;
}
int strncmp(const char* a, const char* b, size_t n) {
    for (; n; n--, a++, b++) if (*a != *b || !*a) return (unsigned char)*a - (unsigned char)*b;
    return 0;
}
char* strchr(const char* s, int c) {
    for (;; s++) {
        if (*s == (char)c) return (char*)s;
        if (!*s) return 0;
    }
}
int strcmp(const char* a, const char* b) {
    while (*a && *a == *b) { a++; b++; }
    return (unsigned char)*a - (unsigned char)*b;
}
size_t strlen(const char* s) {
    size_t n = 0;
    while (s[n]) n++;
    return n;
}
__attribute__((noreturn)) void abort(void) { ExitProcess(127); }

/* ---- slab allocator (same rt_mheap layout as rt.c) */

#define NCLASS 40
#define LARGE_MARK 0xff
static size_t class_size[NCLASS];
#define CHUNK ((size_t)2 << 20)
#define LARGE (1 << 16)
static uint8_t class_tab[(LARGE >> 4) + 1];
#define KEEP ((size_t)32 << 20)
#define POOL 8
#define POOL_MAIN ((size_t)64 << 20)

typedef struct rt_chunk rt_chunk;
typedef struct rt_hp {
    uint64_t inline_ok;
    rt_chunk* cur;
    uint64_t cur_live;
    void* cur_free[NCLASS];
    rt_chunk* class_head[NCLASS];
    rt_chunk* queue;
    int64_t queued;
    size_t* pool[POOL];
    int npool;
    size_t pool_bytes;
} rt_hp;

struct rt_chunk {
    rt_chunk* qnext;
    rt_chunk* class_next[NCLASS];
    rt_chunk* class_prev[NCLASS];
    void* free_list[NCLASS];
    char* at;
    size_t left;
    uint64_t live;
    uint32_t queued;
    void* map_base;
};

#define CHUNK_HDR ((sizeof(rt_chunk) + 15) & ~(size_t)15)

rt_hp rt_mheap;
_Static_assert(__builtin_offsetof(rt_hp, inline_ok) == 0, "x64gen RT_HP_OK");
_Static_assert(__builtin_offsetof(rt_hp, cur) == 8, "x64gen RT_HP_CUR");
_Static_assert(__builtin_offsetof(rt_hp, cur_live) == 16, "x64gen RT_HP_LIVE");
_Static_assert(__builtin_offsetof(rt_hp, cur_free) == 24, "x64gen RT_HP_FREE");
_Static_assert(NCLASS == 40 && CHUNK == ((size_t)1 << 21), "x64gen RT_NCLASS, RT_CHUNK_BITS");

typedef struct { rt_dfn f; void* p; } rt_dact;

static void* win_valloc(size_t n) {
    return VirtualAlloc(0, n, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
}
static void win_vfree(void* p) {
    if (p) VirtualFree(p, 0, MEM_RELEASE);
}

static void class_link(rt_hp* h, rt_chunk* ch, int c) {
    rt_chunk* old = h->class_head[c];
    ch->class_next[c] = old;
    ch->class_prev[c] = 0;
    if (old) old->class_prev[c] = ch;
    h->class_head[c] = ch;
}
static void class_unlink(rt_hp* h, rt_chunk* ch, int c) {
    rt_chunk* nx = ch->class_next[c], * pv = ch->class_prev[c];
    if (pv) pv->class_next[c] = nx; else h->class_head[c] = nx;
    if (nx) nx->class_prev[c] = pv;
    ch->class_next[c] = 0;
    ch->class_prev[c] = 0;
}

static rt_chunk* heap_take_queued(rt_hp* h) {
    while (h->queue) {
        rt_chunk* ch = h->queue;
        h->queue = ch->qnext;
        h->queued--;
        ch->qnext = 0;
        if (ch->live != 0 || ch == h->cur) { ch->queued = 0; continue; }
        for (int c = 0; c < NCLASS; c++)
            if (ch->free_list[c]) class_unlink(h, ch, c);
        return ch;
    }
    return 0;
}

__attribute__((noinline)) static void cur_flush(rt_hp* h) {
    rt_chunk* ch = h->cur;
    if (!ch) return;
    for (int c = 0; c < NCLASS; c++) {
        if (!h->cur_free[c]) continue;
        ch->free_list[c] = h->cur_free[c];
        h->cur_free[c] = 0;
        class_link(h, ch, c);
    }
}

static inline void chunk_queue(rt_hp* h, rt_chunk* ch) {
    if (!ch->queued && ch != h->cur) {
        ch->queued = 1;
        ch->qnext = h->queue;
        h->queue = ch;
        h->queued++;
    }
}

__attribute__((noinline)) static bool heap_chunk(rt_hp* h) {
    char* p = 0;
    void* map_base = 0;
    rt_chunk* qch = heap_take_queued(h);
    if (qch) {
        p = (char*)qch;
        map_base = qch->map_base;
    } else {
        /* Over-allocate by CHUNK so we get a 2 MiB-aligned slice for free_h's pointer mask. */
        map_base = win_valloc(CHUNK * 2);
        if (!map_base) return false;
        uintptr_t a = ((uintptr_t)map_base + CHUNK - 1) & ~(CHUNK - 1);
        p = (char*)a;
    }
    rt_chunk* old = h->cur;
    if (old) {
        old->live = h->cur_live;
        h->cur_live = 0;
        cur_flush(h);
        h->cur = 0;
        if (old->live == 0) chunk_queue(h, old);
    }
    rt_chunk* ch = (rt_chunk*)p;
    memset(ch, 0, sizeof *ch);
    ch->map_base = map_base;
    ch->at = p + CHUNK_HDR;
    ch->left = CHUNK - CHUNK_HDR;
    h->cur = ch;
    return true;
}

static void heap_init(void) {
    size_t s = 8;
    for (int i = 0; i < NCLASS; i++) {
        class_size[i] = s;
        s = s < 120 ? s + 16 : s + s / 4;
        s = ((s + 7) & ~(size_t)15) + 8;
    }
    for (int c = 0, k = 0; c < NCLASS; c++) {
        size_t end = (class_size[c] - 8) / 16 + 1;
        if (end > sizeof class_tab) end = sizeof class_tab;
        if (end > k) { memset(class_tab + k, c, end - k); k = end; }
    }
}
static int class_of(size_t n) { return n <= 120 ? (int)((n + 7) >> 4) : class_tab[(n + 7) >> 4]; }

__attribute__((noinline, cold)) static size_t* pool_take(rt_hp* h, size_t m) {
    int b = -1;
    for (int i = 0; i < h->npool; i++) {
        size_t s = h->pool[i][0];
        if (s >= m && s / 2 <= m && (b < 0 || s < h->pool[b][0])) b = i;
    }
    if (b < 0) return 0;
    size_t* k = h->pool[b];
    h->pool_bytes -= k[0];
    h->npool--;
    for (int i = b; i < h->npool; i++) h->pool[i] = h->pool[i + 1];
    return k;
}

__attribute__((noinline)) static void* malloc_large(rt_hp* h, size_t need) {
    size_t m = (need + 16 + 4095) & ~(size_t)4095;
    if (m < need) return 0;
    size_t* k = pool_take(h, m);
    if (k) {
        k[1] = LARGE_MARK;
        return (char*)k + 16;
    }
    char* p = win_valloc(m);
    if (!p) return 0;
    ((size_t*)p)[0] = m;
    ((size_t*)p)[1] = LARGE_MARK;
    return p + 16;
}

__attribute__((noinline, cold)) static void pool_put(rt_hp* h, size_t* k) {
    while (h->npool == POOL || (h->npool && h->pool_bytes + k[0] > POOL_MAIN)) {
        size_t* o = h->pool[0];
        h->pool_bytes -= o[0];
        h->npool--;
        for (int i = 0; i < h->npool; i++) h->pool[i] = h->pool[i + 1];
        win_vfree(o);
    }
    h->pool[h->npool++] = k;
    h->pool_bytes += k[0];
}

__attribute__((noinline)) static void free_large(rt_hp* h, size_t* k) {
    if (k[0] <= KEEP) pool_put(h, k);
    else win_vfree(k);
}

static bool rt_heap_slow = true;
static bool rt_check;

static void* malloc_h(rt_hp* h, size_t n) {
    size_t need = n ? n : 1;
    if (__builtin_expect(need > LARGE, 0)) return malloc_large(h, need);
    int c = class_of(need);
    void* f = h->cur_free[c];
    if (f) {
        h->cur_free[c] = *(void**)f;
        h->cur_live++;
        return f;
    }
    rt_chunk* ch = h->class_head[c];
    if (ch) {
        f = ch->free_list[c];
        ch->free_list[c] = *(void**)f;
        if (!ch->free_list[c]) class_unlink(h, ch, c);
        ch->live++;
        return f;
    }
    size_t bs = class_size[c] + 8;
    if ((!h->cur || h->cur->left < bs) && !heap_chunk(h)) return 0;
    rt_chunk* cur = h->cur;
    char* b = cur->at;
    cur->at += bs;
    cur->left -= bs;
    ((size_t*)b)[0] = (size_t)c;
    h->cur_live++;
    return b + 8;
}

void* malloc(size_t n);
__attribute__((noinline)) static void* malloc_slow(size_t n) {
    heap_init();
    rt_heap_slow = false;
    rt_mheap.inline_ok = !rt_check;
    return malloc(n);
}
void* malloc(size_t n) {
    if (__builtin_expect(rt_heap_slow, 0)) return malloc_slow(n);
    return malloc_h(&rt_mheap, n);
}

static size_t block_size(void* p) {
    size_t h = ((size_t*)p)[-1] & 0xff;
    return h < NCLASS ? class_size[h] : ((size_t*)p)[-2] - 16;
}

static void free_h_local(rt_hp* hp, void* p, int c, rt_chunk* ch) {
    bool was_empty = ch->free_list[c] == 0;
    *(void**)p = ch->free_list[c];
    ch->free_list[c] = p;
    if (was_empty) class_link(hp, ch, c);
    ch->live--;
    if (ch->live == 0) chunk_queue(hp, ch);
}
static inline __attribute__((always_inline)) void free_h(rt_hp* hp, void* p) {
    size_t h = ((size_t*)p)[-1];
    int c = (int)(h & 0xff);
    if (__builtin_expect(c >= NCLASS, 0)) { free_large(hp, (size_t*)((char*)p - 16)); return; }
    rt_chunk* ch = (rt_chunk*)((uintptr_t)p & ~(CHUNK - 1));
    if (__builtin_expect(ch == hp->cur, 1)) {           /* the common case: the chunk being carved */
        *(void**)p = hp->cur_free[c];
        hp->cur_free[c] = p;
        hp->cur_live--;
        return;
    }
    free_h_local(hp, p, c, ch);
}
void free(void* p) {
    if (!p) return;
    free_h(&rt_mheap, p);
}

void* realloc(void* p, size_t n) {
    if (!p) return malloc(n);
    size_t have = block_size(p);
    if (n <= have) return p;
    void* q = malloc(n);
    if (!q) return 0;
    memcpy(q, p, have);
    free(p);
    return q;
}

int64_t lxllib_heaptrim(void) {
    rt_chunk* ch = rt_mheap.queue;
    if (!ch) return 0;
    rt_mheap.queue = ch->qnext;
    rt_mheap.queued--;
    ch->qnext = 0;
    if (ch->live != 0 || ch == rt_mheap.cur) { ch->queued = 0; return 1; }
    for (int c = 0; c < NCLASS; c++)
        if (ch->free_list[c]) class_unlink(&rt_mheap, ch, c);
    win_vfree(ch->map_base);
    return 1;
}

/* ---- process, stdio, traps */

static int64_t rt_live;
static inline void rt_live_add(int64_t v) { if (rt_check) __atomic_add_fetch(&rt_live, v, __ATOMIC_RELAXED); }
static int rt_argc;
static char** rt_argv;
static char rt_obuf[1 << 16];
static size_t rt_olen;
static int rt_oerr;

static void write_handle(void* h, const char* p, size_t n) {
    if (!h || h == INVALID_HANDLE) return;
    while (n > 0) {
        uint32_t chunk = n > 0x7fffffffu ? 0x7fffffffu : (uint32_t)n;
        uint32_t w = 0;
        if (!WriteFile(h, p, chunk, &w, 0) || w == 0) return;
        p += w;
        n -= w;
    }
}

void rt_flush(void) {
    void* h = GetStdHandle(STD_OUTPUT_HANDLE);
    size_t off = 0;
    while (off < rt_olen) {
        uint32_t w = 0;
        if (!WriteFile(h, rt_obuf + off, (uint32_t)(rt_olen - off), &w, 0) || w == 0) {
            if (!rt_oerr) rt_oerr = 5;
            break;
        }
        off += w;
    }
    rt_olen = 0;
}

static char ebuf[4096];
static size_t elen;
static void eput(const char* s, size_t n) {
    for (size_t i = 0; i < n && elen < sizeof ebuf; i++) ebuf[elen++] = s[i];
}
static void eputs(const char* s) { eput(s, strlen(s)); }
static void eputd(int64_t v) {
    char b[24];
    int i = 24;
    uint64_t u = v < 0 ? 0 - (uint64_t)v : (uint64_t)v;
    do b[--i] = (char)('0' + u % 10); while (u /= 10);
    if (v < 0) b[--i] = '-';
    eput(b + i, (size_t)(24 - i));
}
static void eflush(void) {
    write_handle(GetStdHandle(STD_ERROR_HANDLE), ebuf, elen);
    elen = 0;
}

__attribute__((noreturn)) void rt_trap(int code, const char* msg, const char* where) {
    rt_flush();
    eputs("Lexell: "); eputs(msg); eputs(" at "); eputs(where); eputs("\n");
    eflush();
    rt_quit(code);
}

void* rt_alloc(size_t n) {
    void* p = malloc(n ? n : 1);
    if (!p) rt_trap(2, "out of memory", "runtime");
    rt_live_add(1);
    return p;
}
__attribute__((noinline)) void* rt_alloc_miss(size_t n) {
    size_t need = n ? n : 1;
    void* p = __builtin_expect(rt_heap_slow, 0) ? malloc_slow(need)
            : malloc_h(&rt_mheap, need);
    if (!p) rt_trap(2, "out of memory", "runtime");
    rt_live_add(1);
    return p;
}
static inline __attribute__((always_inline)) void* rt_alloc_c(int c) {
    if (__builtin_expect(rt_mheap.inline_ok, 1)) {
        void* f = rt_mheap.cur_free[c];
        if (__builtin_expect(f != 0, 1)) {
            rt_mheap.cur_free[c] = *(void**)f;
            rt_mheap.cur_live++;
            return f;
        }
    }
    return rt_alloc_miss((size_t)c * 16 + 8);
}
void* rt_alloc_c0(void) { return rt_alloc_c(0); }
void* rt_alloc_c1(void) { return rt_alloc_c(1); }
void* rt_alloc_c2(void) { return rt_alloc_c(2); }
void* rt_alloc_c3(void) { return rt_alloc_c(3); }
void* rt_alloc_c4(void) { return rt_alloc_c(4); }
void* rt_alloc_c5(void) { return rt_alloc_c(5); }
void* rt_alloc_c6(void) { return rt_alloc_c(6); }
void* rt_alloc_c7(void) { return rt_alloc_c(7); }

void rt_free(void* p) { free(p); rt_live_add(-1); }

/* Drop-action stack of the current task. */
static rt_dact* rt_ds;
static int64_t rt_dn, rt_dcap;
static void rt_dgrow(rt_dact** ds, int64_t* dcap) {
    *dcap = *dcap ? *dcap * 2 : 256;
    *ds = realloc(*ds, (size_t)*dcap * sizeof **ds);
    if (!*ds) rt_trap(2, "out of memory", "runtime");
}
void rt_dpush(rt_dfn f, void* p) {
    if (rt_dn == rt_dcap) rt_dgrow(&rt_ds, &rt_dcap);
    rt_ds[rt_dn].f = f; rt_ds[rt_dn++].p = p;
}
void rt_drun(rt_dfn f, void* p) {
    int64_t base = rt_dn;
    f(p);
    while (rt_dn > base) { rt_dact a = rt_ds[--rt_dn]; a.f(a.p); }
}
void rt_free_act(void* p) { rt_free(p); }
void rt_ddefer(rt_dfn f, void* p, size_t n) {
    void* q = rt_alloc(n);
    memcpy(q, p, n);
    rt_dpush(rt_free_act, q);
    rt_dpush(f, q);
}

/* Per-Cell local slots (lib/percell.lxl): Windows has no Cells, so one process-wide table. */
#define RT_LOCAL_N 128
static void* rt_local_p[RT_LOCAL_N];
static rt_dfn rt_local_d[RT_LOCAL_N];
static int64_t rt_local_i[RT_LOCAL_N];
void lxllib_fd_track(int64_t fd) { (void)fd; }
int64_t lxllib_self_mem_kib(void) { return 0; }
void* lxllib_local_get(int64_t key) {
    if (key < 0 || key >= RT_LOCAL_N) return 0;
    return rt_local_p[key];
}
void lxllib_local_set(int64_t key, void* p, rt_dfn drop) {
    if (key < 0 || key >= RT_LOCAL_N) return;
    rt_local_p[key] = p; rt_local_d[key] = drop;
}
void lxllib_local_clear(int64_t key) {
    if (key < 0 || key >= RT_LOCAL_N) return;
    rt_local_p[key] = 0; rt_local_d[key] = 0;
}
int64_t lxllib_local_iget(int64_t key) {
    if (key < 0 || key >= RT_LOCAL_N) return 0;
    return rt_local_i[key];
}
void lxllib_local_iset(int64_t key, int64_t v) {
    if (key < 0 || key >= RT_LOCAL_N) return;
    rt_local_i[key] = v;
}
static void rt_local_drop_all(void) {
    for (int pass = 0; pass < 4; pass++) {
        int any = 0;
        for (int i = 0; i < RT_LOCAL_N; i++) {
            void* p = rt_local_p[i]; rt_dfn d = rt_local_d[i];
            rt_local_p[i] = 0; rt_local_d[i] = 0;
            if (p && d) { any = 1; rt_drun(d, p); }
        }
        if (!any) break;
    }
}


/* ---- UTF-8 / UTF-16 helpers, command line & env */

static char* w_to_utf8(const uint16_t* w, int wlen, int* out_len) {
    int n = WideCharToMultiByte(CP_UTF8, 0, w, wlen, 0, 0, 0, 0);
    if (n <= 0) {
        char* p = win_halloc(1);
        if (p) p[0] = 0;
        if (out_len) *out_len = 0;
        return p;
    }
    char* p = win_halloc((size_t)n + 1);
    if (!p) rt_trap(2, "out of memory", "runtime");
    WideCharToMultiByte(CP_UTF8, 0, w, wlen, p, n, 0, 0);
    p[n] = 0;
    if (out_len) *out_len = n;
    return p;
}

static uint16_t* utf8_to_w(const char* s, int slen) {
    int n = MultiByteToWideChar(CP_UTF8, 0, s, slen, 0, 0);
    if (n <= 0) return 0;
    uint16_t* w = win_halloc((size_t)(n + 1) * sizeof(uint16_t));
    if (!w) rt_trap(2, "out of memory", "runtime");
    MultiByteToWideChar(CP_UTF8, 0, s, slen, w, n);
    w[n] = 0;
    return w;
}

/* Windows CommandLineToArgvW-compatible parser in C (avoids SHELL32.dll dependency). */
static void parse_cmdline(const uint16_t* cmd) {
    int cap = 16, argc = 0;
    char** argv = malloc((size_t)cap * sizeof(char*));
    uint16_t* buf = malloc(4096 * sizeof(uint16_t));
    size_t bcap = 4096;
    if (!argv || !buf) rt_trap(2, "out of memory", "runtime");

    const uint16_t* p = cmd;
    while (*p) {
        while (*p == ' ' || *p == '\t') p++;
        if (!*p) break;
        size_t blen = 0;
        int in_q = 0;
        while (*p) {
            if (!in_q && (*p == ' ' || *p == '\t')) break;
            if (*p == '\\') {
                size_t bs = 0;
                while (*p == '\\') { bs++; p++; }
                if (*p == '"') {
                    for (size_t i = 0; i < bs / 2; i++) {
                        if (blen + 1 >= bcap) { bcap *= 2; buf = realloc(buf, bcap * 2); }
                        buf[blen++] = '\\';
                    }
                    if (bs & 1) {
                        if (blen + 1 >= bcap) { bcap *= 2; buf = realloc(buf, bcap * 2); }
                        buf[blen++] = '"';
                        p++;
                    } else {
                        in_q = !in_q;
                        p++;
                    }
                } else {
                    for (size_t i = 0; i < bs; i++) {
                        if (blen + 1 >= bcap) { bcap *= 2; buf = realloc(buf, bcap * 2); }
                        buf[blen++] = '\\';
                    }
                }
            } else if (*p == '"') {
                in_q = !in_q;
                p++;
                if (in_q && *p == '"') {
                    /* "" inside quotes -> literal " in modern MSVCRT */
                    if (blen + 1 >= bcap) { bcap *= 2; buf = realloc(buf, bcap * 2); }
                    buf[blen++] = '"';
                    in_q = 0;
                    p++;
                }
            } else {
                if (blen + 1 >= bcap) { bcap *= 2; buf = realloc(buf, bcap * 2); }
                buf[blen++] = *p++;
            }
        }
        if (argc == cap) { cap *= 2; argv = realloc(argv, (size_t)cap * sizeof(char*)); }
        argv[argc++] = w_to_utf8(buf, (int)blen, 0);
    }
    free(buf);
    rt_argc = argc;
    rt_argv = argv;
}

/* The stack is 8 MiB (the PE header): overflow raises 0xC00000FD, and SPEC 14 says exit 4, as
   on Linux (rt.c's SIGSEGV handler). The handler writes with WriteFile, not the buffered path. */
/* The handler body runs on a stack of its own (rt_seh_trampoline switches to it): Windows leaves
   the faulting thread one page to work with, which a call's prologue can use up, and then the
   process dies of a second fault inside the first. */
static char rt_seh_stack[16 * 1024] __attribute__((aligned(16), used));

__attribute__((noreturn, used)) static void rt_seh_body(void) {
    static const char msg[] = "Lexell: stack overflow\n";
    rt_flush();                       /* what the program wrote before the overflow, on our own stack */
    rt_cflush();
    void* h = GetStdHandle(STD_ERROR_HANDLE);
    uint32_t w = 0;
    if (h && h != INVALID_HANDLE) WriteFile(h, msg, sizeof msg - 1, &w, 0);
    TerminateProcess((void*)(intptr_t)-1, 4);     /* not ExitProcess: its teardown needs stack */
    for (;;) {}
}

void rt_seh_trampoline(void);
__asm__(".section .text.rt_seh_trampoline,\"x\"\n.p2align 4\n.globl rt_seh_trampoline\nrt_seh_trampoline:\n"
        "\tleaq rt_seh_stack+16384(%rip), %rsp\n\tandq $-16, %rsp\n\tsubq $32, %rsp\n"
        "\tcall rt_seh_body\n\thlt\n");

/* A stack overflow reaches a handler as one of three exceptions: the stack overflow itself, a
   guard-page hit (a task's stack has its own guard page, and the kernel does not turn that one
   into an overflow), or an access violation at or below the stack's limit. The test below is
   small on purpose: it runs on whatever is left of the faulting stack. */
static long WINAPI rt_stack_veh(void* info) {
    if (!info) return 0;
    uint32_t* rec = ((void**)info)[0];
    if (!rec) return 0;
    uint32_t code = rec[0];
    if (code == 0xC00000FDu || code == 0x80000001u) rt_seh_trampoline();
    if (code == 0xC0000005u && rec[6] >= 2) {
        char* addr = (char*)(uintptr_t)((uint64_t*)rec)[5];
        char* limit = rt_teb_limit();
        if (limit && addr >= limit - 0x10000 && addr < limit) rt_seh_trampoline();
    }
    return 0;
}

/* ---- hardware capabilities (design/hw-accel.md 1) ----
   CPUID probe and the same LXL_CPU grammar as native/rt.c and rt.h.  Windows has no Linux
   pkey syscalls and no SIGILL self-test here, so HW_MPK, HW_MWAITX and HW_WAITPKG stay clear;
   HW_BASE_V3 is set (the target is x86-64-v3 and has no runtime CPU check). */
static void rt_cpuid_hw(uint32_t leaf, uint32_t sub, uint32_t* a, uint32_t* b, uint32_t* c, uint32_t* d) {
    uint32_t ra = leaf, rb = 0, rc = sub, rd = 0;
    __asm__ volatile("cpuid" : "+a"(ra), "=b"(rb), "+c"(rc), "=d"(rd));
    *a = ra; *b = rb; *c = rc; *d = rd;
}

static int rt_env_sep(char c) { return c == ' ' || c == '\t' || c == ',' || c == ';'; }

static int rt_env_tok(const char* p, size_t n, const char* tok) {
    size_t m = 0;
    while (tok[m]) m++;
    if (n != m) return 0;
    for (size_t i = 0; i < m; i++) if (p[i] != tok[i]) return 0;
    return 1;
}

static uint64_t rt_cpu_env_off(void) {
    uint64_t off = 0;
    const char* p = getenv("LXL_CPU");
    if (!p) return 0;
    while (*p) {
        while (*p && rt_env_sep(*p)) p++;
        if (!*p) break;
        const char* t = p;
        while (*p && !rt_env_sep(*p)) p++;
        size_t n = (size_t)(p - t);
        if (rt_env_tok(t, n, "v3") || rt_env_tok(t, n, "x86-64-v3")) off |= RT_HW_OPT_MASK;
        else if (rt_env_tok(t, n, "no-avx512")) off |= RT_HW_BIT(HW_AVX512);
        else if (rt_env_tok(t, n, "no-avx512-heavy")) off |= RT_HW_BIT(HW_AVX512_HEAVY_OK);
        else if (rt_env_tok(t, n, "no-shani")) off |= RT_HW_BIT(HW_SHANI);
        else if (rt_env_tok(t, n, "no-vaes512")) off |= RT_HW_BIT(HW_VAES512);
        else if (rt_env_tok(t, n, "no-gfni")) off |= RT_HW_BIT(HW_GFNI);
        else if (rt_env_tok(t, n, "no-ifma")) off |= RT_HW_BIT(HW_IFMA);
        else if (rt_env_tok(t, n, "no-adx")) off |= RT_HW_BIT(HW_ADX);
        else if (rt_env_tok(t, n, "no-fsrm")) off |= RT_HW_BIT(HW_FSRM);
        else if (rt_env_tok(t, n, "no-clzero")) off |= RT_HW_BIT(HW_CLZERO);
        else if (rt_env_tok(t, n, "no-rdpid")) off |= RT_HW_BIT(HW_RDPID);
        else if (rt_env_tok(t, n, "no-rdpru")) off |= RT_HW_BIT(HW_RDPRU);
        else if (rt_env_tok(t, n, "no-mpk")) off |= RT_HW_BIT(HW_MPK);
        else if (rt_env_tok(t, n, "no-mwaitx")) off |= RT_HW_BIT(HW_MWAITX);
        else if (rt_env_tok(t, n, "no-waitpkg")) off |= RT_HW_BIT(HW_WAITPKG);
        else if (rt_env_tok(t, n, "no-aesni")) off |= RT_HW_BIT(HW_AESNI);
    }
    if (off & RT_HW_BIT(HW_AVX512))
        off |= RT_HW_BIT(HW_AVX512_HEAVY_OK) | RT_HW_BIT(HW_VAES512) | RT_HW_BIT(HW_IFMA);
    return off;
}

static int rt_env_mwait_zero(void) {
    const char* p = getenv("LXL_MWAIT");
    if (!p) return 0;
    while (*p == ' ' || *p == '\t') p++;
    if (*p != '0') return 0;
    while (*p == '0') p++;
    while (*p == ' ' || *p == '\t') p++;
    return *p == 0;
}

static void rt_hw_init(void) {
    uint64_t off = rt_cpu_env_off();
    if (off == RT_HW_OPT_MASK) {
        rt_hw_caps = RT_HW_BIT(HW_BASE_V3);
        return;
    }
    if (rt_env_mwait_zero()) off |= RT_HW_BIT(HW_MWAITX) | RT_HW_BIT(HW_WAITPKG);
    uint64_t caps = 0;
    uint32_t l0a = 0, l0b = 0, l0c = 0, l0d = 0;
    rt_cpuid_hw(0, 0, &l0a, &l0b, &l0c, &l0d);
    unsigned max_basic = l0a;
    int intel = l0b == 0x756e6547u && l0d == 0x49656e69u && l0c == 0x6c65746eu;
    uint32_t l1a = 0, l1b = 0, l1c = 0, l1d = 0;
    if (max_basic >= 1) rt_cpuid_hw(1, 0, &l1a, &l1b, &l1c, &l1d);
    unsigned base_family = (l1a >> 8) & 0xfu;
    unsigned family = base_family == 0xfu ? base_family + ((l1a >> 20) & 0xffu) : base_family;
    unsigned base_model = (l1a >> 4) & 0xfu;
    unsigned model = (base_family == 0x6u || base_family == 0xfu)
        ? base_model | (((l1a >> 16) & 0xfu) << 4) : base_model;
    int have7 = max_basic >= 7;
    uint32_t b7 = 0, c7 = 0, d7 = 0;
    if (have7) {
        uint32_t l7a = 0, l7d = 0;
        rt_cpuid_hw(7, 0, &l7a, &b7, &c7, &l7d);
        d7 = l7d;
    }
    uint32_t max_ext = 0, e8b = 0;
    {
        uint32_t ea = 0, eb = 0, ec = 0, ed = 0;
        rt_cpuid_hw(0x80000000u, 0, &ea, &eb, &ec, &ed);
        max_ext = ea;
        if (max_ext >= 0x80000001u) {
            rt_cpuid_hw(0x80000001u, 0, &ea, &eb, &ec, &ed);
        }
        if (max_ext >= 0x80000008u) {
            rt_cpuid_hw(0x80000008u, 0, &ea, &eb, &ec, &ed);
            e8b = eb;
        }
    }
    if ((l1c & (1u << 27)) && (l1c & (1u << 28)) && have7) {
        const uint32_t ebx_need = (1u << 16) | (1u << 17) | (1u << 30) | (1u << 31);
        const uint32_t ecx_need = (1u << 1) | (1u << 6) | (1u << 12) | (1u << 14);
        if ((b7 & ebx_need) == ebx_need && (c7 & ecx_need) == ecx_need) {
            unsigned lo = 0, hi = 0;
            __asm__ volatile("xgetbv" : "=a"(lo), "=d"(hi) : "c"(0));
            if ((lo & 0xE6u) == 0xE6u) caps |= RT_HW_BIT(HW_AVX512);
        }
    }
    if ((caps & RT_HW_BIT(HW_AVX512)) && !(intel && family == 6 && model == 0x55))
        caps |= RT_HW_BIT(HW_AVX512_HEAVY_OK);
    if (have7 && (b7 & (1u << 29)) &&
        (l1c & ((1u << 9) | (1u << 19))) == ((1u << 9) | (1u << 19)))
        caps |= RT_HW_BIT(HW_SHANI);
    if ((caps & RT_HW_BIT(HW_AVX512)) && have7 && (c7 & (1u << 9)) && (c7 & (1u << 10)))
        caps |= RT_HW_BIT(HW_VAES512);
    if (have7 && (c7 & (1u << 8))) caps |= RT_HW_BIT(HW_GFNI);
    if ((caps & RT_HW_BIT(HW_AVX512)) && have7 && (b7 & (1u << 21))) caps |= RT_HW_BIT(HW_IFMA);
    if (have7 && (b7 & (1u << 19))) caps |= RT_HW_BIT(HW_ADX);
    if (have7 && (d7 & (1u << 4))) caps |= RT_HW_BIT(HW_FSRM);
    if (max_ext >= 0x80000008u && (e8b & 1u)) caps |= RT_HW_BIT(HW_CLZERO);
    if (have7 && (c7 & (1u << 22))) caps |= RT_HW_BIT(HW_RDPID);
    if (max_ext >= 0x80000008u && (e8b & (1u << 4))) caps |= RT_HW_BIT(HW_RDPRU);
    if ((l1c & ((1u << 25) | (1u << 1) | (1u << 9) | (1u << 19))) ==
        ((1u << 25) | (1u << 1) | (1u << 9) | (1u << 19)))
        caps |= RT_HW_BIT(HW_AESNI);
    caps &= ~off;
    rt_hw_caps = (caps & RT_HW_OPT_MASK) | RT_HW_BIT(HW_BASE_V3);
}

/* Called from main()'s prologue with the entry's (argc, argv), and by rt_n_start_win
   before it: whichever comes first does the work, so main's own call is a no-op. */
void rt_init(int argc, char** argv) {
    static int inited;
    if (inited) return;
    inited = 1;
    rt_hw_init();
    uint16_t buf[8];
    uint32_t n = GetEnvironmentVariableW(L"LXL_CHECK", buf, 8);
    rt_check = n > 0 && buf[0] == '1';
    if (!rt_heap_slow) rt_mheap.inline_ok = !rt_check;
    rt_teb_base0 = rt_teb_base();
    rt_teb_limit0 = rt_teb_limit();
    AddVectoredExceptionHandler(1, (void*)rt_stack_veh);
    SetConsoleOutputCP(CP_UTF8);
    SetConsoleCP(CP_UTF8);
    if (argc > 0 && argv) {
        rt_argc = argc;
        rt_argv = argv;
    } else {
        parse_cmdline(GetCommandLineW());
    }
}

void rt_n_start_win(void* mainf) {
    rt_init(0, 0);
    int r = ((int (*)(int, char**))mainf)(rt_argc, rt_argv);
    rt_quit(r);
}

void rt_n_start(int64_t* sp, void* mainf) {
    (void)sp;
    rt_n_start_win(mainf);
}

static rt_dfn rt_end_fn;
void rt_on_end(rt_dfn f) { rt_end_fn = f; }
void rt_finish(void) {
    rt_flush();
    rt_cflush();
    rt_rc_done();
    rt_ended = 1;
    rt_local_drop_all();
    if (rt_check && rt_live != 0) {
        eputs("Lexell: leak: "); eputd(rt_live); eputs(" live objects at exit at runtime\n");
        eflush();
        rt_quit(5);
    }
}
__attribute__((noreturn)) void rt_exit(int64_t code) {
    rt_flush();
    rt_quit((int)code);
}

/* ---- strings */

#define RT_SP(s) ((const char*)(s).p)
#define RT_STR_MAX UINT32_MAX
static char rt_empty[1] = "";

static inline __attribute__((always_inline)) lxl_str rt_str_mk(int64_t len) {
    if (len == 0) return (lxl_str){.p = rt_empty, .cap = 0, .len = 0};
    if (len < 0 || len > (int64_t)RT_STR_MAX) rt_trap(2, "string too long (4 GiB or more)", "runtime");
    char* p = rt_alloc((size_t)len + 1);
    p[len] = 0;
    return (lxl_str){.p = p, .cap = (uint32_t)len, .len = (uint32_t)len};
}
lxl_str rt_str_new(int64_t len) { return rt_str_mk(len); }
lxl_str rt_str_of(const char* p, int64_t len) {
    lxl_str s = rt_str_mk(len);
    if (len) memcpy(s.p, p, (size_t)len);
    return s;
}
lxl_str rt_str_dup(lxl_str s) { return s.cap == 0 ? s : rt_str_of(RT_SP(s), s.len); }
void rt_str_drop(lxl_str s) { if (s.cap) rt_free(s.p); }
lxl_str rt_str_dup_k(lxl_str s, int64_t k) { (void)k; return rt_str_dup(s); }
void rt_str_drop_k(lxl_str s, int64_t k) { (void)k; rt_str_drop(s); }
lxl_str rt_str_static(lxl_str s) {
    if (s.cap == 0) return s;
    lxl_str r = rt_str_of(RT_SP(s), s.len);
    if (r.cap) rt_live_add(-1);
    r.cap = 0;
    return r;
}
bool rt_str_eq(lxl_str a, lxl_str b) {
    if (a.len != b.len) return false;
    const unsigned char *p = (const unsigned char*)RT_SP(a), *q = (const unsigned char*)RT_SP(b);
    if (p == q) return true;
    return memcmp(p, q, a.len) == 0;
}
int rt_str_cmp(lxl_str a, lxl_str b) {
    int64_t n = a.len < b.len ? a.len : b.len;
    int c = memcmp(RT_SP(a), RT_SP(b), (size_t)n);
    if (c) return c < 0 ? -1 : 1;
    return a.len < b.len ? -1 : a.len > b.len;
}

static int rt_ndig64(uint64_t w);
static char* rt_digits64(char* end, uint64_t w);

#define RT_IPART ((uint64_t)1 << 32 | 2)
static inline bool rt_ipart(lxl_str x) {
    uint64_t w;
    __builtin_memcpy(&w, (const char*)&x + 8, 8);
    return w == RT_IPART;
}
static inline uint64_t rt_ipart_mag(lxl_str x) {
    int64_t v = (int64_t)(intptr_t)x.p;
    return v < 0 ? 0 - (uint64_t)v : (uint64_t)v;
}
static int64_t rt_ipart_len(lxl_str x) {
    return rt_ndig64(rt_ipart_mag(x)) + ((intptr_t)x.p < 0);
}
static inline int64_t rt_part_len(lxl_str x) {
    return rt_ipart(x) ? rt_ipart_len(x) : (int64_t)x.len;
}
static char* rt_cat_put(char* q, lxl_str x, int64_t len) {
    if (rt_ipart(x)) {
        rt_digits64(q + len, rt_ipart_mag(x));
        if ((intptr_t)x.p < 0) q[0] = '-';
        return q + len;
    }
    memcpy(q, RT_SP(x), x.len);
    return q + x.len;
}
static __attribute__((noinline, cold)) lxl_str rt_cat_lone(lxl_str x) {
    return rt_ipart(x) ? rt_int_to_str((int64_t)(intptr_t)x.p) : rt_str_dup(x);
}
lxl_str rt_str_concat(lxl_str a, lxl_str b) {
    if (b.len == 0) return rt_cat_lone(a);
    if (a.len == 0) return rt_cat_lone(b);
    int64_t la = rt_part_len(a), lb = rt_part_len(b);
    lxl_str s = rt_str_new(la + lb);
    rt_cat_put(rt_cat_put(s.p, a, la), b, lb);
    return s;
}
lxl_str rt_str_concat3(lxl_str a, lxl_str b, lxl_str c) {
    if ((a.len != 0) + (b.len != 0) + (c.len != 0) <= 1) { if (a.len) return rt_cat_lone(a); if (b.len) return rt_cat_lone(b); return rt_cat_lone(c); }
    int64_t la = rt_part_len(a), lb = rt_part_len(b), lc = rt_part_len(c);
    lxl_str s = rt_str_new(la + lb + lc);
    char* q = s.p;
    q = rt_cat_put(q, a, la); q = rt_cat_put(q, b, lb); q = rt_cat_put(q, c, lc);
    return s;
}
lxl_str rt_str_concat4(lxl_str a, lxl_str b, lxl_str c, lxl_str d) {
    if ((a.len != 0) + (b.len != 0) + (c.len != 0) + (d.len != 0) <= 1) { if (a.len) return rt_cat_lone(a); if (b.len) return rt_cat_lone(b); if (c.len) return rt_cat_lone(c); return rt_cat_lone(d); }
    int64_t la = rt_part_len(a), lb = rt_part_len(b), lc = rt_part_len(c), ld = rt_part_len(d);
    lxl_str s = rt_str_new(la + lb + lc + ld);
    char* q = s.p;
    q = rt_cat_put(q, a, la); q = rt_cat_put(q, b, lb); q = rt_cat_put(q, c, lc); q = rt_cat_put(q, d, ld);
    return s;
}
lxl_str rt_str_concat5(lxl_str a, lxl_str b, lxl_str c, lxl_str d, lxl_str e) {
    if ((a.len != 0) + (b.len != 0) + (c.len != 0) + (d.len != 0) + (e.len != 0) <= 1) { if (a.len) return rt_cat_lone(a); if (b.len) return rt_cat_lone(b); if (c.len) return rt_cat_lone(c); if (d.len) return rt_cat_lone(d); return rt_cat_lone(e); }
    int64_t la = rt_part_len(a), lb = rt_part_len(b), lc = rt_part_len(c), ld = rt_part_len(d), le = rt_part_len(e);
    lxl_str s = rt_str_new(la + lb + lc + ld + le);
    char* q = s.p;
    q = rt_cat_put(q, a, la); q = rt_cat_put(q, b, lb); q = rt_cat_put(q, c, lc); q = rt_cat_put(q, d, ld); q = rt_cat_put(q, e, le);
    return s;
}
lxl_str rt_str_concat6(lxl_str a, lxl_str b, lxl_str c, lxl_str d, lxl_str e, lxl_str f) {
    if ((a.len != 0) + (b.len != 0) + (c.len != 0) + (d.len != 0) + (e.len != 0) + (f.len != 0) <= 1) { if (a.len) return rt_cat_lone(a); if (b.len) return rt_cat_lone(b); if (c.len) return rt_cat_lone(c); if (d.len) return rt_cat_lone(d); if (e.len) return rt_cat_lone(e); return rt_cat_lone(f); }
    int64_t la = rt_part_len(a), lb = rt_part_len(b), lc = rt_part_len(c), ld = rt_part_len(d), le = rt_part_len(e), lf = rt_part_len(f);
    lxl_str s = rt_str_new(la + lb + lc + ld + le + lf);
    char* q = s.p;
    q = rt_cat_put(q, a, la); q = rt_cat_put(q, b, lb); q = rt_cat_put(q, c, lc); q = rt_cat_put(q, d, ld); q = rt_cat_put(q, e, le); q = rt_cat_put(q, f, lf);
    return s;
}
lxl_str rt_str_concat7(lxl_str a, lxl_str b, lxl_str c, lxl_str d, lxl_str e, lxl_str f, lxl_str g) {
    if ((a.len != 0) + (b.len != 0) + (c.len != 0) + (d.len != 0) + (e.len != 0) + (f.len != 0) + (g.len != 0) <= 1) { if (a.len) return rt_cat_lone(a); if (b.len) return rt_cat_lone(b); if (c.len) return rt_cat_lone(c); if (d.len) return rt_cat_lone(d); if (e.len) return rt_cat_lone(e); if (f.len) return rt_cat_lone(f); return rt_cat_lone(g); }
    int64_t la = rt_part_len(a), lb = rt_part_len(b), lc = rt_part_len(c), ld = rt_part_len(d), le = rt_part_len(e), lf = rt_part_len(f), lg = rt_part_len(g);
    lxl_str s = rt_str_new(la + lb + lc + ld + le + lf + lg);
    char* q = s.p;
    q = rt_cat_put(q, a, la); q = rt_cat_put(q, b, lb); q = rt_cat_put(q, c, lc); q = rt_cat_put(q, d, ld); q = rt_cat_put(q, e, le); q = rt_cat_put(q, f, lf); q = rt_cat_put(q, g, lg);
    return s;
}
lxl_str rt_str_concat8(lxl_str a, lxl_str b, lxl_str c, lxl_str d, lxl_str e, lxl_str f, lxl_str g, lxl_str h) {
    if ((a.len != 0) + (b.len != 0) + (c.len != 0) + (d.len != 0) + (e.len != 0) + (f.len != 0) + (g.len != 0) + (h.len != 0) <= 1) { if (a.len) return rt_cat_lone(a); if (b.len) return rt_cat_lone(b); if (c.len) return rt_cat_lone(c); if (d.len) return rt_cat_lone(d); if (e.len) return rt_cat_lone(e); if (f.len) return rt_cat_lone(f); if (g.len) return rt_cat_lone(g); return rt_cat_lone(h); }
    int64_t la = rt_part_len(a), lb = rt_part_len(b), lc = rt_part_len(c), ld = rt_part_len(d), le = rt_part_len(e), lf = rt_part_len(f), lg = rt_part_len(g), lh = rt_part_len(h);
    lxl_str s = rt_str_new(la + lb + lc + ld + le + lf + lg + lh);
    char* q = s.p;
    q = rt_cat_put(q, a, la); q = rt_cat_put(q, b, lb); q = rt_cat_put(q, c, lc); q = rt_cat_put(q, d, ld); q = rt_cat_put(q, e, le); q = rt_cat_put(q, f, lf); q = rt_cat_put(q, g, lg); q = rt_cat_put(q, h, lh);
    return s;
}

void rt_str_append_to(lxl_str* s, lxl_str b) {
    if (b.len == 0) return;
    int64_t n = (int64_t)s->len + b.len;
    if (n > (int64_t)RT_STR_MAX) rt_trap(2, "string too long (4 GiB or more)", "runtime");
    const char* bp = RT_SP(b);
    if (s->cap && bp >= s->p && bp <= s->p + s->cap) {
        lxl_str t = rt_str_concat(*s, b);
        rt_str_drop(*s);
        *s = t;
        return;
    }
    if (s->cap >= n) {
        memcpy(s->p + s->len, bp, (size_t)b.len);
        s->len = (uint32_t)n;
        s->p[n] = 0;
        return;
    }
    int64_t nc = (int64_t)s->cap * 2;
    if (nc < n) nc = n;
    if (nc < 16) nc = 16;
    if (nc > (int64_t)RT_STR_MAX) nc = n;
    char* q = rt_alloc((size_t)nc + 1);
    memcpy(q, RT_SP(*s), (size_t)s->len);
    memcpy(q + s->len, bp, (size_t)b.len);
    q[n] = 0;
    if (s->cap) rt_free(s->p);
    s->p = q;
    s->cap = (uint32_t)nc;
    s->len = (uint32_t)n;
}
void rt_str_append_byte(lxl_str* s, uint8_t c) {
    if (s->cap > s->len) {
        s->p[s->len++] = (char)c;
        s->p[s->len] = 0;
        return;
    }
    char b[2] = {(char)c, 0};
    rt_str_append_to(s, (lxl_str){.p = b, .cap = 0, .len = 1});
}
void rt_str_clear(lxl_str* s) {
    if (s->cap) { s->len = 0; s->p[0] = 0; return; }
    *s = (lxl_str){.p = rt_empty, .cap = 0, .len = 0};
}
lxl_slice rt_str_bytes(lxl_str s) { return (lxl_slice){s.p, (int64_t)s.len}; }
uint8_t rt_str_byte(lxl_str s, int64_t i, const char* w) {
    if (i < 0 || i >= s.len) rt_trap(3, "string index out of range", w);
    return (uint8_t)RT_SP(s)[i];
}
uint64_t rt_str_word(lxl_str s, int64_t i, const char* w) {
    if (i < 0 || i > (int64_t)s.len - 8) rt_trap(3, "string index out of range", w);
    uint64_t v; __builtin_memcpy(&v, RT_SP(s) + i, 8); return v;
}
lxl_str rt_str_sub(lxl_str s, int64_t a, int64_t b, const char* w) {
    if (a < 0 || b < a || b > s.len) rt_trap(3, "string slice out of range", w);
    if (s.cap == 0) return (lxl_str){.p = s.p + a, .cap = 0, .len = (uint32_t)(b - a)};
    return rt_str_of(RT_SP(s) + a, b - a);
}
lxl_str rt_str_view(lxl_str s, int64_t a, int64_t b, const char* w) {
    if (a < 0 || b < a || b > s.len) rt_trap(3, "string slice out of range", w);
    return (lxl_str){.p = s.p + a, .cap = s.cap, .len = (uint32_t)(b - a)};
}
int64_t rt_str_find_byte(lxl_str s, int64_t from, uint8_t c) {
    if (from < 0) from = 0;
    if (from >= s.len) return -1;
    const char* p = memchr(RT_SP(s) + from, c, (size_t)(s.len - from));
    return p ? p - RT_SP(s) : -1;
}
int64_t rt_str_find_any(lxl_str s, int64_t from, lxl_str set) {
    if (from < 0) from = 0;
    if (set.len == 0 || from >= s.len) return -1;
    uint8_t t[256];
    memset(t, 0, sizeof t);
    for (uint32_t i = 0; i < set.len; i++) t[(uint8_t)RT_SP(set)[i]] = 1;
    for (int64_t i = from; i < s.len; i++) if (t[(uint8_t)RT_SP(s)[i]]) return i;
    return -1;
}
int64_t rt_str_find(lxl_str s, int64_t from, lxl_str t) {
    if (from < 0) from = 0;
    if (t.len == 0) return from <= s.len ? from : -1;
    if (from > (int64_t)s.len - (int64_t)t.len) return -1;
    const char* sp = RT_SP(s);
    const char* tp = RT_SP(t);
    for (int64_t i = from; i <= (int64_t)s.len - (int64_t)t.len; i++) {
        if (sp[i] == tp[0] && memcmp(sp + i, tp, t.len) == 0) return i;
    }
    return -1;
}
static inline int rt_in_set(const char* set, int64_t k, char c) {
    for (int64_t i = 0; i < k; i++) if (set[i] == c) return 1;
    return 0;
}
int64_t rt_str_find_pair(lxl_str s, int64_t from, int64_t i1, lxl_str set1, int64_t i2, lxl_str set2) {
    if (from < 0) from = 0;
    if (set1.len == 0 || set2.len == 0 || i1 < 0 || i2 < 0) return -1;
    int64_t hi = i1 > i2 ? i1 : i2;
    if (from + hi >= s.len) return -1;
    const char* p = RT_SP(s) + from;
    const char* last = RT_SP(s) + s.len - 1 - hi;
    for (; p <= last; p++)
        if (rt_in_set(RT_SP(set1), set1.len, p[i1]) && rt_in_set(RT_SP(set2), set2.len, p[i2])) return p - RT_SP(s);
    return -1;
}
lxl_str rt_str_from_bytes(lxl_slice b) { return rt_str_of(b.data, b.len); }
lxl_str rt_str_from_c(void* p) { return p ? rt_str_of(p, (int64_t)strlen(p)) : rt_str_new(0); }

static char* rt_cdup(lxl_str s) {
    if (memchr(RT_SP(s), 0, (size_t)s.len)) return 0;
    char* c = malloc((size_t)s.len + 1);
    if (!c) rt_trap(2, "out of memory", "runtime");
    memcpy(c, RT_SP(s), (size_t)s.len);
    c[s.len] = 0;
    return c;
}
static char** rt_ctmp;
static int64_t rt_nctmp, rt_cctmp;
const char* rt_cstr(lxl_str s, const char* w) {
    if (memchr(RT_SP(s), 0, (size_t)s.len)) rt_trap(12, "a string passed to C contains a NUL byte", w);
    if (RT_SP(s)[s.len] == 0) return RT_SP(s);
    if (rt_nctmp == rt_cctmp) {
        rt_cctmp = rt_cctmp ? rt_cctmp * 2 : 8;
        rt_ctmp = realloc(rt_ctmp, (size_t)rt_cctmp * sizeof *rt_ctmp);
        if (!rt_ctmp) rt_trap(2, "out of memory", "runtime");
    }
    return rt_ctmp[rt_nctmp++] = rt_cdup(s);
}
int64_t rt_cmark(void) { return rt_nctmp; }
static char rt_cempty;
void* rt_cdata(void* p) { return p ? p : &rt_cempty; }
void rt_cfree(int64_t m) { while (rt_nctmp > m) free(rt_ctmp[--rt_nctmp]); }

/* ---- integer and float formatting / parsing */

static uint64_t rt_div1e19(u128* v) {
    const uint64_t d = 10000000000000000000ULL;
    uint64_t hi = (uint64_t)(*v >> 64), lo = (uint64_t)*v, q, r;
    __asm__("divq %4" : "=a"(q), "=d"(r) : "a"(lo), "d"(hi % d), "rm"(d));
    *v = ((u128)(hi / d) << 64) | q;
    return r;
}
static const char rt_dig2[201] =
    "0001020304050607080910111213141516171819"
    "2021222324252627282930313233343536373839"
    "4041424344454647484950515253545556575859"
    "6061626364656667686970717273747576777879"
    "8081828384858687888990919293949596979899";
static __attribute__((noinline)) char* rt_digits64(char* end, uint64_t w) {
    for (; w >= 100; w /= 100) {
        const char* p = rt_dig2 + 2 * (w % 100);
        *--end = p[1]; *--end = p[0];
    }
    if (w >= 10) {
        *--end = rt_dig2[2 * w + 1]; *--end = rt_dig2[2 * w];
    } else {
        *--end = (char)('0' + (int)w);
    }
    return end;
}
static char* rt_digits(char* end, u128 v) {
    while (v > UINT64_MAX) {
        uint64_t r = rt_div1e19(&v);
        for (int i = 0; i < 9; i++, r /= 100) {
            const char* p = rt_dig2 + 2 * (r % 100);
            *--end = p[1]; *--end = p[0];
        }
        *--end = (char)('0' + (int)r);
    }
    return rt_digits64(end, (uint64_t)v);
}
static int rt_ndig64(uint64_t w) {
    static const uint64_t p10[20] = {1ULL, 10ULL, 100ULL, 1000ULL, 10000ULL, 100000ULL, 1000000ULL,
        10000000ULL, 100000000ULL, 1000000000ULL, 10000000000ULL, 100000000000ULL,
        1000000000000ULL, 10000000000000ULL, 100000000000000ULL, 1000000000000000ULL,
        10000000000000000ULL, 100000000000000000ULL, 1000000000000000000ULL,
        10000000000000000000ULL};
    int t = ((64 - __builtin_clzll(w | 1)) * 1233) >> 12;
    int n = t + (w >= p10[t]);
    return n ? n : 1;
}
static lxl_str rt_mag_to_str(u128 v, bool neg) {
    if (v > UINT64_MAX) {
        char buf[48], *p = rt_digits(buf + 48, v);
        if (neg) *--p = '-';
        return rt_str_of(p, buf + 48 - p);
    }
    int n = rt_ndig64((uint64_t)v) + neg;
    lxl_str s = rt_str_new(n);
    rt_digits(s.p + n, v);
    if (neg) s.p[0] = '-';
    return s;
}
lxl_str rt_u128_to_str(u128 v) { return rt_mag_to_str(v, false); }
lxl_str rt_i128_to_str(i128 v) { return rt_mag_to_str(v < 0 ? (u128)0 - (u128)v : (u128)v, v < 0); }
lxl_str rt_int_to_str(int64_t v) {
    uint64_t m = v < 0 ? 0 - (uint64_t)v : (uint64_t)v;
    int n = rt_ndig64(m) + (v < 0);
    lxl_str s = rt_str_new(n);
    rt_digits64(s.p + n, m);
    if (v < 0) s.p[0] = '-';
    return s;
}
lxl_str rt_u64_to_str(uint64_t v) { return rt_u128_to_str(v); }

typedef struct { int n; uint32_t w[240]; } rt_big;
static void big_set(rt_big* a, uint64_t v) { a->n = 0; while (v) { a->w[a->n++] = (uint32_t)v; v >>= 32; } }
static void big_trim(rt_big* a) { while (a->n > 0 && a->w[a->n - 1] == 0) a->n--; }
static void big_mul_small(rt_big* a, uint32_t m) {
    uint64_t c = 0;
    for (int i = 0; i < a->n; i++) { uint64_t t = (uint64_t)a->w[i] * m + c; a->w[i] = (uint32_t)t; c = t >> 32; }
    if (c) a->w[a->n++] = (uint32_t)c;
}
static void big_add_small(rt_big* a, uint32_t d) {
    uint64_t c = d;
    for (int i = 0; i < a->n && c; i++) { uint64_t t = (uint64_t)a->w[i] + c; a->w[i] = (uint32_t)t; c = t >> 32; }
    if (c) a->w[a->n++] = (uint32_t)c;
}
static void big_pow5(rt_big* a, int k) {
    for (; k >= 13; k -= 13) big_mul_small(a, 1220703125u);
    uint32_t m = 1;
    while (k-- > 0) m *= 5;
    big_mul_small(a, m);
}
static int big_bits(const rt_big* a) { return a->n ? 32 * (a->n - 1) + 32 - __builtin_clz(a->w[a->n - 1]) : 0; }
static int big_bit(const rt_big* a, int i) { return i / 32 < a->n ? (a->w[i / 32] >> (i % 32)) & 1 : 0; }
static void big_shl(rt_big* out, const rt_big* a, int s) {
    int ws = s / 32, bs = s % 32;
    if (!a->n) { out->n = 0; return; }
    out->n = a->n + ws + 1;
    for (int i = 0; i < out->n; i++) out->w[i] = 0;
    for (int i = 0; i < a->n; i++) {
        uint64_t v = (uint64_t)a->w[i] << bs;
        out->w[i + ws] |= (uint32_t)v;
        out->w[i + ws + 1] |= (uint32_t)(v >> 32);
    }
    big_trim(out);
}
static int big_cmp(const rt_big* a, const rt_big* b) {
    if (a->n != b->n) return a->n < b->n ? -1 : 1;
    for (int i = a->n - 1; i >= 0; i--) if (a->w[i] != b->w[i]) return a->w[i] < b->w[i] ? -1 : 1;
    return 0;
}
static void big_sub(rt_big* a, const rt_big* b) {
    int64_t br = 0;
    for (int i = 0; i < a->n; i++) {
        int64_t t = (int64_t)a->w[i] - (i < b->n ? b->w[i] : 0) - br;
        br = t < 0;
        a->w[i] = (uint32_t)(t + (br ? ((int64_t)1 << 32) : 0));
    }
    big_trim(a);
}
static uint32_t big_div_small(rt_big* a, uint32_t d) {
    uint64_t r = 0;
    for (int i = a->n - 1; i >= 0; i--) { uint64_t t = (r << 32) | a->w[i]; a->w[i] = (uint32_t)(t / d); r = t % d; }
    big_trim(a);
    return (uint32_t)r;
}
static uint64_t big_top(const rt_big* a, int* drop, int* sticky) {
    int L = big_bits(a), lo = L > 64 ? L - 64 : 0;
    uint64_t q = 0;
    for (int i = L - 1; i >= lo; i--) q = q << 1 | (uint64_t)big_bit(a, i);
    *sticky = 0;
    for (int i = 0; i < lo / 32 && i < a->n; i++) if (a->w[i]) *sticky = 1;
    for (int i = lo / 32 * 32; i < lo; i++) if (big_bit(a, i)) *sticky = 1;
    *drop = lo;
    return q;
}
static uint64_t flt_round(uint64_t q, int sticky, int e2, int neg) {
    uint64_t sign = (uint64_t)neg << 63;
    if (q == 0) return sign;
    int L = 64 - __builtin_clzll(q);
    int exp = L - 1 + e2;
    int drop = exp >= -1022 ? L - 53 : -1074 - e2;
    uint64_t m;
    if (drop <= 0) m = q << -drop;
    else if (drop > 64) m = 0;
    else {
        uint64_t rest = drop == 64 ? q : q & (((uint64_t)1 << drop) - 1);
        uint64_t half = (uint64_t)1 << (drop - 1);
        m = drop == 64 ? 0 : q >> drop;
        if (rest > half || (rest == half && (sticky || (m & 1)))) m++;
    }
    int lsb = e2 + drop;
    if (m >= ((uint64_t)1 << 53)) { m >>= 1; lsb++; }
    if (m >= ((uint64_t)1 << 52)) {
        int biased = lsb + 52 + 1023;
        if (biased >= 2047) return sign | 0x7ff0000000000000ULL;
        return sign | (uint64_t)biased << 52 | (m & 0xfffffffffffffULL);
    }
    return sign | m;
}
static double flt_of_bits(uint64_t b) { union { uint64_t b; double d; } u; u.b = b; return u.d; }
static uint64_t flt_bits(double d) { union { uint64_t b; double d; } u; u.d = d; return u.b; }
static int flt_lower(char c) { return c >= 'A' && c <= 'Z' ? c + 32 : c; }
static int flt_word(const char* p, const char* e, const char* w) {
    int n = 0;
    for (; w[n]; n++) if (p + n >= e || flt_lower(p[n]) != w[n]) return 0;
    return n;
}
static int flt_hex(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    c = (char)flt_lower(c);
    return c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1;
}
#include "pow5.inc"
#define FLT_POW5_MIN (-342)
#define FLT_POW5_MAX 308
static const double flt_pow10[23] = {1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11,
                                     1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22};
static int flt_fast(uint64_t w, int q, int neg, double* out) {
    if (w < ((uint64_t)1 << 53) && q >= -22 && q <= 22) {
        double d = (double)w;
        d = q < 0 ? d / flt_pow10[-q] : d * flt_pow10[q];
        *out = neg ? -d : d;
        return 1;
    }
    if (q < FLT_POW5_MIN || q > FLT_POW5_MAX) return 0;
    const uint64_t* t = flt_pow5[q - FLT_POW5_MIN];
    int64_t exponent = ((((int64_t)152170 + 65536) * q) >> 16) + 1024 + 63;
    int lz = __builtin_clzll(w);
    w <<= lz;
    unsigned __int128 p = (unsigned __int128)w * t[0];
    uint64_t lower = (uint64_t)p, upper = (uint64_t)(p >> 64);
    if ((upper & 0x1FF) == 0x1FF && lower + w < lower) {
        unsigned __int128 p2 = (unsigned __int128)w * t[1];
        uint64_t plow = (uint64_t)p2, mid = lower + (uint64_t)(p2 >> 64), high = upper;
        if (mid < lower) high++;
        if (mid + 1 == 0 && (high & 0x1FF) == 0x1FF && plow + w < plow) return 0;
        upper = high;
        lower = mid;
    }
    uint64_t upperbit = upper >> 63;
    uint64_t m = upper >> (upperbit + 9);
    lz += (int)(1 ^ upperbit);
    if (lower == 0 && (upper & 0x1FF) == 0 && (m & 3) == 1) return 0;
    m += m & 1;
    m >>= 1;
    if (m >= ((uint64_t)1 << 53)) { m = (uint64_t)1 << 52; lz--; }
    m &= ~((uint64_t)1 << 52);
    int64_t re = exponent - lz;
    if (re < 1 || re > 2046) return 0;
    *out = flt_of_bits(m | (uint64_t)re << 52 | (uint64_t)neg << 63);
    return 1;
}
static const char* flt_parse(const char* p, const char* e, double* out) {
    const char* s = p;
    while (s < e && (*s == ' ' || (*s >= '\t' && *s <= '\r'))) s++;
    int neg = 0;
    if (s < e && (*s == '+' || *s == '-')) neg = *s++ == '-';
    int n;
    if ((n = flt_word(s, e, "infinity")) || (n = flt_word(s, e, "inf"))) {
        *out = flt_of_bits((uint64_t)neg << 63 | 0x7ff0000000000000ULL);
        return s + n;
    }
    if ((n = flt_word(s, e, "nan"))) {
        s += n;
        const char* t = s;
        if (t < e && *t == '(') {
            t++;
            while (t < e && (flt_hex(*t) >= 0 || (*t >= 'g' && *t <= 'z') || (*t >= 'G' && *t <= 'Z') || *t == '_' ||
                             (*t >= '0' && *t <= '9'))) t++;
            if (t < e && *t == ')') s = t + 1;
        }
        *out = flt_of_bits((uint64_t)neg << 63 | 0x7ff8000000000000ULL);
        return s;
    }
    rt_big m, d, r, t;
    big_set(&m, 0);
    int digits = 0, k = 0, any = 0;
    if (e - s >= 3 && s[0] == '0' && (s[1] == 'x' || s[1] == 'X') &&
        (flt_hex(s[2]) >= 0 || (s[2] == '.' && e - s >= 4 && flt_hex(s[3]) >= 0))) {
        s += 2;
        int frac = 0;
        for (; s < e; s++) {
            if (*s == '.' && !frac) { frac = 1; continue; }
            int h = flt_hex(*s);
            if (h < 0) break;
            if (m.n || h) { big_mul_small(&m, 16); big_add_small(&m, (uint32_t)h); }
            if (frac) k -= 4;
        }
        if (s < e && (*s == 'p' || *s == 'P')) {
            const char* q = s + 1;
            int en = 0;
            if (q < e && (*q == '+' || *q == '-')) en = *q++ == '-';
            if (q < e && *q >= '0' && *q <= '9') {
                int x = 0;
                for (; q < e && *q >= '0' && *q <= '9'; q++) if (x < 100000) x = x * 10 + (*q - '0');
                k += en ? -x : x;
                s = q;
            }
        }
        int drop, sticky;
        uint64_t q = big_top(&m, &drop, &sticky);
        if (q && drop + k + big_bits(&m) - drop > 1100) { *out = flt_of_bits((uint64_t)neg << 63 | 0x7ff0000000000000ULL); return s; }
        if (q && drop + k + 64 < -1200) { *out = flt_of_bits((uint64_t)neg << 63); return s; }
        *out = flt_of_bits(flt_round(q, sticky, drop + k, neg));
        return s;
    }
    const char* d0 = s;
    uint64_t w = 0;
    int nd = 0, dq = 0, frac = 0, cut = 0;
    for (; s < e; s++) {
        if (*s == '.' && !frac) { frac = 1; continue; }
        if (*s < '0' || *s > '9') break;
        any = 1;
        if (nd < 19) {
            if (nd || *s != '0') { w = w * 10 + (uint64_t)(*s - '0'); nd++; }
            if (frac) dq--;
        } else {
            if (*s != '0') cut = 1;
            if (!frac) dq++;
        }
    }
    if (!any) return p;
    int ex = 0;
    if (s < e && (*s == 'e' || *s == 'E')) {
        const char* q = s + 1;
        int en = 0;
        if (q < e && (*q == '+' || *q == '-')) en = *q++ == '-';
        if (q < e && *q >= '0' && *q <= '9') {
            int x = 0;
            for (; q < e && *q >= '0' && *q <= '9'; q++) if (x < 100000) x = x * 10 + (*q - '0');
            ex = en ? -x : x;
            s = q;
        }
    }
    if (w == 0) { *out = flt_of_bits((uint64_t)neg << 63); return s; }
    if (!cut && flt_fast(w, dq + ex, neg, out)) return s;
    const char* end = s;
    frac = 0;
    for (s = d0; s < end; s++) {
        if (*s == '.' && !frac) { frac = 1; continue; }
        if (*s < '0' || *s > '9') break;
        if (m.n || *s != '0') { big_mul_small(&m, 10); big_add_small(&m, (uint32_t)(*s - '0')); digits++; }
        if (frac) k--;
    }
    k += ex;
    s = end;
    if (digits + k > 310) { *out = flt_of_bits((uint64_t)neg << 63 | 0x7ff0000000000000ULL); return s; }
    if (digits + k < -330) { *out = flt_of_bits((uint64_t)neg << 63); return s; }
    int drop, sticky;
    uint64_t q;
    if (k >= 0) {
        big_pow5(&m, k);
        q = big_top(&m, &drop, &sticky);
        *out = flt_of_bits(flt_round(q, sticky, drop + k, neg));
        return s;
    }
    big_set(&d, 1);
    big_pow5(&d, -k);
    int sh = big_bits(&d) - big_bits(&m) + 63;
    if (sh >= 0) { big_shl(&r, &m, sh); } else { r = m; t = d; big_shl(&d, &t, -sh); }
    q = 0;
    for (int i = 63; i >= 0; i--) {
        big_shl(&t, &d, i);
        if (big_cmp(&r, &t) >= 0) { big_sub(&r, &t); q |= (uint64_t)1 << i; }
    }
    *out = flt_of_bits(flt_round(q, r.n != 0, k - sh, neg));
    return s;
}
bool rt_parse_float(lxl_str s, double* out) {
    if (s.len == 0 || s.len > 400 || memchr(RT_SP(s), 0, (size_t)s.len)) return false;
    double d;
    if (flt_parse(RT_SP(s), RT_SP(s) + s.len, &d) != RT_SP(s) + s.len) return false;
    *out = d;
    return true;
}
static int flt_fmt(double d, int p, char* b) {
    uint64_t bits = flt_bits(d);
    int neg = (int)(bits >> 63), n = 0;
    int ex = (int)(bits >> 52 & 0x7ff);
    uint64_t mant = bits & 0xfffffffffffffULL;
    if (neg) b[n++] = '-';
    if (ex == 0x7ff) { const char* w = mant ? "nan" : "inf"; for (int i = 0; i < 3; i++) b[n++] = w[i]; return n; }
    if (ex == 0 && mant == 0) { b[n++] = '0'; return n; }
    uint64_t m = ex ? mant | (uint64_t)1 << 52 : mant;
    int e2 = ex ? ex - 1075 : -1074;
    rt_big a, t;
    char dg[800];
    big_set(&a, m);
    int dexp = 0;
    if (e2 >= 0) { t = a; big_shl(&a, &t, e2); } else { big_pow5(&a, -e2); dexp = e2; }
    int nd = 0;
    char rev[800];
    while (a.n) {
        uint32_t c = big_div_small(&a, 1000000000u);
        for (int i = 0; i < 9; i++) { rev[nd++] = (char)('0' + c % 10); c /= 10; }
    }
    while (nd > 1 && rev[nd - 1] == '0') nd--;
    for (int i = 0; i < nd; i++) dg[i] = rev[nd - 1 - i];
    int X = nd - 1 + dexp;
    if (nd > p) {
        int up = 0;
        if (dg[p] > '5') up = 1;
        else if (dg[p] == '5') {
            int rest = 0;
            for (int i = p + 1; i < nd; i++) if (dg[i] != '0') rest = 1;
            up = rest || ((dg[p - 1] - '0') & 1);
        }
        nd = p;
        if (up) {
            int i = p - 1;
            while (i >= 0 && dg[i] == '9') dg[i--] = '0';
            if (i >= 0) dg[i]++;
            else { dg[0] = '1'; for (int j = 1; j < p; j++) dg[j] = '0'; X++; }
        }
    }
    while (nd > 1 && dg[nd - 1] == '0') nd--;
    if (X < -4 || X >= p) {
        b[n++] = dg[0];
        if (nd > 1) { b[n++] = '.'; for (int i = 1; i < nd; i++) b[n++] = dg[i]; }
        b[n++] = 'e';
        b[n++] = X < 0 ? '-' : '+';
        int x = X < 0 ? -X : X;
        if (x >= 100) b[n++] = (char)('0' + x / 100);
        b[n++] = (char)('0' + x / 10 % 10);
        b[n++] = (char)('0' + x % 10);
    } else if (X >= 0) {
        for (int i = 0; i <= X; i++) b[n++] = i < nd ? dg[i] : '0';
        if (nd > X + 1) { b[n++] = '.'; for (int i = X + 1; i < nd; i++) b[n++] = dg[i]; }
    } else {
        b[n++] = '0'; b[n++] = '.';
        for (int i = 0; i < -X - 1; i++) b[n++] = '0';
        for (int i = 0; i < nd; i++) b[n++] = dg[i];
    }
    return n;
}
lxl_str rt_float_to_str(double d) {
    char buf[64];
    int n = 0;
    for (int p = 15; p <= 17; p++) {
        n = flt_fmt(d, p, buf);
        double back = 0;
        flt_parse(buf, buf + n, &back);
        if (back == d || d != d) break;
    }
    return rt_str_of(buf, n);
}

/* ---- fd / file / env / panic */

static void* rt_fd_any(int64_t fd);   /* the handle behind an fd (a file, a directory or a socket) */

int64_t rt_write_fd(int64_t fd, lxl_str s) {
    if (fd == 1 && !rt_ended) {
        if (rt_olen + (size_t)s.len > sizeof rt_obuf) rt_flush();
        if ((size_t)s.len <= sizeof rt_obuf) {
            memcpy(rt_obuf + rt_olen, RT_SP(s), (size_t)s.len);
            rt_olen += (size_t)s.len;
            return s.len;
        }
    }
    rt_flush();
    void* h = fd == 1 ? GetStdHandle(STD_OUTPUT_HANDLE) :
              fd == 2 ? GetStdHandle(STD_ERROR_HANDLE) : rt_fd_any(fd);
    if (!h || h == INVALID_HANDLE) return -1;
    int64_t off = 0;
    while (off < s.len) {
        uint32_t w = 0;
        if (!WriteFile(h, RT_SP(s) + off, (uint32_t)(s.len - off), &w, 0) || w == 0) return -1;
        off += w;
    }
    return off;
}

int64_t rt_read_file(lxl_str path, lxl_str* out) {
    char* cp = rt_cdup(path);
    if (!cp) return 22;
    uint16_t* wp = utf8_to_w(cp, (int)path.len);
    free(cp);
    if (!wp) return 22;
    void* h = CreateFileW(wp, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                          0, OPEN_EXISTING, FILE_ATTR_NORMAL, 0);
    win_hfree(wp);
    if (h == INVALID_HANDLE) return (int64_t)GetLastError();
    size_t cap = 4096, len = 0;
    char* buf = malloc(cap);
    for (;;) {
        if (len == cap) { cap *= 2; buf = realloc(buf, cap); }
        if (!buf) rt_trap(2, "out of memory", "runtime");
        uint32_t n = 0;
        if (!ReadFile(h, buf + len, (uint32_t)(cap - len), &n, 0)) {
            int64_t e = (int64_t)GetLastError();
            free(buf);
            CloseHandle(h);
            return e;
        }
        if (n == 0) break;
        len += n;
    }
    CloseHandle(h);
    lxl_str s = rt_str_of(buf, (int64_t)len);
    free(buf);
    rt_str_drop(*out);
    *out = s;
    return 0;
}

bool rt_getenv(lxl_str name, lxl_str* out) {
    char* cn = rt_cdup(name);
    if (!cn) return false;
    uint16_t* wn = utf8_to_w(cn, (int)name.len);
    free(cn);
    if (!wn) return false;
    uint32_t need = GetEnvironmentVariableW(wn, 0, 0);
    if (need == 0) { win_hfree(wn); return false; }
    uint16_t* wv = win_halloc((size_t)need * sizeof(uint16_t));
    if (!wv) rt_trap(2, "out of memory", "runtime");
    uint32_t got = GetEnvironmentVariableW(wn, wv, need);
    win_hfree(wn);
    if (got == 0 || got >= need) { win_hfree(wv); return false; }
    int ulen = 0;
    char* uv = w_to_utf8(wv, (int)got, &ulen);
    win_hfree(wv);
    lxl_str s = rt_str_of(uv, ulen);
    win_hfree(uv);
    rt_str_drop(*out);
    *out = s;
    return true;
}

__attribute__((noreturn)) static void rt_trap_with(int code, const char* msg, const char* with, const char* where) {
    rt_flush();
    eputs("Lexell: "); eputs(msg); eputs(" (the with at "); eputs(with); eputs(") at "); eputs(where); eputs("\n");
    eflush();
    rt_quit(code);
}

__attribute__((noreturn)) void rt_panic(lxl_str msg, const char* w) {
    rt_flush();
    eputs("Lexell: panic: "); eput(RT_SP(msg), msg.len); eputs(" at "); eputs(w); eputs("\n");
    eflush();
    rt_quit(12);
}

/* ---- arrays */

int64_t rt_idx(int64_t i, int64_t len, const char* w) {
    if (i < 0 || i >= len) rt_trap(3, "index out of range", w);
    return i;
}
int64_t rt_sidx(int64_t i, int64_t len, const char* w) {
    if (i < 0 || i >= len) rt_trap(3, "string index out of range", w);
    return i;
}
lxl_arr rt_arr_new(int64_t n, size_t size) {
    lxl_arr a = {0, n, n};
    if (n > 0) a.data = rt_alloc((size_t)n * size);
    return a;
}
lxl_arr rt_arr_fill(int64_t n, size_t size, const char* w) {
    if (n < 0) rt_trap(2, "negative array length", w);
    if (n > (int64_t)1 << 40) rt_trap(2, "out of memory", w);
    return rt_arr_new(n, size);
}
lxl_arr rt_arr_cap(int64_t n, size_t size, const char* w) {
    if (n < 0) rt_trap(2, "negative array capacity", w);
    if (n > (int64_t)1 << 40) rt_trap(2, "out of memory", w);
    lxl_arr a = {0, 0, 0};
    if (n == 0) return a;
    int64_t c = 1;
    while (c < n) c *= 2;
    a.data = rt_alloc((size_t)c * size);
    a.cap = c;
    return a;
}
void rt_arr_free(lxl_arr a) { if (a.data) rt_free(a.data); }
void* rt_arr_push(lxl_arr* a, size_t size) {
    if (a->len == a->cap) {
        int64_t nc = a->cap ? a->cap * 2 : 4;
        void* d = realloc(a->data, (size_t)nc * size);
        if (!d) rt_trap(2, "out of memory", "runtime");
        if (!a->data) rt_live_add(1);
        a->data = d; a->cap = nc;
    }
    return (char*)a->data + (size_t)(a->len++) * size;
}
void* rt_arr_pop(lxl_arr* a, size_t size, const char* w) {
    if (a->len == 0) rt_trap(3, "pop on an empty array", w);
    return (char*)a->data + (size_t)(--a->len) * size;
}
void rt_swap(lxl_slice a, int64_t i, int64_t j, size_t size, const char* w) {
    rt_idx(i, a.len, w); rt_idx(j, a.len, w);
    char* p = (char*)a.data + (size_t)i * size;
    char* q = (char*)a.data + (size_t)j * size;
    size_t k = 0;
    for (; k + 8 <= size; k += 8) {
        uint64_t x, y;
        __builtin_memcpy(&x, p + k, 8);
        __builtin_memcpy(&y, q + k, 8);
        __builtin_memcpy(p + k, &y, 8);
        __builtin_memcpy(q + k, &x, 8);
    }
    for (; k < size; k++) { char t = p[k]; p[k] = q[k]; q[k] = t; }
}
lxl_slice rt_as_slice(lxl_arr* a) { return (lxl_slice){a->data, a->len}; }
lxl_slice rt_sub(lxl_slice s, int64_t lo, int64_t hi, size_t size, const char* w) {
    if (lo < 0 || hi < lo || hi > s.len) rt_trap(3, "slice range out of bounds", w);
    return (lxl_slice){(char*)s.data + (size_t)lo * size, hi - lo};
}
void rt_str_append(lxl_arr* a, lxl_str s) {
    if (s.len == 0) return;
    int64_t n = a->len + (int64_t)s.len;
    if (n > a->cap) {
        int64_t nc = a->cap ? a->cap * 2 : 16;
        while (nc < n) nc *= 2;
        void* d = realloc(a->data, (size_t)nc);
        if (!d) rt_trap(2, "out of memory", "runtime");
        if (!a->data) rt_live_add(1);
        a->data = d; a->cap = nc;
    }
    memcpy((char*)a->data + a->len, RT_SP(s), (size_t)s.len);
    a->len = n;
}
int64_t rt_bytes_grow(lxl_arr* a, int64_t n, const char* w) {
    if (n < 0) rt_trap(2, "bytesGrow: negative length", w);
    int64_t at = a->len, m = at + n;
    if (m > a->cap) {
        int64_t nc = a->cap ? a->cap * 2 : 16;
        while (nc < m) nc *= 2;
        void* d = realloc(a->data, (size_t)nc);
        if (!d) rt_trap(2, "out of memory", "runtime");
        if (!a->data) rt_live_add(1);
        a->data = d; a->cap = nc;
    }
    memset((char*)a->data + at, 0, (size_t)n);
    a->len = m;
    return at;
}
void rt_bytes_trunc(lxl_arr* a, int64_t n, const char* w) {
    if (n < 0 || n > a->len) rt_trap(3, "bytesTrunc: length out of bounds", w);
    a->len = n;
}
lxl_str rt_str_view_bytes(lxl_arr* a) {
    if (a->len > (int64_t)RT_STR_MAX) rt_trap(2, "string too long (4 GiB or more)", "runtime");
    if (a->len + 1 > a->cap) {
        int64_t nc = a->cap ? a->cap * 2 : 16;
        while (nc < a->len + 1) nc *= 2;
        void* d = realloc(a->data, (size_t)nc);
        if (!d) rt_trap(2, "out of memory", "runtime");
        if (!a->data) rt_live_add(1);
        a->data = d; a->cap = nc;
    }
    ((char*)a->data)[a->len] = 0;
    return (lxl_str){.p = (char*)a->data, .cap = 1, .len = (uint32_t)a->len};
}
lxl_arr rt_str_to_bytes(lxl_str s) {
    lxl_arr a = rt_arr_new(s.len, 1);
    if (s.len) memcpy(a.data, RT_SP(s), (size_t)s.len);
    return a;
}
lxl_arr rt_args(void) {
    lxl_arr a = rt_arr_new(rt_argc, sizeof(lxl_str));
    for (int i = 0; i < rt_argc; i++)
        ((lxl_str*)a.data)[i] = rt_str_of(rt_argv[i], (int64_t)strlen(rt_argv[i]));
    return a;
}

/* ---- checked integers & conversions */

#define RT_OVF(w) rt_trap(10, "integer overflow", w)
#define RT_INT(N, T, MIN, BITS, SIGNED)                                                     \
T rt_add_##N(T a, T b, const char* w) { T r; if (__builtin_add_overflow(a, b, &r)) RT_OVF(w); return r; } \
T rt_sub_##N(T a, T b, const char* w) { T r; if (__builtin_sub_overflow(a, b, &r)) RT_OVF(w); return r; } \
T rt_mul_##N(T a, T b, const char* w) { T r; if (__builtin_mul_overflow(a, b, &r)) RT_OVF(w); return r; } \
T rt_wadd_##N(T a, T b) { T r; __builtin_add_overflow(a, b, &r); return r; }               \
T rt_wsub_##N(T a, T b) { T r; __builtin_sub_overflow(a, b, &r); return r; }               \
T rt_wmul_##N(T a, T b) { T r; __builtin_mul_overflow(a, b, &r); return r; }               \
T rt_div_##N(T a, T b, const char* w) {                                                     \
    if (b == 0) rt_trap(10, "division by zero", w);                                         \
    if (SIGNED && a == MIN && b == (T)-1) RT_OVF(w);                                        \
    return a / b; }                                                                         \
T rt_rem_##N(T a, T b, const char* w) {                                                     \
    if (b == 0) rt_trap(10, "division by zero", w);                                         \
    if (SIGNED && a == MIN && b == (T)-1) RT_OVF(w);                                        \
    return a % b; }                                                                         \
T rt_neg_##N(T a, const char* w) { T r; if (__builtin_sub_overflow((T)0, a, &r)) RT_OVF(w); return r; } \
T rt_shl_##N(T a, int64_t n, const char* w) {                                               \
    if (n < 0 || n >= BITS) rt_trap(10, "shift count out of range", w);                     \
    return (T)((u128)a << n); }                                                             \
T rt_shr_##N(T a, int64_t n, const char* w) {                                               \
    if (n < 0 || n >= BITS) rt_trap(10, "shift count out of range", w);                     \
    return a >> n; }

#define I128_MIN ((i128)((u128)1 << 127))
RT_INT(int, int64_t, INT64_MIN, 64, 1)
RT_INT(i32, int32_t, INT32_MIN, 32, 1)
RT_INT(u32, uint32_t, 0, 32, 0)
RT_INT(u64, uint64_t, 0, 64, 0)
RT_INT(byte, uint8_t, 0, 8, 0)
RT_INT(u16, uint16_t, 0, 16, 0)
RT_INT(i128, i128, I128_MIN, 128, 1)
RT_INT(u128, u128, 0, 128, 0)

#define RT_CV(N, T, LO, HI)                                                                 \
T rt_cvs_##N(i128 v, const char* w) {                                                       \
    if (v < (i128)(LO) || ((HI) >= 0 && (u128)v > (u128)(HI) && v >= 0))                   \
        rt_trap(10, "conversion out of range", w);                                         \
    return (T)v; }                                                                          \
T rt_cvu_##N(u128 v, const char* w) {                                                       \
    if (v > (u128)(HI)) rt_trap(10, "conversion out of range", w);                          \
    return (T)v; }                                                                          \
T rt_cvf_##N(double d, const char* w) {                                                     \
    if (!((d >= (double)(LO) || d > (double)(LO) - 1.0) && d < (double)(HI) + 1.0))         \
        rt_trap(10, "conversion out of range", w);                                         \
    return (T)d; }

#define U128_MAX (~(u128)0)
#define I128_MAX ((i128)(U128_MAX >> 1))
RT_CV(int, int64_t, INT64_MIN, INT64_MAX)
RT_CV(i32, int32_t, INT32_MIN, INT32_MAX)
RT_CV(u32, uint32_t, 0, UINT32_MAX)
RT_CV(u64, uint64_t, 0, UINT64_MAX)
RT_CV(byte, uint8_t, 0, 255)
RT_CV(u16, uint16_t, 0, UINT16_MAX)
RT_CV(i128, i128, I128_MIN, I128_MAX)
RT_CV(u128, u128, 0, U128_MAX)

/* ---- native 128-bit & float helpers */

u128 rt_n_udiv128(u128 a, u128 b) { return a / b; }
u128 rt_n_umod128(u128 a, u128 b) { return a % b; }
i128 rt_n_sdiv128(i128 a, i128 b) { return a / b; }
i128 rt_n_smod128(i128 a, i128 b) { return a % b; }
u128 rt_n_mul128(u128 a, u128 b) { return a * b; }
double rt_n_u64_to_double(uint64_t v) { return (double)v; }
double rt_n_i128_to_double(i128 v) { return (double)v; }
double rt_n_u128_to_double(u128 v) { return (double)v; }
i128 rt_n_double_to_i128(double d) { return (i128)d; }
u128 rt_n_double_to_u128(double d) { return (u128)d; }
uint64_t rt_n_double_to_u64(double d) { return (uint64_t)d; }

/* ---- lib helpers of std, math, hash and ffi
   The pure-C lxllib_* functions of rt.c that need no system interface of their own. */

DLLIMP uint64_t WINAPI GetTickCount64(void);
DLLIMP uint32_t WINAPI GetEnvironmentVariableA(const char* lpName, char* lpBuffer, uint32_t nSize);

static unsigned char rt_key[16];
static int rt_key_got;
/* lib std's hash key (std.lxl, "keyed hashing"): 16 bytes, a fixed key from LXL_HASH_SEED=n when
   that is set, else a per-process one from the clock and the cycle counter. Word i, 0 or 1. */
uint64_t lxllib_hash_key(int64_t i) {
    if (!rt_key_got) {
        char buf[32];
        uint32_t n = GetEnvironmentVariableA("LXL_HASH_SEED", buf, sizeof buf);
        uint64_t w0, w1;
        if (n > 0 && buf[0] >= '0' && buf[0] <= '9') {
            w0 = 0;
            for (uint32_t j = 0; j < n && buf[j] >= '0' && buf[j] <= '9'; j++) w0 = w0 * 10 + (uint64_t)(buf[j] - '0');
        } else {
            w0 = GetTickCount64() ^ (uint64_t)__builtin_ia32_rdtsc() ^ (uint64_t)(uintptr_t)rt_key;
            w0 = (w0 ^ (w0 >> 30)) * 0xbf58476d1ce4e5b9ULL;
        }
        w1 = w0 + 0x9e3779b97f4a7c15ULL;
        w1 = (w1 ^ (w1 >> 30)) * 0xbf58476d1ce4e5b9ULL;
        w1 = (w1 ^ (w1 >> 27)) * 0x94d049bb133111ebULL;
        w1 ^= w1 >> 31;
        for (int j = 0; j < 8; j++) { rt_key[j] = (unsigned char)(w0 >> (8 * j)); rt_key[8 + j] = (unsigned char)(w1 >> (8 * j)); }
        rt_key_got = 1;
    }
    uint64_t w = 0;
    for (int j = 7; j >= 0; j--) w = w << 8 | rt_key[(i & 1) * 8 + j];
    return w;
}
/* lib math's bitsOf and fromBits (math.lxl): a double's IEEE 754 bits as an int and back. */
int64_t lxllib_float_bits(double x) { union { double d; int64_t b; } u; u.d = x; return u.b; }
double lxllib_float_from_bits(int64_t b) { union { double d; int64_t b; } u; u.b = b; return u.d; }
/* lib hash's crc32c (hash.lxl): SSE4.2's crc32 instruction, 8 bytes a step. */
uint32_t lxllib_hash_crc32c(const void* p, int64_t n, uint32_t crc) {
    const unsigned char* b = (const unsigned char*)p;
    uint64_t c = (uint32_t)~crc;
    for (; n >= 8; b += 8, n -= 8) {
        uint64_t w;
        __builtin_memcpy(&w, b, 8);
        c = __builtin_ia32_crc32di(c, w);
    }
    uint32_t c32 = (uint32_t)c;
    for (; n > 0; b++, n--) c32 = __builtin_ia32_crc32qi(c32, *b);
    return ~c32;
}

static inline int rt_has_shani(void) { return (rt_hw_caps & RT_HW_BIT(HW_SHANI)) != 0; }

typedef int rt_v4si __attribute__((vector_size(16)));
typedef long long rt_v2di __attribute__((vector_size(16)));
typedef char rt_v16qi __attribute__((vector_size(16)));
static inline rt_v4si rt_loadu128(const void* p) { rt_v4si v; __builtin_memcpy(&v, p, 16); return v; }
static inline void rt_storeu128(void* p, rt_v4si v) { __builtin_memcpy(p, &v, 16); }

__attribute__((target("sha,sse4.1,ssse3")))
int64_t lxllib_sha256_blocks(uint32_t* state, const uint8_t* data, int64_t nblocks) {
    if (!rt_has_shani()) return 0;
    if (nblocks <= 0) return 1;
    static const uint32_t k[64] = {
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
        0x90befffau, 0xa4506cebu, 0xbef9a3f7u, 0xc67178f2u
    };
    const rt_v16qi shuf_mask = {3, 2, 1, 0, 7, 6, 5, 4, 11, 10, 9, 8, 15, 14, 13, 12};
    rt_v4si s0 = rt_loadu128(state);
    rt_v4si s1 = rt_loadu128(state + 4);
    rt_v4si state0 = __builtin_shufflevector(s0, s1, 5, 4, 1, 0);
    rt_v4si state1 = __builtin_shufflevector(s0, s1, 7, 6, 3, 2);

    for (int64_t b = 0; b < nblocks; b++) {
        rt_v4si abef = state0;
        rt_v4si cdgh = state1;

        rt_v4si msg0 = (rt_v4si)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data), shuf_mask);
        rt_v4si msg = msg0 + rt_loadu128(k + 0);
        state1 = __builtin_ia32_sha256rnds2(state1, state0, msg);
        msg = __builtin_ia32_pshufd(msg, 0x0E);
        state0 = __builtin_ia32_sha256rnds2(state0, state1, msg);

        rt_v4si msg1 = (rt_v4si)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + 16), shuf_mask);
        msg = msg1 + rt_loadu128(k + 4);
        state1 = __builtin_ia32_sha256rnds2(state1, state0, msg);
        msg = __builtin_ia32_pshufd(msg, 0x0E);
        state0 = __builtin_ia32_sha256rnds2(state0, state1, msg);
        msg0 = __builtin_ia32_sha256msg1(msg0, msg1);

        rt_v4si msg2 = (rt_v4si)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + 32), shuf_mask);
        msg = msg2 + rt_loadu128(k + 8);
        state1 = __builtin_ia32_sha256rnds2(state1, state0, msg);
        msg = __builtin_ia32_pshufd(msg, 0x0E);
        state0 = __builtin_ia32_sha256rnds2(state0, state1, msg);
        msg1 = __builtin_ia32_sha256msg1(msg1, msg2);

        rt_v4si msg3 = (rt_v4si)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + 48), shuf_mask);
        msg = msg3 + rt_loadu128(k + 12);
        state1 = __builtin_ia32_sha256rnds2(state1, state0, msg);
        msg = __builtin_ia32_pshufd(msg, 0x0E);
        state0 = __builtin_ia32_sha256rnds2(state0, state1, msg);
        msg0 = msg0 + (rt_v4si)__builtin_ia32_palignr128((rt_v2di)msg3, (rt_v2di)msg2, 32);
        msg0 = __builtin_ia32_sha256msg2(msg0, msg3);
        msg2 = __builtin_ia32_sha256msg1(msg2, msg3);

        for (int r = 16; r < 64; r += 16) {
            msg = msg0 + rt_loadu128(k + r);
            state1 = __builtin_ia32_sha256rnds2(state1, state0, msg);
            msg = __builtin_ia32_pshufd(msg, 0x0E);
            state0 = __builtin_ia32_sha256rnds2(state0, state1, msg);
            msg1 = msg1 + (rt_v4si)__builtin_ia32_palignr128((rt_v2di)msg0, (rt_v2di)msg3, 32);
            msg1 = __builtin_ia32_sha256msg2(msg1, msg0);
            msg3 = __builtin_ia32_sha256msg1(msg3, msg0);

            msg = msg1 + rt_loadu128(k + r + 4);
            state1 = __builtin_ia32_sha256rnds2(state1, state0, msg);
            msg = __builtin_ia32_pshufd(msg, 0x0E);
            state0 = __builtin_ia32_sha256rnds2(state0, state1, msg);
            msg2 = msg2 + (rt_v4si)__builtin_ia32_palignr128((rt_v2di)msg1, (rt_v2di)msg0, 32);
            msg2 = __builtin_ia32_sha256msg2(msg2, msg1);
            if (r + 16 < 64) msg0 = __builtin_ia32_sha256msg1(msg0, msg1);

            msg = msg2 + rt_loadu128(k + r + 8);
            state1 = __builtin_ia32_sha256rnds2(state1, state0, msg);
            msg = __builtin_ia32_pshufd(msg, 0x0E);
            state0 = __builtin_ia32_sha256rnds2(state0, state1, msg);
            msg3 = msg3 + (rt_v4si)__builtin_ia32_palignr128((rt_v2di)msg2, (rt_v2di)msg1, 32);
            msg3 = __builtin_ia32_sha256msg2(msg3, msg2);
            if (r + 16 < 64) msg1 = __builtin_ia32_sha256msg1(msg1, msg2);

            msg = msg3 + rt_loadu128(k + r + 12);
            state1 = __builtin_ia32_sha256rnds2(state1, state0, msg);
            msg = __builtin_ia32_pshufd(msg, 0x0E);
            state0 = __builtin_ia32_sha256rnds2(state0, state1, msg);
            if (r + 16 < 64) {
                msg0 = msg0 + (rt_v4si)__builtin_ia32_palignr128((rt_v2di)msg3, (rt_v2di)msg2, 32);
                msg0 = __builtin_ia32_sha256msg2(msg0, msg3);
                msg2 = __builtin_ia32_sha256msg1(msg2, msg3);
            }
        }
        state0 += abef;
        state1 += cdgh;
        data += 64;
    }

    s0 = __builtin_shufflevector(state0, state1, 3, 2, 7, 6);
    s1 = __builtin_shufflevector(state0, state1, 1, 0, 5, 4);
    rt_storeu128(state, s0);
    rt_storeu128(state + 4, s1);
    return 1;
}

__attribute__((target("sha,sse4.1,ssse3")))
int64_t lxllib_sha1_blocks(uint32_t* state, const uint8_t* data, int64_t nblocks) {
    if (!rt_has_shani()) return 0;
    if (nblocks <= 0) return 1;
    const rt_v16qi shuf_mask = {15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0};
    rt_v4si abcd = __builtin_ia32_pshufd(rt_loadu128(state), 0x1B);
    rt_v4si e0 = {0, 0, 0, (int)state[4]};

    for (int64_t b = 0; b < nblocks; b++) {
        rt_v4si abcd_save = abcd;
        rt_v4si e0_save = e0;

        rt_v4si msg0 = (rt_v4si)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data), shuf_mask);
        rt_v4si e1 = e0 + msg0;
        e0 = abcd;
        abcd = __builtin_ia32_sha1rnds4(abcd, e1, 0);

        rt_v4si msg1 = (rt_v4si)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + 16), shuf_mask);
        e1 = __builtin_ia32_sha1nexte(e0, msg1);
        e0 = abcd;
        abcd = __builtin_ia32_sha1rnds4(abcd, e1, 0);
        msg0 = __builtin_ia32_sha1msg1(msg0, msg1);

        rt_v4si msg2 = (rt_v4si)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + 32), shuf_mask);
        e1 = __builtin_ia32_sha1nexte(e0, msg2);
        e0 = abcd;
        abcd = __builtin_ia32_sha1rnds4(abcd, e1, 0);
        msg0 ^= msg2;
        msg1 = __builtin_ia32_sha1msg1(msg1, msg2);

        rt_v4si msg3 = (rt_v4si)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + 48), shuf_mask);
        e1 = __builtin_ia32_sha1nexte(e0, msg3);
        e0 = abcd;
        msg0 = __builtin_ia32_sha1msg2(msg0, msg3);
        abcd = __builtin_ia32_sha1rnds4(abcd, e1, 0);
        msg1 ^= msg3;
        msg2 = __builtin_ia32_sha1msg1(msg2, msg3);

        #define RT_S1_ROUND(fn, mA, mB, mC, mD) \
            e1 = __builtin_ia32_sha1nexte(e0, mA); \
            e0 = abcd; \
            mB = __builtin_ia32_sha1msg2(mB, mA); \
            abcd = __builtin_ia32_sha1rnds4(abcd, e1, fn); \
            mC ^= mA; \
            mD = __builtin_ia32_sha1msg1(mD, mA);

        RT_S1_ROUND(0, msg0, msg1, msg2, msg3)
        RT_S1_ROUND(1, msg1, msg2, msg3, msg0)
        RT_S1_ROUND(1, msg2, msg3, msg0, msg1)
        RT_S1_ROUND(1, msg3, msg0, msg1, msg2)
        RT_S1_ROUND(1, msg0, msg1, msg2, msg3)
        RT_S1_ROUND(1, msg1, msg2, msg3, msg0)
        RT_S1_ROUND(2, msg2, msg3, msg0, msg1)
        RT_S1_ROUND(2, msg3, msg0, msg1, msg2)
        RT_S1_ROUND(2, msg0, msg1, msg2, msg3)
        RT_S1_ROUND(2, msg1, msg2, msg3, msg0)
        RT_S1_ROUND(2, msg2, msg3, msg0, msg1)
        RT_S1_ROUND(3, msg3, msg0, msg1, msg2)
        RT_S1_ROUND(3, msg0, msg1, msg2, msg3)
        #undef RT_S1_ROUND

        e1 = __builtin_ia32_sha1nexte(e0, msg1);
        e0 = abcd;
        msg2 = __builtin_ia32_sha1msg2(msg2, msg1);
        abcd = __builtin_ia32_sha1rnds4(abcd, e1, 3);
        msg3 ^= msg1;

        e1 = __builtin_ia32_sha1nexte(e0, msg2);
        e0 = abcd;
        msg3 = __builtin_ia32_sha1msg2(msg3, msg2);
        abcd = __builtin_ia32_sha1rnds4(abcd, e1, 3);

        e1 = __builtin_ia32_sha1nexte(e0, msg3);
        e0 = abcd;
        abcd = __builtin_ia32_sha1rnds4(abcd, e1, 3);

        e0 = __builtin_ia32_sha1nexte(e0, e0_save);
        abcd += abcd_save;
        data += 64;
    }

    rt_storeu128(state, __builtin_ia32_pshufd(abcd, 0x1B));
    state[4] = (uint32_t)e0[3];
    return 1;
}

/* AVX-512 SHA-512 multibuffer and 4-way Keccak helpers are native-Linux only;
   returning 0 leaves the libraries on their scalar paths with identical bytes. */
int64_t lxllib_sha512_chunks8(const uint8_t* data, int64_t chunk_len, int64_t is384, uint8_t* out) {
    (void)data; (void)chunk_len; (void)is384; (void)out;
    return 0;
}
int64_t lxllib_mlkem_ntt_avx512(int32_t* f, const int32_t* zetas, int64_t inverse) {
    (void)f; (void)zetas; (void)inverse;
    return 0;
}
int64_t lxllib_keccak_f1600_x4(uint64_t* states) {
    (void)states;
    return 0;
}
/* AVX-512 masked-tail JSON scan helpers are native-Linux only; -1/-2 leave the
   pure-Lexell AVX2/scalar paths in json_scan.lxl with identical results. */
int64_t lxllib_json_skip_space(const void* s, int64_t pos, int64_t n) {
    (void)s; (void)pos; (void)n;
    return -1;
}
int64_t lxllib_json_scan_plain_ascii(const void* s, int64_t pos, int64_t n) {
    (void)s; (void)pos; (void)n;
    return -2;
}
int64_t lxllib_json_skip_string(const void* s, int64_t pos, int64_t n) {
    (void)s; (void)pos; (void)n;
    return -2;
}
int64_t lxllib_json_skip_container(const void* s, int64_t pos, int64_t n) {
    (void)s; (void)pos; (void)n;
    return -2;
}

static inline int rt_has_aesni(void) { return (rt_hw_caps & RT_HW_BIT(HW_AESNI)) != 0; }

int64_t lxllib_has_aesni(void) {
    return rt_has_aesni() ? 1 : 0;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static inline rt_v2di rt_aes128_step(rt_v2di k, rt_v2di kg) {
    rt_v2di t = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)kg, 0xff);
    k ^= __builtin_ia32_pslldqi128(k, 32);
    k ^= __builtin_ia32_pslldqi128(k, 32);
    k ^= __builtin_ia32_pslldqi128(k, 32);
    return k ^ t;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static inline rt_v2di rt_aes256_step2(rt_v2di k, rt_v2di kg) {
    rt_v2di t = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)kg, 0xaa);
    k ^= __builtin_ia32_pslldqi128(k, 32);
    k ^= __builtin_ia32_pslldqi128(k, 32);
    k ^= __builtin_ia32_pslldqi128(k, 32);
    return k ^ t;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static inline void rt_zeroize(void* p, size_t n) {
    volatile uint8_t* vp = (volatile uint8_t*)p;
    for (size_t i = 0; i < n; i++) vp[i] = 0;
    __asm__ volatile("" : : "r"(p) : "memory");
}
void lxllib_zeroize(void* p, int64_t n) {
    if (!p || n <= 0) return;
    rt_zeroize(p, (size_t)n);
}
void lxllib_zeroize_u32(uint32_t* p, int64_t n) {
    if (!p || n <= 0) return;
    rt_zeroize(p, (size_t)n * 4);
}
void lxllib_zeroize_u64(uint64_t* p, int64_t n) {
    if (!p || n <= 0) return;
    rt_zeroize(p, (size_t)n * 8);
}
void lxllib_zeroize_i32(int32_t* p, int64_t n) {
    if (!p || n <= 0) return;
    rt_zeroize(p, (size_t)n * 4);
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static inline void rt_aes192_step(rt_v2di* a, rt_v2di* b, rt_v2di kg) {
    rt_v2di k1 = *a;
    rt_v2di k2 = *b;
    rt_v2di t1 = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)kg, 0x55);
    k1 ^= __builtin_ia32_pslldqi128(k1, 32);
    k1 ^= __builtin_ia32_pslldqi128(k1, 32);
    k1 ^= __builtin_ia32_pslldqi128(k1, 32);
    k1 ^= t1;
    rt_v2di t2 = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)k1, 0xff);
    k2 ^= __builtin_ia32_pslldqi128(k2, 32);
    k2 ^= t2;
    *a = k1;
    *b = k2;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static int64_t rt_aes_expand_enc(const uint8_t* key, int64_t key_len, uint8_t* rk_out, int64_t* rounds_out) {
    if (key_len == 16) {
        *rounds_out = 10;
        rt_v2di k = (rt_v2di)rt_loadu128(key);
        rt_storeu128(rk_out + 0 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x01)); rt_storeu128(rk_out + 1 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x02)); rt_storeu128(rk_out + 2 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x04)); rt_storeu128(rk_out + 3 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x08)); rt_storeu128(rk_out + 4 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x10)); rt_storeu128(rk_out + 5 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x20)); rt_storeu128(rk_out + 6 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x40)); rt_storeu128(rk_out + 7 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x80)); rt_storeu128(rk_out + 8 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x1b)); rt_storeu128(rk_out + 9 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x36)); rt_storeu128(rk_out + 10 * 16, (rt_v4si)k);
        return 1;
    } else if (key_len == 24) {
        *rounds_out = 12;
        rt_v2di k1 = (rt_v2di)rt_loadu128(key);
        uint8_t tail[16];
        __builtin_memset(tail, 0, 16);
        __builtin_memcpy(tail, key + 16, 8);
        rt_v2di k2 = (rt_v2di)rt_loadu128(tail);
        rt_zeroize(tail, sizeof(tail));
        uint64_t lo2 = 0;
        rt_storeu128(rk_out + 0, (rt_v4si)k1); __builtin_memcpy(&lo2, &k2, 8); __builtin_memcpy(rk_out + 16, &lo2, 8);
        rt_aes192_step(&k1, &k2, __builtin_ia32_aeskeygenassist128(k2, 0x01)); rt_storeu128(rk_out + 24, (rt_v4si)k1); __builtin_memcpy(&lo2, &k2, 8); __builtin_memcpy(rk_out + 40, &lo2, 8);
        rt_aes192_step(&k1, &k2, __builtin_ia32_aeskeygenassist128(k2, 0x02)); rt_storeu128(rk_out + 48, (rt_v4si)k1); __builtin_memcpy(&lo2, &k2, 8); __builtin_memcpy(rk_out + 64, &lo2, 8);
        rt_aes192_step(&k1, &k2, __builtin_ia32_aeskeygenassist128(k2, 0x04)); rt_storeu128(rk_out + 72, (rt_v4si)k1); __builtin_memcpy(&lo2, &k2, 8); __builtin_memcpy(rk_out + 88, &lo2, 8);
        rt_aes192_step(&k1, &k2, __builtin_ia32_aeskeygenassist128(k2, 0x08)); rt_storeu128(rk_out + 96, (rt_v4si)k1); __builtin_memcpy(&lo2, &k2, 8); __builtin_memcpy(rk_out + 112, &lo2, 8);
        rt_aes192_step(&k1, &k2, __builtin_ia32_aeskeygenassist128(k2, 0x10)); rt_storeu128(rk_out + 120, (rt_v4si)k1); __builtin_memcpy(&lo2, &k2, 8); __builtin_memcpy(rk_out + 136, &lo2, 8);
        rt_aes192_step(&k1, &k2, __builtin_ia32_aeskeygenassist128(k2, 0x20)); rt_storeu128(rk_out + 144, (rt_v4si)k1); __builtin_memcpy(&lo2, &k2, 8); __builtin_memcpy(rk_out + 160, &lo2, 8);
        rt_aes192_step(&k1, &k2, __builtin_ia32_aeskeygenassist128(k2, 0x40)); rt_storeu128(rk_out + 168, (rt_v4si)k1); __builtin_memcpy(&lo2, &k2, 8); __builtin_memcpy(rk_out + 184, &lo2, 8);
        rt_aes192_step(&k1, &k2, __builtin_ia32_aeskeygenassist128(k2, 0x80)); rt_storeu128(rk_out + 192, (rt_v4si)k1);
        rt_zeroize(&lo2, sizeof(lo2));
        return 1;
    } else if (key_len == 32) {
        *rounds_out = 14;
        rt_v2di k1 = (rt_v2di)rt_loadu128(key);
        rt_v2di k2 = (rt_v2di)rt_loadu128(key + 16);
        rt_storeu128(rk_out + 0 * 16, (rt_v4si)k1);
        rt_storeu128(rk_out + 1 * 16, (rt_v4si)k2);
        k1 = rt_aes128_step(k1, __builtin_ia32_aeskeygenassist128(k2, 0x01)); rt_storeu128(rk_out + 2 * 16, (rt_v4si)k1);
        k2 = rt_aes256_step2(k2, __builtin_ia32_aeskeygenassist128(k1, 0x00)); rt_storeu128(rk_out + 3 * 16, (rt_v4si)k2);
        k1 = rt_aes128_step(k1, __builtin_ia32_aeskeygenassist128(k2, 0x02)); rt_storeu128(rk_out + 4 * 16, (rt_v4si)k1);
        k2 = rt_aes256_step2(k2, __builtin_ia32_aeskeygenassist128(k1, 0x00)); rt_storeu128(rk_out + 5 * 16, (rt_v4si)k2);
        k1 = rt_aes128_step(k1, __builtin_ia32_aeskeygenassist128(k2, 0x04)); rt_storeu128(rk_out + 6 * 16, (rt_v4si)k1);
        k2 = rt_aes256_step2(k2, __builtin_ia32_aeskeygenassist128(k1, 0x00)); rt_storeu128(rk_out + 7 * 16, (rt_v4si)k2);
        k1 = rt_aes128_step(k1, __builtin_ia32_aeskeygenassist128(k2, 0x08)); rt_storeu128(rk_out + 8 * 16, (rt_v4si)k1);
        k2 = rt_aes256_step2(k2, __builtin_ia32_aeskeygenassist128(k1, 0x00)); rt_storeu128(rk_out + 9 * 16, (rt_v4si)k2);
        k1 = rt_aes128_step(k1, __builtin_ia32_aeskeygenassist128(k2, 0x10)); rt_storeu128(rk_out + 10 * 16, (rt_v4si)k1);
        k2 = rt_aes256_step2(k2, __builtin_ia32_aeskeygenassist128(k1, 0x00)); rt_storeu128(rk_out + 11 * 16, (rt_v4si)k2);
        k1 = rt_aes128_step(k1, __builtin_ia32_aeskeygenassist128(k2, 0x20)); rt_storeu128(rk_out + 12 * 16, (rt_v4si)k1);
        k2 = rt_aes256_step2(k2, __builtin_ia32_aeskeygenassist128(k1, 0x00)); rt_storeu128(rk_out + 13 * 16, (rt_v4si)k2);
        k1 = rt_aes128_step(k1, __builtin_ia32_aeskeygenassist128(k2, 0x40)); rt_storeu128(rk_out + 14 * 16, (rt_v4si)k1);
        return 1;
    }
    return 0;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static inline rt_v2di rt_aes_dec1(const uint8_t* rk, int64_t rounds, rt_v2di b) {
    b ^= (rt_v2di)rt_loadu128(rk);
    for (int64_t r = 1; r < rounds; r++) {
        b = __builtin_ia32_aesdec128(b, (rt_v2di)rt_loadu128(rk + r * 16));
    }
    return __builtin_ia32_aesdeclast128(b, (rt_v2di)rt_loadu128(rk + rounds * 16));
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static inline rt_v2di rt_aes_enc1(const uint8_t* rk, int64_t rounds, rt_v2di b) {
    b ^= (rt_v2di)rt_loadu128(rk);
    for (int64_t r = 1; r < rounds; r++) {
        b = __builtin_ia32_aesenc128(b, (rt_v2di)rt_loadu128(rk + r * 16));
    }
    return __builtin_ia32_aesenclast128(b, (rt_v2di)rt_loadu128(rk + rounds * 16));
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static inline rt_v2di rt_ghash_reduce(rt_v2di hi, rt_v2di lo) {
    const rt_v2di poly = {1LL, (long long)0xc200000000000000ULL};
    rt_v2di a = __builtin_ia32_pclmulqdq128(lo, poly, 0x10);
    rt_v2di tmp = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)lo, 0x4e) ^ a;
    rt_v2di b = __builtin_ia32_pclmulqdq128(tmp, poly, 0x10);
    return hi ^ (rt_v2di)__builtin_ia32_pshufd((rt_v4si)tmp, 0x4e) ^ b;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static inline rt_v2di rt_ghash_mul(rt_v2di x, rt_v2di h) {
    rt_v2di lo = __builtin_ia32_pclmulqdq128(x, h, 0x00);
    rt_v2di hi = __builtin_ia32_pclmulqdq128(x, h, 0x11);
    rt_v2di xh = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)x, 0x4e) ^ x;
    rt_v2di hh = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)h, 0x4e) ^ h;
    rt_v2di mid = __builtin_ia32_pclmulqdq128(xh, hh, 0x00) ^ lo ^ hi;
    lo ^= __builtin_ia32_pslldqi128(mid, 64);
    hi ^= __builtin_ia32_psrldqi128(mid, 64);
    return rt_ghash_reduce(hi, lo);
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static rt_v2di rt_ghash_update(rt_v2di y, const uint8_t* htab, const uint8_t* data, int64_t len) {
    const rt_v16qi bswap = {15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0};
    int64_t off = 0;
    if (len >= 128) {
        rt_v2di h[8];
        for (int i = 0; i < 8; i++) h[i] = (rt_v2di)rt_loadu128(htab + i * 16);
        while (off + 128 <= len) {
            rt_v2di d0 = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + off), bswap) ^ y;
            rt_v2di lo  = __builtin_ia32_pclmulqdq128(d0, h[7], 0x00);
            rt_v2di hi  = __builtin_ia32_pclmulqdq128(d0, h[7], 0x11);
            rt_v2di dx  = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)d0, 0x4e) ^ d0;
            rt_v2di hx  = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)h[7], 0x4e) ^ h[7];
            rt_v2di mid = __builtin_ia32_pclmulqdq128(dx, hx, 0x00);
            for (int i = 1; i < 8; i++) {
                rt_v2di di = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + off + i * 16), bswap);
                rt_v2di hk = h[7 - i];
                lo  ^= __builtin_ia32_pclmulqdq128(di, hk, 0x00);
                hi  ^= __builtin_ia32_pclmulqdq128(di, hk, 0x11);
                dx   = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)di, 0x4e) ^ di;
                hx   = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)hk, 0x4e) ^ hk;
                mid ^= __builtin_ia32_pclmulqdq128(dx, hx, 0x00);
            }
            mid ^= lo ^ hi;
            lo  ^= __builtin_ia32_pslldqi128(mid, 64);
            hi  ^= __builtin_ia32_psrldqi128(mid, 64);
            y = rt_ghash_reduce(hi, lo);
            off += 128;
        }
    }
    if (off + 64 <= len) {
        rt_v2di h0 = (rt_v2di)rt_loadu128(htab + 0 * 16);
        rt_v2di h1 = (rt_v2di)rt_loadu128(htab + 1 * 16);
        rt_v2di h2 = (rt_v2di)rt_loadu128(htab + 2 * 16);
        rt_v2di h3 = (rt_v2di)rt_loadu128(htab + 3 * 16);
        rt_v2di hs[4] = {h0, h1, h2, h3};
        while (off + 64 <= len) {
            rt_v2di d0 = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + off), bswap) ^ y;
            rt_v2di lo  = __builtin_ia32_pclmulqdq128(d0, hs[3], 0x00);
            rt_v2di hi  = __builtin_ia32_pclmulqdq128(d0, hs[3], 0x11);
            rt_v2di dx  = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)d0, 0x4e) ^ d0;
            rt_v2di hx  = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)hs[3], 0x4e) ^ hs[3];
            rt_v2di mid = __builtin_ia32_pclmulqdq128(dx, hx, 0x00);
            for (int i = 1; i < 4; i++) {
                rt_v2di di = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + off + i * 16), bswap);
                rt_v2di hk = hs[3 - i];
                lo  ^= __builtin_ia32_pclmulqdq128(di, hk, 0x00);
                hi  ^= __builtin_ia32_pclmulqdq128(di, hk, 0x11);
                dx   = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)di, 0x4e) ^ di;
                hx   = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)hk, 0x4e) ^ hk;
                mid ^= __builtin_ia32_pclmulqdq128(dx, hx, 0x00);
            }
            mid ^= lo ^ hi;
            lo  ^= __builtin_ia32_pslldqi128(mid, 64);
            hi  ^= __builtin_ia32_psrldqi128(mid, 64);
            y = rt_ghash_reduce(hi, lo);
            off += 64;
        }
    }
    rt_v2di h1 = (rt_v2di)rt_loadu128(htab);
    while (off + 16 <= len) {
        rt_v2di d = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + off), bswap);
        y = rt_ghash_mul(y ^ d, h1);
        off += 16;
    }
    if (off < len) {
        uint8_t partial[16];
        rt_storeu128(partial, (rt_v4si){0, 0, 0, 0});
        for (int64_t i = off; i < len; i++) partial[i - off] = data[i];
        rt_v2di d = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(partial), bswap);
        y = rt_ghash_mul(y ^ d, h1);
    }
    return y;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static void rt_aes_ctr_crypt(const uint8_t* rk, int64_t rounds, rt_v4si ctr_le,
                             const uint8_t* src, uint8_t* dst, int64_t len) {
    const rt_v16qi cswap = {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 15, 14, 13, 12};
    const rt_v4si one = {0, 0, 0, 1};
    const rt_v4si two = {0, 0, 0, 2};
    const rt_v4si three = {0, 0, 0, 3};
    const rt_v4si four = {0, 0, 0, 4};
    int64_t off = 0;
    if (len >= 64) {
        rt_v2di k0 = (rt_v2di)rt_loadu128(rk);
        rt_v2di kl = (rt_v2di)rt_loadu128(rk + rounds * 16);
        while (off + 64 <= len) {
            rt_v2di b0 = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)ctr_le, cswap) ^ k0;
            rt_v2di b1 = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)(ctr_le + one), cswap) ^ k0;
            rt_v2di b2 = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)(ctr_le + two), cswap) ^ k0;
            rt_v2di b3 = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)(ctr_le + three), cswap) ^ k0;
            ctr_le = ctr_le + four;
            for (int64_t r = 1; r < rounds; r++) {
                rt_v2di k = (rt_v2di)rt_loadu128(rk + r * 16);
                b0 = __builtin_ia32_aesenc128(b0, k);
                b1 = __builtin_ia32_aesenc128(b1, k);
                b2 = __builtin_ia32_aesenc128(b2, k);
                b3 = __builtin_ia32_aesenc128(b3, k);
            }
            b0 = __builtin_ia32_aesenclast128(b0, kl);
            b1 = __builtin_ia32_aesenclast128(b1, kl);
            b2 = __builtin_ia32_aesenclast128(b2, kl);
            b3 = __builtin_ia32_aesenclast128(b3, kl);
            rt_v2di p0 = (rt_v2di)rt_loadu128(src + off);
            rt_v2di p1 = (rt_v2di)rt_loadu128(src + off + 16);
            rt_v2di p2 = (rt_v2di)rt_loadu128(src + off + 32);
            rt_v2di p3 = (rt_v2di)rt_loadu128(src + off + 48);
            rt_storeu128(dst + off,      (rt_v4si)(p0 ^ b0));
            rt_storeu128(dst + off + 16, (rt_v4si)(p1 ^ b1));
            rt_storeu128(dst + off + 32, (rt_v4si)(p2 ^ b2));
            rt_storeu128(dst + off + 48, (rt_v4si)(p3 ^ b3));
            off += 64;
        }
    }
    while (off + 16 <= len) {
        rt_v2di ks = rt_aes_enc1(rk, rounds, (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)ctr_le, cswap));
        ctr_le = ctr_le + one;
        rt_v2di p = (rt_v2di)rt_loadu128(src + off);
        rt_storeu128(dst + off, (rt_v4si)(p ^ ks));
        off += 16;
    }
    if (off < len) {
        rt_v2di ks = rt_aes_enc1(rk, rounds, (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)ctr_le, cswap));
        uint8_t mask[16];
        rt_storeu128(mask, (rt_v4si)ks);
        for (int64_t i = off; i < len; i++) dst[i] = src[i] ^ mask[i - off];
        rt_zeroize(mask, sizeof(mask));
    }
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
int64_t lxllib_aes_init_enc(const uint8_t* key, int64_t key_len, uint8_t* rk_out) {
    if (!rt_has_aesni()) return 0;
    int64_t rounds = 0;
    if (!rt_aes_expand_enc(key, key_len, rk_out, &rounds)) return 0;
    __builtin_memcpy(rk_out + 240, &rounds, 8);
    return 1;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
int64_t lxllib_aes_init_dec(const uint8_t* key, int64_t key_len, uint8_t* rk_out) {
    if (!rt_has_aesni()) return 0;
    int64_t rounds = 0;
    uint8_t enc[240];
    if (!rt_aes_expand_enc(key, key_len, enc, &rounds)) return 0;
    rt_storeu128(rk_out, rt_loadu128(enc + rounds * 16));
    for (int64_t r = 1; r < rounds; r++) {
        rt_v2di inv = __builtin_ia32_aesimc128((rt_v2di)rt_loadu128(enc + (rounds - r) * 16));
        rt_storeu128(rk_out + r * 16, (rt_v4si)inv);
    }
    rt_storeu128(rk_out + rounds * 16, rt_loadu128(enc));
    __builtin_memcpy(rk_out + 240, &rounds, 8);
    rt_zeroize(enc, sizeof(enc));
    return 1;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
int64_t lxllib_aes_enc_block(const uint8_t* rk_state, const uint8_t* src, uint8_t* dst) {
    if (!rt_has_aesni()) return 0;
    int64_t rounds = 0;
    __builtin_memcpy(&rounds, rk_state + 240, 8);
    if (rounds != 10 && rounds != 12 && rounds != 14) return 0;
    rt_v2di out = rt_aes_enc1(rk_state, rounds, (rt_v2di)rt_loadu128(src));
    rt_storeu128(dst, (rt_v4si)out);
    return 1;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
int64_t lxllib_aes_dec_block(const uint8_t* rk_state, const uint8_t* src, uint8_t* dst) {
    if (!rt_has_aesni()) return 0;
    int64_t rounds = 0;
    __builtin_memcpy(&rounds, rk_state + 240, 8);
    if (rounds != 10 && rounds != 12 && rounds != 14) return 0;
    rt_v2di out = rt_aes_dec1(rk_state, rounds, (rt_v2di)rt_loadu128(src));
    rt_storeu128(dst, (rt_v4si)out);
    return 1;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
int64_t lxllib_aes_gcm_init(const uint8_t* key, int64_t key_len, uint8_t* state_out) {
    if (!rt_has_aesni()) return 0;
    int64_t rounds = 0;
    if (!rt_aes_expand_enc(key, key_len, state_out, &rounds)) return 0;
    __builtin_memcpy(state_out + 240, &rounds, 8);
    const rt_v16qi bswap = {15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0};
    const rt_v2di poly = {1LL, (long long)0xc200000000000000ULL};
    rt_v2di h0 = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)rt_aes_enc1(state_out, rounds, (rt_v2di){0, 0}), bswap);
    rt_v4si sign = __builtin_ia32_pshufd(__builtin_ia32_psradi128((rt_v4si)h0, 31), 0xff);
    rt_v2di h1 = __builtin_ia32_psllqi128(h0, 1) | __builtin_ia32_pslldqi128(__builtin_ia32_psrlqi128(h0, 63), 64);
    h1 ^= ((rt_v2di)sign & poly);
    rt_v2di cur = h1;
    rt_storeu128(state_out + 256, (rt_v4si)cur);
    for (int i = 1; i < 8; i++) {
        cur = rt_ghash_mul(cur, h1);
        rt_storeu128(state_out + 256 + i * 16, (rt_v4si)cur);
    }
    return 1;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
int64_t lxllib_aes_gcm_seal(const uint8_t* state, const uint8_t* nonce,
                            const uint8_t* aad, int64_t aad_len,
                            const uint8_t* pt, int64_t pt_len,
                            uint8_t* dst, uint8_t* tag_out) {
    if (!rt_has_aesni()) return 0;
    int64_t rounds = 0;
    __builtin_memcpy(&rounds, state + 240, 8);
    if (rounds != 10 && rounds != 12 && rounds != 14) return 0;

    uint8_t j0_bytes[16];
    for (int i = 0; i < 12; i++) j0_bytes[i] = nonce[i];
    j0_bytes[12] = 0; j0_bytes[13] = 0; j0_bytes[14] = 0; j0_bytes[15] = 1;
    rt_v2di tag_mask = rt_aes_enc1(state, rounds, (rt_v2di)rt_loadu128(j0_bytes));

    j0_bytes[12] = 2; j0_bytes[13] = 0; j0_bytes[14] = 0; j0_bytes[15] = 0;
    rt_v4si ctr_le = rt_loadu128(j0_bytes);
    rt_zeroize(j0_bytes, sizeof(j0_bytes));

    if (pt_len > 0) rt_aes_ctr_crypt(state, rounds, ctr_le, pt, dst, pt_len);

    const rt_v16qi bswap = {15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0};
    rt_v2di len_blk = {(long long)((uint64_t)pt_len * 8ULL), (long long)((uint64_t)aad_len * 8ULL)};
    const uint8_t* htab = state + 256;
    rt_v2di h1 = (rt_v2di)rt_loadu128(htab);
    rt_v2di y = {0, 0};
    if (aad_len > 0) y = rt_ghash_update(y, htab, aad, aad_len);
    if (pt_len > 0) y = rt_ghash_update(y, htab, dst, pt_len);
    y = rt_ghash_mul(y ^ len_blk, h1);
    rt_v2di t = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)y, bswap) ^ tag_mask;
    rt_storeu128(tag_out, (rt_v4si)t);
    return 1;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
int64_t lxllib_aes_gcm_open(const uint8_t* state, const uint8_t* nonce,
                            const uint8_t* aad, int64_t aad_len,
                            const uint8_t* ct, int64_t ct_len,
                            uint8_t* dst, const uint8_t* tag) {
    if (!rt_has_aesni()) return 0;
    int64_t rounds = 0;
    __builtin_memcpy(&rounds, state + 240, 8);
    if (rounds != 10 && rounds != 12 && rounds != 14) return 0;

    uint8_t j0_bytes[16];
    for (int i = 0; i < 12; i++) j0_bytes[i] = nonce[i];
    j0_bytes[12] = 0; j0_bytes[13] = 0; j0_bytes[14] = 0; j0_bytes[15] = 1;
    rt_v2di tag_mask = rt_aes_enc1(state, rounds, (rt_v2di)rt_loadu128(j0_bytes));

    const rt_v16qi bswap = {15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0};
    rt_v2di len_blk = {(long long)((uint64_t)ct_len * 8ULL), (long long)((uint64_t)aad_len * 8ULL)};
    const uint8_t* htab = state + 256;
    rt_v2di h1 = (rt_v2di)rt_loadu128(htab);
    rt_v2di y = {0, 0};
    if (aad_len > 0) y = rt_ghash_update(y, htab, aad, aad_len);
    if (ct_len > 0) y = rt_ghash_update(y, htab, ct, ct_len);
    y = rt_ghash_mul(y ^ len_blk, h1);
    rt_v2di calc = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)y, bswap) ^ tag_mask;
    rt_v2di exp  = (rt_v2di)rt_loadu128(tag);
    uint32_t eq  = (uint32_t)__builtin_ia32_pmovmskb128(__builtin_ia32_pcmpeqb128((rt_v16qi)calc, (rt_v16qi)exp));
    if (eq != 0xffffu) {
        rt_zeroize(j0_bytes, sizeof(j0_bytes));
        return -1;
    }

    j0_bytes[12] = 2; j0_bytes[13] = 0; j0_bytes[14] = 0; j0_bytes[15] = 0;
    rt_v4si ctr_le = rt_loadu128(j0_bytes);
    rt_zeroize(j0_bytes, sizeof(j0_bytes));
    if (ct_len > 0) rt_aes_ctr_crypt(state, rounds, ctr_le, ct, dst, ct_len);
    return 1;
}
/* C memory for lib/ffi (and through it the database adapters): a zeroed buffer from the runtime's
   allocator (counted by LXL_CHECK), byte, int32 and pointer access by index, and copies between
   lxl byte arrays and C memory. */
void* lxllib_alloc(int64_t n) {
    size_t k = n > 0 ? (size_t)n : 1;
    void* p = rt_alloc(k);
    memset(p, 0, k);
    return p;
}
void lxllib_free(void* p) { if (p) rt_free(p); }
int64_t lxllib_peek(const void* p, int64_t i) { return ((const uint8_t*)p)[i]; }
void lxllib_poke(void* p, int64_t i, int64_t v) { ((uint8_t*)p)[i] = (uint8_t)v; }
int64_t lxllib_peek_i32(const void* p, int64_t i) { return ((const int32_t*)p)[i]; }
void lxllib_poke_i32(void* p, int64_t i, int64_t v) { ((int32_t*)p)[i] = (int32_t)v; }
void* lxllib_peek_ptr(const void* p, int64_t i) { return ((void* const*)p)[i]; }
void lxllib_poke_ptr(void* p, int64_t i, void* q) { ((void**)p)[i] = q; }
int64_t lxllib_peek_i64(const void* p, int64_t i) { return ((const int64_t*)p)[i]; }
void lxllib_poke_i64(void* p, int64_t i, int64_t v) { ((int64_t*)p)[i] = v; }
uint64_t lxllib_peek_u64(const void* p, int64_t i) { return ((const uint64_t*)p)[i]; }
void lxllib_poke_u64(void* p, int64_t i, uint64_t v) { ((uint64_t*)p)[i] = v; }
void lxllib_copy_in(void* dst, int64_t at, const void* src, int64_t n) { memcpy((char*)dst + at, src, (size_t)n); }
void lxllib_copy_out(void* dst, const void* src, int64_t at, int64_t n) { memcpy(dst, (const char*)src + at, (size_t)n); }
typedef int64_t (*lxllib_jit4_fn)(void*, void*, void*, int64_t);
int64_t lxllib_call_jit4(const void* code, void* a0, void* a1, void* a2, int64_t a3) {
    return ((lxllib_jit4_fn)(uintptr_t)code)(a0, a1, a2, a3);
}
int64_t lxllib_ptr_addr(const void* p) { return (int64_t)(uintptr_t)p; }
int64_t lxllib_bytes_addr(const void* p) { return (int64_t)(uintptr_t)p; }
int64_t lxllib_i32_addr(const void* p) { return (int64_t)(uintptr_t)p; }
int64_t lxllib_u32_addr(const void* p) { return (int64_t)(uintptr_t)p; }
extern double sin(double), cos(double), pow(double, double), tan(double), log(double), exp(double), atan2(double, double);
int64_t lxllib_math_fn_addr(int64_t which) {
    switch (which) {
        case 0: return (int64_t)(uintptr_t)&sin;
        case 1: return (int64_t)(uintptr_t)&cos;
        case 2: return (int64_t)(uintptr_t)&pow;
        case 3: return (int64_t)(uintptr_t)&tan;
        case 4: return (int64_t)(uintptr_t)&log;
        case 5: return (int64_t)(uintptr_t)&exp;
        case 6: return (int64_t)(uintptr_t)&atan2;
        default: return 0;
    }
}
int64_t lxllib_flush_out(void) {
    rt_flush();
    int e = rt_oerr;
    rt_oerr = 0;
    return e;
}

/* ---- C library functions that programs declare with `extern "c"` and that need no dynamic
   linking (SPEC 12). printf writes to a buffer of its own, as C's stdio buffers separately from
   the runtime's: fflush writes it out, and at exit it follows the runtime's own buffered output. */

DLLIMP uint32_t WINAPI GetCurrentProcessId(void);
DLLIMP uint32_t WINAPI GetCurrentDirectoryW(uint32_t nBufferLength, uint16_t* lpBuffer);
DLLIMP uint32_t WINAPI GetFileAttributesW(const uint16_t* lpFileName);
DLLIMP int WINAPI GetComputerNameExW(int fmt, uint16_t* buf, uint32_t* n);
#define GENERIC_WRITE     0x40000000u
#define FILE_APPEND_DATA  0x00000004u
#define CREATE_NEW        1
#define CREATE_ALWAYS     2
#define OPEN_ALWAYS       4
DLLIMP int WINAPI SetEnvironmentVariableA(const char* lpName, const char* lpValue);
DLLIMP void WINAPI GetSystemTimeAsFileTime(void* lpSystemTimeAsFileTime);

static int rt_errno;
int lxl_errno(void) { return rt_errno; }

int abs(int v) { return v < 0 ? -v : v; }
long labs(long v) { return v < 0 ? -v : v; }
int toupper(int c) { return c >= 'a' && c <= 'z' ? c - 32 : c; }
int tolower(int c) { return c >= 'A' && c <= 'Z' ? c + 32 : c; }
int isdigit(int c) { return c >= '0' && c <= '9'; }
int isspace(int c) { return c == ' ' || (c >= '\t' && c <= '\r'); }

static int rt_hexval(int c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}
int64_t strtoll(const char* s, char** end, int base) {
    const char* p = s;
    int neg = 0;
    while (isspace((unsigned char)*p)) p++;
    if (*p == '+' || *p == '-') { neg = *p == '-'; p++; }
    if ((base == 0 || base == 16) && p[0] == '0' && (p[1] == 'x' || p[1] == 'X') && rt_hexval((unsigned char)p[2]) >= 0) {
        p += 2; base = 16;
    } else if (base == 0 && p[0] == '0') {
        base = 8;
    } else if (base == 0) {
        base = 10;
    }
    uint64_t v = 0;
    int any = 0, d;
    while ((d = rt_hexval((unsigned char)*p)) >= 0 && d < base) { v = v * (uint64_t)base + (uint64_t)d; p++; any = 1; }
    if (end) *end = (char*)(any ? p : s);
    return neg ? -(int64_t)v : (int64_t)v;
}
int64_t strtol(const char* s, char** end, int base) { return strtoll(s, end, base); }
uint64_t strtoull(const char* s, char** end, int base) { return (uint64_t)strtoll(s, end, base); }
uint64_t strtoul(const char* s, char** end, int base) { return (uint64_t)strtoll(s, end, base); }
int atoi(const char* s) { return (int)strtoll(s, 0, 10); }
long atol(const char* s) { return (long)strtoll(s, 0, 10); }

char* strdup(const char* s) {
    size_t n = strlen(s);
    char* p = malloc(n + 1);
    if (p) memcpy(p, s, n + 1);
    return p;
}
char* strerror(int e) {
    switch (e) {
    case 0: return (char*)"Success";
    case 1: return (char*)"Operation not permitted";
    case 2: return (char*)"No such file or directory";
    case 3: return (char*)"No such process";
    case 4: return (char*)"Interrupted system call";
    case 5: return (char*)"Input/output error";
    case 6: return (char*)"No such device or address";
    case 7: return (char*)"Argument list too long";
    case 8: return (char*)"Exec format error";
    case 9: return (char*)"Bad file descriptor";
    case 10: return (char*)"No child processes";
    case 11: return (char*)"Resource temporarily unavailable";
    case 12: return (char*)"Cannot allocate memory";
    case 13: return (char*)"Permission denied";
    case 14: return (char*)"Bad address";
    case 16: return (char*)"Device or resource busy";
    case 17: return (char*)"File exists";
    case 18: return (char*)"Invalid cross-device link";
    case 19: return (char*)"No such device";
    case 20: return (char*)"Not a directory";
    case 21: return (char*)"Is a directory";
    case 22: return (char*)"Invalid argument";
    case 23: return (char*)"Too many open files in system";
    case 24: return (char*)"Too many open files";
    case 28: return (char*)"No space left on device";
    case 29: return (char*)"Illegal seek";
    case 30: return (char*)"Read-only file system";
    case 32: return (char*)"Broken pipe";
    case 34: return (char*)"Numerical result out of range";
    case 36: return (char*)"File name too long";
    case 39: return (char*)"Directory not empty";
    case 88: return (char*)"Socket operation on non-socket";
    case 90: return (char*)"Message too long";
    case 92: return (char*)"Protocol not available";
    case 95: return (char*)"Operation not supported";
    case 98: return (char*)"Address already in use";
    case 99: return (char*)"Cannot assign requested address";
    case 100: return (char*)"Network is down";
    case 101: return (char*)"Network is unreachable";
    case 102: return (char*)"Network dropped connection on reset";
    case 103: return (char*)"Software caused connection abort";
    case 104: return (char*)"Connection reset by peer";
    case 105: return (char*)"No buffer space available";
    case 107: return (char*)"Transport endpoint is not connected";
    case 108: return (char*)"Cannot send after transport endpoint shutdown";
    case 110: return (char*)"Connection timed out";
    case 111: return (char*)"Connection refused";
    case 112: return (char*)"Host is down";
    case 113: return (char*)"No route to host";
    case 125: return (char*)"Operation canceled";
    default: return (char*)"Unknown error";
    }
}
double ldexp(double x, int e) {
    union { double d; uint64_t b; } u;
    u.d = x;
    int ex = (int)((u.b >> 52) & 0x7ff);
    if (ex == 0 || ex == 0x7ff) return x;
    ex += e;
    if (ex >= 0x7ff) return x < 0 ? -__builtin_inf() : __builtin_inf();
    if (ex > 0) { u.b = (u.b & ~(0x7ffULL << 52)) | (uint64_t)ex << 52; return u.d; }
    while (ex <= 0) { x *= 0.5; ex++; }
    return x;
}
int64_t time(int64_t* t) {
    uint64_t ft = 0;
    GetSystemTimeAsFileTime(&ft);
    int64_t s = (int64_t)((ft - 116444736000000000ULL) / 10000000ULL);
    if (t) *t = s;
    return s;
}
int getpid(void) { return (int)GetCurrentProcessId(); }
int setenv(const char* name, const char* value, int overwrite) {
    (void)overwrite;
    return SetEnvironmentVariableA(name, value) ? 0 : -1;
}
int unsetenv(const char* name) { return SetEnvironmentVariableA(name, 0) ? 0 : -1; }
static char rt_genvbuf[4096];
char* getenv(const char* name) {
    uint32_t n = GetEnvironmentVariableA(name, rt_genvbuf, sizeof rt_genvbuf);
    if (n == 0 || n >= sizeof rt_genvbuf) {
        /* POSIX names Windows keeps under others (a program asking for HOME means the
           user's profile directory, and so on) */
        const char* alt = !strcmp(name, "HOME") ? "USERPROFILE" :
                          !strcmp(name, "TMPDIR") ? "TEMP" :
                          !strcmp(name, "USER") ? "USERNAME" : 0;
        if (!alt) return 0;
        n = GetEnvironmentVariableA(alt, rt_genvbuf, sizeof rt_genvbuf);
        if (n == 0 || n >= sizeof rt_genvbuf) return 0;
    }
    return rt_genvbuf;
}
/* open: only the failure path is faithful (any real file is opened and its handle closed at once);
   the descriptor number of a success is -7 so that it never aliases 0, 1 or 2. */
/* ---- sorting */

void qsort_r(void* base, size_t n, size_t size, int (*cmp)(const void*, const void*, void*), void* ud) {
    char* b = base;
    char tmp[256];
    for (size_t i = 1; i < n; i++) {
        size_t j = i;
        while (j > 0 && cmp(b + (j - 1) * size, b + j * size, ud) > 0) {
            memcpy(tmp, b + (j - 1) * size, size);
            memcpy(b + (j - 1) * size, b + j * size, size);
            memcpy(b + j * size, tmp, size);
            j--;
        }
    }
}
static int (*rt_qcmp)(const void*, const void*);
static int rt_qwrap(const void* a, const void* b, void* ud) { (void)ud; return rt_qcmp(a, b); }
void qsort(void* base, size_t n, size_t size, int (*cmp)(const void*, const void*)) {
    rt_qcmp = cmp;
    qsort_r(base, n, size, rt_qwrap, 0);
}
void* bsearch(const void* key, const void* base, size_t n, size_t size, int (*cmp)(const void*, const void*)) {
    const char* b = base;
    size_t lo = 0, hi = n;
    while (lo < hi) {
        size_t mid = lo + (hi - lo) / 2;
        int c = cmp(key, b + mid * size);
        if (c == 0) return (void*)(b + mid * size);
        if (c < 0) hi = mid; else lo = mid + 1;
    }
    return 0;
}

/* ---- signals: no preemption, only what raise delivers (the tests' use) */

static void (*rt_sig[32])(int);
void* signal(int sig, void* h) {
    if (sig < 0 || sig >= 32) return (void*)0;
    void* old = (void*)rt_sig[sig];
    rt_sig[sig] = (void (*)(int))h;
    return old;
}
int raise(int sig) {
    if (sig > 0 && sig < 32 && rt_sig[sig] && (void*)rt_sig[sig] != (void*)1) rt_sig[sig](sig);
    return 0;
}

/* ---- exit hooks: on_exit and atexit */

#define RT_HOOKS 8
static void (*rt_atexit_fns[RT_HOOKS])(void);
static void (*rt_onexit_fns[RT_HOOKS])(int, void*);
static void* rt_onexit_args[RT_HOOKS];
static int rt_natexit, rt_nonexit, rt_exiting;

static void rt_cflush(void);

static void rt_run_exit_hooks(void) {
    if (rt_exiting) return;
    rt_exiting = 1;
    while (rt_nonexit > 0) { rt_nonexit--; rt_onexit_fns[rt_nonexit](0, rt_onexit_args[rt_nonexit]); }
    while (rt_natexit > 0) { rt_natexit--; rt_atexit_fns[rt_natexit](); }
    rt_flush();
    rt_cflush();
}
int atexit(void (*f)(void)) {
    if (rt_natexit >= RT_HOOKS) return -1;
    rt_atexit_fns[rt_natexit++] = f;
    return 0;
}
int on_exit(void (*f)(int, void*), void* arg) {
    if (rt_nonexit >= RT_HOOKS) return -1;
    rt_onexit_fns[rt_nonexit] = f;
    rt_onexit_args[rt_nonexit] = arg;
    rt_nonexit++;
    return 0;
}
__attribute__((noreturn)) void exit(int code) {
    rt_run_exit_hooks();
    ExitProcess((uint32_t)code);
}
__attribute__((noreturn)) void _exit(int code) { rt_run_exit_hooks(); ExitProcess((uint32_t)code); }

/* ---- printf and snprintf */

static char rt_cbuf[8192];
static size_t rt_clen;

static void rt_craw(const char* p, size_t n) {
    void* h = GetStdHandle(STD_OUTPUT_HANDLE);
    uint32_t w = 0;
    while (n) {
        uint32_t k = n > 0x40000000u ? 0x40000000u : (uint32_t)n;
        if (!h || h == INVALID_HANDLE || !WriteFile(h, p, k, &w, 0) || w == 0) return;
        p += w; n -= w;
    }
}
static void rt_cflush(void) {
    if (rt_clen) { rt_craw(rt_cbuf, rt_clen); rt_clen = 0; }
}
static void rt_cput(const char* p, size_t n) {
    if (n > sizeof rt_cbuf) { rt_cflush(); rt_craw(p, n); return; }
    if (rt_clen + n > sizeof rt_cbuf) rt_cflush();
    memcpy(rt_cbuf + rt_clen, p, n);
    rt_clen += n;
}
int fflush(void* f) { (void)f; rt_cflush(); return 0; }

typedef __builtin_va_list rt_va;

typedef struct { char* o; size_t cap; size_t n; } rt_out;
static void oc(rt_out* s, char c) { if (s->o && s->n < s->cap) s->o[s->n] = c; s->n++; }
static void os(rt_out* s, const char* p, size_t n) { for (size_t i = 0; i < n; i++) oc(s, p[i]); }

static int rt_ffmt(char* b, double d, int prec) {          /* %f: fixed, prec digits */
    int n = 0;
    if (d != d) { memcpy(b, "nan", 3); return 3; }
    if (d > 1.7976931348623157e308) { memcpy(b, "inf", 3); return 3; }
    if (d < -1.7976931348623157e308) { memcpy(b, "-inf", 4); return 4; }
    if (d < 0 || (d == 0 && 1 / d < 0)) { b[n++] = '-'; d = -d; }
    int neg = n;
    uint64_t ip;
    if (d >= 18446744073709551615.0) {                     /* too large for the integer path */
        int k = flt_fmt(d, 17, b + n);
        if (k < 0) k = 0;
        n += k;
        if (neg && n == 1) b[n++] = '0';
        return n;
    }
    ip = (uint64_t)d;
    double frac = d - (double)ip;
    uint64_t scale = 1, fv = 0;
    for (int i = 0; i < prec; i++) scale *= 10;
    if (prec > 0) {
        fv = (uint64_t)(frac * (double)scale + 0.5);
        if (fv >= scale) { ip++; fv -= scale; }
    } else if (frac >= 0.5) {
        ip++;
    }
    char rev[24];
    int rn = 0;
    if (ip == 0) rev[rn++] = '0';
    while (ip) { rev[rn++] = (char)('0' + ip % 10); ip /= 10; }
    for (int i = rn - 1; i >= 0; i--) b[n++] = rev[i];
    if (prec > 0) {
        b[n++] = '.';
        for (int i = prec - 1; i >= 0; i--) { b[n + i] = (char)('0' + fv % 10); fv /= 10; }
        n += prec;
    }
    return n;
}

static int rt_vfmt(rt_out* s, const char* f, rt_va ap) {
    char tmp[576];
    for (; *f; f++) {
        if (*f != '%') { oc(s, *f); continue; }
        f++;
        int left = 0, zero = 0, plus = 0, space = 0, alt = 0, width = 0, prec = -1, lng = 0;
        for (;; f++) {
            if (*f == '-') left = 1;
            else if (*f == '0') zero = 1;
            else if (*f == '+') plus = 1;
            else if (*f == ' ') space = 1;
            else if (*f == '#') alt = 1;
            else break;
        }
        if (*f == '*') { width = __builtin_va_arg(ap, int); if (width < 0) { left = 1; width = -width; } f++; }
        else while (*f >= '0' && *f <= '9') { width = width * 10 + (*f++ - '0'); }
        if (*f == '.') {
            f++;
            prec = 0;
            if (*f == '*') { prec = __builtin_va_arg(ap, int); f++; }
            else while (*f >= '0' && *f <= '9') { prec = prec * 10 + (*f++ - '0'); }
        }
        for (;;) {
            if (*f == 'l') { lng = lng == 0 ? 1 : 2; f++; }
            else if (*f == 'h') { lng = -1; f++; }
            else if (*f == 'z' || *f == 't') { lng = 1; f++; }
            else break;
        }
        char conv = *f;
        if (!conv) break;
        int n = 0;
        if (conv == '%') { oc(s, '%'); continue; }
        if (conv == 'c') {
            tmp[n++] = (char)__builtin_va_arg(ap, int);
        } else if (conv == 's') {
            const char* p = __builtin_va_arg(ap, const char*);
            if (!p) p = "(null)";
            size_t k = strlen(p);
            if (prec >= 0 && (size_t)prec < k) k = (size_t)prec;
            memcpy(tmp, p, k);
            n = (int)k;
        } else if (conv == 'p') {
            uint64_t v = (uint64_t)(uintptr_t)__builtin_va_arg(ap, void*);
            if (!v) { memcpy(tmp, "(nil)", 5); n = 5; }
            else {
                tmp[n++] = '0'; tmp[n++] = 'x';
                char rev[20];
                int rn = 0;
                while (v) { rev[rn++] = "0123456789abcdef"[v & 15]; v >>= 4; }
                while (rn) tmp[n++] = rev[--rn];
            }
        } else if (conv == 'f' || conv == 'F' || conv == 'e' || conv == 'E' || conv == 'g' || conv == 'G') {
            double d = __builtin_va_arg(ap, double);
            if (conv == 'f' || conv == 'F') n = rt_ffmt(tmp, d, prec < 0 ? 6 : prec);
            else {
                int p = prec < 0 ? 17 : prec < 1 ? 1 : prec;
                n = flt_fmt(d, p, tmp);
            }
        } else {
            int64_t sv = 0;
            uint64_t uv = 0;
            if (conv == 'd' || conv == 'i') {
                /* Windows' long is 32 bits, but Lexell's int (and the slot) is 64: read 64 */
                sv = lng >= 1 ? __builtin_va_arg(ap, long long) : __builtin_va_arg(ap, int);
                uv = sv < 0 ? (uint64_t)0 - (uint64_t)sv : (uint64_t)sv;
            } else {
                uv = lng >= 1 ? __builtin_va_arg(ap, unsigned long long) : __builtin_va_arg(ap, unsigned);
                sv = (int64_t)uv;
            }
            int base = conv == 'x' || conv == 'X' ? 16 : conv == 'o' ? 8 : 10;
            char rev[24];
            int rn = 0;
            if (uv == 0) rev[rn++] = '0';
            while (uv) { rev[rn++] = (base == 16 ? "0123456789abcdef" : "0123456789")[uv % (unsigned)base]; uv /= (unsigned)base; }
            if (conv == 'X') for (int i = 0; i < rn; i++) rev[i] = (char)toupper(rev[i]);
            if ((conv == 'd' || conv == 'i') && sv < 0) tmp[n++] = '-';
            else if ((conv == 'd' || conv == 'i') && plus) tmp[n++] = '+';
            else if ((conv == 'd' || conv == 'i') && space) tmp[n++] = ' ';
            else if (alt && base == 16) { tmp[n++] = '0'; tmp[n++] = conv == 'X' ? 'X' : 'x'; }
            while (rn < (prec < 0 ? 0 : prec)) rev[rn++] = '0';
            while (rn) tmp[n++] = rev[--rn];
        }
        int pad = width > n ? width - n : 0;
        if (!left) for (int i = 0; i < pad; i++) oc(s, zero && !left && prec < 0 ? '0' : ' ');
        os(s, tmp, (size_t)n);
        if (left) for (int i = 0; i < pad; i++) oc(s, ' ');
    }
    return (int)s->n;
}
int vsnprintf(char* buf, size_t cap, const char* f, rt_va ap) {
    rt_out s = {buf, cap, 0};
    int n = rt_vfmt(&s, f, ap);
    if (cap) buf[s.n < cap ? s.n : cap - 1] = 0;
    return n;
}
int snprintf(char* buf, size_t cap, const char* f, ...) {
    rt_va ap;
    __builtin_va_start(ap, f);
    int n = vsnprintf(buf, cap, f, ap);
    __builtin_va_end(ap);
    return n;
}
int vsprintf(char* buf, const char* f, rt_va ap) { return vsnprintf(buf, (size_t)-1, f, ap); }
int sprintf(char* buf, const char* f, ...) {
    rt_va ap;
    __builtin_va_start(ap, f);
    int n = vsprintf(buf, f, ap);
    __builtin_va_end(ap);
    return n;
}
int printf(const char* f, ...) {
    char buf[1024];
    rt_va ap;
    __builtin_va_start(ap, f);
    rt_out s = {buf, sizeof buf, 0};
    rt_vfmt(&s, f, ap);
    __builtin_va_end(ap);
    if (s.n <= sizeof buf) rt_cput(buf, s.n);
    else {
        char* big = malloc(s.n + 1);
        if (big) {
            rt_out s2 = {big, s.n, 0};
            __builtin_va_start(ap, f);
            rt_vfmt(&s2, f, ap);
            __builtin_va_end(ap);
            rt_cput(big, s2.n);
            free(big);
        }
    }
    return (int)s.n;
}

/* ------------------------------------------------------------ tasks
   rt.h's tasks (lib/task.lxl; design/concurrency.md): stackful coroutines on one thread, a FIFO
   run queue, every suspension through rt_park, the drop-action stack per task, a deadlock when
   nothing is runnable (exit 14), and a park inside Shared.with (exit 13). Timers are a heap of
   parked tasks by deadline; the wait sleeps with Sleep. */

#define RT_STACK (256 * 1024)
#define RT_GUARD 4096
typedef struct rt_task rt_task;
typedef struct rt_scope rt_scope;
struct rt_scope { rt_task* owner; rt_scope* outer; rt_task *tasks, *last; int64_t live; bool closing; };
enum { RT_RUN, RT_PARKED, RT_DONE };
struct rt_task {
    void* sp;
    char* stk;
    void* (*run)(void*);
    void* job;
    void* res;
    void (*resdrop)(void*);
    rt_task* waiter;
    rt_task* next;
    rt_scope* scope;
    rt_task *snext, *sprev;
    rt_scope* scopes;
    int state, refs;
    bool cancelled, cancellable, promise, abandoned, forgotten;
    const char* pw;
    int why;
    int64_t deadline;
    int64_t wake_at, hidx;
    uint64_t tseq;
    int shdrop;
    rt_dact* ds;
    int64_t dn, dcap;
    char** ctmp;
    int64_t nctmp, cctmp;
};
#define RT_NEVER INT64_MAX
static rt_task rt_root = {.refs = 1, .deadline = RT_NEVER};
static rt_task* rt_cur = &rt_root;

/* The task switch: the C of the SysV version saves rbx, rbp and r12-r15, which is every
   callee-saved integer register there. Win64 also makes rdi, rsi and xmm6-xmm15 callee-saved, so
   here they are saved too; without them a task that kept a pointer in rsi, or a double in xmm6,
   across a park found another task's value on the way back. The frame a saved task sits on is
   [mxcsr/cw, xmm6..xmm15, rsi, rdi, r15..rbp, return address]. */
void rt_ctx_swap(void** save, void* to);
__asm__(".section .text.rt_ctx_swap,\"x\"\n.p2align 4\n.globl rt_ctx_swap\nrt_ctx_swap:\n"
        "\tpushq %rbp\n\tpushq %rbx\n\tpushq %r12\n\tpushq %r13\n\tpushq %r14\n\tpushq %r15\n"
        "\tpushq %rdi\n\tpushq %rsi\n"
        "\tsubq $168, %rsp\n"
        "\tstmxcsr (%rsp)\n\tfnstcw 4(%rsp)\n"
        "\tmovups %xmm6, 8(%rsp)\n\tmovups %xmm7, 24(%rsp)\n\tmovups %xmm8, 40(%rsp)\n"
        "\tmovups %xmm9, 56(%rsp)\n\tmovups %xmm10, 72(%rsp)\n\tmovups %xmm11, 88(%rsp)\n"
        "\tmovups %xmm12, 104(%rsp)\n\tmovups %xmm13, 120(%rsp)\n\tmovups %xmm14, 136(%rsp)\n"
        "\tmovups %xmm15, 152(%rsp)\n"
        "\tmovq %rsp, (%rcx)\n\tmovq %rdx, %rsp\n"
        "\tldmxcsr (%rsp)\n\tfldcw 4(%rsp)\n"
        "\tmovups 8(%rsp), %xmm6\n\tmovups 24(%rsp), %xmm7\n\tmovups 40(%rsp), %xmm8\n"
        "\tmovups 56(%rsp), %xmm9\n\tmovups 72(%rsp), %xmm10\n\tmovups 88(%rsp), %xmm11\n"
        "\tmovups 104(%rsp), %xmm12\n\tmovups 120(%rsp), %xmm13\n\tmovups 136(%rsp), %xmm14\n"
        "\tmovups 152(%rsp), %xmm15\n"
        "\taddq $168, %rsp\n"
        "\tpopq %rsi\n\tpopq %rdi\n"
        "\tpopq %r15\n\tpopq %r14\n\tpopq %r13\n\tpopq %r12\n\tpopq %rbx\n\tpopq %rbp\n\tret\n");

static rt_task *rt_rq_head, *rt_rq_tail;
static rt_task* rt_dead;
typedef struct rt_shared rt_shared;
static rt_shared* rt_with_top;
static char* rt_stk_free;
static int rt_nstk_free;
static int64_t rt_ntasks;
static char** rt_ctmp;
static int64_t rt_nctmp, rt_cctmp;
static uint64_t rt_tseq;
static unsigned rt_ticks;

static void rt_enqueue(rt_task* t) {
    t->next = 0;
    if (rt_rq_tail) rt_rq_tail->next = t; else rt_rq_head = t;
    rt_rq_tail = t;
}
static rt_task* rt_dequeue(void) {
    rt_task* t = rt_rq_head;
    if (t) { rt_rq_head = t->next; if (!rt_rq_head) rt_rq_tail = 0; }
    return t;
}
static uint32_t rt_oldprot;
#define PAGE_GUARD 0x100u
DLLIMP int WINAPI VirtualProtect(void* lpAddress, size_t dwSize, uint32_t flNewProtect, uint32_t* lpflOldProtect);

static char* rt_stack_get(void) {
    char* s = rt_stk_free;
    if (s) {
        rt_stk_free = *(char**)(s + RT_GUARD);
        rt_nstk_free--;
        return s;
    }
    /* The whole stack is committed and the page below it is a guard page (PAGE_GUARD raises
       EXCEPTION_STACK_OVERFLOW when it is touched), so a task that recurses too far is told, as on
       Linux, rather than writing into memory that is not there. */
    char* p = VirtualAlloc(0, RT_STACK + RT_GUARD, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
    if (!p) rt_trap(2, "out of memory (a task's stack)", "runtime");
    if (!VirtualProtect(p, RT_GUARD, PAGE_READWRITE | PAGE_GUARD, &rt_oldprot)) {
        VirtualFree(p, 0, MEM_RELEASE);
        rt_trap(2, "out of memory (a task's stack)", "runtime");
    }
    return p;
}
static void rt_stack_put(char* s) {
    if (rt_nstk_free >= 256) { VirtualFree(s, 0, MEM_RELEASE); return; }
    *(char**)(s + RT_GUARD) = rt_stk_free;
    rt_stk_free = s;
    rt_nstk_free++;
}
static void rt_release(rt_task* t) { if (--t->refs == 0) rt_free(t); }
static void rt_reap(rt_task* t) {
    rt_stack_put(t->stk);
    free(t->ds);
    free(t->ctmp);
    rt_release(t);
}
static void rt_resumed(void) {
    if (rt_dead) { rt_task* d = rt_dead; rt_dead = 0; rt_reap(d); }
}
static void rt_switch(rt_task* to) {
    rt_task* me = rt_cur;
    me->ds = rt_ds; me->dn = rt_dn; me->dcap = rt_dcap;
    me->ctmp = rt_ctmp; me->nctmp = rt_nctmp; me->cctmp = rt_cctmp;
    rt_ds = to->ds; rt_dn = to->dn; rt_dcap = to->dcap;
    rt_ctmp = to->ctmp; rt_nctmp = to->nctmp; rt_cctmp = to->cctmp;
    rt_cur = to;
    if (to->stk) rt_teb_stack(to->stk + RT_GUARD + RT_STACK, to->stk + RT_GUARD);
    else rt_teb_stack(rt_teb_base0, rt_teb_limit0);
    rt_ctx_swap(&me->sp, to->sp);
    rt_resumed();
}
static void rt_wake(rt_task* t) {
    if (t->state == RT_PARKED) { t->state = RT_RUN; rt_enqueue(t); }
}

/* ---- the clock and the timers */

DLLIMP int WINAPI QueryPerformanceCounter(int64_t* c);
DLLIMP int WINAPI QueryPerformanceFrequency(int64_t* f);
DLLIMP void WINAPI Sleep(uint32_t ms);

static int64_t rt_mono(void);
static int64_t rt_qpf;
static int64_t rt_mono(void) {
    int64_t c = 0;
    if (!rt_qpf) QueryPerformanceFrequency(&rt_qpf);
    QueryPerformanceCounter(&c);
    if (rt_qpf <= 0) return (int64_t)GetTickCount64() * 1000000;
    return c / rt_qpf * 1000000000 + (c % rt_qpf) * 1000000000 / rt_qpf;
}
static int64_t rt_after(int64_t ms) {
    int64_t now = rt_mono();
    if (ms <= 0) return now;
    return ms >= (RT_NEVER - 1 - now) / 1000000 ? RT_NEVER - 1 : now + ms * 1000000;
}
static inline bool rt_expired(void) { return rt_cur->deadline != RT_NEVER && rt_mono() >= rt_cur->deadline; }

static rt_task** rt_heap;
static int64_t rt_nheap, rt_cheap;
static bool rt_tless(rt_task* a, rt_task* b) {
    return a->wake_at < b->wake_at || (a->wake_at == b->wake_at && a->tseq < b->tseq);
}
static void rt_hset(int64_t i, rt_task* t) { rt_heap[i] = t; t->hidx = i + 1; }
static void rt_hup(int64_t i) {
    rt_task* t = rt_heap[i];
    while (i > 0 && rt_tless(t, rt_heap[(i - 1) / 2])) { rt_hset(i, rt_heap[(i - 1) / 2]); i = (i - 1) / 2; }
    rt_hset(i, t);
}
static void rt_hdown(int64_t i) {
    rt_task* t = rt_heap[i];
    for (;;) {
        int64_t c = 2 * i + 1;
        if (c >= rt_nheap) break;
        if (c + 1 < rt_nheap && rt_tless(rt_heap[c + 1], rt_heap[c])) c++;
        if (!rt_tless(rt_heap[c], t)) break;
        rt_hset(i, rt_heap[c]);
        i = c;
    }
    rt_hset(i, t);
}
static void rt_timer_add(rt_task* t, int64_t at) {
    if (rt_nheap == rt_cheap) {
        rt_cheap = rt_cheap ? 2 * rt_cheap : 64;
        rt_heap = realloc(rt_heap, (size_t)rt_cheap * sizeof *rt_heap);
        if (!rt_heap) rt_trap(2, "out of memory", "runtime");
    }
    t->wake_at = at;
    t->tseq = rt_tseq++;
    rt_heap[rt_nheap++] = t;
    rt_hup(rt_nheap - 1);
}
static void rt_timer_del(rt_task* t) {
    int64_t i = t->hidx - 1;
    rt_task* last = rt_heap[--rt_nheap];
    t->hidx = 0;
    if (i < rt_nheap) { rt_hset(i, last); rt_hup(i); rt_hdown(last->hidx - 1); }
}

/* The wait: expire the timers due, and sleep until the next one when nothing is runnable. */
/* The sockets section's wait: 1 when a parked task was woken, its timeout in ns (-1: none). */
static int rt_sock_poll(int64_t wait_ns);
/* Whether any task is parked on a socket, or watches one. */
static int rt_sock_busy(void);
static void rt_cancel(rt_task* t);

static void rt_poll(bool block, const char* w) {
    for (;;) {
        if (rt_nheap) {
            int64_t now = rt_mono();
            while (rt_nheap && rt_heap[0]->wake_at <= now) {
                rt_task* t = rt_heap[0];
                rt_timer_del(t);
                if (t->state == RT_PARKED) t->why = 3;          /* RT_WTIMEOUT */
                rt_wake(t);
            }
        }
        if (rt_rq_head || !block) return;
        if (!rt_nheap && !rt_sock_busy()) rt_trap(14, "deadlock: every task is parked", w);
        int64_t wait = rt_nheap ? rt_heap[0]->wake_at - rt_mono() : -1;
        if (rt_sock_busy()) {
            if (rt_sock_poll(wait) || rt_rq_head) return;
            continue;                                           /* a timer or a socket ended */
        }
        int64_t ms = wait <= 0 ? 0 : (wait + 999999) / 1000000;
        Sleep(ms > 0 ? (uint32_t)ms : 0);
    }
}
static rt_task* rt_next(const char* w) {
    if ((rt_nheap) && (++rt_ticks & 63) == 0) rt_poll(false, w);
    rt_task* t = rt_dequeue();
    if (!t) { rt_poll(true, w); t = rt_dequeue(); }
    return t;
}
static void rt_nopark(const char* w);
static int rt_park_until(bool cancellable, int64_t at, const char* w) {
    rt_task* me = rt_cur;
    me->pw = w;
    me->state = RT_PARKED;
    me->cancellable = cancellable;
    me->why = 0;
    if (at != RT_NEVER) rt_timer_add(me, at);
    rt_task* nx = rt_next(w);
    if (nx != me) rt_switch(nx);
    if (me->hidx) rt_timer_del(me);
    me->cancellable = false;
    return cancellable && me->cancelled ? 1 : me->why;
}
static void rt_park(bool cancellable, const char* w) { rt_park_until(cancellable, RT_NEVER, w); }

/* A blocking C call (design/concurrency.md): when other tasks could run, it goes to a small pool
   of helper threads, first in first out, and the calling task parks, checking the job's flag with
   a 1 ms timer; when nothing else could run, it runs here, where there is nothing
   to keep waiting. A helper runs C only, so it needs no heap of its own; the errno the call left
   is the runtime's, read back by the task that asked for it. */
typedef struct rt_blkjob rt_blkjob;
struct rt_blkjob {
    rt_dfn fn;
    void* a;
    int err;
    bool done;
    rt_blkjob* next;
};
static rt_blkjob *rt_blkq, *rt_blkq_tail;   /* under the lock */
static volatile int rt_blk_lk;
static void* rt_blk_sem;
static int rt_blk_n = 0;                    /* helpers started: 0 not yet, -1 none */

static void rt_blk_lock(void) {
    while (__atomic_exchange_n(&rt_blk_lk, 1, __ATOMIC_ACQUIRE))
        while (__atomic_load_n(&rt_blk_lk, __ATOMIC_RELAXED)) __asm__ __volatile__("pause");
}
static void rt_blk_unlock(void) { __atomic_store_n(&rt_blk_lk, 0, __ATOMIC_RELEASE); }

static uint32_t WINAPI rt_blk_worker(void* arg) {
    (void)arg;
    for (;;) {
        WaitForSingleObject(rt_blk_sem, 0xffffffff);
        rt_blk_lock();
        rt_blkjob* j = rt_blkq;
        if (j) {
            rt_blkq = j->next;
            if (!rt_blkq) rt_blkq_tail = 0;
        }
        rt_blk_unlock();
        if (!j) continue;
        j->fn(j->a);
        j->err = rt_errno;
        __atomic_store_n(&j->done, true, __ATOMIC_RELEASE);
    }
    return 0;
}
static void rt_blk_start(void) {
    const char* e = getenv("LXL_HELPERS");
    int n = e && *e ? atoi(e) : 4;
    if (n < 1) n = 1;
    if (n > 64) n = 64;
    rt_blk_n = -1;
    rt_blk_sem = CreateSemaphoreW(0, 0, 0x7fffffff, 0);
    if (!rt_blk_sem) return;
    int k = 0;
    for (; k < n; k++) if (!CreateThread(0, 0, rt_blk_worker, 0, 0, 0)) break;
    rt_blk_n = k > 0 ? k : -1;
}
/* task.onCancelCall: while its task waits for a blocking call, the call registered for it runs
   once on the program's thread when the task is cancelled or its deadline passes */
typedef struct rt_cc rt_cc;
struct rt_cc { rt_task* t; void (*fn)(void*); void* arg; rt_cc* next; };
static rt_cc* rt_ccs;
static rt_cc* rt_cc_of(rt_task* t) {
    for (rt_cc* c = rt_ccs; c; c = c->next)
        if (c->t == t) return c;
    return 0;
}
/* a call that a deadline must be able to stop has to leave the program's thread free */
static bool rt_cc_timed(void) { return rt_ccs && rt_cur->deadline != RT_NEVER && rt_cc_of(rt_cur); }
void rt_blocking(rt_dfn fn, void* a, const char* w) {
    rt_nopark(w);
    if (!rt_rq_head && !rt_nheap && !rt_sock_busy() && !rt_cc_timed()) { fn(a); return; }
    if (!rt_blk_n) rt_blk_start();
    if (rt_blk_n < 0) { fn(a); return; }
    rt_blkjob j;
    memset(&j, 0, sizeof j);
    j.fn = fn; j.a = a;
    rt_blk_lock();
    if (rt_blkq_tail) rt_blkq_tail->next = &j; else rt_blkq = &j;
    rt_blkq_tail = &j;
    rt_blk_unlock();
    ReleaseSemaphore(rt_blk_sem, 1, 0);
    rt_cc* c = rt_cc_of(rt_cur);
    while (!__atomic_load_n(&j.done, __ATOMIC_ACQUIRE)) {
        if (c && (rt_cur->cancelled || rt_expired())) { c->fn(c->arg); c = 0; }
        rt_park_until(c != 0, rt_after(1), w);
    }
    rt_errno = j.err;
}
static void rt_cancel(rt_task* t) {
    if (t->promise || t->state == RT_DONE || t->cancelled) return;
    t->cancelled = true;
    for (rt_scope* s = t->scopes; s; s = s->outer)
        for (rt_task* u = s->tasks; u; u = u->snext) rt_cancel(u);
    if (t->state == RT_PARKED && t->cancellable) rt_wake(t);
}
__attribute__((noreturn)) static void rt_task_boot(void) {
    rt_resumed();
    rt_task* t = rt_cur;
    void* r = t->run(t->job);
    t->job = 0;
    while (t->forgotten && r) { void* x = r; r = 0; t->resdrop(x); }
    t->res = r;
    t->state = RT_DONE;
    rt_ntasks--;
    rt_scope* s = t->scope;
    if (t->sprev) t->sprev->snext = t->snext; else s->tasks = t->snext;
    if (t->snext) t->snext->sprev = t->sprev; else s->last = t->sprev;
    t->scope = 0;
    if (--s->live == 0 && s->closing) rt_wake(s->owner);
    if (t->waiter) rt_wake(t->waiter);
    rt_task* nx = rt_next(s->owner->pw ? s->owner->pw : "runtime");
    rt_dead = t;
    rt_switch(nx);
    __builtin_unreachable();
}

void* lxllib_task_scope_open(void) {
    rt_scope* s = rt_alloc(sizeof *s);
    s->owner = rt_cur; s->outer = rt_cur->scopes; s->tasks = s->last = 0; s->live = 0; s->closing = false;
    rt_cur->scopes = s;
    return s;
}
void lxllib_task_scope_close(void* p, const char* w) {
    rt_scope* s = p;
    rt_nopark(w);
    while (s->live > 0) { s->closing = true; rt_park(false, w); }
    s->closing = false;
    rt_cur->scopes = s->outer;
    rt_free(s);
}
void* lxllib_task_start(void* sp, void* run, void* job, void* resdrop) {
    rt_scope* s = sp;
    rt_task* t = rt_alloc(sizeof *t);
    memset(t, 0, sizeof *t);
    t->stk = rt_stack_get();
    t->run = (void* (*)(void*))run; t->job = job; t->resdrop = (void (*)(void*))resdrop;
    t->refs = 2;
    t->cancelled = rt_cur->cancelled;
    t->deadline = rt_cur->deadline;
    t->scope = s;
    t->sprev = s->last;
    if (s->last) s->last->snext = t; else s->tasks = t;
    s->last = t;
    s->live++;
    rt_ntasks++;
    uint64_t* top = (uint64_t*)(t->stk + RT_GUARD + RT_STACK);
    uint32_t mx;
    uint16_t cw;
    __asm__ volatile("stmxcsr %0" : "=m"(mx));
    __asm__ volatile("fnstcw %0" : "=m"(cw));
    /* The frame rt_ctx_swap restores: its return address, then rsi, rdi, r15..rbp, then the 168
       bytes of mxcsr, x87 control word and xmm6-xmm15 (21 words, the control word first). */
    *--top = 0;
    *--top = (uint64_t)(uintptr_t)rt_task_boot;
    for (int i = 0; i < 8; i++) *--top = 0;
    for (int i = 0; i < 20; i++) *--top = 0;
    *--top = (uint64_t)mx | (uint64_t)cw << 32;
    t->sp = top;
    rt_enqueue(t);
    return t;
}
int64_t lxllib_task_wait(void* p, const char* w) {
    rt_task* t = p;
    rt_nopark(w);
    while (t->state != RT_DONE) {
        if (rt_cur->cancelled) return 1;
        if (rt_expired()) return 3;
        t->waiter = rt_cur;
        rt_park_until(true, rt_cur->deadline, w);
        t->waiter = 0;
    }
    return t->abandoned ? 2 : 0;
}
int64_t lxllib_task_wait_any(void** ts, int64_t n, const char* w) {
    rt_nopark(w);
    for (;;) {
        for (int64_t i = 0; i < n; i++)
            if (((rt_task*)ts[i])->state == RT_DONE) return i;
        if (rt_cur->cancelled) return -1;
        if (rt_expired()) return -2;
        for (int64_t i = 0; i < n; i++) ((rt_task*)ts[i])->waiter = rt_cur;
        rt_park_until(true, rt_cur->deadline, w);
        for (int64_t i = 0; i < n; i++) ((rt_task*)ts[i])->waiter = 0;
    }
}
void lxllib_task_forget(void* p) {
    rt_task* t = p;
    if (t->state == RT_DONE) {
        if (t->res) { void* x = t->res; t->res = 0; t->resdrop(x); }
    } else {
        t->forgotten = true;
        rt_cancel(t);
    }
    rt_release(t);
}
void lxllib_task_detach(void* p) {
    rt_task* t = p;
    if (t->state == RT_DONE) {
        if (t->res) { void* x = t->res; t->res = 0; t->resdrop(x); }
    } else {
        t->forgotten = true;
    }
    rt_release(t);
}
void lxllib_task_join(void* p, const char* w) {
    rt_task* t = p;
    rt_cancel(t);
    while (t->state != RT_DONE && !t->promise) {
        t->waiter = rt_cur;
        rt_park(false, w);
        t->waiter = 0;
    }
    lxllib_task_forget(t);
}
void* lxllib_task_take(void* p) {
    rt_task* t = p;
    void* r = t->res;
    t->res = 0;
    rt_release(t);
    return r;
}
int64_t lxllib_task_yield(const char* w) {
    rt_nopark(w);
    if (rt_nheap) rt_poll(false, w);
    if (rt_rq_head) {
        rt_enqueue(rt_cur);
        rt_switch(rt_dequeue());
    }
    return rt_cur->cancelled ? 1 : rt_expired() ? 3 : 0;
}
int64_t lxllib_task_cancelled(void) { return rt_cur->cancelled; }
int64_t lxllib_task_stack_left(void) {
    char* sp = (char*)__builtin_frame_address(0);
    char* limit = rt_teb_limit();           /* the running task's stack's low end, or main's */
    if (limit) return (int64_t)(sp - limit);
    if (rt_cur->stk) return (int64_t)(sp - (rt_cur->stk + RT_GUARD));
    return RT_STACK / 4;
}
int64_t lxllib_task_check(const char* w) {
    rt_nopark(w);
    return rt_cur->cancelled ? 1 : rt_expired() ? 3 : 0;
}
int64_t lxllib_task_sleep(int64_t ms, const char* w) {
    int64_t c = lxllib_task_check(w);
    if (c || ms <= 0) return c;
    int64_t at = rt_after(ms), dl = rt_cur->deadline;
    int r = rt_park_until(true, at < dl ? at : dl, w);
    return r == 3 && at <= dl ? 0 : r;
}
int64_t lxllib_task_within(int64_t ms) {
    int64_t old = rt_cur->deadline, at = rt_after(ms);
    if (at < old) rt_cur->deadline = at;
    return old;
}
void lxllib_task_restore(int64_t old) { rt_cur->deadline = old; }
void* lxllib_task_promise(void* resdrop) {
    rt_task* t = rt_alloc(sizeof *t);
    memset(t, 0, sizeof *t);
    t->promise = true;
    t->resdrop = (void (*)(void*))resdrop;
    t->refs = 2;
    return t;
}
void lxllib_task_complete(void* p, void* res) {
    rt_task* t = p;
    t->state = RT_DONE;
    if (t->forgotten) t->resdrop(res); else t->res = res;
    if (t->waiter) rt_wake(t->waiter);
    rt_release(t);
}
void lxllib_task_abandon(void* p) {
    rt_task* t = p;
    t->state = RT_DONE;
    t->abandoned = true;
    if (t->waiter) rt_wake(t->waiter);
    rt_release(t);
}

/* ---- Shared (lib/task.lxl): one box lent to one task at a time */

struct rt_shared {
    int64_t rc;
    int64_t wk;
    bool busy;
    const char* w;
    rt_shared* up;
    void* box;
    void (*drop)(void*);
};
static void rt_nopark(const char* w) {
    if (rt_with_top) rt_trap_with(13, "a task parked inside Shared.with", rt_with_top->w, w);
}
void* lxllib_sh_new(void* box, void* drop) {
    rt_shared* s = rt_alloc(sizeof *s);
    s->rc = 1; s->wk = 0; s->busy = false; s->box = box; s->drop = (void (*)(void*))drop;
    return s;
}
void rt_sh_dup(void* p) { if (p) ((rt_shared*)p)->rc++; }
static void rt_sh_free(rt_shared* s) {
    void* b = s->box;
    void (*d)(void*) = s->drop;
    s->box = 0;
    if (s->wk == 0) rt_free(s);
    if (rt_cur->shdrop) { rt_dpush(d, b); return; }
    rt_cur->shdrop++;
    rt_drun(d, b);
    rt_cur->shdrop--;
}
void rt_sh_drop(void* p) {
    rt_shared* s = p;
    if (s && --s->rc == 0 && !s->busy) rt_sh_free(s);
}
void* lxllib_sh_enter(void* p, const char* w) {
    rt_shared* s = p;
    if (s->busy) rt_trap_with(13, "Shared.with on a value whose with is already open", s->w, w);
    s->busy = true;
    s->w = w;
    s->up = rt_with_top;
    rt_with_top = s;
    return s->box;
}
void lxllib_sh_leave(void* p, void* box) {
    rt_shared* s = p;
    s->box = box;
    s->busy = false;
    rt_with_top = s->up;
    if (s->rc == 0) rt_sh_free(s);
}
void* lxllib_sh_weak(void* p) { ((rt_shared*)p)->wk++; return p; }
void lxllib_weak_drop(void* p) {
    rt_shared* s = p;
    if (--s->wk == 0 && s->rc == 0 && !s->busy) rt_free(s);
}
void* lxllib_weak_upgrade(void* p) {
    rt_shared* s = p;
    if (s->rc == 0) return 0;
    s->rc++;
    return p;
}

/* ---- the worker API */
int64_t lxllib_worker_ready(void) { return 0; }
void lxllib_worker_self(int64_t i) { (void)i; }
int64_t lxllib_worker_stop(void) { return 0; }
void lxllib_worker_exit(int64_t code) { rt_local_drop_all(); rt_quit((int)code); }
int64_t lxllib_worker_marks(int64_t n) { (void)n; return 0; }
void lxllib_worker_marks_free(void) {}
int64_t lxllib_worker_mark(int64_t i, int64_t v) { (void)v; return i; }
void* lxllib_task_cancel_call(void* fn, void* arg) {
    rt_cc* c = rt_alloc(sizeof *c);
    c->t = rt_cur;
    c->fn = (void (*)(void*))fn;
    c->arg = arg;
    c->next = rt_ccs;
    rt_ccs = c;
    return c;
}
void lxllib_task_cancel_call_end(void* h) {
    for (rt_cc** p = &rt_ccs; *p; p = &(*p)->next)
        if (*p == h) { *p = ((rt_cc*)h)->next; rt_free(h); return; }
}

/* two more of libc that lib/ and the tests declare */
size_t strnlen(const char* s, size_t n) {
    size_t k = 0;
    while (k < n && s[k]) k++;
    return k;
}
char* getcwd(char* buf, size_t n) {
    /* the Windows current directory as UTF-8; the drive root is the failure */
    uint16_t* w = (uint16_t*)rt_alloc(4096 * 2);
    uint32_t k = GetCurrentDirectoryW(4096, w);
    if (k == 0 || k > 4096) { rt_free(w); rt_errno = 2; return 0; }
    int len = 0;
    char* u = w_to_utf8(w, (int)k, &len);
    rt_free(w);
    if (!u || (size_t)len + 1 > n) { win_hfree(u); rt_errno = 34; return 0; }
    memcpy(buf, u, (size_t)len);
    buf[len] = 0;
    win_hfree(u);
    return buf;
}

/* ------------------------------------------------------------ files and directories
   rt.h's fs and io over Win32: a small descriptor table of open objects (files and directory
   searches), CreateFileW for paths, FindFirstFileW for directory entries (written out in
   getdents64's layout, which lib/fs.lxl parses), and Win32's error codes mapped to errno. */

DLLIMP void* WINAPI FindFirstFileW(const uint16_t* lpFileName, void* lpFindFileData);
DLLIMP int WINAPI FindNextFileW(void* hFindFile, void* lpFindFileData);
DLLIMP int WINAPI FindClose(void* hFindFile);
DLLIMP int WINAPI DeleteFileW(const uint16_t* p);
DLLIMP int WINAPI RemoveDirectoryW(const uint16_t* p);
DLLIMP int WINAPI CreateDirectoryW(const uint16_t* p, void* sa);
DLLIMP int WINAPI MoveFileExW(const uint16_t* a, const uint16_t* b, uint32_t flags);
DLLIMP int WINAPI CreateSymbolicLinkW(const uint16_t* link, const uint16_t* target, uint32_t flags);
DLLIMP int WINAPI FlushFileBuffers(void* h);
DLLIMP int WINAPI SetFilePointerEx(void* h, int64_t dist, int64_t* pos, uint32_t method);
DLLIMP int WINAPI SetEndOfFile(void* h);
DLLIMP int WINAPI GetFileAttributesExW(const uint16_t* p, int level, void* data);
DLLIMP int WINAPI GetConsoleMode(void* h, uint32_t* mode);
DLLIMP int WINAPI PeekNamedPipe(void* h, void* buf, uint32_t n, uint32_t* read, uint32_t* avail, void* ov);
DLLIMP int WINAPI GetFileInformationByHandleEx(void* h, int cls, void* info, uint32_t n);
DLLIMP int WINAPI SetCurrentDirectoryW(const uint16_t* p);
DLLIMP int WINAPI SetConsoleMode(void* h, uint32_t mode);
DLLIMP int WINAPI SetConsoleCtrlHandler(void* handler, int add);
#define FILE_FLAG_BACKUP_SEMANTICS  0x02000000u
#define FILE_FLAG_OPEN_REPARSE_POINT 0x00200000u
#define IO_REPARSE_TAG_SYMLINK      0xA000000Cu
DLLIMP int WINAPI GetConsoleScreenBufferInfo(void* h, void* info);

/* A server keeps thousands of connections open, so the table is large and its entries small:
   extra is a directory search's WIN32_FIND_DATAW (allocated for it), rdt/wrt are the tasks
   parked until they can read or write (the sockets section), as rt_task*. */
#define RT_MAXFD 32768
#define RT_FD_FILE 1
#define RT_FD_DIR 2
/* halves: of a split socket. hupmode: what hangup() watches for (1: the end of the peer's stream,
   2: a reset); gone: the same bits for what has been seen. All three fit beside kind, so the table
   (in every program's image) is no larger for them. */
typedef struct { void* h; int kind; uint8_t halves, hupmode, gone; void* extra; void* rdt; void* wrt; } rt_fdobj;
static rt_fdobj rt_fds[RT_MAXFD];
static void** rt_hups;                           /* the task hangup() armed, by descriptor: made when first used */
#define RT_HUP(i) (rt_hups ? rt_hups[i] : 0)
static int rt_fd_high = 3;                       /* one past the last descriptor handed out */
static volatile int rt_fd_lk;
static inline void rt_fd_lock(void) {
    while (__atomic_exchange_n(&rt_fd_lk, 1, __ATOMIC_ACQUIRE))
        while (__atomic_load_n(&rt_fd_lk, __ATOMIC_RELAXED)) __asm__ __volatile__("pause");
}
static inline void rt_fd_unlock(void) { __atomic_store_n(&rt_fd_lk, 0, __ATOMIC_RELEASE); }
static int rt_fd_new(void* h, int kind) {
    rt_fd_lock();
    for (int i = 3; i < rt_fd_high; i++) {
        if (!rt_fds[i].h) {
            rt_fds[i].h = h; rt_fds[i].kind = kind; rt_fds[i].extra = 0; rt_fds[i].rdt = rt_fds[i].wrt = 0;
            rt_fds[i].halves = rt_fds[i].hupmode = rt_fds[i].gone = 0;
            if (rt_hups) rt_hups[i] = 0;
            rt_fd_unlock();
            return i;
        }
    }
    if (rt_fd_high >= RT_MAXFD) { rt_fd_unlock(); return -1; }
    int fd = rt_fd_high++;
    rt_fds[fd].h = h; rt_fds[fd].kind = kind; rt_fds[fd].extra = 0; rt_fds[fd].rdt = rt_fds[fd].wrt = 0;
    rt_fds[fd].halves = rt_fds[fd].hupmode = rt_fds[fd].gone = 0;
    if (rt_hups) rt_hups[fd] = 0;
    rt_fd_unlock();
    return fd;
}
static int rt_errno_of(uint32_t e) {
    switch (e) {
    case 2: case 3: return 2;           /* not found, path not found */
    case 5: return 13;                  /* access denied */
    case 32: return 11;                 /* sharing violation: busy */
    case 80: case 183: return 17;       /* exists */
    case 145: return 39;                /* ERROR_DIR_NOT_EMPTY: a directory not empty */
    case 267: return 20;                /* not a directory */
    default: return (int)(e < 200 ? e : 5);
    }
}
/* A path as UTF-16, with POSIX separators turned into Windows ones: a leading / is the current
   drive's root, as a leading \ is (a program written for POSIX passes "/" and "/tmp/x"). */
static uint16_t* rt_wpath(const char* p) {
    int n = (int)strlen(p);
    char* q = win_halloc((size_t)n + 1);
    if (!q) return 0;
    for (int i = 0; i < n; i++) q[i] = p[i] == '/' ? '\\' : p[i];
    q[n] = 0;
    uint16_t* w = utf8_to_w(q, n);
    win_hfree(q);
    return w;
}
static void rt_ftime2(uint64_t ft, int64_t* s, int64_t* ns) {
    uint64_t t = ft >= 116444736000000000ULL ? ft - 116444736000000000ULL : 0;
    *s = (int64_t)(t / 10000000ULL);
    *ns = (int64_t)((t % 10000000ULL) * 100);
}

int64_t lxl_open(const char* path, int64_t how) {
    uint16_t* wp = rt_wpath(path);
    if (!wp) { rt_errno = 22; return -22; }
    uint32_t acc = GENERIC_READ, disp = OPEN_EXISTING;
    if (how == 1) { acc = GENERIC_WRITE; disp = CREATE_ALWAYS; }
    else if (how == 2) { acc = FILE_APPEND_DATA | GENERIC_WRITE; disp = OPEN_ALWAYS; }
    else if (how == 3) { acc = GENERIC_WRITE; disp = CREATE_NEW; }
    void* h = CreateFileW(wp, acc, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, 0, disp, FILE_ATTR_NORMAL, 0);
    win_hfree(wp);
    if (h == INVALID_HANDLE) { rt_errno = rt_errno_of(GetLastError()); return -(int64_t)rt_errno; }
    int fd = rt_fd_new(h, RT_FD_FILE);
    if (fd < 0) { CloseHandle(h); rt_errno = 24; return -24; }
    if (how == 2) SetFilePointerEx(h, 0, 0, 2);            /* append: at the end */
    return fd;
}
#define TRUNCATE_EXISTING      5
#define FILE_FLAG_WRITETHROUGH 0x80000000u
#define FILE_WRITE_ATTR        0x00000100u
/* POSIX open for programs that declare it (Linux flag values): the access mode, O_CREAT, O_EXCL,
   O_TRUNC, O_APPEND and O_DSYNC; a directory is not opened */
int open(const char* path, int flags, ...) {
    uint16_t* wp = utf8_to_w(path, (int)strlen(path));
    if (!wp) { rt_errno = 22; return -1; }
    int mode = flags & 3;
    uint32_t acc = mode == 0 ? GENERIC_READ : mode == 1 ? GENERIC_WRITE : GENERIC_READ | GENERIC_WRITE;
    if (flags & 0x400) acc = (acc & ~GENERIC_WRITE) | FILE_APPEND_DATA | (mode ? FILE_WRITE_ATTR : 0);
    uint32_t disp = OPEN_EXISTING;
    if ((flags & 0x40) && (flags & 0x80)) disp = CREATE_NEW;
    else if ((flags & 0x40) && (flags & 0x200)) disp = CREATE_ALWAYS;
    else if (flags & 0x40) disp = OPEN_ALWAYS;
    else if (flags & 0x200) disp = TRUNCATE_EXISTING;
    uint32_t attr = FILE_ATTR_NORMAL | ((flags & 0x1000) ? FILE_FLAG_WRITETHROUGH : 0);
    void* h = CreateFileW(wp, acc, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, 0, disp, attr, 0);
    win_hfree(wp);
    if (h == INVALID_HANDLE) { rt_errno = rt_errno_of(GetLastError()); return -1; }
    int fd = rt_fd_new(h, RT_FD_FILE);
    if (fd < 0) { CloseHandle(h); rt_errno = 24; return -1; }
    return fd;
}

static void* rt_fdh(int64_t fd) {   /* a pipe and a socket are handles as any other: ReadFile reads
                                       a pipe, and a socket is read by net's own recv */
    if (fd >= 0 && fd < RT_MAXFD && rt_fds[fd].h &&
        (rt_fds[fd].kind == RT_FD_FILE || rt_fds[fd].kind == 3 || rt_fds[fd].kind == 4))  /* sock, pipe */
        return rt_fds[fd].h;
    return 0;
}
static void* rt_fd_any(int64_t fd) {       /* rt_write_fd writes to a file, a directory's handle is not
                                              writable, and a socket is a handle as any other */
    if (fd < 0 || fd >= RT_MAXFD) return 0;
    return rt_fds[fd].h;
}
/* Non-blocking Windows console input buffer (fd 0 when STD_INPUT_HANDLE is a console):
   PeekConsoleInputW + ReadConsoleInputW drains key/resize/focus/mouse records without blocking
   the single cooperative-task thread, emits UTF-8 for UnicodeChars (including ConPTY VT streams),
   and synthesizes VT escapes for non-Unicode virtual keys when running outside ConPTY. */
#define RT_CON_CAP 4096
static uint8_t rt_con_buf[RT_CON_CAP];
static size_t rt_con_head, rt_con_tail;
static uint16_t rt_con_hi;
static volatile bool rt_con_resized;

static size_t rt_con_avail(void) { return (rt_con_tail - rt_con_head) & (RT_CON_CAP - 1); }
static size_t rt_con_free(void) { return RT_CON_CAP - 1 - rt_con_avail(); }
static void rt_con_push(uint8_t b) {
    if (rt_con_free() == 0) return;
    rt_con_buf[rt_con_tail] = b;
    rt_con_tail = (rt_con_tail + 1) & (RT_CON_CAP - 1);
}
static void rt_con_pushes(const char* s, size_t n) {
    for (size_t i = 0; i < n; i++) rt_con_push((uint8_t)s[i]);
}
static void rt_con_push_cp(uint32_t cp) {
    if (cp < 0x80) {
        rt_con_push((uint8_t)cp);
    } else if (cp < 0x800) {
        rt_con_push((uint8_t)(0xc0 | (cp >> 6)));
        rt_con_push((uint8_t)(0x80 | (cp & 0x3f)));
    } else if (cp < 0x10000) {
        rt_con_push((uint8_t)(0xe0 | (cp >> 12)));
        rt_con_push((uint8_t)(0x80 | ((cp >> 6) & 0x3f)));
        rt_con_push((uint8_t)(0x80 | (cp & 0x3f)));
    } else {
        rt_con_push((uint8_t)(0xf0 | (cp >> 18)));
        rt_con_push((uint8_t)(0x80 | ((cp >> 12) & 0x3f)));
        rt_con_push((uint8_t)(0x80 | ((cp >> 6) & 0x3f)));
        rt_con_push((uint8_t)(0x80 | (cp & 0x3f)));
    }
}
static void rt_con_push_mods_num(int mods) {
    if (mods >= 10) rt_con_push((uint8_t)('0' + mods / 10));
    rt_con_push((uint8_t)('0' + mods % 10));
}
static void rt_con_push_csi(int num, char fin, uint32_t cks, bool ss3) {
    int mods = 1 + ((cks & 0x10) ? 1 : 0) + ((cks & 0x03) ? 2 : 0) + ((cks & 0x0C) ? 4 : 0);
    rt_con_push(0x1b);
    if (ss3 && mods == 1) { rt_con_push('O'); rt_con_push((uint8_t)fin); return; }
    rt_con_push('[');
    if (num > 0) rt_con_push_mods_num(num);
    if (mods > 1) {
        rt_con_push(num > 0 ? ';' : '1');
        if (num == 0) rt_con_push(';');
        rt_con_push_mods_num(mods);
    }
    rt_con_push((uint8_t)fin);
}
static void rt_con_vk(uint16_t vk, uint32_t cks) {
    bool alt = (cks & 0x03) != 0;
    bool shift = (cks & 0x10) != 0;
    switch (vk) {
    case 0x26: rt_con_push_csi(0, 'A', cks, false); break;
    case 0x28: rt_con_push_csi(0, 'B', cks, false); break;
    case 0x27: rt_con_push_csi(0, 'C', cks, false); break;
    case 0x25: rt_con_push_csi(0, 'D', cks, false); break;
    case 0x24: rt_con_push_csi(0, 'H', cks, false); break;
    case 0x23: rt_con_push_csi(0, 'F', cks, false); break;
    case 0x21: rt_con_push_csi(5, '~', cks, false); break;
    case 0x22: rt_con_push_csi(6, '~', cks, false); break;
    case 0x2D: rt_con_push_csi(2, '~', cks, false); break;
    case 0x2E: rt_con_push_csi(3, '~', cks, false); break;
    case 0x70: rt_con_push_csi(0, 'P', cks, true); break;
    case 0x71: rt_con_push_csi(0, 'Q', cks, true); break;
    case 0x72: rt_con_push_csi(0, 'R', cks, true); break;
    case 0x73: rt_con_push_csi(0, 'S', cks, true); break;
    case 0x74: rt_con_push_csi(15, '~', cks, false); break;
    case 0x75: rt_con_push_csi(17, '~', cks, false); break;
    case 0x76: rt_con_push_csi(18, '~', cks, false); break;
    case 0x77: rt_con_push_csi(19, '~', cks, false); break;
    case 0x78: rt_con_push_csi(20, '~', cks, false); break;
    case 0x79: rt_con_push_csi(21, '~', cks, false); break;
    case 0x7A: rt_con_push_csi(23, '~', cks, false); break;
    case 0x7B: rt_con_push_csi(24, '~', cks, false); break;
    case 0x08: if (alt) rt_con_push(0x1b); rt_con_push(0x7f); break;
    case 0x09:
        if (shift) rt_con_pushes("\x1b[Z", 3);
        else { if (alt) rt_con_push(0x1b); rt_con_push('\t'); }
        break;
    case 0x0D: if (alt) rt_con_push(0x1b); rt_con_push('\r'); break;
    case 0x1B: rt_con_push(0x1b); break;
    default: break;
    }
}
static void rt_con_pump(void* h) {
    uint8_t recs[64 * 20];
    while (rt_con_free() >= 32) {
        uint32_t avail = 0;
        if (!PeekConsoleInputW(h, recs, 64, &avail) || avail == 0) break;
        uint32_t cap = (uint32_t)(rt_con_free() / 16);
        if (cap == 0) break;
        if (cap > 64) cap = 64;
        uint32_t got = 0;
        if (!ReadConsoleInputW(h, recs, cap, &got) || got == 0) break;
        for (uint32_t i = 0; i < got; i++) {
            const uint8_t* rec = recs + i * 20;
            uint16_t et = 0;
            memcpy(&et, rec, 2);
            if (et == 0x0004) { rt_con_resized = true; continue; }
            if (et != 0x0001) continue;
            int32_t down = 0;
            uint16_t rep = 0, vk = 0, uc = 0;
            uint32_t cks = 0;
            memcpy(&down, rec + 4, 4);
            if (!down) continue;
            memcpy(&rep, rec + 8, 2);
            memcpy(&vk, rec + 10, 2);
            memcpy(&uc, rec + 14, 2);
            memcpy(&cks, rec + 16, 4);
            int nrep = rep == 0 ? 1 : (rep > 16 ? 16 : (int)rep);
            for (int r = 0; r < nrep && rt_con_free() >= 16; r++) {
                if (uc != 0) {
                    if (uc >= 0xD800 && uc <= 0xDBFF) { rt_con_hi = uc; continue; }
                    uint32_t cp = uc;
                    if (uc >= 0xDC00 && uc <= 0xDFFF && rt_con_hi) {
                        cp = 0x10000u + (((uint32_t)(rt_con_hi - 0xD800u) << 10) | (uint32_t)(uc - 0xDC00u));
                    }
                    rt_con_hi = 0;
                    rt_con_push_cp(cp);
                } else {
                    rt_con_hi = 0;
                    rt_con_vk(vk, cks);
                }
            }
        }
    }
}
static size_t rt_con_take(void* dst, size_t n) {
    uint8_t* out = (uint8_t*)dst;
    size_t k = 0;
    while (k < n && rt_con_head != rt_con_tail) {
        out[k++] = rt_con_buf[rt_con_head];
        rt_con_head = (rt_con_head + 1) & (RT_CON_CAP - 1);
    }
    return k;
}

int64_t lxl_read(int64_t fd, void* b, int64_t n) {
    void* h = fd == 0 ? GetStdHandle(STD_INPUT_HANDLE) : rt_fdh(fd);   /* 0: standard input */
    if (!h || h == INVALID_HANDLE) { rt_errno = 9; return -9; }
    if (fd == 0 && n > 0) {
        uint32_t cm = 0;
        if (GetConsoleMode(h, &cm)) {
            for (;;) {
                rt_con_pump(h);
                if (rt_con_avail() > 0) return (int64_t)rt_con_take(b, (size_t)n);
                WaitForSingleObject(h, 50);
            }
        }
    }
    uint32_t got = 0;
    if (!ReadFile(h, b, (uint32_t)(n > 0x40000000 ? 0x40000000 : n), &got, 0)) {
        uint32_t e = GetLastError();
        if (e == 109) return 0;                            /* ERROR_BROKEN_PIPE: end of stream */
        rt_errno = rt_errno_of(e); return -(int64_t)rt_errno;
    }
    return (int64_t)got;
}
int64_t lxllib_write(int64_t fd, const void* buf, int64_t n) {
    if (fd == 1 || fd == 2) {
        rt_flush();
        rt_cflush();
        void* h = GetStdHandle(fd == 1 ? STD_OUTPUT_HANDLE : STD_ERROR_HANDLE);
        uint32_t w = 0;
        if (!h || h == INVALID_HANDLE || !WriteFile(h, buf, (uint32_t)n, &w, 0)) { rt_errno = 5; return -5; }
        return (int64_t)w;
    }
    void* h = rt_fdh(fd);
    if (!h && fd >= 0 && fd < RT_MAXFD && (rt_fds[fd].kind == 4 || rt_fds[fd].kind == 3)) h = rt_fds[fd].h;
    if (!h) { rt_errno = 9; return -9; }
    uint32_t w = 0;
    if (!WriteFile(h, buf, (uint32_t)n, &w, 0)) { rt_errno = rt_errno_of(GetLastError()); return -(int64_t)rt_errno; }
    return (int64_t)w;
}
int64_t lxl_seek(int64_t fd, int64_t off, int64_t whence) {
    if (fd >= 0 && fd <= 2) { rt_errno = 29; return -29; }   /* ESPIPE: a console or a pipe */
    void* h = rt_fdh(fd);
    if (!h) { rt_errno = 9; return -9; }
    int64_t pos = 0;
    if (!SetFilePointerEx(h, off, &pos, (uint32_t)whence)) { rt_errno = rt_errno_of(GetLastError()); return -(int64_t)rt_errno; }
    return pos;
}
int close(int fd) {
    if (fd < 0 || fd >= RT_MAXFD) { rt_errno = 9; return -1; }
    rt_fd_lock();
    void* h = rt_fds[fd].h;
    int kind = rt_fds[fd].kind;
    void* extra = rt_fds[fd].extra;
    if (!h) { rt_fd_unlock(); rt_errno = 9; return -1; }
    rt_fds[fd].h = 0;
    rt_fds[fd].kind = 0;
    rt_fds[fd].extra = 0;
    rt_fds[fd].rdt = rt_fds[fd].wrt = 0;
    rt_fd_unlock();
    if (kind == RT_FD_DIR) { FindClose(h); win_hfree(extra); }
    else CloseHandle(h);
    return 0;
}
int64_t pread(int fd, void* b, int64_t n, int64_t off) {
    void* h = rt_fdh(fd);
    if (!h) { rt_errno = 9; return -9; }
    uint32_t got = 0;
    uint64_t ov[4] = {0, 0, (uint64_t)off, 0};   /* OVERLAPPED: the offset is its third word */
    if (!ReadFile(h, b, (uint32_t)n, &got, ov)) {
        uint32_t e = GetLastError();
        if (e == 38) return 0;                             /* ERROR_HANDLE_EOF: past the end */
        rt_errno = rt_errno_of(e);
        return -(int64_t)rt_errno;
    }
    return (int64_t)got;
}
int64_t pwrite(int fd, const void* b, int64_t n, int64_t off) {
    void* h = rt_fdh(fd);
    if (!h) { rt_errno = 9; return -9; }
    uint32_t w = 0;
    uint64_t ov[4] = {0, 0, (uint64_t)off, 0};   /* OVERLAPPED: the offset is its third word */
    if (!WriteFile(h, b, (uint32_t)n, &w, ov)) { rt_errno = rt_errno_of(GetLastError()); return -(int64_t)rt_errno; }
    return (int64_t)w;
}
int fsync(int fd) {
    void* h = rt_fdh(fd);
    if (!h) { rt_errno = 9; return -1; }
    if (!FlushFileBuffers(h)) { rt_errno = rt_errno_of(GetLastError()); return -1; }
    return 0;
}
int fdatasync(int fd) { return fsync(fd); }
int posix_fallocate(int fd, int64_t off, int64_t n) {
    void* h = rt_fdh(fd);
    if (!h) { rt_errno = 9; return 9; }
    if (!SetFilePointerEx(h, off + n, 0, 0) || !SetEndOfFile(h)) { rt_errno = rt_errno_of(GetLastError()); return rt_errno; }
    return 0;
}
DLLIMP int WINAPI GetFileInformationByHandle(void* h, void* info);
/* stat (follow != 0) or the entry itself: out[0..11] are size, mode, mtime, mtime_ns, nlink, uid,
   gid, ino, dev, atime, ctime, blocks (lxl_stat_field's order); 0 or -errno */
int64_t lxllib_stat_into(const char* path, int64_t follow, int64_t* out) {
    uint16_t* wp = rt_wpath(path);
    if (!wp) return -22;
    uint32_t attr = GetFileAttributesW(wp);
    if (attr == 0xFFFFFFFFu) { win_hfree(wp); return -(int64_t)(rt_errno_of(GetLastError())); }
    uint8_t data[36];
    if (!GetFileAttributesExW(wp, 0, data)) { win_hfree(wp); return -(int64_t)rt_errno_of(GetLastError()); }
    win_hfree(wp);
    (void)attr;
    uint32_t a = *(uint32_t*)data;
    uint64_t ct = *(uint64_t*)(data + 4), at = *(uint64_t*)(data + 12), wt = *(uint64_t*)(data + 20);
    uint64_t size = ((uint64_t)*(uint32_t*)(data + 28) << 32) | *(uint32_t*)(data + 32);
    int dir = (a & 0x10) != 0;
    int lnk = 0;
    if ((a & 0x400) && !follow) {                       /* a reparse point: a link only if tagged so */
        uint16_t* wq = rt_wpath(path);
        if (wq) {
            void* h = CreateFileW(wq, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, 0,
                                  OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, 0);
            win_hfree(wq);
            if (h != INVALID_HANDLE) {
                uint8_t ti[8];
                if (GetFileInformationByHandleEx(h, 9, ti, sizeof ti)) lnk = *(uint32_t*)(ti + 4) == IO_REPARSE_TAG_SYMLINK;
                CloseHandle(h);
            }
        }
    }
    int64_t ms, mns, as, ans, cs, cns;
    rt_ftime2(wt, &ms, &mns);
    rt_ftime2(at, &as, &ans);
    rt_ftime2(ct, &cs, &cns);
    out[0] = (int64_t)size;
    out[1] = lnk ? 0120000 | 0777 : dir ? 0040000 | 0755 : 0100000 | 0644;
    out[2] = ms; out[3] = mns;
    out[4] = 1;
    out[5] = 0; out[6] = 0;
    out[7] = 0;
    out[8] = 0;
    /* the volume and the file's index on it, which is what dev and ino are: fs.walk tells a
       directory it has been in by them */
    uint16_t* wi = rt_wpath(path);
    if (wi) {
        void* h = CreateFileW(wi, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, 0, OPEN_EXISTING,
                              FILE_FLAG_BACKUP_SEMANTICS | (follow ? 0 : FILE_FLAG_OPEN_REPARSE_POINT), 0);
        win_hfree(wi);
        if (h != INVALID_HANDLE) {
            uint32_t fi[13];                                /* BY_HANDLE_FILE_INFORMATION */
            if (GetFileInformationByHandle(h, fi)) {
                out[4] = fi[10];
                out[7] = (int64_t)(((uint64_t)fi[11] << 32) | fi[12]);
                out[8] = fi[7];
            }
            CloseHandle(h);
        }
    }
    out[9] = as;
    out[10] = cs;
    out[11] = (int64_t)((size + 511) / 512);
    return 0;
}
/* A symbolic link on Windows is a reparse point: FSCTL_GET_REPARSE_POINT reads its data, whose
   substitute name carries the "\??\" prefix that names the volume. */
DLLIMP int WINAPI DeviceIoControl(void* h, uint32_t code, void* in, uint32_t inb, void* out, uint32_t outb,
                                  uint32_t* got, void* ov);
int64_t lxllib_readlink_into(const char* path, void* buf, int64_t n) {
    uint16_t* wp = rt_wpath(path);
    if (!wp) return -22;
    void* h = CreateFileW(wp, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, 0, OPEN_EXISTING,
                          FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, 0);
    win_hfree(wp);
    if (h == INVALID_HANDLE) return -(int64_t)rt_errno_of(GetLastError());
    uint8_t rb[16 * 1024];
    uint32_t got = 0;
    int64_t r = -22;
    if (DeviceIoControl(h, 0x900A8u, 0, 0, rb, sizeof rb, &got, 0) && got >= 24) {
        uint32_t tag = *(uint32_t*)rb;
        if (tag == 0xA000000Cu || tag == 0xA0000003u) {
            const uint16_t* base = (const uint16_t*)(rb + 20);      /* REPARSE_DATA_BUFFER.PathBuffer */
            /* the print name is the target as the program gave it, which is what readlink means
               here; the substitute name is the volume's own form ("\\??\Z:\tmp\...") */
            uint32_t off = *(uint16_t*)(rb + 12), blen = *(uint16_t*)(rb + 14);
            if (blen == 0) { off = *(uint16_t*)(rb + 8); blen = *(uint16_t*)(rb + 10); }
            const uint16_t* nm = (const uint16_t*)((const char*)base + off);
            int nchars = (int)(blen / 2);
            if (nchars >= 4 && nm[0] == '\\' && nm[1] == '?' && nm[2] == '?' && nm[3] == '\\') {
                nm += 4; nchars -= 4;
            }
            int len = 0;
            char* u = w_to_utf8(nm, nchars, &len);
            if (u) {
                int64_t k = len < n ? len : n;
                memcpy(buf, u, (size_t)k);
                win_hfree(u);
                r = k;
            }
        }
    }
    CloseHandle(h);
    return r;
}
int64_t lxllib_readlink(const char* path) { (void)path; return -22; }
char* lxllib_readlink_text(void) { static char e[1]; return e; }
/* whether a link at `link` to `target` must be a directory's: a relative target is relative to the
   link's directory. A target that is not there yet gets a file's link. */
static int rt_link_to_dir(const char* target, const char* link) {
    size_t tn = strlen(target), dn = strlen(link);
    int absolute = target[0] == '/' || target[0] == '\\' || (target[0] && target[1] == ':');
    while (dn > 0 && link[dn - 1] != '/' && link[dn - 1] != '\\') dn--;
    if (absolute) dn = 0;
    char* full = win_halloc(dn + tn + 1);
    if (!full) return 0;
    memcpy(full, link, dn);
    memcpy(full + dn, target, tn + 1);
    uint16_t* w = rt_wpath(full);
    win_hfree(full);
    if (!w) return 0;
    uint32_t attr = GetFileAttributesW(w);
    win_hfree(w);
    return attr != 0xFFFFFFFFu && (attr & 0x10) != 0;
}
/* op: 0 mkdir a (mode), 1 rmdir a, 2 unlink a, 3 rename a to b, 4 symlink, 5 chmod */
int64_t lxllib_path_op(int64_t op, const char* a, const char* b, int64_t mode) {
    (void)mode;
    uint16_t* wa = rt_wpath(a);
    if (!wa) return -22;
    int64_t r = 0;
    if (op == 0) { if (!CreateDirectoryW(wa, 0)) r = -(int64_t)rt_errno_of(GetLastError()); }
    else if (op == 1) { if (!RemoveDirectoryW(wa)) r = -(int64_t)rt_errno_of(GetLastError()); }
    else if (op == 2) {                                     /* unlink: a directory's link goes as a directory */
        uint32_t attr = GetFileAttributesW(wa);
        int dirLink = attr != 0xFFFFFFFFu && (attr & 0x410) == 0x410;
        if (!(dirLink ? RemoveDirectoryW(wa) : DeleteFileW(wa))) r = -(int64_t)rt_errno_of(GetLastError());
    }
    else if (op == 3) {
        uint16_t* wb = rt_wpath(b);
        if (!wb) r = -22;
        else { if (!MoveFileExW(wa, wb, 1)) r = -(int64_t)rt_errno_of(GetLastError()); win_hfree(wb); }
    } else if (op == 4) {
        uint16_t* wb = rt_wpath(b);                         /* b is the link, a its target */
        if (!wb) r = -22;
        else {
            /* 0x2: SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE, without which only an
               administrator may make one; a directory's link takes SYMBOLIC_LINK_FLAG_DIRECTORY */
            if (!CreateSymbolicLinkW(wb, wa, rt_link_to_dir(a, b) ? 0x3u : 0x2u))
                r = -(int64_t)rt_errno_of(GetLastError());
            win_hfree(wb);
        }
    } else if (op == 5) {
        r = 0;                                              /* the mode is not a Windows notion */
    } else {
        r = -22;
    }
    win_hfree(wa);
    return r;
}
/* a directory search as getdents64 hands it over: { u64 ino; i64 off; u16 reclen; u8 type; name } */
int64_t lxllib_dir_open(const char* path) {
    size_t n = strlen(path);
    char* pat = win_halloc(n + 3);
    if (!pat) return -12;
    memcpy(pat, path, n);
    if (n == 0 || (path[n - 1] != '\\' && path[n - 1] != '/')) { pat[n] = '\\'; n++; }
    pat[n] = '*'; pat[n + 1] = 0;
    uint16_t* wp = rt_wpath(pat);
    win_hfree(pat);
    if (!wp) return -22;
    uint8_t* data = win_halloc(620);                        /* a WIN32_FIND_DATAW */
    if (!data) { win_hfree(wp); return -24; }
    void* h = FindFirstFileW(wp, data);
    win_hfree(wp);
    if (h == INVALID_HANDLE) { win_hfree(data); return -(int64_t)rt_errno_of(GetLastError()); }
    int fd = rt_fd_new(h, RT_FD_DIR);
    if (fd < 0) { FindClose(h); win_hfree(data); return -24; }
    rt_fds[fd].extra = data;
    rt_fds[fd].wrt = (void*)1;                          /* the first row is already read */
    return fd;
}
int64_t lxllib_dir_read(int64_t fdn, void* buf, int64_t n) {
    if (fdn < 0 || fdn >= RT_MAXFD || !rt_fds[fdn].h || rt_fds[fdn].kind != RT_FD_DIR) return -9;
    rt_fdobj* o = &rt_fds[fdn];
    uint8_t* d = o->extra;
    if (!d) return -9;
    char* out = buf;
    int64_t at = 0;
    for (;;) {
        if (at + 300 > n) break;                            /* a name is at most 255 bytes */
        if (o->wrt) o->wrt = 0;                         /* the first row: FindFirstFileW filled d */
        else if (!FindNextFileW(o->h, d)) return at;    /* and no more rows */
        uint32_t attr = *(uint32_t*)d;
        uint64_t size = ((uint64_t)*(uint32_t*)(d + 28) << 32) | *(uint32_t*)(d + 32);
        const uint16_t* wn = (const uint16_t*)(d + 44);
        int len = 0;
        char* nm = w_to_utf8(wn, -1, &len);
        if (!nm) return at;
        int64_t reclen = (19 + len + 1 + 7) & ~(int64_t)7;
        *(uint64_t*)(out + at) = (uint64_t)(uintptr_t)d;               /* ino: the search's data */
        *(int64_t*)(out + at + 8) = 0;
        *(uint16_t*)(out + at + 16) = (uint16_t)reclen;
        /* a symbolic link is one even when it is a directory's (the reparse tag is in dwReserved0) */
        int lnk = (attr & 0x400) && *(uint32_t*)(d + 36) == IO_REPARSE_TAG_SYMLINK;
        out[at + 18] = (char)(lnk ? 10 : (attr & 0x10) ? 4 : (attr & 0x400) ? 10 : 8);
        memcpy(out + at + 19, nm, (size_t)len);
        out[at + 19 + len] = 0;
        win_hfree(nm);
        (void)size;
        at += reclen;
    }
    return at;
}
int64_t lxllib_isatty(int64_t fd) {
    void* h = fd == 0 ? GetStdHandle(STD_INPUT_HANDLE) : fd == 1 ? GetStdHandle(STD_OUTPUT_HANDLE) :
               fd == 2 ? GetStdHandle(STD_ERROR_HANDLE) : rt_fdh(fd);
    uint32_t m = 0;
    return h && h != INVALID_HANDLE && GetConsoleMode(h, &m) ? 1 : 0;
}
int64_t lxllib_term_cols(int64_t fd) {
    void* h = fd == 2 ? GetStdHandle(STD_ERROR_HANDLE) : fd == 0 ? GetStdHandle(STD_INPUT_HANDLE) : GetStdHandle(STD_OUTPUT_HANDLE);
    uint8_t info[22];
    if (!h || h == INVALID_HANDLE || !GetConsoleScreenBufferInfo(h, info)) return 0;
    int cols = *(uint16_t*)(info + 14);                     /* srWindow.Right - Left + 1 */
    int left = *(uint16_t*)(info + 10);
    return cols > left ? cols - left + 1 : 0;
}
int64_t lxllib_file_op(int64_t op, int64_t fd, void* buf, int64_t n, int64_t off, void* w) {
    (void)op; (void)fd; (void)buf; (void)n; (void)off; (void)w;
    return -1099511627776LL;        /* lib/fs.lxl's NORING: no ring here, make the call */
}

/* the clock of lib/std (clock.monotonic and clock.realtime, nanoseconds) */
int64_t lxl_clock_ns(int64_t which) {
    if (which) return rt_mono();                  /* monotonic: the performance counter */
    uint64_t ft = 0;
    GetSystemTimeAsFileTime(&ft);
    return (int64_t)(ft - 116444736000000000ULL) * 100;
}
int64_t lxllib_clock_coarse_sec(void) { return lxl_clock_ns(0) / 1000000000; }

/* ------------------------------------------------------------ sockets (lib/net.lxl)
   Winsock with non-blocking sockets, as Linux's are: a task that would have waited parks
   (rt_park_until) and the event loop's select wakes it, so one program serves many
   connections. Results are counts or descriptors, or -errno, as rt.h says. */

#define WS2 __declspec(dllimport)
#define SOCKET uintptr_t
#define WSA_SOCKET_ERROR (-1)
WS2 int WINAPI WSAStartup(uint32_t wVersionRequested, void* lpWSAData);
WS2 int WINAPI WSACleanup(void);
WS2 int WINAPI WSAGetLastError(void);
WS2 SOCKET WINAPI rt_wsa_socket(int af, int type, int protocol) __asm__("socket");
WS2 int WINAPI rt_wsa_connect(SOCKET s, const void* name, int namelen) __asm__("connect");
WS2 int WINAPI rt_wsa_bind(SOCKET s, const void* name, int namelen) __asm__("bind");
WS2 int WINAPI listen(SOCKET s, int backlog);
WS2 SOCKET WINAPI accept(SOCKET s, void* addr, int* addrlen);
WS2 int WINAPI rt_wsa_send(SOCKET s, const char* buf, int len, int flags) __asm__("send");
WS2 int WINAPI recv(SOCKET s, char* buf, int len, int flags);
WS2 int WINAPI shutdown(SOCKET s, int how);
WS2 int WINAPI closesocket(SOCKET s);
WS2 int WINAPI rt_wsa_setsockopt(SOCKET s, int level, int optname, const char* optval, int optlen) __asm__("setsockopt");
WS2 int WINAPI rt_wsa_getsockopt(SOCKET s, int level, int optname, char* optval, int* optlen) __asm__("getsockopt");
WS2 int WINAPI rt_wsa_getsockname(SOCKET s, void* name, int* namelen) __asm__("getsockname");
WS2 int WINAPI getpeername(SOCKET s, void* name, int* namelen);
WS2 int WINAPI ioctlsocket(SOCKET s, int32_t cmd, uint32_t* argp);
WS2 int WINAPI select(int nfds, void* rd, void* wr, void* ex, const void* timeout);

#define RT_FD_SOCK 3
#define AF_INET_W 2
#define AF_INET6_W 23
#define SOCK_STREAM_W 1
#define SOL_SOCKET_W 0xffff
#define SO_REUSEADDR_W 0x0004
#define SO_ERROR_W 0x1007
#define SO_KEEPALIVE_W 0x0008
#define IPPROTO_TCP_W 6
#define TCP_NODELAY_W 1
#define SD_RECEIVE 0
#define SD_SEND 1
#define SD_BOTH 2

static int rt_wsa_started;
static int rt_net_init(void) {
    if (rt_wsa_started) return 0;
    uint8_t data[408];
    if (WSAStartup(0x0202, data) != 0) return -22;
    rt_wsa_started = 1;
    return 0;
}
/* Winsock's errors as errno's */
static int rt_wsa(int e) {
    switch (e) {
    case 0: return 0;
    case 10004: return 4;        /* WSAEINTR */
    case 10013: return 13;       /* WSAEACCES */
    case 10014: return 14;       /* WSAEFAULT */
    case 10022: return 22;       /* WSAEINVAL */
    case 10024: return 24;       /* WSAEMFILE */
    case 10035: return 11;       /* WSAEWOULDBLOCK: EAGAIN */
    case 10036: return 115;      /* WSAEINPROGRESS */
    case 10038: return 88;       /* WSAENOTSOCK */
    case 10040: return 90;       /* WSAEMSGSIZE */
    case 10042: return 92;       /* WSAENOPROTOOPT */
    case 10045: return 95;       /* WSAEOPNOTSUPP */
    case 10047: return 97;       /* WSAEAFNOSUPPORT */
    case 10048: return 98;       /* WSAEADDRINUSE */
    case 10049: return 99;       /* WSAEADDRNOTAVAIL */
    case 10050: return 100;      /* WSAENETDOWN */
    case 10051: return 101;      /* WSAENETUNREACH */
    case 10052: return 102;      /* WSAENETRESET */
    case 10053: return 103;      /* WSAECONNABORTED */
    case 10054: return 104;      /* WSAECONNRESET */
    case 10055: return 105;      /* WSAENOBUFS */
    case 10057: return 107;      /* WSAENOTCONN */
    case 10058: return 108;      /* WSAESHUTDOWN */
    case 10060: return 110;      /* WSAETIMEDOUT */
    case 10061: return 111;      /* WSAECONNREFUSED */
    case 10064: return 112;      /* WSAEHOSTDOWN */
    case 10065: return 113;      /* WSAEHOSTUNREACH */
    case 10101: return 104;      /* WSAEDISCON */
    default: return 5;           /* EIO */
    }
}
static SOCKET rt_net_h(int64_t fd) {
    if (fd < 0 || fd >= RT_MAXFD || rt_fds[fd].kind != RT_FD_SOCK) return 0;
    return (SOCKET)rt_fds[fd].h;
}
static int64_t rt_net_adopt(SOCKET s) {
    if (s == (SOCKET)WSA_SOCKET_ERROR) { rt_errno = rt_wsa(WSAGetLastError()); return -(int64_t)rt_errno; }
    uint32_t one = 1;
    ioctlsocket(s, (int32_t)0x8004667E, &one);           /* FIONBIO: no call blocks the program */
    int fd = rt_fd_new((void*)s, RT_FD_SOCK);
    if (fd < 0) { closesocket(s); return -24; }
    return fd;
}

/* ---- the tasks parked on sockets, and the select that wakes them */

typedef struct { uint32_t count; SOCKET fds[256]; } rt_fdset;
typedef struct { int32_t sec, usec; } rt_timeval;
#define RT_FDSET_MAX 256

/* what a look at the socket says, without taking anything from it: 1 the peer's stream ended,
   2 reset or failed, 0 neither; 4 when data waits, behind which an end cannot be seen */
static int rt_sock_peek(SOCKET s) {
    char c;
    int r = recv(s, &c, 1, 0x2);                             /* MSG_PEEK */
    if (r > 0) return 4;
    if (r == 0) return 1;
    int e = WSAGetLastError();
    return e == 10035 ? 0 : 2;
}
static int rt_sock_busy(void) {
    for (int i = 0; i < rt_fd_high; i++)
        if (rt_fds[i].h && rt_fds[i].kind == RT_FD_SOCK && (rt_fds[i].rdt || rt_fds[i].wrt || RT_HUP(i))) return 1;
    return 0;
}
static int64_t rt_sock_wait(int64_t fd, int dir, int64_t at, bool cancellable, const char* w) {
    if (fd < 0 || fd >= RT_MAXFD || rt_fds[fd].kind != RT_FD_SOCK) return -9;
    if (dir) {
        /* a connect that failed leaves the error waiting for getsockopt; select does not always
           report such a socket (Wine reports it in the exception set only), so look first */
        int v = 0, n = sizeof v;
        if (rt_wsa_getsockopt((SOCKET)rt_fds[fd].h, SOL_SOCKET_W, SO_ERROR_W, (char*)&v, &n) == 0 && v != 0) return 0;
    }
    void** slot = dir ? &rt_fds[fd].wrt : &rt_fds[fd].rdt;
    *slot = rt_cur;
    int r = rt_park_until(cancellable, at, w);
    *slot = 0;
    return r;                                            /* 0 ready, 1 cancelled, 3 deadline */
}
/* select over the sockets tasks wait on; 1 when one was woken, 0 on the timeout */
static int rt_sock_poll(int64_t wait_ns) {
    rt_fdset rd, wr, ex;
    memset(&rd, 0, sizeof rd);
    memset(&wr, 0, sizeof wr);
    memset(&ex, 0, sizeof ex);
    int n = 0, hung = 0, blind = 0;
    for (int i = 0; i < rt_fd_high; i++) {
        if (!rt_fds[i].h || rt_fds[i].kind != RT_FD_SOCK) continue;
        int want = 0, watch = 0;
        if (RT_HUP(i)) {                                     /* armed by hangup() */
            int seen = rt_sock_peek((SOCKET)rt_fds[i].h);
            rt_fds[i].gone |= (uint8_t)(seen & 3);
            if (seen & rt_fds[i].hupmode) {
                rt_task* t = rt_hups[i];
                rt_hups[i] = 0;
                rt_cancel(t);
                hung = 1;
            } else if (seen == 0) watch = 1;                /* quiet: select says when it is not */
            else blind++;
        }
        if ((rt_fds[i].rdt || watch) && rd.count < RT_FDSET_MAX) { rd.fds[rd.count++] = (SOCKET)rt_fds[i].h; want = 1; }
        if (rt_fds[i].wrt && wr.count < RT_FDSET_MAX) { wr.fds[wr.count++] = (SOCKET)rt_fds[i].h; want = 1; }
        /* a socket whose connect failed is reported here by Wine, and by Windows too when the
           failure is other than a refusal */
        if (want && ex.count < RT_FDSET_MAX) ex.fds[ex.count++] = (SOCKET)rt_fds[i].h;
        if (want) n++;
    }
    if (hung) return 1;
    if (n == 0) {                                            /* only sockets nothing can be seen on */
        if (blind) Sleep(wait_ns >= 0 && wait_ns < 10000000 ? (uint32_t)(wait_ns / 1000000) : 10);
        return 0;
    }
    rt_timeval tv;
    int64_t us = wait_ns < 0 ? -1 : (wait_ns + 999) / 1000;
    if (us > 1000000) us = 1000000;                      /* at most a second a call: timers stay fresh */
    if (us >= 0) { tv.sec = us / 1000000; tv.usec = us % 1000000; }
    int r = select(0, &rd, &wr, &ex, us < 0 ? 0 : &tv);
    if (r <= 0) return 0;
    int woke = 0;
    for (int i = 0; i < (int)ex.count; i++) {         /* a failure: wake whoever waits on either side */
        for (int k = 0; k < rt_fd_high; k++) {
            if (rt_fds[k].kind == RT_FD_SOCK && rt_fds[k].h == (void*)ex.fds[i] &&
                (rt_fds[k].rdt || rt_fds[k].wrt)) {
                if (rt_fds[k].wrt) rt_wake((rt_task*)rt_fds[k].wrt);
                if (rt_fds[k].rdt) rt_wake((rt_task*)rt_fds[k].rdt);
                woke = 1;
                break;
            }
        }
    }
    for (int i = 0; i < (int)rd.count; i++) {
        for (int k = 0; k < rt_fd_high; k++) {
            if (rt_fds[k].kind == RT_FD_SOCK && rt_fds[k].h == (void*)rd.fds[i] && rt_fds[k].rdt) {
                rt_wake((rt_task*)rt_fds[k].rdt);
                woke = 1;
                break;
            }
        }
    }
    for (int i = 0; i < (int)wr.count; i++) {
        for (int k = 0; k < rt_fd_high; k++) {
            if (rt_fds[k].kind == RT_FD_SOCK && rt_fds[k].h == (void*)wr.fds[i] && rt_fds[k].wrt) {
                rt_wake((rt_task*)rt_fds[k].wrt);
                woke = 1;
                break;
            }
        }
    }
    return woke;
}
/* struct sockaddr_in or sockaddr_in6 in ss; its length (as rt.c's rt_net_sa) */
static int rt_net_sa(int64_t fam, const uint8_t* a, int64_t port, unsigned char* ss) {
    memset(ss, 0, 28);
    ss[0] = (unsigned char)(fam == 6 ? AF_INET6_W : AF_INET_W);
    ss[1] = 0;
    ss[2] = (unsigned char)(port >> 8);
    ss[3] = (unsigned char)port;
    if (fam == 6) { memcpy(ss + 8, a, 16); return 28; }
    memcpy(ss + 4, a, 4);
    return 16;
}
int64_t lxllib_net_listen(int64_t fam, const uint8_t* a, int64_t port, int64_t backlog, int64_t reuseport) {
    int e = rt_net_init();
    if (e < 0) return e;
    unsigned char ss[28];
    int n = rt_net_sa(fam, a, port, ss);
    SOCKET s = rt_wsa_socket((int)ss[0], SOCK_STREAM_W, 0);
    if (s == (SOCKET)WSA_SOCKET_ERROR) { rt_errno = rt_wsa(WSAGetLastError()); return -(int64_t)rt_errno; }
    int one = 1;
    rt_wsa_setsockopt(s, SOL_SOCKET_W, SO_REUSEADDR_W, (const char*)&one, sizeof one);
    (void)reuseport;
    if (rt_wsa_bind(s, ss, n) != 0 || listen(s, (int)backlog) != 0) {
        int raw = WSAGetLastError();
        /* a second bind of the same address is WSAEACCES here, which would read as EACCES;
           the program asked to listen twice, and POSIX says EADDRINUSE */
        int err = (raw == 10013 || raw == 10048) ? 98 : rt_wsa(raw);
        closesocket(s);
        return -(int64_t)err;
    }
    return rt_net_adopt(s);
}
int64_t lxllib_net_connect(int64_t fam, const uint8_t* a, int64_t port, int64_t* pending) {
    int e = rt_net_init();
    if (e < 0) return e;
    unsigned char ss[28];
    int n = rt_net_sa(fam, a, port, ss);
    SOCKET s = rt_wsa_socket((int)ss[0], SOCK_STREAM_W, 0);
    if (s == (SOCKET)WSA_SOCKET_ERROR) { rt_errno = rt_wsa(WSAGetLastError()); return -(int64_t)rt_errno; }
    *pending = 0;
    uint32_t one = 1;
    ioctlsocket(s, (int32_t)0x8004667E, &one);           /* FIONBIO: the connect does not block */
    if (rt_wsa_connect(s, ss, n) != 0) {
        int e = WSAGetLastError();
        if (e == 10035 || e == 10036) {
            *pending = 1;                                /* in progress: wait for writable */
        } else {
            closesocket(s);
            return -(int64_t)rt_wsa(e);
        }
    }
    int64_t fd = rt_net_adopt(s);
    if (fd >= 0 && *pending) rt_fds[fd].extra = (void*)1;
    return fd;
}
int64_t lxllib_net_accept(int64_t fd) {
    SOCKET s = rt_net_h(fd);
    if (!s) return -9;
    SOCKET c = accept(s, 0, 0);
    if (c == (SOCKET)WSA_SOCKET_ERROR) {
        int e = WSAGetLastError();
        if (e == 10035) return -11;                      /* EAGAIN: none waiting */
        rt_errno = rt_wsa(e);
        return -(int64_t)rt_errno;
    }
    return rt_net_adopt(c);
}
int64_t lxllib_net_read(int64_t fd, void* b, int64_t n) {
    if (fd >= 0 && fd < RT_MAXFD && rt_fds[fd].kind == 4) {        /* a child's pipe */
        if (n <= 0) return 0;
        uint32_t avail = 0;
        if (!PeekNamedPipe(rt_fds[fd].h, 0, 0, 0, &avail, 0)) {
            uint32_t e = GetLastError();
            if (e == 109) return 0;                        /* ERROR_BROKEN_PIPE: the child's end
                                                              is closed and everything is read */
            rt_errno = rt_errno_of(e);
            return -(int64_t)rt_errno;
        }
        if (avail == 0) return -11;                        /* EAGAIN: park and poll */
        uint32_t want = (uint32_t)(n > 0x40000000 ? 0x40000000 : n);
        if (want > avail) want = avail;
        uint32_t got = 0;
        if (!ReadFile(rt_fds[fd].h, b, want, &got, 0)) {
            uint32_t e = GetLastError();
            if (e == 109) return 0;
            rt_errno = rt_errno_of(e);
            return -(int64_t)rt_errno;
        }
        return (int64_t)got;
    }
    /* as on Linux, neither of these waits: the callers in lib/net.lxl take EAGAIN and wait with
       their own limit, and readNow and writeNow must not wait at all */
    SOCKET s = rt_net_h(fd);
    if (!s) return -9;
    int r = recv(s, b, (int)(n > 0x40000000 ? 0x40000000 : n), 0);
    if (r != WSA_SOCKET_ERROR) return r;
    int e = WSAGetLastError();
    if (e == 10035) return -11;                            /* would block */
    rt_errno = rt_wsa(e);
    return -(int64_t)rt_errno;
}
int64_t lxllib_net_write(int64_t fd, const void* b, int64_t n) {
    SOCKET s = rt_net_h(fd);
    if (!s) return -9;
    int64_t off = 0;
    while (off < n) {
        int r = rt_wsa_send(s, (const char*)b + off, (int)(n - off > 0x40000000 ? 0x40000000 : n - off), 0);
        if (r == WSA_SOCKET_ERROR) {
            int e = WSAGetLastError();
            if (e == 10035) return off > 0 ? off : -11;  /* full */
            rt_errno = rt_wsa(e);
            return -(int64_t)rt_errno;
        }
        if (r == 0) break;
        off += r;
    }
    return off;
}
int64_t lxllib_net_addr(int64_t fd, int64_t peer, uint8_t* out) {
    SOCKET s = rt_net_h(fd);
    if (!s) return -9;
    if (peer && rt_fds[fd].extra) return -107;           /* ENOTCONN: async connect still pending */
    unsigned char ss[128];
    int n = sizeof ss;
    int r = peer ? getpeername(s, ss, &n) : rt_wsa_getsockname(s, ss, &n);
    if (r != 0) { rt_errno = rt_wsa(WSAGetLastError()); return -(int64_t)rt_errno; }
    memset(out, 0, 19);
    int fam = *(uint16_t*)ss;
    out[1] = ss[2];
    out[2] = ss[3];
    if (fam == AF_INET6_W) { out[0] = 6; memcpy(out + 3, ss + 8, 16); }
    else { out[0] = 4; memcpy(out + 3, ss + 4, 4); }
    return 0;
}
int64_t lxllib_net_nodelay(int64_t fd, int64_t on) {
    SOCKET s = rt_net_h(fd);
    if (!s) return -9;
    int v = on != 0;
    if (rt_wsa_setsockopt(s, IPPROTO_TCP_W, TCP_NODELAY_W, (const char*)&v, sizeof v) != 0) return -(int64_t)rt_wsa(WSAGetLastError());
    return 0;
}
int64_t lxllib_net_soerror(int64_t fd) {
    SOCKET s = rt_net_h(fd);
    if (!s) return 9;
    int v = 0, n = sizeof v;
    if (rt_wsa_getsockopt(s, SOL_SOCKET_W, SO_ERROR_W, (char*)&v, &n) != 0) return rt_wsa(WSAGetLastError());
    if (v != 0) return rt_wsa(v);
    if (rt_fds[fd].extra) {
        rt_fdset wr, ex;
        memset(&wr, 0, sizeof wr);
        memset(&ex, 0, sizeof ex);
        wr.count = 1; wr.fds[0] = s;
        ex.count = 1; ex.fds[0] = s;
        rt_timeval tv = {0, 0};
        int r = select(0, 0, &wr, &ex, &tv);
        if (r > 0 && ex.count > 0) {
            v = 0; n = sizeof v;
            if (rt_wsa_getsockopt(s, SOL_SOCKET_W, SO_ERROR_W, (char*)&v, &n) == 0 && v != 0) return rt_wsa(v);
            return 111;
        }
        if (r > 0 && wr.count > 0) rt_fds[fd].extra = 0;
    }
    return 0;
}
int64_t lxllib_net_keepalive(int64_t fd, int64_t on, int64_t idle, int64_t intvl, int64_t cnt) {
    (void)idle; (void)intvl; (void)cnt;
    SOCKET s = rt_net_h(fd);
    if (!s) return -9;
    int v = on != 0;
    if (rt_wsa_setsockopt(s, SOL_SOCKET_W, SO_KEEPALIVE_W, (const char*)&v, sizeof v) != 0) return -(int64_t)rt_wsa(WSAGetLastError());
    return 0;
}
int64_t lxllib_net_shutdown(int64_t fd, int64_t how) {
    SOCKET s = rt_net_h(fd);
    if (!s) return -9;
    if (shutdown(s, how == 0 ? SD_RECEIVE : how == 1 ? SD_SEND : SD_BOTH) != 0) return -(int64_t)rt_wsa(WSAGetLastError());
    return 0;
}
static int64_t rt_pipe_wait(int64_t fd, int64_t dir, int64_t at, bool cancellable, const char* w) {
    if (cancellable && rt_cur->cancelled) return 1;
    if (at != RT_NEVER && rt_mono() >= at) return 3;
    if (dir != 0) return 0;
    for (;;) {
        uint32_t avail = 0;
        if (!PeekNamedPipe(rt_fds[fd].h, 0, 0, 0, &avail, 0) || avail > 0) return 0;
        int64_t wake = rt_after(5);
        if (at != RT_NEVER && at < wake) wake = at;
        int r = rt_park_until(cancellable, wake, w);
        if (r == 1) return 1;
        if (at != RT_NEVER && rt_mono() >= at) return 3;
    }
}
void lxllib_net_close(int64_t fd) {
    if (fd >= 0 && fd < RT_MAXFD) {
        rt_fd_lock();
        if (rt_fds[fd].kind == 4 && rt_fds[fd].h) {
            void* h = rt_fds[fd].h;
            rt_fds[fd].h = 0;
            rt_fds[fd].kind = 0;
            rt_fds[fd].rdt = rt_fds[fd].wrt = 0;
            rt_fd_unlock();
            CloseHandle(h);
            return;
        }
        rt_fd_unlock();
    }
    SOCKET s = rt_net_h(fd);
    if (!s) return;
    rt_fd_lock();
    rt_fds[fd].h = 0;
    rt_fds[fd].kind = 0;
    rt_fds[fd].rdt = rt_fds[fd].wrt = 0;
    rt_fd_unlock();
    closesocket(s);
}
/* The blocking sockets are ready when the call is made: no task parks on a socket yet. */
int64_t lxllib_net_wait(int64_t fd, int64_t dir, const char* w) {
    if (fd >= 0 && fd < RT_MAXFD && rt_fds[fd].kind == 4)
        return rt_pipe_wait(fd, dir, rt_cur->deadline, true, w);
    if (!rt_net_h(fd)) return -9;
    return rt_sock_wait(fd, dir != 0, rt_cur->deadline, true, w);
}
int64_t lxllib_net_wait_for(int64_t fd, int64_t dir, int64_t ms, bool cancellable, const char* w) {
    if (fd < 0) {                                        /* no descriptor: just the time */
        if (ms > 0) lxllib_task_sleep(ms, w);
        return cancellable && rt_cur->cancelled ? 1 : 0;
    }
    if (fd >= 0 && fd < RT_MAXFD && rt_fds[fd].kind == 4) {
        int64_t at = cancellable ? rt_cur->deadline : RT_NEVER;
        if (ms > 0) {
            int64_t t = rt_after(ms);
            if (t < at) at = t;
        }
        return rt_pipe_wait(fd, dir, at, cancellable, w);
    }
    if (!rt_net_h(fd)) return -9;
    int64_t at = cancellable ? rt_cur->deadline : RT_NEVER;
    if (ms > 0) {
        int64_t t = rt_after(ms);
        if (t < at) at = t;
    }
    return rt_sock_wait(fd, dir != 0, at, cancellable, w);
}
int64_t lxllib_net_recv(int64_t fd, void* b, int64_t n, const char* w, int64_t* stop) {
    *stop = 0;
    SOCKET s = rt_net_h(fd);
    if (!s) return -9;
    for (;;) {
        if (n <= 0) return 0;
        int r = recv(s, b, (int)(n > 0x40000000 ? 0x40000000 : n), 0);
        if (r != WSA_SOCKET_ERROR) return r;
        int e = WSAGetLastError();
        if (e == 10054) return 0;                        /* the peer reset: end of stream */
        if (e == 10053) return -4;                       /* aborted: EINTR, read again */
        if (e == 10035) {                                /* would block: park until readable */
            int64_t p = rt_sock_wait(fd, 0, rt_cur->deadline, true, w);
            if (p) { *stop = p; return -4; }             /* 1 cancelled, 3 past the deadline */
            continue;
        }
        return -(int64_t)rt_wsa(e);
    }
}
/* Conn.split's two halves share the socket: it closes when both have let go */
int64_t lxllib_net_split(int64_t fd) {
    if (fd >= 0 && fd < RT_MAXFD && rt_fds[fd].h) rt_fds[fd].halves = 2;
    return 0;
}
void lxllib_net_release(int64_t fd) {
    if (fd >= 0 && fd < RT_MAXFD && rt_fds[fd].halves > 1) { rt_fds[fd].halves--; return; }
    lxllib_net_close(fd);
}
/* net.hangup: cancels the running task when the peer goes; the poller looks while tasks wait.
   mode 0 disarms, 4 asks what has been seen. An end of stream seen before arming does not count. */
int64_t lxllib_net_hangup(int64_t fd, int64_t mode) {
    if (!rt_net_h(fd)) return 0;
    rt_fdobj* o = &rt_fds[fd];
    if (mode & 4) return o->gone;
    if (rt_hups) rt_hups[fd] = 0;
    o->hupmode = 0;
    if (mode == 0) return 0;
    if (!rt_hups) {
        rt_hups = (void**)win_halloc(RT_MAXFD * sizeof *rt_hups);
        if (!rt_hups) return 0;
        memset(rt_hups, 0, RT_MAXFD * sizeof *rt_hups);
    }
    o->gone |= (uint8_t)rt_sock_peek((SOCKET)o->h);
    if (o->gone & 1) mode &= ~(int64_t)1;
    if (o->gone & (uint8_t)(mode & 2)) { rt_cancel(rt_cur); return 1; }
    rt_hups[fd] = rt_cur;
    o->hupmode = (uint8_t)mode;
    return 0;
}
int64_t lxllib_net_connect_unix(const uint8_t* p, int64_t n, int64_t* pending) {
    (void)p; (void)n;
    *pending = 0;
    return -97;                                          /* AF_UNIX: not on Windows yet */
}
int64_t lxllib_net_listen_unix(const uint8_t* p, int64_t n, int64_t backlog) {
    (void)p; (void)n; (void)backlog;
    return -97;
}


/* getaddrinfo, in the layout lib/net.lxl reads: the Linux addrinfo (ai_addr before ai_canonname)
   for a Windows one (ai_canonname before ai_addr), copied so the Winsock list can be freed. */
typedef struct rt_aiw { int32_t flags, family, socktype, protocol; uint64_t addrlen; char* canonname; void* addr; struct rt_aiw* next; } rt_aiw;
typedef struct rt_ail { int32_t flags, family, socktype, protocol; uint32_t addrlen; void* addr; char* canonname; void* next; } rt_ail;

WS2 int WINAPI rt_wsa_getaddrinfo(const char* node, const char* service, const void* hints, void** res) __asm__("getaddrinfo");
WS2 void WINAPI rt_wsa_freeaddrinfo(void* res) __asm__("freeaddrinfo");

int32_t getaddrinfo(const char* node, const char* service, const void* hints, void** res) {
    int e = rt_net_init();
    if (e < 0) return 10022;
    void* ws = 0;
    int r = rt_wsa_getaddrinfo(node, service, hints, &ws);
    if (r != 0 || !ws) return r;
    rt_ail* head = 0;
    rt_ail* tail = 0;
    for (rt_aiw* w = ws; w; w = w->next) {
        rt_ail* n = win_halloc(sizeof *n);
        if (!n) break;
        memset(n, 0, sizeof *n);
        n->flags = w->flags; n->family = w->family; n->socktype = w->socktype; n->protocol = w->protocol;
        n->addrlen = (uint32_t)w->addrlen;
        if (w->addr && w->addrlen) {
            void* a = win_halloc((size_t)w->addrlen);
            if (a) { memcpy(a, w->addr, (size_t)w->addrlen); n->addr = a; }
        }
        if (w->canonname) {
            size_t k = strlen(w->canonname);
            char* c = win_halloc(k + 1);
            if (c) { memcpy(c, w->canonname, k + 1); n->canonname = c; }
        }
        if (tail) tail->next = n; else head = n;
        tail = n;
    }
    rt_wsa_freeaddrinfo(ws);
    *res = head;
    return 0;
}
void freeaddrinfo(void* res) {
    rt_ail* n = res;
    while (n) {
        rt_ail* next = n->next;
        win_hfree(n->addr);
        win_hfree(n->canonname);
        win_hfree(n);
        n = next;
    }
}

/* ---- a few POSIX calls that programs ask for and Windows does not have */
uint32_t geteuid(void) { return 1000; }     /* no users or ownership: a plain user */
uint32_t getuid(void) { return 1000; }
int chmod(const char* p, int mode) { (void)p; (void)mode; return 0; }
int fchmod(int fd, int mode) { (void)fd; (void)mode; return 0; }
int flock(int fd, int op) { (void)fd; (void)op; return 0; }
char* getlogin(void) { static char n[1] = ""; return n; }

/* the user and group lookups of lib/proc and lxa's config directory */
struct rt_passwd { char* pw_name; char* pw_passwd; uint32_t pw_uid; uint32_t pw_gid; char* pw_gecos; char* pw_dir; char* pw_shell; };
struct rt_group { char* gr_name; char* gr_passwd; uint32_t gr_gid; char** gr_mem; };
static struct rt_passwd rt_pw;
static struct rt_group rt_gr;
static char rt_uname[64] = "user";
static char rt_home[1024] = ".";
static int rt_pw_done;
static void rt_pw_fill(void) {
    if (rt_pw_done) return;
    rt_pw_done = 1;
    char* u = getenv("USERNAME");
    if (!u) u = getenv("USER");
    if (u) { size_t k = strlen(u); if (k >= sizeof rt_uname) k = sizeof rt_uname - 1; memcpy(rt_uname, u, k); rt_uname[k] = 0; }
    char* h = getenv("USERPROFILE");
    if (!h) h = getenv("HOME");
    if (h) { size_t k = strlen(h); if (k >= sizeof rt_home) k = sizeof rt_home - 1; memcpy(rt_home, h, k); rt_home[k] = 0; }
    rt_pw.pw_name = rt_uname; rt_pw.pw_passwd = (char*)"x"; rt_pw.pw_uid = 1000; rt_pw.pw_gid = 1000;
    rt_pw.pw_gecos = rt_uname; rt_pw.pw_dir = rt_home; rt_pw.pw_shell = (char*)"cmd.exe";
    rt_gr.gr_name = (char*)"users"; rt_gr.gr_passwd = (char*)"x"; rt_gr.gr_gid = 1000; rt_gr.gr_mem = 0;
}
struct rt_passwd* getpwuid(uint32_t uid) { (void)uid; rt_pw_fill(); return &rt_pw; }
struct rt_passwd* getpwnam(const char* n) { (void)n; rt_pw_fill(); return &rt_pw; }
struct rt_group* getgrgid(uint32_t gid) { (void)gid; rt_pw_fill(); return &rt_gr; }
struct rt_group* getgrnam(const char* n) { (void)n; rt_pw_fill(); return &rt_gr; }
int gethostname(char* name, size_t n) {
    uint8_t buf[16];
    uint32_t k = sizeof buf;
    if (!GetComputerNameExW(0, (uint16_t*)buf, &k)) { if (n) name[0] = 0; return -1; }
    return 0;
}

/* ------------------------------------------------------------ child processes (lib/proc.lxl)
   lib/proc.lxl hands over one blob of NUL-terminated strings — the program, its cwd, the three
   stream paths, the arguments and the environment — and three 4-bit stream modes; the runtime
   starts it with CreateProcess, pipes included, and reaps it. */

DLLIMP int WINAPI CreateProcessA(const char* app, char* cmdline, void* pa, void* ta, int inherit,
                                 uint32_t flags, void* env, const char* cwd, void* si, void* pi);
DLLIMP int WINAPI CreatePipe(void** rd, void** wr, void* sa, uint32_t size);
DLLIMP int WINAPI SetHandleInformation(void* h, uint32_t mask, uint32_t flags);
DLLIMP int WINAPI GetExitCodeProcess(void* h, uint32_t* code);
DLLIMP int WINAPI TerminateProcess(void* h, uint32_t code);
DLLIMP char* WINAPI GetEnvironmentStringsA(void);
DLLIMP void* WINAPI CreateJobObjectW(void* sa, const uint16_t* name);
DLLIMP int WINAPI SetInformationJobObject(void* job, int cls, void* info, uint32_t len);
DLLIMP int WINAPI AssignProcessToJobObject(void* job, void* proc);
DLLIMP int WINAPI TerminateJobObject(void* job, uint32_t code);
DLLIMP uint32_t WINAPI ResumeThread(void* h);
DLLIMP void* WINAPI OpenProcess(uint32_t access, int inherit, uint32_t pid);
DLLIMP int WINAPI GetProcessTimes(void* proc, uint64_t* creation, uint64_t* exit, uint64_t* kernel, uint64_t* user);

#define RT_FD_PIPE 4
#define CREATE_SUSPENDED_W 0x00000004u
#define CREATE_NEW_PROCESS_GROUP_W 0x00000200u
#define STARTF_USESTDHANDLES_W 0x00000100u
#define HANDLE_FLAG_INHERIT_W 0x00000001u
#define INFINITE_W 0xFFFFFFFFu

typedef struct { uint32_t cb; char* reserved; char* desktop; char* title;
                 uint32_t x, y, xs, ys, xc, yc, fill, flags;
                 uint16_t show, res2; uint8_t* res2p;
                 void* hin, *hout, *herr; } rt_startupinfo;
typedef struct { void* proc; void* thread; uint32_t pid; uint32_t tid; } rt_procinfo;
typedef struct { uint32_t n; void* sd; int inherit; } rt_secattr;

#define RT_MAXPROC 64
typedef struct { void* h; void* job; int64_t pid; } rt_child;
static rt_child rt_children[RT_MAXPROC];

static int rt_child_slot(int64_t pid) {
    for (int i = 0; i < RT_MAXPROC; i++) if (rt_children[i].h && rt_children[i].pid == pid) return i;
    return -1;
}
/* the next string of the blob */
static const char* rt_blob_str(const uint8_t** pp) {
    const char* s = (const char*)*pp;
    size_t n = strlen(s);
    *pp += n + 1;
    return s;
}
static void rt_cmd_quote(char** out, size_t* n, size_t* cap, const char* a) {
    int need = a[0] == 0;
    for (const char* p = a; *p; p++) if (*p == ' ' || *p == '\t' || *p == '"') need = 1;
    if (!need) {
        size_t k = strlen(a);
        while (*n + k + 2 > *cap) { *cap *= 2; *out = realloc(*out, *cap); }
        memcpy(*out + *n, a, k);
        *n += k;
        (*out)[(*n)++] = 0;
        return;
    }
    while (*n + 2 * strlen(a) + 4 > *cap) { *cap *= 2; *out = realloc(*out, *cap); }
    (*out)[(*n)++] = '"';
    for (const char* p = a; *p; p++) {
        int bs = 0;
        while (*p == '\\') { bs++; p++; }
        if (*p == '"') { for (int i = 0; i < 2 * bs + 1; i++) (*out)[(*n)++] = '\\'; (*out)[(*n)++] = '"'; }
        else { for (int i = 0; i < bs; i++) (*out)[(*n)++] = '\\'; if (*p) (*out)[(*n)++] = *p; else break; }
    }
    (*out)[(*n)++] = '"';
    (*out)[(*n)++] = 0;
}
/* an environment block: the current one with the blob's variables replacing same-named ones */
static char* rt_env_block(int64_t envc, const uint8_t** pp) {
    const char** adds = 0;
    if (envc > 0) adds = malloc((size_t)envc * sizeof(char*));
    for (int64_t i = 0; i < envc; i++) {
        const char* s = rt_blob_str(pp);
        if (adds) adds[i] = s;
    }
    char* cur = GetEnvironmentStringsA();
    size_t cap = 1024, n = 0;
    char* out = malloc(cap);
    if (!out) { free(adds); return 0; }
    for (char* p = cur; p && *p; ) {
        size_t k = strlen(p);
        int over = 0;
        for (int64_t i = 0; i < envc; i++) {
            const char* eq = strchr(adds[i], '=');
            size_t kn = eq ? (size_t)(eq - adds[i]) : strlen(adds[i]);
            if (kn == k && k > 0) {
                size_t j = 0;
                while (j < k && p[j] == adds[i][j] && p[j] != '=') j++;
                if (j == k || (j > 0 && p[j] == '=')) over = 1;
            }
            if (!over && eq && strncmp(p, adds[i], kn) == 0 && p[kn] == '=') over = 1;
        }
        if (!over) {
            while (n + k + 1 > cap) { cap *= 2; out = realloc(out, cap); }
            memcpy(out + n, p, k + 1);
            n += k + 1;
        }
        p += k + 1;
    }
    for (int64_t i = 0; i < envc; i++) {
        size_t k = strlen(adds[i]);
        while (n + k + 2 > cap) { cap *= 2; out = realloc(out, cap); }
        memcpy(out + n, adds[i], k + 1);
        n += k + 1;
    }
    out[n++] = 0;                                   /* the block's second terminator */
    free(adds);
    return out;
}
int64_t lxllib_proc_spawn(const uint8_t* blob, int64_t argc, int64_t envc, int64_t modes, int64_t* out) {
    const uint8_t* p = blob;
    const char* prog = rt_blob_str(&p);
    const char* cwd = rt_blob_str(&p);
    const char* paths[3];
    for (int i = 0; i < 3; i++) paths[i] = rt_blob_str(&p);
    const char** args = argc > 0 ? malloc((size_t)argc * sizeof(char*)) : 0;
    for (int64_t i = 0; i < argc; i++) args[i] = rt_blob_str(&p);
    char* envb = (envc > 0) ? rt_env_block(envc, &p) : 0;
    int clean = (int)((modes >> 12) & 1);
    char* cmd = 0;
    uint32_t err = 0;

    rt_secattr sa = {sizeof sa, 0, 1};
    void* hin = 0, *hout = 0, *herr = 0, *closeIn = 0, *closeOut = 0, *closeErr = 0;
    int mk = (int)(modes & 15), mo = (int)((modes >> 4) & 15), me = (int)((modes >> 8) & 15);
    void** handles[3] = {&hin, &hout, &herr};
    void* keep[3] = {0, 0, 0};      /* the end of a pipe this process reads or writes */
    int mkinds[3] = {mk, mo, me};
    for (int i = 0; i < 3; i++) {
        int m = mkinds[i];
        if (m == 1) {                                       /* a pipe */
            void *rd = 0, *wr = 0;
            if (!CreatePipe(&rd, &wr, &sa, 0)) goto fail;
            void *parent = i == 0 ? wr : rd, *child = i == 0 ? rd : wr;
            SetHandleInformation(parent, HANDLE_FLAG_INHERIT_W, 0);
            *handles[i] = child;                  /* the child's end: its standard handle below */
            keep[i] = parent;                     /* and ours, which it must not inherit */
            if (i == 0) closeIn = child; else if (i == 1) closeOut = child; else closeErr = child;
        } else if (m == 2) {                                /* NUL: Windows' null device */
            static const uint16_t nul[] = {'N', 'U', 'L', 0};
            void* h = CreateFileW(nul, i == 0 ? GENERIC_READ : GENERIC_WRITE, 7, &sa, OPEN_EXISTING, FILE_ATTR_NORMAL, 0);
            if (!h || h == INVALID_HANDLE) goto fail;
            *handles[i] = h;
            if (i == 0) closeIn = h; else if (i == 1) closeOut = h; else closeErr = h;
        } else if (m == 3 || m == 4) {                      /* a file; 4 appends to it */
            uint16_t* wp = rt_wpath(paths[i]);
            void* h = wp ? CreateFileW(wp, i == 0 ? GENERIC_READ : GENERIC_WRITE, 7, &sa,
                                       i == 0 ? OPEN_EXISTING : (m == 4 ? OPEN_ALWAYS : CREATE_ALWAYS),
                                       FILE_ATTR_NORMAL, 0) : 0;
            win_hfree(wp);
            if (!h || h == INVALID_HANDLE) goto fail;
            if (m == 4) SetFilePointerEx(h, 0, 0, 2);       /* at the end: append */
            *handles[i] = h;
            if (i == 0) closeIn = h; else if (i == 1) closeOut = h; else closeErr = h;
        } else if (m == 5) {                                /* Stdout: where the child's stdout goes,
                                                              which is what POSIX's dup2 onto 2 means */
            *handles[i] = hout ? hout : GetStdHandle(STD_OUTPUT_HANDLE);
        } else {                                            /* inherit */
            *handles[i] = GetStdHandle(i == 0 ? STD_INPUT_HANDLE : i == 1 ? STD_OUTPUT_HANDLE : STD_ERROR_HANDLE);
        }
    }
    size_t cn = 0, ccap = 256;
    cmd = malloc(ccap);
    if (!cmd) goto fail;
    /* argv[0] is the program, then args, as the POSIX runtime builds it: args holds what
       followed the program in the command, not the program itself */
    rt_cmd_quote(&cmd, &cn, &ccap, prog);
    if (cn > 0) cn--;                                       /* the last NUL, for more appends */
    for (int64_t i = 0; i < argc; i++) {
        while (cn + 1 > ccap) { ccap *= 2; cmd = realloc(cmd, ccap); }
        cmd[cn++] = ' ';
        cmd[cn] = 0;
        rt_cmd_quote(&cmd, &cn, &ccap, args[i]);
        cn--;
    }
    rt_startupinfo si;
    memset(&si, 0, sizeof si);
    si.cb = sizeof si;
    si.flags = STARTF_USESTDHANDLES_W;
    si.hin = hin; si.hout = hout; si.herr = herr;
    rt_procinfo pi;
    memset(&pi, 0, sizeof pi);
    int newgrp = (int)((modes >> 13) & 1);
    uint32_t flags = newgrp ? (CREATE_NEW_PROCESS_GROUP_W | CREATE_SUSPENDED_W) : 0;
    int ok = CreateProcessA(0, cmd, 0, 0, 1, flags, clean ? envb : envb, cwd[0] ? cwd : 0, &si, &pi);
    err = ok ? 0 : GetLastError();
    free(cmd); cmd = 0;
    free(envb); envb = 0;
    free(args); args = 0;
    if (!ok) {
        if (closeIn) CloseHandle(closeIn);
        if (closeOut) CloseHandle(closeOut);
        if (closeErr) CloseHandle(closeErr);
        for (int i = 0; i < 3; i++) if (keep[i]) CloseHandle(keep[i]);
        rt_errno = rt_errno_of(err);
        return -(int64_t)(rt_errno ? rt_errno : 5);
    }
    void* job = 0;
    if (newgrp) {
        job = CreateJobObjectW(0, 0);
        if (job) {
            uint8_t info[144];
            memset(info, 0, sizeof info);
            uint32_t limit = 0x2000u;                        /* JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE */
            memcpy(info + 16, &limit, 4);
            SetInformationJobObject(job, 9, info, sizeof info);
            if (!AssignProcessToJobObject(job, pi.proc)) {
                CloseHandle(job);
                job = 0;
            }
        }
        ResumeThread(pi.thread);
    }
    if (closeIn) CloseHandle(closeIn);
    if (closeOut) CloseHandle(closeOut);
    if (closeErr) CloseHandle(closeErr);
    CloseHandle(pi.thread);
    out[0] = 0;                                            /* no pidfd: the wait polls */
    int64_t fds[3] = {-1, -1, -1};
    for (int i = 0; i < 3; i++) {
        if (mkinds[i] == 1 && keep[i]) fds[i] = rt_fd_new(keep[i], RT_FD_PIPE);
    }
    out[1] = fds[0]; out[2] = fds[1]; out[3] = fds[2];
    for (int i = 0; i < RT_MAXPROC; i++) {
        if (!rt_children[i].h) { rt_children[i].h = pi.proc; rt_children[i].job = job; rt_children[i].pid = (int64_t)pi.pid; break; }
    }
    return (int64_t)pi.pid;
fail:
    err = GetLastError();
    if (closeIn) CloseHandle(closeIn);
    if (closeOut) CloseHandle(closeOut);
    if (closeErr) CloseHandle(closeErr);
    for (int i = 0; i < 3; i++) if (keep[i]) CloseHandle(keep[i]);
    free(cmd);
    free(args);
    if (envb) free(envb);
    rt_errno = rt_errno_of(err);
    return -(int64_t)(rt_errno ? rt_errno : 5);
}
/* pid when it has ended (status is wait(2)'s), 0 when it is still running and block is 0 */
int64_t lxllib_proc_reap(int64_t pid, int64_t block, int64_t* status) {
    int i = rt_child_slot(pid);
    if (i < 0) { *status = 0; return pid; }
    uint32_t ms = block ? INFINITE_W : 0;
    if (WaitForSingleObject(rt_children[i].h, ms) != 0) return 0;
    uint32_t code = 0;
    GetExitCodeProcess(rt_children[i].h, &code);
    CloseHandle(rt_children[i].h);
    rt_children[i].h = 0;
    if (rt_children[i].job) { CloseHandle(rt_children[i].job); rt_children[i].job = 0; }
    *status = (int64_t)(code & 0xff) << 8;
    return pid;
}
int64_t lxllib_proc_kill(int64_t pid, int64_t sig) {
    (void)sig;
    int group = pid < 0;
    int64_t pos = group ? -pid : pid;
    if (pos <= 0) return -3;                                /* ESRCH */
    int i = rt_child_slot(pos);
    if (i >= 0) {
        if (group && rt_children[i].job) {
            TerminateJobObject(rt_children[i].job, 137);
        } else {
            TerminateProcess(rt_children[i].h, 137);
        }
        return 0;
    }
    void* h = OpenProcess(0x0001u /* PROCESS_TERMINATE */, 0, (uint32_t)pos);
    if (!h) {
        uint32_t e = GetLastError();
        return e == 5 ? -1 : -3;
    }
    TerminateProcess(h, 137);
    CloseHandle(h);
    return 0;
}
int64_t lxllib_proc_start_time(int64_t pid) {
    if (pid <= 0) return 0;
    void* h = OpenProcess(0x1000u /* PROCESS_QUERY_LIMITED_INFORMATION */, 0, (uint32_t)pid);
    if (!h) return 0;
    uint32_t code = 0;
    uint64_t ct = 0, et = 0, kt = 0, ut = 0;
    int ok = GetExitCodeProcess(h, &code) && code == 259u && GetProcessTimes(h, &ct, &et, &kt, &ut);
    CloseHandle(h);
    if (!ok) return 0;
    return (int64_t)(ct ? (ct & 0x7fffffffffffffffULL) : 1);
}
void lxllib_proc_nap(int64_t ms) { Sleep(ms > 0 ? (uint32_t)ms : 0); }
static int rt_fd_ready(int64_t fd, int events);
/* lib/udp.lxl, lib/net.lxl and lib/term.lxl wait on a descriptor: a socket parks on select as
   net's own waits do (0 ready, 1 cancelled, 3 the deadline); console stdin and pipes poll via
   PeekConsoleInputW / PeekNamedPipe so reads never block the cooperative scheduler. */
int64_t lxllib_fd_wait(int64_t fd, int64_t dir, int64_t ms, bool cancellable, const char* w) {
    if (cancellable && rt_cur->cancelled) return 1;
    int64_t at = ms >= 0 ? rt_after(ms) : RT_NEVER;
    if (fd >= 0 && fd < RT_MAXFD && rt_fds[fd].kind == RT_FD_SOCK)
        return rt_sock_wait(fd, (int)dir, at, cancellable, w);
    int want = dir == 0 ? 1 : 4;
    for (;;) {
        if (cancellable && rt_cur->cancelled) return 1;
        if (rt_expired()) return 3;
        if (rt_fd_ready(fd, want)) return 0;
        if (ms == 0 || (at != RT_NEVER && rt_mono() >= at)) return 3;
        int64_t wake = rt_after(5);
        if (at != RT_NEVER && at < wake) wake = at;
        int r = rt_park_until(cancellable, wake, w);
        if (r == 1) return 1;
        if (r == 3 && rt_expired()) return 3;
    }
}

int64_t lxllib_proc_write(int64_t fd, const void* b, int64_t n) { return lxllib_write(fd, b, n); }

/* Win32's RtlGenRandom through advapi32's SystemFunction036 (returns 1-byte BOOLEAN) */
DLLIMP uint8_t WINAPI SystemFunction036(void* buf, uint32_t len);

/* the working directory as a C string (rt.h's lxl_getcwd): a buffer of the runtime's own */
void* lxl_getcwd(void) {
    static char buf[4096];
    return getcwd(buf, sizeof buf);
}

/* ------------------------------------------------------------ SQLite (lib/sqlite.lxl and lxa)
   The calls are resolved on first use from sqlite3.dll (a full build, FTS5 included) or from
   Windows' winsqlite3.dll, so a program that never opens a database needs neither, and one that
   does gets SQLITE_CANTOPEN when no DLL is there. Signatures are lib's own. */

DLLIMP void* WINAPI LoadLibraryA(const char* name);
DLLIMP void* WINAPI LoadLibraryExA(const char* name, void* hFile, uint32_t flags);
DLLIMP int32_t WINAPI FreeLibrary(void* mod);
DLLIMP uint32_t WINAPI GetSystemDirectoryA(char* buf, uint32_t size);
DLLIMP void* WINAPI GetProcAddress(void* mod, const char* name);

static void* rt_sql3_mod;
static int rt_sql3_tried;
static void* rt_sql3(const char* name) {
    if (!rt_sql3_tried) {
        rt_sql3_tried = 1;
        /* LXL_SQLITE names a DLL or a directory holding one; then a full sqlite3.dll (FTS5
           included, which lxa's sessions and search need); Windows' winsqlite3.dll last */
        const char* env = getenv("LXL_SQLITE");
        if (env && *env) {
            rt_sql3_mod = LoadLibraryA(env);
            if (!rt_sql3_mod) {
                char path[1024];
                snprintf(path, sizeof path, "%s\\sqlite3.dll", env);
                rt_sql3_mod = LoadLibraryA(path);
            }
        }
        if (!rt_sql3_mod) rt_sql3_mod = LoadLibraryA("sqlite3.dll");
        if (!rt_sql3_mod) rt_sql3_mod = LoadLibraryA("winsqlite3.dll");
        if (!rt_sql3_mod) rt_sql3_mod = LoadLibraryA("sqlite3");
    }
    if (!rt_sql3_mod) return 0;
    return (void*)GetProcAddress(rt_sql3_mod, name);
}

#define SQL3(ret, name, params, args, fail) \
    ret name params {                       \
        typedef ret (*rt_sql3_t) params;    \
        rt_sql3_t f = (rt_sql3_t)rt_sql3(#name); \
        if (!f) return fail;                \
        return f args;                      \
    }
#define SQL3V(name, params, args) \
    void name params {                        \
        typedef void (*rt_sql3v_t) params;    \
        rt_sql3v_t f = (rt_sql3v_t)rt_sql3(#name); \
        if (f) f args;                        \
    }

SQL3(int32_t, sqlite3_bind_blob64, (void* st, int32_t i, const void* p, uint64_t n, void* d), (st, i, p, n, d), 1)
SQL3(int32_t, sqlite3_bind_double, (void* st, int32_t i, double v), (st, i, v), 1)
SQL3(int32_t, sqlite3_bind_int64, (void* st, int32_t i, int64_t v), (st, i, v), 1)
SQL3(int32_t, sqlite3_bind_null, (void* st, int32_t i), (st, i), 1)
SQL3(int32_t, sqlite3_bind_parameter_count, (void* st), (st), 0)
SQL3(int32_t, sqlite3_bind_text, (void* st, int32_t i, const char* s, int32_t n, void* d), (st, i, s, n, d), 1)
SQL3(int32_t, sqlite3_changes, (void* db), (db), 0)
SQL3(int32_t, sqlite3_close_v2, (void* db), (db), 0)
SQL3(int32_t, sqlite3_column_bytes, (void* st, int32_t i), (st, i), 0)
SQL3(int32_t, sqlite3_column_count, (void* st), (st), 0)
SQL3(double, sqlite3_column_double, (void* st, int32_t i), (st, i), 0.0)
SQL3(int64_t, sqlite3_column_int64, (void* st, int32_t i), (st, i), 0)
SQL3(const char*, sqlite3_column_name, (void* st, int32_t i), (st, i), 0)
SQL3(const unsigned char*, sqlite3_column_text, (void* st, int32_t i), (st, i), 0)
SQL3(int32_t, sqlite3_column_type, (void* st, int32_t i), (st, i), 5)
SQL3(const char*, sqlite3_errmsg, (void* db), (db), "out of memory")
SQL3(const char*, sqlite3_errstr, (int32_t rc), (rc), "unknown error")
SQL3(int32_t, sqlite3_exec, (void* db, const char* sql, void* cb, void* arg, char** err), (db, sql, cb, arg, err), 1)
SQL3(int32_t, sqlite3_finalize, (void* st), (st), 0)
SQL3V(sqlite3_free, (void* p), (p))
SQL3(int32_t, sqlite3_get_autocommit, (void* db), (db), 1)
SQL3V(sqlite3_interrupt, (void* db), (db))
SQL3(int64_t, sqlite3_last_insert_rowid, (void* db), (db), 0)
SQL3(const char*, sqlite3_libversion, (void), (), "unknown")
SQL3(int32_t, sqlite3_open_v2, (const char* path, void** db, int32_t flags, const char* vfs), (path, db, flags, vfs), 14)
SQL3(int32_t, sqlite3_prepare_v2, (void* db, const char* sql, int32_t n, void** st, const char** tail), (db, sql, n, st, tail), 14)
SQL3(int32_t, sqlite3_reset, (void* st), (st), 0)
SQL3(int32_t, sqlite3_step, (void* st), (st), 21)

/* ---- signals (lib/task.lxl): Ctrl+C and Ctrl+Break through a console handler, and SIGWINCH
   (28) from the console's size, sampled while a task waits. A watched signal never ends the
   program; the handler only records it, so the task's wait is what reacts. */
static volatile int rt_sig_pending;                  /* bit (sig - 1) */
static volatile int rt_sig_armed;
static int rt_winch_w, rt_winch_h;

static volatile uint64_t rt_sig_ignored;             /* task.ignore: these are dropped */
static int WINAPI rt_sig_handler(uint32_t type) {
    int sg = type == 0 ? 2 : type == 1 ? 15 : 0;      /* CTRL_C_EVENT: SIGINT, CTRL_BREAK_EVENT: SIGTERM */
    if (!sg) return 0;                                /* close, logoff, shutdown */
    if ((rt_sig_ignored >> (sg - 1)) & 1) return 1;   /* ignored: the event is dropped */
    rt_sig_pending |= 1 << (sg - 1);
    return 1;
}
static void rt_winch_size(int* w, int* h) {
    uint8_t info[22];
    *w = 0; *h = 0;
    void* o = GetStdHandle(STD_OUTPUT_HANDLE);
    if (!o || o == INVALID_HANDLE || !GetConsoleScreenBufferInfo(o, info)) return;
    int right = *(uint16_t*)(info + 14), left = *(uint16_t*)(info + 10);
    int bottom = *(uint16_t*)(info + 16), top = *(uint16_t*)(info + 12);
    *w = right - left + 1;
    *h = bottom - top + 1;
}
int64_t lxllib_sig_watch(int64_t mask) {
    (void)mask;
    if (!rt_sig_armed) {
        rt_sig_armed = 1;
        SetConsoleCtrlHandler((void*)rt_sig_handler, 1);
        rt_winch_size(&rt_winch_w, &rt_winch_h);
    }
    return 0;
}
/* Whether the console was resized since the last look (SIGWINCH, 28). */
static bool rt_winch_changed(void) {
    int cw = 0, ch = 0;
    rt_winch_size(&cw, &ch);
    if (cw == rt_winch_w && ch == rt_winch_h) return false;
    rt_winch_w = cw;
    rt_winch_h = ch;
    return true;
}
/* A pending console signal (or SIGWINCH) taken from the bits, or 0. */
static int rt_sig_take(int64_t mask) {
    int hit = rt_sig_pending & (int)mask;
    if (hit) {
        int sg = __builtin_ctz((unsigned)hit) + 1;
        rt_sig_pending &= ~(1 << (sg - 1));
        return sg;
    }
    if ((mask & ((int64_t)1 << (28 - 1))) && (rt_con_resized || rt_winch_changed())) {
        rt_con_resized = false;
        return 28;
    }
    return 0;
}
int64_t lxllib_sig_wait(int64_t mask, const char* w) {
    rt_nopark(w);
    lxllib_sig_watch(mask);
    for (;;) {
        int sg = rt_sig_take(mask);
        if (sg) return sg;
        if (rt_cur->cancelled) return -1;
        if (rt_expired()) return -3;
        int64_t at = rt_after(50);                   /* a console event cannot wake a task */
        if (rt_cur->deadline < at) at = rt_cur->deadline;
        rt_park_until(true, at, w);
    }
}

/* ---- ownership, dispositions and cancellable regions (design/signals.md).
   Windows has no signals as such: Ctrl-C and Ctrl-Break are console events, SIGWINCH is sampled,
   and the handler only records a signal for the task that waits on it. So an inbox (task.signals)
   and watchSignals work; a cancellation binding (task.cancelOn) and a cancellable region cannot
   cancel a park here, and the binding says so (ENOSYS) rather than never firing. */
static uint64_t rt_sig_root_mask;                    /* signals task.cancelOn bound */
static uint64_t rt_sig_inbox_mask;                   /* signals an inbox owns */

int64_t lxllib_sig_root(int64_t mask) {
    if (rt_sig_inbox_mask & (uint64_t)mask) return -16;      /* EBUSY: an inbox has it */
    if (mask) return -38;                                    /* ENOSYS: no signal can cancel here */
    return 0;
}
int64_t lxllib_sig_root_sig(void) { return 0; }              /* nothing cancels the root here */
int64_t lxllib_sig_own(int64_t mask) {
    if ((rt_sig_root_mask | rt_sig_inbox_mask) & (uint64_t)mask) return -16;
    int64_t e = lxllib_sig_watch(mask);
    if (e < 0) return e;
    rt_sig_inbox_mask |= (uint64_t)mask;
    return 0;
}
int64_t lxllib_sig_busy(int64_t mask) {
    uint64_t b = (rt_sig_root_mask | rt_sig_inbox_mask) & (uint64_t)mask;
    return b ? __builtin_ctzll(b) + 1 : 0;
}
int64_t lxllib_sig_busy_cancel(int64_t mask) {
    uint64_t b = rt_sig_inbox_mask & (uint64_t)mask;
    return b ? __builtin_ctzll(b) + 1 : 0;
}
/* A cancellable region: here no signal cancels it, so it never reports one. */
void* lxllib_creg_enter(int64_t mask) { (void)mask; return 0; }
int64_t lxllib_creg_leave(void* p) { (void)p; return 0; }
/* task.checkpoint: there is no signalfd to read; the task's flag and deadline remain. */
int64_t lxllib_checkpoint(void) { return rt_cur->cancelled ? 1 : rt_expired() ? 3 : 0; }
int64_t lxllib_sig_try(int64_t mask) { (void)mask; return 0; }
/* Stops watching s and gives it disposition h (0 default, 1 ignore). */
int64_t lxllib_sig_disp(int64_t s, int64_t h) {
    if (s < 1 || s > 64) return -22;
    if (s == 9 || s == 19) return -22;
    uint64_t b = (uint64_t)1 << (s - 1);
    if (h) rt_sig_ignored |= b; else rt_sig_ignored &= ~b;
    rt_sig_pending &= ~(int)b;
    rt_sig_inbox_mask &= ~b;
    rt_sig_root_mask &= ~b;
    return 0;
}
/* task.disposition: Ignore (1) when task.ignore set it, else Default (0); a handler is C's. */
int64_t lxllib_sig_query(int64_t s) {
    if (s < 1 || s > 64) return -22;
    return (rt_sig_ignored >> (s - 1)) & 1;
}
/* SIGTSTP has no default action here; the call is a no-op. */
void lxllib_sig_stop_self(void) {}
/* Flushes, then ends the program as 128 + s (a Windows process does not die of a signal). */
__attribute__((noreturn)) void lxllib_sig_die(int64_t s) {
    rt_flush();
    rt_quit(128 + (int)s);
}
/* proc.afterFork and proc.prepareExec: fork and exec are not Windows calls, so nothing an
   event loop shares survives into a child here; both are no-ops. */
void lxllib_after_fork(void) {}
void lxllib_sig_prepare_exec(void) {}

/* io.poll: the descriptors of the poll set, the console signals of the inbox's mask, and the
   time, without a signalfd (the console handler records and the wait samples). */
static int rt_fd_ready(int64_t fd, int events) {
    if (fd == 0) {
        void* h = GetStdHandle(STD_INPUT_HANDLE);
        if (!h || h == INVALID_HANDLE) return 32;
        uint32_t cm = 0;
        if (GetConsoleMode(h, &cm)) {
            if (events & 1) { rt_con_pump(h); return rt_con_avail() > 0 ? 1 : 0; }
            return (events & 4) ? 4 : 0;
        }
        if (events & 1) {
            uint32_t avail = 0;
            if (PeekNamedPipe(h, 0, 0, 0, &avail, 0)) return avail > 0 ? 1 : 0;
            uint32_t e = GetLastError();
            if (e == 109 || e == 233) return 16;           /* ERROR_BROKEN_PIPE / NOT_CONNECTED */
            return 1;                                      /* file or NUL: ready */
        }
        return events & 4;
    }
    if (fd == 1 || fd == 2) return events & 4;
    if (fd < 0 || fd >= RT_MAXFD || !rt_fds[fd].h) return 32;          /* POLLNVAL */
    if (rt_fds[fd].kind == RT_FD_SOCK) {
        rt_fdset rd, wr, ex;
        memset(&rd, 0, sizeof rd); memset(&wr, 0, sizeof wr); memset(&ex, 0, sizeof ex);
        if (events & 1) { rd.count = 1; rd.fds[0] = (SOCKET)rt_fds[fd].h; }
        if (events & 4) { wr.count = 1; wr.fds[0] = (SOCKET)rt_fds[fd].h; }
        ex.count = 1; ex.fds[0] = (SOCKET)rt_fds[fd].h;
        rt_timeval tv = {0, 0};
        if (select(0, &rd, &wr, &ex, &tv) <= 0) return 0;
        int rev = 0;
        if (ex.count > 0) rev |= 8;                                    /* POLLERR */
        if (rd.count > 0) rev |= 1;                                    /* POLLIN */
        if (wr.count > 0) rev |= 4;                                    /* POLLOUT */
        return rev;
    }
    if (rt_fds[fd].kind == RT_FD_PIPE) {
        int rev = 0;
        if (events & 1) {
            uint32_t avail = 0;
            if (!PeekNamedPipe(rt_fds[fd].h, 0, 0, 0, &avail, 0)) rev |= 16;   /* POLLHUP: closed */
            else if (avail > 0) rev |= 1;
        }
        if (events & 4) rev |= 4;
        return rev;
    }
    return events & 5;                                                 /* a file: always ready */
}
int64_t lxllib_poll(int64_t* fds, int64_t n, int64_t ms, uint64_t sigmask, int64_t* sig, const char* w) {
    rt_nopark(w);
    *sig = 0;
    if (n > 64) return -22;
    lxllib_sig_watch((int64_t)sigmask);
    int64_t at = ms >= 0 ? rt_after(ms) : RT_NEVER;
    for (;;) {
        if (rt_cur->cancelled) return -1;
        if (rt_expired()) return -3;
        int sg = rt_sig_take((int64_t)sigmask);
        if (sg) { *sig = sg; return 0; }
        int k = 0;
        for (int64_t i = 0; i < n; i++) {
            int rev = rt_fd_ready(fds[2 * i], (int)fds[2 * i + 1]);
            fds[2 * i + 1] = rev;
            if (rev) k++;
        }
        if (k > 0) return k;
        if (ms == 0) return 0;
        if (at != RT_NEVER && rt_after(0) >= at) return 0;
        int64_t wake = rt_after(50);                 /* a console event cannot wake a task */
        if (at != RT_NEVER && at < wake) wake = at;
        int r = rt_park_until(true, wake, w);
        if (r == 1) return -1;
        if (r == 3 && rt_expired()) return -3;
    }
}

/* ------------------------------------------------------------ the rest of libc and libm that lib/ names
   The runtime is freestanding, so these are the programs' libm and libc. The easy ones are exact;
   the Bessel functions (j0, j1, y0, y1, jn, yn) have no Windows implementation yet and give NaN. */

double sqrt(double), fabs(double), floor(double), ceil(double), rint(double), exp(double), log(double), pow(double, double);
double copysign(double, double), fmod(double, double), sin(double), cos(double);

double fmax(double a, double b) { if (a != a) return b; if (b != b) return a; return a > b ? a : b; }
double fmin(double a, double b) { if (a != a) return b; if (b != b) return a; return a < b ? a : b; }
double fdim(double a, double b) { return a > b ? a - b : 0.0; }
double nearbyint(double x) { return rint(x); }
double modf(double x, double* ip) {
    double i = x < 0 ? -floor(-x) : floor(x);
    *ip = i;
    return x - i;
}
double frexp(double x, int* e) {
    union { double d; uint64_t b; } u;
    u.d = x;
    int ex = (int)((u.b >> 52) & 0x7ff);
    if (ex == 0) {                                   /* zero or subnormal */
        *e = 0;
        if (x == 0 || x != x) return x;
        double y = x * 18014398509481984.0;          /* 2^54 */
        double r = frexp(y, e);
        *e -= 54;
        return r;
    }
    if (ex == 0x7ff) { *e = 0; return x; }
    *e = ex - 1022;
    u.b = (u.b & ~(0x7ffULL << 52)) | (0x3feULL << 52);
    return u.d;
}
double scalbn(double x, int n) {
    while (n > 1023) { x *= 8.9884656743115795e307; n -= 1023; }
    while (n < -1022) { x *= 2.2250738585072014e-308; n += 1022; }
    union { double d; uint64_t b; } u;
    u.d = 1.0;
    u.b += (uint64_t)(n + 1023) << 52;               /* 2^n, n in -1022..1023 */
    return x * u.d;
}
double nextafter(double x, double y) {
    union { double d; uint64_t b; } u, v;
    if (x != x || y != y) return x + y;
    if (x == y) return y;
    u.d = x;
    int up = (y > x) == (x >= 0);
    if (x == 0) { v.d = 0; v.b = 1; return y > 0 ? v.d : -v.d; }
    u.b += up ? 1 : (uint64_t)-1;
    return u.d;
}
double logb(double x) {
    int e = 0;
    double m = frexp(x, &e);
    if (x == 0 || x != x) return x == 0 ? -__builtin_inf() : x;
    if (m == 0) return 0;
    return (double)(e - 1);
}
double remainder(double x, double y) {
    if (y == 0 || x != x || y != y || x * 0 != 0) return (x * 0) / (y * 0);
    double q = rint(x / y);
    double r = x - q * y;
    return r;
}
double acosh(double x) { return x < 1 ? (x - x) / (x - x) : log(x + sqrt(x * x - 1)); }
double asinh(double x) { double a = fabs(x); double r = log(a + sqrt(a * a + 1)); return x < 0 ? -r : r; }
double atanh(double x) { double a = fabs(x); if (a >= 1) return a == 1 ? (x > 0 ? __builtin_inf() : -__builtin_inf()) : (x - x) / (x - x); return x < 0 ? -0.5 * log((1 + a) / (1 - a)) : 0.5 * log((1 + a) / (1 - a)); }
/* erf and erfc: the series for small |x|, the continued fraction for large */
double erf(double x) {
    double a = fabs(x);
    if (a > 6) return x > 0 ? 1.0 : -1.0;
    double t = 2.0 / 1.7724538509055160273 * x * exp(-x * x);
    if (a > 3) {                                     /* erfc's continued fraction */
        double f = 0;
        for (int k = 60; k >= 1; k--) f = (double)k / 2 / (a + f);
        double erfc = exp(-a * a) / 1.7724538509055160273 / (a + f);
        return x > 0 ? 1 - erfc : erfc - 1;
    }
    double sum = x, term = x;
    for (int n = 1; n < 200; n++) {
        term *= x * x / n;
        sum += term / (2 * n + 1);
        if (fabs(term) < 1e-18 * fabs(sum)) break;
    }
    (void)t;
    return 1.1283791670955126 * sum;
}
double erfc(double x) { return 1.0 - erf(x); }
/* lgamma and tgamma: the Lanczos approximation, as in Numerical Recipes */
static double rt_lg(double x) {
    static const double c[6] = {76.18009172947146, -86.50532032941677, 24.01409824083091,
                                -1.231739572450155, 0.1208650973866179e-2, -0.5395239384953e-5};
    double y = x, tmp = x + 5.5, ser = 1.000000000190015;
    tmp -= (x + 0.5) * log(tmp);
    for (int j = 0; j < 6; j++) ser += c[j] / ++y;
    return -tmp + log(2.5066282746310005 * ser / x);
}
double lgamma(double x) { return rt_lg(x); }
double lgamma_r(double x, int* sign) { if (sign) *sign = 1; return rt_lg(x); }
double tgamma(double x) {
    if (x <= 0 && x == floor(x)) return (x - x) / (x - x);
    if (x < 0) {                                     /* reflection: G(x) = pi / (sin(pi x) G(1-x)) */
        return 3.14159265358979323846 / (sin(3.14159265358979323846 * x) * exp(rt_lg(1 - x)));
    }
    return exp(rt_lg(x));
}

/* Bessel functions, J0 J1 Jn Y0 Y1 Yn: the rational and asymptotic approximations of
   Numerical Recipes (fractional error below 1e-8, where a libm gives 1e-16), then the
   recurrences; Linux links libm's instead (native/rt.c is a dynamically linked program). */
#define BESS_ACC 40.0
#define BESS_BIGNO 1.0e10
#define BESS_BIGNI 1.0e-10

double j0(double x) {
    double ax = fabs(x), y, z, ans, xx, a1, a2;
    if (ax < 8.0) {
        y = x * x;
        a1 = 57568490574.0 + y * (-13362590354.0 + y * (651619640.7 + y * (-11214424.18 + y * (77392.33017 + y * (-184.9052456)))));
        a2 = 57568490411.0 + y * (1029532985.0 + y * (9494680.718 + y * (59272.64853 + y * (267.8532712 + y))));
        return a1 / a2;
    }
    z = 8.0 / ax; y = z * z; xx = ax - 0.785398164;
    a1 = 1.0 + y * (-0.1098628627e-2 + y * (0.2734510407e-4 + y * (-0.2073370639e-5 + y * 0.2093887211e-6)));
    a2 = -0.1562499995e-1 + y * (0.1430488765e-3 + y * (-0.6911147651e-5 + y * (0.7621095161e-6 - y * 0.934935152e-7)));
    ans = sqrt(0.636619772 / ax) * (cos(xx) * a1 - z * sin(xx) * a2);
    return ans;
}

double j1(double x) {
    double ax = fabs(x), y, z, ans, xx, a1, a2;
    if (ax < 8.0) {
        y = x * x;
        a1 = x * (72362614232.0 + y * (-7895059235.0 + y * (242396853.1 + y * (-2972611.439 + y * (15704.48260 + y * (-30.16036606))))));
        a2 = 144725228442.0 + y * (2300535178.0 + y * (18583304.74 + y * (99447.43394 + y * (376.9991397 + y))));
        return a1 / a2;
    }
    z = 8.0 / ax; y = z * z; xx = ax - 2.356194491;
    a1 = 1.0 + y * (0.183105e-2 + y * (-0.3516396496e-4 + y * (0.2457520174e-5 + y * (-0.240337019e-6))));
    a2 = 0.04687499995 + y * (-0.2002690873e-3 + y * (0.8449199096e-5 + y * (-0.88228987e-6 + y * 0.105787412e-6)));
    ans = sqrt(0.636619772 / ax) * (cos(xx) * a1 - z * sin(xx) * a2);
    return x < 0 ? -ans : ans;
}

double jn(int n, double x) {
    if (n < 0) return __builtin_nan("");
    if (n == 0) return j0(x);
    if (n == 1) return j1(x);
    double ax = fabs(x), ans, tox, bjm, bj, bjp, sum;
    int j, m, jsum;
    if (ax == 0.0) return 0.0;
    if (ax > (double)n) {                                   /* upward recurrence */
        tox = 2.0 / ax; bjm = j0(ax); bj = j1(ax);
        for (j = 1; j < n; j++) { bjp = j * tox * bj - bjm; bjm = bj; bj = bjp; }
        ans = bj;
    } else {                                                /* downward, normalised by the sum */
        tox = 2.0 / ax;
        m = 2 * ((n + (int)sqrt(BESS_ACC * n)) / 2);
        jsum = 0; bjp = ans = sum = 0.0; bj = 1.0;
        for (j = m; j > 0; j--) {
            bjm = j * tox * bj - bjp; bjp = bj; bj = bjm;
            if (fabs(bj) > BESS_BIGNO) { bj *= BESS_BIGNI; bjp *= BESS_BIGNI; ans *= BESS_BIGNI; sum *= BESS_BIGNI; }
            if (jsum) sum += bj;
            jsum = !jsum;
            if (j == n) ans = bjp;
        }
        sum = 2.0 * sum - bj;
        ans /= sum;
    }
    return x < 0.0 && (n & 1) ? -ans : ans;
}

double y0(double x) {
    double y, z, ans, xx, a1, a2;
    if (x <= 0) return x == 0 ? -__builtin_inf() : __builtin_nan("");
    if (x < 8.0) {
        y = x * x;
        a1 = -2957821389.0 + y * (7062834065.0 + y * (-512359803.6 + y * (10879881.29 + y * (-86327.92757 + y * 228.4622733))));
        a2 = 40076544269.0 + y * (745249964.8 + y * (7189466.438 + y * (47447.26470 + y * (226.1030244 + y))));
        return a1 / a2 + 0.636619772 * j0(x) * log(x);
    }
    z = 8.0 / x; y = z * z; xx = x - 0.785398164;
    a1 = 1.0 + y * (-0.1098628627e-2 + y * (0.2734510407e-4 + y * (-0.2073370639e-5 + y * 0.2093887211e-6)));
    a2 = -0.1562499995e-1 + y * (0.1430488765e-3 + y * (-0.6911147651e-5 + y * (0.7621095161e-6 + y * (-0.934935152e-7))));
    ans = sqrt(0.636619772 / x) * (sin(xx) * a1 + z * cos(xx) * a2);
    return ans;
}

double y1(double x) {
    double y, z, ans, xx, a1, a2;
    if (x <= 0) return x == 0 ? -__builtin_inf() : __builtin_nan("");
    if (x < 8.0) {
        y = x * x;
        a1 = x * (-0.4900604943e13 + y * (0.1275274390e13 + y * (-0.5153438139e11 + y * (0.7349264551e9 + y * (-0.4237922726e7 + y * 0.8511937935e4)))));
        a2 = 0.2499580570e14 + y * (0.4244419664e12 + y * (0.3733650367e10 + y * (0.2245904002e8 + y * (0.1020426050e6 + y * (0.3549632885e3 + y)))));
        return a1 / a2 + 0.636619772 * (j1(x) * log(x) - 1.0 / x);
    }
    z = 8.0 / x; y = z * z; xx = x - 2.356194491;
    a1 = 1.0 + y * (0.183105e-2 + y * (-0.3516396496e-4 + y * (0.2457520174e-5 + y * (-0.240337019e-6))));
    a2 = 0.04687499995 + y * (-0.2002690873e-3 + y * (0.8449199096e-5 + y * (-0.88228987e-6 + y * 0.105787412e-6)));
    ans = sqrt(0.636619772 / x) * (sin(xx) * a1 + z * cos(xx) * a2);
    return ans;
}

double yn(int n, double x) {
    if (n < 0 || x <= 0) return __builtin_nan("");
    if (n == 0) return y0(x);
    if (n == 1) return y1(x);
    double tox = 2.0 / x, by = y1(x), bym = y0(x), byp;
    for (int j = 1; j < n; j++) { byp = j * tox * by - bym; bym = by; by = byp; }
    return by;
}

/* ---- the libc calls of the same list */
void usleep(uint32_t us) { Sleep((us + 999) / 1000); }
int chdir(const char* p) {
    uint16_t* wp = rt_wpath(p);
    if (!wp) { rt_errno = 22; return -1; }
    int ok = SetCurrentDirectoryW(wp);
    win_hfree(wp);
    if (!ok) { rt_errno = rt_errno_of(GetLastError()); return -1; }
    return 0;
}
int64_t lseek(int fd, int64_t off, int whence) { return lxl_seek(fd, off, whence); }
int posix_memalign(void** out, size_t align, size_t n) {
    (void)align;
    void* p = malloc(n ? n : 1);
    if (!p) return 12;
    *out = p;
    return 0;
}
uint32_t getgid(void) { return 1000; }
uint32_t getegid(void) { return 1000; }
int getrandom(void* buf, size_t n, uint32_t flags) { (void)flags; return SystemFunction036(buf, (uint32_t)n) ? (int)n : -1; }
int getrlimit(int res, int64_t* lim) { (void)res; if (lim) { lim[0] = -1; lim[1] = -1; } return 0; }
int setrlimit(int res, const int64_t* lim) { (void)res; (void)lim; return 0; }
int kill(int pid, int sig) {
    if (sig == 0) {
        if (pid <= 0) { rt_errno = 3; return -1; }
        void* h = OpenProcess(0x1000u /* PROCESS_QUERY_LIMITED_INFORMATION */, 0, (uint32_t)pid);
        if (!h) {
            uint32_t e = GetLastError();
            if (e == 5) return 0;
            rt_errno = 3;
            return -1;
        }
        uint32_t code = 0;
        int alive = GetExitCodeProcess(h, &code) && code == 259u /* STILL_ACTIVE */;
        CloseHandle(h);
        if (alive) return 0;
        rt_errno = 3;
        return -1;
    }
    int64_t r = lxllib_proc_kill(pid, sig);
    if (r < 0) { rt_errno = (int)(-r); return -1; }
    return 0;
}
void* getpwent(void) { return 0; }
void setpwent(void) {}
void endpwent(void) {}

/* ---- the terminal in raw mode (lib/term.lxl): a termios is laid out as glibc's, its flags
   applied to the console's input and output modes */
#define RT_TTY_LFLAG 12
#define RT_ICANON 0x0002
#define RT_ECHO 0x0008
#define RT_ENABLE_PROCESSED_INPUT_W        0x0001
#define RT_ENABLE_LINE_INPUT_W             0x0002
#define RT_ENABLE_ECHO_INPUT_W             0x0004
#define RT_ENABLE_WINDOW_INPUT_W           0x0008
#define RT_ENABLE_QUICK_EDIT_MODE_W        0x0040
#define RT_ENABLE_EXTENDED_FLAGS_W         0x0080
#define RT_ENABLE_VIRTUAL_TERMINAL_INPUT_W 0x0200
#define RT_ENABLE_PROCESSED_OUTPUT_W       0x0001
#define RT_ENABLE_VIRTUAL_TERMINAL_OUT_W   0x0004
#define RT_DISABLE_NL_AUTO_RETURN_W        0x0008
static int rt_tty_saved, rt_tty_out_saved;
static uint32_t rt_tty_mode, rt_tty_out_mode;
int tcgetattr(int fd, uint8_t* t) {
    (void)fd;
    if (!t) return -1;
    memset(t, 0, 64);
    uint32_t lflag = RT_ICANON | RT_ECHO;
    memcpy(t + RT_TTY_LFLAG, &lflag, 4);
    return 0;
}
int tcsetattr(int fd, int how, const uint8_t* t) {
    (void)fd; (void)how;
    if (!t) return -1;
    void* h = GetStdHandle(STD_INPUT_HANDLE);
    void* ho = GetStdHandle(STD_OUTPUT_HANDLE);
    uint32_t lflag = 0;
    memcpy(&lflag, t + RT_TTY_LFLAG, 4);
    if (!rt_tty_saved && h && h != INVALID_HANDLE && GetConsoleMode(h, &rt_tty_mode)) rt_tty_saved = 1;
    if (!rt_tty_out_saved && ho && ho != INVALID_HANDLE && GetConsoleMode(ho, &rt_tty_out_mode)) rt_tty_out_saved = 1;
    if ((lflag & RT_ICANON) == 0) {
        SetConsoleOutputCP(CP_UTF8);
        SetConsoleCP(CP_UTF8);
        if (rt_tty_saved) {
            uint32_t mode = (rt_tty_mode & ~(RT_ENABLE_LINE_INPUT_W | RT_ENABLE_ECHO_INPUT_W | RT_ENABLE_PROCESSED_INPUT_W | RT_ENABLE_QUICK_EDIT_MODE_W))
                            | RT_ENABLE_VIRTUAL_TERMINAL_INPUT_W | RT_ENABLE_WINDOW_INPUT_W | RT_ENABLE_EXTENDED_FLAGS_W;
            if (!SetConsoleMode(h, mode)) {
                mode = (rt_tty_mode & ~(RT_ENABLE_LINE_INPUT_W | RT_ENABLE_ECHO_INPUT_W | RT_ENABLE_PROCESSED_INPUT_W))
                       | RT_ENABLE_VIRTUAL_TERMINAL_INPUT_W;
                SetConsoleMode(h, mode);
            }
        }
        if (rt_tty_out_saved) {
            uint32_t om = rt_tty_out_mode | RT_ENABLE_PROCESSED_OUTPUT_W | RT_ENABLE_VIRTUAL_TERMINAL_OUT_W | RT_DISABLE_NL_AUTO_RETURN_W;
            if (!SetConsoleMode(ho, om)) {
                SetConsoleMode(ho, rt_tty_out_mode | RT_ENABLE_PROCESSED_OUTPUT_W | RT_ENABLE_VIRTUAL_TERMINAL_OUT_W);
            }
        }
    } else {
        if (rt_tty_saved) SetConsoleMode(h, rt_tty_mode);
        if (rt_tty_out_saved) SetConsoleMode(ho, rt_tty_out_mode);
    }
    return 0;
}
void cfmakeraw(uint8_t* t) {
    if (!t) return;
    uint32_t lflag = 0;
    memcpy(&lflag, t + RT_TTY_LFLAG, 4);
    lflag &= ~(RT_ICANON | RT_ECHO);
    memcpy(t + RT_TTY_LFLAG, &lflag, 4);
}

/* ------------------------------------------------------------ zlib and zstd (lib/zlib.lxl, lib/zstd.lxl)
   Not part of Windows: the calls are resolved from zlib1.dll or zstd.dll when the system has one,
   and fail (a zlib error, or an error code) when it does not. */

static void* rt_zlib_mod;
static int rt_zlib_tried;
static void* rt_zlib(const char* name) {
    if (!rt_zlib_tried) {
        rt_zlib_tried = 1;
        rt_zlib_mod = LoadLibraryA("zlib1.dll");
        if (!rt_zlib_mod) rt_zlib_mod = LoadLibraryA("zlib.dll");
    }
    return rt_zlib_mod ? (void*)GetProcAddress(rt_zlib_mod, name) : 0;
}
static void* rt_zstd_mod;
static int rt_zstd_tried;
static void* rt_zstd(const char* name) {
    if (!rt_zstd_tried) {
        rt_zstd_tried = 1;
        rt_zstd_mod = LoadLibraryA("zstd.dll");
        if (!rt_zstd_mod) rt_zstd_mod = LoadLibraryA("libzstd.dll");
    }
    return rt_zstd_mod ? (void*)GetProcAddress(rt_zstd_mod, name) : 0;
}

#define ZFN(ret, name, params, args, fail) \
    ret name params {                      \
        typedef ret (*fn_t) params;        \
        fn_t f = (fn_t)rt_zlib(#name);     \
        if (!f) return fail;               \
        return f args;                     \
    }
#define ZSTDFN(ret, name, params, args, fail) \
    ret name params {                         \
        typedef ret (*fn_t) params;           \
        fn_t f = (fn_t)rt_zstd(#name);        \
        if (!f) return fail;                  \
        return f args;                        \
    }

ZFN(const char*, zlibVersion, (void), (), "unavailable")
ZFN(int32_t, deflateInit2_, (void* s, int32_t lvl, int32_t method, int32_t wb, int32_t ml, int32_t st, const char* v, int32_t ss), (s, lvl, method, wb, ml, st, v, ss), -3)
ZFN(int32_t, deflate, (void* s, int32_t flush), (s, flush), -3)
ZFN(int32_t, deflateEnd, (void* s), (s), -3)
ZFN(int32_t, inflateInit2_, (void* s, int32_t wb, const char* v, int32_t ss), (s, wb, v, ss), -3)
ZFN(int32_t, inflate, (void* s, int32_t flush), (s, flush), -3)
ZFN(int32_t, inflateReset, (void* s), (s), -3)
ZFN(int32_t, inflateEnd, (void* s), (s), -3)
ZFN(uint64_t, crc32, (uint64_t crc, const uint8_t* b, uint32_t n), (crc, b, n), 0)
ZFN(uint64_t, adler32, (uint64_t a, const uint8_t* b, uint32_t n), (a, b, n), 0)

ZSTDFN(uint32_t, ZSTD_versionNumber, (void), (), 0)
ZSTDFN(uint32_t, ZSTD_isError, (uint64_t c), (c), 1)
ZSTDFN(const char*, ZSTD_getErrorName, (uint64_t c), (c), "zstd: unavailable")
ZSTDFN(uint64_t, ZSTD_compressBound, (int64_t n), (n), 0)
ZSTDFN(int32_t, ZSTD_minCLevel, (void), (), 0)
ZSTDFN(int32_t, ZSTD_maxCLevel, (void), (), 0)
ZSTDFN(int32_t, ZSTD_defaultCLevel, (void), (), 0)
ZSTDFN(void*, ZSTD_createCCtx, (void), (), 0)
ZSTDFN(uint64_t, ZSTD_freeCCtx, (void* c), (c), 0)
ZSTDFN(uint64_t, ZSTD_CCtx_reset, (void* c, int32_t what), (c, what), 0)
ZSTDFN(uint64_t, ZSTD_CCtx_setParameter, (void* c, int32_t p, int32_t v), (c, p, v), 0)
ZSTDFN(uint64_t, ZSTD_compressCCtx, (void* c, void* dst, int64_t cap, const void* src, int64_t n, int32_t lvl), (c, dst, cap, src, n, lvl), 1)
ZSTDFN(uint64_t, ZSTD_compress, (void* dst, int64_t cap, const void* src, int64_t n, int32_t lvl), (dst, cap, src, n, lvl), 1)
ZSTDFN(uint64_t, ZSTD_compressStream2, (void* c, void* out, void* in, int32_t end), (c, out, in, end), 1)
ZSTDFN(uint64_t, ZSTD_CStreamOutSize, (void), (), 0)
ZSTDFN(void*, ZSTD_createDCtx, (void), (), 0)
ZSTDFN(uint64_t, ZSTD_freeDCtx, (void* d), (d), 0)
ZSTDFN(uint64_t, ZSTD_DCtx_reset, (void* d, int32_t what), (d, what), 0)
ZSTDFN(uint64_t, ZSTD_decompressStream, (void* d, void* out, void* in), (d, out, in), 1)
ZSTDFN(uint64_t, ZSTD_DStreamOutSize, (void), (), 0)
ZSTDFN(void*, ZSTD_createCDict, (const void* d, int64_t n, int32_t lvl), (d, n, lvl), 0)
ZSTDFN(void*, ZSTD_createDDict, (const void* d, int64_t n), (d, n), 0)
ZSTDFN(uint64_t, ZSTD_compress_usingCDict, (void* c, void* dst, int64_t cap, const void* src, int64_t n, void* cd), (c, dst, cap, src, n, cd), 1)
ZSTDFN(uint64_t, ZSTD_decompress_usingDDict, (void* d, void* dst, int64_t cap, const void* src, int64_t n, void* dd), (d, dst, cap, src, n, dd), 1)
ZSTDFN(uint64_t, ZSTD_decompress, (void* dst, int64_t cap, const void* src, int64_t n), (dst, cap, src, n), 1)
ZSTDFN(uint64_t, ZSTD_getDictID_fromFrame, (const void* src, int64_t n), (src, n), 0)
ZSTDFN(uint32_t, ZDICT_getDictID, (const void* d, int64_t n), (d, n), 0)
ZSTDFN(uint32_t, ZDICT_isError, (uint64_t c), (c), 1)

/* ioctl: the terminal size only (lib/term.lxl), using the actual console window size */
int ioctl(int fd, uint64_t req, void* arg) {
    (void)fd;
    if (req == 0x5413 && arg) {                      /* TIOCGWINSZ */
        int cols = 0, rows = 0;
        rt_winch_size(&cols, &rows);
        if (cols <= 0 || rows <= 0) { rt_errno = 25; return -1; }
        uint16_t w[4] = {(uint16_t)rows, (uint16_t)cols, 0, 0};
        memcpy(arg, w, sizeof w);
        return 0;
    }
    rt_errno = 25;                                    /* ENOTTY */
    return -1;
}

/* raw read/write on a descriptor (lib/term.lxl's escapes): the runtime's own descriptor table */
int64_t write(int fd, const void* b, int64_t n) { return lxllib_write(fd, b, n); }
int64_t read(int fd, void* b, int64_t n) {
    int64_t r = lxl_read(fd, b, n);
    return r < 0 ? -1 : r;
}

/* inotify (lib/fs.lxl's watch): no directory notifications yet, so a watch cannot be made */
int inotify_init1(int flags) { (void)flags; rt_errno = 38; return -1; }      /* ENOSYS */
int inotify_add_watch(int fd, const char* path, uint32_t mask) { (void)fd; (void)path; (void)mask; rt_errno = 38; return -1; }
int inotify_rm_watch(int fd, int wd) { (void)fd; (void)wd; rt_errno = 38; return -1; }

/* Windows system root store ("ROOT"): writes [u32_le len + DER bytes] records into dst
   when cap allows and returns total bytes needed (>= 0), or -errno if crypt32 is unavailable. */
typedef struct {
    uint32_t dwCertEncodingType;
    const uint8_t* pbCertEncoded;
    uint32_t cbCertEncoded;
    void* pCertInfo;
    void* hCertStore;
} rt_cert_ctx;

int64_t lxllib_win_root_certs(uint8_t* dst, int64_t cap) {
    if (cap < 0) return -22;
    typedef void* (WINAPI* rt_cert_open_fn)(void*, const uint16_t*);
    typedef const rt_cert_ctx* (WINAPI* rt_cert_enum_fn)(void*, const rt_cert_ctx*);
    typedef const rt_cert_ctx* (WINAPI* rt_cert_find_fn)(void*, uint32_t, uint32_t, uint32_t, const void*, const rt_cert_ctx*);
    typedef int32_t (WINAPI* rt_cert_free_fn)(const rt_cert_ctx*);
    typedef int32_t (WINAPI* rt_cert_close_fn)(void*, uint32_t);
    typedef int32_t (WINAPI* rt_cert_get_prop_fn)(const rt_cert_ctx*, uint32_t, void*, uint32_t*);
    typedef int32_t (WINAPI* rt_cert_get_eku_fn)(const rt_cert_ctx*, uint32_t, void*, uint32_t*);
    typedef struct { uint32_t cUsageIdentifier; const char** rgpszUsageIdentifier; } rt_ctl_usage;
    /* LOAD_LIBRARY_SEARCH_SYSTEM32 (0x800) prevents DLL search-order hijacking */
    void* c32 = LoadLibraryExA("crypt32.dll", 0, 0x00000800u);
    if (!c32) {
        char sysdir[512];
        uint32_t sl = GetSystemDirectoryA(sysdir, (uint32_t)(sizeof(sysdir) - 16));
        if (sl > 0 && sl < sizeof(sysdir) - 16) {
            static const char suffix[] = "\\crypt32.dll";
            for (uint32_t i = 0; i < sizeof(suffix); i++) sysdir[sl + i] = suffix[i];
            c32 = LoadLibraryA(sysdir);
        }
    }
    if (!c32) return -2;
    rt_cert_open_fn pOpen = (rt_cert_open_fn)(void*)GetProcAddress(c32, "CertOpenSystemStoreW");
    rt_cert_enum_fn pEnum = (rt_cert_enum_fn)(void*)GetProcAddress(c32, "CertEnumCertificatesInStore");
    rt_cert_find_fn pFind = (rt_cert_find_fn)(void*)GetProcAddress(c32, "CertFindCertificateInStore");
    rt_cert_free_fn pFree = (rt_cert_free_fn)(void*)GetProcAddress(c32, "CertFreeCertificateContext");
    rt_cert_close_fn pClose = (rt_cert_close_fn)(void*)GetProcAddress(c32, "CertCloseStore");
    rt_cert_get_prop_fn pGetProp = (rt_cert_get_prop_fn)(void*)GetProcAddress(c32, "CertGetCertificateContextProperty");
    rt_cert_get_eku_fn pGetEku = (rt_cert_get_eku_fn)(void*)GetProcAddress(c32, "CertGetEnhancedKeyUsage");
    if (!pOpen || !pEnum || !pClose) { FreeLibrary(c32); return -2; }
    static const uint16_t root_name[5] = {'R', 'O', 'O', 'T', 0};
    static const uint16_t dis_name[11] = {'D', 'i', 's', 'a', 'l', 'l', 'o', 'w', 'e', 'd', 0};
    void* store = pOpen(0, root_name);
    if (!store) { FreeLibrary(c32); return -2; }
    void* dis_store = pOpen(0, dis_name);
    int64_t need = 0;
    const rt_cert_ctx* ctx = 0;
    while ((ctx = pEnum(store, ctx)) != 0) {
        if ((ctx->dwCertEncodingType & 1u) == 0 || !ctx->pbCertEncoded || ctx->cbCertEncoded == 0) continue;
        /* Skip roots present in the Windows Disallowed store (CERT_FIND_EXISTING = 0x000D0000). */
        if (dis_store && pFind) {
            const rt_cert_ctx* hit = pFind(dis_store, 1u, 0, 0x000D0000u, ctx, 0);
            if (hit) {
                if (pFree) pFree(hit);
                continue;
            }
        }
        /* Skip roots carrying CERT_DISALLOWED_FILETIME_PROP_ID (104). */
        if (pGetProp) {
            uint8_t ft[8];
            uint32_t ft_len = 8;
            if (pGetProp(ctx, 104u, ft, &ft_len)) continue;
        }
        /* Respect Windows CTL root EKU restrictions (CERT_FIND_PROP_ONLY_ENHKEY_USAGE_FLAG = 4). */
        if (pGetEku) {
            uint32_t cb = 0;
            if (pGetEku(ctx, 4u, 0, &cb) && cb >= sizeof(rt_ctl_usage) && cb <= 8192u) {
                uint8_t eku_buf[8192];
                if (pGetEku(ctx, 4u, eku_buf, &cb)) {
                    const rt_ctl_usage* u = (const rt_ctl_usage*)eku_buf;
                    if (u->cUsageIdentifier == 0) {
                        /* Empty EKU property (with GetLastError != CRYPT_E_NOT_FOUND 0x80092004) disables all usages. */
                        if (GetLastError() != 0x80092004u) continue;
                    } else {
                        int ok_tls = 0;
                        static const char srv_oid[] = "1.3.6.1.5.5.7.3.1";
                        for (uint32_t i = 0; i < u->cUsageIdentifier; i++) {
                            const char* s = u->rgpszUsageIdentifier[i];
                            if (!s) continue;
                            uint32_t j = 0;
                            while (srv_oid[j] && s[j] == srv_oid[j]) j++;
                            if (srv_oid[j] == 0 && s[j] == 0) { ok_tls = 1; break; }
                        }
                        if (!ok_tls) continue;
                    }
                }
            }
        }
        uint32_t n = ctx->cbCertEncoded;
        int64_t entry = 4 + (int64_t)n;
        if (need > 0x7fffffffffffffffLL - entry) {
            if (pFree) pFree(ctx);
            if (dis_store) pClose(dis_store, 0);
            pClose(store, 0);
            FreeLibrary(c32);
            return -75;
        }
        if (dst && need + entry <= cap) {
            dst[need + 0] = (uint8_t)(n & 255u);
            dst[need + 1] = (uint8_t)((n >> 8) & 255u);
            dst[need + 2] = (uint8_t)((n >> 16) & 255u);
            dst[need + 3] = (uint8_t)((n >> 24) & 255u);
            for (uint32_t i = 0; i < n; i++) dst[need + 4 + (int64_t)i] = ctx->pbCertEncoded[i];
        }
        need += entry;
    }
    if (dis_store) pClose(dis_store, 0);
    pClose(store, 0);
    FreeLibrary(c32);
    return need;
}

/* the limit on open descriptors (lib/httpserver.lxl sizes its accept pool by it): Windows has no
   RLIMIT_NOFILE, so a fixed generous count */
int64_t lxllib_nofile(int64_t want) {
    (void)want;
    return RT_MAXFD - 64;                     /* the descriptor table is the limit, not the OS */
}

/* TCP_DEFER_ACCEPT (lib/net's listener pool): Windows has no equivalent, so a listener accepts
   as soon as the connection is made — the behaviour with the option off */
int64_t lxllib_net_defer(int64_t fd, int64_t secs) {
    (void)fd; (void)secs;
    return 0;
}
/* a spare descriptor (lib/net keeps one to test the limit): the null device */
int64_t lxllib_net_spare(void) {
    uint16_t* wp = rt_wpath("NUL");
    if (!wp) return -22;
    void* h = CreateFileW(wp, GENERIC_READ, 7, 0, OPEN_EXISTING, FILE_ATTR_NORMAL, 0);
    win_hfree(wp);
    if (h == INVALID_HANDLE) return -(int64_t)rt_errno_of(GetLastError());
    return rt_fd_new(h, RT_FD_FILE);
}
/* random bytes (lib/crypto_hash and lib/net): 0 on success, -errno on failure */
int64_t lxllib_random(uint8_t* b, int64_t n) {
    if (n < 0) return -22;
    int64_t k = 0;
    while (k < n) {
        int64_t rem = n - k;
        uint32_t chunk = rem > 0x7fffffffLL ? 0x7fffffffu : (uint32_t)rem;
        if (!SystemFunction036(b + k, chunk)) return -5;
        k += (int64_t)chunk;
    }
    return 0;
}

/* lib/udp.lxl calls these three by name with a descriptor, not a socket handle */
int setsockopt(int fd, int level, int name, const void* v, int n) {
    SOCKET s = rt_net_h(fd);
    if (!s) { rt_errno = 9; return -1; }
    if (rt_wsa_setsockopt(s, level, name, (const char*)v, n) != 0) { rt_errno = rt_wsa(WSAGetLastError()); return -1; }
    return 0;
}
int getsockopt(int fd, int level, int name, void* v, int* n) {
    SOCKET s = rt_net_h(fd);
    if (!s) { rt_errno = 9; return -1; }
    if (rt_wsa_getsockopt(s, level, name, (char*)v, n) != 0) { rt_errno = rt_wsa(WSAGetLastError()); return -1; }
    return 0;
}
int getsockname(int fd, void* sa, int* n) {
    SOCKET s = rt_net_h(fd);
    if (!s) { rt_errno = 9; return -1; }
    if (rt_wsa_getsockname(s, sa, n) != 0) { rt_errno = rt_wsa(WSAGetLastError()); return -1; }
    return 0;
}

/* lib/udp.lxl's datagrams, by descriptor */
WS2 int WINAPI rt_wsa_sendto(SOCKET s, const char* b, int n, int flags, const void* to, int tolen) __asm__("sendto");
WS2 int WINAPI rt_wsa_recvfrom(SOCKET s, char* b, int n, int flags, void* from, int* fromlen) __asm__("recvfrom");
int64_t sendto(int fd, const void* b, int64_t n, int flags, const void* to, int tolen) {
    SOCKET s = rt_net_h(fd);
    if (!s) { rt_errno = 9; return -1; }
    int r = rt_wsa_sendto(s, (const char*)b, (int)n, flags, to, tolen);
    if (r == WSA_SOCKET_ERROR) { rt_errno = rt_wsa(WSAGetLastError()); return -1; }
    return r;
}
int64_t recvfrom(int fd, void* b, int64_t n, int flags, void* from, int* fromlen) {
    SOCKET s = rt_net_h(fd);
    if (!s) { rt_errno = 9; return -1; }
    /* POSIX has MSG_TRUNC: the size of the whole datagram comes back though the buffer takes
       only its front. Winsock has no such flag - it refuses the call with WSAEMSGSIZE (10040)
       and keeps what fits - so the queued size is read first and reported in its place. */
    uint32_t avail = 0;
    int have = ioctlsocket(s, (int32_t)0x4004667F, &avail) == 0;     /* FIONREAD */
    int r = rt_wsa_recvfrom(s, (char*)b, (int)n, 0, from, fromlen);
    if (r == WSA_SOCKET_ERROR) {
        int e = WSAGetLastError();
        if (e == 10040 && have && avail > 0) { rt_errno = 0; return (int64_t)avail; }
        rt_errno = rt_wsa(e);
        return -1;
    }
    if (have && (uint32_t)r == (uint32_t)n && avail > (uint32_t)n) return (int64_t)avail;
    return r;
}

static void rt_udp_unpack_sa_win(const uint8_t* sa, int32_t* out) {
    uint16_t fam = *(const uint16_t*)sa;
    const int32_t* w = (const int32_t*)sa;
    if (fam == 2) {
        out[0] = w[0]; out[1] = w[1];
        out[2] = 0; out[3] = 0; out[4] = 0; out[5] = 0; out[6] = 0;
    } else if (fam == 23 || fam == 10) {
        if (w[2] == 0 && w[3] == 0 && w[4] == -65536) {
            out[0] = (w[0] & -65536) | 2;
            out[1] = w[5];
            out[2] = 0; out[3] = 0; out[4] = 0; out[5] = 0; out[6] = 0;
        } else {
            out[0] = (w[0] & -65536) | 10; out[1] = 0;
            out[2] = w[2]; out[3] = w[3]; out[4] = w[4]; out[5] = w[5]; out[6] = w[6];
        }
    } else {
        out[0] = 0; out[1] = 0; out[2] = 0; out[3] = 0; out[4] = 0; out[5] = 0; out[6] = 0;
    }
}
static int rt_udp_pack_sa_win(const int32_t* a, int64_t fam, int32_t* sa) {
    int af = a[0] & 0xffff;
    if (af == 2) {
        if (fam == 6) {
            sa[0] = (a[0] & -65536) | 23;
            sa[1] = 0; sa[2] = 0; sa[3] = 0;
            sa[4] = -65536; sa[5] = a[1]; sa[6] = 0;
            return 28;
        }
        sa[0] = a[0]; sa[1] = a[1]; sa[2] = 0; sa[3] = 0;
        return 16;
    }
    sa[0] = (a[0] & -65536) | 23; sa[1] = a[1]; sa[2] = a[2]; sa[3] = a[3];
    sa[4] = a[4]; sa[5] = a[5]; sa[6] = a[6];
    return 28;
}
int64_t lxllib_udp_recvmmsg(int64_t fd, uint8_t* bufs, int64_t stride, int64_t count, int64_t* sizes, int32_t* addrs) {
    int64_t n = 0;
    for (; n < count; n++) {
        uint8_t sa[32];
        int alen = 28;
        int64_t r = recvfrom((int)fd, bufs + n * stride, stride, 0x20, sa, &alen);
        if (r < 0) {
            int e = rt_errno;
            if (e == 11) break;
            if (e == 4) { n--; continue; }
            return n > 0 ? n : -e;
        }
        sizes[n] = r;
        rt_udp_unpack_sa_win(sa, addrs + n * 7);
    }
    return n;
}
int64_t lxllib_udp_sendmmsg(int64_t fd, const uint8_t* buf, const int64_t* offs, const int64_t* lens, const int32_t* addrs, int64_t fam, int64_t count) {
    int64_t n = 0;
    for (; n < count; n++) {
        int32_t sa[8];
        int salen = rt_udp_pack_sa_win(addrs + n * 7, fam, sa);
        int64_t r = sendto((int)fd, buf + offs[n], lens[n], 0x4000, sa, salen);
        if (r < 0) {
            int e = rt_errno;
            if (e == 11 || e == 105) break;
            if (e == 4) { n--; continue; }
            return n > 0 ? n : -e;
        }
    }
    return n;
}

/* mempcpy: memcpy that returns the end of the copy */
void* mempcpy(void* d, const void* s, size_t n) { return (char*)memcpy(d, s, n) + n; }

/* the string copies of the C library's surface */
char* strncpy(char* d, const char* s, size_t n) {
    size_t i = 0;
    for (; i < n && s[i]; i++) d[i] = s[i];
    for (; i < n; i++) d[i] = 0;
    return d;
}
char* strcpy(char* d, const char* s) { return memcpy(d, s, strlen(s) + 1); }
char* strcat(char* d, const char* s) { return strcpy(d + strlen(d), s); }
char* stpncpy(char* d, const char* s, size_t n) {
    size_t i = 0;
    for (; i < n && s[i]; i++) d[i] = s[i];
    char* end = d + i;
    for (; i < n; i++) d[i] = 0;
    return end;
}
char* strncat(char* d, const char* s, size_t n) {
    char* p = d + strlen(d);
    size_t i = 0;
    for (; i < n && s[i]; i++) p[i] = s[i];
    p[i] = 0;
    return d;
}


/* lib/udp.lxl's datagram sockets, by descriptor */
int socket(int af, int type, int protocol) {
    int e = rt_net_init();
    if (e < 0) { rt_errno = 22; return -1; }
    /* lib/udp.lxl passes the POSIX constants: SOCK_NONBLOCK and SOCK_CLOEXEC are flags in the
       type (Winsock takes size_the bare kind, and adopt sets non-blocking), and AF_INET6 is 10
       there and 23 here */
    int ty = type & 0xf;
    if (af == 10) af = 23;
    SOCKET s = rt_wsa_socket(af, ty, protocol);
    if (s == (SOCKET)WSA_SOCKET_ERROR) { rt_errno = rt_wsa(WSAGetLastError()); return -1; }
    int64_t fd = rt_net_adopt(s);
    if (fd < 0) { rt_errno = (int)-fd; return -1; }
    return (int)fd;
}
int bind(int fd, const void* sa, int n) {
    SOCKET s = rt_net_h(fd);
    if (!s) { rt_errno = 9; return -1; }
    if (rt_wsa_bind(s, sa, n) != 0) { rt_errno = rt_wsa(WSAGetLastError()); return -1; }
    return 0;
}
int connect(int fd, const void* sa, int n) {
    SOCKET s = rt_net_h(fd);
    if (!s) { rt_errno = 9; return -1; }
    if (rt_wsa_connect(s, sa, n) != 0) { rt_errno = rt_wsa(WSAGetLastError()); return -1; }
    return 0;
}
int64_t send(int fd, const void* b, int64_t n, int flags) {
    SOCKET s = rt_net_h(fd);
    if (!s) { rt_errno = 9; return -1; }
    int r = rt_wsa_send(s, (const char*)b, n > 0x7fffffffLL ? 0x7fffffff : (int)n, flags);
    if (r == WSA_SOCKET_ERROR) { rt_errno = rt_wsa(WSAGetLastError()); return -1; }
    return r;
}

/* task.workers around a fork (lib/proc.lxl): Windows starts children with CreateProcess, so a
   program may start one while other tasks and sockets exist; the window is just a check */
void lxllib_workers_begin(const char* w) { rt_nopark(w); }
void lxllib_workers_end(void) {}

/* task.workers' fork-based children: there is no fork on Windows (the process layer above starts
   children with CreateProcess), so forking reports ENOSYS, and waiting collects any child */
int64_t lxllib_proc_fork(void) { rt_errno = 38; return -38; }
int64_t lxllib_proc_wait(int64_t ms, int64_t* status) {
    int64_t end = ms < 0 ? -1 : ms;
    for (;;) {
        for (int i = 0; i < RT_MAXPROC; i++) {
            if (!rt_children[i].h) continue;
            if (WaitForSingleObject(rt_children[i].h, 0) != 0) continue;
            uint32_t code = 0;
            GetExitCodeProcess(rt_children[i].h, &code);
            CloseHandle(rt_children[i].h);
            int64_t pid = rt_children[i].pid;
            rt_children[i].h = 0;
            if (rt_children[i].job) { CloseHandle(rt_children[i].job); rt_children[i].job = 0; }
            *status = (int64_t)(code & 0xff) << 8;
            return pid;
        }
        if (end == 0) return 0;
        Sleep(5);
        if (end > 0) { end -= 5; if (end < 0) end = 0; }
        if (ms < 0) { if (rt_cur->deadline != RT_NEVER && rt_mono() >= rt_cur->deadline) return 3; }
    }
}

/* a console control event, as sent to the handler above (a program may raise one) */
DLLIMP int WINAPI rt_gen_ctrl_event(uint32_t ev, uint32_t group) __asm__("GenerateConsoleCtrlEvent");
int GenerateConsoleCtrlEvent(uint32_t ev, uint32_t group) { return rt_gen_ctrl_event(ev, group); }
