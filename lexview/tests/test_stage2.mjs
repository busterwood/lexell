import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const webDir = path.join(__dirname, "..", "web");
const demosDir = path.join(webDir, "demos");
const wasmPath = path.join(webDir, "lexview.wasm");
const widgetPath = path.join(webDir, "widgets", "cap-partition.lexw.wasm");

const wasmBytes = fs.readFileSync(wasmPath);
const wasmGz = zlib.gzipSync(wasmBytes, { level: 9 });
const widgetBytes = fs.readFileSync(widgetPath);
const widgetGz = zlib.gzipSync(widgetBytes, { level: 9 });

console.log(`lexview.wasm:             ${wasmBytes.length} B raw (${(wasmBytes.length / 1024).toFixed(2)} KiB), ${wasmGz.length} B gzip (${(wasmGz.length / 1024).toFixed(2)} KiB)`);
console.log(`cap-partition.lexw.wasm:  ${widgetBytes.length} B raw (${(widgetBytes.length / 1024).toFixed(2)} KiB), ${widgetGz.length} B gzip (${(widgetGz.length / 1024).toFixed(2)} KiB)`);
assert.ok(wasmBytes.length <= 155 * 1024, `lexview.wasm raw size ${wasmBytes.length} exceeds budget`);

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
      const cpCount = Array.from(s).length;
      const factor = (styleFlags & 4) ? 0.60 : ((styleFlags & 1) ? 0.58 : 0.54);
      return Math.max(1, Math.round(cpCount * sizePx * factor * 16));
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

function getParam(k) {
  const n = withStr(k, (p, l) => ex.lv_get_param_len(p, l));
  if (n <= 0) return "";
  const ptr = withStr(k, (p, l) => ex.lv_get_param_ptr(p, l)) >>> 0;
  return readStr(ptr, n);
}

function readTexts() {
  const n = ex.lv_texts_count(), s = ex.lv_text_stride(), ptr = ex.lv_texts_ptr() >>> 0;
  if (!n) return [];
  const f32 = new Float32Array(wasmMemory.buffer, ptr, n * s);
  const u32 = new Uint32Array(wasmMemory.buffer, ptr, n * s);
  const out = [];
  for (let i = 0; i < n; i++) {
    const b = i * s;
    out.push({ x: f32[b], y: f32[b + 1], sizePx: f32[b + 2], text: readStr(u32[b + 9], u32[b + 10]) });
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
    out.push({ slotId: i32[b], kind: i32[b + 1], x: f32[b + 2], y: f32[b + 3], w: f32[b + 4], h: f32[b + 5], uri: readStr(u32[b + 10], u32[b + 11]) });
  }
  return out;
}

function readSchedCmds() {
  const n = ex.lv_scheduler_cmds_count(), s = ex.lv_scheduler_cmd_stride(), ptr = ex.lv_scheduler_cmds_ptr() >>> 0;
  if (!n || !ptr) return [];
  const u32 = new Uint32Array(wasmMemory.buffer, ptr, n * s);
  const out = [];
  for (let i = 0; i < n; i++) {
    const b = i * s;
    out.push({
      kind: u32[b], slotId: u32[b + 1], urgency: u32[b + 2], incremental: u32[b + 3],
      reqW: u32[b + 4], surfaceType: u32[b + 5], uri: u32[b + 7] ? readStr(u32[b + 6], u32[b + 7]) : "",
    });
  }
  return out;
}

function readEvents() {
  const n = ex.lv_events_count(), s = ex.lv_event_stride(), ptr = ex.lv_events_ptr() >>> 0;
  if (!n || !ptr) return [];
  const u32 = new Uint32Array(wasmMemory.buffer, ptr, n * s);
  const f32 = new Float32Array(wasmMemory.buffer, ptr, n * s);
  const out = [];
  for (let i = 0; i < n; i++) {
    const b = i * s;
    out.push({
      kind: u32[b], a: u32[b + 2] ? readStr(u32[b + 1], u32[b + 2]) : "",
      b: u32[b + 4] ? readStr(u32[b + 3], u32[b + 4]) : "",
      x: f32[b + 5], y: f32[b + 6], w: f32[b + 7], h: f32[b + 8], flags: u32[b + 9],
    });
  }
  return out;
}

