## RES

### T-RES-01: Continue the last session in this directory
Given a project directory with one session in which the user exchanged three prompts and replies
And lxa was quit with Ctrl+C twice while idle
When the user runs `lxa -c` in that directory
Then the screen shows the three prompts and replies in their original order
And the next prompt the user types is answered in the same session, with the earlier conversation as context
So that the user can pick up work without re-explaining it
Kind: happy

### T-RES-02: `-c` picks this directory's session, not a newer one elsewhere
Given session A in directory /p1, last used yesterday
And session B in directory /p2, last used five minutes ago
When the user runs `lxa -c` in /p1
Then session A is resumed
And nothing from session B appears
So that sessions stay tied to their project
Kind: happy

### T-RES-03: `-c` with no session in this directory
Given a directory in which lxa has never been run
When the user runs `lxa -c`
Then lxa either prints a clear message such as "no session to continue in this directory" or starts a new session, and says which it did
And no session from another directory is resumed
So that the user is never silently attached to the wrong work
Kind: error
Note: The description does not say whether this is an error, with a non-zero exit, or a fallback to a new session.

### T-RES-04: `-c` after `/new` chooses between the old and new sessions
Given session A in this directory
And the user typed `/new`, sent one prompt in session B, then went back to A with `/resume` and sent another prompt
When the user quits and runs `lxa -c`
Then the session resumed is the one the description defines as "last"
So that "last" means what the user expects
Kind: boundary
Note: "Last" may mean the session created last or the session used last. That is undecided.

### T-RES-05: `-c` when the last session was created with `/new` and is empty
Given session A has a long history
And the user typed `/new` and quit before typing anything
When the user runs `lxa -c`
Then the result is predictable: either the empty session B or session A
So that an accidental `/new` does not hide the real work
Kind: boundary
Note: The description does not say whether an empty session is stored or counts as "last".

### T-RES-06: Resume a given session by ID
Given sessions A, B and C in this directory
When the user runs `lxa -s <B's ID>`
Then session B's history is shown and B is the active session
So that the user can return to any older session
Kind: happy

### T-RES-07: Resume with an unknown ID
Given no session has the ID `deadbeef`
When the user runs `lxa -s deadbeef`
Then lxa prints an error naming the ID and exits with a non-zero code
And no new session is created in the database
So that a typo does not quietly start fresh work
Kind: error

### T-RES-08: Resume with an empty or malformed ID
Given any project directory
When the user runs `lxa -s ""`, `lxa -s`, and `lxa -s "../../etc"` in turn
Then each prints a usage or "invalid session ID" error and exits non-zero
And the database is unchanged
So that bad arguments are rejected cleanly
Kind: error

### T-RES-09: `-s` with a session from another directory
Given session X belongs to /p2
When the user runs `lxa -s <X's ID>` in /p1
Then lxa either refuses with a message naming /p2, or resumes X with its tools working in /p2
And tools never run in /p1 under X's history without the user being told
So that file operations never land in the wrong project
Kind: boundary
Note: The description does not say whether a session is bound to its directory when resumed by ID.

### T-RES-10: `/resume` lists this directory's sessions
Given four sessions in this directory and two in another
When the user types `/resume`
Then a list of the four sessions appears, each identifiable by ID, time or first prompt
And the two sessions from the other directory are not listed
So that the user can find the right session
Kind: ux
Note: The list's order and fields are not specified. Most recent first is assumed.

### T-RES-11: Pick a session from `/resume`
Given the `/resume` list is open
When the user selects the second entry
Then that session's history replaces the screen and becomes active
And a later `lxa -c` and the list both still show the session the user left
So that switching never loses a session
Kind: happy

### T-RES-12: `/resume` with only the current session
Given the current session is the only one in this directory
When the user types `/resume`
Then the list shows only the current session, or a message that there are no other sessions
And the user can dismiss the list and carry on unchanged
So that the empty case is not confusing
Kind: boundary

### T-RES-13: `/resume` while agents in the current session are working
Given the main agent and a background subagent are mid-turn
When the user picks another session from `/resume`
Then the user is told what happens to the running agents: they keep running, stop, or are paused
And when the first session is resumed later, its agents carry on from where they were, with nothing duplicated or lost
So that switching sessions does not abandon work silently
Kind: interaction
Note: The description does not say whether a session's agents keep running when it is not the one on screen.

### T-RES-14: Resuming an idle session makes no model call
Given the last session ended with the main agent's reply complete, waiting for the user
When the user runs `lxa -c`
Then no model request is made (checked with a recording proxy) and no tool runs
And the prompt input is ready
So that a resume does not spend tokens or touch files when there was nothing to do
Kind: happy

### T-RES-15: The main agent carries on after kill -9 mid-turn
Given the main agent is in a multi-step turn, between two tool calls
When lxa is killed with `kill -9`
And the user runs `lxa -c`
Then the agent makes its next model call and carries on with the turn, without the user typing anything
And the history shows no gap and no duplicated step
So that a crash costs only the step that was in flight
Kind: interruption

### T-RES-16: Terminal closed mid-turn (SIGHUP)
Given the main agent is mid-turn
When the terminal window is closed
And the user opens a new terminal and runs `lxa -c`
Then the result is the same as after kill -9: the agent carries on from its last stored step
So that closing a window is not worse than a crash
Kind: interruption

### T-RES-17: Ctrl+C twice quits at once, with no prompt
Given agents are working
When the user presses Ctrl+C twice in quick succession
Then lxa exits at once, with no confirmation question
And `lxa -c` brings back every agent where it was
So that quitting is always fast and always safe
Kind: ux
Note: The description does not say what a single Ctrl+C does (cancel the turn, cancel a command, or nothing), or how close the two presses must be.

### T-RES-18: One Ctrl+C does not quit
Given agents are working
When the user presses Ctrl+C once and waits ten seconds
Then lxa is still running
And the screen says what the first press did, or that a second press quits
So that one stray keypress does not end the session
Kind: ux
Note: The behaviour of a single Ctrl+C is not described.

### T-RES-19: An interrupted streaming reply is kept and marked
Given the model is streaming a long reply and about 40% of it is on screen
When lxa is killed with `kill -9`
And the user runs `lxa -c`
Then the partial text appears in the history exactly as far as it got, marked "interrupted"
And the agent then asks the model again, and the new reply appears after the interrupted one
So that the user sees what happened and work continues
Kind: interruption

### T-RES-20: Reply interrupted during the model's thinking
Given the model is streaming thinking and no visible text yet
When lxa is killed and resumed
Then the partial thinking is stored and marked interrupted, and can be found through history search
And the agent asks the model again
So that no part of the stream is lost
Kind: interruption

