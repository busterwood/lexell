/**
 * Lazy-loaded SSMS-style Object Explorer tree for SQL Server, PostgreSQL, and Oracle.
 */
const KIND_ICON = {
  server: '⛁',
  database: '🛢',
  schema: '❖',
  folder: '▸',
  table: '▦',
  view: '◫',
  proc: '⚙',
  func: 'ƒ',
  pkg: '📦',
  seq: '#',
  column: '•',
  index: '⇅',
  constraint: '🔒',
};

const DIALECT_TAG = {
  sqlserver: 'MSSQL',
  postgres: 'PG',
  oracle: 'ORA',
};

export class ObjectExplorer {
  constructor({ treeEl, filterEl, menuEl, api, onNewQuery, onScript, onDisconnect }) {
    this.treeEl = treeEl;
    this.filterEl = filterEl;
    this.menuEl = menuEl;
    this.api = api;
    this.onNewQuery = onNewQuery;
    this.onScript = onScript;
    this.onDisconnect = onDisconnect;

    this.servers = []; // [{ summary, expanded, children: Map<nodeId, node[]>, expandedNodes: Set<nodeId>, loading: Set<nodeId> }]
    this.selectedKey = '';

    this.filterEl.addEventListener('input', () => this.render());
    document.addEventListener('click', () => this._hideMenu());
    document.addEventListener('keydown', (e) => {
      if (e.key === 'Escape') this._hideMenu();
    });
  }

  setServers(summaries) {
    const byId = new Map(this.servers.map((s) => [s.summary.id, s]));
    this.servers = summaries.map((sum) => {
      const existing = byId.get(sum.id);
      if (existing) {
        existing.summary = sum;
        return existing;
      }
      return {
        summary: sum,
        expanded: false,
        children: new Map(),
        expandedNodes: new Set(),
        loading: new Set(),
      };
    });
    this.render();
  }

  async addAndExpandServer(summary) {
    this.servers.push({
      summary,
      expanded: true,
      children: new Map(),
      expandedNodes: new Set(),
      loading: new Set(),
    });
    const entry = this.servers[this.servers.length - 1];
    this.selectedKey = `${summary.id}::`;
    await this._loadChildren(entry, '');
    this.render();
  }

  updateServer(summary) {
    const entry = this.servers.find((s) => s.summary.id === summary.id);
    if (entry) {
      entry.summary = summary;
      this.render();
    }
  }

  removeServer(serverId) {
    this.servers = this.servers.filter((s) => s.summary.id !== serverId);
    if (this.selectedKey.startsWith(`${serverId}::`)) {
      this.selectedKey = this.servers.length > 0 ? `${this.servers[0].summary.id}::` : '';
    }
    this.render();
  }

  getSelectedServerId() {
    if (this.selectedKey) return this.selectedKey.split('::')[0];
    return this.servers[0]?.summary.id || '';
  }

  async refreshSelected() {
    const srvId = this.getSelectedServerId();
    const entry = this.servers.find((s) => s.summary.id === srvId);
    if (!entry) return;
    entry.children.clear();
    entry.expanded = true;
    await this._loadChildren(entry, '');
    for (const nodeId of Array.from(entry.expandedNodes)) {
      await this._loadChildren(entry, nodeId);
    }
    this.render();
  }

  async _loadChildren(entry, nodeId) {
    if (entry.loading.has(nodeId)) return;
    entry.loading.add(nodeId);
    try {
      const resp = await this.api.listTree(entry.summary.id, nodeId);
      entry.children.set(nodeId, resp.nodes || []);
    } catch (err) {
      entry.children.set(nodeId, [{
        id: `${nodeId}:err`,
        label: `Error: ${err.message}`,
        kind: 'error',
        hasChildren: false,
        database: '',
        schema: '',
        name: '',
      }]);
    } finally {
      entry.loading.delete(nodeId);
    }
  }

