import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'lexepoll-'));
const target = path.join(dir, 'watched.txt');
fs.writeFileSync(target, 'v1');

const tStart = performance.now();
let elapsed = -1;
await new Promise((resolve, reject) => {
  const watcher = fs.watch(target, (evType, fname) => {
    if (elapsed < 0) {
      elapsed = performance.now() - tStart;
      watcher.close();
      console.log('watch_fired:true fast:' + (elapsed < 200));
      resolve();
    }
  });
  const timer = setTimeout(() => {
    watcher.close();
    console.log('watch_fired:false fast:false');
    resolve();
  }, 1000);
  timer.unref();
  setTimeout(() => {
    fs.writeFileSync(target, 'v2-updated');
  }, 15);
});

fs.rmSync(dir, { recursive: true, force: true });
console.log('watch_cleanup:ok');
