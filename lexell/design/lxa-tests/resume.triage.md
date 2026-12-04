# Resume, subagents, messages, queue, search and store: decisions and triage

Scenarios: `resume.scenarios.md` (170, from the black-box agent, unedited). Layers and
owners are as in `tui.triage.md`:
- **C** is the store and runtime workstream (Lexell tests with the scripted provider, and
  the kill tests in `cmd/lxa_gate.py`)
- **I** is the lead's integration (UI and L2 tmux scripts)
- **A** is the TUI library workstream

## Decisions on the open questions

- **R1 Ctrl+C:** TUI D3, D23 and D24. One press clears the editor, or on an empty editor
  shows "Ctrl+C again to exit" for 2 s. It never cancels a turn: Esc Esc does that.
- **R2 `-c`:**
  - It continues the session in this directory with the newest activity, i.e. the newest
    entry. "Created last" doesn't count.
  - A session from `/new` is not stored until its first prompt, so an empty one is never
    "last".
  - With no session here, `-c` starts a new one and says so (TUI D25).
- **R3 Directories:**
  - A session belongs to its project's real path (symlinks resolved).
  - `lxa -s ID` from another directory resumes it in its own directory, and the header
    says "(in /p2)".
  - If that directory is gone, lxa exits 2 with the old path and a hint:
    `lxa -s ID --dir NEW` moves the session.
  - IDs are checked (base32, 8 characters or more): a malformed ID exits 2 and an unknown
    one exits 1, changing nothing.
- **R4 Switching away** (`/resume`, `/new`) **pauses** the session being left (the user's
  choice, 2026-12-04). Its agents stop as on quit: requests and commands are cancelled,
  calls are marked interrupted, and queued prompts stay queued. Coming back resumes them
  as `lxa -c` would, carrying on. Only the session on screen ever runs.
- **R5 `--paused`:**
  - A banner says "paused". Sending any prompt unpauses and delivers it, and `/continue`
    unpauses without one.
  - The pause is not stored: the next plain `-c` runs.
  - Waiting messages and queued prompts stay put while paused, and can still be edited.
- **R6 Edits and writes across a crash:**
  - An edit or write call records the file's hash before and the intended hash after,
    then acts. On resume, a call still `running` is settled by the file's current hash:
    - "after": `applied`
    - "before": `not applied (interrupted)`
    - anything else: `file changed since; not applied`
  - Nothing is ever applied by resume itself: the agent decides.
  - Writes are atomic (a temporary file, then a rename), so a file is never half-written.
- **R7 Processes** that leave the process group (`setsid`, double fork) are not tracked.
  This is documented, and the call is still reported as interrupted.
- **R8 Process ids:** a command records its process group id and start time
  (`/proc/<pid>/stat`). Resume kills a group only if its leader's start time matches.
- **R9 Waiting:**
  - `wait` takes subagent ids and a mode: `all` (the default) or `any`. It returns at
    once for ones already finished, with results not yet consumed. A finished child's
    result stays readable.
  - A message to the waiting agent ends the wait early, with the message and what has
    finished so far.
  - An agent may wait only for its own direct children, and messages go only between a
    parent and its direct children. Anything else returns an error naming the rule.
- **R10 Deadlock:** when no agent can make progress (none streaming, in a tool or
  runnable, and some waiting), every waiting agent's wait returns "deadlock: nothing left
  that can answer this wait", and the UI shows a notice.
- **R11 A background child finishing** wakes an idle parent with a turn carrying the
  result, delivered like an Alt+Enter prompt. The UI shows it.
- **R12 Limits:**
  - Subagent nesting: 4 levels (configurable).
  - Running subagents: 16 per session. More are queued and start as others finish.
  - Messages: 64 KiB. A larger one is refused with "write it to a file and send the
    path".
  - Empty messages are refused.
- **R13 The queue** is as in TUI D27:
  - Enter-prompts are delivered together at the end of the turn.
  - A prompt is stored before it is shown as queued, so what the user saw survives a
    crash.
  - Prompts go to the agent in focus (the main agent unless the user has opened a
    subagent), and the queue shows the recipient.
  - A prompt claimed by a delivery leaves the queue in the same transaction. An edit that
    arrives too late is put back as a new queued prompt, with a notice.
