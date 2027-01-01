// Regression tests for JetStream 2 optimizations (Waves 1-3).
'use strict';

// 1. String.prototype.localeCompare fast path (ASCII, ties, empty, non-ASCII).
function testLocaleCompare() {
  var pairs = [
    ['abc', 'abc'], ['abc', 'abd'], ['abd', 'abc'], ['', ''], ['', 'a'],
    ['a', ''], ['A', 'a'], ['a', 'A'], ['foo1', 'foo2'], ['foo10', 'foo2'],
    ['café', 'cafe'], ['α', 'β'], ['😀', '😁']
  ];
  var acc = 0;
  for (var it = 0; it < 2000; it++) {
    var p = pairs[it % pairs.length];
    var r = p[0].localeCompare(p[1]);
    acc += r < 0 ? -1 : (r > 0 ? 1 : 0);
  }
  console.log('1.localeCompare:', acc);
}
testLocaleCompare();

// 2. RegExp statics (lastMatch/rightContext/$1) + /y sticky + /u 4-byte UTF-8 emoji JIT.
function testRegexJit() {
  var reSticky = /([a-z]+)(\d+)/y;
  var src = 'foo12bar34baz56';
  var out = [];
  for (var it = 0; it < 1500; it++) {
    reSticky.lastIndex = 0;
    var m1 = reSticky.exec(src);
    var m2 = reSticky.exec(src);
    var lm = RegExp.lastMatch;
    var rc = RegExp.rightContext;
    var c1 = RegExp.$1;
    if (it === 1499) out.push(m1[0], m2[0], lm, rc, c1, reSticky.lastIndex);
  }
  // /u 4-byte emoji cards (UniPoker pattern)
  var cardRe = /[🂡-🃞]/gu;
  var hand = '🂡🂮🂭🂫🂪';
  var testRe = /[🂡-🂮]/u;
  var asciiStr = 'hello123';
  var hits = 0, asciiHits = 0, lastLen = 0;
  for (var j = 0; j < 2000; j++) {
    var ms = hand.match(cardRe);
    if (ms) lastLen = ms.length;
    if (testRe.test(hand)) hits++;
    if (testRe.test(asciiStr)) asciiHits++;
  }
  console.log('2.regex:', out.join('|'), lastLen, hits, asciiHits);
}
testRegexJit();

// 3. String.prototype.codePointAt (idx 0 and >0 on UTF-8 emoji and ASCII).
function testCodePointAt() {
  var sEmoji = '🂡🂮🂭abc';
  var sAscii = 'ABCDEF';
  var sum = 0;
  for (var i = 0; i < 3000; i++) {
    sum += sEmoji.codePointAt(0);
    sum += sEmoji.codePointAt(2);
    sum += sEmoji.codePointAt(6);
    sum += sAscii.codePointAt(0);
    sum += sAscii.codePointAt(3);
  }
  console.log('3.codePointAt:', sum, sEmoji.codePointAt(99));
}
testCodePointAt();

// 4. DataView byteLength, getFloat64, setFloat64 (BE/LE, NaN, OOB RangeError).
function testDataView() {
  var ab = new ArrayBuffer(32);
  var dv = new DataView(ab, 8, 16);
  var sum = 0;
  for (var i = 0; i < 3000; i++) {
    var v = (i & 1) ? (i * 0.25) : -123.5;
    dv.setFloat64(0, v, false);
    dv.setFloat64(8, v, true);
    sum += dv.getFloat64(0, false) - dv.getFloat64(8, true);
  }
  dv.setFloat64(0, NaN, false);
  var isNanBe = Number.isNaN(dv.getFloat64(0, false));
  dv.setFloat64(8, NaN, true);
  var isNanLe = Number.isNaN(dv.getFloat64(8, true));
  var oobOk = false;
  try { dv.getFloat64(12, false); } catch (e) { oobOk = e instanceof RangeError; }
  console.log('4.dataview:', dv.byteLength, sum, isNanBe, isNanLe, oobOk);
}
testDataView();

