# lxa: a terminal coding agent written in Lexell

Status: revision 3 (2026-12-04). The name is `lxa` (settled). **Stage 0 is done:** `lib/term`
(raw mode, key decoder, reader), the `sse.Decoder`, `lib/openai` (streaming Chat Completions),
`cmd/lxa_core.lxl`, `cmd/lxa_provider.lxl`, and `lxa run` / `lxa keys`. `lxa run` streamed
from DeepSeek V4.1 Flash with no leaks, peaking at 13.6 MB resident; the binary is 745 KB.

## 1. What we want

An OpenCode-style terminal agent: one process, written in Lexell, built as
`lexell/cmd/lxa*.lxl`. The user relies on these features:

1. a built-in prompt editor (multi-line, history, paste, `@file`, `/command`, `$EDITOR`)
2. delegating to subagents
3. resuming sessions, **including subagents that were running when lxa quit**
4. clearing a session (`/new`)
5. compacting (`/compact`, optional automatic compaction)
6. two-way messages between an orchestrator and its subagents while both run
7. **searchable history:** the agent (and the user) can search earlier conversations,
   including the parts of this one that were compacted away
8. OpenCode's look: its layout, a colour per agent, primary agents versus subagent-only
   agents, skills, and pop-up dialogs for settings, models and the rest
9. a timeline: walk back through the conversation, **revert** to an earlier point
   (messages and file changes), or **fork** a new session from it
10. **small memory:** an active session, subagents included, stays under 50 MB resident,
    and never reaches 100 MB (section 11). OpenCode, Antigravity and Claude Code
    typically use 400 to 600 MB.
11. **live reload, no restarts:** a change to the config, agents, skills, themes, keys or
    AGENTS.md is picked up while lxa runs, as OpenCode does (section 3.4). Claude Code
    only sees such changes after a restart.

Single process: no daemon, no server. Quitting stops everything, and starting again
picks everything up from the database (section 5).

## 2. References

- **OpenCode** (github.com/sst/opencode, MIT). A shallow clone, for reading only, is in
  `~/Work/ref/opencode` (commit 19d1958f, 2026-12-04). Its TUI is `packages/tui`: about
  123k lines of TypeScript on OpenTUI, a renderer with a Zig core and a flexbox layout,
  driven by SolidJS components. Section 7 notes what we take from it. We read it for
  behaviour and formats and write our own code in Lexell; we copy none of its code.
- **Antigravity CLI** (Google) is closed source. Its predecessor Gemini CLI (Apache-2.0)
  can be a second reference for the agent loop.

## 3. Model providers

The user's setup, from `~/.config/opencode/opencode.json` and OpenCode's session table:

| Provider | Models | Protocol |
|---|---|---|
| `shifter` (local, `http://127.0.0.1:8000/v1`) | qwen3.6-35b-a3b-sq4, inkling-2-mini; Qwen 4 to come | OpenAI-compatible Chat Completions. Reasoning comes in `reasoning_content`. Each model has `body` extras (sampling, `enable_thinking`, `reasoning_effort`) and named variants. |
| `deepseek` (OpenCode's built-in provider) | **`deepseek-flash` = DeepSeek V4.1 Flash**, the cheap model for testing; with variants high and max | Chat Completions at `https://api.deepseek.com`, with `reasoning_content`. DeepSeek also serves an Anthropic-compatible endpoint. |
| `openai` | gpt-6.2-sol, gpt-6.2-astra, gpt-6.1-terra | OpenAI's API. OpenCode uses the Responses API for it. |

**Target models: current frontier-class models only.** That means Qwen 4 locally (about
Opus 4.8 level), DeepSeek V4.1, and the current GPT and Claude models. lxa assumes the
model calls tools reliably, uses parallel tool calls, follows the system prompt (the
`plan` tool, delegation) and handles long contexts. We write no workarounds,
prompt-format fallbacks or reduced modes for weaker models. A model that cannot keep up
is not supported, which keeps the prompts and the loop simple.

**Decision:** one `Provider` interface. Chat Completions is the first adapter, and it
covers Shifter, DeepSeek, llama.cpp and vLLM. Responses and Anthropic Messages adapters
come later. The transcript is provider-neutral: messages made of parts (text, reasoning,
tool call, tool result). Each adapter translates to and from its wire format and owns
the provider's rules:
- whether reasoning is sent back, and when
- how `body` extras and variants merge into the request
- how usage and cached tokens are reported

Config lives in `~/.config/lxa/config.yaml` (section 3.1).

**DeepSeek V4.1 Flash, the test model.** The details below are from OpenCode's cached
models.dev catalog (`kv` table, key `models-dev:v4:catalog`):
- model id `deepseek-flash` (catalog name "DeepSeek V4.1 Flash 1017")
- 1M tokens of context, 393k of output
- $0.15 per million input tokens ($0.003 cached), $0.60 per million output tokens
- **a 2× price multiplier on weekdays, 01:00 to 04:00 and 06:00 to 10:00 UTC** (not on
  Chinese holidays)
Checked on 2026-12-04: `GET https://api.deepseek.com/models` with the keyring key gave HTTP
200 and the ids `deepseek-flash` and `deepseek-v4-pro`. A stage-0 or stage-1 test run costs a fraction of a cent.

### 3.1 The config file

The config is YAML: `~/.config/lxa/config.yaml`, plus an optional `.lxa/config.yaml` in a
project, whose keys win. The provider/model/variant shape follows `opencode.json`. Only
what is configured exists: **the model picker lists exactly the providers, models and
variants in this file.** It is grouped by provider, with favourites and recents (kept in
the database) on top.

```yaml
model: shifter/qwen3.6-35b-a3b-sq4:coding   # default: provider/model[:variant]
small_model: deepseek/deepseek-flash         # session titles (4.3), if no title.model

providers:
  shifter:
    name: Shifter (780M)
    api: chat                     # chat (Chat Completions) | responses | anthropic
    base_url: http://127.0.0.1:8000/v1
    # No context below: lxa asks the server, which advertises its --capacity
    # (max_model_len in its model list). One set here wins over the server's.
    models:
      qwen3.6-35b-a3b-sq4:
        name: Qwen3.6-35B-A3B SQ4
        output: 16384
        params:                   # the model's defaults
          temperature: 0.6
          top_p: 0.95
          top_k: 20
          min_p: 0.0
        thinking:                 # section 3.3
          style: qwen             # on or off only: enable_thinking
          default: high
          preserve: true          # earlier thinking sent back and kept (preserve_thinking)
          levels:                 # extra params at a level, merged last
            off: { temperature: 0.7, top_p: 0.8, presence_penalty: 1.5 }
        variants:                 # each overrides params; Ctrl+X V picks one
          coding: {}
          general: { temperature: 1.0, presence_penalty: 1.5 }
      qwen4-35b-a3b-shi4:
        name: Qwen 4 35B-A3B SHI4
        output: 16384
        thinking: { style: effort, default: high, preserve: true }

  deepseek:
    name: DeepSeek
    api: chat
    base_url: https://api.deepseek.com
    api_key: { command: [secret-tool, lookup, service, lxa, provider, deepseek] }
    models:
      deepseek-flash:
        name: DeepSeek V4.1 Flash
        context: 1048576
        output: 393216
        price: { input: 0.15, cached: 0.003, output: 0.60 }   # USD per million tokens
        thinking: { style: deepseek, default: high, preserve: true }
      deepseek-v4-pro:
        name: DeepSeek V4 Pro
        context: 1048576
        output: 393216
        price: { input: 0.66, cached: 0.022, output: 1.98 }
```

**Parameters.** A request's parameters are merged in this order, each later level winning:
1. the provider's `params`
2. the model's `params`
3. the chosen variant
4. the agent definition's `params`
5. the thinking level's translation and its `levels:` extras (section 3.3)

`temperature`, `top_p`, `top_k` and `max_tokens` are checked: they must be numbers in
range. Every other key (`min_p`, `presence_penalty`, `repetition_penalty`,
`enable_thinking`, `reasoning_effort`, ...) is passed through to the request body
unchanged, so a server's own options need no code.

**Other settings** (theme, default view, busy-prompt mode, resume, keys) live in the same
file under `ui:`, `session:` and `keys:`. The settings dialog writes them back with
`lib/yaml`, which keeps the user's comments and layout.

**Other commands:**
- `lxa config import-opencode` writes the `provider` block of `opencode.json` out as
  YAML.
- `lxa config check` reports unknown keys, bad values and keys that cannot be found.

### 3.3 Thinking levels, and preserved thinking

**One scale for every model.** lxa has five thinking levels: `off`, `low`, `medium`,
`high`, `xhigh`. A model's `thinking.style` says how a level becomes request parameters.
The translations live in `lxa_provider`:

| style | off | low | medium | high | xhigh | for |
|---|---|---|---|---|---|---|
| `effort` | `reasoning_effort: none` | `low` | `medium` | `high` | `xhigh` | OpenAI Chat; Shifter's Qwen 4 and Inkling (Shifter maps these names onto each model's own) |
| `deepseek` | `thinking: {type: disabled}` | enabled, `reasoning_effort: low` | enabled, `high` | enabled, `high` | enabled, `max` | DeepSeek V4 |
| `qwen` | `chat_template_kwargs: {enable_thinking: false}` | on | on | on | on | Qwen 3.6 (thinking is on or off) |
| `responses` | `reasoning: {effort: none}` | `low` | `medium` | `high` | `xhigh` | the Responses API (with `summary: auto`) |
| `none` | | | | | | a model with no thinking control |

- A style that has fewer distinct levels shows only those. `qwen` shows `off` and `high`;
  asking for `medium` gives the nearest level that exists.
- `levels:` adds parameters at any level, merged after the translation. Qwen's
  recommended sampling without thinking is an example (temperature 0.7, top_p 0.8,
  presence_penalty 1.5). `levels:` can also replace a level's translation outright with
  `{replace: {...}}`, for a server that spells things its own way.
- `default:` is the model's starting level. An agent definition can set `thinking: low`
  (an explore subagent, say). The session's choice wins over both.
- **Ctrl+T** cycles the levels the model has. The footer shows the level next to the
  model ("qwen3.6 · high"), and the command palette has a "Thinking level" `Select`.
- Variants stay for everything else (sampler presets such as `coding` and `general`).
  OpenCode's `no-thinking` variant becomes the level `off`, and
  `lxa config import-opencode` translates such variants into `thinking:` blocks.

**Preserved thinking.** Thinking models reason better, and serve faster, when their
earlier thinking is sent back.
- With `thinking.preserve: true`, every earlier assistant message carries its thinking in
  `thinking.field` (default `reasoning_content`). A message with none carries `""`, since
  DeepSeek wants the field on every assistant message.
- For `qwen` and `effort` styles it also sends `chat_template_kwargs: {preserve_thinking:
  true}`, so the template keeps the earlier `<think>` blocks instead of stripping them.
  Shifter keeps them by default anyway (`--no-preserve-thinking` turns that off), and
  vLLM and llama.cpp serve Qwen 3.6's template the same way.
- The prompt is then exactly the last request plus what came after, so the server's
  prefix cache (KV cache) is reused on every turn. Without it, the template rewrites the
  previous turn each time the user speaks, and the whole tail is processed again.
