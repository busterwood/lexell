import { transformSync } from '@babel/core';
import presetEnv from '@babel/preset-env';

const source = `
class Counter {
  #count = 0;
  constructor(initial) {
    this.#count = initial ?? 0;
  }
  inc(delta) {
    const step = delta?.value ?? 1;
    this.#count += step;
    return this.#count;
  }
  get value() {
    return this.#count;
  }
}

const makeAdder = (base = 10) => ({ bonus, ...rest }) => {
  const extra = rest?.extra?.n ?? 0;
  return base + (bonus ?? 0) + extra;
};

async function runDemo(input) {
  const c = new Counter(input?.start);
  const v1 = c.inc({ value: 3 });
  const v2 = c.inc(null);
  const adder = makeAdder(5);
  const sum = adder({ bonus: v2, extra: { n: v1 } });
  const resolved = await Promise.resolve(sum * 2);
  return { count: c.value, sum, resolved };
}
`;

const result = transformSync(source, {
  filename: 'modern.js',
  presets: [
    [
      presetEnv,
      {
        targets: { ie: '11' },
        modules: false,
      },
    ],
  ],
  comments: false,
});

console.log('=== transpiled length ===');
console.log(result.code.length);
console.log('=== transpiled code ===');
console.log(result.code);

// Execute the transpiled ES5 output to verify runtime correctness
const fn = new Function(`${result.code}\nreturn runDemo({ start: 2 });`);
const out = await fn();
console.log('=== execution result ===');
console.log(JSON.stringify(out));
