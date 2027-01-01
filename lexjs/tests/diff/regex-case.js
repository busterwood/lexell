// Ignoring case, with and without u, for every pair of characters a case mapping relates.
// (NEW: letters whose case pair is newer than the Unicode version of one side)
function NEW(i) { return i === 0x19b || i === 0x264 || i === 0x1c89 || i === 0x1c8a || (i >= 0xa7c0 && i < 0xa7f5) || i === 0x390 || i === 0x3b0 || i === 0x1fd3 || i === 0x1fe3 || i === 0xfb05 || i === 0xfb06; }
var L = typeof print === 'function' ? print : console.log;
var RX={};
// every pair of BMP characters related by a case mapping, as literal, class and range, with and without u
var groups = {}, i, c;
for (i = 0; i < 65536; i++) { if ((i >= 0xd800 && i < 0xe000) || NEW(i)) continue; c = String.fromCharCode(i); var l = c.toLowerCase(), u = c.toUpperCase(), ul = u.toLowerCase(), lu = l.toUpperCase(); [l, u, ul, lu].forEach(function (x) { if (x.length === 1 && x !== c) { var k = l.length === 1 ? lu.length === 1 ? lu : l : c; (groups[k] = groups[k] || {})[c] = 1; groups[k][x] = 1; } }); }
var esc = function (c) { return '\\u' + ('0000' + c.charCodeAt(0).toString(16)).slice(-4); };
var hs = 0, n = 0, out = [];
Object.keys(groups).sort().forEach(function (k) { var m = Object.keys(groups[k]).sort(); m.forEach(function (a) { m.forEach(function (b) { if (a === b) return; var r = '';
  ['i', 'iu'].forEach(function (f) { r += +new RegExp('^' + esc(a) + '$', f).test(b); r += +new RegExp('^[' + esc(a) + ']$', f).test(b); r += +new RegExp('^[^' + esc(a) + ']$', f).test(b); r += +new RegExp('^(' + esc(a) + ')\\1$', f).test(a + b); });
  n++; out.push(esc(a) + ' ' + esc(b) + ' ' + r); }); }); });
L(out.join('\n')); L(n);
['\\w', '\\W', '[\\w]', '[^\\W]', '[^\\w]', '\\b.\\b', '[a-z]', '[^a-z]', '[A-Z]', '[k]', '[^\\x00-\\x7f]'].forEach(function (p) { ['', 'i', 'u', 'iu'].forEach(function (f) { var h = []; for (var i = 0; i < 65536; i++) if ((i < 0xd800 || i > 0xdfff) && (RX[p+f]=RX[p+f]||new RegExp('^' + p + '$', f)).test(String.fromCharCode(i)) !== (i < 128 ? new RegExp('^' + p + '$', '').test(String.fromCharCode(i)) : p.indexOf('^') > 0 && p !== '[^\\W]' || p === '\\W')) h.push(i.toString(16)); L(p, f, h.length, h.slice(0, 6).join()); }); });
