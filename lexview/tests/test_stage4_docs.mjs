import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { resolveImageUri, resolveLexWUrl } from "../web/lexw-runner.js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const wasmPath = path.join(__dirname, "..", "web", "lexview.wasm");
const wasmBytes = fs.readFileSync(wasmPath);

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

function readTexts() {
  const n = ex.lv_texts_count(), s = ex.lv_text_stride(), ptr = ex.lv_texts_ptr() >>> 0;
  if (!n) return [];
  const f32 = new Float32Array(wasmMemory.buffer, ptr, n * s);
  const u32 = new Uint32Array(wasmMemory.buffer, ptr, n * s);
  const out = [];
  for (let i = 0; i < n; i++) {
    const b = i * s;
    out.push({ x: f32[b], y: f32[b + 1], sz: f32[b + 2], style: u32[b + 3], text: readStr(u32[b + 9], u32[b + 10]) });
  }
  return out;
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
    out.push({
      slotId: i32[b], kind: i32[b + 1],
      x: f32[b + 2], y: f32[b + 3], w: f32[b + 4], h: f32[b + 5],
      uri: readStr(u32[b + 10], u32[b + 11]),
    });
  }
  return out;
}

const sampleDoc = `---
title: LexDoc Tables & Images Test
published: 2026-12-19
tags: [lexview, tables, images]
---

# Lexell Overview

#### Benchmark Summary

| Area | Lexell | Baseline | Notes |
|---|---:|---:|---|
| Compile | **24.8 ms** | 54.5 ms | \`lxlc\` native build with [details](/docs/performance) |
| HTTP/3 | **420k req/s** | 210k req/s | Zero-allocation framing and *fast* path |

![image aspect=840:270 dark=./media/compile-dark.svg light=./media/compile-light.svg alt="Compile Chart"](./media/compile-light.svg)

![image aspect=390:844 maxw=340 alt="Mobile Screenshot"](./media/mobile-cap.png)

![Plain Markdown Screenshot](./media/plain-shot.png)

![video aspect=16:9 defer=click poster=/assets/video/taskman-demo-poster.jpg title="Taskman Walkthrough"](/assets/video/taskman-demo.mp4)

\`\`\`mermaid
flowchart LR
  A[LexDoc] --> B[WebGL2]
\`\`\`
`;

// 1. Parse & layout on desktop 1280x800
ex.lv_init(1280, 800);
const blocks = withStr(sampleDoc, (p, n) => ex.lv_load_doc(p, n));
assert.ok(blocks >= 6, `expected >= 6 blocks, got ${blocks}`);
ex.lv_render();

const texts = readTexts();
const joined = texts.map((t) => t.text).join(" ");
assert.ok(joined.includes("Benchmark Summary"), "H4 heading must render");
assert.ok(joined.includes("Area") && joined.includes("Compile") && joined.includes("24.8 ms"), "Table header and body cells must render");
assert.ok(joined.includes("lxlc"), "Inline code inside table cell must render");
assert.ok(joined.includes("details"), "Inline link inside table cell must render");

// Verify table column ordering: Area.x < Lexell.x < Baseline.x < Notes.x
const hdrArea = texts.find((t) => t.text === "Area");
const hdrLexell = texts.find((t) => t.text === "Lexell");
const hdrBaseline = texts.find((t) => t.text === "Baseline");
const hdrNotes = texts.find((t) => t.text === "Notes");
assert.ok(hdrArea && hdrLexell && hdrBaseline && hdrNotes, "All 4 table header columns must exist");
assert.ok(hdrArea.x < hdrLexell.x && hdrLexell.x < hdrBaseline.x && hdrBaseline.x < hdrNotes.x,
  `Table columns must be strictly ordered left-to-right: ${hdrArea.x}, ${hdrLexell.x}, ${hdrBaseline.x}, ${hdrNotes.x}`);
