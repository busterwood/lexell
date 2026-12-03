import { SHARED_VARS_CSS, createShadow } from '../styles.js';
import { parseExecutionPlan } from '../core/plan-parser.js';

const PLAN_CSS = `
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
}

.ep-toolbar {
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 5px 10px;
  background: var(--bui-bg-header);
  border-bottom: 1px solid var(--bui-border);
  flex-shrink: 0;
  flex-wrap: wrap;
}

.ep-badge {
  font-size: 10.5px;
  font-weight: 700;
  padding: 2px 6px;
  border-radius: 3px;
  background: var(--bui-bg-selected);
  color: var(--bui-accent);
  letter-spacing: 0.03em;
  text-transform: uppercase;
}

.ep-stats {
  display: flex;
  align-items: center;
  gap: 10px;
  font-size: 11.5px;
  color: var(--bui-text-muted);
}

.ep-stat strong {
  color: var(--bui-text);
  font-weight: 600;
}

.ep-warn-pill {
  font-size: 11px;
  font-weight: 600;
  padding: 1px 7px;
  border-radius: 10px;
  background: var(--bui-bg-dirty);
  color: var(--bui-dirty);
  border: 1px solid rgba(180, 83, 9, 0.35);
}

.ep-spacer {
  flex: 1 1 auto;
}

.ep-stmt-sel,
.ep-btn {
  height: 24px;
  padding: 0 8px;
  border: 1px solid var(--bui-border);
  background: var(--bui-bg);
  color: var(--bui-text);
  border-radius: var(--bui-radius);
  font-size: 11.5px;
  font-family: inherit;
  cursor: pointer;
}

.ep-btn:hover:not(:disabled) {
  background: var(--bui-bg-hover);
  border-color: var(--bui-border-strong);
}

.ep-btn.active {
  background: var(--bui-accent);
  border-color: var(--bui-accent);
  color: var(--bui-accent-text);
  font-weight: 600;
}

.ep-btn:disabled {
  opacity: 0.45;
  cursor: default;
}

.ep-group {
  display: inline-flex;
  align-items: center;
  gap: 3px;
}

.ep-zoom-lbl {
  min-width: 40px;
  text-align: center;
  font-size: 11.5px;
  color: var(--bui-text-muted);
}

.ep-missing-banner {
  display: flex;
  flex-direction: column;
  gap: 4px;
  padding: 6px 10px;
  background: var(--bui-bg-dirty);
  border-bottom: 1px solid var(--bui-border);
  font-size: 11.5px;
  flex-shrink: 0;
}

.ep-missing-banner.hidden,
.ep-notes-bar.hidden,
.ep-inspector.hidden {
  display: none;
}

.ep-missing-item {
  display: flex;
  align-items: center;
  gap: 8px;
  flex-wrap: wrap;
}

.ep-missing-title {
  font-weight: 700;
  color: var(--bui-dirty);
}

.ep-missing-ddl {
  font-family: var(--bui-font-mono);
  font-size: 11px;
  color: var(--bui-text);
  background: var(--bui-bg);
  padding: 2px 6px;
  border: 1px solid var(--bui-border);
  border-radius: var(--bui-radius);
  user-select: all;
}

.ep-body {
  flex: 1 1 auto;
  min-height: 0;
  display: flex;
  overflow: hidden;
  position: relative;
}

.ep-main {
  flex: 1 1 auto;
  min-width: 0;
  min-height: 0;
  overflow: auto;
  position: relative;
  background: var(--bui-bg-subtle);
}

.ep-empty {
  padding: 22px;
  color: var(--bui-text-muted);
  font-size: 12.5px;
}

.ep-error {
  margin: 12px;
  padding: 10px 12px;
  background: var(--bui-danger-bg);
  color: var(--bui-danger);
  border: 1px solid rgba(198, 40, 40, 0.35);
  border-radius: var(--bui-radius);
  font-family: var(--bui-font-mono);
  font-size: 12px;
  white-space: pre-wrap;
}

.ep-canvas-wrap {
  position: relative;
  transform-origin: 0 0;
}

.ep-edges {
  position: absolute;
  top: 0;
  left: 0;
  pointer-events: none;
  overflow: visible;
}

.ep-edge {
  fill: none;
  stroke: var(--bui-border-strong);
  opacity: 0.72;
}

.ep-edge.hot {
  stroke: var(--bui-dirty);
  opacity: 0.9;
}

.ep-edge-lbl {
  font-family: var(--bui-font-mono);
  font-size: 10px;
  fill: var(--bui-text-muted);
}

.ep-card {
  position: absolute;
  width: 214px;
  height: 82px;
  background: var(--bui-bg);
  border: 1px solid var(--bui-border);
  border-left-width: 4px;
  border-radius: 3px;
  padding: 6px 8px;
  display: flex;
  flex-direction: column;
  justify-content: space-between;
  cursor: pointer;
  user-select: none;
  box-shadow: 0 1px 2px rgba(0, 0, 0, 0.06);
  transition: border-color 80ms ease, box-shadow 80ms ease;
}

.ep-card:hover {
  border-color: var(--bui-accent);
}

.ep-card.selected {
  border-color: var(--bui-accent);
  box-shadow: var(--bui-focus-ring);
  background: var(--bui-bg-hover);
}

.ep-card.cat-scan { border-left-color: #d97706; }
.ep-card.cat-index { border-left-color: #16a34a; }
.ep-card.cat-join { border-left-color: #2563eb; }
.ep-card.cat-sort { border-left-color: #9333ea; }
.ep-card.cat-agg { border-left-color: #4f46e5; }
.ep-card.cat-root { border-left-color: #64748b; }
.ep-card.cat-op { border-left-color: #0284c7; }

.ep-card-top {
  display: flex;
  align-items: center;
  gap: 5px;
  min-width: 0;
}

.ep-op-icon {
  font-size: 12px;
  width: 16px;
  text-align: center;
  flex-shrink: 0;
  color: var(--bui-text-muted);
}

.ep-op-name {
  font-weight: 600;
  font-size: 12px;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
  flex: 1 1 auto;
}

.ep-cost-pill {
  font-size: 10.5px;
  font-weight: 700;
  padding: 1px 5px;
  border-radius: 8px;
  background: var(--bui-bg-subtle);
  color: var(--bui-text);
  flex-shrink: 0;
}

.ep-cost-pill.pct-high {
  background: var(--bui-danger-bg);
  color: var(--bui-danger);
}

.ep-cost-pill.pct-med {
  background: var(--bui-bg-dirty);
  color: var(--bui-dirty);
}

.ep-card-sub {
  font-size: 11px;
  color: var(--bui-text-muted);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.ep-card-foot {
  display: flex;
  flex-direction: column;
  gap: 3px;
}

.ep-metrics {
  display: flex;
  align-items: center;
  justify-content: space-between;
  font-family: var(--bui-font-mono);
  font-size: 10.5px;
  color: var(--bui-text-muted);
}

.ep-warn-tag {
  color: var(--bui-dirty);
  font-weight: 700;
}

.ep-bar-track {
  width: 100%;
  height: 4px;
  background: var(--bui-bg-subtle);
  border-radius: 2px;
  overflow: hidden;
}

.ep-bar-fill {
  height: 100%;
  background: var(--bui-accent);
}

.ep-bar-fill.pct-high { background: var(--bui-danger); }
.ep-bar-fill.pct-med { background: var(--bui-dirty); }

/* Operators Table View */
.ep-table-wrap {
  width: 100%;
  height: 100%;
  overflow: auto;
  background: var(--bui-bg);
}

.ep-table {
  width: 100%;
  border-collapse: collapse;
  font-size: 12px;
}

.ep-table th,
.ep-table td {
  padding: 5px 8px;
  border-bottom: 1px solid var(--bui-border);
  text-align: left;
  white-space: nowrap;
}

.ep-table th {
  position: sticky;
  top: 0;
  background: var(--bui-bg-header);
  color: var(--bui-text-muted);
  font-weight: 600;
  font-size: 11px;
  text-transform: uppercase;
  letter-spacing: 0.03em;
  z-index: 1;
}

.ep-table tr {
  cursor: pointer;
}

.ep-table tbody tr:hover {
  background: var(--bui-bg-hover);
}

.ep-table tbody tr.selected {
  background: var(--bui-bg-selected);
}

.ep-num {
  text-align: right;
  font-family: var(--bui-font-mono);
}

.ep-pred-cell {
  max-width: 360px;
  overflow: hidden;
  text-overflow: ellipsis;
  font-family: var(--bui-font-mono);
  font-size: 11px;
  color: var(--bui-text-muted);
}

/* Raw Plan View */
.ep-raw-wrap {
  padding: 10px;
  height: 100%;
  overflow: auto;
  background: var(--bui-bg);
}

.ep-raw-pre {
  margin: 0;
  font-family: var(--bui-font-mono);
  font-size: 12px;
  line-height: 1.45;
  white-space: pre;
}

/* Operator Properties Inspector */
.ep-inspector {
  width: 310px;
  flex-shrink: 0;
  border-left: 1px solid var(--bui-border);
  background: var(--bui-bg);
  display: flex;
  flex-direction: column;
  min-height: 0;
}

.ep-insp-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 6px 10px;
  background: var(--bui-bg-header);
  border-bottom: 1px solid var(--bui-border);
  font-weight: 600;
  font-size: 12px;
}

.ep-insp-body {
  padding: 8px 10px;
  overflow: auto;
  display: flex;
  flex-direction: column;
  gap: 8px;
  font-size: 11.5px;
}

.ep-insp-sec-title {
  font-size: 10.5px;
  font-weight: 700;
  text-transform: uppercase;
  letter-spacing: 0.04em;
  color: var(--bui-text-muted);
  margin-bottom: 3px;
}

.ep-kv-grid {
  display: grid;
  grid-template-columns: auto 1fr;
  gap: 3px 8px;
}

.ep-kv-k {
  color: var(--bui-text-muted);
}

.ep-kv-v {
  font-family: var(--bui-font-mono);
  word-break: break-word;
}

.ep-pred-box {
  font-family: var(--bui-font-mono);
  font-size: 11px;
  background: var(--bui-bg-subtle);
  border: 1px solid var(--bui-border);
  border-radius: var(--bui-radius);
  padding: 5px 7px;
  white-space: pre-wrap;
  word-break: break-word;
}

.ep-notes-bar {
  padding: 4px 10px;
  border-top: 1px solid var(--bui-border);
  background: var(--bui-bg-header);
  font-size: 11px;
  color: var(--bui-text-muted);
  flex-shrink: 0;
}
`;

