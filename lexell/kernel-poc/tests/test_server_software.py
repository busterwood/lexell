#!/usr/bin/env python3
"""Live KVM server-software verification suite for LexellKernel (Gate 53+)."""

from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

import test_kvm_e2e as e2e  # noqa: E402

GO_BIN = os.environ.get("GO") or "/usr/bin/go"

GATE53_LAUNCHER_C = r"""
#include <errno.h>
#include <stdio.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static char *const GO_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "GOMAXPROCS=2",
    "LISTEN_ADDR=0.0.0.0:8080",
    NULL
};

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    struct stat st;
    int mounted = 0;
    for (int i = 0; i < 400; i++) {
        if (stat("/mnt/lost+found", &st) == 0 && stat("/mnt/go_server", &st) == 0) {
            mounted = 1;
            break;
        }
        usleep(10000);
    }
    if (!mounted) {
        fprintf(stderr, "[gate53] timeout waiting for /mnt/go_server\n");
        return 1;
    }

    printf("[gate53 @ core 0] launching /mnt/go_server (GOMAXPROCS=2)\n");
    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "[gate53] fork failed errno=%d\n", errno);
        return 2;
    }
    if (pid == 0) {
        char *const argv[] = { "/mnt/go_server", "-addr", "0.0.0.0:8080", NULL };
        execve("/mnt/go_server", argv, GO_ENVP);
        fprintf(stderr, "[gate53] execve /mnt/go_server failed errno=%d\n", errno);
        _exit(127);
    }

    int wst = 0;
    if (waitpid(pid, &wst, 0) != pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate53] go_server exited abnormally: 0x%x\n", wst);
        return 3;
    }
    printf("[gate53 @ core 0] ALL GATE 53 CHECKS PASSED!\n");
    return 0;
}
"""


def build_kernel_and_lexfsd(tmpdir: Path) -> Path:
    kbuild = tmpdir / "kernel_build"
    res = e2e.run_checked(
        [str(e2e.KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
        env={"BUILD_DIR": str(kbuild)},
    )
    for line in res.stdout.splitlines():
        if line.startswith("VERIFIED:") or line.startswith("PASS:"):
            print(f"  {line}")
    e2e.verify_kernel_elf_invariants(
        kbuild / "iso_root" / "boot" / "kernel.elf",
        kbuild / "kernel.disasm.txt",
        "Gate 53 kernel.elf",
    )
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "lexfsd.c"),
        "-o", str(kbuild / "iso_root" / "boot" / "lexfsd.elf"),
    ])
    return kbuild


def _http_request(url: str, data: bytes | None = None, method: str = "GET", timeout: float = 15.0) -> tuple[int, dict]:
    req = urllib.request.Request(url, data=data, method=method)
    if data is not None:
        req.add_header("Content-Type", "application/octet-stream")
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode("utf-8")
        return resp.status, json.loads(raw)