- **R14 Prompts held:** queued prompts are held after an error stop (as after an
  interrupt, TUI D26). They stay with their session across `/new`.
- **R15 Retries:**
  - lib/openai retries 408, 429 and 5xx up to 4 attempts (1 s, doubling to 20 s),
    honouring Retry-After up to 60 s.
  - The runtime then retries the step up to 5 more times, backing off to 60 s, with
    "retrying (n/5) in Ns" in the status line, and then stops with a message. Enter on an
    empty editor, or `/retry`, tries again.
  - The idle timeout is 120 s between bytes. The first byte gets `first_byte_ms`, 600 s by
    default for local providers, because a long prompt can take minutes to process.
  - A stream cut mid-way is kept as an interrupted entry, and the request is made again.
  - A slow, steady stream is never cut.
- **R16 Sizes:**
  - "16 KB" is 16,384 bytes.
  - One output is kept in full up to 64 MiB compressed. Past that, the head and tail are
    kept with "N bytes not kept".
  - Inline head and tail are cut on character boundaries. Binary output is stored as
    bytes and shown with control pictures.
  - There is no database size cap yet (`lxa gc` later).
- **R17 Search:**
  - FTS5 with unicode61 `remove_diacritics 2` and porter stemming, so it ignores case and
    accents. "resume" finds "Résumé", but "strasse" does not find "straße" (documented).
  - The query is literal: quotes and operators are escaped.
  - 20 results per page, with the total and an offset.
  - Any agent searches the whole session, all agents included, labelled by agent.
  - The default scope is this session. A scope argument (`session`, `project`, `all`)
    widens it; see open question 1.
  - Target: under 200 ms on 50,000 entries.
- **R18 One database**, `~/.local/share/lxa/lxa.db` (design 4), WAL, with
  `synchronous=FULL`. The write before an action must reach the disk before the action.
