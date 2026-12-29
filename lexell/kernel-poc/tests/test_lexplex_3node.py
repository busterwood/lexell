#!/usr/bin/env python3
"""Gate 47 (LexPlex Milestone S1):
  1. Pure-Lexell SimNet + Fs.Sim 1,000-run Raft & CoW snapshot fuzz test.
  2. 3-VM Live KVM Cluster (10.42.0.11..13) over Python L2 Virtual Ethernet Switch:
     - OpenStack config-2 + SIOCSIFADDR/SIOCSIFNETMASK/SIOCADDRT dynamic IP/ARP
     - Ed25519 mutual peer auth + embedded lexdb_store Raft control plane (TCP 9440)
     - Single-leader election < 100 ms + 2-of-3 quorum replication + HTTP control API (TCP 9442)
     - 10 ms in-memory WLM UDP gossip convergence (UDP 9441, 0 Raft disk writes)
     - L2 partition of Node 2 + 2-of-3 quorum commits + CoW snapshot catch-up (Store.hold -> lexplex.db.tmp)
     - Host e2fsck -fn clean + zero leaked physical frames across all 3 VMs.
"""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import re
import select
import shutil
import socket
import struct
import subprocess
import sys
import tarfile
import tempfile
import threading
import time
import urllib.request

TESTS_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(TESTS_DIR))
import test_kvm_e2e as e2e  # noqa: E402
import test_lexplex_recovery  # noqa: E402
from lexplex_net import NODE_MACS, L2VirtualSwitch, build_config2_iso, clear_allowed, mac_str_to_bytes


def compile_lexplex_bins(work_dir: Path) -> tuple[Path, Path]:
    work_dir.mkdir(parents=True, exist_ok=True)
    lxl_watch = (
        list((e2e.KERNEL_POC / "user").glob("lexplex*.lxl"))
        + list((e2e.KERNEL_POC / "user").glob("lexnet*.lxl"))
        + list((e2e.KERNEL_POC / "user").glob("lexmesh*.lxl"))
        + [
            e2e.KERNEL_POC / "user" / "lexplex_probe.lxl",
            e2e.KERNEL_POC / "user" / "lexcas.lxl",
            e2e.KERNEL_POC / "user" / "lexdb_repl_net.lxl",
            e2e.REPO_ROOT / "lexell" / "lib" / "crypto_pq.lxl",
            e2e.REPO_ROOT / "lexell" / "lib" / "crypto_hybrid.lxl",
            e2e.REPO_ROOT / "lexell" / "lib" / "crypto_hash.lxl",
            e2e.REPO_ROOT / "lexell" / "lib" / "crypto_sym.lxl",
            e2e.REPO_ROOT / "lexell" / "lib" / "crypto_ecc.lxl",
            e2e.LXLC,
        ]
        + list((e2e.REPO_ROOT / "lexell" / "cmd").glob("lexdb*.lxl"))
    )
    lexplex_bin = e2e._compile_cached_lxl_bin(
        e2e.KERNEL_POC / "user" / "lexplex.lxl",
        "lexplex",
        work_dir / "lexplex",
        lxl_watch,
    )
    probe_bin = e2e._compile_cached_lxl_bin(
        e2e.KERNEL_POC / "user" / "lexplex_probe.lxl",
        "lexplex_probe",
        work_dir / "lexplex_probe",
        lxl_watch,
    )
    return lexplex_bin, probe_bin


def check_vip_crossed(sw: L2VirtualSwitch, node0_log: str, what: str) -> None:
    """Service traffic went between nodes, LexWire in clear or sealed (which looks the same
    from outside but for its type), and none in clear once its sender sealed."""
    other = node0_log.count("[syslog-collector] ")      # sealed packets that may be no service's
    if sw.lexwire_udp_9445 == 0 or sw.lexwire_magic_ok != sw.lexwire_udp_9445:
        raise RuntimeError(f"{what} LexWire magic/count mismatch: udp9445={sw.lexwire_udp_9445} magic_ok={sw.lexwire_magic_ok}")
    # A connection is several packets each way.
    if sw.lexwire_udp_9445 - other < 6:
        raise RuntimeError(f"{what}: no service traffic between nodes: udp9445={sw.lexwire_udp_9445}, {other} may be other things")
    if sw.lexwire_clear_sealed:
        raise RuntimeError(f"{what}: {sw.lexwire_clear_sealed} LexWire packets in clear between nodes that seal")


def check_syslog(sw: L2VirtualSwitch, node0_log: str, msgid: str, what: str) -> list[str]:
    """The syslog messages with `msgid` that reached the collector on node 0. The switch is
    no place to look: what a node sends to one that seals with it is sealed. It is looked
    at for the opposite, a message in clear where it must not be."""
    mark = "[syslog-collector] "
    got = [line.split(mark, 1)[1] for line in node0_log.splitlines() if mark in line]
    hits = [msg for msg in got if msgid in msg]
    if not hits:
        raise RuntimeError(f"{what}: the collector got no {msgid}: {got}\n{node0_log}")
    if sw.syslog_clear_sealed:
        raise RuntimeError(f"{what}: syslog in clear between nodes that seal: {sw.syslog_clear_sealed}")
    return hits


def run_sim_raft_fuzz() -> str:
    print("[Gate 47A] Running SimNet + Fs.Sim 1,000-run Raft & CoW snapshot fuzz test...")
    res = e2e.run_checked(
        [
            str(e2e.LXLC),
            str(e2e.KERNEL_POC / "user" / "sim_raft_fuzz.lxl"),
            "-O",
            "--run",
        ],
        env={"LXL_LIB": str(e2e.LXL_LIB)},
        timeout=120,
    )
    out = res.stdout.strip()
    if "SIM_RAFT_FUZZ_PASS" not in out or "split_brain=0" not in out or "btree_crc_errors=0" not in out:
        raise RuntimeError(f"sim_raft_fuzz failed:\n{res.stdout}\n{res.stderr}")
    print(f"  {out}")
    return out


def test_gate47_3node_cluster(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 47B] Booting 3-VM live KVM LexPlex cluster (10.42.0.11..13)...")
    g47_dir = tmpdir / "gate47_lexplex"
    g47_dir.mkdir(parents=True, exist_ok=True)

    lexplex_bin, probe_bin = compile_lexplex_bins(g47_dir)
    host_libs = e2e.collect_host_ldd_libs([lexplex_bin, probe_bin])
    print(f"  [Gate 47B] lexplex binary={lexplex_bin.stat().st_size} B, probe={probe_bin.stat().st_size} B, deps={sorted(host_libs.keys())}")

    init_elf = g47_dir / "gate47_init.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "gate47_init.c"),
        "-o", str(init_elf),
    ])

    conf_dir = g47_dir / "confs"
    e2e.run_checked([str(lexplex_bin), "--keygen", str(conf_dir)])
    clear_allowed(conf_dir)

    sw = L2VirtualSwitch()
    print(f"  [Gate 47B] Python L2 Virtual Ethernet Switch listening on 127.0.0.1:{sw.port}")

    ips = ["10.42.0.11", "10.42.0.12", "10.42.0.13"]
    ext4_imgs: list[Path] = []
    procs: list[subprocess.Popen[bytes]] = []
    logs: list[list[str]] = [[], [], []]
    node2_partitioned = threading.Event()
    node2_healed = threading.Event()
    probe_passed = threading.Event()

    try:
        for i in range(3):
            ndir = g47_dir / f"node{i}"
            boot_dir = ndir / "iso_root" / "boot"
            boot_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
            shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")
            shutil.copy2(init_elf, boot_dir / "gate47_init.elf")

            initrd_path = boot_dir / "initrd.tar"
            with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
                e2e.add_tar_bytes(tf, "bin/lexplex", lexplex_bin.read_bytes(), 0o755)
                if i == 0:
                    e2e.add_tar_bytes(tf, "bin/lexplex_probe", probe_bin.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "run/secrets/operator_root.seed", (conf_dir / "operator_root.seed").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/lexplex.conf", (conf_dir / f"node{i}.conf").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/operator_root.pub", (conf_dir / "operator_root.pub").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/node_seed.key", (conf_dir / f"node{i}_seed.key").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
                for arcname, real_path in sorted(host_libs.items()):
                    if arcname.endswith("ld-linux-x86-64.so.2"):
                        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
                    else:
                        e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

            (boot_dir / "limine.conf").write_text(
                "timeout: 0\n\n"
                "/LexellKernel\n"
                "    protocol: limine\n"
                "    kernel_path: boot():/boot/kernel.elf\n"
                "    module_path: boot():/boot/lexfsd.elf\n"
                "    module_cmdline: lexfsd\n"
                "    module_path: boot():/boot/gate47_init.elf\n"
                "    module_cmdline: gate47_init\n"
                "    module_path: boot():/boot/initrd.tar\n"
                "    module_cmdline: initrd\n"
            )
            iso_path = ndir / f"node{i}.iso"
            e2e.build_limine_iso(ndir / "iso_root", iso_path)

            ext4_img = ndir / f"ext4_node{i}.img"
            ext4_img.write_bytes(b"\0" * (32 * 1024 * 1024))
            e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", f"lexplex{i}", str(ext4_img)])
            ext4_imgs.append(ext4_img)

            cfg2_iso = build_config2_iso(ndir, i, ips[i])

            cmd = [
                e2e.QEMU,
                "-enable-kvm",
                "-cpu", "host",
                "-smp", "2",
                "-m", "384M",
                "-serial", "stdio",
                "-no-reboot",
                "-display", "none",
                "-monitor", "none",
                "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                "-drive", f"file={ext4_img},if=none,id=vda,format=raw",
                "-device", "virtio-blk-pci,drive=vda,num-queues=2,vectors=3,disable-legacy=on",
                "-drive", f"file={cfg2_iso},if=none,id=vdb,format=raw,readonly=on",
                "-device", "virtio-blk-pci,drive=vdb,disable-legacy=on",
                "-netdev", f"socket,id=n0,connect=127.0.0.1:{sw.port}",
                "-device", f"virtio-net-pci,netdev=n0,mac={NODE_MACS[i]},disable-legacy=on",
                "-cdrom", str(iso_path),
            ]
            proc = subprocess.Popen(
                cmd,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
            )
            procs.append(proc)

        t0 = time.monotonic()

        def reader_thr(idx: int, proc: subprocess.Popen[bytes]) -> None:
            assert proc.stdout is not None
            while True:
                line_b = proc.stdout.readline()
                if not line_b:
                    break
                line_s = line_b.decode("utf-8", errors="replace").replace("\r", "")
                logs[idx].append(line_s)
                if idx == 0:
                    if "GATE47_PHASE_A_PASS" in line_s and not node2_partitioned.is_set():
                        sw.block_mac(NODE_MACS[2])
                        node2_partitioned.set()
                        print(f"  [L2Switch] Partitioned Node 2 ({NODE_MACS[2]})")
                    elif "GATE47_PHASE_B_READY" in line_s and not node2_healed.is_set():
                        sw.unblock_mac(NODE_MACS[2])
                        node2_healed.set()
                        print(f"  [L2Switch] Healed Node 2 ({NODE_MACS[2]})")
                    elif "GATE47_PROBE_PASS" in line_s:
                        probe_passed.set()

        thrs = [threading.Thread(target=reader_thr, args=(i, procs[i]), daemon=True) for i in range(3)]
        for t in thrs:
            t.start()

        rcs: list[int] = [-1, -1, -1]
        try:
            deadline = time.monotonic() + 30.0
            for i in range(3):
                rem = max(1.0, deadline - time.monotonic())
                rcs[i] = procs[i].wait(timeout=rem)
                if i == 0 and rcs[0] != 33:
                    raise RuntimeError(f"Node 0 exited early rc={rcs[0]}")
        except Exception as exc:
            for p in procs:
                if p.poll() is None:
                    p.kill()
            for t in thrs:
                t.join(timeout=1.0)
            dump = "\n".join(f"=== Node {i} (rc={procs[i].poll()}) ===\n" + "".join(logs[i]) for i in range(3))
            raise RuntimeError(
                f"{exc}\nwire(total={sw.total_frames}, arp={sw.arp_frames}, raft9440={sw.raft_tcp_9440}, "
                f"gossip9441={sw.gossip_udp_9441}, http9442={sw.http_tcp_9442})\n{dump}"
            ) from exc
        for t in thrs:
            t.join(timeout=2.0)
        elapsed = time.monotonic() - t0
    finally:
        for p in procs:
            if p.poll() is None:
                p.kill()
        sw.stop()

    full_logs = ["".join(l) for l in logs]
    for i in range(3):
        if rcs[i] != 33:
            raise RuntimeError(f"Gate 47 Node {i} QEMU exited with rc={rcs[i]} (expected 33)\n--- Node {i} log ---\n{full_logs[i]}")
        if "GATE47_NODE_CLEAN_EXIT" not in full_logs[i]:
            raise RuntimeError(f"Gate 47 Node {i} missing GATE47_NODE_CLEAN_EXIT:\n{full_logs[i]}")

    if not probe_passed.is_set():
        raise RuntimeError(f"Gate 47 probe did not pass:\n--- Node 0 ---\n{full_logs[0]}")

    m_pa = re.search(
        r"GATE47_PHASE_A_PASS leader=(\d+) term=(\d+) election_ms=(\d+) raft_writes=(\d+) max_rss_kb=(\d+)",
        full_logs[0],
    )
    m_pr = re.search(
        r"GATE47_PROBE_PASS node2_snapshots=(\d+) idle_raft_writes=(\d+) max_rss_kb=(\d+)",
        full_logs[0],
    )
    if not m_pa or not m_pr:
        raise RuntimeError(f"Missing Gate 47 metrics in Node 0 log:\n{full_logs[0]}")

    leader_id = int(m_pa.group(1))
    term = int(m_pa.group(2))
    election_ms = int(m_pa.group(3))
    raft_writes = int(m_pa.group(4))
    max_rss_kb = max(int(m_pa.group(5)), int(m_pr.group(3)))
    n2_snaps = int(m_pr.group(1))
    idle_writes = int(m_pr.group(2))

    if election_ms >= 100:
        raise RuntimeError(f"Gate 47 election_ms={election_ms}ms >= 100ms budget!\n{full_logs[0]}")
    # Real page-table VmRSS (binary + libc + libzstd + stack + heap): a strict ceiling.
    if max_rss_kb > 18000:
        raise RuntimeError(f"Gate 47 lexplex max_rss_kb={max_rss_kb} > 18000 KiB budget!\n{full_logs[0]}")
    if n2_snaps < 1:
        raise RuntimeError(f"Gate 47 Node 2 CoW snapshot count={n2_snaps} < 1!\n{full_logs[0]}")
    if idle_writes != 0:
        raise RuntimeError(f"Gate 47 idle Raft writes={idle_writes} != 0!")
    if sw.arp_frames == 0 or sw.raft_tcp_9440 == 0 or sw.gossip_udp_9441 == 0 or sw.http_tcp_9442 == 0:
        raise RuntimeError(
            f"Gate 47 missing wire traffic: arp={sw.arp_frames} raft={sw.raft_tcp_9440} "
            f"gossip={sw.gossip_udp_9441} http={sw.http_tcp_9442}"
        )

    live_list: list[int] = []
    for i in range(3):
        m_lp = re.search(r"live_pages=(\d+)", full_logs[i])
        if not m_lp:
            raise RuntimeError(f"Node {i} missing live_pages telemetry:\n{full_logs[i]}")
        lp = int(m_lp.group(1))
        live_list.append(lp)
        # Exact baseline with 2x virtio-blk + 1x virtio-net-pci = 60 live frames
        if lp != 60:
            raise RuntimeError(f"Node {i} leaked/mismatched physical frames: live_pages={lp} (expected 60)\n{full_logs[i]}")

    for i, img in enumerate(ext4_imgs):
        fsck_res = e2e.run_checked(["e2fsck", "-fn", str(img)])
        print(f"  [Gate 47 node{i} e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))

    print(
        f"  PASS Gate 47 (LexPlex S1 3-VM Live Cluster): leader={leader_id} term={term} "
        f"election={election_ms}ms (<100ms), raft_writes={raft_writes} (idle_writes=0), "
        f"cow_snapshots={n2_snaps}, max_rss={max_rss_kb}KiB, live_pages={live_list}, "
        f"wire(total={sw.total_frames}, arp={sw.arp_frames}, raft9440={sw.raft_tcp_9440}, "
        f"gossip9441={sw.gossip_udp_9441}, http9442={sw.http_tcp_9442}, part_drop={sw.dropped_partition}), "
        f"elapsed={elapsed:.2f}s"
    )


def test_gate48_lexcas_lexwire_vip(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 48] Booting 3-VM live KVM cluster for LexCAS + LexWire VIP + memLimitPages...")
    g48_dir = tmpdir / "gate48_lexplex"
    g48_dir.mkdir(parents=True, exist_ok=True)

    lexplex_bin, probe_bin = compile_lexplex_bins(g48_dir)
    host_libs = e2e.collect_host_ldd_libs([lexplex_bin, probe_bin])

    init_elf = g48_dir / "gate47_init.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "gate47_init.c"),
        "-o", str(init_elf),
    ])
    svc_elf = g48_dir / "lexplex_echo_svc.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "lexplex_echo_svc.c"),
        "-o", str(svc_elf),
    ])
    cli_elf = g48_dir / "lexplex_vip_client.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "lexplex_vip_client.c"),
        "-o", str(cli_elf),
    ])
    sat_src = r"""
#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

int main(void) {
    int srv = socket(AF_INET, SOCK_STREAM, 0);
    if (srv < 0) return 1;
    int one = 1;
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    int fl = fcntl(srv, F_GETFL, 0);
    if (fl >= 0) fcntl(srv, F_SETFL, fl | O_NONBLOCK);
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    addr.sin_port = htons(18099);
    if (bind(srv, (struct sockaddr *)&addr, sizeof(addr)) != 0) return 2;
    if (listen(srv, 4) != 0) return 3;

    uint8_t sbuf[4096];
    memset(sbuf, 0x5a, sizeof(sbuf));
    uint64_t acc = 1;
    for (;;) {
        int c = accept(srv, NULL, NULL);
        if (c >= 0) {
            char req[128];
            (void)read(c, req, sizeof(req));
            static const char resp[] = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK";
            (void)write(c, resp, sizeof(resp) - 1);
            close(c);
            break;
        }
        int fd = open("/mnt/var/sat_bg.tmp", O_RDWR | O_CREAT | O_TRUNC, 0644);
        if (fd >= 0) {
            (void)write(fd, sbuf, sizeof(sbuf));
            (void)fsync(fd);
            close(fd);
        }
        for (int k = 0; k < 50000; k++) {
            acc = acc * 6364136223846793005ULL + (uint64_t)k;
        }
        sbuf[0] = (uint8_t)(acc & 0xffU);
    }
    unlink("/mnt/var/sat_bg.tmp");
    close(srv);
    return 0;
}
"""
    (g48_dir / "gate48_sat.c").write_text(sat_src)
    sat_elf = g48_dir / "gate48_sat.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(g48_dir / "gate48_sat.c"),
        "-o", str(sat_elf),
    ])

    # Pack lexplex_echo_svc via tools/lexpack.py and verify chunk deduplication
    lexpack = e2e.KERNEL_POC / "tools" / "lexpack.py"
    cas_dir = g48_dir / "cas_node0"
    pack_res = e2e.run_checked(["python3", str(lexpack), "pack", str(svc_elf), str(cas_dir)])
    pack_info = json.loads(pack_res.stdout.strip())
    mhash = pack_info["manifest_hash"]

    # Verify deduplication on a second tree sharing lexplex_echo_svc.elf + extra file
    dedup_dir_a = g48_dir / "dedup_a"
    dedup_dir_b = g48_dir / "dedup_b"
    dedup_dir_a.mkdir()
    dedup_dir_b.mkdir()
    shutil.copy2(svc_elf, dedup_dir_a / "svc.elf")
    shutil.copy2(svc_elf, dedup_dir_b / "svc.elf")
    (dedup_dir_b / "extra.txt").write_text("extra\n")
    dedup_res = e2e.run_checked([
        "python3", str(lexpack), "verify-dedup", str(dedup_dir_a), str(dedup_dir_b), str(g48_dir / "cas_dedup"),
    ])
    dedup_info = json.loads(dedup_res.stdout.strip())
    print(f"  [Gate 48 lexpack] manifest={mhash[:16]}... bytes={pack_info['total_bytes']} "
          f"chunks={pack_info['total_chunks']} dedup_saved={dedup_info['second']['dedup_saved_bytes']}B")

    conf_dir = g48_dir / "confs"
    e2e.run_checked([str(lexplex_bin), "--keygen", str(conf_dir)])
    clear_allowed(conf_dir)

    sw = L2VirtualSwitch()
    ips = ["10.42.0.11", "10.42.0.12", "10.42.0.13"]
    ext4_imgs: list[Path] = []
    procs: list[subprocess.Popen[bytes]] = []
    logs: list[list[str]] = [[], [], []]

    try:
        for i in range(3):
            ndir = g48_dir / f"node{i}"
            boot_dir = ndir / "iso_root" / "boot"
            boot_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
            shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")
            shutil.copy2(init_elf, boot_dir / "gate47_init.elf")

            initrd_path = boot_dir / "initrd.tar"
            with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
                e2e.add_tar_bytes(tf, "bin/lexplex", lexplex_bin.read_bytes(), 0o755)
                if i == 0:
                    e2e.add_tar_bytes(tf, "bin/lexplex_probe", probe_bin.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "run/secrets/operator_root.seed", (conf_dir / "operator_root.seed").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/lexplex.conf", (conf_dir / f"node{i}.conf").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/operator_root.pub", (conf_dir / "operator_root.pub").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/node_seed.key", (conf_dir / f"node{i}_seed.key").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/gate48", b"1\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
                if i == 0:
                    e2e.add_tar_bytes(tf, "etc/gate48_manifest.txt", (mhash + "\n").encode(), 0o644)
                    e2e.add_tar_bytes(tf, "bin/lexplex_echo_svc", svc_elf.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "bin/gate48_sat", sat_elf.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "bin/lexplex_vip_client", cli_elf.read_bytes(), 0o755)
                for arcname, real_path in sorted(host_libs.items()):
                    if arcname.endswith("ld-linux-x86-64.so.2"):
                        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
                    else:
                        e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

            (boot_dir / "limine.conf").write_text(
                "timeout: 0\n\n"
                "/LexellKernel\n"
                "    protocol: limine\n"
                "    kernel_path: boot():/boot/kernel.elf\n"
                "    module_path: boot():/boot/lexfsd.elf\n"
                "    module_cmdline: lexfsd\n"
                "    module_path: boot():/boot/gate47_init.elf\n"
                "    module_cmdline: gate47_init\n"
                "    module_path: boot():/boot/initrd.tar\n"
                "    module_cmdline: initrd\n"
            )
            iso_path = ndir / f"node{i}.iso"
            e2e.build_limine_iso(ndir / "iso_root", iso_path)

            ext4_img = ndir / f"ext4_node{i}.img"
            ext4_img.write_bytes(b"\0" * (32 * 1024 * 1024))
            e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", f"lexplex{i}", str(ext4_img)])
            ext4_imgs.append(ext4_img)

            cfg2_iso = build_config2_iso(ndir, i, ips[i])
            cmd = [
                e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "384M",
                "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
                "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                "-drive", f"file={ext4_img},if=none,id=vda,format=raw",
                "-device", "virtio-blk-pci,drive=vda,num-queues=2,vectors=3,disable-legacy=on",
                "-drive", f"file={cfg2_iso},if=none,id=vdb,format=raw,readonly=on",
                "-device", "virtio-blk-pci,drive=vdb,disable-legacy=on",
                "-netdev", f"socket,id=n0,connect=127.0.0.1:{sw.port}",
                "-device", f"virtio-net-pci,netdev=n0,mac={NODE_MACS[i]},disable-legacy=on",
                "-cdrom", str(iso_path),
            ]
            procs.append(subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT))

        t0 = time.monotonic()

        def reader_thr(idx: int, proc: subprocess.Popen[bytes]) -> None:
            assert proc.stdout is not None
            while True:
                line_b = proc.stdout.readline()
                if not line_b:
                    break
                logs[idx].append(line_b.decode("utf-8", errors="replace").replace("\r", ""))

        thrs = [threading.Thread(target=reader_thr, args=(i, procs[i]), daemon=True) for i in range(3)]
        for t in thrs:
            t.start()

        rcs = [-1, -1, -1]
        try:
            deadline = time.monotonic() + 30.0
            for i in range(3):
                rem = max(1.0, deadline - time.monotonic())
                rcs[i] = procs[i].wait(timeout=rem)
                if i == 0 and rcs[0] != 33:
                    raise RuntimeError(f"Gate 48 Node 0 exited early rc={rcs[0]}")
        except Exception as exc:
            for p in procs:
                if p.poll() is None:
                    p.kill()
            for t in thrs:
                t.join(timeout=1.0)
            dump = "\n".join(f"=== Node {i} (rc={procs[i].poll()}) ===\n" + "".join(logs[i]) for i in range(3))
            raise RuntimeError(f"{exc}\n{dump}") from exc
        for t in thrs:
            t.join(timeout=2.0)
        elapsed = time.monotonic() - t0
    finally:
        for p in procs:
            if p.poll() is None:
                p.kill()
        sw.stop()

    full_logs = ["".join(l) for l in logs]
    for i in range(3):
        if rcs[i] != 33:
            raise RuntimeError(f"Gate 48 Node {i} QEMU exited rc={rcs[i]}\n{full_logs[i]}")
        if "GATE48_NODE_CLEAN_EXIT" not in full_logs[i]:
            raise RuntimeError(f"Gate 48 Node {i} missing GATE48_NODE_CLEAN_EXIT\n{full_logs[i]}")

    for marker in ("GATE48_DEPLOY_PASS", "GATE48_VIP_SLA_OOM_PASS", "GATE48_STALE_NACK_PASS", "GATE48_PROBE_PASS"):
        if marker not in full_logs[0]:
            raise RuntimeError(f"Gate 48 Node 0 missing {marker}:\n{full_logs[0]}")

    m_dep = re.search(r"GATE48_DEPLOY_PASS leader=(\d+) term=(\d+) deploy_ms=(\d+) chunks_fetched=(\d+) bytes_fetched=(\d+)", full_logs[0])
    assert m_dep is not None
    deploy_ms = int(m_dep.group(3))
    chunks_fetched = int(m_dep.group(4))
    bytes_fetched = int(m_dep.group(5))
    if deploy_ms >= 15:
        raise RuntimeError(f"Gate 48 deploy_ms={deploy_ms}ms >= 15ms budget!")
    m_vip = re.search(r"GATE48_VIP_SLA_OOM_PASS (.+)", full_logs[0])
    m_stale = re.search(r"GATE48_STALE_NACK_PASS (.+)", full_logs[0])
    print(f"  [Gate 48 live] {m_vip.group(1) if m_vip else ''}")
    print(f"  [Gate 48 stale] {m_stale.group(1) if m_stale else ''}")

    if sw.lexwire_udp_9445 == 0 or sw.lexwire_magic_ok != sw.lexwire_udp_9445:
        raise RuntimeError(f"Gate 48 LexWire magic/count mismatch: udp9445={sw.lexwire_udp_9445} magic_ok={sw.lexwire_magic_ok}")
    if sw.lexwire_qos1_frames == 0:
        raise RuntimeError("Gate 48 observed 0 QOS_LATENCY_SLA (qos=1, TOS=0xB8) LexWire frames on wire!")
    if sw.lexwire_max_tcp_payload == 0 or sw.lexwire_max_tcp_payload > 1360 or sw.lexwire_mss1360_frames < 3:
        raise RuntimeError(
            f"Gate 48 MSS<=1360 segmentation failed: max_payload={sw.lexwire_max_tcp_payload} "
            f"mss1360_frames={sw.lexwire_mss1360_frames}"
        )
    if sw.lexwire_stale_nacks < 1:
        raise RuntimeError(f"Gate 48 observed 0 LEXWIRE_STALE_ROUTE NACKs on wire!")

    live_list: list[int] = []
    for i in range(3):
        m_lp = re.search(r"live_pages=(\d+)", full_logs[i])
        if not m_lp:
            raise RuntimeError(f"Gate 48 Node {i} missing live_pages:\n{full_logs[i]}")
        lp = int(m_lp.group(1))
        live_list.append(lp)
        if lp != 60:
            raise RuntimeError(f"Gate 48 Node {i} leaked frames: live_pages={lp} (expected 60)\n{full_logs[i]}")

    for i, img in enumerate(ext4_imgs):
        fsck_res = e2e.run_checked(["e2fsck", "-fn", str(img)])
        print(f"  [Gate 48 node{i} e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))

    print(
        f"  PASS Gate 48 (LexPlex S2 LexCAS + LexWire VIP + Quota): deploy_ms={deploy_ms}ms, "
        f"cas_fetched={chunks_fetched} chunks ({bytes_fetched}B), live_pages={live_list}, "
        f"wire(lw9445={sw.lexwire_udp_9445}, magic_ok={sw.lexwire_magic_ok}, qos1={sw.lexwire_qos1_frames}, "
        f"max_tcp_payload={sw.lexwire_max_tcp_payload}<=1360, mss1360={sw.lexwire_mss1360_frames}, "
        f"stale_nacks={sw.lexwire_stale_nacks}), elapsed={elapsed:.2f}s"
    )


def test_gate49a_deterministic_compiler(tmpdir: Path) -> Path:
    print("[Gate 49A] Verifying lxlc --deterministic compiler checks...")
    g49a_dir = tmpdir / "gate49a_det"
    g49a_dir.mkdir(parents=True, exist_ok=True)
    det_src = e2e.KERNEL_POC / "user" / "det_ledger_actor.lxl"
    det_bin = g49a_dir / "det_ledger_actor.elf"
    res_ok = e2e.run_checked(
        [str(e2e.LXLC), str(det_src), "--deterministic", "-o", str(det_bin)],
        env={"LXL_LIB": str(e2e.LXL_LIB)},
        timeout=60,
    )
    if res_ok.returncode != 0 or not det_bin.exists():
        raise RuntimeError(f"Gate 49A: det_ledger_actor.lxl failed --deterministic:\n{res_ok.stderr}")

    neg_cases = [
        ("neg_extern_rdtsc.lxl", [], 'extern "c" fn lxl_rdtsc(): u64\nfn main() { let _ = lxl_rdtsc() }\n'),
        ("neg_arch_rdmsr.lxl", ["-L", str(e2e.KERNEL_POC / "lib")], 'import "arch"\nfn main() { let _ = arch.rdmsr(0) }\n'),
        ("neg_arch_rdtsc.lxl", ["-L", str(e2e.KERNEL_POC / "lib")], 'import "arch"\nfn main() { let _ = arch.rdtsc() }\n'),
        ("neg_time_now.lxl", [], 'import "time"\nfn main() { let _ = time.now() }\n'),
        ("neg_crypto_rand.lxl", [], 'import "crypto"\nfn main() { let _ = crypto.randomBytes(16) }\n'),
        ("neg_task_spawn.lxl", [], 'import "task"\nfn w(x: int): int { return x }\nfn main() { task.scope(fn(s: mut &task.Scope) { s.spawn(w, 1) }) }\n'),
        ("neg_task_sig.lxl", [], 'import "task"\nfn main() { task.watchSignals(&[15]) }\n'),
    ]
    for fname, extra_args, code in neg_cases:
        fpath = g49a_dir / fname
        fpath.write_text(code)
        outp = g49a_dir / (fname + ".out")
        r = subprocess.run(
            [str(e2e.LXLC), str(fpath), "--deterministic", *extra_args, "-o", str(outp)],
            env=dict(os.environ, LXL_LIB=str(e2e.LXL_LIB)),
            capture_output=True,
            text=True,
            timeout=30,
        )
        if r.returncode == 0 or "--deterministic" not in r.stderr:
            raise RuntimeError(
                f"Gate 49A: {fname} was not cleanly rejected with --deterministic!\n"
                f"rc={r.returncode}\nstdout={r.stdout}\nstderr={r.stderr}"
            )
    print(
        f"  PASS Gate 49A (lxlc --deterministic): det_ledger_actor.lxl compiled ({det_bin.stat().st_size}B), "
        f"{len(neg_cases)} nondeterministic programs rejected with --deterministic"
    )
    return det_bin


def _ledger_cluster(work: Path, kbuild: Path, det_actor_bin: Path, sw: L2VirtualSwitch,
                    marks: tuple[str, ...]) -> tuple[list[list[str]], list[Path]]:
    """Three nodes with what the ledger probes deploy: each one's QEMU command line and disk.
    `marks` names the /etc files that pick the probe."""
    lexplex_bin, probe_bin = compile_lexplex_bins(work)
    host_libs = e2e.collect_host_ldd_libs([lexplex_bin, probe_bin, det_actor_bin])

    init_elf = work / "gate47_init.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "gate47_init.c"),
        "-o", str(init_elf),
    ])
    svc_elf = work / "lexplex_echo_svc.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "lexplex_echo_svc.c"),
        "-o", str(svc_elf),
    ])
    cli_elf = work / "lexplex_vip_client.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "lexplex_vip_client.c"),
        "-o", str(cli_elf),
    ])

    lexpack = e2e.KERNEL_POC / "tools" / "lexpack.py"
    echo_pack = json.loads(e2e.run_checked(["python3", str(lexpack), "pack", str(svc_elf), str(work / "cas_echo")]).stdout.strip())
    ledger_pack = json.loads(e2e.run_checked(["python3", str(lexpack), "pack", str(det_actor_bin), str(work / "cas_ledger")]).stdout.strip())
    echo_mhash = echo_pack["manifest_hash"]
    ledger_mhash = ledger_pack["manifest_hash"]
    print(f"  [Gate 49B lexpack] echo={echo_mhash[:16]}... ({echo_pack['total_bytes']}B), ledger={ledger_mhash[:16]}... ({ledger_pack['total_bytes']}B)")

    conf_dir = work / "confs"
    e2e.run_checked([str(lexplex_bin), "--keygen", str(conf_dir)])
    clear_allowed(conf_dir)

    ips = ["10.42.0.11", "10.42.0.12", "10.42.0.13"]
    ext4_imgs: list[Path] = []
    cmds: list[list[str]] = []
    for i in range(3):
        ndir = work / f"node{i}"
        boot_dir = ndir / "iso_root" / "boot"
        boot_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
        shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")
        shutil.copy2(init_elf, boot_dir / "gate47_init.elf")

        initrd_path = boot_dir / "initrd.tar"
        with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
            e2e.add_tar_bytes(tf, "bin/lexplex", lexplex_bin.read_bytes(), 0o755)
            if i == 0:
                e2e.add_tar_bytes(tf, "bin/lexplex_probe", probe_bin.read_bytes(), 0o755)
                e2e.add_tar_bytes(tf, "run/secrets/operator_root.seed", (conf_dir / "operator_root.seed").read_bytes(), 0o600)
            e2e.add_tar_bytes(tf, "etc/lexplex.conf", (conf_dir / f"node{i}.conf").read_bytes(), 0o644)
            e2e.add_tar_bytes(tf, "run/secrets/operator_root.pub", (conf_dir / "operator_root.pub").read_bytes(), 0o644)
            e2e.add_tar_bytes(tf, "run/secrets/node_seed.key", (conf_dir / f"node{i}_seed.key").read_bytes(), 0o600)
            for mark in marks:
                e2e.add_tar_bytes(tf, "etc/" + mark, b"1\n", 0o644)
            e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
            e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
            if i == 0:
                e2e.add_tar_bytes(tf, "etc/gate49_echo_manifest.txt", (echo_mhash + "\n").encode(), 0o644)
                e2e.add_tar_bytes(tf, "etc/gate49_ledger_manifest.txt", (ledger_mhash + "\n").encode(), 0o644)
                e2e.add_tar_bytes(tf, "bin/lexplex_echo_svc", svc_elf.read_bytes(), 0o755)
                e2e.add_tar_bytes(tf, "bin/det_ledger_actor", det_actor_bin.read_bytes(), 0o755)
            if i == 2:
                e2e.add_tar_bytes(tf, "bin/lexplex_vip_client", cli_elf.read_bytes(), 0o755)
            for arcname, real_path in sorted(host_libs.items()):
                if arcname.endswith("ld-linux-x86-64.so.2"):
                    e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                    e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
                else:
                    e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

        (boot_dir / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexfsd.elf\n"
            "    module_cmdline: lexfsd\n"
            "    module_path: boot():/boot/gate47_init.elf\n"
            "    module_cmdline: gate47_init\n"
            "    module_path: boot():/boot/initrd.tar\n"
            "    module_cmdline: initrd\n"
        )
        iso_path = ndir / f"node{i}.iso"
        e2e.build_limine_iso(ndir / "iso_root", iso_path)

        ext4_img = ndir / f"ext4_node{i}.img"
        ext4_img.write_bytes(b"\0" * (32 * 1024 * 1024))
        e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", f"lexplex{i}", str(ext4_img)])
        ext4_imgs.append(ext4_img)

        cfg2_iso = build_config2_iso(ndir, i, ips[i])
        cmd = [
            e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "384M",
            "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
            "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
            "-drive", f"file={ext4_img},if=none,id=vda,format=raw",
            "-device", "virtio-blk-pci,drive=vda,num-queues=2,vectors=3,disable-legacy=on",
            "-drive", f"file={cfg2_iso},if=none,id=vdb,format=raw,readonly=on",
            "-device", "virtio-blk-pci,drive=vdb,disable-legacy=on",
            "-netdev", f"socket,id=n0,connect=127.0.0.1:{sw.port}",
            "-device", f"virtio-net-pci,netdev=n0,mac={NODE_MACS[i]},disable-legacy=on",
            "-cdrom", str(iso_path),
        ]
        cmds.append(cmd)
    return cmds, ext4_imgs


