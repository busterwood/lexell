import cp from 'node:child_process';
import assert from 'node:assert/strict';

// 1. execSync
const echoOut = cp.execSync('echo "hello from shell"', { encoding: 'utf8' });
console.log('execSync:' + echoOut.trim());

// 2. spawnSync with input, env, cwd
const trRes = cp.spawnSync('tr', ['a-z', 'A-Z'], {
  input: 'hello pipe world',
  encoding: 'utf8'
});
console.log('spawnSync_tr:' + trRes.status + ':' + trRes.stdout);

const envRes = cp.spawnSync('/bin/sh', ['-c', 'echo "$LEX_TEST_VAR"'], {
  env: { LEX_TEST_VAR: 'phase4a_env_ok' },
  encoding: 'utf8'
});
console.log('spawnSync_env:' + envRes.stdout.trim());

const cwdRes = cp.spawnSync('pwd', [], { cwd: '/tmp', encoding: 'utf8' });
console.log('spawnSync_cwd:' + cwdRes.stdout.trim());

// Non-zero exit
const failRes = cp.spawnSync('/bin/sh', ['-c', 'echo err >&2; exit 42'], { encoding: 'utf8' });
console.log('spawnSync_fail:' + failRes.status + ':' + failRes.stderr.trim());

// execSync throws on non-zero exit
let execThrewStatus = -1;
try { cp.execSync('exit 7'); } catch (e) { execThrewStatus = e.status; }
console.log('execSync_err_status:' + execThrewStatus);

// 3. execFileSync
const efOut = cp.execFileSync('echo', ['execFile', 'sync'], { encoding: 'utf8' });
console.log('execFileSync:' + efOut.trim());

// 4. Async spawn piping stdin -> tr -> stdout + exit/close ordering
await new Promise((resolve, reject) => {
  const events = [];
  const child = cp.spawn('tr', ['a-z', 'A-Z']);
  const chunks = [];
  child.stdout.on('data', (c) => chunks.push(c));
  child.on('exit', (code, sig) => events.push('exit:' + code + ':' + sig));
  child.on('close', (code, sig) => {
    events.push('close:' + code + ':' + sig);
    console.log('spawn_tr:' + Buffer.concat(chunks).toString('utf8'));
    console.log('spawn_events:' + events.join(','));
    resolve();
  });
  child.on('error', reject);
  child.stdin.write('async ');
  child.stdin.write('epoll ');
  child.stdin.end('pipes!');
});

// 5. Concurrent spawn + timer proving non-blocking epoll!
await new Promise((resolve, reject) => {
  let timerFiredWhileChildRunning = false;
  let childDone = false;
  const child = cp.spawn('sleep', ['0.15']);
  setTimeout(() => {
    if (!childDone) timerFiredWhileChildRunning = true;
  }, 30);
  child.on('close', (code) => {
    childDone = true;
    console.log('nonblocking_epoll:' + (timerFiredWhileChildRunning && code === 0));
    resolve();
  });
  child.on('error', reject);
});

// 6. exec & execFile async
await new Promise((resolve, reject) => {
  cp.exec('echo "exec_async_ok"', (err, stdout, stderr) => {
    if (err) return reject(err);
    console.log('exec_async:' + stdout.trim());
    resolve();
  });
});

await new Promise((resolve, reject) => {
  cp.execFile('echo', ['execFile_async_ok'], (err, stdout) => {
    if (err) return reject(err);
    console.log('execFile_async:' + stdout.trim());
    resolve();
  });
});

// 7. kill('SIGTERM')
await new Promise((resolve, reject) => {
  const child = cp.spawn('sleep', ['5']);
  setTimeout(() => {
    const ok = child.kill('SIGTERM');
    assert.ok(ok);
  }, 20);
  child.on('close', (code, sig) => {
    console.log('kill_sigterm:' + sig + ':killed=' + child.killed);
    resolve();
  });
  child.on('error', reject);
});
