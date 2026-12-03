import { BusinessFieldBase } from '../core/field-base.js';
import { FIELD_CONTROL_CSS, createShadow } from '../styles.js';

const LOOKUP_CSS = `
${FIELD_CONTROL_CSS}

.input-wrap {
  position: relative;
}

.popup {
  position: absolute;
  left: -1px;
  right: -1px;
  top: calc(100% + 2px);
  z-index: 40;
  background: var(--bui-bg);
  border: 1px solid var(--bui-border-strong);
  border-radius: var(--bui-radius);
  box-shadow: 0 4px 12px rgba(0, 0, 0, 0.14);
  max-height: 200px;
  overflow-y: auto;
  display: none;
}

.popup.open {
  display: block;
}

.opt {
  padding: 4px 8px;
  cursor: pointer;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  font-size: var(--bui-font-size);
}

.opt:hover,
.opt.active {
  background: var(--bui-bg-hover);
}

.opt.selected {
  background: var(--bui-bg-selected);
  font-weight: 600;
}

.opt-code {
  font-family: var(--bui-font-mono);
  font-size: var(--bui-font-size-sm);
  color: var(--bui-text-muted);
}

.empty-opt {
  padding: 6px 8px;
  color: var(--bui-text-muted);
  font-style: italic;
}

slot {
  display: none;
}
`;

/**
 * <controlled-lookup field="counterparty" label="Counterparty" placeholder="Search...">
 *   <option value="CP01">Apex Clearing Ltd</option>
 *   <option value="CP02">Northstar Bank</option>
 * </controlled-lookup>
 * Also supports .options = [{ value, label }] or options='[...]' attribute.
 */
export class ControlledLookupElement extends BusinessFieldBase {
  static get observedAttributes() {
    return [...super.observedAttributes, 'options'];
  }

  constructor() {
    super();
    this._options = [];
    this._open = false;
    this._activeIndex = -1;
    this._filterText = '';
    const shadow = createShadow(this, LOOKUP_CSS, `
      <slot></slot>
      <label class="field-label">
        <span class="label-text"></span>
        <span class="dirty-badge">modified</span>
      </label>
      <div class="input-wrap">
        <input type="text" autocomplete="off" spellcheck="false" role="combobox" aria-expanded="false" />
        <button class="action-btn clear-btn" type="button" title="Clear">×</button>
        <button class="action-btn drop-btn" type="button" title="Toggle options">▾</button>
        <div class="popup" role="listbox"></div>
      </div>
      <div class="error-msg" role="alert"></div>
    `);
    this._slot = shadow.querySelector('slot');
    this._labelEl = shadow.querySelector('.field-label');
    this._labelTextEl = shadow.querySelector('.label-text');
    this._inputEl = shadow.querySelector('input');
    this._focusTarget = this._inputEl;
    this._clearBtn = shadow.querySelector('.clear-btn');
    this._dropBtn = shadow.querySelector('.drop-btn');
    this._popup = shadow.querySelector('.popup');
    this._errorEl = shadow.querySelector('.error-msg');

    this._slot.addEventListener('slotchange', () => {
      if (!this._customOptions) {
        this._readSlotOptions();
        this._renderDisplay();
      }
    });

    this._inputEl.addEventListener('focus', () => {
      if (this.readonly || this.disabled) return;
      this._filterText = '';
      this._openPopup();
    });

    this._inputEl.addEventListener('input', () => {
      this._filterText = this._inputEl.value;
      this._openPopup();
    });

    this._inputEl.addEventListener('keydown', (e) => {
      if (this.readonly || this.disabled) return;
      const visible = this._filteredOptions();
      if (e.key === 'ArrowDown') {
        e.preventDefault();
        if (!this._open) this._openPopup();
        this._activeIndex = Math.min(this._activeIndex + 1, visible.length - 1);
        this._renderPopup(visible);
      } else if (e.key === 'ArrowUp') {
        e.preventDefault();
        this._activeIndex = Math.max(this._activeIndex - 1, 0);
        this._renderPopup(visible);
      } else if (e.key === 'Enter') {
        if (this._open && visible.length > 0) {
          e.preventDefault();
          const idx = this._activeIndex >= 0 ? this._activeIndex : 0;
          this._pick(visible[idx]);
        }
      } else if (e.key === 'Escape') {
        this._closePopup();
        this._renderDisplay();
      }
    });

    this._inputEl.addEventListener('blur', () => {
      // Defer close so click on popup option registers first.
      setTimeout(() => {
        if (!this.matches(':focus-within')) {
          this._closePopup();
          this.validate();
          this._renderDisplay();
        }
      }, 120);
    });

    this._clearBtn.addEventListener('click', () => {
      if (this.readonly || this.disabled) return;
      this._setValueInternal(null, { fromUser: true });
      this._emitFieldChange(null, this.valid);
      this._inputEl.focus();
    });

    this._dropBtn.addEventListener('click', () => {
      if (this.readonly || this.disabled) return;
      if (this._open) {
        this._closePopup();
      } else {
        this._filterText = '';
        this._openPopup();
        this._inputEl.focus();
      }
    });
  }

