#!/usr/bin/env python3
"""Two things about the keys of LexPlex and lexctl. No VM.

An upload by lexctl is signed request by request: no session token is asked for or sent. A
stand-in for the cluster's API records what arrives.

With no random numbers (a seccomp filter makes getrandom fail) lexctl sends nothing and the
node's code stops, where a constant once took their place."""
import ctypes
import json
import os
import platform
import re
import struct
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.dont_write_bytecode = True
import test_kvm_e2e as e2e

ROOT = e2e.REPO_ROOT / "lexell"
USER = ROOT / "kernel-poc" / "user"


def no_getrandom() -> None:
    """In the child, before exec: getrandom answers ENOSYS from here on (x86_64)."""
    stmt = lambda code, jt, jf, k: struct.pack("HBBI", code, jt, jf, k)
    prog = b"".join((stmt(0x20, 0, 0, 0),                    # load the system call's number
                     stmt(0x15, 0, 1, 318),                  # getrandom?
                     stmt(0x06, 0, 0, 0x00050000 | 38),      # return ENOSYS
                     stmt(0x06, 0, 0, 0x7fff0000)))          # allow
    buf = ctypes.create_string_buffer(prog)

    class Fprog(ctypes.Structure):
        _fields_ = [("len", ctypes.c_ushort), ("filter", ctypes.c_void_p)]

    fprog = Fprog(len(prog) // 8, ctypes.cast(buf, ctypes.c_void_p))
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.prctl(38, 1, 0, 0, 0) != 0 or libc.prctl(22, 2, ctypes.byref(fprog), 0, 0) != 0:
        os._exit(99)


def run(cmd: list, broken: bool = False) -> subprocess.CompletedProcess:
    return subprocess.run([str(c) for c in cmd], capture_output=True, text=True, timeout=120,
                          preexec_fn=no_getrandom if broken else None)


def upload(lexctl: Path, key: Path, data: Path, broken: bool = False, clear: bool = True):
    """`admin zones apply` uploads a file as a deploy does; what the stand-in got, per request."""
    got: list[tuple[str, str, dict, int]] = []

    class Api(BaseHTTPRequestHandler):
        def answer(self, body: dict) -> None:
            out = json.dumps(body, separators=(",", ":")).encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(out)))
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(out)

        def serve(self) -> None:
            body = self.rfile.read(int(self.headers.get("Content-Length", "0")))
            got.append((self.command, self.path, {k.lower(): v for k, v in self.headers.items()}, len(body)))
            if self.path == "/status":
                self.answer({"role": "leader", "leaderId": 0})
            elif self.path == "/auth/session":
                self.answer({"ok": True, "token": "a-token"})
            elif self.path == "/cas/missing":
                self.answer({"ok": True, "missing": json.loads(body)["hashes"]})
            else:
                self.answer({"ok": True})

        do_GET = do_POST = serve

        def log_message(self, *args: object) -> None:
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), Api)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        r = run([lexctl, *(["--clear"] if clear else []), "--server", f"127.0.0.1:{server.server_port}", "--key", key,
                 "--team", "dev", "status" if not clear else "admin", *([] if not clear else ["zones", "apply", data])],
                broken)
    finally:
        server.shutdown()
        server.server_close()
    return r, got


def main() -> int:
    if platform.machine() != "x86_64":
        print("SKIP test_lexplex_auth: the filter is written for x86_64")
        return 0
    with tempfile.TemporaryDirectory(prefix="lexplex-auth-") as td:
        tmp = Path(td)
        lexctl, rng = tmp / "lexctl", tmp / "rng"
        srcs = list((ROOT / "lib").glob("*.lxl")) + list((ROOT / "cmd").glob("lex*.lxl")) + list(USER.glob("*.lxl")) + [e2e.LXLC]
        e2e._compile_cached_lxl_bin(ROOT / "cmd" / "lexctl.lxl", "lexctl", lexctl, srcs)
        e2e.run_checked([str(e2e.LXLC), str(USER / "lexplex_rng_test.lxl"), "-O", "-o", str(rng)])
        e2e.run_checked([str(lexctl), "admin", "keygen", "--team", "dev", "--out", str(tmp)])
        os.environ.pop("LEX_TEAM", None)
        data = tmp / "zones.txt"
        data.write_bytes(os.urandom(200_000))

        r, got = upload(lexctl, tmp / "dev.key", data)
        paths = [p for _, p, _, _ in got]
        assert r.returncode == 0, f"upload failed: {r.stdout}{r.stderr}"
        assert "/auth/session" not in paths, f"a session token was asked for: {paths}"
        assert not any("x-lex-session" in h for _, _, h, _ in got), "a session token was sent"
        sent = [(p, h) for _, p, h, _ in got if p.startswith("/cas/")]
        chunks = [n for _, p, _, n in got if p.startswith("/cas/chunk/")]
        assert len(chunks) == 4 and sum(chunks) == 200_000, f"chunks: {chunks}"
        assert all(re.fullmatch("[0-9a-f]{100,}", h.get("x-lex-signature", "")) for _, h in sent), "unsigned upload"
        nonces = [h["x-lex-nonce"] for _, h in sent]
        assert len(set(nonces)) == len(nonces), "a nonce was used twice"
        print(f"PASS upload: {len(sent)} requests, each signed, no token")

        # Without --clear and without a pinned cluster key, a team's lexctl sends nothing.
        os.environ["HOME"] = str(tmp)
        r, got = upload(lexctl, tmp / "dev.key", data, clear=False)
        assert r.returncode != 0 and "cluster.pub" in r.stdout + r.stderr and not got, f"{r.stdout}{r.stderr} {got}"
        print("PASS no pinned cluster key: nothing sent")

        for what in ("key", "nonce", "spawn-id"):
            ok = run([rng, what])
            assert ok.returncode == 0 and ok.stdout.startswith("GOT "), f"{what}: {ok}"
            bad = run([rng, what], broken=True)
            assert bad.returncode == 1 and "GOT" not in bad.stdout and "no random numbers" in bad.stderr, \
                f"{what} without random numbers: {bad.returncode} {bad.stdout!r} {bad.stderr!r}"
        print("PASS without random numbers the node's code stops")

        r, got = upload(lexctl, tmp / "dev.key", data, broken=True)
        assert r.returncode == 1 and "no random numbers" in r.stderr, f"lexctl: {r.returncode} {r.stdout}{r.stderr}"
        assert got == [], f"lexctl sent {[p for _, p, _, _ in got]} without random numbers"
        print("PASS without random numbers lexctl sends nothing")

    # A random value that may be replaced by another is a guessable one.
    for f in [ROOT / "cmd" / "lexctl.lxl", *sorted(USER.glob("lexplex*.lxl"))]:
        found = re.findall(r"randomBytes\([^)]*\)\.unwrapOr.*", f.read_text())
        assert not found, f"{f.name}: {found}"
    print("PASS test_lexplex_auth")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (Exception, AssertionError) as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
