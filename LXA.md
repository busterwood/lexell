# lxa

**OpenCode's way of working, in a 5.3 MB executable (`4.9 MB` stripped with `-Os`) that runs in about 23 MB.**

lxa is a terminal coding agent written in [Lexell](README.md). If you have used
[OpenCode](https://opencode.ai), you already know how to use it: a full-screen session,
a prompt editor, subagents, pop-up pickers, sessions you can leave and come back to.
lxa is built for running several agents at once: you can see what each one is doing and
step into it, a `kill -9` loses nothing, and twenty subagents fit in under 100 MB.

`lxa` opens on a new session: the LXA wordmark, a one-line reminder of the keys, and
the prompt box. The welcome screen gives way to the transcript with the first prompt.

![A new session: LXA in a cyan-to-pink block-letter aurora over a thin gradient rule, with the prompt box and the key hints below](lexell/docs/lxa/lxa-welcome.png)

Agents built on Node.js or Electron use a few hundred megabytes before doing any work.
People who run many of them at once end up buying RAM. lxa sets itself two limits:
under **50 MB** for normal use, and never more than **100 MB**, even with twenty subagents
running at once. The [measurements](#memory-measured) show it stays within both.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lxa-summary-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lxa-summary-light.svg">
  <img alt="lxa against OpenCode 2.4.4: a 5.3 MB executable against 266.8 MB (532.4 MB installed); 9.8 MB at start, 23.4 MB over a real DeepSeek session and 95.6 MB with 20 subagents, against OpenCode's 410 MB idle" src="lexell/docs/charts/lxa-summary-light.svg">
</picture>

| | lxa | OpenCode 2.4.4 |
|---|---|---|
| On disk | 5.3 MB (`-Os`), one executable (4.9 MB with `--strip`; 6.4 MB `-O`) | 266.8 MB executable, 532.4 MB installed |
| At start | 9.8 MB | about 410 MB, idle, before any prompt |
| A real session with DeepSeek V4.1 Flash (10 prompts, 5 subagents at once) | 23.4 MB peak | |
| 200 scripted turns, with compaction | levels off at 28–30 MB | |
| 20 subagents at once, each making 60 tool calls | 95.6 MB peak | |

lxa links the system's libc, `libm`, SQLite and zstd, which aren't counted here; TLS 1.3 and cryptography are built in with pure Lexell.

---

## A tour

Every screenshot here is lxa in a small Python project, driven by DeepSeek V4.1
Flash. The cost of each session is in the bottom right corner; the most expensive one
was two cents.

### See what it did, not every token of it

By default, each exchange shows your prompt, one block for the work, and the reply that
ends it. When the model makes a plan, the block lists its steps: ✓ done in grey, ● the
active step in bold yellow, ○ the steps to come in bold white. A finished step folds
into one line of what it did ("read 2 files · edited 1 file +2 −2 · ran 1 command"),
and the activity line reads "Step 2 of 4". While the model thinks, the activity line
counts the words of its thinking instead of scrolling them past you.

![The summary view: the prompt, three finished steps each folded to a tally of what it did, and the model's reply](lexell/docs/lxa/lxa-edit-summary.png)

Ctrl+O switches to the detailed view, with every call, thought, diff and output. An edit
shows as a line diff with the file's line numbers:

![The detailed view of the same session: the model's thinking in italics, the plan call, and the edit to ledger/report.py as a two-hunk line diff numbered from line 10, then the test run](lexell/docs/lxa/lxa-edit-detailed.png)

Models don't always plan unprompted (DeepSeek didn't). So in the middle of a turn, lxa
reminds the model to make a plan, or to update one that has gone stale.

### Subagents you can watch and walk into

The agent hands work to subagents with the `task` tool. Running subagents are listed
under the prompt box, each with a spinner in its own colour, what it is doing now, and
for how long. Press Down to select one and Enter to open its view: its own history, its
own queue, and a prompt whose messages go to that subagent. Esc takes you back. Delete
or `/stop` stops it.

![lxa working through a four-step plan with DeepSeek V4.1 Flash: the first step has started three subagents, one per file, listed under the step and again under the prompt box, each with its own colour, what it is doing and for how long; the activity line reads "Step 1 of 4 · Waiting for 3 subagents"](lexell/docs/lxa/lxa-subagents.png)

![The view of one subagent, review-ledger-store-py: the task it was given, a tally of the 8 files it has read, and "Thinking 12s · 502 words"; the tasks area still lists all three](lexell/docs/lxa/lxa-subagent-view.png)

The agent manages its subagents too. Subagents run in the foreground (the parent waits
for the report) or in the background (the report arrives later as a message). The model
has tools to delegate (`task`), message (`send`), wait (`wait`), see what is running
(`agents`), and stop a subagent (`stop`). `stop` either cancels the subagent at once,
ending its commands and keeping its work, or asks it to finish its step and report what
is done and what is left.

### Quit any time, even with `kill -9`

Quit at any point, even with a reply streaming or three subagents working, and
`lxa -c` picks up every agent where it was. A request in flight is sent again, and a
read-only tool that was running runs again. A command that might have partly run is
reported to the model rather than repeated. No daemon is needed: lxa's whole state is in
one SQLite database, written as things happen, so a crash or a `kill -9` loses nothing.

![The same session straight after a kill -9 and lxa -c: the plan, the three subagents back at work under the prompt box, and "Step 1 of 4 · Working"](lexell/docs/lxa/lxa-resumed.png)

### Long commands go to the background

A dev server, a watcher or a long build runs as a background job, and the agent carries
on. The model can start one itself, or you press Ctrl+B while it waits on a command.
Jobs are listed under the prompt box: Enter shows a job's newest output, Delete stops it.
When a job ends, its agent gets a message with the exit status and the last lines, and an
idle agent wakes up for it.

![The agent started python3 -m http.server as job 5 and is checking it with curl; the tasks area lists "job 5 python3 -m http.server 8765" and the bottom line offers "ctrl+b background"](lexell/docs/lxa/lxa-job.png)

### You decide what runs

Permission rules say, per tool and per agent, what runs, what asks first and what is
refused. They use OpenCode's model of allow, ask and deny, with patterns such as
`"git push*": ask`. A subagent's request shows in the main view, labelled in its colour.
y allows, n denies, and the agent is told either way.

![A permission dialog: "build asks to run bash", Allow "git add ledger/cli.py ledger/report.py ledger/store.py tests/…" with y, Deny with n](lexell/docs/lxa/lxa-ask.png)

### Go back to any prompt

`/undo` and `/redo` step the conversation back and forward one prompt at a time, and
`/timeline` goes back to before any prompt. They rewind the conversation; putting
changed files back is [not done yet](#not-done-yet).

![The timeline dialog over the session: the three prompts, newest first, and "enter go back to before it"](lexell/docs/lxa/lxa-timeline.png)

### Any model, connected from inside a session

lxa speaks Chat Completions and Responses, with thinking levels and preserved thinking.
`/connect` adds a provider without leaving the session. It takes a key or a sign-in,
then lists the models the provider offers today, with the recommended ones ticked:

- **A ChatGPT plan:** `lxa login chatgpt` is the same sign-in as OpenAI's own agent, so
  use counts against the plan, not an API bill.
- **Gemini 4,** with an API key. Gemini needs its thought signatures sent back on tool
  calls, and lxa keeps them.
- **DeepSeek, OpenAI, OpenRouter** with an API key, and **a server on your machine**
  (Shifter, vLLM, llama.cpp, Ollama) by its address.

A key you type goes into the GNOME keyring, never into the config.

![The /connect dialog for Google Gemini, listing live models with their context sizes: the three Gemini 4 models ticked under "Recommended", then the always-newest aliases and other models](lexell/docs/lxa/lxa-connect.png)

### Show it a screenshot

Models that see images get them. Press **Ctrl+V** with an image on the clipboard, or
drag an image file into the terminal, and it goes into the prompt as a chip,
`[Image 1]`, that Backspace deletes whole. When the agent reads an image file itself,
the model sees the picture too, not "binary file".

PNG, JPEG, GIF and WebP work, up to 5 MB each. The images are stored once, in the
session's database, and sent as data again with each request. When a session's images
pass 12 MB of request, the oldest are left out (down to 8 MB) and the model is told
which ones it can no longer see. A model that takes no images is told an image was not
shown, so it can say so, rather than guess.

Whether a model takes images comes from the config (`images: true`), or else from what
the server says about the model. When neither says, or the model takes none, lxa
says so when you send.

![A prompt with a pasted screenshot, "[Image 1] pasted image · 900×220 PNG, 6 KB" under it; the agent reads docs/latency.png, which is attached as an image, and describes the chart](lexell/docs/lxa/lxa-images.png)

### Query databases directly

Configured connections under `databases:` in `config.yaml` let the agent query **PostgreSQL**, **SQL Server**, **Oracle**, **SQLite**, and **LexDB** without shelling out to external CLI tools. Each entry has a name, a description, and its SQL syntax (`PostgreSQL SQL`, `SQL Server T-SQL`, `Oracle SQL`, `SQLite SQL`, or `LexDB`'s wire dialect), all surfaced to the agent with no implicit default.

Connections are **read-only by default** (`read_only: true`) and managed explicitly per session: `db_status` inspects configured connections and live states, `db_open` opens and holds a connection open across queries, `db_query` executes SQL with required `timeout_ms` and `limit` bounds, and `db_close` closes it. In the detailed view (`Ctrl+O`), query results render as aligned tables with box-drawing borders, right-aligned numbers, italic `NULL`s, row and timing summaries, and automatic stacked block layout on narrow terminals. Press `Alt+G` (or run `/grid`, or single-click `[grid]` / a query result table) to toggle into the full-screen cell grid browser with individual cell cursor navigation (`↑↓←→`/`hjkl`/`Tab`), generating SQL drawer and actions (`v` to show SQL, `Y` to copy SQL, `E` to edit & re-run), column sorting (`s`/`S` or clicking the active header), row filtering (`f`/`F`), `/` search in the results (`n`/`N` match stepping), resizable columns (`+`/`-`/`Shift+Left`/`Shift+Right`/divider-drag and `a` to reset), export to CSV/TSV/Markdown/JSON (`e`), cell copy (`c`), and LLM follow-up questions (`?`) carrying both the generating SQL and selected data context. Direct `psql`-style shortcuts (`/db`, `/sql`, `/d`, `/dt`, `/dv`, `/di`, `/ds`, `/df`, `/dn`, `/du`, `/l`, as well as backslash `\dt`, `\dv`, `\d`, `\c`) also work directly from the composer and open into the grid:

![The detailed view of a database query: db_open shows the connection's SQL syntax, read-only mode, and description; db_query renders the orders result table with box-drawing borders, right-aligned numbers, and italic NULL; db_close closes the connection](lexell/docs/lxa/lxa-database.png)

### Diagrams rendered right in the terminal

Mermaid, Graphviz DOT (```` ```dot ```` / ```` ```graphviz ````), and inline ```` ```svg ```` code fences in
replies, interim tool turns, and subagent reports render directly in pure Lexell with no external
tools required, across **17 Mermaid diagram types** (`flowchart` / `graph` (`TD`, `TB`, `LR`, `RL`,
`BT`), `sequenceDiagram`, `stateDiagram` / `stateDiagram-v2`, `classDiagram`, `erDiagram`, `pie`,
`gantt`, `gitGraph`, `mindmap`, `timeline`, `quadrantChart`, `journey`, `xychart` / `xychart-beta`,
`architecture` / `architecture-beta`, `block` / `block-beta`, `kanban`, `ishikawa` /
`ishikawa-beta`), **Graphviz DOT** (`digraph`/`graph`, `subgraph cluster_*`, node shapes,
`record`/HTML labels, chains and `{ A B } -> C` fan-out groups), and **inline SVG** (`<svg>`
code blocks and local `.svg` Markdown images via `tui_svg`).

- **Inline Kitty graphics:** On terminals with Kitty graphics support (Kitty, Ghostty,
  Konsole), committed diagrams appear inline inside the chat transcript as high-DPI
  pixel graphics rendered in pure Lexell with anti-aliased vectors (`tui_gfx`) and a
  TrueType font rasterizer (`tui_ttf`), scrolling cleanly and hiding behind dialogs or
  selections. While streaming, and on terminals without Kitty graphics (such as GNOME
  Terminal 43), diagrams render with coloured Unicode box-drawing characters.
- **Full-screen viewer (`Alt+D`, `/diagram`, or click):** Clicking an inline diagram or
  pressing `Alt+D` opens the full-screen viewer with zoom (`+`/`-`/`0`), panning
  (`↑↓←→`), switching between diagrams (`[/]`), `Tab` mode cycling (Kitty/Sixel/half-block
  graphic, Unicode, or source), copy (`c`), and SVG export (`o`).
- **Saving images for documentation (`render_diagram`):** Models can call
  `render_diagram` (`path`, `source`, optional `theme` `"dark"`/`"light"`, `width`,
  `height`) to render any supported Mermaid diagram or `<svg>` markup directly to a
  `.png` or `.svg` file in the project, attaching the PNG preview back for self-inspection
  and `[image]` display in the transcript.

![The lxa chat view in a Kitty-graphics terminal showing an inline flowchart and xychart-beta chart rendered directly as TrueType pixel graphics inside the transcript](lexell/docs/lxa/lxa-diagrams.png)

![The full-screen diagram viewer opened with Alt+D on the xychart, showing the 100% zoom toolbar, Kitty pixel dimensions, and navigation hints](lexell/docs/lxa/lxa-diagram-viewer.png)

All 17 supported Mermaid diagram types rendered by `lxa`'s Kitty-graphics pixel renderer:

![Mermaid Flowchart rendered with lxa Kitty graphics](lexell/design/images/mermaid-flowchart.png)

![Mermaid Sequence diagram rendered with lxa Kitty graphics](lexell/design/images/mermaid-sequence.png)

![Mermaid State diagram rendered with lxa Kitty graphics](lexell/design/images/mermaid-state.png)

![Mermaid Class diagram rendered with lxa Kitty graphics](lexell/design/images/mermaid-class.png)

![Mermaid ER diagram rendered with lxa Kitty graphics](lexell/design/images/mermaid-er.png)

![Mermaid Pie donut chart rendered with lxa Kitty graphics](lexell/design/images/mermaid-pie.png)

![Mermaid Gantt chart rendered with lxa Kitty graphics](lexell/design/images/mermaid-gantt.png)

![Mermaid Git graph rendered with lxa Kitty graphics](lexell/design/images/mermaid-git.png)

![Mermaid Mindmap rendered with lxa Kitty graphics](lexell/design/images/mermaid-mindmap.png)

![Mermaid Timeline rendered with lxa Kitty graphics](lexell/design/images/mermaid-timeline.png)

![Mermaid Quadrant chart rendered with lxa Kitty graphics](lexell/design/images/mermaid-quadrant.png)

![Mermaid User journey rendered with lxa Kitty graphics](lexell/design/images/mermaid-journey.png)

![Mermaid XY chart rendered with lxa Kitty graphics](lexell/design/images/mermaid-xychart.png)

![Mermaid Architecture diagram rendered with lxa Kitty graphics](lexell/design/images/mermaid-architecture.png)

![Mermaid Block diagram rendered with lxa Kitty graphics](lexell/design/images/mermaid-block.png)

![Mermaid Kanban board rendered with lxa Kitty graphics](lexell/design/images/mermaid-kanban.png)

![Mermaid Ishikawa diagram rendered with lxa Kitty graphics](lexell/design/images/mermaid-ishikawa.png)

Inline ```` ```svg ```` vector diagram rendered with `lxa`'s pure-Lexell SVG rasterizer (`tui_svg`):

![Inline SVG rendered with lxa Kitty graphics](lexell/design/images/svg-inline-example.png)

Graphviz DOT (`digraph`) rendered cleanly in pure Lexell (`subgraph cluster_*`, `record`, diamond, cylinder, and HTML labels):

![Graphviz DOT graph rendered with lxa Kitty graphics](lexell/design/images/dot-graph.png)

### Kind to local models

On a local model, the wait before the first token can be long. lxa is built to make it
shorter, and to show you where it stands:

- **Prompt progress.** While a local server reads a long prompt, the activity line shows
  how far it has got: "Reading the prompt 33% · 4.0k of 12.2k tokens · 910 tok/s ·
  9 s left", then "Prompt read · 12.2k tokens in 13 s" until the first token. (Shifter sends this progress; other servers just show "Waiting for the model".)
- **Between compactions, each request only adds to the end of the one before.**
  Reminders and messages are stored in the conversation, never spliced in for one
  request, and a session title's request says what it is, so a server that caches by
  conversation (Shifter does) keeps it apart. The prompt cache keeps working, and each
  turn reads only what is new.
- **The context size comes from the server.** When the config doesn't give one, lxa asks
  the server (`max_model_len` or `context_length` in `/v1/models`). A size in the config
  still wins.

### Make it yours

- **Agents** are Markdown files with YAML front matter, the same fields as OpenCode's, so
  a file can move between the two. `build` and `plan` are the primary agents (Tab
  switches between them); `general` and `explore` are subagents.
- **Skills** are directories with a `SKILL.md`, offered to every agent by name and
  description. **Commands** are prompt templates that appear in `/` completion.
- **`AGENTS.md`** (or `CLAUDE.md`) files are read from the repository's top down to where
  you are, and a subdirectory's file comes in with the first file read there.
- **Live reload.** Changes to the config, agents, skills, commands, `AGENTS.md` or keys
  take effect while lxa runs.
- **lxa knows how to configure itself.** A built-in skill tells the agent where every
  file lives and what it looks like, so "add Kimi from OpenRouter" or "make a read-only
  reviewer agent" works by asking.
- **Ctrl+P** opens the command palette, with every command, grouped, and a search:

![The command palette over the session: Session (New session, Sessions, Compact the conversation, Name the session again, Undo, Redo, Timeline), View and Agent groups, with a search field](lexell/docs/lxa/lxa-palette.png)

### And also

- **Type while it works.** Enter queues a prompt while the agent is busy, and Alt+Enter
  sends it at the next step. Esc Esc interrupts.
- **A real prompt editor.** It follows readline: history with Ctrl+R search, a kill
  ring, undo and redo, and completion for `/commands`.
- **Compaction that tries the cheap step first.** Before summarising, lxa leaves old tool
  outputs out of the request, replacing each with a one-line stub that says where to
  find it. That takes no model call. Only when it is not enough does a model write a
  summary.
- **History that outlives compaction.** Every entry is indexed with SQLite FTS5, so the
  agent can search and reread what was compacted away (`history_search`,
  `history_read`), and so can you (`lxa search`).
- **Headless runs.** `lxa run PROMPT` works without the screen, until every agent waits
  for you, and `lxa -c` carries on from there.
- Sessions are named by a model after the first turn. The status line shows the model,
  the thinking level, how full the context is and what the session has cost so far.
- **Select to copy.** Drag over any text, or double-click a word, triple-click a line,
  and it is on the clipboard when you let go: wrapped lines come back as one paragraph,
  and the rails and indents lxa draws are left out. Esc clears the selection.
- The mouse scrolls and clicks. Colours follow your terminal's palette when the terminal
  reports it.

## Memory, measured

All figures are resident memory (VmRSS and its peak, VmHWM, from `/proc`) of the `-O`
build, sampled by [`lexell/cmd/lxa_soak.py`](lexell/cmd/lxa_soak.py). The harness drives
the real full-screen program in a private tmux session, just as a person would.

**With a real model** (`lxa_soak.py --live`). There were ten prompts to DeepSeek V4.1
Flash against a small Python project:
- list and explain the files
- run the tests, then fix the failing one
- count lines in a 3,000-line file
- add a `median` function with a test
- add `stddev` and `variance` with tests, list the functions in the README, run the tests
- five subagents at once, one per file, then a table of their reports
- start a background subagent, check on it with `agents`, and stop it
- show the final file, and say what comes next

After that, the harness scrolled to the top and back, compacted the session, and
started a new one.

| Point in the session | RSS |
|---|---|
| Start | 9.8 MB |
| After prompts 1–6 | 14.1–16.6 MB |
| After the five-subagent prompt | 23.1 MB |
| After prompt 8 / `/compact` (peak) | 23.4 MB |
| After prompt 10 and scrolling to top and back | 22.7 MB |
| After `/compact`, then `/new`, then 10 s idle | 22.7 MB |

The whole run cost **$0.0121**. Earlier live runs of the same prompts (when OpenSSL was linked) peaked between
22.4 and 25.2 MB.

![A session from the soak: a four-step plan, every step done and folded to a tally of what it did, then the reply](lexell/docs/lxa/lxa-summary.png)

**With a scripted model** (`lxa_soak.py`, which costs nothing). A scripted provider
stands in for the model, so long sessions and big fan-outs can be repeated exactly.
- **A long session:** 200 turns, each running commands, reading files and writing a
  Markdown reply, with automatic compaction. Memory levels off at **28–30 MB** and stays
  there.
- **Clearing:** after `/new`, a further 200 turns stay level. Memory is reused rather
  than growing.
- **Fan-out:** one prompt starts N subagents at once. Each makes 60 tool calls (reads of
  a 3,000-line file, greps, commands) and streams its reply.

| Subagents running at once | Peak RSS |
|---|---|
| 5 | 27.3 MB |
| 10 | 45.8 MB |
| 20 | 95.6 MB |

**OpenCode, for comparison.** OpenCode 2.4.4 was started in an empty project with its
own empty home directory, no model call and no prompt. A minute later its two processes
(the terminal UI and its `serve` process) used **about 410 MB** PSS (476 MB RSS). This
is OpenCode at rest, before any work, so it is a floor, not a like-for-like session.

The runtime gate also reads lxa's peak at the end of a scripted session with resumes
and kills. It fails over 100 MB and warns over 50 MB; today it reads 21.7 MB.

## Why it stays small

Most of the saving comes from what is never loaded, and from keeping only what the next
request needs.

- **No JavaScript runtime and no browser engine.** lxa is a native executable with pure-Lexell
  TLS 1.3 and cryptography built in; it links only the system's libc, `libm`, SQLite and
  zstd, which add only a few megabytes.
- **Agents are tasks, not processes or threads.** Every agent, subagent, tool call, model
  stream and the screen itself is a Lexell task on one event loop. A subagent costs its
  conversation and a task stack (256 KiB of virtual memory, of which only the touched
  pages are resident). The process does not grow by a runtime per agent.
- **The database is the memory.** Entries are written to SQLite as they happen, and
  memory holds only what the next request needs. Idle and finished agents hold nothing
  in memory; their history is read back when you open it. SQLite itself is capped at a
  6 MiB page cache, with no memory-mapping.
- **Tool output is kept short.** A command's full output goes to the database. Memory
  keeps only the lines the screen and the model see: the first and last few, each cut
  to 512 bytes.
- **Requests are written, not built.** The request body is written straight to the
  connection from the stored entries, and is freed as soon as it is sent. Stream events
  are parsed one at a time and dropped.
- **Old outputs drop out of requests first.** When the context fills, old tool results
  are replaced in the request by stubs before anything is summarised. They stay in the
  database, and `history_read` brings them back.

## Using it

Build it with the Lexell compiler, from the repository's root:

```sh
lexell/compiler/out/lxlc lexell/cmd/lxa.lxl -Os -o lexell/cmd/out/lxa
```

Use `-O` instead of `-Os` to optimize for peak speed rather than binary size, and pass `--strip` to omit the symbol table. Copy [`lexell/cmd/lxa_config.sample.yaml`](lexell/cmd/lxa_config.sample.yaml) to
`~/.config/lxa/config.yaml` and set your providers and models, or start lxa and use
`/connect`. A project's `.lxa/config.yaml` is merged over the user's. API keys are never
stored in the config. Each one is read from an environment variable, or from a command
such as the GNOME keyring:

```yaml
model: deepseek/deepseek-flash
providers:
  deepseek:
    api: chat
    base_url: https://api.deepseek.com
    api_key: { command: [secret-tool, lookup, service, lxa, provider, deepseek] }
    models:
      deepseek-flash:
        name: DeepSeek V4.1 Flash
        context: 1048576
        price: { input: 0.15, cached: 0.003, output: 0.60 }
        thinking: { style: deepseek, default: high, preserve: true }
```

For HTTPS servers using an internal CA or self-signed certificate, or behind a proxy, a provider entry also accepts `ca_file` (path to a PEM CA bundle; `~/` is expanded), `insecure_skip_verify: true` (skip certificate verification), and `proxy` (HTTP proxy URL; by default `HTTPS_PROXY`/`HTTP_PROXY`/`NO_PROXY` environment variables apply, or set `proxy: direct` to bypass them).

Gemini keys come from Google AI Studio and are billed by Google Cloud, apart from a
Google AI subscription (the plans include some monthly Cloud credit). Google lets no
third-party agent sign in with a Gemini plan, so lxa does not offer that.

| Command | Does |
|---|---|
| `lxa` | a new session in this directory |
| `lxa -c` | continue this directory's latest session, subagents included |
| `lxa -s ID` | open session ID |
| `lxa run PROMPT…` | run a prompt without the screen, until every agent waits for you |
| `lxa sessions`, `lxa search QUERY…` | list sessions; search all their history |
| `lxa login chatgpt`, `lxa logout chatgpt` | sign in with a ChatGPT plan, or forget it |
| `lxa config check` | report unknown keys, bad values and missing API keys |

In the session, the most-used keys are:

| Key | Does |
|---|---|
| Enter / Alt+Enter | send; while busy, queue, or send at the next step |
| Esc Esc | interrupt the agent |
| Ctrl+O | summary or detailed view |
| Alt+G | toggle the full-screen query results cell grid |
| Alt+D | open the full-screen Mermaid diagram viewer |
| Alt+I | open the full-screen image viewer |
| Ctrl+P | the command palette |
| Ctrl+B | move the command the agent waits on to the background |
| Ctrl+V | paste: an image on the clipboard is attached, text is pasted |
| drag, double-click, triple-click | select text, a word or a line; it is copied when you let go |
| Down, then Enter | open a running subagent's view or a job's output; Esc on an empty prompt goes back |
| Tab | the next primary agent (build, plan) |
| Ctrl+T | cycle the model's named variants (`default` → each variant) |
| Ctrl+C twice | quit; everything resumes with `lxa -c` |

Type `/` for the commands: `/new`, `/resume`, `/model`, `/variant`, `/connect`, `/thinking`,
`/agent`, `/prompt`, `/copy`, `/save`, `/compact`, `/stop`, `/title`, `/rename`, `/undo`,
`/redo`, `/timeline`, `/details`, `/diagram`, `/image`, `/btw`, `/mcp`, `/theme`, `/grid`, `/db`, `/sql`, `/d`, `/dt`, `/dv`, `/di`, `/ds`, `/df`, `/dn`, `/du`, `/l`, `/help` and `/quit`.

## How it is built

```mermaid
flowchart LR
    term["Terminal<br/>keys, paste, mouse"] --> ui
    subgraph proc["One lxa process: Lexell tasks on one event loop"]
        ui["Screen task<br/>lxa_ui, lxa_view"]
        rt["Agent tasks<br/>main and subagents"]
        tools["Tool calls<br/>read, edit, bash, task..."]
        bus["Event bus"]
        rt --> tools
        rt -- events --> bus --> ui
        ui -- "submit, interrupt" --> rt
    end
    rt -->|"HTTPS + SSE"| model["Model<br/>DeepSeek, ChatGPT, Gemini,<br/>local server"]
    rt --> db[("SQLite<br/>entries, FTS5, inbox")]
    ui -->|reads history| db
```

| Part | Where | Lines |
|---|---|---|
| The session screen, transcript views, agent runtime, store, compaction, tools, config, `/connect` | `lexell/cmd/lxa*.lxl` | 16,300 |
| The terminal UI library: cell screen and diff writer, text wrapping, Markdown, diffs, text area, scroll view, widgets | `lexell/lib/tui*.lxl`, `lexell/lib/term.lxl` | 6,200 |
| The model client: Chat Completions and Responses, streaming, retries, thinking | `lexell/lib/openai*.lxl`, `lexell/lib/sse.lxl` | 1,900 |

The agent loop is a state machine driven from the database. Each agent's next step is
decided from its last entries, which is why a restart, a crash or `kill -9` loses
nothing. The design, with every decision and its reasons, is in
[`lexell/design/lxa.md`](lexell/design/lxa.md).

## How it is tested

- **Screen goldens.** The screen is a state machine fed with keys and events, with no
  clock or terminal inside it. So the tests draw exact frames (summary view, tasks area,
  subagent view, pickers, narrow terminals) and compare them with stored text.
- **The real program in tmux.** `lexell/cmd/lxa_ui_gate.py` starts the real program
  against a scripted model and types into it. It checks the first prompt, queueing and
  interrupts, permission asks, switching sessions, the pickers, live reload, background
  jobs, database queries and table rendering, undo and the timeline, and can save screenshots.
- **Kill and resume.** `lexell/cmd/lxa_gate.py` has 13 cases. Each kills lxa at a
  chosen moment (during a stream, a command or a subagent), resumes it, and checks the
  outcome and peak memory.
- **Black-box scenarios.** A tester that never saw the code wrote 522 scenarios from the
  feature descriptions. Each is either covered by a test or recorded as a decision.
- **The soak.** The memory figures above come from `lexell/cmd/lxa_soak.py`, which
  anyone can rerun.

## Not done yet

Putting files back when `/undo` or `/timeline` goes back (they rewind the conversation
only), forking a session, a search dialog in the screen, settings and theme pickers,
`@file` completion, and editing the prompt in `$EDITOR`. The
design describes each.