  async _toggleNode(entry, nodeId) {
    if (nodeId === '') {
      entry.expanded = !entry.expanded;
      if (entry.expanded && !entry.children.has('')) {
        await this._loadChildren(entry, '');
      }
      this.render();
      return;
    }
    if (entry.expandedNodes.has(nodeId)) {
      entry.expandedNodes.delete(nodeId);
      this.render();
      return;
    }
    entry.expandedNodes.add(nodeId);
    if (!entry.children.has(nodeId)) {
      this.render();
      await this._loadChildren(entry, nodeId);
    }
    this.render();
  }

  render() {
    this.treeEl.innerHTML = '';
    if (this.servers.length === 0) {
      const empty = document.createElement('div');
      empty.className = 'oe-empty';
      empty.innerHTML = 'No servers connected.<br />Click <strong>Connect...</strong> to add SQL Server, PostgreSQL, or Oracle.';
      this.treeEl.appendChild(empty);
      return;
    }

    const filter = this.filterEl.value.trim().toLowerCase();
    const frag = document.createDocumentFragment();

    for (const entry of this.servers) {
      const sum = entry.summary;
      const srvRow = this._buildRow({
        depth: 0,
        key: `${sum.id}::`,
        label: `${sum.label} (${sum.serverVersion || sum.dialect})`,
        dialect: sum.dialect,
        env: sum.env || '',
        envColor: sum.envColor || '',
        readOnly: Boolean(sum.readOnly),
        unlocked: Boolean(sum.unlocked),
        kind: 'server',
        hasChildren: true,
        expanded: entry.expanded,
        onToggle: () => this._toggleNode(entry, ''),
        onSelect: () => {
          this.selectedKey = `${sum.id}::`;
          this.render();
        },
        onDblClick: () => this._toggleNode(entry, ''),
        onContextMenu: (e) => this._openMenu(e, entry, null),
      });
      frag.appendChild(srvRow);

      if (entry.expanded) {
        this._renderBranch(frag, entry, '', 1, filter);
      }
    }
    this.treeEl.appendChild(frag);
  }

  _renderBranch(frag, entry, parentId, depth, filter) {
    if (entry.loading.has(parentId) && !entry.children.has(parentId)) {
      const loading = document.createElement('div');
      loading.className = 'oe-row';
      loading.style.paddingLeft = `${depth * 14 + 22}px`;
      loading.textContent = 'Loading...';
      frag.appendChild(loading);
      return;
    }
    const list = entry.children.get(parentId) || [];
    for (const node of list) {
      const isExpanded = entry.expandedNodes.has(node.id);
      const isLeaf = !node.hasChildren;
      if (filter && isLeaf && !node.label.toLowerCase().includes(filter)) {
        continue;
      }
      const key = `${entry.summary.id}::${node.id}`;
      const row = this._buildRow({
        depth,
        key,
        label: node.label,
        dialect: null,
        kind: node.kind,
        hasChildren: node.hasChildren,
        expanded: isExpanded,
        onToggle: () => {
          if (node.hasChildren) this._toggleNode(entry, node.id);
        },
        onSelect: () => {
          this.selectedKey = key;
          this.render();
        },
        onDblClick: () => {
          if (node.hasChildren) this._toggleNode(entry, node.id);
          if (node.kind === 'table' || node.kind === 'view') {
            this.onScript(entry.summary.id, {
              op: 'select',
              kind: node.kind,
              db: node.database,
              schema: node.schema,
              name: node.name,
            });
          }
        },
        onContextMenu: (e) => this._openMenu(e, entry, node),
      });
      frag.appendChild(row);

      if (node.hasChildren && isExpanded) {
        this._renderBranch(frag, entry, node.id, depth + 1, filter);
      }
    }
  }

