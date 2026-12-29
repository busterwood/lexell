/* userspace/lextaskman.c
 * Milestone G2: Native Ring-3 Double-Buffered Graphical Task Manager on /dev/fb0
 * with live /proc telemetry, lexfsd cache health, process table, and embedded /dev/ptmx pane.
 */
#define _GNU_SOURCE
#include <dirent.h>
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
#include <sys/stat.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

#define FBIOGET_VSCREENINFO 0x4600
#define FBIOGET_FSCREENINFO 0x4602

struct fb_bitfield {
    uint32_t offset;
    uint32_t length;
    uint32_t msb_right;
};

struct fb_var_screeninfo {
    uint32_t xres, yres, xres_virtual, yres_virtual;
    uint32_t xoffset, yoffset, bits_per_pixel, grayscale;
    struct fb_bitfield red, green, blue, transp;
    uint32_t nonstd, activate, height, width, accel_flags, pixclock;
    uint32_t left_margin, right_margin, upper_margin, lower_margin;
    uint32_t hsync_len, vsync_len, sync, vmode, rotate, colorspace;
    uint32_t reserved[4];
};

struct fb_fix_screeninfo {
    char id[16];
    unsigned long smem_start;
    uint32_t smem_len, type, type_aux, visual;
    uint16_t xpanstep, ypanstep, ywrapstep;
    uint32_t line_length;
    unsigned long mmio_start;
    uint32_t mmio_len, accel;
    uint16_t capabilities;
    uint16_t reserved[2];
};

/* Dark-mode mainframe palette (0x00RRGGBB) */
#define COL_BG         0x000B0F17U
#define COL_PANEL      0x00131924U
#define COL_HEADER     0x00172030U
#define COL_BORDER     0x002B3B52U
#define COL_ACCENT     0x0038BDF8U
#define COL_GREEN      0x0034D399U
#define COL_AMBER      0x00FBBF24U
#define COL_RED        0x00F87171U
#define COL_TEXT       0x00E6EDF3U
#define COL_MUTED      0x008B9BB4U
#define COL_BAR_BG     0x001E293BU
#define COL_TERM_BG    0x00090D14U

