// RegExp.prototype: toString, compile, the flag and source getters, and user-written conversions.
const names = ['toString', 'exec', 'test', 'flags', 'source', 'global', 'ignoreCase', 'multiline', 'dotAll',
  'unicode', 'unicodeSets', 'sticky', 'hasIndices', 'compile', 'constructor', 'lastIndex'];
for (const n of names) {
  const d = Object.getOwnPropertyDescriptor(RegExp.prototype, n);
  console.log(n, n in /a/, n in RegExp.prototype, typeof (d && d.value), typeof (d && d.get), d && d.enumerable, /a/.hasOwnProperty(n));
}
for (const s of ['match', 'matchAll', 'replace', 'search', 'split']) console.log(s, Symbol[s] in /a/, typeof RegExp.prototype[Symbol[s]]);
const tries = [() => RegExp.prototype.toString.call({ source: 'x', flags: 'g' }), () => RegExp.prototype.toString.call(1),
  () => RegExp.prototype.source, () => RegExp.prototype.flags, () => RegExp.prototype.global, () => String(RegExp.prototype),
  () => Object.getOwnPropertyDescriptor(RegExp.prototype, 'global').get.call({}),
  () => Object.getOwnPropertyDescriptor(RegExp.prototype, 'global').get.call(/a/g),
  () => Object.getOwnPropertyDescriptor(RegExp.prototype, 'flags').get.call({ global: 1, sticky: 'y', hasIndices: true }),
  () => RegExp.prototype.toString.call(/a\/b/gimsuyd), () => '' + new RegExp('a/b', 'g'), () => String(new RegExp('')),
  () => new RegExp('[/]/').source, () => new RegExp('\n').source, () => /a/.compile('b', 'g') + '', () => RegExp.prototype.compile.call({}, 'a')];
for (const t of tries) { try { console.log(t()); } catch (e) { console.log(e.name); } }
console.log(Object.getOwnPropertyNames(RegExp.prototype).sort().join());
console.log(Object.keys(/a/).length, Object.keys(RegExp.prototype).length, JSON.stringify(/a/g));
for (const k in /a/g) console.log('enumerated', k);
const own = /q/g; own.toString = () => 'own'; console.log(String(own), own + '', `${own}`);
class Sub extends RegExp { toString() { return 'sub' + super.toString(); } }
console.log(String(new Sub('z', 'i')), new Sub('z', 'i') instanceof RegExp, new Sub('z').test('az'));
const c = /a/; c.lastIndex = 3; const c2 = c.compile('x+', 'g'); console.log(c === c2, c.lastIndex, c.test('axx'), c.lastIndex, c.flags);
function same(a, b) { return a.toString() === b.toString(); }
let n = 0; for (let i = 0; i < 5000; i++) { if (same(/a/g, /a/g)) n++; if (same(/a/g, /a/i)) n++; if ('global' in /b/) n++; }
console.log(n);
const ts = RegExp.prototype.toString; RegExp.prototype.toString = function () { return 'patched ' + this.source; };
console.log(String(/p/), /p/ + ''); RegExp.prototype.toString = ts; console.log(String(/p/));
// Own properties and subclasses, at call sites that have already been compiled for plain RegExps.
const r0 = /a/gi; r0.x = 1; console.log(r0.flags, String(r0), r0.x, r0.global, Object.keys(r0).join(), new RegExp(r0).flags);
function callTest(r, s) { return r.test(s); } function callExec(r, s) { const m = r.exec(s); return m && m[0]; }
function run(r, k) { let t = 0, e = ''; for (let i = 0; i < k; i++) { r.lastIndex = 0; if (callTest(r, 'xay')) t++; r.lastIndex = 0; e = callExec(r, 'xay'); } return t + ' ' + e; }
console.log(run(/a/, 20000));
const shadow = /a/; shadow.test = () => false; shadow.exec = () => ['mine']; console.log(run(shadow, 10), run(/a/, 20000), run(shadow, 20000));
class Loud extends RegExp { test(s) { return !super.test(s); } exec(s) { const m = super.exec(s); if (m) m[0] += '!'; return m; } get extra() { return this.source + this.flags; } }
console.log(run(new Loud('a', 'g'), 10), run(/a/, 20000), run(new Loud('a', 'g'), 20000), run(/b/, 20000), new Loud('q', 'y').extra);
class Quiet extends RegExp {} const qt = new Quiet('a', 'gi'); console.log(run(qt, 5000), qt.flags, qt.source, 'aAb'.replace(qt, '-'), 'xaxAx'.split(qt).join(), 'aA'.match(qt).join(), Object.getPrototypeOf(qt) === Quiet.prototype, qt.constructor.name);
const bare = /a/; Object.setPrototypeOf(bare, null); console.log(bare.test, bare.source, 'flags' in bare, 'lastIndex' in bare);
