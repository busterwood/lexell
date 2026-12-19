import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const webDir = path.join(__dirname, "..", "web");
const demosDir = path.join(webDir, "demos");
const wasmPath = path.join(webDir, "lexview.wasm");
const hostJsPath = path.join(webDir, "lexview-host.js");

const wasmBytes = fs.readFileSync(wasmPath);
const wasmGz = zlib.gzipSync(wasmBytes, { level: 9 });
const jsBytes = fs.readFileSync(hostJsPath);
const jsGz = zlib.gzipSync(jsBytes, { level: 9 });

console.log(`lexview.wasm:    ${wasmBytes.length} B raw (${(wasmBytes.length / 1024).toFixed(2)} KiB), ${wasmGz.length} B gzip (${(wasmGz.length / 1024).toFixed(2)} KiB)`);
console.log(`lexview-host.js: ${jsBytes.length} B raw (${(jsBytes.length / 1024).toFixed(2)} KiB), ${jsGz.length} B gzip (${(jsGz.length / 1024).toFixed(2)} KiB)`);

assert.ok(wasmBytes.length < 150 * 1024, `lexview.wasm raw size ${wasmBytes.length} exceeds 150 KiB target`);
assert.ok(jsBytes.length < 25 * 1024, `lexview-host.js raw size ${jsBytes.length} exceeds 25 KiB target`);
assert.ok(jsGz.length < 8 * 1024, `lexview-host.js gzip size ${jsGz.length} exceeds 8 KiB target`);

const decoder = new TextDecoder("utf-8");
const encoder = new TextEncoder();
let wasmMemory = null;

function readStr(ptr, len) {
  return decoder.decode(new Uint8Array(wasmMemory.buffer, ptr >>> 0, len >>> 0));
}

const imports = {
  env: {
    host_measure_text(ptr, len, sizePx, styleFlags) {
      if (!wasmMemory || len <= 0) return 0;
      const s = readStr(ptr, len);
      const cpCount = Array.from(s).length;
      const factor = (styleFlags & 4) ? 0.60 : ((styleFlags & 1) ? 0.58 : 0.54);
      return Math.max(1, Math.round(cpCount * sizePx * factor * 16));
    },
    wasm_trap(ptr, len) {
      const msg = wasmMemory ? readStr(ptr, len) : `trap@${ptr}`;
      throw new Error(`WASM trap: ${msg}`);
    },
  },
};

const { instance } = await WebAssembly.instantiate(wasmBytes, imports);
const ex = instance.exports;
wasmMemory = ex.memory;

// 1. Verify full ABI exports
const requiredExports = [
  "wasm_alloc",
  "wasm_free",
  "wasm_heap_used",
  "lv_init",
  "lv_resize",
  "lv_load_shell",
  "lv_load_doc",
  "lv_mount_stream",
  "lv_set_theme",
  "lv_set_reader_scale",
  "lv_set_param",
  "lv_render",
  "lv_quads_ptr",
  "lv_quads_count",
  "lv_quad_stride",
  "lv_texts_ptr",
  "lv_texts_count",
  "lv_text_stride",
  "lv_slots_ptr",
  "lv_slots_count",
  "lv_slot_stride",
  "lv_doc_content_height",
];
for (const name of requiredExports) {
  assert.equal(typeof ex[name], "function", `missing export: ${name}`);
}
assert.equal(ex.lv_quad_stride(), 13);
assert.equal(ex.lv_text_stride(), 11);
assert.equal(ex.lv_slot_stride(), 12);
console.log("PASS [1/6] WASM ABI exports & strides verified");

function withStr(str, fn) {
  const enc = encoder.encode(str);
  const p = ex.wasm_alloc(Math.max(1, enc.length));
  if (enc.length > 0) new Uint8Array(wasmMemory.buffer, p >>> 0, enc.length).set(enc);
  try {
    return fn(p, enc.length);
  } finally {
    ex.wasm_free(p);
  }
}

