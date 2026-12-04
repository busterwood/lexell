Design black-box test scenarios for context compaction and thinking levels in "lxa", a
terminal coding agent that talks to language models (local ones served on this machine,
and cloud ones such as DeepSeek). Area codes: COMP for compaction, PRUNE for pruning,
THINK for thinking levels, PRES for preserved thinking, CFG for configuration.

Compaction:
- Each model has a context window (e.g. 204,800 tokens). Before each request to the model,
  lxa estimates its size: the size the server reported for the previous request plus an
  estimate (characters / 4) of what was added since.
- Automatic compaction is on by default and only ever runs in the foreground, when
  needed: when the next request would leave less than a reserve free (default 15% of the
  window, but at least 16,000 tokens; configurable as a percentage or a token count). It
  never prepares a summary in advance or in the background.
- If the server rejects a request as too long anyway, lxa compacts and retries, aiming at
  85%, then 70%, 50%, 35% of the rejected size.
- First, cheap step ("prune", on by default): old tool outputs and old model thinking
  are left out of the request and replaced by a one-line stub saying what the output was
  and how to read it back from history. "Old" means older than the newest 15,000 tokens
  (configurable "keep"). The stored history is not changed. If pruning alone brings the
  request under half the window, that is the whole compaction.
- Otherwise lxa asks a model for a structured summary (objective, requirements,
  decisions, completed/active/blocked work, next steps, relevant files, important
  context), keeping exact paths, commands and error text, and the user's unanswered
  requests in their own words. From then on the model is sent: the system prompt, the
  summary, the newest ~15,000 tokens of conversation verbatim (starting at a whole
  exchange), and a note listing subagents and background commands still running, plus a
  reminder that older history can be searched.
- A later compaction updates the previous summary rather than starting from scratch.
- "/compact [instructions]" compacts now, whatever the size, steering the summary with
  the instructions. Options: "--thinking LEVEL", "--variant NAME", "--model REF".
- Config: compaction.auto, reserve, keep, prune, model (a different model for summaries),
  variant, thinking (a thinking level for summaries, e.g. off). Set globally, per model,
  or per agent; the more specific wins.
- Each subagent compacts on its own, against its own window.
- The user sees "compacting · 1.2k tokens" while the summary is written; pressing Esc
  twice cancels it and leaves everything as it was; afterwards a divider says
  "compacted 182k → 31k (summary 5.1k, kept 14k)" or "pruned 182k → 88k". The footer shows
  context used against the window and turns to a warning colour near the reserve.
- If lxa is killed mid-compaction, resuming runs the compaction again.
- Old parts stay visible (greyed) in the scrollback and remain searchable.
- A warning is given if a local model's agents are configured to compact using a cloud
  model (the session's text would leave the machine).

Thinking levels:
- Every model uses the same five levels: off, low, medium, high, xhigh. Each model's
  config names a style that translates a level into the server's own parameters:
  "effort" (reasoning_effort none/low/medium/high/xhigh), "deepseek" (thinking disabled,
  or enabled with effort low/high/max), "qwen" (thinking on or off only), "responses"
  (OpenAI Responses API effort), "none" (no control).
- A style with fewer levels offers only those; asking for a missing level gives the
  nearest one that exists.
- A level can add extra parameters in config (e.g. different temperature when thinking
  is off), or replace its translation entirely.
- Each model has a default level; an agent definition can set its own; the user's choice
  for the session wins. Ctrl+T cycles the levels the model offers; the footer shows it.
  The choice survives quitting and resuming.

Preserved thinking:
- With "preserve" on (the default for deepseek, qwen and effort styles), every earlier
  reply the model made is sent back with its thinking (an empty thinking field when it
  had none), and Qwen-style servers are asked to keep earlier thinking in the prompt. The
  point: each request then starts with exactly the bytes of the previous request, so the
  server can reuse its cache.
- With "preserve" off, thinking is sent back only for replies since the user's last
  prompt (the model needs that while it calls tools).
