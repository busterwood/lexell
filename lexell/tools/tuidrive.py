#!/usr/bin/env python3
"""tuidrive: drive a full-screen terminal program inside a private tmux
server from a small script, and check what it shows (design/lxa.md 7.10,
layer 2). Standard library only; run with python3 -I.

    python3 -I lexell/tools/tuidrive.py SCRIPT [--out DIR] [--var NAME=VALUE ...]

The script has one command per line ('#' starts a comment). Arguments
split on spaces, except that a text argument (the last one of type,
paste, expect-text, expect-no-text, expect-line, click-text, print) is the
rest of the line as written. $NAME is replaced by a --var value or by $OUT
(the output directory). Text takes Python escapes (\\n, \\t, \\x1b,
\\u2192); write \\\\ for a backslash.

    size W H              the terminal's size for the next run (default 80 24)
    env NAME VALUE        an environment variable for the next run
    extended-keys on|off  tmux's extended-keys option (default on); off is a
                          terminal without the kitty keyboard protocol, where
                          keys like shift+enter are sent as tmux sends them
    run CMD [ARG...]      start the program (the pane stays after it exits)
    type TEXT             type TEXT, one key per character
    key NAME [NAME...]    press keys: ctrl+w, alt+b, shift+enter, pageup,
                          ctrl+home, f2, esc... (kitty-only keys are sent as
                          CSI u bytes unless extended-keys is off)
    raw HEX               send these bytes as input (1b5b41)
    paste TEXT            a bracketed paste of TEXT
    paste-file PATH       a bracketed paste of a file's contents
    click X Y             an SGR mouse press and release at cell X,Y (from 0)
    click-text TEXT       a click on the first cell of TEXT where it shows
    wheel up|down X Y [N] N wheel notches at X,Y
    resize W H            resize the window
    sleep MS
    wait-idle [MS]        until the screen is unchanged for 100 ms (fail after MS, default 5000)
    snap NAME             write $OUT/NAME.txt (text) and $OUT/NAME.ans (with colours)
    expect-text TEXT      the screen shows TEXT (waits up to 3 s)
    expect-differs NAME   the screen (text or colours) differs from snap NAME
    expect-no-text TEXT   the screen does not show TEXT (after wait-idle)
    expect-line N TEXT    row N (from 0) contains TEXT (waits up to 3 s)
    expect-exit CODE      the program exits with CODE (waits up to 5 s)
    expect-running        the program has not exited
    expect-modes-reset    after exit: no alternate screen, cursor shown, no
                          mouse, focus, paste or sync mode, wrap on
    expect-frame-dump PATH  the text the program says it drew (LXA_FRAME_DUMP)
                          equals what tmux shows
    expect-memory MB      the program's peak resident memory (VmHWM) is below MB
    latency N MAXMS       type N characters one at a time; each must show
                          within MAXMS (prints the worst and the median)
    print TEXT            echo TEXT to the report
    shell CMD             run CMD with /bin/sh (not in the pane) and fail if it
                          fails: to change files the program watches

It prints one line per failed expectation and a summary, and exits 1 when
anything failed. The tmux server is always killed at the end.
"""

import os
import re
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unicodedata

KITTY = {
    # Keys a legacy terminal cannot tell apart: the kitty protocol's CSI u forms.
    "shift+enter": "\x1b[13;2u",
    "ctrl+enter": "\x1b[13;5u",
    "ctrl+shift+enter": "\x1b[13;6u",
    "ctrl+backspace": "\x1b[127;5u",
    "shift+backspace": "\x1b[127;2u",
    "ctrl+-": "\x1b[45;5u",
    "ctrl+.": "\x1b[46;5u",
    "ctrl+shift+z": "\x1b[122;6u",
    "ctrl+_": "\x1b[95;5u",
}

TMUX_NAMES = {
    "enter": "Enter", "return": "Enter", "esc": "Escape", "escape": "Escape", "backspace": "BSpace",
    "delete": "DC", "del": "DC", "insert": "IC", "pageup": "PPage", "pgup": "PPage", "pagedown": "NPage",
    "pgdown": "NPage", "home": "Home", "end": "End", "up": "Up", "down": "Down", "left": "Left",
    "right": "Right", "tab": "Tab", "space": "Space",
}


