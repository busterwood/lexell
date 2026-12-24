# What If We Started Over? Rethinking the Web Beyond HTML, CSS, and the DOM

When Tim Berners-Lee proposed the World Wide Web in 1989, he gave computing one of its finest ideas: **zero-install universal information delivery**. You clicked an address, a stream of plain text arrived over a wire, and your computer rendered a readable document linked to other documents across the globe. One engineer could hold the entire specification in their head over a weekend.

Thirty-five years later, the web platform has grown so vast that no single human can reasonably hold all of HTML, CSS, the DOM, and browser security quirks in their head. Chromium now exceeds **40 million lines of code** across its repository. Even ambitious clean-room browsers like Ladybird—which shipped its first public alpha in late 2026—still require hundreds of thousands of lines of Rust and C++ simply to re-implement decades of legacy specifications and undocumented editing quirks.

![Engine Codebase Scale vs LexView Target](./assets/01-codebase-scale.svg)

That complexity isn't there because drawing text, buttons, and video on a modern GPU is inherently unfathomable. It is there because **we forced a 1991 academic paper viewer to mutate into a universal application operating system—without allowing it to shed its historical mistakes.**

---

## 1. Where Did We Go Wrong?

The web didn't turn into geological sediment overnight. Four compounding compromises drove the explosion:

* **Stuffing Applications Inside a Document.** Early HTML knew about paragraphs, headings, and links. When developers needed interactive software—webmail, trading blotters, dashboards—there was no application layout protocol alongside HTML. We hijacked `<table>` tags, abused CSS `float` (invented so prose could wrap around a magazine photo), and eventually bolted Flexbox and Grid directly onto the same node tree as flowing paragraphs and margin collapsing. Every new layout mode had to interact with every old one.
* **The "Don't Break 1996" Ratchet.** In most branches of engineering, obsolete mechanisms are deprecated and retired. On the web, early bugs from Netscape and Internet Explorer—and hardcoded physical screen directions like `margin-left` that broke Right-to-Left languages—had to be supported indefinitely alongside their modern replacements.
* **Global Everything by Default.** CSS styles cascade globally, IDs share one flat namespace, and any script loaded on a page traditionally gained wide authority to reach into input boxes and mutate arbitrary nodes.
* **1995 Network Assumptions.** Built for ephemeral connections over 14.4k modems, the browser bolted on ambient domain cookies, heavy client-side JavaScript state caches, and later an entire parallel telecom stack (WebRTC) just to handle live audio and video—even though modern devices have unified-memory GPUs and persistent, multiplexed QUIC (HTTP/3) streams.

![Inverting the Hierarchy: Document Soup vs Recursive Surface Slots](./assets/02-inverted-hierarchy.svg)

---

## 2. `node_modules` and Build Pipelines as Forensic Evidence

Developers didn't wake up wanting to install forty libraries, a static-site generator, and three build compilers just to publish documentation or render a searchable table. Much of the modern web toolchain acts as a **compensatory layer** patching missing primitives in the browser substrate (specific stacks vary across teams and workloads):

| What Teams Commonly Install | The Browser Flaw It Compensates For |
|---|---|
| **React, Vue, Svelte** | Direct DOM mutations lose cursor focus and scroll state; raw HTML lacks clean scoped component reuse. |
| **Tailwind CSS & CSS-in-JS** | Global CSS cascades leak across teams, specificity turns into turf wars, and design token scales aren't native. |
| **Radix UI, React Aria, Floating UI** | Native HTML widgets are hard to style, miss comboboxes/tabs, and clip dropdowns inside scrolling boxes. |
| **Redux, Zustand, TanStack Query** | Synchronizing a header badge, a sidebar, and a form over stateless HTTP requires manual caches and spinners. |
| **React Router & SPA Frameworks** | Standard links destroy the entire window and flash white instead of swapping just the content pane that changed. |
| **AG Grid & TanStack Virtual** | Putting 50,000 rows in an HTML table stalls memory and layout because the DOM has no windowed scroll atom. |
| **ProseMirror, TipTap, Lexical** | Browser `contenteditable` fields produce inconsistent tag soup across engines when pasting or editing rich text. |
| **Hugo, Astro, MDX & CMS Themes** | Browsers can't render clean prose markup directly, forcing complex Markdown-to-HTML transpilation and navbar stitching on every edit. |
| **`date-fns`, `i18next`, RTL PostCSS** | Servers ship raw strings without session-level locale negotiation, and physical CSS (`left`/`right`) breaks Arabic and Hebrew mirroring. |
| **`<picture srcset>`, `loading="lazy"`, `<link rel="preload">`** | Browsers parse assets before knowing box sizes, forcing authors to hand-tune breakpoints and fetch priorities; `LexView` solves exact pixel widths *before* requesting media streams, fetching visible assets first at exact target DPI and holding off-screen images until scrolled near view. |

