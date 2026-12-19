/* Static In-Browser Hypermedia Router for LexView Mail Demo (zero server needed!)
 * Serves standard https:// paths with HTTP Content-Type negotiation:
 *   - /mail/folders, /mail/{folder}/threads  -> text/lex-shell
 *   - /mail/messages/{id}                    -> text/lex-doc
 *   - *.lexw                                 -> application/lex-widget
 *   - /media/*.mp4                           -> video/mp4
 * Enforces slot expect="doc|shell|media" contracts for untrusted content isolation! */

const MESSAGES = {
  'msg-402': {
    folder: 'inbox', starred: true, sender: 'Elena Rostova', time: '10:04', badge: 'RFC',
    subject: 'LexView Surface Compositor v4',
    snippet: 'Strict protocol separation & logical borders landed.',
    doc: null, // loaded from ./demos/mail-msg-402.lexd
  },
  'msg-401': {
    folder: 'inbox', starred: true, sender: 'Marcus Chen', time: '09:41', badge: 'WASM',
    subject: 'WASM size budget check: under 150 KB',
    snippet: 'Freestanding wasm32-clang -Oz hits ~58 KB gzipped.',
    doc: `---
title: WASM size budget check: under 150 KB
published: 2026-12-19T09:41:00Z
tags: [wasm, performance, budget]
---

# WASM Size Budget Check: Under 150 KB

**From:** Marcus Chen \`marcus@lexview.dev\` — **To:** Core Engineering

The complete LexView compositor—including both \`LexShell\` and \`LexDoc\` parsers, deterministic layout, lossless binary TLV codec (\`0x23\`/\`0x24\`/\`0x25\`/\`0x39\`), post-layout frustum scheduler, Parnas module scope salting, logical RTL mirroring, \`<Def>\` template expansion, and full pointer/wheel/keyboard hit-testing—compiles to **under 150 KiB raw** (~58 KiB gzipped)!

> **The 30,000-Line Litmus Test:** Keeping userland widgets like the CAP simulator in isolated \`.lexw\` packages (\`application/lex-widget\` + \`integrity="sha256-..."\`) keeps the compositor kernel lean and fast.

## Binary Breakdown

- **Core Compositor (\`lexview.wasm\`):** < 150 KiB raw, ~58 KiB gzipped — includes both \`LexShell\` and \`LexDoc\` parsers, layout, TLV codec, and frustum scheduler.
- **CAP Simulator (\`cap-partition.lexw.wasm\`):** ~15 KiB raw, ~6.5 KiB gzipped — zero-network sandbox importing only \`wasm_trap\` and \`host_measure_text\`.
- **Steady-State Heap:** 0 bytes leaked across 250+ consecutive render frames.

\`\`\`sh
lexview/tools/build_wasm.sh lexview/engine/main.lxl -o lexview/web/lexview.wasm
\`\`\`
`,
  },
  'msg-399': {
    folder: 'inbox', starred: false, sender: 'Amina Al-Mansoor', time: '09:12', badge: 'RTL',
    subject: 'Logical RTL mirroring verification',
    snippet: 'Row order, border_end, and Popover bottom-start flip cleanly.',
    doc: `---
title: Logical RTL Mirroring Verification
published: 2026-12-19T09:12:00Z
tags: [i18n, rtl, layout]
---

# Logical RTL Mirroring Verification

**From:** Amina Al-Mansoor \`amina@lexview.dev\` — **To:** Core Engineering

Click the **RTL** toggle in the host bar above to watch the entire 3-pane Mail workspace mirror in a single layout pass—without a single duplicate stylesheet rule!

## Verified Logical Invariants

- **Row child flow:** Reverses automatically from right-to-left in the final positioning pass.
- **Directional borders:** \`border_end="subtle"\` flips cleanly from the right edge to the left edge.
- **Pane resize handle:** \`resize="end(260..520)"\` moves to the logical end edge and drags naturally in RTL.
- **Anchored Popover:** \`align="bottom-start"\` aligns flush to the right edge of the search input in RTL.
`,
  },
  'msg-398': {
    folder: 'inbox', starred: true, sender: 'Priya Nair', time: 'Yesterday', badge: 'HTTP/3',
    subject: 'QUIC stream multiplexing benchmarks',
    snippet: '0-RTT reconnect keeps scroll & focus intact in tunnels.',
    doc: `---
title: QUIC Stream Multiplexing Benchmarks
published: 2026-12-18T17:20:00Z
tags: [quic, http3, scheduler]
---

# QUIC Stream Multiplexing & Frustum Priorities

**From:** Priya Nair \`priya@lexview.dev\` — **To:** Core Engineering

Because deterministic layout resolves exact \`(abs_x, abs_y, comp_w, comp_h)\` geometry before child assets are fetched, the **Post-Layout Compositor Frustum Scheduler** maps every slot directly to RFC 9218 HTTP/3 urgency classes[^1]:

- **In Viewport (\`d == 0\`):** Images request at \`urgency = 1\` with exact \`req_w = ceil(comp_w * dpr)\`.
- **Near-Viewport Skirt (\`0 < d <= 1.5 * vh\`):** Streams open at \`urgency = 5, incremental = true\` (tightened to \`0.5 * vh\` on metered links!).
- **Far Off-Screen (\`d > 2.0 * vh\`):** Queued requests left behind by fast scrolling receive immediate \`CANCEL\`.
- **Hover Dwell (\`>= 80ms\`):** Speculative \`PREFETCH\` at \`urgency = 6\` unless \`ATTR_ACTION\` sets \`NO_PREFETCH (0x80)\`.

[^1]: Legacy markup hints (\`preload\`, \`loading\`, \`fetchpriority\`, \`srcset\`) are explicitly rejected by Red Line #6.
`,
  },
  'msg-395': {
    folder: 'inbox', starred: false, sender: 'Tomasz Kowalski', time: 'Dec 18', badge: '',
    subject: 'Nordic & Obsidian theme contrast audit',
    snippet: 'All text tokens exceed WCAG AA across 4 palettes.',
    doc: `---
title: Nordic & Obsidian Theme Contrast Audit
published: 2026-12-18T14:15:00Z
tags: [design, themes, accessibility]
---

# Theme Token Contrast Audit

**From:** Tomasz Kowalski \`tomasz@lexview.dev\` — **To:** Design System

All four built-in LexView palettes (*Slate*, *Obsidian*, *Nordic*, and *Sepia*) resolve in \`O(1)\` via indexed \`<Theme>\` tokens—zero CSS selector cascades!

- **Live Propagation:** Switching themes updates SDF quads, WebGL2 text runs, and mounted \`.lexw\` compute widgets simultaneously via \`lexw_set_theme(...)\`.
- **Zero Boundary Leakage:** Parent shells supply the ambient token table but never pierce \`<Module>\` internals.
`,
  },
  'msg-391': {
    folder: 'inbox', starred: false, sender: 'Sora Takahashi', time: 'Dec 17', badge: '.lexw',
    subject: 'Bedrock Test: .lexw widget sandbox ABI',
    snippet: 'Zero-network compute widgets inherit host theme tokens.',
    doc: `---
title: Bedrock Test — .lexw Widget Sandbox ABI
published: 2026-12-17T11:30:00Z
tags: [security, capabilities, lexw]
---

# The Bedrock Test: Zero-Network \`.lexw\` Widgets

**From:** Sora Takahashi \`sora@lexview.dev\` — **To:** Core Engineering

Switch to the **CAP Theorem (LexDoc)** demo in the top bar to interact with \`cap-partition.lexw.wasm\`—a real Lexell-compiled WebAssembly compute widget running inside an isolated scissor rect!

> **Red Line #5:** The host instantiates \`cap-partition.lexw.wasm\` with **ONLY** \`env.wasm_trap\` and \`env.host_measure_text\`. No \`fetch\`, no DOM, no cookies, no sibling memory access.
`,
  },
  'msg-386': {
    folder: 'inbox', starred: false, sender: 'David Okafor', time: 'Dec 16', badge: '',
    subject: 'Re: CAP partition demo slot ratio',
    snippet: 'Aspect 16:5 reserves exact height with zero layout shift.',
    doc: `---
title: Re: CAP Partition Demo Slot Ratio
published: 2026-12-16T16:40:00Z
tags: [cls, layout, cap]
---

# Aspect-Locked Slots & Zero Layout Shift

**From:** David Okafor \`david@lexview.dev\` — **To:** Core Engineering

Both \`<Image src="..." aspect="16:9" />\` in \`LexShell\` and \`![embed aspect=16:5]\` in \`LexDoc\` compute exact height in Pass 3A from \`comp_w * (aspect_h / aspect_w)\` before a single byte of payload arrives.

Even on a slow connection or with \`defer="click"\`, surrounding prose and scrollbars never jump by even a single pixel.
`,
  },
  'msg-382': {
    folder: 'inbox', starred: false, sender: 'Claire Moreau', time: 'Dec 15', badge: 'SEC',
    subject: 'Parnas module scope salting audit',
    snippet: 'Cross-module #id swaps cannot pierce child stream boundaries.',
    doc: `---
title: Parnas Module Scope Salting Audit
published: 2026-12-15T13:10:00Z
tags: [parnas, security, modules]
---

# Parnas Information Hiding & Scope Salting

**From:** Claire Moreau \`claire@lexview.dev\` — **To:** Security

Every \`<Mount module="...">\` receives a deterministic, non-zero \`ModuleScopeId\` salted by its parent scope.

- Internal \`#id\` lookups and \`<Popover anchor="...">\` resolution stay strictly within their owning \`ModuleScopeId\`.
- A hypermedia swap targeting \`#results\` in the root shell (\`scopeId = 0\`) can **never** collide with or pierce an \`id="results"\` inside \`folders\` or \`threads\`.
`,
  },
  'msg-379': {
    folder: 'inbox', starred: false, sender: 'Kenji Watanabe', time: 'Dec 14', badge: 'TLV',
    subject: 'Lossless TLV View Source round-trip',
    snippet: 'OP_LEAF_MOUNT (with expect) & OP_LEAF_IMAGE decode 1-to-1.',
    doc: `---
title: Lossless TLV View Source Round-Trip
published: 2026-12-14T09:50:00Z
tags: [tlv, protocol, view-source]
---

# Principle 7: Lossless Text / Binary Symmetry

**From:** Kenji Watanabe \`kenji@lexview.dev\` — **To:** Core Engineering

\`tlv.lxl\` encodes every \`LexShell\` document into compact binary TLV frames (\`OP_LEAF_MOUNT 0x23\` with \`expect:u8\`, \`OP_LEAF_IMAGE 0x24\`, \`OP_LEAF_FILE_INPUT 0x25\`, \`ATTR_ACTION 0x39\` with \`NO_PREFETCH 0x80\`) and decodes it back **1-to-1** to canonical human-readable \`.lexsh\` text via \`lv_encode_tlv()\` and \`lv_decode_tlv_to_text()\`.

Click **View Source / TLV** in the top host bar to inspect the live binary wire hex and lossless decoded \`.lexsh\` right inside your browser!
`,
  },
  'msg-501': {
    folder: 'sent', starred: false, sender: 'You -> Core Engineering', time: 'Dec 19', badge: 'SENT',
    subject: 'Stage 2 Milestone 1 Spec Sign-off',
    snippet: 'All 7 Red Lines and frustum scheduling rules verified.',
    doc: `---
title: Stage 2 Milestone 1 Spec Sign-off
published: 2026-12-19T08:30:00Z
tags: [sent, milestone-1]
---

# Stage 2 Milestone 1 Spec Sign-off

**From:** You — **To:** Core Engineering

Confirmed all Milestone 1 wire opcodes (\`0x23\`, \`0x24\`, \`0x39\`) and hot/cold arena invariants are in place. Ready for interactive demo review!
`,
  },
  'msg-502': {
    folder: 'sent', starred: false, sender: 'You -> Design Team', time: 'Dec 17', badge: '',
    subject: 'Sepia reading palette tuned for LexDoc',
    snippet: 'Warm paper background with deep espresso prose contrast.',
    doc: `---
title: Sepia Reading Palette Tuned for LexDoc
published: 2026-12-17T15:00:00Z
tags: [sent, sepia, typography]
---

# Sepia Reading Palette Tuned

**From:** You — **To:** Design Team

Try switching the host bar theme to **Sepia** while reading long \`LexDoc\` articles—the warm paper tone and margin rail aside cards look great at 110% reader scale.
`,
  },
  'msg-601': {
    folder: 'drafts', starred: false, sender: 'Draft -> RFC Mailing List', time: 'Draft', badge: 'DRAFT',
    subject: 'Draft: VirtualScroll windowed range emitter',
    snippet: 'Windowed 100k-row list with O(visible) layout passes.',
    doc: `---
title: Draft — VirtualScroll Windowed Range Emitter
published: 2026-12-19T10:00:00Z
tags: [draft, rfc, virtual-scroll]
---

# Draft: VirtualScroll Windowed Range Emitter

**Status:** Draft (unsent)

Next milestone explores \`<VirtualScroll>\` emitting visible index windows over QUIC streams so 100,000-row datasets render with \`O(visible)\` flat quads and zero DOM nodes.
`,
  },
  'msg-602': {
    folder: 'drafts', starred: false, sender: 'Draft -> Security Review', time: 'Draft', badge: 'DRAFT',
    subject: 'Draft: Capability tokens for offline journal',
    snippet: 'Explicit epoch_seq journal handles without ambient storage.',
    doc: `---
title: Draft — Capability Tokens for Offline Journal
published: 2026-12-18T19:00:00Z
tags: [draft, security, offline]
---

# Draft: Offline Journal Capabilities

**Status:** Draft (unsent)

Following Red Line #5, offline storage is never ambient global \`localStorage\`—every stream explicitly receives a scoped \`epoch_seq\` journal capability from the compositor host.
`,
  },
};