// =========================================================================
// TEST 1: Lossless Binary TLV 1-to-1 Round-Trip + Red Line #6 Enforcement
// =========================================================================
{
  const src = `<Shell dir="col" w="grow" h="grow" theme="slate">
  <Param name="tab" value="home" />
  <Col w="grow" h="grow" gap="2">
    <Mount module="nav" stream="ui:///nav" defer="eager" />
    <Mount slot="feed" stream="doc:///feed" defer="visible" />
    <Mount slot="video" stream="media:///demo.mp4" defer="click" />
    <Image src="media:///hero.avif" aspect="16:9" w="fixed(400)" h="fit" bg="#1a2332"
           preload="true" loading="lazy" fetchpriority="high" srcset="2x" sizes="100vw" preconnect="x" decoding="async" />
    <FileInput accept="image/*" max_dim="2048" multiple="true" name="listing_photos" strip_exif="true" />
    <Button id="expensive" label="Expensive Report" get="/api/report" target="#out" concurrency="latest" no_prefetch="true" />
  </Col>
</Shell>`;

  // Verify Red Line #6 banned attributes are explicitly dropped!
  withStr(src, (p, n) => ex.lv_load_shell(p, n));
  assert.equal(ex.lv_stat(6, 0), 7, "all 7 legacy network hint attributes must be rejected/dropped");

  // Verify zero-CLS <Image aspect="16:9" w="fixed(400)" h="fit" /> computes exact height 225px!
  ex.lv_init(1280, 800);
  ex.lv_render();
  const imgSlots = readSlots().filter((s) => s.kind === 3);
  assert.equal(imgSlots.length, 1, "expected 1 image slot");
  assert.ok(Math.abs(imgSlots[0].w - 400) < 0.5 && Math.abs(imgSlots[0].h - 225) < 0.5, `zero-CLS 16:9 image expected 400x225, got ${imgSlots[0].w}x${imgSlots[0].h}`);

  // Encode to binary TLV
  const tlvLen1 = withStr(src, (p, n) => ex.lv_encode_tlv(p, n));
  assert.ok(tlvLen1 > 40, `expected binary TLV > 40 B, got ${tlvLen1}`);
  const tlvPtr1 = ex.lv_tlv_buf_ptr() >>> 0;
  const tlv1 = new Uint8Array(wasmMemory.buffer.slice(tlvPtr1, tlvPtr1 + tlvLen1));

  // Verify magic "LVT1" and presence of opcodes 0x23 (OP_LEAF_MOUNT), 0x24 (OP_LEAF_IMAGE), 0x25 (OP_LEAF_FILE_INPUT), 0x39 (ATTR_ACTION)
  assert.equal(String.fromCharCode(tlv1[0], tlv1[1], tlv1[2], tlv1[3]), "LVT1");
  assert.ok(tlv1.includes(0x23), "TLV must contain OP_LEAF_MOUNT (0x23)");
  assert.ok(tlv1.includes(0x24), "TLV must contain OP_LEAF_IMAGE (0x24)");
  assert.ok(tlv1.includes(0x25), "TLV must contain OP_LEAF_FILE_INPUT (0x25)");
  assert.ok(tlv1.includes(0x39), "TLV must contain ATTR_ACTION (0x39)");

  // Inspect OP_LEAF_FILE_INPUT (0x25): flags:u8 (bit0=multiple=1, bit1=strip_exif=2 -> 3), field_id:u32, max_dim:u16=2048, accept="image/*"
  let foundFileInput = false;
  for (let i = 4; i < tlv1.length - 9; i++) {
    if (tlv1[i] === 0x25) {
      const fl = tlv1[i + 1];
      const maxDim = tlv1[i + 6] | (tlv1[i + 7] << 8);
      const aLen = tlv1[i + 8] | (tlv1[i + 9] << 8);
      if (fl === 3 && maxDim === 2048 && aLen === 7) {
        const mime = decoder.decode(tlv1.subarray(i + 10, i + 10 + aLen));
        if (mime === "image/*") foundFileInput = true;
      }
    }
  }
  assert.ok(foundFileInput, "OP_LEAF_FILE_INPUT (0x25) wire operands (flags=3, max_dim=2048, accept=image/*) must match spec");

  // Inspect ATTR_ACTION concurrency byte has NO_PREFETCH bit 7 (0x80) set!
  let foundNoPrefetchBit = false;
  for (let i = 4; i < tlv1.length - 4; i++) {
    if (tlv1[i] === 0x39) {
      const actKind = tlv1[i + 3];
      const conc = tlv1[i + 4];
      if (actKind === 1 && (conc & 0x80) === 0x80) foundNoPrefetchBit = true;
    }
  }
  assert.ok(foundNoPrefetchBit, "ATTR_ACTION (0x39) must encode NO_PREFETCH (0x80) in concurrency byte");

  // Decode TLV back to canonical .lexsh text
  const txtLen1 = withBytes(tlv1, (p, n) => ex.lv_decode_tlv_to_text(p, n));
  const txt1 = readStr(ex.lv_tlv_text_ptr() >>> 0, txtLen1);
  assert.ok(txt1.includes('defer="eager"'), "decoded TLV missing defer=eager");
  assert.ok(txt1.includes('defer="visible"'), "decoded TLV missing defer=visible");
  assert.ok(txt1.includes('defer="click"'), "decoded TLV missing defer=click");
  assert.ok(txt1.includes('<Image src="media:///hero.avif" aspect="16:9"'), "decoded TLV missing canonical Image");
  assert.ok(txt1.includes('<FileInput accept="image/*" max_dim="2048" multiple="true" strip_exif="true" name="listing_photos"'), `decoded TLV missing canonical FileInput:\n${txt1}`);
  assert.ok(txt1.includes('no_prefetch="true"'), "decoded TLV missing no_prefetch=true");
  for (const banned of ["preload", "loading", "fetchpriority", "srcset", "sizes", "preconnect", "decoding"]) {
    assert.ok(!txt1.includes(banned), `banned legacy attr ${banned} must not appear in TLV output`);
  }

  // Re-encode decoded text -> re-decode: strict 1-to-1 idempotence!
  const tlvLen2 = withStr(txt1, (p, n) => ex.lv_encode_tlv(p, n));
  const tlvPtr2 = ex.lv_tlv_buf_ptr() >>> 0;
  const tlv2 = new Uint8Array(wasmMemory.buffer.slice(tlvPtr2, tlvPtr2 + tlvLen2));
  const txtLen2 = withBytes(tlv2, (p, n) => ex.lv_decode_tlv_to_text(p, n));
  const txt2 = readStr(ex.lv_tlv_text_ptr() >>> 0, txtLen2);
  assert.equal(txt2, txt1, "TLV text/binary round-trip must be strictly 1-to-1 idempotent");
  console.log(`PASS [1/8] Lossless Binary TLV 1-to-1 round-trip (${tlvLen1} B, 0x23/0x24/0x25/0x39+NO_PREFETCH, 7 legacy attrs rejected)`);
}

