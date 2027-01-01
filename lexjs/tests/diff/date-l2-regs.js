// `new Date()` in L2 code must preserve live values across the inline clock call.
function mk(o) { o.t = new Date(); return o; }
function f(o, n) {
  var t = [n], i, r = 0;
  for (i = 0; i < 20; i++) {
    var k = i * 1.5;
    mk(o);
    r += k;
    if (t[0] !== n || typeof t !== 'object') throw new Error('bad ' + typeof t + ' ' + i);
  }
  return r;
}
var s = 0;
for (var q = 0; q < 5000; q++) s += f({ t: 0 }, q);
console.log(s);

function g(o, a, b, c, d) {
  var i = 0, n = b - a, x = a + 1, y = b + 2;
  for (; i < n; i++) c[i] = d[i + a];
  o.t = new Date();
  if (b > 0) x = x + n;
  return n + x + y;
}
var A = new Uint8Array(64), B = new Uint8Array(64), badG = 0;
for (q = 0; q < 50000; q++) {
  var w = g({ t: 0 }, q & 7, 20, A, B);
  var e = 20 - (q & 7) + (q & 7) + 1 + 20 - (q & 7) + 22;
  if (w !== e) { badG++; break; }
}
console.log('g', badG);

function h(o, v) { var n = v | 0; o.t = new Date(); return n; }
var badH = 0;
for (q = 0; q < 50000; q++) { if (h({ t: 0 }, q) !== q) { badH++; break; } }
console.log('h', badH);

function u(o, v) { var n = v * 0.5; o.t = new Date(); return n; }
var badU = 0;
for (q = 0; q < 50000; q++) { if (u({ t: 0 }, q) !== q * 0.5) { badU++; break; } }
console.log('u', badU);

function File(d) { this.d = d; this.m = { atime: 0 }; }
function FD(f) { this.f = f; this.pos = 0; }
FD.prototype.read = function (buf, off, len, position) {
  var cur = position === null ? this.pos : position;
  var n;
  switch (true) {
    case this.f instanceof File:
      var m = this.f.m;
      n = Math.max(0, Math.min(len, this.f.d.length - cur));
      for (var i = 0; i < n; i++) buf[i] = this.f.d[cur + i];
      m.atime = new Date();
      break;
    default: throw new Error('x');
  }
  if (position === null) this.pos = cur + n;
  return n;
};
function Sys() { this.fds = {}; this.n = 3; }
Sys.prototype.open = function (f) { var i = this.n++; this.fds[i] = new FD(f); return i; };
Sys.prototype.close = function (i) { delete this.fds[i]; };
Sys.prototype.readSync = function (i, b, o, l) {
  var p = arguments.length > 4 && arguments[4] !== undefined ? arguments[4] : null;
  var fd = this.fds[i]; if (!fd) throw new Error('e'); return fd.read(b, o, l, p);
};
function cat(l) {
  var n = 0, i;
  for (i = 0; i < l.length; ++i) {
    if (!(l[i] instanceof Uint8Array)) throw new Error('bad ' + i + ' ' + typeof l[i]);
    n += l[i].length;
  }
  var r = new Uint8Array(n), p = 0;
  for (i = 0; i < l.length; ++i) { r.set(l[i], p); p += l[i].length; }
  return r;
}
Sys.prototype.readFile = function (f, o) {
  var x;
  try {
    var b = new Uint8Array(4096), t = new Uint8Array(0), r = null;
    x = this.open(f);
    while (r !== 0) { r = this.readSync(x, b, 0, b.length); t = cat([t, b.slice(0, r)]); }
    return o ? String(t.length) : t;
  } finally { if (x !== undefined) this.close(x); }
};
var sys = new Sys(), T = 0;
for (var k = 0; k < 12; k++) {
  var z = k % 7 * 9000 + 50;
  var res = sys.readFile(new File(new Uint8Array(z)), k & 1);
  if (+(k & 1 ? res : res.length) !== z) throw new Error('len');
  T += z;
}
console.log(T);
