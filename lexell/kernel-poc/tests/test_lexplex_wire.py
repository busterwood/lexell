#!/usr/bin/env python3
"""No secret, token or log line on the wire where control traffic has to be encrypted
(docs/LEXPLEX_CONTROL_ENCRYPTION.md, section 10).

The three nodes of scripts/lexplex-dev, on the tests' virtual switch, which keeps every
frame from the first boot on. A grant, a team secret set and read back, a service that
reads it, its log lines, an exec and an ffdc capture through the leader for a service on
another node, a session token made and used, and a rejected request that goes to syslog:
none of the secret, the token, the log lines or a private key may be in any frame, and no API call but GET /health and /metrics
may be in clear. Then the cluster is made clear on purpose (allow-clear, every node off,
mesh off) and the same is done in clear: the check has to find each of them, from the
client and between nodes, or it shows nothing."""
from __future__ import annotations

import base64
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import struct
import subprocess
import sys
import tempfile
import time
from importlib.machinery import SourceFileLoader

KPOC = Path(__file__).resolve().parent.parent
dev = SourceFileLoader("lexplex_dev", str(KPOC / "scripts" / "lexplex-dev")).load_module()
e2e, lnet = dev.e2e, dev.lnet

frames: list[bytes] = []
HTTP_REQUEST = re.compile(rb"(?:GET|POST|PUT|DELETE|HEAD) /[^ \r\n]* HTTP/1\.[01]")


def tap() -> None:
    forward = lnet.L2VirtualSwitch._forward_frame

    def keep(self, sock, frame: bytes) -> None:
        frames.append(frame)
        forward(self, sock, frame)
    lnet.L2VirtualSwitch._forward_frame = keep


class Wire:
    """What the frames of one phase carried: TCP put back into streams, so that nothing
    is missed for being split, and every other frame as it is."""

    def __init__(self, got: list[bytes]) -> None:
        self.pieces: list[tuple[str, str, int, int, bytes]] = []    # from, to, ports, bytes
        self.syslog: list[bytes] = []
        self.bytes: dict[str, int] = {}
        streams: dict[tuple, dict[int, bytes]] = {}
        opened: dict[tuple, int] = {}

        def tcp(src: str, dst: str, seg: bytes) -> None:
            sport, dport, seq = struct.unpack_from(">HHI", seg)
            way = (src, dst, sport, dport)
            if seg[13] & 2:
                opened[way] = opened.get(way, 0) + 1    # the same ports, a new connection
            data = seg[(seg[12] >> 4) * 4:]
            if data:
                s = streams.setdefault(way + (opened.get(way, 0),), {})
                if len(data) > len(s.get(seq, b"")):
                    s[seq] = data

        for f in got:
            if len(f) < 34 or f[12:14] != b"\x08\x00":
                self.pieces.append(("?", "?", 0, 0, f))
                continue
            ihl = (f[14] & 15) * 4
            src, dst = (".".join(str(b) for b in f[o:o + 4]) for o in (26, 30))
            ip = f[14:14 + struct.unpack_from(">H", f, 16)[0]]
            seg = ip[ihl:]
            if f[23] == 6 and len(seg) >= 20:
                tcp(src, dst, seg)
                continue
            if f[23] == 17 and len(seg) >= 8:
                sport, dport = struct.unpack_from(">HH", seg)
                self.pieces.append((src, dst, sport, dport, seg[8:]))
                if dport == 5140:
                    self.syslog.append(seg[8:])
                # a clear mesh packet carries a TCP segment of its own
                if dport == 9445 and seg[8:10] == b"LX" and len(seg) >= 44 and seg[10] == 1:
                    tcp(src, dst, seg[24:])
                continue
            self.pieces.append((src, dst, 0, 0, f))
        for (src, dst, sport, dport, _), s in streams.items():
            self.pieces.append((src, dst, sport, dport, b"".join(s[k] for k in sorted(s))))
        for src, dst, sport, dport, data in self.pieces:
            port = str(min((p for p in (sport, dport) if 0 < p < 10000), default=0))
            self.bytes[port] = self.bytes.get(port, 0) + len(data)

    def find(self, marker: bytes) -> set[str]:
        """Where the marker went: "client" for to or from the client, "nodes" for between nodes."""
        forms = [marker, marker.hex().encode()]
        for off in range(3):
            whole = (len(marker) - off) // 3 * 3
            forms.append(base64.b64encode(marker[off:off + whole]))
        found = set()
        for src, dst, _, _, data in self.pieces:
            if any(x in data for x in forms):
                found.add("nodes" if src in dev.IPS and dst in dev.IPS else "client")
        return found

    def clear_calls(self) -> list[str]:
        calls = []
        for src, dst, sport, dport, data in self.pieces:
            if 9442 in (sport, dport):
                for m in HTTP_REQUEST.finditer(data):
                    line = m.group().decode(errors="replace")
                    if not re.match(r"GET /(health|metrics) ", line):
                        calls.append(f"{src} -> {dst}: {line}")
        return calls


