import assert from 'node:assert/strict';
import http from 'node:http';
import { Readable, Writable } from 'node:stream';
import {
  ReadableStream as RS2,
  WritableStream as WS2,
  TransformStream as TS2,
  ByteLengthQueuingStrategy,
  CountQueuingStrategy
} from 'node:stream/web';
import { Blob as BufBlob, File as BufFile } from 'node:buffer';

console.log('globals match stream/web:', globalThis.ReadableStream === RS2, globalThis.WritableStream === WS2, globalThis.TransformStream === TS2);
console.log('globals match buffer:', globalThis.Blob === BufBlob, globalThis.File === BufFile);

// 1. ReadableStream getReader
const rs1 = new ReadableStream({
  start(c) {
    c.enqueue('a');
    c.enqueue('b');
    c.enqueue('c');
    c.close();
  }
});
const reader = rs1.getReader();
console.log('locked:', rs1.locked);
const out1 = [];
while (true) {
  const { value, done } = await reader.read();
  if (done) break;
  out1.push(value);
}
reader.releaseLock();
console.log('reader:', out1.join(','), 'unlocked:', !rs1.locked);

// 2. ReadableStream for-await + from()
const rsFrom = ReadableStream.from([10, 20, 30]);
const out2 = [];
for await (const x of rsFrom) out2.push(x);
console.log('from/for-await:', out2.join(','));

// 3. TransformStream + pipeThrough + pipeTo + WritableStream
const ts = new TransformStream({
  transform(chunk, c) { c.enqueue(chunk.toUpperCase()); },
  flush(c) { c.enqueue('!'); }
});
const collected = [];
const ws = new WritableStream({
  write(chunk) { collected.push(chunk); }
});
await ReadableStream.from(['hi', 'there']).pipeThrough(ts).pipeTo(ws);
console.log('pipeThrough/pipeTo:', collected.join(' '));

// 4. tee()
const [t1, t2] = ReadableStream.from([1, 2, 3]).tee();
const a1 = [], a2 = [];
for await (const v of t1) a1.push(v);
for await (const v of t2) a2.push(v);
console.log('tee:', a1.join(','), a2.join(','));

// 5. Queuing strategies
console.log('qs:', new ByteLengthQueuingStrategy({ highWaterMark: 16 }).size(new Uint8Array(5)), new CountQueuingStrategy({ highWaterMark: 4 }).size('x'));

// 6. Blob & File
const blob = new Blob(['hello ', new Uint8Array([119, 111, 114, 108, 100])], { type: 'text/PLAIN' });
console.log('blob:', blob.size, blob.type, await blob.text());
const sliced = blob.slice(6, 11, 'text/plain');
console.log('blob slice:', sliced.size, await sliced.text(), (await sliced.bytes())[0]);
const ab = await blob.arrayBuffer();
console.log('blob ab:', ab.byteLength);
const bChunks = [];
for await (const c of blob.stream()) bChunks.push(Buffer.from(c).toString('utf8'));
console.log('blob stream:', bChunks.join(''));

const file = new File(['abc'], 'note.txt', { type: 'text/plain', lastModified: 12345 });
console.log('file:', file instanceof Blob, file.name, file.lastModified, file.size, await file.text());

// 7. FormData
const fd = new FormData();
fd.append('k', 'v1');
fd.append('k', 'v2');
fd.set('single', 'yes');
fd.append('doc', file);
console.log('fd:', fd.has('k'), fd.get('k'), fd.getAll('k').join('|'), fd.get('doc').name);
fd.delete('single');
console.log('fd has single:', fd.has('single'));

// 8. Readable.toWeb / fromWeb & Writable.toWeb / fromWeb
const nodeR = Readable.from(['x', 'y', 'z']);
const webR = Readable.toWeb(nodeR);
const rParts = [];
for await (const c of webR) rParts.push(Buffer.isBuffer(c) ? c.toString('utf8') : String(c));
console.log('toWeb:', rParts.join(','));

const backR = Readable.fromWeb(ReadableStream.from(['p', 'q']));
const brParts = [];
for await (const c of backR) brParts.push(String(c));
console.log('fromWeb:', brParts.join(','));

const wAcc = [];
const nodeW = new Writable({ write(chunk, _enc, cb) { wAcc.push(chunk.toString('utf8')); cb(); } });
const webW = Writable.toWeb(nodeW);
const ww = webW.getWriter();
await ww.write('one');
await ww.write('two');
await ww.close();
console.log('W.toWeb:', wAcc.join(','));

const w2Acc = [];
const webW2 = new WritableStream({ write(c) { w2Acc.push(Buffer.from(c).toString('utf8')); } });
const nodeW2 = Writable.fromWeb(webW2);
await new Promise((resolve, reject) => {
  nodeW2.write('m');
  nodeW2.end('n', (err) => err ? reject(err) : resolve());
});
console.log('W.fromWeb:', w2Acc.join(','));

// 9. fetch with res.body.getReader(), res.blob(), POST FormData + res.formData()
const server = http.createServer((req, res) => {
  if (req.url === '/hello') {
    res.writeHead(200, { 'content-type': 'text/plain' });
    res.end('stream-body-ok');
    return;
  }
  if (req.url === '/echo' && req.method === 'POST') {
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => {
      res.writeHead(200, { 'content-type': req.headers['content-type'] || 'application/octet-stream' });
      res.end(Buffer.concat(chunks));
    });
    return;
  }
  res.writeHead(404);
  res.end('not found');
});

await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
const port = server.address().port;

try {
  const r1 = await fetch(`http://127.0.0.1:${port}/hello`);
  const rd = r1.body.getReader();
  const bodyParts = [];
  while (true) {
    const { value, done } = await rd.read();
    if (done) break;
    bodyParts.push(Buffer.from(value).toString('utf8'));
  }
  console.log('fetch body reader:', r1.body instanceof ReadableStream, bodyParts.join(''));

  const r2 = await fetch(`http://127.0.0.1:${port}/hello`);
  const b2 = await r2.blob();
  console.log('fetch blob:', b2 instanceof Blob, b2.size, await b2.text());

  const up = new FormData();
  up.append('greeting', 'hello-form');
  up.append('upload', new File(['file-bytes'], 'demo.txt', { type: 'text/plain' }));
  const r3 = await fetch(`http://127.0.0.1:${port}/echo`, { method: 'POST', body: up });
  const gotFd = await r3.formData();
  const gotFile = gotFd.get('upload');
  console.log('fetch formData:', gotFd.get('greeting'), gotFile.name, await gotFile.text());
} finally {
  await new Promise((resolve) => server.close(resolve));
}
