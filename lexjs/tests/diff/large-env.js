// Closures capturing more variables than fit in an environment cell, across GC.
function make(k) {
    var a = k, b = k + 1, c = k + 2, d = k + 3, e = k + 4, f = k + 5, g = k + 6,
        h = k + 7, i = k + 8, j = k + 9, l = "s" + k, m = { v: k }, n, o = [k, k];
    function sum() { return a + b + c + d + e + f + g + h + i + j + l.length + m.v + o[1] + (n === undefined ? 1 : n); }
    function bump(x) { g += x; j += x; m = { v: m.v + x }; n = x; return sum(); }
    return { sum: sum, bump: bump };
}
function deep(p) {
    var a0 = p, a1 = p, a2 = p, a3 = p, a4 = p, a5 = p, a6 = p, a7 = p, a8 = p, a9 = p,
        b0 = p, b1 = p, b2 = p, b3 = p, b4 = p, b5 = p, b6 = p, b7 = p, b8 = p, b9 = p,
        c0 = p, c1 = p, c2 = p, c3 = p, c4 = p, c5 = p, c6 = p, c7 = p, c8 = p, c9 = p;
    return function () {
        return a0 + a1 + a2 + a3 + a4 + a5 + a6 + a7 + a8 + a9 + b0 + b1 + b2 + b3 + b4 +
               b5 + b6 + b7 + b8 + b9 + c0 + c1 + c2 + c3 + c4 + c5 + c6 + c7 + c8 + c9;
    };
}
var kept = [], total = 0;
for (var k = 0; k < 60000; k++) {
    var t = make(k);
    total += t.bump(1) % 1000;
    if (k % 997 === 0) kept.push(t, deep(k));
}
print(total);
var s = "";
for (var i = 0; i < kept.length; i += 2) s += kept[i].bump(2) + ":" + kept[i + 1]() + " ";
print(s);
