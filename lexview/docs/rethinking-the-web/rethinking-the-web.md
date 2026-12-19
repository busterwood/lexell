# What If We Started Over? Rethinking the Web Beyond HTML, CSS, and the DOM

When Tim Berners-Lee proposed the World Wide Web in 1989, he gave computing one of its finest ideas: **zero-install universal information delivery**. You clicked an address, a stream of plain text arrived over a wire, and your computer rendered a readable document linked to other documents across the globe. One engineer could hold the entire specification in their head over a weekend.

Thirty-five years later, the web platform has grown so vast that no single human can reasonably hold all of HTML, CSS, the DOM, and browser security quirks in their head. Chromium alone now exceeds **39 million source lines of code** (over 43 million total repository lines). Even heroic clean-room efforts like Ladybird still face hundreds of thousands of lines of C++ and Rust simply to re-implement decades of standardized quirks.

![Engine Codebase Scale vs LexView Target](./assets/01-codebase-scale.svg)

That complexity isn't there because drawing text, buttons, and video on a modern GPU is inherently unfathomable. It is there because **we forced a 1991 academic paper viewer to mutate into a universal application operating system—without ever allowing it to shed a mistake.**

---

## 1. Where Did We Go Wrong?

The web didn't turn into geological sediment overnight. Four compounding compromises drove the explosion:

* **Stuffing Applications Inside a Document.** Early HTML knew about paragraphs, headings, and links. When developers needed interactive software—webmail, trading blotters, dashboards—there was no application layout protocol alongside HTML. We hijacked `<table>` tags, abused CSS `float` (invented so prose could wrap around a magazine photo), and eventually bolted Flexbox and Grid directly onto the same node tree as flowing paragraphs and margin collapsing. Every new layout mode had to interact with every old one.
* **The "Never Break 1996" Ratchet.** In most branches of engineering, obsolete mechanisms are deprecated and retired. On the web, early bugs from Netscape and Internet Explorer were relied upon by millions of pages and permanently codified into official specifications.
* **Global Everything by Default.** CSS styles cascade globally, IDs share one flat namespace, and any script loaded on a page traditionally gained full authority to reach into any input box and mutate any pixel.
* **1995 Network Assumptions.** Built for ephemeral connections over 14.4k modems, the browser bolted on ambient domain cookies and massive client-side JavaScript state caches—even though modern devices have unified-memory GPUs and persistent, multiplexed QUIC (HTTP/3) streams.

![Inverting the Hierarchy: Document Soup vs Surface Compositor](./assets/02-inverted-hierarchy.svg)

---

## 2. `node_modules` as Forensic Evidence

Developers didn't wake up wanting to install forty libraries and three build compilers just to render a searchable table and a form. Almost the entire modern frontend ecosystem is a **compensatory layer** patching missing primitives in the browser substrate:

| What Teams Install Today | The Browser Flaw It Compensates For |
|---|---|
| **React, Vue, Svelte** | Direct DOM mutations lose cursor focus and scroll state; raw HTML lacks clean scoped component reuse. |
| **Tailwind CSS & CSS-in-JS** | Global CSS cascades leak across teams, specificity turns into turf wars, and design token scales aren't native. |
| **Radix UI, React Aria, Floating UI** | Native HTML widgets are hard to style, miss comboboxes/tabs, and clip dropdowns inside scrolling boxes. |
| **Redux, Zustand, TanStack Query** | Synchronizing a header badge, a sidebar, and a form over stateless HTTP requires manual caches and spinners. |
| **React Router & SPA Frameworks** | Standard links destroy the entire window and flash white instead of swapping just the content pane that changed. |
| **AG Grid & TanStack Virtual** | Putting 50,000 rows in an HTML table stalls memory and layout because the DOM has no windowed stream contract. |
| **ProseMirror, TipTap, Lexical** | Browser `contenteditable` fields produce inconsistent tag soup across engines when pasting or editing rich text. |

![Collapsing the Authoring Stack](./assets/05-stack-comparison.svg)

---

## 3. Starting Fresh: The Web Is Actually Three Different Things

If we keep everything the original web got right—**URLs, instant zero-install delivery, hyperlinking, and strict sandboxing**—while designing for modern GPUs and multiplexed HTTP/3 streams, a clean separation appears.

What we call "a web page" was never a single medium. It is **three distinct jobs** that want three small, honest contracts—mounted side by side inside a lightweight **Networked Surface Compositor**:

![Three Honest Contracts](./assets/03-three-protocols.svg)

1. **`LexShell` (Spatial Workspace & Structured UI):** Built for persistent toolbars, sidebars, forms, popovers, and 100,000-row virtualized grids. Layout uses deterministic box constraints, modules hide their internal details, and hypermedia swaps happen natively without client JavaScript.
2. **`LexDoc` (The Knowledge & Prose Ribbon):** Built for Wikipedia, documentation, journalism, and books. Content arrives as pure semantic prose—and **the human reader** owns typography, text scale, dark mode, and reading comfort.
3. **`Media` & `.lexw` Widgets (Direct Streams & Fenced Compute):** Built for video streams, charts, spreadsheets, CAD, and bespoke controls. When an interface genuinely needs millisecond local calculation or custom vector graphics, markup gets out of the way and hands a zero-authority rectangle to a compiled, cached widget.

