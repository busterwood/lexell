import {
  formatCellValue,
  compareCellValues,
  parseDecimal,
  parseBusinessDate,
  escapeDelimited,
} from '../core/format.js';
import { computeDirtyFields, valuesEqual } from '../core/row-data.js';
import { SHARED_VARS_CSS, createShadow } from '../styles.js';

const ROW_HEIGHT = 24;
const OVERSCAN = 6;

const GRID_CSS = `
${SHARED_VARS_CSS}

:host {
  display: flex;
  flex-direction: column;
  border: 1px solid var(--bui-border);
  border-radius: var(--bui-radius);
  background: var(--bui-bg);
  min-height: 120px;
  overflow: hidden;
}

.toolbar {
  display: none;
  align-items: center;
  gap: 8px;
  padding: 4px 6px;
  background: var(--bui-bg-subtle);
  border-bottom: 1px solid var(--bui-border);
}

:host([filterable]) .toolbar {
  display: flex;
}

.filter-input {
  flex: 1 1 200px;
  max-width: 320px;
  height: 22px;
  padding: 2px 6px;
  border: 1px solid var(--bui-border);
  border-radius: var(--bui-radius);
  background: var(--bui-bg);
  color: var(--bui-text);
  font-family: inherit;
  font-size: var(--bui-font-size-sm);
}

.filter-input:focus {
  outline: none;
  border-color: var(--bui-accent);
  box-shadow: var(--bui-focus-ring);
}

.viewport {
  position: relative;
  flex: 1 1 auto;
  overflow: auto;
  outline: none;
}

.viewport:focus-visible {
  box-shadow: inset 0 0 0 1px var(--bui-accent);
}

.table-canvas {
  position: relative;
  min-width: 100%;
}

.header-row {
  position: sticky;
  top: 0;
  z-index: 4;
  display: flex;
  background: var(--bui-bg-header);
  border-bottom: 1px solid var(--bui-border-strong);
  height: 26px;
  user-select: none;
}

.gutter-hdr,
.gutter-cell {
  position: sticky;
  left: 0;
  z-index: 3;
  flex: 0 0 42px;
  width: 42px;
  padding: 0 6px;
  border-right: 1px solid var(--bui-border);
  background: var(--bui-bg-subtle);
  color: var(--bui-text-muted);
  font-family: var(--bui-font-mono);
  font-size: var(--bui-font-size-sm);
  display: flex;
  align-items: center;
  justify-content: flex-end;
  user-select: none;
}

.gutter-hdr {
  z-index: 5;
  background: var(--bui-bg-header);
  justify-content: center;
}

.col-hdr {
  position: relative;
  flex: 0 0 auto;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 4px;
  padding: 0 8px;
  border-right: 1px solid var(--bui-border);
  font-weight: 600;
  font-size: var(--bui-font-size-sm);
  color: var(--bui-text);
  overflow: hidden;
  white-space: nowrap;
  cursor: default;
}

.col-hdr.sortable {
  cursor: pointer;
}

.col-hdr.sortable:hover {
  background: var(--bui-bg-hover);
}

.col-hdr-label {
  overflow: hidden;
  text-overflow: ellipsis;
}

.sort-ind {
  font-size: 10px;
  color: var(--bui-accent);
  flex-shrink: 0;
}

.resize-handle {
  position: absolute;
  top: 0;
  right: 0;
  bottom: 0;
  width: 5px;
  cursor: col-resize;
}

.resize-handle:hover {
  background: var(--bui-accent);
  opacity: 0.45;
}

.rows-spacer {
  position: relative;
  width: 100%;
}

.row {
  position: absolute;
  left: 0;
  right: 0;
  height: ${ROW_HEIGHT}px;
  display: flex;
  border-bottom: 1px solid #eceff4;
  background: var(--bui-bg);
}

.row.alt {
  background: #fafbfc;
}

.row:hover {
  background: var(--bui-bg-hover);
}

.row.selected {
  background: var(--bui-bg-selected);
}

.row.row-dirty .gutter-cell {
  border-left: 3px solid var(--bui-dirty);
  color: var(--bui-dirty);
  font-weight: 700;
}

.cell {
  flex: 0 0 auto;
  display: flex;
  align-items: center;
  padding: 0 8px;
  border-right: 1px solid #eef1f5;
  overflow: hidden;
  white-space: nowrap;
  text-overflow: ellipsis;
  font-variant-numeric: tabular-nums;
  cursor: default;
}

.cell.align-right {
  justify-content: flex-end;
  font-family: var(--bui-font-mono);
}

.cell.align-center {
  justify-content: center;
}

.cell.active-cell {
  box-shadow: inset 0 0 0 1.5px var(--bui-accent);
}

.cell.cell-dirty {
  background: var(--bui-bg-dirty);
}

.cell.cell-error {
  background: var(--bui-danger-bg);
  box-shadow: inset 0 0 0 1.5px var(--bui-danger);
}

.cell-text {
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.null-pill {
  font-style: italic;
  font-size: var(--bui-font-size-sm);
  color: var(--bui-text-null);
  background: var(--bui-bg-null);
  padding: 0 4px;
  border-radius: 2px;
}

.cell-editor {
  width: 100%;
  height: 20px;
  padding: 0 4px;
  border: 1px solid var(--bui-accent);
  border-radius: 1px;
  outline: none;
  background: var(--bui-bg);
  color: var(--bui-text);
  font-family: inherit;
  font-size: var(--bui-font-size);
}

.empty-state {
  padding: 18px 12px;
  color: var(--bui-text-muted);
  font-style: italic;
}

.footer {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 3px 8px;
  background: var(--bui-bg-subtle);
  border-top: 1px solid var(--bui-border);
  font-size: var(--bui-font-size-sm);
  color: var(--bui-text-muted);
  user-select: none;
}

.footer-dirty {
  color: var(--bui-dirty);
  font-weight: 600;
}

.data-slot {
  display: none;
}
`;

