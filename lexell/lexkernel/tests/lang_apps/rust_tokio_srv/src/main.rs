use axum::{
    body::Bytes,
    extract::State,
    http::StatusCode,
    response::IntoResponse,
    routing::{get, post},
    Json, Router,
};
use http_body_util::{BodyExt, Full};
use hyper::{Method, Request};
use hyper_util::rt::{TokioExecutor, TokioIo};
use hyper_util::server::conn::auto::Builder as ServerBuilder;
use hyper_util::service::TowerToHyperService;
use parking_lot::{Mutex, RwLock};
use ring::digest;
use rustls::pki_types::{CertificateDer, PrivateKeyDer, ServerName};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};
use std::fs::File;
use std::io::BufReader;
use std::path::Path;
use std::sync::Arc;
use std::time::Duration;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::{TcpListener, TcpStream};
use tokio::sync::{watch, Semaphore};
use tokio::task::JoinSet;
use tokio_rustls::{TlsAcceptor, TlsConnector};

const HTTP_ADDR: &str = "127.0.0.1:8080";
const HTTPS_ADDR: &str = "127.0.0.1:8443";
const LEXDB_ADDR: &str = "127.0.0.1:5432";
const CA_BUNDLE_PATH: &str = "/etc/ssl/certs/ca-certificates.crt";
const SERVER_CERT_PATH: &str = "/etc/ssl/certs/server.crt";
const SERVER_KEY_PATH: &str = "/etc/ssl/private/server.key";

struct AppState {
    counter: Mutex<u64>,
    fs_ops: Mutex<u64>,
    db_ops: Mutex<u64>,
    cpu_hits: RwLock<BTreeMap<i32, u64>>,
    tid_hits: RwLock<BTreeSet<i64>>,
    shutdown_tx: watch::Sender<bool>,
}

#[derive(Serialize, Deserialize)]
struct HealthResp {
    status: String,
    tid: i64,
    cpu: i32,
    count: u64,
    distinct_cpus: usize,
    distinct_tids: usize,
}

#[derive(Serialize, Deserialize)]
struct FsResp {
    status: String,
    path: String,
    len: usize,
    sha256: String,
}

#[derive(Serialize, Deserialize)]
struct DbResp {
    status: String,
    seq: u64,
    count: String,
    sum: String,
}

#[derive(Serialize, Deserialize)]
struct StatsResp {
    counter: u64,
    fs_ops: u64,
    db_ops: u64,
    cpus: Vec<i32>,
    tids: Vec<i64>,
}

fn hex_lower(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        use std::fmt::Write;
        let _ = write!(&mut out, "{:02x}", b);
    }
    out
}

fn current_tid_and_cpu() -> (i64, i32) {
    unsafe {
        let tid = libc::syscall(libc::SYS_gettid) as i64;
        let cpu = libc::sched_getcpu();
        (tid, cpu)
    }
}

async fn health_handler(State(state): State<Arc<AppState>>) -> impl IntoResponse {
    let (tid, cpu) = current_tid_and_cpu();
    let count = {
        let mut g = state.counter.lock();
        *g += 1;
        *g
    };
    {
        let mut cpus = state.cpu_hits.write();
        *cpus.entry(cpu).or_insert(0) += 1;
    }
    {
        let mut tids = state.tid_hits.write();
        tids.insert(tid);
    }
    let distinct_cpus = state.cpu_hits.read().len();
    let distinct_tids = state.tid_hits.read().len();
    Json(HealthResp {
        status: "ok".to_string(),
        tid,
        cpu,
        count,
        distinct_cpus,
        distinct_tids,
    })
}

