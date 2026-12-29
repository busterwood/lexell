#!/usr/bin/env python3
"""A team that takes all it can of the file server, beside a team that behaves.

  benchmarks/disk_shares.py [options] name=kernel.elf,lexfsd.elf [name=kernel.elf,lexfsd.elf ...]

One QEMU/KVM guest with lexfsd serving an ext4 disk, its cache 4 MiB. Team 1 has one thread.
Team 2 is hostile: 120 threads, a third reading 4 KiB at random, a third writing 4 KiB with
fsync, a third reading 1 MiB pieces in a row. Kernels take turns; each comes with its lexfsd.

  alone_read, alone_fsync, alone_stream  team 1 by itself: 4 KiB reads at random, 4 KiB
                                         writes with fsync, 1 MiB reads in a row
  busy_...                               beside the hostile team, both interactive
  myurg_read, myurg_fsync                team 1's thread urgent, the hostile team interactive
  urg_...                                the hostile team urgent, team 1 interactive
  pile_fsync                             the hostile team writing 1 MiB pieces that nobody
                                         syncs (--cache-mb large enough to hold them)
  lock_alone, lock_busy                  team 1 takes and gives up an fcntl lock on its file
  open_alone, open_busy                  team 1 opens and closes a file it has locked before;
                                         busy: a quarter of the hostile threads use flock
  rare_read, rare_fsync, rare_al...      team 1 asks once every 2 s (--rare-n times), beside
                                         the hostile team, or (al...) alone
  lone_read, _fsync, _stream, _mix       the hostile team by itself, all threads doing one
                                         thing: what one team gets of the server when it has
                                         it alone (cached: give --cache-mb 128)

max is the slowest call of a case.

p50 and p99 in us, a call refused with EAGAIN being made again at once; `ops` and `mbs` are
team 1's calls and MB a second, `again` how often it was refused in all; `h...` are the
hostile team's while team 1 measured, `hagain` its refusals a second. QEMU numbers: not the
speed of any hardware. The disk's image is in memory (--dir) behind QEMU's throttle, so that
it is a disk of a known speed. Not a gate. Run it on an idle machine.

  --only busy,urg     only these cases (by name, or the part before the first _)
  --rare-n N          calls in the rare cases (10)
  --shares A:B        the teams' shares (default 100:100); --pct N their urgent allowance
  --threads N         the hostile team's threads; --secs N per case
  --backoff US        what a refused call sleeps before it is made again (default: it only
                      yields the processor, as a team that wants all it can get would)
  --iops N, --mbps N  the disk's speed, 0 for no limit
  --cache-mb N        the server's cache
  --rounds N, --smp N (default 4), --cpus A-B (SMP + 1 host CPUs, default from CPU 2 up)

Each run's disk is checked with e2fsck.
"""
import argparse
import re
import shutil
import statistics
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path

BENCH = Path(__file__).resolve().parent
sys.path.insert(0, str(BENCH))
sys.dont_write_bytecode = True

import urgent_latency as ul  # noqa: E402
from urgent_latency import e2e  # noqa: E402


