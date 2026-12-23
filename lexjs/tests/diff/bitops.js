// Bit operators on every kind of operand, hot in both tiers.
var vals = [0, 1, -1, 5, 2147483647, -2147483648, 2147483648, 4294967295, 4294967296, 1e15, -1e15, 9223372036854775807,
  9223372036854776000, -9223372036854776000, 1e19, -1e19, 1e300, 0.5, -0.5, 3.9, -3.9, NaN, Infinity, -Infinity,
  true, false, null, undefined, "7", "-3", "x", "", [5], {}, { valueOf: function () { return 6; } }];
function ops(a, b) { return [a & b, a | b, a ^ b, a << b, a >> b, a >>> b, ~a].join(); }
function imm(a) { return [a & 255, a | 0, a ^ 7, a << 2, a >> 3, a >>> 0, a & -1].join(); }
var out = [];
for (var r = 0; r < 30; r++) {
  out = [];
  for (var i = 0; i < vals.length; i++) {
    out.push(imm(vals[i]));
    for (var j = 0; j < vals.length; j++) out.push(ops(vals[i], vals[j]));
  }
}
var h = 0, all = out.join(";");
for (var k = 0; k < all.length; k++) h = (h * 31 + all.charCodeAt(k)) % 1000003;
print(all.length + " " + h);
for (var k = 0; k < out.length; k += 97) print(out[k]);
// A zero immediate must still truncate to 32 bits.
function zero(a) { return [a | 0, a >>> 0, a << 0, a >> 0, a ^ 0, a & 0].join(); }
var big = [1e15, -1e15, 4294967297.5, -4294967297.5, 1e18, -3.9];
for (var r = 0; r < 200; r++) var z = big.map(zero);
print(z.join(";"));