/**
 * <data-grid filterable>
 *   <data-column field="account" label="Account"></data-column>
 *   <data-column field="amount" label="Amount" type="money" currency="GBP"></data-column>
 *   <data-row account="Fund A" amount="750000"></data-row>
 * </data-grid>
 */
export class DataGridElement extends HTMLElement {
  static get observedAttributes() {
    return ['filterable', 'row-numbers'];
  }

  constructor() {
    super();
    this._columns = [];
    this._rows = []; // [{ id, baseline, current, rowEl }]
    this._viewIndices = [];
    this._sort = { field: null, dir: 0 };
    this._filterText = '';
    this._selectedRows = new Set();
    this._activeCell = { viewRow: -1, col: -1 };
    this._editing = null; // { viewRow, col, error }
    this._submitting = false;

    const shadow = createShadow(this, GRID_CSS, `
      <div class="data-slot"><slot></slot></div>
      <div class="toolbar">
        <input class="filter-input" type="search" placeholder="Filter rows..." aria-label="Filter rows" />
      </div>
      <div class="viewport" tabindex="0" role="grid">
        <div class="table-canvas">
          <div class="header-row" role="row"></div>
          <div class="rows-spacer"></div>
        </div>
        <div class="empty-state" style="display:none">No rows</div>
      </div>
      <div class="footer">
        <span class="footer-left">0 rows</span>
        <span class="footer-right"></span>
      </div>
    `);
    this._slot = shadow.querySelector('slot');
    this._filterInput = shadow.querySelector('.filter-input');
    this._viewport = shadow.querySelector('.viewport');
    this._canvas = shadow.querySelector('.table-canvas');
    this._headerRow = shadow.querySelector('.header-row');
    this._spacer = shadow.querySelector('.rows-spacer');
    this._emptyEl = shadow.querySelector('.empty-state');
    this._footerLeft = shadow.querySelector('.footer-left');
    this._footerRight = shadow.querySelector('.footer-right');

    this._slot.addEventListener('slotchange', () => {
      if (!this._imperativeData) {
        this._loadFromChildren();
      }
    });

    this._filterInput.addEventListener('input', () => {
      this._filterText = this._filterInput.value;
      this._recomputeView();
      this._viewport.scrollTop = 0;
      this._renderWindow();
      this._renderFooter();
    });

    this._viewport.addEventListener('scroll', () => {
      this._renderWindow();
    });

    this._viewport.addEventListener('keydown', (e) => this._onKeyDown(e));

    this.addEventListener('column-change', () => {
      if (!this._imperativeData) this._loadFromChildren();
    });

    this.addEventListener('row-change', (e) => {
      if (this._imperativeData || !e.detail?.row) return;
      const targetRow = e.detail.row;
      const rec = this._rows.find((r) => r.rowEl === targetRow);
      if (rec) {
        rec.current = targetRow.toObject();
        this._recomputeView();
        this._renderWindow();
        this._renderFooter();
      }
    });
  }

