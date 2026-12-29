#!/usr/bin/env python3
"""Live KVM verification test for unmodified host git + git-remote-https (TLS 1.3) on LexKernel."""

from __future__ import annotations

import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
KERNEL_POC = TESTS_DIR.parent

sys.path.insert(0, str(TESTS_DIR))

import test_kvm_e2e as e2e  # noqa: E402
import test_languages as lang  # noqa: E402


INIT_GIT_LAUNCHER_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#ifndef SYS_LEXELL_SET_SERVICE_CTX
#define SYS_LEXELL_SET_SERVICE_CTX 1474
#endif
#define SVC_CTX_EXT_MAGIC 0x53564358ffffffffULL
#define SVC_ISO_PROC   1
#define SVC_ISO_SIGNAL 2
#define SVC_ISO_NET    4

struct lexell_svc_ctx_ext {
    uint32_t service_id;
    uint32_t service_gen;
    uint32_t virtual_ip;
    uint16_t wire_port;
    uint16_t logical_port;
    uint32_t mem_limit_pages;
    uint32_t uid;
    uint32_t gid;
    uint16_t max_tasks;
    uint16_t isolation_flags;
    uint16_t aux_port;
    uint16_t team_id;
};

static char *const GIT_ENVP[] = {
    "HOME=/tmp",
    "PATH=/usr/lib/git-core:/usr/bin:/bin",
    "LD_LIBRARY_PATH=/usr/lib:/lib",
    "GIT_EXEC_PATH=/usr/lib/git-core",
    "GIT_SSL_CAINFO=/etc/ssl/certs/ca-certificates.crt",
    "SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt",
    "GIT_TERMINAL_PROMPT=0",
    "USER=app",
    "LOGNAME=app",
    NULL
};

static int read_live_pages(long *out_pages) {
    int fd = open("/proc/lexkernel", O_RDONLY);
    if (fd < 0) return -1;
    char buf[1024];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    const char *p = strstr(buf, "live_pages=");
    if (!p) return -1;
    *out_pages = strtol(p + 11, NULL, 10);
    return 0;
}

static int apply_svc_ctx(uint32_t service_id, uint32_t uid, uint16_t team_id,
                         uint16_t wire_port, uint16_t logical_port, const char *root_dir) {
    struct lexell_svc_ctx_ext ext;
    memset(&ext, 0, sizeof(ext));
    ext.service_id = service_id;
    ext.service_gen = 1;
    ext.wire_port = wire_port;
    ext.logical_port = logical_port;
    ext.mem_limit_pages = 131072; /* 512 MiB */
    ext.uid = uid;
    ext.gid = uid;
    ext.max_tasks = 160;
    ext.isolation_flags = SVC_ISO_PROC | SVC_ISO_SIGNAL | SVC_ISO_NET;
    ext.team_id = team_id;
    if (syscall(SYS_LEXELL_SET_SERVICE_CTX, SVC_CTX_EXT_MAGIC, &ext, sizeof(ext), 0, 0) != 0) {
        fprintf(stderr, "[init_git] SYS_LEXELL_SET_SERVICE_CTX(svc=%u) failed errno=%d\n", service_id, errno);
        return -1;
    }
    if (chroot(root_dir) != 0) {
        fprintf(stderr, "[init_git] chroot(%s) failed errno=%d\n", root_dir, errno);
        return -1;
    }
    if (chdir("/") != 0) {
        fprintf(stderr, "[init_git] chdir(/) failed errno=%d\n", errno);
        return -1;
    }
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    struct stat st;
    int mounted = 0;
    for (int i = 0; i < 400; i++) {
        if (stat("/mnt/lost+found", &st) == 0 &&
            stat("/mnt/svc_git/usr/bin/git", &st) == 0 &&
            stat("/mnt/svc_git/usr/bin/python3", &st) == 0 &&
            stat("/mnt/svc_git/app/git_driver.py", &st) == 0) {
            mounted = 1;
            break;
        }
        usleep(10000);
    }
    if (!mounted) {
        fprintf(stderr, "[init_git] timeout waiting for /mnt/svc_git/usr/bin/git\n");
        return 1;
    }

    long live_before = -1;
    (void)read_live_pages(&live_before);

    printf("[init_git @ core 0] launching ServiceCtx(6701, uid=1000, chroot=/mnt/svc_git) /usr/bin/python3 -u /app/git_driver.py\n");
    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "[init_git] fork failed errno=%d\n", errno);
        return 2;
    }
    if (pid == 0) {
        if (apply_svc_ctx(6701, 1000, 1, 8447, 8447, "/mnt/svc_git") != 0) _exit(125);
        char *const argv[] = { "/usr/bin/python3", "-u", "/app/git_driver.py", NULL };
        execve("/usr/bin/python3", argv, GIT_ENVP);
        fprintf(stderr, "[init_git] execve /usr/bin/python3 failed errno=%d\n", errno);
        _exit(127);
    }

    int wst = 0;
    if (waitpid(pid, &wst, 0) != pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[init_git] git_driver failed: status=0x%x (exited=%d code=%d sig=%d)\n",
                wst, WIFEXITED(wst), WIFEXITED(wst) ? WEXITSTATUS(wst) : -1,
                WIFSIGNALED(wst) ? WTERMSIG(wst) : -1);
        return 3;
    }

    long live_after = -1;
    (void)read_live_pages(&live_after);
    printf("[init_git @ core 0] live_before=%ld live_after=%ld\n", live_before, live_after);
    printf("[init_git @ core 0] ALL GIT CHECKS PASSED!\n");
    return 0;
}
"""


GIT_DRIVER_PY = r"""#!/usr/bin/env python3
from __future__ import annotations

