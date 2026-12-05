## uuencode stdin
printf 'hello world\n' | bb uuencode name
## uuencode file
printf 'hello world\n' > f; chmod 640 f; bb uuencode f name; bb uuencode f
## uuencode -m
printf 'hello world\n' | bb uuencode -m name; printf 'hello world\n' > f; bb uuencode -m f other
## uuencode lengths
for n in 0 1 2 3 4 5 44 45 46 47 90 91 92; do head -c $n /dev/zero | tr '\0' 'q' | bb uuencode x; head -c $n /dev/zero | tr '\0' 'q' | bb uuencode -m x; done
## uuencode binary
for i in $(seq 0 255); do printf "\\$(printf %03o $i)"; done > f; bb uuencode f g; bb uuencode -m f g
## uuencode empty
: > f; bb uuencode f g; bb uuencode -m f g; bb uuencode x < f
## uuencode mode from file
printf 'a' > f; for m in 600 644 755 777 400 000; do chmod $m f; bb uuencode f n | head -1; done; chmod 600 f
## uuencode mode with setuid bits masked
printf 'a' > f; chmod 4755 f; bb uuencode f n | head -1; chmod 1777 f; bb uuencode f n | head -1
## uuencode stdin mode uses umask
printf 'a' | (umask 022; bb uuencode n | head -1); printf 'a' | (umask 077; bb uuencode n | head -1); printf 'a' | (umask 0; bb uuencode -m n | head -1)
## uuencode name printed verbatim
printf 'a' | bb uuencode 'a b/c d'; printf 'a' | bb uuencode -- -m
## uuencode missing file
bb uuencode nofile name; echo "rc=$?"
## uuencode directory
mkdir d; bb uuencode d name; echo "rc=$?"
## uuencode no args
bb uuencode; echo "rc=$?"; bb uuencode a b c; echo "rc=$?"; bb uuencode -m; echo "rc=$?"
## uuencode bad option
bb uuencode -x a; echo "rc=$?"
## uuencode --help
bb uuencode --help; echo "rc=$?"
## uuencode to /dev/full
printf 'a' | bb uuencode n > /dev/full; echo "rc=$?"
## uuencode large
head -c 100000 /dev/zero | tr '\0' 'k' > f; bb uuencode f g | md5sum; bb uuencode -m f g | md5sum
## uuencode round trip
seq 1 3000 | tr '0-9' '\200-\311' | head -c 5000 > f; bb uuencode f out > u; bb uudecode u; cmp f out && echo same
