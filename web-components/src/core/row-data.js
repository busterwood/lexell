/**
 * Pure data-extraction and dirty-tracking utilities for <data-row> elements
 * and plain row records. Works with DOM elements or mock/plain descriptors.
 */

const RESERVED_ATTRS = new Set(['class', 'style', 'slot', 'part', 'tabindex', 'title', 'role', 'data-null']);

/**
 * Extract an object map of field -> value (with null for explicit nulls) from
 * a <data-row> element.
 * Supports:
 * - Attributes: <data-row limit="1250000" expiry="2026-09-30">
 * - Explicit null marker attribute: data-null="notes,approved_by"
 * - Child <data-field name="notes" null></data-field> or textContent for multi-line values
 */
export function extractRowRecord(el) {
  const record = {};
  if (!el) return record;

  if (el._data && typeof el._data === 'object') {
    for (const [k, v] of Object.entries(el._data)) {
      record[k] = v;
    }
    return record;
  }

  if (el.attributes) {
    for (const attr of Array.from(el.attributes)) {
      const name = attr.name;
      if (RESERVED_ATTRS.has(name) || name.startsWith('aria-') || name.startsWith('data-bui-')) {
        continue;
      }
      record[name] = attr.value;
    }
    const nullList = el.getAttribute('data-null');
    if (nullList) {
      for (const f of nullList.split(',')) {
        const key = f.trim();
        if (key) record[key] = null;
      }
    }
  }

  if (el.children) {
    for (const child of Array.from(el.children)) {
      if (child.tagName && child.tagName.toLowerCase() === 'data-field') {
        const name = child.getAttribute('name');
        if (!name) continue;
        if (child.hasAttribute('null')) {
          record[name] = null;
        } else {
          record[name] = child.textContent ?? '';
        }
      }
    }
  }

  return record;
}

/**
 * Compute changed fields comparing baseline object to current object.
 */
export function computeDirtyFields(baseline, current) {
  const dirty = [];
  const keys = new Set([...Object.keys(baseline || {}), ...Object.keys(current || {})]);
  for (const k of keys) {
    const a = Object.prototype.hasOwnProperty.call(baseline, k) ? baseline[k] : undefined;
    const b = Object.prototype.hasOwnProperty.call(current, k) ? current[k] : undefined;
    if (!valuesEqual(a, b)) dirty.push(k);
  }
  return dirty;
}

export function valuesEqual(a, b) {
  if (a === b) return true;
  if ((a === null || a === undefined) && (b === null || b === undefined)) return true;
  if (a === null || a === undefined || b === null || b === undefined) return false;
  return String(a) === String(b);
}
