---
description: Mermaid, Graphviz DOT shapes/layout, SVG, and render_diagram guide.
---
# Drawing Diagrams in lxa

lxa renders fenced ```` ```mermaid ````, ```` ```dot ```` / ```` ```graphviz ````, and ```` ```svg ```` blocks inline in chat (Kitty, Sixel, half-blocks, or Unicode box-drawing) and in the full-screen `Alt+D` viewer. Models with `render_diagram` can also export Mermaid, DOT, or SVG directly to `.png` or `.svg` files for documentation.

## 1. Mermaid Diagrams (17 types)

- `flowchart` / `graph` (`TD`, `TB`, `LR`, `RL`, `BT`), `subgraph title ... end`
- `sequenceDiagram` (`participant`, `actor`, `autonumber`, `->>`, `-->>`, `-x`, `--x`, `alt`/`else`/`opt`/`loop`/`par`/`note`)
- `stateDiagram` / `stateDiagram-v2` (`[*]`, `<<choice>>`, `<<fork>>`, `<<join>>`, composite states)
- `classDiagram` (`class`, fields/methods, `<|--`, `*--`, `o--`, `..|>`, multiplicities `"1" -- "*"`)
- `erDiagram` (crow's-foot `||--o{`, `}|..|{`, attributes `{ int id PK }`)
- `pie`, `gantt`, `gitGraph`, `mindmap`, `timeline`, `quadrantChart`, `journey`, `xychart-beta`, `architecture-beta`, `block` / `block-beta`, `kanban`, `ishikawa-beta`

### Flowchart Node Shapes & Edges

- Shapes:
  - `[text]` box, `(text)` rounded, `([text])` stadium/pill, `[[text]]` subroutine (double side bars)
  - `[(text)]` cylinder/database, `{{text}}` hexagon, `{text}` diamond
  - `((text))` circle, `(((text)))` double circle
  - `[/text/]` parallelogram, `[\text\]` reverse parallelogram, `[/text\]` trapezium, `[\text/]` inverted trapezium
- Edges: `-->` / `->` solid arrow, `---` solid line, `-.->` / `-.-` dashed, `==>` / `===` thick, `--o` circle cap, `--x` cross cap, `<-->` bidirectional, inline/pipe `|label|` labels.

## 2. Graphviz DOT (`dot` / `graphviz`)

Use `digraph [name] { ... }` (directed) or `graph [name] { ... }` (`strict` optional; `//`, `#`, and `/* */` comments supported).

### Supported Structure & Layout

- **Direction**: `rankdir=TB` | `TD` | `LR` | `RL` | `BT` (top-level statement or `graph [rankdir=LR]`).
- **Clusters**: `subgraph cluster_* { label="..."; ... }` draws a labeled group frame (`cluster_` prefix stripped if no `label` is set).
- **Scoped defaults**: `graph [...]`, `node [...]`, `edge [...]` inside a block or cluster.
- **Labels**: `label="..."`, fallback `xlabel="..."`, `\n`/`\l`/`\r` line breaks, `shape=record`/`mrecord` `{ a | b }` compartment boxes, and HTML `<...>` labels (`<br/>`, `</tr>` become line breaks; formatting tags stripped cleanly to text).
- **Edges**: chained paths `A -> B -> C [label="..."]` and brace groups `{ A B } -> { C D }`.
  - Styles: `style=solid|dashed|dotted|bold`, `penwidth=2..9` (thick).
  - Directions: `dir=forward|back|both|none`.

### Supported DOT Node Shapes (`shape=...`)

- **Boxes & Text**: `box`, `rect`, `rectangle`, `square` (add `style=rounded` for rounded corners), `rounded`, `stadium`, `pill`, `terminator`, `msquare`, `subroutine`, `record`, `mrecord`, `plaintext`, `plain`, `none` (borderless text), `underline` (bottom line only), `point` (solid dot).
- **Circles & Ovals**: `ellipse`, `oval`, `egg`, `circle` (true circle), `doublecircle`, `mcircle` (concentric double ring).
- **Polygons & Stars**: `diamond`, `mdiamond`, `triangle`, `invtriangle`, `parallelogram`, `trapezium`, `invtrapezium`, `house`, `pentagon`, `invhouse`, `hexagon`, `octagon`, `septagon`, `doubleoctagon`, `tripleoctagon`, `star` (5-point star).
- **Containers & Arrows**: `note` (folded corner), `folder`, `tab`, `component` (UML left pins), `box3d` (3D extruded box), `cylinder`, `rarrow`, `cds`, `rpromoter` (right chevron/arrow), `larrow`, `lpromoter` (left chevron/arrow).

### Unsupported / Ignored DOT Features

Do not rely on these in DOT diagrams rendered by `lxa`:
- Custom node, edge, font, or cluster colors (`color`, `fillcolor`, `fontcolor`, `bgcolor`, `style=filled`, `style=invis`) — rendering automatically uses the active `lxa` theme palette.
- Endpoint ports/compass points (`node:port`, `node:n/s/e/w`), `headlabel`, `taillabel`, `arrowhead`, `arrowtail`, `lhead`, `ltail`.
- Rank or spacing constraints (`rank=same`, `rank=min`, `rank=max`, `nodesep`, `ranksep`, `constraint`, `weight`, `minlen`, `splines`).
- Nested record horizontal/vertical grid splits, HTML `<TABLE>` borders, nested sub-clusters, or alternative Graphviz layout engines (`neato`, `fdp`, `circo`, `twopi`, fixed `pos`).

## 3. Inline SVG & `render_diagram`

- **Inline ```` ```svg ````**: provide an explicit `viewBox="0 0 W H"` (and/or `width` and `height`), high-contrast stroke/fill colors, and clear text sizes so half-block/Kitty thumbnails remain legible.
- **File export (`render_diagram`)**: pass `path` ending in `.png` or `.svg`, `source` (Mermaid, DOT, or `<svg>`), optional `theme` (`"dark"` or `"light"`), and optional PNG bounds `width` (`320-2400`) / `height` (`200-1600`).
