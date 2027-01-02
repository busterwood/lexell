import http from 'node:http';
import assert from 'node:assert/strict';

function httpReq(opts, body) {
  return new Promise((resolve, reject) => {
    const req = http.request(opts, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => resolve({
        statusCode: res.statusCode,
        headers: res.headers,
        body: Buffer.concat(chunks).toString('utf8'),
      }));
    });
    req.on('error', reject);
    if (body !== undefined) req.write(body);
    req.end();
  });
}

const server = http.createServer((req, res) => {
  if (req.method === 'GET' && req.url === '/json') {
    const payload = JSON.stringify({ ok: true, msg: 'hello', v: 42 });
    res.writeHead(200, {
      'Content-Type': 'application/json',
      'X-Custom': 'alpha',
      'Set-Cookie': ['a=1', 'b=2'],
    });
    res.end(payload);
    return;
  }
  if (req.method === 'POST' && req.url === '/echo') {
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => {
      const body = Buffer.concat(chunks);
      res.writeHead(201, { 'Content-Type': 'text/plain', 'X-Len': String(body.length) });
      res.end(body);
    });
    return;
  }
  if (req.method === 'GET' && req.url === '/chunked') {
    res.writeHead(200, { 'Content-Type': 'text/plain' });
    res.write('part1-');
    res.write('part2-');
    res.end('part3');
    return;
  }
  if (req.method === 'HEAD' && req.url === '/head') {
    res.writeHead(200, { 'Content-Length': '123', 'X-Head': 'yes' });
    res.end();
    return;
  }
  res.writeHead(404, { 'Content-Type': 'text/plain' });
  res.end('nope');
});

await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
const port = server.address().port;

// 1. GET JSON + multi Set-Cookie
const r1 = await httpReq({ hostname: '127.0.0.1', port, path: '/json', method: 'GET' });
console.log('get_json:', r1.statusCode, r1.headers['x-custom'], JSON.stringify(r1.headers['set-cookie']), r1.body);

// 2. POST streaming echo
const r2 = await httpReq({ hostname: '127.0.0.1', port, path: '/echo', method: 'POST', headers: { 'Content-Type': 'text/plain' } }, 'streamed-payload-123');
console.log('post_echo:', r2.statusCode, r2.headers['x-len'], r2.body);

// 3. Chunked response
const r3 = await httpReq({ hostname: '127.0.0.1', port, path: '/chunked', method: 'GET' });
console.log('chunked:', r3.statusCode, r3.body);

// 4. HEAD response
const r4 = await httpReq({ hostname: '127.0.0.1', port, path: '/head', method: 'HEAD' });
console.log('head:', r4.statusCode, r4.headers['x-head'], r4.headers['content-length'], r4.body.length);

// 5. 404
const r5 = await new Promise((resolve, reject) => {
  http.get(`http://127.0.0.1:${port}/missing`, (res) => {
    const chunks = [];
    res.on('data', (c) => chunks.push(c));
    res.on('end', () => resolve({ status: res.statusCode, body: Buffer.concat(chunks).toString('utf8') }));
  }).on('error', reject);
});
console.log('not_found:', r5.status, r5.body);

// 6. Verify HTTP exports
console.log('exports:', Array.isArray(http.METHODS), typeof http.STATUS_CODES[200], http.STATUS_CODES[404]);

await new Promise((resolve) => server.close(resolve));
console.log('ALL_4B_02_OK');
