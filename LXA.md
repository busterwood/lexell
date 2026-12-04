# lxa

lxa is a terminal coding agent written in [Lexell](README.md). It looks and works like
[OpenCode](https://opencode.ai): a full-screen session with a prompt editor, subagents,
pop-up pickers for models and agents, and sessions you can leave and resume. It is one
3 MB native executable, and it is built to be small.

![lxa at work on a four-step plan with DeepSeek V4.1 Flash: finished steps ticked in grey, the active step in yellow, the steps to come in white, and "Step 1 of 4" on the activity line](lexell/docs/lxa/lxa-plan.png)

People who run many coding agents at once often say they need more RAM. Agents built on
Node.js or Electron start at a few hundred megabytes before doing any work. lxa sets
itself two limits: under **50 MB** for normal use, and never more than **100 MB**, even
with twenty subagents running at once. The [measurements](#memory-measured) below show
it stays within both.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lxa-summary-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lxa-summary-light.svg">
  <img alt="lxa against OpenCode 2.4.4: a 3.1 MB executable against 266.8 MB (532.4 MB installed); 13.0 MB at start, 25.2 MB over a real DeepSeek session and 94.5 MB with 20 subagents, against OpenCode's 410 MB idle" src="lexell/docs/charts/lxa-summary-light.svg">
</picture>

| | lxa |
|---|---|
| At start | 12.9 MB |
| A real session with DeepSeek V4.1 Flash (10 prompts, 5 subagents at once) | 25.2 MB peak |
| 200 scripted turns, with compaction | levels off at 28–30 MB |
| 20 subagents at once, each making 60 tool calls | 94.5 MB peak |
| OpenCode 2.4.4, for comparison: idle a minute after start, no prompt yet | about 410 MB |

On disk, lxa is a 3.1 MB executable. OpenCode 2.4.4's executable is 266.8 MB, and its
install is 532.4 MB. lxa uses the system's OpenSSL, SQLite and zstd, which aren't
counted here.

---

## What it does

- **A summary of the work, not a stream of it.** By default, each exchange shows your
  prompt, one block for the work, and the reply that ends it. You don't see each
  thinking turn, tool call and file edit. When the model makes a plan, the block lists
  its steps: ✓ done in grey, ● the active step in bold yellow, ○ the steps to come in
  bold white. A finished step folds into one line ("read 4 files · edited 2 files +84
  −6 · ran 3 commands"), the active one says what it is doing now, and the activity
  line reads "Step 2 of 4". Models don't always plan unprompted (DeepSeek didn't). So
  in the middle of a turn, lxa reminds the model to make a plan, or to update one that
  has gone stale. The reminder ends that one request and is never stored.
  Subagents appear under the step that started them. Ctrl+O switches to the detailed
  view, with every call, diff, output and thought. While the model thinks, the activity
  line counts the words of its thinking instead of showing them.
- **Subagents you can see and walk into.** Running subagents are listed under the prompt
  box, each with a spinner in its own colour, what it is doing now, and for how long.
  Press Down to select one and Enter to open its view: its own history, its own queue,
  and a prompt whose messages go to that subagent. Esc takes you back. Delete or `/stop`
  stops it.
- **An agent that manages its own subagents.** Subagents run in the foreground (the
  parent waits for the report) or in the background (the report arrives later as a
  message). The model has tools to delegate (`task`), message (`send`), wait (`wait`),
  see what is running (`agents`), and stop a subagent (`stop`). `stop` either cancels
  the subagent at once, ending its commands and keeping its work, or asks it to finish
  its step and report what is done and what is left.
- **Resume means resume.** Quit at any point, even with a reply streaming or three
  subagents working. `lxa -c` picks up every agent where it was: a request in flight is
  sent again, and a read-only tool that was running runs again. A command that might
  have partly run is reported to the model rather than repeated. No daemon is needed;
  lxa's whole state is in one SQLite database.
- **Type while it works.** Enter queues a prompt while the agent is busy, and Alt+Enter
  sends it at the next step. Esc Esc interrupts. The prompt editor follows readline: it
  has history with Ctrl+R search, a kill ring, undo and redo, and completion for
  `/commands`.
- **Compaction that tries the cheap step first.** Before summarising, lxa leaves old tool
  outputs out of the request, replacing each with a one-line stub that says where to
  find it. That takes no model call. Only when it is not enough does a model write a
  summary.
- **History that outlives compaction.** Every entry is indexed with SQLite FTS5, so the
  agent can search and reread parts of the conversation that were compacted away
  (`history_search`, `history_read`). You can search them too, with `lxa search`.
- **Live reload.** Changes to the config, agent definitions, `AGENTS.md` or keys take
  effect while lxa runs, without a restart.
- **Your providers, your plans.** lxa speaks Chat Completions and Responses, with
  thinking levels and preserved thinking. It has been used with DeepSeek V4.1 Flash,
  OpenAI's models through a ChatGPT plan (`lxa login chatgpt`, the same sign-in as
  OpenAI's own agent, so use counts against the plan, not an API bill), Gemini 4 with an
  API key (the thought signatures Gemini needs on tool calls are kept), and a model
  served locally by Shifter. `/connect` adds a provider from inside a session: it takes
  the key or the sign-in, then lists the models the provider offers today. A local
  server's context size is read from the server. Sessions are named by a model after
  the first turn, and the cost of each session is shown as it runs.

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
| Start | 13.0 MB |
| After prompts 1–6 | 18.5–18.9 MB |
| After the five-subagent prompt | 25.0 MB |
| After prompt 10 | 25.1 MB |
| After scrolling to the top and back | 25.1 MB |
| After `/compact`, then `/new`, then 10 s idle | 25.2 MB |

The whole run cost **$0.0105**. Earlier live runs of the same prompts peaked between
22.4 and 25.0 MB.

![The same session a moment later: every step done, each folded to a tally of what it did, then the reply](lexell/docs/lxa/lxa-summary.png)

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
| 5 | 27.7 MB |
| 10 | 44.9 MB |
| 20 | 94.5 MB |

**OpenCode, for comparison.** OpenCode 2.4.4 was started in an empty project with its
own empty home directory, no model call and no prompt. A minute later its two processes
(the terminal UI and its `serve` process) used **about 410 MB** PSS (476 MB RSS). This
is OpenCode at rest, before any work, so it is a floor, not a like-for-like session.

The runtime gate also reads lxa's peak at the end of a scripted session with resumes
and kills. It fails over 100 MB and warns over 50 MB; today it reads 20.6 MB.

## Why it stays small

Most of the saving comes from what is never loaded, and from keeping only what the next
request needs.

- **No JavaScript runtime and no browser engine.** lxa is a native executable linked
  only against libc, OpenSSL, SQLite and zstd. Those libraries add only a few megabytes.
- **Agents are tasks, not processes or threads.** Every agent, subagent, tool call, model
  stream and the screen itself is a Lexell task on one event loop. A subagent costs its
  conversation and a task stack (256 KiB of virtual memory, of which only the touched
  pages are resident). The process does not grow by a runtime per agent.
- **The database is the memory.** Entries are written to SQLite as they happen, and
  memory holds only what the next request needs. Idle and finished agents hold nothing
  in memory; their history is read back when you open it. SQLite itself is capped at a
  4 MiB page cache, with no memory-mapping.
- **Tool output is kept short.** A command's full output goes to the database. Memory
  keeps only the lines the screen and the model see: the first and last few, each cut
  to 512 bytes.
- **Requests are written, not built.** The request body is written straight to the
  connection from the stored entries, and is freed as soon as it is sent. Stream events
  are parsed one at a time and dropped.
- **Old outputs drop out of requests.** Once the model has answered them, old tool
  results are replaced in later requests by stubs. They stay in the database, and
  `history_read` brings them back.

## Using it

Build it with the Lexell compiler, from the repository's root:

```sh
lexell/compiler/out/lxlc lexell/cmd/lxa.lxl -O -o lexell/cmd/out/lxa
```

Copy [`lexell/cmd/lxa_config.sample.yaml`](lexell/cmd/lxa_config.sample.yaml) to
`~/.config/lxa/config.yaml` and set your providers and models. A project's
`.lxa/config.yaml` is merged over it. API keys are never stored in the config. Each one
is read from an environment variable, or from a command such as the GNOME keyring:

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

Or add providers from inside a session with `/connect`, which writes the config for you:

- **ChatGPT plan:** pick ChatGPT and sign in in the browser, or run `lxa login chatgpt`
  first. The tokens are kept in the keyring; `lxa logout chatgpt` removes them.
- **Gemini:** an API key from Google AI Studio. It is billed by Google Cloud, apart from a
  Google AI subscription (the plans include some monthly Cloud credit). Google lets no
  third-party agent sign in with a Gemini plan, so lxa does not offer that.
- **OpenAI, DeepSeek, OpenRouter:** an API key.
- **A server on this machine** (Shifter, vLLM, llama.cpp): its address.

`/connect` stores a key you type in the GNOME keyring, never in the config, and ticks
the models it recommends, Gemini 4 for Gemini.

Then:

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
| Ctrl+P | the command palette |
| Down, then Enter | open a running subagent's view; Esc on an empty prompt goes back |
| Tab | the next primary agent (build, plan) |
| Ctrl+C twice | quit; everything resumes with `lxa -c` |

Type `/` for the commands: `/new`, `/resume`, `/model`, `/connect`, `/thinking`,
`/agent`, `/prompt`, `/copy`, `/save`, `/compact`, `/stop`, `/title`, `/rename`, `/undo`,
`/redo`, `/timeline`, `/details`, `/help` and `/quit`.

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
| The session screen, transcript views, agent runtime, store, compaction, tools, config | `lexell/cmd/lxa*.lxl` | 11,300 |
| The terminal UI library: cell screen and diff writer, text wrapping, Markdown, diffs, text area, scroll view, widgets | `lexell/lib/tui*.lxl`, `lexell/lib/term.lxl` | 6,200 |
| The model client: Chat Completions and Responses, streaming, retries, thinking | `lexell/lib/openai*.lxl`, `lexell/lib/sse.lxl` | 2,200 |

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
  interrupts, switching sessions, the pickers and live reload, and can save screenshots.
- **Kill and resume.** `lexell/cmd/lxa_gate.py` has 13 cases. Each kills lxa at a
  chosen moment (during a stream, a command or a subagent), resumes it, and checks the
  outcome and peak memory.
- **Black-box scenarios.** A tester that never saw the code wrote 522 scenarios from the
  feature descriptions. Each is either covered by a test or recorded as a decision.
- **The soak.** The memory figures above come from `lexell/cmd/lxa_soak.py`, which
  anyone can rerun.

## Not done yet

Putting files back when `/undo` or `/timeline` goes back (they rewind the conversation
only), forking a session, a search dialog in the screen, settings and theme pickers, `@file` completion, editing the prompt in
`$EDITOR`, and selecting text by dragging. The design
describes each.
