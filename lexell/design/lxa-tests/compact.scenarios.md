## COMP

### T-COMP-01: No compaction while well under the reserve
Given a model with a 204,800-token window and the default reserve of 30,720 tokens (15%)
And the server reported 100,000 tokens for the previous request
When the user sends a 400-character prompt
Then the request goes to the model unchanged
And no "compacting" indicator or compaction divider appears
So that compaction costs nothing when it is not needed
Kind: happy

### T-COMP-02: Estimate is the server's reported size plus characters / 4
Given a 204,800-token window and the server reported 170,000 tokens for the previous request
And a tool has since returned 16,400 characters (about 4,100 tokens)
When lxa prepares the next request (about 174,100 tokens, more than 174,080)
Then automatic compaction runs before the request is sent
So that the trigger uses the server's real count plus a cheap estimate, not a guess for the whole context
Kind: happy

### T-COMP-03: Free space exactly equal to the reserve does not trigger
Given a 204,800-token window and a reserve of 30,720
And the estimated next request is exactly 174,080 tokens
When the request is prepared
Then no compaction runs and the request is sent
So that the rule "less than the reserve free" is applied exactly
Kind: boundary

### T-COMP-04: One token past the reserve triggers
Given the same window and reserve
And the estimated next request is 174,081 tokens
When the request is prepared
Then compaction runs first
So that the threshold has no off-by-one
Kind: boundary

### T-COMP-05: The reserve floor of 16,000 tokens applies to small windows
Given a model with a 32,768-token window, where 15% would be 4,915 tokens
And the default reserve setting
When the estimated next request reaches 16,769 tokens (15,999 free)
Then compaction runs
And at 16,768 tokens (16,000 free) it does not
So that small local models keep enough room for a reply
Kind: boundary

### T-COMP-06: Crossover window where 15% equals the floor
Given a model with a 106,667-token window, where 15% is just over 16,000
When the estimated request leaves 16,000 tokens free
Then compaction runs or not according to the larger of the two reserves, with no error
So that the max(15%, 16k) rule is applied where the two meet
Kind: boundary
Note: rounding of 15% (floor, ceil, exact) is not specified.

### T-COMP-07: Window smaller than the reserve floor
Given a model whose window is 12,000 tokens, smaller than the 16,000 floor
When the user starts a session and sends a prompt
Then lxa either warns that the reserve cannot be met or caps the reserve, and does not compact before every request in a loop
So that tiny-window models stay usable
Kind: boundary
Note: the description does not say what happens when the floor exceeds the window.

### T-COMP-08: No background or speculative summary
Given a session at 170,000 of 204,800 tokens (just under the threshold)
And a log of every request lxa makes to the model servers
When the user waits idle for 10 minutes, then sends a short prompt that stays under the threshold
Then the log shows no summary request at any point
So that no tokens or money are spent on summaries that might never be used
Kind: resource

### T-COMP-09: Compaction happens in the foreground before the request
Given a session that will cross the threshold with the next tool result
When the tool result arrives
Then "compacting · …" appears before any new model output
And the model's next reply arrives only after the compaction divider
So that the user sees why the agent paused
Kind: ux

### T-COMP-10: Server rejects as too long; retry at 85% of the rejected size
Given the server rejects a 180,000-token request as too long, even though lxa's estimate was under the threshold
When lxa handles the rejection
Then it compacts aiming at no more than 153,000 tokens and resends
And the user sees the compaction divider, not an error
So that a wrong estimate recovers by itself
Kind: error

### T-COMP-11: Successive retries step down 85%, 70%, 50%, 35%
Given a server that rejects every request above 60,000 tokens as too long
And the first rejected request was 180,000 tokens
When lxa retries
Then the retries aim at about 153,000, then 126,000, then 90,000, then 63,000 tokens of the original rejected size
And only after the step that gets under 60,000 (if any) does a request succeed
So that lxa narrows in with a bounded number of attempts
Kind: error
Note: it is unclear whether each percentage applies to the first rejected size or to each newly rejected size. With 60,000 as the limit, even 35% (63,000) fails, which leads to T-COMP-12.

### T-COMP-12: All four retries rejected
Given a server that rejects every request above 20,000 tokens and a first rejected size of 180,000
When lxa has retried at 85%, 70%, 50% and 35%
Then lxa stops retrying and shows an error naming the "too long" rejection
And the stored history is intact, and the user can type a new prompt or /compact
So that lxa never loops forever on an impossible size
Kind: error
Note: the final message and the next state are not specified.

### T-COMP-13: Other server errors are not treated as "too long"
Given the server returns a 500 or a rate-limit error
When lxa handles it
Then no compaction is triggered
So that only real length rejections cause compaction
Kind: error

### T-COMP-14: Summary path when pruning is not enough
Given a 204,800-token session over the threshold
And pruning old tool outputs and thinking would leave 140,000 tokens (more than half the window)
When automatic compaction runs
Then a summary is written
And the divider reads "compacted <before> → <after> (summary <n>, kept <m>)"
So that pruning is tried first, and the summary is used only when needed
Kind: happy

