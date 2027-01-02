import zlib from 'node:zlib';
import assert from 'node:assert/strict';
import { Readable, Writable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import crypto from 'node:crypto';

const text = 'The quick brown fox jumps over the lazy dog. '.repeat(6000); // ~270 KB
const input = Buffer.from(text, 'utf8');
const inputSha = crypto.createHash('sha256').update(input).digest('hex');

// 1. One-shot sync round-trips (gzip, deflate, deflateRaw, unzip auto)
const gz = zlib.gzipSync(input);
assert.ok(gz.length < input.length);
assert.equal(gz[0], 0x1f);
assert.equal(gz[1], 0x8b);
const gunz = zlib.gunzipSync(gz);
console.log('gzip_sync_ok:' + (Buffer.compare(input, gunz) === 0) + ' sha:' + crypto.createHash('sha256').update(gunz).digest('hex'));

const df = zlib.deflateSync(input);
const inf = zlib.inflateSync(df);
console.log('deflate_sync_ok:' + (Buffer.compare(input, inf) === 0));

const dfr = zlib.deflateRawSync(input);
const infr = zlib.inflateRawSync(dfr);
console.log('deflate_raw_sync_ok:' + (Buffer.compare(input, infr) === 0));

// unzip auto-detects both gzip and zlib
const uz1 = zlib.unzipSync(gz);
const uz2 = zlib.unzipSync(df);
console.log('unzip_auto_ok:' + (Buffer.compare(input, uz1) === 0 && Buffer.compare(input, uz2) === 0));

// 2. Async callback APIs
await new Promise((resolve, reject) => {
  zlib.gzip(input, (err, res) => {
    if (err) return reject(err);
    zlib.gunzip(res, (err2, orig) => {
      if (err2) return reject(err2);
      console.log('gzip_async_ok:' + (Buffer.compare(input, orig) === 0));
      resolve();
    });
  });
});

await new Promise((resolve, reject) => {
  zlib.deflate(input, (err, res) => {
    if (err) return reject(err);
    zlib.inflate(res, (err2, orig) => {
      if (err2) return reject(err2);
      console.log('deflate_async_ok:' + (Buffer.compare(input, orig) === 0));
      resolve();
    });
  });
});

// 3. Streaming Transform pipeline (gzip -> gunzip on ~270 KB in 16 KB chunks)
async function pipeRoundTrip(label, createComp, createDecomp) {
  const chunkSize = 16384;
  let off = 0;
  const src = new Readable({
    read() {
      if (off >= input.length) { this.push(null); return; }
      const end = Math.min(off + chunkSize, input.length);
      this.push(input.subarray(off, end));
      off = end;
    }
  });
  const outChunks = [];
  const dst = new Writable({
    write(c, e, cb) { outChunks.push(c); cb(); }
  });
  await pipeline(src, createComp(), createDecomp(), dst);
  const out = Buffer.concat(outChunks);
  const outSha = crypto.createHash('sha256').update(out).digest('hex');
  console.log(label + ':' + (outSha === inputSha && out.length === input.length));
}

await pipeRoundTrip('stream_gzip', () => zlib.createGzip(), () => zlib.createGunzip());
await pipeRoundTrip('stream_deflate', () => zlib.createDeflate(), () => zlib.createInflate());
await pipeRoundTrip('stream_deflate_raw', () => zlib.createDeflateRaw(), () => zlib.createInflateRaw());
await pipeRoundTrip('stream_unzip', () => zlib.createGzip(), () => zlib.createUnzip());

// 4. Constants & crc32
console.log('constants:' + [
  zlib.constants.Z_NO_FLUSH,
  zlib.constants.Z_SYNC_FLUSH,
  zlib.constants.Z_FINISH,
  zlib.constants.Z_NO_COMPRESSION,
  zlib.constants.Z_BEST_SPEED,
  zlib.constants.Z_BEST_COMPRESSION,
  zlib.constants.Z_DEFAULT_COMPRESSION,
  zlib.constants.Z_OK
].join(','));

const c1 = zlib.crc32(Buffer.from('hello '));
const c2 = zlib.crc32(Buffer.from('world'), c1);
const cFull = zlib.crc32(Buffer.from('hello world'));
console.log('crc32:' + cFull + ' incremental:' + (c2 === cFull));
