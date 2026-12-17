#!/usr/bin/env python3
"""Concurrent asyncio + ThreadPoolExecutor HTTP/TLS 1.3 + SQLite/ext4 server & client."""

from __future__ import annotations

import asyncio
from concurrent.futures import ThreadPoolExecutor
import fcntl
import json
import os
import platform
import socket
import sqlite3
import ssl
import sys
import threading
import time
from urllib.parse import parse_qs

HTTP_HOST = "127.0.0.1"
HTTP_PORT = int(os.environ.get("PY_HTTP_PORT", "8082"))
HTTPS_HOST = "127.0.0.1"
HTTPS_PORT = int(os.environ.get("PY_HTTPS_PORT", "8445"))

CA_BUNDLE_PATH = os.environ.get("SSL_CERT_FILE", "/etc/ssl/certs/ca-certificates.crt")
SERVER_CERT_PATH = os.environ.get("PY_SERVER_CERT", "/etc/ssl/certs/server.crt")
SERVER_KEY_PATH = os.environ.get("PY_SERVER_KEY", "/etc/ssl/private/server.key")
DB_PATH = os.environ.get("PY_DB_PATH", "/mnt/data/py314.db")
DB_LOCK_PATH = os.environ.get("PY_DB_LOCK_PATH", "/mnt/data/py314.db.lock")
SERVER_WORKERS = int(os.environ.get("PY_WORKERS", "8"))
CLIENT_CONCURRENCY = int(os.environ.get("PY_CLIENT_CONCURRENCY", "12"))


def hot_compute(iterations: int, seed: int) -> int:
    acc = seed & 0x7FFF_FFFF
    for i in range(iterations):
        acc = ((acc * 1_103_515_245 + 12_345) ^ (i << 3)) & 0x7FFF_FFFF
    return acc


class ServerState:
    def __init__(self) -> None:
        self._lock = threading.Lock()
        self.req_count = 0
        self.tids: set[int] = set()
        self.shutdown_event = asyncio.Event()

    def record_hit(self, tid: int | None = None) -> tuple[int, int, int]:
        eff_tid = tid if tid is not None else threading.get_native_id()
        with self._lock:
            self.req_count += 1
            self.tids.add(eff_tid)
            return self.req_count, eff_tid, len(self.tids)

    def distinct_tid_count(self) -> int:
        with self._lock:
            return len(self.tids)


def _init_db() -> None:
    os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)
    for p in (DB_PATH, DB_PATH + "-journal", DB_PATH + "-wal", DB_PATH + "-shm", DB_LOCK_PATH):
        if os.path.exists(p):
            os.unlink(p)
    lock_fd = os.open(DB_LOCK_PATH, os.O_CREAT | os.O_RDWR, 0o644)
    try:
        fcntl.flock(lock_fd, fcntl.LOCK_EX)
        conn = sqlite3.connect(DB_PATH, timeout=30.0)
        try:
            conn.execute("PRAGMA journal_mode=DELETE")
            conn.execute("PRAGMA synchronous=FULL")
            conn.execute(
                "CREATE TABLE IF NOT EXISTS items ("
                "id INTEGER PRIMARY KEY AUTOINCREMENT, "
                "seq INTEGER NOT NULL, "
                "source TEXT NOT NULL, "
                "tid INTEGER NOT NULL)"
            )
            conn.commit()
        finally:
            conn.close()
    finally:
        fcntl.flock(lock_fd, fcntl.LOCK_UN)
        os.close(lock_fd)


def _db_insert_worker(seq: int, source: str, state: ServerState) -> tuple[int, int, int]:
    tid = threading.get_native_id()
    state.record_hit(tid)
    lock_fd = os.open(DB_LOCK_PATH, os.O_CREAT | os.O_RDWR, 0o644)
    try:
        fcntl.flock(lock_fd, fcntl.LOCK_EX)
        conn = sqlite3.connect(DB_PATH, timeout=30.0, isolation_level=None)
        try:
            conn.execute("PRAGMA synchronous=FULL")
            conn.execute("BEGIN IMMEDIATE")
            cur = conn.execute(
                "INSERT INTO items (seq, source, tid) VALUES (?, ?, ?)",
                (seq, source, tid),
            )
            row_id = int(cur.lastrowid or 0)
            count = int(conn.execute("SELECT COUNT(*) FROM items").fetchone()[0])
            conn.execute("COMMIT")
            return row_id, count, tid
        except BaseException:
            try:
                conn.execute("ROLLBACK")
            except sqlite3.Error:
                pass
            raise
        finally:
            conn.close()
    finally:
        fcntl.flock(lock_fd, fcntl.LOCK_UN)
        os.close(lock_fd)


