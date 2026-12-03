/**
 * Typed HTTP + SSE client for Lexell SQL Studio backend.
 */
export class StudioApi {
  constructor() {
    this.token = '';
  }

  async bootstrap() {
    const res = await fetch('/api/bootstrap', { headers: { Accept: 'application/json' } });
    const data = await res.json();
    if (!res.ok || data.ok === false) {
      throw new Error(data.error || `Bootstrap failed (${res.status})`);
    }
    this.token = data.token || '';
    return data;
  }

  async _json(url, { method = 'GET', body = undefined, signal = undefined } = {}) {
    const headers = { Accept: 'application/json' };
    if (this.token) headers['X-Studio-Token'] = this.token;
    if (body !== undefined) headers['Content-Type'] = 'application/json';
    const res = await fetch(url, {
      method,
      headers,
      body: body !== undefined ? JSON.stringify(body) : undefined,
      signal,
    });
    const text = await res.text();
    let data = {};
    try {
      data = text ? JSON.parse(text) : {};
    } catch {
      throw new Error(text || `Invalid response (${res.status})`);
    }
    if (!res.ok || data.ok === false) {
      const err = new Error(data.error || `Request failed (${res.status})`);
      err.status = res.status;
      err.data = data;
      throw err;
    }
    return data;
  }

  testConnection(req) {
    return this._json('/api/connections/test', { method: 'POST', body: req });
  }

  connectServer(req) {
    return this._json('/api/servers', { method: 'POST', body: req });
  }

  disconnectServer(serverId) {
    return this._json(`/api/servers/${encodeURIComponent(serverId)}`, { method: 'DELETE' });
  }

  setServerReadOnly(serverId, unlocked) {
    return this._json(`/api/servers/${encodeURIComponent(serverId)}/readonly`, {
      method: 'POST',
      body: { unlocked: Boolean(unlocked) },
    });
  }

  listTree(serverId, node = '') {
    const q = node ? `?node=${encodeURIComponent(node)}` : '';
    return this._json(`/api/servers/${encodeURIComponent(serverId)}/tree${q}`);
  }

  scriptObject(serverId, { op, kind, db = '', schema = '', name }) {
    const params = new URLSearchParams({ op, kind, db, schema, name });
    return this._json(`/api/servers/${encodeURIComponent(serverId)}/script?${params.toString()}`);
  }

  autocomplete(serverId, db = '') {
    const q = db ? `?db=${encodeURIComponent(db)}` : '';
    return this._json(`/api/servers/${encodeURIComponent(serverId)}/autocomplete${q}`);
  }

  openTab(serverId, database = '') {
    return this._json('/api/tabs', { method: 'POST', body: { serverId, database } });
  }

  closeTab(tabId) {
    return this._json(`/api/tabs/${encodeURIComponent(tabId)}`, { method: 'DELETE' });
  }

  switchDatabase(tabId, database) {
    return this._json(`/api/tabs/${encodeURIComponent(tabId)}/database`, { method: 'POST', body: { database } });
  }

  async executeTab(tabId, { sql, maxRows = 5000, database = '' }, signal = undefined) {
    const headers = {
      Accept: 'application/json',
      'Content-Type': 'application/json',
    };
    if (this.token) headers['X-Studio-Token'] = this.token;
    const res = await fetch(`/api/tabs/${encodeURIComponent(tabId)}/execute`, {
      method: 'POST',
      headers,
      body: JSON.stringify({ sql, maxRows, database }),
      signal,
    });
    const data = await res.json();
    if (!res.ok && data.resultSets === undefined) {
      throw new Error(data.error || `Execute failed (${res.status})`);
    }
    return data;
  }

  async executeTabStream(tabId, { sql, maxRows = 5000, database = '' }, { signal, onResult, onError } = {}) {
    const headers = {
      Accept: 'text/event-stream',
      'Content-Type': 'application/json',
    };
    if (this.token) headers['X-Studio-Token'] = this.token;
    const res = await fetch(`/api/tabs/${encodeURIComponent(tabId)}/execute?stream=1`, {
      method: 'POST',
      headers,
      body: JSON.stringify({ sql, maxRows, database }),
      signal,
    });
    if (!res.ok) {
      const text = await res.text();
      let msg = `Execute failed (${res.status})`;
      try {
        const parsed = JSON.parse(text);
        if (parsed.error) msg = parsed.error;
      } catch {
        if (text) msg = text;
      }
      throw new Error(msg);
    }

    const reader = res.body?.getReader();
    if (!reader) throw new Error('Streaming response body unavailable');
    const decoder = new TextDecoder('utf-8');
    let buffer = '';
    let lastResult = null;

    const dispatchFrame = (rawFrame) => {
      if (!rawFrame.trim()) return;
      let eventName = 'message';
      const dataLines = [];
      for (const line of rawFrame.split(/\r?\n/)) {
        if (line.startsWith(':')) continue;
        if (line.startsWith('event:')) {
          eventName = line.slice(6).trim();
        } else if (line.startsWith('data:')) {
          dataLines.push(line.slice(5).trimStart());
        }
      }
      if (dataLines.length === 0) return;
      let payload;
      try {
        payload = JSON.parse(dataLines.join('\n'));
      } catch {
        return;
      }
      if (eventName === 'result') {
        lastResult = payload;
        if (onResult) onResult(payload);
      } else if (eventName === 'error') {
        if (onError) onError(payload);
        else throw new Error(payload.error || 'Execution error');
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
        dispatchFrame(frame);
      }
    }
    buffer += decoder.decode();
    if (buffer.trim()) dispatchFrame(buffer);
    return lastResult;
  }

  cancelTab(tabId) {
    return this._json(`/api/tabs/${encodeURIComponent(tabId)}/cancel`, { method: 'POST', body: {} });
  }

  explainTab(tabId, { sql, actual = false }) {
    return this._json(`/api/tabs/${encodeURIComponent(tabId)}/explain`, { method: 'POST', body: { sql, actual } });
  }

  async downloadCsv(tabId) {
    const headers = {};
    if (this.token) headers['X-Studio-Token'] = this.token;
    const res = await fetch(`/api/tabs/${encodeURIComponent(tabId)}/export?format=csv`, { headers });
    if (!res.ok) throw new Error(`Export failed (${res.status})`);
    return res.text();
  }
}
