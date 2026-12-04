# TUI scenarios: decisions and triage

Scenarios: `tui.scenarios.md` (215, from the black-box agent, unedited). Every id has one
row below. Checked by `python3 lexell/tools/scenario_check.py lexell/design/lxa-tests`.

Layers (design 7.10):
- **L1** pure state and golden frames (fast lib or cmd tests)
- **L2** the real binary in tmux via `tools/tuidrive.py`
- **L3** a screenshot looked at

Owners:
- **A** the TUI library workstream (`lib/term`, `lib/tui*`)
- **I** the lead's integration (`cmd/lxa_ui*`, `lxa_gate.py`)
- **C** the runtime workstream

"planned" means accepted and assigned. It becomes "adopted" with the test's name once the
test exists.

## Decisions on the open questions

These settle what the description left open. They go into design section 7 when it is
next revised.

- **D1 Keys and protocols.** lxa turns on the kitty keyboard protocol
  (ghostty, kitty, foot, WezTerm and Alacritty all have it), so Shift+Enter, Ctrl+Backspace,
  Ctrl+Shift+Z, Ctrl+- and Ctrl+. are distinct.
  - Without it: Shift+Enter is Enter (Ctrl+J and `\`+Enter still give a new line); 0x08 is
    Backspace; Ctrl+Shift+Z is Ctrl+Z.
  - `lxa config check` warns about a binding the terminal cannot send.
- **D2 Backslash, then Enter.** If the character just before the cursor is a single `\`
  (not `\\`), anywhere in the text, Enter removes it and inserts a new line. `\\` and
  `\ ` are sent as typed.
- **D3 Whitespace-only text counts as empty**, everywhere: Enter sends nothing; Ctrl+C
  clears it with no history entry and arms exit; Home/End scroll the transcript.
- **D4 Words.**
  - Alt+B/F/D and Ctrl+Left/Right use words: runs of Unicode letters, digits and `_`.
    Punctuation runs and runs of CJK script are words too, and each emoji is a word.
  - Ctrl+W, Alt+Backspace and Ctrl+Backspace delete back to whitespace, as a shell does,
    so `--amend` goes in one press. Trailing spaces go with the word.
- **D5 Lines.** Home/End, Ctrl+A/E, Ctrl+U/K act on the logical line. Up/Down move by
  visual row with a goal column in display columns. Left/Right cross line breaks.
  Ctrl+W at the start of a line deletes only the line break. Ctrl+K at the end of a line
  joins the next line.
- **D6 History.**
  - It is per project, kept in the database (the newest 1,000), and survives restarts.
  - A draft is kept while browsing and comes back below the newest entry.
  - Edits to a recalled entry never change the history.
  - A queued prompt enters history when it is queued.
- **D7 Kill ring.** Kills in a row (word or line deletes) join, in reading order.
  Backspace and Delete of single characters do not kill. The ring lasts for the process,
  across sends.
- **D8 Undo.**
  - Typing is grouped into words (a group ends at whitespace, a cursor move or a 1 s
    pause).
  - A Ctrl+C clear can be undone. A send cannot: the editor's undo history starts afresh
    after each send.
- **D9 Ctrl+R search.** It is incremental: Ctrl+R again goes to an older match, Enter
  puts the match in the editor without sending it, and Esc, Ctrl+G or Ctrl+C cancel and
  restore the draft. While searching, Esc is local, not the interrupt.
- **D10 Paste blocks.**
  - A paste of more than 5 lines or more than 1,000 characters becomes a block, with
    `[pasted N lines]` counting lines without the trailing newline. Shorter pastes are
    inserted as text.
  - The cursor steps over a block as one unit. Backspace after a block deletes it whole,
    and Ctrl+Z brings it back.
  - A paste over 4 MiB is refused with a notice ("save it to a file and use @file").
  - The transcript shows the first 3 lines of a block and "… N more lines", expandable.
  - Recalled from history, a block comes back as a block.
- **D11 Control characters** in pastes and outputs are shown as Unicode control pictures
  (␛, ␇) and never reach the terminal raw. A paste keeps them in the text that is sent.
  Tabs show as spaces to the next multiple of 4 and are sent as tabs.
- **D12 Editor height.** At most 40% of the screen's rows, and at least 3 rows. Wrapped
  rows count toward it.
- **D13 Key config.**
  - A bad key name or a conflict leaves that action's default in place, with a notice
    naming the file, line and key. lxa still starts.
  - When two actions take the same key, the later entry wins and a warning says so.
  - A key whose action moved elsewhere does nothing, unless it is a printable character.
  - Messages and pills name the keys actually bound ("Ctrl+Q again to exit").
- **D14 The new-lines pill** counts rows on screen at the current width ("1 new line",
  "37 new lines").
- **D15 Position.** A "message" is a user prompt or an agent reply (tool lines belong to
  their reply). The position shows while scrolling and for 1.5 s after.
- **D16 Pills.** Reaching the bottom by any means resumes following. The top pill can be
  clicked.
- **D17 Resize.** Following wins. Otherwise the character at the top-left of the view
  stays on the top row.
- **D18 Small terminals.** The smallest layout is 20×6. Below that the screen shows
  "terminal too small". A page step is at least 1 row.
- **D19 Wide content.** Code lines wrap, with a dim `↪` at the start of each continuation.
  A table too wide for the view becomes one `column: value` block per row.
- **D20 Mouse.**
  - The wheel scrolls whichever pane is under the pointer (the editor when it
    overflows).
  - Dragging in the transcript selects text and copies it with OSC 52 on release, without
    the rail or padding. Shift+drag leaves selection to the terminal.
- **D21 Compaction in the transcript.** It shows as the divider of design 9.2, and the
  summary can be expanded below it.
- **D22 Ctrl+O** keeps the same message at the top. The choice is saved per session and
  survives restarts. Earlier thinking is shown too (it comes from the store).
- **D23 Exit.**
  - Idle: the last line is `resume with lxa -c (session <id>)`. Busy:
    `N agent(s) will resume with lxa -c`, in the singular for one.
  - Queued prompts survive exit.
  - Running commands get SIGTERM, then SIGKILL, and are marked interrupted (design 5).
- **D24 Ctrl+D and Ctrl+C** are the same exit key on an empty editor, in either order.
- **D25 `lxa -c`** continues the session in this directory with the latest activity. If
  there is none, it starts a new session and says so (exit 0). A second process on a
  driven session opens it read-only, with "driven by pid N" (design 5).
- **D26 Interrupting.**
  - Esc Esc means two presses within 500 ms. After one Esc, the status line says
    "Esc again to interrupt".
  - It stops the agent in focus and everything it waits on (from the main view, the main
    agent and its subagents; from a subagent's view, that subagent only).
  - Queued prompts are **held**: they are not delivered until the user sends something
    or presses Enter on an empty editor.
- **D27 The queue.**
  - At the end of a turn, all prompts queued with Enter are delivered together, as one
    user turn in order. Alt+Enter prompts go at the next step, before them.
  - Up on an empty editor walks into the queue (newest first) before history. Editing a
    queued prompt takes it out of the queue until it is submitted again, so a delivery
    never catches it half-edited.
  - The queue area shows up to 3 rows, then "+N more". There is no hard limit.
  - Alt+Enter while idle is Enter.
- **D28 Agents and resources.**
  - The sidebar lists every agent with its colour and state. The status line shows the
    agent in focus and "+N working".
  - The memory limits (50 MB target, 100 MB cap) are for the whole process.
  - Huge tool outputs are kept in full, compressed in the store. Views show the head and
    tail with "[N lines hidden]", expandable from the store.
  - Animation runs at 12 fps at most, using under 2% of one core. Idle, nothing is redrawn.

## Triage

| id | decision | where / why |
|---|---|---|
| T-EDIT-01 | adopted | tui_textarea_edit, tuidemo_gate.py |
| T-EDIT-02 | adopted | tui_textarea_edit |
| T-EDIT-03 | adopted | tui_textarea_edit |
| T-EDIT-04 | adopted | tui_textarea_edit |
| T-EDIT-05 | adopted | tui_textarea_edit |
| T-EDIT-06 | adopted | tui_textarea_edit |
| T-EDIT-07 | adopted | tui_textarea_edit, tuidemo_gate.py |
| T-EDIT-08 | adopted | tui_textarea_edit |
| T-EDIT-09 | adopted | tui_textarea_edit |
| T-EDIT-10 | adopted | tui_textarea_edit, tuidemo_gate.py |
| T-EDIT-11 | adopted | tui_textarea_edit, tuidemo_gate.py |
| T-EDIT-12 | adopted | tui_textarea_edit, tuidemo_gate.py |
| T-EDIT-13 | adopted | tui_textarea_edit |
| T-EDIT-14 | adopted | tui_textarea_edit |
| T-EDIT-15 | adopted | tui_textarea_edit |
| T-EDIT-16 | adopted | tui_textarea_edit |
| T-EDIT-17 | adopted | tui_textarea_edit |
| T-EDIT-18 | adopted | tui_textarea_edit |
| T-EDIT-19 | adopted | tui_textarea_edit |
| T-EDIT-20 | adopted | tui_textarea_edit |
| T-EDIT-21 | adopted | tui_textarea_edit |
| T-EDIT-22 | adopted | tui_textarea_edit |
| T-EDIT-23 | adopted | tui_textarea_edit |
| T-EDIT-24 | adopted | tui_textarea_edit |
| T-EDIT-25 | adopted | tui_textarea_edit |
| T-EDIT-26 | adopted | tui_textarea_edit |
| T-EDIT-27 | adopted | tui_textarea_edit |
| T-EDIT-28 | adopted | tui_textarea_edit |
| T-EDIT-29 | adopted | tui_textarea_edit |
| T-EDIT-30 | adopted | tui_textarea_history; still planned: I · L2 (D6) |
| T-EDIT-31 | adopted | tui_textarea_history; still planned: I · L2 (D6) |
| T-EDIT-32 | adopted | tui_textarea_history; still planned: I · L2 (D6) |
| T-EDIT-33 | adopted | tui_textarea_history; still planned: I · L2 (D6) |
| T-EDIT-34 | adopted | tui_textarea_history; still planned: I · L2 (D6) |
| T-EDIT-35 | adopted | tui_textarea_history; still planned: I · L2 (D6) |
| T-EDIT-36 | adopted | tui_textarea_history; still planned: I · L2 (D6) |
| T-EDIT-37 | adopted | tui_textarea_history; still planned: I · L2 (D6) |
| T-EDIT-38 | adopted | tui_textarea_edit, tuidemo_gate.py |
| T-EDIT-39 | adopted | term_keys, tui_textarea_edit |
| T-EDIT-40 | adopted | tui_textarea_edit |
| T-EDIT-41 | adopted | tui_textarea_edit |
| T-EDIT-42 | adopted | tui_textarea_edit |
| T-EDIT-43 | adopted | tui_textarea_edit |
| T-EDIT-44 | adopted | tui_textarea_edit |
| T-EDIT-45 | adopted | tui_textarea_edit |
| T-EDIT-46 | adopted | tui_textarea_edit |
| T-EDIT-47 | adopted | tui_textarea_kill |
| T-EDIT-48 | adopted | tui_textarea_kill |
| T-EDIT-49 | adopted | tui_textarea_kill |
| T-EDIT-50 | adopted | tui_textarea_kill |
| T-EDIT-51 | adopted | tui_textarea_kill |
| T-EDIT-52 | adopted | tui_textarea_kill |
| T-EDIT-53 | adopted | tui_textarea_kill, tuidemo_gate.py |
| T-EDIT-54 | adopted | tui_textarea_kill |
| T-EDIT-55 | adopted | tuidemo_gate.py |
| T-EDIT-56 | adopted | tui_textarea_kill |
| T-EDIT-57 | adopted | tui_textarea_kill |
| T-EDIT-58 | adopted | tui_textarea_kill |
| T-EDIT-59 | adopted | tui_textarea_kill |
| T-EDIT-60 | adopted | tui_textarea_kill |
| T-EDIT-61 | adopted | tui_textarea_history |
| T-EDIT-62 | adopted | tui_textarea_history |
| T-EDIT-63 | adopted | tui_textarea_history |
| T-EDIT-64 | adopted | tui_textarea_history |
| T-EDIT-65 | adopted | tui_textarea_history |
| T-EDIT-66 | adopted | tui_textarea_paste, tuidemo_gate.py |
| T-EDIT-67 | adopted | tui_textarea_paste |
| T-EDIT-68 | adopted | tui_textarea_paste |
| T-EDIT-69 | adopted | tui_textarea_paste |
| T-EDIT-70 | adopted | tui_textarea_paste, tuidemo_gate.py |
| T-EDIT-71 | adopted | tui_textarea_paste, tuidemo_gate.py |
| T-EDIT-72 | adopted | tui_textarea_paste |
| T-EDIT-73 | adopted | tui_textarea_paste |
| T-EDIT-74 | adopted | tui_textarea_paste; still planned: I · L2 memory check (D10; the 20 MB case expects the refusal) |
| T-EDIT-75 | adopted | tui_textarea_history |
| T-EDIT-76 | adopted | tui_textarea_draw |
| T-EDIT-77 | adopted | tui_textarea_draw |
| T-EDIT-78 | adopted | tui_textarea_draw |
| T-EDIT-79 | adopted | tui_textarea_draw |
| T-EDIT-80 | adopted | tui_textarea_draw |
| T-EDIT-81 | adopted | tui_textarea_paste |
| T-EDIT-82 | adopted | tui_textarea_history, tuidemo_gate.py |
| T-EDIT-83 | adopted | tui_textarea_history |
| T-EDIT-84 | adopted | tui_textarea_history |
| T-EDIT-85 | adopted | tui_textarea_history |
| T-EDIT-86 | adopted | tui_textarea_edit |
| T-EDIT-87 | adopted | tui_textarea_edit |
| T-EDIT-88 | adopted | tui_textarea_keys |
| T-EDIT-89 | adopted | tui_textarea_keys; still planned: I · L1 config loading (D13) |
| T-EDIT-90 | adopted | tui_textarea_keys; still planned: I · L1 config loading (D13) |
| T-EDIT-91 | adopted | tui_textarea_keys; still planned: I · L1 config loading (D13) |
| T-EDIT-92 | adopted | tui_textarea_keys; still planned: I · L1 config loading (D13) |
| T-EDIT-93 | adopted | tuidemo_gate.py |
| T-EDIT-94 | adopted | tuidemo_gate.py |
| T-EDIT-95 | adopted | tui_textarea_draw, tuidemo_gate.py |
| T-EDIT-96 | adopted | tuidemo_gate.py |
| T-EDIT-97 | adopted | tui_textarea_draw |
| T-VIEW-01 | planned | I · L1 session-screen golden with a scripted transcript |
| T-VIEW-02 | planned | I · L1 tool-line golden |
| T-VIEW-03 | adopted | tui_text_wide |
| T-VIEW-04 | adopted | tui_text_wide; still planned: I · L2 tmux shows no side effects (D11) |
| T-VIEW-05 | planned | I · L1 footer goldens at 120 and 30 columns |
| T-VIEW-06 | planned | I · L1 footer goldens at 120 and 30 columns |
| T-VIEW-07 | adopted | tui_scroll, tuidemo_gate.py |
| T-VIEW-08 | adopted | tui_scroll |
| T-VIEW-09 | adopted | tui_scroll |
| T-VIEW-10 | adopted | tui_scroll |
| T-VIEW-11 | adopted | tui_scroll |
| T-VIEW-12 | adopted | tui_scroll |
| T-VIEW-13 | adopted | tui_scroll |
| T-VIEW-14 | adopted | tui_scroll |
| T-VIEW-15 | adopted | tui_scroll, tuidemo_gate.py |
| T-VIEW-16 | adopted | tui_textarea_draw |
| T-VIEW-17 | adopted | tui_scroll, tuidemo_gate.py |
| T-VIEW-18 | adopted | tui_scroll |
| T-VIEW-19 | planned | I · L1 key routing between editor and view (D3) |
| T-VIEW-20 | planned | I · L1 key routing between editor and view (D3) |
| T-VIEW-21 | planned | I · L1 key routing between editor and view (D3) |
| T-VIEW-22 | adopted | tui_scroll |
| T-VIEW-23 | adopted | tui_scroll |
| T-VIEW-24 | adopted | tui_scroll |
| T-VIEW-25 | planned | I · L1 with a store-backed source; queued prompts are skipped (they are not in the transcript yet) |
| T-VIEW-26 | adopted | tui_scroll |
| T-VIEW-27 | adopted | tui_scroll, tuidemo_gate.py |
| T-VIEW-28 | adopted | tui_scroll |
| T-VIEW-29 | adopted | tui_scroll |
| T-VIEW-30 | adopted | tui_scroll, tuidemo_gate.py |
| T-VIEW-31 | adopted | tui_scroll |
| T-VIEW-32 | adopted | tui_scroll |
| T-VIEW-33 | adopted | tui_scroll, tuidemo_gate.py |
| T-VIEW-34 | adopted | tui_scroll |
| T-VIEW-35 | adopted | tui_scroll, tuidemo_gate.py |
| T-VIEW-36 | adopted | tui_scroll |
| T-VIEW-37 | adopted | tui_scroll |
| T-VIEW-38 | adopted | tui_scroll |
| T-VIEW-39 | planned | I · L1 store-backed source over compacted segments |
| T-VIEW-40 | planned | I · L1 store-backed source over compacted segments |
| T-VIEW-41 | planned | I · L1 divider golden (D21) |
| T-VIEW-42 | adopted | tui_scroll; still planned: I · L2 on a generated session |
| T-VIEW-43 | planned | I · L2 VmHWM while scrolling a 20,000-message session; the cache bound is in A · L1 |
| T-VIEW-44 | adopted | tui_scroll |
| T-VIEW-45 | adopted | tui_scroll, tuidemo_gate.py |
| T-VIEW-46 | adopted | tui_scroll |
| T-VIEW-47 | adopted | tuidemo_gate.py |
| T-VIEW-48 | adopted | tui_scroll, tuidemo_gate.py |
| T-VIEW-49 | planned | I · L1 view switch keeps the message (D22) |
| T-VIEW-50 | adopted | tui_scroll |
| T-VIEW-51 | planned | I · L2 drag-select; OSC 52 payload checked from tmux (D20) |
| T-VIEW-52 | planned | I · L2 resume a 300-message session; it opens at the bottom |
| T-QUIT-01 | adopted | tui_textarea_keys, tuidemo_gate.py; still planned: I · L2 timing check |
| T-QUIT-02 | adopted | tui_textarea_keys, tuidemo_gate.py; still planned: I · L2 timing check |
| T-QUIT-03 | adopted | tui_textarea_keys; still planned: I · L2 timing check |
| T-QUIT-04 | adopted | tui_textarea_keys; still planned: I · L2 timing check |
| T-QUIT-05 | adopted | tui_textarea_keys |
| T-QUIT-06 | adopted | tui_textarea_keys |
| T-QUIT-07 | planned | I · L2 lxa_gate with the scripted provider (D23) |
| T-QUIT-08 | planned | I · L2 lxa_gate with the scripted provider (D23) |
| T-QUIT-09 | planned | I · L2 lxa_gate with the scripted provider (D23) |
| T-QUIT-10 | planned | I · L2 + C store test: the queue survives exit (D23) |
| T-QUIT-11 | planned | C · kill/resume tests + I · L2 through the UI |
| T-QUIT-12 | planned | C · kill/resume tests + I · L2 through the UI |
| T-QUIT-13 | planned | I · L2 (D25) |
| T-QUIT-14 | planned | I · L2 expect-modes-reset, stty and scrollback checks |
| T-QUIT-15 | planned | I · L2 expect-modes-reset, stty and scrollback checks |
| T-QUIT-16 | planned | I · L2 expect-modes-reset, stty and scrollback checks |
| T-QUIT-17 | planned | I · L2 expect-modes-reset, stty and scrollback checks |
| T-QUIT-18 | planned | C · signal tests + I · L2 (SIGHUP: no terminal left to restore; resume must still work) |
| T-QUIT-19 | planned | C · SIGKILL resume tests + I · L2 |
| T-QUIT-20 | planned | I · L2 with an LXA_FAULT=draw test hook; needs a Lexell panic hook that restores the terminal (to check: Raw's drop on panic) |
| T-QUIT-21 | planned | C · process-group test: the command is gone after exit (D23) |
| T-QUIT-22 | planned | C · one-driver test + I · L2 (D25) |
| T-QUIT-23 | planned | C · one-driver test + I · L2 (D25) |
| T-QUIT-24 | adopted | tui_textarea_keys |
| T-QUIT-25 | adopted | tui_textarea_history |
| T-BUSY-01 | planned | I · L1 status-line goldens + L3 screenshot |
| T-BUSY-02 | planned | I · L1 status-line goldens + L3 screenshot |
| T-BUSY-03 | planned | I · L1 status-line goldens + L3 screenshot |
| T-BUSY-04 | planned | I · L2 CPU time over 60 s of waiting (D28) |
| T-BUSY-05 | planned | I · L2 with a stalling scripted provider |
| T-BUSY-06 | planned | I · L2 + C cancellation test |
| T-BUSY-07 | adopted | tui_busy, tuidemo_gate.py |
| T-BUSY-08 | adopted | tui_busy, tuidemo_gate.py |
| T-BUSY-09 | adopted | term_keys |
| T-BUSY-10 | planned | I · L1 key routing |
| T-BUSY-11 | planned | I · L2 with two agents (D26) |
| T-BUSY-12 | planned | I · L2 typing while streaming |
| T-BUSY-13 | planned | C · inbox delivery test + I · L2 (D27) |
| T-BUSY-14 | planned | C · inbox delivery test + I · L2 (D27) |
| T-BUSY-15 | planned | C · next_step delivery test + I · L2 |
| T-BUSY-16 | planned | C · next_step delivery test + I · L2 |
| T-BUSY-17 | planned | I · L1 (D27) |
| T-BUSY-18 | planned | C · delivery order test |
| T-BUSY-19 | planned | I · L1 |
| T-BUSY-20 | planned | C · inbox edit and delete + I · L1 queue widget (D27) |
| T-BUSY-21 | planned | C · inbox edit and delete + I · L1 queue widget (D27) |
| T-BUSY-22 | planned | C · inbox edit and delete + I · L1 queue widget (D27) |
| T-BUSY-23 | planned | C · inbox edit and delete + I · L1 queue widget (D27) |
| T-BUSY-24 | planned | C · interrupt with a queue + I · L2 (D26) |
| T-BUSY-25 | planned | I · L1 (D6) |
| T-BUSY-26 | planned | I · L1 queue widget + C delivery |
| T-BUSY-27 | planned | I · L1 queue widget (D27) |
| T-BUSY-28 | planned | I · L1 summary and detailed view goldens + L3 screenshots |
| T-BUSY-29 | planned | I · L1 summary and detailed view goldens + L3 screenshots |
| T-BUSY-30 | planned | I · L1 summary and detailed view goldens + L3 screenshots |
| T-BUSY-31 | planned | I · L2 (D22) |
| T-BUSY-32 | planned | I · L1 (D22) |
| T-BUSY-33 | planned | I · L2 |
| T-BUSY-34 | planned | I · L2 |
| T-BUSY-35 | adopted | tui_busy, tuidemo_gate.py |
| T-BUSY-36 | planned | C · retry tests + I · L2 status line with a dropping fake server |
| T-BUSY-37 | planned | I · L2 long soak with the scripted provider (2 h nightly, 5 min in the gate) |
| T-BUSY-38 | planned | I · L2 + C blob storage (D28) |
| T-BUSY-39 | planned | I · L2 with 8 scripted agents (D28) |
| T-BUSY-40 | planned | I · L2 with a fast scripted provider; the renderer frame cap keeps input first |
| T-BUSY-41 | planned | I · L1 |