### T-RES-21: Reply interrupted inside a tool call's arguments
Given the model is streaming a tool call (an edit) and its arguments are half sent
When lxa is killed and resumed
Then the half-written tool call is not executed
And the file the edit targets is unchanged
And the agent asks the model again
So that a broken, partial instruction is never acted on
Kind: interruption

### T-RES-22: Kill after an edit is applied but before its result is stored
Given the agent issues an edit that inserts the line `// MARK` once
And lxa is killed just after the file is written, before the tool result is stored
When the user runs `lxa -c`
Then the file contains `// MARK` exactly once
And the agent receives a result for that edit, either success or "already applied"
So that an edit is never applied twice
Kind: interruption

### T-RES-23: Kill after an edit is recorded but before it is applied
Given the edit tool call is stored
And lxa is killed before the file is touched
When the user runs `lxa -c`
Then the file ends up with the edit applied exactly once, or not applied with the agent told so
And it is never applied twice
So that the stored record and the file agree
Kind: interruption
Note: The description does not say whether an edit that was recorded but not applied is applied on resume or reported as interrupted.

### T-RES-24: Edit whose target changed while lxa was stopped
Given an edit was recorded but not applied when lxa was killed
And the user then changed the target file by hand, so the edit's old text is gone
When the user runs `lxa -c`
Then the edit is not forced onto the file
And the agent receives an error result saying the old text was not found
So that the user's own changes are not overwritten
Kind: interaction

### T-RES-25: A write (full overwrite) interrupted
Given the agent writes a new 2 MB file
And lxa is killed during the write
When the user runs `lxa -c`
Then the file is either complete with the intended content, or the agent is told the write was interrupted
And the file is never left half-written without the agent knowing
So that the agent's picture of the files is true
Kind: interruption
Note: Whether writes are atomic is not described.

### T-RES-26: A running shell command is reported as interrupted
Given the agent runs `sleep 300; echo done >> out.txt`
When lxa is killed with `kill -9` after five seconds
And the user runs `lxa -c` straight away
Then the process group of that command has been killed (no `sleep` from it is left)
And `out.txt` has no "done" line
And the agent's tool result is "interrupted", after which it carries on
So that no stray process keeps changing the project
Kind: interruption

### T-RES-27: A command is not run again on resume
Given the agent runs `echo x >> log.txt; sleep 60`
When lxa is killed during the sleep and resumed
Then `log.txt` contains one "x"
And the command's result is "interrupted"; lxa does not re-run it by itself
So that side effects are not repeated
Kind: interruption

### T-RES-28: A command that finished while lxa was dead
Given the agent runs `sleep 2; touch finished`
And lxa is killed at once, and the orphaned command finishes
When the user runs `lxa -c` ten seconds later
Then the file `finished` exists
And the agent is told "interrupted", not a made-up success
So that the result tells only what lxa saw
Kind: interruption

### T-RES-29: A reused process ID is not killed
Given the agent ran a command that was orphaned when lxa was killed, and the command then exited
And an unrelated process now holds the same PID or process group ID
When the user runs `lxa -c`
Then the unrelated process is still running
So that resume never kills someone else's process
Kind: interruption

### T-RES-30: Children that left the process group
Given the agent ran a command that starts a daemon with `setsid`
When lxa is killed and resumed
Then lxa's behaviour toward the daemon matches its documentation: left running, or found and killed
And the agent is told the command was interrupted
So that the extent of the cleanup is known
Kind: boundary
Note: Only the process group is promised. Processes that escape it are not covered.

### T-RES-31: Shell command timeout
Given the agent runs `sleep 100` with a timeout of 2 seconds
When 2 seconds pass
Then the command's process group is killed within a short margin of the timeout
And the agent's result says it timed out, with any output so far
So that a hung command cannot stall the agent
Kind: boundary

### T-RES-32: Command finishing just under its timeout
Given the agent runs `sleep 1.9; echo ok` with a 2-second timeout
When the command finishes
Then the result is success with output "ok", not a timeout
So that the limit is exact
Kind: boundary

### T-RES-33: Cancel a running command
Given the agent runs `sleep 300`
When the user cancels the command
Then the process group is gone within a second
And the agent's result says the command was cancelled or interrupted
And the agent carries on with its turn
So that the user can stop a slow step without stopping the agent
Kind: happy
Note: The key or command that cancels a running command is not named.

### T-RES-34: Cancel, then quit at once
Given the user has just cancelled a running command
When the user presses Ctrl+C twice within a second
And then runs `lxa -c`
Then the command's result is stored once, as cancelled or interrupted, not both
And the agent carries on
So that two quick interruptions do not leave a contradictory record
Kind: interruption

### T-RES-35: Command that ignores SIGTERM
Given the agent runs `trap '' TERM; sleep 300`
When the user cancels it, or it reaches its timeout
Then the process is still gone within a bounded time (escalation to SIGKILL)
So that cancel always works
Kind: boundary

### T-RES-36: Command with very large output, interrupted
Given the agent runs a command that prints 50 MB
When lxa is killed halfway and resumed
Then the output received so far is kept within the storage rules (start and end readable)
And memory stays within the limit throughout
So that a noisy command cannot blow up the session
Kind: resource

### T-RES-37: Repeated crashes do not duplicate anything
Given the main agent is mid-turn
When lxa is killed and resumed five times in a row, each time within about a second of starting
Then each step in the history appears once
And the file edits in the turn are applied once each
And the number of "interrupted" markers is no more than the number of interruptions that hit something in flight
So that a crash loop cannot corrupt a session
Kind: interruption

### T-RES-38: Kill during the resume itself
Given `lxa -c` has started and is restoring three subagents
When it is killed before the screen settles
And `lxa -c` is run again
Then all agents are restored, and none is duplicated or missing
So that the resume is itself crash-safe
Kind: interruption

### T-RES-39: `--paused` starts nothing
Given the session was killed with the main agent and two subagents mid-turn
When the user runs `lxa -c --paused`
Then the full history is shown and the agents' status shows "paused"
And no model request is made and no tool runs (checked with a proxy and the file system) for 60 seconds
So that the user can inspect the session before anything happens
Kind: happy

### T-RES-40: Unpausing carries on
Given a session resumed with `--paused`
When the user gives the instruction to continue
Then the main agent and both subagents carry on with their next turns
So that pausing is only a delay
Kind: happy
Note: How the user "says so" (a command, a key, any prompt) is not specified.

### T-RES-41: Typing a prompt while paused
Given a session resumed with `--paused`
When the user types a prompt and presses Enter
Then lxa does what its documentation says: the prompt unpauses the agents, or it is queued until the user unpauses
So that the meaning of a prompt while paused is clear
Kind: interaction
Note: Not specified.

