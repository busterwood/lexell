## pipe_progress copies stdin to stdout
printf 'hello\n' | bb pipe_progress; echo "rc=$?"
## pipe_progress with no input
bb pipe_progress </dev/null; echo "rc=$?"
## pipe_progress stderr newline
printf 'x' | bb pipe_progress 2>&1 >/dev/null | od -c
## pipe_progress larger data
seq 1 50000 | bb pipe_progress 2>/dev/null | md5sum
## pipe_progress binary data
printf '\000\001\377abc' | bb pipe_progress 2>/dev/null | od -An -tx1
## pipe_progress ignores arguments
printf 'a' | bb pipe_progress foo bar 2>/dev/null; echo
## pipe_progress stdout closed
printf 'a' | bb pipe_progress >&- 2>&1; echo "rc=$?"
## pipe_progress to a closed pipe
seq 1 100000 | bb pipe_progress 2>/dev/null | head -1
## pipe_progress dots for slow input
(echo a; sleep 1.2; echo b) | bb pipe_progress 2>&1 >/dev/null | od -c | head -2
## pipe_progress from a file
printf 'file data\n' > f; bb pipe_progress < f 2>/dev/null
