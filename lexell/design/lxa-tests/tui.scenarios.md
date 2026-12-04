## EDIT

### T-EDIT-01: Typed ASCII text appears at the cursor
Given lxa is idle with an empty prompt editor
When the user types `hello world`
Then the editor shows `hello world` on one line with the cursor after `d`
And the transcript does not change
So that basic typing works before any other editing is tested
Kind: happy

### T-EDIT-02: Typing in the middle inserts and does not overwrite
Given the editor holds `helloworld` with the cursor at the end
When the user presses Left 5 times and types a space
Then the editor shows `hello world`
And the cursor sits between the space and `w`
So that edits land where the user put the cursor
Kind: happy

### T-EDIT-03: Wide CJK characters move the cursor one character per keypress
Given the editor holds `日本語abc` with the cursor at the end
When the user presses Left 4 times
Then the cursor is drawn between `本` and `語`, on the column where `語` starts
And no CJK glyph is drawn half-covered or split across the cursor
So that wide characters are treated as whole characters, not as cells
Kind: happy

### T-EDIT-04: A ZWJ emoji sequence is deleted by one Backspace
Given the editor holds `a👨‍👩‍👧b` with the cursor between the family emoji and `b`
When the user presses Backspace once
Then the editor shows `ab`
And no lone person emoji or stray joiner remains
So that the user never sees a broken grapheme left behind
Kind: boundary

### T-EDIT-05: A combining accent moves with its base letter
Given the editor holds `cafe` followed by U+0301 (shown as `café`) and the cursor at the end
When the user presses Left once
Then the cursor is before `é`, not between `e` and the accent
And pressing Delete then leaves `caf`
So that combining marks are never separated from their letter
Kind: boundary

### T-EDIT-06: A flag emoji (regional indicator pair) is one character
Given the editor holds `x🇯🇵y` with the cursor after `x`
When the user presses Right once and then Backspace once
Then the editor shows `xy`
So that pairs that render as one symbol behave as one symbol
Kind: boundary

### T-EDIT-07: Enter sends the prompt
Given the editor holds `list the files`
When the user presses Enter
Then the editor is empty
And `list the files` appears in the transcript as a user prompt
And the agent starts working (spinner visible)
So that the main action of the program works
Kind: happy

### T-EDIT-08: Enter on an empty editor sends nothing
Given lxa is idle with an empty editor
When the user presses Enter
Then no prompt appears in the transcript
And the agent does not start
So that an accidental Enter costs nothing
Kind: boundary
Note: the description does not say this. Assumed nothing is sent.

### T-EDIT-09: Enter on a whitespace-only editor
Given the editor holds three spaces and an empty line made with Shift+Enter
When the user presses Enter
Then no prompt is sent, or the observed behaviour is recorded
So that the user can't send a blank prompt by mistake
Kind: boundary
Note: the description does not say whether whitespace-only prompts are sent, trimmed or refused.

### T-EDIT-10: Shift+Enter inserts a new line
Given the editor holds `first` with the cursor at the end
When the user presses Shift+Enter and types `second`
Then the editor shows two lines, `first` and `second`
And nothing is sent
So that the user can write multi-line prompts
Kind: happy

### T-EDIT-11: Ctrl+J inserts a new line
Given the editor holds `first` with the cursor at the end
When the user presses Ctrl+J and types `second`
Then the editor shows two lines and nothing is sent
So that terminals that cannot report Shift+Enter still have a newline key
Kind: happy

