#!/usr/bin/env python3
"""Summarizes a tsql_regress target run (results.tsv, errors.tsv, missing_errors.tsv)
into prioritized problem lists matching pg_regress/summarize.py.

    python3 lexell/tests/lexdb/tsql_regress/summarize.py ~/Work/lexdb-bench/tsqlreg/lexdb_run
"""
import collections
import csv
import os
import re
import sys


def family(msg):
    m = re.sub(r"'[^']*'", "'X'", msg)
    m = re.sub(r'"[^"]*"', '"X"', m)
    m = re.sub(r'\d+', 'N', m)
    return m


def main():
    if len(sys.argv) != 2:
        sys.exit('usage: summarize.py <run_dir>')
    out = sys.argv[1]
    with open(os.path.join(out, 'results.tsv'), encoding='utf-8') as f:
        rows = list(csv.DictReader(f, delimiter='\t'))

    counts = collections.Counter(r['outcome'] for r in rows)
    tot_b = sum(int(r['total']) for r in rows)
    tot_m = sum(int(r['match']) for r in rows)
    tot_q = sum(int(r['quiet_diffs']) for r in rows)
    tot_e = sum(int(r['lexdb_errors']) for r in rows)
    tot_miss = sum(int(r['missing_errors']) for r in rows)
    tot_ed = sum(int(r['err_code_diffs']) for r in rows)

    print(f'## Outcomes ({len(rows)} tests, {tot_b} batches)')
    for k in ('pass', 'fail', 'crash', 'timeout'):
        print(f'- {k}: {counts.get(k, 0)}')
    pct = (100.0 * tot_m / tot_b) if tot_b else 0.0
    print(f'- batches: {tot_m}/{tot_b} match ({pct:.1f}%), {tot_q} quiet_diffs, {tot_e} lexdb_errors, {tot_miss} missing_errors, {tot_ed} err_code_diffs')
    print()

    crashes = [r['test'] for r in rows if r['outcome'] == 'crash']
    print(f'## Tests that crashed the server ({len(crashes)})')
    for t in crashes:
        print(f'- {t}')
    print()

    quiet = sorted([(int(r['quiet_diffs']), r['test']) for r in rows if int(r['quiet_diffs']) > 0], reverse=True)
    print(f'## Quiet differences (both succeed, output differs): {tot_q} batches in {len(quiet)} tests')
    for n, t in quiet[:40]:
        print(f'- {n:4d}  {t}')
    print()

    fams = collections.defaultdict(lambda: [0, set(), ''])
    with open(os.path.join(out, 'errors.tsv'), encoding='utf-8') as f:
        for r in csv.DictReader(f, delimiter='\t'):
            k = (r['err_code'], family(r['message']))
            fams[k][0] += 1
            fams[k][1].add(r['test'])
            if not fams[k][2]:
                fams[k][2] = r['sql'][:100]
    print(f'## LexDB-only errors by family ({len(fams)} families, {tot_e} total)')
    for (code, msg), (n, tests, sample) in sorted(fams.items(), key=lambda kv: -kv[1][0])[:40]:
        print(f'- {n:4d}  Msg {code:<6}  {msg[:90]}  [{", ".join(sorted(tests))[:100]}]')
    print()

    mfams = collections.defaultdict(lambda: [0, set()])
    mpath = os.path.join(out, 'missing_errors.tsv')
    if os.path.exists(mpath):
        with open(mpath, encoding='utf-8') as f:
            for r in csv.DictReader(f, delimiter='\t'):
                k = (r['exp_code'], family(r['exp_msg']))
                mfams[k][0] += 1
                mfams[k][1].add(r['test'])
    print(f'## Missing errors (SQL Server errors, LexDB accepted): {tot_miss} total')
    for (code, msg), (n, tests) in sorted(mfams.items(), key=lambda kv: -kv[1][0])[:25]:
        print(f'- {n:4d}  Msg {code:<6}  {msg[:90]}  [{", ".join(sorted(tests))[:100]}]')


if __name__ == '__main__':
    main()
