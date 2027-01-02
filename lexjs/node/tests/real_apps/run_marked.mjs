import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { marked } from 'marked';

const repoRoot = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../../../..');
const outDir = process.argv[2] || '';

const files = ['LEXJS.md', 'README.md'];
for (const name of files) {
  const fullPath = path.join(repoRoot, name);
  const md = fs.readFileSync(fullPath, 'utf8');
  const html = marked.parse(md);
  const sha = crypto.createHash('sha256').update(html).digest('hex');
  console.log(`${name}: md_bytes=${Buffer.byteLength(md)} html_bytes=${Buffer.byteLength(html)} sha256=${sha}`);
  if (outDir) {
    fs.mkdirSync(outDir, { recursive: true });
    fs.writeFileSync(path.join(outDir, name + '.html'), html, 'utf8');
  }
}
