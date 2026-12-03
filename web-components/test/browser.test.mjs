import http from 'node:http';
import fs from 'node:fs/promises';
import path from 'node:path';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, '..');

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
};

function startTestServer() {
  const server = http.createServer(async (req, res) => {
    const urlPath = (req.url || '/').split('?')[0];

    if (urlPath === '/mock-openai/v1/chat/completions' && req.method === 'POST') {
      let body = '';
      for await (const chunk of req) body += chunk;
      const reqJson = JSON.parse(body || '{}');
      const auth = req.headers.authorization || '';
      const sysMsg = (reqJson.messages || []).find((m) => m.role === 'system')?.content || '';
      res.writeHead(200, { 'Content-Type': 'text/event-stream; charset=utf-8', 'Cache-Control': 'no-cache' });
      const reply = `Model=${reqJson.model}; AuthOK=${auth === 'Bearer test-key-123'}; HasPlan=${sysMsg.includes('Seq Scan')}\n\n\`\`\`sql\nSELECT id, customer FROM orders WHERE amount > 100;\n\`\`\``;
      const mid = Math.floor(reply.length / 2);
      res.write(`data: ${JSON.stringify({ choices: [{ delta: { content: reply.slice(0, mid) } }] })}\n\n`);
      res.write(`data: ${JSON.stringify({ choices: [{ delta: { content: reply.slice(mid) } }] })}\n\n`);
      res.write('data: [DONE]\n\n');
      res.end();
      return;
    }

    if (urlPath === '/api/orders/123' && req.method === 'POST') {
      let body = '';
      for await (const chunk of req) body += chunk;
      const data = JSON.parse(body || '{}');
      if (Number(data.limit) > 2000000) {
        res.writeHead(422, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({
          ok: false,
          message: 'Authority check failed',
          fieldErrors: { limit: 'Exceeds £2,000,000 authority' },
        }));
        return;
      }
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({
        ok: true,
        message: 'Amendment saved',
        data: { ...data, status: 'AMENDED' },
      }));
      return;
    }

    if (urlPath === '/test-harness.html') {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      res.end(`<!doctype html>
<html>
<head>
  <meta charset="utf-8" />
  <script type="importmap">{ "imports": { "bui": "/src/index.js" } }</script>
  <script type="module">import "bui";</script>
</head>
<body>
  <data-form id="f1" action="/api/orders/123" method="POST">
    <data-row limit="1250000.00" expiry="2026-09-30" counterparty="CP01" status="UNAMENDED"></data-row>
    <money-input id="m1" field="limit" currency="GBP" scale="2" label="Limit" required></money-input>
    <business-date id="d1" field="expiry" label="Expiry" required></business-date>
    <controlled-lookup id="l1" field="counterparty" label="Counterparty" required>
      <option value="CP01">Apex Clearing Ltd</option>
      <option value="CP02">Northstar Bank</option>
    </controlled-lookup>
    <transaction-submit id="sub1" confirm="Click again">Amend</transaction-submit>
  </data-form>

  <data-grid id="g1" filterable style="height:240px; width:720px;">
    <data-column field="id" label="ID" type="int" width="80"></data-column>
    <data-column field="account" label="Account" width="160"></data-column>
    <data-column field="amount" label="Amount" type="money" currency="GBP" scale="2" width="140" editable></data-column>
    <data-column field="settle" label="Settle" type="date" width="120" editable></data-column>
    <data-column field="note" label="Note" width="160" editable nullable></data-column>
    <data-row id="2" account="Fund B" amount="500.00" settle="2026-09-02" data-null="note"></data-row>
    <data-row id="10" account="Fund A" amount="1000.00" settle="2026-09-01" note="ok"></data-row>
    <data-row id="1" account="Fund C" amount="25.50" settle="2026-09-03" note="first"></data-row>
  </data-grid>

  <div style="width:600px; height:200px;">
    <split-pane id="sp1" direction="horizontal" size="220" min="150" max="400">
      <div id="left-pane">Left</div>
      <div id="right-pane">Right</div>
    </split-pane>
  </div>

  <div style="width:820px; height:320px;">
    <execution-plan id="ep1"></execution-plan>
  </div>

  <div style="width:400px; height:420px;">
    <ai-sql-chat id="chat1" storage-key="bui.test.chat"></ai-sql-chat>
  </div>
</body>
</html>`);
      return;
    }

    const safePath = path.normalize(urlPath).replace(/^(\.\.[/\\])+/, '');
    const fullPath = path.join(ROOT, safePath === '/' ? 'demo/order-amendment.html' : safePath);
    if (!fullPath.startsWith(ROOT)) {
      res.writeHead(403);
      res.end('Forbidden');
      return;
    }
    try {
      const content = await fs.readFile(fullPath);
      const ext = path.extname(fullPath);
      res.writeHead(200, { 'Content-Type': MIME[ext] || 'application/octet-stream' });
      res.end(content);
    } catch {
      res.writeHead(404);
      res.end('Not found');
    }
  });

  return new Promise((resolve) => {
    server.listen(0, '127.0.0.1', () => {
      const addr = server.address();
      resolve({ server, baseUrl: `http://127.0.0.1:${addr.port}` });
    });
  });
}

