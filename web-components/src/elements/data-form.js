import { SHARED_VARS_CSS, createShadow } from '../styles.js';

const FORM_CSS = `
${SHARED_VARS_CSS}

:host {
  display: block;
}

.form-shell {
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.form-banner {
  display: none;
  padding: 6px 10px;
  border-radius: var(--bui-radius);
  font-size: var(--bui-font-size);
  border: 1px solid transparent;
}

.form-banner.error {
  display: block;
  background: var(--bui-danger-bg);
  border-color: var(--bui-danger);
  color: var(--bui-danger);
}

.form-banner.success {
  display: block;
  background: #eaf7ef;
  border-color: var(--bui-success);
  color: var(--bui-success);
}
`;

/**
 * <data-form action="/api/orders/123" method="POST">
 *   <data-row limit="1250000" expiry="2026-09-30"></data-row>
 *   <money-input field="limit" currency="GBP"></money-input>
 *   <business-date field="expiry"></business-date>
 *   <transaction-submit>Amend order</transaction-submit>
 * </data-form>
 */
export class DataFormElement extends HTMLElement {
  constructor() {
    super();
    this._submitting = false;
    this._syncingFromRow = false;
    const shadow = createShadow(this, FORM_CSS, `
      <div class="form-shell">
        <div class="form-banner" role="alert"></div>
        <slot></slot>
      </div>
    `);
    this._bannerEl = shadow.querySelector('.form-banner');
    this._slot = shadow.querySelector('slot');

    this._slot.addEventListener('slotchange', () => {
      this._hydrateControlsFromRow();
      this._notifyState();
    });

    this.addEventListener('field-change', (e) => {
      if (this._syncingFromRow) return;
      const { field, value } = e.detail || {};
      if (!field) return;
      const row = this.rowElement;
      if (row) {
        row.setField(field, value);
      }
      this._refreshDirtyMarkers();
      this._notifyState();
    });

    // Also support native <input field="...">, <select field="...">, <textarea field="...">
    this.addEventListener('input', (e) => this._onNativeControlChange(e));
    this.addEventListener('change', (e) => this._onNativeControlChange(e));

    this.addEventListener('row-change', () => {
      if (!this._syncingFromRow) {
        this._hydrateControlsFromRow();
        this._refreshDirtyMarkers();
        this._notifyState();
      }
    });

    this.addEventListener('keydown', (e) => {
      if ((e.ctrlKey || e.metaKey) && e.key === 'Enter') {
        const submitBtn = this.querySelector('transaction-submit');
        if (submitBtn && !submitBtn.disabled) {
          e.preventDefault();
          this.submit();
        }
      }
    });
  }

  connectedCallback() {
    queueMicrotask(() => {
      this._hydrateControlsFromRow();
      this._refreshDirtyMarkers();
      this._notifyState();
    });
  }

  get rowElement() {
    return this.querySelector('data-row');
  }

  get submitting() {
    return this._submitting;
  }

  get action() {
    return this.getAttribute('action') || '';
  }

  get method() {
    return (this.getAttribute('method') || 'POST').toUpperCase();
  }

  _controls() {
    const out = [];
    for (const el of this.querySelectorAll('[field], [name]')) {
      if (el.closest('data-form') !== this) continue;
      if (el.closest('data-grid') && el.closest('data-grid').closest('data-form') === this) continue;
      const tag = el.tagName.toLowerCase();
      if (tag === 'data-row' || tag === 'data-field' || tag === 'data-column') continue;
      out.push(el);
    }
    return out;
  }

  _fieldOf(el) {
    return el.getAttribute('field') || el.getAttribute('name') || '';
  }

  _onNativeControlChange(e) {
    if (this._syncingFromRow) return;
    const el = e.target;
    if (!el || !(el instanceof HTMLElement)) return;
    const tag = el.tagName.toLowerCase();
    if (tag !== 'input' && tag !== 'select' && tag !== 'textarea') return;
    if (el.closest('data-form') !== this) return;
    const field = this._fieldOf(el);
    if (!field) return;

    const val = el.type === 'checkbox' ? Boolean(el.checked) : el.value;
    const row = this.rowElement;
    if (row) row.setField(field, val);
    this._refreshDirtyMarkers();
    this._notifyState();
  }

  _hydrateControlsFromRow() {
    const row = this.rowElement;
    if (!row) return;
    const data = row.toObject();
    this._syncingFromRow = true;
    try {
      for (const ctrl of this._controls()) {
        const field = this._fieldOf(ctrl);
        if (!field || !Object.prototype.hasOwnProperty.call(data, field)) continue;
        const v = data[field];
        const tag = ctrl.tagName.toLowerCase();
        if (tag === 'input' && ctrl.type === 'checkbox') {
          ctrl.checked = v === true || v === 'true' || v === '1';
        } else if (tag === 'input' || tag === 'select' || tag === 'textarea') {
          ctrl.value = v === null || v === undefined ? '' : String(v);
        } else {
          ctrl.value = v;
        }
      }
      this._refreshDirtyMarkers();
    } finally {
      this._syncingFromRow = false;
    }
  }

  _refreshDirtyMarkers() {
    const row = this.rowElement;
    const dirtySet = new Set(row ? row.dirtyFields() : []);
    this.toggleAttribute('data-dirty', dirtySet.size > 0);
    for (const ctrl of this._controls()) {
      const field = this._fieldOf(ctrl);
      const isDirty = dirtySet.has(field);
      if (typeof ctrl.setDirty === 'function') {
        ctrl.setDirty(isDirty);
      } else {
        ctrl.toggleAttribute('data-dirty', isDirty);
      }
    }
  }

