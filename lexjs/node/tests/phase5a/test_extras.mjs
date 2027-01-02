import assert from 'node:assert/strict';
import { Readable, PassThrough } from 'node:stream';
import {
  setTimeout as delay,
  setImmediate as imm,
  setInterval as interval,
} from 'node:timers/promises';
import readline from 'node:readline';
import readlinePromises from 'node:readline/promises';
import test, { describe, it, before, after, beforeEach, afterEach } from 'node:test';

// 1. timers/promises
const v1 = await delay(5, 'hello');
assert.equal(v1, 'hello');

const v2 = await imm('world');
assert.equal(v2, 'world');

const ac1 = new AbortController();
setTimeout(() => ac1.abort(), 5);
let aborted1 = false;
try {
  await delay(500, 'never', { signal: ac1.signal });
} catch (e) {
  aborted1 = e && e.name === 'AbortError' && e.code === 'ABORT_ERR';
}
assert.equal(aborted1, true);

let ticks = 0;
for await (const val of interval(5, 'tick')) {
  assert.equal(val, 'tick');
  ticks++;
  if (ticks === 3) break;
}
assert.equal(ticks, 3);
console.log('timers/promises: OK');

// 2. node:readline (event + asyncIterator + question)
const pt = new PassThrough();
const rl = readline.createInterface({ input: pt });
const lines = [];
rl.on('line', (l) => lines.push(l));
pt.write('one\ntwo\r\nthree');
pt.write('\r\nfour\r');
pt.write('\nfive');
pt.end();
await new Promise((res) => rl.once('close', res));
assert.deepEqual(lines, ['one', 'two', 'three', 'four', 'five']);

const pt2 = new PassThrough();
const rl2 = readline.createInterface({ input: pt2 });
const iterLines = [];
const reader = (async () => {
  for await (const line of rl2) iterLines.push(line);
})();
pt2.write('alpha\nbeta\n');
pt2.write('gamma');
pt2.end();
await reader;
assert.deepEqual(iterLines, ['alpha', 'beta', 'gamma']);

const pt3 = new PassThrough();
const outBuf = [];
const fakeOut = { write: (s) => outBuf.push(s) };
const rl3 = readline.createInterface({ input: pt3, output: fakeOut });
const qPromise = new Promise((res) => rl3.question('Name? ', res));
pt3.write('LexJS\n');
assert.equal(await qPromise, 'LexJS');
assert.deepEqual(outBuf, ['Name? ']);
rl3.close();
console.log('readline: OK');

// 3. node:readline/promises
const pt4 = new PassThrough();
const rlp = readlinePromises.createInterface({ input: pt4 });
const qp = rlp.question('Q? ');
pt4.write('42\n');
assert.equal(await qp, '42');
rlp.close();
console.log('readline/promises: OK');

// 4. node:test
const hookOrder = [];
describe('extras suite', () => {
  before(() => hookOrder.push('before'));
  after(() => hookOrder.push('after'));
  beforeEach(() => hookOrder.push('beforeEach'));
  afterEach(() => hookOrder.push('afterEach'));

  it('sync pass', () => {
    hookOrder.push('t1');
    assert.equal(1 + 1, 2);
  });

  test('async pass with subtest', async (t) => {
    hookOrder.push('t2');
    const res = await delay(1, 99);
    assert.equal(res, 99);
    await t.test('nested', () => {
      assert.ok(true);
    });
  });

  it('skip via context', (t) => {
    t.skip('not now');
  });

  test.todo('future feature');
});

after(() => {
  assert.ok(hookOrder.includes('before'));
  assert.ok(hookOrder.includes('t1'));
  assert.ok(hookOrder.includes('t2'));
});
