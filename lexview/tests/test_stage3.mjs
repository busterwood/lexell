import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";
import { fileURLToPath } from "node:url";
import { DemoBackend } from "../web/demo-backend.js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const webDir = path.join(__dirname, "..", "web");
const demosDir = path.join(webDir, "demos");
const wasmPath = path.join(webDir, "lexview.wasm");
const stagedDemoDir = process.env.LEXVIEW_STAGE_DIR || "";

const wasmBytes = fs.readFileSync(wasmPath);
const wasmGz = zlib.gzipSync(wasmBytes, { level: 9 });
assert.ok(wasmBytes.length <= 200 * 1024, `lexview.wasm raw ${wasmBytes.length} > 200 KiB`);
assert.ok(wasmGz.length <= 80 * 1024, `lexview.wasm gzip ${wasmGz.length} > 80 KiB`);

const decoder = new TextDecoder("utf-8");
const encoder = new TextEncoder();
let wasmMemory = null;
function readStr(ptr, len) {
  return decoder.decode(new Uint8Array(wasmMemory.buffer, ptr >>> 0, len >>> 0));
}

const { instance } = await WebAssembly.instantiate(wasmBytes, {
  env: {
    host_measure_text(ptr, len, sizePx, styleFlags) {
      if (!wasmMemory || len <= 0) return 0;
      const s = readStr(ptr, len);
      const factor = (styleFlags & 4) ? 0.60 : ((styleFlags & 1) ? 0.58 : 0.54);
      return Math.max(1, Math.round(Array.from(s).length * sizePx * factor * 16));
    },
    wasm_trap(ptr, len) {
      throw new Error(`WASM trap: ${wasmMemory ? readStr(ptr, len) : ptr}`);
    },
  },
});
const ex = instance.exports;
wasmMemory = ex.memory;

function withStr(str, fn) {
  const enc = encoder.encode(str);
  const p = ex.wasm_alloc(Math.max(1, enc.length));
  if (enc.length > 0) new Uint8Array(wasmMemory.buffer, p >>> 0, enc.length).set(enc);
  try { return fn(p, enc.length); } finally { ex.wasm_free(p); }
}

function withBytes(u8, fn) {
  const p = ex.wasm_alloc(Math.max(1, u8.length));
  if (u8.length > 0) new Uint8Array(wasmMemory.buffer, p >>> 0, u8.length).set(u8);
  try { return fn(p, u8.length); } finally { ex.wasm_free(p); }
}

function readSlots() {
  const n = ex.lv_slots_count(), s = ex.lv_slot_stride(), ptr = ex.lv_slots_ptr() >>> 0;
  if (!n) return [];
  const f32 = new Float32Array(wasmMemory.buffer, ptr, n * s);
  const i32 = new Int32Array(wasmMemory.buffer, ptr, n * s);
  const u32 = new Uint32Array(wasmMemory.buffer, ptr, n * s);
  const out = [];
  for (let i = 0; i < n; i++) {
    const b = i * s;
    out.push({ slotId: i32[b], kind: i32[b + 1], x: f32[b + 2], y: f32[b + 3], w: f32[b + 4], h: f32[b + 5], uri: readStr(u32[b + 10], u32[b + 11]) });
  }
  return out;
}

