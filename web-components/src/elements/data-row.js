import { extractRowRecord, computeDirtyFields, valuesEqual } from '../core/row-data.js';

/**
 * <data-row>: declarative business data carrier.
 * Appears directly in HTML inside <data-form> (single record) or <data-grid>
 * (repeated rows). Supports attributes (limit="1250000"), explicit null list
 * (data-null="notes"), child <data-field>, and programmatic JS objects.
 */
export class DataRowElement extends HTMLElement {
  constructor() {
    super();
    this._baseline = null;
    this._current = null;
    this._initialized = false;
    this._observing = false;
    const shadow = this.attachShadow({ mode: 'open' });
    const style = document.createElement('style');
    style.textContent = ':host { display: none !important; }';
    shadow.appendChild(style);
  }

  connectedCallback() {
    if (!this._initialized) {
      this._initFromDom();
    }
    this._startObserver();
  }

  disconnectedCallback() {
    if (this._mo) {
      this._mo.disconnect();
      this._mo = null;
    }
  }

  _initFromDom() {
    const rec = extractRowRecord(this);
    this._baseline = { ...rec };
    this._current = { ...rec };
    this._initialized = true;
  }

  _startObserver() {
    if (this._mo) return;
    this._mo = new MutationObserver(() => {
      if (this._internalMutation) return;
      // Sync attribute changes made directly on <data-row> in the DOM
      const fresh = extractRowRecord(this);
      this._current = fresh;
      this.dispatchEvent(new CustomEvent('row-change', {
        bubbles: true,
        detail: { row: this, dirtyFields: this.dirtyFields(), values: this.toObject() },
      }));
    });
    this._mo.observe(this, { attributes: true, childList: true, subtree: true, characterData: true });
  }

  _ensureInit() {
    if (!this._initialized) this._initFromDom();
  }

  /** Set full record programmatically (e.g. when hydrating from server JSON). */
  setData(record, { markClean = true } = {}) {
    this._current = { ...record };
    if (markClean) this._baseline = { ...record };
    this._initialized = true;
    this._syncAttributesFromCurrent();
    this.dispatchEvent(new CustomEvent('row-change', {
      bubbles: true,
      detail: { row: this, dirtyFields: this.dirtyFields(), values: this.toObject() },
    }));
  }

  /** Return a shallow copy of current field values. */
  toObject() {
    this._ensureInit();
    return { ...this._current };
  }

  getField(name) {
    this._ensureInit();
    return Object.prototype.hasOwnProperty.call(this._current, name) ? this._current[name] : undefined;
  }

  isNull(name) {
    return this.getField(name) === null;
  }

  setField(name, value) {
    this._ensureInit();
    const prev = this._current[name];
    if (valuesEqual(prev, value)) return false;
    this._current[name] = value;
    this._syncSingleAttr(name, value);
    this.dispatchEvent(new CustomEvent('row-change', {
      bubbles: true,
      detail: { row: this, field: name, value, dirtyFields: this.dirtyFields(), values: this.toObject() },
    }));
    return true;
  }

  setNull(name) {
    return this.setField(name, null);
  }

  dirtyFields() {
    this._ensureInit();
    return computeDirtyFields(this._baseline, this._current);
  }

  isDirty() {
    return this.dirtyFields().length > 0;
  }

  markClean() {
    this._ensureInit();
    this._baseline = { ...this._current };
    this.dispatchEvent(new CustomEvent('row-change', {
      bubbles: true,
      detail: { row: this, dirtyFields: [], values: this.toObject() },
    }));
  }

  revert() {
    this._ensureInit();
    this._current = { ...this._baseline };
    this._syncAttributesFromCurrent();
    this.dispatchEvent(new CustomEvent('row-change', {
      bubbles: true,
      detail: { row: this, dirtyFields: [], values: this.toObject() },
    }));
  }

  _syncSingleAttr(name, value) {
    if (!/^[a-zA-Z_][a-zA-Z0-9_-]*$/.test(name)) return;
    this._internalMutation = true;
    try {
      const nulls = new Set((this.getAttribute('data-null') || '').split(',').map((s) => s.trim()).filter(Boolean));
      if (value === null) {
        nulls.add(name);
        this.removeAttribute(name);
      } else if (value === undefined) {
        nulls.delete(name);
        this.removeAttribute(name);
      } else {
        nulls.delete(name);
        const str = String(value);
        if (!str.includes('\n')) {
          this.setAttribute(name, str);
        }
      }
      if (nulls.size > 0) {
        this.setAttribute('data-null', Array.from(nulls).join(','));
      } else {
        this.removeAttribute('data-null');
      }
    } finally {
      this._internalMutation = false;
    }
  }

  _syncAttributesFromCurrent() {
    for (const [k, v] of Object.entries(this._current)) {
      this._syncSingleAttr(k, v);
    }
  }
}

export function registerDataRow() {
  if (!customElements.get('data-row')) {
    customElements.define('data-row', DataRowElement);
  }
}
