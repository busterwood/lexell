# LexKernel Linux x86-64 Syscall Compatibility Map

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [Linux Binary Compatibility](linux-compatibility.md)*

> **Generated file — do not edit by hand.** Source of truth: `lexell/kernel-poc/kernel/*.lxl`, the `onSyscallTrap` dispatch in `lexell/kernel-poc/kernel/syscall.lxl`, and the Linux x86-64 UAPI snapshot in `lexell/kernel-poc/tools/linux_x86_64_syscalls.txt`.
> Regenerate with `python3 lexell/kernel-poc/tools/gen_syscall_compat.py`; verify with `python3 lexell/kernel-poc/tools/gen_syscall_compat.py --check`.

## Summary

- **Linux x86-64 ABI calls in table:** `386` (syscall numbers `0–472`; snapshot of Linux `asm/unistd_64.h`).
- **Supported:** `214` (55.4%) — a matching dispatch arm exists in `kernel/syscall.lxl`.
- **Not supported:** `172` (44.6%) — no Linux ABI handler.
- **Lexell-native syscalls:** `28` (listed [below](#lexell-native-syscalls-not-linux-abi); these are not Linux ABI calls).
- **Linux numbers shadowed by Lexell-native syscalls:** `21` (450, 451, 452, 453, 454, 455, 456, 457, 459, 460, 461, 462, 463, 465, 466, 467, 468, 469, 470, 471, 472).

## How to read the map

- **Supported** means the number has a dispatch arm in `kernel/syscall.lxl` (`onSyscallTrap`) or a helper it calls. Some supported handlers implement a subset of Linux flags/options; check the handler when a program depends on an unusual option.
- **Not supported** means there is no Linux ABI handler. Unless the row names a native alternative, there is no automatic fallback: it returns `-ENOSYS` (errno `38`), logs `[core 0] -ENOSYS sysno=<n>` to the serial console, and resumes the task.
- **Serial logging is suppressed** for `get_mempolicy` (239) and `io_uring_setup` (425); both still return `-ENOSYS`.
- **Number collisions:** Lexell-native syscalls occupy numbers `450–478`, overlapping Linux x86-64 numbers `450–472`. Those Linux rows are marked *Not supported (number collision)*: calling one invokes the Lexell-native handler, not `-ENOSYS`. (Linux `458` and `464` have no Lexell handler and do return `-ENOSYS`.)
- Linux 32-bit `ia32` emulation is not implemented; this map covers the x86-64 ABI (`asm/unistd_64.h`) only. There is no Linux `ebpf`/netlink/netfilter stack; `setsockopt` implements only the socket options used by supported network software.

## Supported Linux ABI calls (214)

The dispatched Linux syscalls in number order. The full table below maps every Linux x86-64 ABI number, including unsupported calls and their behavior.

```text
read, write, open, close, stat, fstat, lstat, poll, lseek, mmap, mprotect, munmap, brk,
rt_sigaction, rt_sigprocmask, rt_sigreturn, ioctl, pread64, pwrite64, readv, writev, access, pipe,
select, sched_yield, mremap, msync, mincore, madvise, shmget, shmat, shmctl, dup, dup2, nanosleep,
getitimer, alarm, setitimer, getpid, sendfile, socket, connect, accept, sendto, recvfrom, sendmsg,
recvmsg, shutdown, bind, listen, getsockname, getpeername, socketpair, setsockopt, getsockopt,
clone, fork, vfork, execve, exit, wait4, kill, uname, shmdt, fcntl, flock, fsync, fdatasync,
truncate, ftruncate, getcwd, chdir, fchdir, rename, mkdir, rmdir, link, unlink, symlink, readlink,
chmod, fchmod, chown, fchown, lchown, umask, gettimeofday, getrlimit, getrusage, sysinfo, times,
getuid, getgid, setuid, setgid, geteuid, getegid, setpgid, getppid, getpgrp, setsid, setreuid,
setregid, getgroups, setresuid, getresuid, setresgid, getresgid, getpgid, getsid, capget, capset,
rt_sigpending, sigaltstack, statfs, fstatfs, getpriority, setpriority, sched_setparam,
sched_getparam, sched_setscheduler, sched_getscheduler, sched_get_priority_max,
sched_get_priority_min, mlock, munlock, mlockall, munlockall, prctl, arch_prctl, chroot, reboot,
sethostname, gettid, setxattr, lsetxattr, fsetxattr, getxattr, lgetxattr, fgetxattr, listxattr,
llistxattr, flistxattr, removexattr, lremovexattr, fremovexattr, tkill, time, futex,
sched_setaffinity, sched_getaffinity, epoll_create, getdents64, set_tid_address, fadvise64,
clock_settime, clock_gettime, clock_getres, clock_nanosleep, exit_group, epoll_wait, epoll_ctl,
tgkill, inotify_init, inotify_add_watch, inotify_rm_watch, openat, mkdirat, fchownat, newfstatat,
unlinkat, renameat, linkat, symlinkat, readlinkat, fchmodat, faccessat, pselect6, ppoll,
set_robust_list, get_robust_list, sync_file_range, utimensat, epoll_pwait, signalfd, timerfd_create,
eventfd, fallocate, timerfd_settime, timerfd_gettime, accept4, signalfd4, eventfd2, epoll_create1,
dup3, pipe2, inotify_init1, preadv, pwritev, prlimit64, getcpu, renameat2, seccomp, getrandom,
memfd_create, membarrier, copy_file_range, preadv2, pwritev2, statx, rseq, clone3, close_range,
faccessat2
```

## Full Linux x86-64 syscall table

### Syscalls 0–99 (90/100 supported)

| # | Linux syscall | LexKernel status | If called / LexKernel alternative |
|---:|---|---|---|
| 0 | `read` | Supported | Handled by the Linux ABI dispatcher. |
| 1 | `write` | Supported | Handled by the Linux ABI dispatcher. |
| 2 | `open` | Supported | Handled by the Linux ABI dispatcher. |
| 3 | `close` | Supported | Handled by the Linux ABI dispatcher. |
| 4 | `stat` | Supported | Handled by the Linux ABI dispatcher. |
| 5 | `fstat` | Supported | Handled by the Linux ABI dispatcher. |
| 6 | `lstat` | Supported | Handled by the Linux ABI dispatcher. |
| 7 | `poll` | Supported | Handled by the Linux ABI dispatcher. |
| 8 | `lseek` | Supported | Handled by the Linux ABI dispatcher. |
| 9 | `mmap` | Supported | Handled by the Linux ABI dispatcher. |
| 10 | `mprotect` | Supported | Handled by the Linux ABI dispatcher. |
| 11 | `munmap` | Supported | Handled by the Linux ABI dispatcher. |
| 12 | `brk` | Supported | Handled by the Linux ABI dispatcher. |
| 13 | `rt_sigaction` | Supported | Handled by the Linux ABI dispatcher. |
| 14 | `rt_sigprocmask` | Supported | Handled by the Linux ABI dispatcher. |
| 15 | `rt_sigreturn` | Supported | Handled by the Linux ABI dispatcher. |
| 16 | `ioctl` | Supported | Handled by the Linux ABI dispatcher. |
| 17 | `pread64` | Supported | Handled by the Linux ABI dispatcher. |
| 18 | `pwrite64` | Supported | Handled by the Linux ABI dispatcher. |
| 19 | `readv` | Supported | Handled by the Linux ABI dispatcher. |
| 20 | `writev` | Supported | Handled by the Linux ABI dispatcher. |
| 21 | `access` | Supported | Handled by the Linux ABI dispatcher. |
| 22 | `pipe` | Supported | Handled by the Linux ABI dispatcher. |
| 23 | `select` | Supported | Handled by the Linux ABI dispatcher. |
| 24 | `sched_yield` | Supported | Handled by the Linux ABI dispatcher. |
| 25 | `mremap` | Supported | Handled by the Linux ABI dispatcher. |
| 26 | `msync` | Supported | Handled by the Linux ABI dispatcher. |
| 27 | `mincore` | Supported | Handled by the Linux ABI dispatcher. |
| 28 | `madvise` | Supported | Handled by the Linux ABI dispatcher. |
| 29 | `shmget` | Supported | Handled by the Linux ABI dispatcher. |
| 30 | `shmat` | Supported | Handled by the Linux ABI dispatcher. |
| 31 | `shmctl` | Supported | Handled by the Linux ABI dispatcher. |
| 32 | `dup` | Supported | Handled by the Linux ABI dispatcher. |
| 33 | `dup2` | Supported | Handled by the Linux ABI dispatcher. |
| 34 | `pause` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=34`. |
| 35 | `nanosleep` | Supported | Handled by the Linux ABI dispatcher. |
| 36 | `getitimer` | Supported | Handled by the Linux ABI dispatcher. |
| 37 | `alarm` | Supported | Handled by the Linux ABI dispatcher. |
| 38 | `setitimer` | Supported | Handled by the Linux ABI dispatcher. |
| 39 | `getpid` | Supported | Handled by the Linux ABI dispatcher. |
| 40 | `sendfile` | Supported | Handled by the Linux ABI dispatcher. |
| 41 | `socket` | Supported | Handled by the Linux ABI dispatcher. |
| 42 | `connect` | Supported | Handled by the Linux ABI dispatcher. |
| 43 | `accept` | Supported | Handled by the Linux ABI dispatcher. |
| 44 | `sendto` | Supported | Handled by the Linux ABI dispatcher. |
| 45 | `recvfrom` | Supported | Handled by the Linux ABI dispatcher. |
| 46 | `sendmsg` | Supported | Handled by the Linux ABI dispatcher (TCP/UDP/AF_UNIX `SOCK_STREAM` & `SOCK_SEQPACKET` binary framing, plus `SOL_SOCKET`/`SCM_RIGHTS` FD passing). |
| 47 | `recvmsg` | Supported | Handled by the Linux ABI dispatcher (TCP/UDP/AF_UNIX `SOCK_STREAM` & `SOCK_SEQPACKET`, `MSG_PEEK`, `MSG_TRUNC`, `MSG_CTRUNC`, `SOL_SOCKET`/`SCM_RIGHTS`, `MSG_CMSG_CLOEXEC`). |
| 48 | `shutdown` | Supported | Handled by the Linux ABI dispatcher. |
| 49 | `bind` | Supported | Handled by the Linux ABI dispatcher. |
| 50 | `listen` | Supported | Handled by the Linux ABI dispatcher. |
| 51 | `getsockname` | Supported | Handled by the Linux ABI dispatcher. |
| 52 | `getpeername` | Supported | Handled by the Linux ABI dispatcher. |
| 53 | `socketpair` | Supported | Handled by the Linux ABI dispatcher. |
| 54 | `setsockopt` | Supported | Handled by the Linux ABI dispatcher. |
| 55 | `getsockopt` | Supported | Handled by the Linux ABI dispatcher. |
| 56 | `clone` | Supported | Handled by the Linux ABI dispatcher. |
| 57 | `fork` | Supported | Handled by the Linux ABI dispatcher. |
| 58 | `vfork` | Supported | Handled by the Linux ABI dispatcher. |
| 59 | `execve` | Supported | Handled by the Linux ABI dispatcher. |
| 60 | `exit` | Supported | Handled by the Linux ABI dispatcher. |
| 61 | `wait4` | Supported | Handled by the Linux ABI dispatcher. |
| 62 | `kill` | Supported | Handled by the Linux ABI dispatcher. |
| 63 | `uname` | Supported | Handled by the Linux ABI dispatcher. |
| 64 | `semget` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=64`. |
| 65 | `semop` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=65`. |
| 66 | `semctl` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=66`. |
| 67 | `shmdt` | Supported | Handled by the Linux ABI dispatcher. |
| 68 | `msgget` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=68`. |
| 69 | `msgsnd` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=69`. |
| 70 | `msgrcv` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=70`. |
| 71 | `msgctl` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=71`. |
| 72 | `fcntl` | Supported | Handled by the Linux ABI dispatcher. |
| 73 | `flock` | Supported | Handled by the Linux ABI dispatcher. |
| 74 | `fsync` | Supported | Handled by the Linux ABI dispatcher. |
| 75 | `fdatasync` | Supported | Handled by the Linux ABI dispatcher. |
| 76 | `truncate` | Supported | Handled by the Linux ABI dispatcher. |
| 77 | `ftruncate` | Supported | Handled by the Linux ABI dispatcher. |
| 78 | `getdents` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=78`. Use `getdents64` (217), which is supported. |
| 79 | `getcwd` | Supported | Handled by the Linux ABI dispatcher. |
| 80 | `chdir` | Supported | Handled by the Linux ABI dispatcher. |
| 81 | `fchdir` | Supported | Handled by the Linux ABI dispatcher. |
| 82 | `rename` | Supported | Handled by the Linux ABI dispatcher. |
| 83 | `mkdir` | Supported | Handled by the Linux ABI dispatcher. |
| 84 | `rmdir` | Supported | Handled by the Linux ABI dispatcher. |
| 85 | `creat` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=85`. |
| 86 | `link` | Supported | Handled by the Linux ABI dispatcher. |
| 87 | `unlink` | Supported | Handled by the Linux ABI dispatcher. |
| 88 | `symlink` | Supported | Handled by the Linux ABI dispatcher. |
| 89 | `readlink` | Supported | Handled by the Linux ABI dispatcher. |
| 90 | `chmod` | Supported | Handled by the Linux ABI dispatcher. |
| 91 | `fchmod` | Supported | Handled by the Linux ABI dispatcher. |
| 92 | `chown` | Supported | Handled by the Linux ABI dispatcher. |
| 93 | `fchown` | Supported | Handled by the Linux ABI dispatcher. |
| 94 | `lchown` | Supported | Handled by the Linux ABI dispatcher. |
| 95 | `umask` | Supported | Handled by the Linux ABI dispatcher. |
| 96 | `gettimeofday` | Supported | Handled by the Linux ABI dispatcher. |
| 97 | `getrlimit` | Supported | Handled by the Linux ABI dispatcher. |
| 98 | `getrusage` | Supported | Handled by the Linux ABI dispatcher. |
| 99 | `sysinfo` | Supported | Handled by the Linux ABI dispatcher. |

### Syscalls 100–199 (56/100 supported)

| # | Linux syscall | LexKernel status | If called / LexKernel alternative |
|---:|---|---|---|
| 100 | `times` | Supported | Handled by the Linux ABI dispatcher. |
| 101 | `ptrace` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=101`. |
| 102 | `getuid` | Supported | Handled by the Linux ABI dispatcher. |
| 103 | `syslog` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=103`. |
| 104 | `getgid` | Supported | Handled by the Linux ABI dispatcher. |
| 105 | `setuid` | Supported | Handled by the Linux ABI dispatcher. |
| 106 | `setgid` | Supported | Handled by the Linux ABI dispatcher. |
| 107 | `geteuid` | Supported | Handled by the Linux ABI dispatcher. |
| 108 | `getegid` | Supported | Handled by the Linux ABI dispatcher. |
| 109 | `setpgid` | Supported | Handled by the Linux ABI dispatcher. |
| 110 | `getppid` | Supported | Handled by the Linux ABI dispatcher. |
| 111 | `getpgrp` | Supported | Handled by the Linux ABI dispatcher. |
| 112 | `setsid` | Supported | Handled by the Linux ABI dispatcher. |
| 113 | `setreuid` | Supported | Handled by the Linux ABI dispatcher. |
| 114 | `setregid` | Supported | Handled by the Linux ABI dispatcher. |
| 115 | `getgroups` | Supported | Handled by the Linux ABI dispatcher. |
| 116 | `setgroups` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=116`. |
| 117 | `setresuid` | Supported | Handled by the Linux ABI dispatcher. |
| 118 | `getresuid` | Supported | Handled by the Linux ABI dispatcher. |
| 119 | `setresgid` | Supported | Handled by the Linux ABI dispatcher. |
| 120 | `getresgid` | Supported | Handled by the Linux ABI dispatcher. |
| 121 | `getpgid` | Supported | Handled by the Linux ABI dispatcher. |
| 122 | `setfsuid` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=122`. |
| 123 | `setfsgid` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=123`. |
| 124 | `getsid` | Supported | Handled by the Linux ABI dispatcher. |
| 125 | `capget` | Supported | Handled by the Linux ABI dispatcher. |
| 126 | `capset` | Supported | Handled by the Linux ABI dispatcher. |
| 127 | `rt_sigpending` | Supported | Handled by the Linux ABI dispatcher. |
| 128 | `rt_sigtimedwait` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=128`. |
| 129 | `rt_sigqueueinfo` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=129`. |
| 130 | `rt_sigsuspend` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=130`. |
| 131 | `sigaltstack` | Supported | Handled by the Linux ABI dispatcher. |
| 132 | `utime` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=132`. |
| 133 | `mknod` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=133`. |
| 134 | `uselib` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=134`. |
| 135 | `personality` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=135`. |
| 136 | `ustat` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=136`. |
| 137 | `statfs` | Supported | Handled by the Linux ABI dispatcher. |
| 138 | `fstatfs` | Supported | Handled by the Linux ABI dispatcher. |
| 139 | `sysfs` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=139`. |
| 140 | `getpriority` | Supported | Handled by the Linux ABI dispatcher. |
| 141 | `setpriority` | Supported | Handled by the Linux ABI dispatcher. |
| 142 | `sched_setparam` | Supported | Handled by the Linux ABI dispatcher. |
| 143 | `sched_getparam` | Supported | Handled by the Linux ABI dispatcher. |
| 144 | `sched_setscheduler` | Supported | Handled by the Linux ABI dispatcher. |
| 145 | `sched_getscheduler` | Supported | Handled by the Linux ABI dispatcher. |
| 146 | `sched_get_priority_max` | Supported | Handled by the Linux ABI dispatcher. |
| 147 | `sched_get_priority_min` | Supported | Handled by the Linux ABI dispatcher. |
| 148 | `sched_rr_get_interval` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=148`. |
| 149 | `mlock` | Supported | Handled by the Linux ABI dispatcher. |
| 150 | `munlock` | Supported | Handled by the Linux ABI dispatcher. |
| 151 | `mlockall` | Supported | Handled by the Linux ABI dispatcher. |
| 152 | `munlockall` | Supported | Handled by the Linux ABI dispatcher. |
| 153 | `vhangup` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=153`. |
| 154 | `modify_ldt` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=154`. |
| 155 | `pivot_root` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=155`. No mount-namespace ABI; `chroot` (161) is supported. |
| 156 | `_sysctl` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=156`. |
| 157 | `prctl` | Supported | Handled by the Linux ABI dispatcher. |
| 158 | `arch_prctl` | Supported | Handled by the Linux ABI dispatcher (`ARCH_SET_FS`; other sub-ops return `-EINVAL`). |
| 159 | `adjtimex` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=159`. |
| 160 | `setrlimit` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=160`. Use `prlimit64` (302), which is supported. |
| 161 | `chroot` | Supported | Handled by the Linux ABI dispatcher. |
| 162 | `sync` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=162`. |
| 163 | `acct` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=163`. |
| 164 | `settimeofday` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=164`. Use `clock_settime` (227) with `CLOCK_REALTIME`. |
| 165 | `mount` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=165`. LexKernel storage is mounted through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 465 / `SYS_LEXELL_FS_POLL` 466), not Linux `mount(2)`. |
| 166 | `umount2` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=166`. LexKernel storage is managed by Ring-3 `lexfsd`; there is no `umount2` ABI. |
| 167 | `swapon` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=167`. No swap subsystem is implemented. |
| 168 | `swapoff` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=168`. No swap subsystem is implemented. |
| 169 | `reboot` | Supported | Handled by the Linux ABI dispatcher. |
| 170 | `sethostname` | Supported | Handled by the Linux ABI dispatcher. |
| 171 | `setdomainname` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=171`. |
| 172 | `iopl` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=172`. |
| 173 | `ioperm` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=173`. |
| 174 | `create_module` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=174`. |
| 175 | `init_module` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=175`. No Linux kernel modules; drivers run in Ring 3 and live kernel updates use `SYS_LEXELL_KEXEC_CORE` (456). |
| 176 | `delete_module` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=176`. No Linux kernel modules; drivers run in Ring 3 and live kernel updates use `SYS_LEXELL_KEXEC_CORE` (456). |
| 177 | `get_kernel_syms` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=177`. |
| 178 | `query_module` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=178`. |
| 179 | `quotactl` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=179`. |
| 180 | `nfsservctl` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=180`. |
| 181 | `getpmsg` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=181`. |
| 182 | `putpmsg` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=182`. |
| 183 | `afs_syscall` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=183`. |
| 184 | `tuxcall` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=184`. |
| 185 | `security` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=185`. |
| 186 | `gettid` | Supported | Handled by the Linux ABI dispatcher. |
| 187 | `readahead` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=187`. Use `fadvise64` (221), which is supported. |
| 188 | `setxattr` | Supported | Handled by the Linux ABI dispatcher. |
| 189 | `lsetxattr` | Supported | Handled by the Linux ABI dispatcher. |
| 190 | `fsetxattr` | Supported | Handled by the Linux ABI dispatcher. |
| 191 | `getxattr` | Supported | Handled by the Linux ABI dispatcher. |
| 192 | `lgetxattr` | Supported | Handled by the Linux ABI dispatcher. |
| 193 | `fgetxattr` | Supported | Handled by the Linux ABI dispatcher. |
| 194 | `listxattr` | Supported | Handled by the Linux ABI dispatcher. |
| 195 | `llistxattr` | Supported | Handled by the Linux ABI dispatcher. |
| 196 | `flistxattr` | Supported | Handled by the Linux ABI dispatcher. |
| 197 | `removexattr` | Supported | Handled by the Linux ABI dispatcher. |
| 198 | `lremovexattr` | Supported | Handled by the Linux ABI dispatcher. |
| 199 | `fremovexattr` | Supported | Handled by the Linux ABI dispatcher. |

### Syscalls 200–299 (53/100 supported)

| # | Linux syscall | LexKernel status | If called / LexKernel alternative |
|---:|---|---|---|
| 200 | `tkill` | Supported | Handled by the Linux ABI dispatcher. |
| 201 | `time` | Supported | Handled by the Linux ABI dispatcher. |
| 202 | `futex` | Supported | Handled by the Linux ABI dispatcher. |
| 203 | `sched_setaffinity` | Supported | Handled by the Linux ABI dispatcher. |
| 204 | `sched_getaffinity` | Supported | Handled by the Linux ABI dispatcher. |
| 205 | `set_thread_area` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=205`. |
| 206 | `io_setup` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=206`. Legacy AIO is not supported; use blocking I/O or `LexRing` (`SYS_LEXELL_SETUP_RINGS` 450). |
| 207 | `io_destroy` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=207`. Legacy AIO is not supported; use blocking I/O or `LexRing` (`SYS_LEXELL_SETUP_RINGS` 450). |
| 208 | `io_getevents` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=208`. Legacy AIO is not supported; use blocking I/O or `LexRing` (`SYS_LEXELL_SETUP_RINGS` 450). |
| 209 | `io_submit` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=209`. Legacy AIO is not supported; use blocking I/O or `LexRing` (`SYS_LEXELL_SETUP_RINGS` 450). |
| 210 | `io_cancel` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=210`. Legacy AIO is not supported; use blocking I/O or `LexRing` (`SYS_LEXELL_SETUP_RINGS` 450). |
| 211 | `get_thread_area` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=211`. |
| 212 | `lookup_dcookie` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=212`. |
| 213 | `epoll_create` | Supported | Handled by the Linux ABI dispatcher. |
| 214 | `epoll_ctl_old` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=214`. |
| 215 | `epoll_wait_old` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=215`. |
| 216 | `remap_file_pages` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=216`. |
| 217 | `getdents64` | Supported | Handled by the Linux ABI dispatcher. |
| 218 | `set_tid_address` | Supported | Handled by the Linux ABI dispatcher. |
| 219 | `restart_syscall` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=219`. |
| 220 | `semtimedop` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=220`. |
| 221 | `fadvise64` | Supported | Handled by the Linux ABI dispatcher. |
| 222 | `timer_create` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=222`. |
| 223 | `timer_settime` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=223`. |
| 224 | `timer_gettime` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=224`. |
| 225 | `timer_getoverrun` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=225`. |
| 226 | `timer_delete` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=226`. |
| 227 | `clock_settime` | Supported | Handled by the Linux ABI dispatcher. |
| 228 | `clock_gettime` | Supported | Handled by the Linux ABI dispatcher. |
| 229 | `clock_getres` | Supported | Handled by the Linux ABI dispatcher. |
| 230 | `clock_nanosleep` | Supported | Handled by the Linux ABI dispatcher. |
| 231 | `exit_group` | Supported | Handled by the Linux ABI dispatcher. |
| 232 | `epoll_wait` | Supported | Handled by the Linux ABI dispatcher. |
| 233 | `epoll_ctl` | Supported | Handled by the Linux ABI dispatcher. |
| 234 | `tgkill` | Supported | Handled by the Linux ABI dispatcher. |
| 235 | `utimes` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=235`. |
| 236 | `vserver` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=236`. |
| 237 | `mbind` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=237`. No NUMA policy ABI is implemented. |
| 238 | `set_mempolicy` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=238`. No NUMA policy ABI is implemented. |
| 239 | `get_mempolicy` | Not supported | `-ENOSYS` (`-38`); serial log suppressed (quiet probe). No NUMA policy ABI is implemented. |
| 240 | `mq_open` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=240`. |
| 241 | `mq_unlink` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=241`. |
| 242 | `mq_timedsend` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=242`. |
| 243 | `mq_timedreceive` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=243`. |
| 244 | `mq_notify` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=244`. |
| 245 | `mq_getsetattr` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=245`. |
| 246 | `kexec_load` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=246`. Live kernel replacement uses signed `SYS_LEXELL_KEXEC_CORE` (456) via LexPlex operators. |
| 247 | `waitid` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=247`. |
| 248 | `add_key` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=248`. |
| 249 | `request_key` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=249`. |
| 250 | `keyctl` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=250`. |
| 251 | `ioprio_set` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=251`. |
| 252 | `ioprio_get` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=252`. |
| 253 | `inotify_init` | Supported | Handled by the Linux ABI dispatcher. |
| 254 | `inotify_add_watch` | Supported | Handled by the Linux ABI dispatcher. |
| 255 | `inotify_rm_watch` | Supported | Handled by the Linux ABI dispatcher. |
| 256 | `migrate_pages` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=256`. No NUMA policy ABI is implemented. |
| 257 | `openat` | Supported | Handled by the Linux ABI dispatcher. |
| 258 | `mkdirat` | Supported | Handled by the Linux ABI dispatcher. |
| 259 | `mknodat` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=259`. |
| 260 | `fchownat` | Supported | Handled by the Linux ABI dispatcher. |
| 261 | `futimesat` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=261`. |
| 262 | `newfstatat` | Supported | Handled by the Linux ABI dispatcher. |
| 263 | `unlinkat` | Supported | Handled by the Linux ABI dispatcher. |
| 264 | `renameat` | Supported | Handled by the Linux ABI dispatcher. |
| 265 | `linkat` | Supported | Handled by the Linux ABI dispatcher. |
| 266 | `symlinkat` | Supported | Handled by the Linux ABI dispatcher. |
| 267 | `readlinkat` | Supported | Handled by the Linux ABI dispatcher. |
| 268 | `fchmodat` | Supported | Handled by the Linux ABI dispatcher. |
| 269 | `faccessat` | Supported | Handled by the Linux ABI dispatcher. |
| 270 | `pselect6` | Supported | Handled by the Linux ABI dispatcher. |
| 271 | `ppoll` | Supported | Handled by the Linux ABI dispatcher. |
| 272 | `unshare` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=272`. |
| 273 | `set_robust_list` | Supported | Handled by the Linux ABI dispatcher. |
| 274 | `get_robust_list` | Supported | Handled by the Linux ABI dispatcher. |
| 275 | `splice` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=275`. |
| 276 | `tee` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=276`. |
| 277 | `sync_file_range` | Supported | Handled by the Linux ABI dispatcher. |
| 278 | `vmsplice` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=278`. |
| 279 | `move_pages` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=279`. No NUMA policy ABI is implemented. |
| 280 | `utimensat` | Supported | Handled by the Linux ABI dispatcher. |
| 281 | `epoll_pwait` | Supported | Handled by the Linux ABI dispatcher. |
| 282 | `signalfd` | Supported | Handled by the Linux ABI dispatcher. |
| 283 | `timerfd_create` | Supported | Handled by the Linux ABI dispatcher. |
| 284 | `eventfd` | Supported | Handled by the Linux ABI dispatcher. |
| 285 | `fallocate` | Supported | Handled by the Linux ABI dispatcher. |
| 286 | `timerfd_settime` | Supported | Handled by the Linux ABI dispatcher. |
| 287 | `timerfd_gettime` | Supported | Handled by the Linux ABI dispatcher. |
| 288 | `accept4` | Supported | Handled by the Linux ABI dispatcher. |
| 289 | `signalfd4` | Supported | Handled by the Linux ABI dispatcher. |
| 290 | `eventfd2` | Supported | Handled by the Linux ABI dispatcher. |
| 291 | `epoll_create1` | Supported | Handled by the Linux ABI dispatcher. |
| 292 | `dup3` | Supported | Handled by the Linux ABI dispatcher. |
| 293 | `pipe2` | Supported | Handled by the Linux ABI dispatcher. |
| 294 | `inotify_init1` | Supported | Handled by the Linux ABI dispatcher. |
| 295 | `preadv` | Supported | Handled by the Linux ABI dispatcher. |
| 296 | `pwritev` | Supported | Handled by the Linux ABI dispatcher. |
| 297 | `rt_tgsigqueueinfo` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=297`. |
| 298 | `perf_event_open` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=298`. No perf-event ABI is implemented. |
| 299 | `recvmmsg` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=299`. |

### Syscalls 300–399 (12/37 supported)

| # | Linux syscall | LexKernel status | If called / LexKernel alternative |
|---:|---|---|---|
| 300 | `fanotify_init` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=300`. |
| 301 | `fanotify_mark` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=301`. |
| 302 | `prlimit64` | Supported | Handled by the Linux ABI dispatcher. |
| 303 | `name_to_handle_at` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=303`. |
| 304 | `open_by_handle_at` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=304`. |
| 305 | `clock_adjtime` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=305`. |
| 306 | `syncfs` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=306`. |
| 307 | `sendmmsg` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=307`. |
| 308 | `setns` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=308`. |
| 309 | `getcpu` | Supported | Handled by the Linux ABI dispatcher. |
| 310 | `process_vm_readv` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=310`. Share memory through `mmap`/`PTE_SHARED` or page grants (`SYS_LEXELL_RECV_GRANT` 453). |
| 311 | `process_vm_writev` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=311`. Share memory through `mmap`/`PTE_SHARED` or page grants (`SYS_LEXELL_RECV_GRANT` 453). |
| 312 | `kcmp` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=312`. |
| 313 | `finit_module` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=313`. No Linux kernel modules; drivers run in Ring 3 and live kernel updates use `SYS_LEXELL_KEXEC_CORE` (456). |
| 314 | `sched_setattr` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=314`. |
| 315 | `sched_getattr` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=315`. |
| 316 | `renameat2` | Supported | Handled by the Linux ABI dispatcher. |
| 317 | `seccomp` | Supported | Handled by the Linux ABI dispatcher (`SECCOMP_SET_MODE_STRICT`, stacked cBPF `SECCOMP_SET_MODE_FILTER`, `SECCOMP_GET_ACTION_AVAIL`, plus `prctl(PR_SET_SECCOMP/PR_GET_SECCOMP)`). |
| 318 | `getrandom` | Supported | Handled by the Linux ABI dispatcher. |
| 319 | `memfd_create` | Supported | Handled by the Linux ABI dispatcher (`MFD_CLOEXEC`, `MFD_ALLOW_SEALING`, `fcntl(F_ADD_SEALS/F_GET_SEALS)` with `F_SEAL_SEAL|SHRINK|GROW|WRITE|FUTURE_WRITE`). |
| 320 | `kexec_file_load` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=320`. Live kernel replacement uses signed `SYS_LEXELL_KEXEC_CORE` (456) via LexPlex operators. |
| 321 | `bpf` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=321`. No eBPF subsystem is implemented (`seccomp` 317 classic BPF filters are supported). |
| 322 | `execveat` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=322`. |
| 323 | `userfaultfd` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=323`. No userfaultfd ABI is implemented. |
| 324 | `membarrier` | Supported | Handled by the Linux ABI dispatcher. |
| 325 | `mlock2` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=325`. |
| 326 | `copy_file_range` | Supported | Handled by the Linux ABI dispatcher. |
| 327 | `preadv2` | Supported | Handled by the Linux ABI dispatcher. |
| 328 | `pwritev2` | Supported | Handled by the Linux ABI dispatcher. |
| 329 | `pkey_mprotect` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=329`. |
| 330 | `pkey_alloc` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=330`. |
| 331 | `pkey_free` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=331`. |
| 332 | `statx` | Supported | Handled by the Linux ABI dispatcher. |
| 333 | `io_pgetevents` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=333`. |
| 334 | `rseq` | Supported | Handled by the Linux ABI dispatcher. |
| 335 | `uretprobe` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=335`. |
| 336 | `uprobe` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=336`. |

### Syscalls 400–472 (3/49 supported)

| # | Linux syscall | LexKernel status | If called / LexKernel alternative |
|---:|---|---|---|
| 424 | `pidfd_send_signal` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=424`. No pidfd ABI; use PIDs with `kill`/`tgkill` (62/234) and `wait4` (61). |
| 425 | `io_uring_setup` | Not supported | `-ENOSYS` (`-38`); serial log suppressed (quiet probe). Use zero-syscall `LexRing` instead (`SYS_LEXELL_SETUP_RINGS` 450, `SYS_LEXELL_PARK` 451, `SYS_LEXELL_KICK` 457). |
| 426 | `io_uring_enter` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=426`. Use zero-syscall `LexRing` instead (`SYS_LEXELL_SETUP_RINGS` 450, `SYS_LEXELL_PARK` 451, `SYS_LEXELL_KICK` 457). |
| 427 | `io_uring_register` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=427`. Use zero-syscall `LexRing` instead (`SYS_LEXELL_SETUP_RINGS` 450, `SYS_LEXELL_PARK` 451, `SYS_LEXELL_KICK` 457). |
| 428 | `open_tree` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=428`. No new mount API; mount storage through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 465). |
| 429 | `move_mount` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=429`. No new mount API; mount storage through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 465). |
| 430 | `fsopen` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=430`. No new mount API; mount storage through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 465). |
| 431 | `fsconfig` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=431`. No new mount API; mount storage through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 465). |
| 432 | `fsmount` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=432`. No new mount API; mount storage through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 465). |
| 433 | `fspick` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=433`. No new mount API; mount storage through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 465). |
| 434 | `pidfd_open` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=434`. No pidfd ABI; use PIDs with `wait4` (61) and signals. |
| 435 | `clone3` | Supported | Handled by the Linux ABI dispatcher. |
| 436 | `close_range` | Supported | Handled by the Linux ABI dispatcher. |
| 437 | `openat2` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=437`. Use `openat` (257); `RESOLVE_*` flags are not implemented. |
| 438 | `pidfd_getfd` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=438`. No pidfd file-descriptor transfer ABI. |
| 439 | `faccessat2` | Supported | Handled by the Linux ABI dispatcher. |
| 440 | `process_madvise` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=440`. Use `madvise` (28) on the task's own mappings. |
| 441 | `epoll_pwait2` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=441`. Use `epoll_pwait` (281) or `epoll_wait` (232), which are supported. |
| 442 | `mount_setattr` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=442`. No new mount API; mount storage through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 465). |
| 443 | `quotactl_fd` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=443`. |
| 444 | `landlock_create_ruleset` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=444`. No Landlock ABI; isolation uses LexPlex/LexCAS teams and per-task capabilities. |
| 445 | `landlock_add_rule` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=445`. No Landlock ABI; isolation uses LexPlex/LexCAS teams and per-task capabilities. |
| 446 | `landlock_restrict_self` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=446`. No Landlock ABI; isolation uses LexPlex/LexCAS teams and per-task capabilities. |
| 447 | `memfd_secret` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=447`. `memfd_create` (319) is supported (including `MFD_ALLOW_SEALING` and `F_ADD_SEALS`/`F_GET_SEALS`); secretmem is not. |
| 448 | `process_mrelease` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=448`. No process_mrelease ABI is implemented. |
| 449 | `futex_waitv` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=449`. Use `futex` (202), which is supported. |
| 450 | `set_mempolicy_home_node` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_SETUP_RINGS`; invokes that handler, not Linux ABI (no `-ENOSYS`). |
| 451 | `cachestat` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_PARK`; invokes that handler, not Linux ABI (no `-ENOSYS`). |
| 452 | `fchmodat2` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_SET_ENCLAVE`; invokes that handler, not Linux ABI (no `-ENOSYS`). Use `fchmodat` (268), which is supported. |
| 453 | `map_shadow_stack` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_RECV_GRANT`; invokes that handler, not Linux ABI (no `-ENOSYS`). |
| 454 | `futex_wake` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_RELEASE_GRANT`; invokes that handler, not Linux ABI (no `-ENOSYS`). Use `futex` (202), which is supported. |
| 455 | `futex_wait` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_SHADOW_RECV`; invokes that handler, not Linux ABI (no `-ENOSYS`). Use `futex` (202), which is supported. |
| 456 | `futex_requeue` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_KEXEC_CORE`; invokes that handler, not Linux ABI (no `-ENOSYS`). Use `futex` (202), which is supported. |
| 457 | `statmount` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_KICK`; invokes that handler, not Linux ABI (no `-ENOSYS`). No mount-information API; storage is managed by Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 465). |
| 458 | `listmount` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=458`. No new mount API; mount storage through Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 465). |
| 459 | `lsm_get_self_attr` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_TEST_SOFT_TRAP`; invokes that handler, not Linux ABI (no `-ENOSYS`). |
| 460 | `lsm_set_self_attr` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_VFIO_CLAIM`; invokes that handler, not Linux ABI (no `-ENOSYS`). |
| 461 | `lsm_list_modules` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_VFIO_BIND_IRQ`; invokes that handler, not Linux ABI (no `-ENOSYS`). |
| 462 | `mseal` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_VFIO_RELEASE`; invokes that handler, not Linux ABI (no `-ENOSYS`). |
| 463 | `setxattrat` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_VFIO_POLL_FAULTS`; invokes that handler, not Linux ABI (no `-ENOSYS`). No extended-attribute ABI is implemented. |
| 464 | `getxattrat` | Not supported | `-ENOSYS` (`-38`); serial log `[core 0] -ENOSYS sysno=464`. No extended-attribute ABI is implemented. |
| 465 | `listxattrat` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_FS_MOUNT`; invokes that handler, not Linux ABI (no `-ENOSYS`). No extended-attribute ABI is implemented. |
| 466 | `removexattrat` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_FS_POLL`; invokes that handler, not Linux ABI (no `-ENOSYS`). No extended-attribute ABI is implemented. |
| 467 | `open_tree_attr` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_BLK_BATCH`; invokes that handler, not Linux ABI (no `-ENOSYS`). No new mount API; storage is managed by Ring-3 `lexfsd` (`SYS_LEXELL_FS_MOUNT` 465). |
| 468 | `file_getattr` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_DROP_CAPS`; invokes that handler, not Linux ABI (no `-ENOSYS`). |
| 469 | `file_setattr` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_VM_CREATE`; invokes that handler, not Linux ABI (no `-ENOSYS`). |
| 470 | `listns` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_VM_MAP_MEM`; invokes that handler, not Linux ABI (no `-ENOSYS`). |
| 471 | `rseq_slice_yield` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_VM_RUN`; invokes that handler, not Linux ABI (no `-ENOSYS`). |
| 472 | `fchroot` | Not supported (number collision) | Number claimed by Lexell-native `SYS_LEXELL_VM_DESTROY`; invokes that handler, not Linux ABI (no `-ENOSYS`). Use `chroot` (161), which is supported. |

