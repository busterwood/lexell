#!/usr/bin/env python3
"""Reproducible Head-to-Head Linux vs. LexKernel KVM Benchmark Suite (Milestones P1 & P4B).

Compares LexellKernel against host Linux under identical QEMU/KVM virtual hardware:
  Suite 1: WLM Tail Latency Under 100% Disk + CPU Saturation
  Suite 2: Cross-Core Bulk IPC (Zero-Copy LXL_OP_GRANT_PAGES vs. Linux cross-core pipe())
  Suite 3: Verified Disk-to-Net Serving (BLK_READ_4K->VERIFY_CRC32C->NET_SEND vs. pread+CRC32C+send)
  Suite 4: Syscall, Context-Switch & VM Fault Microbenchmarks (getpid, pipe ping-pong, mmap+fault+munmap)
  Suite 5: Multi-Core SMP Scaling (2 -> 4 vCPUs concurrent mmap+fault+munmap+getpid)
  Suite 6: Persistent ext4 Durability (Ring-3 lexfsd vs. Linux Ring-0 ext4, verified with e2fsck -fn)

Saves machine-readable JSON to benchmarks/results_latest.json and prints a markdown summary table.
"""

from __future__ import annotations

import datetime
import gzip
import json
import os
from pathlib import Path
import platform
import re
import shutil
import socket
import statistics
import struct
import subprocess
import sys
import tarfile
import tempfile
import threading
import time

BENCH_DIR = Path(__file__).resolve().parent
KERNEL_POC = BENCH_DIR.parent
TESTS_DIR = KERNEL_POC / "tests"
sys.path.insert(0, str(TESTS_DIR))

import test_kvm_e2e as e2e  # noqa: E402

RUNS_PER_SUITE = int(os.environ.get("BENCH_RUNS") or "3")


def find_linux_vmlinuz() -> Path:
    env_v = os.environ.get("LINUX_VMLINUZ")
    if env_v:
        p = Path(env_v)
        if p.is_file():
            return p
        raise RuntimeError(f"LINUX_VMLINUZ does not exist: {p}")

    rel = platform.release()
    candidate = Path(f"/usr/lib/modules/{rel}/vmlinuz")
    if candidate.is_file():
        return candidate

    matches = sorted(Path("/usr/lib/modules").glob("*/vmlinuz"))
    if matches:
        return matches[-1]
    raise RuntimeError("Could not locate Linux vmlinuz under /usr/lib/modules/*/vmlinuz")


def find_kmod_path(rel: str, rel_subpath: str) -> Path:
    base = Path(f"/usr/lib/modules/{rel}/kernel") / rel_subpath
    for ext in (".ko.zst", ".ko.xz", ".ko"):
        p = Path(str(base) + ext)
        if p.is_file():
            return p
    raise RuntimeError(f"Missing kernel module {base}(.ko.zst|.ko)")


def decompress_kmod(kmod_path: Path) -> bytes:
    if kmod_path.suffix == ".zst":
        res = subprocess.run(
            ["zstd", "-d", "-c", str(kmod_path)],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            check=True,
        )
        return res.stdout
    if kmod_path.suffix == ".xz":
        res = subprocess.run(
            ["xz", "-d", "-c", str(kmod_path)],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            check=True,
        )
        return res.stdout
    return kmod_path.read_bytes()


def build_cpio_newc_gz(entries: list[tuple[str, int, bytes]]) -> bytes:
    """Build a gzip-compressed SVR4 cpio (newc) archive purely in Python."""
    buf = bytearray()
    ino = 1

    def add_entry(name: str, mode: int, data: bytes) -> None:
        nonlocal ino
        name_b = name.encode("utf-8") + b"\x00"
        namesize = len(name_b)
        filesize = len(data)
        nlink = 2 if (mode & 0o170000) == 0o040000 else 1
        hdr = (
            f"070701"
            f"{ino:08x}"
            f"{mode:08x}"
            f"{0:08x}"
            f"{0:08x}"
            f"{nlink:08x}"
            f"{0:08x}"
            f"{filesize:08x}"
            f"{0:08x}"
            f"{0:08x}"
            f"{0:08x}"
            f"{0:08x}"
            f"{namesize:08x}"
            f"{0:08x}"
        ).encode("ascii")
        ino += 1
        buf.extend(hdr)
        buf.extend(name_b)
        while len(buf) % 4 != 0:
            buf.append(0)
        if filesize > 0:
            buf.extend(data)
            while len(buf) % 4 != 0:
                buf.append(0)

    for name, mode, data in entries:
        add_entry(name, mode, data)
    add_entry("TRAILER!!!", 0, b"")
    while len(buf) % 512 != 0:
        buf.append(0)
    return gzip.compress(bytes(buf), compresslevel=1)


def make_test_disk(disk_path: Path, size_bytes: int = 1024 * 1024) -> bytes:
    blocks = bytearray(size_bytes)
    for b in range(24):
        base = b * 4096
        for i in range(4096):
            blocks[base + i] = (b * 37 + i * 13 + 7) & 0xFF
    data = bytes(blocks)
    disk_path.write_bytes(data)
    return data


def build_lexkernel_iso(
    workdir: Path,
    kernel_elf: Path,
    mod0_elf: Path,
    mod0_name: str,
    mod1_elf: Path | None = None,
    mod1_name: str | None = None,
    extra_modules: list[tuple[Path, str]] | tuple[tuple[Path, str], ...] = (),
) -> Path:
    iso_root = workdir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kernel_elf, boot_dir / "kernel.elf")
    shutil.copy2(mod0_elf, boot_dir / f"{mod0_name}.elf")
    conf = (
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        f"    module_path: boot():/boot/{mod0_name}.elf\n"
        f"    module_cmdline: {mod0_name}\n"
    )
    if mod1_elf is not None and mod1_name is not None:
        shutil.copy2(mod1_elf, boot_dir / f"{mod1_name}.elf")
        conf += (
            f"    module_path: boot():/boot/{mod1_name}.elf\n"
            f"    module_cmdline: {mod1_name}\n"
        )
    for mod_elf, mod_cmdline in extra_modules:
        dst_name = mod_elf.name
        shutil.copy2(mod_elf, boot_dir / dst_name)
        conf += (
            f"    module_path: boot():/boot/{dst_name}\n"
            f"    module_cmdline: {mod_cmdline}\n"
        )
    (boot_dir / "limine.conf").write_text(conf)
    iso_path = workdir / "kernel.iso"
    e2e.build_limine_iso(iso_root, iso_path)
    return iso_path


