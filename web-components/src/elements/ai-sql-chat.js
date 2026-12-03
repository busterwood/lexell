import { SHARED_VARS_CSS, createShadow } from '../styles.js';
import { buildSqlContextSystemPrompt, streamOpenAIChat } from '../core/ai-client.js';

const AI_CHAT_CSS = `
${SHARED_VARS_CSS}

:host {
  display: flex;
  flex-direction: column;
  width: 100%;
  height: 100%;
  min-width: 0;
  min-height: 0;
  background: var(--bui-bg);
  color: var(--bui-text);
  border-left: 1px solid var(--bui-border);
}

.hidden {
  display: none !important;
}

.chat-head {
  display: flex;
  align-items: center;
  gap: 6px;
  padding: 6px 10px;
  background: var(--bui-bg-header);
  border-bottom: 1px solid var(--bui-border);
  flex-shrink: 0;
}

.chat-title {
  font-weight: 700;
  font-size: 12.5px;
}

.chat-model-pill {
  font-size: 10.5px;
  font-weight: 600;
  padding: 1px 6px;
  border-radius: 10px;
  background: var(--bui-bg-subtle);
  border: 1px solid var(--bui-border);
  color: var(--bui-text-muted);
  max-width: 150px;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.chat-model-pill.ok {
  background: var(--bui-bg-selected);
  color: var(--bui-accent);
  border-color: rgba(0, 103, 192, 0.3);
}

.head-spacer {
  flex: 1 1 auto;
}

.c-btn {
  height: 24px;
  padding: 0 8px;
  border: 1px solid var(--bui-border);
  border-radius: var(--bui-radius);
  background: var(--bui-bg);
  color: var(--bui-text);
  font-family: inherit;
  font-size: 11.5px;
  cursor: pointer;
  white-space: nowrap;
}

.c-btn:hover:not(:disabled) {
  background: var(--bui-bg-hover);
  border-color: var(--bui-accent);
}

.c-btn.active {
  background: var(--bui-accent);
  border-color: var(--bui-accent);
  color: var(--bui-accent-text);
}

.c-btn.primary {
  background: var(--bui-accent);
  border-color: var(--bui-accent);
  color: var(--bui-accent-text);
  font-weight: 600;
}

.c-btn.danger {
  border-color: var(--bui-danger);
  color: var(--bui-danger);
}

.c-btn:disabled {
  opacity: 0.45;
  cursor: default;
}

/* Settings Drawer */
.settings-pane {
  padding: 10px;
  background: var(--bui-bg-subtle);
  border-bottom: 1px solid var(--bui-border);
  display: flex;
  flex-direction: column;
  gap: 8px;
  flex-shrink: 0;
}

.s-field {
  display: flex;
  flex-direction: column;
  gap: 3px;
}

.s-field label {
  font-size: 11px;
  font-weight: 600;
  color: var(--bui-text-muted);
}

.s-field input[type="text"],
.s-field input[type="url"],
.s-field input[type="password"] {
  height: 26px;
  padding: 3px 7px;
  border: 1px solid var(--bui-border);
  border-radius: var(--bui-radius);
  background: var(--bui-bg);
  color: var(--bui-text);
  font-family: var(--bui-font-mono);
  font-size: 11.5px;
}

.s-field input:focus {
  outline: none;
  border-color: var(--bui-accent);
  box-shadow: var(--bui-focus-ring);
}

.s-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  flex-wrap: wrap;
}

.s-check {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  font-size: 11px;
  color: var(--bui-text-muted);
  cursor: pointer;
}

.s-note {
  font-size: 10.5px;
  color: var(--bui-text-muted);
  line-height: 1.35;
}

/* Context & Quick Actions Strip */
.ctx-bar {
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 5px 10px;
  background: var(--bui-bg-subtle);
  border-bottom: 1px solid var(--bui-border);
  font-size: 11px;
  color: var(--bui-text-muted);
  flex-wrap: wrap;
  flex-shrink: 0;
}

.ctx-tag {
  font-weight: 700;
  color: var(--bui-text);
}

.ctx-chk {
  display: inline-flex;
  align-items: center;
  gap: 3px;
  cursor: pointer;
}

.prompts-bar {
  display: flex;
  gap: 5px;
  padding: 6px 10px;
  border-bottom: 1px solid var(--bui-border);
  background: var(--bui-bg);
  flex-wrap: wrap;
  flex-shrink: 0;
}

.chip-btn {
  height: 22px;
  padding: 0 8px;
  border-radius: 11px;
  border: 1px solid var(--bui-border);
  background: var(--bui-bg-subtle);
  color: var(--bui-text);
  font-family: inherit;
  font-size: 11px;
  cursor: pointer;
}

.chip-btn:hover:not(:disabled) {
  background: var(--bui-bg-hover);
  border-color: var(--bui-accent);
  color: var(--bui-accent);
}

.chip-btn:disabled {
  opacity: 0.4;
  cursor: default;
}

/* Chat Messages */
.chat-messages {
  flex: 1 1 auto;
  min-height: 0;
  overflow: auto;
  padding: 10px;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.chat-empty {
  padding: 16px 8px;
  color: var(--bui-text-muted);
  font-size: 12px;
  line-height: 1.5;
}

.msg {
  display: flex;
  flex-direction: column;
  gap: 4px;
  max-width: 100%;
}

.msg-role {
  font-size: 10.5px;
  font-weight: 700;
  text-transform: uppercase;
  letter-spacing: 0.04em;
  color: var(--bui-text-muted);
}

.msg.user .msg-role {
  color: var(--bui-accent);
}

.msg.error .msg-role {
  color: var(--bui-danger);
}

.msg-bubble {
  padding: 8px 10px;
  border-radius: 4px;
  border: 1px solid var(--bui-border);
  background: var(--bui-bg-subtle);
  font-size: 12.5px;
  line-height: 1.48;
  word-break: break-word;
}

.msg.user .msg-bubble {
  background: var(--bui-bg-hover);
  border-color: rgba(0, 103, 192, 0.28);
}

.msg.assistant .msg-bubble {
  background: var(--bui-bg);
}

.msg.error .msg-bubble {
  background: var(--bui-danger-bg);
  border-color: rgba(198, 40, 40, 0.4);
  color: var(--bui-danger);
}

.msg-text-seg {
  white-space: pre-wrap;
}

.inline-code {
  font-family: var(--bui-font-mono);
  font-size: 11.5px;
  background: var(--bui-bg-subtle);
  border: 1px solid var(--bui-border);
  border-radius: 2px;
  padding: 0 4px;
}

.sql-block {
  margin: 6px 0;
  border: 1px solid var(--bui-border);
  border-radius: 3px;
  overflow: hidden;
  background: var(--bui-bg-subtle);
}

.sql-block-head {
  display: flex;
  align-items: center;
  gap: 5px;
  padding: 4px 7px;
  background: var(--bui-bg-header);
  border-bottom: 1px solid var(--bui-border);
  font-size: 10.5px;
  color: var(--bui-text-muted);
}

.sql-block-head .head-spacer {
  flex: 1 1 auto;
}

.sql-act-btn {
  height: 20px;
  padding: 0 6px;
  border: 1px solid var(--bui-border);
  border-radius: 2px;
  background: var(--bui-bg);
  color: var(--bui-text);
  font-size: 10.5px;
  cursor: pointer;
}

.sql-act-btn:hover {
  background: var(--bui-bg-hover);
  border-color: var(--bui-accent);
  color: var(--bui-accent);
}

.sql-block pre {
  margin: 0;
  padding: 8px;
  overflow: auto;
  font-family: var(--bui-font-mono);
  font-size: 11.5px;
  line-height: 1.42;
  white-space: pre;
}

/* Composer */
.composer {
  padding: 8px 10px;
  border-top: 1px solid var(--bui-border);
  background: var(--bui-bg-header);
  display: flex;
  flex-direction: column;
  gap: 6px;
  flex-shrink: 0;
}

.composer textarea {
  width: 100%;
  min-height: 54px;
  max-height: 140px;
  resize: vertical;
  padding: 6px 8px;
  border: 1px solid var(--bui-border);
  border-radius: var(--bui-radius);
  background: var(--bui-bg);
  color: var(--bui-text);
  font-family: inherit;
  font-size: 12.5px;
  line-height: 1.4;
}

.composer textarea:focus {
  outline: none;
  border-color: var(--bui-accent);
  box-shadow: var(--bui-focus-ring);
}

.composer-foot {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
}

.composer-hint {
  font-size: 10.5px;
  color: var(--bui-text-muted);
}
`;

