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

`top` (procps/top.lxl): `task.cancelOn([INT, TERM, HUP])`, the raw terminal
as a guard whose drop restores it, an inbox with SIGWINCH and SIGTSTP
(`task.stopSelf()`), `io.poll(stdin, delay, inbox)` per frame. Checked with
the tmux harness against the reference, including `kill -TERM`,
`kill -WINCH` and Ctrl-Z/`fg`. The other applets follow its pattern.

## Inventory (2026-12-05)

"C" is what the reference installs; "Port now" is what the port does today.

| Applet | Branch | C | Port now | New |
|---|---|---|---|---|
| nohup | busybox | HUP SIG_IGN | signalDisp | `task.ignore` |
| tee -i | busybox | INT, PIPE SIG_IGN | signalDisp | `task.ignore` |
| time | busybox | INT, QUIT SIG_IGN while waiting | signalDisp | `task.ignore`, then restore |
| tar, data_extract_to_command, reformime | busybox / J | PIPE SIG_IGN/DFL around a child | signalDisp | `task.ignore`; child `prepareExec` |
| dd | busybox | USR1 prints stats (handler) | **extern fn handler** | inbox, `tryRecv` per block |
| top | busybox | INT/TERM/HUP: restore tty, kill_myself_with_sig | none | **pilot** (above) |
| bc, dc | busybox | INT record_signo: "interrupted execution" | none | `cancellable([INT])` + `checkpoint` |
| mpstat | busybox | ALRM interval | timed sleep | already a completion (`task.sleep`) |
| hexedit | busybox | INT/TERM/HUP restore tty, kill_myself | own signalfd | `cancelOn` + tty guard |
| script | busybox | CHLD, WINCH record_signo | pidfd + flag | `adopt(child)`, inbox WINCH, `io.poll` |
| nsenter, unshare | busybox | kill_myself_with_sig after child | wait status | re-raise via exit-status rule |
| mkfs.minix | J | ALRM progress | ? | `task.sleep`/deadline |
| crond | J | HUP SIG_IGN | ? | `task.ignore` |
| syslogd, klogd, logread | J | INT/TERM/QUIT stop, HUP reopen, record_signo | ? | `cancelOn` + inbox HUP |
| runsv, runsvdir, svlogd | J | CHLD, TERM, HUP, USR1/2, CONT, ALRM; sig_block | **extern fn handlers** | `adopt` children, inbox, `cancelOn` |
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
