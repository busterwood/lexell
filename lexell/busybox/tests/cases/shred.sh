## shred no arguments
bb shred; echo "rc=$?"
rm -f f g
## shred missing file
bb shred nofile; echo "rc=$?"
rm -f f g
## shred default
seq 1 1000 > f; bb shred f; echo "rc=$?"; wc -c < f; cmp -s f <(seq 1 1000) || echo changed
rm -f f g
## shred keeps size
seq 1 1000 > f; bb shred f; ls -l f | awk '{print $5}'
rm -f f g
## shred -z zeroes
seq 1 1000 > f; bb shred -z f; cmp f <(head -c $(wc -c < f) /dev/zero) && echo zero
rm -f f g
## shred -n 0 -z
seq 1 1000 > f; bb shred -n 0 -z f; cmp f <(head -c $(wc -c < f) /dev/zero) && echo zero
rm -f f g
## shred -n 0 leaves file
seq 1 1000 > f; bb shred -n 0 f; cmp f <(seq 1 1000) && echo same
rm -f f g
## shred -n 1
seq 1 1000 > f; bb shred -n 1 f; cmp -s f <(seq 1 1000) || echo changed; wc -c < f
rm -f f g
## shred -n bad
seq 1 1000 > f; bb shred -n x f; echo "rc=$?"
rm -f f g
## shred -n negative
seq 1 1000 > f; bb shred -n -1 f; echo "rc=$?"
rm -f f g
## shred -n missing
bb shred -n; echo "rc=$?"
rm -f f g
## shred -u
seq 1 1000 > f; bb shred -u f; echo "rc=$?"; ls
rm -f f g
## shred -zu
seq 1 1000 > f; bb shred -zu f; echo "rc=$?"; ls
rm -f f g
## shred -u several
seq 1 100 > f; seq 1 100 > g; bb shred -u f g; echo "rc=$?"; ls
rm -f f g
## shred -u empty file
: > f; bb shred -u f; echo "rc=$?"; ls
rm -f f g
## shred empty file
: > f; bb shred f; echo "rc=$?"; wc -c < f
rm -f f g
## shred -s
seq 1 1000 > f; bb shred -s 10 -z f; od -c f | head -3; wc -c < f
rm -f f g
## shred -s only first bytes
seq 1 1000 > f; cp f g; bb shred -s 10 f; cmp f g | cut -d' ' -f1-2 | head -1; tail -c +11 f | cmp - <(tail -c +11 g) && echo tail-same
rm -f f g
## shred -s larger than file
seq 1 10 > f; bb shred -s 100 -z f; wc -c < f
rm -f f g
## shred -s hex
seq 1 1000 > f; bb shred -s 0x10 -z f; od -An -c f | head -2
rm -f f g
## shred -s octal
seq 1 1000 > f; bb shred -s 010 -z f; od -An -c f | head -2
rm -f f g
## shred -s zero
seq 1 1000 > f; bb shred -s 0 -z f; cmp f <(seq 1 1000) && echo same
rm -f f g
## shred -s negative
seq 1 1000 > f; bb shred -s -1 f; echo "rc=$?"
rm -f f g
## shred -s bad
seq 1 1000 > f; bb shred -s abc f; echo "rc=$?"
rm -f f g
## shred -s trailing junk
seq 1 1000 > f; bb shred -s 10k f; echo "rc=$?"
rm -f f g
## shred -s huge
seq 1 1000 > f; bb shred -s 99999999999999999999 f; echo "rc=$?"
rm -f f g
## shred -s missing
bb shred -s; echo "rc=$?"
rm -f f g
## shred read-only file
seq 1 100 > f; chmod 444 f; bb shred f; echo "rc=$?"; ls -l f | cut -c1-10
rm -f f g
## shred -f read-only file
seq 1 100 > f; chmod 444 f; bb shred -f -z f; echo "rc=$?"; ls -l f | cut -c1-10; od -An -c f | head -1
## shred -f missing file
bb shred -f nofile; echo "rc=$?"
rm -f f g
## shred directory
mkdir d; bb shred d; echo "rc=$?"
## shred -u directory
mkdir d; bb shred -u d; echo "rc=$?"; ls
rm -f f g
## shred several one missing
seq 1 100 > f; seq 1 100 > g; bb shred f nofile g; echo "rc=$?"
rm -f f g
## shred -u keeps going until failure
seq 1 100 > f; bb shred -u nofile f; echo "rc=$?"; ls
rm -f f g
## shred -v
seq 1 100 > f; bb shred -v f; echo "rc=$?"
rm -f f g
## shred -x
seq 1 100 > f; bb shred -x f; echo "rc=$?"
rm -f f g
## shred /dev/null
bb shred /dev/null; echo "rc=$?"
rm -f f g
## shred -u /dev/null
bb shred -u /dev/null; echo "rc=$?"
rm -f f g
## shred -u in unwritable directory [root]
mkdir d; seq 1 10 > d/f; chmod 555 d; bb shred -u d/f; echo "rc=$?"; ls d
## shred -u in unwritable directory
mkdir d; seq 1 10 > d/f; chmod 555 d; bb shred -u d/f; echo "rc=$?"; chmod 755 d; ls d; wc -c < d/f
## shred symlink writes target
seq 1 100 > f; ln -s f l; bb shred -z l; od -An -c f | head -1
rm -f f g
## shred -u symlink removes the link
seq 1 100 > f; ln -s f l; bb shred -zu l; echo "rc=$?"; ls; od -An -c f | head -1
rm -f f g
## shred hard linked
seq 1 100 > f; ln f g; bb shred -zu f; echo "rc=$?"; ls; od -An -c g | head -1
rm -f f g
## shred sparse-looking large file
head -c 300000 /dev/zero > f; bb shred -n 1 f; wc -c < f
rm -f f g
## shred bad option
bb shred -q f; echo "rc=$?"
rm -f f g
## shred -- file
seq 1 10 > ./-z; bb shred -u -- -z; echo "rc=$?"; ls
rm -f f g
## shred combined options
seq 1 100 > f; bb shred -fuzvx -n 2 f; echo "rc=$?"; ls
rm -f f g
## shred file with spaces
seq 1 100 > 'a b'; bb shred -u 'a b'; echo "rc=$?"; ls
rm -f f g
## shred write only file
seq 1 100 > f; chmod 200 f; bb shred -z f; echo "rc=$?"; chmod 600 f; od -An -c f | head -1
rm -f f g
