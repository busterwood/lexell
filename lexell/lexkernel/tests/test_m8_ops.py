#!/usr/bin/env python3
"""Milestone 8A Gate:
  Part A: lexremote hybrid post-quantum remote admin (host + live KVM over SLIRP hostfwd).
  Part B: lexgrowfs offline GPT + ext4 auto-expand (132M -> 512M + idempotency + live KVM 200 MiB write).
"""

from __future__ import annotations

import os
from pathlib import Path
import re
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
KERNEL_POC = TESTS_DIR.parent
REPO_ROOT = KERNEL_POC.parent.parent

LXLC = Path(os.environ.get("LEXELLC") or os.environ.get("LXLC") or (REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"))
LXL_LIB = Path(os.environ.get("LXL_LIB") or (REPO_ROOT / "lexell" / "lib"))
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
GCC = os.environ.get("CC") or "gcc"
QEMU = os.environ.get("QEMU") or "qemu-system-x86_64"
XORRISO = os.environ.get("XORRISO") or "xorriso"
LIMINE = os.environ.get("LIMINE") or "limine"
LIMINE_DIR = Path(os.environ.get("LIMINE_DIR") or "/usr/share/limine")


def run_checked(cmd: list[str], *, cwd: Path | None = None, env: dict[str, str] | None = None,
                timeout: int = 120) -> subprocess.CompletedProcess[str]:
    merged = os.environ.copy()
    if env:
        merged.update(env)
    res = subprocess.run(
        cmd,
        cwd=cwd or KERNEL_POC,
        env=merged,
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    if res.returncode != 0:
        raise RuntimeError(
            f"Command failed (rc={res.returncode}): {' '.join(cmd)}\n"
            f"--- stdout ---\n{res.stdout}\n--- stderr ---\n{res.stderr}"
        )
    return res


def find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def build_limine_iso(iso_root: Path, iso_out: Path) -> None:
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(LIMINE_DIR / "limine-bios.sys", boot_dir / "limine-bios.sys")
    shutil.copy2(LIMINE_DIR / "limine-bios-cd.bin", boot_dir / "limine-bios-cd.bin")
    run_checked([
        XORRISO, "-as", "mkisofs",
        "-b", "boot/limine-bios-cd.bin",
        "-no-emul-boot", "-boot-load-size", "4", "-boot-info-table",
        str(iso_root), "-o", str(iso_out),
    ])
    subprocess.run(
        [LIMINE, "bios-install", str(iso_out)],
        stdin=subprocess.DEVNULL,
        capture_output=True,
        check=False,
    )


def recv_exact(sock: socket.socket, n: int) -> bytes:
    buf = bytearray()
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise RuntimeError(f"short recv: got {len(buf)}/{n}")
        buf.extend(chunk)
    return bytes(buf)


def wait_for_listening(proc: subprocess.Popen[str], timeout: float = 10.0) -> int:
    deadline = time.monotonic() + timeout
    assert proc.stdout is not None
    while time.monotonic() < deadline:
        line = proc.stdout.readline()
        if not line:
            rc = proc.poll()
            if rc is not None:
                err = proc.stderr.read() if proc.stderr else ""
                raise RuntimeError(f"lexremote serve exited early rc={rc}: {err}")
            time.sleep(0.02)
            continue
        m = re.search(r"listening on [0-9.]+:(\d+)", line)
        if m:
            return int(m.group(1))
    raise RuntimeError("timed out waiting for lexremote serve to listen")


def send_raw_attack_lxrm2(port: int, bad_kem_ct: bytes, bad_req_ct: bytes, bad_tag: bytes) -> bool:
    """Connect to LXRM2 server, verify LXRM2 ServerHello, send malformed/tampered frame, and assert server rejects it."""
    with socket.create_connection(("127.0.0.1", port), timeout=5.0) as s:
        hdr = recv_exact(s, 50)
        assert hdr[:5] == b"LXRM2", f"bad challenge magic: {hdr[:5]!r}"
        kem_pk_len = struct.unpack("<I", hdr[46:50])[0]
        assert kem_pk_len > 1000
        _kem_pk = recv_exact(s, kem_pk_len)
        hsig_len = struct.unpack("<I", recv_exact(s, 4))[0]
        if hsig_len > 0:
            _hsig = recv_exact(s, hsig_len)
        payload = (
            struct.pack("<I", len(bad_kem_ct)) + bad_kem_ct
            + struct.pack("<I", len(bad_req_ct)) + bad_req_ct
            + bad_tag
        )
        s.sendall(payload)
        # Server must either close without executing or return an encrypted AUTH_DENIED frame (never plaintext ok)
        try:
            resp = s.recv(64)
            assert b"hello" not in resp and b"pwned" not in resp
        except OSError:
            pass
    return True


def test_mitm_downgrade_rejected(lexremote_bin: Path, key_path: Path) -> None:
    """Verify LXRM2 client rejects a MITM sending legacy plaintext LXRM1 challenge."""
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.bind(("127.0.0.1", 0))
    srv.listen(1)
    proxy_port = int(srv.getsockname()[1])

    def do_proxy() -> None:
        conn, _ = srv.accept()
        with conn:
            conn.sendall(b"LXRM1" + struct.pack("<Q", int(time.time())) + (b"\x42" * 32))

    import threading
    t = threading.Thread(target=do_proxy, daemon=True)
    t.start()
    try:
        r = subprocess.run([
            str(lexremote_bin), "run",
            "--addr", f"127.0.0.1:{proxy_port}",
            "--key", str(key_path),
            "status",
        ], capture_output=True, text=True, env={"LXL_CHECK": "1"}, timeout=5, check=False)
        assert r.returncode != 0, f"LXRM2 client must reject LXRM1 downgrade: {r}"
    finally:
        t.join(timeout=5.0)
        srv.close()


def test_lexremote_host(tmpdir: Path, lexremote_bin: Path) -> tuple[Path, Path, Path, Path]:
    print("[M8A-1] Running lexremote host tests (LXRM2, LXL_CHECK=1)...")
    env = {"LXL_CHECK": "1"}

    # Generate hybrid-pqc admin, host & attacker keys + cnsa2-strict key
    admin_pfx = tmpdir / "admin"
    host_pfx = tmpdir / "host"
    wrong_pfx = tmpdir / "wrong"
    cnsa_pfx = tmpdir / "cnsa"
    run_checked([str(lexremote_bin), "keygen", "--out", str(admin_pfx)], env=env)
    run_checked([str(lexremote_bin), "keygen", "--out", str(host_pfx)], env=env)
    run_checked([str(lexremote_bin), "keygen", "--out", str(wrong_pfx)], env=env)
    run_checked([str(lexremote_bin), "keygen", "--crypto-profile", "cnsa2-strict", "--out", str(cnsa_pfx)], env=env)

    # Verify .key permissions are 0600
    assert (admin_pfx.with_suffix(".key").stat().st_mode & 0o777) == 0o600
    assert (cnsa_pfx.with_suffix(".key").stat().st_mode & 0o777) == 0o600

    # Verify legacy 0x01 pubkey is unconditionally rejected at serve startup
    legacy_pub = tmpdir / "legacy.pub"
    legacy_pub.write_text(("01" + "aa" * 32) + "\n")
    r_leg = subprocess.run(
        [str(lexremote_bin), "serve", "--addr", "127.0.0.1:0", "--authorized-key", str(legacy_pub)],
        capture_output=True, text=True, env=env, timeout=5, check=False,
    )
    assert r_leg.returncode != 0, "serve must reject legacy 0x01 pubkey"
    print("  legacy 0x01 pubkey rejected at startup: OK")

    # Verify client rejects LXRM1 downgrade MITM
    test_mitm_downgrade_rejected(lexremote_bin, admin_pfx.with_suffix(".key"))

    # Start mutually authenticated hybrid-pqc LXRM2 server
    srv = subprocess.Popen(
        [str(lexremote_bin), "serve", "--addr", "127.0.0.1:0",
         "--authorized-key", str(admin_pfx.with_suffix(".pub")),
         "--host-key", str(host_pfx.with_suffix(".key"))],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env,
    )
    try:
        port = wait_for_listening(srv)
        # 1. Valid exec with pinned server identity (--server-pubkey)
        r_exec = run_checked([
            str(lexremote_bin), "run",
            "--addr", f"127.0.0.1:{port}",
            "--key", str(admin_pfx.with_suffix(".key")),
            "--server-pubkey", str(host_pfx.with_suffix(".pub")),
            "exec", "/bin/echo", "hello-hybrid-pqc",
        ], env=env)
        assert r_exec.stdout.strip() == "hello-hybrid-pqc", f"bad stdout: {r_exec.stdout!r}"

        # 1b. Wrong pinned --server-pubkey must be rejected
        r_wrong_srv = subprocess.run([
            str(lexremote_bin), "run",
            "--addr", f"127.0.0.1:{port}",
            "--key", str(admin_pfx.with_suffix(".key")),
            "--server-pubkey", str(wrong_pfx.with_suffix(".pub")),
            "status",
        ], capture_output=True, text=True, env=env, timeout=10, check=False)
        assert r_wrong_srv.returncode != 0, "wrong server-pubkey must be rejected"

        # 2. Non-zero exit code propagation
        r_nz = subprocess.run([
            str(lexremote_bin), "run",
            "--addr", f"127.0.0.1:{port}",
            "--key", str(admin_pfx.with_suffix(".key")),
            "--server-pubkey", str(host_pfx.with_suffix(".pub")),
            "exec", "/bin/sh", "-c", "echo boom-err >&2; exit 7",
        ], capture_output=True, text=True, env=env, timeout=10, check=False)
        assert r_nz.returncode == 7, f"expected rc=7, got {r_nz.returncode} ({r_nz.stdout!r} {r_nz.stderr!r})"
        assert "boom-err" in r_nz.stdout, f"expected stderr captured in output: {r_nz.stdout!r}"

        # 3. status + diag
        r_st = run_checked([
            str(lexremote_bin), "run",
            "--addr", f"127.0.0.1:{port}",
            "--key", str(admin_pfx.with_suffix(".key")),
            "--server-pubkey", str(host_pfx.with_suffix(".pub")),
            "status",
        ], env=env)
        assert "=== /proc/uptime ===" in r_st.stdout

        r_dg = run_checked([
            str(lexremote_bin), "run",
            "--addr", f"127.0.0.1:{port}",
            "--key", str(admin_pfx.with_suffix(".key")),
            "--server-pubkey", str(host_pfx.with_suffix(".pub")),
            "diag",
        ], env=env)
        assert len(r_dg.stdout) > 0

        # 4. Wrong client key rejected (encrypted AUTH_DENIED)
        r_bad = subprocess.run([
            str(lexremote_bin), "run",
            "--addr", f"127.0.0.1:{port}",
            "--key", str(wrong_pfx.with_suffix(".key")),
            "--server-pubkey", str(host_pfx.with_suffix(".pub")),
            "status",
        ], capture_output=True, text=True, env=env, timeout=10, check=False)
        assert r_bad.returncode == 1 and "AUTH_DENIED" in r_bad.stdout, f"wrong key not denied: {r_bad}"

        # 5. Tampered AEAD ciphertext / bogus KEM rejected
        assert send_raw_attack_lxrm2(port, b"\x11" + b"\x42" * 1600, b"\x00" * 32, b"\xaa" * 16)
        assert send_raw_attack_lxrm2(port, b"\x01" + b"\x55" * 64, b"\x00" * 16, b"\xbb" * 16)
        print("  hybrid-pqc LXRM2 (mAuth, exec, rc=7, status, diag, wrong-key, wrong-srv, MITM-downgrade, tamper): OK")
    finally:
        srv.terminate()
        srv.wait(timeout=5)

    # Start cnsa2-strict server (--once)
    srv2 = subprocess.Popen(
        [str(lexremote_bin), "serve", "--addr", "127.0.0.1:0",
         "--crypto-profile", "cnsa2-strict",
         "--authorized-key", str(cnsa_pfx.with_suffix(".pub")),
         "--once"],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env,
    )
    try:
        port2 = wait_for_listening(srv2)
        r_cnsa = run_checked([
            str(lexremote_bin), "run",
            "--addr", f"127.0.0.1:{port2}",
            "--crypto-profile", "cnsa2-strict",
            "--key", str(cnsa_pfx.with_suffix(".key")),
            "exec", "/bin/echo", "hello-cnsa2-strict",
        ], env=env)
        assert r_cnsa.stdout.strip() == "hello-cnsa2-strict"
        rc2 = srv2.wait(timeout=5)
        assert rc2 == 0, f"cnsa2-strict --once expected exit 0, got {rc2}"
        print("  cnsa2-strict LXRM2 (--once, LXL_CHECK=1): OK")
    finally:
        if srv2.poll() is None:
            srv2.kill()
            srv2.wait(timeout=5)

    return (
        admin_pfx.with_suffix(".key"),
        admin_pfx.with_suffix(".pub"),
        wrong_pfx.with_suffix(".key"),
        wrong_pfx.with_suffix(".pub"),
    )


REMOTE_HARNESS_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define SIOCSIFADDR    0x8916
#define SIOCSIFNETMASK 0x891c
#define SIOCADDRT      0x890b

static void put_be32(unsigned char *p, uint8_t a, uint8_t b, uint8_t c, uint8_t d) {
    p[0] = a; p[1] = b; p[2] = c; p[3] = d;
}

static int configure_slirp_static(void) {
    int s = socket(AF_INET, SOCK_DGRAM, 0);
    if (s < 0) return -1;
    unsigned char ifr[40];
    memset(ifr, 0, sizeof(ifr));
    strcpy((char *)ifr, "eth0");
    ifr[16] = 2;
    put_be32(ifr + 20, 10, 0, 2, 15);
    if (ioctl(s, SIOCSIFADDR, ifr) < 0) { close(s); return -1; }
    memset(ifr, 0, sizeof(ifr));
    strcpy((char *)ifr, "eth0");
    ifr[16] = 2;
    put_be32(ifr + 20, 255, 255, 255, 0);
    ioctl(s, SIOCSIFNETMASK, ifr);
    unsigned char rt[40];
    memset(rt, 0, sizeof(rt));
    rt[8] = 2; rt[24] = 2;
    put_be32(rt + 28, 10, 0, 2, 2);
    ioctl(s, SIOCADDRT, rt);
    close(s);
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    printf("[m8a-guest] waiting for /mnt/usr/bin/lexremote...\n");
    int ready = 0;
    for (int i = 0; i < 200; i++) {
        if (access("/mnt/usr/bin/lexremote", X_OK) == 0 &&
            access("/mnt/etc/admin.pub", R_OK) == 0) {
            ready = 1;
            break;
        }
        struct timespec ts = {0, 25 * 1000 * 1000};
        nanosleep(&ts, NULL);
    }
    if (!ready) {
        printf("[m8a-guest] FAIL: lexremote or admin.pub not mounted\n");
        return 1;
    }
    if (configure_slirp_static() < 0) {
        printf("[m8a-guest] FAIL: configure_slirp_static errno=%d\n", errno);
        return 1;
    }

    pid_t pid = fork();
    if (pid < 0) {
        printf("[m8a-guest] FAIL: fork errno=%d\n", errno);
        return 1;
    }
    if (pid == 0) {
        char *argv[] = {
            "/mnt/usr/bin/lexremote",
            "serve",
            "--addr", "0.0.0.0:2222",
            "--authorized-key", "/mnt/etc/admin.pub",
            NULL
        };
        execv(argv[0], argv);
        perror("execv lexremote");
        _exit(127);
    }

    /* Wait until /mnt/etc/m8_done appears (created by host exec command). */
    for (int i = 0; i < 1200; i++) {
        if (access("/mnt/etc/m8_done", F_OK) == 0) break;
        struct timespec ts = {0, 25 * 1000 * 1000};
        nanosleep(&ts, NULL);
    }
    int done = (access("/mnt/etc/m8_done", F_OK) == 0);
    kill(pid, SIGTERM);
    int st = 0;
    waitpid(pid, &st, 0);
    printf("[m8a-guest] done=%d\n", done);
    if (!done) return 1;
    printf("LEXREMOTE_KVM_PASS\n");
    return 0;
}
"""

M8ECHO_C = r"""
#include <stdio.h>
int main(int argc, char **argv) {
    for (int i = 1; i < argc; i++) {
        if (i > 1) putchar(' ');
        fputs(argv[i], stdout);
    }
    putchar('\n');
    return 0;
}
"""

M8STOP_C = r"""
#include <fcntl.h>
#include <stdio.h>
#include <unistd.h>
int main(void) {
    int fd = open("/mnt/etc/m8_done", O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) return 1;
    write(fd, "ok\n", 3);
    close(fd);
    puts("STOPPING");
    return 0;
}
"""


def test_lexremote_kvm(tmpdir: Path, kernel_elf: Path, lexfsd_elf: Path,
                       lexremote_bin: Path, admin_key: Path, admin_pub: Path, wrong_key: Path) -> None:
    print("[M8A-1] Running live KVM lexremote gate over SLIRP hostfwd...")
    sub = tmpdir / "kvm_remote"
    iso_root = sub / "iso_root"
    boot_dir = iso_root / "boot"
    rootfs = sub / "rootfs"
    (rootfs / "usr" / "bin").mkdir(parents=True, exist_ok=True)
    (rootfs / "etc").mkdir(parents=True, exist_ok=True)
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kernel_elf, boot_dir / "kernel.elf")
    shutil.copy2(lexfsd_elf, boot_dir / "lexfsd.elf")
    shutil.copy2(lexremote_bin, rootfs / "usr" / "bin" / "lexremote")
    os.chmod(rootfs / "usr" / "bin" / "lexremote", 0o755)
    shutil.copy2(admin_pub, rootfs / "etc" / "admin.pub")

    m8echo_c = sub / "m8echo.c"
    m8echo_c.write_text(M8ECHO_C)
    run_checked([MUSL_GCC, "-static", "-O2", str(m8echo_c), "-o", str(rootfs / "usr" / "bin" / "m8echo")])

    m8stop_c = sub / "m8stop.c"
    m8stop_c.write_text(M8STOP_C)
    run_checked([MUSL_GCC, "-static", "-O2", str(m8stop_c), "-o", str(rootfs / "usr" / "bin" / "m8stop")])

    harness_c = sub / "harness.c"
    harness_c.write_text(REMOTE_HARNESS_C)
    run_checked([MUSL_GCC, "-static", "-O2", str(harness_c), "-o", str(boot_dir / "init.elf")])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexKernel-M8A-Remote\n"
        "    protocol: limine\n"
        "    path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/init.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
    )
    iso_path = sub / "m8a_remote.iso"
    build_limine_iso(iso_root, iso_path)

    ext4_img = sub / "m8a_remote.img"
    with open(ext4_img, "wb") as f:
        f.truncate(32 * 1024 * 1024)
    run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lexm8r",
                 "-d", str(rootfs), str(ext4_img)])

    host_port = find_free_port()
    qemu_cmd = [
        QEMU,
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
        "-netdev", f"user,id=n0,net=10.0.2.0/24,hostfwd=tcp:127.0.0.1:{host_port}-:2222",
        "-device", "virtio-net-pci,netdev=n0,disable-legacy=on",
        "-cdrom", str(iso_path),
    ]

    t0 = time.monotonic()
    qproc = subprocess.Popen(
        qemu_cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    log_lines: list[str] = []
    try:
        # Wait until guest prints "[lexremote] listening"
        assert qproc.stdout is not None
        deadline = time.monotonic() + 30.0
        listening = False
        while time.monotonic() < deadline:
            ln = qproc.stdout.readline()
            if not ln:
                if qproc.poll() is not None:
                    break
                time.sleep(0.02)
                continue
            ln = ln.replace("\r", "")
            log_lines.append(ln)
            if "[lexremote] listening" in ln:
                listening = True
                break
        if not listening:
            raise RuntimeError("guest lexremote never started listening:\n" + "".join(log_lines))

        time.sleep(0.2)
        env = {"LXL_CHECK": "1"}
        # 1. status
        r_st = run_checked([
            str(lexremote_bin), "run",
            "--addr", f"127.0.0.1:{host_port}",
            "--key", str(admin_key),
            "status",
        ], env=env, timeout=20)
        assert "=== /proc/lexkernel ===" in r_st.stdout and "=== /proc/uptime ===" in r_st.stdout
        print("  KVM status: OK")

        # 2. diag
        r_dg = run_checked([
            str(lexremote_bin), "run",
            "--addr", f"127.0.0.1:{host_port}",
            "--key", str(admin_key),
            "diag",
        ], env=env, timeout=20)
        assert "=== /proc/lexkernel ===" in r_dg.stdout and "=== /proc/crash ===" in r_dg.stdout
        print("  KVM diag: OK")

        # 3. exec
        r_ex = run_checked([
            str(lexremote_bin), "run",
            "--addr", f"127.0.0.1:{host_port}",
            "--key", str(admin_key),
            "exec", "/mnt/usr/bin/m8echo", "hello-from-pqc-kvm",
        ], env=env, timeout=20)
        assert r_ex.stdout.strip() == "hello-from-pqc-kvm", f"unexpected exec stdout: {r_ex.stdout!r}"
        print("  KVM exec: OK")

        # 4. wrong key denied
        r_bad = subprocess.run([
            str(lexremote_bin), "run",
            "--addr", f"127.0.0.1:{host_port}",
            "--key", str(wrong_key),
            "status",
        ], capture_output=True, text=True, env=env, timeout=20, check=False)
        assert r_bad.returncode == 1 and "AUTH_DENIED" in r_bad.stdout, f"KVM wrong key not denied: {r_bad}"
        print("  KVM wrong key AUTH_DENIED: OK")

        # 5. signal clean shutdown via authenticated exec
        r_stop = run_checked([
            str(lexremote_bin), "run",
            "--addr", f"127.0.0.1:{host_port}",
            "--key", str(admin_key),
            "exec", "/mnt/usr/bin/m8stop",
        ], env=env, timeout=20)
        assert "STOPPING" in r_stop.stdout

        rest_out, rest_err = qproc.communicate(timeout=20)
        log_lines.append(rest_out.replace("\r", ""))
        if rest_err.strip():
            log_lines.append("\n[qemu stderr]\n" + rest_err.replace("\r", ""))
    finally:
        if qproc.poll() is None:
            qproc.kill()
            qproc.wait(timeout=5)

    elapsed = time.monotonic() - t0
    log = "".join(log_lines)
    if "LEXREMOTE_KVM_PASS" not in log:
        raise RuntimeError(f"M8A-1 KVM gate failed (missing LEXREMOTE_KVM_PASS):\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"M8A-1 KVM gate failed: missing telemetry line\n{log}")
    live_pages = int(tel_m.group(5))
    if live_pages != 58:
        raise RuntimeError(f"M8A-1 KVM gate failed: expected live_pages == 58, got {live_pages}\n{log}")

    run_checked(["e2fsck", "-fn", str(ext4_img)])
    print(f"[M8A-1] PASS (live_pages={live_pages}, e2fsck -fn == 0, {elapsed:.2f}s)")


GROW_HARNESS_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define TOTAL_MB 200
#define CHUNK_SIZE (1024 * 1024)

static void fill_pattern(uint8_t *buf, size_t n, uint32_t mb_idx) {
    uint32_t x = 0x9e3779b9u ^ (mb_idx * 0x85ebca6bu);
    uint32_t *w = (uint32_t *)buf;
    size_t words = n / 4;
    for (size_t i = 0; i < words; i++) {
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        w[i] = x;
    }
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    printf("[m8b-guest] waiting for /mnt/etc/origin.txt...\n");
    int ready = 0;
    for (int i = 0; i < 200; i++) {
        if (access("/mnt/etc/origin.txt", R_OK) == 0) {
            ready = 1;
            break;
        }
        struct timespec ts = {0, 25 * 1000 * 1000};
        nanosleep(&ts, NULL);
    }
    if (!ready) {
        printf("[m8b-guest] FAIL: expanded LexOSRoot not mounted\n");
        return 1;
    }

    uint8_t *wbuf = (uint8_t *)malloc(CHUNK_SIZE);
    uint8_t *rbuf = (uint8_t *)malloc(CHUNK_SIZE);
    if (!wbuf || !rbuf) {
        printf("[m8b-guest] FAIL: OOM\n");
        return 1;
    }

    const char *path = "/mnt/big_grown_200m.bin";
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) {
        printf("[m8b-guest] FAIL: open write %s errno=%d\n", path, errno);
        return 1;
    }
    printf("[m8b-guest] writing %d MiB into grown ext4 space...\n", TOTAL_MB);
    for (uint32_t m = 0; m < TOTAL_MB; m++) {
        fill_pattern(wbuf, CHUNK_SIZE, m);
        size_t off = 0;
        while (off < CHUNK_SIZE) {
            ssize_t w = write(fd, wbuf + off, CHUNK_SIZE - off);
            if (w <= 0) {
                printf("[m8b-guest] FAIL: write failed at mb=%u off=%zu errno=%d\n", m, off, errno);
                close(fd);
                return 1;
            }
            off += (size_t)w;
        }
    }
    if (fsync(fd) < 0) {
        printf("[m8b-guest] FAIL: fsync errno=%d\n", errno);
        close(fd);
        return 1;
    }
    close(fd);

    fd = open(path, O_RDONLY);
    if (fd < 0) {
        printf("[m8b-guest] FAIL: open read %s errno=%d\n", path, errno);
        return 1;
    }
    printf("[m8b-guest] verifying %d MiB readback...\n", TOTAL_MB);
    for (uint32_t m = 0; m < TOTAL_MB; m++) {
        size_t off = 0;
        while (off < CHUNK_SIZE) {
            ssize_t r = read(fd, rbuf + off, CHUNK_SIZE - off);
            if (r <= 0) {
                printf("[m8b-guest] FAIL: read failed at mb=%u off=%zu errno=%d\n", m, off, errno);
                close(fd);
                return 1;
            }
            off += (size_t)r;
        }
        fill_pattern(wbuf, CHUNK_SIZE, m);
        if (memcmp(rbuf, wbuf, CHUNK_SIZE) != 0) {
            printf("[m8b-guest] FAIL: data mismatch at mb=%u\n", m);
            close(fd);
            return 1;
        }
    }
    close(fd);
    free(wbuf);
    free(rbuf);
    printf("[m8b-guest] 200 MiB write+fsync+readback verified!\n");
    printf("LEXGROWFS_KVM_PASS\n");
    return 0;
}
"""


def test_lexgrowfs(tmpdir: Path, kernel_elf: Path, lexfsd_elf: Path) -> None:
    print("[M8A-2] Running lexgrowfs real-image expansion + live KVM 200 MiB write gate...")
    sub = tmpdir / "growfs"
    sub.mkdir(parents=True, exist_ok=True)
    lexgrowfs_musl = sub / "lexgrowfs"
    lexgrowfs_gcc = sub / "lexgrowfs_gcc"
    src_c = KERNEL_POC / "userspace" / "lexgrowfs.c"
    run_checked([GCC, "-O2", "-Wall", "-Wextra", str(src_c), "-o", str(lexgrowfs_gcc)])
    run_checked([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", str(src_c), "-o", str(lexgrowfs_musl)])

    # Build a 132 MiB 3-partition GPT image matching build_lexos_image.sh layout
    esp = sub / "esp"
    (esp / "EFI" / "BOOT").mkdir(parents=True)
    (esp / "EFI" / "BOOT" / "marker.txt").write_text("esp-ok\n")
    root = sub / "root"
    (root / "etc").mkdir(parents=True)
    (root / "etc" / "origin.txt").write_text("lexos-original-root\n" * 64)
    cfg = sub / "cfg"
    cfg.mkdir()
    cfg_content = "cluster=public-ready\nmode=production\n"
    (cfg / "lexos.conf").write_text(cfg_content)

    make_fat = KERNEL_POC / "scripts" / "make_fat32_esp.py"
    run_checked(["python3", str(make_fat), str(sub / "p1.img"), "16", str(esp), "allow-small", "LEXOS ESP"])
    run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-L", "LexOSRoot",
                 "-d", str(root), str(sub / "p2.img"), "96M"])
    subprocess.check_call(["truncate", "-s", "96M", str(sub / "p2.img")])
    run_checked(["python3", str(make_fat), str(sub / "p3.img"), "16", str(cfg), "allow-small", "LEXCFG"])
    orig_p3_bytes = (sub / "p3.img").read_bytes()

    disk_img = sub / "lexos_132m.img"
    subprocess.check_call(["truncate", "-s", "132M", str(disk_img)])
    sfdisk_in = (
        "label: gpt\n"
        'start=2048, size=32768, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="EFI System"\n'
        'start=34816, size=196608, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="LexOSRoot"\n'
        'start=231424, size=32768, type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7, name="LEXCFG"\n'
    )
    subprocess.run(["sfdisk", "-q", str(disk_img)], input=sfdisk_in, text=True, check=True)
    run_checked(["dd", f"if={sub / 'p1.img'}", f"of={disk_img}", "bs=512", "seek=2048", "conv=notrunc", "status=none"])
    run_checked(["dd", f"if={sub / 'p2.img'}", f"of={disk_img}", "bs=512", "seek=34816", "conv=notrunc", "status=none"])
    run_checked(["dd", f"if={sub / 'p3.img'}", f"of={disk_img}", "bs=512", "seek=231424", "conv=notrunc", "status=none"])

    orig_blocks_line = subprocess.check_output(["dumpe2fs", "-h", str(sub / "p2.img")], text=True, stderr=subprocess.DEVNULL)
    m_orig_blks = re.search(r"Block count:\s*(\d+)", orig_blocks_line)
    assert m_orig_blks
    orig_blocks = int(m_orig_blks.group(1))

    # Enlarge disk image 132 MiB -> 512 MiB and expand with lexgrowfs
    subprocess.check_call(["truncate", "-s", "512M", str(disk_img)])
    r1 = run_checked([str(lexgrowfs_musl), str(disk_img)])
    print("  " + r1.stdout.strip().replace("\n", "\n  "))

    # Verify idempotency
    r2 = run_checked([str(lexgrowfs_musl), str(disk_img)])
    assert "[lexgrowfs] already expanded" in r2.stdout, f"not idempotent: {r2.stdout!r}"
    print("  idempotent 2nd run: OK")

    # Verify GPT cleanly with zero PMBR mismatch warnings
    sfv = run_checked(["sfdisk", "--verify", str(disk_img)])
    assert "PMBR size mismatch" not in (sfv.stdout + sfv.stderr), f"PMBR warning: {sfv.stdout}{sfv.stderr}"
    dump = run_checked(["sfdisk", "-d", str(disk_img)]).stdout
    m2 = re.search(r"start=\s*(\d+),\s*size=\s*(\d+).*LexOSRoot", dump)
    m3 = re.search(r"start=\s*(\d+),\s*size=\s*(\d+).*LEXCFG", dump)
    assert m2 and m3
    p2s, p2n = int(m2.group(1)), int(m2.group(2))
    p3s, p3n = int(m3.group(1)), int(m3.group(2))

    p2x = sub / "p2x.img"
    p3x = sub / "p3x.img"
    run_checked(["dd", f"if={disk_img}", f"of={p2x}", "bs=512", f"skip={p2s}", f"count={p2n}", "status=none"])
    run_checked(["dd", f"if={disk_img}", f"of={p3x}", "bs=512", f"skip={p3s}", f"count={p3n}", "status=none"])

    run_checked(["e2fsck", "-fn", str(p2x)])
    new_hdr = subprocess.check_output(["dumpe2fs", "-h", str(p2x)], text=True, stderr=subprocess.DEVNULL)
    m_new_blks = re.search(r"Block count:\s*(\d+)", new_hdr)
    assert m_new_blks
    new_blocks = int(m_new_blks.group(1))
    assert new_blocks > orig_blocks * 4, f"expected >4x block growth: {orig_blocks} -> {new_blocks}"
    run_checked(["fsck.fat", "-n", str(p3x)])
    assert p3x.read_bytes() == orig_p3_bytes, "relocated LEXCFG is not byte-exact!"
    print(f"  sfdisk -V == 0, e2fsck -fn == 0 ({orig_blocks} -> {new_blocks} blocks), fsck.fat -n == 0, LEXCFG byte-exact: OK")

    # Boot KVM directly on the expanded 512 MiB GPT disk and write a 200 MiB file into grown space
    iso_root = sub / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kernel_elf, boot_dir / "kernel.elf")
    shutil.copy2(lexfsd_elf, boot_dir / "lexfsd.elf")
    harness_c = sub / "grow_harness.c"
    harness_c.write_text(GROW_HARNESS_C)
    run_checked([MUSL_GCC, "-static", "-O2", str(harness_c), "-o", str(boot_dir / "init.elf")])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexKernel-M8A-Grow\n"
        "    protocol: limine\n"
        "    path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/init.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
    )
    iso_path = sub / "m8a_grow.iso"
    build_limine_iso(iso_root, iso_path)

    t0 = time.monotonic()
    cmd = [
        QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "2",
        "-m", "512M",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-drive", f"file={disk_img},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
        "-boot", "order=d",
        "-cdrom", str(iso_path),
    ]
    res = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=90, check=False)
    elapsed = time.monotonic() - t0
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")

    if "LEXGROWFS_KVM_PASS" not in log:
        raise RuntimeError(f"M8A-2 KVM gate failed (missing LEXGROWFS_KVM_PASS):\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"M8A-2 KVM gate failed: missing telemetry line\n{log}")
    live_pages = int(tel_m.group(5))
    if live_pages != 22:
        raise RuntimeError(f"M8A-2 KVM gate failed: expected live_pages == 22, got {live_pages}\n{log}")

    # Re-verify expanded Partition 2 and relocated Partition 3 after live 200 MiB write
    run_checked(["dd", f"if={disk_img}", f"of={p2x}", "bs=512", f"skip={p2s}", f"count={p2n}", "status=none"])
    run_checked(["dd", f"if={disk_img}", f"of={p3x}", "bs=512", f"skip={p3s}", f"count={p3n}", "status=none"])
    run_checked(["e2fsck", "-fn", str(p2x)])
    assert p3x.read_bytes() == orig_p3_bytes, "LEXCFG modified after KVM run!"
    print(f"[M8A-2] PASS (200 MiB written & verified in grown space, live_pages={live_pages}, e2fsck -fn == 0, {elapsed:.2f}s)")


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexm8a-") as td:
        tmpdir = Path(td)
        print("[M8A] Building kernel.elf, lexfsd.elf, and lexremote...")
        run_checked(
            ["bash", "scripts/build_and_run_qemu.sh", "--link-only", "--emit-obj"],
            env={"LEXELLC": str(LXLC), "LXL_LIB": str(LXL_LIB), "BUILD_DIR": str(tmpdir / "kbuild")},
            timeout=180,
        )
        kernel_elf = tmpdir / "kbuild" / "iso_root" / "boot" / "kernel.elf"
        lexfsd_elf = tmpdir / "lexfsd.elf"
        run_checked([MUSL_GCC, "-static", "-O2", str(KERNEL_POC / "userspace" / "lexfsd.c"), "-o", str(lexfsd_elf)])

        lexremote_bin = tmpdir / "lexremote"
        run_checked([
            str(LXLC), str(REPO_ROOT / "lexell" / "cmd" / "lexremote.lxl"),
            "-L", str(LXL_LIB), "-O", "-o", str(lexremote_bin),
        ], env={"LXL_LIB": str(LXL_LIB)})
        os.chmod(lexremote_bin, 0o755)

        admin_key, admin_pub, wrong_key, _ = test_lexremote_host(tmpdir, lexremote_bin)
        test_lexremote_kvm(tmpdir, kernel_elf, lexfsd_elf, lexremote_bin, admin_key, admin_pub, wrong_key)
        test_lexgrowfs(tmpdir, kernel_elf, lexfsd_elf)
        print("[M8A] ALL GATES PASSED!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
