#!/usr/bin/env python3
"""Generate the LexKernel Linux x86-64 syscall compatibility map.

Reads the kernel syscall constants, the onSyscallTrap dispatch arms in
kernel/syscall.lxl, and the checked-in Linux x86-64 syscall snapshot
(tools/linux_x86_64_syscalls.txt), then writes or checks:

    lexell/docs/lexkernel/syscall-compatibility.md

Usage:
    python3 lexell/lexkernel/tools/gen_syscall_compat.py
    python3 lexell/lexkernel/tools/gen_syscall_compat.py --check
"""

from __future__ import annotations

import argparse
import re
import sys
import textwrap
from pathlib import Path

KERNEL_POC = Path(__file__).resolve().parents[1]
REPO_ROOT = KERNEL_POC.parents[1]
LINUX_TABLE = KERNEL_POC / "tools" / "linux_x86_64_syscalls.txt"
OUT_DOC = REPO_ROOT / "lexell" / "docs" / "lexkernel" / "syscall-compatibility.md"

# Numbers whose -ENOSYS serial log is suppressed in kernel/syscall.lxl.
QUIET_ENOSYS = {239, 425}

NATIVE_DESCRIPTIONS = {
    "SYS_LEXELL_SETUP_RINGS": "Attach per-task LexRing SQ/CQ rings and the 2 MiB DMA arena.",
    "SYS_LEXELL_PARK": "Sleep until a LexRing completion, network frame, or block request arrives.",
    "SYS_LEXELL_SET_ENCLAVE": "Set the task's WLM QoS enclave, deadline, and trace flags.",
    "SYS_LEXELL_KEXEC_CORE": "Live hot-swap the current core to a signed same-schema kernel.",
    "SYS_LEXELL_KICK": "Submit/poll or wait on a LexRing chain.",
    "SYS_LEXELL_TEST_SOFT_TRAP": "Kernel self-test soft-trap fault-injection helper.",
    "SYS_LEXELL_VFIO_CLAIM": "Claim a PCI function for an IOMMU-fenced Ring-3 driver.",
    "SYS_LEXELL_VFIO_BIND_IRQ": "Bind a PCI MSI-X interrupt to a Ring-3 driver.",
    "SYS_LEXELL_VFIO_RELEASE": "Release a claimed PCI function and its Ring-3 mappings.",
    "SYS_LEXELL_VFIO_POLL_FAULTS": "Poll IOMMU faults recorded for a claimed PCI function.",
    "SYS_LEXELL_FS_MOUNT": "Mount a Ring-3 lexfsd filesystem channel.",
    "SYS_LEXELL_FS_POLL": "Pump/poll requests for a mounted lexfsd filesystem.",
    "SYS_LEXELL_BLK_BATCH": "Submit a batched block I/O request for lexfsd.",
    "SYS_LEXELL_DROP_CAPS": "Irreversibly drop bits from the task's capability mask.",
    "SYS_LEXELL_VM_CREATE": "Create a LexVM virtual machine.",
    "SYS_LEXELL_VM_MAP_MEM": "Map memory into a LexVM guest.",
    "SYS_LEXELL_VM_RUN": "Run a LexVM guest.",
    "SYS_LEXELL_VM_DESTROY": "Destroy a LexVM virtual machine.",
    "SYS_LEXELL_SET_VIP_TABLE": "Install a LexWire virtual-IP routing table.",
    "SYS_LEXELL_SET_SERVICE_CTX": "Configure per-task service/tenant context, identity, and memory limits.",
    "SYS_LEXELL_NETDEV_ATTACH": "Attach a Ring-3 NIC driver to the Ring-0 L2 frame bridge.",
    "SYS_LEXELL_TTY_INJECT": "Inject a byte into the TTY (used by Ring-3 HID drivers).",
    "SYS_LEXELL_SET_SANDBOX": "Irreversibly restrict the task's sandbox mask (NO_SYS_ADMIN / NO_HW / NO_PTRACE).",
    "SYS_LEXELL_GET_SANDBOX": "Query the task's active sandbox restriction bitmask.",
    "SYS_LEXELL_MESH_WAIT": "For the process that seals traffic between nodes: hand ring slots back and sleep until there is more.",
    "SYS_LEXELL_WATCH_ATTACH": "Attach a 25-page MAP_SHARED split-channel LexWatch telemetry window (sample + lifecycle control rings).",
    "SYS_LEXELL_WATCH_CTL": "Control or detach an attached LexWatch telemetry ring window.",
    "SYS_LEXELL_VM_SET_TSC_OFFSET": "Set the per-VM VMCB TSC offset for cross-node migration invariance.",
    "SYS_LEXELL_BLK_LEASE": "Arm, renew, revoke, disarm, or query a Ring-0 block-DMA lease fence (lease_expiry_tsc).",
}

