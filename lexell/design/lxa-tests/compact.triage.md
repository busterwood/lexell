# Compaction, pruning, thinking levels and preserved thinking: decisions and triage

Scenarios: `compact.scenarios.md` (137, from the black-box agent, unedited). Layers and
owners are as in `tui.triage.md`:
- **C** is the runtime workstream (`lxa_compact`, `lxa_config`, `lxa_agent`), tested with
  the scripted provider or `lib/openai_fake`
- **B** is the model client, already merged (`lxa_provider`)
- **I** is the lead's integration

## Decisions on the open questions

- **K1 Overflow retries** aim at 85%, 70%, 50% and 35% of the *first* rejected size. If
  the 35% attempt is rejected too, lxa stops with an error naming the rejection. History
  is untouched.
- **K2** "Under half the window" is strict: `< window / 2`.
- **K3 Rounding in the divider and footer:** the nearest 0.1k below 10k ("5.1k"), the
  nearest 1k from 10k ("182k"), and plain numbers under 1,000.
- **K4 Footer colours:** warning once usage passes the threshold less 5% of the window,
  error colour past the threshold, normal again after compaction.
- **K5 The estimate:**
  - New text costs UTF-8 bytes / 4 tokens.
  - That ratio is calibrated per model from usage the server reports: prompt tokens over
    bytes sent, kept between 0.2 and 1.0 tokens per byte. So CJK text is not
    under-counted once the model has answered once.
- **K6 No usage reported** (a first request, or a server without counts): the whole
  request is estimated the same way.
- **K7 Reserve:**
  - The default is max(15%, 16k), capped at half the window.
  - A configured reserve is used as given; the floor binds only the default.
  - Reserve values ≤ 0, ≥ 100%, or ≥ the window are config errors: the default is used,
    with a notice.
  - `keep` greater than the window less the reserve is capped, with a notice.
- **K8 Exchanges and the tail:**
  - An exchange starts at a user turn (a prompt, a delivered message or a summary).
  - The kept tail starts at the oldest exchange that fits in `keep`.
  - If the newest exchange alone is bigger, the tail starts at the oldest complete
    assistant step (a message and its tool results) that fits. If no step fits, the tail
    is empty and the newest outputs are stubbed instead of cut.
- **K9 One `keep`** sets both the pruning line and the verbatim tail.
- **K10 What the summariser sees:**
  - The unpruned conversation, so the server's cache is used. It is under the threshold
    by construction, and the reserve leaves room for the summary.
  - Only on the overflow path, or for a smaller summary model, is it pruned and then
    shortened oldest-first: outputs clipped, outputs removed, user text only.
- **K11 A summary model with a smaller window** gets the shortened request (K10). The only
  error is when even the newest exchange doesn't fit.
- **K12 A cancelled automatic compaction** is not retried for that request: the request is
  sent as it is. If the server then rejects it as too long, lxa stops with "too long;
  /compact or /new" rather than compacting the user's cancelled attempt again. The next
  request checks the threshold as usual.
- **K13 Prompts typed during a compaction** are queued (Enter: end of turn; Alt+Enter: the
  first step after the compaction). They never enter the summary request.
- **K14** A killed `/compact` keeps its instructions and options in its `compact_start`
  entry, and resume reruns it with them.
- **K15 `/compact`:**
  - It always writes a summary, because the user asked for one. Pruning before it is
    automatic-only. `/compact --prune` prunes only.
  - On a session with no exchanges it says "nothing to compact", with no model call.
- **K16 `/compact` options** are recognised only before the first word that is not an
  option. Everything after that is instructions, words that look like options included.
- **K17 `compaction.auto: false`** turns off automatic compaction and the overflow
  retries (as OpenCode does). A "too long" rejection then stops with "too long; /compact".
- **K18 The leaving-the-machine notice** is a one-line notice, not a question. It is shown:
  - when the config loads or reloads
  - when a session switches to such a model
  - on `/compact --model REF` from a local session
  "Local" means a base URL on loopback or a private network, or `local: true` on the
  provider.
