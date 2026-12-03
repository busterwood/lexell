import '/components/index.js';
import { StudioApi } from './api.js';
import { ObjectExplorer } from './explorer.js';
import { SqlEditorView } from './editor.js';

const PROFILES_KEY = 'lexell.sqlstudio.profiles.v1';
const THEME_KEY = 'lexell.sqlstudio.theme';

const DEFAULT_PORTS = {
  sqlserver: '1433',
  postgres: '5432',
  oracle: '1521',
};

const DEFAULT_ENV_COLORS = {
  local: '#0f766e',
  localhost: '#0f766e',
  dev: '#15803d',
  development: '#15803d',
  qa: '#0284c7',
  test: '#0284c7',
  testing: '#0284c7',
  staging: '#d97706',
  stage: '#d97706',
  uat: '#d97706',
  prod: '#c62828',
  production: '#c62828',
  live: '#c62828',
};

const api = new StudioApi();

const state = {
  servers: new Map(), // serverId -> ServerSummary
  tabs: [],           // [{ tabId, serverId, dialect, title, sql, database, inTransaction, busy, spid, lastResult, lastPlan, abortCtrl, cursor }]
  activeTabId: '',
  acCache: new Map(), // `${serverId}:${db}` -> AutocompleteResp
  timerHandle: null,
  execStartMs: 0,
};

// DOM references
const el = {
  btnConnect: document.getElementById('btn-connect'),
  btnOeConnect: document.getElementById('btn-oe-connect'),
  btnOeRefresh: document.getElementById('btn-oe-refresh'),
  btnNewQuery: document.getElementById('btn-new-query'),
  dbPicker: document.getElementById('tb-db-picker'),
  btnExecute: document.getElementById('btn-execute'),
  btnCancel: document.getElementById('btn-cancel'),
  btnEstPlan: document.getElementById('btn-est-plan'),
  btnActPlan: document.getElementById('btn-act-plan'),
  btnAiChat: document.getElementById('btn-ai-chat'),
  selMaxRows: document.getElementById('sel-max-rows'),
  btnExportCsv: document.getElementById('btn-export-csv'),
  envBadge: document.getElementById('env-badge'),
  btnRoLock: document.getElementById('btn-ro-lock'),
  tranBadge: document.getElementById('tran-badge'),
  btnTheme: document.getElementById('btn-theme'),
  aiSplit: document.getElementById('ai-split'),
  aiChatPane: document.getElementById('ai-chat-pane'),
  aiChat: document.getElementById('ai-chat'),
  editorResultsWrap: document.getElementById('editor-results-wrap'),
  envBanner: document.getElementById('env-banner'),
  envBannerLabel: document.getElementById('env-banner-label'),
  envBannerLock: document.getElementById('env-banner-lock'),
  tabBar: document.getElementById('tab-bar'),
  editorContainer: document.getElementById('editor-container'),
  gridsStack: document.getElementById('grids-stack'),
  resCountBadge: document.getElementById('res-count-badge'),
  msgCountBadge: document.getElementById('msg-count-badge'),
  messagesLog: document.getElementById('messages-log'),
  planViewer: document.getElementById('plan-viewer'),
  cellInspector: document.getElementById('cell-inspector'),
  inspectorTitle: document.getElementById('inspector-title'),
  inspectorContent: document.getElementById('inspector-content'),
  btnToggleInspector: document.getElementById('btn-toggle-inspector'),
  btnInspectorCopy: document.getElementById('btn-inspector-copy'),
  statusbar: document.getElementById('statusbar'),
  sbStatus: document.getElementById('sb-status'),
  sbServer: document.getElementById('sb-server'),
  sbUser: document.getElementById('sb-user'),
  sbDb: document.getElementById('sb-db'),
  sbTimer: document.getElementById('sb-timer'),
  sbRows: document.getElementById('sb-rows'),
  sbCursor: document.getElementById('sb-cursor'),
  dialog: document.getElementById('connect-dialog'),
  btnCloseConnect: document.getElementById('btn-close-connect'),
  connectForm: document.getElementById('connect-form'),
  cfDialect: document.getElementById('cf-dialect'),
  cfPort: document.getElementById('cf-port'),
  cfEnv: document.getElementById('cf-env'),
  cfEnvColor: document.getElementById('cf-env-color'),
  cfEnvSwatch: document.getElementById('cf-env-swatch'),
  btnClearEnvColor: document.getElementById('btn-clear-env-color'),
  selSavedProfile: document.getElementById('sel-saved-profile'),
  btnDeleteProfile: document.getElementById('btn-delete-profile'),
  chkSaveProfile: document.getElementById('chk-save-profile'),
  btnTestConn: document.getElementById('btn-test-conn'),
  testConnResult: document.getElementById('test-conn-result'),
};

