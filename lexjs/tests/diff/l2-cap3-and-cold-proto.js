// Regression tests for L2 cold-IC prototype loads and cap3->slot>=3 watchpoint soundness:
// 1. Cold (st==0) [].unshift / {}.toString inside an L2-recompiled function after an earlier deopt
//    must not miscompile to undefined when L2FrontHeap didn't snapshot Array.prototype/Object.prototype.
// 2. Tier-1 OP_ST_ELEM string-key megaTrans transition of a cap3 `{}` object to slot >= 3 must mark
//    SFLAG_HAS_CAP3 and fire WP_KIND_CAP7 (both before and after L2 compiles a cap7 reader).
// 3. Tier-1 OP_ST_ELEM megaTrans transition of a cap7 object onto overflow slot >= 7 must update
//    schemaSlotReps so L2 does not assume stale SREP_I32 on overflow slots.
// 4. Object.freeze / Object.defineProperty on a >=4-prop cap3 object must mark SFLAG_HAS_CAP3 on
//    the resulting integrity/attribute schema and fire WP_KIND_CAP7.

(function testColdArrayProtoAfterDeopt() {
  function exprLike(flag, a, b, arr) {
    // First compile sees int `a`, then deopts on object `a` so f.l2Deopts >= 1
    var x = a.v;
    if (flag) {
      // Cold branch (st == 0) during first L2 compile & recompile
      [].unshift.apply(arr, [b]);
      return ({}).toString.call(arr) + ":" + arr.join(",");
    }
    return x;
  }
  var o1 = { v: 1 };
  var o2 = { w: 2, v: 3 };
  var sum = 0;
  for (var i = 0; i < 6000; i++) sum += exprLike(false, o1, 0, null);
  // Trigger 1st deopt on `a.v` shape change
  sum += exprLike(false, o2, 0, null);
  for (var i = 0; i < 6000; i++) sum += exprLike(false, i & 1 ? o1 : o2, 0, null);
  // Now enter previously-cold `[].unshift` / `{}.toString` branch in L2!
  var a = [2, 3];
  var r = exprLike(true, o1, 1, a);
  print("coldProto:", sum, r);
})();

(function testCap3MegaTransWatchpoint() {
  function fillDefaults(target, defs) {
    for (var k in defs) {
      if (Object.prototype.hasOwnProperty.call(defs, k)) {
        target[k] = defs[k];
      }
    }
    return target;
  }

  function readOpts(o) {
    // Slots 3..6 are cap7-inline on cap7 objects, overflow on cap3 objects.
    return [o.cache, o.eval, o.ie8, o.keep_fnames, o.properties, o.reserved.join("|"), o.toplevel].join(",");
  }

  // 1. Create cap7 literal template with 7 props & warm fillDefaults/megaTrans + readOpts L2!
  var defs = {
    cache: false,
    eval: false,
    ie8: false,
    keep_fnames: true,
    properties: false,
    reserved: ["arguments", "eval"],
    toplevel: true
  };
  var cap7Warm = {
    cache: false,
    eval: false,
    ie8: false,
    keep_fnames: true,
    properties: false,
    reserved: ["arguments", "eval"],
    toplevel: true
  };

  // Warm fillDefaults so OP_ST_ELEM uses Tier-1 emitStElemStrFastHelper + megaTrans
  for (var i = 0; i < 3000; i++) {
    fillDefaults({ a: 1, b: 2, c: 3, d: 4 }, { a: 1, b: 2, c: 3, d: 4 });
  }
  // Warm readOpts on cap7 objects so L2 elides L2_CHECK_CAP7 with WP_KIND_CAP7!
  var lastCap7 = "";
  for (var i = 0; i < 8000; i++) {
    lastCap7 = readOpts(cap7Warm);
  }

  // 2. Now create a cap3 `{}` and transition it through the EXACT same 7 keys via megaTrans!
  var cap3Obj = fillDefaults({}, defs);
  // Must fire WP_KIND_CAP7 (if readOpts already compiled) AND mark SFLAG_HAS_CAP3!
  var rCap3 = readOpts(cap3Obj);
  // Re-warm readOpts after invalidation to verify recompile also respects SFLAG_HAS_CAP3!
  var rCap3Hot = "";
  for (var i = 0; i < 8000; i++) {
    rCap3Hot = readOpts(i & 1 ? cap3Obj : cap7Warm);
  }
  print("cap3MegaTrans:", lastCap7 === rCap3, rCap3 === rCap3Hot, rCap3);
})();

(function testCap7OverflowMegaTransSlotRep() {
  function fillDyn(dst, keys, vals) {
    for (var i = 0; i < keys.length; i++) dst[keys[i]] = vals[i];
    return dst;
  }
  var keys = ["k0", "k1", "k2", "k3", "k4", "k5", "k6", "k7", "k8"];
  var intVals = [0, 1, 2, 3, 4, 5, 6, 7, 8];
  var strVals = [0, 1, 2, 3, 4, 5, 6, 7, "eight"];
  for (var i = 0; i < 3000; i++) {
    fillDyn({ k0: 0, k1: 1, k2: 2, k3: 3 }, keys, intVals);
  }
  var oInt = fillDyn({ k0: 0, k1: 1, k2: 2, k3: 3 }, keys, intVals);
  function readK8(o) { return o.k8 + "!"; }
  var r1 = "";
  for (var i = 0; i < 8000; i++) r1 = readK8(oInt);
  // Transition a cap7 object onto overflow slot 8 with a string via megaTrans!
  var oStr = fillDyn({ k0: 0, k1: 1, k2: 2, k3: 3 }, keys, strVals);
  var r2 = readK8(oStr);
  print("cap7OvRep:", r1, r2);
})();

(function testCap3FreezeIntegrity() {
  function makeCap3(x) {
    var o = {};
    o.p0 = 1; o.p1 = 2; o.p2 = 3; o.p3 = x; o.p4 = x + 10;
    return Object.freeze(o);
  }
  function makeCap7(x) {
    var o = { p0: 1, p1: 2, p2: 3, p3: x, p4: x + 10 };
    return Object.freeze(o);
  }
  function sumFrozen(o) { return o.p0 + o.p1 + o.p2 + o.p3 + o.p4; }
  var f7 = makeCap7(5);
  var s7 = 0;
  for (var i = 0; i < 8000; i++) s7 = sumFrozen(f7);
  var f3 = makeCap3(5);
  var s3 = sumFrozen(f3);
  var s3Hot = 0;
  for (var i = 0; i < 8000; i++) s3Hot = sumFrozen(i & 1 ? f3 : f7);
  print("cap3Freeze:", s7, s3, s3Hot);
})();
