#!/usr/bin/env python3
"""scripts/lexplex-dev: a cluster starts, the host reaches a service through the HTTP and
the plain TCP ingress and a database through the latter, and killing a node that does not host it fails no request."""
from __future__ import annotations

from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
import urllib.request

DEV = Path(__file__).resolve().parent.parent / "scripts" / "lexplex-dev"


def free_ports(n: int) -> int:
    while True:
        socks = [socket.socket() for _ in range(n)]
        try:
            socks[0].bind(("127.0.0.1", 0))
            p = socks[0].getsockname()[1]
            for i, s in enumerate(socks[1:], 1):
                s.bind(("127.0.0.1", p + i))
            return p
        except (OSError, OverflowError):
            continue
        finally:
            for s in socks:
                s.close()


def main() -> int:
    port = free_ports(4)
    with tempfile.TemporaryDirectory(prefix="lxdev-") as tmp:
        def dev(*args: str) -> str:
            r = subprocess.run([str(DEV), "--dir", tmp, "--port", str(port), *args],
                               capture_output=True, text=True, timeout=120)
            if r.returncode != 0:
                raise RuntimeError(f"lexplex-dev {' '.join(args)}: {r.stdout}{r.stderr}")
            return r.stdout

        def get(tcp: bool = False) -> str:
            url = f"http://127.0.0.1:{port + 3}/" if tcp else f"http://127.0.0.1:{port + 1}/ingress/dev/demo/"
            return urllib.request.urlopen(url, timeout=5).read().decode()
        try:
            dev("start")
            dev("demo")
            end = time.monotonic() + 10
            while True:
                try:
                    get()
                    break
                except OSError:
                    if time.monotonic() > end:
                        raise
                    time.sleep(0.1)
            time.sleep(0.5)
            seen = {get().split(",")[1] for _ in range(40)}
            if len(seen) < 2:
                raise RuntimeError(f"40 requests all went to one replica: {seen}")
            if "hello" not in get(tcp=True):
                raise RuntimeError("the TCP ingress does not reach the service")
            with socket.create_connection(("127.0.0.1", port + 2), 5) as s:
                s.sendall(b"\0\0\0\x08\x04\xd2\x16\x2f")  # PostgreSQL's SSLRequest
                if s.recv(1) not in (b"N", b"S"):
                    raise RuntimeError("no PostgreSQL server behind the TCP ingress")
            dev("kill", "0")
            end = time.monotonic() + 3
            n = 0
            while time.monotonic() < end:
                get()
                get(tcp=True)
                n += 2
            if "node 0  10.42.0.11  off" not in dev("status"):
                raise RuntimeError("node 0 is not reported as off")
        finally:
            dev("stop", "--wipe")
        left = [p.name for p in Path(tmp).iterdir()]
        if left:
            raise RuntimeError(f"stop --wipe left {left}")
    print(f"PASS test_lexplex_dev ({n} requests after the kill, none failed)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
