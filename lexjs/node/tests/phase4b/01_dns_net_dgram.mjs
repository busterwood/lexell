import dns from 'node:dns';
import dnsPromises from 'node:dns/promises';
import net from 'node:net';
import dgram from 'node:dgram';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import assert from 'node:assert/strict';

// 1. net.isIP / isIPv4 / isIPv6
console.log('isIP:', [
  net.isIP('127.0.0.1'),
  net.isIP('::1'),
  net.isIP('0.0.0.0'),
  net.isIP('2001:db8::1'),
  net.isIP('localhost'),
  net.isIP('256.1.1.1'),
  net.isIP(''),
  net.isIPv4('192.168.1.1'),
  net.isIPv6('::1'),
  net.isIPv4('::1'),
  net.isIPv6('127.0.0.1'),
].join(','));

// 2. dns.lookup & dns.promises.lookup
await new Promise((resolve, reject) => {
  dns.lookup('127.0.0.1', (err, addr, fam) => {
    if (err) return reject(err);
    console.log('dns_lit:', addr, fam);
    resolve();
  });
});

await new Promise((resolve, reject) => {
  dns.lookup('::1', { family: 6 }, (err, addr, fam) => {
    if (err) return reject(err);
    console.log('dns_v6:', addr, fam);
    resolve();
  });
});

const lh = await dnsPromises.lookup('localhost', { family: 4 });
console.log('dns_p_localhost4:', lh.address, lh.family);

const lhAll = await dnsPromises.lookup('localhost', { all: true });
console.log('dns_p_all_has_v4:', lhAll.some(r => r.address === '127.0.0.1' && r.family === 4));

// 3. TCP echo server + multiple concurrent clients + half-close + 256 KB integrity
await new Promise((resolve, reject) => {
  const srv = net.createServer({ allowHalfOpen: true }, (sock) => {
    sock.on('data', (chunk) => sock.write(chunk));
    sock.on('end', () => sock.end());
    sock.on('error', reject);
  });
  srv.listen(0, '127.0.0.1', async () => {
    try {
      const addr = srv.address();
      assert.equal(addr.family, 'IPv4');
      assert.equal(addr.address, '127.0.0.1');
      assert.ok(addr.port > 0);

      // 4 concurrent echo clients
      const results = await Promise.all([0, 1, 2, 3].map((id) => new Promise((res, rej) => {
        const c = net.connect(addr.port, '127.0.0.1');
        const chunks = [];
        c.on('connect', () => {
          c.write(`hello-${id}-`);
          c.end('done');
        });
        c.on('data', (d) => chunks.push(d));
        c.on('end', () => res(Buffer.concat(chunks).toString('utf8')));
        c.on('error', rej);
      })));
      console.log('tcp_multi:', results.join('|'));

      // 256 KB payload integrity
      const big = Buffer.alloc(256 * 1024);
      for (let i = 0; i < big.length; i++) big[i] = (i * 31 + 17) & 0xff;
      const echoed = await new Promise((res, rej) => {
        const c = net.createConnection({ port: addr.port, host: '127.0.0.1' });
        const chunks = [];
        c.on('connect', () => {
          for (let off = 0; off < big.length; off += 32768) {
            c.write(big.subarray(off, off + 32768));
          }
          c.end();
        });
        c.on('data', (d) => chunks.push(d));
        c.on('end', () => res(Buffer.concat(chunks)));
        c.on('error', rej);
      });
      console.log('tcp_256k_ok:', echoed.length === big.length && echoed.equals(big));

      srv.close(() => resolve());
    } catch (e) {
      srv.close();
      reject(e);
    }
  });
});

// 4. Unix domain socket server + client
const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'lexnode-unix-'));
const sockPath = path.join(tmpDir, 'echo.sock');
try {
  await new Promise((resolve, reject) => {
    const srv = net.createServer((s) => {
      s.on('data', (d) => s.end(Buffer.concat([Buffer.from('unix:'), d])));
    });
    srv.listen(sockPath, () => {
      assert.equal(srv.address(), sockPath);
      const c = net.connect(sockPath);
      const chunks = [];
      c.on('connect', () => c.end('ping'));
      c.on('data', (d) => chunks.push(d));
      c.on('end', () => {
        console.log('unix_echo:', Buffer.concat(chunks).toString('utf8'));
        srv.close(() => resolve());
      });
      c.on('error', reject);
    });
  });
} finally {
  fs.rmSync(tmpDir, { recursive: true, force: true });
}

// 5. UDP (dgram udp4) request/reply
await new Promise((resolve, reject) => {
  const srv = dgram.createSocket('udp4');
  const cli = dgram.createSocket('udp4');
  srv.on('message', (msg, rinfo) => {
    const reply = Buffer.from('pong:' + msg.toString('utf8'));
    srv.send(reply, rinfo.port, rinfo.address, (err) => {
      if (err) reject(err);
    });
  });
  srv.on('listening', () => {
    const addr = srv.address();
    cli.on('message', (msg, rinfo) => {
      console.log('udp_reply:', msg.toString('utf8'), rinfo.family, rinfo.size);
      cli.close(() => {
        srv.close(() => resolve());
      });
    });
    cli.send(Buffer.from('hello-udp'), addr.port, '127.0.0.1');
  });
  srv.bind(0, '127.0.0.1');
});

console.log('ALL_4B_01_OK');