import hashlib
import http.server
import os
from pathlib import Path
import socket
import ssl
import subprocess
import sys
import threading
import time


def run_git(args: list[str], cwd: Path | None = None, check: bool = True) -> subprocess.CompletedProcess[str]:
    cmd = ["git", *args]
    res = subprocess.run(
        cmd,
        cwd=str(cwd) if cwd is not None else None,
        capture_output=True,
        text=True,
        timeout=60,
    )
    if check and res.returncode != 0:
        raise RuntimeError(
            f"Command {cmd!r} (cwd={cwd}) failed rc={res.returncode}\n"
            f"stdout:\n{res.stdout}\nstderr:\n{res.stderr}"
        )
    return res


def run_sh(script: str, cwd: Path | None = None) -> subprocess.CompletedProcess[str]:
    res = subprocess.run(
        ["/bin/sh", "-c", script],
        cwd=str(cwd) if cwd is not None else None,
        capture_output=True,
        text=True,
        timeout=30,
    )
    if res.returncode != 0:
        raise RuntimeError(
            f"/bin/sh -c {script!r} failed rc={res.returncode}\n"
            f"stdout:\n{res.stdout}\nstderr:\n{res.stderr}"
        )
    return res


class GitCGIHandler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"

    def log_message(self, fmt: str, *args: object) -> None:
        pass

    def _read_body(self) -> bytes:
        te = self.headers.get("Transfer-Encoding", "").lower()
        if "chunked" in te:
            chunks: list[bytes] = []
            while True:
                line = self.rfile.readline()
                if not line:
                    break
                size_str = line.split(b";", 1)[0].strip()
                if not size_str:
                    continue
                size = int(size_str, 16)
                if size == 0:
                    while True:
                        trailer = self.rfile.readline()
                        if not trailer or trailer in (b"\r\n", b"\n"):
                            break
                    break
                chunks.append(self.rfile.read(size))
                self.rfile.read(2)  # CRLF
            return b"".join(chunks)
        clen_s = self.headers.get("Content-Length")
        if clen_s:
            clen = int(clen_s)
            if clen > 0:
                return self.rfile.read(clen)
        return b""

    def _handle_cgi(self) -> None:
        path_info, _, query_string = self.path.partition("?")
        body = self._read_body()

        env = os.environ.copy()
        env["GIT_PROJECT_ROOT"] = "/tmp/srv_repos"
        env["GIT_HTTP_EXPORT_ALL"] = "1"
        env["PATH_INFO"] = path_info
        env["QUERY_STRING"] = query_string
        env["REQUEST_METHOD"] = self.command
        env["REMOTE_USER"] = "lex"
        env["REMOTE_ADDR"] = "127.0.0.1"
        env["SERVER_PROTOCOL"] = self.request_version

        for k, v in self.headers.items():
            hk = k.upper().replace("-", "_")
            if hk in ("CONTENT_TYPE", "CONTENT_LENGTH"):
                env[hk] = v
            else:
                env["HTTP_" + hk] = v
        if body or "CONTENT_LENGTH" in env:
            env["CONTENT_LENGTH"] = str(len(body))

        proc = subprocess.run(
            ["/usr/lib/git-core/git-http-backend"],
            input=body,
            capture_output=True,
            env=env,
            timeout=60,
        )
        if proc.returncode != 0:
            err_msg = proc.stderr.decode("utf-8", errors="replace")
            print(f"[git_http_backend] rc={proc.returncode} path={self.path} stderr={err_msg}", flush=True)
            self.send_error(500, "git-http-backend failed")
            return

        raw = proc.stdout
        sep_idx = raw.find(b"\r\n\r\n")
        sep_len = 4
        nl_idx = raw.find(b"\n\n")
        if nl_idx != -1 and (sep_idx == -1 or nl_idx < sep_idx):
            sep_idx = nl_idx
            sep_len = 2

        if sep_idx == -1:
            self.send_error(500, "malformed CGI output")
            return

        hdr_bytes = raw[:sep_idx]
        resp_body = raw[sep_idx + sep_len:]

        status_code = 200
        status_msg = "OK"
        out_headers: list[tuple[str, str]] = []
        has_clen = False
        for line in hdr_bytes.decode("latin-1").splitlines():
            if ":" not in line:
                continue
            k, v = line.split(":", 1)
            k = k.strip()
            v = v.strip()
            if k.lower() == "status":
                parts = v.split(" ", 1)
                status_code = int(parts[0])
                status_msg = parts[1] if len(parts) > 1 else "OK"
            else:
                if k.lower() == "content-length":
                    has_clen = True
                out_headers.append((k, v))

        self.send_response(status_code, status_msg)
        for k, v in out_headers:
            self.send_header(k, v)
        if not has_clen:
            self.send_header("Content-Length", str(len(resp_body)))
        self.send_header("Connection", "close")
        self.end_headers()
        if resp_body:
            self.wfile.write(resp_body)

    def do_GET(self) -> None:
        self._handle_cgi()

    def do_POST(self) -> None:
        self._handle_cgi()


