import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { minify } from 'terser';

const here = dirname(fileURLToPath(import.meta.url));
const inputPath = join(here, 'node_modules/marked/lib/marked.umd.js');
const input = readFileSync(inputPath, 'utf8');

const result = await minify(input, {
  compress: {
    passes: 2,
    ecma: 2020,
  },
  mangle: {
    toplevel: false,
  },
  format: {
    comments: false,
  },
});

const out = result.code || '';
const hash = createHash('sha256').update(out).digest('hex');
console.log(`input_bytes=${Buffer.byteLength(input)}`);
console.log(`output_bytes=${Buffer.byteLength(out)}`);
console.log(`ratio=${(Buffer.byteLength(out) / Buffer.byteLength(input)).toFixed(4)}`);
console.log(`sha256=${hash}`);
