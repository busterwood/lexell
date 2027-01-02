import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { describe, it } from 'node:test';
import { formatSummary, math } from './lib/format.mjs';

const cliPath = new URL('./cli.mjs', import.meta.url).pathname;

describe('mixed CJS + ESM project', () => {
  it('calls CommonJS math helpers from ESM', () => {
    assert.equal(math.add(10, 32), 42);
    assert.equal(math.factorial(5), 120);
  });

  it('formats summary string', () => {
    assert.equal(formatSummary(3, 4, 5), 'sum(3,4)=7 fact(5)=120');
  });

  it('runs cli.mjs via child_process', () => {
    const out = execFileSync(process.execPath, [cliPath], { encoding: 'utf8' }).trim();
    assert.equal(out, 'child_output: sum(19,23)=42 fact(6)=720');
  });
});
