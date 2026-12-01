import fs from 'node:fs';
import { performance } from 'node:perf_hooks';

const path = process.argv[2];
const reps = parseInt(process.argv[3] || '5', 10);
const text = fs.readFileSync(path, 'utf8');

function bestOf(n, fn) {
  let best = Infinity;
  let res;
  for (let i = 0; i < n; i++) {
    const t0 = performance.now();
    res = fn();
    const dt = performance.now() - t0;
    if (dt < best) best = dt;
  }
  return [res, best];
}

function report(step, size, ms) {
  console.log(`${step} ${size} ${ms.toFixed(2)}`);
}

const [v, tParse] = bestOf(reps, () => JSON.parse(text));
report('parse', v.length, tParse);

const [compact, tCompact] = bestOf(reps, () => JSON.stringify(v));
report('compact', Buffer.byteLength(compact, 'utf8'), tCompact);

const [pretty, tPretty] = bestOf(reps, () => JSON.stringify(v, null, 2));
report('pretty', Buffer.byteLength(pretty, 'utf8'), tPretty);

const [qty, tQuery] = bestOf(reps, () => {
  let sum = 0;
  for (let i = 0; i < v.length; i++) {
    const items = v[i].items;
    for (let j = 0; j < items.length; j++) {
      sum += items[j].qty;
    }
  }
  return sum;
});
report('query', qty, tQuery);
report('visit', qty, tQuery);
