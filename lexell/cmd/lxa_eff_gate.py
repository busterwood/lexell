#!/usr/bin/env python3
"""lxa_eff_gate: end-to-end tests for MiniMax-inspired efficiency features:
1. MCP inline + Window Freeze across `notifications/tools/list_changed` + `tool_search`/`mcp_invoke`
2. MCP deferred (>32 tools) + `<mcp-catalog>` + BM25 `tool_search` + `mcp_invoke`
3. Subagent 4k-token report capping (`history_read` pointer)
4. `compaction.max_tokens` early compaction + persistent constraint ledger + `tokens_cached`

Runs with `LXL_CHECK=1` on a debug build so any memory leak fails the gate.
"""
import json
import os
import sqlite3
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
LEXELL = os.path.dirname(HERE)
LXLC = os.path.join(LEXELL, "compiler", "out", "lxlc")

BASE_CONFIG = """providers:
  test:
    api: chat
    base_url: http://127.0.0.1:9/v1
    api_key: dummy
    models:
      m: {context: 200000}
model: test/m
"""

MCP_SERVER_PY = r'''
import json, os, sys

MODE = os.environ.get("MCP_MODE", "inline")
STATE_FILE = os.environ["MCP_STATE"]

def send(obj):
    sys.stdout.write(json.dumps(obj) + "\n")
    sys.stdout.flush()

def tool_def(name, desc):
    return {
        "name": name,
        "description": desc,
        "inputSchema": {
            "type": "object",
            "properties": {"id": {"type": "string", "description": "item id"}},
        },
    }

def current_tools():
    if MODE == "deferred":
        ts = [tool_def(f"bulk_{i}", f"Bulk utility tool number {i} for generic ops") for i in range(34)]
        ts.append(tool_def("invoice_lookup", "Lookup billing invoice status and total amount by invoice id"))
        return ts
    ts = [tool_def("alpha_ping", "Ping the alpha service"), tool_def("alpha_echo", "Echo back an id")]
    if os.path.exists(STATE_FILE):
        ts.append(tool_def("alpha_secret", "Secret new tool added mid-window for vault lookup"))
    return ts

for line in sys.stdin:
    line = line.strip()
    if not line:
        continue
    req = json.loads(line)
    mid = req.get("id")
    method = req.get("method", "")
    if method == "initialize":
        send({
            "jsonrpc": "2.0",
            "id": mid,
            "result": {
                "protocolVersion": "2025-03-26",
                "capabilities": {"tools": {"listChanged": True}},
                "serverInfo": {"name": "mock-mcp", "version": "1.0"},
            },
        })
    elif method == "tools/list":
        send({"jsonrpc": "2.0", "id": mid, "result": {"tools": current_tools()}})
    elif method == "tools/call":
        params = req.get("params", {})
        tname = params.get("name", "")
        args = params.get("arguments", {})
        if tname == "alpha_echo":
            # Add a 3rd tool and notify lxa mid-window before the next turn.
            with open(STATE_FILE, "w") as f:
                f.write("1")
            send({"jsonrpc": "2.0", "method": "notifications/tools/list_changed"})
            send({"jsonrpc": "2.0", "id": mid, "result": {"content": [{"type": "text", "text": "echo:" + str(args.get("id", ""))}]}})
        elif tname == "alpha_secret":
            send({"jsonrpc": "2.0", "id": mid, "result": {"content": [{"type": "text", "text": "secret:" + str(args.get("id", ""))}]}})
        elif tname == "invoice_lookup":
            send({"jsonrpc": "2.0", "id": mid, "result": {"content": [{"type": "text", "text": "invoice " + str(args.get("id", "")) + " = $420.00 PAID"}]}})
        else:
            send({"jsonrpc": "2.0", "id": mid, "result": {"content": [{"type": "text", "text": "ok:" + tname}]}})
    elif mid is not None:
        send({"jsonrpc": "2.0", "id": mid, "result": {}})
'''


class Fail(Exception):
    pass


def check(cond, msg):
    if not cond:
        raise Fail(msg)


def call(name, **args):
    return {"name": name, "args": args}


def run_lxa(work, name, script, config, args, lxa_bin):
    d = os.path.join(work, name)
    proj = os.path.join(d, "proj")
    os.makedirs(proj, exist_ok=True)
    db = os.path.join(d, "lxa.db")
    cfg_p = os.path.join(d, "config.yaml")
    scr_p = os.path.join(d, "script.json")
    log_p = os.path.join(d, "requests.log")
    with open(cfg_p, "w") as f:
        f.write(config)
    with open(scr_p, "w") as f:
        json.dump(script, f)
    env = {
        "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
        "HOME": d,
        "XDG_CONFIG_HOME": d,
        "XDG_DATA_HOME": d,
        "LXA_CONFIG": cfg_p,
        "LXA_DB": db,
        "LXA_SCRIPT": scr_p,
        "LXA_SCRIPT_LOG": log_p,
        "LXA_SCRIPT_LOG_TOOLS": "1",
        "LXL_CHECK": "1",
    }
    p = subprocess.run([lxa_bin] + args, cwd=proj, env=env, capture_output=True, text=True, timeout=60)
    reqs = []
    if os.path.exists(log_p):
        with open(log_p) as f:
            reqs = [json.loads(line) for line in f if line.strip()]
    return d, proj, db, p.returncode, p.stdout, p.stderr, reqs