// =========================================================================
// TEST 2: Compositor Frustum Scheduler + Hot/Cold Arena Invariant
// =========================================================================
{
  const schedShell = `<Shell dir="col" w="grow" h="grow" theme="slate">
  <Scroll id="s" w="grow" h="grow">
    <Col w="grow" h="fit">
      <Image src="media:///in-view.jpg" aspect="16:9" w="fixed(400)" h="fit" />
      <Mount slot="click-slot" stream="media:///poster.mp4" defer="click" w="fixed(400)" h="fixed(200)" />
      <Spacer h="fixed(500)" />
      <Image src="media:///skirt-near.jpg" aspect="16:9" w="fixed(400)" h="fit" />
      <Spacer h="fixed(1500)" />
      <Image src="media:///far-off.jpg" aspect="16:9" w="fixed(400)" h="fit" />
      <Mount slot="vis-far" stream="doc:///far" defer="visible" w="fixed(400)" h="fixed(100)" />
    </Col>
  </Scroll>
</Shell>`;

  ex.lv_init(800, 600);
  ex.lv_set_dpr(2000); // 2.0x DPR!
  ex.lv_set_metered(0); // default skirt = 1.5 * 600 = 900px
  withStr(schedShell, (p, n) => ex.lv_load_shell(p, n));
  ex.lv_render();

  const cmds1 = readSchedCmds();
  const inViewCmd = cmds1.find((c) => c.uri === "media:///in-view.jpg");
  const skirtCmd = cmds1.find((c) => c.uri === "media:///skirt-near.jpg");
  const farCmd = cmds1.find((c) => c.uri === "media:///far-off.jpg");
  const clickCmd = cmds1.find((c) => c.uri === "media:///poster.mp4");

  assert.ok(inViewCmd && inViewCmd.kind === 1 && inViewCmd.urgency === 1 && inViewCmd.incremental === 0, `expected in-view urgency=1: ${JSON.stringify(inViewCmd)}`);
  assert.equal(inViewCmd.reqW, 800, `expected req_w = ceil(400 * 2.0) = 800, got ${inViewCmd.reqW}`);
  assert.ok(skirtCmd && skirtCmd.kind === 1 && skirtCmd.urgency === 5 && skirtCmd.incremental === 1, `expected skirt urgency=5 incremental: ${JSON.stringify(skirtCmd)}`);
  assert.equal(farCmd, undefined, "far off-screen image beyond skirt must NOT be fetched");
  assert.equal(clickCmd, undefined, "defer=click mount must remain UNMOUNTED in frustum pass");

  // Hot/Cold Arena Invariant: snapshot hot arena geometry before/after cold state transitions!
  const hotLen = ex.lv_stat(3, 0);
  assert.ok(hotLen >= 5, "hot arena should record layout nodes");
  const hotSnapshotBefore = [];
  for (let i = 0; i < hotLen; i++) hotSnapshotBefore.push([ex.lv_stat(4, i), ex.lv_stat(5, i)]);

  // Verify defer="click" slot is UNMOUNTED (0), then click inside it (x=100, y=300) -> CONNECTING (1) + SCHED_MOUNT_OPEN!
  const clickSlotId = 2; // slot 1=in-view image, slot 2=click-slot mount
  assert.equal(ex.lv_stat(2, clickSlotId), 2, "click-slot must have defer=CLICK (2) in cold table");
  assert.equal(ex.lv_stat(1, clickSlotId), 0, "click-slot must be UNMOUNTED (0) before click");
  ex.lv_pointer_down(100, 300);
  const clickCmds = readSchedCmds();
  assert.ok(clickCmds.some((c) => c.kind === 2 && c.uri === "media:///poster.mp4"), "clicking defer=click slot must emit SCHED_MOUNT_OPEN");
  assert.equal(ex.lv_stat(1, clickSlotId), 1, "click-slot must transition UNMOUNTED -> CONNECTING (1)");

  // Transition cold slot states and re-verify hot arena is 100% untouched!
  ex.lv_set_slot_state(clickSlotId, 2);
  ex.lv_set_slot_state(clickSlotId, 3);
  assert.equal(ex.lv_stat(3, 0), hotLen);
  for (let i = 0; i < hotLen; i++) {
    assert.deepEqual([ex.lv_stat(4, i), ex.lv_stat(5, i)], hotSnapshotBefore[i], "hot layout arrays must remain untouched by mount lifecycle transitions");
  }

  // Test Metered skirt reduction (0.5 * 600 = 300px): skirt-near at y=925 (d=325 > 300) must NOT fetch when metered!
  ex.lv_set_metered(1);
  withStr(schedShell, (p, n) => ex.lv_load_shell(p, n));
  ex.lv_render();
  const cmdsMetered = readSchedCmds();
  assert.ok(cmdsMetered.some((c) => c.uri === "media:///in-view.jpg" && c.urgency === 1));
  assert.ok(!cmdsMetered.some((c) => c.uri === "media:///skirt-near.jpg"), "metered skirt (0.5*vh=300px) must skip image at d=325px");

  // Test CANCEL when rapid scroll moves a queued image beyond 2.0 * viewport_h (1200px)!
  ex.lv_set_metered(0);
  ex.lv_render(); // queues skirt-near (CONNECTING)
  // Rapidly scroll down 2000px -> in-view.jpg (y=0..225) is now at y=-2000..-1775, distance d=1775 > 2*600=1200 -> CANCEL!
  ex.lv_wheel(200, 200, 0, 2000);
  for (let i = 0; i < 15; i++) ex.lv_tick(16);
  ex.lv_render();
  const cmdsCancel = readSchedCmds();
  assert.ok(cmdsCancel.some((c) => c.kind === 3 && c.uri === "media:///in-view.jpg"), `expected SCHED_CANCEL for scrolled-away image, got ${JSON.stringify(cmdsCancel)}`);

  // Test hover dwell >= 80ms -> urgency 6 PREFETCH vs NO_PREFETCH (0x80)!
  const hoverShell = `<Shell dir="col" w="grow" h="grow">
  <Row h="fixed(40)" gap="2">
    <Button id="b-pref" w="fixed(150)" label="Prefetchable" get="/page/a" />
    <Button id="b-nopref" w="fixed(150)" label="NoPrefetch" get="/page/b" no_prefetch="true" />
  </Row>
</Shell>`;
  withStr(hoverShell, (p, n) => ex.lv_load_shell(p, n));
  ex.lv_render();
  ex.lv_pointer_move(50, 20); // hover b-pref
  assert.equal(ex.lv_tick(40) & 4, 0, "40ms dwell must not prefetch yet");
  const t80 = ex.lv_tick(50); // total 90ms >= 80ms!
  assert.ok((t80 & 4) !== 0, "90ms hover dwell must emit SCHED_PREFETCH");
  const prefCmds = readSchedCmds();
  assert.ok(prefCmds.some((c) => c.kind === 4 && c.urgency === 6 && c.uri === "/page/a"), `expected urgency=6 prefetch /page/a: ${JSON.stringify(prefCmds)}`);

  // Hover button WITH NO_PREFETCH (0x80) -> must NOT prefetch even after 200ms!
  ex.lv_pointer_move(200, 20);
  const tNoPref = ex.lv_tick(200);
  assert.equal(tNoPref & 4, 0, "NO_PREFETCH (0x80) button must never emit speculative prefetch");

  ex.lv_set_dpr(1000);
  ex.lv_set_metered(0);
  console.log("PASS [2/8] Frustum Scheduler (d==0 urgency=1 req_w=ceil(w*dpr), skirt=5, metered=0.5*vh, cancel>2*vh, defer=click, hover>=80ms prefetch vs NO_PREFETCH) & Hot/Cold Invariant");
}