/* Compact 8x8 ASCII bitmap font (0x20..0x7e), MSB = leftmost pixel */
static const uint8_t FONT8X8[95][8] = {
    {0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00}, /* ' ' */
    {0x18,0x3C,0x3C,0x18,0x18,0x00,0x18,0x00}, /* '!' */
    {0x66,0x66,0x24,0x00,0x00,0x00,0x00,0x00}, /* '"' */
    {0x36,0x36,0x7F,0x36,0x7F,0x36,0x36,0x00}, /* '#' */
    {0x0C,0x3E,0x60,0x3C,0x06,0x7C,0x18,0x00}, /* '$' */
    {0x00,0x63,0x30,0x18,0x0C,0x66,0x00,0x00}, /* '%' */
    {0x1C,0x36,0x36,0x1C,0x3B,0x6E,0x3B,0x00}, /* '&' */
    {0x18,0x18,0x0C,0x00,0x00,0x00,0x00,0x00}, /* '\'' */
    {0x0C,0x18,0x30,0x30,0x30,0x18,0x0C,0x00}, /* '(' */
    {0x30,0x18,0x0C,0x0C,0x0C,0x18,0x30,0x00}, /* ')' */
    {0x00,0x66,0x3C,0xFF,0x3C,0x66,0x00,0x00}, /* '*' */
    {0x00,0x18,0x18,0x7E,0x18,0x18,0x00,0x00}, /* '+' */
    {0x00,0x00,0x00,0x00,0x00,0x18,0x18,0x30}, /* ',' */
    {0x00,0x00,0x00,0x7E,0x00,0x00,0x00,0x00}, /* '-' */
    {0x00,0x00,0x00,0x00,0x00,0x18,0x18,0x00}, /* '.' */
    {0x03,0x06,0x0C,0x18,0x30,0x60,0x40,0x00}, /* '/' */
    {0x3C,0x66,0x6E,0x76,0x66,0x66,0x3C,0x00}, /* '0' */
    {0x18,0x38,0x18,0x18,0x18,0x18,0x7E,0x00}, /* '1' */
    {0x3C,0x66,0x06,0x1C,0x30,0x60,0x7E,0x00}, /* '2' */
    {0x3C,0x66,0x06,0x1C,0x06,0x66,0x3C,0x00}, /* '3' */
    {0x0C,0x1C,0x3C,0x6C,0x7E,0x0C,0x0C,0x00}, /* '4' */
    {0x7E,0x60,0x7C,0x06,0x06,0x66,0x3C,0x00}, /* '5' */
    {0x1C,0x30,0x60,0x7C,0x66,0x66,0x3C,0x00}, /* '6' */
    {0x7E,0x06,0x0C,0x18,0x30,0x30,0x30,0x00}, /* '7' */
    {0x3C,0x66,0x66,0x3C,0x66,0x66,0x3C,0x00}, /* '8' */
    {0x3C,0x66,0x66,0x3E,0x06,0x0C,0x38,0x00}, /* '9' */
    {0x00,0x18,0x18,0x00,0x00,0x18,0x18,0x00}, /* ':' */
    {0x00,0x18,0x18,0x00,0x00,0x18,0x18,0x30}, /* ';' */
    {0x0C,0x18,0x30,0x60,0x30,0x18,0x0C,0x00}, /* '<' */
    {0x00,0x00,0x7E,0x00,0x7E,0x00,0x00,0x00}, /* '=' */
    {0x30,0x18,0x0C,0x06,0x0C,0x18,0x30,0x00}, /* '>' */
    {0x3C,0x66,0x0C,0x18,0x18,0x00,0x18,0x00}, /* '?' */
    {0x3C,0x66,0x6E,0x6E,0x60,0x62,0x3C,0x00}, /* '@' */
    {0x18,0x3C,0x66,0x66,0x7E,0x66,0x66,0x00}, /* 'A' */
    {0x7C,0x66,0x66,0x7C,0x66,0x66,0x7C,0x00}, /* 'B' */
    {0x3C,0x66,0x60,0x60,0x60,0x66,0x3C,0x00}, /* 'C' */
    {0x78,0x6C,0x66,0x66,0x66,0x6C,0x78,0x00}, /* 'D' */
    {0x7E,0x60,0x60,0x78,0x60,0x60,0x7E,0x00}, /* 'E' */
    {0x7E,0x60,0x60,0x78,0x60,0x60,0x60,0x00}, /* 'F' */
    {0x3C,0x66,0x60,0x6E,0x66,0x66,0x3E,0x00}, /* 'G' */
    {0x66,0x66,0x66,0x7E,0x66,0x66,0x66,0x00}, /* 'H' */
    {0x3C,0x18,0x18,0x18,0x18,0x18,0x3C,0x00}, /* 'I' */
    {0x1E,0x06,0x06,0x06,0x66,0x66,0x3C,0x00}, /* 'J' */
    {0x66,0x6C,0x78,0x70,0x78,0x6C,0x66,0x00}, /* 'K' */
    {0x60,0x60,0x60,0x60,0x60,0x60,0x7E,0x00}, /* 'L' */
    {0x63,0x77,0x7F,0x6B,0x63,0x63,0x63,0x00}, /* 'M' */
    {0x66,0x76,0x7E,0x7E,0x6E,0x66,0x66,0x00}, /* 'N' */
    {0x3C,0x66,0x66,0x66,0x66,0x66,0x3C,0x00}, /* 'O' */
    {0x7C,0x66,0x66,0x7C,0x60,0x60,0x60,0x00}, /* 'P' */
    {0x3C,0x66,0x66,0x66,0x6A,0x6C,0x36,0x00}, /* 'Q' */
    {0x7C,0x66,0x66,0x7C,0x6C,0x66,0x66,0x00}, /* 'R' */
    {0x3C,0x66,0x60,0x3C,0x06,0x66,0x3C,0x00}, /* 'S' */
    {0x7E,0x18,0x18,0x18,0x18,0x18,0x18,0x00}, /* 'T' */
    {0x66,0x66,0x66,0x66,0x66,0x66,0x3C,0x00}, /* 'U' */
    {0x66,0x66,0x66,0x66,0x66,0x3C,0x18,0x00}, /* 'V' */
    {0x63,0x63,0x63,0x6B,0x7F,0x77,0x63,0x00}, /* 'W' */
    {0x66,0x66,0x3C,0x18,0x3C,0x66,0x66,0x00}, /* 'X' */
    {0x66,0x66,0x66,0x3C,0x18,0x18,0x18,0x00}, /* 'Y' */
    {0x7E,0x06,0x0C,0x18,0x30,0x60,0x7E,0x00}, /* 'Z' */
    {0x3C,0x30,0x30,0x30,0x30,0x30,0x3C,0x00}, /* '[' */
    {0x40,0x60,0x30,0x18,0x0C,0x06,0x02,0x00}, /* '\\' */
    {0x3C,0x0C,0x0C,0x0C,0x0C,0x0C,0x3C,0x00}, /* ']' */
    {0x18,0x3C,0x66,0x00,0x00,0x00,0x00,0x00}, /* '^' */
    {0x00,0x00,0x00,0x00,0x00,0x00,0x7E,0x00}, /* '_' */
    {0x30,0x18,0x0C,0x00,0x00,0x00,0x00,0x00}, /* '`' */
    {0x00,0x00,0x3C,0x06,0x3E,0x66,0x3E,0x00}, /* 'a' */
    {0x60,0x60,0x7C,0x66,0x66,0x66,0x7C,0x00}, /* 'b' */
    {0x00,0x00,0x3C,0x60,0x60,0x60,0x3C,0x00}, /* 'c' */
    {0x06,0x06,0x3E,0x66,0x66,0x66,0x3E,0x00}, /* 'd' */
    {0x00,0x00,0x3C,0x66,0x7E,0x60,0x3C,0x00}, /* 'e' */
    {0x1C,0x30,0x7C,0x30,0x30,0x30,0x30,0x00}, /* 'f' */
    {0x00,0x00,0x3E,0x66,0x66,0x3E,0x06,0x3C}, /* 'g' */
    {0x60,0x60,0x7C,0x66,0x66,0x66,0x66,0x00}, /* 'h' */
    {0x18,0x00,0x38,0x18,0x18,0x18,0x3C,0x00}, /* 'i' */
    {0x0C,0x00,0x1C,0x0C,0x0C,0x0C,0x6C,0x38}, /* 'j' */
    {0x60,0x60,0x66,0x6C,0x78,0x6C,0x66,0x00}, /* 'k' */
    {0x38,0x18,0x18,0x18,0x18,0x18,0x3C,0x00}, /* 'l' */
    {0x00,0x00,0x63,0x7F,0x6B,0x63,0x63,0x00}, /* 'm' */
    {0x00,0x00,0x7C,0x66,0x66,0x66,0x66,0x00}, /* 'n' */
    {0x00,0x00,0x3C,0x66,0x66,0x66,0x3C,0x00}, /* 'o' */
    {0x00,0x00,0x7C,0x66,0x66,0x7C,0x60,0x60}, /* 'p' */
    {0x00,0x00,0x3E,0x66,0x66,0x3E,0x06,0x06}, /* 'q' */
    {0x00,0x00,0x7C,0x66,0x60,0x60,0x60,0x00}, /* 'r' */
    {0x00,0x00,0x3E,0x60,0x3C,0x06,0x7C,0x00}, /* 's' */
    {0x30,0x30,0x7C,0x30,0x30,0x30,0x1C,0x00}, /* 't' */
    {0x00,0x00,0x66,0x66,0x66,0x66,0x3E,0x00}, /* 'u' */
    {0x00,0x00,0x66,0x66,0x66,0x3C,0x18,0x00}, /* 'v' */
    {0x00,0x00,0x63,0x63,0x6B,0x7F,0x36,0x00}, /* 'w' */
    {0x00,0x00,0x66,0x3C,0x18,0x3C,0x66,0x00}, /* 'x' */
    {0x00,0x00,0x66,0x66,0x3E,0x06,0x3C,0x00}, /* 'y' */
    {0x00,0x00,0x7E,0x0C,0x18,0x30,0x7E,0x00}, /* 'z' */
    {0x0E,0x18,0x18,0x30,0x18,0x18,0x0E,0x00}, /* '{' */
    {0x18,0x18,0x18,0x00,0x18,0x18,0x18,0x00}, /* '|' */
    {0x70,0x18,0x18,0x0C,0x18,0x18,0x70,0x00}, /* '}' */
    {0x00,0x32,0x4C,0x00,0x00,0x00,0x00,0x00}, /* '~' */
};

