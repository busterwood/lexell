#!/usr/bin/env python3
"""Live OVMF End-to-End Rehearsal Gate for LexOS Stage 1 Headless Server.

Builds a real UEFI/GPT Stage 1 dogfood disk image via build_stage1_dogfood.sh,
boots it under OVMF + Limine + lexinit PID 1 via run_stage1_dogfood.sh on
QEMU/KVM with ephemeral host-forwarded TCP ports, and verifies:
  1. Serial shows lexinit server mode + [lexnetcfg] dhcp ip=10.0.2.20.
  2. GET /health.txt -> 200 OK (ok) and GET / -> 200 OK (real lexell-site HTML).
  3. PostgreSQL v3 wire CREATE TABLE / INSERT / SELECT against lexdb (:5432).
  4. If lexmail was staged, GET / -> 200 OK on :8480.
  5. Clean ACPI system_powerdown via QEMU monitor socket (exit code 0) and
     e2fsck -fn == 0 on Partition 2 (LexOSRoot).
"""

from __future__ import annotations

import os
import re
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

KERNEL_POC = Path(__file__).resolve().parent.parent
BUILD_SCRIPT = KERNEL_POC / "scripts" / "build_stage1_dogfood.sh"
RUN_SCRIPT = KERNEL_POC / "scripts" / "run_stage1_dogfood.sh"
SITE_DIR = Path("/home/chris/Work/lexell-site")
LEXMAIL_BIN = Path("/home/chris/Work/lexmail/lexmail")


def pick_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def recv_exact(sock: socket.socket, n: int) -> bytes:
    buf = bytearray()
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise RuntimeError(f"unexpected EOF after {len(buf)}/{n} bytes")
        buf.extend(chunk)
    return bytes(buf)


def http_get(port: int, path: str, timeout: float = 5.0) -> tuple[int, dict[str, str], bytes]:
    with socket.create_connection(("127.0.0.1", port), timeout=timeout) as sock:
        sock.settimeout(timeout)
        req = f"GET {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nConnection: close\r\n\r\n"
        sock.sendall(req.encode("ascii"))
        chunks: list[bytes] = []
        while True:
            try:
                data = sock.recv(8192)
            except TimeoutError:
                break
            if not data:
                break
            chunks.append(data)
            joined = b"".join(chunks)
            if b"\r\n\r\n" in joined:
                hdr, body = joined.split(b"\r\n\r\n", 1)
                m = re.search(rb"Content-Length:\s*(\d+)", hdr, re.IGNORECASE)
                if m and len(body) >= int(m.group(1)):
                    break
        raw = b"".join(chunks)
    if b"\r\n\r\n" not in raw:
        raise RuntimeError(f"incomplete HTTP response for {path}: {raw!r}")
    hdr_raw, body = raw.split(b"\r\n\r\n", 1)
    lines = hdr_raw.decode("latin1").split("\r\n")
    status_line = lines[0]
    parts = status_line.split(" ", 2)
    if len(parts) < 2 or not parts[1].isdigit():
        raise RuntimeError(f"malformed HTTP status line for {path}: {status_line!r}")
    code = int(parts[1])
    headers: dict[str, str] = {}
    for ln in lines[1:]:
        if ":" in ln:
            k, v = ln.split(":", 1)
            headers[k.strip().lower()] = v.strip()
    if "content-length" in headers:
        body = body[: int(headers["content-length"])]
    return code, headers, body


def wait_http(port: int, path: str, deadline: float) -> tuple[int, dict[str, str], bytes]:
    last_err: Exception | None = None
    while time.monotonic() < deadline:
        try:
            code, hdrs, body = http_get(port, path, timeout=5.0)
            return code, hdrs, body
        except Exception as e:
            last_err = e
            time.sleep(0.5)
    raise RuntimeError(f"timed out waiting for HTTP {path} on :{port}: {last_err}")


def pgwire_read_msg(sock: socket.socket) -> tuple[str, bytes]:
    mtype = recv_exact(sock, 1).decode("ascii")
    length = struct.unpack(">I", recv_exact(sock, 4))[0]
    if length < 4:
        raise RuntimeError(f"invalid pgwire message length {length} for {mtype!r}")
    body = recv_exact(sock, length - 4)
    return mtype, body


def pgwire_startup(sock: socket.socket) -> None:
    payload = struct.pack(">I", 196608) + b"user\x00postgres\x00database\x00lexdb\x00\x00"
    sock.sendall(struct.pack(">I", 4 + len(payload)) + payload)
    while True:
        mtype, body = pgwire_read_msg(sock)
        if mtype == "E":
            raise RuntimeError(f"pgwire startup error: {body!r}")
        if mtype == "Z":
            return


