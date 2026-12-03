#!/usr/bin/env python3
r"""Gate test for cmd/psql.lxl across PostgreSQL, SQL Server (TDS), and Oracle (TNS).

    python3 lexell/cmd/psql_gate.py [--c] [-k PATTERN]

Builds lexell/cmd/lexdb.lxl and lexell/cmd/psql.lxl (native, or through C with
--c), launches a single lexdb server with PostgreSQL, TDS (--tds), and Oracle
TNS (--tns) endpoints, and verifies CLI options, SQL lexing/interpolation,
formatting modes, backslash commands, introspection (\d, \dt, \l, ...), \c
cross-dialect switching, and LXL_CHECK=1 leak-freedom across all three targets.
"""
import argparse
import os
import random
import socket
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
LXLC = os.path.join(ROOT, 'lexell', 'compiler', 'out', 'lxlc')


def free_port():
    while True:
        p = random.randrange(22000, 32000)
        s = socket.socket()
        try:
            s.bind(('127.0.0.1', p))
            return p
        except OSError:
            pass
        finally:
            s.close()


def wait_port(port, proc):
    end = time.time() + 30
    while time.time() < end:
        if proc.poll() is not None:
            return False
        try:
            socket.create_connection(('127.0.0.1', port), 0.2).close()
            return True
        except OSError:
            time.sleep(0.05)
    return False


def build(src, out, through_c=False, opt=False):
    cmd = [LXLC, src, '--c' if through_c else '--native']
    if opt:
        cmd.append('-O')
    cmd += ['-o', out]
    p = subprocess.run(cmd, capture_output=True, text=True)
    if p.returncode != 0:
        raise SystemExit('build failed for %s:\n%s%s' % (src, p.stdout, p.stderr))