assert.ok(hdrNotes.x - hdrBaseline.x < 300 && (hdrArea.x < hdrLexell.x), "Proportional column widths applied");
console.log(`PASS [1/7] BLK_TABLE + BLK_H4 parsed & laid out (cols at x=${hdrArea.x.toFixed(0)}, ${hdrLexell.x.toFixed(0)}, ${hdrBaseline.x.toFixed(0)}, ${hdrNotes.x.toFixed(0)})`);

// 2. Verify all 3 BLK_IMAGE slots + 1 BLK_VIDEO slot + 1 Mermaid .lexw SLOT_EMBED
const slots = readSlots();
assert.equal(slots.length, 5, `expected 5 slots (3 image + 1 video + 1 mermaid .lexw), got ${slots.length}`);
const imgSlots = slots.filter((s) => s.kind === 3);
const vidSlots = slots.filter((s) => s.kind === 2);
const embSlots = slots.filter((s) => s.kind === 1);
assert.equal(imgSlots.length, 3, "Expected 3 SLOT_IMAGE slots");
assert.equal(vidSlots.length, 1, "Expected 1 SLOT_VIDEO slot");
assert.equal(embSlots.length, 1, "Expected 1 SLOT_EMBED slot for mermaid .lexw");

const mmdSlot = embSlots[0];
assert.equal(mmdSlot.uri, "./widgets/mermaid.lexw.wasm");
assert.equal(resolveLexWUrl(mmdSlot.uri), "./widgets/mermaid.lexw.wasm");
assert.equal(resolveLexWUrl("https://cdn.example.org/sim/cap-partition.lexw"), "./widgets/cap-partition.lexw.wasm");
assert.equal(ex.lv_stat(2, mmdSlot.slotId), 1, "mermaid slot deferMode must be DEFER_VISIBLE (1)");
const mmdMetaLen = ex.lv_stat(10, mmdSlot.slotId);
assert.ok(mmdMetaLen > 0, "mermaid slot must carry raw Mermaid source in cold slot metadata");
const mmdMeta = readStr(ex.lv_stat(11, 0) >>> 0, mmdMetaLen);
assert.ok(mmdMeta.includes("flowchart LR") && mmdMeta.includes("A[LexDoc] --> B[WebGL2]"), `unexpected mermaid meta: ${mmdMeta}`);

const chartSlot = imgSlots[0];
assert.equal(chartSlot.uri, "./media/compile-dark.svg|./media/compile-light.svg");
assert.ok(Math.abs(chartSlot.w / chartSlot.h - 840 / 270) < 0.02, `chart aspect ratio mismatch: ${chartSlot.w}/${chartSlot.h}`);

const mobileSlot = imgSlots[1];
assert.equal(mobileSlot.uri, "./media/mobile-cap.png");
assert.ok(Math.abs(mobileSlot.w - 340) < 0.5, `maxw=340 must clamp slot width to 340, got ${mobileSlot.w}`);
assert.ok(Math.abs(mobileSlot.w / mobileSlot.h - 390 / 844) < 0.02, `mobile aspect ratio mismatch: ${mobileSlot.w}/${mobileSlot.h}`);

const plainSlot = imgSlots[2];
assert.equal(plainSlot.uri, "./media/plain-shot.png");
assert.ok(Math.abs(plainSlot.w / plainSlot.h - 16 / 10) < 0.02, `plain image default 16:10 mismatch: ${plainSlot.w}/${plainSlot.h}`);

const vidSlot = vidSlots[0];
assert.equal(vidSlot.uri, "/assets/video/taskman-demo.mp4");
assert.ok(Math.abs(vidSlot.w / vidSlot.h - 16 / 9) < 0.02, `video 16:9 mismatch: ${vidSlot.w}/${vidSlot.h}`);
assert.equal(ex.lv_stat(2, vidSlot.slotId), 2, "video deferMode must be DEFER_CLICK (2)");
const vMetaLen = ex.lv_stat(10, vidSlot.slotId);
assert.ok(vMetaLen > 0, "video slot must carry title|poster metadata");
const vMeta = readStr(ex.lv_stat(11, 0) >>> 0, vMetaLen);
assert.equal(vMeta, "Taskman Walkthrough|/assets/video/taskman-demo-poster.jpg");
console.log(`PASS [2/4] BLK_IMAGE + BLK_VIDEO slots verified (chart=${chartSlot.w.toFixed(0)}x${chartSlot.h.toFixed(0)}, mobile=${mobileSlot.w.toFixed(0)}x${mobileSlot.h.toFixed(0)}, video=${vidSlot.w.toFixed(0)}x${vidSlot.h.toFixed(0)} meta="${vMeta}")`);