def guest_iso(tmp: Path, name: str, kernel: str, lexfsd: str, probe: Path) -> Path:
    boot = tmp / name / "boot"
    boot.mkdir(parents=True)
    shutil.copy2(kernel, boot / "kernel.elf")
    shutil.copy2(probe, boot / "probe.elf")
    # Not as a boot module: that one is started with no arguments, and takes a large cache.
    with tarfile.open(boot / "initrd.tar", "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, "bin/lexfsd", Path(lexfsd).read_bytes(), 0o755)
    (boot / "limine.conf").write_text(
        "timeout: 0\n\n/LexellKernel\n    protocol: limine\n    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/probe.elf\n    module_cmdline: probe\n"
        "    module_path: boot():/boot/initrd.tar\n    module_cmdline: initrd\n")
    iso = tmp / f"{name}.iso"
    e2e.build_limine_iso(tmp / name, iso)
    return iso


def one_run(tmp: Path, iso: Path, args, timeout: int) -> str:
    img = tmp / "disk.img"
    img.unlink(missing_ok=True)
    with open(img, "wb") as f:
        f.truncate(256 << 20)
    e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", str(img)])
    drive = f"file={img},if=none,id=nvm,format=raw"
    if args.iops:
        drive += f",throttling.iops-total={args.iops}"
    if args.mbps:
        drive += f",throttling.bps-total={args.mbps * 1000000}"
    mon = tmp / "mon"
    mon.unlink(missing_ok=True)
    with open(tmp / "log", "w") as log:
        proc = subprocess.Popen(
            ["taskset", "-c", ",".join(map(str, args.cpus)), e2e.QEMU, "-enable-kvm", "-cpu", "host",
             "-smp", str(args.smp), "-m", "1024M", "-serial", "stdio", "-no-reboot", "-display", "none",
             "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04", "-drive", drive,
             "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
             "-monitor", f"unix:{mon},server,nowait", "-cdrom", str(iso)],
            stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT)
        try:
            ul.pin(proc, mon, args.smp, args.cpus)
            proc.wait(timeout)
        except subprocess.TimeoutExpired:
            pass
        finally:
            proc.kill()
            proc.wait()
    out = (tmp / "log").read_text(errors="replace").replace("\r", "")
    if "BENCH_DONE" not in out:
        print(f"run not finished\n{out[-2000:]}")
    else:
        fsck = subprocess.run(["e2fsck", "-fn", str(img)], capture_output=True, text=True)
        if fsck.returncode != 0:
            print(f"e2fsck FAILED\n{fsck.stdout}{fsck.stderr}")
    return out


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("kernels", nargs="+", metavar="name=kernel.elf,lexfsd.elf")
    p.add_argument("--rounds", type=int, default=3)
    p.add_argument("--smp", type=int, default=4)
    p.add_argument("--cpus", default="")
    p.add_argument("--only", default="")
    p.add_argument("--shares", default="100:100")
    p.add_argument("--pct", type=int, default=25)
    p.add_argument("--threads", type=int, default=120)
    p.add_argument("--secs", type=int, default=3)
    p.add_argument("--backoff", type=int, default=0)
    p.add_argument("--rare-n", type=int, default=10)
    p.add_argument("--iops", type=int, default=20000)
    p.add_argument("--mbps", type=int, default=400)
    p.add_argument("--cache-mb", type=int, default=4)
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
    share1, share2 = args.shares.split(":")

    with tempfile.TemporaryDirectory(prefix="disk-shares-", dir=args.dir) as d:
        tmp = Path(d)
        probe = tmp / "probe.elf"
        e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wno-unused-result", "-pthread",
                         f"-DSHARE1={int(share1)}", f"-DSHARE2={int(share2)}", f"-DPCT={args.pct}",
                         f"-DTHREADS={args.threads}", f"-DSECS={args.secs}",
                         f"-DBACKOFF={args.backoff}", f'-DCACHE_MB="{args.cache_mb}"',
                         f"-DRARE_N={args.rare_n}",
                         *([f'-DONLY="{args.only}"'] if args.only else []),
                         str(BENCH / "disk_shares.c"), "-o", str(probe)])
        isos = {name: guest_iso(tmp, name, kernel, lexfsd, probe) for name, kernel, lexfsd in specs}
        names = [s[0] for s in specs]
        results: dict = {}
        for i in range(args.rounds):
            for name in (names if i % 2 == 0 else names[::-1]):
                out = one_run(tmp, isos[name], args, 120 + 40 * args.secs + 8 * args.rare_n)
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
        print(f"== shares {args.shares}, {args.threads} hostile threads, {args.smp} vCPUs, disk "
              f"{args.iops} iops {args.mbps} MB/s, {args.rounds} rounds; QEMU numbers, median (range)")
        for config, by_kernel in results.items():
            for key in ("p50", "p99", "max", "ops", "mbs", "again", "fail", "hops", "hmbs", "hagain", "hfail"):
                cells, any_value = [], False
                for name in names:
                    v = by_kernel.get(name, {}).get(key)
                    if v:
                        any_value |= any(v)
                        cells.append(f"{name} {statistics.median(v):8.0f} ({min(v):.0f}-{max(v):.0f})")
                if cells and (any_value or key in ("p50", "p99", "ops", "again")):
                    print(f"{config:12} {key:6}", " | ".join(cells))


if __name__ == "__main__":
    main()
