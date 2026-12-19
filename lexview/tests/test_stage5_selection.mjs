import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const webDir = path.resolve(__dirname, '../web');

// Minimal DOM shim so SelectionController can run in pure Node against real lexview.wasm
const mkEl = (tag) => ({
  tagName: tag.toUpperCase(),
  id: '',
  style: {},
  textContent: '',
  innerHTML: '',
  children: [],
  setAttribute() {},
  append(...kids) { this.children.push(...kids); },
  appendChild(k) { this.children.push(k); return k; },
  addEventListener() {},
  contains() { return false; },
  remove() {},
});

globalThis.document = {
  body: mkEl('body'),
  activeElement: null,
  createElement: mkEl,
  createRange: () => ({ selectNodeContents() {} }),
};
globalThis.window = {
  innerWidth: 1280,
  innerHeight: 800,
  addEventListener() {},
  getSelection: () => ({ anchorNode: null, removeAllRanges() {}, addRange() {} }),
};
globalThis.requestAnimationFrame = (cb) => 0;
globalThis.cancelAnimationFrame = () => {};

const { SelectionController } = await import(path.join(webDir, 'lexw-runner.js'));

// Instantiate real lexview.wasm
const wasmBytes = fs.readFileSync(path.join(webDir, 'lexview.wasm'));
let memory = null;
const decoder = new TextDecoder('utf-8');
const encoder = new TextEncoder();

function charW(c, sz, st) {
  if (st & 4) return sz * 0.6;
  if (c === 32) return sz * 0.28;
  if (c === 105 || c === 108 || c === 46 || c === 44) return sz * 0.28;
  if (c === 109 || c === 119 || c === 77 || c === 87) return sz * 0.78;
  return sz * 0.54;
}

const { instance } = await WebAssembly.instantiate(wasmBytes, {
  env: {
    host_measure_text: (ptr, len, sz, st) => {
      if (!memory || len <= 0) return 0;
      const u8 = new Uint8Array(memory.buffer, ptr >>> 0, len >>> 0);
      let w = 0;
      for (let i = 0; i < len; i++) w += charW(u8[i], sz, st);
      return Math.max(1, Math.round(w * 16));
    },
    wasm_trap: (ptr, len) => {
      const msg = memory ? decoder.decode(new Uint8Array(memory.buffer, ptr >>> 0, len >>> 0)) : String(ptr);
      throw new Error(`WASM trap: ${msg}`);
    },
  },
});

const ex = instance.exports;
memory = ex.memory;
ex.lv_init(1280, 800);
ex.lv_set_dpr(1000);

function withStr(s, fn) {
  const b = encoder.encode(s);
  const p = ex.wasm_alloc(Math.max(1, b.length));
  if (b.length) new Uint8Array(memory.buffer, p >>> 0, b.length).set(b);
  try { return fn(p, b.length); } finally { ex.wasm_free(p); }
}

const mockHost = {
  ex,
  memory,
  viewW: 1280,
  viewH: 800,
  themeName: 'slate',
  _frameGen: 0,
  canvas: { style: { cursor: 'default' } },
  linkBridge: null,
  readStr(p, n) { return decoder.decode(new Uint8Array(memory.buffer, p >>> 0, n >>> 0)); },
  _getFontTable(sz, st) {
    const ascii = new Float32Array(128);
    for (let c = 32; c < 127; c++) ascii[c] = charW(c, sz, st);
    return { ascii, uni: new Map(), fallback: sz * 0.54 };
  },
  _measureStrWidth(str, sz, st) {
    let w = 0;
    for (let i = 0; i < str.length; i++) {
      const c = str.charCodeAt(i);
      w += c < 128 ? charW(c, sz, st) : sz * 0.56;
    }
    return w;
  },
  _measureWasmBytes(ptr, len, sz, st) {
    const u8 = new Uint8Array(memory.buffer, ptr >>> 0, len >>> 0);
    let w = 0;
    for (let i = 0; i < len; i++) w += u8[i] < 128 ? charW(u8[i], sz, st) : sz * 0.56;
    return w;
  },
  _pt(e) { return [e.clientX, e.clientY]; },
  getActiveTheme() { return { name: 'slate', isLight: false, accent: '#3b82f6' }; },
  scheduleRender() {},
  render() { ex.lv_render(); this._frameGen++; sel.invalidateCache(); },
};

const sel = new SelectionController(mkEl('div'), mockHost);