def _db_select_worker(state: ServerState) -> tuple[int, int, int]:
    tid = threading.get_native_id()
    state.record_hit(tid)
    lock_fd = os.open(DB_LOCK_PATH, os.O_CREAT | os.O_RDWR, 0o644)
    try:
        fcntl.flock(lock_fd, fcntl.LOCK_SH)
        conn = sqlite3.connect(DB_PATH, timeout=30.0)
        try:
            row = conn.execute("SELECT COUNT(*), COALESCE(MAX(id), 0) FROM items").fetchone()
            return int(row[0]), int(row[1]), tid
        finally:
            conn.close()
    finally:
        fcntl.flock(lock_fd, fcntl.LOCK_UN)
        os.close(lock_fd)


def _compute_worker(iters: int, seed: int, state: ServerState) -> tuple[int, int]:
    tid = threading.get_native_id()
    state.record_hit(tid)
    return hot_compute(iters, seed), tid


async def read_http_request(
    reader: asyncio.StreamReader,
) -> tuple[str, str, str, bytes] | None:
    try:
        req_line = await reader.readline()
    except (ConnectionResetError, BrokenPipeError, ssl.SSLError, EOFError):
        return None
    if not req_line:
        return None

    parts = req_line.decode("latin-1").strip().split(" ", 2)
    if len(parts) < 2:
        return None

    method = parts[0].upper()
    raw_target = parts[1]
    if "?" in raw_target:
        path, query = raw_target.split("?", 1)
    else:
        path, query = raw_target, ""

    content_length = 0
    while True:
        line = await reader.readline()
        if not line:
            break
        text = line.decode("latin-1").rstrip("\r\n")
        if text == "":
            break
        if ":" in text:
            k, v = text.split(":", 1)
            if k.strip().lower() == "content-length":
                content_length = int(v.strip())

    body = await reader.readexactly(content_length) if content_length > 0 else b""
    return method, path, query, body


async def write_http_response(
    writer: asyncio.StreamWriter,
    status_code: int,
    status_text: str,
    payload: dict,
) -> None:
    body = json.dumps(payload).encode("utf-8")
    header = (
        f"HTTP/1.1 {status_code} {status_text}\r\n"
        f"Content-Type: application/json\r\n"
        f"Content-Length: {len(body)}\r\n"
        f"Connection: close\r\n"
        f"\r\n"
    ).encode("ascii")
    writer.write(header + body)
    await writer.drain()


async def handle_client(
    reader: asyncio.StreamReader,
    writer: asyncio.StreamWriter,
    is_tls: bool,
    state: ServerState,
    executor: ThreadPoolExecutor,
) -> None:
    loop = asyncio.get_running_loop()
    try:
        req = await read_http_request(reader)
        if req is None:
            return
        method, path, query, body = req

        if method == "GET" and path == "/health":
            cnt, tid, distinct_tids = state.record_hit()
            await write_http_response(writer, 200, "OK", {
                "status": "ok",
                "python_version": platform.python_version(),
                "openssl_version": ssl.OPENSSL_VERSION,
                "pid": os.getpid(),
                "tid": tid,
                "count": cnt,
                "distinct_tids": distinct_tids,
                "tls": is_tls,
            })
        elif method == "POST" and path == "/db":
            seq = 0
            if body:
                try:
                    data = json.loads(body.decode("utf-8"))
                    seq = int(data.get("seq", 0))
                except Exception:
                    seq = 0
            elif query:
                qs = parse_qs(query)
                if "seq" in qs:
                    seq = int(qs["seq"][0])
            source = "https" if is_tls else "http"
            row_id, count, tid = await loop.run_in_executor(
                executor, _db_insert_worker, seq, source, state
            )
            await write_http_response(writer, 200, "OK", {
                "status": "ok",
                "id": row_id,
                "count": count,
                "tid": tid,
                "pid": os.getpid(),
            })
        elif method == "GET" and path == "/db":
            count, max_id, tid = await loop.run_in_executor(
                executor, _db_select_worker, state
            )
            await write_http_response(writer, 200, "OK", {
                "status": "ok",
                "count": count,
                "max_id": max_id,
                "tid": tid,
                "distinct_tids": state.distinct_tid_count(),
            })
        elif method == "GET" and path == "/compute":
            qs = parse_qs(query)
            iters = int(qs.get("n", ["200"])[0])
            seed = int(qs.get("seed", ["42"])[0])
            res, tid = await loop.run_in_executor(
                executor, _compute_worker, iters, seed, state
            )
            await write_http_response(writer, 200, "OK", {
                "status": "ok",
                "result": res,
                "tid": tid,
                "pid": os.getpid(),
            })
        elif method == "POST" and path == "/shutdown":
            await write_http_response(writer, 200, "OK", {
                "status": "shutting_down",
                "distinct_tids": state.distinct_tid_count(),
            })
            state.shutdown_event.set()
        else:
            await write_http_response(writer, 404, "Not Found", {
                "error": "not_found",
                "path": path,
            })
    except Exception as exc:
        try:
            await write_http_response(writer, 500, "Internal Server Error", {
                "error": f"{type(exc).__name__}: {exc}",
            })
        except Exception:
            pass
    finally:
        try:
            writer.close()
            await writer.wait_closed()
        except Exception:
            pass


