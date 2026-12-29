#!/usr/bin/env python3
"""Deterministic multi-node simulation of the kernel's network stack.

Compiles tests/lexnet_sim with `lxlc --kernel`, so kernel/net.lxl and
kernel/netpol.lxl run as the code generator ships them, in an ordinary process on
simulated time. No KVM, no root.

    test_lexnet_sim.py                 fixed seeds, each run twice: same trace hash
    test_lexnet_sim.py --seed N        replay one seed (--case NAME, --trace)
    test_lexnet_sim.py --runs N        soak seeds 1..N

A case printed as `known-gap` shows TCP behaviour the stack does not have yet; it
fails the test when the behaviour appears, so that the case is made an ordinary one.
"""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

KERNEL_POC = Path(__file__).resolve().parent.parent
SIM_DIR = KERNEL_POC / "tests" / "lexnet_sim"
LXLC = os.environ.get("LEXELLC", str(KERNEL_POC.parent / "compiler" / "out" / "lxlc"))
SEEDS = 3


def build(out: Path) -> Path:
    obj, sim = out / "sim.o", out / "sim"
    for cmd in ([LXLC, str(SIM_DIR / "sim.lxl"), "--kernel", "--emit-obj", "-O",
                 "-L", str(KERNEL_POC / "lib"), "-o", str(obj)],
                [os.environ.get("CC", "gcc"), "-O1", "-Wall", "-Wextra", "-Werror", "-no-pie",
                 str(SIM_DIR / "host.c"), str(obj), "-o", str(sim)]):
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=300)
        if res.returncode != 0:
            raise RuntimeError(f"build failed: {' '.join(cmd)}\n{res.stdout}{res.stderr}")
    return sim


