#!/usr/bin/env python3
"""Runs the Postgres-derived T-SQL regression suite against SQL Server (oracle)
or against a LexDB TDS door (comparing against the SQL Server oracle baseline).

Modes:
  1) Record SQL Server 2022 oracle baseline:
     python3 lexell/tests/lexdb/tsql_regress/run.py --mode oracle \
       --suite ~/Work/lexdb-bench/tsqlreg/raw \
       --out ~/Work/lexdb-bench/tsqlreg/oracle_raw

  2) Filter to a clean SQL-Server-validated suite (drops PG-only syntax/object noise,
     keeps all batches that succeed on SQL Server + genuine T-SQL semantic error tests):
     python3 lexell/tests/lexdb/tsql_regress/run.py --mode filter \
       --suite ~/Work/lexdb-bench/tsqlreg/raw \
       --oracle-dir ~/Work/lexdb-bench/tsqlreg/oracle_raw \
       --out ~/Work/lexdb-bench/tsqlreg/validated

  3) Run validated suite against LexDB TDS and diff against SQL Server oracle:
     python3 lexell/tests/lexdb/tsql_regress/run.py --mode target \
       --suite ~/Work/lexdb-bench/tsqlreg/validated \
       --oracle-dir ~/Work/lexdb-bench/tsqlreg/oracle_validated \
       --dsn "Server=127.0.0.1,15433;UID=sa;PWD=x;Encrypt=no" \
       --out ~/Work/lexdb-bench/tsqlreg/lexdb_run
"""
import argparse
import collections
import csv
import difflib
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(HERE))))
LXLC = os.path.join(REPO, 'lexell', 'compiler', 'out', 'lxlc')
RUNNER_SRC = os.path.join(HERE, 'tsql_runner.lxl')

# SQL Server error numbers that indicate PG-only syntax / missing PG feature /
# translation artifact rather than a valid T-SQL semantic error test.
DROP_ON_FILTER_ERRCODES = {
    102,   # Incorrect syntax near ...
    103,   # Identifier too long
    105,   # Unclosed quotation mark
    111,   # Must be the only statement in the batch
    155,   # '...' is not a recognized option
    156,   # Incorrect syntax near the keyword ...
    170,   # Line N: Incorrect syntax near ...
    195,   # '...' is not a recognized built-in function name
    207,   # Invalid column name (often from skipped PG table/column)
    208,   # Invalid object name (often from skipped PG table/view)
    319,   # Incorrect syntax near the keyword 'with'
    325,   # Incorrect syntax near 'PIVOT' / ...
    336,   # Incorrect syntax near ...
    1018,  # Incorrect syntax near 'INDEX' / hint
    1023,  # Invalid parameter ...
    1025,  # ...
    1038,  # An object or column name is missing or empty
    1702,  # CREATE TABLE failed because column ... exceeds max
    1750,  # Could not create constraint or index
    1767,  # Foreign key references invalid table
    1769,  # Foreign key references invalid column
    1776,  # No primary or candidate keys in referenced table
    1902,  # Cannot create more than one clustered index
    1919,  # Column is of a type invalid for key column in index
    2715,  # Column, parameter, or variable: Cannot find data type
    2716,  # Column, parameter, or variable: Cannot specify column width
    2812,  # Could not find stored procedure
    3701,  # Cannot drop object because it does not exist
    4121,  # Cannot find either column or user-defined function
    4902,  # Cannot find the object ... because it does not exist
    4924,  # ALTER TABLE DROP COLUMN failed because column does not exist
    15151, # Cannot find the object ...
}