async def run_server_async() -> None:
    _init_db()

    ssl_ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ssl_ctx.minimum_version = ssl.TLSVersion.TLSv1_3
    ssl_ctx.load_cert_chain(certfile=SERVER_CERT_PATH, keyfile=SERVER_KEY_PATH)

    state = ServerState()
    executor = ThreadPoolExecutor(max_workers=SERVER_WORKERS, thread_name_prefix="py314-worker")

    http_srv = await asyncio.start_server(
        lambda r, w: handle_client(r, w, False, state, executor),
        HTTP_HOST,
        HTTP_PORT,
        family=socket.AF_INET,
        backlog=128,
        reuse_address=True,
    )
    https_srv = await asyncio.start_server(
        lambda r, w: handle_client(r, w, True, state, executor),
        HTTPS_HOST,
        HTTPS_PORT,
        ssl=ssl_ctx,
        family=socket.AF_INET,
        backlog=128,
        reuse_address=True,
    )

    print(
        f"[python314_srv] listening http={HTTP_HOST}:{HTTP_PORT} "
        f"https={HTTPS_HOST}:{HTTPS_PORT} python={platform.python_version()} "
        f"openssl={ssl.OPENSSL_VERSION} workers={SERVER_WORKERS}",
        flush=True,
    )

    await state.shutdown_event.wait()

    http_srv.close()
    https_srv.close()
    await http_srv.wait_closed()
    await https_srv.wait_closed()
    executor.shutdown(wait=True)
    print("[python314_srv] clean shutdown", flush=True)


async def send_request(
    method: str,
    path: str,
    use_tls: bool,
    ssl_ctx: ssl.SSLContext | None = None,
    body_obj: dict | None = None,
) -> tuple[int, dict, str | None]:
    host = HTTPS_HOST if use_tls else HTTP_HOST
    port = HTTPS_PORT if use_tls else HTTP_PORT

    if use_tls:
        reader, writer = await asyncio.open_connection(
            host,
            port,
            ssl=ssl_ctx,
            server_hostname="localhost",
            family=socket.AF_INET,
        )
        ssl_obj = writer.get_extra_info("ssl_object")
        ssl_ver = ssl_obj.version() if ssl_obj is not None else None
        if ssl_ver != "TLSv1.3":
            writer.close()
            raise RuntimeError(f"Expected TLSv1.3, got {ssl_ver!r}")
    else:
        reader, writer = await asyncio.open_connection(
            host,
            port,
            family=socket.AF_INET,
        )
        ssl_ver = None

    try:
        body_bytes = json.dumps(body_obj).encode("utf-8") if body_obj is not None else b""
        req = (
            f"{method} {path} HTTP/1.1\r\n"
            f"Host: localhost:{port}\r\n"
            f"Content-Type: application/json\r\n"
            f"Content-Length: {len(body_bytes)}\r\n"
            f"Connection: close\r\n"
            f"\r\n"
        ).encode("ascii") + body_bytes
        writer.write(req)
        await writer.drain()

        status_line = await reader.readline()
        if not status_line:
            raise RuntimeError(f"Empty HTTP response for {method} {path}")
        status = int(status_line.decode("latin-1").split(" ", 2)[1])

        content_length: int | None = None
        while True:
            line = await reader.readline()
            if not line:
                break
            text = line.decode("latin-1").rstrip("\r\n")
            if text == "":
                break
            if ":" in text:
                k, v = text.split(":", 1)
                if k.strip().lower() == "content-length":
                    content_length = int(v.strip())

        if content_length is not None:
            resp_body = await reader.readexactly(content_length)
        else:
            resp_body = await reader.read()
        return status, json.loads(resp_body.decode("utf-8")), ssl_ver
    finally:
        try:
            writer.close()
            await writer.wait_closed()
        except Exception:
            pass