const CARD_W = 214;
const CARD_H = 82;
const COL_GAP = 48;
const ROW_GAP = 16;
const PAD_X = 20;
const PAD_Y = 18;

const CAT_ICON = {
  scan: '⛁',
  index: '⚲',
  join: '⋈',
  sort: '⇅',
  agg: 'Σ',
  root: '▶',
  op: '◈',
};

function fmtNum(v) {
  if (v === null || v === undefined || !Number.isFinite(v)) return '—';
  if (Number.isInteger(v)) return v.toLocaleString();
  if (Math.abs(v) >= 100) return v.toFixed(1);
  if (Math.abs(v) >= 1) return v.toFixed(2);
  return v.toFixed(4);
}

function computeTreeLayout(roots) {
  const positions = new Map();
  let leafRow = 0;
  let maxDepth = 0;

  function place(node, depth) {
    maxDepth = Math.max(maxDepth, depth);
    const x = PAD_X + depth * (CARD_W + COL_GAP);
    const entry = { x, y: 0, node };
    positions.set(node.uid, entry);
    if (!node.children || node.children.length === 0) {
      entry.y = PAD_Y + leafRow * (CARD_H + ROW_GAP);
      leafRow += 1;
      return entry.y;
    }
    const childYs = node.children.map((ch) => place(ch, depth + 1));
    entry.y = (childYs[0] + childYs[childYs.length - 1]) / 2;
    return entry.y;
  }

  for (const r of roots) place(r, 0);

  const width = Math.max(360, PAD_X * 2 + (maxDepth + 1) * CARD_W + maxDepth * COL_GAP);
  const height = Math.max(180, PAD_Y * 2 + Math.max(1, leafRow) * (CARD_H + ROW_GAP) - ROW_GAP);
  return { positions, width, height };
}