# Genuine T-SQL runtime / semantic error numbers worth keeping even if they error on SQL Server
KEEP_SEMANTIC_ERRCODES = {
    206,   # Operand type clash
    209,   # Ambiguous column name
    213,   # Column name or number of supplied values does not match table definition
    220,   # Arithmetic overflow error for data type smallint/tinyint
    232,   # Arithmetic overflow error for type int/smallint
    235,   # Cannot convert char value to money
    241,   # Conversion failed when converting date and/or time from character string
    242,   # Conversion of a varchar data type to datetime resulted in out-of-range value
    245,   # Conversion failed when converting varchar to data type int
    248,   # Conversion of varchar value overflowed an int column
    257,   # Implicit conversion not allowed
    260,   # Disallowed implicit conversion
    271,   # Column cannot be modified because it is a computed column
    295,   # Conversion failed when converting character string to smalldatetime
    402,   # Data types are incompatible in operator
    512,   # Subquery returned more than 1 value
    515,   # Cannot insert the value NULL into column
    544,   # Cannot insert explicit value for identity column
    547,   # CHECK / FOREIGN KEY constraint conflict
    2601,  # Cannot insert duplicate key row (unique index)
    2627,  # Violation of PRIMARY KEY / UNIQUE KEY constraint
    2628,  # String or binary data would be truncated
    3621,  # The statement has been terminated
    3902,  # COMMIT TRANSACTION has no corresponding BEGIN TRANSACTION
    3903,  # ROLLBACK TRANSACTION has no corresponding BEGIN TRANSACTION
    4104,  # Multi-part identifier could not be bound
    8114,  # Error converting data type ... to ...
    8115,  # Arithmetic overflow error converting expression to data type
    8117,  # Operand data type is invalid for operator
    8120,  # Column is invalid in select list (not in GROUP BY)
    8134,  # Divide by zero error encountered
    8152,  # String or binary data would be truncated
    8672,  # MERGE statement attempted to UPDATE or DELETE the same row more than once
    10709, # ...
    10713, # A MERGE statement must be terminated by a semi-colon
    11728, # Sequence object has reached its minimum or maximum value
}


