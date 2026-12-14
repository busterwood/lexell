#!/usr/bin/env python3
"""Gate 47 (LexSysplex Milestone S1):
  1. Pure-Lexell SimNet + Fs.Sim 1,000-run Raft & CoW snapshot fuzz test.
  2. 3-VM Live KVM Cluster (10.42.0.11..13) over Python L2 Virtual Ethernet Switch:
     - OpenStack config-2 + SIOCSIFADDR/SIOCSIFNETMASK/SIOCADDRT dynamic IP/ARP
     - Ed25519 mutual peer auth + embedded lexdb_store Raft control plane (TCP 9440)
     - Single-leader election < 100 ms + 2-of-3 quorum replication + HTTP control API (TCP 9442)
     - 10 ms in-memory WLM UDP gossip convergence (UDP 9441, 0 Raft disk writes)
     - L2 partition of Node 2 + 2-of-3 quorum commits + CoW snapshot catch-up (Store.hold -> sysplex.db.tmp)
     - Host e2fsck -fn clean + zero leaked physical frames across all 3 VMs.
"""

from __future__ import annotations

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

TESTS_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(TESTS_DIR))
import test_kvm_e2e as e2e  # noqa: E402

NODE_MACS = [
    "52:54:00:42:00:11",
    "52:54:00:42:00:12",
    "52:54:00:42:00:13",
]


def mac_str_to_bytes(s: str) -> bytes:
    return bytes(int(p, 16) for p in s.split(":"))


