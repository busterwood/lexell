# LexUI remote mode: HTTP/3 transport, enterprise auth and federation

Status: design record opened 2026-12-12 with the spec-06 slice. The normative
wire and UI surface is [lexui/specs/06.md](../lexui/specs/06.md); this note
records the decisions, module boundaries and what is built versus deferred. It
extends the local transport described in [lexui/specs/07.md](../lexui/specs/07.md)
and sits on the HTTP/3 server work in [http3.md](http3.md).

## 0. Decisions

1. **One binary protocol, two transports.** Remote mode carries the same 8-byte
   `FrameHeader` (0x4C58) batches as `AF_UNIX`. No JSON/REST side channel exists;
   everything an app can do is a DownOp and everything the host can do is an
   UpOp. Application code (`render(ui, &app)`) does not know the transport.
2. **Origins are the security boundary, not tabs or apps.** Every credential,
   policy and clipboard ring is keyed by `authority:port` (or `unix:<socket>`).
   Widget ids remain per stream; a parent and a portal cannot address each
   other's nodes.
3. **Capability by render.** An UpOp is only dispatchable if its WidgetId is in
   the session's latest rendered arena. `server/session.lxl` keeps that set and
   answers `canDispatch`; unrendered controls are unreachable by construction.
4. **Policy bits are shared with spec 07.** `SetPolicy 0x44` already existed;
   spec 06 freezes the four bits as CLIPBOARD_OUT=1, CLIPBOARD_IN=2,
   SCREEN_CAPTURE_PROTECT=4, FILE_IMPORT=8. The old spec-06 draft numbering
   (out=1, in=2, capture=4) therefore lost its file-import slot; file import
   moved to bit 3 rather than adding a second policy opcode.
5. **Link ids ride in existing span flags.** A `TextSpan` is an 8-byte record
   with 8 bits of font flags of which only 2 were used. Bits 2..7 carry a
   `DefineLink` id (1..63) so `DefineText`/`PatchSpans` stay byte-compatible and
   cap at 63 links per text run. The client encodes them in `ClientSpan.fontFlags`
   bits 8..13 (`lexui.spanLink`), which the builder packs down.
6. **Overscan is host-owned.** The client no longer chooses a fixed row count on
   a remote session: the host smooths srtt and asks for
   `clamp(srtt*1.2, 40, 250)` rows (20 local). This keeps the WAN heuristic next
   to the link measurement instead of in app code.
7. **Echo suppression, not debounce, in the host.** Input changes carry a 16-bit
   `edit_seq`; the host drops a server `PatchText` whose `ack_edit_seq` is older
   than the sequence it has already emitted. Local editing therefore never
   waits for the WAN, and a late echo cannot move the caret.
8. **Image blobs are decoded host-side.** `PatchImageBlob 0x24` carries QOI or
   PNG; both decoders are pure Lexell (`host/images.lxl`) and bounded by
   declared dimensions before allocation. The decoded RGBA goes through the
   same texture slot as `BindShm` images, so the renderer has one path.
9. **A failed portal is a card, not a hole.** `MountPortal` marks the container
   `NF_LAYOUT_BOUNDARY | NF_CLIP_CHILDREN` and, until a child stream exists,
   records a failure state rendered as a native status line in place. The
   parent layout never blanks or shifts.
10. **HTTP/3 Extended CONNECT over stdlib QUIC client.** `lib/quic.lxl`,
    `lib/h3client.lxl`, and `lib/http.lxl` (`http.Client.connect` ->
    `http.Tunnel`, see [http3.md](http3.md) §10) carry the 8-byte `0x4C58`
    framing over RFC 9220 Extended CONNECT (`:protocol = lexui/v1`) plus
    server-initiated unidirectional QUIC asset streams (`0x4C58`), sharing one
    pooled QUIC connection per `host:port` origin across primary sessions and
    portals. 0-RTT and active QUIC connection migration remain deferred (1-RTT
    `x-lexui-resume-session` handles reconnect).

## 1. Layers

```
lexui/host/uri.lxl        lexui://, lexui+unix://, https://, entity: parsing, origins
lexui/host/links.lxl      entity type -> ordered URI templates, click target
lexui/host/remote.lxl     overscan, srtt smoothing, edit guard, session ids, resume store
lexui/host/auth.lxl       PKCE verifier/challenge, auth URL, callback, refresh window, vault seam
lexui/host/images.lxl     QOI + PNG (zlib) -> RGBA, size-capped
lexui/host/arena.lxl      per-origin state, links, portals, edit sequence
lexui/host/h3_transport.lxl HTTP/3 Extended CONNECT client + uni asset stream codec
lexui/host/protocol_*.lxl wire encoders/decoders and host-side enforcement
lexui/client/lexui.lxl    setRoute/defineLink/mountPortal/imageBlob/remote span links
lexui/server/session.lxl  SessionInfo/SessionStore, capability checks, resume/expiry
lexui/server/h3_server.lxl HTTP/3 server framing, capability filter, uni blob sender
```

