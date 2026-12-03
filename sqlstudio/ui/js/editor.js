/**
 * Multi-dialect SQL editor with line numbers, synchronized syntax highlighting,
 * error line highlighting, Tab indentation, selection-aware execution, and
 * Ctrl+Space schema/table/column autocomplete.
 */
const KEYWORDS = new Set([
  'SELECT', 'FROM', 'WHERE', 'AND', 'OR', 'NOT', 'IN', 'IS', 'NULL', 'AS', 'ON',
  'JOIN', 'INNER', 'LEFT', 'RIGHT', 'FULL', 'CROSS', 'OUTER', 'UNION', 'ALL',
  'INTERSECT', 'EXCEPT', 'GROUP', 'BY', 'HAVING', 'ORDER', 'ASC', 'DESC',
  'LIMIT', 'OFFSET', 'FETCH', 'FIRST', 'NEXT', 'ROWS', 'ONLY', 'TOP', 'DISTINCT',
  'INSERT', 'INTO', 'VALUES', 'UPDATE', 'SET', 'DELETE', 'MERGE', 'USING',
  'CREATE', 'ALTER', 'DROP', 'TABLE', 'VIEW', 'INDEX', 'SEQUENCE', 'SCHEMA',
  'DATABASE', 'PROCEDURE', 'FUNCTION', 'TRIGGER', 'PACKAGE', 'BODY', 'REPLACE',
  'BEGIN', 'COMMIT', 'ROLLBACK', 'TRANSACTION', 'TRAN', 'SAVEPOINT', 'DECLARE',
  'EXEC', 'EXECUTE', 'CALL', 'RETURN', 'RETURNS', 'IF', 'ELSE', 'ELSIF', 'THEN',
  'END', 'CASE', 'WHEN', 'WHILE', 'LOOP', 'FOR', 'GO', 'USE', 'PRINT', 'RAISERROR',
  'THROW', 'TRY', 'CATCH', 'WITH', 'RECURSIVE', 'OVER', 'PARTITION', 'PRIMARY',
  'KEY', 'FOREIGN', 'REFERENCES', 'CONSTRAINT', 'UNIQUE', 'CHECK', 'DEFAULT',
  'CAST', 'CONVERT', 'COALESCE', 'NULLIF', 'EXISTS', 'BETWEEN', 'LIKE', 'ILIKE',
  'EXPLAIN', 'ANALYZE', 'PLAN', 'SHOWPLAN_XML', 'STATISTICS', 'DUAL', 'SYSDATE',
  'CURRENT_TIMESTAMP', 'COUNT', 'SUM', 'AVG', 'MIN', 'MAX', 'ROW_NUMBER', 'RANK',
]);

function escapeHtml(s) {
  return s
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');
}