function appendFormattedSegment(parent, text) {
  const seg = document.createElement('span');
  seg.className = 'msg-text-seg';
  // Render `inline code` and **bold** cleanly without innerHTML
  const tokenRe = /(`[^`\n]+`|\*\*[^*\n]+\*\*)/g;
  let lastIdx = 0;
  let m;
  while ((m = tokenRe.exec(text)) !== null) {
    if (m.index > lastIdx) {
      seg.appendChild(document.createTextNode(text.slice(lastIdx, m.index)));
    }
    const tok = m[0];
    if (tok.startsWith('`')) {
      const code = document.createElement('code');
      code.className = 'inline-code';
      code.textContent = tok.slice(1, -1);
      seg.appendChild(code);
    } else {
      const strong = document.createElement('strong');
      strong.textContent = tok.slice(2, -2);
      seg.appendChild(strong);
    }
    lastIdx = tokenRe.lastIndex;
  }
  if (lastIdx < text.length) {
    seg.appendChild(document.createTextNode(text.slice(lastIdx)));
  }
  parent.appendChild(seg);
}

/**
 * <ai-sql-chat storage-key="lexell.sqlstudio.ai.v1">
 * Pure client-side OpenAI-compatible AI SQL & Execution Plan assistant.
 */
export class AiSqlChatElement extends HTMLElement {
  static get observedAttributes() {
    return ['storage-key', 'proxy-url'];
  }