// =========================================================================
// TEST 3: Parnas <Module> Scope Salting (Red Line #4)
// =========================================================================
{
  const parentSrc = `<Shell dir="col" w="grow" h="grow">
  <Col id="results" h="fixed(60)"><Text>Parent Initial</Text></Col>
  <Mount module="folders" stream="ui:///mod/folders" />
  <Mount module="threads" stream="ui:///mod/threads" />
</Shell>`;
  const childWithSameId = `<Col id="results" h="fixed(60)"><Text>Child Private Results</Text></Col>`;

  withStr(parentSrc, (p, n) => ex.lv_load_shell(p, n));
  withStr("ui:///mod/folders", (kp, kn) => withStr(childWithSameId, (dp, dn) => ex.lv_mount_stream(kp, kn, 1, dp, dn)));

  const sFolders = withStr("folders", (p, n) => ex.lv_scope_id_for_module(0, p, n));
  const sThreads = withStr("threads", (p, n) => ex.lv_scope_id_for_module(0, p, n));
  assert.ok(sFolders > 0 && sThreads > 0 && sFolders !== sThreads, "modules must receive distinct non-zero ModuleScopeIds");

  // Swap #results in parent scope 0 -> must ONLY update parent, NEVER pierce folders!
  const swapFrag = `<Col><Text>Parent Swapped OK</Text></Col>`;
  const ok = withStr("results", (tp, tn) => withStr(swapFrag, (fp, fn) => ex.lv_swap_target(0, tp, tn, fp, fn)));
  assert.equal(ok, 1);
  ex.lv_render();
  const texts = readTexts().map((t) => t.text).join(" | ");
  assert.ok(texts.includes("Parent Swapped OK"), "parent #results should swap");
  assert.ok(texts.includes("Child Private Results"), "child module #results MUST remain untouched (Parnas isolation)");
  console.log(`PASS [3/8] Parnas <Module> Scope Salting (folders=${sFolders}, threads=${sThreads}, #results isolated)`);
}