### T-RES-42: The paused state across a restart
Given a session resumed with `--paused` and never unpaused
When the user quits and runs `lxa -c` without `--paused`
Then the agents carry on
So that `--paused` belongs to one launch, not to the session
Kind: persistence
Note: It is assumed the pause is not stored.

### T-RES-43: `--paused` on a session that was idle
Given the session ended with the agent waiting for the user
When the user runs `lxa -c --paused`
Then nothing visibly differs from a normal resume, except possibly a "paused" label
And typing a prompt behaves as T-RES-41 says
So that `--paused` is harmless when there is nothing to pause
Kind: boundary

### T-RES-44: Plan stages survive a restart
Given the agent recorded a plan with four stages, two marked done
When lxa is killed and resumed
Then the plan shows the same four stages with the same two done
And the agent carries on from the third stage
So that progress tracking is not lost
Kind: persistence

### T-RES-45: The resume screen shows what is going on
Given a session killed with the main agent waiting on two background subagents, one of them streaming
When the user runs `lxa -c`
Then the screen shows the history in order, the interrupted marker on the partial reply, and each agent's state (running, waiting, paused)
So that the user knows straight away what the agents are doing
Kind: ux

### T-RES-46: An agent stopped by an error stays stopped
Given the main agent stopped on a non-retryable model error (for example 400 Bad Request), and the message was shown
When the user quits and runs `lxa -c`
Then the agent does not call the model again by itself
And the error is visible in the history, and the user can type a prompt to carry on
So that "restart exactly where they were" includes "stopped"
Kind: persistence
Note: It is assumed a stopped agent is not restarted on resume.

### T-RES-47: Rate limit (429) is retried with a visible notice
Given the model endpoint returns 429 twice, then succeeds
When the agent makes a model call
Then the user sees a message that it is retrying (for example "rate limited, retrying in Ns")
And the reply then arrives and the agent carries on
And the history has one reply, not three
So that a temporary limit does not stop the work
Kind: happy

### T-RES-48: Server errors (5xx) are retried
Given the endpoint returns 500, then 502, then 503, then succeeds
When the agent makes a model call
Then each failure produces a visible retry notice and the fourth attempt's reply is used
So that a temporary outage does not stop the work
Kind: happy

### T-RES-49: Backoff grows between attempts
Given the endpoint returns 503 six times
When the agent retries
Then the gaps between attempts do not shrink, and the later gaps are longer than the first (measured at the proxy)
So that a struggling server is not hammered
Kind: boundary
Note: The backoff curve, jitter and maximum delay are not specified.

### T-RES-50: The number or duration of retries is bounded
Given the endpoint returns 503 forever
When the agent makes a model call
Then either retries continue with a visible notice and the user can cancel, or after a documented limit the agent stops with a message
So that the user is never left with a silent, endless wait
Kind: boundary
Note: The description does not say whether retries are capped.

### T-RES-51: Retry-After is honoured
Given a 429 response carries `Retry-After: 7`
When the agent retries
Then the next attempt is made no sooner than 7 seconds later
So that the provider's instruction is respected
Kind: boundary
Note: Not stated. Listed as an assumption.

### T-RES-52: A dropped connection mid-stream
Given the model is streaming a reply and the TCP connection is reset partway
When lxa handles it
Then the user sees a retry notice
And the final history shows a coherent reply, with no duplicated or spliced text, and the partial text either discarded or marked interrupted
So that a network blip does not garble the conversation
Kind: interruption
Note: Whether the partial stream is kept as an interrupted entry (as after a crash) is not specified.

### T-RES-53: A stalled stream
Given the model stream sends some tokens and then nothing, keeping the connection open
When lxa's stall threshold passes
Then lxa abandons the stream, shows a retry notice and retries
So that a hung server cannot freeze the agent
Kind: timing
Note: The stall threshold is not specified.

### T-RES-54: A slow but steady stream is not treated as stalled
Given the model stream sends one token every 2 seconds for 3 minutes
When lxa reads it
Then the reply completes without a retry
So that slow is not mistaken for stalled
Kind: boundary

### T-RES-55: A non-retryable error stops the agent with a message
Given the endpoint returns 401 Unauthorized, or 400 with a body
When the agent makes a model call
Then there is exactly one attempt (no retry)
And the agent stops and the user sees a message that includes the status and the reason
And the user can still type, use `/resume` and quit
So that a configuration problem is reported, not hidden by retrying
Kind: error

### T-RES-56: Kill during a retry wait
Given lxa is waiting 30 seconds before a retry after a 503
When it is killed and `lxa -c` is run
Then the agent makes the model call again, without the user doing anything
And no failed attempt is shown as a reply in the history
So that a crash during backoff loses nothing
Kind: interruption

### T-RES-57: Network down at resume
Given the network is unreachable
When the user runs `lxa -c` on a session that was mid-turn
Then the history loads and the user sees retry notices for the model call
And once the network returns the agent carries on
So that resume works offline as far as it can
Kind: interruption

### T-RES-58: A retrying agent does not hold up the others
Given subagent A's model calls are getting 429 and subagent B's are succeeding
When both run in the background
Then B carries on while A retries
And the screen shows which agent is retrying
So that one agent's trouble is local and visible
Kind: interaction

### T-RES-59: `/new` starts a new session and keeps the old one
Given session A with history
When the user types `/new` and sends a prompt
Then the screen is empty except for the new exchange
And `lxa -s <A's ID>` later shows A's full history
So that starting fresh never discards work
Kind: happy

### T-RES-60: `/new` while the old session's agents are working
Given session A's main agent and a background subagent are mid-turn
When the user types `/new`
Then the user is told what happens to A's agents
And when A is later resumed, its agents are where the description says (stopped mid-turn and carrying on, or finished)
So that `/new` does not abandon work silently
Kind: interaction
Note: Not specified.

### T-RES-61: A session whose project directory has moved
Given session A was in /p1
And /p1 has been renamed to /p1-old
When the user runs `lxa -s <A's ID>` from /p1-old
Then lxa either reattaches A to the new path or explains clearly why it cannot
And tool calls never act on a path that no longer exists without an error
So that a moved project is handled sensibly
Kind: boundary
Note: The description does not say how a session is tied to its directory (path, inode, or something else).

### T-RES-62: The same directory reached through a symlink
Given /p is a symlink to /real/p, and a session was made in /real/p
When the user runs `lxa -c` in /p
Then the session is found, or not, as documented
So that the rule for "the same directory" is predictable
Kind: boundary
Note: Not specified.

