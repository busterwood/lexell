# HTTP/3 and QUIC in Lexell

Status: started 2026-11-28 on branch `feat/http3`. This note records the decisions and the
module boundaries; section 9 tracks what is built. It extends
[http-server.md](http-server.md), which said in §0.7 and §4.4 that HTTP/3 was not planned
because OpenSSL 3.0 had no QUIC TLS API. OpenSSL 3.5 added that API, and this machine has
3.6.5.

## 0. Decisions

1. **Everything except the TLS 1.3 handshake is Lexell.** That covers UDP, QUIC packets and
   frames (RFC 9000), packet protection (RFC 9001), loss detection and congestion control
   (RFC 9002), HTTP/3 (RFC 9114) and QPACK (RFC 9204). This follows the same reasoning as
   http-server.md §0.5 ("write HTTP/2 in Lexell; do not bind nghttp2"): the state that
   matters (streams, flow control that parks, limits) must be Lexell anyway, and parsers
   under our control are what the hardening gate needs.
2. **The handshake is OpenSSL's, through its QUIC TLS API** (`SSL_set_quic_tls_cbs`, OpenSSL
   3.5+). Lexell carries the CRYPTO bytes and installs the secrets OpenSSL yields. quiche
   does the same with BoringSSL, and ngtcp2 with this same OpenSSL API.
3. **quiche is the reference for the shape, not a dependency.** Its transport is sans-IO:
   `Conn.recv(datagram)`, `Conn.send(buf)`, `timeout()`, `on_timeout()`, plus stream calls.
   `lib/quic.lxl` keeps that shape, so the transport can be tested without sockets and the
   endpoint (sockets, tasks, timers) stays separate.
4. **Server first.** Out of the first version: the client, 0-RTT, connection migration
   (`disable_active_migration` is sent), Retry tokens, CUBIC/BBR (NewReno only), GSO/GRO,
   UDP spread over `task.workers`.
5. **QPACK without a dynamic table.** `SETTINGS_QPACK_MAX_TABLE_CAPACITY = 0` and
   `QPACK_BLOCKED_STREAMS = 0`. A peer may then only use the static table and literals, and
   no stream is ever blocked. quiche does the same.
6. **No compiler or runtime change.** A UDP socket is made with libc calls (`socket`, `bind`,
   `recvmsg`, `sendmsg`). A task parks on it with the runtime's `lxllib_fd_wait`, which
   `lib/proc.lxl` already uses for pidfds and which takes a timeout.

## 1. Layers

```
httpserver.lxl  Request/Response: ReadConn.H3 / WriteConn.H3, Config.h3, Alt-Svc
h3server.lxl    endpoint: UDP socket, connection table by DCID, driver task, a task per request
h3.lxl          HTTP/3 frames, SETTINGS, control + QPACK streams, message checks
qpack.lxl       static table, field-line encode/decode, Huffman from hpack
quic.lxl        sans-IO transport: packets, frames, spaces, ACK, CRYPTO, streams, flow control,
                recovery, NewReno, connection IDs, close; the OpenSSL QUIC TLS bridge
quic_crypto.lxl Initial secrets, HKDF-Expand-Label, AEAD, header protection, key update
udp.lxl         non-blocking UDP for tasks
```

## 2. udp

`udp.bind(addr)` gives an owned `Socket`. Its drop closes the fd. Addresses are text, as in
`net`: `"127.0.0.1:4433"`, `"[::1]:4433"`, `":4433"`. Calls:

- `recvFrom(buf, w) -> Result[Datagram{n, from: Addr}, io.IoError]` parks until a datagram arrives.
- `recvFromFor(buf, ms)` returns `Timeout` after `ms`.
- `tryRecv` never parks.
- `sendTo(data, to)` never parks for long: on EAGAIN it waits for the socket to become
  writable.