let editorView = null;

const explorer = new ObjectExplorer({
  treeEl: document.getElementById('oe-tree'),
  filterEl: document.getElementById('oe-filter'),
  menuEl: document.getElementById('oe-context-menu'),
  api,
  onNewQuery: (serverId, db) => openNewQueryTab(serverId, db),
  onScript: (serverId, spec) => scriptIntoNewTab(serverId, spec),
  onDisconnect: (serverId) => disconnectServer(serverId),
});

function activeTab() {
  return state.tabs.find((t) => t.tabId === state.activeTabId) || null;
}

function fmtElapsed(ms) {
  const tot = Math.max(0, Math.floor(ms));
  const millis = tot % 1000;
  const s = Math.floor(tot / 1000) % 60;
  const m = Math.floor(tot / 60000) % 60;
  const h = Math.floor(tot / 3600000);
  return `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}.${String(millis).padStart(3, '0')}`;
}

// ---- Theme & Saved Profiles

function applyTheme(theme) {
  if (theme === 'dark') {
    document.documentElement.setAttribute('data-theme', 'dark');
  } else {
    document.documentElement.removeAttribute('data-theme');
  }
  localStorage.setItem(THEME_KEY, theme);
}

function loadProfiles() {
  try {
    return JSON.parse(localStorage.getItem(PROFILES_KEY) || '[]');
  } catch {
    return [];
  }
}

function saveProfiles(list) {
  localStorage.setItem(PROFILES_KEY, JSON.stringify(list));
  renderProfilesDropdown();
}

function renderProfilesDropdown() {
  const list = loadProfiles();
  el.selSavedProfile.innerHTML = '<option value="">(New connection)</option>';
  list.forEach((p, idx) => {
    const opt = document.createElement('option');
    opt.value = String(idx);
    const meta = [p.dialect, p.env || '', p.readOnly ? 'RO' : ''].filter(Boolean).join(' · ');
    opt.textContent = `${p.label || p.host} [${meta}]`;
    el.selSavedProfile.appendChild(opt);
  });
  el.btnDeleteProfile.disabled = el.selSavedProfile.value === '';
}

function openConnectDialog() {
  el.testConnResult.classList.add('hidden');
  el.connectForm.clearErrors();
  renderProfilesDropdown();
  el.dialog.showModal();
}

// ---- Results Tabs & Inspector

function selectResultsTab(name) {
  document.querySelectorAll('.res-tab').forEach((btn) => {
    btn.classList.toggle('active', btn.dataset.resTab === name);
  });
  document.querySelectorAll('.res-panel').forEach((panel) => {
    panel.classList.toggle('active', panel.id === `panel-${name}`);
  });
}

function showInspector(title, rawVal) {
  el.inspectorTitle.textContent = title || 'Cell Value';
  let text = rawVal === null || rawVal === undefined ? 'NULL' : String(rawVal);
  if (text.startsWith('{') || text.startsWith('[')) {
    try {
      text = JSON.stringify(JSON.parse(text), null, 2);
    } catch {
      // Keep raw text
    }
  }
  el.inspectorContent.textContent = text;
  el.cellInspector.classList.remove('hidden');
  el.btnToggleInspector.classList.remove('hidden');
}

function hideInspector() {
  el.cellInspector.classList.add('hidden');
  el.btnToggleInspector.classList.add('hidden');
}

// ---- Tab Management

async function openNewQueryTab(serverId, database = '', initialSql = '') {
  const sid = serverId || explorer.getSelectedServerId();
  if (!sid) {
    openConnectDialog();
    return;
  }
  const resp = await api.openTab(sid, database);
  const t = resp.tab;
  const srv = state.servers.get(sid);
  const n = state.tabs.filter((x) => x.serverId === sid).length + 1;
  const tabObj = {
    tabId: t.tabId,
    serverId: sid,
    dialect: t.dialect,
    title: `SQLQuery${n}.sql (${srv?.label || sid})`,
    sql: initialSql,
    database: t.database || database || '',
    inTransaction: false,
    busy: false,
    spid: t.spid || '',
    lastResult: null,
    lastPlan: null,
    abortCtrl: null,
    cursor: { line: 1, col: 1 },
  };
  state.tabs.push(tabObj);
  state.activeTabId = tabObj.tabId;
  await refreshDatabaseOptions(sid, tabObj.database);
  renderTabs();
  mountActiveEditor();
  renderActiveResults();
  updateToolbarAndStatus();
  editorView?.focus();
}

async function scriptIntoNewTab(serverId, spec) {
  try {
    const resp = await api.scriptObject(serverId, spec);
    await openNewQueryTab(serverId, spec.db || '', resp.sql || '');
    if (spec.op === 'select') {
      await executeCurrentTab();
    }
  } catch (err) {
    alert(`Script failed: ${err.message}`);
  }
}

