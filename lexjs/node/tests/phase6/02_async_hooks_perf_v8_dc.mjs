import assert from 'node:assert/strict';
import { AsyncLocalStorage, AsyncResource, executionAsyncId, triggerAsyncId, createHook } from 'node:async_hooks';
import { performance, PerformanceObserver, monitorEventLoopDelay, constants } from 'node:perf_hooks';
import v8 from 'node:v8';
import dc from 'node:diagnostics_channel';

// --- 1. AsyncLocalStorage ---
const als = new AsyncLocalStorage();
const results = [];

console.log('als initial:', als.getStore());
console.log('execId num:', typeof executionAsyncId() === 'number', 'trigId num:', typeof triggerAsyncId() === 'number');

const hook = createHook({});
hook.enable();
hook.disable();

const snapFn = await new Promise((resolve) => {
  als.run({ id: 'outer' }, () => {
    results.push('sync-outer:' + als.getStore().id);
    const snap = AsyncLocalStorage.snapshot();

    als.run({ id: 'inner' }, () => {
      results.push('sync-inner:' + als.getStore().id);
      process.nextTick(() => results.push('nextTick-inner:' + als.getStore().id));
      queueMicrotask(() => results.push('microtask-inner:' + als.getStore().id));
      Promise.resolve().then(() => results.push('promise-inner:' + als.getStore().id));
      setTimeout(() => {
        results.push('timeout-inner:' + als.getStore().id);
        resolve(snap);
      }, 5);
    });

    results.push('after-inner:' + als.getStore().id);
    als.exit(() => {
      results.push('exit:' + String(als.getStore()));
    });
  });
});

console.log('als after run:', als.getStore());
console.log('snapshot:', snapFn(() => als.getStore().id));
console.log('als sync-outer:', results.includes('sync-outer:outer'));
console.log('als sync-inner:', results.includes('sync-inner:inner'));
console.log('als after-inner:', results.includes('after-inner:outer'));
console.log('als exit:', results.includes('exit:undefined'));
console.log('als nextTick:', results.includes('nextTick-inner:inner'));
console.log('als microtask:', results.includes('microtask-inner:inner'));
console.log('als promise:', results.includes('promise-inner:inner'));
console.log('als timeout:', results.includes('timeout-inner:inner'));

// AsyncResource
const ar = als.run({ id: 'res-ctx' }, () => new AsyncResource('TestRes'));
console.log('ar id > 0:', ar.asyncId() > 0, 'ar trig >= 0:', ar.triggerAsyncId() >= 0);
console.log('ar runInAsyncScope:', ar.runInAsyncScope(() => als.getStore().id));
const boundAr = ar.bind((x) => als.getStore().id + ':' + x);
console.log('ar bind:', boundAr(42));
ar.emitDestroy();

// --- 2. perf_hooks ---
const observed = [];
const obs = new PerformanceObserver((list) => {
  for (const e of list.getEntries()) observed.push(e.entryType + ':' + e.name);
});
obs.observe({ entryTypes: ['mark', 'measure'] });

performance.mark('start-op', { detail: { step: 1 } });
performance.mark('end-op');
const m = performance.measure('my-op', 'start-op', 'end-op');
console.log('perf measure:', m.name, m.entryType, m.duration >= 0);
console.log('perf marks:', performance.getEntriesByType('mark').length);
console.log('perf byName:', performance.getEntriesByName('my-op', 'measure').length);
console.log('global perf mark:', typeof globalThis.performance.mark);

await new Promise((r) => setTimeout(r, 15));
obs.disconnect();
console.log('perf observed:', observed.join(','));
performance.clearMarks('start-op');
console.log('perf marks after clear 1:', performance.getEntriesByType('mark').length);
performance.clearMarks();
performance.clearMeasures();
console.log('perf entries after clear all:', performance.getEntries().length);

const timed = performance.timerify(function work(a, b) { return a + b; });
console.log('timerify:', timed(3, 4));
const h = monitorEventLoopDelay();
h.enable();
console.log('eld percentile:', typeof h.percentile(50), 'const:', typeof constants.NODE_PERFORMANCE_GC_MAJOR);
h.disable();

// --- 3. v8 ---
const hs = v8.getHeapStatistics();
console.log('v8 heapStats:', hs.total_heap_size > 0, hs.used_heap_size > 0, hs.heap_size_limit > 0);
const hss = v8.getHeapSpaceStatistics();
console.log('v8 spaces:', Array.isArray(hss) && hss.length > 0);
console.log('v8 tag:', typeof v8.cachedDataVersionTag());

const orig = {
  n: 42,
  f: -3.5,
  s: 'hello 🌍',
  b: true,
  u: undefined,
  nl: null,
  bi: 9007199254740993123456n,
  d: new Date(1735787045678),
  re: /abc+\d+/gi,
  buf: Buffer.from([1, 2, 3, 4]),
  u16: new Uint16Array([10, 20, 30]),
  arr: [1, 'two', 3],
  mp: new Map([['k1', 100], ['k2', 200]]),
  st: new Set([7, 8, 9])
};
orig.self = orig;
const raw = v8.serialize(orig);
const dec = v8.deserialize(raw);
console.log('v8 buf:', Buffer.isBuffer(raw));
console.log('v8 prims:', dec.n, dec.f, dec.s, dec.b, dec.u, dec.nl, dec.bi.toString());
console.log('v8 date:', dec.d instanceof Date, dec.d.toISOString());
console.log('v8 re:', dec.re instanceof RegExp, dec.re.source, dec.re.flags);
console.log('v8 bytes:', dec.buf.length, dec.buf[3], dec.u16.length, dec.u16[2]);
console.log('v8 map/set:', dec.mp.get('k2'), dec.st.has(8), dec.st.size);
console.log('v8 cycle:', dec.self === dec);

// --- 4. diagnostics_channel ---
const ch = dc.channel('app:test');
const dcLog = [];
const sub = (msg, name) => dcLog.push(name + ':' + msg.val);
console.log('dc before:', dc.hasSubscribers('app:test'));
dc.subscribe('app:test', sub);
console.log('dc after:', dc.hasSubscribers('app:test'));
ch.publish({ val: 'hi' });
console.log('dc unsub:', dc.unsubscribe('app:test', sub), dc.hasSubscribers('app:test'));
ch.publish({ val: 'ignored' });
console.log('dc log:', dcLog.join(','));

const tc = dc.tracingChannel('db:query');
const tcEvents = [];
tc.subscribe({
  start: (c) => tcEvents.push('start:' + c.q),
  end: (c) => tcEvents.push('end:' + c.result)
});
const tcRes = tc.traceSync((x) => x * 2, { q: 'SELECT' }, null, 21);
console.log('tc sync:', tcRes, tcEvents.join(','));
