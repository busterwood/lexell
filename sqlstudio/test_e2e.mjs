import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, '..');
const BIN = path.join(__dirname, 'sqlstudio');

async function startSqlStudio() {
  const proc = spawn(BIN, [
    '--listen', '127.0.0.1:0',
    '--ui-dir', path.join(__dirname, 'ui'),
    '--components-dir', path.join(ROOT, 'web-components', 'src'),
  ], { stdio: ['ignore', 'pipe', 'pipe'] });

  let stdout = '';
  let stderr = '';
  const baseUrl = await new Promise((resolve, reject) => {
    const t = setTimeout(() => reject(new Error(`Server start timeout.\nstdout:${stdout}\nstderr:${stderr}`)), 8000);
    proc.stdout.on('data', (d) => {
      stdout += d.toString();
      const m = stdout.match(/listening on (http:\/\/127\.0\.0\.1:\d+)/);
      if (m) {
        clearTimeout(t);
        resolve(m[1]);
      }
    });
    proc.stderr.on('data', (d) => { stderr += d.toString(); });
    proc.on('exit', (code) => {
      clearTimeout(t);
      reject(new Error(`sqlstudio exited ${code}\nstdout:${stdout}\nstderr:${stderr}`));
    });
  });

  return { proc, baseUrl };
}