def run_linux_vm(
    vmlinuz: Path,
    initrd_path: Path,
    disk_path: Path,
    *,
    timeout: int = 60,
    smp: int = 2,
    extra_args: list[str] | tuple[str, ...] = (),
) -> tuple[int, str]:
    cmd = [
        e2e.QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", str(smp),
        "-m", "512M",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-drive", f"file={disk_path},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
        *extra_args,
        "-kernel", str(vmlinuz),
        "-initrd", str(initrd_path),
        "-append", "console=ttyS0 quiet rdinit=/init panic=-1",
    ]
    res = subprocess.run(
        cmd,
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    clean_log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        clean_log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")
    return res.returncode, clean_log


def median_dict(runs: list[dict[str, float | int]]) -> dict[str, float | int]:
    out: dict[str, float | int] = {}
    for k in runs[0]:
        vals = [r[k] for r in runs]
        if isinstance(vals[0], int):
            out[k] = int(statistics.median(vals))
        else:
            out[k] = float(statistics.median(vals))
    return out


def run_suite1_wlm(
    tmpdir: Path,
    kernel_elf: Path,
    vmlinuz: Path,
    lex_wlm_elf: Path,
    linux_wlm_elf: Path,
) -> dict[str, object]:
    print(f"[Suite 1] WLM Tail Latency Under 100% Disk + CPU Saturation ({RUNS_PER_SUITE} runs each)...")
    s1_dir = tmpdir / "suite1_wlm"
    s1_dir.mkdir(parents=True, exist_ok=True)
    disk = s1_dir / "disk.raw"
    make_test_disk(disk)

    lex_iso = build_lexkernel_iso(s1_dir / "lex", kernel_elf, lex_wlm_elf, "phase19_wlm_bench")

    initrd_linux = s1_dir / "linux_wlm_initrd.cpio.gz"
    initrd_linux.write_bytes(build_cpio_newc_gz([
        ("init", 0o100755, linux_wlm_elf.read_bytes()),
    ]))

    lex_runs: list[dict[str, int]] = []
    for r in range(RUNS_PER_SUITE):
        rc, log = e2e.run_qemu_iso(lex_iso, disk, timeout=60)
        if rc != 33:
            raise RuntimeError(f"LexKernel WLM run {r} failed rc={rc}\n{log}")
        m = re.search(
            r"^WLM_BENCH_PASS\s+unloaded_p50_us=(\d+)\s+unloaded_p99_us=(\d+)\s+"
            r"loaded_p50_us=(\d+)\s+loaded_p99_us=(\d+)\s+batch_ops=(\d+)\b",
            log,
            re.MULTILINE,
        )
        m_max = re.search(r"unloaded_max=(\d+)us\s+loaded_max=(\d+)us", log)
        if not m or not m_max:
            raise RuntimeError(f"LexKernel WLM run {r} missing markers\n{log}")
        u50, u99, l50, l99, bops = (int(x) for x in m.groups())
        umax, lmax = (int(x) for x in m_max.groups())
        lex_runs.append({
            "unloaded_p50_us": u50,
            "unloaded_p99_us": u99,
            "unloaded_max_us": umax,
            "loaded_p50_us": l50,
            "loaded_p99_us": l99,
            "loaded_max_us": lmax,
            "batch_ops": bops,
        })
        print(f"  LexKernel run {r+1}: unloaded=({u50}/{u99}/{umax} us) loaded=({l50}/{l99}/{lmax} us) batch_ops={bops}")

    lin_runs: list[dict[str, int]] = []
    for r in range(RUNS_PER_SUITE):
        rc, log = run_linux_vm(vmlinuz, initrd_linux, disk, timeout=60)
        if rc != 0:
            raise RuntimeError(f"Linux WLM run {r} failed rc={rc}\n{log}")
        m = re.search(
            r"^LINUX_WLM_BENCH_PASS\s+unloaded_p50_us=(\d+)\s+unloaded_p99_us=(\d+)\s+unloaded_max_us=(\d+)\s+"
            r"loaded_p50_us=(\d+)\s+loaded_p99_us=(\d+)\s+loaded_max_us=(\d+)\s+batch_ops=(\d+)\b",
            log,
            re.MULTILINE,
        )
        if not m:
            raise RuntimeError(f"Linux WLM run {r} missing marker\n{log}")
        u50, u99, umax, l50, l99, lmax, bops = (int(x) for x in m.groups())
        lin_runs.append({
            "unloaded_p50_us": u50,
            "unloaded_p99_us": u99,
            "unloaded_max_us": umax,
            "loaded_p50_us": l50,
            "loaded_p99_us": l99,
            "loaded_max_us": lmax,
            "batch_ops": bops,
        })
    return {
        "lexkernel": {"runs": lex_runs, "median": median_dict(lex_runs)},
        "linux": {"runs": lin_runs, "median": median_dict(lin_runs)},
    }


def run_suite2_ipc(
    tmpdir: Path,
    kernel_elf: Path,
    vmlinuz: Path,
    lex_cons_elf: Path,
    lex_prod_elf: Path,
    linux_ipc_elf: Path,
) -> dict[str, object]:
    print(f"[Suite 2] Cross-Core Bulk IPC: Zero-Copy Grants vs. Linux pipe() ({RUNS_PER_SUITE} runs each)...")
    s2_dir = tmpdir / "suite2_ipc"
    s2_dir.mkdir(parents=True, exist_ok=True)
    disk = s2_dir / "disk.raw"
    make_test_disk(disk)

    lex_iso = build_lexkernel_iso(
        s2_dir / "lex",
        kernel_elf,
        lex_cons_elf,
        "bench_grant_consumer",
        lex_prod_elf,
        "bench_grant_producer",
    )

    initrd_linux = s2_dir / "linux_ipc_initrd.cpio.gz"
    initrd_linux.write_bytes(build_cpio_newc_gz([
        ("init", 0o100755, linux_ipc_elf.read_bytes()),
    ]))

    lex_runs: list[dict[str, int]] = []
    for r in range(RUNS_PER_SUITE):
        rc, log = e2e.run_qemu_iso(lex_iso, disk, timeout=60)
        if rc != 33:
            raise RuntimeError(f"LexKernel IPC run {r} failed rc={rc}\n{log}")
        m = re.search(
            r"^GRANT_BENCH_PASS\s+share_ro_64k_p50_us=(\d+)\s+share_ro_64k_p99_us=(\d+)\s+"
            r"share_ro_64k_min_us=(\d+)\s+share_ro_64k_avg_ns=(\d+)\s+"
            r"move_32k_p50_us=(\d+)\s+move_32k_p99_us=(\d+)\s+"
            r"move_32k_min_us=(\d+)\s+move_32k_avg_ns=(\d+)\s+copies=(\d+)\b",
            log,
            re.MULTILINE,
        )
        if not m:
            raise RuntimeError(f"LexKernel IPC run {r} missing marker\n{log}")
        s50, s99, smin, savg, m50, m99, mmin, mavg, copies = (int(x) for x in m.groups())
        lex_runs.append({
            "share_ro_64k_p50_us": s50,
            "share_ro_64k_p99_us": s99,
            "share_ro_64k_min_us": smin,
            "share_ro_64k_avg_ns": savg,
            "move_32k_p50_us": m50,
            "move_32k_p99_us": m99,
            "move_32k_min_us": mmin,
            "move_32k_avg_ns": mavg,
            "bytes_copied": copies,
        })
        print(f"  LexKernel run {r+1}: 64K_SHARE_RO=({s50}/{s99} us) 32K_MOVE=({m50}/{m99} us) bytes_copied={copies}")

    lin_runs: list[dict[str, int]] = []
    for r in range(RUNS_PER_SUITE):
        rc, log = run_linux_vm(vmlinuz, initrd_linux, disk, timeout=60)
        if rc != 0:
            raise RuntimeError(f"Linux IPC run {r} failed rc={rc}\n{log}")
        m = re.search(
            r"^LINUX_IPC_BENCH_PASS\s+pipe_64k_p50_us=(\d+)\s+pipe_64k_p99_us=(\d+)\s+"
            r"pipe_64k_min_us=(\d+)\s+pipe_64k_avg_ns=(\d+)\s+"
            r"pipe_32k_p50_us=(\d+)\s+pipe_32k_p99_us=(\d+)\s+"
            r"pipe_32k_min_us=(\d+)\s+pipe_32k_avg_ns=(\d+)\s+"
            r"payload_bytes=(\d+)\s+bytes_copied=(\d+)\b",
            log,
            re.MULTILINE,
        )
        if not m:
            raise RuntimeError(f"Linux IPC run {r} missing marker\n{log}")
        p64_50, p64_99, p64_min, p64_avg, p32_50, p32_99, p32_min, p32_avg, pbytes, bcopied = (
            int(x) for x in m.groups()
        )
        lin_runs.append({
            "pipe_64k_p50_us": p64_50,
            "pipe_64k_p99_us": p64_99,
            "pipe_64k_min_us": p64_min,
            "pipe_64k_avg_ns": p64_avg,
            "pipe_32k_p50_us": p32_50,
            "pipe_32k_p99_us": p32_99,
            "pipe_32k_min_us": p32_min,
            "pipe_32k_avg_ns": p32_avg,
            "payload_bytes": pbytes,
            "bytes_copied": bcopied,
        })
    return {
        "lexkernel": {"runs": lex_runs, "median": median_dict(lex_runs)},
        "linux": {"runs": lin_runs, "median": median_dict(lin_runs)},
    }


def run_chain_vm(
    cmd: list[str],
    listen_marker: str,
    port: int,
    expected_blocks: list[bytes],
    expected_rc: int,
) -> dict[str, int]:
    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    log_lines: list[str] = []
    listen_ev = threading.Event()

    def reader() -> None:
        assert proc.stdout is not None
        for line in proc.stdout:
            clean = line.replace("\r", "")
            log_lines.append(clean)
            if listen_marker in clean:
                listen_ev.set()

    thr = threading.Thread(target=reader, daemon=True)
    thr.start()

    try:
        if not listen_ev.wait(timeout=30.0):
            raise RuntimeError(f"Timed out waiting for {listen_marker!r}\n" + "".join(log_lines))

        rtts_us: list[int] = []
        with socket.create_connection(("127.0.0.1", port), timeout=10.0) as s:
            s.settimeout(10.0)
            s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            for i in range(104):
                blk = i & 15
                t0 = time.perf_counter_ns()
                s.sendall(struct.pack("<I", blk))
                got = bytearray()
                while len(got) < 4096:
                    chunk = s.recv(4096 - len(got))
                    if not chunk:
                        raise RuntimeError(f"Unexpected EOF at req {i} after {len(got)} bytes")
                    got.extend(chunk)
                t1 = time.perf_counter_ns()
                if bytes(got) != expected_blocks[blk]:
                    raise RuntimeError(f"Payload mismatch at req {i} (blk {blk})")
                if i >= 4:
                    rtts_us.append(max(1, int((t1 - t0) // 1000)))

        rc = proc.wait(timeout=30)
        thr.join(timeout=5.0)
    except Exception as exc:
        time.sleep(0.3)
        raise RuntimeError(f"httpd bench failed ({exc})\n--- VM log ---\n" + "".join(log_lines)) from exc
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=5)
            thr.join(timeout=2.0)

    log = "".join(log_lines)
    if rc != expected_rc:
        raise RuntimeError(f"Chain VM exited rc={rc} (expected {expected_rc})\n{log}")

    m = re.search(
        r"^CHAIN_BENCH_PASS\s+os=(\w+)\s+reqs=(\d+)\s+p50_us=(\d+)\s+p99_us=(\d+)\s+"
        r"min_us=(\d+)\s+avg_ns=(\d+)\s+io_syscalls_per_req=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not m:
        raise RuntimeError(f"Missing CHAIN_BENCH_PASS marker\n{log}")

    rtts_us.sort()
    return {
        "p50_us": int(m.group(3)),
        "p99_us": int(m.group(4)),
        "min_us": int(m.group(5)),
        "avg_ns": int(m.group(6)),
        "io_syscalls_per_req": int(m.group(7)),
        "host_rtt_p50_us": rtts_us[len(rtts_us) // 2],
        "host_rtt_p99_us": rtts_us[(len(rtts_us) * 99) // 100],
    }


def alloc_ephemeral_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
        probe.bind(("127.0.0.1", 0))
        return int(probe.getsockname()[1])


def run_suite3_chain(
    tmpdir: Path,
    kernel_elf: Path,
    vmlinuz: Path,
    lex_chain_elf: Path,
    linux_chain_elf: Path,
) -> dict[str, object]:
    print(f"[Suite 3] Verified Disk-to-Net Serving (100 x 4 KiB BLK->CRC32C->TCP, {RUNS_PER_SUITE} runs each)...")
    s3_dir = tmpdir / "suite3_chain"
    s3_dir.mkdir(parents=True, exist_ok=True)
    disk = s3_dir / "disk.raw"
    disk_bytes = make_test_disk(disk)
    expected_blocks = [disk_bytes[b * 4096:(b + 1) * 4096] for b in range(16)]

    lex_iso = build_lexkernel_iso(s3_dir / "lex", kernel_elf, lex_chain_elf, "bench_chain_lexkernel")

    rel = vmlinuz.parent.name
    ko_failover = decompress_kmod(find_kmod_path(rel, "net/core/failover"))
    ko_net_failover = decompress_kmod(find_kmod_path(rel, "drivers/net/net_failover"))
    ko_virtio_net = decompress_kmod(find_kmod_path(rel, "drivers/net/virtio_net"))

    initrd_linux = s3_dir / "linux_chain_initrd.cpio.gz"
    initrd_linux.write_bytes(build_cpio_newc_gz([
        ("lib", 0o040755, b""),
        ("lib/modules", 0o040755, b""),
        ("lib/modules/failover.ko", 0o100644, ko_failover),
        ("lib/modules/net_failover.ko", 0o100644, ko_net_failover),
        ("lib/modules/virtio_net.ko", 0o100644, ko_virtio_net),
        ("init", 0o100755, linux_chain_elf.read_bytes()),
    ]))

    lex_runs: list[dict[str, int]] = []
    for r in range(RUNS_PER_SUITE):
        port = alloc_ephemeral_port()
        cmd = [
            e2e.QEMU,
            "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "512M",
            "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
            "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
            "-drive", f"file={disk},if=none,id=nvm,format=raw",
            "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
            "-netdev", f"user,id=n0,hostfwd=tcp:127.0.0.1:{port}-:8082",
            "-device", "virtio-net-pci,netdev=n0,disable-legacy=on",
            "-cdrom", str(lex_iso),
        ]
        res = run_chain_vm(cmd, "listening on 0.0.0.0:8082", port, expected_blocks, 33)
        lex_runs.append(res)
        print(
            f"  LexKernel run {r+1}: srv=({res['p50_us']}/{res['p99_us']} us) "
            f"host_rtt=({res['host_rtt_p50_us']}/{res['host_rtt_p99_us']} us) "
            f"io_syscalls/req={res['io_syscalls_per_req']}"
        )

    lin_runs: list[dict[str, int]] = []
    for r in range(RUNS_PER_SUITE):
        port = alloc_ephemeral_port()
        cmd = [
            e2e.QEMU,
            "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "512M",
            "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
            "-drive", f"file={disk},if=none,id=nvm,format=raw",
            "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
            "-netdev", f"user,id=n0,hostfwd=tcp:127.0.0.1:{port}-:8082",
            "-device", "virtio-net-pci,netdev=n0,disable-legacy=on",
            "-kernel", str(vmlinuz),
            "-initrd", str(initrd_linux),
            "-append", "console=ttyS0 quiet rdinit=/init panic=-1",
        ]
        res = run_chain_vm(cmd, "listening on 0.0.0.0:8082", port, expected_blocks, 0)
        lin_runs.append(res)
        print(
            f"  Linux     run {r+1}: srv=({res['p50_us']}/{res['p99_us']} us) "
            f"host_rtt=({res['host_rtt_p50_us']}/{res['host_rtt_p99_us']} us) "
            f"io_syscalls/req={res['io_syscalls_per_req']}"
        )

    return {
        "lexkernel": {"runs": lex_runs, "median": median_dict(lex_runs)},
        "linux": {"runs": lin_runs, "median": median_dict(lin_runs)},
    }


def parse_bench_s4(log: str, expected_os: str) -> dict[str, int]:
    m = re.search(
        r"^BENCH_S4\s+os=(\w+)\s+tsc_per_us=[0-9.]+\s+"
        r"getpid_avg_ns=(\d+)\s+getpid_p50_ns=(\d+)\s+getpid_p99_ns=(\d+)\s+"
        r"pipe_p50_us=(\d+)\s+pipe_p99_us=(\d+)\s+pipe_p50_ns=(\d+)\s+pipe_p99_ns=(\d+)\s+pipe_avg_ns=(\d+)\s+"
        r"mmap_p50_us=(\d+)\s+mmap_p99_us=(\d+)\s+mmap_p50_ns=(\d+)\s+mmap_p99_ns=(\d+)\s+mmap_avg_ns=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not m or m.group(1) != expected_os:
        raise RuntimeError(f"Missing or mismatched BENCH_S4 marker (expected os={expected_os})\n{log}")
    vals = [int(x) for x in m.groups()[1:]]
    return {
        "getpid_avg_ns": vals[0],
        "getpid_p50_ns": vals[1],
        "getpid_p99_ns": vals[2],
        "pipe_p50_us": vals[3],
        "pipe_p99_us": vals[4],
        "pipe_p50_ns": vals[5],
        "pipe_p99_ns": vals[6],
        "pipe_avg_ns": vals[7],
        "mmap_p50_us": vals[8],
        "mmap_p99_us": vals[9],
        "mmap_p50_ns": vals[10],
        "mmap_p99_ns": vals[11],
        "mmap_avg_ns": vals[12],
    }


def run_suite4_syscall_ctx(
    tmpdir: Path,
    kernel_elf: Path,
    vmlinuz: Path,
    bench_s4_elf: Path,
) -> dict[str, object]:
    print(f"[Suite 4] Syscall, Context-Switch & VM Fault Microbenchmarks ({RUNS_PER_SUITE} runs each)...")
    s4_dir = tmpdir / "suite4_syscall_ctx"
    s4_dir.mkdir(parents=True, exist_ok=True)
    disk = s4_dir / "disk.raw"
    make_test_disk(disk)

    lex_iso = build_lexkernel_iso(s4_dir / "lex", kernel_elf, bench_s4_elf, "bench_syscall_ctx")

    initrd_linux = s4_dir / "linux_s4_initrd.cpio.gz"
    initrd_linux.write_bytes(build_cpio_newc_gz([
        ("init", 0o100755, bench_s4_elf.read_bytes()),
    ]))

    lex_runs: list[dict[str, int]] = []
    for r in range(RUNS_PER_SUITE):
        rc, log = e2e.run_qemu_iso(lex_iso, disk, timeout=60, smp=2)
        if rc != 33:
            raise RuntimeError(f"LexKernel Suite 4 run {r} failed rc={rc}\n{log}")
        d = parse_bench_s4(log, "lexkernel")
        lex_runs.append(d)
        print(
            f"  LexKernel run {r+1}: getpid=({d['getpid_avg_ns']}/{d['getpid_p50_ns']}/{d['getpid_p99_ns']} ns) "
            f"pipe_rt=({d['pipe_p50_us']}/{d['pipe_p99_us']} us) mmap_fault=({d['mmap_p50_us']}/{d['mmap_p99_us']} us)"
        )

    lin_runs: list[dict[str, int]] = []
    for r in range(RUNS_PER_SUITE):
        rc, log = run_linux_vm(vmlinuz, initrd_linux, disk, timeout=60, smp=2)
        if rc != 0:
            raise RuntimeError(f"Linux Suite 4 run {r} failed rc={rc}\n{log}")
        d = parse_bench_s4(log, "linux")
        lin_runs.append(d)
        print(
            f"  Linux     run {r+1}: getpid=({d['getpid_avg_ns']}/{d['getpid_p50_ns']}/{d['getpid_p99_ns']} ns) "
            f"pipe_rt=({d['pipe_p50_us']}/{d['pipe_p99_us']} us) mmap_fault=({d['mmap_p50_us']}/{d['mmap_p99_us']} us)"
        )

    return {
        "lexkernel": {"runs": lex_runs, "median": median_dict(lex_runs)},
        "linux": {"runs": lin_runs, "median": median_dict(lin_runs)},
    }


def parse_bench_s5(log: str, expected_os: str, expected_threads: int) -> dict[str, float | int]:
    m = re.search(
        r"^BENCH_S5\s+os=(\w+)\s+threads=(\d+)\s+total_iters=(\d+)\s+tsc_per_us=[0-9.]+\s+"
        r"iter_p50_us=(\d+)\s+iter_p99_us=(\d+)\s+iter_p50_ns=(\d+)\s+iter_p99_ns=(\d+)\s+"
        r"elapsed_us=(\d+)\s+elapsed_ms=([0-9.]+)\s+iters_per_sec=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not m or m.group(1) != expected_os or int(m.group(2)) != expected_threads:
        raise RuntimeError(
            f"Missing or mismatched BENCH_S5 marker (expected os={expected_os}, threads={expected_threads})\n{log}"
        )
    return {
        "threads": int(m.group(2)),
        "total_iters": int(m.group(3)),
        "iter_p50_us": int(m.group(4)),
        "iter_p99_us": int(m.group(5)),
        "iter_p50_ns": int(m.group(6)),
        "iter_p99_ns": int(m.group(7)),
        "elapsed_us": int(m.group(8)),
        "elapsed_ms": float(m.group(9)),
        "iters_per_sec": int(m.group(10)),
    }


def run_suite5_smp_scaling(
    tmpdir: Path,
    kernel_elf: Path,
    vmlinuz: Path,
    bench_s5_elf: Path,
) -> dict[str, object]:
    print(f"[Suite 5] Multi-Core SMP Scaling (-smp 2 and -smp 4, {RUNS_PER_SUITE} runs each)...")
    s5_dir = tmpdir / "suite5_smp_scaling"
    s5_dir.mkdir(parents=True, exist_ok=True)
    disk = s5_dir / "disk.raw"
    make_test_disk(disk)

    lex_iso = build_lexkernel_iso(s5_dir / "lex", kernel_elf, bench_s5_elf, "bench_smp_scaling")

    initrd_linux = s5_dir / "linux_s5_initrd.cpio.gz"
    initrd_linux.write_bytes(build_cpio_newc_gz([
        ("init", 0o100755, bench_s5_elf.read_bytes()),
    ]))

    out: dict[str, object] = {}
    for smp in (2, 4):
        lex_runs: list[dict[str, float | int]] = []
        for r in range(RUNS_PER_SUITE):
            rc, log = e2e.run_qemu_iso(lex_iso, disk, timeout=90, smp=smp)
            if rc != 33:
                raise RuntimeError(f"LexKernel Suite 5 (smp={smp}) run {r} failed rc={rc}\n{log}")
            d = parse_bench_s5(log, "lexkernel", smp)
            lex_runs.append(d)
            print(
                f"  LexKernel smp={smp} run {r+1}: iter=({d['iter_p50_us']}/{d['iter_p99_us']} us) "
                f"elapsed={d['elapsed_ms']:.2f} ms throughput={d['iters_per_sec']} iters/s"
            )

        lin_runs: list[dict[str, float | int]] = []
        for r in range(RUNS_PER_SUITE):
            rc, log = run_linux_vm(vmlinuz, initrd_linux, disk, timeout=90, smp=smp)
            if rc != 0:
                raise RuntimeError(f"Linux Suite 5 (smp={smp}) run {r} failed rc={rc}\n{log}")
            d = parse_bench_s5(log, "linux", smp)
            lin_runs.append(d)
            print(
                f"  Linux     smp={smp} run {r+1}: iter=({d['iter_p50_us']}/{d['iter_p99_us']} us) "
                f"elapsed={d['elapsed_ms']:.2f} ms throughput={d['iters_per_sec']} iters/s"
            )

        out[f"smp{smp}"] = {
            "lexkernel": {"runs": lex_runs, "median": median_dict(lex_runs)},
            "linux": {"runs": lin_runs, "median": median_dict(lin_runs)},
        }

    return out


def make_ext4_disk(disk_path: Path, size_mb: int = 16) -> None:
    disk_path.write_bytes(b"\0" * (size_mb * 1024 * 1024))
    e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "bench4", str(disk_path)])


def parse_bench_s6(log: str, expected_os: str) -> dict[str, float | int]:
    m = re.search(
        r"^BENCH_S6\s+os=(\w+)\s+tsc_per_us=[0-9.]+\s+"
        r"cwrite_p50_us=(\d+)\s+cwrite_p99_us=(\d+)\s+"
        r"seq_write_us=(\d+)\s+seq_write_ms=([0-9.]+)\s+"
        r"seq_read_us=(\d+)\s+seq_read_ms=([0-9.]+)\s+"
        r"sunlink_p50_us=(\d+)\s+sunlink_p99_us=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not m or m.group(1) != expected_os:
        raise RuntimeError(f"Missing or mismatched BENCH_S6 marker (expected os={expected_os})\n{log}")
    return {
        "cwrite_p50_us": int(m.group(2)),
        "cwrite_p99_us": int(m.group(3)),
        "seq_write_us": int(m.group(4)),
        "seq_write_ms": float(m.group(5)),
        "seq_read_us": int(m.group(6)),
        "seq_read_ms": float(m.group(7)),
        "sunlink_p50_us": int(m.group(8)),
        "sunlink_p99_us": int(m.group(9)),
    }


def run_suite6_ext4(
    tmpdir: Path,
    kernel_elf: Path,
    vmlinuz: Path,
    lexfsd_elf: Path,
    bench_s6_elf: Path,
) -> dict[str, object]:
    print(f"[Suite 6] Persistent ext4 Durability (Ring-3 lexfsd vs. Linux 7.3.6 Ring-0 ext4, {RUNS_PER_SUITE} runs each)...")
    s6_dir = tmpdir / "suite6_ext4"
    s6_dir.mkdir(parents=True, exist_ok=True)

    lex_iso = build_lexkernel_iso(
        s6_dir / "lex",
        kernel_elf,
        bench_s6_elf,
        "bench_ext4",
        extra_modules=[(lexfsd_elf, "lexfsd")],
    )

    initrd_linux = s6_dir / "linux_s6_initrd.cpio.gz"
    initrd_linux.write_bytes(build_cpio_newc_gz([
        ("init", 0o100755, bench_s6_elf.read_bytes()),
    ]))

    lex_runs: list[dict[str, float | int]] = []
    for r in range(RUNS_PER_SUITE):
        lex_disk = s6_dir / f"lex_ext4_r{r}.img"
        make_ext4_disk(lex_disk)
        rc, log = e2e.run_qemu_iso(lex_iso, lex_disk, timeout=120, smp=2)
        if rc != 33:
            raise RuntimeError(f"LexKernel Suite 6 run {r} failed rc={rc}\n{log}")
        d = parse_bench_s6(log, "lexkernel")
        fsck = e2e.run_checked(["e2fsck", "-fn", str(lex_disk)])
        if fsck.returncode != 0:
            raise RuntimeError(f"e2fsck -fn failed on LexKernel disk run {r}\n{fsck.stdout}\n{fsck.stderr}")
        lex_runs.append(d)
        print(
            f"  LexKernel run {r+1}: 4K+fsync=({d['cwrite_p50_us']}/{d['cwrite_p99_us']} us) "
            f"1M_wr={d['seq_write_ms']:.2f}ms 1M_rd={d['seq_read_ms']:.2f}ms "
            f"stat+unlink=({d['sunlink_p50_us']}/{d['sunlink_p99_us']} us) [e2fsck OK]"
        )

    lin_runs: list[dict[str, float | int]] = []
    for r in range(RUNS_PER_SUITE):
        lin_disk = s6_dir / f"lin_ext4_r{r}.img"
        make_ext4_disk(lin_disk)
        rc, log = run_linux_vm(vmlinuz, initrd_linux, lin_disk, timeout=120, smp=2)
        if rc != 0:
            raise RuntimeError(f"Linux Suite 6 run {r} failed rc={rc}\n{log}")
        d = parse_bench_s6(log, "linux")
        lin_runs.append(d)
        print(
            f"  Linux     run {r+1}: 4K+fsync=({d['cwrite_p50_us']}/{d['cwrite_p99_us']} us) "
            f"1M_wr={d['seq_write_ms']:.2f}ms 1M_rd={d['seq_read_ms']:.2f}ms "
            f"stat+unlink=({d['sunlink_p50_us']}/{d['sunlink_p99_us']} us)"
        )

    return {
        "lexkernel": {"runs": lex_runs, "median": median_dict(lex_runs)},
        "linux": {"runs": lin_runs, "median": median_dict(lin_runs)},
    }


def make_lexdb_disk(disk_path: Path, bin_dir: Path) -> None:
    gen_bin = bin_dir / "gen_lexdb_disk"
    if not gen_bin.exists():
        gen_c = bin_dir / "gen_lexdb_disk.c"
        gen_c.write_text(
            "#include <stdint.h>\n"
            "#include <stdio.h>\n"
            "#include <string.h>\n"
            "struct Tuple { uint64_t key, val; };\n"
            "struct Page {\n"
            "    uint32_t magic, page_id, level, num_tuples;\n"
            "    uint64_t lsn;\n"
            "    uint8_t pad_hdr[40];\n"
            "    struct Tuple tuples[250];\n"
            "    uint8_t pad_tail[24];\n"
            "    uint32_t crc32c, crc_tag;\n"
            "};\n"
            "static uint32_t hw_crc32c(const void *buf, size_t len) {\n"
            "    uint64_t crc = 0xffffffffULL;\n"
            "    const uint64_t *p = (const uint64_t *)buf;\n"
            "    for (size_t i = 0; i < (len >> 3); i++)\n"
            "        __asm__ volatile(\"crc32q %1, %0\" : \"+r\"(crc) : \"rm\"(p[i]));\n"
            "    return (uint32_t)(crc ^ 0xffffffffULL);\n"
            "}\n"
            "int main(int argc, char **argv) {\n"
            "    if (argc != 2) return 1;\n"
            "    FILE *f = fopen(argv[1], \"wb\");\n"
            "    if (!f) return 2;\n"
            "    struct Page pg;\n"
            "    for (uint32_t p = 0; p < 2048U; p++) {\n"
            "        memset(&pg, 0, sizeof(pg));\n"
            "        pg.magic = 0x4C584442U; pg.page_id = p; pg.level = 0;\n"
            "        pg.num_tuples = 250U; pg.lsn = 1000ULL + p; pg.crc_tag = 0x43524333U;\n"
            "        for (uint32_t k = 0; k < 250U; k++) {\n"
            "            uint64_t key = (uint64_t)p * 250U + k;\n"
            "            pg.tuples[k].key = key;\n"
            "            pg.tuples[k].val = (key * 0x9e3779b97f4a7c15ULL) ^ 0xCAFEBABE12345678ULL;\n"
            "        }\n"
            "        pg.crc32c = hw_crc32c(&pg, 4088);\n"
            "        if (fwrite(&pg, 4096, 1, f) != 1) return 3;\n"
            "    }\n"
            "    memset(&pg, 0, sizeof(pg));\n"
            "    for (uint32_t p = 2048U; p < 4096U; p++) {\n"
            "        if (fwrite(&pg, 4096, 1, f) != 1) return 4;\n"
            "    }\n"
            "    fclose(f);\n"
            "    return 0;\n"
            "}\n"
        )
        e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", str(gen_c), "-o", str(gen_bin)])
    e2e.run_checked([str(gen_bin), str(disk_path)])


def parse_bench_s7(log: str, expected_os: str) -> dict[str, int]:
    m = re.search(
        r"^LEXDB_BENCH_PASS\s+os=(\w+)\s+lookups=(\d+)\s+scans=(\d+)\s+qps=(\d+)\s+"
        r"p50_us=(\d+)\s+p99_us=(\d+)\s+max_us=(\d+)\s+"
        r"scan_p50_us=(\d+)\s+scan_p99_us=(\d+)\s+"
        r"io_syscalls_per_query=(\d+)\s+compaction_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not m or m.group(1) != expected_os:
        raise RuntimeError(f"Missing or mismatched LEXDB_BENCH_PASS (expected os={expected_os})\n{log}")
    return {
        "lookups": int(m.group(2)),
        "scans": int(m.group(3)),
        "qps": int(m.group(4)),
        "p50_us": int(m.group(5)),
        "p99_us": int(m.group(6)),
        "max_us": int(m.group(7)),
        "scan_p50_us": int(m.group(8)),
        "scan_p99_us": int(m.group(9)),
        "io_syscalls_per_query": int(m.group(10)),
        "compaction_pages": int(m.group(11)),
    }


def run_suite7_lexdb_oltp(
    tmpdir: Path,
    bin_dir: Path,
    kernel_elf: Path,
    vmlinuz: Path,
    lex_s7_elf: Path,
    lin_s7_elf: Path,
) -> dict[str, object]:
    print(f"[Suite 7] LexDB CRC32C Page-Store OLTP + Concurrent Compaction ({RUNS_PER_SUITE} runs each)...")
    s7_dir = tmpdir / "suite7_lexdb_oltp"
    s7_dir.mkdir(parents=True, exist_ok=True)
    disk = s7_dir / "lexdb_16m.raw"
    make_lexdb_disk(disk, bin_dir)

    lex_iso = build_lexkernel_iso(s7_dir / "lex", kernel_elf, lex_s7_elf, "bench_lexdb_lexkernel")
    initrd_linux = s7_dir / "linux_s7_initrd.cpio.gz"
    initrd_linux.write_bytes(build_cpio_newc_gz([
        ("init", 0o100755, lin_s7_elf.read_bytes()),
    ]))

    lex_runs: list[dict[str, int]] = []
    for r in range(RUNS_PER_SUITE):
        rc, log = e2e.run_qemu_iso(lex_iso, disk, timeout=90, smp=2)
        if rc != 33:
            raise RuntimeError(f"LexKernel Suite 7 run {r} failed rc={rc}\n{log}")
        d = parse_bench_s7(log, "lexkernel")
        lex_runs.append(d)
        print(
            f"  LexKernel run {r+1}: qps={d['qps']:,} lookup=({d['p50_us']}/{d['p99_us']}/{d['max_us']} us) "
            f"scan4=({d['scan_p50_us']}/{d['scan_p99_us']} us) bg_compact={d['compaction_pages']} pages"
        )

    lin_runs: list[dict[str, int]] = []
    for r in range(RUNS_PER_SUITE):
        rc, log = run_linux_vm(vmlinuz, initrd_linux, disk, timeout=90, smp=2)
        if rc != 0:
            raise RuntimeError(f"Linux Suite 7 run {r} failed rc={rc}\n{log}")
        d = parse_bench_s7(log, "linux")
        lin_runs.append(d)
        print(
            f"  Linux     run {r+1}: qps={d['qps']:,} lookup=({d['p50_us']}/{d['p99_us']}/{d['max_us']} us) "
            f"scan4=({d['scan_p50_us']}/{d['scan_p99_us']} us) bg_compact={d['compaction_pages']} pages"
        )

    return {
        "lexkernel": {"runs": lex_runs, "median": median_dict(lex_runs)},
        "linux": {"runs": lin_runs, "median": median_dict(lin_runs)},
    }


def parse_bench_s8a(log: str, expected_os: str) -> dict[str, float | int]:
    m = re.search(
        r"^BENCH_S8A\s+os=(\w+)\s+iters=(\d+)\s+p50_us=(\d+)\s+p99_us=(\d+)\s+"
        r"p50_ms=([0-9.]+)\s+p99_ms=([0-9.]+)\b",
        log,
        re.MULTILINE,
    )
    if not m or m.group(1) != expected_os:
        raise RuntimeError(f"Missing or mismatched BENCH_S8A (expected os={expected_os})\n{log}")
    return {
        "iters": int(m.group(2)),
        "p50_us": int(m.group(3)),
        "p99_us": int(m.group(4)),
        "p50_ms": float(m.group(5)),
        "p99_ms": float(m.group(6)),
    }


def _build_cpio_for_dyn_app(
    init_elf: Path,
    app_entries: list[tuple[str, bytes, int]],
    host_libs: dict[str, Path],
    extra_dirs: list[str] | tuple[str, ...] = (),
    extra_files: list[tuple[str, bytes, int]] | tuple[tuple[str, bytes, int], ...] = (),
) -> bytes:
    entries: list[tuple[str, int, bytes]] = [
        ("init", 0o100755, init_elf.read_bytes()),
        ("bin", 0o040755, b""),
        ("lib", 0o040755, b""),
        ("lib64", 0o040755, b""),
        ("usr", 0o040755, b""),
        ("usr/lib", 0o040755, b""),
        ("tmp", 0o040755, b""),
    ]
    for d in extra_dirs:
        entries.append((d, 0o040755, b""))
    for name, data, mode in app_entries:
        entries.append((name, 0o100000 | mode, data))
    for name, data, mode in extra_files:
        entries.append((name, 0o100000 | mode, data))
    for arcname, real_path in sorted(host_libs.items()):
        if arcname.endswith("ld-linux-x86-64.so.2"):
            entries.append(("usr/lib/ld-linux-x86-64.so.2", 0o100755, real_path.read_bytes()))
            entries.append(("lib64/ld-linux-x86-64.so.2", 0o120777, b"../usr/lib/ld-linux-x86-64.so.2"))
        else:
            entries.append((arcname, 0o100755, real_path.read_bytes()))
    return build_cpio_newc_gz(entries)


def run_httpd_bench_vm(
    cmd: list[str],
    port: int,
    expected_payload: bytes,
    expected_rc: int,
) -> dict[str, int]:
    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    log_lines: list[str] = []
    listen_ev = threading.Event()

    def reader() -> None:
        assert proc.stdout is not None
        for line in proc.stdout:
            clean = line.replace("\r", "")
            log_lines.append(clean)
            if "listening on 10.0.2.15:8080" in clean:
                listen_ev.set()

    thr = threading.Thread(target=reader, daemon=True)
    thr.start()

    def recv_one_http(sock: socket.socket) -> tuple[int, bytes]:
        buf = bytearray()
        while b"\r\n\r\n" not in buf:
            chunk = sock.recv(4096)
            if not chunk:
                raise RuntimeError("Unexpected EOF reading HTTP headers")
            buf.extend(chunk)
        hdr_end = bytes(buf).index(b"\r\n\r\n") + 4
        hdr = bytes(buf[:hdr_end]).decode("latin1")
        status_line = hdr.splitlines()[0]
        code = int(status_line.split()[1])
        m = re.search(r"Content-Length:\s*(\d+)", hdr, re.IGNORECASE)
        clen = int(m.group(1)) if m else 0
        while len(buf) < hdr_end + clen:
            chunk = sock.recv(4096)
            if not chunk:
                raise RuntimeError("Unexpected EOF reading HTTP body")
            buf.extend(chunk)
        return code, bytes(buf[hdr_end:hdr_end + clen])

    try:
        if not listen_ev.wait(timeout=30.0):
            raise RuntimeError("Timed out waiting for httpd listening banner\n" + "".join(log_lines))

        rtts_us: list[int] = []
        with socket.create_connection(("127.0.0.1", port), timeout=10.0) as s:
            s.settimeout(10.0)
            s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            req = b"GET /payload.bin HTTP/1.1\r\nHost: 10.0.2.15:8080\r\n\r\n"
            for i in range(5):
                s.sendall(req)
                code, body = recv_one_http(s)
                if code != 200 or body != expected_payload:
                    raise RuntimeError(f"Warmup HTTP mismatch i={i} code={code} len={len(body)}")

            t_all_0 = time.perf_counter_ns()
            for i in range(50):
                t0 = time.perf_counter_ns()
                s.sendall(req)
                code, body = recv_one_http(s)
                t1 = time.perf_counter_ns()
                if code != 200 or body != expected_payload:
                    raise RuntimeError(f"Timed HTTP mismatch i={i} code={code} len={len(body)}")
                rtts_us.append(max(1, int((t1 - t0) // 1000)))
            t_all_1 = time.perf_counter_ns()

            s.sendall(b"GET /shutdown HTTP/1.1\r\nHost: 10.0.2.15:8080\r\n\r\n")
            code_bye, _ = recv_one_http(s)
            if code_bye != 200:
                raise RuntimeError(f"/shutdown status {code_bye}")

        rc = proc.wait(timeout=30)
        thr.join(timeout=5.0)
    except Exception as exc:
        time.sleep(0.3)
        raise RuntimeError(f"httpd bench failed ({exc})\n--- VM log ---\n" + "".join(log_lines)) from exc
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=5)
            thr.join(timeout=2.0)

    log = "".join(log_lines)
    if rc != expected_rc or "HTTPD_BENCH_EXIT_OK" not in log:
        raise RuntimeError(f"httpd bench VM failed rc={rc}\n{log}")

    rtts_us.sort()
    total_s = max(1e-6, (t_all_1 - t_all_0) / 1e9)
    return {
        "p50_us": rtts_us[len(rtts_us) // 2],
        "p99_us": rtts_us[(len(rtts_us) * 99) // 100],
        "req_per_sec": int(round(50.0 / total_s)),
    }


def run_suite8_userland_real(
    tmpdir: Path,
    kernel_elf: Path,
    vmlinuz: Path,
    bb_pipe_elf: Path,
    httpd_launch_elf: Path,
) -> dict[str, object]:
    print(f"[Suite 8] Real Userland Workloads: lexell/busybox Pipeline + httpd.lxl HTTP/1.1 ({RUNS_PER_SUITE} runs each)...")
    s8_dir = tmpdir / "suite8_userland_real"
    s8_dir.mkdir(parents=True, exist_ok=True)
    disk = s8_dir / "disk.raw"
    make_test_disk(disk)

    bb_bin = e2e._compile_cached_lxl_bin(
        e2e.REPO_ROOT / "lexell" / "busybox" / "busybox.lxl",
        "busybox",
        s8_dir / "busybox",
        [e2e.REPO_ROOT / "lexell" / "busybox" / "busybox.lxl", e2e.LXLC],
    )
    httpd_bin = e2e._compile_cached_lxl_bin(
        e2e.REPO_ROOT / "lexell" / "cmd" / "httpd.lxl",
        "httpd",
        s8_dir / "httpd",
        [e2e.REPO_ROOT / "lexell" / "cmd" / "httpd.lxl", e2e.LXLC],
    )

    bb_libs = e2e.collect_host_ldd_libs([bb_bin])
    httpd_libs = e2e.collect_host_ldd_libs([httpd_bin])

    # --- 8A: BusyBox pipeline ---
    s8a_lex_dir = s8_dir / "8a_lex"
    s8a_initrd_tar = s8_dir / "lex_s8a_initrd.tar"
    with tarfile.open(s8a_initrd_tar, "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, "bin/busybox", bb_bin.read_bytes(), 0o755)
        for arcname, real_path in sorted(bb_libs.items()):
            if arcname.endswith("ld-linux-x86-64.so.2"):
                e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
            else:
                e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)
    lex_s8a_iso = build_lexkernel_iso(
        s8a_lex_dir,
        kernel_elf,
        bb_pipe_elf,
        "bench_bb_pipeline",
        extra_modules=[(s8a_initrd_tar, "initrd")],
    )

    lin_s8a_initrd = s8_dir / "linux_s8a_initrd.cpio.gz"
    lin_s8a_initrd.write_bytes(_build_cpio_for_dyn_app(
        bb_pipe_elf,
        [("bin/busybox", bb_bin.read_bytes(), 0o755)],
        bb_libs,
    ))

    bb_lex_runs: list[dict[str, float | int]] = []
    for r in range(RUNS_PER_SUITE):
        rc, log = e2e.run_qemu_iso(lex_s8a_iso, disk, timeout=90, smp=2)
        if rc != 33:
            raise RuntimeError(f"LexKernel Suite 8A run {r} failed rc={rc}\n{log}")
        d = parse_bench_s8a(log, "lexkernel")
        bb_lex_runs.append(d)
        print(f"  LexKernel 8A run {r+1}: pipeline=({d['p50_ms']:.2f}/{d['p99_ms']:.2f} ms)")

    bb_lin_runs: list[dict[str, float | int]] = []
    for r in range(RUNS_PER_SUITE):
        rc, log = run_linux_vm(vmlinuz, lin_s8a_initrd, disk, timeout=90, smp=2)
        if rc != 0:
            raise RuntimeError(f"Linux Suite 8A run {r} failed rc={rc}\n{log}")
        d = parse_bench_s8a(log, "linux")
        bb_lin_runs.append(d)
        print(f"  Linux     8A run {r+1}: pipeline=({d['p50_ms']:.2f}/{d['p99_ms']:.2f} ms)")

    # --- 8B: Live httpd.lxl HTTP/1.1 ---
    payload_4k = bytes(((i * 31 + 17) & 0xFF) for i in range(4096))

    s8b_lex_dir = s8_dir / "8b_lex"
    s8b_initrd_tar = s8_dir / "lex_s8b_initrd.tar"
    with tarfile.open(s8b_initrd_tar, "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, "bin/httpd", httpd_bin.read_bytes(), 0o755)
        e2e.add_tar_bytes(tf, "www/payload.bin", payload_4k, 0o644)
        e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
        e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
        for arcname, real_path in sorted(httpd_libs.items()):
            if arcname.endswith("ld-linux-x86-64.so.2"):
                e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
            else:
                e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)
    lex_s8b_iso = build_lexkernel_iso(
        s8b_lex_dir,
        kernel_elf,
        httpd_launch_elf,
        "bench_httpd_launcher",
        extra_modules=[(s8b_initrd_tar, "initrd")],
    )

    rel = vmlinuz.parent.name
    ko_failover = decompress_kmod(find_kmod_path(rel, "net/core/failover"))
    ko_net_failover = decompress_kmod(find_kmod_path(rel, "drivers/net/net_failover"))
    ko_virtio_net = decompress_kmod(find_kmod_path(rel, "drivers/net/virtio_net"))

    lin_s8b_initrd = s8_dir / "linux_s8b_initrd.cpio.gz"
    lin_s8b_initrd.write_bytes(_build_cpio_for_dyn_app(
        httpd_launch_elf,
        [("bin/httpd", httpd_bin.read_bytes(), 0o755)],
        httpd_libs,
        extra_dirs=["www", "etc", "lib/modules"],
        extra_files=[
            ("www/payload.bin", payload_4k, 0o644),
            ("etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644),
            ("etc/group", b"root:x:0:\n", 0o644),
            ("lib/modules/failover.ko", ko_failover, 0o644),
            ("lib/modules/net_failover.ko", ko_net_failover, 0o644),
            ("lib/modules/virtio_net.ko", ko_virtio_net, 0o644),
        ],
    ))

    http_lex_runs: list[dict[str, int]] = []
    for r in range(RUNS_PER_SUITE):
        port = alloc_ephemeral_port()
        cmd = [
            e2e.QEMU,
            "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "512M",
            "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
            "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
            "-drive", f"file={disk},if=none,id=nvm,format=raw",
            "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
            "-netdev", f"user,id=n0,hostfwd=tcp:127.0.0.1:{port}-:8080",
            "-device", "virtio-net-pci,netdev=n0,disable-legacy=on",
            "-cdrom", str(lex_s8b_iso),
        ]
        res = run_httpd_bench_vm(cmd, port, payload_4k, 33)
        http_lex_runs.append(res)
        print(f"  LexKernel 8B run {r+1}: httpd=({res['p50_us']}/{res['p99_us']} us) {res['req_per_sec']} req/s")

    http_lin_runs: list[dict[str, int]] = []
    for r in range(RUNS_PER_SUITE):
        port = alloc_ephemeral_port()
        cmd = [
            e2e.QEMU,
            "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "512M",
            "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
            "-drive", f"file={disk},if=none,id=nvm,format=raw",
            "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
            "-netdev", f"user,id=n0,hostfwd=tcp:127.0.0.1:{port}-:8080",
            "-device", "virtio-net-pci,netdev=n0,disable-legacy=on",
            "-kernel", str(vmlinuz),
            "-initrd", str(lin_s8b_initrd),
            "-append", "console=ttyS0 quiet rdinit=/init panic=-1",
        ]
        res = run_httpd_bench_vm(cmd, port, payload_4k, 0)
        http_lin_runs.append(res)
        print(f"  Linux     8B run {r+1}: httpd=({res['p50_us']}/{res['p99_us']} us) {res['req_per_sec']} req/s")

    return {
        "busybox_pipeline": {
            "lexkernel": {"runs": bb_lex_runs, "median": median_dict(bb_lex_runs)},
            "linux": {"runs": bb_lin_runs, "median": median_dict(bb_lin_runs)},
        },
        "httpd_http": {
            "lexkernel": {"runs": http_lex_runs, "median": median_dict(http_lex_runs)},
            "linux": {"runs": http_lin_runs, "median": median_dict(http_lin_runs)},
        },
    }


def format_markdown_summary(results: dict[str, object]) -> str:
    s1 = results["suite1_wlm"]
    s2 = results["suite2_ipc"]
    s3 = results["suite3_chain"]
    s4 = results["suite4_syscall_ctx"]
    s5 = results["suite5_smp_scaling"]
    s6 = results["suite6_ext4_durability"]
    s7 = results["suite7_lexdb_oltp"]
    s8 = results["suite8_userland_real"]

    s1_lex = s1["lexkernel"]["median"]
    s1_lin = s1["linux"]["median"]
    s2_lex = s2["lexkernel"]["median"]
    s2_lin = s2["linux"]["median"]
    s3_lex = s3["lexkernel"]["median"]
    s3_lin = s3["linux"]["median"]
    s4_lex = s4["lexkernel"]["median"]
    s4_lin = s4["linux"]["median"]
    s5_2_lex = s5["smp2"]["lexkernel"]["median"]
    s5_2_lin = s5["smp2"]["linux"]["median"]
    s5_4_lex = s5["smp4"]["lexkernel"]["median"]
    s5_4_lin = s5["smp4"]["linux"]["median"]
    s6_lex = s6["lexkernel"]["median"]
    s6_lin = s6["linux"]["median"]
    s7_lex = s7["lexkernel"]["median"]
    s7_lin = s7["linux"]["median"]
    s8a_lex = s8["busybox_pipeline"]["lexkernel"]["median"]
    s8a_lin = s8["busybox_pipeline"]["linux"]["median"]
    s8b_lex = s8["httpd_http"]["lexkernel"]["median"]
    s8b_lin = s8["httpd_http"]["linux"]["median"]

    lines = [
        "",
        "### Head-to-Head KVM Benchmark Summary (Median of 3 Runs, Identical QEMU/KVM Hardware)",
        "",
        "| Suite | Metric | LexKernel | Linux 7.3.6 | Notes |",
        "|---|---|---:|---:|---|",
        f"| **1. WLM Saturation** | Unloaded 4K Read (p50 / p99 µs) | {s1_lex['unloaded_p50_us']} / {s1_lex['unloaded_p99_us']} | {s1_lin['unloaded_p50_us']} / {s1_lin['unloaded_p99_us']} | O_DIRECT vs. VirtIO ring |",
        f"| **1. WLM Saturation** | Saturated 4K Read (p50 / p99 µs) | {s1_lex['loaded_p50_us']} / {s1_lex['loaded_p99_us']} | {s1_lin['loaded_p50_us']} / {s1_lin['loaded_p99_us']} | WLM QoS isolation vs. CFS nice(19) |",
        f"| **1. WLM Saturation** | Saturated Max / Batch Ops | {s1_lex['loaded_max_us']} µs / {s1_lex['batch_ops']} ops | {s1_lin['loaded_max_us']} µs / {s1_lin['batch_ops']} ops | No batch starvation |",
        f"| **2. Cross-Core IPC** | 64 KiB Transfer (p50 / p99 µs) | {s2_lex['share_ro_64k_p50_us']} / {s2_lex['share_ro_64k_p99_us']} | {s2_lin['pipe_64k_p50_us']} / {s2_lin['pipe_64k_p99_us']} | Zero-copy SHARE_RO vs. pipe() |",
        f"| **2. Cross-Core IPC** | 32 KiB Transfer (p50 / p99 µs) | {s2_lex['move_32k_p50_us']} / {s2_lex['move_32k_p99_us']} | {s2_lin['pipe_32k_p50_us']} / {s2_lin['pipe_32k_p99_us']} | Zero-copy MOVE vs. pipe() |",
        f"| **2. Cross-Core IPC** | Bytes Copied (user/kernel) | {s2_lex['bytes_copied']:,} B | {s2_lin['bytes_copied']:,} B | **0 bytes copied** on LexKernel |",
        f"| **3. Disk→CRC→Net** | Server-Side Req (p50 / p99 µs) | {s3_lex['p50_us']} / {s3_lex['p99_us']} | {s3_lin['p50_us']} / {s3_lin['p99_us']} | Chained SQE vs. pread+CRC+send |",
        f"| **3. Disk→CRC→Net** | Host TCP RTT (p50 / p99 µs) | {s3_lex['host_rtt_p50_us']} / {s3_lex['host_rtt_p99_us']} | {s3_lin['host_rtt_p50_us']} / {s3_lin['host_rtt_p99_us']} | End-to-end slirp TCP |",
        f"| **3. Disk→CRC→Net** | I/O Syscalls per Request | {s3_lex['io_syscalls_per_req']} | {s3_lin['io_syscalls_per_req']} | **0 I/O syscalls/req** on LexKernel |",
        f"| **4A. Raw Syscall** | `getpid()` (avg / p50 / p99 ns) | {s4_lex['getpid_avg_ns']} / {s4_lex['getpid_p50_ns']} / {s4_lex['getpid_p99_ns']} | {s4_lin['getpid_avg_ns']} / {s4_lin['getpid_p50_ns']} / {s4_lin['getpid_p99_ns']} | 50,000 raw `SYS_getpid` calls |",
        f"| **4B. Context Switch** | `pipe()` ping-pong (p50 / p99 µs) | {s4_lex['pipe_p50_us']} / {s4_lex['pipe_p99_us']} ({s4_lex['pipe_p50_ns']} ns) | {s4_lin['pipe_p50_us']} / {s4_lin['pipe_p99_us']} ({s4_lin['pipe_p50_ns']} ns) | 1,000 round-trips (2,000 switches) |",
        f"| **4C. VM Fault Cycle** | 4K `mmap`+fault+`munmap` (p50 / p99 µs) | {s4_lex['mmap_p50_us']} / {s4_lex['mmap_p99_us']} ({s4_lex['mmap_p50_ns']} ns) | {s4_lin['mmap_p50_us']} / {s4_lin['mmap_p99_us']} ({s4_lin['mmap_p50_ns']} ns) | 500 cycles |",
        f"| **5. SMP Scaling (2 vCPU)** | Iter (p50 / p99 µs) / Throughput | {s5_2_lex['iter_p50_us']} / {s5_2_lex['iter_p99_us']} µs ({s5_2_lex['iters_per_sec']:,}/s) | {s5_2_lin['iter_p50_us']} / {s5_2_lin['iter_p99_us']} µs ({s5_2_lin['iters_per_sec']:,}/s) | 2 threads × 200 iters |",
        f"| **5. SMP Scaling (4 vCPU)** | Iter (p50 / p99 µs) / Throughput | {s5_4_lex['iter_p50_us']} / {s5_4_lex['iter_p99_us']} µs ({s5_4_lex['iters_per_sec']:,}/s) | {s5_4_lin['iter_p50_us']} / {s5_4_lin['iter_p99_us']} µs ({s5_4_lin['iters_per_sec']:,}/s) | 4 threads × 200 iters |",
        f"| **6A. ext4 4K+fsync** | 32 × Create+4K+fsync (p50 / p99 µs) | {s6_lex['cwrite_p50_us']} / {s6_lex['cwrite_p99_us']} | {s6_lin['cwrite_p50_us']} / {s6_lin['cwrite_p99_us']} | Ring-3 `lexfsd` vs. Ring-0 `ext4` |",
        f"| **6B. ext4 1 MiB Seq** | Write+fsync / Read (ms) | {s6_lex['seq_write_ms']:.2f} / {s6_lex['seq_read_ms']:.2f} | {s6_lin['seq_write_ms']:.2f} / {s6_lin['seq_read_ms']:.2f} | 1 MiB verified + `e2fsck -fn` OK |",
        f"| **6C. ext4 Metadata** | 32 × `stat`+`unlink` (p50 / p99 µs) | {s6_lex['sunlink_p50_us']} / {s6_lex['sunlink_p99_us']} | {s6_lin['sunlink_p50_us']} / {s6_lin['sunlink_p99_us']} | Persistent `ext4` metadata |",
        f"| **7. LexDB OLTP+Compact** | Point-Lookup QPS & (p50 / p99 / max µs) | {s7_lex['qps']:,} QPS ({s7_lex['p50_us']} / {s7_lex['p99_us']} / {s7_lex['max_us']} µs) | {s7_lin['qps']:,} QPS ({s7_lin['p50_us']} / {s7_lin['p99_us']} / {s7_lin['max_us']} µs) | 0 syscalls/q vs. O_DIRECT (`{s7_lex['compaction_pages']:,}` vs. `{s7_lin['compaction_pages']:,}` bg pages) |",
        f"| **7. LexDB Range Scan** | 4-Page CRC32C Scan (p50 / p99 µs) | {s7_lex['scan_p50_us']} / {s7_lex['scan_p99_us']} | {s7_lin['scan_p50_us']} / {s7_lin['scan_p99_us']} | 100 × 16 KiB verified scans |",
        f"| **8A. BusyBox Pipeline** | `cat \\| grep \\| wc -l` (p50 / p99 ms) | {s8a_lex['p50_ms']:.2f} / {s8a_lex['p99_ms']:.2f} ms | {s8a_lin['p50_ms']:.2f} / {s8a_lin['p99_ms']:.2f} ms | Identical `lexell/busybox` (`fork`+`exec`+2 pipes) |",
        f"| **8B. Real `httpd.lxl`** | 4 KiB HTTP/1.1 GET (p50 / p99 µs, req/s) | {s8b_lex['p50_us']} / {s8b_lex['p99_us']} µs ({s8b_lex['req_per_sec']:,}/s) | {s8b_lin['p50_us']} / {s8b_lin['p99_us']} µs ({s8b_lin['req_per_sec']:,}/s) | Identical `httpd.lxl` over slirp TCP |",
        "",
    ]
    return "\n".join(lines)


BOOST_FILE = Path("/sys/devices/system/cpu/cpufreq/boost")
CPU_BOOST_HELPER = Path("/usr/local/sbin/cpu-boost")


def read_sysfs_str(path: Path) -> str:
    try:
        return path.read_text().strip()
    except OSError:
        return ""


def read_cpu_clock_info() -> dict[str, object]:
    boost = read_sysfs_str(BOOST_FILE)
    max_khz_s = read_sysfs_str(Path("/sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq"))
    gov = read_sysfs_str(Path("/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor"))
    max_khz = int(max_khz_s) if max_khz_s.isdigit() else 0
    return {
        "boost": int(boost) if boost.isdigit() else -1,
        "scaling_max_khz": max_khz,
        "scaling_governor": gov,
        "clock_ghz": round(max_khz / 1_000_000.0, 2) if max_khz > 0 else 0.0,
    }


def main() -> int:
    vmlinuz = find_linux_vmlinuz()
    print(f"Using Linux kernel: {vmlinuz}")

    boost_mode = os.environ.get("LXL_BOOST", "off").lower()
    restore_boost = False
    if boost_mode == "off" and BOOST_FILE.exists():
        if read_sysfs_str(BOOST_FILE) != "0":
            if CPU_BOOST_HELPER.exists():
                rc = subprocess.run(["sudo", "-n", str(CPU_BOOST_HELPER), "off"], check=False).returncode
                if rc == 0:
                    restore_boost = True
                else:
                    raise RuntimeError("run_vs_linux.py: cannot turn CPU boost off; set LXL_BOOST=keep to override")
            else:
                raise RuntimeError(f"run_vs_linux.py: {CPU_BOOST_HELPER} missing; set LXL_BOOST=keep to override")

    try:
        cpu_info = read_cpu_clock_info()
        print(
            f"Host CPU clock: boost={cpu_info['boost']} "
            f"max={cpu_info['clock_ghz']} GHz gov={cpu_info['scaling_governor']}"
        )

        with tempfile.TemporaryDirectory(prefix="lexell-vs-linux-") as tmp:
            tmpdir = Path(tmp)

            print("Building LexellKernel ELF...")
            kbuild = tmpdir / "kernel_build"
            e2e.run_checked(
                [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
                env={"BUILD_DIR": str(kbuild)},
            )
            kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"

            bin_dir = tmpdir / "bins"
            bin_dir.mkdir(parents=True, exist_ok=True)
            sources = {
                "phase19_wlm_bench": KERNEL_POC / "userspace" / "phase19_wlm_bench.c",
                "linux_wlm_bench": KERNEL_POC / "userspace" / "linux_wlm_bench.c",
                "bench_grant_consumer": KERNEL_POC / "userspace" / "bench_grant_consumer.c",
                "bench_grant_producer": KERNEL_POC / "userspace" / "bench_grant_producer.c",
                "linux_ipc_bench": KERNEL_POC / "userspace" / "linux_ipc_bench.c",
                "bench_chain_lexkernel": KERNEL_POC / "userspace" / "bench_chain_lexkernel.c",
                "linux_chain_bench": KERNEL_POC / "userspace" / "linux_chain_bench.c",
                "bench_syscall_ctx": KERNEL_POC / "userspace" / "bench_syscall_ctx.c",
                "bench_smp_scaling": KERNEL_POC / "userspace" / "bench_smp_scaling.c",
                "bench_ext4": KERNEL_POC / "userspace" / "bench_ext4.c",
                "lexfsd": KERNEL_POC / "userspace" / "lexfsd.c",
                "bench_lexdb_lexkernel": KERNEL_POC / "userspace" / "bench_lexdb_lexkernel.c",
                "bench_lexdb_linux": KERNEL_POC / "userspace" / "bench_lexdb_linux.c",
                "bench_bb_pipeline": KERNEL_POC / "userspace" / "bench_bb_pipeline.c",
                "bench_httpd_launcher": KERNEL_POC / "userspace" / "bench_httpd_launcher.c",
            }
            bins: dict[str, Path] = {}
            for name, src in sources.items():
                out_elf = bin_dir / f"{name}.elf"
                e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", str(src), "-o", str(out_elf)])
                bins[name] = out_elf

            s1 = run_suite1_wlm(tmpdir, kernel_elf, vmlinuz, bins["phase19_wlm_bench"], bins["linux_wlm_bench"])
            s2 = run_suite2_ipc(
                tmpdir, kernel_elf, vmlinuz,
                bins["bench_grant_consumer"], bins["bench_grant_producer"], bins["linux_ipc_bench"],
            )
            s3 = run_suite3_chain(
                tmpdir, kernel_elf, vmlinuz,
                bins["bench_chain_lexkernel"], bins["linux_chain_bench"],
            )
            s4 = run_suite4_syscall_ctx(tmpdir, kernel_elf, vmlinuz, bins["bench_syscall_ctx"])
            s5 = run_suite5_smp_scaling(tmpdir, kernel_elf, vmlinuz, bins["bench_smp_scaling"])
            s6 = run_suite6_ext4(tmpdir, kernel_elf, vmlinuz, bins["lexfsd"], bins["bench_ext4"])
            s7 = run_suite7_lexdb_oltp(
                tmpdir, bin_dir, kernel_elf, vmlinuz,
                bins["bench_lexdb_lexkernel"], bins["bench_lexdb_linux"],
            )
            s8 = run_suite8_userland_real(
                tmpdir, kernel_elf, vmlinuz,
                bins["bench_bb_pipeline"], bins["bench_httpd_launcher"],
            )
    finally:
        if restore_boost:
            subprocess.run(["sudo", "-n", str(CPU_BOOST_HELPER), "on"], check=False)

    qemu_ver = subprocess.run([e2e.QEMU, "--version"], capture_output=True, text=True, check=False).stdout.splitlines()[0]
    results = {
        "timestamp_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "host_linux_vmlinuz": str(vmlinuz),
        "linux_release": vmlinuz.parent.name,
        "qemu_version": qemu_ver,
        "qemu_machine_args": "-enable-kvm -cpu host -smp 2 (and -smp 4 for Suite 5) -m 512M (identical virtio-blk-pci num-queues=2,vectors=3,disable-legacy=on)",
        "cpu_clock": cpu_info,
        "runs_per_suite": RUNS_PER_SUITE,
        "suite1_wlm": s1,
        "suite2_ipc": s2,
        "suite3_chain": s3,
        "suite4_syscall_ctx": s4,
        "suite5_smp_scaling": s5,
        "suite6_ext4_durability": s6,
        "suite7_lexdb_oltp": s7,
        "suite8_userland_real": s8,
    }

    out_json = BENCH_DIR / "results_latest.json"
    out_json.write_text(json.dumps(results, indent=2) + "\n")
    print(f"\nSaved benchmark results to {out_json}")
    print(format_markdown_summary(results))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