def start_https_server() -> tuple[http.server.ThreadingHTTPServer, threading.Thread]:
    class ReusableThreadingHTTPServer(http.server.ThreadingHTTPServer):
        allow_reuse_address = True
        daemon_threads = True

    httpd = ReusableThreadingHTTPServer(("127.0.0.1", 8447), GitCGIHandler)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.minimum_version = ssl.TLSVersion.TLSv1_3
    ctx.load_cert_chain("/etc/ssl/certs/server.crt", "/etc/ssl/private/server.key")
    httpd.socket = ctx.wrap_socket(httpd.socket, server_side=True)

    t = threading.Thread(target=httpd.serve_forever, daemon=True)
    t.start()

    # Wait for TLS 1.3 listener readiness
    cli_ctx = ssl.create_default_context(cafile="/etc/ssl/certs/ca-certificates.crt")
    for _ in range(50):
        try:
            with socket.create_connection(("127.0.0.1", 8447), timeout=1.0) as s:
                with cli_ctx.wrap_socket(s, server_hostname="127.0.0.1") as ss:
                    assert ss.version() == "TLSv1.3", f"unexpected TLS version {ss.version()}"
                    break
        except OSError:
            time.sleep(0.05)
    else:
        raise RuntimeError("HTTPS server did not become ready on 127.0.0.1:8447")

    return httpd, t