function readQuads() {
  const n = ex.lv_quads_count();
  const s = ex.lv_quad_stride();
  const ptr = ex.lv_quads_ptr() >>> 0;
  if (n === 0) return [];
  const f32 = new Float32Array(wasmMemory.buffer, ptr, n * s);
  const u32 = new Uint32Array(wasmMemory.buffer, ptr, n * s);
  const out = [];
  for (let i = 0; i < n; i++) {
    const b = i * s;
    out.push({
      x: f32[b + 0], y: f32[b + 1], w: f32[b + 2], h: f32[b + 3],
      bg: u32[b + 4], border: u32[b + 5],
      radius: f32[b + 6], borderW: f32[b + 7],
      clipX: f32[b + 8], clipY: f32[b + 9], clipW: f32[b + 10], clipH: f32[b + 11],
      flags: u32[b + 12],
    });
  }
  return out;
}

function readTexts() {
  const n = ex.lv_texts_count();
  const s = ex.lv_text_stride();
  const ptr = ex.lv_texts_ptr() >>> 0;
  if (n === 0) return [];
  const f32 = new Float32Array(wasmMemory.buffer, ptr, n * s);
  const u32 = new Uint32Array(wasmMemory.buffer, ptr, n * s);
  const out = [];
  for (let i = 0; i < n; i++) {
    const b = i * s;
    out.push({
      x: f32[b + 0], y: f32[b + 1], sizePx: f32[b + 2],
      style: u32[b + 3], rgba: u32[b + 4],
      clipX: f32[b + 5], clipY: f32[b + 6], clipW: f32[b + 7], clipH: f32[b + 8],
      text: readStr(u32[b + 9], u32[b + 10]),
    });
  }
  return out;
}

function readSlots() {
  const n = ex.lv_slots_count();
  const s = ex.lv_slot_stride();
  const ptr = ex.lv_slots_ptr() >>> 0;
  if (n === 0) return [];
  const f32 = new Float32Array(wasmMemory.buffer, ptr, n * s);
  const i32 = new Int32Array(wasmMemory.buffer, ptr, n * s);
  const u32 = new Uint32Array(wasmMemory.buffer, ptr, n * s);
  const out = [];
  for (let i = 0; i < n; i++) {
    const b = i * s;
    out.push({
      slotId: i32[b + 0], kind: i32[b + 1],
      x: f32[b + 2], y: f32[b + 3], w: f32[b + 4], h: f32[b + 5],
      clipX: f32[b + 6], clipY: f32[b + 7], clipW: f32[b + 8], clipH: f32[b + 9],
      uri: readStr(u32[b + 10], u32[b + 11]),
    });
  }
  return out;
}

// 2. Mail 3-pane workspace + mounted panes + theme switching + Popover
ex.lv_init(1280, 800);
const mailShell = fs.readFileSync(path.join(demosDir, "mail.lexsh"), "utf8");
const mailFolders = fs.readFileSync(path.join(demosDir, "mail-folders.lexsh"), "utf8");
const mailThreads = fs.readFileSync(path.join(demosDir, "mail-threads-inbox.lexsh"), "utf8");
const mailMsg = fs.readFileSync(path.join(demosDir, "mail-msg-402.lexd"), "utf8");

const shellNodes = withStr(mailShell, (p, n) => ex.lv_load_shell(p, n));
assert.ok(shellNodes > 10, `expected >10 shell nodes, got ${shellNodes}`);
withStr("ui:///mail/folders", (kp, kn) =>
  withStr(mailFolders, (dp, dn) => ex.lv_mount_stream(kp, kn, 1, dp, dn))
);
withStr("ui:///mail/inbox/threads", (kp, kn) =>
  withStr(mailThreads, (dp, dn) => ex.lv_mount_stream(kp, kn, 1, dp, dn))
);
withStr("doc:///mail/messages/msg-402", (kp, kn) =>
  withStr(mailMsg, (dp, dn) => ex.lv_mount_stream(kp, kn, 2, dp, dn))
);

