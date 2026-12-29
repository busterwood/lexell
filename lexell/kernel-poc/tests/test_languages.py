#!/usr/bin/env python3
"""Live KVM Wave-2 Language & Ecosystem verification suite for LexellKernel (Gates 64-67)."""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import hashlib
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
TOOLS_DIR = KERNEL_POC / "tools"
LANG_APPS_DIR = TESTS_DIR / "lang_apps"

sys.path.insert(0, str(TESTS_DIR))
sys.path.insert(0, str(TOOLS_DIR))

import test_kvm_e2e as e2e  # noqa: E402
import lexpack  # noqa: E402

HOST_CA_BUNDLE = Path("/etc/ssl/certs/ca-certificates.crt")


@dataclass(frozen=True)
class TlsBundle:
    ca_cert_pem: bytes
    ca_key_pem: bytes
    server_cert_pem: bytes
    server_key_pem: bytes
    ca_bundle_pem: bytes


def generate_tls13_bundle(out_dir: Path, common_name: str = "localhost") -> TlsBundle:
    """Generate an ephemeral local CA + loopback TLS 1.3 cert/key and combined CA bundle."""
    out_dir.mkdir(parents=True, exist_ok=True)
    if not HOST_CA_BUNDLE.exists():
        raise RuntimeError(f"Missing host Mozilla CA bundle: {HOST_CA_BUNDLE}")

    ca_key = out_dir / "ca.key"
    ca_crt = out_dir / "ca.crt"
    srv_key = out_dir / "server.key"
    srv_csr = out_dir / "server.csr"
    srv_crt = out_dir / "server.crt"
    ca_ext = out_dir / "ca.ext"
    srv_ext = out_dir / "srv.ext"

    ca_ext.write_text(
        "[req]\n"
        "distinguished_name = dn\n"
        "x509_extensions = v3_ca\n"
        "prompt = no\n"
        "[dn]\n"
        "CN = Lexell Wave2 Ephemeral Root CA\n"
        "[v3_ca]\n"
        "basicConstraints = critical,CA:TRUE\n"
        "keyUsage = critical,keyCertSign,cRLSign\n"
        "subjectKeyIdentifier = hash\n"
    )
    srv_ext.write_text(
        "[v3_req]\n"
        "basicConstraints = CA:FALSE\n"
        "keyUsage = critical,digitalSignature,keyEncipherment\n"
        "extendedKeyUsage = serverAuth\n"
        "subjectKeyIdentifier = hash\n"
        "authorityKeyIdentifier = keyid,issuer\n"
        f"subjectAltName = DNS:{common_name},IP:127.0.0.1\n"
    )

    e2e.run_checked(["openssl", "genrsa", "-out", str(ca_key), "2048"])
    e2e.run_checked([
        "openssl", "req", "-x509", "-new", "-nodes",
        "-key", str(ca_key), "-sha256", "-days", "365",
        "-config", str(ca_ext),
        "-out", str(ca_crt),
    ])

    e2e.run_checked(["openssl", "genrsa", "-out", str(srv_key), "2048"])
    e2e.run_checked([
        "openssl", "req", "-new",
        "-key", str(srv_key),
        "-subj", f"/CN={common_name}",
        "-out", str(srv_csr),
    ])
    e2e.run_checked([
        "openssl", "x509", "-req",
        "-in", str(srv_csr),
        "-CA", str(ca_crt), "-CAkey", str(ca_key), "-CAcreateserial",
        "-out", str(srv_crt), "-days", "365", "-sha256",
        "-extfile", str(srv_ext), "-extensions", "v3_req",
    ])

    ca_cert_pem = ca_crt.read_bytes()
    host_bundle = HOST_CA_BUNDLE.read_bytes()
    sep = b"" if host_bundle.endswith(b"\n") else b"\n"
    ca_bundle_pem = host_bundle + sep + ca_cert_pem

    combined_path = out_dir / "ca-certificates.crt"
    combined_path.write_bytes(ca_bundle_pem)
    e2e.run_checked(["openssl", "verify", "-CAfile", str(combined_path), str(srv_crt)])

    return TlsBundle(
        ca_cert_pem=ca_cert_pem,
        ca_key_pem=ca_key.read_bytes(),
        server_cert_pem=srv_crt.read_bytes(),
        server_key_pem=srv_key.read_bytes(),
        ca_bundle_pem=ca_bundle_pem,
    )


def build_wave2_rootfs(
    rootfs_dir: Path,
    app_bins: dict[str, Path],
    tls_bundle: TlsBundle | None = None,
    extra_files: dict[str, tuple[bytes, int]] | None = None,
    extra_dirs: tuple[str, ...] = ("mnt/data",),
    extra_ldd_bins: list[Path] | None = None,
    extra_trees: dict[str, Path] | None = None,
    extra_tree_ignores: dict[str, object] | None = None,
    cas_dir: Path | None = None,
    entry: str | None = None,
) -> tuple[dict[str, Path], Path, dict | None]:
    """Populate a Wave-2 ServiceCtx container rootfs with dynamic glibc ELF + ldd deps + TLS certs."""
    if rootfs_dir.exists():
        shutil.rmtree(rootfs_dir)
    for d in ("bin", "usr/bin", "usr/lib", "etc/ssl/certs", "etc/ssl/private", "tmp", "proc", "dev", *extra_dirs):
        (rootfs_dir / d).mkdir(parents=True, exist_ok=True)
    os.chmod(rootfs_dir / "tmp", 0o1777)

    bins_list = list(app_bins.values()) + list(extra_ldd_bins or [])
    host_libs = e2e.collect_host_ldd_libs(bins_list)

    for rel_dst, src_path in app_bins.items():
        dst = rootfs_dir / rel_dst.lstrip("/")
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src_path, dst)
        os.chmod(dst, 0o755)

    ld_linux_real: Path | None = None
    for arcname, real_path in sorted(host_libs.items()):
        if arcname.startswith("tmp/"):
            continue
        if arcname.endswith("ld-linux-x86-64.so.2"):
            ld_linux_real = real_path
            dst = rootfs_dir / "usr" / "lib" / "ld-linux-x86-64.so.2"
        else:
            dst = rootfs_dir / arcname
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(real_path, dst)
        os.chmod(dst, 0o755)

    if ld_linux_real is None:
        raise RuntimeError(f"ld-linux-x86-64.so.2 missing from ldd deps of {bins_list}: {sorted(host_libs.keys())}")

    # Ensure /lib and /lib64 resolve inside chroot
    os.symlink("usr/lib", rootfs_dir / "lib")
    os.symlink("usr/lib", rootfs_dir / "lib64")

    (rootfs_dir / "etc" / "passwd").write_text("root:x:0:0:root:/root:/bin/sh\napp:x:1000:1000:app:/tmp:/bin/sh\n")
    (rootfs_dir / "etc" / "group").write_text("root:x:0:\napp:x:1000:\n")
    (rootfs_dir / "etc" / "hosts").write_text("127.0.0.1 localhost\n::1 localhost\n")
    (rootfs_dir / "etc" / "resolv.conf").write_text("nameserver 127.0.0.1\n")
    (rootfs_dir / "etc" / "nsswitch.conf").write_text("hosts: files dns\n")
    for cfg in ("passwd", "group", "hosts", "resolv.conf", "nsswitch.conf"):
        os.chmod(rootfs_dir / "etc" / cfg, 0o644)

    if tls_bundle is not None:
        ca_p = rootfs_dir / "etc" / "ssl" / "certs" / "ca-certificates.crt"
        crt_p = rootfs_dir / "etc" / "ssl" / "certs" / "server.crt"
        key_p = rootfs_dir / "etc" / "ssl" / "private" / "server.key"
        ca_p.write_bytes(tls_bundle.ca_bundle_pem)
        crt_p.write_bytes(tls_bundle.server_cert_pem)
        key_p.write_bytes(tls_bundle.server_key_pem)
        os.chmod(ca_p, 0o644)
        os.chmod(crt_p, 0o644)
        os.chmod(key_p, 0o600)

    if extra_trees:
        for rel_path, src_dir in extra_trees.items():
            dst_dir = rootfs_dir / rel_path.lstrip("/")
            dst_dir.parent.mkdir(parents=True, exist_ok=True)
            ign = extra_tree_ignores.get(rel_path) if extra_tree_ignores else None
            shutil.copytree(src_dir, dst_dir, symlinks=True, ignore=ign, dirs_exist_ok=True)

    if extra_files:
        for rel_path, (data, mode) in extra_files.items():
            ep = rootfs_dir / rel_path.lstrip("/")
            ep.parent.mkdir(parents=True, exist_ok=True)
            ep.write_bytes(data)
            os.chmod(ep, mode)

    pack_info = None
    if cas_dir is not None:
        eff_entry = entry or ("/" + next(iter(app_bins.keys())).lstrip("/"))
        pack_info = lexpack.pack_path(rootfs_dir, cas_dir, entry=eff_entry)

    return host_libs, ld_linux_real, pack_info


def build_ext4_image_from_dir(ext4_root: Path, ext4_img: Path, size_mb: int = 256, label: str = "wave2") -> None:
    with open(ext4_img, "wb") as f:
        f.truncate(size_mb * 1024 * 1024)
    e2e.run_checked([
        "mke2fs", "-q", "-t", "ext4", "-b", "4096", "-N", "32768",
        "-F", "-L", label, "-d", str(ext4_root), str(ext4_img),
    ])


def run_e2fsck(ext4_img: Path, label: str) -> str:
    fsck_res = subprocess.run(["e2fsck", "-fn", str(ext4_img)], capture_output=True, text=True, check=False)
    if fsck_res.returncode != 0:
        raise RuntimeError(f"{label} e2fsck -fn failed (rc={fsck_res.returncode}):\n{fsck_res.stdout}\n{fsck_res.stderr}")
    return fsck_res.stdout.strip().replace("\n", " | ")


def build_kernel_and_lexfsd(tmpdir: Path) -> Path:
    kbuild = tmpdir / "kernel_build"
    res = e2e.run_checked(
        [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
        env={"BUILD_DIR": str(kbuild)},
    )
    for line in res.stdout.splitlines():
        if line.startswith("VERIFIED:") or line.startswith("PASS:"):
            print(f"  {line}")
    kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"
    e2e.assert_no_locks_or_mem_xchg(kernel_elf, disasm_text=(kbuild / "kernel.disasm.txt").read_text(), label="kernel.elf")
    e2e.verify_kernel_elf_invariants(kernel_elf, kbuild / "kernel.disasm.txt", "Wave-2 kernel.elf")
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(KERNEL_POC / "userspace" / "lexfsd.c"),
        "-o", str(kbuild / "iso_root" / "boot" / "lexfsd.elf"),
    ])
    return kbuild


def compile_rust_tokio_srv() -> Path:
    project_dir = LANG_APPS_DIR / "rust_tokio_srv"
    target_dir = Path("/tmp/rust_tokio_srv_target")
    t0 = time.monotonic()
    e2e.run_checked(
        ["cargo", "build", "--release"],
        cwd=project_dir,
        env={"CARGO_TARGET_DIR": str(target_dir)},
    )
    bin_path = target_dir / "release" / "rust_tokio_srv"
    if not bin_path.exists():
        raise RuntimeError(f"Expected Rust binary missing: {bin_path}")
    print(f"  [Gate 64] Built unmodified Rust binary ({bin_path.stat().st_size} B) in {time.monotonic() - t0:.2f}s")
    return bin_path


