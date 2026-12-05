## bzip2 refuses to write compressed data to a terminal
$ printf 'hello\n' > f
run bb bzip2 -c f
sleep 0.3
snap
wait
## bzip2 -f writes to a terminal after all
$ printf 'hello\n' > f
run bb bzip2 -fc f > /dev/null
wait
## bzip2 with no file reads stdin from the terminal and refuses
run bb bzip2
sleep 0.3
snap
wait
## bunzip2 refuses to read compressed data from a terminal
run bb bunzip2
sleep 0.3
snap
wait
