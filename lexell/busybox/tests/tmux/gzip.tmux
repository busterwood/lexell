## gzip refuses to write compressed data to a terminal
$ printf 'hello\n' > f
run bb gzip -c f
sleep 0.3
snap
wait
## gzip -f writes to a terminal after all
$ printf 'hello\n' > f
run bb gzip -fc f > /dev/null
wait
## gzip with no file reads stdin from the terminal and refuses
run bb gzip
sleep 0.3
snap
wait
## gunzip refuses to read compressed data from a terminal
run bb gunzip
sleep 0.3
snap
wait
