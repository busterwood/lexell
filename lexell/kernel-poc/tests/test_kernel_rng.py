#!/usr/bin/env python3
"""The kernel's random numbers (kernel/rng.lxl), on the host.

Builds and runs tests/rng_test.lxl (known answers for ChaCha20 and SipHash, and how a draw
treats its key), then tries on two draws the attack that broke the generator before it:
SplitMix64, whose output can be run back to its state. The attack is first run on a model of
that generator, to show that it works, then on what rng.lxl printed, where it must not.

    python3 tests/test_kernel_rng.py [--lxlc PATH]
"""

import argparse
import os
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
M = (1 << 64) - 1
G = 0x9E3779B97F4A7C15
C1 = 0xBF58476D1CE4E5B9
C2 = 0x94D049BB133111EB


def finalize(z):
    z = ((z ^ (z >> 30)) * C1) & M
    z = ((z ^ (z >> 27)) * C2) & M
    return z ^ (z >> 31)


def unshift(y, k):
    x = y
    for _ in range(64 // k + 1):
        x = y ^ (x >> k)
    return x


def unfinalize(z):
    z = (unshift(z, 31) * pow(C2, -1, 1 << 64)) & M
    z = (unshift(z, 27) * pow(C1, -1, 1 << 64)) & M
    return unshift(z, 30)


class Old:
    """getrandom as it was: uaccess.fillRandomBytes over nextRand64."""

    def __init__(self, state):
        self.state = state

    def draw(self, ticks, core, va, n):
        self.state ^= ticks ^ (core << 32) ^ (va & 0xFFFF)
        out = b""
        for at in range(0, n, 8):
            tsc = ticks ^ ((at * G) & M)
            self.state = ((self.state + G) & M) ^ (tsc & (M - 1))
            out += finalize(self.state).to_bytes(8, "little")
        return out


def predicts(first, second, va):
    """Whether the 32 bytes of one draw give away the start of the next one."""
    s = [unfinalize(int.from_bytes(first[i:i + 8], "little")) for i in range(0, 32, 8)]
    ticks = ((s[1] ^ ((s[0] + G) & M)) ^ ((8 * G) & M)) & (M - 1)
    want = int.from_bytes(second[:8], "little")
    for core in range(8):
        for later in range(1000):
            for odd in (0, 1):
                now = (ticks | odd) + later
                state = s[3] ^ now ^ (core << 32) ^ (va & 0xFFFF)
                if finalize(((state + G) & M) ^ (now & (M - 1))) == want:
                    return True
    return False


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--lxlc", type=Path, default=Path(os.environ.get("LXLC") or HERE.parent / "compiler" / "out" / "lxlc"))
    a = ap.parse_args()

    va = 0x7F00_1234_5000
    old = Old(0x0DDC0FFEE15600D5)
    first = old.draw(5000, 2, va, 32)
    second = old.draw(5003, 2, va, 32)
    if not predicts(first, second, va):
        sys.exit("FAIL: the attack does not work on the old generator's model, so it shows nothing")

    with tempfile.TemporaryDirectory() as tmp:
        binary = Path(tmp) / "rng_test"
        built = subprocess.run([str(a.lxlc), str(HERE / "tests" / "rng_test.lxl"), "-L", str(HERE / "lib"),
                                "--native", "-O", "-o", str(binary)], capture_output=True, text=True, check=False)
        if built.returncode != 0:
            sys.exit(f"FAIL: rng_test did not build:\n{built.stdout}{built.stderr}")
        ran = subprocess.run([str(binary)], capture_output=True, text=True, check=False, timeout=60)
    if ran.returncode != 0 or "PASS rng" not in ran.stdout:
        sys.exit(f"FAIL: rng_test:\n{ran.stdout}{ran.stderr}")
    draws = [bytes.fromhex(line.split()[1]) for line in ran.stdout.splitlines() if line.startswith("draw ")]
    if len(draws) != 2 or any(len(d) != 32 for d in draws):
        sys.exit(f"FAIL: rng_test printed no two draws:\n{ran.stdout}")
    if predicts(draws[0], draws[1], va):
        sys.exit("FAIL: one draw gives away the next")
    print("PASS kernel rng: ChaCha20 and SipHash known answers, key erasure, no state from output")


if __name__ == "__main__":
    main()