## Lexell-native syscalls (not Linux ABI)

These numbers are LexellKernel's own ABI, not Linux syscalls. They are dispatched by `kernel/syscall.lxl` and are included here because some overlap Linux x86-64 numbers (see the collision column).

| # | Lexell-native syscall | Purpose | Linux number collision |
|---:|---|---|---|
| 450 | `SYS_LEXELL_SETUP_RINGS` | Attach per-task LexRing SQ/CQ rings and the 2 MiB DMA arena. | `set_mempolicy_home_node` |
| 451 | `SYS_LEXELL_PARK` | Sleep until a LexRing completion, network frame, or block request arrives. | `cachestat` |
| 452 | `SYS_LEXELL_SET_ENCLAVE` | Set the task's WLM QoS enclave, deadline, and shadow-pair flags. | `fchmodat2` |
| 453 | `SYS_LEXELL_RECV_GRANT` | Receive a page grant into the task's address space. | `map_shadow_stack` |
| 454 | `SYS_LEXELL_RELEASE_GRANT` | Release received grant pages. | `futex_wake` |
| 455 | `SYS_LEXELL_SHADOW_RECV` | Receive shadow-pair checkpoint events from a primary task. | `futex_wait` |
| 456 | `SYS_LEXELL_KEXEC_CORE` | Live hot-swap the current core to a signed same-schema kernel. | `futex_requeue` |
| 457 | `SYS_LEXELL_KICK` | Submit/poll or wait on a LexRing chain. | `statmount` |
| 459 | `SYS_LEXELL_TEST_SOFT_TRAP` | Kernel self-test soft-trap fault-injection helper. | `lsm_get_self_attr` |
| 460 | `SYS_LEXELL_VFIO_CLAIM` | Claim a PCI function for an IOMMU-fenced Ring-3 driver. | `lsm_set_self_attr` |
| 461 | `SYS_LEXELL_VFIO_BIND_IRQ` | Bind a PCI MSI-X interrupt to a Ring-3 driver. | `lsm_list_modules` |
| 462 | `SYS_LEXELL_VFIO_RELEASE` | Release a claimed PCI function and its Ring-3 mappings. | `mseal` |
| 463 | `SYS_LEXELL_VFIO_POLL_FAULTS` | Poll IOMMU faults recorded for a claimed PCI function. | `setxattrat` |
| 465 | `SYS_LEXELL_FS_MOUNT` | Mount a Ring-3 lexfsd filesystem channel. | `listxattrat` |
| 466 | `SYS_LEXELL_FS_POLL` | Pump/poll requests for a mounted lexfsd filesystem. | `removexattrat` |
| 467 | `SYS_LEXELL_BLK_BATCH` | Submit a batched block I/O request for lexfsd. | `open_tree_attr` |
| 468 | `SYS_LEXELL_DROP_CAPS` | Irreversibly drop bits from the task's capability mask. | `file_getattr` |
| 469 | `SYS_LEXELL_VM_CREATE` | Create a LexVM virtual machine. | `file_setattr` |
| 470 | `SYS_LEXELL_VM_MAP_MEM` | Map memory into a LexVM guest. | `listns` |
| 471 | `SYS_LEXELL_VM_RUN` | Run a LexVM guest. | `rseq_slice_yield` |
| 472 | `SYS_LEXELL_VM_DESTROY` | Destroy a LexVM virtual machine. | `fchroot` |
| 473 | `SYS_LEXELL_SET_VIP_TABLE` | Install a LexWire virtual-IP routing table. | — |
| 474 | `SYS_LEXELL_SET_SERVICE_CTX` | Configure per-task service/tenant context, identity, and memory limits. | — |
| 475 | `SYS_LEXELL_NETDEV_ATTACH` | Attach a Ring-3 NIC driver to the Ring-0 L2 frame bridge. | — |
| 476 | `SYS_LEXELL_BLK3_ATTACH` | Attach a generic Ring-3 block backend to the Ring-3 block frontend. | — |
| 477 | `SYS_LEXELL_BLK3_KICK` | Kick/poll the generic Ring-3 block frontend. | — |
| 478 | `SYS_LEXELL_TTY_INJECT` | Inject a byte into the TTY (used by Ring-3 HID drivers). | — |
| 479 | `SYS_LEXELL_INPUT_PUSH` | Push a batch of 16-byte input events into /dev/input0 (Ring-3 HID drivers). | — |

## Verification

The compatibility map is checked on every run of `python3 lexell/kernel-poc/tests/test_kernel_subsystems.py`. To check it directly:

```bash
python3 lexell/kernel-poc/tools/gen_syscall_compat.py --check
```
