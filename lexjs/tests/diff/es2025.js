// Differential test for Wave 2A.2 ES2021–ES2025 features against Node.js.
// Tests WeakRef/FinalizationRegistry/WeakMap/WeakSet APIs, async function* + for await..of,
// Proxy 13/13 traps, Object.freeze/seal/preventExtensions (strict + sloppy + JIT),
// Error.cause, AggregateError + Promise.any, ArrayBuffer.prototype, Object/Map.groupBy,
// Promise.try, Array.fromAsync, Set algebra (7 ops), String.{is,to}WellFormed,
// 17 TypedArray methods, and Well-Known Symbols.

// 1. WeakRef / FinalizationRegistry / WeakMap / WeakSet API
(function() {
  const k1 = { id: 1 }, k2 = { id: 2 };
  const wm = new WeakMap([[k1, 'a']]);
  wm.set(k2, 'b');
  print('wm', wm.get(k1), wm.get(k2), wm.has(k1), wm.delete(k1), wm.has(k1), wm.get(42), wm.has('x'));
  let wmErr = false;
  try { wm.set(123, 'bad'); } catch (e) { wmErr = e instanceof TypeError; }
  const ws = new WeakSet([k1]);
  ws.add(k2);
  print('ws', ws.has(k1), ws.has(k2), ws.delete(k1), ws.has(k1), ws.has(null), wmErr);
  const symLocal = Symbol('local');
  wm.set(symLocal, 'symVal');
  ws.add(symLocal);
  print('wsym', wm.get(symLocal), ws.has(symLocal));
  let regSymErr = false;
  try { wm.set(Symbol.for('global.reg'), 1); } catch (e) { regSymErr = e instanceof TypeError; }
  const wr = new WeakRef(k2);
  print('wr', wr.deref() === k2, regSymErr);
  const fr = new FinalizationRegistry(() => {});
  const tok = {};
  fr.register(k2, 'held', tok);
  print('fr', fr.unregister(tok), fr.unregister(tok));
  let frSameErr = false;
  try { fr.register(k2, k2); } catch (e) { frSameErr = e instanceof TypeError; }
  print('frErr', frSameErr);
})();

// 2. Proxy 13/13 traps + Reflect
(function() {
  const log = [];
  const target = { a: 1, b: 2 };
  const protoA = { p: 10 };
  const p = new Proxy(target, {
    get(t, k, r) { log.push('get:' + String(k)); return Reflect.get(t, k, r); },
    set(t, k, v, r) { log.push('set:' + String(k)); return Reflect.set(t, k, v, r); },
    has(t, k) { log.push('has:' + String(k)); return Reflect.has(t, k); },
    deleteProperty(t, k) { log.push('del:' + String(k)); return Reflect.deleteProperty(t, k); },
    ownKeys(t) { log.push('ownKeys'); return Reflect.ownKeys(t); },
    getOwnPropertyDescriptor(t, k) { log.push('desc:' + String(k)); return Reflect.getOwnPropertyDescriptor(t, k); },
    defineProperty(t, k, d) { log.push('def:' + String(k)); return Reflect.defineProperty(t, k, d); },
    getPrototypeOf(t) { log.push('getProto'); return Reflect.getPrototypeOf(t); },
    setPrototypeOf(t, pr) { log.push('setProto'); return Reflect.setPrototypeOf(t, pr); },
    isExtensible(t) { log.push('isExt'); return Reflect.isExtensible(t); },
    preventExtensions(t) { log.push('prevExt'); return Reflect.preventExtensions(t); }
  });
  const _g = p.a;
  p.c = 3;
  const _h = 'b' in p;
  delete p.b;
  const _ok = Object.keys(p);
  const _descA = Object.getOwnPropertyDescriptor(p, 'a');
  Object.defineProperty(p, 'd', { value: 4, enumerable: true, configurable: true, writable: true });
  const _gp = Object.getPrototypeOf(p);
  const spOk = Reflect.setPrototypeOf(p, protoA);
  const ext1 = Object.isExtensible(p);
  const peOk = Reflect.preventExtensions(p);
  const ext2 = Object.isExtensible(p);
  const uniq = Array.from(new Set(log)).sort();
  print('proxy', spOk, Object.getPrototypeOf(target) === protoA, ext1, peOk, ext2, _descA.value, uniq.join(','));
  // apply & construct traps
  function Base(x) { this.x = x; }
  const fp = new Proxy(Base, {
    apply(t, th, args) { return args[0] * 10; },
    construct(t, args) { return { x: args[0] + 100 }; }
  });
  print('proxyFn', fp(7), new fp(7).x);
})();

