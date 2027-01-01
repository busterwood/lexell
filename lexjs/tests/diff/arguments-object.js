// `arguments` is not an array: Array.isArray, Object.prototype.toString, and copies made from it.
const ts = Object.prototype.toString;
function kind(x) { return ts.call(x) + Array.isArray(x); }
function own() { return kind(arguments); }
function outer(a, b) { return own(a, b) + own() + arguments.length; }
function copies() {
  const s = Array.prototype.slice.call(arguments), m = Array.prototype.map.call(arguments, (x) => x), sp = [...arguments], f = Array.from(arguments);
  const c = Array.prototype.concat.apply([], arguments), fl = Array.prototype.filter.call(arguments, () => true);
  return [s, m, sp, f, c, fl].map(kind).join();
}
function change() { const k = kind(arguments); arguments[0] = 'x'; arguments[1] = 2.5; delete arguments[2]; return k + kind(arguments) + arguments[0] + arguments[1] + (2 in arguments) + arguments.length; }
function pass(f) { return f.apply(null, arguments); }
function rest(...r) { return kind(r); }
function big() { return kind(arguments) + arguments.length; }
function keep() { return arguments; }
function all() {
  return [own(1), own(), outer(1, 2), copies(1, 'b', {}), copies(), change(1, 2, 3, 4), pass(own, 1), rest(1, 2), rest(), big(...new Array(40).fill(1)), kind(keep(1, 2)), kind([1]), kind([]), kind(new Array(3)),
    kind(null), kind({}), kind('s'), kind(5), kind(keep), kind(new Proxy([], {}))].join('\n');
}
const first = all(); console.log(first);
let same = 0; for (let i = 0; i < 20000; i++) if (all() === first) same++;
console.log(same);
const kept = []; for (let i = 0; i < 20000; i++) kept.push(keep(i, 'v' + i));
console.log(kept.every((k, i) => kind(k) === '[object Arguments]false' && k[0] === i && k[1] === 'v' + i));
