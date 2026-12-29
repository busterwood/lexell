#!/usr/bin/env python3
"""Gate 64: LexPlex brings services back, and can be rid of them. On the developer
cluster (scripts/lexplex-dev), from the host:
  - a deploy whose spawn call was lost (the node was off) starts when the node is back;
  - a node that was killed runs its services again, without a new deploy;
  - a process that crashes is started again, one that exits with 0 is not;
  - a replica that is down gets no connections;
  - a team cannot take a node's port from another team's service;
  - `lexctl rollback` takes the previous image and leaves the rest as deployed;
  - `lexctl remove` takes a service away for good, also from a node that was off;
  - a service's extra_ports are reached from another node like its main port, by the callers
    its rules admit, also after a redeploy, a rollback and restarts;
  - a revoked team's service is not started when its node restarts;
  - a program in a service lowers its class and comes back, never above what it was
    deployed with; no class named is interactive;
  - a program of a service has descriptors 0, 1 and 2 and nothing else of the daemon's,
    also restarted or started by `lexctl exec`, which says when it fails;
  - a grant's share of the link and urgent allowance reach the kernel of every node;
  - a node's link speed and a service's cap reach the kernel of every node, also one that
    restarts, a cap holds what the service sends, and bad values are refused;
  - they and the shares hold after the kernel was upgraded while it ran, and after a rollback,
    also to a kernel that lays its send queues out otherwise; what waited goes on;
  - after that no interrupt or exception leads into the old kernel, and a kernel that would
    leave some there is refused;
  - a team's users are its own: a grant that would share them with another team or with
    the system is refused."""
from __future__ import annotations

import hashlib
from importlib.machinery import SourceFileLoader
import json
import os
from pathlib import Path
import re
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request

TESTS = Path(__file__).resolve().parent
sys.path.insert(0, str(TESTS))
import test_kvm_e2e as e2e  # noqa: E402
import test_lexplex_dev as devtest  # noqa: E402

DEV = TESTS.parent / "scripts" / "lexplex-dev"


class Cluster:
    def __init__(self, d: Path) -> None:
        self.d = d
        self.port = devtest.free_ports(4)

    def dev(self, *args: str, ok: bool = True) -> str:
        r = subprocess.run([str(DEV), "--dir", str(self.d), "--port", str(self.port), *args],
                           capture_output=True, text=True, timeout=120)
        if ok and r.returncode != 0:
            raise RuntimeError(f"lexplex-dev {' '.join(args)}: {r.stdout}{r.stderr}")
        return r.stdout + r.stderr

    def as_operator(self, *args: str) -> str:
        """lexctl with no team, which `lexplex-dev ctl` does not do."""
        dev = SourceFileLoader("lexplex_dev", str(DEV)).load_module()
        info = dev.ask(self.d, "info")
        up = [n for n in info["nodes"] if n["answers"]]
        env = {k: v for k, v in os.environ.items() if k not in ("LEX_TEAM", "LEX_TEAM_KEY")}
        env.update(LEX_SERVER=f"{up[0]['ip']}:{dev.API}",
                   LEX_NODE_MAP=",".join(f"{n['id']}={n['ip']}=127.0.0.1:{n['api']}" for n in info["nodes"]),
                   LEX_OPERATOR_KEY=str(self.d / "keys" / "operator_root.key"))
        r = subprocess.run([str(self.d / "bin" / "lexctl"), *args], env=env, capture_output=True, text=True, timeout=120)
        if r.returncode != 0:
            raise RuntimeError(f"lexctl {' '.join(args)}: {r.stdout}{r.stderr}")
        return r.stdout

    def get(self, svc: str, path: str = "", team: str = "dev", timeout: float = 5) -> tuple[int, str]:
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{self.port + 1}/ingress/{team}/{svc}/{path}", timeout=timeout) as r:
                return r.status, r.read().decode()
        except urllib.error.HTTPError as e:
            return e.code, e.read().decode()
        except OSError as e:
            return 0, str(e)

    def console(self, node: int) -> str:
        return (self.d / f"node{node}" / "console.log").read_text(errors="replace")

    def manifest(self, name: str, node: int, replicas: int, target_port: int, team: str = "dev", extra: str = "") -> Path:
        root = self.d / "rootfs" / name
        (root / "bin").mkdir(parents=True, exist_ok=True)
        (root / "tmp").mkdir(exist_ok=True)
        shutil.copy2(self.d / "gate64_app", root / "bin" / "app")
        y = self.d / f"{name}.yaml"
        y.write_text(f"team: {team}\nservice: {name}\nrootfs: {root}\nentry: /bin/app\ntarget_node: {node}\n"
                     f"replicas: {replicas}\nport: 8080\ntarget_port: {target_port}\nmemory: 16M\nexpose_ingress: true\n" + extra)
        return y


def until(what: str, seconds: float, ask):
    end = time.monotonic() + seconds
    while True:
        got = ask()
        if got:
            return got
        if time.monotonic() > end:
            raise RuntimeError(f"timed out: {what}")
        time.sleep(0.2)


def answers(c: Cluster, svc: str, team: str = "dev"):
    st, body = c.get(svc, team=team)
    m = re.match(r"ok port (\d+) pid (\d+)", body)
    return (int(m[1]), int(m[2])) if st == 200 and m else None


def deploy(c: Cluster, name: str, node: int, replicas: int, port: int) -> None:
    c.dev("ctl", "up", "-f", str(c.manifest(name, node, replicas, port)))
    until(f"{name} answers", 10, lambda: answers(c, name))


def node_back(c: Cluster, node: int) -> None:
    until(f"node {node} answers", 40, lambda: re.search(rf"^node {node} .* up$", c.dev("status"), re.M))


def lost_spawn_call(c: Cluster) -> None:
    c.dev("kill", "2")
    out = c.dev("ctl", "up", "-f", str(c.manifest("late", 2, 1, 18083)), ok=False)
    if answers(c, "late"):
        raise RuntimeError(f"deployed on a node that is off: {out}")
    c.dev("boot", "2")
    node_back(c, 2)
    until("the deploy whose spawn call was lost", 20, lambda: answers(c, "late"))


def node_restart(c: Cluster) -> None:
    deploy(c, "web", 1, 1, 18080)
    c.dev("kill", "1")
    time.sleep(1)
    c.dev("boot", "1")
    node_back(c, 1)
    until("web after its node's restart, with no new deploy", 20, lambda: answers(c, "web"))