  constructor() {
    super();
    this._config = {
      baseUrl: 'https://api.openai.com/v1',
      model: 'gpt-4.1-mini',
      apiKey: '',
      rememberKey: false,
      useProxy: true,
    };
    this._proxyHeaders = {};
    this._context = {};
    this._messages = []; // [{ role: 'user' | 'assistant' | 'error', content: string }]
    this._busy = false;
    this._abortCtrl = null;
    this._settingsOpen = false;

    const shadow = createShadow(this, AI_CHAT_CSS, `
      <div class="chat-head">
        <span class="chat-title">✦ AI Assistant</span>
        <span class="chat-model-pill" id="model-pill">Unconfigured</span>
        <div class="head-spacer"></div>
        <button class="c-btn" id="btn-settings" type="button" title="OpenAI API & Model Settings">⚙ Settings</button>
        <button class="c-btn" id="btn-clear" type="button" title="Clear conversation">Clear</button>
        <button class="c-btn" id="btn-close" type="button" title="Close AI Assistant">×</button>
      </div>

      <div class="settings-pane hidden" id="settings-pane">
        <div class="s-field">
          <label for="cfg-url">OpenAI API Base URL / Endpoint</label>
          <input id="cfg-url" type="url" placeholder="https://api.openai.com/v1 or http://127.0.0.1:11434/v1" />
        </div>
        <div class="s-field">
          <label for="cfg-model">Model</label>
          <input id="cfg-model" type="text" placeholder="gpt-4.1-mini, o4-mini, llama3.2..." />
        </div>
        <div class="s-field">
          <label for="cfg-key">API Key (optional for local servers)</label>
          <input id="cfg-key" type="password" autocomplete="off" placeholder="sk-..." />
        </div>
        <div class="s-row">
          <label class="s-check">
            <input id="cfg-remember-key" type="checkbox" />
            <span>Remember key in browser storage</span>
          </label>
          <button class="c-btn primary" id="btn-save-cfg" type="button">Done</button>
        </div>
        <label class="s-check" id="row-proxy">
          <input id="cfg-use-proxy" type="checkbox" checked />
          <span>Forward via local server (avoids CORS issues)</span>
        </label>
        <div class="s-note" id="cfg-note">Configure API endpoint &amp; model; credentials remain in your browser.</div>
      </div>

      <div class="ctx-bar" id="ctx-bar">
        <span class="ctx-tag" id="ctx-summary">No active tab</span>
        <div class="head-spacer"></div>
        <label class="ctx-chk" title="Include editor SQL query in prompt"><input id="chk-inc-query" type="checkbox" checked /><span>Query</span></label>
        <label class="ctx-chk" title="Include execution plan in prompt"><input id="chk-inc-plan" type="checkbox" checked /><span>Plan</span></label>
        <label class="ctx-chk" title="Include last result/error in prompt"><input id="chk-inc-err" type="checkbox" checked /><span>Result</span></label>
      </div>

      <div class="prompts-bar">
        <button class="chip-btn" data-prompt="Explain what this query does step by step for this SQL dialect." type="button">Explain Query</button>
        <button class="chip-btn" data-prompt="Analyze the current execution plan, highlight bottlenecks or scans, and explain why they happen." type="button">Analyze Plan</button>
        <button class="chip-btn" data-prompt="Optimize this query and suggest any helpful indexes based on the SQL and execution plan." type="button">Optimize Query</button>
        <button class="chip-btn" data-prompt="Diagnose the error in the last execution and provide a corrected query." id="btn-fix-err" type="button">Fix Error</button>
      </div>

      <div class="chat-messages" id="chat-messages"></div>

      <div class="composer">
        <textarea id="chat-input" placeholder="Ask about your SQL query, execution plan, indexes, or errors..."></textarea>
        <div class="composer-foot">
          <span class="composer-hint">Enter to send · Shift+Enter newline</span>
          <div>
            <button class="c-btn danger hidden" id="btn-stop" type="button">■ Stop</button>
            <button class="c-btn primary" id="btn-send" type="button">Send</button>
          </div>
        </div>
      </div>
    `);

    this._el = {
      modelPill: shadow.getElementById('model-pill'),
      btnSettings: shadow.getElementById('btn-settings'),
      btnClear: shadow.getElementById('btn-clear'),
      btnClose: shadow.getElementById('btn-close'),
      settingsPane: shadow.getElementById('settings-pane'),
      cfgUrl: shadow.getElementById('cfg-url'),
      cfgModel: shadow.getElementById('cfg-model'),
      cfgKey: shadow.getElementById('cfg-key'),
      cfgRememberKey: shadow.getElementById('cfg-remember-key'),
      rowProxy: shadow.getElementById('row-proxy'),
      cfgUseProxy: shadow.getElementById('cfg-use-proxy'),
      cfgNote: shadow.getElementById('cfg-note'),
      btnSaveCfg: shadow.getElementById('btn-save-cfg'),
      ctxSummary: shadow.getElementById('ctx-summary'),
      chkIncQuery: shadow.getElementById('chk-inc-query'),
      chkIncPlan: shadow.getElementById('chk-inc-plan'),
      chkIncErr: shadow.getElementById('chk-inc-err'),
      chips: Array.from(shadow.querySelectorAll('.chip-btn')),
      messagesEl: shadow.getElementById('chat-messages'),
      inputEl: shadow.getElementById('chat-input'),
      btnSend: shadow.getElementById('btn-send'),
      btnStop: shadow.getElementById('btn-stop'),
    };

    this._wireEvents();
  }

