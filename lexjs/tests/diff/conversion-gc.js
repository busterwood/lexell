// Conversions that allocate and collect while the caller holds live values.
var sink = [];
function churn(n) { for (var i = 0; i < 200; i++) sink[i] = { a: [i, n], s: "xxxxxxxxxxxxxxxx" + i }; }
function V(n) { this.box = { n: n }; }
V.prototype.valueOf = function () { churn(this.box.n); return this.box.n; };
function run(k) {
  var a = { id: "a" + k }, b = [k, k + 1], c = "c" + k, d = { d: { e: k } };
  var x = new V(k), y = new V(k + 1);
  var r = (x + y) + (x * y) + (x - y) + (x & y) + (x | y) + (x << 1) + (-x) + (~y) + (+x) + Math.max(x, y);
  if (x < y) r += 1;
  if (x >= y) r += 1000000;
  if (x == k) r += 2;
  var z = new V(k); z++;
  return [r, z, a.id, b.join(""), c, d.d.e, x.box.n, y.box.n].join();
}
var out = [], total = 0;
for (var k = 0; k < 600; k++) { var s = run(k); total += s.length; if (k % 97 == 0) out.push(s); }
print(total + " " + out.join(";"));
