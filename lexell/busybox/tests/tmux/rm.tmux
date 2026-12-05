## rm -i asks and removes on y
$ touch f g
run bb rm -i f g
sleep 0.3
snap
type y
keys Enter
sleep 0.2
snap
type n
keys Enter
wait
## rm of a read-only file on a terminal asks
$ touch f; chmod 400 f
run bb rm f
sleep 0.3
snap
type yes
keys Enter
wait
## rm -ri descends and asks per directory
$ mkdir -p d/e; touch d/a d/e/b
run bb rm -ri d
sleep 0.3
snap
type y
keys Enter
sleep 0.2
type y
keys Enter
sleep 0.2
snap
keys Enter
keys Enter
keys Enter
keys Enter
wait
## rm -f never asks on a read-only file
$ touch f; chmod 400 f
run bb rm -f f
wait
snap