def test_gate49b_nonstop_failover_and_partition_policies(tmpdir: Path, kbuild: Path, det_actor_bin: Path) -> None:
    print("[Gate 49B] Booting 3-VM live KVM cluster for PartitionPolicy + kill -9 NonStop Failover...")
    g49_dir = tmpdir / "gate49_lexplex"
    g49_dir.mkdir(parents=True, exist_ok=True)

    sw = ReplaySwitch(1)        # the primary that is killed
    cmds, ext4_imgs = _ledger_cluster(g49_dir, kbuild, det_actor_bin, sw, ("gate49",))
    node1_cmd, node2_cmd = cmds[1], cmds[2]
    procs: list[subprocess.Popen[bytes]] = []
    logs: list[list[str]] = [[], [], []]
    node2_partitioned = threading.Event()
    node2_healed = threading.Event()
    node1_killed = threading.Event()
    node1_booted: list[int] = []        # where in logs[1] its second life begins
    node1_redeploy: list[int] = []      # and where the primary is deployed there again
    node2_booted: list[int] = []        # likewise, for logs[2]
    killed_rc: list[int] = []
    kill_ts: list[float] = [0.0]

    try:
        for cmd in cmds:
            procs.append(subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT))

        t0 = time.monotonic()

        def reader_thr(idx: int, proc: subprocess.Popen[bytes]) -> None:
            assert proc.stdout is not None
            while True:
                line_b = proc.stdout.readline()
                if not line_b:
                    break
                line_s = line_b.decode("utf-8", errors="replace").replace("\r", "")
                logs[idx].append(line_s)
                if idx == 0:
                    if "GATE49_STEP1_PARTITION_NODE2" in line_s and not node2_partitioned.is_set():
                        sw.block_mac(NODE_MACS[2])
                        node2_partitioned.set()
                        print(f"  [L2Switch] Partitioned Node 2 ({NODE_MACS[2]})")
                    elif "GATE49_STEP3_KILL_NODE1" in line_s and not node1_killed.is_set():
                        sw.replaying = True     # it still seems to gossip, if that is believed
                        procs[1].kill()
                        kill_ts[0] = time.monotonic()
                        node1_killed.set()
                        print(f"  [PSU Explosion] Sent SIGKILL (kill -9) to Node 1 QEMU pid={procs[1].pid}")
                    elif "GATE49_STEP4_BOOT_NODE1" in line_s and not node1_booted:
                        sw.replaying = False
                        killed_rc.append(procs[1].wait(timeout=5.0))
                        thrs[1].join(timeout=2.0)
                        node1_booted.append(len(logs[1]))
                        procs[1] = subprocess.Popen(node1_cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                                    stderr=subprocess.STDOUT)
                        thrs[1] = threading.Thread(target=reader_thr, args=(1, procs[1]), daemon=True)
                        thrs[1].start()
                        print(f"  [PSU Explosion] Booted Node 1 again, QEMU pid={procs[1].pid}")
                    elif "GATE49_STEP6_REDEPLOY_ACTIVE" in line_s and not node1_redeploy:
                        node1_redeploy.append(len(logs[1]))
                    elif "GATE49_STEP5_RESTART_NODE2" in line_s and not node2_booted:
                        procs[2].kill()
                        procs[2].wait(timeout=5.0)
                        thrs[2].join(timeout=2.0)
                        node2_booted.append(len(logs[2]))
                        procs[2] = subprocess.Popen(node2_cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                                    stderr=subprocess.STDOUT)
                        thrs[2] = threading.Thread(target=reader_thr, args=(2, procs[2]), daemon=True)
                        thrs[2].start()
                        print(f"  [PSU Explosion] Booted the promoted Node 2 again, QEMU pid={procs[2].pid}")
                elif idx == 2:
                    if "GATE49_SURVIVE_PARTITION_PASS" in line_s and not node2_healed.is_set():
                        sw.unblock_mac(NODE_MACS[2])
                        node2_healed.set()
                        print(f"  [L2Switch] Healed Node 2 ({NODE_MACS[2]})")

        thrs = [threading.Thread(target=reader_thr, args=(i, procs[i]), daemon=True) for i in range(3)]
        for t in thrs:
            t.start()

        rcs: list[int] = [-1, -1, -1]
        try:
            deadline = time.monotonic() + 30.0
            for i in [0, 2]:
                rem = max(1.0, deadline - time.monotonic())
                rcs[i] = procs[i].wait(timeout=rem)
                if i == 0 and rcs[0] != 33:
                    raise RuntimeError(f"Gate 49B Node 0 exited early rc={rcs[0]}")
            rcs[1] = procs[1].wait(timeout=10.0)
        except Exception as exc:
            for p in procs:
                if p.poll() is None:
                    p.kill()
            for t in thrs:
                t.join(timeout=1.0)
            dump = "\n".join(f"=== Node {i} (rc={procs[i].poll()}) ===\n" + "".join(logs[i]) for i in range(3))
            raise RuntimeError(f"{exc}\n{dump}") from exc
        for t in thrs:
            t.join(timeout=2.0)
        elapsed = time.monotonic() - t0
    finally:
        for p in procs:
            if p.poll() is None:
                p.kill()
        sw.stop()

    full_logs = ["".join(l) for l in logs]
    if not node2_partitioned.is_set() or not node2_healed.is_set() or not node1_killed.is_set():
        raise RuntimeError(
            f"Gate 49B state flags incomplete: part={node2_partitioned.is_set()} "
            f"heal={node2_healed.is_set()} kill={node1_killed.is_set()}\n"
            f"--- Node 0 ---\n{full_logs[0]}\n--- Node 2 ---\n{full_logs[2]}"
        )
    if killed_rc != [-9]:
        raise RuntimeError(f"Gate 49B Node 1 expected rc=-9 (SIGKILL), got {killed_rc}")
    if not node1_redeploy:
        raise RuntimeError(f"Gate 49B did not reach the second deploy of the primary\n{full_logs[0]}\n{full_logs[2]}")
    again = "".join(logs[1][node1_booted[0]:node1_redeploy[0]])
    if rcs[1] != 33 or "services: started echo-mark" not in again or "echo-mark exited" in again:
        raise RuntimeError(f"Gate 49B Node 1 booted again but did not start its service, rc={rcs[1]}\n{again}")
    if "started ledger/det-ledger" in again or "[det_ledger" in again:
        raise RuntimeError(f"Gate 49B the old primary came back on Node 1\n{again}")
    if "GATE49_STEP5_PRIMARY_AGAIN" not in full_logs[0] or "started ledger/det-ledger" not in "".join(logs[2][node2_booted[0]:]):
        raise RuntimeError(f"Gate 49B the promoted Node 2 did not serve again after its restart\n{full_logs[0]}\n{full_logs[2]}")
    for i in [0, 2]:
        if rcs[i] != 33:
            raise RuntimeError(f"Gate 49B surviving Node {i} exited rc={rcs[i]} (expected 33)\n{full_logs[i]}")
        if "GATE49_NODE_CLEAN_EXIT" not in full_logs[i]:
            raise RuntimeError(f"Gate 49B surviving Node {i} missing GATE49_NODE_CLEAN_EXIT\n{full_logs[i]}")

    if not any("although it is DRAINED" in log for log in full_logs):
        raise RuntimeError("Gate 49B: no node said that it failed over onto a drained node")
    if "GATE49_SURVIVE_PARTITION_PASS" not in full_logs[2]:
        raise RuntimeError(f"Gate 49B Node 2 missing GATE49_SURVIVE_PARTITION_PASS:\n{full_logs[2]}")
    if "GATE49_STEP2_WRITES_PASS" not in full_logs[0] or "GATE49_PROBE_PASS" not in full_logs[0]:
        raise RuntimeError(f"Gate 49B Node 0 missing Gate 49 pass markers:\n{full_logs[0]}")

    m_p49 = re.search(
        r"GATE49_PROBE_PASS promotion_ms=(\d+) guard_wait_ms=(\d+) pre_balance=(\d+) post_balance=(\d+) tx_count=(\d+) gen=(\d+) survive_kept_alive=(\d+)",
        full_logs[0],
    )
    if not m_p49:
        raise RuntimeError(f"Gate 49B missing GATE49_PROBE_PASS metrics:\n{full_logs[0]}")
    promo_ms = int(m_p49.group(1))
    guard_wait_ms = int(m_p49.group(2))
    pre_bal = int(m_p49.group(3))
    post_bal = int(m_p49.group(4))
    tx_count = int(m_p49.group(5))
    gen = int(m_p49.group(6))
    survive_alive = int(m_p49.group(7))

    if promo_ms >= 10:
        raise RuntimeError(f"Gate 49B promotion_ms={promo_ms}ms >= 10ms budget!\n{full_logs[0]}")
    if guard_wait_ms < 270:
        raise RuntimeError(f"Gate 49B guard_wait_ms={guard_wait_ms}ms < 270ms (250ms lease + 20ms guard band)!")
    if pre_bal != 210 or post_bal != 325 or tx_count != 25 or gen != 2 or survive_alive != 1:
        raise RuntimeError(
            f"Gate 49B ledger/policy mismatch: pre={pre_bal} post={post_bal} tx={tx_count} gen={gen} survive={survive_alive}"
        )

    check_vip_crossed(sw, full_logs[0], "Gate 49B")
    if sw.replayed < 10:      # 13 ms apart: most of the 250 ms lease
        raise RuntimeError(f"Gate 49B replayed the killed primary's gossip {sw.replayed} times, "
                           f"{len(sw.clear)} WLM2 and {len(sw.sealed)} sealed ones recorded")

    live_list: list[int] = []
    for i in [0, 2]:
        m_lp = re.search(r"live_pages=(\d+)", full_logs[i])
        if not m_lp:
            raise RuntimeError(f"Gate 49B Node {i} missing live_pages:\n{full_logs[i]}")
        lp = int(m_lp.group(1))
        live_list.append(lp)
        if lp != 60:
            raise RuntimeError(f"Gate 49B Node {i} leaked frames: live_pages={lp} (expected 60)\n{full_logs[i]}")

    for i in [0, 2]:
        fsck_res = e2e.run_checked(["e2fsck", "-fn", str(ext4_imgs[i])])
        print(f"  [Gate 49B node{i} e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))

    print(
        f"  PASS Gate 49B (LexPlex S3 NonStop Failover + PartitionPolicies): "
        f"promotion_ms={promo_ms}ms (<10ms), guard_wait_ms={guard_wait_ms}ms (>=270ms), "
        f"pre_balance={pre_bal}, post_balance={post_bal}, tx_count={tx_count} (0 lost!), gen={gen}, "
        f"survive_kept_alive={survive_alive}, live_pages={live_list}, gossip_replayed={sw.replayed}, "
        f"wire(lw9445={sw.lexwire_udp_9445}, magic_ok={sw.lexwire_magic_ok}, part_drop={sw.dropped_partition}), "
        f"elapsed={elapsed:.2f}s"
    )


class ReplaySwitch(L2VirtualSwitch):
    """Records what one node gossips. While `replaying`, sends it all again, every 13 ms a
    sealed datagram and one of the first WLM2 ones, from before that node was known to
    seal. (Not the nodes' own 10 ms, so that a replay does not always come right after a
    node's own.)"""

    def __init__(self, node: int) -> None:
        self.node = mac_str_to_bytes(NODE_MACS[node])
        self.sealed: list[bytes] = []
        self.clear: list[bytes] = []
        self.replaying = False
        self.replayed = 0
        self.sending = threading.RLock()     # the switch's thread and the replaying one
        super().__init__()
        threading.Thread(target=self._replay, daemon=True).start()

    def _forward_frame(self, src_sock: socket.socket, frame: bytes) -> None:
        with self.sending:
            super()._forward_frame(src_sock, frame)
        if self.replaying or len(frame) < 46 or frame[6:12] != self.node or frame[12:14] != b"\x08\x00" or frame[23] != 17:
            return
        at = 14 + (frame[14] & 15) * 4
        if struct.unpack_from("!H", frame, at + 2)[0] not in (9441, 9442):
            return
        if frame[at + 8:at + 12] == b"3MLW":
            self.sealed = self.sealed[-199:] + [frame]
        elif len(self.clear) < 20:
            self.clear.append(frame)

    def _flush(self, t: socket.socket) -> None:
        with self.sending:
            super()._flush(t)

    def _replay(self) -> None:
        while not self._stop.is_set():
            if self.replaying and self.sealed and self.clear:
                for recorded in (self.sealed, self.clear):
                    old = recorded[self.replayed % len(recorded)]
                    with self.sending:
                        for c in list(self._clients):
                            self._send(c, struct.pack(">I", len(old)) + old)
                self.replayed += 1
            time.sleep(0.013)


class HoldSwitch(L2VirtualSwitch):
    """Of a node in `held`, only ARP and gossip pass: the others still hear its heartbeats,
    and nothing it asks reaches them. Of a node in `mute`, everything but gossip passes."""

    def __init__(self) -> None:
        self.held: set[bytes] = set()
        self.mute: set[bytes] = set()
        super().__init__()

    def _forward_frame(self, src_sock: socket.socket, frame: bytes) -> None:
        src = frame[6:12]
        ipv4 = len(frame) >= 34 and frame[12:14] == b"\x08\x00"
        gossip = False
        if ipv4 and frame[23] == 17:
            at = 14 + (frame[14] & 15) * 4
            gossip = len(frame) >= at + 4 and struct.unpack_from("!H", frame, at + 2)[0] in (9441, 9442)
        if (ipv4 and not gossip and src in self.held) or (gossip and src in self.mute):
            return
        super()._forward_frame(src_sock, frame)


def _stopped_primary_case(case: str, work: Path, kbuild: Path, det_actor_bin: Path) -> str:
    work.mkdir(parents=True, exist_ok=True)
    sw = HoldSwitch()
    cmds, _imgs = _ledger_cluster(work, kbuild, det_actor_bin, sw, ("gate49", "gate68"))
    logs: list[list[tuple[float, str]]] = [[], [], []]
    nodes: list[int] = []           # primary, standby, leader
    released: list[float] = []      # when the standby was heard again
    verdict = threading.Event()
    procs: list[subprocess.Popen[bytes]] = []
    timers: list[threading.Timer] = []

    def later(secs: float, what) -> None:
        timers.append(threading.Timer(secs, what))
        timers[-1].start()

    def heard_again(standby: bytes) -> None:
        released.append(time.monotonic())
        sw.mute.discard(standby)

    def cut() -> None:
        pri, stb = (mac_str_to_bytes(NODE_MACS[n]) for n in nodes[:2])
        if case == "cut":
            sw.block_mac(NODE_MACS[nodes[0]])
            return
        sw.held.add(pri)
        if case == "nostandby":
            sw.mute.add(stb)
            later(4.0, lambda: heard_again(stb))
        later(1.0, lambda: sw.held.discard(pri))

    def read(idx: int, proc: subprocess.Popen[bytes]) -> None:
        assert proc.stdout is not None
        for raw in iter(proc.stdout.readline, b""):
            line = raw.decode("utf-8", errors="replace").replace("\r", "")
            logs[idx].append((time.monotonic(), line))
            m = re.search(r"GATE68_CUT primary=(\d) standby=(\d) leader=(\d)", line)
            if idx == 0 and m and not nodes:
                nodes.extend(int(g) for g in m.groups())
                cut()
            if "GATE68_PASS" in line or "[gate68_probe] FAIL" in line:
                verdict.set()

    try:
        for cmd in cmds:
            procs.append(subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT))
        for i in range(3):
            threading.Thread(target=read, args=(i, procs[i]), daemon=True).start()
        verdict.wait(60.0)
        time.sleep(0.2)
    finally:
        for t in timers:
            t.cancel()
        for p in procs:
            if p.poll() is None:
                p.kill()
        sw.stop()

    def dump() -> str:
        return "\n".join(f"=== Node {i} ===\n" + "".join(l for _, l in logs[i])[-6000:] for i in range(3))

    def first(text: str, idx: int | None = None) -> float | None:
        at = [t for i in range(3) if idx is None or i == idx for t, line in logs[i] if text in line]
        return min(at) if at else None

    def need(ok: bool, what: str) -> None:
        if not ok:
            raise RuntimeError(f"Gate 68 {case}: {what}\n{dump()}")

    need(bool(nodes), "the probe did not get as far as the cut")
    pri, stb, _leader = nodes
    need(first("GATE68_PASS", 0) is not None, "the standby did not take over, or writes were lost")
    fenced = first("FENCED primary svc=ledger/det-ledger", pri)
    done = [(t, line) for i in range(3) for t, line in logs[i] if "GATE49_PROMOTED_ACTIVE" in line]
    need(fenced is not None and len(done) == 1, f"one fence and one promotion expected, got {len(done)} promotions")
    began = done[0][0] - int(re.search(r"promotion_ms=(\d+)", done[0][1])[1]) / 1000
    need(fenced < began, f"the standby was made primary {1000 * (fenced - began):.0f} ms before the primary stopped")
    said = first(f"says it has stopped; node {stb} takes over")
    if case == "cut":
        need(said is None, "the cut off primary was heard")
    else:
        need(said is not None and first("has stopped; telling the leader", pri) is not None,
             "the standby took over without the primary saying that it had stopped")
    if case == "nostandby":
        alert = first("ALERT ledger/det-ledger is DOWN")
        need(alert is not None and bool(released) and alert < released[0] < began,
             "no alert while no standby was heard, or a promotion before it was")
        need(first("is DOWN: the leader says that no standby answers", pri) is not None,
             "the primary's node did not say that the service is down")
        need(first("GATE68_DOWN_LISTED", 0) is not None, "/status did not list the service as down")
    return f"{case}: stopped {1000 * (began - fenced):.0f} ms before the promotion"


def test_gate68_lexplex_stopped_primary(tmpdir: Path, kbuild: Path, det_actor_bin: Path,
                                        cases: tuple[str, ...] = ("stall", "nostandby", "cut")) -> None:
    print("[Gate 68] A primary that stops itself: its standby takes over (3 VMs, one cluster a case)...")
    t0 = time.monotonic()
    said = [_stopped_primary_case(c, tmpdir / f"gate68_{c}", kbuild, det_actor_bin) for c in cases]
    print(f"  PASS Gate 68 (stopped primary): {'; '.join(said)}; no answered write lost, elapsed={time.monotonic() - t0:.1f}s")


def build_lexplex_hotswap_kernel(out_dir: Path, version_str: str, label: str, queues: int | None = None,
                                 dies: bool = False) -> Path:
    """`queues`: another magic number for the send queues' state, as a kernel with another layout of it
    has; the kernel then drops the state the one before it left.
    `dies`: the kernel halts as soon as it is entered, as one with a fault early in it."""
    src_dir = out_dir / "src"
    src_dir.mkdir(parents=True, exist_ok=True)
    for src in (e2e.KERNEL_POC / "kernel").glob("*.lxl"):
        shutil.copy2(src, src_dir / src.name)
    if queues is not None:
        txq = src_dir / "txq.lxl"
        txt, n = re.subn(r"(pub const MAGIC: u64 = 0x5458_51)..", rf"\g<1>{queues:02x}", txq.read_text())
        if n != 1:
            raise RuntimeError("no MAGIC in kernel/txq.lxl")
        txq.write_text(txt)

    v1_banner = '"0.1.0-shared-nothing"'
    for fname in ("sched.lxl", "procfs.lxl"):
        fpath = src_dir / fname
        txt = fpath.read_text()
        if v1_banner not in txt and fname == "sched.lxl":
            raise RuntimeError(f"Expected {v1_banner} in kernel/{fname}")
        if fname == "sched.lxl":
            fpath.write_text(txt.replace(v1_banner, f'"{version_str}"'))
        else:
            fpath.write_text(txt.replace("version=0.1.0-shared-nothing", f"version={version_str}"))

    obj_path = out_dir / f"lexell_{label}.o"
    e2e.run_checked(
        [str(e2e.LXLC), str(src_dir / "boot.lxl"), "--kernel", "--emit-obj", "-O", "-L", str(e2e.KERNEL_POC / "lib"), "-o", str(obj_path)],
        env={"LXL_LIB": str(e2e.LXL_LIB)},
    )

    hs_o = out_dir / "hotswap_v2.o"
    trap_o = out_dir / "trap.o"
    e2e.write_state_mark(out_dir, src_dir)
    entry_s = e2e.KERNEL_POC / "boot" / "hotswap_v2.S"
    if dies:
        txt = entry_s.read_text()
        at = "lxl_hotswap_enter:\n    cli\n"
        if txt.count(at) != 1:
            raise RuntimeError("no entry in boot/hotswap_v2.S to halt at")
        entry_s = out_dir / "hotswap_v2.S"
        entry_s.write_text(txt.replace(at, at + "1:  hlt\n    jmp 1b\n"))
    e2e.run_checked([e2e.CC, "-m64", f"-Wa,-I,{out_dir}", "-c", str(entry_s), "-o", str(hs_o)])
    e2e.run_checked([e2e.CC, "-m64", f"-Wa,-I,{out_dir}", "-c", str(e2e.KERNEL_POC / "boot" / "trap.S"), "-o", str(trap_o)])

    elf_path = out_dir / f"kernel_{label}.elf"
    e2e.run_checked([
        e2e.LD, "-m", "elf_x86_64", "-nostdlib", "-static", "--no-undefined",
        "-z", "max-page-size=0x1000", "-T", str(e2e.KERNEL_POC / "boot" / "kernel_v2.ld"),
        str(hs_o), str(trap_o), str(obj_path), "-o", str(elf_path),
    ])

    disasm = e2e.run_checked([e2e.OBJDUMP, "-d", "-Mintel", str(elf_path)]).stdout
    if re.search(r"\t(.*[ \t])?lock\b", disasm, re.IGNORECASE):
        raise RuntimeError(f"Unexpected LOCK instruction found in {elf_path.name}")
    if re.search(r"\b[xyz]mm[0-9]+\b", disasm, re.IGNORECASE):
        raise RuntimeError(f"Unexpected XMM/YMM/ZMM instruction found in {elf_path.name}")
    print(f"  [Gate 50 {label}] VERIFIED: {elf_path.name} ({elf_path.stat().st_size} B) version={version_str!r}, 0 LOCK, 0 XMM/YMM/ZMM")
    return elf_path


def verify_zero_secrets_on_ext4(img_path: Path, node_idx: int) -> None:
    root_ls = e2e.run_checked(["debugfs", "-R", "ls -l /", str(img_path)]).stdout
    if "run" in root_ls.split() or "secrets" in root_ls or "operator_root" in root_ls or "node_seed" in root_ls:
        raise RuntimeError(f"Gate 50 node{node_idx} ext4 / contains unexpected secret entry:\n{root_ls}")
    etc_ls = e2e.run_checked(["debugfs", "-R", "ls -l /etc", str(img_path)]).stdout
    if "secret" in etc_ls or "operator_root" in etc_ls or "seed" in etc_ls:
        raise RuntimeError(f"Gate 50 node{node_idx} ext4 /etc contains secret file:\n{etc_ls}")
    conf_txt = e2e.run_checked(["debugfs", "-R", "cat /etc/lexplex.conf", str(img_path)]).stdout
    if "node_seed=" in conf_txt or "operator_root" in conf_txt:
        raise RuntimeError(f"Gate 50 node{node_idx} ext4 /etc/lexplex.conf leaked private seed:\n{conf_txt}")


