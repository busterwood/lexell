# BusyBox port performance

Measured 7 December 2026 against the C reference
(`~/Work/ref/busybox-dl/busybox/busybox`, BusyBox 1.39.0.git with the
reference `.config`), native Lexell build with `-O`.  The machine was under
unrelated load, so this is a CPU-time comparison, not a fixed-clock
benchmark; wall times are shown by the harness but are noisier.

Method: `tests/bench.py` runs the same argv under both binaries on one
fixture set, one warm-up and then the median of 4-5 runs.  It measures
`getrusage(RUSAGE_CHILDREN)` user+sys time per invocation, not shell `time`.
Fixtures: 20 MB text, 16 MiB random, 2,000 small files, 200k sortable lines.
Both binaries use SHA-NI when the CPU supports it (guarded by CPUID).

    BB_REF=~/Work/ref/busybox-dl/busybox/busybox \
        python3 busybox/tests/bench.py --bin /tmp/bb/busybox

## Current ratios (port CPU / reference CPU)

| Case | ref CPU | port CPU | ratio |
|---|---:|---:|---:|
| `cat` 20 MB | 0.9 ms | 1.1 ms | **1.28x** |
| `wc -l` 20 MB | 59.3 ms | 41.2 ms | **0.70x** |
| `grep -c foo` 20 MB | 86.6 ms | 47.9 ms | **0.55x** |
| `sed s/foo/bar/g` 20 MB | 170.9 ms | 141.4 ms | **0.83x** |
| `cut -d' ' -f1` 20 MB | 85.8 ms | 39.3 ms | **0.46x** |
| `md5sum` 16 MiB | 26.0 ms | 53.5 ms | 2.06x |
| `sha1sum` 16 MiB | 11.0 ms | 9.3 ms | **0.84x** |
| `sha256sum` 16 MiB | 11.9 ms | 9.3 ms | **0.78x** |
| `sha512sum` 16 MiB | 37.5 ms | 100.7 ms | 2.68x |
| `gzip -c` 16 MiB | 532.0 ms | 742.3 ms | 1.40x |
| `sort` 200k lines | 66.4 ms | 72.1 ms | 1.08x |
| `awk` sum of 400k lines | 134.2 ms | 160.2 ms | **1.19x** |
| `find` 2,000 files | 4.2 ms | 5.0 ms | 1.20x |
| `tar cf -` 2,000 files | 12.3 ms | 14.8 ms | **1.20x** |
| `ash` 100k-iteration loop | 74.0 ms | 115.5 ms | **1.56x** |
| `bc` 20k-iteration loop | 12.2 ms | 20.1 ms | 1.65x |
| `dc` 30k-iteration loop | 9.3 ms | 13.5 ms | 1.46x |
| startup (`true`, per run) | 0.50 ms | 0.82 ms | 1.63x |

The first measurements found much larger gaps; the fixes below are what
closed them.

## What was wrong and what changed

- **`tar` was 28x (0.31 s vs 0.011 s).** `libbb/bb_pwd.lxl` called libc
  `getpwuid`/`getgrgid`, i.e. NSS, for every header.  The reference builds
  with `USE_BB_PWD_GRP`/`USE_BB_SHADOW`, so it parses `/etc/passwd` and
  `/etc/group` itself.  The port now has that local-database implementation
  and the reference's `get_cached_username` cache.  A tar profile went from
  ~6,300 NSS socket/xattr calls and 261k syscalls to 14.8k syscalls; tar is
  now 1.20x.  This was also a behaviour fix: NSS-only users were visible to
  the port but not to the reference.
- **`ash` was 11x (0.77 s vs 0.069 s).**  Two separate causes:
  1. Every command boundary called `pollPending` -> `Watch.tryWait` ->
     `io.poll`, which did `getpid`, a signalfd `read` and `poll` (600k of each
     per 100k iterations).  `shell_common` now gates pending checks at the
     1 ms safe-point discipline (vDSO clock, forced when the shell raises or
     sends a signal itself, and before `jobs`), dropping ash to 3.16x.
  2. Per-iteration interpreter and `[` builtin allocations: `coreutils/test`
     allocated three 43-element operator tables and cloned `argv` four times
     per `[` call; `ash_redir`/`ash_exec` allocated `jmp_buf`s and `$PATH`
     copies even with no redirections and a cached builtin; `ash_expand`
     reallocated `expdest`/`ifsRegions` and copied byte-by-byte; `math`
     linear-scanned 39 operator strings and re-entered `evaluateString` for
     plain decimal variables; `hush_core` used a slow `varcmp`.  Fixing these
     (value `State` and O(1) operator dispatch in `test`, pooled `jmp_buf`s,
     reusable `str` `expdest`, O(1) `math` dispatch + decimal fast path,
     `shell_common.vareq`, silent-builtin flush skip) cut `ash` from 3.16x to
     **1.56x**.
- **`sha256sum` was 11.3x and `sha1sum` was 6.3x.**  The runtime now provides
  CPUID-guarded SHA-NI block helpers (`lxllib_sha256_blocks` and
  `lxllib_sha1_blocks` in `rt.c`/`rt.h`) with scalar fallbacks, and
  `md5_sha1_sum` reads 64 KiB chunks.  `sha256sum` is now **0.78x** and
  `sha1sum` is **0.84x**.  Moving MD5's per-block shift table out to a module
  constant and passing slice borrows cut `md5sum` from 2.86x to 2.06x.
- **`awk` was 1.65x.**  `splitF0` freed and re-allocated every field slot on
  every line, `clrvar`/`nvfree` dropped and recreated `Var` strings instead
  of clearing in place, and `awkGetline` read in 256-byte chunks and
  double-copied strings.  Reusing field slots and string buffers and reading
  4 KiB chunks cut `awk` to **1.19x**.
- **`bc` was 1.75x and `dc` was 1.63x.**  `progExec` called `bb.flushAll()` on
  every bytecode instruction (~33% of CPU in `bc` loops).  Flushing only on
  output instructions and exit brought `bc`/`dc` to ~1.5x–1.65x.
- **`gzip` is 1.40x (1.31x on compressible text).**  Caching the CRC-32 table
  on `Gz`, inlining `insertString` and `smaller`, and passing `win`/`prev`
  slices directly leaves only per-step bounds checks inside `longestMatchWin`
  (8.7B port instructions vs 3.3B reference).
- **`cat` was 3.5x.**  `xio.copyfdSize` now tries `sys.sendfile` and falls
  back to read/write as `bb_copyfd_size` does; `cat` is **1.28x**.
- **SHA-512/384: 22% fewer cycles** from spelling the rotate in the 64-bit
  form x64gen folds into `rol`, plus slice borrows in `sha512BlockVec`.

## Known gaps

- `md5sum` (2.06x) and `sha512sum` (2.68x) remain scalar Lexell loops with
  per-word byte assembly and array bounds checks (32-bit rotates in MD5 also
  stay shifts because the count comes from a table).
- `gzip` (1.40x) is bounded by non-hoistable bounds checks in
  `longestMatchWin` (the hash chain index `curMatch` is data-dependent).
- `startup` (1.63x, 0.82 ms vs 0.50 ms) has ~0.3 ms fixed process/runtime init
  and arg conversion overhead.
- This set covers CPU-bound core applets, not daemons, networking, pty or
  loginutils.  It does not measure peak RSS.  Correctness is covered by
  `difftest.py`, `tmuxtest.py` and `testsuite.sh`, not by this harness.
