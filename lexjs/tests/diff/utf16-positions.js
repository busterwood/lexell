// Positions in long strings that are not ASCII: every operation against a plain array of units.
var L = typeof print === 'function' ? print : console.log;
var seed = 7; function R(n) { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return (seed >> 8) % n; }
var bits = ['a', 'b', 'hello ', 'é', '好', '👍', '\ud800', '\udc00', 'z1', 'x'.repeat(40)];
function make(n) { var r = []; for (var i = 0; i < n; i++) r.push(bits[R(bits.length)]); return r.join(''); }
var bad = 0, sum = 0;
[500, 1500, 9000, 60000].forEach(function (n) {
  for (var rep = 0; rep < 3; rep++) {
    var s = make(n), u = []; for (var i = 0; i < s.length; i++) u.push(s.charCodeAt(i));
    var other = make(n >> 1);
    for (var k = 0; k < 1500; k++) {
      var a = k % 9 ? R(s.length) : (R(1 + (s.length >> 10)) << 10) + R(3), b = Math.min(s.length, a + R(k % 7 ? 9 : 3000));
      if (s.charCodeAt(a) !== u[a] && a < s.length) bad++;
      if (k % 50 === 0) sum += other.charCodeAt(R(other.length));
      var t = s.slice(a, b); if (t.length !== Math.max(0, b - a)) bad++;
      for (var q = 0; q < t.length; q += 1 + (t.length >> 3)) if (t.charCodeAt(q) !== u[a + q]) bad++;
      if (a < s.length && s.at(a).charCodeAt(0) !== u[a]) bad++;
      if (k % 20 === 0) { var f = s.indexOf('z1', a); if (f >= 0 && (f < a || u[f] !== 122 || u[f + 1] !== 49)) bad++; sum += f; }
    }
    var re = /z1/g, m, c = 0, w = 0; while ((m = re.exec(s)) && c < 400) { c++; w = (w * 31 + m.index + re.lastIndex) | 0; if (u[m.index] !== 122) bad++; }
    s.replace(/hello/g, function (x, at) { w = (w + at) | 0; if (u[at] !== 104) bad++; return x; });
    sum += w + c; L(s.length, bad, sum);
  }
});
