#!/usr/bin/env python3
r"""Gate test for lxa's full-screen session (cmd/lxa_ui.lxl): the real lxa in
a private tmux server, driven by tools/tuidrive.py scripts (design/lxa.md
7.10, layer 2), with the scripted provider (LXA_SCRIPT) in place of a model.

    python3 -I lexell/cmd/lxa_ui_gate.py [-k NAME] [--png DIR] [--keep DIR]

Builds lxa with -O and runs each case in a scratch directory of its own (a
project, a config, a script and a database): a first prompt that streams
reasoning, text and a command, the summary and the detailed view; a prompt
queued while busy, Esc Esc, Enter to carry on, a permission request
denied, a resize, quitting with the resume line and the terminal's modes
reset; lxa -c showing the same session again. Every case compares the
frame lxa says it drew (LXA_FRAME_DUMP) with what tmux shows.

--png DIR also writes PNG screenshots (tools/ansi2png.py) of the snaps;
--keep DIR keeps every case's directory.
"""
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
LEXELL = os.path.dirname(HERE)
LXLC = os.path.join(LEXELL, "compiler", "out", "lxlc")
DRIVE = os.path.join(LEXELL, "tools", "tuidrive.py")
PNG = os.path.join(LEXELL, "tools", "ansi2png.py")

CONFIG = """providers:
  test:
    api: chat
    base_url: http://127.0.0.1:9/v1
    api_key: dummy
    models:
      m: {context: 200000}
      m2:
        name: Model Two
        context: 64000
        thinking: {style: effort}
        variants:
          low: {reasoning_effort: low, temperature: 0.5}
          fast: {reasoning_effort: none, temperature: 0.7}
model: test/m
agents:
  plan:
    mode: primary
    description: plans without changing anything
permissions:
  bash:
    "*": allow
    "git push*": ask
"""

START = """
size 100 30
env HOME $DIR
env XDG_CONFIG_HOME $DIR
env XDG_DATA_HOME $DIR
env LXA_CONFIG $DIR/config.yaml
env LXA_DB $DIR/lxa.db
env LXA_SCRIPT $DIR/script.json
env LXA_FRAME_DUMP $OUT/frame.txt
env LXL_CHECK 1
"""

CASES = {}

# T-UI-10..13: a first prompt makes the session; reasoning, text and a
# command stream; the summary and the detailed view; Ctrl+C twice quits.
CASES["first-prompt"] = ({"agents": {"build": [
    {"reasoning": "The user wants the files listed. I will run ls.", "text": "I'll list the files.",
     "calls": [{"name": "bash", "args": {"command": "echo hello; echo world"}}], "chunks": 6, "delay_ms": 150},
    {"text": "Done. The command printed **hello** and **world**.\n\n- one\n- two", "chunks": 8, "delay_ms": 120}]},
    "titles": {"build": [{"text": "**Title:** \"List the project files\""}, {"text": "Files listed with ls"}]}},
    [START + """
run $DIR/run.sh
wait-idle
expect-text Type a prompt and press Enter.
snap welcome
type list the files please
key enter
# Busy: the keys on the bottom line, the activity after the output.
expect-text esc esc interrupt  enter queue
snap busy
expect-text The command printed hello and world.
wait-idle 8000
snap done
# The summary view folds the work into one line (design 7.7).
expect-text ✓ ran 1 command
expect-no-text I'll list the files.
expect-no-text queued 1
# T-UI-21: once the first turn ends, the session is named by a model (cleaned of quotes and Markdown).
expect-line 0 List the project files
expect-frame-dump $OUT/frame.txt
# /title names it again from the conversation; /rename sets it by hand.
type /title
key enter
expect-line 0 Files listed with ls
type /rename my listing
key enter
expect-line 0 my listing
key ctrl+o
wait-idle
expect-text The user wants the files listed.
expect-text ✓ bash: echo hello; echo world
expect-text world
snap detailed
expect-frame-dump $OUT/frame.txt
key ctrl+c
key ctrl+c
expect-exit 0
expect-text resume with lxa -c (session 1)
expect-modes-reset
"""])