// 5. fn.call after class extends, SCHEMA_DICT proto chains, and protoPropIsPlain + invalidation.
function testProtoMethods() {
  class Base { f(x) { return x + 1; } }
  class Sub extends Base {}
  var fnCallSum = 0;
  function add(a, b) { return this.v + a + b; }
  var ctx = { v: 10 };
  for (var i = 0; i < 2000; i++) fnCallSum += add.call(ctx, 1, 2);

  // Unrelated object defines an accessor named `match` (marks sym `match` in accSyms).
  var unrelated = {};
  Object.defineProperty(unrelated, 'match', { get() { return 999; }, configurable: true });

  // Plain prototype method named `match` (must still cache in IC_FLAG_METH / megaMeth!).
  function Parser(x) { this.x = x; }
  Parser.prototype.match = function(k) { return this.x + k; };
  function callMatch(p, k) { return p.match(k); }
  var p = new Parser(7);
  var mSum = 0;
  for (var j = 0; j < 4000; j++) mSum += callMatch(p, j & 7);

  // Now install a getter `match` on Parser.prototype — must invalidate cached IC!
  var getterCalled = 0;
  Object.defineProperty(Parser.prototype, 'match', {
    get() { getterCalled++; return function(k) { return this.x * 10 + k; }; },
    configurable: true
  });
  var afterVal = callMatch(p, 3);

  // Deep 6-hop prototype chain with SCHEMA_DICT receiver.
  var h0 = { ping(v) { return v + 42; } };
  var h1 = Object.create(h0);
  var h2 = Object.create(h1);
  var h3 = Object.create(h2);
  var h4 = Object.create(h3);
  var h5 = Object.create(h4);
  var d = Object.create(h5);
  for (var k = 0; k < 40; k++) d['p' + k] = k;
  delete d.p0; // force SCHEMA_DICT
  var hopSum = 0;
  for (var t = 0; t < 2000; t++) hopSum += d.ping(t & 3);

  console.log('5.proto:', fnCallSum, mSum, afterVal, getterCalled, hopSum, new Sub().f(5));
}
testProtoMethods();

// 6. Local class with getter in a loop + >8-shape proto-guarded getter + shadowing invalidation.
function testPolyGetters() {
  // Local class created repeatedly inside a loop (Air LocalCalc pattern).
  var localSum = 0;
  for (var i = 0; i < 40; i++) {
    class LocalCalc {
      constructor(v) { this.v = v; }
      get doubled() { return this.v * 2; }
    }
    var lc = new LocalCalc(i);
    localSum += lc.doubled;
  }

  // >8-shape class with prototype getter (Air Arg.kind pattern).
  class Arg {
    get kind() { return this._kind; }
  }
  var objs = [];
  for (var s = 0; s < 12; s++) {
    var o = new Arg();
    o._kind = s + 1;
    for (var p = 0; p < s; p++) o['f' + p] = p;
    objs.push(o);
  }
  function readKind(a) { return a.kind; }
  var kSum = 0;
  for (var it = 0; it < 4000; it++) kSum += readKind(objs[it % objs.length]);

  // Now shadow `kind` as an own property on a new Arg instance — MUST invalidate proto-guarded getter!
  var shadow = new Arg();
  shadow._kind = 1;
  Object.defineProperty(shadow, 'kind', { value: 777, enumerable: true });
  var shadowVal = readKind(shadow);
  var normalVal = readKind(objs[3]);
  console.log('6.getters:', localSum, kSum, shadowVal, normalVal);
}
testPolyGetters();

// 7. for..of on Array, Set, Map.keys, Map.values, custom iterable, and gen[Symbol.iterator] === gen.
function testIterators() {
  var arr = [1, 2, 3, 4, 5];
  var set = new Set([10, 20, 30, 40]);
  set.delete(20); // leave tombstone
  var map = new Map([['a', 1], ['b', 2], ['c', 3]]);
  map.delete('b'); // leave tombstone
  var custom = {
    [Symbol.iterator]() {
      var n = 0;
      return { next() { return n < 3 ? { value: ++n * 100, done: false } : { value: undefined, done: true }; } };
    }
  };
  function sumIter(x) {
    var s = 0;
    for (var v of x) s += (typeof v === 'string' ? v.charCodeAt(0) : v);
    return s;
  }
  var tot = 0;
  for (var i = 0; i < 1500; i++) {
    tot += sumIter(arr) + sumIter(set) + sumIter(map.keys()) + sumIter(map.values()) + sumIter(custom);
  }
  function* g0() { yield 1; }
  var g = g0();
  console.log('7.iter:', tot, g[Symbol.iterator]() === g);
}
testIterators();