`Addr` is a value with the raw `sockaddr` bytes (so `sendTo` needs no reparse), `toStr()`
and equality. IPv6 sockets are dual-stack unless the address is IPv4.

## 3. quic_crypto

All by RFC 9001, through `lib/crypto.lxl`'s OpenSSL externs (EVP AEAD, HKDF, AES-ECB,
ChaCha20).

- `initialSecrets(dcid, isServer) -> (client, server)` uses the v1 salt
  `38762cf7f55934b34d179ae6a4c80cadccbb7f0a`. `hkdfExpandLabel(hash, secret, label, len)`
  builds the "tls13 " labels.
- `Keys{aead, key, iv, hp}` derived from a secret: `quic key`, `quic iv`, `quic hp`, plus
  `quic ku` for the next generation.
- `seal(keys, pn, header, payload) -> ciphertext+tag` and
  `open(keys, pn, header, ciphertext) -> Option[plaintext]`. The nonce is the iv XOR the
  packet number.
- `hpMask(keys, sample) -> 5 bytes`: AES-ECB for the AES suites, ChaCha20 for ChaCha.
- Tests: the RFC 9001 Appendix A vectors (A.1 keys, A.2 client Initial, A.3 server Initial,
  A.5 ChaCha20-Poly1305 short header).

## 4. quic: the transport

### 4.1 Shape (sans-IO)

```
quic.parseHeader(dgram, shortDcidLen) -> Header      // routing: version, dcid, scid, type, token
quic.versionNegotiation(hdr) -> []byte
quic.accept(cfg: &ServerConfig, hdr, local, peer, now) -> Result[Conn, Error]
c.recv(dgram, from, now) -> Result[Unit, Error]      // one UDP datagram (may hold coalesced packets)
c.send(out, now) -> int                              // one datagram to send, 0: none now
c.timeoutAt() -> int                                 // monotonic ns, -1: none
c.onTimeout(now)
c.streamRecv(id, buf) -> Result[(n, fin), StreamErr]
c.streamSend(id, data, fin) -> Result[int, StreamErr] // may take part of data (flow, cwnd)
c.readable(), c.writable() -> []int                  // stream ids
c.openUni() -> int                                   // server uni ids 3, 7, 11, ...
c.shutdownStream(id, read/write, code)               // STOP_SENDING / RESET_STREAM
c.close(app, code, reason)
c.isEstablished(), isClosed(), isDraining(), peerError(), stats()
```