GATE64_LAUNCHER_C = r"""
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
#include <sys/socket.h>
#include <sys/un.h>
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

static char *const LEXDB_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/lib:/usr/lib",
    "LXL_URING=0",
    "LXL_LEXRING=1",
    "LXL_HELPERS=0",
    "LEXDB_CACHE_MB=16",
    "LEXDB_SEG_KB=512",
    "LEXDB_CKPT_KB=256",
    "LEXDB_AUTOANALYZE=off",
    "LEXDB_MV_FOLD=off",
    NULL
};

static char *const RUST_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/usr/lib:/lib",
    "TOKIO_WORKERS=6",
    "SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt",
    NULL
};

/* `service`: give it a service context first, with which an exec moves to another core. */
static int run_unix_cores(int service) {
    pid_t p = fork();
    if (p == 0) {
        if (service) {
            struct lexell_svc_ctx_ext x;
            memset(&x, 0, sizeof(x));
            x.service_id = 6402;
            x.service_gen = 1;
            x.max_tasks = 64;
            x.team_id = 1;
            if (syscall(SYS_LEXELL_SET_SERVICE_CTX, SVC_CTX_EXT_MAGIC, &x, sizeof(x), 0, 0) != 0) _exit(125);
        }
        char *const argv[] = { "/bin/unix_cores", NULL };
        execve("/bin/unix_cores", argv, NULL);
        _exit(127);
    }
    int st = 0;
    if (p < 0 || waitpid(p, &st, 0) != p || st) {
        fprintf(stderr, "[gate64] unix_cores failed: 0x%x\n", st);
        return 1;
    }
    return 0;
}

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
    ext.mem_limit_pages = 65536; /* 256 MiB */
    ext.uid = uid;
    ext.gid = uid;
    ext.max_tasks = 96;
    ext.isolation_flags = SVC_ISO_PROC | SVC_ISO_SIGNAL | SVC_ISO_NET;
    ext.team_id = team_id;
    if (syscall(SYS_LEXELL_SET_SERVICE_CTX, SVC_CTX_EXT_MAGIC, &ext, sizeof(ext), 0, 0) != 0) {
        fprintf(stderr, "[gate64] SYS_LEXELL_SET_SERVICE_CTX(svc=%u) failed errno=%d\n", service_id, errno);
        return -1;
    }
    if (chroot(root_dir) != 0) {
        fprintf(stderr, "[gate64] chroot(%s) failed errno=%d\n", root_dir, errno);
        return -1;
    }
    if (chdir("/") != 0) {
        fprintf(stderr, "[gate64] chdir(/) failed errno=%d\n", errno);
        return -1;
    }
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    struct stat st;
    int mounted = 0;
    for (int i = 0; i < 400; i++) {
        if (stat("/mnt/lost+found", &st) == 0 && stat("/mnt/svc_rust/bin/rust_tokio_srv", &st) == 0) {
            mounted = 1;
            break;
        }
        usleep(10000);
    }
    if (!mounted) {
        fprintf(stderr, "[gate64] timeout waiting for /mnt/svc_rust/bin/rust_tokio_srv\n");
        return 1;
    }

    long live_before = -1;
    (void)read_live_pages(&live_before);

    /* Unix sockets by path from every core (userspace/unix_cores.c): first as a service
     * whose exec moves it to another core, since no process of core 0 has bound one yet;
     * then on core 0, which keeps a program once it has one of its own. */
    if (run_unix_cores(1)) return 10;
    int pin = socket(AF_UNIX, SOCK_STREAM, 0);
    struct sockaddr_un pin_at = { .sun_family = AF_UNIX, .sun_path = "/tmp/core0.sock" };
    if (pin < 0 || bind(pin, (struct sockaddr *)&pin_at, sizeof(pin_at))) {
        fprintf(stderr, "[gate64] bind on core 0 failed errno=%d\n", errno);
        return 10;
    }
    if (run_unix_cores(0)) return 10;
    close(pin);
    unlink("/tmp/core0.sock");

    if (mkdir("/mnt/db", 0755) != 0 && errno != EEXIST) {
        fprintf(stderr, "[gate64] mkdir /mnt/db failed errno=%d\n", errno);
        return 2;
    }

    printf("[gate64 @ core 0] launching /bin/lexdb /mnt/db 127.0.0.1:5432\n");
    pid_t db_pid = fork();
    if (db_pid < 0) return 3;
    if (db_pid == 0) {
        struct lexell_svc_ctx_ext db_ext;
        memset(&db_ext, 0, sizeof(db_ext));
        db_ext.service_id = 6401;
        db_ext.service_gen = 1;
        db_ext.logical_port = 5432;    /* the one port it may listen on (SVC_ISO_NET) */
        db_ext.max_tasks = 64;
        db_ext.isolation_flags = SVC_ISO_NET;
        db_ext.team_id = 1;
        if (syscall(SYS_LEXELL_SET_SERVICE_CTX, SVC_CTX_EXT_MAGIC, &db_ext, sizeof(db_ext), 0, 0) != 0) {
            fprintf(stderr, "[gate64] SYS_LEXELL_SET_SERVICE_CTX(lexdb) failed errno=%d\n", errno);
            _exit(125);
        }
        char *const argv[] = { "/bin/lexdb", "/mnt/db", "127.0.0.1:5432", NULL };
        execve("/bin/lexdb", argv, LEXDB_ENVP);
        fprintf(stderr, "[gate64] execve /bin/lexdb failed errno=%d\n", errno);
        _exit(127);
    }

    usleep(200000);

    printf("[gate64 @ core 0] launching ServiceCtx(6401, uid=1000, chroot=/mnt/svc_rust) /bin/rust_tokio_srv\n");
    pid_t srv_pid = fork();
    if (srv_pid < 0) return 4;
    if (srv_pid == 0) {
        if (apply_svc_ctx(6401, 1000, 1, 8080, 8443, "/mnt/svc_rust") != 0) _exit(125);
        char *const argv[] = { "/bin/rust_tokio_srv", NULL };
        execve("/bin/rust_tokio_srv", argv, RUST_ENVP);
        fprintf(stderr, "[gate64] execve /bin/rust_tokio_srv failed errno=%d\n", errno);
        _exit(127);
    }

    printf("[gate64 @ core 0] launching ServiceCtx(6401, uid=1001, chroot=/mnt/svc_rust) /bin/rust_tokio_srv --client\n");
    pid_t cli_pid = fork();
    if (cli_pid < 0) return 5;
    if (cli_pid == 0) {
        if (apply_svc_ctx(6401, 1001, 1, 0, 0, "/mnt/svc_rust") != 0) _exit(125);
        char *const argv[] = { "/bin/rust_tokio_srv", "--client", NULL };
        execve("/bin/rust_tokio_srv", argv, RUST_ENVP);
        fprintf(stderr, "[gate64] execve /bin/rust_tokio_srv --client failed errno=%d\n", errno);
        _exit(127);
    }

    int wst_cli = 0;
    if (waitpid(cli_pid, &wst_cli, 0) != cli_pid || !WIFEXITED(wst_cli) || WEXITSTATUS(wst_cli) != 0) {
        fprintf(stderr, "[gate64] rust_tokio_srv --client failed: 0x%x\n", wst_cli);
        kill(srv_pid, SIGKILL);
        kill(db_pid, SIGTERM);
        return 6;
    }

    int wst_srv = 0;
    if (waitpid(srv_pid, &wst_srv, 0) != srv_pid || !WIFEXITED(wst_srv) || WEXITSTATUS(wst_srv) != 0) {
        fprintf(stderr, "[gate64] rust_tokio_srv server failed: 0x%x\n", wst_srv);
        kill(db_pid, SIGTERM);
        return 7;
    }

    if (kill(db_pid, SIGTERM) != 0) {
        fprintf(stderr, "[gate64] kill(lexdb, SIGTERM) failed errno=%d\n", errno);
        return 8;
    }
    int wst_db = 0;
    if (waitpid(db_pid, &wst_db, 0) != db_pid || !WIFEXITED(wst_db) || WEXITSTATUS(wst_db) != 0) {
        fprintf(stderr, "[gate64] lexdb exited abnormally: 0x%x\n", wst_db);
        return 9;
    }

    long live_after = -1;
    (void)read_live_pages(&live_after);
    printf("[gate64 @ core 0] live_before=%ld live_after=%ld\n", live_before, live_after);
    printf("[gate64 @ core 0] ALL GATE 64 CHECKS PASSED!\n");
    return 0;
}
"""


def test_gate64_rust_tokio_axum_rustls(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 64] Booting unmodified Rust (tokio rt-multi-thread + axum + rustls TLS 1.3 + parking_lot + ext4 + LexDB)...")
    g64_dir = tmpdir / "gate64_rust_tokio"
    iso_root = g64_dir / "iso_root"
    boot_dir = iso_root / "boot"
    ext4_root = g64_dir / "ext4_root"
    svc_rust_root = ext4_root / "svc_rust"
    tls_dir = g64_dir / "tls"
    cas_dir = g64_dir / "lexcas"
    boot_dir.mkdir(parents=True, exist_ok=True)
    ext4_root.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    rust_bin = compile_rust_tokio_srv()
    lexdb_watch = list((e2e.REPO_ROOT / "lexell" / "cmd").glob("lexdb*.lxl")) + [e2e.LXLC]
    lexdb_bin = e2e._compile_cached_lxl_bin(
        e2e.REPO_ROOT / "lexell" / "cmd" / "lexdb.lxl",
        "lexdb",
        g64_dir / "lexdb",
        lexdb_watch,
    )

    tls_bundle = generate_tls13_bundle(tls_dir, common_name="localhost")
    rust_libs, ld_linux_real, pack_info = build_wave2_rootfs(
        svc_rust_root,
        app_bins={"bin/rust_tokio_srv": rust_bin},
        tls_bundle=tls_bundle,
        cas_dir=cas_dir,
        entry="/bin/rust_tokio_srv",
    )
    print(
        f"  [Gate 64] Wave-2 rootfs + TLS 1.3 CA bundle packaged via lexpack: "
        f"libs={sorted(rust_libs.keys())} manifest={pack_info['manifest_hash'][:12]}... "
        f"files={pack_info['files']} chunks={pack_info['total_chunks']}"
    )

    unix_cores_bin = g64_dir / "unix_cores"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror", "-pthread",
        str(e2e.REPO_ROOT / "lexell" / "kernel-poc" / "userspace" / "unix_cores.c"), "-o", str(unix_cores_bin),
    ])
    lexdb_libs = e2e.collect_host_ldd_libs([lexdb_bin])
    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, "bin/lexdb", lexdb_bin.read_bytes(), 0o755)
        e2e.add_tar_bytes(tf, "bin/unix_cores", unix_cores_bin.read_bytes(), 0o755)
        e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
        e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
        for arcname, real_path in sorted(lexdb_libs.items()):
            if arcname.endswith("ld-linux-x86-64.so.2"):
                continue
            e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)
        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", ld_linux_real.read_bytes(), 0o755)
        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")

    launcher_c = g64_dir / "gate64_launcher.c"
    launcher_c.write_text(GATE64_LAUNCHER_C)
    launcher_elf = boot_dir / "gate64_launcher.elf"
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
        "    module_path: boot():/boot/gate64_launcher.elf\n"
        "    module_cmdline: gate64_launcher\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext4_img = g64_dir / "ext4_128m.img"
    build_ext4_image_from_dir(ext4_root, ext4_img, size_mb=128, label="gate64")

    iso_path = g64_dir / "kernel.iso"
    e2e.build_limine_iso(iso_root, iso_path)

    cmd = [
        e2e.QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "8",
        "-m", "1024M",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-drive", f"file={ext4_img},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
        "-cdrom", str(iso_path),
    ]

    t0 = time.monotonic()
    res = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
    elapsed = time.monotonic() - t0
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")

    if res.returncode != 33:
        raise RuntimeError(f"Gate 64 QEMU exited with {res.returncode} (expected 33)\n{log}")

    for marker in (
        "[core 0] LexellKernel booting (shared-nothing, 8 x 16 KiB stacks, 0 kworkers)",
        "lexdb: listening on 127.0.0.1:5432",
        "[rust_tokio_srv] listening http=127.0.0.1:8080 https=127.0.0.1:8443",
        "[rust_tokio_client] GATE64_RUST_CLIENT_PASS total=500 ok=500 http=250 https_tls13=250",
        "[rust_tokio_srv] clean shutdown",
        "lexdb: stopping",
        "[unix_cores] PASS cpu=0 ",
        "[gate64 @ core 0] ALL GATE 64 CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing Gate 64 marker {marker!r}:\n{log}")

    if not re.search(r"^\[unix_cores\] PASS cpu=[1-9]", log, re.MULTILINE):
        raise RuntimeError(f"Gate 64: unix_cores did not run away from core 0:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 64 log:\n{log}")
    live_pages = int(tel_m.group(5))
    if live_pages > 64:
        raise RuntimeError(f"Gate 64 leaked physical frames! live_pages={live_pages}\n{log}")

    fsck_out = run_e2fsck(ext4_img, "Gate 64")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(f"  [Gate 64 e2fsck -fn] {fsck_out}")
    print(
        f"  PASS Gate 64 (Unmodified Rust tokio+axum+rustls TLS 1.3+parking_lot+ext4+LexDB): "
        f"500/500 reqs, live_pages={live_pages}, e2fsck=0, elapsed={elapsed:.2f}s"
    )


