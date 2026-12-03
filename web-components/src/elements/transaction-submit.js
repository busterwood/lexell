import { SHARED_VARS_CSS, createShadow } from '../styles.js';

const SUBMIT_CSS = `
${SHARED_VARS_CSS}

:host {
  display: inline-flex;
  align-items: center;
  gap: 6px;
}

button {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: 6px;
  padding: 5px 12px;
  min-height: 28px;
  border-radius: var(--bui-radius);
  border: 1px solid var(--bui-accent);
  background: var(--bui-accent);
  color: var(--bui-accent-text);
  font-family: inherit;
  font-size: var(--bui-font-size);
  font-weight: 600;
  cursor: pointer;
  transition: background 80ms ease, opacity 80ms ease;
}

button:hover:not(:disabled) {
  background: var(--bui-accent-hover);
}

button:focus-visible {
  outline: none;
  box-shadow: var(--bui-focus-ring);
}

button:disabled {
  opacity: 0.48;
  cursor: default;
}

:host([variant="danger"]) button {
  background: var(--bui-danger);
  border-color: var(--bui-danger);
}

.spinner {
  display: none;
  width: 11px;
  height: 11px;
  border: 2px solid rgba(255, 255, 255, 0.35);
  border-top-color: #ffffff;
  border-radius: 50%;
  animation: bui-spin 0.7s linear infinite;
}

:host([data-busy]) .spinner {
  display: inline-block;
}

.confirm-note {
  display: none;
  font-size: var(--bui-font-size-sm);
  color: var(--bui-dirty);
  font-weight: 600;
}

:host([data-confirming]) .confirm-note {
  display: inline;
}

@keyframes bui-spin {
  to { transform: rotate(360deg); }
}
`;

/**
 * <transaction-submit always-enabled confirm="Confirm amendment?">Amend order</transaction-submit>
 * Coordinates with enclosing <data-form> (or <data-grid>, or target="id").
 * Automatically disables when the target is clean (unless always-enabled),
 * disables while a transaction is in-flight, and optionally requires two-click confirm.
 */
export class TransactionSubmitElement extends HTMLElement {
  static get observedAttributes() {
    return ['disabled', 'always-enabled', 'confirm', 'for'];
  }

  constructor() {
    super();
    this._confirming = false;
    this._confirmTimer = null;
    const shadow = createShadow(this, SUBMIT_CSS, `
      <button type="button">
        <span class="spinner" aria-hidden="true"></span>
        <slot>Submit</slot>
      </button>
      <span class="confirm-note">Click again to confirm</span>
    `);
    this._btn = shadow.querySelector('button');
    this._confirmNote = shadow.querySelector('.confirm-note');

    this._onTargetState = () => this._syncDisabled();
    this._btn.addEventListener('click', () => this._handleClick());
  }

  connectedCallback() {
    this._attachTarget();
    this._syncDisabled();
  }

  disconnectedCallback() {
    this._detachTarget();
    clearTimeout(this._confirmTimer);
  }

  attributeChangedCallback() {
    if (this.hasAttribute('for')) {
      this._attachTarget();
    }
    this._syncDisabled();
  }

  get disabled() {
    return this._btn ? this._btn.disabled : this.hasAttribute('disabled');
  }

  set disabled(flag) {
    this.toggleAttribute('disabled', Boolean(flag));
    this._syncDisabled();
  }

  _resolveTarget() {
    const forId = this.getAttribute('for');
    if (forId) return document.getElementById(forId);
    return this.closest('data-form') || this.closest('data-grid');
  }

  _attachTarget() {
    const next = this._resolveTarget();
    if (next === this._target) return;
    this._detachTarget();
    this._target = next;
    if (this._target) {
      this._target.addEventListener('form-state', this._onTargetState);
      this._target.addEventListener('grid-change', this._onTargetState);
    }
  }

  _detachTarget() {
    if (this._target) {
      this._target.removeEventListener('form-state', this._onTargetState);
      this._target.removeEventListener('grid-change', this._onTargetState);
      this._target = null;
    }
  }

  _syncDisabled() {
    if (!this._btn) return;
    if (this.hasAttribute('disabled')) {
      this._btn.disabled = true;
      this.removeAttribute('data-busy');
      return;
    }
    const target = this._target || this._resolveTarget();
    const busy = Boolean(target && target.submitting);
    this.toggleAttribute('data-busy', busy);
    if (busy) {
      this._btn.disabled = true;
      return;
    }
    const always = this.hasAttribute('always-enabled');
    if (!always && target && typeof target.isDirty === 'function') {
      this._btn.disabled = !target.isDirty();
    } else {
      this._btn.disabled = false;
    }
  }

  async _handleClick() {
    if (this.disabled) return;
    const confirmMsg = this.getAttribute('confirm');
    if (confirmMsg && !this._confirming) {
      this._confirming = true;
      this.setAttribute('data-confirming', '');
      this._confirmNote.textContent = confirmMsg;
      clearTimeout(this._confirmTimer);
      this._confirmTimer = setTimeout(() => this._resetConfirm(), 4000);
      return;
    }
    this._resetConfirm();

    const target = this._target || this._resolveTarget();
    if (target && typeof target.submit === 'function') {
      await target.submit();
    } else if (target && typeof target.commit === 'function') {
      await target.commit();
    } else {
      this.dispatchEvent(new CustomEvent('transaction-trigger', { bubbles: true }));
    }
    this._syncDisabled();
  }

  _resetConfirm() {
    this._confirming = false;
    this.removeAttribute('data-confirming');
    clearTimeout(this._confirmTimer);
  }
}

export function registerTransactionSubmit() {
  if (!customElements.get('transaction-submit')) {
    customElements.define('transaction-submit', TransactionSubmitElement);
  }
}
