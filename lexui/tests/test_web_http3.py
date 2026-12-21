#!/usr/bin/env python3
"""End-to-end check for the built-in LexUI HTTP/3 web surface.

Starts lexui-host-headless with --listen, verifies the HTML/JS assets, the
LXWF frame stream, input POSTs, HTTP/2 fallback + Alt-Svc, and HTTP/3 when
curl has nghttp3 support.
"""

from __future__ import annotations

import os
from pathlib import Path
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parent.parent.parent
HOST = Path(os.environ.get("LEXUI_HOST_HEADLESS", ROOT / "lexui" / "out" / "lexui-host-headless"))


def free_port() -> int:
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


def curl(*args: str, input_bytes: bytes | None = None) -> subprocess.CompletedProcess[bytes]:
    return subprocess.run(
        ["curl", "-sk", *args],
        input=input_bytes,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )


def has_http3() -> bool:
    r = subprocess.run(["curl", "--version"], capture_output=True, text=True, check=False)
    return r.returncode == 0 and "nghttp3" in r.stdout


def main() -> int:
    if not HOST.is_file():
        print(f"FAIL: missing {HOST}; run lexui/tools/build.sh first", file=sys.stderr)
        return 2
    if shutil.which("openssl") is None or shutil.which("curl") is None:
        print("FAIL: openssl and curl are required", file=sys.stderr)
        return 2

    with tempfile.TemporaryDirectory(prefix="lexui-web-test-") as td:
        tmp = Path(td)
        cert = tmp / "srv.pem"
        key = tmp / "srv.key"
        r = subprocess.run([
            "openssl", "req", "-x509", "-newkey", "ec",
            "-pkeyopt", "ec_paramgen_curve:prime256v1",
            "-keyout", str(key), "-out", str(cert),
            "-days", "1", "-nodes", "-subj", "/CN=localhost",
            "-addext", "subjectAltName=DNS:localhost,IP:127.0.0.1",
        ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
        if r.returncode != 0:
            print("FAIL: could not generate test certificate", file=sys.stderr)
            return 2

        port = free_port()
        base = f"https://127.0.0.1:{port}"
        proc = subprocess.Popen(
            [str(HOST), "--headless", "--no-pty", "--listen", f"127.0.0.1:{port}",
             "--tls-cert", str(cert), "--tls-key", str(key)],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True,
        )
        try:
            ready = False
            for _ in range(100):
                if proc.poll() is not None:
                    out = proc.stdout.read() if proc.stdout else ""
                    print(f"FAIL: host exited early: {out}", file=sys.stderr)
                    return 1
                rr = curl("--http2", "--max-time", "1", base + "/")
                if rr.returncode == 0 and b"Taskman" in rr.stdout:
                    ready = True
                    break
                time.sleep(0.05)
            if not ready:
                print("FAIL: host web listener did not become ready", file=sys.stderr)
                return 1

            # 1. Page + assets over HTTP/2 fallback, with Alt-Svc h3.
            h2 = curl("--http2", "--max-time", "3", "-D", "-", base + "/")
            h2head = h2.stdout.split(b"\r\n\r\n", 1)[0].lower()
            if b"http/2 200" not in h2head or b"content-type: text/html" not in h2head:
                print("FAIL: HTTP/2 page response is wrong", file=sys.stderr)
                return 1
            if b"alt-svc: h3=" not in h2head:
                print("FAIL: HTTP/2 response does not advertise Alt-Svc h3", file=sys.stderr)
                return 1
            js = curl("--http2", "--max-time", "3", base + "/app.js")
            if js.returncode != 0 or b"WebGL2" not in js.stdout or b"drainAcc" not in js.stdout:
                print("FAIL: /app.js asset is missing or wrong", file=sys.stderr)
                return 1

            # 2. Input POST over HTTP/2 fallback.
            inp = curl("--http2", "--max-time", "3", "-X", "POST",
                       "-H", "Content-Type: application/x-www-form-urlencoded",
                       "--data", "t=move&x=12&y=34&mods=0", base + "/api/input")
            if inp.returncode != 0 or inp.stdout != b"ok":
                print("FAIL: HTTP/2 input POST failed", file=sys.stderr)
                return 1

            # 2b. Browser viewport resize drives host layout dimensions.
            rz = curl("--http2", "--max-time", "3", "-X", "POST",
                      "-H", "Content-Type: application/x-www-form-urlencoded",
                      "--data", "t=resize&w=800&h=600&scale=1000", base + "/api/input")
            if rz.returncode != 0 or rz.stdout != b"ok":
                print("FAIL: resize input POST failed", file=sys.stderr)
                return 1
            resized = False
            for _ in range(20):
                stream = curl("--http2", "--max-time", "1", base + "/stream")
                data = stream.stdout
                if len(data) >= 48:
                    magic, ver, kind, flags, seq, w, h, bg, ni, nc, na, nim, plen = (
                        struct.unpack_from("<IHBBQIIIIIIII", data, 0)
                    )
                    if magic == 0x4657584C and w == 800 and h == 600:
                        resized = True
                        break
                time.sleep(0.05)
            if not resized:
                print("FAIL: host did not resize its rendered frame to 800x600", file=sys.stderr)
                return 1

            # 3. HTTP/3 GET, stream, and input when curl supports nghttp3.
            if has_http3():
                h3 = curl("--http3-only", "--max-time", "5", "-D", "-", base + "/")
                h3head = h3.stdout.split(b"\r\n\r\n", 1)[0].lower()
                if h3.returncode != 0 or b"http/3 200" not in h3head:
                    print("FAIL: HTTP/3 page response failed", file=sys.stderr)
                    return 1
                h3in = curl("--http3-only", "--max-time", "5", "-X", "POST",
                            "-H", "Content-Type: application/x-www-form-urlencoded",
                            "--data", "t=move&x=56&y=78&mods=0", base + "/api/input")
                if h3in.returncode != 0 or h3in.stdout != b"ok":
                    print("FAIL: HTTP/3 input POST failed", file=sys.stderr)
                    return 1
                stream = curl("--http3-only", "--max-time", "1", base + "/stream")
                data = stream.stdout
                if len(data) < 48:
                    print("FAIL: HTTP/3 stream returned no frame", file=sys.stderr)
                    return 1
                magic, ver, kind, flags, seq, w, h, bg, n_inst, n_clip, n_atlas, n_img, plen = (
                    struct.unpack_from("<IHBBQIIIIIIII", data, 0)
                )
                if magic != 0x4657584C or ver != 1 or kind not in (0, 1):
                    print("FAIL: bad LXWF header on HTTP/3 stream", file=sys.stderr)
                    return 1
                if w <= 0 or h <= 0 or n_inst <= 0 or n_clip <= 0 or plen <= 0:
                    print("FAIL: empty LXWF frame header", file=sys.stderr)
                    return 1
                if 48 + plen > len(data):
                    print(f"FAIL: truncated LXWF frame ({len(data)} < 48+{plen})", file=sys.stderr)
                    return 1
                print(f"PASS HTTP/3: frame seq={seq} {w}x{h} inst={n_inst} clips={n_clip} atlas={n_atlas}")
            else:
                print("SKIP HTTP/3 (curl lacks nghttp3); HTTP/2 fallback passed")

            # 4. Unknown input type is rejected.
            bad = curl("--http2", "--max-time", "3", "-X", "POST",
                       "-H", "Content-Type: application/x-www-form-urlencoded",
                       "--data", "t=nope", base + "/api/input")
            if bad.returncode != 0 or b"400" not in bad.stdout:
                print("FAIL: unknown input type should return 400", file=sys.stderr)
                return 1

            print("PASS: LexUI web server HTTP/3 + HTTP/2 fallback, assets, stream, input")
            return 0
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=3)


if __name__ == "__main__":
    raise SystemExit(main())