// =========================================================================
// TEST 4: <Def> Template Expansion with {prop} & <Slot /> Projection
// =========================================================================
{
  const defSrc = `<Shell dir="col" w="grow" h="grow">
  <Def name="TagCard">
    <Row id="{id}" h="fixed(36)" gap="2">
      <Text weight="bold">{title}</Text>
      <Slot />
      <Text color="text-muted">{meta}</Text>
    </Row>
  </Def>
  <TagCard id="c1" title="Alpha" meta="10:00"><Badge label="PROJECTION" /></TagCard>
</Shell>`;
  withStr(defSrc, (p, n) => ex.lv_load_shell(p, n));
  ex.lv_render();
  const joined = readTexts().map((t) => t.text).join(" | ");
  assert.ok(joined.includes("Alpha") && joined.includes("PROJECTION") && joined.includes("10:00"), `<Def> + <Slot /> failed: ${joined}`);
  console.log("PASS [4/8] <Def> template prop substitution & <Slot /> projection verified");
}

// =========================================================================
// TEST 5: Logical RTL Mirroring (Mail 3-Pane Workspace + Popover bottom-start)
// =========================================================================
const mailShell = fs.readFileSync(path.join(demosDir, "mail.lexsh"), "utf8");
const mailFolders = fs.readFileSync(path.join(demosDir, "mail-folders.lexsh"), "utf8");
const mailThreads = fs.readFileSync(path.join(demosDir, "mail-threads-inbox.lexsh"), "utf8");
const mailMsg = fs.readFileSync(path.join(demosDir, "mail-msg-402.lexd"), "utf8");

