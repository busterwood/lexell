#!/usr/bin/env python3
"""Gate test suite for cmd/sqlsh (runs with LXL_CHECK=1 leak checking).

    python3 lexell/cmd/sqlsh_gate.py [--exe PATH]
"""
import json
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
DEFAULT_LXLC = os.path.join(ROOT, "lexell", "compiler", "out", "lxlc")
DEFAULT_EXE = os.path.join(HERE, "out", "sqlsh")


def build_sqlsh(out_path):
    res = subprocess.run(
        [DEFAULT_LXLC, os.path.join(HERE, "sqlsh.lxl"), "-O", "-o", out_path],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    if res.returncode != 0:
        raise RuntimeError(f"build failed:\n{res.stdout}\n{res.stderr}")


def run_sqlsh(exe, args, stdin_text=None, expect_rc=0):
    env = os.environ.copy()
    env["LXL_CHECK"] = "1"
    res = subprocess.run(
        [exe] + args,
        input=stdin_text,
        capture_output=True,
        text=True,
        env=env,
    )
    if res.returncode != expect_rc:
        raise AssertionError(
            f"sqlsh {args} exited {res.returncode} (expected {expect_rc})\n"
            f"stdout:\n{res.stdout}\nstderr:\n{res.stderr}"
        )
    return res.stdout, res.stderr


def run_json(exe, sql, stdin_text=None):
    out, _ = run_sqlsh(exe, ["-F", "json", "-c", sql], stdin_text=stdin_text)
    return json.loads(out)


def main(argv):
    exe = DEFAULT_EXE
    if len(argv) >= 2 and argv[0] == "--exe":
        exe = argv[1]
    elif not os.path.exists(exe):
        build_sqlsh(exe)

    with tempfile.TemporaryDirectory() as tmp:
        # Fixtures
        sub = os.path.join(tmp, "sub")
        os.makedirs(sub)
        csv_path = os.path.join(tmp, "people.csv")
        with open(csv_path, "w") as f:
            f.write("id,name,dept,salary\n1,Alice,eng,120\n2,Bob,sales,90\n3,Carol,eng,150\n")

        json_path = os.path.join(tmp, "depts.json")
        with open(json_path, "w") as f:
            json.dump([{"dept": "eng", "floor": 3}, {"dept": "ops", "floor": 1}], f)

        jsonl_path = os.path.join(tmp, "events.jsonl")
        with open(jsonl_path, "w") as f:
            f.write('{"ts":1,"level":"INFO","msg":"boot"}\n')
            f.write('{"ts":2,"level":"ERROR","msg":"disk full"}\n')
            f.write('{"ts":3,"level":"ERROR","msg":"timeout"}\n')

        log_a = os.path.join(tmp, "a.log")
        with open(log_a, "w") as f:
            f.write("ok line 1\nERROR: bad packet\nok line 2\n")
        log_b = os.path.join(sub, "b.log")
        with open(log_b, "w") as f:
            f.write("WARN: slow\nERROR: retry failed\n")

        # 1. Flexible SELECT placement (Option A)
        r_classic = run_json(exe, f"SELECT name, salary FROM read_csv('{csv_path}') WHERE dept = 'eng' ORDER BY salary::int DESC")
        assert r_classic == [{"name": "Carol", "salary": "150"}, {"name": "Alice", "salary": "120"}], r_classic

        # SELECT omitted -> SELECT *
        r_star = run_json(exe, f"FROM read_csv('{csv_path}') WHERE id = '2'")
        assert r_star == [{"id": "2", "name": "Bob", "dept": "sales", "salary": "90"}], r_star

        # SELECT in the middle + Option A alias visibility in WHERE and ORDER BY
        r_mid = run_json(
            exe,
            f"FROM read_csv('{csv_path}') SELECT name, salary::int * 2 AS doubled WHERE doubled >= 240 ORDER BY doubled DESC",
        )
        assert r_mid == [{"name": "Carol", "doubled": 300}, {"name": "Alice", "doubled": 240}], r_mid

        # SELECT at the very end, sorting by a column NOT in SELECT
        r_end = run_json(
            exe,
            f"FROM read_csv('{csv_path}') WHERE dept = 'eng' ORDER BY salary::int DESC LIMIT 1 SELECT name",
        )
        assert r_end == [{"name": "Carol"}], r_end

        # SELECT after GROUP BY / HAVING
        r_grp = run_json(
            exe,
            f"FROM read_csv('{csv_path}') GROUP BY dept HAVING count(*) > 1 SELECT dept, count(*) AS n, sum(salary::int) AS total",
        )
        assert r_grp == [{"dept": "eng", "n": 2, "total": 270}], r_grp

        # Duplicate SELECT / WHERE must error cleanly
        run_sqlsh(exe, ["-c", f"SELECT name FROM read_csv('{csv_path}') SELECT id"], expect_rc=1)
        run_sqlsh(exe, ["-c", f"FROM read_csv('{csv_path}') WHERE id='1' WHERE dept='eng'"], expect_rc=1)

        # 2. CTEs (WITH & WITH RECURSIVE) + LET session variable
        r_cte = run_json(
            exe,
            f"""
            WITH eng AS (
                FROM read_csv('{csv_path}') WHERE dept = 'eng' SELECT name, salary::int AS sal
            ),
            tot AS (
                FROM eng SELECT sum(sal) AS s
            )
            FROM eng CROSS JOIN tot
            SELECT eng.name, round(100.0 * eng.sal / tot.s, 1) AS pct
            ORDER BY pct DESC
            """,
        )
        assert r_cte == [{"name": "Carol", "pct": 55.6}, {"name": "Alice", "pct": 44.4}], r_cte

        r_rec = run_json(
            exe,
            """
            WITH RECURSIVE nums AS (
                SELECT 1 AS n
                UNION ALL
                FROM nums WHERE n < 4 SELECT n + 1 AS n
            )
            FROM nums SELECT n ORDER BY n
            """,
        )
        assert r_rec == [{"n": 1}, {"n": 2}, {"n": 3}, {"n": 4}], r_rec

        r_let = run_json(
            exe,
            f"LET eng = FROM read_csv('{csv_path}') WHERE dept = 'eng' SELECT name; FROM eng ORDER BY name",
        )
        assert r_let == [{"name": "Alice"}, {"name": "Carol"}], r_let

        # 3. Joins & lateral table functions
        r_join = run_json(
            exe,
            f"""
            FROM read_csv('{csv_path}') p
            LEFT JOIN read_json('{json_path}') d ON p.dept = d.dept
            ORDER BY p.id::int
            SELECT p.name, d.floor
            """,
        )
        assert r_join == [
            {"name": "Alice", "floor": 3},
            {"name": "Bob", "floor": None},
            {"name": "Carol", "floor": 3},
        ], r_join

        r_lat = run_json(
            exe,
            f"""
            FROM ls('{tmp}') f
            JOIN lines(f.path) l ON true
            WHERE f.name = 'a.log' AND l.line ~ '^ERROR:'
            SELECT f.name, l.line_no, l.line
            """,
        )
        assert r_lat == [{"name": "a.log", "line_no": 2, "line": "ERROR: bad packet"}], r_lat

        # 4. Filesystem, grep, jsonl, text
        r_files = run_json(exe, f"FROM files('{tmp}') WHERE ext = 'log' ORDER BY name SELECT name, basename(path) AS b")
        assert r_files == [{"name": "a.log", "b": "a.log"}, {"name": "b.log", "b": "b.log"}], r_files

        r_files_d1 = run_json(exe, f"FROM files('{tmp}', 1) WHERE ext = 'log' SELECT name")
        assert r_files_d1 == [{"name": "a.log"}], r_files_d1

        r_grep = run_json(exe, f"FROM grep('{tmp}/**/*.log', 'ERROR:') ORDER BY line_no SELECT basename(path) AS file, line_no, line")
        assert len(r_grep) == 2 and {x["file"] for x in r_grep} == {"a.log", "b.log"}, r_grep

        r_jsonl = run_json(exe, f"FROM read_jsonl('{jsonl_path}') WHERE level = 'ERROR' ORDER BY ts SELECT ts, msg")
        assert r_jsonl == [{"ts": 2, "msg": "disk full"}, {"ts": 3, "msg": "timeout"}], r_jsonl

        # 5. Linux /proc & sys tables
        my_pid = os.getpid()
        r_procs = run_json(exe, "FROM proc.processes WHERE pid = 1 OR pid > 0 LIMIT 3 SELECT pid, comm")
        assert len(r_procs) >= 1 and "comm" in r_procs[0], r_procs

        r_mem = run_json(exe, "FROM proc.meminfo WHERE key = 'MemTotal' SELECT key, kb > 0 AS ok")
        assert r_mem == [{"key": "MemTotal", "ok": True}], r_mem

        r_cpu = run_json(exe, "FROM proc.cpu_stat WHERE cpu = 'cpu' SELECT cpu, idle >= 0 AS ok")
        assert r_cpu == [{"cpu": "cpu", "ok": True}], r_cpu

        r_load = run_json(exe, "FROM proc.loadavg SELECT one >= 0 AS ok, entities >= 1 AS ents")
        assert r_load == [{"ok": True, "ents": True}], r_load

        r_mnt = run_json(exe, "FROM proc.mounts WHERE mountpoint = '/' LIMIT 1 SELECT mountpoint, fstype")
        assert len(r_mnt) == 1 and r_mnt[0]["mountpoint"] == "/", r_mnt

        r_sock = run_json(exe, "FROM proc.sockets LIMIT 5 SELECT proto, state")
        assert isinstance(r_sock, list), r_sock

        r_usr = run_json(exe, "FROM sys.users WHERE uid = 0 SELECT username, uid")
        assert r_usr == [{"username": "root", "uid": 0}], r_usr

        r_of = run_json(exe, f"FROM proc.open_files({my_pid}) WHERE fd >= 0 LIMIT 2 SELECT pid, fd, kind")
        assert isinstance(r_of, list), r_of

        # 6. Shell exec, stdin pipe, script file, SQL via stdin, output formats
        r_exec = run_json(exe, "FROM exec('printf \"x\\ny\\n\"') SELECT line_no, line")
        assert r_exec == [{"line_no": 1, "line": "x"}, {"line_no": 2, "line": "y"}], r_exec

        r_stdin = run_json(exe, "FROM stdin() WHERE line ~ '^b' SELECT line_no, line", stdin_text="alpha\nbeta\ngamma\n")
        assert r_stdin == [{"line_no": 2, "line": "beta"}], r_stdin

        out_pipe, _ = run_sqlsh(exe, ["-F", "csv", "-H"], stdin_text="SELECT 40 + 2 AS ans;\n")
        assert out_pipe.strip() == "42", repr(out_pipe)

        script_path = os.path.join(tmp, "q.sql")
        with open(script_path, "w") as f:
            f.write("-- comment; ignored\nSELECT 'ok;semi' AS val;\n")
        out_f = run_json(exe, open(script_path).read())
        assert out_f == [{"val": "ok;semi"}], out_f
        out_ff, _ = run_sqlsh(exe, ["-F", "jsonl", "-f", script_path])
        assert json.loads(out_ff.strip()) == {"val": "ok;semi"}, out_ff

        # 7. Expressions, scalar functions, aggregates, DISTINCT, UNION, errors
        r_expr = run_json(
            exe,
            """
            SELECT
                coalesce(NULL, 'fallback') AS c1,
                nullif(5, 5) IS NULL AS c2,
                split_part('a:b:c', ':', 2) AS sp,
                regexp_extract('pid=42', 'pid=(\\d+)', 1)::int AS rx,
                json_get('{"a":{"b":99}}', 'a', 'b') AS jg,
                human_bytes(1536) AS hb,
                CASE WHEN 2 BETWEEN 1 AND 3 THEN 'yes' ELSE 'no' END AS bw,
                'Hello' ILIKE 'h%' AS lk
            """,
        )
        assert r_expr == [{
            "c1": "fallback",
            "c2": True,
            "sp": "b",
            "rx": 42,
            "jg": 99,
            "hb": "1.5 KiB",
            "bw": "yes",
            "lk": True,
        }], r_expr

        r_agg = run_json(
            exe,
            f"""
            FROM read_csv('{csv_path}')
            SELECT count(DISTINCT dept) AS depts, string_agg(name, ',') AS names
            """,
        )
        assert r_agg == [{"depts": 2, "names": "Alice,Bob,Carol"}], r_agg

        r_uni = run_json(
            exe,
            "SELECT 1 AS n UNION SELECT 1 AS n UNION SELECT 2 AS n ORDER BY n",
        )
        assert r_uni == [{"n": 1}, {"n": 2}], r_uni

        # Division by zero returns clean error, not crash
        _, err_div = run_sqlsh(exe, ["-c", "SELECT 1 / 0"], expect_rc=1)
        assert "division by zero" in err_div, err_div

        # 8. Context-aware autocomplete unit test (via sqlsh_complete module)
        comp_test = os.path.join(HERE, "_tmp_complete_test.lxl")
        comp_exe = os.path.join(tmp, "comp_test")
        with open(comp_test, "w") as f:
            f.write(
                f'''import "collections"
import "./sqlsh_complete"

fn check(ok: bool, msg: &str) {{
    if !ok {{ panic(msg) }}
}}

fn main() {{
    var vars = newFastMap[str, []str]()
    vars.put("my_procs", ["pid", "custom_col"])

    // Table completion after FROM
    let r1 = sqlsh_complete.completeInput("FROM proces", 11, &vars)
    check(r1.insertText == "processes ", "FROM proces -> " + r1.insertText)

    // Schema-qualified table completion
    let r2 = sqlsh_complete.completeInput("FROM proc.mem", 13, &vars)
    check(r2.insertText == "proc.meminfo ", "proc.mem -> " + r2.insertText)

    // Column completion inferred from FROM processes
    let r3 = sqlsh_complete.completeInput("FROM processes WHERE rss_", 25, &vars)
    check(r3.insertText == "rss_bytes ", "WHERE rss_ -> " + r3.insertText)

    // Alias-qualified column completion
    let r4 = sqlsh_complete.completeInput("FROM processes p JOIN open_files(p.pid) fd ON true WHERE p.cmdl", 63, &vars)
    check(r4.insertText == "p.cmdline ", "p.cmdl -> " + r4.insertText)

    // Multi-line column completion
    let r5 = sqlsh_complete.completeInput("FROM processes\\nWHERE thr", 24, &vars)
    check(r5.insertText == "threads ", "multiline WHERE thr -> " + r5.insertText)

    // Path completion inside single-quoted string
    let r6 = sqlsh_complete.completeInput("FROM read_csv('{tmp}/peo", {len("FROM read_csv('") + len(tmp) + 4}, &vars)
    check(r6.insertText == "{tmp}/people.csv", "quoted path -> " + r6.insertText)

    // REPL backslash command and format completion
    let r7 = sqlsh_complete.completeInput("\\\\for", 4, &vars)
    check(r7.insertText == "\\\\format ", "\\\\for -> " + r7.insertText)
    let r8 = sqlsh_complete.completeInput("\\\\format jso", 11, &vars)
    check(r8.insertText == "json", "\\\\format jso -> " + r8.insertText)

    // Session LET var completion
    let r9 = sqlsh_complete.completeInput("FROM my_p", 9, &vars)
    check(r9.insertText == "my_procs ", "LET var -> " + r9.insertText)
    let r10 = sqlsh_complete.completeInput("FROM my_procs WHERE cust", 24, &vars)
    check(r10.insertText == "custom_col ", "LET col -> " + r10.insertText)

    println("complete_ok")
}}
'''
            )
        try:
            bres = subprocess.run(
                [DEFAULT_LXLC, comp_test, "-o", comp_exe],
                cwd=ROOT, capture_output=True, text=True,
            )
            if bres.returncode != 0:
                raise RuntimeError(f"complete test compile failed:\n{bres.stdout}\n{bres.stderr}")
            env = os.environ.copy()
            env["LXL_CHECK"] = "1"
            rres = subprocess.run([comp_exe], capture_output=True, text=True, env=env)
            if rres.returncode != 0 or rres.stdout.strip() != "complete_ok":
                raise AssertionError(f"complete test failed ({rres.returncode}):\n{rres.stdout}\n{rres.stderr}")
        finally:
            if os.path.exists(comp_test):
                os.remove(comp_test)

    print("sqlsh_gate: all tests passed (with LXL_CHECK=1)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