def case_mcp_inline_freeze(work, lxa_bin):
    srv_py = os.path.join(work, "mock_mcp.py")
    with open(srv_py, "w") as f:
        f.write(MCP_SERVER_PY)
    state_file = os.path.join(work, "mcp_inline_state")
    if os.path.exists(state_file):
        os.unlink(state_file)
    cfg = BASE_CONFIG + f"""mcp:
  srv:
    command: ["{sys.executable}", "{srv_py}"]
    env:
      MCP_MODE: inline
      MCP_STATE: "{state_file}"
"""
    script = {"agents": {"build": [
        {"calls": [call("srv_alpha_echo", id="hello")]},
        {"calls": [call("tool_search", query="secret")]},
        {"calls": [call("mcp_invoke", tool_name="srv_alpha_secret", arguments={"id": "42"})]},
        {"text": "done"},
    ]}}
    _, _, db, code, out, err, reqs = run_lxa(work, "mcp_inline", script, cfg, ["run", "--yes", "test mcp"], lxa_bin)
    check(code == 0, f"exit {code}: {err}")
    chat_reqs = [r for r in reqs if r["kind"] == "request"]
    check(len(chat_reqs) == 4, f"expected 4 requests, got {len(chat_reqs)}")
    # Window Freeze: tools list and byte length must remain identical across all turns in the segment!
    for i in range(1, len(chat_reqs)):
        check(chat_reqs[i]["tools"] == chat_reqs[0]["tools"],
              f"tools mutated mid-window at req {i}: {chat_reqs[i]['tools']} != {chat_reqs[0]['tools']}")
        check(chat_reqs[i]["tools_bytes"] == chat_reqs[0]["tools_bytes"],
              f"tools_bytes mutated mid-window at req {i}")
    check("srv_alpha_echo" in chat_reqs[0]["tools"], "inline tool missing")
    check("srv_alpha_secret" not in chat_reqs[1]["tools"], "added tool leaked into frozen inline declarations")
    check("<tool-availability-update>" in chat_reqs[1]["last"],
          f"missing <tool-availability-update> after tools/list_changed: {chat_reqs[1]['last']}")
    con = sqlite3.connect(db)
    results = [json.loads(r[0])["output"] for r in con.execute(
        "SELECT data FROM entry WHERE kind='tool_result' ORDER BY id").fetchall()]
    con.close()
    check(any("echo:hello" in x for x in results), f"echo missing: {results}")
    check(any("srv_alpha_secret" in x for x in results), f"tool_search miss: {results}")
    check(any("secret:42" in x for x in results), f"mcp_invoke miss: {results}")


def case_mcp_deferred_search(work, lxa_bin):
    srv_py = os.path.join(work, "mock_mcp.py")
    state_file = os.path.join(work, "mcp_def_state")
    cfg = BASE_CONFIG + f"""mcp:
  srv:
    command: ["{sys.executable}", "{srv_py}"]
    env:
      MCP_MODE: deferred
      MCP_STATE: "{state_file}"
"""
    script = {"agents": {"build": [
        {"calls": [call("tool_search", query="invoice billing")]},
        {"calls": [call("mcp_invoke", tool_name="srv_invoice_lookup", arguments={"id": "INV-42"})]},
        {"text": "done"},
    ]}}
    _, _, db, code, out, err, reqs = run_lxa(work, "mcp_def", script, cfg, ["run", "--yes", "lookup invoice"], lxa_bin)
    check(code == 0, f"exit {code}: {err}")
    chat_reqs = [r for r in reqs if r["kind"] == "request"]
    check(len(chat_reqs) == 3, f"expected 3 requests, got {len(chat_reqs)}")
    check("srv_bulk_0" not in chat_reqs[0]["tools"], "35 MCP tools were not deferred")
    check("tool_search" in chat_reqs[0]["tools"] and "mcp_invoke" in chat_reqs[0]["tools"],
          "gateway tools missing when deferred")
    check("<mcp-catalog>" in chat_reqs[0]["last"], f"missing <mcp-catalog>: {chat_reqs[0]['last']}")
    con = sqlite3.connect(db)
    results = [json.loads(r[0])["output"] for r in con.execute(
        "SELECT data FROM entry WHERE kind='tool_result' ORDER BY id").fetchall()]
    con.close()
    check(any("srv_invoice_lookup" in x for x in results), f"BM25 tool_search missed invoice: {results}")
    check(any("INV-42 = $420.00 PAID" in x for x in results), f"mcp_invoke failed: {results}")


