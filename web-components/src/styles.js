/**
 * Shared dense 9-to-5 operator styling & CSS custom properties for Shadow DOM.
 * Consumers can override --bui-* custom properties on :root or any container
 * (e.g., to switch between classic light SSMS palette and dark mode).
 */

export const SHARED_VARS_CSS = `
:host {
  --bui-font-sans: system-ui, -apple-system, "Segoe UI", Roboto, Ubuntu, sans-serif;
  --bui-font-mono: ui-monospace, "Cascadia Mono", "Consolas", "Liberation Mono", monospace;
  --bui-font-size: 12.5px;
  --bui-font-size-sm: 11.5px;
  --bui-bg: #ffffff;
  --bui-bg-subtle: #f5f6f8;
  --bui-bg-header: #eceff4;
  --bui-bg-hover: #eef4fc;
  --bui-bg-selected: #cce4ff;
  --bui-bg-dirty: #fff8dc;
  --bui-bg-null: #f3f4f6;
  --bui-border: #cfd5df;
  --bui-border-strong: #9aa5b5;
  --bui-text: #1b1f24;
  --bui-text-muted: #5f6875;
  --bui-text-null: #808996;
  --bui-accent: #0067c0;
  --bui-accent-hover: #00549e;
  --bui-accent-text: #ffffff;
  --bui-dirty: #b45309;
  --bui-danger: #c62828;
  --bui-danger-bg: #fdecec;
  --bui-success: #1b7f3b;
  --bui-radius: 2px;
  --bui-focus-ring: 0 0 0 2px rgba(0, 103, 192, 0.25);
  box-sizing: border-box;
  font-family: var(--bui-font-sans);
  font-size: var(--bui-font-size);
  color: var(--bui-text);
}

*, *::before, *::after {
  box-sizing: border-box;
}
`;

export const FIELD_CONTROL_CSS = `
${SHARED_VARS_CSS}

:host {
  display: inline-flex;
  flex-direction: column;
  gap: 3px;
  min-width: 140px;
  vertical-align: top;
}

.field-label {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 6px;
  font-size: var(--bui-font-size-sm);
  font-weight: 600;
  color: var(--bui-text-muted);
  user-select: none;
}

.field-label:empty {
  display: none;
}

.dirty-badge {
  display: none;
  font-size: 10px;
  font-weight: 700;
  color: var(--bui-dirty);
  text-transform: uppercase;
  letter-spacing: 0.03em;
}

:host([data-dirty]) .dirty-badge {
  display: inline;
}

.input-wrap {
  display: flex;
  align-items: stretch;
  background: var(--bui-bg);
  border: 1px solid var(--bui-border);
  border-radius: var(--bui-radius);
  min-height: 26px;
  transition: border-color 80ms ease;
}

:host([data-dirty]) .input-wrap {
  background: var(--bui-bg-dirty);
  border-color: var(--bui-dirty);
}

:host([data-invalid]) .input-wrap {
  border-color: var(--bui-danger);
  background: var(--bui-danger-bg);
}

.input-wrap:focus-within {
  border-color: var(--bui-accent);
  box-shadow: var(--bui-focus-ring);
}

:host([readonly]) .input-wrap,
:host([disabled]) .input-wrap {
  background: var(--bui-bg-subtle);
  color: var(--bui-text-muted);
}

.prefix, .suffix {
  display: inline-flex;
  align-items: center;
  padding: 0 6px;
  background: var(--bui-bg-subtle);
  color: var(--bui-text-muted);
  font-size: var(--bui-font-size-sm);
  font-weight: 600;
  user-select: none;
}

.prefix {
  border-right: 1px solid var(--bui-border);
}

.suffix {
  border-left: 1px solid var(--bui-border);
}

input {
  flex: 1 1 auto;
  min-width: 0;
  width: 100%;
  border: 0;
  outline: 0;
  background: transparent;
  color: inherit;
  font-family: inherit;
  font-size: var(--bui-font-size);
  padding: 3px 7px;
  line-height: 1.3;
}

.error-msg {
  display: none;
  font-size: var(--bui-font-size-sm);
  color: var(--bui-danger);
  line-height: 1.25;
}

:host([data-invalid]) .error-msg {
  display: block;
}

.action-btn {
  border: 0;
  border-left: 1px solid var(--bui-border);
  background: var(--bui-bg-subtle);
  color: var(--bui-text-muted);
  padding: 0 6px;
  cursor: pointer;
  font-size: 11px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
}

.action-btn:hover:not(:disabled) {
  background: var(--bui-bg-hover);
  color: var(--bui-text);
}

.action-btn:disabled {
  cursor: default;
  opacity: 0.45;
}
`;

const SHEET_CACHE = new Map();

export function createShadow(host, css, html = '') {
  const root = host.attachShadow({ mode: 'open' });
  if (html) {
    root.innerHTML = html;
  }
  if (typeof CSSStyleSheet === 'function' && 'adoptedStyleSheets' in root) {
    let sheet = SHEET_CACHE.get(css);
    if (!sheet) {
      sheet = new CSSStyleSheet();
      sheet.replaceSync(css);
      SHEET_CACHE.set(css, sheet);
    }
    root.adoptedStyleSheets = [sheet];
  } else {
    const style = document.createElement('style');
    style.textContent = css;
    root.prepend(style);
  }
  return root;
}