async function closeTab(tabId) {
  const idx = state.tabs.findIndex((t) => t.tabId === tabId);
  if (idx < 0) return;
  const tab = state.tabs[idx];
  tab.abortCtrl?.abort();
  await api.closeTab(tabId).catch(() => {});
  state.tabs.splice(idx, 1);
  if (state.activeTabId === tabId) {
    state.activeTabId = state.tabs[Math.max(0, idx - 1)]?.tabId || '';
  }
  renderTabs();
  mountActiveEditor();
  renderActiveResults();
  updateToolbarAndStatus();
}

async function disconnectServer(serverId) {
  await api.disconnectServer(serverId).catch(() => {});
  state.servers.delete(serverId);
  state.tabs = state.tabs.filter((t) => t.serverId !== serverId);
  if (!state.tabs.some((t) => t.tabId === state.activeTabId)) {
    state.activeTabId = state.tabs[0]?.tabId || '';
  }
  explorer.removeServer(serverId);
  renderTabs();
  mountActiveEditor();
  renderActiveResults();
  updateToolbarAndStatus();
}

async function refreshDatabaseOptions(serverId, selectedDb = '') {
  if (!serverId) {
    el.dbPicker.options = [];
    el.dbPicker.value = null;
    return;
  }
  try {
    const resp = await api.listTree(serverId, '');
    const rootNode = (resp.nodes || [])[0];
    if (rootNode) {
      const children = await api.listTree(serverId, rootNode.id);
      const opts = (children.nodes || []).map((n) => ({ value: n.name || n.label, label: n.label }));
      el.dbPicker.options = opts;
      if (selectedDb) el.dbPicker.value = selectedDb;
    }
  } catch {
    if (selectedDb) {
      el.dbPicker.options = [{ value: selectedDb, label: selectedDb }];
      el.dbPicker.value = selectedDb;
    }
  }
}

function renderTabs() {
  el.tabBar.innerHTML = '';
  for (const tab of state.tabs) {
    const srv = state.servers.get(tab.serverId);
    const btn = document.createElement('div');
    btn.className = 'q-tab' + (tab.tabId === state.activeTabId ? ' active' : '');
    btn.setAttribute('role', 'tab');
    if (srv?.envColor) {
      btn.classList.add('has-env');
      btn.style.setProperty('--tab-env-color', srv.envColor);
    }

    if (srv?.env) {
      const envTag = document.createElement('span');
      envTag.className = 'q-tab-env';
      envTag.textContent = srv.env;
      envTag.style.background = srv.envColor || '#475569';
      btn.appendChild(envTag);
    }

    const title = document.createElement('span');
    title.textContent = (tab.busy ? '⟳ ' : '') + tab.title;
    btn.appendChild(title);

    const closeBtn = document.createElement('button');
    closeBtn.type = 'button';
    closeBtn.className = 'q-tab-close';
    closeBtn.textContent = '×';
    closeBtn.title = 'Close tab';
    closeBtn.addEventListener('click', (e) => {
      e.stopPropagation();
      closeTab(tab.tabId);
    });
    btn.appendChild(closeBtn);

    btn.addEventListener('click', async () => {
      state.activeTabId = tab.tabId;
      renderTabs();
      mountActiveEditor();
      renderActiveResults();
      await refreshDatabaseOptions(tab.serverId, tab.database);
      updateToolbarAndStatus();
      editorView?.focus();
    });
    el.tabBar.appendChild(btn);
  }
}

function mountActiveEditor() {
  const tab = activeTab();
  if (!tab) {
    editorView = null;
    el.editorContainer.innerHTML = '<div class="editor-empty">Open a connection in Object Explorer or click <strong>Connect...</strong> to start querying.</div>';
    syncAiChatContext();
    return;
  }
  if (!editorView) {
    editorView = new SqlEditorView({
      containerEl: el.editorContainer,
      onChange: (val) => {
        const cur = activeTab();
        if (cur) cur.sql = val;
        syncAiChatContext();
      },
      onCursorChange: (pos) => {
        const cur = activeTab();
        if (cur) cur.cursor = pos;
        el.sbCursor.textContent = `Ln ${pos.line}, Col ${pos.col}`;
      },
      onExecute: () => executeCurrentTab(),
      getAutocomplete: async () => {
        const cur = activeTab();
        if (!cur) return { schemas: [], objects: [] };
        const key = `${cur.serverId}:${cur.database}`;
        if (state.acCache.has(key)) return state.acCache.get(key);
        try {
          const data = await api.autocomplete(cur.serverId, cur.database);
          state.acCache.set(key, data);
          return data;
        } catch {
          return { schemas: [], objects: [] };
        }
      },
    });
  }
  editorView.value = tab.sql;
  const errLines = (tab.lastResult?.messages || []).filter((m) => m.kind === 'error' && m.line > 0).map((m) => m.line);
  editorView.setErrorLines(errLines);
  el.sbCursor.textContent = `Ln ${tab.cursor.line}, Col ${tab.cursor.col}`;
  syncAiChatContext();
}