function loadMail() {
  ex.lv_init(1280, 800);
  ex.lv_set_rtl(0);
  withStr(mailShell, (p, n) => ex.lv_load_shell(p, n));
  withStr("ui:///mail/folders", (kp, kn) => withStr(mailFolders, (dp, dn) => ex.lv_mount_stream(kp, kn, 1, dp, dn)));
  withStr("ui:///mail/inbox/threads", (kp, kn) => withStr(mailThreads, (dp, dn) => ex.lv_mount_stream(kp, kn, 1, dp, dn)));
  withStr("doc:///mail/messages/msg-402", (kp, kn) => withStr(mailMsg, (dp, dn) => ex.lv_mount_stream(kp, kn, 2, dp, dn)));
}

{
  loadMail();
  ex.lv_render();
  const ltrTexts = readTexts();
  const ltrFolders = ltrTexts.find((t) => t.text === "MAILBOXES");
  const ltrThreads = ltrTexts.find((t) => t.text === "Elena Rostova");
  const ltrReader = ltrTexts.find((t) => t.text.includes("LexView Surface Compositor v4") && t.x > 550);
  assert.ok(ltrFolders && ltrThreads && ltrReader);
  assert.ok(ltrFolders.x < ltrThreads.x && ltrThreads.x < ltrReader.x, `LTR pane order invalid: ${ltrFolders.x}, ${ltrThreads.x}, ${ltrReader.x}`);

  ex.lv_set_rtl(1);
  ex.lv_render();
  const rtlTexts = readTexts();
  const rtlFolders = rtlTexts.find((t) => t.text === "MAILBOXES");
  const rtlThreads = rtlTexts.find((t) => t.text === "Elena Rostova");
  const rtlReader = rtlTexts.find((t) => t.text.includes("LexView Surface Compositor v4") && t.x < 600);
  assert.ok(rtlFolders && rtlThreads && rtlReader);
  assert.ok(rtlFolders.x > rtlThreads.x && rtlThreads.x > rtlReader.x, `RTL pane order must mirror: folders=${rtlFolders.x}, threads=${rtlThreads.x}, reader=${rtlReader.x}`);
  ex.lv_set_rtl(0);
  console.log(`PASS [5/8] Logical RTL mirroring (LTR foldersX=${ltrFolders.x.toFixed(0)} < threadsX=${ltrThreads.x.toFixed(0)} -> RTL foldersX=${rtlFolders.x.toFixed(0)} > threadsX=${rtlThreads.x.toFixed(0)})`);
}

