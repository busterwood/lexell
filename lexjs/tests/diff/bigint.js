// Differential test for ES2020 BigInt, BigInt64Array, BigUint64Array, DataView 64-bit
// Verified identically against Node.js in both --no-jit and jit modes.

function expectThrow(fn, expectedName) {
  try {
    fn();
    return "NO_THROW";
  } catch (e) {
    return e && e.name === expectedName ? "OK:" + expectedName : "WRONG:" + (e ? e.name + ":" + e.message : String(e));
  }
}

// 1. Literals, typeof, inline boundaries, canonicalization
print("1:", typeof 0n, typeof 123n, typeof -42n, typeof (1n << 100n), typeof Object(1n));
print("2:", 0n.toString(), (0xFF_FFn).toString(), (0b1010_0101n).toString(), (0o77_7n).toString(), (1_000_000n).toString());

const MAX_INLINE = (1n << 46n) - 1n;
const MIN_INLINE = -(1n << 46n);
print("3:", MAX_INLINE.toString(), MIN_INLINE.toString(), (MAX_INLINE + 1n).toString(), (MIN_INLINE - 1n).toString());
print("4:", (MAX_INLINE + 1n - 1n) === MAX_INLINE, (MIN_INLINE - 1n + 1n) === MIN_INLINE, (-MIN_INLINE).toString());
print("5:", -0n === 0n, Boolean(0n), Boolean(1n), Boolean(-1n), Boolean(1n << 80n), !0n, !1n, !(1n << 80n));

// 2. Arbitrary-precision arithmetic (256-bit & 1024-bit, Knuth Algorithm D div/mod)
const a256 = (1n << 255n) + 0x123456789abcdef0123456789abcdef0n;
const b128 = (1n << 127n) + 0xfedcba9876543210n;
print("6:", (a256 + b128).toString(16));
print("7:", (a256 - b128).toString(16));
print("8:", (a256 * b128).toString(16));
const q1 = a256 / b128;
const r1 = a256 % b128;
print("9:", q1.toString(16), r1.toString(16), q1 * b128 + r1 === a256);

// Negative division/remainder truncation toward zero
print("10:", (-7n / 2n).toString(), (-7n % 2n).toString(), (7n / -2n).toString(), (7n % -2n).toString(), (-7n / -2n).toString(), (-7n % -2n).toString());
print("11:", (-a256 / b128).toString(16), (-a256 % b128).toString(16), (a256 / -b128).toString(16), (a256 % -b128).toString(16));

// Knuth Alg D D6 add-back trigger (divisor leading limb 0x80000000, low limbs all 0xFFFFFFFF)
const kdU = (0x7fffffffn << 96n) + (0x80000000n << 64n) + 1n;
const kdV = (0x80000000n << 64n) + (0xffffffffn << 32n) + 0xffffffffn;
const kdQ = kdU / kdV;
const kdR = kdU % kdV;
print("12:", kdQ.toString(16), kdR.toString(16), kdQ * kdV + kdR === kdU);

// 1024-bit pow & div/mod
const p1024 = 3n ** 646n;
const d512 = 5n ** 220n;
const pq = p1024 / d512;
const pr = p1024 % d512;
print("13:", (pq * d512 + pr === p1024), (pr >= 0n && pr < d512), (0n ** 0n).toString(), ((-1n) ** 3n).toString(), ((-1n) ** 4n).toString());

// 3. Bitwise & shifts (negative two's complement!)
print("14:", (~0n).toString(), (~1n).toString(), (~(-1n)).toString(), (~(1n << 100n)).toString());
print("15:", (-1n & -1n).toString(), (-5n & 3n).toString(), (-5n | 3n).toString(), (-5n ^ 3n).toString());
print("16:", ((-0x100000000n) & (-0x100000000n)).toString(16), (-1n ^ 0xffffffffn).toString(16));
print("17:", (-(1n << 80n) & (1n << 80n)).toString(16), (-(1n << 80n) | 7n).toString(16), (-(1n << 80n) ^ -1n).toString(16));
print("18:", (1n << 100n).toString(16), (-1n << 100n).toString(16), (-1n >> 1n).toString(), (-5n >> 2n).toString(), (-4n >> 2n).toString());
print("19:", (100n << -2n).toString(), (100n >> -2n).toString(), (-(1n << 100n) >> 100n).toString(), (-(1n << 100n) >> 101n).toString());