// 3. Object.freeze / seal / preventExtensions (sloppy, strict, and JIT loop)
(function() {
  const o1 = { a: 1 };
  Object.preventExtensions(o1);
  o1.b = 2; // sloppy silent fail
  o1.a = 10; // still writable
  const del1 = delete o1.a;
  print('nonext', Object.isExtensible(o1), 'b' in o1, o1.a, del1, Object.isSealed(o1), Object.isFrozen(o1));

  const o2 = { x: 5 };
  Object.seal(o2);
  o2.y = 6;
  o2.x = 50;
  const del2 = delete o2.x;
  print('sealed', Object.isExtensible(o2), Object.isSealed(o2), Object.isFrozen(o2), 'y' in o2, o2.x, del2);

  const o3 = { m: 7 };
  Object.freeze(o3);
  o3.m = 99;
  o3.n = 1;
  const del3 = delete o3.m;
  const d3 = Object.getOwnPropertyDescriptor(o3, 'm');
  print('frozen', Object.isExtensible(o3), Object.isSealed(o3), Object.isFrozen(o3), o3.m, 'n' in o3, del3, d3.writable, d3.configurable);

  // Strict mode TypeErrors
  function strictMut(obj) {
    'use strict';
    let e1 = false, e2 = false, e3 = false;
    try { obj.m = 123; } catch (e) { e1 = e instanceof TypeError; }
    try { obj.extra = 1; } catch (e) { e2 = e instanceof TypeError; }
    try { delete obj.m; } catch (e) { e3 = e instanceof TypeError; }
    return [e1, e2, e3].join(',');
  }
  // Warm up JIT with mutable object, then pass frozen object!
  function writeX(o, v) { o.x = v; }
  const mut = { x: 0 };
  for (let i = 0; i < 200; i++) writeX(mut, i);
  const frz = Object.freeze({ x: 42 });
  for (let i = 0; i < 50; i++) writeX(frz, i);
  print('strictFrz', strictMut(o3), frz.x, mut.x);

  // Frozen array
  const fa = Object.freeze([10, 20, 30]);
  fa[0] = 99;
  fa[3] = 40;
  let pushErr = false;
  try { fa.push(50); } catch (e) { pushErr = e instanceof TypeError; }
  print('frzArr', fa.join(','), fa.length, pushErr, Object.isFrozen(fa));
})();

// 4. Error.cause & AggregateError
(function() {
  const root = new Error('root fail');
  const wrapped = new TypeError('outer', { cause: root });
  print('cause', wrapped.name, wrapped.message, wrapped.cause === root, Object.keys(wrapped).includes('cause'));
  const agg = new AggregateError([new Error('e1'), 'e2'], 'many failed', { cause: 'why' });
  print('agg', agg instanceof AggregateError, agg instanceof Error, agg.name, agg.message, agg.errors.length, agg.errors[0].message, agg.errors[1], agg.cause);
})();