class CdpClient {
  constructor(wsUrl) {
    this.ws = new WebSocket(wsUrl);
    this.id = 0;
    this.pending = new Map();
    this.events = [];
  }
  async connect() {
    await new Promise((res, rej) => {
      this.ws.addEventListener('open', res, { once: true });
      this.ws.addEventListener('error', rej, { once: true });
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
  close() { this.ws.close(); }
}

async function launchChromium() {
  const proc = spawn('chromium', [
    '--headless', '--no-sandbox', '--disable-gpu', '--remote-debugging-port=0', 'about:blank',
  ]);
  let stderr = '';
  const wsUrl = await new Promise((resolve, reject) => {
    const t = setTimeout(() => reject(new Error('Chromium timeout: ' + stderr)), 10000);
    proc.stderr.on('data', (d) => {
      stderr += d.toString();
      const m = stderr.match(/DevTools listening on (ws:\/\/[^\s]+)/);
      if (m) { clearTimeout(t); resolve(m[1]); }
    });
  });
  const cdp = new CdpClient(wsUrl);
  await cdp.connect();
  return { proc, cdp };
}

async function evalJs(cdp, sessionId, expression) {
  const res = await cdp.send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true }, sessionId);
  if (res.exceptionDetails) {
    throw new Error('JS exception: ' + JSON.stringify(res.exceptionDetails));
  }
  return res.result?.value;
}

async function main() {
  const { proc: srvProc, baseUrl } = await startSqlStudio();
  const { proc: crProc, cdp } = await launchChromium();

  try {
    console.log('1. Testing HTTP static serving, CSP headers, path traversal, and auth token...');
    const indexRes = await fetch(`${baseUrl}/`);
    assert.equal(indexRes.status, 200);
    assert.match(indexRes.headers.get('content-security-policy') || '', /default-src 'self'/);
    const html = await indexRes.text();
    assert.ok(html.includes('Lexell SQL Studio'));

    const trav1 = await fetch(`${baseUrl}/assets/../sqlstudio.lxl`);
    assert.ok(trav1.status === 400 || trav1.status === 403 || trav1.status === 404);
    const trav2 = await fetch(`${baseUrl}/components/%2e%2e/README.md`);
    assert.ok(trav2.status === 400 || trav2.status === 403 || trav2.status === 404);

    // Unauthenticated API call must be 403
    const noAuth = await fetch(`${baseUrl}/api/servers`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ dialect: 'postgres' }),
    });
    assert.equal(noAuth.status, 403);

    const boot = await (await fetch(`${baseUrl}/api/bootstrap`)).json();
    assert.equal(boot.ok, true);
    assert.ok(boot.token.length >= 16);

    // Authenticated connection test to closed port fails gracefully with JSON 400
    const badConn = await fetch(`${baseUrl}/api/connections/test`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-Studio-Token': boot.token },
      body: JSON.stringify({
        dialect: 'postgres', label: '', dsn: '', host: '127.0.0.1', port: 1,
        user: 'postgres', password: '', database: 'postgres', encrypt: 'disable',
      }),
    });
    assert.equal(badConn.status, 400);
    const badJson = await badConn.json();
    assert.equal(badJson.ok, false);
    assert.ok(badJson.error.length > 0);

    console.log('2. Testing SSMS UI in headless Chromium under strict CSP...');
    const { targetId } = await cdp.send('Target.createTarget', { url: 'about:blank' });
    const { sessionId } = await cdp.send('Target.attachToTarget', { targetId, flatten: true });
    await cdp.send('Page.enable', {}, sessionId);
    await cdp.send('Runtime.enable', {}, sessionId);
    await cdp.send('Page.navigate', { url: `${baseUrl}/` }, sessionId);
    await new Promise((r) => setTimeout(r, 400));

    const uiCheck = await evalJs(cdp, sessionId, `(async () => {
      // Wait briefly for bootstrap
      await new Promise((r) => setTimeout(r, 150));
      const status = document.getElementById('sb-status').textContent;
      const splitDefined = Boolean(customElements.get('split-pane'));
      const gridDefined = Boolean(customElements.get('data-grid'));
      const formDefined = Boolean(customElements.get('data-form'));
      const planDefined = Boolean(customElements.get('execution-plan'));
      const chatDefined = Boolean(customElements.get('ai-sql-chat'));

      // Toggle AI Chat panel open, resize it via splitter, and close cleanly
      document.getElementById('btn-ai-chat').click();
      const chatOpened = !document.getElementById('ai-chat-pane').classList.contains('hidden');
      const aiSplit = document.getElementById('ai-split');
      aiSplit.shadowRoot.querySelector('.divider').dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowLeft', shiftKey: true, bubbles: true }));
      const aiResized = aiSplit.size;
      document.getElementById('ai-chat').shadowRoot.getElementById('btn-close').click();
      const chatClosed = document.getElementById('ai-chat-pane').classList.contains('hidden');
      const aiCollapsedAfterClose = aiSplit.collapsed;

      // Verify <execution-plan> renders under strict CSP
      const pv = document.getElementById('plan-viewer');
      pv.setPlan({
        ok: true,
        format: 'json',
        plan: JSON.stringify([{ Plan: { 'Node Type': 'Seq Scan', 'Relation Name': 'orders', 'Total Cost': 10, 'Plan Rows': 2 } }]),
      });
      const planCards = pv.shadowRoot.querySelectorAll('.ep-card').length;
      pv.clear();

      // Open Connect modal and switch dialect sqlserver -> postgres -> oracle
      document.getElementById('btn-connect').click();
      const dialogOpen = document.getElementById('connect-dialog').open;
      const cfDialect = document.getElementById('cf-dialect');
      const cfPort = document.getElementById('cf-port');
      const portMs = cfPort.value;

      cfDialect.value = 'postgres';
      cfDialect.dispatchEvent(new CustomEvent('field-change', { bubbles: true, detail: { field: 'dialect', value: 'postgres', valid: true } }));
      const portPg = cfPort.value;

      cfDialect.value = 'oracle';
      cfDialect.dispatchEvent(new CustomEvent('field-change', { bubbles: true, detail: { field: 'dialect', value: 'oracle', valid: true } }));
      const portOra = cfPort.value;

      // Test environment preset color auto-fill & read-only checkbox
      const cfEnv = document.getElementById('cf-env');
      const cfEnvColor = document.getElementById('cf-env-color');
      const cfRo = document.getElementById('cf-read-only');
      cfEnv.value = 'production';
      cfEnv.dispatchEvent(new Event('input', { bubbles: true }));
      const prodColor = cfEnvColor.value;
      cfRo.checked = true;
      cfRo.dispatchEvent(new Event('change', { bubbles: true }));
      const formRo = document.getElementById('connect-form').values().readOnly;
      document.getElementById('btn-clear-env-color').click();
      cfEnv.value = '';
      cfRo.checked = false;

      // Toggle dark theme
      document.getElementById('btn-theme').click();
      const darkAttr = document.documentElement.getAttribute('data-theme');
      document.getElementById('btn-theme').click();
      const lightAttr = document.documentElement.getAttribute('data-theme');

      document.getElementById('btn-close-connect').click();
      return { status, splitDefined, gridDefined, formDefined, planDefined, chatDefined, chatOpened, aiResized, chatClosed, aiCollapsedAfterClose, planCards, dialogOpen, portMs, portPg, portOra, prodColor, formRo, darkAttr, lightAttr };
    })()`);

    assert.equal(uiCheck.status, 'Disconnected');
    assert.equal(uiCheck.splitDefined, true);
    assert.equal(uiCheck.gridDefined, true);
    assert.equal(uiCheck.formDefined, true);
    assert.equal(uiCheck.planDefined, true);
    assert.equal(uiCheck.chatDefined, true);
    assert.equal(uiCheck.chatOpened, true);
    assert.equal(uiCheck.aiResized, 420);
    assert.equal(uiCheck.chatClosed, true);
    assert.equal(uiCheck.aiCollapsedAfterClose, true);
    assert.equal(uiCheck.planCards, 1);
    assert.equal(uiCheck.dialogOpen, true);
    assert.equal(uiCheck.portMs, '1433');
    assert.equal(uiCheck.portPg, '5432');
    assert.equal(uiCheck.portOra, '1521');
    assert.equal(uiCheck.prodColor, '#c62828');
    assert.equal(uiCheck.formRo, true);
    assert.equal(uiCheck.darkAttr, 'dark');
    assert.equal(uiCheck.lightAttr, null);

    const browserErrors = cdp.events.filter((e) => e.sessionId === sessionId && (
      e.method === 'Runtime.exceptionThrown' ||
      (e.method === 'Runtime.consoleAPICalled' && e.params?.type === 'error')
    ));
    assert.equal(browserErrors.length, 0, 'Unexpected Chromium errors: ' + JSON.stringify(browserErrors));

    console.log('3. Testing graceful shutdown endpoint...');
    const stopRes = await fetch(`${baseUrl}/api/shutdown`, {
      method: 'POST',
      headers: { 'X-Studio-Token': boot.token },
    });
    assert.equal(stopRes.status, 200);
    const exitCode = await new Promise((resolve) => srvProc.on('exit', resolve));
    assert.equal(exitCode, 0);

    console.log('ALL SQL STUDIO E2E TESTS PASSED');
  } finally {
    cdp.close();
    crProc.kill();
    srvProc.kill();
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