// 3. Verify dark/light theme URI resolution
assert.equal(resolveImageUri(chartSlot.uri, "slate"), "./media/compile-dark.svg");
assert.equal(resolveImageUri(chartSlot.uri, "obsidian"), "./media/compile-dark.svg");
assert.equal(resolveImageUri(chartSlot.uri, "nordic"), "./media/compile-light.svg");
assert.equal(resolveImageUri(chartSlot.uri, "sepia"), "./media/compile-light.svg");
assert.equal(resolveImageUri(plainSlot.uri, "nordic"), "./media/plain-shot.png");
console.log("PASS [3/4] Dark/light theme image variant resolution verified (slate/obsidian -> dark, nordic/sepia -> light)");

// 4. Verify zero heap growth over 250 consecutive render frames with tables + images!
ex.lv_set_doc_scroll(10);
ex.lv_render();
const heapBefore = ex.wasm_heap_used();
const pagesBefore = wasmMemory.buffer.byteLength;
for (let i = 0; i < 250; i++) {
  ex.lv_set_doc_scroll(i % 200);
  ex.lv_render();
}
const heapAfter = ex.wasm_heap_used();
const pagesAfter = wasmMemory.buffer.byteLength;
assert.equal(heapAfter, heapBefore, `Heap grew over 250 frames: ${heapBefore} -> ${heapAfter}`);
assert.equal(pagesAfter, pagesBefore, `Linear memory grew over 250 frames: ${pagesBefore} -> ${pagesAfter}`);
console.log(`PASS [4/5] Zero heap growth over 250 table+image render frames (heap=${heapAfter} B, linearMem=${pagesAfter / 1024} KiB)`);

// 5. Verify multi-doc stream & cold slot eviction (switching through 16 docs must NOT accumulate WASM memory or slots!)
const siteShell = `<Shell dir="col" w="grow" h="grow" theme="slate">
  <Param name="page" value="doc0" />
  <Viewport w="grow(1)" h="grow(1)" bg="bg">
    <Mount slot="reader" src="/site/docs/{page}.lexd" defer="eager" expect="doc" />
  </Viewport>
</Shell>`;
withStr(siteShell, (p, n) => ex.lv_load_shell(p, n));
function makeDoc(idx, nImgs) {
  let out = `---\ntitle: Doc ${idx}\n---\n\n# Document ${idx}\n\n`;
  for (let k = 0; k < 20; k++) out += `Paragraph ${k} of document ${idx} with **bold**, \`code\`, and [link](/docs/d${k}).\n\n`;
  for (let m = 0; m < nImgs; m++) out += `![image aspect=16:9 alt="Shot ${m}"](./media/d${idx}-img${m}.png)\n\n`;
  return out;
}
// Warm up on doc 0 (6 images) and doc 1 (12 images)
withStr("/site/docs/doc0.lexd", (kp, kn) => withStr(makeDoc(0, 6), (dp, dn) => ex.lv_mount_stream(kp, kn, 2, dp, dn)));
withStr("page", (kp, kn) => withStr("doc0", (vp, vn) => ex.lv_set_param(kp, kn, vp, vn)));
ex.lv_render();
const slotsDoc0 = ex.lv_stat(0, 0);
assert.equal(slotsDoc0, 7, `expected 1 mount + 6 image slots on doc0, got ${slotsDoc0}`);

