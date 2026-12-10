---
name: lxa
description: How to configure lxa itself - add a provider or model, set up an API key, add an MCP server, write an agent, a skill or a command, change permissions. Load it before changing any lxa config file.
---

# Configuring lxa

lxa reads its settings from YAML files and Markdown files. It picks up changes while it
runs: a saved config file is loaded again, and a bad edit keeps the last good config and
says why. After a change, run `lxa config check` with bash to see any problems.

## Where things live

| What | User (all projects) | Project (wins over the user's) |
|---|---|---|
| config | `~/.config/lxa/config.yaml` | `.lxa/config.yaml` |
| agents | `~/.config/lxa/agents/NAME.md` | `.lxa/agents/NAME.md` |
| skills | `~/.config/lxa/skills/NAME/SKILL.md` | `.lxa/skills/NAME/SKILL.md` |
| commands | `~/.config/lxa/commands/NAME.md` | `.lxa/commands/NAME.md` |
| themes | `~/.config/lxa/themes/NAME.json` | `.lxa/themes/NAME.json` |

`$LXA_CONFIG` names a different user config file; `$XDG_CONFIG_HOME` moves `~/.config`.
The project's `.lxa/` is the nearest one from the working directory upwards. A project
config is merged over the user's, key by key. Project instructions go in `AGENTS.md` (or
`CLAUDE.md`) at the project root, not in the config.

When the user asks for a change "for this project", use the project's files; otherwise
the user's. Edit YAML in place with the edit tool, keeping the user's comments and order.

## The config file

```yaml
model: deepseek/deepseek-flash          # the default: provider/model[:variant]
small_model: deepseek/deepseek-flash    # session titles, when title.model is not set

providers:
  deepseek:                             # the provider's id, used in provider/model
    name: DeepSeek                      # shown in the model picker
    api: chat                           # chat | responses | acp
    base_url: https://api.deepseek.com
    api_key: { command: [secret-tool, lookup, service, lxa, provider, deepseek] }
    models:
      deepseek-flash:                   # the model id the server knows
        name: DeepSeek V4.1 Flash
        context: 1048576                # tokens; compaction works from this. Left
                                        # out, lxa takes what the server advertises
        output: 393216                  # the most output tokens
        price: { input: 0.15, cached: 0.003, output: 0.60 }   # USD per million tokens
        thinking: { style: deepseek, default: high, preserve: true }

  local:                                # an OpenAI-compatible server on this machine
    name: Local
    base_url: http://127.0.0.1:8000/v1  # no api_key: none is sent
    # proxy: http://proxy.corp:8080     # or "direct" to bypass HTTPS_PROXY / HTTP_PROXY
    # ca_file: ~/certs/corp-ca.pem      # custom PEM CA bundle for https (self-signed/internal CA)
    # insecure_skip_verify: true        # skip TLS certificate verification for https
    models:
      qwen3.6-35b-a3b:
        context: 204800
        output: 16384
        params: { temperature: 0.6, top_p: 0.95, top_k: 20 }
        thinking: { style: qwen, default: high, preserve: true }
        images: true                    # it takes images (Ctrl+V, read of a .png). Left
                                        # out, lxa takes what the server advertises
        variants:                       # named presets: model:variant, /variant, or Ctrl+T cycles
          coding: {}
          general: { temperature: 1.0, presence_penalty: 1.5 }

  # claude:                             # ACP provider (Claude Code, OpenCode, Antigravity `agy acp`, etc.)
  #   name: Claude Code (ACP)
  #   api: acp
  #   command: [npx, -y, "@agentclientprotocol/claude-agent-acp"]
  #   acp_tools: lxa                    # lxa (default, bridge all lxa tools) | native
  #   # cwd: ~/project                  # optional working directory override
  #   # env: { ANTHROPIC_API_KEY: { env: ANTHROPIC_API_KEY } }
  #   models:                           # optional for acp; also auto-discovered via /models
  #     opus: { name: Claude Opus }

permissions:                            # per tool: allow, ask or deny; or by pattern
  bash:
    "*": allow
    "git push*": ask
    "rm -rf *": deny
  edit: allow
  external_directory: ask               # paths outside the project; the prompt can
                                        # approve the directory or its parent, but
                                        # dotfiles and system files still ask

agents:                                 # settings for an agent (built-in or a file)
  build:
    model: deepseek/deepseek-flash
    thinking: high
  explore:
    model: local/qwen3.6-35b-a3b
    thinking: low
    steps: 60

compaction:
  auto: true                            # compact when the context fills
  reserve: 15%                          # room kept free: a share or a token count
  max_tokens: 200000                    # optional ceiling for auto-compaction on huge 1M windows
  model: deepseek/deepseek-flash        # the model that writes summaries

title:
  auto: true                            # name sessions from the first prompt
  model: deepseek/deepseek-flash

ui:
  theme: system                         # system | dark | light | nightowl | custom theme name
  # mode: dark                          # dark | light
  # view: summary                       # summary | detailed
  # diagrams: some                      # off | some | lots (also /visuals or Ctrl+P)

themes:                                 # inline OpenCode themes (defs + theme tokens)
  night-owl:
    defs:
      bg: "#011627"
      fg: "#d6deeb"
      blue: "#82aaff"
      purple: "#c792ea"
      cyan: "#7fdbca"
    theme:
      background: bg
      text: fg
      primary: blue
      secondary: purple
      accent: cyan
```