function strokeWidthForRows(rows, maxRows) {
  if (rows === null || rows === undefined || maxRows <= 0) return 1.8;
  const ratio = Math.log10(Math.max(1, rows) + 1) / Math.log10(Math.max(10, maxRows) + 1);
  return Number((1.5 + ratio * 5.0).toFixed(2));
}

/**
 * <execution-plan> — Visualizes SQL Server Showplan XML, PostgreSQL JSON/text EXPLAIN,
 * and Oracle DBMS_XPLAN plans with an interactive operator graph, cost breakdown table,
 * missing index hints, raw plan viewer, and operator property inspector.
 */
export class ExecutionPlanElement extends HTMLElement {
  static get observedAttributes() {
    return ['view', 'placeholder'];
  }

  constructor() {
    super();
    this._payload = null;
    this._parsed = { dialect: 'text', format: 'text', statements: [], parseError: '' };
    this._view = 'diagram';
    this._stmtIndex = 0;
    this._selectedUid = '';
    this._zoom = 1;
    this._inspectorOpen = true;

    const shadow = createShadow(this, PLAN_CSS, `
      <div class="ep-toolbar">
        <span class="ep-badge" id="badge-fmt">PLAN</span>
        <select class="ep-stmt-sel" id="sel-stmt" aria-label="Statement"></select>
        <div class="ep-stats" id="ep-stats"></div>
        <span class="ep-warn-pill" id="warn-pill"></span>
        <div class="ep-spacer"></div>
        <div class="ep-group" id="zoom-group">
          <button class="ep-btn" id="btn-zoom-out" type="button" title="Zoom out">−</button>
          <span class="ep-zoom-lbl" id="zoom-lbl">100%</span>
          <button class="ep-btn" id="btn-zoom-in" type="button" title="Zoom in">+</button>
          <button class="ep-btn" id="btn-zoom-reset" type="button" title="Reset zoom">1:1</button>
        </div>
        <div class="ep-group" role="tablist">
          <button class="ep-btn active" data-view="diagram" type="button">Diagram</button>
          <button class="ep-btn" data-view="table" type="button">Table</button>
          <button class="ep-btn" data-view="raw" type="button">Raw</button>
        </div>
        <button class="ep-btn" id="btn-copy-raw" type="button" title="Copy raw execution plan">Copy</button>
      </div>
      <div class="ep-missing-banner hidden" id="missing-banner"></div>
      <div class="ep-body">
        <div class="ep-main" id="ep-main"></div>
        <aside class="ep-inspector hidden" id="ep-inspector">
          <div class="ep-insp-head">
            <span id="insp-title">Operator Properties</span>
            <button class="ep-btn" id="btn-close-insp" type="button" title="Close properties">×</button>
          </div>
          <div class="ep-insp-body" id="insp-body"></div>
        </aside>
      </div>
      <div class="ep-notes-bar hidden" id="notes-bar"></div>
    `);

    this._el = {
      badge: shadow.getElementById('badge-fmt'),
      selStmt: shadow.getElementById('sel-stmt'),
      stats: shadow.getElementById('ep-stats'),
      warnPill: shadow.getElementById('warn-pill'),
      zoomGroup: shadow.getElementById('zoom-group'),
      zoomLbl: shadow.getElementById('zoom-lbl'),
      btnZoomOut: shadow.getElementById('btn-zoom-out'),
      btnZoomIn: shadow.getElementById('btn-zoom-in'),
      btnZoomReset: shadow.getElementById('btn-zoom-reset'),
      viewBtns: Array.from(shadow.querySelectorAll('[data-view]')),
      btnCopyRaw: shadow.getElementById('btn-copy-raw'),
      missingBanner: shadow.getElementById('missing-banner'),
      main: shadow.getElementById('ep-main'),
      inspector: shadow.getElementById('ep-inspector'),
      inspTitle: shadow.getElementById('insp-title'),
      inspBody: shadow.getElementById('insp-body'),
      btnCloseInsp: shadow.getElementById('btn-close-insp'),
      notesBar: shadow.getElementById('notes-bar'),
    };

    this._el.viewBtns.forEach((btn) => {
      btn.addEventListener('click', () => this.setView(btn.dataset.view));
    });
    this._el.selStmt.addEventListener('change', () => {
      this._stmtIndex = Number(this._el.selStmt.value) || 0;
      const st = this._currentStmt();
      this._selectedUid = this._pickInitialNode(st);
      this._render();
    });
    this._el.btnZoomOut.addEventListener('click', () => this._setZoom(this._zoom - 0.15));
    this._el.btnZoomIn.addEventListener('click', () => this._setZoom(this._zoom + 0.15));
    this._el.btnZoomReset.addEventListener('click', () => this._setZoom(1));
    this._el.btnCloseInsp.addEventListener('click', () => {
      this._inspectorOpen = false;
      this._renderInspector();
    });
    this._el.btnCopyRaw.addEventListener('click', () => {
      const text = this._formattedRawText();
      if (text && navigator.clipboard) navigator.clipboard.writeText(text).catch(() => {});
    });

    this._render();
  }

