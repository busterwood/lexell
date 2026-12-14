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
import tarfile
import tempfile
import threading
import time
import urllib.request

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

import test_kvm_e2e as e2e  # noqa: E402

GO_BIN = os.environ.get("GO") or "/usr/bin/go"

GATE55_LAUNCHER_C = r"""
#include <errno.h>
#include <stdio.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static char *const NODE_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/lib:/usr/lib",
    "HOST=127.0.0.1",
    "PORT=3000",
    "TZ=UTC",
    NULL
};

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    struct stat st;
    int mounted = 0;
    for (int i = 0; i < 400; i++) {
        if (stat("/mnt/lost+found", &st) == 0 &&
            stat("/mnt/usr/bin/node", &st) == 0 &&
            stat("/mnt/server.js", &st) == 0) {
            mounted = 1;
            break;
        }
        usleep(10000);
    }
    if (!mounted) {
        fprintf(stderr, "[gate55] timeout waiting for /mnt/usr/bin/node and /mnt/server.js\n");
        return 1;
    }

    if (rmdir("/usr") != 0 && errno != ENOENT) {
        fprintf(stderr, "[gate55] rmdir /usr errno=%d\n", errno);
    }
    if (symlink("/mnt/usr", "/usr") != 0) {
        fprintf(stderr, "[gate55] symlink /usr errno=%d\n", errno);
        return 1;
    }
    if (rmdir("/lib") != 0 && errno != ENOENT) {
        fprintf(stderr, "[gate55] rmdir /lib errno=%d\n", errno);
    }
    if (symlink("/mnt/usr/lib", "/lib") != 0) {
        fprintf(stderr, "[gate55] symlink /lib errno=%d\n", errno);
        return 1;
    }
    if (rmdir("/etc") != 0 && errno != ENOENT) {
        fprintf(stderr, "[gate55] rmdir /etc errno=%d\n", errno);
    }
    if (symlink("/mnt/etc", "/etc") != 0) {
        fprintf(stderr, "[gate55] symlink /etc errno=%d\n", errno);
        return 1;
    }
    if (rmdir("/tmp") != 0 && errno != ENOENT) {
        fprintf(stderr, "[gate55] rmdir /tmp errno=%d\n", errno);
    }
    if (symlink("/mnt/tmp", "/tmp") != 0) {
        fprintf(stderr, "[gate55] symlink /tmp errno=%d\n", errno);
        return 1;
    }

    printf("[gate55 @ core 0] launching unmodified /usr/bin/node /mnt/server.js\n");
    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "[gate55] fork failed errno=%d\n", errno);
        return 2;
    }
    if (pid == 0) {
        char *const argv[] = { "/usr/bin/node", "/mnt/server.js", NULL };
        execve("/usr/bin/node", argv, NODE_ENVP);
        fprintf(stderr, "[gate55] execve /usr/bin/node failed errno=%d\n", errno);
        _exit(127);
    }

    int wst = 0;
    if (waitpid(pid, &wst, 0) != pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate55] node exited abnormally: 0x%x\n", wst);
        return 3;
    }
    printf("[gate55 @ core 0] ALL GATE 55 CHECKS PASSED!\n");
    return 0;
}
"""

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

