#!/usr/bin/env python3
"""Reference-vs-port performance check.

Measures CPU time (user+sys) of the same applet invocations under a
reference BusyBox and a Lexell BusyBox, on a shared fixture set.  Correctness
lives in difftest.py/tmuxtest.py; this only answers "how much CPU does the
port spend compared with the C build?".

    BB_REF=~/Work/ref/busybox-dl/busybox/busybox \
        python3 busybox/tests/bench.py --bin /tmp/bb/busybox

CPU time is the median of --repeat runs, with one warm-up; wall time is shown
too but is noisy under load.  Fixtures are generated once under --fixtures.
"""
import argparse
import os
import resource
import shutil
import statistics
import subprocess
import sys
import tempfile
import time

DEFAULT_REF = os.path.expanduser("~/Work/ref/busybox-dl/busybox/busybox")
DEFAULT_FIXTURES = os.path.join(tempfile.gettempdir(), "bb-bench-fixtures")


def make_fixtures(root):
    os.makedirs(root, exist_ok=True)
    text = os.path.join(root, "text")
    if not os.path.exists(text) or os.path.getsize(text) < 20_000_000:
        with open(text, "w") as f:
            for i in range(400_000):
                f.write(f"line {i:07d} foo bar baz qux 0123456789 abcdefghijklmnop\n")
    rnd = os.path.join(root, "random")
    if not os.path.exists(rnd) or os.path.getsize(rnd) != 16 * 1024 * 1024:
        with open(rnd, "wb") as f:
            f.write(os.urandom(16 * 1024 * 1024))
    tree = os.path.join(root, "tree")
    if not os.path.isdir(tree) or len(os.listdir(tree)) < 100:
        shutil.rmtree(tree, ignore_errors=True)
        for d in range(100):
            p = os.path.join(tree, f"d{d:03d}")
            os.makedirs(p)
            for i in range(20):
                with open(os.path.join(p, f"f{i:02d}.txt"), "w") as f:
                    f.write(f"file {d} {i}\n" * 20)
    sortable = os.path.join(root, "sort")
    if not os.path.exists(sortable):
        with open(sortable, "w") as f:
            for i in range(200_000):
                f.write(f"{((i * 2654435761) & 0xffffffff):08x} key {i:06d}\n")
    bc = os.path.join(root, "bc.in")
    with open(bc, "w") as f:
        f.write("s = 0\nfor (i = 0; i < 20000; i++) s += i\ns\n")
    return text, rnd, tree, sortable, bc


def have(binary, applet):
    p = subprocess.run([binary, "--list"], stdout=subprocess.PIPE,
                       stderr=subprocess.DEVNULL, text=True)
    return applet in p.stdout.split()


def run(binary, args, stdin=None, repeat=5):
    devnull = open(os.devnull, "wb")
    one = []
    for k in range(repeat + 1):
        before = resource.getrusage(resource.RUSAGE_CHILDREN)
        t0 = time.perf_counter()
        if stdin:
            with open(stdin, "rb") as f:
                p = subprocess.run([binary] + args, stdin=f,
                                   stdout=devnull, stderr=devnull)
        else:
            p = subprocess.run([binary] + args, stdin=subprocess.DEVNULL,
                               stdout=devnull, stderr=devnull)
        wall = time.perf_counter() - t0
        after = resource.getrusage(resource.RUSAGE_CHILDREN)
        cpu = (after.ru_utime - before.ru_utime) + (after.ru_stime - before.ru_stime)
        if p.returncode != 0:
            raise RuntimeError(f"{binary} {' '.join(args)}: rc={p.returncode}")
        if k:
            one.append((cpu, wall))
    devnull.close()
    return statistics.median(x[0] for x in one), statistics.median(x[1] for x in one)


