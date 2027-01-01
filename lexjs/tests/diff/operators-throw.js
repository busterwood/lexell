// `in`, `instanceof` and `for-in` with operands that throw: the error arrives at once, in every tier.
function t(f) { try { return String(f()); } catch (e) { return e.name + ': ' + e.message; } }
function P() {} const B = P.bind(null);
const has = { [Symbol.hasInstance](v) { if (v === 7) throw new RangeError('seven'); return v === 3; } };
const rhs = [5, null, undefined, 's', {}, [], /a/, Math, Symbol.iterator, new Map(), P, B, Array, Date, Object, Function, class {}, Promise, Error, JSON, Math.max, has];
function inst(a, b) { const r = a instanceof b; order.push('after'); return r; }
function isIn(a, b) { const r = a in b; order.push('after'); return r; }
function keys(o) { const k = []; for (const x in o) k.push(x); order.push('after'); return k; }
let order = [];
const bad = new Proxy({}, { ownKeys() { throw new RangeError('keys'); }, has() { throw new RangeError('has'); } });
function all() {
  const out = [];
  rhs.forEach((r, i) => { order = []; out.push(i + ' ' + [t(() => inst({}, r)), t(() => inst(5, r)), t(() => inst(new P(), r)), order.length].join(' | ')); });
  order = []; out.push(t(() => inst(7, has)), t(() => inst(3, has)), order.length);
  for (const o of [5, 's', null, undefined, true]) { order = []; out.push(t(() => isIn('a', o)) + order.length); }
  order = []; out.push(t(() => isIn('a', bad)), t(() => keys(bad)), order.length, t(() => isIn(0, [1])), t(() => isIn('x', { x: 1 })), t(() => keys({ q: 1 })));
  return out.join('\n');
}
const first = all(); console.log(first);
for (let i = 0; i < 20000; i++) { inst(order, P); isIn('a', rhs); keys(has); if (order.length > 100) order = []; }
console.log(all() === first);
console.log(new Error('m', 'text').cause, new Error('m', { cause: 4 }).cause);
// Non-callable Proxy in instanceof, non-object ctor.prototype under JIT, and Symbol primitive checks.
const pxObj = new Proxy({}, {}), pxFn = new Proxy(P, {});
console.log(t(() => ({}) instanceof pxObj), t(() => new P() instanceof pxFn));
function Thing() {}
const th = new Thing();
function chkTh(x, C) { return x instanceof C; }
for (let i = 0; i < 5000; i++) chkTh(th, Thing);
Thing.prototype = 1337;
console.log(t(() => chkTh(th, Thing)));
const sym = Symbol('s');
console.log(sym !== Object(sym), Object.isExtensible(sym), Object.isSealed(sym), Object.isFrozen(sym), t(() => 'a' in sym), sym instanceof Object, sym instanceof Symbol);