GATE54_LAUNCHER_C = r"""
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static char *const PG_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/mnt/pgdata",
    "USER=postgres",
    "LOGNAME=postgres",
    "LD_LIBRARY_PATH=/lib:/usr/lib",
    "LANG=C",
    "LC_ALL=C",
    "TZ=UTC",
    NULL
};

static int run_cmd_capture(char *const argv[], char *out_buf, size_t out_cap, size_t *out_len, int quiet_err) {
    int pfd[2];
    if (pipe(pfd) != 0) return -1;
    pid_t pid = fork();
    if (pid < 0) {
        close(pfd[0]); close(pfd[1]);
        return -1;
    }
    if (pid == 0) {
        close(pfd[0]);
        dup2(pfd[1], STDOUT_FILENO);
        if (quiet_err) {
            int nfd = open("/dev/null", O_WRONLY);
            if (nfd >= 0) { dup2(nfd, STDERR_FILENO); close(nfd); }
        }
        close(pfd[1]);
        execve(argv[0], argv, PG_ENVP);
        fprintf(stderr, "[gate54] execve %s failed errno=%d\n", argv[0], errno);
        _exit(127);
    }
    close(pfd[1]);
    size_t pos = 0;
    for (;;) {
        char tmp[512];
        ssize_t n = read(pfd[0], tmp, sizeof(tmp));
        if (n < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (n == 0) break;
        fwrite(tmp, 1, (size_t)n, stdout);
        if (out_buf && pos + 1 < out_cap) {
            size_t take = (size_t)n;
            if (take > out_cap - 1 - pos) take = out_cap - 1 - pos;
            memcpy(out_buf + pos, tmp, take);
            pos += take;
        }
    }
    close(pfd[0]);
    if (out_buf && out_cap > 0) out_buf[pos] = '\0';
    if (out_len) *out_len = pos;
    int wst = 0;
    if (waitpid(pid, &wst, 0) != pid) return -1;
    if (!WIFEXITED(wst)) return -1;
    return WEXITSTATUS(wst);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    struct stat st;
    int mounted = 0;
    for (int i = 0; i < 400; i++) {
        if (stat("/mnt/lost+found", &st) == 0 && stat("/mnt/usr/bin/initdb", &st) == 0) {
            mounted = 1;
            break;
        }
        usleep(10000);
    }
    if (!mounted) {
        fprintf(stderr, "[gate54] timeout waiting for /mnt/usr/bin/initdb\n");
        return 1;
    }

    if (rmdir("/usr") != 0 && errno != ENOENT) {
        fprintf(stderr, "[gate54] rmdir /usr errno=%d\n", errno);
    }
    if (symlink("/mnt/usr", "/usr") != 0) {
        fprintf(stderr, "[gate54] symlink /usr errno=%d\n", errno);
        return 1;
    }
    if (rmdir("/lib") != 0 && errno != ENOENT) {
        fprintf(stderr, "[gate54] rmdir /lib errno=%d\n", errno);
    }
    if (symlink("/mnt/usr/lib", "/lib") != 0) {
        fprintf(stderr, "[gate54] symlink /lib errno=%d\n", errno);
        return 1;
    }
    if (rmdir("/etc") != 0 && errno != ENOENT) {
        fprintf(stderr, "[gate54] rmdir /etc errno=%d\n", errno);
    }
    if (symlink("/mnt/etc", "/etc") != 0) {
        fprintf(stderr, "[gate54] symlink /etc errno=%d\n", errno);
        return 1;
    }
    if (rmdir("/tmp") != 0 && errno != ENOENT) {
        fprintf(stderr, "[gate54] rmdir /tmp errno=%d\n", errno);
    }
    if (symlink("/mnt/tmp", "/tmp") != 0) {
        fprintf(stderr, "[gate54] symlink /tmp errno=%d\n", errno);
        return 1;
    }

    if (setgid(1000) != 0 || setuid(1000) != 0) {
        fprintf(stderr, "[gate54] setgid/setuid(1000) failed errno=%d\n", errno);
        return 2;
    }
    if (getuid() != 1000 || geteuid() != 1000 || getgid() != 1000 || getegid() != 1000) {
        fprintf(stderr, "[gate54] uid/gid mismatch: uid=%u euid=%u gid=%u egid=%u\n",
                (unsigned)getuid(), (unsigned)geteuid(), (unsigned)getgid(), (unsigned)getegid());
        return 2;
    }

    if (mkdir("/mnt/pgdata", 0700) != 0 && errno != EEXIST) {
        fprintf(stderr, "[gate54] mkdir /mnt/pgdata failed errno=%d\n", errno);
        return 3;
    }
    if (mkdir("/mnt/pgsock", 0755) != 0 && errno != EEXIST) {
        fprintf(stderr, "[gate54] mkdir /mnt/pgsock failed errno=%d\n", errno);
        return 3;
    }

    printf("[gate54 @ core 0] Step 54A: running unmodified /usr/bin/initdb (uid=%u euid=%u)\n",
           (unsigned)getuid(), (unsigned)geteuid());
    pid_t init_pid = fork();
    if (init_pid < 0) {
        fprintf(stderr, "[gate54] fork initdb failed errno=%d\n", errno);
        return 4;
    }
    if (init_pid == 0) {
        char *const argv[] = {
            "/usr/bin/initdb", "-D", "/mnt/pgdata",
            "--no-locale", "--encoding=UTF8", "-A", "trust", "-U", "postgres", NULL
        };
        execve("/usr/bin/initdb", argv, PG_ENVP);
        fprintf(stderr, "[gate54] execve initdb failed errno=%d\n", errno);
        _exit(127);
    }
    int wst = 0;
    if (waitpid(init_pid, &wst, 0) != init_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate54] initdb failed wstatus=0x%x\n", wst);
        return 5;
    }
    printf("[gate54 @ core 0] STEP_54A_INITDB_PASS\n");

    printf("[gate54 @ core 0] Step 54B: starting unmodified multi-process /usr/bin/postgres 18.7\n");
    pid_t pg_pid = fork();
    if (pg_pid < 0) {
        fprintf(stderr, "[gate54] fork postgres failed errno=%d\n", errno);
        return 6;
    }
    if (pg_pid == 0) {
        char *const argv[] = {
            "/usr/bin/postgres",
            "-D", "/mnt/pgdata",
            "-k", "/mnt/pgsock",
            "-h", "127.0.0.1",
            "-p", "5432",
            "-c", "shared_buffers=4MB",
            "-c", "max_connections=8",
            "-c", "dynamic_shared_memory_type=mmap",
            "-c", "io_method=sync",
            "-c", "autovacuum=off",
            "-c", "max_wal_size=64MB",
            "-c", "min_wal_size=32MB",
            NULL
        };
        execve("/usr/bin/postgres", argv, PG_ENVP);
        fprintf(stderr, "[gate54] execve postgres failed errno=%d\n", errno);
        _exit(127);
    }

    int ready = 0;
    for (int i = 0; i < 150; i++) {
        int st_check = 0;
        if (waitpid(pg_pid, &st_check, WNOHANG) == pg_pid) {
            fprintf(stderr, "[gate54] postgres exited prematurely wstatus=0x%x\n", st_check);
            return 7;
        }
        char probe_buf[256];
        size_t probe_len = 0;
        char *const probe_argv[] = {
            "/usr/bin/psql", "-h", "127.0.0.1", "-p", "5432", "-U", "postgres", "-d", "postgres",
            "-At", "-c", "SELECT 1;", NULL
        };
        int prc = run_cmd_capture(probe_argv, probe_buf, sizeof(probe_buf), &probe_len, 1);
        if (prc == 0 && strstr(probe_buf, "1") != NULL) {
            ready = 1;
            break;
        }
        usleep(50000);
    }
    if (!ready) {
        fprintf(stderr, "[gate54] timeout waiting for postgres TCP 127.0.0.1:5432\n");
        kill(pg_pid, SIGTERM);
        waitpid(pg_pid, &wst, 0);
        return 8;
    }
    printf("[gate54 @ core 0] STEP_54B_POSTGRES_READY\n");

    printf("[gate54 @ core 0] Step 54C: running unmodified /usr/bin/psql ACID TCP transaction\n");
    static const char SQL_TX[] =
        "SELECT version();\n"
        "BEGIN;\n"
        "CREATE TABLE accounts(id INT PRIMARY KEY, owner TEXT, balance INT);\n"
        "INSERT INTO accounts VALUES (1,'alice',1000),(2,'bob',500);\n"
        "UPDATE accounts SET balance=balance-200 WHERE id=1;\n"
        "UPDATE accounts SET balance=balance+200 WHERE id=2;\n"
        "COMMIT;\n"
        "SELECT id, owner, balance FROM accounts ORDER BY id;\n"
        "SELECT sum(balance) FROM accounts;\n";
    char sql_out[4096];
    size_t sql_out_len = 0;
    char *const psql_argv[] = {
        "/usr/bin/psql", "-h", "127.0.0.1", "-p", "5432", "-U", "postgres", "-d", "postgres",
        "-v", "ON_ERROR_STOP=1", "-At", "-c", (char *)SQL_TX, NULL
    };
    int qrc = run_cmd_capture(psql_argv, sql_out, sizeof(sql_out), &sql_out_len, 0);
    if (qrc != 0) {
        fprintf(stderr, "[gate54] psql transaction failed rc=%d\n", qrc);
        kill(pg_pid, SIGTERM);
        waitpid(pg_pid, &wst, 0);
        return 9;
    }
    if (!strstr(sql_out, "PostgreSQL 18.7") ||
        !strstr(sql_out, "1|alice|800") ||
        !strstr(sql_out, "2|bob|700") ||
        !strstr(sql_out, "1500")) {
        fprintf(stderr, "[gate54] psql output mismatch:\n%s\n", sql_out);
        kill(pg_pid, SIGTERM);
        waitpid(pg_pid, &wst, 0);
        return 10;
    }
    printf("[gate54 @ core 0] STEP_54C_PSQL_PASS\n");

    printf("[gate54 @ core 0] Step 54D: sending SIGTERM to postmaster pid=%d\n", (int)pg_pid);
    if (kill(pg_pid, SIGTERM) != 0) {
        fprintf(stderr, "[gate54] kill(SIGTERM) failed errno=%d\n", errno);
        return 11;
    }
    if (waitpid(pg_pid, &wst, 0) != pg_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate54] postgres shutdown abnormal wstatus=0x%x\n", wst);
        return 12;
    }
    printf("[gate54 @ core 0] STEP_54D_SHUTDOWN_PASS\n");
    printf("[gate54 @ core 0] ALL GATE 54 CHECKS PASSED!\n");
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


def test_gate54_postgres18(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 54] Booting real unmodified PostgreSQL 18.7 (initdb + multi-process postgres + psql TCP) on Ring-3 ext4...")
    g54_dir = tmpdir / "gate54_postgres18"
    iso_root = g54_dir / "iso_root"
    boot_dir = iso_root / "boot"
    ext4_root = g54_dir / "ext4_root"
    boot_dir.mkdir(parents=True, exist_ok=True)
    ext4_root.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    pg_bins = [Path("/usr/bin/initdb"), Path("/usr/bin/postgres"), Path("/usr/bin/psql")]
    for b in pg_bins:
        if not b.exists():
            raise RuntimeError(f"Missing host PostgreSQL binary: {b}")

    bb_bin = g54_dir / "lexell_busybox"
    e2e._compile_cached_lxl_bin(
        e2e.REPO_ROOT / "lexell" / "busybox" / "busybox.lxl",
        "lexell_busybox",
        bb_bin,
        [e2e.REPO_ROOT / "lexell" / "busybox" / "busybox.lxl", e2e.LXLC],
    )

    host_libs = e2e.collect_host_ldd_libs(pg_bins + [bb_bin])
    print(f"  [Gate 54] Packaging initdb + postgres (18.7) + psql + {len(host_libs)} shared libs + /usr/share/postgresql onto ext4")

    (ext4_root / "usr" / "bin").mkdir(parents=True, exist_ok=True)
    (ext4_root / "usr" / "lib").mkdir(parents=True, exist_ok=True)
    (ext4_root / "usr" / "share").mkdir(parents=True, exist_ok=True)
    (ext4_root / "lib64").mkdir(parents=True, exist_ok=True)
    (ext4_root / "etc").mkdir(parents=True, exist_ok=True)
    (ext4_root / "tmp").mkdir(parents=True, exist_ok=True)
    os.chmod(ext4_root / "tmp", 0o1777)

    for b in pg_bins:
        dst = ext4_root / "usr" / "bin" / b.name
        shutil.copy2(b, dst)
        os.chmod(dst, 0o755)

    shutil.copytree(Path("/usr/share/postgresql"), ext4_root / "usr" / "share" / "postgresql", symlinks=False)
    pg_lib_dir = ext4_root / "usr" / "lib" / "postgresql"
    pg_lib_dir.mkdir(parents=True, exist_ok=True)
    for so_path in Path("/usr/lib/postgresql").glob("*.so"):
        dst = pg_lib_dir / so_path.name
        shutil.copy2(so_path, dst)
        os.chmod(dst, 0o755)

    ld_linux_real: Path | None = None
    for arcname, real_path in sorted(host_libs.items()):
        if arcname.endswith("ld-linux-x86-64.so.2"):
            ld_linux_real = real_path
            dst = ext4_root / "usr" / "lib" / "ld-linux-x86-64.so.2"
        else:
            dst = ext4_root / arcname
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(real_path, dst)
        os.chmod(dst, 0o755)
    assert ld_linux_real is not None
    os.symlink("../usr/lib/ld-linux-x86-64.so.2", ext4_root / "lib64" / "ld-linux-x86-64.so.2")

    (ext4_root / "etc" / "passwd").write_text(
        "root:x:0:0:root:/root:/bin/sh\n"
        "postgres:x:1000:1000:PostgreSQL:/mnt/pgdata:/bin/sh\n"
    )
    (ext4_root / "etc" / "group").write_text(
        "root:x:0:\n"
        "postgres:x:1000:\n"
    )
    (ext4_root / "etc" / "hosts").write_text("127.0.0.1 localhost\n")

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, "lib64/ld-linux-x86-64.so.2", ld_linux_real.read_bytes(), 0o755)
        e2e.add_tar_bytes(tf, "bin/sh", bb_bin.read_bytes(), 0o755)

    launcher_c = g54_dir / "gate54_launcher.c"
    launcher_c.write_text(GATE54_LAUNCHER_C)
    launcher_elf = boot_dir / "gate54_launcher.elf"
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
        "    module_path: boot():/boot/gate54_launcher.elf\n"
        "    module_cmdline: gate54_launcher\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext4_img = g54_dir / "ext4_192m.img"
    with open(ext4_img, "wb") as f:
        f.truncate(192 * 1024 * 1024)
    e2e.run_checked([
        "mke2fs", "-q", "-t", "ext4", "-b", "4096", "-N", "32768",
        "-F", "-L", "gate54", "-d", str(ext4_root), str(ext4_img),
    ])

    iso_path = g54_dir / "kernel.iso"
    e2e.build_limine_iso(iso_root, iso_path)

    cmd = [
        e2e.QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "2",
        "-m", "768M",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-drive", f"file={ext4_img},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
        "-netdev", "user,id=n0",
        "-device", "virtio-net-pci,netdev=n0,disable-legacy=on",
        "-cdrom", str(iso_path),
    ]

    t_start = time.monotonic()
    res = subprocess.run(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        timeout=90,
    )
    elapsed_s = time.monotonic() - t_start
    log = res.stdout
    if res.returncode != 33:
        raise RuntimeError(f"Gate 54 QEMU exited with status {res.returncode} (expected 33)\n{log}")

    for marker in (
        "[lexfsd] mounted persistent ext4 filesystem at /mnt",
        "[gate54 @ core 0] STEP_54A_INITDB_PASS",
        "[gate54 @ core 0] STEP_54B_POSTGRES_READY",
        "PostgreSQL 18.7",
        "1|alice|800",
        "2|bob|700",
        "1500",
        "[gate54 @ core 0] STEP_54C_PSQL_PASS",
        "[gate54 @ core 0] STEP_54D_SHUTDOWN_PASS",
        "[gate54 @ core 0] ALL GATE 54 CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 54 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 54 log:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 58:
        raise RuntimeError(f"Gate 54 leaked physical frames! Expected live_pages == 58 (virtio-net zero-leak baseline), got {live_pages}\n{log}")

    fsck_res = e2e.run_checked(["e2fsck", "-fn", str(ext4_img)])
    ver_m = re.search(r"^(PostgreSQL 18\.7[^\r\n]*)", log, re.MULTILINE)
    ver_line = ver_m.group(1) if ver_m else "PostgreSQL 18.7"
    print("  [Gate 54A] initdb -D /mnt/pgdata --no-locale --encoding=UTF8 -A trust -U postgres -> exit=0")
    print("  [Gate 54B] multi-process postgres 18.7 listening on 127.0.0.1:5432 + /mnt/pgsock/.s.PGSQL.5432")
    print(f"  [Gate 54C] psql TCP ACID transaction -> {ver_line[:60]}... | rows=[1|alice|800, 2|bob|700] | sum=1500")
    print("  [Gate 54D] SIGTERM clean checkpoint shutdown -> exit=0")
    print(f"  [Gate 54 e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))
    print(
        f"  PASS Gate 54 (PostgreSQL 18.7 initdb + multi-process postgres + psql TCP on Ring-3 ext4): "
        f"QEMU exit=33, ticks={ticks}, syscalls={syscalls}, preempts={preempts}, virtio_irqs={virtio_irqs}, "
        f"live_pages={live_pages} (== 58 virtio-net baseline), e2fsck=0, elapsed={elapsed_s:.2f}s"
    )


def _find_host_node() -> tuple[Path, str]:
    node_path: Path | None = None
    mise_bin = shutil.which("mise")
    if mise_bin:
        res = subprocess.run([mise_bin, "which", "node"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        if res.returncode == 0 and res.stdout.strip():
            cand = Path(res.stdout.strip()).resolve()
            if cand.exists():
                node_path = cand
    if node_path is None:
        which_node = shutil.which("node")
        if which_node:
            cand = Path(which_node).resolve()
            if cand.exists():
                node_path = cand
    if node_path is None:
        raise RuntimeError("Could not locate host node binary via 'mise which node' or 'shutil.which(\"node\")'")
    ver = e2e.run_checked([str(node_path), "--version"]).stdout.strip()
    if not ver.startswith("v26."):
        raise RuntimeError(f"Expected Node.js v26.x, found {ver!r} at {node_path}")
    return node_path, ver


def _expected_sieve_checksum(n: int) -> tuple[int, int]:
    is_prime = bytearray([1]) * (n + 1)
    is_prime[0] = 0
    is_prime[1] = 0
    i = 2
    while i * i <= n:
        if is_prime[i]:
            for j in range(i * i, n + 1, i):
                is_prime[j] = 0
        i += 1
    primes = 0
    checksum = 0
    for p in range(2, n + 1):
        if is_prime[p]:
            primes += 1
            checksum = (checksum * 131 + p) & 0xFFFFFFFF
    return primes, checksum


def test_gate55_nodejs26(tmpdir: Path, kbuild: Path) -> None:
    node_bin, node_ver = _find_host_node()
    print(f"[Gate 55] Booting real unmodified Node.js {node_ver} (V8 JIT + libuv + http + crypto + fs.promises) on Ring-3 ext4...")
    g55_dir = tmpdir / "gate55_nodejs26"
    iso_root = g55_dir / "iso_root"
    boot_dir = iso_root / "boot"
    ext4_root = g55_dir / "ext4_root"
    boot_dir.mkdir(parents=True, exist_ok=True)
    ext4_root.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    host_libs = e2e.collect_host_ldd_libs([node_bin])
    print(
        f"  [Gate 55] Packaging {node_bin.name} ({node_bin.stat().st_size // (1024 * 1024)} MiB) "
        f"+ {len(host_libs)} shared libs + server.js onto 256 MiB ext4"
    )

    (ext4_root / "usr" / "bin").mkdir(parents=True, exist_ok=True)
    (ext4_root / "usr" / "lib").mkdir(parents=True, exist_ok=True)
    (ext4_root / "lib64").mkdir(parents=True, exist_ok=True)
    (ext4_root / "etc").mkdir(parents=True, exist_ok=True)
    (ext4_root / "tmp").mkdir(parents=True, exist_ok=True)
    os.chmod(ext4_root / "tmp", 0o1777)

    dst_node = ext4_root / "usr" / "bin" / "node"
    shutil.copy2(node_bin, dst_node)
    os.chmod(dst_node, 0o755)

    ld_linux_real: Path | None = None
    for arcname, real_path in sorted(host_libs.items()):
        if arcname.endswith("ld-linux-x86-64.so.2"):
            ld_linux_real = real_path
            dst = ext4_root / "usr" / "lib" / "ld-linux-x86-64.so.2"
        else:
            dst = ext4_root / arcname
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(real_path, dst)
        os.chmod(dst, 0o755)
    assert ld_linux_real is not None
    os.symlink("../usr/lib/ld-linux-x86-64.so.2", ext4_root / "lib64" / "ld-linux-x86-64.so.2")

    (ext4_root / "etc" / "passwd").write_text("root:x:0:0:root:/root:/bin/sh\n")
    (ext4_root / "etc" / "group").write_text("root:x:0:\n")
    (ext4_root / "etc" / "hosts").write_text("127.0.0.1 localhost\n")

    server_js_src = e2e.KERNEL_POC / "apps" / "node_server" / "server.js"
    dst_js = ext4_root / "server.js"
    shutil.copy2(server_js_src, dst_js)
    os.chmod(dst_js, 0o644)

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, "lib64/ld-linux-x86-64.so.2", ld_linux_real.read_bytes(), 0o755)

    launcher_c = g55_dir / "gate55_launcher.c"
    launcher_c.write_text(GATE55_LAUNCHER_C)
    launcher_elf = boot_dir / "gate55_launcher.elf"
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
        "    module_path: boot():/boot/gate55_launcher.elf\n"
        "    module_cmdline: gate55_launcher\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext4_img = g55_dir / "ext4_256m.img"
    with open(ext4_img, "wb") as f:
        f.truncate(256 * 1024 * 1024)
    e2e.run_checked([
        "mke2fs", "-q", "-t", "ext4", "-b", "4096", "-N", "32768",
        "-F", "-L", "gate55", "-d", str(ext4_root), str(ext4_img),
    ])

    iso_path = g55_dir / "kernel.iso"
    e2e.build_limine_iso(iso_root, iso_path)

    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
        probe.bind(("127.0.0.1", 0))
        http_port = probe.getsockname()[1]

    cmd = [
        e2e.QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "2",
        "-m", "1536M",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-drive", f"file={ext4_img},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
        "-netdev", f"user,id=n0,hostfwd=tcp:127.0.0.1:{http_port}-:3000",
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
            if "[node_server] listening on" in clean:
                server_ready.set()

    reader_thr = threading.Thread(target=reader, daemon=True)
    reader_thr.start()

    try:
        if not server_ready.wait(timeout=60.0):
            raise RuntimeError("Gate 55 timed out waiting for node_server listening banner\n" + "".join(log_lines))

        base_url = f"http://127.0.0.1:{http_port}"

        st, health = _http_request(f"{base_url}/health", timeout=20.0)
        if (
            st != 200
            or health.get("status") != "ok"
            or health.get("node_version") != node_ver
            or health.get("arch") != "x64"
            or int(health.get("totalmem", 0)) <= 0
            or int(health.get("cpus", 0)) < 1
        ):
            raise RuntimeError(f"Gate 55 /health mismatch: status={st} body={health!r}")
        print(f"  [Gate 55A] GET /health -> 200 {health}")

        exp_primes, exp_checksum = _expected_sieve_checksum(5000)
        def run_jit(req_i: int) -> dict:
            jst, jbody = _http_request(f"{base_url}/jit?n=5000", timeout=20.0)
            if (
                jst != 200
                or jbody.get("n") != 5000
                or jbody.get("primes") != exp_primes
                or jbody.get("checksum") != exp_checksum
            ):
                raise RuntimeError(f"Gate 55 /jit[{req_i}] mismatch: status={jst} body={jbody!r}")
            return jbody

        # Exercise sequential + parallel V8 JIT invocations
        jit_first = run_jit(0)
        with ThreadPoolExecutor(max_workers=4) as pool:
            jit_rest = list(pool.map(run_jit, range(1, 9)))
        print(f"  [Gate 55B] 9x GET /jit?n=5000 -> 200 primes={jit_first['primes']} checksum={jit_rest[-1]['checksum']}")

        payload = (b"lexell-node26-v8-libuv-fspromises-sha256-payload-0123456789abcdef-" * 96)
        exp_sha = hashlib.sha256(payload).hexdigest()
        hst, hbody = _http_request(f"{base_url}/hash", data=payload, method="POST", timeout=20.0)
        if hst != 200 or hbody.get("len") != len(payload) or hbody.get("sha256") != exp_sha:
            raise RuntimeError(f"Gate 55 /hash mismatch: status={hst} body={hbody!r} expected_sha={exp_sha}")
        print(f"  [Gate 55C] POST /hash ({len(payload)}B via fs.promises + sha256) -> 200 len={hbody['len']} sha256={hbody['sha256'][:16]}...")

        sst, sbody = _http_request(f"{base_url}/shutdown", data=b"", method="POST", timeout=20.0)
        if sst != 200 or sbody.get("status") != "shutting_down":
            raise RuntimeError(f"Gate 55 /shutdown mismatch: status={sst} body={sbody!r}")
        print(f"  [Gate 55D] POST /shutdown -> 200 {sbody}")

        rc = proc.wait(timeout=20)
        reader_thr.join(timeout=5.0)
    except Exception as exc:
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=5)
        reader_thr.join(timeout=2.0)
        raise RuntimeError(f"Gate 55 failed: {exc}\n--- serial log ---\n{''.join(log_lines)}") from exc
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=5)
            reader_thr.join(timeout=2.0)

    elapsed_s = time.monotonic() - t_start
    log = "".join(log_lines)
    if rc != 33:
        raise RuntimeError(f"Gate 55 QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "[lexfsd] mounted persistent ext4 filesystem at /mnt",
        "[node_server] listening on",
        "[node_server] shutdown complete",
        "[gate55 @ core 0] ALL GATE 55 CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 55 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 55 log:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 58:
        raise RuntimeError(f"Gate 55 leaked physical frames! Expected live_pages == 58 (virtio-net zero-leak baseline), got {live_pages}\n{log}")

    fsck_res = e2e.run_checked(["e2fsck", "-fn", str(ext4_img)])
    print(f"  [Gate 55 e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))
    print(
        f"  PASS Gate 55 (Node.js {node_ver} V8 JIT + libuv + http + crypto + fs.promises on Ring-3 ext4): "
        f"QEMU exit=33, ticks={ticks}, syscalls={syscalls}, preempts={preempts}, virtio_irqs={virtio_irqs}, "
        f"live_pages={live_pages} (== 58 virtio-net baseline), e2fsck=0, elapsed={elapsed_s:.2f}s"
    )


GATES = {
    53: test_gate53_go_http_server,
    54: test_gate54_postgres18,
    55: test_gate55_nodejs26,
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
