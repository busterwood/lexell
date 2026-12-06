# Windows x64

`lxlc --target win64` writes a Windows x64 console program (PE32+), and the library and the
conformance suite run as Windows programs under Wine. This page is the state of that port: how
it builds, how to run it, what passes and what does not, measured on 2026-12-06 (`feat/win64`).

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
`SetConsoleCtrlHandler`. zlib, zstd, SQLite and OpenSSL are not linked: `rt_win.c` resolves each
on first use with `LoadLibraryA`/`GetProcAddress`, so a program that never needs one never loads
it, and one that needs a missing DLL gets an error, not a crash.

## 2. How to run it

From the repository root (`lexell-win64`):

    lexell/compiler/build.sh                        # out/lxlc from the C seed
    lexell/compiler/out/lxlc p.lxl --target win64 -o p.exe
    wine p.exe

    python3 lexell/compiler/gen_rtx_win.py          # after native/rt_win.c, math.c or lxlrt.h; needs mingw-w64
    python3 lexell/tools/win64check.py -j 8 [filters]   # lexell/tests/run as Windows programs
    python3 lexell/tests/run_win.py -j 4 [filters]      # lexell/lib/tests/run as Windows programs

    lexell/tools/win64_dlls.sh                      # cross-build zlib, zstd, SQLite and OpenSSL into the Wine prefix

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

## 3. Measured, 2026-12-06

Wine 11.23 on Linux x86-64, with zlib, zstd, SQLite and OpenSSL 3.3.2 cross-built into the Wine
prefix (`win64_dlls.sh`), `-j 8`/`-j 6`.

| suite | tests | passed | known failed | flaky | skipped |
|---|---|---|---|---|---|
| conformance (`win64check.py`) | 509 | 504 | 0 | 0 | 5 |
| library (`run_win.py`) | 420 | 280 | 58 | 1 | 81 |

The conformance suite's 5 skips say `// posix:` (section 4). The library's 81 are the 65 of
the pre-merge run (28 `// posix:`, live services, a missing DLL) plus 16 tests main added that
are signal, fork and exec tests of their own; they say `// posix:` in the test, as main's tests
do. The one flaky test (`http_tls`) passes serially three times in three and fails under the
suite's six-way load, at its redirect step, where the client races the in-process server's
accept.

The library's 81 skips are the 65 of the pre-merge run (28 `// posix:`, live services, a
missing DLL) plus 16 tests main added that are signal, fork and exec tests of their own;
they now say `// posix:` in the test, as main's tests do. The 58 known failures are listed
one by one in `lexell/tests/win64-known-fail.txt`, which `run_win.py` reads: a listed
failure is reported as `KNOWN` and does not fail the run, and a listed test that passes is
reported as `FIXED` and does fail, so the list cannot go stale (`flaky` is the exception:
either result is reported and neither fails).