### T-COMP-15: Summary contains the structured sections
Given a session with a stated objective, requirements, a decision, completed, active and blocked work, and file edits
When a summary is produced (seen by inspecting the summary text in history or a debug dump)
Then it has sections for objective, requirements, decisions, completed/active/blocked work, next steps, relevant files and important context
So that the model can resume work from the summary alone
Kind: happy

### T-COMP-16: Exact paths, commands and error text survive the summary
Given an early exchange containing the path `lexell/cmd/lexdb_exec.lxl`, the command `LXL_NOCACHE=1 python3 lexell/tests/lexdb.py -j 4`, and the error `lexdb_exec.lxl:812: cannot move out of a borrow`
When a summary is produced
Then these three strings appear in the summary byte for byte
So that the model can rerun commands and find errors without paraphrase drift
Kind: happy

### T-COMP-17: The user's unanswered requests are kept in their own words
Given the user asked early on "also rename parseItem to parseLine everywhere, but not in tests" and the agent has not done it yet
When a summary is produced
Then the summary quotes that sentence verbatim
And a request the agent already completed is not listed as unanswered
So that pending user requests are not lost or reworded
Kind: happy

### T-COMP-18: What the model is sent after compaction
Given a session that has just been compacted with a summary
When the next request is sent (captured at the server)
Then it holds, in order: the system prompt, the summary, the newest roughly 15,000 tokens of conversation verbatim, a note of the subagents and background commands still running, and a reminder that older history can be searched
And nothing older than the kept tail appears verbatim
So that the model's context matches the documented layout
Kind: happy
Note: the order of the note and the reminder relative to the kept tail is not specified.

### T-COMP-19: The kept tail starts at a whole exchange
Given the 15,000-token cut point falls in the middle of an assistant tool call and its result
When compaction runs
Then the kept tail starts at the beginning of an exchange (a user prompt, or a complete assistant turn and its tool results)
And no tool result is sent without the tool call that produced it
So that the server never sees an orphaned tool result
Kind: boundary
Note: "exchange" is not defined (user prompt plus everything until the next prompt, or a single call and result pair).

### T-COMP-20: The newest exchange alone exceeds the keep size
Given the newest exchange is 40,000 tokens (one large tool output) and keep is 15,000
When compaction runs
Then lxa either keeps the whole exchange or cuts within it according to a documented rule
And the resulting request is under the window
So that one huge exchange does not break compaction
Kind: boundary
Note: undefined. Starting at a whole exchange may force keeping more than 15,000 tokens, or nothing.

### T-COMP-21: Running subagents and background commands are listed after compaction
Given a subagent "reviewer" still running and a background command `make test` still running
And a subagent that has already finished
When compaction runs
Then the note after the summary names "reviewer" and `make test`
And it does not name the finished subagent
So that the model still knows about work in flight whose start has been summarised away
Kind: interaction

### T-COMP-22: Nothing running gives an empty or absent note
Given no subagents or background commands are running
When compaction runs
Then the request has no misleading "still running" entries
So that the model does not wait for phantom work
Kind: boundary

### T-COMP-23: The model can search older history after compaction
Given a compacted session whose summary omitted a detail (an exact log line from early on)
When the model, following the reminder, uses the history search
Then it retrieves the exact original log line
So that compaction loses nothing for good
Kind: happy

### T-COMP-24: A second compaction updates the previous summary
Given a session compacted once with summary S1, which mentions decision "use FastMap for the index"
And work continues until compaction triggers again
When the second compaction runs (summary request captured)
Then the summary request includes S1 for updating
And the new summary S2 still records "use FastMap for the index" unless later reversed
And completed items in S1 that are still relevant are not dropped
So that knowledge accumulates across compactions instead of resetting
Kind: persistence

### T-COMP-25: Summary update reflects changed state
Given S1 lists "add retry logic" as active work
And after S1 the agent completes it
When the next compaction runs
Then S2 lists "add retry logic" under completed, not active
So that updates revise the summary, not only append to it
Kind: happy

### T-COMP-26: Many compactions keep the summary bounded
Given a long session that compacts 20 times
When the 20th compaction finishes
Then the summary size reported in the divider stays bounded (well under the reserve) and does not grow steadily with each compaction
And each post-compaction request stays well under the threshold
So that very long sessions do not slide into compaction on every turn
Kind: resource
Note: no maximum summary size is specified.

### T-COMP-27: No compaction thrash after compaction
Given a session just compacted to 31k of 204.8k
When the user sends the next short prompt
Then no compaction runs
So that one compaction buys real headroom
Kind: resource

### T-COMP-28: Compaction that cannot get under the threshold
Given a 32,768-token window, and a system prompt plus summary plus kept tail that is still over the threshold
When automatic compaction runs
Then lxa does not repeat compaction endlessly; it shrinks the tail further or reports a clear error
So that an unshrinkable context fails visibly, not in a loop
Kind: error
Note: not specified.