class CdpClient {
  constructor(wsUrl) {
    this.ws = new WebSocket(wsUrl);
    this.id = 0;
    this.pending = new Map();
    this.events = [];
  }

  async connect() {
    await new Promise((resolve, reject) => {
      this.ws.addEventListener('open', resolve, { once: true });
      this.ws.addEventListener('error', reject, { once: true });
    });
    this.ws.addEventListener('message', (msg) => {
      const data = JSON.parse(msg.data);
      if (data.id && this.pending.has(data.id)) {
        const { resolve, reject } = this.pending.get(data.id);
        this.pending.delete(data.id);
        if (data.error) reject(new Error(data.error.message));
        else resolve(data.result);
      } else if (data.method) {
        this.events.push(data);
      }
    });
  }

  send(method, params = {}, sessionId = undefined) {
    const id = ++this.id;
    const payload = { id, method, params };
    if (sessionId) payload.sessionId = sessionId;
    return new Promise((resolve, reject) => {
      this.pending.set(id, { resolve, reject });
      this.ws.send(JSON.stringify(payload));
    });
  }

  close() {
    this.ws.close();
  }
}

async function launchChromium() {
  const proc = spawn('chromium', [
    '--headless',
    '--no-sandbox',
    '--disable-gpu',
    '--remote-debugging-port=0',
    'about:blank',
  ]);
  let stderr = '';
  const wsUrl = await new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('Chromium start timeout: ' + stderr)), 10000);
    proc.stderr.on('data', (chunk) => {
      stderr += chunk.toString();
      const m = stderr.match(/DevTools listening on (ws:\/\/[^\s]+)/);
      if (m) {
        clearTimeout(timer);
        resolve(m[1]);
      }
    });
    proc.on('exit', (code) => {
      clearTimeout(timer);
      reject(new Error(`Chromium exited ${code}: ${stderr}`));
    });
  });
  const cdp = new CdpClient(wsUrl);
  await cdp.connect();
  return { proc, cdp };
}

async function openTab(cdp, url) {
  const { targetId } = await cdp.send('Target.createTarget', { url: 'about:blank' });
  const { sessionId } = await cdp.send('Target.attachToTarget', { targetId, flatten: true });
  await cdp.send('Page.enable', {}, sessionId);
  await cdp.send('Runtime.enable', {}, sessionId);

  const loadPromise = new Promise((resolve) => {
    const check = setInterval(() => {
      const idx = cdp.events.findIndex((e) => e.sessionId === sessionId && e.method === 'Page.loadEventFired');
      if (idx >= 0) {
        cdp.events.splice(idx, 1);
        clearInterval(check);
        resolve();
      }
    }, 15);
  });
  await cdp.send('Page.navigate', { url }, sessionId);
  await loadPromise;
  // Wait for custom elements + microtasks to hydrate
  await evalJs(cdp, sessionId, `new Promise((r) => setTimeout(r, 60))`);
  return { targetId, sessionId };
}

async function evalJs(cdp, sessionId, expression) {
  const res = await cdp.send('Runtime.evaluate', {
    expression,
    awaitPromise: true,
    returnByValue: true,
  }, sessionId);
  if (res.exceptionDetails) {
    throw new Error('Browser JS exception: ' + JSON.stringify(res.exceptionDetails));
  }
  return res.result?.value;
}

