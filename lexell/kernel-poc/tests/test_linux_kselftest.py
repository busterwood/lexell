#!/usr/bin/env python3
"""Upstream Linux kselftest runner (Batch 1 + Batch 2) for LexKernel.

Compiles unmodified upstream Linux tools/testing/selftests C tests under
tests/kselftest/ and executes them inside LexKernel via scripts/lexkernel-run
(QEMU/KVM).

Usage:
  python3 tests/test_linux_kselftest.py [--only NAME]... [--strict] [--no-kvm]
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass, field
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
KERNEL_POC = TESTS_DIR.parent
KSELFTEST_DIR = TESTS_DIR / "kselftest"
LEXKERNEL_RUN = KERNEL_POC / "scripts" / "lexkernel-run"

MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
GCC = os.environ.get("CC") or "gcc"

KSFT_PASS = 0
KSFT_FAIL = 1
KSFT_XFAIL = 2
KSFT_XPASS = 3
KSFT_SKIP = 4


@dataclass(frozen=True)
class KselftestCase:
    name: str
    sources: tuple[str, ...]
    compiler: str = "gcc"
    cflags: tuple[str, ...] = ()
    args: tuple[str, ...] = ()
    timeout: float = 45.0
    gate: bool = True
    note: str = ""


CASES: tuple[KselftestCase, ...] = (
    KselftestCase(
        name="futex_wait",
        sources=("futex/functional/futex_wait.c",),
        compiler="gcc",
        cflags=("-D_GNU_SOURCE", "-pthread", "-Ifutex/include"),
        gate=True,
        note="3/3 private & shared anon/file futex wait/wake",
    ),
    KselftestCase(
        name="futex_wait_wouldblock",
        sources=("futex/functional/futex_wait_wouldblock.c",),
        compiler="gcc",
        cflags=("-D_GNU_SOURCE", "-Ifutex/include"),
        gate=True,
        note="futex_wait returns EWOULDBLOCK; futex_waitv skips on -ENOSYS (449)",
    ),
    KselftestCase(
        name="futex_requeue",
        sources=("futex/functional/futex_requeue.c",),
        compiler="gcc",
        cflags=("-D_GNU_SOURCE", "-pthread", "-Ifutex/include"),
        gate=True,
        note="2/2 requeue_single + requeue_multiple",
    ),
    KselftestCase(
        name="timers_threadtest",
        sources=("timers/threadtest.c",),
        compiler="musl-gcc",
        cflags=("-static", "-pthread"),
        args=("-t", "2", "-n", "5"),
        gate=True,
        note="5-thread monotonic clock consistency over 2s (musl static)",
    ),
    KselftestCase(
        name="mm_mremap_test",
        sources=("mm/mremap_test.c", "mm/vm_util.c"),
        compiler="gcc",
        cflags=("-Imm",),
        gate=True,
        note="Cleanly exits KSFT_SKIP (4) when /proc/sys/vm/mmap_min_addr is absent",
    ),
    KselftestCase(
        name="core_close_range",
        sources=("core/close_range_test.c",),
        compiler="gcc",
        cflags=("-isystem", "include/uapi", "-Iclone3"),
        timeout=120.0,
        gate=False,
        note="8 pass, 12 skip (CLOSE_RANGE_EXCEPT/CLOEXEC_ONLY); 2 fail (syzbot cloexec, F_CREATED_QUERY)",
    ),
    KselftestCase(
        name="clone3",
        sources=("clone3/clone3.c",),
        compiler="gcc",
        cflags=("-Iclone3",),
        gate=False,
        note="Bails out in test_clone3_supported(): LexKernel clone3 accepts exit_signal=-1 instead of -EINVAL",
    ),
    KselftestCase(
        name="memfd_test",
        sources=("memfd/memfd_test.c", "memfd/common.c"),
        compiler="gcc",
        cflags=("-Imemfd",),
        gate=False,
        note="Aborts in test_create(): accepts >249B name & MFD_EXEC|MFD_NOEXEC_SEAL; also lacks /proc/self/fd",
    ),
    KselftestCase(
        name="mm_map_fixed_noreplace",
        sources=("mm/map_fixed_noreplace.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="Bails out at test 3: LexKernel mmap ignores MAP_FIXED_NOREPLACE and relocates address",
    ),
    KselftestCase(
        name="futex_wait_timeout",
        sources=("futex/functional/futex_wait_timeout.c",),
        compiler="gcc",
        cflags=("-D_GNU_SOURCE", "-pthread", "-Ifutex/include"),
        gate=False,
        note="wait_bitset passes; requeue_pi & waitv skip (-ENOSYS); lock_pi fails",
    ),
    # --- Batch 2: seccomp, signals, timers, rseq, x86, mm ---
    KselftestCase(
        name="signal_sas",
        sources=("signal/sas.c",),
        compiler="gcc",
        cflags=(),
        gate=True,
        note="Initial sigaltstack SS_DISABLE passes; SS_AUTODISARM returns -EINVAL and skips cleanly",
    ),
    KselftestCase(
        name="signal_mangle_uc_sigmask",
        sources=("signal/mangle_uc_sigmask.c",),
        compiler="gcc",
        cflags=(),
        gate=True,
        note="7/7 uc_sigmask mangling, rt_sigreturn mask restore, SA_SIGINFO & signal non-queueing",
    ),
    KselftestCase(
        name="timers_inconsistency_check",
        sources=("timers/inconsistency-check.c",),
        compiler="gcc",
        cflags=("-lrt",),
        args=("-t", "1"),
        gate=True,
        note="11/12 clocks monotonic/consistent over 1s; CLOCK_HWSPECIFIC (10) skips cleanly",
    ),
    KselftestCase(
        name="x86_sigaltstack",
        sources=("x86/sigaltstack.c",),
        compiler="gcc",
        cflags=(),
        gate=True,
        note="SA_ONSTACK SIGALRM delivery on alternate signal stack",
    ),
    KselftestCase(
        name="x86_nx_stack",
        sources=("x86/nx_stack.c",),
        compiler="gcc",
        cflags=("-Wl,-z,noexecstack",),
        gate=True,
        note="All userspace stack pages enforce NX (SIGSEGV on INT3-filled stack)",
    ),
    KselftestCase(
        name="mm_on_fault_limit",
        sources=("mm/on-fault-limit.c",),
        compiler="gcc",
        cflags=(),
        gate=True,
        note="Cleanly reports KSFT_SKIP when running as root (uid=0)",
    ),
    KselftestCase(
        name="seccomp_bpf",
        sources=("seccomp/seccomp_bpf.c",),
        compiler="gcc",
        cflags=("-Wl,-no-as-needed", "-lpthread", "-lcap", "-lgcc_s"),
        args=(
            "-T", "get_metadata",
            "-T", "user_notification_filter_empty",
            "-T", "user_ioctl_notification_filter_empty",
            "-T", "user_notification_filter_empty_threaded",
            "-T", "user_notification_addfd",
            "-T", "user_notification_addfd_opath",
            "-T", "user_notification_addfd_rlimit",
            "-T", "user_notification_addfd_send_interrupted",
            "-T", "user_notification_sync",
            "-T", "user_notification_fifo",
            "-T", "user_notification_restart_requires_listener",
            "-T", "user_notification_wait_killable_pre_notification",
            "-T", "user_notification_wait_killable",
            "-T", "user_notification_wait_killable_fatal",
            "-T", "user_notification_wait_killable_after_reply",
            "-F", "TRACE_poke",
            "-F", "TRACE_syscall",
            "-F", "O_SUSPEND_SECCOMP",
            "-F", "notification_restart",
            "-F", "UPROBE",
        ),
        timeout=60.0,
        gate=False,
        note="39 pass, 1 skip (kcmp -ENOSYS), 27 fail (strict SIGSYS vs SIGKILL, 4096-insn limit, KILL_thread, TRAP siginfo, precedence, TSYNC, ptrace/user_notif); excludes hanging ptrace/user_notif/uprobe subsets",
    ),
    KselftestCase(
        name="timers_posix_timers",
        sources=("timers/posix_timers.c",),
        compiler="gcc",
        cflags=("-lpthread", "-lrt"),
        gate=False,
        note="Bails out in check_timer_create_exact(): prctl(PR_GET_TIMERSLACK) / timer_create unsupported",
    ),
    KselftestCase(
        name="rseq_basic_test",
        sources=("rseq/basic_test.c", "rseq/rseq.c"),
        compiler="gcc",
        cflags=("-Irseq", "-Iinclude/tools", "-lpthread", "-ldl"),
        gate=False,
        note="Fails rseq_register_current_thread(): SYS_RSEQ (334) returns -ENOSYS",
    ),
    KselftestCase(
        name="x86_syscall_nt",
        sources=("x86/syscall_nt.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="NT, AC, NT|AC pass; crashes with SIGSEGV (sig=11) instead of SIGTRAP on #DB (vec=1) when TF is set",
    ),
    KselftestCase(
        name="mm_mremap_dontunmap",
        sources=("mm/mremap_dontunmap.c", "mm/vm_util.c"),
        compiler="gcc",
        cflags=("-Imm",),
        gate=False,
        note="Bails out in mremap_dontunmap_simple: source mapping retains old data instead of zero-filled PTEs",
    ),
    KselftestCase(
        name="mm_va_high_addr_switch",
        sources=("mm/va_high_addr_switch.c", "mm/vm_util.c"),
        compiler="gcc",
        cflags=("-Imm",),
        gate=False,
        note="13 pass, 3 fail: mmap(..., MAP_FIXED) at >=128 TiB (ADDR_MARK_128TB / HIGH_ADDR_128TB) fails",
    ),
)


@dataclass
class RunSummary:
    case: KselftestCase
    rc: int
    elapsed: float
    passed: int = 0
    failed: int = 0
    skipped: int = 0
    enosys: list[str] = field(default_factory=list)
    failures: list[str] = field(default_factory=list)
    bailout: str = ""
    raw_output: str = ""


def compile_case(case: KselftestCase, out_dir: Path) -> Path:
    compiler = MUSL_GCC if case.compiler == "musl-gcc" else GCC
    if not shutil.which(compiler):
        raise RuntimeError(f"Required compiler not found in PATH: {compiler}")

    out_bin = out_dir / case.name
    cmd: list[str] = [compiler, "-O2", "-I", str(KSELFTEST_DIR)]
    libs: list[str] = []
    i = 0
    while i < len(case.cflags):
        flag = case.cflags[i]
        if flag == "-isystem" and i + 1 < len(case.cflags):
            cmd.extend(["-isystem", str(KSELFTEST_DIR / case.cflags[i + 1])])
            i += 2
            continue
        if flag.startswith("-I") and len(flag) > 2:
            inc = flag[2:]
            cmd.append(f"-I{KSELFTEST_DIR / inc}")
            i += 1
            continue
        if flag.startswith("-l"):
            libs.append(flag)
            i += 1
            continue
        cmd.append(flag)
        i += 1

    for src in case.sources:
        cmd.append(str(KSELFTEST_DIR / src))
    cmd.extend(libs)
    cmd.extend(["-o", str(out_bin)])

    res = subprocess.run(
        cmd,
        cwd=KSELFTEST_DIR,
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode != 0:
        raise RuntimeError(
            f"Compile failed for {case.name} ({' '.join(cmd)}):\n{res.stdout}{res.stderr}"
        )
    return out_bin


def parse_output(case: KselftestCase, rc: int, elapsed: float, output: str) -> RunSummary:
    summary = RunSummary(case=case, rc=rc, elapsed=elapsed, raw_output=output)
    enosys_seen: set[str] = set()

    for line in output.splitlines():
        m_en = re.search(r"-ENOSYS\s+sysno=(\d+)", line)
        if m_en and m_en.group(1) != "162":  # Ignore lexrun_init's sync() on exit.
            sysno = m_en.group(1)
            if sysno not in enosys_seen:
                enosys_seen.add(sysno)
                summary.enosys.append(sysno)

        if line.startswith("Bail out!"):
            summary.bailout = line.strip()

        if re.match(r"^ok\s+\d+\b", line):
            if "# SKIP" in line:
                summary.skipped += 1
            else:
                summary.passed += 1
        elif re.match(r"^not ok\s+\d+\b", line):
            summary.failed += 1
            summary.failures.append(line.strip())

    m_tot = re.search(
        r"^# Totals:\s+pass:(\d+)\s+fail:(\d+)\s+xfail:(\d+)\s+xpass:(\d+)\s+skip:(\d+)\s+error:(\d+)",
        output,
        re.MULTILINE,
    )
    if m_tot:
        t_pass, t_fail, t_xfail, t_xpass, t_skip, t_err = (int(x) for x in m_tot.groups())
        # Prefer explicit Totals when present and non-empty (some harness tests omit # Totals).
        if (t_pass + t_fail + t_skip + t_err) > 0:
            summary.passed = t_pass
            summary.failed = t_fail + t_err
            summary.skipped = t_skip

    # Special cases without standard TAP ok/not ok lines:
    if case.name == "timers_threadtest" and "[OK]" in output and rc == 0:
        summary.passed = 1
    elif case.name == "mm_mremap_test" and rc == KSFT_SKIP:
        summary.skipped = 1
    elif case.name == "x86_sigaltstack":
        summary.passed = sum(1 for l in output.splitlines() if l.startswith("[OK]"))
        summary.failed = sum(1 for l in output.splitlines() if l.startswith("[FAIL]"))
    elif case.name == "x86_nx_stack":
        summary.passed = sum(1 for l in output.splitlines() if re.match(r"^PASS\b", l))
    elif case.name == "x86_syscall_nt":
        summary.passed = sum(1 for l in output.splitlines() if l.startswith("[OK]"))
        summary.failed = sum(1 for l in output.splitlines() if l.startswith("[FAIL]"))
    elif case.name == "mm_va_high_addr_switch":
        summary.passed = sum(1 for l in output.splitlines() if l.endswith(" - OK"))
        for l in output.splitlines():
            if l.endswith(" - FAILED"):
                summary.failed += 1
                summary.failures.append(l.strip())

    if summary.bailout and summary.failed == 0:
        summary.failed = 1
    elif rc not in (KSFT_PASS, KSFT_SKIP) and summary.failed == 0:
        summary.failed = 1

    return summary


def run_case(case: KselftestCase, bin_path: Path, *, no_kvm: bool) -> RunSummary:
    cmd = [sys.executable, str(LEXKERNEL_RUN), "--timeout", str(case.timeout)]
    if no_kvm:
        cmd.append("--no-kvm")
    cmd.append(str(bin_path))
    cmd.extend(case.args)

    env = os.environ.copy()
    env.setdefault("LEXKERNEL_CACHE_DIR", "/tmp/lexkernel-cache-kselftest")

    t0 = time.monotonic()
    res = subprocess.run(
        cmd,
        cwd=KERNEL_POC,
        env=env,
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=case.timeout + 60.0,
        check=False,
    )
    elapsed = time.monotonic() - t0
    combined = (res.stdout or "") + ("\n" + res.stderr if res.stderr else "")
    return parse_output(case, res.returncode, elapsed, combined)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Run upstream Linux kselftests (Batch 1 + 2) on LexKernel.")
    parser.add_argument("--only", action="append", default=[], help="Run only named test(s)")
    parser.add_argument("--strict", action="store_true",
                        help="Fail if any diagnostic/bug-finding upstream test fails")
    parser.add_argument("--no-kvm", action="store_true", help="Pass --no-kvm to lexkernel-run")
    parser.add_argument("-v", "--verbose", action="store_true", help="Print full guest output per test")
    args = parser.parse_args(argv)

    if not LEXKERNEL_RUN.is_file():
        print(f"ERROR: lexkernel-run not found at {LEXKERNEL_RUN}", file=sys.stderr)
        return 2

    selected = list(CASES)
    if args.only:
        wanted = set(args.only)
        selected = [c for c in CASES if c.name in wanted]
        missing = wanted - {c.name for c in selected}
        if missing:
            print(f"ERROR: unknown test name(s): {', '.join(sorted(missing))}", file=sys.stderr)
            return 2

    summaries: list[RunSummary] = []
    with tempfile.TemporaryDirectory(prefix="lexell-kselftest-") as td:
        build_dir = Path(td)
        print(f"[kselftest] Compiling {len(selected)} upstream Linux kselftests...")
        compiled: list[tuple[KselftestCase, Path]] = []
        for case in selected:
            bin_path = compile_case(case, build_dir)
            compiled.append((case, bin_path))
            print(f"  COMPILED {case.name} ({case.compiler})")

        print(f"\n[kselftest] Executing under lexkernel-run...")
        for case, bin_path in compiled:
            s = run_case(case, bin_path, no_kvm=args.no_kvm)
            summaries.append(s)

            if s.rc == 124:
                status = "TIMEOUT"
            elif s.rc == KSFT_SKIP and s.failed == 0:
                status = "SKIP"
            elif s.failed == 0 and s.rc == KSFT_PASS:
                status = "PASS"
            elif case.gate or args.strict:
                status = "FAIL"
            else:
                status = "KNOWN-FAIL"

            enosys_str = f" -ENOSYS={','.join(s.enosys)}" if s.enosys else ""
            print(
                f"  [{status:10s}] {case.name:24s} rc={s.rc:<3d} "
                f"pass={s.passed} skip={s.skipped} fail={s.failed} "
                f"({s.elapsed:.1f}s){enosys_str}"
            )
            if s.bailout:
                print(f"               {s.bailout}")
            for fl in s.failures[:5]:
                print(f"               {fl}")
            if args.verbose:
                for line in s.raw_output.splitlines():
                    print(f"    | {line}")

    hard_errors = 0
    for s in summaries:
        if s.rc == 124:
            hard_errors += 1
        elif s.case.gate and (s.failed > 0 or s.rc not in (KSFT_PASS, KSFT_SKIP)):
            hard_errors += 1
        elif args.strict and (s.failed > 0 or s.rc not in (KSFT_PASS, KSFT_SKIP)):
            hard_errors += 1

    print("\nSummary:")
    print(
        f"  gate_tests_ok={sum(1 for s in summaries if s.case.gate and s.failed == 0 and s.rc in (0, 4))}/"
        f"{sum(1 for s in summaries if s.case.gate)}, "
        f"diagnostic_known_fail={sum(1 for s in summaries if not s.case.gate and (s.failed > 0 or s.rc not in (0, 4)))}, "
        f"hard_errors={hard_errors}"
    )
    return 0 if hard_errors == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
