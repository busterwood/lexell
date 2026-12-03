import assert from 'node:assert/strict';
import http from 'node:http';
import { spawn } from 'node:child_process';
import fs from 'node:fs/promises';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, '..');
const STUDIO_BIN = path.join(__dirname, 'sqlstudio');
const LEXDB_BIN = process.env.LEXDB_BIN || '/tmp/lexdb_test';

function freePort() {
  return new Promise((resolve, reject) => {
    const s = net.createServer();
    s.listen(0, '127.0.0.1', () => {
      const p = s.address().port;
      s.close(() => resolve(p));
    });
    s.on('error', reject);
  });
}

async function waitPort(port, timeoutMs = 8000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      await new Promise((res, rej) => {
        const c = net.connect(port, '127.0.0.1', () => { c.destroy(); res(); });
        c.on('error', rej);
      });
      return;
    } catch {
      await new Promise((r) => setTimeout(r, 40));
    }
  }
  throw new Error(`Port ${port} did not open in time`);
}

async function startLexdb(dataDir, pgPort, msPort, oraPort) {
  const proc = spawn(LEXDB_BIN, [
    dataDir,
    `127.0.0.1:${pgPort}`,
    '--tds', `127.0.0.1:${msPort}`,
    '--tns', `127.0.0.1:${oraPort}`,
    '--auth', 'trust',
    '--unsafe-no-sync',
  ], { stdio: ['ignore', 'pipe', 'pipe'] });

  let errBuf = '';
  proc.stderr.on('data', (d) => { errBuf += d.toString(); });
  proc.on('exit', (code) => {
    if (code !== null && code !== 0) {
      console.error(`lexdb exited ${code}: ${errBuf}`);
    }
  });
  await Promise.all([waitPort(pgPort), waitPort(msPort), waitPort(oraPort)]);
  return proc;
}

