// Regression test for:
// 1. L2 emitNodeSlotsAndStr (strCharCodeAt): missing ec.rspDelta -= 8 after pop(R10)
//    corrupted spilled idx loads on cached UTF-16 heap strings (acorn readString).
// 2. L2_TAIL_CALL_DIRECT (non-reg-ABI tail call): raw loadGprInto instead of emitBoxNodeToGpr
//    passed unboxed REP_I32/REP_BOOL/REP_F64 args (acorn getTokenFromCode -> finishOp).
// 3. tryOsrBackEdge (js_vm.lxl): OSR entry from an async/generator function must
//    propagate CAGE_GEN_RESUME_IP_OFF back to vm.genDidSuspend / genResumeIp / genSuspendKind.
var L = typeof print === 'function' ? print : console.log;

// --- 1. L2 UTF-16 charCodeAt with spilled index (mirrors acorn's pp.readString) ---
function Scanner(input) {
  this.input = input;
  this.pos = 0;
  this.start = 0;
  this.curLine = 1;
  this.lineStart = 0;
  this.options = { ecmaVersion: 2022, locations: true };
}
Scanner.prototype.escape = function () {
  var c = this.input.charCodeAt(++this.pos);
  this.pos++;
  return c === 110 ? '\n' : String.fromCharCode(c);
};
Scanner.prototype.raise = function (pos, msg) {
  throw new Error(msg + ' at ' + pos);
};
Scanner.prototype.finishToken = function (kind, val) {
  return kind + ':' + val;
};
Scanner.prototype.readString = function (quote, tag) {
  var out = '';
  var chunkStart = ++this.pos;
  var a = quote + 1, b = quote + 2, c = quote + 3, d = quote + 4;
  var e = quote + 5, f = quote + 6, g0 = quote + 7, h = quote + 8;
  for (;;) {
    var cur = this.pos;
    if (cur >= this.input.length) {
      this.raise(this.start, 'Unterminated string');
    }
    var ch = this.input.charCodeAt(cur);
    if (ch === quote) break;
    if (ch === 92) {
      out += this.input.slice(chunkStart, cur);
      out += this.escape();
      chunkStart = this.pos;
    } else if (ch === 0x2028 || ch === 0x2029) {
      this.pos = cur + 1;
      if (this.options.locations) {
        this.curLine++;
        this.lineStart = this.pos;
      }
    } else {
      if (ch === 10 || ch === 13) {
        this.raise(this.start, 'Newline in string');
      }
      this.pos = cur + 1;
    }
  }
  out += this.input.slice(chunkStart, this.pos++);
  if (tag && (a + b + c + d + e + f + g0 + h) < 0) return this.finishToken('bad', out);
  return this.finishToken(tag || 's', out);
};
// Also exercise out-of-bounds charCodeAt on a cached UTF-16 string with spilled index
function sumCharsWithOob(obj, n) {
  var s = 0;
  for (var i = 0; i < n; i++) {
    obj.idx = i;
    var c = obj.str.charCodeAt(obj.idx);
    if (c === c) s = (s + c) | 0;
  }
  return s;
}

// Build a UTF-16 string containing BMP + non-ASCII + astral + line separator
var u16Src = '"' + 'abc\\ndef'.repeat(4) + '" ' +
  '\u00e9\u4e2d\u{1F600}' +
  ' "enum" "abstract boolean" "line\u2028sep" "tail"';
// Prime UTF-16 flat cache
var warm = 0;
for (var w = 0; w < 200; w++) warm += u16Src.charCodeAt(w % u16Src.length);

var extracted = [];
for (var rep = 0; rep < 300; rep++) {
  var sc = new Scanner(u16Src);
  extracted.length = 0;
  while (sc.pos < sc.input.length) {
    var ch = sc.input.charCodeAt(sc.pos);
    if (ch === 34) {
      sc.start = sc.pos;
      extracted.push(sc.readString(34, 'str'));
    } else {
      sc.pos++;
    }
  }
}
L('scan', extracted.length, extracted[1], extracted[2], extracted[3], extracted[4], warm);

var oobObj = { str: '\u00e9abc\u4e2ddef', idx: 0 };
var oobSum = 0;
for (var r2 = 0; r2 < 300; r2++) oobSum = (oobSum + sumCharsWithOob(oobObj, oobObj.str.length + 3)) | 0;
L('oob', oobSum);

// Also check charAt / bracket indexing on the cached UTF-16 string (cold UTF-16 path rspDelta)
function pickChars(obj) {
  var out = '';
  for (var i = 0; i < obj.str.length; i++) {
    obj.idx = i;
    out += obj.str.charAt(obj.idx);
  }
  return out;
}
var picked = '';
for (var r3 = 0; r3 < 300; r3++) picked = pickChars({ str: 'a\u00e9b\u00f1c', idx: 0 });
L('pick', picked.length, picked.charCodeAt(1), picked.charCodeAt(3));

// --- 2. async/generator OSR suspend propagation in tryOsrBackEdge ---
async function asyncOsrThenAwait(n) {
  var acc = 0;
  for (var i = 0; i < n; i++) {
    acc = (acc + i) | 0;
  }
  var v = await Promise.resolve(17);
  var acc2 = 0;
  for (var j = 0; j < n; j++) {
    acc2 = (acc2 + ((j * 3) | 0)) | 0;
  }
  return (acc + v + acc2) | 0;
}

async function asyncOsrLoopAwait(outer, inner) {
  var total = 0;
  for (var o = 0; o < outer; o++) {
    var s = 0;
    for (var i = 0; i < inner; i++) s = (s + i + o) | 0;
    total = (total + s + (await Promise.resolve(o))) | 0;
  }
  return total;
}

Promise.all([asyncOsrThenAwait(5000), asyncOsrLoopAwait(5, 2000)]).then(function (res) {
  L('async', res[0], res[1]);
});

function* genOsrThenYield(n) {
  var acc = 0;
  for (var i = 0; i < n; i++) acc = (acc + i) | 0;
  var fromCaller = yield acc;
  var acc2 = 0;
  for (var j = 0; j < n; j++) acc2 = (acc2 + j + fromCaller) | 0;
  yield acc2;
  return acc + acc2;
}
var g = genOsrThenYield(5000);
var g1 = g.next();
var g2 = g.next(3);
var g3 = g.next();
L('gen', g1.value, g1.done, g2.value, g2.done, g3.value, g3.done);

// --- 3. L2_TAIL_CALL_DIRECT non-reg-ABI boxing of REP_I32 / REP_BOOL / REP_F64 args ---
function TailTarget() { this.input = '===!=='; this.pos = 0; }
TailTarget.prototype.finishOp = function (type, size) {
  if (arguments.length > 99) return this.pos; // keep non-reg-ABI
  if (typeof size !== 'number' || (size !== 1 && size !== 2 && size !== 3)) {
    throw new Error('Unboxed tail-call arg: ' + size);
  }
  return type + ':' + size + ':' + this.input.slice(this.pos, this.pos + size);
};
TailTarget.prototype.tailDispatch = function (kind, flag) {
  if (kind === 1) {
    var sz = this.input.charCodeAt(this.pos + 2) === 61 ? 3 : 2;
    return this.finishOp('eq', sz);
  }
  return this.finishOp('other', flag ? 1 : 2);
};
var tt = new TailTarget();
var tOut = '';
for (var ti = 0; ti < 500; ti++) {
  tt.pos = (ti & 1) * 3;
  tOut = tt.tailDispatch(ti % 3 === 0 ? 1 : 0, (ti & 2) !== 0);
}
L('tail', tOut, tt.tailDispatch(1, false));
