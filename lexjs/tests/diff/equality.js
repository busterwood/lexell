// ==, !=, === and !== across numbers, specials, strings and objects, as values
// and as branch conditions, after the sites have warmed up on other types.
var obj = {}, obj2 = {}, one = { valueOf: function () { return 1; } };
var v = [0, -0, 1, 1.0, 1.5, -1, 2147483647, 2147483648, 0.1 + 0.2, 0.3, NaN, Infinity, -Infinity,
         null, undefined, true, false, "", "0", "1", "1.5", "abc", "abcdefghij", "abc" + "defghij", obj, obj2, one];
function val(a, b) { return (a == b ? 1 : 0) + "" + (a != b ? 1 : 0) + (a === b ? 1 : 0) + (a !== b ? 1 : 0); }
function stored(a, b) { var e = a == b, n = a != b, s = a === b, t = a !== b; return [e, n, s, t].join(""); }
function branch(a, b) {
    var r = 0;
    if (a == b) r += 1;
    if (a != b) r += 2;
    if (a === b) r += 4;
    if (a !== b) r += 8;
    return r;
}
function loopWhile(a, b) { var i = 0; while (a == b && i < 3) i++; var j = 0; while (a != b && j < 3) j++; return i * 10 + j; }
var out = "";
for (var round = 0; round < 3; round++) {
    out = "";
    for (var i = 0; i < v.length; i++) {
        for (var j = 0; j < v.length; j++) {
            out += val(v[i], v[j]) + stored(v[i], v[j]) + branch(v[i], v[j]) + loopWhile(v[i], v[j]) + ",";
        }
        out += "\n";
    }
}
print(out);