function collectConsoleErrors(cdp, sessionId) {
  return cdp.events
    .filter((e) => e.sessionId === sessionId && (
      e.method === 'Runtime.exceptionThrown' ||
      (e.method === 'Runtime.consoleAPICalled' && e.params?.type === 'error')
    ));
}

async function runTests() {
  const { server, baseUrl } = await startTestServer();
  const { proc, cdp } = await launchChromium();

  try {
    console.log('1. Testing form hydration, precision, dirty tracking, and submit...');
    const { sessionId } = await openTab(cdp, `${baseUrl}/test-harness.html`);

    const initState = await evalJs(cdp, sessionId, `(() => {
      const f = document.getElementById('f1');
      const m = document.getElementById('m1');
      const sub = document.getElementById('sub1');
      return {
        moneyDisplay: m.shadowRoot.querySelector('input').value,
        moneyValue: m.value,
        dirty: f.isDirty(),
        submitDisabled: sub.disabled,
      };
    })()`);
    assert.equal(initState.moneyDisplay, '1,250,000.00');
    assert.equal(initState.moneyValue, '1250000.00');
    assert.equal(initState.dirty, false);
    assert.equal(initState.submitDisabled, true);

    // Focus money-input -> ungrouped value; type exact 20-digit decimal; blur -> formatted
    const moneyAfterEdit = await evalJs(cdp, sessionId, `(() => {
      const f = document.getElementById('f1');
      const m = document.getElementById('m1');
      const inp = m.shadowRoot.querySelector('input');
      const sub = document.getElementById('sub1');
      inp.dispatchEvent(new FocusEvent('focus'));
      const onFocusVal = inp.value;
      inp.value = '123456789012345678.90';
      inp.dispatchEvent(new Event('input', { bubbles: true }));
      inp.dispatchEvent(new FocusEvent('blur'));
      return {
        onFocusVal,
        afterBlurDisplay: inp.value,
        canonical: m.value,
        dirty: f.isDirty(),
        dirtyFields: f.dirtyFields(),
        submitDisabled: sub.disabled,
      };
    })()`);
    assert.equal(moneyAfterEdit.onFocusVal, '1250000.00');
    assert.equal(moneyAfterEdit.afterBlurDisplay, '123,456,789,012,345,678.90');
    assert.equal(moneyAfterEdit.canonical, '123456789012345678.90');
    assert.equal(moneyAfterEdit.dirty, true);
    assert.deepEqual(moneyAfterEdit.dirtyFields, ['limit']);
    assert.equal(moneyAfterEdit.submitDisabled, false);

    // Two-click confirm + server 422 error display
    const serverErrState = await evalJs(cdp, sessionId, `(async () => {
      const f = document.getElementById('f1');
      const m = document.getElementById('m1');
      const sub = document.getElementById('sub1');
      const btn = sub.shadowRoot.querySelector('button');
      btn.click(); // 1st click enters confirming state
      const confirming1 = sub.hasAttribute('data-confirming');
      btn.click(); // 2nd click submits to /api/orders/123 (returns 422 because > 2,000,000)
      await new Promise((r) => setTimeout(r, 80));
      return {
        confirming1,
        confirmingAfter: sub.hasAttribute('data-confirming'),
        banner: f.shadowRoot.querySelector('.form-banner').textContent,
        fieldInvalid: m.hasAttribute('data-invalid'),
        fieldError: m.shadowRoot.querySelector('.error-msg').textContent,
      };
    })()`);
    assert.equal(serverErrState.confirming1, true);
    assert.equal(serverErrState.confirmingAfter, false);
    assert.equal(serverErrState.banner, 'Authority check failed');
    assert.equal(serverErrState.fieldInvalid, true);
    assert.equal(serverErrState.fieldError, 'Exceeds £2,000,000 authority');

    // Fix limit to <= 2,000,000, test business-date ArrowUp + controlled-lookup selection + 200 submit
    const successState = await evalJs(cdp, sessionId, `(async () => {
      const f = document.getElementById('f1');
      const m = document.getElementById('m1');
      const d = document.getElementById('d1');
      const l = document.getElementById('l1');
      const sub = document.getElementById('sub1');

      const mInp = m.shadowRoot.querySelector('input');
      mInp.value = '1500000';
      mInp.dispatchEvent(new Event('input', { bubbles: true }));
      mInp.dispatchEvent(new FocusEvent('blur'));

      const dInp = d.shadowRoot.querySelector('input.text-date');
      dInp.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowUp', bubbles: true }));

      const lInp = l.shadowRoot.querySelector('input');
      lInp.dispatchEvent(new FocusEvent('focus'));
      lInp.value = 'Northstar';
      lInp.dispatchEvent(new Event('input', { bubbles: true }));
      lInp.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }));

      const btn = sub.shadowRoot.querySelector('button');
      btn.click();
      btn.click();
      await new Promise((r) => setTimeout(r, 80));

      return {
        dateVal: d.value,
        lookupVal: l.value,
        statusVal: f.rowElement.getField('status'),
        dirtyAfterSave: f.isDirty(),
        submitDisabledAfterSave: sub.disabled,
        banner: f.shadowRoot.querySelector('.form-banner').textContent,
      };
    })()`);
    assert.equal(successState.dateVal, '2026-10-01');
    assert.equal(successState.lookupVal, 'CP02');
    assert.equal(successState.statusVal, 'AMENDED');
    assert.equal(successState.dirtyAfterSave, false);
    assert.equal(successState.submitDisabledAfterSave, true);
    assert.equal(successState.banner, 'Amendment saved');

    // Test invalid date validation + form.revert() restoring baseline
    const revertChecks = await evalJs(cdp, sessionId, `(() => {
      const f = document.getElementById('f1');
      const d = document.getElementById('d1');
      const dInp = d.shadowRoot.querySelector('input.text-date');
      dInp.value = '2026-02-29';
      dInp.dispatchEvent(new Event('input', { bubbles: true }));
      const invalidValid = d.validate();
      const invalidFlag = d.hasAttribute('data-invalid');
      f.revert();
      return {
        invalidValid,
        invalidFlag,
        revertedDate: d.value,
        revertedDirty: f.isDirty(),
      };
    })()`);
    assert.equal(revertChecks.invalidValid, false);
    assert.equal(revertChecks.invalidFlag, true);
    assert.equal(revertChecks.revertedDate, '2026-10-01');
    assert.equal(revertChecks.revertedDirty, false);

    console.log('2. Testing <data-grid> declarative rows, NULLs, sorting, editing, CSV/TSV...');
    const gridChecks = await evalJs(cdp, sessionId, `(() => {
      const g = document.getElementById('g1');
      const sr = g.shadowRoot;
      const initialNulls = sr.querySelectorAll('.null-pill').length;
      g.sortBy('id', 1);
      const sortedIds = Array.from(sr.querySelectorAll('.row')).map((r) => r.querySelectorAll('.cell-text')[0].textContent);

      // Keyboard navigation + Enter edit on row 0, col 2 (amount)
      const vp = sr.querySelector('.viewport');
      vp.dispatchEvent(new KeyboardEvent('keydown', { key: 'Home', bubbles: true }));
      vp.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true }));
      vp.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true }));
      vp.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }));
      const ed = sr.querySelector('.cell-editor');
      ed.value = '99.95';
      ed.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }));

      // Ctrl+0 to set note col (col 4) to NULL on row 0
      vp.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true }));
      vp.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true }));
      vp.dispatchEvent(new KeyboardEvent('keydown', { key: '0', ctrlKey: true, bubbles: true }));

      const dirtyRows = g.getDirtyRows();
      const csv = g.toCSV();

      // Test invalid edit stays in edit mode with cell-error, then Escape cancels
      vp.dispatchEvent(new KeyboardEvent('keydown', { key: 'Home', bubbles: true }));
      vp.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true }));
      vp.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true }));
      vp.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }));
      const badEd = sr.querySelector('.cell-editor');
      badEd.value = 'not-money';
      badEd.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }));
      const hasCellError = Boolean(sr.querySelector('.cell-error'));
      const stillEditing = Boolean(sr.querySelector('.cell-editor'));
      sr.querySelector('.cell-editor').dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
      const closedAfterEsc = !sr.querySelector('.cell-editor');

      // Test filter narrows rows and CSV exports filtered view
      const filterInput = sr.querySelector('.filter-input');
      filterInput.value = 'Fund A';
      filterInput.dispatchEvent(new Event('input', { bubbles: true }));
      const filteredDomRows = sr.querySelectorAll('.row').length;
      const filteredCsv = g.toCSV();
      filterInput.value = '';
      filterInput.dispatchEvent(new Event('input', { bubbles: true }));

      g.revertAll();
      const dirtyAfterRevert = g.getDirtyRows().length;

      return {
        initialNulls,
        sortedIds,
        dirtyRows,
        csv,
        hasCellError,
        stillEditing,
        closedAfterEsc,
        filteredDomRows,
        filteredCsv,
        dirtyAfterRevert,
      };
    })()`);
    assert.equal(gridChecks.initialNulls, 1);
    assert.deepEqual(gridChecks.sortedIds, ['1', '2', '10']);
    assert.equal(gridChecks.dirtyRows.length, 1);
    assert.equal(gridChecks.dirtyRows[0].current.amount, '99.95');
    assert.equal(gridChecks.dirtyRows[0].current.note, null);
    assert.match(gridChecks.csv, /1,Fund C,99\.95,2026-09-03,/);
    assert.equal(gridChecks.hasCellError, true);
    assert.equal(gridChecks.stillEditing, true);
    assert.equal(gridChecks.closedAfterEsc, true);
    assert.equal(gridChecks.filteredDomRows, 1);
    assert.match(gridChecks.filteredCsv, /Fund A/);
    assert.doesNotMatch(gridChecks.filteredCsv, /Fund C/);
    assert.equal(gridChecks.dirtyAfterRevert, 0);

    console.log('3. Testing <data-grid> virtual scroll with 10,000 rows...');
    const virtualChecks = await evalJs(cdp, sessionId, `(async () => {
      const g = document.getElementById('g1');
      const rows = [];
      for (let i = 1; i <= 10000; i += 1) {
        rows.push({ id: i, account: 'Acct ' + i, amount: (i * 1.25).toFixed(2), settle: '2026-09-30', note: i % 2 === 0 ? null : 'ok' });
      }
      g.setData({ columns: g.columns, rows });
      await new Promise((r) => setTimeout(r, 30));
      const vp = g.shadowRoot.querySelector('.viewport');
      const domCountTop = g.shadowRoot.querySelectorAll('.row').length;
      vp.scrollTop = 120000; // jump halfway down
      vp.dispatchEvent(new Event('scroll'));
      await new Promise((r) => setTimeout(r, 30));
      const domCountMid = g.shadowRoot.querySelectorAll('.row').length;
      const firstVisibleId = g.shadowRoot.querySelector('.row .cell-text').textContent;
      return {
        total: g.rowCount,
        gHeight: g.clientHeight,
        vpHeight: vp.clientHeight,
        domCountTop,
        domCountMid,
        firstVisibleId: Number(firstVisibleId),
      };
    })()`);
    assert.equal(virtualChecks.total, 10000);
    assert.ok(virtualChecks.domCountTop > 5 && virtualChecks.domCountTop < 60, `Expected windowed DOM rows, got ${JSON.stringify(virtualChecks)}`);
    assert.ok(virtualChecks.domCountMid > 5 && virtualChecks.domCountMid < 60);
    assert.ok(virtualChecks.firstVisibleId > 4000 && virtualChecks.firstVisibleId < 6000, `Expected mid-table row, got ${virtualChecks.firstVisibleId}`);

    console.log('4. Testing <split-pane> keyboard resize, anchor="secondary", collapsed, and bounds...');
    const splitChecks = await evalJs(cdp, sessionId, `(() => {
      const sp = document.getElementById('sp1');
      const div = sp.shadowRoot.querySelector('.divider');
      div.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', shiftKey: true, bubbles: true }));
      const afterRight = sp.size;
      sp.size = 50; // clamp to min=150
      const clampedMin = sp.size;
      sp.size = 900; // clamp to max=400
      const clampedMax = sp.size;

      sp.setAttribute('anchor', 'secondary');
      div.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowLeft', shiftKey: true, bubbles: true }));
      const secAfterLeft = sp.size;
      div.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true }));
      const secAfterRight = sp.size;
      sp.collapsed = true;
      const collapsedCols = sp.style.gridTemplateColumns;
      sp.collapsed = false;
      sp.removeAttribute('anchor');
      return { afterRight, clampedMin, clampedMax, secAfterLeft, secAfterRight, collapsedCols };
    })()`);
    assert.equal(splitChecks.afterRight, 260);
    assert.equal(splitChecks.clampedMin, 150);
    assert.equal(splitChecks.clampedMax, 400);
    assert.equal(splitChecks.secAfterLeft, 400); // clamped at max=400 (ArrowLeft expands secondary)
    assert.equal(splitChecks.secAfterRight, 388); // ArrowRight shrinks secondary by 12
    assert.equal(splitChecks.collapsedCols, '1fr');

    console.log('5. Testing <execution-plan> for SQL Server XML, PostgreSQL JSON, and Oracle DBMS_XPLAN...');
    const planChecks = await evalJs(cdp, sessionId, `(async () => {
      const ep = document.getElementById('ep1');
      let lastSelected = null;
      ep.addEventListener('node-select', (e) => { lastSelected = e.detail.node.name; });

      ep.setPlan({
        ok: true,
        format: 'xml',
        plan: '<ShowPlanXML><BatchSequence><Batch><Statements><StmtSimple StatementText="SELECT * FROM dbo.orders" StatementType="SELECT" StatementSubTreeCost="0.2" StatementEstRows="10"><QueryPlan><MissingIndexes><MissingIndexGroup Impact="75.0"><MissingIndex Database="[appdb]" Schema="[dbo]" Table="[orders]"><ColumnGroup Usage="EQUALITY"><Column Name="customer"/></ColumnGroup></MissingIndex></MissingIndexGroup></MissingIndexes><RelOp NodeId="0" PhysicalOp="Table Scan" LogicalOp="Table Scan" EstimateRows="10" EstimatedTotalSubtreeCost="0.2"><TableScan><Object Database="[appdb]" Schema="[dbo]" Table="[orders]"/></TableScan></RelOp></QueryPlan></StmtSimple></Statements></Batch></BatchSequence></ShowPlanXML>'
      });
      await new Promise((r) => setTimeout(r, 20));
      const xmlBadge = ep.shadowRoot.getElementById('badge-fmt').textContent;
      const xmlCards = ep.shadowRoot.querySelectorAll('.ep-card').length;
      const xmlEdges = ep.shadowRoot.querySelectorAll('.ep-edge').length;
      const missingText = ep.shadowRoot.getElementById('missing-banner').textContent;

      ep.setPlan({
        ok: true,
        format: 'json',
        plan: JSON.stringify([{
          Plan: {
            'Node Type': 'Limit', 'Total Cost': 15.0, 'Plan Rows': 5, 'Actual Rows': 2, 'Actual Total Time': 0.5, 'Actual Loops': 1,
            Plans: [{ 'Node Type': 'Seq Scan', 'Relation Name': 'orders', 'Total Cost': 15.0, 'Plan Rows': 50, 'Actual Rows': 2, 'Actual Total Time': 0.4, 'Actual Loops': 1, Filter: '(id > 0)' }]
          },
          'Planning Time': 0.1, 'Execution Time': 0.6
        }])
      });
      await new Promise((r) => setTimeout(r, 20));
      const pgCards = ep.shadowRoot.querySelectorAll('.ep-card').length;
      ep.shadowRoot.querySelectorAll('.ep-card')[1].click();
      const inspTitle = ep.shadowRoot.getElementById('insp-title').textContent;
      ep.shadowRoot.querySelector('[data-view="table"]').click();
      const tableRows = ep.shadowRoot.querySelectorAll('tbody tr').length;
      ep.shadowRoot.querySelector('[data-view="raw"]').click();
      const rawLen = ep.shadowRoot.querySelector('.ep-raw-pre').textContent.length;

      ep.setView('diagram');
      ep.setPlan({
        ok: true,
        format: 'text',
        plan: 'Plan hash value: 12345\\n----------------------------------------\\n| Id  | Operation | Name | Rows | Cost (%CPU)|\\n|   0 | SELECT STATEMENT | | 1 | 2 (0)|\\n|*  1 |  TABLE ACCESS FULL | DUAL | 1 | 2 (0)|'
      });
      const oraBadge = ep.shadowRoot.getElementById('badge-fmt').textContent;
      const oraCards = ep.shadowRoot.querySelectorAll('.ep-card').length;

      return { xmlBadge, xmlCards, xmlEdges, missingText, pgCards, lastSelected, inspTitle, tableRows, rawLen, oraBadge, oraCards };
    })()`);
    assert.equal(planChecks.xmlBadge, 'SQL SERVER XML');
    assert.equal(planChecks.xmlCards, 2);
    assert.equal(planChecks.xmlEdges, 1);
    assert.match(planChecks.missingText, /CREATE NONCLUSTERED INDEX/);
    assert.equal(planChecks.pgCards, 2);
    assert.equal(planChecks.lastSelected, 'Seq Scan');
    assert.equal(planChecks.inspTitle, 'Seq Scan');
    assert.equal(planChecks.tableRows, 2);
    assert.ok(planChecks.rawLen > 40);
    assert.equal(planChecks.oraBadge, 'ORACLE XPLAN');
    assert.equal(planChecks.oraCards, 2);

    const harnessErrors = collectConsoleErrors(cdp, sessionId);
    assert.equal(harnessErrors.length, 0, 'Unexpected browser errors: ' + JSON.stringify(harnessErrors));

    console.log('6. Testing <ai-sql-chat> settings, context, SSE streaming, and Apply SQL...');
    const chatChecks = await evalJs(cdp, sessionId, `(async () => {
      const chat = document.getElementById('chat1');
      let applied = null;
      chat.addEventListener('apply-sql', (e) => { applied = e.detail; });

      chat.setConfig({ baseUrl: '${baseUrl}/mock-openai/v1', model: 'gpt-4.1-mini', apiKey: 'test-key-123', rememberKey: false });
      chat.setContext({
        dialect: 'postgres',
        database: 'appdb',
        sql: 'SELECT * FROM orders;',
        lastPlan: { ok: true, format: 'json', plan: JSON.stringify([{ Plan: { 'Node Type': 'Seq Scan', 'Relation Name': 'orders', 'Total Cost': 22 } }]) },
        planSummary: { operatorCount: 1, totalCost: 22 },
      });

      const ctxLabel = chat.shadowRoot.getElementById('ctx-summary').textContent;
      chat.shadowRoot.getElementById('chat-input').value = 'Optimize this query';
      chat.shadowRoot.getElementById('btn-send').click();
      await new Promise((r) => setTimeout(r, 250));

      const bubbleText = chat.shadowRoot.querySelector('.msg.assistant .msg-bubble')?.textContent || '';
      const applyBtn = Array.from(chat.shadowRoot.querySelectorAll('.sql-act-btn')).find((b) => b.textContent === 'Apply');
      applyBtn?.click();

      return { ctxLabel, bubbleText, applied };
    })()`);
    assert.match(chatChecks.ctxLabel, /POSTGRES · appdb · SQL 1L · Plan \(1 ops\)/);
    assert.match(chatChecks.bubbleText, /Model=gpt-4\.1-mini; AuthOK=true; HasPlan=true/);
    assert.deepEqual(chatChecks.applied, {
      sql: 'SELECT id, customer FROM orders WHERE amount > 100;',
      mode: 'replace',
    });

    assert.equal(collectConsoleErrors(cdp, sessionId).length, 0);

    console.log('7. Smoke-testing static demo pages (order-amendment.html & ssms-preview.html)...');
    const demo1 = await openTab(cdp, `${baseUrl}/demo/order-amendment.html`);
    const demo1Count = await evalJs(cdp, demo1.sessionId, `document.getElementById('alloc-grid').rowCount`);
    assert.equal(demo1Count, 3);
    assert.equal(collectConsoleErrors(cdp, demo1.sessionId).length, 0);

    const demo2 = await openTab(cdp, `${baseUrl}/demo/ssms-preview.html`);
    await evalJs(cdp, demo2.sessionId, `document.getElementById('load-10k').click()`);
    const demo2Count = await evalJs(cdp, demo2.sessionId, `document.getElementById('ssms-grid').rowCount`);
    assert.equal(demo2Count, 10000);
    assert.equal(collectConsoleErrors(cdp, demo2.sessionId).length, 0);

    console.log('ALL BROWSER TESTS PASSED');
  } finally {
    cdp.close();
    proc.kill();
    server.close();
  }
}

runTests().catch((err) => {
  console.error(err);
  process.exit(1);
});