const sampleDoc = `---
title: Niklaus Wirth
published: Wikipedia · rev 1386985240
tags: [Pioneers]
---

# Niklaus Wirth

::: aside "Niklaus Wirth"
- **Born:** 15 February 1934, Winterthur
- **Known for:** Pascal, Modula-2, Oberon
:::

**Niklaus Emil Wirth** was a Swiss [computer scientist](/wiki/cs). He designed [Pascal](/wiki/pascal) and [Oberon](/wiki/oberon) at ETH Zurich.

\`\`\`oberon
MODULE Hello;
  IMPORT Out;
BEGIN
  Out.String("Hello, Oberon!"); Out.Ln
END Hello.
\`\`\`

| Language | Year | System |
| --- | --- | --- |
| Pascal | 1970 | CDC 6000 |
| Oberon | 1987 | Ceres |
`;

const sampleShell = `<Shell dir="col" w="grow" h="grow">
  <Row h="fixed(52)" pad="0 4" gap="3" align="center">
    <Button label="Portal" navigate="/portal" />
    <Button label="Random" navigate="/random" />
  </Row>
  <Mount id="reader" src="/wiki/niklaus-wirth" expect="doc" w="grow" h="grow" />
</Shell>`;

withStr(sampleShell, (p, n) => ex.lv_load_shell(p, n));
withStr('/wiki/niklaus-wirth', (kp, kn) => withStr(sampleDoc, (dp, dn) => ex.lv_mount_stream(kp, kn, 2, dp, dn)));
mockHost.render();

const idx = sel._buildIndex();
const readerPane = idx.panes.find((p) => p.isLarge);
assert.ok(readerPane, 'Should detect large LexDoc reader pane');
assert.ok(readerPane.railStart < readerPane.runs.length, 'Should move right-rail aside runs to end of pane');

// [1] Hover check over title & paragraph
const titleRun = readerPane.runs[0];
sel._ensureRunMetrics(titleRun);
assert.equal(titleRun.text, 'Niklaus Wirth');
assert.equal(sel.isOverText(titleRun.x + 10, titleRun.y + 8), true, 'isOverText should be true on title');
assert.equal(sel.isOverText(4, 200), false, 'isOverText should be false in empty left margin');
console.log('PASS [1/8] Large-pane detection, right-rail aside reordering & fast isOverText');

// [2] Drag across title -> first paragraph skips right-rail aside!
const paraRun = readerPane.runs.find((r) => { sel._ensureRunMetrics(r); return r.text.includes('Niklaus Emil Wirth'); });
const endParaRun = readerPane.runs.find((r) => { sel._ensureRunMetrics(r); return r.text.includes('Zurich.'); });
assert.ok(paraRun && endParaRun, 'Should locate lead paragraph runs');
assert.equal(paraRun.isRail, false);

sel.onPointerDown({ button: 0, clientX: titleRun.x + 2, clientY: titleRun.y + 6, shiftKey: false }, { fromLink: false });
sel.onPointerMove({ clientX: endParaRun.x + endParaRun.w, clientY: endParaRun.y + 6 });
sel.onPointerUp();
const draggedText = sel.getSelectedText();
assert.ok(draggedText.includes('Niklaus Wirth'), 'Dragged text includes H1');
assert.ok(draggedText.includes('Niklaus Emil Wirth was a Swiss computer scientist.'), 'Inline bold + link joined cleanly');
assert.ok(!draggedText.includes('Winterthur'), 'Right-rail infobox NOT accidentally dragged when selecting H1 -> Paragraph 1');
console.log('PASS [2/8] Drag across H1 -> inline bold/link prose excludes right-rail aside');

// [3] Double-click word selection, word-by-word drag extension (forward & backward), & triple-click paragraph selection
sel.clear(false);
const swissRun = readerPane.runs.find((r) => { sel._ensureRunMetrics(r); return r.text.includes('Swiss'); });
const swissX = swissRun.x + sel._measurePrefix(swissRun, swissRun.text.indexOf('Swiss') + 2);
sel.onPointerDown({ button: 0, clientX: swissX, clientY: swissRun.y + 6, shiftKey: false });
sel.onPointerUp();
sel.onPointerDown({ button: 0, clientX: swissX, clientY: swissRun.y + 6, shiftKey: false });
assert.equal(sel.getSelectedText(), 'Swiss', 'Double-click should select whole word "Swiss"');
// Drag forward while still holding button 0 -> snaps by whole words across inline link!
const csRun = readerPane.runs.find((r) => { sel._ensureRunMetrics(r); return r.text.includes('computer scientist'); });
assert.ok(csRun, 'Should locate "computer scientist" run');
sel.onPointerMove({ clientX: csRun.x + sel._measurePrefix(csRun, 4), clientY: csRun.y + 6 });
assert.equal(sel.getSelectedText(), 'Swiss computer', 'Double-click + forward drag extends by whole word to "Swiss computer"');
// Drag backward past original word -> keeps original word included and snaps backward by whole word!
sel.onPointerMove({ clientX: swissRun.x + sel._measurePrefix(swissRun, swissRun.text.indexOf('was') + 1), clientY: swissRun.y + 6 });
assert.equal(sel.getSelectedText(), 'was a Swiss', 'Double-click + backward drag keeps origin word and snaps whole word back');
sel.onPointerUp();