const heapBaseline = ex.wasm_heap_used();
for (let i = 1; i <= 16; i++) {
  const slug = `doc${i}`;
  const imgs = (i % 3 === 0) ? 10 : 4;
  withStr(`/site/docs/${slug}.lexd`, (kp, kn) => withStr(makeDoc(i, imgs), (dp, dn) => ex.lv_mount_stream(kp, kn, 2, dp, dn)));
  withStr("page", (kp, kn) => withStr(slug, (vp, vn) => ex.lv_set_param(kp, kn, vp, vn)));
  ex.lv_render();
  const activeSlots = ex.lv_stat(0, 0);
  assert.equal(activeSlots, 1 + imgs, `stale slots leaked on ${slug}: expected ${1 + imgs}, got ${activeSlots}`);
}
// Return to a small 1-image doc: active slots and heap must stay bounded (no 16-doc accumulation!)
withStr("/site/docs/small.lexd", (kp, kn) => withStr(makeDoc(99, 1), (dp, dn) => ex.lv_mount_stream(kp, kn, 2, dp, dn)));
withStr("page", (kp, kn) => withStr("small", (vp, vn) => ex.lv_set_param(kp, kn, vp, vn)));
ex.lv_render();
assert.equal(ex.lv_stat(0, 0), 2, `expected 2 active slots (1 mount + 1 image), got ${ex.lv_stat(0, 0)}`);
const heapEnd = ex.wasm_heap_used();
assert.ok(heapEnd < heapBaseline + 64 * 1024, `WASM heap accumulated across 16 docs: baseline=${heapBaseline} B, end=${heapEnd} B`);
console.log(`PASS [5/6] Multi-doc stream & slot eviction verified across 17 docs (activeSlots=2, heap=${heapBaseline}->${heapEnd} B)`);

// 6. Verify custom <Theme scheme="light|dark"> + <Font role="display|body|serif|mono"> + 0x27/0x28 TLV round-trip
const brandedShell = `<Shell dir="col" w="grow" h="grow" theme="auto">
  <Theme name="postmark-paper" label="Paper" scheme="light" bg="#faf7f2" surface="#f2ece2" text="#1f1b16" accent="#b45309" />
  <Theme name="postmark-night" label="Night" scheme="dark" bg="#141210" surface="#1e1b18" text="#f4efe6" accent="#f59e0b" />
  <Font role="display" name="Newsreader" src="/static/fonts/newsreader-700.woff2" weight="700" integrity="sha256-deadbeef" />
  <Font role="body" name="Plus Jakarta Sans" src="/static/fonts/jakarta-400.woff2" weight="400" />
  <Font role="serif" name="Newsreader" src="/static/fonts/newsreader-400.woff2" weight="400" style="italic" />
  <Row h="fixed(48)" pad="0 4" align="center" bg="surface">
    <Text font="display" weight="bold" size="lg">Postmark</Text>
  </Row>
  <Viewport w="grow(1)" h="grow(1)" bg="bg">
    <Mount slot="reader" src="/branded/letter.lexd" defer="eager" expect="doc" />
  </Viewport>
</Shell>`;

// Verify 1-to-1 lossless TLV round-trip for OP_DECL_THEME (0x27) & OP_DECL_FONT (0x28)
const tlvLen1 = withStr(brandedShell, (p, n) => ex.lv_encode_tlv(p, n));
assert.ok(tlvLen1 > 120, `expected branded shell TLV > 120 B, got ${tlvLen1}`);
const tlvBytes1 = new Uint8Array(wasmMemory.buffer.slice(ex.lv_tlv_buf_ptr() >>> 0, (ex.lv_tlv_buf_ptr() >>> 0) + tlvLen1));
assert.ok(tlvBytes1.includes(0x27), "TLV must contain OP_DECL_THEME (0x27)");
assert.ok(tlvBytes1.includes(0x28), "TLV must contain OP_DECL_FONT (0x28)");
const pTlv = ex.wasm_alloc(tlvBytes1.length);
new Uint8Array(wasmMemory.buffer, pTlv >>> 0, tlvBytes1.length).set(tlvBytes1);
const decLen = ex.lv_decode_tlv_to_text(pTlv, tlvBytes1.length);
ex.wasm_free(pTlv);
const decText = readStr(ex.lv_tlv_text_ptr() >>> 0, decLen);
assert.ok(decText.includes('<Theme name="postmark-paper" scheme="light"'), "Decoded TLV must contain light Theme");
assert.ok(decText.includes('<Font role="display" name="Newsreader"'), "Decoded TLV must contain display Font");
const tlvLen2 = withStr(decText, (p, n) => ex.lv_encode_tlv(p, n));
const tlvBytes2 = new Uint8Array(wasmMemory.buffer.slice(ex.lv_tlv_buf_ptr() >>> 0, (ex.lv_tlv_buf_ptr() >>> 0) + tlvLen2));
assert.deepEqual(Array.from(tlvBytes2), Array.from(tlvBytes1), "OP_DECL_THEME & OP_DECL_FONT TLV round-trip must be byte-identical");