# Additional guidance for unsupported Linux calls. The default behavior for an
# unsupported number is already stated in the generated row; these entries add
# the native replacement or the relevant LexKernel design note.
LINUX_ALTERNATIVES = {
    "get_mempolicy": "No NUMA policy ABI is implemented.",
    "set_mempolicy": "No NUMA policy ABI is implemented.",
    "mbind": "No NUMA policy ABI is implemented.",
    "migrate_pages": "No NUMA policy ABI is implemented.",
    "move_pages": "No NUMA policy ABI is implemented.",
    "mount": "LexKernel storage is mounted through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 1465 / `SYS_LEXELL_FS_POLL` 1466), not Linux `mount(2)`.",
    "umount2": "LexKernel storage is managed by Ring-3 `lexfsd`; there is no `umount2` ABI.",
    "swapon": "No swap subsystem is implemented.",
    "swapoff": "No swap subsystem is implemented.",
    "pivot_root": "No mount-namespace ABI; `chroot` (161) is supported.",
    "open_tree": "No new mount API; mount storage through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 1465).",
    "move_mount": "No new mount API; mount storage through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 1465).",
    "fsopen": "No new mount API; mount storage through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 1465).",
    "fsconfig": "No new mount API; mount storage through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 1465).",
    "fsmount": "No new mount API; mount storage through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 1465).",
    "fspick": "No new mount API; mount storage through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 1465).",
    "mount_setattr": "No new mount API; mount storage through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 1465).",
    "listmount": "No new mount API; mount storage through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 1465).",
    "statmount": "No mount-information API; storage is managed by Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 1465).",
    "open_tree_attr": "No new mount API; storage is managed by Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 1465).",
    "io_uring_setup": "Use zero-syscall `LexRing` instead (`SYS_LEXELL_SETUP_RINGS` 1450, `SYS_LEXELL_PARK` 1451, `SYS_LEXELL_KICK` 1457).",
    "io_uring_enter": "Use zero-syscall `LexRing` instead (`SYS_LEXELL_SETUP_RINGS` 1450, `SYS_LEXELL_PARK` 1451, `SYS_LEXELL_KICK` 1457).",
    "io_uring_register": "Use zero-syscall `LexRing` instead (`SYS_LEXELL_SETUP_RINGS` 1450, `SYS_LEXELL_PARK` 1451, `SYS_LEXELL_KICK` 1457).",
    "io_setup": "Legacy AIO is not supported; use blocking I/O or `LexRing` (`SYS_LEXELL_SETUP_RINGS` 1450).",
    "io_destroy": "Legacy AIO is not supported; use blocking I/O or `LexRing` (`SYS_LEXELL_SETUP_RINGS` 1450).",
    "io_getevents": "Legacy AIO is not supported; use blocking I/O or `LexRing` (`SYS_LEXELL_SETUP_RINGS` 1450).",
    "io_submit": "Legacy AIO is not supported; use blocking I/O or `LexRing` (`SYS_LEXELL_SETUP_RINGS` 1450).",
    "io_cancel": "Legacy AIO is not supported; use blocking I/O or `LexRing` (`SYS_LEXELL_SETUP_RINGS` 1450).",
    "kexec_load": "Live kernel replacement uses signed `SYS_LEXELL_KEXEC_CORE` (1456) via LexPlex operators.",
    "kexec_file_load": "Live kernel replacement uses signed `SYS_LEXELL_KEXEC_CORE` (1456) via LexPlex operators.",
    "init_module": "No Linux kernel modules; drivers run in Ring 3 and live kernel updates use `SYS_LEXELL_KEXEC_CORE` (1456).",
    "finit_module": "No Linux kernel modules; drivers run in Ring 3 and live kernel updates use `SYS_LEXELL_KEXEC_CORE` (1456).",
    "delete_module": "No Linux kernel modules; drivers run in Ring 3 and live kernel updates use `SYS_LEXELL_KEXEC_CORE` (1456).",
    "process_vm_readv": "Share memory through `mmap`/`PTE_SHARED` or `memfd_create` (319).",
    "process_vm_writev": "Share memory through `mmap`/`PTE_SHARED` or `memfd_create` (319).",
    "futex_waitv": "Use `futex` (202), which is supported.",
    "futex_wake": "Use `futex` (202), which is supported.",
    "futex_wait": "Use `futex` (202), which is supported.",
    "futex_requeue": "Use `futex` (202), which is supported.",
    "memfd_secret": "`memfd_create` (319) is supported (including `MFD_ALLOW_SEALING` and `F_ADD_SEALS`/`F_GET_SEALS`); secretmem is not.",
    "bpf": "No eBPF subsystem is implemented (`seccomp` 317 classic BPF filters are supported).",
    "perf_event_open": "No perf-event ABI is implemented.",
    "userfaultfd": "No userfaultfd ABI is implemented.",
    "landlock_create_ruleset": "No Landlock ABI; isolation uses LexPlex/LexCAS teams and per-task capabilities.",
    "landlock_add_rule": "No Landlock ABI; isolation uses LexPlex/LexCAS teams and per-task capabilities.",
    "landlock_restrict_self": "No Landlock ABI; isolation uses LexPlex/LexCAS teams and per-task capabilities.",
    "process_madvise": "Use `madvise` (28) on the task's own mappings.",
    "process_mrelease": "No process_mrelease ABI is implemented.",
    "getdents": "Use `getdents64` (217), which is supported.",
    "setxattrat": "No extended-attribute ABI is implemented.",
    "getxattrat": "No extended-attribute ABI is implemented.",
    "listxattrat": "No extended-attribute ABI is implemented.",
    "removexattrat": "No extended-attribute ABI is implemented.",
}