### T-COMP-29: /compact runs at any size
Given a session using only 8,000 of 204,800 tokens
When the user types `/compact`
Then compaction runs (prune, then summary if needed per the rules) and a divider appears
So that the user can compact on demand
Kind: happy
Note: whether /compact on a tiny context still writes a summary when pruning already brings it under half the window is unclear.

### T-COMP-30: /compact with instructions steers the summary
Given a session discussing both a parser bug and a CSS tweak
When the user types `/compact focus on the parser bug; drop the CSS discussion`
Then the summary request includes the instructions
And the resulting summary covers the parser bug and omits or barely mentions the CSS tweak
So that the user controls what survives
Kind: happy

### T-COMP-31: /compact on an empty session
Given a new session with no exchanges
When the user types `/compact`
Then lxa reports there is nothing to compact (or produces a trivial result) without error or a model call that fails
So that the command is safe at the edge
Kind: boundary
Note: the behaviour is not specified.

### T-COMP-32: /compact --thinking sets the level for this summary
Given compaction.thinking is unset and the session level is high
When the user types `/compact --thinking off`
Then the summary request carries the "off" translation of the summary model's style (e.g. reasoning_effort none)
And the session's thinking level remains high afterwards
So that a one-off override does not leak
Kind: happy

### T-COMP-33: /compact --thinking with an invalid level
When the user types `/compact --thinking turbo`
Then lxa shows an error listing off, low, medium, high, xhigh
And no compaction runs
So that typos are caught before spending tokens
Kind: error

### T-COMP-34: /compact --model REF uses another model
Given the session model is local "qwen-local"
When the user types `/compact --model deepseek-chat`
Then the summary request goes to the DeepSeek server, not the local one
And the conversation continues on the session model afterwards
So that the user can choose a stronger summariser once
Kind: happy

### T-COMP-35: /compact --model with an unknown reference
When the user types `/compact --model nosuchmodel`
Then an error names the unknown model
And nothing changes
So that a bad reference is not silently replaced
Kind: error

### T-COMP-36: /compact --variant NAME
Given the model defines a variant "fast"
When the user types `/compact --variant fast`
Then the summary request uses that variant's settings
And `/compact --variant nosuch` gives an error and no compaction
So that variants are selectable and validated
Kind: happy
Note: what a "variant" is (a named parameter set or another model build) is not described.

### T-COMP-37: /compact with options and instructions combined, in any order
When the user types `/compact --thinking low keep the API notes --model deepseek-chat`
Then lxa either parses the options and treats the rest as instructions, or rejects the mixed order with a clear message
So that option parsing is predictable
Kind: ux
Note: argument grammar (options before instructions only?) is unspecified.

### T-COMP-38: Progress indicator while summarising
Given a summary is being written
When tokens stream from the summary model
Then the status shows "compacting · 1.2k tokens" with the count rising as tokens arrive
So that the user can see progress and judge whether to wait
Kind: ux

### T-COMP-39: Esc twice cancels compaction and restores state
Given compaction is in progress at "compacting · 2.0k tokens"
When the user presses Esc twice
Then the summary request is stopped
And no compaction divider appears
And the next request (captured) is identical to what it would have been with no compaction attempted
So that the user can abort an unwanted or slow compaction safely
Kind: interruption

### T-COMP-40: A single Esc does not cancel
Given compaction is in progress
When the user presses Esc once and waits 5 seconds
Then compaction continues and completes
So that a stray key does not throw away work
Kind: interruption
Note: whether a single Esc shows a hint ("press Esc again to cancel") is not described.

### T-COMP-41: What happens after cancelling an automatic compaction
Given automatic compaction was triggered before a request and the user cancelled it
When the user sends the next prompt
Then lxa either retries compaction or sends without compacting, and in the latter case handles a "too long" rejection by the retry path
So that cancellation does not leave the session stuck
Kind: interruption
Note: not specified whether auto compaction re-triggers immediately after a cancel.

### T-COMP-42: Cancelling compaction during the prune step
Given prune alone is enough and finishes almost instantly
When the user presses Esc twice during it
Then the result is either a complete prune or no change, never a half-pruned request
So that cancellation is atomic
Kind: interruption

### T-COMP-43: Kill mid-compaction, then resume
Given a summary is half written ("compacting · 3.4k tokens")
When lxa is killed with SIGKILL and the session is resumed
Then compaction runs again from the start (a new "compacting" indicator)
And afterwards there is exactly one compaction divider for that compaction
And no partial summary is used
So that a crash never leaves a truncated summary in the model's context
Kind: interruption

### T-COMP-44: Kill just after compaction completed
Given compaction finished and its divider was shown
When lxa is killed before the next request and the session is resumed
Then no second compaction runs
And the next request uses the saved summary
So that a completed compaction is durable
Kind: persistence

