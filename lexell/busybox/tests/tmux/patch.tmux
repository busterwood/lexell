## patch reads the patch typed on the terminal
$ printf 'a\nb\n' > f
run bb patch f
type +++ f
keys Enter
type @@ -1 +1,2 @@
keys Enter
type  a
keys Enter
type +A
keys Enter
sleep 0.3
snap
keys C-d
wait