def build_runner(bin_path):
    if os.path.exists(bin_path) and os.path.getmtime(bin_path) >= os.path.getmtime(RUNNER_SRC):
        return bin_path
    os.makedirs(os.path.dirname(bin_path), exist_ok=True)
    r = subprocess.run([LXLC, RUNNER_SRC, '--native', '-o', bin_path], capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit('Failed to build tsql_runner:\n' + r.stdout + r.stderr)
    return bin_path


def default_mssql_dsn():
    p = os.path.expanduser('~/.obo-mssql-dsn')
    if not os.path.exists(p):
        sys.exit('Missing ~/.obo-mssql-dsn and no --dsn given')
    return open(p, encoding='utf-8').read().strip()


def dsn_with_db(dsn, db):
    base = re.sub(r';?Database=[^;]*', '', dsn, flags=re.I).rstrip(';')
    return f'{base};Database={db}'


def wait_up(runner, dsn, seconds):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        r = subprocess.run([runner, '--ping', dsn], capture_output=True, text=True)
        if r.returncode == 0:
            return True
        time.sleep(0.5)
    return False


def read_schedule(suite_dir, only=None):
    sched = os.path.join(suite_dir, 'schedule.txt')
    tests = [l.strip() for l in open(sched, encoding='utf-8') if l.strip()]
    if only:
        tests = ['test_setup'] + [t for t in only if t != 'test_setup']
    return tests


def read_batches_from_sql(path):
    """Same GO-batch splitting as tsql_runner.lxl."""
    batches = []
    cur = []
    with open(path, encoding='utf-8', errors='replace') as f:
        for raw in f:
            line = raw.rstrip('\r\n')
            if line.strip().lower() == 'go':
                if any(l.strip() and not l.strip().startswith('--') for l in cur):
                    batches.append('\n'.join(cur))
                cur = []
            else:
                cur.append(line)
    if any(l.strip() and not l.strip().startswith('--') for l in cur):
        batches.append('\n'.join(cur))
    return batches


def parse_out_batches(path):
    """Parse === BATCH N === blocks from a tsql_runner .out file -> dict[int, (sql, result)]."""
    res = {}
    if not os.path.exists(path):
        return res
    text = open(path, encoding='utf-8', errors='replace').read()
    parts = re.split(r'^=== BATCH (\d+) ===\n', text, flags=re.M)
    for i in range(1, len(parts), 2):
        bnum = int(parts[i])
        body = parts[i + 1]
        if '\n--- RESULT ---\n' in body:
            sql, out = body.split('\n--- RESULT ---\n', 1)
        elif body.startswith('--- RESULT ---\n'):
            sql, out = '', body[len('--- RESULT ---\n'):]
        else:
            sql, out = body, ''
        res[bnum] = (sql.strip(), out.rstrip('\n'))
    return res


def recreate_mssql_db(runner, master_dsn, db):
    sql = (
        f"IF DB_ID(N'{db}') IS NOT NULL BEGIN "
        f"ALTER DATABASE [{db}] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; "
        f"DROP DATABASE [{db}]; END; "
        f"CREATE DATABASE [{db}];"
    )
    r = subprocess.run([runner, '--exec', master_dsn, sql], capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(f'Failed to recreate database {db}:\n{r.stdout}{r.stderr}')


def run_oracle(args):
    runner = build_runner(os.path.join(args.out, 'tsql_runner'))
    master_dsn = args.dsn or default_mssql_dsn()
    db_dsn = dsn_with_db(master_dsn, args.db)

    if not wait_up(runner, master_dsn, 10):
        sys.exit('SQL Server oracle is not answering')

    print(f'Recreating oracle database [{args.db}] ...', flush=True)
    recreate_mssql_db(runner, master_dsn, args.db)

    for d in ('expected', 'tsv'):
        os.makedirs(os.path.join(args.out, d), exist_ok=True)

    tests = read_schedule(args.suite, args.only)
    summary_rows = []
    err_counter = collections.Counter()
    err_samples = {}
    total_ok = 0
    total_rows = 0
    total_err = 0

    for name in tests:
        sql_path = os.path.join(args.suite, 'sql', name + '.sql')
        out_path = os.path.join(args.out, 'expected', name + '.out')
        tsv_path = os.path.join(args.out, 'tsv', name + '.tsv')
        t0 = time.monotonic()
        try:
            r = subprocess.run([runner, db_dsn, sql_path, out_path, tsv_path],
                               capture_output=True, text=True, timeout=args.timeout)
            rc, timed_out = r.returncode, False
        except subprocess.TimeoutExpired:
            rc, timed_out = None, True
        secs = time.monotonic() - t0

        n_ok = n_rows = n_err = n_disc = 0
        if os.path.exists(tsv_path):
            with open(tsv_path, encoding='utf-8') as f:
                for row in csv.DictReader(f, delimiter='\t'):
                    st = row['status']
                    if st == 'ok':
                        n_ok += 1
                    elif st == 'rows':
                        n_rows += 1
                    elif st == 'error':
                        n_err += 1
                        code = int(row['err_code'])
                        err_counter[code] += 1
                        if code not in err_samples:
                            err_samples[code] = (name, row['err_msg'], row['sql'])
                    elif st == 'disconnect':
                        n_disc += 1

        total_ok += n_ok
        total_rows += n_rows
        total_err += n_err
        n_tot = n_ok + n_rows + n_err + n_disc
        pct = (100.0 * (n_ok + n_rows) / n_tot) if n_tot else 0.0
        status = 'timeout' if timed_out else ('disc' if rc == 2 else ('ok' if rc == 0 else f'rc={rc}'))
        summary_rows.append((name, status, n_tot, n_ok + n_rows, n_rows, n_err, f'{pct:.1f}%', f'{secs:.2f}'))
        print(f'{name:<24} {status:<8} tot={n_tot:4d}  pass={n_ok + n_rows:4d} ({pct:5.1f}%)  err={n_err:4d}  {secs:.2f}s', flush=True)

    with open(os.path.join(args.out, 'oracle_results.tsv'), 'w', encoding='utf-8') as f:
        f.write('test\tstatus\ttotal\tpassed\twith_rows\terrors\tpass_pct\tseconds\n')
        for r in summary_rows:
            f.write('\t'.join(str(x) for x in r) + '\n')

    with open(os.path.join(args.out, 'oracle_errors.tsv'), 'w', encoding='utf-8') as f:
        f.write('err_code\tcount\tsample_test\tsample_msg\tsample_sql\n')
        for code, cnt in err_counter.most_common():
            t, msg, sql = err_samples[code]
            f.write(f'{code}\t{cnt}\t{t}\t{msg}\t{sql}\n')

    grand = total_ok + total_rows + total_err
    gpct = (100.0 * (total_ok + total_rows) / grand) if grand else 0.0
    print(f'\nORACLE TOTAL: {grand} batches | {total_ok + total_rows} succeeded ({gpct:.1f}%, {total_rows} with rows) | {total_err} errors')
    print('\nTop 20 SQL Server error codes:')
    for code, cnt in err_counter.most_common(20):
        t, msg, sql = err_samples[code]
        print(f'  {cnt:5d}  Msg {code:<6d}  {msg[:80]}  [{t}]')


def run_filter(args):
    """Filter raw suite using SQL Server oracle telemetry into a clean validated suite."""
    os.makedirs(os.path.join(args.out, 'sql'), exist_ok=True)
    tests = read_schedule(args.suite, args.only)
    kept_tests = []
    dropped_rows = []
    stats = []
    tot_kept_ok = 0
    tot_kept_sem_err = 0
    tot_dropped = 0

    for name in tests:
        sql_path = os.path.join(args.suite, 'sql', name + '.sql')
        tsv_path = os.path.join(args.oracle_dir, 'tsv', name + '.tsv')
        batches = read_batches_from_sql(sql_path)
        if name == 'test_setup':
            # Keep test_setup verbatim
            out_path = os.path.join(args.out, 'sql', name + '.sql')
            with open(out_path, 'w', encoding='utf-8') as f:
                f.write('-- Validated SQL Server test_setup\n')
                for b in batches:
                    f.write(b + '\nGO\n')
            kept_tests.append(name)
            stats.append((name, len(batches), 0, 0))
            tot_kept_ok += len(batches)
            continue

        if not os.path.exists(tsv_path):
            continue
        rows_by_idx = {}
        with open(tsv_path, encoding='utf-8') as f:
            for row in csv.DictReader(f, delimiter='\t'):
                rows_by_idx[int(row['batch'])] = row

        kept_batches = []
        n_ok = n_sem = n_drop = 0
        for idx, b in enumerate(batches, start=1):
            row = rows_by_idx.get(idx)
            if not row:
                n_drop += 1
                continue
            st = row['status']
            if st in ('ok', 'rows'):
                kept_batches.append(b)
                n_ok += 1
            elif st == 'error':
                code = int(row['err_code'])
                if code in KEEP_SEMANTIC_ERRCODES and code not in DROP_ON_FILTER_ERRCODES:
                    kept_batches.append(b)
                    n_sem += 1
                else:
                    n_drop += 1
                    dropped_rows.append((name, idx, code, row['err_msg'], row['sql']))
            else:
                n_drop += 1

        if kept_batches:
            out_path = os.path.join(args.out, 'sql', name + '.sql')
            with open(out_path, 'w', encoding='utf-8') as f:
                f.write(f'-- Validated T-SQL regression test (derived from PG {name}.sql)\n')
                for b in kept_batches:
                    f.write(b + '\nGO\n')
            kept_tests.append(name)
        stats.append((name, n_ok, n_sem, n_drop))
        tot_kept_ok += n_ok
        tot_kept_sem_err += n_sem
        tot_dropped += n_drop

    with open(os.path.join(args.out, 'schedule.txt'), 'w', encoding='utf-8') as f:
        for t in kept_tests:
            f.write(t + '\n')

    with open(os.path.join(args.out, 'filter_stats.tsv'), 'w', encoding='utf-8') as f:
        f.write('test\tkept_ok\tkept_sem_err\tdropped\n')
        for r in stats:
            f.write('\t'.join(str(x) for x in r) + '\n')

    with open(os.path.join(args.out, 'dropped.tsv'), 'w', encoding='utf-8') as f:
        f.write('test\tbatch\terr_code\terr_msg\tsql\n')
        for r in dropped_rows:
            f.write('\t'.join(str(x) for x in r) + '\n')

    print(f'Validated suite: {len(kept_tests)} tests | {tot_kept_ok} passing batches + {tot_kept_sem_err} semantic error tests = {tot_kept_ok + tot_kept_sem_err} kept ({tot_dropped} dropped) -> {args.out}')


def run_target(args):
    """Run validated suite against LexDB TDS and diff against SQL Server oracle."""
    runner = build_runner(os.path.join(args.out, 'tsql_runner'))
    dsn = args.dsn
    if not dsn:
        sys.exit('--dsn is required for --mode target')
    if not wait_up(runner, dsn, args.restart_wait):
        sys.exit('Target server is not answering on ' + dsn)

    for d in ('results', 'tsv', 'diffs', 'quiet'):
        os.makedirs(os.path.join(args.out, d), exist_ok=True)

    tests = read_schedule(args.suite, args.only)
    summary_rows = []
    lexdb_only_errs = []
    missing_errs = []

    for name in tests:
        sql_path = os.path.join(args.suite, 'sql', name + '.sql')
        res_path = os.path.join(args.out, 'results', name + '.out')
        tsv_path = os.path.join(args.out, 'tsv', name + '.tsv')
        exp_out_path = os.path.join(args.oracle_dir, 'expected', name + '.out')
        exp_tsv_path = os.path.join(args.oracle_dir, 'tsv', name + '.tsv')

        t0 = time.monotonic()
        try:
            r = subprocess.run([runner, dsn, sql_path, res_path, tsv_path],
                               capture_output=True, text=True, timeout=args.timeout)
            rc, timed_out = r.returncode, False
        except subprocess.TimeoutExpired:
            rc, timed_out = None, True
        secs = time.monotonic() - t0

        up = wait_up(runner, dsn, args.restart_wait)
        crashed = (rc == 2) or (not up)

        exp_blocks = parse_out_batches(exp_out_path)
        got_blocks = parse_out_batches(res_path)
        exp_tsv = {}
        got_tsv = {}
        if os.path.exists(exp_tsv_path):
            with open(exp_tsv_path, encoding='utf-8') as f:
                for row in csv.DictReader(f, delimiter='\t'):
                    exp_tsv[int(row['batch'])] = row
        if os.path.exists(tsv_path):
            with open(tsv_path, encoding='utf-8') as f:
                for row in csv.DictReader(f, delimiter='\t'):
                    got_tsv[int(row['batch'])] = row

        n_match = n_quiet = n_lexerr = n_misserr = n_errdiff = 0
        quiet_diffs = []
        all_diffs = []

        for bnum in sorted(exp_tsv.keys()):
            er = exp_tsv[bnum]
            gr = got_tsv.get(bnum)
            esql, eout = exp_blocks.get(bnum, ('', ''))
            gsql, gout = got_blocks.get(bnum, ('', ''))
            if not gr:
                n_lexerr += 1
                lexdb_only_errs.append((name, bnum, -1, 'NO RESULT (crash/timeout)', er['sql']))
                continue
            est, gst = er['status'], gr['status']
            if est in ('ok', 'rows') and gst in ('ok', 'rows'):
                e_norm = eout.replace(f"'{args.db}'", "'<DB>'")
                g_norm = gout.replace(f"'{args.target_db}'", "'<DB>'")
                if e_norm == g_norm:
                    n_match += 1
                else:
                    n_quiet += 1
                    hd = f'@@ batch {bnum}: {er["sql"]}\n' + '\n'.join(
                        difflib.unified_diff(e_norm.splitlines(), g_norm.splitlines(),
                                             fromfile='mssql', tofile='lexdb', lineterm='')
                    ) + '\n'
                    quiet_diffs.append(hd)
                    all_diffs.append(hd)
            elif est in ('ok', 'rows') and gst in ('error', 'disconnect'):
                n_lexerr += 1
                lexdb_only_errs.append((name, bnum, gr['err_code'], gr['err_msg'], er['sql']))
                all_diffs.append(f'@@ batch {bnum} LEXDB ERROR ({gr["err_code"]}): {er["sql"]}\n-mssql: {eout[:200]}\n+lexdb: {gout[:200]}\n')
            elif est == 'error' and gst in ('ok', 'rows'):
                n_misserr += 1
                missing_errs.append((name, bnum, er['err_code'], er['err_msg'], er['sql']))
                all_diffs.append(f'@@ batch {bnum} MISSING ERROR (expected {er["err_code"]}): {er["sql"]}\n-mssql: {eout[:200]}\n+lexdb: {gout[:200]}\n')
            elif est == 'error' and gst == 'error':
                if er['err_code'] == gr['err_code']:
                    n_match += 1
                else:
                    n_errdiff += 1
                    all_diffs.append(f'@@ batch {bnum} ERROR CODE DIFF ({er["err_code"]} vs {gr["err_code"]}): {er["sql"]}\n-mssql: {eout[:200]}\n+lexdb: {gout[:200]}\n')
            else:
                n_lexerr += 1

        if quiet_diffs:
            with open(os.path.join(args.out, 'quiet', name + '.diff'), 'w', encoding='utf-8') as f:
                f.write(''.join(quiet_diffs))
        if all_diffs:
            with open(os.path.join(args.out, 'diffs', name + '.diff'), 'w', encoding='utf-8') as f:
                f.write(''.join(all_diffs))

        if timed_out:
            outcome = 'timeout'
        elif crashed:
            outcome = 'crash'
        elif n_quiet == 0 and n_lexerr == 0 and n_misserr == 0:
            outcome = 'pass'
        else:
            outcome = 'fail'

        n_tot = len(exp_tsv)
        summary_rows.append((name, outcome, n_tot, n_match, n_quiet, n_lexerr, n_misserr, n_errdiff, f'{secs:.2f}', 'yes' if up else 'no'))
        print(f'{name:<24} {outcome:<8} tot={n_tot:4d} ok={n_match:4d} quiet={n_quiet:3d} err={n_lexerr:4d} miss={n_misserr:3d}  {secs:.2f}s', flush=True)
        if not up:
            sys.exit(f'Target server did not come back after {name}; stopping')

    with open(os.path.join(args.out, 'results.tsv'), 'w', encoding='utf-8') as f:
        f.write('test\toutcome\ttotal\tmatch\tquiet_diffs\tlexdb_errors\tmissing_errors\terr_code_diffs\tseconds\tserver_up\n')
        for r in summary_rows:
            f.write('\t'.join(str(x) for x in r) + '\n')

    with open(os.path.join(args.out, 'errors.tsv'), 'w', encoding='utf-8') as f:
        f.write('test\tbatch\terr_code\tmessage\tsql\n')
        for r in lexdb_only_errs:
            f.write('\t'.join(str(x) for x in r) + '\n')

    with open(os.path.join(args.out, 'missing_errors.tsv'), 'w', encoding='utf-8') as f:
        f.write('test\tbatch\texp_code\texp_msg\tsql\n')
        for r in missing_errs:
            f.write('\t'.join(str(x) for x in r) + '\n')

    counts = collections.Counter(r[1] for r in summary_rows)
    print('summary:', ', '.join(f'{k} {v}' for k, v in sorted(counts.items())))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--mode', required=True, choices=('oracle', 'filter', 'target'))
    ap.add_argument('--suite', required=True, help='Directory containing sql/ and schedule.txt')
    ap.add_argument('--out', required=True, help='Output directory (outside repo)')
    ap.add_argument('--oracle-dir', help='Oracle baseline directory (for filter and target modes)')
    ap.add_argument('--dsn', help='TDS connection string (defaults to ~/.obo-mssql-dsn in oracle mode)')
    ap.add_argument('--db', default='lexdb_tsql_regress', help='Oracle database name to recreate')
    ap.add_argument('--target-db', default='master', help='Target database name for catalog output normalization')
    ap.add_argument('--timeout', type=int, default=120, help='Seconds per test')
    ap.add_argument('--restart-wait', type=int, default=30, help='Seconds to wait for target restart')
    ap.add_argument('--only', nargs='*', help='Run only these tests (test_setup always first)')
    args = ap.parse_args()

    args.suite = os.path.abspath(os.path.expanduser(args.suite))
    args.out = os.path.abspath(os.path.expanduser(args.out))
    if args.oracle_dir:
        args.oracle_dir = os.path.abspath(os.path.expanduser(args.oracle_dir))

    if args.mode == 'oracle':
        run_oracle(args)
    elif args.mode == 'filter':
        if not args.oracle_dir:
            sys.exit('--oracle-dir is required for --mode filter')
        run_filter(args)
    elif args.mode == 'target':
        if not args.oracle_dir:
            sys.exit('--oracle-dir is required for --mode target')
        run_target(args)


if __name__ == '__main__':
    main()
