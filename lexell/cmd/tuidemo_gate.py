#!/usr/bin/env python3
r"""Gate test for cmd/tuidemo.lxl: the real program in a private tmux server,
driven by tools/tuidrive.py scripts (design/lxa.md 7.10, layer 2).

    python3 -I lexell/cmd/tuidemo_gate.py [-k NAME] [--png DIR] [--keep DIR]

Builds tuidemo with -O and runs each script below: typing and editing with
the key table, pastes, Ctrl+C (clear, then twice to exit) with the
terminal's modes reset after, PageUp/PageDown and the jump pills, resizing
(reflow, a resize storm, sizes below the smallest layout), the command
palette and the theme picker's live preview, the busy spinner and pulse
bar with Esc Esc, a terminal without the kitty keyboard protocol, key
latency and peak memory. Every script compares the frame the program says
it drew (LXA_FRAME_DUMP) with what tmux shows. Scenario ids of
design/lxa-tests/tui.scenarios.md are in the scripts' comments.

--png DIR also writes PNG screenshots (tools/ansi2png.py) of the idle,
busy, dialog and resized screens there; --keep DIR keeps every snap.
"""
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
LEXELL = os.path.dirname(HERE)
LXLC = os.path.join(LEXELL, "compiler", "out", "lxlc")
DRIVE = os.path.join(LEXELL, "tools", "tuidrive.py")
PNG = os.path.join(LEXELL, "tools", "ansi2png.py")

START = """
size 100 30
env LXA_FRAME_DUMP $OUT/frame.txt
run $BIN --themes /nonexistent
wait-idle
expect-text Ask anything
"""

SCRIPTS = {}

SCRIPTS["edit"] = START + r"""
snap idle
expect-frame-dump $OUT/frame.txt
# T-EDIT-01, T-EDIT-38, T-EDIT-53: typing, Ctrl+W and undo through a real terminal.
type please run the tests
key ctrl+w
expect-text please run the
key ctrl+z
expect-text please run the tests
# T-EDIT-10, T-EDIT-11, T-EDIT-12: Shift+Enter (kitty), Ctrl+J and "\" Enter make new lines.
key shift+enter
type second
key ctrl+j
type third\\
key enter
type fourth
expect-text second
expect-text third
expect-text fourth
expect-frame-dump $OUT/frame.txt
# T-EDIT-07: Enter sends; the reply streams in and the view follows it.
key enter
expect-text please run the tests
expect-text That should be all
wait-idle
expect-frame-dump $OUT/frame.txt
# T-EDIT-66: a bracketed paste of 40 lines through tmux is one block.
paste l1\nl2\nl3\nl4\nl5\nl6\nl7\nl8\nl9\nl10\nl11\nl12\nl13\nl14\nl15\nl16\nl17\nl18\nl19\nl20\nl21\nl22\nl23\nl24\nl25\nl26\nl27\nl28\nl29\nl30\nl31\nl32\nl33\nl34\nl35\nl36\nl37\nl38\nl39\nl40\n
expect-text [pasted 40 lines]
key ctrl+c
# T-EDIT-70: newlines in a paste never send.
paste ls\nrm -rf build\n
expect-text rm -rf build
expect-no-text Writing the reply
expect-no-text Thinking
key ctrl+c
# T-EDIT-71: control characters in a paste: shown as pictures, the screen not
# cleared (tmux itself turns the ESC of a paste into "^[" text; lib tests cover ESC).
paste a\x1b[2Jb\x07c
expect-text b␇c
expect-text That should be all
expect-frame-dump $OUT/frame.txt
"""

SCRIPTS["quit"] = START + r"""
# T-EDIT-55: Ctrl+Z is undo in raw mode, not a suspend.
key ctrl+z
expect-running
expect-text Ask anything
# T-EDIT-82, T-QUIT-01, T-QUIT-02: Ctrl+C clears text; on an empty editor it arms exit, and a second exits.
type draft text
key ctrl+c
expect-text prompt cleared
expect-running
key ctrl+c
expect-text Ctrl+C again to exit
key ctrl+c
expect-exit 0
expect-modes-reset
"""

SCRIPTS["scroll"] = START + r"""
# T-VIEW-07, T-VIEW-33: PageUp leaves the bottom: both pills show.
key pageup
expect-text ↓ bottom · Ctrl+End
expect-text ↑ top · Ctrl+Home
expect-text message
expect-frame-dump $OUT/frame.txt
# T-VIEW-30: clicking the bottom pill goes back to the bottom.
click-text ↓
expect-no-text ↓
# T-VIEW-17: Ctrl+Home to the start; T-VIEW-35: the top pill is clickable.
key ctrl+home
expect-text lib/tui demo
key pagedown
key pagedown
click-text ↑ top
expect-text lib/tui demo
# T-VIEW-19: Home and End on an empty editor scroll the transcript.
key end
expect-no-text ↓
key home
expect-text lib/tui demo
# T-VIEW-27: scrolled up while a reply streams: the pill counts new lines.
key ctrl+end
type tell me
key enter
key pageup
expect-text new lines · Ctrl+End
# T-VIEW-15: the wheel scrolls.
wheel down 10 10 40
expect-text That should be all
expect-frame-dump $OUT/frame.txt
"""

