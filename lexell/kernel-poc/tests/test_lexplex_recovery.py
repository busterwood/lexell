#!/usr/bin/env python3
"""Gate 64: LexPlex brings services back, and can be rid of them. On the developer
cluster (scripts/lexplex-dev), from the host:
  - a deploy whose spawn call was lost (the node was off) starts when the node is back;
  - a node that was killed runs its services again, without a new deploy;
  - a process that crashes is started again, one that exits with 0 is not;
  - a replica that is down gets no connections;
  - `lexctl remove` takes a service away for good, also from a node that was off."""
from __future__ import annotations

from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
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

    def get(self, svc: str, path: str = "") -> tuple[int, str]:
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{self.port + 1}/ingress/dev/{svc}/{path}", timeout=5) as r:
                return r.status, r.read().decode()
        except urllib.error.HTTPError as e:
            return e.code, e.read().decode()
        except OSError as e:
            return 0, str(e)

    def console(self, node: int) -> str:
        return (self.d / f"node{node}" / "console.log").read_text(errors="replace")

    def manifest(self, name: str, node: int, replicas: int, target_port: int) -> Path:
        root = self.d / "rootfs" / name
        (root / "bin").mkdir(parents=True, exist_ok=True)
        (root / "tmp").mkdir(exist_ok=True)
        shutil.copy2(self.d / "gate64_app", root / "bin" / "app")
        y = self.d / f"{name}.yaml"
        y.write_text(f"team: dev\nservice: {name}\nrootfs: {root}\nentry: /bin/app\ntarget_node: {node}\n"
                     f"replicas: {replicas}\nport: 8080\ntarget_port: {target_port}\nmemory: 16M\nexpose_ingress: true\n")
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


def answers(c: Cluster, svc: str):
    st, body = c.get(svc)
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


SECTIONS = [lost_spawn_call, node_restart, crash_and_exit, down_replica, remove]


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
