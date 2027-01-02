import { AsyncLocalStorage } from 'node:async_hooks';
import http from 'node:http';
import Koa from 'koa';
import YAML from 'yaml';
import { z } from 'zod';

const yamlConfig = `
service:
  name: lexnode-api
  version: 2
  tags:
    - fast
    - pure-js
limits:
  maxItems: 5
  allowGuest: false
routes:
  health: /health
  items: /items
`;

const ConfigSchema = z.object({
  service: z.object({
    name: z.string().min(1),
    version: z.number().int().positive(),
    tags: z.array(z.string()).min(1),
  }),
  limits: z.object({
    maxItems: z.number().int().min(1).max(100),
    allowGuest: z.boolean(),
  }),
  routes: z.object({
    health: z.string().startsWith('/'),
    items: z.string().startsWith('/'),
  }),
});

const ItemSchema = z.object({
  title: z.string().min(2).max(40),
  qty: z.number().int().min(1).max(99),
  priority: z.enum(['low', 'med', 'high']).default('med'),
});

const config = ConfigSchema.parse(YAML.parse(yamlConfig));
const als = new AsyncLocalStorage();
const items = [];
const app = new Koa();

function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => {
      try {
        const raw = Buffer.concat(chunks).toString('utf8');
        resolve(raw ? JSON.parse(raw) : {});
      } catch (e) {
        reject(e);
      }
    });
    req.on('error', reject);
  });
}

// Middleware 1: trace ID via AsyncLocalStorage
app.use(async (ctx, next) => {
  const traceId = ctx.get('x-trace-id') || 'none';
  await als.run({ traceId }, async () => {
    await next();
    const store = als.getStore();
    ctx.set('x-trace-echo', store.traceId);
  });
});

// Middleware 2: routes + Zod validation
app.use(async (ctx) => {
  const traceId = als.getStore()?.traceId || 'missing';
  if (ctx.method === 'GET' && ctx.path === config.routes.health) {
    ctx.body = {
      ok: true,
      service: config.service.name,
      version: config.service.version,
      tags: config.service.tags,
      traceId,
    };
    return;
  }
  if (ctx.method === 'POST' && ctx.path === config.routes.items) {
    const raw = await readJsonBody(ctx.req);
    const parsed = ItemSchema.safeParse(raw);
    if (!parsed.success) {
      ctx.status = 400;
      ctx.body = {
        ok: false,
        traceId,
        issues: parsed.error.issues.map((i) => ({ path: i.path.join('.'), code: i.code })),
      };
      return;
    }
    const created = { id: items.length + 1, ...parsed.data };
    items.push(created);
    ctx.status = 201;
    ctx.body = { ok: true, traceId, item: created };
    return;
  }
  if (ctx.method === 'GET' && ctx.path === config.routes.items) {
    ctx.body = { ok: true, traceId, count: items.length, items };
    return;
  }
  ctx.status = 404;
  ctx.body = { ok: false, traceId, error: 'not found' };
});

const server = http.createServer(app.callback());
await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
const { port } = server.address();
const base = `http://127.0.0.1:${port}`;

try {
  // 1. Health check
  const r1 = await fetch(`${base}/health`, { headers: { 'x-trace-id': 'tr-001' } });
  console.log('health', r1.status, r1.headers.get('x-trace-echo'), await r1.text());

  // 2. Valid POST item
  const r2 = await fetch(`${base}/items`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', 'x-trace-id': 'tr-002' },
    body: JSON.stringify({ title: 'widget', qty: 3 }),
  });
  console.log('post_ok', r2.status, r2.headers.get('x-trace-echo'), await r2.text());

  // 3. Invalid POST item (Zod validation failure)
  const r3 = await fetch(`${base}/items`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', 'x-trace-id': 'tr-003' },
    body: JSON.stringify({ title: 'x', qty: 0, priority: 'urgent' }),
  });
  console.log('post_bad', r3.status, r3.headers.get('x-trace-echo'), await r3.text());

  // 4. GET items
  const r4 = await fetch(`${base}/items`, { headers: { 'x-trace-id': 'tr-004' } });
  console.log('list', r4.status, r4.headers.get('x-trace-echo'), await r4.text());

  // 5. 404 route
  const r5 = await fetch(`${base}/nope`, { headers: { 'x-trace-id': 'tr-005' } });
  console.log('notfound', r5.status, r5.headers.get('x-trace-echo'), await r5.text());
} finally {
  server.close();
}
