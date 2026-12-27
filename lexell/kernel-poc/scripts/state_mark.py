#!/usr/bin/env python3
"""The mark of what one kernel hands to the next in a live swap.

A kernel finds the state of the one before it in memory, and reads it by its own
declarations. The mark is a hash of those, so that a kernel that would read it wrongly has
another mark and is refused:

 - the declaration of every type the kernel reads from memory it did not just make
   (CoreLocal, Tcb, the ring messages, every typed view of memory) and of all they contain;
 - the constants those declarations use, and the message numbers;
 - the layouts the compiler gives those types, which a new compiler may change.

It covers layouts, not meanings: a field that keeps its type and means something else is
not seen.

    state_mark.py --lxlc LXLC --src KERNEL_DIR --lib LIB_DIR -o state_mark.inc

trap.S and hotswap_v2.S include the file written.
"""

from __future__ import annotations

import argparse
import hashlib
import os
from pathlib import Path
import re
import subprocess
import sys

ROOTS = ("tcb.CoreLocal", "tcb.Tcb", "ring.KernelMsg", "ring.SpscRing")
VIEW = re.compile(r"\b(?:sliceMut|slice|virtSliceMut|virtSlice|addrOf|packMsg\w*|unpackMsg)\[\s*((?:\w+\.)?[A-Z]\w*)\s*\]")
NAME = re.compile(r"\b(?:(\w+)\.)?([A-Za-z_]\w*)\b")


def code_of(text: str) -> str:
    """The source without its comments."""
    return "\n".join(re.sub(r'("(?:\\.|[^"\\])*")|//.*', lambda m: m[1] or "", line) for line in text.splitlines())


def declarations(files: list[Path]):
    """(module, name) -> normalized text, of types and of constants."""
    types: dict[tuple[str, str], str] = {}
    consts: dict[tuple[str, str], str] = {}
    views: set[tuple[str, str]] = set()
    for path in files:
        mod, code = path.stem, code_of(path.read_text())
        views.update((mod, m[1]) for m in VIEW.finditer(code))
        for m in re.finditer(r"(?m)^(?:pub )?const (\w+)\b([^\n]*)$", code):
            consts[mod, m[1]] = " ".join(m[2].split())
        for m in re.finditer(r"(?m)^(?:pub )?type (\w+)[^\n{]*\{", code):
            depth, at = 1, m.end()
            while depth:
                depth += {"{": 1, "}": -1}.get(code[at], 0)
                at += 1
            types[mod, m[1]] = " ".join(code[m.start():at].replace("pub ", "").split())
    return types, consts, views


def closure(types, consts, views) -> list[str]:
    def find(table, mod: str, qual: str | None, name: str):
        if qual is not None and (qual, name) in table:
            return [(qual, name)]
        if (mod, name) in table:
            return [(mod, name)]
        return [k for k in table if k[1] == name]

    todo = [tuple(r.split(".")) for r in ROOTS]
    for mod, ref in views:
        qual, _, name = ref.rpartition(".")
        todo += find(types, mod, qual or None, name)
    todo += [k for k in consts if k[1].startswith("OP_")]
    seen: set = set()
    while todo:
        key = todo.pop()
        if key in seen:
            continue
        seen.add(key)
        mod = key[0]
        text = types.get(key) or consts.get(key)
        if text is None:
            raise SystemExit(f"state_mark: no declaration of {mod}.{key[1]}")
        for m in NAME.finditer(text):
            todo += find(types, mod, m[1], m[2]) + find(consts, mod, m[1], m[2])
    return [f"{k[0]}.{k[1]} {types.get(k) or consts.get(k)}" for k in sorted(seen)], \
        sorted(k for k in seen if k in types)


def layouts(c_source: str, wanted: list[tuple[str, str]]) -> list[str]:
    """Each wanted struct as the compiler lays it out, members expanded."""
    defs = {m[2]: m[3] for m in re.finditer(r"(?m)^(struct|union) (\w+) \{ (.*) \};$", c_source)}
    memo: dict[str, str] = {}

    def expand(name: str) -> str:
        if name not in memo:
            memo[name] = "..."              # a type that points at itself
            body = defs.get(name, "?")
            memo[name] = "{" + re.sub(r"\b(?:struct|union) (\w+)(\s*\*)?",
                                      lambda m: "ptr" if m[2] else expand(m[1]), body) + "}"
        return memo[name]

    out = []
    for mod, name in wanted:
        for cname in sorted(n for n in defs if re.fullmatch(rf"S\d+_{mod}_{name}", n)):
            out.append(f"{mod}.{name} {expand(cname)}")
    return out


def mark_of(lxlc: Path, src: Path, lib: Path) -> int:
    files = sorted(src.glob("*.lxl")) + sorted(lib.rglob("*.lxl"))
    types, consts, views = declarations(files)
    decls, used = closure(types, consts, views)
    emit = subprocess.run([str(lxlc), str(src / "boot.lxl"), "--kernel", "--emit-c", "-L", str(lib)],
                          capture_output=True, text=True, check=False)
    if emit.returncode != 0:
        raise SystemExit(f"state_mark: lxlc failed:\n{emit.stderr}")
    built = layouts(emit.stdout, used)
    if not any(line.startswith("tcb.CoreLocal ") for line in built):
        raise SystemExit("state_mark: the compiler's output has no CoreLocal")
    digest = hashlib.sha256("\n".join(decls + built).encode()).digest()
    return int.from_bytes(digest[:8], "little") or 1


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    here = Path(__file__).resolve().parent.parent
    ap.add_argument("--lxlc", type=Path, default=Path(os.environ.get("LXLC") or here.parent / "compiler" / "out" / "lxlc"))
    ap.add_argument("--src", type=Path, default=here / "kernel")
    ap.add_argument("--lib", type=Path, default=here / "lib")
    ap.add_argument("-o", "--out", type=Path)
    a = ap.parse_args()
    mark = mark_of(a.lxlc, a.src, a.lib)
    text = f"/* written by scripts/state_mark.py */\n.set LXL_STATE_MARK, {mark:#018x}\n"
    if a.out:
        a.out.write_text(text)
    else:
        sys.stdout.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