![Collapsing the Authoring Stack](./assets/05-stack-comparison.svg)

---

## 3. Starting Fresh: The Web Is Actually Three Different Things

If we keep everything the original web got right—**URLs, instant zero-install delivery, hyperlinking, and strict sandboxing**—while designing for modern GPUs and multiplexed HTTP/3 streams, a clean separation appears.

What we call "a web page" was rarely a single medium. In practice, it spans **three distinct jobs** that fit three small, focused contracts—mounted side by side inside a lightweight **Networked Surface Compositor**:

![Three Focused Contracts](./assets/03-three-protocols.svg)

1. **`LexShell` (Spatial Workspace & Structured UI):** Built for persistent toolbars, newspaper front pages, forms, popovers, and windowed lists. The kernel stays small (~10 core layout and input atoms) using deterministic box/track constraints, logical `start`/`end` coordinates, black-box module boundaries, and native hypermedia swaps without client JavaScript.
2. **`LexDoc` (The Knowledge & Prose Ribbon):** Built for Wikipedia, news articles, blogs, documentation, and books. Raw `.lexd` prose streams render directly in the client with **zero Markdown-to-HTML build step**—and **the human reader** holds final say over typography, text scale, dark mode, and reading comfort.
3. **`Media` & `.lexw` Widgets (Bidirectional Streams & Fenced Compute):** Built for video playback, live audio/video conferencing over QUIC pub/sub tracks, and reusable userland controls (data grids, rich-text editors, charts, date pickers, spreadsheets). Pushing specialized controls into capability-locked `.lexw` packages keeps the core engine small and durable.

Instead of forcing a text document to own the entire application window, we invert the root hierarchy: **the outer window is a spatial shell, and any surface can delegate a fenced sub-rectangle back to the compositor.**

> **Wait—does separating protocols mean you can't put a video, a live chart, or an interactive poll in the middle of an article?**
> Not at all. Separation applies to **parsers and styling rules**, not visual nesting. When a `LexDoc` article includes `![video aspect=16:9](/media/keynote.mp4)` between two paragraphs, the document engine only needs to know one thing: *"reserve a `width × 9/16` blank rectangle in the vertical reading flow."* It hands those exact pixel coordinates to the compositor, which renders the hardware video decoder (or `.lexw` widget, or `LexShell` mini-form) right inside that moving scroll window—with no layout shift when it loads and no CSS or script leakage in either direction.

---

## 4. What Authors Actually Write

In this converged design, stylesheets, Markdown-to-HTML static site generators, Virtual DOM libraries, and manual state caches step out of everyday authoring. Here is the interface a third-party writer or developer interacts with.

![Anatomy of a Composed Workspace](./assets/04-workspace-anatomy.svg)

### A. Publishing Knowledge (`LexDoc` — Zero-Build Semantic Prose)

Writers publishing articles, encyclopedias, or documentation drop plain `.lexd` files onto any static HTTP/3 server—no `remark`/`rehype` transpilers, no MDX bundlers, and no 5,000-page rebuilds when changing a header link. A single 30-line `site.lexsh` shell frames the navigation once, while `.lexd` files carry standard frontmatter, responsive margin notes (`aside`), hoverable citations, math, tables, and sealed interactive embeds:

```markdown
---
title: The CAP Theorem
published: 2026-12-19T10:00:00Z
tags: [distributed-systems, consensus]
---

# The CAP Theorem

In distributed systems, the **CAP theorem**—formulated by
[Eric Brewer](/wiki/Eric_Brewer "preview=/wiki/Eric_Brewer?card")—states that a
distributed store typically provides at most two of three guarantees during a
network partition[^1].

::: aside "At a Glance"
- **Proposed:** 2000 (PODC Keynote)
- **Formal Proof:** Seth Gilbert & Nancy Lynch (2002)
:::

## Trade-offs Under Partition

When a link drops between nodes, designers choose between rejecting stale
operations (consistency) or serving local state (availability):

$$P \implies \neg (C \land A)$$

Try triggering a simulated partition across two live nodes below:

![embed aspect=16:5 integrity="sha256-4a89f0..."](https://cdn.example.org/sim/cap-partition.lexw)

[^1]: Brewer, E. A. (2000). *Towards robust distributed systems.*
```

* **Reader sovereignty with editorial hints:** Publishers can suggest brand accent tokens or headline fonts, while the reader's client retains override control for high-contrast palettes, dyslexia-friendly fonts, and text zoom without breaking layout.
* **Continuous reading physics:** Multi-paragraph selection, mixed Left-to-Right / Right-to-Left (BiDi) text shaping, fast `Ctrl+F`, and responsive `aside` blocks (a margin rail on desktop, stacked inline on mobile) work out of the box.

---

### B. Building Applications (`LexShell` — Four Sizing Rules, Logical Coordinates & Native Hypermedia)

For interactive software—webmail, newspaper front pages, operations blotters—authors emit `LexShell` from any backend language (Go, Rust, Java, Python, TypeScript, or Lexell).

Every container (`Row`, `Col`, `Stack`, `Grid`, `Scroll`, `VirtualScroll`) uses **four predictable sizing primitives** (`fixed`, `fit`, `grow`, and `%`), optional `wrap`, and **logical coordinates** (`start` and `end` rather than physical `left` and `right`). Attributes bind strictly to flat `<Param>` keys with **zero client-side expression scripting**, and Right-to-Left mirroring for Arabic or Hebrew happens automatically in the layout pass:

```xml
<Shell dir="col" w="grow" h="grow" theme="slate">
  <!-- Flat, URL-synchronized state parameters (no scripting DSL in markup) -->
  <Param name="folder" value="inbox" url="path" history="push" />
  <Param name="thread" value="msg-402" url="query" history="push" />
  <Param name="search_open" value="false" />

  <!-- Persistent Top Chrome (Stays live across navigation without full reloads) -->
  <Row h="fixed(48)" pad="0 4" gap="3" align="center" bg="surface-raised">
    <Text weight="bold">Mail</Text>

    <Input id="q" w="fixed(320)" placeholder="Search messages..."
           on:focus="set(search_open = true)"
           trigger="input delay:120ms" concurrency="latest"
           get="/mail/search?q={q}" target="#results" swap="replace" />

    <Spacer w="grow(1)" />
    <Text format="datetime:short" color="text-muted">2026-12-19T10:05:00Z</Text>
    <Button variant="primary" label="Compose" action="open(#compose_modal)" />
  </Row>

  <!-- First-class Popover: avoids parent clipping, auto-flips at screen edges & mirrors in RTL -->
  <Popover open="{search_open}" anchor="q" align="bottom-start" w="match-anchor" dismiss="light">
    <Scroll id="results" h="fit(0..320)" arrow_nav="vertical"
            on:pick="set(thread = event.id); set(search_open = false)" />
  </Popover>

  <!-- Multi-Pane Workspace Using Logical Borders (border_end mirrors automatically in RTL) -->
  <Row w="grow" h="grow(1)">
    <Viewport w="fixed(220)" h="grow" border_end="subtle">
      <Mount module="folders" src="/mail/folders"
             bind:active="{folder}" on:select="set(folder = event.id)" />
    </Viewport>

    <Viewport w="fixed(360)" resize="end(260..520)" h="grow" border_end="subtle">
      <Mount module="threads" src="/mail/{folder}/threads"
             bind:selected="{thread}" on:select="set(thread = event.id)" />
    </Viewport>

    <!-- Message Body mounts a script-free LexDoc reading stream (strict Content-Type: text/lex-doc) -->
    <Viewport w="grow(1)" h="grow">
      <Mount slot="reader" src="/mail/messages/{thread}" expect="doc" />
    </Viewport>
  </Row>
</Shell>
```

