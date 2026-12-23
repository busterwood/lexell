// Call arguments must be seen by the function pre-scan (arguments, closures, eval).
function g() { return Array.prototype.join.call(arguments, "-"); }
function a1() { return g.apply(this, arguments); }
print(a1(1, 2, 3));
function a2() { var s = 0; [1, 2, 3].forEach(function (x) { s += x; }); return s; }
print(a2());
function a3() { var t = 10; return [1, 2].map(x => x + t).join(); }
print(a3());
function a4() { var k = 5; return Math.max(1, (function () { return k; })()); }
print(a4());
function a5() { var q = 7; return String(eval("q + 1")); }
print(a5());
var Class = { create: function () { return function () { this.initialize.apply(this, arguments); }; } };
var Vec = Class.create();
Vec.prototype = { initialize: function (x, y) { this.x = x; this.y = y; } };
var v = new Vec(1, 2); print(v.x + " " + v.y);
function a6() { var o = { m(x) { var inner = x; return inner; }, "n"(y) { return y; }, [1 + 1](z) { return z; } }; var inner = 3; return o.m(1) + o.n(2) + o[2](3) + inner; }
print(a6());
function a7(n) { var acc = []; if (n) { acc.push(n); } while (n-- > 0) { acc.push(function () { return n; }); } return acc.length + ":" + acc[1](); }
print(a7(2));
