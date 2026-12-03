/**
 * Pure formatting, parsing, and validation helpers for business values.
 * Zero DOM dependencies so every function is unit-tested directly in Node and
 * shared identically by all Web Components.
 */

const CURRENCY_SYMBOLS = {
  GBP: '£',
  USD: '$',
  EUR: '€',
  JPY: '¥',
  CHF: 'CHF ',
  CAD: 'CA$',
  AUD: 'A$',
};

/**
 * Parse a decimal string cleanly without IEEE-754 float precision loss.
 * Accepts optional sign, integer/fraction digits, optional commas, and
 * accounting parentheses like "(123.45)".
 * Returns { ok: true, canonical, neg, intPart, fracPart } or { ok: false, error }.
 */
export function parseDecimal(raw, opts = {}) {
  const { scale = null, allowNegative = true, min = null, max = null } = opts;
  if (raw === null || raw === undefined) {
    return { ok: false, error: 'Value is required' };
  }
  let s = String(raw).trim();
  if (s === '') {
    return { ok: false, error: 'Value is empty' };
  }

  // Strip optional accounting parentheses: (1,234.50) -> -1234.50
  let parenNeg = false;
  if (s.startsWith('(') && s.endsWith(')')) {
    parenNeg = true;
    s = s.slice(1, -1).trim();
  }

  // Strip common currency prefixes/symbols and thousands commas/spaces
  s = s.replace(/^[£$€¥]\s*/, '').replace(/^(GBP|USD|EUR|JPY|CHF|CAD|AUD)\s+/i, '');
  s = s.replace(/[\s,_]/g, '');

  let neg = parenNeg;
  if (s.startsWith('-')) {
    neg = !neg;
    s = s.slice(1);
  } else if (s.startsWith('+')) {
    s = s.slice(1);
  }

  if (!/^\d*(\.\d*)?$/.test(s) || s === '' || s === '.') {
    return { ok: false, error: 'Enter a valid decimal number' };
  }

  const dot = s.indexOf('.');
  let intPart = dot >= 0 ? s.slice(0, dot) : s;
  let fracPart = dot >= 0 ? s.slice(dot + 1) : '';
  intPart = intPart.replace(/^0+(?=\d)/, '') || '0';

  if (scale !== null && fracPart.length > scale) {
    // Reject extra non-zero digits rather than silently rounding money.
    const extra = fracPart.slice(scale);
    if (/[^0]/.test(extra)) {
      return { ok: false, error: `At most ${scale} decimal places allowed` };
    }
    fracPart = fracPart.slice(0, scale);
  }

  const isZero = intPart === '0' && /^0*$/.test(fracPart);
  if (isZero) neg = false;

  if (!allowNegative && neg) {
    return { ok: false, error: 'Negative values are not allowed' };
  }

  if (scale !== null) {
    fracPart = fracPart.padEnd(scale, '0');
  }

  const canonical = (neg ? '-' : '') + intPart + (fracPart.length > 0 ? '.' + fracPart : '');

  if (min !== null && compareDecimals(canonical, String(min)) < 0) {
    return { ok: false, error: `Must be at least ${min}` };
  }
  if (max !== null && compareDecimals(canonical, String(max)) > 0) {
    return { ok: false, error: `Must be at most ${max}` };
  }

  return { ok: true, canonical, neg, intPart, fracPart };
}

/**
 * Compare two decimal strings exactly (no float conversion).
 * Returns -1, 0, or 1. Non-numeric inputs fall back to lexicographical compare.
 */
export function compareDecimals(a, b) {
  const pa = parseDecimalRaw(a);
  const pb = parseDecimalRaw(b);
  if (!pa || !pb) return String(a).localeCompare(String(b));
  if (pa.neg !== pb.neg) return pa.neg ? -1 : 1;
  const cmp = compareUnsignedParts(pa, pb);
  return pa.neg ? -cmp : cmp;
}