def run(sim: Path, args: list[str], timeout: int) -> str:
    try:
        res = subprocess.run([str(sim), *args], capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired as exc:
        done = exc.stdout.decode() if exc.stdout else ""
        raise RuntimeError(f"hung after these runs:\n{done[-3000:]}") from exc
    if res.returncode != 0:
        lines = res.stdout.splitlines()
        first = next((i for i, l in enumerate(lines) if " FAIL" in l or "GAP-FIXED" in l or l.startswith("DIED")), 0)
        raise RuntimeError(f"rc={res.returncode}; replay with --seed N --case NAME --trace\n"
                           + "\n".join(lines[first:first + 80]) + "\n" + res.stderr)
    return res.stdout


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--seed", type=int, help="replay one seed")
    ap.add_argument("--case", help="with --seed: one case only")
    ap.add_argument("--trace", action="store_true", help="with --seed: print the trace of every run")
    ap.add_argument("--runs", type=int, help="soak this many seeds")
    opts = ap.parse_args()
    with tempfile.TemporaryDirectory(prefix="lexnet-sim-") as td:
        sim = build(Path(td))
        t0 = time.monotonic()
        if opts.seed is not None:
            args = ["--seed", str(opts.seed)]
            args += ["--case", opts.case] if opts.case else []
            args += ["--trace"] if opts.trace else []
            print(run(sim, args, 120), end="")
        elif opts.runs is not None:
            out = run(sim, ["--seeds", str(opts.runs)], 60 + opts.runs)
            print(f"  {len(out.splitlines())} runs over seeds 1..{opts.runs}")
        else:
            # Two processes, so the second maps its memory somewhere else.
            out = run(sim, ["--seeds", str(SEEDS)], 120)
            again = run(sim, ["--seeds", str(SEEDS)], 120)
            if out != again:
                diff = [f"{a}\n{b}" for a, b in zip(out.splitlines(), again.splitlines()) if a != b]
                raise RuntimeError("the same seed gave two traces:\n" + "\n".join(diff[:3]))
            lines = out.splitlines()
            gaps = [l.split()[0] for l in lines if " known-gap" in l]
            print(f"  {len(lines)} runs over seeds 1..{SEEDS}, repeated with identical trace hashes")
            print(f"  known gaps in the stack: {', '.join(gaps)}")
            zones = Path(td) / "zones"  # the compiler of address lists, on its own
            for cmd in ([LXLC, str(KERNEL_POC / "user" / "lexnet_zones_test.lxl"), "-O", "-o", str(zones)], [str(zones)]):
                res = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
                if res.returncode != 0:
                    raise RuntimeError(f"address lists: {res.stdout}{res.stderr}")
            print("  " + res.stdout.strip())
            sealing = Path(td) / "lexmesh"  # seal, open and keys of the traffic between nodes
            for cmd in ([LXLC, str(KERNEL_POC / "user" / "lexmesh_test.lxl"), "-O", "-o", str(sealing)], [str(sealing)]):
                res = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
                if res.returncode != 0:
                    raise RuntimeError(f"sealing: {res.stdout}{res.stderr}")
            print("  " + res.stdout.strip())
            record = Path(td) / "lexplex_record"  # sealed control requests and answers
            for cmd in ([LXLC, str(KERNEL_POC / "user" / "lexplex_record_test.lxl"), "-O", "-o", str(record)], [str(record)]):
                res = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
                if res.returncode != 0:
                    raise RuntimeError(f"records: {res.stdout}{res.stderr}")
            print("  " + res.stdout.strip())
            sessions = Path(td) / "lexplex_session"  # a client's session: who the node is
            for cmd in ([LXLC, str(KERNEL_POC / "user" / "lexplex_session_test.lxl"), "-L", str(KERNEL_POC.parent / "lib"), "-O", "-o", str(sessions)], [str(sessions)]):
                res = subprocess.run(cmd, capture_output=True, text=True, timeout=300)
                if res.returncode != 0:
                    raise RuntimeError(f"sessions: {res.stdout}{res.stderr}")
            print("  " + res.stdout.strip())
            wlm3 = Path(td) / "lexplex_wlm3"  # sealed gossip: forged, replayed, too old
            for cmd in ([LXLC, str(KERNEL_POC / "user" / "lexplex_wlm3_test.lxl"), "-L", str(KERNEL_POC.parent / "lib"), "-O", "-o", str(wlm3)], [str(wlm3)]):
                res = subprocess.run(cmd, capture_output=True, text=True, timeout=300)
                if res.returncode != 0:
                    raise RuntimeError(f"sealed gossip: {res.stdout}{res.stderr}")
            print("  " + res.stdout.strip())
            ctl = Path(td) / "lexplex_control"  # what is refused in clear where encryption is required
            for cmd in ([LXLC, str(KERNEL_POC / "user" / "lexplex_control_test.lxl"), "-L", str(KERNEL_POC.parent / "lib"), "-O", "-o", str(ctl)], [str(ctl)]):
                res = subprocess.run(cmd, capture_output=True, text=True, timeout=300)
                if res.returncode != 0:
                    raise RuntimeError(f"control: {res.stdout}{res.stderr}")
            print("  " + res.stdout.strip())
            pairs = Path(td) / "lexplex_pairkey"  # two nodes make keys for lexplex's calls
            for cmd in ([LXLC, str(KERNEL_POC / "user" / "lexplex_pairkey_test.lxl"), "-L", str(KERNEL_POC.parent / "lib"), "-O", "-o", str(pairs)], [str(pairs)]):
                res = subprocess.run(cmd, capture_output=True, text=True, timeout=300)
                if res.returncode != 0:
                    raise RuntimeError(f"pair keys: {res.stdout}{res.stderr}")
            print("  " + res.stdout.strip())
            plan = Path(td) / "lexmesh_plan"  # who changes keys when, and who seals
            for cmd in ([LXLC, str(KERNEL_POC / "user" / "lexmesh_plan_test.lxl"), "-O", "-o", str(plan)], [str(plan)]):
                res = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
                if res.returncode != 0:
                    raise RuntimeError(f"the plan for keys: {res.stdout}{res.stderr}")
            print("  " + res.stdout.strip())
            services = Path(td) / "services"  # what deploys and removals change in Raft
            for cmd in ([LXLC, str(KERNEL_POC / "user" / "lexplex_services_test.lxl"), "-O", "-o", str(services)], [str(services)]):
                res = subprocess.run(cmd, capture_output=True, text=True, timeout=200)
                if res.returncode != 0:
                    raise RuntimeError(f"services: {res.stdout}{res.stderr}")
            print("  " + res.stdout.strip())
            proxy = Path(td) / "ingress"  # the HTTP ingress, over loopback: each caller its own reply
            for cmd in ([LXLC, str(KERNEL_POC / "user" / "lexplex_ingress_test.lxl"), "-O", "-o", str(proxy)], [str(proxy)]):
                res = subprocess.run(cmd, capture_output=True, text=True, timeout=200)
                if res.returncode != 0:
                    raise RuntimeError(f"HTTP ingress: {res.stdout}{res.stderr}")
            print("  " + res.stdout.strip())
            caughtup = Path(td) / "lexraft_caughtup"  # until then lexplex publishes no route
            for cmd in ([LXLC, str(KERNEL_POC / "user" / "lexraft_caughtup_test.lxl"), "-O", "-o", str(caughtup)], [str(caughtup)]):
                res = subprocess.run(cmd, capture_output=True, text=True, timeout=200)
                if res.returncode != 0:
                    raise RuntimeError(f"caught up: {res.stdout}{res.stderr}")
            print("  " + res.stdout.strip())
        print(f"PASS test_lexnet_sim ({time.monotonic() - t0:.2f}s of runs)")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