def startup(binary, repeat=300):
    devnull = open(os.devnull, "wb")
    before = resource.getrusage(resource.RUSAGE_CHILDREN)
    t0 = time.perf_counter()
    for _ in range(repeat):
        p = subprocess.run([binary, "true"], stdin=subprocess.DEVNULL,
                           stdout=devnull, stderr=devnull)
        if p.returncode != 0:
            raise RuntimeError(f"{binary} true: rc={p.returncode}")
    wall = (time.perf_counter() - t0) / repeat
    after = resource.getrusage(resource.RUSAGE_CHILDREN)
    cpu = ((after.ru_utime - before.ru_utime) + (after.ru_stime - before.ru_stime)) / repeat
    devnull.close()
    return cpu, wall


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--bin", required=True, help="Lexell BusyBox binary")
    ap.add_argument("--ref", default=os.environ.get("BB_REF", DEFAULT_REF))
    ap.add_argument("--fixtures", default=os.environ.get("BB_BENCH_FIXTURES", DEFAULT_FIXTURES))
    ap.add_argument("--repeat", type=int, default=5)
    ap.add_argument("--case", action="append", default=[],
                    help="substring filter; may be repeated")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()
    for b in (args.bin, args.ref):
        if not os.access(b, os.X_OK):
            sys.exit(f"bench: not executable: {b}")
    text, rnd, tree, sortable, bc = make_fixtures(args.fixtures)
    cases = [
        ("cat 20MB", ["cat", text], None, 5),
        ("wc -l 20MB", ["wc", "-l", text], None, 5),
        ("grep -c foo", ["grep", "-c", "foo", text], None, 5),
        ("sed s/foo/bar/g", ["sed", "s/foo/bar/g", text], None, 5),
        ("cut -f1", ["cut", "-d", " ", "-f1", text], None, 5),
        ("md5sum 16MB", ["md5sum", rnd], None, 5),
        ("sha1sum 16MB", ["sha1sum", rnd], None, 5),
        ("sha256sum 16MB", ["sha256sum", rnd], None, 5),
        ("sha512sum 16MB", ["sha512sum", rnd], None, 5),
        ("gzip -c 16MB", ["gzip", "-c", rnd], None, 3),
        ("sort 200k", ["sort", sortable], None, 3),
        ("awk sum 400k", ["awk", "{s+=$2} END{print s}", text], None, 5),
        ("find 2k files", ["find", tree], None, 5),
        ("tar cf - 2k", ["tar", "cf", "-", tree], None, 3),
        ("ash 100k loop", ["ash", "-c",
                           "i=0; while [ $i -lt 100000 ]; do i=$((i+1)); done"], None, 5),
        ("bc 20k loop", ["bc"], bc, 5),
        ("dc 30k loop", ["dc", "-e", "0 [1+ d 30000 >a]sa lax p"], None, 5),
    ]
    if args.case:
        cases = [c for c in cases if any(k in c[0] for k in args.case)]
    rows = []
    print(f"{'case':20} {'ref cpu':>9} {'port cpu':>9} {'cpu x':>6} "
          f"{'ref wall':>9} {'port wall':>9} {'wall x':>6}", flush=True)
    for name, cmd, stdin, n in cases:
        applet = cmd[0]
        if not (have(args.ref, applet) and have(args.bin, applet)):
            print(f"{name:20} {'skip: applet missing':>40}")
            continue
        rc, rw = run(args.ref, cmd, stdin, min(n, args.repeat))
        pc, pw = run(args.bin, cmd, stdin, min(n, args.repeat))
        rows.append({"case": name, "ref_cpu": rc, "port_cpu": pc,
                     "ref_wall": rw, "port_wall": pw})
        if not args.json:
            print(f"{name:20} {rc:9.4f} {pc:9.4f} {pc / rc:6.2f} "
                  f"{rw:9.4f} {pw:9.4f} {pw / rw:6.2f}", flush=True)
    rc, rw = startup(args.ref, 300)
    pc, pw = startup(args.bin, 300)
    rows.append({"case": "startup (per run)", "ref_cpu": rc, "port_cpu": pc,
                 "ref_wall": rw, "port_wall": pw})
    if args.json:
        import json
        print(json.dumps(rows, indent=1))
    else:
        print(f"{'startup (per run)':20} {rc:9.6f} {pc:9.6f} {pc / rc:6.2f} "
              f"{rw:9.6f} {pw:9.6f} {pw / rw:6.2f}")


if __name__ == "__main__":
    main()