function syncAiChatContext() {
  if (!el.aiChat) return;
  const tab = activeTab();
  if (!tab) {
    el.aiChat.setContext({});
    return;
  }
  const srv = state.servers.get(tab.serverId);
  const ta = editorView?.textarea;
  const selectedSql = ta && ta.selectionEnd > ta.selectionStart
    ? ta.value.slice(ta.selectionStart, ta.selectionEnd)
    : '';
  el.aiChat.setContext({
    dialect: tab.dialect,
    database: tab.database,
    env: srv?.env || '',
    readOnly: Boolean(srv?.readOnly),
    sql: editorView ? editorView.value : (tab.sql || ''),
    selectedSql,
    lastResult: tab.lastResult,
    lastPlan: tab.lastPlan,
    planSummary: el.planViewer?.getSummary?.() || null,
  });
}

// ---- Query Execution, Cancellation & Explain

async function executeCurrentTab() {
  const tab = activeTab();
  if (!tab || tab.busy || !editorView) return;
  const sql = editorView.getRunnableSql();
  if (!sql.trim()) return;

  tab.busy = true;
  tab.abortCtrl = new AbortController();
  startExecTimer();
  renderTabs();
  updateToolbarAndStatus();

  let switchedTab = false;
  const applyBatchResult = (res) => {
    if (!res) return;
    tab.lastResult = res;
    tab.inTransaction = Boolean(res.inTransaction);
    if (res.database) tab.database = res.database;
    if (el.dbPicker.value !== tab.database && tab.database) {
      el.dbPicker.value = tab.database;
    }

    if (tab.tabId === state.activeTabId) {
      const errLines = (res.messages || []).filter((m) => m.kind === 'error' && m.line > 0).map((m) => m.line);
      editorView?.setErrorLines(errLines);
      renderActiveResults();
      updateToolbarAndStatus();
      if (!switchedTab) {
        switchedTab = true;
        if ((res.resultSets || []).length > 0) {
          selectResultsTab('results');
        } else {
          selectResultsTab('messages');
        }
      }
    }
  };

  try {
    const maxRows = Number(el.selMaxRows.value || '5000');
    const useStream = /(?:^|[\s;])\\watch(?:\s|$)/im.test(sql);
    if (useStream) {
      await api.executeTabStream(
        tab.tabId,
        { sql, maxRows, database: tab.database },
        {
          signal: tab.abortCtrl.signal,
          onResult: applyBatchResult,
          onError: (errPayload) => {
            throw new Error(errPayload.error || 'Query execution error');
          },
        },
      );
    } else {
      const res = await api.executeTab(tab.tabId, { sql, maxRows, database: tab.database }, tab.abortCtrl.signal);
      applyBatchResult(res);
    }
  } catch (err) {
    if (err.name === 'AbortError' && tab.lastResult && switchedTab) {
      const msgs = [...(tab.lastResult.messages || []), {
        kind: 'info', code: 0, state: '', severity: 0, line: 0, text: '\\watch stopped.', detail: '', hint: '',
      }];
      tab.lastResult = { ...tab.lastResult, messages: msgs };
      if (tab.tabId === state.activeTabId) renderActiveResults();
    } else {
      const msg = err.name === 'AbortError' ? 'Query execution cancelled.' : err.message;
      tab.lastResult = {
        ok: false,
        elapsedMs: Math.max(0, Date.now() - state.execStartMs),
        inTransaction: tab.inTransaction,
        database: tab.database,
        resultSets: [],
        messages: [{ kind: 'error', code: 0, state: '', severity: 16, line: 1, text: msg, detail: '', hint: '' }],
      };
      if (tab.tabId === state.activeTabId) {
        renderActiveResults();
        selectResultsTab('messages');
      }
    }
  } finally {
    tab.busy = false;
    tab.abortCtrl = null;
    stopExecTimer();
    renderTabs();
    updateToolbarAndStatus();
  }
}

async function cancelCurrentTab() {
  const tab = activeTab();
  if (!tab || !tab.busy) return;
  await api.cancelTab(tab.tabId).catch(() => {});
  tab.abortCtrl?.abort();
}

