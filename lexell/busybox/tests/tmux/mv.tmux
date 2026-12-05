## mv -i asks before overwriting
$ echo A > a; echo B > b
run bb mv -i a b
sleep 0.3
snap
type y
keys Enter
wait
## mv -i answers no
$ echo A > a; echo B > b
run bb mv -i a b
sleep 0.3
type n
keys Enter
wait
## mv onto a read-only file on a terminal asks
$ echo A > a; echo B > b; chmod 400 b
run bb mv a b
sleep 0.3
snap
type y
keys Enter
wait
## mv -f onto a read-only file does not ask
$ echo A > a; echo B > b; chmod 400 b
run bb mv -f a b
wait
snap
## mv -i several files, answers differ
$ mkdir d; echo A > a; echo B > b; echo X > d/a; echo Y > d/b
run bb mv -i a b d
sleep 0.3
snap
type y
keys Enter
sleep 0.2
snap
type n
keys Enter
wait