### T-COMP-45: Resume after a manual /compact was killed
Given the user ran `/compact keep the SQL plan` and lxa was killed mid-summary
When the session is resumed
Then compaction runs again with the same instructions (or the user is told it was interrupted)
So that user steering is not silently dropped
Kind: interruption
Note: whether the instructions and options of a killed /compact are remembered is unspecified.

### T-COMP-46: Divider wording for a summary compaction
When a summary compaction finishes, going from 182,340 to 31,120 tokens with a summary of 5,100 and kept 14,000
Then the divider reads "compacted 182k → 31k (summary 5.1k, kept 14k)"
So that the user sees what was saved at a glance
Kind: ux
Note: rounding rules for "k" (e.g. 182,500 → 182k or 183k; values under 1,000) are not specified.

### T-COMP-47: Divider wording for a prune-only compaction
When a prune-only compaction goes from 182,000 to 88,000
Then the divider reads "pruned 182k → 88k"
So that the user can tell the cheap step from a summary
Kind: ux

### T-COMP-48: Footer shows used context against the window
Given the session uses 120,000 of 204,800 tokens
Then the footer shows both numbers (e.g. "120k / 205k")
And after compaction it updates to the new figure
So that the user can watch the context fill
Kind: ux
Note: exact footer format is not described.

### T-COMP-49: Footer turns to a warning colour near the reserve
Given the footer is in its normal colour at 150,000 of 204,800
When usage grows close to 174,080
Then the footer switches to a warning colour
And it returns to normal after compaction
So that the user is warned before compaction kicks in
Kind: ux
Note: "near" is not quantified.

### T-COMP-50: Old parts stay visible greyed in the scrollback
Given a session compacted once
When the user scrolls up
Then exchanges before the kept tail are still shown, greyed
And the kept tail and new messages are in normal colour
So that the user does not lose sight of what happened
Kind: ux

### T-COMP-51: Old parts remain searchable by the user
Given a compacted session where an early tool output contained "SEGV at 0x4012ab"
When the user searches the scrollback for "0x4012ab"
Then the greyed match is found
So that history stays usable after compaction
Kind: ux

### T-COMP-52: Greyed scrollback survives resume
Given a session compacted twice, then quit
When it is resumed
Then the scrollback shows both dividers in place and greyed old parts
So that the display after resume matches the one before
Kind: persistence

### T-COMP-53: User types a prompt while compaction is running
Given automatic compaction is in progress
When the user types and submits a new prompt
Then the prompt is either queued and sent after compaction, or refused with a message; it is never lost or interleaved into the summary request
So that input during compaction is handled predictably
Kind: interruption
Note: unspecified.

### T-COMP-54: Background command finishes during compaction
Given a background command is running when compaction starts
When it finishes while the summary is being written
Then its result appears in the conversation after compaction
And the post-compaction note does not list it as still running
So that the note reflects the state when the request is sent
Kind: interaction

### T-COMP-55: Subagent compacts against its own window
Given the main agent uses a 204,800-token model and a subagent uses a 32,768-token model
When the subagent's context reaches its own threshold
Then the subagent compacts (its own divider or status)
And the main agent does not compact
So that each agent manages its own context
Kind: interaction

### T-COMP-56: Main agent compaction does not touch the subagent's context
Given a running subagent with 20,000 tokens of context
When the main agent compacts
Then the subagent's next request is unchanged
So that compaction is per agent
Kind: interaction

### T-COMP-57: Main agent and subagent compact at the same time
Given both cross their thresholds at about the same moment
When both compact
Then each produces its own summary and both continue correctly
And the UI shows which agent is compacting
So that concurrent compactions do not mix contents
Kind: interruption

### T-COMP-58: Summary model with a smaller window than the content
Given compaction.model is a model with a 32,768-token window
And the session is at 180,000 tokens
When compaction runs
Then lxa still produces a summary (by pruning first, chunking, or a clear error)
And does not send a request the summary model must reject
So that a small summariser cannot silently fail
Kind: boundary
Note: unspecified.

### T-COMP-59: Summary model unreachable
Given compaction.model points at a cloud model and the network is down
When automatic compaction runs
Then lxa shows an error naming the summary model
And the stored history is unchanged and the session can continue (e.g. after /compact --model local)
So that a failed summariser does not corrupt or block the session
Kind: error

### T-COMP-60: Characters / 4 estimate with multibyte text
Given the previous request size is known
And a tool output of 4,000 CJK characters (12,000 UTF-8 bytes) is added
When lxa estimates the size
Then the estimate is consistent with either 1,000 or 3,000 tokens and the trigger is based on it
So that non-ASCII text does not cause a large misestimate
Kind: boundary
Note: "characters" may mean code points or bytes. This decides whether such sessions are underestimated.

### T-COMP-61: First request with no previous reported size
Given a resumed session whose server never returned a usage count, or a brand new session with a large pasted file
When lxa estimates the first request
Then it uses characters / 4 for the whole request and compacts if over the threshold
So that the estimate works without a server figure
Kind: boundary
Note: the fallback is not described.