def main() -> int:
    ver = run_git(["--version"]).stdout.strip()
    print(f"[git_test] version={ver} uid={os.getuid()} gid={os.getgid()}", flush=True)

    # Part A: Local & multi-threaded git
    repo1 = Path("/tmp/repo1")
    run_git(["init", "--initial-branch=main", str(repo1)])
    run_git(["config", "--global", "user.name", "Lexell Git"])
    run_git(["config", "--global", "user.email", "git@lexell.local"])
    run_git(["config", "--global", "safe.directory", "*"])
    run_git(["config", "user.name", "Lexell Git"], cwd=repo1)
    run_git(["config", "user.email", "git@lexell.local"], cwd=repo1)

    # Pre-commit hook using /bin/sh
    hook_path = repo1 / ".git" / "hooks" / "pre-commit"
    hook_path.parent.mkdir(parents=True, exist_ok=True)
    hook_path.write_text("#!/bin/sh\necho pre-commit-ok > /tmp/hook_stamp.txt\nexit 0\n")
    os.chmod(hook_path, 0o755)

    # Multi-file commit (>= 128 KiB random binary + text + symlink via /bin/sh ln -s)
    (repo1 / "README.md").write_text("# LexKernel Git Repo\nline1\nline2\n")
    (repo1 / "src").mkdir()
    (repo1 / "src" / "hello.txt").write_text("hello from lexell\n")
    (repo1 / "data").mkdir()
    blob_bytes = os.urandom(140 * 1024)
    blob_sha256 = hashlib.sha256(blob_bytes).hexdigest()
    (repo1 / "data" / "blob.bin").write_bytes(blob_bytes)
    run_sh("ln -s README.md link_readme", cwd=repo1)
    assert (repo1 / "link_readme").is_symlink() and os.readlink(repo1 / "link_readme") == "README.md"

    run_git(["add", "-A"], cwd=repo1)
    run_git(["commit", "-m", "initial multi-file commit"], cwd=repo1)

    stamp = Path("/tmp/hook_stamp.txt")
    assert stamp.exists() and stamp.read_text().strip() == "pre-commit-ok", "pre-commit hook did not run"
    print("[git_test] partA_hook_symlink_140k=ok", flush=True)

    # Branch + merge --no-ff
    run_git(["checkout", "-b", "feat"], cwd=repo1)
    (repo1 / "feat.txt").write_text("feature branch work\n")
    run_git(["add", "feat.txt"], cwd=repo1)
    run_git(["commit", "-m", "feat commit"], cwd=repo1)

    run_git(["checkout", "main"], cwd=repo1)
    (repo1 / "main_only.txt").write_text("main branch work\n")
    run_git(["add", "main_only.txt"], cwd=repo1)
    run_git(["commit", "-m", "main commit"], cwd=repo1)
    run_git(["merge", "--no-ff", "feat", "-m", "merge feat into main"], cwd=repo1)

    # Stash push + pop
    (repo1 / "README.md").write_text("# LexKernel Git Repo\nline1\nline2\nstashed-line\n")
    run_git(["stash", "push", "-m", "wip-stash"], cwd=repo1)
    assert run_git(["status", "--porcelain"], cwd=repo1).stdout.strip() == ""
    run_git(["stash", "pop"], cwd=repo1)
    assert "stashed-line" in (repo1 / "README.md").read_text()
    run_git(["add", "README.md"], cwd=repo1)
    run_git(["commit", "-m", "commit after stash pop"], cwd=repo1)

    # Rebase branch onto main
    run_git(["checkout", "-b", "rebase_br", "HEAD~1"], cwd=repo1)
    (repo1 / "rebase_note.txt").write_text("rebased note\n")
    run_git(["add", "rebase_note.txt"], cwd=repo1)
    run_git(["commit", "-m", "rebase branch commit"], cwd=repo1)
    run_git(["rebase", "main"], cwd=repo1)
    assert "stashed-line" in (repo1 / "README.md").read_text()
    assert (repo1 / "rebase_note.txt").exists()
    run_git(["checkout", "main"], cwd=repo1)
    run_git(["merge", "--ff-only", "rebase_br"], cwd=repo1)
    run_git(["branch", "-d", "rebase_br"], cwd=repo1)
    print("[git_test] partA_branch_merge_stash_rebase=ok", flush=True)

    # Multi-threaded repack + gc + fsck
    run_git(["-c", "pack.threads=4", "repack", "-a", "-d", "-q"], cwd=repo1)
    run_git(["gc", "-q"], cwd=repo1)
    run_git(["fsck", "--full", "--strict"], cwd=repo1)
    packs = list((repo1 / ".git" / "objects" / "pack").glob("*.pack"))
    assert len(packs) >= 1, "expected at least 1 packfile after repack/gc"

    # Bundle + file:// clone
    run_git(["bundle", "create", "/tmp/repo.bundle", "--all"], cwd=repo1)
    run_git(["clone", "/tmp/repo.bundle", "/tmp/repo_bundle"])
    run_git(["clone", "file:///tmp/repo1", "/tmp/repo_file"])

    head_repo1 = run_git(["rev-parse", "HEAD"], cwd=repo1).stdout.strip()
    head_bundle = run_git(["rev-parse", "HEAD"], cwd=Path("/tmp/repo_bundle")).stdout.strip()
    head_file = run_git(["rev-parse", "HEAD"], cwd=Path("/tmp/repo_file")).stdout.strip()
    assert head_repo1 == head_bundle == head_file, f"HEAD mismatch: {head_repo1} {head_bundle} {head_file}"

    st_out = run_git(["status", "-s"], cwd=Path("/tmp/repo_file")).stdout.strip()
    assert st_out == "", f"unexpected dirty status: {st_out!r}"
    log_lines = run_git(["log", "--oneline"], cwd=Path("/tmp/repo_file")).stdout.strip().splitlines()
    diff_out = run_git(["diff", "HEAD~1"], cwd=Path("/tmp/repo_file")).stdout
    assert "rebase_note.txt" in diff_out
    local_commits = len(log_lines)
    print(f"[git_test] partA_repack_gc_fsck_bundle_clone=ok commits={local_commits} packs={len(packs)}", flush=True)

    # Part B: Smart HTTPS TLS 1.3 via git-remote-https + git-http-backend
    srv_repos = Path("/tmp/srv_repos")
    srv_repos.mkdir(parents=True, exist_ok=True)
    bare_repo = srv_repos / "app.git"
    run_git(["clone", "--bare", str(repo1), str(bare_repo)])
    run_git(["--git-dir=" + str(bare_repo), "config", "http.receivepack", "true"])
    run_git(["--git-dir=" + str(bare_repo), "config", "http.uploadpack", "true"])

    httpd, srv_thread = start_https_server()
    try:
        c1 = Path("/tmp/https_c1")
        run_git(["clone", "https://127.0.0.1:8447/app.git", str(c1)])
        assert run_git(["rev-parse", "HEAD"], cwd=c1).stdout.strip() == head_repo1
        assert hashlib.sha256((c1 / "data" / "blob.bin").read_bytes()).hexdigest() == blob_sha256

        (c1 / "https_added.txt").write_text("pushed over TLS 1.3!\n")
        run_git(["add", "https_added.txt"], cwd=c1)
        run_git(["commit", "-m", "https push commit"], cwd=c1)
        pushed_head = run_git(["rev-parse", "HEAD"], cwd=c1).stdout.strip()
        run_git(["push", "origin", "main"], cwd=c1)

        c2 = Path("/tmp/https_c2")
        run_git(["clone", "https://127.0.0.1:8447/app.git", str(c2)])
        run_git(["fetch", "origin"], cwd=c2)
        c2_head = run_git(["rev-parse", "HEAD"], cwd=c2).stdout.strip()
        assert c2_head == pushed_head, f"pushed HEAD mismatch: {c2_head} != {pushed_head}"
        assert (c2 / "https_added.txt").read_text() == "pushed over TLS 1.3!\n"
        assert hashlib.sha256((c2 / "data" / "blob.bin").read_bytes()).hexdigest() == blob_sha256
    finally:
        httpd.shutdown()
        httpd.server_close()
        srv_thread.join(timeout=5)

    print(
        f"[git_test] GIT_GATE_PASS local_commits={local_commits} packs={len(packs)} https_push=ok",
        flush=True,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
"""


def find_busybox_bin(work_dir: Path) -> Path:
    ref_bb = Path("/home/chris/Work/ref/busybox-dl/busybox/busybox")
    if ref_bb.exists():
        return ref_bb
    which_bb = shutil.which("busybox")
    if which_bb:
        return Path(which_bb)
    bb_out = work_dir / "lexell_busybox"
    e2e._compile_cached_lxl_bin(
        e2e.REPO_ROOT / "lexell" / "busybox" / "busybox.lxl",
        "lexell_busybox",
        bb_out,
        [e2e.REPO_ROOT / "lexell" / "busybox" / "busybox.lxl", e2e.LXLC],
    )
    return bb_out


def prepare_git_rootfs(svc_git_root: Path, tls_bundle: lang.TlsBundle, bb_bin: Path) -> tuple[dict[str, Path], Path]:
    git_bin = Path("/usr/bin/git")
    git_remote_http = Path("/usr/lib/git-core/git-remote-http")
    git_http_backend = Path("/usr/lib/git-core/git-http-backend")
    python_bin = Path("/usr/bin/python3")
    for p in (git_bin, git_remote_http, git_http_backend, python_bin, bb_bin):
        if not p.exists():
            raise RuntimeError(f"Missing required host binary: {p}")

    python_real = python_bin.resolve()
    py_ver = f"{sys.version_info.major}.{sys.version_info.minor}"
    py_stdlib = Path(f"/usr/lib/python{py_ver}")
    dynload_dir = py_stdlib / "lib-dynload"
    py_ext_sos = sorted(
        so for so in dynload_dir.glob("*.so")
        if "_tkinter" not in so.name and not so.name.startswith("xx")
    )

    stdlib_ignore = shutil.ignore_patterns(
        "site-packages",
        f"config-{py_ver}-*",
        "idlelib",
        "tkinter",
        "turtledemo",
        "ensurepip",
        "pydoc_data",
        "test",
        "unittest",
        "__phello__",
        "_tkinter*",
    )

    host_libs, ld_linux_real, _ = lang.build_wave2_rootfs(
        svc_git_root,
        app_bins={
            "usr/bin/git": git_bin,
            "usr/lib/git-core/git-remote-http": git_remote_http,
            "usr/lib/git-core/git-http-backend": git_http_backend,
            "usr/bin/python3": python_real,
            "bin/busybox": bb_bin,
        },
        tls_bundle=tls_bundle,
        extra_files={
            "app/git_driver.py": (GIT_DRIVER_PY.encode("utf-8"), 0o755),
        },
        extra_dirs=("mnt/data", "usr/lib/git-core", f"usr/lib/python{py_ver}/site-packages"),
        extra_ldd_bins=py_ext_sos,
        extra_trees={f"usr/lib/python{py_ver}": py_stdlib},
        extra_tree_ignores={f"usr/lib/python{py_ver}": stdlib_ignore},
        cas_dir=None,
        entry="/usr/bin/git",
    )

    # Populate usr/lib/git-core symlinks pointing to ../../bin/git plus git-remote-https -> git-remote-http
    git_core_dst = svc_git_root / "usr" / "lib" / "git-core"
    host_git_core = Path("/usr/lib/git-core")
    symlink_count = 0
    for entry in sorted(host_git_core.iterdir()):
        if not entry.is_symlink():
            continue
        target = os.readlink(entry)
        if target == "../../bin/git" and (entry.name == "git" or entry.name.startswith("git-")):
            dst_link = git_core_dst / entry.name
            if not dst_link.exists() and not dst_link.is_symlink():
                os.symlink("../../bin/git", dst_link)
                symlink_count += 1
    https_link = git_core_dst / "git-remote-https"
    if not https_link.exists() and not https_link.is_symlink():
        os.symlink("git-remote-http", https_link)
        symlink_count += 1

    # Populate /bin BusyBox applet symlinks
    bb_applets = (
        "sh", "ash", "cat", "echo", "env", "rm", "mkdir", "ls", "chmod",
        "tr", "sed", "grep", "diff", "wc", "ln", "cp", "mv", "touch",
        "head", "tail", "sort", "uniq", "pwd", "true", "false", "test", "[",
        "uname", "basename", "dirname", "sleep", "kill", "ps", "which",
    )
    bin_dir = svc_git_root / "bin"
    for applet in bb_applets:
        ap = bin_dir / applet
        if not ap.exists() and not ap.is_symlink():
            os.symlink("busybox", ap)

    print(
        f"  [Git Gate] Rootfs populated: {len(host_libs)} shared libs, {len(py_ext_sos)} Python exts, "
        f"{symlink_count} git-core symlinks, {len(bb_applets)} busybox applets"
    )
    return host_libs, ld_linux_real


def run_git_gate(tmpdir: Path, kbuild: Path) -> None:
    print("[Git Gate] Booting unmodified host git + git-remote-https (TLS 1.3) + git-http-backend on LexKernel...")
    gdir = tmpdir / "git_gate"
    iso_root = gdir / "iso_root"
    boot_dir = iso_root / "boot"
    ext4_root = gdir / "ext4_root"
    svc_git_root = ext4_root / "svc_git"
    tls_dir = gdir / "tls"
    boot_dir.mkdir(parents=True, exist_ok=True)
    ext4_root.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    bb_bin = find_busybox_bin(gdir / "bb_build")
    tls_bundle = lang.generate_tls13_bundle(tls_dir, common_name="localhost")
    _, ld_linux_real = prepare_git_rootfs(svc_git_root, tls_bundle, bb_bin)

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
        e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", ld_linux_real.read_bytes(), 0o755)
        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")

    launcher_c = gdir / "init_git_launcher.c"
    launcher_c.write_text(INIT_GIT_LAUNCHER_C)
    launcher_elf = boot_dir / "init_git_launcher.elf"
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
        "    module_path: boot():/boot/init_git_launcher.elf\n"
        "    module_cmdline: init_git_launcher\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext4_img = gdir / "ext4_256m.img"
    lang.build_ext4_image_from_dir(ext4_root, ext4_img, size_mb=256, label="gitgate")

    iso_path = gdir / "kernel.iso"
    e2e.build_limine_iso(iso_root, iso_path)

    cmd = [
        e2e.QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "8",
        "-m", "2048M",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-drive", f"file={ext4_img},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
        "-cdrom", str(iso_path),
    ]
    t0 = time.monotonic()
    try:
        res = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=120)
    except subprocess.TimeoutExpired as exc:
        out_s = (exc.stdout.decode("utf-8", errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")).replace("\r", "")
        err_s = (exc.stderr.decode("utf-8", errors="replace") if isinstance(exc.stderr, bytes) else (exc.stderr or "")).replace("\r", "")
        raise RuntimeError(f"Git Gate QEMU timed out after 120s:\n{out_s}\n[qemu stderr]\n{err_s}") from exc
    elapsed = time.monotonic() - t0
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")

    if res.returncode != 33:
        raise RuntimeError(f"Git Gate QEMU exited with {res.returncode} (expected 33)\n{log}")

    for marker in (
        "[core 0] LexellKernel booting (shared-nothing, 8 x 16 KiB stacks, 0 kworkers)",
        "[git_test] GIT_GATE_PASS",
        "[init_git @ core 0] ALL GIT CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing Git Gate marker {marker!r}:\n{log}")

    pass_m = re.search(
        r"\[git_test\]\s+GIT_GATE_PASS\s+local_commits=(\d+)\s+packs=(\d+)\s+https_push=ok",
        log,
    )
    if not pass_m:
        raise RuntimeError(f"Missing or malformed GIT_GATE_PASS line:\n{log}")
    local_commits, packs = int(pass_m.group(1)), int(pass_m.group(2))

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Git Gate log:\n{log}")
    live_pages = int(tel_m.group(5))
    if live_pages > 64:
        raise RuntimeError(f"Git Gate leaked physical frames! live_pages={live_pages}\n{log}")

    fsck_out = lang.run_e2fsck(ext4_img, "Git Gate")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(f"  [Git Gate e2fsck -fn] {fsck_out}")
    print(
        f"  PASS Git Gate (Unmodified git + git-remote-https TLS 1.3 + git-http-backend): "
        f"commits={local_commits}, packs={packs}, live_pages={live_pages}, e2fsck=0, elapsed={elapsed:.2f}s"
    )


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-git-test-") as td:
        tmpdir = Path(td)
        kbuild = lang.build_kernel_and_lexfsd(tmpdir)
        run_git_gate(tmpdir, kbuild)
    return 0


if __name__ == "__main__":
    sys.exit(main())