def test_gate53_go_http_server(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 53] Booting real unmodified Go 1.27 multi-goroutine net/http + JSON server on Ring-3 ext4...")
    g53_dir = tmpdir / "gate53_go_http"
    iso_root = g53_dir / "iso_root"
    boot_dir = iso_root / "boot"
    ext4_root = g53_dir / "ext4_root"
    boot_dir.mkdir(parents=True, exist_ok=True)
    ext4_root.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    go_bin_path = ext4_root / "go_server"
    e2e.run_checked(
        [GO_BIN, "build", "-o", str(go_bin_path), "."],
        cwd=e2e.KERNEL_POC / "apps" / "go_server",
        env={"CGO_ENABLED": "0", "GOOS": "linux", "GOARCH": "amd64"},
    )
    os.chmod(go_bin_path, 0o755)
    print(f"  [Gate 53] Built static Go 1.27 ELF: {go_bin_path.stat().st_size} B")

    launcher_c = g53_dir / "gate53_launcher.c"
    launcher_c.write_text(GATE53_LAUNCHER_C)
    launcher_elf = boot_dir / "gate53_launcher.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(launcher_c), "-o", str(launcher_elf),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
        "    module_path: boot():/boot/gate53_launcher.elf\n"
        "    module_cmdline: gate53_launcher\n"
    )

    ext4_img = g53_dir / "ext4_64m.img"
    ext4_img.write_bytes(b"\0" * (64 * 1024 * 1024))
    e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "gate53", "-d", str(ext4_root), str(ext4_img)])

    iso_path = g53_dir / "kernel.iso"
    e2e.build_limine_iso(iso_root, iso_path)

    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
        probe.bind(("127.0.0.1", 0))
        http_port = probe.getsockname()[1]

    cmd = [
        e2e.QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "2",
        "-m", "512M",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-drive", f"file={ext4_img},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
        "-netdev", f"user,id=n0,hostfwd=tcp:127.0.0.1:{http_port}-:8080",
        "-device", "virtio-net-pci,netdev=n0,disable-legacy=on",
        "-cdrom", str(iso_path),
    ]

    t_start = time.monotonic()
    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    log_lines: list[str] = []
    server_ready = threading.Event()

    def reader() -> None:
        assert proc.stdout is not None
        for line in proc.stdout:
            clean = line.replace("\r", "")
            log_lines.append(clean)
            if "[go_server] listening on" in clean:
                server_ready.set()

    reader_thr = threading.Thread(target=reader, daemon=True)
    reader_thr.start()

    try:
        if not server_ready.wait(timeout=30.0):
            raise RuntimeError("Gate 53 timed out waiting for go_server listening banner\n" + "".join(log_lines))

        base_url = f"http://127.0.0.1:{http_port}"

        st, health = _http_request(f"{base_url}/health")
        if st != 200 or health.get("status") != "ok" or health.get("gomaxprocs") != 2 or not str(health.get("go_version", "")).startswith("go1.27"):
            raise RuntimeError(f"Gate 53 /health mismatch: status={st} body={health!r}")
        print(f"  [Gate 53A] GET /health -> 200 {health}")

        # Parallel fan-out /compute?n=20 requests across 4 worker goroutines each
        expected_sum = sum(i * i for i in range(1, 21))
        def run_compute(req_i: int) -> dict:
            cst, cbody = _http_request(f"{base_url}/compute?n=20")
            if cst != 200 or cbody.get("sum") != expected_sum or cbody.get("workers") != 4 or cbody.get("n") != 20:
                raise RuntimeError(f"Gate 53 /compute[{req_i}] mismatch: status={cst} body={cbody!r}")
            return cbody

        with ThreadPoolExecutor(max_workers=6) as pool:
            compute_results = list(pool.map(run_compute, range(12)))
        print(f"  [Gate 53B] 12 parallel GET /compute?n=20 -> 200 sum={compute_results[0]['sum']} workers=4")

        payload = b"lexell-shared-nothing-go127-sha256-payload-0123456789abcdef"
        expected_sha = hashlib.sha256(payload).hexdigest()
        est, ebody = _http_request(f"{base_url}/echo", data=payload, method="POST")
        if est != 200 or ebody.get("len") != len(payload) or ebody.get("sha256") != expected_sha or ebody.get("body") != payload.decode():
            raise RuntimeError(f"Gate 53 /echo mismatch: status={est} body={ebody!r}")
        print(f"  [Gate 53C] POST /echo -> 200 len={ebody['len']} sha256={ebody['sha256'][:16]}...")

        sst, sbody = _http_request(f"{base_url}/shutdown", data=b"", method="POST")
        if sst != 200 or sbody.get("status") != "shutting_down":
            raise RuntimeError(f"Gate 53 /shutdown mismatch: status={sst} body={sbody!r}")
        print(f"  [Gate 53D] POST /shutdown -> 200 {sbody}")

        rc = proc.wait(timeout=15)
        reader_thr.join(timeout=5.0)
    except Exception as exc:
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=5)
        reader_thr.join(timeout=2.0)
        raise RuntimeError(f"Gate 53 failed: {exc}\n--- serial log ---\n{''.join(log_lines)}") from exc
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=5)
            reader_thr.join(timeout=2.0)

    elapsed_s = time.monotonic() - t_start
    log = "".join(log_lines)
    if rc != 33:
        raise RuntimeError(f"Gate 53 QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "[lexfsd] mounted persistent ext4 filesystem at /mnt",
        "[go_server] listening on",
        "[go_server] shutdown complete",
        "[gate53 @ core 0] ALL GATE 53 CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 53 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 53 log:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 58:
        raise RuntimeError(f"Gate 53 leaked physical frames! Expected live_pages == 58 (virtio-net zero-leak baseline), got {live_pages}\n{log}")

    fsck_res = e2e.run_checked(["e2fsck", "-fn", str(ext4_img)])
    print(f"  [Gate 53 e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))
    print(
        f"  PASS Gate 53 (Go 1.27 net/http + JSON on Ring-3 ext4): QEMU exit=33, "
        f"ticks={ticks}, syscalls={syscalls}, preempts={preempts}, virtio_irqs={virtio_irqs}, "
        f"live_pages={live_pages} (== 58 virtio-net baseline), e2fsck=0, elapsed={elapsed_s:.2f}s"
    )


GATES = {
    53: test_gate53_go_http_server,
}


def main() -> int:
    parser = argparse.ArgumentParser(description="LexellKernel server-software KVM verification suite")
    parser.add_argument("--gate", type=int, action="append", help="Run specific gate number(s), e.g. --gate 53")
    args = parser.parse_args()

    selected = args.gate if args.gate else sorted(GATES.keys())
    for g in selected:
        if g not in GATES:
            print(f"Unknown gate: {g} (available: {sorted(GATES.keys())})", file=sys.stderr)
            return 2

    with tempfile.TemporaryDirectory(prefix="lexell-server-sw-") as td:
        tmpdir = Path(td)
        kbuild = build_kernel_and_lexfsd(tmpdir)
        for g in selected:
            GATES[g](tmpdir, kbuild)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
