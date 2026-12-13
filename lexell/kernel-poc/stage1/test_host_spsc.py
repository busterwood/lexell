#!/usr/bin/env python3
"""Host two-thread POSIX functional & stress test for Stage 1 emitted C."""

from __future__ import annotations

import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

STAGE1_DIR = Path(__file__).resolve().parent
KERNEL_POC = STAGE1_DIR.parent
REPO_ROOT = KERNEL_POC.parent.parent
LXLC = Path(os.environ.get("LXLC") or (REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"))
CC = os.environ.get("CC") or "cc"

HOST_HARNESS = """\
#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static pthread_t g_bsp_thread;
static int g_bsp_registered = 0;
static uint8_t g_com1_lcr = 0;
static uint64_t g_lsr_polls = 0;
static char g_tx_buf[262144];
static size_t g_tx_len = 0;

static uint8_t host_com1_inb(uint16_t port) {
    assert(g_bsp_registered && pthread_equal(pthread_self(), g_bsp_thread) &&
           "AP core must NEVER read COM1");
    assert(port >= 0x3f8 && port <= 0x3ff);
    if (port == 0x3fd) {
        g_lsr_polls++;
        /* Occasionally report busy to exercise uart.writeByte spinHint path. */
        return (g_lsr_polls % 7 == 0) ? 0x00 : 0x60;
    }
    return 0;
}

static void host_com1_outb(uint16_t port, uint8_t val) {
    assert(g_bsp_registered && pthread_equal(pthread_self(), g_bsp_thread) &&
           "AP core must NEVER write COM1");
    assert(port >= 0x3f8 && port <= 0x3ff);
    if (port == 0x3fb) {
        g_com1_lcr = val;
        return;
    }
    if (port == 0x3f8 && (g_com1_lcr & 0x80) == 0) {
        assert(g_tx_len + 1 < sizeof(g_tx_buf));
        g_tx_buf[g_tx_len++] = (char)val;
        g_tx_buf[g_tx_len] = '\\0';
    }
}

_Noreturn void rt_kernel_panic(const uint8_t *msg, size_t len, const char *where) {
    fprintf(stderr, "HOST KERNEL PANIC: %.*s at %s\\n", (int)len, (const char *)msg, where ? where : "?");
    abort();
}

extern int64_t bspMain(struct __RING_TYPE__ *, struct __RING_TYPE__ *);
extern void ap1Main(struct __RING_TYPE__ *, struct __RING_TYPE__ *);

static struct __RING_TYPE__ g_ring0to1;
static struct __RING_TYPE__ g_ring1to0;

static void *ap1_thread_fn(void *arg) {
    (void)arg;
    ap1Main(&g_ring1to0, &g_ring0to1);
    return NULL;
}

#define STRESS_COUNT 2000

static void *stress_ap_fn(void *arg) {
    (void)arg;
    char msgbuf[48];
    for (uint64_t i = 0; i < STRESS_COUNT; i++) {
        int n = snprintf(msgbuf, sizeof(msgbuf), "stress-line-%04llu", (unsigned long long)i);
        assert(n > 0 && n < 48);
        lxl_str s = { .p = msgbuf, .len = (uint32_t)n, .cap = (uint32_t)n };
        struct __MSG_TYPE__ m = __LOG_FN__(1, i, s);
        while (!__PUSH_FN__(&g_ring1to0, m)) {
            lxl_pause();
        }
    }
    return NULL;
}

int main(void) {
    /* Test 1: Real two-thread Stage 1 handshake via bspMain + ap1Main */
    memset(&g_ring0to1, 0, sizeof(g_ring0to1));
    memset(&g_ring1to0, 0, sizeof(g_ring1to0));
    g_bsp_thread = pthread_self();
    g_bsp_registered = 1;
    g_com1_lcr = 0;
    g_tx_len = 0;

    pthread_t ap_thr;
    assert(pthread_create(&ap_thr, NULL, ap1_thread_fn, NULL) == 0);
    int64_t bsp_rc = bspMain(&g_ring0to1, &g_ring1to0);
    assert(pthread_join(ap_thr, NULL) == 0);
    assert(bsp_rc == 0);

    const char *expected1 =
        "[core 0] Stage 1 two-core SPSC serial logger online\\r\\n"
        "[core 1] AP online on independent 16 KiB stack\\r\\n"
        "[core 0] Stage 1 SPSC PASS\\r\\n";
    if (strcmp(g_tx_buf, expected1) != 0) {
        fprintf(stderr, "Test 1 COM1 mismatch!\\nGot:\\n%s\\nExpected:\\n%s\\n", g_tx_buf, expected1);
        return 1;
    }

    /* Test 2: 2,000-message wraparound & backpressure stress test across 256-slot SPSC ring */
    memset(&g_ring1to0, 0, sizeof(g_ring1to0));
    g_tx_len = 0;
    struct __UART_TYPE__ uart = __INIT_UART_FN__();

    assert(pthread_create(&ap_thr, NULL, stress_ap_fn, NULL) == 0);
    uint64_t received = 0;
    char expected_line[64];
    while (received < STRESS_COUNT) {
        struct __OPT_TYPE__ opt = __POP_FN__(&g_ring1to0);
        if (opt.tag == 0) {
            struct __MSG_TYPE__ msg = opt.u.V_Some.f_0;
            assert(msg.f_opcode == 1U);
            assert(msg.f_senderCore == 1);
            assert(msg.f_tick == received);
            int en = snprintf(expected_line, sizeof(expected_line), "stress-line-%04llu", (unsigned long long)received);
            assert(msg.f_payloadLen == (uint8_t)en);
            assert(memcmp(msg.f_payload.data, expected_line, (size_t)en) == 0);
            lxl_slice sv = { .data = msg.f_payload.data, .len = (int64_t)msg.f_payloadLen };
            __WRITE_BYTES_FN__(uart, sv);
            __WRITE_BYTES_FN__(uart, (lxl_slice){ .data = "\\n", .len = 1 });
            received++;
        } else {
            lxl_pause();
        }
    }
    assert(pthread_join(ap_thr, NULL) == 0);

    size_t pos = 0;
    for (uint64_t i = 0; i < STRESS_COUNT; i++) {
        int en = snprintf(expected_line, sizeof(expected_line), "stress-line-%04llu\\r\\n", (unsigned long long)i);
        assert(pos + (size_t)en <= g_tx_len);
        assert(memcmp(g_tx_buf + pos, expected_line, (size_t)en) == 0);
        pos += (size_t)en;
    }
    assert(pos == g_tx_len);

    printf("PASS: Host two-thread SPSC test (handshake COM1 output + %d-msg wraparound/backpressure stress)\\n",
           STRESS_COUNT);
    return 0;
}
"""


def find_one(pattern: str, text: str, label: str) -> str:
    matches = sorted(set(re.findall(pattern, text)))
    if len(matches) != 1:
        raise RuntimeError(f"Expected 1 match for {label} ({pattern}), got {matches}")
    return matches[0]


def patch_port_io(c_src: str) -> str:
    inb_pat = re.compile(
        r"static inline uint8_t lxl_inb\(uint16_t port\)\s*\{[^}]*\}",
        re.MULTILINE,
    )
    outb_pat = re.compile(
        r"static inline void lxl_outb\(uint16_t port, uint8_t val\)\s*\{[^}]*\}",
        re.MULTILINE,
    )
    c_src, n_in = inb_pat.subn(
        "static uint8_t host_com1_inb(uint16_t port);\n"
        "static inline uint8_t lxl_inb(uint16_t port) { return host_com1_inb(port); }",
        c_src,
    )
    c_src, n_out = outb_pat.subn(
        "static void host_com1_outb(uint16_t port, uint8_t val);\n"
        "static inline void lxl_outb(uint16_t port, uint8_t val) { host_com1_outb(port, val); }",
        c_src,
    )
    if n_in != 1 or n_out != 1:
        raise RuntimeError(f"Expected 1 lxl_inb and 1 lxl_outb replacement, got {n_in}, {n_out}")
    return c_src


def main() -> int:
    lib_dir = KERNEL_POC / "lib"
    emit = subprocess.run(
        [str(LXLC), str(STAGE1_DIR / "logger.lxl"), "--kernel", "--emit-c", "-L", str(lib_dir)],
        capture_output=True, text=True, check=False,
    )
    if emit.returncode != 0:
        print(f"FAIL: lxlc failed:\n{emit.stderr}", file=sys.stderr)
        return 1
    c_src = emit.stdout

    ring_type = find_one(r"\bstruct\s+(S\d+_ring_SpscRing)\b", c_src, "SpscRing")
    msg_type = find_one(r"\bstruct\s+(S\d+_ring_KernelMsg)\b", c_src, "KernelMsg")
    uart_type = find_one(r"\bstruct\s+(S\d+_uart_Uart16550)\b", c_src, "Uart16550")
    opt_type = find_one(r"\bstruct\s+(S\d+_std_Option)\b", c_src, "Option[KernelMsg]")
    push_fn = find_one(r"\b(f\d+_ring_SpscRing_tryPush)\b", c_src, "SpscRing.tryPush")
    pop_fn = find_one(r"\b(f\d+_ring_SpscRing_tryPop)\b", c_src, "SpscRing.tryPop")
    log_fn = find_one(r"\b(f\d+_ring_KernelMsg_log)\b", c_src, "KernelMsg.log")
    init_uart_fn = find_one(r"\b(f\d+_uart_Uart16550_initCom1)\b", c_src, "Uart16550.initCom1")
    write_bytes_fn = find_one(r"\b(f\d+_uart_Uart16550_writeBytes)\b", c_src, "Uart16550.writeBytes")

    patched = patch_port_io(c_src)
    harness = (
        HOST_HARNESS
        .replace("__RING_TYPE__", ring_type)
        .replace("__MSG_TYPE__", msg_type)
        .replace("__UART_TYPE__", uart_type)
        .replace("__OPT_TYPE__", opt_type)
        .replace("__PUSH_FN__", push_fn)
        .replace("__POP_FN__", pop_fn)
        .replace("__LOG_FN__", log_fn)
        .replace("__INIT_UART_FN__", init_uart_fn)
        .replace("__WRITE_BYTES_FN__", write_bytes_fn)
    )

    with tempfile.TemporaryDirectory(prefix="lxl-host-spsc-") as tmp:
        tmpdir = Path(tmp)
        src_c = tmpdir / "host_spsc.c"
        exe = tmpdir / "host_spsc"
        src_c.write_text(patched + "\n" + harness)

        comp = subprocess.run(
            [CC, "-std=gnu11", "-O2", "-Wall", "-Wextra", "-pthread", str(src_c), "-o", str(exe)],
            capture_output=True, text=True, check=False,
        )
        if comp.returncode != 0:
            print(f"FAIL: host C compilation failed:\n{comp.stderr}", file=sys.stderr)
            return 1

        run = subprocess.run([str(exe)], capture_output=True, text=True, timeout=20, check=False)
        if run.stdout:
            print(run.stdout, end="")
        if run.stderr:
            print(run.stderr, end="", file=sys.stderr)
        if run.returncode != 0:
            print(f"FAIL: host_spsc exited with {run.returncode}", file=sys.stderr)
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