async function explainCurrentTab(actual) {
  const tab = activeTab();
  if (!tab || tab.busy || !editorView) return;
  const sql = editorView.getRunnableSql();
  if (!sql.trim()) return;

  tab.busy = true;
  startExecTimer();
  renderTabs();
  updateToolbarAndStatus();

  try {
    const resp = await api.explainTab(tab.tabId, { sql, actual });
    tab.lastPlan = resp;
    if (tab.tabId === state.activeTabId) {
      renderActiveResults();
      selectResultsTab('plan');
    }
  } catch (err) {
    tab.lastPlan = {
      ok: false,
      format: 'text',
      plan: '',
      messages: [{ kind: 'error', code: 0, state: '', severity: 16, line: 1, text: err.message, detail: '', hint: '' }],
      elapsedMs: 0,
    };
    if (tab.tabId === state.activeTabId) {
      renderActiveResults();
      selectResultsTab('plan');
    }
  } finally {
    tab.busy = false;
    stopExecTimer();
    renderTabs();
    updateToolbarAndStatus();
  }
}

function renderActiveResults() {
  const tab = activeTab();
  hideInspector();
  el.gridsStack.innerHTML = '';
  el.messagesLog.innerHTML = '';

  if (!tab || !tab.lastResult) {
    el.resCountBadge.textContent = '0';
    el.msgCountBadge.textContent = '0';
    el.gridsStack.innerHTML = '<div class="res-placeholder">Execute a query (<strong>F5</strong> or <strong>Ctrl+Enter</strong>) to view results.</div>';
  } else {
    const res = tab.lastResult;
    const sets = res.resultSets || [];
    const msgs = res.messages || [];
    el.resCountBadge.textContent = String(sets.length);
    el.msgCountBadge.textContent = String(msgs.length);

    if (sets.length === 0) {
      el.gridsStack.innerHTML = '<div class="res-placeholder">No result sets returned. Check the <strong>Messages</strong> tab.</div>';
    } else {
      for (const rs of sets) {
        const box = document.createElement('div');
        box.className = 'result-set-box';
        if (rs.truncated) {
          const warn = document.createElement('div');
          warn.className = 'trunc-note';
          warn.textContent = `Showing ${rs.rows.length.toLocaleString()} of ${rs.totalRows.toLocaleString()} rows (capped by Max Rows). Use Export CSV for full download.`;
          box.appendChild(warn);
        }
        const grid = document.createElement('data-grid');
        grid.setAttribute('filterable', '');
        const cols = (rs.columns || []).map((c) => ({
          field: c.field,
          label: c.label,
          type: c.type,
          scale: c.scale > 0 ? c.scale : null,
          nullable: c.nullable,
          sortable: true,
        }));
        const rows = (rs.rows || []).map((arr) => {
          const rec = {};
          cols.forEach((c, idx) => {
            rec[c.field] = arr[idx] === undefined ? null : arr[idx];
          });
          return rec;
        });
        grid.addEventListener('row-activate', (e) => {
          const detail = e.detail || {};
          showInspector(detail.field || 'Cell Value', detail.value);
        });
        box.appendChild(grid);
        el.gridsStack.appendChild(box);
        grid.setData({ columns: cols, rows });
      }
    }

    for (const m of msgs) {
      const div = document.createElement('div');
      div.className = `msg-line msg-${m.kind}`;
      const txt = document.createElement('span');
      txt.textContent = m.text;
      div.appendChild(txt);
      if (m.line > 0 && m.kind === 'error') {
        const jump = document.createElement('button');
        jump.type = 'button';
        jump.className = 'msg-jump';
        jump.textContent = `(Line ${m.line})`;
        jump.addEventListener('click', () => editorView?.jumpToLine(m.line));
        div.appendChild(jump);
      }
      if (m.detail || m.hint) {
        const extra = document.createElement('div');
        extra.style.paddingLeft = '16px';
        extra.style.opacity = '0.85';
        extra.textContent = [m.detail ? `Detail: ${m.detail}` : '', m.hint ? `Hint: ${m.hint}` : ''].filter(Boolean).join(' · ');
        div.appendChild(extra);
      }
      el.messagesLog.appendChild(div);
    }
  }

  if (tab?.lastPlan) {
    el.planViewer.setPlan({ ...tab.lastPlan, dialect: tab.dialect });
  } else {
    el.planViewer.clear();
  }
  syncAiChatContext();
}

function startExecTimer() {
  stopExecTimer();
  state.execStartMs = Date.now();
  el.sbTimer.textContent = '00:00:00.000';
  state.timerHandle = setInterval(() => {
    el.sbTimer.textContent = fmtElapsed(Date.now() - state.execStartMs);
  }, 75);
}

function stopExecTimer() {
  if (state.timerHandle) {
    clearInterval(state.timerHandle);
    state.timerHandle = null;
  }
}

