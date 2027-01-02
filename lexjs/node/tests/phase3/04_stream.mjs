import stream, { Readable, Writable, Duplex, Transform, PassThrough, pipeline as cbPipeline, finished as cbFinished, addAbortSignal } from 'node:stream';
import { pipeline, finished } from 'node:stream/promises';

// 1. Readable.from + for await..of
const rf = Readable.from(['alpha', 'beta', 'gamma']);
const collected = [];
for await (const item of rf) collected.push(item);
console.log('rf:', collected.join(','));

// 2. Custom Transform subclass + PassThrough + pipeline
class Upper extends Transform {
  _transform(chunk, enc, cb) {
    cb(null, Buffer.from(chunk.toString('utf8').toUpperCase()));
  }
  _flush(cb) {
    this.push(Buffer.from('!'));
    cb();
  }
}

const sinkChunks = [];
const sink = new Writable({
  write(chunk, enc, cb) {
    sinkChunks.push(chunk);
    cb();
  }
});

const src = new Readable({
  read() {
    this.push('hello ');
    this.push('world');
    this.push(null);
  }
});

await pipeline(src, new Upper(), new PassThrough(), sink);
console.log('pipeline:', Buffer.concat(sinkChunks).toString('utf8'), sink.writableFinished);

// 3. Backpressure (highWaterMark + drain)
let drained = false;
const slowChunks = [];
const slow = new Writable({
  highWaterMark: 4,
  write(chunk, enc, cb) {
    slowChunks.push(chunk);
    setTimeout(cb, 5);
  }
});
slow.once('drain', () => { drained = true; });
const r1 = slow.write('123456');
console.log('bp_ret:', r1);
await new Promise((res) => slow.end(res));
console.log('bp_drain:', drained, Buffer.concat(slowChunks).toString('utf8'));

// 4. Cork / uncork
const corkOut = [];
const cw = new Writable({
  write(chunk, enc, cb) { corkOut.push(chunk.toString('utf8')); cb(); }
});
cw.cork();
cw.write('a');
cw.write('b');
const beforeUncork = corkOut.length;
cw.uncork();
await finished(cw.end());
console.log('cork:', beforeUncork, corkOut.join(''));

// 5. Duplex
const dup = new Duplex({
  read() { this.push('x'); this.push(null); },
  write(chunk, enc, cb) { cb(); }
});
const dupData = [];
dup.on('data', (c) => dupData.push(c.toString('utf8')));
await finished(dup.end('y'));
console.log('duplex:', dupData.join(''), dup.readableEnded, dup.writableFinished);

// 6. Error propagation in pipeline
const errSrc = Readable.from(['ok', 'boom']);
const errTx = new Transform({
  objectMode: true,
  transform(chunk, enc, cb) {
    if (chunk === 'boom') return cb(new Error('tx-fail'));
    cb(null, chunk);
  }
});
const errDst = new Writable({ objectMode: true, write(c, e, cb) { cb(); } });
const pipeErr = await pipeline(errSrc, errTx, errDst).then(() => 'NO_ERR', (e) => e.message);
console.log('pipe_err:', pipeErr, errTx.destroyed, errDst.destroyed);

// 7. Callback pipeline + finished
const cbOut = [];
await new Promise((resolve, reject) => {
  cbPipeline(
    Readable.from(['1', '2', '3']),
    new Writable({ objectMode: true, write(c, e, cb) { cbOut.push(c); cb(); } }),
    (err) => err ? reject(err) : resolve()
  );
});
console.log('cb_pipe:', cbOut.join(','));

// 8. addAbortSignal
const ac = new AbortController();
const abortStream = new PassThrough();
addAbortSignal(ac.signal, abortStream);
const abortErr = await new Promise((resolve) => {
  abortStream.on('error', (e) => resolve(e.name));
  ac.abort();
});
console.log('abort:', abortErr, abortStream.destroyed);
console.log('stream_class:', typeof stream.Stream, typeof stream.Readable, typeof stream.Writable);
