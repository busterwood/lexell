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
| bc, dc | busybox | INT record_signo: "interrupted execution" | none | `cancellable([INT])` + `checkpoint` |
| mpstat | busybox | ALRM interval | timed sleep | already a completion (`task.sleep`) |
| hexedit | busybox | INT/TERM/HUP restore tty, kill_myself | **done**: `cancelOn(fatalSigs)`, a `Tty` guard restores the terminal, `killMyselfWithSig` | `cancelOn` + tty guard |
| script | busybox | CHLD, WINCH record_signo | **done**: `adopt(child)`, its pidfd in `io.poll`; no WINCH (the C has none, a TODO) | `adopt(child)`, inbox WINCH, `io.poll` |
| nsenter, unshare | busybox | kill_myself_with_sig after child | **done**: `adopt(pid).wait()`, `killMyselfWithSig` of the child's signal; child `afterFork` + `prepareExec` | re-raise via exit-status rule |
| mkfs.minix | J | ALRM progress | ? | `task.sleep`/deadline |
| crond | J | HUP SIG_IGN | ? | `task.ignore` |
| syslogd, klogd, logread | J | INT/TERM/QUIT stop, HUP reopen, record_signo | ? | `cancelOn` + inbox HUP |
| runsv, runsvdir, svlogd | J | CHLD, TERM, HUP, USR1/2, CONT, ALRM; sig_block | **done**: children adopted (pidfds in `io.poll`), TERM/HUP/ALRM an inbox read by the poll, `prepareExec` in children | (P) |
| fsck | J | INT/TERM cancel, USR1 progress | ? | `cancellable` + inbox |
| less, more | E | WINCH, kill_myself; TSTP | signalDisp + kill self | tty guard, `cancelOn`, inbox WINCH/TSTP |
| vi | E | INT/TSTP/CONT/WINCH, sigsetjmp | signalDisp | tty guard, inbox, `stopSelf` |
| lineedit (ash, bc, ed...) | libbb | WINCH sigaction | ? | inbox WINCH via the caller |
| ping | H | INT summary, ALRM interval | **extern fn handler** | `cancelOn` caught in main, `io.poll` deadline |
| telnet | H | INT, TSTP, WINCH record_signo | **extern fn handler** | inbox, `io.poll` |
| nc | H | ALRM -w, CHLD (-e) | **extern fn handler** | `within`, `adopt` |
| tcpsvd, udpsvd | H | CHLD reap, sig_block | **extern fn handler** | `adopt` children, `io.poll` |
| inetd | H | CHLD, HUP reload, TERM/INT, ALRM retry | **extern fn handler** | `adopt`, inbox HUP, `cancelOn` |
| httpd | H | CHLD, HUP, TERM, ALRM (CGI timeout) | **extern fn handler** | `adopt`, inbox HUP, `within` |
| telnetd | H | CHLD reap, HUP SIG_IGN | **extern fn handler** | `adopt`, `task.ignore` |
| ftpd | H | ALRM idle timeout, CHLD | **extern fn handler** | `within`, `adopt` |
| wget | H | ALRM -T timeout | ? | `within` |
| ash, sh | I | everything: traps, INT, CHLD, TSTP/TTOU/TTIN ignore, read builtin, wait | **extern fn handler** + ppoll | `cancellable` per command, inbox for trapped signals, `adopt` jobs, `ignore`, `prepareExec` |
| cttyhack | I | none | | |

"?" means the applet is in progress on that branch.