def test_gate50_signed_canary_hotswap_and_observability(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 50] Booting 3-VM live KVM cluster for Signed Canary kexec_core + FFDC Rollback + /metrics + RFC 5424 Syslog...")
    g50_dir = tmpdir / "gate50_lexplex"
    g50_dir.mkdir(parents=True, exist_ok=True)

    lexplex_bin, probe_bin = compile_lexplex_bins(g50_dir)
    host_libs = e2e.collect_host_ldd_libs([lexplex_bin, probe_bin])

    init_elf = g50_dir / "gate47_init.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "gate47_init.c"),
        "-o", str(init_elf),
    ])
    svc_elf = g50_dir / "lexplex_echo_svc.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "lexplex_echo_svc.c"),
        "-o", str(svc_elf),
    ])

    v2_elf = build_lexplex_hotswap_kernel(g50_dir / "build_v2", "0.2.0-lexplex-v2", "v2")
    bad_elf = build_lexplex_hotswap_kernel(g50_dir / "build_bad", "0.2.1-lexplex-bad", "bad")

    conf_dir = g50_dir / "confs"
    e2e.run_checked([str(lexplex_bin), "--keygen", str(conf_dir)])
    clear_allowed(conf_dir)

    v2_sign_info = json.loads(e2e.run_checked([str(lexplex_bin), "--sign", str(conf_dir / "operator_root.seed"), str(v2_elf)]).stdout.strip())
    bad_sign_info = json.loads(e2e.run_checked([str(lexplex_bin), "--sign", str(conf_dir / "operator_root.seed"), str(bad_elf)]).stdout.strip())

    lexpack = e2e.KERNEL_POC / "tools" / "lexpack.py"
    echo_pack = json.loads(e2e.run_checked(["python3", str(lexpack), "pack", str(svc_elf), str(g50_dir / "cas_echo")]).stdout.strip())
    v2_pack = json.loads(e2e.run_checked(["python3", str(lexpack), "pack", str(v2_elf), str(g50_dir / "cas_v2")]).stdout.strip())
    bad_pack = json.loads(e2e.run_checked(["python3", str(lexpack), "pack", str(bad_elf), str(g50_dir / "cas_bad")]).stdout.strip())

    release_txt = (
        f"echo_hash={echo_pack['manifest_hash']}\n"
        f"v2_hash={v2_pack['manifest_hash']}\n"
        f"v2_sig={v2_sign_info['sig']}\n"
        f"bad_hash={bad_pack['manifest_hash']}\n"
        f"bad_sig={bad_sign_info['sig']}\n"
    )
    print(
        f"  [Gate 50 signed artifacts] v2={v2_pack['manifest_hash'][:16]}... sig={v2_sign_info['sig'][:16]}..., "
        f"bad={bad_pack['manifest_hash'][:16]}... sig={bad_sign_info['sig'][:16]}..."
    )

    sw = L2VirtualSwitch()
    ips = ["10.42.0.11", "10.42.0.12", "10.42.0.13"]
    ext4_imgs: list[Path] = []
    procs: list[subprocess.Popen[bytes]] = []
    logs: list[list[str]] = [[], [], []]

    try:
        for i in range(3):
            ndir = g50_dir / f"node{i}"
            boot_dir = ndir / "iso_root" / "boot"
            boot_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
            shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")
            shutil.copy2(init_elf, boot_dir / "gate47_init.elf")

            initrd_path = boot_dir / "initrd.tar"
            with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
                e2e.add_tar_bytes(tf, "bin/lexplex", lexplex_bin.read_bytes(), 0o755)
                if i == 0:
                    e2e.add_tar_bytes(tf, "bin/lexplex_probe", probe_bin.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "run/secrets/operator_root.seed", (conf_dir / "operator_root.seed").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/lexplex.conf", (conf_dir / f"node{i}.conf").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/operator_root.pub", (conf_dir / "operator_root.pub").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/node_seed.key", (conf_dir / f"node{i}_seed.key").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/gate50", b"1\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
                if i == 0:
                    e2e.add_tar_bytes(tf, "etc/gate50_release.txt", release_txt.encode(), 0o644)
                    e2e.add_tar_bytes(tf, "bin/lexplex_echo_svc", svc_elf.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "boot/kernel_v2.elf", v2_elf.read_bytes(), 0o644)
                    e2e.add_tar_bytes(tf, "boot/kernel_bad.elf", bad_elf.read_bytes(), 0o644)
                for arcname, real_path in sorted(host_libs.items()):
                    if arcname.endswith("ld-linux-x86-64.so.2"):
                        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
                    else:
                        e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

            (boot_dir / "limine.conf").write_text(
                "timeout: 0\n\n"
                "/LexellKernel\n"
                "    protocol: limine\n"
                "    kernel_path: boot():/boot/kernel.elf\n"
                "    module_path: boot():/boot/lexfsd.elf\n"
                "    module_cmdline: lexfsd\n"
                "    module_path: boot():/boot/gate47_init.elf\n"
                "    module_cmdline: gate47_init\n"
                "    module_path: boot():/boot/initrd.tar\n"
                "    module_cmdline: initrd\n"
            )
            iso_path = ndir / f"node{i}.iso"
            e2e.build_limine_iso(ndir / "iso_root", iso_path)

            ext4_img = ndir / f"ext4_node{i}.img"
            ext4_img.write_bytes(b"\0" * (32 * 1024 * 1024))
            e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", f"lexplex{i}", str(ext4_img)])
            ext4_imgs.append(ext4_img)

            cfg2_iso = build_config2_iso(ndir, i, ips[i])
            cmd = [
                e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "384M",
                "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
                "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                "-drive", f"file={ext4_img},if=none,id=vda,format=raw",
                "-device", "virtio-blk-pci,drive=vda,num-queues=2,vectors=3,disable-legacy=on",
                "-drive", f"file={cfg2_iso},if=none,id=vdb,format=raw,readonly=on",
                "-device", "virtio-blk-pci,drive=vdb,disable-legacy=on",
                "-netdev", f"socket,id=n0,connect=127.0.0.1:{sw.port}",
                "-device", f"virtio-net-pci,netdev=n0,mac={NODE_MACS[i]},disable-legacy=on",
                "-cdrom", str(iso_path),
            ]
            procs.append(subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT))

        t0 = time.monotonic()

        def reader_thr(idx: int, proc: subprocess.Popen[bytes]) -> None:
            assert proc.stdout is not None
            while True:
                line_b = proc.stdout.readline()
                if not line_b:
                    break
                logs[idx].append(line_b.decode("utf-8", errors="replace").replace("\r", ""))

        thrs = [threading.Thread(target=reader_thr, args=(i, procs[i]), daemon=True) for i in range(3)]
        for t in thrs:
            t.start()

        rcs: list[int] = [-1, -1, -1]
        try:
            deadline = time.monotonic() + 60.0
            for i in range(3):
                rem = max(1.0, deadline - time.monotonic())
                rcs[i] = procs[i].wait(timeout=rem)
                if rcs[i] != 33:
                    raise RuntimeError(f"Gate 50 Node {i} exited with rc={rcs[i]} (expected 33)")
        except Exception as exc:
            for p in procs:
                if p.poll() is None:
                    p.kill()
            for t in thrs:
                t.join(timeout=1.0)
            dump = "\n".join(f"=== Node {i} (rc={procs[i].poll()}) ===\n" + "".join(logs[i]) for i in range(3))
            raise RuntimeError(f"{exc}\n{dump}") from exc
        for t in thrs:
            t.join(timeout=2.0)
        elapsed = time.monotonic() - t0
    finally:
        for p in procs:
            if p.poll() is None:
                p.kill()
        sw.stop()

    full_logs = ["".join(l) for l in logs]
    for i in range(3):
        if "GATE50_NODE_CLEAN_EXIT" not in full_logs[i]:
            raise RuntimeError(f"Gate 50 Node {i} missing GATE50_NODE_CLEAN_EXIT:\n{full_logs[i]}")
        if "pinned /run/secrets/operator_root.pub" not in full_logs[i]:
            raise RuntimeError(f"Gate 50 Node {i} missing /run/secrets/operator_root.pub pinning log:\n{full_logs[i]}")

    for marker in (
        "GATE50_STEP1_TAMPER_REJECT_PASS",
        "GATE50_STEP2_CANARY_V2_PASS",
        "GATE50_STEP3_FFDC_ROLLBACK_PASS",
        "GATE50_PROBE_PASS",
    ):
        if marker not in full_logs[0]:
            raise RuntimeError(f"Gate 50 Node 0 missing marker {marker}:\n{full_logs[0]}")

    m_p50 = re.search(
        r"GATE50_PROBE_PASS req_ok=(\d+) req_err=(\d+) svc_pid=(\d+) pid_changes=(\d+) "
        r"canary_kexec_us=(\d+) rollback_us=(\d+) ffdc_delta=(\d+)",
        full_logs[0],
    )
    if not m_p50:
        raise RuntimeError(f"Gate 50 missing GATE50_PROBE_PASS metrics:\n{full_logs[0]}")
    req_ok, req_err, svc_pid, pid_changes, canary_kexec_us, rollback_us, ffdc_delta = (int(x) for x in m_p50.groups())
    if req_ok < 10 or req_err != 0 or pid_changes != 0:
        raise RuntimeError(f"Gate 50 live load failed: req_ok={req_ok} req_err={req_err} pid_changes={pid_changes}")
    if rollback_us >= 10000 or canary_kexec_us >= 10000:
        raise RuntimeError(f"Gate 50 kexec latency exceeded 10ms budget: canary={canary_kexec_us}us rollback={rollback_us}us")
    if ffdc_delta < 1:
        raise RuntimeError(f"Gate 50 expected ffdc_delta >= 1, got {ffdc_delta}")

    # Verify Canary Node 1 executed 3 kexecs (v1->v2, v2->bad, bad->v2) while Nodes 0 & 2 executed 1 (v1->v2 only)
    for i, expected_kexecs in [(0, 1), (1, 3), (2, 1)]:
        mapped_matches = re.findall(
            r"^\[core 0\] live hot-swap -> kernel v2 \(0xffffffff82000000, mapped (\d+) pages, 0 dropped tasks\)$",
            full_logs[i],
            re.MULTILINE,
        )
        if len(mapped_matches) != expected_kexecs:
            raise RuntimeError(
                f"Gate 50 Node {i} expected {expected_kexecs} kexec_core transitions, got {len(mapped_matches)}:\n{full_logs[i]}"
            )
        # An old image's frames are given back: what stays is one image, as large as the first
        # here, and the pages the first swap made for good, which its count includes.
        total_mapped = int(mapped_matches[0])
        m_lp = re.search(r"live_pages=(\d+)", full_logs[i])
        if not m_lp:
            raise RuntimeError(f"Gate 50 Node {i} missing live_pages:\n{full_logs[i]}")
        lp = int(m_lp.group(1))
        if lp != 60 + total_mapped:
            raise RuntimeError(
                f"Gate 50 Node {i} leaked frames: live_pages={lp} (expected 60 + {total_mapped} = {60 + total_mapped})\n{full_logs[i]}"
            )

    # Verify Prometheus /metrics exposition & real non-zero counters
    m_met = re.search(r"GATE50_METRICS_BEGIN\n(.*?)GATE50_METRICS_END", full_logs[0], re.DOTALL)
    if not m_met:
        raise RuntimeError(f"Gate 50 missing GATE50_METRICS block:\n{full_logs[0]}")
    metrics_txt = m_met.group(1)
    parsed_metrics: dict[str, int] = {}
    for line in metrics_txt.splitlines():
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        parts = s.split()
        if len(parts) == 2:
            parsed_metrics[parts[0]] = int(parts[1])
    for req_metric in (
        "lexkernel_cpu_busy_ticks",
        "lexkernel_idle_wakeups_total",
        "lexkernel_ffdc_faults_total",
        "lexplex_raft_term",
        "lexplex_raft_commit_index",
        "lexplex_cas_hits_total",
        "lexplex_cas_chunks_stored",
        "lexplex_kexec_rollouts_total",
        "lexplex_kexec_rollbacks_total",
        "lexplex_wlm_gossip_peers",
    ):
        if f"# HELP {req_metric}" not in metrics_txt or f"# TYPE {req_metric}" not in metrics_txt:
            raise RuntimeError(f"Gate 50 /metrics missing HELP/TYPE for {req_metric}:\n{metrics_txt}")
        if parsed_metrics.get(req_metric, 0) <= 0:
            raise RuntimeError(f"Gate 50 /metrics expected {req_metric} > 0, got {parsed_metrics.get(req_metric)}:\n{metrics_txt}")

    # Verify all 3 RFC 5424 Syslog messages reached the collector
    syslog_got = 0
    for msgid in ("SECURITY_SIG_REJECT", "KEXEC_UPGRADE_OK", "KEXEC_CANARY_ROLLBACK"):
        hits = check_syslog(sw, full_logs[0], msgid, "Gate 50")
        syslog_got += len(hits)
        if not any(re.match(r"^<\d+>1 \S+ lexplex-node\d+ lexplex \d+ " + msgid + r" \[lex@42424 ", msg) for msg in hits):
            raise RuntimeError(f"Gate 50 syslog {msgid} malformed RFC 5424 header: {hits}")

    # Verify host e2fsck -fn AND zero secret files on /mnt ext4
    for i, img in enumerate(ext4_imgs):
        fsck_res = e2e.run_checked(["e2fsck", "-fn", str(img)])
        verify_zero_secrets_on_ext4(img, i)
        print(f"  [Gate 50 node{i} e2fsck -fn + 0-secrets]", fsck_res.stdout.strip().replace("\n", " | "))

    print(
        f"  PASS Gate 50 (LexPlex S4 Signed Canary kexec_core + FFDC Auto-Rollback + /metrics + RFC5424): "
        f"tamper_reject=403, canary_kexec={canary_kexec_us}us, ffdc_rollback={rollback_us}us (ffdc_delta={ffdc_delta}), "
        f"zero_drop_load={req_ok}/{req_ok} (pid={svc_pid}, pid_changes=0), "
        f"syslog_collected={syslog_got}, "
        f"metrics(term={parsed_metrics['lexplex_raft_term']}, chunks={parsed_metrics['lexplex_cas_chunks_stored']}, "
        f"rollouts={parsed_metrics['lexplex_kexec_rollouts_total']}, rollbacks={parsed_metrics['lexplex_kexec_rollbacks_total']}, "
        f"ffdc={parsed_metrics['lexkernel_ffdc_faults_total']}, peers={parsed_metrics['lexplex_wlm_gossip_peers']}), "
        f"elapsed={elapsed:.2f}s"
    )


