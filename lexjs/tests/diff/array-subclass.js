// Array subclasses (`class M extends Array`): method dispatch via megaMeth, own/proto properties,
// prototype changes, and L2 OSR with dominating shape checks.
function makeBase(S) {
  return class Base extends S {
    mul(other) {
      const m = this.rows, n = this.cols, p = other.cols;
      const out = new this.constructor(m, p);
      const col = new Array(n);
      for (let j = 0; j < p; j++) {
        for (let k = 0; k < n; k++) col[k] = other.get(k, j);
        for (let i = 0; i < m; i++) {
          let s = 0;
          for (let k = 0; k < n; k++) s += this.get(i, k) * col[k];
          out.set(i, j, s);
        }
      }
      return out;
    }
  };
}

class Mat extends makeBase(Array) {
  constructor(r, c) {
    super(r);
    this.rows = r;
    this.cols = c;
    for (let i = 0; i < r; i++) this[i] = new Array(c).fill(0);
  }
  get(r, c) { return this[r][c]; }
  set(r, c, v) { this[r][c] = v; return this; }
}

class View extends makeBase(Object) {
  constructor(mat) { super(); this.matrix = mat; this.rows = mat.cols; this.cols = mat.rows; }
  get(r, c) { return this.matrix.get(c, r); }
  set(r, c, v) { this.matrix.set(c, r, v); return this; }
}

const a = new Mat(4, 3), b = new Mat(4, 3);
for (let i = 0; i < 4; i++) for (let j = 0; j < 3; j++) { a.set(i, j, i + j + 1); b.set(i, j, (i + 1) * (j + 2)); }
const vt = new View(b);

let sum = 0;
for (let iter = 0; iter < 400; iter++) {
  const c = a.mul(vt);
  sum += c.get(iter & 3, (iter + 1) & 3);
}
console.log(sum, a instanceof Mat, a instanceof Array, Array.isArray(a), a.rows, a.cols, a.constructor === Mat);

// Own property shadowing prototype method, and mutating prototype method.
const m2 = new Mat(2, 2); m2.set(0, 0, 7);
console.log(m2.get(0, 0));
m2.get = function () { return 99; };
console.log(m2.get(0, 0), a.get(0, 0));
const origGet = Mat.prototype.get;
Mat.prototype.get = function (r, c) { return origGet.call(this, r, c) + 100; };
console.log(a.get(0, 0), m2.get(0, 0));
Mat.prototype.get = origGet;
console.log(a.get(0, 0));

// Changing prototype of a Mat instance invalidates megaMeth cache.
const m3 = new Mat(2, 2); m3.set(0, 0, 5);
console.log(m3.get(0, 0));
Object.setPrototypeOf(m3, { get() { return 777; }, tag: 'custom' });
console.log(m3.get(0, 0), m3.tag, m3 instanceof Mat);