SUPPORTED_NOTES = {
    "arch_prctl": "Handled by the Linux ABI dispatcher (`ARCH_SET_GS`, `ARCH_SET_FS`, `ARCH_GET_FS`, `ARCH_GET_GS`; other sub-ops return `-EINVAL`).",
    "seccomp": "Handled by the Linux ABI dispatcher (`SECCOMP_SET_MODE_STRICT`, stacked cBPF `SECCOMP_SET_MODE_FILTER`, `SECCOMP_GET_ACTION_AVAIL`, plus `prctl(PR_SET_SECCOMP/PR_GET_SECCOMP)`).",
    "memfd_create": "Handled by the Linux ABI dispatcher (`MFD_CLOEXEC`, `MFD_ALLOW_SEALING`, `fcntl(F_ADD_SEALS/F_GET_SEALS)` with `F_SEAL_SEAL|SHRINK|GROW|WRITE|FUTURE_WRITE`).",
    "socket": "Handled by the Linux ABI dispatcher. A Unix socket made by a thread lives on its leader's core.",
    "connect": "Handled by the Linux ABI dispatcher. A Unix socket finds only listeners of its own core: processes on different cores cannot connect to each other by path.",
    "bind": "Handled by the Linux ABI dispatcher. A Unix path, also on LexFS, is bound on the socket's core, from any of its threads.",
    "sendmsg": "Handled by the Linux ABI dispatcher (TCP/UDP/AF_UNIX `SOCK_STREAM` & `SOCK_SEQPACKET` binary framing, plus `SOL_SOCKET`/`SCM_RIGHTS` FD passing).",
    "recvmsg": "Handled by the Linux ABI dispatcher (TCP/UDP/AF_UNIX `SOCK_STREAM` & `SOCK_SEQPACKET`, `MSG_PEEK`, `MSG_TRUNC`, `MSG_CTRUNC`, `SOL_SOCKET`/`SCM_RIGHTS`, `MSG_CMSG_CLOEXEC`).",
    "sendfile": "Handled by the Linux ABI dispatcher (4 KiB scratch transfers for VFS file→file, file→`/dev/null`, and file→TCP/UNIX stream socket).",
    "splice": "Handled by the Linux ABI dispatcher (pipe↔pipe, pipe↔VFS/LexFS/memfd/socket transfers, `*off_in`/`*off_out`, `SPLICE_F_NONBLOCK`, `-ESPIPE` on pipe offsets).",
    "tee": "Handled by the Linux ABI dispatcher (non-destructive pipe→pipe byte duplication with `SPLICE_F_NONBLOCK` and `SIGPIPE`/`-EPIPE`).",
    "vmsplice": "Handled by the Linux ABI dispatcher (userspace `iovec` scatter/gather into/from pipe with `UIO_MAXIOV` and `SPLICE_F_NONBLOCK`).",
    "openat2": "Handled by the Linux ABI dispatcher (extensible `struct open_how` ABI, `RESOLVE_NO_XDEV`, `RESOLVE_NO_MAGICLINKS`, `RESOLVE_NO_SYMLINKS`, `RESOLVE_BENEATH`, `RESOLVE_IN_ROOT`, `RESOLVE_CACHED`, `O_EMPTYPATH`, `OPENAT2_REGULAR`).",
    "mknod": "Handled by the Linux ABI dispatcher (`S_IFIFO` named FIFOs, `S_IFREG` regular files, `CAP_MKNOD`-gated `S_IFCHR`/`S_IFBLK` metadata nodes without arbitrary kernel device access, and `S_IFSOCK` on VFS `/` and `/mnt`).",
    "mknodat": "Handled by the Linux ABI dispatcher (relative/dirfd `mknod(2)` for named FIFOs `S_IFIFO`, regular files `S_IFREG`, and `CAP_MKNOD`-gated device node metadata).",
    "mseal": "Handled by the Linux ABI dispatcher (seals mapped PTE ranges against `munmap`, `mprotect`, `mremap`, `MAP_FIXED` overwrites, and `madvise(MADV_DONTNEED|MADV_FREE|MADV_REMOVE)` on read-only private anonymous mappings).",
    "setpriority": "Handled by the Linux ABI dispatcher; maps Linux nice values (`-20..19`) directly to WLM `EnclaveTag` QoS (`<0` → `QOS_LATENCY_SLA`, `0..9` → `QOS_INTERACTIVE`, `>=10` → `QOS_BATCH_BG`).",
    "ioprio_set": "Handled by the Linux ABI dispatcher; maps `IOPRIO_CLASS_RT`/`BE`/`IDLE` directly to WLM `EnclaveTag` QoS (`RT` → `QOS_LATENCY_SLA`, `BE 6..7`/`IDLE` → `QOS_BATCH_BG`).",
}


