Design black-box test scenarios for session persistence and resume in "lxa", a terminal
coding agent. Area codes: RES for resume, SUB for subagents, MAIL for messages between
agents, QUEUE for queued prompts, SEARCH for history search, STORE for storage.

What it does:
- A session is a conversation in one project directory. Everything (prompts, replies,
  the model's thinking, tool calls and their results) is stored in one SQLite database as
  it happens, before the action it describes is taken.
- The main agent can start subagents to do parts of the work, in the foreground (the
  parent waits) or in the background (the parent carries on). Subagents can start their
  own subagents. A parent and its subagents can send each other messages; a message is
  delivered at the recipient's next step. A parent can wait for one or several subagents,
  or for a message.
- Tools: read, write and edit files; list, glob and grep; run shell commands (with a
  timeout; a running command can be cancelled); plan (record stages of work);
  start/message/wait for subagents; search and read the session's history.
- The user may quit at any time (Ctrl+C twice, no confirmation), or the process may be
  killed (kill -9, power loss, terminal closed).
- "lxa -c" continues the last session in this directory; "lxa -s ID" a given one;
  "/resume" in the app picks from a list. On resume the main agent AND every subagent
  restart exactly where they were and carry on with their next turns, without the user
  doing anything. "--paused" resumes without carrying on, until the user says so.
- A model reply that was streaming when lxa stopped is kept as far as it got, marked
  interrupted, and the agent asks the model again. A shell command that was running is
  treated as interrupted (its process group is killed if it is still alive); the agent is
  told "interrupted" as the result. A file edit is never applied twice.
- Only one lxa process may drive a session at a time; a second one opening the same
  session must not run its agents.
- The user can type prompts while agents work. Enter queues a prompt until the current
  turn ends; Alt+Enter delivers it at the next step. Queued prompts survive a restart and
  can be edited or deleted until delivered.
- History search: the agent (tools history_search/history_read) and the user can search
  the whole session's text, including parts that were compacted (summarised for the
  model and no longer sent to it), and read any old entry in full.
- Large tool outputs (over 16 KB) are stored compressed, with the start and end kept
  readable inline.
- "/new" starts a new session; the old one stays resumable.
- Model calls can fail: rate limits (429), server errors (5xx), dropped connections, a
  stalled stream. These are retried with backoff and the user sees that it is retrying;
  other errors stop the agent with a message.
- Memory: an active session with several subagents should stay under 50 MB of RAM,
  never over 100 MB, however long the session.
