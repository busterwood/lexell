/* host.c -- runs the simulator object: fresh zeroed memory for every case and seed,
 * then prints what the run left in it. No time, randomness or address reaches it:
 * the only clock is the one the world keeps in the control block. */
#define _GNU_SOURCE
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <ucontext.h>
#include <unistd.h>

#define ARENA      (0x1000000ULL + 3 * 0x2000000ULL)   /* world.lxl: NODE0_OFF + NODES * NODE_SPAN */
#define TRACE_OFF  0x1000
#define TRACE_CAP  4096

struct ctl {                                            /* world.lxl: Ctl */
    uint64_t case_idx, seed, op, status, hash, ticks, frames, drops, trace_next, msg_len, name_len, case_count;
    char msg[160], name[48];
    uint64_t tsc;                                       /* what the stack's RDTSC reads */
};
struct ent {                                            /* world.lxl: TraceEnt */
    uint32_t tick; uint8_t kind, src, dst, flags;
    uint32_t seq, ack, len, pad; uint64_t aux;
};

int64_t kernel_entry(int64_t base);

static uint8_t *arena;
static int trace_tail = 40;

static void print_trace(void) {
    static const char *kinds[] = { "?", "send", "lost", "partitioned", "node-down", "duplicate", "deliver",
        "ring-full", "CRASH", "boot", "connect", "accept", "write", "read", "eof", "close", "error" };
    const struct ctl *c = (void *)arena;
    const struct ent *ring = (void *)(arena + TRACE_OFF);
    uint64_t n = c->trace_next, have = n < TRACE_CAP ? n : TRACE_CAP;
    if (trace_tail >= 0 && have > (uint64_t)trace_tail) have = trace_tail;
    printf("  last %llu of %llu events (tick = ms):\n", (unsigned long long)have, (unsigned long long)n);
    for (uint64_t i = n - have; i < n; i++) {
        const struct ent *e = &ring[i % TRACE_CAP];
        printf("  %7u %-11s %u->%u", e->tick, e->kind < 17 ? kinds[e->kind] : "?", e->src, e->dst);
        if (e->flags & 0x80) printf(" ARP");
        else if (e->flags & 0x40) printf(" LW-STALE");
        else if (e->flags) printf(" tcp[%s%s%s%s] seq=%u ack=%u", e->flags & 2 ? "S" : "", e->flags & 1 ? "F" : "",
                                  e->flags & 4 ? "R" : "", e->flags & 16 ? "A" : "", e->seq, e->ack);
        else if (e->seq) printf(" sock=%u", e->seq);
        printf(" len=%u aux=%llu\n", e->len, (unsigned long long)e->aux);
    }
}

static void report_death(const char *what, int what_len, const char *where) {
    const struct ctl *c = (void *)arena;
    printf("DIED case=%.*s seed=%llu: %.*s %s\n", (int)c->name_len, c->name,
           (unsigned long long)c->seed, what_len, what, where);
    print_trace();
    fflush(stdout);
}

/* a wild pointer in the stack: still say which run it was */
static void on_signal(int sig, siginfo_t *info, void *context) {
    (void)info;
    /* The stack reads the time-stamp counter with RDMSR, which only ring 0 may: it gets 0. */
    greg_t *regs = ((ucontext_t *)context)->uc_mcontext.gregs;
    const uint8_t *at = (const uint8_t *)regs[REG_RIP];
    /* RDTSC, which the process has made to trap: the simulated counter. */
    if (sig == SIGSEGV && at[0] == 0x0f && at[1] == 0x31) {
        uint64_t tsc = ((const struct ctl *)(const void *)arena)->tsc;
        regs[REG_RAX] = (uint32_t)tsc;
        regs[REG_RDX] = tsc >> 32;
        regs[REG_RIP] += 2;
        return;
    }
    if (sig == SIGSEGV && at[0] == 0x0f && at[1] == 0x32) {
        regs[REG_RAX] = 0;
        regs[REG_RDX] = 0;
        regs[REG_RIP] += 2;
        return;
    }
    const char *what = sig == SIGSEGV ? "segmentation fault" : "bus error or illegal instruction";
    report_death(what, (int)strlen(what), "");
    _exit(9);
}

/* the kernel object's only outside symbol */
_Noreturn void rt_kernel_panic(const uint8_t *m, size_t n, const char *where) {
    report_death((const char *)m, (int)n, where);
    exit(9);
}

static struct ctl *fresh(uint64_t case_idx, uint64_t seed, uint64_t op) {
    if (madvise(arena, ARENA, MADV_DONTNEED)) { perror("madvise"); exit(2); }
    struct ctl *c = (void *)arena;
    c->case_idx = case_idx; c->seed = seed; c->op = op;
    kernel_entry((int64_t)arena);
    return c;
}

int main(int argc, char **argv) {
    uint64_t first = 1, seeds = 1;
    const char *only = NULL;
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--seed") && i + 1 < argc) first = strtoull(argv[++i], 0, 0);
        else if (!strcmp(argv[i], "--seeds") && i + 1 < argc) seeds = strtoull(argv[++i], 0, 0);
        else if (!strcmp(argv[i], "--case") && i + 1 < argc) only = argv[++i];
        else if (!strcmp(argv[i], "--trace")) trace_tail = -1;
        else { fprintf(stderr, "usage: sim [--seed N] [--seeds COUNT] [--case NAME] [--trace]\n"); return 2; }
    }
    arena = mmap(0, ARENA, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    if (arena == MAP_FAILED) { perror("mmap"); return 2; }
    setvbuf(stdout, NULL, _IOLBF, 0);
    struct sigaction sa = { .sa_sigaction = on_signal, .sa_flags = SA_SIGINFO };
    sigaction(SIGSEGV, &sa, NULL);
    sigaction(SIGBUS, &sa, NULL);
    sigaction(SIGILL, &sa, NULL);
    if (prctl(PR_SET_TSC, PR_TSC_SIGSEGV)) { perror("prctl"); return 2; }
    uint64_t count = fresh(0, 0, 1)->case_count;
    int failed = 0, ran = 0;
    for (uint64_t seed = first; seed < first + seeds; seed++) {
        for (uint64_t k = 0; k < count; k++) {
            struct ctl *c = fresh(k, seed, 1);
            if (only && (strlen(only) != c->name_len || memcmp(only, c->name, c->name_len))) continue;
            /* the gap probes place their one fault by hand: every seed would say the same */
            if (!only && seed != first && !memcmp(c->name, "gap-", 4)) continue;
            c = fresh(k, seed, 0);
            static const char *st[] = { "ok", "FAIL", "known-gap", "GAP-FIXED" };
            printf("%-22.*s seed=%llu ticks=%llu frames=%llu drops=%llu hash=%016llx %s%s%.*s\n",
                   (int)c->name_len, c->name, (unsigned long long)seed, (unsigned long long)c->ticks,
                   (unsigned long long)c->frames, (unsigned long long)c->drops, (unsigned long long)c->hash,
                   st[c->status & 3], c->msg_len ? ": " : "", (int)c->msg_len, c->msg);
            ran++;
            /* a gap that stopped showing fails too: its case should become an ordinary one */
            if (c->status == 1 || c->status == 3) { failed++; print_trace(); }
            else if (trace_tail < 0) print_trace();
        }
    }
    if (!ran) { fprintf(stderr, "no such case\n"); return 2; }
    return failed != 0;
}