Rules:
- Only what is configured exists: the model picker lists exactly the models here.
- A model needs `context`, unless its server advertises one in its model list
  (`max_model_len`, as vLLM and Shifter give it): leave it out then, and lxa asks the
  server. A `context` larger than the server takes makes long sessions fail. Give
  `output` and `price` when known.
- `params` (provider, model, variant, agent) are merged in that order and passed to the
  request as they are; `temperature`, `top_p`, `top_k` and `max_tokens` are checked. Each
  variant can set any request parameters (such as `reasoning_effort`, `temperature`, or
  `chat_template_kwargs`), overriding the model's default `thinking` settings unless an
  explicit `/thinking` or `--thinking` level is in force; `Ctrl+T` cycles through a
  model's variants (`default` then each variant in order) and `/variant` opens a picker.
- `thinking.style` says how lxa's levels (off, low, medium, high, xhigh) become request
  parameters: `effort` (reasoning_effort: OpenAI and most servers), `deepseek`, `qwen`
  (on or off through chat_template_kwargs), `responses`, or `none`. `default` is the
  starting level. `preserve: true` sends earlier thinking back, which keeps the server's
  prefix cache warm; use it for DeepSeek and Qwen.
- Permission patterns are wildcards (`*`, `?`) over the command for bash and over the
  path for file tools. The last matching rule wins; an agent's rules come after the
  config's.

## Adding a provider: /connect

The easiest way, and the one to suggest first: the user types `/connect` in lxa. It
offers a ChatGPT plan (browser sign-in), Google Gemini, OpenAI, DeepSeek, OpenRouter and
any OpenAI-compatible server (llama.cpp, Ollama, vLLM, Shifter). The user pastes the key
into a masked field (it goes to the keyring), lxa asks the provider for its current models,
the user ticks the ones they want, and lxa adds the provider to `~/.config/lxa/config.yaml`
without touching the rest of the file. Running `/connect` again for a provider updates its
model list; models already in the config keep their settings.

Edit the config by hand (below) only when the user asks for something `/connect` does not
do: variants, params, prices for a server, another file.

## API keys

Never write a key into any file, and never show one in a reply. `api_key` says where lxa
finds the key when it needs it:
- `{ command: [secret-tool, lookup, service, lxa, provider, NAME] }`: the desktop keyring
  (GNOME Keyring, KWallet). This is the best choice on a desktop.
- `{ env: DEEPSEEK_API_KEY }`: an environment variable.
- `{ file: ~/.config/lxa/keys/NAME }`: a file holding only the key, mode 0600.

To store a key in the keyring, the user runs (it asks for the key, so it never passes
through the conversation):

```
secret-tool store --label "lxa NAME" service lxa provider NAME
```

Ask the user to run that themselves. Do not ask them to paste a key into the chat.

