#!/usr/bin/env python3
"""Wave 1 Btrfs Upstream Linux kselftest & musl libc-test Conformance Gate.

Executes all 33 filesystem, directory-tree, metadata, `openat2`, `fchmodat2`,
`exec`, `filelock`, and `libc-test` FS conformance cases from
`test_linux_kselftest.py` against `--fs btrfs --fsck` via `scripts/lexkernel-run`:
  - Every guest binary and its dynamic shared libraries are staged onto a
    Zstd-compressed Btrfs root disk (`mkfs.btrfs --compress zstd -r ...`) and
    mounted directly on `/mnt` by pure-Lexell `lexbtrfsd.elf` (`mod3`).
  - After EVERY guest run, `/usr/bin/btrfs check --readonly <rootfs.btrfs>`
    must exit 0 (`--fsck`, `rc != 123`).
  - All 27 `gate=True` conformance tests must pass with 0 failures (`rc in (0, 4)`),
    and all 6 `gate=False` upstream diagnostic suites must meet or exceed the
    exact subtest pass counts established on `ext4` (while passing `btrfs check`).

Usage:
  python3 lexell/lexkernel/tests/test_btrfs_kselftest.py [--only NAME]... [--no-kvm] [-v]
"""

from __future__ import annotations

import argparse
from pathlib import Path
import sys
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

import test_linux_kselftest as ksft  # noqa: E402

BTRFS_FS_CASE_NAMES: tuple[str, ...] = (
    # Exec & dynamic/static ELF loader off Zstd-compressed Btrfs
    "exec_recursion_depth",
    "exec_execveat",
    "exec_non_regular",
    "exec_execve_basic",
    # Open, openat2, access, stat, statx
    "open_o_creat_o_dir",
    "openat2_emptypath",
    "openat2_test",
    "openat2_resolve",
    "open_creat_close",
    "access_faccessat",
    "stat_statx",
    "libc_test_stat",
    # File I/O, vectored I/O, lseek (SEEK_DATA/SEEK_HOLE/>=4GiB), sendfile/copy_file_range, fallocate, sync
    "fs_io_read_write",
    "fs_io_vectored",
    "fs_io_lseek",
    "fs_io_sendfile_copy",
    "fs_io_trunc_falloc",
    "fs_io_sync_fadvise",
    "libc_test_fdopen",
    "libc_test_lseek_large",
    # Permissions, umask, timestamps, statfs/statvfs, xattrs, directory tree, renameat2, links
    "fchmodat2_test",
    "libc_test_utime",
    "libc_test_statvfs",
    "fs_tree_cwd_chroot",
    "fs_tree_dir_getdents",
    "fs_tree_rename",
    "fs_tree_links",
    "fs_tree_perm_umask",
    "fs_tree_timestamps",
    "fs_tree_statfs_xattr",
    # File locking (flock, POSIX fcntl F_SETLK/F_SETLKW/F_GETLK, OFD lock probe)
    "filelock_ofdlocks",
    "libc_test_fcntl",
    "mux_fd_fcntl_flock",
)

