#!/usr/bin/env python3
"""A team that takes all it can of the link, beside a team that behaves.

  benchmarks/team_shares.py [options] name=path/to/kernel.elf[,pct] [name=kernel.elf ...]

Two QEMU/KVM guests as in urgent_latency.py. Node 2 sends to node 1 from three processes:
team 2 is hostile (LatencySla tasks, 32 threads on 32 connections to a LatencySla service and
4 more flooding datagrams), team 1 has one connection, and the system (no service) does what
team 1 does. `pct` is both teams' urgent allowance (default 25). Kernels take turns.

The hostile team keeps running from one case that has it to the next.

  idle, idle_urg   team 1's 100-byte round trips alone, to the normal and the urgent service
  lone             team 1's one bulk connection alone
  rt, rt_urg       its round trips beside the hostile team (rt_end: again, after the rest)
  split, split_urg its one bulk connection beside the hostile team
  split8...        eight of its connections, so that one connection's window does not say how
                   much the team can send
  sys_rt, sys_split8  the same for the system
  ..._tcp          the hostile team sends no datagrams: what the datagrams cost by themselves

Latency in us; `mine` is what the one connection got, `tcp` and `udp` what the hostile team
got, in Mbit/s; `share` the one's percent of all three. QEMU numbers: not the speed of any
hardware. Not a gate. Run it on an idle machine.

  --only rt,split               only these
  --link MBIT                   the nodes' link speed, as `link_mbit` sets it
  --cap MBIT                    a cap for the hostile team's service, as `cap_mbit` sets it
  --mixed                       with --sealed: the system's normal traffic is clear beside the
                                sealed teams'. Only sys_* and *_urg cases then
  --sealed, --rounds N, --smp N (default 4), --cpus A-B as in urgent_latency.py
"""
import argparse
import statistics
import sys
import tempfile
from pathlib import Path

BENCH = Path(__file__).resolve().parent
sys.path.insert(0, str(BENCH))
sys.dont_write_bytecode = True

import urgent_latency as ul  # noqa: E402
from urgent_latency import e2e  # noqa: E402


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("kernels", nargs="+", metavar="name=kernel.elf[,pct]", type=lambda a: tuple(a.split("=", 1)))
    p.add_argument("--sealed", action="store_true")
    p.add_argument("--rounds", type=int, default=3)
    p.add_argument("--smp", type=int, default=4)
    p.add_argument("--cpus", default="")
    p.add_argument("--only", default="")
    p.add_argument("--link", type=int, default=0)
    p.add_argument("--cap", type=int, default=0)
    p.add_argument("--mixed", action="store_true")
    args = p.parse_args()
    specs = [(k[0], *(k[1].split(",") + ["25"])[:2]) for k in args.kernels if len(k) == 2]
    if len(specs) != len(args.kernels) or any(not Path(k).is_file() for _, k, _ in specs):
        p.error("each kernel is name=path to a kernel.elf")
    args.kernels = [(name, kernel) for name, kernel, _ in specs]
    if args.cpus:
        first, last = args.cpus.split("-")
        args.cpus = list(range(int(first), int(last) + 1))
    else:
        args.cpus = list(range(2, 2 + 2 * (args.smp + 1)))
    if len(args.cpus) < 2 * (args.smp + 1):
        p.error(f"{args.smp} vCPUs need {2 * (args.smp + 1)} host CPUs")

    with tempfile.TemporaryDirectory(prefix="team-shares-") as d:
        tmp = Path(d)
        lexplex = None
        if args.sealed:
            user = BENCH.parent / "user"
            watch = [*user.glob("lex*.lxl"), e2e.LXLC, *e2e.LXL_LIB.glob("crypto*.lxl")]
            lexplex = e2e._compile_cached_lxl_bin(user / "lexplex.lxl", "lexplex_mesh", tmp / "lexplex", watch)
        isos = {}
        for name, kernel, pct in specs:
            for n in (1, 2):
                probe = tmp / f"probe-{name}-{n}.elf"
                e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-w", "-pthread", f"-DNODE={n}", f"-DPCT={int(pct)}",
                                 *(["-DSEAL"] if args.sealed else []),
                                 *([f'-DONLY="{args.only}"'] if args.only else []),
                                 *([f"-DLINK={args.link}"] if args.link else []),
                                 *([f"-DCAP={args.cap}"] if args.cap else []),
                                 *(["-DMIXED"] if args.mixed else []), str(BENCH / "team_shares.c"), "-o", str(probe)])
                isos[name, n] = ul.guest_iso(tmp, f"{name}-{n}", kernel, probe, lexplex)
        results: dict = {}
        for i in range(args.rounds):
            for name, _ in (args.kernels if i % 2 == 0 else args.kernels[::-1]):
                ul.one_run(tmp, isos, name, args, results)
                print(f"round {i + 1}, {name} done", flush=True)
        how = f"{'sealed' if args.sealed else 'clear'}{', mixed' if args.mixed else ''}"
        how += f", link {args.link}" if args.link else ""
        how += f", cap {args.cap}" if args.cap else ""
        print(f"== {how}, {args.smp} vCPUs, {args.rounds} rounds; "
              "QEMU numbers: latency us, Mbit/s; median (range)")
        for config, by_kernel in results.items():
            for key in ("p50", "p99", "mine", "tcp", "udp", "share"):
                cells = []
                for name, _ in args.kernels:
                    v = by_kernel.get(name, {}).get(key)
                    if v:
                        cells.append(f"{name} {statistics.median(v):7.0f} ({min(v):.0f}-{max(v):.0f})")
                if cells:
                    print(f"{config:10} {key:5}", " | ".join(cells))


if __name__ == "__main__":
    main()
