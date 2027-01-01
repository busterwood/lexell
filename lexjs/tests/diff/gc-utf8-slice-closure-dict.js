// Regression tests for four GC / string-cache invariants:
//   1) Zero-copy UTF-8 HSTR_SLICE must mark HSTR_FLAT_CACHED & HSTR_MARKED so GC_SWEEP_STR
//      clears hstrFlat and never poisons later UTF-8 strings with stale UTF-16 lengths.
//   2) cap7 objects converted to SCHEMA_DICT must scrub inline[3..6] so GC never scans stale slots.
//   3) Single-capture closures holding TAG_HSTR / TAG_BIGINT in inline[0] must be traced by x64 GC.
//   4) Recycled freeRopeBuf slots entering jitRopePool must scrub stale heapStrs[].flags.
var L = typeof print === 'function' ? print : console.log;

function forceMajorGc(rounds) {
  for (var r = 0; r < rounds; r++) {
    // Trigger Major GC + GC_SWEEP_STR deterministically via ArrayBuffer + minor-GC pressure (fast in all modes)
    var bufs = [];
    for (var b = 0; b < 6; b++) bufs.push(new ArrayBuffer(8 * 1024 * 1024));
    bufs = null;
    var arr = [];
    for (var i = 0; i < 40000; i++) arr.push({ a: i, b: i + 1, c: i + 2, d: i + 3 });
    arr = null;
  }
}

// 1. Zero-copy UTF-8 slice (>= 128B) swept and reused by shorter UTF-8 strings
(function testUtf8SliceReuse() {
  var base = 'prefix—didn’t—' + 'abcdefghij'.repeat(60) + '—tail’end';
  var bad = 0;
  for (var round = 0; round < 3; round++) {
    var tmp = [];
    for (var i = 0; i < 12000; i++) {
      var off = i % 200;
      var sl = base.slice(off);
      if (sl.length !== base.length - off) bad++;
      tmp.push(sl);
    }
    tmp = null;
    forceMajorGc(3);
    for (var k = 0; k < 12000; k++) {
      var shortU = 'comment didn’t exist #' + k;
      var expected = 22 + String(k).length;
      if (shortU.length !== expected) bad++;
      var m = /^(comment didn’t exist #\d+)/.exec(shortU);
      if (!m || m[0].length !== expected) bad++;
    }
  }
  L('utf8-slice-reuse:', bad);
})();

// 2. cap7 objects (L2_NEW_OBJ with 4..6 props) converted to SCHEMA_DICT via delete under GC
(function testCap7ConvertToDict() {
  function makeCap7(x) {
    return { a: x, b: x + 1, c: x + 2, d: x + 3, e: 's' + x };
  }
  var kept = [];
  for (var i = 0; i < 16000; i++) {
    var o = makeCap7(i);
    if ((i & 7) === 0) {
      delete o.b;
      kept.push(o);
    }
  }
  forceMajorGc(2);
  var sum = 0;
  for (var j = 0; j < kept.length; j++) {
    sum += kept[j].a + kept[j].c + kept[j].d + kept[j].e.length;
  }
  L('cap7-dict:', kept.length, sum);
})();

// 3. Single-capture closures holding TAG_HSTR ropes directly in inline[0] across Major GC
(function testSingleCaptureClosureHstr() {
  function makeGetter(s) {
    return function () { return s; };
  }
  var fns = [];
  for (var i = 0; i < 200; i++) {
    var r = 'head_' + i + '_mid_' + (i * 7) + '_tail_' + 'z'.repeat(40);
    fns.push(makeGetter(r));
  }
  forceMajorGc(4);
  for (var j = 0; j < 20000; j++) {
    var s = 'overwrite_' + j + '_' + 'q'.repeat(20);
    if (s.length < 10) L('impossible');
  }
  var ok = 0;
  for (var k = 0; k < fns.length; k++) {
    var exp = 'head_' + k + '_mid_' + (k * 7) + '_tail_' + 'z'.repeat(40);
    if (fns[k]() === exp) ok++;
  }
  L('closure-hstr:', ok, fns.length);
})();
