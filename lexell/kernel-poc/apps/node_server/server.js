'use strict';

const http = require('node:http');
const crypto = require('node:crypto');
const fs = require('node:fs/promises');
const os = require('node:os');

const PORT = Number(process.env.PORT || 3000);
const HOST = process.env.HOST || '127.0.0.1';
const TMP_FILE = '/mnt/node_tmp.dat';

function runSieveAndChecksum(limit) {
  const n = Math.max(2, Math.min(200000, limit | 0));
  const isPrime = new Uint8Array(n + 1);
  isPrime.fill(1);
  isPrime[0] = 0;
  isPrime[1] = 0;

  for (let i = 2; i * i <= n; i++) {
    if (isPrime[i]) {
      for (let j = i * i; j <= n; j += i) {
        isPrime[j] = 0;
      }
    }
  }

  let primes = 0;
  let checksum = 0;
  for (let p = 2; p <= n; p++) {
    if (isPrime[p]) {
      primes++;
      checksum = (Math.imul(checksum, 131) + p) >>> 0;
    }
  }
  return { n, primes, checksum };
}

function sendJson(res, status, obj, closeConn = false) {
  const payload = JSON.stringify(obj);
  const headers = {
    'Content-Type': 'application/json',
    'Content-Length': Buffer.byteLength(payload),
  };
  if (closeConn) {
    headers['Connection'] = 'close';
  }
  res.writeHead(status, headers);
  res.end(payload);
}

const server = http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url || '/', `http://${req.headers.host || '127.0.0.1'}`);

    if (req.method === 'GET' && url.pathname === '/health') {
      return sendJson(res, 200, {
        status: 'ok',
        node_version: process.version,
        arch: process.arch,
        totalmem: os.totalmem(),
        cpus: os.cpus().length,
      });
    }

    if (req.method === 'GET' && url.pathname === '/jit') {
      const nParam = Number(url.searchParams.get('n') || '5000');
      const n = Number.isFinite(nParam) ? nParam : 5000;
      const result = runSieveAndChecksum(n);
      return sendJson(res, 200, result);
    }

    if (req.method === 'POST' && url.pathname === '/hash') {
      const chunks = [];
      for await (const chunk of req) {
        chunks.push(chunk);
      }
      const body = Buffer.concat(chunks);
      await fs.writeFile(TMP_FILE, body);
      const readBack = await fs.readFile(TMP_FILE);
      const sha256 = crypto.createHash('sha256').update(readBack).digest('hex');
      await fs.unlink(TMP_FILE);
      return sendJson(res, 200, {
        len: readBack.length,
        sha256,
      });
    }

    if (req.method === 'POST' && url.pathname === '/shutdown') {
      const payload = JSON.stringify({ status: 'shutting_down' });
      res.writeHead(200, {
        'Content-Type': 'application/json',
        'Content-Length': Buffer.byteLength(payload),
        'Connection': 'close',
      });
      res.end(payload, () => {
        if (typeof server.closeIdleConnections === 'function') {
          server.closeIdleConnections();
        }
        server.close(() => {
          process.stdout.write('[node_server] shutdown complete\n');
          process.exit(0);
        });
      });
      return;
    }

    sendJson(res, 404, { error: 'not_found' });
  } catch (err) {
    sendJson(res, 500, { error: String(err && err.message ? err.message : err) });
  }
});

server.listen(PORT, HOST, () => {
  process.stdout.write(`[node_server] listening on ${HOST}:${PORT} (${process.version})\n`);
});
