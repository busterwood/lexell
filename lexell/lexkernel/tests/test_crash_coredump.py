#!/usr/bin/env python3
"""Milestone 7 Gate: Live KVM /proc/crash capture, 8-frame RBP unwind & Ring-3 lexcored ET_CORE."""

from __future__ import annotations

import os
from pathlib import Path
import re
import shutil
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
QEMU = os.environ.get("QEMU") or "qemu-system-x86_64"
XORRISO = os.environ.get("XORRISO") or "xorriso"
LIMINE = os.environ.get("LIMINE") or "limine"
LIMINE_DIR = Path(os.environ.get("LIMINE_DIR") or "/usr/share/limine")
READELF = os.environ.get("READELF") or "readelf"

CRASH_TARGET_C = r"""
#include <stdint.h>

__attribute__((noinline)) static void level3(void) {
    volatile uint64_t *p = (volatile uint64_t *)0x0000123456780000ULL;
    (void)*p;
    __asm__ volatile("" ::: "memory");
}

__attribute__((noinline)) static void level2(void) {
    level3();
    __asm__ volatile("" ::: "memory");
}

__attribute__((noinline)) static void level1(void) {
    level2();
    __asm__ volatile("" ::: "memory");
}

int main(void) {
    level1();
    return 0;
}
"""

