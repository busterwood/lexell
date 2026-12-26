#!/usr/bin/env python3
"""Urgent round trip through LexNet while another service on the same node sends in bulk.

  benchmarks/urgent_latency.py [options] name=path/to/kernel.elf [name=kernel.elf ...]

Two QEMU/KVM guests on this machine, a `dgram` link between them. Node 2 times a 1-byte and a
1 KiB request and reply to a LatencySla service on node 1, idle and against a bulk service
sending on 1 or 8 connections, one way (`up`) or both ways, as BatchBg (`bg`) or normal (`no`).
Kernels given take turns within each round, so what the machine does meanwhile hits all alike.
A kernel is built by `scripts/build_and_run_qemu.sh --link-only` (build/iso_root/boot/kernel.elf).

  --placement away|core0|both   where node 1's urgent thread runs: off core 0 (which serves the
                                card), on it, or one run of each (default)
  --sealed                      the nodes seal what they send (`lexplex mesh`, built here)
  --rounds N, --smp N           default 3 rounds, 2 vCPUs
  --only b0,no1up               only these configurations
  --quiet                       no urgent traffic while the bulk sends: bulk figures only
  --cpus A-B                    host CPUs, 2 x (vCPUs + 1) of them; default from CPU 2 up

Prints the median over the rounds with the range, latency in us and bulk in Mbit/s. These are
QEMU numbers: the link is a Unix socket and much of the tail is the host's. Not a gate. Run it
on an idle machine.
"""
import argparse
import re
import shutil
import socket
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

BENCH = Path(__file__).resolve().parent
sys.path.insert(0, str(BENCH.parent / "tests"))
sys.dont_write_bytecode = True

import test_kvm_e2e as e2e  # noqa: E402
from test_lexnet_mesh import lexplex_initrd  # noqa: E402


def guest_images(tmp: Path, args, place: str, lexplex: Path | None) -> dict:
    flags = []
    if args.sealed:
        flags.append("-DSEAL")
    if place == "core0":
        flags.append("-DPLACE_CORE0")
    if args.quiet:
        flags.append("-DQUIET")
    if args.only:
        flags.append(f'-DONLY="{args.only}"')
    isos = {}
    for n in (1, 2):
        probe = tmp / f"probe{n}.elf"
        e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-w", "-pthread", f"-DNODE={n}", *flags,
                         str(BENCH / "urgent_latency.c"), "-o", str(probe)])
        for name, kernel in args.kernels:
            isos[name, n] = guest_iso(tmp, f"{name}-{n}", kernel, probe, lexplex)
    return isos


def guest_iso(tmp: Path, name: str, kernel, probe: Path, lexplex: Path | None) -> Path:
    root = tmp / name
    boot = root / "boot"
    boot.mkdir(parents=True)
    shutil.copy2(kernel, boot / "kernel.elf")
    shutil.copy2(probe, boot / "probe.elf")
    conf = ("timeout: 0\n\n/LexellKernel\n    protocol: limine\n    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/probe.elf\n    module_cmdline: probe\n")
    if lexplex:
        lexplex_initrd(boot / "initrd.tar", lexplex)
        conf += "    module_path: boot():/boot/initrd.tar\n    module_cmdline: initrd\n"
    (boot / "limine.conf").write_text(conf)
    iso = tmp / f"{name}.iso"
    e2e.build_limine_iso(root, iso)
    return iso


def start(tmp: Path, iso: Path, n: int, smp: int, cpus: list, log):
    """One guest, with a host CPU for each vCPU and the last one for QEMU's own threads."""
    mon = tmp / f"mon{n}"
    mon.unlink(missing_ok=True)
    proc = subprocess.Popen(
        ["taskset", "-c", ",".join(map(str, cpus)), e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", str(smp),
         "-m", "512M", "-serial", "stdio", "-no-reboot", "-display", "none",
         "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
         "-netdev", f"dgram,id=n,local.type=unix,local.path={tmp}/link{n},remote.type=unix,remote.path={tmp}/link{3 - n}",
         "-device", f"virtio-net-pci,netdev=n,disable-legacy=on,mac=52:54:00:42:00:{0x10 + n:02x}",
         "-monitor", f"unix:{mon},server,nowait", "-cdrom", str(iso)],
        stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT)
    pin(proc, mon, smp, cpus)
    return proc