  attributeChangedCallback(name, _oldVal, newVal) {
    if (name === 'view' && ['diagram', 'table', 'raw'].includes(newVal)) {
      this._view = newVal;
    }
    this._render();
  }

  get plan() {
    return this._payload;
  }

  set plan(val) {
    this.setPlan(val);
  }

  setView(view) {
    if (!['diagram', 'table', 'raw'].includes(view)) return;
    this._view = view;
    this._render();
  }

  clear() {
    this._payload = null;
    this._parsed = { dialect: 'text', format: 'text', statements: [], parseError: '' };
    this._stmtIndex = 0;
    this._selectedUid = '';
    this._render();
  }

  setPlan(payload) {
    if (!payload) {
      this.clear();
      return;
    }
    this._payload = payload;
    this._stmtIndex = 0;
    this._zoom = 1;
    this._inspectorOpen = true;

    if (payload.ok === false) {
      this._parsed = { dialect: payload.dialect || 'text', format: payload.format || 'text', statements: [], parseError: '' };
      this._selectedUid = '';
      this._render();
      return;
    }

    this._parsed = parseExecutionPlan(payload.plan || '', payload.format || 'auto');
    if (this._parsed.statements.length > 0) {
      if (this._view === 'raw' && !this.hasAttribute('view')) this._view = 'diagram';
      this._selectedUid = this._pickInitialNode(this._currentStmt());
    } else if ((payload.plan || '').trim()) {
      this._view = 'raw';
      this._selectedUid = '';
    }
    this._render();
  }

