#!/usr/bin/env python3
"""scripts/lexplex-dev: a cluster starts, the host reaches a service through the HTTP and
the plain TCP ingress and a database through the latter, and killing a node that does not host it fails no request."""
from __future__ import annotations

from pathlib import Path
import json
import os
import random
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request

DEV = Path(__file__).resolve().parent.parent / "scripts" / "lexplex-dev"

import test_kvm_e2e as e2e  # noqa: E402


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


def allow_from(d: Path, dev, port: int) -> None:
    """Another team's service that allow_from names gets in only while its grant allows that."""
    keys = d / "keys"
    base = (keys / "dev_grant.yaml").read_text()

    def grant_dev(extra: str) -> None:
        (keys / "dev_grant.yaml").write_text(base + extra)
        dev("ctl", "admin", "grant", "issue", "-f", str(keys / "dev_grant.yaml"))

    def expect(what: str, errno: int) -> None:
        url = f"http://127.0.0.1:{port + 1}/ingress/dev/demo/tcp/100.64.0.200/8080"
        end = time.monotonic() + 15
        while (got := urllib.request.urlopen(url, timeout=8).read().decode()) != f"errno={errno}\n":
            if time.monotonic() > end:
                raise RuntimeError(f"{what}: {got!r}, not errno={errno}")
            time.sleep(0.2)

    dev("ctl", "admin", "keygen", "--team", "other", "--out", str(keys))
    other = keys / "other_grant.yaml"
    other.write_text("team: other\nteam_id: 2\npub_key_file: other.pub\nmax_qos: latency-sla\nttl_sec: 3600\n")
    dev("ctl", "admin", "grant", "issue", "-f", str(other))
    y = d / "peer.yaml"
    y.write_text(f"team: other\nservice: peer\nrootfs: {d / 'rootfs' / 'demo'}\nentry: /bin/app\ntarget_node: 1\n"
                 "port: 8080\ntarget_port: 18090\nvip: 100.64.0.200\nmemory: 16M\nallow_from: [dev/demo]\n")
    dev("ctl", "--team", "other", "--key", str(keys / "other.key"), "up", "-f", str(y))
    permit = 'allowed_cross_team_egress: ["peer.other.lex"]\n'
    expect("named but not granted", 13)
    grant_dev(permit)
    expect("named and granted", 0)
    grant_dev("")
    expect("the permission taken back", 13)
    grant_dev(permit)
    expect("granted again", 0)
    # The grant runs out, with nothing else changing.
    (keys / "dev_grant.yaml").write_text(base.replace("ttl_sec: 31536000", "ttl_sec: 6") + permit)
    dev("ctl", "admin", "grant", "issue", "-f", str(keys / "dev_grant.yaml"))
    expect("granted for 6 s", 0)
    expect("the grant expired", 13)
    grant_dev("")
    y.unlink()


def drain(d: Path, dev, port: int) -> None:
    """A drained node gets no connections, whichever node is asked, whatever changes in the
    catalog and whichever node restarts, until it is undrained. db is on node 1."""
    def db_answers() -> bool:
        try:
            with socket.create_connection(("127.0.0.1", port + 2), 3) as s:
                s.settimeout(3)
                s.sendall(b"\0\0\0\x08\x04\xd2\x16\x2f")
                return s.recv(1) in (b"N", b"S")
        except OSError:
            return False

    def all_nodes(want: bool, what: str) -> None:
        """Six in a row: the host's connections and requests go to the nodes in turn."""
        end = time.monotonic() + 15
        while [db_answers() for _ in range(6)] != [want] * 6:
            if time.monotonic() > end:
                raise RuntimeError(f"{what}: db {'does not answer' if want else 'still answers'}")
            time.sleep(0.2)

    def shown(want: str, what: str) -> None:
        for _ in range(3):
            out = dev("ctl", "admin", "nodes")
            line = next((x for x in out.splitlines() if x.startswith("node1 ")), "")
            if f"drained={want}" not in line:
                raise RuntimeError(f"{what}: {line!r}, not drained={want}")

    def all_up() -> None:
        end = time.monotonic() + 40
        while dev("status").count("  up") != 3:
            if time.monotonic() > end:
                raise RuntimeError(dev("status"))
            time.sleep(0.3)

    def change_catalog() -> None:
        dev("ctl", "admin", "grant", "issue", "-f", str(d / "keys" / "dev_grant.yaml"))
        time.sleep(1.5)

    all_nodes(True, "before the drain")
    dev("ctl", "admin", "drain", "1")
    all_nodes(False, "drained")
    change_catalog()
    all_nodes(False, "after a catalog change")
    shown("true", "after a catalog change")
    r = subprocess.run([str(DEV), "--dir", str(d), "ctl", "up", "-f", str(d / "db.yaml")], capture_output=True, text=True, timeout=120)
    if r.returncode == 0 or "node 1 is drained" not in r.stdout + r.stderr:
        raise RuntimeError(f"a deploy to a drained node: {r.stdout}{r.stderr}")
    # One at a time, so that there is always a leader; it changes on the way, and the
    # drained node restarts too.
    for i in range(3):
        dev("kill", str(i))
        time.sleep(1)
        dev("boot", str(i))
        all_up()
    change_catalog()
    shown("true", "after every node has restarted")
    all_nodes(False, "after every node has restarted")
    dev("ctl", "admin", "undrain", "1")
    all_nodes(True, "undrained")
    shown("false", "undrained")