async fn fs_handler(State(state): State<Arc<AppState>>, body: Bytes) -> Result<Json<FsResp>, (StatusCode, String)> {
    let (tid, cpu) = current_tid_and_cpu();
    {
        state.cpu_hits.write().entry(cpu).and_modify(|v| *v += 1).or_insert(1);
        state.tid_hits.write().insert(tid);
    }
    let seq = {
        let mut g = state.fs_ops.lock();
        *g += 1;
        *g
    };
    let expected_sha = hex_lower(digest::digest(&digest::SHA256, &body).as_ref());
    let path = format!("/mnt/data/item_{}.bin", seq);

    let mut file = tokio::fs::OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(true)
        .open(&path)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, format!("open write {path}: {e}")))?;
    file.write_all(&body)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, format!("write {path}: {e}")))?;
    file.sync_all()
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, format!("fsync {path}: {e}")))?;
    drop(file);

    let readback = tokio::fs::read(&path)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, format!("readback {path}: {e}")))?;
    let got_sha = hex_lower(digest::digest(&digest::SHA256, &readback).as_ref());
    if readback.len() != body.len() || got_sha != expected_sha {
        return Err((
            StatusCode::INTERNAL_SERVER_ERROR,
            format!("sha mismatch: expected {expected_sha}, got {got_sha}"),
        ));
    }

    Ok(Json(FsResp {
        status: "ok".to_string(),
        path,
        len: readback.len(),
        sha256: got_sha,
    }))
}

async fn pgwire_read_msg(stream: &mut TcpStream) -> Result<(u8, Vec<u8>), String> {
    let mut hdr = [0u8; 5];
    stream.read_exact(&mut hdr).await.map_err(|e| format!("pg read hdr: {e}"))?;
    let mtype = hdr[0];
    let len = u32::from_be_bytes([hdr[1], hdr[2], hdr[3], hdr[4]]) as usize;
    if len < 4 || len > 16 * 1024 * 1024 {
        return Err(format!("invalid pgwire msg len: {len}"));
    }
    let mut body = vec![0u8; len - 4];
    if len > 4 {
        stream.read_exact(&mut body).await.map_err(|e| format!("pg read body: {e}"))?;
    }
    Ok((mtype, body))
}

async fn pgwire_startup(stream: &mut TcpStream) -> Result<(), String> {
    let mut payload = Vec::new();
    payload.extend_from_slice(&196608u32.to_be_bytes());
    payload.extend_from_slice(b"user\0postgres\0database\0lexdb\0\0");
    let total_len = (4 + payload.len()) as u32;
    let mut msg = Vec::with_capacity(4 + payload.len());
    msg.extend_from_slice(&total_len.to_be_bytes());
    msg.extend_from_slice(&payload);
    stream.write_all(&msg).await.map_err(|e| format!("pg startup write: {e}"))?;
    loop {
        let (mtype, body) = pgwire_read_msg(stream).await?;
        match mtype {
            b'E' => return Err(format!("pg startup error: {}", String::from_utf8_lossy(&body))),
            b'Z' => return Ok(()),
            _ => {}
        }
    }
}

async fn pgwire_query(stream: &mut TcpStream, sql: &str) -> Result<Vec<Vec<Option<String>>>, String> {
    let mut q = sql.as_bytes().to_vec();
    q.push(0);
    let len = (4 + q.len()) as u32;
    let mut msg = Vec::with_capacity(5 + q.len());
    msg.push(b'Q');
    msg.extend_from_slice(&len.to_be_bytes());
    msg.extend_from_slice(&q);
    stream.write_all(&msg).await.map_err(|e| format!("pg query write: {e}"))?;

    let mut rows = Vec::new();
    loop {
        let (mtype, body) = pgwire_read_msg(stream).await?;
        match mtype {
            b'D' => {
                if body.len() < 2 {
                    return Err("short DataRow".to_string());
                }
                let ncols = u16::from_be_bytes([body[0], body[1]]) as usize;
                let mut off = 2usize;
                let mut row = Vec::with_capacity(ncols);
                for _ in 0..ncols {
                    if off + 4 > body.len() {
                        return Err("truncated col len".to_string());
                    }
                    let clen = i32::from_be_bytes([body[off], body[off + 1], body[off + 2], body[off + 3]]);
                    off += 4;
                    if clen < 0 {
                        row.push(None);
                    } else {
                        let clen = clen as usize;
                        if off + clen > body.len() {
                            return Err("truncated col data".to_string());
                        }
                        let val = String::from_utf8_lossy(&body[off..off + clen]).to_string();
                        off += clen;
                        row.push(Some(val));
                    }
                }
                rows.push(row);
            }
            b'E' => return Err(format!("pg query error on `{sql}`: {}", String::from_utf8_lossy(&body))),
            b'Z' => return Ok(rows),
            _ => {}
        }
    }
}

async fn pgwire_terminate(stream: &mut TcpStream) {
    let _ = stream.write_all(b"X\x00\x00\x00\x04").await;
}

