// Strings outside ASCII: one value per text however it was made, UTF-16 indexing, surrogate pairs.
var L = typeof print === 'function' ? print : console.log;
function h(x) { var r = []; for (var i = 0; i < x.length; i++) r.push(x.charCodeAt(i).toString(16)); return r.join(); }
function t(n, f) { var r; try { r = f(); } catch (e) { r = e.name; } L(n, String(r)); }
var c = String.fromCharCode(233), lit = "é", s = "a👍b", hi = "\ud83d", lo = "\udc4d";
t('eq', () => [c === lit, lit.charAt(0) === lit, c + "x" === lit + "x", lit[0] === c, c.length, lit.length]);
t('cat', () => [(c + "日").length, (c + "日").charCodeAt(0), (lit + c) === lit + lit]);
t('key', () => { var o = {}; o[lit] = 1; return [o[c], o[lit.charAt(0)], c in o]; });
t('switch', () => { switch (c) { case "é": return 1; } return 0; });
t('map', () => new Map([[lit, 1]]).get(c));
t('re', () => [/é/.test(c), /[à-ü]/.test(c), /\u00e9/.test(lit), "café é".replace(/é/g, "E"), "日本語".match(/本/).index, "a日b".search(/b/), "ééé".split(/é/).length]);
t('replace', () => ["xéy".replace("é", m => m + m), "xéy".replace(/(é)/, "[$1]"), "abc".replace("b", "é").length, "aéb".replace(/[^a-z]/, "-"), ("a" + c + "b").replace("é", "-")]);
t('index', () => [("caf" + c).indexOf("é"), "café".indexOf(c), "日本日".lastIndexOf("日"), "日本日".lastIndexOf("日", 1), "aba".lastIndexOf("a", -5), "aba".lastIndexOf("")]);
t('json', () => JSON.stringify(c) + JSON.stringify({ [c]: c }) + (JSON.parse('"é"') === c) + JSON.stringify(hi) + JSON.stringify("👍"));
t('uri', () => { var r = []; for (const x of ["%", "%E9", "%C3", "%ED%A0%80", "%2F", "a%20b", "%C3%A9"]) for (const f of [decodeURIComponent, decodeURI]) try { r.push(f(x)); } catch (e) { r.push(e.name); } return r; });
t('encode', () => encodeURIComponent(c) + encodeURIComponent("👍") + escape("é日👍 @/+") + unescape("%u65E5%uD83D%uDC4D%E9"));
t('encode half', () => encodeURIComponent(hi));
t('includes', () => ["café".includes("é"), "café".startsWith("é", 3), "café".endsWith("é"), "é".repeat(3), "é".codePointAt(0)]);
t('at', () => ["café".at(-1) === "é", "é".at(0), "👍".at(-1) === lo, "x".at(3)]);
t('pad', () => ["日本".padStart(5, "é"), "é".padEnd(4, "日本"), "é".padStart(6, "ab👍").length, "abc".padEnd(5) + "|"]);
t('case', () => ["ÀÉ".toLowerCase(), c.toUpperCase() === "É", "straße".toUpperCase(), "ΑΣ ΣΑΣ".toLowerCase(), "ﬁx".toUpperCase(), "İ".toLowerCase().length, "ПРИВЕТ".toLowerCase(), hi.toUpperCase().length, "𐐨".toUpperCase() === "𐐀"]);
t('split', () => ["a,b,c".split(",", 2) + '', "日本語".split(""), "日,本".split(",") + '', "abc".split("", 2) + '', s.split('').map(h).join('|')]);
t('spread', () => [...s].map(h).join('|'));
t('halves', () => h(s[1]) + '|' + h(s[2]) + '|' + h(s[3]) + '|' + s[4] + '|' + h(s.charAt(2)));
t('slice', () => h(s.slice(1, 2)) + '|' + h(s.slice(2, 3)) + '|' + h(s.slice(0, 2)) + '|' + h(s.slice(2)) + '|' + h("👍👍".slice(1, 3)) + '|' + h(s.slice(2, 2)));
t('join', () => [(s[1] + s[2]) === s.slice(1, 3), hi + lo === "👍", String.fromCharCode(0xd83d, 0xdc4d) === "👍", ("xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" + hi) + (lo + "yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy") === "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx👍yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy"]);
t('find half', () => [s.indexOf(lo), s.indexOf(hi), s.lastIndexOf("b"), s.substring(2, 4).length]);
t('order', () => [["\uffff", "👍"].sort()[0] === "👍", ["é", "z", c, "a"].sort().join(""), c > "z"]);
t('binary', () => { var b = ""; for (var i = 0; i < 256; i++) b += String.fromCharCode(i); var n = 0; for (i = 0; i < 256; i++) n += b.charCodeAt(i) == i; return n + ',' + b.length; });
t('hot index', () => { var s = "é日👍abc", n = 0; function f(s, i) { return s[i] + s.charAt(i) + s.charCodeAt(i); } for (var i = 0; i < 20000; i++) n += f(s, i % 7).length; return n; });
t('hot fromCharCode', () => { var n = 0; function f(c) { return String.fromCharCode(c); } for (var i = 0; i < 70000; i++) if (f(i).charCodeAt(0) !== (i & 0xFFFF)) n++; return n; });
t('hot add', () => { var n = 0; function f(a, b) { return a + b; } for (var i = 0; i < 20000; i++) { if (f(hi, lo) !== "👍") n++; if (f("é", "日").length !== 2) n++; } return n; });
t('hex esc', () => { var s = "\x00\x03" + "\x02\x24" + "\x01\xF4" + "\x00\x05" + "\x00\x00" + "\x02\x8A" + "\x02\xBB" + "\x00\x00" + "\x00\x8C"; return [s.length, s.charCodeAt(5), s.charCodeAt(11), s.charCodeAt(17), "\xF4" === String.fromCharCode(0xF4), `\xF4\x8A`.length]; });
t('hot sb utf8', () => { function b(arr) { var s = ""; for (var i = 0; i < arr.length; i++) s += String.fromCharCode(arr[i]); return s; } var a = []; for (var i = 0; i < 300; i++) a.push(i & 255); var s; for (var k = 0; k < 200; k++) s = b(a); var ok = s.length === 300; for (var i = 0; i < 300; i++) if (s.charCodeAt(i) !== (i & 255)) ok = false; function c3(x, y, z) { return x + y + z; } var p; for (var k = 0; k < 500; k++) p = c3("x", hi, lo); return [ok, p === "x👍", p.length]; });
t('long', () => { var s = ""; for (var i = 0; i < 5000; i++) s += String.fromCharCode(200 + i % 3000); var h = 0; for (i = s.length - 1; i >= 0; i--) h = (h * 31 + s.charCodeAt(i)) | 0; return h + ',' + s.length + ',' + s.slice(100, 105); });
t('sort', () => [[3, undefined, 1, , 2].sort().length, JSON.stringify([3, undefined, 1, , 2].sort()), JSON.stringify([3, undefined, 1].sort((a, b) => b - a)), [10, 9, 1].sort() + '', ["b", , "a"].sort() + '']);
t('sort long', () => { var a = []; for (var i = 0; i < 40; i++) a.push(i % 5 ? "é" + (i * 7 % 40) : undefined); a.sort(); return a.slice(0, 5) + '|' + a.slice(-9); });
