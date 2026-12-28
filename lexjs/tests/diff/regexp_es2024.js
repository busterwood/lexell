// Differential test for ES2018-ES2024 RegExp features against Node.js

function expectThrows(name, fn, errType) {
  try {
    fn();
    print(name + ": NO_THROW");
  } catch (e) {
    var s = String(e);
    var ok = s.indexOf(errType) === 0 || (e && e.name === errType);
    print(name + ": " + (ok ? errType : "WRONG(" + s + ")"));
  }
}

// 1. Flags parsing, validation, canonical order, getters
var rAll = new RegExp("abc", "yuismgd");
print("flags:", rAll.flags, rAll.dotAll, rAll.sticky, rAll.unicode, rAll.hasIndices, rAll.global, rAll.ignoreCase, rAll.multiline);
var rNone = /abc/;
print("none:", rNone.flags, rNone.dotAll, rNone.sticky, rNone.unicode, rNone.hasIndices);
expectThrows("badFlag", function() { new RegExp("a", "x"); }, "SyntaxError");
expectThrows("dupFlag", function() { new RegExp("a", "gg"); }, "SyntaxError");
expectThrows("dupFlag2", function() { new RegExp("a", "sds"); }, "SyntaxError");

// 2. /s (dotAll)
print("dotNoS:", /a.b/.test("a\nb"), /a.b/.test("a\rb"));
print("dotS:", /a.b/s.test("a\nb"), /a.b/s.test("a\rb"), /a.b/s.exec("a\nb")[0].length);

// 3. /y (sticky) with exec, test, match, replace
var ry = /\d+/y;
print("y0:", ry.exec("12 34")[0], ry.lastIndex);
print("y1:", ry.exec("12 34"), ry.lastIndex);
ry.lastIndex = 3;
print("y2:", ry.exec("12 34")[0], ry.lastIndex);
ry.lastIndex = 0;
print("ytest:", ry.test("12 34"), ry.lastIndex, ry.test("12 34"), ry.lastIndex);
var rym = /[a-z]+/y;
rym.lastIndex = 2;
print("ymatch:", "12abc34".match(rym)[0], rym.lastIndex);
print("ymatchFail:", "12abc34".match(rym), rym.lastIndex);
var ryg = /\w+/gy;
print("ygmatch:", "ab cd".match(ryg).join(","));
var ryrep = /foo/y;
ryrep.lastIndex = 3;
print("yrep:", "barfoobar".replace(ryrep, "BAZ"), ryrep.lastIndex);

// 4. Lookbehind (?<=...) and (?<!...)
print("lb1:", /(?<=\$)\d+/.exec("price: $42 and 99")[0]);
print("lb2:", /(?<!\$)\d+/.exec("$42 99")[0]);
print("lb3:", "a1 b2 a3".replace(/(?<=a)\d/g, "X"));
print("lb4:", "foo_bar baz_bar".replace(/(?<!foo_)bar/g, "Q"));

// 5. Named capture groups (?<name>...) & \k<name> & .groups
var rDate = /(?<year>\d{4})-(?<month>\d{2})-(?<day>\d{2})/;
var md = rDate.exec("Date: 2026-12-28!");
print("named:", md[0], md.index, md.groups.year, md.groups.month, md.groups.day, Object.getPrototypeOf(md.groups) === null);
var rOpt = /(?<a>x)|(?<b>y)/;
var mo = rOpt.exec("y");
print("namedOpt:", mo.groups.a, mo.groups.b);
var rBack = /(?<word>\w+)-\k<word>/;
print("namedBack:", rBack.test("go-go"), rBack.test("go-no"));

// 6. /d (hasIndices) & match.indices & match.indices.groups
var rd = /(?<first>\w+)\s+(?<second>\w+)/d;
var mid = rd.exec("  hello   world  ");
print("ind:", JSON.stringify(mid.indices), JSON.stringify(mid.indices.groups));
var rdOpt = /(a)|(b)/d;
var mio = rdOpt.exec("b");
print("indOpt:", JSON.stringify(mio.indices), mio.indices.groups);

// 7. /u (unicode), \u{...}, \p{...} / \P{...}
print("u1:", /\u{1F600}/u.test("\uD83D\uDE00"));
print("u2:", /\p{Letter}+/u.exec("123hello456")[0]);
print("u3:", /\p{Decimal_Number}+/u.exec("abc789def")[0]);
print("u4:", /\P{ASCII}+/u.exec("hi café ok")[0]);

// 8. String.prototype.matchAll & Symbol.matchAll
expectThrows("matchAllNonG", function() { "abc".matchAll(/a/); }, "TypeError");
var maRes = [];
for (var m of "2026-01 2027-02".matchAll(/(?<y>\d{4})-(?<m>\d{2})/g)) {
  maRes.push(m[0] + "@" + m.index + ":" + m.groups.y + "/" + m.groups.m);
}
print("matchAll:", maRes.join(";"));
var reKeep = /a/g;
reKeep.lastIndex = 2;
var maKeep = [];
for (var mk of "ababa".matchAll(reKeep)) { maKeep.push(mk.index); }
print("matchAllLI:", maKeep.join(","), reKeep.lastIndex);
var maStr = [];
for (var ms of "ababa".matchAll("a")) { maStr.push(ms.index); }
print("matchAllStr:", maStr.join(","));
var maEmpty = [];
for (var me of "ab".matchAll(/(?:)/g)) { maEmpty.push(me.index); }
print("matchAllEmpty:", maEmpty.join(","));

// 9. String.prototype.replace with $<name>, $$, $&, $`, $', $1, and function replacer with groups
print("repNamed:", "2026-12-28".replace(/(?<y>\d{4})-(?<m>\d{2})-(?<d>\d{2})/, "$<d>/$<m>/$<y> ($&) $$"));
print("repPrePost:", "abcDEFghi".replace(/DEF/, "[$`|$$|$&|$']"));
print("repFnNamed:", "a=1 b=2".replace(/(?<k>\w+)=(?<v>\d+)/g, function(m, p1, p2, off, str, groups) {
  return groups.k + ":" + (Number(groups.v) * 10) + "@" + off;
}));

// 10. String.prototype.replaceAll
expectThrows("repAllNonG", function() { "aaa".replaceAll(/a/, "b"); }, "TypeError");
print("repAllRe:", "a1 b2 c3".replaceAll(/(?<ch>[a-z])(?<n>\d)/g, "$<n>$<ch>"));
print("repAllReFn:", "a1 b2".replaceAll(/(?<ch>[a-z])(?<n>\d)/g, function(m, c, n, off, s, g) {
  return g.ch.toUpperCase() + g.n;
}));
print("repAllStr:", "foo-bar-foo".replaceAll("foo", "[$&]$$"));
print("repAllStrFn:", "aba".replaceAll("a", function(m, off, s) { return m + off; }));
print("repAllEmpty:", "ab".replaceAll("", "-"));

// 11. JIT loop verification (exercise RegExp in JIT hot loops!)
function hotSticky(s) {
  var re = /[a-z]+/y;
  var out = 0;
  for (var i = 0; i < 60; i++) {
    re.lastIndex = 0;
    var m = re.exec(s);
    if (m) out += m[0].length + re.lastIndex;
  }
  return out;
}
function hotNamed(s) {
  var re = /(?<a>\d+)-(?<b>\d+)/d;
  var out = 0;
  for (var i = 0; i < 60; i++) {
    var m = re.exec(s);
    out += Number(m.groups.a) + m.indices.groups.b[1];
  }
  return out;
}
print("hot:", hotSticky("hello123"), hotNamed("12-345"));