def crash_and_exit(c: Cluster) -> None:
    deploy(c, "crash", 1, 1, 18084)
    for how in ("crash", "exit/3"):
        _, pid = until("crash answers", 10, lambda: answers(c, "crash"))
        c.get("crash", how)
        until(f"a new process after {how}", 8, lambda: (a := answers(c, "crash")) and a[1] != pid)
    logs = c.dev("ctl", "logs", "crash")
    for want in ("killed by signal 11", "exited with status 3", "restarting in"):
        if want not in logs:
            raise RuntimeError(f"the log does not say {want!r}:\n{logs}")
    c.get("crash", "exit/0")
    time.sleep(2)
    if answers(c, "crash"):
        raise RuntimeError("a process that exited with 0 was started again")
    logs = c.dev("ctl", "logs", "crash")
    if "finished" not in logs:
        raise RuntimeError(f"the log does not say that it finished:\n{logs}")


def down_replica(c: Cluster) -> None:
    deploy(c, "two", 2, 2, 18086)
    both = lambda: {(answers(c, "two") or (0, 0))[0] for _ in range(8)} == {18086, 18087}
    until("both replicas", 10, both)
    c.get("two", "crash")                                   # one of them, started again at once
    time.sleep(0.5)
    until("the crashed replica to get requests again", 10, both)
    st, body = c.get("two", "break")
    if st != 200:
        raise RuntimeError(f"/break: {st} {body}")
    broken = int(re.match(r"ok port (\d+)", body)[1])
    time.sleep(1.5)
    got = [c.get("two") for _ in range(40)]
    bad = [g for g in got if g[0] != 200 or f"port {broken} " in g[1]]
    if bad:
        raise RuntimeError(f"{len(bad)} of 40 requests did not reach the replica that is up: {bad[:3]}")


def second_team(c: Cluster) -> list[str]:
    """Grants team qa, and returns the lexctl arguments that act as it."""
    keys = c.d / "qa"
    if not keys.exists():
        e2e.run_checked([str(c.d / "bin" / "lexctl"), "admin", "keygen", "--team", "qa", "--out", str(keys),
                         "--cluster-pub", str(c.d / "keys" / "cluster.pub")])
        grant = keys / "grant.yaml"
        grant.write_text(f"team: qa\nteam_id: 2\npub_key_file: {keys / 'qa.pub'}\nmax_memory: 512M\n"
                         "max_replicas: 16\nmax_tasks: 64\nmax_qos: latency-sla\nttl_sec: 31536000\n"
                         "allowed_ingress_ports: [8080]\n")
        c.dev("ctl", "admin", "grant", "issue", "-f", str(grant))
    return ["ctl", "--team", "qa", "--key", str(keys / "qa.key")]