class L2VirtualSwitch:
    """100% rootless L2 Ethernet switch speaking QEMU's 4-byte length-prefixed socket netdev."""

    def __init__(self) -> None:
        self.srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.srv.bind(("127.0.0.1", 0))
        self.srv.listen(8)
        self.srv.setblocking(False)
        self.port: int = self.srv.getsockname()[1]

        self._stop = threading.Event()
        self._lock = threading.Lock()
        self._clients: list[socket.socket] = []
        self._rxbufs: dict[socket.socket, bytearray] = {}
        self._mac_to_sock: dict[bytes, socket.socket] = {}
        self._blocked_macs: set[bytes] = set()

        self.total_frames = 0
        self.arp_frames = 0
        self.raft_tcp_9440 = 0
        self.gossip_udp_9441 = 0
        self.http_tcp_9442 = 0
        self.lexwire_udp_9445 = 0
        self.lexwire_magic_ok = 0
        self.lexwire_qos1_frames = 0
        self.lexwire_mss1360_frames = 0
        self.lexwire_max_tcp_payload = 0
        self.lexwire_stale_nacks = 0
        self.dropped_partition = 0

        self._thread = threading.Thread(target=self._run, daemon=True)
        self._thread.start()

    def block_mac(self, mac_str: str) -> None:
        with self._lock:
            self._blocked_macs.add(mac_str_to_bytes(mac_str))

    def unblock_mac(self, mac_str: str) -> None:
        with self._lock:
            self._blocked_macs.discard(mac_str_to_bytes(mac_str))

    def stop(self) -> None:
        self._stop.set()
        self._thread.join(timeout=3.0)
        for c in list(self._clients):
            try:
                c.close()
            except OSError:
                pass
        try:
            self.srv.close()
        except OSError:
            pass

    def _classify_frame(self, frame: bytes) -> None:
        if len(frame) < 14:
            return
        eth_type = struct.unpack_from(">H", frame, 12)[0]
        if eth_type == 0x0806:
            self.arp_frames += 1
        elif eth_type == 0x0800 and len(frame) >= 34:
            ihl = (frame[14] & 0x0F) * 4
            proto = frame[23]
            if len(frame) >= 14 + ihl + 4:
                sport, dport = struct.unpack_from(">HH", frame, 14 + ihl)
                if proto == 6:
                    if sport == 9440 or dport == 9440:
                        self.raft_tcp_9440 += 1
                    elif sport == 9442 or dport == 9442:
                        self.http_tcp_9442 += 1
                elif proto == 17:
                    if sport == 9441 or dport == 9441:
                        self.gossip_udp_9441 += 1
                    elif sport == 9445 and dport == 9445 and len(frame) >= 14 + ihl + 8 + 16:
                        self.lexwire_udp_9445 += 1
                        lw_off = 14 + ihl + 8
                        magic, lw_flags, lw_qos, _enc, _rsv, _svc, _gen = struct.unpack_from(">HBBHHII", frame, lw_off)
                        if magic == 0x4C58:
                            self.lexwire_magic_ok += 1
                            if lw_flags == 0x80:
                                self.lexwire_stale_nacks += 1
                            elif lw_flags == 0x01 and len(frame) >= lw_off + 16 + 20:
                                tcp_off = lw_off + 16
                                tcp_doff = ((frame[tcp_off + 12] >> 4) & 0x0F) * 4
                                ip_tot = struct.unpack_from(">H", frame, 16)[0]
                                tcp_plen = max(0, (14 + ip_tot) - (tcp_off + tcp_doff))
                                if tcp_plen > self.lexwire_max_tcp_payload:
                                    self.lexwire_max_tcp_payload = tcp_plen
                                if tcp_plen == 1360:
                                    self.lexwire_mss1360_frames += 1
                                if lw_qos == 1 and frame[15] == 0xB8:
                                    self.lexwire_qos1_frames += 1

    def _forward_frame(self, src_sock: socket.socket, frame: bytes) -> None:
        if len(frame) < 14:
            return
        dst_mac = frame[0:6]
        src_mac = frame[6:12]
        self._mac_to_sock[src_mac] = src_sock
        self.total_frames += 1
        self._classify_frame(frame)

        with self._lock:
            blocked = set(self._blocked_macs)
        if src_mac in blocked or dst_mac in blocked:
            self.dropped_partition += 1
            return

        wire = struct.pack(">I", len(frame)) + frame
        if dst_mac == b"\xff\xff\xff\xff\xff\xff":
            targets = [c for c in self._clients if c is not src_sock]
        elif dst_mac in self._mac_to_sock and self._mac_to_sock[dst_mac] is not src_sock:
            targets = [self._mac_to_sock[dst_mac]]
        else:
            targets = [c for c in self._clients if c is not src_sock]

        for t in targets:
            # Skip sending broadcast to any blocked MAC whose socket we know
            with self._lock:
                t_blocked = any(self._mac_to_sock.get(bm) is t for bm in self._blocked_macs)
            if t_blocked:
                self.dropped_partition += 1
                continue
            try:
                t.sendall(wire)
            except OSError:
                pass

    def _drop_client(self, c: socket.socket) -> None:
        if c in self._clients:
            self._clients.remove(c)
        self._rxbufs.pop(c, None)
        for m, s in list(self._mac_to_sock.items()):
            if s is c:
                self._mac_to_sock.pop(m, None)
        try:
            c.close()
        except OSError:
            pass

    def _run(self) -> None:
        while not self._stop.is_set():
            rlist = [self.srv] + self._clients
            try:
                ready, _, _ = select.select(rlist, [], [], 0.02)
            except OSError:
                break
            for s in ready:
                if s is self.srv:
                    try:
                        conn, _ = self.srv.accept()
                        conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                        conn.setblocking(False)
                        self._clients.append(conn)
                        self._rxbufs[conn] = bytearray()
                    except OSError:
                        pass
                else:
                    try:
                        chunk = s.recv(65536)
                    except BlockingIOError:
                        continue
                    except OSError:
                        self._drop_client(s)
                        continue
                    if not chunk:
                        self._drop_client(s)
                        continue
                    buf = self._rxbufs[s]
                    buf.extend(chunk)
                    while len(buf) >= 4:
                        flen = struct.unpack_from(">I", buf, 0)[0]
                        if flen > 65536:
                            self._drop_client(s)
                            break
                        if len(buf) < 4 + flen:
                            break
                        frame = bytes(buf[4:4 + flen])
                        del buf[:4 + flen]
                        self._forward_frame(s, frame)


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


def build_config2_iso(work_dir: Path, node_idx: int, ip: str) -> Path:
    src_dir = work_dir / f"cfg2_{node_idx}"
    latest = src_dir / "openstack" / "latest"
    latest.mkdir(parents=True, exist_ok=True)
    (latest / "meta_data.json").write_text(
        f'{{"uuid": "47000000-0000-0000-0000-00000000000{node_idx}", '
        f'"hostname": "sysplex-node{node_idx}", '
        f'"random_seed": "bGV4c3lzcGxleC1ub2RlLTA{node_idx}-ZW50cm9weS1zZWVk"}}\n'
    )
    (latest / "network_data.json").write_text(
        f'{{"networks": [{{"type": "ipv4", "ip_address": "{ip}", '
        f'"netmask": "255.255.255.0", "gateway": "10.42.0.1"}}]}}\n'
    )
    iso_path = work_dir / f"config2_node{node_idx}.iso"
    e2e.run_checked([
        e2e.XORRISO, "-as", "mkisofs", "-quiet", "-R", "-J", "-V", "config-2",
        "-o", str(iso_path), str(src_dir),
    ])
    return iso_path