### T-COMP-62: Server that never reports usage
Given a local server that omits token counts from its responses
When the session grows past the threshold by the characters / 4 estimate
Then automatic compaction still triggers
So that compaction does not depend on optional server data
Kind: error

### T-COMP-63: compaction.auto off disables automatic compaction
Given compaction.auto = false
When the context crosses the threshold
Then no automatic compaction runs
And /compact still works
So that users can manage compaction by hand
Kind: interaction
Note: whether the "too long" retry path still compacts when auto is off is unspecified.

### T-COMP-64: Local model compacting with a cloud model gives a warning
Given a local model "qwen-local" whose agents have compaction.model = "deepseek-chat"
When lxa starts or loads that configuration
Then a warning says the session's text would leave the machine
So that private local work is not sent to the cloud unnoticed
Kind: ux

### T-COMP-65: No warning for local → local or cloud → cloud
Given a local model compacting with another local model, and a cloud model compacting with another cloud model
When lxa loads the configuration
Then no leave-the-machine warning appears
So that the warning keeps its meaning
Kind: ux

### T-COMP-66: /compact --model to a cloud model from a local session
Given the session model is local
When the user types `/compact --model deepseek-chat`
Then lxa warns (or asks to confirm) that the text would leave the machine
Kind: ux
Note: the description only mentions configured agents. Whether a one-off command warns is unspecified.

### T-COMP-67: Warning is not just at startup when config changes
Given lxa is running and the user switches the session to a local model whose config compacts in the cloud
When the switch happens
Then the warning appears at that point
Kind: ux
Note: when the warning is shown (startup, switch, each compaction) is unspecified.

## PRUNE

### T-PRUNE-01: Prune alone suffices
Given a 204,800-token session at 180,000 tokens, of which 120,000 are old tool outputs
When automatic compaction runs
Then old tool outputs are replaced by stubs, the request drops to about 60,000 tokens
And no summary request is made
And the divider reads "pruned 180k → 60k"
So that the cheap step avoids a model call
Kind: happy

### T-PRUNE-02: Stub content
Given a pruned old tool output from `grep -rn parseItem lexell/`
When the next request is captured
Then in its place is a single line saying what the output was (the tool and its command or arguments) and how to read it back from history
So that the model knows what it no longer sees and how to get it
Kind: happy

### T-PRUNE-03: Reading a pruned output back
Given a stub for a pruned output
When the model follows the stub's instructions
Then it receives the original output in full, byte for byte
So that pruning is reversible on demand
Kind: happy

### T-PRUNE-04: Old thinking is pruned too
Given old assistant replies with large thinking blocks older than the newest 15,000 tokens
When pruning runs
Then those thinking blocks are left out of the request (with a stub)
And the visible text and tool calls of those replies remain
So that thinking, often the largest part, is reclaimed
Kind: happy

### T-PRUNE-05: Newest 15,000 tokens are untouched
Given a tool output that falls inside the newest 15,000 tokens
When pruning runs
Then that output is sent in full
So that the model keeps its working set
Kind: boundary

### T-PRUNE-06: Output straddling the keep boundary
Given a tool output that starts before the 15,000-token line and ends after it
When pruning runs
Then it is either kept whole or pruned whole, never truncated
So that no tool output is cut halfway
Kind: boundary
Note: which way it goes is unspecified.

### T-PRUNE-07: Stored history is unchanged
Given a session that was pruned
When the user quits and resumes, or exports the session or views its history file
Then all pruned outputs are present in full
So that pruning only affects what the model is sent
Kind: persistence

### T-PRUNE-08: User prompts and assistant text are not pruned
Given old user prompts and old assistant text replies
When pruning runs
Then they are sent unchanged
So that only tool outputs and thinking are pruned
Kind: happy

### T-PRUNE-09: Prune result exactly half the window
Given pruning brings a 204,800-token window's request to exactly 102,400 tokens
When compaction decides whether to continue
Then it goes on to a summary (not "under" half)
So that the strict rule is applied exactly
Kind: boundary
Note: whether "under half" is strict is not confirmed.

### T-PRUNE-10: Prune result one token under half
Given pruning brings the request to 102,399 tokens
Then compaction stops at prune
Kind: boundary

### T-PRUNE-11: Prune not enough → summary includes the pruned content's meaning
Given pruning leaves 140,000 tokens
When a summary is written
Then the summary request is built from the history in a way that lets the summary mention facts from pruned tool outputs (e.g. an error string)
So that pruning before summarising does not hide facts from the summariser
Kind: interaction
Note: whether the summariser sees pruned or full outputs is unspecified.

### T-PRUNE-12: prune off goes straight to summary
Given compaction.prune = false
When compaction triggers with a lot of old tool output
Then no stubs appear and a summary is written
So that the switch disables pruning
Kind: interaction

