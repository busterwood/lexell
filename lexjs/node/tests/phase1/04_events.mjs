import { EventEmitter, once } from 'node:events';
const log = (x) => console.log(x);

const ee = new EventEmitter();
const out = [];
const f1 = (a, b) => out.push('f1:' + a + b);
const f2 = (a, b) => out.push('f2:' + a + b);
const f3 = (a, b) => out.push('f3:' + a + b);

// Single listener fast path
ee.on('ev', f1);
log('lc1=' + ee.listenerCount('ev'));
ee.emit('ev', 'a', 1);

// Promote to array + prepend
ee.on('ev', f2);
ee.prependListener('ev', f3);
log('lc3=' + ee.listenerCount('ev'));
ee.emit('ev', 'b', 2);

// once + off
let onceCnt = 0;
const oncer = () => { onceCnt++; };
ee.once('o', oncer);
ee.emit('o');
ee.emit('o');
log('onceCnt=' + onceCnt);

// remove listener
ee.off('ev', f2);
log('lc2=' + ee.listenerCount('ev'));
ee.emit('ev', 'c', 3);
log('out=' + out.join('|'));
log('names=' + ee.eventNames().join(','));
ee.removeAllListeners('ev');
log('afterRemoveAll=' + ee.listenerCount('ev'));

// maxListeners
ee.setMaxListeners(25);
log('max=' + ee.getMaxListeners() + ' def=' + EventEmitter.defaultMaxListeners);

// Unhandled 'error' throws
let errCaught = '';
try {
  ee.emit('error', new Error('kaboom'));
} catch (e) {
  errCaught = e.message;
}
log('errCaught=' + errCaught);

// EventEmitter.once Promise
const ee2 = new EventEmitter();
const pOnce = once(ee2, 'ready');
pOnce.then((args) => log('eeOnce=' + args.join(',')));
ee2.emit('ready', 10, 20);

// EventTarget / Event / CustomEvent
const et = new EventTarget();
const etOut = [];
et.addEventListener('ping', (e) => {
  etOut.push(e.type + ':' + e.detail);
  e.preventDefault();
});
const cev = new CustomEvent('ping', { detail: 'pong', cancelable: true });
const notCanceled = et.dispatchEvent(cev);
log('et=' + etOut.join(',') + ' canceled=' + (!notCanceled));

// AbortController / AbortSignal
const ac = new AbortController();
let aborted = false;
ac.signal.addEventListener('abort', () => { aborted = true; }, { once: true });
ac.abort('stop-now');
log('ac=' + aborted + ',' + ac.signal.aborted + ',' + ac.signal.reason);

const as2 = AbortSignal.abort('done');
let threw = false;
try { as2.throwIfAborted(); } catch (e) { threw = (e === 'done'); }
log('throwIfAborted=' + threw);

const ts = AbortSignal.timeout(5);
ts.addEventListener('abort', () => {
  log('timeoutAborted=' + ts.aborted + ' name=' + ts.reason.name);
});
setTimeout(() => {}, 25);