function parseDecimalRaw(raw) {
  if (raw === null || raw === undefined) return null;
  let s = String(raw).trim();
  if (!/^[+-]?(\d+\.?\d*|\.\d+)$/.test(s)) return null;
  let neg = false;
  if (s.startsWith('-')) {
    neg = true;
    s = s.slice(1);
  } else if (s.startsWith('+')) {
    s = s.slice(1);
  }
  const dot = s.indexOf('.');
  let intPart = (dot >= 0 ? s.slice(0, dot) : s).replace(/^0+(?=\d)/, '') || '0';
  let fracPart = (dot >= 0 ? s.slice(dot + 1) : '').replace(/0+$/, '');
  if (intPart === '0' && fracPart === '') neg = false;
  return { neg, intPart, fracPart };
}

function compareUnsignedParts(a, b) {
  if (a.intPart.length !== b.intPart.length) {
    return a.intPart.length < b.intPart.length ? -1 : 1;
  }
  if (a.intPart !== b.intPart) {
    return a.intPart < b.intPart ? -1 : 1;
  }
  const maxLen = Math.max(a.fracPart.length, b.fracPart.length);
  const fa = a.fracPart.padEnd(maxLen, '0');
  const fb = b.fracPart.padEnd(maxLen, '0');
  if (fa === fb) return 0;
  return fa < fb ? -1 : 1;
}

/**
 * Format a canonical decimal string with grouping commas and optional currency.
 */
export function formatMoney(raw, opts = {}) {
  const { currency = '', scale = 2, grouping = true } = opts;
  if (raw === null || raw === undefined || String(raw).trim() === '') return '';
  const parsed = parseDecimal(raw, { scale });
  if (!parsed.ok) return String(raw);
  const groupedInt = grouping
    ? parsed.intPart.replace(/\B(?=(\d{3})+(?!\d))/g, ',')
    : parsed.intPart;
  const numStr = groupedInt + (parsed.fracPart.length > 0 ? '.' + parsed.fracPart : '');
  const code = String(currency || '').trim().toUpperCase();
  const prefix = code ? (CURRENCY_SYMBOLS[code] ?? `${code} `) : '';
  return (parsed.neg ? '-' : '') + prefix + numStr;
}

/**
 * Parse and validate an ISO or common business date string.
 * Supports:
 * - YYYY-MM-DD
 * - YYYYMMDD (compact operator entry)
 * - DD/MM/YYYY (slash entry when day <= 31)
 * - "t" / "today" (when todayIso is provided or computed from local Date)
 * Returns { ok: true, iso: "YYYY-MM-DD" } or { ok: false, error }.
 */