  connectedCallback() {
    if (!this._imperativeData) {
      this._loadFromChildren();
    }
    if (typeof ResizeObserver === 'function' && !this._ro) {
      this._ro = new ResizeObserver(() => this._renderWindow());
      this._ro.observe(this._viewport);
    }
  }

  disconnectedCallback() {
    if (this._ro) {
      this._ro.disconnect();
      this._ro = null;
    }
  }

  get submitting() {
    return this._submitting;
  }

  get columns() {
    return this._columns.map((c) => ({ ...c }));
  }

  get rows() {
    return this._rows.map((r) => ({ ...r.current }));
  }

  get rowCount() {
    return this._rows.length;
  }

  /**
   * Imperatively supply large/dynamic result sets (columns + row objects).
   */
  setData({ columns = [], rows = [] } = {}) {
    this._imperativeData = true;
    this._columns = columns.map((c, idx) => this._normalizeCol(c, idx));
    this._rows = rows.map((rec, idx) => ({
      id: idx,
      baseline: { ...rec },
      current: { ...rec },
      rowEl: null,
    }));
    this._selectedRows.clear();
    this._activeCell = this._rows.length > 0 && this._columns.length > 0 ? { viewRow: 0, col: 0 } : { viewRow: -1, col: -1 };
    this._editing = null;
    this._recomputeView();
    this._renderHeader();
    this._renderWindow();
    this._renderFooter();
    this._emitGridChange();
  }

  _normalizeCol(c, idx) {
    const field = c.field || c.name || `col_${idx}`;
    const type = (c.type || 'text').toLowerCase();
    const numeric = type === 'int' || type === 'decimal' || type === 'money' || type === 'number';
    return {
      field,
      label: c.label || field,
      type,
      currency: c.currency || '',
      scale: c.scale !== undefined && c.scale !== null ? Number(c.scale) : (type === 'money' ? 2 : null),
      width: Number.isFinite(c.width) ? c.width : this._defaultWidth(c.label || field, type),
      align: c.align || (numeric ? 'right' : type === 'bool' ? 'center' : 'left'),
      sortable: c.sortable !== false,
      editable: Boolean(c.editable),
      nullable: c.nullable !== false,
    };
  }

  _defaultWidth(label, type) {
    if (type === 'bool') return 72;
    if (type === 'date') return 110;
    if (type === 'datetime') return 165;
    if (type === 'int') return 96;
    if (type === 'money' || type === 'decimal') return 130;
    return Math.max(110, Math.min(240, label.length * 9 + 36));
  }

  _loadFromChildren() {
    const cols = [];
    const rows = [];
    let inferredKeys = null;

    for (const child of Array.from(this.children)) {
      const tag = child.tagName.toLowerCase();
      if (tag === 'data-column') {
        const spec = typeof child.toColumnSpec === 'function'
          ? child.toColumnSpec()
          : { field: child.getAttribute('field') || '', label: child.getAttribute('label') || '' };
        cols.push(this._normalizeCol(spec, cols.length));
      } else if (tag === 'data-row') {
        const rec = typeof child.toObject === 'function' ? child.toObject() : {};
        rows.push({
          id: rows.length,
          baseline: { ...rec },
          current: { ...rec },
          rowEl: child,
        });
        if (!inferredKeys) inferredKeys = Object.keys(rec);
      }
    }

    if (cols.length === 0 && inferredKeys) {
      for (const k of inferredKeys) {
        cols.push(this._normalizeCol({ field: k, label: k }, cols.length));
      }
    }

    this._columns = cols;
    this._rows = rows;
    if (this._activeCell.viewRow >= rows.length) {
      this._activeCell = rows.length > 0 && cols.length > 0 ? { viewRow: 0, col: 0 } : { viewRow: -1, col: -1 };
    }
    this._recomputeView();
    this._renderHeader();
    this._renderWindow();
    this._renderFooter();
  }

