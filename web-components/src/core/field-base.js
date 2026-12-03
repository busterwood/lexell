/**
 * Shared base class for form-associated business field controls:
 * <money-input>, <business-date>, <controlled-lookup>.
 * Handles ElementInternals, label/dirty/error DOM state, and field-change events.
 */
export class BusinessFieldBase extends HTMLElement {
  static formAssociated = true;

  static get observedAttributes() {
    return ['field', 'name', 'label', 'value', 'required', 'readonly', 'disabled', 'placeholder'];
  }

  constructor() {
    super();
    this._internals = typeof this.attachInternals === 'function' ? this.attachInternals() : null;
    this._value = null;
    this._serverError = '';
    this._clientError = '';
  }

  get fieldName() {
    return this.getAttribute('field') || this.getAttribute('name') || '';
  }

  get value() {
    return this._value;
  }

  set value(v) {
    this._setValueInternal(v, { fromUser: false });
  }

  get readonly() {
    return this.hasAttribute('readonly');
  }

  set readonly(flag) {
    this.toggleAttribute('readonly', Boolean(flag));
  }

  get disabled() {
    return this.hasAttribute('disabled');
  }

  set disabled(flag) {
    this.toggleAttribute('disabled', Boolean(flag));
  }

  get required() {
    return this.hasAttribute('required');
  }

  set required(flag) {
    this.toggleAttribute('required', Boolean(flag));
  }

  get valid() {
    return !this._clientError && !this._serverError;
  }

  setDirty(flag) {
    this.toggleAttribute('data-dirty', Boolean(flag));
  }

  setError(msg) {
    this._serverError = msg ? String(msg) : '';
    this._renderError();
  }

  clearError() {
    this._serverError = '';
    this._clientError = '';
    this._renderError();
  }

  _setClientError(msg) {
    this._clientError = msg ? String(msg) : '';
    this._renderError();
  }

  _renderError() {
    const msg = this._serverError || this._clientError;
    this.toggleAttribute('data-invalid', Boolean(msg));
    if (this._errorEl) {
      this._errorEl.textContent = msg;
    }
    if (this._internals && typeof this._internals.setValidity === 'function') {
      if (msg) {
        this._internals.setValidity({ customError: true }, msg, this._focusTarget || undefined);
      } else {
        this._internals.setValidity({});
      }
    }
  }

  _syncFormValue(val) {
    if (this._internals && typeof this._internals.setFormValue === 'function') {
      this._internals.setFormValue(val === null || val === undefined ? null : String(val));
    }
  }

  _emitFieldChange(value, valid = true) {
    this.dispatchEvent(new CustomEvent('field-change', {
      bubbles: true,
      detail: {
        field: this.fieldName,
        value,
        valid,
        control: this,
      },
    }));
  }

  _syncLabelAndState() {
    if (this._labelEl) {
      const label = this.getAttribute('label') || '';
      this._labelTextEl.textContent = label;
    }
    if (this._inputEl) {
      this._inputEl.readOnly = this.readonly;
      this._inputEl.disabled = this.disabled;
      if (this.hasAttribute('placeholder')) {
        this._inputEl.placeholder = this.getAttribute('placeholder') || '';
      }
    }
  }

  formResetCallback() {
    const initial = this.hasAttribute('value') ? this.getAttribute('value') : null;
    this._setValueInternal(initial, { fromUser: false });
    this.clearError();
  }
}