### T-PRUNE-13: Nothing to prune
Given all tool outputs and thinking are within the newest 15,000 tokens (e.g. one huge user paste)
When compaction runs
Then pruning makes no change and lxa moves on to a summary
And the divider is not "pruned X → X"
So that a no-op prune is not reported as a result
Kind: boundary

### T-PRUNE-14: Custom keep value
Given compaction.keep = 40000
When pruning runs
Then tool outputs within the newest 40,000 tokens are sent in full, older ones are stubbed
And after a summary the kept verbatim tail is about 40,000 tokens
So that keep governs both prune and the kept tail
Kind: happy
Note: whether one "keep" setting governs both is implied but not stated.

### T-PRUNE-15: keep of zero
Given compaction.keep = 0
When compaction runs
Then all tool outputs and thinking are pruned, and the kept tail is minimal but still begins at a whole exchange
Kind: boundary

### T-PRUNE-16: keep larger than the window
Given compaction.keep = 300000 on a 204,800-token model
When lxa loads the configuration or compaction runs
Then lxa rejects or caps the value with a message, and never sends an oversized request
Kind: error

### T-PRUNE-17: Prune is repeatable and stable
Given a session pruned once
When more work is added and pruning runs again
Then previously stubbed outputs stay stubbed and newly old ones are stubbed
And stubs are not stubbed again
Kind: persistence

### T-PRUNE-18: Pruning the pending reply's own tool results
Given the model is mid-turn calling tools, and the tool results of this turn are older than 15,000 tokens
When pruning runs
Then results the model has not yet replied to are kept, or the stub lets it read them back
So that the model is not asked to act on results it cannot see
Kind: boundary
Note: unspecified; relates to preserved thinking for the current turn.

## THINK

### T-THINK-01: Effort style mapping
Given a model with style "effort"
When the level is set to off, low, medium, high, xhigh in turn
Then the requests carry reasoning_effort none, low, medium, high, xhigh respectively
Kind: happy

### T-THINK-02: DeepSeek style off
Given a model with style "deepseek"
When the level is off
Then the request has thinking disabled
Kind: happy

### T-THINK-03: DeepSeek style levels
Given style "deepseek"
When the user cycles levels with Ctrl+T
Then only off, low, high and xhigh are offered
And low, high and xhigh send thinking enabled with effort low, high and max
Kind: happy
Note: assumed level xhigh maps to "max".

### T-THINK-04: DeepSeek style asked for medium
Given style "deepseek" and an agent definition that sets level medium
When a request is sent
Then the nearest offered level is used (low or high), the same one every time
And the footer shows that level
Kind: boundary
Note: medium is equidistant from low and high; the tie-break is unspecified.

### T-THINK-05: Qwen style on/off
Given style "qwen"
When the user cycles with Ctrl+T
Then exactly two states are offered (off and one "on" level)
And off sends thinking off; the on level sends thinking on
Kind: happy
Note: which level name represents "on" in the footer is unspecified.

### T-THINK-06: Qwen style asked for xhigh
Given style "qwen" and the model's default is xhigh
When a request is sent
Then thinking is on
Kind: boundary

### T-THINK-07: Responses style
Given style "responses"
When each level is selected
Then the request uses the Responses API effort field with the matching value, and off disables reasoning or uses the lowest allowed
Kind: happy
Note: the exact Responses values (e.g. "minimal") for off are not described.

### T-THINK-08: None style
Given style "none"
When the user presses Ctrl+T
Then the level does not change (or the footer says thinking is not controllable)
And requests carry no thinking parameters
Kind: boundary

### T-THINK-09: Ctrl+T cycles and wraps
Given style "effort" at level high
When the user presses Ctrl+T three times
Then the footer shows xhigh, then off, then low
And each next request uses the shown level
Kind: ux

### T-THINK-10: Ctrl+T during a running request
Given a model reply is streaming
When the user presses Ctrl+T
Then the footer updates, the current request is not changed or restarted, and the next request uses the new level
Kind: interruption
Note: unspecified whether it applies to the in-flight turn's later tool-loop requests.

### T-THINK-11: Model default level
Given a model whose config default is low and no agent or session choice
When a request is sent
Then it uses low
Kind: happy

### T-THINK-12: Agent definition overrides the model default
Given model default low and an agent definition with level high
When that agent sends a request
Then it uses high
Kind: interaction

### T-THINK-13: Session choice overrides the agent
Given the agent sets high and the user presses Ctrl+T to medium
When the agent sends its next request
Then it uses medium
Kind: interaction

### T-THINK-14: Session choice and subagents
Given the user set the session level to off
When a subagent with its own level high runs
Then the subagent uses either high or off by a documented rule
Kind: interaction
Note: whether the user's session choice also overrides subagents' agent definitions is unspecified.

### T-THINK-15: Level survives quit and resume
Given the user set xhigh with Ctrl+T
When lxa is quit and the session resumed
Then the footer shows xhigh and requests use it
Kind: persistence

### T-THINK-16: Level does not leak into a new session
Given a previous session ended at xhigh
When the user starts a new session
Then the model or agent default is used
Kind: persistence
Note: assumed the choice is per session, not global.