class Cluster:
    def __init__(self, d: Path, s) -> None:
        self.d, self.s = d, s
        self.ways = ",".join(f"{i}={dev.IPS[i]}=127.0.0.1:{s.fwd[i][dev.API]}" for i in range(dev.NODES))
        self.env = dict(os.environ, LEX_SERVER=f"{dev.IPS[0]}:{dev.API}", LEX_NODE_MAP=self.ways,
                        LEX_OPERATOR_KEY=str(d / "keys" / "operator_root.key"))
        self.team = dict(self.env, LEX_TEAM="dev", LEX_TEAM_KEY=str(d / "keys" / "dev.key"))
        self.probe = d / "wire_probe"

    def run(self, cmd: list[str], env: dict, timeout: int = 90) -> tuple[int, str]:
        try:
            r = subprocess.run(cmd, env=env, capture_output=True, text=True, errors="replace", timeout=timeout)
        except subprocess.TimeoutExpired:
            return 124, "timed out"
        return r.returncode, r.stdout + r.stderr

    def lexctl(self, *args: str, team: bool = False) -> tuple[int, str]:
        return self.run([str(self.d / "bin" / "lexctl"), *args], self.team if team else self.env)

    def must(self, *args: str, want: str = "", team: bool = False, seconds: float = 25) -> str:
        end = time.monotonic() + seconds
        while True:
            code, out = self.lexctl(*args, team=team)
            if code == 0 and want in out:
                return out
            if time.monotonic() > end:
                raise RuntimeError(f"lexctl {' '.join(args)}: exit {code}, wanted {want!r}: {out[-600:]}")
            time.sleep(0.5)

    def raw(self, node: int, clear: bool, method: str, path: str) -> str:
        """`lexplex ctl raw` at one node, signed with the operator's key."""
        cmd = [str(self.d / "bin" / "lexplex"), "ctl", "--addr", f"127.0.0.1:{self.s.fwd[node][dev.API]}",
               "--key", str(self.d / "keys" / "operator_root.key"), *(["--clear"] if clear else []), "raw", method, path]
        code, out = self.run(cmd, self.env, 30)
        if code != 0:
            raise RuntimeError(f"lexplex ctl raw {method} {path} on node {node}: {out}")
        return out

    def states(self) -> list[tuple[str, str]]:
        code, out = self.lexctl("admin", "control", "status")
        try:
            return [(n["control"], n["mesh"]) for n in json.loads(out)["nodes"]] if code == 0 else []
        except (ValueError, KeyError):
            return []

    def until_states(self, want: tuple[str, str]) -> None:
        end = time.monotonic() + 40
        while self.states() != [want] * dev.NODES:
            if time.monotonic() > end:
                raise RuntimeError(f"the nodes are {self.states()}, not all {want}")
            time.sleep(0.5)

    def work(self, clear: bool) -> tuple[dict[str, bytes], str]:
        """Everything that carries a secret, a token or a log line. Returns what to look
        for on the wire, and which nodes it went between."""
        flag = ["--clear"] if clear else []
        secret = "wsec-" + secrets.token_hex(12)
        arg = "warg-" + secrets.token_hex(12)
        leader = int(json.loads(self.raw(0, clear, "GET", "/status").strip())["leaderId"])
        target = (leader + 1) % dev.NODES
        grant = self.d / "keys" / "dev_grant.yaml"
        self.must(*flag, "admin", "grant", "issue", "-f", str(grant))
        self.must(*flag, "secret", "set", "WIRE_KEY", secret, team=True, want='"ok":true')
        self.must(*flag, "secret", "get", "WIRE_KEY", team=True, want=secret)
        self.must(*flag, "secret", "list", team=True, want="WIRE_KEY")
        time.sleep(1)           # the service's node has applied it
        yml = self.d / "wire.yaml"
        yml.write_text(f"team: dev\nservice: wire\nrootfs: {self.d / 'rootfs' / 'wire'}\nentry: /bin/app\n"
                       f"target_node: {target}\nport: 8095\ntarget_port: 18095\nmemory: 16M\nargs: [\"{arg}\"]\n")
        self.must(*flag, "up", "-f", str(yml), team=True)
        line = secret[::-1]
        # through the leader, which does not run it
        self.must(*flag, "logs", "wire", team=True, want=line)
        self.must(*flag, "exec", "wire", "--", "/bin/app", "show", team=True, want=secret)
        self.must(*flag, "ffdc", "capture", "wire", team=True)

        token = json.loads(self.raw(leader, clear, "POST", "/auth/session").strip())["token"]
        pin = "clear" if clear else str(self.d / "keys" / "cluster.pub")
        # A token is good at the node that made it: each node has a key of its own.
        code, out = self.run([str(self.probe), f"127.0.0.1:{self.s.fwd[leader][dev.API]}", pin, token], self.env, 30)
        if code != 0:
            raise RuntimeError(f"the token was not taken: {out[-400:]}")
        # LexPlex's own log: a request with the wrong key, which a node that is not the
        # syslog host (node 0) rejects and reports there, path and all.
        rejected = "wlog-" + secrets.token_hex(12)
        cmd = [str(self.d / "bin" / "lexplex"), "ctl", "--addr", f"127.0.0.1:{self.s.fwd[1][dev.API]}", "--key",
               str(self.d / "keys" / "dev.key"),
               *(["--clear"] if clear else ["--cluster-pub", str(self.d / "keys" / "cluster.pub")]), "raw", "GET", "/" + rejected]
        code, out = self.run(cmd, self.env, 30)
        if code == 0 or "UNAUTHORIZED" not in out and "FORBIDDEN" not in out and "SIGNATURE" not in out:
            raise RuntimeError(f"a request with the wrong key: exit {code}: {out[-400:]}")
        self.must(*flag, "remove", "wire", team=True, want='"nodesNotReached":[]')
        time.sleep(1)
        return ({"secret": secret.encode(), "log line": line.encode(), "deploy argument": arg.encode(),
                 "session token": token.encode(), "syslog line": rejected.encode()},
                f"leader {leader}, service on node {target}")