async fn db_handler(State(state): State<Arc<AppState>>) -> Result<Json<DbResp>, (StatusCode, String)> {
    let (tid, cpu) = current_tid_and_cpu();
    {
        state.cpu_hits.write().entry(cpu).and_modify(|v| *v += 1).or_insert(1);
        state.tid_hits.write().insert(tid);
    }
    let seq = {
        let mut g = state.db_ops.lock();
        *g += 1;
        *g
    };

    let mut stream = tokio::time::timeout(Duration::from_secs(2), TcpStream::connect(LEXDB_ADDR))
        .await
        .map_err(|_| (StatusCode::BAD_GATEWAY, format!("timeout connect {LEXDB_ADDR} seq={seq}")))?
        .map_err(|e| (StatusCode::BAD_GATEWAY, format!("connect {LEXDB_ADDR}: {e}")))?;
    tokio::time::timeout(Duration::from_secs(2), pgwire_startup(&mut stream))
        .await
        .map_err(|_| (StatusCode::BAD_GATEWAY, format!("timeout pgwire_startup seq={seq}")))?
        .map_err(|e| (StatusCode::BAD_GATEWAY, e))?;
    let ins_sql = format!("INSERT INTO g64_items VALUES ({seq}, 'tokio', 10);");
    tokio::time::timeout(Duration::from_secs(2), pgwire_query(&mut stream, &ins_sql))
        .await
        .map_err(|_| (StatusCode::BAD_GATEWAY, format!("timeout pgwire_insert seq={seq}")))?
        .map_err(|e| (StatusCode::BAD_GATEWAY, e))?;
    let rows = tokio::time::timeout(Duration::from_secs(2), pgwire_query(&mut stream, "SELECT COUNT(*), SUM(val) FROM g64_items;"))
        .await
        .map_err(|_| (StatusCode::BAD_GATEWAY, format!("timeout pgwire_select seq={seq}")))?
        .map_err(|e| (StatusCode::BAD_GATEWAY, e))?;
    pgwire_terminate(&mut stream).await;

    let first = rows
        .first()
        .ok_or_else(|| (StatusCode::BAD_GATEWAY, "empty SELECT result".to_string()))?;
    let count = first.first().and_then(|v| v.clone()).unwrap_or_default();
    let sum = first.get(1).and_then(|v| v.clone()).unwrap_or_default();

    Ok(Json(DbResp {
        status: "ok".to_string(),
        seq,
        count,
        sum,
    }))
}

async fn stats_handler(State(state): State<Arc<AppState>>) -> impl IntoResponse {
    let counter = *state.counter.lock();
    let fs_ops = *state.fs_ops.lock();
    let db_ops = *state.db_ops.lock();
    let cpus: Vec<i32> = state.cpu_hits.read().keys().copied().collect();
    let tids: Vec<i64> = state.tid_hits.read().iter().copied().collect();
    Json(StatsResp {
        counter,
        fs_ops,
        db_ops,
        cpus,
        tids,
    })
}

async fn shutdown_handler(State(state): State<Arc<AppState>>) -> impl IntoResponse {
    let _ = state.shutdown_tx.send(true);
    Json(serde_json::json!({ "status": "shutting_down" }))
}

fn load_certs(path: &Path) -> Result<Vec<CertificateDer<'static>>, String> {
    let f = File::open(path).map_err(|e| format!("open {}: {e}", path.display()))?;
    let mut rd = BufReader::new(f);
    rustls_pemfile::certs(&mut rd)
        .collect::<Result<Vec<_>, _>>()
        .map_err(|e| format!("parse certs {}: {e}", path.display()))
}

fn load_private_key(path: &Path) -> Result<PrivateKeyDer<'static>, String> {
    let f = File::open(path).map_err(|e| format!("open {}: {e}", path.display()))?;
    let mut rd = BufReader::new(f);
    rustls_pemfile::private_key(&mut rd)
        .map_err(|e| format!("parse key {}: {e}", path.display()))?
        .ok_or_else(|| format!("no private key in {}", path.display()))
}

fn load_root_store(ca_path: &Path) -> Result<rustls::RootCertStore, String> {
    let certs = load_certs(ca_path)?;
    let mut store = rustls::RootCertStore::empty();
    let (added, _ignored) = store.add_parsable_certificates(certs);
    if added == 0 {
        return Err(format!("0 certs loaded from {}", ca_path.display()));
    }
    Ok(store)
}

