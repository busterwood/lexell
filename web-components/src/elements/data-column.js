/**
 * <data-column field="amount" label="Amount" type="money" currency="GBP" scale="2" width="140" sortable editable nullable>
 * Non-visual column schema descriptor inside <data-grid>.
 */
export class DataColumnElement extends HTMLElement {
  static get observedAttributes() {
    return ['field', 'label', 'type', 'currency', 'scale', 'width', 'align', 'sortable', 'editable', 'nullable'];
  }

  constructor() {
    super();
    const shadow = this.attachShadow({ mode: 'open' });
    const style = document.createElement('style');
    style.textContent = ':host { display: none !important; }';
    shadow.appendChild(style);
  }

  attributeChangedCallback() {
    this.dispatchEvent(new CustomEvent('column-change', { bubbles: true }));
  }

  toColumnSpec() {
    const field = this.getAttribute('field') || '';
    const type = (this.getAttribute('type') || 'text').toLowerCase();
    const numeric = type === 'int' || type === 'decimal' || type === 'money' || type === 'number';
    const align = this.getAttribute('align') || (numeric ? 'right' : type === 'bool' ? 'center' : 'left');
    const widthAttr = this.getAttribute('width');
    const width = widthAttr ? parseInt(widthAttr, 10) : null;
    return {
      field,
      label: this.getAttribute('label') || field,
      type,
      currency: this.getAttribute('currency') || '',
      scale: this.hasAttribute('scale') ? Number(this.getAttribute('scale')) : (type === 'money' ? 2 : null),
      width: Number.isFinite(width) && width > 24 ? width : null,
      align,
      sortable: this.getAttribute('sortable') !== 'false',
      editable: this.hasAttribute('editable'),
      nullable: this.getAttribute('nullable') !== 'false',
    };
  }
}

export function registerDataColumn() {
  if (!customElements.get('data-column')) {
    customElements.define('data-column', DataColumnElement);
  }
}
