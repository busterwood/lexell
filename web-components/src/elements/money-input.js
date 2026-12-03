import { parseDecimal, formatMoney } from '../core/format.js';
import { BusinessFieldBase } from '../core/field-base.js';
import { FIELD_CONTROL_CSS, createShadow } from '../styles.js';

const MONEY_CSS = `
${FIELD_CONTROL_CSS}

input {
  font-family: var(--bui-font-mono);
  text-align: right;
  font-variant-numeric: tabular-nums;
}
`;

/**
 * <money-input field="limit" currency="GBP" scale="2" label="Credit Limit">
 * Exact string-based decimal entry with grouped currency display on blur and
 * unformatted decimal text on focus.
 */
export class MoneyInputElement extends BusinessFieldBase {
  static get observedAttributes() {
    return [...super.observedAttributes, 'currency', 'scale', 'min', 'max', 'allow-negative'];
  }

  constructor() {
    super();
    this._focused = false;
    const shadow = createShadow(this, MONEY_CSS, `
      <label class="field-label">
        <span class="label-text"></span>
        <span class="dirty-badge">modified</span>
      </label>
      <div class="input-wrap">
        <span class="prefix" part="currency"></span>
        <input type="text" inputmode="decimal" autocomplete="off" spellcheck="false" />
      </div>
      <div class="error-msg" role="alert"></div>
    `);
    this._labelEl = shadow.querySelector('.field-label');
    this._labelTextEl = shadow.querySelector('.label-text');
    this._prefixEl = shadow.querySelector('.prefix');
    this._inputEl = shadow.querySelector('input');
    this._focusTarget = this._inputEl;
    this._errorEl = shadow.querySelector('.error-msg');

    this._inputEl.addEventListener('focus', () => {
      this._focused = true;
      if (!this.readonly && !this.disabled) {
        this._inputEl.value = this._value === null || this._value === undefined ? '' : String(this._value);
        queueMicrotask(() => this._inputEl.select());
      }
    });

    this._inputEl.addEventListener('input', () => {
      this._serverError = '';
      const raw = this._inputEl.value;
      if (raw.trim() === '') {
        this._value = null;
        const err = this.required ? 'Value is required' : '';
        this._setClientError(err);
        this._syncFormValue(null);
        this._emitFieldChange(null, !err);
        return;
      }
      const res = this._parse(raw);
      if (res.ok) {
        this._value = res.canonical;
        this._setClientError('');
        this._syncFormValue(res.canonical);
        this._emitFieldChange(res.canonical, true);
      } else {
        // Keep raw invalid text visible; mark invalid without discarding user's keystrokes.
        this._value = raw;
        this._setClientError(res.error);
        this._syncFormValue(raw);
        this._emitFieldChange(raw, false);
      }
    });

    this._inputEl.addEventListener('blur', () => {
      this._focused = false;
      this.validate();
      this._renderDisplay();
    });
  }

  connectedCallback() {
    if (this._value === null && this.hasAttribute('value')) {
      this._setValueInternal(this.getAttribute('value'), { fromUser: false });
    }
    this._syncPrefix();
    this._syncLabelAndState();
    this._renderDisplay();
  }

  attributeChangedCallback(name, oldVal, newVal) {
    if (oldVal === newVal) return;
    if (name === 'value' && !this._focused) {
      this._setValueInternal(newVal, { fromUser: false });
    } else if (name === 'currency' || name === 'scale') {
      this._syncPrefix();
      this._renderDisplay();
    } else {
      this._syncLabelAndState();
    }
  }

  get currency() {
    return (this.getAttribute('currency') || '').trim().toUpperCase();
  }

  get scale() {
    const raw = this.getAttribute('scale');
    if (raw === null || raw === '') return 2;
    const n = Number(raw);
    return Number.isInteger(n) && n >= 0 ? n : 2;
  }

  _parse(raw) {
    return parseDecimal(raw, {
      scale: this.scale,
      allowNegative: this.getAttribute('allow-negative') !== 'false',
      min: this.hasAttribute('min') ? this.getAttribute('min') : null,
      max: this.hasAttribute('max') ? this.getAttribute('max') : null,
    });
  }

  validate() {
    this._serverError = '';
    if (this._value === null || this._value === undefined || String(this._value).trim() === '') {
      const err = this.required ? 'Value is required' : '';
      this._setClientError(err);
      return !err;
    }
    const res = this._parse(this._value);
    if (!res.ok) {
      this._setClientError(res.error);
      return false;
    }
    this._value = res.canonical;
    this._setClientError('');
    this._syncFormValue(res.canonical);
    return true;
  }

  _setValueInternal(v, { fromUser }) {
    this._serverError = '';
    if (v === null || v === undefined || String(v).trim() === '') {
      this._value = null;
      this._setClientError(fromUser && this.required ? 'Value is required' : '');
      this._syncFormValue(null);
      this._renderDisplay();
      return;
    }
    const res = this._parse(v);
    if (res.ok) {
      this._value = res.canonical;
      this._setClientError('');
      this._syncFormValue(res.canonical);
    } else {
      this._value = String(v);
      this._setClientError(res.error);
      this._syncFormValue(this._value);
    }
    this._renderDisplay();
  }

  _syncPrefix() {
    const cur = this.currency;
    this._prefixEl.textContent = cur;
    this._prefixEl.style.display = cur ? 'inline-flex' : 'none';
  }

  _renderDisplay() {
    if (!this._inputEl || this._focused) return;
    if (this._value === null || this._value === undefined || String(this._value).trim() === '') {
      this._inputEl.value = '';
      return;
    }
    const res = this._parse(this._value);
    if (res.ok) {
      // Prefix badge already displays currency code, so render grouped number without repeating symbol.
      this._inputEl.value = formatMoney(res.canonical, { currency: '', scale: this.scale, grouping: true });
    } else {
      this._inputEl.value = String(this._value);
    }
  }
}

export function registerMoneyInput() {
  if (!customElements.get('money-input')) {
    customElements.define('money-input', MoneyInputElement);
  }
}