**A ChatGPT plan instead of an OpenAI key:** the user runs `lxa login chatgpt` in a
terminal (it opens the browser; they allow lxa to use their plan). lxa then has a
provider `chatgpt` with the models their plan allows: `/model chatgpt/MODEL`. It needs no
config; `lxa logout chatgpt` signs out. The tokens stay in the keyring.

**Gemini** takes an API key (from Google AI Studio), through Google's OpenAI-compatible
endpoint. The user stores the key with `secret-tool store --label "lxa gemini" service lxa
provider gemini`, then the config has:

```yaml
providers:
  gemini:
    api: chat
    base_url: https://generativelanguage.googleapis.com/v1beta/openai
    api_key: { command: [secret-tool, lookup, service, lxa, provider, gemini] }
    models:
      MODEL-ID: { name: NAME, context: N, output: N, thinking: { style: effort }, images: true }
```

Recommend the **Gemini 4** models, not Gemini 3 or older:
- `gemini-4-neon`: everyday coding and agent work; the one to start with
- `gemini-4-carbon`: the flagship, for the hardest and longest tasks
- `gemini-4-hydrogen`: fast and cheap, and the only Gemini 4 with a free API tier

Leave out `gemini-4-argon`: Google retires it (it routes to Carbon from 15 December 2026).
`/connect` ticks the newest Gemini family by itself. When writing the config by hand,
still check the names against Google's list, which the user's key can read without the
key appearing anywhere:

```sh
secret-tool lookup service lxa provider gemini \
  | sed 's/^/header = "x-goog-api-key: /; s/$/"/' \
  | curl -sS -K - 'https://generativelanguage.googleapis.com/v1beta/models?pageSize=1000'
```

Each model has `name` (`models/ID`), `displayName`, `inputTokenLimit` (context),
`outputTokenLimit` (output), `thinking` and `supportedGenerationMethods`. If the list has
a family newer than Gemini 4, recommend that one instead. Offer only text models that
list `generateContent`: not text-to-speech, image, audio, music, robotics or
deep-research models. The `*-latest` aliases follow Google's newest release. Show the
user the list before writing it.

lxa keeps the thought signatures Gemini puts on tool calls and sends them back, as
Gemini requires.

## MCP servers

Configure Model Context Protocol (MCP) servers under `mcp:` in
`~/.config/lxa/config.yaml` (user) or `.lxa/config.yaml` (project):

```yaml
mcp:
  filesystem:
    type: local                         # optional when `command` is given
    command: [npx, "-y", "@modelcontextprotocol/server-filesystem", "."]
    cwd: .                              # optional; relative paths resolve from project root (`~` expands)
    env:
      NODE_ENV: production
      API_TOKEN: { command: [secret-tool, lookup, service, lxa, mcp, filesystem] }
      ALT_TOKEN: "Bearer {env:MY_TOKEN}" # also supports {file:PATH}, { env: VAR }, { file: PATH }
    timeout: { startup: 10000, catalog: 20000, execution: 30000 }

  github:
    type: remote                        # optional when `url` is given
    url: https://mcp.example.com/mcp    # Streamable HTTP with legacy SSE fallback
    headers:
      Authorization: "Bearer {env:GITHUB_TOKEN}"
      X-Api-Key: { file: ~/.config/lxa/keys/github-mcp }
    oauth:                              # optional: `false` disables OAuth, or configure settings
      client_id: my-client
      client_secret: { env: MCP_OAUTH_SECRET }
      scope: tools
      callback_port: 8443
      redirect_uri: http://127.0.0.1:8443/callback
    # proxy: http://proxy.corp:8080     # or "direct" to bypass HTTPS_PROXY / HTTP_PROXY
    # ca_file: ~/certs/corp-ca.pem      # custom PEM CA bundle for https
    # insecure_skip_verify: true        # skip TLS certificate verification for https

  disabled_example:
    command: [my-mcp-server]
    enabled: false                      # or `disabled: true`; skipped by secret checks in `lxa config check`
```