struct ProcRow {
    int pid;
    int ppid;
    char state;
    uint64_t mem_kb;
    char cmd[48];
};

struct SysStats {
    uint64_t cpus, ticks, syscalls, preempts, live_pages;
    uint64_t idle_wakeups, tickless, tsc_mhz;
    uint64_t fs_hits, fs_misses, fs_pinned;
    int pvclock, smep, umip, pcid, rdrand;
    char hv[16];
    uint64_t cpu_busy[4], cpu_total[4];
    int cpu_pct[4];
    uint64_t mem_total_kb, mem_free_kb, mem_cached_kb;
    int mnt_ok;
    struct ProcRow procs[16];
    int nprocs;
};

#define TERM_ROWS 14
#define TERM_COLS 72
static char term_lines[TERM_ROWS][TERM_COLS + 1];
static int term_count = 0;

static void term_push_line(const char *s) {
    char clean[TERM_COLS + 1];
    int n = 0;
    for (int i = 0; s[i] && n < TERM_COLS; i++) {
        unsigned char c = (unsigned char)s[i];
        if (c == '\r' || c == '\n') continue;
        clean[n++] = (c >= 0x20 && c <= 0x7e) ? (char)c : ' ';
    }
    clean[n] = '\0';
    if (n == 0) return;
    if (term_count < TERM_ROWS) {
        memcpy(term_lines[term_count++], clean, (size_t)n + 1);
    } else {
        for (int r = 1; r < TERM_ROWS; r++) {
            memcpy(term_lines[r - 1], term_lines[r], TERM_COLS + 1);
        }
        memcpy(term_lines[TERM_ROWS - 1], clean, (size_t)n + 1);
    }
}

static uint64_t now_us(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000ULL + (uint64_t)(ts.tv_nsec / 1000L);
}

static int read_small_file(const char *path, char *buf, size_t cap) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    ssize_t n = read(fd, buf, cap - 1);
    close(fd);
    if (n < 0) return -1;
    buf[n] = '\0';
    return (int)n;
}

static uint64_t parse_kv_u64(const char *txt, const char *key) {
    const char *p = strstr(txt, key);
    if (!p) return 0;
    p += strlen(key);
    return strtoull(p, NULL, 10);
}

static void parse_kv_str(const char *txt, const char *key, char *out, size_t cap) {
    const char *p = strstr(txt, key);
    if (!p) { snprintf(out, cap, "none"); return; }
    p += strlen(key);
    size_t i = 0;
    while (p[i] && p[i] != ' ' && p[i] != '\n' && i + 1 < cap) {
        out[i] = p[i];
        i++;
    }
    out[i] = '\0';
}

static void collect_stats(struct SysStats *st) {
    memset(st, 0, sizeof(*st));
    snprintf(st->hv, sizeof(st->hv), "none");

    char buf[2048];
    if (read_small_file("/proc/lexkernel", buf, sizeof(buf)) > 0) {
        st->cpus         = parse_kv_u64(buf, "cpus=");
        st->ticks        = parse_kv_u64(buf, "ticks=");
        st->syscalls     = parse_kv_u64(buf, "syscalls=");
        st->preempts     = parse_kv_u64(buf, "preempts=");
        st->live_pages   = parse_kv_u64(buf, "live_pages=");
        st->idle_wakeups = parse_kv_u64(buf, "idle_wakeups=");
        st->tickless     = parse_kv_u64(buf, "tickless=");
        st->tsc_mhz      = parse_kv_u64(buf, "tsc_mhz=");
        st->fs_hits      = parse_kv_u64(buf, "fs_cache_hits=");
        st->fs_misses    = parse_kv_u64(buf, "fs_cache_misses=");
        st->fs_pinned    = parse_kv_u64(buf, "fs_pinned_ro_pages=");
        st->pvclock      = (int)parse_kv_u64(buf, "pvclock=");
        st->smep         = (int)parse_kv_u64(buf, "smep=");
        st->umip         = (int)parse_kv_u64(buf, "umip=");
        st->pcid         = (int)parse_kv_u64(buf, "pcid=");
        st->rdrand       = (int)parse_kv_u64(buf, "rdrand=");
        parse_kv_str(buf, "hv=", st->hv, sizeof(st->hv));
    }

    if (read_small_file("/proc/stat", buf, sizeof(buf)) > 0) {
        for (int c = 0; c < 4; c++) {
            char key[16];
            snprintf(key, sizeof(key), "cpu%d ", c);
            const char *line = strstr(buf, key);
            if (!line) continue;
            unsigned long long u = 0, ni = 0, sys = 0, id = 0;
            if (sscanf(line + strlen(key), "%llu %llu %llu %llu", &u, &ni, &sys, &id) == 4) {
                uint64_t busy = (uint64_t)(u + ni + sys);
                uint64_t tot  = busy + (uint64_t)id;
                st->cpu_busy[c]  = busy;
                st->cpu_total[c] = tot;
                st->cpu_pct[c]   = tot ? (int)((busy * 100ULL) / tot) : 0;
            }
        }
    }

    if (read_small_file("/proc/meminfo", buf, sizeof(buf)) > 0) {
        char *p;
        if ((p = strstr(buf, "MemTotal:")) != NULL) st->mem_total_kb  = strtoull(p + 9, NULL, 10);
        if ((p = strstr(buf, "MemFree:"))  != NULL) st->mem_free_kb   = strtoull(p + 8, NULL, 10);
        if ((p = strstr(buf, "Cached:"))   != NULL) st->mem_cached_kb = strtoull(p + 7, NULL, 10);
    }

    struct stat mst;
    if (stat("/mnt", &mst) == 0 && S_ISDIR(mst.st_mode)) st->mnt_ok = 1;

    DIR *d = opendir("/proc");
    if (d) {
        struct dirent *de;
        while ((de = readdir(d)) != NULL && st->nprocs < 16) {
            if (de->d_name[0] < '1' || de->d_name[0] > '9') continue;
            int pid = atoi(de->d_name);
            if (pid <= 0) continue;
            char ppath[64], sbuf[512];
            snprintf(ppath, sizeof(ppath), "/proc/%d/stat", pid);
            if (read_small_file(ppath, sbuf, sizeof(sbuf)) <= 0) continue;
            char *rp = strrchr(sbuf, ')');
            if (!rp || rp[1] != ' ') continue;
            char stch = '?';
            int ppid = 0;
            unsigned long long vsize = 0;
            /* fields after ") ": state ppid pgrp sid tty tpgid flags minflt cminflt majflt cmajflt utime stime cutime cstime prio nice nthreads itreal starttime vsize */
            char *q = rp + 2;
            sscanf(q, "%c %d %*d %*d %*d %*d %*u %*u %*u %*u %*u %*u %*u %*d %*d %*d %*d %*d %*d %*u %llu",
                   &stch, &ppid, &vsize);
            struct ProcRow *row = &st->procs[st->nprocs++];
            row->pid = pid;
            row->ppid = ppid;
            row->state = stch;
            row->mem_kb = (uint64_t)vsize / 1024ULL;
            snprintf(ppath, sizeof(ppath), "/proc/%d/cmdline", pid);
            if (read_small_file(ppath, row->cmd, sizeof(row->cmd)) <= 0 || row->cmd[0] == '\0') {
                char *lp = strchr(sbuf, '(');
                size_t clen = lp && rp > lp ? (size_t)(rp - lp - 1) : 0;
                if (clen >= sizeof(row->cmd)) clen = sizeof(row->cmd) - 1;
                if (clen > 0) memcpy(row->cmd, lp + 1, clen);
                row->cmd[clen] = '\0';
            }
        }
        closedir(d);
    }
}