GATE65A_LAUNCHER_C = r"""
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

static char *const RUBY_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/usr/lib:/lib",
    "SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt",
    "RUBY_WORKERS=8",
    "RUBY_CLIENT_CONCURRENCY=10",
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
    ext.mem_limit_pages = 65536; /* 256 MiB */
    ext.uid = uid;
    ext.gid = uid;
    ext.max_tasks = 96;
    ext.isolation_flags = SVC_ISO_PROC | SVC_ISO_SIGNAL | SVC_ISO_NET;
    ext.team_id = team_id;
    if (syscall(SYS_LEXELL_SET_SERVICE_CTX, SVC_CTX_EXT_MAGIC, &ext, sizeof(ext), 0, 0) != 0) {
        fprintf(stderr, "[gate65a] SYS_LEXELL_SET_SERVICE_CTX(svc=%u) failed errno=%d\n", service_id, errno);
        return -1;
    }
    if (chroot(root_dir) != 0) {
        fprintf(stderr, "[gate65a] chroot(%s) failed errno=%d\n", root_dir, errno);
        return -1;
    }
    if (chdir("/") != 0) {
        fprintf(stderr, "[gate65a] chdir(/) failed errno=%d\n", errno);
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
            stat("/mnt/svc_ruby/usr/bin/ruby", &st) == 0 &&
            stat("/mnt/svc_ruby/app/app.rb", &st) == 0) {
            mounted = 1;
            break;
        }
        usleep(10000);
    }
    if (!mounted) {
        fprintf(stderr, "[gate65a] timeout waiting for /mnt/svc_ruby/usr/bin/ruby\n");
        return 1;
    }

    long live_before = -1;
    (void)read_live_pages(&live_before);

    printf("[gate65a @ core 0] launching ServiceCtx(6501, uid=1000, chroot=/mnt/svc_ruby) /usr/bin/ruby --yjit\n");
    pid_t srv_pid = fork();
    if (srv_pid < 0) return 2;
    if (srv_pid == 0) {
        if (apply_svc_ctx(6501, 1000, 1, 8081, 8444, "/mnt/svc_ruby") != 0) _exit(125);
        char *const argv[] = {
            "/usr/bin/ruby", "--yjit", "--yjit-call-threshold=5", "--yjit-stats=quiet", "/app/app.rb", NULL
        };
        execve("/usr/bin/ruby", argv, RUBY_ENVP);
        fprintf(stderr, "[gate65a] execve /usr/bin/ruby server failed errno=%d\n", errno);
        _exit(127);
    }

    printf("[gate65a @ core 0] launching ServiceCtx(6501, uid=1001, chroot=/mnt/svc_ruby) /usr/bin/ruby --yjit --client\n");
    pid_t cli_pid = fork();
    if (cli_pid < 0) return 3;
    if (cli_pid == 0) {
        if (apply_svc_ctx(6501, 1001, 1, 0, 0, "/mnt/svc_ruby") != 0) _exit(125);
        char *const argv[] = {
            "/usr/bin/ruby", "--yjit", "--yjit-call-threshold=5", "--yjit-stats=quiet", "/app/app.rb", "--client", NULL
        };
        execve("/usr/bin/ruby", argv, RUBY_ENVP);
        fprintf(stderr, "[gate65a] execve /usr/bin/ruby --client failed errno=%d\n", errno);
        _exit(127);
    }

    int wst_cli = 0;
    if (waitpid(cli_pid, &wst_cli, 0) != cli_pid || !WIFEXITED(wst_cli) || WEXITSTATUS(wst_cli) != 0) {
        fprintf(stderr, "[gate65a] ruby_yjit_srv --client failed: 0x%x\n", wst_cli);
        kill(srv_pid, SIGKILL);
        return 4;
    }

    int wst_srv = 0;
    if (waitpid(srv_pid, &wst_srv, 0) != srv_pid || !WIFEXITED(wst_srv) || WEXITSTATUS(wst_srv) != 0) {
        fprintf(stderr, "[gate65a] ruby_yjit_srv server failed: 0x%x\n", wst_srv);
        return 5;
    }

    long live_after = -1;
    (void)read_live_pages(&live_after);
    printf("[gate65a @ core 0] live_before=%ld live_after=%ld\n", live_before, live_after);
    printf("[gate65a @ core 0] ALL GATE 65A CHECKS PASSED!\n");
    return 0;
}
"""