function highlightSql(src) {
  let out = '';
  let i = 0;
  const n = src.length;
  while (i < n) {
    const ch = src[i];
    // -- line comment
    if (ch === '-' && src[i + 1] === '-') {
      let j = i + 2;
      while (j < n && src[j] !== '\n') j += 1;
      out += `<span class="tok-cmt">${escapeHtml(src.slice(i, j))}</span>`;
      i = j;
      continue;
    }
    // /* block comment */
    if (ch === '/' && src[i + 1] === '*') {
      let j = i + 2;
      while (j < n && !(src[j] === '*' && src[j + 1] === '/')) j += 1;
      j = Math.min(n, j + 2);
      out += `<span class="tok-cmt">${escapeHtml(src.slice(i, j))}</span>`;
      i = j;
      continue;
    }
    // psql backslash meta-command (\d, \dt+, \set, \if, \watch, \?, \!)
    if (ch === '\\') {
      let j = i + 1;
      if (j < n && (src[j] === '!' || src[j] === '?')) {
        j += 1;
      } else {
        while (j < n && /[A-Za-z0-9_+]/.test(src[j])) j += 1;
      }
      out += `<span class="tok-meta">${escapeHtml(src.slice(i, j))}</span>`;
      i = j;
      continue;
    }
    // psql variable interpolation (:var, :'var', :"var", :{?var}) outside :: casts
    if (ch === ':' && src[i + 1] !== ':' && (i === 0 || src[i - 1] !== ':')) {
      const next = src[i + 1];
      if (next === '\'' || next === '"') {
        let j = i + 2;
        while (j < n && src[j] !== next && src[j] !== '\n') j += 1;
        if (j < n && src[j] === next) {
          j += 1;
          out += `<span class="tok-var">${escapeHtml(src.slice(i, j))}</span>`;
          i = j;
          continue;
        }
      } else if (next === '{' && src[i + 2] === '?' && /[A-Za-z_]/.test(src[i + 3] || '')) {
        let j = i + 4;
        while (j < n && /[A-Za-z0-9_]/.test(src[j])) j += 1;
        if (j < n && src[j] === '}') {
          j += 1;
          out += `<span class="tok-var">${escapeHtml(src.slice(i, j))}</span>`;
          i = j;
          continue;
        }
      } else if (/[A-Za-z_]/.test(next || '')) {
        let j = i + 2;
        while (j < n && /[A-Za-z0-9_]/.test(src[j])) j += 1;
        out += `<span class="tok-var">${escapeHtml(src.slice(i, j))}</span>`;
        i = j;
        continue;
      }
    }
    // 'single-quoted string'
    if (ch === '\'') {
      let j = i + 1;
      while (j < n) {
        if (src[j] === '\'' && src[j + 1] === '\'') {
          j += 2;
          continue;
        }
        if (src[j] === '\'') {
          j += 1;
          break;
        }
        j += 1;
      }
      out += `<span class="tok-str">${escapeHtml(src.slice(i, j))}</span>`;
      i = j;
      continue;
    }
    // Numbers
    if (/[0-9]/.test(ch) && (i === 0 || !/[A-Za-z0-9_$]/.test(src[i - 1]))) {
      let j = i + 1;
      while (j < n && /[0-9.]/.test(src[j])) j += 1;
      out += `<span class="tok-num">${escapeHtml(src.slice(i, j))}</span>`;
      i = j;
      continue;
    }
    // Identifiers / keywords
    if (/[A-Za-z_]/.test(ch)) {
      let j = i + 1;
      while (j < n && /[A-Za-z0-9_$]/.test(src[j])) j += 1;
      const word = src.slice(i, j);
      if (KEYWORDS.has(word.toUpperCase())) {
        out += `<span class="tok-kw">${escapeHtml(word)}</span>`;
      } else {
        out += escapeHtml(word);
      }
      i = j;
      continue;
    }
    out += escapeHtml(ch);
    i += 1;
  }
  if (src.endsWith('\n')) out += ' ';
  return out;
}

export class SqlEditorView {
  constructor({ containerEl, onChange, onCursorChange, onExecute, getAutocomplete }) {
    this.containerEl = containerEl;
    this.onChange = onChange;
    this.onCursorChange = onCursorChange;
    this.onExecute = onExecute;
    this.getAutocomplete = getAutocomplete;

    this._errorLines = new Set();
    this._acItems = [];
    this._acIndex = 0;

    this.containerEl.innerHTML = `
      <div class="sql-editor-wrap">
        <div class="sql-gutter"></div>
        <div class="sql-code-area">
          <pre class="sql-highlight" aria-hidden="true"></pre>
          <textarea class="sql-textarea" spellcheck="false" autocomplete="off" autocapitalize="off"></textarea>
          <div class="ac-popup hidden" role="listbox"></div>
        </div>
      </div>
    `;
    this.gutterEl = this.containerEl.querySelector('.sql-gutter');
    this.highlightEl = this.containerEl.querySelector('.sql-highlight');
    this.textarea = this.containerEl.querySelector('.sql-textarea');
    this.acEl = this.containerEl.querySelector('.ac-popup');

    this.textarea.addEventListener('input', () => {
      this._errorLines.clear();
      this._syncVisual();
      this._emitCursor();
      this.onChange?.(this.textarea.value);
      if (!this.acEl.classList.contains('hidden')) {
        this._openAutocomplete();
      }
    });

    this.textarea.addEventListener('scroll', () => {
      this.highlightEl.scrollTop = this.textarea.scrollTop;
      this.highlightEl.scrollLeft = this.textarea.scrollLeft;
      this.gutterEl.scrollTop = this.textarea.scrollTop;
    });

    this.textarea.addEventListener('click', () => this._emitCursor());
    this.textarea.addEventListener('keyup', (e) => {
      if (e.key !== 'Escape') this._emitCursor();
    });

    this.textarea.addEventListener('keydown', (e) => this._onKeyDown(e));
    this.textarea.addEventListener('blur', () => {
      setTimeout(() => this._closeAutocomplete(), 120);
    });
  }

