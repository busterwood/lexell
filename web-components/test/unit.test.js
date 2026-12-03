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
import { parseExecutionPlan } from '../src/core/plan-parser.js';
import {
  normalizeChatCompletionsUrl,
  extractSqlBlocks,
  buildSqlContextSystemPrompt,
} from '../src/core/ai-client.js';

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

test('parseExecutionPlan parses SQL Server Showplan XML with MissingIndexes and RunTimeInformation', () => {
  const xml = `<?xml version="1.0" encoding="utf-16"?>
  <ShowPlanXML xmlns="http://schemas.microsoft.com/sqlserver/2004/07/showplan">
    <BatchSequence><Batch><Statements>
      <StmtSimple StatementText="SELECT id, customer FROM dbo.orders WHERE amount &gt; 100" StatementType="SELECT" StatementSubTreeCost="0.045" StatementEstRows="25" StatementOptmLevel="FULL">
        <QueryPlan DegreeOfParallelism="1" MemoryGrant="1024">
          <MissingIndexes>
            <MissingIndexGroup Impact="84.5">
              <MissingIndex Database="[appdb]" Schema="[dbo]" Table="[orders]">
                <ColumnGroup Usage="INEQUALITY"><Column Name="amount" /></ColumnGroup>
                <ColumnGroup Usage="INCLUDE"><Column Name="customer" /></ColumnGroup>
              </MissingIndex>
            </MissingIndexGroup>
          </MissingIndexes>
          <RelOp NodeId="0" PhysicalOp="Filter" LogicalOp="Filter" EstimateRows="25" EstimateCPU="0.001" EstimateIO="0" EstimatedTotalSubtreeCost="0.045">
            <Filter>
              <Predicate><ScalarOperator ScalarString="[dbo].[orders].[amount]&gt;(100)" /></Predicate>
              <RelOp NodeId="1" PhysicalOp="Clustered Index Scan" LogicalOp="Clustered Index Scan" EstimateRows="1000" EstimateCPU="0.01" EstimateIO="0.034" EstimatedTotalSubtreeCost="0.044">
                <RunTimeInformation>
                  <RunTimeCountersPerThread Thread="0" ActualRows="12" ActualExecutions="1" ActualElapsedms="3" ActualLogicalReads="18" />
                </RunTimeInformation>
                <IndexScan Ordered="0">
                  <Object Database="[appdb]" Schema="[dbo]" Table="[orders]" Index="[PK_orders]" />
                </IndexScan>
              </RelOp>
            </Filter>
          </RelOp>
        </QueryPlan>
      </StmtSimple>
    </Statements></Batch></Statements>
    </ShowPlanXML>`.replace('</Statements>\n    </ShowPlanXML>', '</BatchSequence></ShowPlanXML>');

  const parsed = parseExecutionPlan(xml, 'xml');
  assert.equal(parsed.dialect, 'sqlserver');
  assert.equal(parsed.statements.length, 1);
  const st = parsed.statements[0];
  assert.equal(st.flat.length, 3); // StmtSimple -> Filter -> Clustered Index Scan
  assert.equal(st.missingIndexes.length, 1);
  assert.equal(st.missingIndexes[0].impact, 84.5);
  assert.match(st.missingIndexes[0].ddl, /CREATE NONCLUSTERED INDEX .* ON \[appdb\]\.\[dbo\]\.\[orders\] \(\[amount\]\) INCLUDE \(\[customer\]\);/);
  const scan = st.flat[2];
  assert.equal(scan.name, 'Clustered Index Scan');
  assert.equal(scan.objectName, '[dbo].[orders] ([PK_orders])');
  assert.equal(scan.actualRows, 12);
  assert.equal(scan.actualTimeMs, 3);
  assert.ok(scan.costPct > 90);
});

test('parseExecutionPlan parses PostgreSQL EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)', () => {
  const pgJson = JSON.stringify([{
    Plan: {
      'Node Type': 'Hash Join',
      'Join Type': 'Inner',
      'Startup Cost': 12.5,
      'Total Cost': 42.5,
      'Plan Rows': 10,
      'Plan Width': 64,
      'Actual Startup Time': 0.2,
      'Actual Total Time': 1.8,
      'Actual Rows': 2000,
      'Actual Loops': 1,
      'Hash Cond': '(o.customer_id = c.id)',
      'Shared Hit Blocks': 45,
      'Shared Read Blocks': 2,
      Plans: [
        {
          'Node Type': 'Seq Scan',
          'Relation Name': 'orders',
          Schema: 'public',
          'Startup Cost': 0,
          'Total Cost': 22.0,
          'Plan Rows': 1000,
          'Plan Width': 40,
          'Actual Total Time': 0.9,
          'Actual Rows': 1000,
          'Actual Loops': 1,
          Filter: '(amount > 0)',
        },
        {
          'Node Type': 'Hash',
          'Startup Cost': 10.0,
          'Total Cost': 10.0,
          'Plan Rows': 50,
          'Plan Width': 24,
          'Actual Total Time': 0.3,
          'Actual Rows': 50,
          'Actual Loops': 1,
        },
      ],
    },
    'Planning Time': 0.145,
    'Execution Time': 2.05,
  }]);

  const parsed = parseExecutionPlan(pgJson, 'json');
  assert.equal(parsed.dialect, 'postgres');
  assert.equal(parsed.format, 'json');
  assert.equal(parsed.statements.length, 1);
  const st = parsed.statements[0];
  assert.equal(st.planningMs, 0.145);
  assert.equal(st.executionMs, 2.05);
  assert.equal(st.flat.length, 3);
  assert.equal(st.flat[0].name, 'Hash Join');
  assert.match(st.flat[0].warnings.join(' '), /Cardinality skew/);
  assert.equal(st.flat[1].objectName, 'public.orders');
  assert.equal(st.flat[1].predicates[0], 'Filter: (amount > 0)');
});

