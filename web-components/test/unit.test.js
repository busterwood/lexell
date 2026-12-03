import test from 'node:test';
import assert from 'node:assert/strict';

import {
  parseDecimal,
  compareDecimals,
  formatMoney,
  parseBusinessDate,
  isValidCalendarDate,
  addDaysIso,
  formatCellValue,
  compareCellValues,
  escapeDelimited,
} from '../src/core/format.js';
import { extractRowRecord, computeDirtyFields, valuesEqual } from '../src/core/row-data.js';

test('parseDecimal preserves exact precision and rejects silent rounding', () => {
  const big = parseDecimal('123456789012345678.90', { scale: 2 });
  assert.equal(big.ok, true);
  assert.equal(big.canonical, '123456789012345678.90');

  const negParen = parseDecimal('(£1,250.5)', { scale: 2 });
  assert.equal(negParen.ok, true);
  assert.equal(negParen.canonical, '-1250.50');

  const trailingZeros = parseDecimal('10.5000', { scale: 2 });
  assert.equal(trailingZeros.ok, true);
  assert.equal(trailingZeros.canonical, '10.50');

  const wouldRound = parseDecimal('10.555', { scale: 2 });
  assert.equal(wouldRound.ok, false);

  const negZero = parseDecimal('-0.00', { scale: 2 });
  assert.equal(negZero.ok, true);
  assert.equal(negZero.canonical, '0.00');

  const outOfRange = parseDecimal('500', { scale: 2, min: '0', max: '100' });
  assert.equal(outOfRange.ok, false);
});

test('compareDecimals compares huge and negative numbers exactly', () => {
  assert.equal(compareDecimals('1000000000000000000.01', '1000000000000000000.02'), -1);
  assert.equal(compareDecimals('10.50', '10.5'), 0);
  assert.equal(compareDecimals('-2.5', '-10'), 1);
  assert.equal(compareDecimals('9', '10'), -1);
});

test('formatMoney formats grouped currency strings', () => {
  assert.equal(formatMoney('1250000', { currency: 'GBP', scale: 2 }), '£1,250,000.00');
  assert.equal(formatMoney('-42.5', { currency: 'USD', scale: 2 }), '-$42.50');
  assert.equal(formatMoney('1000', { currency: '', scale: 2, grouping: false }), '1000.00');
  assert.equal(formatMoney(null, { currency: 'GBP', scale: 2 }), '');
});

test('parseBusinessDate handles ISO, compact, slash, today, and calendar checks', () => {
  assert.deepEqual(parseBusinessDate('2026-09-30'), { ok: true, iso: '2026-09-30' });
  assert.deepEqual(parseBusinessDate('20260930'), { ok: true, iso: '2026-09-30' });
  assert.deepEqual(parseBusinessDate('30/09/2026'), { ok: true, iso: '2026-09-30' });
  assert.deepEqual(parseBusinessDate('t', { today: '2026-12-03' }), { ok: true, iso: '2026-12-03' });

  assert.equal(parseBusinessDate('2026-02-29').ok, false);
  assert.equal(parseBusinessDate('2024-02-29').ok, true);
  assert.equal(parseBusinessDate('2026-04-31').ok, false);
  assert.equal(isValidCalendarDate(2026, 13, 1), false);

  assert.equal(parseBusinessDate('2026-01-01', { min: '2026-02-01' }).ok, false);
  assert.equal(addDaysIso('2024-02-28', 1), '2024-02-29');
  assert.equal(addDaysIso('2026-12-31', 1), '2027-01-01');
});

test('formatCellValue and compareCellValues handle types and NULL consistently', () => {
  assert.equal(formatCellValue(null, { type: 'money', currency: 'GBP' }), '');
  assert.equal(formatCellValue('750000', { type: 'money', currency: 'GBP', scale: 2 }), '£750,000.00');
  assert.equal(formatCellValue('12345', { type: 'int', grouping: true }), '12,345');

  const rows = [null, '100', '20', '3.5', null];
  rows.sort((a, b) => compareCellValues(a, b, 'decimal', 1));
  assert.deepEqual(rows, ['3.5', '20', '100', null, null]);

  rows.sort((a, b) => compareCellValues(a, b, 'decimal', -1));
  assert.deepEqual(rows, ['100', '20', '3.5', null, null]);
});

test('escapeDelimited handles CSV and TSV edge cases', () => {
  assert.equal(escapeDelimited('hello, "world"\nnext', ','), '"hello, ""world""\nnext"');
  assert.equal(escapeDelimited('a\tb\nc', '\t'), 'a b c');
  assert.equal(escapeDelimited(null, ','), '');
});

test('extractRowRecord and computeDirtyFields distinguish null vs empty string', () => {
  const mockEl = {
    attributes: [
      { name: 'class', value: 'ignored-dom-class' },
      { name: 'id', value: '42' },
      { name: 'limit', value: '1250000' },
      { name: 'data-null', value: 'notes' },
    ],
    getAttribute(n) {
      return n === 'data-null' ? 'notes' : null;
    },
    children: [
      {
        tagName: 'DATA-FIELD',
        getAttribute: (k) => (k === 'name' ? 'memo' : null),
        hasAttribute: () => false,
        textContent: 'line1\nline2',
      },
      {
        tagName: 'DATA-FIELD',
        getAttribute: (k) => (k === 'name' ? 'deleted_at' : null),
        hasAttribute: (k) => k === 'null',
        textContent: '',
      },
    ],
  };

  const rec = extractRowRecord(mockEl);
  assert.deepEqual(rec, {
    id: '42',
    limit: '1250000',
    notes: null,
    memo: 'line1\nline2',
    deleted_at: null,
  });

  assert.equal(valuesEqual(null, ''), false);
  assert.equal(valuesEqual(null, undefined), true);
  assert.deepEqual(computeDirtyFields({ a: '1', b: null }, { a: '1', b: '' }), ['b']);
});
