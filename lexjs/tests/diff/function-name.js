// A function's own `name` and `length` in compiled code, by dot and by index.
function bar(a, b) {} var o = { m() {} }; class K { s() {} static t() {} }
var made = new Function("return function Inner(x) { this.name = x }")();
function dot(f) { return f.name } function idx(f, k) { return f[k] }
var list = [bar, o.m, K, new K().s, K.t, made, function () {}];
for (var i = 0; i < 3000; i++) { dot(list[i % list.length]); idx(list[i % list.length], i & 1 ? "name" : "length") }
print(list.map(dot).join()); print(list.map(f => idx(f, "name")).join()); print(list.map(f => idx(f, "length")).join());
print(bar.hasOwnProperty("name"), "name" in bar);
