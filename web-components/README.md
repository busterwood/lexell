# Business Web Components

Zero-build, standard ES-module Web Components for dense 9-to-5 business interfaces and the upcoming Lexell SSMS-style SQL web client.

## Elements

| Tag | Purpose |
|---|---|
| `<data-row>` | Declarative record carrier (`attributes`, `data-null`, `<data-field>`, or `.setData()`) shared by `<data-form>` and `<data-grid>`. |
| `<data-form>` | Coordinates bound `[field]` controls, tracks dirty fields, validates, displays server errors, and submits JSON via `fetch` or `form-submit`. |
| `<money-input>` | Form-associated exact string-decimal money input with grouped currency formatting on blur and raw decimal entry on focus. |
| `<business-date>` | Form-associated keyboard-first date input (`YYYY-MM-DD`, `YYYYMMDD`, `DD/MM/YYYY`, `t`, `ArrowUp`/`ArrowDown`, clear to `NULL`, calendar picker). |
| `<controlled-lookup>` | Keyboard-navigable searchable combobox/picker using `<option>` children or `.options` array. |
| `<transaction-submit>` | Form/grid-aware action button that disables when clean, shows busy spinner in-flight, and supports two-click `confirm`. |
| `<data-grid>` + `<data-column>` | Virtual-scrolled dense grid (`NULL` pills, column sort & resize, keyboard navigation, inline typed editing, dirty-row tracking, CSV/TSV export). |
| `<split-pane>` | Resizable horizontal/vertical workbench split container with pointer drag and keyboard support. |
| `<execution-plan>` | Interactive multi-dialect SQL execution plan visualizer (SQL Server Showplan XML, PostgreSQL JSON/text EXPLAIN, Oracle DBMS_XPLAN) with operator graph, table, missing-index hints, and inspector. |
| `<ai-sql-chat>` | Client-side OpenAI-compatible AI SQL & Execution Plan assistant (endpoint/model settings, streaming chat, SQL & plan context sharing, apply-to-editor actions). |

## Usage with `<script type="importmap">` (Zero Build)

```html
<script type="importmap">
  { "imports": { "bui": "./src/index.js" } }
</script>
<script type="module">import "bui";</script>
```

## Tests

```sh
node --test test/unit.test.js        # Pure formatting, decimal, date, and row-data unit tests
node test/browser.test.mjs           # Headless Chromium integration tests (Shadow DOM, forms, virtual grid, keyboard, split-pane)
```
