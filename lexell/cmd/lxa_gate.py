#!/usr/bin/env python3
"""lxa_gate: kill-and-resume tests of `lxa run` (design/lxa.md section 5).

Each case runs lxa with the scripted provider (LXA_SCRIPT) in a scratch
directory, stops it at a fixed point (SIGKILL, or SIGINT/SIGTERM for the
clean path), resumes it with `lxa run -c`, and checks the transcripts in the
database against the resume table: no reply twice, every tool call answered
exactly once, side effects settled, orphaned commands killed, queued prompts
delivered once, compactions redone, and the database intact.

The memory case runs a long session with three subagents on an -O build
and checks the peak (VmHWM): a warning over 50 MB, a failure over 100 MB.
Every other run uses a debug build with LXL_CHECK=1, so a leak fails it.

    python3 -I lexell/cmd/lxa_gate.py [-k NAME] [--keep] [--kills N]

Run it under the shared lock: flock -s ~/tpch/.bench.lock python3 -I ...
"""
import json
import os
import random
import signal
import sqlite3
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
LEXELL = os.path.dirname(HERE)
LXLC = os.path.join(LEXELL, "compiler", "out", "lxlc")

STOPPED_RUNNING = "lxa stopped while this ran; it may have partly run"

CONFIG = """providers:
  test:
    api: chat
    base_url: http://127.0.0.1:9/v1
    api_key: dummy
    models:
      m: {context: 200000}
      small: {context: 40000}
model: test/m
"""

SUMMARY = ("## Objective\nKeep the word.\n## Requirements\nnone\n## Decisions\nnone\n## Work State\n"
           "nothing committed\n## Next Move\ncontinue\n## Relevant Files\nnone\n## Important Context\n"
           "the word was PINEAPPLE-7\n")


class Fail(Exception):
    pass


def check(cond, msg):
    if not cond:
        raise Fail(msg)


class Case:
    """A scratch directory with a project, a config, a script and a database."""

    def __init__(self, work, name, script, config=CONFIG, lxa=None):
        self.dir = os.path.join(work, name)
        self.proj = os.path.join(self.dir, "proj")
        os.makedirs(self.proj, exist_ok=True)
        self.db = os.path.join(self.dir, "lxa.db")
        self.script = os.path.join(self.dir, "script.json")
        self.log = os.path.join(self.dir, "requests.log")
        with open(os.path.join(self.dir, "config.yaml"), "w") as f:
            f.write(config)
        with open(self.script, "w") as f:
            json.dump(script, f)
        self.lxa = lxa
        self.n = 0

    def env(self, extra=None):
        e = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": self.dir, "XDG_CONFIG_HOME": self.dir,
             "XDG_DATA_HOME": self.dir, "LXA_CONFIG": os.path.join(self.dir, "config.yaml"), "LXA_DB": self.db,
             "LXA_SCRIPT": self.script, "LXA_SCRIPT_LOG": self.log, "LXL_CHECK": "1"}
        e.update(extra or {})
        return e

    def start(self, args, extra=None, lxa=None, cwd=None):
        self.n += 1
        out = open(os.path.join(self.dir, "out%d.txt" % self.n), "w")
        err = open(os.path.join(self.dir, "err%d.txt" % self.n), "w")
        p = subprocess.Popen([lxa or self.lxa] + args, cwd=cwd or self.proj, env=self.env(extra), stdout=out, stderr=err,
                             stdin=subprocess.DEVNULL)
        p.outPath, p.errPath = out.name, err.name
        out.close()
        err.close()
        return p

    def finish(self, p, timeout=60):
        try:
            code = p.wait(timeout)
        except subprocess.TimeoutExpired:
            p.kill()
            p.wait()
            raise Fail("lxa did not finish in %d s" % timeout)
        return code, open(p.outPath).read(), open(p.errPath).read()

    def run(self, args, extra=None, timeout=60, lxa=None, cwd=None):
        return self.finish(self.start(args, extra, lxa, cwd), timeout)

    def q(self, sql, args=()):
        for _ in range(50):
            try:
                c = sqlite3.connect("file:%s?mode=ro" % self.db, uri=True, timeout=5)
                try:
                    return c.execute(sql, args).fetchall()
                finally:
                    c.close()
            except sqlite3.OperationalError:
                time.sleep(0.05)
        raise Fail("cannot read the database")

    def write(self, sql, args=()):
        c = sqlite3.connect(self.db, timeout=10)
        try:
            c.execute(sql, args)
            c.commit()
        finally:
            c.close()

    def wait_for(self, what, cond, p=None, timeout=30):
        end = time.time() + timeout
        while time.time() < end:
            if p is not None and p.poll() is not None:
                raise Fail("lxa ended (exit %s) before %s: %s" % (p.returncode, what, open(p.errPath).read()[-400:]))
            try:
                if cond():
                    return
            except (sqlite3.OperationalError, FileNotFoundError):
                pass
            time.sleep(0.05)
        raise Fail("timed out waiting for " + what)

    def agent(self, label):
        r = self.q("SELECT id, state FROM agent WHERE label = ?", (label,))
        return r[0] if r else (0, "")

    def entries(self, label):
        a = self.agent(label)[0]
        return self.q("SELECT seq, role, kind, status, data FROM entry WHERE agent_id = ? ORDER BY seq", (a,))

    def texts(self, label, kind, role="assistant"):
        out = []
        for seq, r, k, status, data in self.entries(label):
            if k == kind and (role is None or r == role or kind == "tool_result"):
                d = json.loads(data)
                out.append(d.get("text") or d.get("output") or "")
        return out

    def check_store(self):
        """What holds after every case: an intact database, every call answered once."""
        check(self.q("PRAGMA integrity_check")[0][0] == "ok", "integrity_check failed")
        for (aid, label, state) in self.q("SELECT id, label, state FROM agent"):
            calls = {}
            results = {}
            for seq, role, kind, status, data in self.q(
                    "SELECT seq, role, kind, status, data FROM entry WHERE agent_id = ? ORDER BY seq", (aid,)):
                d = json.loads(data)
                if kind == "tool_call":
                    check(d["id"] not in calls, "%s: call %s twice" % (label, d["id"]))
                    calls[d["id"]] = status
                if kind == "tool_result":
                    results[d["id"]] = results.get(d["id"], 0) + 1
            for cid, st in calls.items():
                if state in ("idle", "done"):
                    check(st not in ("pending", "running"), "%s: call %s still %s" % (label, cid, st))
                    check(results.get(cid, 0) == 1, "%s: call %s has %d results" % (label, cid, results.get(cid, 0)))
                else:
                    check(results.get(cid, 0) <= 1, "%s: call %s has %d results" % (label, cid, results.get(cid, 0)))
            for cid, n in results.items():
                check(cid in calls, "%s: a result for an unknown call %s" % (label, cid))