function escXml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&apos;' }[c]));
}

export class DemoBackend {
  constructor() {
    this.cache = {};
    this.sentCounter = 700;
  }

  async fetchStatic(url) {
    if (this.cache[url]) return this.cache[url];
    const r = await fetch(url);
    if (!r.ok) throw new Error(`Failed to fetch ${url}`);
    const txt = await r.text();
    this.cache[url] = txt;
    return txt;
  }

  listForFolder(folder) {
    const entries = Object.entries(MESSAGES);
    if (folder === 'starred') return entries.filter(([, m]) => m.starred);
    if (folder === 'sent') return entries.filter(([, m]) => m.folder === 'sent');
    if (folder === 'drafts') return entries.filter(([, m]) => m.folder === 'drafts');
    if (folder === 'lbl-eng') return entries.filter(([id]) => ['msg-402', 'msg-401', 'msg-398', 'msg-391', 'msg-382'].includes(id));
    if (folder === 'lbl-design') return entries.filter(([id]) => ['msg-399', 'msg-395', 'msg-386'].includes(id));
    if (folder === 'lbl-rfcs') return entries.filter(([id]) => ['msg-402', 'msg-379'].includes(id));
    if (folder === 'archive' || folder === 'trash') return entries.filter(([id]) => ['msg-379'].includes(id));
    return entries.filter(([, m]) => m.folder === 'inbox');
  }