Instead of forcing a text document to own the entire application window, we invert the root hierarchy: **the outer window is a spatial shell, and any surface can delegate a fenced sub-rectangle back to the compositor.**

> **Wait—does separating protocols mean you can't put a video, a live chart, or an interactive poll in the middle of an article?**
> Not at all. Separation applies to **parsers and styling rules**, not visual nesting. When a `LexDoc` article includes `![video aspect=16:9](media://...)` between two paragraphs, the document engine only needs to know one thing: *"reserve a `width × 9/16` blank rectangle in the vertical reading flow."* It hands those exact pixel coordinates to the compositor, which renders the hardware video decoder (or `.lexw` widget, or `LexShell` mini-form) right inside that moving scroll window—with zero layout shift when it loads and zero CSS/script leakage in either direction.

---

## 4. What Authors Actually Write

In this converged design, stylesheets, bundlers, Virtual DOM libraries, and state caches disappear from everyday authoring. Here is the entire surface area a third-party writer or developer interacts with.

![Anatomy of a Composed Workspace](./assets/04-workspace-anatomy.svg)

### A. Publishing Knowledge (`LexDoc` — Pure Semantic Prose)

Writers publishing articles, encyclopedias, or technical manuals never wrestle with layout boxes or CSS. They write clean, Markdown-like prose with native support for responsive margin notes (`aside`), hoverable citations, math, tables, and sealed interactive embeds:

```markdown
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

![embed aspect=16:5](pkg://sim/cap-partition@sha256:4a89f0...)

[^1]: Brewer, E. A. (2000). *Towards robust distributed systems.*
```

* **Reader sovereignty:** The client renders crisp typography automatically, places `aside` blocks in a margin rail on desktop or inline on mobile, and supports continuous multi-paragraph text selection and instant `Ctrl+F`.
* **Sealed embeds:** That `![embed]` line reserves a deterministic aspect-ratio slot and mounts an interactive widget without letting styles or scripts leak into the surrounding article.

---

### B. Building Applications (`LexShell` — Four Sizing Rules & Native Hypermedia)

For interactive software—webmail, admin portals, operations blotters—authors emit `LexShell` from any backend language (Go, Rust, Java, Python, TypeScript, or Lexell).

Every container (`Row`, `Col`, `Stack`, `Grid`, `Scroll`) uses **four predictable sizing primitives** instead of hundreds of CSS properties:
* `fixed(260)` — exact logical pixels.
* `fit` or `fit(120..360)` — wraps content cleanly within optional bounds.
* `grow(1)` — claims remaining space proportionally.
* `25%` — takes a direct fraction of its parent's size.

Hypermedia requests (inspired by htmx), URL synchronization, design tokens, and unclipped `<Popover>` overlays are native to the language:

```xml
<Shell dir="col" w="grow" h="grow" theme="slate">
  <!-- Bidirectional URL parameters: free deep-linking and Back/Forward history -->
  <Param name="folder" value="inbox" url="path" history="push" />
  <Param name="thread" value="msg-402" url="query" history="push" />
  <Param name="search_open" value="false" />

  <!-- Persistent Top Chrome (Never flashes or reloads during navigation) -->
  <Row h="fixed(48)" pad="0 4" gap="3" align="center" bg="surface-raised">
    <Text weight="bold">Mail</Text>

    <Input id="q" w="fixed(320)" placeholder="Search messages..."
           on:focus="set(search_open = true)"
           trigger="input delay:120ms" concurrency="latest"
           get="/mail/search?q={q}" target="#results" swap="replace" />

    <Spacer w="grow(1)" />
    <Button variant="primary" label="Compose" action="open(#compose_modal)" />
  </Row>

  <!-- First-class Popover: immune to parent clipping, auto-flips at screen edges -->
  <Popover open="{search_open}" anchor="q" align="bottom-start" w="match-anchor" dismiss="light">
    <Scroll id="results" h="fit(0..320)" arrow_nav="vertical"
            on:pick="set(thread = event.id); set(search_open = false)" />
  </Popover>

  <!-- Multi-Pane Workspace Mounting Isolated Streams -->
  <Row w="grow" h="grow(1)">
    <Viewport w="fixed(220)" h="grow" border_r="subtle">
      <Mount module="folders" stream="ui:///mail/folders"
             bind:active="{folder}" on:select="set(folder = event.id)" />
    </Viewport>

    <Viewport w="fixed(360)" resize="right(260..520)" h="grow" border_r="subtle">
      <Mount module="threads" stream="ui:///mail/{folder}/threads"
             bind:selected="{thread}" on:select="set(thread = event.id)" />
    </Viewport>

    <!-- Message Body mounts a script-free LexDoc reading stream -->
    <Viewport w="grow(1)" h="grow">
      <Mount slot="reader" stream="doc:///mail/messages/{thread}" />
    </Viewport>
  </Row>
</Shell>
```