  connectedCallback() {
    this._loadConfig();
    if (!this._isConfigured()) {
      this._settingsOpen = true;
    }
    this._syncSettingsInputs();
    this._renderState();
    this._renderMessages();
  }

  _storageKey() {
    return this.getAttribute('storage-key') || 'bui.ai.sql.chat.v1';
  }

  _loadConfig() {
    try {
      const raw = localStorage.getItem(this._storageKey());
      if (!raw) return;
      const saved = JSON.parse(raw);
      if (saved && typeof saved === 'object') {
        if (saved.baseUrl !== undefined) this._config.baseUrl = String(saved.baseUrl);
        if (saved.model !== undefined) this._config.model = String(saved.model);
        this._config.rememberKey = Boolean(saved.rememberKey);
        if (saved.useProxy !== undefined) this._config.useProxy = Boolean(saved.useProxy);
        if (this._config.rememberKey && saved.apiKey) {
          this._config.apiKey = String(saved.apiKey);
        }
      }
    } catch {
      // Ignore storage errors
    }
  }

  _saveConfig() {
    try {
      const payload = {
        baseUrl: this._config.baseUrl,
        model: this._config.model,
        rememberKey: this._config.rememberKey,
        useProxy: this._config.useProxy,
      };
      if (this._config.rememberKey) {
        payload.apiKey = this._config.apiKey;
      }
      localStorage.setItem(this._storageKey(), JSON.stringify(payload));
    } catch {
      // Ignore storage errors
    }
  }