---

### C. Keeping the Kernel Tiny via Composable Components (`<Def>`, `<Module>`, and `.lexw`)

To avoid repeating the W3C mistake of baking hundreds of complex widgets into the browser engine, `LexView` enforces a strict **Bedrock Rule**: *if a control can be built safely at high frame rates out of core atoms, it lives in userland components, not the kernel.*

1. **Reusable UI Templates (`<Def>`):** Define custom cards, tabs, or table rows once out of `Row`/`Col`/`Text` with typed `props` and `<Slot>` projection—transmitting compact invocations over the wire.
2. **Encapsulated Black-Box Panes (`<Module>`):** Each mounted feature hides its internal `#id`s completely, using `<VirtualScroll>` to stream 100,000-item slices effortlessly while communicating upward strictly via semantic `exports` signals.
3. **Packaged Userland Controls (`.lexw` Widgets):** Rich block editors (outputting clean `.lexd` for CMS workflows), financial data grids, candlestick charts, diagram renderers, fiscal date pickers, and spreadsheets ship over standard HTTPS as precompiled, language-neutral WebAssembly (`wasm32`) `application/lex-widget` binaries paired with subresource hash verification (`https://cdn.example.org/ui/rich-editor.lexw` + `integrity="sha256-..."`). Content-addressed cross-origin caching keys directly off the verified SHA-256 digest; widgets inherit `<Theme>` and host locale hooks, participate natively in `<Form>` submissions and OS IME/accessibility trees, and run inside a zero-network sandbox.

*(See [`core-principles.md`](./core-principles.md) for the seven architectural red lines governing what is permanently barred from the core runtime.)*

---

## 5. Reality Check: Does This Cover the Real Web?

A fair question for a minimal architecture is whether ~10 UI atoms, a prose ribbon, and `.lexw` sandboxes cover demanding real-world sites. Here is how major web archetypes decompose across the three contracts:

| Website Archetype | How It Maps onto `LexView` | Why It Simplifies the Legacy Stack |
|---|---|---|
| **Docs, Blogs & Wikis** *(Wikipedia, MDN, Static Sites)* | Raw **`.lexd` (`LexDoc`)** files served directly inside a persistent `site.lexsh` shell + declarative directory manifest. | Eliminates Hugo/Astro/MDX Markdown-to-HTML build pipelines while giving readers continuous selection, hover citations, and instant page swaps. |
| **Newspapers & Media** *(The Guardian, NYT)* | **`LexShell` `<Grid>`** + `wrap` tracks for the asymmetric broadsheet **Front Page**, routing clicks into **`LexDoc` Articles**. | Editorial hierarchy gets crisp 2D grids on the front page and distraction-free reading on articles—while fixed-height sponsorship `<Viewport>` slots can't jump text or run tracking scripts. |
| **Video Calls & Live Streams** *(Zoom, Teams, YouTube)* | **`LexShell`** tile grid + standard `video/*`, `audio/*`, or HTTP/3 Extended `CONNECT` / `WebTransport` tracks (`application/moq-track`) over `https://` (aligned with IETF Media over QUIC / MOQT). | Replaces WebRTC's heavy SDP/ICE/STUN stack with one multiplexed QUIC connection over standard HTTPS, geometry-driven video track resolution, and compositor-enforced `<CaptureToggle>` hardware mute switches. |
| **Dense Enterprise Apps** *(Gmail, Trading Blotters)* | **`LexShell`** `<VirtualScroll>` + optimistic `<Form>` edits + reusable `.lexw` data-grid / rich-editor widgets. | 100,000-row windowed scrolling at native refresh rates with dirty-field protection during live server pushes and no Virtual DOM overhead. |
| **Marketplaces & Retail** *(Amazon, eBay)* | **`LexShell`** faceted search (`<VirtualScroll>` + `wrap` product cards), live QUIC auction/stock pushes (`If-Match` bid guards), opaque cross-origin `<Mount>` for 3DS/payment challenges, and **`LexDoc`** slots for untrusted seller descriptions. | Sellers get rich headings, spec tables, and photos inside `LexDoc` while structurally unable to run scripts, plant tracking pixels, or break surrounding marketplace chrome. |
| **Heavy Local Engines** *(Google Sheets, Figma, CAD)* | Thin **`LexShell`** toolbar wrapping a **`.lexw` compute surface** with direct 2D/GPU vector buffers and native OS IME/accessibility hooks. | Millisecond local formula/vector math straight to the GPU—avoiding the hidden `<textarea>` and fake side-DOM hacks canvas apps rely on today. |

