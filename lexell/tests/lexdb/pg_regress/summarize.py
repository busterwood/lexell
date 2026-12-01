#!/usr/bin/env python3
"""Groups the output of run.py (results.tsv, errors.tsv) into the problem lists.

    python3 lexell/tests/lexdb/pg_regress/summarize.py ~/Work/lexdb-bench/pgreg/suite

prints: outcome counts, the tests that crashed the server, the quiet hunks (output that differs with no error on
either side: wrong values, missing or extra rows) per test, and the lexdb-only errors grouped by family (message with
quoted names and numbers replaced), most frequent first, with the tests each family touches.
"""
import collections
import csv
import os
import re
import sys


def family(msg):
    m = re.sub(r'"[^"]*"', '"X"', msg)
    m = re.sub(r'\d+', 'N', m)
    return m


def main():
    out = sys.argv[1]
    with open(os.path.join(out, 'results.tsv'), encoding='utf-8') as f:
        rows = list(csv.DictReader(f, delimiter='\t'))
    counts = collections.Counter(r['outcome'] for r in rows)
    print('## Outcomes (%d tests)' % len(rows))
    for k in ('pass', 'fail', 'crash', 'timeout'):
        print('- %s: %d' % (k, counts.get(k, 0)))
    print()
    print('## Tests that ended the server')
    for r in rows:
        if r['outcome'] == 'crash':
            print('- %s' % r['test'])
    print()
    quiet = [(int(r.get('quiet_hunks') or 0), r['test']) for r in rows]
    quiet = sorted([q for q in quiet if q[0] > 0], reverse=True)
    print('## Quiet differences (no error on either side): %d hunks in %d tests' % (sum(q[0] for q in quiet), len(quiet)))
    for n, t in quiet[:40]:
        print('- %4d  %s' % (n, t))
    print()
    fams = collections.defaultdict(lambda: [0, set()])
    with open(os.path.join(out, 'errors.tsv'), encoding='utf-8') as f:
        for r in csv.DictReader(f, delimiter='\t'):
            k = family(r['message'])
            fams[k][0] += 1
            fams[k][1].add(r['test'])
    print('## lexdb-only errors by family (%d families)' % len(fams))
    for k, (n, tests) in sorted(fams.items(), key=lambda kv: -kv[1][0]):
        print('- %4d  %s  [%s]' % (n, k, ', '.join(sorted(tests))[:160]))


if __name__ == '__main__':
    main()
