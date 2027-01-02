const a = await Promise.resolve(42);
const b = await new Promise((r) => setTimeout(() => r('timer-ok'), 10));
const sub = await import('./tla_sub.mjs');
export const done = true;
console.log('tla_a=' + a);
console.log('tla_b=' + b);
console.log('tla_sub=' + sub.label + ':' + sub.val);
console.log('tla_done=' + done);
