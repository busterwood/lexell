# Signals in the port

The design is design/signals.md (Lexell main): a signal is **cancellation**
(INT, TERM, HUP, QUIT: `task.cancelOn`, `task.cancellable`, drops for
cleanup), a **completion** (CHLD, ALRM: `proc.adopt(pid).wait()`,
`task.sleep`/`within`, `io.poll`), a **message** (USR1/2, WINCH, HUP-as-reload,
TSTP/CONT: an inbox, `task.signals`), or a **fault** (unchanged). Dispositions
are `task.ignore` / `task.defaultAction`; a forked child calls
`proc.prepareExec()` before exec. No Lexell code runs in a signal handler.

## Until the runtime has it (rules for every agent)

- Write no new `extern fn` signal handler (`signal(sig, someLexellFn)`): such a
  handler runs Lexell code asynchronously, which can corrupt the heap.
- Where the C installs a handler, keep the applet's current behaviour as
  simple as possible and mark the spot with `// SIGNALS: <what the C does>`,
  so the migration finds it. SIG_IGN/SIG_DFL through `sys.signalDisp` are
  fine (they become `task.ignore`/`task.defaultAction`).
- Keep the code that reacts to a signal in one place per applet (a
  function such as `onSignal(sig)` called from the main loop), so the
  migration only changes where the signal comes from.

## Pilot

`top` (procps/top.lxl, done 2026-12-05). The C top only catches BB_FATAL_SIGS
(reset_term, then kill_myself_with_sig); it has no WINCH or TSTP handling (it
reads the size each frame, and ISIG is off). So the pattern is:

```lxl
task.cancelOn(&bb.fatalSigs())        // bb_signals(BB_FATAL_SIGS, sig_catcher)
...                                   // waits (readKey's poll, task.sleep) end with
                                      // Cancelled; the loop checks task.cancelled()
let sig = task.cancelledBy()          // at the end of main
if sig != 0 { resetTerm(&g); bb.killMyselfWithSig(sig) }   // sig_catcher
```

- `read_key_f.readKey` waits with `io.poll` (the plain path), so a bound
  signal ends it: it returns -1, and `task.cancelled()` says why.
- Sleeps that a signal must end are `task.sleep`, not `sys.nanosleep`.
- A compute stretch checks `task.checkpoint()` where the C handler could have
  struck before visible output (top: before drawing a frame).
