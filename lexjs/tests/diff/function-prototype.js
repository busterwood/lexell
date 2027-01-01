// Functions whose prototype is an ordinary object: what they inherit, and call sites shared with other functions.
function A(n) { this.f = n; } A.prototype.inst = function (x) { return 'inst' + x + this.tag + typeof this; };
Object.defineProperty(A.prototype, 'who', { get() { return 'who' + this.tag; } });
function make(tag, proto) { const w = function () { return 'called' + tag; }; w.tag = tag; Object.setPrototypeOf(w, proto); return w; }
function t(f) { try { return String(f()); } catch (e) { return e.name; } }
const a = make('a', new A(1)), b = make('b', { inst(x) { return 'b' + x; }, f: 2, who: 'bw' }), c = make('c', null), d = make('d', Object.create(new A(4))), p = make('p', new Proxy({}, { get: (o, k) => 'px' + String(k) }));
const plain = function () {}; plain.tag = 'plain'; const m = make('m', Math.max); m.tag = 'm'; const nat = Math.min; nat.tag = 'n'; Object.setPrototypeOf(nat, new A(9));
const fns = [a, b, c, d, p, plain, m, nat];
function call(w, i) { return w.inst(i); } function load(w) { return w.f; } function key(w, k) { return w[k]; } function who(w) { return w.who; } function ap(w) { return w.call(null); }
function all() { const o = []; for (const w of fns) o.push([t(() => call(w, 1)), t(() => load(w)), t(() => key(w, 'f')), t(() => who(w)), t(() => ap(w)), t(() => typeof w.apply), t(() => w.length), 'f' in w, 'inst' in w].join()); return o.join('\n'); }
const first = all(); console.log(first);
let same = 0; for (let i = 0; i < 5000; i++) if (all() === first) same++; console.log(same);
console.log(a instanceof A, c instanceof Function, Object.getPrototypeOf(c), a.name, typeof a, a());
Object.defineProperty(A.prototype, 'an', { get() { return make(this.tag + '!', this); } });
const x = new A(7); x.tag = 'x'; console.log(x.an.inst(1), x.an.an.inst(2), x.an.an.f, x.an.who);
class K { static s() { return 's' + this.name; } static get g() { return 'g' + this.name; } } class L extends K {} class M extends L { static s() { return 'M' + super.s(); } }
console.log(K.s(), L.s(), M.s(), L.g, M.g, L.length, M.name);
// Inherited setter on a function's ordinary-object prototype, and null-proto `in`.
const log = [];
const sp = {}; Object.defineProperty(sp, 'prop', { set(v) { log.push(this.tag + '=' + v); } });
const sf = make('sf', sp); sf.prop = 42;
const sn = Math.abs; sn.tag = 'sn'; Object.setPrototypeOf(sn, sp); sn.prop = 99;
console.log(log.join(), 'call' in c, 'apply' in c, 'prop' in sf);
// Arrow functions have no `prototype`; forEach callback mutating a function's prototype stays safe under JIT.
const arr = () => 1;
console.log(arr.prototype, 'prototype' in arr, Object.getOwnPropertyDescriptor(arr, 'prototype'), t(() => ({}) instanceof arr));
let fe = 0; [1, 2, 3, 4].forEach((v) => { if (v === 2) Object.setPrototypeOf(function () {}, { k: 1 }); fe += v; });
console.log(fe);