  getSummary() {
    const st = this._currentStmt();
    return {
      dialect: this._parsed.dialect,
      format: this._parsed.format,
      statementCount: this._parsed.statements.length,
      operatorCount: st ? st.flat.length : 0,
      totalCost: st ? st.totalCost : null,
      planningMs: st ? st.planningMs : null,
      executionMs: st ? st.executionMs : null,
      missingIndexCount: st ? st.missingIndexes.length : 0,
    };
  }

  _currentStmt() {
    return this._parsed.statements[this._stmtIndex] || null;
  }

  _pickInitialNode(st) {
    if (!st || st.flat.length === 0) return '';
    // Pre-select the costliest operator (excluding root statement node if children exist)
    let best = st.flat[0];
    for (const n of st.flat) {
      if (st.flat.length > 1 && n.depth === 0 && n.category === 'root') continue;
      if ((n.costPct ?? -1) > (best.costPct ?? -1)) best = n;
    }
    return best.uid;
  }

  _setZoom(z) {
    this._zoom = Math.min(2.0, Math.max(0.4, Number(z.toFixed(2))));
    this._el.zoomLbl.textContent = `${Math.round(this._zoom * 100)}%`;
    const wrap = this._el.main.querySelector('.ep-canvas-wrap');
    if (wrap) wrap.style.transform = `scale(${this._zoom})`;
  }

  _formattedRawText() {
    if (!this._payload) return '';
    if (this._payload.ok === false) {
      return (this._payload.messages || []).map((m) => m.text).join('\n') || 'Explain failed.';
    }
    const raw = this._payload.plan || '';
    if (this._parsed.format === 'json' || this._payload.format === 'json') {
      try {
        return JSON.stringify(JSON.parse(raw), null, 2);
      } catch {
        return raw;
      }
    }
    return raw;
  }

  _selectNode(node) {
    this._selectedUid = node.uid;
    this._inspectorOpen = true;
    this._renderBodySelection();
    this._renderInspector();
    this.dispatchEvent(new CustomEvent('node-select', {
      detail: { node },
      bubbles: true,
      composed: true,
    }));
  }

  _renderBodySelection() {
    for (const card of this._el.main.querySelectorAll('.ep-card')) {
      card.classList.toggle('selected', card.dataset.uid === this._selectedUid);
    }
    for (const row of this._el.main.querySelectorAll('tbody tr')) {
      row.classList.toggle('selected', row.dataset.uid === this._selectedUid);
    }
  }

