// Empty arrays filled by push: the first push and `new Array()` stay in
// compiled code, including across collections and for old arrays.
function fill(a, k) {
    a.push(k);
    var n = a.length;
    a.push("s" + k);
    a.push({ k: k });
    a.push(k + 1);
    a.push(k + 2);
    return n;
}
function one(x) { var a = new Array(); var r = a.push(x); return a.length + ":" + r + ":" + a[0] + ":" + a[1] + ":" + JSON.stringify(a); }
function lit(x) { var a = []; a.push(x); return a; }
var kept = [], old = [], total = 0, out = "";
for (var i = 0; i < 2000; i++) old.push([]);
for (var k = 0; k < 120000; k++) {
    var a = new Array(), b = [];
    total += fill(a, k) + fill(b, k) + a.length + b.length;
    total += a[2].k + b[1].length + lit({ v: k })[0].v + lit("x" + k)[0].length;
    if (k % 991 === 0) kept.push(a, lit([k]));
    if (k % 60 === 0 && k / 60 < 2000) old[k / 60].push({ late: k }, k);
}
print(total);
print(one(1), one("a"), one(undefined), one(null));
for (var j = 0; j < kept.length; j += 2) out += kept[j][1] + kept[j][2].k + "," + kept[j + 1][0][0] + " ";
print(out);
var sum = 0;
for (var m = 0; m < 2000; m++) sum += old[m][0].late + old[m].length;
print(sum);
var p = new Array();
print(p.length, p[0], String(p), Array.isArray(p), p instanceof Array, Object.keys(p).length);
p.push(1); print(p.length, String(p));
var holes = new Array(3); holes.push(4); print(holes.length, String(holes), 0 in holes, 3 in holes);
var big = new Array(70000); big.push(1); print(big.length, big[70000], big[0]);
var e = []; e.length = 2; e.push(9); print(e.length, String(e));
var R = Array; print(new R().length, new R(2).length);
