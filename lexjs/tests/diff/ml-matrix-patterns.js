// Differential test covering Array subclasses, bimorphic matrix/view loops,
// 2D row hoisting (including self-aliasing & empty-row edge cases), static upval
// closures, proto-dict getters, Symbol.species, bool/pair keys, Math.exp/tanh,
// Object.setPrototypeOf, Number.isInteger, and arguments.length.

(function() {
  var tag = "M";
  class SubArr extends Array {
    constructor(rows, cols) {
      super(rows);
      for (var i = 0; i < rows; i++) {
        this[i] = new Array(cols);
        for (var j = 0; j < cols; j++) this[i][j] = (i + 1) * 0.5 + j * 0.25;
      }
      this.rows = rows;
      this.columns = cols;
    }
    static get [Symbol.species]() { return this; }
    static check(x) { return tag + ":" + x.rows + "x" + x.columns; }
    get size() { return this.rows * this.columns; }
    get(r, c) { return this[r][c]; }
    set(r, c, v) { this[r][c] = v; return this; }
    clone() {
      var out = new SubArr(this.rows, this.columns);
      for (var i = 0; i < this.rows; i++) {
        for (var j = 0; j < this.columns; j++) {
          out[i][j] = this[i][j];
        }
      }
      return out;
    }
  }

  class View {
    constructor(m) {
      this.matrix = m;
      this.rows = m.columns;
      this.columns = m.rows;
    }
    static check(x) { return "V:" + x.rows + "x" + x.columns; }
    get(r, c) { return this.matrix[c][r]; }
  }

  function dotLoop(a, b) {
    var rows = a.rows, cols = b.columns, inner = a.columns;
    var out = new SubArr(rows, cols);
    var bcol = new Array(inner);
    for (var j = 0; j < cols; j++) {
      for (var k = 0; k < inner; k++) bcol[k] = b.get(k, j);
      for (var i = 0; i < rows; i++) {
        var s = 0;
        for (var k = 0; k < inner; k++) s += a.get(i, k) * bcol[k];
        out[i][j] = s;
      }
    }
    return out;
  }

  function callStatic(x) { return x.constructor.check(x); }
  function readSize(x) { return x.size; }
  function readArgc() { return arguments.length; }

  var m1 = new SubArr(4, 3);
  var m2 = new SubArr(3, 4);
  var v1 = new View(m2); // 4x3
  var v2 = new View(m1); // 3x4

  var acc = 0;
  for (var it = 0; it < 1200; it++) {
    var a = (it & 1) === 0 ? m1 : v1;
    var b = (it & 2) === 0 ? m2 : v2;
    var r = dotLoop(a, b);
    acc += r[0][0] + r[3][3];
    if (it === 0 || it === 1199) {
      print("dot", it, r[0][0].toFixed(4), r[3][3].toFixed(4), callStatic(a), readSize(m1));
    }
  }
  print("acc", acc.toFixed(2));

  // Clone + empty-col edge case
  var cl = m1.clone();
  for (var it2 = 0; it2 < 800; it2++) cl = m1.clone();
  print("clone", cl[2][1], cl.size, cl instanceof SubArr, Array.isArray(cl));
  var emptyCols = new SubArr(3, 0);
  var clEmpty = emptyCols.clone();
  print("emptyCols", clEmpty.rows, clEmpty.columns, clEmpty.size);

  // Self-aliasing 2D array edge case (must NOT miscompile row hoisting!)
  function writeRow(mat, i, cols) {
    for (var j = 0; j < cols; j++) {
      mat[i][j] = mat[i][j] + 1;
    }
  }
  var norm = [[1, 2, 3], [4, 5, 6]];
  for (var it3 = 0; it3 < 1500; it3++) writeRow(norm, 0, 3);
  print("norm", norm[0][0], norm[0][2]);
  var selfRef = [];
  selfRef[0] = selfRef;
  selfRef[1] = 10;
  writeRow(selfRef, 0, 2);
  print("selfRef", typeof selfRef[0], selfRef[1]);

  // Bool & [a, b] pair object keys
  var dict = { "true": 11, "false": 22, "0,1": 33, "1,0": 44, "9,8": 55 };
  var keys = [true, false, [0, 1], [1, 0], [9, 8]];
  var ksum = 0;
  for (var it4 = 0; it4 < 2000; it4++) {
    ksum += dict[keys[it4 % keys.length]];
  }
  print("ksum", ksum);

  // Math.exp, Math.tanh, Number.isInteger, arguments.length
  var msum = 0;
  var isum = 0;
  var asum = 0;
  for (var it5 = 0; it5 < 2000; it5++) {
    var x = (it5 % 11) * 0.1 - 0.5;
    msum += Math.exp(x) + Math.tanh(x);
    if (Number.isInteger(it5 * 0.5)) isum += 1;
    asum += readArgc(1, 2, it5);
  }
  print("math", msum.toFixed(4), isum, asum);

  // Object.setPrototypeOf invalidation
  var protoA = { val() { return 10; } };
  var protoB = { val() { return 20; } };
  var obj = Object.create(protoA);
  function getV(o) { return o.val(); }
  var vsum = 0;
  for (var it6 = 0; it6 < 1500; it6++) {
    if (it6 === 1000) Object.setPrototypeOf(obj, protoB);
    vsum += getV(obj);
  }
  print("setProto", vsum);
})();
