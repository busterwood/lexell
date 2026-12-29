#!/usr/bin/env python3
"""Upstream Linux kselftest & musl/POSIX conformance runner (Batches 1-10) for LexKernel.

Compiles upstream Linux tools/testing/selftests C tests, musl libc-test cases,
and focused syscall conformance tests under tests/kselftest/ and executes them
inside LexKernel via scripts/lexkernel-run (QEMU/KVM).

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
    cwd: str | None = None
    stage_execveat_env: bool = False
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
    # --- Batch 3: execve, execveat, open/openat/creat/close, access/faccessat/faccessat2, stat/fstat/lstat/newfstatat/statx ---
    KselftestCase(
        name="exec_recursion_depth",
        sources=("exec/recursion-depth.c",),
        compiler="gcc",
        cflags=("-D_GNU_SOURCE",),
        gate=True,
        note="Cleanly skips (KSFT_SKIP) when unshare(CLONE_NEWNS) returns -ENOSYS (272)",
    ),
    # Note: exec/null-argv.c is vendored under tests/kselftest/exec/null-argv.c,
    # but excluded from CASES because LexKernel passes non-empty argv[0] when
    # execve(..., NULL, ...) is called, causing null-argv.c to loop infinitely.
    # exec_execve_basic tests the same NULL/{NULL} argv bug safely via an env guard.
    KselftestCase(
        name="exec_execveat",
        sources=("exec/execveat.c",),
        compiler="gcc",
        cflags=(),
        cwd="/mnt/exec_env",
        stage_execveat_env=True,
        gate=False,
        note="32/54 pass; fails on mknodat (-ENOSYS 259), sendfile empty copies (ENOEXEC), missing /bin/bash scripts & /proc/self/comm",
    ),
    KselftestCase(
        name="exec_non_regular",
        sources=("exec/non-regular.c",),
        compiler="gcc",
        cflags=("-D_GNU_SOURCE",),
        gate=False,
        note="2/6 pass (S_IFDIR, S_IFSOCK -> EACCES); S_IFLNK lacks /bin/true and S_IFBLK/CHR/IFO hit mknodat (-ENOSYS 259)",
    ),
    KselftestCase(
        name="exec_execve_basic",
        sources=("exec/execve_basic_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="3/6 pass (VFS+ext4 argv/envp/O_CLOEXEC/shebang/execveat O_PATH + ext4 errors); fails on NULL/{NULL} argv handling and VFS file/child ENOENT vs ENOTDIR",
    ),
    KselftestCase(
        name="open_o_creat_o_dir",
        sources=("filesystems/open_o_creat_o_dir.c",),
        compiler="gcc",
        cflags=("-D_GNU_SOURCE", "-Ifilesystems"),
        gate=False,
        note="4 pass, 1 skip, 13 fail: O_CREAT|O_DIRECTORY|O_EXCL & O_TMPFILE unsupported, trailing slash O_CREAT succeeds instead of EISDIR",
    ),
    KselftestCase(
        name="openat2_emptypath",
        sources=("filesystems/openat2/emptypath_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="1/2 pass (without_flag_returns_enoent); O_EMPTYPATH returns ENOENT instead of reopening or EINVAL",
    ),
    KselftestCase(
        name="open_creat_close",
        sources=("fs_meta/open_creat_close_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="6/8 pass (4/4 ext4 pass); VFS fails O_CREAT|O_EXCL on dangling symlink (succeeds vs EEXIST) and file/child (ENOENT vs ENOTDIR)",
    ),
    KselftestCase(
        name="access_faccessat",
        sources=("fs_meta/access_faccessat_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="3/6 pass; faccessat2 lacks AT_EMPTY_PATH and accepts invalid flags (0/0x8000/0x1 instead of EINVAL), VFS file/child returns ENOENT vs ENOTDIR",
    ),
    KselftestCase(
        name="stat_statx",
        sources=("fs_meta/stat_statx_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="5/8 pass; newfstatat/statx ignore invalid flags/STATX__RESERVED (0 vs EINVAL), reject AT_FDCWD+AT_EMPTY_PATH, and VFS fails unlinked write/fstat and file/child ENOENT vs ENOTDIR",
    ),
    KselftestCase(
        name="libc_test_stat",
        sources=("libc-test/stat.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test",),
        gate=False,
        note="musl libc-test stat.c: stat('.') and stat('/dev/null') pass; tmpfile() unlinked fstat fails st_size==5 (0 vs 5) on VFS",
    ),
    # --- Batch 4: core file I/O, vectored I/O, seek, copy & sync ---
    KselftestCase(
        name="fs_io_read_write",
        sources=("fs_io/read_write_pread_pwrite_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="4/8 pass (basic read/write/pread64/pwrite64); pwrite64 ignores O_APPEND, VFS negative-off pread64=0/pwrite64=ENOSPC, pipe pread64/pwrite64=EINVAL vs ESPIPE, ext4 negative-off hits trap=12 EIO",
    ),
    KselftestCase(
        name="fs_io_vectored",
        sources=("fs_io/vectored_io_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="1/6 pass (VFS readv/writev/preadv/pwritev); ext4 readv/writev/preadv only handle iov[0], preadv2/pwritev2 ignore off=-1, RWF_APPEND, unknown flags (0 vs EOPNOTSUPP), writev(O_RDONLY,0)=0 vs EBADF, pipe preadv*=EINVAL vs ESPIPE/EAGAIN",
    ),
    KselftestCase(
        name="fs_io_lseek",
        sources=("fs_io/lseek_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="2/6 pass (errors_and_unseekable); lseek fails on offsets >=4GiB (0x100000001) and SEEK_DATA/SEEK_HOLE return EINVAL on both VFS and ext4",
    ),
    KselftestCase(
        name="fs_io_sendfile_copy",
        sources=("fs_io/sendfile_copy_file_range_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="0/7 pass: sendfile reg->reg works on VFS+ext4 but fails to pipes & cross-FS; copy_file_range fails on ext4 & cross-FS (EXDEV), allows overlap & O_APPEND out_fd, returns EXDEV/EBADF vs EISDIR/EINVAL",
    ),
    KselftestCase(
        name="fs_io_trunc_falloc",
        sources=("fs_io/truncate_fallocate_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="3/6 pass (truncate/ftruncate + ext4 errors); fallocate rejects KEEP_SIZE/PUNCH_HOLE/ZERO_RANGE on VFS+ext4, VFS truncate(reg/child) returns ENOENT vs ENOTDIR",
    ),
    KselftestCase(
        name="fs_io_sync_fadvise",
        sources=("fs_io/sync_fadvise_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="0/4 pass: fsync/fdatasync on pipes return 0 vs EINVAL; sync_file_range and fadvise64 act as no-ops returning 0 on bad fd/neg off/len/invalid advice/pipes",
    ),
    KselftestCase(
        name="libc_test_fdopen",
        sources=("libc-test/fdopen.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test",),
        gate=True,
        note="musl libc-test fdopen.c passes cleanly (fdopen/write/ftello/fseeko/fgets)",
    ),
    KselftestCase(
        name="libc_test_lseek_large",
        sources=("libc-test/lseek-large.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test",),
        gate=False,
        note="musl libc-test lseek-large.c: <=0xffffffff pass; 0x100000001 and 0x1ffffffff fail (-1)",
    ),
    # --- Batch 5: filesystem tree, links, permissions, timestamps & xattrs ---
    KselftestCase(
        name="fchmodat2_test",
        sources=("fchmodat2/fchmodat2_test.c",),
        compiler="gcc",
        cflags=(),
        gate=True,
        note="Upstream Linux fchmodat2 selftest: 1 pass (regfile), 1 skip (symlink on /tmp)",
    ),
    KselftestCase(
        name="libc_test_utime",
        sources=("libc-test/utime.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test",),
        gate=False,
        note="musl libc-test utime.c: fails /dev/null/invalid (ENOENT vs ENOTDIR) and futimens on unlinked tmpfile() fd (EBADF)",
    ),
    KselftestCase(
        name="libc_test_statvfs",
        sources=("libc-test/statvfs.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test",),
        gate=True,
        note="musl libc-test statvfs.c passes cleanly on LexKernel /",
    ),
    KselftestCase(
        name="fs_tree_cwd_chroot",
        sources=("fs_tree/cwd_chroot_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="0/4 pass: VFS reg/child->ENOENT vs ENOTDIR; ext4 chdir(symlink) keeps symlink name in getcwd; VFS+ext4 chroot fails getcwd=='/' / chdir('/') and ext4 chroot(reg)=0, chroot(missing)=ENAMETOOLONG",
    ),
    KselftestCase(
        name="fs_tree_dir_getdents",
        sources=("fs_tree/mkdir_rmdir_getdents_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="2/4 pass (2/2 VFS pass); ext4 fails mkdir/rmdir(reg/child)=EACCES vs ENOTDIR and getdents64(buf, 0/16)=0 vs EINVAL",
    ),
    KselftestCase(
        name="fs_tree_rename",
        sources=("fs_tree/rename_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="2/5 pass (EXDEV + VFS rename/renameat pass); renameat2 ignores RENAME_EXCHANGE & unknown flags (acts as plain rename) on VFS+ext4; ext4 allows rename(d1, d1/sub)",
    ),
    KselftestCase(
        name="fs_tree_links",
        sources=("fs_tree/links_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="4/9 pass (EXDEV, VFS+ext4 symlink/readlink/dangling/ELOOP, ext4 linkat_follow); VFS lacks link/linkat (EPERM); VFS+ext4 lose data after unlink(open_fd) & ignore invalid unlinkat/linkat flags",
    ),
    KselftestCase(
        name="fs_tree_perm_umask",
        sources=("fs_tree/perm_umask_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="2/6 pass (VFS+ext4 umask pass); fchmodat(missing)=EINVAL vs ENOENT, fchownat ignores invalid flags (0 vs EINVAL), VFS chmod(reg/child)=ENOENT vs ENOTDIR",
    ),
    KselftestCase(
        name="fs_tree_timestamps",
        sources=("fs_tree/timestamps_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="3/4 pass (ext4 utime/utimes/futimesat + VFS/ext4 utimensat pass); VFS utime(reg/child)=ENOENT vs ENOTDIR",
    ),
    KselftestCase(
        name="fs_tree_statfs_xattr",
        sources=("fs_tree/statfs_xattr_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="0/4 pass (1 skip: VFS lacks user.* xattrs EOPNOTSUPP); VFS statfs(reg/child)=ENOENT vs ENOTDIR; ext4 statfs(missing & reg/child)=0; ext4 lgetxattr(sym, user.*)=EPERM vs ENODATA",
    ),
    # --- Batch 6: FD multiplexing, pipes, locks, eventfd, signalfd & inotify ---
    KselftestCase(
        name="epoll_wakeup_test",
        sources=("filesystems/epoll/epoll_wakeup_test.c",),
        compiler="gcc",
        cflags=("-lpthread",),
        timeout=120.0,
        gate=False,
        note="20/66 pass; poll() on epoll_fd returns 0 (epoll5..8/15..58), epoll_pwait2 10ms returns at 9ms (epoll63), 64-thread epoll_wait ENODATA (epoll65), EPOLLET pipe second write returns 0 (epoll66)",
    ),
    KselftestCase(
        name="eventfd_test",
        sources=("filesystems/eventfd/eventfd_test.c",),
        compiler="gcc",
        cflags=("-lpthread",),
        gate=False,
        note="8/9 pass; eventfd_check_flag_semaphore fails because /proc/self/fdinfo/<fd> is absent",
    ),
    KselftestCase(
        name="filelock_ofdlocks",
        sources=("filelock/ofdlocks.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="0/5 pass; F_OFD_SETLK returns EINVAL (22) (OFD locks unsupported)",
    ),
    KselftestCase(
        name="libc_test_fcntl",
        sources=("libc-test/fcntl.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test",),
        gate=False,
        note="musl libc-test fcntl.c: VFS tmpfile() POSIX F_SETLK/F_GETLK fails across fork",
    ),
    KselftestCase(
        name="libc_test_rlimit_nofile",
        sources=("libc-test/rlimit-open-files.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test",),
        gate=False,
        note="musl libc-test rlimit-open-files.c: setrlimit(RLIMIT_NOFILE, 42) ignored (cur/max remain 65536, dup opens up to 65535)",
    ),
    KselftestCase(
        name="mux_fd_dup_pipe_ioctl",
        sources=("mux_fd/dup_pipe_ioctl_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="2/4 pass (dup2/dup3 + ioctl FIONREAD/FIONBIO/TIOCGWINSZ pass); dup does not share file offset with original fd, pipe2(O_DIRECT) returns -1",
    ),
    KselftestCase(
        name="mux_fd_fcntl_flock",
        sources=("mux_fd/fcntl_flock_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="1/6 pass (ext4 POSIX F_SETLK/F_GETLK/F_SETLKW pass); F_SETFL does not propagate via dup, F_DUPFD(-1) returns EMFILE vs EINVAL, VFS F_GETLK fails, VFS flock is no-op, ext4 flock fails unlock via dup",
    ),
    KselftestCase(
        name="mux_fd_poll_select",
        sources=("mux_fd/poll_select_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="2/4 pass (poll + select pass); ppoll/pselect6 ignore temporary sigmask (no EINTR on blocked SIGUSR1) and SYS_pselect6 does not update remaining timespec",
    ),
    KselftestCase(
        name="mux_fd_epoll",
        sources=("mux_fd/epoll_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="1/3 pass (epoll_pwait/epoll_pwait2 sigmask + timeout pass); epoll_create(-1) causes trap=12 (conversion out of range), epoll_ctl accepts regular files (0 vs EPERM), EPOLLET MOD on readable pipe returns 0",
    ),
    KselftestCase(
        name="mux_fd_eventfd_signalfd",
        sources=("mux_fd/eventfd_signalfd_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="1/2 pass (eventfd/eventfd2 pass); signalfd4 accepts invalid flags (0x1 -> fd vs EINVAL) and signalfd_siginfo.ssi_pid is 0 vs getpid()",
    ),
    KselftestCase(
        name="mux_fd_inotify",
        sources=("mux_fd/inotify_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="0/6 pass: inotify_init/init1 flags work, but add_watch accepts nonexistent paths, rm_watch accepts bogus wd (0 vs EINVAL), and no inotify events are emitted on VFS or ext4",
    ),
    # --- Batch 7: Virtual Memory, Hugepages, Membarrier & SysV SHM ---
    KselftestCase(
        name="membarrier_single_thread",
        sources=("membarrier/membarrier_test_single_thread.c",),
        compiler="gcc",
        cflags=("-Imembarrier", "-pthread"),
        gate=False,
        note="Bails out on MEMBARRIER_CMD_GET_REGISTRATIONS: returns -EINVAL (22)",
    ),
    KselftestCase(
        name="membarrier_multi_thread",
        sources=("membarrier/membarrier_test_multi_thread.c",),
        compiler="gcc",
        cflags=("-Imembarrier", "-pthread"),
        gate=True,
        note="Cleanly exits KSFT_SKIP (4): MEMBARRIER_CMD_QUERY does not advertise CMD_GLOBAL",
    ),
    KselftestCase(
        name="mm_madv_populate",
        sources=("mm/madv_populate.c", "mm/vm_util.c"),
        compiler="gcc",
        cflags=("-Imm",),
        gate=False,
        note="2/10 pass before bailout: MADV_POPULATE_* ignores PROT mismatch and unmapped holes (0 vs EINVAL/ENOMEM), then bails on missing /proc/self/pagemap",
    ),
    KselftestCase(
        name="mm_mlock_random",
        sources=("mm/mlock-random-test.c",),
        compiler="gcc",
        cflags=("-Imm", "-lcap"),
        gate=False,
        note="Bails out on first mlock2() call: SYS_mlock2 (325) returns -ENOSYS",
    ),
    KselftestCase(
        name="mm_thuge_gen",
        sources=("mm/thuge-gen.c", "mm/vm_util.c"),
        compiler="gcc",
        cflags=("-Imm",),
        gate=True,
        note="Cleanly exits 0 when /sys/kernel/mm/hugepages and /proc/sys/kernel/shmmax are absent",
    ),
    KselftestCase(
        name="mm_map_populate",
        sources=("mm/map_populate.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="Fails on ftruncate(fileno(tmpfile())) returning EBADF (unlinked VFS fd)",
    ),
    KselftestCase(
        name="libc_test_ipc_shm",
        sources=("libc-test/ipc_shm.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test",),
        gate=False,
        note="musl libc-test ipc_shm.c: shm_lpid initialized to creator PID (3 vs 0), shm_ctime/shm_atime remain 0, child get() fails",
    ),
    KselftestCase(
        name="mm_ipc_munmap_brk",
        sources=("mm_ipc/munmap_brk_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="2/4 pass (munmap split/errors/holes pass); brk shrink is a no-op (no unmap/SIGSEGV, stale data remains) and brk ignores RLIMIT_DATA=0",
    ),
    KselftestCase(
        name="mm_ipc_msync_mincore_madvise",
        sources=("mm_ipc/msync_mincore_madvise_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="0/3 pass: MAP_SHARED write+msync(MS_SYNC) not visible via pread, msync(MS_SYNC|MS_ASYNC) and unmapped range return 0, mincore marks untouched anon pages resident and ignores holes, madvise ignores MADV_FREE(SHARED)/invalid advice/holes (MADV_DONTNEED anon zero-refault & file preservation pass)",
    ),
    KselftestCase(
        name="mm_ipc_mlock",
        sources=("mm_ipc/mlock_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="1/2 pass (mlockall/munlockall flags and roundtrip pass); mlock/munlock on unmapped range or hole return 0 instead of ENOMEM",
    ),
    KselftestCase(
        name="mm_ipc_membarrier",
        sources=("mm_ipc/membarrier_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="0/2 pass: MEMBARRIER_CMD_QUERY omits CMD_GLOBAL, CMD_GLOBAL returns -1, and child after fork() does not inherit PRIVATE_EXPEDITED registration",
    ),
    KselftestCase(
        name="mm_ipc_sysv_shm",
        sources=("mm_ipc/sysv_shm_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="1/3 pass (multi-process fork shared writes + SHM_RDONLY SIGSEGV pass); shmctl(IPC_SET) does not update mode (0600 vs 0640) and shmctl(-1) triggers trap=12 (conversion out of range at shm.lxl:271)",
    ),
    # --- Batch 8: Signal Waiting, Timers, Clocks & Futex Robustness ---
    # Note: timers/nanosleep.c and timers/nsleep-lat.c are vendored under
    # tests/kselftest/timers/, but excluded from CASES because LexKernel's
    # clock_nanosleep(CLOCK_REALTIME, TIMER_ABSTIME, ...) compares epoch
    # CLOCK_REALTIME against monotonic uptime and sleeps ~56 years (hangs).
    # sig_timers_nanosleep_clocks tests this bug safely via a fork watchdog.
    KselftestCase(
        name="timers_set_timer_lat",
        sources=("timers/set-timer-lat.c",),
        compiler="gcc",
        cflags=("-lrt", "-lpthread"),
        timeout=120.0,
        gate=False,
        note="23 pass, 7 fail: CLOCK_REALTIME/MONOTONIC/BOOTTIME timers fire early (timer_fired_early=1); CLOCK_TAI timer_create() fails",
    ),
    KselftestCase(
        name="futex_wait_private_mapped_file",
        sources=("futex/functional/futex_wait_private_mapped_file.c",),
        compiler="gcc",
        cflags=("-D_GNU_SOURCE", "-pthread", "-Ifutex/include"),
        gate=True,
        note="1/1 private mapped file futex_wait/futex_wake passes",
    ),
    KselftestCase(
        name="futex_wait_uninitialized_heap",
        sources=("futex/functional/futex_wait_uninitialized_heap.c",),
        compiler="gcc",
        cflags=("-D_GNU_SOURCE", "-Wl,-no-as-needed", "-pthread", "-lgcc_s", "-Ifutex/include"),
        gate=True,
        note="1/1 uninitialized anonymous mmap zero-page futex_wait passes",
    ),
    KselftestCase(
        name="futex_requeue_pi_signal_restart",
        sources=("futex/functional/futex_requeue_pi_signal_restart.c",),
        compiler="gcc",
        cflags=("-D_GNU_SOURCE", "-pthread", "-Ifutex/include"),
        timeout=30.0,
        gate=False,
        note="Fails at pthread_create(SCHED_FIFO): returns EINVAL (22) instead of running/hitting FUTEX_LOCK_PI -ENOSYS",
    ),
    KselftestCase(
        name="futex_robust_list",
        sources=("futex/functional/robust_list.c",),
        compiler="gcc",
        cflags=("-D_GNU_SOURCE", "-pthread", "-ldl", "-Ifutex/include"),
        args=(
            "-T", "test_robustness",
            "-T", "test_get_robust_list_child",
            "-T", "test_set_list_op_pending",
            "-T", "test_robust_list_multiple_elements",
            "-T", "test_circular_list",
        ),
        timeout=30.0,
        gate=True,
        note="6 pass (set_robust_list invalid size, get_robust_list self), 6 skip (FUTEX_ROBUST_UNLOCK/vDSO); excludes hanging clone(CLONE_VM|SIGCHLD) cases",
    ),
    KselftestCase(
        name="libc_test_pthread_robust",
        sources=("libc-test/pthread_robust.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test", "-pthread"),
        gate=False,
        note="musl libc-test pthread_robust.c: pi==0 (non-PI) passes; pi==1 (PTHREAD_PRIO_INHERIT) fails EOPNOTSUPP (95) -> EINVAL (22)",
    ),
    KselftestCase(
        name="libc_test_pthread_robust_detach",
        sources=("libc-test/pthread-robust-detach.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test", "-pthread"),
        gate=True,
        note="musl libc-test pthread-robust-detach.c passes cleanly (non-pshared + pshared detached EOWNERDEAD)",
    ),
    KselftestCase(
        name="libc_test_clock_gettime",
        sources=("libc-test/clock_gettime.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test",),
        gate=True,
        note="musl libc-test clock_gettime.c passes cleanly",
    ),
    KselftestCase(
        name="libc_test_time",
        sources=("libc-test/time.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test",),
        gate=True,
        note="musl libc-test time.c passes cleanly",
    ),
    KselftestCase(
        name="libc_test_sigaltstack",
        sources=("libc-test/sigaltstack.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test",),
        gate=False,
        note="musl libc-test sigaltstack.c: sigaltstack accepts invalid ss_flags=-1 (0 vs EINVAL)",
    ),
    KselftestCase(
        name="libc_test_sigprocmask_internal",
        sources=("libc-test/sigprocmask-internal.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test",),
        gate=True,
        note="musl libc-test sigprocmask-internal.c passes cleanly",
    ),
    KselftestCase(
        name="sig_timers_sig_wait",
        sources=("sig_timers/sig_wait_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="2/3 pass (pause + rt_sigsuspend pass); rt_sigtimedwait si_pid==0 on kill() and SYS_rt_sigqueueinfo (129) returns -ENOSYS",
    ),
    KselftestCase(
        name="sig_timers_nanosleep_clocks",
        sources=("sig_timers/nanosleep_clocks_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="1/3 pass (time + gettimeofday pass); clock_nanosleep ignores bad/cputime clockids, wakes early on MONOTONIC ABSTIME, hangs on REALTIME ABSTIME, and fails to populate rem on EINTR",
    ),
    KselftestCase(
        name="sig_timers_alarm_itimer",
        sources=("sig_timers/alarm_itimer_test.c",),
        compiler="gcc",
        cflags=(),
        gate=True,
        note="2/3 pass (ITIMER_REAL + alarm pass), 1 skip (ITIMER_VIRTUAL unsupported -EINVAL)",
    ),
    KselftestCase(
        name="sig_timers_timerfd",
        sources=("sig_timers/timerfd_test.c",),
        compiler="gcc",
        cflags=(),
        gate=True,
        note="3/3 pass (timerfd_create/settime/gettime flags, errors, periodic poll/epoll, TFD_TIMER_ABSTIME)",
    ),
    KselftestCase(
        name="sig_timers_posix_timer",
        sources=("sig_timers/posix_timer_test.c",),
        compiler="gcc",
        cflags=("-pthread",),
        gate=True,
        note="3/3 pass (timer_create/settime/gettime/getoverrun/delete, ABSTIME, SIGEV_NONE/SIGNAL/THREAD_ID, overrun, errors)",
    ),
    KselftestCase(
        name="sig_timers_robust_list",
        sources=("sig_timers/robust_list_test.c",),
        compiler="gcc",
        cflags=("-pthread",),
        gate=False,
        note="2/3 pass (query other thread + EPERM + FUTEX_OWNER_DIED on pthread exit pass); get_robust_list(-1) triggers trap=12 conversion out of range at syscall.lxl:8041",
    ),
    # --- Batch 9: Processes, Threads, Credentials, Limits, Scheduling & Introspection ---
    # Note: capabilities/test_execve.c (+ validate_cap.c) and pidfd/pidfd_test.c are
    # noted/excluded from CASES: test_execve requires unshare(CLONE_NEWNS) (-ENOSYS 272)
    # and ./validate_cap helper in cwd; pidfd_test's test_pidfd_poll_exec spins forever
    # in while(1) sleep(1) when /bin/sleep is absent.
    KselftestCase(
        name="pidfd_poll_test",
        sources=("pidfd/pidfd_poll_test.c",),
        compiler="gcc",
        cflags=("-Ipidfd", "-Iclone3"),
        args=("10",),
        gate=True,
        note="10/10 pidfd_open + pidfd_send_signal(SIGKILL) + poll(POLLIN) + waitpid iterations pass",
    ),
    KselftestCase(
        name="prctl_set_process_name",
        sources=("prctl/set-process-name.c",),
        compiler="gcc",
        cflags=(),
        gate=True,
        note="PR_SET_NAME / PR_GET_NAME / /proc/self/task/<pid>/comm match passes cleanly",
    ),
    KselftestCase(
        name="pidfd_open_test",
        sources=("pidfd/pidfd_open_test.c",),
        compiler="gcc",
        cflags=("-Ipidfd", "-Iclone3"),
        gate=False,
        note="3/4 pass (invalid pid, invalid flag, valid pidfd_open); fails on absent /proc/self/fdinfo/<fd> & PIDFD_GET_INFO ioctl (ENOTTY)",
    ),
    KselftestCase(
        name="pidfd_wait",
        sources=("pidfd/pidfd_wait.c",),
        compiler="gcc",
        cflags=("-Ipidfd", "-Iclone3"),
        gate=False,
        note="0/3 pass: wait_simple fails waitid(P_PIDFD, /proc/self) == 0 vs error; wait_states/wait_nonblock fail WSTOPPED",
    ),
    KselftestCase(
        name="pidfd_getfd_test",
        sources=("pidfd/pidfd_getfd_test.c",),
        compiler="gcc",
        cflags=("-Ipidfd", "-Iclone3"),
        gate=False,
        note="3 pass (flags_set, test_unknown_fd, no_strange_EBADF), 5 skip (kcmp -ENOSYS, PIDFD_GETFD_NO_SHARED_FILES), 1 fail (child.disable_ptrace ignores PR_SET_DUMPABLE=0)",
    ),
    KselftestCase(
        name="clone3_clear_sighand",
        sources=("clone3/clone3_clear_sighand.c",),
        compiler="gcc",
        cflags=("-Iclone3",),
        gate=False,
        note="Bails out in test_clone3_supported(): LexKernel clone3 accepts exit_signal=-1 instead of -EINVAL",
    ),
    KselftestCase(
        name="clone3_set_tid",
        sources=("clone3/clone3_set_tid.c",),
        compiler="gcc",
        cflags=("-Iclone3",),
        gate=False,
        note="Bails out in test_clone3_supported(): LexKernel clone3 accepts exit_signal=-1 instead of -EINVAL",
    ),
    KselftestCase(
        name="clone3_cap_checkpoint_restore",
        sources=("clone3/clone3_cap_checkpoint_restore.c",),
        compiler="gcc",
        cflags=("-Iclone3", "-lcap"),
        gate=False,
        note="Bails out in test_clone3_supported(): LexKernel clone3 accepts exit_signal=-1 instead of -EINVAL",
    ),
    KselftestCase(
        name="libc_test_random",
        sources=("libc-test/random.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test",),
        gate=True,
        note="musl libc-test random.c passes cleanly",
    ),
    KselftestCase(
        name="libc_test_pthread_cond",
        sources=("libc-test/pthread_cond.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test", "-pthread"),
        gate=True,
        note="musl libc-test pthread_cond.c passes cleanly (signal, multi-waiter, broadcast)",
    ),
    KselftestCase(
        name="libc_test_pthread_mutex",
        sources=("libc-test/pthread_mutex.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test", "-pthread"),
        gate=True,
        note="musl libc-test pthread_mutex.c passes cleanly (NORMAL/ERRORCHECK/RECURSIVE)",
    ),
    KselftestCase(
        name="libc_test_pthread_tsd",
        sources=("libc-test/pthread_tsd.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test", "-pthread"),
        gate=True,
        note="musl libc-test pthread_tsd.c passes cleanly (key_create/setspecific/dtor/delete)",
    ),
    KselftestCase(
        name="libc_test_pthread_exit_dtor",
        sources=("libc-test/pthread_exit-dtor.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test", "-Wl,-no-as-needed", "-pthread", "-lgcc_s"),
        gate=True,
        note="musl libc-test pthread_exit-dtor.c passes cleanly (last-thread TSD dtor + atexit)",
    ),
    KselftestCase(
        name="libc_test_syscall_sign_extend",
        sources=("libc-test/syscall-sign-extend.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test",),
        gate=True,
        note="musl libc-test syscall-sign-extend.c passes cleanly",
    ),
    KselftestCase(
        name="libc_test_vfork",
        sources=("libc-test/vfork.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test",),
        gate=False,
        note="musl libc-test vfork.c: vfork+_exit pass; execl('/bin/sh', ...) fails (ENOENT: /bin/sh absent in initramfs)",
    ),
    KselftestCase(
        name="proc_sys_lifecycle_wait",
        sources=("proc_sys/proc_lifecycle_wait_test.c",),
        compiler="gcc",
        cflags=("-pthread",),
        gate=False,
        note="2/3 pass (clone+TLS+set_tid_address+exit_group and waitid P_ALL/P_PID/P_PGID/P_PIDFD pass); wait4(-1, &st, bad_opts) returns ECHILD vs EINVAL",
    ),
    KselftestCase(
        name="proc_sys_pidfd_cred_pgid",
        sources=("proc_sys/pidfd_cred_pgid_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="1/3 pass (pidfd_open/send_signal/getfd pass); getpgid(-1) hits trap=12 at syscall.lxl:8092, setsid() in pgid leader succeeds vs EPERM, getgroups(-1) returns 0 vs EINVAL, capset fails to drop caps",
    ),
    KselftestCase(
        name="proc_sys_limits_prctl_sys",
        sources=("proc_sys/limits_prctl_sys_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="0/4 pass (uname/sysinfo/times/arch_prctl/sethostname/reboot EINVAL pass); getrusage(99)=0 vs EINVAL, setrlimit(RLIMIT_NOFILE, 32) ignored, prctl(PR_GET_PDEATHSIG)=-1 and prctl(99999)=0 vs EINVAL, getrandom ignores invalid flags",
    ),
    KselftestCase(
        name="proc_sys_sched_prio",
        sources=("proc_sys/sched_prio_test.c",),
        compiler="gcc",
        cflags=(),
        gate=False,
        note="1/3 pass (getpriority/setpriority + ioprio_set/ioprio_get pass); sched_setscheduler(SCHED_FIFO) fails as uid=0, sched_setaffinity doesn't restrict CPU mask, sched_getaffinity(999999) returns 32 vs ESRCH",
    ),
    # --- Batch 10: Sockets, SCM_RIGHTS & Batched Messaging ---
    # Note: af_unix/scm_rights.c, af_unix/unix_connect.c, af_unix/diag_uid.c,
    # af_unix/scm_rights_denial_lsm.c, and net/bind_wildcard.c / reuseport_dualstack.c
    # are excluded because they require unshare(CLONE_NEWNET), AF_NETLINK, or BPF LSM.
    KselftestCase(
        name="net_unix_connreset",
        sources=("net/af_unix/unix_connreset.c",),
        compiler="gcc",
        cflags=(),
        timeout=30.0,
        gate=False,
        note="2/9 pass (stream/seqpacket EOF); fails ECONNRESET on unread data/closed embryo (0 vs ECONNRESET) and AF_UNIX SOCK_DGRAM unsupported",
    ),
    KselftestCase(
        name="net_unix_listen",
        sources=("net/af_unix/unix_listen.c",),
        compiler="gcc",
        cflags=(),
        timeout=30.0,
        gate=False,
        note="10/16 pass (pathname stream/seqpacket + unbound EINVAL); AF_UNIX abstract address bind fails (-1)",
    ),
    KselftestCase(
        name="net_unix_scm_inq",
        sources=("net/af_unix/scm_inq.c",),
        compiler="gcc",
        cflags=(),
        timeout=30.0,
        gate=False,
        note="0/6 pass: SCM_INQ cmsg absent on stream, AF_UNIX SOCK_DGRAM unsupported, SEQPACKET SO_INQ returns 0 vs ENOPROTOOPT",
    ),
    KselftestCase(
        name="net_unix_so_peek_off",
        sources=("net/af_unix/so_peek_off.c",),
        compiler="gcc",
        cflags=("-D_GNU_SOURCE",),
        timeout=30.0,
        gate=False,
        note="0/15 pass: SO_PEEK_OFF offset remains 0 on MSG_PEEK, AF_UNIX SOCK_DGRAM unsupported, blocking async child recv fails (-1)",
    ),
    KselftestCase(
        name="net_socket",
        sources=("net/socket.c",),
        compiler="gcc",
        cflags=("-D_GNU_SOURCE",),
        timeout=30.0,
        gate=False,
        note="Fails: socket(AF_INET, SOCK_STREAM, IPPROTO_UDP) succeeds instead of returning EPROTONOSUPPORT",
    ),
    KselftestCase(
        name="net_sk_bind_sendto_listen",
        sources=("net/sk_bind_sendto_listen.c",),
        compiler="gcc",
        cflags=(),
        timeout=30.0,
        gate=False,
        note="Fails: second AF_INET6 socket bind(SO_REUSEADDR) after MSG_FASTOPEN fails with EADDRINUSE",
    ),
    KselftestCase(
        name="net_sk_connect_zero_addr",
        sources=("net/sk_connect_zero_addr.c",),
        compiler="gcc",
        cflags=(),
        timeout=30.0,
        gate=True,
        note="Upstream Linux sk_connect_zero_addr: AF_INET6 :: bind/listen/connect passes cleanly",
    ),
    KselftestCase(
        name="net_sk_so_peek_off",
        sources=("net/sk_so_peek_off.c",),
        compiler="gcc",
        cflags=(),
        timeout=30.0,
        gate=False,
        note="Fails: initial getsockopt(SO_PEEK_OFF) is not -1 across TCP/UDP IPv4/IPv6",
    ),
    KselftestCase(
        name="net_reuseaddr_conflict",
        sources=("net/reuseaddr_conflict.c",),
        compiler="gcc",
        cflags=(),
        timeout=30.0,
        gate=False,
        note="Fails: INADDR_ANY bind with SO_REUSEADDR succeeds despite conflict with listening 127.0.0.1 socket",
    ),
    KselftestCase(
        name="libc_test_socket",
        sources=("libc-test/socket.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test",),
        timeout=30.0,
        gate=True,
        note="musl libc-test socket.c passes cleanly (UDP loopback + TCP SOCK_CLOEXEC/SOCK_NONBLOCK accept)",
    ),
    KselftestCase(
        name="libc_test_inet_pton",
        sources=("libc-test/inet_pton.c", "libc-test/print.c"),
        compiler="gcc",
        cflags=("-Ilibc-test",),
        timeout=30.0,
        gate=True,
        note="musl libc-test inet_pton.c passes cleanly (IPv4/IPv6 inet_pton/inet_ntop/inet_addr/inet_ntoa)",
    ),
    KselftestCase(
        name="net_sock_unix",
        sources=("net_sock/unix_sock_test.c",),
        compiler="gcc",
        cflags=(),
        timeout=30.0,
        gate=False,
        note="0/5 subtests pass (SCM_RIGHTS FD passing+CLOEXEC+CTRUNC & stream/seqpacket/pathname pass); fails socket/socketpair arg validation, accept4 bad flags (returns EAGAIN / hangs if blocking), connect EISCONN, DGRAM/abstract unsupported, pathname getsockname empty, SHUT_RD EPIPE, MSG_PEEK SCM_RIGHTS",
    ),
    KselftestCase(
        name="net_sock_inet_tcp_udp",
        sources=("net_sock/inet_tcp_udp_test.c",),
        compiler="gcc",
        cflags=(),
        timeout=30.0,
        gate=False,
        note="2/4 pass (ipv4_tcp_econnrefused + ipv6_loopback_tcp_udp); fails duplicate bind EADDRINUSE, UDP MSG_PEEK consuming datagram, and UDP MSG_TRUNC length (4 vs 9)",
    ),
    KselftestCase(
        name="net_sock_sockopt_mmsg",
        sources=("net_sock/sockopt_mmsg_test.c",),
        compiler="gcc",
        cflags=(),
        timeout=30.0,
        gate=False,
        note="1/3 pass (recvmmsg_timeout_waitforone_and_errors); fails SO_TYPE/SO_REUSEADDR/SO_KEEPALIVE/bad-opt/bad-level/EBADF(->ENOTSOCK) in setsockopt/getsockopt, and sendmmsg(3)/recvmmsg returns 1 msg ('m222') instead of 3",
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
    elif case.name == "timers_set_timer_lat":
        summary.passed = sum(1 for l in output.splitlines() if l.strip().endswith("[OK]"))
        for l in output.splitlines():
            if l.strip().endswith("[FAILED]"):
                summary.failed += 1
                summary.failures.append(l.strip())
    elif case.name == "mm_va_high_addr_switch":
        summary.passed = sum(1 for l in output.splitlines() if l.endswith(" - OK"))
        for l in output.splitlines():
            if l.endswith(" - FAILED"):
                summary.failed += 1
                summary.failures.append(l.strip())
    elif case.name in ("mm_thuge_gen", "mm_map_populate"):
        if rc == KSFT_PASS and summary.failed == 0:
            if "No GB pages available" in output or "Not enough huge pages" in output:
                summary.skipped = 1
            else:
                summary.passed = 1
    elif case.name.startswith("libc_test_"):
        for l in output.splitlines():
            if " failed:" in l or re.search(r"\.c:\d+:", l):
                summary.failed += 1
                summary.failures.append(l.strip())
        if rc == KSFT_PASS and summary.failed == 0:
            summary.passed = 1

    if summary.bailout and summary.failed == 0:
        summary.failed = 1
    elif rc not in (KSFT_PASS, KSFT_SKIP) and summary.failed == 0:
        summary.failed = 1

    return summary


def stage_execveat_companion(bin_path: Path, build_dir: Path) -> Path:
    env_dir = build_dir / "exec_env"
    if env_dir.exists():
        shutil.rmtree(env_dir)
    (env_dir / "subdir").mkdir(parents=True, exist_ok=True)

    exe_dst = env_dir / "execveat"
    shutil.copy2(bin_path, exe_dst)
    os.chmod(exe_dst, 0o755)

    denatured = env_dir / "execveat.denatured"
    shutil.copy2(bin_path, denatured)
    os.chmod(denatured, 0o644)

    (env_dir / "execveat.symlink").symlink_to("execveat")

    mk = env_dir / "Makefile"
    mk.write_text("all:\n\techo dummy\n")
    os.chmod(mk, 0o644)

    script = env_dir / "script"
    script.write_text("#!/bin/bash\nexit $*\n")
    os.chmod(script, 0o755)
    return env_dir


def run_case(case: KselftestCase, bin_path: Path, build_dir: Path, *, no_kvm: bool) -> RunSummary:
    cmd = [sys.executable, str(LEXKERNEL_RUN), "--timeout", str(case.timeout)]
    if no_kvm:
        cmd.append("--no-kvm")
    if case.stage_execveat_env:
        env_dir = stage_execveat_companion(bin_path, build_dir)
        cmd.extend(["--copy-in", f"{env_dir}:exec_env"])
    if case.cwd:
        cmd.extend(["--cwd", case.cwd])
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
    parser = argparse.ArgumentParser(description="Run upstream Linux kselftests (Batches 1-10) on LexKernel.")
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
            s = run_case(case, bin_path, build_dir, no_kvm=args.no_kvm)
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