// =========================================================================
// TEST 1: OP_LEAF_MOUNT (0x23) src="..." + stream="..." alias + expect:u8 1-to-1 TLV round-trip
// =========================================================================
{
  const src = `<Shell dir="col" w="grow" h="grow" theme="slate">
  <Col w="grow" h="grow">
    <Mount module="folders" src="/mail/folders" defer="eager" expect="shell" />
    <Mount slot="reader" src="/mail/messages/msg-402" defer="eager" expect="doc" />
    <Mount slot="video" src="/media/keynote.mp4" defer="click" expect="media" />
    <Mount slot="legacy_alias" stream="/mail/inbox/threads" defer="visible" expect="any" />
  </Col>
</Shell>`;

  const len1 = withStr(src, (p, n) => ex.lv_encode_tlv(p, n));
  const ptr1 = ex.lv_tlv_buf_ptr() >>> 0;
  const tlv1 = new Uint8Array(wasmMemory.buffer.slice(ptr1, ptr1 + len1));

  // Verify wire operands of every OP_LEAF_MOUNT (0x23):
  // [0x23, child_slot_id:u32, surface_type:u8, defer_mode:u8, expect:u8, uri_len:u16, uri_bytes...]
  const foundMounts = [];
  for (let i = 4; i < tlv1.length - 10; i++) {
    if (tlv1[i] === 0x23) {
      const slotId = tlv1[i + 1] | (tlv1[i + 2] << 8) | (tlv1[i + 3] << 16) | (tlv1[i + 4] << 24);
      const surf = tlv1[i + 5];
      const defer = tlv1[i + 6];
      const expect = tlv1[i + 7];
      const uLen = tlv1[i + 8] | (tlv1[i + 9] << 8);
      if (slotId >= 1 && slotId <= 4 && i + 10 + uLen <= tlv1.length) {
        const uri = decoder.decode(tlv1.subarray(i + 10, i + 10 + uLen));
        if (uri.startsWith("/")) {
          foundMounts.push({ slotId, surf, defer, expect, uri });
        }
      }
    }
  }
  assert.equal(foundMounts.length, 4, `expected 4 OP_LEAF_MOUNT frames, got ${JSON.stringify(foundMounts)}`);
  assert.deepEqual(foundMounts[0], { slotId: 1, surf: 0, defer: 0, expect: 2, uri: "/mail/folders" });
  assert.deepEqual(foundMounts[1], { slotId: 2, surf: 1, defer: 0, expect: 1, uri: "/mail/messages/msg-402" });
  assert.deepEqual(foundMounts[2], { slotId: 3, surf: 2, defer: 2, expect: 3, uri: "/media/keynote.mp4" });
  assert.deepEqual(foundMounts[3], { slotId: 4, surf: 0, defer: 1, expect: 0, uri: "/mail/inbox/threads" });

  // Decode TLV -> canonical .lexsh text
  const tLen1 = withBytes(tlv1, (p, n) => ex.lv_decode_tlv_to_text(p, n));
  const txt1 = readStr(ex.lv_tlv_text_ptr() >>> 0, tLen1);
  assert.ok(txt1.includes('<Mount src="/mail/folders" defer="eager" expect="shell"'), txt1);
  assert.ok(txt1.includes('<Mount src="/mail/messages/msg-402" defer="eager" expect="doc"'), txt1);
  assert.ok(txt1.includes('<Mount src="/media/keynote.mp4" defer="click" expect="media"'), txt1);
  assert.ok(txt1.includes('<Mount src="/mail/inbox/threads" defer="visible" slot="legacy_alias"'), txt1);

  // Strict 1-to-1 idempotence
  const len2 = withStr(txt1, (p, n) => ex.lv_encode_tlv(p, n));
  const ptr2 = ex.lv_tlv_buf_ptr() >>> 0;
  const tlv2 = new Uint8Array(wasmMemory.buffer.slice(ptr2, ptr2 + len2));
  const tLen2 = withBytes(tlv2, (p, n) => ex.lv_decode_tlv_to_text(p, n));
  const txt2 = readStr(ex.lv_tlv_text_ptr() >>> 0, tLen2);
  assert.equal(txt2, txt1, "OP_LEAF_MOUNT with expect:u8 must round-trip 1-to-1");

  // Also verify cold slot table records expect mode (lv_stat(9, slotId))
  ex.lv_init(1280, 800);
  withStr(src, (p, n) => ex.lv_load_shell(p, n));
  ex.lv_render();
  assert.equal(ex.lv_stat(9, 1), 2, "slot 1 expect must be StrictShell (2)");
  assert.equal(ex.lv_stat(9, 2), 1, "slot 2 expect must be StrictDoc (1)");
  assert.equal(ex.lv_stat(9, 3), 3, "slot 3 expect must be StrictMedia (3)");
  assert.equal(ex.lv_stat(9, 4), 0, "slot 4 expect must be AnyLex (0)");
  console.log("PASS [1/5] OP_LEAF_MOUNT (0x23) src/stream + expect:u8 (0..3) wire encoding & 1-to-1 TLV round-trip");
}

