use std::convert::Infallible;
use std::fs::File;
use std::io::BufReader;
use std::net::SocketAddr;
use std::sync::Arc;

use bytes::Bytes;
use http::{header, HeaderValue, Request, Response, StatusCode};
use http_body_util::Full;
use hyper::body::Incoming;
use hyper::server::conn::{http1, http2};
use hyper::service::service_fn;
use hyper_util::rt::{TokioExecutor, TokioIo};
use rustls::pki_types::{CertificateDer, PrivateKeyDer};
use tokio::net::TcpListener;
use tokio_rustls::TlsAcceptor;

static BODY: &[u8] = b"hello, world\n";
static TEXT_PLAIN: HeaderValue = HeaderValue::from_static("text/plain");
static CONTENT_LEN: HeaderValue = HeaderValue::from_static("13");

async fn hello(_req: Request<Incoming>) -> Result<Response<Full<Bytes>>, Infallible> {
    let mut resp = Response::new(Full::new(Bytes::from_static(BODY)));
    *resp.status_mut() = StatusCode::OK;
    let headers = resp.headers_mut();
    headers.insert(header::CONTENT_TYPE, TEXT_PLAIN.clone());
    headers.insert(header::CONTENT_LENGTH, CONTENT_LEN.clone());
    Ok(resp)
}

fn load_tls_materials(
    cert_path: &str,
    key_path: &str,
) -> (Vec<CertificateDer<'static>>, PrivateKeyDer<'static>) {
    let cert_file = File::open(cert_path).expect("open cert");
    let mut cert_reader = BufReader::new(cert_file);
    let certs: Vec<CertificateDer<'static>> = rustls_pemfile::certs(&mut cert_reader)
        .collect::<Result<_, _>>()
        .expect("parse certs");

    let key_file = File::open(key_path).expect("open key");
    let mut key_reader = BufReader::new(key_file);
    let key = rustls_pemfile::private_key(&mut key_reader)
        .expect("read key")
        .expect("missing private key");

    (certs, key)
}

fn build_rustls_config(cert_path: &str, key_path: &str, alpn: &[u8]) -> Arc<rustls::ServerConfig> {
    let (certs, key) = load_tls_materials(cert_path, key_path);
    let mut cfg = rustls::ServerConfig::builder()
        .with_no_client_auth()
        .with_single_cert(certs, key)
        .expect("tls ServerConfig");
    cfg.alpn_protocols = vec![alpn.to_vec()];
    Arc::new(cfg)
}

async fn run_h1(addr: &str) {
    let ln = TcpListener::bind(addr).await.expect("bind tcp");
    let local = ln.local_addr().expect("local_addr");
    println!("listening on {local}");

    loop {
        let Ok((stream, _)) = ln.accept().await else {
            continue;
        };
        let _ = stream.set_nodelay(true);
        tokio::spawn(async move {
            let io = TokioIo::new(stream);
            let _ = http1::Builder::new()
                .serve_connection(io, service_fn(hello))
                .await;
        });
    }
}

async fn run_h2(tls: bool) {
    let ln = TcpListener::bind("127.0.0.1:0").await.expect("bind tcp");
    let local = ln.local_addr().expect("local_addr");
    let acceptor = if tls {
        let cert = std::env::var("H2_CERT").expect("H2_CERT");
        let key = std::env::var("H2_KEY").expect("H2_KEY");
        Some(TlsAcceptor::from(build_rustls_config(&cert, &key, b"h2")))
    } else {
        None
    };

    eprintln!("listening on {local}");

    loop {
        let Ok((stream, _)) = ln.accept().await else {
            continue;
        };
        let _ = stream.set_nodelay(true);
        let acceptor = acceptor.clone();
        tokio::spawn(async move {
            let mut b = http2::Builder::new(TokioExecutor::new());
            b.max_concurrent_streams(256);
            if let Some(acc) = acceptor {
                if let Ok(tls_stream) = acc.accept(stream).await {
                    let io = TokioIo::new(tls_stream);
                    let _ = b.serve_connection(io, service_fn(hello)).await;
                }
            } else {
                let io = TokioIo::new(stream);
                let _ = b.serve_connection(io, service_fn(hello)).await;
            }
        });
    }
}

async fn run_h3() {
    let cert = std::env::var("H3_CERT").expect("H3_CERT");
    let key = std::env::var("H3_KEY").expect("H3_KEY");
    let tls_cfg = build_rustls_config(&cert, &key, b"h3");

    let crypto = quinn::crypto::rustls::QuicServerConfig::try_from(tls_cfg)
        .expect("quinn QuicServerConfig");
    let mut srv_cfg = quinn::ServerConfig::with_crypto(Arc::new(crypto));
    let mut transport = quinn::TransportConfig::default();
    transport.max_concurrent_bidi_streams(256u32.into());
    srv_cfg.transport_config(Arc::new(transport));

    let addr: SocketAddr = "127.0.0.1:0".parse().unwrap();
    let endpoint = quinn::Endpoint::server(srv_cfg, addr).expect("quinn endpoint");
    let local = endpoint.local_addr().expect("local_addr");
    eprintln!("listening on {local}");

    while let Some(incoming) = endpoint.accept().await {
        tokio::spawn(async move {
            let Ok(conn) = incoming.await else {
                return;
            };
            let Ok(mut h3_conn) = h3::server::Connection::new(h3_quinn::Connection::new(conn)).await
            else {
                return;
            };
            while let Ok(Some(resolver)) = h3_conn.accept().await {
                let Ok((_req, mut stream)) = resolver.resolve_request().await else {
                    break;
                };
                tokio::spawn(async move {
                    let mut resp = Response::new(());
                    *resp.status_mut() = StatusCode::OK;
                    let headers = resp.headers_mut();
                    headers.insert(header::CONTENT_TYPE, TEXT_PLAIN.clone());
                    headers.insert(header::CONTENT_LENGTH, CONTENT_LEN.clone());
                    if stream.send_response(resp).await.is_ok()
                        && stream.send_data(Bytes::from_static(BODY)).await.is_ok()
                    {
                        let _ = stream.finish().await;
                    }
                });
            }
        });
    }
}

fn main() {
    let _ = rustls::crypto::aws_lc_rs::default_provider().install_default();

    let mut args = std::env::args().skip(1);
    let mut mode = String::from("h1");
    let mut addr = String::from("0.0.0.0:0");
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--mode" => mode = args.next().expect("missing --mode value"),
            "--addr" => addr = args.next().expect("missing --addr value"),
            other if addr == "0.0.0.0:0" && !other.starts_with('-') => addr = other.to_string(),
            _ => panic!("unknown arg: {arg}"),
        }
    }

    let rt = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .expect("tokio current_thread runtime");

    rt.block_on(async move {
        match mode.as_str() {
            "h1" => run_h1(&addr).await,
            "h2" => {
                let tls = std::env::var("H2_MODE").map(|v| v == "tls").unwrap_or(false);
                run_h2(tls).await
            }
            "h2c" => run_h2(false).await,
            "h2tls" => run_h2(true).await,
            "h3" => run_h3().await,
            other => panic!("unknown mode: {other}"),
        }
    });
}
