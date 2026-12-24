#!/usr/bin/env python3
"""scripts/lexplex-dev: a cluster starts, the host reaches a service through the HTTP and
the plain TCP ingress and a database through the latter, and killing a node that does not host it fails no request."""
from __future__ import annotations

from pathlib import Path
import random
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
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


def zones(d: Path, dev, port: int) -> None:
    """External addresses: this machine is 10.42.0.1 to the cluster, both ways."""
    yml = d / "demo.yaml"
    base = yml.read_text()

    def deploy(extra: str) -> str:
        yml.write_text(base + extra)
        r = subprocess.run([str(DEV), "--dir", str(d), "ctl", "up", "-f", str(yml)], capture_output=True, text=True, timeout=120)
        return "" if r.returncode == 0 else r.stdout + r.stderr

    def http(path: str = "") -> tuple[int, str]:
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{port + 1}/ingress/dev/demo/{path}", timeout=8) as r:
                return r.status, r.read().decode()
        except urllib.error.HTTPError as e:
            return e.code, e.read().decode()
        except OSError as e:
            return 0, str(e)

    def tcp_open() -> bool:
        try:
            with socket.create_connection(("127.0.0.1", port + 3), 3) as s:
                s.sendall(b"GET / HTTP/1.0\r\n\r\n")
                return b"hello" in s.recv(500)
        except OSError:
            return False

    def expect(what: str, want, ask) -> None:
        end = time.monotonic() + 10
        while (got := ask()) != want:
            if time.monotonic() > end:
                raise RuntimeError(f"{what}: {got!r}, not {want!r}")
            time.sleep(0.2)

    def listener() -> socket.socket:
        """Not on 30000 to 39999, where no service may connect: LexWire's ports."""
        for p in random.sample(range(20000, 30000), 50):
            try:
                return socket.create_server(("127.0.0.1", p))
            except OSError:
                continue
        raise RuntimeError("no free port")

    with listener() as one, listener() as two:
        p1, p2 = one.getsockname()[1], two.getsockname()[1]

        def reach(port_: int, ip: str = "10.42.0.1", kind: str = "tcp"):
            return lambda: http(f"{kind}/{ip}/{port_}")
        expect("no rules, port 1", (200, "errno=0\n"), reach(p1))
        expect("no rules, port 2", (200, "errno=0\n"), reach(p2))
        feed = d / "zones.txt"
        feed.write_text("10.42.0.1 host\n10.42.0.1/33 host\n")
        r = subprocess.run([str(DEV), "--dir", str(d), "ctl", "admin", "zones", "apply", str(feed)], capture_output=True, text=True, timeout=60)
        if r.returncode == 0 or "line 2" not in r.stdout + r.stderr:
            raise RuntimeError(f"a list with an error in it: {r.stdout}{r.stderr}")
        feed.write_text("10.42.0.1 host\n198.51.100.0/24 lab\n2001:db8::/32 lab\n"
                        + "".join(f"{20 + i // 65536}.{i // 256 % 256}.{i % 256}.0/24 t{i % 40}\n" for i in range(200_000)))
        print(dev("ctl", "admin", "zones", "apply", str(feed)).strip())
        if "unknown tag: moon" not in deploy("ingress_from: [moon]\n"):
            raise RuntimeError("a rule with an unknown tag was accepted")
        out = deploy(f"ingress_from: [host]\negress:\n  - to: [host !lab]\n    ports: {p1}\n")
        if out:
            raise RuntimeError(out)
        expect("allowed in, TCP", True, tcp_open)
        expect("egress to the listed port", (200, "errno=0\n"), reach(p1))
        expect("egress to another port", (200, "errno=13\n"), reach(p2))
        expect("egress to another address", (200, "errno=13\n"), reach(p1, "198.51.100.7"))
        expect("egress by UDP", (200, "errno=13\n"), reach(p1, kind="udp"))
        out = deploy("ingress_from: [lab]\n")
        if out:
            raise RuntimeError(out)
        expect("not allowed in, HTTP", 403, lambda: http()[0])
        expect("not allowed in, TCP", False, tcp_open)
        out = deploy("")
        if out:
            raise RuntimeError(out)
        expect("rules gone, HTTP", 200, lambda: http()[0])
        expect("rules gone, TCP", True, tcp_open)
        expect("rules gone, egress", (200, "errno=0\n"), reach(p2))
        feed.unlink()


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
            zones(Path(tmp), dev, port)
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