async function startSqlStudio() {
  const proc = spawn(STUDIO_BIN, [
    '--listen', '127.0.0.1:0',
    '--ui-dir', path.join(__dirname, 'ui'),
    '--components-dir', path.join(ROOT, 'web-components', 'src'),
  ], { stdio: ['ignore', 'pipe', 'pipe'] });

  let stdout = '';
  const baseUrl = await new Promise((resolve, reject) => {
    const t = setTimeout(() => reject(new Error('sqlstudio start timeout: ' + stdout)), 8000);
    proc.stdout.on('data', (d) => {
      stdout += d.toString();
      const m = stdout.match(/listening on (http:\/\/127\.0\.0\.1:\d+)/);
      if (m) { clearTimeout(t); resolve(m[1]); }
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
  const dataDir = await fs.mkdtemp(path.join(os.tmpdir(), 'lexdb-studio-e2e-'));
  const pgPort = await freePort();
  const msPort = await freePort();
  const oraPort = await freePort();

  const dbProc = await startLexdb(dataDir, pgPort, msPort, oraPort);
  const { proc: srvProc, baseUrl } = await startSqlStudio();
  const { proc: crProc, cdp } = await launchChromium();

  try {
    const { targetId } = await cdp.send('Target.createTarget', { url: 'about:blank' });
    const { sessionId } = await cdp.send('Target.attachToTarget', { targetId, flatten: true });
    await cdp.send('Page.enable', {}, sessionId);
    await cdp.send('Runtime.enable', {}, sessionId);
    await cdp.send('Page.navigate', { url: `${baseUrl}/` }, sessionId);
    await new Promise((r) => setTimeout(r, 400));

    console.log('1. Connecting Chromium SSMS UI to PostgreSQL, SQL Server (TDS), and Oracle (TNS)...');
    const boot = await (await fetch(`${baseUrl}/api/bootstrap`)).json();
    const hdr = { 'Content-Type': 'application/json', 'X-Studio-Token': boot.token };

    // Connect Postgres via UI Connect dialog!
    const pgConnect = await evalJs(cdp, sessionId, `(async () => {
      document.getElementById('btn-connect').click();
      const form = document.getElementById('connect-form');
      form.rowElement.setData({
        dialect: 'postgres',
        label: 'Live PG',
        host: '127.0.0.1',
        port: '${pgPort}',
        user: 'postgres',
        password: '',
        database: 'postgres',
        encrypt: 'disable',
        dsn: ''
      });
      await form.submit();
      await new Promise((r) => setTimeout(r, 250));
      return {
        dialogOpen: document.getElementById('connect-dialog').open,
        tabs: document.querySelectorAll('.q-tab').length,
        sbStatus: document.getElementById('sb-status').textContent,
        oeRows: document.querySelectorAll('.oe-row').length,
      };
    })()`);
    assert.equal(pgConnect.dialogOpen, false);
    assert.equal(pgConnect.tabs, 1);
    assert.equal(pgConnect.sbStatus, 'Connected');
    assert.ok(pgConnect.oeRows >= 2);

    // Execute DDL + DML + SELECT + BEGIN TRAN in Postgres tab via editor & Execute button!
    const pgQuery = await evalJs(cdp, sessionId, `(async () => {
      const ta = document.querySelector('.sql-textarea');
      ta.value = "CREATE TABLE orders (id INT PRIMARY KEY, customer TEXT, amount NUMERIC(10,2), note TEXT);\\n" +
                 "INSERT INTO orders VALUES (1, 'Acme', 1250.50, NULL), (2, 'Beta', 99.00, 'VIP');\\n" +
                 "SELECT id, customer, amount, note FROM orders ORDER BY id;";
      ta.dispatchEvent(new Event('input', { bubbles: true }));
      document.getElementById('btn-execute').click();
      await new Promise((r) => setTimeout(r, 400));
      const grid = document.querySelector('data-grid');
      const sr = grid.shadowRoot;
      const nulls = sr.querySelectorAll('.null-pill').length;
      const csv = grid.toCSV();
      return {
        sbStatus: document.getElementById('sb-status').textContent,
        sbRows: document.getElementById('sb-rows').textContent,
        rowCount: grid.rowCount,
        nulls,
        csv,
      };
    })()`);
    assert.equal(pgQuery.sbStatus, 'Query executed successfully');
    assert.equal(pgQuery.rowCount, 2);
    assert.equal(pgQuery.nulls, 1);
    assert.match(pgQuery.csv, /1,Acme,1250\.50,/);
    assert.match(pgQuery.csv, /2,Beta,99\.00,VIP/);

    // Test Transaction badge (BEGIN -> IN TRAN -> COMMIT)
    const txCheck = await evalJs(cdp, sessionId, `(async () => {
      const ta = document.querySelector('.sql-textarea');
      ta.value = "BEGIN;";
      ta.dispatchEvent(new Event('input', { bubbles: true }));
      document.getElementById('btn-execute').click();
      await new Promise((r) => setTimeout(r, 200));
      const inTranDuring = !document.getElementById('tran-badge').classList.contains('hidden');

      ta.value = "COMMIT;";
      ta.dispatchEvent(new Event('input', { bubbles: true }));
      document.getElementById('btn-execute').click();
      await new Promise((r) => setTimeout(r, 200));
      const inTranAfter = !document.getElementById('tran-badge').classList.contains('hidden');
      return { inTranDuring, inTranAfter };
    })()`);
    assert.equal(txCheck.inTranDuring, true);
    assert.equal(txCheck.inTranAfter, false);

    // Connect SQL Server (TDS) and run multi-result-set GO batch + PRINT
    console.log('2. Testing SQL Server (TDS) multi-result-set GO batch + PRINT + Object Explorer...');
    const msSrv = await (await fetch(`${baseUrl}/api/servers`, {
      method: 'POST',
      headers: hdr,
      body: JSON.stringify({
        dialect: 'sqlserver', label: 'Live MSSQL', host: '127.0.0.1', port: msPort,
        user: 'sa', password: 'pw', database: 'master', encrypt: 'disable',
      }),
    })).json();
    assert.equal(msSrv.ok, true, 'msSrv failed: ' + JSON.stringify(msSrv));
    const msTab = await (await fetch(`${baseUrl}/api/tabs`, {
      method: 'POST',
      headers: hdr,
      body: JSON.stringify({ serverId: msSrv.server.id, database: 'master' }),
    })).json();
    assert.equal(msTab.ok, true);

    const msExec = await (await fetch(`${baseUrl}/api/tabs/${msTab.tab.tabId}/execute`, {
      method: 'POST',
      headers: hdr,
      body: JSON.stringify({
        sql: "PRINT 'hello from mssql';\nSELECT 10 AS a;\nSELECT 20 AS b;\nGO\nSELECT id, customer, amount FROM orders ORDER BY id;",
        maxRows: 5000,
      }),
    })).json();
    assert.equal(msExec.ok, true);
    assert.equal(msExec.resultSets.length, 3);
    assert.equal(msExec.resultSets[2].rows.length, 2);
    assert.ok(msExec.messages.some((m) => m.text.includes('hello from mssql')));

    // Connect Oracle (TNS) and run SQL + PL/SQL
    console.log('3. Testing Oracle (TNS) SQL + PL/SQL + CSV export...');
    const oraSrv = await (await fetch(`${baseUrl}/api/servers`, {
      method: 'POST',
      headers: hdr,
      body: JSON.stringify({
        dialect: 'oracle', label: 'Live Oracle', host: '127.0.0.1', port: oraPort,
        user: 'postgres', password: 'postgres', database: 'FREEPDB1', encrypt: 'disable',
      }),
    })).json();
    assert.equal(oraSrv.ok, true, 'oraSrv failed: ' + JSON.stringify(oraSrv));
    const oraTab = await (await fetch(`${baseUrl}/api/tabs`, {
      method: 'POST',
      headers: hdr,
      body: JSON.stringify({ serverId: oraSrv.server.id, database: '' }),
    })).json();
    assert.equal(oraTab.ok, true);

    const oraExec = await (await fetch(`${baseUrl}/api/tabs/${oraTab.tab.tabId}/execute`, {
      method: 'POST',
      headers: hdr,
      body: JSON.stringify({
        sql: "SELECT id, customer, amount FROM orders ORDER BY id;\nBEGIN\n  NULL;\nEND;\n/",
        maxRows: 5000,
      }),
    })).json();
    assert.equal(oraExec.ok, true, 'oraExec failed: ' + JSON.stringify(oraExec));
    assert.equal(oraExec.resultSets.length, 1);
    assert.equal(oraExec.resultSets[0].rows.length, 2);

    // CSV export check
    const csvRes = await fetch(`${baseUrl}/api/tabs/${msTab.tab.tabId}/export?format=csv`, {
      headers: { 'X-Studio-Token': boot.token },
    });
    assert.equal(csvRes.status, 200);
    const csvBody = await csvRes.text();
    assert.match(csvBody, /^a\n10\n/);

    // Explain Estimated & Actual Plans over SQL Server TDS door
    const msEstPlan = await (await fetch(`${baseUrl}/api/tabs/${msTab.tab.tabId}/explain`, {
      method: 'POST',
      headers: hdr,
      body: JSON.stringify({
        sql: "SELECT id, customer, amount FROM orders WHERE id = 1;",
        actual: false,
      }),
    })).json();
    assert.equal(msEstPlan.ok, true, 'msEstPlan failed: ' + JSON.stringify(msEstPlan));
    assert.equal(msEstPlan.format, 'xml');
    assert.match(msEstPlan.plan, /<ShowPlanXML/);
    assert.match(msEstPlan.plan, /PhysicalOp="Clustered Index Seek"/);

    const msActPlan = await (await fetch(`${baseUrl}/api/tabs/${msTab.tab.tabId}/explain`, {
      method: 'POST',
      headers: hdr,
      body: JSON.stringify({
        sql: "SELECT id, customer, amount FROM orders ORDER BY id;\nGO",
        actual: true,
      }),
    })).json();
    assert.equal(msActPlan.ok, true, 'msActPlan failed: ' + JSON.stringify(msActPlan));
    assert.equal(msActPlan.format, 'xml');
    assert.match(msActPlan.plan, /<ShowPlanXML/);
    assert.match(msActPlan.plan, /<RunTimeInformation>/);
    assert.match(msActPlan.plan, /ActualRows="2"/);

    // Ensure SHOWPLAN/STATISTICS were cleanly reset after explain calls
    const msAfterExplain = await (await fetch(`${baseUrl}/api/tabs/${msTab.tab.tabId}/execute`, {
      method: 'POST',
      headers: hdr,
      body: JSON.stringify({ sql: "SELECT COUNT(*) AS c FROM orders;", maxRows: 100 }),
    })).json();
    assert.equal(msAfterExplain.ok, true);
    assert.equal(msAfterExplain.resultSets.length, 1);
    assert.equal(msAfterExplain.resultSets[0].rows[0][0], '2');

    // Verify psql meta-language features in PostgreSQL UI tab (vars, conditionals, \g*, \d*, SSE \watch, cancel, blocked \!)
    console.log('4. Testing psql meta-language features across UI + SSE \\watch + PostgreSQL/MSSQL/Oracle...');
    const pgMetaUi = await evalJs(cdp, sessionId, `(async () => {
      // Switch back to first tab (PostgreSQL)
      document.querySelectorAll('.q-tab')[0].click();
      await new Promise((r) => setTimeout(r, 100));

      const ta = document.querySelector('.sql-textarea');
      // Verify editor syntax highlighting marks \\cmd (.tok-meta) and :var (.tok-var)
      ta.value = "\\\\set oid 2\\n\\\\if :oid = 2\\nSELECT id, customer, amount FROM orders WHERE id = :oid;\\n\\\\else\\nSELECT 999 AS wrong;\\n\\\\endif";
      ta.dispatchEvent(new Event('input', { bubbles: true }));
      const hlHtml = document.querySelector('.sql-highlight')?.innerHTML || '';
      const hasMetaTok = hlHtml.includes('tok-meta');
      const hasVarTok = hlHtml.includes('tok-var');

      document.getElementById('btn-execute').click();
      await new Promise((r) => setTimeout(r, 400));
      const grid = document.querySelector('data-grid');
      const condCsv = grid ? grid.toCSV() : '';

      // \\gbar & \\gdesc & \\gset & \\gexec in same persistent MetaState tab (oid still = 2!)
      ta.value = "SELECT customer, amount FROM orders ORDER BY id \\\\gbar amount 8";
      ta.dispatchEvent(new Event('input', { bubbles: true }));
      document.getElementById('btn-execute').click();
      await new Promise((r) => setTimeout(r, 350));
      const gbarCsv = document.querySelector('data-grid')?.toCSV() || '';

      // Persistence check: :oid is still set in this tab from the previous execution!
      ta.value = "SELECT id, customer FROM orders WHERE id = :oid \\\\gset o_\\nSELECT :o_id AS id2, :'o_customer' AS cust2;";
      ta.dispatchEvent(new Event('input', { bubbles: true }));
      document.getElementById('btn-execute').click();
      await new Promise((r) => setTimeout(r, 350));
      const gsetCsv = document.querySelector('data-grid')?.toCSV() || '';

      // \\gdesc + \\gexec
      ta.value = "SELECT id, customer, amount FROM orders \\\\gdesc\\nSELECT 'SELECT ' || CAST(id AS TEXT) || ' AS dyn_id' FROM orders WHERE id = :oid \\\\gexec";
      ta.dispatchEvent(new Event('input', { bubbles: true }));
      document.getElementById('btn-execute').click();
      await new Promise((r) => setTimeout(r, 400));
      const gridsDescExec = Array.from(document.querySelectorAll('data-grid')).map((g) => g.toCSV());

      // \\watch 1 2 live SSE stream via Execute button
      ta.value = "\\\\timing\\nSELECT COUNT(*) AS cnt FROM orders;\\n\\\\watch 0.2 2";
      ta.dispatchEvent(new Event('input', { bubbles: true }));
      document.getElementById('btn-execute').click();
      await new Promise((r) => setTimeout(r, 900));
      const watchBusyAfterDone = document.getElementById('btn-execute').disabled;
      const watchCsv = document.querySelector('data-grid')?.toCSV() || '';

      // \\watch long interval cancelled mid-stream via Cancel button
      ta.value = "SELECT COUNT(*) AS cnt FROM orders;\\n\\\\watch 5 20";
      ta.dispatchEvent(new Event('input', { bubbles: true }));
      document.getElementById('btn-execute').click();
      await new Promise((r) => setTimeout(r, 250));
      const cancelWasEnabled = !document.getElementById('btn-cancel').disabled;
      document.getElementById('btn-cancel').click();
      await new Promise((r) => setTimeout(r, 250));
      const idleAfterCancel = !document.getElementById('btn-execute').disabled;

      return {
        hasMetaTok, hasVarTok, condCsv, gbarCsv, gsetCsv, gridsDescExec,
        watchBusyAfterDone, watchCsv, cancelWasEnabled, idleAfterCancel,
      };
    })()`);
    assert.equal(pgMetaUi.hasMetaTok, true, 'editor should highlight backslash command as tok-meta');
    assert.equal(pgMetaUi.hasVarTok, true, 'editor should highlight :oid variable as tok-var');
    assert.match(pgMetaUi.condCsv, /2,Beta,99\.00/);
    assert.match(pgMetaUi.gbarCsv, /Acme,1250\.50,████████/);
    assert.match(pgMetaUi.gsetCsv, /id2,cust2\n2,Beta/);
    assert.equal(pgMetaUi.gridsDescExec.length, 2);
    assert.match(pgMetaUi.gridsDescExec[0], /Column,Type,Nullable\nid,/);
    assert.match(pgMetaUi.gridsDescExec[1], /dyn_id\n2/);
    assert.equal(pgMetaUi.watchBusyAfterDone, false, '\\watch 0.2 2 should complete');
    assert.match(pgMetaUi.watchCsv, /cnt\n2/);
    assert.equal(pgMetaUi.cancelWasEnabled, true);
    assert.equal(pgMetaUi.idleAfterCancel, true);

    // Check PostgreSQL \dt, \d orders, \conninfo, \?, and blocked host-OS escapes via HTTP
    const pgTabId = boot.tabs?.[0]?.tabId || 'tab_1';
    const pgIntro = await (await fetch(`${baseUrl}/api/tabs/${pgTabId}/execute`, {
      method: 'POST',
      headers: hdr,
      body: JSON.stringify({
        sql: "\\conninfo\n\\echo hello from meta\n\\dt\n\\d orders\n\\?\n\\! whoami\n\\i /etc/passwd",
        maxRows: 5000,
      }),
    })).json();
    assert.equal(pgIntro.ok, false, 'blocked \\! and \\i set batch ok=false');
    assert.ok(pgIntro.messages.some((m) => m.text.includes('hello from meta')));
    assert.ok(pgIntro.messages.some((m) => m.text.includes('Connected (postgres')));
    assert.ok(pgIntro.messages.some((m) => m.text.includes('shell commands are disabled')));
    assert.ok(pgIntro.messages.some((m) => m.text.includes('host OS/file/exit commands')));
    assert.ok(pgIntro.resultSets.some((rs) => rs.rows.some((r) => r.includes('orders'))), '\\dt should list orders table');

    // SQL Server (TDS) meta variables, bracket-quoted identifiers :"col", \gbar, and SSE stream endpoint
    const msMeta = await (await fetch(`${baseUrl}/api/tabs/${msTab.tab.tabId}/execute`, {
      method: 'POST',
      headers: hdr,
      body: JSON.stringify({
        sql: "\\set cname customer\n\\set min_amt 500\nSELECT :\"cname\", amount FROM orders WHERE amount >= :min_amt \\gbar amount 6",
        maxRows: 5000,
      }),
    })).json();
    assert.equal(msMeta.ok, true, 'mssql meta failed: ' + JSON.stringify(msMeta));
    assert.equal(msMeta.resultSets.length, 1);
    assert.equal(msMeta.resultSets[0].rows.length, 1);
    assert.equal(msMeta.resultSets[0].rows[0][0], 'Acme');
    assert.equal(msMeta.resultSets[0].rows[0][2], '██████');

    // Oracle (TNS) meta conditionals, \gset, and \conninfo
    const oraMeta = await (await fetch(`${baseUrl}/api/tabs/${oraTab.tab.tabId}/execute`, {
      method: 'POST',
      headers: hdr,
      body: JSON.stringify({
        sql: "\\conninfo\n\\if :USER = postgres\nSELECT id, customer FROM orders WHERE id = 1 \\gset r_\n\\endif\nSELECT :r_ID AS id1, :'r_CUSTOMER' AS c1 FROM DUAL",
        maxRows: 5000,
      }),
    })).json();
    assert.equal(oraMeta.ok, true, 'oracle meta failed: ' + JSON.stringify(oraMeta));
    assert.equal(oraMeta.resultSets.length, 1);
    assert.equal(oraMeta.resultSets[0].rows[0][1], 'Acme');

    // Direct HTTP SSE ?stream=1 check for \watch 0.1 2 on PostgreSQL
    const sseRes = await fetch(`${baseUrl}/api/tabs/${pgTabId}/execute?stream=1`, {
      method: 'POST',
      headers: hdr,
      body: JSON.stringify({ sql: "SELECT 77 AS ping;\n\\watch 0.1 2", maxRows: 100 }),
    });
    assert.equal(sseRes.status, 200);
    const sseText = await sseRes.text();
    const resultEvents = sseText.match(/event: result/g) || [];
    assert.equal(resultEvents.length, 2, 'expected 2 SSE result events from \\watch 0.1 2, got: ' + sseText);
    assert.match(sseText, /event: done/);

    // Verify Object Explorer tree expansion on PostgreSQL & SQL Server (Database -> Schema -> Object types -> Objects)
    const pgTreeDbs = await (await fetch(`${baseUrl}/api/servers/${boot.servers?.[0]?.id || 'srv_1'}/tree?node=dbs`, {
      headers: { 'X-Studio-Token': boot.token },
    })).json();
    assert.equal(pgTreeDbs.ok, true);
    assert.ok(pgTreeDbs.nodes.length >= 1);

    // Verify Est. Plan button renders PostgreSQL JSON execution plan inside <execution-plan>
    const livePlanCheck = await evalJs(cdp, sessionId, `(async () => {
      document.querySelectorAll('.q-tab')[0].click();
      await new Promise((r) => setTimeout(r, 100));
      const ta = document.querySelector('.sql-textarea');
      ta.value = "SELECT id, customer, amount FROM orders ORDER BY id;";
      ta.dispatchEvent(new Event('input', { bubbles: true }));
      document.getElementById('btn-est-plan').click();
      await new Promise((r) => setTimeout(r, 400));
      const pv = document.getElementById('plan-viewer');
      return {
        planTabActive: document.getElementById('panel-plan').classList.contains('active'),
        badge: pv.shadowRoot.getElementById('badge-fmt')?.textContent || '',
        cards: pv.shadowRoot.querySelectorAll('.ep-card').length,
      };
    })()`);
    assert.equal(livePlanCheck.planTabActive, true);
    assert.ok(livePlanCheck.badge === 'POSTGRESQL JSON' || livePlanCheck.badge === 'POSTGRESQL TEXT', `unexpected plan badge: ${livePlanCheck.badge}`);
    assert.ok(livePlanCheck.cards >= 1, 'expected graphical plan cards from live PG EXPLAIN');

    // Verify Est. Plan & Act. Plan buttons on SQL Server (TDS) tab render Showplan XML in <execution-plan>
    const msUiPlanCheck = await evalJs(cdp, sessionId, `(async () => {
      document.getElementById('btn-connect').click();
      const form = document.getElementById('connect-form');
      form.rowElement.setData({
        dialect: 'sqlserver',
        label: 'UI MSSQL',
        host: '127.0.0.1',
        port: '${msPort}',
        user: 'sa',
        password: 'pw',
        database: 'master',
        encrypt: 'disable',
        dsn: ''
      });
      await form.submit();
      await new Promise((r) => setTimeout(r, 300));
      const ta = document.querySelector('.sql-textarea');
      ta.value = "SELECT id, customer, amount FROM orders WHERE id = 1;";
      ta.dispatchEvent(new Event('input', { bubbles: true }));
      document.getElementById('btn-est-plan').click();
      await new Promise((r) => setTimeout(r, 400));
      const pv = document.getElementById('plan-viewer');
      const estBadge = pv.shadowRoot.getElementById('badge-fmt')?.textContent || '';
      const estCards = pv.shadowRoot.querySelectorAll('.ep-card').length;
      document.getElementById('btn-act-plan').click();
      await new Promise((r) => setTimeout(r, 400));
      const actBadge = pv.shadowRoot.getElementById('badge-fmt')?.textContent || '';
      const actCards = pv.shadowRoot.querySelectorAll('.ep-card').length;
      const hasActualRows = (pv.shadowRoot.textContent || '').includes('Act');
      return { estBadge, estCards, actBadge, actCards, hasActualRows };
    })()`);
    assert.equal(msUiPlanCheck.estBadge, 'SQL SERVER XML', `unexpected estBadge: ${msUiPlanCheck.estBadge}`);
    assert.ok(msUiPlanCheck.estCards >= 2, `expected >= 2 Showplan cards for TDS Est. Plan, got ${msUiPlanCheck.estCards}`);
    assert.equal(msUiPlanCheck.actBadge, 'SQL SERVER XML', `unexpected actBadge: ${msUiPlanCheck.actBadge}`);
    assert.ok(msUiPlanCheck.actCards >= 2, `expected >= 2 Showplan cards for TDS Act. Plan, got ${msUiPlanCheck.actCards}`);
    assert.equal(msUiPlanCheck.hasActualRows, true);

    console.log('5. Testing environment assignment/color (production red) & read-only lock/unlock enforcement...');
    const prodRoCheck = await evalJs(cdp, sessionId, `(async () => {
      document.getElementById('btn-connect').click();
      const form = document.getElementById('connect-form');
      form.rowElement.setData({
        dialect: 'postgres',
        label: 'Prod PG',
        host: '127.0.0.1',
        port: '${pgPort}',
        user: 'postgres',
        password: '',
        database: 'postgres',
        encrypt: 'disable',
        dsn: '',
        env: 'production',
        envColor: '',
        readOnly: true,
      });
      await form.submit();
      await new Promise((r) => setTimeout(r, 300));

      const bannerBg = getComputedStyle(document.getElementById('env-banner')).backgroundColor;
      const bannerTxt = document.getElementById('env-banner-label').textContent;
      const lockBtnTxt = document.getElementById('btn-ro-lock').textContent;
      const sbBg = getComputedStyle(document.getElementById('statusbar')).backgroundColor;
      const hasEnvClass = document.getElementById('editor-results-wrap').classList.contains('has-env');

      // SELECT works while Read-Only is locked
      const ta = document.querySelector('.sql-textarea');
      ta.value = "SELECT COUNT(*) AS c FROM orders;";
      ta.dispatchEvent(new Event('input', { bubbles: true }));
      document.getElementById('btn-execute').click();
      await new Promise((r) => setTimeout(r, 300));
      const selectOk = document.getElementById('sb-status').textContent;

      // INSERT / DELETE must be blocked while Read-Only is locked
      ta.value = "DELETE FROM orders WHERE id = 1;";
      ta.dispatchEvent(new Event('input', { bubbles: true }));
      document.getElementById('btn-execute').click();
      await new Promise((r) => setTimeout(r, 300));
      const blockedMsg = document.getElementById('messages-log').textContent;

      // Unlock writes via button, run INSERT, then lock again and verify DELETE blocked again
      document.getElementById('btn-ro-lock').click();
      await new Promise((r) => setTimeout(r, 200));
      const unlockedBtnTxt = document.getElementById('btn-ro-lock').textContent;

      ta.value = "INSERT INTO orders VALUES (99, 'ProdTest', 5.00, NULL); SELECT COUNT(*) AS c FROM orders;";
      ta.dispatchEvent(new Event('input', { bubbles: true }));
      document.getElementById('btn-execute').click();
      await new Promise((r) => setTimeout(r, 300));
      const insertCsv = document.querySelector('data-grid')?.toCSV() || '';

      // Re-lock writes and verify DELETE is blocked again
      document.getElementById('btn-ro-lock').click();
      await new Promise((r) => setTimeout(r, 200));
      const relockedBtnTxt = document.getElementById('btn-ro-lock').textContent;
      ta.value = "DELETE FROM orders WHERE id = 99;";
      ta.dispatchEvent(new Event('input', { bubbles: true }));
      document.getElementById('btn-execute').click();
      await new Promise((r) => setTimeout(r, 300));
      const reblockedMsg = document.getElementById('messages-log').textContent;

      return { bannerBg, bannerTxt, lockBtnTxt, sbBg, hasEnvClass, selectOk, blockedMsg, unlockedBtnTxt, insertCsv, relockedBtnTxt, reblockedMsg };
    })()`);
    assert.equal(prodRoCheck.hasEnvClass, true);
    assert.equal(prodRoCheck.bannerBg, 'rgb(198, 40, 40)');
    assert.equal(prodRoCheck.sbBg, 'rgb(198, 40, 40)');
    assert.match(prodRoCheck.bannerTxt, /PRODUCTION/);
    assert.match(prodRoCheck.lockBtnTxt, /Read-Only/);
    assert.equal(prodRoCheck.selectOk, 'Query executed successfully');
    assert.match(prodRoCheck.blockedMsg, /Connection is Read-Only.*blocked DELETE/);
    assert.match(prodRoCheck.unlockedBtnTxt, /Writes Unlocked/);
    assert.match(prodRoCheck.insertCsv, /c\n3/);
    assert.match(prodRoCheck.relockedBtnTxt, /Read-Only/);
    assert.match(prodRoCheck.reblockedMsg, /Connection is Read-Only.*blocked DELETE/);

    console.log('6. Testing AI Chat panel via /api/ai/proxy forwarder against a zero-CORS endpoint...');
    let capturedPrompt = '';
    const aiServer = http.createServer(async (req, res) => {
      // Deliberately NO Access-Control-Allow-* CORS headers to verify sqlstudio forwarder works cleanly
      if (req.url === '/v1/chat/completions' && req.method === 'POST') {
        let body = '';
        for await (const chunk of req) body += chunk;
        const payload = JSON.parse(body || '{}');
        capturedPrompt = (payload.messages || []).find((m) => m.role === 'system')?.content || '';
        res.writeHead(200, { 'Content-Type': 'text/event-stream; charset=utf-8' });
        res.write(`data: ${JSON.stringify({ choices: [{ delta: { content: 'Try selecting explicit columns:\n\n```sql\nSELECT id, customer FROM orders WHERE id = 1;\n```' } }] })}\n\n`);
        res.write('data: [DONE]\n\n');
        res.end();
        return;
      }
      res.writeHead(404); res.end();
    });
    await new Promise((r) => aiServer.listen(0, '127.0.0.1', r));
    const aiPort = aiServer.address().port;
    try {
      const aiCheck = await evalJs(cdp, sessionId, `(async () => {
        document.querySelectorAll('.q-tab')[0].click();
        await new Promise((r) => setTimeout(r, 100));
        const ta = document.querySelector('.sql-textarea');
        ta.value = "SELECT id, customer, amount FROM orders ORDER BY id;";
        ta.dispatchEvent(new Event('input', { bubbles: true }));
        document.getElementById('btn-est-plan').click();
        await new Promise((r) => setTimeout(r, 350));

        document.getElementById('btn-ai-chat').click();
        const chat = document.getElementById('ai-chat');
        chat.setConfig({ baseUrl: 'http://127.0.0.1:${aiPort}/v1', model: 'gpt-4.1-mini', apiKey: 'sk-local' });
        chat.shadowRoot.getElementById('btn-save-cfg').click();
        const ctxSummary = chat.shadowRoot.getElementById('ctx-summary').textContent;

        Array.from(chat.shadowRoot.querySelectorAll('.chip-btn')).find((b) => b.textContent === 'Optimize Query').click();
        await new Promise((r) => setTimeout(r, 300));
        const applyBtn = Array.from(chat.shadowRoot.querySelectorAll('.sql-act-btn')).find((b) => b.textContent === 'Apply');
        applyBtn?.click();
        return { ctxSummary, appliedSql: document.querySelector('.sql-textarea').value };
      })()`);
      assert.match(aiCheck.ctxSummary, /POSTGRES/);
      assert.match(aiCheck.ctxSummary, /Plan/);
      assert.match(capturedPrompt, /SELECT id, customer, amount FROM orders ORDER BY id/);
      assert.match(capturedPrompt, /Execution Plan/);
      assert.equal(aiCheck.appliedSql, 'SELECT id, customer FROM orders WHERE id = 1;');
    } finally {
      aiServer.close();
    }

    const msSchemas = await (await fetch(`${baseUrl}/api/servers/${msSrv.server.id}/tree?node=${encodeURIComponent('db:master')}`, {
      headers: { 'X-Studio-Token': boot.token },
    })).json();
    assert.equal(msSchemas.ok, true);
    assert.ok(msSchemas.nodes.some((n) => n.kind === 'schema' && n.label === 'dbo'), 'MSSQL db expands to schemas (including dbo)');

    const msCats = await (await fetch(`${baseUrl}/api/servers/${msSrv.server.id}/tree?node=${encodeURIComponent('sch:master:dbo')}`, {
      headers: { 'X-Studio-Token': boot.token },
    })).json();
    assert.equal(msCats.ok, true);
    assert.ok(msCats.nodes.some((n) => n.id === 'cat:master:dbo:tables' && n.label === 'Tables'));

    const msTables = await (await fetch(`${baseUrl}/api/servers/${msSrv.server.id}/tree?node=${encodeURIComponent('cat:master:dbo:tables')}`, {
      headers: { 'X-Studio-Token': boot.token },
    })).json();
    assert.equal(msTables.ok, true);
    assert.ok(msTables.nodes.some((n) => n.kind === 'table' && n.label === 'orders' && n.schema === 'dbo'));

    const browserErrors = cdp.events.filter((e) => e.sessionId === sessionId && (
      e.method === 'Runtime.exceptionThrown' ||
      (e.method === 'Runtime.consoleAPICalled' && e.params?.type === 'error')
    ));
    assert.equal(browserErrors.length, 0, 'Unexpected Chromium errors: ' + JSON.stringify(browserErrors));

    console.log('ALL LIVE 3-PROTOCOL SQL STUDIO TESTS PASSED');
  } finally {
    cdp.close();
    crProc.kill();
    srvProc.kill();
    dbProc.kill();
    await fs.rm(dataDir, { recursive: true, force: true }).catch(() => {});
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
