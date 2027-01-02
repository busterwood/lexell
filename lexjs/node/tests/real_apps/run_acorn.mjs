import fs from 'node:fs';
import path from 'node:path';
import * as acorn from 'acorn';

const appDir = path.dirname(new URL(import.meta.url).pathname);

function walk(node, counts) {
  if (!node || typeof node !== 'object') return;
  if (typeof node.type === 'string') {
    counts[node.type] = (counts[node.type] || 0) + 1;
  }
  const keys = Object.keys(node);
  for (let i = 0; i < keys.length; i++) {
    const k = keys[i];
    if (k === 'loc' || k === 'start' || k === 'end' || k === 'range') continue;
    const v = node[k];
    if (Array.isArray(v)) {
      for (let j = 0; j < v.length; j++) walk(v[j], counts);
    } else if (v && typeof v === 'object' && typeof v.type === 'string') {
      walk(v, counts);
    }
  }
}

const targets = [
  'node_modules/acorn/dist/acorn.js',
  'node_modules/marked/lib/marked.umd.js',
];

for (const rel of targets) {
  const full = path.join(appDir, rel);
  const src = fs.readFileSync(full, 'utf8');
  const ast = acorn.parse(src, { ecmaVersion: 2022, sourceType: 'script' });
  const counts = {};
  walk(ast, counts);
  const keys = Object.keys(counts).sort();
  let total = 0;
  for (const k of keys) total += counts[k];
  console.log(`${rel}: bytes=${src.length} total_nodes=${total} distinct_types=${keys.length}`);
  console.log('  counts:', keys.map((k) => `${k}=${counts[k]}`).join(','));
}