def pin(proc, mon: Path, smp: int, cpus: list) -> None:
    """Each vCPU of a QEMU on a host CPU of `cpus`, the rest of it on the last of them."""
    s = socket.socket(socket.AF_UNIX)
    for _ in range(200):
        try:
            s.connect(str(mon))
            break
        except OSError:
            time.sleep(0.02)
    s.settimeout(0.3)
    reply = b""
    s.sendall(b"info cpus\n")
    try:
        while reply.count(b"thread_id") < smp:
            reply += s.recv(4096)
    except TimeoutError:
        pass
    s.close()
    ids = [int(x) for x in re.findall(rb"thread_id=(\d+)", reply)]
    if len(ids) != smp:
        raise RuntimeError(f"cannot find the vCPU threads: {reply!r}")
    subprocess.run(["taskset", "-a", "-cp", str(cpus[-1]), str(proc.pid)], stdout=subprocess.DEVNULL, check=True)
    for cpu, tid in zip(cpus, ids):
        subprocess.run(["taskset", "-cp", str(cpu), str(tid)], stdout=subprocess.DEVNULL, check=True)


def one_run(tmp: Path, isos: dict, name: str, args, results: dict) -> None:
    for n in (1, 2):
        (tmp / f"link{n}").unlink(missing_ok=True)
    half = args.smp + 1
    with open(tmp / "log1", "w") as log1, open(tmp / "log2", "w") as log2:
        a = start(tmp, isos[name, 1], 1, args.smp, args.cpus[:half], log1)
        b = start(tmp, isos[name, 2], 2, args.smp, args.cpus[half:2 * half], log2)
        try:
            b.wait(120)
        except subprocess.TimeoutExpired:
            pass
        finally:
            for p in (b, a):
                p.kill()
                p.wait()
    out = (tmp / "log2").read_text(errors="replace")
    if "BENCH_DONE" not in out:
        print(f"{name}: run not finished\n--- node 2\n{out[-900:]}\n--- node 1\n"
              f"{(tmp / 'log1').read_text(errors='replace')[-600:]}")
    config = ""
    for line in out.splitlines():
        if line.startswith("CFG "):
            config = line[4:]
        elif line.startswith("RETRY "):
            print(f"{name}: {config}: {line[6:]}, tried again")
    for m in re.finditer(r"^R (\S+) (.*)$", out, re.M):
        for field in m[2].split():
            key, value = field.split("=")
            results.setdefault(m[1], {}).setdefault(name, {}).setdefault(key, []).append(float(value))


def report(args, place: str, results: dict) -> None:
    mode = "sealed" if args.sealed else "clear"
    where = "off core 0" if place == "away" else "on core 0"
    what = "no urgent traffic, " if args.quiet else ""
    print(f"== {mode}, {what}urgent thread {where}, {args.smp} vCPUs, {args.rounds} rounds; "
          "QEMU numbers: latency us, bulk Mbit/s; median (range)")
    for config, by_kernel in results.items():
        for key in ("p50", "p99", "p999", "max", "up", "down"):
            cells = []
            for name, _ in args.kernels:
                v = by_kernel.get(name, {}).get(key)
                if v:
                    cells.append(f"{name} {statistics.median(v):8.0f} ({min(v):.0f}-{max(v):.0f}) n={len(v)}")
            print(f"{config:14} {key:5}", " | ".join(cells))


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("kernels", nargs="+", metavar="name=kernel.elf", type=lambda a: tuple(a.split("=", 1)))
    p.add_argument("--placement", choices=("away", "core0", "both"), default="both")
    p.add_argument("--sealed", action="store_true")
    p.add_argument("--rounds", type=int, default=3)
    p.add_argument("--smp", type=int, default=2)
    p.add_argument("--only", default="")
    p.add_argument("--quiet", action="store_true")
    p.add_argument("--cpus", default="")
    args = p.parse_args()
    if any(len(k) != 2 or not Path(k[1]).is_file() for k in args.kernels):
        p.error("each kernel is name=path to a kernel.elf")
    if args.cpus:
        first, last = args.cpus.split("-")
        args.cpus = list(range(int(first), int(last) + 1))
    else:
        args.cpus = list(range(2, 2 + 2 * (args.smp + 1)))
    if len(args.cpus) < 2 * (args.smp + 1):
        p.error(f"{args.smp} vCPUs need {2 * (args.smp + 1)} host CPUs")

    with tempfile.TemporaryDirectory(prefix="urgent-latency-") as d:
        tmp = Path(d)
        lexplex = None
        if args.sealed:
            user = BENCH.parent / "user"
            watch = [*user.glob("lex*.lxl"), e2e.LXLC, *e2e.LXL_LIB.glob("crypto*.lxl")]
            lexplex = e2e._compile_cached_lxl_bin(user / "lexplex.lxl", "lexplex_mesh", tmp / "lexplex", watch)
        for place in (("away", "core0") if args.placement == "both" else (args.placement,)):
            work = tmp / place
            work.mkdir()
            isos = guest_images(work, args, place, lexplex)
            results: dict = {}
            for i in range(args.rounds):
                for name, _ in (args.kernels if i % 2 == 0 else args.kernels[::-1]):
                    one_run(work, isos, name, args, results)
                    print(f"{place}: round {i + 1}, {name} done", flush=True)
            report(args, place, results)


if __name__ == "__main__":
    main()
