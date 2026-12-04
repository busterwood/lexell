#!/usr/bin/env python3
"""Checks that every black-box test scenario has been triaged.

usage: scenario_check.py DIR...

In each DIR, every `<area>.scenarios.md` (written verbatim by the black-box agent) must
have an `<area>.triage.md` beside it. Every scenario id (`### T-AREA-NN: title`) must appear
in exactly one row of a triage table:

    | id | decision | where / why |
    |---|---|---|
    | T-EDIT-01 | adopted | lib/tests/run/tui_textarea.lxl: backspace_at_start |
    | T-EDIT-02 | merged | into T-EDIT-01 (same keys, same check) |
    | T-EDIT-03 | dismissed | the terminal never sends this sequence: ... |
    | T-EDIT-04 | question | asked the user: should ... ? |
    | T-EDIT-05 | planned | stage 3, lxa_gate.py tmux script |

The decision is one of: adopted, planned, merged, dismissed, question. Anything other than
adopted and planned needs a reason in the third column. The scenarios file is never
edited by hand; the triage file is where decisions live. Exit 1 on any gap.
"""
import pathlib
import re
import sys

ID = re.compile(r'^###\s+(T-[A-Z0-9]+-\d+)\b', re.M)
ROW = re.compile(r'^\|\s*(T-[A-Z0-9]+-\d+)\s*\|\s*([a-z]+)\s*\|\s*(.*?)\s*\|\s*$', re.M)
DECISIONS = {'adopted', 'planned', 'merged', 'dismissed', 'question'}


def check(scen: pathlib.Path) -> list:
    problems = []
    ids = ID.findall(scen.read_text())
    seen = set()
    for i in ids:
        if i in seen:
            problems.append(f'{scen.name}: {i} appears twice')
        seen.add(i)
    tri = scen.with_name(scen.name.replace('.scenarios.md', '.triage.md'))
    if not tri.exists():
        return problems + [f'{scen.name}: no {tri.name} ({len(ids)} scenarios untriaged)']
    rows = {}
    for m in ROW.finditer(tri.read_text()):
        i, d, why = m.groups()
        if i in rows:
            problems.append(f'{tri.name}: {i} triaged twice')
        rows[i] = (d, why)
        if d not in DECISIONS:
            problems.append(f'{tri.name}: {i}: unknown decision {d!r}')
        elif d not in ('adopted', 'planned') and len(why) < 10:
            problems.append(f'{tri.name}: {i}: "{d}" needs a reason')
        if i not in seen:
            problems.append(f'{tri.name}: {i} is not a scenario in {scen.name}')
    missing = [i for i in ids if i not in rows]
    if missing:
        problems.append(f'{tri.name}: {len(missing)} of {len(ids)} untriaged: {", ".join(missing)}')
    return problems


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__.strip().splitlines()[2])
        return 2
    problems, count = [], 0
    for d in sys.argv[1:]:
        for scen in sorted(pathlib.Path(d).glob('*.scenarios.md')):
            count += 1
            problems += check(scen)
    for p in problems:
        print(p)
    print(f'{count} scenario files, {"ok" if not problems else str(len(problems)) + " problems"}')
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