// Re-anchor at swissX for triple-click paragraph test
sel.onPointerDown({ button: 0, clientX: swissX, clientY: swissRun.y + 6, shiftKey: false });
sel.onPointerUp();
const paraText = sel.getSelectedText();
assert.ok(paraText.startsWith('Niklaus Emil Wirth') && paraText.includes('ETH Zurich.'), 'Triple-click should select whole paragraph');

// Touch word-drag (double-tap / long-press + slide)
sel.clear(false);
assert.equal(sel.beginTouchWordDrag(swissX, swissRun.y + 6), true);
assert.equal(sel.getSelectedText(), 'Swiss');
sel.updateTouchDrag(csRun.x + sel._measurePrefix(csRun, 12), csRun.y + 6);
assert.equal(sel.getSelectedText(), 'Swiss computer scientist', 'Touch double-tap/long-press drag extends cleanly word-by-word');
sel.endTouchDrag();
assert.equal(sel.touchUI, true, 'Touch selection enables draggable handle UI');
console.log('PASS [3/9] Double-click/touch word-drag (forward & backward) & triple-click paragraph');

// [4] Monospace code block preserves newlines
const codeStart = readerPane.runs.find((r) => { sel._ensureRunMetrics(r); return r.text.includes('MODULE Hello'); });
const codeEnd = readerPane.runs.find((r) => { sel._ensureRunMetrics(r); return r.text.includes('END Hello.'); });
assert.ok(codeStart && codeEnd);
sel.paneKey = readerPane.key;
sel.anchor = { id: codeStart.id, off: 0 };
sel.focus = { id: codeEnd.id, off: codeEnd.text.length };
const codeText = sel.getSelectedText();
assert.equal(codeText.split('\n').length, 5, 'Code block should preserve all 5 lines with \\n');
assert.ok(codeText.includes('MODULE Hello;\n  IMPORT Out;'), 'Exact indentation and newline preserved');
console.log('PASS [4/8] Monospace code block preserves exact newlines & indentation');

// [5] Table copies columns with tabs and rows with newlines
const tblStart = readerPane.runs.find((r) => { sel._ensureRunMetrics(r); return r.text === 'Language'; });
const tblEnd = readerPane.runs.find((r) => { sel._ensureRunMetrics(r); return r.text === 'Ceres'; });
assert.ok(tblStart && tblEnd);
sel.anchor = { id: tblStart.id, off: 0 };
sel.focus = { id: tblEnd.id, off: tblEnd.text.length };
const tblText = sel.getSelectedText();
assert.ok(tblText.includes('Language\tYear\tSystem'), `Expected tab-separated table header, got: ${JSON.stringify(tblText)}`);
assert.ok(tblText.includes('Oberon\t1987\tCeres'), `Expected tab-separated table row, got: ${JSON.stringify(tblText)}`);
console.log('PASS [5/8] Table selection formats tab-separated columns & newline-separated rows');

// [6] Ctrl+A (selectAll) selects full article pane without top-bar buttons, and persists across scroll!
sel.clear(false);
sel.selectAll();
const allText = sel.getSelectedText();
assert.ok(allText.includes('Niklaus Wirth') && allText.includes('END Hello.') && allText.includes('Winterthur'), 'selectAll includes prose + code + aside');
assert.ok(!allText.includes('Portal') && !allText.includes('Random'), 'selectAll excludes top-bar chrome buttons');

// Scroll down and verify selected text stays 100% identical!
ex.lv_wheel(600, 400, 0, 260);
mockHost.render();
assert.equal(sel.getSelectedText(), allText, 'Selection text stays exact across scroll frames');
console.log('PASS [6/8] Ctrl+A scoped to article pane & persists cleanly across scroll');

// Reset scroll to top for rail & link drag checks
ex.lv_wheel(600, 400, 0, -260);
mockHost.render();

