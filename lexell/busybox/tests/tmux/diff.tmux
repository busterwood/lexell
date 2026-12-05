## diff reads the first file from the terminal until EOF
$ printf 'a\nb\nc\n' > f
run bb diff - f
type a
keys Enter
type X
keys Enter
type c
keys Enter
keys C-d
sleep 0.3
snap
wait
