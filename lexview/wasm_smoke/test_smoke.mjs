import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const wasmPath = process.argv[2] || path.join(__dirname, "smoke.wasm");
const wasmBytes = fs.readFileSync(wasmPath);
const gzipBytes = zlib.gzipSync(wasmBytes, { level: 9 });

console.log(`Loaded ${wasmPath}`);
console.log(`  Raw size:    ${wasmBytes.length} bytes (${(wasmBytes.length / 1024).toFixed(2)} KiB)`);
console.log(`  Gzipped:     ${gzipBytes.length} bytes (${(gzipBytes.length / 1024).toFixed(2)} KiB)`);

const logs = [];
const decoder = new TextDecoder("utf-8");
const encoder = new TextEncoder();

let wasmMemory = null;

function readStr(ptr, len) {
  return decoder.decode(new Uint8Array(wasmMemory.buffer, ptr >>> 0, len >>> 0));
}

const imports = {
  env: {
    host_log(ptr, len) {
      logs.push(readStr(ptr, len));
    },
    wasm_trap(ptr, len) {
      const msg = wasmMemory ? readStr(ptr, len) : `<trap ptr=${ptr} len=${len}>`;
      throw new Error(`WASM trap: ${msg}`);
    },
  },
};

const { instance } = await WebAssembly.instantiate(wasmBytes, imports);
const ex = instance.exports;
wasmMemory = ex.memory;

assert.ok(wasmMemory instanceof WebAssembly.Memory, "WASM module must export memory");
for (const name of [
  "wasm_alloc",
  "wasm_free",
  "wasm_heap_used",
  "test_records_and_slices",
  "greet_from_js",
  "reply_ptr",
  "reply_len",
  "math_compute",
  "build_sdf_quads",
  "quads_ptr",
  "quads_count",
  "quads_stride",
  "stress_alloc",
  "reset_state",
]) {
  assert.equal(typeof ex[name], "function", `missing export: ${name}`);
}

// 1. Records, slices, mutation, FastMap
const recSum = ex.test_records_and_slices(5);
// nodes[1..5]: widths 102, 104, 106, 108 => sum = 420
assert.equal(recSum, 420, `expected 420, got ${recSum}`);
console.log("PASS [1/7] records, dynamic slices, mutation & FastMap");

// 2. String passing JS -> WASM -> JS + host_log import + 64-bit int concat
const inputText = "LexView WASM";
const encoded = encoder.encode(inputText);
const inPtr = ex.wasm_alloc(encoded.length);
assert.ok(inPtr > 0, "wasm_alloc returned null");
new Uint8Array(wasmMemory.buffer, inPtr >>> 0, encoded.length).set(encoded);

const replyLen = ex.greet_from_js(inPtr, encoded.length);
ex.wasm_free(inPtr);

const expectedMsg = "Hello, LEXVIEW WASM! len=12 big=9000000000123";
assert.equal(replyLen, expectedMsg.length);
assert.equal(ex.reply_len(), expectedMsg.length);
const replyText = readStr(ex.reply_ptr(), ex.reply_len());
assert.equal(replyText, expectedMsg);
assert.equal(logs.length, 1, "host_log should have been called once");
assert.equal(logs[0], expectedMsg, "host_log message mismatch");
console.log(`PASS [2/7] JS<->WASM strings, host_log import & 64-bit int concat ("${replyText}")`);

// 3. Floating-point math
const mx = 9.0;
const my = 3.7;
const mGot = ex.math_compute(mx, my);
const mExp =
  Math.sqrt(mx) +
  Math.floor(my) +
  Math.ceil(mx + 0.25) +
  Math.abs(-my) +
  Math.sin(mx * 0.5) +
  Math.cos(my * 0.25);
assert.ok(Math.abs(mGot - mExp) < 1e-12, `math mismatch: got ${mGot}, expected ${mExp}`);
console.log(`PASS [3/7] float math (got=${mGot.toFixed(12)}, expected=${mExp.toFixed(12)})`);

