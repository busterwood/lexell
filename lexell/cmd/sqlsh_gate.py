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

        # 8. Full SQL/JSON support (operators, predicates, SQL:2016/2023 functions, JSON_TABLE, TVFs, aggregates)
        orders_json = os.path.join(tmp, "orders.json")
        with open(orders_json, "w") as f:
            json.dump(
                {
                    "store": "west",
                    "orders": [
                        {
                            "id": 101,
                            "customer": {"name": "Alice", "vip": True},
                            "tags": ["rush", "gift"],
                            "items": [
                                {"sku": "A1", "qty": 2},
                                {"sku": "B2", "qty": 5},
                            ],
                        },
                        {
                            "id": 102,
                            "customer": {"name": "Bob", "vip": False},
                            "tags": ["standard"],
                            "items": [{"sku": "C3", "qty": 1}],
                        },
                    ],
                },
                f,
            )

        r_jops = run_json(
            exe,
            """
            SELECT
                ('{"a":{"b":[10,20,30]}}'::jsonb -> 'a' -> 'b' ->> 1) AS arrow_txt,
                ('{"a":{"b":[10,20,30]}}'::jsonb #>> '{a,b,2}') AS hash_path,
                ('{"a":1,"b":{"c":2}}'::jsonb @> '{"b":{"c":2}}') AS contains_ok,
                ('{"a":1,"b":2}'::jsonb ? 'b') AS has_key_ok,
                ('{"k":1}' IS JSON OBJECT) AS is_obj,
                ('[1,2]' IS JSON ARRAY) AS is_arr,
                ('"hi"' IS JSON SCALAR) AS is_sca,
                ('not json' IS NOT JSON) AS not_json,
                ('{"a":1,"a":2}' IS JSON WITH UNIQUE KEYS) AS dup_keys
            """,
        )
        assert r_jops == [{
            "arrow_txt": "20",
            "hash_path": "30",
            "contains_ok": True,
            "has_key_ok": True,
            "is_obj": True,
            "is_arr": True,
            "is_sca": True,
            "not_json": True,
            "dup_keys": False,
        }], r_jops

        r_jsql = run_json(
            exe,
            """
            SELECT
                JSON_VALUE('{"x":42,"y":"ok"}', '$.x' RETURNING int) AS jv_int,
                JSON_VALUE('{"x":10}', '$.missing' DEFAULT -1 ON EMPTY) AS jv_def,
                JSON_QUERY('{"a":[1,2]}', '$.a') AS jq_arr,
                JSON_QUERY('{"a":7}', '$.a' WITH WRAPPER) AS jq_wrap,
                JSON_QUERY('{"a":"hi"}', '$.a' OMIT QUOTES) AS jq_omit,
                JSON_EXISTS('{"items":[1,5,9]}', '$.items[*] ? (@ > $min)' PASSING 7 AS min) AS je_yes,
                JSON_EXISTS('{"items":[1,5,9]}', '$.items[*] ? (@ > $min)' PASSING 20 AS min) AS je_no,
                JSON_OBJECT('a': 1, 'b': NULL ABSENT ON NULL) AS jobj,
                JSON_ARRAY(1, NULL, 'z' ABSENT ON NULL) AS jarr
            """,
        )
        assert len(r_jsql) == 1, r_jsql
        row_jsql = r_jsql[0]
        assert row_jsql["jv_int"] == 42, row_jsql
        assert row_jsql["jv_def"] == -1, row_jsql
        assert json.loads(row_jsql["jq_arr"]) == [1, 2], row_jsql
        assert json.loads(row_jsql["jq_wrap"]) == [7], row_jsql
        assert row_jsql["jq_omit"] == "hi", row_jsql
        assert row_jsql["je_yes"] is True and row_jsql["je_no"] is False, row_jsql
        assert json.loads(row_jsql["jobj"]) == {"a": 1}, row_jsql
        assert json.loads(row_jsql["jarr"]) == [1, "z"], row_jsql

        r_jtab = run_json(
            exe,
            f"""
            FROM read_text('{orders_json}') f
            JOIN JSON_TABLE(
                f.content, '$.orders[*]'
                COLUMNS (
                    ord FOR ORDINALITY,
                    order_id int PATH '$.id',
                    cust_name text PATH '$.customer.name',
                    is_vip bool PATH '$.customer.vip',
                    tags_json text FORMAT JSON PATH '$.tags',
                    has_rush bool EXISTS PATH '$.tags[*] ? (@ == "rush")',
                    NESTED PATH '$.items[*]' COLUMNS (
                        item_ord FOR ORDINALITY,
                        sku text PATH '$.sku',
                        qty int PATH '$.qty'
                    )
                )
            ) t ON true
            SELECT t.ord, t.order_id, t.cust_name, t.is_vip, t.has_rush, t.item_ord, t.sku, t.qty
            ORDER BY t.order_id, t.item_ord
            """,
        )
        assert r_jtab == [
            {"ord": 1, "order_id": 101, "cust_name": "Alice", "is_vip": True, "has_rush": True, "item_ord": 1, "sku": "A1", "qty": 2},
            {"ord": 1, "order_id": 101, "cust_name": "Alice", "is_vip": True, "has_rush": True, "item_ord": 2, "sku": "B2", "qty": 5},
            {"ord": 2, "order_id": 102, "cust_name": "Bob", "is_vip": False, "has_rush": False, "item_ord": 1, "sku": "C3", "qty": 1},
        ], r_jtab

        r_each = run_json(
            exe,
            """
            FROM json_each_text('{"x":1,"y":2}')
            SELECT string_agg(key || '=' || value, ',') AS each_res
            """,
        )
        assert r_each == [{"each_res": "x=1,y=2"}], r_each

        r_keys = run_json(
            exe,
            """
            FROM json_object_keys('{"b":1,"a":2}') AS t
            SELECT string_agg(t.key, ',') AS keys_res
            """,
        )
        assert r_keys == [{"keys_res": "b,a"}], r_keys

        r_elems = run_json(
            exe,
            """
            FROM json_array_elements_text('["red","green","blue"]') AS el
            SELECT count(*) AS n, string_agg(el.value, '|') AS vals
            """,
        )
        assert r_elems == [{"n": 3, "vals": "red|green|blue"}], r_elems

        r_pq = run_json(
            exe,
            """
            FROM jsonb_path_query('{"v":[3,10,15]}', '$.v[*] ? (@ >= 10)')
            SELECT count(*) AS pq_cnt
            """,
        )
        assert r_pq == [{"pq_cnt": 2}], r_pq

        r_jscalar = run_json(
            exe,
            """
            SELECT
                json_typeof('[1,2]') AS jt,
                json_array_length('[10,20,30]') AS jlen,
                json_strip_nulls('{"a":1,"b":null}') AS jstrip,
                jsonb_set('{"a":{"b":1}}', '{a,b}', '99'::jsonb) AS jset,
                jsonb_path_exists('{"a":5}', '$.a ? (@ == 5)') AS jpe,
                jsonb_path_query_first('{"a":[4,5]}', '$.a[1]') AS jpqf
            """,
        )
        assert len(r_jscalar) == 1, r_jscalar
        row_jtvf = r_jscalar[0]
        assert row_jtvf["jt"] == "array", row_jtvf
        assert row_jtvf["jlen"] == 3, row_jtvf
        assert json.loads(row_jtvf["jstrip"]) == {"a": 1}, row_jtvf
        assert json.loads(row_jtvf["jset"]) == {"a": {"b": 99}}, row_jtvf
        assert row_jtvf["jpe"] is True, row_jtvf
        assert row_jtvf["jpqf"] == "5", row_jtvf

        r_jagg = run_json(
            exe,
            f"""
            WITH sorted AS (
                FROM read_csv('{csv_path}')
                ORDER BY name
                SELECT dept, name, salary
            )
            FROM sorted
            GROUP BY dept
            ORDER BY dept
            SELECT dept, json_agg(name) AS members, json_object_agg(name, salary::int) AS sal_map
            """,
        )
        assert len(r_jagg) == 2, r_jagg
        assert r_jagg[0]["dept"] == "eng", r_jagg
        assert json.loads(r_jagg[0]["members"]) == ["Alice", "Carol"], r_jagg
        assert json.loads(r_jagg[0]["sal_map"]) == {"Alice": 120, "Carol": 150}, r_jagg
        assert r_jagg[1]["dept"] == "sales", r_jagg
        assert json.loads(r_jagg[1]["members"]) == ["Bob"], r_jagg

        # 9. Streaming early termination & Top-K heap
        # 9a. Infinite exec stream terminates cleanly at OFFSET + LIMIT
        r_exec_inf = run_json(
            exe,
            "FROM exec('yes tick') OFFSET 2 LIMIT 3 SELECT line_no, line",
        )
        assert r_exec_inf == [
            {"line_no": 3, "line": "tick"},
            {"line_no": 4, "line": "tick"},
            {"line_no": 5, "line": "tick"},
        ], r_exec_inf

        # 9b. Infinite piped stdin stream stops immediately once LIMIT is met
        yes_proc = subprocess.Popen(
            ["yes", "stream_ok"],
            stdout=subprocess.PIPE,
            text=False,
        )
        try:
            env_st = os.environ.copy()
            env_st["LXL_CHECK"] = "1"
            s_res = subprocess.run(
                [exe, "-F", "json", "-c", "FROM stdin() OFFSET 4 LIMIT 3 SELECT line_no, line"],
                stdin=yes_proc.stdout,
                capture_output=True,
                text=True,
                timeout=5,
                env=env_st,
            )
            yes_proc.stdout.close()
        finally:
            yes_proc.terminate()
            yes_proc.wait(timeout=5)
        assert s_res.returncode == 0, s_res.stderr
        r_stdin_inf = json.loads(s_res.stdout)
        assert r_stdin_inf == [
            {"line_no": 5, "line": "stream_ok"},
            {"line_no": 6, "line": "stream_ok"},
            {"line_no": 7, "line": "stream_ok"},
        ], r_stdin_inf

        # 9c. WHERE + LIMIT on files() must not truncate raw walk before WHERE filters
        stream_dir = os.path.join(tmp, "stream_tree")
        os.makedirs(stream_dir, exist_ok=True)
        for idx in range(6):
            with open(os.path.join(stream_dir, f"00_{idx}.ign"), "w") as f:
                f.write("ignore me\n")
        for idx in range(3):
            with open(os.path.join(stream_dir, f"zz_{idx}.hit"), "w") as f:
                f.write(f"alpha {idx}\nMATCH_KEY k={10 - idx}\nomega\n")
        r_f_filt = run_json(
            exe,
            f"FROM files('{stream_dir}') WHERE ext = 'hit' ORDER BY name LIMIT 2 SELECT name",
        )
        assert r_f_filt == [{"name": "zz_0.hit"}, {"name": "zz_1.hit"}], r_f_filt

        # 9d. Streaming grep with WHERE + OFFSET + LIMIT, plus Top-K ORDER BY ... LIMIT N stability on ties
        r_g_lim = run_json(
            exe,
            f"FROM grep('{stream_dir}/**/*.hit', 'MATCH_KEY') WHERE line ~ 'k=' OFFSET 1 LIMIT 2 SELECT line_no, line",
        )
        assert len(r_g_lim) == 2 and all(r["line_no"] == 2 for r in r_g_lim), r_g_lim

        tie_log = os.path.join(tmp, "ties.log")
        with open(tie_log, "w") as f:
            f.write("prio=2 tag=first\nprio=1 tag=low\nprio=2 tag=second\nprio=3 tag=top\nprio=2 tag=third\n")
        r_topk = run_json(
            exe,
            f"""
            FROM lines('{tie_log}')
            SELECT line_no,
                   regexp_extract(line, 'prio=(\\d+)', 1)::int AS prio,
                   regexp_extract(line, 'tag=(\\w+)', 1) AS tag
            ORDER BY prio DESC
            OFFSET 1
            LIMIT 3
            """,
        )
        assert r_topk == [
            {"line_no": 1, "prio": 2, "tag": "first"},
            {"line_no": 3, "prio": 2, "tag": "second"},
            {"line_no": 5, "prio": 2, "tag": "third"},
        ], r_topk

        # 10. Context-aware autocomplete unit test (via sqlsh_complete module)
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
    let r6env = sqlsh_complete.completeInput("FROM files('$SQLSH_TEST_DIR/peo", 32, &vars)
    check(r6env.insertText == "$SQLSH_TEST_DIR/people.csv", "env quoted path -> " + r6env.insertText)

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

    // SQL/JSON & TUI REPL completion
    let r11 = sqlsh_complete.completeInput("SELECT JSON_VAL", 15, &vars)
    check(r11.insertText == "JSON_VALUE(", "JSON_VAL -> " + r11.insertText)
    let r12 = sqlsh_complete.completeInput("FROM JSON_TAB", 13, &vars)
    check(r12.insertText == "JSON_TABLE(", "FROM JSON_TAB -> " + r12.insertText)
    let r13 = sqlsh_complete.completeInput("\\\\tu", 3, &vars)
    check(r13.insertText == "\\\\tui", "\\\\tu -> " + r13.insertText)
    let r14 = sqlsh_complete.completeInput("SELECT row_num", 14, &vars)
    check(r14.insertText == "row_number(", "row_num -> " + r14.insertText)
    let r15 = sqlsh_complete.completeInput("FROM generate_s", 15, &vars)
    check(r15.insertText == "generate_series(", "FROM generate_s -> " + r15.insertText)
    let r16 = sqlsh_complete.completeInput("FROM depts d CROSS JOIN LAT", 27, &vars)
    check(r16.insertText == "LATERAL ", "CROSS JOIN LAT -> " + r16.insertText)
    let r17 = sqlsh_complete.completeInput("FROM processes p JOIN LATERAL processes q WHERE q.cmdl", 54, &vars)
    check(r17.insertText == "q.cmdline ", "JOIN LATERAL q.cmdl -> " + r17.insertText)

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
            env["SQLSH_TEST_DIR"] = tmp
            rres = subprocess.run([comp_exe], capture_output=True, text=True, env=env)
            if rres.returncode != 0 or rres.stdout.strip() != "complete_ok":
                raise AssertionError(f"complete test failed ({rres.returncode}):\n{rres.stdout}\n{rres.stderr}")
        finally:
            if os.path.exists(comp_test):
                os.remove(comp_test)

        # 11. Full-screen TUI offscreen test (via sqlsh_tui module) & --help / --help-llm check
        help_out, _ = run_sqlsh(exe, ["--help"])
        assert "--tui" in help_out and "--help-full" in help_out and "--help-llm" in help_out, help_out
        full_help_out, _ = run_sqlsh(exe, ["--help-llm"])
        for needle in ["proc.processes", "proc.watch_processes", "fs.watch", "MATCH_RECOGNIZE", "read_csv", "sparkline", "QUALIFY"]:
            assert needle in full_help_out, f"missing {needle!r} in --help-llm"

        tui_test = os.path.join(HERE, "_tmp_tui_test.lxl")
        tui_exe = os.path.join(tmp, "tui_test")
        tui_csv = os.path.join(tmp, "tui_export.csv")
        with open(tui_test, "w") as f:
            f.write(
                f'''import "strings"
import "task"
import "term"
import "tui"
import "tui_tea" as tea
import "./sqlsh_exec"
import "./sqlsh_tui"

fn check(ok: bool, msg: &str) {{
    if !ok {{ panic(msg) }}
}}

fn k(s: &str): tea.Event[sqlsh_tui.TuiMsg] {{
    return tea.Event.Input(term.Input.Press(term.parseKey(s).unwrap()))
}}

fn send(app: mut &sqlsh_tui.SqlshTui, s: &str): tea.Cmd[sqlsh_tui.TuiMsg] {{
    return app.update(k(s))
}}

fn sendDrop(app: mut &sqlsh_tui.SqlshTui, s: &str) {{
    let _c = app.update(k(s))
}}

fn typeStr(app: mut &sqlsh_tui.SqlshTui, txt: &str) {{
    for i in 0..len(txt) {{
        let ch = txt[i]
        let key = term.Key{{code: term.Code.Char, ch: int(ch), mods: 0}}
        let _c = app.update(tea.Event.Input(term.Input.Press(key)))
    }}
}}

fn main() {{
    let sess = sqlsh_exec.newSession()
    let sh = task.shared(sess)
    let initSql = "SELECT 2 AS id, '{{\\\"user\\\":\\\"Bob\\\"}}' AS meta UNION SELECT 1 AS id, '{{\\\"user\\\":\\\"Alice\\\"}}' AS meta ORDER BY id"
    var app = sqlsh_tui.newApp(tui.defaultTheme(true), sh.share(), &initSql, 110, 32, 1000)
    var scr = tui.newScreen(110, 32)

    // Initial render with Grid focused and JSON rows loaded
    app.draw(mut &scr)
    let d0 = scr.dumpText()
    check(strings.contains(&d0, "sqlsh"), "header missing")
    check(strings.contains(&d0, "[GRID]"), "grid focus missing")
    check(strings.contains(&d0, "Sources"), "sidebar missing")
    check(strings.contains(&d0, "Alice"), "row 1 missing")
    check(strings.contains(&d0, "Bob"), "row 2 missing")

    // Mouse-resize column 0 by dragging its '│' divider +6 columns, verify '┃' drag guide and persistence on re-run
    let origW0 = app.colWidths[0]
    let sepX = 30 + origW0
    let _mp = app.update(tea.Event.Input(term.Input.Mouse(term.Mouse{{kind: term.MouseKind.Press, button: 0, x: sepX, y: 6, mods: 0}})))
    let _md = app.update(tea.Event.Input(term.Input.Mouse(term.Mouse{{kind: term.MouseKind.Drag, button: 0, x: sepX + 6, y: 6, mods: 0}})))
    check(app.colWidths[0] == origW0 + 6, "mouse drag did not resize col 0")
    app.draw(mut &scr)
    check(strings.contains(&scr.dumpText(), "┃"), "active resize guide missing while dragging")
    let _mr = app.update(tea.Event.Input(term.Input.Mouse(term.Mouse{{kind: term.MouseKind.Release, button: 0, x: sepX + 6, y: 6, mods: 0}})))
    app.draw(mut &scr)
    check(!strings.contains(&scr.dumpText(), "┃"), "resize guide lingered after release")
    // Re-run preserves user column width
    sendDrop(mut &app, "r")
    check(app.colWidths[0] == origW0 + 6, "custom col width was lost on re-run")
    // Double-click column divider auto-fits back to natural width
    app.draw(mut &scr)
    let sepX2 = 30 + app.colWidths[0]
    let _dc1 = app.update(tea.Event.Input(term.Input.Mouse(term.Mouse{{kind: term.MouseKind.Press, button: 0, x: sepX2, y: 6, mods: 0}})))
    let _dr1 = app.update(tea.Event.Input(term.Input.Mouse(term.Mouse{{kind: term.MouseKind.Release, button: 0, x: sepX2, y: 6, mods: 0}})))
    let _dc2 = app.update(tea.Event.Input(term.Input.Mouse(term.Mouse{{kind: term.MouseKind.Press, button: 0, x: sepX2, y: 6, mods: 0}})))
    let _dr2 = app.update(tea.Event.Input(term.Input.Mouse(term.Mouse{{kind: term.MouseKind.Release, button: 0, x: sepX2, y: 6, mods: 0}})))
    check(app.colWidths[0] == origW0, "double-click divider did not auto-fit col 0")
    // Keyboard resize '[' / ']' / '='
    sendDrop(mut &app, "]")
    check(app.colWidths[0] == origW0 + 2, "']' did not widen col 0")
    sendDrop(mut &app, "=")
    check(app.colWidths[0] == origW0, "'=' did not auto-fit col 0")

    // Inspect cell (JSON pretty-print) via 'v', then close via Escape
    sendDrop(mut &app, "v")
    app.draw(mut &scr)
    let dInsp = scr.dumpText()
    check(strings.contains(&dInsp, "Row 1"), "inspect title missing")
    check(strings.contains(&dInsp, "\\"user\\""), "inspect pretty JSON missing")
    sendDrop(mut &app, "escape")

    // Copy cell to clipboard ('c')
    let copyCmd = send(mut &app, "c")
    let isClip = match copyCmd {{
        tea.Cmd.Clipboard(_) {{ true }}
        else {{ false }}
    }}
    check(isClip, "expected Cmd.Clipboard on c")

    // Reverse sort on id ('S') -> Bob (id=2) moves to row 0
    sendDrop(mut &app, "S")
    check(len(app.viewRows) == 2 && app.viewRows[0] == 1, "reverse sort failed")

    // Filter ('f' + "Alice" + Enter) -> 1 row
    sendDrop(mut &app, "f")
    typeStr(mut &app, "Alice")
    sendDrop(mut &app, "enter")
    check(len(app.viewRows) == 1, "filter failed")

    // Export visible filtered row to CSV ('e' + path + Enter)
    sendDrop(mut &app, "e")
    for _bi in 0..16 {{ sendDrop(mut &app, "backspace") }}
    typeStr(mut &app, "{tui_csv}")
    sendDrop(mut &app, "enter")
    app.draw(mut &scr)
    check(strings.contains(&scr.dumpText(), "Exported 1 row"), "export status missing")

    // Toggle Help ('?') then close ('escape')
    sendDrop(mut &app, "?")
    app.draw(mut &scr)
    check(strings.contains(&scr.dumpText(), "Keybindings"), "help dialog missing")
    sendDrop(mut &app, "escape")

    // Focus Editor ('i'), type LET statement, verify session LET persists via shared handle
    sendDrop(mut &app, "i")
    sendDrop(mut &app, "ctrl+c")
    typeStr(mut &app, "LET my_tbl = SELECT 42 AS answer")
    sendDrop(mut &app, "enter")
    app.draw(mut &scr)
    check(strings.contains(&scr.dumpText(), "my_tbl"), "LET var missing in sidebar")

    // Test Tab autocomplete inside Editor ("FROM proces" -> "FROM processes ")
    sendDrop(mut &app, "ctrl+c")
    typeStr(mut &app, "FROM proces")
    sendDrop(mut &app, "tab")
    check(strings.contains(&app.editor.shown(), "processes"), "TUI tab completion failed: " + app.editor.shown())

    // Run parking queries (exec pipe I/O + volatile watch_loadavg + LET) in TUI without parking inside Shared.with
    let execSql = "LET t_exec = FROM exec('echo tui_exec_ok'); FROM t_exec"
    var appExec = sqlsh_tui.newApp(tui.defaultTheme(true), sh.share(), &execSql, 110, 32, 1000)
    appExec.draw(mut &scr)
    let dExec = scr.dumpText()
    check(strings.contains(&dExec, "tui_exec_ok"), "TUI exec query failed: " + dExec)

    let watchSql = "FROM watch_loadavg(0.01, 2) SELECT sample_no"
    var appWatch = sqlsh_tui.newApp(tui.defaultTheme(true), sh.share(), &watchSql, 110, 32, 1000)
    appWatch.draw(mut &scr)
    let dWatch = scr.dumpText()
    check(strings.contains(&dWatch, "2 row(s)"), "TUI watch_loadavg failed: " + dWatch)

    // Verify LET variable survived out of TUI back into Shared[Session]
    var hasLet = false
    sh.with(fn(s: mut &sqlsh_exec.Session) {{
        hasLet = s.vars.has("t_exec")
    }}, here())
    check(hasLet, "TUI LET variable was not persisted back to session")

    // F1 Help modal wraps long lines cleanly without truncating
    sendDrop(mut &app, "f1")
    var scrHelp = tui.newScreen(90, 32)
    app.draw(mut &scrHelp)
    let dHelp = scrHelp.dumpText()
    check(strings.contains(&dHelp, "Ctrl+Q quit"), "Help Global end missing: " + dHelp)
    check(strings.contains(&dHelp, "Ctrl+R") && strings.contains(&dHelp, "history"), "Help Editor end missing: " + dHelp)
    check(strings.contains(&dHelp, "auto-fit") && strings.contains(&dHelp, "A refresh"), "Help Grid end missing: " + dHelp)
    check(strings.contains(&dHelp, "LIMIT 100"), "Help Sources end missing: " + dHelp)
    sendDrop(mut &app, "esc")

    // Quit ('ctrl+q') returns Cmd.Quit
    let qCmd = send(mut &app, "ctrl+q")
    let isQuit = match qCmd {{
        tea.Cmd.Quit(_) {{ true }}
        else {{ false }}
    }}
    check(isQuit, "expected Cmd.Quit on ctrl+q")

    println("tui_ok")
}}
'''
            )
        try:
            bres = subprocess.run(
                [DEFAULT_LXLC, tui_test, "-o", tui_exe],
                cwd=ROOT, capture_output=True, text=True,
            )
            if bres.returncode != 0:
                raise RuntimeError(f"tui test compile failed:\n{bres.stdout}\n{bres.stderr}")
            env = os.environ.copy()
            env["LXL_CHECK"] = "1"
            rres = subprocess.run([tui_exe], capture_output=True, text=True, env=env)
            if rres.returncode != 0 or rres.stdout.strip() != "tui_ok":
                raise AssertionError(f"tui test failed ({rres.returncode}):\n{rres.stdout}\n{rres.stderr}")
            with open(tui_csv) as f:
                csv_content = f.read()
            assert "Alice" in csv_content and "Bob" not in csv_content, csv_content
        finally:
            if os.path.exists(tui_test):
                os.remove(tui_test)

        # 12. Analytical SQL features (Windows, WINDOW, QUALIFY, FILTER, ROLLUP/CUBE/GROUPING SETS, GROUP BY ALL, DISTINCT ON, INTERSECT/EXCEPT, generate_series)
        # 12a. Streaming generate_series (huge range stops early, plus descending step)
        r_gs = run_json(exe, "FROM generate_series(1, 1000000000) OFFSET 2 LIMIT 3 SELECT value")
        assert r_gs == [{"value": 3}, {"value": 4}, {"value": 5}], r_gs
        r_gs_desc = run_json(exe, "FROM generate_series(5, 1, -2) SELECT value")
        assert r_gs_desc == [{"value": 5}, {"value": 3}, {"value": 1}], r_gs_desc

        # 12b. Window functions + named WINDOW + frames + FILTER + QUALIFY
        r_win = run_json(
            exe,
            f"""
            FROM read_csv('{csv_path}')
            WINDOW w AS (PARTITION BY dept ORDER BY salary::int DESC)
            SELECT
                dept,
                name,
                salary::int AS sal,
                row_number() OVER w AS rn,
                rank() OVER w AS rnk,
                dense_rank() OVER w AS drnk,
                sum(salary::int) OVER (w ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_sal,
                count(*) FILTER (WHERE salary::int >= 120) OVER (PARTITION BY dept) AS high_cnt,
                lag(name, 1, '-') OVER w AS prev_name,
                first_value(name) OVER w AS top_name
            ORDER BY dept, rn
            """,
        )
        assert r_win == [
            {"dept": "eng", "name": "Carol", "sal": 150, "rn": 1, "rnk": 1, "drnk": 1, "running_sal": 150, "high_cnt": 2, "prev_name": "-", "top_name": "Carol"},
            {"dept": "eng", "name": "Alice", "sal": 120, "rn": 2, "rnk": 2, "drnk": 2, "running_sal": 270, "high_cnt": 2, "prev_name": "Carol", "top_name": "Carol"},
            {"dept": "sales", "name": "Bob", "sal": 90, "rn": 1, "rnk": 1, "drnk": 1, "running_sal": 90, "high_cnt": 0, "prev_name": "-", "top_name": "Bob"},
        ], r_win

        # 12c. QUALIFY on row-level and grouped windows + RANGE numeric offset + IGNORE NULLS + EXCLUDE
        r_qual = run_json(
            exe,
            f"""
            FROM read_csv('{csv_path}')
            SELECT dept, name, salary::int AS sal,
                   row_number() OVER (PARTITION BY dept ORDER BY salary::int DESC) AS rn
            QUALIFY rn = 1
            ORDER BY dept
            """,
        )
        assert r_qual == [
            {"dept": "eng", "name": "Carol", "sal": 150, "rn": 1},
            {"dept": "sales", "name": "Bob", "sal": 90, "rn": 1},
        ], r_qual

        r_grp_qual = run_json(
            exe,
            f"""
            FROM read_csv('{csv_path}')
            GROUP BY dept
            SELECT dept, sum(salary::int) AS tot,
                   rank() OVER (ORDER BY sum(salary::int) DESC) AS dr
            QUALIFY dr = 1
            """,
        )
        assert r_grp_qual == [{"dept": "eng", "tot": 270, "dr": 1}], r_grp_qual

        r_wadv = run_json(
            exe,
            """
            WITH pts AS (
                SELECT 1 AS k, 10 AS v UNION ALL
                SELECT 2 AS k, NULL AS v UNION ALL
                SELECT 3 AS k, 30 AS v UNION ALL
                SELECT 4 AS k, 30 AS v
            )
            SELECT
                k,
                lag(v) IGNORE NULLS OVER (ORDER BY k) AS lag_nn,
                sum(v) OVER (ORDER BY k RANGE BETWEEN 1 PRECEDING AND 1 FOLLOWING EXCLUDE CURRENT ROW) AS nbr_sum,
                ntile(2) OVER (ORDER BY k) AS bucket
            FROM pts
            ORDER BY k
            """,
        )
        assert r_wadv == [
            {"k": 1, "lag_nn": None, "nbr_sum": None, "bucket": 1},
            {"k": 2, "lag_nn": 10, "nbr_sum": 40, "bucket": 1},
            {"k": 3, "lag_nn": 10, "nbr_sum": 30, "bucket": 2},
            {"k": 4, "lag_nn": 30, "nbr_sum": 30, "bucket": 2},
        ], r_wadv

        # 12d. FILTER (WHERE ...), GROUP BY ALL, ROLLUP, CUBE, GROUPING SETS, GROUPING()
        r_flt = run_json(
            exe,
            f"""
            FROM read_csv('{csv_path}')
            SELECT
                count(*) FILTER (WHERE dept = 'eng') AS eng_n,
                sum(salary::int) FILTER (WHERE dept = 'sales') AS sales_sal,
                count(*) AS total_n
            """,
        )
        assert r_flt == [{"eng_n": 2, "sales_sal": 90, "total_n": 3}], r_flt

        r_gall = run_json(
            exe,
            f"""
            FROM read_csv('{csv_path}')
            SELECT dept, count(*) AS n, sum(salary::int) AS tot
            GROUP BY ALL
            ORDER BY dept
            """,
        )
        assert r_gall == [
            {"dept": "eng", "n": 2, "tot": 270},
            {"dept": "sales", "n": 1, "tot": 90},
        ], r_gall

        r_roll = run_json(
            exe,
            f"""
            FROM read_csv('{csv_path}')
            GROUP BY ROLLUP(dept, name)
            SELECT dept, name, sum(salary::int) AS tot, GROUPING(dept, name) AS gmask
            ORDER BY gmask, dept, name
            """,
        )
        assert r_roll == [
            {"dept": "eng", "name": "Alice", "tot": 120, "gmask": 0},
            {"dept": "eng", "name": "Carol", "tot": 150, "gmask": 0},
            {"dept": "sales", "name": "Bob", "tot": 90, "gmask": 0},
            {"dept": "eng", "name": None, "tot": 270, "gmask": 1},
            {"dept": "sales", "name": None, "tot": 90, "gmask": 1},
            {"dept": None, "name": None, "tot": 360, "gmask": 3},
        ], r_roll

        r_cube = run_json(
            exe,
            """
            WITH t AS (
                SELECT 'a' AS x, 1 AS y UNION ALL SELECT 'b' AS x, 2 AS y
            )
            FROM t
            GROUP BY CUBE(x, y)
            SELECT x, y, count(*) AS n, GROUPING(x, y) AS g
            ORDER BY g, x, y
            """,
        )
        assert len(r_cube) == 7 and r_cube[-1] == {"x": None, "y": None, "n": 2, "g": 3}, r_cube

        # 12e. DISTINCT ON
        r_don = run_json(
            exe,
            f"""
            FROM read_csv('{csv_path}')
            ORDER BY dept, salary::int DESC
            SELECT DISTINCT ON (dept) dept, name, salary::int AS sal
            """,
        )
        assert r_don == [
            {"dept": "eng", "name": "Carol", "sal": 150},
            {"dept": "sales", "name": "Bob", "sal": 90},
        ], r_don

        # 12f. INTERSECT [ALL], EXCEPT [ALL], and set-op precedence (INTERSECT tighter than UNION)
        r_set = run_json(
            exe,
            """
            SELECT 1 AS n UNION ALL SELECT 1 AS n UNION ALL SELECT 2 AS n
            EXCEPT ALL
            SELECT 1 AS n
            ORDER BY n
            """,
        )
        assert r_set == [{"n": 1}, {"n": 2}], r_set

        r_int_prec = run_json(
            exe,
            """
            SELECT 10 AS n
            UNION
            SELECT 20 AS n
            INTERSECT
            SELECT 30 AS n
            ORDER BY n
            """,
        )
        # 10 UNION (20 INTERSECT 30) == {10}
        assert r_int_prec == [{"n": 10}], r_int_prec

        r_int_all = run_json(
            exe,
            """
            WITH a AS (SELECT 1 AS n UNION ALL SELECT 1 AS n UNION ALL SELECT 2 AS n),
                 b AS (SELECT 1 AS n UNION ALL SELECT 1 AS n)
            FROM a
            INTERSECT ALL
            FROM b
            ORDER BY n
            """,
        )
        assert r_int_all == [{"n": 1}, {"n": 1}], r_int_all

        # 13. Volatile /proc time-series snapshots, MATCH_RECOGNIZE, and visual/stat analytics
        # 13a. Volatile watch_* streams with float intervals & lazy LIMIT early-stop
        import time as pytime
        t0 = pytime.monotonic()
        r_wlim = run_json(exe, "FROM watch_loadavg(0.8) LIMIT 1 SELECT sample_no, elapsed_ms, running")
        dt_wlim = pytime.monotonic() - t0
        assert len(r_wlim) == 1 and r_wlim[0]["sample_no"] == 1, r_wlim
        assert dt_wlim < 0.5, f"watch_loadavg(0.8) LIMIT 1 should not sleep before stopping: {dt_wlim}"

        t1 = pytime.monotonic()
        r_w3 = run_json(exe, "FROM watch_loadavg(0.05, 3) SELECT sample_no, elapsed_ms, running ORDER BY sample_no")
        dt_w3 = pytime.monotonic() - t1
        assert [row["sample_no"] for row in r_w3] == [1, 2, 3], r_w3
        assert r_w3[0]["elapsed_ms"] <= r_w3[1]["elapsed_ms"] <= r_w3[2]["elapsed_ms"], r_w3
        assert dt_w3 >= 0.08, f"expected >=2x 50ms intervals, got {dt_w3}"

        r_wgen = run_json(exe, "FROM proc.watch('meminfo', 0.01, 2) WHERE key = 'MemTotal' SELECT sample_no, key")
        assert [row["sample_no"] for row in r_wgen] == [1, 2] and r_wgen[0]["key"] == "MemTotal", r_wgen

        r_wproc = run_json(exe, "FROM watch_processes(0.01, 2) WHERE pid = 1 SELECT sample_no, pid, comm ORDER BY sample_no")
        assert len(r_wproc) <= 2, r_wproc
        if len(r_wproc) == 2:
            assert [row["sample_no"] for row in r_wproc] == [1, 2], r_wproc

        r_wcpu = run_json(exe, "FROM watch_cpu_stat(0.01, 2) WHERE cpu = 'cpu' SELECT sample_no, cpu ORDER BY sample_no")
        assert [row["sample_no"] for row in r_wcpu] == [1, 2], r_wcpu

        # 13b. MATCH_RECOGNIZE V-shape + SKIP TO LAST + ONE ROW PER MATCH
        r_vshape = run_json(
            exe,
            """
            WITH ticker AS (
                SELECT 1 AS d, 10 AS p UNION ALL
                SELECT 2 AS d, 7  AS p UNION ALL
                SELECT 3 AS d, 5  AS p UNION ALL
                SELECT 4 AS d, 8  AS p UNION ALL
                SELECT 5 AS d, 12 AS p UNION ALL
                SELECT 6 AS d, 6  AS p UNION ALL
                SELECT 7 AS d, 9  AS p
            )
            SELECT * FROM ticker MATCH_RECOGNIZE (
                ORDER BY d
                MEASURES
                    FIRST(A.d) AS s_day,
                    LAST(DOWN.d) AS bot_day,
                    min(DOWN.p) AS bot_p,
                    LAST(UP.d) AS e_day,
                    max(UP.p) AS peak_p,
                    MATCH_NUMBER() AS mno
                ONE ROW PER MATCH
                AFTER MATCH SKIP TO LAST UP
                PATTERN (A DOWN+ UP+)
                DEFINE
                    DOWN AS DOWN.p < PREV(DOWN.p),
                    UP AS UP.p > PREV(UP.p)
            )
            ORDER BY mno
            """,
        )
        assert r_vshape == [
            {"s_day": 1, "bot_day": 3, "bot_p": 5, "e_day": 5, "peak_p": 12, "mno": 1},
            {"s_day": 5, "bot_day": 6, "bot_p": 6, "e_day": 7, "peak_p": 9, "mno": 2},
        ], r_vshape

        # 13c. MATCH_RECOGNIZE PARTITION BY, ALL ROWS PER MATCH, RUNNING/FINAL, CLASSIFIER, SUBSET, EXCLUDE, PERMUTE, anchors, NEXT/PREV
        r_all = run_json(
            exe,
            """
            WITH ev AS (
                SELECT 's1' AS grp, 1 AS t, 5 AS v UNION ALL
                SELECT 's1' AS grp, 2 AS t, 15 AS v UNION ALL
                SELECT 's1' AS grp, 3 AS t, 20 AS v UNION ALL
                SELECT 's1' AS grp, 4 AS t, 2 AS v UNION ALL
                SELECT 's2' AS grp, 1 AS t, 10 AS v UNION ALL
                SELECT 's2' AS grp, 2 AS t, 12 AS v
            )
            SELECT grp, t, cls, mno, run_s, fin_s, nxt_v, v
            FROM ev MATCH_RECOGNIZE (
                PARTITION BY grp
                ORDER BY t
                MEASURES
                    CLASSIFIER() AS cls,
                    MATCH_NUMBER() AS mno,
                    RUNNING sum(U.v) AS run_s,
                    FINAL sum(U.v) AS fin_s,
                    NEXT(v) AS nxt_v
                ALL ROWS PER MATCH
                PATTERN ({- LO? -} HI{2})
                SUBSET U = (LO, HI)
                DEFINE
                    LO AS v < 10,
                    HI AS v >= 10
            )
            ORDER BY grp, t
            """,
        )
        assert r_all == [
            {"grp": "s1", "t": 2, "cls": "HI", "mno": 1, "run_s": 20, "fin_s": 40, "nxt_v": 20, "v": 15},
            {"grp": "s1", "t": 3, "cls": "HI", "mno": 1, "run_s": 40, "fin_s": 40, "nxt_v": 2, "v": 20},
            {"grp": "s2", "t": 1, "cls": "HI", "mno": 1, "run_s": 10, "fin_s": 22, "nxt_v": 12, "v": 10},
            {"grp": "s2", "t": 2, "cls": "HI", "mno": 1, "run_s": 22, "fin_s": 22, "nxt_v": None, "v": 12},
        ], r_all

        r_perm = run_json(
            exe,
            """
            WITH seq AS (
                SELECT 1 AS id, 'b' AS kind UNION ALL
                SELECT 2 AS id, 'a' AS kind UNION ALL
                SELECT 3 AS id, 'x' AS kind UNION ALL
                SELECT 4 AS id, 'a' AS kind UNION ALL
                SELECT 5 AS id, 'b' AS kind
            )
            SELECT id, kind, lo, hi, mno
            FROM seq MATCH_RECOGNIZE (
                ORDER BY id
                MEASURES FIRST(U.id) AS lo, LAST(U.id) AS hi, MATCH_NUMBER() AS mno
                ALL ROWS PER MATCH WITH UNMATCHED ROWS
                PATTERN (PERMUTE(A, B))
                SUBSET U = (A, B)
                DEFINE A AS kind = 'a', B AS kind = 'b'
            )
            WHERE mno IS NULL
            ORDER BY id
            """,
        )
        # Row 3 ('x') is unmatched; rows 1-2 ('b','a') and 4-5 ('a','b') matched PERMUTE(A, B)
        assert r_perm == [{"id": 3, "kind": "x", "lo": None, "hi": None, "mno": None}], r_perm

        # Verify WITH UNMATCHED ROWS directly via subquery columns
        r_unm = run_json(
            exe,
            """
            WITH seq AS (
                SELECT 1 AS id, 'b' AS kind UNION ALL
                SELECT 2 AS id, 'a' AS kind UNION ALL
                SELECT 3 AS id, 'x' AS kind UNION ALL
                SELECT 4 AS id, 'a' AS kind UNION ALL
                SELECT 5 AS id, 'b' AS kind
            )
            SELECT id, kind, cls, mno
            FROM seq MATCH_RECOGNIZE (
                ORDER BY id
                MEASURES CLASSIFIER() AS cls, MATCH_NUMBER() AS mno
                ALL ROWS PER MATCH WITH UNMATCHED ROWS
                PATTERN (PERMUTE(A, B))
                DEFINE A AS kind = 'a', B AS kind = 'b'
            )
            ORDER BY id
            """,
        )
        assert [row["cls"] for row in r_unm] == ["B", "A", None, "A", "B"], r_unm
        assert [row["mno"] for row in r_unm] == [1, 1, None, 2, 2], r_unm

        # Reluctant +? quantifier + anchors ^ and $ + SKIP TO NEXT ROW
        r_rel = run_json(
            exe,
            """
            WITH s AS (
                SELECT 1 AS k, 1 AS x UNION ALL
                SELECT 2 AS k, 2 AS x UNION ALL
                SELECT 3 AS k, 3 AS x UNION ALL
                SELECT 4 AS k, 4 AS x
            )
            SELECT s_k, e_k, cnt, mno
            FROM s MATCH_RECOGNIZE (
                ORDER BY k
                MEASURES FIRST(P.k) AS s_k, LAST(Q.k) AS e_k, count(*) AS cnt, MATCH_NUMBER() AS mno
                ONE ROW PER MATCH
                AFTER MATCH SKIP TO NEXT ROW
                PATTERN (^ P+? Q+ $ | P+? Q)
                DEFINE P AS x > 0, Q AS x > 0
            )
            ORDER BY mno
            """,
        )
        assert r_rel[0] == {"s_k": 1, "e_k": 4, "cnt": 4, "mno": 1}, r_rel

        # 13d. MATCH_RECOGNIZE combined with volatile watch_loadavg stream + sparkline
        r_mr_proc = run_json(
            exe,
            """
            SELECT * FROM watch_loadavg(0.01, 4) MATCH_RECOGNIZE (
                ORDER BY sample_no
                MEASURES
                    FIRST(S.sample_no) AS s1,
                    LAST(S.sample_no) AS sN,
                    count(*) AS n_samples,
                    sparkline(S.one) AS load_spark,
                    median(S.one) AS med_one
                ONE ROW PER MATCH
                PATTERN (^ S+ $)
                DEFINE S AS sample_no >= 1
            )
            """,
        )
        assert len(r_mr_proc) == 1 and r_mr_proc[0]["s1"] == 1 and r_mr_proc[0]["sN"] == 4 and r_mr_proc[0]["n_samples"] == 4, r_mr_proc
        assert len(r_mr_proc[0]["load_spark"]) == 4, r_mr_proc

        # 13e. Surprise visual & statistical functions (sparkline, bar, median, percentile_cont, stddev, variance)
        r_vis = run_json(
            exe,
            """
            WITH nums AS (
                SELECT 1 AS x, 0 AS v UNION ALL
                SELECT 2 AS x, 50 AS v UNION ALL
                SELECT 3 AS x, 100 AS v UNION ALL
                SELECT 4 AS x, 50 AS v
            )
            SELECT
                sparkline(v) AS sp,
                median(v) AS med,
                percentile_cont(v, 0.75) AS p75,
                round(stddev_pop(v), 2) AS sd_pop,
                round(var_pop(v), 1) AS v_pop,
                bar(10, 20, 4) AS half_bar
            FROM nums
            """,
        )
        assert len(r_vis) == 1, r_vis
        assert r_vis[0]["sp"] == "▁▅█▅", r_vis
        assert r_vis[0]["med"] == 50.0 and r_vis[0]["p75"] == 62.5, r_vis
        assert r_vis[0]["half_bar"] == "██", r_vis

        r_win_sp = run_json(
            exe,
            """
            WITH pts AS (SELECT 1 AS k, 10 AS v UNION ALL SELECT 2 AS k, 30 AS v UNION ALL SELECT 3 AS k, 20 AS v)
            SELECT k, sparkline(v) OVER (ORDER BY k ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS sp
            FROM pts ORDER BY k
            """,
        )
        assert r_win_sp == [
            {"k": 1, "sp": "▄"},
            {"k": 2, "sp": "▁█"},
            {"k": 3, "sp": "▁█▅"},
        ], r_win_sp

        # 13f. CLI --watch SEC --count N
        out_w, err_w = run_sqlsh(exe, ["--watch", "0.01", "--count", "3", "-F", "csv", "-c", "SELECT sample_no FROM watch_loadavg(0, 1)"])
        assert out_w.count("-- watch #") == 3, (out_w, err_w)

        # 14. Linux inotify streaming TVF (fs.watch / watch_fs / inotify) + MATCH_RECOGNIZE
        import threading

        # 14a. Timeout with no events + custom event filter
        empty_watch = os.path.join(tmp, "ino_empty")
        os.makedirs(empty_watch)
        r_ino_empty = run_json(exe, f"FROM fs.watch('{empty_watch}', 0.08, 0, 'create,delete') SELECT seq, event")
        assert r_ino_empty == [], r_ino_empty

        # 14b. Full lifecycle: CREATE, MODIFY, CLOSE_WRITE, MOVED_FROM/MOVED_TO (cookie), auto-watch subdir, DELETE
        ino_dir = os.path.join(tmp, "ino_live")
        os.makedirs(ino_dir)

        def drive_fs_events():
            pytime.sleep(0.12)
            p_a = os.path.join(ino_dir, "a.txt")
            p_b = os.path.join(ino_dir, "b.txt")
            with open(p_a, "w") as fh:
                fh.write("hello inotify\n")
            os.rename(p_a, p_b)
            sub = os.path.join(ino_dir, "sub")
            os.makedirs(sub)
            pytime.sleep(0.08)
            with open(os.path.join(sub, "nested.txt"), "w") as fh:
                fh.write("nested\n")
            os.unlink(p_b)

        th = threading.Thread(target=drive_fs_events, daemon=True)
        th.start()
        r_ino = run_json(
            exe,
            f"FROM inotify('{ino_dir}', 0.7, 3) SELECT seq, event, events, name, path, is_dir, cookie ORDER BY seq",
        )
        th.join(timeout=2.0)
        ev_pairs = [(r["event"], r["name"]) for r in r_ino]
        assert ("CREATE", "a.txt") in ev_pairs, ev_pairs
        assert ("MODIFY", "a.txt") in ev_pairs, ev_pairs
        assert ("CLOSE_WRITE", "a.txt") in ev_pairs, ev_pairs
        assert ("DELETE", "b.txt") in ev_pairs, ev_pairs
        mf = [r for r in r_ino if r["event"] == "MOVED_FROM" and r["name"] == "a.txt"]
        mt = [r for r in r_ino if r["event"] == "MOVED_TO" and r["name"] == "b.txt"]
        assert len(mf) == 1 and len(mt) == 1 and mf[0]["cookie"] > 0 and mf[0]["cookie"] == mt[0]["cookie"], (mf, mt)
        sub_create = [r for r in r_ino if r["event"] == "CREATE" and r["name"] == "sub" and r["is_dir"] is True]
        assert len(sub_create) == 1, r_ino
        nested_create = [r for r in r_ino if r["event"] == "CREATE" and r["name"] == "nested.txt"]
        assert len(nested_create) == 1 and nested_create[0]["path"].endswith("/sub/nested.txt"), r_ino

        # 14c. Unbounded inotify stream stops immediately on LIMIT
        ino_lim = os.path.join(tmp, "ino_lim")
        os.makedirs(ino_lim)

        def drive_lim_events():
            pytime.sleep(0.10)
            with open(os.path.join(ino_lim, "x1.txt"), "w") as fh:
                fh.write("1")
            with open(os.path.join(ino_lim, "x2.txt"), "w") as fh:
                fh.write("2")

        th2 = threading.Thread(target=drive_lim_events, daemon=True)
        th2.start()
        t_lim = pytime.monotonic()
        r_ino_lim = run_json(
            exe,
            f"FROM watch_fs('{ino_lim}') WHERE event = 'CREATE' LIMIT 2 SELECT event, name",
        )
        dt_lim = pytime.monotonic() - t_lim
        th2.join(timeout=2.0)
        assert r_ino_lim == [{"event": "CREATE", "name": "x1.txt"}, {"event": "CREATE", "name": "x2.txt"}], r_ino_lim
        assert dt_lim < 1.5, f"unbounded watch_fs with LIMIT 2 took too long: {dt_lim}"

        # 14d. MATCH_RECOGNIZE directly over live inotify events (correlating atomic rename by cookie)
        ino_mr = os.path.join(tmp, "ino_mr")
        os.makedirs(ino_mr)

        def drive_atomic_save():
            pytime.sleep(0.12)
            tmp_p = os.path.join(ino_mr, "config.tmp")
            dst_p = os.path.join(ino_mr, "config.yaml")
            with open(tmp_p, "w") as fh:
                fh.write("mode: fast\n")
            os.rename(tmp_p, dst_p)

        th3 = threading.Thread(target=drive_atomic_save, daemon=True)
        th3.start()
        r_ino_mr = run_json(
            exe,
            f"""
            SELECT * FROM inotify('{ino_mr}', 0.6) MATCH_RECOGNIZE (
                ORDER BY seq
                MEASURES
                    FIRST(MF.name) AS src_name,
                    LAST(MT.name) AS dst_name,
                    FIRST(MF.cookie) AS rename_cookie,
                    MATCH_NUMBER() AS mno
                ONE ROW PER MATCH
                PATTERN (MF MT)
                DEFINE
                    MF AS event = 'MOVED_FROM' AND cookie > 0,
                    MT AS event = 'MOVED_TO' AND cookie = MF.cookie
            )
            """,
        )
        th3.join(timeout=2.0)
        assert len(r_ino_mr) == 1, r_ino_mr
        assert r_ino_mr[0]["src_name"] == "config.tmp" and r_ino_mr[0]["dst_name"] == "config.yaml", r_ino_mr
        assert r_ino_mr[0]["rename_cookie"] > 0 and r_ino_mr[0]["mno"] == 1, r_ino_mr

        # ------------------------------------------------------------------
        # 16. LATERAL joins + FROM column alias lists
        # ------------------------------------------------------------------
        # 16a. Top-N per group via CROSS JOIN LATERAL + ORDER BY + LIMIT + column alias list
        r_lat_topn = run_json(
            exe,
            f"""
            WITH staff AS (
                FROM read_csv('{csv_path}')
                SELECT name, dept, salary::int AS sal
            )
            SELECT d.dept, top_s.who, top_s.pay
            FROM (SELECT DISTINCT dept FROM staff) d
            CROSS JOIN LATERAL (
                SELECT s.name, s.sal
                FROM staff s
                WHERE s.dept = d.dept
                ORDER BY s.sal DESC, s.name ASC
                LIMIT 1
            ) AS top_s(who, pay)
            ORDER BY d.dept
            """,
        )
        assert r_lat_topn == [
            {"dept": "eng", "who": "Carol", "pay": 150},
            {"dept": "sales", "who": "Bob", "pay": 90},
        ], r_lat_topn

        # 16b. LEFT JOIN LATERAL preserving unmatched outer rows + ungrouped agg over empty inner set
        r_lat_left = run_json(
            exe,
            f"""
            WITH depts AS (
                SELECT 'eng' AS dept
                UNION ALL
                SELECT 'ops' AS dept
            ),
            staff AS (
                FROM read_csv('{csv_path}')
                SELECT name, dept, salary::int AS sal
            )
            SELECT d.dept, j.name, ag.cnt, ag.tag
            FROM depts d
            LEFT JOIN LATERAL (
                SELECT s.name FROM staff s WHERE s.dept = d.dept ORDER BY s.sal DESC LIMIT 1
            ) j ON true
            CROSS JOIN LATERAL (
                SELECT count(*) AS cnt, upper(d.dept) AS tag FROM staff s WHERE s.dept = d.dept
            ) ag
            ORDER BY d.dept
            """,
        )
        assert r_lat_left == [
            {"dept": "eng", "name": "Carol", "cnt": 2, "tag": "ENG"},
            {"dept": "ops", "name": None, "cnt": 0, "tag": "OPS"},
        ], r_lat_left

        # 16c. LEFT JOIN LATERAL when left table itself is empty preserves static subquery column headers
        out_el, _ = run_sqlsh(
            exe,
            [
                "-F", "csv", "-c",
                "FROM (SELECT 1 AS value WHERE false) g LEFT JOIN LATERAL (SELECT g.value AS gv, 'x' AS tag) sub ON true SELECT g.value, sub.gv, sub.tag",
            ],
        )
        assert out_el.strip() == "value,gv,tag", out_el

        # 16d. Comma LATERAL join, INNER JOIN LATERAL, and chained LATERAL (c sees a and b)
        r_lat_chain = run_json(
            exe,
            """
            SELECT a.value AS a, b.b_val, c.c_val
            FROM generate_series(1, 2) a,
                 LATERAL (SELECT a.value * 10 AS b_val) b
            INNER JOIN LATERAL (SELECT a.value + b.b_val AS c_val) c ON c.c_val > 12
            """,
        )
        assert r_lat_chain == [
            {"a": 2, "b_val": 20, "c_val": 22},
        ], r_lat_chain

        # 16e. Inner column shadows outer column, while qualified outer column still resolves;
        #      plus 2-level nested LATERAL
        r_lat_nested = run_json(
            exe,
            """
            SELECT o.id AS outer_id, sub.inner_sum
            FROM (SELECT 10 AS id UNION ALL SELECT 20 AS id) o
            CROSS JOIN LATERAL (
                SELECT sum(nested.v) AS inner_sum
                FROM (SELECT 1 AS id UNION ALL SELECT 2 AS id) mid
                CROSS JOIN LATERAL (
                    SELECT o.id + mid.id + id AS v
                    FROM (SELECT 100 AS id) leaf
                ) nested
                WHERE id >= 1
            ) sub
            ORDER BY o.id
            """,
        )
        assert r_lat_nested == [
            {"outer_id": 10, "inner_sum": (10 + 1 + 100) + (10 + 2 + 100)},
            {"outer_id": 20, "inner_sum": (20 + 1 + 100) + (20 + 2 + 100)},
        ], r_lat_nested

        # 16f. Non-LATERAL subquery must NOT see left sibling FROM columns
        _out_nl, err_nl = run_sqlsh(
            exe,
            [
                "-c",
                "SELECT * FROM generate_series(1, 2) g JOIN (SELECT g.value AS v) sub ON true",
            ],
            expect_rc=1,
        )
        assert "unknown column" in err_nl.lower(), err_nl

        # 16g. Explicit LATERAL with TVF + column alias list + MATCH_RECOGNIZE inside LATERAL
        r_lat_mr = run_json(
            exe,
            f"""
            WITH pts AS (
                SELECT 1 AS grp, 1 AS seq, 10 AS v
                UNION ALL SELECT 1, 2, 30
                UNION ALL SELECT 2, 1, 5
                UNION ALL SELECT 2, 2, 25
            )
            SELECT g.grp, m.pk
            FROM (SELECT DISTINCT grp FROM pts) g
            CROSS JOIN LATERAL (SELECT seq, v FROM pts p WHERE p.grp = g.grp) MATCH_RECOGNIZE (
                ORDER BY seq
                MEASURES MAX(UP.v) AS pk
                ONE ROW PER MATCH
                PATTERN (BASE UP+)
                DEFINE BASE AS true, UP AS v > PREV(v)
            ) m
            ORDER BY g.grp
            """,
        )
        assert r_lat_mr == [
            {"grp": 1, "pk": 30},
            {"grp": 2, "pk": 25},
        ], r_lat_mr

        # Check explicit column alias list on TableFn too
        r_fn_cols = run_json(
            exe,
            """
            SELECT s.n
            FROM generate_series(1, 2) g
            CROSS JOIN LATERAL generate_series(g.value, g.value + 1) AS s(n)
            ORDER BY g.value, s.n
            """,
        )
        assert r_fn_cols == [{"n": 1}, {"n": 2}, {"n": 2}, {"n": 3}], r_fn_cols

        # ------------------------------------------------------------------
        # 17. Environment variable & tilde expansion in paths and scalar fns
        # ------------------------------------------------------------------
        env17 = os.environ.copy()
        env17["LXL_CHECK"] = "1"
        env17["SQLSH_GATE_TMP"] = tmp
        env17["HOME"] = tmp
        res17 = subprocess.run(
            [
                exe, "-F", "json", "-c",
                """
                SELECT
                    getenv('SQLSH_GATE_TMP') AS gv,
                    getenv('SQLSH_NO_SUCH_VAR_999') AS gnull,
                    expand_env('$SQLSH_GATE_TMP/${SQLSH_NO_SUCH_VAR_999:-def}/\\$lit') AS ee,
                    expand_path('~/people.csv') AS ep
                """,
            ],
            capture_output=True, text=True, env=env17,
        )
        assert res17.returncode == 0, res17.stderr
        r17 = json.loads(res17.stdout)
        assert r17 == [{
            "gv": tmp,
            "gnull": None,
            "ee": f"{tmp}/def/$lit",
            "ep": f"{tmp}/people.csv",
        }], r17

        # Test $VAR, ${VAR}, ~/ across fs.* sources
        res17_fs = subprocess.run(
            [
                exe, "-F", "json", "-c",
                """
                SELECT
                    (FROM fs.files('$SQLSH_GATE_TMP', 1) WHERE name = 'people.csv' SELECT count(*)) AS c_files,
                    (FROM fs.ls('${SQLSH_GATE_TMP}') WHERE name = 'depts.json' SELECT count(*)) AS c_ls,
                    (FROM read_csv('$SQLSH_GATE_TMP/people.csv') SELECT count(*)) AS c_csv,
                    (FROM read_json('${SQLSH_GATE_TMP}/depts.json') SELECT count(*)) AS c_json,
                    (FROM read_jsonl('~/events.jsonl') SELECT count(*)) AS c_jsonl,
                    (FROM lines('$SQLSH_GATE_TMP/a.log') SELECT count(*)) AS c_lines,
                    (FROM grep('$SQLSH_GATE_TMP/**/*.log', 'WARN|ERROR') SELECT count(*)) AS c_grep,
                    (FROM read_text('~/a.log') SELECT size > 0) AS c_text
                """,
            ],
            capture_output=True, text=True, env=env17,
        )
        assert res17_fs.returncode == 0, res17_fs.stderr
        r17_fs = json.loads(res17_fs.stdout)
        assert r17_fs == [{
            "c_files": 1,
            "c_ls": 1,
            "c_csv": 3,
            "c_json": 2,
            "c_jsonl": 3,
            "c_lines": 3,
            "c_grep": 3,
            "c_text": True,
        }], r17_fs

        # Unset env var stays literal so an invalid path fails cleanly instead of hitting /
        _out_un, err_un = run_sqlsh(
            exe, ["-c", "FROM fs.files('$SQLSH_MISSING_ROOT_999/sub')"], expect_rc=1,
        )
        assert "$SQLSH_MISSING_ROOT_999" in err_un, err_un

        # ------------------------------------------------------------------
        # 18. Bundle 1: df, du, sys.info/uname/uptime, hashes, base64, hex, links
        # ------------------------------------------------------------------
        import hashlib, base64 as pyb64

        r_df = run_json(exe, "FROM df SELECT device, mountpoint, total_bytes, avail_bytes, pct_used")
        assert len(r_df) >= 1 and all(r["total_bytes"] > 0 for r in r_df), r_df
        r_df_path = run_json(exe, f"FROM df('{tmp}') SELECT total_bytes, avail_bytes, inodes_total")
        assert len(r_df_path) == 1 and r_df_path[0]["total_bytes"] > 0, r_df_path

        du_dir = os.path.join(tmp, "du_tree")
        du_sub = os.path.join(du_dir, "nested")
        os.makedirs(du_sub)
        du_f1 = os.path.join(du_dir, "a.bin")
        du_f2 = os.path.join(du_sub, "b.bin")
        du_hl = os.path.join(du_sub, "a_hardlink.bin")
        with open(du_f1, "wb") as fh:
            fh.write(b"x" * 1000)
        with open(du_f2, "wb") as fh:
            fh.write(b"y" * 250)
        os.link(du_f1, du_hl)

        r_du = run_json(exe, f"FROM du('{du_dir}', 1) ORDER BY depth, path")
        assert len(r_du) == 2, r_du
        assert r_du[0]["depth"] == 0 and r_du[0]["bytes"] == 1250 and r_du[0]["files"] == 3 and r_du[0]["dirs"] == 1, r_du
        assert r_du[1]["depth"] == 1 and r_du[1]["files"] == 2, r_du

        r_info = run_json(
            exe,
            """
            SELECT
                s.sysname, s.hostname, s.machine, s.cpus, s.uptime_sec,
                hostname() AS hfn, uname('m') AS arch, uname() AS ufull,
                uptime() >= 0 AS up_ok, uid() >= 0 AS uid_ok, gid() >= 0 AS gid_ok,
                length(username()) > 0 AS user_ok, pwd() = cwd() AS cwd_ok
            FROM sys.info s
            """,
        )
        assert len(r_info) == 1 and r_info[0]["sysname"] == "Linux", r_info
        assert r_info[0]["hostname"] == r_info[0]["hfn"] and r_info[0]["machine"] == r_info[0]["arch"], r_info
        assert r_info[0]["up_ok"] and r_info[0]["uid_ok"] and r_info[0]["gid_ok"] and r_info[0]["user_ok"] and r_info[0]["cwd_ok"], r_info
        assert r_info[0]["cpus"] >= 1 and r_info[0]["machine"] in r_info[0]["ufull"], r_info

        # Hashes, base64, hex, readlink, realpath
        payload = b"hello sqlsh busybox\n"
        payload_s = payload.decode("utf-8")
        hash_file = os.path.join(tmp, "hash_src.txt")
        link_file = os.path.join(tmp, "hash_link.txt")
        with open(hash_file, "wb") as fh:
            fh.write(payload)
        os.symlink(hash_file, link_file)

        r_crypto = run_json(
            exe,
            f"""
            SELECT
                md5('hello sqlsh busybox\n') AS m5,
                sha1('hello sqlsh busybox\n') AS s1,
                sha256('hello sqlsh busybox\n') AS s256,
                sha512('hello sqlsh busybox\n') AS s512,
                crc32c('abc') > 0 AS c32_ok,
                file_md5('{hash_file}') AS fm5,
                file_sha1('{hash_file}') AS fs1,
                file_sha256('{hash_file}') AS fs256,
                file_sha512('{hash_file}') AS fs512,
                base64_encode('hello!') AS b64e,
                base64_decode(base64_encode('hello!')) AS b64d,
                hex(255) AS hx_int,
                hex('AZ') AS hx_str,
                unhex(hex('AZ')) AS unhx,
                readlink('{link_file}') AS rl_link,
                readlink('{hash_file}') AS rl_reg,
                realpath('{link_file}') = realpath('{hash_file}') AS rp_eq
            """,
        )
        assert len(r_crypto) == 1, r_crypto
        rc = r_crypto[0]
        assert rc["m5"] == hashlib.md5(payload).hexdigest() == rc["fm5"], rc
        assert rc["s1"] == hashlib.sha1(payload).hexdigest() == rc["fs1"], rc
        assert rc["s256"] == hashlib.sha256(payload).hexdigest() == rc["fs256"], rc
        assert rc["s512"] == hashlib.sha512(payload).hexdigest() == rc["fs512"], rc
        assert rc["c32_ok"], rc
        assert rc["b64e"] == pyb64.b64encode(b"hello!").decode() and rc["b64d"] == "hello!", rc
        assert rc["hx_int"] == "ff" and rc["hx_str"] == "415a" and rc["unhx"] == "AZ", rc
        assert rc["rl_link"] == hash_file and rc["rl_reg"] is None and rc["rp_eq"] is True, rc

        # ------------------------------------------------------------------
        # 19. Bundle 2: Transparent .gz/.zst, fs.tar, fs.tar_read, YAML
        # ------------------------------------------------------------------
        import gzip, shutil, tarfile

        gz_log = os.path.join(tmp, "app.log.gz")
        with gzip.open(gz_log, "wt", encoding="utf-8") as gf:
            gf.write("INFO boot ok\nERROR disk full\nWARN retrying\nERROR timeout\n")

        tsv_gz = os.path.join(tmp, "items.tsv.gz")
        with gzip.open(tsv_gz, "wt", encoding="utf-8") as gf:
            gf.write("sku\tqty\nA1\t5\nB2\t9\n")

        jsonl_gz = os.path.join(tmp, "stream.jsonl.gz")
        with gzip.open(jsonl_gz, "wt", encoding="utf-8") as gf:
            gf.write('{"id":1,"lvl":"warn"}\n{"id":2,"lvl":"err"}\n')

        yaml_path = os.path.join(tmp, "config.yaml")
        with open(yaml_path, "w") as yf:
            yf.write("service: api\nport: 8080\ntags:\n  - prod\n  - fast\nmeta:\n  owner: alice\n")

        yaml_gz = os.path.join(tmp, "services.yaml.gz")
        with gzip.open(yaml_gz, "wt", encoding="utf-8") as yf:
            yf.write("---\nname: auth\nport: 9000\n---\nname: billing\nport: 9001\n")

        r_gz = run_json(
            exe,
            f"""
            SELECT
                (FROM lines('{gz_log}') WHERE line LIKE 'ERROR%' SELECT count(*)) AS gz_errs,
                (FROM grep('{tmp}/*.log.gz', 'timeout') SELECT count(*)) AS gz_grep,
                (FROM read_text('{gz_log}') SELECT contains(content, 'disk full')) AS gz_txt,
                (FROM read_csv('{tsv_gz}') SELECT sum(qty::int)) AS tsv_sum,
                (FROM read_jsonl('{jsonl_gz}') LIMIT 1 SELECT id) AS jsonl_first,
                (FROM read_yaml('{yaml_path}') SELECT service, port, meta->>'owner' AS owner) AS y_svc,
                (FROM read_yaml('{yaml_gz}') WHERE port > 9000 SELECT name) AS y_multi,
                from_yaml('k: 42')->'k' AS y_scalar
            """,
        )
        assert r_gz == [{
            "gz_errs": 2,
            "gz_grep": 1,
            "gz_txt": True,
            "tsv_sum": 14,
            "jsonl_first": 1,
            "y_svc": "api",
            "y_multi": "billing",
            "y_scalar": "42",
        }], r_gz

        # TAR / TAR.GZ with subdirectories, long PAX filename (>120 chars), and symlink
        tar_gz = os.path.join(tmp, "bundle.tar.gz")
        long_member = "deep/" + ("sub_" * 28) + "hello.txt"
        src_hello = os.path.join(tmp, "tar_hello.txt")
        src_cfg = os.path.join(tmp, "tar_cfg.json")
        with open(src_hello, "w") as fh:
            fh.write("inside tar hello\n")
        with open(src_cfg, "w") as fh:
            fh.write('{"v":3}')
        with tarfile.open(tar_gz, "w:gz", format=tarfile.PAX_FORMAT) as tf:
            tf.add(src_hello, arcname=long_member)
            tf.add(src_cfg, arcname="etc/cfg.json")
            ti = tarfile.TarInfo("etc/cfg.link")
            ti.type = tarfile.SYMTYPE
            ti.linkname = "cfg.json"
            tf.addfile(ti)

        r_tar = run_json(exe, f"FROM fs.tar('{tar_gz}') ORDER BY path SELECT path, kind, size, linkname")
        assert len(r_tar) == 3, r_tar
        assert r_tar[0]["path"] == long_member and r_tar[0]["kind"] == "file" and r_tar[0]["size"] == len("inside tar hello\n"), r_tar
        assert r_tar[1]["path"] == "etc/cfg.json" and r_tar[2]["kind"] == "symlink" and r_tar[2]["linkname"] == "cfg.json", r_tar

        r_tar_glob = run_json(exe, f"FROM tar('{tar_gz}', 'etc/*') ORDER BY path SELECT path")
        assert [x["path"] for x in r_tar_glob] == ["etc/cfg.json", "etc/cfg.link"], r_tar_glob

        r_tar_read = run_json(exe, f"FROM tar_read('{tar_gz}', '{long_member}') SELECT size, content")
        assert r_tar_read == [{"size": len("inside tar hello\n"), "content": "inside tar hello\n"}], r_tar_read

        # Optional zstd smoke test when zstd binary is installed on host
        if shutil.which("zstd"):
            zst_file = os.path.join(tmp, "app.log.zst")
            subprocess.run(["zstd", "-q", "-k", "-f", os.path.join(tmp, "a.log"), "-o", zst_file], check=True)
            r_zst = run_json(exe, f"FROM lines('{zst_file}') SELECT count(*) AS n")
            assert len(r_zst) == 1 and r_zst[0]["n"] >= 1, r_zst

        # ------------------------------------------------------------------
        # 20. Bundle 3: fs.tail, net.interfaces/routes/arp, proc.diskstats/cpuinfo/sysctl
        # ------------------------------------------------------------------
        r_net = run_json(exe, "FROM net.interfaces WHERE iface = 'lo' SELECT iface, loopback, mtu, ipv4, ipv6")
        assert len(r_net) == 1 and r_net[0]["loopback"] is True and r_net[0]["mtu"] > 0, r_net
        assert "127.0.0.1/8" in r_net[0]["ipv4"] and "::1/128" in r_net[0]["ipv6"], r_net

        _r_routes = run_json(exe, "FROM net.routes")
        _r_arp = run_json(exe, "FROM net.arp")

        r_cpu = run_json(exe, "FROM proc.cpuinfo SELECT count(*) AS n, min(cpu_cores) AS c")
        assert len(r_cpu) == 1 and r_cpu[0]["n"] >= 1, r_cpu

        r_ds = run_json(exe, "FROM proc.diskstats LIMIT 5 SELECT device, reads_ok, writes_ok")
        assert isinstance(r_ds, list), r_ds
        r_wds = run_json(exe, "FROM proc.watch_diskstats(0.01, 2) SELECT max(sample_no) AS mx")
        assert len(r_wds) == 1 and r_wds[0]["mx"] == 2, r_wds

        r_sysctl = run_json(exe, "FROM proc.sysctl('kernel') WHERE key = 'kernel.ostype' SELECT value")
        assert r_sysctl == [{"value": "Linux"}], r_sysctl

        # 20b. fs.tail live append + early exit on LIMIT + from_start=true + MATCH_RECOGNIZE
        tail_log = os.path.join(tmp, "live_app.log")
        with open(tail_log, "w") as lf:
            lf.write("INIT boot\n")

        def drive_tail_append():
            pytime.sleep(0.12)
            with open(tail_log, "a") as lf:
                lf.write("RETRY attempt 1\n")
                lf.flush()
            pytime.sleep(0.06)
            with open(tail_log, "a") as lf:
                lf.write("RETRY attempt 2\n")
                lf.write("OK recovered\n")
                lf.flush()

        th_t1 = threading.Thread(target=drive_tail_append, daemon=True)
        th_t1.start()
        r_tail_lim = run_json(exe, f"FROM fs.tail('{tail_log}') LIMIT 2 SELECT line_no, line")
        th_t1.join(timeout=2.0)
        assert r_tail_lim == [
            {"line_no": 1, "line": "RETRY attempt 1"},
            {"line_no": 2, "line": "RETRY attempt 2"},
        ], r_tail_lim

        # from_start = true + finite duration + MATCH_RECOGNIZE over appended events
        tail_mr = os.path.join(tmp, "live_mr.log")
        with open(tail_mr, "w") as lf:
            lf.write("ERR down\n")

        def drive_tail_mr():
            pytime.sleep(0.12)
            with open(tail_mr, "a") as lf:
                lf.write("RETRY one\n")
                lf.write("RETRY two\n")
                lf.write("OK healthy\n")
                lf.flush()

        th_t2 = threading.Thread(target=drive_tail_mr, daemon=True)
        th_t2.start()
        r_tail_mr = run_json(
            exe,
            f"""
            SELECT * FROM tail('{tail_mr}', 0.45, true) MATCH_RECOGNIZE (
                ORDER BY line_no
                MEASURES
                    FIRST(ERR.line) AS err_line,
                    count(R.*) AS retries,
                    LAST(OKL.line) AS ok_line
                ONE ROW PER MATCH
                PATTERN (ERR R+ OKL)
                DEFINE
                    ERR AS line LIKE 'ERR%',
                    R   AS line LIKE 'RETRY%',
                    OKL AS line LIKE 'OK%'
            )
            """,
        )
        th_t2.join(timeout=2.0)
        assert r_tail_mr == [{"err_line": "ERR down", "retries": 2, "ok_line": "OK healthy"}], r_tail_mr

    print("sqlsh_gate: all tests passed (with LXL_CHECK=1)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