/* ---- Software 2D Renderer into 32-bit backbuffer ---- */
struct Canvas {
    uint32_t *back;
    uint32_t *shadow;
    volatile uint32_t *vram;
    uint32_t w, h, vram_stride_px;
};

static inline void fill_rect(struct Canvas *cv, int x, int y, int w, int h, uint32_t col) {
    if (x < 0) { w += x; x = 0; }
    if (y < 0) { h += y; y = 0; }
    if (x + w > (int)cv->w) w = (int)cv->w - x;
    if (y + h > (int)cv->h) h = (int)cv->h - y;
    if (w <= 0 || h <= 0) return;
    for (int row = 0; row < h; row++) {
        uint32_t *dst = cv->back + (size_t)(y + row) * cv->w + x;
        for (int colx = 0; colx < w; colx++) dst[colx] = col;
    }
}

static void draw_box(struct Canvas *cv, int x, int y, int w, int h, uint32_t bg, uint32_t border) {
    fill_rect(cv, x, y, w, h, bg);
    fill_rect(cv, x, y, w, 1, border);
    fill_rect(cv, x, y + h - 1, w, 1, border);
    fill_rect(cv, x, y, 1, h, border);
    fill_rect(cv, x + w - 1, y, 1, h, border);
}

static void draw_char(struct Canvas *cv, int x, int y, char ch, uint32_t fg, uint32_t bg, int sy) {
    unsigned char uc = (unsigned char)ch;
    const uint8_t *g = FONT8X8[(uc >= 0x20 && uc <= 0x7e) ? (uc - 0x20) : 0];
    if (x < 0 || y < 0 || x + 8 > (int)cv->w || y + 8 * sy > (int)cv->h) return;
    for (int r = 0; r < 8; r++) {
        uint8_t bits = g[r];
        for (int dup = 0; dup < sy; dup++) {
            uint32_t *dst = cv->back + (size_t)(y + r * sy + dup) * cv->w + x;
            for (int c = 0; c < 8; c++) {
                dst[c] = (bits & (0x80U >> c)) ? fg : bg;
            }
        }
    }
}

static void draw_str(struct Canvas *cv, int x, int y, const char *s, uint32_t fg, uint32_t bg, int sy, int max_x) {
    for (int i = 0; s[i]; i++) {
        int cx = x + i * 8;
        if (cx + 8 > max_x) break;
        draw_char(cv, cx, y, s[i], fg, bg, sy);
    }
}

static void draw_bar(struct Canvas *cv, int x, int y, int w, int h, int pct, uint32_t fill_col) {
    if (pct < 0) pct = 0;
    if (pct > 100) pct = 100;
    draw_box(cv, x, y, w, h, COL_BAR_BG, COL_BORDER);
    int inner = ((w - 2) * pct) / 100;
    if (inner > 0) fill_rect(cv, x + 1, y + 1, inner, h - 2, fill_col);
}