// 4. Float32 SDF quad buffer
const nQuads = ex.build_sdf_quads(4);
assert.equal(nQuads, 4);
assert.equal(ex.quads_count(), 4);
const stride = ex.quads_stride();
assert.equal(stride, 8);
const qPtr = ex.quads_ptr() >>> 0;
assert.ok(qPtr > 0 && qPtr % 4 === 0, `quads_ptr must be 4-byte aligned, got ${qPtr}`);
const f32 = new Float32Array(wasmMemory.buffer, qPtr, nQuads * stride);
for (let i = 0; i < nQuads; i++) {
  const base = i * stride;
  assert.equal(f32[base + 0], i * 24 + 8, `quad ${i} x`);
  assert.equal(f32[base + 1], i * 12 + 4, `quad ${i} y`);
  assert.equal(f32[base + 2], 200 + i * 10, `quad ${i} w`);
  assert.equal(f32[base + 3], 48, `quad ${i} h`);
  assert.equal(f32[base + 4], 6.5, `quad ${i} radius`);
  assert.equal(f32[base + 5], 0.25, `quad ${i} r`);
  assert.equal(f32[base + 6], 0.5, `quad ${i} g`);
  assert.equal(f32[base + 7], 0.75, `quad ${i} b`);
}
console.log(`PASS [4/7] float32 SDF quad buffer (${nQuads} quads @ ptr=0x${qPtr.toString(16)})`);

// 5. Allocator reuse under heavy loop (2000 iterations * 256 i32 = ~2 MiB total churn)
ex.reset_state();
const usedBefore = ex.wasm_heap_used();
const pagesBefore = wasmMemory.buffer.byteLength / 65536;

const acc1 = ex.stress_alloc(2000, 256);
const usedMid = ex.wasm_heap_used();
const pagesMid = wasmMemory.buffer.byteLength / 65536;

const acc2 = ex.stress_alloc(2000, 256);
const usedAfter = ex.wasm_heap_used();
const pagesAfter = wasmMemory.buffer.byteLength / 65536;

assert.equal(acc1, acc2, "deterministic stress_alloc checksum");
assert.equal(usedMid, usedBefore, `heap leaked after stress_alloc #1: before=${usedBefore}, mid=${usedMid}`);
assert.equal(usedAfter, usedBefore, `heap leaked after stress_alloc #2: before=${usedBefore}, after=${usedAfter}`);
assert.equal(pagesAfter, pagesMid, `linear memory grew on repeated stress_alloc: mid=${pagesMid}, after=${pagesAfter} pages`);
console.log(
  `PASS [5/7] free-list allocator reuse (used=${usedBefore}->${usedMid}->${usedAfter} B, pages=${pagesBefore}->${pagesMid}->${pagesAfter})`
);

// 6. JS-driven wasm_alloc / wasm_free coalescing & zero leak
const jsBase = ex.wasm_heap_used();
for (let i = 0; i < 500; i++) {
  const a = ex.wasm_alloc(128);
  const b = ex.wasm_alloc(512);
  const c = ex.wasm_alloc(2048);
  assert.ok(a % 16 === 0 && b % 16 === 0 && c % 16 === 0, "16-byte alignment");
  ex.wasm_free(b);
  ex.wasm_free(a);
  ex.wasm_free(c);
}
assert.equal(ex.wasm_heap_used(), jsBase, "wasm_alloc/wasm_free must return to exact baseline");
console.log(`PASS [6/7] JS wasm_alloc/wasm_free coalescing & alignment (used=${ex.wasm_heap_used()} B)`);

// 7. Panic/trap reporting via env.wasm_trap(ptr, len)
let trapMsg = "";
try {
  ex.test_trap();
  assert.fail("test_trap should have thrown");
} catch (err) {
  trapMsg = String(err.message || err);
}
assert.ok(
  trapMsg.includes("intentional smoke trap"),
  `expected trap message to include 'intentional smoke trap', got: ${trapMsg}`
);
console.log(`PASS [7/7] panic -> env.wasm_trap ("${trapMsg}")`);

console.log("\nALL STAGE 0 WASM SMOKE TESTS PASSED!");