async fn init_lexdb_table() -> Result<(), String> {
    let mut last_err = String::new();
    for _ in 0..100 {
        match TcpStream::connect(LEXDB_ADDR).await {
            Ok(mut stream) => {
                pgwire_startup(&mut stream).await?;
                pgwire_query(&mut stream, "CREATE TABLE g64_items (id INT, note TEXT, val INT);").await?;
                pgwire_terminate(&mut stream).await;
                return Ok(());
            }
            Err(e) => {
                last_err = e.to_string();
                tokio::time::sleep(Duration::from_millis(50)).await;
            }
        }
    }
    Err(format!("timeout connecting to LexDB at {LEXDB_ADDR}: {last_err}"))
}

async fn run_server() -> Result<(), String> {
    let root_store = load_root_store(Path::new(CA_BUNDLE_PATH))?;
    let ca_count = root_store.len();

    let certs = load_certs(Path::new(SERVER_CERT_PATH))?;
    let key = load_private_key(Path::new(SERVER_KEY_PATH))?;
    let provider = Arc::new(rustls::crypto::ring::default_provider());
    let server_cfg = rustls::ServerConfig::builder_with_provider(provider)
        .with_protocol_versions(&[&rustls::version::TLS13])
        .map_err(|e| format!("ServerConfig versions: {e}"))?
        .with_no_client_auth()
        .with_single_cert(certs, key)
        .map_err(|e| format!("ServerConfig: {e}"))?;
    let tls_acceptor = TlsAcceptor::from(Arc::new(server_cfg));

    tokio::fs::create_dir_all("/mnt/data")
        .await
        .map_err(|e| format!("create_dir_all /mnt/data: {e}"))?;

    init_lexdb_table().await?;

    let (shutdown_tx, mut shutdown_rx) = watch::channel(false);
    let state = Arc::new(AppState {
        counter: Mutex::new(0),
        fs_ops: Mutex::new(0),
        db_ops: Mutex::new(0),
        cpu_hits: RwLock::new(BTreeMap::new()),
        tid_hits: RwLock::new(BTreeSet::new()),
        shutdown_tx,
    });

    let app = Router::new()
        .route("/health", get(health_handler))
        .route("/fs", post(fs_handler))
        .route("/db", get(db_handler))
        .route("/stats", get(stats_handler))
        .route("/shutdown", post(shutdown_handler))
        .with_state(state);

    let http_listener = TcpListener::bind(HTTP_ADDR)
        .await
        .map_err(|e| format!("bind {HTTP_ADDR}: {e}"))?;
    let https_listener = TcpListener::bind(HTTPS_ADDR)
        .await
        .map_err(|e| format!("bind {HTTPS_ADDR}: {e}"))?;

    let workers = std::env::var("TOKIO_WORKERS").unwrap_or_else(|_| "6".to_string());
    println!(
        "[rust_tokio_srv] listening http={} https={} workers={} ca_certs={}",
        HTTP_ADDR, HTTPS_ADDR, workers, ca_count
    );

    let app_http = app.clone();
    let mut rx_http = shutdown_rx.clone();
    let http_task = tokio::spawn(async move {
        loop {
            tokio::select! {
                _ = rx_http.changed() => {
                    if *rx_http.borrow() { break; }
                }
                res = http_listener.accept() => {
                    let (stream, _) = match res {
                        Ok(v) => v,
                        Err(e) => {
                            eprintln!("[rust_tokio_srv] http accept err: {e}");
                            continue;
                        }
                    };
                    let svc = TowerToHyperService::new(app_http.clone());
                    tokio::spawn(async move {
                        let io = TokioIo::new(stream);
                        let _ = ServerBuilder::new(TokioExecutor::new())
                            .serve_connection(io, svc)
                            .await;
                    });
                }
            }
        }
    });

    let app_https = app.clone();
    let mut rx_https = shutdown_rx.clone();
    let https_task = tokio::spawn(async move {
        loop {
            tokio::select! {
                _ = rx_https.changed() => {
                    if *rx_https.borrow() { break; }
                }
                res = https_listener.accept() => {
                    let (stream, _) = match res {
                        Ok(v) => v,
                        Err(e) => {
                            eprintln!("[rust_tokio_srv] https accept err: {e}");
                            continue;
                        }
                    };
                    let acceptor = tls_acceptor.clone();
                    let svc = TowerToHyperService::new(app_https.clone());
                    tokio::spawn(async move {
                        match acceptor.accept(stream).await {
                            Ok(tls_stream) => {
                                let io = TokioIo::new(tls_stream);
                                let _ = ServerBuilder::new(TokioExecutor::new())
                                    .serve_connection(io, svc)
                                    .await;
                            }
                            Err(e) => {
                                eprintln!("[rust_tokio_srv] tls accept err: {e}");
                            }
                        }
                    });
                }
            }
        }
    });

    let _ = shutdown_rx.wait_for(|v| *v).await;
    tokio::time::sleep(Duration::from_millis(50)).await;
    http_task.abort();
    https_task.abort();
    let _ = http_task.await;
    let _ = https_task.await;
    println!("[rust_tokio_srv] clean shutdown");
    Ok(())
}