Rules for `mcp:`:
- **Transport**: set `type: local` (requires `command`) or `type: remote` (requires `url`), or omit `type` to infer it from `command` vs `url`. Never mix local (`command`, `cwd`, `env`) and remote (`url`, `headers`, `oauth`, `proxy`, `ca_file`, `insecure_skip_verify`) fields on the same server.
- **Secrets and templates**: follow the API key rule — never write secrets directly into config files. `env`, `headers`, and `oauth.client_secret` accept `{ command: [...] }`, `{ env: VAR }`, `{ file: PATH }`, or strings with `{env:VAR}` / `{file:PATH}` substitutions (which also work in `command`, `url`, `oauth.client_id`, `oauth.scope`, and `oauth.redirect_uri`).
- **Timeouts**: use `timeout_ms: N` or `timeout: N` (milliseconds for startup, catalog, and calls) or `timeout: { startup, catalog, execution }` (`call` is an alias for `execution`). Do not set both `timeout` and `timeout_ms`, or both `call` and `execution`.
- **Merging user + project**: in `.lxa/config.yaml`, an entry under `mcp:` that declares `type`, `command`, or `url` replaces the user server of the same name; a partial entry (such as `enabled: false` or a `timeout` override) merges over it.
- **Importing from OpenCode**: `lxa config import-opencode [PATH]` converts an `opencode.json` `mcp` block (both V1 entries and V2 `mcp.servers`) into `lxa` YAML.
- **Current status**: `mcp:` parsing, merging, `lxa config import-opencode`, `lxa config check`, the stdio/HTTP+SSE MCP client (`lxa_mcp`), and live session wiring (`lxa_mcp_host`, `/mcp`) are implemented. Tools stay inline up to 32 tools and min(16k tokens, 15% of window) schema budget, or defer automatically behind `tool_search` (BM25 + regex + `select:`) and `mcp_invoke`, with Window Freeze keeping declarations and catalogs byte-identical per compaction segment and emitting cumulative `<tool-availability-update>` notices for mid-window changes.

## Databases

Named database connections live under `databases:` (supporting `postgres`, `sqlserver`, `oracle`, `sqlite`, and `lexdb`). Connections are opened explicitly by name with `db_open`, queried with `db_query` (requiring `timeout_ms` and `limit`), inspected with `db_status`, and closed with `db_close`.

```yaml
databases:
  analytics:
    type: postgres                      # postgres | sqlserver | oracle | sqlite | lexdb
    description: Read-only analytics DB # shown to the agent
    host: db.internal
    port: 5432
    database: analytics
    user: readonly_agent
    password: { env: ANALYTICS_DB_PASS }
    read_only: true                     # default: true

  warehouse:
    type: lexdb
    wire: postgres                      # postgres (default) | sqlserver | oracle
    description: LexDB reporting warehouse
    dsn: { env: WAREHOUSE_DSN }

  local_app:
    type: sqlite
    description: Local SQLite store
    path: ./var/app.db
    read_only: true
    max_rows: 500
    max_timeout_ms: 30000
```

Rules for `databases:`:
- **No default connection**: the agent picks a connection by its name and sees each enabled database's `description`.
- **Read-only by default**: `read_only: true` blocks mutating SQL statements across all dialects (and opens SQLite read-only). Set `read_only: false` only when write queries are intended.
- **Secrets and templates**: `dsn` and `password` accept `{ command: [...] }`, `{ env: VAR }`, `{ file: PATH }`, or strings with `{env:VAR}` / `{file:PATH}` substitutions.
- **Merging user + project**: in `.lxa/config.yaml`, an entry under `databases:` that sets `type`, `dsn`, `path`, or `host` replaces the base entry; partial entries (such as `enabled: false`, `read_only: false`, or `max_rows`) merge over it.

## Agents

An agent file is Markdown with YAML front matter; the body is the agent's instructions,
added to lxa's own system prompt. The file name is the agent's name.