- This is what the user's OpenCode setup does: `compatibility.reasoningField:
  reasoning_content` makes OpenCode send reasoning on every assistant message, and Shifter
  preserves it.
- With `preserve: false`, thinking is sent back only within the current tool loop (the
  assistant messages after the last user message). DeepSeek and Qwen need at least that
  while they call tools.
- The default is `true` for `deepseek`, `qwen` and `effort`, and `false` for `responses`
  (that API carries its own encrypted reasoning items).
- The cost is context: preserved thinking fills the window faster. Compaction's pruning
  step (section 9.2) also drops the thinking of turns outside the verbatim tail.

### 3.4 Live reload

lxa notices changes to its files while it runs; nothing needs a restart. OpenCode does the
same (`packages/core/src/config.ts` and `config/watch.ts`). It watches each config root and
the parent of each config file, so that a file deleted and created again is seen, debounces
for 100 ms, reloads, and tells the rest of the app only when the result differs.

**What is watched:**
- `~/.config/lxa/` and the project's `.lxa/`: `config.yaml`, `agents/`, `skills/`, `themes/`
- `~/.config/lxa/` and the project's `.lxa/`: `agents/`, `skills/`, `commands/`
- the instruction files the system prompt has (7.11): the user's `AGENTS.md` (or
  `~/.claude/CLAUDE.md`), and `AGENTS.md` and `CLAUDE.md` from the repository's top down to
  the working directory

**How:** a new library module, `lib/fswatch.lxl`.
- It uses inotify on Linux, waited on as a task like any other file descriptor.
- It watches directories, not files, so the save styles editors use (write a temporary
  file, then rename it over the old one) are seen.
- Events are debounced for 150 ms per root.
- Content is hashed, so a touch, or lxa's own write from the settings dialog, does not
  reload twice.
- Where inotify fails (a network file system, or too many watches), it falls back to
  polling `stat` every 2 s.

**What happens on a change:**

| Changed | Takes effect |
|---|---|
| providers, models, params, thinking, compaction | from the next request. A request in flight keeps what it started with. The model picker updates at once. |
| a model the session uses is removed | the session keeps its model ref. The next request stops with a notice, and the model picker opens. |
| `ui:` (theme, view defaults), themes, `keys:` | at once, on the next frame |
| agent definitions | new and changed agents appear in the pickers and the Tab cycle at once. A running agent keeps the definition it started with, because its system prompt is part of its cached prompt and of its resume record. `/agent reload` applies the new one to the current agent. |
| skills, subagents | the `skill` and `task` tools use the new ones at once. The main agent is told with its next prompt, by a note listing the new, changed and removed skills and subagents its tools can reach, not by rewriting its system prompt, so the prompt cache holds (section 3.3). Built 2026-12-04. |
| `AGENTS.md`, `CLAUDE.md` | the same: a note with the next prompt ("sub/AGENTS.md changed. Its text now:" and the text) |
| API key sources | re-read when they change, and after any 401 |

**A bad edit** keeps the last good config. A toast shows the error with its file and line,
and `/config` shows the full `lxa config check` report. Once the file is fixed, the next
save reloads it.

**Every reload is visible:** a short toast says "config reloaded", "agent reviewer added" or
"2 new skills", and the session's log records it.

### 3.5 Images (built 2026-12-04)

OpenCode's way, read in `~/Work/ref/opencode`: Ctrl+V reads the clipboard (an image first,
text otherwise); a pasted path or `file://` URL of an image becomes an attachment, a virtual
`[Image N]` chip in the prompt; it is sent as a data URI; a model whose models.dev entry
lacks image input gets the text "Cannot read ... (this model does not support image input)"
instead; and once a request's inline images pass 25 MiB the oldest are dropped down to
15 MiB, each replaced by a note. Its read tool returns PNG, JPEG, GIF, WebP and PDF as media.

lxa does the same, smaller (`cmd/lxa_attach.lxl`):
- **Attaching.** Ctrl+V runs `wl-paste` (Wayland) or `xclip` (X11) on a task, within 3 s.
  A paste that is nothing but paths of image files (quoted, `file://`, backslash-escaped,
  one per line) attaches them; anything else is pasted as text. A chip is a text-area block
  (`TextArea.insertBlock`): Backspace deletes it whole, and a deleted chip's image is not
  sent. PNG, JPEG, GIF and WebP only, known by their first bytes, up to 5 MiB each.
- **Storing.** The bytes go to the blob table once. An entry holds `Part.Image{blob, mime,
  name, note}`; the prompt's images are entries after its text, in the same user turn. A
  queued prompt keeps its images in the inbox's `attachments` column, and Up gives them back
  with its text.
- **The read tool.** An image file is not "binary": the result says what it is, and an
  image entry follows the result. The request puts it in a user message after the step's
  tool messages (a tool message carries only text).
- **Requests.** Only while a request is written does an image get its data (base64, from the
  blob table): Chat Completions `image_url` parts, Responses `input_image` items, each after a
  text part naming it. Past 12 MiB of base64, the oldest are left out down to 8 MiB (lower
  than OpenCode's, for lxa's memory budget), each replaced by a note telling the model not
  to describe it from memory. The cut moves only every few images, so a prompt cache keeps
  working between moves. An image counts as 1,500 tokens in the context estimate.
- **Which models.** `images: true|false` on a model in the config; without it, the server's
  model list is asked once a request carries an image (OpenRouter's
  `architecture.input_modalities`, or `modalities.input`), as for the context size: the
  config wins (the user's rule). ChatGPT plan models take images; the OpenCode importer
  carries `modalities.input` or `attachment` across. A model that takes none, or that
  nobody has said takes images, gets a note in each image's place, and the user a notice
  when the newest prompt brings one.

Not done: PDFs, images in `lxa run`'s arguments, and showing the image itself in the
terminal (kitty or sixel).

### 3.2 API keys

Keys never appear in the conversation, in the lxa database, in logs or in the repository.
- Each provider names where its key comes from: `apiKey: {"env": "NAME"}`,
  `{"command": [...]}` or `{"file": "path"}`.
- An environment variable named in the catalog (`DEEPSEEK_API_KEY`) overrides that source
  for a single run.
- lxa reads the key once at start, keeps it in memory only, and redacts the
  `Authorization` header in any debug output.

**For DeepSeek:** the key goes in the GNOME keyring, which is running on this machine
(`gnome-keyring-daemon`, `secret-tool`):

```json
"deepseek": {
  "baseURL": "https://api.deepseek.com",
  "apiKey": { "command": ["secret-tool", "lookup", "service", "lxa", "provider", "deepseek"] },
  "models": { "deepseek-flash": { "name": "DeepSeek V4.1 Flash" } }
}
```

The user stores it once, by either route. Neither prints it.

```sh
# type or paste the key at secret-tool's hidden prompt
secret-tool store --label='DeepSeek API key (lxa)' service lxa provider deepseek

# or copy the one OpenCode already holds: its value is JSON text {"type", "key"}; take .key
printf %s "$(sqlite3 ~/.local/share/opencode/opencode.db \
  "select json_extract(json_extract(value, '\$'), '\$.key') from credential where integration_id = 'deepseek'")" |
  secret-tool store --label='DeepSeek API key (lxa)' service lxa provider deepseek

# check it is there without showing it: prints the length only
secret-tool lookup service lxa provider deepseek | wc -c
```

Shifter needs no real key; its config keeps its placeholder.

### 3.2a Signing in with a subscription (built 2026-12-04)

As OpenCode does (`packages/core/src/plugin/provider/chatgpt.ts`, read 2026-12-04), a
ChatGPT plan can stand in for an OpenAI API key: `lxa login chatgpt` (`cmd/lxa_signin.lxl`).
- **The sign-in** is OpenAI's for third-party agents. The first one asks OpenAI to
  register a client for the user under lxa's own name (`client_id=dynamic_agent_client`,
  `agent_name_hint=lxa`); the callback on a loopback port (`127.0.0.1:PORT/auth/callback`)
  says its id. PKCE (S256), state and nonce as usual; the scope includes
  `chatgpt.tokens.use.direct` ("token sharing"), which the user must allow. Signing in
  again reuses the account's client, with its email as the hint.
- **The browser** is `xdg-open` (`cmd /c start` on Windows), whose child is released at
  once: dropping a child SIGKILLs it, which killed the browser before xdg-open had handed
  the address over (fixed 2026-12-12; the image and SVG viewers had the same bug). The
  address stays on screen in the wait step, where `c` copies it and `o` opens it again.
- **The tokens** (access, refresh, expiry) are one keyring item, `service lxa signin
  chatgpt`. Each request reads it; one with under 5 minutes left is refreshed first, and
  a 401 refreshes it at once. One task refreshes at a time (a refresh token may be good
  once). `lxa logout chatgpt` revokes the refresh token and removes the item.
- **The ID token** gives the account's email; its issuer, audience, nonce and expiry are
  checked. It came from the token endpoint over TLS, so its signature is not
  (OpenID Connect Core 3.1.3.7).