Time is an `int` in monotonic nanoseconds (`time`'s clock), passed in, so tests drive the
clock.

### 4.2 Inside

- **Packet number spaces**: Initial, Handshake, Application. Each has its keys
  (receive/send), its largest acknowledged packet, the received-packet ranges for ACKs, its
  CRYPTO send/receive streams and its sent-packet map for recovery.
- **The TLS bridge**: an `SSL` from a server `SSL_CTX` (TLS 1.3 only, ALPN `h3`), with
  `SSL_set_quic_tls_cbs`. The callbacks: `crypto_send` (handshake bytes to send at the
  current level), `crypto_recv_rcd` / `crypto_release_rcd` (OpenSSL takes the CRYPTO bytes
  received), `yield_secret` (a level's read or write secret), `got_transport_params` (the
  peer's parameters) and `alert`. A callback can reach only its arguments and globals
  (SPEC 12). So the connection sets a module global ("the connection in the handshake")
  around each `SSL_do_handshake`, the callbacks append to it, and the connection moves the
  results into itself after the call. Lexell is single-threaded, so this is safe.
  `OSSL_DISPATCH` needs function pointers stored in memory. Lexell gives a function's
  address only as an `extern fn` argument, so a C function that returns its first argument
  (`memmove(f, NULL, 0)` returns `f`) turns it into a `ptr`.
- **Frames**: PADDING, PING, ACK (with ECN counts parsed and ignored), RESET_STREAM,
  STOP_SENDING, CRYPTO, NEW_TOKEN (ignored by a server), STREAM, MAX_DATA,
  MAX_STREAM_DATA, MAX_STREAMS, DATA_BLOCKED, STREAM_DATA_BLOCKED, STREAMS_BLOCKED,
  NEW_CONNECTION_ID, RETIRE_CONNECTION_ID, PATH_CHALLENGE/RESPONSE, CONNECTION_CLOSE,
  HANDSHAKE_DONE. A frame not allowed in its packet type is `PROTOCOL_VIOLATION`.
- **Streams**: receive side as an ordered reassembly buffer with a final size, bounded by
  the stream's flow-control window. Send side as a buffer of unacknowledged bytes with
  retransmission by range. Connection- and stream-level flow control. `MAX_STREAMS`
  credit is given back as streams finish.
- **Recovery (RFC 9002)**: RTT estimates, packet- and time-threshold loss, PTO with
  backoff, persistent congestion. NewReno: slow start, recovery, congestion avoidance,
  initial window `min(10 * max_datagram_size, max(14720, 2 * max_datagram_size))`.
- **Server rules**: anti-amplification (at most 3x the bytes received until the address is
  validated by a Handshake packet), Initial packets padded to 1200 bytes, Initial keys
  dropped on the first Handshake packet, Handshake keys dropped on confirmation,
  HANDSHAKE_DONE sent.
- **Connection IDs**: 8-byte random server CIDs. A few are issued with NEW_CONNECTION_ID up
  to the peer's `active_connection_id_limit`. The endpoint routes by each issued CID.
- **Close**: idle timeout (the smaller of both sides' `max_idle_timeout`), CONNECTION_CLOSE
  in, a closing state that resends the close for incoming packets (rate-limited), draining
  for 3 PTO.

### 4.3 Limits (defaults)

| Limit | Default | Why |
|---|---:|---|
| `initial_max_data` | 1 MiB | connection receive window |
| `initial_max_stream_data_bidi_remote` | 256 KiB | per request body window |
| `initial_max_stream_data_uni` | 64 KiB | control/QPACK streams |
| `initial_max_streams_bidi` | 100 | as h2's maxConcurrentStreams |
| `initial_max_streams_uni` | 3 | control, QPACK encoder, QPACK decoder |
| `max_idle_timeout` | 30 s | |
| `max_udp_payload_size` | 1472 (we send at most 1350) | no PMTUD in v1 |
| CRYPTO receive buffer | 64 KiB per space | handshake flood |
| ACK ranges kept | 64 | ACK frame cost bound |
| connections per endpoint | 10,000 | |

## 5. qpack

Static table (99 entries, RFC 9204 Appendix A). The encoder emits the field section prefix
(Required Insert Count 0, Base 0), indexed static lines, literal-with-static-name-reference
and literal-with-literal-name lines, with Huffman when it is shorter. The decoder takes a
field section with bounds (total size as in `SETTINGS_MAX_FIELD_SECTION_SIZE`, count) and
rejects any dynamic reference (`QPACK_DECOMPRESSION_FAILED`). The encoder and decoder
streams are accepted and must stay empty of instructions that need a table.

## 6. h3 and h3server

- `h3`: frame header (type, length varints), DATA, HEADERS, SETTINGS, GOAWAY, CANCEL_PUSH,
  MAX_PUSH_ID; reserved/unknown types are skipped. Request validation reuses the h2 rules
  (pseudo-headers, lowercase names, no connection-specific fields).
- `h3server`: one endpoint per UDP socket. A **reader task** receives datagrams, routes each
  by DCID to its connection (a new Initial makes one) and calls `recv`. A **driver task**
  waits for a kick (a promise completed by the reader or a handler) or the earliest
  connection timeout. It then runs timeouts, reads the readable streams, starts a
  **handler task** per new request, wakes handlers waiting to read or write, and flushes
  `send` for every connection with something to send. Handlers use an `h3server.Stream`
  handle with the same calls as `h2server.Stream`: `read`, `sendHeaders`, `writeData`,
  `reset`, `trailers`. So `httpserver.lxl` adds one variant to `ReadConn`/`WriteConn`.
- `httpserver.serveTls` with `Config.h3 = true` also binds UDP on the listener's port and
  adds `Alt-Svc: h3=":PORT"; ma=86400` to h1 and h2 replies.

## 7. Tests

- Library tests per module (`lib/tests/run/udp_*.lxl`, `quic_crypto_*.lxl`, `qpack_*.lxl`,
  `quic_*.lxl`, `h3_*.lxl`). Unit tests drive `quic.Conn` with a fake clock.
- A live interop test: curl 8.23 here has HTTP/3 through ngtcp2 + nghttp3
  (`curl --http3-only -k https://127.0.0.1:PORT/`). It is `_live` and exits 77 when curl
  lacks HTTP3.
- Fuzzing the packet, frame, QPACK and H3 parsers: a parser must never panic (a panic stops
  the worker).

## 8. References

RFC 9000, 9001, 9002, 9114, 9204; RFC 9221 is not used. quiche (`quiche/src/`): `packet.rs`,
`frame.rs`, `recovery/`, `stream/`, `h3/qpack/`. OpenSSL's `doc/man3/SSL_set_quic_tls_cbs.pod`.

## 9. State

| Piece | Lines | State |
|---|---:|---|
| design note | — | this file + `design/http-server.md` updated |
| `lib/udp.lxl` | 497 | built; tested (`udp_addr`, `udp_socket`, with and without `LXL_URING=0`) |
| `lib/quic_crypto.lxl` | 587 | built; RFC 9001 A.1/A.5 vectors and tamper tests (`quic_crypto_keys`, `quic_crypto_packets`) |
| `lib/quic_tls.lxl` + `tls.QuicSsl` | 311 | built; tested (`quic_tls_handshake`) |
| `lib/quic_wire.lxl` | 1,348 | built; RFC 9000 varint/header/frame/param tests + fuzzer (`quic_wire_*`) |
| `lib/quic_recovery.lxl` | 791 | built; RFC 9002 RTT/loss/PTO/NewReno tests (`quic_recovery_*`) |
| `lib/quic_stream.lxl` | 755 | built; RangeSet/RecvBuf/SendBuf/random tests (`quic_stream_*`) |
| `lib/quic.lxl` | 1,575 | built; live curl/ngtcp2 handshake & stream test (`quic_handshake_live`) |
| `lib/qpack.lxl` | 488 | built; RFC 9204 B.1 + error/fuzz tests (`qpack_codec`, `qpack_errors`) |
| `lib/h3.lxl` | 396 | built; codec + validation + fuzz tests (`h3_codec`, `h3_fuzz`) |
| `h3server.lxl` | 1,390 | built; multiplexed UDP endpoint + `Stream` API + RFC 9220 Extended CONNECT + server uni streams |
| `h3client.lxl` | 1,564 | built; leader/follower multiplexed HTTP/3 client + Extended CONNECT + uni stream receiver |
| `http.lxl` | — | built; `Options.http3` (`Alt-Svc` upgrade + fallback), `Options.http3Only`, `Client.connect` (`http.Tunnel`) |
| `httpserver.lxl` + `cmd/httpd.lxl` | — | built; `Config.h3`, `Config.h3ExtendedConnect`, `Alt-Svc`, `Response.sendH3Uni`, `--tls-cert`/`--tls-key`/`--h3`; live curl tests (`http_h3_live`, `http_h3_multiplex_live`) |

## 10. HTTP/3 client and Extended CONNECT (2026-12-12)

The stdlib now ships a full HTTP/3 client keeping full API parity with HTTP/1.1
and HTTP/2 in `lib/http.lxl`, plus RFC 9220 Extended CONNECT tunnels and
unidirectional application streams for LexUI remote mode.

### Decisions

1. **Negotiation (`Alt-Svc` + explicit `http3Only`).** `http.Options.http3`
   defaults to `true`: an `https://` request dials TCP (H2/H1) first, caches
   same-origin `Alt-Svc: h3=":PORT"; ma=N`, and upgrades subsequent requests on
   that host to HTTP/3 (falling back to H2/H1 with a 60 s cooldown if UDP is
   blocked or the server returns `H3_VERSION_FALLBACK`). Setting
   `http.Options.http3Only = true` dials QUIC/UDP directly without a TCP round
   trip. HTTP proxies disable automatic H3 upgrades. Explicit `http3Only` and
   Extended CONNECT reject an active proxy rather than bypassing it or using
   TCP. `timeoutMs` covers CONNECT establishment, not the tunnel lifetime.
   Pool entries are scoped to origin and UDP port. An expired, cleared or
   cooling-down advertisement cannot select an existing pooled connection.
2. **Leader/follower I/O matching `h2client`.** `lib/h3client.lxl` spawns no
   background task, so `http.get()` and `http.Client` work outside `task.Scope`
   with no `Client.close()`. Writers flush QUIC datagrams immediately via
   `udp.Sender`, while one turn-taking reader leader drives `udp.Socket.recvFromFor`
   and QUIC recovery timers. Cancelling one stream restores the socket and hands
   leadership to the next waiter without harming peer streams. Each parked
   operation owns a separate ticket. An unread response stops draining QUIC
   at 256 KiB of buffered DATA; reading it resumes flow control. Dropping the
   final stream handle releases the slot and starts the idle timer. A full
   64-message uni queue fails the connection rather than silently losing data.
3. **Connected UDP socket per `h3client.Conn`.** `udp.connectAddr` / `udp.resolve`
   (RFC 8305 IPv6/IPv4 interleaving) connect each client QUIC socket to its peer
   4-tuple so ICMP port-unreachable surfaces immediately as `ECONNREFUSED`.
4. **QUIC client transport (`lib/quic.lxl`).** Adds `ClientConfig`, `quic.connect`
   over pure-Lexell `quic_tls.client`, 1200-byte client Initial padding
   (RFC 9000 §14.1), symmetric stream-ID parity (`openBidi`/`openUni`),
   `HANDSHAKE_DONE`, `NEW_TOKEN`, and RFC 9001 §5.8 `Retry` verification. 0-RTT
   and active connection migration remain deferred.
5. **RFC 9220 Extended CONNECT and uni streams.** `h3.lxl` adds
   `SET_ENABLE_CONNECT_PROTOCOL (0x08)`, `:protocol` validation, and
   `validateResponseHeaders`. `http.Client.connect(protocol, url, headers)` opens
   a full-duplex `http.Tunnel` (`read`, `write`, `closeWrite`, `srttMs`,
   `acceptUni`) sharing the pooled QUIC connection; `httpserver.Config.h3ExtendedConnect`
   and `Response.sendH3Uni` provide the server counterpart.

### Tests

- `quic_client.lxl`: sans-IO QUIC client ↔ server handshake, 1200-byte Initial,
  bidi/uni streams, 200 KB flow control, packet loss + PTO, Retry token, close.
- `http_h3_client.lxl`: `http.Client` H3 parity (GET/POST/HEAD, 150 KB upload,
  750 KB download with a concurrent request, redirects, unread drop, 12× mux
  on 1 QUIC conn, `Alt-Svc` H2→H3 upgrade, expiry and clear, unreachable-UDP
  fallback, proxy policy, CONNECT timeout and TLS verification errors).
- `http_h3_connect.lxl`: concurrent RFC 9220 Extended CONNECT tunnels, 64 KB
  server-initiated uni blob, 900 KB full-duplex echo and last-handle cleanup.
