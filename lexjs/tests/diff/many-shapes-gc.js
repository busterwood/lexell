// More than 65,536 object shapes alive across collections; Object.create shapes; ropes made in
// the nursery and sliced before anything else reads them.
var L = typeof print === 'function' ? print : console.log;
var keep = [], i, sum = 0;
for (i = 0; i < 70000; i++) { var o = {}; o['p' + i] = i; o.q = [i]; if (i % 7 === 0) keep.push(o); }
for (i = 0; i < 200000; i++) { var t = { a: i, b: 'x' + i, c: [i] }; sum = (sum + t.c[0] + t.b.length) | 0; }
var bad = 0;
for (i = 0; i < keep.length; i++) { var k = Object.keys(keep[i]); if (k[0] !== 'p' + i * 7 || keep[i][k[0]] !== i * 7 || keep[i].q[0] !== i * 7) bad++; }
L('shapes', keep.length, bad, sum);

var protos = [];
for (i = 0; i < 3000; i++) { var p = { tag: i, get twice() { return this.v * 2; } }; protos.push(p); }
var objs = [];
for (var r = 0; r < 20; r++) for (i = 0; i < 3000; i++) { var c = Object.create(protos[i]); c.v = i + r; if ((i + r) % 17 === 0) objs.push(c, i); }
bad = 0;
for (i = 0; i < objs.length; i += 2) if (objs[i].tag !== objs[i + 1] || objs[i].twice !== objs[i].v * 2 || Object.getPrototypeOf(objs[i]) !== protos[objs[i + 1]]) bad++;
L('create', objs.length, bad);
var n = Object.create(null); n.a = 1; L(Object.getPrototypeOf(n), 'toString' in n, JSON.stringify(n));
var d = Object.create({ z: 1 }, { x: { value: 2, enumerable: true }, y: { value: 3 } }); L(JSON.stringify(d), d.y, d.z);

var h = 0;
for (i = 0; i < 60000; i++) {
  var a = 'left-' + i + '-', b = 'right-' + (i * 3) + (i % 5 === 0 ? 'é好' : ''), rope = a + b + a;
  var s = rope.slice(3, rope.length - 2), u = (rope + s).substring(a.length, a.length + 6);
  if (u !== 'right-') bad++;
  h = (h * 31 + s.length + s.charCodeAt(s.length - 1) + s.charCodeAt(7)) | 0;
}
L('ropes', bad, h);
var acc = ''; for (i = 0; i < 40000; i++) { acc += i % 10; if (i % 1000 === 999) h = (h * 31 + acc.slice(-5).charCodeAt(2) + acc.slice(i - 20, i).length) | 0; }
L(acc.length, h);
