import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { Readable, Transform, Writable } from 'node:stream';
import { pipeline } from 'node:stream/promises';

const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'lexbench-p3-'));

// 1. fs 1MB write + read
const big = path.join(dir, 'one_mb.bin');
const payload = Buffer.alloc(1024 * 1024, 0x41);
let t0 = performance.now();
fs.writeFileSync(big, payload);
const rd = fs.readFileSync(big);
let t1 = performance.now();
console.log(`fs_1mb_wr_rd_ms=${(t1 - t0).toFixed(2)} bytes=${rd.length}`);

// 2. 500 small reads
const small = path.join(dir, 'small.txt');
fs.writeFileSync(small, 'hello bench');
t0 = performance.now();
let acc = 0;
for (let i = 0; i < 500; i++) acc += fs.readFileSync(small).length;
t1 = performance.now();
console.log(`fs_500_reads_ms=${(t1 - t0).toFixed(2)} acc=${acc}`);

// 3. path ops (50k join + resolve + parse)
t0 = performance.now();
let plen = 0;
for (let i = 0; i < 50000; i++) {
  const j = path.join('/usr', 'local', 'share', 'app', 'file.mjs');
  const r = path.resolve('src', 'index.js');
  const p = path.parse(j);
  plen += p.name.length + r.length;
}
t1 = performance.now();
console.log(`path_50k_ms=${(t1 - t0).toFixed(2)} plen=${plen}`);

// 4. stream Transform pipeline (4 MB in 64 KB chunks)
const chunk = Buffer.alloc(65536, 0x42);
const totalChunks = 64; // 4 MB
let seenBytes = 0;
t0 = performance.now();
let sent = 0;
const src = new Readable({
  read() {
    if (sent++ < totalChunks) this.push(chunk);
    else this.push(null);
  }
});
const tx = new Transform({ transform(c, e, cb) { cb(null, c); } });
const dst = new Writable({ write(c, e, cb) { seenBytes += c.byteLength; cb(); } });
await pipeline(src, tx, dst);
t1 = performance.now();
console.log(`stream_4mb_ms=${(t1 - t0).toFixed(2)} bytes=${seenBytes}`);

fs.rmSync(dir, { recursive: true, force: true });