// =========================================================================
// TEST 6: Hit-Testing, Folder/Thread Click, Search Popover Filter/Pick, Per-Pane Scroll
// =========================================================================
{
  loadMail();
  ex.lv_render();

  // Click Starred folder (find text "Starred" position)
  const starredTxt = readTexts().find((t) => t.text === "Starred");
  assert.ok(starredTxt, "missing Starred folder");
  ex.lv_pointer_down(Math.round(starredTxt.x + 10), Math.round(starredTxt.y + 5));
  assert.equal(getParam("folder"), "starred", "clicking Starred folder must update folder param");
  const folderEvts = readEvents();
  assert.ok(folderEvts.some((e) => e.kind === 2 && e.a === "ui:///mail/starred/threads"), "clicking folder must emit stream fetch event");

  // Reset to inbox & click Marcus Chen thread (msg-401)
  withStr("folder", (kp, kn) => withStr("inbox", (vp, vn) => ex.lv_set_param(kp, kn, vp, vn)));
  ex.lv_render();
  const marcusTxt = readTexts().find((t) => t.text === "Marcus Chen");
  assert.ok(marcusTxt, "missing Marcus Chen thread (from <Def name=ThreadRow>!)");
  ex.lv_pointer_down(Math.round(marcusTxt.x + 10), Math.round(marcusTxt.y + 5));
  assert.equal(getParam("thread"), "msg-401", "clicking thread must update thread param to msg-401");

  // Click search input -> opens popover & emits EVT_FOCUS_INPUT
  ex.lv_render();
  const searchTxt = readTexts().find((t) => t.text === "Search messages...");
  assert.ok(searchTxt, "missing Search input");
  ex.lv_pointer_down(Math.round(searchTxt.x + 20), Math.round(searchTxt.y + 6));
  assert.equal(getParam("search_open"), "true", "focusing search input must open search popover");
  assert.ok(readEvents().some((e) => e.kind === 3 && e.a === "q" && e.w > 200), "must emit EVT_FOCUS_INPUT with rect");

  // Type "QUIC" -> debounce 120ms -> emits GET /mail/search?q=QUIC -> swap #results -> click result!
  withStr("QUIC", (p, n) => ex.lv_input_text(p, n));
  assert.equal(ex.lv_tick(60) & 2, 0, "60ms must not fire 120ms debounce yet");
  assert.ok((ex.lv_tick(70) & 2) !== 0, "130ms must fire 120ms debounced search fetch");
  const searchEvts = readEvents();
  assert.ok(searchEvts.some((e) => e.kind === 2 && e.a === "/mail/search?q=QUIC" && e.b === "#results"));

  const filteredFrag = `<Col gap="1"><Item id="msg-398" pad="2 3"><Text weight="semibold" size="sm">QUIC Match Hit</Text></Item></Col>`;
  withStr("results", (tp, tn) => withStr(filteredFrag, (fp, fn) => ex.lv_swap_target(0, tp, tn, fp, fn)));
  ex.lv_render();
  const hitTxt = readTexts().find((t) => t.text === "QUIC Match Hit");
  assert.ok(hitTxt, "swapped search result must render inside popover");
  ex.lv_pointer_down(Math.round(hitTxt.x + 10), Math.round(hitTxt.y + 5));
  assert.equal(getParam("thread"), "msg-398", "picking search result must select msg-398");
  assert.equal(getParam("search_open"), "false", "picking search result must close popover");

  // Per-pane independent scrolling: wheel over middle threads pane (x=360, y=300)
  ex.lv_init(1280, 420); // short height so threads pane is scrollable!
  ex.lv_render();
  const scrolled = ex.lv_wheel(360, 260, 0, 120);
  assert.equal(scrolled, 1, "wheel over threads pane must scroll");
  for (let i = 0; i < 10; i++) ex.lv_tick(16);
  const readerScroll = withStr("doc:reader", (p, n) => ex.lv_get_pane_scroll(p, n));
  assert.equal(readerScroll, 0, "scrolling threads pane must NOT scroll reader pane!");
  console.log("PASS [6/8] Hit-testing (folder/thread clicks, search focus/120ms debounce/swap/pick, per-pane scroll)");
}

// =========================================================================
// TEST 7: Zero Heap Growth Over 250 Frames (Mail Workspace)
// =========================================================================
{
  loadMail();
  for (let i = 0; i < 5; i++) ex.lv_render();
  const h0 = ex.wasm_heap_used();
  const m0 = wasmMemory.buffer.byteLength;
  for (let i = 0; i < 250; i++) ex.lv_render();
  assert.equal(ex.wasm_heap_used(), h0, `heap grew: ${h0} -> ${ex.wasm_heap_used()}`);
  assert.equal(wasmMemory.buffer.byteLength, m0, "linear memory grew over 250 frames");
  console.log(`PASS [7/8] Zero heap growth over 250 Mail render frames (heap=${h0} B)`);
}