// =========================================================================
// TEST 2: LexDoc ![embed aspect=16:5 integrity="sha256-..."] (https:// only)
// =========================================================================
{
  const capSrc = fs.readFileSync(path.join(demosDir, "cap-theorem.lexd"), "utf8");
  ex.lv_init(1280, 800);
  withStr(capSrc, (p, n) => ex.lv_load_doc(p, n));
  ex.lv_render();

  const slots = readSlots();
  assert.equal(slots.length, 2, "CAP Theorem must emit 2 slots (embed + video)");
  const embedSlot = slots.find((s) => s.kind === 1);
  const videoSlot = slots.find((s) => s.kind === 2);
  assert.equal(embedSlot.uri, "https://cdn.example.org/sim/cap-partition.lexw");
  assert.equal(videoSlot.uri, "./media/cap-demo.mp4");
  assert.ok(Math.abs(embedSlot.w / embedSlot.h - 16 / 5) < 0.02, "16:5 aspect ratio preserved");

  // Verify integrity="sha256-4a89f0..." stored in cold slot metadata!
  const iLen = ex.lv_stat(10, embedSlot.slotId);
  assert.ok(iLen > 0, "embed slot must store integrity hash in cold metadata");
  const iPtr = ex.lv_stat(11, 0) >>> 0;
  const integrity = readStr(iPtr, iLen);
  assert.equal(integrity, "sha256-4a89f0...", `expected sha256-4a89f0..., got ${integrity}`);
  console.log(`PASS [2/5] LexDoc ![embed aspect=16:5 integrity="${integrity}"](${embedSlot.uri}) parsed cleanly into cold slot metadata`);
}