```markdown
---
description: Reviews a change for bugs; reads only.    # shown to other agents and in pickers
mode: subagent             # primary (the user talks to it), subagent (the task tool starts it), or all
tools: read glob grep list bash history_search history_read
model: deepseek/deepseek-flash       # optional; else the session's model
thinking: high             # optional: off, low, medium, high, xhigh
steps: 80                  # optional: the most model requests in one turn
color: "#e5c07b"           # optional
permissions:               # optional, as in the config
  bash: { "*": deny, "git diff*": allow, "git log*": allow }
---
You review changes. Run git diff, read the changed files and their callers, and report
each bug you find with the file, the line, and why it is wrong. Change nothing.
```

- `tools` lists the tools the agent may use (words, or a list). Without it, a primary
  agent gets every tool and a subagent every tool but task, agents and stop.
  The tools are: read write edit render_diagram glob grep list bash bash_output
  bash_stop plan task send wait agents stop history_search history_read skill
  db_open db_query db_close db_status.
- A file named after a built-in agent (build, general, explore) replaces its
  instructions and keeps its tools unless `tools` is given.
- Primary agents show in the agent picker (Tab cycles them); subagents are offered to
  the task tool by name, with their description.
- A running agent keeps the definition it started with; `/agent reload` gives it the
  current one.

## Skills

A skill is a directory with a `SKILL.md`; other files in it (scripts, templates,
references) go with it.

```markdown
---
name: release
description: How to cut a release of this project - version bump, changelog, tag, publish. Use when asked to release or publish.
---
1. Run the full test suite: `make test`.
2. ...
```

- Every agent sees each skill's name and description; the `skill` tool loads the body
  and lists the skill's files. So the description must say when to use the skill.
- Keep the body to what an agent would not know: the project's own steps, names and
  traps.

## Commands

A command is a prompt template: `commands/NAME.md` becomes `/NAME` in the prompt's
completion and the command palette.

```markdown
---
description: Explain a file in plain words
agent: plan                # optional: the agent that gets it
---
Explain $ARGUMENTS: what it is for, its main parts, and how the rest of the code uses it.
```

`$ARGUMENTS` is everything typed after the command; `$1`, `$2` ... are its words.

## Diagrams and pictures

- **Prompt preference (`ui.diagrams` / `/visuals`)**: controls how often the assistant includes diagrams via the system prompt:
  - `off`: prefer plain text and tables unless the user explicitly asks for a diagram
  - `some` *(default)*: include a diagram with supporting text for flows, architectures, or schemas
  - `lots`: proactively illustrate responses with diagrams wherever helpful
  Change live mid-session with `/visuals [off|some|lots]` or from the `Ctrl+P` palette (**Diagrams in responses**).
- **Inline terminal rendering**: lxa renders ```` ```mermaid ```` (all 17 supported types: `flowchart`, `sequenceDiagram`, `stateDiagram`, `classDiagram`, `erDiagram`, `pie`, `gantt`, `gitGraph`, `mindmap`, `timeline`, `quadrantChart`, `journey`, `xychart-beta`, `architecture-beta`, `block`, `kanban`, `ishikawa-beta`), ```` ```dot ```` / ```` ```graphviz ````, ```` ```svg ````, `render_diagram` outputs, `read` on image files (PNG/JPEG/GIF/WebP), `Ctrl+V` pasted images, and Markdown local images inline in the chat pane using Kitty Graphics Protocol, Sixel, or TrueColor half-blocks. See the built-in `diagrams` skill for all supported DOT and Mermaid node shapes and layout rules.
- **Full-screen viewers & export**: click any inline diagram or image (or press `Alt+D` / `/diagram` and `Alt+I` / `/image`) to open full-screen with `+`/`-`/`0`/mouse-wheel zoom, arrow-key/click-drag pan, `?`/`a` to ask a follow-up prompt directly from a diagram, and Tab mode switching (`Graphic` / `Unicode` / `Source`). Models with the `render_diagram` tool can save Mermaid, DOT, or SVG diagrams directly to `.png` or `.svg` documentation files.

## Checking

- `lxa config check` reports unknown keys, bad values, missing `ca_file` paths, and `{ env / file / command }` keys it cannot find (including under enabled `mcp:` and `databases:` entries).
- After adding a provider, the model picker (`/model`) lists its models; `/variant` (or `Ctrl+T`) picks or cycles a model's variants.
- A new agent, skill or command is there at the next prompt; no restart is needed.