  _render() {
    const st = this._currentStmt();
    const fmtLabel = this._parsed.dialect === 'sqlserver'
      ? 'SQL SERVER XML'
      : this._parsed.dialect === 'postgres'
        ? (this._parsed.format === 'json' ? 'POSTGRESQL JSON' : 'POSTGRESQL TEXT')
        : this._parsed.dialect === 'oracle'
          ? 'ORACLE XPLAN'
          : (this._payload?.format || 'PLAN').toUpperCase();
    this._el.badge.textContent = fmtLabel;

    // Statement picker
    this._el.selStmt.innerHTML = '';
    if (this._parsed.statements.length > 1) {
      this._el.selStmt.hidden = false;
      this._parsed.statements.forEach((s, idx) => {
        const opt = document.createElement('option');
        opt.value = String(idx);
        opt.textContent = `#${idx + 1}: ${s.title} (${s.flat.length} ops)`;
        if (idx === this._stmtIndex) opt.selected = true;
        this._el.selStmt.appendChild(opt);
      });
    } else {
      this._el.selStmt.hidden = true;
    }

    // Toolbar stats
    this._el.stats.innerHTML = '';
    if (st) {
      const items = [
        ['Operators', String(st.flat.length)],
        st.totalCost !== null ? ['Cost', fmtNum(st.totalCost)] : null,
        st.estRows !== null ? ['Est. Rows', fmtNum(st.estRows)] : null,
        st.planningMs !== null ? ['Plan', `${st.planningMs} ms`] : null,
        st.executionMs !== null ? ['Exec', `${st.executionMs} ms`] : null,
        this._payload?.elapsedMs ? ['Total', `${this._payload.elapsedMs} ms`] : null,
      ].filter(Boolean);
      for (const [k, v] of items) {
        const sp = document.createElement('span');
        sp.className = 'ep-stat';
        const strong = document.createElement('strong');
        strong.textContent = v;
        sp.textContent = `${k}: `;
        sp.appendChild(strong);
        this._el.stats.appendChild(sp);
      }
    }

    // Warnings / Missing Indexes badge
    const totalWarnings = st
      ? st.flat.reduce((acc, n) => acc + (n.warnings?.length || 0), 0)
      : 0;
    const missingCount = st ? st.missingIndexes.length : 0;
    if (totalWarnings > 0 || missingCount > 0) {
      const parts = [];
      if (missingCount > 0) parts.push(`${missingCount} Missing Index`);
      if (totalWarnings > 0) parts.push(`${totalWarnings} Warning${totalWarnings > 1 ? 's' : ''}`);
      this._el.warnPill.textContent = parts.join(' · ');
      this._el.warnPill.hidden = false;
    } else {
      this._el.warnPill.hidden = true;
    }

    this._el.viewBtns.forEach((b) => {
      b.classList.toggle('active', b.dataset.view === this._view);
      b.disabled = !this._payload || (this._view !== 'raw' && !st && b.dataset.view !== 'raw');
    });
    this._el.zoomGroup.hidden = this._view !== 'diagram' || !st;
    this._el.zoomLbl.textContent = `${Math.round(this._zoom * 100)}%`;
    this._el.btnCopyRaw.disabled = !this._payload;

    // Missing Index recommendation banner
    this._el.missingBanner.innerHTML = '';
    if (st && st.missingIndexes.length > 0) {
      this._el.missingBanner.classList.remove('hidden');
      for (const mi of st.missingIndexes) {
        const row = document.createElement('div');
        row.className = 'ep-missing-item';
        const title = document.createElement('span');
        title.className = 'ep-missing-title';
        title.textContent = mi.impact !== null ? `Missing Index (Impact ${mi.impact.toFixed(1)}%):` : 'Missing Index:';
        const ddl = document.createElement('code');
        ddl.className = 'ep-missing-ddl';
        ddl.textContent = mi.ddl;
        row.append(title, ddl);
        this._el.missingBanner.appendChild(row);
      }
    } else {
      this._el.missingBanner.classList.add('hidden');
    }

    // Notes bar
    if (st && st.notes.length > 0) {
      this._el.notesBar.classList.remove('hidden');
      this._el.notesBar.textContent = st.notes.join(' · ');
    } else {
      this._el.notesBar.classList.add('hidden');
      this._el.notesBar.textContent = '';
    }

    this._renderMain();
    this._renderInspector();
  }

  _renderMain() {
    this._el.main.innerHTML = '';
    if (!this._payload) {
      const empty = document.createElement('div');
      empty.className = 'ep-empty';
      empty.textContent = this.getAttribute('placeholder') || 'Run Est. Plan or Act. Plan to inspect the execution plan.';
      this._el.main.appendChild(empty);
      return;
    }

    if (this._payload.ok === false) {
      const err = document.createElement('div');
      err.className = 'ep-error';
      err.textContent = (this._payload.messages || []).map((m) => m.text).join('\n') || 'Explain failed.';
      this._el.main.appendChild(err);
      return;
    }

    const st = this._currentStmt();
    if (this._view === 'raw' || !st) {
      const wrap = document.createElement('div');
      wrap.className = 'ep-raw-wrap';
      if (this._parsed.parseError && this._view !== 'raw') {
        const note = document.createElement('div');
        note.className = 'ep-empty';
        note.textContent = this._parsed.parseError;
        wrap.appendChild(note);
      }
      const pre = document.createElement('pre');
      pre.className = 'ep-raw-pre';
      pre.textContent = this._formattedRawText();
      wrap.appendChild(pre);
      this._el.main.appendChild(wrap);
      return;
    }

    if (this._view === 'table') {
      this._renderTable(st);
      return;
    }

    this._renderDiagram(st);
  }

