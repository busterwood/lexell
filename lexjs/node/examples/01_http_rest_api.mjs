// 01_http_rest_api.mjs
// Standalone JSON REST API server with gzip compression (node:zlib),
// temp-file persistence (node:fs/promises), and an in-process fetch() client.

import http from 'node:http';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import zlib from 'node:zlib';

const tmpDir = await fs.mkdtemp(path.join(os.tmpdir(), 'lexnode-ex01-'));
const dbFile = path.join(tmpDir, 'items.json');
let nextId = 1;
const items = [];

async function saveDb() {
  await fs.writeFile(dbFile, JSON.stringify(items), 'utf8');
}

function sendJson(req, res, status, payload) {
  const body = Buffer.from(JSON.stringify(payload), 'utf8');
  const accept = String(req.headers['accept-encoding'] || '');
  if (accept.includes('gzip')) {
    const gz = zlib.gzipSync(body);
    res.writeHead(status, {
      'Content-Type': 'application/json',
      'Content-Encoding': 'gzip',
      'Content-Length': String(gz.length),
    });
    res.end(gz);
  } else {
    res.writeHead(status, {
      'Content-Type': 'application/json',
      'Content-Length': String(body.length),
    });
    res.end(body);
  }
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => resolve(Buffer.concat(chunks).toString('utf8')));
    req.on('error', reject);
  });
}

const server = http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url, 'http://127.0.0.1');
    if (req.method === 'GET' && url.pathname === '/items') {
      sendJson(req, res, 200, { items });
      return;
    }
    if (req.method === 'POST' && url.pathname === '/items') {
      const data = JSON.parse(await readBody(req));
      const item = { id: nextId++, name: String(data.name || '') };
      items.push(item);
      await saveDb();
      sendJson(req, res, 201, item);
      return;
    }
    if (req.method === 'DELETE' && url.pathname.startsWith('/items/')) {
      const id = Number(url.pathname.slice('/items/'.length));
      const idx = items.findIndex((x) => x.id === id);
      if (idx === -1) {
        sendJson(req, res, 404, { error: 'not found' });
        return;
      }
      const [removed] = items.splice(idx, 1);
      await saveDb();
      sendJson(req, res, 200, { deleted: removed });
      return;
    }
    sendJson(req, res, 404, { error: 'route not found' });
  } catch (err) {
    sendJson(req, res, 500, { error: err.message });
  }
});

await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
const { port } = server.address();
const base = `http://127.0.0.1:${port}`;

try {
  // 1. Create two items
  const r1 = await fetch(`${base}/items`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ name: 'widget' }),
  });
  console.log('POST #1:', r1.status, JSON.stringify(await r1.json()));

  const r2 = await fetch(`${base}/items`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ name: 'gadget' }),
  });
  console.log('POST #2:', r2.status, JSON.stringify(await r2.json()));

  // 2. Request gzip-compressed list via raw http.get to verify Content-Encoding: gzip directly
  const gzResult = await new Promise((resolve, reject) => {
    http.get(
      { hostname: '127.0.0.1', port, path: '/items', headers: { 'Accept-Encoding': 'gzip' } },
      (res) => {
        const parts = [];
        res.on('data', (c) => parts.push(c));
        res.on('end', () => {
          const raw = Buffer.concat(parts);
          const inflated = zlib.gunzipSync(raw).toString('utf8');
          resolve({ status: res.statusCode, enc: res.headers['content-encoding'], body: inflated });
        });
      },
    ).on('error', reject);
  });
  console.log('GET (gzip):', gzResult.status, gzResult.enc, gzResult.body);

  // 3. Delete item #1
  const rDel = await fetch(`${base}/items/1`, { method: 'DELETE' });
  console.log('DELETE #1:', rDel.status, JSON.stringify(await rDel.json()));

  // 4. Verify persistence on disk matches GET /items
  const persisted = JSON.parse(await fs.readFile(dbFile, 'utf8'));
  const rList = await fetch(`${base}/items`);
  const fetched = await rList.json();
  console.log('persisted_match:', JSON.stringify(persisted) === JSON.stringify(fetched.items));
  console.log('remaining:', JSON.stringify(fetched.items));

  // 5. Missing item returns 404
  const r404 = await fetch(`${base}/items/999`, { method: 'DELETE' });
  console.log('DELETE #999:', r404.status);
} finally {
  await new Promise((resolve) => server.close(resolve));
  await fs.rm(tmpDir, { recursive: true, force: true });
}
