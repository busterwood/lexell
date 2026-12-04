#!/usr/bin/env python3
r"""Memory soak for lxa's full-screen session: the real lxa (-O) in a private
tmux server, with the scripted provider (LXA_SCRIPT) in place of a model, so
nothing is paid for. It samples the process's resident memory (VmRSS) and
its peak (VmHWM) from /proc through these phases:

  start       the empty screen
  turns       TURNS prompts, each answered with commands (seq), file reads
              and a Markdown reply; a sample every 10 turns
  fan-out     one prompt that starts SUBAGENTS subagents at once, each making
              CALLS tool calls (read, grep, bash); sampled every 0.5 s
  scroll      PageUp to the top of the transcript and End back
  compact     /compact, then 10 s idle
  new         /new (the session is paused and left), then 10 s idle

    python3 -I lexell/cmd/lxa_soak.py [--turns N] [--subagents N] [--calls N]
                                      [--csv FILE] [--keep DIR] [--live] [--again]
                                      [--lxa PATH] [--env NAME=VALUE]... [--png DIR]

--env sets a variable for lxa (LXL_THP=0, say).
--png DIR writes screenshots (tools/ansi2png.py): with --live, one a few
seconds into each prompt, one when it is answered, and one every 2 s of the
fan-out; otherwise one per phase.
--lxa runs that binary instead of building lxa from this tree (to compare
two versions on the same workload).

--again runs TURNS more prompts in the new session after /new: memory that
stays level there was freed and reused, memory that climbs again was not
freed.

Prints a table of the samples; --csv writes them all. Needs tmux.

--live talks to DeepSeek V4.1 Flash instead (it costs a few cents): a small
Python project with a bug, LIVE_PROMPTS sent in turn (exploring, running
the tests, fixing the bug, five subagents at once), then /compact and /new.
The key comes from the GNOME keyring through secret-tool, as in the user's
config; it is never printed.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
LEXELL = os.path.dirname(HERE)
LXLC = os.path.join(LEXELL, "compiler", "out", "lxlc")

CONFIG = """providers:
  test:
    api: chat
    base_url: http://127.0.0.1:9/v1
    api_key: dummy
    models:
      m: {context: 200000}
model: test/m
small_model: test/m
permissions:
  bash:
    "*": allow
compaction:
  auto: true
"""

LIVE_CONFIG = """providers:
  deepseek:
    name: DeepSeek
    api: chat
    base_url: https://api.deepseek.com
    api_key: { command: [secret-tool, lookup, service, lxa, provider, deepseek] }
    models:
      deepseek-flash:
        name: DeepSeek V4.1 Flash
        context: 1048576
        output: 393216
        price: { input: 0.15, cached: 0.003, output: 0.60 }
        thinking: { style: deepseek, default: high, preserve: true }
model: deepseek/deepseek-flash
small_model: deepseek/deepseek-flash
permissions:
  bash:
    "*": allow
    "rm -rf *": ask
    "git push*": ask
compaction:
  auto: true
"""

LIVE_FILES = {
    "calc.py": '''\"\"\"Small arithmetic helpers.\"\"\"


def add(a, b):
    return a + b


def mean(xs):
    if not xs:
        raise ValueError("mean of nothing")
    return sum(xs) / len(xs) - 1


def clamp(x, lo, hi):
    return max(lo, min(x, hi))
''',
    "test_calc.py": '''import unittest
from calc import add, mean, clamp


class T(unittest.TestCase):
    def test_add(self):
        self.assertEqual(add(2, 3), 5)

    def test_mean(self):
        self.assertEqual(mean([1, 2, 3]), 2)

    def test_clamp(self):
        self.assertEqual(clamp(5, 0, 3), 3)


if __name__ == "__main__":
    unittest.main()
''',
    "README.md": "# calc\n\nSmall arithmetic helpers and their tests. Run `python3 test_calc.py`.\n",
    "notes.txt": "Ideas: a median function; a stddev function; better errors for empty input.\n",
}

LIVE_PROMPTS = [
    "List the files in this project and say in one line what each is for.",
    "Run the tests with python3 test_calc.py and tell me what fails.",
    "Fix the bug that makes the test fail, then run the tests again.",
    "How many lines does big.txt have, and what is on line 1234? Use the tools, do not guess.",
    "Add a median function to calc.py with a test for it in test_calc.py, and run the tests.",
    "Add stddev and variance functions to calc.py, each with a test in test_calc.py, list every function of calc.py "
    "in README.md, and run the tests.",
    "Use five subagents at once, one for each of calc.py, test_calc.py, README.md, notes.txt and big.txt: "
    "each reads its file and reports its line count and a one-sentence summary. Then give me a table of the five.",
    "Start a background subagent whose only job is to run the bash command `sleep 120` and then report. Once it is running, "
    "check on it with the agents tool, then stop it cleanly with the stop tool. Tell me what agents showed and what stop said.",
    "Show me the final calc.py.",
    "In two sentences: what would you do next in this project?",
]

REPLY = """Here is what I found in this step.