  _recomputeView() {
    const q = this._filterText.trim().toLowerCase();
    const indices = [];
    for (let i = 0; i < this._rows.length; i += 1) {
      if (!q) {
        indices.push(i);
        continue;
      }
      const row = this._rows[i].current;
      let match = false;
      for (const col of this._columns) {
        const val = row[col.field];
        if (val === null || val === undefined) {
          if ('null'.includes(q)) {
            match = true;
            break;
          }
        } else if (String(val).toLowerCase().includes(q)) {
          match = true;
          break;
        }
      }
      if (match) indices.push(i);
    }

    if (this._sort.field && this._sort.dir !== 0) {
      const col = this._columns.find((c) => c.field === this._sort.field);
      const type = col ? col.type : 'text';
      const dir = this._sort.dir;
      const field = this._sort.field;
      indices.sort((ia, ib) => compareCellValues(this._rows[ia].current[field], this._rows[ib].current[field], type, dir));
    }

    this._viewIndices = indices;
    this._spacer.style.height = `${indices.length * ROW_HEIGHT}px`;
    this._emptyEl.style.display = indices.length === 0 ? 'block' : 'none';
  }

  _totalCanvasWidth() {
    const gutter = this._showRowNumbers() ? 42 : 0;
    return gutter + this._columns.reduce((sum, c) => sum + c.width, 0);
  }

  _showRowNumbers() {
    return this.getAttribute('row-numbers') !== 'false';
  }

  _renderHeader() {
    this._headerRow.innerHTML = '';
    const totalWidth = this._totalCanvasWidth();
    this._canvas.style.width = `${Math.max(totalWidth, 100)}px`;

    if (this._showRowNumbers()) {
      const gh = document.createElement('div');
      gh.className = 'gutter-hdr';
      gh.textContent = '#';
      this._headerRow.appendChild(gh);
    }

    this._columns.forEach((col, colIdx) => {
      const hdr = document.createElement('div');
      hdr.className = 'col-hdr' + (col.sortable ? ' sortable' : '');
      hdr.style.width = `${col.width}px`;
      hdr.title = `${col.label} (${col.type})`;
      hdr.setAttribute('role', 'columnheader');

      const lbl = document.createElement('span');
      lbl.className = 'col-hdr-label';
      lbl.textContent = col.label;
      hdr.appendChild(lbl);

      if (this._sort.field === col.field && this._sort.dir !== 0) {
        const ind = document.createElement('span');
        ind.className = 'sort-ind';
        ind.textContent = this._sort.dir > 0 ? '▲' : '▼';
        hdr.appendChild(ind);
      }

      if (col.sortable) {
        hdr.addEventListener('click', (e) => {
          if (e.target.classList.contains('resize-handle')) return;
          this.sortBy(col.field);
        });
      }

      const handle = document.createElement('div');
      handle.className = 'resize-handle';
      handle.addEventListener('pointerdown', (e) => this._startResize(e, colIdx));
      hdr.appendChild(handle);

      this._headerRow.appendChild(hdr);
    });
  }

