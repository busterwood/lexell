'use strict';
const express = require('express');

async function main() {
  const app = express();
  const log = [];

  app.use(express.json());
  app.use((req, res, next) => {
    log.push(`${req.method} ${req.path}`);
    next();
  });

  const users = new Map([
    ['1', { id: '1', name: 'Alice', role: 'admin' }],
    ['2', { id: '2', name: 'Bob', role: 'user' }],
  ]);

  app.get('/api/users', (req, res) => {
    const role = req.query.role;
    let list = Array.from(users.values());
    if (role) list = list.filter((u) => u.role === role);
    res.json({ count: list.length, users: list });
  });

  app.get('/api/users/:id', (req, res) => {
    const user = users.get(req.params.id);
    if (!user) return res.status(404).json({ error: 'User not found', id: req.params.id });
    res.json(user);
  });

  app.post('/api/users', (req, res) => {
    const body = req.body;
    if (!body || !body.name) return res.status(400).json({ error: 'name required' });
    const id = String(users.size + 1);
    const user = { id, name: body.name, role: body.role || 'user' };
    users.set(id, user);
    res.status(201).json(user);
  });

  app.get('/api/boom', (req, res, next) => {
    next(new Error('intentional failure'));
  });

  app.use((req, res) => {
    res.status(404).json({ error: 'route not found', path: req.path });
  });

  app.use((err, req, res, next) => {
    res.status(500).json({ error: err.message });
  });

  const server = app.listen(0, '127.0.0.1', async () => {
    try {
      const { port } = server.address();
      const base = `http://127.0.0.1:${port}`;

      const r1 = await fetch(`${base}/api/users`);
      console.log('GET /api/users:', r1.status, JSON.stringify(await r1.json()));

      const r2 = await fetch(`${base}/api/users?role=admin`);
      console.log('GET /api/users?role=admin:', r2.status, JSON.stringify(await r2.json()));

      const r3 = await fetch(`${base}/api/users/2`);
      console.log('GET /api/users/2:', r3.status, JSON.stringify(await r3.json()));

      const r4 = await fetch(`${base}/api/users/999`);
      console.log('GET /api/users/999:', r4.status, JSON.stringify(await r4.json()));

      const r5 = await fetch(`${base}/api/users`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ name: 'Carol', role: 'editor' }),
      });
      console.log('POST /api/users:', r5.status, JSON.stringify(await r5.json()));

      const r6 = await fetch(`${base}/api/users/3`);
      console.log('GET /api/users/3:', r6.status, JSON.stringify(await r6.json()));

      const r7 = await fetch(`${base}/api/boom`);
      console.log('GET /api/boom:', r7.status, JSON.stringify(await r7.json()));

      const r8 = await fetch(`${base}/no/such/route`);
      console.log('GET /no/such/route:', r8.status, JSON.stringify(await r8.json()));

      console.log('MIDDLEWARE_LOG:', JSON.stringify(log));
    } finally {
      server.close();
    }
  });
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