# Minimum subtest pass baseline for upstream diagnostic (`gate=False`) cases
# whose remaining failures are non-FS Ring-0/VFS items (e.g. missing /bin/bash,
# unshare(CLONE_NEWNS), VFS /tmp hardlinks, synthetic /sys/fs/cgroup, F_OFD_SETLK).
DIAGNOSTIC_MIN_PASSED: dict[str, int] = {
    "exec_execveat": 38,
    "exec_non_regular": 5,
    "open_o_creat_o_dir": 15,
    "openat2_resolve": 0,
    "fs_tree_links": 7,
    "filelock_ofdlocks": 0,
}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Run all 33 Linux kselftest & libc-test FS conformance suites on Btrfs (--fs btrfs --fsck)."
    )
    parser.add_argument("--only", action="append", default=[], help="Run only named test(s)")
    parser.add_argument("--no-kvm", action="store_true", help="Pass --no-kvm to lexkernel-run")
    parser.add_argument("-v", "--verbose", action="store_true", help="Print full guest output per test")
    args = parser.parse_args(argv)

    if not ksft.LEXKERNEL_RUN.is_file():
        print(f"ERROR: lexkernel-run not found at {ksft.LEXKERNEL_RUN}", file=sys.stderr)
        return 2

    cases_by_name = {c.name: c for c in ksft.CASES}
    selected = [cases_by_name[name] for name in BTRFS_FS_CASE_NAMES]

    if args.only:
        wanted = set(args.only)
        unknown = wanted - set(BTRFS_FS_CASE_NAMES)
        if unknown:
            print(f"ERROR: unknown Btrfs FS kselftest case(s): {', '.join(sorted(unknown))}", file=sys.stderr)
            return 2
        selected = [c for c in selected if c.name in wanted]

    t_start = time.monotonic()
    summaries: list[ksft.RunSummary] = []

    with tempfile.TemporaryDirectory(prefix="lexell-btrfs-kselftest-") as td:
        build_dir = Path(td)
        print(f"[btrfs-kselftest] Compiling {len(selected)} Linux FS conformance binaries...")
        compiled: list[tuple[ksft.KselftestCase, Path]] = []
        for case in selected:
            bin_path = ksft.compile_case(case, build_dir)
            compiled.append((case, bin_path))
            print(f"  COMPILED {case.name} ({case.compiler})")

        print(f"\n[btrfs-kselftest] Executing {len(compiled)} cases on Btrfs (`lexkernel-run --fs btrfs --fsck`)...")
        for case, bin_path in compiled:
            s = ksft.run_case(
                case,
                bin_path,
                build_dir,
                no_kvm=args.no_kvm,
                fs_type="btrfs",
                fsck=True,
            )
            summaries.append(s)

            min_diag = DIAGNOSTIC_MIN_PASSED.get(case.name, 0)
            if s.rc == 124:
                status = "TIMEOUT"
            elif s.rc == 123:
                status = "FSCK-FAIL"
            elif case.gate:
                if s.rc == ksft.KSFT_SKIP and s.failed == 0:
                    status = "SKIP"
                elif s.failed == 0 and s.rc == ksft.KSFT_PASS:
                    status = "PASS"
                else:
                    status = "FAIL"
            else:
                if s.passed >= min_diag:
                    status = "PASS-DIAG"
                else:
                    status = "FAIL-DIAG"

            enosys_str = f" -ENOSYS={','.join(s.enosys)}" if s.enosys else ""
            print(
                f"  [{status:10s}] {case.name:24s} rc={s.rc:<3d} "
                f"pass={s.passed} skip={s.skipped} fail={s.failed} "
                f"fsck=OK ({s.elapsed:.1f}s){enosys_str}"
                if s.rc != 123
                else f"  [{status:10s}] {case.name:24s} rc={s.rc:<3d} "
                     f"pass={s.passed} skip={s.skipped} fail={s.failed} "
                     f"fsck=FAIL ({s.elapsed:.1f}s){enosys_str}"
            )
            if status in ("FAIL", "FAIL-DIAG", "FSCK-FAIL", "TIMEOUT"):
                if s.bailout:
                    print(f"               {s.bailout}")
                for fl in s.failures[:8]:
                    print(f"               {fl}")
                if s.rc == 123 or not s.failures:
                    for line in s.raw_output.splitlines()[-25:]:
                        print(f"    | {line}")
            elif args.verbose:
                for line in s.raw_output.splitlines():
                    print(f"    | {line}")

    hard_errors = 0
    fsck_failures = 0
    gate_ok = 0
    gate_total = sum(1 for s in summaries if s.case.gate)
    diag_ok = 0
    diag_total = sum(1 for s in summaries if not s.case.gate)

    for s in summaries:
        if s.rc == 123:
            fsck_failures += 1
            hard_errors += 1
            continue
        if s.rc == 124:
            hard_errors += 1
            continue
        if s.case.gate:
            if s.failed == 0 and s.rc in (ksft.KSFT_PASS, ksft.KSFT_SKIP):
                gate_ok += 1
            else:
                hard_errors += 1
        else:
            min_diag = DIAGNOSTIC_MIN_PASSED.get(s.case.name, 0)
            if s.passed >= min_diag:
                diag_ok += 1
            else:
                hard_errors += 1

    total_el = time.monotonic() - t_start
    print("\nSummary:")
    print(
        f"  btrfs_gate_ok={gate_ok}/{gate_total}, "
        f"btrfs_diag_parity_ok={diag_ok}/{diag_total}, "
        f"btrfs_fsck_ok={len(summaries) - fsck_failures}/{len(summaries)}, "
        f"hard_errors={hard_errors}, elapsed={total_el:.1f}s"
    )
    return 0 if hard_errors == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