- **K19 Levels:**
  - A tie goes up: medium on deepseek becomes high. Off stays off, and any level above
    off stays above off (qwen's low becomes high).
  - Qwen's "on" is shown as `high`.
  - For Responses, off sends effort `none`.
  - For `none`, Ctrl+T shows "thinking level fixed for this model".
- **K20 The session remembers the level the user asked for.** The level used is the
  nearest one the model has, so switching back to a richer model restores the request.
- **K21 Ctrl+T sets the level of the agent in focus.** Subagents use their definition's
  level, or their model's default. Each session has its own levels (none are global).
- **K22 Preserve** defaults to off for `responses` and `none` (implemented by B).
- **K23 An interrupted reply** is sent back as it was (partial text and thinking), and the
  next user turn starts with "(your previous reply was interrupted)". This keeps the
  prefix stable.
- **K24 Level extras win** over the style's translation: they are merged after it, one
  key each. `replace` drops the translation (implemented by B).
- **K25 Unknown config keys** are warnings with a suggestion ("compaction.kep: did you
  mean keep?"). Bad values are errors for that key, which keeps its default.
- **K26 Ctrl+T while a request runs** leaves that request alone. From the next request
  on, the new level applies, including the rest of the current turn.
- **K27 An output that straddles the keep line** is kept whole. Tool results that the
  model has not replied to yet are never pruned.
- **K28 A compaction that cannot get under the threshold** shrinks the tail to its
  minimum (K8). If it is still over, it stops with "this conversation no longer fits
  <model>'s window; /new or a larger model". It never loops.
- **K29 A background command that finishes during a compaction** has its result delivered
  at the next step after it. The note lists only what is still running when it is
  written, at the end of the compaction.

## Triage

| id | decision | where / why |
|---|---|---|
| T-COMP-01 | planned | C · lxa_compact tests (scripted provider), threshold arithmetic |
| T-COMP-02 | planned | C · lxa_compact tests (scripted provider), threshold arithmetic |
| T-COMP-03 | planned | C · lxa_compact tests (scripted provider), threshold arithmetic |
| T-COMP-04 | planned | C · lxa_compact tests (scripted provider), threshold arithmetic |
| T-COMP-05 | planned | C · lxa_compact tests (scripted provider) (K7) |
| T-COMP-06 | planned | C · lxa_compact tests (scripted provider) (K7) |
| T-COMP-07 | planned | C · lxa_compact tests (scripted provider) (K7) |
| T-COMP-08 | planned | C · with lib/openai_fake capturing request bodies: no summary request while idle or under the threshold |
| T-COMP-09 | planned | C · lxa_compact tests (scripted provider) + I · L2 ordering on screen |
| T-COMP-10 | planned | C · with lib/openai_fake capturing request bodies: 'too long' rejections (K1) |
| T-COMP-11 | planned | C · with lib/openai_fake capturing request bodies: 'too long' rejections (K1) |
| T-COMP-12 | planned | C · with lib/openai_fake capturing request bodies: 'too long' rejections (K1) |
| T-COMP-13 | planned | C · with lib/openai_fake capturing request bodies |
| T-COMP-14 | planned | C · lxa_compact tests (scripted provider) |
| T-COMP-15 | planned | C · lxa_compact tests (scripted provider): the summary prompt carries the template; a live DeepSeek check of the sections, opt-in |
| T-COMP-16 | planned | C · live, opt-in (LXA_DEEPSEEK_LIVE): a model's summary keeps exact strings. With the scripted provider only the prompt's rules can be checked |
| T-COMP-17 | planned | C · live, opt-in (LXA_DEEPSEEK_LIVE): a model's summary keeps exact strings. With the scripted provider only the prompt's rules can be checked |
| T-COMP-18 | planned | C · with lib/openai_fake capturing request bodies (K8) |
| T-COMP-19 | planned | C · with lib/openai_fake capturing request bodies (K8) |
| T-COMP-20 | planned | C · lxa_compact tests (scripted provider) (K8) |
| T-COMP-21 | planned | C · lxa_compact tests (scripted provider) (K29) |
| T-COMP-22 | planned | C · lxa_compact tests (scripted provider) (K29) |
| T-COMP-23 | planned | C · lxa_compact tests (scripted provider): history_read returns the original |
| T-COMP-24 | planned | C · with lib/openai_fake capturing request bodies: the second summary request carries S1 and the update prompt |
| T-COMP-25 | planned | C · with lib/openai_fake capturing request bodies: the second summary request carries S1 and the update prompt |
| T-COMP-26 | planned | C · 20 scripted compactions; the summary size stays bounded (the scripted summariser grows unless told to update; the test checks the prompt and the cap on summary output) |
| T-COMP-27 | planned | C · lxa_compact tests (scripted provider) |
| T-COMP-28 | planned | C · lxa_compact tests (scripted provider) (K28) |
| T-COMP-29 | planned | C · lxa_compact tests (scripted provider) (K15) |
| T-COMP-30 | planned | C · with lib/openai_fake capturing request bodies: instructions in the summary request; their effect on the summary is live-only |
| T-COMP-31 | planned | C · lxa_compact tests (scripted provider) (K15) |
| T-COMP-32 | planned | C · lxa_compact tests (scripted provider) /compact argument parsing (K16) |
| T-COMP-33 | planned | C · lxa_compact tests (scripted provider) /compact argument parsing (K16) |
| T-COMP-34 | planned | C · lxa_compact tests (scripted provider) /compact argument parsing (K16) |
| T-COMP-35 | planned | C · lxa_compact tests (scripted provider) /compact argument parsing (K16) |
| T-COMP-36 | planned | C · lxa_compact tests (scripted provider) /compact argument parsing (K16) |
| T-COMP-37 | planned | C · lxa_compact tests (scripted provider) /compact argument parsing (K16) |
| T-COMP-38 | planned | C · compaction events + I · L1 status line |
| T-COMP-39 | planned | C · lxa_compact tests (scripted provider) cancellation (K12) |
| T-COMP-40 | planned | C · lxa_compact tests (scripted provider) cancellation (K12) |
| T-COMP-41 | planned | C · lxa_compact tests (scripted provider) cancellation (K12) |
| T-COMP-42 | planned | C · lxa_compact tests (scripted provider) cancellation (K12) |
| T-COMP-43 | planned | C · kill/resume in lxa_gate.py (K14) |
| T-COMP-44 | planned | C · kill/resume in lxa_gate.py (K14) |
| T-COMP-45 | planned | C · kill/resume in lxa_gate.py (K14) |
| T-COMP-46 | planned | I · L1 divider golden (K3) |
| T-COMP-47 | planned | I · L1 divider golden (K3) |
| T-COMP-48 | planned | I · L1 footer golden (K4) |
| T-COMP-49 | planned | I · L1 footer golden (K4) |
| T-COMP-50 | planned | I · L1/L2 transcript over compacted segments (TUI D21) |
| T-COMP-51 | planned | I · L1/L2 transcript over compacted segments (TUI D21) |
| T-COMP-52 | planned | I · L1/L2 transcript over compacted segments (TUI D21) |
| T-COMP-53 | planned | C · + I (K13) |
| T-COMP-54 | planned | C · lxa_compact tests (scripted provider) (K29) |
| T-COMP-55 | planned | C · lxa_compact tests (scripted provider), subagents with their own windows |
| T-COMP-56 | planned | C · lxa_compact tests (scripted provider), subagents with their own windows |
| T-COMP-57 | planned | C · lxa_compact tests (scripted provider), subagents with their own windows |
| T-COMP-58 | planned | C · lxa_compact tests (scripted provider) (K10, K11) |
| T-COMP-59 | planned | C · with lib/openai_fake capturing request bodies: the summary model is unreachable; history is unchanged |
| T-COMP-60 | planned | C · lxa_compact tests (scripted provider) (K5) |
| T-COMP-61 | planned | C · lxa_compact tests (scripted provider) (K6) |
| T-COMP-62 | planned | C · lxa_compact tests (scripted provider) (K6) |
| T-COMP-63 | planned | C · lxa_compact tests (scripted provider) (K17) |
| T-COMP-64 | planned | C · lxa_config notice (K18) |
| T-COMP-65 | planned | C · lxa_config notice (K18) |
| T-COMP-66 | planned | C · lxa_config notice (K18) |
| T-COMP-67 | planned | C · lxa_config notice (K18) |
| T-PRUNE-01 | planned | C · with lib/openai_fake capturing request bodies: stub text and read-back |
| T-PRUNE-02 | planned | C · with lib/openai_fake capturing request bodies: stub text and read-back |
| T-PRUNE-03 | planned | C · with lib/openai_fake capturing request bodies: stub text and read-back |
| T-PRUNE-04 | planned | C · with lib/openai_fake capturing request bodies: old reasoning left out |
| T-PRUNE-05 | planned | C · lxa_compact tests (scripted provider) (K27) |
| T-PRUNE-06 | planned | C · lxa_compact tests (scripted provider) (K27) |
| T-PRUNE-07 | planned | C · lxa_compact tests (scripted provider) |
| T-PRUNE-08 | planned | C · lxa_compact tests (scripted provider) |
| T-PRUNE-09 | planned | C · lxa_compact tests (scripted provider) (K2) |
| T-PRUNE-10 | planned | C · lxa_compact tests (scripted provider) (K2) |
| T-PRUNE-11 | planned | C · with lib/openai_fake capturing request bodies: the summary request is unpruned (K10) |
| T-PRUNE-12 | planned | C · lxa_compact tests (scripted provider) |
| T-PRUNE-13 | planned | C · lxa_compact tests (scripted provider) |
| T-PRUNE-14 | planned | C · lxa_compact tests (scripted provider) (K7, K9) |
| T-PRUNE-15 | planned | C · lxa_compact tests (scripted provider) (K7, K9) |
| T-PRUNE-16 | planned | C · lxa_compact tests (scripted provider) (K7, K9) |
| T-PRUNE-17 | planned | C · lxa_compact tests (scripted provider) |
| T-PRUNE-18 | planned | C · lxa_compact tests (scripted provider) (K27) |
| T-THINK-01 | adopted | lib/tests/run/lxa_provider_thinking.lxl (B, merged 87af3770) |
| T-THINK-02 | adopted | lib/tests/run/lxa_provider_thinking.lxl (B, merged 87af3770) |
| T-THINK-03 | adopted | lib/tests/run/lxa_provider_thinking.lxl (B, merged 87af3770) |
| T-THINK-04 | adopted | lib/tests/run/lxa_provider_thinking.lxl: nearest level, ties go up (K19) |
| T-THINK-05 | adopted | lib/tests/run/lxa_provider_thinking.lxl (K19) |
| T-THINK-06 | adopted | lib/tests/run/lxa_provider_thinking.lxl (K19) |
| T-THINK-07 | adopted | lib/tests/run/lxa_provider_thinking.lxl (K19) |
| T-THINK-08 | planned | I · L1 Ctrl+T notice (K19); the params are in lxa_provider_thinking.lxl |
| T-THINK-09 | planned | I · L1 Ctrl+T cycling (K26) |
| T-THINK-10 | planned | I · L1 Ctrl+T cycling (K26) |
| T-THINK-11 | planned | C · level resolution in lxa_config (K21) |
| T-THINK-12 | planned | C · level resolution in lxa_config (K21) |
| T-THINK-13 | planned | C · level resolution in lxa_config (K21) |
| T-THINK-14 | planned | C · level resolution in lxa_config (K21) |
| T-THINK-15 | planned | C · the level is stored per session |
| T-THINK-16 | planned | C · the level is stored per session |
| T-THINK-17 | planned | C · (K20) |
| T-THINK-18 | adopted | lib/tests/run/lxa_provider_thinking.lxl: extras and replace |
| T-THINK-19 | adopted | lib/tests/run/lxa_provider_thinking.lxl: extras and replace |
| T-THINK-20 | adopted | lib/tests/run/lxa_provider_thinking.lxl: extras win (K24) |
| T-THINK-21 | planned | C · lxa_config errors (K25) |
| T-THINK-22 | planned | C · lxa_config errors (K25) |
| T-THINK-23 | planned | C · with lib/openai_fake capturing request bodies: compaction.thinking on the summary request only |
| T-THINK-24 | planned | C · with lib/openai_fake capturing request bodies: compaction.thinking on the summary request only |
| T-PRES-01 | adopted | lib/tests/run/lxa_provider_body.lxl: consecutive requests share the prefix |
| T-PRES-02 | adopted | lib/tests/run/lxa_provider_body.lxl |
| T-PRES-03 | adopted | lib/tests/run/lxa_provider_body.lxl |
| T-PRES-04 | adopted | lib/tests/run/lxa_provider_body.lxl: preserve_thinking in chat_template_kwargs |
| T-PRES-05 | adopted | lib/tests/run/lxa_provider_thinking.lxl (K22) |
| T-PRES-06 | adopted | lib/tests/run/lxa_provider_body.lxl: preserve off |
| T-PRES-07 | adopted | lib/tests/run/lxa_provider_body.lxl: preserve off |
| T-PRES-08 | planned | C · with lib/openai_fake capturing request bodies: a level change keeps the message prefix |
| T-PRES-09 | planned | C · with lib/openai_fake capturing request bodies: after compaction, and across a resume |
| T-PRES-10 | planned | C · with lib/openai_fake capturing request bodies: after compaction, and across a resume |
| T-PRES-11 | planned | C · lxa_compact tests (scripted provider) |
| T-PRES-12 | planned | B-side check in lxa_provider_body.lxl: add non-ASCII and escape bytes (lead adds to the existing test) |
| T-PRES-13 | planned | C · lxa_compact tests (scripted provider) (K23) |
| T-CFG-01 | planned | C · lxa_config reserve parsing (K7) |
| T-CFG-02 | planned | C · lxa_config reserve parsing (K7) |
| T-CFG-03 | planned | C · lxa_config reserve parsing (K7) |
| T-CFG-04 | planned | C · lxa_config reserve parsing (K7) |
| T-CFG-05 | planned | C · lxa_config reserve parsing (K7) |
| T-CFG-06 | planned | C · compaction settings resolution |
| T-CFG-07 | planned | C · compaction settings resolution |
| T-CFG-08 | planned | C · compaction settings resolution |
| T-CFG-09 | planned | C · compaction settings resolution |
| T-CFG-10 | planned | C · compaction settings resolution |
| T-CFG-11 | planned | C · lxa_config errors (K25) |
| T-CFG-12 | planned | C · lxa_config errors (K25) |
| T-CFG-13 | planned | C · config is read per request (live reload, design 3.4) |
| T-CFG-14 | planned | C · per-model thinking blocks |
| T-CFG-15 | planned | C · explicit preserve wins over the style default |
