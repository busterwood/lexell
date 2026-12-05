## nohup runs the command
bb nohup echo hello; echo "rc=$?"
## nohup passes arguments
bb nohup sh -c 'echo "$1 $2"' sh a b
## nohup exit status of the command
bb nohup sh -c 'exit 5'; echo "rc=$?"
## nohup no arguments
bb nohup; echo "rc=$?"
## nohup command not found exits 127
bb nohup /nonexistent/prog; echo "rc=$?"
## nohup command name not found
bb nohup nonexistent-prog-xyz; echo "rc=$?"
## nohup not executable exits 126
: > f; chmod 644 f; bb nohup ./f; echo "rc=$?"
## nohup directory
bb nohup /; echo "rc=$?"
## nohup ignores SIGHUP
bb nohup sh -c 'kill -HUP $$; echo survived'
## nohup keeps SIGHUP ignored for children
bb nohup sh -c 'sh -c "kill -HUP \$\$; echo child-survived"'
## nohup without nohup the shell dies on SIGHUP
( sh -c 'kill -HUP $$; echo survived'; echo "rc=$?" ) 2>/dev/null
## nohup output redirected is not touched
bb nohup echo hi > out; cat out; ls
## nohup does not create nohup.out when stdout is a pipe
bb nohup echo hi | cat; ls
## nohup stderr is left alone
bb nohup sh -c 'echo err >&2' 2> errfile; cat errfile; ls
## nohup stdin from a file
echo data > in; bb nohup cat < in
## nohup stdin from a pipe
echo piped | bb nohup cat
## nohup bad option is a command name
bb nohup -x; echo "rc=$?"
## nohup --help
bb nohup --help; echo "rc=$?"
## nohup -- is the command
bb nohup -- true; echo "rc=$?"
## nohup keeps the environment
A=1 bb nohup sh -c 'echo "$A"'
## nohup in a read-only directory with a pipe
mkdir ro; chmod 500 ro; (cd ro && bb nohup echo hi | cat); chmod 700 ro