def test_gate51_real_oci_lexcas_dedup_and_shared_ram(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 51] Real Multi-File OCI Container Deployment (LexCAS hardlink dedup + chroot + 8-container SHARE_RO RAM)...")
    g51_dir = tmpdir / "gate51_lexplex"
    g51_dir.mkdir(parents=True, exist_ok=True)

    lexplex_bin, probe_bin = compile_lexplex_bins(g51_dir)
    host_libs = e2e.collect_host_ldd_libs([lexplex_bin, probe_bin])

    init_elf = g51_dir / "gate47_init.elf"
    e2e.run_checked([
        "gcc", "-O2", "-Wall", "-Wextra",
        "-I", str(e2e.KERNEL_POC / "userspace"),
        str(e2e.KERNEL_POC / "userspace" / "gate47_init.c"),
        "-o", str(init_elf),
    ])

    # 1. Build TWO real dynamically-linked Linux (glibc) container binaries linking libc.so.6 + libm.so.6
    oci_app_src = r"""
#include <arpa/inet.h>
#include <math.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>

#ifdef WORKER_BUILD
static const char BUILD_TAG[] = "oci-worker-container-v1";
#else
static const char BUILD_TAG[] = "oci-web-container-v1";
#endif

static int read_role(char *out, size_t cap) {
    FILE *f = fopen("/etc/service.conf", "r");
    if (!f) return -1;
    char buf[128];
    size_t n = fread(buf, 1, sizeof(buf) - 1, f);
    fclose(f);
    buf[n] = '\0';
    char *p = strstr(buf, "role=");
    if (!p) return -1;
    p += 5;
    size_t i = 0;
    while (p[i] && p[i] != '\n' && p[i] != '\r' && i + 1 < cap) {
        out[i] = p[i];
        i++;
    }
    out[i] = '\0';
    return 0;
}

int main(int argc, char **argv) {
    int port = (argc > 1) ? atoi(argv[1]) : 18091;
    char role[64] = "unknown";
    if (read_role(role, sizeof(role)) != 0) return 2;
    char cwd[128] = "";
    if (!getcwd(cwd, sizeof(cwd))) strcpy(cwd, "err");

    volatile double base_val = (strcmp(role, "web") == 0) ? 144.0 : 576.0;
    volatile double zero_val = 0.0;
    long libm_res = llround(sqrt(base_val) + cos(zero_val));

    char hello[64] = "";
    int www_exists = 0;
    FILE *hf = fopen("/www/hello.txt", "r");
    if (hf) {
        www_exists = 1;
        size_t hn = fread(hello, 1, sizeof(hello) - 1, hf);
        fclose(hf);
        while (hn > 0 && (hello[hn - 1] == '\n' || hello[hn - 1] == '\r')) hn--;
        hello[hn] = '\0';
    }

    int srv = socket(AF_INET, SOCK_STREAM, 0);
    if (srv < 0) return 3;
    int one = 1;
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    addr.sin_port = htons((uint16_t)port);
    if (bind(srv, (struct sockaddr *)&addr, sizeof(addr)) != 0) return 4;
    if (listen(srv, 16) != 0) return 5;

    char body[512];
    int blen;
    if (www_exists) {
        blen = snprintf(body, sizeof(body),
            "{\"role\":\"%s\",\"tag\":\"%s\",\"pid\":%d,\"libm\":%ld,\"cwd\":\"%s\",\"www_exists\":true,\"hello\":\"%s\"}\n",
            role, BUILD_TAG, (int)getpid(), libm_res, cwd, hello);
    } else {
        blen = snprintf(body, sizeof(body),
            "{\"role\":\"%s\",\"tag\":\"%s\",\"pid\":%d,\"libm\":%ld,\"cwd\":\"%s\",\"www_exists\":false}\n",
            role, BUILD_TAG, (int)getpid(), libm_res, cwd);
    }
    char resp[768];
    int rlen = snprintf(resp, sizeof(resp),
        "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s",
        blen, body);

    while (1) {
        int c = accept(srv, NULL, NULL);
        if (c < 0) continue;
        char rbuf[512];
        (void)read(c, rbuf, sizeof(rbuf));
        size_t off = 0;
        while (off < (size_t)rlen) {
            ssize_t w = write(c, resp + off, (size_t)rlen - off);
            if (w <= 0) break;
            off += (size_t)w;
        }
        close(c);
    }
    return 0;
}
"""
    oci_src_path = g51_dir / "oci_app.c"
    oci_src_path.write_text(oci_app_src)
    web_bin = g51_dir / "oci_web_app"
    worker_bin = g51_dir / "oci_worker_app"
    e2e.run_checked(["gcc", "-O2", "-Wall", "-Wextra", str(oci_src_path), "-lm", "-o", str(web_bin)])
    # Compile worker distinctly so /bin/app differs in bytes/fhash while sharing all .so libs
    e2e.run_checked(["gcc", "-O2", "-DWORKER_BUILD=1", "-Wall", "-Wextra", str(oci_src_path), "-lm", "-o", str(worker_bin)])

    # Collect real host glibc + libm + ld-linux shared libraries
    app_libs = e2e.collect_host_ldd_libs([web_bin])
    if not any("libc.so.6" in k for k in app_libs) or not any("libm.so.6" in k for k in app_libs):
        raise RuntimeError(f"Gate 51 expected libc.so.6 and libm.so.6 in ldd deps, got {sorted(app_libs.keys())}")

    # 2. Assemble TWO real multi-file OCI rootfs trees
    def build_oci_rootfs(root: Path, app_bin: Path, role: str, extra_www: bool) -> None:
        (root / "bin").mkdir(parents=True, exist_ok=True)
        (root / "etc").mkdir(parents=True, exist_ok=True)
        (root / "usr" / "lib").mkdir(parents=True, exist_ok=True)
        (root / "lib64").mkdir(parents=True, exist_ok=True)
        shutil.copy2(app_bin, root / "bin" / "app")
        os.chmod(root / "bin" / "app", 0o755)
        (root / "etc" / "service.conf").write_text(f"role={role}\n")
        os.chmod(root / "etc" / "service.conf", 0o644)
        if extra_www:
            (root / "www").mkdir(parents=True, exist_ok=True)
            (root / "www" / "hello.txt").write_text("hello_from_oci_web\n")
            os.chmod(root / "www" / "hello.txt", 0o644)
        for arcname, real_path in sorted(app_libs.items()):
            bname = Path(arcname).name
            dst = root / "usr" / "lib" / bname
            shutil.copy2(real_path, dst)
            os.chmod(dst, 0o755)
            if bname == "ld-linux-x86-64.so.2":
                os.symlink("../usr/lib/ld-linux-x86-64.so.2", root / "lib64" / "ld-linux-x86-64.so.2")

    web_rootfs = g51_dir / "oci_web_rootfs"
    worker_rootfs = g51_dir / "oci_worker_rootfs"
    build_oci_rootfs(web_rootfs, web_bin, "web", extra_www=True)
    build_oci_rootfs(worker_rootfs, worker_bin, "worker", extra_www=False)

    # 3. Pack BOTH OCI rootfs dirs into Node 0's LexCAS store & verify >= 85% host-side dedup
    node0_fs = g51_dir / "node0_fs"
    cas_dir = node0_fs / "var" / "lexcas"
    lexpack = e2e.KERNEL_POC / "tools" / "lexpack.py"
    web_pack = json.loads(e2e.run_checked(["python3", str(lexpack), "pack", str(web_rootfs), str(cas_dir), "--entry", "/bin/app"]).stdout.strip())
    worker_pack = json.loads(e2e.run_checked(["python3", str(lexpack), "pack", str(worker_rootfs), str(cas_dir), "--entry", "/bin/app"]).stdout.strip())
    web_hash = web_pack["manifest_hash"]
    worker_hash = worker_pack["manifest_hash"]
    host_dedup_pct = (worker_pack["dedup_saved_bytes"] * 100.0) / max(1, worker_pack["total_bytes"])
    if host_dedup_pct < 85.0 or worker_pack["symlinks"] < 1:
        raise RuntimeError(f"Gate 51 expected >=85% host lexpack dedup and >=1 symlink, got {worker_pack}")
    print(
        f"  [Gate 51 lexpack] oci-web={web_hash[:16]}... ({web_pack['files']} files, {web_pack['total_bytes']}B, "
        f"{web_pack['total_chunks']} chunks) | oci-worker={worker_hash[:16]}... "
        f"(dedup={worker_pack['dedup_saved_bytes']}/{worker_pack['total_bytes']}B = {host_dedup_pct:.1f}%)"
    )

    # 4. Provision 3-node config & boot 3-VM 2-core KVM cluster with 64 MiB ext4 disks
    conf_dir = g51_dir / "confs"
    e2e.run_checked([str(lexplex_bin), "--keygen", str(conf_dir)])
    clear_allowed(conf_dir)
    ips = ["10.42.0.11", "10.42.0.12", "10.42.0.13"]
    sw = L2VirtualSwitch()
    ext4_imgs: list[Path] = []
    procs: list[subprocess.Popen[bytes]] = []
    logs: list[list[str]] = [[], [], []]

    try:
        for i in range(3):
            ndir = g51_dir / f"node{i}"
            boot_dir = ndir / "iso_root" / "boot"
            boot_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
            shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")
            shutil.copy2(init_elf, boot_dir / "gate47_init.elf")

            initrd_path = boot_dir / "initrd.tar"
            with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
                e2e.add_tar_bytes(tf, "bin/lexplex", lexplex_bin.read_bytes(), 0o755)
                if i == 0:
                    e2e.add_tar_bytes(tf, "bin/lexplex_probe", probe_bin.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "run/secrets/operator_root.seed", (conf_dir / "operator_root.seed").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/lexplex.conf", (conf_dir / f"node{i}.conf").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/operator_root.pub", (conf_dir / "operator_root.pub").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/node_seed.key", (conf_dir / f"node{i}_seed.key").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/gate51", b"1\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
                if i == 0:
                    e2e.add_tar_bytes(tf, "etc/gate51_manifests.txt", f"web={web_hash}\nworker={worker_hash}\n".encode(), 0o644)
                for arcname, real_path in sorted(host_libs.items()):
                    if arcname.endswith("ld-linux-x86-64.so.2"):
                        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
                    else:
                        e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

            (boot_dir / "limine.conf").write_text(
                "timeout: 0\n\n"
                "/LexellKernel\n"
                "    protocol: limine\n"
                "    kernel_path: boot():/boot/kernel.elf\n"
                "    module_path: boot():/boot/lexfsd.elf\n"
                "    module_cmdline: lexfsd\n"
                "    module_path: boot():/boot/gate47_init.elf\n"
                "    module_cmdline: gate47_init\n"
                "    module_path: boot():/boot/initrd.tar\n"
                "    module_cmdline: initrd\n"
            )
            iso_path = ndir / f"node{i}.iso"
            e2e.build_limine_iso(ndir / "iso_root", iso_path)

            ext4_img = ndir / f"ext4_node{i}.img"
            ext4_img.write_bytes(b"\0" * (64 * 1024 * 1024))
            mke2fs_cmd = ["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", f"lexplex{i}"]
            if i == 0:
                mke2fs_cmd.extend(["-d", str(node0_fs)])
            mke2fs_cmd.append(str(ext4_img))
            e2e.run_checked(mke2fs_cmd)
            ext4_imgs.append(ext4_img)

            cfg2_iso = build_config2_iso(ndir, i, ips[i])
            cmd = [
                e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "384M",
                "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
                "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                "-drive", f"file={ext4_img},if=none,id=vda,format=raw",
                "-device", "virtio-blk-pci,drive=vda,num-queues=2,vectors=3,disable-legacy=on",
                "-drive", f"file={cfg2_iso},if=none,id=vdb,format=raw,readonly=on",
                "-device", "virtio-blk-pci,drive=vdb,disable-legacy=on",
                "-netdev", f"socket,id=n0,connect=127.0.0.1:{sw.port}",
                "-device", f"virtio-net-pci,netdev=n0,mac={NODE_MACS[i]},disable-legacy=on",
                "-cdrom", str(iso_path),
            ]
            procs.append(subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT))

        t0 = time.monotonic()

        def reader_thr(idx: int, proc: subprocess.Popen[bytes]) -> None:
            assert proc.stdout is not None
            while True:
                line_b = proc.stdout.readline()
                if not line_b:
                    break
                logs[idx].append(line_b.decode("utf-8", errors="replace").replace("\r", ""))

        thrs = [threading.Thread(target=reader_thr, args=(i, procs[i]), daemon=True) for i in range(3)]
        for t in thrs:
            t.start()

        rcs: list[int] = [-1, -1, -1]
        try:
            deadline = time.monotonic() + 60.0
            for i in range(3):
                rem = max(1.0, deadline - time.monotonic())
                rcs[i] = procs[i].wait(timeout=rem)
                if rcs[i] != 33:
                    raise RuntimeError(f"Gate 51 Node {i} exited with rc={rcs[i]} (expected 33)")
        except Exception as exc:
            for p in procs:
                if p.poll() is None:
                    p.kill()
            for t in thrs:
                t.join(timeout=1.0)
            dump = "\n".join(f"=== Node {i} (rc={procs[i].poll()}) ===\n" + "".join(logs[i]) for i in range(3))
            raise RuntimeError(f"{exc}\n{dump}") from exc
        for t in thrs:
            t.join(timeout=2.0)
        elapsed = time.monotonic() - t0
    finally:
        for p in procs:
            if p.poll() is None:
                p.kill()
        sw.stop()

    full_logs = ["".join(l) for l in logs]
    for i in range(3):
        if "GATE51_NODE_CLEAN_EXIT" not in full_logs[i]:
            raise RuntimeError(f"Gate 51 Node {i} missing GATE51_NODE_CLEAN_EXIT:\n{full_logs[i]}")
        m_lp = re.search(r"live_pages=(\d+)", full_logs[i])
        if not m_lp:
            raise RuntimeError(f"Gate 51 Node {i} missing live_pages:\n{full_logs[i]}")
        lp = int(m_lp.group(1))
        if lp != 60:
            raise RuntimeError(f"Gate 51 Node {i} leaked frames: live_pages={lp} (expected 60)\n{full_logs[i]}")

    m1 = re.search(
        r"GATE51_STEP1_COLD_WEB_PASS deploy_ms=(\d+) files_total=(\d+) chunks_total=(\d+) chunks_fetched=(\d+) bytes_fetched=(\d+) pid=(\d+)",
        full_logs[0],
    )
    m2 = re.search(
        r"GATE51_STEP2_DEDUP_WORKER_PASS deploy_ms=(\d+) files_total=(\d+) files_deduped=(\d+) chunks_reused=(\d+) chunks_fetched=(\d+) bytes_reused=(\d+) bytes_fetched=(\d+) dedup_pct=(\d+)",
        full_logs[0],
    )
    m3 = re.search(
        r"GATE51_STEP3_SHARED_RAM_PASS base_live=(\d+) one_live=(\d+) eight_live=(\d+) delta_7=(\d+) per_extra_pages=(\d+) per_extra_kb=(\d+) pinned_ro_pages=(\d+) cache_hits=(\d+) cache_misses=(\d+)",
        full_logs[0],
    )
    m4 = re.search(
        r"GATE51_STEP4_TEARDOWN_PASS base_live=(\d+) after_stop_live=(\d+)",
        full_logs[0],
    )
    if not (m1 and m2 and m3 and m4):
        raise RuntimeError(f"Gate 51 Node 0 missing step markers:\n{full_logs[0]}")

    cold_ms, w_files, w_chunks, w_fetched, w_bytes, w_pid = (int(x) for x in m1.groups())
    warm_ms, k_files, k_dedup_files, k_reused, k_fetched, k_breused, k_bfetched, dedup_pct = (int(x) for x in m2.groups())
    base_live, one_live, eight_live, delta_7, per_extra_pages, per_extra_kb, pinned_ro, chits, cmisses = (int(x) for x in m3.groups())
    td_base, td_after = (int(x) for x in m4.groups())

    if k_reused < 30 or dedup_pct < 85 or k_dedup_files < 3:
        raise RuntimeError(f"Gate 51 dedup too low: {m2.group(0)}")
    if pinned_ro <= 200:
        raise RuntimeError(f"Gate 51 expected fs_pinned_ro_pages > 200, got {pinned_ro}")
    if per_extra_pages >= 250:
        raise RuntimeError(f"Gate 51 SHARE_RO RAM sharing failed: {per_extra_pages} pages ({per_extra_kb} KiB) per extra container")
    if td_after > td_base + 4:
        raise RuntimeError(f"Gate 51 container teardown leaked frames: base={td_base} after_stop={td_after}\n{full_logs[0]}")

    for i, img in enumerate(ext4_imgs):
        fsck_res = e2e.run_checked(["e2fsck", "-fn", str(img)])
        print(f"  [Gate 51 node{i} e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))

    print(
        f"  PASS Gate 51 (Multi-File OCI Containers + LexCAS Hardlink Dedup + chroot + 8-Container SHARE_RO): "
        f"oci-web cold={cold_ms}ms ({w_files} files, {w_fetched}/{w_chunks} chunks, {w_bytes}B), "
        f"oci-worker warm={warm_ms}ms (dedup={dedup_pct}%, {k_dedup_files}/{k_files} files hardlinked, "
        f"reused={k_reused} chunks/{k_breused}B, fetched={k_fetched} chunks/{k_bfetched}B), "
        f"8-containers SHARE_RO(1={one_live}p -> 8={eight_live}p, +{per_extra_pages}p = {per_extra_kb} KiB/container, "
        f"pinned_ro={pinned_ro}p, cache_hits={chits}), teardown={td_base}->{td_after}p, elapsed={elapsed:.2f}s"
    )


def run_gate_52(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 52] Auto-VIP Allocation (100.64.0.10+) + Embedded UDP-53 DNS + glibc getaddrinfo -> LexWire...")
    g52_dir = tmpdir / "gate52_lexplex"
    g52_dir.mkdir(parents=True, exist_ok=True)

    lexplex_bin, probe_bin = compile_lexplex_bins(g52_dir)
    host_libs = e2e.collect_host_ldd_libs([lexplex_bin, probe_bin])

    init_elf = g52_dir / "gate47_init.elf"
    e2e.run_checked([
        "gcc", "-O2", "-Wall", "-Wextra",
        "-I", str(e2e.KERNEL_POC / "userspace"),
        str(e2e.KERNEL_POC / "userspace" / "gate47_init.c"),
        "-o", str(init_elf),
    ])

    payments_src = r"""
#include <arpa/inet.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

int main(int argc, char **argv) {
    int port = (argc > 1) ? atoi(argv[1]) : 8080;
    int srv = socket(AF_INET, SOCK_STREAM, 0);
    if (srv < 0) return 2;
    int one = 1;
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    addr.sin_port = htons((uint16_t)port);
    if (bind(srv, (struct sockaddr *)&addr, sizeof(addr)) != 0) return 3;
    if (listen(srv, 16) != 0) return 4;

    static const char reply[] = "PAYMENT_OK service=payments\n";
    while (1) {
        int c = accept(srv, NULL, NULL);
        if (c < 0) continue;
        size_t off = 0;
        size_t len = sizeof(reply) - 1;
        while (off < len) {
            ssize_t w = write(c, reply + off, len - off);
            if (w <= 0) break;
            off += (size_t)w;
        }
        close(c);
    }
    return 0;
}
"""
    client_src = r"""
#include <arpa/inet.h>
#include <errno.h>
#include <netdb.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

static int check_nss_dns_only(void) {
    FILE *f = fopen("/etc/nsswitch.conf", "r");
    if (!f) return 0;
    char buf[256];
    size_t n = fread(buf, 1, sizeof(buf) - 1, f);
    fclose(f);
    buf[n] = '\0';
    return (strstr(buf, "dns") != NULL && strstr(buf, "files") == NULL) ? 1 : 0;
}

static int resolve_v4(const char *host, const char *port, char *out, size_t cap, struct addrinfo **out_ai) {
    struct addrinfo hints;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    struct addrinfo *res = NULL;
    int rc = getaddrinfo(host, port, &hints, &res);
    if (rc != 0 || !res) {
        if (res) freeaddrinfo(res);
        return rc ? rc : EAI_FAIL;
    }
    struct addrinfo *it = res;
    while (it && it->ai_family != AF_INET) it = it->ai_next;
    if (!it) {
        freeaddrinfo(res);
        return EAI_NONAME;
    }
    struct sockaddr_in *sin = (struct sockaddr_in *)it->ai_addr;
    if (!inet_ntop(AF_INET, &sin->sin_addr, out, (socklen_t)cap)) {
        freeaddrinfo(res);
        return EAI_FAIL;
    }
    if (out_ai) *out_ai = res;
    else freeaddrinfo(res);
    return 0;
}

int main(int argc, char **argv) {
    int http_port = (argc > 1) ? atoi(argv[1]) : 18095;
    int nss_dns_only = check_nss_dns_only();

    char resolved[64] = "";
    char ip_svc[64] = "";
    char ip_short[64] = "";
    char ip_nxd[64] = "";
    struct addrinfo *pay_res = NULL;

    struct timespec ts0, ts1;
    clock_gettime(CLOCK_MONOTONIC, &ts0);
    int rc1 = resolve_v4("payments.lex", "8080", resolved, sizeof(resolved), &pay_res);
    clock_gettime(CLOCK_MONOTONIC, &ts1);
    long dns_us = (ts1.tv_sec - ts0.tv_sec) * 1000000L + (ts1.tv_nsec - ts0.tv_nsec) / 1000L;
    if (rc1 != 0 || !pay_res) {
        fprintf(stderr, "getaddrinfo(payments.lex) failed rc=%d\n", rc1);
        return 10;
    }

    int rc2 = resolve_v4("payments.svc.lex", "8080", ip_svc, sizeof(ip_svc), NULL);
    int svc_lex_ok = (rc2 == 0 && strcmp(ip_svc, resolved) == 0) ? 1 : 0;

    int rc3 = resolve_v4("payments", "8080", ip_short, sizeof(ip_short), NULL);
    int short_ok = (rc3 == 0 && strcmp(ip_short, resolved) == 0) ? 1 : 0;

    int rc4 = resolve_v4("doesnotexist.lex", "8080", ip_nxd, sizeof(ip_nxd), NULL);
    int nxdomain_ok = (rc4 == EAI_NONAME) ? 1 : 0;

    char reply[128] = "";
    int connected = 0;
    for (int attempt = 0; attempt < 20; attempt++) {
        int s = socket(pay_res->ai_family, pay_res->ai_socktype, pay_res->ai_protocol);
        if (s < 0) break;
        if (connect(s, pay_res->ai_addr, pay_res->ai_addrlen) == 0) {
            size_t tot = 0;
            while (tot + 1 < sizeof(reply)) {
                ssize_t r = read(s, reply + tot, sizeof(reply) - 1 - tot);
                if (r <= 0) break;
                tot += (size_t)r;
            }
            reply[tot] = '\0';
            while (tot > 0 && (reply[tot - 1] == '\n' || reply[tot - 1] == '\r')) {
                reply[--tot] = '\0';
            }
            close(s);
            connected = 1;
            break;
        }
        close(s);
        usleep(10000);
    }
    freeaddrinfo(pay_res);
    if (!connected) {
        fprintf(stderr, "connect(payments.lex -> %s:8080) failed errno=%d\n", resolved, errno);
        return 11;
    }

    char result_line[512];
    int rlen_body = snprintf(
        result_line, sizeof(result_line),
        "GATE52_OK resolved=%s dns_us=%ld svc_lex_ok=%d short_ok=%d nxdomain_ok=%d nss_dns_only=%d reply=%s\n",
        resolved, dns_us, svc_lex_ok, short_ok, nxdomain_ok, nss_dns_only, reply
    );
    printf("%s", result_line);
    fflush(stdout);

    int srv = socket(AF_INET, SOCK_STREAM, 0);
    if (srv < 0) return 12;
    int one = 1;
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    addr.sin_port = htons((uint16_t)http_port);
    if (bind(srv, (struct sockaddr *)&addr, sizeof(addr)) != 0) return 13;
    if (listen(srv, 8) != 0) return 14;

    char http_resp[768];
    int hlen = snprintf(
        http_resp, sizeof(http_resp),
        "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s",
        rlen_body, result_line
    );
    while (1) {
        int c = accept(srv, NULL, NULL);
        if (c < 0) continue;
        char reqbuf[256];
        (void)read(c, reqbuf, sizeof(reqbuf));
        size_t off = 0;
        while (off < (size_t)hlen) {
            ssize_t w = write(c, http_resp + off, (size_t)hlen - off);
            if (w <= 0) break;
            off += (size_t)w;
        }
        close(c);
    }
    return 0;
}
"""
    (g52_dir / "payments.c").write_text(payments_src)
    (g52_dir / "web_dns_client.c").write_text(client_src)
    pay_bin = g52_dir / "payments_app"
    cli_bin = g52_dir / "web_dns_client_app"
    e2e.run_checked(["gcc", "-O2", "-Wall", "-Wextra", str(g52_dir / "payments.c"), "-o", str(pay_bin)])
    e2e.run_checked(["gcc", "-O2", "-Wall", "-Wextra", str(g52_dir / "web_dns_client.c"), "-o", str(cli_bin)])

    app_libs = e2e.collect_host_ldd_libs([pay_bin, cli_bin])
    if not any("libc.so.6" in k for k in app_libs):
        raise RuntimeError(f"Gate 52 expected libc.so.6 in ldd deps, got {sorted(app_libs.keys())}")

    def build_svc_rootfs(root: Path, app_bin: Path, dns_only_nss: bool) -> None:
        (root / "bin").mkdir(parents=True, exist_ok=True)
        (root / "etc").mkdir(parents=True, exist_ok=True)
        (root / "usr" / "lib").mkdir(parents=True, exist_ok=True)
        (root / "lib64").mkdir(parents=True, exist_ok=True)
        shutil.copy2(app_bin, root / "bin" / "app")
        os.chmod(root / "bin" / "app", 0o755)
        if dns_only_nss:
            (root / "etc" / "nsswitch.conf").write_text("hosts: dns\n")
            os.chmod(root / "etc" / "nsswitch.conf", 0o644)
        for arcname, real_path in sorted(app_libs.items()):
            bname = Path(arcname).name
            dst = root / "usr" / "lib" / bname
            shutil.copy2(real_path, dst)
            os.chmod(dst, 0o755)
            if bname == "ld-linux-x86-64.so.2":
                os.symlink("../usr/lib/ld-linux-x86-64.so.2", root / "lib64" / "ld-linux-x86-64.so.2")

    pay_rootfs = g52_dir / "payments_rootfs"
    cli_rootfs = g52_dir / "client_rootfs"
    build_svc_rootfs(pay_rootfs, pay_bin, dns_only_nss=False)
    build_svc_rootfs(cli_rootfs, cli_bin, dns_only_nss=True)

    node0_fs = g52_dir / "node0_fs"
    cas_dir = node0_fs / "var" / "lexcas"
    lexpack = e2e.KERNEL_POC / "tools" / "lexpack.py"
    pay_pack = json.loads(e2e.run_checked(["python3", str(lexpack), "pack", str(pay_rootfs), str(cas_dir), "--entry", "/bin/app"]).stdout.strip())
    cli_pack = json.loads(e2e.run_checked(["python3", str(lexpack), "pack", str(cli_rootfs), str(cas_dir), "--entry", "/bin/app"]).stdout.strip())
    pay_hash = pay_pack["manifest_hash"]
    cli_hash = cli_pack["manifest_hash"]

    conf_dir = g52_dir / "confs"
    e2e.run_checked([str(lexplex_bin), "--keygen", str(conf_dir)])
    clear_allowed(conf_dir)
    ips = ["10.42.0.11", "10.42.0.12", "10.42.0.13"]
    sw = L2VirtualSwitch()
    ext4_imgs: list[Path] = []
    procs: list[subprocess.Popen[bytes]] = []
    logs: list[list[str]] = [[], [], []]

    try:
        for i in range(3):
            ndir = g52_dir / f"node{i}"
            boot_dir = ndir / "iso_root" / "boot"
            boot_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
            shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")
            shutil.copy2(init_elf, boot_dir / "gate47_init.elf")

            initrd_path = boot_dir / "initrd.tar"
            with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
                e2e.add_tar_bytes(tf, "bin/lexplex", lexplex_bin.read_bytes(), 0o755)
                if i == 0:
                    e2e.add_tar_bytes(tf, "bin/lexplex_probe", probe_bin.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "run/secrets/operator_root.seed", (conf_dir / "operator_root.seed").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/lexplex.conf", (conf_dir / f"node{i}.conf").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/operator_root.pub", (conf_dir / "operator_root.pub").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/node_seed.key", (conf_dir / f"node{i}_seed.key").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/gate52", b"1\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
                if i == 0:
                    e2e.add_tar_bytes(tf, "etc/gate52_manifests.txt", f"payments={pay_hash}\nclient={cli_hash}\n".encode(), 0o644)
                for arcname, real_path in sorted(host_libs.items()):
                    if arcname.endswith("ld-linux-x86-64.so.2"):
                        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
                    else:
                        e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

            (boot_dir / "limine.conf").write_text(
                "timeout: 0\n\n"
                "/LexellKernel\n"
                "    protocol: limine\n"
                "    kernel_path: boot():/boot/kernel.elf\n"
                "    module_path: boot():/boot/lexfsd.elf\n"
                "    module_cmdline: lexfsd\n"
                "    module_path: boot():/boot/gate47_init.elf\n"
                "    module_cmdline: gate47_init\n"
                "    module_path: boot():/boot/initrd.tar\n"
                "    module_cmdline: initrd\n"
            )
            iso_path = ndir / f"node{i}.iso"
            e2e.build_limine_iso(ndir / "iso_root", iso_path)

            ext4_img = ndir / f"ext4_node{i}.img"
            ext4_img.write_bytes(b"\0" * (64 * 1024 * 1024))
            mke2fs_cmd = ["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", f"lexplex{i}"]
            if i == 0:
                mke2fs_cmd.extend(["-d", str(node0_fs)])
            mke2fs_cmd.append(str(ext4_img))
            e2e.run_checked(mke2fs_cmd)
            ext4_imgs.append(ext4_img)

            cfg2_iso = build_config2_iso(ndir, i, ips[i])
            cmd = [
                e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "384M",
                "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
                "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                "-drive", f"file={ext4_img},if=none,id=vda,format=raw",
                "-device", "virtio-blk-pci,drive=vda,num-queues=2,vectors=3,disable-legacy=on",
                "-drive", f"file={cfg2_iso},if=none,id=vdb,format=raw,readonly=on",
                "-device", "virtio-blk-pci,drive=vdb,disable-legacy=on",
                "-netdev", f"socket,id=n0,connect=127.0.0.1:{sw.port}",
                "-device", f"virtio-net-pci,netdev=n0,mac={NODE_MACS[i]},disable-legacy=on",
                "-cdrom", str(iso_path),
            ]
            procs.append(subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT))

        t0 = time.monotonic()

        def reader_thr(idx: int, proc: subprocess.Popen[bytes]) -> None:
            assert proc.stdout is not None
            while True:
                line_b = proc.stdout.readline()
                if not line_b:
                    break
                logs[idx].append(line_b.decode("utf-8", errors="replace").replace("\r", ""))

        thrs = [threading.Thread(target=reader_thr, args=(i, procs[i]), daemon=True) for i in range(3)]
        for t in thrs:
            t.start()

        rcs: list[int] = [-1, -1, -1]
        try:
            deadline = time.monotonic() + 60.0
            for i in range(3):
                rem = max(1.0, deadline - time.monotonic())
                rcs[i] = procs[i].wait(timeout=rem)
                if rcs[i] != 33:
                    raise RuntimeError(f"Gate 52 Node {i} exited with rc={rcs[i]} (expected 33)")
        except Exception as exc:
            for p in procs:
                if p.poll() is None:
                    p.kill()
            for t in thrs:
                t.join(timeout=1.0)
            dump = "\n".join(f"=== Node {i} (rc={procs[i].poll()}) ===\n" + "".join(logs[i]) for i in range(3))
            raise RuntimeError(f"{exc}\n{dump}") from exc
        for t in thrs:
            t.join(timeout=2.0)
        elapsed = time.monotonic() - t0
    finally:
        for p in procs:
            if p.poll() is None:
                p.kill()
        sw.stop()

    full_logs = ["".join(l) for l in logs]
    for i in range(3):
        if "GATE52_NODE_CLEAN_EXIT" not in full_logs[i]:
            raise RuntimeError(f"Gate 52 Node {i} missing GATE52_NODE_CLEAN_EXIT:\n{full_logs[i]}")
        if f"[lexplex node {i}] embedded DNS listening on udp :53" not in full_logs[i]:
            raise RuntimeError(f"Gate 52 Node {i} missing embedded DNS startup log:\n{full_logs[i]}")
        m_lp = re.search(r"live_pages=(\d+)", full_logs[i])
        if not m_lp:
            raise RuntimeError(f"Gate 52 Node {i} missing live_pages:\n{full_logs[i]}")
        lp = int(m_lp.group(1))
        if lp != 60:
            raise RuntimeError(f"Gate 52 Node {i} leaked frames: live_pages={lp} (expected 60)\n{full_logs[i]}")

    m1 = re.search(r"GATE52_STEP1_AUTOVIP_PASS vip=(\S+) stable_redeploy=1", full_logs[0])
    m2 = re.search(
        r"GATE52_STEP2_DNS_LEXWIRE_PASS GATE52_OK resolved=(\S+) dns_us=(\d+) svc_lex_ok=1 short_ok=1 nxdomain_ok=1 nss_dns_only=1 reply=(PAYMENT_OK service=payments)",
        full_logs[0],
    )
    m3 = re.search(r"GATE52_STEP3_METRICS_PASS dns_queries=(\d+) dns_hits=(\d+) dns_nxdomain=(\d+)", full_logs[0])
    if not (m1 and m2 and m3):
        raise RuntimeError(f"Gate 52 Node 0 missing step markers:\n{full_logs[0]}")

    vip_ip = m1.group(1)
    resolved_ip, dns_us_s, reply_s = m2.groups()
    dns_us = int(dns_us_s)
    dns_q, dns_h, dns_nx = (int(x) for x in m3.groups())

    if vip_ip != "100.64.0.10" or resolved_ip != vip_ip:
        raise RuntimeError(f"Gate 52 VIP mismatch: allocated={vip_ip} resolved={resolved_ip}")
    if dns_q < 4 or dns_h < 3 or dns_nx < 1:
        raise RuntimeError(f"Gate 52 DNS metrics too low: q={dns_q} h={dns_h} nx={dns_nx}")

    for i, img in enumerate(ext4_imgs):
        fsck_res = e2e.run_checked(["e2fsck", "-fn", str(img)])
        print(f"  [Gate 52 node{i} e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))

    print(
        f"  PASS Gate 52 (Auto-VIP + Embedded UDP-53 DNS + glibc getaddrinfo -> LexWire): "
        f"auto_vip={vip_ip}, resolved={resolved_ip}, dns_us={dns_us}us ({dns_us/1000.0:.2f}ms), "
        f"queries={dns_q} hits={dns_h} nxdomain={dns_nx}, reply='{reply_s}', "
        f"live_pages=60 (0 leaked), elapsed={elapsed:.2f}s"
    )


def verify_keygen_16_nodes(tmpdir: Path) -> None:
    print("[Gate 56A] Verifying lexplex keygen --nodes 16 --base-ip 10.42.0.11 (5 Voter + 11 Learner)...")
    kg_dir = tmpdir / "keygen_16"
    lexplex_bin, _ = compile_lexplex_bins(tmpdir / "keygen_build")
    e2e.run_checked([str(lexplex_bin), "keygen", "--nodes", "16", "--base-ip", "10.42.0.11", str(kg_dir)])
    if not (kg_dir / "operator_root.pub").exists() or not (kg_dir / "operator_root.seed").exists():
        raise RuntimeError("Gate 56A: missing operator_root keys")
    for i in range(16):
        conf_p = kg_dir / f"node{i}.conf"
        seed_p = kg_dir / f"node{i}_seed.key"
        if not conf_p.exists() or not seed_p.exists():
            raise RuntimeError(f"Gate 56A: missing config/seed for node {i}")
        txt = conf_p.read_text()
        expected_role = "voter" if i < 5 else "learner"
        if f"node_role={expected_role}" not in txt or f"ip=10.42.0.{11 + i}" not in txt:
            raise RuntimeError(f"Gate 56A: node{i}.conf mismatch role/ip:\n{txt}")
        if "control=required" not in txt.splitlines():
            raise RuntimeError(f"Gate 56A: node{i}.conf does not require encryption:\n{txt}")
        peer_lines = [ln for ln in txt.splitlines() if ln.startswith("peer=")]
        if len(peer_lines) != 16:
            raise RuntimeError(f"Gate 56A: node{i}.conf expected 16 peer lines, got {len(peer_lines)}")
    print("  PASS Gate 56A (16-node keygen: 5 Voters 10.42.0.11..15 + 11 Learners 10.42.0.16..26)")


def run_gate_56(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 56B] Booting 4-VM live KVM cluster: 3-Voter plex + dynamic Learner join + Voter eviction/auto-promotion...")
    g56_dir = tmpdir / "gate56_lexplex"
    g56_dir.mkdir(parents=True, exist_ok=True)

    lexplex_bin, probe_bin = compile_lexplex_bins(g56_dir)
    host_libs = e2e.collect_host_ldd_libs([lexplex_bin, probe_bin])

    init_elf = g56_dir / "gate47_init.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "gate47_init.c"),
        "-o", str(init_elf),
    ])
    svc_elf = g56_dir / "lexplex_echo_svc.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "lexplex_echo_svc.c"),
        "-o", str(svc_elf),
    ])

    conf_dir = g56_dir / "confs"
    e2e.run_checked([str(lexplex_bin), "keygen", "--nodes", "4", "--base-ip", "10.42.0.11", str(conf_dir)])
    clear_allowed(conf_dir)

    # Nodes 0, 1, 2 boot as pure 3-Voter plex without Node 3 in their lexplex.conf;
    # Node 3 boots as a fresh Learner joiner with peer=0..3.
    n3_pub = ""
    for ln in (conf_dir / "node3.conf").read_text().splitlines():
        if ln.startswith("peer=3,"):
            n3_pub = ln.split(",")[2].strip()
    if len(n3_pub) < 64:
        raise RuntimeError(f"Gate 56B: failed to parse node3 pubHex from node3.conf")

    node_confs: list[bytes] = []
    for i in range(4):
        lines = (conf_dir / f"node{i}.conf").read_text().splitlines()
        if i < 3:
            lines = [ln for ln in lines if not ln.startswith("peer=3,")]
        node_confs.append(("\n".join(lines) + "\n").encode())

    sw = L2VirtualSwitch()
    ips = ["10.42.0.11", "10.42.0.12", "10.42.0.13", "10.42.0.14"]
    ext4_imgs: list[Path] = []
    procs: list[subprocess.Popen[bytes]] = []
    logs: list[list[str]] = [[], [], [], []]

    try:
        for i in range(4):
            ndir = g56_dir / f"node{i}"
            boot_dir = ndir / "iso_root" / "boot"
            boot_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
            shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")
            shutil.copy2(init_elf, boot_dir / "gate47_init.elf")

            initrd_path = boot_dir / "initrd.tar"
            with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
                e2e.add_tar_bytes(tf, "bin/lexplex", lexplex_bin.read_bytes(), 0o755)
                e2e.add_tar_bytes(tf, "etc/lexplex.conf", node_confs[i], 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/operator_root.pub", (conf_dir / "operator_root.pub").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/node_seed.key", (conf_dir / f"node{i}_seed.key").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/gate56", b"1\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
                if i == 0:
                    e2e.add_tar_bytes(tf, "bin/lexplex_probe", probe_bin.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "run/secrets/operator_root.seed", (conf_dir / "operator_root.seed").read_bytes(), 0o600)
                    e2e.add_tar_bytes(tf, "bin/lexplex_echo_svc", svc_elf.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "etc/gate56_joiner.txt", f"ip=10.42.0.14\npub={n3_pub}\n".encode(), 0o644)
                for arcname, real_path in sorted(host_libs.items()):
                    if arcname.endswith("ld-linux-x86-64.so.2"):
                        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
                    else:
                        e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

            (boot_dir / "limine.conf").write_text(
                "timeout: 0\n\n"
                "/LexellKernel\n"
                "    protocol: limine\n"
                "    kernel_path: boot():/boot/kernel.elf\n"
                "    module_path: boot():/boot/lexfsd.elf\n"
                "    module_cmdline: lexfsd\n"
                "    module_path: boot():/boot/gate47_init.elf\n"
                "    module_cmdline: gate47_init\n"
                "    module_path: boot():/boot/initrd.tar\n"
                "    module_cmdline: initrd\n"
            )
            iso_path = ndir / f"node{i}.iso"
            e2e.build_limine_iso(ndir / "iso_root", iso_path)

            ext4_img = ndir / f"ext4_node{i}.img"
            ext4_img.write_bytes(b"\0" * (32 * 1024 * 1024))
            e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", f"lexplex{i}", str(ext4_img)])
            ext4_imgs.append(ext4_img)

            cfg2_iso = build_config2_iso(ndir, i, ips[i])
            cmd = [
                e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "384M",
                "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
                "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                "-drive", f"file={ext4_img},if=none,id=vda,format=raw",
                "-device", "virtio-blk-pci,drive=vda,num-queues=2,vectors=3,disable-legacy=on",
                "-drive", f"file={cfg2_iso},if=none,id=vdb,format=raw,readonly=on",
                "-device", "virtio-blk-pci,drive=vdb,disable-legacy=on",
                "-netdev", f"socket,id=n0,connect=127.0.0.1:{sw.port}",
                "-device", f"virtio-net-pci,netdev=n0,mac={NODE_MACS[i]},disable-legacy=on",
                "-cdrom", str(iso_path),
            ]
            procs.append(subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT))

        t0 = time.monotonic()

        def reader_thr(idx: int, proc: subprocess.Popen[bytes]) -> None:
            assert proc.stdout is not None
            while True:
                line_b = proc.stdout.readline()
                if not line_b:
                    break
                logs[idx].append(line_b.decode("utf-8", errors="replace").replace("\r", ""))

        thrs = [threading.Thread(target=reader_thr, args=(i, procs[i]), daemon=True) for i in range(4)]
        for t in thrs:
            t.start()

        rcs: list[int] = [-1, -1, -1, -1]
        try:
            deadline = time.monotonic() + 45.0
            for i in range(4):
                rem = max(1.0, deadline - time.monotonic())
                rcs[i] = procs[i].wait(timeout=rem)
                if rcs[i] != 33:
                    raise RuntimeError(f"Gate 56 Node {i} exited with rc={rcs[i]} (expected 33)")
        except Exception as exc:
            for p in procs:
                if p.poll() is None:
                    p.kill()
            for t in thrs:
                t.join(timeout=1.0)
            dump = "\n".join(f"=== Node {i} (rc={procs[i].poll()}) ===\n" + "".join(logs[i]) for i in range(4))
            raise RuntimeError(f"{exc}\n{dump}") from exc
        for t in thrs:
            t.join(timeout=2.0)
        elapsed = time.monotonic() - t0
    finally:
        for p in procs:
            if p.poll() is None:
                p.kill()
        sw.stop()

    full_logs = ["".join(l) for l in logs]
    live_list: list[int] = []
    for i in range(4):
        if "GATE56_NODE_CLEAN_EXIT" not in full_logs[i]:
            raise RuntimeError(f"Gate 56 Node {i} missing GATE56_NODE_CLEAN_EXIT:\n{full_logs[i]}")
        m_lp = re.search(r"live_pages=(\d+)", full_logs[i])
        if not m_lp:
            raise RuntimeError(f"Gate 56 Node {i} missing live_pages:\n{full_logs[i]}")
        lp = int(m_lp.group(1))
        live_list.append(lp)
        if lp != 60:
            raise RuntimeError(f"Gate 56 Node {i} leaked frames: live_pages={lp} (expected 60)\n{full_logs[i]}")

    for marker in ("GATE56_STEP1_JOIN_LEARNER_PASS", "GATE56_STEP2_DEPLOY_SYNC_PASS", "GATE56_PROBE_PASS"):
        if marker not in full_logs[0]:
            raise RuntimeError(f"Gate 56 Node 0 missing {marker}:\n{full_logs[0]}")

    m56 = re.search(
        r"GATE56_PROBE_PASS join_ms=(\d+) evict_promote_ms=(\d+) voters=(\d+) learners=(\d+) promoted_id=(\d+) post_evict_tx=(\d+)",
        full_logs[0],
    )
    if not m56:
        raise RuntimeError(f"Gate 56 Node 0 missing GATE56_PROBE_PASS metrics:\n{full_logs[0]}")
    join_ms, evict_ms, voters, learners, promo_id, post_tx = (int(x) for x in m56.groups())
    if voters != 3 or learners != 0 or promo_id != 3 or post_tx != 3:
        raise RuntimeError(f"Gate 56 topology mismatch: {m56.group(0)}")

    for i, img in enumerate(ext4_imgs):
        fsck_res = e2e.run_checked(["e2fsck", "-fn", str(img)])
        print(f"  [Gate 56 node{i} e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))

    print(
        f"  PASS Gate 56 (4-VM Dynamic Learner Join + Voter Eviction/Auto-Promotion): "
        f"join_ms={join_ms}ms, evict_promote_ms={evict_ms}ms, voters={voters}, learners={learners}, "
        f"promoted_id={promo_id}, post_evict_tx={post_tx}, live_pages={live_list}, elapsed={elapsed:.2f}s"
    )


def run_gate_57(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 57] Booting 3-VM live KVM cluster for Ed25519 :9442 Auth, Replay Window, Fuzz & Ring-0 Mgmt Fencing...")
    g57_dir = tmpdir / "gate57_lexplex"
    g57_dir.mkdir(parents=True, exist_ok=True)

    lexplex_bin, probe_bin = compile_lexplex_bins(g57_dir)
    host_libs = e2e.collect_host_ldd_libs([lexplex_bin, probe_bin])

    init_elf = g57_dir / "gate47_init.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "gate47_init.c"),
        "-o", str(init_elf),
    ])

    fence_c = r"""
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

static int check_connect(int sock_type, const char *ip, int port, int *err_out) {
    int fd = socket(AF_INET, sock_type, 0);
    if (fd < 0) { *err_out = errno; return -1; }
    struct sockaddr_in sa;
    memset(&sa, 0, sizeof(sa));
    sa.sin_family = AF_INET;
    sa.sin_port = htons((uint16_t)port);
    sa.sin_addr.s_addr = inet_addr(ip);
    int rc = connect(fd, (struct sockaddr *)&sa, sizeof(sa));
    int e = errno;
    close(fd);
    *err_out = e;
    return (rc == -1 && e == EACCES) ? 0 : -1;
}

static int check_sendto(int sock_type, const char *ip, int port, int *err_out) {
    int fd = socket(AF_INET, sock_type, 0);
    if (fd < 0) { *err_out = errno; return -1; }
    struct sockaddr_in sa;
    memset(&sa, 0, sizeof(sa));
    sa.sin_family = AF_INET;
    sa.sin_port = htons((uint16_t)port);
    sa.sin_addr.s_addr = inet_addr(ip);
    const char buf[4] = {'T','E','S','T'};
    ssize_t rc = sendto(fd, buf, sizeof(buf), 0, (struct sockaddr *)&sa, sizeof(sa));
    int e = errno;
    close(fd);
    *err_out = e;
    return (rc == -1 && e == EACCES) ? 0 : -1;
}

static int check_sendmsg_udp(const char *ip, int port, int *err_out) {
    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    if (fd < 0) { *err_out = errno; return -1; }
    struct sockaddr_in sa;
    memset(&sa, 0, sizeof(sa));
    sa.sin_family = AF_INET;
    sa.sin_port = htons((uint16_t)port);
    sa.sin_addr.s_addr = inet_addr(ip);
    char buf[4] = {'M','S','G','!'};
    struct iovec iov = { .iov_base = buf, .iov_len = sizeof(buf) };
    struct msghdr msg;
    memset(&msg, 0, sizeof(msg));
    msg.msg_name = &sa;
    msg.msg_namelen = sizeof(sa);
    msg.msg_iov = &iov;
    msg.msg_iovlen = 1;
    ssize_t rc = sendmsg(fd, &msg, 0);
    int e = errno;
    close(fd);
    *err_out = e;
    return (rc == -1 && e == EACCES) ? 0 : -1;
}

int main(int argc, char **argv) {
    int listen_port = (argc > 1) ? atoi(argv[1]) : 18097;
    const char *node_ip = (argc > 2) ? argv[2] : "10.42.0.12";

    int e1 = 0, e2 = 0, e3 = 0, e4 = 0, e5 = 0, e6 = 0, e7 = 0, e8 = 0, e9 = 0, e10 = 0;
    int ok = 1;
    if (check_connect(SOCK_STREAM, node_ip, 9440, &e1) != 0) ok = 0;
    if (check_connect(SOCK_STREAM, node_ip, 9442, &e2) != 0) ok = 0;
    if (check_connect(SOCK_STREAM, "127.0.0.1", 9442, &e3) != 0) ok = 0;
    if (check_connect(SOCK_DGRAM, node_ip, 9441, &e4) != 0) ok = 0;
    if (check_sendto(SOCK_DGRAM, node_ip, 9440, &e5) != 0) ok = 0;
    if (check_sendto(SOCK_DGRAM, node_ip, 9441, &e6) != 0) ok = 0;
    if (check_sendto(SOCK_DGRAM, node_ip, 9442, &e7) != 0) ok = 0;
    if (check_sendto(SOCK_STREAM, node_ip, 9442, &e8) != 0) ok = 0;
    if (check_sendmsg_udp(node_ip, 9441, &e9) != 0) ok = 0;
    if (check_connect(SOCK_STREAM, "127.0.0.1", 9440, &e10) != 0) ok = 0;

    char body[512];
    int blen = snprintf(body, sizeof(body),
        "%s tcp9440=%d tcp9442=%d lb9442=%d udp_conn9441=%d udp_send9440=%d udp_send9441=%d udp_send9442=%d tcp_send9442=%d sendmsg9441=%d lb9440=%d\n",
        ok ? "GATE57_FENCE_PASS" : "GATE57_FENCE_FAIL",
        e1, e2, e3, e4, e5, e6, e7, e8, e9, e10);

    int lfd = socket(AF_INET, SOCK_STREAM, 0);
    int yes = 1;
    setsockopt(lfd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
    struct sockaddr_in lsa;
    memset(&lsa, 0, sizeof(lsa));
    lsa.sin_family = AF_INET;
    lsa.sin_port = htons((uint16_t)listen_port);
    lsa.sin_addr.s_addr = INADDR_ANY;
    if (bind(lfd, (struct sockaddr *)&lsa, sizeof(lsa)) != 0 || listen(lfd, 8) != 0) {
        return 2;
    }
    for (;;) {
        int cfd = accept(lfd, NULL, NULL);
        if (cfd < 0) continue;
        char rbuf[512];
        ssize_t _rr = read(cfd, rbuf, sizeof(rbuf));
        (void)_rr;
        char resp[1024];
        int rlen = snprintf(resp, sizeof(resp),
            "HTTP/1.1 200 OK\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s",
            blen, body);
        ssize_t _rw = write(cfd, resp, (size_t)rlen);
        (void)_rw;
        close(cfd);
    }
    return 0;
}
"""
    (g57_dir / "gate57_tenant_fence.c").write_text(fence_c)
    fence_elf = g57_dir / "gate57_tenant_fence.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(g57_dir / "gate57_tenant_fence.c"),
        "-o", str(fence_elf),
    ])

    conf_dir = g57_dir / "confs"
    e2e.run_checked([str(lexplex_bin), "--keygen", str(conf_dir)])
    clear_allowed(conf_dir)
    ips = ["10.42.0.11", "10.42.0.12", "10.42.0.13"]
    sw = L2VirtualSwitch()
    ext4_imgs: list[Path] = []
    procs: list[subprocess.Popen[bytes]] = []
    logs: list[list[str]] = [[], [], []]

    try:
        for i in range(3):
            ndir = g57_dir / f"node{i}"
            boot_dir = ndir / "iso_root" / "boot"
            boot_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
            shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")
            shutil.copy2(init_elf, boot_dir / "gate47_init.elf")

            initrd_path = boot_dir / "initrd.tar"
            with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
                e2e.add_tar_bytes(tf, "bin/lexplex", lexplex_bin.read_bytes(), 0o755)
                if i == 0:
                    e2e.add_tar_bytes(tf, "bin/lexplex_probe", probe_bin.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "bin/gate57_tenant_fence", fence_elf.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "run/secrets/operator_root.seed", (conf_dir / "operator_root.seed").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/lexplex.conf", (conf_dir / f"node{i}.conf").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/operator_root.pub", (conf_dir / "operator_root.pub").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/node_seed.key", (conf_dir / f"node{i}_seed.key").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/gate57", b"1\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
                for arcname, real_path in sorted(host_libs.items()):
                    if arcname.endswith("ld-linux-x86-64.so.2"):
                        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
                    else:
                        e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

            (boot_dir / "limine.conf").write_text(
                "timeout: 0\n\n"
                "/LexellKernel\n"
                "    protocol: limine\n"
                "    kernel_path: boot():/boot/kernel.elf\n"
                "    module_path: boot():/boot/lexfsd.elf\n"
                "    module_cmdline: lexfsd\n"
                "    module_path: boot():/boot/gate47_init.elf\n"
                "    module_cmdline: gate47_init\n"
                "    module_path: boot():/boot/initrd.tar\n"
                "    module_cmdline: initrd\n"
            )
            iso_path = ndir / f"node{i}.iso"
            e2e.build_limine_iso(ndir / "iso_root", iso_path)

            ext4_img = ndir / f"ext4_node{i}.img"
            ext4_img.write_bytes(b"\0" * (32 * 1024 * 1024))
            e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", f"lexplex{i}", str(ext4_img)])
            ext4_imgs.append(ext4_img)

            cfg2_iso = build_config2_iso(ndir, i, ips[i])
            cmd = [
                e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "384M",
                "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
                "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                "-drive", f"file={ext4_img},if=none,id=vda,format=raw",
                "-device", "virtio-blk-pci,drive=vda,num-queues=2,vectors=3,disable-legacy=on",
                "-drive", f"file={cfg2_iso},if=none,id=vdb,format=raw,readonly=on",
                "-device", "virtio-blk-pci,drive=vdb,disable-legacy=on",
                "-netdev", f"socket,id=n0,connect=127.0.0.1:{sw.port}",
                "-device", f"virtio-net-pci,netdev=n0,mac={NODE_MACS[i]},disable-legacy=on",
                "-cdrom", str(iso_path),
            ]
            procs.append(subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT))

        t0 = time.monotonic()

        def reader_thr(idx: int, proc: subprocess.Popen[bytes]) -> None:
            assert proc.stdout is not None
            while True:
                line_b = proc.stdout.readline()
                if not line_b:
                    break
                logs[idx].append(line_b.decode("utf-8", errors="replace").replace("\r", ""))

        thrs = [threading.Thread(target=reader_thr, args=(i, procs[i]), daemon=True) for i in range(3)]
        for t in thrs:
            t.start()

        rcs: list[int] = [-1, -1, -1]
        try:
            deadline = time.monotonic() + 45.0
            for i in range(3):
                rem = max(1.0, deadline - time.monotonic())
                rcs[i] = procs[i].wait(timeout=rem)
                if rcs[i] != 33:
                    raise RuntimeError(f"Gate 57 Node {i} exited with rc={rcs[i]} (expected 33)")
        except Exception as exc:
            for p in procs:
                if p.poll() is None:
                    p.kill()
            for t in thrs:
                t.join(timeout=1.0)
            dump = "\n".join(f"=== Node {i} (rc={procs[i].poll()}) ===\n" + "".join(logs[i]) for i in range(3))
            raise RuntimeError(f"{exc}\n{dump}") from exc
        for t in thrs:
            t.join(timeout=2.0)
        elapsed = time.monotonic() - t0
    finally:
        for p in procs:
            if p.poll() is None:
                p.kill()
        sw.stop()

    full_logs = ["".join(l) for l in logs]
    live_list: list[int] = []
    for i in range(3):
        if "GATE57_NODE_CLEAN_EXIT" not in full_logs[i]:
            raise RuntimeError(f"Gate 57 Node {i} missing GATE57_NODE_CLEAN_EXIT:\n{full_logs[i]}")
        m_lp = re.search(r"live_pages=(\d+)", full_logs[i])
        if not m_lp:
            raise RuntimeError(f"Gate 57 Node {i} missing live_pages:\n{full_logs[i]}")
        lp = int(m_lp.group(1))
        live_list.append(lp)
        if lp != 60:
            raise RuntimeError(f"Gate 57 Node {i} leaked frames: live_pages={lp} (expected 60)\n{full_logs[i]}")

    for marker in (
        "GATE57_STEP_A_UNSIGNED_401_PASS",
        "GATE57_STEP_B_TAMPER_403_PASS",
        "GATE57_STEP_C_REPLAY_403_PASS",
        "GATE57_STEP_D_STALE_TS_403_PASS",
        "GATE57_STEP_E_JSON_FUZZ_400_PASS",
        "GATE57_STEP_F_SIGNED_CTL_200_PASS",
        "GATE57_STEP_G_RING0_FENCE_EACCES_PASS",
        "GATE57_PROBE_PASS",
    ):
        if marker not in full_logs[0]:
            raise RuntimeError(f"Gate 57 Node 0 missing {marker}:\n{full_logs[0]}")

    auth_syslog = check_syslog(sw, full_logs[0], "AUTH_REJECT", "Gate 57")

    for i, img in enumerate(ext4_imgs):
        fsck_res = e2e.run_checked(["e2fsck", "-fn", str(img)])
        print(f"  [Gate 57 node{i} e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))

    m_b = re.search(r"GATE57_STEP_B_TAMPER_403_PASS auth_failures_before=(\d+) auth_failures_after=(\d+)", full_logs[0])
    m_e = re.search(r"GATE57_STEP_E_JSON_FUZZ_400_PASS cases=(\d+)", full_logs[0])
    m_g = re.search(r"GATE57_STEP_G_RING0_FENCE_EACCES_PASS (.+)", full_logs[0])
    assert m_b and m_e and m_g
    print(
        f"  PASS Gate 57 (Control HTTP Ed25519 Auth + 4096-Replay + JSON Fuzz + Ring-0 Mgmt Fencing): "
        f"auth_failures={m_b.group(1)}->{m_b.group(2)}, syslog_auth_reject={len(auth_syslog)}, "
        f"fuzz_400={m_e.group(1)}, fence=({m_g.group(1)}), live_pages={live_list}, elapsed={elapsed:.2f}s"
    )


def run_gate_59(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 59] Booting 3-VM live KVM cluster for Multi-Tenant ServiceCtx Isolation & LexCAS GC...")
    g59_dir = tmpdir / "gate59_lexplex"
    g59_dir.mkdir(parents=True, exist_ok=True)

    lexplex_bin, probe_bin = compile_lexplex_bins(g59_dir)
    host_libs = e2e.collect_host_ldd_libs([lexplex_bin, probe_bin])

    init_elf = g59_dir / "gate47_init.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "gate47_init.c"),
        "-o", str(init_elf),
    ])

    tenant_b_c = r"""
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

int main(int argc, char **argv) {
    int port = (argc > 1) ? atoi(argv[1]) : 18098;
    int lfd = socket(AF_INET, SOCK_STREAM, 0);
    int yes = 1;
    setsockopt(lfd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
    struct sockaddr_in sa;
    memset(&sa, 0, sizeof(sa));
    sa.sin_family = AF_INET;
    sa.sin_port = htons((uint16_t)port);
    sa.sin_addr.s_addr = INADDR_ANY;
    if (bind(lfd, (struct sockaddr *)&sa, sizeof(sa)) != 0 || listen(lfd, 8) != 0) return 2;
    char body[128];
    int blen = snprintf(body, sizeof(body), "TENANT_B_OK uid=%u pid=%d\n", (unsigned)getuid(), (int)getpid());
    for (;;) {
        int cfd = accept(lfd, NULL, NULL);
        if (cfd < 0) continue;
        char rbuf[256];
        (void)read(cfd, rbuf, sizeof(rbuf));
        char resp[256];
        int rlen = snprintf(resp, sizeof(resp),
            "HTTP/1.1 200 OK\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s", blen, body);
        (void)write(cfd, resp, (size_t)rlen);
        close(cfd);
    }
    return 0;
}
"""
    (g59_dir / "gate59_tenant_b.c").write_text(tenant_b_c)
    tenant_b_elf = g59_dir / "gate59_tenant_b.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(g59_dir / "gate59_tenant_b.c"), "-o", str(tenant_b_elf),
    ])

    tenant_a_c = r"""
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

static int is_numeric(const char *s) {
    if (!s || !*s) return 0;
    for (const char *p = s; *p; p++) {
        if (*p < '0' || *p > '9') return 0;
    }
    return 1;
}

int main(int argc, char **argv) {
    int port = (argc > 1) ? atoi(argv[1]) : 18097;
    int tb_pid = (argc > 2) ? atoi(argv[2]) : 0;
    unsigned exp_uid = (argc > 3) ? (unsigned)atoi(argv[3]) : 10591U;
    int self_pid = (int)getpid();

    unsigned u = (unsigned)getuid(), eu = (unsigned)geteuid();
    unsigned g = (unsigned)getgid(), eg = (unsigned)getegid();
    int uid_ok = (u == exp_uid && eu == exp_uid && g == exp_uid && eg == exp_uid);

    /* /proc hiding check */
    int proc_pids = 0, saw_self = 0, saw_tb = 0, saw_foreign = 0;
    DIR *dp = opendir("/proc");
    if (dp) {
        struct dirent *de;
        while ((de = readdir(dp)) != NULL) {
            if (!is_numeric(de->d_name)) continue;
            int p = atoi(de->d_name);
            proc_pids++;
            if (p == self_pid) saw_self = 1;
            else if (p == tb_pid) saw_tb = 1;
            else saw_foreign = 1;
        }
        closedir(dp);
    }
    char self_path[64], tb_path[64];
    snprintf(self_path, sizeof(self_path), "/proc/%d/status", self_pid);
    snprintf(tb_path, sizeof(tb_path), "/proc/%d/status", tb_pid);
    int self_fd = open(self_path, O_RDONLY);
    int self_status_ok = 0;
    if (self_fd >= 0) {
        char sbuf[512];
        ssize_t n = read(self_fd, sbuf, sizeof(sbuf) - 1);
        close(self_fd);
        if (n > 0) {
            sbuf[n] = '\0';
            char uid_needle[32];
            snprintf(uid_needle, sizeof(uid_needle), "Uid:\t%u\t", exp_uid);
            if (strstr(sbuf, uid_needle) != NULL) self_status_ok = 1;
        }
    }
    int fd_tb = open(tb_path, O_RDONLY);
    int err_tb = (fd_tb < 0) ? errno : 0;
    if (fd_tb >= 0) close(fd_fd_dummy: fd_tb);
    int fd_p1 = open("/proc/1/status", O_RDONLY);
    int err_p1 = (fd_p1 < 0) ? errno : 0;
    if (fd_p1 >= 0) close(fd_p1);
    int fd_p2 = open("/proc/2/status", O_RDONLY);
    int err_p2 = (fd_p2 < 0) ? errno : 0;
    if (fd_p2 >= 0) close(fd_p2);
    int proc_ok = (saw_self == 1 && saw_tb == 0 && saw_foreign == 0 && proc_pids == 1 &&
                   self_status_ok == 1 && err_tb == ENOENT && err_p1 == ENOENT && err_p2 == ENOENT);

    /* Cross-service kill fence */
    errno = 0;
    int krc_tb = kill((pid_t)tb_pid, SIGTERM);
    int kerr_tb = (krc_tb < 0) ? errno : 0;
    errno = 0;
    int krc_1 = kill((pid_t)1, SIGTERM);
    int kerr_1 = (krc_1 < 0) ? errno : 0;
    int kill_ok = (krc_tb == -1 && kerr_tb == ESRCH && krc_1 == -1 && kerr_1 == ESRCH);

    /* Tenant bind fence */
    int bfd = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in bsa;
    memset(&bsa, 0, sizeof(bsa));
    bsa.sin_family = AF_INET;
    bsa.sin_port = htons(8888);
    bsa.sin_addr.s_addr = INADDR_ANY;
    errno = 0;
    int brc_bad = bind(bfd, (struct sockaddr *)&bsa, sizeof(bsa));
    int berr_bad = (brc_bad < 0) ? errno : 0;
    close(bfd);

    int efd = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in esa;
    memset(&esa, 0, sizeof(esa));
    esa.sin_family = AF_INET;
    esa.sin_port = 0;
    esa.sin_addr.s_addr = INADDR_ANY;
    int brc_eph = bind(efd, (struct sockaddr *)&esa, sizeof(esa));
    close(efd);

    int ufd = socket(AF_UNIX, SOCK_STREAM, 0);
    struct sockaddr_un usa;
    memset(&usa, 0, sizeof(usa));
    usa.sun_family = AF_UNIX;
    snprintf(usa.sun_path, sizeof(usa.sun_path), "/tmp/ta59.sock");
    int brc_unix = bind(ufd, (struct sockaddr *)&usa, sizeof(usa));
    close(ufd);
    unlink("/tmp/ta59.sock");

    int lfd = socket(AF_INET, SOCK_STREAM, 0);
    int yes = 1;
    setsockopt(lfd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
    struct sockaddr_in lsa;
    memset(&lsa, 0, sizeof(lsa));
    lsa.sin_family = AF_INET;
    lsa.sin_port = htons((uint16_t)port);
    lsa.sin_addr.s_addr = INADDR_ANY;
    int brc_good = bind(lfd, (struct sockaddr *)&lsa, sizeof(lsa));
    int lrc_good = (brc_good == 0) ? listen(lfd, 16) : -1;
    int bind_ok = (brc_bad == -1 && berr_bad == EACCES && brc_eph == 0 && brc_unix == 0 && brc_good == 0 && lrc_good == 0);

    /* maxTasks=4 fork-bomb cap */
    pid_t kids[6];
    int spawned = 0;
    int eagain_cnt = 0;
    int eagain_err = 0;
    for (int k = 0; k < 6; k++) {
        errno = 0;
        pid_t p = fork();
        if (p == 0) {
            usleep(60000);
            _exit(0);
        } else if (p > 0) {
            kids[spawned++] = p;
        } else {
            eagain_err = errno;
            if (errno == EAGAIN) eagain_cnt++;
        }
    }
    for (int k = 0; k < spawned; k++) {
        int st = 0;
        (void)waitpid(kids[k], &st, 0);
    }
    int fork_reuse_ok = 0;
    pid_t p_after = fork();
    if (p_after == 0) _exit(0);
    if (p_after > 0) {
        int st = 0;
        (void)waitpid(p_after, &st, 0);
        fork_reuse_ok = 1;
    }
    int fork_ok = (spawned == 3 && eagain_cnt == 3 && eagain_err == EAGAIN && fork_reuse_ok == 1);

    int all_ok = (uid_ok && proc_ok && kill_ok && bind_ok && fork_ok);
    char body[512];
    int blen = snprintf(body, sizeof(body),
        "%s uid=%u euid=%u proc_pids=%d foreign_enoent=%d kill_esrch=%d bind_eacces=%d fork_spawned=%d fork_eagain=%d\n",
        all_ok ? "GATE59_ISO_PASS" : "GATE59_ISO_FAIL",
        u, eu, proc_pids, err_tb, kerr_tb, berr_bad, spawned, eagain_err);

    for (;;) {
        int cfd = accept(lfd, NULL, NULL);
        if (cfd < 0) continue;
        char rbuf[256];
        (void)read(cfd, rbuf, sizeof(rbuf));
        char resp[768];
        int rlen = snprintf(resp, sizeof(resp),
            "HTTP/1.1 200 OK\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s", blen, body);
        (void)write(cfd, resp, (size_t)rlen);
        close(cfd);
    }
    return 0;
}
"""
    # Fix typo in tenant_a_c close(fd_tb)
    tenant_a_c = tenant_a_c.replace("close(fd_fd_dummy: fd_tb);", "close(fd_tb);")
    (g59_dir / "gate59_tenant_a.c").write_text(tenant_a_c)
    tenant_a_elf = g59_dir / "gate59_tenant_a.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(g59_dir / "gate59_tenant_a.c"), "-o", str(tenant_a_elf),
    ])

    gc_app_c = r"""
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

int main(int argc, char **argv) {
    int port = (argc > 1) ? atoi(argv[1]) : 18099;
    char ver[32] = "unknown";
    int fd = open("/app/version.txt", O_RDONLY);
    if (fd >= 0) {
        ssize_t n = read(fd, ver, sizeof(ver) - 1);
        close(fd);
        if (n > 0) {
            ver[n] = '\0';
            char *nl = strchr(ver, '\n');
            if (nl) *nl = '\0';
        }
    }
    int lfd = socket(AF_INET, SOCK_STREAM, 0);
    int yes = 1;
    setsockopt(lfd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
    struct sockaddr_in sa;
    memset(&sa, 0, sizeof(sa));
    sa.sin_family = AF_INET;
    sa.sin_port = htons((uint16_t)port);
    sa.sin_addr.s_addr = INADDR_ANY;
    if (bind(lfd, (struct sockaddr *)&sa, sizeof(sa)) != 0 || listen(lfd, 8) != 0) return 2;
    char body[128];
    int blen = snprintf(body, sizeof(body), "GC_APP_OK version=%s\n", ver);
    for (;;) {
        int cfd = accept(lfd, NULL, NULL);
        if (cfd < 0) continue;
        char rbuf[256];
        (void)read(cfd, rbuf, sizeof(rbuf));
        char resp[256];
        int rlen = snprintf(resp, sizeof(resp),
            "HTTP/1.1 200 OK\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s", blen, body);
        (void)write(cfd, resp, (size_t)rlen);
        close(cfd);
    }
    return 0;
}
"""
    (g59_dir / "gate59_gc_app.c").write_text(gc_app_c)
    gc_app_elf = g59_dir / "gate59_gc_app.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(g59_dir / "gate59_gc_app.c"), "-o", str(gc_app_elf),
    ])

    # Pack gc-app v1, v2, v3 rootfs trees into Node 0's LexCAS store
    node0_fs = g59_dir / "node0_fs"
    cas_dir = node0_fs / "var" / "lexcas"
    lexpack = e2e.KERNEL_POC / "tools" / "lexpack.py"
    gc_meta: dict[str, str] = {}
    for ver, fill_ch in (("v1", "A"), ("v2", "B"), ("v3", "C")):
        rdir = g59_dir / f"gc_rootfs_{ver}"
        for sub in ("bin", "app", "etc", "tmp"):
            (rdir / sub).mkdir(parents=True, exist_ok=True)
        shutil.copy2(gc_app_elf, rdir / "bin" / "app")
        os.chmod(rdir / "bin" / "app", 0o755)
        ver_payload = (f"{ver.upper()}_DATA\n" + (fill_ch * 70000)).encode("utf-8")
        (rdir / "app" / "version.txt").write_bytes(ver_payload)
        pack_res = json.loads(
            e2e.run_checked(["python3", str(lexpack), "pack", str(rdir), str(cas_dir), "--entry", "/bin/app"]).stdout.strip()
        )
        gc_meta[f"{ver}_hash"] = pack_res["manifest_hash"]
        gc_meta[f"{ver}_chunk"] = hashlib.sha256(ver_payload[:65536]).hexdigest()

    gc_meta_txt = "".join(f"{k}={v}\n" for k, v in gc_meta.items())

    conf_dir = g59_dir / "confs"
    e2e.run_checked([str(lexplex_bin), "--keygen", str(conf_dir)])
    clear_allowed(conf_dir)
    ips = ["10.42.0.11", "10.42.0.12", "10.42.0.13"]
    sw = L2VirtualSwitch()
    ext4_imgs: list[Path] = []
    procs: list[subprocess.Popen[bytes]] = []
    logs: list[list[str]] = [[], [], []]

    try:
        for i in range(3):
            ndir = g59_dir / f"node{i}"
            boot_dir = ndir / "iso_root" / "boot"
            boot_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
            shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")
            shutil.copy2(init_elf, boot_dir / "gate47_init.elf")

            initrd_path = boot_dir / "initrd.tar"
            with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
                e2e.add_tar_bytes(tf, "bin/lexplex", lexplex_bin.read_bytes(), 0o755)
                if i == 0:
                    e2e.add_tar_bytes(tf, "bin/lexplex_probe", probe_bin.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "bin/gate59_tenant_a", tenant_a_elf.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "bin/gate59_tenant_b", tenant_b_elf.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "etc/gate59_gc.txt", gc_meta_txt.encode(), 0o644)
                    e2e.add_tar_bytes(tf, "run/secrets/operator_root.seed", (conf_dir / "operator_root.seed").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/lexplex.conf", (conf_dir / f"node{i}.conf").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/operator_root.pub", (conf_dir / "operator_root.pub").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/node_seed.key", (conf_dir / f"node{i}_seed.key").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/gate59", b"1\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
                for arcname, real_path in sorted(host_libs.items()):
                    if arcname.endswith("ld-linux-x86-64.so.2"):
                        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
                    else:
                        e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

            (boot_dir / "limine.conf").write_text(
                "timeout: 0\n\n"
                "/LexellKernel\n"
                "    protocol: limine\n"
                "    kernel_path: boot():/boot/kernel.elf\n"
                "    module_path: boot():/boot/lexfsd.elf\n"
                "    module_cmdline: lexfsd\n"
                "    module_path: boot():/boot/gate47_init.elf\n"
                "    module_cmdline: gate47_init\n"
                "    module_path: boot():/boot/initrd.tar\n"
                "    module_cmdline: initrd\n"
            )
            iso_path = ndir / f"node{i}.iso"
            e2e.build_limine_iso(ndir / "iso_root", iso_path)

            ext4_img = ndir / f"ext4_node{i}.img"
            ext4_img.write_bytes(b"\0" * (48 * 1024 * 1024))
            mke2fs_cmd = ["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", f"lexplex{i}"]
            if i == 0:
                mke2fs_cmd.extend(["-d", str(node0_fs)])
            mke2fs_cmd.append(str(ext4_img))
            e2e.run_checked(mke2fs_cmd)
            ext4_imgs.append(ext4_img)

            cfg2_iso = build_config2_iso(ndir, i, ips[i])
            cmd = [
                e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "384M",
                "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
                "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                "-drive", f"file={ext4_img},if=none,id=vda,format=raw",
                "-device", "virtio-blk-pci,drive=vda,num-queues=2,vectors=3,disable-legacy=on",
                "-drive", f"file={cfg2_iso},if=none,id=vdb,format=raw,readonly=on",
                "-device", "virtio-blk-pci,drive=vdb,disable-legacy=on",
                "-netdev", f"socket,id=n0,connect=127.0.0.1:{sw.port}",
                "-device", f"virtio-net-pci,netdev=n0,mac={NODE_MACS[i]},disable-legacy=on",
                "-cdrom", str(iso_path),
            ]
            procs.append(subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT))

        t0 = time.monotonic()

        def reader_thr(idx: int, proc: subprocess.Popen[bytes]) -> None:
            assert proc.stdout is not None
            while True:
                line_b = proc.stdout.readline()
                if not line_b:
                    break
                logs[idx].append(line_b.decode("utf-8", errors="replace").replace("\r", ""))

        thrs = [threading.Thread(target=reader_thr, args=(i, procs[i]), daemon=True) for i in range(3)]
        for t in thrs:
            t.start()

        rcs: list[int] = [-1, -1, -1]
        try:
            deadline = time.monotonic() + 60.0
            for i in range(3):
                rem = max(1.0, deadline - time.monotonic())
                rcs[i] = procs[i].wait(timeout=rem)
                if rcs[i] != 33:
                    raise RuntimeError(f"Gate 59 Node {i} exited with rc={rcs[i]} (expected 33)")
        except Exception as exc:
            for p in procs:
                if p.poll() is None:
                    p.kill()
            for t in thrs:
                t.join(timeout=1.0)
            dump = "\n".join(f"=== Node {i} (rc={procs[i].poll()}) ===\n" + "".join(logs[i]) for i in range(3))
            raise RuntimeError(f"{exc}\n{dump}") from exc
        for t in thrs:
            t.join(timeout=2.0)
        elapsed = time.monotonic() - t0
    finally:
        for p in procs:
            if p.poll() is None:
                p.kill()
        sw.stop()

    full_logs = ["".join(l) for l in logs]
    live_list: list[int] = []
    for i in range(3):
        if "GATE59_NODE_CLEAN_EXIT" not in full_logs[i]:
            raise RuntimeError(f"Gate 59 Node {i} missing GATE59_NODE_CLEAN_EXIT:\n{full_logs[i]}")
        m_lp = re.search(r"live_pages=(\d+)", full_logs[i])
        if not m_lp:
            raise RuntimeError(f"Gate 59 Node {i} missing live_pages:\n{full_logs[i]}")
        lp = int(m_lp.group(1))
        live_list.append(lp)
        if lp != 60:
            raise RuntimeError(f"Gate 59 Node {i} leaked frames: live_pages={lp} (expected 60)\n{full_logs[i]}")

    for marker in ("GATE59_ISOLATION_PASS", "GATE59_CAS_GC_PASS", "GATE59_CAS_GC_PIN_PASS", "GATE59_PROBE_PASS"):
        if marker not in full_logs[0]:
            raise RuntimeError(f"Gate 59 Node 0 missing {marker}:\n{full_logs[0]}")

    for i, img in enumerate(ext4_imgs):
        fsck_res = e2e.run_checked(["e2fsck", "-fn", str(img)])
        print(f"  [Gate 59 node{i} e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))

    m_iso = re.search(r"GATE59_ISOLATION_PASS (.+)", full_logs[0])
    m_gc = re.search(r"GATE59_CAS_GC_PASS (.+)", full_logs[0])
    assert m_iso and m_gc
    print(
        f"  PASS Gate 59 (ServiceCtx Multi-Tenant Isolation + Mark-and-Sweep LexCAS GC): "
        f"iso=({m_iso.group(1)}), gc=({m_gc.group(1)}), live_pages={live_list}, elapsed={elapsed:.2f}s"
    )


def _run_gate61_cluster(
    tmpdir: Path,
    kbuild: Path,
    lexplex_bin: Path,
    probe_bin: Path,
    init_elf: Path,
    host_libs: dict[str, Path],
    cnsa2_strict: bool,
) -> tuple[float, list[int], L2VirtualSwitch, list[str]]:
    tag = "gate61_cnsa2" if cnsa2_strict else "gate61_hybrid"
    gdir = tmpdir / tag
    gdir.mkdir(parents=True, exist_ok=True)
    conf_dir = gdir / "confs"
    keygen_cmd = [str(lexplex_bin), "keygen", "--nodes", "3", "--base-ip", "10.42.0.11", str(conf_dir)]
    if cnsa2_strict:
        keygen_cmd.append("--crypto-profile=cnsa2-strict")
    e2e.run_checked(keygen_cmd)
    clear_allowed(conf_dir)

    svc_elf = gdir / "lexplex_echo_svc.elf"
    cli_elf = gdir / "lexplex_vip_client.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "lexplex_echo_svc.c"), "-o", str(svc_elf),
    ])
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "lexplex_vip_client.c"), "-o", str(cli_elf),
    ])

    v2_elf: Path | None = None
    rel_txt = ""
    if not cnsa2_strict:
        v2_elf = build_lexplex_hotswap_kernel(gdir / "build_v2", "0.2.0-lexplex-v2", "v2")
        v2_sign = json.loads(e2e.run_checked([
            str(lexplex_bin), "--sign", str(conf_dir / "operator_root.seed"), str(v2_elf),
        ]).stdout.strip())
        lexpack = e2e.KERNEL_POC / "tools" / "lexpack.py"
        v2_pack = json.loads(e2e.run_checked(["python3", str(lexpack), "pack", str(v2_elf), str(gdir / "cas_v2")]).stdout.strip())
        rel_txt = f"v2_hash={v2_pack['manifest_hash']}\nv2_sig={v2_sign['sig']}\n"

    sw = L2VirtualSwitch()
    ips = ["10.42.0.11", "10.42.0.12", "10.42.0.13"]
    ext4_imgs: list[Path] = []
    procs: list[subprocess.Popen[bytes]] = []
    logs: list[list[str]] = [[], [], []]

    try:
        for i in range(3):
            ndir = gdir / f"node{i}"
            boot_dir = ndir / "iso_root" / "boot"
            boot_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
            shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")
            shutil.copy2(init_elf, boot_dir / "gate47_init.elf")

            initrd_path = boot_dir / "initrd.tar"
            with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
                e2e.add_tar_bytes(tf, "bin/lexplex", lexplex_bin.read_bytes(), 0o755)
                if i == 0:
                    e2e.add_tar_bytes(tf, "bin/lexplex_probe", probe_bin.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "bin/lexplex_echo_svc", svc_elf.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "bin/lexplex_vip_client", cli_elf.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "run/secrets/operator_root.seed", (conf_dir / "operator_root.seed").read_bytes(), 0o600)
                    if v2_elf is not None:
                        e2e.add_tar_bytes(tf, "etc/gate61_release.txt", rel_txt.encode(), 0o644)
                        e2e.add_tar_bytes(tf, "boot/kernel_v2.elf", v2_elf.read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "etc/lexplex.conf", (conf_dir / f"node{i}.conf").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/operator_root.pub", (conf_dir / "operator_root.pub").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/node_seed.key", (conf_dir / f"node{i}_seed.key").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/gate61_cnsa2" if cnsa2_strict else "etc/gate61", b"1\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
                for arcname, real_path in sorted(host_libs.items()):
                    if arcname.endswith("ld-linux-x86-64.so.2"):
                        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
                    else:
                        e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

            (boot_dir / "limine.conf").write_text(
                "timeout: 0\n\n"
                "/LexellKernel\n"
                "    protocol: limine\n"
                "    kernel_path: boot():/boot/kernel.elf\n"
                "    module_path: boot():/boot/lexfsd.elf\n"
                "    module_cmdline: lexfsd\n"
                "    module_path: boot():/boot/gate47_init.elf\n"
                "    module_cmdline: gate47_init\n"
                "    module_path: boot():/boot/initrd.tar\n"
                "    module_cmdline: initrd\n"
            )
            iso_path = ndir / f"node{i}.iso"
            e2e.build_limine_iso(ndir / "iso_root", iso_path)

            ext4_img = ndir / f"ext4_node{i}.img"
            ext4_img.write_bytes(b"\0" * (32 * 1024 * 1024))
            e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", f"lexplex{i}", str(ext4_img)])
            ext4_imgs.append(ext4_img)

            cfg2_iso = build_config2_iso(ndir, i, ips[i])
            cmd = [
                e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "384M",
                "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
                "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                "-drive", f"file={ext4_img},if=none,id=vda,format=raw",
                "-device", "virtio-blk-pci,drive=vda,num-queues=2,vectors=3,disable-legacy=on",
                "-drive", f"file={cfg2_iso},if=none,id=vdb,format=raw,readonly=on",
                "-device", "virtio-blk-pci,drive=vdb,disable-legacy=on",
                "-netdev", f"socket,id=n0,connect=127.0.0.1:{sw.port}",
                "-device", f"virtio-net-pci,netdev=n0,mac={NODE_MACS[i]},disable-legacy=on",
                "-cdrom", str(iso_path),
            ]
            procs.append(subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT))

        t0 = time.monotonic()

        def reader_thr(idx: int, proc: subprocess.Popen[bytes]) -> None:
            assert proc.stdout is not None
            while True:
                line_b = proc.stdout.readline()
                if not line_b:
                    break
                logs[idx].append(line_b.decode("utf-8", errors="replace").replace("\r", ""))

        thrs = [threading.Thread(target=reader_thr, args=(i, procs[i]), daemon=True) for i in range(3)]
        for t in thrs:
            t.start()

        rcs: list[int] = [-1, -1, -1]
        try:
            deadline = time.monotonic() + 60.0
            for i in range(3):
                rem = max(1.0, deadline - time.monotonic())
                rcs[i] = procs[i].wait(timeout=rem)
                if rcs[i] != 33:
                    raise RuntimeError(f"Gate 61 ({tag}) Node {i} exited with rc={rcs[i]} (expected 33)")
        except Exception as exc:
            for p in procs:
                if p.poll() is None:
                    p.kill()
            for t in thrs:
                t.join(timeout=1.0)
            dump = "\n".join(f"=== Node {i} (rc={procs[i].poll()}) ===\n" + "".join(logs[i]) for i in range(3))
            raise RuntimeError(f"{exc}\n{dump}") from exc
        for t in thrs:
            t.join(timeout=2.0)
        elapsed = time.monotonic() - t0
    finally:
        for p in procs:
            if p.poll() is None:
                p.kill()
        sw.stop()

    full_logs = ["".join(l) for l in logs]
    live_list: list[int] = []
    for i in range(3):
        if "GATE61_NODE_CLEAN_EXIT" not in full_logs[i]:
            raise RuntimeError(f"Gate 61 ({tag}) Node {i} missing GATE61_NODE_CLEAN_EXIT:\n{full_logs[i]}")
        mapped_matches = re.findall(
            r"^\[core 0\] live hot-swap -> kernel v2 \(0xffffffff82000000, mapped (\d+) pages, 0 dropped tasks\)$",
            full_logs[i],
            re.MULTILINE,
        )
        total_mapped = int(mapped_matches[0]) if mapped_matches else 0    # one image stays
        m_lp = re.search(r"live_pages=(\d+)", full_logs[i])
        if not m_lp:
            raise RuntimeError(f"Gate 61 ({tag}) Node {i} missing live_pages:\n{full_logs[i]}")
        lp = int(m_lp.group(1))
        live_list.append(lp)
        if lp != 60 + total_mapped:
            raise RuntimeError(f"Gate 61 ({tag}) Node {i} leaked frames: live_pages={lp} (expected {60 + total_mapped})\n{full_logs[i]}")

    for i, img in enumerate(ext4_imgs):
        fsck_res = e2e.run_checked(["e2fsck", "-fn", str(img)])
        print(f"  [Gate 61 {tag} node{i} e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))

    return elapsed, live_list, sw, full_logs


def test_gate61_hybrid_pqc_and_cnsa2(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 61] Verifying Hybrid PQC (HYBRID_DSA87 + HYBRID_KEM1024 + AES-256-GCM) & CNSA 2.0 Strict Mode...")
    g61_dir = tmpdir / "gate61_lexplex"
    g61_dir.mkdir(parents=True, exist_ok=True)
    lexplex_bin, probe_bin = compile_lexplex_bins(g61_dir)
    host_libs = e2e.collect_host_ldd_libs([lexplex_bin, probe_bin])

    init_elf = g61_dir / "gate47_init.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "gate47_init.c"), "-o", str(init_elf),
    ])

    # 61A: CLI & keygen policy verification
    bad_prof = subprocess.run(
        [str(lexplex_bin), "keygen", "--crypto-profile=dev-legacy", str(g61_dir / "bad_kg")],
        capture_output=True, text=True,
    )
    if bad_prof.returncode == 0:
        raise RuntimeError("Gate 61A: --crypto-profile=dev-legacy unexpectedly succeeded")

    hyb_kg = g61_dir / "kg_hyb"
    e2e.run_checked([str(lexplex_bin), "keygen", str(hyb_kg)])
    hyb_pub = bytes.fromhex((hyb_kg / "operator_root.pub").read_text().strip())
    if len(hyb_pub) != 2625 or hyb_pub[0] != 0x03:
        raise RuntimeError(f"Gate 61A: unexpected default operator_root.pub len={len(hyb_pub)} suite={hyb_pub[0]:#x}")

    cnsa_kg = g61_dir / "kg_cnsa"
    e2e.run_checked([str(lexplex_bin), "keygen", "--crypto-profile=cnsa2-strict", str(cnsa_kg)])
    cnsa_pub = bytes.fromhex((cnsa_kg / "operator_root.pub").read_text().strip())
    if len(cnsa_pub) != 2593 or cnsa_pub[0] != 0x04:
        raise RuntimeError(f"Gate 61A: unexpected cnsa2 operator_root.pub len={len(cnsa_pub)} suite={cnsa_pub[0]:#x}")
    print("  PASS Gate 61A (keygen policy: dev-legacy rejected, default=0x03 2625B, cnsa2-strict=0x04 2593B)")

    # 61B: Live 3-VM hybrid-pqc cluster
    el_h, live_h, sw_h, logs_h = _run_gate61_cluster(g61_dir, kbuild, lexplex_bin, probe_bin, init_elf, host_libs, False)
    for marker in ("GATE61_GOSSIP_HMAC_PASS", "GATE61_SESSION_TOKEN_PASS", "GATE61_HYBRID_PASS"):
        if marker not in logs_h[0]:
            raise RuntimeError(f"Gate 61B Node 0 missing {marker}:\n{logs_h[0]}")
    if sw_h.raft_tcp_9440 == 0 or sw_h.raft_plaintext_magic_seen != 0:
        raise RuntimeError(f"Gate 61B wire check failed: raft_tcp={sw_h.raft_tcp_9440} plaintext_magic={sw_h.raft_plaintext_magic_seen}")
    if sw_h.gossip_udp_9441 == 0 or sw_h.gossip_max_udp_len != 116:      # WLM3; WLM2 is 84
        raise RuntimeError(f"Gate 61B gossip wire len violation: count={sw_h.gossip_udp_9441} max_len={sw_h.gossip_max_udp_len}")
    check_syslog(sw_h, logs_h[0], "AUTH_REJECT", "Gate 61B")
    print(
        f"  PASS Gate 61B (Live 3-VM hybrid-pqc: HYBRID_DSA87 + HYBRID_KEM1024 + AES-256-GCM + sealed gossip): "
        f"raft_frames={sw_h.raft_tcp_9440} (0 plaintext), gossip_max={sw_h.gossip_max_udp_len}B (sealed), "
        f"live_pages={live_h}, elapsed={el_h:.2f}s"
    )

    # 61C: Live 3-VM cnsa2-strict cluster
    el_c, live_c, sw_c, logs_c = _run_gate61_cluster(g61_dir, kbuild, lexplex_bin, probe_bin, init_elf, host_libs, True)
    if "GATE61_CNSA2_PASS" not in logs_c[0]:
        raise RuntimeError(f"Gate 61C Node 0 missing GATE61_CNSA2_PASS:\n{logs_c[0]}")
    if sw_c.raft_tcp_9440 == 0 or sw_c.raft_plaintext_magic_seen != 0:
        raise RuntimeError(f"Gate 61C wire check failed: raft_tcp={sw_c.raft_tcp_9440} plaintext_magic={sw_c.raft_plaintext_magic_seen}")
    if sw_c.gossip_udp_9441 == 0 or sw_c.gossip_max_udp_len != 116:      # WLM3; WLM2 is 84
        raise RuntimeError(f"Gate 61C gossip wire len violation: count={sw_c.gossip_udp_9441} max_len={sw_c.gossip_max_udp_len}")
    check_syslog(sw_c, logs_c[0], "AUTH_REJECT", "Gate 61C")
    print(
        f"  PASS Gate 61C (Live 3-VM cnsa2-strict: CNSA2_MLDSA87 + CNSA2_MLKEM1024 + AES-256-GCM + SHA-384 LexCAS): "
        f"raft_frames={sw_c.raft_tcp_9440} (0 plaintext), gossip_max={sw_c.gossip_max_udp_len}B (sealed), "
        f"live_pages={live_c}, elapsed={el_c:.2f}s"
    )