### T-THINK-17: Switching to a model with fewer levels
Given the session is at medium on an "effort" model
When the user switches to a "deepseek" model
Then the nearest offered level is used and shown
And switching back gives medium again, or the adjusted level, by a consistent rule
Kind: interaction
Note: whether the original choice is remembered is unspecified.

### T-THINK-18: Level adds extra parameters
Given config for level off adds temperature 0.7, and high adds nothing
When the level is off
Then the request includes reasoning_effort none and temperature 0.7
And at high there is no temperature 0.7
Kind: happy

### T-THINK-19: Level replaces its translation entirely
Given config for level high replaces its translation with {"thinking_budget": 8000}
When the level is high
Then the request has thinking_budget 8000 and no reasoning_effort
Kind: happy

### T-THINK-20: Extra parameter conflicts with the style translation
Given level low adds reasoning_effort "medium" as an extra parameter
When the level is low
Then one documented value is sent (no duplicated key)
Kind: boundary
Note: precedence is unspecified.

### T-THINK-21: Unknown style name in config
Given a model config with style "anthropic"
When lxa loads the configuration
Then an error names the unknown style and lists the valid ones
Kind: error

### T-THINK-22: Invalid default level in config
Given a model default level "ultra"
When lxa loads the configuration
Then an error names the bad level and lists the five valid levels
Kind: error

### T-THINK-23: Summary thinking level from config
Given compaction.thinking = off and the session level is xhigh
When automatic compaction writes a summary
Then the summary request uses the off translation
And the conversation's requests stay at xhigh
Kind: interaction

### T-THINK-24: Summary model style differs from session model
Given the session uses an "effort" model, and compaction.model is a "deepseek" model with compaction.thinking = medium
When a summary is written
Then the summary request uses the DeepSeek translation of the nearest level
Kind: interaction

## PRES

### T-PRES-01: Byte-identical prefix with preserve on
Given a deepseek-style model with preserve on (default)
And no compaction between two requests
When request N and request N+1 are captured
Then request N+1 begins with exactly the bytes of request N's messages
So that the server can reuse its cache
Kind: happy
Note: "exactly the bytes" presumably refers to the message list, not request headers or the final JSON closing brackets.

### T-PRES-02: Earlier replies carry their thinking
Given three earlier assistant replies with thinking, across two user prompts
When the next request is captured
Then all three replies include their thinking, unchanged
Kind: happy

### T-PRES-03: Reply with no thinking gets an empty thinking field
Given an earlier reply made at level off (no thinking)
When later requests are sent with preserve on
Then that reply carries an empty thinking field
And the prefix stays byte-identical across requests
Kind: boundary

### T-PRES-04: Qwen servers are asked to keep earlier thinking
Given a qwen-style model with preserve on
When a request is sent
Then it includes the parameter asking the server to keep earlier thinking in the prompt
Kind: happy

### T-PRES-05: Preserve defaults by style
Given models of styles deepseek, qwen, effort, responses and none with no preserve setting
When requests are captured
Then deepseek, qwen and effort preserve thinking; responses and none use the off behaviour
Kind: happy
Note: the default for responses and none is not stated; this assumes off.

### T-PRES-06: Preserve off sends thinking only since the last user prompt
Given preserve off
And replies R1 (before the last user prompt) and R2, R3 (since it, during tool calls)
When the next request is captured
Then R2 and R3 include their thinking and R1 does not
Kind: happy

### T-PRES-07: Preserve off right after a new user prompt
Given preserve off and the user has just sent a new prompt
When the request is captured
Then no earlier reply carries thinking
Kind: boundary

### T-PRES-08: Changing thinking level keeps the prefix
Given preserve on and earlier replies at high
When the user switches to off and sends a prompt
Then earlier replies still carry their original thinking, and the prefix stays byte-identical
And only the new request's thinking parameter differs
Kind: interaction
Note: whether servers reuse cache when the thinking parameter changes is server-side; only the message prefix is tested.

### T-PRES-09: Compaction breaks the prefix once, then it holds again
Given preserve on and a compaction between requests N and N+1
When N+1 and N+2 are captured
Then N+1 does not start with N, but N+2 starts with exactly the bytes of N+1
Kind: interaction

### T-PRES-10: Prefix survives quit and resume
Given preserve on and a request N sent before quitting
When the session is resumed and the next request is sent
Then it begins with the bytes of request N
So that resumption also hits the cache
Kind: persistence

### T-PRES-11: Preserved thinking counts toward size and pruning
Given preserve on with large thinking blocks
When the context approaches the threshold
Then compaction triggers on time and old thinking is pruned first
Kind: interaction

### T-PRES-12: Thinking with unusual bytes is sent back unchanged
Given an earlier reply whose thinking contains non-ASCII text, trailing whitespace and escape sequences
When it is sent back
Then the bytes match the original exactly
Kind: boundary