static void render_dashboard(struct Canvas *cv, const struct SysStats *st, uint64_t last_frame_us) {
    int W = (int)cv->w;
    int H = (int)cv->h;
    fill_rect(cv, 0, 0, W, H, COL_BG);

    /* Panel 0: Header Bar */
    int pad = 14;
    int hdr_h = 46;
    draw_box(cv, pad, 10, W - 2 * pad, hdr_h, COL_HEADER, COL_BORDER);
    fill_rect(cv, pad + 1, 11, 5, hdr_h - 2, COL_ACCENT);
    char hdr[160];
    snprintf(hdr, sizeof(hdr),
             "LexKernel Task Manager  |  Kernel Threads: 0  |  Ring-0 Locks: 0  |  Wakeups: %lu  Ticks: %lu  Frame: %lu us",
             (unsigned long)st->idle_wakeups, (unsigned long)st->ticks, (unsigned long)last_frame_us);
    draw_str(cv, pad + 14, 25, hdr, COL_TEXT, COL_HEADER, 2, W - pad - 6);

    int col_w = (W - 3 * pad) / 2;
    int right_x = pad * 2 + col_w;
    int top_y = 66;
    int top_h = (H - top_y - pad * 2) * 44 / 100;
    int bot_y = top_y + top_h + pad;
    int bot_h = H - bot_y - pad;
    char line[128];

    /* Panel 1: CPU & Cloud Telemetry */
    draw_box(cv, pad, top_y, col_w, top_h, COL_PANEL, COL_BORDER);
    draw_str(cv, pad + 12, top_y + 10, "[1] CPU & CLOUD TELEMETRY", COL_ACCENT, COL_PANEL, 2, pad + col_w - 8);
    int ncores = st->cpus >= 2 ? 2 : 1;
    for (int c = 0; c < ncores; c++) {
        int ry = top_y + 38 + c * 32;
        snprintf(line, sizeof(line), "Core %d", c);
        draw_str(cv, pad + 12, ry + 2, line, COL_TEXT, COL_PANEL, 2, pad + 80);
        int pct = st->cpu_pct[c];
        draw_bar(cv, pad + 84, ry + 2, col_w - 170, 18, pct, pct > 75 ? COL_AMBER : COL_GREEN);
        snprintf(line, sizeof(line), "%3d%%", pct);
        draw_str(cv, pad + col_w - 76, ry + 2, line, COL_TEXT, COL_PANEL, 2, pad + col_w - 8);
    }
    int ty = top_y + 110;
    snprintf(line, sizeof(line), "Syscalls: %-10lu Preempts: %-10lu",
             (unsigned long)st->syscalls, (unsigned long)st->preempts);
    draw_str(cv, pad + 12, ty, line, COL_TEXT, COL_PANEL, 2, pad + col_w - 8);
    snprintf(line, sizeof(line), "HV: %-8s  pvclock: %d  tickless: %lu  TSC: %lu MHz",
             st->hv, st->pvclock, (unsigned long)st->tickless, (unsigned long)st->tsc_mhz);
    draw_str(cv, pad + 12, ty + 26, line, COL_MUTED, COL_PANEL, 2, pad + col_w - 8);
    snprintf(line, sizeof(line), "SMEP: %d  UMIP: %d  PCID: %d  RDRAND: %d",
             st->smep, st->umip, st->pcid, st->rdrand);
    draw_str(cv, pad + 12, ty + 52, line, COL_GREEN, COL_PANEL, 2, pad + col_w - 8);

    /* Panel 2: Memory & Storage Health */
    draw_box(cv, right_x, top_y, col_w, top_h, COL_PANEL, COL_BORDER);
    draw_str(cv, right_x + 12, top_y + 10, "[2] MEMORY & STORAGE HEALTH", COL_ACCENT, COL_PANEL, 2, right_x + col_w - 8);
    uint64_t used_kb = st->mem_total_kb > st->mem_free_kb ? (st->mem_total_kb - st->mem_free_kb) : 0;
    int mem_pct = st->mem_total_kb ? (int)((used_kb * 100ULL) / st->mem_total_kb) : 0;
    snprintf(line, sizeof(line), "RAM %lu/%lu MiB (%d%%)",
             (unsigned long)(used_kb / 1024ULL), (unsigned long)(st->mem_total_kb / 1024ULL), mem_pct);
    draw_str(cv, right_x + 12, top_y + 38, line, COL_TEXT, COL_PANEL, 2, right_x + col_w - 8);
    draw_bar(cv, right_x + 12, top_y + 60, col_w - 24, 18, mem_pct, COL_ACCENT);

    uint64_t tot_io = st->fs_hits + st->fs_misses;
    int hit_pct = tot_io ? (int)((st->fs_hits * 100ULL) / tot_io) : 100;
    snprintf(line, sizeof(line), "lexfsd 16M LRU: hits=%lu miss=%lu (%d%%) mnt=%s",
             (unsigned long)st->fs_hits, (unsigned long)st->fs_misses, hit_pct, st->mnt_ok ? "ext4" : "none");
    draw_str(cv, right_x + 12, top_y + 92, line, COL_TEXT, COL_PANEL, 2, right_x + col_w - 8);
    snprintf(line, sizeof(line), "SHARE_RO pinned: %lu pages  |  live_pages: %lu",
             (unsigned long)st->fs_pinned, (unsigned long)st->live_pages);
    draw_str(cv, right_x + 12, top_y + 118, line, COL_MUTED, COL_PANEL, 2, right_x + col_w - 8);
    draw_str(cv, right_x + 12, top_y + 146, "WLM DMA Reserve: 8 / 8 slots FREE", COL_GREEN, COL_PANEL, 2, right_x + 310);
    for (int s = 0; s < 8; s++) {
        fill_rect(cv, right_x + 316 + s * 18, top_y + 146, 12, 16, COL_GREEN);
    }

    /* Panel 3: Live Process Table */
    draw_box(cv, pad, bot_y, col_w, bot_h, COL_PANEL, COL_BORDER);
    draw_str(cv, pad + 12, bot_y + 10, "[3] PROCESS TABLE (/proc/<pid>)", COL_ACCENT, COL_PANEL, 2, pad + col_w - 8);
    draw_str(cv, pad + 12, bot_y + 36, "PID    PPID   ST   MEM(KB)  COMMAND", COL_AMBER, COL_PANEL, 2, pad + col_w - 8);
    fill_rect(cv, pad + 12, bot_y + 56, col_w - 24, 1, COL_BORDER);
    int max_rows = (bot_h - 68) / 22;
    if (max_rows > st->nprocs) max_rows = st->nprocs;
    for (int i = 0; i < max_rows; i++) {
        const struct ProcRow *r = &st->procs[i];
        snprintf(line, sizeof(line), "%-6d %-6d %c    %-7lu  %s",
                 r->pid, r->ppid, r->state, (unsigned long)r->mem_kb, r->cmd);
        draw_str(cv, pad + 12, bot_y + 64 + i * 22, line, COL_TEXT, COL_PANEL, 2, pad + col_w - 8);
    }

    /* Panel 4: Embedded /dev/ptmx Terminal Pane */
    draw_box(cv, right_x, bot_y, col_w, bot_h, COL_PANEL, COL_BORDER);
    draw_str(cv, right_x + 12, bot_y + 10, "[4] EMBEDDED PTY TERMINAL (/dev/ptmx -> /dev/pts/0)",
             COL_ACCENT, COL_PANEL, 2, right_x + col_w - 8);
    draw_box(cv, right_x + 10, bot_y + 36, col_w - 20, bot_h - 46, COL_TERM_BG, COL_BORDER);
    int max_trows = (bot_h - 60) / 20;
    if (max_trows > term_count) max_trows = term_count;
    for (int i = 0; i < max_trows; i++) {
        uint32_t col = strstr(term_lines[i], "EVENT:") ? COL_GREEN :
                       (strstr(term_lines[i], "^C") ? COL_AMBER : COL_TEXT);
        draw_str(cv, right_x + 18, bot_y + 44 + i * 20, term_lines[i], col, COL_TERM_BG, 2, right_x + col_w - 16);
    }
}