---

## 6. Hard Questions Sceptics Rightly Ask

### "Why can't I write `.lexw` widgets in JavaScript (and why precompiled WebAssembly)?"
`LexShell` (`.lexsh`) and `LexDoc` (`.lexd`) are interpreted directly by `LexView` because they are **pure, non-Turing-complete data**—no loops, expressions, or scripting runtime required. Once a custom component needs real algorithmic compute (a Mermaid diagram layout engine, chart, spreadsheet, or interactive canvas), executing raw JavaScript on the client would recreate the exact problem `LexView` is trying to solve:
* **No embedded JS engine in native clients:** Today's browser demo runs inside Chrome/Safari/Firefox where JavaScript already exists, but a standalone native `LexView` client targets ~20k–30k lines of code. Accepting raw JavaScript in `.lexw` would force every native client to ship, optimize, and constantly patch a full ECMAScript parser, JIT compiler, and garbage collector.
* **Capability sandboxing by construction:** JavaScript has ambient authority by default (`window`, `document`, `fetch`, global prototypes), so isolating untrusted JS requires heavy cross-origin `<iframe>` processes and `postMessage` serialization. A `.lexw` WebAssembly module runs in its own isolated linear memory with a tiny explicit import table (just `wasm_trap` and `host_measure_text` by default)—structurally unable to touch cookies, the network, or sibling form fields while writing zero-copy GPU command buffers at 120 Hz with no GC pauses.
* **What about JS/TS developers?** First, ~90% of typical web glue JavaScript (tabs, popovers, debounced search-as-you-type with request cancellation, URL state, optimistic forms, live server push, themes, and RTL) is already declarative in `.lexsh` and `<Def>` templates—no `.lexw` needed. Second, `.lexw` is a **language-neutral `wasm32` ABI**, not a Lexell-only format: authors can write widgets in Lexell, Rust, Zig, C, TypeScript-like AssemblyScript, or even JS-to-WASM toolchains (where *only that widget* pays its runtime cost inside its own sandbox, rather than forcing every client and page on the web to carry a JS engine forever).

### "What about web security—XSS, CSRF, CORS, and supply-chain skimming?"
Much of browser security complexity stems from two 1990s choices: **mixing executable code inside data markup** and **attaching cookies automatically to every request (ambient authority)**.
* **Script Injection (XSS):** `LexDoc` and `LexShell` contain no script tags, attribute expression evaluators, or `eval` opcodes, so untrusted text rendered into a label cannot wake up a client scripting engine. (Server SDKs emit binary tokens or typed AST builders—like parameterized SQL—so raw string concatenation cannot inject rogue hypermedia buttons.)
* **CSRF & CORS:** There are no ambient domain cookies. Session capabilities belong strictly to an authenticated QUIC stream and aren't attached automatically when mounting third-party panes, removing the root mechanism behind classic CSRF and most CORS preflight hurdles.
* **Supply-Chain Skimming & Clickjacking:** A third-party `.lexw` date picker, chart, or rich-text editor has no network socket capability and cannot inspect sibling password or payment fields. Cross-origin `<Mount>` slots are opaque scissor rectangles owned by the compositor to block invisible clickjacking overlays, while unprivileged `<Popover>` menus stay visually tethered to their anchor.