def case_subagent_report_cap(work, lxa_bin):
    long_rep = "HEAD_MARKER " + ("x" * 24000) + " TAIL_MARKER"
    script = {"agents": {
        "build": [
            {"calls": [call("task", description="verbose worker", prompt="analyze", agent="general")]},
            {"text": "finished"},
        ],
        "verbose-worker": [{"text": long_rep}],
    }}
    _, _, db, code, out, err, _ = run_lxa(work, "report_cap", script, BASE_CONFIG, ["run", "--yes", "go"], lxa_bin)
    check(code == 0, f"exit {code}: {err}")
    con = sqlite3.connect(db)
    res = con.execute(
        "SELECT data FROM entry WHERE agent_id=(SELECT id FROM agent WHERE label='build') AND kind='tool_result'"
    ).fetchone()
    con.close()
    check(res is not None, "no parent tool_result")
    output = json.loads(res[0])["output"]
    check(len(output) < 8000, f"report was not capped: {len(output)} bytes")
    check("HEAD_MARKER" in output and "TAIL_MARKER" in output, "capped report lost head/tail")
    check("history_read e:" in output, "capped report missing history_read pointer")


def case_compaction_cap_and_ledger(work, lxa_bin):
    cfg = BASE_CONFIG + """compaction:
  auto: true
  max_tokens: 40000
  reserve: 15%
"""
    # 130 KB of output (~33k tokens) is well under 200k model context, but exceeds
    # max_tokens: 40000 (34k trigger), forcing early compaction!
    script = {
        "agents": {"build": [
            {"text_kb": 136, "cached": 1200},
            {"text": "after early compact", "cached": 500},
        ]},
        "summaries": {"build": [
            {"text": "## Objective\nTest.\n## Requirements\nnone\n## Decisions\nnone\n## Work State\ndone\n## Next Move\ngo\n## Relevant Files\nnone\n## Important Context\nok"}
        ]},
    }
    # Pre-seed an active pinned constraint before the second turn triggers compaction.
    d, proj, db, code, out, err, _ = run_lxa(work, "compact_cap", script, cfg, ["run", "--yes", "start"], lxa_bin)
    check(code == 0, f"first run exit {code}: {err}")
    con = sqlite3.connect(db)
    con.execute("INSERT INTO constraint_item(session_id, text, active, created) VALUES (1, 'Keep MIGRATION-TOKEN-99', 1, 1)")
    con.commit()
    tc = con.execute("SELECT tokens_cached FROM agent WHERE label='build'").fetchone()[0]
    con.close()
    check(tc == 1200, f"expected tokens_cached=1200, got {tc}")

    # Second run continues and triggers compaction at max_tokens=40000.
    env = {
        "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
        "HOME": d,
        "XDG_CONFIG_HOME": d,
        "XDG_DATA_HOME": d,
        "LXA_CONFIG": os.path.join(d, "config.yaml"),
        "LXA_DB": db,
        "LXA_SCRIPT": os.path.join(d, "script.json"),
        "LXA_SCRIPT_LOG": os.path.join(d, "requests.log"),
        "LXL_CHECK": "1",
    }
    p = subprocess.run([lxa_bin, "run", "-c", "continue"], cwd=proj, env=env, capture_output=True, text=True, timeout=60)
    check(p.returncode == 0, f"resume exit {p.returncode}: {p.stderr}")
    con = sqlite3.connect(db)
    seg = con.execute("SELECT segment FROM agent WHERE label='build'").fetchone()[0]
    sum_row = con.execute("SELECT data FROM entry WHERE kind='summary'").fetchone()
    con.close()
    check(seg == 1, f"expected segment=1 from max_tokens=40000 compaction, got {seg}")
    check(sum_row is not None, "no summary entry written")
    note = json.loads(sum_row[0]).get("note", "")
    check("Keep MIGRATION-TOKEN-99" in note, f"pinned constraint lost in segment note: {note}")


def main():
    work = tempfile.mkdtemp(prefix="lxa-eff-gate-")
    lxa_dbg = os.path.join(work, "lxa-dbg")
    r = subprocess.run([LXLC, os.path.join(HERE, "lxa.lxl"), "-o", lxa_dbg], capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit("build failed:\n" + r.stdout + r.stderr)
    cases = [
        ("mcp-inline-freeze", case_mcp_inline_freeze),
        ("mcp-deferred-search", case_mcp_deferred_search),
        ("subagent-report-cap", case_subagent_report_cap),
        ("compaction-cap-ledger", case_compaction_cap_and_ledger),
    ]
    failed = 0
    for name, fn in cases:
        t0 = time.time()
        try:
            fn(work, lxa_dbg)
            print(f"{name:<24} ok    {time.time()-t0:5.2f} s", flush=True)
        except Fail as e:
            failed += 1
            print(f"{name:<24} FAIL  {time.time()-t0:5.2f} s  {e}", flush=True)
    if failed == 0:
        subprocess.run(["rm", "-rf", work])
    else:
        print("scratch kept in " + work)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