test('parseExecutionPlan parses Oracle DBMS_XPLAN text table and predicates', () => {
  const ora = `Plan hash value: 3829104512

---------------------------------------------------------------------------
| Id  | Operation          | Name   | Rows  | Bytes | Cost (%CPU)| Time     |
---------------------------------------------------------------------------
|   0 | SELECT STATEMENT   |        |     2 |    58 |     4   (0)| 00:00:01 |
|   1 |  SORT ORDER BY     |        |     2 |    58 |     4   (0)| 00:00:01 |
|*  2 |   TABLE ACCESS FULL| ORDERS |     2 |    58 |     3   (0)| 00:00:01 |
---------------------------------------------------------------------------

Predicate Information (identified by operation id):
---------------------------------------------------

   2 - filter("AMOUNT">100)

Note
-----
   - dynamic statistics used: dynamic sampling`;

  const parsed = parseExecutionPlan(ora, 'text');
  assert.equal(parsed.dialect, 'oracle');
  assert.equal(parsed.statements.length, 1);
  const st = parsed.statements[0];
  assert.equal(st.flat.length, 3);
  assert.equal(st.roots[0].children[0].children[0].name, 'TABLE ACCESS FULL');
  assert.equal(st.roots[0].children[0].children[0].objectName, 'ORDERS');
  assert.deepEqual(st.roots[0].children[0].children[0].predicates, ['filter("AMOUNT">100)']);
  assert.deepEqual(st.notes, ['dynamic statistics used: dynamic sampling']);
});

test('AI chat URL normalization, SQL block extraction, and context prompt builder work cleanly', () => {
  assert.equal(normalizeChatCompletionsUrl('https://api.openai.com/v1'), 'https://api.openai.com/v1/chat/completions');
  assert.equal(normalizeChatCompletionsUrl('https://api.openai.com'), 'https://api.openai.com/v1/chat/completions');
  assert.equal(normalizeChatCompletionsUrl('https://generativelanguage.googleapis.com/v1beta/openai'), 'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions');
  assert.equal(normalizeChatCompletionsUrl('http://localhost:11434/v1/chat/completions'), 'http://localhost:11434/v1/chat/completions');
  assert.equal(normalizeChatCompletionsUrl('https://my.azure.com/openai/deployments/gpt4?api-version=2024-06-01'), 'https://my.azure.com/openai/deployments/gpt4/chat/completions?api-version=2024-06-01');

  const reply = 'Consider adding an index:\n```sql\nCREATE INDEX ix_orders_cust ON orders(customer);\n```\nOr query:\n```pgsql\nSELECT id FROM orders;\n```';
  assert.deepEqual(extractSqlBlocks(reply), [
    'CREATE INDEX ix_orders_cust ON orders(customer);',
    'SELECT id FROM orders;',
  ]);

  const sys = buildSqlContextSystemPrompt({
    dialect: 'postgres',
    database: 'appdb',
    env: 'production',
    readOnly: true,
    sql: 'SELECT * FROM orders WHERE customer = \'Acme\';',
    lastResult: {
      ok: false,
      elapsedMs: 14,
      messages: [{ kind: 'error', line: 1, text: 'permission denied' }],
    },
    lastPlan: {
      ok: true,
      format: 'json',
      plan: '[{"Plan":{"Node Type":"Seq Scan"}}]',
    },
    planSummary: { operatorCount: 1, totalCost: 22.5, missingIndexCount: 0 },
  });
  assert.match(sys, /Dialect: postgres \| Database: appdb \| Environment: production \| Connection Policy: Read-Only/);
  assert.match(sys, /SELECT \* FROM orders/);
  assert.match(sys, /permission denied/);
  assert.match(sys, /Seq Scan/);

  const noPlan = buildSqlContextSystemPrompt({ sql: 'SELECT 1;', lastPlan: { ok: true, plan: 'SECRET_PLAN' } }, { includePlan: false });
  assert.equal(noPlan.includes('SECRET_PLAN'), false);
});