# T-UI-14..20: queue while busy, Esc Esc, Enter carries on (the held
# prompt goes in), a permission request denied with n, a resize, quit; then
# lxa -c shows the same session.
CASES["queue-interrupt-ask"] = ({"agents": {"build": [
    {"text": "Working on the first prompt. This reply streams slowly so that the test can queue a prompt "
             "and then interrupt it.", "chunks": 24, "delay_ms": 150},
    {"text": "I will push now.", "calls": [{"name": "bash", "args": {"command": "git push origin main"}}]},
    {"text": "The push was refused, so I stopped there."}]}, "titles": {"build": [{"text": "Queue and push"}]}},
    [START + """
run $DIR/run.sh
wait-idle
type first prompt
key enter
expect-text Working on
type second prompt
key enter
expect-text queued 1 · second prompt
snap queued
key esc
expect-text esc again to interrupt
key esc
expect-text ⊘ interrupted
wait-idle
snap interrupted
expect-text queued 1 · second prompt
# The interrupted reply is not counted by the script, so it comes again.
key enter
expect-no-text queued 1
wait-idle 8000
expect-text then interrupt it.
type push it
key enter
expect-text asks to run bash
expect-text git push origin main
expect-text Waiting for your answer
snap ask
type n
expect-text The push was refused
wait-idle
expect-text ✗ ran 1 command, 1 failed
snap answered
resize 70 22
wait-idle
snap resized
expect-frame-dump $OUT/frame.txt
key ctrl+c
key ctrl+c
expect-exit 0
expect-text resume with lxa -c (session 1)
expect-modes-reset
""", START + """
run $DIR/run.sh -c
wait-idle
expect-text The push was refused
expect-text ⊘ interrupted
snap continued
expect-frame-dump $OUT/frame.txt
key ctrl+d
key ctrl+d
expect-exit 0
expect-modes-reset
"""])


# T-UI-22..25, T-RES-13, T-RES-60 (R4): /new while the agent works pauses the
# session (the toast says what will resume); the new session works; /resume
# lists both, newest first; the first session opens and its agent carries on.
CASES["switch-sessions"] = ({"agents": {"build": [
    {"text": "A long answer that streams for a while, so that the session can be left while it works.",
     "chunks": 20, "delay_ms": 150},
    {"text": "Second answer."}]}, "titles": {"build": [{"text": "Session two"}, {"text": "Session one"}]}},
    [START + """
run $DIR/run.sh
wait-idle
type first session task
key enter
expect-text A long answer
type /new
key enter
# The toast wraps at 46 columns.
expect-text paused session 1: 1 agent will resume when
snap toast
expect-text Type a prompt and press Enter.
snap new
type second session task
key enter
expect-text so that the session can be left while it works.
wait-idle 8000
# Session 2 finished its first turn first, so the first title is its.
expect-line 0 Session two
type /resume
key enter
expect-text Sessions
snap picker
key down
key enter
expect-text left session 2
expect-text first session task
expect-text so that the session can be left while it works.
wait-idle 8000
expect-line 0 Session one
snap resumed
expect-frame-dump $OUT/frame.txt
key ctrl+c
key ctrl+c
expect-exit 0
expect-modes-reset
"""])