  firstThreadForFolder(folder) {
    const list = this.listForFolder(folder);
    return list.length > 0 ? list[0][0] : 'msg-402';
  }

  validateExpect(expect, contentType) {
    if (!expect || expect === 'any') return null;
    if (expect === 'doc' && contentType !== 'text/lex-doc' && contentType !== 'application/lex-doc') {
      return `expect="doc" rejected response Content-Type "${contentType}" (requires text/lex-doc)`;
    }
    if (expect === 'shell' && contentType !== 'text/lex-shell' && contentType !== 'application/lex-shell') {
      return `expect="shell" rejected response Content-Type "${contentType}" (requires text/lex-shell or application/lex-shell)`;
    }
    if (expect === 'media' && !contentType.startsWith('video/') && !contentType.startsWith('audio/') && contentType !== 'application/moq-track') {
      return `expect="media" rejected response Content-Type "${contentType}" (requires video/*, audio/*, or application/moq-track)`;
    }
    return null;
  }

  _pack(contentType, body, expect) {
    const err = this.validateExpect(expect, contentType);
    if (err) {
      return { ok: false, rejected: true, status: 415, contentType, expected: expect, error: err, body: '', text: '' };
    }
    const kind = contentType === 'text/lex-shell' || contentType === 'application/lex-shell' ? 1
      : contentType === 'text/lex-doc' || contentType === 'application/lex-doc' ? 2
      : contentType === 'application/lex-widget' ? 3 : 4;
    return { ok: true, rejected: false, status: 200, contentType, kind, body, text: body };
  }

