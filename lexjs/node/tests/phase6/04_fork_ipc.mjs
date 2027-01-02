import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { fork } from 'node:child_process';

const dir = path.dirname(fileURLToPath(import.meta.url));
const childPath = path.join(dir, '04_fork_child.mjs');

const child = fork(childPath, [], { stdio: 'inherit' });
const log = [];

await new Promise((resolve, reject) => {
  child.on('error', reject);
  child.on('message', (msg) => {
    if (msg.reply !== undefined) {
      log.push('reply:' + msg.reply + ':' + msg.tag);
      child.send({ cmd: 'done' });
    } else if (msg.summary !== undefined) {
      log.push('summary:' + msg.summary);
    }
  });
  child.on('exit', (code) => {
    log.push('exit:' + code);
    resolve();
  });
  child.send({ cmd: 'echo', value: 21 });
});

console.log('ipc connected after exit:', child.connected);
console.log('ipc log:', log.join(','));
