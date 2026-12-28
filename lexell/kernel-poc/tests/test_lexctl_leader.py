#!/usr/bin/env python3
"""Does lexctl ask again when the node it asked did nothing? A node that was not the leader,
or lost the leadership before its entry was stored by a majority, answers 503. A stand-in for
the cluster's API answers so twice and then takes the request. No VM."""
import json
import os
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.dont_write_bytecode = True
import test_kvm_e2e as e2e


def run(lexctl: Path, key: Path, reason: str, refusals: int) -> tuple[int, int]:
    posts = 0

    class Api(BaseHTTPRequestHandler):
        def answer(self, status: int, body: dict) -> None:
            data = json.dumps(body, separators=(",", ":")).encode()
            self.send_response(status)
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(data)

        def do_GET(self) -> None:
            self.answer(200, {"role": "leader", "leaderId": 0})

        def do_POST(self) -> None:
            nonlocal posts
            self.rfile.read(int(self.headers.get("Content-Length", "0")))
            posts += 1
            if posts <= refusals:
                self.answer(503, {"ok": False, "error": reason})
            else:
                self.answer(200, {"ok": True})

        def log_message(self, *args: object) -> None:
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), Api)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        r = subprocess.run([str(lexctl), "--clear", "--server", f"127.0.0.1:{server.server_port}", "--key", str(key),
                            "secret", "set", "K", "v"], capture_output=True, text=True, timeout=60)
    finally:
        server.shutdown()
        server.server_close()
    return r.returncode, posts


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-lexctl-") as td:
        tmp = Path(td)
        lexctl = tmp / "lexctl"
        lib = e2e.REPO_ROOT / "lexell"
        srcs = list((lib / "lib").glob("*.lxl")) + list((lib / "cmd").glob("lex*.lxl")) + list((lib / "kernel-poc" / "user").glob("*.lxl")) + [e2e.LXLC]
        e2e._compile_cached_lxl_bin(lib / "cmd" / "lexctl.lxl", "lexctl", lexctl, srcs)
        e2e.run_checked([str(lexctl), "admin", "keygen", "--team", "dev", "--out", str(tmp)])
        os.environ.pop("LEX_TEAM", None)
        bad = 0
        for reason, refusals, want in (("not leader", 2, (0, 3)), ("leadership lost", 2, (0, 3)),
                                       ("quota exceeded", 2, (1, 1)), ("leadership lost", 99, (1, 31))):
            got = run(lexctl, tmp / "dev.key", reason, refusals)
            ok = got == want
            bad += not ok
            print(f"CASE {reason} x{refusals}: exit and requests want={want} got={got} {'ok' if ok else 'MISMATCH'}")
        if bad:
            raise RuntimeError(f"{bad} cases mismatched")
        print("PASS test_lexctl_leader")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