### T-PRES-13: Interrupted reply and preserve
Given the user cancelled a reply mid-thinking
When the next request is sent with preserve on
Then the partial reply is sent back consistently (or omitted consistently), and later requests keep that prefix
Kind: interruption
Note: unspecified.

## CFG

### T-CFG-01: Reserve as a percentage
Given compaction.reserve = "25%" on a 204,800-token window
When usage leaves 51,199 tokens free
Then compaction runs, and at 51,200 free it does not
Kind: happy

### T-CFG-02: Reserve as a token count
Given compaction.reserve = 50000
When usage leaves 49,999 tokens free
Then compaction runs
Kind: happy

### T-CFG-03: Does the 16,000-token floor apply to a configured value?
Given compaction.reserve = "5%" or 8000 on a 204,800-token window
When usage leaves 12,000 tokens free
Then compaction runs or not by a documented rule
Kind: boundary
Note: unspecified whether the floor binds only the default.

### T-CFG-04: Invalid reserve values
Given compaction.reserve set in turn to "-5%", "150%", "abc", -1000
When lxa loads the configuration
Then each gives an error naming the setting and the bad value
Kind: error

### T-CFG-05: Reserve as large as the window
Given compaction.reserve = "100%" or 204800
When the user sends a prompt
Then lxa does not compact before every request in a loop; it rejects the value or warns
Kind: boundary

### T-CFG-06: Per-model setting beats global
Given global compaction.keep = 15000 and model-specific keep = 30000
When that model compacts
Then about 30,000 tokens are kept
Kind: interaction

### T-CFG-07: Per-agent setting beats per-model
Given model keep = 30000 and agent keep = 5000
When that agent compacts
Then about 5,000 tokens are kept
And another agent on the same model keeps 30,000
Kind: interaction

### T-CFG-08: Settings fall through individually
Given the agent sets only compaction.thinking, the model sets only compaction.model, and global sets reserve
When that agent compacts
Then all three apply together
Kind: interaction

### T-CFG-09: compaction.model and variant from config
Given compaction.model = "local-small" and compaction.variant = "fast"
When automatic compaction writes a summary
Then the summary request goes to local-small with the fast variant
Kind: happy

### T-CFG-10: /compact options beat config
Given compaction.thinking = off in config
When the user runs `/compact --thinking high`
Then the summary uses high
Kind: interaction

### T-CFG-11: compaction.model names an undefined model
Given compaction.model = "missing"
When lxa loads the configuration or compaction triggers
Then a clear error names "missing", and the session's history is untouched
Kind: error

### T-CFG-12: Unknown compaction key
Given a config with compaction.kep = 20000 (a typo)
When lxa loads it
Then it warns or errors about the unknown key
Kind: error
Note: whether unknown keys are rejected is unspecified.

### T-CFG-13: Config change between sessions takes effect on resume
Given a session saved with keep 15000
When the user changes global keep to 30000 and resumes
Then the next compaction keeps about 30,000
Kind: persistence

### T-CFG-14: Thinking style and level extras per model
Given two models, one "effort" with an off temperature extra, one "qwen" without
When the session switches between them at off
Then the temperature extra appears only for the first model
Kind: interaction

### T-CFG-15: preserve set explicitly overrides the style default
Given a deepseek-style model with preserve = false
When requests are captured
Then the preserve-off behaviour applies
Kind: happy

## Open questions

- Does each retry percentage (85/70/50/35%) apply to the first rejected size or to each newly rejected size? What happens after the 35% attempt fails?
- Is "under half the window" after pruning strict?
- How are "k" values rounded in the divider and footer?
- How near the reserve does the footer turn to the warning colour?
- Does "characters / 4" count code points or bytes?
- What is the estimate when the server reports no usage (first request, servers without counts)?
- What happens when the 16,000-token floor or a configured reserve or keep is as large as or larger than the window?
- Does the floor also bind a configured reserve?
- What is an "exchange"? What happens when the newest exchange alone exceeds keep, or an output straddles the keep line?
- Does one "keep" setting govern both pruning and the kept tail?
- Does the summariser see full or pruned outputs?
- What does lxa do when the summary model's window is smaller than the content?
- After an automatic compaction is cancelled, does it re-trigger on the next request?
- Are prompts typed during compaction queued?
- Are a killed `/compact`'s instructions remembered on resume?
- Does `/compact` on a small or empty context still write a summary?
- What is the argument grammar of `/compact`, and what is a "variant"?
- Does `compaction.auto` off disable the "too long" retry path?
- When and how often is the local→cloud warning shown? Does it cover `/compact --model`?
- What is the nearest-level tie-break (e.g. medium on deepseek)?
- Which level name stands for qwen "on"? What do responses and none offer for off?
- Is the old level restored when switching back to a richer model?
- Does the session level override subagents' own levels?
- What are the preserve defaults for the responses and none styles?
- How are interrupted replies preserved?
- Which takes precedence: level extras or the style's translation?
- Are unknown config keys rejected?