def parse_kernel() -> tuple[dict[int, str], dict[int, str], set[str]]:
    """Return (linux_consts, native_consts, dispatch_arms)."""
    consts: dict[str, int] = {}
    for path in sorted((KERNEL_POC / "kernel").glob("*.lxl")):
        text = path.read_text(encoding="utf-8")
        for m in re.finditer(
            r"^\s*(?:pub\s+)?const\s+(SYS_[A-Z0-9_]+)\s*:\s*u64\s*=\s*(\d+)",
            text,
            re.M,
        ):
            name, num = m.group(1), int(m.group(2))
            if name in consts and consts[name] != num:
                raise SystemExit(f"conflicting definition of {name}: {consts[name]} vs {num}")
            consts[name] = num

    syscall_src = (KERNEL_POC / "kernel" / "syscall.lxl").read_text(encoding="utf-8")
    marker = "pub fn onSyscallTrap"
    if marker not in syscall_src:
        raise SystemExit(f"cannot find {marker} in kernel/syscall.lxl")
    trap_region = syscall_src[syscall_src.index(marker):]
    arms = set(
        re.findall(
            r"^\s{8}(?:[A-Za-z_][A-Za-z0-9_]*\.)?(SYS_[A-Z0-9_]+)\s*\{",
            trap_region,
            re.M,
        )
    )
    missing = sorted(a for a in arms if a not in consts)
    if missing:
        raise SystemExit(f"dispatch arms without constants: {missing}")

    linux_consts: dict[int, str] = {}
    native_consts: dict[int, str] = {}
    for arm in sorted(arms):
        num = consts[arm]
        if arm.startswith("SYS_LEXELL_"):
            native_consts[num] = arm
        else:
            linux_consts[num] = arm
    return linux_consts, native_consts, arms


def parse_linux_table() -> dict[int, str]:
    entries: dict[int, str] = {}
    for raw in LINUX_TABLE.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if len(parts) != 2:
            raise SystemExit(f"bad Linux syscall table line: {raw!r}")
        num, name = int(parts[0]), parts[1]
        if num in entries:
            raise SystemExit(f"duplicate Linux syscall number {num}")
        entries[num] = name
    return entries