def private_keys(d: Path) -> dict[str, bytes]:
    out = {}
    for name in ("operator_root.key", "dev.key", "node0_seed.key", "node1_seed.key", "node2_seed.key"):
        text = (d / "keys" / name).read_text().strip()
        out[name] = bytes.fromhex(text)[:32]
    return out


def main() -> int:
    tap()
    failed: list[str] = []
    with tempfile.TemporaryDirectory(prefix="lxwire-") as tmp:
        d = Path(tmp)
        dev.build(d)
        root = d / "rootfs" / "wire"
        (root / "bin").mkdir(parents=True)
        e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
                         str(KPOC / "userspace" / "wire_app.c"), "-o", str(root / "bin" / "app")])
        e2e.run_checked([str(e2e.LXLC), str(KPOC / "user" / "lexplex_wire_probe.lxl"), "-L",
                         str(e2e.REPO_ROOT / "lexell" / "lib"), "-o", str(d / "wire_probe")])
        (d / "keys" / "dev_grant.yaml").write_text(
            "team: dev\nteam_id: 1\npub_key_file: dev.pub\nmax_memory: 512M\nmax_replicas: 16\nmax_tasks: 64\n"
            "max_qos: latency-sla\nttl_sec: 31536000\nallowed_ingress_ports: [80, 8080]\n")
        s = dev.Server(d, 0)
        try:
            c = Cluster(d, s)
            c.until_states(("sealed", "on"))
            marks, where = c.work(False)
            required = Wire(frames[:])
            print(f"required: {where}; {len(frames)} frames, bytes by port {required.bytes}")
            for name, m in {**marks, **private_keys(d)}.items():
                got = required.find(m)
                print(f"   {name}: {'not on the wire' if not got else 'IN CLEAR, ' + ' and '.join(sorted(got))}")
                if got:
                    failed.append(f"required: {name} in clear ({', '.join(sorted(got))})")
            calls = required.clear_calls()
            print(f"   API calls in clear, but for /health and /metrics: {len(calls)} {calls[:8]}")
            if calls:
                failed.append(f"required: API calls in clear: {calls[:8]}")
            print(f"   syslog datagrams in clear: {len(required.syslog)} {[x[:120] for x in required.syslog[:6]]}")

            c.must("admin", "control", "allow-clear", want='"ok":true')
            for i in range(dev.NODES):
                c.must("admin", "control", "off", str(i), want="in clear until")
            for i in range(dev.NODES):
                c.must("admin", "mesh", "off", str(i), want='"ok":true')
            c.until_states(("off", "off"))
            frames.clear()
            marks, where = c.work(True)
            clear = Wire(frames[:])
            print(f"clear on purpose: {where}; {len(frames)} frames, bytes by port {clear.bytes}")
            # The client sends the secret, reads it back and reads the log; the leader and
            # the service's node pass on the log and the exec's output, and the deploy.
            expect = {"secret": {"client", "nodes"}, "log line": {"client", "nodes"},
                      "deploy argument": {"client", "nodes"}, "session token": {"client"},
                      "syslog line": {"client", "nodes"}}
            for name, m in marks.items():
                got = clear.find(m)
                print(f"   {name}: found {' and '.join(sorted(got)) or 'nowhere'}")
                if not expect[name] <= got:
                    failed.append(f"clear: the check did not find the {name}: {sorted(got)}, expected {sorted(expect[name])}")
            calls = clear.clear_calls()
            print(f"   API calls in clear: {len(calls)}")
            if not calls:
                failed.append("clear: the check saw no API call")
        finally:
            for i in range(dev.NODES):
                s.kill(i)
            s.gw.kill()
            s.gw.wait()
            s.sw.stop()
    for f in failed:
        print("FAILED:", f)
    print("PASS" if not failed else "FAIL")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