// 4. BigInt.asIntN & BigInt.asUintN
print("20:", BigInt.asIntN(0, -1n).toString(), BigInt.asUintN(0, -1n).toString());
print("21:", BigInt.asIntN(8, 127n).toString(), BigInt.asIntN(8, 128n).toString(), BigInt.asIntN(8, 255n).toString());
print("22:", BigInt.asUintN(8, -1n).toString(), BigInt.asUintN(64, -1n).toString(16), BigInt.asIntN(64, (1n << 63n)).toString());
print("23:", BigInt.asIntN(128, (1n << 127n) - 1n).toString(16), BigInt.asIntN(128, 1n << 127n).toString(16));

// 5. BigInt <-> Number comparisons & Number()/String()/BigInt() conversions
print("24:", 0n == 0, 0n == -0, 0n == false, 1n == true, 0n == "", 0n == "0", 1n == " 1 ", 1n == "1.5");
print("25:", 1n == NaN, 1n == Infinity, 1n < Infinity, 1n > -Infinity, 1n < NaN, 1n > NaN, 1n <= NaN, 1n >= NaN);
print("26:", 1n < 1.5, 2n > 1.5, -1n > -1.5, -2n < -1.5, 0n < 0.5, 0n > -0.5);
const p53 = 1n << 53n;
print("27:", p53 == 9007199254740992, (p53 + 1n) > 9007199254740992, (p53 + 1n) == 9007199254740992, (p53 - 1n) < 9007199254740992);
print("28:", Number(0n), Number(42n), Number(-42n), Number(p53), Number(1n << 1024n), Number(-(1n << 1024n)));
print("29:", BigInt(42).toString(), BigInt(-0).toString(), BigInt(true).toString(), BigInt(false).toString(), BigInt("").toString(), BigInt("  -123 ").toString(), BigInt("0x1f").toString(), BigInt("0b1011").toString(), BigInt("0o77").toString());
print("30:", (123456789012345678901234567890n).toString(36), (-255n).toString(2), (-255n).toString(16));
print("31:", "val=" + 42n, 42n + "!", String(123n), Object(42n) == 42n, Object(42n) === 42n, Object(42n).valueOf() === 42n, Object(42n).toString(16));
print("32:", Object.prototype.toString.call(1n), Object.prototype.toString.call(Object(1n)));

// 6. Map / Set with distinct heap BigInt instances
const m = new Map();
const k1 = 10n ** 30n;
const k2 = (10n ** 15n) * (10n ** 15n);
m.set(k1, "found");
m.set(0n, "zero");
m.set(-0n, "negzero");
const s = new Set([k1, k2, 1n, 1n]);
print("33:", m.get(k2), m.has(k2), m.get(0n), m.size, s.size, s.has(k2), k1 === k2, Object.is(k1, k2));

// 7. JSON.stringify
print("34:", expectThrow(() => JSON.stringify(1n), "TypeError"));
print("35:", expectThrow(() => JSON.stringify({ x: 1n }), "TypeError"));
print("36:", expectThrow(() => JSON.stringify([1n]), "TypeError"));
print("37:", JSON.stringify({ x: 123n }, (k, v) => typeof v === "bigint" ? v.toString() : v));
const boxed = Object(99n);
boxed.toJSON = function() { return "boxed99"; };
print("38:", JSON.stringify(boxed));
BigInt.prototype.toJSON = function() { return this.toString(); };
print("39:", JSON.stringify({ a: 1n, b: [10n ** 25n] }));
delete BigInt.prototype.toJSON;

