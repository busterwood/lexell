import { parseBusinessDate, addDaysIso, localTodayIso } from '../core/format.js';
import { BusinessFieldBase } from '../core/field-base.js';
import { FIELD_CONTROL_CSS, createShadow } from '../styles.js';

const DATE_CSS = `
${FIELD_CONTROL_CSS}

input.text-date {
  font-family: var(--bui-font-mono);
  font-variant-numeric: tabular-nums;
}

.native-picker {
  position: absolute;
  width: 1px;
  height: 1px;
  opacity: 0;
  pointer-events: none;
}

.input-wrap {
  position: relative;
}
`;

/**
 * <business-date field="expiry" label="Expiry Date" min="2026-01-01">
 * Keyboard-first business date field: accepts YYYY-MM-DD, YYYYMMDD, DD/MM/YYYY,
 * 't' for today, ArrowUp/ArrowDown for +/- 1 day, and optional calendar button.
 */
export class BusinessDateElement extends BusinessFieldBase {
  static get observedAttributes() {
    return [...super.observedAttributes, 'min', 'max', 'nullable'];
  }

  constructor() {
    super();
    const shadow = createShadow(this, DATE_CSS, `
      <label class="field-label">
        <span class="label-text"></span>
        <span class="dirty-badge">modified</span>
      </label>
      <div class="input-wrap">
        <input class="text-date" type="text" placeholder="YYYY-MM-DD" autocomplete="off" spellcheck="false" />
        <input class="native-picker" type="date" tabindex="-1" aria-hidden="true" />
        <button class="action-btn clear-btn" type="button" title="Clear date (NULL)">×</button>
        <button class="action-btn cal-btn" type="button" title="Open calendar">▾</button>
      </div>
      <div class="error-msg" role="alert"></div>
    `);
    this._labelEl = shadow.querySelector('.field-label');
    this._labelTextEl = shadow.querySelector('.label-text');
    this._inputEl = shadow.querySelector('.text-date');
    this._focusTarget = this._inputEl;
    this._nativePicker = shadow.querySelector('.native-picker');
    this._clearBtn = shadow.querySelector('.clear-btn');
    this._calBtn = shadow.querySelector('.cal-btn');
    this._errorEl = shadow.querySelector('.error-msg');

    this._inputEl.addEventListener('keydown', (e) => {
      if (this.readonly || this.disabled) return;
      if (e.key === 'ArrowUp' || e.key === 'ArrowDown') {
        e.preventDefault();
        const base = this._isValidIso(this._value) ? this._value : localTodayIso();
        const next = addDaysIso(base, e.key === 'ArrowUp' ? 1 : -1);
        if (next) {
          this._setValueInternal(next, { fromUser: true });
          this._emitFieldChange(this._value, this.valid);
        }
      }
    });

    this._inputEl.addEventListener('input', () => {
      this._serverError = '';
      const raw = this._inputEl.value;
      if (raw.trim() === '') {
        this._value = null;
        const err = this.required ? 'Date is required' : '';
        this._setClientError(err);
        this._syncFormValue(null);
        this._emitFieldChange(null, !err);
        return;
      }
      const res = this._parse(raw);
      if (res.ok) {
        this._value = res.iso;
        this._setClientError('');
        this._syncFormValue(res.iso);
        this._emitFieldChange(res.iso, true);
      } else {
        this._value = raw;
        this._setClientError(res.error);
        this._syncFormValue(raw);
        this._emitFieldChange(raw, false);
      }
    });

    this._inputEl.addEventListener('blur', () => {
      this.validate();
      this._renderDisplay();
    });

    this._clearBtn.addEventListener('click', () => {
      if (this.readonly || this.disabled) return;
      this._setValueInternal(null, { fromUser: true });
      this._emitFieldChange(null, this.valid);
      this._inputEl.focus();
    });

    this._calBtn.addEventListener('click', () => {
      if (this.readonly || this.disabled) return;
      if (this._isValidIso(this._value)) {
        this._nativePicker.value = this._value;
      }
      if (typeof this._nativePicker.showPicker === 'function') {
        try {
          this._nativePicker.showPicker();
        } catch {
          this._nativePicker.click();
        }
      } else {
        this._nativePicker.click();
      }
    });

    this._nativePicker.addEventListener('change', () => {
      if (this._nativePicker.value) {
        this._setValueInternal(this._nativePicker.value, { fromUser: true });
        this._emitFieldChange(this._value, this.valid);
      }
    });
  }

  connectedCallback() {
    if (this._value === null && this.hasAttribute('value')) {
      this._setValueInternal(this.getAttribute('value'), { fromUser: false });
    }
    this._syncLabelAndState();
    this._renderDisplay();
  }

  attributeChangedCallback(name, oldVal, newVal) {
    if (oldVal === newVal) return;
    if (name === 'value') {
      this._setValueInternal(newVal, { fromUser: false });
    } else {
      this._syncLabelAndState();
    }
  }

  _isValidIso(v) {
    return typeof v === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(v);
  }

  _parse(raw) {
    return parseBusinessDate(raw, {
      min: this.hasAttribute('min') ? this.getAttribute('min') : null,
      max: this.hasAttribute('max') ? this.getAttribute('max') : null,
    });
  }

  validate() {
    this._serverError = '';
    if (this._value === null || this._value === undefined || String(this._value).trim() === '') {
      const err = this.required ? 'Date is required' : '';
      this._setClientError(err);
      return !err;
    }
    const res = this._parse(this._value);
    if (!res.ok) {
      this._setClientError(res.error);
      return false;
    }
    this._value = res.iso;
    this._setClientError('');
    this._syncFormValue(res.iso);
    return true;
  }

  _setValueInternal(v, { fromUser }) {
    this._serverError = '';
    if (v === null || v === undefined || String(v).trim() === '') {
      this._value = null;
      this._setClientError(fromUser && this.required ? 'Date is required' : '');
      this._syncFormValue(null);
      this._renderDisplay();
      return;
    }
    const res = this._parse(v);
    if (res.ok) {
      this._value = res.iso;
      this._setClientError('');
      this._syncFormValue(res.iso);
    } else {
      this._value = String(v);
      this._setClientError(res.error);
      this._syncFormValue(this._value);
    }
    this._renderDisplay();
  }

  _syncLabelAndState() {
    super._syncLabelAndState();
    const locked = this.readonly || this.disabled;
    if (this._clearBtn) this._clearBtn.disabled = locked;
    if (this._calBtn) this._calBtn.disabled = locked;
  }

  _renderDisplay() {
    if (!this._inputEl) return;
    this._inputEl.value = this._value === null || this._value === undefined ? '' : String(this._value);
  }
}

export function registerBusinessDate() {
  if (!customElements.get('business-date')) {
    customElements.define('business-date', BusinessDateElement);
  }
}