  async getStream(uri, opts = {}) {
    const expect = opts.expect || 'any';
    if (uri === '/mail/folders') {
      return this._pack('text/lex-shell', await this.fetchStatic('./demos/mail-folders.lexsh'), expect);
    }
    if (uri === '/mail/inbox/threads') {
      return this._pack('text/lex-shell', await this.fetchStatic('./demos/mail-threads-inbox.lexsh'), expect);
    }
    if (uri.startsWith('/mail/') && uri.endsWith('/threads')) {
      const folder = uri.slice('/mail/'.length, -'/threads'.length);
      return this._pack('text/lex-shell', this.buildThreadsShell(folder), expect);
    }
    if (uri === '/mail/messages/spoofed-shell') {
      // Malicious or misconfigured endpoint attempting to inject LexShell UI into a doc-only reader slot!
      return this._pack('text/lex-shell', '<Col><Button variant="danger" label="Spoofed Chrome" /></Col>', expect);
    }
    if (uri.startsWith('/mail/messages/')) {
      const id = uri.slice('/mail/messages/'.length);
      if (id === 'msg-402') {
        return this._pack('text/lex-doc', await this.fetchStatic('./demos/mail-msg-402.lexd'), expect);
      }
      const msg = MESSAGES[id];
      if (msg && msg.doc) return this._pack('text/lex-doc', msg.doc, expect);
      return this._pack('text/lex-doc', `# Message ${id}\n\nNo content available.`, expect);
    }
    if (uri.endsWith('.lexw')) {
      return this._pack('application/lex-widget', './widgets/cap-partition.lexw.wasm', expect);
    }
    if ((uri.startsWith('/media/') || uri.startsWith('./media/')) && uri.endsWith('.mp4')) {
      return this._pack('video/mp4', uri, expect);
    }
    return null;
  }