// Verify auto light/dark scheme resolution + declared theme/font metadata + STYLE_DISPLAY/STYLE_SERIF flags
withStr(brandedShell, (p, n) => ex.lv_load_shell(p, n));
withStr("/branded/letter.lexd", (kp, kn) => withStr("# Evening Dispatch\n\nCalm serif body prose.\n", (dp, dn) => ex.lv_mount_stream(kp, kn, 2, dp, dn)));
assert.equal(ex.lv_stat(12, 0), 2, "Expected 2 declared themes");
assert.equal(ex.lv_stat(15, 0), 3, "Expected 3 declared fonts");
const readStatStr = (k, a = 0) => { const n = ex.lv_stat(k, a); return n > 0 ? readStr(ex.lv_stat(11, 0) >>> 0, n) : ""; };
ex.lv_set_color_scheme(0); // OS Light
const activeLight = readStatStr(14, 0);
assert.ok(activeLight.startsWith("postmark-paper|") && activeLight.includes("|#faf7f2|") && activeLight.includes("|#b45309|"), `expected postmark-paper active in light mode, got ${activeLight}`);
ex.lv_set_color_scheme(1); // OS Dark
const activeDark = readStatStr(14, 0);
assert.ok(activeDark.startsWith("postmark-night|") && activeDark.includes("|#141210|") && activeDark.includes("|#f59e0b|"), `expected postmark-night active in dark mode, got ${activeDark}`);
assert.ok(readStatStr(16, 0).startsWith("display|Newsreader|/static/fonts/newsreader-700.woff2|700|normal|sha256-deadbeef"), "Font 0 metadata mismatch");

ex.lv_render();
const brandedTexts = readTexts();
const brandTitle = brandedTexts.find((t) => t.text === "Postmark");
const docH1 = brandedTexts.find((t) => t.text.includes("Evening"));
const docBody = brandedTexts.find((t) => t.text.includes("Calm"));
assert.ok(brandTitle && (brandTitle.style & 32) !== 0, "Text font=display must emit STYLE_DISPLAY (32)");
assert.ok(docH1 && (docH1.style & 32) !== 0, "LexDoc H1 must emit STYLE_DISPLAY (32)");
assert.ok(docBody && (docBody.style & 64) !== 0, "LexDoc body must emit STYLE_SERIF (64) when serif font declared");
console.log(`PASS [6/7] Custom <Theme scheme=light|dark> + <Font role=display|body|serif> + 0x27/0x28 TLV round-trip verified (${tlvLen1} B)`);

