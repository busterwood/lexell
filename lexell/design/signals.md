# Signals: cancellation, completions and messages

Status: design, 2026-12-05. Extends design/concurrency.md ("Signals as
events"); nothing there is undone. Prompted by the BusyBox port
(busybox/PLAN.md), whose applets use signals in every way C allows.

## 1. The idea

A Unix signal is one transport for four different things. Lexell gives each
the abstraction it already has, so a program never deals with "a signal"
as such, and no Lexell code ever runs inside a signal handler.

| What the signal means | Signals | Lexell abstraction |
|---|---|---|
| **Stop what you are doing** | SIGINT, SIGTERM, SIGHUP (terminal gone), SIGQUIT | **Cancellation** of a task or scope: every park gives `Err(Cancelled)`, drops run on the way out |
| **Something you started has finished** | SIGCHLD (child changed state), SIGALRM (timer), SIGIO | **Completions**: `proc.Child.wait`, `task.sleep`, `task.within`, a wait on a descriptor |
| **Do this / the world changed** | SIGHUP as "reload", SIGUSR1, SIGUSR2, SIGWINCH, SIGTSTP, SIGCONT | **An inbox**: a receiver of signal numbers, like a channel's receiving end |
| **Your operation failed** | SIGSEGV, SIGFPE, SIGBUS, SIGILL, SIGPIPE | **Errors and traps**, as today (a fault is a trap; `net` writes give `EPIPE`) |

A signal is a one-way, unsolicited message from outside the process with
almost no payload. Nothing replies to it, so it is not a request. Most
real programs use it for one thing, "stop, but clean up first", and
structured cancellation with drops is exactly that. The remaining
genuinely message-like uses (reload, report status, resized) are an inbox.
Completions never need a signal at all: the runtime already waits on the
child (pidfd), the timer and the descriptor directly.

The runtime keeps the concurrency.md decision: a watched signal is blocked
on the program's thread and read from a signalfd in the epoll set. There is
no asynchronous handler, so no Lexell code can be interrupted half way
through an allocation, and system calls need no `EINTR` handling for it.

## 2. Cancellation

```lxl
task.cancelOn(sigs: &[]int)
task.cancellable[R](sigs: &[]int, f: &fn(): R): Result[R, Interrupted]
pub type Interrupted = value record { sig: int }
```

- `cancelOn(sigs)`: from now on each of `sigs` cancels the program's root
  task (main and everything it started). Watching starts at the call.
- `cancellable(sigs, f)`: while `f` runs, each of `sigs` cancels the task
  running `f` (and what it started) instead of the root; the call returns
  `Err(Interrupted{sig})` when that happened and `f` has unwound, otherwise
  `Ok` of `f`'s result. Nested calls stack: the innermost binding of a signal
  wins, and on return the outer binding is back. This is a shell's Ctrl-C
  (cancel the command, not the shell) and bc's (cancel the calculation,
  back to the prompt).
- **Unwinding** is ordinary cancellation (concurrency.md): every wait,
  `sleep`, `net`, `proc` and descriptor wait gives `Err(Cancelled)` at once,
  `try` propagates it, drops run. Cleanup that must happen (restore the
  terminal, remove a temp file, kill a child group) is a value's `drop`.
- **Compute loops** call `task.checkpoint(): Result[Unit, Cancelled]` where
  C would test a flag. It is a load and a compare; at most once a
  millisecond (vDSO clock) it also reads the signalfd without waiting, so a
  loop that never parks still sees the signal within about 1 ms. The
  existing "poll every 64 switches" stays for programs that do park.
- **Blocking C calls are not interrupted** (they are not cancellation points
  today either). A wait that must be interruptible parks instead:
  `io.waitReadable(fd)`/`io.waitWritable(fd)` (the existing
  `lxllib_fd_wait`, made public), `proc` waits, `task.sleep`.
- **Exit status.** When the root was cancelled by signal S and main ends by
  propagating the cancellation (or returning `Err(Cancelled)`), the runtime
  restores S's default action and raises S once the drops have run: the
  parent sees "killed by S" (a shell prints 130 for SIGINT), exactly as for a
  C program that dies of the default action or re-raises from a handler.
  When main catches the cancellation and returns normally, its exit code is
  used (ping prints its summary and exits 0 or 1). `task.cancelledBy(): int`
  gives the signal that cancelled the current task, or 0.
- **A second arrival while unwinding** from the same signal takes the
  default action at once (the "press Ctrl-C again" escape from a hung
  cleanup), as the worker supervisor already does for its drain.

## 3. Completions

- Children: `proc.Child.wait()` parks on the child's pidfd (exists).
  Programs that fork themselves (ported C) wrap the pid:
  `proc.adopt(pid): Child`, which opens the pidfd, so the child can be
  waited on, raced and cancelled like any other. SIGCHLD is never needed.
- Timers: `task.sleep(ms)`, `task.within(ms, f)` (exist). SIGALRM is never
  needed.
