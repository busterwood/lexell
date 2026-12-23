// Closures created in hot code, used as constructors and as plain functions.
function make(i) { var a = i, b = i + 1; return function () { return a + b; }; }
function ctor(i) { var f = function (v) { this.v = v + i; }; return f; }
var s = 0;
for (var i = 0; i < 20000; i++) s += make(i)();
print(s);
var t = [];
for (var i = 0; i < 2000; i++) { var F = ctor(i); if (i % 3 == 0) F.prototype.g = function () { return this.v; };
  var o = new F(1); t.push(o instanceof F ? (o.g ? o.g() : o.v) : "no"); }
print(t.slice(-6).join());
function many(n) { var a = n, b = 1, c = 2, d = 3, e = 4, f = 5, g = 6, h = 7, k = 8;
  return function () { return a + b + c + d + e + f + g + h + k; }; }
var m = 0;
for (var i = 0; i < 20000; i++) m += many(i)();
print(m);