# T-UI-26..30: / completion (filter, Tab completes, Enter runs), the model
# picker, the thinking picker, Tab cycles the main agent and a new session
# starts with the one chosen.
CASES["pickers"] = ({"agents": {"plan": [{"text": "Planning only."}], "build": [{"text": "Building."}]},
                     "titles": {"plan": [{"text": "Plan the work"}]}}, [START + """
run $DIR/run.sh
wait-idle
type /mo
expect-text /model [REF]
expect-text choose the model
expect-no-text /quit
snap completion
key tab
expect-no-text choose the model
key enter
expect-text Models
expect-text Model Two
snap models
key down
key enter
expect-text build · m2
type /thi
key enter
expect-text Thinking
snap thinking
key esc
expect-no-text xhigh
type /thinking low
key enter
expect-text build · m2 · low
key ctrl+t
expect-text build · m2:low
key ctrl+t
expect-text build · m2:fast
key ctrl+t
expect-text build · m2 · low
type /variant fast
key enter
expect-text build · m2:fast
key ctrl+t
expect-text build · m2 · low
key tab
expect-text plan · m2 · low
type plan the work
key enter
expect-text Planning only.
wait-idle 8000
expect-line 0 Plan the work
expect-text plan · m2 · low
key tab
expect-text build · m2 · low
type /model Two
expect-text test/m2  (Model Two)
key esc
expect-no-text test/m2  (Model Two)
key ctrl+u
type /model m
expect-text test/m
key enter
expect-text build · m · low
# /help lists the commands; Enter on one that takes words puts it in the prompt.
type /he
key enter
expect-text /resume [ID]
expect-text add a provider
snap help
key esc
expect-no-text add a provider
key ctrl+c
key ctrl+c
expect-exit 0
expect-modes-reset
"""])


# T-UI-52: @ file name autocomplete (fuzzy filter, Tab drills into a directory,
# Enter completes the file and keeps typing/sending working).
CASES["at-complete"] = ({"agents": {"build": [{"text": "Read src/sub/app.lxl."}]}}, [START + """
run $DIR/run.sh
wait-idle
shell mkdir -p $DIR/proj/src/sub && echo x > $DIR/proj/src/sub/app.lxl && echo '*.tmp' > $DIR/proj/.gitignore && echo x > $DIR/proj/junk.tmp
type explain @src
expect-text src/
expect-no-text junk.tmp
snap at-dir
key tab
expect-text src/sub/
key down
key enter
expect-text explain @src/sub/app.lxl
key enter
expect-text Read src/sub/app.lxl.
wait-idle 8000
key ctrl+c
key ctrl+c
expect-exit 0
expect-modes-reset
"""])


# T-UI-31..34 (design 3.4): a config edit is applied at once (the model
# picker lists the new model); a bad edit keeps the last good config and
# says why; AGENTS.md changing is told to the agent with the next prompt.
CASES["reload"] = ({"agents": {"build": [{"text": "First."}, {"text": "Second, having read the note."}]},
                    "titles": {"build": [{"text": "Reload"}]}}, [START + """
run $DIR/run.sh
wait-idle
type hello
key enter
expect-text First.
wait-idle 8000
shell sed -i 's/      m: {context: 200000}/      m: {context: 200000}\\n      m3: {name: Model Three, context: 32000}/' $DIR/config.yaml
expect-text config reloaded
type /model
key enter
expect-text Model Three
snap picker
key esc
expect-no-text Model Three
shell printf 'model: [unclosed\\n' >> $DIR/config.yaml
expect-text config not reloaded: config.yaml: yaml:
snap bad
shell printf 'Always answer in English.\\n' > $DIR/proj/AGENTS.md
expect-text AGENTS.md changed: the agent is told
type go on
key enter
expect-text Second, having read the note.
wait-idle 8000
key ctrl+o
expect-text Always answer in English.
snap note
key ctrl+c
key ctrl+c
expect-exit 0
expect-modes-reset
"""])


# Background commands (design 8): Ctrl+B on a running command moves it to
# the background; the tasks area lists the job, Enter shows its output; when
# it ends the agent hears and answers.
CASES["background-jobs"] = ({"agents": {"build": [
    {"text": "Running the build.", "calls": [{"name": "bash", "args": {"command": "echo building; sleep 4; echo built"}}]},
    {"text": "The build runs on in the background."},
    {"text": "The build finished: built."}]}, "titles": {"build": [{"text": "Build in the background"}]}},
    [START + """
run $DIR/run.sh
wait-idle
type build it
key enter
expect-text ctrl+b background
snap foreground
key ctrl+b
expect-text The build runs on in the background.
expect-text job 1
expect-text echo building
snap background
key down
key enter
expect-text job 1 (running)
expect-text building
snap log
key esc
expect-no-text job 1 (running)
sleep 3000
expect-text The build finished: built.
expect-text exit 0
wait-idle
snap ended
key ctrl+c
key ctrl+c
expect-exit 0
"""])