- **The account** (email, client id, and the models `GET /v1/models` lists for it:
  visibility `list` and `supported_in_api`) is kept in `signin/chatgpt.json` in lxa's data
  directory. Loading the config adds a provider `chatgpt` from it: the Responses API at
  `https://api.openai.com/v1`, key `{signin: chatgpt}`, no prices (the plan pays). A
  `chatgpt` provider in the config wins. `lxa login` never edits `config.yaml` (the YAML
  writer keeps comments but not the user's alignment).
- **Requests** carry `session-id`, `thread-id` and `x-client-request-id` (one per lxa
  agent), which ChatGPT keys its prompt cache to. Errors whose code starts with
  `subscription_sharing_` or `chatpass_` (the plan's limits) are not retried.
- **Not done yet:** zstd request bodies (OpenCode sends them: ChatGPT refuses
  uncompressed bodies over about 1 MiB), and sending reasoning back (`store: false` with
  encrypted reasoning items).

**Google:** OpenCode's "Sign in with Google (AI Ultra)" uses OpenCode's own
Google-allowlisted OAuth client. lxa has no such client and does not borrow OpenCode's,
so Gemini is used with an API key, through Google's OpenAI-compatible endpoint
(`https://generativelanguage.googleapis.com/v1beta/openai`, `api: chat`, thinking style
`effort`). Gemini 3 and later put a thought signature on tool calls
(`extra_content.google.thought_signature`) and answer 400 when a call comes back without
it. So a tool call part keeps the provider's `extra_content` as given (`Part.ToolCall.extra`,
stored with the call), and lib/openai writes it back on the call. Google's dummy signature
(`skip_thought_signature_validator`) is not used: Google calls it a last resort that
lowers the model's quality. Gemini streams each tool call whole and without `index`; a
piece without an index that has an id is the next call (lib/openai's ChatParser).

## 4. Storage: one SQLite database

`~/.local/share/lxa/lxa.db`, opened in WAL mode with a busy timeout. There is one database
per user, shared by every lxa process (one per terminal), so search covers all projects.
`lib/sqlite` sends its blocking calls to the helper pool, so a write never stalls the UI
task.

Checked today on this machine: SQLite 3.54.0 through `lib/sqlite`, with FTS5 and the
`porter unicode61` tokenizer, returns `...session about raw [terminal] mode` for the query
`terminals`.

### 4.1 Tables

```sql
project  (id, path UNIQUE, name)
session  (id, project_id, title, title_source, created, updated, -- title_source: prompt | auto | user
          status,                                               -- active | archived
          owner_pid, owner_heartbeat,                           -- who is driving it now
          forked_from NULL)                                     -- (session, entry) it was forked at
agent    (id, session_id, parent_id NULL, label,                -- 'build', 'explore-2'
          base_agent NULL, base_seq NULL,                       -- a branch: inherits base's entries up to base_seq
          superseded_by NULL,                                   -- set when a revert replaces this branch
          def_name, model, variant, color,
          state,          -- idle | running | waiting | done | failed | stopped
          segment,        -- current compaction segment number
          draft,          -- text of a reply still streaming (display only)
          created, updated)
entry    (id INTEGER PRIMARY KEY,                               -- append-only transcript
          agent_id, segment, seq, created,
          role,           -- user | assistant | tool | system | note
          kind,           -- text | reasoning | tool_call | tool_result | message | summary
          call_id, tool, status,                                -- for tool calls: pending | running | done | interrupted
          data,           -- the part as JSON, exactly what the provider adapter needs
          snapshot NULL,  -- on user prompts and before edits: the git tree id of the files (section 10)
          search_text)    -- plain text for the index (may be shorter than data)
inbox    (id, to_agent, from_agent, body, created,              -- from_agent 'user' for your prompts
          delivery,       -- turn_end (queued) | next_step (send now)
          delivered_entry NULL)                                 -- NULL until delivered; editable until then
blob     (hash PRIMARY KEY, size, zstd)                         -- large tool outputs and pastes, compressed
setting  (scope, key, value)                                    -- UI state: favourites, recent models, theme
entry_fts USING fts5(search_text, content='entry', content_rowid='id',
                     tokenize='porter unicode61 remove_diacritics 2')
```

OpenCode's own schema (`session_v2`, `session_message`, `session_part`, `session_inbox`
with a `wake_on_restart` flag, `event`) has the same overall shape. It has no full-text
index.

### 4.2 Rules

- **Append-only.** Entries are never edited or deleted.
  - Compaction starts a new segment.
  - A revert or a fork starts a new **branch**: an agent row with `base_agent` and
    `base_seq`. Its transcript is its base's entries up to `base_seq`, then its own. No
    entries are copied, and the old branch stays readable and searchable.
  - The only fields that change are `status` on a tool call and the state columns of
    `agent`.
  - An `inbox` row is not part of the transcript until it is delivered. Until then it can
    be edited or deleted (section 7.6).
- **Write before acting.** An entry is committed before the action that depends on it:
  a request is sent only after its transcript is on disk, and a tool runs only after its
  call is recorded as `running`. Section 5 relies on this.
- An assistant reply is committed as entries when its stream ends. While it streams, its
  text goes to `agent.draft` about once a second, so it can be shown after a crash, but it
  is not part of the transcript.
- Tool output over 16 KiB goes to `blob`, compressed with `lib/zstd`. The entry keeps the
  first and last few KiB for the model, plus the blob hash.
- The database holds everything the agent saw, secrets included. The file is 0600.
  `lxa gc --older 90d` archives or deletes old sessions.

### 4.3 Session titles

Every session gets a short title, as in OpenCode (`packages/core/src/session/title.ts`).
The title shows in the header, the `/resume` list, `lxa sessions`, and the terminal's
window title (OSC 2). `/resume <words>` matches on it.

1. **At once:** when the first prompt is stored, the title is its first line, cut to 60
   characters (`title_source = prompt`). A session is never untitled on screen.
2. **Named by a model, after the first turn:** when the main agent's first turn ends, one
   small request names the session (`title_source = auto`).
   - It waits for the turn so that, on a local server that serves one request at a time,
     it never delays the work.
   - Like OpenCode's prompt, it frames the prompt as text to be named, not answered:
     "Here is the first message of the conversation: <message>…</message> Reply with only
     the title."
   - It sends at most 2,000 characters of the prompt, and asks for no more than 100.
   - The title is the first non-empty line of the reply, with quotes and Markdown
     stripped.
   - If the request fails, the prompt title stays. Nothing retries, and there is no error
     on screen (only a log line).
3. **`/title`** names the session again from the conversation so far: the first prompt and
   the recent exchanges, at most 8,000 characters, asking for "a different title" (as
   OpenCode does). **`/rename TEXT`** sets a title by hand (`title_source = user`).
4. **A title set by hand is never replaced automatically.** A model title that arrives
   after the user renamed the session is dropped. The write is
   `UPDATE … WHERE title_source <> 'user'`.
5. **Subagents** are labelled by the description passed to `task`, with no model call.
   A fork is titled after its parent, with "(fork)" added (section 10).

**Which model:**

```yaml
title:
  auto: true          # name sessions after their first turn
  model: ""           # empty: small_model if set, else the session's model
  thinking: off       # the level for the naming request
```

The default is the cheapest choice that keeps text where it is: `small_model` when it is
set, otherwise the session's own model with thinking off. A local session is not named by
a cloud model unless the config says so; `lxa config check` gives the same notice as for
compaction (9.2).

**Resume:** a session whose first turn ended but has no model title gets one at its next
idle moment.

## 5. Quit and resume, subagents included

The agent loop is a **state machine driven from the database**. Nothing needed to
continue lives only on a task's stack. Each agent's next step is decided from its last
entries:

| Last state on disk | Next step on resume |
|---|---|
| last entry is a user message, tool results or a delivered message | send the request again (it was in flight or not yet sent) |
| tool call `pending` | run it |
| tool call `running`, read-only tool (`read`, `grep`, `glob`, `list`, `history_*`) | run it again |
| tool call `running`, tool with side effects (`bash`, `write`, `edit`) | record an error result: "lxa stopped while this ran; it may have partly run, so check before repeating it" |
| `task` call waiting for a subagent | leave it pending: the subagent's final report completes it when the subagent finishes |
| `waiting` on `wait(...)` with mail in `inbox` | deliver the mail and continue |
| `idle` (waiting for the user) or `done` | nothing |

This is why a `task` call is completed from the database, not from a stack frame: a
parent can wait across a restart while its children resume.

**Quitting.** `Ctrl+C` on an empty prompt shows "Ctrl+C again to exit" for 2 s; a
second press (or `/quit`) exits at once, with no question. Since everything resumes, the
exit line says what will carry on next time ("2 agents will resume with lxa -c").
Running commands get SIGTERM, then SIGKILL, as
`proc` already does for cancellation, and their calls are marked `interrupted`. A crash
or `kill -9` leaves calls `running`, and the table above handles them the same way. One
gap: a command started by a crashed lxa can outlive it, so we start commands in their own
process group and record the group id, and resume kills any group that is still alive.

**Resuming: everything carries on exactly where it was.** This is the user's decision.
- **The ways in:**
  - `lxa -c` (`--continue`) resumes the latest session in this directory.
  - `lxa -s ID` resumes a given session.
  - Inside lxa, `/resume` opens the Sessions dialog, and Enter on a session resumes it.
    `/resume ID` or `/resume <title words>` resumes directly.
  All three do the same thing.
- **What carries on:**
  - Every agent, the main agent and each subagent, carries on from its last saved step
    with its next turn, using the table above.
  - A main agent that was part-way through its work carries on with it.
  - Subagents that were running carry on, and a parent waiting on them keeps waiting.
  - Queued prompts and undelivered messages are delivered as if lxa had never stopped.
  - An agent that was waiting for you keeps waiting.
- **What you see:** the banner says what came back, e.g. "resumed: build running (stage 3
  of 4); explore-2 running; review-1 running; 1 queued prompt". `Esc Esc` stops any of
  them as usual.
- **Opening a session from `/resume` while another is running** asks first: stop this
  session's agents (they resume when you come back to it), or cancel. One process drives
  one session at a time.
- "Last saved" is always the last step. Every step is committed before the next one
  starts (section 4.2), so there is no save point to lose.
- `--paused` opens a session with every agent held (for looking without spending tokens).
  `r` on the banner then starts them.

**One driver per session.** `session.owner_pid` and a heartbeat stop two lxa processes
from driving the same session. A second process opens the session read-only, offers to
take over only when the owner's pid is gone, and otherwise lets the user watch.

**Test:** a gate test kills lxa with SIGKILL at fixed points: mid-stream, mid-`bash`,
mid-`edit`, while a parent waits on two subagents, and with mail queued. After each kill
it resumes and checks the transcripts against a fake provider.

## 6. Searching history

Two tools for the model:

- `history_search{query, scope: "session" | "project" | "all", agent?, since?, limit?}`
  gives hits as `{entry, session title, date, agent, kind, snippet}`, ranked by bm25
  weighted towards recent entries.
- `history_read{entry, before: 5, after: 5}` gives the entries around a hit as text, with
  long outputs trimmed (the full output can be fetched from `blob`).

When a segment is compacted, the summary that starts the next segment ends with one line:
"Earlier turns of this session are stored; search them with history_search." The model
can then recover the details the summary dropped. With scope `project` or `all` it can
also find "what we decided about X last week".

What goes into `search_text`:
- user prompts, assistant text, summaries and messages between agents, in full
- tool calls as one line ("bash: git log -5", "edit lexell/lib/term.lxl")
- the first 4 KiB of each tool result
- reasoning, depending on a setting, because it can be large

For people:
- the `/search` dialog (section 7.4), with live results; Enter opens that session
  scrolled to the hit
- `lxa search "query"` from the shell

Later, if keyword search misses too much: embeddings from a local model, with a vector
table. That waits until we see real misses.

## 7. The TUI: what OpenCode does, and how we do it in Lexell

### 7.1 What OpenCode's TUI does (from `packages/tui/src`)

- **Session layout** (`routes/session/index.tsx`, `sidebar.tsx`): the transcript scrolls
  in the main column. A 42-column sidebar on the right (`SESSION_SIDEBAR_WIDTH`) holds:
  - the session title
  - context used and its limit, and cost
  - the todo list
  - MCP servers
  - changed files
  It shows by itself when the terminal is wide enough. The prompt sits at the bottom; a
  footer under it shows agent, model and variant, and key hints.
- **Agent colours** (`context/local.tsx` `agent.color`): an agent's `color` from its
  definition, or else the theme's categorical palette indexed by the agent's position in
  the list of visible agents. The colour marks:
  - the prompt's left rail and border
  - the agent's name in the footer
  - the agent label on each message
  Tab cycles the primary agents.
- **Agent definitions** (`packages/schema/src/config/agent.ts`):
  - `mode: primary | subagent | all`
  - `hidden`, `color`, `steps` (maximum turns), `disabled`
  - `permissions` (rules of action, resource and effect), `system`, `description`
  - model settings
  Primary and `all` agents appear in the Tab cycle and the agent picker; subagent-only
  agents are reachable only through the `task` tool or an `@mention`.
- **Skills** (`packages/core/src/skill.ts`): folders with a `SKILL.md` (front matter
  `name`, `description`). Only names and descriptions go into the prompt, and a tool loads
  the body on demand. There is a `/skills` dialog.
- **Dialogs** (`ui/dialog.tsx`):
  - One modal host draws a dimmed full-screen backdrop (black at alpha 150) and a box 60,
    88 or 116 columns wide, placed a quarter of the way down.
  - A header holds the title and "esc"; the body sits under it, with key hints in a footer.
  - Dialogs chain with `replace`: picking a model then opens the variant picker.
  - Clicking the backdrop closes the dialog.
- **One generic picker** (`ui/dialog-select.tsx`, 1,009 lines) does most dialogs:
  - a filter input that fuzzy-matches as you type (title weighted above category)
  - options grouped under category headers
  - a `▌` bar on the selected row and a `●` on the current value
  - a description, plus a right-aligned footer value per option
  - extra actions with their own keys, listed in the footer (favourite, delete, rename)
  - `onMove` for live preview: the theme picker re-themes the screen as you move
  These dialogs are built on it:
  - the model picker: Favorites, then Recent, then one group per provider
  - variant, agent, theme, sessions, skills, MCP
  - the command palette (Ctrl+P)
  - **settings** (`component/dialog-config.tsx`): one option per setting, grouped as
    Appearance, Session, Tabs, Diffs, Input, Alerts, Terminal; ←/→ changes the value in
    place
