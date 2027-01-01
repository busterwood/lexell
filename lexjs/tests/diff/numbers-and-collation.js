// Number to text and back for random bit patterns, and localeCompare on ASCII strings.
var seed = 99; function R() { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return seed >>> 8; }
var f = new Float64Array(1), u = new Uint32Array(f.buffer), h = 0, bad = 0;
function add(s) { for (var i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) | 0; }
function num(x) { var s = String(x); add(s); if (Number(s) !== x) bad++; if (JSON.stringify(x) !== s) bad++; }
for (var i = 0; i < 60000; i++) { u[0] = R() ^ (R() << 12); u[1] = R() ^ (R() << 12); if (isFinite(f[0])) num(f[0]); }
for (i = 0; i < 20000; i++) { u[0] = R() ^ (R() << 12); u[1] = (R() & 0xfffff) >> (i % 20); num(f[0]); num(R() / 1000); num(R() * 1e13); }
for (i = -330; i < 309; i++) { num(Number('1e' + i)); num(Number('9.5e' + i)); num(Number('1.7976931348623157e' + i)); }
print(h, bad, 5e-324, 2.2250738585072014e-308, 1.7976931348623157e308, 1e21, 1e-7, 123456789012345680000, [NaN, -Infinity] + '');
var cs = []; for (i = 0; i < 400; i++) { var s = ''; for (var k = R() % 6; k > 0; k--) s += String.fromCharCode(R() % 3 ? 32 + R() % 95 : 97 + (R() % 2) * -32 + R() % 3); cs.push(s); }
var sum = 0; for (i = 0; i < 400; i++) for (k = 0; k < 400; k++) sum = (sum * 3 + cs[i].localeCompare(cs[k])) | 0;
print(sum, cs.sort(function (a, b) { return a.localeCompare(b); }).join('\n'));
print('a\tb'.localeCompare('ab'), 'a'.localeCompare('é'), 'b'.localeCompare('é'), 'a'.localeCompare(), 'x'.localeCompare('undefined'));