Before the merge with main (branch tip `50e08c0f`) the library suite was 271 passed, 64 failed,
65 skipped of 400, and the spawn of a child was broken for every program (`proc.output` of
`cmd /c echo hi` said "No such file or directory"). The counts reconcile: 400 + 1 (the
cross-platform spawn test) + 19 (main's new library tests) = 420; of main's 19, three pass and
sixteen are signal/fork/exec tests that now say `// posix:`, so the skips are 65 + 16 = 81;
six of the old 64 failures pass now (the spawn fix reached the clusters it was expected to),
which leaves 58, and 271 + 1 + 3 + 6 = 281 passes. Two Win64 miscompiles the merge exposed
(`markdown_basic`, `tui_text_markdown`) were introduced and fixed within the merge and are not
in these counts.

The conformance suite's 5 skips (`// posix: why`), all added by main's signals work:

- `runtime_fd_closed`, `runtime_fd_high`, `runtime_fd_low_limit`: `RLIMIT_NOFILE` and the
  runtime's epoll set and signalfd at the top of the descriptor range. Windows has neither
  resource limits nor those objects, and its descriptors are its own table.
- `runtime_sig_query`: a signal's disposition, including `Caught` after a handler C's
  `signal()` installed. Windows has no signal dispositions of that kind.
- `runtime_sigrt_poll`: a real-time signal (`SIGRTMAX`) sent with `kill` and taken by `io.poll`.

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
  (`task_workers_codes`, `task_workers_drain`, `task_workers_giveup`, `task_workers_trap_pool`,
  `task_workers_trap_socket`, `task_workers_trap_task`): there is no `fork`, so a worker cannot
  be a copied process; the fork model is a documented gap (section 5), not something to skip
  quietly.
- POSIX path and file semantics (`glob_unix`, `fs_realpath`, `fs_temp`, `os_files`,
  `fmt_basic`'s permission strings, `fswatch_basic`'s inotify, `fs_blocking`'s named pipes,
  `task_blocking_errno`'s `opendir` and errnos): `/` as the separator, `0600` modes, symlink
  chains, `mkfifo`.
- sockets that Windows lacks (`net_unix`'s `AF_UNIX` paths, `net_listen_reuseport`'s
  `SO_REUSEPORT`), `os_user`'s `getpwuid`, and `heap_trim_returns`' `/proc/self/status`.

## 5. Known gaps

Measured failures, in `lexell/tests/win64-known-fail.txt`, largest first. None of these is a
silent skip: each is a test that runs and fails, or says `// posix:` with its reason.

1. **The `task.workers` fork model.** Workers are forked processes on POSIX. The design for a
   Windows backend is a re-exec under `CreateProcess` and a quiet replay of the program up to the
   same `workers` call; it is not written. Programs that need it (`http_server_emfile`,
   `http_server_flood` in the conformance suite, and the library tests that say `// posix:`)
   report "workers: gave up after 6 crashes" or are skipped.
2. **The HTTP server's harder paths.** `http_server_drain` hangs; `http_server_hangup` closes the
   connection but its handler runs to the end instead of being cancelled; `http_server_slow`
   closes a slowloris after about 2000 ms where 1000 is expected; `http_server_log` and
   `http_server_pg_cancel` stop before their first expected line. All five are library tests and
   are in the known-fail list.
3. **Signals as cancellation.** Windows has console events, not signals: `task.cancelOn` and
   `task.cancellable` cannot cancel a park, so `lxllib_sig_root` answers `ENOSYS` and a
   cancellable region never fires. `task.signals` (an inbox) and `watchSignals` do work, for
   Ctrl-C, Ctrl-Break and `SIGWINCH`.
4. **fork and exec APIs.** `proc.afterFork` and `proc.prepareExec` are no-ops, and
   `proc.adopt` (a pidfd for a process the program forked itself) is `ENOSYS`: neither fork nor
   exec exists here.
5. **`cleanEnv` with no entries.** A `Command` with `cleanEnv` and no `env` still gets the
   parent's environment, because the runtime passes no environment block then and Win32 reads
   that as "inherit". The POSIX runtime gives an empty one. (Not covered by a Windows test
   today; `proc_output`'s clean-env line is `// posix:`.)
6. **zlib's `z_stream` is the Linux one.** `lib/zlib.lxl` builds the struct by offsets and
   passes `ZSTREAM_SIZE = 112`; on Win64 `uLong` is 4 bytes, so the struct is 88 bytes with
   `next_out` at 16 and `avail_out` at 24 instead of 24 and 32. `deflateInit2_` checks the
   size and answers `Z_VERSION_ERROR`, so every compression path fails (`csv_basic`,
   `zlib_basic`, `http_compress_handlers`); decompression would read the wrong fields. The
   runtime could export the size and the offsets per target; it does not yet.
7. **lxa's agent loop.** The twenty `lxa_*` tests run but print nothing or hang before their
   first expected line, at `-j 1` as well as in the parallel suite. The store's first check
   also asks for the file's `0600` mode bits, which Windows does not have. Not investigated
   further: it is the largest single block of known failures after workers and HTTP.
8. **TLS without the DLLs.** HTTPS needs `libssl-3-x64.dll` and `libcrypto-3-x64.dll` (and
   `openssl.exe` for the tests that make certificates) in Wine's `system32`; without them the
   tests say `// needs: ssl` and are skipped, and a program gets an error from the first call.
   With them, four `tls_*` tests and `quic_tls_handshake` still fail on something else (the
   known-fail file has them; the cause is not isolated).
9. **Live services.** The `_live` tests (PostgreSQL, ODBC, a running database) are not run, as
   on Linux. The `pgwire_*` and `sqlserver_fake_*` tests that fake a server over a socket fail
   for a different reason, also unisolated.

## 6. Where Wine is not Windows

Everything above was measured under Wine. The places where a real Windows might differ:

- **The console.** Console input, `SetConsoleMode`, the code page and Ctrl-C delivery are
  Wine's implementation of them; a real console, and a windowed one, are not covered.
- **Wine's loader.** `LoadLibraryA("sqlite3.dll")` and the OpenSSL names are searched in Wine's
  prefix; a Windows installation's DLL search order (the application directory, `system32`,
  the PATH) is different in detail.
- **The Win32 error codes** the runtime maps to errno are the same numbers, but which call
  returns which code can differ (a sharing violation where Wine gives success, say).
- **No version of Windows was tried**: not 10, not 11, not Server. The PE the compiler writes
  asks for nothing of a particular version (no manifest, no subsystem version beyond 6.0), so
  this is a gap in the evidence, not in the design.

Reports from a real Windows machine are the missing measurement; the harness runs there too
(`win64check.py` and `run_win.py` take `--runner`, but expect Wine's `Z:` paths and its
`system32`).