def port_takeover(c: Cluster) -> None:
    deploy(c, "owner", 1, 2, 18092)
    qa = second_team(c)
    before = until("owner answers", 10, lambda: answers(c, "owner"))
    # Enough answers that both replicas are always among them: with 8 one was sometimes missed.
    pids = lambda: {answers(c, "owner") for _ in range(40)}
    owned = pids()
    # Its second replica's port, so the range and not the first port decides.
    out = c.dev(*qa, "up", "-f", str(c.manifest("squat", 1, 1, 18093, team="qa")), ok=False)
    if "PORT_TAKEN" not in out or "owner" in out:
        raise RuntimeError(f"deploying on another team's port: {out}")
    time.sleep(1.5)
    if pids() != owned:
        raise RuntimeError(f"another team's deploy replaced the service: {before} {owned} -> {pids()}")
    # Two teams at the same moment: one gets the port, and keeps it.
    lexctl = [str(DEV), "--dir", str(c.d), "--port", str(c.port)]
    both = [subprocess.Popen([*lexctl, *as_team, "up", "-f", str(c.manifest(name, 2, 1, 18095, team=team))],
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            for team, name, as_team in (("dev", "first", ["ctl"]), ("qa", "second", qa))]
    outs = [p.communicate(timeout=120)[0] for p in both]
    won = [p.returncode == 0 for p in both]
    if sorted(won) != [False, True] or "PORT_TAKEN" not in outs[won.index(False)]:
        raise RuntimeError(f"two deploys on one port: {[p.returncode for p in both]} {outs}")
    name, team = ("first", "dev") if won[0] else ("second", "qa")
    _, pid = until(f"{name} answers", 10, lambda: answers(c, name, team))
    time.sleep(1.5)
    if (answers(c, name, team) or (0, 0))[1] != pid:
        raise RuntimeError(f"the deploy that got the port lost it: {outs}")
    # Either may win: the cases after this find dev with the same replicas each time.
    c.dev(*(["ctl"] if team == "dev" else qa), "remove", name)


def what_runs(c: Cluster, svc: str):
    """(port, uid, image version, argument) as the service itself says."""
    st, body = c.get(svc)
    m = re.match(r"ok port (\d+) pid \d+ uid (\d+) ver (\S+) tag (\S+)", body)
    return (int(m[1]), int(m[2]), m[3], m[4]) if st == 200 and m else None


def rollback(c: Cluster) -> None:
    for version in ("one", "two"):
        y = c.manifest("back", 2, 1, 18096)
        y.write_text(y.read_text() + 'args: ["18096", "kept"]\n')
        (c.d / "rootfs" / "back" / "version").write_text(version + "\n")
        c.dev("ctl", "up", "-f", str(y))
        until(f"version {version}", 10, lambda: (w := what_runs(c, "back")) and w[2] == version)
    port, uid, _, tag = what_runs(c, "back")
    if (port, tag) != (18096, "kept"):
        raise RuntimeError(f"deployed: {what_runs(c, 'back')}")
    for who, want in (("the team", "one"), ("the operator", "two")):
        c.dev("ctl", "rollback", "back") if who == "the team" else c.as_operator("rollback", "dev/back")
        got = until(f"rollback by {who}", 10, lambda: (w := what_runs(c, "back")) and w[2] == want and w)
        if got != (port, uid, want, "kept"):
            raise RuntimeError(f"rolled back by {who}: {got}, deployed as port {port} uid {uid} tag kept")


def remove(c: Cluster) -> None:
    deploy(c, "stays", 2, 1, 18088)
    deploy(c, "gone", 2, 1, 18089)
    deploy(c, "here", 1, 1, 18090)
    other = c.dev("ctl", "remove", "other/gone", ok=False)
    if "CROSS_TEAM_ACCESS" not in other:
        raise RuntimeError(f"removing another team's service: {other}")
    c.dev("ctl", "remove", "here")
    until("here is gone", 5, lambda: c.get("here")[0] == 404)
    listed = c.dev("ctl", "status")
    if "dev/here" in listed:
        raise RuntimeError(f"a removed service is still listed:\n{listed}")
    again = c.dev("ctl", "remove", "here", ok=False)
    if "not found" not in again:
        raise RuntimeError(f"removing it twice: {again}")
    # While its node is off.
    c.dev("kill", "2")
    c.dev("ctl", "remove", "gone")
    booted = len(c.console(2))
    c.dev("boot", "2")
    node_back(c, 2)
    until("stays is back", 20, lambda: answers(c, "stays"))   # the node has started what it should
    time.sleep(2)
    since = c.console(2)[booted:]
    if "started dev/gone" in since or c.get("gone")[0] != 404:
        raise RuntimeError(f"a service removed while its node was off came back: {c.get('gone')}\n{since[-2000:]}")
    if "dev/gone" in c.dev("ctl", "status"):
        raise RuntimeError("dev/gone is still listed")
    # The name is free again.
    deploy(c, "here", 1, 1, 18090)


def revoked_team(c: Cluster) -> None:
    qa = second_team(c)
    c.dev(*qa, "up", "-f", str(c.manifest("banned", 1, 1, 18097, team="qa")))
    until("banned answers", 10, lambda: answers(c, "banned", "qa"))
    deploy(c, "kept", 1, 1, 18098)
    c.dev("ctl", "admin", "grant", "revoke", "qa")
    c.dev("kill", "1")
    booted = len(c.console(1))
    c.dev("boot", "1")
    node_back(c, 1)
    until("kept is back", 20, lambda: answers(c, "kept"))   # the node has started what it should
    time.sleep(2)
    since = c.console(1)[booted:]
    if "started qa/banned" in since or "not starting qa/banned" not in since:
        raise RuntimeError(f"a revoked team's service after a restart:\n{since[-2000:]}")


def class_team(c: Cluster, name: str, team_id: int, lines: str) -> list[str]:
    """Grants a team, and returns the lexctl arguments that act as it."""
    keys = c.d / name
    if not keys.exists():
        e2e.run_checked([str(c.d / "bin" / "lexctl"), "admin", "keygen", "--team", name, "--out", str(keys),
                         "--cluster-pub", str(c.d / "keys" / "cluster.pub")])
        grant = keys / "grant.yaml"
        grant.write_text(f"team: {name}\nteam_id: {team_id}\npub_key_file: {keys / (name + '.pub')}\n"
                         f"max_memory: 512M\nmax_replicas: 16\nmax_tasks: 64\nttl_sec: 31536000\n{lines}")
        c.dev("ctl", "admin", "grant", "issue", "-f", str(grant))
    return ["ctl", "--team", name, "--key", str(keys / f"{name}.key")]


def class_yaml(c: Cluster, name: str, team: str, node: int, port: int, qos: str, urgent: str) -> Path:
    root = c.d / "rootfs" / "class"
    if not root.exists():
        (root / "bin").mkdir(parents=True)
        (root / "tmp").mkdir()
        shutil.copy2(c.d / "gate64_class", root / "bin" / "app")
        shutil.copy2(c.d / "gate64_class", root / "bin" / "suid")
        (root / "bin" / "suid").chmod(0o4755)
    y = c.d / f"{name}.yaml"
    y.write_text((f"team: {team}\n" if team else "") + f"service: {name}\nrootfs: {root}\nentry: /bin/app\n"
                 f"target_node: {node}\nport: 8080\ntarget_port: {port}\nmemory: 16M\n"
                 + (f"qos: {qos}\n" if qos else "") + f'args: ["{port}", "{urgent}"]\n')
    return y


def operator_ctl(c: Cluster, *args: str) -> str:
    """`lexplex ctl`, for what lexctl cannot say: it gives an operator's service no id."""
    dev = SourceFileLoader("lexplex_dev", str(DEV)).load_module()
    end = time.monotonic() + 15
    while True:
        out = []
        for n in dev.ask(c.d, "info")["nodes"]:
            r = subprocess.run([str(c.d / "bin" / "lexplex"), "ctl", *args, "--addr", f"127.0.0.1:{n['api']}",
                                "--key", str(c.d / "keys" / "operator_root.key")],
                               capture_output=True, text=True, timeout=60)
            if r.returncode == 0:
                return r.stdout
            out.append(r.stdout + r.stderr)
        # During an election no node takes it, and none has done anything; lexctl waits too.
        if time.monotonic() > end or not all("not leader" in o for o in out):
            break
        time.sleep(0.3)
    raise RuntimeError(f"lexplex ctl {' '.join(args)}: {' | '.join(out)}")


def class_report(logs) -> dict[str, int]:
    until("the report", 20, lambda: "R done=1" in logs())
    return {k: int(v) for k, v in re.findall(r"R ([\w.]+)=(-?\d+)", logs())}


EPERM, EACCES = 1, 13


def class_wanted(ceiling: int, tenant: bool) -> dict[str, int]:
    """What the probe must report in a service deployed with this class."""
    at = lambda q: max(q, ceiling)
    want = {"start": ceiling, "nice10": 3, "nice0": at(2), "idle": 3, "be": at(2),
            "set2.rc": 0, "set2": at(2), "flags": at(2), "fork": at(2), "thread": at(2), "exec": at(2),
            "sibling": at(2), "sibling.rc": 0}
    # 1 is asked with the privilege, or back to what the service was deployed with; 0 never.
    want.update({"set1.rc": 0 if ceiling == 1 else EPERM, "set1": at(1) if ceiling == 1 else at(2),
                 "set0.rc": EPERM, "set0": 3})
    if not tenant:
        want["rt"] = at(1)          # root in an operator's service without an id: no higher either
    if tenant:
        want.update({"others": 0, "setuid.rc": EPERM, "setreuid.rc": EPERM, "setresuid.rc": EPERM,
                     "negative.rc": EACCES, "nice": 0, "rt.rc": EPERM})
    return want


def class_ceiling(c: Cluster) -> None:
    e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror", "-pthread",
                     str(TESTS.parent / "userspace" / "gate64_class.c"), "-o", str(c.d / "gate64_class")])
    lowest = class_team(c, "low", 3, "max_qos: batch\n")
    crit = class_team(c, "crit", 4, "max_qos: critical\n")
    bad: list[str] = []

    out = c.dev("ctl", "up", "-f", str(class_yaml(c, "fast", "dev", 2, 18100, "latency-sla", "")))
    urgent = re.search(r"vip=([\d.]+):8080", out)[1]
    fast = class_report(lambda: c.dev("ctl", "logs", "fast"))
    reports = {"fast": (fast, 1, True)}

    # Not all on one node: each takes one of a core's few pipes for its log.
    for name, team, args, node, qos, ceiling in (
            ("batch", "dev", ["ctl"], 1, "batch", 3), ("plain", "dev", ["ctl"], 0, "", 2),
            ("slow", "low", lowest, 0, "", 3), ("zero", "crit", crit, 0, "critical", 1)):
        at = 18101 + len(reports)
        out = c.dev(*args, "up", "-f", str(class_yaml(c, name, team, node, at, qos, urgent if team == "dev" else "")), ok=False)
        if "deployed service=" not in out:
            bad.append(f"{name}: not deployed: {out.strip()}")
            continue
        reports[name] = (class_report(lambda: c.dev(*args, "logs", name)), ceiling, True)
    for name, qos, ceiling in (("opbatch", "batch", 3), ("opplain", "", 2), ("opcrit", "critical", 1)):
        at = 18101 + len(reports)
        c.as_operator("up", "-f", str(class_yaml(c, name, "", 0, at, qos, "")))
        reports[name] = (class_report(lambda: c.as_operator("logs", name)), ceiling, False)

    # An operator's service with a service id, which has a user of its own. The image is
    # the one the team's services have.
    listed = operator_ctl(c, "raw", "GET", "/services")
    specs = {r["name"]: r["spec"] for r in json.loads(listed[listed.index("{"):listed.rindex("}") + 1])["services"]}
    image = re.search(r"hash=([0-9a-f]+)", specs["dev/batch"])[1]
    operator_ctl(c, "deploy", json.dumps({
        "name": "opid", "manifestHash": image, "targetNode": 0, "serviceId": 500, "qosClass": 3,
        "vipPort": 8080, "vipIp": "auto", "targetPort": 18120, "rootfs": True, "arg1": "18120"}))
    reports["opid"] = (class_report(lambda: c.as_operator("logs", "opid")), 3, True)

    # A service with the user of dev/batch: it still reaches no process of that service.
    operator_ctl(c, "deploy", json.dumps({
        "name": "twin", "manifestHash": image, "targetNode": 1, "serviceId": 502, "qosClass": 2,
        "uid": reports["batch"][0]["uid"], "gid": reports["batch"][0]["uid"], "isolationFlags": 7,
        "vipPort": 8080, "vipIp": "auto", "targetPort": 18124, "rootfs": True, "arg1": "18124"}))
    reports["twin"] = (class_report(lambda: c.as_operator("logs", "twin")), 2, True)

    # A user the kernel does not take: the program is not started unconfined, as root.
    operator_ctl(c, "deploy", json.dumps({
        "name": "opuid", "manifestHash": image, "targetNode": 0, "serviceId": 501, "uid": 70000, "vipPort": 8080,
        "vipIp": "auto", "targetPort": 18122, "rootfs": True, "arg1": "18122"}))
    said = until("opuid to end", 10, lambda: (t := c.as_operator("logs", "opuid")) and "status 123" in t and t)
    if "R start" in said:
        bad.append(f"a service whose user is refused ran: {said[-600:]}")

    for name, (got, ceiling, tenant) in reports.items():
        want = class_wanted(ceiling, tenant)
        if name in ("batch", "plain"):
            want["received"] = 3         # the program chose this; an urgent answer changes nothing
        wrong = {k: (got.get(k), v) for k, v in want.items() if got.get(k) != v}
        if tenant:
            users = {got.get(k) for k in ("uid", "euid", "userns.euid", "suid.euid") if k in got}
            if len(users) != 1 or 0 in users:
                wrong["users"] = users
        if wrong:
            bad.append(f"{name} (class {ceiling}): got, wanted {wrong}\n    all: {got}")

    # `lexctl exec` runs a program as the service.
    said = c.dev("ctl", "exec", "batch", "--", "/bin/app", "one")
    if "R exec=3" not in said:
        bad.append(f"lexctl exec in a batch service: {said.strip()}")

    # A native-ring entry's claim cannot be seen from a service: the function that reads it.
    native = c.d / "wlm_class"
    e2e.run_checked([str(e2e.LXLC), str(TESTS / "wlm_class_test.lxl"), "-o", str(native)])
    r = subprocess.run([str(native)], capture_output=True, text=True, timeout=30)
    if "WLM_CLASS_PASS" not in r.stdout:
        bad.append(f"a native-ring claim: {r.stdout}{r.stderr}")

    if bad:
        print("\n".join(bad), flush=True)
        raise RuntimeError(f"{len(bad)} services did not keep to their class")