export function parseBusinessDate(raw, opts = {}) {
  const { min = null, max = null, today = null } = opts;
  if (raw === null || raw === undefined) {
    return { ok: false, error: 'Date is required' };
  }
  const s = String(raw).trim();
  if (s === '') return { ok: false, error: 'Date is empty' };

  let year;
  let month;
  let day;

  const low = s.toLowerCase();
  if (low === 't' || low === 'today') {
    const isoToday = today || localTodayIso();
    return parseBusinessDate(isoToday, { min, max, today: isoToday });
  }

  let m = /^(\d{4})-(\d{1,2})-(\d{1,2})$/.exec(s);
  if (m) {
    year = Number(m[1]);
    month = Number(m[2]);
    day = Number(m[3]);
  } else if ((m = /^(\d{4})(\d{2})(\d{2})$/.exec(s))) {
    year = Number(m[1]);
    month = Number(m[2]);
    day = Number(m[3]);
  } else if ((m = /^(\d{1,2})\/(\d{1,2})\/(\d{4})$/.exec(s))) {
    day = Number(m[1]);
    month = Number(m[2]);
    year = Number(m[3]);
  } else {
    return { ok: false, error: 'Use YYYY-MM-DD (or YYYYMMDD)' };
  }

  if (!isValidCalendarDate(year, month, day)) {
    return { ok: false, error: 'Not a valid calendar date' };
  }

  const iso = `${String(year).padStart(4, '0')}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
  if (min && iso < min) {
    return { ok: false, error: `Date must be on or after ${min}` };
  }
  if (max && iso > max) {
    return { ok: false, error: `Date must be on or before ${max}` };
  }

  return { ok: true, iso };
}

export function isValidCalendarDate(year, month, day) {
  if (!Number.isInteger(year) || !Number.isInteger(month) || !Number.isInteger(day)) return false;
  if (year < 1 || year > 9999 || month < 1 || month > 12 || day < 1) return false;
  const d = new Date(Date.UTC(year, month - 1, day));
  return d.getUTCFullYear() === year && d.getUTCMonth() === month - 1 && d.getUTCDate() === day;
}

export function addDaysIso(iso, deltaDays) {
  const p = parseBusinessDate(iso);
  if (!p.ok) return null;
  const [y, m, d] = p.iso.split('-').map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d + deltaDays));
  return `${String(dt.getUTCFullYear()).padStart(4, '0')}-${String(dt.getUTCMonth() + 1).padStart(2, '0')}-${String(dt.getUTCDate()).padStart(2, '0')}`;
}

export function localTodayIso() {
  const now = new Date();
  return `${String(now.getFullYear()).padStart(4, '0')}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`;
}

/**
 * Format a cell value for grid display according to its column type.
 */
export function formatCellValue(value, col = {}) {
  if (value === null || value === undefined) return '';
  const type = (col.type || 'text').toLowerCase();
  if (type === 'money') {
    return formatMoney(value, {
      currency: col.currency || '',
      scale: col.scale !== undefined ? Number(col.scale) : 2,
      grouping: col.grouping !== false,
    });
  }
  if (type === 'decimal') {
    const scale = col.scale !== undefined ? Number(col.scale) : null;
    return formatMoney(value, { currency: '', scale, grouping: col.grouping !== false });
  }
  if (type === 'int') {
    const s = String(value).trim();
    if (/^-?\d+$/.test(s) && col.grouping === true) {
      return s.replace(/\B(?=(\d{3})+(?!\d))/g, ',');
    }
    return s;
  }
  if (type === 'bool') {
    if (value === true || value === 'true' || value === '1' || value === 1) return 'true';
    if (value === false || value === 'false' || value === '0' || value === 0) return 'false';
  }
  return String(value);
}

/**
 * Compare two grid cell values according to column type, putting NULLs
 * consistently at the end (or beginning when nullsFirst=true).
 */
export function compareCellValues(a, b, type = 'text', dir = 1) {
  const aNull = a === null || a === undefined;
  const bNull = b === null || b === undefined;
  if (aNull && bNull) return 0;
  if (aNull) return 1;
  if (bNull) return -1;

  const t = String(type || 'text').toLowerCase();
  let cmp = 0;
  if (t === 'int' || t === 'decimal' || t === 'money' || t === 'number') {
    cmp = compareDecimals(a, b);
  } else if (t === 'bool') {
    const ba = a === true || a === 'true' || a === '1' || a === 1 ? 1 : 0;
    const bb = b === true || b === 'true' || b === '1' || b === 1 ? 1 : 0;
    cmp = ba - bb;
  } else if (t === 'date' || t === 'datetime') {
    const sa = String(a);
    const sb = String(b);
    cmp = sa < sb ? -1 : sa > sb ? 1 : 0;
  } else {
    cmp = String(a).localeCompare(String(b), undefined, { numeric: true, sensitivity: 'base' });
  }
  return cmp * dir;
}

/**
 * Escape a field for CSV / TSV output.
 */
export function escapeDelimited(val, sep = ',') {
  if (val === null || val === undefined) return '';
  const s = String(val);
  if (sep === '\t') {
    return s.replace(/[\t\r\n]/g, ' ');
  }
  if (s.includes(sep) || s.includes('"') || s.includes('\n') || s.includes('\r')) {
    return '"' + s.replace(/"/g, '""') + '"';
  }
  return s;
}