# /undo, /redo and /timeline (design 10): a prompt is interrupted with Esc
# Esc, /undo takes it back into the editor, /redo puts it back, and the
# timeline goes back to the first prompt.
CASES["undo-timeline"] = ({"agents": {"build": [
    {"text": "The first answer."},
    {"text": "A long reply to a rubbish prompt, streaming slowly so that the test can interrupt it.",
     "chunks": 30, "delay_ms": 150}]}, "titles": {"build": [{"text": "Undo and timeline"}]}},
    [START + """
run $DIR/run.sh
wait-idle
type first prompt
key enter
expect-text The first answer.
wait-idle
type rubbish prompt
key enter
expect-text A long reply
key esc
key esc
expect-text ⊘ interrupted
wait-idle
type /undo
key enter
expect-text rubbish prompt
expect-no-text A long reply
expect-text Files are unchanged
snap undone
key ctrl+u
type /redo
key enter
expect-text A long reply
expect-text Put back.
snap redone
type /timeline
key enter
expect-text Timeline
expect-text rubbish prompt
expect-text first prompt
expect-no-text /redo
snap timeline
key down
key enter
expect-no-text The first answer.
expect-text first prompt
snap timeline-back
key ctrl+u
type second try
key enter
# The interrupted request was not counted, so the slow reply comes again, in full.
expect-text second try
sleep 5000
expect-text so that the test can interrupt it.
expect-no-text first prompt
wait-idle
snap second
key ctrl+c
key ctrl+c
key ctrl+c
expect-exit 0
"""])

CASES["database-query"] = ({"agents": {"build": [
    {"reasoning": "I will open the sales database, check the top orders by total, and close it.",
     "calls": [
         {"name": "db_open", "args": {"connection": "sales"}},
         {"name": "db_query", "args": {"connection": "sales",
             "sql": "SELECT id, customer, region, total FROM orders ORDER BY total DESC",
             "timeout_ms": 5000, "limit": 10}},
         {"name": "db_close", "args": {"connection": "sales"}}
     ]},
    {"text": "Acme Corp leads at **1420.50** in `eu-west`, followed by Northwind at **890.00**."}]},
    "titles": {"build": [{"text": "Top orders in sales"}]}},
    [START + """
run $DIR/run.sh
wait-idle
type show the top orders in sales
key enter
expect-text Acme Corp leads at 1420.50
wait-idle 8000
expect-text ✓ ran 1 query
snap summary
click-text [grid]
expect-text row 1/4
key right
key down
expect-text row 2/4 · col 2/4 (customer)
expect-text customer: Northwind
snap grid
key alt+g
expect-no-text × close
key ctrl+o
wait-idle
expect-text │ customer
expect-text ─┼─
expect-text Acme Corp
snap detailed
click-text Acme Corp
expect-text row 1/4 · col 1/4
type +
type -
key shift+right
key shift+left
type a
type /
type west
expect-text 1/2 matches
key enter
expect-text row 1/4 · col 3/4 (region)
type n
expect-text row 3/4 · col 3/4 (region)
type s
expect-text region ▲
type f
type east
expect-text filtered 1/4
key enter
type F
expect-text Initech
type S
type v
expect-text SQL [sales]:
expect-text SELECT id, customer
type Y
type v
expect-no-text Y: copy sql
type e
type _
key tab
key esc
type ?
key esc
click-text Initech
expect-text row 3/4 · col 2/4 (customer)
click-text × close
expect-text │ customer
key alt+g
expect-text GRID
key esc
expect-text │ customer
type \\\\dt
key enter
expect-text List of tables
expect-text orders
key esc
expect-no-text List of tables
type /d orders
key enter
expect-text Table "orders"
expect-text customer
key esc
expect-no-text Table "orders"
key ctrl+c
key ctrl+c
expect-exit 0
"""])