  isDirty() {
    const row = this.rowElement;
    return row ? row.isDirty() : false;
  }

  dirtyFields() {
    const row = this.rowElement;
    return row ? row.dirtyFields() : [];
  }

  values() {
    const row = this.rowElement;
    const out = row ? row.toObject() : {};
    for (const ctrl of this._controls()) {
      const field = this._fieldOf(ctrl);
      if (!field) continue;
      const tag = ctrl.tagName.toLowerCase();
      if (tag === 'input' && ctrl.type === 'checkbox') {
        out[field] = Boolean(ctrl.checked);
      } else {
        out[field] = ctrl.value;
      }
    }
    return out;
  }

  dirtyValues() {
    const all = this.values();
    const out = {};
    for (const f of this.dirtyFields()) {
      out[f] = all[f];
    }
    return out;
  }

  revert() {
    const row = this.rowElement;
    if (row) row.revert();
    this.clearErrors();
    this._hydrateControlsFromRow();
    this._notifyState();
  }

  clearErrors() {
    this._setBanner('', '');
    for (const ctrl of this._controls()) {
      if (typeof ctrl.clearError === 'function') ctrl.clearError();
      else ctrl.removeAttribute('data-invalid');
    }
  }

  setErrors({ fieldErrors = {}, formError = '' } = {}) {
    this._setBanner(formError, formError ? 'error' : '');
    for (const ctrl of this._controls()) {
      const f = this._fieldOf(ctrl);
      const msg = fieldErrors && f ? fieldErrors[f] : '';
      if (typeof ctrl.setError === 'function') {
        ctrl.setError(msg || '');
      } else {
        ctrl.toggleAttribute('data-invalid', Boolean(msg));
        if (typeof ctrl.setCustomValidity === 'function') {
          ctrl.setCustomValidity(msg || '');
        }
      }
    }
  }

  setSuccess(msg) {
    this._setBanner(msg || '', msg ? 'success' : '');
  }

  _setBanner(text, kind) {
    if (!this._bannerEl) return;
    this._bannerEl.textContent = text || '';
    this._bannerEl.className = 'form-banner' + (kind ? ` ${kind}` : '');
  }

  validate() {
    let ok = true;
    for (const ctrl of this._controls()) {
      if (typeof ctrl.validate === 'function') {
        if (!ctrl.validate()) ok = false;
      } else if (typeof ctrl.checkValidity === 'function') {
        if (!ctrl.checkValidity()) {
          ok = false;
          ctrl.reportValidity?.();
        }
      }
    }
    return ok;
  }

  async submit() {
    if (this._submitting) return { ok: false, reason: 'in-flight' };
    this._setBanner('', '');

    if (!this.validate()) {
      this._setBanner('Fix the highlighted fields before submitting.', 'error');
      this._notifyState();
      return { ok: false, reason: 'validation' };
    }

    const payload = {
      values: this.values(),
      dirtyValues: this.dirtyValues(),
      dirtyFields: this.dirtyFields(),
      row: this.rowElement,
      method: this.method,
      action: this.action,
    };

    const ev = new CustomEvent('form-submit', {
      bubbles: true,
      cancelable: true,
      detail: payload,
    });
    const notCanceled = this.dispatchEvent(ev);
    if (!notCanceled || !this.action) {
      return { ok: true, detail: payload };
    }

    this._submitting = true;
    this._notifyState();
    try {
      const resp = await fetch(this.action, {
        method: this.method,
        headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
        body: this.method === 'GET' || this.method === 'HEAD' ? undefined : JSON.stringify(payload.values),
      });
      let body = {};
      try {
        body = await resp.json();
      } catch {
        body = {};
      }
      if (!resp.ok || body.ok === false) {
        this.setErrors({
          fieldErrors: body.fieldErrors || body.errors || {},
          formError: body.message || body.error || `Request failed (${resp.status})`,
        });
        this.dispatchEvent(new CustomEvent('form-error', { bubbles: true, detail: body }));
        return { ok: false, status: resp.status, body };
      }

      if (body.data && this.rowElement) {
        this.rowElement.setData(body.data, { markClean: true });
      } else if (this.rowElement) {
        this.rowElement.markClean();
      }
      this._hydrateControlsFromRow();
      this._refreshDirtyMarkers();
      if (body.message) this.setSuccess(body.message);
      this.dispatchEvent(new CustomEvent('form-success', { bubbles: true, detail: body }));
      return { ok: true, status: resp.status, body };
    } catch (err) {
      const message = err?.message || 'Network error';
      this.setErrors({ formError: message });
      this.dispatchEvent(new CustomEvent('form-error', { bubbles: true, detail: { message } }));
      return { ok: false, error: message };
    } finally {
      this._submitting = false;
      this._notifyState();
    }
  }

  _notifyState() {
    this.dispatchEvent(new CustomEvent('form-state', {
      bubbles: true,
      detail: {
        dirty: this.isDirty(),
        submitting: this._submitting,
        dirtyFields: this.dirtyFields(),
      },
    }));
  }
}

export function registerDataForm() {
  if (!customElements.get('data-form')) {
    customElements.define('data-form', DataFormElement);
  }
}