  _startResize(e, colIdx) {
    e.stopPropagation();
    e.preventDefault();
    const startX = e.clientX;
    const startW = this._columns[colIdx].width;
    const target = e.currentTarget;
    target.setPointerCapture?.(e.pointerId);

    const onMove = (ev) => {
      const nextW = Math.max(48, startW + (ev.clientX - startX));
      this._columns[colIdx].width = nextW;
      this._renderHeader();
      this._renderWindow();
    };
    const onUp = () => {
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', onUp);
    };
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp);
  }

  sortBy(field, dirOverride = null) {
    if (dirOverride !== null) {
      this._sort = { field, dir: dirOverride };
    } else if (this._sort.field !== field) {
      this._sort = { field, dir: 1 };
    } else if (this._sort.dir === 1) {
      this._sort = { field, dir: -1 };
    } else {
      this._sort = { field: null, dir: 0 };
    }
    this._recomputeView();
    this._renderHeader();
    this._renderWindow();
    this.dispatchEvent(new CustomEvent('sort-change', { bubbles: true, detail: { ...this._sort } }));
  }

  _renderWindow() {
    const total = this._viewIndices.length;
    if (total === 0) {
      this._spacer.innerHTML = '';
      return;
    }

    const scrollTop = this._viewport.scrollTop || 0;
    const clientHeight = this._viewport.clientHeight || 360;
    const start = Math.max(0, Math.floor(scrollTop / ROW_HEIGHT) - OVERSCAN);
    const visibleCount = Math.ceil(clientHeight / ROW_HEIGHT) + OVERSCAN * 2;
    const end = Math.min(total, start + visibleCount);

    const frag = document.createDocumentFragment();
    const showNums = this._showRowNumbers();

    for (let vr = start; vr < end; vr += 1) {
      const dataIdx = this._viewIndices[vr];
      const rec = this._rows[dataIdx];
      const dirtyFields = new Set(computeDirtyFields(rec.baseline, rec.current));

      const rowEl = document.createElement('div');
      rowEl.className = 'row';
      if (vr % 2 === 1) rowEl.classList.add('alt');
      if (this._selectedRows.has(dataIdx)) rowEl.classList.add('selected');
      if (dirtyFields.size > 0) rowEl.classList.add('row-dirty');
      rowEl.style.top = `${vr * ROW_HEIGHT}px`;
      rowEl.dataset.viewRow = String(vr);
      rowEl.setAttribute('role', 'row');

      if (showNums) {
        const g = document.createElement('div');
        g.className = 'gutter-cell';
        g.textContent = String(dataIdx + 1);
        rowEl.appendChild(g);
      }

      this._columns.forEach((col, colIdx) => {
        const cell = document.createElement('div');
        cell.className = `cell align-${col.align}`;
        cell.style.width = `${col.width}px`;
        cell.setAttribute('role', 'gridcell');

        const isActive = this._activeCell.viewRow === vr && this._activeCell.col === colIdx;
        if (isActive) cell.classList.add('active-cell');
        if (dirtyFields.has(col.field)) cell.classList.add('cell-dirty');

        const isEditing = this._editing && this._editing.viewRow === vr && this._editing.col === colIdx;
        if (isEditing) {
          if (this._editing.error) cell.classList.add('cell-error');
          const inp = document.createElement('input');
          inp.className = 'cell-editor';
          const curVal = rec.current[col.field];
          inp.value = curVal === null || curVal === undefined ? '' : String(curVal);
          inp.addEventListener('keydown', (e) => {
            e.stopPropagation();
            if (e.key === 'Enter') {
              e.preventDefault();
              this._commitEdit(inp.value);
            } else if (e.key === 'Escape') {
              e.preventDefault();
              this._cancelEdit();
            } else if (e.key === 'Tab') {
              e.preventDefault();
              if (this._commitEdit(inp.value)) {
                this._moveActive(0, e.shiftKey ? -1 : 1);
              }
            }
          });
          inp.addEventListener('blur', () => {
            if (this._editing && this._editing.viewRow === vr && this._editing.col === colIdx) {
              this._commitEdit(inp.value);
            }
          });
          cell.appendChild(inp);
          queueMicrotask(() => {
            inp.focus();
            inp.select();
          });
        } else {
          const val = rec.current[col.field];
          if (val === null || val === undefined) {
            const pill = document.createElement('span');
            pill.className = 'null-pill';
            pill.textContent = 'NULL';
            cell.appendChild(pill);
          } else {
            const span = document.createElement('span');
            span.className = 'cell-text';
            const display = formatCellValue(val, col);
            span.textContent = display;
            cell.title = display;
            cell.appendChild(span);
          }
        }

        cell.addEventListener('mousedown', (e) => {
          this._selectCell(vr, colIdx, { multi: e.ctrlKey || e.metaKey, range: e.shiftKey });
        });
        cell.addEventListener('dblclick', () => {
          if (col.editable) {
            this._startEdit(vr, colIdx);
          } else {
            this.dispatchEvent(new CustomEvent('row-activate', {
              bubbles: true,
              detail: { index: dataIdx, row: { ...rec.current }, field: col.field, value: rec.current[col.field] },
            }));
          }
        });

        rowEl.appendChild(cell);
      });

      frag.appendChild(rowEl);
    }

    this._spacer.innerHTML = '';
    this._spacer.appendChild(frag);
  }

  _selectCell(viewRow, colIdx, { multi = false, range = false } = {}) {
    const dataIdx = this._viewIndices[viewRow];
    if (dataIdx === undefined) return;
    if (range && this._activeCell.viewRow >= 0) {
      if (!multi) this._selectedRows.clear();
      const lo = Math.min(this._activeCell.viewRow, viewRow);
      const hi = Math.max(this._activeCell.viewRow, viewRow);
      for (let vr = lo; vr <= hi; vr += 1) {
        const idx = this._viewIndices[vr];
        if (idx !== undefined) this._selectedRows.add(idx);
      }
    } else {
      if (!multi) this._selectedRows.clear();
      this._selectedRows.add(dataIdx);
    }
    this._activeCell = { viewRow, col: colIdx };
    this._renderWindow();
    this._renderFooter();
    this.dispatchEvent(new CustomEvent('selection-change', {
      bubbles: true,
      detail: {
        rowIndex: dataIdx,
        colIndex: colIdx,
        row: { ...this._rows[dataIdx].current },
        selectedIndices: Array.from(this._selectedRows),
      },
    }));
  }

  _startEdit(viewRow, colIdx) {
    const col = this._columns[colIdx];
    if (!col || !col.editable) return;
    this._editing = { viewRow, col: colIdx, error: '' };
    this._renderWindow();
  }

  _cancelEdit() {
    this._editing = null;
    this._renderWindow();
    this._viewport.focus();
  }

  _commitEdit(rawValue) {
    if (!this._editing) return true;
    const { viewRow, col: colIdx } = this._editing;
    const dataIdx = this._viewIndices[viewRow];
    const col = this._columns[colIdx];
    const rec = this._rows[dataIdx];
    if (!col || !rec) {
      this._editing = null;
      return true;
    }

    let nextVal;
    const trimmed = String(rawValue).trim();
    if (trimmed === '' && col.nullable) {
      nextVal = null;
    } else if (col.type === 'money' || col.type === 'decimal') {
      const p = parseDecimal(rawValue, { scale: col.scale });
      if (!p.ok) {
        this._editing.error = p.error;
        this._renderWindow();
        this._footerRight.textContent = p.error;
        return false;
      }
      nextVal = p.canonical;
    } else if (col.type === 'int') {
      if (!/^-?\d+$/.test(trimmed)) {
        this._editing.error = 'Enter an integer';
        this._renderWindow();
        this._footerRight.textContent = 'Enter an integer';
        return false;
      }
      nextVal = trimmed;
    } else if (col.type === 'date') {
      const p = parseBusinessDate(rawValue);
      if (!p.ok) {
        this._editing.error = p.error;
        this._renderWindow();
        this._footerRight.textContent = p.error;
        return false;
      }
      nextVal = p.iso;
    } else {
      nextVal = String(rawValue);
    }

    const prev = rec.current[col.field];
    this._editing = null;
    if (!valuesEqual(prev, nextVal)) {
      rec.current[col.field] = nextVal;
      if (rec.rowEl && typeof rec.rowEl.setField === 'function') {
        rec.rowEl.setField(col.field, nextVal);
      }
      this.dispatchEvent(new CustomEvent('cell-edit', {
        bubbles: true,
        detail: { rowIndex: dataIdx, field: col.field, oldValue: prev, value: nextVal, row: { ...rec.current } },
      }));
      this._emitGridChange();
    }
    this._renderWindow();
    this._renderFooter();
    this._viewport.focus();
    return true;
  }

  _onKeyDown(e) {
    if (this._editing || this._viewIndices.length === 0 || this._columns.length === 0) return;

    if (e.key === 'ArrowDown') {
      e.preventDefault();
      this._moveActive(1, 0);
    } else if (e.key === 'ArrowUp') {
      e.preventDefault();
      this._moveActive(-1, 0);
    } else if (e.key === 'ArrowRight') {
      e.preventDefault();
      this._moveActive(0, 1);
    } else if (e.key === 'ArrowLeft') {
      e.preventDefault();
      this._moveActive(0, -1);
    } else if (e.key === 'PageDown') {
      e.preventDefault();
      const page = Math.max(1, Math.floor((this._viewport.clientHeight || 300) / ROW_HEIGHT) - 1);
      this._moveActive(page, 0);
    } else if (e.key === 'PageUp') {
      e.preventDefault();
      const page = Math.max(1, Math.floor((this._viewport.clientHeight || 300) / ROW_HEIGHT) - 1);
      this._moveActive(-page, 0);
    } else if (e.key === 'Home') {
      e.preventDefault();
      this._selectCell(0, 0);
      this._viewport.scrollTop = 0;
    } else if (e.key === 'End') {
      e.preventDefault();
      const last = this._viewIndices.length - 1;
      this._selectCell(last, this._columns.length - 1);
      this._ensureRowVisible(last);
    } else if (e.key === 'Enter' || e.key === 'F2') {
      const { viewRow, col } = this._activeCell;
      if (viewRow >= 0 && col >= 0) {
        const spec = this._columns[col];
        if (spec?.editable) {
          e.preventDefault();
          this._startEdit(viewRow, col);
        } else if (e.key === 'Enter') {
          const dataIdx = this._viewIndices[viewRow];
          this.dispatchEvent(new CustomEvent('row-activate', {
            bubbles: true,
            detail: { index: dataIdx, row: { ...this._rows[dataIdx].current }, field: spec?.field },
          }));
        }
      }
    } else if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'c') {
      const text = this.copySelectionText(e.shiftKey);
      if (text && navigator.clipboard?.writeText) {
        navigator.clipboard.writeText(text).catch(() => {});
      }
    } else if ((e.ctrlKey || e.metaKey) && e.key === '0') {
      const { viewRow, col } = this._activeCell;
      const spec = this._columns[col];
      if (viewRow >= 0 && spec?.editable && spec.nullable) {
        e.preventDefault();
        const dataIdx = this._viewIndices[viewRow];
        this._rows[dataIdx].current[spec.field] = null;
        this._rows[dataIdx].rowEl?.setNull?.(spec.field);
        this._emitGridChange();
        this._renderWindow();
        this._renderFooter();
      }
    }
  }

  _moveActive(dRow, dCol) {
    const curRow = this._activeCell.viewRow < 0 ? 0 : this._activeCell.viewRow;
    const curCol = this._activeCell.col < 0 ? 0 : this._activeCell.col;
    const nextRow = Math.max(0, Math.min(this._viewIndices.length - 1, curRow + dRow));
    const nextCol = Math.max(0, Math.min(this._columns.length - 1, curCol + dCol));
    this._selectCell(nextRow, nextCol);
    this._ensureRowVisible(nextRow);
  }

  _ensureRowVisible(viewRow) {
    const top = viewRow * ROW_HEIGHT;
    const bottom = top + ROW_HEIGHT;
    const curTop = this._viewport.scrollTop;
    const headerH = 26;
    const bodyH = Math.max(ROW_HEIGHT, (this._viewport.clientHeight || 300) - headerH);
    if (top < curTop) {
      this._viewport.scrollTop = top;
    } else if (bottom > curTop + bodyH) {
      this._viewport.scrollTop = bottom - bodyH;
    }
  }

  selectedRows() {
    const out = [];
    for (const vr of this._viewIndices) {
      if (this._selectedRows.has(vr)) out.push({ ...this._rows[vr].current });
    }
    return out;
  }

  copySelectionText(withHeaders = false) {
    if (this._selectedRows.size > 1 || withHeaders) {
      const rows = this._selectedRows.size > 0
        ? this.selectedRows()
        : (this._activeCell.viewRow >= 0 ? [{ ...this._rows[this._viewIndices[this._activeCell.viewRow]].current }] : []);
      if (rows.length === 0) return '';
      const lines = [];
      if (withHeaders) {
        lines.push(this._columns.map((c) => escapeDelimited(c.label, '\t')).join('\t'));
      }
      for (const r of rows) {
        lines.push(this._columns.map((c) => escapeDelimited(r[c.field] === null ? 'NULL' : r[c.field], '\t')).join('\t'));
      }
      return lines.join('\n');
    }
    if (this._activeCell.viewRow < 0) return '';
    const dataIdx = this._viewIndices[this._activeCell.viewRow];
    if (dataIdx === undefined) return '';
    const col = this._columns[this._activeCell.col];
    const val = col ? this._rows[dataIdx].current[col.field] : '';
    return val === null || val === undefined ? 'NULL' : String(val);
  }

  isDirty() {
    return this.getDirtyRows().length > 0;
  }

  getDirtyRows() {
    const out = [];
    this._rows.forEach((r, idx) => {
      const dirty = computeDirtyFields(r.baseline, r.current);
      if (dirty.length > 0) {
        out.push({ index: idx, dirtyFields: dirty, baseline: { ...r.baseline }, current: { ...r.current } });
      }
    });
    return out;
  }

  markClean() {
    for (const r of this._rows) {
      r.baseline = { ...r.current };
      r.rowEl?.markClean?.();
    }
    this._renderWindow();
    this._renderFooter();
    this._emitGridChange();
  }

  revertAll() {
    for (const r of this._rows) {
      r.current = { ...r.baseline };
      r.rowEl?.revert?.();
    }
    this._editing = null;
    this._renderWindow();
    this._renderFooter();
    this._emitGridChange();
  }

  commit() {
    const dirtyRows = this.getDirtyRows();
    const ev = new CustomEvent('grid-commit', {
      bubbles: true,
      cancelable: true,
      detail: { dirtyRows, rows: this.rows },
    });
    this.dispatchEvent(ev);
    return { ok: true, dirtyRows };
  }

  toDelimited(sep = ',') {
    const lines = [];
    lines.push(this._columns.map((c) => escapeDelimited(c.label, sep)).join(sep));
    for (const idx of this._viewIndices) {
      const rec = this._rows[idx].current;
      lines.push(this._columns.map((c) => escapeDelimited(rec[c.field], sep)).join(sep));
    }
    return lines.join('\n');
  }

  toCSV() {
    return this.toDelimited(',');
  }

  toTSV() {
    return this.toDelimited('\t');
  }

  _emitGridChange() {
    this.dispatchEvent(new CustomEvent('grid-change', {
      bubbles: true,
      detail: {
        rowCount: this._rows.length,
        dirtyCount: this.getDirtyRows().length,
      },
    }));
  }

  _renderFooter() {
    const shown = this._viewIndices.length;
    const total = this._rows.length;
    const dirtyCount = this.getDirtyRows().length;
    let left = shown === total ? `${total.toLocaleString()} row${total === 1 ? '' : 's'}` : `${shown.toLocaleString()} of ${total.toLocaleString()} rows`;
    if (this._selectedRows.size > 0 && this._activeCell.viewRow >= 0) {
      const rowNum = this._viewIndices[this._activeCell.viewRow] + 1;
      left += ` · Row ${rowNum}`;
    }
    this._footerLeft.textContent = left;
    if (dirtyCount > 0) {
      this._footerRight.className = 'footer-dirty';
      this._footerRight.textContent = `${dirtyCount} modified row${dirtyCount === 1 ? '' : 's'}`;
    } else {
      this._footerRight.className = '';
      this._footerRight.textContent = '';
    }
  }
}

export function registerDataGrid() {
  if (!customElements.get('data-grid')) {
    customElements.define('data-grid', DataGridElement);
  }
}