// 8. Generators (yield-free, yielding with loop, yield*, .return) + async functions (sync & yielding).
function testGenAndAsync() {
  function* noYield(n) {
    var s = 0;
    for (var i = 0; i < n; i++) s += i;
    return s;
  }
  function* countGen(n) {
    for (var i = 0; i < n; i++) yield i * 3;
  }
  function* delegateGen(n) {
    yield* countGen(n);
    yield 999;
  }
  var nySum = 0, ySum = 0;
  for (var it = 0; it < 1500; it++) {
    nySum += noYield(10).next().value;
  }
  for (var it2 = 0; it2 < 800; it2++) {
    for (var v of delegateGen(5)) ySum += v;
  }
  var gr = countGen(10);
  var r1 = gr.next().value;
  var rRet = gr.return(55);
  var rAfter = gr.next();

  // Yield-free async function (sync fast path) — return and throw.
  async function fastAsyncOk(a, b) {
    var s = a;
    for (var i = 0; i < b; i++) s += i;
    return s;
  }
  async function fastAsyncErr(x) {
    if (x < 0) throw new Error('neg');
    return x * 2;
  }
  async function yieldingAsync(x) {
    var a = await fastAsyncOk(x, 5);
    var b = await Promise.resolve(a + 1);
    return b;
  }
  var pOk = [];
  for (var k = 0; k < 500; k++) pOk.push(fastAsyncOk(k, 4));
  Promise.all([pOk[0], pOk[499], fastAsyncErr(5), fastAsyncErr(-1).catch(e => e.message), yieldingAsync(10)]).then(res => {
    console.log('8.genAsync:', nySum, ySum, r1, rRet.value, rRet.done, rAfter.done, res.join(','));
  });
}
testGenAndAsync();

// 9. Rest/spread calls (INTR_SLICE_ARGS, INTR_ARR_PUSH_ONE, INTR_SPREAD_CALL: 0..8 args, native/bound, holes).
function testRestSpread() {
  function target(a, b, c, d) {
    return (a || 0) + (b || 0) * 2 + (c || 0) * 3 + (d || 0) * 4;
  }
  function fwd(a, ...rest) {
    return target(a, ...rest);
  }
  function pushTest(n) {
    var a = [];
    for (var i = 0; i < n; i++) a.push(i);
    return a.length + a[n - 1];
  }
  var sum = 0, pSum = 0;
  for (var i = 0; i < 3000; i++) {
    sum += fwd(1) + fwd(1, 2) + fwd(1, 2, 3) + fwd(1, 2, 3, 4);
    pSum += pushTest(8);
  }
  // Spread with native and bound callees.
  var maxVal = Math.max(...[3, 9, 2, 7]);
  var bound = target.bind(null, 10);
  var bVal = bound(...[2, 3, 4]);
  var holeArr = [1, , 3];
  var hVal = target(0, ...holeArr);
  console.log('9.restSpread:', sum, pSum, maxVal, bVal, hVal);
}
testRestSpread();

// 10. Global store-to-load forwarding & LICM (async-fs PRNG pattern).
var gSeed = 49734321;
function prngStep() {
  gSeed = (gSeed + 0x7ed55d16 + (gSeed << 12)) & 0xffffffff;
  gSeed = (gSeed ^ 0xc761c23c ^ (gSeed >>> 19)) & 0xffffffff;
  return (gSeed >>> 0) / 0x100000000;
}
function testGlobalFwd() {
  var acc = 0;
  for (var i = 0; i < 5000; i++) acc += prngStep() + Math.floor(i * 0.5);
  console.log('10.globalFwd:', gSeed, acc.toFixed(6));
}
testGlobalFwd();

// 11. UTF-8 zero-copy slice (pure-ASCII tail & >=128B UTF-8 slice).
function testUtf8Slice() {
  var bigUtf8 = 'é'.repeat(80) + 'abcdefghijklmnopqrstuvwxyz0123456789'.repeat(8);
  var lenSum = 0, eqCnt = 0;
  for (var i = 0; i < 2000; i++) {
    var s1 = bigUtf8.slice(10, 160);
    var s2 = bigUtf8.slice(80, 220);
    lenSum += s1.length + s2.length;
    if (s2.startsWith('abcdef')) eqCnt++;
  }
  console.log('11.utf8Slice:', lenSum, eqCnt, bigUtf8.slice(78, 84));
}
testUtf8Slice();