def fds_yaml(c: Cluster, name: str, team: str, port: int, args: str, binary: bool = False) -> Path:
    root = c.d / "rootfs" / "fds"
    if not root.exists():
        (root / "bin").mkdir(parents=True)
        (root / "tmp").mkdir()
        shutil.copy2(c.d / "gate64_fds", root / "bin" / "app")
    y = c.d / f"{name}.yaml"
    y.write_text((f"team: {team}\n" if team else "") + f"service: {name}\n"
                 + (f"binary: {c.d / 'gate64_fds'}\n" if binary else f"rootfs: {root}\nentry: /bin/app\n")
                 + f"target_node: 2\nport: 8080\ntarget_port: {port}\nmemory: 16M\nexpose_ingress: true\n"
                 + f"args: [{args}]\n")
    return y


def descriptors(c: Cluster) -> None:
    e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
                     str(TESTS.parent / "userspace" / "gate64_fds.c"), "-o", str(c.d / "gate64_fds")])
    # What the daemon starts with a program's descriptor 0..2, and nothing of its own: the
    # read end of another service's log pipe was among what it used to leave open.
    other = class_team(c, "noisy", 9, "allowed_ingress_ports: [8080]\n")
    c.dev(*other, "up", "-f", str(fds_yaml(c, "noisy", "noisy", 18130, '"18130", "talk"')))
    bad: list[str] = []
    # 2: no such file in the service's root; 13: the daemon's root, and not the service's to read.
    # A team's program opens no console (6: there is no terminal; 13) and lists nothing of the
    # image store; an operator's still does both.
    def want(db: int, team: bool = True) -> dict[str, int]:
        tty, con = (6, 13) if team else (0, 0)
        stores = {f"ls_{d}": db for d in ("chunks", "manifests", "files", "bin", "r")}
        return {"fds": 3, "fdmax": 2, "null0": 1, "db": db, "tty_r": tty, "tty_w": tty, "con_r": con, "con_w": con} | stores

    server = lambda db, team=True: want(db, team) | {"closed": 3, "closedmax": 2, "kept": 1, "done": 1}
    # A team of its own: the services here would use up team dev's replicas.
    ctl = class_team(c, "fdsq", 14, "allowed_ingress_ports: [8080]\n")

    def check(who: str, said: str, wanted: dict[str, int]) -> None:
        got = {k: int(v) for k, v in re.findall(r"R (\w+)=(-?\d+)", said)}
        wrong = {k: (got.get(k), v) for k, v in wanted.items() if got.get(k) != v}
        if wrong or "close_range" in got or "high" in got:
            bad.append(f"{who}: got, wanted {wrong}: {said.strip()[-600:]}")

    def logged(logs, times: int) -> str:
        said = until("the report", 30, lambda: (t := logs()).count("R done=1") >= times and t)
        return said[said.rindex("R fds="):]

    team_logs = lambda: c.dev(*ctl, "logs", "fdsteam")
    c.dev(*ctl, "up", "-f", str(fds_yaml(c, "fdsteam", "fdsq", 18131, '"18131"')))
    check("a team service", logged(team_logs, 1), server(2))
    c.as_operator("up", "-f", str(fds_yaml(c, "fdsop", "", 18132, '"18132"')))
    check("an operator service", logged(lambda: c.as_operator("logs", "fdsop"), 1), server(2, team=False))
    c.dev(*ctl, "up", "-f", str(fds_yaml(c, "bare", "fdsq", 18133, '"18133"', binary=True)))
    check("a service with no root file system", logged(lambda: c.dev(*ctl, "logs", "bare"), 1), server(13))

    for n in range(2, 7):
        until("fdsteam answers", 30, lambda: answers(c, "fdsteam", "fdsq"))
        c.get("fdsteam", "exit", team="fdsq")
        check(f"a service started {n} times", logged(team_logs, n), server(2))
    for n in range(20):
        check(f"lexctl exec, run {n}", c.dev(*ctl, "exec", "fdsteam", "--", "/bin/app", "one"), want(2))

    # Another team's files, by their names: a root file system and an executable.
    listed = operator_ctl(c, "raw", "GET", "/services")
    specs = {r["name"]: r["spec"] for r in json.loads(listed[listed.index("{"):listed.rindex("}") + 1])["services"]}
    image = {n: re.search(r"hash=([0-9a-f]+)", specs[n])[1] for n in ("noisy/noisy", "fdsq/bare")}
    root = f"/mnt/var/lexcas/r/t9-{hashlib.sha256(b'noisy/noisy').hexdigest()[:6]}-{image['noisy/noisy'][:12]}"
    others = [f"{root}/bin/app", f"/mnt/var/lexcas/manifests/{image['noisy/noisy']}"]
    own = f"/mnt/var/lexcas/bin/{image['fdsq/bare']}"
    # The operator's service has the same image, and reads what a team's must not.
    c.as_operator("up", "-f", str(fds_yaml(c, "opbare", "", 18135, '"18135"', binary=True)))
    logged(lambda: c.as_operator("logs", "opbare"), 1)
    said = c.as_operator("exec", "opbare", "--", own, "peek", *others, own)
    check("an operator reads the node's files", said, {"peek0": 0, "peek1": 0, "peek2": 0, "done": 1})
    said = c.dev(*ctl, "exec", "bare", "--", own, "peek", *others, own)
    check("a team reads another's files", said, {"peek0": 13, "peek1": 13, "peek2": 0, "done": 1})

    for name, command, why in (("fdsteam", ["/bin/missing"], "cannot run"), ("fdsteam", ["/bin/app", "die"], "137"),
                               ("nosuch", ["/bin/app", "one"], "404")):
        try:
            bad.append(f"lexctl exec {name} {command} succeeded: {c.dev(*ctl, 'exec', name, '--', *command)}")
        except RuntimeError as exc:
            if why not in str(exc):
                bad.append(f"lexctl exec {name} {command}: {why} not in {exc}")

    # The daemon after all those starts: it takes a deploy, which is a Raft commit, and the
    # first service's log still arrives, with nothing missing.
    lines = lambda: [int(n) for n in re.findall(r"R line=(\d+)", c.dev(*other, "logs", "noisy"))]
    before = lines()
    c.dev(*ctl, "up", "-f", str(c.manifest("after", 2, 1, 18134, team="fdsq")))
    until("a deploy after all those starts", 10, lambda: answers(c, "after", "fdsq"))
    after = until("more of noisy's log", 20, lambda: (t := lines()) and before and t[-1] > before[-1] + 5 and t)
    if after != list(range(after[0], after[-1] + 1)):
        bad.append(f"noisy's log has holes: {after[:5]} .. {after[-20:]}")
    if bad:
        print("\n".join(bad), flush=True)
        raise RuntimeError(f"{len(bad)} checks of what a service is started with failed")