def test_gate62a_multi_team_enclaves(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 62a] Verifying Multi-Team Enclaves, Encrypted Team Secrets, Scoped DNS & Ring-0 Team Fencing...")
    g62_dir = tmpdir / "gate62a_lexplex"
    g62_dir.mkdir(parents=True, exist_ok=True)
    lexplex_bin, probe_bin = compile_lexplex_bins(g62_dir)
    host_libs = e2e.collect_host_ldd_libs([lexplex_bin, probe_bin])

    init_elf = g62_dir / "gate47_init.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "gate47_init.c"), "-o", str(init_elf),
    ])

    auth_src = r"""
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>

static void read_text(const char *path, char *buf, size_t cap) {
    buf[0] = '\0';
    FILE *f = fopen(path, "r");
    if (!f) return;
    size_t n = fread(buf, 1, cap - 1, f);
    buf[n] = '\0';
    fclose(f);
    while (n > 0 && (buf[n - 1] == '\n' || buf[n - 1] == '\r')) buf[--n] = '\0';
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    int port = (argc > 1) ? atoi(argv[1]) : 18080;

    struct stat st;
    int mode = 0;
    if (stat("/run/team-secrets/LEDGER_TOKEN", &st) == 0) {
        mode = (int)(st.st_mode & 0777);
    }
    char secret[128] = "";
    read_text("/run/team-secrets/LEDGER_TOKEN", secret, sizeof(secret));
    char resolv[256] = "";
    read_text("/etc/resolv.conf", resolv, sizeof(resolv));
    unsigned uid = (unsigned)getuid();
    int resolv_ok = (strstr(resolv, "search payments.lex svc.lex") != NULL);

    printf("PAYMENTS_AUTHORIZER_READY uid=%u mode=%o resolv_ok=%d\n", uid, mode, resolv_ok);
    fflush(stdout);

    int srv = socket(AF_INET, SOCK_STREAM, 0);
    if (srv < 0) return 1;
    int one = 1;
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    addr.sin_port = htons((uint16_t)port);
    if (bind(srv, (struct sockaddr *)&addr, sizeof(addr)) != 0) return 2;
    if (listen(srv, 16) != 0) return 3;

    char body[512];
    int blen = snprintf(body, sizeof(body), "AUTH_OK uid=%u mode=%o resolv_ok=%d secret=%s\n",
                        uid, mode, resolv_ok, secret);
    char resp[768];
    int rlen = snprintf(resp, sizeof(resp),
                        "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s",
                        blen, body);
    while (1) {
        int c = accept(srv, NULL, NULL);
        if (c < 0) continue;
        char req[256];
        (void)read(c, req, sizeof(req));
        size_t off = 0;
        while (off < (size_t)rlen) {
            ssize_t w = write(c, resp + off, (size_t)rlen - off);
            if (w <= 0) break;
            off += (size_t)w;
        }
        close(c);
    }
    return 0;
}
"""
    exec_check_src = r"""
#include <stdio.h>
#include <string.h>
#include <unistd.h>

int main(void) {
    char secret[128] = "";
    FILE *f = fopen("/run/team-secrets/LEDGER_TOKEN", "r");
    if (f) {
        size_t n = fread(secret, 1, sizeof(secret) - 1, f);
        secret[n] = '\0';
        fclose(f);
    }
    char resolv[256] = "";
    FILE *rf = fopen("/etc/resolv.conf", "r");
    if (rf) {
        size_t n = fread(resolv, 1, sizeof(resolv) - 1, rf);
        resolv[n] = '\0';
        fclose(rf);
    }
    int r_ok = (strstr(resolv, "search payments.lex svc.lex") != NULL);
    printf("EXEC_OK uid=%u resolv_ok=%d secret=%s\n", (unsigned)getuid(), r_ok, secret);
    return 0;
}
"""
    ledger_src = r"""
#include <arpa/inet.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

int main(int argc, char **argv) {
    int port = (argc > 1) ? atoi(argv[1]) : 15432;
    int srv = socket(AF_INET, SOCK_STREAM, 0);
    if (srv < 0) return 1;
    int one = 1;
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    addr.sin_port = htons((uint16_t)port);
    if (bind(srv, (struct sockaddr *)&addr, sizeof(addr)) != 0) return 2;
    if (listen(srv, 16) != 0) return 3;
    while (1) {
        int c = accept(srv, NULL, NULL);
        if (c < 0) continue;
        const char *msg = "LEDGER_PRIVATE_DATA\n";
        (void)write(c, msg, strlen(msg));
        close(c);
    }
    return 0;
}
"""
    cli_src = r"""
#include <arpa/inet.h>
#include <errno.h>
#include <netdb.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

static int resolve_v4(const char *host, const char *port, struct sockaddr_in *out) {
    struct addrinfo hints;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;
    struct addrinfo *res = NULL;
    int rc = getaddrinfo(host, port, &hints, &res);
    if (rc != 0 || !res) return -1;
    memcpy(out, res->ai_addr, sizeof(*out));
    freeaddrinfo(res);
    return 0;
}

static int expect_eacces_tcp(const struct sockaddr_in *sa) {
    int s = socket(AF_INET, SOCK_STREAM, 0);
    if (s < 0) return 0;
    int rc = connect(s, (const struct sockaddr *)sa, sizeof(*sa));
    int err = errno;
    close(s);
    return (rc != 0 && err == EACCES) ? 1 : 0;
}

static int expect_eacces_udp(const struct sockaddr_in *sa) {
    int s = socket(AF_INET, SOCK_DGRAM, 0);
    if (s < 0) return 0;
    const char msg[] = "PING";
    ssize_t rc = sendto(s, msg, 4, 0, (const struct sockaddr *)sa, sizeof(*sa));
    int err = errno;
    close(s);
    return (rc < 0 && err == EACCES) ? 1 : 0;
}

int main(int argc, char **argv) {
    setvbuf(stderr, NULL, _IONBF, 0);
    int http_port = (argc > 1) ? atoi(argv[1]) : 18082;
    const char *n1_ip = (argc > 2) ? argv[2] : "10.42.0.12";
    const char *n2_ip = (argc > 3) ? argv[3] : "10.42.0.13";
    fprintf(stderr, "CLI_START port=%d n1=%s n2=%s\n", http_port, n1_ip, n2_ip);

    char resolv[256] = "";
    FILE *rf = fopen("/etc/resolv.conf", "r");
    if (rf) {
        size_t n = fread(resolv, 1, sizeof(resolv) - 1, rf);
        resolv[n] = '\0';
        fclose(rf);
    }
    int resolv_ok = (strstr(resolv, "search checkout.lex svc.lex") != NULL && strstr(resolv, n2_ip) != NULL);
    int no_pay_secret = (access("/run/team-secrets/LEDGER_TOKEN", F_OK) != 0) ? 1 : 0;

    struct sockaddr_in auth_sa, led_sa;
    int dns_auth_ok = (resolve_v4("authorizer.payments.lex", "8080", &auth_sa) == 0) ? 1 : 0;
    int dns_led_ok = (resolve_v4("ledger-db.payments.lex", "5432", &led_sa) == 0) ? 1 : 0;
    fprintf(stderr, "CLI_DNS auth=%d led=%d\n", dns_auth_ok, dns_led_ok);

    int auth_ok = 0;
    char auth_body[512] = "";
    if (dns_auth_ok) {
        for (int attempt = 0; attempt < 25; attempt++) {
            int s = socket(AF_INET, SOCK_STREAM, 0);
            if (s >= 0) {
                if (connect(s, (struct sockaddr *)&auth_sa, sizeof(auth_sa)) == 0) {
                    const char *req = "GET / HTTP/1.1\r\nHost: authorizer.payments.lex\r\nConnection: close\r\n\r\n";
                    (void)write(s, req, strlen(req));
                    size_t tot = 0;
                    while (tot + 1 < sizeof(auth_body)) {
                        ssize_t r = read(s, auth_body + tot, sizeof(auth_body) - 1 - tot);
                        if (r <= 0) break;
                        tot += (size_t)r;
                    }
                    auth_body[tot] = '\0';
                    close(s);
                    if (strstr(auth_body, "200 OK") && strstr(auth_body, "AUTH_OK") &&
                        strstr(auth_body, "mode=400") && strstr(auth_body, "pay-secret-9981")) {
                        auth_ok = 1;
                    }
                    break;
                }
                close(s);
            }
            usleep(10000);
        }
    }

    int led_tcp_eacces = dns_led_ok ? expect_eacces_tcp(&led_sa) : 0;
    int led_udp_eacces = dns_led_ok ? expect_eacces_udp(&led_sa) : 0;

    struct sockaddr_in raw_sa;
    memset(&raw_sa, 0, sizeof(raw_sa));
    raw_sa.sin_family = AF_INET;
    inet_pton(AF_INET, n1_ip, &raw_sa.sin_addr);
    raw_sa.sin_port = htons(9440);
    int raw_9440 = expect_eacces_tcp(&raw_sa);
    int raw_9440_udp = expect_eacces_udp(&raw_sa);
    raw_sa.sin_port = htons(9442);
    int raw_9442 = expect_eacces_tcp(&raw_sa);
    raw_sa.sin_port = htons(30001);
    int raw_30001 = expect_eacces_tcp(&raw_sa);
    int raw_30001_udp = expect_eacces_udp(&raw_sa);
    raw_sa.sin_port = htons(39999);
    int raw_39999 = expect_eacces_tcp(&raw_sa);

    int all_ok = resolv_ok && no_pay_secret && dns_auth_ok && dns_led_ok && auth_ok &&
                 led_tcp_eacces && led_udp_eacces && raw_9440 && raw_9440_udp &&
                 raw_9442 && raw_30001 && raw_30001_udp && raw_39999;

    char result_line[512];
    int rlen = snprintf(
        result_line, sizeof(result_line),
        "%s resolv_ok=%d no_pay_secret=%d dns_ok=%d/%d auth_ok=%d led_eacces=%d/%d raw_eacces=%d/%d/%d/%d/%d/%d\n",
        all_ok ? "GATE62A_CLIENT_PASS" : "GATE62A_CLIENT_FAIL",
        resolv_ok, no_pay_secret, dns_auth_ok, dns_led_ok, auth_ok,
        led_tcp_eacces, led_udp_eacces, raw_9440, raw_9440_udp, raw_9442, raw_30001, raw_30001_udp, raw_39999
    );
    fprintf(stderr, "CLI_RESULT %s", result_line);

    int srv = socket(AF_INET, SOCK_STREAM, 0);
    if (srv < 0) return 10;
    int one = 1;
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    inet_pton(AF_INET, n2_ip, &addr.sin_addr);
    addr.sin_port = htons((uint16_t)http_port);
    if (bind(srv, (struct sockaddr *)&addr, sizeof(addr)) != 0) return 11;
    if (listen(srv, 8) != 0) return 12;
    char http_resp[768];
    int hlen = snprintf(
        http_resp, sizeof(http_resp),
        "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s",
        rlen, result_line
    );
    while (1) {
        int c = accept(srv, NULL, NULL);
        if (c < 0) continue;
        char rq[256];
        (void)read(c, rq, sizeof(rq));
        size_t off = 0;
        while (off < (size_t)hlen) {
            ssize_t w = write(c, http_resp + off, (size_t)hlen - off);
            if (w <= 0) break;
            off += (size_t)w;
        }
        close(c);
    }
    return 0;
}
"""
    conn_check_src = r"""
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc < 3) { printf("CONN_USAGE\n"); return 2; }
    int s = socket(AF_INET, SOCK_STREAM, 0);
    if (s < 0) { printf("CONN_ERR=%d\n", errno); return 1; }
    struct sockaddr_in a;
    memset(&a, 0, sizeof(a));
    a.sin_family = AF_INET;
    a.sin_port = htons((uint16_t)atoi(argv[2]));
    inet_pton(AF_INET, argv[1], &a.sin_addr);
    if (connect(s, (struct sockaddr *)&a, sizeof(a)) != 0) {
        int e = errno;
        close(s);
        printf("CONN_ERR=%d\n", e);
        return 0;
    }
    char buf[64] = "";
    (void)read(s, buf, sizeof(buf) - 1);
    close(s);
    printf("CONN_OK %s\n", buf);
    return 0;
}
"""
    (g62_dir / "auth.c").write_text(auth_src)
    (g62_dir / "exec_check.c").write_text(exec_check_src)
    (g62_dir / "conn_check.c").write_text(conn_check_src)
    (g62_dir / "ledger.c").write_text(ledger_src)
    (g62_dir / "cli.c").write_text(cli_src)

    auth_bin = g62_dir / "auth_app"
    exec_bin = g62_dir / "exec_check"
    conn_bin = g62_dir / "conn_check"
    ledger_bin = g62_dir / "ledger_app"
    cli_bin = g62_dir / "cli_app"
    e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", str(g62_dir / "auth.c"), "-o", str(auth_bin)])
    e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", str(g62_dir / "exec_check.c"), "-o", str(exec_bin)])
    e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", str(g62_dir / "conn_check.c"), "-o", str(conn_bin)])
    e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", str(g62_dir / "ledger.c"), "-o", str(ledger_bin)])
    e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", str(g62_dir / "cli.c"), "-o", str(cli_bin)])

    def build_rootfs(root: Path, app_bin: Path, extra_exec: Path | None = None, extra_conn: Path | None = None, dns_only_nss: bool = False) -> None:
        (root / "bin").mkdir(parents=True, exist_ok=True)
        (root / "etc").mkdir(parents=True, exist_ok=True)
        shutil.copy2(app_bin, root / "bin" / "app")
        os.chmod(root / "bin" / "app", 0o755)
        if extra_exec is not None:
            shutil.copy2(extra_exec, root / "bin" / "exec_check")
            os.chmod(root / "bin" / "exec_check", 0o755)
        if extra_conn is not None:
            shutil.copy2(extra_conn, root / "bin" / "conn_check")
            os.chmod(root / "bin" / "conn_check", 0o755)
        if dns_only_nss:
            (root / "etc" / "nsswitch.conf").write_text("hosts: dns\n")
            os.chmod(root / "etc" / "nsswitch.conf", 0o644)

    auth_rootfs = g62_dir / "auth_rootfs"
    ledger_rootfs = g62_dir / "ledger_rootfs"
    cli_rootfs = g62_dir / "cli_rootfs"
    build_rootfs(auth_rootfs, auth_bin, extra_exec=exec_bin, extra_conn=conn_bin)
    build_rootfs(ledger_rootfs, ledger_bin)
    build_rootfs(cli_rootfs, cli_bin, dns_only_nss=True)

    node0_fs = g62_dir / "node0_fs"
    cas_dir = node0_fs / "var" / "lexcas"
    lexpack = e2e.KERNEL_POC / "tools" / "lexpack.py"
    auth_pack = json.loads(e2e.run_checked(["python3", str(lexpack), "pack", str(auth_rootfs), str(cas_dir), "--entry", "/bin/app"]).stdout.strip())
    ledger_pack = json.loads(e2e.run_checked(["python3", str(lexpack), "pack", str(ledger_rootfs), str(cas_dir), "--entry", "/bin/app"]).stdout.strip())
    cli_pack = json.loads(e2e.run_checked(["python3", str(lexpack), "pack", str(cli_rootfs), str(cas_dir), "--entry", "/bin/app"]).stdout.strip())
    man_txt = f"authorizer={auth_pack['manifest_hash']}\nledger={ledger_pack['manifest_hash']}\nclient={cli_pack['manifest_hash']}\n"

    conf_dir = g62_dir / "confs"
    e2e.run_checked([str(lexplex_bin), "keygen", "--nodes", "3", "--base-ip", "10.42.0.11", str(conf_dir)])
    clear_allowed(conf_dir)

    sw = L2VirtualSwitch()
    ips = ["10.42.0.11", "10.42.0.12", "10.42.0.13"]
    ext4_imgs: list[Path] = []
    procs: list[subprocess.Popen[bytes]] = []
    logs: list[list[str]] = [[], [], []]

    try:
        for i in range(3):
            ndir = g62_dir / f"node{i}"
            boot_dir = ndir / "iso_root" / "boot"
            boot_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
            shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")
            shutil.copy2(init_elf, boot_dir / "gate47_init.elf")

            initrd_path = boot_dir / "initrd.tar"
            with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
                e2e.add_tar_bytes(tf, "bin/lexplex", lexplex_bin.read_bytes(), 0o755)
                if i == 0:
                    e2e.add_tar_bytes(tf, "bin/lexplex_probe", probe_bin.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "run/secrets/operator_root.seed", (conf_dir / "operator_root.seed").read_bytes(), 0o600)
                    e2e.add_tar_bytes(tf, "etc/gate62a_manifests.txt", man_txt.encode(), 0o644)
                e2e.add_tar_bytes(tf, "etc/lexplex.conf", (conf_dir / f"node{i}.conf").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/operator_root.pub", (conf_dir / "operator_root.pub").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/node_seed.key", (conf_dir / f"node{i}_seed.key").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/gate62a", b"1\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
                for arcname, real_path in sorted(host_libs.items()):
                    if arcname.endswith("ld-linux-x86-64.so.2"):
                        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
                    else:
                        e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

            (boot_dir / "limine.conf").write_text(
                "timeout: 0\n\n"
                "/LexellKernel\n"
                "    protocol: limine\n"
                "    kernel_path: boot():/boot/kernel.elf\n"
                "    module_path: boot():/boot/lexfsd.elf\n"
                "    module_cmdline: lexfsd\n"
                "    module_path: boot():/boot/gate47_init.elf\n"
                "    module_cmdline: gate47_init\n"
                "    module_path: boot():/boot/initrd.tar\n"
                "    module_cmdline: initrd\n"
            )
            iso_path = ndir / f"node{i}.iso"
            e2e.build_limine_iso(ndir / "iso_root", iso_path)

            ext4_img = ndir / f"ext4_node{i}.img"
            ext4_img.write_bytes(b"\0" * (64 * 1024 * 1024))
            mke2fs_cmd = ["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", f"lexplex{i}"]
            if i == 0:
                mke2fs_cmd += ["-d", str(node0_fs)]
            mke2fs_cmd.append(str(ext4_img))
            e2e.run_checked(mke2fs_cmd)
            ext4_imgs.append(ext4_img)

            cfg2_iso = build_config2_iso(ndir, i, ips[i])
            cmd = [
                e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "384M",
                "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
                "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                "-drive", f"file={ext4_img},if=none,id=vda,format=raw",
                "-device", "virtio-blk-pci,drive=vda,num-queues=2,vectors=3,disable-legacy=on",
                "-drive", f"file={cfg2_iso},if=none,id=vdb,format=raw,readonly=on",
                "-device", "virtio-blk-pci,drive=vdb,disable-legacy=on",
                "-netdev", f"socket,id=n0,connect=127.0.0.1:{sw.port}",
                "-device", f"virtio-net-pci,netdev=n0,mac={NODE_MACS[i]},disable-legacy=on",
                "-cdrom", str(iso_path),
            ]
            procs.append(subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT))

        t0 = time.monotonic()

        def reader_thr(idx: int, proc: subprocess.Popen[bytes]) -> None:
            assert proc.stdout is not None
            while True:
                line_b = proc.stdout.readline()
                if not line_b:
                    break
                logs[idx].append(line_b.decode("utf-8", errors="replace").replace("\r", ""))

        thrs = [threading.Thread(target=reader_thr, args=(i, procs[i]), daemon=True) for i in range(3)]
        for t in thrs:
            t.start()

        rcs: list[int] = [-1, -1, -1]
        try:
            deadline = time.monotonic() + 75.0
            for i in range(3):
                rem = max(1.0, deadline - time.monotonic())
                rcs[i] = procs[i].wait(timeout=rem)
                if rcs[i] != 33:
                    raise RuntimeError(f"Gate 62a Node {i} exited with rc={rcs[i]} (expected 33)")
        except Exception as exc:
            for p in procs:
                if p.poll() is None:
                    p.kill()
            for t in thrs:
                t.join(timeout=1.0)
            dump = "\n".join(f"=== Node {i} (rc={procs[i].poll()}) ===\n" + "".join(logs[i]) for i in range(3))
            raise RuntimeError(f"{exc}\n{dump}") from exc
        for t in thrs:
            t.join(timeout=2.0)
        elapsed = time.monotonic() - t0
    finally:
        for p in procs:
            if p.poll() is None:
                p.kill()
        sw.stop()

    full_logs = ["".join(l) for l in logs]
    live_list: list[int] = []
    for i in range(3):
        if "GATE62A_NODE_CLEAN_EXIT" not in full_logs[i]:
            raise RuntimeError(f"Gate 62a Node {i} missing GATE62A_NODE_CLEAN_EXIT:\n{full_logs[i]}")
        m_lp = re.search(r"live_pages=(\d+)", full_logs[i])
        if not m_lp:
            raise RuntimeError(f"Gate 62a Node {i} missing live_pages:\n{full_logs[i]}")
        lp = int(m_lp.group(1))
        live_list.append(lp)
        if lp != 60:
            raise RuntimeError(f"Gate 62a Node {i} leaked frames: live_pages={lp} (expected 60)\n{full_logs[i]}")

    for marker in ("GATE62A_RING0_FENCING_PASS", "GATE62A_QUOTA_RBAC_PASS", "GATE62A_ALLOW_FROM_PASS", "GATE62A_INGRESS_PASS", "GATE62A_PROBE_PASS"):
        if marker not in full_logs[0]:
            raise RuntimeError(f"Gate 62a Node 0 missing {marker}:\n{full_logs[0]}")
    auth_syslog = check_syslog(sw, full_logs[0], "AUTH_REJECT", "Gate 62a")
    check_vip_crossed(sw, full_logs[0], "Gate 62a")

    for i, img in enumerate(ext4_imgs):
        fsck_res = e2e.run_checked(["e2fsck", "-fn", str(img)])
        print(f"  [Gate 62a node{i} e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))

    print(
        f"  PASS Gate 62a (Multi-Team Enclaves + Ring-0 Team Fencing + Encrypted Secrets + Scoped DNS): "
        f"lexwire9445={sw.lexwire_udp_9445}, auth_rejects={len(auth_syslog)}, "
        f"live_pages={live_list}, elapsed={elapsed:.2f}s"
    )


def _find_host_node_bin() -> tuple[Path, str]:
    node_path: Path | None = None
    mise_bin = shutil.which("mise") or str(Path.home() / ".local" / "bin" / "mise")
    if mise_bin and Path(mise_bin).exists():
        res = subprocess.run([mise_bin, "which", "node"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        if res.returncode == 0 and res.stdout.strip():
            cand = Path(res.stdout.strip()).resolve()
            if cand.exists():
                node_path = cand
    if node_path is None:
        wn = shutil.which("node")
        if wn and Path(wn).resolve().exists():
            node_path = Path(wn).resolve()
    if node_path is None:
        raise RuntimeError("Could not locate host Node.js binary")
    ver = e2e.run_checked([str(node_path), "--version"]).stdout.strip()
    if not ver.startswith("v26."):
        raise RuntimeError(f"Expected Node.js v26.x, found {ver!r}")
    return node_path, ver


def test_gate62b_lexctl_polyglot_teams(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 62b] Live 3-VM LexPlex Polyglot Teams via lexctl + lexrun (PostgreSQL 18.7 + Go 1.27 + Node.js 26.14 + SHARE_RO)...")
    g62b_dir = tmpdir / "gate62b_lexplex"
    bins_dir = g62b_dir / "bins"
    bins_dir.mkdir(parents=True, exist_ok=True)
    lexplex_bin, probe_bin = compile_lexplex_bins(bins_dir)

    lexctl_bin = e2e._compile_cached_lxl_bin(
        e2e.REPO_ROOT / "lexell" / "cmd" / "lexctl.lxl",
        "lexctl",
        bins_dir / "lexctl",
        [e2e.REPO_ROOT / "lexell" / "cmd" / "lexctl.lxl", e2e.REPO_ROOT / "lexell" / "lib" / "crypto_hybrid.lxl",
         *(e2e.KERNEL_POC / "user" / f for f in ("lexplex_session.lxl", "lexplex_record.lxl", "lexmesh.lxl")), e2e.LXLC],
    )
    lexrun_bin = e2e._compile_cached_lxl_bin(
        e2e.REPO_ROOT / "lexell" / "cmd" / "lexrun.lxl",
        "lexrun",
        bins_dir / "lexrun",
        [e2e.REPO_ROOT / "lexell" / "cmd" / "lexrun.lxl", e2e.REPO_ROOT / "lexell" / "lib" / "lexkernel.lxl", e2e.LXLC],
    )
    bb_bin = e2e._compile_cached_lxl_bin(
        e2e.REPO_ROOT / "lexell" / "busybox" / "busybox.lxl",
        "lexell_busybox",
        bins_dir / "lexell_busybox",
        [e2e.REPO_ROOT / "lexell" / "busybox" / "busybox.lxl", e2e.LXLC],
    )

    init_elf = g62b_dir / "gate47_init.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "gate47_init.c"),
        "-o", str(init_elf),
    ])

    go_bin = os.environ.get("GO") or "/usr/bin/go"
    pg_bins = [Path("/usr/bin/initdb"), Path("/usr/bin/postgres"), Path("/usr/bin/psql")]
    for b in pg_bins + [Path(go_bin)]:
        if not b.exists():
            raise RuntimeError(f"Missing required host toolchain/binary: {b}")
    node_bin, node_ver = _find_host_node_bin()

    # Build app artifacts
    apps_dir = g62b_dir / "apps"

    # 1) PostgreSQL 18.7 rootfs (payments/ledger-db on Node 1)
    pg_rootfs = apps_dir / "ledger_db"
    (pg_rootfs / "usr" / "bin").mkdir(parents=True, exist_ok=True)
    (pg_rootfs / "usr" / "lib").mkdir(parents=True, exist_ok=True)
    (pg_rootfs / "usr" / "share").mkdir(parents=True, exist_ok=True)
    (pg_rootfs / "lib64").mkdir(parents=True, exist_ok=True)
    (pg_rootfs / "bin").mkdir(parents=True, exist_ok=True)
    (pg_rootfs / "etc").mkdir(parents=True, exist_ok=True)
    for b in pg_bins:
        dst = pg_rootfs / "usr" / "bin" / b.name
        shutil.copy2(b, dst)
        os.chmod(dst, 0o755)
    shutil.copy2(bb_bin, pg_rootfs / "bin" / "sh")
    os.chmod(pg_rootfs / "bin" / "sh", 0o755)
    shutil.copytree(Path("/usr/share/postgresql"), pg_rootfs / "usr" / "share" / "postgresql", symlinks=False)
    pg_lib_dir = pg_rootfs / "usr" / "lib" / "postgresql"
    pg_lib_dir.mkdir(parents=True, exist_ok=True)
    for so_path in Path("/usr/lib/postgresql").glob("*.so"):
        shutil.copy2(so_path, pg_lib_dir / so_path.name)
        os.chmod(pg_lib_dir / so_path.name, 0o755)
    pg_libs = e2e.collect_host_ldd_libs(pg_bins + [bb_bin])
    for arcname, real_path in sorted(pg_libs.items()):
        dst = pg_rootfs / ("usr/lib/ld-linux-x86-64.so.2" if arcname.endswith("ld-linux-x86-64.so.2") else arcname)
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(real_path, dst)
        os.chmod(dst, 0o755)
        if not arcname.startswith("usr/") and not (pg_rootfs / "usr" / "lib" / real_path.name).exists():
            shutil.copy2(real_path, pg_rootfs / "usr" / "lib" / real_path.name)
            os.chmod(pg_rootfs / "usr" / "lib" / real_path.name, 0o755)
    os.symlink("../usr/lib/ld-linux-x86-64.so.2", pg_rootfs / "lib64" / "ld-linux-x86-64.so.2")
    (pg_rootfs / "etc" / "passwd").write_text(
        "root:x:0:0:root:/root:/bin/sh\n"
        "postgres:x:20001:20001:PostgreSQL:/tmp/pgdata:/bin/sh\n"
        "pg2:x:20002:20002:PostgreSQL:/tmp/pgdata:/bin/sh\n"
        "pg3:x:20003:20003:PostgreSQL:/tmp/pgdata:/bin/sh\n"
    )
    (pg_rootfs / "etc" / "group").write_text(
        "root:x:0:\npostgres:x:20001:\npg2:x:20002:\npg3:x:20003:\n"
    )
    pg_wrapper_c = r"""
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static char *const PG_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "USER=postgres",
    "LOGNAME=postgres",
    "LD_LIBRARY_PATH=/lib:/usr/lib",
    "LANG=C",
    "LC_ALL=C",
    "TZ=UTC",
    NULL
};

static int run_wait(char *const argv[]) {
    pid_t p = fork();
    if (p < 0) return -1;
    if (p == 0) {
        execve(argv[0], argv, PG_ENVP);
        _exit(127);
    }
    int st = 0;
    if (waitpid(p, &st, 0) != p || !WIFEXITED(st)) return -1;
    return WEXITSTATUS(st);
}

static volatile pid_t g_pg = -1;
static void fwd_sig(int sig) { if (g_pg > 0) kill(g_pg, sig); }

int main(int argc, char **argv) {
    const char enter_msg[] = "[pg_wrapper] enter main\n";
    (void)write(2, enter_msg, sizeof(enter_msg) - 1);
    if (argc > 1 && strcmp(argv[1], "--stop") == 0) {
        FILE *pf = fopen("/tmp/pgdata/postmaster.pid", "r");
        if (pf) {
            long pid = 0;
            if (fscanf(pf, "%ld", &pid) == 1 && pid > 1) {
                kill((pid_t)pid, SIGTERM);
                for (int i = 0; i < 60; i++) {
                    if (kill((pid_t)pid, 0) != 0) break;
                    usleep(50000);
                }
            }
            fclose(pf);
        }
        printf("PG_STOP_OK\n");
        return 0;
    }
    if (argc > 1 && strcmp(argv[1], "--diag") == 0) {
        struct stat st;
        printf("PG_DIAG uid=%u tmp_pgdata=%d tmp_pgsock=%d\n",
               (unsigned)getuid(), stat("/tmp/pgdata", &st), stat("/tmp/pgsock", &st));
        return 0;
    }
    setvbuf(stdout, NULL, _IONBF, 0);
    setvbuf(stderr, NULL, _IONBF, 0);
    printf("[pg_wrapper] uid=%u start\n", (unsigned)getuid());
    mkdir("/tmp/pgsock", 0755);
    char *const init_argv[] = {
        "/usr/bin/initdb", "-N", "-D", "/tmp/pgdata", "--no-locale", "--encoding=UTF8", "-A", "trust", "-U", "postgres", NULL
    };
    int irc = run_wait(init_argv);
    printf("[pg_wrapper] initdb rc=%d\n", irc);
    if (irc != 0) { fprintf(stderr, "initdb failed rc=%d\n", irc); return 1; }
    FILE *hf = fopen("/tmp/pgdata/pg_hba.conf", "a");
    if (hf) { fprintf(hf, "host all all 0.0.0.0/0 trust\n"); fclose(hf); }

    signal(SIGTERM, fwd_sig);
    signal(SIGINT, fwd_sig);
    pid_t pg = fork();
    if (pg < 0) return 2;
    if (pg == 0) {
        char *const pg_argv[] = {
            "/usr/bin/postgres",
            "-D", "/tmp/pgdata",
            "-h", "0.0.0.0",
            "-p", "15432",
            "-c", "unix_socket_directories=",
            "-c", "shared_buffers=4MB",
            "-c", "max_connections=16",
            "-c", "dynamic_shared_memory_type=mmap",
            "-c", "io_method=sync",
            "-c", "autovacuum=off",
            "-c", "max_wal_size=64MB",
            "-c", "min_wal_size=32MB",
            NULL
        };
        execve("/usr/bin/postgres", pg_argv, PG_ENVP);
        _exit(127);
    }
    g_pg = pg;
    printf("[pg_wrapper] postgres spawned pid=%d\n", (int)pg);
    int ready = 0;
    for (int i = 0; i < 150; i++) {
        int wst = 0;
        if (waitpid(pg, &wst, WNOHANG) == pg) { fprintf(stderr, "postgres died st=0x%x\n", wst); return 3; }
        char *const qv[] = {
            "/usr/bin/psql", "-h", "ledger-db.payments.lex", "-p", "5432", "-U", "postgres", "-d", "postgres",
            "-At", "-c", "SELECT 1;", NULL
        };
        if (run_wait(qv) == 0) { ready = 1; break; }
        usleep(100000);
    }
    if (!ready) { fprintf(stderr, "postgres readiness timeout\n"); kill(pg, SIGKILL); return 4; }

    char *const seed_argv[] = {
        "/usr/bin/psql", "-h", "ledger-db.payments.lex", "-p", "5432", "-U", "postgres", "-d", "postgres", "-c",
        "CREATE TABLE IF NOT EXISTS accounts (id INT PRIMARY KEY, owner TEXT, balance INT);"
        "INSERT INTO accounts VALUES (1,'alice',800),(2,'bob',700) ON CONFLICT DO NOTHING;",
        NULL
    };
    if (run_wait(seed_argv) != 0) { fprintf(stderr, "postgres seed SQL failed\n"); return 5; }
    printf("PG18_LEDGER_DB_READY\n");
    int fst = 0;
    waitpid(pg, &fst, 0);
    return 0;
}
"""
    (g62b_dir / "pg_wrapper.c").write_text(pg_wrapper_c)
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
        str(g62b_dir / "pg_wrapper.c"), "-o", str(pg_rootfs / "bin" / "app"),
    ])
    os.chmod(pg_rootfs / "bin" / "app", 0o755)

    # 2) Go 1.27 authorizer rootfs (payments/authorizer on Node 1, CGO_ENABLED=0)
    go_src_dir = g62b_dir / "go_authorizer_src"
    go_src_dir.mkdir(parents=True, exist_ok=True)
    (go_src_dir / "go.mod").write_text("module lexplex/authorizer\n\ngo 1.27\n")
    (go_src_dir / "main.go").write_text(r"""package main

import (
	"bytes"
	"context"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"runtime"
	"strings"
	"time"
)

func pgStartup(user, db string) []byte {
	var body bytes.Buffer
	binary.Write(&body, binary.BigEndian, uint32(196608))
	body.WriteString("user\x00" + user + "\x00database\x00" + db + "\x00\x00")
	pkt := make([]byte, 4+body.Len())
	binary.BigEndian.PutUint32(pkt[0:4], uint32(len(pkt)))
	copy(pkt[4:], body.Bytes())
	return pkt
}

func pgSimpleQuery(sql string) []byte {
	pkt := make([]byte, 1+4+len(sql)+1)
	pkt[0] = 'Q'
	binary.BigEndian.PutUint32(pkt[1:5], uint32(4+len(sql)+1))
	copy(pkt[5:], sql)
	pkt[len(pkt)-1] = 0
	return pkt
}

func queryPostgresRows(addr, sql string) ([]string, error) {
	dialCtx, cancel := context.WithTimeout(context.Background(), 1200*time.Millisecond)
	conn, err := (&net.Dialer{}).DialContext(dialCtx, "tcp4", addr)
	cancel()
	if err != nil {
		return nil, err
	}
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(2 * time.Second))
	if _, err := conn.Write(pgStartup("postgres", "postgres")); err != nil {
		return nil, fmt.Errorf("startup-write: %w", err)
	}
	hdr := make([]byte, 5)
	for {
		if _, err := io.ReadFull(conn, hdr); err != nil {
			return nil, fmt.Errorf("startup-read: %w", err)
		}
		t := hdr[0]
		ln := int(binary.BigEndian.Uint32(hdr[1:5])) - 4
		if ln > 0 {
			buf := make([]byte, ln)
			if _, err := io.ReadFull(conn, buf); err != nil {
				return nil, fmt.Errorf("startup-body(%c,%d): %w", t, ln, err)
			}
			if t == 'E' {
				return nil, fmt.Errorf("pg error: %s", string(buf))
			}
		}
		if t == 'Z' {
			break
		}
	}
	if _, err := conn.Write(pgSimpleQuery(sql)); err != nil {
		return nil, err
	}
	var rows []string
	for {
		if _, err := io.ReadFull(conn, hdr); err != nil {
			return nil, err
		}
		t := hdr[0]
		ln := int(binary.BigEndian.Uint32(hdr[1:5])) - 4
		buf := make([]byte, ln)
		if ln > 0 {
			if _, err := io.ReadFull(conn, buf); err != nil {
				return nil, err
			}
		}
		if t == 'D' && len(buf) >= 2 {
			ncols := int(binary.BigEndian.Uint16(buf[0:2]))
			pos := 2
			var cols []string
			for i := 0; i < ncols && pos+4 <= len(buf); i++ {
				clen := int(int32(binary.BigEndian.Uint32(buf[pos : pos+4])))
				pos += 4
				if clen < 0 {
					cols = append(cols, "NULL")
				} else if pos+clen <= len(buf) {
					cols = append(cols, string(buf[pos:pos+clen]))
					pos += clen
				}
			}
			rows = append(rows, strings.Join(cols, ":"))
		} else if t == 'E' {
			return nil, fmt.Errorf("pg query error: %s", string(buf))
		} else if t == 'Z' {
			break
		}
	}
	return rows, nil
}

func readSecret() string {
	b, err := os.ReadFile("/run/team-secrets/LEDGER_TOKEN")
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(b))
}

func main() {
	if len(os.Args) > 1 && os.Args[1] == "--whoami" {
		fmt.Printf("EXEC_OK uid=%d secret=%s\n", os.Getuid(), readSecret())
		return
	}
	if len(os.Args) > 1 && os.Args[1] == "--stop" {
		_ = os.WriteFile("/tmp/auth.stop", []byte("1"), 0644)
		for i := 0; i < 80; i++ {
			if _, err := os.Stat("/tmp/auth.done"); err == nil {
				break
			}
			time.Sleep(25 * time.Millisecond)
		}
		time.Sleep(100 * time.Millisecond)
		fmt.Println("AUTH_STOP_OK")
		return
	}
	runtime.GOMAXPROCS(1)
	_ = os.Remove("/tmp/auth.stop")
	_ = os.Remove("/tmp/auth.done")
	mux := http.NewServeMux()
	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(200)
		_, _ = w.Write([]byte("AUTHORIZER_OK\n"))
	})
	mux.HandleFunc("/authorize", func(w http.ResponseWriter, r *http.Request) {
		rows, err := queryPostgresRows("ledger-db.payments.lex:5432", "SELECT id, owner, balance FROM accounts ORDER BY id;")
		if err != nil {
			fmt.Println("authorize pg err:", err)
			http.Error(w, err.Error(), 503)
			return
		}
		tok := readSecret()
		resp := map[string]any{
			"ok":            true,
			"pg_version":    "postgres-18.7",
			"secret_loaded": tok != "",
			"secret":        tok,
			"rows":          rows,
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(resp)
	})
	ln, err := net.Listen("tcp4", "0.0.0.0:18080")
	if err != nil {
		fmt.Println("listen err:", err)
		os.Exit(1)
	}
	srv := &http.Server{Handler: mux}
	shutdownDone := make(chan struct{})
	go func() {
		for {
			if _, err := os.Stat("/tmp/auth.stop"); err == nil {
				ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
				_ = srv.Shutdown(ctx)
				cancel()
				close(shutdownDone)
				return
			}
			time.Sleep(25 * time.Millisecond)
		}
	}()
	fmt.Println("GO127_AUTHORIZER_READY")
	go func() {
		for i := 0; i < 200; i++ {
			rows, err := queryPostgresRows("ledger-db.payments.lex:5432", "SELECT id, owner, balance FROM accounts ORDER BY id;")
			if err == nil && len(rows) >= 2 {
				fmt.Printf("GO127_PG18_CONNECTED secret=%s rows=%s\n", readSecret(), strings.Join(rows, ","))
				return
			}
			if i%10 == 0 && err != nil {
				fmt.Println("pg_probe_wait:", err)
			}
			time.Sleep(150 * time.Millisecond)
		}
	}()
	if err := srv.Serve(ln); err != nil && err != http.ErrServerClosed {
		fmt.Println("serve err:", err)
		os.Exit(1)
	}
	select {
	case <-shutdownDone:
	case <-time.After(1 * time.Second):
	}
	_ = os.WriteFile("/tmp/auth.done", []byte("1"), 0644)
}
""")
    auth_rootfs = apps_dir / "authorizer"
    (auth_rootfs / "bin").mkdir(parents=True, exist_ok=True)
    e2e.run_checked(
        [go_bin, "build", "-o", str(auth_rootfs / "bin" / "app"), "."],
        cwd=go_src_dir,
        env={"CGO_ENABLED": "0", "GOOS": "linux", "GOARCH": "amd64", "HOME": str(g62b_dir), "GOPATH": str(g62b_dir / "gopath")},
    )
    os.chmod(auth_rootfs / "bin" / "app", 0o755)

    # 3) Node.js 26.14 checkout-web rootfs (checkout/checkout-web on Node 2)
    node_rootfs = apps_dir / "checkout_web"
    (node_rootfs / "usr" / "bin").mkdir(parents=True, exist_ok=True)
    (node_rootfs / "usr" / "lib").mkdir(parents=True, exist_ok=True)
    (node_rootfs / "lib64").mkdir(parents=True, exist_ok=True)
    (node_rootfs / "bin").mkdir(parents=True, exist_ok=True)
    (node_rootfs / "etc").mkdir(parents=True, exist_ok=True)
    shutil.copy2(node_bin, node_rootfs / "usr" / "bin" / "node")
    os.chmod(node_rootfs / "usr" / "bin" / "node", 0o755)
    node_libs = e2e.collect_host_ldd_libs([node_bin])
    for arcname, real_path in sorted(node_libs.items()):
        dst = node_rootfs / ("usr/lib/ld-linux-x86-64.so.2" if arcname.endswith("ld-linux-x86-64.so.2") else arcname)
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(real_path, dst)
        os.chmod(dst, 0o755)
        if not arcname.startswith("usr/") and not (node_rootfs / "usr" / "lib" / real_path.name).exists():
            shutil.copy2(real_path, node_rootfs / "usr" / "lib" / real_path.name)
            os.chmod(node_rootfs / "usr" / "lib" / real_path.name, 0o755)
    os.symlink("../usr/lib/ld-linux-x86-64.so.2", node_rootfs / "lib64" / "ld-linux-x86-64.so.2")
    (node_rootfs / "etc" / "passwd").write_text("root:x:0:0:root:/root:/bin/sh\ncheckout:x:21001:21001:checkout:/tmp:/bin/sh\n")
    (node_rootfs / "etc" / "group").write_text("root:x:0:\ncheckout:x:21001:\n")
    (node_rootfs / "server.js").write_text(r"""const fs = require('fs');
const http = require('http');
const net = require('net');

function httpGetText(url) {
  return new Promise((resolve, reject) => {
    const req = http.get(url, { timeout: 3000 }, (res) => {
      let data = '';
      res.on('data', (c) => { data += c; });
      res.on('end', () => resolve({ status: res.statusCode, body: data }));
    });
    req.on('error', reject);
    req.on('timeout', () => req.destroy(new Error('TIMEOUT')));
  });
}

function tryDirectDb() {
  return new Promise((resolve) => {
    const sock = net.createConnection({ host: 'ledger-db.payments.lex', port: 5432 });
    let done = false;
    const finish = (errCode) => {
      if (done) return;
      done = true;
      sock.destroy();
      resolve(errCode);
    };
    sock.setTimeout(2000, () => finish('TIMEOUT'));
    sock.on('error', (err) => finish(err.code || err.message || 'ERR'));
    sock.on('connect', () => finish('CONNECTED_UNEXPECTED'));
  });
}

let cachedResult = { ok: false };

async function probeOnce() {
  const secretIsolated = !fs.existsSync('/run/team-secrets/LEDGER_TOKEN');
  try {
    const authRes = await httpGetText('http://authorizer.payments.lex:8080/authorize');
    const authJson = JSON.parse(authRes.body);
    const dbErr = await tryDirectDb();
    const ok = (authRes.status === 200 && authJson.ok === true &&
                Array.isArray(authJson.rows) && authJson.rows.includes('1:alice:800') &&
                dbErr === 'EACCES' && secretIsolated);
    cachedResult = {
      ok,
      node_ver: process.version,
      uid: process.getuid(),
      auth_http: authRes.status,
      pg_rows: authJson.rows,
      direct_db_err: dbErr,
      secret_isolated: secretIsolated
    };
    if (ok) {
      fs.writeSync(1, 'NODE26_CHECKOUT_WEB_READY ' + JSON.stringify(cachedResult) + '\n');
    }
    return ok;
  } catch (e) {
    cachedResult = { ok: false, error: String(e), stack: String(e && e.stack ? e.stack : ''), secret_isolated: secretIsolated };
    return false;
  }
}

const srv = http.createServer(async (req, res) => {
  if (!cachedResult.ok) {
    await probeOnce();
  }
  const body = JSON.stringify(cachedResult) + '\n';
  res.writeHead(200, { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(body) });
  res.end(body);
});

const resolvTxt = fs.existsSync('/etc/resolv.conf') ? fs.readFileSync('/etc/resolv.conf', 'utf8') : '';
const mNs = resolvTxt.match(/nameserver\s+(\S+)/);
const bindHost = mNs ? mNs[1] : '0.0.0.0';

process.on('SIGTERM', () => {
  srv.close(() => process.exit(0));
  setTimeout(() => process.exit(0), 200);
});

srv.listen(18082, bindHost, async () => {
  fs.writeSync(1, 'NODE26_CHECKOUT_WEB_LISTENING host=' + bindHost + ' port=18082 ver=' + process.version + '\n');
  for (let i = 0; i < 60; i++) {
    if (await probeOnce()) break;
    await new Promise((r) => setTimeout(r, 250));
  }
});
""")
    os.chmod(node_rootfs / "server.js", 0o644)
    node_wrapper_c = r"""
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
static char *const NODE_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/lib:/lib64:/usr/lib",
    "UV_THREADPOOL_SIZE=1",
    "TZ=UTC",
    NULL
};
int main(int argc, char **argv) {
    if (argc > 1 && strcmp(argv[1], "--stop") == 0) {
        FILE *f = fopen("/tmp/node.pid", "r");
        if (f) {
            long cpid = 0, wpid = 0;
            if (fscanf(f, "%ld %ld", &cpid, &wpid) >= 1) {
                if (cpid > 1) {
                    kill((pid_t)cpid, SIGTERM);
                    for (int i = 0; i < 60; i++) {
                        if (kill((pid_t)cpid, 0) != 0) break;
                        usleep(30000);
                    }
                }
                if (wpid > 1) {
                    for (int i = 0; i < 30; i++) {
                        if (kill((pid_t)wpid, 0) != 0) break;
                        usleep(20000);
                    }
                }
            }
            fclose(f);
        }
        printf("NODE_STOP_OK\n");
        return 0;
    }
    int orig_out = dup(1);
    int in_fd = open("/tmp/node.in", O_CREAT | O_RDWR | O_TRUNC, 0644);
    int log_fd = open("/tmp/node.out", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    pid_t pid = fork();
    if (pid < 0) { perror("fork"); return 126; }
    if (pid == 0) {
        if (in_fd >= 0) { dup2(in_fd, 0); close(in_fd); }
        if (log_fd >= 0) { dup2(log_fd, 1); dup2(log_fd, 2); close(log_fd); }
        if (orig_out > 2) close(orig_out);
        char *const nargv[] = { "/usr/bin/node", "/server.js", NULL };
        execve("/usr/bin/node", nargv, NODE_ENVP);
        perror("execve node");
        _exit(127);
    }
    {
        FILE *pf = fopen("/tmp/node.pid", "w");
        if (pf) { fprintf(pf, "%ld %ld\n", (long)pid, (long)getpid()); fclose(pf); }
    }
    if (in_fd >= 0) close(in_fd);
    if (log_fd >= 0) close(log_fd);
    int rfd = open("/tmp/node.out", O_RDONLY);
    char buf[2048];
    int st = 0;
    while (1) {
        if (rfd >= 0) {
            ssize_t n;
            while ((n = read(rfd, buf, sizeof(buf))) > 0) {
                (void)write(orig_out, buf, (size_t)n);
            }
        }
        pid_t w = waitpid(pid, &st, WNOHANG);
        if (w == pid) {
            if (rfd >= 0) {
                ssize_t n;
                while ((n = read(rfd, buf, sizeof(buf))) > 0) {
                    (void)write(orig_out, buf, (size_t)n);
                }
                close(rfd);
            }
            return WIFEXITED(st) ? WEXITSTATUS(st) : 128;
        }
        usleep(10000);
    }
}
"""
    (g62b_dir / "node_wrapper.c").write_text(node_wrapper_c)
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
        str(g62b_dir / "node_wrapper.c"), "-o", str(node_rootfs / "bin" / "app"),
    ])
    os.chmod(node_rootfs / "bin" / "app", 0o755)

    # 4) Shared dynamic worker rootfs for cross-team LexCAS SHARE_RO verification
    ro_rootfs = apps_dir / "ro_worker"
    (ro_rootfs / "bin").mkdir(parents=True, exist_ok=True)
    (ro_rootfs / "usr" / "lib").mkdir(parents=True, exist_ok=True)
    (ro_rootfs / "lib64").mkdir(parents=True, exist_ok=True)
    ro_worker_c = r"""
#include <arpa/inet.h>
#include <math.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>
static void read_bind_ip(char *out, size_t cap) {
    out[0] = '\0';
    FILE *f = fopen("/etc/resolv.conf", "r");
    if (!f) return;
    char line[128];
    while (fgets(line, sizeof(line), f)) {
        if (strncmp(line, "nameserver ", 11) == 0) {
            char *p = line + 11;
            size_t i = 0;
            while (p[i] && p[i] != '\n' && p[i] != '\r' && p[i] != ' ' && i + 1 < cap) {
                out[i] = p[i];
                i++;
            }
            out[i] = '\0';
            break;
        }
    }
    fclose(f);
}
int main(int argc, char **argv) {
    int port = (argc > 1) ? atoi(argv[1]) : 18101;
    volatile double x = 144.0, z = 0.0;
    long v = llround(sqrt(x) + cos(z));
    char bind_ip[64];
    read_bind_ip(bind_ip, sizeof(bind_ip));
    int srv = socket(AF_INET, SOCK_STREAM, 0);
    if (srv < 0) return 2;
    int one = 1;
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in a;
    memset(&a, 0, sizeof(a));
    a.sin_family = AF_INET;
    a.sin_addr.s_addr = (bind_ip[0] != '\0') ? inet_addr(bind_ip) : htonl(INADDR_ANY);
    a.sin_port = htons((uint16_t)port);
    if (bind(srv, (struct sockaddr *)&a, sizeof(a)) != 0) return 3;
    if (listen(srv, 16) != 0) return 4;
    char body[64];
    int bl = snprintf(body, sizeof(body), "RO_WORKER_OK pid=%d v=%ld\n", (int)getpid(), v);
    char resp[256];
    int rl = snprintf(resp, sizeof(resp),
        "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s",
        bl, body);
    while (1) {
        int c = accept(srv, NULL, NULL);
        if (c < 0) continue;
        char q[128]; (void)read(c, q, sizeof(q));
        (void)write(c, resp, (size_t)rl);
        close(c);
    }
    return 0;
}
"""
    (g62b_dir / "ro_worker.c").write_text(ro_worker_c)
    ro_bin = ro_rootfs / "bin" / "app"
    e2e.run_checked(["gcc", "-O2", "-Wall", "-Wextra", str(g62b_dir / "ro_worker.c"), "-lm", "-o", str(ro_bin)])
    os.chmod(ro_bin, 0o755)
    ro_libs = e2e.collect_host_ldd_libs([ro_bin])
    for arcname, real_path in sorted(ro_libs.items()):
        dst = ro_rootfs / ("usr/lib/ld-linux-x86-64.so.2" if arcname.endswith("ld-linux-x86-64.so.2") else arcname)
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(real_path, dst)
        os.chmod(dst, 0o755)
    os.symlink("../usr/lib/ld-linux-x86-64.so.2", ro_rootfs / "lib64" / "ld-linux-x86-64.so.2")

    # Pre-seed ONLY heavy unmodified base runtime chunks (usr/bin/node, usr/bin/postgres, etc.) into /var/lexcas/chunks
    # while leaving app wrappers, Go server, server.js, /etc/* un-seeded so lexctl up uploads genuine delta chunks!
    base_runtime_dir = g62b_dir / "base_runtime_seed"
    base_runtime_dir.mkdir(parents=True, exist_ok=True)
    for src_sub in [pg_rootfs / "usr", node_rootfs / "usr", ro_rootfs / "usr"]:
        shutil.copytree(src_sub, base_runtime_dir / "usr", dirs_exist_ok=True, symlinks=False)
    for src_sub in [pg_rootfs / "lib", node_rootfs / "lib", ro_rootfs / "lib"]:
        if src_sub.exists():
            shutil.copytree(src_sub, base_runtime_dir / "lib", dirs_exist_ok=True, symlinks=False)
    seed_cas_dir = g62b_dir / "seed_cas"
    lexpack = e2e.KERNEL_POC / "tools" / "lexpack.py"
    e2e.run_checked(["python3", str(lexpack), "pack", str(base_runtime_dir), str(seed_cas_dir), "--hash-alg", "sha384"])

    # Cluster config & keys via lexctl admin keygen!
    conf_dir = g62b_dir / "confs"
    e2e.run_checked([str(lexctl_bin), "admin", "keygen", "--profile", "hybrid-pqc", "--nodes", "3", "--base-ip", "10.42.0.11", "--out", str(conf_dir)])
    clear_allowed(conf_dir)

    # Prepare Node 0 /mnt/g62b YAML specs + apps
    node0_fs = g62b_dir / "node0_fs"
    g62b_mnt = node0_fs / "g62b"
    g62b_mnt.mkdir(parents=True, exist_ok=True)
    shutil.copytree(apps_dir, g62b_mnt / "apps", symlinks=True)

    (g62b_mnt / "payments_grant.yaml").write_text(
        "team: payments\n"
        "team_id: 1\n"
        "pub_key_file: /mnt/g62b/keys/payments.pub\n"
        "max_memory: 384M\n"
        "max_replicas: 8\n"
        "max_tasks: 32\n"
        "max_qos: latency-sla\n"
        "uid_base: 20000\n"
        "allowed_ingress_ports: [8080]\n"
    )
    (g62b_mnt / "checkout_grant.yaml").write_text(
        "team: checkout\n"
        "team_id: 2\n"
        "pub_key_file: /mnt/g62b/keys/checkout.pub\n"
        "max_memory: 512M\n"
        "max_replicas: 8\n"
        "max_tasks: 32\n"
        "max_qos: latency-sla\n"
        "uid_base: 21000\n"
        "allowed_ingress_ports: [8082]\n"
        "allowed_cross_team_egress: [authorizer.payments.lex]\n"
    )
    (g62b_mnt / "payments_lex.yaml").write_text(
        "team: payments\n"
        "services:\n"
        "  - service: ledger-db\n"
        "    rootfs: /mnt/g62b/apps/ledger_db\n"
        "    entry: /bin/app\n"
        "    target_node: 1\n"
        "    port: 5432\n"
        "    target_port: 15432\n"
        "    qos: latency-sla\n"
        "    memory: 128M\n"
        "    visibility: private\n"
        "  - service: authorizer\n"
        "    rootfs: /mnt/g62b/apps/authorizer\n"
        "    entry: /bin/app\n"
        "    target_node: 1\n"
        "    port: 8080\n"
        "    target_port: 18080\n"
        "    qos: latency-sla\n"
        "    memory: 128M\n"
        "    visibility:\n"
        "      - checkout\n"
    )
    (g62b_mnt / "checkout_lex.yaml").write_text(
        "team: checkout\n"
        "service: checkout-web\n"
        "rootfs: /mnt/g62b/apps/checkout_web\n"
        "entry: /bin/app\n"
        "target_node: 2\n"
        "port: 8082\n"
        "target_port: 18082\n"
        "qos: latency-sla\n"
        "memory: 256M\n"
        "visibility: private\n"
    )
    (g62b_mnt / "neg_qos_critical.yaml").write_text(
        "team: checkout\nservice: bad-qos\nrootfs: /mnt/g62b/apps/ro_worker\nentry: /bin/app\ntarget_node: 1\nqos: critical\nmemory: 32M\n"
    )
    (g62b_mnt / "neg_quota_mem.yaml").write_text(
        "team: checkout\nservice: bad-mem\nrootfs: /mnt/g62b/apps/ro_worker\nentry: /bin/app\ntarget_node: 1\nqos: latency-sla\nmemory: 1024M\n"
    )
    (g62b_mnt / "neg_cross_deploy.yaml").write_text(
        "service: payments/hijack\nrootfs: /mnt/g62b/apps/ro_worker\nentry: /bin/app\ntarget_node: 1\nqos: latency-sla\nmemory: 32M\n"
    )
    (g62b_mnt / "ro_worker_pay.yaml").write_text(
        "team: payments\nservice: ro-pay\nrootfs: /mnt/g62b/apps/ro_worker\nentry: /bin/app\ntarget_node: 1\ntarget_port: 18101\nqos: latency-sla\nmemory: 32M\n"
    )
    (g62b_mnt / "ro_worker_chk.yaml").write_text(
        "team: checkout\nservice: ro-chk\nrootfs: /mnt/g62b/apps/ro_worker\nentry: /bin/app\ntarget_node: 1\ntarget_port: 18110\nreplicas: 4\nqos: latency-sla\nmemory: 32M\n"
    )

    host_libs = e2e.collect_host_ldd_libs([lexplex_bin, probe_bin, lexctl_bin, lexrun_bin, bb_bin])
    sw = L2VirtualSwitch()
    ips = ["10.42.0.11", "10.42.0.12", "10.42.0.13"]
    ext4_imgs: list[Path] = []
    procs: list[subprocess.Popen[bytes]] = []
    logs: list[list[str]] = [[], [], []]

    try:
        for i in range(3):
            ndir = g62b_dir / f"node{i}"
            boot_dir = ndir / "iso_root" / "boot"
            boot_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
            shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")
            shutil.copy2(init_elf, boot_dir / "gate47_init.elf")

            initrd_path = boot_dir / "initrd.tar"
            with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
                e2e.add_tar_bytes(tf, "bin/lexplex", lexplex_bin.read_bytes(), 0o755)
                if i == 0:
                    e2e.add_tar_bytes(tf, "bin/lexplex_probe", probe_bin.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "bin/lexctl", lexctl_bin.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "bin/lexrun", lexrun_bin.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "bin/sh", bb_bin.read_bytes(), 0o755)
                    e2e.add_tar_symlink(tf, "bin/echo", "sh")
                    e2e.add_tar_bytes(tf, "run/secrets/operator_root.seed", (conf_dir / "operator_root.seed").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/lexplex.conf", (conf_dir / f"node{i}.conf").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/operator_root.pub", (conf_dir / "operator_root.pub").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "run/secrets/node_seed.key", (conf_dir / f"node{i}_seed.key").read_bytes(), 0o600)
                e2e.add_tar_bytes(tf, "etc/gate62b", b"1\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
                for arcname, real_path in sorted(host_libs.items()):
                    if arcname.endswith("ld-linux-x86-64.so.2"):
                        e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                        e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
                    else:
                        e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

            (boot_dir / "limine.conf").write_text(
                "timeout: 0\n\n"
                "/LexellKernel\n"
                "    protocol: limine\n"
                "    kernel_path: boot():/boot/kernel.elf\n"
                "    module_path: boot():/boot/lexfsd.elf\n"
                "    module_cmdline: lexfsd\n"
                "    module_path: boot():/boot/gate47_init.elf\n"
                "    module_cmdline: gate47_init\n"
                "    module_path: boot():/boot/initrd.tar\n"
                "    module_cmdline: initrd\n"
            )
            iso_path = ndir / f"node{i}.iso"
            e2e.build_limine_iso(ndir / "iso_root", iso_path)

            ext4_fs = node0_fs if i == 0 else (ndir / f"fs_node{i}")
            (ext4_fs / "var" / "lexcas" / "chunks").mkdir(parents=True, exist_ok=True)
            shutil.copytree(seed_cas_dir / "chunks", ext4_fs / "var" / "lexcas" / "chunks", dirs_exist_ok=True)

            ext4_img = ndir / f"ext4_node{i}.img"
            img_mb = 640 if i == 0 else 512
            with open(ext4_img, "wb") as f:
                f.truncate(img_mb * 1024 * 1024)
            e2e.run_checked([
                "mke2fs", "-q", "-t", "ext4", "-b", "4096", "-N", "49152",
                "-F", "-L", f"lexplex{i}", "-d", str(ext4_fs), str(ext4_img),
            ])
            ext4_imgs.append(ext4_img)

            vm_mem = "1536M" if i == 2 else "768M"
            cfg2_iso = build_config2_iso(ndir, i, ips[i])
            cmd = [
                e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", vm_mem,
                "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
                "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                "-drive", f"file={ext4_img},if=none,id=vda,format=raw",
                "-device", "virtio-blk-pci,drive=vda,num-queues=2,vectors=3,disable-legacy=on",
                "-drive", f"file={cfg2_iso},if=none,id=vdb,format=raw,readonly=on",
                "-device", "virtio-blk-pci,drive=vdb,disable-legacy=on",
                "-netdev", f"socket,id=n0,connect=127.0.0.1:{sw.port}",
                "-device", f"virtio-net-pci,netdev=n0,mac={NODE_MACS[i]},disable-legacy=on",
                "-cdrom", str(iso_path),
            ]
            procs.append(subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT))

        t0 = time.monotonic()

        def reader_thr(idx: int, proc: subprocess.Popen[bytes]) -> None:
            assert proc.stdout is not None
            while True:
                line_b = proc.stdout.readline()
                if not line_b:
                    break
                logs[idx].append(line_b.decode("utf-8", errors="replace").replace("\r", ""))

        thrs = [threading.Thread(target=reader_thr, args=(i, procs[i]), daemon=True) for i in range(3)]
        for t in thrs:
            t.start()

        rcs: list[int] = [-1, -1, -1]
        try:
            deadline = time.monotonic() + 180.0
            for i in range(3):
                rem = max(1.0, deadline - time.monotonic())
                rcs[i] = procs[i].wait(timeout=rem)
                if rcs[i] != 33:
                    raise RuntimeError(f"Gate 62b Node {i} exited with rc={rcs[i]} (expected 33)")
        except Exception as exc:
            for p in procs:
                if p.poll() is None:
                    p.kill()
            for t in thrs:
                t.join(timeout=1.0)
            dump = "\n".join(f"=== Node {i} (rc={procs[i].poll()}) ===\n" + "".join(logs[i]) for i in range(3))
            raise RuntimeError(f"{exc}\n{dump}") from exc
        for t in thrs:
            t.join(timeout=2.0)
        elapsed = time.monotonic() - t0
    finally:
        for p in procs:
            if p.poll() is None:
                p.kill()
        sw.stop()

    full_logs = ["".join(l) for l in logs]
    live_list: list[int] = []
    for i in range(3):
        if "GATE62B_NODE_CLEAN_EXIT" not in full_logs[i]:
            raise RuntimeError(f"Gate 62b Node {i} missing GATE62B_NODE_CLEAN_EXIT:\n{full_logs[i]}")
        m_lp = re.search(r"live_pages=(\d+)", full_logs[i])
        if not m_lp:
            raise RuntimeError(f"Gate 62b Node {i} missing live_pages:\n{full_logs[i]}")
        lp = int(m_lp.group(1))
        live_list.append(lp)
        if lp != 60:
            raise RuntimeError(f"Gate 62b Node {i} leaked frames: live_pages={lp} (expected 60)\n{full_logs[i]}")

    for marker in (
        "GATE62B_LEXRUN_PASS",
        "GATE62B_PAYMENTS_UP",
        "GATE62B_GO_PG18_PASS",
        "GATE62B_CHECKOUT_UP",
        "GATE62B_NODE26_E2E_PASS",
        "GATE62B_UX_CMDS_PASS",
        "GATE62B_RBAC_NEG_PASS",
        "GATE62B_SHARE_RO_PASS",
        "GATE62B_PROBE_PASS",
    ):
        if marker not in full_logs[0]:
            raise RuntimeError(f"Gate 62b Node 0 missing {marker}:\n{full_logs[0]}")
        for ln in full_logs[0].splitlines():
            if marker in ln:
                print(f"  [Gate 62b] {ln}")

    syslog_count = len(check_syslog(sw, full_logs[0], "AUTH_REJECT", "Gate 62b"))
    check_vip_crossed(sw, full_logs[0], "Gate 62b")

    for i, img in enumerate(ext4_imgs):
        fsck_res = e2e.run_checked(["e2fsck", "-fn", str(img)])
        print(f"  [Gate 62b node{i} e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))

    print(
        f"  PASS Gate 62b (Live Multi-Team Polyglot KVM via lexctl + lexrun: PG 18.7 + Go 1.27 + {node_ver} + SHARE_RO): "
        f"lexwire9445={sw.lexwire_udp_9445}, auth_rejects={syslog_count}, "
        f"live_pages={live_list}, elapsed={elapsed:.2f}s"
    )


# ---- Gate 63: sealing between nodes, driven by LexPlex ------------------------

GATE63_OLD = "947e10dd"  # the last commit whose lexplex and kernel do not seal
GATE63_MARK = b"SeCrEt-0123456789"
GATE63_IPS = ["10.42.0.11", "10.42.0.12", "10.42.0.13"]


class Gate63Switch(L2VirtualSwitch):
    """The virtual switch, watching what goes from node to node. `sealed` holds the pairs
    that must not show anything by now; `block_keys` loses what is sent for new keys.
    With `no_http`, lexplex's calls between nodes must not be readable."""

    def __init__(self) -> None:
        self.sealed: set[frozenset[int]] = set()
        self.block_keys = False
        self.no_http = False
        self.no_raft: bytes | None = None   # the MAC of a node that gets no Raft
        self.listless: bytes | None = None  # and of one that may not have its list yet
        self.shown: list[str] = []          # what must not have been seen
        self.clear: dict[frozenset[int], int] = {}
        self.sealed_frames: dict[frozenset[int], int] = {}
        self.key_ids: dict[tuple[int, int], set[bytes]] = {}
        super().__init__()

    def _forward_frame(self, src_sock: socket.socket, frame: bytes) -> None:
        if self._watch(frame):
            super()._forward_frame(src_sock, frame)

    def _watch(self, f: bytes) -> bool:
        macs = [mac_str_to_bytes(m) for m in NODE_MACS[:3]]
        if len(f) < 34 or f[6:12] not in macs:
            return True
        src = macs.index(f[6:12])
        dst = macs.index(f[0:6]) if f[0:6] in macs else None
        if self.no_raft in (f[0:6], f[6:12]) and f[12:14] == b"\x08\x00" and f[23] == 6:
            at = 14 + (f[14] & 15) * 4
            if 9440 in struct.unpack("!HH", f[at:at + 4]):
                return False
        if dst is None:
            if f[0:6] == b"\xff" * 6 and self.sealed and GATE63_MARK in f:
                self.shown.append(f"a service's bytes to everybody from node {src}")
            return True
        pair = frozenset((src, dst))
        marked = any(GATE63_MARK[i:] + GATE63_MARK[:i] in f for i in range(len(GATE63_MARK)))
        if pair in self.sealed and marked:
            at = 14 + (f[14] & 15) * 4
            self.shown.append(f"a service's bytes from node {src} to node {dst}: ethertype {f[12:14].hex()}, protocol {f[23]}, "
                              f"ports {struct.unpack('!HH', f[at:at + 4])}, {len(f)} bytes")
        if f[12:14] != b"\x08\x00" or f[23] not in (6, 17):
            return True
        l4 = f[14 + (f[14] & 15) * 4:]
        sport, dport = struct.unpack("!HH", l4[:4])
        if f[23] == 17 and sport == dport == 9445 and l4[8:11] == b"\x4c\x58\x02":
            self.sealed_frames[pair] = self.sealed_frames.get(pair, 0) + 1
            self.key_ids.setdefault((src, dst), set()).add(bytes(l4[12:16]))
        elif 9440 <= dport <= 9444 or (f[23] == 6 and 9440 <= sport <= 9444):
            if self.block_keys and 9444 in (sport, dport) and f[23] == 6:
                return False
            if self.no_http and f[23] == 6 and 9442 in (sport, dport) and b"HTTP/1.1" in l4:
                self.shown.append(f"an HTTP call in clear from node {src} to node {dst}: ports {sport} {dport}")
        else:
            self.clear[pair] = self.clear.get(pair, 0) + 1
            # A node with no list cannot know to seal: it turns down, in clear, what still
            # comes for connections of before. That carries nothing, and is dropped.
            refusal = f[23] == 6 and l4[13] & 4 and self.listless == f[6:12]
            if pair in self.sealed and not refusal:
                self.shown.append(f"in clear from node {src} to node {dst}: protocol {f[23]}, ports {sport} {dport}"
                                  + (f", flags {l4[13]:#x}" if f[23] == 6 else ""))
        return True


def _gate63_old_build(out: Path) -> tuple[Path, Path]:
    """Kernel and lexplex of the last version that does not seal."""
    tree = out / "old_tree"
    tree.mkdir(parents=True)
    tar = out / "old.tar"
    e2e.run_checked(["git", "-C", str(e2e.REPO_ROOT), "archive", "-o", str(tar), GATE63_OLD, "lexell"])
    e2e.run_checked(["tar", "-xf", str(tar), "-C", str(tree)])
    kdir = out / "old_kernel"
    env = {"BUILD_DIR": str(kdir), "LEXELLC": str(e2e.LXLC), "LXL_LIB": str(tree / "lexell" / "lib")}
    e2e.run_checked(["bash", str(tree / "lexell" / "kernel-poc" / "scripts" / "build_and_run_qemu.sh"), "--link-only"], env=env, timeout=300)
    lexplex = out / "old_lexplex"
    e2e.run_checked([str(e2e.LXLC), str(tree / "lexell" / "kernel-poc" / "user" / "lexplex.lxl"), "-O", "-o", str(lexplex)], env=env, timeout=300)
    return kdir / "iso_root" / "boot" / "kernel.elf", lexplex


def run_gate_63(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 63] 3-VM LexPlex cluster: sealed traffic between nodes, keys and list from LexPlex...")
    t_gate = time.monotonic()
    gate = tmpdir / "gate63_mesh"
    gate.mkdir(parents=True, exist_ok=True)
    lexplex_bin, _ = compile_lexplex_bins(gate / "bins")
    lexctl = e2e._compile_cached_lxl_bin(
        e2e.REPO_ROOT / "lexell" / "cmd" / "lexctl.lxl", "lexctl", gate / "lexctl",
        [e2e.REPO_ROOT / "lexell" / "cmd" / "lexctl.lxl", e2e.REPO_ROOT / "lexell" / "lib" / "crypto_hybrid.lxl",
         *(e2e.KERNEL_POC / "user" / f for f in ("lexplex_session.lxl", "lexplex_record.lxl", "lexmesh.lxl")), e2e.LXLC],
    )
    old_kernel, old_lexplex = _gate63_old_build(gate)
    new_kernel = kbuild / "iso_root" / "boot" / "kernel.elf"
    tools = {}
    for name in ("gate47_init", "gate63_app", "gate63_agent"):
        tools[name] = gate / f"{name}.elf"
        e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror", "-pthread",
                         str(e2e.KERNEL_POC / "userspace" / f"{name}.c"), "-o", str(tools[name])])

    keys = gate / "keys"
    e2e.run_checked([str(lexctl), "admin", "keygen", "--nodes", "3", "--base-ip", GATE63_IPS[0], "--out", str(keys)])
    clear_allowed(keys)
    e2e.run_checked([str(lexctl), "admin", "keygen", "--team", "dev", "--out", str(keys)])

    sw = Gate63Switch()
    old_node = [2]          # emptied when the last old node has been replaced
    socks = [socket.socket() for _ in range(9)]
    for s in socks:
        s.bind(("127.0.0.1", 0))
    fwd = [{g: socks[i * 3 + k].getsockname()[1] for k, g in enumerate((9442, 9443, 7001))} for i in range(3)]
    for s in socks:
        s.close()
    procs: list[subprocess.Popen[bytes] | None] = [None, None, None]
    gateway = None

    def image(i: int, kernel: Path, lexplex: Path) -> None:
        nd = gate / f"node{i}"
        boot = nd / "iso_root" / "boot"
        boot.mkdir(parents=True, exist_ok=True)
        shutil.copy2(kernel, boot / "kernel.elf")
        shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot / "lexfsd.elf")
        shutil.copy2(tools["gate47_init"], boot / "gate47_init.elf")
        libs = e2e.collect_host_ldd_libs([lexplex])
        with tarfile.open(boot / "initrd.tar", "w", format=tarfile.USTAR_FORMAT) as tf:
            def add(name: str, data: bytes, mode: int = 0o644) -> None:
                e2e.add_tar_bytes(tf, name, data, mode)
            add("bin/lexplex", lexplex.read_bytes(), 0o755)
            add("bin/gate_agent", tools["gate63_agent"].read_bytes(), 0o755)
            add("etc/lexplex-dev", b"1\n")
            add("etc/lexplex.conf", (keys / f"node{i}.conf").read_bytes() + b"mesh_rekey_ms=2000\n")
            add("run/secrets/operator_root.pub", (keys / "operator_root.pub").read_bytes())
            add("run/secrets/node_seed.key", (keys / f"node{i}_seed.key").read_bytes(), 0o600)
            add("etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n")
            add("etc/group", b"root:x:0:\n")
            for name, real in sorted(libs.items()):
                if name.endswith("ld-linux-x86-64.so.2"):
                    add("usr/lib/ld-linux-x86-64.so.2", real.read_bytes(), 0o755)
                    e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
                else:
                    add(name, real.read_bytes(), 0o755)
        (boot / "limine.conf").write_text(
            "timeout: 0\n\n/LexellKernel\n    protocol: limine\n    kernel_path: boot():/boot/kernel.elf\n"
            + "".join(f"    module_path: boot():/boot/{f}\n    module_cmdline: {n}\n" for f, n in
                      [("lexfsd.elf", "lexfsd"), ("gate47_init.elf", "gate47_init"), ("initrd.tar", "initrd")]))
        e2e.build_limine_iso(nd / "iso_root", nd / "boot.iso")

    def boot(i: int) -> None:
        nd = gate / f"node{i}"
        with open(nd / "console.log", "ab") as log:
            log.write(b"\n=== boot ===\n")
            log.flush()
            procs[i] = subprocess.Popen(
                [e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "512M", "-serial", "stdio",
                 "-no-reboot", "-display", "none", "-monitor", "none",
                 "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                 "-drive", f"file={nd / 'disk.img'},if=none,id=vda,format=raw",
                 "-device", "virtio-blk-pci,drive=vda,num-queues=2,vectors=3,disable-legacy=on",
                 "-drive", f"file={nd / f'config2_node{i}.iso'},if=none,id=vdb,format=raw,readonly=on",
                 "-device", "virtio-blk-pci,drive=vdb,disable-legacy=on",
                 "-netdev", f"socket,id=n0,connect=127.0.0.1:{sw.port}",
                 "-device", f"virtio-net-pci,netdev=n0,mac={NODE_MACS[i]},disable-legacy=on",
                 "-cdrom", str(nd / "boot.iso")],
                stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT)

    def new_disk(i: int) -> None:
        nd = gate / f"node{i}"
        with open(nd / "disk.img", "wb") as f:
            f.truncate(256 * 1024 * 1024)
        e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", f"lexplex{i}", str(nd / "disk.img")])

    def halt(i: int) -> None:
        p = procs[i]
        if p is not None and p.poll() is None:
            p.kill()
            p.wait()

    def ctl(*args: str, ok: bool = True) -> str:
        env = dict(os.environ, LEX_SERVER=f"{GATE63_IPS[0]}:9442",
                   LEX_NODE_MAP=",".join(f"{i}={GATE63_IPS[i]}=127.0.0.1:{fwd[i][9442]}" for i in range(3)),
                   LEX_TEAM="dev", LEX_TEAM_KEY=str(keys / "dev.key"), LEX_OPERATOR_KEY=str(keys / "operator_root.key"))
        way = ["--clear"] if old_node else []       # it has no encrypted sessions
        r = subprocess.run([str(lexctl), *way, *args], env=env, capture_output=True, text=True, timeout=60)
        if ok and r.returncode != 0:
            raise RuntimeError(f"lexctl {' '.join(args)}: {r.stdout}{r.stderr}")
        return r.stdout + r.stderr if r.returncode == 0 else ""

    def until(what: str, seconds: float, ask):
        end = time.monotonic() + seconds
        while True:
            try:
                got = ask()
            except (OSError, RuntimeError, subprocess.TimeoutExpired):
                got = None
            if got:
                return got
            if time.monotonic() > end:
                raise RuntimeError(f"timed out: {what}")
            time.sleep(0.2)

    def meshes() -> list[str]:
        out = ctl("admin", "nodes")
        found = dict(re.findall(r"^node(\d) .* mesh=(\w+)", out, re.M))
        return [found.get(str(i), "?") for i in range(3)] + [re.search(r"REQUIRE_SRC_SLOT=(\w+)", out).group(1)]

    def app(path: str, timeout: float = 15) -> str:
        """The client service, through node 0's HTTP ingress."""
        with urllib.request.urlopen(f"http://127.0.0.1:{fwd[0][9443]}/ingress/dev/client/{path}", timeout=timeout) as r:
            return r.read().decode()

    def once(target: str, seconds: float = 8) -> str:
        """A new connection from the client service: how it went."""
        app(f"once/{target}")
        return until(f"a connection to {target}", seconds, lambda: (r := app("result")).startswith("errno") and r)

    def agent(i: int, word: str) -> int:
        with socket.create_connection(("127.0.0.1", fwd[i][7001]), 3) as s:
            s.sendall(word.encode() + b"\n")
            return int(s.recv(64) or b"0")

    def pair_keys(i: int) -> tuple[int, int]:
        """The nodes that node i has keys for lexplex's calls with, and the exchanges it made."""
        with urllib.request.urlopen(f"http://127.0.0.1:{fwd[i][9442]}/metrics", timeout=3) as r:
            m = dict(line.split() for line in r.read().decode().splitlines() if line.startswith("lexplex_pair_"))
        return int(m["lexplex_pair_key_peers"]), int(m["lexplex_pair_key_exchanges_total"])

    def paired(what: str, peers: list[int]) -> None:
        until(f"{what}: pair keys {peers}", 20, lambda: [pair_keys(i)[0] for i in range(len(peers))] == peers)

    def calls(i: int) -> dict[str, int]:
        """Node i's counts of lexplex's calls, sealed and clear."""
        with urllib.request.urlopen(f"http://127.0.0.1:{fwd[i][9442]}/metrics", timeout=3) as r:
            return {k: int(v) for k, v in (line.split() for line in r.read().decode().splitlines()
                                           if line.startswith(("lexplex_sealed_", "lexplex_clear_")))}

    def sealed_calls() -> None:
        """A deploy to another node and its logs, asked of the leader: no call between nodes in clear."""
        until("calls go sealed", 20, lambda: [calls(i)["lexplex_sealed_call_peers"] for i in range(3)] == [2, 2, 2])
        sw.no_http = True
        was = [calls(i) for i in range(3)]
        root = gate / "rootfs" / "extra"
        (root / "bin").mkdir(parents=True, exist_ok=True)
        shutil.copy2(tools["gate63_app"], root / "bin" / "app")
        (root / "tag").write_text("an image that node 2 has to fetch\n")
        y = gate / "extra.yaml"
        y.write_text(f"team: dev\nservice: extra\nrootfs: {root}\nentry: /bin/app\ntarget_node: 2\nreplicas: 1\n"
                     "port: 8080\ntarget_port: 18086\nmemory: 32M\n")
        until("deploying extra", 30, lambda: ctl("up", "-f", str(y)))
        ctl("logs", "dev/extra")
        ctl("remove", "dev/extra")
        now = [calls(i) for i in range(3)]
        grew = lambda key: [now[i][key] - was[i][key] for i in range(3)]
        clear, sent, served = (grew(f"lexplex_{k}_total") for k in
                               ("clear_peer_requests", "sealed_calls", "sealed_requests"))
        if any(clear) or sent[0] < 3 or served[2] < 3 or grew("lexplex_sealed_calls_no_key_total") != [0, 0, 0]:
            raise RuntimeError(f"calls between nodes: sent {sent}, served {served}, clear {clear}")
        clean("calls between nodes")
        print(f"  [Gate 63] deploy, logs and remove on another node: sealed calls {sent}, served {served}, none in clear")

    def stats() -> list[dict]:
        rows = []
        for line in app("stats").splitlines():
            d = dict(kv.split("=", 1) for kv in line.split())
            rows.append({k: (v if k == "to" else int(v)) for k, v in d.items()})
        return rows

    def intact(what: str) -> list[dict]:
        rows = stats()
        bad = [r for r in rows if r["broken"]]
        if bad:
            raise RuntimeError(f"{what}: a connection broke: {bad}")
        return rows

    def moving(what: str, seconds: float = 8) -> None:
        """Every kept connection gets on, and none has broken."""
        first = intact(what)
        was = {r["id"]: r["rounds"] for r in first}
        end = time.monotonic() + seconds
        while True:
            time.sleep(0.2)
            rows = intact(what)
            if all(r["rounds"] > was[r["id"]] + 5 for r in rows):
                return
            if time.monotonic() > end:
                raise RuntimeError(f"{what}: traffic stands still: {first} then {rows}; "
                                   f"clear {sw.clear}, sealed {sw.sealed_frames}, mesh {meshes()}")

    def sealed_pairs(*pairs) -> None:
        sw.sealed = {frozenset(p) for p in pairs}

    def clean(what: str) -> None:
        if sw.shown:
            raise RuntimeError(f"{what}: {sw.shown[:5]} ({len(sw.shown)} frames)")

    everyone = [(0, 1), (0, 2), (1, 2)]
    try:
        for i in range(3):
            nd = gate / f"node{i}"
            nd.mkdir(exist_ok=True)
            image(i, old_kernel if i == 2 else new_kernel, old_lexplex if i == 2 else lexplex_bin)
            build_config2_iso(nd, i, GATE63_IPS[i])
            new_disk(i)
        hostfwd = "".join(f",hostfwd=tcp:127.0.0.1:{hp}-{GATE63_IPS[i]}:{gp}" for i in range(3) for gp, hp in fwd[i].items())
        gateway = subprocess.Popen(
            [e2e.QEMU, "-machine", "none", "-nodefaults", "-display", "none", "-monitor", "none", "-serial", "none",
             "-netdev", f"user,id=u,net=10.42.0.0/24,host=10.42.0.1,dns=10.42.0.3,dhcpstart=10.42.0.200{hostfwd}",
             "-netdev", f"socket,id=s,connect=127.0.0.1:{sw.port}",
             "-netdev", "hubport,id=a,hubid=0,netdev=u", "-netdev", "hubport,id=b,hubid=0,netdev=s"],
            stdin=subprocess.DEVNULL)

        # 1. Two new nodes and an old one. The old one starts second, so that a new one leads.
        boot(0)
        boot(1)
        grant = gate / "grant.yaml"
        grant.write_text("team: dev\nteam_id: 1\npub_key_file: dev.pub\nmax_memory: 512M\nmax_replicas: 16\n"
                         "max_tasks: 64\nmax_qos: latency-sla\nttl_sec: 31536000\nallowed_ingress_ports: [80, 8080]\n")
        shutil.copy2(grant, keys / "grant.yaml")
        until("a leader", 40, lambda: ctl("admin", "grant", "issue", "-f", str(keys / "grant.yaml")))
        boot(2)
        until("two sealed nodes and an old one", 30, lambda: meshes() == ["sealed", "sealed", "clear", "false"])
        time.sleep(0.5)
        sealed_pairs((0, 1))
        for name, node in (("server", 1), ("client", 0)):
            root = gate / "rootfs" / name
            (root / "bin").mkdir(parents=True, exist_ok=True)
            shutil.copy2(tools["gate63_app"], root / "bin" / "app")
            y = gate / f"{name}.yaml"
            y.write_text(f"team: dev\nservice: {name}\nrootfs: {root}\nentry: /bin/app\ntarget_node: {node}\nreplicas: 1\n"
                         f"port: 8080\ntarget_port: {18080 + node}\nmemory: 32M\n"
                         + ("expose_ingress: true\n" if name == "client" else ""))
            until(f"deploying {name}", 30, lambda: ctl("up", "-f", str(y)))
        until("the client", 20, lambda: app("ready").startswith("ready"))
        status = ctl("status")
        found = re.search(r"(?:^|/)server\s+(100\.[\d.]+)", status, re.M)
        if not found:
            raise RuntimeError(f"no virtual address of the server in:\n{status}")
        vip = found.group(1)
        targets = [f"{vip}/8080", f"{GATE63_IPS[1]}/7000", f"{GATE63_IPS[2]}/7000"]
        for t in targets:
            app(f"start/{t}")
        moving("mixed cluster")
        if not sw.clear.get(frozenset((0, 2))) or not sw.sealed_frames.get(frozenset((0, 1))):
            raise RuntimeError(f"mixed cluster: clear to the old node {sw.clear}, sealed between the new {sw.sealed_frames}")
        clean("mixed cluster")
        paired("mixed cluster", [1, 1])
        print("  [Gate 63] mixed: nodes 0 and 1 sealed, the old node 2 works in clear")

        # 2. The old node is replaced. Traffic between the others goes on.
        app("stop")
        for t in targets[:2]:
            app(f"start/{t}")
        moving("before the upgrade")
        halt(2)
        image(2, new_kernel, lexplex_bin)
        boot(2)
        old_node.clear()
        until("all sealed", 40, lambda: meshes() == ["sealed", "sealed", "sealed", "true"])
        time.sleep(1)
        sealed_pairs(*everyone)
        moving("after the upgrade")
        gaps = [r["gap"] for r in intact("upgrade")]
        app(f"start/{targets[2]}")
        moving("to the upgraded node")
        clean("upgraded")
        paired("upgraded", [2, 2, 2])
        sealed_calls()
        print(f"  [Gate 63] upgraded: all sealed, source slots required; longest pause during it {max(gaps)} ms")

        # 3. New keys every 2 s under load.
        had = {d: len(v) for d, v in sw.key_ids.items()}
        made = [pair_keys(i)[1] for i in range(3)]
        time.sleep(7)
        moving("rekey")
        new = {d: len(v) - had.get(d, 0) for d, v in sw.key_ids.items() if 0 in d}
        if min(new.get((0, 1), 0), new.get((1, 0), 0)) < 2:
            raise RuntimeError(f"rekey: new keys seen in 7 s: {new}")
        clean("rekey")
        more = [pair_keys(i)[1] - made[i] for i in range(3)]
        if min(more) < 2:
            raise RuntimeError(f"rekey: pair key exchanges in 7 s: {more}")
        print(f"  [Gate 63] rekey under load: new key numbers in 7 s {new}, pair key exchanges {more}, nothing broken")

        # 4. The sealing process is killed, on the server's node and the client's.
        for i in (1, 0, 1, 0):
            pid = agent(i, "kill")
            if not pid:
                raise RuntimeError(f"no sealing process on node {i}")
            moving(f"after killing the process of node {i}")
            if agent(i, "pid") in (0, pid):
                raise RuntimeError(f"node {i}: the process was not restarted")
        clean("kills")
        print(f"  [Gate 63] killed the sealing process 4 times: restarted, no connection broke; "
              f"longest pause so far {max(r['gap'] for r in intact('kills'))} ms")

        # 5. No new keys can be had and a process dies: traffic stops, nothing in clear,
        #    and 20 s later it all comes back.
        sw.block_keys = True
        if not agent(1, "kill"):
            raise RuntimeError("no sealing process on node 1")
        time.sleep(1)
        was = intact("outage")
        time.sleep(3)
        now = intact("outage")
        for a, b in zip(was, now):
            if "10.42.0.13" not in a["to"] and b["rounds"] != a["rounds"]:
                raise RuntimeError(f"traffic went on without keys: {a} then {b}")
            if "10.42.0.13" in a["to"] and b["rounds"] <= a["rounds"]:
                raise RuntimeError(f"traffic with another node stopped: {a} then {b}")
        paired("no new keys to be had", [2, 2, 2])       # those in use stay
        time.sleep(14)
        clean("outage")
        app(f"once/{targets[1]}")
        time.sleep(2)
        sw.block_keys = False
        late = until("the connection begun without keys", 10, lambda: (r := app("result")).startswith("errno") and r)
        moving("after the outage", 10)
        if "errno=0" not in late:
            raise RuntimeError(f"a connection made while there were no keys: {late}")
        gaps = [r["gap"] for r in intact("outage")]
        clean("after the outage")
        print(f"  [Gate 63] 20 s without keys: stopped, nothing in clear, resumed (longest pause {max(gaps)} ms), "
              f"a SYN 2 s before the end got through ({late.strip()})")

        # 6. mesh off and on, under load.
        sealed_pairs((0, 2))        # node 1 may be spoken to in clear as soon as Raft has it
        ctl("admin", "mesh", "off", "1")
        until("node 1 off", 10, lambda: meshes() == ["sealed", "off", "sealed", "false"])
        time.sleep(1)
        clear_before = sw.clear.get(frozenset((0, 1)), 0)
        moving("mesh off")
        if sw.clear.get(frozenset((0, 1)), 0) <= clear_before:
            raise RuntimeError("mesh off: nothing went in clear to node 1")
        time.sleep(1)
        if meshes()[1] != "off":
            raise RuntimeError("mesh off was undone")
        clean("mesh off, the other nodes")
        ctl("admin", "mesh", "on", "1")
        until("node 1 on", 15, lambda: meshes() == ["sealed", "sealed", "sealed", "true"])
        time.sleep(1)
        sealed_pairs(*everyone)
        moving("mesh on")
        clean("mesh on")
        print("  [Gate 63] mesh off and on again under load: nothing broke, off stayed off")

        # 7. A node is rebooted.
        app("stop")
        halt(2)
        boot(2)
        until("node 2 back", 40, lambda: "errno=0" in once(targets[2]))
        until("sealed again", 20, lambda: meshes() == ["sealed", "sealed", "sealed", "true"])
        for t in targets[1:]:
            app(f"start/{t}")
        moving("after the reboot")
        clean("reboot")
        paired("after the reboot", [2, 2, 2])            # node 2 dials no one: it asked
        print("  [Gate 63] a rebooted node is sealed again; nothing in clear")

        # 8. A node that has lost its state and gets no Raft has no list of nodes to seal
        #    with. The leader pushes routes to it all the same: it must not use them.
        app("stop")
        halt(2)
        new_disk(2)
        sw.no_http = False      # with no state it has no ctl/ entry to go by
        sw.no_raft = sw.listless = mac_str_to_bytes(NODE_MACS[2])
        boot(2)
        time.sleep(3)
        root = gate / "rootfs" / "late"
        (root / "bin").mkdir(parents=True, exist_ok=True)
        shutil.copy2(tools["gate63_app"], root / "bin" / "app")
        y = gate / "late.yaml"
        y.write_text(f"team: dev\nservice: late\nrootfs: {root}\nentry: /bin/app\ntarget_node: 1\nreplicas: 1\n"
                     "port: 8080\ntarget_port: 18085\nmemory: 32M\nexpose_ingress: true\n")
        until("deploying late", 30, lambda: ctl("up", "-f", str(y)))

        def late_via_node2() -> int:
            url = f"http://127.0.0.1:{fwd[2][9443]}/ingress/dev/late/ready"
            try:
                with urllib.request.urlopen(url, timeout=10) as r:
                    return r.status
            except urllib.error.HTTPError as e:
                return e.code

        got = until("node 2 knows the service", 20, lambda: (c := late_via_node2()) != 404 and c)
        got = [got, late_via_node2()]
        clean("no list yet")
        if 200 in got:
            raise RuntimeError(f"a node with no list relayed to another: {got}")
        sw.no_raft = None
        until("node 2 has caught up", 30, lambda: late_via_node2() == 200)
        sw.listless = None
        clean("caught up")
        print(f"  [Gate 63] a node with no state and no Raft used no route pushed to it (HTTP {got}); "
              "once caught up it did, sealed")
        for i in range(3):
            log = (gate / f"node{i}" / "console.log").read_text(errors="replace")
            for bad in ("kernel panic", "KERNEL PANIC", "panicked at"):
                if bad in log:
                    raise RuntimeError(f"node {i}: {bad}")
    except Exception:
        for i in range(3):
            p = gate / f"node{i}" / "console.log"
            if p.exists():
                print(f"---- node {i} ----\n" + "\n".join(p.read_text(errors="replace").splitlines()[-40:]), file=sys.stderr)
        raise
    finally:
        for i in range(3):
            halt(i)
        if gateway is not None:
            gateway.kill()
            gateway.wait()
        sw.stop()
    print(f"  PASS Gate 63 ({time.monotonic() - t_gate:.1f}s)")


