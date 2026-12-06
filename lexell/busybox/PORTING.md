# Porting a BusyBox applet to Lexell

This directory is a like-for-like port of BusyBox (1.39.0.git, `make
defconfig`) to Lexell: the same applets, options, output bytes, messages and
exit codes, as one multi-call binary. Read this page whole before porting an
applet. The language itself is in `AGENTS.md` (repository root) and
`lexell/docs/lang/`.

## The reference

- Source: `~/Work/ref/busybox-dl/busybox` (git, BusyBox 1.39.0.git). The applet's
  C file is the specification: port its logic function by function, keeping
  the C names in camelCase (`print_numbered_lines` → `printNumberedLines`)
  and its comments where they explain behaviour.
- Built binary: `~/Work/ref/busybox-dl/busybox/busybox` (defconfig). Run it
  to see what the port must do: `~/Work/ref/busybox-dl/busybox/busybox cat -n f`.
- Features: the port has exactly the features `defconfig` turns on. Check a
  `CONFIG_FEATURE_*` in `~/Work/ref/busybox-dl/busybox/.config`; port the
  `#if ENABLE_...`/`IF_...` branches that are on, drop the ones that are off.
  SELinux is off. `--help` texts come from the build, already generated.
- Never invent behaviour. When BusyBox does something odd, do the same odd
  thing and say so in a comment.