async fn send_http_request(
    method: Method,
    path: &str,
    body: Vec<u8>,
    tls: Option<&TlsConnector>,
    stage: &mut &'static str,
) -> Result<(u16, Vec<u8>), String> {
    let addr = if tls.is_some() { HTTPS_ADDR } else { HTTP_ADDR };
    *stage = "tcp_connect";
    let tcp = TcpStream::connect(addr)
        .await
        .map_err(|e| format!("connect {addr}: {e}"))?;
    let req = Request::builder()
        .method(method)
        .uri(path)
        .header("Host", "localhost")
        .header("Connection", "close")
        .body(Full::new(Bytes::from(body)))
        .map_err(|e| format!("build req: {e}"))?;

    let resp = if let Some(conn) = tls {
        let sname = ServerName::try_from("localhost").map_err(|e| format!("sni: {e}"))?;
        *stage = "tls_connect";
        let tls_stream = conn
            .connect(sname, tcp)
            .await
            .map_err(|e| format!("tls13 connect: {e}"))?;
        let proto = tls_stream.get_ref().1.protocol_version();
        if proto != Some(rustls::ProtocolVersion::TLSv1_3) {
            return Err(format!("expected TLSv1.3, got {proto:?}"));
        }
        let io = TokioIo::new(tls_stream);
        *stage = "https_h1_handshake";
        let (mut sender, conn_drv) = hyper::client::conn::http1::handshake(io)
            .await
            .map_err(|e| format!("https handshake: {e}"))?;
        tokio::spawn(async move {
            let _ = conn_drv.await;
        });
        *stage = "https_send";
        sender
            .send_request(req)
            .await
            .map_err(|e| format!("https send: {e}"))?
    } else {
        let io = TokioIo::new(tcp);
        *stage = "http_h1_handshake";
        let (mut sender, conn_drv) = hyper::client::conn::http1::handshake(io)
            .await
            .map_err(|e| format!("http handshake: {e}"))?;
        tokio::spawn(async move {
            let _ = conn_drv.await;
        });
        *stage = "http_send";
        sender
            .send_request(req)
            .await
            .map_err(|e| format!("http send: {e}"))?
    };

    let status = resp.status().as_u16();
    *stage = "read_body";
    let collected = resp
        .into_body()
        .collect()
        .await
        .map_err(|e| format!("read body: {e}"))?;
    *stage = "done";
    Ok((status, collected.to_bytes().to_vec()))
}

async fn wait_for_server(tls: &TlsConnector) -> Result<(), String> {
    let mut st = "";
    for _ in 0..120 {
        let h_ok = send_http_request(Method::GET, "/health", Vec::new(), None, &mut st).await.is_ok();
        let s_ok = send_http_request(Method::GET, "/health", Vec::new(), Some(tls), &mut st).await.is_ok();
        if h_ok && s_ok {
            return Ok(());
        }
        tokio::time::sleep(Duration::from_millis(50)).await;
    }
    Err("timeout waiting for HTTP + TLS 1.3 server".to_string())
}