function updateToolbarAndStatus() {
  const hasServer = state.servers.size > 0;
  const tab = activeTab();
  const srv = tab ? state.servers.get(tab.serverId) : null;

  el.btnNewQuery.disabled = !hasServer;
  el.dbPicker.disabled = !tab || tab.busy;
  el.btnExecute.disabled = !tab || tab.busy;
  el.btnCancel.disabled = !tab || !tab.busy;
  el.btnEstPlan.disabled = !tab || tab.busy;
  el.btnActPlan.disabled = !tab || tab.busy;
  el.btnExportCsv.disabled = !tab || tab.busy || !tab.lastResult || (tab.lastResult.resultSets || []).length === 0;
  el.tranBadge.classList.toggle('hidden', !(tab && tab.inTransaction));

  const envName = srv?.env || '';
  const envColor = srv?.envColor || '';
  const hasReadOnly = Boolean(srv?.readOnly);
  const unlocked = Boolean(srv?.unlocked);

  if (envColor) {
    el.editorResultsWrap.classList.add('has-env');
    el.editorResultsWrap.style.setProperty('--studio-env-color', envColor);
  } else {
    el.editorResultsWrap.classList.remove('has-env');
    el.editorResultsWrap.style.removeProperty('--studio-env-color');
  }

  if (srv && (envName || envColor || hasReadOnly)) {
    el.envBanner.classList.remove('hidden');
    el.envBanner.style.background = envColor || '#475569';
    el.envBannerLabel.textContent = [envName ? envName.toUpperCase() : '', srv.label || ''].filter(Boolean).join(' · ');
    el.envBannerLock.textContent = hasReadOnly
      ? (unlocked ? '🔓 WRITES UNLOCKED' : '🔒 READ-ONLY LOCKED')
      : '';
  } else {
    el.envBanner.classList.add('hidden');
  }

  if (envName) {
    el.envBadge.classList.remove('hidden');
    el.envBadge.textContent = envName;
    el.envBadge.style.background = envColor || '';
    el.envBadge.style.borderColor = envColor || '';
    el.envBadge.style.color = envColor ? '#ffffff' : '';
  } else {
    el.envBadge.classList.add('hidden');
  }

  if (hasReadOnly) {
    el.btnRoLock.classList.remove('hidden');
    el.btnRoLock.classList.toggle('unlocked', unlocked);
    el.btnRoLock.textContent = unlocked ? '🔓 Writes Unlocked (Lock)' : '🔒 Read-Only (Unlock Writes)';
    el.btnRoLock.disabled = tab?.busy || false;
  } else {
    el.btnRoLock.classList.add('hidden');
  }

  if (!tab) {
    el.statusbar.className = 'statusbar status-idle';
    el.statusbar.style.background = '';
    el.sbStatus.textContent = hasServer ? 'Ready' : 'Disconnected';
    el.sbServer.textContent = '—';
    el.sbUser.textContent = '—';
    el.sbDb.textContent = '—';
    el.sbRows.textContent = '0 rows';
    return;
  }

  el.sbServer.textContent = `${tab.dialect.toUpperCase()} · ${srv?.serverVersion || srv?.host || ''}`;
  el.sbUser.textContent = [srv?.user || 'user', tab.spid ? `(${tab.spid})` : ''].filter(Boolean).join(' ');
  el.sbDb.textContent = [envName ? `[${envName}]` : '', tab.database || 'default'].filter(Boolean).join(' ');

  if (tab.busy) {
    el.statusbar.className = 'statusbar status-running';
    el.statusbar.style.background = '';
    el.sbStatus.textContent = 'Executing query...';
  } else if (tab.lastResult) {
    const res = tab.lastResult;
    el.sbTimer.textContent = fmtElapsed(res.elapsedMs || 0);
    const totRows = (res.resultSets || []).reduce((acc, s) => acc + (s.totalRows || 0), 0);
    el.sbRows.textContent = `${totRows.toLocaleString()} row${totRows === 1 ? '' : 's'}`;
    if (res.ok) {
      el.statusbar.className = 'statusbar status-ok';
      el.statusbar.style.background = envColor || '';
      el.sbStatus.textContent = 'Query executed successfully';
    } else {
      el.statusbar.className = 'statusbar status-error';
      el.statusbar.style.background = '';
      el.sbStatus.textContent = 'Query completed with errors';
    }
  } else {
    el.statusbar.className = 'statusbar status-ok';
    el.statusbar.style.background = envColor || '';
    el.sbStatus.textContent = 'Connected';
    el.sbRows.textContent = '0 rows';
  }
}

// ---- Wire Events & Connect Dialog

