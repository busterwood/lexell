import fs from 'node:fs';
import fsp from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { pipeline } from 'node:stream/promises';

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'lexnode-fsa-'));

// 1. Callback APIs are genuinely async (run on subsequent turn)
const cbFile = path.join(root, 'cb.txt');
let syncDone = false;
await new Promise((resolve, reject) => {
  fs.writeFile(cbFile, 'async-cb', (err) => {
    if (err) return reject(err);
    console.log('cb_is_async:', syncDone);
    fs.readFile(cbFile, 'utf8', (err2, data) => {
      if (err2) return reject(err2);
      console.log('cb_read:', data);
      fs.stat(cbFile, (err3, st) => {
        if (err3) return reject(err3);
        console.log('cb_stat:', st.isFile(), st.size);
        resolve();
      });
    });
  });
  syncDone = true;
});

// 2. fs/promises + FileHandle
const pf = path.join(root, 'fh.txt');
const fh = await fsp.open(pf, 'w+');
await fh.writeFile('hello handle!');
const fhStr = await fsp.readFile(pf, 'utf8');
const fhStat = await fh.stat();
const small = Buffer.alloc(6);
const { bytesRead } = await fh.read(small, 0, 6, 6);
await fh.truncate(5);
const afterTrunc = await fsp.readFile(pf, 'utf8');
await fh.close();
console.log('fh:', fhStr, fhStat.size, bytesRead, small.toString('utf8'), afterTrunc);

const pMissing = await fsp.readFile(path.join(root, 'missing.txt')).then(() => 'OK', (e) => e.code);
console.log('fsp_err:', pMissing);

// 3. createReadStream / createWriteStream + pipeline on ~512 KB file
const srcBig = path.join(root, 'big_src.bin');
const dstBig = path.join(root, 'big_dst.bin');
const bigBuf = Buffer.alloc(512 * 1024);
for (let i = 0; i < bigBuf.length; i++) bigBuf[i] = (i * 31 + 17) & 0xff;
fs.writeFileSync(srcBig, bigBuf);

let sawOpen = false;
const rs = fs.createReadStream(srcBig, { highWaterMark: 32768 });
rs.on('open', () => { sawOpen = true; });
const ws = fs.createWriteStream(dstBig);
await pipeline(rs, ws);
const gotBuf = fs.readFileSync(dstBig);
console.log('stream_pipe:', sawOpen, gotBuf.length === bigBuf.length, Buffer.compare(bigBuf, gotBuf) === 0);

// Range read stream
const rangeOut = [];
for await (const chunk of fs.createReadStream(pf, { start: 1, end: 3 })) {
  rangeOut.push(chunk);
}
console.log('stream_range:', Buffer.concat(rangeOut).toString('utf8'));

// 4. fs.watch detecting a file modification and closing cleanly
const wFile = path.join(root, 'watched.txt');
fs.writeFileSync(wFile, 'v1');
const watchEvent = await new Promise((resolve, reject) => {
  const timer = setTimeout(() => {
    watcher.close();
    reject(new Error('watch timeout'));
  }, 2000);
  const watcher = fs.watch(wFile, (eventType) => {
    clearTimeout(timer);
    watcher.close();
    resolve(eventType);
  });
  setTimeout(() => {
    fs.writeFileSync(wFile, 'v2-changed');
  }, 30);
});
console.log('watch_fired:', watchEvent === 'change' || watchEvent === 'rename');

fs.rmSync(root, { recursive: true, force: true });
console.log('done:', !fs.existsSync(root));
