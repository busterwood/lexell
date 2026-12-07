## script runs a command
bb script -c 'echo hello' t </dev/null; echo "rc=$?"; od -c t
## script quiet
bb script -q -c 'echo hello' t </dev/null; echo "rc=$?"; cat t
## script default file name
bb script -q -c 'echo hi' </dev/null; ls; cat typescript
## script append
echo old > t; bb script -q -a -c 'echo new' t </dev/null; cat t
## script truncates by default
echo old > t; bb script -q -c 'echo new' t </dev/null; cat t
## script long options
bb script --quiet --command 'echo long' --append t </dev/null; cat t
## script flush option
bb script -q -f -c 'echo flushed' t </dev/null; cat t
## script command exit status is not propagated
bb script -q -c 'exit 3' t </dev/null; echo "rc=$?"
## script command writes to stderr
bb script -q -c 'echo out; echo err >&2' t </dev/null; cat t
## script timing to a file
bb script -q -ttm -c 'echo a; sleep 0.1; echo b' t </dev/null; sed -E 's/^[0-9]+\.[0-9]+ /T /' tm; rm tm
## script timing long option with file
bb script -q --timing=tm -c 'echo a' t </dev/null; sed -E 's/^[0-9]+\.[0-9]+ /T /' tm; rm tm
## script timing to stderr
bb script -q -t -c 'echo a' t </dev/null 2>&1 | sed -E 's/^[0-9]+\.[0-9]+ /T /' | od -c | head -3
## script timing file cannot be created
bb script -q -t/nonexistent/tm -c 'echo a' t </dev/null; echo "rc=$?"
## script typescript cannot be created
bb script -q -c 'echo a' /nonexistent/t </dev/null; echo "rc=$?"
## script input from a pipe to an interactive shell
echo 'echo hi; exit' | SHELL=/bin/sh PS1='$ ' bb script -q f1 | od -c
## script input from a file
printf 'echo from file\nexit\n' > in; SHELL=/bin/sh PS1='$ ' bb script -q f1 < in | od -c
## script stdin closed
SHELL=/bin/sh bb script -q -c 'echo closed' t <&-; echo "rc=$?"; cat t
## script uses SHELL for the command
SHELL=/bin/sh bb script -q -c 'echo $0' t </dev/null; cat t
## script unusable SHELL
SHELL=/nonexistent bb script -q -c 'echo a' t </dev/null; echo "rc=$?"; od -c t | head -3
## script too many operands
bb script -q a b; echo "rc=$?"
## script bad option
bb script -z; echo "rc=$?"
## script missing command argument
bb script -c; echo "rc=$?"
## script large output
bb script -q -c 'seq 1 20000' t </dev/null | tail -1; wc -c < t
## script output without trailing newline
bb script -q -c 'printf abc' t </dev/null; od -c t
## script binary output
bb script -q -c 'printf "\001\002\377"' t </dev/null | od -An -tx1
## script command reads stdin from the pty
bb script -q -c 'read x; echo got $x' t </dev/null; od -c t | head -3
## script exit while input remains
echo data | bb script -q -c 'true' t; echo "rc=$?"
## script --help
bb script --help; echo "rc=$?"
## script with an option-like file name
bb script -q -c 'echo a' -- -t </dev/null; cat ./-t
## script two runs share the append file
bb script -q -c 'echo one' t </dev/null; bb script -q -a -c 'echo two' t </dev/null; cat t
## script command with a quote
bb script -q -c "echo 'quoted arg'" t </dev/null; cat t
## script empty command
bb script -q -c '' t </dev/null; echo "rc=$?"; od -c t | head -2
## script long running output arrives in order
bb script -q -c 'for i in 1 2 3; do echo $i; sleep 0.05; done' t </dev/null; cat t
## script exits when its child exits while a grandchild keeps the terminal open
s=$(date +%s%N); bb script -q -c 'sleep 3 & echo hi' t </dev/null; echo "rc=$?"; e=$(date +%s%N)
[ $(( (e - s) / 1000000 )) -lt 2500 ] && echo "did not wait for the grandchild"
tr -d '\r' < t; pkill -f "^sleep 3$"; true
## script leaves no zombie or orphan of its own child
bb script -q -c 'echo $$ > pid; exit 3' t </dev/null; echo "rc=$?"
sleep 0.2; [ -e /proc/$(cat pid) ] && echo "child left" || echo "child gone"; rm pid