def run_psql(exe, args, stdin='', env_extra=None):
    env = dict(os.environ, LXL_CHECK='1')
    if env_extra:
        env.update(env_extra)
    p = subprocess.run([exe] + args, input=stdin, capture_output=True, text=True, env=env, timeout=15)
    return p.returncode, p.stdout, p.stderr


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument('--c', action='store_true', help='build psql through the C backend')
    ap.add_argument('-k', default=None, help='only run checks whose name contains this')
    a = ap.parse_args(argv)

    with tempfile.TemporaryDirectory(prefix='psqlgate_') as tmp:
        lexdb_bin = os.path.join(tmp, 'lexdb')
        psql_bin = os.path.join(tmp, 'psql')
        build(os.path.join(HERE, 'lexdb.lxl'), lexdb_bin, through_c=False, opt=True)
        build(os.path.join(HERE, 'psql.lxl'), psql_bin, through_c=a.c, opt=False)

        pg_port = free_port()
        tds_port = free_port()
        tns_port = free_port()
        while tds_port == pg_port:
            tds_port = free_port()
        while tns_port in (pg_port, tds_port):
            tns_port = free_port()

        data_dir = os.path.join(tmp, 'data')
        os.makedirs(data_dir)
        srv = subprocess.Popen(
            [
                lexdb_bin,
                data_dir,
                f'127.0.0.1:{pg_port}',
                '--tds', f'127.0.0.1:{tds_port}',
                '--tns', f'127.0.0.1:{tns_port}',
                '--unsafe-no-sync',
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            for port in (pg_port, tds_port, tns_port):
                if not wait_port(port, srv):
                    so, se = srv.communicate(timeout=5)
                    raise SystemExit(f'lexdb failed to listen on {port}:\n{so}\n{se}')

            pg_base = ['-h', '127.0.0.1', '-p', str(pg_port), '-U', 'me', '-d', 'lexdb', '-X']
            pg_uri = f'postgresql://me@127.0.0.1:{pg_port}/lexdb'
            tds_base = ['--target=sqlserver', '-h', '127.0.0.1', '-p', str(tds_port), '-U', 'sa', '-d', 'master', '-X']
            tds_uri = f'sqlserver://sa:x@127.0.0.1:{tds_port}/master?Encrypt=no'
            tds_dsn = f'Server=127.0.0.1,{tds_port};UID=sa;PWD=x;Encrypt=no'
            tns_base = ['--target=oracle', '-h', '127.0.0.1', '-p', str(tns_port), '-U', 'scott', '-d', 'lexdb', '-X']
            tns_uri = f'oracle://scott:scott@127.0.0.1:{tns_port}/lexdb'
            tns_dsn = f'User Id=scott;Password=scott;Data Source=127.0.0.1:{tns_port}/lexdb'

            script_inc = os.path.join(tmp, 'inc.sql')
            script_rel = os.path.join(tmp, 'sub_inc.sql')
            with open(script_rel, 'w') as f:
                f.write("SELECT 77 AS rel_ok;\n")
            with open(script_inc, 'w') as f:
                f.write("\\ir sub_inc.sql\n")

            out_file = os.path.join(tmp, 'out.txt')
            g_file = os.path.join(tmp, 'g_out.txt')

            results = []

            def check(name, fn):
                if a.k and a.k not in name:
                    return
                try:
                    fn()
                    results.append((name, True, ''))
                except AssertionError as e:
                    results.append((name, False, str(e)))
                except Exception as e:
                    results.append((name, False, repr(e)))

            def assert_eq(got, want, msg=''):
                if got != want:
                    raise AssertionError(f'{msg}\n  want: {want!r}\n  got:  {got!r}')

            def assert_in(sub, text, msg=''):
                if sub not in text:
                    raise AssertionError(f'{msg}\n  missing: {sub!r}\n  in:      {text!r}')

            # --- CLI & errors ---
            def test_cli():
                rc, so, se = run_psql(psql_bin, ['--version'])
                assert_eq(rc, 0)
                assert_in('psql (Lexell)', so)
                rc, so, se = run_psql(psql_bin, ['--help'])
                assert_eq(rc, 0)
                assert_in('--target=TARGET', so)
                rc, so, se = run_psql(psql_bin, ['--target=nosuch'])
                assert_eq(rc, 1)
                rc, so, se = run_psql(psql_bin, ['-h', '127.0.0.1', '-p', '1', '-U', 'me', '-d', 'lexdb', '-c', 'SELECT 1'])
                assert_eq(rc, 2)
                assert_in('error:', se)

            check('cli', test_cli)

            # --- PostgreSQL tests ---
            def test_pg_basic():
                rc, so, se = run_psql(psql_bin, pg_base + ['-c', 'SELECT 1 AS a, \'hello\' AS b'])
                assert_eq(rc, 0, se)
                assert_eq(se, '', 'stderr')
                assert_in(' a |   b  ', so)
                assert_in('---+-------', so)
                assert_in(' 1 | hello', so)
                assert_in('(1 row)', so)

                # URI connection + unaligned + tuples-only
                rc, so, se = run_psql(psql_bin, [pg_uri, '-At', '-c', 'SELECT 42, \'hi\''])
                assert_eq(rc, 0, se)
                assert_eq(so, '42|hi\n')

            check('pg_basic', test_pg_basic)

            def test_pg_formats():
                # CSV
                rc, so, se = run_psql(psql_bin, pg_base + ['--csv', '-c', 'SELECT 1 AS id, \'a,b "c"\' AS txt'])
                assert_eq(rc, 0, se)
                assert_eq(so, 'id,txt\n1,"a,b ""c"""\n')

                # HTML
                rc, so, se = run_psql(psql_bin, pg_base + ['-H', '-c', 'SELECT 1 AS n, \'<ok>&\' AS s'])
                assert_eq(rc, 0, se)
                assert_in('<table border="1">', so)
                assert_in('<td align="right">1</td>', so)
                assert_in('&lt;ok&gt;&amp;', so)

                # Expanded (\x)
                rc, so, se = run_psql(psql_bin, pg_base + ['-x', '-c', 'SELECT 10 AS num, \'alpha\' AS name'])
                assert_eq(rc, 0, se)
                assert_in('-[ RECORD 1 ]', so)
                assert_in(' num  | 10', so)
                assert_in(' name | alpha', so)

                # Unicode border=2 + null display + multiline cell
                sql = "\\pset border 2\n\\pset linestyle unicode\n\\pset null (null)\nSELECT 'line1\nline2' AS msg, NULL::text AS n;\n"
                rc, so, se = run_psql(psql_bin, pg_base + ['-q'], stdin=sql)
                assert_eq(rc, 0, se)
                assert_eq(se, '', 'stderr')
                assert_in('┌', so)
                assert_in('│ line1+│ (null) │', so)
                assert_in('│ line2 │        │', so)
                assert_in('└', so)

            check('pg_formats', test_pg_formats)

            def test_pg_lexer_vars_meta():
                sql = (
                    "/* block; comment */\n"
                    "-- line comment; ignored\n"
                    "\\set tbl items_pg\n"
                    "\\set label \"hello'world\"\n"
                    "CREATE TABLE :tbl (id int, name text, price numeric(10,2), raw bytea);\n"
                    "INSERT INTO :tbl VALUES (1, :'label', 12.50, '\\xdeadbeef'::bytea);\n"
                    "INSERT INTO :tbl VALUES (2, $$dollar;semi$$, 99.00, NULL);\n"
                    "SELECT id, name, price, raw FROM :\"tbl\" ORDER BY id;\n"
                    "SELECT id AS got_id, name AS got_name FROM :tbl WHERE id = 1 \\gset row_\n"
                    "\\echo got :row_got_id :row_got_name\n"
                    "SELECT 9 AS gx_col \\gx\n"
                    f"SELECT 88 AS to_g \\g {g_file}\n"
                    f"\\o {out_file}\n"
                    "\\qecho redirected\n"
                    "\\o\n"
                    f"\\i {script_inc}\n"
                )
                rc, so, se = run_psql(psql_bin, pg_base + ['-q'], stdin=sql)
                assert_eq(rc, 0, se)
                assert_eq(se, '', 'stderr')
                assert_in("hello'world", so)
                assert_in('dollar;semi', so)
                assert_in('\\xdeadbeef', so)
                assert_in("got 1 hello'world", so)
                assert_in('-[ RECORD 1 ]', so)
                assert_in(' gx_col | 9', so)
                assert_in(' 77', so)
                with open(g_file) as f:
                    assert_in(' to_g\n', f.read())
                with open(out_file) as f:
                    assert_eq(f.read(), 'redirected\n')

                # Unicode display width alignment + \timing
                rc, so, se = run_psql(psql_bin, pg_base + ['-q'], stdin="\\timing\nSELECT '日本' AS cjk, 1 AS n;\n")
                assert_eq(rc, 0, se)
                assert_eq(se, '', 'stderr')
                assert_in(' cjk  | n\n', so)
                assert_in('------+---', so)
                assert_in(' 日本 | 1', so)
                assert_in('Time: ', so)

            check('pg_lexer_vars_meta', test_pg_lexer_vars_meta)

            def test_pg_introspect_and_tx():
                rc, so, se = run_psql(psql_bin, pg_base + ['-c', 'CREATE INDEX ix_items_pg ON items_pg(id)', '-c', '\\dt', '-c', '\\dt+ items_*', '-c', '\\di+', '-c', '\\d+ items_pg', '-c', '\\l+', '-c', '\\conninfo'])
                assert_eq(rc, 0, se)
                assert_eq(se, '', 'stderr')
                assert_in('items_pg', so)
                assert_in('ix_items_pg', so)
                assert_in('bytes', so)
                assert_in('Column', so)
                assert_in('Storage', so)
                assert_in('Size', so)
                assert_in('PostgreSQL', so)

                # ON_ERROR_STOP + single transaction rollback
                rc, so, se = run_psql(
                    psql_bin,
                    pg_base + ['-1', '-v', 'ON_ERROR_STOP=1'],
                    stdin="INSERT INTO items_pg VALUES (99, 'tmp', 1.00, NULL);\nSELECT * FROM no_such_table_xyz;\n",
                )
                assert_eq(rc, 3)
                assert_in('ERROR:', se)
                # Row 99 must have been rolled back
                rc, so, se = run_psql(psql_bin, pg_base + ['-At', '-c', 'SELECT count(*) FROM items_pg WHERE id = 99'])
                assert_eq(rc, 0, se)
                assert_eq(se, '', 'stderr')
                assert_eq(so.strip(), '0')

            check('pg_introspect_and_tx', test_pg_introspect_and_tx)

            def test_pg_advanced_cmds():
                # \gexec, \gdesc, \getenv, \if/\elif/\else/\endif, \o |cmd, \g |cmd, status vars
                sql = (
                    "\\getenv ev PSQL_GATE_ENV\n"
                    "\\if :{?ev}\n"
                    "  \\echo env_is :ev\n"
                    "\\else\n"
                    "  \\echo env_missing\n"
                    "\\endif\n"
                    "\\getenv missing_v PSQL_NO_SUCH_ENV_XYZ\n"
                    "\\if !:{?missing_v}\n"
                    "  \\echo missing_ok\n"
                    "\\endif\n"
                    "\\set branch 2\n"
                    "\\if :branch = 1\n"
                    "  SELECT 'bad1' AS x;\n"
                    "\\elif :branch = 2\n"
                    "  \\if true\n"
                    "    SELECT 'nested_ok' AS x;\n"
                    "  \\endif\n"
                    "\\else\n"
                    "  SELECT 'bad3' AS x;\n"
                    "\\endif\n"
                    "SELECT id, name AS label FROM items_pg \\gdesc\n"
                    "SELECT 'SELECT ' || id::text || ' AS dyn;' FROM items_pg ORDER BY id \\gexec\n"
                    "SELECT 'pipe_g' AS p \\g |tr a-z A-Z\n"
                    "\\o |tr a-z A-Z\n"
                    "SELECT 'pipe_o' AS p;\n"
                    "\\o\n"
                    "SELECT id FROM items_pg;\n"
                    "\\echo rc=:ROW_COUNT err=:ERROR state=:SQLSTATE\n"
                )
                rc, so, se = run_psql(psql_bin, pg_base + ['-q'], stdin=sql, env_extra={'PSQL_GATE_ENV': 'hello_env'})
                assert_eq(rc, 0, se)
                assert_eq(se, '', 'stderr')
                assert_in('env_is hello_env', so)
                assert_in('missing_ok', so)
                assert_in('nested_ok', so)
                assert_eq('bad1' in so or 'bad3' in so, False, 'inactive branch ran')
                assert_in(' Column\n--------\n id\n label', so)
                assert_in(' dyn\n-----\n   1\n', so)
                assert_in('   2\n', so)
                assert_in('PIPE_G', so)
                assert_in('PIPE_O', so)
                assert_in('rc=2 err=false state=00000', so)

                # DuckDB-style bar(x, min, max[, width]) in SQL + client-side \gbar and \pset bar
                bar_sql = (
                    "SELECT id, bar(price, 0, 100, 10) AS chart FROM items_pg ORDER BY id;\n"
                    "SELECT length(bar(5, 0, 10)) AS half_w, length(bar(10, 0, 10)) AS full_w, bar(NULL, 0, 10, 10) AS nbar;\n"
                    "SELECT name, price FROM items_pg ORDER BY id \\gbar price 10\n"
                    "\\pset bar 8\n"
                    "SELECT id, price FROM items_pg ORDER BY id;\n"
                    "\\pset bar off\n"
                )
                rc, so, se = run_psql(psql_bin, pg_base + ['-q'], stdin=bar_sql)
                assert_eq(rc, 0, se)
                assert_eq(se, '', 'stderr')
                assert_in('█▎', so)
                assert_in('█████████▉', so)
                assert_in('40 |     80', so)
                assert_in('████████', so)
                assert_in('  1 | 12.50 | █\n', so)

            check('pg_advanced_cmds', test_pg_advanced_cmds)

            # --- SQL Server (TDS) tests ---
            def test_mssql():
                # 1) CLI flags + --target=sqlserver
                sql = (
                    "CREATE TABLE items_ms (id int, name nvarchar(40), amount decimal(10,2), raw varbinary(16));\n"
                    "INSERT INTO items_ms VALUES (1, N'alice', 12.50, 0xCAFE);\n"
                    "INSERT INTO items_ms VALUES (2, NULL, 99.00, NULL);\n"
                    "SELECT id, name, amount, raw FROM items_ms ORDER BY id;\n"
                )
                rc, so, se = run_psql(psql_bin, tds_base, stdin=sql)
                assert_eq(rc, 0, se)
                assert_in('CREATE TABLE', so)
                assert_in('INSERT 0 1', so)
                assert_in('alice', so)
                assert_in('12.50', so)
                assert_in('\\xcafe', so)
                assert_in('(2 rows)', so)

                # 2) Auto-detected sqlserver:// URI and ADO.NET DSN, plus --csv and \x
                rc, so, se = run_psql(psql_bin, [tds_uri, '--csv', '-c', 'SELECT id, name FROM items_ms ORDER BY id'])
                assert_eq(rc, 0, se)
                assert_eq(so, 'id,name\n1,alice\n2,\n')

                rc, so, se = run_psql(psql_bin, [tds_dsn, '-x', '-c', 'SELECT id, name FROM items_ms WHERE id = 1'])
                assert_eq(rc, 0, se)
                assert_in('-[ RECORD 1 ]', so)
                assert_in(' name | alice', so)

                # 3) SQL Server introspection (\dt, \dt+, \di+, \d+, \l+, \dn, \du, \conninfo) & size views
                rc, so, se = run_psql(psql_bin, [tds_uri, '-c', 'CREATE INDEX ix_items_ms ON items_ms(id)', '-c', '\\dt', '-c', '\\dt+ items_*', '-c', '\\di+', '-c', '\\d+ items_ms', '-c', '\\l+', '-c', '\\conninfo'])
                assert_eq(rc, 0, se)
                assert_eq(se, '', 'stderr')
                assert_in('items_ms', so)
                assert_in('ix_items_ms', so)
                assert_in('Size', so)
                assert_in('Rows', so)
                assert_in('kB', so)
                assert_in('Column', so)
                assert_in('Created', so)
                assert_in('SQL Server', so)

                rc, so, se = run_psql(
                    psql_bin,
                    [tds_uri, '-At'],
                    stdin=(
                        "SELECT p.rows, a.total_pages, s.row_count, s.used_page_count "
                        "FROM sys.tables t "
                        "JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0, 1) "
                        "JOIN sys.allocation_units a ON a.container_id = p.hobt_id "
                        "JOIN sys.dm_db_partition_stats s ON s.partition_id = p.partition_id "
                        "WHERE t.name = N'items_ms';\n"
                    ),
                )
                assert_eq(rc, 0, se)
                assert_eq(se, '', 'stderr')
                assert_in('2|1|2|1', so)

                rc, so, se = run_psql(psql_bin, [tds_uri, '-At'], stdin="SELECT 'SELECT 123 AS ms_dyn;' \\gexec\n")
                assert_eq(rc, 0, se)
                assert_in('123\n', so)

                # SQL bar() and client-side \gbar over TDS
                rc, so, se = run_psql(
                    psql_bin,
                    [tds_uri],
                    stdin="SELECT id, bar(amount, 0, 100, 10) AS chart FROM items_ms ORDER BY id;\nSELECT name, amount FROM items_ms WHERE name IS NOT NULL \\gbar 8\n",
                )
                assert_eq(rc, 0, se)
                assert_eq(se, '', 'stderr')
                assert_in('█▎', so)
                assert_in('█████████▉', so)
                assert_in('████████', so)

            check('sqlserver_tds', test_mssql)

            # --- Oracle (TNS) tests ---
            def test_oracle():
                sql = (
                    "CREATE TABLE items_ora (id NUMBER(10), name VARCHAR2(40), amount NUMBER(10,2), raw RAW(16));\n"
                    "INSERT INTO items_ora VALUES (1, 'bob', 12.50, HEXTORAW('BEEF'));\n"
                    "INSERT INTO items_ora VALUES (2, NULL, 99.00, NULL);\n"
                    "SELECT id, name, amount, raw FROM items_ora ORDER BY id;\n"
                )
                rc, so, se = run_psql(psql_bin, tns_base, stdin=sql, env_extra={'ORACLE_PASSWORD': 'scott'})
                assert_eq(rc, 0, se)
                assert_in('CREATE TABLE', so)
                assert_in('INSERT 0 1', so)
                assert_in('bob', so)
                assert_in('\\xbeef', so)
                assert_in('(2 rows)', so)

                # Auto-detected oracle:// URI and ODP.NET DSN, plus -At and PL/SQL '/' terminator
                rc, so, se = run_psql(psql_bin, [tns_uri, '-At', '-c', 'SELECT id, name FROM items_ora ORDER BY id'])
                assert_eq(rc, 0, se)
                assert_eq(so, '1|bob\n2|\n')

                plsql = "BEGIN\n  INSERT INTO items_ora VALUES (3, 'plsql', 5.00, NULL);\nEND;\n/\nSELECT count(*) AS cnt FROM items_ora;\n"
                rc, so, se = run_psql(psql_bin, [tns_dsn, '-At'], stdin=plsql)
                assert_eq(rc, 0, se)
                assert_in('3\n', so)

                # Oracle introspection (\dt, \dt+, \di+, \d+, \l, \dn, \du, \conninfo) & size views
                rc, so, se = run_psql(psql_bin, [tns_uri, '-c', 'CREATE INDEX ix_items_ora ON items_ora(id)', '-c', '\\dt', '-c', '\\dt+ items_*', '-c', '\\di+', '-c', '\\d+ items_ora', '-c', '\\l', '-c', '\\conninfo'])
                assert_eq(rc, 0, se)
                assert_eq(se, '', 'stderr')
                assert_in('ITEMS_ORA', so.upper())
                assert_in('IX_ITEMS_ORA', so.upper())
                assert_in('Size', so)
                assert_in('4096 bytes', so)
                assert_in('Blocks', so)
                assert_in('Status', so)
                assert_in('Bytes', so)
                assert_in('Oracle', so)

                rc, so, se = run_psql(
                    psql_bin,
                    [tns_uri, '-At'],
                    stdin=(
                        "SELECT t.num_rows, t.blocks, s.bytes, s.blocks FROM user_tables t "
                        "JOIN user_segments s ON s.segment_name = t.table_name AND s.segment_type = 'TABLE' "
                        "WHERE t.table_name = 'ITEMS_ORA';\n"
                        "SELECT i.num_rows, i.leaf_blocks, s.bytes FROM user_indexes i "
                        "JOIN dba_segments s ON s.segment_name = i.index_name AND s.segment_type = 'INDEX' "
                        "WHERE i.index_name = 'IX_ITEMS_ORA';\n"
                    ),
                )
                assert_eq(rc, 0, se)
                assert_eq(se, '', 'stderr')
                assert_in('3|1|4096|1', so)
                assert_in('3|1|4096', so)

                rc, so, se = run_psql(psql_bin, [tns_uri, '-At'], stdin="SELECT 'SELECT 456 AS ora_dyn FROM DUAL;' FROM DUAL \\gexec\n")
                assert_eq(rc, 0, se)
                assert_in('456\n', so)

                # SQL bar() and client-side \gbar over TNS
                rc, so, se = run_psql(
                    psql_bin,
                    [tns_uri],
                    stdin="SELECT id, bar(amount, 0, 100, 10) AS chart FROM items_ora ORDER BY id;\nSELECT id, amount FROM items_ora ORDER BY id \\gbar amount 8\n",
                )
                assert_eq(rc, 0, se)
                assert_eq(se, '', 'stderr')
                assert_in('█▎', so)
                assert_in('█████████▉', so)
                assert_in('▌', so)
                assert_in('████████', so)

            check('oracle_tns', test_oracle)

            # --- Cross-dialect \c switching in one session ---
            def test_cross_db_connect():
                script = (
                    "\\conninfo\n"
                    "SELECT 'from_pg' AS src;\n"
                    f"\\c {tds_uri}\n"
                    "\\conninfo\n"
                    "SELECT 'from_mssql' AS src;\n"
                    f"\\c {tns_uri}\n"
                    "\\conninfo\n"
                    "SELECT 'from_oracle' AS src FROM DUAL;\n"
                )
                rc, so, se = run_psql(psql_bin, pg_base, stdin=script)
                assert_eq(rc, 0, se)
                assert_eq(se, '', 'stderr')
                assert_in('PostgreSQL', so)
                assert_in('from_pg', so)
                assert_in('SQL Server', so)
                assert_in('from_mssql', so)
                assert_in('Oracle', so)
                assert_in('from_oracle', so)

            check('cross_db_connect', test_cross_db_connect)

            # --- Read-only mode (--read-only, \ro, READ_ONLY) across all three dialects ---
            def test_read_only_mode():
                # 1. Postgres: SELECT allowed; INSERT / DELETE / \gexec blocked; \ro off unlocks; \ro locks again
                rc, so, se = run_psql(
                    psql_bin,
                    pg_base + ['--read-only'],
                    stdin=(
                        "\\conninfo\n"
                        "\\ro off\n"
                        "CREATE TABLE ro_pg (id int, val text);\n"
                        "INSERT INTO ro_pg VALUES (1, 'init');\n"
                        "\\ro on\n"
                        "SELECT COUNT(*) AS cnt FROM ro_pg;\n"
                        "DELETE FROM ro_pg;\n"
                        "SELECT 'DROP TABLE ro_pg;' \\gexec\n"
                        "\\ro off\n"
                        "INSERT INTO ro_pg VALUES (99, 'ro_ok');\n"
                        "\\ro\n"
                        "DELETE FROM ro_pg WHERE id = 99;\n"
                    ),
                )
                assert_eq(rc, 0, se)
                assert_in('read-only', so)
                assert_in('Read-only mode is off.', so)
                assert_in('Read-only mode is on.', so)
                assert_in('CREATE TABLE', so)
                assert_in('INSERT 0 1', so)
                assert_in('connection is read-only: blocked DELETE statement', se)
                assert_in('connection is read-only: blocked DROP statement', se)

                # Confirm row 99 survived the blocked DELETE, then clean table up with READ_ONLY=off
                rc, so, se = run_psql(
                    psql_bin,
                    pg_base + ['--read-only', '-v', 'ON_ERROR_STOP=1'],
                    stdin="SELECT COUNT(*) AS c FROM ro_pg;\n\\set READ_ONLY off\nDROP TABLE ro_pg;\n",
                )
                assert_eq(rc, 0, se)
                assert_in('2', so)

                # 2. --read-only + ON_ERROR_STOP exits non-zero cleanly when mutation attempted
                rc, so, se = run_psql(
                    psql_bin,
                    pg_base + ['--read-only', '-v', 'ON_ERROR_STOP=1', '-c', 'DROP TABLE nonexistent'],
                )
                assert_eq(rc, 3, f'expected exit code 3 on ON_ERROR_STOP read-only block, got {rc}')
                assert_in('blocked DROP statement', se)

                # 3. SQL Server TDS & Oracle TNS read-only checks
                rc, so, se = run_psql(
                    psql_bin,
                    [tds_uri, '--read-only'],
                    stdin="SELECT 1 AS ok;\nSELECT * INTO #ro_tmp FROM (SELECT 1 AS x) q;\n",
                )
                assert_eq(rc, 0, se)
                assert_in('connection is read-only: blocked SELECT INTO statement', se)

                rc, so, se = run_psql(
                    psql_bin,
                    [tns_uri, '-v', 'READ_ONLY=on'],
                    stdin="SELECT 1 AS ok FROM DUAL;\nBEGIN INSERT INTO items_ora VALUES (88, 'bad', 1); END;\n/\n",
                )
                assert_eq(rc, 0, se)
                assert_in('connection is read-only: blocked BEGIN (PL/SQL) statement', se)

            check('read_only_mode', test_read_only_mode)

            passed = sum(1 for _, ok, _ in results if ok)
            failed = sum(1 for _, ok, _ in results if not ok)
            for name, ok, err in results:
                if not ok:
                    print(f'FAIL {name}: {err}')
            print(f'{passed} passed, {failed} failed')
            return 1 if failed else 0
        finally:
            srv.terminate()
            try:
                srv.wait(timeout=5)
            except subprocess.TimeoutExpired:
                srv.kill()


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
