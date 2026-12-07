## setsid runs a program
bb setsid echo hello; sleep 0.3
## setsid new session leader
bb setsid sh -c '[ "$(ps -o sid= -p $$ | tr -d " ")" = "$$" ] && echo leader'; sleep 0.5
## setsid passes arguments
bb setsid sh -c 'echo "$1|$2"' x a 'b c'; sleep 0.3
## setsid -c
bb setsid -c echo hi; sleep 0.3
## setsid no program
bb setsid; echo "rc=$?"
## setsid bad option
bb setsid -x echo; echo "rc=$?"
## setsid program not found
bb setsid /nonexistent/prog; echo "rc=$?"; sleep 0.3
## setsid option after program is passed on
bb setsid echo -c; sleep 0.3
## setsid in a pipeline (not group leader)
true | bb setsid echo piped; sleep 0.3
## setsid --help
bb setsid --help; echo "rc=$?"
