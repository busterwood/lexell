import tls from 'node:tls';
import https from 'node:https';
import fs from 'node:fs';

const cert = fs.readFileSync(process.env.TEST_CERT_PATH, 'utf8');
const key = fs.readFileSync(process.env.TEST_KEY_PATH, 'utf8');

// 1. Raw TLS echo server + client (pure-Lexell TLS!)
await new Promise((resolve, reject) => {
  const srv = tls.createServer({ cert, key }, (sock) => {
    sock.on('data', (d) => sock.end(Buffer.concat([Buffer.from('tls:'), d])));
  });
  srv.on('tlsClientError', (err) => reject(err));
  srv.listen(0, '127.0.0.1', () => {
    const port = srv.address().port;
    const cli = tls.connect({ host: '127.0.0.1', port, rejectUnauthorized: false }, () => {
      console.log('tls_encrypted:', cli.encrypted, (cli.getProtocol() || '').startsWith('TLSv1.'));
      cli.end('secret-msg');
    });
    const chunks = [];
    cli.on('data', (d) => chunks.push(d));
    cli.on('end', () => {
      console.log('tls_echo:', Buffer.concat(chunks).toString('utf8'));
      srv.close(() => resolve());
    });
    cli.on('error', reject);
  });
});

// 2. HTTPS server + https.get + https.request POST
const srv2 = https.createServer({ cert, key }, (req, res) => {
  if (req.method === 'GET' && req.url === '/hello') {
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ secure: true, msg: 'ok' }));
    return;
  }
  if (req.method === 'POST' && req.url === '/echo') {
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => {
      res.writeHead(200, { 'Content-Type': 'text/plain' });
      res.end(Buffer.concat(chunks));
    });
    return;
  }
  res.writeHead(404);
  res.end('nope');
});

await new Promise((resolve) => srv2.listen(0, '127.0.0.1', resolve));
const port2 = srv2.address().port;

const hget = await new Promise((resolve, reject) => {
  https.get({ host: '127.0.0.1', port: port2, path: '/hello', rejectUnauthorized: false }, (res) => {
    const chunks = [];
    res.on('data', (c) => chunks.push(c));
    res.on('end', () => resolve({ status: res.statusCode, body: Buffer.concat(chunks).toString('utf8') }));
  }).on('error', reject);
});
console.log('https_get:', hget.status, hget.body);

const hpost = await new Promise((resolve, reject) => {
  const req = https.request({
    host: '127.0.0.1',
    port: port2,
    path: '/echo',
    method: 'POST',
    rejectUnauthorized: false,
    headers: { 'Content-Type': 'text/plain' },
  }, (res) => {
    const chunks = [];
    res.on('data', (c) => chunks.push(c));
    res.on('end', () => resolve({ status: res.statusCode, body: Buffer.concat(chunks).toString('utf8') }));
  });
  req.on('error', reject);
  req.end('https-post-body');
});
console.log('https_post:', hpost.status, hpost.body);

await new Promise((resolve) => srv2.close(resolve));
console.log('ALL_4B_04_OK');