  _renderDiagram(st) {
    const { positions, width, height } = computeTreeLayout(st.roots);
    const wrap = document.createElement('div');
    wrap.className = 'ep-canvas-wrap';
    wrap.style.width = `${width}px`;
    wrap.style.height = `${height}px`;
    wrap.style.transform = `scale(${this._zoom})`;

    const ns = 'http://www.w3.org/2000/svg';
    const svg = document.createElementNS(ns, 'svg');
    svg.setAttribute('class', 'ep-edges');
    svg.setAttribute('width', String(width));
    svg.setAttribute('height', String(height));

    const defs = document.createElementNS(ns, 'defs');
    const marker = document.createElementNS(ns, 'marker');
    marker.setAttribute('id', 'ep-arrow');
    marker.setAttribute('viewBox', '0 0 10 10');
    marker.setAttribute('refX', '8');
    marker.setAttribute('refY', '5');
    marker.setAttribute('markerWidth', '5');
    marker.setAttribute('markerHeight', '5');
    marker.setAttribute('orient', 'auto-start-reverse');
    const arrowPath = document.createElementNS(ns, 'path');
    arrowPath.setAttribute('d', 'M 0 1.5 L 8 5 L 0 8.5 z');
    arrowPath.setAttribute('fill', 'currentColor');
    marker.appendChild(arrowPath);
    defs.appendChild(marker);
    svg.appendChild(defs);

    // Draw parent <- child arrows (data flows from right child into left parent)
    for (const node of st.flat) {
      if (!node.parentUid) continue;
      const pPos = positions.get(node.parentUid);
      const cPos = positions.get(node.uid);
      if (!pPos || !cPos) continue;

      const x1 = cPos.x;
      const y1 = cPos.y + CARD_H / 2;
      const x2 = pPos.x + CARD_W + 2;
      const y2 = pPos.y + CARD_H / 2;
      const dx = Math.max(20, (x1 - x2) * 0.5);

      const path = document.createElementNS(ns, 'path');
      const rowCount = node.actualRows ?? node.estRows;
      const sw = strokeWidthForRows(rowCount, st.maxRows);
      const isHot = (node.costPct ?? 0) >= 35;
      path.setAttribute('class', `ep-edge${isHot ? ' hot' : ''}`);
      path.setAttribute('d', `M ${x1} ${y1} C ${x1 - dx} ${y1}, ${x2 + dx} ${y2}, ${x2} ${y2}`);
      path.setAttribute('stroke-width', String(sw));
      path.setAttribute('marker-end', 'url(#ep-arrow)');
      svg.appendChild(path);

      if (rowCount !== null) {
        const lbl = document.createElementNS(ns, 'text');
        lbl.setAttribute('class', 'ep-edge-lbl');
        lbl.setAttribute('x', String((x1 + x2) / 2));
        lbl.setAttribute('y', String((y1 + y2) / 2 - 4));
        lbl.setAttribute('text-anchor', 'middle');
        lbl.textContent = `${fmtNum(rowCount)} r`;
        svg.appendChild(lbl);
      }
    }
    wrap.appendChild(svg);

    for (const { x, y, node } of positions.values()) {
      const card = document.createElement('div');
      card.className = `ep-card cat-${node.category}${node.uid === this._selectedUid ? ' selected' : ''}`;
      card.dataset.uid = node.uid;
      card.style.left = `${x}px`;
      card.style.top = `${y}px`;
      card.tabIndex = 0;

      const top = document.createElement('div');
      top.className = 'ep-card-top';
      const icon = document.createElement('span');
      icon.className = 'ep-op-icon';
      icon.textContent = CAT_ICON[node.category] || '◈';
      const nameEl = document.createElement('span');
      nameEl.className = 'ep-op-name';
      nameEl.textContent = node.name;
      nameEl.title = node.name;
      top.append(icon, nameEl);

      if (node.costPct !== null) {
        const pill = document.createElement('span');
        const sev = node.costPct >= 50 ? ' pct-high' : node.costPct >= 18 ? ' pct-med' : '';
        pill.className = `ep-cost-pill${sev}`;
        pill.textContent = `${Math.round(node.costPct)}%`;
        top.appendChild(pill);
      }

      const sub = document.createElement('div');
      sub.className = 'ep-card-sub';
      sub.textContent = node.objectName || node.subtitle || (node.predicates[0] || '');
      sub.title = sub.textContent;

      const foot = document.createElement('div');
      foot.className = 'ep-card-foot';
      const metrics = document.createElement('div');
      metrics.className = 'ep-metrics';
      const leftM = document.createElement('span');
      if (node.actualRows !== null) {
        leftM.textContent = `Act: ${fmtNum(node.actualRows)} (Est: ${fmtNum(node.estRows)})`;
      } else {
        leftM.textContent = `Est: ${fmtNum(node.estRows)} rows`;
      }
      const rightM = document.createElement('span');
      if (node.warnings?.length > 0) {
        rightM.className = 'ep-warn-tag';
        rightM.textContent = `⚠ ${node.warnings.length}`;
      } else if (node.actualTimeMs !== null) {
        rightM.textContent = `${fmtNum(node.actualTimeMs)} ms`;
      } else if (node.parallel) {
        rightM.textContent = '||';
      }
      metrics.append(leftM, rightM);

      const barTrack = document.createElement('div');
      barTrack.className = 'ep-bar-track';
      const barFill = document.createElement('div');
      const pct = node.costPct ?? 0;
      const sev = pct >= 50 ? ' pct-high' : pct >= 18 ? ' pct-med' : '';
      barFill.className = `ep-bar-fill${sev}`;
      barFill.style.width = `${Math.max(2, Math.min(100, pct))}%`;
      barTrack.appendChild(barFill);

      foot.append(metrics, barTrack);
      card.append(top, sub, foot);
      card.addEventListener('click', () => this._selectNode(node));
      card.addEventListener('keydown', (e) => {
        if (e.key === 'Enter' || e.key === ' ') {
          e.preventDefault();
          this._selectNode(node);
        }
      });
      wrap.appendChild(card);
    }

    this._el.main.appendChild(wrap);
  }

