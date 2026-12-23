// Differential test: run under node and lexjs (with and without --no-jit) and compare.
var sink = [];
function churn() { for (var i = 0; i < 40; i++) sink[i] = { a: [i, i + 1], s: "padpadpadpad" + i }; }
function Num(v) { this.v = v; this.tag = { n: v }; }
Num.prototype.valueOf = function () { churn(); return this.tag.n; };
function Str(s) { this.s = s; }
Str.prototype.toString = function () { churn(); return this.s; };

function ops(a, b) {
  var keep1 = { k: "keep-one-" + 1 }, keep2 = [1, 2, 3];
  var out = [a + b, a - b, a * b, a / b, a % b, a < b, a <= b, a > b, a >= b,
             a == 3, a != 3, 3 == a, a & b, a | b, a ^ b, a << b, a >> b, a >>> b, -a, ~a, a ** 2];
  var branches = 0;
  if (a < b) branches += 1;
  if (a <= b) branches += 2;
  if (a > b) branches += 4;
  if (a >= b) branches += 8;
  if (a == 3) branches += 16;
  if (a != 3) branches += 32;
  if (a < 4) branches += 64;
  out.push(branches, keep1.k, keep2.join(""));
  return out.join();
}
var seen = {};
for (var r = 0; r < 300; r++) { var s = ops(new Num(r % 7), new Num(3)); seen[r % 7 + ":" + s] = 1; }
print(Object.keys(seen).sort().join("|"));

function strops(a, b) { return [a + b, a < b, a > b, a <= b, a >= b, a == "m", "x" + a, a + 1].join(); }
for (var r = 0; r < 300; r++) var s2 = strops(new Str("m" + (r % 3)), new Str("m1"));
print(s2 + " / " + strops(new Str("m"), new Str("n")));

// conversion order follows the source, also for > and >=
var log = "";
function P(n, v) { return { valueOf: function () { log += n; return v; } }; }
function order(x, y) { log = ""; var t = [x < y, x > y, x <= y, x >= y, x - y, x * y, x + y, x & y]; if (x > y) t.push(1); if (x >= y) t.push(2); return log + " " + t.join(); }
var x = P("x", 1), y = P("y", 2);
for (var r = 0; r < 200; r++) var o = order(x, y);
print(o);

// increments are numeric
function inc(o) { var a = o; a++; var b = o; b--; var c = o; ++c; return a + "," + b + "," + c; }
for (var r = 0; r < 200; r++) var i1 = inc(new Num(5)), i2 = inc("5"), i3 = inc({}), i4 = inc([7]);
print([i1, i2, i3, i4].join(" "));
function loopInc(start, end) { var n = 0; for (var i = start; i < end; i++) n++; return n; }
for (var r = 0; r < 100; r++) var li = loopInc(new Num(2), 40) + loopInc(0, new Num(20));
print(li);

// built-ins that coerce their arguments
function nat(a) { return [Math.max(a, 1), Math.min(a, 100), Math.abs(a), Math.floor(a), Math.sqrt(a), Math.pow(a, 2),
  Number(a), parseInt(a), parseFloat(a), isNaN(a), "abcdefgh".charAt(a), "abcdefgh".slice(a), [1,2,3,4,5,6,7].slice(a)].join(); }
for (var r = 0; r < 300; r++) var n1 = nat(new Num(4));
print(n1);
function cont(o) { var a = [o]; a.push(o); return [a.indexOf(o), a.includes(o), a.length].join(); }
for (var r = 0; r < 100; r++) var c1 = cont(new Num(1));
print(c1);

// exceptions thrown by a conversion reach the nearest handler
var bad = { valueOf: function () { throw new Error("boom"); } };
var badS = { toString: function () { throw new Error("bang"); } };
var cases = [
  function () { return bad + 1; }, function () { return bad - 1; }, function () { return 1 * bad; },
  function () { return bad / 2; }, function () { return bad % 2; }, function () { return bad < 2; },
  function () { return bad <= 2; }, function () { return bad > 2; }, function () { return bad >= 2; },
  function () { return bad == 2; }, function () { return bad & 1; }, function () { return 1 | bad; },
  function () { return bad ^ 1; }, function () { return bad << 1; }, function () { return bad >> 1; },
  function () { return bad >>> 1; }, function () { return -bad; }, function () { return ~bad; },
  function () { var v = bad; v++; return v; }, function () { var v = bad; v--; return v; },
  function () { if (bad < 1) return 1; return 2; }, function () { if (bad == 1) return 1; return 2; },
  function () { var i = 0; for (; i < bad; i++) {} return i; },
  function () { return "" + badS; }, function () { return badS < "a"; }, function () { return Math.max(bad, 1); }
];
function local(k) { var r = "none", f = cases[k]; try { r = "got " + f(); } catch (e) { r = e.message; } return r; }
function inline1() { try { return bad - 1; } catch (e) { return "c1 " + e.message; } }
function inline2() { try { var z = bad < 1; return "no " + z; } catch (e) { return "c2 " + e.message; } }
function thrower() { var v = bad * 2; return "not reached " + v; }
function outer() { try { return thrower(); } catch (e) { return "outer " + e.message; } }
var res = [];
for (var r = 0; r < 100; r++) {
  res = [];
  for (var k = 0; k < cases.length; k++) res.push(local(k));
  res.push(inline1(), inline2(), outer());
}
print(res.join(";"));

var d = new Date(86400000);
function dates(d) { return [d - 1, d * 1, d < 2, d > 2, d == 86400000, typeof (d + 1), +d].join(); }
for (var r = 0; r < 100; r++) var dd = dates(d);
print(dd);

// unary plus is ToNumber
function plus(a) { return [typeof +a, 1 / +a, +a + 1].join(); }
var pv = ["5", "", "abc", " 12 ", -0, 0, 2.5, null, undefined, true, [], [7], {}, new Num(9), "0x10", new Date(8)];
for (var r = 0; r < 100; r++) var ps = pv.map(plus);
print(ps.join(";"));