  get value() {
    return this.textarea.value;
  }

  set value(v) {
    this.textarea.value = v || '';
    this._errorLines.clear();
    this._syncVisual();
    this._emitCursor();
  }

  focus() {
    this.textarea.focus();
  }

  getRunnableSql() {
    const start = this.textarea.selectionStart;
    const end = this.textarea.selectionEnd;
    if (start !== end) {
      return this.textarea.value.slice(start, end);
    }
    return this.textarea.value;
  }

  setErrorLines(lines) {
    this._errorLines = new Set(lines.filter((n) => Number.isFinite(n) && n > 0));
    this._renderGutter();
  }

  jumpToLine(lineNo) {
    const lines = this.textarea.value.split('\n');
    const target = Math.max(1, Math.min(lines.length, lineNo));
    let pos = 0;
    for (let i = 0; i < target - 1; i += 1) {
      pos += lines[i].length + 1;
    }
    this.textarea.focus();
    this.textarea.setSelectionRange(pos, pos + (lines[target - 1]?.length || 0));
    this._emitCursor();
  }

  _syncVisual() {
    const val = this.textarea.value;
    this.highlightEl.innerHTML = highlightSql(val);
    this._renderGutter();
  }

  _renderGutter() {
    const count = Math.max(1, this.textarea.value.split('\n').length);
    const frag = document.createDocumentFragment();
    for (let i = 1; i <= count; i += 1) {
      const div = document.createElement('div');
      div.className = 'sql-gutter-ln' + (this._errorLines.has(i) ? ' err-ln' : '');
      div.textContent = String(i);
      frag.appendChild(div);
    }
    this.gutterEl.innerHTML = '';
    this.gutterEl.appendChild(frag);
  }

  _emitCursor() {
    const pos = this.textarea.selectionStart || 0;
    const before = this.textarea.value.slice(0, pos);
    const lines = before.split('\n');
    const line = lines.length;
    const col = lines[lines.length - 1].length + 1;
    this.onCursorChange?.({ line, col });
  }

  _onKeyDown(e) {
    if (!this.acEl.classList.contains('hidden')) {
      if (e.key === 'ArrowDown') {
        e.preventDefault();
        this._acIndex = Math.min(this._acIndex + 1, this._acItems.length - 1);
        this._renderAcList();
        return;
      }
      if (e.key === 'ArrowUp') {
        e.preventDefault();
        this._acIndex = Math.max(this._acIndex - 1, 0);
        this._renderAcList();
        return;
      }
      if (e.key === 'Enter' || e.key === 'Tab') {
        if (this._acItems.length > 0) {
          e.preventDefault();
          this._acceptAc(this._acItems[this._acIndex]);
          return;
        }
      }
      if (e.key === 'Escape') {
        e.preventDefault();
        this._closeAutocomplete();
        return;
      }
    }

    if (e.key === 'F5' || ((e.ctrlKey || e.metaKey) && e.key === 'Enter')) {
      e.preventDefault();
      this.onExecute?.();
      return;
    }

    if (e.ctrlKey && e.code === 'Space') {
      e.preventDefault();
      this._openAutocomplete();
      return;
    }

    if (e.key === 'Tab') {
      e.preventDefault();
      const s = this.textarea.selectionStart;
      const end = this.textarea.selectionEnd;
      const val = this.textarea.value;
      this.textarea.value = val.slice(0, s) + '    ' + val.slice(end);
      this.textarea.setSelectionRange(s + 4, s + 4);
      this._syncVisual();
      this.onChange?.(this.textarea.value);
    }
  }