def main() -> int:
    had_build = (e2e.KERNEL_POC / "build").exists()
    fuzz_line = run_sim_raft_fuzz()
    with tempfile.TemporaryDirectory(prefix="lexell-lexplex-gate47-") as tmp:
        tmpdir = Path(tmp)
        kbuild = e2e.test_kernel_invariants(tmpdir)
        verify_keygen_16_nodes(tmpdir)
        test_gate47_3node_cluster(tmpdir, kbuild)
        test_gate48_lexcas_lexwire_vip(tmpdir, kbuild)
        det_actor_bin = test_gate49a_deterministic_compiler(tmpdir)
        test_gate49b_nonstop_failover_and_partition_policies(tmpdir, kbuild, det_actor_bin)
        test_gate68_lexplex_stopped_primary(tmpdir, kbuild, det_actor_bin)
        test_gate50_signed_canary_hotswap_and_observability(tmpdir, kbuild)
        test_gate51_real_oci_lexcas_dedup_and_shared_ram(tmpdir, kbuild)
        run_gate_52(tmpdir, kbuild)
        run_gate_56(tmpdir, kbuild)
        run_gate_57(tmpdir, kbuild)
        run_gate_59(tmpdir, kbuild)
        test_gate61_hybrid_pqc_and_cnsa2(tmpdir, kbuild)
        test_gate62a_multi_team_enclaves(tmpdir, kbuild)
        test_gate62b_lexctl_polyglot_teams(tmpdir, kbuild)
        run_gate_63(tmpdir, kbuild)
    test_lexplex_recovery.main()
    if not had_build and (e2e.KERNEL_POC / "build").exists():
        raise RuntimeError("Unexpected build/ directory created inside lexell/kernel-poc/")
    print("GATES 47, 48, 49, 50, 51, 52, 56, 57, 59, 61, 62a, 62b, 63, 64 & 68 PASSED!")
    let_unused = fuzz_line
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