// =========================================================================
// TEST 8: Standalone Zero-Network .lexw Compute Widget (cap-partition.lexw.wasm)
// =========================================================================
{
  const mod = new WebAssembly.Module(widgetBytes);
  const imps = WebAssembly.Module.imports(mod);
  assert.equal(imps.length, 2, `expected exactly 2 sandbox imports, got ${JSON.stringify(imps)}`);
  const impNames = imps.map((i) => `${i.module}.${i.name}`).sort();
  assert.deepEqual(impNames, ["env.host_measure_text", "env.wasm_trap"], "Red Line #5 violation: unexpected .lexw imports!");

  let wMem = null;
  const wInst = await WebAssembly.instantiate(mod, {
    env: {
      wasm_trap(p, n) { throw new Error(`widget trap: ${wMem ? decoder.decode(new Uint8Array(wMem.buffer, p >>> 0, n >>> 0)) : p}`); },
      host_measure_text(p, n, sz) { return Math.max(1, Math.round(n * sz * 0.56 * 16)); },
    },
  });
  const wx = wInst.exports;
  wMem = wx.memory;

  function readWTexts() {
    const n = wx.lexw_texts_count(), s = wx.lexw_text_stride(), ptr = wx.lexw_texts_ptr() >>> 0;
    const u32 = new Uint32Array(wMem.buffer, ptr, n * s);
    const out = [];
    for (let i = 0; i < n; i++) {
      const b = i * s;
      out.push(decoder.decode(new Uint8Array(wMem.buffer, u32[b + 5] >>> 0, u32[b + 6] >>> 0)));
    }
    return out.join(" | ");
  }

  wx.lexw_init(660, 206);
  wx.lexw_render();
  assert.equal(wx.lexw_state(0), 0); // healthy
  assert.equal(wx.lexw_state(2), 42); // valA
  assert.equal(wx.lexw_state(3), 42); // valB

  // Button centers along bottom row (y = 206 - 28 - 12 + 14 = 180)
  const btnY = 180;
  const b0X = 110; // [Break Link / Heal Link]
  const b1X = 330; // [Mode: CP / AP]
  const b2X = 550; // [Write Node A (+1)]

  // 1. Write Node A while healthy -> replicates to Node B immediately
  assert.equal(wx.lexw_pointer_down(b2X, btnY), 1);
  assert.equal(wx.lexw_state(2), 43);
  assert.equal(wx.lexw_state(3), 43);

  // 2. Break Link (default CP mode) -> Write Node A -> Node B rejects with 503 Partitioned (Consistent)!
  assert.equal(wx.lexw_pointer_down(b0X, btnY), 1);
  assert.equal(wx.lexw_state(0), 1); // partitioned
  assert.equal(wx.lexw_pointer_down(b2X, btnY), 1);
  wx.lexw_render();
  assert.equal(wx.lexw_state(2), 44);
  assert.equal(wx.lexw_state(3), 43);
  assert.ok(readWTexts().includes("503 Partitioned (Consistent)"), `expected CP 503 text, got: ${readWTexts()}`);

  // 3. Switch to AP mode -> Write Node A -> Node A=45, Node B keeps serving stale x=43!
  assert.equal(wx.lexw_pointer_down(b1X, btnY), 1);
  assert.equal(wx.lexw_state(1), 1); // AP
  assert.equal(wx.lexw_pointer_down(b2X, btnY), 1);
  wx.lexw_render();
  assert.equal(wx.lexw_state(2), 45);
  assert.equal(wx.lexw_state(3), 43);
  assert.ok(readWTexts().includes("Stale (diverged!)"), `expected AP stale text, got: ${readWTexts()}`);

  // 4. Heal Link -> reconciles epochs (Node B catches up to x=45, epoch 10!)
  assert.equal(wx.lexw_pointer_down(b0X, btnY), 1);
  wx.lexw_render();
  assert.equal(wx.lexw_state(0), 0);
  assert.equal(wx.lexw_state(2), 45);
  assert.equal(wx.lexw_state(3), 45);
  assert.equal(wx.lexw_state(4), wx.lexw_state(5));
  assert.ok(readWTexts().includes("Reconciled"), `expected Reconciled text, got: ${readWTexts()}`);

  // Zero heap growth over 250 widget renders
  for (let i = 0; i < 5; i++) wx.lexw_render();
  const wh0 = wx.wasm_heap_used();
  for (let i = 0; i < 250; i++) wx.lexw_render();
  assert.equal(wx.wasm_heap_used(), wh0, "widget heap grew over 250 renders");
  console.log(`PASS [8/8] Zero-network .lexw CAP Partition Simulator (2 imports only, CP 503 -> AP stale -> Heal reconcile, 0 B heap growth)`);
}

console.log("\nALL STAGE 2 NODE TESTS PASSED!");
