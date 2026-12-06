# BusyBox port performance

Measured 6 December 2026 against the C reference
(`~/Work/ref/busybox-dl/busybox/busybox`, BusyBox 1.39.0.git with the
reference `.config`), native Lexell build with `-O`.  The machine was under
unrelated load (load average 4-7), so this is a CPU-time comparison, not a
fixed-clock benchmark; wall times are shown by the harness but are noisier.

Method: `tests/bench.py` runs the same argv under both binaries on one
fixture set, one warm-up and then the median of 4-5 runs.  It measures
`getrusage(RUSAGE_CHILDREN)` user+sys time per invocation, not shell `time`.
Fixtures: 20 MB text, 16 MiB random, 2,000 small files, 200k sortable lines.
The reference is dynamically linked and uses SHA-NI; the port is native and
currently scalar for SHA.

    BB_REF=~/Work/ref/busybox-dl/busybox/busybox \
        python3 busybox/tests/bench.py --bin /tmp/bb/busybox

## Current ratios (port CPU / reference CPU)

| Case | ref CPU | port CPU | ratio |
|---|---:|---:|---:|
| `cat` 20 MB | 0.8 ms | 1.2 ms | **1.44x** |
| `wc -l` 20 MB | 54.6 ms | 37.7 ms | **0.69x** |
| `grep -c foo` 20 MB | 80.6 ms | 50.7 ms | **0.63x** |
| `sed s/foo/bar/g` 20 MB | 158.8 ms | 136.2 ms | **0.86x** |
| `cut -d' ' -f1` 20 MB | 79.6 ms | 36.1 ms | **0.45x** |
| `md5sum` 16 MiB | 23.4 ms | 66.8 ms | 2.86x |
| `sha1sum` 16 MiB | 11.0 ms | 69.1 ms | 6.29x |
| `sha256sum` 16 MiB | 11.4 ms | 128.1 ms | **11.28x** |
| `sha512sum` 16 MiB | 33.8 ms | 96.8 ms | 2.86x |
| `gzip -c` 16 MiB | 495.6 ms | 700.8 ms | 1.41x |
| `sort` 200k lines | 58.6 ms | 64.0 ms | 1.09x |
| `awk` sum of 400k lines | 124.8 ms | 205.7 ms | 1.65x |
| `find` 2,000 files | 3.8 ms | 4.1 ms | 1.10x |
| `tar cf -` 2,000 files | 11.0 ms | 13.6 ms | **1.24x** |
| `ash` 100k-iteration loop | 68.7 ms | 216.6 ms | **3.16x** |
| `bc` 20k-iteration loop | 11.6 ms | 20.3 ms | 1.75x |
| `dc` 30k-iteration loop | 9.0 ms | 14.6 ms | 1.63x |
| startup (`true`, per run) | 0.53 ms | 0.84 ms | **1.59x** |

The first measurements found much larger gaps; the fixes below are what
closed them.

## What was wrong and what changed

- **`tar` was 28x (0.31 s vs 0.011 s).** `libbb/bb_pwd.lxl` called libc
  `getpwuid`/`getgrgid`, i.e. NSS, for every header.  The reference builds
  with `USE_BB_PWD_GRP`/`USE_BB_SHADOW`, so it parses `/etc/passwd` and
  `/etc/group` itself.  The port now has that local-database implementation
  and the reference's `get_cached_username` cache.  A tar profile went from
  ~6,300 NSS socket/xattr calls and 261k syscalls to 14.8k syscalls; tar is
  now 1.24x.  This was also a behaviour fix: NSS-only users were visible to
  the port but not to the reference.
- **`ash` was 11x (0.77 s vs 0.069 s).**  Every command boundary called
  `pollPending` -> `Watch.tryWait` -> `io.poll`, which did `getpid`, a
  signalfd `read` and `poll`; 100k iterations cost 600k of each syscall.
  `shell_common` now gates pending checks at the same 1 ms safe-point
  discipline as `task.checkpoint` (vDSO clock, forced when the shell raises
  or sends a signal itself, and before `jobs`).  100k iterations now make
  ~240 signal syscalls, and ash is 3.16x.  The remaining ash gap is the
  interpreter itself: with signal polling completely removed the loop still
  costs 0.221 s (3.0x); expansion/allocation/arithmetic parsing dominate.
- **`cat` was 3.5x.**  `xio.copyfdSize` always copied through a 64 KiB
  buffer.  The reference has `FEATURE_USE_SENDFILE`; `copyfdSize` now tries
  `sys.sendfile` and falls back to read/write exactly as `bb_copyfd_size`
  does.  `cat` is 1.44x; tar uses the same helper for file bodies.
- **SHA-512/384: 22% fewer cycles** from spelling the rotate in the 64-bit
  form x64gen already folds into `rol`.  SHA-512 is now 2.86x.

## Known gaps

- **SHA-256 is 11x** because the reference uses SHA-NI (`CONFIG_SHA256_HWACCEL`,
  ~3 instructions/byte) and the port is scalar (~221 instructions/byte).
  The scalar C fallback is ~64 instructions/byte, so there is also a
  compiler gap: x64gen does not yet fold 32-bit `(x >> n) | (x << (32-n))` in
  the helper-call shape the hash module produces.  A prototype on `perf/rol32`
  folds the synthetic idiom but not yet the inlined helper; matching the
  reference needs a SHA-NI runtime helper, not just a better scalar loop.
- SHA-1 (6.3x) and MD5 (2.9x) have the same scalar-vs-hardware cause.
- `gzip` (1.41x), `awk` (1.65x), `bc`/`dc` (~1.7x) and startup (1.59x) have
  not been profiled to root cause yet.  Absolute costs are small except for
  compression.
- This set covers CPU-bound core applets, not daemons, networking, pty or
  loginutils.  It does not measure peak RSS.  Correctness is covered by
  `difftest.py`, `tmuxtest.py` and `testsuite.sh`, not by this harness.
