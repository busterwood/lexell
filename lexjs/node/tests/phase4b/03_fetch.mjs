import http from 'node:http';

// 1. Headers API
const h = new Headers({ 'X-Foo': 'bar' });
h.append('x-foo', 'baz');
h.append('Set-Cookie', 'a=1');
h.append('Set-Cookie', 'b=2');
console.log('headers:', h.get('x-foo'), h.has('X-FOO'), JSON.stringify(h.getSetCookie()));
h.delete('x-foo');
console.log('headers_del:', h.has('x-foo'));

// 2. Response.json
const rj = Response.json({ hello: 'world' }, { status: 201 });
console.log('res_json:', rj.status, rj.ok, rj.headers.get('content-type'), await rj.text());

// 3. In-process HTTP server for fetch()
const server = http.createServer((req, res) => {
  if (req.url === '/json') {
    res.writeHead(200, { 'Content-Type': 'application/json', 'X-Srv': 'ok' });
    res.end(JSON.stringify({ n: 7, s: 'hi' }));
    return;
  }
  if (req.url === '/post' && req.method === 'POST') {
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => {
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({
        token: req.headers['x-token'] || '',
        body: Buffer.concat(chunks).toString('utf8'),
      }));
    });
    return;
  }
  if (req.url === '/redir') {
    res.writeHead(302, { Location: '/json' });
    res.end();
    return;
  }
  if (req.url.startsWith('/item/')) {
    res.writeHead(200, { 'Content-Type': 'text/plain' });
    res.end('item:' + req.url.slice(6));
    return;
  }
  if (req.url === '/slow') {
    const t = setTimeout(() => {
      if (!res.headersSent) { res.writeHead(200); res.end('late'); }
    }, 5000);
    req.socket.on('close', () => clearTimeout(t));
    return;
  }
  res.writeHead(404);
  res.end('missing');
});

await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
const base = `http://127.0.0.1:${server.address().port}`;

// GET JSON
const f1 = await fetch(`${base}/json`);
console.log('fetch_get:', f1.status, f1.ok, f1.headers.get('x-srv'), JSON.stringify(await f1.json()));

// POST with headers + body
const f2 = await fetch(`${base}/post`, {
  method: 'POST',
  headers: { 'X-Token': 'secret123', 'Content-Type': 'text/plain' },
  body: 'hello-fetch',
});
console.log('fetch_post:', f2.status, JSON.stringify(await f2.json()));

// Redirect follow
const f3 = await fetch(`${base}/redir`);
console.log('fetch_redir_follow:', f3.status, f3.redirected, JSON.stringify(await f3.json()));

// Redirect manual
const f4 = await fetch(`${base}/redir`, { redirect: 'manual' });
console.log('fetch_redir_manual:', f4.status, f4.headers.get('location'));

// Concurrent Promise.all
const conc = await Promise.all([1, 2, 3, 4, 5].map(async (i) => (await fetch(`${base}/item/${i}`)).text()));
console.log('fetch_conc:', conc.join(','));

// AbortController cancelling slow request
const ac = new AbortController();
setTimeout(() => ac.abort(), 30);
let abortedName = '';
try {
  await fetch(`${base}/slow`, { signal: ac.signal });
} catch (e) {
  abortedName = e.name;
}
console.log('fetch_abort:', abortedName);

await new Promise((resolve) => server.close(resolve));
console.log('ALL_4B_03_OK');