  async _openAutocomplete() {
    const pos = this.textarea.selectionStart;
    const before = this.textarea.value.slice(0, pos);
    const m = /([A-Za-z0-9_$.]*)$/.exec(before);
    const prefix = (m ? m[1] : '').toLowerCase();

    const meta = (await this.getAutocomplete?.()) || { schemas: [], objects: [] };
    const candidates = [];

    if (prefix.includes('.')) {
      const [left, right] = prefix.split('.', 2);
      for (const obj of meta.objects || []) {
        if (obj.schema.toLowerCase() === left) {
          if (obj.name.toLowerCase().startsWith(right)) {
            candidates.push({ text: obj.name, kind: obj.kind, replaceLen: right.length });
          }
        }
        if (obj.name.toLowerCase() === left) {
          for (const c of obj.columns || []) {
            if (c.toLowerCase().startsWith(right)) {
              candidates.push({ text: c, kind: 'column', replaceLen: right.length });
            }
          }
        }
      }
    } else {
      for (const sch of meta.schemas || []) {
        if (sch.toLowerCase().startsWith(prefix)) {
          candidates.push({ text: sch, kind: 'schema', replaceLen: prefix.length });
        }
      }
      for (const obj of meta.objects || []) {
        if (obj.name.toLowerCase().startsWith(prefix)) {
          candidates.push({ text: obj.name, kind: `${obj.schema}.${obj.kind}`, replaceLen: prefix.length });
        }
      }
      for (const kw of KEYWORDS) {
        if (kw.toLowerCase().startsWith(prefix)) {
          candidates.push({ text: kw, kind: 'keyword', replaceLen: prefix.length });
        }
      }
    }

    this._acItems = candidates.slice(0, 40);
    this._acIndex = 0;
    if (this._acItems.length === 0) {
      this._closeAutocomplete();
      return;
    }

    const lines = before.split('\n');
    const row = lines.length;
    const col = lines[lines.length - 1].length;
    this.acEl.style.top = `${Math.max(24, row * 18 - this.textarea.scrollTop + 10)}px`;
    this.acEl.style.left = `${Math.min(320, Math.max(12, col * 7.5 - this.textarea.scrollLeft + 10))}px`;
    this._renderAcList();
    this.acEl.classList.remove('hidden');
  }

  _renderAcList() {
    this.acEl.innerHTML = '';
    this._acItems.forEach((item, idx) => {
      const row = document.createElement('div');
      row.className = 'ac-item' + (idx === this._acIndex ? ' active' : '');
      const lbl = document.createElement('span');
      lbl.textContent = item.text;
      const k = document.createElement('span');
      k.className = 'ac-kind';
      k.textContent = item.kind;
      row.appendChild(lbl);
      row.appendChild(k);
      row.addEventListener('mousedown', (e) => {
        e.preventDefault();
        this._acceptAc(item);
      });
      this.acEl.appendChild(row);
    });
  }

  _acceptAc(item) {
    if (!item) return;
    const pos = this.textarea.selectionStart;
    const val = this.textarea.value;
    const start = pos - item.replaceLen;
    this.textarea.value = val.slice(0, start) + item.text + val.slice(pos);
    const nextPos = start + item.text.length;
    this.textarea.setSelectionRange(nextPos, nextPos);
    this._closeAutocomplete();
    this._syncVisual();
    this.onChange?.(this.textarea.value);
    this.textarea.focus();
  }

  _closeAutocomplete() {
    this.acEl.classList.add('hidden');
  }
}