el.btnConnect.addEventListener('click', openConnectDialog);
el.btnOeConnect.addEventListener('click', openConnectDialog);
el.btnCloseConnect.addEventListener('click', () => el.dialog.close());
el.btnOeRefresh.addEventListener('click', () => explorer.refreshSelected());
el.btnNewQuery.addEventListener('click', () => openNewQueryTab());
el.btnExecute.addEventListener('click', () => executeCurrentTab());
el.btnCancel.addEventListener('click', () => cancelCurrentTab());
el.btnEstPlan.addEventListener('click', () => explainCurrentTab(false));
el.btnActPlan.addEventListener('click', () => explainCurrentTab(true));
el.btnToggleInspector.addEventListener('click', hideInspector);
el.btnInspectorCopy.addEventListener('click', () => {
  navigator.clipboard?.writeText(el.inspectorContent.textContent).catch(() => {});
});

el.btnExportCsv.addEventListener('click', async () => {
  const tab = activeTab();
  if (!tab) return;
  try {
    const csv = await api.downloadCsv(tab.tabId);
    const blob = new Blob([csv], { type: 'text/csv;charset=utf-8' });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = `results-${tab.tabId}.csv`;
    a.click();
    URL.revokeObjectURL(a.href);
  } catch (err) {
    alert(err.message);
  }
});

el.btnTheme.addEventListener('click', () => {
  const dark = document.documentElement.getAttribute('data-theme') === 'dark';
  applyTheme(dark ? 'light' : 'dark');
});

el.btnAiChat.addEventListener('click', () => {
  const open = el.aiSplit.hasAttribute('collapsed');
  el.aiSplit.toggleAttribute('collapsed', !open);
  el.aiChatPane.classList.toggle('hidden', !open);
  el.btnAiChat.classList.toggle('active', open);
  if (open) syncAiChatContext();
});

el.aiChat?.addEventListener('close-request', () => {
  el.aiSplit.setAttribute('collapsed', '');
  el.aiChatPane.classList.add('hidden');
  el.btnAiChat.classList.remove('active');
});

el.aiChat?.addEventListener('apply-sql', async (e) => {
  const { sql = '', mode = 'replace' } = e.detail || {};
  if (!sql) return;
  const tab = activeTab();
  if (!tab) return;
  if (mode === 'new-tab') {
    await openNewQueryTab(tab.serverId, tab.database, sql);
  } else if (editorView) {
    editorView.value = sql;
    tab.sql = sql;
    syncAiChatContext();
    editorView.focus();
  }
});

el.btnRoLock.addEventListener('click', async () => {
  const tab = activeTab();
  const srv = tab ? state.servers.get(tab.serverId) : null;
  if (!srv || !srv.readOnly) return;
  try {
    const resp = await api.setServerReadOnly(srv.id, !srv.unlocked);
    if (resp.server) {
      state.servers.set(resp.server.id, resp.server);
      explorer.updateServer(resp.server);
      renderTabs();
      updateToolbarAndStatus();
    }
  } catch (err) {
    alert(`Failed to update read-only lock: ${err.message}`);
  }
});

el.dbPicker.addEventListener('field-change', async (e) => {
  const tab = activeTab();
  const nextDb = e.detail?.value;
  if (!tab || !nextDb || nextDb === tab.database) return;
  try {
    const resp = await api.switchDatabase(tab.tabId, nextDb);
    tab.database = resp.database || nextDb;
    updateToolbarAndStatus();
  } catch (err) {
    alert(`Failed to switch database: ${err.message}`);
    el.dbPicker.value = tab.database;
  }
});

document.querySelectorAll('.res-tab').forEach((btn) => {
  btn.addEventListener('click', () => selectResultsTab(btn.dataset.resTab));
});

el.cfDialect.addEventListener('field-change', (e) => {
  const d = e.detail?.value;
  if (DEFAULT_PORTS[d]) {
    const cur = el.cfPort.value;
    if (!cur || Object.values(DEFAULT_PORTS).includes(String(cur))) {
      el.cfPort.value = DEFAULT_PORTS[d];
      el.connectForm.rowElement.setField('port', DEFAULT_PORTS[d]);
    }
  }
});