- **Themes** (`theme/assets/*.json`): `defs` (named colours) plus `theme` tokens that each
  have a dark and a light value; about 30 ship. The **`system`** theme, which the user has
  selected (`cli.json`), builds a theme from the terminal's own colours. It asks the
  terminal for the background, the foreground and the 16 palette colours, and derives
  greys, muted text and diff tints from them. So OpenCode follows the Omarchy theme.
- **Other parts:**
  - a leader key (Ctrl+X) and configurable keybindings
  - toasts
  - tool calls shown as one compact line with a status, which expands to the detail
  - diffs, side by side when the terminal is wide
  - reasoning shown dim
  - a prompt with chips for pastes and files, `@` and `/` completion pop-ups, `!` for
    shell mode, history and a stash

### 7.2 How we build it in Lexell

**Immediate mode, not a reactive tree.**
- Each frame calls `render(&state, mut &screen)`, which draws the whole UI into a cell
  buffer from plain records.
- The new buffer is diffed against the last one, and only the changed cells go to the
  terminal, inside synchronized-output markers (DEC 2026) so the screen does not flicker.
- A full redraw of 200×60 cells is trivial, so we draw only when something changed, at
  most 60 frames a second.
- This suits single ownership: UI state is ordinary owned records changed by one task,
  with no observer graph and no closures holding parts of the state.

**Layout without flexbox.** OpenCode needs Yoga because plugins add components anywhere.
lxa has a handful of fixed screens, so `Rect` with `splitTop/Bottom/Left/Right(n)`,
`inset` and `centre(w, h)` is enough.

**Modules:**

| Module | Contents |
|---|---|
| `lib/term.lxl` | raw mode, size, SIGWINCH, stdin as a task; key decoder (CSI/SS3, kitty keyboard protocol, bracketed paste, SGR mouse); alternate screen; **colour queries (OSC 10/11 and OSC 4) for the system theme**; OSC 52 clipboard; synchronized output |
| `lxa_screen` | `Cell{grapheme, fg, bg, attrs}`, the double buffer, the diff-to-ANSI writer, alpha blending for the dialog backdrop |
| `lxa_text` | styled spans, wrapping with `unicode_width`, Markdown (`lib/markdown` tree) to spans, diff rendering, simple per-language highlighting |
| `lxa_theme` | OpenCode's theme JSON format (`defs` plus dark/light tokens), our built-in themes, `system` derived from the terminal's colours as OpenCode does |
| `lxa_widgets` | `TextArea` (the prompt), `Select` (section 7.3), spinner, toast |
| `lib/tui_scroll` | the transcript view: a virtual list scrolled by anchor, reflow on resize, jump pills (section 7.8) |
| `lxa_dialogs` | the dialog stack and every dialog in section 7.4 |
| `lxa_ui` | the session screen, sidebar, footer, key routing, the frame loop |

**One UI task.** It waits on `task.any` of:
- a key or mouse event
- an event from the agents' bus
- a resize
- the spinner tick

It updates the state, marks it dirty, and draws. Agents never touch the screen. The
headless `lxa run` uses the same core and bus without any of this.

### 7.3 The `Select` widget

One record does what `dialog-select.tsx` does:

```
type SelectOption = record {
    title: str; description: str; category: str; footer: str
    value: str; current: bool; disabled: bool; color: Option[Rgb]
}
type SelectAction = record { key: Key; label: str; command: str; needsSelection: bool }
type Select = record {
    title: str; options: []SelectOption; actions: []SelectAction
    filter: TextArea; shown: []int; selected: int; scroll: int; preview: bool
}
```

- `update(key)` returns `Moved(value)`, `Chosen(value)`, `Action(command, value)` or
  `Closed`. The dialog that owns the `Select` decides what each means.
- Live preview is just `Moved`.
- The settings dialog turns ←/→ into a change of value.
- Fuzzy matching is a small fzf-style scorer: subsequence match, with bonuses for word
  starts and runs, and the title weighted above the category.
- `Select` is pure state, so it is tested with key sequences and no terminal.

### 7.4 Dialogs

| Dialog | Key | Built on |
|---|---|---|
| Command palette | Ctrl+P | Select over every command, grouped |
| Models | Ctrl+X M | Select: Favorites, Recent, then per provider; `f` toggles a favourite; picking a model with variants chains to Variants |
| Variants | Ctrl+X V | Select |
| Agents | Ctrl+X A | Select over primary agents, each in its colour |
| Themes | Ctrl+X T | Select with live preview |
| Sessions | Ctrl+X L | Select grouped by day; actions rename, delete, fork |
| Timeline | Ctrl+X H | Select over this session's prompts, newest first, with times; moving scrolls the transcript to that prompt; Enter opens Message actions |
| Message actions | (from Timeline, or a click on a prompt) | Select: Jump to, Revert, Copy, Fork |
| Settings | Ctrl+X , | Select grouped by category; ←/→ changes the value; saved to `setting` |
| Search | Ctrl+X / | Select fed by FTS as you type; Enter opens the hit |
| Skills | Ctrl+X K | Select; Enter inserts `/skill-name` |
| Agents running | Ctrl+X G | Select over this session's agents with state; Enter switches the view into that agent |
| Permission | (when needed) | buttons: allow once, allow always, deny |
| Confirm, rename | (when needed) | buttons, text input |

Keys follow OpenCode's defaults where it has one, and all of them can be changed in config.

### 7.5 Feedback while busy, and interrupting

While anything runs, the screen shows that it is working and what it is doing.

- **The activity line** is the bottom line of the screen, under the prompt box and the
  tasks area (section 7.12). In order:
  - a Braille spinner (`⣾⣷⣯⣟⡿⢿⣻⣽`, 8-dot Braille with the empty dot moving clockwise), in the agent's
    colour
  - what is happening now, in a few words: "Thinking", "Reading lexell/lib/term.lxl",
    "Running `git status`", "Waiting for the model", "Retrying in 4 s (429)"
  - the time this turn has run
  - output tokens so far
  - the stop hint: `esc to interrupt`, which becomes `esc again to interrupt` once armed
- **No pulse bar** (the user, 2026-12-04): a bar sweeping along the prompt box's edge
  read as part of the input area. The spinner at the bottom left, as in OpenCode, is the
  only animation.
- **Animation costs nothing when idle.** The UI task runs a 10 fps tick only while an
  agent is busy. Because only changed cells are written, a tick sends a few bytes. When
  everything is idle there is no timer and no wake-up.
- **Stall warning:** if no bytes arrive from the model for 20 s, the activity line says
  so ("no response for 20 s"), so a hung local server is not mistaken for thinking.
- **Reading the prompt.** A local server can take minutes to read a long prompt before
  its first token. Shifter reports its progress as it goes: chunks with an empty delta
  and a top-level `prefill` object (`done`, `total`, `cached_tokens`, `tok_s`, `eta_s`;
  shifter-780m/README.md). The activity line then reads "Reading the prompt 33% · 4.0k
  of 12.2k tokens · 12.2k cached · 910 tok/s · 9 s left", then "Prompt read · 12.2k
  tokens in 14 s" until the first token. Each progress chunk counts as hearing from the
  server, so the stall warning stays away.

**Interrupting** (`Esc`, then `Esc` again within 5 s, as OpenCode does; one `Esc` only
arms it, so a stray key cannot stop a long run):
- The stream to the model is cancelled. Running tools get SIGTERM, then SIGKILL.
- The partial reply is kept as an entry marked `interrupted`. Each unfinished tool call
  gets the result "interrupted by the user".
- The agent goes `idle` with its transcript valid, so the next prompt simply continues.
- **Take back:** if you interrupt before the model has answered with any text or tool
  call, your prompt goes back into the editor and is dropped from the transcript, as in
  OpenCode. The likeliest reason to stop that early is to reword it.
- Subagents: `Esc Esc` stops the agent whose view you are in. Stopping the main agent
  also stops its foreground subagents. The Agents dialog has "stop" per agent and
  "stop all".
- `Ctrl+C` clears the prompt; on an empty prompt, pressed twice, it quits (section 5,
  section 7.9).

### 7.6 Prompts while busy: queue, send now, edit

You can always type, whatever the agents are doing.

- **Enter queues the prompt** (`delivery = turn_end`). It is delivered when the agent's
  current turn has completely finished: every round of tool calls and the final answer.
  This is the default the user asked for.
- **Send now** (`Alt+Enter`, or "send now" on a queued item) sets
  `delivery = next_step`, as Antigravity offers. It goes in at the next step boundary:
  after the running tool calls return, before the next request to the model. It
  steers the turn in progress without stopping it. OpenCode makes this its default; a
  setting `prompt.busy` (`queue` or `steer`) lets either be the default.
- **Queued prompts are shown above the prompt box** as a short stack, one line each,
  dimmed, numbered: `queued 1 · fix the test too`. On an empty prompt, `Up` takes the last
  queued prompt back into the editor to change it. Enter puts it back in the queue, in
  its place. The queue dialog (`Ctrl+X Q`) lists them all, with edit, delete,
  "send now" and reorder.
- **Already delivered?** Use Revert (section 10): it puts the prompt back in the editor
  and undoes what followed. Or use the take-back interrupt above.
- Queued prompts are `inbox` rows, so they survive quitting and are delivered after a
  resume.

### 7.7 Summary view (default) and detailed view