- Descriptors: `io.waitReadable(fd)`, `io.waitWritable(fd)` (new, public
  wrappers of `lxllib_fd_wait`, cancellable, deadline-aware).
- Racing: `task.any` over futures (exists). For ported C, which is written
  as poll loops, `io.poll(fds: mut &[]PollFd, ms: int, sigMask: u64):
  Result[Polled, IoError]` parks on several descriptors, the signals of an
  inbox (`inbox.mask()`, a 64-bit mask, 0 for none) and a timeout at once,
  and reports which are ready (`Polled{ready, sig}`; `ECANCELED`/`ETIMEDOUT`
  as errors).

## 4. The inbox

```lxl
let inbox = task.signals(&[SIGHUP, SIGUSR1, SIGWINCH])   // task.Signals
inbox.recv(): Result[int, Cancelled]    // parks for the next one
inbox.tryRecv(): Option[int]            // no wait: a pending one, if any
// dropping the inbox gives those signals their default action again
```

- A pending **set**, not a queue: arrivals of one signal before it is
  received merge into one, as POSIX does. Of several pending signals the
  lowest-numbered comes first, as the kernel delivers them.
- Each signal has at most one owner at a time: a cancellation binding or an
  inbox. `signals` and `cancelOn` panic when asked for an owned signal (exit
  with the location), so two parts of a program cannot both think they handle
  it. `trySignals` and `tryCancelOn` are the same calls without the panic:
  `Err(SignalError.Busy(sig))` names the signal whose owner conflicts, and
  takes nothing at all, so the other signals of the call stay free; a signal
  the program cannot watch is `Err(SignalError.Unwatchable(sig))`, and any
  other runtime error `Err(SignalError.System(errno))`.
- **64-bit masks.** Every signal mask -- `task.signals`, `cancelOn`,
  `cancellable`, `watchSignals`/`waitSignal`, `Signals.mask()` and
  `io.poll`'s `sigMask: u64` -- is a 64-bit value with bit `s-1` for signal
  `s`, so Linux's real-time signals (SIGRTMIN to SIGRTMAX, 34 to 64 under
  glibc) are watched, cancelled and polled like any other: `signalfd` takes
  a full `sigset_t`, and the runtime's watched, pending and inbox masks are
  `uint64_t`. The signals a program cannot handle are still refused with a
  panic: SIGKILL (9), SIGSTOP (19) and the faults (4, 5, 7, 8, 11), and a
  number outside 1..64. 32 and 33 are the two real-time numbers glibc
  reserves for NPTL: the library accepts them, but the C runtime's
  `sigaddset` refuses them, so only the native backend can watch them.
- **Stop and continue.** An inbox holding SIGTSTP lets a full-screen program
  restore the terminal first, then `task.stopSelf()`: SIGTSTP's default
  action and a raise, so the process really stops; the call returns after
  SIGCONT, and the program puts the terminal back. Without an inbox, SIGTSTP
  keeps its default action (stop).

## 5. Dispositions and children

- A signal nobody watches keeps its default action: a program that does
  nothing about signals behaves as a C program that does nothing.
- `task.ignore(sig)` sets SIG_IGN (nohup, `tee -i`, `trap '' INT`, a shell
  ignoring SIGTSTP); `task.defaultAction(sig)` sets SIG_DFL and ends any
  watch of it. An ignored signal stays ignored across exec, as POSIX says.
