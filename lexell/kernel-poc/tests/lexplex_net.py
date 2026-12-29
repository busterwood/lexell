"""The network of a rootless LexPlex cluster in QEMU: a virtual switch and each node's
address. Used by test_lexplex_3node.py and scripts/lexplex-dev."""
from __future__ import annotations

from pathlib import Path
import select
import socket
import struct
import threading

import test_kvm_e2e as e2e

NODE_MACS = [
    f"52:54:00:42:00:{0x11 + i:02x}" for i in range(16)
]


def mac_str_to_bytes(s: str) -> bytes:
    return bytes(int(p, 16) for p in s.split(":"))


def clear_allowed(conf_dir: Path) -> None:
    """Drop control=required from a new cluster's confs, as an upgraded cluster's are: these
    gates' probes send in clear. tests/test_lexplex_dev.py covers a cluster that requires."""
    for f in Path(conf_dir).glob("node*.conf"):
        text = f.read_text()
        if "control=required\n" not in text:
            raise RuntimeError(f"keygen left {f.name} without control=required")
        f.write_text(text.replace("control=required\n", ""))


class L2VirtualSwitch:
    """100% rootless L2 Ethernet switch speaking QEMU's 4-byte length-prefixed socket netdev."""

    TX_LIMIT = 4 * 1024 * 1024  # a peer further behind than this loses frames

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
        self._txbufs: dict[socket.socket, bytearray] = {}
        self._mac_to_sock: dict[bytes, socket.socket] = {}
        self._blocked_macs: set[bytes] = set()

        self.total_frames = 0
        self.arp_frames = 0
        self.raft_tcp_9440 = 0
        self.raft_plaintext_magic_seen = 0
        self.gossip_udp_9441 = 0
        self.gossip_max_udp_len = 0
        self.http_tcp_9442 = 0
        self.lexwire_udp_9445 = 0
        self.lexwire_magic_ok = 0
        self.lexwire_qos1_frames = 0
        self.lexwire_mss1360_frames = 0
        self.lexwire_max_tcp_payload = 0
        self.lexwire_stale_nacks = 0
        self.dropped_partition = 0
        self.syslog_udp_5140: list[str] = []
        # Traffic between nodes that is sealed (docs/LEXNET_MESH.md) is LexWire packets of
        # type 2. Once a node has sent one to another, nothing of a service's goes there in
        # clear, syslog included.
        self.lexwire_sealed = 0
        self.lexwire_clear_sealed = 0           # in clear where the sender has sealed before
        self._sealed_ways: set[tuple[bytes, bytes]] = set()     # (source MAC, destination)
        self.syslog_clear_sealed: list[str] = []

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
                        if len(frame) >= 14 + ihl + 20:
                            tcp_doff = ((frame[14 + ihl + 12] >> 4) & 0x0F) * 4
                            ip_tot = struct.unpack_from(">H", frame, 16)[0]
                            t_off = 14 + ihl + tcp_doff
                            t_end = min(len(frame), 14 + ip_tot)
                            if t_end > t_off and (b"\x50\x52\x58\x4c" in frame[t_off:t_end] or b"\x50\x53\x59\x53" in frame[t_off:t_end]):
                                self.raft_plaintext_magic_seen += 1
                    elif sport == 9442 or dport == 9442:
                        self.http_tcp_9442 += 1
                elif proto == 17:
                    if dport in (9441, 9442):       # gossip: WLM2, and sealed (WLM3)
                        self.gossip_udp_9441 += 1
                        ip_tot = struct.unpack_from(">H", frame, 16)[0]
                        u_plen = max(0, ip_tot - ihl - 8)
                        if u_plen > self.gossip_max_udp_len:
                            self.gossip_max_udp_len = u_plen
                    elif (sport == 5140 or dport == 5140) and len(frame) >= 14 + ihl + 8:
                        ip_tot = struct.unpack_from(">H", frame, 16)[0]
                        u_off = 14 + ihl + 8
                        u_end = min(len(frame), 14 + ip_tot)
                        if u_end > u_off:
                            msg = frame[u_off:u_end].decode("utf-8", errors="replace")
                            with self._lock:
                                self.syslog_udp_5140.append(msg)
                                if (frame[6:12], frame[0:6]) in self._sealed_ways:
                                    self.syslog_clear_sealed.append(msg)
                    elif sport == 9445 and dport == 9445 and len(frame) >= 14 + ihl + 8 + 16:
                        self.lexwire_udp_9445 += 1
                        lw_off = 14 + ihl + 8
                        magic, lw_flags, lw_qos, _enc, _rsv, _svc, _gen = struct.unpack_from(">HBBHHII", frame, lw_off)
                        if magic == 0x4C58:
                            self.lexwire_magic_ok += 1
                            if lw_flags == 0x02:
                                self.lexwire_sealed += 1
                                self._sealed_ways.add((frame[6:12], frame[0:6]))
                            elif (frame[6:12], frame[0:6]) in self._sealed_ways:
                                self.lexwire_clear_sealed += 1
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
            self._send(t, wire)

    def _send(self, t: socket.socket, wire: bytes) -> None:
        """Sends a whole frame or none: a partial one would garble all that follow."""
        tx = self._txbufs.get(t)
        if tx is None:
            return
        if tx:
            if len(tx) < self.TX_LIMIT:
                tx.extend(wire)
            return
        try:
            n = t.send(wire)
        except BlockingIOError:
            n = 0
        except OSError:
            return
        tx.extend(wire[n:])

    def _flush(self, t: socket.socket) -> None:
        tx = self._txbufs.get(t)
        if not tx:
            return
        try:
            del tx[:t.send(tx)]
        except BlockingIOError:
            pass
        except OSError:
            tx.clear()

    def _drop_client(self, c: socket.socket) -> None:
        if c in self._clients:
            self._clients.remove(c)
        self._rxbufs.pop(c, None)
        self._txbufs.pop(c, None)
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
                ready, writable, _ = select.select(rlist, [c for c, tx in self._txbufs.items() if tx], [], 0.02)
            except OSError:
                break
            for s in writable:
                self._flush(s)
            for s in ready:
                if s is not self.srv and s not in self._rxbufs:
                    continue
                if s is self.srv:
                    try:
                        conn, _ = self.srv.accept()
                        conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                        conn.setblocking(False)
                        self._clients.append(conn)
                        self._rxbufs[conn] = bytearray()
                        self._txbufs[conn] = bytearray()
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


def build_config2_iso(work_dir: Path, node_idx: int, ip: str) -> Path:
    src_dir = work_dir / f"cfg2_{node_idx}"
    latest = src_dir / "openstack" / "latest"
    latest.mkdir(parents=True, exist_ok=True)
    (latest / "meta_data.json").write_text(
        f'{{"uuid": "47000000-0000-0000-0000-00000000000{node_idx}", '
        f'"hostname": "lexplex-node{node_idx}", '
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