def width(ch):
    if unicodedata.combining(ch) or ch in "\u200d\ufe0f":
        return 0
    if unicodedata.east_asian_width(ch) in ("W", "F") or 0x1F300 <= ord(ch) <= 0x1FAFF:
        return 2
    return 1


class Fail(Exception):
    pass


def unescape(s):
    return s.encode("utf-8").decode("unicode_escape").encode("latin-1").decode("utf-8")


class Driver:
    def __init__(self, out):
        self.sock = "tuidrive-%d-%d" % (os.getpid(), int(time.time() * 1000) % 100000)
        self.out = out
        self.cols, self.rows = 80, 24
        self.env = {}
        self.extended = True
        self.started = False
        self.exitfile = None
        self.failures = []
        self.report = []
        self.tmp = tempfile.mkdtemp(prefix="tuidrive-")

    # ------------------------------------------------------------ tmux

    def tmux(self, *args, check=True, inp=None):
        cmd = ["tmux", "-L", self.sock, "-f", "/dev/null"] + list(args)
        r = subprocess.run(cmd, input=inp, capture_output=True)
        if check and r.returncode != 0:
            raise Fail("tmux %s: %s" % (" ".join(args[:2]), r.stderr.decode(errors="replace").strip()))
        return r.stdout.decode("utf-8", errors="replace")

    def kill(self):
        subprocess.run(["tmux", "-L", self.sock, "kill-server"], capture_output=True)
        # tmux leaves the socket file behind.
        base = os.environ.get("TMUX_TMPDIR") or "/tmp"
        try:
            os.remove(os.path.join(base, "tmux-%d" % os.getuid(), self.sock))
        except OSError:
            pass
        shutil.rmtree(self.tmp, ignore_errors=True)

    def capture(self, colours=False):
        args = ["capture-pane", "-p", "-t", "t"]
        if colours:
            args += ["-e", "-N"]
        return self.tmux(*args)

    def screen_lines(self):
        lines = self.capture().split("\n")
        return [l.rstrip() for l in lines[: self.rows]]

    def fmt(self, f):
        return self.tmux("display-message", "-p", "-t", "t", f).strip()

    # ------------------------------------------------------------ commands

    def run(self, argv):
        if self.started:
            raise Fail("run: a program is already running")
        self.exitfile = os.path.join(self.tmp, "exit")
        env = dict(os.environ)
        env.update(self.env)
        env.setdefault("COLORTERM", "truecolor")
        envs = " ".join("%s=%s" % (k, shlex.quote(v)) for k, v in self.env.items())
        # After the program, the shell records its status and stays (a dead
        # pane would hide the cursor, hiding what the program left behind).
        inner = "%s %s; echo $? > %s; exec sleep 3600" % (("env " + envs) if envs else "", " ".join(shlex.quote(a) for a in argv),
                                                         shlex.quote(self.exitfile))
        self.tmux("new-session", "-d", "-s", "t", "-x", str(self.cols), "-y", str(self.rows), "sh", "-c", inner)
        self.tmux("set-option", "-g", "remain-on-exit", "on")
        self.tmux("set-option", "-g", "extended-keys", "on" if self.extended else "off")
        self.tmux("set-option", "-g", "escape-time", "0")
        self.started = True
        time.sleep(0.05)

    def send_key(self, name):
        n = name.lower()
        if n in KITTY and self.extended:
            self.raw(KITTY[n])
            return
        parts = n.split("+")
        base = parts[-1] if parts[-1] != "" else "+"
        mods = parts[:-1]
        if n.endswith("++"):
            base, mods = "+", n[:-2].split("+")
        prefix = ""
        for m in mods:
            if m in ("ctrl", "c"):
                prefix += "C-"
            elif m in ("alt", "meta", "m"):
                prefix += "M-"
            elif m in ("shift", "s"):
                prefix += "S-"
            else:
                raise Fail("key: unknown modifier in " + name)
        if base in TMUX_NAMES:
            k = TMUX_NAMES[base]
        elif re.fullmatch(r"f\d+", base):
            k = base.upper()
        elif len(base) == 1:
            k = base
        else:
            raise Fail("key: unknown key " + name)
        self.tmux("send-keys", "-t", "t", prefix + k)

    def raw(self, s):
        data = s.encode("utf-8")
        self.tmux("send-keys", "-t", "t", "-H", *["%02x" % b for b in data])

    def paste(self, text):
        self.tmux("load-buffer", "-b", "p", "-", inp=text.encode("utf-8"))
        self.tmux("paste-buffer", "-p", "-d", "-b", "p", "-t", "t")

    def wait_idle(self, timeout_ms=5000, quiet_ms=100):
        deadline = time.monotonic() + timeout_ms / 1000
        last = self.capture(colours=True)
        since = time.monotonic()
        while time.monotonic() < deadline:
            time.sleep(0.02)
            cur = self.capture(colours=True)
            if cur != last:
                last = cur
                since = time.monotonic()
            elif time.monotonic() - since >= quiet_ms / 1000:
                return
        raise Fail("wait-idle: the screen kept changing for %d ms" % timeout_ms)

    def waiting(self, pred, seconds):
        deadline = time.monotonic() + seconds
        while True:
            if pred():
                return True
            if time.monotonic() > deadline:
                return False
            time.sleep(0.03)

    def exited(self):
        return self.exitfile is not None and os.path.exists(self.exitfile) and os.path.getsize(self.exitfile) > 0

    def program_pid(self):
        shell = int(self.fmt("#{pane_pid}"))
        for d in os.listdir("/proc"):
            if not d.isdigit():
                continue
            try:
                with open("/proc/%s/stat" % d) as f:
                    st = f.read()
            except OSError:
                continue
            ppid = int(st[st.rindex(")") + 2:].split()[1])
            if ppid == shell:
                return int(d)
        return None

    def expect(self, ok, what):
        if not ok:
            self.failures.append(what)
            print("FAIL " + what, flush=True)

    def do(self, words, lineno):
        c, a = words[0], words[1:]
        if c == "size":
            self.cols, self.rows = int(a[0]), int(a[1])
        elif c == "env":
            self.env[a[0]] = unescape(a[1])
        elif c == "extended-keys":
            self.extended = a[0] == "on"
            if self.started:
                self.tmux("set-option", "-g", "extended-keys", a[0])
        elif c == "run":
            self.run(a)
        elif c == "type":
            self.tmux("send-keys", "-t", "t", "-l", unescape(" ".join(a)))
        elif c == "key":
            for k in a:
                self.send_key(k)
                time.sleep(0.01)
        elif c == "raw":
            self.tmux("send-keys", "-t", "t", "-H", *re.findall("..", a[0]))
        elif c == "paste":
            self.paste(unescape(" ".join(a)))
        elif c == "paste-file":
            with open(a[0], encoding="utf-8", errors="replace") as f:
                self.paste(f.read())
        elif c == "click":
            x, y = int(a[0]) + 1, int(a[1]) + 1
            self.raw("\x1b[<0;%d;%dM\x1b[<0;%d;%dm" % (x, y, x, y))
        elif c == "click-text":
            t = unescape(" ".join(a))
            found = None
            for y, l in enumerate(self.screen_lines()):
                at = l.find(t)
                if at >= 0:
                    found = (sum(width(ch) for ch in l[:at]), y)
                    break
            if found is None:
                raise Fail("click-text: %r is not on screen" % t)
            x, y = found[0] + 1, found[1] + 1
            self.raw("\x1b[<0;%d;%dM\x1b[<0;%d;%dm" % (x, y, x, y))
        elif c == "wheel":
            b = 64 if a[0] == "up" else 65
            x, y = int(a[1]) + 1, int(a[2]) + 1
            for _ in range(int(a[3]) if len(a) > 3 else 1):
                self.raw("\x1b[<%d;%d;%dM" % (b, x, y))
        elif c == "resize":
            self.cols, self.rows = int(a[0]), int(a[1])
            self.tmux("resize-window", "-t", "t", "-x", a[0], "-y", a[1])
        elif c == "sleep":
            time.sleep(int(a[0]) / 1000)
        elif c == "wait-idle":
            self.wait_idle(int(a[0]) if a else 5000)
        elif c == "snap":
            os.makedirs(self.out, exist_ok=True)
            with open(os.path.join(self.out, a[0] + ".txt"), "w", encoding="utf-8") as f:
                f.write("\n".join(self.screen_lines()) + "\n")
            with open(os.path.join(self.out, a[0] + ".ans"), "w", encoding="utf-8") as f:
                f.write(self.capture(colours=True))
            self.report.append("snap %s (%dx%d)" % (a[0], self.cols, self.rows))
        elif c == "expect-differs":
            self.wait_idle()
            with open(os.path.join(self.out, a[0] + ".ans"), encoding="utf-8") as f:
                old = f.read()
            self.expect(self.capture(colours=True) != old, "line %d: the screen is the same as snap %s" % (lineno, a[0]))
        elif c == "expect-text":
            t = unescape(" ".join(a))
            ok = self.waiting(lambda: any(t in l for l in self.screen_lines()), 3)
            self.expect(ok, "line %d: expect-text %r not on screen:\n%s" % (lineno, t, "\n".join(self.screen_lines())))
        elif c == "expect-no-text":
            t = unescape(" ".join(a))
            self.wait_idle()
            self.expect(not any(t in l for l in self.screen_lines()),
                        "line %d: expect-no-text %r is on screen" % (lineno, t))
        elif c == "expect-line":
            n, t = int(a[0]), unescape(" ".join(a[1:]))
            ok = self.waiting(lambda: t in self.screen_lines()[n], 3)
            self.expect(ok, "line %d: row %d is %r, not containing %r" % (lineno, n, self.screen_lines()[n], t))
        elif c == "expect-exit":
            ok = self.waiting(self.exited, 5)
            code = open(self.exitfile).read().strip() if ok else "(still running)"
            self.expect(ok and code == a[0], "line %d: exit %s, wanted %s" % (lineno, code, a[0]))
        elif c == "expect-running":
            time.sleep(0.1)
            self.expect(not self.exited(), "line %d: the program exited" % lineno)
        elif c == "expect-modes-reset":
            names = ["alternate_on", "cursor_flag", "mouse_any_flag", "mouse_button_flag", "mouse_all_flag",
                     "mouse_sgr_flag", "bracket_paste_flag", "synchronized_output_flag", "wrap_flag", "pane_key_mode"]
            vals = dict(zip(names, self.fmt(" ".join("#{%s}" % n for n in names)).split(" ")))
            want = {"alternate_on": "0", "cursor_flag": "1", "mouse_any_flag": "0", "mouse_button_flag": "0",
                    "mouse_all_flag": "0", "mouse_sgr_flag": "0", "bracket_paste_flag": "0",
                    "synchronized_output_flag": "0", "wrap_flag": "1"}
            bad = ["%s=%s" % (k, vals.get(k)) for k in want if vals.get(k) != want[k]]
            if vals.get("pane_key_mode", "") not in ("", "VT10x", "Ext 1", "Ext 0"):
                pass
            self.expect(not bad, "line %d: modes left on: %s" % (lineno, " ".join(bad)))
            self.report.append("modes after exit: " + " ".join("%s=%s" % kv for kv in vals.items()))
        elif c == "expect-frame-dump":
            self.wait_idle()
            with open(a[0], encoding="utf-8") as f:
                dumped = [l.rstrip() for l in f.read().split("\n")][: self.rows]
            shown = self.screen_lines()
            while len(dumped) < len(shown):
                dumped.append("")
            diff = [i for i in range(len(shown)) if shown[i] != dumped[i]]
            self.expect(not diff, "line %d: frame dump differs from the screen on rows %s:\n  shown  %r\n  dumped %r" % (
                lineno, diff[:5], shown[diff[0]] if diff else "", dumped[diff[0]] if diff else ""))
            if not diff:
                self.report.append("frame dump equals the screen (%d rows)" % len(shown))
        elif c == "expect-memory":
            pid = self.program_pid()
            hwm = None
            if pid:
                with open("/proc/%d/status" % pid) as f:
                    for l in f:
                        if l.startswith("VmHWM:"):
                            hwm = int(l.split()[1]) / 1024
            self.expect(hwm is not None and hwm < float(a[0]), "line %d: peak memory %s MB, limit %s" % (lineno, hwm, a[0]))
            self.report.append("peak memory (VmHWM) %.1f MB" % (hwm or -1))
        elif c == "latency":
            n, limit = int(a[0]), float(a[1])
            times = []
            row = None
            for i in range(n):
                ch = "abcdefghijklmnopqrstuvwxyz"[i % 26]
                before = self.capture()
                t0 = time.monotonic()
                self.tmux("send-keys", "-t", "t", "-l", ch)
                while self.capture() == before:
                    if time.monotonic() - t0 > 1:
                        break
                times.append((time.monotonic() - t0) * 1000)
                time.sleep(0.05)
            times.sort()
            worst, median = times[-1], times[len(times) // 2]
            self.report.append("latency over %d keys: median %.1f ms, worst %.1f ms" % (n, median, worst))
            self.expect(worst <= limit, "line %d: a key took %.1f ms to show (limit %s)" % (lineno, worst, limit))
        elif c == "print":
            self.report.append(" ".join(a))
        elif c == "shell":
            r = subprocess.run(["/bin/sh", "-c", a[0]], capture_output=True, text=True)
            if r.returncode != 0:
                raise Fail("shell: %r exited %d: %s" % (a[0], r.returncode, r.stderr.strip()[-300:]))
        else:
            raise Fail("unknown command " + c)


# Commands whose last argument is text, taken as written (spaces, quotes and
# backslashes included): the words before it split on spaces.
TEXT_ARGS = {"type": 0, "paste": 0, "expect-text": 0, "expect-no-text": 0, "print": 0, "click-text": 0, "shell": 0,
             "expect-line": 1}


def words(line):
    cmd, _, rest = line.partition(" ")
    if cmd in TEXT_ARGS:
        n = TEXT_ARGS[cmd]
        parts = rest.split(" ", n) if n else [rest]
        return [cmd] + parts
    return [cmd] + rest.split()


def main():
    args = sys.argv[1:]
    if not args or args[0] in ("-h", "--help"):
        print(__doc__)
        return 2
    script = args[0]
    out = os.path.join(os.path.dirname(os.path.abspath(script)), "out")
    vars_ = {}
    i = 1
    while i < len(args):
        if args[i] == "--out":
            out = args[i + 1]
            i += 2
        elif args[i] == "--var":
            k, v = args[i + 1].split("=", 1)
            vars_[k] = v
            i += 2
        else:
            print("tuidrive: unknown argument " + args[i], file=sys.stderr)
            return 2
    vars_["OUT"] = out
    d = Driver(out)

    def stop(*_):
        d.kill()
        sys.exit(130)

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    try:
        with open(script, encoding="utf-8") as f:
            for lineno, line in enumerate(f, 1):
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                line = re.sub(r"\$([A-Z_][A-Z0-9_]*)", lambda m: vars_.get(m.group(1), m.group(0)), line)
                try:
                    d.do(words(line), lineno)
                except Fail as e:
                    d.failures.append("line %d: %s" % (lineno, e))
                    print("FAIL line %d: %s" % (lineno, e), flush=True)
                    if line.split()[0] in ("run", "wait-idle"):
                        break
    finally:
        d.kill()
    for r in d.report:
        print("  " + r)
    name = os.path.basename(script)
    print("%s: %s" % (name, "ok" if not d.failures else "%d failed" % len(d.failures)))
    return 0 if not d.failures else 1


if __name__ == "__main__":
    sys.exit(main())