  _syncSettingsInputs() {
    this._el.cfgUrl.value = this._config.baseUrl;
    this._el.cfgModel.value = this._config.model;
    this._el.cfgKey.value = this._config.apiKey;
    this._el.cfgRememberKey.checked = this._config.rememberKey;
    this._el.cfgUseProxy.checked = this._config.useProxy;
  }

  _readSettingsInputs() {
    this._config.baseUrl = this._el.cfgUrl.value.trim();
    this._config.model = this._el.cfgModel.value.trim();
    this._config.apiKey = this._el.cfgKey.value;
    this._config.rememberKey = Boolean(this._el.cfgRememberKey.checked);
    this._config.useProxy = Boolean(this._el.cfgUseProxy.checked);
    this._saveConfig();
    this._renderState();
  }

  get proxyHeaders() {
    return this._proxyHeaders;
  }

  set proxyHeaders(h) {
    this._proxyHeaders = h || {};
  }

  _isConfigured() {
    return Boolean(this._config.baseUrl.trim() && this._config.model.trim());
  }

  setConfig(cfg = {}) {
    if (cfg.baseUrl !== undefined) this._config.baseUrl = String(cfg.baseUrl).trim();
    if (cfg.model !== undefined) this._config.model = String(cfg.model).trim();
    if (cfg.apiKey !== undefined) this._config.apiKey = String(cfg.apiKey);
    if (cfg.rememberKey !== undefined) this._config.rememberKey = Boolean(cfg.rememberKey);
    if (cfg.useProxy !== undefined) this._config.useProxy = Boolean(cfg.useProxy);
    this._saveConfig();
    this._syncSettingsInputs();
    this._renderState();
  }

  getConfig() {
    return { ...this._config };
  }

  setContext(ctx = {}) {
    this._context = ctx || {};
    this._renderState();
  }

  clearChat() {
    if (this._busy) this.stop();
    this._messages = [];
    this._renderMessages();
  }

  stop() {
    this._abortCtrl?.abort();
  }

  _wireEvents() {
    this._el.btnSettings.addEventListener('click', () => {
      this._settingsOpen = !this._settingsOpen;
      this._renderState();
    });
    this._el.btnSaveCfg.addEventListener('click', () => {
      this._readSettingsInputs();
      if (this._isConfigured()) {
        this._settingsOpen = false;
        this._renderState();
      }
    });
    for (const inp of [this._el.cfgUrl, this._el.cfgModel, this._el.cfgKey, this._el.cfgRememberKey, this._el.cfgUseProxy]) {
      inp.addEventListener('change', () => this._readSettingsInputs());
    }
    this._el.btnClear.addEventListener('click', () => this.clearChat());
    this._el.btnClose.addEventListener('click', () => {
      this.dispatchEvent(new CustomEvent('close-request', { bubbles: true, composed: true }));
    });
    this._el.btnSend.addEventListener('click', () => this.sendMessage(this._el.inputEl.value));
    this._el.btnStop.addEventListener('click', () => this.stop());

    this._el.chips.forEach((btn) => {
      btn.addEventListener('click', () => {
        const prompt = btn.dataset.prompt || '';
        if (prompt) this.sendMessage(prompt);
      });
    });

    this._el.inputEl.addEventListener('keydown', (e) => {
      if (e.key === 'Enter' && !e.shiftKey) {
        e.preventDefault();
        this.sendMessage(this._el.inputEl.value);
      }
    });
  }