def build(work):
    exe = os.path.join(work, "lxa")
    r = subprocess.run([LXLC, os.path.join(HERE, "lxa.lxl"), "-O", "-o", exe], capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit("lxa_ui_gate: build failed:\n" + r.stdout + r.stderr)
    return exe


def case(work, exe, name, script, drives, png):
    d = os.path.join(work, name)
    os.makedirs(os.path.join(d, "proj"))
    with open(os.path.join(d, "config.yaml"), "w") as f:
        cfg = CONFIG
        if name == "database-query":
            cfg += (
                "databases:\n"
                "  sales:\n"
                "    type: sqlite\n"
                "    description: Regional customer orders\n"
                "    path: sales.db\n"
            )
            con = sqlite3.connect(os.path.join(d, "proj", "sales.db"))
            con.execute("CREATE TABLE orders(id INTEGER PRIMARY KEY, customer TEXT, region TEXT, total REAL)")
            con.executemany(
                "INSERT INTO orders VALUES (?, ?, ?, ?)",
                [
                    (104, "Acme Corp", "eu-west", 1420.50),
                    (101, "Northwind", "us-east", 890.00),
                    (103, "Initech", "us-west", 415.25),
                    (102, "Globex", "ap-south", None),
                ],
            )
            con.commit()
            con.close()
        f.write(cfg)
    with open(os.path.join(d, "script.json"), "w") as f:
        json.dump(script, f)
    with open(os.path.join(d, "proj", "README.md"), "w") as f:
        f.write("notes\n")
    run = os.path.join(d, "run.sh")
    with open(run, "w") as f:
        f.write('#!/bin/sh\ncd "%s/proj" && exec "%s" "$@"\n' % (d, exe))
    os.chmod(run, 0o755)
    ok = True
    for i, text in enumerate(drives):
        sp = os.path.join(d, "drive%d.txt" % i)
        with open(sp, "w") as f:
            f.write(text)
        out = os.path.join(d, "out%d" % i)
        os.makedirs(out, exist_ok=True)       # lxa writes its frame dump there before the first snap
        r = subprocess.run([sys.executable, "-I", DRIVE, sp, "--out", out, "--var", "DIR=" + d],
                           capture_output=True, text=True)
        fails = [l for l in r.stdout.splitlines() if l.startswith("FAIL")]
        if r.returncode != 0:
            ok = False
            print("%s/%d: FAILED" % (name, i))
            for l in fails or r.stdout.splitlines()[-8:] + r.stderr.splitlines()[-8:]:
                print("    " + l)
        if png:
            for fn in sorted(os.listdir(out)) if os.path.isdir(out) else []:
                if fn.endswith(".ans") and fn != "frame.ans":
                    dst = os.path.join(png, "%s-%d-%s.png" % (name, i, fn[:-4]))
                    subprocess.run([sys.executable, "-I", PNG, os.path.join(out, fn), dst], capture_output=True)
    return ok


def main():
    args = sys.argv[1:]
    only, png, keep = None, None, None
    while args:
        a = args.pop(0)
        if a == "-k":
            only = args.pop(0)
        elif a == "--png":
            png = os.path.abspath(args.pop(0))
            os.makedirs(png, exist_ok=True)
        elif a == "--keep":
            keep = os.path.abspath(args.pop(0))
        else:
            sys.exit(__doc__)
    work = tempfile.mkdtemp(prefix="lxa_ui_gate_")
    try:
        exe = build(work)
        failed = 0
        names = [n for n in CASES if only is None or only in n]
        for n in names:
            script, drives = CASES[n]
            good = case(work, exe, n, script, drives, png)
            print("%-22s %s" % (n, "ok" if good else "FAILED"))
            failed += 0 if good else 1
        print("%d cases, %d failed" % (len(names), failed))
        if keep:
            shutil.copytree(work, keep, dirs_exist_ok=True)
        return 1 if failed else 0
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