// 8. Errors (TypeError, RangeError, SyntaxError)
print("40:", expectThrow(() => new BigInt(1), "TypeError"));
print("41:", expectThrow(() => +1n, "TypeError"));
print("42:", expectThrow(() => 1n + 1, "TypeError"));
print("43:", expectThrow(() => 1n - 1, "TypeError"));
print("44:", expectThrow(() => 1n * 2, "TypeError"));
print("45:", expectThrow(() => 1n / 2, "TypeError"));
print("46:", expectThrow(() => 1n & 1, "TypeError"));
print("47:", expectThrow(() => 1n << 1, "TypeError"));
print("48:", expectThrow(() => 1n >>> 1n, "TypeError"));
print("49:", expectThrow(() => 1n / 0n, "RangeError"));
print("50:", expectThrow(() => 1n % 0n, "RangeError"));
print("51:", expectThrow(() => 2n ** -1n, "RangeError"));
print("52:", expectThrow(() => BigInt(1.5), "RangeError"));
print("53:", expectThrow(() => BigInt(NaN), "RangeError"));
print("54:", expectThrow(() => BigInt(Infinity), "RangeError"));
print("55:", expectThrow(() => BigInt("not_a_num"), "SyntaxError"));
print("56:", expectThrow(() => BigInt("-0x10"), "SyntaxError"));

// 9. Increment/decrement & compound assignment
let cnt = 0n;
cnt++; ++cnt; cnt += 10n; cnt *= 3n; cnt--;
const obj = { v: 100n };
const oldV = obj.v++;
print("57:", cnt.toString(), oldV.toString(), obj.v.toString());

// 10. BigInt64Array, BigUint64Array, DataView 64-bit
const bi = new BigInt64Array(4);
bi[0] = -1n;
bi[1] = 1n << 63n;
bi[2] = (1n << 63n) - 1n;
bi[3] = 0x123456789abcdef0n;
const bu = new BigUint64Array(bi.buffer);
print("58:", BigInt64Array.BYTES_PER_ELEMENT, BigUint64Array.BYTES_PER_ELEMENT);
print("59:", bi[0].toString(), bi[1].toString(), bi[2].toString(), bi[3].toString(16));
print("60:", bu[0].toString(16), bu[1].toString(16), bu[2].toString(16), bu[3].toString(16));
print("61:", expectThrow(() => { bi[0] = 1; }, "TypeError"));
const biSub = bi.subarray(1, 3);
const biSl = bi.slice(1, 3);
const biSorted = new BigInt64Array([5n, -10n, 0n, 100n, -1n]).sort();
print("62:", biSub.length, biSub[0].toString(), biSl[1].toString(), biSorted.join(","));
print("63:", Object.prototype.toString.call(bi), Object.prototype.toString.call(bu));

const dv = new DataView(new ArrayBuffer(24));
dv.setBigInt64(0, -0x0102030405060708n, false);
dv.setBigUint64(8, 0xfedcba9876543210n, true);
dv.setBigInt64(16, -(1n << 63n), false);
print("64:", dv.getBigInt64(0, false).toString(16), dv.getBigUint64(0, false).toString(16));
print("65:", dv.getBigUint64(8, true).toString(16), dv.getBigInt64(8, true).toString(16));
print("66:", dv.getBigInt64(16, false).toString(), dv.getBigUint64(16, false).toString(16));
print("67:", expectThrow(() => dv.getBigInt64(20, false), "RangeError"));
print("68:", expectThrow(() => dv.setBigInt64(0, 123, false), "TypeError"));

// 11. Hot-loop JIT & L2 stress (typeof, truthiness, strict eq on heap BigInts, BigInt64Array, Symbol truthiness)
function hotCheck(arr, ta, target) {
  let truthyCnt = 0;
  let eqCnt = 0;
  let biTypeCnt = 0;
  for (let i = 0; i < arr.length; i++) {
    const v = arr[i];
    if (v) truthyCnt++;
    if (v === target) eqCnt++;
    if (typeof v === "bigint") biTypeCnt++;
  }
  let taSum = 0n;
  for (let i = 0; i < ta.length; i++) {
    taSum += ta[i];
  }
  return truthyCnt + ":" + eqCnt + ":" + biTypeCnt + ":" + taSum.toString();
}
const sym = Symbol("s");
const hotArr = [0n, 1n, 10n ** 30n, (10n ** 15n) * (10n ** 15n), sym, 0, 1, "", "x", null, undefined, false, true];
const hotTa = new BigInt64Array([10n, -3n, 1000000000000n, -500000000000n]);
const hotTarget = 10n ** 30n;
let hotRes = "";
for (let it = 0; it < 400; it++) {
  hotRes = hotCheck(hotArr, hotTa, hotTarget);
}
print("69:", hotRes);