// [7] Selecting inside right-rail aside stays cleanly inside the aside
sel.clear(false);
const idxTop = sel._buildIndex();
const paneTop = idxTop.panes.find((p) => p.isLarge);
const bornRun = paneTop.runs.find((r) => { sel._ensureRunMetrics(r); return r.isRail && r.text.includes('Winterthur'); });
const oberonRail = paneTop.runs.find((r) => { sel._ensureRunMetrics(r); return r.isRail && r.text.includes('Oberon'); });
assert.ok(bornRun && oberonRail, 'Should find right-rail aside runs');
sel.onPointerDown({ button: 0, clientX: bornRun.x + 2, clientY: bornRun.y + 6, shiftKey: false }, { fromLink: false });
sel.onPointerMove({ clientX: oberonRail.x + oberonRail.w, clientY: oberonRail.y + 6 });
sel.onPointerUp();
const railText = sel.getSelectedText();
assert.ok(railText.includes('Winterthur') && railText.includes('Oberon'), 'Right-rail drag selects aside rows');
assert.ok(!railText.includes('Swiss'), 'Right-rail drag never spills into main prose');
console.log('PASS [7/8] Right-rail aside selection stays cleanly scoped to aside');

// [8] Dragging starting on a native link selects text & suppresses accidental navigation; short click does NOT suppress
sel.clear(false);
const linkRun = paneTop.runs.find((r) => { sel._ensureRunMetrics(r); return !r.isRail && r.text === 'Pascal'; });
assert.ok(linkRun, 'Should locate inline link run "Pascal"');
// Short click (<4px) -> does NOT suppress link click
sel.onPointerDown({ button: 0, clientX: linkRun.x + 4, clientY: linkRun.y + 6, shiftKey: false }, { fromLink: true });
sel.onPointerMove({ clientX: linkRun.x + 5, clientY: linkRun.y + 6 });
sel.onPointerUp();
assert.equal(sel.consumeSuppressedLinkClick(), false, 'Short click on link must NOT suppress navigation');
// Drag (>=4px) -> selects link text AND suppresses click navigation
sel.onPointerDown({ button: 0, clientX: linkRun.x + 1, clientY: linkRun.y + 6, shiftKey: false }, { fromLink: true });
sel.onPointerMove({ clientX: linkRun.x + linkRun.w, clientY: linkRun.y + 6 });
assert.equal(sel.dragging, true);
assert.equal(sel.suppressLinkClick, true);
assert.ok(sel.getSelectedText().includes('Pascal'), 'Drag starting on link selects link text');
assert.equal(sel.consumeSuppressedLinkClick(), true, 'Drag on link suppresses click navigation');
sel.onPointerUp();
console.log('PASS [8/9] Link drag selects text & suppresses navigation; normal click navigates cleanly');

// [9] Regression test: scrolling a tall <Scroll> list then switching to a shorter list must NOT cause an infinite lv_tick loop!
const shellWithScroll = `<Shell dir="col" w="grow" h="grow">
  <Viewport w="fixed(360)" h="grow">
    <Mount module="threads" src="/mail/threads" defer="eager" />
  </Viewport>
</Shell>`;
let tallList = '<Col w="grow" h="grow"><Scroll id="thread-list" w="grow" h="grow(1)" pad="2" gap="1">';
for (let i = 0; i < 40; i++) tallList += `<Item id="t${i}" h="fixed(64)"><Text>Thread ${i}</Text></Item>`;
tallList += '</Scroll></Col>';
const shortList = '<Col w="grow" h="grow"><Scroll id="thread-list" w="grow" h="grow(1)" pad="2" gap="1"><Item id="s0" h="fixed(64)"><Text>Holiday 1</Text></Item></Scroll></Col>';

withStr(shellWithScroll, (p, n) => ex.lv_load_shell(p, n));
withStr('/mail/threads', (kp, kn) => withStr(tallList, (dp, dn) => ex.lv_mount_stream(kp, kn, 1, dp, dn)));
mockHost.render();
// Scroll tall list down by 500px
assert.equal(ex.lv_wheel(120, 200, 0, 500), 1);
for (let f = 0; f < 3; f++) { ex.lv_tick(16); mockHost.render(); }
// Switch to short list (maxScroll = 0)
withStr('/mail/threads', (kp, kn) => withStr(shortList, (dp, dn) => ex.lv_mount_stream(kp, kn, 1, dp, dn)));
mockHost.render();
// lv_tick must settle immediately to 0 (no infinite layout/render loop!)
let stuckFrames = 0;
for (let f = 0; f < 10; f++) {
  const m = ex.lv_tick(16);
  if (m & 1) { mockHost.render(); stuckFrames++; }
  if (m === 0) break;
}
assert.ok(stuckFrames <= 2, `Expected lv_tick to settle immediately after switching to short list, got stuckFrames=${stuckFrames}`);
assert.equal(ex.lv_tick(16), 0, 'lv_tick must return 0 once settled on shorter scroll pane');
console.log('PASS [9/9] Tall-to-short scroll pane transition settles cleanly (0 infinite lv_tick loop)');
console.log('\nALL STAGE 5 TEXT SELECTION TESTS PASSED!');
