# Windows x64

`lxlc --target win64` writes a Windows x64 console program (PE32+), and the library and the
conformance suite run as Windows programs under Wine. This page is the state of that port: how
it builds, how to run it, what passes and what does not, measured on 2026-12-07 (`feat/win64`).

**There is no Windows machine in this loop.** Everything here was measured under Wine (11.23,
x86-64) on Linux. A program that runs under Wine is not proof that it runs on Windows, and no
claim below should be read as one; the places where the difference is likely to matter are at
the end.

## 1. What it builds

`lxlc` is a Linux ELF program. It never runs on Windows: it writes the PE32+ file itself
(`compiler/pe.lxl`), at the fixed base `0x400000` with no `.reloc` section, so the 32-bit
PC-relative and low-address relocations the native backend emits stay valid.

The runtime is `compiler/native/rt_win.c` (with `native/math.c` and `native/lxlrt.h`), the same
C runtime in its Win32 form. `compiler/gen_rtx_win.py` cross-compiles it with
`x86_64-w64-mingw32-gcc -O2 -march=x86-64-v3 -ffreestanding -nostdlib` (freestanding: no CRT, no
libc, no libm), links in the libgcc members it needs, and writes `compiler/rtx_win.lxl`: the
COFF sections, relocations and symbols of the runtime as Lexell constants, the DLL import table
(KERNEL32, WS2_32 and advapi32's `SystemFunction036`), and `lxlrt.h`'s declarations, which the
compiler parses as any other module. A generated program is one file: its own code, the
runtime, the data, and an import table for those three DLLs.

`compiler/x64gen.lxl` has a Win64 mode (`g.win`, chosen by `buildMapTarget`/`buildMapStrip`):
integer arguments in `rcx`, `rdx`, `r8` and `r9`, floating ones in `xmm0`-`xmm3`, the rest at
`[rsp+32]` above the 32-byte shadow space; an aggregate that is not 1, 2, 4 or 8 bytes is passed
and returned through a pointer to caller-owned memory (the hidden result pointer arrives in
`rcx`); `rbx`, `rbp`, `rsi`, `rdi` and `r12`-`r15` are callee-saved, so the backend keeps its
locals in them and its scratch registers in `r10`, `r11` and `xmm5`; the stack is 16-byte
aligned at every call, and the entry reserves the shadow space the ABI wants.

What the runtime covers, in Win32 terms: files and directories through `CreateFileW` and
`FindFirstFileW` (written out in `getdents64`'s layout, which `lib/fs.lxl` parses); sockets
through Winsock with `select` as the wait; tasks and their pool through `CreateThread`,
`TlsAlloc` and a semaphore; the console for input and output; and Ctrl-C and Ctrl-Break through
`SetConsoleCtrlHandler`. zlib, zstd and SQLite are not linked: `rt_win.c` resolves each
on first use with `LoadLibraryA`/`GetProcAddress`, so a program that never needs one never loads
it, and one that needs a missing DLL gets an error, not a crash. TLS and cryptography are pure
Lexell (no OpenSSL DLLs needed at run time).

## 2. How to run it

From the repository root (`lexell-win64`):

    lexell/compiler/build.sh                        # out/lxlc from the C seed
    lexell/compiler/out/lxlc p.lxl --target win64 -o p.exe
    wine p.exe

    python3 lexell/compiler/gen_rtx_win.py          # after native/rt_win.c, math.c or lxlrt.h; needs mingw-w64
    python3 lexell/tools/win64check.py -j 8 [filters]   # lexell/tests/run as Windows programs
    python3 lexell/tests/run_win.py -j 4 [filters]      # lexell/lib/tests/run as Windows programs

    lexell/tools/win64_dlls.sh                      # cross-build zlib, zstd, SQLite (and optional openssl.exe for TLS interop tests) into the Wine prefix

`win64check.py` builds every test of `lexell/tests/run` with `--target win64` and runs it under
Wine, comparing stdout, stderr and the exit status with the test's directives, as
`lexell/tests/run.py` does natively. A test that says `// posix: why` is skipped: it tests
something Windows has no equivalent of. `run_win.py` does the same for the library's tests; it
also skips a test whose `// needs:` names a DLL that is not installed (`win64_dlls.sh`) and the
`_live` tests that want a service.

`run_win.py` reads `lexell/tests/win64-known-fail.txt`: a test listed there is a known gap
(section 5). It is reported as `KNOWN` and does not fail the run; a listed test that passes is
reported as `FIXED` and does fail it, so the list cannot go stale. Any other failure fails the
run.

`lexell/tools/gate.sh quick` adds the conformance suite as Windows programs (6 seconds on 8
workers, in the same parallel budget as the rest) and `full` adds the library suite, when
`wine` and `x86_64-w64-mingw32-gcc` are installed; both are skipped when they are not. A quick
gate with the Win64 step took 986 seconds on this machine, of which the step itself is 6: the
native lib+run steps take about 900 each and set the total. The CI job
`.github/workflows/ci.yml` (`win64`) installs mingw-w64 and Wine, builds from the seed, refuses
a `rtx_win.lxl` that `native/rt_win.c` no longer builds, and runs both suites.

## 3. Measured, 2026-12-22

Wine 11.23 on Linux x86-64, `-j 8`, the C libraries installed.

| suite | tests | passed | failed | skipped |
|---|---|---|---|---|
| conformance (`win64check.py`) | 528 | 522 | 0 | 6 |
| library (`run_win.py`) | 469 | 374 | 0 | 95 |

A skip is a test that says `// posix:` (6 in the conformance suite, 53 of the library's),
a `_live` test or one that exits 77 for want of a server, or a `// needs:` library whose DLL
Wine does not have.

The conformance suite's skips:

- `runtime_fd_closed`, `runtime_fd_high`, `runtime_fd_low_limit`: `RLIMIT_NOFILE` and the
  runtime's epoll set and signalfd at the top of the descriptor range. Windows has neither
  resource limits nor those objects, and its descriptors are its own table.
- `runtime_sig_query`: a signal's disposition, including `Caught` after a handler C's
  `signal()` installed. Windows has no signal dispositions of that kind.
- `runtime_sigrt_poll`: a real-time signal (`SIGRTMAX`) sent with `kill` and taken by `io.poll`.
- `s12_extern_u16`: it uses libc's `htons`/`ntohs`, which Win64 takes from Winsock.

## 4. Permanently POSIX: the library tests that say `// posix:`

These are not failures to fix; Windows has no equivalent, and the reason is on the test's own
`// posix:` line:

- the POSIX shell and its utilities (`proc_output`, `proc_pipes`, `proc_cancel`,
  `proc_env_dynamic`, `proc_tasks`, `proc_group`, `std_hash`, `time_clock`): `sh`, `cat`,
  `sort`, `head`, `sleep`, process groups and `setsid`. `proc_spawn` is the one spawn test that
  runs on both, with `cmd /c` on Windows.
- fork and its consequences (`http_process`, `proc_after_fork`, `proc_adopt_prepare_exec`,
  `proc_exec_dispositions`, the six `task_signal_*` tests, `io_poll_signals`): a server started
  by fork; a child's own event loop; `exec`'s signal mask; `SIGUSR1`/`SIGUSR2`, `SIGTERM` and
  real-time signals sent with `kill`.
- `task.workers` and the refusals that exist because fork copies threads, the loop or tasks
  (the `task_workers_*` tests, and `http_server_emfile` and `http_server_flood`, whose server
  runs under it): there is no `fork`, so a worker cannot be a copied process; the fork model is
  a documented gap (section 5), not something to skip quietly.
- POSIX path and file semantics (`glob_unix`, `fs_realpath`, `fs_temp`, `os_files`,
  `fmt_basic`'s permission strings, `fswatch_basic`'s inotify, `fs_blocking`'s named pipes,
  `task_blocking_errno`'s `opendir` and errnos): `/` as the separator, `0600` modes, symlink
  chains, `mkfifo`.
- sockets that Windows lacks (`net_unix`'s `AF_UNIX` paths, `net_listen_reuseport`'s
  `SO_REUSEPORT`, and `pgwire_fake_unix`: the runtime has no Unix sockets yet), `os_user`'s
  `getpwuid`, and `heap_trim_returns`' `/proc/self/status`.

## 5. Known gaps

`lexell/tests/win64-known-fail.txt` holds only tests marked `flaky`. What Windows lacks, or
does differently, is here; a test of it says `// posix:` with its reason.

1. **The `task.workers` fork model.** Workers are forked processes on POSIX. The design for a
   Windows backend is a re-exec under `CreateProcess` and a quiet replay of the program up to the
   same `workers` call; it is not written. A program that calls it reports
   "workers: gave up after 6 crashes".
2. **Unix sockets.** `net.listenUnix` and `net.connect` on a path are not implemented.
3. **Signals as cancellation.** Windows has console events, not signals: `task.cancelOn` and
   `task.cancellable` cannot cancel a park, so `lxllib_sig_root` answers `ENOSYS` and a
   cancellable region never fires. `task.signals` (an inbox) and `watchSignals` do work, for
   Ctrl-C, Ctrl-Break and `SIGWINCH`. A process cannot send itself `SIGTERM`.
4. **fork and exec APIs.** `proc.afterFork` and `proc.prepareExec` are no-ops, and
   `proc.adopt` (a pidfd for a process the program forked itself) is `ENOSYS`: neither fork nor
   exec exists here.
5. **`cleanEnv` with no entries.** A `Command` with `cleanEnv` and no `env` still gets the
   parent's environment, because the runtime passes no environment block then and Win32 reads
   that as "inherit". The POSIX runtime gives an empty one. (Not covered by a Windows test
   today; `proc_output`'s clean-env line is `// posix:`.)
6. **A peer's hang-up behind unread data.** `net.hangup` looks at an armed socket with a
   non-blocking `MSG_PEEK` while tasks wait. A reset is seen at once; an end of stream that
   follows data nobody has read is not seen until that data is read (Linux's `EPOLLRDHUP`
   reports it at once).
7. **TCP resets.** When a peer closes and more is then sent to it, the reset that comes back
   makes Windows discard what was received and not yet read. A server's lingering close covers
   the client that stops within it (500 ms in `httpserver`); one that keeps sending loses the
   reply. Linux keeps the data.
8. **TLS test PKI tooling.** Runtime TLS/HTTPS and cryptography are pure Lexell and require no
   OpenSSL DLLs (the Windows `ROOT` certificate store is read via `crypt32.dll`). The
   `// needs: ssl` tests still invoke `openssl.exe` at test time to generate ephemeral PKIs or
   run `openssl s_server`, so they are skipped unless `openssl.exe` is in Wine's `system32`
   (`win64_dlls.sh openssl`).
9. **Live services.** The `_live` tests (PostgreSQL, ODBC, a running database) are not run, as
   on Linux, and a test that exits 77 for want of a server counts as skipped.

## 6. Where Wine is not Windows

Everything above was measured under Wine. The places where a real Windows might differ:

- **The console.** Console input, `SetConsoleMode`, the code page and Ctrl-C delivery are
  Wine's implementation of them; a real console, and a windowed one, are not covered.
- **Wine's loader.** `LoadLibraryA("sqlite3.dll")`, `zlib1.dll`, and `zstd.dll` are searched in
  Wine's prefix; a Windows installation's DLL search order (the application directory, `system32`,
  the PATH) is different in detail.
- **The Win32 error codes** the runtime maps to errno are the same numbers, but which call
  returns which code can differ (a sharing violation where Wine gives success, say).
- **No version of Windows was tried**: not 10, not 11, not Server. The PE the compiler writes
  asks for nothing of a particular version (no manifest, no subsystem version beyond 6.0), so
  this is a gap in the evidence, not in the design.

Reports from a real Windows machine are the missing measurement; the harness runs there too
(`win64check.py` and `run_win.py` take `--runner`, but expect Wine's `Z:` paths and its
`system32`).
