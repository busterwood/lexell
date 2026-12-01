#!/usr/bin/env python3
"""Runs PostgreSQL's own regression suite against a lexdb PostgreSQL door, one test at a time.

The suite is PostgreSQL's src/test/regress (its sql/, expected/ and data/ directories) with the order of
parallel_schedule, run serially so every test sees the objects the earlier ones made, as the parallel groups
are designed to allow. The first test (test_setup) creates the `regression` database; the rest run with
pg_regress --use-existing, so the database carries over from test to test.

For each test the runner records one outcome:
  pass     output identical to PostgreSQL's expected/ file
  fail     output differs (diff kept in diffs/<test>.diff)
  crash    the server did not answer after the test, or the connection was lost during it
  timeout  the test ran longer than --timeout seconds

and writes:
  results.tsv   test, outcome, diff lines, quiet hunks, seconds, server up after
  errors.tsv    test, message: each ERROR lexdb printed where PostgreSQL's expected output has no such error
  quiet/<test>.diff  the quiet hunks: output that differs where neither side has an ERROR, WARNING, NOTICE, DETAIL,
                HINT or CONTEXT line, so a wrong value, a missing or extra row, or different formatting, with no error to
                show for it (the error counts cannot see these)

lexdb is expected to be run under a restart-on-exit loop (a crash ends the process); the runner waits up to
--restart-wait seconds for the server to answer again before the next test, so a crash costs one test only.

    python3 lexell/tests/lexdb/pg_regress/run.py --pg-src ~/Work/postgres \
        --port 55501 --out ~/Work/lexdb-bench/pgreg/suite
"""
import argparse
import os
import re
import subprocess
import sys
import time

PG_REGRESS = '/usr/lib/postgresql/pgxs/src/test/regress/pg_regress'
PSQL = '/usr/bin/psql'


def schedule_tests(path):
    """Test names in parallel_schedule order (groups flattened)."""
    names = []
    with open(path, encoding='utf-8') as f:
        for line in f:
            m = re.match(r'^test:\s*(.*)$', line.strip())
            if m:
                names.extend(m.group(1).split())
    return names


def server_up(conn):
    r = subprocess.run([PSQL, conn, '-X', '-At', '-c', 'select 1'], capture_output=True, text=True)
    return r.returncode == 0


def wait_up(conn, seconds):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if server_up(conn):
            return True
        time.sleep(0.5)
    return False


def run_test(args, name, first):
    cmd = [PG_REGRESS, '--inputdir=' + args.pg_src_regress, '--outputdir=' + args.out,
           '--bindir=' + args.bindir, '--host=127.0.0.1', '--port=' + str(args.port),
           '--user=' + args.user, '--dbname=regression']
    if not first:
        cmd.append('--use-existing')
    cmd.append(name)
    t0 = time.monotonic()
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=args.timeout)
        rc, timed_out = r.returncode, False
    except subprocess.TimeoutExpired:
        rc, timed_out = None, True
    secs = time.monotonic() - t0
    diff_path = os.path.join(args.out, 'regression.diffs')
    diff = ''
    if os.path.exists(diff_path):
        with open(diff_path, encoding='utf-8', errors='replace') as f:
            diff = f.read()
        os.replace(diff_path, os.path.join(args.out, 'diffs', name + '.diff'))
    return rc, timed_out, secs


def result_text(args, name):
    p = os.path.join(args.out, 'results', name + '.out')
    if not os.path.exists(p):
        return ''
    with open(p, encoding='utf-8', errors='replace') as f:
        return f.read()


def expected_text(args, name):
    with open(os.path.join(args.pg_src_regress, 'expected', name + '.out'), encoding='utf-8', errors='replace') as f:
        return f.read()


ERROR_RE = re.compile(r'^(ERROR:.*)$')


def lexdb_only_errors(args, name):
    """ERROR lines in the actual output that the expected output does not have, in order."""
    import difflib
    exp = expected_text(args, name).splitlines()
    got = result_text(args, name).splitlines()
    out = []
    for line in difflib.unified_diff(exp, got, lineterm='', n=0):
        if line.startswith('+') and not line.startswith('+++'):
            m = ERROR_RE.match(line[1:])
            if m:
                out.append(m.group(1))
    return out


MSG_PREFIXES = ('ERROR:', 'WARNING:', 'NOTICE:', 'DETAIL:', 'HINT:', 'CONTEXT:', 'LINE ', 'INFO:',
                'server closed the connection', 'connection to server was lost')