def test_gate47_3node_cluster(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 47B] Booting 3-VM live KVM LexSysplex cluster (10.42.0.11..13)...")
    g47_dir = tmpdir / "gate47_sysplex"
    g47_dir.mkdir(parents=True, exist_ok=True)

    lxl_watch = [
        e2e.KERNEL_POC / "user" / "lexplex.lxl",
        e2e.KERNEL_POC / "user" / "lexdb_repl_net.lxl",
        e2e.LXLC,
    ] + list((e2e.REPO_ROOT / "lexell" / "cmd").glob("lexdb*.lxl"))
    lexplex_bin = e2e._compile_cached_lxl_bin(
        e2e.KERNEL_POC / "user" / "lexplex.lxl",
        "lexplex",
        g47_dir / "lexplex",
        lxl_watch,
    )
    host_libs = e2e.collect_host_ldd_libs([lexplex_bin])
    print(f"  [Gate 47B] lexplex binary={lexplex_bin.stat().st_size} B, deps={sorted(host_libs.keys())}")

    init_elf = g47_dir / "gate47_init.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "gate47_init.c"),
        "-o", str(init_elf),
    ])

    conf_dir = g47_dir / "confs"
    e2e.run_checked([str(lexplex_bin), "--keygen", str(conf_dir)])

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
                e2e.add_tar_bytes(tf, "etc/sysplex.conf", (conf_dir / f"node{i}.conf").read_bytes(), 0o644)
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
            e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", f"sysplex{i}", str(ext4_img)])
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
        f"  PASS Gate 47 (LexSysplex S1 3-VM Live Cluster): leader={leader_id} term={term} "
        f"election={election_ms}ms (<100ms), raft_writes={raft_writes} (idle_writes=0), "
        f"cow_snapshots={n2_snaps}, max_rss={max_rss_kb}KiB, live_pages={live_list}, "
        f"wire(total={sw.total_frames}, arp={sw.arp_frames}, raft9440={sw.raft_tcp_9440}, "
        f"gossip9441={sw.gossip_udp_9441}, http9442={sw.http_tcp_9442}, part_drop={sw.dropped_partition}), "
        f"elapsed={elapsed:.2f}s"
    )