async fn run_client() -> Result<(), String> {
    let root_store = load_root_store(Path::new(CA_BUNDLE_PATH))?;
    let ca_certs_loaded = root_store.len();
    if ca_certs_loaded < 2 {
        return Err(format!("expected CA bundle with >= 2 certs, got {ca_certs_loaded}"));
    }
    let provider = Arc::new(rustls::crypto::ring::default_provider());
    let client_cfg = rustls::ClientConfig::builder_with_provider(provider)
        .with_protocol_versions(&[&rustls::version::TLS13])
        .map_err(|e| format!("ClientConfig versions: {e}"))?
        .with_root_certificates(root_store)
        .with_no_client_auth();
    let tls_conn = TlsConnector::from(Arc::new(client_cfg));

    let total_reqs: usize = std::env::var("RUST_BENCH_REQS")
        .ok()
        .and_then(|v| v.parse().ok())
        .filter(|&n| n >= 20 && n % 20 == 0)
        .unwrap_or(500);
    let half_reqs = total_reqs / 2;
    let fs_ops_exp = (total_reqs / 10) as u64;
    let db_ops_exp = (total_reqs / 10 + 1) as u64;
    let db_sum_exp = db_ops_exp * 10;
    let health_min = ((total_reqs * 4) / 5) as u64;
    let prog_step = if total_reqs >= 1000 { 200 } else { 100 };

    wait_for_server(&tls_conn).await?;
    println!("[rust_tokio_client] server ready (ca_certs={ca_certs_loaded}), starting {total_reqs} concurrent requests...");

    // Build total_reqs concurrent requests: half HTTP + half TLS 1.3
    // Mix: 80% /health, 10% /fs, 10% /db
    let sem = Arc::new(Semaphore::new(24));
    let mut set: JoinSet<Result<(), String>> = JoinSet::new();

    let mut ok_count = 0usize;
    let mut err_msgs: Vec<String> = Vec::new();

    for i in 0..total_reqs {
        let kind = i % 10; // 0..7 => /health (400), 8 => /fs (50), 9 => /db (50)
        let use_tls = if kind >= 8 { ((i / 10) % 2) == 1 } else { (i % 2) == 1 };
        let permit = sem.clone().acquire_owned().await.map_err(|e| format!("sem: {e}"))?;
        let tls_c = tls_conn.clone();
        set.spawn(async move {
            let _p = permit;
            let tls_ref = if use_tls { Some(&tls_c) } else { None };
            let mut stage: &'static str = "init";
            let fut = async {
                match kind {
                    8 => {
                        let payload = format!("lexell-gate64-tokio-fs-ext4-req-{i:04}-0123456789abcdef").into_bytes();
                        let exp_sha = hex_lower(digest::digest(&digest::SHA256, &payload).as_ref());
                        let exp_len = payload.len();
                        let (st, body) = send_http_request(Method::POST, "/fs", payload, tls_ref, &mut stage).await?;
                        if st != 200 {
                            return Err(format!("POST /fs req {i} status={st} body={}", String::from_utf8_lossy(&body)));
                        }
                        let parsed: FsResp = serde_json::from_slice(&body)
                            .map_err(|e| format!("parse /fs json: {e}"))?;
                        if parsed.len != exp_len || parsed.sha256 != exp_sha {
                            return Err(format!("POST /fs req {i} mismatch len={} sha={}", parsed.len, parsed.sha256));
                        }
                    }
                    9 => {
                        let (st, body) = send_http_request(Method::GET, "/db", Vec::new(), tls_ref, &mut stage).await?;
                        if st != 200 {
                            return Err(format!("GET /db req {i} status={st} body={}", String::from_utf8_lossy(&body)));
                        }
                        let parsed: DbResp = serde_json::from_slice(&body)
                            .map_err(|e| format!("parse /db json: {e}"))?;
                        let cnt: u64 = parsed.count.parse().map_err(|e| format!("db count parse: {e}"))?;
                        let sum: u64 = parsed.sum.parse().map_err(|e| format!("db sum parse: {e}"))?;
                        if parsed.status != "ok" || cnt == 0 || sum != cnt * 10 {
                            return Err(format!("GET /db req {i} bad rows cnt={cnt} sum={sum}"));
                        }
                    }
                    _ => {
                        let (st, body) = send_http_request(Method::GET, "/health", Vec::new(), tls_ref, &mut stage).await?;
                        if st != 200 {
                            return Err(format!("GET /health req {i} status={st}"));
                        }
                        let parsed: HealthResp = serde_json::from_slice(&body)
                            .map_err(|e| format!("parse /health json: {e}"))?;
                        if parsed.status != "ok" || parsed.tid <= 0 {
                            return Err(format!("GET /health req {i} bad body"));
                        }
                    }
                }
                Ok(())
            };
            tokio::time::timeout(Duration::from_secs(10), fut)
                .await
                .unwrap_or_else(|_| Err(format!("TIMEOUT req i={i} use_tls={use_tls} kind={kind} stage={stage}")))
        });
    }

    while let Some(res) = set.join_next().await {
        match res {
            Ok(Ok(())) => {
                ok_count += 1;
                if ok_count % prog_step == 0 {
                    println!("[rust_tokio_client] progress ok={ok_count}/{total_reqs}");
                }
            }
            Ok(Err(e)) => err_msgs.push(e),
            Err(e) => err_msgs.push(format!("join error: {e}")),
        }
    }
    if !err_msgs.is_empty() || ok_count != total_reqs {
        return Err(format!(
            "load test failures: ok={ok_count}/{total_reqs} errs={}",
            err_msgs.into_iter().take(5).collect::<Vec<_>>().join("; ")
        ));
    }

    // Final deterministic /db check after all concurrent inserts
    let mut st_tmp = "";
    let (db_st, db_body) = send_http_request(Method::GET, "/db", Vec::new(), Some(&tls_conn), &mut st_tmp).await?;
    if db_st != 200 {
        return Err(format!("final GET /db status={db_st}"));
    }
    let final_db: DbResp = serde_json::from_slice(&db_body).map_err(|e| format!("final db json: {e}"))?;
    let exp_db_cnt_s = db_ops_exp.to_string();
    let exp_db_sum_s = db_sum_exp.to_string();
    if final_db.count != exp_db_cnt_s || final_db.sum != exp_db_sum_s {
        return Err(format!(
            "final /db mismatch: got count={} sum={}, expected count={db_ops_exp} sum={db_sum_exp}",
            final_db.count, final_db.sum
        ));
    }

    let (st_code, st_body) = send_http_request(Method::GET, "/stats", Vec::new(), Some(&tls_conn), &mut st_tmp).await?;
    if st_code != 200 {
        return Err(format!("GET /stats status={st_code}"));
    }
    let stats: StatsResp = serde_json::from_slice(&st_body).map_err(|e| format!("stats json: {e}"))?;
    if stats.cpus.len() < 3 {
        return Err(format!("expected >= 3 distinct CPUs, got {:?}", stats.cpus));
    }
    if stats.fs_ops != fs_ops_exp || stats.db_ops != db_ops_exp || stats.counter < health_min {
        return Err(format!(
            "unexpected stats: counter={} fs_ops={} db_ops={}",
            stats.counter, stats.fs_ops, stats.db_ops
        ));
    }

    let (sd_st, _) = send_http_request(Method::POST, "/shutdown", Vec::new(), Some(&tls_conn), &mut st_tmp).await?;
    if sd_st != 200 {
        return Err(format!("POST /shutdown status={sd_st}"));
    }

    println!(
        "[rust_tokio_client] GATE64_RUST_CLIENT_PASS total={} ok={} http={} https_tls13={} \
         ca_certs={} fs_ops={} db_ops={} db_final={}/{} distinct_cpus={} distinct_tids={} cpus={:?}",
        total_reqs,
        ok_count,
        half_reqs,
        half_reqs,
        ca_certs_loaded,
        stats.fs_ops,
        stats.db_ops,
        final_db.count,
        final_db.sum,
        stats.cpus.len(),
        stats.tids.len(),
        stats.cpus
    );
    Ok(())
}

fn main() {
    #[allow(deprecated)]
    let _ = rustls::crypto::ring::default_provider().install_default();
    let is_client = std::env::args().any(|a| a == "--client");
    let workers: usize = std::env::var("TOKIO_WORKERS")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(6);

    let rt = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(workers)
        .enable_all()
        .build()
        .expect("build tokio multi-thread runtime");

    let res = rt.block_on(async {
        if is_client {
            run_client().await
        } else {
            run_server().await
        }
    });

    if let Err(e) = res {
        eprintln!("[rust_tokio_srv error] {e}");
        std::process::exit(1);
    }
}