### T-RES-63: Files changed outside lxa between quit and resume
Given the agent had read `a.txt`
And the user changed `a.txt` while lxa was not running
When the session resumes and the agent edits `a.txt`
Then the edit applies to the current content, or fails clearly if its old text is gone
And the user's change is never silently reverted
So that resume does not assume the world stood still
Kind: interaction

### T-RES-64: Resuming a long session is fast
Given a session with 5,000 entries and 500 MB of stored tool output
When the user runs `lxa -c`
Then the screen is usable within a few seconds, a figure to be agreed
And memory stays within the limits in T-STORE-21
So that long sessions stay pleasant to resume
Kind: resource
Note: No resume-time target is given.

## SUB

### T-SUB-01: A foreground subagent: the parent waits
Given the main agent starts a foreground subagent to list the TODOs in `src/`
When the subagent runs
Then the main agent takes no step until the subagent finishes
And the main agent's next step includes the subagent's result
So that the parent can rely on the answer before going on
Kind: happy

### T-SUB-02: A background subagent: the parent carries on
Given the main agent starts a background subagent with a slow task (a 20-second sleep in a shell command)
When both run
Then the main agent completes steps while the subagent is still working (timestamps overlap)
And the subagent's completion can later be waited for or is reported to the parent
So that the work runs in parallel
Kind: happy

### T-SUB-03: Nested subagents three levels deep
Given the main agent starts subagent S1, which starts S2, which starts S3
When S3 returns a value
Then S2 receives it, then S1, then the main agent, each in a following step
So that work can be divided recursively
Kind: happy

### T-SUB-04: A limit on nesting depth
Given a prompt that makes each subagent start one more subagent
When nesting reaches a large depth (for example 50)
Then either there is a documented limit and the agent gets an error result, or nesting carries on within the memory bounds
And lxa does not crash
So that runaway recursion is contained
Kind: boundary
Note: No depth limit is described.

### T-SUB-05: Many subagents at once
Given the main agent starts 20 background subagents, each doing small work
When all run
Then all 20 complete and their results reach the parent
And memory stays within the limits in T-STORE-20
So that fan-out works at scale
Kind: resource

### T-SUB-06: Background subagents carry on after kill -9
Given three background subagents are mid-turn, one in a model call, one in a shell command and one between steps
When lxa is killed with `kill -9` and `lxa -c` is run
Then all three carry on without user input
And the one in a model call shows an interrupted reply and asks again
And the one in a shell command is told "interrupted"
And the one between steps makes its next call
So that every agent survives the crash, not only the main one
Kind: interruption

### T-SUB-07: A nested foreground chain carries on after a crash
Given main waits on S1 in the foreground, S1 waits on S2 in the foreground, and S2 is mid-turn
When lxa is killed and resumed
Then S2 carries on, then S1 gets S2's result, then main gets S1's
And no agent starts its own task over
So that the waiting structure is restored exactly
Kind: interruption

### T-SUB-08: A subagent finished just before the crash, before its parent was told
Given background subagent S's final result is stored
And lxa is killed before the parent has taken another step
When `lxa -c` is run
Then the parent receives S's result exactly once
And S does not run again
So that completed work is neither lost nor redone
Kind: interruption

### T-SUB-09: Wait for one subagent
Given background subagents A and B are running
When the parent waits for A only
Then the parent wakes when A finishes, even while B is still running
So that a parent can wait selectively
Kind: happy

### T-SUB-10: Wait for several subagents
Given background subagents A, B and C are running
When the parent waits for A and C
Then the parent wakes at the time the documented rule gives (when both have finished, or when either has), with the result or results
So that waiting for several is predictable
Kind: happy
Note: The description does not say whether waiting for several means all of them or any of them.

### T-SUB-11: Wait for a subagent that has already finished
Given background subagent A finished earlier, and its result was not yet consumed
When the parent waits for A
Then the wait returns at once with A's result
So that there is no race between finishing and waiting
Kind: boundary

### T-SUB-12: Wait twice for the same subagent
Given the parent waited for A and received its result
When the parent waits for A again
Then it gets A's result again, or a clear "already finished, result delivered" answer, at once
And it never blocks forever
So that a repeated wait is safe
Kind: boundary

### T-SUB-13: Wait for an unknown subagent
Given no subagent has the ID `zzz`
When the parent waits for `zzz`
Then the tool returns an error at once, naming the ID
So that a mistaken ID cannot hang the agent
Kind: error

### T-SUB-14: Wait for a subagent that is not the caller's child
Given main started S1 and S2, and S1 started S1a
When S2 waits for S1a, or S1a waits for S2
Then the rule is enforced as documented, either an error or allowed
So that the agent hierarchy is respected
Kind: boundary
Note: The description does not say who may wait for whom.

### T-SUB-15: Wait with no subagents running
Given the parent has no running subagents
When the parent waits for "any subagent"
Then the tool returns at once with a clear answer, not a block
So that an agent cannot stall itself
Kind: boundary

### T-SUB-16: A wait in progress survives a restart
Given the parent is waiting for background subagents A and B
When lxa is killed and resumed
Then the parent is still waiting, A and B carry on, and the parent wakes as it would have
So that waiting is part of the stored state
Kind: persistence

### T-SUB-17: A parent and child each waiting for the other
Given the parent waits for child C
And C waits for a message from the parent
When both are waiting
Then lxa detects the deadlock and tells the agents or the user, or the user can see that both are waiting and break it, for example by cancelling or typing an Alt+Enter prompt
So that a deadlock is visible and recoverable
Kind: interaction
Note: No deadlock handling is described.

### T-SUB-18: A subagent that fails
Given the endpoint returns 401 to subagent S's model calls only
When S makes a call
Then S stops, and its parent receives a failure result naming the error
And the parent carries on
So that a failed child does not hang its parent
Kind: error

### T-SUB-19: A background subagent outlives its parent's turn
Given the main agent starts background subagent S and ends its turn, waiting for the user
When S finishes two minutes later
Then the user sees that S finished
And either the main agent takes a turn with S's result, or the result is given to it at its next turn, as documented
So that background results are never silently dropped
Kind: interaction
Note: The description does not say whether a background completion starts a turn for an idle parent.

### T-SUB-20: Subagents are paused by `--paused`
Given background subagents were mid-turn when lxa was killed
When the user runs `lxa -c --paused`
Then no subagent makes a model call or runs a tool until the user continues
So that a pause covers the whole tree
Kind: interaction

### T-SUB-21: Two agents edit the same file
Given the main agent and a background subagent both edit `config.txt` at about the same time, on different lines
When both edits complete
Then the file contains both edits, or one agent gets a clear error that the file changed
And the file is never torn or mixed
So that concurrent agents do not corrupt files
Kind: interaction
Note: Concurrent file access is not described.