- **R19 A second process** on a driven session opens it read-only, saying "driven by pid
  N" (TUI D25). Two starting at once are decided by an `UPDATE ... WHERE owner_pid IS
  NULL` in one transaction.
- **R20 Memory:**
  - The measure is RSS sampled every second, plus VmHWM.
  - The 50 MB target means p95 of the samples in the typical case (main agent plus 4
    subagents).
  - The 100 MB cap is a hard failure for every test, with up to 16 running subagents.
- **R21 Viewing and cancelling:**
  - The sidebar, or Ctrl+X Down, opens a subagent's transcript.
  - There is no key that cancels only a running command: Esc Esc interrupts the agent in
    focus, its command is killed, and the agent stops until the user says what next.

## Triage

| id | decision | where / why |
|---|---|---|
| T-RES-01 | adopted | lxa_gate.py (C); still planned: I · L2 |
| T-RES-02 | adopted | lxa_gate.py (C); still planned: I · L2 |
| T-RES-03 | adopted | lxa_gate.py (C) |
| T-RES-04 | planned | C · session selection (R2) |
| T-RES-05 | planned | C · session selection (R2) |
| T-RES-06 | adopted | lxa_gate.py (C); still planned: I · L2 |
| T-RES-07 | adopted | lxa_gate.py (C) |
| T-RES-08 | adopted | lxa_gate.py (C) |
| T-RES-09 | adopted | lxa_gate.py (C) |
| T-RES-10 | planned | I · L1 /resume dialog over a store fixture |
| T-RES-11 | planned | I · L1 /resume dialog over a store fixture |
| T-RES-12 | planned | I · L1 /resume dialog over a store fixture |
| T-RES-13 | adopted | lxa_agent_switch (C); still planned: I · L2 |
| T-RES-14 | adopted | lxa_gate.py (C) |
| T-RES-15 | adopted | lxa_gate.py (C) |
| T-RES-16 | adopted | lxa_gate.py (C) |
| T-RES-17 | planned | I · L2 (R1) |
| T-RES-18 | planned | I · L2 (R1) |
| T-RES-19 | adopted | lxa_gate.py, lxa_agent_control (C) |
| T-RES-20 | planned | C · kill/resume test in lxa_gate.py with the scripted provider; resume table rows for streaming replies |
| T-RES-21 | planned | C · kill/resume test in lxa_gate.py with the scripted provider; resume table rows for streaming replies |
| T-RES-22 | adopted | lxa_gate.py (C) |
| T-RES-23 | adopted | lxa_gate.py (C) |
| T-RES-24 | adopted | lxa_gate.py (C) |
| T-RES-25 | adopted | lxa_gate.py (C) |
| T-RES-26 | adopted | lxa_gate.py, lxa_agent_control (C) |
| T-RES-27 | adopted | lxa_gate.py (C) |
| T-RES-28 | adopted | lxa_gate.py (C) |
| T-RES-29 | adopted | lxa_gate.py (C) |
| T-RES-30 | planned | C · documented limit; the result still says interrupted (R7) |
| T-RES-31 | adopted | lxa_tools_bash (C) |
| T-RES-32 | planned | C · lxa_tools bash timeout tests |
| T-RES-33 | adopted | lxa_agent_control (C); still planned: I · L2: Esc Esc kills the command and the agent stops |
| T-RES-34 | planned | C · kill/resume test in lxa_gate.py with the scripted provider |
| T-RES-35 | adopted | lxa_gate.py (C) |
| T-RES-36 | planned | C · kill/resume test in lxa_gate.py with the scripted provider + blob storage (R16) |
| T-RES-37 | adopted | lxa_gate.py (C) |
| T-RES-38 | adopted | lxa_gate.py (C) |
| T-RES-39 | adopted | lxa_gate.py (C) |
| T-RES-40 | adopted | lxa_gate.py (C) |
| T-RES-41 | adopted | lxa_gate.py (C) |
| T-RES-42 | adopted | lxa_gate.py (C) |
| T-RES-43 | planned | C · paused resume (R5) |
| T-RES-44 | planned | C · kill/resume test in lxa_gate.py with the scripted provider |
| T-RES-45 | planned | I · L1 resume screen golden |
| T-RES-46 | planned | C · failed agents stay failed on resume (resume table) |
| T-RES-47 | adopted | lxa_agent_control (scripted provider, not openai_fake) (C) |
| T-RES-48 | planned | C · retry tests through lib/openai_fake (R15) |
| T-RES-49 | planned | C · retry tests through lib/openai_fake (R15) |
| T-RES-50 | planned | C · retry tests through lib/openai_fake (R15) |
| T-RES-51 | adopted | lxa_agent_control (scripted provider, not openai_fake) (C) |
| T-RES-52 | planned | C · with openai_fake drop, stall and slow steps (R15) |
| T-RES-53 | planned | C · with openai_fake drop, stall and slow steps (R15) |
| T-RES-54 | planned | C · with openai_fake drop, stall and slow steps (R15) |
| T-RES-55 | adopted | lxa_agent_control (C); still planned: I · L2 message |
| T-RES-56 | planned | C · kill/resume test in lxa_gate.py with the scripted provider (R15) |
| T-RES-57 | planned | C · kill/resume test in lxa_gate.py with the scripted provider (R15) |
| T-RES-58 | planned | C · per-agent retry independence |
| T-RES-59 | planned | C · + I · L2 (R4) |
| T-RES-60 | adopted | lxa_agent_switch (C); still planned: I · L2 (R4) |
| T-RES-61 | adopted | lxa_gate.py (C) |
| T-RES-62 | adopted | lxa_gate.py (C) |
| T-RES-63 | adopted | lxa_gate.py (C) |
| T-RES-64 | planned | C · resume of a generated 5,000-entry session; target under 1 s to a usable screen (only the visible window is loaded) |
| T-SUB-01 | adopted | lxa_agent_subagents (C) |
| T-SUB-02 | adopted | lxa_agent_subagents (C) |
| T-SUB-03 | planned | C · subagent tests |
| T-SUB-04 | planned | C · limits (R12) |
| T-SUB-05 | planned | C · limits (R12) |
| T-SUB-06 | adopted | lxa_gate.py (C) |
| T-SUB-07 | adopted | lxa_gate.py (C) |
| T-SUB-08 | adopted | lxa_gate.py (C) |
| T-SUB-09 | adopted | lxa_agent_subagents (C) |
| T-SUB-10 | adopted | lxa_agent_subagents (C) |
| T-SUB-11 | adopted | lxa_agent_subagents (C) |
| T-SUB-12 | adopted | lxa_agent_subagents (C) |
| T-SUB-13 | adopted | lxa_agent_subagents (C) |
| T-SUB-14 | adopted | lxa_agent_subagents (C) |
| T-SUB-15 | adopted | lxa_agent_subagents (C) |
| T-SUB-16 | planned | C · wait tests (R9) |
| T-SUB-17 | planned | C · deadlock detection (R10) |
| T-SUB-18 | adopted | lxa_agent_subagents (C) |
| T-SUB-19 | adopted | lxa_agent_subagents (C) |
| T-SUB-20 | planned | C · (R5) |
| T-SUB-21 | planned | C · two edits of one file in one process: both apply when both old texts are found, else a clear error (R6) |
| T-SUB-22 | planned | I · L1 sidebar golden + L2 opening a subagent (R21) |
| T-SUB-23 | planned | C · kill/resume test in lxa_gate.py with the scripted provider |
| T-MAIL-01 | adopted | lxa_gate.py (C) |
| T-MAIL-02 | adopted | lxa_agent_subagents (C) |
| T-MAIL-03 | planned | C · mailbox tests; the crash cases in lxa_gate.py |
| T-MAIL-04 | planned | C · mailbox tests; the crash cases in lxa_gate.py |
| T-MAIL-05 | planned | C · mailbox tests; the crash cases in lxa_gate.py |
| T-MAIL-06 | planned | C · mailbox tests; the crash cases in lxa_gate.py |
| T-MAIL-07 | planned | C · mailbox tests; the crash cases in lxa_gate.py |
| T-MAIL-08 | planned | C · mailbox rules (R9, R12) |
| T-MAIL-09 | adopted | lxa_agent_subagents (C) |
| T-MAIL-10 | adopted | lxa_agent_subagents (C) |
| T-MAIL-11 | adopted | lxa_agent_subagents (C) |
| T-MAIL-12 | adopted | lxa_agent_subagents (C) |
| T-MAIL-13 | planned | C · (R5) |
| T-MAIL-14 | planned | C · messages are entries and searchable |
| T-MAIL-15 | adopted | lxa_agent_subagents (C) |
| T-MAIL-16 | planned | C · a child finishing ends a message wait with 'child finished, no message' (R9, R10) |
| T-QUEUE-01 | planned | C · inbox delivery tests + I · L2 (R13) |
| T-QUEUE-02 | planned | C · inbox delivery tests + I · L2 (R13) |
| T-QUEUE-03 | adopted | lxa_store_basic (C); still planned: I · L2 (R13) |
| T-QUEUE-04 | adopted | lxa_store_scenarios (C); still planned: I · L2 (R13) |
| T-QUEUE-05 | planned | C · inbox delivery tests + I · L2 (R13) |
| T-QUEUE-06 | adopted | lxa_store_basic (C) |
| T-QUEUE-07 | planned | C · inbox edit and delete (R13) |
| T-QUEUE-08 | planned | C · inbox edit and delete (R13) |
| T-QUEUE-09 | adopted | lxa_store_basic (C) |
| T-QUEUE-10 | adopted | lxa_gate.py (C) |
| T-QUEUE-11 | adopted | lxa_gate.py (C) |
| T-QUEUE-12 | adopted | lxa_gate.py (C) |
| T-QUEUE-13 | adopted | lxa_gate.py (C) |
| T-QUEUE-14 | planned | C · (R5) |
| T-QUEUE-15 | planned | I · L1 (TUI D3) |
| T-QUEUE-16 | planned | I · L1 + C: a 1 MB prompt is delivered intact (TUI D10 allows up to 4 MiB) |
| T-QUEUE-17 | adopted | lxa_store_scenarios (C) |
| T-QUEUE-18 | planned | C · an Alt+Enter prompt joins the retried request |
| T-QUEUE-19 | adopted | lxa_agent_control (C) |
| T-QUEUE-20 | planned | C · + I · L1 recipient shown (R13) |
| T-QUEUE-21 | planned | C · (R14) |
| T-QUEUE-22 | planned | I · L1 queue widget golden |
| T-SEARCH-01 | adopted | lxa_store_basic (C) |
| T-SEARCH-02 | adopted | lxa_gate.py, lxa_compact_run (C) |
| T-SEARCH-03 | planned | C · search tests |
| T-SEARCH-04 | planned | C · (R17) |
| T-SEARCH-05 | planned | C · the FTS index gets the full text of compressed outputs |
| T-SEARCH-06 | adopted | lxa_store_scenarios (C) |
| T-SEARCH-07 | adopted | lxa_store_scenarios (C) |
| T-SEARCH-08 | adopted | lxa_store_scenarios (C) |
| T-SEARCH-09 | adopted | lxa_store_scenarios (C) |
| T-SEARCH-10 | adopted | lxa_tools_bash (C) |
| T-SEARCH-11 | adopted | lxa_store_scenarios (C) |
| T-SEARCH-12 | adopted | lxa_gate.py (C) |
| T-SEARCH-13 | adopted | lxa_store_scenarios (C) |
| T-SEARCH-14 | planned | C · search tests |
| T-SEARCH-15 | adopted | lxa_store_basic (C) |
| T-SEARCH-16 | planned | C · concurrent agents and search in one process; WAL readers |
| T-SEARCH-17 | planned | C · timed on a generated 50,000-entry database (R17) |
| T-SEARCH-18 | planned | I · L1 /search dialog golden |
| T-STORE-01 | planned | C · kill/resume test in lxa_gate.py with the scripted provider, killing at the action's start |
| T-STORE-02 | planned | C · kill/resume test in lxa_gate.py with the scripted provider, killing at the action's start |
| T-STORE-03 | adopted | lxa_store_scenarios (C) |
| T-STORE-04 | adopted | lxa_store_scenarios (C) |
| T-STORE-05 | adopted | lxa_store_scenarios (C) |
| T-STORE-06 | adopted | lxa_store_scenarios (C) |
| T-STORE-07 | adopted | lxa_store_scenarios (C) |
| T-STORE-08 | adopted | lxa_store_scenarios (C) |
| T-STORE-09 | planned | C · blob storage tests (R16) |
| T-STORE-10 | adopted | lxa_gate.py (C) |
| T-STORE-11 | planned | manual, once before a release: power cut in a VM. synchronous=FULL (R18) is what makes it hold; not automatable in the gate |
| T-STORE-12 | planned | C · disk full simulated with PRAGMA max_page_count |
| T-STORE-13 | planned | C · read-only and corrupt database files |
| T-STORE-14 | planned | C · read-only and corrupt database files |
| T-STORE-15 | adopted | lxa_store_scenarios (C) |
| T-STORE-16 | adopted | lxa_gate.py (C) |
| T-STORE-17 | planned | C · one-driver tests (R19), SIGSTOP case included |
| T-STORE-18 | adopted | lxa_gate.py (C) |
| T-STORE-19 | planned | C · one-driver tests (R19), SIGSTOP case included |
| T-STORE-20 | adopted | lxa_gate.py (C) |
| T-STORE-21 | planned | C · memory soak in lxa_gate.py (R20); 2-hour runs nightly, short ones in the gate |
| T-STORE-22 | planned | C · memory soak in lxa_gate.py (R20); 2-hour runs nightly, short ones in the gate |
| T-STORE-23 | planned | C · memory soak in lxa_gate.py (R20); 2-hour runs nightly, short ones in the gate |
| T-STORE-24 | planned | C · per-agent order and cause before effect (seq) |
| T-STORE-25 | adopted | lxa_gate.py (C) |
| T-STORE-26 | planned | C · ordering by seq, not time |
| T-STORE-27 | planned | C · database size after 100 MB of compressible output |

## Open after workstream C (merged 2026-12-04)

Decisions not built yet. The rows stay `planned` until they are.
- R3: session ids are integers, not base32 of 8 or more characters; `--dir` is missing.
- R12: no queue past 16 running subagents.
- R16: no 64 MiB cap on a command's full output.
- R17: search gives up to 20 hits, with no offset for paging.
- R19: claiming a session is a plain UPDATE, not `BEGIN IMMEDIATE`; the frozen-driver
  (SIGSTOP) case is untested.
- K5 (compact.triage.md): the size estimate has no per-model calibration.
- T-RES-47, 51 and T-COMP-10 use the scripted provider; the triage asked for
  `openai_fake`. They are to be redone with it, with the other retry and stream ids.
