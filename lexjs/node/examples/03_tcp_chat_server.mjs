// 03_tcp_chat_server.mjs
// Multi-client TCP broadcast/chat server with 3 concurrent clients using
// node:net, Buffer, node:events, and node:readline line framing.

import { EventEmitter } from 'node:events';
import net from 'node:net';
import readline from 'node:readline';

const bus = new EventEmitter();
const clients = new Map();
const serverLog = [];

const server = net.createServer((socket) => {
  const rl = readline.createInterface({ input: socket });
  let name = '';

  rl.on('line', (line) => {
    const msg = line.trim();
    if (!msg) return;
    if (msg.startsWith('HELLO ')) {
      name = msg.slice(6);
      clients.set(name, socket);
      bus.emit('join', name);
      return;
    }
    if (msg === 'QUIT') {
      rl.close();
      socket.end();
      return;
    }
    const payload = `[${name}] ${msg}\n`;
    serverLog.push(payload.trim());
    const buf = Buffer.from(payload, 'utf8');
    for (const [peerName, peerSock] of clients) {
      if (peerName !== name && !peerSock.destroyed) {
        peerSock.write(buf);
      }
    }
  });

  socket.on('close', () => {
    if (name) {
      clients.delete(name);
      bus.emit('leave', name);
    }
  });
  socket.on('error', () => {});
});

const joins = [];
const leaves = [];
bus.on('join', (n) => joins.push(n));
bus.on('leave', (n) => leaves.push(n));

await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
const { port } = server.address();

function connectClient(name) {
  return new Promise((resolve, reject) => {
    const received = [];
    const sock = net.connect(port, '127.0.0.1', () => {
      sock.write(`HELLO ${name}\n`);
      resolve({ name, sock, received });
    });
    const rl = readline.createInterface({ input: sock });
    rl.on('line', (l) => received.push(l));
    sock.on('error', reject);
  });
}

const c1 = await connectClient('alice');
const c2 = await connectClient('bob');
const c3 = await connectClient('carol');
const all = [c1, c2, c3];

// Wait briefly so all HELLO frames are registered on the server
await new Promise((r) => setTimeout(r, 30));

// Each client sends one message
c1.sock.write('hi from alice\n');
c2.sock.write('hi from bob\n');
c3.sock.write('hi from carol\n');

// Wait until each client has received the 2 broadcasts from the other clients
await new Promise((resolve) => {
  const timer = setInterval(() => {
    if (all.every((c) => c.received.length >= 2)) {
      clearInterval(timer);
      resolve();
    }
  }, 5);
});

for (const c of all) {
  c.sock.write('QUIT\n');
}
await new Promise((resolve) => {
  const timer = setInterval(() => {
    if (leaves.length === 3) {
      clearInterval(timer);
      resolve();
    }
  }, 5);
});

await new Promise((resolve) => server.close(resolve));

// Sort output for 100% deterministic comparison across runtimes
console.log('joins:', joins.sort().join(','));
console.log('leaves:', leaves.sort().join(','));
console.log('server_count:', serverLog.length);
for (const c of all) {
  console.log(`${c.name}_got:`, c.received.sort().join(' | '));
}