### T-SUB-22: The user can see each subagent
Given three subagents are running, one of them nested
When the user looks at the screen
Then each is shown with an identifier, its parent and its state (running, waiting, retrying, done, failed)
And the user can view a subagent's own transcript
So that delegated work is not a black box
Kind: ux
Note: How subagent transcripts are viewed is not specified.

### T-SUB-23: A subagent's view after a resume
Given subagent S was in the middle of a multi-step task when lxa was killed
When the session resumes and S carries on
Then S's next model request contains its own prior steps, the same ones as before the crash
So that the subagent does not lose its context
Kind: persistence

## MAIL

### T-MAIL-01: A message from parent to child arrives at the child's next step
Given background subagent C is in the middle of a 10-second shell command
When the parent sends C the message "also check README"
Then C's command is not interrupted
And C's next model request contains the message
So that messages arrive at a safe point
Kind: happy

### T-MAIL-02: A message from child to parent
Given background subagent C sends its parent "found 3 issues so far"
When the parent takes its next step
Then the parent's model request contains that message, labelled as from C
So that children can report progress
Kind: happy

### T-MAIL-03: Messages arrive in the order they were sent
Given the parent sends C "one", "two" and "three" in quick succession
When C takes its next step
Then C sees them in the order one, two, three, all at that step or over its next steps
So that the conversation between agents stays coherent
Kind: boundary
Note: The description does not say whether several waiting messages arrive together or one per step.

### T-MAIL-04: Messages from several children
Given children A and B each send the parent two messages, interleaved in time
When the parent takes its next steps
Then each message arrives exactly once, labelled with its sender
And each child's own messages keep their order
So that many senders do not cause loss or confusion
Kind: interaction

### T-MAIL-05: Waiting for a message
Given the parent waits for a message
When child C sends one 15 seconds later
Then the parent wakes within about a second and sees the message
So that agents can coordinate without polling
Kind: happy

### T-MAIL-06: A message sent but not delivered before a crash
Given the parent sent C a message while C was in a shell command
And lxa is killed before C takes its next step
When `lxa -c` is run
Then C receives the message at its first step after the resume, exactly once
So that messages survive a crash
Kind: interruption

### T-MAIL-07: A delivered message is not delivered again
Given C received a message in a model request
And lxa is killed while that request was streaming
When `lxa -c` is run and C asks the model again
Then the retried request contains the message once
And no later step contains it again
So that a resume does not duplicate messages
Kind: interruption

### T-MAIL-08: A message to a subagent that has finished
Given child C has finished
When the parent sends C a message
Then the parent gets a clear result: an error saying C has finished, or a stated rule (C is woken, or the message is kept)
So that messages are never silently lost
Kind: error
Note: Not specified.

### T-MAIL-09: A message to an unknown agent
Given no agent has the ID `nobody`
When an agent sends a message to `nobody`
Then the tool returns an error naming the ID
So that a mistake is reported
Kind: error

### T-MAIL-10: A message to a grandchild or a sibling
Given main started S1 and S2, and S1 started S1a
When main sends to S1a, or S1 sends to S2
Then the documented rule is applied (allowed, or rejected with an error)
So that who may talk to whom is predictable
Kind: boundary
Note: Only parent-child messaging is described.

### T-MAIL-11: An empty message
Given child C is running
When the parent sends C an empty message
Then it is rejected with an error, or delivered as an empty message, consistently
So that the edge case is defined
Kind: boundary

### T-MAIL-12: A very large message
Given child C is running
When the parent sends C a 1 MB message
Then it is delivered intact, or rejected with a size error
And memory stays within the limits
So that a large payload is handled
Kind: resource
Note: No message size limit is given.

### T-MAIL-13: Messages wait while the session is paused
Given a message to C was pending when lxa was killed
When the user runs `lxa -c --paused`
Then C does not run, and the message stays pending
And after the user continues, C receives it at its next step
So that pausing does not drop or deliver messages
Kind: interaction

### T-MAIL-14: Messages appear in the history and in search
Given the parent and child exchanged a message containing "zebra-token-42"
When the user searches the history for "zebra-token-42"
Then the message is found, with its sender, recipient and time
So that agent coordination can be audited
Kind: interaction

### T-MAIL-15: A message arrives while the recipient waits on something else
Given the parent is waiting for subagent A to finish
When child B sends the parent a message
Then the parent either wakes to read the message or keeps it until A finishes, as documented
And the message is not lost either way
So that waits and messages work together
Kind: interaction
Note: The description does not say whether a message ends a wait for a subagent.

### T-MAIL-16: Waiting for a message while a child finishes without sending one
Given the parent waits for a message
And its only child finishes without sending any message
When the child finishes
Then the parent is woken and told, or the user can see the parent is stuck and act
So that a wait for a message cannot hang silently forever
Kind: interaction
Note: Not specified.

## QUEUE

### T-QUEUE-01: When idle, Enter sends at once
Given the agent is idle, waiting for the user
When the user types "hello" and presses Enter
Then the agent starts a turn with "hello" at once
So that the ordinary case needs no queue
Kind: happy

### T-QUEUE-02: Enter during a turn queues until the turn ends
Given the agent is mid-turn
When the user types "next: add tests" and presses Enter
Then the prompt is shown as queued
And the agent's current turn does not see it
And when the turn ends, the agent starts a new turn with that prompt
So that the user can plan ahead without derailing the current work
Kind: happy

### T-QUEUE-03: Alt+Enter is delivered at the next step
Given the agent is mid-turn, running a 10-second shell command
When the user types "use port 8081" and presses Alt+Enter
Then the command is not interrupted
And the agent's next model request in the same turn contains the prompt
So that the user can steer work as it happens
Kind: happy

### T-QUEUE-04: Several queued prompts keep their order
Given the agent is mid-turn
When the user queues "A", "B" and "C" with Enter
Then they are delivered in the order A, B, C
And each is delivered once
So that the user's sequence is respected
Kind: boundary
Note: The description does not say whether queued prompts are delivered one per turn or joined into one.

### T-QUEUE-05: Enter and Alt+Enter mixed
Given the agent is mid-turn
When the user queues "later" with Enter, then "now" with Alt+Enter
Then "now" arrives at the next step of the current turn
And "later" arrives when the turn ends
So that the two kinds of queueing do not interfere
Kind: interaction

### T-QUEUE-06: Edit a queued prompt
Given "fix bug 12" is queued
When the user edits it to "fix bug 13"
Then the agent later receives "fix bug 13", not "fix bug 12"
So that the user can correct a prompt before it is sent
Kind: happy