ex.lv_render();
const mailQuads = readQuads();
const mailTexts = readTexts();
assert.ok(mailQuads.length >= 15, `expected >=15 mail quads, got ${mailQuads.length}`);
assert.ok(mailTexts.length >= 30, `expected >=30 mail text runs, got ${mailTexts.length}`);

for (const q of mailQuads) {
  assert.ok(Number.isFinite(q.x) && Number.isFinite(q.y) && q.w > 0 && q.h > 0, `invalid quad: ${JSON.stringify(q)}`);
  assert.ok(q.x >= -1 && q.x + q.w <= 1281, `quad out of horizontal bounds: x=${q.x} w=${q.w}`);
}
const allMailText = mailTexts.map((t) => t.text).join(" | ");
for (const expected of ["Mail", "Compose", "Search messages...", "Dec 19, 10:05", "Inbox", "Elena Rostova", "LexView Surface Compositor v4"]) {
  assert.ok(allMailText.includes(expected), `missing mail text "${expected}"`);
}

// Check theme switching alters root background RGBA
const slateRootBg = mailQuads[0].bg;
withStr("nordic", (p, n) => ex.lv_set_theme(p, n));
ex.lv_render();
const nordicRootBg = readQuads()[0].bg;
withStr("obsidian", (p, n) => ex.lv_set_theme(p, n));
ex.lv_render();
const obsidianRootBg = readQuads()[0].bg;
assert.notEqual(slateRootBg, nordicRootBg, "nordic theme must change background color");
assert.notEqual(slateRootBg, obsidianRootBg, "obsidian theme must change background color");
withStr("slate", (p, n) => ex.lv_set_theme(p, n));

// Check Popover toggle
ex.lv_render();
const qBeforePop = ex.lv_quads_count();
withStr("search_open", (kp, kn) => withStr("true", (vp, vn) => ex.lv_set_param(kp, kn, vp, vn)));
ex.lv_render();
const qAfterPop = ex.lv_quads_count();
assert.ok(qAfterPop > qBeforePop, `opening popover should emit additional quads (${qBeforePop} -> ${qAfterPop})`);
withStr("search_open", (kp, kn) => withStr("false", (vp, vn) => ex.lv_set_param(kp, kn, vp, vn)));
console.log(`PASS [2/6] Mail 3-pane workspace (${mailQuads.length} quads, ${mailTexts.length} text runs, themes & popover)`);

// 3. CAP Theorem LexDoc: wide viewport (1280x800) margin rail + math + slots
const capSrc = fs.readFileSync(path.join(demosDir, "cap-theorem.lexd"), "utf8");
const capBlocks = withStr(capSrc, (p, n) => ex.lv_load_doc(p, n));
assert.ok(capBlocks >= 8, `expected >=8 cap blocks, got ${capBlocks}`);
ex.lv_resize(1280, 800);
ex.lv_set_reader_scale(100);
ex.lv_render();

const wideTexts = readTexts();
const wideSlots = readSlots();
const wideJoined = wideTexts.map((t) => t.text).join(" | ");
assert.ok(!wideJoined.includes("published:"), "YAML frontmatter should not leak as prose text");
assert.ok(wideJoined.includes("The CAP Theorem"), "missing CAP title");
assert.ok(wideJoined.includes("P ⇒ ¬ (C ∧ A)"), `missing Unicode math equation in: ${wideJoined}`);
assert.ok(wideJoined.includes("AT A GLANCE"), "missing aside title");

const titleRunWide = wideTexts.find((t) => t.text.includes("The CAP Theorem"));
const asideRunWide = wideTexts.find((t) => t.text === "AT A GLANCE");
assert.ok(titleRunWide && asideRunWide);
assert.ok(
  asideRunWide.x > titleRunWide.x + 500,
  `on wide 1280px viewport, aside should sit in right margin rail (titleX=${titleRunWide.x}, asideX=${asideRunWide.x})`
);