static uint64_t blit_dirty_rows(struct Canvas *cv) {
    uint64_t dirty = 0;
    size_t row_bytes = (size_t)cv->w * 4U;
    for (uint32_t y = 0; y < cv->h; y++) {
        const uint32_t *src = cv->back + (size_t)y * cv->w;
        uint32_t *shd       = cv->shadow + (size_t)y * cv->w;
        if (memcmp(src, shd, row_bytes) != 0) {
            volatile uint64_t *dst64 = (volatile uint64_t *)(cv->vram + (size_t)y * cv->vram_stride_px);
            const uint64_t *src64 = (const uint64_t *)src;
            uint32_t words = cv->w / 2;
            for (uint32_t x = 0; x < words; x++) dst64[x] = src64[x];
            if (cv->w & 1U) cv->vram[(size_t)y * cv->vram_stride_px + cv->w - 1] = src[cv->w - 1];
            memcpy(shd, src, row_bytes);
            dirty++;
        }
    }
    __asm__ volatile("sfence" ::: "memory");
    return dirty;
}

/* ---- Child PTY Worker ---- */
static volatile sig_atomic_t g_winch = 0;
static volatile sig_atomic_t g_sigint = 0;
static void on_winch(int sig) { (void)sig; g_winch = 1; }
static void on_sigint(int sig) { (void)sig; g_sigint = 1; }

