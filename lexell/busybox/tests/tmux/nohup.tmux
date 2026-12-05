## nohup with a terminal stdout writes nohup.out
run bb nohup sh -c 'echo out; echo err >&2'; sleep 0.3; cat nohup.out
wait
snap
## nohup with a terminal stdin reads from /dev/null
run bb nohup sh -c 'if [ -t 0 ]; then echo tty; else echo notty; fi; read x; echo "x=[$x]"'; sleep 0.3; cat nohup.out
wait
snap
## nohup appends to an existing nohup.out
$ echo old > nohup.out
run bb nohup echo new; sleep 0.3; cat nohup.out
wait
snap
## nohup in an unwritable directory falls back to HOME
$ mkdir ro; chmod 500 ro; mkdir h
run cd ro && HOME=$PWD/../h bb nohup echo moved; sleep 0.3; cat ../h/nohup.out
wait
snap
## nohup redirected stdout is left alone
run bb nohup echo plain > out.txt; cat out.txt; ls
wait
snap
## nohup with only stdout redirected keeps stderr on the terminal
run bb nohup sh -c 'echo to-file; echo to-tty >&2' > out.txt; cat out.txt
wait
snap
## nohup ignores a hangup
run bb nohup sh -c 'kill -HUP $$; echo survived'; sleep 0.3; cat nohup.out
wait
snap