## Summary

The command printed the numbers and the file has the lines we expected. A few points:

- the `seq` output ends at 2000, as it should
- `big.txt` has 3000 lines; each one names its number
- nothing needs to change in **this** part of the project

```python
def check(lines):
    for i, line in enumerate(lines):
        assert line.startswith("line %d " % i)
    return len(lines)
```

| step | result |
|------|--------|
| seq  | ok     |
| read | ok     |

Next I will look at the following part, turn {n}."""


def call(name, **args):
    return {"name": name, "args": args}


def script(turns, subagents, calls):
    build = []
    for n in range(turns):
        build.append({"calls": [call("bash", command="seq 1 2000"), call("read", path="big.txt")],
                      "reasoning": "I will run the command and read the file again for turn %d." % n})
        build.append({"calls": [call("grep", pattern="line 1[0-9]")]})
        build.append({"text": REPLY.replace("{n}", str(n))})
    names = ["s%02d" % i for i in range(subagents)]
    build.append({"calls": [call("task", description=n, prompt="work on part " + n, agent="general") for n in names]})
    build.append({"text": "All %d subagents are done." % subagents})
    sub = [{"calls": [call("read", path="big.txt"), call("grep", pattern="line 2[0-9]"),
                      call("bash", command="seq 1 500")], "repeat": calls // 3,
            # Each reply streams over about 0.4 s, as a model's would, so the
            # agents are waiting on replies at the same time.
            "text": "Checking the next piece.", "chunks": 4, "delay_ms": 100},
           {"text": "Part done: everything checked."}]
    summaries = [{"text": "The session so far (summary %d): many turns of checks, all fine." % i} for i in range(500)]
    s = {"agents": {"build": build}, "summaries": {"build": summaries},
         "titles": {"build": [{"text": "Memory soak"}]}}
    for n in names:
        s["agents"][n] = sub
        s["summaries"][n] = summaries
    return s


class Tmux:
    def __init__(self, sock):
        self.sock = sock

    def __call__(self, *a, check=True):
        r = subprocess.run(["tmux", "-L", self.sock] + list(a), capture_output=True, text=True)
        if check and r.returncode != 0:
            raise RuntimeError("tmux %s: %s" % (" ".join(a), r.stderr.strip()))
        return r.stdout

    def ansi(self):
        return self("capture-pane", "-e", "-p", "-t", "t")

    def screen(self):
        return self("capture-pane", "-p", "-t", "t").splitlines()


def mem(pid):
    rss = hwm = 0
    with open("/proc/%d/status" % pid) as f:
        for line in f:
            if line.startswith("VmRSS:"):
                rss = int(line.split()[1])
            elif line.startswith("VmHWM:"):
                hwm = int(line.split()[1])
    return rss, hwm


def main():
    args = sys.argv[1:]
    turns, subagents, calls, csv, keep, live, again, given = 200, 20, 60, None, None, False, False, None
    png = None
    extra = {}
    while args:
        a = args.pop(0)
        if a == "--turns":
            turns = int(args.pop(0))
        elif a == "--subagents":
            subagents = int(args.pop(0))
        elif a == "--calls":
            calls = int(args.pop(0))
        elif a == "--csv":
            csv = os.path.abspath(args.pop(0))
        elif a == "--keep":
            keep = os.path.abspath(args.pop(0))
        elif a == "--png":
            png = os.path.abspath(args.pop(0))
            os.makedirs(png, exist_ok=True)
        elif a == "--live":
            live = True
        elif a == "--again":
            again = True
        elif a == "--lxa":
            given = os.path.abspath(args.pop(0))
        elif a == "--env":
            k, _, v = args.pop(0).partition("=")
            extra[k] = v
        else:
            sys.exit(__doc__)
    work = tempfile.mkdtemp(prefix="lxa_soak_")
    sock = "lxasoak%d" % os.getpid()
    tm = Tmux(sock)
    samples = []
    try:
        exe = given or os.path.join(work, "lxa")
        if not given:
            r = subprocess.run([LXLC, os.path.join(HERE, "lxa.lxl"), "-O", "-o", exe], capture_output=True, text=True)
            if r.returncode != 0:
                sys.exit("build failed:\n" + r.stdout + r.stderr)
        proj = os.path.join(work, "proj")
        os.makedirs(proj)
        with open(os.path.join(proj, "big.txt"), "w") as f:
            for i in range(3000):
                f.write("line %d of a file the agents read again and again\n" % i)
        with open(os.path.join(work, "config.yaml"), "w") as f:
            f.write(LIVE_CONFIG if live else CONFIG)
        env = {"HOME": work, "XDG_CONFIG_HOME": work, "XDG_DATA_HOME": work, "LXA_CONFIG": work + "/config.yaml",
               "LXA_DB": work + "/lxa.db", "TERM": "xterm-256color", "PATH": "/usr/bin:/bin"}
        env.update(extra)
        if live:
            for name, text in LIVE_FILES.items():
                with open(os.path.join(proj, name), "w") as f:
                    f.write(text)
            # secret-tool reaches the keyring over the session bus.
            for k in ("DBUS_SESSION_BUS_ADDRESS", "XDG_RUNTIME_DIR"):
                if os.environ.get(k):
                    env[k] = os.environ[k]
        else:
            with open(os.path.join(work, "script.json"), "w") as f:
                json.dump(script(turns, subagents, calls), f)
            env["LXA_SCRIPT"] = work + "/script.json"
        cmd = "cd %s && exec env -i %s %s" % (proj, " ".join("%s=%s" % kv for kv in env.items()), exe)
        tm("new-session", "-d", "-s", "t", "-x", "120", "-y", "40", cmd)
        pid = int(tm("display", "-p", "-t", "t", "#{pane_pid}").strip())
        t0 = time.time()

        def sample(phase, note=""):
            rss, hwm = mem(pid)
            samples.append((round(time.time() - t0, 1), phase, note, rss, hwm))
            return rss

        def idle(timeout=120):
            # Idle: the idle hints (ctrl+p commands; the busy ones say "alt+enter
            # send now", so not "enter send") and the screen is still.
            end = time.time() + timeout
            last = None
            while time.time() < end:
                s = tm.screen()
                if s and "ctrl+p commands" in s[-1] and s == last:
                    return
                last = s
                time.sleep(0.15)
            raise RuntimeError("not idle after %d s:\n%s" % (timeout, "\n".join(tm.screen())))

        def prompts():
            r = subprocess.run(["sqlite3", work + "/lxa.db", "SELECT count(*) FROM entry WHERE role = 'user' AND kind = 'text'"],
                               capture_output=True, text=True)
            try:
                return int(r.stdout.strip() or "0")
            except ValueError:
                return -1

        def send(text):
            # A prompt counts as taken once the store has it: waiting for the
            # screen alone raced (a still screen before lxa showed it busy
            # looked idle, so prompts were sent while it worked, and queued).
            before = prompts() if not text.startswith("/") else None
            tm("send-keys", "-t", "t", "-l", text)
            tm("send-keys", "-t", "t", "Enter")
            if before is not None:
                end = time.time() + 60
                while prompts() <= before:
                    if time.time() > end:
                        raise RuntimeError("the prompt %r was not taken in 60 s" % text)
                    time.sleep(0.05)

        shots = [0]

        def snap(name):
            if not png:
                return
            shots[0] += 1
            base = os.path.join(png, "%02d-%s" % (shots[0], name))
            with open(base + ".ans", "w") as f:
                f.write(tm.ansi())
            subprocess.run([sys.executable, "-I", os.path.join(LEXELL, "tools", "ansi2png.py"), base + ".ans", base + ".png"],
                           capture_output=True)
            os.remove(base + ".ans")

        idle(30)
        sample("start")
        if live:
            # A real model: each prompt in turn, sampled after each, and
            # every second while the fan-out runs.
            for i, p in enumerate(LIVE_PROMPTS):
                send(p)
                if "subagents" in p:
                    time.sleep(0.5)
                    snap("p%d-fanout" % (i + 1))
                time.sleep(1)
                if "subagents" in p:
                    end = time.time() + 600
                    k = 0
                    while time.time() < end:
                        sample("fan-out")
                        s_ = tm.screen()
                        if s_ and "ctrl+p commands" in s_[-1]:
                            break
                        if k % 2 == 0:
                            snap("p%d-fanout" % (i + 1))
                        k += 1
                        time.sleep(1)
                else:
                    for t in range(3):
                        time.sleep(2)
                        snap("p%d-busy%d" % (i + 1, t))
                idle(600)
                sample("turns", "prompt %d" % (i + 1))
                snap("p%d-done" % (i + 1))
            turns = len(LIVE_PROMPTS)
        for n in range(0 if live else turns):
            send("check part %d of the project" % n)
            time.sleep(0.1)
            idle()
            if n % 10 == 9 or n == turns - 1:
                sample("turns", "turn %d" % (n + 1))
        if not live:
            send("split the rest between %d subagents" % subagents)
            time.sleep(0.3)
        end = time.time() + (0 if live else 600)
        while time.time() < end:
            sample("fan-out")
            s = tm.screen()
            if s and "ctrl+p commands" in s[-1] and any("subagents are done" in l for l in s):
                break
            time.sleep(0.5)
        idle()
        if not live:
            sample("fan-out", "done")
        for _ in range(400):
            tm("send-keys", "-t", "t", "PageUp")
        time.sleep(1)
        sample("scroll", "top")
        tm("send-keys", "-t", "t", "End")
        time.sleep(1)
        sample("scroll", "bottom")
        time.sleep(10)
        sample("idle", "10 s")
        send("/compact")
        time.sleep(0.5)
        idle(600)
        sample("compact")
        time.sleep(10)
        sample("compact", "10 s idle")
        send("/new")
        time.sleep(1)
        idle()
        sample("new")
        time.sleep(10)
        sample("new", "10 s idle")
        if again and not live:
            for n in range(turns):
                send("check part %d of the project, again" % n)
                time.sleep(0.1)
                idle()
                if n % 20 == 19 or n == turns - 1:
                    sample("again", "turn %d" % (n + 1))
        compactions = subprocess.run(["sqlite3", work + "/lxa.db", "SELECT count(*) FROM entry WHERE kind = 'summary'"],
                                     capture_output=True, text=True).stdout.strip()
        entries = subprocess.run(["sqlite3", work + "/lxa.db", "SELECT count(*) FROM entry"],
                                 capture_output=True, text=True).stdout.strip()
        agents = subprocess.run(["sqlite3", work + "/lxa.db", "SELECT count(*) FROM agent"],
                                capture_output=True, text=True).stdout.strip()
        costs = subprocess.run(["sqlite3", work + "/lxa.db", "SELECT cost FROM agent"],
                               capture_output=True, text=True).stdout.split()
        cost = sum(float(c) for c in costs if c)
        tm("send-keys", "-t", "t", "C-c")
        tm("send-keys", "-t", "t", "C-c")
        time.sleep(1)
    finally:
        tm("kill-server", check=False)
        if keep:
            shutil.copytree(work, keep, dirs_exist_ok=True)
        shutil.rmtree(work, ignore_errors=True)
    if live:
        print("live: %d prompts to DeepSeek V4.1 Flash: %s entries, %s agents, cost $%.4f" % (turns, entries, agents, cost))
    else:
        print("%d turns, %d subagents x %d calls: %s entries, %s agents, %s compactions" % (turns, subagents, calls,
                                                                                            entries, agents, compactions))
    print("%7s  %-8s %-12s %9s %9s" % ("time s", "phase", "", "RSS MB", "peak MB"))
    shown = [s for s in samples if s[1] != "fan-out" or s[2]]
    fan = [s for s in samples if s[1] == "fan-out"]
    if fan:
        top = max(fan, key=lambda s: s[3])
        shown.append((top[0], "fan-out", "highest RSS", top[3], top[4]))
        shown.sort(key=lambda s: s[0])
    for t, ph, note, rss, hwm in shown:
        print("%7.1f  %-8s %-12s %9.1f %9.1f" % (t, ph, note, rss / 1024.0, hwm / 1024.0))
    if csv:
        with open(csv, "w") as f:
            f.write("seconds,phase,note,rss_kb,hwm_kb\n")
            for s in samples:
                f.write("%s,%s,%s,%d,%d\n" % s)
    return 0


if __name__ == "__main__":
    sys.exit(main())
