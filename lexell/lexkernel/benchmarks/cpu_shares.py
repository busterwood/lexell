#!/usr/bin/env python3
"""A team that takes all it can of the processors, beside one that behaves.

  benchmarks/cpu_shares.py [options] name=kernel.elf,lexfsd.elf [name=kernel.elf,lexfsd.elf ...]

One QEMU/KVM guest with two service contexts and the guest program cpu_shares.c. Team 1 has
four threads that sleep about 7 ms and work 0.3 ms, and four that spin. Team 2 is hostile: 32
threads of the urgent class. Kernels take turns.

  alone      team 1 and the system's one sleeper by themselves
  burst      team 2 spins 30 ms and sleeps 90 ms, all its threads together; burst150 sleeps
             150 ms; burst_int the same in the interactive class; burst_one: team 1 is one
             sleeper; split: team 1's spinners are team 3
  spin       team 2 always spins (spin_120: 120 threads; spin_int: interactive)
  ping       pairs of team 2 wake each other with futex
  files      team 2 reads, writes and calls fsync on the file server

p50, p99, max: how late team 1's sleepers woke, us; sys_...: the system's. cpu1..3: CPU
seconds of each team over the measurement (files: team 2's is not counted). win1, win3: the
least CPU the team had in any 10 ms, us. ops: team 2's file calls. QEMU numbers: not the speed
of any hardware. Not a gate. Run it on an idle machine.

  --only burst,spin     only these cases
  --rounds N, --smp N (default 4), --cpus A-B (SMP + 1 host CPUs, default from CPU 2 up)
  --secs N              measured per case (5)
"""
import argparse
import re
import statistics
import sys
import tempfile
from pathlib import Path

BENCH = Path(__file__).resolve().parent
sys.path.insert(0, str(BENCH))
sys.dont_write_bytecode = True

import disk_shares as ds  # noqa: E402
from urgent_latency import e2e  # noqa: E402

KEYS = ("p50", "p99", "max", "n", "sys_p50", "sys_p99", "sys_max", "cpu1", "cpu2", "cpu3", "win1", "win3", "ops")


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("kernels", nargs="+", metavar="name=kernel.elf,lexfsd.elf")
    p.add_argument("--rounds", type=int, default=3)
    p.add_argument("--smp", type=int, default=4)
    p.add_argument("--cpus", default="")
    p.add_argument("--only", default="")
    p.add_argument("--pct", type=int, default=25)
    p.add_argument("--secs", type=int, default=5)
    p.add_argument("--iops", type=int, default=20000)
    p.add_argument("--mbps", type=int, default=400)
    p.add_argument("--dir", default="/dev/shm")
    args = p.parse_args()
    specs = []
    for k in args.kernels:
        m = re.fullmatch(r"([^=]+)=([^,]+),([^,]+)", k)
        if not m or not Path(m[2]).is_file() or not Path(m[3]).is_file():
            p.error("each kernel is name=kernel.elf,lexfsd.elf")
        specs.append(m.groups())
    if args.cpus:
        first, last = args.cpus.split("-")
        args.cpus = list(range(int(first), int(last) + 1))
    else:
        args.cpus = list(range(2, 3 + args.smp))
    if len(args.cpus) < args.smp + 1:
        p.error(f"{args.smp} vCPUs need {args.smp + 1} host CPUs")

    with tempfile.TemporaryDirectory(prefix="cpu-shares-", dir=args.dir) as d:
        tmp = Path(d)
        probe = tmp / "probe.elf"
        e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wno-unused-result", "-pthread",
                         f"-DPCT={args.pct}", f"-DSECS={args.secs}",
                         *([f'-DONLY="{args.only}"'] if args.only else []),
                         str(BENCH / "cpu_shares.c"), "-o", str(probe)])
        isos = {name: ds.guest_iso(tmp, name, kernel, lexfsd, probe) for name, kernel, lexfsd in specs}
        names = [s[0] for s in specs]
        results: dict = {}
        for i in range(args.rounds):
            for name in (names if i % 2 == 0 else names[::-1]):
                out = ds.one_run(tmp, isos[name], args, 60 + 15 * args.secs)
                for line in out.splitlines():
                    if line.startswith(("FAIL", "DIE")):
                        print(f"{name}: {line}")
                    m = re.match(r"R (\S+) (.*)", line)
                    if m:
                        by = results.setdefault(m[1], {}).setdefault(name, {})
                        for kv in m[2].split():
                            key, v = kv.split("=")
                            by.setdefault(key, []).append(float(v))
                print(f"round {i + 1}, {name} done", flush=True)
        print(f"== {args.smp} vCPUs, allowance {args.pct}, {args.secs} s, {args.rounds} rounds; "
              "QEMU numbers, median (range)")
        for config, by_kernel in results.items():
            for key in KEYS:
                cells, any_value = [], False
                fmt = "%.2f" if key.startswith("cpu") else "%.0f"
                for name in names:
                    v = by_kernel.get(name, {}).get(key)
                    if v:
                        any_value |= any(v)
                        cells.append(f"{name} {fmt % statistics.median(v):>8} ({fmt % min(v)}-{fmt % max(v)})")
                if cells and any_value:
                    print(f"{config:10} {key:8}", " | ".join(cells))


if __name__ == "__main__":
    main()
