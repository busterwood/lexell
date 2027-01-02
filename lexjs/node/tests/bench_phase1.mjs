'use strict';
import { EventEmitter } from 'node:events';

function bench(name, iters, fn) {
  // warmup
  const warm = Math.min(iters, 1000);
  for (let i = 0; i < warm; i++) fn(i);
  const t0 = performance.now();
  for (let i = 0; i < iters; i++) fn(i);
  const dt = performance.now() - t0;
  console.log(name + ': ' + dt.toFixed(2) + ' ms (' + iters + ' iters)');
}

// 1. Buffer throughput: alloc + fill + hex roundtrip + base64 + concat
bench('buffer_ops', 20000, (i) => {
  const b = Buffer.alloc(64, i & 0xff);
  const h = b.toString('hex');
  const b2 = Buffer.from(h, 'hex');
  const b64 = b2.toString('base64');
  const c = Buffer.concat([b, b2]);
  if (c.length !== 128 || b64.length === 0) throw new Error('bad');
});

// 2. EventEmitter dispatch (1M emits, single-listener fast path)
const ee = new EventEmitter();
let sum = 0;
ee.on('data', (x) => { sum += x; });
bench('ee_emit_1m', 1000000, (i) => {
  ee.emit('data', i);
});
if (sum === 0) throw new Error('bad');

// 3. TextEncoder / TextDecoder throughput
const te = new TextEncoder();
const td = new TextDecoder();
const sample = 'Hello, world! 你好世界 🌍 lexnode benchmark payload 1234567890';
bench('text_codec', 50000, () => {
  const u8 = te.encode(sample);
  const s = td.decode(u8);
  if (s.length !== sample.length) throw new Error('bad');
});

// 4. URL parsing throughput
bench('url_parse', 50000, (i) => {
  const u = new URL('https://example.com:8443/api/v1/items/' + i + '?foo=bar&baz=' + i + '#top');
  if (u.hostname !== 'example.com') throw new Error('bad');
});