  connectedCallback() {
    this._readSlotOptions();
    if (this.hasAttribute('options')) {
      this._parseOptionsAttr(this.getAttribute('options'));
    }
    if (this._value === null && this.hasAttribute('value')) {
      this._setValueInternal(this.getAttribute('value'), { fromUser: false });
    }
    this._syncLabelAndState();
    this._renderDisplay();
  }

  attributeChangedCallback(name, oldVal, newVal) {
    if (oldVal === newVal) return;
    if (name === 'options') {
      this._parseOptionsAttr(newVal);
      this._renderDisplay();
    } else if (name === 'value') {
      this._setValueInternal(newVal, { fromUser: false });
    } else {
      this._syncLabelAndState();
    }
  }

  get options() {
    return this._options.slice();
  }

  set options(list) {
    this._customOptions = true;
    this._options = Array.isArray(list)
      ? list.map((o) => (typeof o === 'string' ? { value: o, label: o } : { value: String(o.value), label: String(o.label ?? o.value) }))
      : [];
    this._renderDisplay();
    if (this._open) this._renderPopup(this._filteredOptions());
  }

  _parseOptionsAttr(raw) {
    if (!raw) return;
    try {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed)) this.options = parsed;
    } catch {
      // Ignore malformed JSON attribute
    }
  }

  _readSlotOptions() {
    const opts = [];
    for (const child of Array.from(this.children)) {
      if (child.tagName.toLowerCase() === 'option') {
        const val = child.hasAttribute('value') ? child.getAttribute('value') : child.textContent.trim();
        const label = child.textContent.trim() || val;
        opts.push({ value: val, label });
      }
    }
    if (opts.length > 0) this._options = opts;
  }

  _filteredOptions() {
    const q = this._filterText.trim().toLowerCase();
    if (!q) return this._options;
    return this._options.filter((o) => o.label.toLowerCase().includes(q) || o.value.toLowerCase().includes(q));
  }

  _openPopup() {
    this._open = true;
    this._inputEl.setAttribute('aria-expanded', 'true');
    const vis = this._filteredOptions();
    this._activeIndex = vis.findIndex((o) => o.value === this._value);
    if (this._activeIndex < 0 && vis.length > 0) this._activeIndex = 0;
    this._renderPopup(vis);
    this._popup.classList.add('open');
  }

  _closePopup() {
    this._open = false;
    this._inputEl.setAttribute('aria-expanded', 'false');
    this._popup.classList.remove('open');
  }

  _renderPopup(list) {
    this._popup.innerHTML = '';
    if (list.length === 0) {
      const empty = document.createElement('div');
      empty.className = 'empty-opt';
      empty.textContent = 'No matching options';
      this._popup.appendChild(empty);
      return;
    }
    list.forEach((opt, idx) => {
      const item = document.createElement('div');
      item.className = 'opt';
      item.setAttribute('role', 'option');
      if (idx === this._activeIndex) item.classList.add('active');
      if (opt.value === this._value) item.classList.add('selected');

      const lbl = document.createElement('span');
      lbl.textContent = opt.label;
      item.appendChild(lbl);

      if (opt.value !== opt.label) {
        const code = document.createElement('span');
        code.className = 'opt-code';
        code.textContent = opt.value;
        item.appendChild(code);
      }

      item.addEventListener('mousedown', (e) => {
        e.preventDefault();
        this._pick(opt);
      });
      this._popup.appendChild(item);
    });
  }

  _pick(opt) {
    if (!opt) return;
    this._filterText = '';
    this._setValueInternal(opt.value, { fromUser: true });
    this._closePopup();
    this._emitFieldChange(this._value, this.valid);
  }

  validate() {
    this._serverError = '';
    if (this._value === null || this._value === undefined || this._value === '') {
      const err = this.required ? 'Selection is required' : '';
      this._setClientError(err);
      return !err;
    }
    if (this._options.length > 0 && !this._options.some((o) => o.value === String(this._value))) {
      this._setClientError('Choose a valid option from the list');
      return false;
    }
    this._setClientError('');
    return true;
  }

  _setValueInternal(v, { fromUser }) {
    this._serverError = '';
    if (v === null || v === undefined || String(v).trim() === '') {
      this._value = null;
      this._setClientError(fromUser && this.required ? 'Selection is required' : '');
      this._syncFormValue(null);
      this._renderDisplay();
      return;
    }
    this._value = String(v);
    this._setClientError('');
    this._syncFormValue(this._value);
    this._renderDisplay();
  }

  _syncLabelAndState() {
    super._syncLabelAndState();
    const locked = this.readonly || this.disabled;
    if (this._clearBtn) this._clearBtn.disabled = locked;
    if (this._dropBtn) this._dropBtn.disabled = locked;
  }

  _renderDisplay() {
    if (!this._inputEl) return;
    if (this._value === null || this._value === undefined) {
      this._inputEl.value = '';
      return;
    }
    const found = this._options.find((o) => o.value === String(this._value));
    this._inputEl.value = found ? found.label : String(this._value);
  }
}

export function registerControlledLookup() {
  if (!customElements.get('controlled-lookup')) {
    customElements.define('controlled-lookup', ControlledLookupElement);
  }
}