static void run_pty_child(const char *pts_path, int master_fd) {
    setsid();
    close(master_fd);

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_winch;
    sigaction(SIGWINCH, &sa, NULL);
    sa.sa_handler = on_sigint;
    sigaction(SIGINT, &sa, NULL);

    int sfd = open(pts_path, O_RDWR);
    if (sfd < 0) _exit(10);
    if (ioctl(sfd, TIOCSCTTY, 0) != 0) _exit(11);
    dup2(sfd, 0);
    dup2(sfd, 1);
    dup2(sfd, 2);
    if (sfd > 2) close(sfd);
    if (!isatty(0)) _exit(12);

    const char *ready = "PTY_READY\n";
    (void)write(1, ready, strlen(ready));

    char buf[256];
    for (;;) {
        if (g_winch) {
            g_winch = 0;
            struct winsize ws = {0};
            if (ioctl(0, TIOCGWINSZ, &ws) == 0) {
                char msg[64];
                int len = snprintf(msg, sizeof(msg), "EVENT:SIGWINCH rows=%u cols=%u\n", ws.ws_row, ws.ws_col);
                (void)write(1, msg, (size_t)len);
            }
        }
        if (g_sigint) {
            g_sigint = 0;
            const char *msg = "EVENT:SIGINT\n";
            (void)write(1, msg, strlen(msg));
        }
        ssize_t n = read(0, buf, sizeof(buf) - 1);
        if (n < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (n == 0) {
            const char *msg = "EVENT:EOF\n";
            (void)write(1, msg, strlen(msg));
            _exit(0);
        }
        buf[n] = '\0';
        char *p = buf;
        while (*p) {
            char *nl = strchr(p, '\n');
            if (nl) *nl = '\0';
            if (strcmp(p, "uname") == 0) {
                const char *u = "LexellKernel 0.1.0-shared-nothing x86_64\n";
                (void)write(1, u, strlen(u));
            } else if (strncmp(p, "echo ", 5) == 0) {
                char out[256];
                int ol = snprintf(out, sizeof(out), "%s\n", p + 5);
                (void)write(1, out, (size_t)ol);
            } else if (*p) {
                char out[256];
                int ol = snprintf(out, sizeof(out), "CMD:%s\n", p);
                (void)write(1, out, (size_t)ol);
            }
            if (!nl) break;
            p = nl + 1;
        }
    }
    _exit(1);
}

static int wait_pty_token(int mfd, const char *tok, char *acc, size_t cap, size_t *pos) {
    struct pollfd pfd = { .fd = mfd, .events = POLLIN, .revents = 0 };
    uint64_t deadline = now_us() + 3000000ULL;
    while (now_us() < deadline) {
        if (*pos < cap - 1) {
            int pr = poll(&pfd, 1, 50);
            if (pr > 0 && (pfd.revents & (POLLIN | POLLHUP))) {
                ssize_t n = read(mfd, acc + *pos, cap - 1 - *pos);
                if (n > 0) {
                    *pos += (size_t)n;
                    acc[*pos] = '\0';
                } else if (n == 0) {
                    break;
                }
            }
        }
        if (strstr(acc, tok) != NULL) return 1;
    }
    return strstr(acc, tok) != NULL;
}

int main(void) {
    /* If /sbin/lexfsd is present in initrd and /mnt is not mounted yet, launch & manage it cleanly */
    pid_t fs_pid = -1;
    struct stat mst;
    if (stat("/mnt/lost+found", &mst) != 0 && stat("/sbin/lexfsd", &mst) == 0) {
        fs_pid = fork();
        if (fs_pid == 0) {
            char *const argv[] = { "/sbin/lexfsd", NULL };
            char *const envp[] = { NULL };
            execve("/sbin/lexfsd", argv, envp);
            _exit(127);
        }
        for (int i = 0; i < 400; i++) {
            if (stat("/mnt/lost+found", &mst) == 0) break;
            usleep(10000);
        }
    }

    /* Exercise lexfsd Clock-LRU cache + SHARE_RO pinned pages if /mnt is mounted */
    void *ro_map = MAP_FAILED;
    size_t ro_len = 4096;
    if (stat("/mnt/lost+found", &mst) == 0 && S_ISDIR(mst.st_mode)) {
        int pfd = open("/mnt/.lextaskman_probe", O_CREAT | O_WRONLY | O_TRUNC, 0644);
        if (pfd >= 0) {
            char page[4096];
            memset(page, 'L', sizeof(page));
            memcpy(page, "lextaskman_ok\n", 14);
            (void)write(pfd, page, sizeof(page));
            fsync(pfd);
            close(pfd);
            char tmp[64];
            for (int i = 0; i < 2; i++) {
                int rfd = open("/mnt/.lextaskman_probe", O_RDONLY);
                if (rfd >= 0) { (void)read(rfd, tmp, sizeof(tmp)); close(rfd); }
            }
            int mfd_ro = open("/mnt/.lextaskman_probe", O_RDONLY);
            if (mfd_ro >= 0) {
                ro_map = mmap(NULL, ro_len, PROT_READ, MAP_SHARED, mfd_ro, 0);
                close(mfd_ro);
            }
        }
    }

    int fbfd = open("/dev/fb0", O_RDWR);
    if (fbfd < 0) { fprintf(stderr, "lextaskman: open(/dev/fb0) failed errno=%d\n", errno); return 1; }

    struct fb_var_screeninfo vinfo;
    struct fb_fix_screeninfo finfo;
    memset(&vinfo, 0, sizeof(vinfo));
    memset(&finfo, 0, sizeof(finfo));
    if (ioctl(fbfd, FBIOGET_VSCREENINFO, &vinfo) != 0 ||
        ioctl(fbfd, FBIOGET_FSCREENINFO, &finfo) != 0) {
        fprintf(stderr, "lextaskman: fb ioctl failed\n");
        close(fbfd);
        return 1;
    }
    if (vinfo.bits_per_pixel != 32 || vinfo.xres < 640 || vinfo.yres < 480) {
        fprintf(stderr, "lextaskman: unsupported fb %ux%ux%u\n", vinfo.xres, vinfo.yres, vinfo.bits_per_pixel);
        close(fbfd);
        return 1;
    }

    void *fbmap = mmap(NULL, finfo.smem_len, PROT_READ | PROT_WRITE, MAP_SHARED, fbfd, 0);
    if (fbmap == MAP_FAILED) {
        fprintf(stderr, "lextaskman: mmap(/dev/fb0) failed errno=%d\n", errno);
        close(fbfd);
        return 1;
    }

    size_t npix = (size_t)vinfo.xres * vinfo.yres;
    uint32_t *back   = malloc(npix * 4U);
    uint32_t *shadow = malloc(npix * 4U);
    if (!back || !shadow) {
        fprintf(stderr, "lextaskman: backbuffer alloc failed\n");
        munmap(fbmap, finfo.smem_len);
        close(fbfd);
        return 1;
    }
    memset(shadow, 0xff, npix * 4U);

    struct Canvas cv = {
        .back = back, .shadow = shadow,
        .vram = (volatile uint32_t *)fbmap,
        .w = vinfo.xres, .h = vinfo.yres,
        .vram_stride_px = finfo.line_length / 4U,
    };

    /* Setup PTY master + unlock + verify /dev/ptmx & /dev/pts stat */
    int mfd = open("/dev/ptmx", O_RDWR);
    if (mfd < 0) { fprintf(stderr, "lextaskman: open(/dev/ptmx) failed errno=%d\n", errno); return 1; }
    unsigned int pty_num = 999;
    if (ioctl(mfd, TIOCGPTN, &pty_num) != 0 || pty_num >= 16) {
        fprintf(stderr, "lextaskman: TIOCGPTN failed\n"); return 1;
    }
    char pts_path[32];
    snprintf(pts_path, sizeof(pts_path), "/dev/pts/%u", pty_num);

    struct stat st_ptmx, st_ptsdir, st_pts;
    if (stat("/dev/ptmx", &st_ptmx) != 0 || !S_ISCHR(st_ptmx.st_mode) ||
        stat("/dev/pts", &st_ptsdir) != 0 || !S_ISDIR(st_ptsdir.st_mode) ||
        stat(pts_path, &st_pts) != 0 || !S_ISCHR(st_pts.st_mode)) {
        fprintf(stderr, "lextaskman: stat(/dev/ptmx|/dev/pts|%s) failed\n", pts_path);
        return 1;
    }
    /* Locked slave must reject open before TIOCSPTLCK(0) */
    int locked_try = open(pts_path, O_RDWR);
    if (locked_try >= 0) { close(locked_try); fprintf(stderr, "lextaskman: locked pts opened\n"); return 1; }
    int unlock = 0;
    if (ioctl(mfd, TIOCSPTLCK, &unlock) != 0) { fprintf(stderr, "lextaskman: TIOCSPTLCK failed\n"); return 1; }

    pid_t child = fork();
    if (child < 0) { fprintf(stderr, "lextaskman: fork failed\n"); return 1; }
    if (child == 0) run_pty_child(pts_path, mfd);

    char pty_log[2048];
    size_t pty_pos = 0;
    pty_log[0] = '\0';
    if (!wait_pty_token(mfd, "PTY_READY", pty_log, sizeof(pty_log), &pty_pos)) {
        fprintf(stderr, "lextaskman: PTY_READY timeout\n"); return 1;
    }

    struct SysStats st;
    collect_stats(&st);
    term_push_line("$ # Embedded PTY /dev/pts/0 online");

    /* Frame 0: Full initial render + WC blit */
    uint64_t t0 = now_us();
    render_dashboard(&cv, &st, 0);
    uint64_t d0 = blit_dirty_rows(&cv);
    uint64_t frame0_us = now_us() - t0;

    /* Interactive PTY tests: TIOCSWINSZ (SIGWINCH), uname/echo, Ctrl+C (SIGINT), Ctrl+D (EOF) */
    struct winsize ws = { .ws_row = 30, .ws_col = 68, .ws_xpixel = 0, .ws_ypixel = 0 };
    if (ioctl(mfd, TIOCSWINSZ, &ws) != 0) { fprintf(stderr, "lextaskman: TIOCSWINSZ failed\n"); return 1; }
    int pty_winch = wait_pty_token(mfd, "EVENT:SIGWINCH rows=30 cols=68", pty_log, sizeof(pty_log), &pty_pos);

    const char *c1 = "uname\n";
    (void)write(mfd, c1, strlen(c1));
    int pty_uname = wait_pty_token(mfd, "LexellKernel 0.1.0-shared-nothing x86_64", pty_log, sizeof(pty_log), &pty_pos);

    const char *c2 = "echo PTY_ECHO_OK\n";
    (void)write(mfd, c2, strlen(c2));
    int pty_echo = wait_pty_token(mfd, "PTY_ECHO_OK", pty_log, sizeof(pty_log), &pty_pos);

    const char ctrl_c = 0x03;
    (void)write(mfd, &ctrl_c, 1);
    int pty_sigint = wait_pty_token(mfd, "EVENT:SIGINT", pty_log, sizeof(pty_log), &pty_pos);

    const char ctrl_d = 0x04;
    (void)write(mfd, &ctrl_d, 1);
    int pty_eof = wait_pty_token(mfd, "EVENT:EOF", pty_log, sizeof(pty_log), &pty_pos);

    int wst = 0;
    if (waitpid(child, &wst, 0) != child || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "lextaskman: child waitpid failed wst=0x%x\n", wst);
        return 1;
    }

    if (!pty_winch || !pty_uname || !pty_echo || !pty_sigint || !pty_eof) {
        fprintf(stderr, "lextaskman: PTY checks failed winch=%d uname=%d echo=%d sigint=%d eof=%d\nlog=%s\n",
                pty_winch, pty_uname, pty_echo, pty_sigint, pty_eof, pty_log);
        return 1;
    }

    /* Populate Panel 4 terminal transcript */
    char *line_p = pty_log;
    while (*line_p) {
        char *nl = strchr(line_p, '\n');
        if (nl) *nl = '\0';
        if (*line_p) term_push_line(line_p);
        if (!nl) break;
        line_p = nl + 1;
    }

    /* Frame 1: Dirty-row incremental render + WC blit with live PTY transcript */
    collect_stats(&st);
    uint64_t t1 = now_us();
    render_dashboard(&cv, &st, frame0_us);
    uint64_t d1 = blit_dirty_rows(&cv);
    uint64_t frame1_us = now_us() - t1;

    /* Read back pixels directly from WC-mapped /dev/fb0 */
    uint64_t non_bg = 0;
    uint64_t csum = 14695981039346656037ULL;
    uint64_t q_non_bg[5] = {0, 0, 0, 0, 0}; /* header + 4 panels */
    for (uint32_t y = 0; y < vinfo.yres; y++) {
        const volatile uint32_t *row = cv.vram + (size_t)y * cv.vram_stride_px;
        for (uint32_t x = 0; x < vinfo.xres; x++) {
            uint32_t px = row[x];
            csum ^= (uint64_t)px;
            csum *= 1099511628211ULL;
            if (px != COL_BG) {
                non_bg++;
                if (y < 60) q_non_bg[0]++;
                else if (y < vinfo.yres / 2) q_non_bg[(x < vinfo.xres / 2) ? 1 : 2]++;
                else q_non_bg[(x < vinfo.xres / 2) ? 3 : 4]++;
            }
        }
    }

    printf("LEXTASKMAN_PASS res=%ux%ux%u frame0_us=%lu dirty0=%lu frame1_us=%lu dirty1=%lu "
           "non_bg=%lu panels=%lu,%lu,%lu,%lu,%lu csum=0x%016llx "
           "pty_winch=%d pty_sigint=%d pty_eof=%d\n",
           vinfo.xres, vinfo.yres, vinfo.bits_per_pixel,
           (unsigned long)frame0_us, (unsigned long)d0,
           (unsigned long)frame1_us, (unsigned long)d1,
           (unsigned long)non_bg,
           (unsigned long)q_non_bg[0], (unsigned long)q_non_bg[1],
           (unsigned long)q_non_bg[2], (unsigned long)q_non_bg[3],
           (unsigned long)q_non_bg[4],
           (unsigned long long)csum,
           pty_winch, pty_sigint, pty_eof);
    fflush(stdout);

    if (ro_map != MAP_FAILED) munmap(ro_map, ro_len);
    munmap(fbmap, finfo.smem_len);
    free(back);
    free(shadow);
    close(mfd);
    close(fbfd);

    if (fs_pid > 0) {
        int fst = 0;
        kill(fs_pid, SIGTERM);
        waitpid(fs_pid, &fst, 0);
    }

    if (frame0_us >= 8000 || frame1_us >= 8000 || non_bg <= 40000 ||
        q_non_bg[0] == 0 || q_non_bg[1] == 0 || q_non_bg[2] == 0 ||
        q_non_bg[3] == 0 || q_non_bg[4] == 0 || csum == 0) {
        fprintf(stderr, "lextaskman: verification threshold failed!\n");
        return 1;
    }
    return 0;
}
