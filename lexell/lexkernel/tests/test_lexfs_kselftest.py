#!/usr/bin/env python3
"""Phase 2 LexFS Core v1 Upstream Linux kselftest & musl libc-test Conformance Gate.

Executes all 33 filesystem, directory-tree, metadata, `openat2`, `fchmodat2`,
`exec`, `filelock`, and `libc-test` FS conformance cases from
`test_linux_kselftest.py` (the exact same 33-suite matrix used by Btrfs and ext4)
against `--fs lexfs --fsck` via `scripts/lexkernel-run`:
  - Every guest binary and its dynamic shared libraries are staged onto an
    AES-256-GCM + ML-DSA-87 + ML-KEM-1024 encrypted LexFS Core v1 disk and
    mounted directly on `/mnt` by pure-Lexell `lexfsd_native.elf` (`mod3`).
  - After EVERY guest run, independent clean-room `lexfs-verify` MUST exit 0
    (`--fsck`, `rc != 123`).
  - All 27 `gate=True` conformance tests must pass with 0 failures (`rc in (0, 4)`),
    and all 6 `gate=False` upstream diagnostic suites must meet or exceed the
    exact subtest pass counts established on `ext4` and `btrfs`.

Usage:
  python3 lexell/lexkernel/tests/test_lexfs_kselftest.py [--only NAME]... [--no-kvm] [-v]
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
import test_btrfs_kselftest as bksft  # noqa: E402


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Run all 33 Linux kselftest & libc-test FS conformance suites on LexFS (--fs lexfs --fsck)."
    )
    parser.add_argument("--only", action="append", default=[], help="Run only named test(s)")
    parser.add_argument("--no-kvm", action="store_true", help="Pass --no-kvm to lexkernel-run")
    parser.add_argument("-v", "--verbose", action="store_true", help="Print full guest output per test")
    args = parser.parse_args(argv)

    if not ksft.LEXKERNEL_RUN.is_file():
        print(f"ERROR: lexkernel-run not found at {ksft.LEXKERNEL_RUN}", file=sys.stderr)
        return 2

    cases_by_name = {c.name: c for c in ksft.CASES}
    selected = [cases_by_name[name] for name in bksft.BTRFS_FS_CASE_NAMES]

    if args.only:
        wanted = set(args.only)
        unknown = wanted - set(bksft.BTRFS_FS_CASE_NAMES)
        if unknown:
            print(f"ERROR: unknown LexFS kselftest case(s): {', '.join(sorted(unknown))}", file=sys.stderr)
            return 2
        selected = [c for c in selected if c.name in wanted]

    t_start = time.monotonic()
    summaries: list[ksft.RunSummary] = []

    with tempfile.TemporaryDirectory(prefix="lexell-lexfs-kselftest-") as td:
        build_dir = Path(td)
        print(f"[lexfs-kselftest] Compiling {len(selected)} Linux FS conformance binaries...")
        compiled: list[tuple[ksft.KselftestCase, Path]] = []
        for case in selected:
            bin_path = ksft.compile_case(case, build_dir)
            compiled.append((case, bin_path))

        print(f"[lexfs-kselftest] Executing {len(compiled)} cases on LexFS (`lexkernel-run --fs lexfs --fsck`)...")
        for case, bin_path in compiled:
            s = ksft.run_case(
                case,
                bin_path,
                build_dir,
                no_kvm=args.no_kvm,
                fs_type="lexfs",
                fsck=True,
            )
            summaries.append(s)

            min_diag = bksft.DIAGNOSTIC_MIN_PASSED.get(case.name, 0)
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
                status = "PASS-DIAG" if s.passed >= min_diag else "FAIL-DIAG"

            fsck_lbl = "FAIL" if s.rc == 123 else "OK"
            enosys_str = f" -ENOSYS={','.join(s.enosys)}" if s.enosys else ""
            print(
                f"  [{status:10s}] {case.name:24s} rc={s.rc:<3d} "
                f"pass={s.passed} skip={s.skipped} fail={s.failed} "
                f"lexfs-verify={fsck_lbl} ({s.elapsed:.1f}s){enosys_str}"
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
            min_diag = bksft.DIAGNOSTIC_MIN_PASSED.get(s.case.name, 0)
            if s.passed >= min_diag:
                diag_ok += 1
            else:
                hard_errors += 1

    total_el = time.monotonic() - t_start
    print("\nSummary:")
    print(
        f"  lexfs_gate_ok={gate_ok}/{gate_total}, "
        f"lexfs_diag_parity_ok={diag_ok}/{diag_total}, "
        f"lexfs_verify_ok={len(summaries) - fsck_failures}/{len(summaries)}, "
        f"hard_errors={hard_errors}, elapsed={total_el:.1f}s"
    )
    return 0 if hard_errors == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
