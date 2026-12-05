## unix2dos stdin
printf 'a\r\nb\nc\r\n\r\n' | bb unix2dos | od -c
## unix2dos file in place
printf 'a\r\nb\nc\r\n' > f; bb unix2dos f; echo "rc=$?"; od -c f
## unix2dos several files
printf 'a\r\n' > a; printf 'b\n' > b; bb unix2dos a b; od -c a b
## unix2dos empty file
: > f; bb unix2dos f; echo "rc=$?"; od -c f; bb unix2dos < f | od -c
## unix2dos no final newline
printf 'abc' > f; bb unix2dos f; od -c f; printf 'abc\r' > f; bb unix2dos f; od -c f
## unix2dos lone CR removed
printf 'a\rb\r\rc\n' > f; bb unix2dos f; od -c f
## unix2dos -d forces unix to dos
printf 'a\nb\r\n' > f; bb unix2dos -d f; od -c f; printf 'a\r\nb\n' | bb unix2dos -d | od -c
## unix2dos -u forces dos to unix
printf 'a\nb\r\n' > f; bb unix2dos -u f; od -c f; printf 'a\r\nb\n' | bb unix2dos -u | od -c
## unix2dos -u and -d together
printf 'a\n' > f; bb unix2dos -ud f; echo "rc=$?"; bb unix2dos -du f; echo "rc=$?"
## unix2dos binary and NUL bytes
printf 'a\000b\r\n\377\n' > f; bb unix2dos f; od -c f
## unix2dos keeps mode
printf 'a\r\n' > f; chmod 751 f; bb unix2dos f; stat -c %a f
## unix2dos keeps mode of read-only file
printf 'a\r\n' > f; chmod 444 f; bb unix2dos f; stat -c %a f; od -c f; chmod 644 f
## unix2dos follows symlink
printf 'a\r\n' > real; ln -s real link; bb unix2dos link; ls -l link | sed 's/.*link/link/'; od -c real
## unix2dos follows relative symlink in subdir
mkdir d; printf 'a\r\n' > d/real; ln -s real d/link; bb unix2dos d/link; od -c d/real; ls d
## unix2dos follows absolute symlink
printf 'a\r\n' > real; ln -s "$PWD/real" link; bb unix2dos link; od -c real; readlink link | sed "s|.*/||"; rm link
## unix2dos dangling symlink
ln -s nowhere link; bb unix2dos link; echo "rc=$?"; ls
## unix2dos symlink loop
ln -s l2 l1; ln -s l1 l2; bb unix2dos l1 2>/dev/null; echo "rc=$?"
## unix2dos missing file
bb unix2dos nofile; echo "rc=$?"
## unix2dos directory
mkdir d; bb unix2dos d 2>err; echo "rc=$?"; sed -E "s/'d[A-Za-z0-9]{6}'/'dTEMP'/" err; rm -f err ./d??????; ls
## unix2dos stdin dash is a file name
printf 'a\r\n' | bb unix2dos - ; echo "rc=$?"
## unix2dos unreadable file
printf 'a\r\n' > f; chmod 000 f; bb unix2dos f; echo "rc=$?"; chmod 644 f
## unix2dos read-only directory cannot create temp
mkdir d; printf 'a\r\n' > d/f; chmod 555 d; bb unix2dos d/f 2>err; echo "rc=$?"; sed -E "s/'d\/f[A-Za-z0-9]{6}'/'TEMP'/" err; rm -f err; chmod 755 d; od -c d/f
## unix2dos failing in the middle continues? no, dies
printf 'a\r\n' > a; printf 'b\r\n' > c; bb unix2dos a nofile c; echo "rc=$?"; od -c a c
## unix2dos large file
seq 1 50000 | sed 's/$/\r/' > f; bb unix2dos f; md5sum < f; seq 1 50000 | bb unix2dos | md5sum
## unix2dos long line
head -c 200000 /dev/zero | tr '\0' 'x' | sed 's/$/\r/' > f; bb unix2dos f; wc -c < f
## unix2dos bad option
bb unix2dos -x; echo "rc=$?"
## unix2dos --help
bb unix2dos --help; echo "rc=$?"
## unix2dos -- operand
printf 'a\r\n' > ./-u; bb unix2dos -- -u; od -c ./-u
## unix2dos to /dev/full
printf 'a\r\n' | bb unix2dos > /dev/full; echo "rc=$?"
## unix2dos leaves no temp files
printf 'a\r\n' > f; bb unix2dos f; ls