def alive(pgid):
    try:
        os.killpg(pgid, 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True


def slow(text, chunks=40, delay=100):
    return {"text": text, "chunks": chunks, "delay_ms": delay}


def call(name, **args):
    return {"name": name, "args": args}


# ---- the cases


def case_mid_stream(c):
    """T-RES-15, T-RES-19: SIGKILL while a reply streams; the draft is kept, the
    reply is not in the transcript, and the resume sends the request again and gets it once."""
    full = "word " * 200
    c.__init__(os.path.dirname(c.dir), os.path.basename(c.dir), {"agents": {"build": [slow(full)]}}, lxa=c.lxa)
    p = c.start(["run", "tell me"])
    c.wait_for("a draft", lambda: c.q("SELECT draft FROM agent WHERE label = 'build'")[0][0] != "", p)
    p.send_signal(signal.SIGKILL)
    p.wait()
    check(c.agent("build")[1] == "running", "the agent is not running after the kill")
    check(c.texts("build", "text") == [], "a partial reply was committed")
    code, out, err = c.run(["run", "-c"])
    check(code == 0, "resume exit %d: %s" % (code, err))
    check(c.texts("build", "text") == [full], "the reply is not there exactly once")
    check(c.agent("build")[1] == "idle", "not idle at the end")
    c.check_store()


def case_clean_stream(c):
    """T-RES-16: SIGINT, SIGTERM and SIGHUP (terminal closed) mid-stream go through the
    clean shutdown: the summary says what resumes, nothing half-done is committed, -c
    finishes it."""
    full = "word " * 200
    c.__init__(os.path.dirname(c.dir), os.path.basename(c.dir), {"agents": {"build": [slow(full)]}}, lxa=c.lxa)
    for sig, want in ((signal.SIGINT, 130), (signal.SIGTERM, 143), (signal.SIGHUP, 129)):
        if sig == signal.SIGINT:
            p = c.start(["run", "tell me"])
        else:
            p = c.start(["run", "-c"])
        c.wait_for("a draft", lambda: c.q("SELECT draft FROM agent WHERE label = 'build'")[0][0] != "", p)
        time.sleep(0.2)
        p.send_signal(sig)
        code, out, err = c.finish(p)
        check(code == want, "exit %d after %s, want %d: %s" % (code, sig, want, err[-300:]))
        check("1 agent will resume with lxa -c" in err, "no resume summary: " + err[-300:])
        check(c.texts("build", "text") == [], "a partial reply was committed")
        check(c.q("SELECT owner_pid FROM session")[0][0] == 0, "the session is still claimed")
    code, out, err = c.run(["run", "-c"])
    check(code == 0, "resume exit %d: %s" % (code, err))
    check(c.texts("build", "text") == [full], "the reply is not there exactly once")
    c.check_store()


def case_mid_bash(c):
    """T-RES-26, T-RES-27, T-RES-28, T-RES-29: SIGKILL while a command runs: the command
    outlives lxa in its own group; resume kills the group (its start time matches), answers
    the call with "lxa stopped while this ran", and the agent carries on."""
    script = {"agents": {"build": [{"calls": [call("bash", command="sleep 60; echo late")]}, {"text": "carried on"}]}}
    c.__init__(os.path.dirname(c.dir), os.path.basename(c.dir), script, lxa=c.lxa)
    p = c.start(["run", "--yes", "run it"])
    c.wait_for("the command", lambda: len(c.q("SELECT pgid FROM command")) == 1, p)
    pgid = c.q("SELECT pgid FROM command")[0][0]
    p.send_signal(signal.SIGKILL)
    p.wait()
    check(alive(pgid), "the command did not outlive lxa (the test needs it to)")
    code, out, err = c.run(["run", "-c"])
    check(code == 0, "resume exit %d: %s" % (code, err))
    time.sleep(0.2)
    check(not alive(pgid), "resume did not kill the orphaned command")
    res = c.texts("build", "tool_result")
    check(len(res) == 1 and res[0].startswith(STOPPED_RUNNING), "the call's result: %r" % res)
    check(c.texts("build", "text")[-1] == "carried on", "the agent did not carry on")
    check(c.q("SELECT count(*) FROM command")[0][0] == 0, "the command row is left")
    c.check_store()


def case_clean_bash(c):
    """T-RES-35: SIGTERM while a command runs: SIGTERM then SIGKILL to its group, the call
    marked interrupted at once, the agent left running; -c carries on."""
    script = {"agents": {"build": [{"calls": [call("bash", command="trap '' TERM; sleep 60")]}, {"text": "carried on"}]}}
    c.__init__(os.path.dirname(c.dir), os.path.basename(c.dir), script, lxa=c.lxa)
    p = c.start(["run", "--yes", "run it"])
    c.wait_for("the command", lambda: len(c.q("SELECT pgid FROM command")) == 1, p)
    pgid = c.q("SELECT pgid FROM command")[0][0]
    time.sleep(0.2)
    p.send_signal(signal.SIGTERM)
    code, out, err = c.finish(p)
    check(code == 143, "exit %d, want 143: %s" % (code, err[-300:]))
    check(not alive(pgid), "the command's group is still alive")
    res = c.texts("build", "tool_result")
    check(len(res) == 1 and "lxa stopped this session while this ran" in res[0], "the call's result: %r" % res)
    check(c.agent("build")[1] == "running", "the agent should stay running to resume")
    code, out, err = c.run(["run", "-c"])
    check(code == 0 and c.texts("build", "text")[-1] == "carried on", "the agent did not carry on: " + err)
    c.check_store()


def edit_case(c, tool, after_kill, want):
    if tool == "edit":
        calls = [call("edit", path="f.txt", old="one", new="two")]
    else:
        calls = [call("write", path="f.txt", content="two\n")]
    script = {"agents": {"build": [{"calls": calls}, {"text": "next"}]}}
    c.__init__(os.path.dirname(c.dir), os.path.basename(c.dir), script, lxa=c.lxa)
    with open(os.path.join(c.proj, "f.txt"), "w") as f:
        f.write("one\n")
    p = c.start(["run", "--yes", "change it"], {"LXA_TEST_PAUSE": tool})
    c.wait_for("the pause", lambda: "paused in " + tool in open(p.errPath).read(), p)
    p.send_signal(signal.SIGKILL)
    p.wait()
    if after_kill is not None:
        with open(os.path.join(c.proj, "f.txt"), "w") as f:
            f.write(after_kill)
    code, out, err = c.run(["run", "-c"])
    check(code == 0, "resume exit %d: %s" % (code, err))
    res = c.texts("build", "tool_result")
    check(len(res) == 1 and want in res[0], "the call's result: %r, want %r" % (res, want))
    check(open(os.path.join(c.proj, "f.txt")).read() == (after_kill or "one\n"), "resume changed the file")
    c.check_store()


def case_mid_edit(c):
    """T-RES-22, T-RES-23, T-RES-24, T-RES-25, T-RES-63: SIGKILL inside an edit or a write
    (after its call is marked running): resume settles it by the file's hash (decision R6)
    and never applies it itself."""
    base = os.path.dirname(c.dir)
    name = os.path.basename(c.dir)
    edit_case(Case(base, name + "-a", {}, lxa=c.lxa), "edit", None, "was not applied (interrupted)")
    edit_case(Case(base, name + "-b", {}, lxa=c.lxa), "edit", "two\n", "was applied")
    edit_case(Case(base, name + "-c", {}, lxa=c.lxa), "edit", "three\n", "has changed since")
    edit_case(Case(base, name + "-d", {}, lxa=c.lxa), "write", None, "was not applied (interrupted)")


def case_two_subagents(c):
    """T-SUB-06, T-SUB-07, T-SUB-08: SIGKILL while a parent waits on two subagents; both
    carry on after the resume, their reports complete the parent's calls, and the parent
    goes on."""
    script = {"agents": {
        "build": [{"calls": [call("task", description="look at a", prompt="do a", agent="explore"),
                             call("task", description="look at b", prompt="do b", agent="explore")]},
                  {"text": "both back"}],
        "look-at-a": [{"calls": [call("glob", pattern="*")]}, slow("report A " * 20, 30, 150)],
        "look-at-b": [{"calls": [call("list")]}, slow("report B " * 20, 30, 150)]}}
    c.__init__(os.path.dirname(c.dir), os.path.basename(c.dir), script, lxa=c.lxa)
    p = c.start(["run", "split it"])
    c.wait_for("both subagents streaming", lambda: c.q(
        "SELECT count(*) FROM agent WHERE parent_id != 0 AND draft != ''")[0][0] == 2, p)
    p.send_signal(signal.SIGKILL)
    p.wait()
    check(c.agent("build")[1] == "waiting", "the parent is %s, not waiting" % c.agent("build")[1])
    code, out, err = c.run(["run", "-c"])
    check(code == 0, "resume exit %d: %s" % (code, err))
    res = sorted(c.texts("build", "tool_result"))
    check(res == ["report A " * 20, "report B " * 20], "the parent's results: %r" % res)
    check(c.texts("build", "text")[-1] == "both back", "the parent did not go on")
    check(c.agent("look-at-a")[1] == "done" and c.agent("look-at-b")[1] == "done", "the subagents are not done")
    c.check_store()


def case_mail_queued(c):
    """T-QUEUE-10, T-QUEUE-11, T-QUEUE-12, T-QUEUE-13, T-MAIL-01: prompts queued while lxa
    runs (an end-of-turn one and a next-step one) survive a SIGKILL and are delivered once,
    in their places."""
    script = {"agents": {"build": [
        {"calls": [call("bash", command="sleep 1; echo slept")]},
        slow("first turn done", 20, 100),
        {"text": "second turn"}]}}
    c.__init__(os.path.dirname(c.dir), os.path.basename(c.dir), script, lxa=c.lxa)
    p = c.start(["run", "--yes", "begin"])
    c.wait_for("the command", lambda: len(c.q("SELECT pgid FROM command")) == 1, p)
    main = c.agent("build")[0]
    now = int(time.time())
    c.write("INSERT INTO inbox(to_agent, from_agent, body, created, delivery, position) VALUES (?, 'user', ?, ?, ?, ?)",
            (main, "queued for the end", now, "turn_end", 1))
    c.write("INSERT INTO inbox(to_agent, from_agent, body, created, delivery, position) VALUES (?, 'user', ?, ?, ?, ?)",
            (main, "steer now", now, "next_step", 2))
    c.wait_for("the next step's delivery", lambda: c.q(
        "SELECT count(*) FROM inbox WHERE delivery = 'next_step' AND delivered_entry IS NOT NULL")[0][0] == 1, p)
    c.wait_for("a draft", lambda: c.q("SELECT draft FROM agent WHERE label = 'build'")[0][0] != "", p)
    p.send_signal(signal.SIGKILL)
    p.wait()
    check(c.q("SELECT count(*) FROM inbox WHERE delivered_entry IS NULL")[0][0] == 1, "the end-of-turn prompt is not waiting")
    code, out, err = c.run(["run", "-c"])
    check(code == 0, "resume exit %d: %s" % (code, err))
    texts = c.texts("build", "text", None)
    check(texts == ["begin", "steer now", "first turn done", "queued for the end", "second turn"],
          "the order of the turn: %r" % texts)
    check(c.q("SELECT count(*) FROM inbox WHERE delivered_entry IS NULL")[0][0] == 0, "a prompt was not delivered")
    c.check_store()


def case_compaction(c):
    """T-COMP-43, T-SEARCH-02, T-SEARCH-12: SIGKILL while a summary streams:
    the compact_start entry is there with no summary, resume runs the compaction again,
    one summary opens the next segment, and search still finds text from before it."""
    big = {"text_kb": 120}
    script = {"agents": {"build": [big, {"text": "after compaction"}]},
              "summaries": {"build": [dict(slow(SUMMARY, 30, 100))]}}
    c.__init__(os.path.dirname(c.dir), os.path.basename(c.dir), script, CONFIG.replace("model: test/m", "model: test/small"),
               lxa=c.lxa)
    code, out, err = c.run(["run", "remember PINEAPPLE-7"])
    check(code == 0, "first run exit %d: %s" % (code, err))
    p = c.start(["run", "-c", "and now?"])
    c.wait_for("compact_start", lambda: c.q("SELECT count(*) FROM entry WHERE kind = 'compact_start'")[0][0] >= 1, p)
    time.sleep(0.5)
    p.send_signal(signal.SIGKILL)
    p.wait()
    check(c.q("SELECT count(*) FROM entry WHERE kind = 'summary'")[0][0] == 0, "a summary was committed before the kill")
    code, out, err = c.run(["run", "-c"])
    check(code == 0, "resume exit %d: %s" % (code, err))
    check(c.q("SELECT count(*) FROM entry WHERE kind = 'summary'")[0][0] == 1, "not exactly one summary")
    check(c.q("SELECT segment FROM agent WHERE label = 'build'")[0][0] == 1, "no new segment")
    check(c.texts("build", "text")[-1] == "after compaction", "the agent did not go on after the compaction")
    code, out, err = c.run(["search", "PINEAPPLE"])
    check(code == 0 and "remember [PINEAPPLE]" in out.replace("-7", ""), "search did not find the old prompt: " + out)
    c.check_store()


def case_paused(c):
    """T-RES-39, T-RES-40, T-RES-41, T-RES-42: --paused shows what would resume and sends
    nothing; the pause is not stored, so the next -c runs; a prompt given with --paused
    unpauses and is delivered."""
    full = "word " * 100
    c.__init__(os.path.dirname(c.dir), os.path.basename(c.dir), {"agents": {"build": [slow(full), {"text": "more done"}]}},
               lxa=c.lxa)
    p = c.start(["run", "tell me"])
    c.wait_for("a draft", lambda: c.q("SELECT draft FROM agent WHERE label = 'build'")[0][0] != "", p)
    p.send_signal(signal.SIGKILL)
    p.wait()
    before = len(open(c.log).read().splitlines())
    code, out, err = c.run(["run", "-c", "--paused"])
    check(code == 0 and "paused: build running" in err, "paused banner: %d %r" % (code, err))
    check(len(open(c.log).read().splitlines()) == before, "--paused sent a request")
    code, out, err = c.run(["run", "-c"])
    check(code == 0 and c.texts("build", "text") == [full], "-c after --paused did not finish: " + err)
    code, out, err = c.run(["run", "-c", "--paused", "more"])
    check(code == 0 and c.texts("build", "text") == [full, "more done"], "a prompt with --paused was not run: " + err)
    c.check_store()


def case_one_driver(c):
    """T-STORE-16, T-STORE-18: a second lxa on a session another drives refuses, naming
    the driver; once the first is gone the session can be taken."""
    c.__init__(os.path.dirname(c.dir), os.path.basename(c.dir), {"agents": {"build": [slow("x " * 100, 30, 100)]}}, lxa=c.lxa)
    p = c.start(["run", "tell me"])
    c.wait_for("a draft", lambda: c.q("SELECT draft FROM agent WHERE label = 'build'")[0][0] != "", p)
    code, out, err = c.run(["run", "-c"])
    check(code == 1 and ("driven by pid %d" % p.pid) in err, "second driver: %d %r" % (code, err))
    p.send_signal(signal.SIGKILL)
    p.wait()
    code, out, err = c.run(["run", "-c"])
    check(code == 0, "taking over a dead driver's session: %d %s" % (code, err))
    c.check_store()


def case_repeated_kills(c, kills=10, seed=7):
    """T-RES-37, T-RES-38, T-STORE-10: SIGKILL at random moments of a long session, then
    resume, again and again; the store stays intact and every call is answered once."""
    steps = []
    for i in range(12):
        steps.append({"calls": [call("bash", command="sleep 0.1; echo step %d" % i),
                                call("read", path="f.txt")]})
        steps.append({"text": "thinking about step %d" % i, "chunks": 5, "delay_ms": 40,
                      "calls": [call("write", path="f.txt", content="v%d\n" % i)]})
    steps.append({"text": "all done"})
    c.__init__(os.path.dirname(c.dir), os.path.basename(c.dir), {"agents": {"build": steps}}, lxa=c.lxa)
    with open(os.path.join(c.proj, "f.txt"), "w") as f:
        f.write("v\n")
    rnd = random.Random(seed)
    p = c.start(["run", "--yes", "go"])
    for _ in range(kills):
        time.sleep(rnd.uniform(0.05, 0.6))
        if p.poll() is not None:
            break
        p.send_signal(signal.SIGKILL)
        p.wait()
        check(c.q("PRAGMA integrity_check")[0][0] == "ok", "integrity_check failed after a kill")
        p = c.start(["run", "-c"])
    code, out, err = c.finish(p, 120)
    check(code == 0, "the last run exit %d: %s" % (code, err[-300:]))
    check(c.texts("build", "text")[-1] == "all done", "the session did not finish")
    c.check_store()


def case_memory(c, lxa_opt):
    """T-STORE-20 (short): a long scripted session with three subagents and many entries;
    the peak memory (VmHWM) should stay under 50 MB and must stay under 100 MB."""
    sub = [{"calls": [call("read", path="big.txt"), call("grep", pattern="line 1")], "repeat": 90}, {"text": "sub done"}]
    script = {"agents": {
        "build": [{"calls": [call("task", description=n, prompt="work " + n, agent="general") for n in "abc"]},
                  {"calls": [call("bash", command="seq 1 3000")], "repeat": 40},
                  {"text": "finished"}],
        "a": sub, "b": sub, "c": sub}}
    c.__init__(os.path.dirname(c.dir), os.path.basename(c.dir), script, lxa=c.lxa)
    with open(os.path.join(c.proj, "big.txt"), "w") as f:
        for i in range(3000):
            f.write("line %d of a file the subagents read again and again\n" % i)
    code, out, err = c.run(["run", "--yes", "go"], {"LXA_REPORT_MEM": "1", "LXL_CHECK": "0"}, timeout=300, lxa=lxa_opt)
    check(code == 0, "exit %d: %s" % (code, err[-300:]))
    hwm = 0
    for line in err.splitlines():
        if "VmHWM:" in line:
            hwm = int(line.split()[-2])
    n = c.q("SELECT count(*) FROM entry")[0][0]
    c.note = "VmHWM %.1f MB, %d entries" % (hwm / 1024.0, n)
    check(hwm > 0, "no VmHWM line")
    check(n > 1000, "only %d entries" % n)
    check(hwm < 100 * 1024, "peak memory %d kB is over 100 MB" % hwm)
    if hwm > 50 * 1024:
        c.note += " (over the 50 MB target)"
    c.check_store()


def case_sessions(c):
    """T-RES-01, T-RES-02, T-RES-03, T-RES-06, T-RES-07, T-RES-08, T-RES-09, T-RES-14,
    T-RES-61, T-RES-62, T-STORE-25: -c continues this directory's session with the newest
    entry, not a newer one elsewhere; with none it starts one and says so; -s ID resumes
    a session from any directory, in its own directory; an unknown ID exits 1 and a
    malformed one 2, changing nothing; a gone directory exits 2; a symlinked path is the
    same project; resuming an idle session sends no request."""
    script = {"agents": {"build": [{"text": "one"}, {"text": "two"}, {"text": "three"}, {"text": "four"}, {"text": "five"}]}}
    c.__init__(os.path.dirname(c.dir), os.path.basename(c.dir), script, lxa=c.lxa)
    other = os.path.join(c.dir, "other")
    os.makedirs(other, exist_ok=True)
    link = os.path.join(c.dir, "link")
    os.symlink(c.proj, link)
    def requests():
        return len(open(c.log).read().splitlines()) if os.path.exists(c.log) else 0
    code, out, err = c.run(["run", "-c", "first here"])
    check(code == 0 and "no session here yet; starting a new one" in err, "-c with none: %d %r" % (code, err))
    code, out, err = c.run(["run", "elsewhere"], cwd=other)
    check(code == 0, "run elsewhere: %s" % err)
    check(c.q("SELECT count(*) FROM project")[0][0] == 2, "not two projects")
    n = requests()
    code, out, err = c.run(["run", "-c"])
    check(code == 0 and requests() == n, "resuming an idle session sent a request")
    code, out, err = c.run(["run", "-c", "second here"], cwd=link)
    check(code == 0, "-c through the symlink: %s" % err)
    here = c.q("SELECT s.id FROM session s JOIN project p ON p.id = s.project_id WHERE p.path = ?", (c.proj,))
    check(len(here) == 1, "-c did not continue this directory's session: %r" % (c.q("SELECT id, project_id FROM session"),))
    sid = here[0][0]
    msgs = c.q("SELECT count(*) FROM entry e JOIN agent a ON a.id = e.agent_id WHERE a.session_id = ? AND e.kind = 'text' "
               "AND e.role = 'user'", (sid,))[0][0]
    check(msgs == 2, "this directory's session has %d prompts, want 2" % msgs)
    code, out, err = c.run(["run", "-s", str(sid), "from afar"], cwd=other)
    check(code == 0 and ("session %d (in %s)" % (sid, c.proj)) in err, "-s from another directory: %d %r" % (code, err))
    before = c.q("SELECT count(*) FROM entry")[0][0]
    code, out, err = c.run(["run", "-s", "999", "x"])
    check(code == 1 and "no session 999" in err, "unknown id: %d %r" % (code, err))
    code, out, err = c.run(["run", "-s", "abc", "x"])
    check(code == 2, "malformed id: %d %r" % (code, err))
    check(c.q("SELECT count(*) FROM entry")[0][0] == before, "a refused -s changed the store")
    gone = os.path.join(c.dir, "gone")
    os.makedirs(gone)
    code, out, err = c.run(["run", "in gone"], cwd=gone)
    gsid = c.q("SELECT s.id FROM session s JOIN project p ON p.id = s.project_id WHERE p.path = ?", (gone,))[0][0]
    os.rmdir(gone)
    code, out, err = c.run(["run", "-s", str(gsid)])
    check(code == 2 and "which is gone" in err, "gone directory: %d %r" % (code, err))
    c.check_store()


def case_debug_log(c):
    """--debug-log PATH and LXA_DEBUG_LOG write startup, config, agent, provider, HTTP, and tool traces."""
    import http.server
    import threading

    script = {"agents": {"build": [
        {"calls": [call("write", path="hi.txt", content="hi\n")]},
        {"text": "done"},
    ]}}
    cfg = CONFIG.replace("api_key: dummy", "api_key: sk-secret-never-logged\n    proxy: http://user:secretpass@127.0.0.1:9")
    c2 = Case(os.path.dirname(c.dir), "dbg", script, config=cfg, lxa=c.lxa)
    log1 = os.path.join(c2.dir, "cli.log")
    code, out, err = c2.run(["--debug-log", log1, "run", "--yes", "hello"])
    check(code == 0, "--debug-log run failed: %d %s" % (code, err))
    txt1 = open(log1).read()
    for needle in ("=== debug log opened", "[config] provider id=test", "[agent] provider agent=",
                   "[tool] start ", "[tool] done ", "[lxa] exiting"):
        check(needle in txt1, "missing %r in debug log:\n%s" % (needle, txt1))
    check("sk-secret-never-logged" not in txt1, "API key leaked into debug log")
    check("secretpass" not in txt1, "proxy password leaked into debug log")
    check("http://***@127.0.0.1:9" in txt1, "proxy URL not redacted in debug log")

    log2 = os.path.join(c2.dir, "env.log")
    code, out, err = c2.run(["run", "-c", "again"], extra={"LXA_DEBUG_LOG": log2})
    check(code == 0, "LXA_DEBUG_LOG run failed: %d %s" % (code, err))
    txt2 = open(log2).read()
    check("=== debug log opened" in txt2 and "[lxa] exiting" in txt2, "env debug log missing markers")

    # Exercise real HTTP/OpenAI/provider tracing with a local 401 server (no retries).
    class Fail401(http.server.BaseHTTPRequestHandler):
        def do_POST(self):
            ln = int(self.headers.get("Content-Length", "0"))
            if ln:
                self.rfile.read(ln)
            body = b'{"error":{"message":"bad key","type":"invalid_request_error"}}'
            self.send_response(401)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        def log_message(self, *a):
            pass

    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fail401)
    t = threading.Thread(target=srv.serve_forever, daemon=True)
    t.start()
    try:
        port = srv.server_address[1]
        cfg_http = CONFIG.replace("http://127.0.0.1:9/v1", "http://127.0.0.1:%d/v1" % port)
        cfg_http = cfg_http.replace("api_key: dummy", "api_key: sk-secret-never-logged")
        c3 = Case(os.path.dirname(c.dir), "dbg_http", {}, config=cfg_http, lxa=c.lxa)
        log_http = os.path.join(c3.dir, "http.log")
        code, out, err = c3.run(["--debug-log", log_http, "run", "hi"], extra={"LXA_SCRIPT": ""})
        check(code == 1, "expected 401 fail exit 1, got %d %s" % (code, err))
        txth = open(log_http).read()
        for needle in ("[provider] stream start", "[http] dial tcp ok", "[http] h1 head status=401",
                       "[agent] agent=1 FAILED:"):
            check(needle in txth, "missing %r in http debug log:\n%s" % (needle, txth))
        check("sk-secret-never-logged" not in txth, "API key leaked into http debug log")
    finally:
        srv.shutdown()
        srv.server_close()

    log3 = os.path.join(c2.dir, "eq.log")
    code, out, err = c2.run(["--debug-log=" + log3, "config", "check"])
    check(code == 0, "--debug-log=PATH failed: %d %s" % (code, err))
    check("[config]" in open(log3).read(), "--debug-log=PATH missing [config]")

    code, out, err = c2.run(["--debug-log"])
    check(code == 2 and "--debug-log needs a file path" in err, "missing path not rejected: %d %r" % (code, err))