def test_gate65a_ruby_yjit_openssl(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 65a] Booting unmodified Ruby 3.4.13 (--yjit) + OpenSSL TLS 1.3 + ext4 flock inside ServiceCtx...")
    g65a_dir = tmpdir / "gate65a_ruby_yjit"
    iso_root = g65a_dir / "iso_root"
    boot_dir = iso_root / "boot"
    ext4_root = g65a_dir / "ext4_root"
    svc_ruby_root = ext4_root / "svc_ruby"
    tls_dir = g65a_dir / "tls"
    cas_dir = g65a_dir / "lexcas"
    boot_dir.mkdir(parents=True, exist_ok=True)
    ext4_root.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    tls_bundle = generate_tls13_bundle(tls_dir, common_name="localhost")
    ruby_libs, ld_linux_real, pack_info, ruby_ext_cnt = prepare_ruby_rootfs(
        svc_ruby_root, tls_bundle=tls_bundle, cas_dir=cas_dir
    )
    print(
        f"  [Gate 65a] Wave-2 rootfs + Ruby 3.4 stdlib ({ruby_ext_cnt} .so exts) + TLS 1.3 CA bundle via lexpack: "
        f"libs={sorted(ruby_libs.keys())} manifest={pack_info['manifest_hash'][:12]}... "
        f"files={pack_info['files']} chunks={pack_info['total_chunks']}"
    )

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
        e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", ld_linux_real.read_bytes(), 0o755)
        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")

    launcher_c = g65a_dir / "gate65a_launcher.c"
    launcher_c.write_text(GATE65A_LAUNCHER_C)
    launcher_elf = boot_dir / "gate65a_launcher.elf"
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
        "    module_path: boot():/boot/gate65a_launcher.elf\n"
        "    module_cmdline: gate65a_launcher\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext4_img = g65a_dir / "ext4_128m.img"
    build_ext4_image_from_dir(ext4_root, ext4_img, size_mb=128, label="gate65a")

    iso_path = g65a_dir / "kernel.iso"
    e2e.build_limine_iso(iso_root, iso_path)

    cmd = [
        e2e.QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "8",
        "-m", "1024M",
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
        res = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
    except subprocess.TimeoutExpired as exc:
        out_s = (exc.stdout.decode("utf-8", errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")).replace("\r", "")
        err_s = (exc.stderr.decode("utf-8", errors="replace") if isinstance(exc.stderr, bytes) else (exc.stderr or "")).replace("\r", "")
        raise RuntimeError(f"Gate 65a QEMU timed out after 60s:\n{out_s}\n[qemu stderr]\n{err_s}") from exc
    elapsed = time.monotonic() - t0
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")

    if res.returncode != 33:
        raise RuntimeError(f"Gate 65a QEMU exited with {res.returncode} (expected 33)\n{log}")

    for marker in (
        "[core 0] LexellKernel booting (shared-nothing, 8 x 16 KiB stacks, 0 kworkers)",
        "[ruby_yjit_srv] listening http=127.0.0.1:8081 https=127.0.0.1:8444 yjit=true",
        "[ruby_yjit_client] GATE65A_RUBY_CLIENT_PASS total=200 ok=200 http=100 https_tls13=100 flock=50 yjit_enabled=true",
        "[ruby_yjit_srv] clean shutdown",
        "[gate65a @ core 0] ALL GATE 65A CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing Gate 65a marker {marker!r}:\n{log}")

    pass_m = re.search(
        r"GATE65A_RUBY_CLIENT_PASS\s+total=200\s+ok=200\s+http=100\s+https_tls13=100\s+flock=50\s+"
        r"yjit_enabled=true\s+compiled_iseq=(\d+)\s+compiled_block=(\d+)\s+inline_code_size=(\d+)\s+"
        r"yjit_insns=(\d+)\s+distinct_tids=(\d+)",
        log,
    )
    if not pass_m:
        raise RuntimeError(f"Missing or malformed YJIT pass stats in Gate 65a log:\n{log}")
    c_iseq, c_blk, c_size, c_insns, d_tids = (int(pass_m.group(i)) for i in range(1, 6))
    if c_iseq <= 0 or c_blk <= 0 or c_size <= 0 or c_insns <= 0 or d_tids < 2:
        raise RuntimeError(
            f"Expected all YJIT stats > 0 and distinct_tids >= 2, got iseq={c_iseq} block={c_blk} inline={c_size} insns={c_insns} tids={d_tids}"
        )

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 65a log:\n{log}")
    live_pages = int(tel_m.group(5))
    if live_pages > 64:
        raise RuntimeError(f"Gate 65a leaked physical frames! live_pages={live_pages}\n{log}")

    fsck_out = run_e2fsck(ext4_img, "Gate 65a")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(f"  [Gate 65a e2fsck -fn] {fsck_out}")
    print(
        f"  PASS Gate 65a (Unmodified Ruby 3.4.13 --yjit + OpenSSL TLS 1.3 + ext4 flock): "
        f"200/200 reqs, compiled_iseq={c_iseq}, compiled_block={c_blk}, inline_code_size={c_size}, "
        f"yjit_insns={c_insns}, live_pages={live_pages}, e2fsck=0, elapsed={elapsed:.2f}s"
    )


def prepare_ruby_rootfs(
    svc_ruby_root: Path,
    tls_bundle: TlsBundle,
    cas_dir: Path | None = None,
) -> tuple[dict[str, Path], Path, dict | None, int]:
    ruby_bin = Path("/usr/bin/ruby")
    if not ruby_bin.exists():
        raise RuntimeError(f"Missing host Ruby binary: {ruby_bin}")
    ruby_stdlib = Path("/usr/lib/ruby/3.4.0")
    if not ruby_stdlib.exists():
        raise RuntimeError(f"Missing host Ruby 3.4 stdlib: {ruby_stdlib}")
    ruby_ext_sos = sorted(ruby_stdlib.glob("x86_64-linux/**/*.so"))
    if not ruby_ext_sos:
        raise RuntimeError(f"No Ruby .so extensions found under {ruby_stdlib}")

    app_rb_src = LANG_APPS_DIR / "ruby_yjit_srv" / "app.rb"
    ruby_libs, ld_linux_real, pack_info = build_wave2_rootfs(
        svc_ruby_root,
        app_bins={"usr/bin/ruby": ruby_bin},
        tls_bundle=tls_bundle,
        extra_files={"app/app.rb": (app_rb_src.read_bytes(), 0o755)},
        extra_dirs=("mnt/data", "usr/lib/ruby/site_ruby/3.4.0", "usr/lib/ruby/vendor_ruby/3.4.0"),
        extra_ldd_bins=ruby_ext_sos,
        extra_trees={"usr/lib/ruby/3.4.0": ruby_stdlib},
        cas_dir=cas_dir,
        entry="/usr/bin/ruby",
    )
    return ruby_libs, ld_linux_real, pack_info, len(ruby_ext_sos)


def prepare_python314_rootfs(
    svc_py_root: Path,
    tls_bundle: TlsBundle,
    cas_dir: Path | None = None,
) -> tuple[dict[str, Path], Path, dict | None, int]:
    python_bin = Path("/usr/bin/python3")
    if not python_bin.exists():
        raise RuntimeError(f"Missing host Python binary: {python_bin}")
    python_real = python_bin.resolve()
    py_ver = f"{sys.version_info.major}.{sys.version_info.minor}"
    py_stdlib = Path(f"/usr/lib/python{py_ver}")
    if not py_stdlib.exists():
        raise RuntimeError(f"Missing host Python stdlib: {py_stdlib}")
    dynload_dir = py_stdlib / "lib-dynload"
    py_ext_sos = sorted(
        so for so in dynload_dir.glob("*.so")
        if "_tkinter" not in so.name and not so.name.startswith("xx")
    )
    for req_mod in ("_ssl", "_sqlite3", "_asyncio"):
        if not any(so.name.startswith(req_mod + ".") for so in py_ext_sos):
            raise RuntimeError(f"Required Python C extension {req_mod} missing in {dynload_dir}")

    app_py_src = LANG_APPS_DIR / "python314_srv" / "app.py"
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
    py_libs, ld_linux_real, pack_info = build_wave2_rootfs(
        svc_py_root,
        app_bins={"usr/bin/python3": python_real},
        tls_bundle=tls_bundle,
        extra_files={"app/app.py": (app_py_src.read_bytes(), 0o755)},
        extra_dirs=("mnt/data", f"usr/lib/python{py_ver}/site-packages"),
        extra_ldd_bins=py_ext_sos,
        extra_trees={f"usr/lib/python{py_ver}": py_stdlib},
        extra_tree_ignores={f"usr/lib/python{py_ver}": stdlib_ignore},
        cas_dir=cas_dir,
        entry="/usr/bin/python3",
    )
    return py_libs, ld_linux_real, pack_info, len(py_ext_sos)


def dedup_roots_into_lexcas(roots: list[Path], lexcas_dir: Path) -> dict:
    """Store unique regular files once in lexcas_dir/files/<sha256> and hardlink across roots."""
    files_dir = lexcas_dir / "files"
    files_dir.mkdir(parents=True, exist_ok=True)

    seen_roots_by_hash: dict[str, set[int]] = {}
    total_files = 0
    unique_files = 0
    dedup_files = 0
    total_bytes = 0
    dedup_saved_bytes = 0
    shared_rel_paths: set[str] = set()

    for root_idx, root in enumerate(roots):
        for p in sorted(root.rglob("*")):
            if p.is_symlink() or not p.is_file():
                continue
            rel = str(p.relative_to(root)).replace("\\", "/")
            data = p.read_bytes()
            mode = p.stat().st_mode & 0o777
            sha = hashlib.sha256(data).hexdigest()
            store_path = files_dir / sha
            total_files += 1
            total_bytes += len(data)

            if not store_path.exists():
                store_path.write_bytes(data)
                os.chmod(store_path, mode)
                unique_files += 1
            else:
                cur_mode = store_path.stat().st_mode & 0o777
                if (mode & 0o111) != 0 and (cur_mode & 0o111) == 0:
                    os.chmod(store_path, cur_mode | (mode & 0o111))
                dedup_files += 1
                dedup_saved_bytes += len(data)

            p.unlink()
            os.link(store_path, p)

            rset = seen_roots_by_hash.setdefault(sha, set())
            rset.add(root_idx)
            if len(rset) > 1:
                shared_rel_paths.add(rel)

    return {
        "total_files": total_files,
        "unique_files": unique_files,
        "dedup_files": dedup_files,
        "hardlinked_shared_files": len(shared_rel_paths),
        "total_bytes": total_bytes,
        "dedup_saved_bytes": dedup_saved_bytes,
        "shared_sample": sorted(shared_rel_paths)[:12],
    }


def run_wave2_qemu(iso_path: Path, ext4_img: Path, label: str, timeout: int = 60) -> tuple[str, float, int, str]:
    cmd = [
        e2e.QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "8",
        "-m", "1024M",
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
        res = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired as exc:
        out_s = (exc.stdout.decode("utf-8", errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")).replace("\r", "")
        err_s = (exc.stderr.decode("utf-8", errors="replace") if isinstance(exc.stderr, bytes) else (exc.stderr or "")).replace("\r", "")
        raise RuntimeError(f"{label} QEMU timed out after {timeout}s:\n{out_s}\n[qemu stderr]\n{err_s}") from exc
    elapsed = time.monotonic() - t0
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")

    if res.returncode != 33:
        raise RuntimeError(f"{label} QEMU exited with {res.returncode} (expected 33)\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in {label} log:\n{log}")
    live_pages = int(tel_m.group(5))
    if live_pages > 64:
        raise RuntimeError(f"{label} leaked physical frames! live_pages={live_pages}\n{log}")

    fsck_out = run_e2fsck(ext4_img, label)
    return log, elapsed, live_pages, fsck_out


GATE65B_LAUNCHER_C = r"""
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

static char *const PY_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/usr/lib:/lib",
    "SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt",
    "PY_WORKERS=8",
    "PY_CLIENT_CONCURRENCY=12",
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
    ext.mem_limit_pages = 65536; /* 256 MiB */
    ext.uid = uid;
    ext.gid = uid;
    ext.max_tasks = 96;
    ext.isolation_flags = SVC_ISO_PROC | SVC_ISO_SIGNAL | SVC_ISO_NET;
    ext.team_id = team_id;
    if (syscall(SYS_LEXELL_SET_SERVICE_CTX, SVC_CTX_EXT_MAGIC, &ext, sizeof(ext), 0, 0) != 0) {
        fprintf(stderr, "[gate65b] SYS_LEXELL_SET_SERVICE_CTX(svc=%u) failed errno=%d\n", service_id, errno);
        return -1;
    }
    if (chroot(root_dir) != 0) {
        fprintf(stderr, "[gate65b] chroot(%s) failed errno=%d\n", root_dir, errno);
        return -1;
    }
    if (chdir("/") != 0) {
        fprintf(stderr, "[gate65b] chdir(/) failed errno=%d\n", errno);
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
            stat("/mnt/svc_py314/usr/bin/python3", &st) == 0 &&
            stat("/mnt/svc_py314/app/app.py", &st) == 0) {
            mounted = 1;
            break;
        }
        usleep(10000);
    }
    if (!mounted) {
        fprintf(stderr, "[gate65b] timeout waiting for /mnt/svc_py314/usr/bin/python3\n");
        return 1;
    }

    long live_before = -1;
    (void)read_live_pages(&live_before);

    printf("[gate65b @ core 0] launching ServiceCtx(6511, uid=1000, chroot=/mnt/svc_py314) /usr/bin/python3 /app/app.py\n");
    pid_t srv_pid = fork();
    if (srv_pid < 0) return 2;
    if (srv_pid == 0) {
        if (apply_svc_ctx(6511, 1000, 1, 8082, 8445, "/mnt/svc_py314") != 0) _exit(125);
        char *const argv[] = { "/usr/bin/python3", "-u", "/app/app.py", NULL };
        execve("/usr/bin/python3", argv, PY_ENVP);
        fprintf(stderr, "[gate65b] execve /usr/bin/python3 server failed errno=%d\n", errno);
        _exit(127);
    }

    printf("[gate65b @ core 0] launching ServiceCtx(6511, uid=1001, chroot=/mnt/svc_py314) /usr/bin/python3 /app/app.py --client\n");
    pid_t cli_pid = fork();
    if (cli_pid < 0) return 3;
    if (cli_pid == 0) {
        if (apply_svc_ctx(6511, 1001, 1, 0, 0, "/mnt/svc_py314") != 0) _exit(125);
        char *const argv[] = { "/usr/bin/python3", "-u", "/app/app.py", "--client", NULL };
        execve("/usr/bin/python3", argv, PY_ENVP);
        fprintf(stderr, "[gate65b] execve /usr/bin/python3 --client failed errno=%d\n", errno);
        _exit(127);
    }

    int wst_cli = 0;
    if (waitpid(cli_pid, &wst_cli, 0) != cli_pid || !WIFEXITED(wst_cli) || WEXITSTATUS(wst_cli) != 0) {
        fprintf(stderr, "[gate65b] python314_srv --client failed: 0x%x\n", wst_cli);
        kill(srv_pid, SIGKILL);
        return 4;
    }

    int wst_srv = 0;
    if (waitpid(srv_pid, &wst_srv, 0) != srv_pid || !WIFEXITED(wst_srv) || WEXITSTATUS(wst_srv) != 0) {
        fprintf(stderr, "[gate65b] python314_srv server failed: 0x%x\n", wst_srv);
        return 5;
    }

    long live_after = -1;
    (void)read_live_pages(&live_after);
    printf("[gate65b @ core 0] live_before=%ld live_after=%ld\n", live_before, live_after);
    printf("[gate65b @ core 0] ALL GATE 65B CHECKS PASSED!\n");
    return 0;
}
"""


def test_gate65b_python314_asyncio_sqlite(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 65b] Booting unmodified Python 3.14.10 (asyncio + TLS 1.3 + sqlite3 + ext4 flock) inside ServiceCtx...")
    g65b_dir = tmpdir / "gate65b_py314"
    iso_root = g65b_dir / "iso_root"
    boot_dir = iso_root / "boot"
    ext4_root = g65b_dir / "ext4_root"
    svc_py_root = ext4_root / "svc_py314"
    tls_dir = g65b_dir / "tls"
    cas_dir = g65b_dir / "lexcas"
    boot_dir.mkdir(parents=True, exist_ok=True)
    ext4_root.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    tls_bundle = generate_tls13_bundle(tls_dir, common_name="localhost")
    py_libs, ld_linux_real, pack_info, ext_count = prepare_python314_rootfs(
        svc_py_root, tls_bundle=tls_bundle, cas_dir=cas_dir
    )
    print(
        f"  [Gate 65b] Wave-2 rootfs + Python 3.14 stdlib ({ext_count} .so exts) + TLS 1.3 CA bundle via lexpack: "
        f"libs={sorted(py_libs.keys())} manifest={pack_info['manifest_hash'][:12]}... "
        f"files={pack_info['files']} chunks={pack_info['total_chunks']}"
    )

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
        e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", ld_linux_real.read_bytes(), 0o755)
        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")

    launcher_c = g65b_dir / "gate65b_launcher.c"
    launcher_c.write_text(GATE65B_LAUNCHER_C)
    launcher_elf = boot_dir / "gate65b_launcher.elf"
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
        "    module_path: boot():/boot/gate65b_launcher.elf\n"
        "    module_cmdline: gate65b_launcher\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext4_img = g65b_dir / "ext4_160m.img"
    build_ext4_image_from_dir(ext4_root, ext4_img, size_mb=160, label="gate65b")

    iso_path = g65b_dir / "kernel.iso"
    e2e.build_limine_iso(iso_root, iso_path)

    log, elapsed, live_pages, fsck_out = run_wave2_qemu(iso_path, ext4_img, "Gate 65b", timeout=60)

    for marker in (
        "[core 0] LexellKernel booting (shared-nothing, 8 x 16 KiB stacks, 0 kworkers)",
        "[python314_srv] listening http=127.0.0.1:8082 https=127.0.0.1:8445 python=3.14.",
        "[python314_client] GATE65B_PYTHON_CLIENT_PASS total=200 ok=200 http=100 https_tls13=100 db_rows=50 python_version=3.14.",
        "tls_version=TLSv1.3",
        "[python314_srv] clean shutdown",
        "[gate65b @ core 0] ALL GATE 65B CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing Gate 65b marker {marker!r}:\n{log}")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(f"  [Gate 65b e2fsck -fn] {fsck_out}")
    print(
        f"  PASS Gate 65b (Unmodified Python 3.14.10 asyncio + TLS 1.3 + SQLite + ext4 flock): "
        f"200/200 reqs, 50/50 SQLite rows, live_pages={live_pages}, e2fsck=0, elapsed={elapsed:.2f}s"
    )


GATE65_LAUNCHER_C = r"""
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

static char *const RUBY_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/usr/lib:/lib",
    "SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt",
    "RUBY_WORKERS=6",
    "RUBY_CLIENT_CONCURRENCY=10",
    NULL
};

static char *const PY_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/usr/lib:/lib",
    "SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt",
    "PY_WORKERS=6",
    "PY_CLIENT_CONCURRENCY=10",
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
    ext.mem_limit_pages = 65536; /* 256 MiB */
    ext.uid = uid;
    ext.gid = uid;
    ext.max_tasks = 96;
    ext.isolation_flags = SVC_ISO_PROC | SVC_ISO_SIGNAL | SVC_ISO_NET;
    ext.team_id = team_id;
    if (syscall(SYS_LEXELL_SET_SERVICE_CTX, SVC_CTX_EXT_MAGIC, &ext, sizeof(ext), 0, 0) != 0) {
        fprintf(stderr, "[gate65] SYS_LEXELL_SET_SERVICE_CTX(svc=%u) failed errno=%d\n", service_id, errno);
        return -1;
    }
    if (chroot(root_dir) != 0) {
        fprintf(stderr, "[gate65] chroot(%s) failed errno=%d\n", root_dir, errno);
        return -1;
    }
    if (chdir("/") != 0) {
        fprintf(stderr, "[gate65] chdir(/) failed errno=%d\n", errno);
        return -1;
    }
    return 0;
}

static int verify_shared_inode(const char *rel_path) {
    char p_ruby[256], p_py[256];
    struct stat st_r, st_p;
    snprintf(p_ruby, sizeof(p_ruby), "/mnt/svc_ruby/%s", rel_path);
    snprintf(p_py, sizeof(p_py), "/mnt/svc_py314/%s", rel_path);
    if (stat(p_ruby, &st_r) != 0) {
        fprintf(stderr, "[gate65] stat(%s) failed errno=%d\n", p_ruby, errno);
        return -1;
    }
    if (stat(p_py, &st_p) != 0) {
        fprintf(stderr, "[gate65] stat(%s) failed errno=%d\n", p_py, errno);
        return -1;
    }
    if (st_r.st_ino != st_p.st_ino || st_r.st_nlink < 3) {
        fprintf(stderr, "[gate65] hardlink mismatch for %s: ruby_ino=%lu (nlink=%lu) py_ino=%lu (nlink=%lu)\n",
                rel_path, (unsigned long)st_r.st_ino, (unsigned long)st_r.st_nlink,
                (unsigned long)st_p.st_ino, (unsigned long)st_p.st_nlink);
        return -1;
    }
    printf("[gate65 @ core 0] LexCAS hardlink verified: %s ino=%lu nlink=%lu\n",
           rel_path, (unsigned long)st_r.st_ino, (unsigned long)st_r.st_nlink);
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    struct stat st;
    int mounted = 0;
    for (int i = 0; i < 400; i++) {
        if (stat("/mnt/lost+found", &st) == 0 &&
            stat("/mnt/var/lexcas/files", &st) == 0 &&
            stat("/mnt/svc_ruby/usr/bin/ruby", &st) == 0 &&
            stat("/mnt/svc_py314/usr/bin/python3", &st) == 0) {
            mounted = 1;
            break;
        }
        usleep(10000);
    }
    if (!mounted) {
        fprintf(stderr, "[gate65] timeout waiting for /mnt/svc_ruby, /mnt/svc_py314, /mnt/var/lexcas/files\n");
        return 1;
    }

    const char *shared_paths[] = {
        "usr/lib/libc.so.6",
        "usr/lib/libm.so.6",
        "usr/lib/libz.so.1",
        "usr/lib/ld-linux-x86-64.so.2",
        "etc/ssl/certs/ca-certificates.crt",
    };
    for (size_t i = 0; i < sizeof(shared_paths) / sizeof(shared_paths[0]); i++) {
        if (verify_shared_inode(shared_paths[i]) != 0) return 2;
    }

    long live_before = -1;
    (void)read_live_pages(&live_before);

    if (chown("/mnt/svc_py314/mnt/data", 1002, 1002) != 0 ||
        chown("/mnt/svc_py314/etc/ssl/private/server.key", 1002, 1002) != 0) {
        fprintf(stderr, "[gate65] chown svc_py314 for uid 1002 failed errno=%d\n", errno);
        return 2;
    }

    printf("[gate65 @ core 0] launching Ruby --yjit (svc=6501) + Python 3.14 (svc=6511) concurrently\n");
    pid_t ruby_srv = fork();
    if (ruby_srv < 0) return 3;
    if (ruby_srv == 0) {
        if (apply_svc_ctx(6501, 1000, 1, 8081, 8444, "/mnt/svc_ruby") != 0) _exit(125);
        char *const argv[] = {
            "/usr/bin/ruby", "--yjit", "--yjit-call-threshold=5", "--yjit-stats=quiet", "/app/app.rb", NULL
        };
        execve("/usr/bin/ruby", argv, RUBY_ENVP);
        _exit(127);
    }

    pid_t py_srv = fork();
    if (py_srv < 0) { kill(ruby_srv, SIGKILL); return 4; }
    if (py_srv == 0) {
        if (apply_svc_ctx(6511, 1002, 2, 8082, 8445, "/mnt/svc_py314") != 0) _exit(125);
        char *const argv[] = { "/usr/bin/python3", "-u", "/app/app.py", NULL };
        execve("/usr/bin/python3", argv, PY_ENVP);
        _exit(127);
    }

    pid_t ruby_cli = fork();
    if (ruby_cli < 0) { kill(ruby_srv, SIGKILL); kill(py_srv, SIGKILL); return 5; }
    if (ruby_cli == 0) {
        if (apply_svc_ctx(6501, 1001, 1, 0, 0, "/mnt/svc_ruby") != 0) _exit(125);
        char *const argv[] = {
            "/usr/bin/ruby", "--yjit", "--yjit-call-threshold=5", "--yjit-stats=quiet", "/app/app.rb", "--client", NULL
        };
        execve("/usr/bin/ruby", argv, RUBY_ENVP);
        _exit(127);
    }

    pid_t py_cli = fork();
    if (py_cli < 0) { kill(ruby_srv, SIGKILL); kill(py_srv, SIGKILL); kill(ruby_cli, SIGKILL); return 6; }
    if (py_cli == 0) {
        if (apply_svc_ctx(6511, 1003, 2, 0, 0, "/mnt/svc_py314") != 0) _exit(125);
        char *const argv[] = { "/usr/bin/python3", "-u", "/app/app.py", "--client", NULL };
        execve("/usr/bin/python3", argv, PY_ENVP);
        _exit(127);
    }

    int wst = 0;
    if (waitpid(ruby_cli, &wst, 0) != ruby_cli || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate65] ruby_cli failed: 0x%x\n", wst);
        kill(ruby_srv, SIGKILL); kill(py_srv, SIGKILL); kill(py_cli, SIGKILL);
        return 7;
    }
    if (waitpid(py_cli, &wst, 0) != py_cli || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate65] py_cli failed: 0x%x\n", wst);
        kill(ruby_srv, SIGKILL); kill(py_srv, SIGKILL);
        return 8;
    }
    if (waitpid(ruby_srv, &wst, 0) != ruby_srv || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate65] ruby_srv failed: 0x%x\n", wst);
        kill(py_srv, SIGKILL);
        return 9;
    }
    if (waitpid(py_srv, &wst, 0) != py_srv || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate65] py_srv failed: 0x%x\n", wst);
        return 10;
    }

    long live_after = -1;
    (void)read_live_pages(&live_after);
    printf("[gate65 @ core 0] live_before=%ld live_after=%ld\n", live_before, live_after);
    printf("[gate65 @ core 0] ALL GATE 65 CHECKS PASSED!\n");
    return 0;
}
"""


def test_gate65_ruby_and_python_lexcas(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 65] Booting Ruby 3.4 (--yjit) + Python 3.14 side-by-side with LexCAS hardlink sharing...")
    g65_dir = tmpdir / "gate65_ruby_python_lexcas"
    iso_root = g65_dir / "iso_root"
    boot_dir = iso_root / "boot"
    ext4_root = g65_dir / "ext4_root"
    svc_ruby_root = ext4_root / "svc_ruby"
    svc_py_root = ext4_root / "svc_py314"
    lexcas_ext4_dir = ext4_root / "var" / "lexcas"
    lexcas_pack_dir = g65_dir / "lexcas_pack"
    tls_dir = g65_dir / "tls"
    boot_dir.mkdir(parents=True, exist_ok=True)
    ext4_root.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    tls_bundle = generate_tls13_bundle(tls_dir, common_name="localhost")
    ruby_libs, ld_linux_real, ruby_pack, ruby_ext_cnt = prepare_ruby_rootfs(
        svc_ruby_root, tls_bundle=tls_bundle, cas_dir=lexcas_pack_dir
    )
    py_libs, _, py_pack, py_ext_cnt = prepare_python314_rootfs(
        svc_py_root, tls_bundle=tls_bundle, cas_dir=lexcas_pack_dir
    )
    dedup_stats = dedup_roots_into_lexcas([svc_ruby_root, svc_py_root], lexcas_ext4_dir)
    # Keep per-tenant private TLS key on its own inode so uid=1002 chown does not affect uid=1000.
    py_key_path = svc_py_root / "etc" / "ssl" / "private" / "server.key"
    py_key_bytes = py_key_path.read_bytes()
    py_key_path.unlink()
    py_key_path.write_bytes(py_key_bytes)
    os.chmod(py_key_path, 0o600)
    if dedup_stats["hardlinked_shared_files"] <= 0 or dedup_stats["dedup_saved_bytes"] <= 0:
        raise RuntimeError(f"Expected LexCAS hardlink dedup across Ruby+Python, got {dedup_stats}")
    for must_share in (
        "usr/lib/libc.so.6",
        "usr/lib/libm.so.6",
        "usr/lib/libz.so.1",
        "usr/lib/ld-linux-x86-64.so.2",
        "etc/ssl/certs/ca-certificates.crt",
    ):
        r_stat = (svc_ruby_root / must_share).stat()
        p_stat = (svc_py_root / must_share).stat()
        if r_stat.st_ino != p_stat.st_ino or r_stat.st_nlink < 3:
            raise RuntimeError(
                f"Host hardlink verification failed for {must_share}: ruby={r_stat} py={p_stat}"
            )
    print(
        f"  [Gate 65 LexCAS] ruby_exts={ruby_ext_cnt} py_exts={py_ext_cnt} "
        f"hardlinked_shared_files={dedup_stats['hardlinked_shared_files']} "
        f"dedup_files={dedup_stats['dedup_files']} dedup_saved_bytes={dedup_stats['dedup_saved_bytes']} "
        f"lexpack_py_dedup_bytes={py_pack['dedup_saved_bytes']} sample={dedup_stats['shared_sample'][:6]}"
    )

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
        e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", ld_linux_real.read_bytes(), 0o755)
        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")

    launcher_c = g65_dir / "gate65_launcher.c"
    launcher_c.write_text(GATE65_LAUNCHER_C)
    launcher_elf = boot_dir / "gate65_launcher.elf"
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
        "    module_path: boot():/boot/gate65_launcher.elf\n"
        "    module_cmdline: gate65_launcher\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext4_img = g65_dir / "ext4_256m.img"
    build_ext4_image_from_dir(ext4_root, ext4_img, size_mb=256, label="gate65")

    iso_path = g65_dir / "kernel.iso"
    e2e.build_limine_iso(iso_root, iso_path)

    log, elapsed, live_pages, fsck_out = run_wave2_qemu(iso_path, ext4_img, "Gate 65", timeout=90)

    for marker in (
        "[core 0] LexellKernel booting (shared-nothing, 8 x 16 KiB stacks, 0 kworkers)",
        "[gate65 @ core 0] LexCAS hardlink verified: usr/lib/libc.so.6",
        "[gate65 @ core 0] LexCAS hardlink verified: etc/ssl/certs/ca-certificates.crt",
        "[ruby_yjit_srv] listening http=127.0.0.1:8081 https=127.0.0.1:8444 yjit=true",
        "[python314_srv] listening http=127.0.0.1:8082 https=127.0.0.1:8445 python=3.14.",
        "[ruby_yjit_client] GATE65A_RUBY_CLIENT_PASS total=200 ok=200 http=100 https_tls13=100 flock=50 yjit_enabled=true",
        "[python314_client] GATE65B_PYTHON_CLIENT_PASS total=200 ok=200 http=100 https_tls13=100 db_rows=50 python_version=3.14.",
        "tls_version=TLSv1.3",
        "[ruby_yjit_srv] clean shutdown",
        "[python314_srv] clean shutdown",
        "[gate65 @ core 0] ALL GATE 65 CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing Gate 65 marker {marker!r}:\n{log}")

    pass_m = re.search(
        r"GATE65A_RUBY_CLIENT_PASS\s+total=200\s+ok=200\s+http=100\s+https_tls13=100\s+flock=50\s+"
        r"yjit_enabled=true\s+compiled_iseq=(\d+)\s+compiled_block=(\d+)\s+inline_code_size=(\d+)\s+"
        r"yjit_insns=(\d+)\s+distinct_tids=(\d+)",
        log,
    )
    if not pass_m:
        raise RuntimeError(f"Missing or malformed YJIT pass stats in Gate 65 log:\n{log}")
    c_iseq, c_blk, c_size, c_insns, d_tids = (int(pass_m.group(i)) for i in range(1, 6))
    if c_iseq <= 0 or c_blk <= 0 or c_size <= 0 or c_insns <= 0 or d_tids < 2:
        raise RuntimeError(f"Expected non-zero YJIT stats and distinct_tids >= 2 in Gate 65, got {pass_m.groups()}")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(f"  [Gate 65 e2fsck -fn] {fsck_out}")
    print(
        f"  PASS Gate 65 (Ruby 3.4 --yjit + Python 3.14.10 side-by-side + LexCAS hardlinks): "
        f"hardlinked_shared={dedup_stats['hardlinked_shared_files']}, dedup_saved={dedup_stats['dedup_saved_bytes']}B, "
        f"ruby=200/200 (yjit_insns={c_insns}), py314=200/200 (sqlite=50/50), "
        f"live_pages={live_pages}, e2fsck=0, elapsed={elapsed:.2f}s"
    )


GATE66_LAUNCHER_C = r"""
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

static char *const LEXDB_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/lib:/usr/lib",
    "LXL_URING=0",
    "LXL_LEXRING=1",
    "LXL_HELPERS=0",
    "LEXDB_CACHE_MB=16",
    "LEXDB_SEG_KB=512",
    "LEXDB_CKPT_KB=256",
    "LEXDB_AUTOANALYZE=off",
    "LEXDB_MV_FOLD=off",
    NULL
};

static char *const JAVA_ENVP[] = {
    "PATH=/usr/lib/jvm/java-21-openjdk/bin:/bin:/usr/bin",
    "HOME=/tmp",
    "JAVA_HOME=/usr/lib/jvm/java-21-openjdk",
    "LD_LIBRARY_PATH=/usr/lib/jvm/java-21-openjdk/lib:/usr/lib/jvm/java-21-openjdk/lib/server:/usr/lib:/lib",
    "SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt",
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
        fprintf(stderr, "[gate66] SYS_LEXELL_SET_SERVICE_CTX(svc=%u) failed errno=%d\n", service_id, errno);
        return -1;
    }
    if (chroot(root_dir) != 0) {
        fprintf(stderr, "[gate66] chroot(%s) failed errno=%d\n", root_dir, errno);
        return -1;
    }
    if (chdir("/") != 0) {
        fprintf(stderr, "[gate66] chdir(/) failed errno=%d\n", errno);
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
            stat("/mnt/svc_java/usr/lib/jvm/java-21-openjdk/bin/java", &st) == 0 &&
            stat("/mnt/svc_java/app/app.jar", &st) == 0) {
            mounted = 1;
            break;
        }
        usleep(10000);
    }
    if (!mounted) {
        fprintf(stderr, "[gate66] timeout waiting for /mnt/svc_java\n");
        return 1;
    }

    long live_before = -1;
    (void)read_live_pages(&live_before);

    if (mkdir("/mnt/db", 0755) != 0 && errno != EEXIST) {
        fprintf(stderr, "[gate66] mkdir /mnt/db failed errno=%d\n", errno);
        return 2;
    }

    printf("[gate66 @ core 0] launching /bin/lexdb /mnt/db 127.0.0.1:5432\n");
    pid_t db_pid = fork();
    if (db_pid < 0) return 3;
    if (db_pid == 0) {
        struct lexell_svc_ctx_ext db_ext;
        memset(&db_ext, 0, sizeof(db_ext));
        db_ext.service_id = 6601;
        db_ext.service_gen = 1;
        db_ext.logical_port = 5432;    /* the one port it may listen on (SVC_ISO_NET) */
        db_ext.max_tasks = 64;
        db_ext.isolation_flags = SVC_ISO_NET;
        db_ext.team_id = 1;
        if (syscall(SYS_LEXELL_SET_SERVICE_CTX, SVC_CTX_EXT_MAGIC, &db_ext, sizeof(db_ext), 0, 0) != 0) {
            fprintf(stderr, "[gate66] SYS_LEXELL_SET_SERVICE_CTX(lexdb) failed errno=%d\n", errno);
            _exit(125);
        }
        char *const argv[] = { "/bin/lexdb", "/mnt/db", "127.0.0.1:5432", NULL };
        execve("/bin/lexdb", argv, LEXDB_ENVP);
        fprintf(stderr, "[gate66] execve /bin/lexdb failed errno=%d\n", errno);
        _exit(127);
    }

    usleep(200000);

    printf("[gate66 @ core 0] launching ServiceCtx(6601, uid=1000, mem=512MiB, chroot=/mnt/svc_java) java App\n");
    pid_t srv_pid = fork();
    if (srv_pid < 0) return 4;
    if (srv_pid == 0) {
        if (apply_svc_ctx(6601, 1000, 1, 8083, 8446, "/mnt/svc_java") != 0) _exit(125);
        char *const argv[] = {
            "/usr/lib/jvm/java-21-openjdk/bin/java", "-XX:+ErrorFileToStderr", "-XX:+UseG1GC", "-cp", "/app/app.jar", "App", NULL
        };
        execve("/usr/lib/jvm/java-21-openjdk/bin/java", argv, JAVA_ENVP);
        fprintf(stderr, "[gate66] execve java server failed errno=%d\n", errno);
        _exit(127);
    }

    printf("[gate66 @ core 0] launching ServiceCtx(6601, uid=1001, mem=512MiB, chroot=/mnt/svc_java) java App --client\n");
    pid_t cli_pid = fork();
    if (cli_pid < 0) return 5;
    if (cli_pid == 0) {
        if (apply_svc_ctx(6601, 1001, 1, 0, 0, "/mnt/svc_java") != 0) _exit(125);
        char *const argv[] = {
            "/usr/lib/jvm/java-21-openjdk/bin/java", "-XX:+ErrorFileToStderr", "-XX:+UseG1GC", "-cp", "/app/app.jar", "App", "--client", NULL
        };
        execve("/usr/lib/jvm/java-21-openjdk/bin/java", argv, JAVA_ENVP);
        fprintf(stderr, "[gate66] execve java client failed errno=%d\n", errno);
        _exit(127);
    }

    int wst_cli = 0;
    if (waitpid(cli_pid, &wst_cli, 0) != cli_pid || !WIFEXITED(wst_cli) || WEXITSTATUS(wst_cli) != 0) {
        fprintf(stderr, "[gate66] openjdk21_srv --client failed: 0x%x\n", wst_cli);
        int ffd = open("/proc/ffdc", O_RDONLY);
        if (ffd >= 0) {
            char fbuf[4096];
            ssize_t fn = read(ffd, fbuf, sizeof(fbuf) - 1);
            if (fn > 0) { fbuf[fn] = 0; fprintf(stderr, "[ffdc]\n%s\n", fbuf); }
            close(ffd);
        }
        kill(srv_pid, SIGKILL);
        kill(db_pid, SIGTERM);
        return 6;
    }

    int wst_srv = 0;
    if (waitpid(srv_pid, &wst_srv, 0) != srv_pid || !WIFEXITED(wst_srv) || WEXITSTATUS(wst_srv) != 0) {
        fprintf(stderr, "[gate66] openjdk21_srv server failed: 0x%x\n", wst_srv);
        kill(db_pid, SIGTERM);
        return 7;
    }

    if (kill(db_pid, SIGTERM) != 0) {
        fprintf(stderr, "[gate66] kill(lexdb, SIGTERM) failed errno=%d\n", errno);
        return 8;
    }
    int wst_db = 0;
    if (waitpid(db_pid, &wst_db, 0) != db_pid || !WIFEXITED(wst_db) || WEXITSTATUS(wst_db) != 0) {
        fprintf(stderr, "[gate66] lexdb exited abnormally: 0x%x\n", wst_db);
        return 9;
    }

    long live_after = -1;
    (void)read_live_pages(&live_after);
    printf("[gate66 @ core 0] live_before=%ld live_after=%ld\n", live_before, live_after);
    printf("[gate66 @ core 0] ALL GATE 66 CHECKS PASSED!\n");
    return 0;
}
"""


def compile_openjdk21_app(out_dir: Path) -> Path:
    java_home = Path("/usr/lib/jvm/java-21-openjdk")
    javac_bin = java_home / "bin" / "javac"
    jar_bin = java_home / "bin" / "jar"
    if not javac_bin.exists() or not jar_bin.exists():
        raise RuntimeError(f"Missing OpenJDK 21 javac/jar under {java_home}")
    app_java = LANG_APPS_DIR / "openjdk21_srv" / "App.java"
    classes_dir = out_dir / "classes"
    classes_dir.mkdir(parents=True, exist_ok=True)
    e2e.run_checked([str(javac_bin), "-d", str(classes_dir), str(app_java)])
    jar_path = out_dir / "app.jar"
    e2e.run_checked([str(jar_bin), "--create", "--file", str(jar_path), "-C", str(classes_dir), "."])
    return jar_path


def prepare_openjdk21_rootfs(
    svc_java_root: Path,
    work_dir: Path,
    tls_bundle: TlsBundle,
    tls_dir: Path,
    jar_path: Path,
    cas_dir: Path | None = None,
) -> tuple[dict[str, Path], Path, dict | None]:
    java_home = Path("/usr/lib/jvm/java-21-openjdk")
    jlink_bin = java_home / "bin" / "jlink"
    keytool_bin = java_home / "bin" / "keytool"
    if not jlink_bin.exists() or not keytool_bin.exists():
        raise RuntimeError(f"Missing OpenJDK 21 jlink/keytool under {java_home}")

    jre_dir = work_dir / "jre21"
    if jre_dir.exists():
        shutil.rmtree(jre_dir)
    e2e.run_checked([
        str(jlink_bin),
        "--strip-debug",
        "--no-man-pages",
        "--no-header-files",
        "--add-modules",
        "java.base,java.logging,java.management,java.naming,java.net.http,java.sql,jdk.httpserver,jdk.crypto.ec,jdk.management",
        "--output", str(jre_dir),
    ])

    keystore_p12 = work_dir / "keystore.p12"
    truststore_p12 = work_dir / "truststore.p12"
    e2e.run_checked([
        "openssl", "pkcs12", "-export",
        "-in", str(tls_dir / "server.crt"),
        "-inkey", str(tls_dir / "server.key"),
        "-certfile", str(tls_dir / "ca.crt"),
        "-out", str(keystore_p12),
        "-passout", "pass:lexell",
    ])
    # Build PKCS12 truststore from jlink cacerts + Wave-2 ephemeral root CA
    cacerts_src = jre_dir / "lib" / "security" / "cacerts"
    if cacerts_src.exists():
        shutil.copy2(cacerts_src, truststore_p12)
        e2e.run_checked([
            str(keytool_bin), "-storepasswd",
            "-keystore", str(truststore_p12),
            "-storepass", "changeit",
            "-new", "lexell",
        ])
    e2e.run_checked([
        str(keytool_bin), "-importcert", "-noprompt",
        "-alias", "lexell-wave2-ca",
        "-file", str(tls_dir / "ca.crt"),
        "-keystore", str(truststore_p12),
        "-storetype", "PKCS12",
        "-storepass", "lexell",
    ])

    jre_sos = sorted(jre_dir.glob("lib/**/*.so"))
    java_bin = jre_dir / "bin" / "java"
    java_libs, ld_linux_real, pack_info = build_wave2_rootfs(
        svc_java_root,
        app_bins={"usr/lib/jvm/java-21-openjdk/bin/java": java_bin},
        tls_bundle=tls_bundle,
        extra_files={
            "app/app.jar": (jar_path.read_bytes(), 0o644),
            "etc/ssl/private/keystore.p12": (keystore_p12.read_bytes(), 0o600),
            "etc/ssl/certs/truststore.p12": (truststore_p12.read_bytes(), 0o644),
        },
        extra_dirs=("mnt/data",),
        extra_ldd_bins=jre_sos,
        extra_trees={"usr/lib/jvm/java-21-openjdk": jre_dir},
        cas_dir=cas_dir,
        entry="/usr/lib/jvm/java-21-openjdk/bin/java",
    )
    return java_libs, ld_linux_real, pack_info


def test_gate66_openjdk21_hotspot(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 66] Booting unmodified OpenJDK 21 LTS (C1/C2 JIT + G1GC + Virtual Threads + SIGSEGV NPE + cgroup + TLS 1.3 + LexDB)...")
    g66_dir = tmpdir / "gate66_openjdk21"
    iso_root = g66_dir / "iso_root"
    boot_dir = iso_root / "boot"
    ext4_root = g66_dir / "ext4_root"
    svc_java_root = ext4_root / "svc_java"
    tls_dir = g66_dir / "tls"
    cas_dir = g66_dir / "lexcas"
    work_dir = g66_dir / "java_build"
    boot_dir.mkdir(parents=True, exist_ok=True)
    ext4_root.mkdir(parents=True, exist_ok=True)
    work_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    lexdb_watch = list((e2e.REPO_ROOT / "lexell" / "cmd").glob("lexdb*.lxl")) + [e2e.LXLC]
    lexdb_bin = e2e._compile_cached_lxl_bin(
        e2e.REPO_ROOT / "lexell" / "cmd" / "lexdb.lxl",
        "lexdb",
        g66_dir / "lexdb",
        lexdb_watch,
    )

    jar_path = compile_openjdk21_app(work_dir)
    tls_bundle = generate_tls13_bundle(tls_dir, common_name="localhost")
    java_libs, ld_linux_real, pack_info = prepare_openjdk21_rootfs(
        svc_java_root, work_dir, tls_bundle, tls_dir, jar_path, cas_dir=cas_dir
    )
    print(
        f"  [Gate 66] OpenJDK 21 jlink rootfs + PKCS12 keystore/truststore packaged via lexpack: "
        f"libs={sorted(java_libs.keys())} manifest={pack_info['manifest_hash'][:12]}... "
        f"files={pack_info['files']} chunks={pack_info['total_chunks']}"
    )

    lexdb_libs = e2e.collect_host_ldd_libs([lexdb_bin])
    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, "bin/lexdb", lexdb_bin.read_bytes(), 0o755)
        e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
        e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
        for arcname, real_path in sorted(lexdb_libs.items()):
            if arcname.endswith("ld-linux-x86-64.so.2"):
                continue
            e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)
        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", ld_linux_real.read_bytes(), 0o755)
        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")

    launcher_c = g66_dir / "gate66_launcher.c"
    launcher_c.write_text(GATE66_LAUNCHER_C)
    launcher_elf = boot_dir / "gate66_launcher.elf"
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
        "    module_path: boot():/boot/gate66_launcher.elf\n"
        "    module_cmdline: gate66_launcher\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext4_img = g66_dir / "ext4_192m.img"
    build_ext4_image_from_dir(ext4_root, ext4_img, size_mb=192, label="gate66")

    iso_path = g66_dir / "kernel.iso"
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
        raise RuntimeError(f"Gate 66 QEMU timed out after 120s:\n{out_s}\n[qemu stderr]\n{err_s}") from exc
    elapsed = time.monotonic() - t0
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")

    if res.returncode != 33:
        raise RuntimeError(f"Gate 66 QEMU exited with {res.returncode} (expected 33)\n{log}")

    for marker in (
        "[core 0] LexellKernel booting (shared-nothing, 8 x 16 KiB stacks, 0 kworkers)",
        "lexdb: listening on 127.0.0.1:5432",
        "[openjdk21_srv] listening http=127.0.0.1:8083 https=127.0.0.1:8446 java=21.0.",
        "[openjdk21_client] GATE66_JAVA21_CLIENT_PASS total=1000 ok=1000 http=500 https_tls13=500",
        "[openjdk21_srv] clean shutdown",
        "lexdb: stopping",
        "[gate66 @ core 0] ALL GATE 66 CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing Gate 66 marker {marker!r}:\n{log}")

    pass_m = re.search(
        r"GATE66_JAVA21_CLIENT_PASS\s+total=1000\s+ok=1000\s+http=500\s+https_tls13=500\s+"
        r"npe_caught=(\d+)\s+gc_count=(\d+)\s+db_ops=61\s+db_final=61/610\s+"
        r"cpus=(\d+)\s+max_mem=(\d+)\s+cgroup_mem_max=(\d+)\s+virtual_reqs=(\d+)",
        log,
    )
    if not pass_m:
        raise RuntimeError(f"Missing or malformed Gate 66 pass stats in log:\n{log}")
    npe_caught, gc_count, cpus, max_mem, cg_max, virt_reqs = (int(pass_m.group(i)) for i in range(1, 7))
    if npe_caught < 200 or gc_count <= 0 or cpus < 4 or max_mem <= 0 or max_mem > cg_max // 2 or virt_reqs < 1000:
        raise RuntimeError(f"Gate 66 invariant failed: {pass_m.groups()}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 66 log:\n{log}")
    live_pages = int(tel_m.group(5))
    if live_pages > 64:
        raise RuntimeError(f"Gate 66 leaked physical frames! live_pages={live_pages}\n{log}")

    fsck_out = run_e2fsck(ext4_img, "Gate 66")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(f"  [Gate 66 e2fsck -fn] {fsck_out}")
    print(
        f"  PASS Gate 66 (Unmodified OpenJDK 21 LTS HotSpot C1/C2 + G1GC + Virtual Threads + SIGSEGV NPE + cgroup + TLS 1.3 + LexDB): "
        f"1000/1000 reqs (500 HTTP + 500 TLS 1.3), npe_caught={npe_caught}, gc_count={gc_count}, "
        f"max_mem={max_mem}/{cg_max}, cpus={cpus}, live_pages={live_pages}, e2fsck=0, elapsed={elapsed:.2f}s"
    )


GATE67_LAUNCHER_C = r"""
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

static char *const DOTNET_ENVP[] = {
    "PATH=/app:/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/app:/usr/lib:/lib",
    "SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt",
    "DOTNET_EnableDiagnostics=0",
    "DOTNET_CLI_TELEMETRY_OPTOUT=1",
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

static void dump_ffdc(void) {
    int ffd = open("/proc/ffdc", O_RDONLY);
    if (ffd >= 0) {
        char fbuf[4096];
        ssize_t fn = read(ffd, fbuf, sizeof(fbuf) - 1);
        if (fn > 0) {
            fbuf[fn] = 0;
            fprintf(stderr, "[ffdc]\n%s\n", fbuf);
        }
        close(ffd);
    }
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
    ext.max_tasks = 192;
    ext.isolation_flags = SVC_ISO_PROC | SVC_ISO_SIGNAL | SVC_ISO_NET;
    ext.team_id = team_id;
    if (syscall(SYS_LEXELL_SET_SERVICE_CTX, SVC_CTX_EXT_MAGIC, &ext, sizeof(ext), 0, 0) != 0) {
        fprintf(stderr, "[gate67] SYS_LEXELL_SET_SERVICE_CTX(svc=%u) failed errno=%d\n", service_id, errno);
        return -1;
    }
    if (chroot(root_dir) != 0) {
        fprintf(stderr, "[gate67] chroot(%s) failed errno=%d\n", root_dir, errno);
        return -1;
    }
    if (chdir("/") != 0) {
        fprintf(stderr, "[gate67] chdir(/) failed errno=%d\n", errno);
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
            stat("/mnt/svc_dotnet/app/dotnet10_kestrel_srv", &st) == 0 &&
            stat("/mnt/svc_dotnet/app/libcoreclr.so", &st) == 0) {
            mounted = 1;
            break;
        }
        usleep(10000);
    }
    if (!mounted) {
        fprintf(stderr, "[gate67] timeout waiting for /mnt/svc_dotnet/app/dotnet10_kestrel_srv\n");
        return 1;
    }

    long live_before = -1;
    (void)read_live_pages(&live_before);

    printf("[gate67 @ core 0] launching ServiceCtx(6701, uid=1000, mem=512MiB, chroot=/mnt/svc_dotnet) /app/dotnet10_kestrel_srv\n");
    pid_t srv_pid = fork();
    if (srv_pid < 0) return 2;
    if (srv_pid == 0) {
        if (apply_svc_ctx(6701, 1000, 1, 8084, 8447, "/mnt/svc_dotnet") != 0) _exit(125);
        char *const argv[] = { "/app/dotnet10_kestrel_srv", NULL };
        execve("/app/dotnet10_kestrel_srv", argv, DOTNET_ENVP);
        fprintf(stderr, "[gate67] execve /app/dotnet10_kestrel_srv server failed errno=%d\n", errno);
        _exit(127);
    }

    printf("[gate67 @ core 0] launching ServiceCtx(6701, uid=1001, mem=512MiB, chroot=/mnt/svc_dotnet) /app/dotnet10_kestrel_srv --client\n");
    pid_t cli_pid = fork();
    if (cli_pid < 0) { kill(srv_pid, SIGKILL); return 3; }
    if (cli_pid == 0) {
        if (apply_svc_ctx(6701, 1001, 1, 0, 0, "/mnt/svc_dotnet") != 0) _exit(125);
        char *const argv[] = { "/app/dotnet10_kestrel_srv", "--client", NULL };
        execve("/app/dotnet10_kestrel_srv", argv, DOTNET_ENVP);
        fprintf(stderr, "[gate67] execve /app/dotnet10_kestrel_srv --client failed errno=%d\n", errno);
        _exit(127);
    }

    int srv_done = 0, cli_done = 0;
    int wst_srv = 0, wst_cli = 0;
    while (!srv_done || !cli_done) {
        int wst = 0;
        pid_t p = waitpid(-1, &wst, 0);
        if (p < 0) {
            if (errno == EINTR) continue;
            fprintf(stderr, "[gate67] waitpid failed errno=%d\n", errno);
            break;
        }
        if (p == cli_pid) {
            cli_done = 1;
            wst_cli = wst;
            if (!WIFEXITED(wst_cli) || WEXITSTATUS(wst_cli) != 0) {
                fprintf(stderr, "[gate67] dotnet10_kestrel_srv --client failed: 0x%x\n", wst_cli);
                dump_ffdc();
                if (!srv_done) {
                    kill(srv_pid, SIGKILL);
                    waitpid(srv_pid, &wst_srv, 0);
                }
                return 4;
            }
        } else if (p == srv_pid) {
            srv_done = 1;
            wst_srv = wst;
            if (!WIFEXITED(wst_srv) || WEXITSTATUS(wst_srv) != 0) {
                fprintf(stderr, "[gate67] dotnet10_kestrel_srv server failed: 0x%x\n", wst_srv);
                dump_ffdc();
                if (!cli_done) {
                    kill(cli_pid, SIGKILL);
                    waitpid(cli_pid, &wst_cli, 0);
                }
                return 5;
            }
        }
    }

    long live_after = -1;
    (void)read_live_pages(&live_after);
    printf("[gate67 @ core 0] live_before=%ld live_after=%ld\n", live_before, live_after);
    printf("[gate67 @ core 0] ALL GATE 67 CHECKS PASSED!\n");
    return 0;
}
"""


def compile_dotnet10_kestrel_srv() -> Path:
    project_dir = LANG_APPS_DIR / "dotnet10_kestrel_srv"
    pub_dir = Path("/tmp/dotnet10_kestrel_srv_pub")
    if pub_dir.exists():
        shutil.rmtree(pub_dir)
    t0 = time.monotonic()
    e2e.run_checked(
        [
            "dotnet", "publish",
            "-c", "Release",
            "-r", "linux-x64",
            "--self-contained", "true",
            "-p:PublishSingleFile=false",
            "-o", str(pub_dir),
        ],
        cwd=project_dir,
    )
    for req in ("dotnet10_kestrel_srv", "libcoreclr.so", "libclrjit.so"):
        if not (pub_dir / req).exists():
            raise RuntimeError(f"Expected published .NET 10 artifact missing: {pub_dir / req}")
    total_sz = sum(p.stat().st_size for p in pub_dir.rglob("*") if p.is_file())
    print(f"  [Gate 67] Published unmodified .NET 10 Kestrel self-contained app ({total_sz // (1024 * 1024)} MiB) in {time.monotonic() - t0:.2f}s")
    return pub_dir


def prepare_dotnet10_rootfs(
    svc_dotnet_root: Path,
    pub_dir: Path,
    tls_bundle: TlsBundle,
    cas_dir: Path | None = None,
) -> tuple[dict[str, Path], Path, dict | None]:
    libssl = Path("/usr/lib/libssl.so.3")
    libcrypto = Path("/usr/lib/libcrypto.so.3")
    for p in (libssl, libcrypto):
        if not p.exists():
            raise RuntimeError(f"Missing OpenSSL 3 library required by .NET 10: {p}")

    pub_sos = sorted(pub_dir.glob("*.so"))
    dotnet_libs, ld_linux_real, pack_info = build_wave2_rootfs(
        svc_dotnet_root,
        app_bins={
            "usr/lib/libssl.so.3": libssl,
            "usr/lib/libcrypto.so.3": libcrypto,
        },
        tls_bundle=tls_bundle,
        extra_dirs=("mnt/data",),
        extra_ldd_bins=[pub_dir / "dotnet10_kestrel_srv", *pub_sos],
        extra_trees={"app": pub_dir},
        cas_dir=cas_dir,
        entry="/app/dotnet10_kestrel_srv",
    )
    return dotnet_libs, ld_linux_real, pack_info


def test_gate67_dotnet10_kestrel(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 67] Booting unmodified .NET 10 (CoreCLR + RyuJIT + Server GC + ASP.NET Core Kestrel TLS 1.3 + ext4)...")
    g67_dir = tmpdir / "gate67_dotnet10"
    iso_root = g67_dir / "iso_root"
    boot_dir = iso_root / "boot"
    ext4_root = g67_dir / "ext4_root"
    svc_dotnet_root = ext4_root / "svc_dotnet"
    tls_dir = g67_dir / "tls"
    cas_dir = g67_dir / "lexcas"
    boot_dir.mkdir(parents=True, exist_ok=True)
    ext4_root.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    pub_dir = compile_dotnet10_kestrel_srv()
    tls_bundle = generate_tls13_bundle(tls_dir, common_name="localhost")
    dotnet_libs, ld_linux_real, pack_info = prepare_dotnet10_rootfs(
        svc_dotnet_root, pub_dir, tls_bundle, cas_dir=cas_dir
    )
    print(
        f"  [Gate 67] .NET 10 CoreCLR rootfs + OpenSSL 3 + TLS 1.3 CA bundle packaged via lexpack: "
        f"libs={sorted(dotnet_libs.keys())} manifest={pack_info['manifest_hash'][:12]}... "
        f"files={pack_info['files']} chunks={pack_info['total_chunks']}"
    )

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
        e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", ld_linux_real.read_bytes(), 0o755)
        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")

    launcher_c = g67_dir / "gate67_launcher.c"
    launcher_c.write_text(GATE67_LAUNCHER_C)
    launcher_elf = boot_dir / "gate67_launcher.elf"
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
        "    module_path: boot():/boot/gate67_launcher.elf\n"
        "    module_cmdline: gate67_launcher\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext4_img = g67_dir / "ext4_384m.img"
    build_ext4_image_from_dir(ext4_root, ext4_img, size_mb=384, label="gate67")

    iso_path = g67_dir / "kernel.iso"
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
        raise RuntimeError(f"Gate 67 QEMU timed out after 120s:\n{out_s}\n[qemu stderr]\n{err_s}") from exc
    elapsed = time.monotonic() - t0
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")

    if res.returncode != 33:
        raise RuntimeError(f"Gate 67 QEMU exited with {res.returncode} (expected 33)\n{log}")

    for marker in (
        "[core 0] LexellKernel booting (shared-nothing, 8 x 16 KiB stacks, 0 kworkers)",
        "[dotnet10_srv] listening http=127.0.0.1:8084 https=127.0.0.1:8447 runtime=.NET 10.",
        "[dotnet10_client] GATE67_DOTNET10_CLIENT_PASS total=1000 ok=1000 http=500 https_tls13=500 ext4_ops=50 server_gc=1",
        "[dotnet10_srv] clean shutdown",
        "[gate67 @ core 0] ALL GATE 67 CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing Gate 67 marker {marker!r}:\n{log}")

    pass_m = re.search(
        r"GATE67_DOTNET10_CLIENT_PASS\s+total=1000\s+ok=1000\s+http=500\s+https_tls13=500\s+"
        r"ext4_ops=50\s+server_gc=1\s+gen2=(\d+)\s+cpus=(\d+)",
        log,
    )
    if not pass_m:
        raise RuntimeError(f"Missing or malformed Gate 67 pass stats in log:\n{log}")
    gen2, cpus = (int(pass_m.group(i)) for i in range(1, 3))
    if gen2 < 1 or cpus < 4:
        raise RuntimeError(f"Gate 67 invariant failed: gen2={gen2} cpus={cpus}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 67 log:\n{log}")
    live_pages = int(tel_m.group(5))
    if live_pages > 64:
        raise RuntimeError(f"Gate 67 leaked physical frames! live_pages={live_pages}\n{log}")

    fsck_out = run_e2fsck(ext4_img, "Gate 67")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(f"  [Gate 67 e2fsck -fn] {fsck_out}")
    print(
        f"  PASS Gate 67 (Unmodified .NET 10 CoreCLR + RyuJIT + Server GC + ASP.NET Core Kestrel TLS 1.3 + ext4): "
        f"1000/1000 reqs (500 HTTP + 500 TLS 1.3), ext4_ops=50, gen2={gen2}, cpus={cpus}, "
        f"live_pages={live_pages}, e2fsck=0, elapsed={elapsed:.2f}s"
    )


GATES = {
    "64": test_gate64_rust_tokio_axum_rustls,
    "65a": test_gate65a_ruby_yjit_openssl,
    "65b": test_gate65b_python314_asyncio_sqlite,
    "65": test_gate65_ruby_and_python_lexcas,
    "66": test_gate66_openjdk21_hotspot,
    "67": test_gate67_dotnet10_kestrel,
}


def main() -> int:
    ap = argparse.ArgumentParser(description="LexellKernel Wave-2 Language & Ecosystem Gates")
    ap.add_argument("--gate", type=str, default=None, help="Specific gate to run (e.g. 64, 65a, 65b, 65, 66, 67)")
    args = ap.parse_args()

    if args.gate is not None:
        g = args.gate.strip().lower()
        if g not in GATES:
            print(f"ERROR: gate {args.gate} not implemented in test_languages.py (available: {sorted(GATES.keys())})", file=sys.stderr)
            return 2
        selected = [g]
    else:
        selected = ["64", "65a", "65b", "65", "66", "67"]

    with tempfile.TemporaryDirectory(prefix="lexell-lang-test-") as td:
        tmpdir = Path(td)
        kbuild = build_kernel_and_lexfsd(tmpdir)
        for gate_id in selected:
            GATES[gate_id](tmpdir, kbuild)
    return 0


if __name__ == "__main__":
    sys.exit(main())