def test_gate48_lexcas_lexwire_vip(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 48] Booting 3-VM live KVM cluster for LexCAS + LexWire VIP + memLimitPages...")
    g48_dir = tmpdir / "gate48_sysplex"
    g48_dir.mkdir(parents=True, exist_ok=True)

    lxl_watch = [
        e2e.KERNEL_POC / "user" / "lexplex.lxl",
        e2e.KERNEL_POC / "user" / "lexcas.lxl",
        e2e.KERNEL_POC / "user" / "lexdb_repl_net.lxl",
        e2e.LXLC,
    ] + list((e2e.REPO_ROOT / "lexell" / "cmd").glob("lexdb*.lxl"))
    lexplex_bin = e2e._compile_cached_lxl_bin(
        e2e.KERNEL_POC / "user" / "lexplex.lxl",
        "lexplex",
        g48_dir / "lexplex",
        lxl_watch,
    )
    host_libs = e2e.collect_host_ldd_libs([lexplex_bin])

    init_elf = g48_dir / "gate47_init.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "gate47_init.c"),
        "-o", str(init_elf),
    ])
    svc_elf = g48_dir / "sysplex_echo_svc.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "sysplex_echo_svc.c"),
        "-o", str(svc_elf),
    ])
    cli_elf = g48_dir / "sysplex_vip_client.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "sysplex_vip_client.c"),
        "-o", str(cli_elf),
    ])

    # Pack sysplex_echo_svc via tools/lexpack.py and verify chunk deduplication
    lexpack = e2e.KERNEL_POC / "tools" / "lexpack.py"
    cas_dir = g48_dir / "cas_node0"
    pack_res = e2e.run_checked(["python3", str(lexpack), "pack", str(svc_elf), str(cas_dir)])
    pack_info = json.loads(pack_res.stdout.strip())
    mhash = pack_info["manifest_hash"]

    # Verify deduplication on a second tree sharing sysplex_echo_svc.elf + extra file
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
                e2e.add_tar_bytes(tf, "etc/sysplex.conf", (conf_dir / f"node{i}.conf").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "etc/gate48", b"1\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
                if i == 0:
                    e2e.add_tar_bytes(tf, "etc/gate48_manifest.txt", (mhash + "\n").encode(), 0o644)
                    e2e.add_tar_bytes(tf, "bin/sysplex_echo_svc", svc_elf.read_bytes(), 0o755)
                if i == 2:
                    e2e.add_tar_bytes(tf, "bin/sysplex_vip_client", cli_elf.read_bytes(), 0o755)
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
            e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", f"sysplex{i}", str(ext4_img)])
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
        f"  PASS Gate 48 (LexSysplex S2 LexCAS + LexWire VIP + Quota): deploy_ms={deploy_ms}ms, "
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


def test_gate49b_nonstop_failover_and_partition_policies(tmpdir: Path, kbuild: Path, det_actor_bin: Path) -> None:
    print("[Gate 49B] Booting 3-VM live KVM cluster for PartitionPolicy + kill -9 NonStop Failover...")
    g49_dir = tmpdir / "gate49_sysplex"
    g49_dir.mkdir(parents=True, exist_ok=True)

    lxl_watch = [
        e2e.KERNEL_POC / "user" / "lexplex.lxl",
        e2e.KERNEL_POC / "user" / "lexcas.lxl",
        e2e.KERNEL_POC / "user" / "lexdb_repl_net.lxl",
        e2e.KERNEL_POC / "user" / "det_ledger_actor.lxl",
        e2e.LXLC,
    ] + list((e2e.REPO_ROOT / "lexell" / "cmd").glob("lexdb*.lxl"))
    lexplex_bin = e2e._compile_cached_lxl_bin(
        e2e.KERNEL_POC / "user" / "lexplex.lxl",
        "lexplex",
        g49_dir / "lexplex",
        lxl_watch,
    )
    host_libs = e2e.collect_host_ldd_libs([lexplex_bin, det_actor_bin])

    init_elf = g49_dir / "gate47_init.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "gate47_init.c"),
        "-o", str(init_elf),
    ])
    svc_elf = g49_dir / "sysplex_echo_svc.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "sysplex_echo_svc.c"),
        "-o", str(svc_elf),
    ])
    cli_elf = g49_dir / "sysplex_vip_client.elf"
    e2e.run_checked([
        e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(e2e.KERNEL_POC / "userspace" / "sysplex_vip_client.c"),
        "-o", str(cli_elf),
    ])

    lexpack = e2e.KERNEL_POC / "tools" / "lexpack.py"
    echo_pack = json.loads(e2e.run_checked(["python3", str(lexpack), "pack", str(svc_elf), str(g49_dir / "cas_echo")]).stdout.strip())
    ledger_pack = json.loads(e2e.run_checked(["python3", str(lexpack), "pack", str(det_actor_bin), str(g49_dir / "cas_ledger")]).stdout.strip())
    echo_mhash = echo_pack["manifest_hash"]
    ledger_mhash = ledger_pack["manifest_hash"]
    print(f"  [Gate 49B lexpack] echo={echo_mhash[:16]}... ({echo_pack['total_bytes']}B), ledger={ledger_mhash[:16]}... ({ledger_pack['total_bytes']}B)")

    conf_dir = g49_dir / "confs"
    e2e.run_checked([str(lexplex_bin), "--keygen", str(conf_dir)])

    sw = L2VirtualSwitch()
    ips = ["10.42.0.11", "10.42.0.12", "10.42.0.13"]
    ext4_imgs: list[Path] = []
    procs: list[subprocess.Popen[bytes]] = []
    logs: list[list[str]] = [[], [], []]
    node2_partitioned = threading.Event()
    node2_healed = threading.Event()
    node1_killed = threading.Event()
    kill_ts: list[float] = [0.0]

    try:
        for i in range(3):
            ndir = g49_dir / f"node{i}"
            boot_dir = ndir / "iso_root" / "boot"
            boot_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
            shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")
            shutil.copy2(init_elf, boot_dir / "gate47_init.elf")

            initrd_path = boot_dir / "initrd.tar"
            with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
                e2e.add_tar_bytes(tf, "bin/lexplex", lexplex_bin.read_bytes(), 0o755)
                e2e.add_tar_bytes(tf, "etc/sysplex.conf", (conf_dir / f"node{i}.conf").read_bytes(), 0o644)
                e2e.add_tar_bytes(tf, "etc/gate49", b"1\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
                e2e.add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
                if i == 0:
                    e2e.add_tar_bytes(tf, "etc/gate49_echo_manifest.txt", (echo_mhash + "\n").encode(), 0o644)
                    e2e.add_tar_bytes(tf, "etc/gate49_ledger_manifest.txt", (ledger_mhash + "\n").encode(), 0o644)
                    e2e.add_tar_bytes(tf, "bin/sysplex_echo_svc", svc_elf.read_bytes(), 0o755)
                    e2e.add_tar_bytes(tf, "bin/det_ledger_actor", det_actor_bin.read_bytes(), 0o755)
                if i == 2:
                    e2e.add_tar_bytes(tf, "bin/sysplex_vip_client", cli_elf.read_bytes(), 0o755)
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
            e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", f"sysplex{i}", str(ext4_img)])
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
                line_s = line_b.decode("utf-8", errors="replace").replace("\r", "")
                logs[idx].append(line_s)
                if idx == 0:
                    if "GATE49_STEP1_PARTITION_NODE2" in line_s and not node2_partitioned.is_set():
                        sw.block_mac(NODE_MACS[2])
                        node2_partitioned.set()
                        print(f"  [L2Switch] Partitioned Node 2 ({NODE_MACS[2]})")
                    elif "GATE49_STEP3_KILL_NODE1" in line_s and not node1_killed.is_set():
                        procs[1].kill()
                        kill_ts[0] = time.monotonic()
                        node1_killed.set()
                        print(f"  [PSU Explosion] Sent SIGKILL (kill -9) to Node 1 QEMU pid={procs[1].pid}")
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
            rcs[1] = procs[1].wait(timeout=5.0)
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
    if rcs[1] != -9:
        raise RuntimeError(f"Gate 49B Node 1 expected rc=-9 (SIGKILL), got rc={rcs[1]}")
    for i in [0, 2]:
        if rcs[i] != 33:
            raise RuntimeError(f"Gate 49B surviving Node {i} exited rc={rcs[i]} (expected 33)\n{full_logs[i]}")
        if "GATE49_NODE_CLEAN_EXIT" not in full_logs[i]:
            raise RuntimeError(f"Gate 49B surviving Node {i} missing GATE49_NODE_CLEAN_EXIT\n{full_logs[i]}")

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

    if sw.lexwire_udp_9445 == 0 or sw.lexwire_magic_ok != sw.lexwire_udp_9445:
        raise RuntimeError(f"Gate 49B LexWire mismatch: udp9445={sw.lexwire_udp_9445} magic_ok={sw.lexwire_magic_ok}")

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
        f"  PASS Gate 49B (LexSysplex S3 NonStop Failover + PartitionPolicies): "
        f"promotion_ms={promo_ms}ms (<10ms), guard_wait_ms={guard_wait_ms}ms (>=270ms), "
        f"pre_balance={pre_bal}, post_balance={post_bal}, tx_count={tx_count} (0 lost!), gen={gen}, "
        f"survive_kept_alive={survive_alive}, live_pages={live_list}, "
        f"wire(lw9445={sw.lexwire_udp_9445}, magic_ok={sw.lexwire_magic_ok}, part_drop={sw.dropped_partition}), "
        f"elapsed={elapsed:.2f}s"
    )


def main() -> int:
    had_build = (e2e.KERNEL_POC / "build").exists()
    fuzz_line = run_sim_raft_fuzz()
    with tempfile.TemporaryDirectory(prefix="lexell-sysplex-gate47-") as tmp:
        tmpdir = Path(tmp)
        kbuild = e2e.test_kernel_invariants(tmpdir)
        test_gate47_3node_cluster(tmpdir, kbuild)
        test_gate48_lexcas_lexwire_vip(tmpdir, kbuild)
        det_actor_bin = test_gate49a_deterministic_compiler(tmpdir)
        test_gate49b_nonstop_failover_and_partition_policies(tmpdir, kbuild, det_actor_bin)
    if not had_build and (e2e.KERNEL_POC / "build").exists():
        raise RuntimeError("Unexpected build/ directory created inside lexell/kernel-poc/")
    print("GATES 47, 48 & 49 (LEXSYSPLEX MILESTONES S1 + S2 + S3) PASSED!")
    let_unused = fuzz_line
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