def link_shares(c: Cluster) -> None:
    """A grant's share of the link reaches the kernel of every node."""
    class_team(c, "wide", 20, "share: 300\nurgent_pct: 10\n")
    told = "link shares of 1 teams given to the kernel"
    until("every node's kernel has the share", 20, lambda: all(told in c.console(n) for n in range(3)))
    for line, why in (("share: 0\n", "share must be 1..10000"), ("urgent_pct: 101\n", "urgent_pct must be 0..100")):
        try:
            class_team(c, "badly" + line[0], 21, line)
        except RuntimeError as exc:
            if why in str(exc):
                continue
            raise
        raise RuntimeError(f"a grant with {line!r} was taken")


def pacing(c: Cluster) -> None:
    """A node's link speed and a service's cap reach every node's kernel and hold."""
    c.dev("stop")
    for i in range(3):
        with open(c.d / "keys" / f"node{i}.conf", "a") as f:
            f.write("link_mbit=400\n")
    c.dev("start")
    speed = "sends at most 400 Mbit/s (link_mbit)"
    until("every node's kernel has the link speed", 20, lambda: all(speed in c.console(n) for n in range(3)))

    def up(name: str, node: int, port: int, extra: str = "") -> str:
        return c.dev("ctl", "up", "-f", str(c.manifest(name, node, 1, port, extra=extra)), ok=False)

    def rate() -> float:
        """Mbit/s at which dst on node 2 gets 2.5 MB from src on node 1."""
        def once():
            st, body = c.get("dst", f"pull/{vip}/8080/2500000")
            m = re.match(r"pulled (\d+) ms (\d+)", body)
            return (int(m[1]), int(m[2])) if st == 200 and m and int(m[1]) > 2500000 else None
        got, ms = until("the pull", 30, once)
        return got * 8 / max(ms, 1) / 1000

    vip = re.search(r" vip=([0-9.]+):", up("src", 1, 18090, "cap_mbit: 20\n"))[1]
    up("dst", 2, 18091)
    until("src and dst answer", 10, lambda: answers(c, "src") and answers(c, "dst"))
    capped = "caps of 1 services given to the kernel"
    until("every node's kernel has the cap", 20, lambda: all(capped in c.console(n) for n in range(3)))
    held = rate()
    c.dev("kill", "1")
    time.sleep(1)
    c.dev("boot", "1")
    node_back(c, 1)
    until("node 1 has its settings again", 30, lambda: speed in c.console(1) and capped in c.console(1))
    until("src after its node's restart", 30, lambda: answers(c, "src"))
    again = rate()
    for what, got in (("capped", held), ("capped, after a restart", again)):
        if not 14 <= got <= 21:
            raise RuntimeError(f"{what}: {got:.1f} Mbit/s with a cap of 20")
    up("src", 1, 18090)
    until("the cap is gone from every node", 20,
          lambda: all("caps of 0 services given to the kernel" in c.console(n) for n in range(3)))
    until("src without its cap", 20, lambda: answers(c, "src"))
    free = rate()
    print(f"  [Gate 64] cap 20 Mbit/s: {held:.1f}, after a restart {again:.1f}, without it {free:.1f} Mbit/s", flush=True)
    if free < 40:
        raise RuntimeError(f"without its cap src still sends only {free:.1f} Mbit/s")
    out = up("src", 1, 18090, "cap_mbit: 0\n")
    if "cap_mbit must be" not in out:
        raise RuntimeError(f"cap_mbit 0 was taken: {out}")
    bad = c.d / "bad.conf"
    bad.write_text((c.d / "keys" / "node0.conf").read_text().replace("link_mbit=400", "link_mbit=0"))
    r = subprocess.run([str(c.d / "bin" / "lexplex"), "daemon", "--conf", str(bad)], capture_output=True, text=True, timeout=30)
    if r.returncode == 0 or "link_mbit must be" not in r.stdout + r.stderr:
        raise RuntimeError(f"link_mbit=0 was taken: {r.returncode} {r.stdout}{r.stderr}")