def pgwire_query(sock: socket.socket, sql: str) -> tuple[list[list[str | None]], list[str]]:
    q = sql.encode("utf-8") + b"\x00"
    sock.sendall(b"Q" + struct.pack(">I", 4 + len(q)) + q)
    rows: list[list[str | None]] = []
    tags: list[str] = []
    while True:
        mtype, body = pgwire_read_msg(sock)
        if mtype == "D":
            ncols = struct.unpack(">H", body[:2])[0]
            off = 2
            row: list[str | None] = []
            for _ in range(ncols):
                clen = struct.unpack(">i", body[off : off + 4])[0]
                off += 4
                if clen < 0:
                    row.append(None)
                else:
                    row.append(body[off : off + clen].decode("utf-8"))
                    off += clen
            rows.append(row)
        elif mtype == "C":
            tags.append(body.rstrip(b"\x00").decode("utf-8"))
        elif mtype == "E":
            raise RuntimeError(f"pgwire query error on {sql!r}: {body!r}")
        elif mtype == "Z":
            return rows, tags


def extract_part2_and_fsck(img: Path, work_dir: Path) -> None:
    dump = subprocess.check_output(["sfdisk", "-d", str(img)], text=True)
    m = re.search(
        r'start=\s*(\d+),\s*size=\s*(\d+).*?name="LexOSRoot"',
        dump,
    )
    if not m:
        raise RuntimeError(f"cannot locate LexOSRoot partition in:\n{dump}")
    p2_start = m.group(1)
    p2_size = m.group(2)
    p2_img = work_dir / "part2.img"
    subprocess.run(
        [
            "dd",
            f"if={img}",
            f"of={p2_img}",
            "bs=512",
            f"skip={p2_start}",
            f"count={p2_size}",
            "conv=sparse",
            "status=none",
        ],
        check=True,
    )
    res = subprocess.run(
        ["e2fsck", "-fn", str(p2_img)],
        capture_output=True,
        text=True,
    )
    if res.returncode != 0:
        raise RuntimeError(f"e2fsck -fn failed (rc={res.returncode}):\n{res.stdout}\n{res.stderr}")
    print("[stage1-test] e2fsck -fn LexOSRoot: clean (exit 0)")


