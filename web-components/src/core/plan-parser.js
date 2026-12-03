/**
 * Multi-dialect execution plan parser supporting:
 * - SQL Server Showplan XML (<ShowPlanXML>)
 * - PostgreSQL EXPLAIN (FORMAT JSON) / (ANALYZE, BUFFERS, FORMAT JSON) and text EXPLAIN
 * - Oracle DBMS_XPLAN.DISPLAY() / DISPLAY_CURSOR() tabular output
 *
 * Pure JS with zero DOM dependencies so it runs in both browsers and Node tests.
 */

// ---- Lightweight zero-dependency XML parser for SQL Server Showplan XML

function decodeXmlEntities(s) {
  if (!s || !s.includes('&')) return s;
  return s.replace(/&(#x[0-9a-fA-F]+|#[0-9]+|lt|gt|amp|quot|apos);/g, (_, ref) => {
    if (ref === 'lt') return '<';
    if (ref === 'gt') return '>';
    if (ref === 'amp') return '&';
    if (ref === 'quot') return '"';
    if (ref === 'apos') return "'";
    if (ref.startsWith('#x')) return String.fromCodePoint(parseInt(ref.slice(2), 16));
    if (ref.startsWith('#')) return String.fromCodePoint(parseInt(ref.slice(1), 10));
    return _;
  });
}

function stripXmlNs(name) {
  const idx = name.indexOf(':');
  return idx >= 0 ? name.slice(idx + 1) : name;
}

