import assert, { AssertionError } from 'node:assert';
import strictAssert from 'node:assert/strict';

assert.ok(true);
assert.equal(1, '1');
assert.notEqual(1, 2);
assert.strictEqual(NaN, NaN);
assert.notStrictEqual(-0, +0);
assert.deepEqual({ a: 1 }, { a: '1' });
assert.notDeepStrictEqual({ a: 1 }, { a: '1' });

// Deep strict equal: Map, Set, Date, RegExp, Buffer, BigInt, circular refs
assert.deepStrictEqual(
  {
    d: new Date(1000),
    r: /abc/gi,
    m: new Map([['k', [1, 2]]]),
    s: new Set([1, { x: 2 }]),
    b: Buffer.from([1, 2, 3]),
    n: 42n,
  },
  {
    d: new Date(1000),
    r: /abc/gi,
    m: new Map([['k', [1, 2]]]),
    s: new Set([{ x: 2 }, 1]),
    b: Buffer.from([1, 2, 3]),
    n: 42n,
  }
);

const c1 = { v: 1 }; c1.self = c1;
const c2 = { v: 1 }; c2.self = c2;
assert.deepStrictEqual(c1, c2);

// strict mode equality checks
strictAssert.throws(() => strictAssert.equal(1, '1'), AssertionError);
strictAssert.throws(() => strictAssert.deepEqual({ a: 1 }, { a: '1' }), AssertionError);

// throws / doesNotThrow / rejects / doesNotReject / match / ifError
assert.throws(() => { throw new TypeError('bad input'); }, { name: 'TypeError', message: /bad/ });
assert.doesNotThrow(() => 1 + 1);
await assert.rejects(async () => { throw new RangeError('out'); }, /out/);
await assert.doesNotReject(Promise.resolve(42));
assert.match('hello lexjs', /lexjs/);
assert.doesNotMatch('hello world', /lexjs/);
assert.ifError(null);
assert.ifError(undefined);

// AssertionError fields
try {
  assert.strictEqual(1, 2);
} catch (e) {
  console.log('ae:', e instanceof AssertionError, e.code, e.actual, e.expected, e.operator, e.generatedMessage);
}
try {
  assert.fail('boom');
} catch (e) {
  console.log('fail:', e instanceof AssertionError, e.code, e.message, e.generatedMessage);
}
console.log('assert_all_ok');
