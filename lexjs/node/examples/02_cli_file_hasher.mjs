// 02_cli_file_hasher.mjs
// Streaming CLI file processor using node:util parseArgs, node:fs streams,
// node:crypto SHA-256 streaming hash, node:zlib gzip/gunzip, and node:stream/promises pipeline.

import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { pipeline } from 'node:stream/promises';
import { parseArgs } from 'node:util';
import zlib from 'node:zlib';

const { values } = parseArgs({
  args: process.argv.slice(2),
  options: {
    input: { type: 'string', short: 'i' },
    lines: { type: 'string', short: 'n', default: '200' },
  },
  strict: true,
});

const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'lexnode-ex02-'));
try {
  let srcPath = values.input;
  if (!srcPath) {
    srcPath = path.join(tmpDir, 'sample.txt');
    const count = Number(values.lines);
    const out = [];
    for (let i = 0; i < count; i++) {
      out.push(`line=${String(i).padStart(4, '0')} payload=lexnode-streaming-hash-demo`);
    }
    fs.writeFileSync(srcPath, out.join('\n') + '\n', 'utf8');
  }

  const gzPath = path.join(tmpDir, 'sample.txt.gz');
  const restoredPath = path.join(tmpDir, 'restored.txt');

  async function sha256File(filePath) {
    const hash = crypto.createHash('sha256');
    const rs = fs.createReadStream(filePath);
    for await (const chunk of rs) {
      hash.update(chunk);
    }
    return hash.digest('hex');
  }

  // Compress via stream pipeline
  await pipeline(
    fs.createReadStream(srcPath),
    zlib.createGzip({ level: 6 }),
    fs.createWriteStream(gzPath),
  );

  // Decompress via stream pipeline
  await pipeline(
    fs.createReadStream(gzPath),
    zlib.createGunzip(),
    fs.createWriteStream(restoredPath),
  );

  const origSize = fs.statSync(srcPath).size;
  const gzSize = fs.statSync(gzPath).size;
  const restoredSize = fs.statSync(restoredPath).size;

  const origHash = await sha256File(srcPath);
  const restoredHash = await sha256File(restoredPath);

  console.log('orig_size:', origSize);
  console.log('restored_size:', restoredSize);
  console.log('compressed_smaller:', gzSize < origSize);
  console.log('sha256:', origHash);
  console.log('roundtrip_match:', origHash === restoredHash && origSize === restoredSize);
} finally {
  fs.rmSync(tmpDir, { recursive: true, force: true });
}
