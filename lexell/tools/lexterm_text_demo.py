#!/usr/bin/env python3
"""Print LexTerm's text rendering options and hold the frame for a screenshot."""
import os, sys, time

time.sleep(2.5)  # let the compositor settle before painting
E = "\x1b["
OSC = "\x1b]"
ST = "\x1b\\"
R = E + "0m"

def w(s=""):
    os.write(1, s.encode("utf-8"))

def line(label, sample, sgr):
    w(f"  {label:<16} {E}{sgr}m{sample}{R}\n")

def swatch(r, g, b):
    return f"{E}48;2;{r};{g};{b}m  "

w(E + "H" + E + "2J")  # home, clear
w(f"{E}1;38;2;230;230;235mLexTerm text rendering options{R}\n")
w("═" * 78 + "\n\n")

w(f"{E}1mFaces{R}\n")
line("regular", "The quick brown fox jumps over the lazy dog 0123456789", "0")
line("bold", "The quick brown fox jumps over the lazy dog 0123456789", "1")
line("italic", "The quick brown fox jumps over the lazy dog 0123456789", "3")
line("bold italic", "The quick brown fox jumps over the lazy dog 0123456789", "1;3")
line("dim", "The quick brown fox jumps over the lazy dog 0123456789", "2")
line("bold dim", "The quick brown fox jumps over the lazy dog 0123456789", "1;2")

w(f"\n{E}1mUnderline styles{R}\n")
line("single", "single underline", "4")
line("double", "double underline", "4:2")
line("curly", "curly underline", "4:3")
line("dotted", "dotted underline", "4:4")
line("dashed", "dashed underline", "4:5")
w(f"  {'coloured':<16} {E}4;58;2;255;120;40mcoloured underline{R}\n")
line("strikethrough", "strikethrough", "9")
line("reverse", "reverse video", "7")
line("blink", "blink (often disabled)", "5")
line("hidden", "hidden text", "8")

w(f"\n{E}1mColours{R}\n  ANSI 16: ")
for c in list(range(30, 38)) + list(range(90, 98)):
    w(f"{E}{c}m███{R}")
w("\n  ANSI bg: ")
for c in list(range(40, 48)) + list(range(100, 108)):
    w(f"{E}{c}m   {R}")
w("\n  256:     ")
for c in [16, 21, 27, 33, 39, 45, 51, 63, 75, 87, 99, 111, 123, 135, 147, 159, 171, 183, 195, 207, 219, 231]:
    w(f"{E}48;5;{c}m {R}")
w("\n  truecolor: ")
for i in range(24):
    r = int(255 * i / 23); g = 80; b = 255 - r
    w(f"{E}48;2;{r};{g};{b}m {R}")
w("\n  foreground: ")
for i in range(24):
    r = int(255 * i / 23); g = 220; b = 255 - r
    w(f"{E}38;2;{r};{g};{b}m█{R}")
w("\n\n")

w(f"{E}1mUnicode, fallback and shaping{R}\n")
w("  Latin      café naïve résumé Ångström œ Œ ß\n")
w("  combining  e\u0301 a\u0308 n\u0303 x\u0301\n")
w("  ligatures  fi fl ffi ffl -> != === <= >=\n")
w("  arrows     ← ↑ → ↓ ↔ ↕ ⇐ ⇒ ⇔ ⤴ ⤵\n")
w("  box        ┌─┬─┐ │ ├─┼─┤ └─┴─┘ ╔═╦═╗ ╚═╩═╝\n")
w("  symbols    ✓ ✗ ★ ☆ ♥ ♦ ♣ ♠ ⚡ ⚙ ☀ ☁ ☂\n")
w("  emoji      😀 🚀 🎉 🧠 🐧 🌈 ❤️ 👍🏽 👩‍💻\n")
w("  CJK        日本語 中文 한국어 漢字かなカナ\n")
w("  Arabic     العربية مرحبا بالعالم\n")
w("  Devanagari नमस्ते दुनिया\n")
w("  Thai       สวัสดีชาวโลก\n\n")

w(f"{E}1mLarge text (Kitty OSC 66){R}\n")
w(f"{E}1;38;2;120;200;255m{OSC}66;s=3;H1 — 3× heading{ST}{R}\n")
w(f"{E}1;38;2;120;220;170m{OSC}66;s=2;H2 — 2× heading{ST}{R}\n")

w("\n")
w(f"{E}2mRendered by LexTerm. Hold for screenshot.{R}\n")
w(R)
time.sleep(300)