// =========================================================================
// TEST 3: DemoBackend HTTP Content-Type Negotiation & expect="doc" Isolation
// =========================================================================
{
  const backend = new DemoBackend();
  // Wire static file reads to local webDir for Node test execution
  backend.fetchStatic = async (relUrl) => {
    const clean = relUrl.replace(/^\.\//, "");
    return fs.readFileSync(path.join(webDir, clean), "utf8");
  };

  const folders = await backend.getStream("/mail/folders", { expect: "shell" });
  assert.equal(folders.ok, true);
  assert.equal(folders.contentType, "text/lex-shell");
  assert.ok(folders.body.includes("MAILBOXES"));

  const msg = await backend.getStream("/mail/messages/msg-402", { expect: "doc" });
  assert.equal(msg.ok, true);
  assert.equal(msg.contentType, "text/lex-doc");
  assert.ok(msg.body.includes('expect="doc"'));

  const widget = await backend.getStream("https://cdn.example.org/sim/cap-partition.lexw");
  assert.equal(widget.ok, true);
  assert.equal(widget.contentType, "application/lex-widget");

  const video = await backend.getStream("./media/cap-demo.mp4", { expect: "media" });
  assert.equal(video.ok, true);
  assert.equal(video.contentType, "video/mp4");

  // Untrusted content isolation: expect="doc" MUST reject text/lex-shell payloads!
  const spoofed = await backend.getStream("/mail/messages/spoofed-shell", { expect: "doc" });
  assert.equal(spoofed.ok, false, 'expect="doc" must reject spoofed text/lex-shell response');
  assert.equal(spoofed.rejected, true);
  assert.equal(spoofed.status, 415);
  assert.equal(spoofed.contentType, "text/lex-shell");
  assert.ok(spoofed.error.includes('expect="doc"'), spoofed.error);

  const foldersAsDoc = await backend.getStream("/mail/folders", { expect: "doc" });
  assert.equal(foldersAsDoc.ok, false, 'expect="doc" must reject /mail/folders (text/lex-shell)');
  assert.equal(foldersAsDoc.rejected, true);
  console.log('PASS [3/5] DemoBackend HTTP Content-Type negotiation & strict expect="doc" isolation (415 rejection verified)');
}

// =========================================================================
// TEST 4: Zero Custom URI Schemes & Zero WebSockets in web/ and Staged Site Bundle
// =========================================================================
{
  const forbiddenUriRe = /\b(ui|doc|pkg|media|lex):\/\//g;
  const forbiddenWsRe = /\bnew\s+WebSocket\b/g;

  const checkDir = (dir, label) => {
    const entries = fs.readdirSync(dir, { withFileTypes: true });
    let checked = 0;
    for (const ent of entries) {
      const full = path.join(dir, ent.name);
      if (ent.isDirectory()) {
        checked += checkDir(full, label);
      } else if (!/\.(wasm|mp4|png|jpe?g|webp)$/i.test(ent.name)) {
        const txt = fs.readFileSync(full, "utf8");
        const m1 = txt.match(forbiddenUriRe);
        assert.equal(m1, null, `${label}/${ent.name} contains forbidden custom URI scheme: ${m1}`);
        const m2 = txt.match(forbiddenWsRe);
        assert.equal(m2, null, `${label}/${ent.name} contains forbidden WebSocket usage: ${m2}`);
        checked++;
      }
    }
    return checked;
  };

  const c1 = checkDir(webDir, "lexview/web");
  assert.ok(fs.existsSync(path.join(webDir, "lexview.wasm")), "lexview.wasm missing");
  assert.ok(fs.existsSync(path.join(webDir, "widgets", "cap-partition.lexw.wasm")), "cap-partition.lexw.wasm missing");
  let c2 = 0;
  if (stagedDemoDir && fs.existsSync(stagedDemoDir)) {
    c2 = checkDir(stagedDemoDir, "staged/demo");
    assert.ok(fs.existsSync(path.join(stagedDemoDir, "lexview.wasm")), "staged lexview.wasm missing");
    assert.ok(fs.existsSync(path.join(stagedDemoDir, "widgets", "cap-partition.lexw.wasm")), "staged cap-partition.lexw.wasm missing");
  }
  console.log(`PASS [4/5] Zero custom URI schemes & zero WebSockets verified across ${c1} web/ files${c2 ? ` and ${c2} staged files` : ""}`);
}

// =========================================================================
// TEST 5: Mail Workspace TLV 1-to-1 Round-Trip (live demo file!)
// =========================================================================
{
  const mailSrc = fs.readFileSync(path.join(demosDir, "mail.lexsh"), "utf8");
  const len1 = withStr(mailSrc, (p, n) => ex.lv_encode_tlv(p, n));
  const ptr1 = ex.lv_tlv_buf_ptr() >>> 0;
  const tlv1 = new Uint8Array(wasmMemory.buffer.slice(ptr1, ptr1 + len1));
  const tLen1 = withBytes(tlv1, (p, n) => ex.lv_decode_tlv_to_text(p, n));
  const txt1 = readStr(ex.lv_tlv_text_ptr() >>> 0, tLen1);

  assert.ok(txt1.includes('<Mount src="/mail/folders" defer="eager" module="folders"'), "mail.lexsh decoded TLV missing /mail/folders");
  assert.ok(txt1.includes('<Mount src="/mail/{folder}/threads" defer="eager" module="threads"'), "mail.lexsh decoded TLV missing /mail/{folder}/threads");
  assert.ok(txt1.includes('<Mount src="/mail/messages/{thread}" defer="eager" expect="doc" slot="reader"'), "mail.lexsh decoded TLV missing expect=doc reader");

  const len2 = withStr(txt1, (p, n) => ex.lv_encode_tlv(p, n));
  const ptr2 = ex.lv_tlv_buf_ptr() >>> 0;
  const tlv2 = new Uint8Array(wasmMemory.buffer.slice(ptr2, ptr2 + len2));
  const tLen2 = withBytes(tlv2, (p, n) => ex.lv_decode_tlv_to_text(p, n));
  const txt2 = readStr(ex.lv_tlv_text_ptr() >>> 0, tLen2);
  assert.equal(txt2, txt1, "mail.lexsh TLV round-trip must be strictly 1-to-1");
  console.log(`PASS [5/6] Live mail.lexsh TLV 1-to-1 round-trip verified (${len1} B wire vs ${Buffer.byteLength(mailSrc)} B UTF-8)`);
}

// =========================================================================
// TEST 6: Keyboard Navigation (ArrowUp/Down, PageDown/Home/End, Tab, Search Popover)
// =========================================================================
{
  const mailSrc = fs.readFileSync(path.join(demosDir, "mail.lexsh"), "utf8");
  const foldersSrc = fs.readFileSync(path.join(demosDir, "mail-folders.lexsh"), "utf8");
  const threadsSrc = fs.readFileSync(path.join(demosDir, "mail-threads-inbox.lexsh"), "utf8");
  const msgSrc = fs.readFileSync(path.join(demosDir, "mail-msg-402.lexd"), "utf8");
  ex.lv_resize(1280, 800);
  withStr(mailSrc, (p, n) => ex.lv_load_shell(p, n));
  withStr("/mail/folders", (kp, kn) => withStr(foldersSrc, (dp, dn) => ex.lv_mount_stream(kp, kn, 1, dp, dn)));
  withStr("/mail/inbox/threads", (kp, kn) => withStr(threadsSrc, (dp, dn) => ex.lv_mount_stream(kp, kn, 1, dp, dn)));
  withStr("/mail/messages/msg-402", (kp, kn) => withStr(msgSrc, (dp, dn) => ex.lv_mount_stream(kp, kn, 2, dp, dn)));
  ex.lv_render();

  // ArrowDown steps thread selection from msg-402 -> msg-401
  assert.equal(ex.lv_key(40, 0), 1, "ArrowDown should advance thread selection");
  const lenT = withStr("thread", (p, n) => ex.lv_get_param_len(p, n));
  const ptrT = withStr("thread", (p, n) => ex.lv_get_param_ptr(p, n)) >>> 0;
  assert.equal(readStr(ptrT, lenT), "msg-401", "ArrowDown should select second thread msg-401");

  // ArrowUp returns to msg-402
  ex.lv_render();
  assert.equal(ex.lv_key(38, 0), 1, "ArrowUp should move back to msg-402");
  const lenT2 = withStr("thread", (p, n) => ex.lv_get_param_len(p, n));
  const ptrT2 = withStr("thread", (p, n) => ex.lv_get_param_ptr(p, n)) >>> 0;
  assert.equal(readStr(ptrT2, lenT2), "msg-402");

  // '/' opens Search Popover, ArrowDown highlights first result, Enter picks & closes
  assert.equal(ex.lv_key(191, 0), 1, "'/' should focus search and open popover");
  ex.lv_render();
  assert.equal(ex.lv_key(40, 0), 1, "ArrowDown should highlight popover result");
  assert.equal(ex.lv_key(13, 0), 1, "Enter should pick highlighted search result");

  // LexDoc PageDown / Home / End keyboard scrolling
  const capSrc = fs.readFileSync(path.join(demosDir, "cap-theorem.lexd"), "utf8");
  withStr(capSrc, (p, n) => ex.lv_load_doc(p, n));
  ex.lv_render();
  assert.equal(ex.lv_key(34, 0), 1, "PageDown should scroll LexDoc");
  for (let i = 0; i < 20; i++) ex.lv_tick(16);
  const syAfterPgDn = withStr("doc:root", (p, n) => ex.lv_get_pane_scroll(p, n));
  assert.ok(syAfterPgDn > 200, `PageDown should scroll doc >200px, got ${syAfterPgDn}`);
  assert.equal(ex.lv_key(36, 0), 1, "Home should scroll back to top");
  for (let i = 0; i < 30; i++) ex.lv_tick(16);
  const syHome = withStr("doc:root", (p, n) => ex.lv_get_pane_scroll(p, n));
  assert.equal(syHome, 0, `Home should return doc scroll to 0, got ${syHome}`);
  console.log(`PASS [6/7] Keyboard navigation verified (ArrowUp/Down thread stepping, / + ArrowDown + Enter search, PageDown=${syAfterPgDn}px -> Home=0px)`);
}

// =========================================================================
// TEST 7: Dirty-Only lv_pointer_move + Hovered Link Bridge (lv_hover_info)
// =========================================================================
{
  function readHoverInfo() {
    const ptr = ex.lv_hover_info() >>> 0;
    assert.ok(ptr > 0, "lv_hover_info() must return valid pointer");
    const i32 = new Int32Array(wasmMemory.buffer, ptr, 7);
    const f32 = new Float32Array(wasmMemory.buffer, ptr, 7);
    const u32 = new Uint32Array(wasmMemory.buffer, ptr, 7);
    return {
      isLink: i32[0] === 1,
      x: f32[1], y: f32[2], w: f32[3], h: f32[4],
      href: u32[6] > 0 ? readStr(u32[5], u32[6]) : "",
    };
  }

  const shellSrc = `<Shell dir="col" w="grow" h="grow" theme="slate">
  <Param name="page" value="overview" />
  <Row h="fixed(48)" pad="0 4" gap="3" align="center" bg="surface-raised">
    <Text weight="bold" size="lg">lexell.net</Text>
    <Spacer w="grow(1)" />
    <Button id="btn-gh" variant="ghost" label="GitHub" navigate="https://github.com/busterwood/lexell" />
  </Row>
  <Row w="grow" h="grow(1)">
    <Viewport w="fixed(240)" h="grow" bg="surface">
      <Mount module="nav" src="/site/nav.lexsh" defer="eager" bind:active="{page}" on:select="set(page = event.id)" />
    </Viewport>
    <Viewport w="grow(1)" h="grow" bg="bg">
      <Mount slot="reader" src="/site/docs/{page}.lexd" defer="eager" expect="doc" />
    </Viewport>
  </Row>
</Shell>`;
  const navSrc = `<Scroll id="nav-scroll" w="grow" h="grow" pad="3" gap="1">
  <Item id="overview" pad="1 3" h="fixed(32)"><Text size="sm">Overview</Text></Item>
  <Item id="lexdb" pad="1 3" h="fixed(32)"><Text size="sm">LexDB</Text></Item>
</Scroll>`;
  const docSrc = `# Overview\n\nRead the [LexDB internals](/docs/lexdb) guide for details.\n`;

  ex.lv_init(1280, 800);
  withStr(shellSrc, (p, n) => ex.lv_load_shell(p, n));
  withStr("/site/nav.lexsh", (kp, kn) => withStr(navSrc, (dp, dn) => ex.lv_mount_stream(kp, kn, 1, dp, dn)));
  withStr("/site/docs/overview.lexd", (kp, kn) => withStr(docSrc, (dp, dn) => ex.lv_mount_stream(kp, kn, 2, dp, dn)));
  ex.lv_render();

  // Move over plain empty background twice -> second move must report dirty=0, needsDwell=0, isLink=false
  const bg1 = ex.lv_pointer_move(600, 700);
  const bg2 = ex.lv_pointer_move(604, 702);
  assert.equal(bg2 & 16, 0, "moving across empty background must have dirty=0");
  assert.equal(bg2 & 32, 0, "empty background must have needsDwell=0");
  assert.equal(readHoverInfo().isLink, false);

  // Move into sidebar nav <Item id="lexdb"> (y ~ 48 + 12 + 32 + 4 + 16 = 112, x = 80)
  const nav1 = ex.lv_pointer_move(80, 108);
  assert.equal(nav1 & 15, 1, "sidebar nav item cursor must be CUR_POINTER");
  assert.equal(nav1 & 16, 16, "entering sidebar nav item must return dirty=1");
  assert.equal(nav1 & 32, 32, "prefetchable nav item must set needsDwell=1");
  const navInfo = readHoverInfo();
  assert.equal(navInfo.isLink, true);
  assert.equal(navInfo.href, "/docs/lexdb");
  assert.ok(navInfo.w > 100 && navInfo.h >= 28, `invalid nav link rect: ${JSON.stringify(navInfo)}`);

  // Move 2px inside the SAME sidebar nav item -> dirty MUST be 0!
  const nav2 = ex.lv_pointer_move(82, 109);
  assert.equal(nav2 & 16, 0, "moving inside same sidebar nav item must return dirty=0");

  // Move into <Button navigate="https://github.com/busterwood/lexell"> (top-right, x ~ 1230, y ~ 24)
  const btn1 = ex.lv_pointer_move(1230, 24);
  assert.equal(btn1 & 15, 1, "navigate button cursor must be CUR_POINTER");
  assert.equal(btn1 & 16, 16, "entering navigate button must return dirty=1");
  const btnInfo = readHoverInfo();
  assert.equal(btnInfo.isLink, true);
  assert.equal(btnInfo.href, "https://github.com/busterwood/lexell");
  assert.ok(btnInfo.w > 40 && btnInfo.h > 20, `invalid button rect: ${JSON.stringify(btnInfo)}`);

  // Move 2px inside the SAME button -> dirty MUST be 0!
  const btn2 = ex.lv_pointer_move(1232, 25);
  assert.equal(btn2 & 16, 0, "moving inside same navigate button must return dirty=0");

  // Find the inline LexDoc link "LexDB internals" from lv_texts and hover it!
  const tCount = ex.lv_texts_count(), tPtr = ex.lv_texts_ptr() >>> 0, tStride = ex.lv_text_stride();
  const tf32 = new Float32Array(wasmMemory.buffer, tPtr, tCount * tStride);
  const tu32 = new Uint32Array(wasmMemory.buffer, tPtr, tCount * tStride);
  let linkPt = null;
  for (let i = 0; i < tCount; i++) {
    const b = i * tStride;
    const s = readStr(tu32[b + 9], tu32[b + 10]);
    if (s.includes("LexDB internals")) { linkPt = { x: Math.round(tf32[b] + 10), y: Math.round(tf32[b + 1] + 6) }; break; }
  }
  assert.ok(linkPt, "inline link text run not found");
  const lnk1 = ex.lv_pointer_move(linkPt.x, linkPt.y);
  assert.equal(lnk1 & 15, 1, "inline link cursor must be CUR_POINTER");
  assert.equal(lnk1 & 16, 16, "entering inline link must return dirty=1");
  const lnkInfo = readHoverInfo();
  assert.equal(lnkInfo.isLink, true);
  assert.equal(lnkInfo.href, "/docs/lexdb");
  assert.ok(lnkInfo.w > 40 && lnkInfo.h > 10, `invalid inline link rect: ${JSON.stringify(lnkInfo)}`);

  // Move 2px inside the SAME inline link -> dirty MUST be 0!
  const lnk2 = ex.lv_pointer_move(linkPt.x + 2, linkPt.y);
  assert.equal(lnk2 & 16, 0, "moving inside same inline link must return dirty=0");

  // Dwell completes after >=80ms, then lv_tick returns 0 (0.0% idle CPU!)
  assert.ok((ex.lv_tick(100) & 4) !== 0, "dwell should emit prefetch once");
  assert.equal(ex.lv_tick(16), 0, "idle lv_tick must return 0 after dwell completes");

  console.log(`PASS [7/7] Dirty-only lv_pointer_move (same-item dirty=0) + lv_hover_info() verified across nav, button & inline link`);
}

console.log("\nALL STAGE 3 NODE TESTS PASSED!");