- `task.disposition(sig): SignalDisposition` reads what the signal does now:
  `Default` (SIG_DFL), `Ignore` (SIG_IGN) or `Caught` (a handler C code
  installed); `task.isIgnored(sig): bool` is the question a shell asks at
  startup ("did I inherit SIGINT as SIG_IGN from the `&` job?"). Both are
  `sigaction(sig, NULL, &old)` and change nothing. A watched signal is
  blocked and read from the signalfd, so its disposition stays what it was
  (`Default` unless the program inherited SIG_IGN). A signal outside 1..64
  is a panic (sigaction's EINVAL), like `ignore` and `defaultAction`.
- **Exec.** A child starts with an empty mask, every watched signal back to
  its default action (even one ignored before it was watched) and other
  ignored ones still ignored: the state POSIX gives a C program's handled
  signals at exec. `proc.start` does this (the spawn path), and
  `proc.prepareExec()` does it for a program that forks and execs itself.
- **Fork.** After a `fork()` from C, the child's event loop objects (epoll
  set, signalfd, io_uring ring) are still the parent's open files, so a
  signal or descriptor call in the child would change the parent's (found in
  the tcpsvd port: `defaultAction` in the child emptied the parent's
  signalfd). `proc.afterFork()`, the first call in such a child, gives it its
  own loop: nothing registered, no helper threads, no signal watched (the
  watched ones go to their default action and are unblocked). The signal
  calls, `io.poll` and the descriptor waits also do it themselves when they
  see a new pid. `proc.Child` has `pidfd()` (for `io.poll` over children),
  `tryWait()` and `release()` (a daemon's children outlive it).
- Faults are unchanged: a fault in Lexell code is a trap with its location.
  SIGPIPE keeps its default action (a write to a closed pipe kills the
  process, status 141, as in C); `net` keeps using `MSG_NOSIGNAL`.

## 6. Examples

```lxl
// bc: Ctrl-C cancels the calculation, not bc
match task.cancellable(&[SIGINT], fn(): Result[Num, BcErr] { return eval(mut &g, &e) }) {
    Ok(r) { show(r) }
    Err(_) { bb.errorMsg("interrupted execution") }
}
// ... and its inner loops: try task.checkpoint() every iteration of a long one

// top, less, vi: the terminal is a guard; SIGTERM/SIGHUP/SIGINT unwind to it
fn main() {
    task.cancelOn(&[SIGINT, SIGTERM, SIGHUP])
    let tty = RawTty.enter(0)          // drop: tcsetattr back
    let inbox = task.signals(&[SIGWINCH, SIGTSTP])
    runLoop(mut &g, &inbox)            // io.poll(stdin, delay, inbox) each frame
}                                      // killed by the signal after tty's drop

// dd: SIGUSR1 prints the statistics
let usr1 = task.signals(&[SIGUSR1])
while copying { copyBlock(); if usr1.tryRecv().isSome() { printStats() } }

// a daemon: reload on HUP, stop on TERM, children are futures
task.cancelOn(&[SIGTERM])
let hup = task.signals(&[SIGHUP])
// loop: io.poll([listener, child pidfds...], -1, Some(&hup))

// timeout: a child, a deadline, forwarded signals
let c = proc.adopt(spawnChild(&argv))
match task.within(secs * 1000, fn(): ... { return c.wait() }) { ... }
```

## 7. Runtime and library changes

- rt.c and rt.h (as built): the masks are `uint64_t` throughout (the
  library passes a `u64`), so all 64 signals fit. The signalfd reader gives
  each arrival to the innermost active `cancellable` region whose mask has
  it, else to the root (`cancelOn`), else to the inbox (the existing waiters
  and pending set). A
  region is not a new task: it records the task and its scope stack at entry;
  its signal cancels the task's parks (a flag, `rcancel`, that the region's
  end undoes unless a real cancellation came meanwhile) and the tasks of the
  scopes opened since. `rt_nsig` counts the bindings so that the loop waits
  in epoll (and polls every 64 switches) while one exists, without making
  blocking C calls go to the helpers. `checkpoint` reads the signalfd at most
  once a millisecond; `rt_finish` re-raises the root's signal; a second
  arrival for the root while unwinding raises at once. Ownership: a mask of
  the inboxes' signals, checked against `cancelOn` both ways; `lxllib_sig_busy`
  and `lxllib_sig_busy_cancel` read it (without taking anything) so that the
  try forms can name the signal of a conflict. `lxllib_sig_query` is
  `sigaction(sig, NULL, &old)`, returning 0 SIG_DFL, 1 SIG_IGN, 2 a handler,
  or -errno.
- lib/task.lxl: `cancelOn`/`tryCancelOn`, `cancellable`, `Interrupted`,
  `checkpoint`, `cancelledBy`, `signals`/`trySignals`/`Signals` (`recv`,
  `tryRecv`, drop), `SignalError` (`Unwatchable`, `Busy`, `System`), `ignore`,
  `defaultAction`, `disposition`/`isIgnored` (`SignalDisposition`),
  `stopSelf`; `watchSignals`/`waitSignal`/`terminated` stay
  and become an inbox underneath.
- lib/io.lxl: `waitReadable`, `waitWritable`, `poll`. lib/proc.lxl:
  `adopt`, `prepareExec`.
- docs/lang/concurrency.md: a "Signals" section with the table of section 1.
- Tests (tests/run), one per row of section 1 and per example of section 6,
  each sending real signals to the process: root cancellation with a drop
  and the re-raised status; nested `cancellable`; `checkpoint` in a loop that
  never parks; inbox merge and order; `stopSelf` with SIGCONT; `adopt` and
  `prepareExec` (the child sees default SIGINT and inherited SIG_IGN); the
  second-arrival rule. The try forms: `Busy` (which takes nothing), `Unwatchable`
  and `System`; the disposition query before and after `ignore`/
  `defaultAction`, while watched, and in a forked child that inherited SIG_IGN.

## 8. Rollout

1. The runtime and library on main, with the tests above.
2. The BusyBox pilot: `top` on the `busybox` branch (cancellation, a
   terminal guard, an inbox with SIGWINCH and SIGTSTP), checked against the
   reference with the tmux harness, including `kill -TERM`, `kill -WINCH`
   and Ctrl-Z/`fg`.
3. Then every BusyBox applet that handles signals moves to it (list in
   busybox/SIGNALS.md), and libbb's raw `signal()` externs go.