### T-QUEUE-07: Delete a queued prompt
Given "deploy now" is queued
When the user deletes it
Then the agent never receives it
And it is gone from the screen
So that the user can take back a prompt
Kind: happy

### T-QUEUE-08: Editing at the moment of delivery
Given "X" is queued and the turn is about to end
When the user saves an edit to "Y" at the same moment the turn ends
Then the agent receives exactly one of "X" or "Y"
And the screen shows the one that was actually sent
And the user is told if the edit came too late
So that a race never sends both, neither, or half
Kind: interruption

### T-QUEUE-09: A delivered prompt cannot be edited or deleted
Given a queued prompt has been delivered
When the user tries to edit or delete it
Then lxa refuses, or no longer offers the action
And the history is unchanged
So that the record matches what the agent was told
Kind: boundary

### T-QUEUE-10: Queued prompts survive kill -9
Given "A" (Enter) and "B" (Alt+Enter) are queued
When lxa is killed with `kill -9` and `lxa -c` is run
Then both are shown as queued again, in order and with their kind
And B arrives at the next step and A at the end of the turn, each once
So that typed intentions are not lost
Kind: persistence

### T-QUEUE-11: A prompt queued just before the kill
Given the agent is mid-turn
When the user presses Enter on "urgent" and lxa is killed 10 ms later
Then after `lxa -c` the prompt "urgent" is queued, or (if lxa never acknowledged it on screen) it is absent
And it is never half-stored or delivered twice
So that the moment of acknowledgement defines durability
Kind: interruption
Note: The description does not say when a queued prompt is durable. The scenario assumes "once shown as queued".

### T-QUEUE-12: Edits and deletions survive a restart
Given the user edited queued "P1" to "P1-edited" and deleted queued "P2"
When lxa is killed and resumed
Then the queue shows "P1-edited" only
And "P2" does not come back
So that queue changes are durable
Kind: persistence

### T-QUEUE-13: An Alt+Enter prompt delivered just before a crash
Given an Alt+Enter prompt was included in a model request that was streaming when lxa was killed
When `lxa -c` is run
Then the retried request contains the prompt once
And the prompt no longer shows as queued
So that a crash does not deliver it twice or bring it back to the queue
Kind: interruption

### T-QUEUE-14: The queue while paused
Given prompts are queued and the session is resumed with `--paused`
When the user does not continue
Then nothing is delivered, and the user can still edit and delete the queued prompts
So that pausing gives time to revise
Kind: interaction

### T-QUEUE-15: An empty or whitespace-only prompt
Given the agent is mid-turn
When the user presses Enter on an empty line, or on a line of spaces
Then nothing is queued
So that stray keypresses do not create empty turns
Kind: boundary

### T-QUEUE-16: A very large pasted prompt
Given the agent is mid-turn
When the user pastes a 1 MB prompt and presses Enter
Then it is queued and later delivered intact, or a size limit error is shown
And the interface stays responsive
So that large pastes are handled
Kind: resource

### T-QUEUE-17: Multi-line and Unicode text survives a restart byte for byte
Given the user queues a prompt with newlines, tabs, emoji and right-to-left text
When lxa is killed and resumed and the prompt is delivered
Then the delivered text is byte-identical to what was typed
So that the user's prompt is not altered
Kind: persistence
Note: How a newline is entered, given that Enter submits, is not specified.

### T-QUEUE-18: Queueing while the agent is retrying
Given the agent is in a backoff wait after a 503
When the user queues with Enter and with Alt+Enter
Then the Alt+Enter prompt goes into the next model request (the retry), or the one after it, as documented
And the Enter prompt waits for the turn to end
So that retries and queueing combine cleanly
Kind: interaction

### T-QUEUE-19: Queued prompts when the agent has stopped on an error
Given the agent stopped on a non-retryable error with "A" queued
When the user looks at the queue
Then "A" is still queued, and either it is delivered now or the user can send it
And it is not silently discarded
So that an error does not swallow the user's prompts
Kind: interaction
Note: Not specified.

### T-QUEUE-20: Queued prompts go to the main agent while a foreground subagent runs
Given the main agent waits on a foreground subagent
When the user presses Alt+Enter on "stop after the first file"
Then the prompt goes to the main agent, at its next step, or at the subagent's next step if lxa documents that rule
And the screen shows which agent will get it
So that the user knows whom they are steering
Kind: interaction
Note: The description does not say whether a user prompt can be aimed at a subagent.

### T-QUEUE-21: Queued prompts and `/new`
Given "A" is queued in session S1
When the user types `/new`
Then "A" is not delivered in the new session S2
And resuming S1 shows "A" still queued, or the user is told it was dropped
So that prompts stay with their session
Kind: interaction

### T-QUEUE-22: The queue is clearly shown
Given three prompts are queued, two with Enter and one with Alt+Enter
When the user looks at the screen
Then each is listed with its text (or start of it), its kind (end of turn or next step) and its position
And it is clear how to edit or delete each one
So that the user is in control of what will be sent
Kind: ux

## SEARCH

### T-SEARCH-01: The user finds text from a recent reply
Given the agent's reply contained "flux capacitor"
When the user searches the history for "flux capacitor"
Then the result lists that reply, with its position or time
And the user can open it in full
So that past conversation is easy to find
Kind: happy

### T-SEARCH-02: Search finds compacted content
Given a session long enough to have been compacted, and an early tool result containing "ERR-7731"
When the user searches, and when the agent calls `history_search` for "ERR-7731"
Then both find the early entry
And `history_read` returns its full original text, not the summary
So that compaction does not lose information
Kind: happy

### T-SEARCH-03: Search covers every kind of entry
Given a session in which a distinct marker appears in a prompt, a reply, thinking, a tool call's arguments, a tool result and a message between agents
When each marker is searched for
Then each is found in its own kind of entry
So that nothing stored is beyond reach
Kind: happy

### T-SEARCH-04: Search covers subagents
Given only subagent S2 (nested under S1) used the word "quokka"
When the main agent calls `history_search` for "quokka"
Then the result includes S2's entry, labelled as from S2
So that the whole session is searchable, not only the main agent's part
Kind: happy
Note: Whether a subagent's search sees its parent's and siblings' history is not specified.

### T-SEARCH-05: Search inside a large compressed tool output
Given a tool output of 2 MB, stored compressed, with "NEEDLE-99" only in the middle (not in the inline start or end)
When the user searches for "NEEDLE-99"
Then the entry is found
And `history_read` shows the full output, including the needle
So that compression does not hide content from search
Kind: interaction