  _buildRow({ depth, key, label, dialect, env = '', envColor = '', readOnly = false, unlocked = false, kind, hasChildren, expanded, onToggle, onSelect, onDblClick, onContextMenu }) {
    const row = document.createElement('div');
    row.className = 'oe-row' + (this.selectedKey === key ? ' selected' : '');
    row.style.paddingLeft = `${depth * 14 + 6}px`;
    row.setAttribute('role', 'treeitem');

    const twisty = document.createElement('span');
    twisty.className = 'oe-twisty';
    twisty.textContent = hasChildren ? (expanded ? '▾' : '▸') : '';
    twisty.addEventListener('click', (e) => {
      e.stopPropagation();
      onToggle();
    });
    row.appendChild(twisty);

    if (dialect) {
      const badge = document.createElement('span');
      badge.className = `oe-badge ${dialect}`;
      badge.textContent = DIALECT_TAG[dialect] || dialect;
      row.appendChild(badge);
    } else {
      const icon = document.createElement('span');
      icon.className = 'oe-icon';
      icon.textContent = KIND_ICON[kind] || '•';
      row.appendChild(icon);
    }

    if (env) {
      const eb = document.createElement('span');
      eb.className = 'oe-env-pill';
      eb.textContent = env;
      if (envColor) {
        eb.style.background = envColor;
        eb.style.color = '#ffffff';
      }
      row.appendChild(eb);
    }
    if (readOnly) {
      const ro = document.createElement('span');
      ro.className = 'oe-ro-icon';
      ro.textContent = unlocked ? '🔓' : '🔒';
      ro.title = unlocked ? 'Read-Only (writes unlocked)' : 'Read-Only locked';
      row.appendChild(ro);
    }

    const lbl = document.createElement('span');
    lbl.className = 'oe-lbl';
    lbl.textContent = label;
    lbl.title = label;
    row.appendChild(lbl);

    row.addEventListener('click', onSelect);
    row.addEventListener('dblclick', onDblClick);
    row.addEventListener('contextmenu', (e) => {
      e.preventDefault();
      e.stopPropagation();
      onSelect();
      onContextMenu(e);
    });
    return row;
  }

  _openMenu(e, entry, node) {
    const items = [];
    const srvId = entry.summary.id;
    const db = node?.database || entry.summary.database || '';

    items.push({ label: 'New Query', action: () => this.onNewQuery(srvId, db) });

    if (node && ['table', 'view', 'proc', 'func', 'pkg', 'seq'].includes(node.kind)) {
      items.push({ sep: true });
      if (node.kind === 'table' || node.kind === 'view') {
        items.push({
          label: 'Select Top 1000 Rows',
          action: () => this.onScript(srvId, { op: 'select', kind: node.kind, db: node.database, schema: node.schema, name: node.name }),
        });
      }
      items.push({
        label: 'Script as CREATE',
        action: () => this.onScript(srvId, { op: 'create', kind: node.kind, db: node.database, schema: node.schema, name: node.name }),
      });
      items.push({
        label: 'Script as DROP',
        action: () => this.onScript(srvId, { op: 'drop', kind: node.kind, db: node.database, schema: node.schema, name: node.name }),
      });
    }

    items.push({ sep: true });
    items.push({
      label: 'Refresh',
      action: () => {
        if (!node) return this.refreshSelected();
        entry.children.delete(node.id);
        entry.expandedNodes.add(node.id);
        return this._loadChildren(entry, node.id).then(() => this.render());
      },
    });
    if (!node) {
      items.push({ label: 'Disconnect', danger: true, action: () => this.onDisconnect(srvId) });
    }

    this.menuEl.innerHTML = '';
    for (const it of items) {
      if (it.sep) {
        const sep = document.createElement('div');
        sep.className = 'ctx-sep';
        this.menuEl.appendChild(sep);
        continue;
      }
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'ctx-item' + (it.danger ? ' danger' : '');
      btn.textContent = it.label;
      btn.addEventListener('click', () => {
        this._hideMenu();
        it.action();
      });
      this.menuEl.appendChild(btn);
    }

    const maxX = Math.max(8, window.innerWidth - 210);
    const maxY = Math.max(8, window.innerHeight - 220);
    this.menuEl.style.left = `${Math.min(e.clientX, maxX)}px`;
    this.menuEl.style.top = `${Math.min(e.clientY, maxY)}px`;
    this.menuEl.classList.remove('hidden');
  }

  _hideMenu() {
    this.menuEl.classList.add('hidden');
  }
}