// 5. ArrayBuffer.prototype (slice, resize, transfer, transferToFixedLength, detached, resizable, maxByteLength)
(function() {
  const ab = new ArrayBuffer(8);
  const u8 = new Uint8Array(ab);
  for (let i = 0; i < 8; i++) u8[i] = i + 1;
  const sl = ab.slice(2, 6);
  print('abSlice', sl.byteLength, Array.from(new Uint8Array(sl)).join(','), ab.resizable, ab.detached, ab.maxByteLength);

  const rab = new ArrayBuffer(4, { maxByteLength: 16 });
  const ru8 = new Uint8Array(rab);
  ru8[0] = 11; ru8[1] = 22; ru8[2] = 33; ru8[3] = 44;
  rab.resize(8);
  const afterGrow = new Uint8Array(rab);
  print('abResize', rab.resizable, rab.byteLength, rab.maxByteLength, afterGrow[0], afterGrow[3], afterGrow[4], afterGrow[7]);
  rab.resize(2);
  print('abShrink', rab.byteLength, ru8.length);

  const tr = rab.transfer(6);
  print('abTransfer', rab.detached, rab.byteLength, ru8.length, tr.detached, tr.byteLength, tr.resizable, tr.maxByteLength, Array.from(new Uint8Array(tr)).join(','));
  const tf = tr.transferToFixedLength(4);
  print('abTransFixed', tr.detached, tf.resizable, tf.byteLength, tf.maxByteLength, Array.from(new Uint8Array(tf)).join(','));
  let detErr = false;
  try { tr.slice(0); } catch (e) { detErr = e instanceof TypeError; }
  print('abDetErr', detErr);
})();

// 6. Object.groupBy, Map.groupBy
(function() {
  const nums = [1, 2, 3, 4, 5, 6];
  const og = Object.groupBy(nums, n => n % 2 === 0 ? 'even' : 'odd');
  print('objGroupBy', Object.getPrototypeOf(og) === null, og.odd.join(','), og.even.join(','));
  const kOdd = { k: 'odd' }, kEven = { k: 'even' };
  const mg = Map.groupBy(nums, n => n % 2 === 0 ? kEven : kOdd);
  print('mapGroupBy', mg instanceof Map, mg.get(kOdd).join(','), mg.get(kEven).join(','));
})();

// 7. Set algebra (all 7 ES2025 methods + Set-like object)
(function() {
  const a = new Set([1, 2, 3]);
  const b = new Set([2, 3, 4]);
  const c = new Set([1, 2]);
  const d = new Set([5, 6]);
  print('setUnion', Array.from(a.union(b)).join(','));
  print('setInter', Array.from(a.intersection(b)).join(','));
  print('setDiff', Array.from(a.difference(b)).join(','));
  print('setSymDiff', Array.from(a.symmetricDifference(b)).join(','));
  print('setPreds', c.isSubsetOf(a), a.isSubsetOf(c), a.isSupersetOf(c), c.isSupersetOf(a), a.isDisjointFrom(d), a.isDisjointFrom(b));
  const setLike = { size: 2, has: v => v === 2 || v === 9, keys: () => [2, 9][Symbol.iterator]() };
  print('setLike', Array.from(a.union(setLike)).join(','), Array.from(a.intersection(setLike)).join(','));
})();

// 8. String.prototype.{isWellFormed, toWellFormed}
(function() {
  print('wfAscii', 'hello'.isWellFormed(), 'hello'.toWellFormed());
  const pair = '\uD83D\uDE00';
  const loneHi = 'a\uD800b';
  const loneLo = 'x\uDC00y';
  print('wfPair', pair.isWellFormed(), pair.toWellFormed() === pair);
  print('wfHi', loneHi.isWellFormed(), loneHi.toWellFormed().charCodeAt(1), loneHi.toWellFormed().length);
  print('wfLo', loneLo.isWellFormed(), loneLo.toWellFormed().charCodeAt(1), loneLo.toWellFormed().length);
})();

// 9. All 17 TypedArray.prototype methods
(function() {
  const ta = new Int32Array([10, 20, 30, 20, 50]);
  print('taAt', ta.at(0), ta.at(-1), ta.at(99));
  print('taFind', ta.find(x => x > 15), ta.findIndex(x => x > 15), ta.findLast(x => x < 40), ta.findLastIndex(x => x < 40));
  print('taEverySome', ta.every(x => x >= 10), ta.every(x => x > 10), ta.some(x => x === 30), ta.some(x => x === 99));
  print('taReduce', ta.reduce((a, b) => a + b, 0), ta.reduce((a, b) => a + b), ta.reduceRight((a, b) => a + ':' + b, 's'));
  print('taLastIdx', ta.lastIndexOf(20), ta.lastIndexOf(20, 2), ta.lastIndexOf(99));
  print('taIter', Array.from(ta.keys()).join(','), Array.from(ta.values()).join(','), Array.from(ta.entries()).map(e => e[0] + '=' + e[1]).join(','));
  print('taImmut', Array.from(ta.toReversed()).join(','), Array.from(ta.toSorted((a, b) => b - a)).join(','), Array.from(ta.with(-2, 99)).join(','), Array.from(ta).join(','));
  const cw = new Int32Array([1, 2, 3, 4, 5]);
  cw.copyWithin(0, 3, 5);
  print('taCopyWithin', Array.from(cw).join(','));
})();