### T-SEARCH-06: No matches
Given no entry contains "xyzzy-none"
When the user searches for it
Then the user sees a clear "no matches" message
And `history_search` returns an empty result, not an error
So that "nothing found" is distinct from "search failed"
Kind: boundary

### T-SEARCH-07: An empty query
Given any session
When the user or the agent searches with an empty or whitespace-only query
Then an error or a usage hint is returned, not every entry
So that an accidental empty search is harmless
Kind: error

### T-SEARCH-08: Special characters in a query
Given entries containing `a"b`, `x*y`, `foo OR bar`, `-flag`, `%_`, `\n` and `'; DROP TABLE`
When each is searched for literally
Then each search returns its entry and no error
And the database is unchanged
So that search syntax and SQL cannot break or be abused
Kind: error

### T-SEARCH-09: Case and Unicode
Given entries containing "Résumé" and "STRASSE"
When the user searches for "résumé", "resume" and "straße"
Then the results follow a documented rule for case and accent matching
So that the user can predict what is found
Kind: boundary
Note: Case-sensitivity and Unicode folding are not specified.

### T-SEARCH-10: Read an entry that does not exist
Given any session
When the agent calls `history_read` with an ID that does not exist, or a negative one
Then the tool returns an error naming the ID
So that a bad reference is reported
Kind: error

### T-SEARCH-11: Many matches are bounded
Given 10,000 entries contain the word "the"
When the agent calls `history_search` for "the"
Then the result is limited in size, with a way to get more (paging or a count)
And the tool result does not flood the model's context
So that search stays usable at scale
Kind: resource
Note: Result limits and paging are not specified.

### T-SEARCH-12: Search finds content from before a restart
Given a marker was written before a kill -9
When the session is resumed and searched
Then the marker is found
So that search covers the whole stored session
Kind: persistence

### T-SEARCH-13: Search stays within the session
Given the marker "only-in-A" exists in session A
When the user searches in session B for "only-in-A"
Then there are no matches
So that sessions do not leak into each other
Kind: boundary
Note: The description says "the whole session". Searching across sessions is assumed not to be offered.

### T-SEARCH-14: The text of an interrupted reply is searchable
Given a reply was interrupted after streaming "PARTIAL-55"
When the session is resumed and searched for "PARTIAL-55"
Then the interrupted entry is found and shown as interrupted
So that partial content is not hidden
Kind: interaction

### T-SEARCH-15: Entries written a moment ago are searchable
Given the agent's tool result containing "fresh-123" was stored a second ago
When the agent's next step calls `history_search` for "fresh-123"
Then it is found
So that the agent can rely on search for its latest work
Kind: boundary

### T-SEARCH-16: Search while other agents write
Given four background subagents are writing entries constantly
When the user searches repeatedly
Then each search returns consistent results, without errors or "database is locked" failures
And the agents are not visibly slowed
So that searching does not interfere with work
Kind: interaction

### T-SEARCH-17: Search speed on a large session
Given a session with 50,000 entries and 1 GB of stored output
When the user searches for a rare word
Then results appear within a stated time (for example under 1 second)
So that search stays useful as sessions grow
Kind: resource
Note: No search-time target is given.

### T-SEARCH-18: Results show where the match is
Given a word matches in three entries from different agents
When the user views the results
Then each shows the agent, the kind of entry, the time and a snippet around the match
And selecting one opens the full entry
So that the user can judge a result before reading it
Kind: ux

## STORE

### T-STORE-01: A tool call is stored before it runs
Given the agent decides to run `touch created.txt`
When lxa is killed at the earliest possible moment after the command starts (for example from a wrapper that kills lxa)
Then the database already contains the tool call with its arguments
So that every action taken has a record
Kind: interruption

### T-STORE-02: A prompt is stored before it is sent to the model
Given the user sends a prompt
When the network is blocked and lxa is killed while the request is pending
Then on resume the prompt is in the history
And it is sent again, not lost
So that nothing the user typed is lost because the model was not reached
Kind: interruption

### T-STORE-03: Output over 16 KB is stored compressed, with the start and end readable
Given a tool prints 200 KB of text with distinct markers in the first and last lines
When the result is stored
Then the stored row is clearly smaller than 200 KB
And the first and last parts are readable inline in the database (for example with the `sqlite3` CLI) without decompressing
And `history_read` returns all 200 KB exactly
So that storage is compact and still inspectable
Kind: happy

### T-STORE-04: The 16 KB limit exactly
Given tool outputs of exactly 16,384 bytes, 16,385 bytes, 16,000 bytes and 16,001 bytes
When each is stored
Then only the outputs over the limit are compressed, by the documented definition of KB
And all four read back byte-identical
So that the limit is precise and round-trips are lossless
Kind: boundary
Note: The description does not say whether 16 KB means 16,000 or 16,384 bytes, or whether the size is counted in bytes or characters.

### T-STORE-05: An empty tool output, and a one-byte output
Given tools that print nothing, and a single "x"
When they are stored and read back
Then the results are an empty result and "x"
And "empty" is not shown as "missing"
So that the smallest outputs work
Kind: boundary

### T-STORE-06: Binary output and output that is not UTF-8
Given a tool prints 100 KB of random bytes, including NUL and invalid UTF-8
When it is stored and read back
Then the bytes round-trip exactly, or a documented, lossless representation is used
And the inline start and end do not break the screen
So that unusual output is not corrupted
Kind: boundary

### T-STORE-07: Output that does not compress
Given a tool prints 1 MB of random base64
When it is stored
Then it is stored correctly, possibly larger than plain text
And it reads back identically
So that the worst case for compression still works
Kind: boundary

### T-STORE-08: Inline start and end split a multi-byte character
Given an output over 16 KB in which the inline cut points fall inside 4-byte emoji
When the inline parts are viewed
Then they show valid text, without broken characters
And the full read is still exact
So that previews are always displayable
Kind: boundary

### T-STORE-09: Very large output
Given a tool prints 500 MB
When it is stored
Then lxa's memory stays under 100 MB throughout
And the stored entry can be read back, or a documented cap applies and is shown
So that huge outputs cannot exhaust memory
Kind: resource
Note: No cap on total stored output is described.

### T-STORE-10: The database survives kill -9 during heavy writing
Given five agents are writing entries constantly
When lxa is killed with `kill -9` at 20 random moments over repeated runs
Then after each, `PRAGMA integrity_check` returns ok
And `lxa -c` resumes
So that crashes never corrupt the store
Kind: interruption

### T-STORE-11: Durability after power loss
Given an entry was shown on screen as complete (for example a finished tool result)
When the machine loses power (simulated with a VM reset or a dropped write cache)
Then after reboot the entry is in the database, and the database passes its integrity check
So that what the user saw recorded really was recorded
Kind: persistence

