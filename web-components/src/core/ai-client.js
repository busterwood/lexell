/**
 * Client-side OpenAI-compatible Chat Completions helpers and SQL context builder.
 * Pure JS (works in both browsers and Node unit tests) with zero external dependencies.
 */

export function normalizeChatCompletionsUrl(rawUrl) {
  const s = (rawUrl || '').trim();
  if (!s) return '';
  // Preserve query parameters (e.g. Azure OpenAI ?api-version=...)
  const qIdx = s.indexOf('?');
  const pathPart = (qIdx >= 0 ? s.slice(0, qIdx) : s).replace(/\/+$/, '');
  const queryPart = qIdx >= 0 ? s.slice(qIdx) : '';

  if (/\/(chat\/completions|responses)$/i.test(pathPart)) {
    return `${pathPart}${queryPart}`;
  }
  if (/\/(v\d+[a-z0-9]*|openai)$/i.test(pathPart) || /\/openai\/deployments\/[^/]+$/i.test(pathPart)) {
    return `${pathPart}/chat/completions${queryPart}`;
  }
  return `${pathPart}/v1/chat/completions${queryPart}`;
}

export function extractSqlBlocks(text) {
  const src = String(text || '');
  const blocks = [];
  const re = /```([A-Za-z0-9_-]*)\r?\n([\s\S]*?)```/g;
  let m;
  while ((m = re.exec(src)) !== null) {
    const lang = (m[1] || '').toLowerCase();
    const code = (m[2] || '').trim();
    if (!code) continue;
    if (
      lang === 'sql' ||
      lang === 'tsql' ||
      lang === 'pgsql' ||
      lang === 'postgresql' ||
      lang === 'plsql' ||
      lang === 'oracle' ||
      (!lang && /\b(SELECT|WITH|INSERT|UPDATE|DELETE|CREATE|ALTER|INDEX|EXPLAIN)\b/i.test(code))
    ) {
      blocks.push(code);
    }
  }
  return blocks;
}

export function buildSqlContextSystemPrompt(ctx = {}, options = {}) {
  const {
    includeQuery = true,
    includePlan = true,
    includeError = true,
  } = options;

  const lines = [
    'You are an expert SQL and database performance assistant embedded in Lexell SQL Studio.',
    'Help the user understand, debug, and optimize queries and execution plans accurately for the active SQL dialect.',
    'When suggesting a rewritten or optimized query, put runnable SQL inside a fenced ```sql code block.',
  ];

  const meta = [];
  if (ctx.dialect) meta.push(`Dialect: ${ctx.dialect}`);
  if (ctx.database) meta.push(`Database: ${ctx.database}`);
  if (ctx.env) meta.push(`Environment: ${ctx.env}`);
  if (ctx.readOnly) meta.push('Connection Policy: Read-Only');
  if (meta.length > 0) {
    lines.push('', 'Connection Context:', meta.join(' | '));
  }

  if (includeQuery) {
    const q = (ctx.selectedSql || '').trim() || (ctx.sql || '').trim();
    if (q) {
      const capped = q.length > 16000 ? `${q.slice(0, 16000)}\n-- [truncated]` : q;
      const label = (ctx.selectedSql || '').trim() ? 'Selected SQL Query' : 'Current SQL Query';
      lines.push('', `${label}:`, '```sql', capped, '```');
    }
  }

  if (includeError && ctx.lastResult) {
    const msgs = (ctx.lastResult.messages || [])
      .filter((m) => m && m.text)
      .slice(0, 12)
      .map((m) => `[${m.kind || 'info'}${m.line > 0 ? ` ln ${m.line}` : ''}] ${m.text}${m.detail ? ` (${m.detail})` : ''}`);
    const sets = (ctx.lastResult.resultSets || []).map((rs, idx) => {
      const cols = (rs.columns || []).map((c) => `${c.label}:${c.type || c.kind || 'text'}`).join(', ');
      return `ResultSet #${idx + 1}: ${rs.totalRows ?? rs.rows?.length ?? 0} rows (${cols})`;
    });
    if (msgs.length > 0 || sets.length > 0) {
      lines.push('', 'Last Execution Summary:');
      if (ctx.lastResult.elapsedMs !== undefined) {
        lines.push(`Elapsed: ${ctx.lastResult.elapsedMs} ms, Status: ${ctx.lastResult.ok ? 'OK' : 'Error'}`);
      }
      if (sets.length > 0) lines.push(...sets);
      if (msgs.length > 0) lines.push('Messages:', ...msgs);
    }
  }

  if (includePlan && ctx.lastPlan) {
    const p = ctx.lastPlan;
    const sum = ctx.planSummary || {};
    lines.push('', `Execution Plan (${p.format || 'auto'}):`);
    if (p.ok === false) {
      const errText = (p.messages || []).map((m) => m.text).filter(Boolean).join('\n');
      if (errText) lines.push(`Explain Error: ${errText}`);
    } else if (p.plan) {
      if (sum.operatorCount) {
        const stats = [
          `Operators: ${sum.operatorCount}`,
          sum.totalCost !== null && sum.totalCost !== undefined ? `Total Cost: ${sum.totalCost}` : null,
          sum.planningMs !== null && sum.planningMs !== undefined ? `Planning: ${sum.planningMs} ms` : null,
          sum.executionMs !== null && sum.executionMs !== undefined ? `Execution: ${sum.executionMs} ms` : null,
          sum.missingIndexCount ? `Missing Index Hints: ${sum.missingIndexCount}` : null,
        ].filter(Boolean);
        if (stats.length > 0) lines.push(stats.join(' | '));
      }
      const rawPlan = String(p.plan).trim();
      const cappedPlan = rawPlan.length > 24000 ? `${rawPlan.slice(0, 24000)}\n<!-- [plan truncated] -->` : rawPlan;
      lines.push('```', cappedPlan, '```');
    }
  }

  return lines.join('\n');
}