### T-EDIT-12: A backslash right before Enter inserts a new line
Given the editor holds `first\` with the cursor right after the backslash
When the user presses Enter
Then the editor shows `first` and an empty second line with the cursor on it
And the backslash is no longer in the text
And nothing is sent
So that the shell-style continuation works in any terminal
Kind: happy
Note: the description does not say whether the backslash is removed or kept. Assumed removed.

### T-EDIT-13: A backslash that is not right before the cursor does not continue the line
Given the editor holds `a\b` with the cursor at the end
When the user presses Enter
Then the prompt `a\b` is sent with the backslash intact
So that backslashes in paths and regexes are not eaten
Kind: boundary

### T-EDIT-14: A backslash before Enter with the cursor mid-line
Given the editor holds `foo\bar` with the cursor between `\` and `b`
When the user presses Enter
Then the line is split into `foo` and `bar` (backslash consumed), or the prompt is sent whole, and the result is recorded
So that the rule "right before Enter" is pinned down for a cursor that is not at the end
Kind: boundary
Note: "typed right before Enter" may mean "the character before the cursor" or "the last key pressed". The description does not settle which.

### T-EDIT-15: A backslash followed by a trailing space
Given the editor holds `first\ ` (backslash, then a space) with the cursor at the end
When the user presses Enter
Then the prompt is sent, including the backslash
So that only a backslash immediately before the cursor triggers continuation
Kind: boundary

### T-EDIT-16: Two backslashes before Enter
Given the editor holds `path\\` with the cursor at the end
When the user presses Enter
Then the result (new line, or sent as `path\\`, or sent as `path\`) is recorded
So that the escaping rule for a trailing backslash is known
Kind: boundary
Note: the description does not say whether a doubled backslash escapes the continuation.

### T-EDIT-17: Backspace at the start of the text does nothing
Given the editor holds `abc` with the cursor before `a`
When the user presses Backspace
Then the editor still shows `abc` with the cursor before `a`
And nothing is printed to the screen outside the editor (no error, no bell artefact)
So that the edge of the text is safe
Kind: boundary

### T-EDIT-18: Backspace at the start of a line joins it to the line above
Given the editor holds the lines `one` and `two` with the cursor before `t`
When the user presses Backspace
Then the editor shows one line `onetwo` with the cursor between `e` and `t`
So that newlines can be deleted like any other character
Kind: happy

### T-EDIT-19: Delete at the end of a line joins the next line
Given the editor holds the lines `one` and `two` with the cursor after `one`
When the user presses Delete
Then the editor shows `onetwo` with the cursor after `one`
So that Delete mirrors Backspace across lines
Kind: happy

### T-EDIT-20: Delete at the end of the text does nothing
Given the editor holds `abc` with the cursor at the end
When the user presses Delete
Then the editor still shows `abc`
So that the end of the text is safe
Kind: boundary

### T-EDIT-21: Left/Right and Ctrl+B/Ctrl+F are equivalent
Given the editor holds `abcdef` with the cursor at the end
When the user presses Ctrl+B twice, Left once, Ctrl+F once and Right once
Then the cursor is between `e` and `f`
So that the Emacs and arrow bindings move the cursor the same way
Kind: happy

### T-EDIT-22: Left at the start of a line moves to the end of the line above
Given the editor holds the lines `one` and `two` with the cursor before `t`
When the user presses Left
Then the cursor is after `one`, or the observed behaviour is recorded
So that character movement crosses line breaks predictably
Kind: boundary
Note: the description does not say whether Left/Right wrap across lines.

### T-EDIT-23: Left at the start of the text and Right at the end do nothing
Given the editor holds `ab`
When the user presses Home and then Left 3 times, and End and then Right 3 times
Then the cursor ends at the end of `ab`, the text is unchanged, and no history entry appears
So that Left/Right at the edges do not trigger history or other actions
Kind: boundary

### T-EDIT-24: Word movement with Ctrl+Left/Right and Alt+B/Alt+F
Given the editor holds `git commit --amend now` with the cursor at the end
When the user presses Ctrl+Left once
Then the cursor is before `now`
And Alt+B moves it once more to before `amend` (or before `--amend`)
And Alt+F and Ctrl+Right move it forward by the same word boundaries
So that word movement works on both binding sets
Kind: happy
Note: the description does not define a word: whether punctuation such as `--`, `.`, `/` or `_` separates words.

### T-EDIT-25: Word movement over CJK and emoji
Given the editor holds `今日は 良い天気 🌞 ok` with the cursor at the end
When the user presses Ctrl+Left repeatedly until the cursor stops moving
Then each press lands on a character boundary (never inside a wide character or emoji)
And the cursor reaches the start of the text
So that word movement never splits a character
Kind: boundary
Note: word boundaries inside CJK runs are not defined.

### T-EDIT-26: Home/End and Ctrl+A/Ctrl+E act on the current line only
Given the editor holds the lines `alpha`, `beta` and `gamma` with the cursor in the middle of `beta`
When the user presses Home
Then the cursor is before `b`, not at the start of `alpha`
And End and Ctrl+E put it after `beta`, and Ctrl+A before `b`
So that line movement in a multi-line prompt stays on the line
Kind: happy

### T-EDIT-27: Home/End on a soft-wrapped long line
Given the editor holds one line of 300 characters that wraps across 3 rows, with the cursor on the second row
When the user presses Home
Then the cursor goes to the start of the logical line, or to the start of the visible row, and the observed behaviour is recorded
So that the meaning of "line" for wrapped text is pinned down
Kind: boundary
Note: the description does not say whether "line" means a logical line or a displayed row.

### T-EDIT-28: Up/Down move between lines of a multi-line prompt
Given the editor holds the lines `abcdef`, `xy` and `123456` with the cursor after `e` on line 1
When the user presses Down twice
Then the cursor is on line 3, after `5` (the column was kept), or after `y` and then `2`, and the observed behaviour is recorded
And Up moves it back to line 1
So that vertical movement is usable in a prompt
Kind: happy
Note: whether a remembered ("goal") column is kept across a short line is not specified.

### T-EDIT-29: Up/Down over wide characters keep the visual column
Given the editor holds the lines `日本語日本語` and `abcdefghijkl` with the cursor after `g` on line 2 (column 7)
When the user presses Up
Then the cursor lands on a character boundary on line 1 near column 6 or 8, never in the middle of a wide character
So that vertical movement respects display width
Kind: boundary

### T-EDIT-30: Up on the first line shows the previous sent prompt
Given the prompts `first` and `second` were sent in that order
And the editor is empty
When the user presses Up
Then the editor shows `second`
And a second Up shows `first`
So that the user can recall earlier prompts
Kind: happy

### T-EDIT-31: Down on the last line moves forward through history
Given the user has pressed Up twice and the editor shows `first`
When the user presses Down
Then the editor shows `second`
And another Down shows the empty editor (or the draft the user had before pressing Up)
So that history can be walked back to the present
Kind: happy

### T-EDIT-32: A draft survives a trip through history
Given the editor holds the unsent draft `half typed` with the cursor on its only line
And history holds `first`
When the user presses Up and then Down
Then the editor shows `half typed` again
So that browsing history never loses unsent work
Kind: boundary
Note: the description does not say whether the draft is kept.

### T-EDIT-33: Up with no history does nothing
Given a new session with no prompts sent and no history saved
And the editor holds `abc`
When the user presses Up
Then the editor still shows `abc` with the cursor unchanged (or moved to the start of the line)
So that Up never blanks the editor when there is nothing to recall
Kind: boundary

### T-EDIT-34: Up at the oldest history entry does nothing more
Given history holds exactly one prompt and the editor shows it after one Up
When the user presses Up 3 more times
Then the editor still shows that prompt
So that the end of history is a firm stop
Kind: boundary

### T-EDIT-35: A recalled multi-line prompt is navigated by line before history
Given history holds the 3-line prompt `a`/`b`/`c` and an older prompt `old`
And the user pressed Up once, so the editor shows the 3-line prompt with the cursor on its last line, or on its first line (the position is recorded)
When the user presses Up
Then the cursor moves within the recalled prompt until it reaches the first line
And only an Up on the first line shows `old`
So that a recalled multi-line prompt can be edited, not skipped over
Kind: interaction
Note: the cursor position after recalling a multi-line prompt is not specified.

### T-EDIT-36: Editing a recalled prompt does not change history
Given history holds `fix the bug`
When the user presses Up, changes the text to `fix the other bug`, then presses Up and Down to return
Then the original history entry still reads `fix the bug` when it is recalled later
So that history is a faithful record
Kind: boundary
Note: some editors keep in-place edits to history entries until send. The description does not say.

### T-EDIT-37: Prompt history survives a restart
Given prompts `p1` and `p2` were sent and lxa was exited
When lxa is started again (both plain `lxa` and `lxa -c` are tried)
And the user presses Up in the empty editor
Then the observed result (`p2`, or nothing) is recorded for each start mode
So that the user knows whether history is per session or global
Kind: persistence
Note: the description does not say whether history persists, or whether it is shared between projects or sessions.

### T-EDIT-38: Ctrl+W deletes the word before the cursor
Given the editor holds `run the tests` with the cursor at the end
When the user presses Ctrl+W
Then the editor shows `run the ` (or `run the`, and the result is recorded)
So that whole words can be removed quickly
Kind: happy

### T-EDIT-39: Alt+Backspace and Ctrl+Backspace match Ctrl+W
Given three editors each hold `run the tests` with the cursor at the end
When the user presses Ctrl+W in the first, Alt+Backspace in the second and Ctrl+Backspace in the third
Then all three show the same text
So that the alternative bindings are true aliases
Kind: happy
Note: many terminals send the same byte for Ctrl+Backspace as for Backspace. The terminals that are supported are not named.

### T-EDIT-40: Ctrl+W at the start of a line
Given the editor holds the lines `one two` and `three` with the cursor before `t` of `three`
When the user presses Ctrl+W
Then the line break, or `two` and the line break, is removed, and the result is recorded
So that word deletion across a line break is defined
Kind: boundary

### T-EDIT-41: Ctrl+W on trailing spaces
Given the editor holds `word    ` (four trailing spaces) with the cursor at the end
When the user presses Ctrl+W
Then the editor is empty (the spaces and the word are both deleted), or the result is recorded
So that the behaviour matches what shell users expect
Kind: boundary

### T-EDIT-42: Alt+D and Ctrl+Delete delete the word after the cursor
Given two editors each hold `run the tests` with the cursor before `the`
When the user presses Alt+D in one and Ctrl+Delete in the other
Then both show `run  tests` (or `run tests`) and match each other
So that forward word deletion works on both bindings
Kind: happy

### T-EDIT-43: Alt+D at the end of the text does nothing
Given the editor holds `abc` with the cursor at the end
When the user presses Alt+D
Then the editor still shows `abc`
So that forward deletion at the edge is safe
Kind: boundary

### T-EDIT-44: Ctrl+U deletes to the start of the current line only
Given the editor holds the lines `keep this` and `drop this part` with the cursor before `part`
When the user presses Ctrl+U
Then line 1 is still `keep this` and line 2 is `part`
So that Ctrl+U does not wipe a whole multi-line prompt
Kind: happy

### T-EDIT-45: Ctrl+K deletes to the end of the current line only
Given the editor holds the lines `keep that` and `next` with the cursor before `that`
When the user presses Ctrl+K
Then line 1 is `keep ` and line 2 is still `next`
So that Ctrl+K is limited to the line
Kind: happy

### T-EDIT-46: Ctrl+K at the end of a line
Given the editor holds the lines `one` and `two` with the cursor after `one`
When the user presses Ctrl+K
Then the lines are joined to `onetwo` (Emacs style) or nothing happens, and the result is recorded
So that the edge case is pinned down
Kind: boundary

### T-EDIT-47: Ctrl+Y pastes back the most recently deleted text
Given the editor holds `alpha beta` with the cursor at the end
When the user presses Ctrl+W, moves to the start with Home and presses Ctrl+Y
Then the editor shows `betaalpha ` (the deleted word is inserted at the cursor)
So that deleted text can be moved
Kind: happy

### T-EDIT-48: Ctrl+Y returns only the most recent deletion
Given the user deleted `one` with Ctrl+W and then `two` with Ctrl+K
When the user presses Ctrl+Y
Then `two` is inserted, not `one`
So that "most recently deleted" is honoured
Kind: boundary

### T-EDIT-49: Consecutive word deletions together
Given the editor holds `a b c` with the cursor at the end
When the user presses Ctrl+W three times in a row and then Ctrl+Y
Then the editor shows `a b c` (the deletions were joined) or only `a ` (only the last deletion), and the result is recorded
So that the user knows whether repeated deletes build up one piece of text
Kind: boundary
Note: the description does not say whether consecutive deletions are joined.

### T-EDIT-50: Ctrl+Y does not return text removed by Backspace or Delete
Given the user deleted `xyz` with three Backspaces and has made no word or line deletion
When the user presses Ctrl+Y
Then nothing is inserted, or `xyz` / `z` is inserted, and the result is recorded
So that the meaning of "deleted text" is pinned down
Kind: boundary
Note: it is unclear whether single-character deletes count as deleted text.

### T-EDIT-51: Ctrl+Y with nothing deleted yet
Given a fresh session in which nothing has been deleted
When the user presses Ctrl+Y
Then the editor is unchanged and no error appears
So that an unused key is harmless
Kind: boundary

### T-EDIT-52: Deleted text is kept across sends
Given the user deleted `secret` with Ctrl+W, then typed and sent another prompt
When the user presses Ctrl+Y in the now-empty editor
Then the result (`secret` is inserted, or nothing) is recorded
So that the lifetime of the deleted text is known
Kind: persistence
Note: the description does not say whether deleted text outlives a send or a restart.

### T-EDIT-53: Ctrl+Z undoes and Ctrl+Shift+Z redoes
Given the user typed `hello`, then pressed Ctrl+W
When the user presses Ctrl+Z
Then the editor shows `hello` again
And Ctrl+Shift+Z makes it empty again
So that mistakes can be undone and the undo can be taken back
Kind: happy

### T-EDIT-54: Ctrl+- and Ctrl+. are aliases for undo and redo
Given the user typed `hello` and then pressed Ctrl+W
When the user presses Ctrl+- and then Ctrl+.
Then the editor shows `hello` after Ctrl+- and is empty after Ctrl+.
So that terminals without Ctrl+Shift+Z have a redo key
Kind: happy

### T-EDIT-55: Ctrl+Z does not suspend the program
Given lxa is running in a job-control shell
When the user presses Ctrl+Z
Then lxa stays in the foreground and on screen, and the shell prompt does not appear
So that the rebound key does not suddenly stop the program
Kind: error

### T-EDIT-56: Undo step size for typing
Given an empty editor
When the user types `one two three` without pausing and presses Ctrl+Z once
Then the editor shows a recorded result: empty, `one two `, or `one two thre`
So that the user knows how much one undo removes
Kind: boundary
Note: undo granularity (per character, per word, per pause) is not specified.

### T-EDIT-57: Undo past the first change does nothing more
Given the user typed `a` and pressed Ctrl+Z, so the editor is empty
When the user presses Ctrl+Z 5 more times
Then the editor stays empty and the transcript is unchanged
So that the start of undo history is safe
Kind: boundary

### T-EDIT-58: A new edit after undo clears redo
Given the user typed `abc`, pressed Ctrl+W, then Ctrl+Z (editor shows `abc`)
When the user types `d` and then presses Ctrl+Shift+Z
Then the editor shows `abcd`
So that redo never applies a change to text it does not fit
Kind: boundary

### T-EDIT-59: Undo after sending a prompt
Given the user sent `deploy now` and the editor is empty
When the user presses Ctrl+Z
Then the editor stays empty, or `deploy now` comes back without being sent again, and the result is recorded
And in no case is the prompt sent a second time or taken back from the agent
So that undo can never cause a second send
Kind: interaction
Note: whether undo history spans a send is not specified.

### T-EDIT-60: Undo after Ctrl+C clears the editor
Given the editor holds `long careful prompt`
When the user presses Ctrl+C, and then Ctrl+Z
Then the editor shows `long careful prompt` again, or stays empty, and the result is recorded
So that the user knows whether undo also restores text cleared by Ctrl+C (Up always does, T-EDIT-73)
Kind: interaction

### T-EDIT-61: Ctrl+R finds a past prompt by substring
Given history holds `run unit tests`, `fix lint` and `run e2e tests`
When the user presses Ctrl+R and types `unit`
Then the search shows `run unit tests` as the match
And accepting the match puts `run unit tests` in the editor without sending it, unless the user presses Enter and that is defined to send
So that old prompts can be found without scrolling through them
Kind: happy
Note: the key that accepts the match, and whether Enter accepts or sends, are not specified.

### T-EDIT-62: Repeated Ctrl+R steps to older matches
Given history holds `run unit tests` (older) and `run e2e tests` (newer)
When the user presses Ctrl+R, types `run`, and presses Ctrl+R again
Then the first match shown is `run e2e tests` and the second is `run unit tests`
So that every match can be reached
Kind: happy

### T-EDIT-63: Ctrl+R with no match
Given history does not contain `zzz`
When the user presses Ctrl+R and types `zzz`
Then the search shows that nothing matches (for example "no match")
And the editor's earlier draft is not lost
So that a failed search is visible and harmless
Kind: error

### T-EDIT-64: Cancelling Ctrl+R restores the draft
Given the editor holds the draft `my draft`
When the user presses Ctrl+R, types `run`, and cancels (Esc or Ctrl+G)
Then the editor shows `my draft` with the cursor where it was
So that searching does not destroy unsent work
Kind: interaction
Note: the cancel key is not specified. Esc may clash with the double-Esc interrupt, and Ctrl+G with "jump to start".

### T-EDIT-65: Ctrl+R matches Unicode and multi-line prompts
Given history holds a 3-line prompt whose second line contains `日本`
When the user presses Ctrl+R and types `日本`
Then that prompt is found, and accepting it puts all 3 lines in the editor
So that search works on any text the user can type
Kind: boundary

### T-EDIT-66: A multi-line paste is shown as a block
Given an empty editor in a terminal with bracketed paste
When the user pastes 40 lines of text
Then the editor shows a single `[pasted 40 lines]` block and the cursor after it
And the editor does not grow to 40 rows
So that big pastes do not swamp the editor
Kind: happy

### T-EDIT-67: The pasted block is sent in full
Given the editor holds `look at this:`, a newline, and a `[pasted 40 lines]` block
When the user presses Enter
Then the prompt sent to the agent contains all 40 lines exactly, byte for byte, after `look at this:`
And the transcript shows the prompt (either the full lines or the block label, and the choice is recorded)
So that what the agent receives is what the user pasted
Kind: happy
Note: whether the transcript shows the full paste or the label is not specified.

### T-EDIT-68: Paste of one line is inserted as text
Given the editor holds `x` with the cursor at the end
When the user pastes `hello`
Then the editor shows `xhello` as plain, editable text, not as a block
So that short pastes stay editable
Kind: boundary
Note: the line count at which a paste becomes a block is not specified.

### T-EDIT-69: The line-count limit for a paste block
Given an empty editor
When the user pastes 2 lines, then (fresh editor) 3 lines, then 10 lines, then (fresh editor) 2 lines ending in a newline
Then for each paste it is recorded whether a block appears, and N matches the number of lines pasted
And a trailing newline is counted in a recorded way (`[pasted 2 lines]` or `[pasted 3 lines]`)
So that "many lines" is pinned to a number and the count is accurate
Kind: boundary
Note: the description does not say what "many" means or how a trailing newline is counted.

### T-EDIT-70: Newlines in a paste do not send
Given an empty editor
When the user pastes `ls\nrm -rf build\n`
Then nothing is sent, and the text (or a block) sits in the editor until the user presses Enter
So that a paste can never run a prompt by itself
Kind: error

### T-EDIT-71: Control characters and escape sequences in a paste are made harmless
Given an empty editor
When the user pastes text containing ESC `[2J`, a bell, a backspace byte and a `\r`
Then the screen is not cleared, the bell does not ring, and the editor shows the bytes in a visible, safe form (or drops them, and the result is recorded)
So that pasted junk can't corrupt the display or fake key presses
Kind: error

### T-EDIT-72: Editing around a paste block
Given the editor holds `a`, a `[pasted 40 lines]` block and `b`, with the cursor after `b`
When the user presses Left twice
Then the cursor lands before the block (it moves over the block as one unit)
And Backspace right after the block removes the whole block, or opens it, and the result is recorded
And Ctrl+Z then brings the block back intact
So that a block can't be half-deleted by accident
Kind: boundary
Note: whether a block can be expanded or edited is not specified.

### T-EDIT-73: Two paste blocks in one prompt keep their order
Given the user pasted block A (10 lines), typed `then`, and pasted block B (20 lines)
When the user presses Enter
Then the prompt sent contains A, then `then`, then B in that order, all in full
So that several pastes in one prompt stay correct
Kind: happy

### T-EDIT-74: A very large paste
Given an empty editor
When the user pastes 200,000 lines (about 20 MB)
Then the editor shows `[pasted 200000 lines]` within 2 seconds
And typing stays responsive (each key appears within 50 ms)
And lxa's resident memory stays under 100 MB
And the outcome of sending it (sent in full, or a clear error that it is too large) is recorded
So that a large paste can't freeze or crash the program
Kind: resource
Note: the description does not set a size limit on a prompt.

### T-EDIT-75: Recalling a prompt that held a paste block
Given the user sent a prompt holding a `[pasted 40 lines]` block
When the user presses Up
Then the editor shows the same block again (not 40 raw lines), and sending it again sends all 40 lines
So that history keeps pastes intact
Kind: persistence

### T-EDIT-76: The editor grows with its content up to a maximum height
Given an empty editor one row tall
When the user adds lines with Shift+Enter one at a time
Then the editor grows by one row per line and the transcript area shrinks by the same amount
And once the maximum height is reached, more lines do not make it taller
So that the editor uses space only as needed
Kind: happy
Note: the maximum height (in rows, or as a share of the screen) is not specified.

### T-EDIT-77: The editor scrolls to keep the cursor visible
Given the editor holds more lines than its maximum height, with the cursor on the last line
When the user presses Up until the cursor reaches line 1, then presses Down back to the last line
Then the cursor is visible on screen after every key press
And the coloured rail stays on every visible editor row
So that the user can always see where they are typing
Kind: boundary

### T-EDIT-78: The editor shrinks when content is removed
Given the editor is at its maximum height
When the user presses Ctrl+C to clear it
Then the editor returns to one row and the transcript takes back the space
So that the screen layout recovers
Kind: boundary

### T-EDIT-79: Long lines wrap inside the editor
Given the terminal is 80 columns wide
When the user types one 250-character line with no spaces
Then the line wraps over 4 rows inside the editor without running into the rail or off screen
And the editor grows to 4 rows (or the result is recorded)
So that long words and URLs stay visible
Kind: boundary

### T-EDIT-80: A wide character at the wrap point
Given the editor's text area is N columns wide
When the user types N−1 ASCII characters followed by `漢`
Then `漢` moves whole to the next row; no half glyph is drawn at the edge
So that wrapping respects character width
Kind: boundary

### T-EDIT-81: Tab characters
Given an empty editor
When the user pastes a single line containing tab characters
Then the tabs are shown as a known width or as spaces, the cursor lines up with the text after them, and the prompt sent contains real tab characters
So that pasted code keeps its indentation
Kind: boundary
Note: whether Tab typed as a key inserts a tab, completes or moves focus is not described.

### T-EDIT-82: Ctrl+C with text clears it
Given the editor holds `draft text`
When the user presses Ctrl+C
Then the editor is empty
And no "Ctrl+C again to exit" message appears
So that clearing and quitting are separate actions
Kind: happy

### T-EDIT-83: Text cleared by Ctrl+C becomes the newest history entry
Given history holds `older` and the editor holds `draft text`
When the user presses Ctrl+C and then Up
Then the editor shows `draft text`
And another Up shows `older`
So that an accidental clear can be undone
Kind: happy

### T-EDIT-84: Ctrl+C clears a multi-line prompt and a paste block
Given the editor holds 3 lines and a `[pasted 50 lines]` block
When the user presses Ctrl+C and then Up
Then the editor shows the same 3 lines and the block
So that a recovered clear is exact
Kind: boundary

### T-EDIT-85: Ctrl+C on whitespace-only text
Given the editor holds only spaces
When the user presses Ctrl+C
Then either the editor is cleared and no history entry is added, or the exit message is shown, and the result is recorded
So that whitespace does not litter history or block quitting
Kind: boundary
Note: the description does not say whether whitespace counts as "text in the editor".

### T-EDIT-86: Ctrl+D with text deletes the character at the cursor
Given the editor holds `abc` with the cursor before `b`
When the user presses Ctrl+D
Then the editor shows `ac`
So that Ctrl+D works as forward delete
Kind: happy

### T-EDIT-87: Ctrl+D at the end of non-empty text does not quit
Given the editor holds `abc` with the cursor at the end
When the user presses Ctrl+D
Then the editor still shows `abc`
And no exit message appears
So that Ctrl+D only acts as Ctrl+C when the editor is truly empty
Kind: boundary

### T-EDIT-88: Ctrl+D on an empty editor shows the exit message
Given the editor is empty
When the user presses Ctrl+D
Then the "Ctrl+C again to exit" message appears (or a Ctrl+D version of it)
So that Ctrl+D works as Ctrl+C on an empty editor
Kind: happy

### T-EDIT-89: Changing the send key in the config file
Given the config file binds "send" to Ctrl+S and removes Enter from it
When lxa starts and the user types `hi` and presses Enter, then Ctrl+S
Then Enter does not send (it inserts a new line, or does nothing, and the result is recorded)
And Ctrl+S sends `hi`
So that key bindings really can be changed
Kind: happy
Note: what a key does once its default action is moved elsewhere is not specified.

### T-EDIT-90: A bad key name in the config file
Given the config file binds "undo" to `Ctrl+Bogus`
When lxa starts
Then a message names the config file, the line or entry, and the bad key
And lxa either refuses to start (non-zero exit) or starts with the default binding, and the result is recorded
So that a typo in the config is found, not ignored
Kind: error

### T-EDIT-91: Two actions bound to the same key
Given the config file binds both "undo" and "clear" to Ctrl+L
When lxa starts
Then a warning or error reports the conflict, or the precedence is documented and observed
So that a binding never does something the user does not expect
Kind: error

### T-EDIT-92: Malformed or missing config file
Given (a) no config file exists, and (b) the config file is not valid syntax
When lxa starts in each case
Then in (a) the default bindings are used without a message
And in (b) a message gives the file and the location of the syntax error
So that bad config is never silently half-applied
Kind: error

### T-EDIT-93: Rebinding a terminal-reserved or unrepresentable key
Given the config file binds "send" to Ctrl+Shift+Enter, and lxa runs in a terminal without the extended keyboard protocol
When the user presses Ctrl+Shift+Enter
Then lxa sends, or it warned at startup that the key can't be detected in this terminal, and the result is recorded
So that a binding the terminal can't deliver does not fail silently
Kind: error

### T-EDIT-94: Shift+Enter in a terminal without the extended keyboard protocol
Given lxa runs in a terminal that sends the same byte for Enter and Shift+Enter
When the user presses Shift+Enter with text in the editor
Then the outcome (prompt sent, or new line inserted) is recorded
And Ctrl+J and backslash+Enter still insert a new line
So that every terminal has a working way to insert a new line
Kind: interaction

### T-EDIT-95: Terminal resize while editing keeps the cursor on the same character
Given the editor holds 3 wrapped lines with the cursor in the middle of a word on line 2
When the terminal is resized from 120 to 50 columns
Then the text rewraps, the cursor is still before the same character, and no text is lost
So that resizing does not move the edit point
Kind: interaction

### T-EDIT-96: Keystroke latency on an idle session
Given lxa is idle
When the user types 200 characters at 20 keys per second
Then every character is drawn within 30 ms of its key press, and none are dropped or reordered
So that the editor feels immediate
Kind: resource

### T-EDIT-97: The editor rail is visible on every row
Given the editor holds 1 line, then 5 lines, then more than the maximum height
When the user scrolls the editor
Then every row of the editor has the coloured left rail and nothing else draws in the rail's column
So that the prompt area is always clearly marked
Kind: ux

## VIEW

### T-VIEW-01: The transcript shows each kind of entry
Given a session in which the user sent a prompt and the agent replied with a heading, a bullet list, a fenced code block and bold text, and ran 2 tools
When the user looks at the transcript
Then the prompt is shown as a user prompt, the reply is rendered (no raw `#`, `**` or code fences visible), each tool call is a one-line summary, and a status line is present
So that the conversation is readable at a glance
Kind: happy

### T-VIEW-02: A tool call summary stays on one line
Given the agent runs a shell command 500 characters long with embedded new lines
When the call appears in the transcript
Then its summary takes exactly one row at the current width, cut short with a visible marker (for example `…`)
So that tool calls do not crowd the transcript
Kind: boundary

### T-VIEW-03: Wide Markdown content
Given the agent replies with a code block whose lines are 200 characters and a table with 12 columns, in an 80-column terminal
When the reply is shown
Then the code lines are wrapped or cut with a marker (the choice is recorded), the table is readable or falls back to a recorded form, and nothing is drawn past the right edge
So that wide content never breaks the layout
Kind: boundary
Note: the description does not say how wide code or tables are handled.

### T-VIEW-04: Escape sequences in agent or tool output are made harmless
Given a tool's output contains ESC `[2J`, ESC `]0;title BEL`, and ESC `[?1049l`
When the output is shown in the detailed view
Then the screen is not cleared, the window title does not change, the alternate screen is not left, and the bytes appear in a visible, escaped form or are dropped
So that a hostile or noisy program can't break the terminal
Kind: error

### T-VIEW-05: The footer shows the model, thinking level and context used
Given a session with a model and thinking level selected
When the user sends a prompt and the turn ends
Then the footer shows the model name, the thinking level and the context used
And the context figure goes up after the turn
So that the user can see their budget
Kind: happy

### T-VIEW-06: The footer at a narrow width
Given the terminal is 30 columns wide
When the footer is drawn
Then it fits on its line(s) without overflow, and the context figure is still shown (other parts may be shortened)
So that the most important figure is never lost
Kind: boundary
Note: the order in which footer parts are dropped is not specified.

### T-VIEW-07: PageUp scrolls by the visible height less two lines
Given a transcript of 500 rows, a transcript area 40 rows tall, and the view at the bottom
When the user presses PageUp
Then the view moves up exactly 38 rows: the 2 rows that were at the top are now the 2 rows at the bottom
So that context carries over between pages
Kind: happy

### T-VIEW-08: PageDown scrolls by the visible height less two lines
Given the view of T-VIEW-07 after 3 PageUps
When the user presses PageDown
Then the view moves down exactly 38 rows
So that paging is symmetric
Kind: happy

### T-VIEW-09: PageUp near the top stops at the first line
Given the view is 10 rows below the start of a 500-row transcript in a 40-row area
When the user presses PageUp
Then the view shows the first row of the session at the top, not empty space above it
And another PageUp does not move the view
So that scrolling has a firm top
Kind: boundary

### T-VIEW-10: PageDown at the bottom does nothing
Given the view is at the bottom and following
When the user presses PageDown
Then the view does not move, and it still follows new output
So that a stray PageDown can't stop following
Kind: boundary

### T-VIEW-11: The page size follows the editor's height
Given the transcript area is 40 rows with a one-row editor
When the user makes the editor 6 rows tall (the area shrinks to 35) and presses PageUp
Then the view moves 33 rows
So that "visible height" means the height actually visible now
Kind: interaction

### T-VIEW-12: The page step at very small heights
Given the transcript area is 2 rows (and then 1, then 3)
When the user presses PageUp
Then the view moves at least 1 row up in every case, never 0 or a negative amount
So that paging works in a tiny window
Kind: boundary
Note: the description gives no minimum step for very small heights.

### T-VIEW-13: Ctrl+Alt+U/Ctrl+Alt+D scroll half a page
Given the transcript area is 40 rows (and then 41)
When the user presses Ctrl+Alt+U, then Ctrl+Alt+D
Then each moves 20 rows (and for 41 rows, a recorded 20 or 21, the same both ways)
So that half-page scrolling is exact and reversible
Kind: happy
Note: "half a page" may mean half of the visible height or half of the PageUp step. Rounding is not given.

### T-VIEW-14: Ctrl+Up/Ctrl+Down scroll three lines
Given the view is in the middle of a long transcript
When the user presses Ctrl+Up once and Ctrl+Down twice
Then the view moves up 3 rows and then down 6 rows
So that fine scrolling works from the keyboard
Kind: happy

### T-VIEW-15: The mouse wheel scrolls three lines per notch
Given the view is in the middle of a long transcript
When the user turns the wheel up 1 notch, then 5 notches quickly
Then the view moves up 3 rows, then up 15 more, with no notches lost
So that mouse scrolling is predictable
Kind: happy

### T-VIEW-16: The wheel over the editor
Given the editor is at its maximum height with content scrolled inside it, and the transcript is long
When the user turns the wheel with the pointer over the editor
Then either the editor or the transcript scrolls (the choice is recorded), and not both
So that the wheel acts on one thing at a time
Kind: interaction
Note: the description does not say whether the wheel can scroll the editor.

### T-VIEW-17: Ctrl+Home and Ctrl+G jump to the start
Given the view is at the bottom of a long session
When the user presses Ctrl+Home (and in a second run, Ctrl+G)
Then the first row of the session is at the top of the view
So that the start of a session is one key away
Kind: happy

### T-VIEW-18: Ctrl+End and Ctrl+Alt+G jump to the end and follow
Given the view is at the start of a session while the agent is streaming
When the user presses Ctrl+End (and in a second run, Ctrl+Alt+G)
Then the newest row is at the bottom, and the view keeps following new output
So that getting back to live output is one key
Kind: happy

### T-VIEW-19: Home/End scroll the transcript when the editor is empty
Given the editor is empty and the view is in the middle of the transcript
When the user presses Home, then End
Then Home jumps to the start of the session and End to the end, and End starts following again
So that the short keys work when there is nothing to edit
Kind: happy

### T-VIEW-20: Home/End move the cursor when the editor has text
Given the editor holds `abc` with the cursor in the middle, and the view is in the middle of the transcript
When the user presses Home
Then the cursor goes to the start of `abc` and the transcript does not move
So that editing keys never scroll away from what the user is reading
Kind: interaction

### T-VIEW-21: Home/End with a whitespace-only editor
Given the editor holds only a space
When the user presses Home
Then the result (cursor moves, or the transcript jumps to the start) is recorded
So that "empty" is defined for this rule
Kind: boundary

### T-VIEW-22: Alt+Up/Alt+Down jump between the user's prompts
Given a session with 5 prompts and the view at the bottom
When the user presses Alt+Up twice
Then the 4th prompt and then the 3rd prompt is at the top of the view (or at a recorded fixed position)
And Alt+Down brings back the 4th
So that the user can step through the conversation by their own turns
Kind: happy

### T-VIEW-23: Alt+Up at the first prompt and Alt+Down after the last
Given the view shows the first prompt
When the user presses Alt+Up
Then the view does not move (or moves to the start of the session; the result is recorded)
And from the last prompt, Alt+Down goes to the bottom and starts following, or does nothing, and the result is recorded
So that the ends of prompt navigation are defined
Kind: boundary

### T-VIEW-24: Alt+Up with the editor holding text
Given the editor holds 3 lines with the cursor on line 2
When the user presses Alt+Up
Then the transcript jumps to the previous prompt and the cursor stays on line 2
So that Alt+Up is never taken by the editor's Up
Kind: interaction

### T-VIEW-25: Alt+Up includes prompts in compacted parts and queued prompts
Given the first 3 prompts are in a compacted (greyed) part and 1 prompt is queued but not delivered
When the user presses Alt+Up from the bottom until the view stops moving
Then the view lands on every delivered prompt, including the greyed ones
And the queued prompt is skipped, or is included, and the result is recorded
So that navigation reaches the whole session
Kind: interaction

### T-VIEW-26: At the bottom, the view follows streaming output
Given the view is at the bottom and the agent is streaming a long reply
When 200 new rows arrive
Then the newest row is always visible at the bottom, and no "new lines" pill appears
So that the user can watch the agent work without touching a key
Kind: happy

### T-VIEW-27: Scrolled up, the view stays put and counts new lines
Given the view is scrolled up by 100 rows while the agent streams
When 37 new rows arrive
Then the rows on screen do not move
And a pill at the bottom says `↓ 37 new lines · Ctrl+End`, and the number rises as more arrive
So that reading earlier output is not disturbed
Kind: happy

### T-VIEW-28: The pill counts one line
Given the view is scrolled up
When exactly 1 new row arrives
Then the pill says `↓ 1 new line · Ctrl+End` (singular), or the exact text is recorded
So that the pill reads correctly
Kind: boundary
Note: singular wording is not specified.

### T-VIEW-29: What the pill counts
Given the view is scrolled up in an 80-column terminal
When the agent adds one 400-character paragraph (one logical line that wraps to 5 rows)
Then the pill shows 1 or 5 and the choice is recorded
And after the terminal is resized, the count stays consistent with that choice
So that the number means something stable
Kind: boundary
Note: the description does not say whether "lines" means rows on screen or lines of output.

### T-VIEW-30: Clicking the pill jumps to the bottom and follows
Given the "↓ N new lines" pill is shown
When the user clicks it
Then the view jumps to the bottom, the pill disappears, and new output is followed again
So that the mouse offers the same way back as the keyboard
Kind: happy

### T-VIEW-31: Scrolling down by hand to the bottom resumes following
Given the view is 6 rows above the bottom, the pill is shown, and output is streaming
When the user presses Ctrl+Down twice (or turns the wheel 2 notches)
Then once the bottom is reached, the pill disappears and the view follows new output
So that the user does not have to know Ctrl+End
Kind: boundary
Note: the description only names Ctrl+End and the click. Assumed reaching the bottom by scrolling also resumes following.

### T-VIEW-32: Scrolling up one line stops following
Given the view is at the bottom and following streaming output
When the user presses Ctrl+Up once
Then the view stays at its new position as output arrives, and the pill appears
So that any upward scroll means "let me read"
Kind: boundary

### T-VIEW-33: The top pill shows away from the top
Given a transcript taller than the view
When the view is at the top
Then no `↑ top · Ctrl+Home` pill is shown
And after one Ctrl+Down, the pill is shown at the top
So that the pill appears exactly when it is useful
Kind: boundary

### T-VIEW-34: No pills when the whole session fits on screen
Given a transcript shorter than the view
When the user presses PageUp, Ctrl+Home and turns the wheel
Then the view does not move and no pill appears
So that a short session looks clean
Kind: boundary

### T-VIEW-35: The top pill and the bottom pill together
Given the view is in the middle of a long transcript with new output pending
When the screen is drawn
Then both pills are visible and neither covers the other or the editor
And clicking the top pill jumps to the start (or does nothing, and the result is recorded)
So that the pills can be read and used together
Kind: interaction
Note: the description does not say whether the top pill can be clicked.

### T-VIEW-36: Position shown while scrolling
Given a session of 48 messages
When the user scrolls so that the 12th message is at the top of the view
Then the pill shows `message 12 of 48`
And after scrolling stops, the pill returns to its usual text after a recorded delay (or keeps the position)
So that the user knows where they are in a long session
Kind: happy
Note: what counts as a message (prompts only, replies, tool calls) and how long the position stays visible are not specified.

### T-VIEW-37: Position on a one-message session
Given a session of exactly 1 long message (taller than the view)
When the user scrolls within it
Then the pill shows `message 1 of 1`
So that the counter is correct at its smallest
Kind: boundary

### T-VIEW-38: The message count grows while scrolled
Given the view shows `message 12 of 48` and the agent adds 2 messages
When the user scrolls again
Then the pill shows `of 50`
So that the total stays live
Kind: interaction

### T-VIEW-39: Compacted parts are shown greyed and in full
Given a session long enough to have been compacted once
When the user jumps to the start of the session
Then every message from before the compaction is present in full (prompts, replies, tool lines), drawn greyed
And messages after the compaction are drawn in normal colours
So that compaction never hides history from the user
Kind: happy

### T-VIEW-40: Several compactions
Given a session compacted 5 times
When the user scrolls from the start to the end
Then all 5 compacted parts are greyed, the rest is not, and no message is shown twice or missing
So that repeated compaction keeps history in one piece
Kind: boundary

### T-VIEW-41: Is the compaction summary shown?
Given a session that has been compacted
When the user scrolls to the point of compaction
Then the presence and look of any marker or summary is recorded
So that the user can tell where compaction happened
Kind: ux
Note: the description does not say whether the summary the model saw is shown.

### T-VIEW-42: A very long session scrolls smoothly
Given a session of 20,000 messages and 2,000,000 rows (including compacted parts)
When the user presses Ctrl+Home, then Ctrl+End, then holds PageUp for 5 seconds
Then each jump is drawn within 100 ms, held PageUp draws at least 30 frames per second, and no key is lost
So that "however long" holds in practice
Kind: resource

### T-VIEW-43: Memory on a very long session
Given the session of T-VIEW-42 is open and idle
When the user scrolls through the whole session from start to end
Then lxa's resident memory stays under 50 MB throughout and never goes over 100 MB
And memory falls back after the scroll (it does not keep growing with what was viewed)
So that long sessions don't use up the machine
Kind: resource

### T-VIEW-44: Resize rewraps every message
Given a session with long paragraphs, code blocks and wide characters at 120 columns
When the terminal is resized to 60 columns
Then every message, including those far above the view and in compacted parts, is wrapped to 60 columns when scrolled to
And no row is wider than 60 columns, and no wide character is split
So that the whole transcript fits the new size
Kind: happy

### T-VIEW-45: Resize keeps the message at the top of the view
Given message 30 is at the top of the view at 120 columns
When the terminal is resized to 60 columns, then to 200 columns
Then message 30 is at the top of the view after each resize
So that the user does not lose their place
Kind: happy
Note: if the top message started part-way through, the description does not say whether the same row within it is kept or its start is shown.

### T-VIEW-46: Resize while following stays at the bottom
Given the view is at the bottom and following streaming output
When the terminal is resized
Then the view is still at the bottom and still following
So that resizing does not stop live output
Kind: interaction
Note: this may clash with "the message at the top stays at the top". Assumed following wins.

### T-VIEW-47: Rapid repeated resizing
Given a long session
When the window is resized 50 times in 2 seconds (dragging a window edge)
Then the final screen matches a fresh draw at the final size, and no fragments of older layouts remain
And input stays responsive during the drag
So that dragging a window is smooth and leaves no mess
Kind: resource

### T-VIEW-48: A very small terminal
Given lxa is running
When the terminal is resized to 20×5, then 10×3, then 1×1, and back to 120×40
Then lxa does not crash, shows a recorded "too small" message or a squashed but valid layout, and draws correctly again at 120×40
So that a tiny window is survivable
Kind: boundary
Note: no minimum size is given.

### T-VIEW-49: Scroll position when switching to the detailed view
Given the summary view is scrolled to the middle of the session
When the user presses Ctrl+O
Then the detailed view opens at a recorded position (the same message, or the bottom)
And pressing Ctrl+O again returns to a recorded position
So that toggling views is predictable
Kind: interaction
Note: the description does not say how the scroll position maps between views.

### T-VIEW-50: Empty session
Given lxa has just started with no messages
When the user presses PageUp, Ctrl+Home, Alt+Up and Home (with an empty editor)
Then nothing moves, no pill appears and nothing errors
So that keys are safe before any conversation
Kind: boundary

### T-VIEW-51: Selecting text with the mouse
Given mouse reporting is on (for the wheel and pill clicks)
When the user drags over a code block in the transcript (and, in a second run, Shift+drags)
Then the way text is selected and copied (built-in selection, or the terminal's own with Shift) is recorded, and copied text has no rail or padding characters in it
So that the user can copy what the agent wrote
Kind: ux
Note: copying is not described at all.

### T-VIEW-52: Resumed session scrollback
Given a session with 300 messages, one compaction, and the view scrolled to message 10, was exited
When the user runs `lxa -c`
Then the whole transcript is available, the compacted part is still greyed, and the view starts at the bottom (or at message 10; the result is recorded)
So that resuming keeps the full history visible
Kind: persistence

## QUIT

### T-QUIT-01: Ctrl+C on an empty editor shows the exit message for 2 seconds
Given lxa is idle with an empty editor
When the user presses Ctrl+C once
Then `Ctrl+C again to exit` appears
And it disappears between 2.0 and 2.3 seconds later, and lxa keeps running
So that a single Ctrl+C never quits
Kind: happy

### T-QUIT-02: A second Ctrl+C within 2 seconds exits at once
Given the user pressed Ctrl+C on an empty editor 1 second ago
When the user presses Ctrl+C again
Then lxa exits within 200 ms with no confirmation question
And the shell prompt returns
So that quitting is fast and deliberate
Kind: happy

### T-QUIT-03: A second Ctrl+C after the time limit does not exit
Given the user pressed Ctrl+C on an empty editor 2.5 seconds ago
When the user presses Ctrl+C again
Then lxa does not exit, and the message appears again for a new 2 seconds
So that two separate presses are not mistaken for a double press
Kind: boundary

### T-QUIT-04: The second press at the time limit
Given the user pressed Ctrl+C on an empty editor
When the second Ctrl+C arrives at 1.95 s, and in another run at 2.05 s
Then the first exits and the second does not
So that the time limit is the one stated
Kind: boundary

### T-QUIT-05: Typing between the two Ctrl+C presses
Given the user pressed Ctrl+C on an empty editor
When the user types `a` and then presses Ctrl+C within 2 seconds
Then the editor is cleared (`a` goes to history) and lxa does not exit
So that text in the editor always takes priority over quitting
Kind: interaction

### T-QUIT-06: Ctrl+C then Ctrl+D, and Ctrl+D then Ctrl+C
Given an empty editor
When the user presses Ctrl+C then Ctrl+D within 2 seconds (and, in another run, Ctrl+D then Ctrl+C)
Then whether lxa exits in each case is recorded
So that the user knows whether the two keys combine
Kind: interaction
Note: "behaves like Ctrl+C" may or may not mean it counts as the second press.

### T-QUIT-07: Exit while agents are working
Given 2 agents are running tools
When the user presses Ctrl+C twice on an empty editor
Then lxa exits at once, without waiting for the tools and with no confirmation
And the last line printed to the terminal is `2 agents will resume with lxa -c`
So that the user can always leave immediately and knows what is paused
Kind: happy

### T-QUIT-08: Exit with one agent working
Given 1 agent is working
When the user exits with a double Ctrl+C
Then the last line reads `1 agent will resume with lxa -c` (singular), or the exact text is recorded
So that the message reads correctly
Kind: boundary

### T-QUIT-09: Exit with no agent working
Given lxa is idle
When the user exits with a double Ctrl+C
Then the last line printed is recorded (for example a "resume with lxa -c" hint or nothing)
And it does not claim that agents will resume
So that the message is true when nothing is in progress
Kind: boundary
Note: the description gives only the busy-case message.

### T-QUIT-10: Exit with queued prompts
Given the agent is busy and 2 prompts are queued
When the user exits with a double Ctrl+C
Then the last line mentions the queued prompts (or does not; the text is recorded)
And after `lxa -c`, both prompts are still queued, in order, and are delivered when the turn finishes
So that queued work is not lost by quitting
Kind: persistence
Note: the description does not say whether queued prompts survive an exit.

### T-QUIT-11: `lxa -c` resumes interrupted work
Given 2 agents were running tests and reading files when the user exited
When the user runs `lxa -c` in the same directory
Then the transcript is restored, both agents carry on working (spinner, status line), and the footer shows the same model and thinking level
So that "everything resumes" holds
Kind: persistence

### T-QUIT-12: A tool call cut off by exit
Given an agent was halfway through a tool call (for example a test run) at exit
When the user runs `lxa -c`
Then the transcript shows that the tool call was interrupted, and the agent re-runs it or carries on with a recorded behaviour
And no tool call is reported as successful when it did not finish
So that resumed work is honest about what happened
Kind: persistence

### T-QUIT-13: `lxa -c` with nothing to resume
Given there is no earlier session in this directory
When the user runs `lxa -c`
Then lxa starts a new session or prints a clear message (and the exit code is recorded); it does not crash
So that the resume flag is safe to use at any time
Kind: error

### T-QUIT-14: The terminal is back to normal after exit
Given lxa was running full-screen with mouse reporting on
When the user exits with a double Ctrl+C
Then the shell's previous contents are visible again (the alternate screen was left)
And `stty -a` shows `echo` and `icanon` set
And clicking or scrolling in the terminal prints no escape-code garbage
And the cursor is visible, and typing at the shell prompt echoes normally
So that the user's terminal is not left broken
Kind: happy

### T-QUIT-15: Other terminal modes are reset
Given lxa turned on bracketed paste, focus reporting and an extended keyboard protocol
When the user exits
Then pasting at the shell prompt does not show `[200~` markers, switching windows prints no `[I`/`[O`, and Shift+Enter at the shell behaves as before lxa ran
So that every mode lxa turned on is turned off
Kind: happy

### T-QUIT-16: The resume line is printed on the normal screen
Given 2 agents are working
When the user exits
Then the line `2 agents will resume with lxa -c` is still visible in the shell's scrollback after exit, below the previous shell contents, and is the last line before the shell prompt
So that the message is not lost with the alternate screen
Kind: ux

### T-QUIT-17: Exit during heavy streaming
Given the agent is streaming output at full speed in the detailed view
When the user presses Ctrl+C twice
Then lxa exits within 200 ms, and the restored screen holds no stray parts of lxa's output
So that exiting while drawing does not leave a mess
Kind: interruption

### T-QUIT-18: Restore on SIGTERM and SIGHUP
Given lxa is running with agents working
When it receives SIGTERM (and, in another run, the terminal window is closed, sending SIGHUP)
Then for SIGTERM the terminal is restored as in T-QUIT-14
And in both cases `lxa -c` afterwards resumes the agents
So that being stopped from outside is as safe as quitting
Kind: interruption

### T-QUIT-19: Restart after SIGKILL
Given 2 agents are working
When lxa is killed with SIGKILL, the user runs `reset`, then `lxa -c`
Then the session opens, the transcript is intact up to a recent point, and no state file is reported corrupt
So that a hard kill does not lose the session
Kind: interruption

### T-QUIT-20: Restore after an internal crash
Given a fault is injected into lxa so that it crashes while drawing
When the crash happens
Then the terminal is restored as in T-QUIT-14, and an error message appears on the normal screen
So that a bug in lxa does not break the user's terminal
Kind: interruption
Note: how to inject a fault is not described. This needs a test hook.

### T-QUIT-21: Child processes after exit
Given an agent is running a long command (for example `sleep 600` in a test run)
When the user exits with a double Ctrl+C
Then whether the command is still running (checked with `ps`) is recorded
And if it is stopped, `lxa -c` runs it again or reports it as cut off
So that the user knows whether quitting leaves stray processes
Kind: interruption
Note: the description does not say whether running tools are stopped or left running at exit.

### T-QUIT-22: Two lxa sessions in one directory
Given two lxa sessions were run in the same directory, and both were exited with agents working
When the user runs `lxa -c`
Then which session resumes (the newest, a choice, or both) is recorded, and the other is not lost or damaged
So that `-c` is predictable when there is more than one session
Kind: persistence
Note: not described.

### T-QUIT-23: Two lxa processes resuming at once
Given one session to resume
When the user runs `lxa -c` in two terminals at the same time
Then the second shows a clear message that the session is in use (or both run safely), and the session state is not corrupted
So that two resumes never write over each other
Kind: interruption

### T-QUIT-24: A rebound quit key in the message
Given the config file binds "exit" to Ctrl+Q instead of Ctrl+C
When the user presses Ctrl+Q on an empty editor
Then the message names the bound key (for example `Ctrl+Q again to exit`), and a second Ctrl+Q exits
So that the message matches the key that actually works
Kind: interaction
Note: whether the message text follows the bindings is not specified.

### T-QUIT-25: Ctrl+C inside Ctrl+R search
Given the user is in Ctrl+R history search with an empty editor behind it
When the user presses Ctrl+C
Then the search is cancelled and the exit message does not appear, or the observed result is recorded
So that Ctrl+C acts on the innermost thing first
Kind: interaction

## BUSY

### T-BUSY-01: Busy indicators appear and stop
Given lxa is idle
When the user sends a prompt and the turn later finishes
Then while the turn runs, a Braille spinner and a sweeping bar under the editor animate and the status line names the current activity
And when the turn ends, the spinner and bar stop or are removed
So that the user can tell at a glance whether the agent is working
Kind: happy

### T-BUSY-02: The status line follows the activity
Given the agent reads 3 files and then runs tests
When the user watches the status line
Then it shows `reading 3 files` and then `running tests`, in that order, each while it is happening
So that the user knows what the agent is doing right now
Kind: happy

### T-BUSY-03: Status line at a narrow width
Given the terminal is 40 columns wide
When the status line holds a long description
Then it is shortened to fit one row with a marker, and the spinner stays visible
So that a narrow window still shows activity
Kind: boundary

### T-BUSY-04: Animation does not spend much CPU
Given the agent is waiting on a slow model call for 60 seconds
When CPU use of the lxa process is measured
Then it stays under a recorded budget (for example 2% of one core)
And when idle (no animation), CPU use is near 0
So that the animation does not slow down the machine
Kind: resource
Note: no CPU budget is given.

### T-BUSY-05: The spinner keeps moving during a stalled model call
Given the model stops sending data for 60 seconds mid-reply
When the user watches the screen
Then the spinner and bar keep animating, and keys still respond within 50 ms
And the status line shows a recorded waiting state (for example "waiting for model")
So that a stall is not mistaken for a frozen program
Kind: interruption

### T-BUSY-06: Esc twice interrupts the agent
Given the agent is running a tool
When the user presses Esc twice in quick succession
Then the agent stops within 1 second, the transcript shows that it was interrupted, the spinner stops, and the editor accepts a new prompt
So that the user can stop a runaway agent
Kind: happy

### T-BUSY-07: A single Esc does not interrupt
Given the agent is working
When the user presses Esc once and waits 5 seconds
Then the agent is still working
And a hint such as "Esc again to interrupt" is shown, or not (recorded)
So that one stray Esc costs nothing
Kind: boundary

### T-BUSY-08: The time window for the double Esc
Given the agent is working
When the user presses Esc, waits 3 seconds, and presses Esc again
Then whether the agent is interrupted is recorded, along with the window that applies
So that the double press has a known time limit
Kind: boundary
Note: no time limit is given for the two Esc presses.

### T-BUSY-09: Esc is not confused with the Alt key
Given the agent is working, in a terminal that sends Alt+B as Esc followed by `b`
When the user presses Alt+B twice in the editor
Then the cursor moves back two words and the agent is not interrupted
So that Alt-key word movement never stops the agent by accident
Kind: interaction

### T-BUSY-10: Esc twice when idle
Given lxa is idle with text in the editor
When the user presses Esc twice
Then the editor text is unchanged, nothing is sent and no error appears
So that the interrupt key is harmless when there is nothing to stop
Kind: boundary

### T-BUSY-11: Interrupt with several agents
Given 2 agents are working
When the user presses Esc twice
Then the observed effect (both stop, or only the one in focus) is recorded and is shown on screen
So that the user knows what an interrupt stops
Kind: interaction
Note: the description does not explain how several agents relate to one editor.

### T-BUSY-12: Typing while the agent works
Given the agent is streaming output quickly
When the user types and edits a 3-line prompt (with word deletes and undo)
Then every key is drawn within 50 ms, none are lost, and the editor behaves exactly as when idle
So that the user can prepare the next prompt in parallel
Kind: happy

### T-BUSY-13: Enter queues the prompt
Given the agent is mid-turn
When the user types `also update the docs` and presses Enter
Then the editor is cleared and the prompt appears in a queue above the editor
And it does not appear in the transcript as delivered while the turn runs
And when the turn finishes, it is delivered and appears in the transcript, and the agent starts a new turn on it
So that the user can line up the next request
Kind: happy

### T-BUSY-14: Several queued prompts are delivered in order
Given the agent is mid-turn
When the user queues `A`, then `B`, then `C`
Then they are shown above the editor in that order
And they are delivered in the order A, B, C: one per turn, or all together at the end of the turn, and the choice is recorded
So that queued intent keeps its order
Kind: boundary
Note: the description does not say whether queued prompts are delivered one per turn or as a batch.

### T-BUSY-15: Alt+Enter sends at the next step
Given the agent is mid-turn and between tool calls
When the user types `stop using that library` and presses Alt+Enter
Then the prompt is delivered at the agent's next step, before the turn finishes, and appears in the transcript at that point
And the agent's next action shows that it received the prompt
So that the user can steer a turn that is going wrong
Kind: happy

### T-BUSY-16: Alt+Enter during a long tool call
Given the agent is in a single tool call that runs for 60 seconds
When the user presses Alt+Enter with a prompt
Then the prompt is shown as pending until the tool finishes (the tool is not stopped), and is delivered at the next step
So that "next step" does not break a tool in progress
Kind: boundary

### T-BUSY-17: Alt+Enter when idle
Given lxa is idle
When the user types `hi` and presses Alt+Enter
Then the prompt is sent at once, as Enter would, or the observed behaviour is recorded
So that Alt+Enter is never a dead key
Kind: boundary
Note: not described.

### T-BUSY-18: Alt+Enter while prompts are queued with Enter
Given prompt `A` is queued with Enter
When the user sends `B` with Alt+Enter
Then `B` is delivered at the next step, before `A`, and `A` is still delivered at the end of the turn
So that the two send modes work together
Kind: interaction

### T-BUSY-19: Enter on an empty editor while busy
Given the agent is mid-turn
When the user presses Enter on an empty editor
Then nothing is added to the queue
So that empty queue items can't be made
Kind: boundary

### T-BUSY-20: Editing a queued prompt
Given `fix tests` is queued
When the user selects it, changes it to `fix all tests`, and the turn then finishes
Then the prompt delivered is `fix all tests`
So that queued prompts can be corrected before they go
Kind: happy
Note: the description does not say how a queued prompt is selected for editing (keys or mouse).

### T-BUSY-21: Removing a queued prompt
Given `A` and `B` are queued
When the user removes `A`
Then only `B` is shown in the queue, and only `B` is delivered when the turn finishes
So that the user can change their mind
Kind: happy

### T-BUSY-22: Editing a queued prompt at the moment it is delivered
Given `A` is queued and the user is editing it
When the turn finishes while the edit is still open
Then the delivered text is either the original `A` (with the edit kept and clearly flagged as not sent) or the edited text, never a mix, and the editor never silently loses the edit
So that the race at the end of a turn can't lose or garble a prompt
Kind: interruption

### T-BUSY-23: A delivered prompt can no longer be edited
Given `A` has just been delivered
When the user tries to edit or remove it
Then it is not shown in the queue any more, and the transcript copy can't be changed
So that what the agent saw and what is shown always agree
Kind: boundary

### T-BUSY-24: Interrupting with prompts queued
Given 2 prompts are queued
When the user presses Esc twice
Then what happens to the queue (delivered now, kept waiting, or dropped) is recorded and shown on screen
So that an interrupt does not silently send or lose queued prompts
Kind: interaction
Note: not described.

### T-BUSY-25: Queued prompts and history
Given `A` was queued and later delivered
When the user presses Up in an empty editor
Then `A` is in history, and its position (by the time it was queued, or by the time it was delivered) is recorded
So that history includes queued prompts
Kind: interaction

### T-BUSY-26: A queued multi-line paste
Given the agent is mid-turn
When the user pastes 100 lines and presses Enter
Then the queue shows the prompt with its `[pasted 100 lines]` label, and the delivered prompt holds all 100 lines
So that pasting and queuing work together
Kind: interaction

### T-BUSY-27: The queue at its largest
Given the agent is mid-turn
When the user queues 50 prompts
Then the queue area above the editor is limited in height and scrolls (or summarises), the transcript stays visible, and all 50 are delivered in order
So that a long queue can't take over the screen
Kind: resource
Note: no limit on the number of queued prompts is given.

### T-BUSY-28: Ctrl+O switches between summary and detailed views
Given the agent is working in the summary view (plan with stage progress and a status line)
When the user presses Ctrl+O
Then the detailed view streams everything, including the model's thinking
And pressing Ctrl+O again returns to the summary view, with stage progress up to date
So that the user can choose between an overview and the full stream
Kind: happy

### T-BUSY-29: Thinking appears only in the detailed view
Given the model produces thinking text during a turn
When the user looks at the summary view and then the detailed view
Then the thinking is absent in the summary view and present in the detailed view, including the thinking produced before the switch
So that the detailed view truly shows everything
Kind: boundary
Note: whether earlier thinking is shown after a switch (or only new thinking) is not specified.

### T-BUSY-30: The summary plan shows progress
Given the agent works through a 4-stage plan
When stages 1 and 2 are done and stage 3 is in progress
Then the summary view marks 1 and 2 as done, 3 as current, and 4 as pending, with a status line for stage 3
So that the user can see how far along the work is
Kind: happy

### T-BUSY-31: Ctrl+O choice when idle and after restart
Given the user chose the detailed view during a turn
When the turn ends, a new turn starts, and later the user exits and runs `lxa -c`
Then which view is shown in each case is recorded
So that the user knows whether the choice is kept
Kind: persistence
Note: not described.

### T-BUSY-32: Ctrl+O while scrolled up
Given the view is scrolled up with a `↓ N new lines` pill
When the user presses Ctrl+O
Then the view does not jump to the bottom unasked, and the pill count is correct for the new view
So that switching views respects the user's reading position
Kind: interaction

### T-BUSY-33: Ctrl+C with text while busy clears without interrupting
Given the agent is working and the editor holds `draft`
When the user presses Ctrl+C
Then the editor is cleared, `draft` goes to history, and the agent keeps working
So that clearing the editor never stops the agent
Kind: interaction

### T-BUSY-34: Ctrl+C on an empty editor while busy does not interrupt
Given the agent is working and the editor is empty
When the user presses Ctrl+C once
Then the exit message appears and the agent keeps working; after 2 seconds the message goes away and work continues
So that Ctrl+C is about quitting, not interrupting
Kind: interaction

### T-BUSY-35: Busy indicators after resizing
Given the spinner and bar are animating
When the terminal is resized from 120 to 60 columns
Then the bar sweeps across the new width, and no leftover parts of the bar remain past column 60
So that animations follow the layout
Kind: interaction

### T-BUSY-36: Network loss during a turn
Given the agent is streaming a reply
When the network is cut for 30 seconds and then restored
Then the status line shows a recorded error or retry state while it is down, the editor still works, and the turn either resumes or ends with a clear message
So that a dropped connection is visible and recoverable
Kind: interruption

### T-BUSY-37: Memory stays bounded during a long busy session
Given the agent works for 2 hours in the detailed view, streaming thinking and tool output continuously
When resident memory is sampled every 10 seconds
Then it stays under 50 MB on average and never goes over 100 MB, with no steady upward trend
So that long sessions can run unattended
Kind: resource

### T-BUSY-38: A huge tool output
Given a tool prints 500 MB of output in the detailed view
When the output streams and the user scrolls through it
Then resident memory never goes over 100 MB, the screen keeps updating, and typing stays responsive
So that one noisy command can't blow the memory limit
Kind: resource
Note: the description does not say whether huge output is cut short in the transcript or kept in full.

### T-BUSY-39: Many agents at once
Given 8 agents are working at once
When the user types, scrolls and toggles Ctrl+O
Then memory stays under 100 MB, every key responds within 50 ms, and the status line shows the agents in a recorded form
So that the limits hold with real parallel work
Kind: resource
Note: the description does not say how several agents are shown or whether the memory limit is for all agents together.

### T-BUSY-40: Very fast streaming does not starve the keyboard
Given the model streams 5,000 tokens per second in the detailed view
When the user types 100 characters and presses Esc twice
Then every character appears within 50 ms and the interrupt takes effect within 1 second
So that the user stays in control under any output rate
Kind: resource

### T-BUSY-41: The turn finishes while the user is typing
Given the user is midway through typing a prompt while the agent works
When the turn finishes
Then the editor text and cursor are unchanged, and nothing is sent automatically
So that the end of a turn does not interfere with typing
Kind: interruption

## Open questions

- Ambiguous terminal keys: in legacy terminal encoding, Shift+Enter vs Enter, Ctrl+Backspace vs Backspace, Ctrl+Shift+Z vs Ctrl+Z, and Ctrl+- / Ctrl+. are often indistinguishable. Which terminals and keyboard protocols are supported, and what happens without them? (T-EDIT-39, T-EDIT-54, T-EDIT-93, T-EDIT-94)
- The backslash-before-Enter rule: is the backslash removed? Does it apply when the cursor is mid-line? Can it be escaped? (T-EDIT-12, T-EDIT-14, T-EDIT-16)
- Are empty or whitespace-only prompts sent? Does whitespace count as "text" for Ctrl+C, Ctrl+D and Home/End? (T-EDIT-08, T-EDIT-09, T-EDIT-85, T-VIEW-21)
- What is a "word" for movement and deletion (punctuation, CJK runs)? (T-EDIT-24, T-EDIT-25, T-EDIT-41)
- Does "line" mean a logical line or a wrapped row, for Home/End, Ctrl+U/K and Up/Down? Is a goal column kept? (T-EDIT-27, T-EDIT-28)
- Do Left/Right and Ctrl+W/Ctrl+K cross line breaks? (T-EDIT-22, T-EDIT-40, T-EDIT-46)
- History: is a draft kept while browsing? Are edits to recalled entries kept? Does history persist across restarts, and is it per session, per project or global? Where do queued prompts go in it? (T-EDIT-32, T-EDIT-36, T-EDIT-37, T-BUSY-25)
- Deleted text for Ctrl+Y: are consecutive deletions joined? Does Backspace/Delete count? Does it outlive a send? (T-EDIT-49, T-EDIT-50, T-EDIT-52)
- Undo: how much does one undo remove? Does undo span a send or a Ctrl+C clear? (T-EDIT-56, T-EDIT-59, T-EDIT-60)
- Ctrl+R: which keys accept, cancel and step through matches? Does Enter send or only accept? (T-EDIT-61, T-EDIT-64, T-QUIT-25)
- Paste blocks: how many lines make a paste "many"? How is a trailing newline counted? Can a block be expanded or edited? What does the transcript show? Is there a maximum prompt size? (T-EDIT-67, T-EDIT-69, T-EDIT-72, T-EDIT-74)
- The editor's maximum height, and whether wrapped rows count towards it. (T-EDIT-76, T-EDIT-79)
- Config: how are errors reported, is startup refused, how are conflicts resolved, and what does a key do once its default action is moved? Do on-screen messages and pills name the rebound keys? (T-EDIT-89 to T-EDIT-92, T-QUIT-24)
- Do the "new lines" pill and page sizes count rows on screen or lines of output? Is "1 new line" singular? (T-VIEW-28, T-VIEW-29)
- What counts as a "message" in "message 12 of 48", and how long does the position stay shown? (T-VIEW-36)
- Does reaching the bottom by scrolling resume following, or only Ctrl+End and the click? Can the top pill be clicked? (T-VIEW-31, T-VIEW-35)
- When resizing, does following win over "the top message stays at the top"? If the top message started part-way through, is the same row kept? (T-VIEW-45, T-VIEW-46)
- The minimum terminal size, and the page step for very small heights. (T-VIEW-12, T-VIEW-48)
- How are wide code lines and tables rendered? (T-VIEW-03)
- Can the mouse wheel scroll the editor? How does the user select and copy text while mouse reporting is on? (T-VIEW-16, T-VIEW-51)
- Is the compaction summary or a marker shown? (T-VIEW-41)
- How does the scroll position map between the summary and detailed views? Is the Ctrl+O choice kept between turns and across restarts? Is earlier thinking shown after switching? (T-VIEW-49, T-BUSY-29, T-BUSY-31)
- The exit message when no agent is busy, and the singular form. Do queued prompts survive exit? Are running child processes stopped at exit? (T-QUIT-08 to T-QUIT-10, T-QUIT-21)
- Does Ctrl+D count as the second Ctrl+C (and the reverse)? (T-QUIT-06)
- Which session does `lxa -c` pick when there are several, and what happens with two concurrent resumes or no session at all? (T-QUIT-13, T-QUIT-22, T-QUIT-23)
- The time window for the double Esc. Is there a hint after one Esc? What happens to queued prompts on interrupt? Does an interrupt stop one agent or all? (T-BUSY-07, T-BUSY-08, T-BUSY-11, T-BUSY-24)
- Are queued prompts delivered one per turn or all together? How is a queued prompt selected for editing? Is there a queue limit? What does Alt+Enter do when idle? (T-BUSY-14, T-BUSY-17, T-BUSY-20, T-BUSY-27)
- How are several agents shown, and do the 50 MB / 100 MB memory limits cover all agents together? Is huge tool output kept in full? Is there a CPU budget for animation? (T-BUSY-04, T-BUSY-38, T-BUSY-39)