def idt_gates(c: Cluster, node: int) -> dict[int, int]:
    """Vector -> handler of every gate the node's CPUs would take, read by QEMU."""
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(10)
        s.connect(str(c.d / f"node{node}" / "monitor.sock"))

        def said() -> str:
            got = b""
            while not got.endswith(b"(qemu) "):
                more = s.recv(65536)
                if not more:
                    raise RuntimeError(f"node {node}: the monitor closed")
                got += more
            return got.decode(errors="replace")

        def ask(command: str) -> str:
            s.sendall((command + "\n").encode())
            return said()

        said()
        base = int(re.search(r"IDT=\s*([0-9a-f]+)", ask("info registers"))[1], 16)
        dump = ask(f"x /512gx {base:#x}")
    words = [int(w, 16) for line in re.findall(r"(?m)^[0-9a-f]{16}:((?: 0x[0-9a-f]{16})+)", dump)
             for w in line.split()]
    if len(words) != 512:
        raise RuntimeError(f"node {node}: {len(words)} of 512 words of its IDT:\n{dump[-500:]}")
    return {v: lo & 0xffff | (lo >> 48) << 16 | (hi & 0xffffffff) << 32
            for v, (lo, hi) in enumerate(zip(words[::2], words[1::2])) if lo >> 47 & 1}


def vectors_lead_into(c: Cluster, node: int, elf: Path, what: str) -> None:
    """Every gate of the node leads to a handler of the kernel `elf`."""
    ours = {int(f[0], 16) for f in (ln.split() for ln in e2e.run_checked(["nm", str(elf)]).stdout.splitlines())
            if len(f) == 3 and f[2].startswith("isr_")}
    gates = idt_gates(c, node)
    other = {v: h for v, h in gates.items() if h not in ours}
    if len(gates) < 46 or other:      # 32 exceptions and 14 interrupts
        raise RuntimeError(f"{what}: node {node}: {len(gates)} vectors, {len(other)} of them not into the new kernel: "
                           + ", ".join(f"{v:#x} -> {h:#x}" for v, h in list(other.items())[:6]))


def without_flags(elf: Path, out: Path) -> Path:
    """The kernel with nothing set in its hot-swap header's flags, as one built before them."""
    b = bytearray(elf.read_bytes())
    at, size, n = struct.unpack_from("<Q", b, 32)[0], *struct.unpack_from("<HH", b, 54)
    for i in range(n):
        offset, vaddr = struct.unpack_from("<QQ", b, at + i * size + 8)
        if vaddr == 0xffffffff82000000:
            struct.pack_into("<Q", b, offset + 48, 0)
            out.write_bytes(b)
            return out
    raise RuntimeError(f"no hot-swap header in {elf}")