// 10. Well-Known Symbols: toPrimitive, isConcatSpreadable, unscopables, species, matchAll
(function() {
  const primObj = {
    [Symbol.toPrimitive](hint) {
      if (hint === 'number') return 42;
      if (hint === 'string') return 'STR';
      return 'DEF';
    }
  };
  print('toPrim', +primObj, String(primObj), primObj + '!');

  const arrLike = { 0: 'x', 1: 'y', length: 2, [Symbol.isConcatSpreadable]: true };
  const noSpread = [3, 4];
  noSpread[Symbol.isConcatSpreadable] = false;
  const cRes = [1, 2].concat(arrLike, noSpread);
  print('concatSpread', cRes.length, cRes[0], cRes[2], cRes[3], Array.isArray(cRes[4]), cRes[4].join(','));

  const find = 'OUTER_FIND';
  const arr = [1, 2, 3];
  let inWith = '';
  with (arr) {
    inWith = find + ':' + length;
  }
  const uObj = { a: 'innerA', b: 'innerB', [Symbol.unscopables]: { a: true } };
  const a = 'outerA', b = 'outerB';
  let customWith = '';
  with (uObj) {
    customWith = a + ':' + b;
  }
  print('unscopables', inWith, customWith, typeof Symbol.matchAll);

  // Symbol.species
  const spArr = [1, 2, 3];
  function CustomArr(len) { this.custom = true; this.len = len; }
  spArr.constructor = { [Symbol.species]: CustomArr };
  const mapped = spArr.map(x => x * 2);
  print('speciesArr', mapped instanceof CustomArr, mapped.custom, mapped[0], mapped[1], mapped[2]);
  const ta2 = new Uint8Array([5, 6, 7]);
  ta2.constructor = { [Symbol.species]: Int16Array };
  const slTa = ta2.slice(1);
  print('speciesTa', slTa instanceof Int16Array, slTa.BYTES_PER_ELEMENT, Array.from(slTa).join(','));
})();

// 11. Async tests: async function*, yield*, for await..of, Promise.any AggregateError, Promise.try, Array.fromAsync
(async function() {
  async function* inner() {
    yield await Promise.resolve(10);
    yield 20;
  }
  async function* outer() {
    yield 1;
    yield* inner();
    const v = await Promise.resolve(30);
    yield v;
    return 99;
  }
  const collected = [];
  for await (const x of outer()) {
    collected.push(x);
  }
  // for await..of over sync iterable of Promises
  const syncProms = [];
  for await (const y of [Promise.resolve('a'), 'b', Promise.resolve('c')]) {
    syncProms.push(y);
  }
  // Concurrent .next() calls on async generator
  const g = outer();
  const [r1, r2, r3, r4, r5] = await Promise.all([g.next(), g.next(), g.next(), g.next(), g.next()]);
  print('asyncGen', collected.join(','), syncProms.join(','), r1.value, r2.value, r3.value, r4.value, r5.value, r5.done);

  // Promise.any -> AggregateError
  try {
    await Promise.any([Promise.reject('r1'), Promise.reject('r2')]);
  } catch (e) {
    print('promAny', e instanceof AggregateError, e instanceof Error, e.errors.join(','));
  }

  // Promise.try
  const pt1 = await Promise.try((x, y) => x + y, 3, 4);
  let pt2 = '';
  try { await Promise.try(() => { throw new Error('syncBoom'); }); } catch (e) { pt2 = e.message; }
  print('promTry', pt1, pt2);

  // Array.fromAsync
  const fa1 = await Array.fromAsync(outer(), x => Promise.resolve(x * 2));
  const fa2 = await Array.fromAsync([Promise.resolve(1), 2, Promise.resolve(3)]);
  print('fromAsync', fa1.join(','), fa2.join(','));
})();
