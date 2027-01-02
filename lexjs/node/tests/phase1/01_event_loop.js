'use strict';
const log = (x) => console.log(x);

// 1. Classic ordering: sync -> nextTick -> microtask/Promise -> setTimeout(0) / setImmediate
const order = [];
order.push('sync');

process.nextTick(() => {
  order.push('nextTick1');
  Promise.resolve().then(() => order.push('promise-from-nextTick'));
});
Promise.resolve().then(() => order.push('promise1'));
queueMicrotask(() => order.push('microtask1'));
process.nextTick(() => order.push('nextTick2'));

setTimeout(() => {
  order.push('timeout0');
  process.nextTick(() => order.push('nextTick-in-timeout'));
  Promise.resolve().then(() => order.push('promise-in-timeout'));
}, 0);

// Nested setImmediate must run on the next turn
const immOrder = [];
const im1 = setImmediate((a, b) => {
  immOrder.push('imm1:' + a + ',' + b);
  setImmediate(() => immOrder.push('imm2-nested'));
  process.nextTick(() => immOrder.push('imm1-nextTick'));
}, 'x', 42);
log('imm1 hasRef=' + im1.hasRef());
const imCancel = setImmediate(() => immOrder.push('SHOULD-NOT-RUN'));
clearImmediate(imCancel);

// Timer cancel via object & numeric coercion
const tCancel = setTimeout(() => log('BAD-CANCEL'), 5);
log('tCancel hasRef before=' + tCancel.hasRef());
clearTimeout(tCancel);
log('tCancel hasRef after=' + (typeof Number(tCancel) === 'number'));

// unref / ref
const tUnref = setTimeout(() => log('UNREF-SHOULD-NOT-KEEP-ALIVE'), 5000);
tUnref.unref();
log('tUnref hasRef=' + tUnref.hasRef());
tUnref.ref();
log('tUnref re-ref=' + tUnref.hasRef());
tUnref.unref();

// setInterval + clearInterval after 3 ticks
let ivCount = 0;
const iv = setInterval(() => {
  ivCount++;
  if (ivCount === 3) clearInterval(iv);
}, 2);

// beforeExit re-arms loop once
let beforeExitCount = 0;
process.on('beforeExit', (code) => {
  beforeExitCount++;
  if (beforeExitCount === 1) {
    setTimeout(() => {
      log('rearmed');
    }, 1);
  } else if (beforeExitCount === 2) {
    log('sync-order=' + order.slice(0, 6).join(','));
    log('imm-order=' + immOrder.join(','));
    log('ivCount=' + ivCount);
    log('beforeExitCount=' + beforeExitCount + ' code=' + code);
    log('hasNextTickInTimeout=' + (order.indexOf('nextTick-in-timeout') < order.indexOf('promise-in-timeout')));
  }
});

process.on('exit', (code) => {
  log('exit code=' + code);
});