SCRIPTS["resize"] = START + r"""
key pageup
key pageup
wait-idle
# T-VIEW-45, T-EDIT-95: a narrower window rewraps; the frame is what tmux shows.
type a prompt being edited while the window changes size
resize 60 24
wait-idle
snap resized
expect-text a prompt being edited
expect-frame-dump $OUT/frame.txt
# T-VIEW-47: 50 resizes in a row, then the screen equals a fresh draw at the final size.
resize 70 25
resize 90 28
resize 65 22
resize 100 30
resize 61 21
resize 99 31
resize 72 26
resize 88 27
resize 64 23
resize 110 33
resize 70 25
resize 90 28
resize 65 22
resize 100 30
resize 61 21
resize 99 31
resize 72 26
resize 88 27
resize 64 23
resize 110 33
resize 70 25
resize 90 28
resize 65 22
resize 100 30
resize 61 21
resize 99 31
resize 72 26
resize 88 27
resize 64 23
resize 110 33
resize 70 25
resize 90 28
resize 65 22
resize 100 30
resize 61 21
resize 99 31
resize 72 26
resize 88 27
resize 64 23
resize 110 33
resize 70 25
resize 90 28
resize 65 22
resize 100 30
resize 61 21
resize 99 31
resize 72 26
resize 88 27
resize 64 23
resize 96 29
wait-idle
expect-frame-dump $OUT/frame.txt
# T-VIEW-48: below 20x6 the screen says so; 1x1 survives; full size draws again.
resize 20 5
expect-text terminal too small
resize 10 3
expect-text terminal
resize 1 1
wait-idle
resize 120 40
wait-idle
expect-text a prompt being edited
expect-frame-dump $OUT/frame.txt
expect-running
"""

SCRIPTS["dialog"] = START + r"""
# The command palette: filter, Esc closes.
key ctrl+p
expect-text Commands
expect-text Toggle busy
snap select
type theme
expect-text Switch theme
key escape
expect-no-text Toggle busy
# The theme picker previews live: Down repaints in another theme, Esc puts the old one back.
snap before
key ctrl+t
expect-text Themes
snap themes
key down
expect-differs themes
key escape
expect-no-text Themes
expect-line 29 system (no answer)
# Enter keeps the theme: its name in the status line and a toast.
key ctrl+t
key down
key down
key enter
expect-text Theme: light
expect-differs before
expect-frame-dump $OUT/frame.txt
"""

SCRIPTS["busy"] = START + r"""
# T-BUSY-01: F2 starts the spinner and pulse bar.
key f2
expect-text Thinking
expect-text esc esc to interrupt
snap busy
# T-BUSY-07, T-BUSY-08: one Esc arms (with the hint), the second within 500 ms interrupts.
key escape
expect-text esc again to interrupt
sleep 700
key escape
key escape
expect-text interrupted
# T-BUSY-35: busy through a resize: the bar sweeps the new width.
key f2
resize 60 20
expect-text ━
key f2
wait-idle
expect-frame-dump $OUT/frame.txt
"""

SCRIPTS["legacy"] = r"""
# T-EDIT-93, T-EDIT-94: a terminal without the kitty keyboard protocol.
size 100 30
extended-keys off
env LXA_FRAME_DUMP $OUT/frame.txt
run $BIN --themes /nonexistent
wait-idle
# Shift+Enter is Enter there: the prompt is sent.
type first prompt
key shift+enter
expect-text That should be all
# Ctrl+J and "\" Enter still make new lines.
type a
key ctrl+j
type b\\
key enter
type c
expect-line 25 a
expect-line 26 b
expect-line 27 c
expect-frame-dump $OUT/frame.txt
# Ctrl+Shift+Enter, a binding such a terminal cannot send, arrives as Enter.
key ctrl+shift+enter
expect-line 27 Ask anything
"""

SCRIPTS["perf"] = START + r"""
# T-EDIT-96: every key shows within 30 ms (an idle program; tmux polling adds a little).
latency 60 30
# Peak memory well under 50 MB.
paste-file $SRC
expect-memory 50
key ctrl+c
key ctrl+c
key ctrl+c
expect-exit 0
"""


def main():
    args = sys.argv[1:]
    only = None
    pngdir = None
    keep = None
    i = 0
    while i < len(args):
        if args[i] == "-k":
            only = args[i + 1]
            i += 2
        elif args[i] == "--png":
            pngdir = os.path.abspath(args[i + 1])
            i += 2
        elif args[i] == "--keep":
            keep = os.path.abspath(args[i + 1])
            i += 2
        else:
            print(__doc__)
            return 2
    tmp = tempfile.mkdtemp(prefix="tuidemo-gate-")
    binpath = os.path.join(tmp, "tuidemo")
    r = subprocess.run([LXLC, os.path.join(HERE, "tuidemo.lxl"), "-O", "-o", binpath], capture_output=True, text=True)
    if r.returncode != 0:
        print("build failed:\n" + r.stdout + r.stderr)
        return 1
    failed = []
    for name, body in SCRIPTS.items():
        if only and only not in name:
            continue
        out = os.path.join(keep or tmp, name)
        os.makedirs(out, exist_ok=True)
        script = os.path.join(tmp, name + ".tui")
        with open(script, "w", encoding="utf-8") as f:
            f.write(body)
        r = subprocess.run([sys.executable, "-I", DRIVE, script, "--out", out, "--var", "BIN=" + binpath,
                            "--var", "SRC=" + os.path.join(HERE, "tuidemo.lxl")],
                           capture_output=True, text=True, timeout=300)
        print(r.stdout, end="")
        if r.returncode != 0:
            failed.append(name)
            print(r.stderr, end="")
        if pngdir:
            os.makedirs(pngdir, exist_ok=True)
            for snap in ("idle", "busy", "select", "resized", "themes"):
                ans = os.path.join(out, snap + ".ans")
                if os.path.exists(ans):
                    subprocess.run([sys.executable, "-I", PNG, ans, os.path.join(pngdir, "tuidemo-" + snap + ".png")],
                                   capture_output=True, timeout=120)
    print("tuidemo gate: %s" % ("ok" if not failed else "FAILED: " + ", ".join(failed)))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
