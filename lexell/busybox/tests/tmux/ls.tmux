## ls on a terminal uses columns and colours
$ mkdir d; touch a b c x; chmod +x x; ln -s a l; mkfifo p
run bb ls
sleep 0.3
snap
wait
## ls -l on a terminal colours names
$ mkdir d; touch -d '2001-02-03 04:05:06' a x; chmod +x x; ln -s a l
run bb ls -l
sleep 0.3
snap
wait
## ls on a terminal packs many names into columns
$ for i in $(seq 1 60); do touch file$i; done
run bb ls
sleep 0.3
snap
wait
## ls -1 on a terminal
$ touch a b c
run bb ls -1
sleep 0.3
snap
wait
## ls -x on a terminal
$ for i in $(seq 1 30); do touch file$i; done
run bb ls -x
sleep 0.3
snap
wait
## ls on a terminal replaces unprintable characters
$ touch "$(printf 'a\tb')" "$(printf 'c\001d')" "é" "日本"
run bb ls
sleep 0.3
snap
wait
## ls --color=never on a terminal
$ mkdir d; touch a
run bb ls --color=never
sleep 0.3
snap
wait
## ls on a terminal with TERM=dumb has no colours
$ mkdir d; touch a
run TERM=dumb bb ls
sleep 0.3
snap
wait
## ls on a terminal with LS_COLORS=none
$ mkdir d; touch a
run LS_COLORS=none bb ls
sleep 0.3
snap
wait
## ls -R on a terminal
$ mkdir -p d/e; touch d/a d/e/b top
run bb ls -R
sleep 0.3
snap
wait
## ls narrow terminal [size=30x10]
$ for i in $(seq 1 20); do touch file$i; done
run bb ls
sleep 0.3
snap
wait
## ls wide terminal [size=200x10]
$ for i in $(seq 1 20); do touch file$i; done
run bb ls
sleep 0.3
snap
wait
## ls -w on a terminal
$ for i in $(seq 1 20); do touch file$i; done
run bb ls -w 40
sleep 0.3
snap
wait
## ls -s on a terminal
$ for i in $(seq 1 12); do echo hello > f$i; done
run bb ls -s
sleep 0.3
snap
wait
## ls -lh --color=auto on a terminal
$ head -c 5000 /dev/zero > big; touch -d '2001-02-03 04:05:06' big
run bb ls -lh --color=auto
sleep 0.3
snap
wait
## ls piped through cat is one per line
$ touch a b c
run bb ls | cat
sleep 0.3
snap
wait
## ls -C piped through cat has no colours
$ mkdir d; touch a b c
run bb ls -C | cat
sleep 0.3
snap
wait
## ls missing file on a terminal
run bb ls nofile
sleep 0.3
snap
wait
