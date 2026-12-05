## find -ok prompts on the terminal
$ mkdir d; touch d/a d/b d/c
run bb find d -type f -ok echo got {} ';'
sleep 0.3
snap
type y
keys Enter
sleep 0.3
snap
type no
keys Enter
sleep 0.3
snap
keys Enter
wait
## find -ok end of file with C-d
$ mkdir d; touch d/a d/b
run bb find d -type f -ok echo got {} ';'
sleep 0.3
keys C-d
sleep 0.3
snap
wait
## find output on a terminal
$ mkdir -p d/e; touch d/a d/e/b
run bb find d -name '*' -maxdepth 1 -print
sleep 0.3
snap
wait