### T-STORE-12: Disk full
Given the disk holding the database has 0 bytes free
When the agent tries to store its next entry
Then the user sees a clear "disk full" style error, and the agent stops before taking the action
And after space is freed, `lxa -c` resumes with the database intact
So that running out of space is safe
Kind: error

### T-STORE-13: The database cannot be written
Given the database file or its directory is read-only
When the user runs `lxa` or `lxa -c`
Then lxa reports the problem with the path and exits non-zero, or opens the session read-only
And no agent runs without storage
So that no action is ever taken without a record
Kind: error

### T-STORE-14: A corrupted database
Given the database file has been overwritten with garbage in its middle pages
When the user runs `lxa -c`
Then lxa reports corruption clearly, naming the file
And it does not silently start a new empty session over it, or overwrite it
So that a damaged file can still be recovered
Kind: error

### T-STORE-15: A database from a newer version of lxa
Given the database was written by a newer lxa with a newer schema
When an older lxa opens it
Then the older lxa refuses with a version message and changes nothing
So that a downgrade does not destroy data
Kind: error

### T-STORE-16: Only one process drives a session
Given process P1 is running session S with agents working
When the user runs `lxa -s <S>` in another terminal (P2)
Then P2 runs no agents (no model calls, no tools) for S
And P2 tells the user that S is in use by another process, then exits or opens read-only
And P1 carries on unaffected
So that two drivers never act on the same session
Kind: interaction
Note: The description does not say whether P2 exits or offers a read-only view.

### T-STORE-17: Two processes start at the same moment
Given session S is not open
When two `lxa -s <S>` processes are started within a millisecond of each other, 50 times
Then in every trial exactly one runs agents
So that the lock has no race
Kind: interruption

### T-STORE-18: A stale lock after kill -9
Given P1 drove S and was killed with `kill -9`
When the user runs `lxa -c`
Then the new process takes over S at once, without the user removing a lock by hand
So that a crash does not lock the user out
Kind: persistence

### T-STORE-19: A lock held by a frozen process
Given P1 drives S and is stopped with SIGSTOP
When P2 opens S
Then P2 does not run S's agents while P1 is alive
And it explains that P1 holds S, with P1's PID
So that a frozen owner is not overridden
Kind: boundary

### T-STORE-20: Memory stays under 50 MB with several subagents
Given a session with the main agent and four active subagents, run for 2 hours with ordinary tool use
When resident memory (RSS) is sampled every second
Then it stays under 50 MB at typical moments and never exceeds 100 MB
So that lxa stays light on the user's machine
Kind: resource
Note: "Should stay under 50 MB" is a soft target. The pass criterion for it (for example the median or the 95th percentile) is not specified.

### T-STORE-21: Memory does not grow with session length
Given a session with 20,000 entries and several compactions
When the session runs for another 1,000 steps
Then the peak RSS is not significantly higher than at 1,000 entries, and never over 100 MB
So that long sessions do not slowly exhaust memory
Kind: resource

### T-STORE-22: Memory on resume of a huge session
Given a session with 1 GB of stored data
When it is resumed and scrolled through
Then RSS never exceeds 100 MB
So that the history is not loaded all at once
Kind: resource

### T-STORE-23: Memory with many subagents
Given 20 subagents running at once, each with moderate history
When RSS is sampled
Then it never exceeds 100 MB
So that the hard limit holds under fan-out
Kind: resource
Note: Whether the limit applies to every count of subagents, or only to "several", is not specified.

### T-STORE-24: Writes from concurrent agents stay ordered
Given five agents write entries concurrently
When the history is read back
Then each agent's entries are in the order that agent produced them
And each cause appears before its effect (a message is sent before it is delivered, a tool call before its result)
So that the stored story is coherent
Kind: interaction

### T-STORE-25: Sessions in different directories are separate
Given sessions in /p1 and /p2 running at the same time in two processes
When both write heavily
Then neither blocks the other noticeably, and neither sees the other's entries
So that projects stay independent
Kind: interaction
Note: The description does not say whether there is one database per project or one shared database.

### T-STORE-26: The clock goes backwards
Given the system clock is moved back one hour in the middle of a session
When the session goes on, is restarted and is searched
Then the order of entries stays correct, and `-c` still picks the right session
So that ordering does not depend on the wall clock alone
Kind: boundary

### T-STORE-27: The database grows in line with content
Given a session that writes 100 MB of tool output in total, most of it compressible
When the database file size is measured
Then it is well under 100 MB, and does not grow while idle
So that storage use is reasonable
Kind: resource
Note: No size target or clean-up policy is described.

## Open questions

- What does a single Ctrl+C do, and how close together must two presses be to quit?
- What does `lxa -c` do in a directory with no session: an error (with what exit code) or a new session?
- Does "last session" mean the one created last or the one used last? Does an empty session from `/new` count?
- Is a session bound to a directory path? What happens with `-s` from another directory, a moved project or a symlink?
- When the user switches away with `/resume` or `/new`, do the old session's agents keep running, stop, or pause?
- How does the user "say so" after `--paused`? Does typing a prompt unpause? Is the pause stored?
- When an edit was recorded but not applied before a crash, is it applied on resume or reported as interrupted? Is a whole-file write atomic?
- What happens to processes that leave the command's process group (for example with `setsid`)?
- Waiting for "several" subagents: does it end when all finish or when any one does? Who may wait for whom?
- Can agents message grandchildren or siblings? What happens to a message sent to a finished subagent? Does a message end a wait for a subagent?
- Is there deadlock detection between agents waiting on each other?
- Does a background subagent finishing start a turn for an idle parent?
- Is there a limit on subagent nesting depth, on their number, or on message size?
- Are several queued Enter prompts delivered one per turn or joined into one? When is a queued prompt durable? Where do user prompts go while a foreground subagent runs? How is a newline entered in a prompt?
- What happens to queued prompts when the agent stops on an error, or on `/new`?
- Are model-call retries capped (by count or time)? What is the backoff curve? Is `Retry-After` honoured? What is the stall threshold? Is a partial stream after a dropped connection kept as an interrupted entry?
- Does 16 KB mean 16,000 or 16,384 bytes, counted in bytes or characters? Is there a cap on stored output size, or on the database's size?
- What is search's rule for case and Unicode? Can a subagent search other agents' history? Are search results limited or paged? Is there a search-time target?
- Is there one database per project or one shared database, and where is it stored?
- Does a second process opening a busy session exit, or open it read-only?
- How is "should stay under 50 MB" measured, and does the 100 MB hard limit hold for any number of subagents?
- How does the user view a subagent's transcript, and how is a running command cancelled (which key or command)?