CRASH_GATE_TEST_C = r"""
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static int read_all_file(const char *path, char *buf, size_t cap) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        printf("[crash_gate] FAIL open %s errno=%d\n", path, errno);
        return -1;
    }
    size_t tot = 0;
    while (tot + 1 < cap) {
        ssize_t n = read(fd, buf + tot, cap - 1 - tot);
        if (n < 0) {
            if (errno == EINTR) continue;
            printf("[crash_gate] FAIL read %s errno=%d\n", path, errno);
            close(fd);
            return -1;
        }
        if (n == 0) break;
        tot += (size_t)n;
    }
    buf[tot] = '\0';
    close(fd);
    return (int)tot;
}

static uint64_t parse_hex_field(const char *line, const char *key) {
    const char *p = strstr(line, key);
    if (!p) return 0;
    p += strlen(key);
    return strtoull(p, NULL, 16);
}

static int parse_int_field(const char *line, const char *key) {
    const char *p = strstr(line, key);
    if (!p) return -1;
    p += strlen(key);
    return (int)strtol(p, NULL, 10);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    printf("[crash_gate] starting M7 /proc/crash + lexcored gate...\n");

    /* 1. Verify /proc lists "crash" and initially reports no crashes */
    DIR *dp = opendir("/proc");
    if (!dp) {
        printf("[crash_gate] FAIL opendir /proc errno=%d\n", errno);
        return 1;
    }
    int found_dirent = 0;
    struct dirent *de;
    while ((de = readdir(dp)) != NULL) {
        if (strcmp(de->d_name, "crash") == 0) {
            found_dirent = 1;
            break;
        }
    }
    closedir(dp);
    if (!found_dirent) {
        printf("[crash_gate] FAIL /proc missing crash dirent\n");
        return 2;
    }
    printf("[crash_gate] PASS: /proc lists crash entry\n");

    char buf[4096];
    int n0 = read_all_file("/proc/crash", buf, sizeof(buf));
    if (n0 < 0 || !strstr(buf, "(no crashes recorded)")) {
        printf("[crash_gate] FAIL initial /proc/crash unexpected: %s\n", buf);
        return 3;
    }
    printf("[crash_gate] PASS: initial /proc/crash empty banner\n");

    /* 2. Spawn deliberate SIGSEGV target (CR2=0x0000123456780000, 3-deep stack) */
    pid_t pid = fork();
    if (pid < 0) {
        printf("[crash_gate] FAIL fork errno=%d\n", errno);
        return 4;
    }
    if (pid == 0) {
        char *argv[] = { "/mnt/crash_target", NULL };
        execv("/mnt/crash_target", argv);
        _exit(127);
    }
    int st = 0;
    if (waitpid(pid, &st, 0) != pid) {
        printf("[crash_gate] FAIL waitpid errno=%d\n", errno);
        return 5;
    }
    if (!WIFSIGNALED(st) || WTERMSIG(st) != 11) {
        printf("[crash_gate] FAIL expected SIGSEGV(11), got st=0x%x signaled=%d sig=%d\n",
               st, WIFSIGNALED(st), WTERMSIG(st));
        return 6;
    }
    printf("[crash_gate] PASS: crash_target died with SIGSEGV(11)\n");

    /* 3. Read /proc/crash and validate registers, CR2, and >= 2 unwound frames */
    int n1 = read_all_file("/proc/crash", buf, sizeof(buf));
    if (n1 <= 0) {
        printf("[crash_gate] FAIL /proc/crash empty after crash\n");
        return 7;
    }
    printf("[crash_gate] /proc/crash:\n%s", buf);

    if (!strstr(buf, "sig=11")) {
        printf("[crash_gate] FAIL missing sig=11\n");
        return 8;
    }
    uint64_t cr2 = parse_hex_field(buf, "cr2=0x");
    uint64_t rip = parse_hex_field(buf, "rip=0x");
    uint64_t rsp = parse_hex_field(buf, "rsp=0x");
    uint64_t rbp = parse_hex_field(buf, "rbp=0x");
    int frames = parse_int_field(buf, "frames=");
    if (cr2 != 0x0000123456780000ULL) {
        printf("[crash_gate] FAIL unexpected cr2=0x%llx\n", (unsigned long long)cr2);
        return 9;
    }
    if (rip == 0 || rsp == 0 || rbp == 0) {
        printf("[crash_gate] FAIL zero register rip=0x%llx rsp=0x%llx rbp=0x%llx\n",
               (unsigned long long)rip, (unsigned long long)rsp, (unsigned long long)rbp);
        return 10;
    }
    if (frames < 2) {
        printf("[crash_gate] FAIL expected frames>=2, got %d\n", frames);
        return 11;
    }
    printf("[crash_gate] PASS: /proc/crash captured cr2=0x%llx frames=%d\n",
           (unsigned long long)cr2, frames);

    /* 4. Run Ring-3 lexcored to write ELF64 ET_CORE to /mnt/crash.core */
    pid_t cpid = fork();
    if (cpid < 0) {
        printf("[crash_gate] FAIL fork lexcored errno=%d\n", errno);
        return 12;
    }
    if (cpid == 0) {
        char *argv[] = {
            "/mnt/lexcored",
            "--in", "/proc/crash",
            "--out", "/mnt/crash.core",
            "--latest",
            NULL
        };
        execv("/mnt/lexcored", argv);
        _exit(127);
    }
    int cst = 0;
    if (waitpid(cpid, &cst, 0) != cpid || !WIFEXITED(cst) || WEXITSTATUS(cst) != 0) {
        printf("[crash_gate] FAIL lexcored exit cst=0x%x exited=%d code=%d\n",
               cst, WIFEXITED(cst), WEXITSTATUS(cst));
        return 13;
    }
    sync();
    printf("[crash_gate] PASS: lexcored wrote /mnt/crash.core (exit 0)\n");
    printf("[crash_gate] M7 CRASH & COREDUMP GATE PASS\n");
    return 0;
}
"""


def run_checked(cmd: list[str], *, cwd: Path | None = None, env: dict[str, str] | None = None,
                timeout: int = 180) -> subprocess.CompletedProcess[str]:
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


