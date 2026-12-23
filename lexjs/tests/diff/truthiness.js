// Truthiness of every kind of value through `if`, `!`, `&&`, `||`, `?:` and loops.
var longStr = "abcdefghij", cat = longStr + longStr, uni = "héllo wörld again";
var v = [0, -0, 1, -1, 1.5, -2.5, NaN, Infinity, null, undefined, true, false, "", "a", "0", "false",
         "abcdef", "abcdefg", longStr, cat, cat.slice(3, 3), cat.slice(2, 12), "é", uni,
         "é".replace("é", ""), uni.replace(uni, ""), uni.substring(2, 2), "".toUpperCase(), {}, [], function () {}, "x".repeat(0), "xy".repeat(9)];
function test(x) {
    var r = "";
    if (x) r += "T"; else r += "F";
    r += !x ? "n" : "y";
    r += (x && "and") === "and" ? "1" : "0";
    r += (x || "or") === "or" ? "1" : "0";
    var i = 0; while (x && i < 2) i++;
    r += i;
    var j = 0; do { j++; } while (!x && j < 3);
    r += j + (!!x);
    return r;
}
var out = "";
for (var round = 0; round < 60; round++) {
    out = "";
    for (var k = 0; k < v.length; k++) out += k + ":" + test(v[k]) + " ";
}
print(out);
