Design black-box test scenarios for the terminal user interface of "lxa", a coding agent
that runs full-screen in a terminal (like OpenCode or Claude Code). Area codes: EDIT for
the prompt editor, VIEW for the transcript view, QUIT for quitting, BUSY for typing while
the agent works.

The screen: a transcript of the conversation (user prompts, the agent's replies rendered
from Markdown, one-line tool call summaries, a status line) fills the top; a multi-line
prompt editor sits at the bottom with a coloured left rail; a footer shows the model,
thinking level and context used.

The prompt editor:
- Typing inserts at the cursor. Text may hold any Unicode, including wide CJK characters,
  emoji and combining accents; the cursor moves by whole characters as the user sees them.
- Enter sends the prompt. Shift+Enter, Ctrl+J, or a backslash typed right before Enter
  inserts a new line instead.
- Backspace deletes the character before the cursor, Delete the one at it.
- Left/Right and Ctrl+B/Ctrl+F move by a character; Ctrl+Left/Right and Alt+B/Alt+F by a
  word; Home/End and Ctrl+A/Ctrl+E to the start/end of the current line.
- Up/Down move between lines of a multi-line prompt; on the first line Up shows the
  previous sent prompt from history, on the last line Down the next one.
- Ctrl+W, Alt+Backspace and Ctrl+Backspace delete the word before the cursor; Alt+D and
  Ctrl+Delete the word after; Ctrl+U to the start of the line; Ctrl+K to the end.
- Ctrl+Y pastes back the most recently deleted text. Ctrl+Z (or Ctrl+-) undoes, Ctrl+Shift+Z
  (or Ctrl+.) redoes.
- Ctrl+R searches prompt history.
- Pasting text with the terminal's paste: a paste of many lines shows as one block
  "[pasted N lines]" in the editor and is sent in full.
- The editor grows with its content up to a maximum height, then scrolls inside itself.
- Ctrl+C with text in the editor clears it; the cleared text becomes the newest history
  entry, so Up brings it back.
- Ctrl+D on an empty editor behaves like Ctrl+C; otherwise it deletes the character at the
  cursor.
- Every key binding can be changed in a config file.

The transcript view:
- It can scroll back through the whole session, however long, including parts that were
  compacted (summarised for the model) long ago; those parts are shown greyed.
- PageUp/PageDown scroll a page (the visible height less two lines). Ctrl+Alt+U/Ctrl+Alt+D
  half a page. Ctrl+Up/Ctrl+Down three lines. The mouse wheel three lines per notch.
- Ctrl+Home or Ctrl+G jump to the start of the session. Ctrl+End or Ctrl+Alt+G jump to
  the end. Home/End do the same only when the prompt editor is empty (otherwise they move
  the cursor in the editor).
- Alt+Up/Alt+Down jump to the previous/next prompt the user sent.
- At the bottom, the view follows new output as it streams. Scrolled up, it stays put
  while new output arrives, and a pill at the bottom says "↓ N new lines · Ctrl+End";
  clicking it or pressing Ctrl+End jumps to the bottom and follows again. Away from the
  top, a pill at the top says "↑ top · Ctrl+Home". While scrolling, the pill shows the
  position, e.g. "message 12 of 48".
- When the terminal window is resized, every message is re-wrapped to the new width, and
  the message at the top of the view stays at the top.

Quitting:
- Ctrl+C on an empty editor shows "Ctrl+C again to exit" for 2 seconds; a second Ctrl+C
  within that time exits at once, with no confirmation, even while agents are working.
  Everything resumes next time ("lxa -c"); the last line printed says what will resume,
  e.g. "2 agents will resume with lxa -c".
- After exit the terminal is back to normal: echo, line editing, no mouse reporting, the
  normal screen with the shell's previous contents.

While the agent is busy:
- A Braille spinner and a sweeping bar under the editor animate, and a status line says
  what is happening ("running tests", "reading 3 files").
- Esc pressed twice interrupts the agent.
- The user can keep typing. Enter queues the prompt: it is delivered when the agent's
  current turn finishes. Alt+Enter sends it now: it is delivered at the agent's next step.
  Queued prompts are shown above the editor and can be edited or removed until delivered.
- Ctrl+O toggles between a summary view (a plan of stages with progress and a status
  line) and a detailed view that streams everything, the model's thinking included.

Memory: an active session should stay under 50 MB of RAM and never exceed 100 MB.