`specs/06.md` is the normative description; this table is the code map.

## 2. Wire additions

| Op | Dir | Payload |
|---|---|---|
| `PatchImageBlob 0x24` | Down | id:u32, fmt:u8, w:u16, h:u16, bytes32 |
| `SetRoute 0x40` | Down | route:str16 |
| `DefineLink 0x41` | Down | link_id:u16, target:str16 |
| `MountPortal 0x42` | Down | container:u32, flags:u8, uri:str16 |
| `StepUpAuth 0x43` | Down | req_id:u32, acr:str16 |
| `SetPolicy 0x44` | Down | policy:u32, on:u8 (shared with spec 07) |
| `AuthRefresh 0x8A` | Up | req_id:u32, token:str16 |
| `Navigate 0x8B` | Up | nav_kind:u8, route:str16 |
| `OpenUri 0x79` | Control | uri:str16 |

`PatchText` gained a trailing `ack_edit_seq:u16`; `upInputChanged` gained
`edit_seq:u16`. Both are written by the host/client SDK helpers so existing
call sites stay source-compatible except for the new sequence-aware variants.

## 3. DLP and origin isolation

- Copy stores into the origin ring first; the OS clipboard is written only when
  CLIPBOARD_OUT is set. Paste reads the OS clipboard only when CLIPBOARD_IN is
  set, then falls back to the origin ring, so restricted origins can still move
  data among their own views.
- On Win64 the capture-protect bit calls
  `SetWindowDisplayAffinity(WDA_EXCLUDEFROMCAPTURE)` for every window. Linux has
  no portable equivalent; the bit is still tracked for auditing.
- `lexui-host --origin AUTHORITY` establishes the session origin; `--srtt-ms`
  seeds the smoothed RTT for WAN-like behaviour in tests and demos.

## 4. Auth flow

OIDC PKCE is the only flow with a complete local path: verifier (43 chars),
S256 challenge, authorization URL, loopback callback parsing, refresh window
(2 minutes before exp) and an in-memory vault seam. Kerberos SSPI/GSSAPI, mTLS
hardware keys and OS vaults (DPAPI/keyctl/Secret Service) are specified in
spec 06 §3 but not linked; they implement the same `Vault` and
`plat_spnego_token` shapes. Step-up completes via `resolveStepUp`, which emits
`AuthRefresh` with the request id the server sent.

## 5. Reconnect and rehydration

Sessions are retained for 15 minutes. Resume requires the same session id,
origin and principal; `server/session.lxl` returns a snapshot, the server drops
the retained client frame (`lexui.Ui.resetRetained`), and the next commit is a
full Mount batch. The host's `remote.ResumeStore` keeps the same snapshot bytes
for the AF_UNIX/loopback path. Snapshot memory is the arena plus the app's
state, not a rendered image.

## 6. Verification

`lexui/tests/spec06_features_headless.lxl` covers URI/origin parsing, route
history, entity links, per-origin policy isolation and the clipboard ring, edit
sequence staleness, overscan/srtt/backoff/session ids, QOI and PNG decoding,
PKCE/callback/vault, portal sandbox flags, and session capability/resume/expiry.
`lexui/tests/spec06_h3_e2e_headless.lxl` runs a full LexUI host arena against a
live `httpserver` HTTP/3 Extended CONNECT server over UDP/QUIC/TLS 1.3:
`0x4C58` Mount/diff frames, capability-by-render rejection of forged WidgetIds,
`edit_seq` input updates, in-band `Navigate`/`SetRoute`/`StepUpAuth`/`AuthRefresh`,
server-initiated unidirectional QOI asset stream delivery, shared-QUIC
`MountPortal` streams (200 + 403 card on 1 QUIC dial), and 1-RTT session resume.
A live demo capture verified the link-coloured span and the in-place portal
card. All headless suites and `LXL_CHECK=1` pass.

## 7. Deferred

- In-window child-arena DOM compositing for mounted portals (shared-QUIC
  Extended CONNECT tunnels, sandbox flags, and 403/failure cards are in place).
- OS vaults (DPAPI/keyctl/Secret Service), Kerberos/SPNEGO, mTLS hardware keys,
  WebAuthn prompt.
- QUIC 0-RTT and active connection migration.
- Right-click entity handler menu, Windows registry scheme registration.
- Skeleton shimmer pills for jumps larger than one RTT (overscan/srtt are in
  place; the placeholder renderer is not).
