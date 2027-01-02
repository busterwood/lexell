import { EventEmitter } from 'node:events';

// Stress timers, Buffers, EventEmitters, URLs, TextEncoder under allocation churn
let fired = 0;
for (let i = 0; i < 200; i++) {
  const buf = Buffer.alloc(256, i & 0xff);
  const s = buf.toString('hex');
  const b2 = Buffer.from(s, 'hex');
  if (!b2.equals(buf)) throw new Error('buf mismatch at ' + i);
  setTimeout(() => { fired++; }, i % 3);
}

const ee = new EventEmitter();
let evTotal = 0;
for (let i = 0; i < 100; i++) {
  const fn = (x) => { evTotal += x; };
  ee.on('tick', fn);
  if (i % 2 === 0) ee.off('tick', fn);
}
ee.emit('tick', 1);

const te = new TextEncoder();
const td = new TextDecoder();
for (let i = 0; i < 200; i++) {
  const u = new URL('https://example.com/item/' + i + '?q=hello+' + i);
  const raw = te.encode(u.href);
  if (td.decode(raw) !== u.href) throw new Error('url mismatch');
}

process.on('exit', () => {
  console.log('gc-stress fired=' + fired + ' evTotal=' + evTotal);
});