let customEnvColorTouched = false;
el.cfEnv.addEventListener('input', () => {
  const preset = DEFAULT_ENV_COLORS[el.cfEnv.value.trim().toLowerCase()];
  if (preset && (!customEnvColorTouched || !el.cfEnvColor.value.trim())) {
    el.cfEnvColor.value = preset;
    el.cfEnvSwatch.value = preset;
    el.connectForm.rowElement.setField('envColor', preset);
  }
});
el.cfEnvSwatch.addEventListener('input', () => {
  customEnvColorTouched = true;
  el.cfEnvColor.value = el.cfEnvSwatch.value;
  el.connectForm.rowElement.setField('envColor', el.cfEnvSwatch.value);
});
el.cfEnvColor.addEventListener('input', () => {
  customEnvColorTouched = Boolean(el.cfEnvColor.value.trim());
  const val = el.cfEnvColor.value.trim();
  if (/^#[0-9a-fA-F]{6}$/.test(val)) el.cfEnvSwatch.value = val;
});
el.btnClearEnvColor.addEventListener('click', () => {
  customEnvColorTouched = false;
  el.cfEnvColor.value = '';
  el.cfEnvSwatch.value = '#64748b';
  el.connectForm.rowElement.setField('envColor', '');
});

el.selSavedProfile.addEventListener('change', () => {
  const idx = el.selSavedProfile.value;
  el.btnDeleteProfile.disabled = idx === '';
  if (idx === '') return;
  const list = loadProfiles();
  const p = list[Number(idx)];
  if (!p) return;
  customEnvColorTouched = Boolean(p.envColor);
  if (/^#[0-9a-fA-F]{6}$/.test(p.envColor || '')) {
    el.cfEnvSwatch.value = p.envColor;
  } else {
    el.cfEnvSwatch.value = '#64748b';
  }
  el.connectForm.rowElement.setData({ env: '', envColor: '', readOnly: false, ...p, password: '' }, { markClean: false });
});

el.btnDeleteProfile.addEventListener('click', () => {
  const idx = el.selSavedProfile.value;
  if (idx === '') return;
  const list = loadProfiles();
  list.splice(Number(idx), 1);
  saveProfiles(list);
});

function buildConnectPayload() {
  const v = el.connectForm.values();
  return {
    dialect: v.dialect || 'sqlserver',
    label: v.label || '',
    dsn: v.dsn || '',
    host: v.host || '',
    port: Number(v.port || 0) || 0,
    user: v.user || '',
    password: v.password || '',
    database: v.database || '',
    encrypt: v.encrypt || 'optional',
    env: (v.env || '').trim(),
    envColor: (v.envColor || '').trim(),
    readOnly: Boolean(v.readOnly),
  };
}

el.btnTestConn.addEventListener('click', async () => {
  el.testConnResult.className = 'test-conn-result';
  el.testConnResult.textContent = 'Testing connection...';
  try {
    const res = await api.testConnection(buildConnectPayload());
    el.testConnResult.className = 'test-conn-result ok';
    el.testConnResult.textContent = `Connected: ${res.banner || res.serverVersion} (${res.encryption || 'ok'})`;
  } catch (err) {
    el.testConnResult.className = 'test-conn-result err';
    el.testConnResult.textContent = err.message;
  }
});

el.connectForm.addEventListener('form-submit', async (e) => {
  e.preventDefault();
  const payload = buildConnectPayload();
  el.connectForm.clearErrors();
  try {
    const resp = await api.connectServer(payload);
    const sum = resp.server;
    state.servers.set(sum.id, sum);

    if (el.chkSaveProfile.checked) {
      const list = loadProfiles();
      const withoutPwd = { ...payload, password: '' };
      const dupIdx = list.findIndex((x) =>
        x.dialect === withoutPwd.dialect &&
        x.host === withoutPwd.host &&
        x.port === withoutPwd.port &&
        x.user === withoutPwd.user &&
        x.database === withoutPwd.database &&
        (x.env || '') === (withoutPwd.env || ''));
      if (dupIdx >= 0) list[dupIdx] = withoutPwd;
      else list.push(withoutPwd);
      saveProfiles(list);
    }

    el.dialog.close();
    await explorer.addAndExpandServer(sum);
    await openNewQueryTab(sum.id, sum.database || '');
  } catch (err) {
    el.connectForm.setErrors({ formError: err.message });
  }
});

document.addEventListener('keydown', (e) => {
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'o') {
    e.preventDefault();
    openConnectDialog();
  } else if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'n') {
    if (state.servers.size > 0) {
      e.preventDefault();
      openNewQueryTab();
    }
  } else if (e.altKey && (e.key === 'Pause' || e.key === 'Break')) {
    e.preventDefault();
    cancelCurrentTab();
  }
});

// ---- Bootstrap

async function init() {
  applyTheme(localStorage.getItem(THEME_KEY) || 'light');
  try {
    const boot = await api.bootstrap();
    if (el.aiChat && api.token) {
      el.aiChat.proxyHeaders = { 'X-Studio-Token': api.token };
    }
    (boot.servers || []).forEach((s) => state.servers.set(s.id, s));
    explorer.setServers(boot.servers || []);
    updateToolbarAndStatus();
  } catch (err) {
    el.sbStatus.textContent = `Bootstrap error: ${err.message}`;
  }
}

init();