  _renderTable(st) {
    const wrap = document.createElement('div');
    wrap.className = 'ep-table-wrap';
    const table = document.createElement('table');
    table.className = 'ep-table';

    const thead = document.createElement('thead');
    const htr = document.createElement('tr');
    for (const h of ['Id', 'Operator', 'Object', 'Cost %', 'Self Cost', 'Subtree Cost', 'Est. Rows', 'Act. Rows', 'Time (ms)', 'Predicates / Notes']) {
      const th = document.createElement('th');
      th.textContent = h;
      htr.appendChild(th);
    }
    thead.appendChild(htr);

    const tbody = document.createElement('tbody');
    for (const n of st.flat) {
      const tr = document.createElement('tr');
      tr.dataset.uid = n.uid;
      if (n.uid === this._selectedUid) tr.classList.add('selected');

      const indent = '  '.repeat(n.depth);
      const cells = [
        [n.id !== null ? String(n.id) : '—', 'ep-num'],
        [`${indent}${n.name}`, ''],
        [n.objectName || n.subtitle || '', ''],
        [n.costPct !== null ? `${n.costPct.toFixed(1)}%` : '—', 'ep-num'],
        [fmtNum(n.selfCost), 'ep-num'],
        [fmtNum(n.totalCost), 'ep-num'],
        [fmtNum(n.estRows), 'ep-num'],
        [fmtNum(n.actualRows), 'ep-num'],
        [fmtNum(n.actualTimeMs), 'ep-num'],
        [[...n.warnings, ...n.predicates].join(' ; '), 'ep-pred-cell'],
      ];
      for (const [val, cls] of cells) {
        const td = document.createElement('td');
        if (cls) td.className = cls;
        td.textContent = val;
        if (cls === 'ep-pred-cell') td.title = val;
        tr.appendChild(td);
      }
      tr.addEventListener('click', () => this._selectNode(n));
      tbody.appendChild(tr);
    }

    table.append(thead, tbody);
    wrap.appendChild(table);
    this._el.main.appendChild(wrap);
  }

  _renderInspector() {
    const st = this._currentStmt();
    const node = st ? st.flat.find((n) => n.uid === this._selectedUid) : null;
    if (!st || !node || !this._inspectorOpen || this._view === 'raw') {
      this._el.inspector.classList.add('hidden');
      return;
    }
    this._el.inspector.classList.remove('hidden');
    this._el.inspTitle.textContent = node.name;
    this._el.inspBody.innerHTML = '';

    const summaryPairs = [
      ['Node ID', node.id !== null ? String(node.id) : '—'],
      ['Cost %', node.costPct !== null ? `${node.costPct.toFixed(1)}%` : '—'],
      ['Operator Cost', fmtNum(node.selfCost)],
      ['Subtree Cost', fmtNum(node.totalCost)],
      ['Estimated Rows', fmtNum(node.estRows)],
      node.actualRows !== null ? ['Actual Rows', fmtNum(node.actualRows)] : null,
      node.actualTimeMs !== null ? ['Actual Time', `${fmtNum(node.actualTimeMs)} ms`] : null,
      ...node.props,
    ].filter(Boolean);

    const grid = document.createElement('div');
    grid.className = 'ep-kv-grid';
    for (const [k, v] of summaryPairs) {
      const kEl = document.createElement('div');
      kEl.className = 'ep-kv-k';
      kEl.textContent = k;
      const vEl = document.createElement('div');
      vEl.className = 'ep-kv-v';
      vEl.textContent = String(v);
      grid.append(kEl, vEl);
    }
    this._el.inspBody.appendChild(grid);

    if (node.warnings.length > 0) {
      const t = document.createElement('div');
      t.className = 'ep-insp-sec-title';
      t.textContent = 'Warnings';
      const box = document.createElement('div');
      box.className = 'ep-pred-box';
      box.textContent = node.warnings.join('\n');
      this._el.inspBody.append(t, box);
    }

    if (node.predicates.length > 0) {
      const t = document.createElement('div');
      t.className = 'ep-insp-sec-title';
      t.textContent = 'Predicates & Keys';
      const box = document.createElement('div');
      box.className = 'ep-pred-box';
      box.textContent = node.predicates.join('\n');
      this._el.inspBody.append(t, box);
    }
  }
}

export function registerExecutionPlan() {
  if (typeof customElements !== 'undefined' && !customElements.get('execution-plan')) {
    customElements.define('execution-plan', ExecutionPlanElement);
  }
}