- Applets that exit with their own code after a signal (ping's summary) do
  not call `killMyselfWithSig`; they return their code.
- Tests: the tmux directive `signal SIG APPLET` sends a signal to the side's
  applet; top.tmux checks TERM, HUP and INT end top with the terminal restored
  (`stty` after it) and the same status as the reference.

## Inventory (2026-12-05)

"C" is what the reference installs; "Port now" is what the port does today.

| Applet | Branch | C | Port now | New |
|---|---|---|---|---|
| nohup | busybox | HUP SIG_IGN | **done**: `task.ignore` | `task.ignore` |
| tee -i | busybox | INT, PIPE SIG_IGN | **done**: `task.ignore` | `task.ignore` |
| time | busybox | INT, QUIT SIG_IGN while waiting | **done**: `task.ignore`; restored to SIG_DFL unless /proc/self/status says it was ignored; child `afterFork` + `prepareExec` | `task.ignore`, then restore |
| tar, data_extract_to_command, reformime | busybox / J | PIPE SIG_IGN/DFL around a child | **done**: `task.ignore`/`defaultAction`; children `afterFork` + `prepareExec` | `task.ignore`; child `prepareExec` |
| dd | busybox | USR1 prints stats (handler) | **done**: USR1 inbox; reads and writes wait in `io.poll` with its mask and print the stats on arrival (not made when fd 0 or 1 is closed: see the note) | inbox, `tryRecv` per block |
| top | busybox | BB_FATAL_SIGS: restore tty, kill_myself_with_sig | **done**: cancelOn + killMyselfWithSig | (pilot) |
| udhcpc | bb/q | USR1 renew, USR2 release, TERM exit (signal pipe, record_signo) | **done**: task.signals inbox + pollWait (the pilot pattern) | — |
| udhcpc6 | busybox | USR1 renew, USR2 release, TERM exit (signal pipe, record_signo) | **done**: task.signals inbox + pollWait, as udhcpc | — |
| dhcprelay | busybox | none (no signal pipe; a fatal signal's default action ends it) | — (the C installs no handlers) | — |
| udhcpd | busybox | USR1 write leases, USR2 ignore, TERM write leases then exit (signal pipe) | **done**: task.signals inbox + pollWait; the reaction is in the main loop (writeLeases, then exit 0) | — |
| bc, dc | busybox | INT record_signo: "interrupted execution" | **done**: in a terminal, execution in `cancellable([INT])`, `checkpoint` in mul/div and the interpreter loop, an INT inbox between runs; "interrupted execution" at the next read, exit 1 in a script | `cancellable([INT])` + `checkpoint` |
| mpstat | busybox | ALRM interval | timed sleep | already a completion (`task.sleep`) |
| hexedit | busybox | INT/TERM/HUP restore tty, kill_myself | **done**: `cancelOn(fatalSigs)`, a `Tty` guard restores the terminal, `killMyselfWithSig` | `cancelOn` + tty guard |
| script | busybox | CHLD, WINCH record_signo | **done**: `adopt(child)`, its pidfd in `io.poll`; no WINCH (the C has none, a TODO) | `adopt(child)`, inbox WINCH, `io.poll` |
| nsenter, unshare | busybox | kill_myself_with_sig after child | **done**: `adopt(pid).wait()`, `killMyselfWithSig` of the child's signal; child `afterFork` + `prepareExec` | re-raise via exit-status rule |
| mkfs.minix | J | ALRM progress | **done**: a deadline checked in the block loop (alarm_intr) | `task.sleep`/deadline |
| crond | J | HUP SIG_IGN | **done**: nothing to do (the C ignores nothing: signal(SIGHUP, SIG_IGN) is commented out) | `task.ignore` |
| syslogd, klogd, logread | J | INT/TERM/QUIT stop, HUP reopen, record_signo | **done**: `cancelOn` (syslogd TERM/INT, klogd and logread the fatal signals), `io.poll`/`task.sleep` waits, `killMyselfWithSig`; syslogd HUP `task.ignore` (no reopen in the C) | `cancelOn` + inbox HUP |
| runsv, runsvdir, svlogd | J | CHLD, TERM, HUP, USR1/2, CONT, ALRM; sig_block | **done**: children adopted (pidfds in `io.poll`), TERM/HUP/ALRM an inbox read by the poll, `prepareExec` in children | (P) |
| fsck | J | INT/TERM record_signo, USR1 progress | **not intercepted** (2026-12-06): the loops read `bb.gotSignal()`, which nothing sets, so INT/TERM keep their default action and end fsck at once instead of the C's stop-and-return-the-OR-ed-status; see STATUS.md | `cancellable` + inbox |
| less, more | E | WINCH, kill_myself; TSTP | **done**: ISIG on as in C; `cancelOn(fatalSigs)` ends the waits, then restore tty + `killMyselfWithSig` (less) / newline, tty, exit 1 (more); less WINCH inbox in its `io.poll` | tty guard, `cancelOn`, inbox WINCH/TSTP |
| vi | E | INT/TSTP/CONT/WINCH, sigsetjmp | **done**: ISIG on; INT/TSTP/WINCH inbox in the key wait (restart, SIGSTOP as C, redraw); `:!` is system() with QUIT ignored and INT dropped; fatal signals uncaught as in C | tty guard, inbox, `stopSelf` |
| lineedit (ash, hush, bc, ed...) | libbb | WINCH sigaction | **done** (2026-12-06): SIGWINCH is one of the caller's inbox signals (`LineInput.sigMask`); the key wait is `io.poll` with that mask (WINCH redraws and waits again, any other signal ends the read with `LineResult.sig`); `libbb/poll_with_signals` (ppoll) is gone | inbox WINCH via the caller |
| ping | H | INT summary, ALRM interval | **extern fn handler** | `cancelOn` caught in main, `io.poll` deadline |
| telnet | H | INT, TSTP, WINCH record_signo | **extern fn handler** | inbox, `io.poll` |
| nc | H | ALRM -w, CHLD (-e) | **extern fn handler** | `within`, `adopt` |
| tcpsvd, udpsvd | H | CHLD reap, sig_block | **extern fn handler** | `adopt` children, `io.poll` |
| inetd | H | CHLD, HUP reload, TERM/INT, ALRM retry | **extern fn handler** | `adopt`, inbox HUP, `cancelOn` |
| httpd | H | CHLD, HUP, TERM, ALRM (CGI timeout) | **extern fn handler** | `adopt`, inbox HUP, `within` |
| telnetd | H | CHLD reap, HUP SIG_IGN | **extern fn handler** | `adopt`, `task.ignore` |
| ftpd | H | ALRM idle timeout, CHLD | **extern fn handler** | `within`, `adopt` |
| wget | H | ALRM -T timeout | ? | `within` |
| ash, sh | I | everything: traps, INT, CHLD, TSTP/TTOU/TTIN ignore, read builtin, wait | **done** (2026-12-06): every caught signal is a `task.signals` inbox (`Sh.watch`); `setsignal`/`trapSet` pick watch vs `task.ignore`/`defaultAction`; `wait`, the `read` builtin and the line editor park in `io.poll` with the inbox mask; a forked child resets its event loop (`proc.afterFork`) and re-watches SIGCHLD, and `proc.prepareExec` runs before exec; see the notes | no `extern fn` handler, no sigsuspend |
| hush | I | record_pending_signo for TERM/INT/HUP/QUIT/CHLD and traps; restore_ttypgrp_and_killsig_or__exit for ABRT/PIPE/ALRM; sigsuspend in wait | **done** (2026-12-06): the same inbox model (`Hs.watch`); `installSighandler` is watch / `task.ignore` / `defaultAction`; the wait builtin parks with `io.poll` instead of sigsuspend; a fatal signal wakes the wait and dies at the safe point (`restoreTtypgrpAndKillsigOrExit`); children `afterForkChild` (own loop, inherited special handlers reinstalled); see the notes | no `extern fn` handler, no sigsuspend |
| cttyhack | I | none | | |

"?" means the applet is in progress on that branch.

## Notes from the shells (2026-12-06)

- **What remains raw in ash, hush and lineedit: nothing.** No `extern fn` signal
  handler is installed and no wait is a raw `sigsuspend`/`ppoll` any more.
  The mask is 64 bits now: `Watch.watched`/`interrupting`, `ReadParams.sigMask`
  and `io.poll`'s `sigMask` are `u64` (bit `s-1` for signal `s`), so the
  real-time signals 32-64 are watched like any other. `trap ... RTMIN+n`,
  `trap ''` and a trap taken during `read` or the line editor behave as in the
  C. One backend caveat remains: glibc's `sigaddset` reserves 32 and 33 for
  NPTL, so the C backend cannot watch those two (the native backend can);
  34-64 work on both. A signal that arrives during a long compute stretch is
  still recorded at the next safe point, not inside a handler (every blocking
  wait is a park, so no wait can miss it).
- **A safe point reads the inbox at most once a millisecond.** Reading the
  signalfd at every command boundary cost three system calls per command
  (getpid, read, poll with no descriptors): a 100000-iteration loop made 1.8
  million of them and took 0.84 s CPU against the C busybox's 0.08 s.
  `shell_common.pendingCheckDue` now applies `task.checkpoint`'s 1 ms rule, so
  a signal is acted on up to 1 ms late, never lost (the signalfd keeps it; the
  read builtin, the line editor and `wait` still read it at once). A signal
  the shell sends itself must not wait for the clock: `raiseSelf`, the `kill`
  builtin and the ^C path force the next check, so `trap ...; kill -USR1 $$;
  echo` runs the trap before echo, as in the C.
- **The runtime's descriptors and a shell's fds.** The runtime places its
  epoll set, signalfd, helper eventfd and io_uring ring at the top of the
  descriptor range: base `max(3, RLIMIT_NOFILE - 8)`, moved there with
  `F_DUPFD_CLOEXEC` (see design/concurrency.md). Every number below them is
  the program's, so a script's 3, 4, 5 (`exec 3>f; exec 4<f`) and a closed
  0-2 stay the script's however high the script opens. The shells no longer
  hold low descriptors open. At `RLIMIT_NOFILE` 11 or less the two ranges
  meet and a program that opens every descriptor can still collide; that is
  the documented fallback.
- **hush exits on a signal at the prompt, as the reference does.** The C's
  `show_prompt_and_get_stdin`, when `pending_set` is non-empty, sets
  `bb_got_signal = -1`; `check_and_run_traps` then zeroes it and the following
  `if (!bb_got_signal)` reports EOF, so hush exits (a trapped USR1 at the
  prompt does this in the reference, and the hush tmux case encodes it).
  A SIGCHLD without a CHLD trap is removed from the set at that point
  (`promptPending`): it carries no action and, racing in after `bg` continued
  a job, used to make hush exit at random.
- **Tests.** ash: difftest 252/252 + 1 skipped, tmux 46/46. hush: difftest
  169/169, tmux 47/47. New cases: a trapped real-time signal (34 and 64), a
  trapped signal during `read` and at the prompt (tmux), an ignored and an
  untrapped real-time signal, a window resize while editing (ash and hush),
  `exec 3>f` / `exec 4<f` and `read <&4` (difftest), an ignored INT inherited
  across exec, a TERM fatal to the shell itself. `testsuite.sh BIN ash` runs no
  tests: the reference's `testsuite/ash.tests` guards itself out (its
  `test x"CONFIG_SCRIPT" = x"y"` lines lack the `$`), and the reference has no
  `hush.tests`; both binaries report the same nothing.

## Notes from the rollout (P, 2026-12-05)

- **Runtime descriptors on 0-2 (fixed 2026-12-06).** The runtime used to open
  its signalfd and epoll fd lazily at the lowest free number, so an applet
  that started with fd 0 or 1 closed (`dd <&-`) had them taken; dd skipped its
  USR1 inbox then. The runtime now moves its descriptors to the top of the
  range (`max(3, RLIMIT_NOFILE - 8)`), so dd keeps the inbox with 0 or 1
  closed and the applet's descriptors are its own.
- **Like-for-like where the plan said otherwise.** syslogd and klogd have no
  HUP reopen: syslogd ignores HUP, klogd dies of it (BB_FATAL_SIGS). crond
  ignores nothing (its signal(SIGHUP, SIG_IGN) is commented out). script has
  no WINCH handling (a TODO in the C). vi catches no fatal signal: TERM or HUP
  kill it with the terminal left raw, as the C does. vi stops itself with
  SIGSTOP (raise(SIGSTOP) in tstp_handler), not `task.stopSelf` (SIGTSTP),
  so the shell reports the stop the same way.
- **Not tested, reference unusable.** bc sent SIGINT (not typed ^C) while it
  waits at its prompt: the reference spins at 100% CPU with no output. The
  tmux cases type ^C instead (at the prompt, in a calculation, in a script
  given on the command line) and pass on both sides.
- **Not tested, needs privileges or time.** klogd's signal path needs
  CAP_SYSLOG (klogctl); mkfs.minix's 5 s progress needs a block check longer
  than 5 s.
- **Small windows.** hexedit: a fatal signal outside the wait for a key ends
  the C with status 0 (its handler feeds CTRL-X); the port dies of the signal
  there. vi: SIGINT restarts the command loop after the current command; the
  C's siglongjmp can cut a long command short.
