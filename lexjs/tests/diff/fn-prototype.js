// `F.prototype` in hot code: default, assigned, per-instance, redefined, and across collections.
var sink = [];
function churn(n) { for (var i = 0; i < 60; i++) sink[i] = { a: [i, n], s: "xxxxxxxxxxxxxxxx" + i }; }
function get(f) { return f.prototype; }
function make() { return function () {}; }
function tag(f) { var p = get(f); return p === undefined ? "u" : p === null ? "n" : typeof p !== "object" ? p : p.k; }
var out = [];
var A = function () {}; A.prototype.k = "a";
var B = make(), C = make(); B.prototype.k = "b"; C.prototype.k = "c";
var D = function () {}; var dp = { k: "d" }; D.prototype = dp;
for (var r = 0; r < 3000; r++) {
  churn(r);
  if (get(A) !== A.prototype || get(D) !== dp || get(B) === get(C)) { print("identity broke at " + r); break; }
  var s = [tag(A), tag(B), tag(C), tag(D), get(A).constructor === A, get(B).constructor === B, get(C).constructor === C,
           new A() instanceof A, Object.getPrototypeOf(new D()) === get(D)].join();
  if (out[out.length - 1] !== s) out.push(s);
  if (r == 1000) { D.prototype = dp = { k: "d2" }; }
  if (r == 1500) { D.prototype = 7; dp = 7; }
  if (r == 2000) { dp = { k: "d3" }; D.prototype = dp; }
  if (r == 2500) { dp = { k: "d4" }; Object.defineProperty(D, "prototype", { value: dp }); }
}
print(out.join("\n"));
var fresh = [];
for (var i = 0; i < 2000; i++) { var F = make(); var p = get(F); p.k = i; churn(i); if (get(F).k !== i || p.constructor !== F) fresh.push(i); }
print(fresh.slice(0, 5).join() + "|" + fresh.length);
var plain = { prototype: { k: "plain" } };
for (var i = 0; i < 100; i++) var z = tag(i % 2 ? plain : A);
print(z + tag(plain) + tag(A), String(tag(Array)));
