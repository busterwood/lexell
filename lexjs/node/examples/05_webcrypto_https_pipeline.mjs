// 05_webcrypto_https_pipeline.mjs
// Pure-Lexell HTTPS server + WebCrypto (AES-GCM encrypt/decrypt + HMAC-SHA256 sign/verify)
// + https.request / URL / TextEncoder / TextDecoder.

import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import https from 'node:https';
import os from 'node:os';
import path from 'node:path';

const enc = new TextEncoder();
const dec = new TextDecoder();

// Prepare self-signed cert in temp dir (reuse env vars if provided)
let tmpDir = '';
let certPath = process.env.TEST_CERT_PATH || '';
let keyPath = process.env.TEST_KEY_PATH || '';
if (!certPath || !keyPath) {
  tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'lexnode-ex05-'));
  certPath = path.join(tmpDir, 'cert.pem');
  keyPath = path.join(tmpDir, 'key.pem');
  execFileSync('openssl', [
    'req', '-x509', '-newkey', 'ec', '-pkeyopt', 'ec_paramgen_curve:prime256v1',
    '-keyout', keyPath, '-out', certPath,
    '-days', '1', '-nodes', '-subj', '/CN=127.0.0.1',
  ], { stdio: 'ignore' });
}

const cert = fs.readFileSync(certPath);
const key = fs.readFileSync(keyPath);

// Deterministic keys/IV for reproducible output across runtimes
const aesRawKey = new Uint8Array(32);
for (let i = 0; i < 32; i++) aesRawKey[i] = (i * 7 + 3) & 0xff;
const hmacRawKey = new Uint8Array(32);
for (let i = 0; i < 32; i++) hmacRawKey[i] = (i * 11 + 5) & 0xff;
const iv = new Uint8Array(12);
for (let i = 0; i < 12; i++) iv[i] = i + 1;

const aesKey = await crypto.subtle.importKey('raw', aesRawKey, { name: 'AES-GCM' }, false, ['encrypt', 'decrypt']);
const hmacKey = await crypto.subtle.importKey('raw', hmacRawKey, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign', 'verify']);

const server = https.createServer({ key, cert }, (req, res) => {
  const chunks = [];
  req.on('data', (c) => chunks.push(c));
  req.on('end', async () => {
    try {
      const envelope = JSON.parse(Buffer.concat(chunks).toString('utf8'));
      const ct = Buffer.from(envelope.ct, 'base64');
      const sig = Buffer.from(envelope.sig, 'base64');
      const nonce = Buffer.from(envelope.iv, 'base64');

      const sigOk = await crypto.subtle.verify('HMAC', hmacKey, sig, ct);
      const ptBuf = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: nonce }, aesKey, ct);
      const pt = dec.decode(new Uint8Array(ptBuf));

      const reply = JSON.stringify({ verified: sigOk, echoed: pt.toUpperCase() });
      res.writeHead(200, { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(reply) });
      res.end(reply);
    } catch (err) {
      res.writeHead(400, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ error: err.message }));
    }
  });
});

try {
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  const target = new URL(`https://127.0.0.1:${port}/secure`);

  const plaintext = enc.encode('hello quantum-ready https pipeline');
  const ctBuf = await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, aesKey, plaintext);
  const ctBytes = new Uint8Array(ctBuf);
  const sigBuf = await crypto.subtle.sign('HMAC', hmacKey, ctBytes);
  const sigBytes = new Uint8Array(sigBuf);

  const body = JSON.stringify({
    iv: Buffer.from(iv).toString('base64'),
    ct: Buffer.from(ctBytes).toString('base64'),
    sig: Buffer.from(sigBytes).toString('base64'),
  });

  const resp = await new Promise((resolve, reject) => {
    const req = https.request({
      hostname: target.hostname,
      port: Number(target.port),
      path: target.pathname,
      method: 'POST',
      rejectUnauthorized: false,
      headers: {
        'Content-Type': 'application/json',
        'Content-Length': Buffer.byteLength(body),
      },
    }, (res) => {
      const parts = [];
      res.on('data', (c) => parts.push(c));
      res.on('end', () => resolve({ status: res.statusCode, body: Buffer.concat(parts).toString('utf8') }));
    });
    req.on('error', reject);
    req.end(body);
  });

  console.log('status:', resp.status);
  console.log('ct_b64_len:', Buffer.from(ctBytes).toString('base64').length);
  console.log('sig_hex_prefix:', Buffer.from(sigBytes).toString('hex').slice(0, 16));
  console.log('response:', resp.body);
} finally {
  await new Promise((resolve) => server.close(resolve));
  if (tmpDir) fs.rmSync(tmpDir, { recursive: true, force: true });
}
