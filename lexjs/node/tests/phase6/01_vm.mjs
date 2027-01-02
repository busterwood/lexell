import assert from 'node:assert/strict';
import vm from 'node:vm';

// 1. runInThisContext
const r1 = vm.runInThisContext('1 + 2 * 3', { filename: 'calc.vm.js' });
console.log('runInThisContext:', r1);

// 2. createContext & isContext
const raw = { x: 10, y: 20 };
console.log('isContext before:', vm.isContext(raw));
const ctx = vm.createContext(raw);
console.log('isContext after:', vm.isContext(ctx), ctx === raw);
console.log('isContext null throws:', (() => { try { vm.isContext(null); return false; } catch (e) { return e.code === 'ERR_INVALID_ARG_TYPE'; } })());

// 3. runInContext with reads, writes, intrinsics, var, function
const r2 = vm.runInContext(
  'var sum = x + y; function mul(a, b) { return a * b + Math.min(3, 7); } z = sum * 2; mul(x, 2);',
  ctx,
  { filename: 'ctx.vm.js' }
);
console.log('runInContext:', r2, 'sum:', ctx.sum, 'z:', ctx.z, 'mul:', ctx.mul(4, 5));
console.log('globalThis leaked sum:', Object.prototype.hasOwnProperty.call(globalThis, 'sum'));

// 4. runInNewContext
const sb = { base: 100 };
const r3 = vm.runInNewContext('var doubled = base * 2; doubled + Math.round(1.6)', sb);
console.log('runInNewContext:', r3, 'doubled:', sb.doubled, 'isCtx:', vm.isContext(sb));

// 5. runInNewContext without sandbox
const r4 = vm.runInNewContext('JSON.stringify([1, 2, 3])');
console.log('runInNewContext no sandbox:', r4);

// 6. vm.Script
const script = new vm.Script('count += step; count', { filename: 'counter.js', lineOffset: 2, columnOffset: 1 });
const cctx = vm.createContext({ count: 0, step: 5 });
console.log('script 1:', script.runInContext(cctx));
console.log('script 2:', script.runInContext(cctx));
console.log('script new:', script.runInNewContext({ count: 10, step: 3 }));
console.log('script this:', new vm.Script('6 * 7').runInThisContext());

// 7. compileFunction
const fn1 = vm.compileFunction('return a + b + offset;', ['a', 'b'], {
  filename: 'compiled.js',
  contextExtensions: [{ offset: 100 }]
});
console.log('compileFunction ext:', fn1(10, 20));

const pctx = vm.createContext({ factor: 3 });
const fn2 = vm.compileFunction('return n * factor;', ['n'], { parsingContext: pctx });
console.log('compileFunction pctx:', fn2(7));

// 8. Error filename tagging check
let caught = false;
try {
  vm.runInThisContext('throw new Error("boom");', { filename: 'my-virtual-file.js' });
} catch (e) {
  caught = e.message === 'boom';
}
console.log('error caught:', caught);
assert.equal(r1, 7);
assert.equal(r2, 23);
assert.equal(r3, 202);
