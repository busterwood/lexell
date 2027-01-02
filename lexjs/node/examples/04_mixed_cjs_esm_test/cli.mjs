import { execFileSync } from 'node:child_process';
import { formatSummary } from './lib/format.mjs';

const args = process.argv.slice(2);
if (args[0] === '--child') {
  console.log(formatSummary(Number(args[1]), Number(args[2]), Number(args[3])));
} else {
  const selfUrl = new URL(import.meta.url);
  const out = execFileSync(process.execPath, [selfUrl.pathname, '--child', '19', '23', '6'], {
    encoding: 'utf8',
  }).trim();
  console.log('child_output:', out);
}