def upgrade(c: Cluster) -> None:
    """The link speed, the caps and the teams' shares hold after the kernel was upgraded while it
    ran, also to one that lays its send queues out otherwise, and after a rollback."""
    c.dev("stop")
    for i in range(3):
        conf = c.d / "keys" / f"node{i}.conf"
        rest = [ln for ln in conf.read_text().splitlines(True) if not ln.startswith("link_mbit=")]
        conf.write_text("".join(rest) + "link_mbit=100\n")
    os.environ["LEXPLEX_DEV_MONITOR"] = "1"
    c.dev("start")
    # Kernels to change to: 2 and 4 lay the queues out alike, 3 otherwise again.
    import test_lexplex_3node as three
    elf = {v: three.build_lexplex_hotswap_kernel(c.d / f"kernel{v}", f"0.2.{v}-gate64", f"v{v}", queues=q)
           for v, q in ((2, 0xf2), (3, 0xf3), (4, 0xf2))}
    # Teams of its own: dev's replicas are nearly used up by the cases before.
    acts = {"fast": class_team(c, "fast", 23, "share: 300\nallowed_ingress_ports: [8080]\n"),
            "slow": class_team(c, "slow", 24, "allowed_ingress_ports: [8080]\n")}
    vip = {}
    team_of = lambda name: "fast" if name[0] == "f" else "slow"
    for name, team, node, port, extra in (("usrc", "slow", 1, 18200, ""), ("udst", "slow", 2, 18201, ""),
                                          ("fsrc", "fast", 1, 18202, ""), ("fdst", "fast", 2, 18203, ""),
                                          ("csrc", "slow", 1, 18204, "cap_mbit: 20\n"), ("cdst", "slow", 2, 18205, "")):
        out = c.dev(*acts[team], "up", "-f", str(c.manifest(name, node, 1, port, team=team, extra=extra)))
        vip[name] = re.search(r" vip=([0-9.]+):", out)[1]
        until(f"{name} answers", 10, lambda: answers(c, name, team))

    def start(*pulls) -> tuple:
        """Has each (dst, src, bytes) fetch at once."""
        for dst, src, n in pulls:
            st, body = c.get(dst, f"start/{vip[src]}/8080/{n}", team=team_of(dst))
            if st != 200 or body != "started\n":
                raise RuntimeError(f"{dst} from {src}: {st} {body}")
        return pulls

    def done(pulls: tuple) -> list:
        """(bytes, ms, longest gap in ms) of each."""
        got = []
        for dst, src, n in pulls:
            def ask():
                st, body = c.get(dst, "result", team=team_of(dst))
                return body if st == 200 and body != "pulling\n" else None
            body = until(f"{dst} has what it asked {src} for", 30, ask)
            m = re.match(r"pulled (\d+) ms (\d+) gap (\d+)", body)
            if not m or int(m[1]) <= n:
                raise RuntimeError(f"{dst} from {src}: {body}")
            got.append((int(m[1]), int(m[2]), int(m[3])))
        return got

    def pull(dst: str, src: str, n: int) -> tuple:
        return done(start((dst, src, n)))[0]

    def mbit(g) -> float:
        return g[0] * 8 / max(g[1], 1) / 1000

    def held(when: str) -> None:
        caps = [pull("cdst", "csrc", 5_000_000) for _ in range(3)]
        link = mbit(pull("udst", "usrc", 12_000_000))
        a, b = done(start(("udst", "usrc", 12_000_000), ("fdst", "fsrc", 12_000_000)))
        ratio = a[1] / max(b[1], 1)     # weights 100 and 300: the slower takes 1.5 times as long
        capped = [mbit(g) for g in caps]
        print(f"  [Gate 64] {when}: cap 20 -> {', '.join(f'{x:.1f}' for x in capped)} Mbit/s "
              f"({', '.join(str(g[1]) for g in caps)} ms), link 100 -> {link:.1f} Mbit/s, "
              f"share 300 over 100 -> {ratio:.2f} times as fast", flush=True)
        if not all(14 <= x <= 19 for x in capped):        # 18.2 when all of it is counted
            raise RuntimeError(f"{when}: {max(capped):.1f} Mbit/s with a cap of 20")
        if not 60 <= link <= 101:
            raise RuntimeError(f"{when}: {link:.1f} Mbit/s on a link of 100")
        if ratio < 1.25:
            raise RuntimeError(f"{when}: a team of three times the share was only {ratio:.2f} times as fast")

    said = ("sends at most 100 Mbit/s (link_mbit)", " services given to the kernel", "link shares of ")
    counts = lambda i: [c.console(i).count(text) for text in said]

    def swap(v: int, nodes, what: str, *more: str) -> None:
        """Changes the kernel while a capped and an uncapped transfer wait for their time."""
        before = {i: counts(i) for i in nodes}
        busy = start(("cdst", "csrc", 12_000_000), ("udst", "usrc", 60_000_000))
        t0 = time.monotonic()
        out = c.as_operator("admin", "kernel", "rollout", str(elf[v]), "--version", f"0.2.{v}-gate64", "--canary", "1", *more)
        took = (time.monotonic() - t0) * 1000
        want = '"status":"ROLLED_BACK"' if more else '"status":"ROLLED_OUT"'
        if want not in out:
            raise RuntimeError(f"{what}: {out}")
        capped, free = done(busy)
        if min(capped[1], free[1]) <= took:
            raise RuntimeError(f"{what}: a transfer was over before the kernels were changed: {capped[1]} ms and "
                               f"{free[1]} ms, {took:.0f} ms")
        print(f"  [Gate 64] {what}: the transfers that waited went on, capped {mbit(capped):.1f} Mbit/s with "
              f"a longest gap of {capped[2]} ms, uncapped {mbit(free):.1f} with {free[2]} ms", flush=True)
        for i in nodes:
            until(f"node {i} has its settings again after {what}", 10,
                  lambda: all(now > was for now, was in zip(counts(i), before[i])))
            vectors_lead_into(c, i, elf[2 if more else v], what)     # a rollback is to 2

    until("every node's kernel has the settings", 20, lambda: all(all(counts(i)) for i in range(3)))
    held("before")
    swap(2, range(3), "upgrade, queues laid out otherwise")
    held("after the upgrade")
    swap(3, [1], "upgrade and rollback", "--inject-fault")
    held("after the rollback")
    swap(4, range(3), "upgrade, queues laid out alike")
    held("after the second upgrade")
    def rollout(image: Path, version: str, canary: int) -> str:
        """What lexctl says, also when it exits with an error."""
        try:
            return c.as_operator("admin", "kernel", "rollout", str(image), "--version", version, "--canary", str(canary))
        except RuntimeError as exc:
            return str(exc)

    # The canary is not the leader, which answers for it.
    lead = int(re.search(r"LEADER=node(\d+)", c.as_operator("status"))[1])
    canary = 2 if lead == 1 else 1
    old = without_flags(elf[4], c.d / "kernel_old.elf")
    out = rollout(old, "0.2.5-gate64", canary)
    if ('"status":"REFUSED"' not in out or '"rolledBack":false' not in out or "no-own-vectors" not in out
            or "hot-swap refused: the image does not write its own" not in c.console(canary)):
        raise RuntimeError(f"a kernel without its own vectors was not refused: {out}")
    vectors_lead_into(c, canary, elf[4], "a refused kernel")
    print(f"  [Gate 64] a kernel that would leave vectors behind is refused, and node {canary} runs as it did", flush=True)
    # A kernel that never comes back: the node is not reported as rolled back, or as anything else.
    dead = three.build_lexplex_hotswap_kernel(c.d / "kernel6", "0.2.6-gate64", "v6", queues=0xf2, dies=True)
    out = rollout(dead, "0.2.6-gate64", canary)
    if '"status":"CANARY_LOST"' not in out or '"rolledBack":false' not in out or "ROLLED_BACK" in out:
        raise RuntimeError(f"a node that did not come back was reported otherwise: {out}")
    print(f"  [Gate 64] a kernel that halts: node {canary} is reported lost, not rolled back", flush=True)
    c.dev("kill", str(canary))
    c.dev("boot", str(canary))
    until(f"node {canary} answers again", 60, lambda: re.search(rf"^node {canary} .* up$", c.dev("status"), re.M))