## Layout

    busybox/busybox.lxl        main: dispatch (appletlib.c's busybox_main)
    busybox/applets.lxl        generated: the ported applets (do not edit)
    busybox/usage_data.lxl     generated: names, install dirs, --help texts of all 410
    busybox/libbb/*.lxl        the port of libbb/
    busybox/<dir>/<name>.lxl   one applet module, in BusyBox's directory
                               (coreutils/, editors/, findutils/, archival/, ...)
    busybox/tests/             harnesses and cases
    busybox/tools/gen.py       generators

An applet module starts with a comment naming the C file, then a line

    // applet: NAME [NAME2[=FN] ...]

listing every applet name it serves (`=FN` names a pub function other than
`main`, for C files with several `*_main`). Its entry is

    pub fn main(argv: []str): int

where `argv[0]` is the applet name as invoked and the result is the exit
code (as `*_main` returns). After adding or renaming a module, regenerate
the table: `python3 busybox/tools/gen.py applets`.

## Building

From `lexell/` in your worktree (the compiler is shared from main):

    flock -s ~/tpch/.bench.lock ~/Work/lexell/lexell/compiler/out/lxlc busybox/busybox.lxl -o /tmp/bb-$USER-X/busybox

Use the shared bench lock (`flock -s`) for every build and test run: other
sessions benchmark on this machine. No `-O` is needed for tests. Build into
your own scratch directory, never into the tree.

For measured reference-vs-port performance, see
[PERFORMANCE.md](PERFORMANCE.md) and `tests/bench.py`.

## libbb

What exists (read the files; every pub function has a comment):

| Module | What |
|---|---|
| `libbb/bb.lxl` | applet name, `setRetval` (xfunc_error_retval), `errorMsg`, `errorMsgAndDie`, `perrorMsg` (adds strerror(errno)), `perrorMsgAndDie`, `infoMsg`, `showUsage`, `die`, `xexit`, standard output (`out`, `outByte`, `outLine`, `outBytes`, `flushAll`, `fflushStdoutAndExit`), path helpers (`lastComponentStrip/Nostrip`, `concatPath`, `concatSubpath`, `dotOrDotdot`), `getenv`, `terminalWidth` |
| `libbb/getopt.lxl` | `getopt32(&argv, "^opts\0complementary")` and `getopt32long(&argv, opts, longopts)` with BusyBox's exact option-string syntax; result `o.flags` (bit mask, same bits as C), `o.on('x')`, `o.arg('x')`, `o.list('x')`, `o.count('x')`, `o.num('x')`, `o.argv` (the operands) |
| `libbb/num.lxl` | `xatoi`, `xatou`, `xatoiPositive`, `xatouRange`, `xatoulRange`..., `xatouSfx` with `BKM_SUFFIXES`, `CWBKMG_SUFFIXES`, `KMG_I_SUFFIXES`; `strtou`/`strtoi`/`strtoull`/`strtoll` (bb_strto*: value + err); `atoi`, `atol` |
| `libbb/sys.lxl` | every libc call (open, read, write, stat/lstat/fstat → `sys.Stat` with all fields, `readdirAll` (readdir order, d_type), `localtime`/`gmtime`/`mktime`/`timegm` → `sys.Tm`, `strftime`, `strftimeLocal`, `strftimeUtc`, chmod, chown, link, symlink, rename, mknod, utimens, fork, execvp, waitpid, kill, pipe, dup2, umask, getuid..., time, nanosleep, uname, ...) and the constants (`O_*`, `S_*`, `E*`, `SIG*`). Wrappers return what C returns (-1 with errno set). |
| `libbb/bb_pwd.lxl` | `getpwnam`/`getpwuid` → `Passwd`, `getgrnam`/`getgrgid` → `Group`, `xuid2uname`, `uid2unameUtoa`, `gid2groupUtoa`, `xuname2uid`, `xgroup2gid`, `getUgId` |
| `libbb/mode_string.lxl` | `modeString(mode)`: "drwxr-xr-x" (bb_mode_string) |
| `libbb/xregcomp.lxl` | POSIX regex through libc: `xregcomp(pat, flags)`, `regcompOrErrmsg`, `r.exec(s, nmatch, eflags)` → offsets, `r.matches(s, eflags)`, `REG_*` |
| `libbb/recursive_action.lxl` | `recursiveAction(path, ACTION_* flags, fileAction, dirAction)`: the walker of -r/-R applets and find, BusyBox's rules exactly |
| `libbb/xio.lxl` | `openOrWarn`, `openOrWarnStdin` ("-" is fd 0), `xopen`, `xopen3`, `xwrite`, `copyfdEof`, `copyfdSize`, `readFile`, `xreadFile`; `File` (FILE* for reading: `getc`, `ungetc`, `read`, `getline` = xmalloc_fgetline, `getlineNl` = xmalloc_fgets, `readUntil`, `readAll`, `close`), `fopenOrWarnStdin`, `xfopenStdin`, `xfopenForRead`; `OutFile` (FILE* for writing) |

Adding to libbb: put a port of `libbb/foo.c` in a **new** file
`busybox/libbb/foo.lxl` (same base name as the C file). Do not rewrite
existing libbb files; a small fix to one is allowed, and must be listed in
your report. Before writing a helper, check that no one has (grep
`busybox/libbb/`).

## Rules that bite

- **Narrowing.** C silently truncates when a wider value lands in a narrower
  type (`key_t key = xstrtoul(..)`, `int x = some_long`, `(unsigned char)c`);
  Lexell's `i32(x)`, `byte(x)` trap with "conversion out of range". Where the
  C narrows, narrow the same way first (e.g. `x & 0xFFFFFFFF`, then subtract
  `0x100000000` if bit 31 is set, for a signed 32-bit type) and add a case
  with a value that has the high bit set.
- **Output.** Never `println`/`print`/`eprintln` in applets: use `bb.out*`
  for stdout (it keeps order with `bb.outBytes`, is line-buffered on a tty),
  `bb.errorMsg*`/`bb.perrorMsg*` for errors (they flush stdout first, then
  write "applet: msg" to stderr in one write). Before fork/exec or a raw
  write to fd 1, call `bb.flushAll()`.
- **Exit.** Return the code from `main`, or `bb.xexit(code)` /
  `bb.fflushStdoutAndExit(code)` / `bb.die()` (exits with the retval set by
  `bb.setRetval`, default 1, like xfunc_die). `exit` is a reserved name.
- **Externs are global by C name.** A C function may be declared once with one
  signature in the whole program, and `lexell/lib/*.lxl` already declares
  some (`grep -n 'fn NAME\|"NAME"' ~/Work/lexell/lexell/lib/*.lxl`). Put
  every new libc extern in `libbb/sys.lxl` with a wrapper. An `extern fn`
  type (signal handler, qsort callback) cannot be passed through a wrapper:
  declare that one extern in the module that owns the handler, with a C
  name alias no one else uses (e.g. `as "bsd_signal"`, `as "sysv_signal"`).
- **No octal literals.** Write modes in hex with the octal in a comment:
  `0x1ed // 0755`.
- **Borrowing elements.** For `xs: []str` (owned or `&[]str`), `xs[i]` is a
  `str` value; write `&xs[i]` to get a `&str` view. A `var` that holds a view
  and is reassigned needs its type: `var p: &str = s`.
- **`if`/`match` as expressions** take one expression per branch; use
  statements (assign a `var` in each arm) when an arm needs more.
- **Bytes and ints** do not mix: `c == int('\n')` for an int `c`,
  `b == '\n'` for a byte `b`. `s[i]` is a byte.
- **Long lines** continue only after an operator at the end of the line.
- **Strings are bytes.** NUL inside a `str` is fine, but a `&str` passed to C
  is copied up to NUL-terminated: never pass data with NULs to C as `&str`;
  use `&[byte]` (`s.bytes()`).
- **Checked arithmetic.** Overflow stops the program (exit 10). Where C wraps
  (checksums, hashes) use `+% -% *%` and `u32`/`u64`.
- **Errors from C** come back as -1 with errno set: call `bb.perrorMsg` right
  after, before other calls that might change errno.

## Testing: every applet, three ways

1. **BusyBox's own testsuite**, when it has tests for the applet
   (`~/Work/ref/busybox-dl/busybox/testsuite/APPLET.tests` or `testsuite/APPLET/`):

       busybox/tests/testsuite.sh /tmp/bb-X/busybox APPLET

   Every test must PASS. A test that fails because of the host (not the
   port) must also fail the same way for the reference binary: check with
   the reference build and say so in your report.

2. **Side-by-side cases** in `busybox/tests/cases/APPLET.sh` (format in
   `tests/difftest.py`'s docstring). Each case runs under the reference and
   the port; stdout, stderr, exit status and the files left behind must be
   identical:

       python3 busybox/tests/difftest.py --bin /tmp/bb-X/busybox -j 4 APPLET...

   Write cases for **every option** (alone and in the combinations the C code
   treats specially), operands from files and from stdin (`-` and none),
   empty input, input without a final newline, long lines, binary bytes,
   missing files, directories as operands, permission errors, bad option
   (usage on stderr, exit 1), `--help`, numeric argument errors, and the
   C file's special cases (read its comments and `if`s). Aim for 10–40 cases
   per applet, more for large ones. Always call applets as `bb NAME`.

3. **Screen tests** for anything interactive or terminal-aware (prompts like
   `rm -i`, `cp -i`; pagers; editors; `top`, `watch`; tty detection), in
   `busybox/tests/tmux/APPLET.tmux` (format in `tests/tmuxtest.py`):

       python3 busybox/tests/tmuxtest.py --bin /tmp/bb-X/busybox APPLET

An applet is done when all three pass. Leave no case failing; if the port
cannot match something (for example an output that depends on a kernel
feature the case cannot control), mark that case `[skip]` with the reason in
its title, and list it in your report.

## Signals

Read SIGNALS.md. In short: no `extern fn` signal handlers (they run Lexell
code asynchronously); mark every place the C installs a handler with
`// SIGNALS: <what the C does>` and keep the reaction in one function; the
runtime is getting signals as cancellation, completions and an inbox
(design/signals.md on main), and the applets move to it after the `top`
pilot.

## Sharing the machine

Several agents and other work share one 16-core machine. difftest and
tmuxtest at `-j 2` at most, only the applets you are working on; the full
`gate.sh` once at the end (it takes an exclusive lock: one gate at a
time). Builds and ad-hoc runs go under `flock -s ~/tpch/.bench.lock nice -n
10 ...`. Kill every server, loop and background process an ad-hoc command
starts, and put `timeout` on anything that could hang. No case may create
more than ~100 MB of real data or read /dev/zero, /dev/urandom or `yes`
without a bound.

## Commits

Work in your own worktree and branch (given in your brief). Commit after each
applet or small group passes its tests: `busybox: port cut, paste`. Include
the regenerated `applets.lxl`. Do not commit binaries or scratch files. Do
not push, do not touch `main` or the `busybox` branch.