def quiet_hunks(args, name):
    """The differing stretches of output where neither side has a message line: wrong or missing values."""
    import difflib
    exp = expected_text(args, name).splitlines()
    got = result_text(args, name).splitlines()
    out = []
    sm = difflib.SequenceMatcher(None, exp, got, autojunk=False)
    for tag, i1, i2, j1, j2 in sm.get_opcodes():
        if tag == 'equal':
            continue
        a, b = exp[i1:i2], got[j1:j2]
        if any(l.lstrip().startswith(MSG_PREFIXES) or l.strip() == '^' or l.rstrip().endswith('^') for l in a + b):
            continue
        out.append('@@ expected %d-%d, lexdb %d-%d\n' % (i1 + 1, i2, j1 + 1, j2) +
                   ''.join('-' + l + '\n' for l in a) + ''.join('+' + l + '\n' for l in b))
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--pg-src', required=True, help='PostgreSQL source tree (its src/test/regress is used)')
    ap.add_argument('--port', type=int, required=True, help='lexdb PostgreSQL door port on 127.0.0.1')
    ap.add_argument('--user', default='postgres')
    ap.add_argument('--bindir', default='/usr/bin', help='directory of psql')
    ap.add_argument('--out', required=True, help='output directory (outside the repository)')
    ap.add_argument('--timeout', type=int, default=300, help='seconds per test')
    ap.add_argument('--restart-wait', type=int, default=30, help='seconds to wait for the server after a crash')
    ap.add_argument('--only', nargs='*', help='run just these tests (test_setup is always run first)')
    args = ap.parse_args()

    args.pg_src_regress = os.path.join(os.path.expanduser(args.pg_src), 'src', 'test', 'regress')
    args.out = os.path.abspath(os.path.expanduser(args.out))
    for d in ('results', 'diffs', 'quiet'):
        os.makedirs(os.path.join(args.out, d), exist_ok=True)
    conn = 'host=127.0.0.1 port=%d user=%s dbname=postgres' % (args.port, args.user)

    tests = schedule_tests(os.path.join(args.pg_src_regress, 'parallel_schedule'))
    if args.only:
        tests = ['test_setup'] + [t for t in args.only if t != 'test_setup']
    if not wait_up(conn, args.restart_wait):
        sys.exit('lexdb is not answering on port %d' % args.port)

    rows, errs = [], []
    first = True
    for name in tests:
        rc, timed_out, secs = run_test(args, name, first)
        if timed_out:
            outcome = 'timeout'
        else:
            text = result_text(args, name)
            if 'server closed the connection unexpectedly' in text or 'connection to server was lost' in text \
                    or 'Connection refused' in text:
                outcome = 'crash'
            elif rc == 0:
                outcome = 'pass'
            else:
                outcome = 'fail'
        up = wait_up(conn, args.restart_wait)
        if not up:
            outcome = 'crash' if outcome != 'timeout' else outcome
            sys.exit('lexdb did not come back after %s; stopping (see the server log)' % name)
        ndiff = 0
        dpath = os.path.join(args.out, 'diffs', name + '.diff')
        if os.path.exists(dpath):
            with open(dpath, encoding='utf-8', errors='replace') as f:
                ndiff = sum(1 for l in f if l[:1] in '+-' and not l.startswith(('+++', '---')))
        quiet = quiet_hunks(args, name) if outcome == 'fail' else []
        if quiet:
            with open(os.path.join(args.out, 'quiet', name + '.diff'), 'w', encoding='utf-8') as f:
                f.write(''.join(quiet))
        rows.append((name, outcome, ndiff, len(quiet), '%.2f' % secs, 'yes' if up else 'no'))
        for m in lexdb_only_errors(args, name):
            errs.append((name, m))
        print('%-28s %-8s %6d %4d  %.2fs' % (name, outcome, ndiff, len(quiet), secs), flush=True)
        first = False

    with open(os.path.join(args.out, 'results.tsv'), 'w', encoding='utf-8') as f:
        f.write('test\toutcome\tdiff_lines\tquiet_hunks\tseconds\tserver_up_after\n')
        for r in rows:
            f.write('\t'.join(str(x) for x in r) + '\n')
    with open(os.path.join(args.out, 'errors.tsv'), 'w', encoding='utf-8') as f:
        f.write('test\tmessage\n')
        for t, m in errs:
            f.write('%s\t%s\n' % (t, m))
    counts = {}
    for r in rows:
        counts[r[1]] = counts.get(r[1], 0) + 1
    print('summary:', ', '.join('%s %d' % (k, v) for k, v in sorted(counts.items())))


if __name__ == '__main__':
    main()