async def wait_for_servers(ssl_ctx: ssl.SSLContext) -> None:
    deadline = time.monotonic() + 15.0
    last_err = ""
    while True:
        try:
            st_http, _b1, _ = await send_request("GET", "/health", use_tls=False)
            st_https, _b2, ver = await send_request("GET", "/health", use_tls=True, ssl_ctx=ssl_ctx)
            if st_http == 200 and st_https == 200 and ver == "TLSv1.3":
                return
            last_err = f"http={st_http} https={st_https} ver={ver}"
        except Exception as exc:
            last_err = f"{type(exc).__name__}: {exc}"
        if time.monotonic() >= deadline:
            raise RuntimeError(f"Timeout waiting for python314_srv: last_err={last_err}")
        await asyncio.sleep(0.005)


async def run_client_async() -> None:
    ssl_ctx = ssl.create_default_context(cafile=CA_BUNDLE_PATH)
    ssl_ctx.minimum_version = ssl.TLSVersion.TLSv1_3

    await wait_for_servers(ssl_ctx)

    sem = asyncio.Semaphore(CLIENT_CONCURRENCY)
    ok_count = 0
    http_ok = 0
    https_ok = 0
    errors: list[str] = []
    py_ver = ""

    async def run_one(i: int) -> None:
        nonlocal ok_count, http_ok, https_ok, py_ver
        use_tls = (i % 2) == 1
        kind = (i // 2) % 4
        async with sem:
            try:
                if kind in (0, 1):
                    st, data, _ver = await send_request("GET", "/health", use_tls=use_tls, ssl_ctx=ssl_ctx)
                    if st != 200 or data.get("status") != "ok":
                        raise RuntimeError(f"health bad status={st} data={data}")
                    if not str(data.get("python_version", "")).startswith("3.14."):
                        raise RuntimeError(f"unexpected python_version={data.get('python_version')!r}")
                    py_ver = str(data["python_version"])
                elif kind == 2:
                    seed = 100 + i
                    iters = 200
                    exp = hot_compute(iters, seed)
                    st, data, _ver = await send_request(
                        "GET", f"/compute?n={iters}&seed={seed}", use_tls=use_tls, ssl_ctx=ssl_ctx
                    )
                    if st != 200 or data.get("result") != exp:
                        raise RuntimeError(f"compute mismatch status={st} got={data.get('result')} exp={exp}")
                else:
                    st, data, _ver = await send_request(
                        "POST", "/db", use_tls=use_tls, ssl_ctx=ssl_ctx, body_obj={"seq": i}
                    )
                    if st != 200 or data.get("status") != "ok" or int(data.get("id", 0)) < 1:
                        raise RuntimeError(f"POST /db failed status={st} data={data}")

                ok_count += 1
                if use_tls:
                    https_ok += 1
                else:
                    http_ok += 1
            except Exception as exc:
                errors.append(f"req {i} (kind={kind}, tls={use_tls}): {type(exc).__name__}: {exc}")

    await asyncio.gather(*(run_one(i) for i in range(200)))

    if errors or ok_count != 200 or http_ok != 100 or https_ok != 100:
        raise RuntimeError(
            f"Python client load errors (ok={ok_count}/200 http={http_ok} https={https_ok}): {errors[:5]}"
        )

    st_db, db_data, ver_db = await send_request("GET", "/db", use_tls=True, ssl_ctx=ssl_ctx)
    if st_db != 200 or db_data.get("count") != 50 or ver_db != "TLSv1.3":
        raise RuntimeError(f"GET /db verification failed: st={st_db} ver={ver_db} data={db_data}")

    st_sd, sd_data, _ = await send_request("POST", "/shutdown", use_tls=True, ssl_ctx=ssl_ctx)
    if st_sd != 200:
        raise RuntimeError(f"POST /shutdown failed status={st_sd} data={sd_data}")

    distinct_tids = max(int(db_data.get("distinct_tids", 0)), int(sd_data.get("distinct_tids", 0)))
    print(
        f"[python314_client] GATE65B_PYTHON_CLIENT_PASS total=200 ok={ok_count} "
        f"http={http_ok} https_tls13={https_ok} db_rows={db_data['count']} "
        f"python_version={py_ver} tls_version={ver_db} distinct_tids={distinct_tids}",
        flush=True,
    )


def main() -> int:
    if "--client" in sys.argv[1:]:
        asyncio.run(run_client_async())
    else:
        asyncio.run(run_server_async())
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