  _renderState() {
    const okCfg = this._isConfigured();
    this._el.settingsPane.classList.toggle('hidden', !this._settingsOpen);
    this._el.btnSettings.classList.toggle('active', this._settingsOpen);
    const hasProxy = Boolean(this.getAttribute('proxy-url'));
    this._el.rowProxy.classList.toggle('hidden', !hasProxy);
    this._el.modelPill.textContent = okCfg ? this._config.model : 'Unconfigured';
    this._el.modelPill.classList.toggle('ok', okCfg);

    const ctx = this._context || {};
    const parts = [];
    if (ctx.dialect) parts.push(ctx.dialect.toUpperCase());
    if (ctx.database) parts.push(ctx.database);
    const qText = (ctx.selectedSql || '').trim() || (ctx.sql || '').trim();
    if (qText) {
      const ln = qText.split('\n').length;
      parts.push(`SQL ${ln}L`);
    }
    if (ctx.lastPlan?.plan) {
      const ops = ctx.planSummary?.operatorCount;
      parts.push(ops ? `Plan (${ops} ops)` : 'Plan');
    }
    this._el.ctxSummary.textContent = parts.length > 0 ? parts.join(' · ') : 'No active query';

    this._el.btnSend.disabled = this._busy;
    this._el.btnSend.classList.toggle('hidden', this._busy);
    this._el.btnStop.classList.toggle('hidden', !this._busy);
    this._el.chips.forEach((b) => { b.disabled = this._busy; });
  }

  _renderMessageBody(bubble, content) {
    bubble.innerHTML = '';
    const src = String(content || '');
    const fenceRe = /```([A-Za-z0-9_-]*)\r?\n([\s\S]*?)```/g;
    let last = 0;
    let m;
    while ((m = fenceRe.exec(src)) !== null) {
      if (m.index > last) {
        appendFormattedSegment(bubble, src.slice(last, m.index));
      }
      const lang = (m[1] || 'text').toLowerCase();
      const code = m[2].replace(/\n$/, '');
      const isSql = !lang || ['sql', 'tsql', 'pgsql', 'postgresql', 'plsql', 'oracle'].includes(lang);

      const blk = document.createElement('div');
      blk.className = 'sql-block';
      const head = document.createElement('div');
      head.className = 'sql-block-head';
      const lbl = document.createElement('span');
      lbl.textContent = lang.toUpperCase();
      const sp = document.createElement('div');
      sp.className = 'head-spacer';

      const btnCopy = document.createElement('button');
      btnCopy.type = 'button';
      btnCopy.className = 'sql-act-btn';
      btnCopy.textContent = 'Copy';
      btnCopy.addEventListener('click', () => {
        navigator.clipboard?.writeText(code).catch(() => {});
      });

      head.append(lbl, sp, btnCopy);
      if (isSql) {
        const btnReplace = document.createElement('button');
        btnReplace.type = 'button';
        btnReplace.className = 'sql-act-btn';
        btnReplace.textContent = 'Apply';
        btnReplace.title = 'Replace active editor SQL';
        btnReplace.addEventListener('click', () => {
          this.dispatchEvent(new CustomEvent('apply-sql', {
            detail: { sql: code, mode: 'replace' },
            bubbles: true,
            composed: true,
          }));
        });

        const btnNewTab = document.createElement('button');
        btnNewTab.type = 'button';
        btnNewTab.className = 'sql-act-btn';
        btnNewTab.textContent = 'New Tab';
        btnNewTab.title = 'Open suggested SQL in a new query tab';
        btnNewTab.addEventListener('click', () => {
          this.dispatchEvent(new CustomEvent('apply-sql', {
            detail: { sql: code, mode: 'new-tab' },
            bubbles: true,
            composed: true,
          }));
        });
        head.append(btnReplace, btnNewTab);
      }

      const pre = document.createElement('pre');
      pre.textContent = code;
      blk.append(head, pre);
      bubble.appendChild(blk);
      last = fenceRe.lastIndex;
    }
    if (last < src.length) {
      appendFormattedSegment(bubble, src.slice(last));
    }
    if (!src) {
      appendFormattedSegment(bubble, '...');
    }
  }