/**
 * Streams or fetches a response from an OpenAI-compatible /chat/completions endpoint.
 */
export async function streamOpenAIChat({
  baseUrl,
  apiKey = '',
  model,
  messages,
  temperature = undefined,
  proxyUrl = '',
  proxyHeaders = {},
  signal = undefined,
  onDelta = undefined,
}) {
  const url = normalizeChatCompletionsUrl(baseUrl);
  if (!url) throw new Error('OpenAI API URL is required.');
  if (!model || !model.trim()) throw new Error('Model name is required.');

  const bodyObj = {
    model: model.trim(),
    messages,
    stream: true,
  };
  if (temperature !== undefined && temperature !== null) {
    bodyObj.temperature = temperature;
  }

  let res;
  if (proxyUrl && proxyUrl.trim()) {
    res = await fetch(proxyUrl.trim(), {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Accept: 'text/event-stream, application/json',
        ...proxyHeaders,
      },
      body: JSON.stringify({
        url,
        apiKey: (apiKey || '').trim(),
        payload: JSON.stringify(bodyObj),
      }),
      signal,
    });
  } else {
    const headers = {
      'Content-Type': 'application/json',
      Accept: 'text/event-stream, application/json',
    };
    if (apiKey && apiKey.trim()) {
      const trimmedKey = apiKey.trim();
      headers.Authorization = trimmedKey.startsWith('Bearer ') ? trimmedKey : `Bearer ${trimmedKey}`;
    }
    res = await fetch(url, {
      method: 'POST',
      headers,
      body: JSON.stringify(bodyObj),
      signal,
    });
  }

  if (!res.ok) {
    const errText = await res.text().catch(() => '');
    let msg = `API error (${res.status})`;
    try {
      const parsed = JSON.parse(errText);
      if (parsed?.error?.message) msg = parsed.error.message;
      else if (parsed?.message) msg = parsed.message;
    } catch {
      if (errText) msg = `${msg}: ${errText.slice(0, 300)}`;
    }
    throw new Error(msg);
  }

  const contentType = (res.headers.get('content-type') || '').toLowerCase();
  if (!contentType.includes('text/event-stream') || !res.body) {
    const data = await res.json();
    const content = data?.choices?.[0]?.message?.content ?? data?.choices?.[0]?.text ?? '';
    if (content && onDelta) onDelta(content);
    return content;
  }

  const reader = res.body.getReader();
  const decoder = new TextDecoder('utf-8');
  let buffer = '';
  let fullText = '';

  const processFrame = (rawFrame) => {
    for (const rawLine of rawFrame.split(/\r?\n/)) {
      const line = rawLine.trim();
      if (!line.startsWith('data:')) continue;
      const payloadStr = line.slice(5).trim();
      if (!payloadStr || payloadStr === '[DONE]') continue;
      try {
        const chunk = JSON.parse(payloadStr);
        const delta = chunk?.choices?.[0]?.delta?.content ?? chunk?.choices?.[0]?.message?.content ?? '';
        if (delta) {
          fullText += delta;
          if (onDelta) onDelta(delta);
        }
      } catch {
        // Ignore non-JSON keepalive comments/chunks
      }
    }
  };

  while (true) {
    const { value, done } = await reader.read();
    if (done) break;
    buffer += decoder.decode(value, { stream: true });
    let match;
    while ((match = /\r?\n\r?\n/.exec(buffer)) !== null) {
      const frame = buffer.slice(0, match.index);
      buffer = buffer.slice(match.index + match[0].length);
      processFrame(frame);
    }
  }
  buffer += decoder.decode();
  if (buffer.trim()) processFrame(buffer);
  return fullText;
}
