#!/usr/bin/env python3
"""Resolves a merge conflict in busybox/STATUS.md: the union of the rows of
both sides, one per applet (the later side wins for a repeated applet),
sorted by name in C order."""
import os
p = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'STATUS.md')
rows = {}
for l in open(p).read().splitlines():
    if l.startswith('| ') and not l.startswith('| Applet'):
        rows[l.split('|')[1].strip()] = l
out = '# Status\n\n| Applet | Source | testsuite | difftest | tmux |\n|---|---|---|---|---|\n'
out += '\n'.join(rows[k] for k in sorted(rows, key=lambda k: k.encode())) + '\n'
open(p, 'w').write(out)
print('STATUS.md: %d rows' % len(rows))