def send_monitor_cmd(mon_sock: Path, cmd: str, timeout: float = 5.0) -> None:
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        s.settimeout(timeout)
        s.connect(str(mon_sock))
        s.sendall((cmd + "\n").encode("ascii"))
        time.sleep(0.2)


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexos-stage1-test-") as tmp:
        work_dir = Path(tmp)
        img_path = work_dir / "stage1.img"
        mon_sock = work_dir / "stage1.mon"

        build_cmd = ["bash", str(BUILD_SCRIPT), "--out", str(img_path), "--check"]
        if SITE_DIR.is_dir():
            print(f"[stage1-test] using host site dir: {SITE_DIR}")
        has_lexmail = LEXMAIL_BIN.is_file()
        if has_lexmail:
            print(f"[stage1-test] using host lexmail binary: {LEXMAIL_BIN}")
        else:
            print("[stage1-test] lexmail binary not present; skipping lexmail assertion")

        print(f"[stage1-test] building image: {' '.join(build_cmd)}")
        subprocess.run(build_cmd, check=True)

        http_port = pick_free_port()
        mail_port = pick_free_port()
        pg_port = pick_free_port()

        run_cmd = [
            "bash",
            str(RUN_SCRIPT),
            "--image",
            str(img_path),
            "--cpus",
            "4",
            "--mem",
            "1024M",
            "--http-port",
            str(http_port),
            "--mail-port",
            str(mail_port),
            "--pg-port",
            str(pg_port),
            "--monitor",
            str(mon_sock),
        ]
        print(f"[stage1-test] booting QEMU/OVMF: http=:{http_port} mail=:{mail_port} pg=:{pg_port}")

        env = os.environ.copy()
        proc = subprocess.Popen(
            run_cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            stdin=subprocess.PIPE,
            text=True,
            errors="replace",
            env=env,
        )

        log_lines: list[str] = []
        lock = threading.Lock()
        saw_server_mode = threading.Event()
        saw_dhcp_ip = threading.Event()

        def reader() -> None:
            assert proc.stdout is not None
            for line in proc.stdout:
                clean = line.replace("\r", "")
                with lock:
                    log_lines.append(clean)
                if "lexinit" in clean and "server mode" in clean:
                    saw_server_mode.set()
                if "[lexnetcfg] dhcp ip=10.0.2.20" in clean:
                    saw_dhcp_ip.set()

        thr = threading.Thread(target=reader, daemon=True)
        thr.start()

        def dump_log() -> str:
            with lock:
                return "".join(log_lines[-200:])

        try:
            if not saw_server_mode.wait(timeout=90.0):
                raise RuntimeError("timed out waiting for lexinit server mode on serial\n--- serial ---\n" + dump_log())
            print("[stage1-test] PASS 1a: serial showed lexinit server mode")

            if not saw_dhcp_ip.wait(timeout=60.0):
                raise RuntimeError("timed out waiting for [lexnetcfg] dhcp ip=10.0.2.20\n--- serial ---\n" + dump_log())
            print("[stage1-test] PASS 1b: serial showed [lexnetcfg] dhcp ip=10.0.2.20")

            # 2. httpd checks
            deadline = time.monotonic() + 60.0
            code, hdrs, body = wait_http(http_port, "/health.txt", deadline)
            text_body = body.decode("utf-8", errors="replace").strip()
            if code != 200 or text_body != "ok":
                raise RuntimeError(f"GET /health.txt unexpected: {code} {text_body!r}\n--- serial ---\n" + dump_log())
            print(f"[stage1-test] PASS 2a: GET /health.txt -> {code} OK ({text_body!r})")

            code, hdrs, body = wait_http(http_port, "/", time.monotonic() + 30.0)
            root_html = body.decode("utf-8", errors="replace")
            if code != 200 or "<html" not in root_html.lower():
                raise RuntimeError(f"GET / unexpected: {code} hdrs={hdrs} body={root_html[:200]!r}\n--- serial ---\n" + dump_log())
            if SITE_DIR.is_dir() and "lexell" not in root_html.lower():
                raise RuntimeError(f"GET / did not look like lexell-site HTML: {root_html[:300]!r}\n--- serial ---\n" + dump_log())
            print(f"[stage1-test] PASS 2b: GET / -> {code} OK ({len(body)} bytes, content-type={hdrs.get('content-type')})")

            # 3. lexdb PostgreSQL v3 wire checks
            pg_deadline = time.monotonic() + 60.0
            pg_last_err: Exception | None = None
            pg_rows = None
            while time.monotonic() < pg_deadline:
                try:
                    with socket.create_connection(("127.0.0.1", pg_port), timeout=10.0) as pg:
                        pg.settimeout(10.0)
                        pgwire_startup(pg)
                        pgwire_query(pg, "CREATE TABLE stage1_check (id INT, name TEXT);")
                        pgwire_query(pg, "INSERT INTO stage1_check VALUES (1, 'dogfood');")
                        pg_rows, _ = pgwire_query(pg, "SELECT id, name FROM stage1_check;")
                        pg.sendall(b"X\x00\x00\x00\x04")
                    break
                except Exception as e:
                    pg_last_err = e
                    time.sleep(0.5)
            if pg_rows != [["1", "dogfood"]]:
                raise RuntimeError(f"lexdb pgwire query failed/mismatch: rows={pg_rows!r} err={pg_last_err}\n--- serial ---\n" + dump_log())
            print(f"[stage1-test] PASS 3: lexdb pgwire CREATE/INSERT/SELECT -> {pg_rows}")

            # 4. lexmail check (if staged)
            if has_lexmail:
                code, hdrs, body = wait_http(mail_port, "/", time.monotonic() + 60.0)
                if code != 200 or len(body) == 0:
                    raise RuntimeError(f"lexmail GET / unexpected: {code} len={len(body)}\n--- serial ---\n" + dump_log())
                print(f"[stage1-test] PASS 4: lexmail GET / -> {code} OK ({len(body)} bytes)")

            # 5. Clean ACPI shutdown
            print("[stage1-test] sending system_powerdown via QEMU monitor...")
            send_monitor_cmd(mon_sock, "system_powerdown")
            try:
                rc = proc.wait(timeout=45.0)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=5.0)
                raise RuntimeError("timed out waiting for ACPI system_powerdown\n--- serial ---\n" + dump_log())
            thr.join(timeout=5.0)
            if rc != 0:
                raise RuntimeError(f"QEMU exited with rc={rc} after system_powerdown\n--- serial ---\n" + dump_log())
            print(f"[stage1-test] PASS 5a: clean ACPI shutdown (rc={rc})")

            extract_part2_and_fsck(img_path, work_dir)
            print("[stage1-test] PASS 5b: all Stage 1 dogfood checks passed!")
            return 0
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait(timeout=5.0)


if __name__ == "__main__":
    sys.exit(main())