def node_ways(d: Path) -> list:
    with socket.socket(socket.AF_UNIX) as s:
        s.connect(str(d / "control.sock"))
        s.sendall(b'{"cmd": "info"}')
        return json.loads(b"".join(iter(lambda: s.recv(65536), b"")))["nodes"]


def uploads(d: Path) -> None:
    """An upload is signed request by request: the cluster takes it, and no token crosses.
    What lexctl sends is recorded on the way and sent again: an image chunk is taken again,
    as it changes nothing, and any other request is refused."""
    nodes = node_ways(d)
    seen: list[tuple[int, bytes, bytes]] = []          # node's port, request, answer

    def whole(sock: socket.socket) -> bytes:
        got = b""
        while chunk := sock.recv(65536):
            got += chunk
            head, sep, body = got.partition(b"\r\n\r\n")
            length = re.search(rb"(?i)content-length: *(\d+)", head)
            if sep and len(body) >= int(length[1] if length else 0):   # a GET names no length
                break
        return got

    def send(api: int, request: bytes) -> bytes:
        with socket.create_connection(("127.0.0.1", api), 15) as up:
            up.sendall(request)
            return whole(up)

    def relay(ln: socket.socket, api: int) -> None:
        while True:
            try:
                c, _ = ln.accept()
                with c:
                    request = whole(c)
                    answer = send(api, request)
                    seen.append((api, request, answer))
                    c.sendall(answer)
            except OSError:
                if ln.fileno() < 0:
                    return

    listeners, ways = [], []
    for n in nodes:
        ln = socket.create_server(("127.0.0.1", 0))
        listeners.append(ln)
        ways.append(f"{n['id']}={n['ip']}=127.0.0.1:{ln.getsockname()[1]}")
        threading.Thread(target=relay, args=(ln, n["api"]), daemon=True).start()
    data = d / "upload.bin"
    data.write_bytes(os.urandom(200_000))              # no zone list: applying it fails
    env = dict(os.environ, LEX_SERVER=f"{nodes[0]['ip']}:9442", LEX_NODE_MAP=",".join(ways),
               LEX_OPERATOR_KEY=str(d / "keys" / "operator_root.key"))
    r = subprocess.run([str(d / "bin" / "lexctl"), "--clear", "admin", "zones", "apply", str(data)],
                       env=env, capture_output=True, text=True, errors="replace", timeout=120)
    data.unlink()
    for ln in listeners:
        ln.close()
    chunks = [x for x in seen if x[1].startswith(b"POST /cas/chunk/")]
    status = [x for x in seen if x[1].startswith(b"GET /status ")]
    if len(chunks) != 4 or not all(b" 200 " in a.split(b"\r\n")[0] for _, _, a in chunks):
        raise RuntimeError(f"upload: {r.stdout}{r.stderr} {[a[:200] for _, _, a in chunks]}")
    if any(b"X-Lex-Session" in q or b"/auth/session" in q for _, q, _ in seen):
        raise RuntimeError("lexctl used a session token")
    for api, request, _ in chunks:
        if b" 200 " not in send(api, request).split(b"\r\n")[0]:
            raise RuntimeError("an image chunk sent again was refused")
    api, request, _ = status[-1]
    answer = send(api, request)
    if b"REPLAY_NONCE" not in answer:
        raise RuntimeError(f"a request sent again was answered: {answer[:300]!r}")


def sessions(d: Path, port: int) -> None:
    """Encrypted sessions: an upload on one, a wrong cluster key, and requests moved about."""
    data = d / "upload.bin"
    data.write_bytes(os.urandom(200_000))
    ways = ",".join(f"{n['id']}={n['ip']}=127.0.0.1:{n['api']}" for n in node_ways(d))
    env = dict(os.environ, LEX_SERVER=f"127.0.0.1:{port}", LEX_NODE_MAP=ways,
               LEX_OPERATOR_KEY=str(d / "keys" / "operator_root.key"))

    def lexctl(*args: str) -> tuple[int, str]:
        r = subprocess.run([str(d / "bin" / "lexctl"), *args], env=env, capture_output=True, text=True,
                           errors="replace", timeout=120)
        return r.returncode, r.stdout + r.stderr
    code, out = lexctl("admin", "zones", "apply", str(data))   # not a zone list: it is uploaded, then refused
    data.unlink()
    if code == 0 or "uploading the list failed" in out or "lexctl admin zones:" in out:
        raise RuntimeError(f"an upload on a session: {out}")
    other = d / "other"
    lexctl("admin", "keygen", "--team", "other", "--out", str(other))
    code, out = lexctl("--cluster-pub", str(other / "other.pub"), "admin", "nodes")
    shutil.rmtree(other)
    if code == 0 or "not a node of this cluster" not in out:
        raise RuntimeError(f"a node under another cluster key: {out}")
    test = d / "session_test"
    kpoc = DEV.parent.parent
    subprocess.run([str(e2e.LXLC), str(kpoc / "user" / "lexplex_session_test.lxl"), "-L", str(kpoc.parent / "lib"),
                    "-O", "-o", str(test)], check=True, capture_output=True, timeout=300)
    r = subprocess.run([str(test), "node", f"127.0.0.1:{port}", str(d / "keys" / "operator_root.key")],
                       capture_output=True, text=True, timeout=120)
    test.unlink()
    if r.returncode != 0:
        raise RuntimeError(f"sessions against a node: {r.stdout}{r.stderr}")
    print(r.stdout.strip())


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
            allow_from(Path(tmp), dev, port)
            drain(Path(tmp), dev, port)
            uploads(Path(tmp))
            sessions(Path(tmp), port)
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