---

### C. Modularity Without Framework Bloat (`<Def>`, `<Module>`, and `.lexw`)

Developers keep the component ergonomics they love in React and Web Components across three clean tiers:

1. **Reusable UI Templates (`<Def>`):** Define a custom tag once with typed `props` and `<Slot>` projection—eliminating repeated Tailwind class strings and transmitting compact invocations over the wire.
2. **Encapsulated Black-Box Panes (`<Module>`):** Each mounted module hides its internal `#id`s completely, communicating with the parent shell strictly through declared `imports` and semantic `exports` signals.
3. **Composable Third-Party Controls (`.lexw` Packages):** Rather than bloating the standard with hundreds of tags for charts, spreadsheets, or specialized fiscal date pickers, anyone can publish a content-addressed `.lexw` widget (`pkg://ui.stdlib/candlestick@sha256:...`). It automatically inherits active `<Theme>` tokens, participates natively in `<Form>` submissions and accessibility trees, and runs inside a strict zero-network sandbox.

---

## 5. Hard Questions Sceptics Rightly Ask

Any clean-slate proposal has to answer for the adversarial, messy realities that shaped today's browser.

### "What about web security—XSS, CSRF, CORS, and supply-chain skimming?"
Most browser security complexity comes from two 1990s choices: **mixing executable code inside data markup** and **attaching cookies automatically to every request (ambient authority)**.
* **Script Injection (XSS):** `LexDoc` and `LexShell` contain no script tags or `eval` opcodes. Untrusted text rendered into a label cannot wake up a JavaScript runtime. (Server frameworks still use typed builders or binary tokens—just like parameterized SQL—so untrusted strings cannot inject rogue hypermedia buttons.)
* **CSRF & CORS:** There are no ambient domain cookies. Session capabilities live strictly on an authenticated QUIC stream and are never attached automatically when mounting third-party panes. Without ambient authority, classic CSRF and most CORS preflight gymnastics largely disappear.
* **Supply-Chain Skimming & Clickjacking:** A third-party `.lexw` date picker or chart has zero network access and cannot read sibling password or credit-card fields. Cross-origin `<Mount>` slots are opaque rectangles owned by the compositor, preventing invisible clickjacking overlays, while unprivileged `<Popover>` menus stay visually tethered to their anchor so they cannot spoof system credential prompts.

### "If UI actions talk to a server stream, won't slow mobile links or tunnels break it?"
Only domain data fetches hit the network—which a React SPA also has to fetch as JSON. Immediate interaction physics—120Hz scrolling, text editing, input masks, local tab toggles, popover navigation, and optimistic pending states—run locally in the client compositor with zero network wait. When a train enters a tunnel, each stream caches its retained state at a monotonic sequence number (`epoch_seq`), queues user form intents locally, and reconciles cleanly when QUIC migrates or reconnects.

### "Do we lose 'View Source', search indexing, and AI-agent readability?"
Quite the opposite. `LexShell` and `LexDoc` have a **1-to-1 equivalence** between human-readable text (`.lexsh` / `.lexd`) and compact binary wire frames. Pressing *View Source* deterministically formats clean, readable markup—far clearer than minified Webpack bundles. Meanwhile, search crawlers, screen readers, and AI agents can read pure semantic prose and self-describing `<Form>` actions directly without spinning up headless Chromium clusters.

### "What about Accessibility and bespoke brand design?"
Canvas-only experiments (like Flash) failed accessibility because they drew raw pixels and threw away semantics. `LexDoc` and `LexShell` are *more* strictly semantic than `<div>`-soup HTML, allowing the compositor to project native OS screen-reader trees and clean 200% DPI scaling automatically. For brand identity, `<Theme>` tokens cover typography, palettes, spacing, and radii across apps, while genuinely bespoke 3D product showcases mount cleanly inside dedicated media/GPU slots rather than contorting document CSS.

### "How could this ever get adopted when Chrome and Safari already run the world?"
You don't need global permission—or everyone switching browsers on day one—because the entire `LexView` engine is small enough (~25k–35k lines of systems code) to compile into a **~150 KB WebAssembly + WebGPU/Canvas shim**.
* **In existing browsers today:** A team can build an application in `LexShell` and `LexDoc` right now. Visitors on Chrome, Safari, or Firefox automatically load the cached ~150 KB Wasm renderer—downloading *less* code than a typical React + DataGrid bundle.
* **In a native `LexView` client:** The exact same URL renders straight to bare-metal Vulkan at high frame rates with a fraction of the memory footprint—while legacy `https://` websites still open safely inside an isolated compatibility tab during the transition.

By separating what was tangled into three small, composable contracts, the web stops being an unfathomable monument to 1990s accidents—and becomes small enough once again for humans to understand, build, and own.