  buildThreadsShell(folder) {
    const list = this.listForFolder(folder);
    const titleMap = {
      inbox: 'Inbox', starred: 'Starred', sent: 'Sent', drafts: 'Drafts',
      archive: 'Archive', trash: 'Trash',
      'lbl-eng': 'Engineering', 'lbl-design': 'Design System', 'lbl-rfcs': 'RFCs',
    };
    const title = titleMap[folder] || folder;
    const rows = list.map(([id, m], idx) => {
      const tcol = idx === 0 ? 'accent' : 'text-dim';
      const badge = m.badge ? `\n      <Badge variant="primary" label="${escXml(m.badge)}" />\n    ` : '';
      return `    <ThreadRow id="${escXml(id)}" sender="${escXml(m.sender)}" time="${escXml(m.time)}" time_color="${tcol}"
               subject="${escXml(m.subject)}" snippet="${escXml(m.snippet)}">${badge}</ThreadRow>`;
    }).join('\n');

    return `<Col w="grow" h="grow">
  <Def name="ThreadRow">
    <Item id="{id}" pad="3" h="fit">
      <Col w="grow" gap="1">
        <Row w="grow" align="center" gap="2">
          <Text weight="semibold" size="sm">{sender}</Text>
          <Slot />
          <Spacer w="grow(1)" />
          <Text size="xs" color="{time_color}">{time}</Text>
        </Row>
        <Text weight="semibold" size="sm">{subject}</Text>
        <Text size="xs" color="text-muted">{snippet}</Text>
      </Col>
    </Item>
  </Def>
  <Row h="fixed(40)" pad="0 4" align="center" bg="surface" border_b="subtle">
    <Text weight="semibold" size="sm">${escXml(title)}</Text>
    <Spacer w="grow(1)" />
    <Text size="xs" color="text-dim">${list.length} threads</Text>
  </Row>
  <Scroll id="thread-list" w="grow" h="grow(1)" pad="2" gap="1">
${rows}
  </Scroll>
</Col>`;
  }

  searchFragment(query) {
    const q = String(query || '').trim().toLowerCase();
    const matches = Object.entries(MESSAGES).filter(([id, m]) => {
      if (!q) return true;
      return id.toLowerCase().includes(q) ||
        m.sender.toLowerCase().includes(q) ||
        m.subject.toLowerCase().includes(q) ||
        m.snippet.toLowerCase().includes(q) ||
        m.folder.toLowerCase().includes(q);
    }).slice(0, 6);

    if (matches.length === 0) {
      return `<Col gap="1"><Row pad="3"><Text size="sm" color="text-muted">No messages matching "${escXml(query)}"</Text></Row></Col>`;
    }
    const items = matches.map(([id, m]) => `  <Item id="${escXml(id)}" pad="2 3">
    <Col gap="1">
      <Text weight="semibold" size="sm">${escXml(m.subject)}</Text>
      <Text size="xs" color="text-muted">${escXml(m.sender)} — ${escXml(m.folder)}</Text>
    </Col>
  </Item>`).join('\n');
    return `<Col gap="1">\n${items}\n</Col>`;
  }

  addSentMessage(to, subject) {
    const id = `msg-${++this.sentCounter}`;
    MESSAGES[id] = {
      folder: 'sent', starred: false,
      sender: `You -> ${to}`, time: 'Just now', badge: 'NEW',
      subject: subject || 'New LexDoc Message',
      snippet: 'Composed live inside LexView without a full shell reload.',
      doc: `---\ntitle: ${subject}\npublished: 2026-12-19T10:15:00Z\ntags: [sent, live-compose]\n---\n\n# ${subject}\n\n**From:** You — **To:** ${to}\n\nSent directly from the LexView Compose popover without reloading the outer shell.\n`,
    };
    return id;
  }
}