// 7. Verify standalone zero-network mermaid.lexw.wasm (2 imports only, all repo diagrams, source toggle & 0 B heap drift)
const mmdWasmPath = path.join(__dirname, "..", "web", "widgets", "mermaid.lexw.wasm");
const mmdBytes = fs.readFileSync(mmdWasmPath);
const mmdMod = await WebAssembly.compile(mmdBytes);
const mmdImports = WebAssembly.Module.imports(mmdMod);
assert.equal(mmdImports.length, 2, `mermaid.lexw.wasm must have strictly 2 imports (Red Line #5), got ${mmdImports.map((i) => i.name).join(",")}`);
let mmdMem = null;
const mmdInst = await WebAssembly.instantiate(mmdMod, {
  env: {
    wasm_trap(ptr, len) { throw new Error(`mermaid.lexw trap: ${mmdMem ? decoder.decode(new Uint8Array(mmdMem.buffer, ptr >>> 0, len >>> 0)) : ptr}`); },
    host_measure_text(ptr, len, sz, st) {
      if (!mmdMem || len <= 0) return 0;
      const s = decoder.decode(new Uint8Array(mmdMem.buffer, ptr >>> 0, len >>> 0));
      return Math.max(1, Math.round(Array.from(s).length * sz * ((st & 4) ? 0.6 : 0.56) * 16));
    },
  },
});
const mx = mmdInst.exports;
mmdMem = mx.memory;
mx.lexw_init(760, 340);
mx.lexw_set_theme(0xffffffff | 0, 0xfff9f5f1 | 0, 0xffe1d5cb | 0, 0xff2a170f | 0, 0xff695547 | 0, 0xffeb6325 | 0, 0xff4aa316 | 0, 0xff0977d9 | 0, 0xff2626dc | 0);

function setMmdInput(src) {
  const enc = encoder.encode(src);
  const p = mx.wasm_alloc(Math.max(1, enc.length));
  if (enc.length > 0) new Uint8Array(mmdMem.buffer, p >>> 0, enc.length).set(enc);
  try { return mx.lexw_set_input(p, enc.length); } finally { mx.wasm_free(p); }
}

// Test every real Mermaid diagram across all top-level docs (including all 4 in LEXDB.md)
const repoRoot = path.join(__dirname, "..", "..");
let totalDiagrams = 0;
for (const fname of fs.readdirSync(repoRoot).filter((f) => f.endsWith(".md")).sort()) {
  const md = fs.readFileSync(path.join(repoRoot, fname), "utf-8");
  for (const m of md.matchAll(/```mermaid\r?\n([\s\S]*?)```/g)) {
    const kind = setMmdInput(m[1].trim());
    assert.ok(kind === 1 || kind === 2, `${fname} diagram must parse as flowchart(1) or sequence(2), got ${kind}`);
    mx.lexw_render();
    assert.ok(mx.lexw_quads_count() >= 4, `${fname} diagram must emit quads`);
    assert.ok(mx.lexw_vecs_count() >= 1, `${fname} diagram must emit vector primitives`);
    assert.ok(mx.lexw_texts_count() >= 3, `${fname} diagram must emit labels`);
    totalDiagrams++;
  }
}
assert.ok(totalDiagrams >= 12, `expected >= 12 repo mermaid diagrams tested, got ${totalDiagrams}`);

// Interactive Source <-> Diagram toggle
assert.equal(mx.lexw_state(5), 0, "must start in Diagram view");
assert.equal(mx.lexw_pointer_down(725, 14), 1, "clicking Source button must toggle view");
assert.equal(mx.lexw_state(5), 1, "must now be in Source view");
mx.lexw_render();
assert.equal(mx.lexw_pointer_down(725, 14), 1, "clicking Diagram button must toggle back");
assert.equal(mx.lexw_state(5), 0, "must return to Diagram view");

// Zero heap drift over 250 consecutive renders
mx.lexw_render();
const mmdHeap0 = mx.wasm_heap_used();
for (let i = 0; i < 250; i++) mx.lexw_render();
const mmdHeap1 = mx.wasm_heap_used();
assert.equal(mmdHeap1, mmdHeap0, `mermaid.lexw heap grew over 250 renders: ${mmdHeap0} -> ${mmdHeap1}`);
console.log(`PASS [7/7] Zero-network mermaid.lexw.wasm verified (2 imports, ${totalDiagrams} repo diagrams rendered, Source toggle, 0 B heap drift, ${(mmdBytes.length / 1024).toFixed(1)} KiB raw)`);

console.log("\nALL STAGE 4 LEXDOC TABLE & IMAGE TESTS PASSED!");