### "If UI actions talk to a server stream, won't slow mobile links or tunnels break it?"
Only domain data fetches hit the network—which a React SPA also fetches as JSON. Immediate interaction physics—high-refresh-rate scrolling, text editing, input masks, local `<Param>` toggles, popover navigation, and optimistic pending states—run locally in the client compositor without waiting on a round trip. When a train enters a tunnel, each stream caches its retained state at a monotonic sequence number (`epoch_seq`), queues user form intents locally, and reconciles when QUIC reconnects.

### "How do internationalization and CMS workflows work?"
When `LexView` opens a QUIC session, it negotiates the user's preferred locale chain, timezone, and text direction at the transport layer. Servers stream translated strings directly (keeping pluralization dictionaries on the server rather than in client JSON bundles), while `LexShell`'s logical `start`/`end` coordinates mirror Right-to-Left layouts automatically. For non-technical CMS authors, a visual `.lexw` block editor outputs clean, canonical `.lexd` files directly on form submit—shrinking a CMS backend to simple storage and auth.

### "Do we lose 'View Source', search indexing, and Accessibility?"
`LexShell` and `LexDoc` maintain a **1-to-1 equivalence** between human-readable text (`.lexsh` / `.lexd`) and compact binary wire frames. Pressing *View Source* formats clean, readable markup—far clearer than minified bundler output. And unlike raw pixel canvases (such as Flash), `LexDoc` and `LexShell` enforce strict structural semantics, allowing the compositor to project native OS screen-reader trees and crisp DPI scaling automatically.

### "Won't commercial sites hate flipping control back to the user?"
Candidly: sites whose business model relies on coercive dark patterns, scroll hijacking, pop-under interstitials, and third-party surveillance scripts probably *won't* adopt `LexDoc` voluntarily. That refusal is a feature, not a bug—it proves the boundary actually restores the browser's original role as a **User Agent** acting on the human's behalf. Even so, real-world adoption has three strong commercial drivers:
* **Storefronts and legitimate brands still shine:** Art direction, custom light/dark brand palettes (`<Theme scheme="light|dark">`), declarative `.woff2` brand typography (`<Font role="display|body|serif|mono">` with zero third-party font tracking), and interactive product showcases remain well-served by `LexShell` (and sandboxed `.lexw` 3D/media widgets), where cutting megabytes of JavaScript directly lifts checkout conversion.
* **High-value early adopters win immediately:** Technical docs, open knowledge bases, B2B SaaS tools, subscriber-funded writers, and AI-agent endpoints get dramatic speed and engineering-cost wins from zero-bloat delivery.
* **Reader bridges handle holdouts:** Uncooperative legacy `https://` content sites can still be stripped locally—or via edge reader gateways—into clean `LexDoc` streams for the reader.

### "How could this get adopted when Chrome and Safari already run the world?"
Adoption doesn't require global permission, custom URI schemes, or everyone switching browsers at once. `LexView` runs entirely over standard **`https://`** (HTTP/3 preferred, HTTP/2 fallback), distinguishing protocols via standard HTTP **`Content-Type`** and **`Accept`** negotiation—so existing CDNs, corporate firewalls, TLS tooling, and hyperlinks keep working unchanged, while a disciplined `LexView` kernel (~20k–30k estimated lines of systems code) compiles into a **~150 KB WebAssembly + WebGPU/Canvas shim**:
* **Same-URL dual-serving (works in Chrome, Safari, and Firefox today):** A server can host a single `https://` URL for everyone. When visited from a native `LexView` client sending `Accept: application/lex-shell, text/lex-doc;q=0.9, */*;q=0.1`, the origin streams native `application/lex-shell` or `text/lex-doc` directly. When visited from Chrome, Safari, or Firefox, the exact same URL serves a tiny `text/html` wrapper booting the cached ~150 KB `lexview-shim.wasm` renderer—often downloading *less* payload than a typical React + DataGrid + i18n bundle.
* **Clean `text/html` handoff in native `LexView`:** When a native `LexView` client navigates to a legacy `https://` site that responds with `Content-Type: text/html`, it aborts reading the body and immediately delegates that URL to the host OS browser (or an optional isolated `LexWeb` compatibility tab)—while native Lex origins render straight to Vulkan at native frame rates.

By separating what was tangled into three small, composable contracts—and defending strict red lines around the kernel—the web becomes small enough once again for humans to understand, build, and own.