The transcript has two views of the same data. `Ctrl+O` switches between them at any
time, for the whole session or for one turn (click or Enter on a turn's header).
Everything is stored either way (every reasoning token included), so switching is
instant, and works on resumed and old sessions.

**Summary view, the default, after Antigravity's:**

```
▌ make lexdb's COPY accept zstd input                                  build
  ✓ Read the COPY path and the zstd module
  ✓ Add a zstd reader stage                       edited 2 files  +84 −6
  ◐ Run the lexdb COPY tests                      ⠼ Running lexdb.py -j 4 copy   0:41
  ○ Update the docs
    explore-2  ✓ found 3 call sites of applyBulkAppend
```

- **A plan of stages.** The model is asked, in the system prompt, to start any task with
  more than a couple of steps by calling the `plan` tool with a short list of stages. It
  then updates the plan as it moves: which stage is active, which are done, and a short
  `activity` text. The plan renders as a checklist: `✓` done, `◐` active, `○` waiting,
  `✗` failed.
- **Under the active stage, one status line** says what it is doing now: the `activity`
  from the last plan update, or, if the model did not give one, a line made from the
  current tool call ("Running `lexdb.py -j 4 copy`").
- **Finished stages collapse** to one line with a tally ("read 4 files", "edited 2 files
  +84 −6", "ran 3 commands, 1 failed"). Enter expands one in place.
- **Subagents** show as one line each under the stage that started them: their colour,
  spinner and current activity. Enter opens the subagent's own view.
- **Text the model writes for you** (questions, the final answer) always shows in full,
  in both views. A reply followed by more tool calls in the same exchange ("I'll run the
  tests first.") is part of the work: the summary view hides it with the calls.
- **The tally line's mark** is ✓, ◐ while a call runs, ⊘ when one was interrupted, and ✗
  when the last call failed (a turn that ends on a failure should not show a tick).
- **Reasoning is hidden in this view.** While the model thinks, the activity line says
  only "Thinking". It used to show the newest line of the reasoning, but that changed too
  fast to read and distracted (the user, 2026-12-04).
- **The plan's stages** (the user's choice, after Antigravity): ✓ done in grey, ● active
  in bold yellow, ○ to come in bold white, ✗ failed in red, with no numbers. While a
  plan has a stage active or to come, the activity line starts "Step k of n". The model
  is told the user follows its work through the plan, so it keeps the stages current.
- **Short tasks have no plan.** A task of one or two steps gets no stage list: the
  turn shows its status line and the collapsed tally of what it did. There is no fallback
  for models that cannot plan (section 3).

**Detailed view** shows everything as it streams: reasoning tokens (dim), every tool call
with its arguments, outputs (long ones trimmed with "expand"), diffs, and timings and
tokens per round.

A setting chooses the default view; another chooses whether reasoning streams in the
detailed view or shows as a collapsed "thought for 12 s" line.

**The last answer as written** (built 2026-12-04, the user's request): `/copy` puts the
newest answer of the agent in view on the clipboard as the model wrote it (its Markdown,
not the screen's rendering), through `wl-copy` on Wayland, else the terminal (OSC 52).
`/save [FILE]` writes it to FILE (relative to the working directory), or to a new
`lxa-answer-SESSION-N.md` there; an existing file is not replaced.

**Selecting with the mouse** (built 2026-12-04, the user's request; OpenCode's
`terminal.copy: select` default): dragging selects, a double click a word, a triple click a
line, and the text goes on the clipboard when the button comes up (`wl-copy`, else OSC 52),
with a "copied N characters" toast. The selection stays lit until a key, a click or Esc.
`lib/tui_select.lxl` does it for any screen: rows are named by keys in content order (the
scroll view's item and line, `ScrollView.shownKeys`), so a selection stays on its text while
output streams, and dragging past the transcript's edge scrolls it. The text comes from the
cells as drawn, each selected row read again every frame, so rows scrolled through while
dragging are copied too. `tui_text` marks each wrapped line (`Line.soft`: at a space, or
inside a word) and the columns of decoration before its content (`Line.lead`: a rail, an
indent; a Markdown list's marker is content); `tui_text.draw` notes both per screen row, so
a copied paragraph is one line again and rails are left out. The indentation all lines share
is taken off. In the transcript, selection works within the transcript; elsewhere it covers
the whole screen.

### 7.12 The tasks area and agent views

The user's request (2026-12-04), after Antigravity and OpenCode:
- **The tasks area** sits between the prompt box and the activity line. It lists the
  session's subagents that are working, and for 10 s those that just stopped: a spinner
  (or ✓ ✗ ⊘) in the agent's colour, its label, what it is doing now, and its time. At
  most four rows, then "+N more". With nothing running it takes no space.
- **Down on an empty prompt** moves into the tasks area (Up takes back the newest queued
  prompt, so Down is free). Up and Down move, **Enter opens** the agent's view, Delete
  stops it, Esc returns to the prompt.
- **An agent's view** is its own transcript, queue and prompt: what you type goes to that
  agent (section 8: "the user can type into any agent from its view"). The header reads
  `build › explore-1 · esc back`.
- **Esc on an empty prompt in a subagent's view goes back** to its parent (the user's
  choice: Esc means back, as in OpenCode's child sessions). So in a subagent's view `Esc
  Esc` does not interrupt; `/stop` or Delete in the tasks area stops it.
- OpenCode's keys, for reference (`packages/tui/src/config/keybind.ts`): Down toggles a
  subagent picker, Left and Right go to the next and previous child session, Up to the
  parent.

### 7.13 Configuring lxa from inside lxa

The user's request (2026-12-04): lxa should know how to configure itself, as OpenCode
does, and have a screen for adding a model. There are two routes, and both are built.

- **The built-in `lxa` skill.** It is compiled into the program and always listed, with
  user and project skills. Its body says where everything lives and what it looks like:
  - the config files (`~/.config/lxa/config.yaml`, then `.lxa/config.yaml` merged over
    it) and every section (`providers`, `model`, `small_model`, `agents`, `permissions`,
    `compaction`, `title`, `keys`)
  - a provider and its models (api, base_url, context, output, price, thinking styles)
  - keys: `env`, `command` (the keyring through `secret-tool`) or `file`, and never the key
    itself in a file
  - agent files (`agents/*.md`: front matter and a prompt), skills (`skills/NAME/SKILL.md`)
    and commands (`commands/*.md` with `$ARGUMENTS`)
  - `lxa config check` to validate; changes are picked up live (3.4)

  So "add Kimi from OpenRouter", "make a read-only reviewer agent" or "write a skill for
  our release steps" work by asking, with the usual tools and permission prompts.
- **`/connect`**, a dialog in the OpenCode style (built 2026-12-04: `cmd/lxa_connect.lxl`
  does the work, `lxa_ui` the screen; test `lxa_connect`):
  1. pick a provider: DeepSeek, OpenAI, OpenRouter, Anthropic, or an OpenAI-compatible
     server (llama.cpp, Shifter, Ollama, vLLM) with its URL
  2. the key, typed or pasted into a masked field, is piped to `secret-tool store` and
     never written anywhere else; the config gets the matching `command` source. Without
     a keyring, the dialog asks for the name of an environment variable instead.
  3. lxa lists the provider's models from its `/models` endpoint; the user ticks the ones
     wanted, and known models get their context, output, prices and thinking style from
     a built-in table
  4. lxa appends the provider to `~/.config/lxa/config.yaml` (or the project's, if
     chosen), leaving the rest of the file and its comments alone. Live reload picks it
     up, and the model picker shows the new models.

  As built:
  - Providers: ChatGPT plan (the sign-in of 3.2a, run from the dialog: lxa opens the
    address in the browser and the wait step shows it too, c copies it and o tries the
    browser again; Esc cancels the wait), Google Gemini, OpenAI (`api: responses`),
    DeepSeek, OpenRouter, and an OpenAI-compatible server (its address asked first; a
    key is optional). Anthropic is left out until lxa has an Anthropic client.
  - Model lists are live. Gemini's own list (`/v1beta/models`, beside the OpenAI-compatible
    endpoint) gives context, output and thinking; OpenRouter's gives context, output and
    prices, and only models that take tools are offered; OpenAI-style lists give ids (and
    llama.cpp's or vLLM's context). Models that do not chat (embeddings, speech, images,
    music, video, robotics, research agents) are left out. There is no built-in table of
    model sizes: a model whose list gives no context gets none (no automatic compaction)
    until the user sets one.
  - Advice: for Gemini, the newest family (today Gemini 4: Neon, Carbon, Hydrogen) is
    ticked and listed first, then the `*-latest` aliases, then the rest; Argon is marked
    as retiring. A provider's models already in the config are ticked too.
  - A provider already configured at the same address keeps its id; running `/connect`
    for it again replaces its model list, keeping the lines of every model still ticked
    (the user's settings survive) and dropping the unticked. A typed key replaces
    `api_key`; with nothing typed, the configured key is used.
  - The edit is text, not a YAML round trip (which loses alignment). The result must
    load, hold the provider and the ticked models, and add no config problem, or nothing
    is written. A config in flow style (`providers: { ... }`) is refused with a message.
- **Prerequisites** (7.11, not built until now): agent files, skills (the `skill` tool and
  the list in the system prompt) and commands.

### 7.8 The transcript view: scrolling, reflow, jumping

The transcript view is its own module, `lib/tui_scroll.lxl`. It knows nothing of agents,
so it can change without touching anything else.

**A virtual list.** The view shows items: one per entry, or a collapsed group in the
summary view.
- An item source gives it the list of item ids, and on request the styled content of
  one item.
- lxa's source reads entries from SQLite, so the view can scroll back to the first entry
  of the session, older segments included. Only the visible items and a bounded cache of
  wrapped lines are in memory (section 11).

**Position is an anchor, not a line number.** The view remembers the item at the top of
the viewport and how many lines into it. Wrapping happens per item, at the current width.
- When the window is resized, every item is reflowed (the wrap cache is keyed by item,
  width and view). The anchor item stays at the top, so the text does not jump.
- Total height is never needed, so a session of any length scrolls at the same cost.
- The scrollbar's position is estimated from the anchor's index among all items.

**Following.** At the bottom, the view follows new output. Once the user scrolls up, it
stays where it is, and new output only adds to a count.

**Jump pills.** Drawn over the transcript's right edge:
- When scrolled up from the bottom, a pill at the bottom says
  `↓ 37 new lines · Ctrl+End`. A click or `Ctrl+End` jumps to the bottom and follows
  again.
- When not at the top, a pill at the top says `↑ top · Ctrl+Home`. A click or
  `Ctrl+Home` jumps to the first entry of the session (paged in from the store).
- While the user scrolls, the bottom pill also shows the position: "message 12 of 48".

**Keys and mouse:**

| Key | Does |
|---|---|
| PageUp / PageDown | a page up or down (the viewport less two lines) |
| Ctrl+Alt+U / Ctrl+Alt+D | half a page |
| Ctrl+Up / Ctrl+Down | three lines |
| Ctrl+Home, Ctrl+G | to the top of the session |
| Ctrl+End, Ctrl+Alt+G | to the bottom, and follow |
| Home / End **on an empty prompt** | to the top / the bottom (with text in the prompt they move the cursor) |
| Alt+Up / Alt+Down | to the previous / next user prompt |
| mouse wheel | three lines per notch |

### 7.9 Keys in the prompt editor

The prompt editor follows readline and OpenCode, which follows readline too. Every key
can be rebound in the config (`keys:`).

| Key | Does |
|---|---|
| Enter | send, or queue while busy (7.6) |
| Alt+Enter | send now (7.6) |
| Shift+Enter, Ctrl+J, `\` then Enter | new line |
| Backspace / Delete | delete the character before / at the cursor |
| Left / Right, Ctrl+B / Ctrl+F | a character |
| Ctrl+Left / Ctrl+Right, Alt+B / Alt+F | a word |
| Home / End, Ctrl+A / Ctrl+E | start / end of the line (on an empty prompt, Home/End scroll the transcript: 7.8) |
| Up / Down | a line; at the first / last line, the previous / next prompt from history |
| Ctrl+W, Alt+Backspace, Ctrl+Backspace | delete the word before the cursor |
| Alt+D, Ctrl+Delete | delete the word after the cursor |
| Ctrl+U / Ctrl+K | delete to the start / end of the line |
| Ctrl+Y | paste back the last deleted text (the kill ring) |
| Ctrl+Z, Ctrl+- / Ctrl+Shift+Z, Ctrl+. | undo / redo |
| Ctrl+R | search prompt history |
| Ctrl+X E, Ctrl+G when the prompt has text | edit in `$EDITOR` |
| Tab / Shift+Tab | complete in a pop-up / next primary agent |
| Ctrl+V | paste (bracketed paste works without it) |
| Ctrl+C | clear the prompt (kept as the newest history item, so Up brings it back); on an empty prompt, arm exit, and a second Ctrl+C within 2 s exits |
| Ctrl+D | on an empty prompt, the same as Ctrl+C; otherwise delete the character at the cursor |
| Esc | close a pop-up; otherwise arm the interrupt (7.5) |
| Ctrl+L | redraw the screen |

### 7.10 Testing the TUI without a person

Agents working on lxa must be able to see what they built and check it, without asking
the user. Three layers, from fast to real:

**1. Pure state and frames.** Each part of the UI (the editor, `Select`, the scroll view,
the whole session screen) is a state machine.
- `update(input)` changes the state; `view(mut &screen)` draws it into a `Screen`.
- Time, size, theme, provider and store are all injected: ticks instead of clocks, a
  fixed test theme, the scripted provider, a temporary database.
- A test sends inputs and compares the screen with a **golden file**: the text grid,
  plus a compact map of styles (`F1` = theme.text, `B3` = theme.backgroundPanel, ...).
- `LXA_UPDATE_GOLDEN=1` rewrites the golden files. Reviewing the change in a git diff
  shows the screen as text, before and after.
These tests run in milliseconds inside the normal library and lxa suites.

**2. The real binary in a real terminal: tmux.** `lexell/tools/tuidrive.py` runs a
program in a private tmux server (`tmux -L <name>`) at a fixed size, from a small script:

```
size 120x40
run lxa --test-provider scripted:long-session --db $TMP/t.db
wait-idle
type fix the parser
key ctrl+w
key ctrl+c
expect-line -1 "▌ "                  # the prompt is empty again
key pageup
expect-text "↓ "                     # the jump pill shows
resize 80x24
wait-idle
snap after-resize                    # writes after-resize.txt, .ans and .png
key ctrl+c
key ctrl+c
expect-exit 0
expect-modes-reset                   # no raw mode, alt screen, mouse or paste left on
```

- `snap` saves `capture-pane -p` as text and `capture-pane -e` with its colours.
- `wait-idle` waits until the screen has not changed for 100 ms.
- The run fails on any `expect` that does not match, and leaves its snaps behind.
- A check compares tmux's screen with the frame the program meant to draw
  (`LXA_FRAME_DUMP` makes lxa write its last frame as text). This proves the diff
  renderer's bytes against a real terminal emulator.

**3. Seeing it: screenshots.** `lexell/tools/ansi2png.py` turns a `.ans` snap into HTML
(cells as spans, the theme's colours, JetBrains Mono) and has headless Chromium screenshot
it to a PNG. An agent opens the PNG and looks at the layout, colours, the spinner, dialogs
over the dimmed backdrop, and wrapping after a resize. Nothing needs installing: tmux,
Chromium and the font are already on this machine (checked 2026-12-04).

**Black-box scenarios.** `design/lxa-tests/` holds scenarios written by a tool-less agent
from behaviour-only descriptions (`<area>.prompt.md` → `<area>.scenarios.md`, unedited),
and the triage (`<area>.triage.md`): the decisions that settle their open questions, and
one row per scenario saying who tests it and at which layer. `tools/scenario_check.py`
fails if any scenario has no row. The decisions there are part of this design.

`lexell/cmd/lxa_gate.py` and `tuidemo_gate.py` run layer-2 scripts. Every visual change
lands with its golden files (layer 1) and at least one tuidrive script (layer 2).

### 7.11 Agents, skills and commands

- **Agents** are Markdown files with YAML front matter. They are read from
  `~/.config/lxa/agents/*.md` and the project's `.lxa/agents/*.md` (the nearest `.lxa`
  directory from the working directory up); a project file wins over a user file of the
  same name. The file name is the agent's name. The fields match OpenCode's, so a file can
  move between the two:
  - `description`, `mode: primary | subagent | all` (default all), `tools` (words or a
    list; OpenCode's map of tool to true/false also works, applied to the default set),
    `model`, `thinking`, `steps`, `permissions`, `color`, `hidden`
  - the body is the agent's instructions, in the system prompt after lxa's own lines
  - without `tools`, a primary agent gets every tool, a subagent every tool but task, wait,
    agents, stop, bash_output and bash_stop
  - a file named after a built-in replaces its instructions and keeps its tools unless it
    gives `tools`
  - the config's `agents:` entry of the same name (model, thinking, steps, params,
    permissions, prompt) applies on top
  Built-ins:
  - `build`: primary, all tools
  - `plan`: primary, read-only
  - `general` and `explore`: subagent-only; explore is read-only and may use a cheap or
    local model
  The task tool's `agent` takes any subagent's name; the system prompt of an agent with
  the task tool lists them with their descriptions. Primary agents show in the agent
  picker and Tab's cycle (not hidden ones).
- **Skills:** directories with a `SKILL.md` (front matter `name`, `description`) in
  `~/.config/lxa/skills/` and `.lxa/skills/`. Every agent with the `skill` tool sees the
  names and descriptions in its system prompt; the tool gives the body and lists the
  skill's other files (paths the agent can read). The built-in `lxa` skill (7.13) is
  always there; a user or project skill named `lxa` replaces it.
- **Commands:** `commands/NAME.md` (front matter `description`, `agent`) whose body is a
  prompt template: `$ARGUMENTS` is what follows the name, `$1`, `$2` ... its words. They
  appear in `/` completion, `/help` and the command palette, and run as a prompt to the
  agent in view. `agent:` naming a primary agent switches to it first; naming a subagent
  asks the agent in view to hand the work to it with the task tool.
- All three are read with the config, so live reload (3.4) watches their directories and
  a new file is there at the next prompt.
- A file with a problem is reported with the config's problems (`lxa config check`): an
  agent file whose front matter does not parse, and a skill without a description (agents
  choose skills by it), are left out; a bad field is ignored and the rest kept.
- **Instruction files** (built 2026-12-04, as OpenCode's `instruction-discovery.ts` and
  its read tool do it):
  - The system prompt has, outermost first: the user's own (`AGENTS.md` beside the user's
    `config.yaml`, else `~/.claude/CLAUDE.md`), then each directory's from the repository's
    top (the nearest directory up with a `.git`, not above the home directory) down to the
    working directory. Outside a repository it is the working directory's alone. A directory
    without `AGENTS.md` gives its `CLAUDE.md`; each file is cut at 16 KiB.
  - A directory below the working directory comes with the first file `read` there: the
    file's text follows "Instructions from sub/AGENTS.md, for the files under sub/:". It is
    given once per conversation; after a compaction the next read there gives it again.
  - `/prompt` shows the system prompt and tools of the agent in view as its next request
    sends them; `/agent reload` rebuilds them from the files and config as they are now
    (the provider's prompt cache starts again).

### 7.12 Diagrams, inline graphics, and images

Mermaid, Graphviz DOT (```` ```dot ```` / ```` ```graphviz ````), and inline ```` ```svg ```` code fences in
replies, interim tool-turn replies, and subagent reports render directly in Lexell without
requiring external diagram tools (`tui_mermaid.lxl`, `tui_svg.lxl`, `tui_ttf.lxl`, `tui_gfx.lxl`):

- **Supported Mermaid types (17):** `flowchart` / `graph` (`TD`, `TB`, `LR`, `RL`, `BT`),
  `sequenceDiagram`, `stateDiagram` / `stateDiagram-v2`, `classDiagram`, `erDiagram`,
  `pie`, `gantt`, `gitGraph`, `mindmap`, `timeline`, `quadrantChart`, `journey`,
  `xychart` / `xychart-beta`, `architecture` / `architecture-beta`,
  `block` / `block-beta`, `kanban`, and `ishikawa` / `ishikawa-beta`.
- **Graphviz DOT (`parseDot`):** Pure-Lexell lexer/parser supporting `digraph`/`graph`,
  `rankdir`, `subgraph cluster_*`, node/edge/graph defaults, `box`/`record`/HTML/diamond/
  circle/cylinder/hexagon shapes, dashed/bold/bidirectional edges, and `{ a b } -> c` groups.
- **Inline SVG (`tui_svg.lxl`):** ```` ```svg ```` blocks (and local `.svg` images in
  `![alt](path)`) parse via `xml.lxl` and rasterize with 2D affine transforms, paths
  (`M/L/H/V/C/S/Q/T/A/Z`), gradients/markers, `<use>`, 4xAA even-odd/nonzero scanline
  fills, strokes, and TrueType text (`tui_ttf`), falling back to TrueColor half-blocks on
  non-Kitty terminals.
- **Chat transcript rendering:**
  - On terminals with **Kitty graphics** support (Kitty, Ghostty, Konsole), committed
    Mermaid diagrams render inline as crisp pixel graphics over reserved transcript cells,
    automatically cropping cleanly as the user scrolls and hiding behind pop-ups or active
    selections.
  - While streaming, and on terminals without Kitty graphics (such as GNOME Terminal 43),
    diagrams render with colored Unicode box-drawing characters.
- **Pure-Lexell high-DPI rasterizer:** Graphics are rendered directly to PNG in Lexell
  using anti-aliased vector shapes (`tui_gfx.lxl`) and a pure-Lexell TrueType font
  rasterizer (`tui_ttf.lxl`, 4×4 supersampled glyph contours from system sans-serif TTFs).
- **Full-screen viewers (`Alt+D`, `Alt+I`, or click):**
  - Clicking an inline diagram or running `/diagram` (`Alt+D`) opens the full-screen
    diagram viewer (`DiagramModal`: `Tab` cycles graphic / Unicode / source, `+`/`-`/`0` zoom
    and reset with `↑↓←→` pan, `[/]` switches diagrams, `c` copies source, `o` exports/opens
    SVG). On Kitty/Konsole/Ghostty, Sixel, and TrueColor terminals, images display cleanly
    without stretching.
  - Prompt screenshot attachments, `read`-tool images, `render_diagram` outputs, and local
    Markdown `![alt](path)` images show compact TrueColor `"▀"` inline thumbnails and
    `[image]` badges in both summary and detailed views; clicking opens full-screen
    `ImageModal` (`/image`, `Alt+I`).
- **`render_diagram` documentation export tool:** Allows agents to render any supported
  Mermaid diagram or inline `<svg>` markup directly to a `.png` or `.svg` file (`dark` or
  `light` theme, configurable `width`/`height`, external-directory permission checks,
  timeline/undo effect tracking, and automatic `Part.Image` attachment on PNG exports).

All 17 supported Mermaid diagram types rendered with `lxa`'s Kitty-graphics pixel renderer
(displayed inline in Kitty, Ghostty, and Konsole chat transcripts and full-screen in `/diagram` / `Alt+D`):

![Mermaid Flowchart rendered with lxa Kitty graphics](images/mermaid-flowchart.png)

![Mermaid Sequence diagram rendered with lxa Kitty graphics](images/mermaid-sequence.png)

![Mermaid State diagram rendered with lxa Kitty graphics](images/mermaid-state.png)

![Mermaid Class diagram rendered with lxa Kitty graphics](images/mermaid-class.png)

![Mermaid ER diagram rendered with lxa Kitty graphics](images/mermaid-er.png)

![Mermaid Pie donut chart rendered with lxa Kitty graphics](images/mermaid-pie.png)

![Mermaid Gantt chart rendered with lxa Kitty graphics](images/mermaid-gantt.png)

![Mermaid Git graph rendered with lxa Kitty graphics](images/mermaid-git.png)

![Mermaid Mindmap rendered with lxa Kitty graphics](images/mermaid-mindmap.png)

![Mermaid Timeline rendered with lxa Kitty graphics](images/mermaid-timeline.png)

![Mermaid Quadrant chart rendered with lxa Kitty graphics](images/mermaid-quadrant.png)

![Mermaid User journey rendered with lxa Kitty graphics](images/mermaid-journey.png)

![Mermaid XY chart rendered with lxa Kitty graphics](images/mermaid-xychart.png)

![Mermaid Architecture diagram rendered with lxa Kitty graphics](images/mermaid-architecture.png)

![Mermaid Block diagram rendered with lxa Kitty graphics](images/mermaid-block.png)

![Mermaid Kanban board rendered with lxa Kitty graphics](images/mermaid-kanban.png)

![Mermaid Ishikawa diagram rendered with lxa Kitty graphics](images/mermaid-ishikawa.png)

Inline ```` ```svg ```` vector diagram rendered with `tui_svg.lxl`:

![Inline SVG rendered with lxa Kitty graphics](images/svg-inline-example.png)

Graphviz DOT (`digraph`) rendered in pure Lexell:

![Graphviz DOT graph rendered with lxa Kitty graphics](images/dot-graph.png)

## 8. Agents, tools and messages

- **Loop:** stream a reply and commit it. For tool calls, check permissions, then mark
  each call `running` and run them together (`task.all`). Commit all the results, then
  loop. The step limit is `steps` from the agent's definition.
- **Tools:**
  - files and search: `read`, `write`, `edit` (exact, unique replace), `glob`, `grep`,
    `list`
  - The file tools walk the tree on the agent's task, which lets the screen and other
    agents run at each directory and stops when interrupted. A walk that never parked
    froze the screen for 20 s when a model globbed `**/*shifter*` from the home directory
    (2026-12-04). Like OpenCode's glob (`rg --files`), `glob`:
    - starts at the pattern's leading directories (`src/lib` for `src/lib/**/*.c`)
    - skips hidden files unless `hidden: true` is given or the pattern names one
      (`.github/**`)
    - gives 100 matches by default (`limit`, at most 2000) and says when there were more
    - gives up after looking at 200,000 paths and says how to narrow the search
  - `grep` likewise gives 100 matching lines by default (`limit`, at most 2000). It searches
    each file as the walk finds it, so it stops at the limit, and it gives up after
    200,000 paths or 256 MB read. Like OpenCode's, it searches hidden files (not `.git`).
  - `bash`, in its own process group
  - `plan` (the stages behind the summary view, section 7.7), `skill`
  - `task` (start a subagent; foreground or `background: true`), `send`, `wait`
  - `agents` and `stop`, so the agent sees and manages what it started (the user's
    request, 2026-12-04):
    - `agents` lists the caller's subagents (`all: true` for the whole session). Each one
      shows its label, kind, foreground or background, state, time running ("under a
      minute", "N min"), steps, messages waiting for it, its task, what it is doing now
      (the running call, waiting for the model, or waiting for the user), and its report
      once it has ended.
    - `stop(agent, mode, reason)` works on any subagent below the caller. `now` (the
      default) is the user's Esc Esc: the stream is cancelled, commands get SIGTERM then
      SIGKILL, finished work is kept, the subagent's own subagents stop too, and the
      result quotes its last words. `wrap_up` sends `[stop (reason)] Finish the step you
      are on, start nothing new, and end now with your report`; the report then arrives
      the usual way (the task's result, or a message for a background one). Stopping an
      agent that has ended is a no-op that says so.
    - `send` is how the caller redirects a subagent without stopping it.
  - **Changes to one file run in turn.** A reply's tool calls run together, except that
    `edit` and `write` calls on the same path run one after another in the model's order.
    Run together, two edits both read the old file and the last write won; DeepSeek hit
    this in a live run on 2026-12-04 and noticed itself.
  - **The plan reminder.** The user follows a main agent's work through its plan, so
    before a request in the middle of a turn the runtime may end the request with one
    reminder: after two replies with tool calls and no plan, once, to make one; when a
    plan with unfinished stages has not changed for three replies, every three, to update
    it. The reminder is not stored, so the cached prefix stays the same and the history
    does not fill with it.
  - `history_search`, `history_read`
  Arguments are checked against the schema before a tool runs; a bad call gets an error
  result.
- **Background commands** (the user's request, 2026-12-04, after Claude Code and OpenCode;
  built in cmd/lxa_jobs.lxl and the runtime):
  - Every `bash` command runs as a **job**. A task of the runtime's supervisor owns the
    process (its own group, as before), writes all its output to `jobs/job-<id>.log`
    beside the database (the directory is mode 0700), and keeps the head and tail for the
    model. The `job` table records the session, agent, call, command, group id and start
    time, log path, start and end, and status.
  - A foreground call waits for its job, as before: a timeout or Esc Esc stops it
    (SIGTERM, 2 s, SIGKILL).
  - `bash` with `background: true` returns at once ("[job 3 started in the background
    ...]"). Meant for dev servers, watchers, long builds and test runs. The system prompt
    says so, and not to poll a job with sleep.
  - **Ctrl+B** while the agent in view waits on a command moves that command to the
    background (the bottom line shows `ctrl+b background` then; otherwise Ctrl+B is the
    prompt's cursor-left, as before). The call returns "the user moved this command to
    the background ... job 3", with the output so far, and the agent carries on.
  - When a job ends, its agent gets a message from `lxa` (`[job 3 ended: exit 0 after
    2:10]` and the last 40 lines), delivered at its next step; an idle agent wakes up for
    it. A job ended with `bash_stop` sends none (the caller knows); one the user stops
    does. The summary view shows the message as one dim line.
  - `bash_output(job, lines)` reads a job's newest lines (from its log) and whether it
    still runs. `bash_stop(job)` ends one of the agent's jobs or its subagents'.
  - Only main agents run background jobs: a subagent's report would come before its job
    ended. A subagent's `background: true` is refused, and Ctrl+B does nothing in its view.
  - The tasks area (7.12) lists background jobs after the subagents: a spinner (✓, ✗ or ⊘
    once ended, for 10 s), `job N`, the command, the time. Enter shows its newest 500 lines
    in a dialog (typing filters them); Delete stops it.
  - Quitting stops the jobs with their process groups (status `quit`), as for foreground
    commands; `lxa run` does too once every agent is idle. A crash leaves them running;
    the next run kills them (the same process only, by start time). Either way, on resume
    each background job's agent gets a message that it was stopped, at its next step if it
    was busy, else with the user's next prompt. lxa does not restart jobs: a dev server is
    the agent's to start again.
- **Mailboxes** are rows in `inbox`, so they survive a restart. `send` inserts a row and
  wakes the receiving agent's task.
  - At its next turn boundary, an agent takes its undelivered rows and adds them as
    `message` entries, framed `[message from explore-2]`, after any tool results. The same
    transaction sets `delivered_entry`.
  - `wait(agents, timeout)` returns on the first message or completion.
  - The user can type into any agent from its view.
- **Permissions:** OpenCode's model of rules (action, resource, effect: allow, ask or
  deny) per agent. A subagent's request to ask the user shows in the main view, labelled
  in that subagent's colour.

## 9. Compaction and clearing

Compaction is its own module, `cmd/lxa_compact.lxl`. It decides when to compact, builds the
request, and writes the result; the runtime only calls it before each request.

### 9.1 What OpenCode and Antigravity do (read 2026-12-04)

- **OpenCode** (`packages/core/src/session/compaction.ts`):
  - It compacts when the next request would leave less than a reserve free: 15% of the
    window, at least 16k tokens, or a `buffer` the user sets.
  - It also compacts after a provider rejects a request as too long, aiming lower on each
    retry (85%, 70%, 50%, 35%).
  - The summary request is the normal request plus one more user message, the summary
    prompt, so it reuses the prompt cache. The summary uses a fixed template: Objective,
    Requirements, Decisions, Work State, Next Move, Relevant Files, Important Context.
  - A second compaction updates the last summary rather than starting over.
  - The newest ~15k tokens of conversation are kept verbatim beside the summary.
  - The summary lists running subagents and background jobs, so the agent still expects
    their results.
  - With **background** on (its default), it starts writing a summary 60k tokens before
    the threshold and swaps it in when compaction is due. That costs a summary that may
    never be used. **lxa does not do this** (the user: too expensive on local models).
- **Antigravity** (its docs for `/compact`, and its forum):
  - `/compact` takes optional instructions to steer the summary.
  - Stop cancels a compaction and leaves the context untouched.
  - A divider shows the size before and after ("182.4k → 31.2k, summary 5.1k").
  - Earlier messages stay in the scrollback; only what is sent to the model shrinks.
  - Automatic compaction is reported to trigger at 250k tokens, and its users complain that
    it is fixed and loses detail. Hence lxa makes it configurable, keeps a verbatim tail,
    and keeps everything searchable.

### 9.2 How lxa compacts

**Manual.** `/compact [instructions]` compacts now, whatever the size.

**Automatic, in the foreground only.** It is on by default. Before each request, the
runtime asks `lxa_compact.due`. It estimates the request as the prompt tokens the provider
measured for the last reply, plus about chars/4 for everything added since.
- When the request would leave less than `reserve` of the model's `context` free, the
  agent compacts first, then sends the request. The `context` is the config's; without
  one, the size the model's server advertises in its model list (`max_model_len`, as vLLM
  and Shifter give it, or `context_length`), asked once a process. Without either, there
  is no automatic compaction.
- When the provider rejects a request as too long, the agent compacts and retries, with
  OpenCode's shrinking targets. Shifter's "exceeds capacity" counts as too long.
- Nothing ever runs in the background, and no summary is written that is not used.

**Cheapest step first: pruning.** Generating a summary is the slow part on a local model
(5k tokens at 40 tokens/s is two minutes). So with `prune: true` (the default), the agent
first tries pruning, with no model call:
- Old tool outputs are replaced in the request by a one-line stub,
  `[output of read src/x.lxl, 412 lines; history_read e:1832]`.
- "Old" means outside the newest `keep` tokens.
- The entries themselves are not changed; only the request is built without them.
- If that leaves the request under half the window, pruning is the whole compaction.
- Otherwise the agent summarizes.

Pruning and summarizing both change the request's prefix, so the next request's prompt is
processed again either way (no cache to keep).

**Summarizing:**
- The request is the current conversation plus a summary prompt as the last user message.
  It changes no earlier message, so a server with a prefix cache (Shifter, llama.cpp,
  DeepSeek) only has to process the prompt.
- The template is our own, with OpenCode's sections. It has the same rules: preserve exact
  paths, symbols, commands and errors; keep the user's unanswered requests in their own
  words; record whether work is committed or pushed; no tools; no preamble.
- After the first compaction, the prompt asks for the existing summary to be updated.
- The new segment's transcript is the system prompt, then the summary, then the verbatim
  tail (the newest `keep` tokens, from a whole exchange), then a fixed note:
  - the running subagents and background commands, with their ids
  - "Earlier history is in this session's store: history_search / history_read."
- `/compact` instructions are appended to the summary prompt.
- If the reply misses the template, one nudge is sent, as OpenCode does.

**Per agent.** Each subagent has its own window and compacts on its own, with the same
rules. A parent's summary lists its subagents and their states.

**Storage and resume:**
- A compaction is entries like any other: a `compact_start` entry (written first: section 5,
  write before acting), then the summary entry, which opens segment n+1 and records the
  seq where the tail starts.
- The tail is referenced, not copied.
- If lxa is killed mid-summary, resume finds the `compact_start` with no summary and runs
  the compaction again.
- The old segments stay in the database, searchable, and shown greyed in the scrollback.

**In the TUI:**
- The status line says "compacting · 1.2k tokens" while the summary streams.
- Esc Esc cancels it and changes nothing.
- When it ends, a divider shows `── compacted 182k → 31k (summary 5.1k, kept 14k) ──`,
  or `── pruned 182k → 88k ──`.
- The footer and sidebar always show the context used against the model's limit, and the
  footer turns warning-coloured near the reserve.

**Config** (globally, and per model or agent; the model wins over global):

```yaml
compaction:
  auto: true          # compact before a request that would leave less than `reserve` free
  reserve: 15%        # a share of the model's context, or a token count; at least 16k
  keep: 15000         # tokens of recent conversation kept verbatim
  prune: true         # first try leaving old tool outputs out of the request
  model: ""           # a model ref to summarize with; empty = the agent's own model (uses its cache)
  variant: ""         # the agent's own model with this variant
  thinking: ""        # the thinking level for summaries (section 3.3), e.g. off or low
```

`thinking` is the usual choice: the same model at a lower thinking level for the summary
(`compaction: {thinking: off}`). A level only changes request parameters, not the
messages. With Qwen, `enable_thinking: false` changes only the end of the rendered prompt,
so the cached prefix still matches. `variant` can change other parameters as well. If
`model` is set, `variant` and `thinking` apply to that model. `/compact` takes the same as
options: `/compact --thinking off [instructions]`, or `--variant NAME`, or `--model REF`.

Setting `model` to a cloud model would send a local session's text to that provider, so
`lxa config check` warns when a local provider's agents compact with a remote model.

### 9.3 Clearing

`/new` starts a new session; the old one stays resumable.

## 10. Timeline, revert and fork

This follows OpenCode (`routes/session/dialog-timeline.tsx`, `dialog-message.tsx`,
`dialog-fork.tsx`, `core/src/snapshot.ts`, `core/src/session/revert.ts`).

**File snapshots.** As OpenCode does, lxa keeps a git repository of its own for each
project, in `~/.local/share/lxa/snapshot/<project-id>`, separate from the project's
repository.
- Before each user prompt, and before each batch of `write`/`edit`/`bash` calls, lxa runs
  `git --git-dir=<that> --work-tree=<root> add -A` and then `write-tree`, as a child
  process. It records the tree id in the entry's `snapshot` column.
- `.gitignore` is respected. A project that is not a git repository still works.
- Restoring means comparing two trees (`diff-tree --name-status`), checking out the
  changed and deleted files from the old tree, and removing the files added since.
- All of this runs in child processes, so it costs lxa no memory.

**Built first (2026-12-04, the user's request): `/undo`, `/redo` and `/timeline`, for the
conversation only.** Files are not restored (the user often does not care about them;
snapshots below come later).
- `/undo` (the main agent's view, the agent not working: Esc Esc first) makes a branch
  row of the main agent before its last user prompt, supersedes the old row, and puts
  the prompt's text back in the editor. No entry moves or is deleted (the append-only
  triggers stay): the branch reads its base's entries up to the cut (`chain()`), and the
  old turns stay readable and searchable on the superseded row. Subagents whose task
  call came before the prompt, queued mail, and jobs started before it move to the
  branch; subagents and jobs from the undone turns are stopped. A stopped agent stays
  stopped (its held prompts stay held). `agent.first_id` keeps the branch in its
  agent's place in the session's list.
- `/redo`, while the branch has nothing of its own, makes the base the live row again
  (again and again, back through a run of undos) and clears the editor if it still
  holds the undone prompt. After a new prompt there is nothing to redo.
- `/timeline` lists the user's prompts, newest first, with how long ago; Enter goes back
  to before the chosen one, as `/undo` does.

The full design, still to build:

**Revert** (Message actions, then Revert, or `/undo` for the last prompt). As in OpenCode,
it is staged first and committed later:
1. **Stage:** the later messages are greyed out and excluded from the next request. Files
   are restored to that prompt's snapshot, and the prompt's text goes back into the
   editor. Subagents started after that point are stopped.
2. **Commit:** sending a prompt creates a new branch of the agent from that point and
   sets `superseded_by` on the old one.
3. **Cancel:** `/redo`, or Esc on the banner, before sending. Files go forward again to
   the latest snapshot, and nothing changes in the database.

The old branch is never deleted. It stays readable from the Timeline (a "branches"
toggle) and searchable.

**Fork** (Message actions, then Fork, or the Sessions dialog):
- A new session whose main agent is a branch of the old one at that prompt. The new
  session's title is the old one's with "(fork)" added.
- By default the files stay as they are, because the fork usually goes in another
  direction from the present. "Fork and restore files" also restores the snapshot.
- The old session is untouched and stays resumable.

**Timeline dialog:**
- It lists the prompts of the current branch, newest first, with their times.
- Moving through the list scrolls the transcript to each prompt.
- Typing filters the list.
- Enter opens Message actions.

## 11. Memory budget

**Acceptance criterion:** an active session uses under **50 MB** of resident memory,
and the hard limit is **100 MB**. The case to measure is a running main agent with three
running subagents, a 200k-token transcript, and a scrolled-back TUI.

The gate measures it: a scripted session against the fake provider ends by reading
`VmHWM` from `/proc/self/status`. The test fails over 100 MB and warns over 50 MB. The
`/status` dialog shows current memory.

**Baseline:** the `-O` build starts at **9.8 MB** RSS (with `libsqlite3`, `libzstd`,
and pure-Lexell TLS 1.3 built in; an earlier prototype that also loaded OpenSSL peaked
at **15.5 MB** across an HTTPS fetch and FTS5 table creation). The libraries cost
little, so the rest of the budget goes on lxa's own data. The rules:

1. **Only what the next request needs stays in memory.** Each running agent holds its
   current segment; a 200k-token transcript is roughly 1 MB of text. Idle and finished
   agents hold nothing: their transcript is reloaded from SQLite when needed.
2. **Requests are written, not built.** The request body is written straight into the
   HTTP writer with `json`'s `ByteWriter` primitives, with no `Json` tree for the whole
   transcript. Stream events are parsed one at a time and dropped.
3. **The scrollback is a window.** The transcript view loads the entries around the
   viewport from SQLite. Wrapped and styled lines live in a cache that holds at most
   about 2,000 lines (least recently used goes first). Scrolling up pages in from the
   database.
4. **Tool output streams through.** A command's output goes from the pipe into a zstd
   compressor for the `blob` table. Only the head and tail are kept in memory for the
   model and the screen.
5. **SQLite is capped.** One connection per process, `cache_size` 6 MiB, no mmap. (It was
   4 MiB until 2026-12-05, when a 2,700-entry session's transcript no longer fitted and the
   first step after startup read it from the file again.)
6. **Nothing heavy is loaded:** no tree-sitter grammars and no WASM. Code highlighting is
   a small lexer per language.
7. **Task stacks are not a cost.** Each task's 256 KiB stack is virtual; only the pages
   touched count.
8. **Every test checks for leaks** with `LXL_CHECK=1`, so a long session cannot grow
   slowly.

## 12. How we build it: three workstreams on fixed interfaces

The code splits along three lines that barely touch each other. Two of them produce
**library modules** that other programs can use, not just lxa.

| Workstream | Where | Contents | Depends on |
|---|---|---|---|
| **A. Terminal UI library** | `lib/term.lxl`, `lib/tui.lxl`, `lib/tui_text.lxl`, `lib/tui_widgets.lxl` | raw mode, keys, mouse, paste, colour queries, OSC 52; the cell screen and diff writer; `Rect` layout; styled spans, wrapping, Markdown to spans, diffs; `TextArea`, `ScrollView`, `Select`, dialog frame, spinner and pulse bar, toast. Nothing about agents. | `unicode_width`, `markdown`, `task` |
| **B. Model client library** | `lib/sse.lxl` (a client `Decoder` beside the hub), `lib/openai.lxl` | streaming Chat Completions (OpenAI-compatible): request writing, deltas for text, reasoning and tool calls, usage, errors and retries; `GET /models`; plus a fake server that replays recorded streams for tests | `http`, `json` |
| **C. Store and agent runtime** | `cmd/lxa_store.lxl`, `lxa_agent.lxl`, `lxa_tools.lxl`, `lxa_snapshot.lxl`, `lxa_provider.lxl` | the SQLite schema and FTS; the state machine and resume; the inbox and queue; tools and permissions; snapshots, revert and fork; compaction; history search; the adapter from `lib/openai` to lxa's parts; headless `lxa run` | `sqlite`, `zstd`, `proc`, B's interface |

**The interfaces come first.** One small module, `cmd/lxa_core.lxl`, fixes the types the
three share:
- `Part`: text, reasoning, tool call, tool result, message, summary
- `Entry`
- `Event`: what the runtime tells the UI
- the `Provider` interface
- the `Store` calls the UI needs (window of entries, search, sessions)

A and B are libraries with their own tests, so they need none of lxa's types.

**Order:**
1. **Stage 0, done by one agent alone:**
   - `lxa_core.lxl`
   - the smallest slices of A (raw mode and keys) and B (one streamed reply)
   - `lxa run` against Shifter and DeepSeek
   This proves the pieces fit and freezes the interfaces.
2. **A, B and C in parallel** (if agents are used), each in its own worktree and branch
   (`~/Work/lexell-lxa-tui`, `-model`, `-store`). Each one:
   - runs `gate.sh quick`, holding the shared bench lock for builds
   - ends with tests and a hand-over note
   - is reviewed and merged to main one at a time.
   B is the smallest, so when B is done, the same agent takes the Responses adapter or
   helps C.
3. **Integration, by one agent:** `lxa_ui.lxl` and `lxa_dialogs.lxl` put A and C together:
   - the session screen and sidebar
   - the summary and detailed views
   - the queue and interrupt
   - every dialog
   - the pty gate `lxa_gate.py`, with the memory test.

## 13. Stages

Each stage ends with something that runs, and with tests in the gate.

| Stage | Deliverable | Proves |
|---|---|---|
| 0 | `lib/term.lxl` (keys, raw mode, colour queries) with tests; an SSE reader; `lxa run "prompt"` streaming one reply from Shifter and from DeepSeek V4.1 Flash (key from the keyring) | terminal I/O from tasks; long streams through `http` (we need an idle timeout, not the 30 s total) |
| 1 | the SQLite store and FTS; the agent as a state machine over it; the Chat Completions adapter; core tools; headless `lxa run`, `-c`; resume of one agent after `kill -9`; the memory test | the storage rules of section 4.2 and the resume table of section 5, tested against a fake provider (an `httpserver` replaying recorded streams), so the gate needs no network; memory measured from the first stage on, not added at the end |
| 2 | TUI core: screen and diff, session layout, transcript, prompt editor, the `system` theme and theme JSON, footer and sidebar; the activity line, spinner and pulse bar; `Esc Esc` interrupt and take-back; the queue, send now and editing queued prompts; summary and detailed views with the `plan` tool | the OpenCode look and the feel of a busy agent; a pty-driven `lxa_gate.py` |
| 3 | `Select` and the dialog stack: palette, models and variants, agents, themes, sessions, settings, permissions | pop-ups |
| 4 | subagents, `task`/`send`/`wait`, inbox, the running-agents view, resume with running subagents, and the kill test of section 5 | delegation that survives a restart |
| 5 | `/compact`, `history_search`/`history_read`, the `/search` dialog, skills, commands, AGENTS.md | memory beyond compaction |
| 6 | snapshots, Timeline, staged revert with `/undo` and `/redo`, fork | walking back and branching |
| 7 | Responses and Anthropic adapters, `@file`, `$EDITOR`, a diff viewer | parity extras |

Start with stage 0, then stage 1. The order matters: the storage rules and the resume
table are hard to add after the loop exists, so the loop is written on them from the
start.

## 14. Open questions

1. Should search cover every project by default (one database), or only the current
   project unless asked?
2. Should `bash` run in a sandbox (bubblewrap), or not at all, as OpenCode does?

Settled:
- Config: YAML, providers with models, per-model params and variants; the model picker reads only the config (section 3.1).
- The name: `lxa`. No known tool uses it; `lx` is taken several times over.
- DeepSeek: V4.1 Flash (`deepseek-flash`) over Chat Completions, with its key in the
  GNOME keyring (section 3.2).
- Resume: everything carries on, main agent and subagents (section 5).
