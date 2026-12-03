import { SHARED_VARS_CSS, createShadow } from '../styles.js';

const SPLIT_CSS = `
${SHARED_VARS_CSS}

:host {
  display: grid;
  width: 100%;
  height: 100%;
  min-width: 0;
  min-height: 0;
}

.pane {
  min-width: 0;
  min-height: 0;
  overflow: auto;
}

.divider {
  background: var(--bui-border);
  position: relative;
  user-select: none;
  touch-action: none;
}

:host(:not([direction="vertical"])) .divider {
  cursor: col-resize;
  width: 4px;
}

:host([direction="vertical"]) .divider {
  cursor: row-resize;
  height: 4px;
}

.divider:hover,
.divider:focus-visible,
.divider.dragging {
  background: var(--bui-accent);
  outline: none;
}

:host([collapsed]) .divider,
:host([collapsed]) .secondary {
  display: none;
}
`;

/**
 * <split-pane direction="horizontal|vertical" size="260" min="120" max="700">
 *   <div slot="primary">Left / Top</div>
 *   <div slot="secondary">Right / Bottom</div>
 * </split-pane>
 */
export class SplitPaneElement extends HTMLElement {
  static get observedAttributes() {
    return ['direction', 'size', 'min', 'max', 'anchor', 'collapsed'];
  }

  constructor() {
    super();
    this._size = 260;
    const shadow = createShadow(this, SPLIT_CSS, `
      <div class="pane primary"><slot name="primary"></slot></div>
      <div class="divider" role="separator" tabindex="0"></div>
      <div class="pane secondary"><slot name="secondary"></slot><slot></slot></div>
    `);
    this._divider = shadow.querySelector('.divider');
    this._primarySlot = shadow.querySelector('slot[name="primary"]');

    this._divider.addEventListener('pointerdown', (e) => this._startDrag(e));
    this._divider.addEventListener('keydown', (e) => {
      const vertical = this.direction === 'vertical';
      const sec = this.anchor === 'secondary';
      const step = e.shiftKey ? 40 : 12;
      if ((!vertical && e.key === 'ArrowLeft') || (vertical && e.key === 'ArrowUp')) {
        e.preventDefault();
        this.size = sec ? this._size + step : this._size - step;
      } else if ((!vertical && e.key === 'ArrowRight') || (vertical && e.key === 'ArrowDown')) {
        e.preventDefault();
        this.size = sec ? this._size - step : this._size + step;
      }
    });
  }

  connectedCallback() {
    if (this.hasAttribute('size')) {
      const n = parseInt(this.getAttribute('size'), 10);
      if (Number.isFinite(n)) this._size = n;
    }
    this._assignImplicitSlots();
    this._applyLayout();
  }

  attributeChangedCallback(name, oldVal, newVal) {
    if (oldVal === newVal) return;
    if (name === 'size') {
      const n = parseInt(newVal, 10);
      if (Number.isFinite(n)) this._size = n;
    }
    this._applyLayout();
  }

  get direction() {
    return this.getAttribute('direction') === 'vertical' ? 'vertical' : 'horizontal';
  }

  get anchor() {
    return this.getAttribute('anchor') === 'secondary' ? 'secondary' : 'primary';
  }

  get collapsed() {
    return this.hasAttribute('collapsed');
  }

  set collapsed(v) {
    this.toggleAttribute('collapsed', Boolean(v));
  }

  get minSize() {
    const n = parseInt(this.getAttribute('min') || '100', 10);
    return Number.isFinite(n) ? n : 100;
  }

  get maxSize() {
    const n = parseInt(this.getAttribute('max') || '1200', 10);
    return Number.isFinite(n) ? n : 1200;
  }

  get size() {
    return this._size;
  }

  set size(v) {
    const clamped = Math.max(this.minSize, Math.min(this.maxSize, Math.round(v)));
    this._size = clamped;
    this._applyLayout();
    this.dispatchEvent(new CustomEvent('split-resize', { bubbles: true, detail: { size: clamped } }));
  }

  _assignImplicitSlots() {
    const kids = Array.from(this.children);
    if (kids.length >= 2 && !kids[0].hasAttribute('slot') && !kids[1].hasAttribute('slot')) {
      kids[0].setAttribute('slot', 'primary');
      kids[1].setAttribute('slot', 'secondary');
    }
  }

  _applyLayout() {
    const clamped = Math.max(this.minSize, Math.min(this.maxSize, this._size));
    this._size = clamped;
    if (this.collapsed) {
      this.style.gridTemplateColumns = '1fr';
      this.style.gridTemplateRows = '1fr';
      return;
    }
    const sec = this.anchor === 'secondary';
    if (this.direction === 'vertical') {
      this.style.gridTemplateRows = sec ? `1fr 4px ${clamped}px` : `${clamped}px 4px 1fr`;
      this.style.gridTemplateColumns = '1fr';
      this._divider.setAttribute('aria-orientation', 'horizontal');
    } else {
      this.style.gridTemplateColumns = sec ? `1fr 4px ${clamped}px` : `${clamped}px 4px 1fr`;
      this.style.gridTemplateRows = '1fr';
      this._divider.setAttribute('aria-orientation', 'vertical');
    }
  }

  _startDrag(e) {
    e.preventDefault();
    const vertical = this.direction === 'vertical';
    const sec = this.anchor === 'secondary';
    const startPos = vertical ? e.clientY : e.clientX;
    const startSize = this._size;
    this._divider.classList.add('dragging');
    this._divider.setPointerCapture?.(e.pointerId);

    const onMove = (ev) => {
      const cur = vertical ? ev.clientY : ev.clientX;
      const delta = cur - startPos;
      this.size = sec ? startSize - delta : startSize + delta;
    };
    const onUp = () => {
      this._divider.classList.remove('dragging');
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', onUp);
    };
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp);
  }
}

export function registerSplitPane() {
  if (!customElements.get('split-pane')) {
    customElements.define('split-pane', SplitPaneElement);
  }
}