def render() -> str:
    linux_consts, native_consts, arms = parse_kernel()
    linux = parse_linux_table()

    if linux.get(239) != "get_mempolicy" or linux.get(425) != "io_uring_setup":
        raise SystemExit("QUIET_ENOSYS assumptions no longer match the Linux table")

    # Check every Linux-named arm maps to the expected UAPI name and number.
    linux_by_name = {name: num for num, name in linux.items()}
    for num, const in sorted(linux_consts.items()):
        expected = const[4:].lower()
        if linux_by_name.get(expected) != num:
            raise SystemExit(
                f"Linux syscall mismatch: {const}={num}, expected "
                f"{expected}={linux_by_name.get(expected)}"
            )
    supported_nums = set(linux_consts)
    supported = [n for n in sorted(linux) if n in supported_nums]
    unsupported = [n for n in sorted(linux) if n not in supported_nums]
    collisions = sorted(n for n in unsupported if n in native_consts)
    silent = sorted(n for n in unsupported if n in QUIET_ENOSYS)

    missing_native_desc = sorted(
        native_consts[n] for n in native_consts
        if native_consts[n] not in NATIVE_DESCRIPTIONS
    )
    if missing_native_desc:
        raise SystemExit(f"missing native syscall descriptions: {missing_native_desc}")

    lines: list[str] = []
    lines += [
        "# LexKernel Linux x86-64 Syscall Compatibility Map",
        "",
        "*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · "
        "[Linux Binary Compatibility](linux-compatibility.md)*",
        "",
        "> **Generated file — do not edit by hand.** Source of truth: "
        "`lexell/lexkernel/kernel/*.lxl`, the `onSyscallTrap` dispatch in "
        "`lexell/lexkernel/kernel/syscall.lxl`, and the Linux x86-64 UAPI "
        "snapshot in `lexell/lexkernel/tools/linux_x86_64_syscalls.txt`.",
        "> Regenerate with `python3 lexell/lexkernel/tools/gen_syscall_compat.py`; "
        "verify with `python3 lexell/lexkernel/tools/gen_syscall_compat.py --check`.",
        "",
        "## Summary",
        "",
        f"- **Linux x86-64 ABI calls in table:** `{len(linux)}` "
        f"(syscall numbers `0–{max(linux)}`; snapshot of Linux `asm/unistd_64.h`).",
        f"- **Supported:** `{len(supported)}` "
        f"({len(supported) * 100 / len(linux):.1f}%) — a matching dispatch arm exists in "
        "`kernel/syscall.lxl`.",
        f"- **Not supported:** `{len(unsupported)}` "
        f"({len(unsupported) * 100 / len(linux):.1f}%) — no Linux ABI handler.",
        f"- **Lexell-native syscalls:** `{len(native_consts)}` "
        "(listed [below](#lexell-native-syscalls-not-linux-abi); these are not Linux ABI calls).",
        (
            f"- **Linux numbers shadowed by Lexell-native syscalls:** `{len(collisions)}`."
            if not collisions
            else f"- **Linux numbers shadowed by Lexell-native syscalls:** `{len(collisions)}` "
            f"({', '.join(str(n) for n in collisions)})."
        ),
        "",
        "## How to read the map",
        "",
        "- **Supported** means the number has a dispatch arm in `kernel/syscall.lxl` "
        "(`onSyscallTrap`) or a helper it calls. Some supported handlers implement a "
        "subset of Linux flags/options; check the handler when a program depends on an "
        "unusual option.",
        "- **Not supported** means there is no Linux ABI handler. Unless the row names a "
        "native alternative, there is no automatic fallback: it returns `-ENOSYS` "
        "(errno `38`), logs `[core 0] -ENOSYS sysno=<n>` to the serial console, and "
        "resumes the task.",
        "- **Serial logging is suppressed** for `get_mempolicy` (239) and "
        "`io_uring_setup` (425); both still return `-ENOSYS`.",
        (
            f"- **Number collisions:** None. Lexell-native syscalls occupy numbers "
            f"`{min(native_consts)}–{max(native_consts)}`, completely disjoint from the "
            f"Linux x86-64 ABI (`0–{max(linux)}`). All unsupported Linux numbers return `-ENOSYS`."
            if not collisions
            else f"- **Number collisions:** Lexell-native syscalls occupy numbers "
            f"`{min(native_consts)}–{max(native_consts)}`, overlapping Linux x86-64 numbers "
            f"`{min(collisions)}–{max(collisions)}`."
        ),
        "- Linux 32-bit `ia32` emulation is not implemented; this map covers the "
        "x86-64 ABI (`asm/unistd_64.h`) only. There is no Linux `ebpf`/netlink/netfilter "
        "stack; `setsockopt` implements only the socket options used by supported "
        "network software.",
        "",
        f"## Supported Linux ABI calls ({len(supported)})",
        "",
        "The dispatched Linux syscalls in number order. The full table below maps every "
        "Linux x86-64 ABI number, including unsupported calls and their behavior.",
        "",
        "```text",
        *textwrap.wrap(
            ", ".join(linux[n] for n in supported),
            width=100,
            break_long_words=False,
            break_on_hyphens=False,
        ),
        "```",
        "",
        "## Full Linux x86-64 syscall table",
        "",
    ]

    max_linux = max(linux)
    range_starts = [0, 100, 200, 300, 400]
    for r_start in range_starts:
        r_end = min(r_start + 99, max_linux)
        entries = [n for n in sorted(linux) if r_start <= n <= r_end]
        if not entries:
            continue
        supported_in_range = sum(1 for n in entries if n in supported_nums)
        lines += [
            f"### Syscalls {r_start}–{r_end} "
            f"({supported_in_range}/{len(entries)} supported)",
            "",
            "| # | Linux syscall | LexKernel status | If called / LexKernel alternative |",
            "|---:|---|---|---|",
        ]
        for num in entries:
            name = linux[num]
            if num in supported_nums:
                status = "Supported"
                note = SUPPORTED_NOTES.get(
                    name, "Handled by the Linux ABI dispatcher."
                )
            else:
                nat = native_consts.get(num)
                if nat:
                    status = "Not supported (number collision)"
                    note = (
                        f"Number claimed by Lexell-native `{nat}`; invokes that handler, "
                        "not Linux ABI (no `-ENOSYS`)."
                    )
                elif num in QUIET_ENOSYS:
                    status = "Not supported"
                    note = "`-ENOSYS` (`-38`); serial log suppressed (quiet probe)."
                else:
                    status = "Not supported"
                    note = f"`-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno={num}`."
                alt = LINUX_ALTERNATIVES.get(name)
                if alt:
                    note += " " + alt
            lines.append(f"| {num} | `{name}` | {status} | {note} |")
        lines.append("")

    lines += [
        "## Lexell-native syscalls (not Linux ABI)",
        "",
        "These numbers are LexellKernel's own ABI, not Linux syscalls. They are "
        f"dispatched by `kernel/syscall.lxl` at `sysno >= {min(native_consts)}` and do "
        "not overlap Linux x86-64 syscall numbers.",
        "",
        "| # | Lexell-native syscall | Purpose | Linux number collision |",
        "|---:|---|---|---|",
    ]
    for num in sorted(native_consts):
        name = native_consts[num]
        desc = NATIVE_DESCRIPTIONS[name]
        linux_name = linux.get(num)
        collision = f"`{linux_name}`" if linux_name else "—"
        lines.append(f"| {num} | `{name}` | {desc} | {collision} |")
    lines += [
        "",
        "## Verification",
        "",
        "The compatibility map is checked on every run of "
        "`python3 lexell/lexkernel/tests/test_kernel_subsystems.py`. To check it "
        "directly:",
        "",
        "```bash",
        "python3 lexell/lexkernel/tools/gen_syscall_compat.py --check",
        "```",
        "",
    ]
    return "\n".join(lines)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument(
        "--check",
        action="store_true",
        help="verify the checked-in page matches the generated output",
    )
    args = ap.parse_args()
    expected = render()
    if args.check:
        if not OUT_DOC.exists():
            print(f"FAIL: missing {OUT_DOC}", file=sys.stderr)
            return 1
        actual = OUT_DOC.read_text(encoding="utf-8")
        if actual != expected:
            print(
                f"FAIL: {OUT_DOC} is stale; run "
                "`python3 lexell/lexkernel/tools/gen_syscall_compat.py`",
                file=sys.stderr,
            )
            return 1
        print(f"OK: {OUT_DOC} matches kernel syscall dispatch and Linux snapshot")
        return 0
    OUT_DOC.parent.mkdir(parents=True, exist_ok=True)
    OUT_DOC.write_text(expected, encoding="utf-8")
    print(f"wrote {OUT_DOC}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