// Verify aspect-locked SlotRects (16:5 embed + 16:9 video)
assert.equal(wideSlots.length, 2, `expected 2 slots (embed + video), got ${wideSlots.length}`);
const capSlot = wideSlots.find((s) => s.kind === 1);
const vidSlot = wideSlots.find((s) => s.kind === 2);
assert.ok(capSlot, "missing embed slot");
assert.ok(vidSlot, "missing video slot");
assert.equal(capSlot.uri, "pkg://sim/cap-partition@sha256:4a89f0...");
assert.ok(Math.abs(capSlot.w / capSlot.h - 16 / 5) < 0.02, `expected 16:5 embed ratio, got ${capSlot.w / capSlot.h}`);
assert.ok(Math.abs(vidSlot.w / vidSlot.h - 16 / 9) < 0.02, `expected 16:9 video ratio, got ${vidSlot.w / vidSlot.h}`);
console.log(
  `PASS [3/6] CAP Theorem wide layout (asideX=${asideRunWide.x.toFixed(0)} vs titleX=${titleRunWide.x.toFixed(0)}, embed=${capSlot.w.toFixed(0)}x${capSlot.h.toFixed(0)} [16:5])`
);

// 4. CAP Theorem narrow viewport (640x800): aside drops inline!
ex.lv_resize(640, 800);
ex.lv_render();
const narrowTexts = readTexts();
const titleRunNarrow = narrowTexts.find((t) => t.text.includes("The CAP Theorem"));
const asideRunNarrow = narrowTexts.find((t) => t.text === "AT A GLANCE");
assert.ok(titleRunNarrow && asideRunNarrow);
assert.ok(
  Math.abs(asideRunNarrow.x - titleRunNarrow.x) < 30,
  `on narrow 640px viewport, aside should render inline (titleX=${titleRunNarrow.x}, asideX=${asideRunNarrow.x})`
);
const narrowSlots = readSlots();
const narrowCapSlot = narrowSlots.find((s) => s.kind === 1);
assert.ok(Math.abs(narrowCapSlot.w / narrowCapSlot.h - 16 / 5) < 0.02, "narrow embed slot must stay 16:5");
console.log(
  `PASS [4/6] CAP Theorem narrow responsive layout (asideX=${asideRunNarrow.x.toFixed(0)} inline with titleX=${titleRunNarrow.x.toFixed(0)})`
);

// 5. Reader scale verification
ex.lv_resize(1280, 800);
ex.lv_set_reader_scale(100);
ex.lv_render();
const h100 = ex.lv_doc_content_height();
const tSize100 = readTexts().find((t) => t.text.includes("The CAP Theorem")).sizePx;

ex.lv_set_reader_scale(130);
ex.lv_render();
const h130 = ex.lv_doc_content_height();
const tSize130 = readTexts().find((t) => t.text.includes("The CAP Theorem")).sizePx;

assert.ok(h130 > h100, `130% scale height (${h130}) must exceed 100% height (${h100})`);
assert.ok(tSize130 > tSize100 * 1.25, `130% title size (${tSize130}) must scale from 100% (${tSize100})`);
ex.lv_set_reader_scale(100);
console.log(`PASS [5/6] Reader scale (${h100}px @ 100% -> ${h130}px @ 130%)`);

// 6. Zero heap growth across 250 repeated lv_render() frames
for (let i = 0; i < 5; i++) ex.lv_render(); // warm up steady-state buffers
const heapStart = ex.wasm_heap_used();
const memStart = wasmMemory.buffer.byteLength;
for (let i = 0; i < 250; i++) {
  ex.lv_render();
}
const heapEnd = ex.wasm_heap_used();
const memEnd = wasmMemory.buffer.byteLength;
assert.equal(heapEnd, heapStart, `heap grew over 250 frames: ${heapStart} -> ${heapEnd}`);
assert.equal(memEnd, memStart, `linear memory grew over 250 frames: ${memStart} -> ${memEnd}`);
console.log(`PASS [6/6] Zero heap growth over 250 render frames (heap=${heapEnd} B, linearMem=${memEnd / 1024} KiB)`);

console.log("\nALL STAGE 1 NODE TESTS PASSED!");