def uid_ranges(c: Cluster) -> None:
    bad: list[str] = []

    def refused(name: str, team_id: int, lines: str, why: str) -> None:
        try:
            class_team(c, name, team_id, lines)
            bad.append(f"team {name} granted with {lines!r}")
        except RuntimeError as exc:
            said = str(exc)
            if why not in said or f"team {name}" not in said or "explicit uid_base" not in said:
                bad.append(f"team {name}: {said}")

    refused("high", 5, "uid_base: 70000\n", "not in 1000..64536")
    refused("sys", 10, "uid_base: 999\n", "not in 1000..64536")
    refused("zeroth", 11, "uid_base: 0\n", "not in 1000..64536")
    refused("late47", 47, "", "uid_base 66000 is not in")     # the default of a high team id
    refused("twin", 7, "uid_base: 20001\n", "shares users with team dev")
    refused("below", 12, "uid_base: 19001\n", "shares users with team dev")
    class_team(c, "edge", 12, "uid_base: 19000\n")             # the thousand next to dev's
    # A renewal keeps the team's users.
    c.dev("ctl", "admin", "grant", "issue", "-f", str(c.d / "edge" / "grant.yaml"))
    c.dev("ctl", "admin", "grant", "revoke", "edge")
    # A revoked team's files stay its own, unless a new team takes over its id.
    refused("next", 13, "uid_base: 19000\n", "shares users with team edge")
    class_team(c, "heir", 12, "uid_base: 19000\n")
    if bad:
        print("\n".join(bad), flush=True)
        raise RuntimeError(f"{len(bad)} grants were not decided as they should be")


def extra_ports(c: Cluster) -> None:
    """extra_ports: a service's other ports are reached like its main one, from any node, by
    the callers its rules admit, and listened on at its own localhost too."""
    node_ip = SourceFileLoader("lexplex_dev", str(DEV)).load_module().ask(c.d, "info")["nodes"][1]["ip"]
    ports = "extra_ports: [5432, 5433]\n"

    def deploy_xp(extra: str, version: str) -> None:
        y = c.manifest("xp", 1, 1, 18097, extra='allow_from: [friend]\nargs: ["18097", "-", "5432,5433"]\n' + extra)
        (c.d / "rootfs" / "xp" / "version").write_text(version + "\n")
        c.dev("ctl", "up", "-f", str(y))
        until(f"xp {version}", 10, lambda: (w := what_runs(c, "xp")) and w[2] == version)

    def said(svc: str, path: str, *errnos: int) -> None:
        got = c.get(svc, path)
        if got[0] != 200 or got[1] not in [f"errno={e}\n" for e in errnos]:
            raise RuntimeError(f"{svc} /{path}: {got}, not errno={errnos}")

    def reached(when: str) -> None:
        print(f"    extra_ports {when}", flush=True)
        for port in (5432, 5433):
            until(f"{when}: friend reaches xp:{port} from node 2", 10,
                  lambda: c.get("friend", f"dial/xp/{port}") == (200, "errno=0\n"))
            said("stranger", f"dial/xp/{port}", 13)                # not in allow_from
            said("friend", f"dial/{node_ip}/{port}", 111)          # no port of the node's
        said("friend", "dial/xp/5434", 13, 111)                    # undeclared: no route
        said("friend", "dial/xp/8080", 0)                          # the main port, as before
        said("xp", "dial/127.0.0.1/5432", 0)                       # its own localhost
        said("xp", "dial/xp/5433", 0)
        said("xp", "listen/0.0.0.0/5434", 13)
        said("xp", f"listen/{node_ip}/5432", 13)

    for bad, why in (("extra_ports: [9445]\n", "9445 is one of the cluster's ports"),
                     ("extra_ports: [8080]\n", "8080 is a port of the service already")):
        out = c.dev("ctl", "up", "-f", str(c.manifest("xpbad", 1, 1, 18098, extra=bad)), ok=False)
        if why not in out:
            raise RuntimeError(f"{bad.strip()} was not refused: {out}")
    deploy(c, "friend", 2, 1, 18099)
    deploy(c, "stranger", 2, 1, 18100)
    deploy_xp("", "one")
    said("friend", "dial/xp/5432", 13, 111)
    deploy_xp(ports, "two")
    reached("after a redeploy")
    c.dev("ctl", "rollback", "xp")
    until("xp rolled back", 10, lambda: (w := what_runs(c, "xp")) and w[2] == "one")
    reached("after a rollback, which keeps them as deployed")
    _, pid = until("xp answers", 10, lambda: answers(c, "xp"))
    c.get("xp", "crash")
    until("a new process after a crash", 8, lambda: (a := answers(c, "xp")) and a[1] != pid)
    reached("after the service was restarted")
    c.dev("kill", "1")
    time.sleep(1)
    c.dev("boot", "1")
    node_back(c, 1)
    reached("after its node and its LexPlex restarted")
    deploy_xp("", "three")
    for port in (5432, 5433):
        said("friend", f"dial/xp/{port}", 13, 111)
    deploy_xp(ports, "four")
    reached("declared again")
    c.dev("ctl", "remove", "xp")
    for port in (5432, 5433):
        said("friend", f"dial/xp/{port}", 13, 111, 2)
    for svc in ("friend", "stranger"):
        c.dev("ctl", "remove", svc)


# revoked_team is last: it leaves team qa revoked.
SECTIONS = [lost_spawn_call, node_restart, crash_and_exit, down_replica, port_takeover, rollback, remove, extra_ports,
            class_ceiling, descriptors, link_shares, uid_ranges, pacing, upgrade, revoked_team]


def main(only: list[str] | None = None) -> int:
    print("[Gate 64] LexPlex service recovery on 3 VMs...", flush=True)
    t0 = time.monotonic()
    failed = []
    with tempfile.TemporaryDirectory(prefix="lxrec-") as tmp:
        c = Cluster(Path(tmp))
        try:
            c.dev("start")
            e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
                             str(TESTS.parent / "userspace" / "gate64_app.c"), "-o", str(c.d / "gate64_app")])
            for section in SECTIONS:
                name = section.__name__
                if only and name not in only:
                    continue
                t = time.monotonic()
                try:
                    section(c)
                    print(f"  [Gate 64] {name}: ok ({time.monotonic() - t:.1f}s)", flush=True)
                except (RuntimeError, subprocess.TimeoutExpired) as exc:
                    failed.append(name)
                    print(f"  [Gate 64] {name}: FAIL {str(exc)[-900:]}", flush=True)
                    for i in range(3):
                        c.dev("boot", str(i), ok=False)     # for the next section
            for i in range(3):
                log = c.console(i)
                for bad in ("kernel panic", "KERNEL PANIC", "panicked at"):
                    if bad in log:
                        failed.append(f"node {i}: {bad}")
            if failed:
                for i in range(3):
                    print(f"---- node {i} ----\n" + "\n".join(c.console(i).splitlines()[-25:]), flush=True)
        finally:
            c.dev("stop", "--wipe", ok=False)
    if failed:
        raise RuntimeError(f"Gate 64: {', '.join(failed)} failed")
    print(f"  PASS Gate 64 ({time.monotonic() - t0:.1f}s)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:] or None))