  _renderMessages() {
    const box = this._el.messagesEl;
    box.innerHTML = '';
    if (this._messages.length === 0) {
      const empty = document.createElement('div');
      empty.className = 'chat-empty';
      empty.textContent = 'Configure an OpenAI-compatible endpoint & model in Settings, then ask questions about your current query, execution plan, or errors.';
      box.appendChild(empty);
      return;
    }
    for (const m of this._messages) {
      const wrap = document.createElement('div');
      wrap.className = `msg ${m.role}`;
      const role = document.createElement('div');
      role.className = 'msg-role';
      role.textContent = m.role === 'user' ? 'You' : m.role === 'error' ? 'Error' : `Assistant (${this._config.model || 'AI'})`;
      const bubble = document.createElement('div');
      bubble.className = 'msg-bubble';
      if (m.role === 'assistant') {
        this._renderMessageBody(bubble, m.content);
      } else {
        bubble.textContent = m.content;
      }
      wrap.append(role, bubble);
      box.appendChild(wrap);
    }
    box.scrollTop = box.scrollHeight;
  }

  async sendMessage(rawText) {
    const text = (rawText || '').trim();
    if (!text || this._busy) return;

    this._readSettingsInputs();
    if (!this._isConfigured()) {
      this._settingsOpen = true;
      this._renderState();
      this._messages.push({ role: 'error', content: 'Please configure API Base URL and Model in Settings first.' });
      this._renderMessages();
      return;
    }

    this._el.inputEl.value = '';
    this._messages.push({ role: 'user', content: text });
    const assistantMsg = { role: 'assistant', content: '' };
    this._messages.push(assistantMsg);
    this._busy = true;
    this._abortCtrl = new AbortController();
    this._renderState();
    this._renderMessages();

    const sysPrompt = buildSqlContextSystemPrompt(this._context, {
      includeQuery: this._el.chkIncQuery.checked,
      includePlan: this._el.chkIncPlan.checked,
      includeError: this._el.chkIncErr.checked,
    });

    const history = this._messages
      .slice(0, -1) // exclude placeholder empty assistant message
      .filter((m) => m.role === 'user' || m.role === 'assistant')
      .slice(-16)
      .map((m) => ({ role: m.role, content: m.content }));

    const apiMessages = [
      { role: 'system', content: sysPrompt },
      ...history,
    ];

    try {
      const proxyUrl = this._config.useProxy ? (this.getAttribute('proxy-url') || '') : '';
      await streamOpenAIChat({
        baseUrl: this._config.baseUrl,
        apiKey: this._config.apiKey,
        model: this._config.model,
        messages: apiMessages,
        proxyUrl,
        proxyHeaders: this._proxyHeaders,
        signal: this._abortCtrl.signal,
        onDelta: (chunk) => {
          assistantMsg.content += chunk;
          const bubbles = this._el.messagesEl.querySelectorAll('.msg.assistant .msg-bubble');
          const lastBubble = bubbles[bubbles.length - 1];
          if (lastBubble) {
            this._renderMessageBody(lastBubble, assistantMsg.content);
            this._el.messagesEl.scrollTop = this._el.messagesEl.scrollHeight;
          }
        },
      });
      if (!assistantMsg.content) {
        assistantMsg.content = '(No response returned by model.)';
        this._renderMessages();
      }
    } catch (err) {
      if (err.name === 'AbortError') {
        if (!assistantMsg.content) assistantMsg.content = '[Stopped]';
        else assistantMsg.content += '\n\n[Stopped]';
      } else {
        assistantMsg.role = 'error';
        assistantMsg.content = err.message || 'Chat request failed.';
      }
      this._renderMessages();
    } finally {
      this._busy = false;
      this._abortCtrl = null;
      this._renderState();
    }
  }
}

export function registerAiSqlChat() {
  if (typeof customElements !== 'undefined' && !customElements.get('ai-sql-chat')) {
    customElements.define('ai-sql-chat', AiSqlChatElement);
  }
}
