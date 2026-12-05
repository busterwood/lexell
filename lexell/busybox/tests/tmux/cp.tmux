## cp -i asks before overwriting and copies on y
$ echo A > a; echo B > b
run bb cp -i a b
sleep 0.3
snap
type y
keys Enter
wait
## cp -i answers no
$ echo A > a; echo B > b
run bb cp -i a b
sleep 0.3
type n
keys Enter
wait
## cp -ri asks per file
$ mkdir -p s d; echo A > s/f; echo B > s/g; echo X > d/f; echo Y > d/g
run bb cp -ri s/. d
sleep 0.3
snap
type y
keys Enter
sleep 0.2
snap
type n
keys Enter
wait
## cp -i with a typed line that has leading blanks
$ echo A > a; echo B > b
run bb cp -i a b
sleep 0.3
type   Yes
keys Enter
wait
## cp over a read-only file on a terminal fails without asking
$ echo A > a; echo B > b; chmod 400 b
run bb cp a b
wait
snap
## cp --remove-destination -i asks
$ echo A > a; echo B > b
run bb cp --remove-destination -i a b
sleep 0.3
snap
type y
keys Enter
wait