CASES = [
    ("mid-stream", case_mid_stream),
    ("clean-stream", case_clean_stream),
    ("mid-bash", case_mid_bash),
    ("clean-bash", case_clean_bash),
    ("mid-edit", case_mid_edit),
    ("two-subagents", case_two_subagents),
    ("mail-queued", case_mail_queued),
    ("compaction", case_compaction),
    ("paused", case_paused),
    ("one-driver", case_one_driver),
    ("repeated-kills", case_repeated_kills),
    ("sessions", case_sessions),
    ("debug-log", case_debug_log),
    ("memory", case_memory),
]


def build(work):
    dbg = os.path.join(work, "lxa")
    opt = os.path.join(work, "lxa-O")
    src = os.path.join(HERE, "lxa.lxl")
    for out, extra in ((dbg, []), (opt, ["-O"])):
        r = subprocess.run([LXLC, src, "-o", out] + extra, capture_output=True, text=True)
        if r.returncode != 0:
            sys.exit("lxa_gate: build failed:\n" + r.stdout + r.stderr)
    return dbg, opt


def main():
    args = sys.argv[1:]
    only = None
    keep = "--keep" in args
    kills = 10
    if "-k" in args:
        only = args[args.index("-k") + 1]
    if "--kills" in args:
        kills = int(args[args.index("--kills") + 1])
    work = tempfile.mkdtemp(prefix="lxa-gate-")
    lxa, lxa_opt = build(work)
    rows = []
    failed = 0
    for name, fn in CASES:
        if only and only not in name:
            continue
        c = Case(work, name, {}, lxa=lxa)
        c.note = ""
        t0 = time.time()
        try:
            if name == "memory":
                fn(c, lxa_opt)
            elif name == "repeated-kills":
                fn(c, kills)
            else:
                fn(c)
            status = "ok"
        except Fail as e:
            status = "FAIL"
            c.note = str(e)
            failed += 1
        rows.append((name, status, time.time() - t0, c.note))
        print("%-16s %-5s %5.1f s  %s" % rows[-1], flush=True)
    print("%d cases, %d failed%s" % (len(rows), failed, "" if not keep else "; kept " + work))
    if not keep and failed == 0:
        subprocess.run(["rm", "-rf", work])
    elif failed:
        print("scratch kept in " + work)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