export function parseSimpleXml(xmlText) {
  const root = { tag: '#root', attrs: {}, children: [], text: '' };
  const stack = [root];
  const n = xmlText.length;
  let i = 0;

  while (i < n) {
    const lt = xmlText.indexOf('<', i);
    if (lt < 0) {
      const tail = xmlText.slice(i).trim();
      if (tail) stack[stack.length - 1].text += decodeXmlEntities(tail);
      break;
    }
    if (lt > i) {
      const chunk = xmlText.slice(i, lt).trim();
      if (chunk) stack[stack.length - 1].text += decodeXmlEntities(chunk);
    }

    if (xmlText.startsWith('<!--', lt)) {
      const end = xmlText.indexOf('-->', lt + 4);
      i = end < 0 ? n : end + 3;
      continue;
    }
    if (xmlText.startsWith('<?', lt)) {
      const end = xmlText.indexOf('?>', lt + 2);
      i = end < 0 ? n : end + 2;
      continue;
    }
    if (xmlText.startsWith('<![CDATA[', lt)) {
      const end = xmlText.indexOf(']]>', lt + 9);
      if (end < 0) break;
      stack[stack.length - 1].text += xmlText.slice(lt + 9, end);
      i = end + 3;
      continue;
    }

    // Parse tag header safely respecting quoted attributes
    let p = lt + 1;
    let quote = '';
    while (p < n) {
      const ch = xmlText[p];
      if (quote) {
        if (ch === quote) quote = '';
      } else {
        if (ch === '"' || ch === "'") quote = ch;
        else if (ch === '>') break;
      }
      p += 1;
    }
    if (p >= n) break;
    const rawTag = xmlText.slice(lt + 1, p).trim();
    i = p + 1;

    if (!rawTag) continue;
    if (rawTag.startsWith('/')) {
      const closeName = stripXmlNs(rawTag.slice(1).trim());
      while (stack.length > 1) {
        const popped = stack.pop();
        if (popped.tag === closeName) break;
      }
      continue;
    }

    const selfClose = rawTag.endsWith('/');
    const body = selfClose ? rawTag.slice(0, -1).trim() : rawTag;
    const sp = body.search(/\s/);
    const fullName = sp < 0 ? body : body.slice(0, sp);
    const attrSrc = sp < 0 ? '' : body.slice(sp + 1);
    const attrs = {};
    const attrRe = /([^\s=/>]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g;
    let m;
    while ((m = attrRe.exec(attrSrc)) !== null) {
      attrs[stripXmlNs(m[1])] = decodeXmlEntities(m[2] !== undefined ? m[2] : m[3]);
    }

    const el = { tag: stripXmlNs(fullName), attrs, children: [], text: '' };
    stack[stack.length - 1].children.push(el);
    if (!selfClose) stack.push(el);
  }
  return root;
}

function findChildren(el, tag) {
  return (el?.children || []).filter((c) => c.tag === tag);
}

function findDescendant(el, tag) {
  for (const ch of el?.children || []) {
    if (ch.tag === tag) return ch;
    const found = findDescendant(ch, tag);
    if (found) return found;
  }
  return null;
}

function findAllDescendants(el, tag, out = []) {
  for (const ch of el?.children || []) {
    if (ch.tag === tag) out.push(ch);
    findAllDescendants(ch, tag, out);
  }
  return out;
}

function numOrNull(v) {
  if (v === undefined || v === null || v === '') return null;
  const n = Number(v);
  return Number.isFinite(n) ? n : null;
}

function assignPercentagesAndIds(rootNodes) {
  const flat = [];
  let seq = 0;

  function computeSelfCost(node) {
    let childCostSum = 0;
    for (const ch of node.children) {
      computeSelfCost(ch);
      if (ch.totalCost !== null) childCostSum += ch.totalCost;
    }
    if (node.totalCost !== null) {
      node.selfCost = Math.max(0, node.totalCost - childCostSum);
    }
  }

  for (const r of rootNodes) computeSelfCost(r);

  let stmtTotalCost = 0;
  for (const r of rootNodes) {
    if (r.totalCost !== null && r.totalCost > stmtTotalCost) {
      stmtTotalCost = r.totalCost;
    }
  }
  if (stmtTotalCost <= 0) {
    for (const r of rootNodes) {
      const stack = [r];
      while (stack.length > 0) {
        const cur = stack.pop();
        if (cur.selfCost !== null) stmtTotalCost += cur.selfCost;
        for (const c of cur.children) stack.push(c);
      }
    }
  }

  let maxRows = 1;
  function walk(node, depth, parentId) {
    node.uid = node.uid || `op_${++seq}`;
    node.depth = depth;
    node.parentUid = parentId;
    if (stmtTotalCost > 0 && node.selfCost !== null) {
      node.costPct = Math.min(100, Math.max(0, (node.selfCost / stmtTotalCost) * 100));
    } else if (stmtTotalCost > 0 && node.totalCost !== null) {
      node.costPct = Math.min(100, Math.max(0, (node.totalCost / stmtTotalCost) * 100));
    } else {
      node.costPct = null;
    }
    const rowMetric = node.actualRows ?? node.estRows ?? 0;
    if (rowMetric > maxRows) maxRows = rowMetric;
    flat.push(node);
    for (const ch of node.children) walk(ch, depth + 1, node.uid);
  }
  for (const r of rootNodes) walk(r, 0, null);
  return { flat, maxRows, totalCost: stmtTotalCost };
}

function classifyOperatorCategory(opName) {
  const s = (opName || '').toLowerCase();
  if (s.includes('table scan') || s.includes('seq scan') || s.includes('table access full') || s.includes('clustered index scan')) {
    return 'scan';
  }
  if (s.includes('seek') || s.includes('index scan') || s.includes('index only') || s.includes('bitmap') || s.includes('index range') || s.includes('index unique') || s.includes('lookup')) {
    return 'index';
  }
  if (s.includes('join') || s.includes('nested loops') || s.includes('hash match') || s.includes('merge')) {
    return 'join';
  }
  if (s.includes('sort') || s.includes('top') || s.includes('limit')) {
    return 'sort';
  }
  if (s.includes('aggregate') || s.includes('hash') || s.includes('group')) {
    return 'agg';
  }
  if (s.includes('select') || s.includes('result') || s.includes('statement') || s.includes('compute scalar')) {
    return 'root';
  }
  return 'op';
}

// ---- SQL Server Showplan XML parser

function parseMssqlRelOp(relEl) {
  const a = relEl.attrs || {};
  const physicalOp = a.PhysicalOp || 'RelOp';
  const logicalOp = a.LogicalOp || '';

  // Direct operator payload element is usually the child right after OutputList/Warnings/RunTimeInformation
  const metaTags = new Set(['OutputList', 'Warnings', 'RunTimeInformation', 'MemoryFractions', 'InternalDebugging']);
  const opPayload = relEl.children.find((c) => !metaTags.has(c.tag)) || null;

  // Target object
  let objectName = '';
  const objEls = findAllDescendants(opPayload || relEl, 'Object');
  if (objEls.length > 0) {
    const oa = objEls[0].attrs || {};
    const tableParts = [oa.Schema, oa.Table].filter(Boolean).join('.');
    objectName = oa.Index ? `${tableParts} (${oa.Index})` : tableParts;
    if (!objectName && oa.Database) objectName = oa.Database;
  }

  // Output columns
  const outCols = [];
  const outEl = findChildren(relEl, 'OutputList')[0];
  if (outEl) {
    for (const cr of findAllDescendants(outEl, 'ColumnReference')) {
      const ca = cr.attrs || {};
      const col = [ca.Table, ca.Column].filter(Boolean).join('.');
      if (col) outCols.push(col);
    }
  }

  // Predicates & Scalar strings
  const predicates = [];
  for (const tag of ['Predicate', 'SeekPredicates', 'HashKeysProbe', 'HashKeysBuild', 'PartitionColumns']) {
    const sub = findChildren(opPayload, tag)[0];
    if (sub) {
      const scalars = findAllDescendants(sub, 'ScalarOperator')
        .map((s) => s.attrs?.ScalarString)
        .filter(Boolean);
      if (scalars.length > 0) {
        predicates.push(`${tag}: ${scalars.join(' AND ')}`);
      }
    }
  }
  if (opPayload?.attrs?.Ordered !== undefined) {
    predicates.push(`Ordered: ${opPayload.attrs.Ordered}`);
  }
  if (opPayload?.attrs?.Lookup === 'true' || opPayload?.attrs?.Lookup === '1') {
    predicates.push('Key/RID Lookup');
  }

  // Warnings
  const warnings = [];
  const warnEl = findChildren(relEl, 'Warnings')[0];
  if (warnEl) {
    for (const wChild of warnEl.children) {
      if (wChild.tag === 'NoJoinPredicate') warnings.push('No Join Predicate');
      else if (wChild.tag === 'ColumnsWithNoStatistics') warnings.push('Missing Statistics');
      else if (wChild.tag === 'SpillToTempDb') warnings.push('Spill to TempDB');
      else if (wChild.tag === 'Wait') warnings.push(`Wait: ${wChild.attrs?.WaitType || ''}`);
      else warnings.push(wChild.tag);
    }
    if (warnEl.attrs?.NoJoinPredicate) warnings.push('No Join Predicate');
  }

  // Runtime actual statistics (sum across threads)
  let actualRows = null;
  let actualExecs = null;
  let actualElapsedMs = null;
  let actualCpuMs = null;
  let actualReads = null;
  const rtEl = findChildren(relEl, 'RunTimeInformation')[0];
  if (rtEl) {
    const threads = findChildren(rtEl, 'RunTimeCountersPerThread');
    if (threads.length > 0) {
      actualRows = 0;
      actualExecs = 0;
      let maxElapsed = 0;
      let sumCpu = 0;
      let sumReads = 0;
      let hasTime = false;
      let hasReads = false;
      for (const th of threads) {
        const ta = th.attrs || {};
        actualRows += numOrNull(ta.ActualRows) ?? 0;
        actualExecs += numOrNull(ta.ActualExecutions) ?? 0;
        if (ta.ActualElapsedms !== undefined) {
          hasTime = true;
          maxElapsed = Math.max(maxElapsed, numOrNull(ta.ActualElapsedms) ?? 0);
        }
        if (ta.ActualCPUms !== undefined) {
          sumCpu += numOrNull(ta.ActualCPUms) ?? 0;
        }
        for (const rk of ['ActualLogicalReads', 'ActualPhysicalReads', 'ActualScans']) {
          if (ta[rk] !== undefined) {
            hasReads = true;
            sumReads += numOrNull(ta[rk]) ?? 0;
          }
        }
      }
      if (hasTime) {
        actualElapsedMs = maxElapsed;
        actualCpuMs = sumCpu;
      }
      if (hasReads) actualReads = sumReads;
    }
  }

  // Recurse into child <RelOp> inside opPayload (and handle nested RelOps anywhere inside direct children except Warnings/OutputList/RunTime)
  const childRelEls = [];
  function collectChildRels(container) {
    for (const ch of container?.children || []) {
      if (metaTags.has(ch.tag)) continue;
      if (ch.tag === 'RelOp') childRelEls.push(ch);
      else collectChildRels(ch);
    }
  }
  collectChildRels(relEl);

  const props = [];
  if (logicalOp && logicalOp !== physicalOp) props.push(['Logical Operation', logicalOp]);
  if (objectName) props.push(['Object', objectName]);
  if (a.EstimateCPU !== undefined) props.push(['Estimated CPU Cost', a.EstimateCPU]);
  if (a.EstimateIO !== undefined) props.push(['Estimated I/O Cost', a.EstimateIO]);
  if (a.AvgRowSize !== undefined) props.push(['Estimated Row Size', `${a.AvgRowSize} B`]);
  if (a.EstimateRebinds !== undefined && Number(a.EstimateRebinds) > 0) props.push(['Estimated Rebinds', a.EstimateRebinds]);
  if (a.Parallel === 'true' || a.Parallel === '1') props.push(['Parallel', 'Yes']);
  if (actualExecs !== null) props.push(['Actual Executions', String(actualExecs)]);
  if (actualCpuMs !== null) props.push(['Actual CPU Time', `${actualCpuMs} ms`]);
  if (actualReads !== null) props.push(['Actual Logical Reads / Scans', String(actualReads)]);
  if (outCols.length > 0) props.push(['Output List', outCols.slice(0, 12).join(', ') + (outCols.length > 12 ? ` (+${outCols.length - 12})` : '')]);

  return {
    id: a.NodeId !== undefined ? Number(a.NodeId) : null,
    name: physicalOp,
    subtitle: logicalOp && logicalOp !== physicalOp ? logicalOp : '',
    category: classifyOperatorCategory(physicalOp),
    objectName,
    totalCost: numOrNull(a.EstimatedTotalSubtreeCost),
    selfCost: null,
    costPct: null,
    estRows: numOrNull(a.EstimateRows),
    actualRows,
    actualTimeMs: actualElapsedMs,
    parallel: a.Parallel === 'true' || a.Parallel === '1',
    predicates,
    warnings,
    props,
    children: childRelEls.map(parseMssqlRelOp),
  };
}

function parseMssqlMissingIndexes(stmtEl) {
  const out = [];
  for (const grp of findAllDescendants(stmtEl, 'MissingIndexGroup')) {
    const impact = numOrNull(grp.attrs?.Impact);
    for (const mi of findChildren(grp, 'MissingIndex')) {
      const ma = mi.attrs || {};
      const table = [ma.Database, ma.Schema, ma.Table].filter(Boolean).join('.');
      const eq = [];
      const ineq = [];
      const inc = [];
      for (const cg of findChildren(mi, 'ColumnGroup')) {
        const usage = (cg.attrs?.Usage || '').toUpperCase();
        const cols = findChildren(cg, 'Column').map((c) => c.attrs?.Name).filter(Boolean);
        if (usage === 'EQUALITY') eq.push(...cols);
        else if (usage === 'INEQUALITY') ineq.push(...cols);
        else if (usage === 'INCLUDE') inc.push(...cols);
      }
      const keyCols = [...eq, ...ineq];
      const tblPlain = (ma.Table || 'table').replace(/[^A-Za-z0-9_]/g, '');
      const keyPart = keyCols.map((c) => `[${c}]`).join(', ');
      const incPart = inc.length > 0 ? ` INCLUDE (${inc.map((c) => `[${c}]`).join(', ')})` : '';
      const ddl = `CREATE NONCLUSTERED INDEX [IX_${tblPlain}_Missing] ON ${table} (${keyPart})${incPart};`;
      out.push({ impact, table, equality: eq, inequality: ineq, include: inc, ddl });
    }
  }
  return out;
}

export function parseMssqlXmlPlan(xmlText) {
  const doc = parseSimpleXml(xmlText);
  const showPlan = findDescendant(doc, 'ShowPlanXML');
  const stmts = showPlan ? findAllDescendants(showPlan, 'StmtSimple') : findAllDescendants(doc, 'StmtSimple');
  const statements = [];

  for (const st of stmts) {
    const a = st.attrs || {};
    const qp = findChildren(st, 'QueryPlan')[0] || null;
    const topRel = qp ? findChildren(qp, 'RelOp')[0] || null : null;
    const roots = topRel ? [parseMssqlRelOp(topRel)] : [];

    // Wrap with statement root node like SSMS
    const stmtNode = {
      id: 0,
      name: a.StatementType || 'SELECT',
      subtitle: a.StatementOptmLevel ? `Opt: ${a.StatementOptmLevel}` : '',
      category: 'root',
      objectName: '',
      totalCost: numOrNull(a.StatementSubTreeCost) ?? (roots[0]?.totalCost ?? null),
      selfCost: null,
      costPct: null,
      estRows: numOrNull(a.StatementEstRows),
      actualRows: roots[0]?.actualRows ?? null,
      actualTimeMs: roots[0]?.actualTimeMs ?? null,
      parallel: false,
      predicates: [],
      warnings: [],
      props: [
        a.StatementText ? ['Statement', a.StatementText.trim()] : null,
        a.StatementOptmLevel ? ['Optimization Level', a.StatementOptmLevel] : null,
        a.StatementOptmEarlyAbortReason ? ['Early Abort Reason', a.StatementOptmEarlyAbortReason] : null,
        qp?.attrs?.DegreeOfParallelism ? ['Degree of Parallelism', qp.attrs.DegreeOfParallelism] : null,
        qp?.attrs?.MemoryGrant ? ['Memory Grant (KB)', qp.attrs.MemoryGrant] : null,
        a.QueryHash ? ['Query Hash', a.QueryHash] : null,
      ].filter(Boolean),
      children: roots,
    };

    const { flat, maxRows, totalCost } = assignPercentagesAndIds([stmtNode]);
    statements.push({
      title: a.StatementType || 'Statement',
      sqlText: (a.StatementText || '').trim(),
      totalCost,
      estRows: numOrNull(a.StatementEstRows),
      planningMs: null,
      executionMs: stmtNode.actualTimeMs,
      missingIndexes: qp ? parseMssqlMissingIndexes(qp) : [],
      notes: [],
      roots: [stmtNode],
      flat,
      maxRows,
    });
  }

  return {
    dialect: 'sqlserver',
    format: 'xml',
    statements,
    parseError: statements.length === 0 ? 'No <StmtSimple> plan nodes found in Showplan XML.' : '',
  };
}

// ---- PostgreSQL JSON & text EXPLAIN parser

function parsePgPlanNode(node, seqRef) {
  const id = ++seqRef.n;
  const nodeType = node['Node Type'] || 'Plan';
  const extras = [];
  if (node['Join Type']) extras.push(node['Join Type']);
  if (node['Strategy'] && node['Strategy'] !== 'Plain') extras.push(node['Strategy']);
  if (node['Scan Direction'] && node['Scan Direction'] !== 'Forward') extras.push(node['Scan Direction']);
  if (node['Parent Relationship'] === 'InitPlan' || node['Parent Relationship'] === 'SubPlan') {
    extras.push(node['Subplan Name'] || node['Parent Relationship']);
  }

  const rel = [node['Schema'], node['Relation Name']].filter(Boolean).join('.');
  let objectName = rel || node['CTE Name'] || '';
  if (node['Alias'] && node['Alias'] !== node['Relation Name']) {
    objectName = objectName ? `${objectName} (${node['Alias']})` : node['Alias'];
  }
  if (node['Index Name']) {
    objectName = objectName ? `${objectName} [${node['Index Name']}]` : node['Index Name'];
  }

  const predicates = [];
  for (const key of ['Index Cond', 'Hash Cond', 'Merge Cond', 'Recheck Cond', 'Filter', 'Join Filter', 'One-Time Filter']) {
    if (node[key]) predicates.push(`${key}: ${node[key]}`);
  }
  if (Array.isArray(node['Sort Key']) && node['Sort Key'].length > 0) {
    predicates.push(`Sort Key: ${node['Sort Key'].join(', ')}`);
  }
  if (Array.isArray(node['Group Key']) && node['Group Key'].length > 0) {
    predicates.push(`Group Key: ${node['Group Key'].join(', ')}`);
  }

  const warnings = [];
  const est = numOrNull(node['Plan Rows']);
  const loops = numOrNull(node['Actual Loops']) ?? 1;
  const rawActRows = numOrNull(node['Actual Rows']);
  const actualRows = rawActRows !== null ? Math.round(rawActRows * loops) : null;
  if (est !== null && actualRows !== null && est > 0) {
    const ratio = Math.max(est, actualRows) / Math.min(est, Math.max(actualRows, 1));
    if (ratio >= 10 && Math.max(est, actualRows) >= 100) {
      warnings.push(`Cardinality skew (${ratio.toFixed(0)}x est vs actual)`);
    }
  }
  if ((node['Rows Removed by Filter'] ?? 0) > 1000 && actualRows !== null && node['Rows Removed by Filter'] > actualRows * 5) {
    warnings.push(`Filtered out ${Number(node['Rows Removed by Filter']).toLocaleString()} rows`);
  }

  const props = [];
  if (objectName) props.push(['Object', objectName]);
  if (node['Startup Cost'] !== undefined) props.push(['Startup Cost', String(node['Startup Cost'])]);
  if (node['Total Cost'] !== undefined) props.push(['Total Cost', String(node['Total Cost'])]);
  if (node['Plan Width'] !== undefined) props.push(['Plan Width', `${node['Plan Width']} B`]);
  if (node['Actual Loops'] !== undefined) props.push(['Actual Loops', String(node['Actual Loops'])]);
  if (node['Actual Startup Time'] !== undefined) props.push(['Actual Startup Time', `${node['Actual Startup Time']} ms`]);
  if (node['Sort Method']) props.push(['Sort Method', `${node['Sort Method']} (${node['Sort Space Type'] || ''} ${node['Sort Space Used'] || ''}kB)`]);
  if (node['Shared Hit Blocks'] !== undefined || node['Shared Read Blocks'] !== undefined) {
    props.push(['Buffers (Hit / Read / Dirtied / Written)',
      `${node['Shared Hit Blocks'] ?? 0} / ${node['Shared Read Blocks'] ?? 0} / ${node['Shared Dirtied Blocks'] ?? 0} / ${node['Shared Written Blocks'] ?? 0}`]);
  }
  if (node['Heap Fetches'] !== undefined) props.push(['Heap Fetches', String(node['Heap Fetches'])]);
  if (Array.isArray(node['Output']) && node['Output'].length > 0) {
    props.push(['Output', node['Output'].join(', ')]);
  }

  const rawTime = numOrNull(node['Actual Total Time']);
  const actualTimeMs = rawTime !== null ? Number((rawTime * loops).toFixed(3)) : null;

  return {
    id,
    name: nodeType,
    subtitle: extras.join(' · '),
    category: classifyOperatorCategory(nodeType),
    objectName,
    totalCost: numOrNull(node['Total Cost']),
    selfCost: null,
    costPct: null,
    estRows: est,
    actualRows,
    actualTimeMs,
    parallel: Boolean(node['Parallel Aware']),
    predicates,
    warnings,
    props,
    children: (node['Plans'] || []).map((c) => parsePgPlanNode(c, seqRef)),
  };
}

export function parsePostgresJsonPlan(rawJson) {
  let parsed;
  try {
    parsed = typeof rawJson === 'string' ? JSON.parse(rawJson) : rawJson;
  } catch (e) {
    return { dialect: 'postgres', format: 'json', statements: [], parseError: `Invalid PostgreSQL JSON plan: ${e.message}` };
  }
  const items = Array.isArray(parsed) ? parsed : [parsed];
  const statements = [];
  for (const item of items) {
    if (!item || !item.Plan) continue;
    const rootNode = parsePgPlanNode(item.Plan, { n: 0 });
    const { flat, maxRows, totalCost } = assignPercentagesAndIds([rootNode]);
    const notes = [];
    if (Array.isArray(item['Triggers'])) {
      for (const tr of item['Triggers']) {
        notes.push(`Trigger ${tr['Trigger Name']}: calls=${tr['Calls']}, time=${tr['Time']} ms`);
      }
    }
    statements.push({
      title: rootNode.name,
      sqlText: '',
      totalCost,
      estRows: rootNode.estRows,
      planningMs: numOrNull(item['Planning Time']),
      executionMs: numOrNull(item['Execution Time']),
      missingIndexes: [],
      notes,
      roots: [rootNode],
      flat,
      maxRows,
    });
  }
  return {
    dialect: 'postgres',
    format: 'json',
    statements,
    parseError: statements.length === 0 ? 'JSON did not contain a "Plan" root object.' : '',
  };
}

// ---- Oracle DBMS_XPLAN / pipe-table parser

function parseCompactNum(raw) {
  const s = (raw || '').trim();
  if (!s) return null;
  const m = s.match(/^([0-9]+(?:\.[0-9]+)?)\s*([KkMmGgTt]?)$/);
  if (!m) return null;
  const base = Number(m[1]);
  if (!Number.isFinite(base)) return null;
  const suffix = m[2].toUpperCase();
  const mult = suffix === 'K' ? 1e3 : suffix === 'M' ? 1e6 : suffix === 'G' ? 1e9 : suffix === 'T' ? 1e12 : 1;
  return base * mult;
}

function parseOracleTimeMs(raw) {
  const s = (raw || '').trim();
  if (!s) return null;
  const m = s.match(/^(\d+):(\d+):(\d+(?:\.\d+)?)$/);
  if (!m) return null;
  return Math.round(((Number(m[1]) * 3600) + (Number(m[2]) * 60) + Number(m[3])) * 1000);
}

export function parseOracleXplanText(text) {
  const lines = (text || '').split(/\r?\n/);
  let hashValue = '';
  const predMap = new Map();
  const notes = [];

  // Parse Predicate Information & Notes first
  let section = '';
  for (const line of lines) {
    const hashM = line.match(/Plan hash value:\s*(\S+)/i);
    if (hashM) hashValue = hashM[1];
    if (/^Predicate Information/i.test(line.trim())) {
      section = 'pred';
      continue;
    }
    if (/^Note\b/i.test(line.trim())) {
      section = 'note';
      continue;
    }
    if (/^(Column Projection|Query Block|Outline Data|Hint Report|Peeked Binds|Remote SQL)/i.test(line.trim())) {
      section = '';
      continue;
    }
    if (section === 'pred') {
      const t = line.trim();
      if (!t || /^-+$/.test(t)) continue;
      const pm = line.match(/^\s*(\d+)\s*-\s*(.+)$/);
      if (pm) {
        const idNum = Number(pm[1]);
        const list = predMap.get(idNum) || [];
        list.push(pm[2].trim());
        predMap.set(idNum, list);
      } else if (predMap.size > 0) {
        const keys = Array.from(predMap.keys());
        const lastKey = keys[keys.length - 1];
        const list = predMap.get(lastKey);
        list[list.length - 1] += ' ' + t;
      }
    } else if (section === 'note') {
      const t = line.trim();
      if (!t || /^-+$/.test(t)) continue;
      notes.push(t.replace(/^-\s*/, ''));
    }
  }

  // Locate pipe-delimited plan table header
  let headerIdx = -1;
  let headers = [];
  for (let idx = 0; idx < lines.length; idx += 1) {
    const ln = lines[idx];
    if (ln.trim().startsWith('|') && /\|\s*Id\s*\|/i.test(ln) && /\|\s*Operation\s*\|/i.test(ln)) {
      headerIdx = idx;
      headers = ln.split('|').slice(1, -1).map((h) => h.trim().toLowerCase());
      break;
    }
  }

  if (headerIdx < 0) {
    return parsePostgresTextFallback(text, 'oracle');
  }

  const colIndex = (name) => headers.findIndex((h) => h === name || h.startsWith(name + ' '));
  const idCol = colIndex('id');
  const opCol = colIndex('operation');
  const nameCol = colIndex('name');
  const rowsCol = headers.findIndex((h) => h === 'rows' || h === 'e-rows');
  const aRowsCol = colIndex('a-rows');
  const costCol = colIndex('cost');
  const timeCol = headers.findIndex((h) => h === 'a-time' || h === 'time');
  const buffersCol = colIndex('buffers');

  const rawRows = [];
  for (let idx = headerIdx + 1; idx < lines.length; idx += 1) {
    const ln = lines[idx].trim();
    if (!ln.startsWith('|')) {
      if (/^-+$/.test(ln)) continue;
      if (rawRows.length > 0) break;
      continue;
    }
    const cells = lines[idx].split('|').slice(1, -1);
    if (cells.length < headers.length) continue;
    const rawId = (cells[idCol] || '').trim().replace(/^\*+/, '').trim();
    if (!/^\d+$/.test(rawId)) continue;

    const rawOp = cells[opCol] || '';
    const indent = rawOp.length - rawOp.trimStart().length;
    const opName = rawOp.trim();
    const objName = nameCol >= 0 ? (cells[nameCol] || '').trim() : '';
    const costRaw = costCol >= 0 ? (cells[costCol] || '').trim() : '';
    const costMatch = costRaw.match(/^([0-9]+(?:\.[0-9]+)?[KkMmGg]?)/);
    const idNum = Number(rawId);

    const preds = predMap.get(idNum) || [];
    const props = [];
    if (objName) props.push(['Object', objName]);
    if (costRaw) props.push(['Cost (%CPU)', costRaw]);
    if (buffersCol >= 0 && cells[buffersCol]?.trim()) props.push(['Buffers', cells[buffersCol].trim()]);
    if (hashValue && idNum === 0) props.push(['Plan Hash Value', hashValue]);

    rawRows.push({
      indent,
      node: {
        id: idNum,
        name: opName,
        subtitle: '',
        category: classifyOperatorCategory(opName),
        objectName: objName,
        totalCost: costMatch ? parseCompactNum(costMatch[1]) : null,
        selfCost: null,
        costPct: null,
        estRows: rowsCol >= 0 ? parseCompactNum(cells[rowsCol]) : null,
        actualRows: aRowsCol >= 0 ? parseCompactNum(cells[aRowsCol]) : null,
        actualTimeMs: timeCol >= 0 ? parseOracleTimeMs(cells[timeCol]) : null,
        parallel: opName.startsWith('PX '),
        predicates: preds,
        warnings: [],
        props,
        children: [],
      },
    });
  }

  if (rawRows.length === 0) {
    return parsePostgresTextFallback(text, 'oracle');
  }

  const roots = [];
  const stack = [];
  for (const item of rawRows) {
    while (stack.length > 0 && stack[stack.length - 1].indent >= item.indent) {
      stack.pop();
    }
    if (stack.length === 0) roots.push(item.node);
    else stack[stack.length - 1].node.children.push(item.node);
    stack.push(item);
  }

  const { flat, maxRows, totalCost } = assignPercentagesAndIds(roots);
  return {
    dialect: 'oracle',
    format: 'text',
    statements: [{
      title: roots[0]?.name || 'Execution Plan',
      sqlText: hashValue ? `Plan hash value: ${hashValue}` : '',
      totalCost,
      estRows: roots[0]?.estRows ?? null,
      planningMs: null,
      executionMs: roots[0]?.actualTimeMs ?? null,
      missingIndexes: [],
      notes,
      roots,
      flat,
      maxRows,
    }],
    parseError: '',
  };
}

// ---- Fallback plain text EXPLAIN parser (supports indented PostgreSQL text EXPLAIN too)

function parsePostgresTextFallback(text, dialect = 'text') {
  const lines = (text || '').split(/\r?\n/);
  const nodeLines = [];
  const arrowRe = /^(\s*)(?:->\s*)?([A-Za-z][A-Za-z0-9 _-]+?)(?:\s+on\s+(\S+(?:\s+\S+)?))?\s+\(cost=([0-9.]+)\.\.([0-9.]+)\s+rows=([0-9]+)\s+width=([0-9]+)\)(?:\s+\(actual time=([0-9.]+)\.\.([0-9.]+)\s+rows=([0-9]+)\s+loops=([0-9]+)\))?/;

  let seq = 0;
  for (const ln of lines) {
    const m = ln.match(arrowRe);
    if (!m) continue;
    const indent = m[1].length + (ln.includes('->') ? 2 : 0);
    nodeLines.push({
      indent,
      node: {
        id: ++seq,
        name: m[2].trim(),
        subtitle: '',
        category: classifyOperatorCategory(m[2]),
        objectName: (m[3] || '').trim(),
        totalCost: numOrNull(m[5]),
        selfCost: null,
        costPct: null,
        estRows: numOrNull(m[6]),
        actualRows: m[10] !== undefined ? Number(m[10]) * Number(m[11] || 1) : null,
        actualTimeMs: m[9] !== undefined ? Number(m[9]) * Number(m[11] || 1) : null,
        parallel: m[2].includes('Parallel'),
        predicates: [],
        warnings: [],
        props: [['Startup Cost', m[4]], ['Total Cost', m[5]], ['Width', `${m[7]} B`]],
        children: [],
      },
    });
  }

  if (nodeLines.length > 0) {
    const roots = [];
    const stack = [];
    for (const item of nodeLines) {
      while (stack.length > 0 && stack[stack.length - 1].indent >= item.indent) stack.pop();
      if (stack.length === 0) roots.push(item.node);
      else stack[stack.length - 1].node.children.push(item.node);
      stack.push(item);
    }
    const { flat, maxRows, totalCost } = assignPercentagesAndIds(roots);
    return {
      dialect,
      format: 'text',
      statements: [{
        title: roots[0]?.name || 'Execution Plan',
        sqlText: '',
        totalCost,
        estRows: roots[0]?.estRows ?? null,
        planningMs: null,
        executionMs: roots[0]?.actualTimeMs ?? null,
        missingIndexes: [],
        notes: [],
        roots,
        flat,
        maxRows,
      }],
      parseError: '',
    };
  }

  // Fallback for compact operator lines (e.g., LexDB EXPLAIN lines printed bottom-up)
  const trimmedLines = lines.map((l) => l.trim()).filter(Boolean);
  if (trimmedLines.length > 0 && dialect === 'postgres') {
    let curChild = null;
    for (let li = 0; li < trimmedLines.length; li += 1) {
      const ln = trimmedLines[li];
      const colon = ln.indexOf(':');
      const opName = colon > 0 ? ln.slice(colon + 1).trim().split(',')[0].trim() : ln;
      const objName = colon > 0 ? ln.slice(0, colon).trim() : '';
      const node = {
        id: trimmedLines.length - li,
        name: opName.length > 44 ? opName.slice(0, 44) : opName,
        subtitle: objName ? `on ${objName}` : '',
        category: classifyOperatorCategory(ln),
        objectName: objName,
        totalCost: null,
        selfCost: null,
        costPct: null,
        estRows: null,
        actualRows: null,
        actualTimeMs: null,
        parallel: false,
        predicates: colon > 0 ? [ln] : [],
        warnings: [],
        props: [['Detail', ln]],
        children: curChild ? [curChild] : [],
      };
      curChild = node;
    }
    const { flat, maxRows, totalCost } = assignPercentagesAndIds([curChild]);
    return {
      dialect,
      format: 'text',
      statements: [{
        title: curChild.name || 'Execution Plan',
        sqlText: '',
        totalCost,
        estRows: null,
        planningMs: null,
        executionMs: null,
        missingIndexes: [],
        notes: [],
        roots: [curChild],
        flat,
        maxRows,
      }],
      parseError: '',
    };
  }

  return {
    dialect,
    format: 'text',
    statements: [],
    parseError: '',
  };
}

/**
 * Unified entry point accepting raw Showplan XML, PostgreSQL JSON, or Oracle/PG text plans.
 */
export function parseExecutionPlan(rawPlan, format = 'auto') {
  const src = (rawPlan || '').trim();
  if (!src) {
    return { dialect: 'text', format: 'text', statements: [], parseError: '' };
  }

  const fmt = (format || 'auto').toLowerCase();
  if (fmt === 'xml' || (fmt === 'auto' && src.startsWith('<') && src.includes('ShowPlanXML'))) {
    return parseMssqlXmlPlan(src);
  }
  if (fmt === 'json' || (fmt === 'auto' && (src.startsWith('[') || src.startsWith('{')))) {
    return parsePostgresJsonPlan(src);
  }
  if (/^\s*\|\s*Id\s*\|\s*Operation\s*\|/im.test(src) || /Plan hash value:/i.test(src)) {
    return parseOracleXplanText(src);
  }
  return parsePostgresTextFallback(src, fmt === 'text' ? 'postgres' : 'text');
}