def run_boot(iso_path: Path, ext4_img: Path, smp: int = 2, mem_mb: int = 256, timeout: int = 60) -> tuple[int, str, float]:
    cmd = [
        QEMU, "-enable-kvm", "-cpu", "host",
        "-smp", str(smp), "-m", f"{mem_mb}M",
        "-display", "none", "-no-reboot",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-serial", "stdio",
        "-cdrom", str(iso_path),
        "-drive", f"file={ext4_img},format=raw,if=virtio",
    ]
    t0 = time.monotonic()
    res = subprocess.run(
        cmd,
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    elapsed = time.monotonic() - t0
    return res.returncode, res.stdout + res.stderr, elapsed


def check_live_pages(log: str) -> int:
    m = re.search(r"live_pages=(\d+)", log)
    if not m:
        print(log)
        raise RuntimeError("Missing live_pages= in serial log")
    lp = int(m.group(1))
    if lp != 22:
        print(log)
        raise RuntimeError(f"Expected live_pages=22, got {lp}")
    return lp


def verify_core_dump(core_path: Path) -> None:
    rh = run_checked([READELF, "-h", str(core_path)])
    if rh.stderr.strip():
        raise RuntimeError(f"readelf -h emitted warnings/errors:\n{rh.stderr}")
    for needle in ("Type:                              CORE", "Machine:                           Advanced Micro Devices X86-64"):
        if needle not in rh.stdout:
            raise RuntimeError(f"readelf -h missing {needle!r}:\n{rh.stdout}")

    rn = run_checked([READELF, "-n", str(core_path)])
    if rn.stderr.strip():
        raise RuntimeError(f"readelf -n emitted warnings/errors:\n{rn.stderr}")
    for needle in ("CORE", "NT_PRSTATUS", "NT_PRPSINFO", "LEXKERNEL"):
        if needle not in rn.stdout:
            raise RuntimeError(f"readelf -n missing {needle!r}:\n{rn.stdout}")

    # Independently parse ELF64 PT_NOTE payload to check binary field exactness
    data = core_path.read_bytes()
    if len(data) < 120 or data[:4] != b"\x7fELF":
        raise RuntimeError(f"Invalid ELF core size/magic: {len(data)}")
    e_type, e_machine = struct.unpack_from("<HH", data, 16)
    if e_type != 4 or e_machine != 62:
        raise RuntimeError(f"Bad ELF header e_type={e_type} e_machine={e_machine}")
    p_type, _p_flags, p_off, _p_va, _p_pa, p_filesz = struct.unpack_from("<IIQQQQ", data, 64)
    if p_type != 4 or p_off + p_filesz > len(data):
        raise RuntimeError(f"Bad PT_NOTE p_type={p_type} off={p_off} filesz={p_filesz}")

    saw_prstatus = False
    saw_prpsinfo = False
    saw_bt = False
    pos = p_off
    end = p_off + p_filesz
    while pos + 12 <= end:
        namesz, descsz, ntype = struct.unpack_from("<III", data, pos)
        pos += 12
        name = data[pos:pos + namesz].rstrip(b"\0").decode("ascii", errors="replace")
        pos += (namesz + 3) & ~3
        desc = data[pos:pos + descsz]
        pos += (descsz + 3) & ~3
        if name == "CORE" and ntype == 1:
            if len(desc) != 336:
                raise RuntimeError(f"NT_PRSTATUS size {len(desc)} != 336")
            si_signo, = struct.unpack_from("<I", desc, 0)
            cs_reg, = struct.unpack_from("<Q", desc, 112 + 17 * 8)
            ss_reg, = struct.unpack_from("<Q", desc, 112 + 20 * 8)
            if si_signo != 11 or cs_reg != 0x33 or ss_reg != 0x2b:
                raise RuntimeError(f"NT_PRSTATUS bad fields: sig={si_signo} cs={cs_reg:#x} ss={ss_reg:#x}")
            saw_prstatus = True
        elif name == "CORE" and ntype == 3:
            if len(desc) != 136:
                raise RuntimeError(f"NT_PRPSINFO size {len(desc)} != 136")
            saw_prpsinfo = True
        elif name == "LEXKERNEL" and ntype == 0x4c584254:
            if len(desc) != 80:
                raise RuntimeError(f"NT_LEXKERNEL_BT size {len(desc)} != 80")
            cr2, frame_count = struct.unpack_from("<QQ", desc, 0)
            if cr2 != 0x0000123456780000 or frame_count < 2:
                raise RuntimeError(f"NT_LEXKERNEL_BT bad fields: cr2={cr2:#x} frames={frame_count}")
            saw_bt = True

    if not (saw_prstatus and saw_prpsinfo and saw_bt):
        raise RuntimeError(f"Missing notes: prstatus={saw_prstatus} prpsinfo={saw_prpsinfo} bt={saw_bt}")

    print("--- readelf -h (snippet) ---")
    for ln in rh.stdout.splitlines():
        if any(k in ln for k in ("Class:", "Type:", "Machine:", "Number of program headers:")):
            print("  " + ln.strip())
    print("--- readelf -n ---")
    for ln in rn.stdout.splitlines():
        if ln.strip():
            print("  " + ln)


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexkernel_m7_crash_") as td:
        tmpdir = Path(td)
        kbuild = tmpdir / "kbuild"
        print("[M7] Building kernel.elf (full profile)...")
        run_checked(
            ["bash", str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
            env={"BUILD_DIR": str(kbuild), "LEXELLC": str(LXLC), "LXL_LIB": str(LXL_LIB)},
            timeout=240,
        )
        kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"

        print("[M7] Building lexfsd.elf, lexcored, crash_target, and crash_gate_test...")
        lexfsd_elf = tmpdir / "lexfsd.elf"
        run_checked([MUSL_GCC, "-static", "-O2", str(KERNEL_POC / "userspace" / "lexfsd.c"), "-o", str(lexfsd_elf)])

        rootfs = tmpdir / "rootfs"
        rootfs.mkdir(parents=True, exist_ok=True)
        lexcored_bin = rootfs / "lexcored"
        run_checked(
            [str(LXLC), str(REPO_ROOT / "lexell" / "cmd" / "lexcored.lxl"), "--native", "-O", "-L", str(LXL_LIB), "-o", str(lexcored_bin)],
            env={"LXL_LIB": str(LXL_LIB)},
        )
        os.chmod(lexcored_bin, 0o755)

        crash_c = tmpdir / "crash_target.c"
        crash_c.write_text(CRASH_TARGET_C)
        crash_bin = rootfs / "crash_target"
        run_checked([MUSL_GCC, "-static", "-O1", "-fno-omit-frame-pointer", "-Wall", "-Wextra", str(crash_c), "-o", str(crash_bin)])
        os.chmod(crash_bin, 0o755)

        gate_c = tmpdir / "crash_gate_test.c"
        gate_c.write_text(CRASH_GATE_TEST_C)
        boot_dir = tmpdir / "iso_root" / "boot"
        boot_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(kernel_elf, boot_dir / "kernel.elf")
        shutil.copy2(lexfsd_elf, boot_dir / "lexfsd.elf")
        run_checked([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", str(gate_c), "-o", str(boot_dir / "crash_gate_test.elf")])

        (boot_dir / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexfsd.elf\n"
            "    module_cmdline: lexfsd\n"
            "    module_path: boot():/boot/crash_gate_test.elf\n"
            "    module_cmdline: crash_gate_test\n"
        )

        ext4_img = tmpdir / "m7_ext4.img"
        run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lexm7", "-d", str(rootfs), str(ext4_img), "32M"])

        iso_path = tmpdir / "m7.iso"
        build_limine_iso(tmpdir / "iso_root", iso_path)

        print("[M7] Booting LexKernel on QEMU/KVM (-smp 2, -m 256M)...")
        rc, log, elapsed = run_boot(iso_path, ext4_img, smp=2, mem_mb=256, timeout=60)
        required = [
            "[crash_gate] PASS: /proc lists crash entry",
            "[crash_gate] PASS: initial /proc/crash empty banner",
            "[crash_gate] PASS: crash_target died with SIGSEGV(11)",
            "[crash_gate] PASS: /proc/crash captured cr2=0x123456780000",
            "[crash_gate] PASS: lexcored wrote /mnt/crash.core (exit 0)",
            "[crash_gate] M7 CRASH & COREDUMP GATE PASS",
            "[core 0] process exited cleanly with status 0",
        ]
        missing = [r for r in required if r not in log]
        if rc != 33 or missing:
            print(log)
            raise RuntimeError(f"M7 crash coredump gate failed (rc={rc}, missing={missing})")

        lp = check_live_pages(log)
        run_checked(["e2fsck", "-fn", str(ext4_img)])

        core_out = tmpdir / "crash.core"
        run_checked(["debugfs", "-R", f"dump /crash.core {core_out}", str(ext4_img)])
        verify_core_dump(core_out)

        print(f"PASS: M7 crash capture & lexcored ET_CORE verified ({elapsed:.2f}s, live_pages={lp}, e2fsck=0, core={core_out.stat().st_size}B)")
        for ln in log.splitlines():
            if ln.startswith("[crash_gate] /proc/crash:") or ln.startswith("crash seq="):
                print("  " + ln)
    return 0


if __name__ == "__main__":
    sys.exit(main())
