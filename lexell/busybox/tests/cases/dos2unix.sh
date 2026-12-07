## dos2unix stdin
printf 'a\r\nb\nc\r\n\r\n' | bb dos2unix | od -c
## dos2unix file in place
printf 'a\r\nb\nc\r\n' > f; bb dos2unix f; echo "rc=$?"; od -c f
## dos2unix several files
printf 'a\r\n' > a; printf 'b\n' > b; bb dos2unix a b; od -c a b
## dos2unix empty file
: > f; bb dos2unix f; echo "rc=$?"; od -c f; bb dos2unix < f | od -c
## dos2unix no final newline
printf 'abc' > f; bb dos2unix f; od -c f; printf 'abc\r' > f; bb dos2unix f; od -c f
## dos2unix lone CR removed
printf 'a\rb\r\rc\n' > f; bb dos2unix f; od -c f
## dos2unix -d forces unix to dos
printf 'a\nb\r\n' > f; bb dos2unix -d f; od -c f; printf 'a\r\nb\n' | bb dos2unix -d | od -c
## dos2unix -u forces dos to unix
printf 'a\nb\r\n' > f; bb dos2unix -u f; od -c f; printf 'a\r\nb\n' | bb dos2unix -u | od -c
## dos2unix -u and -d together
printf 'a\n' > f; bb dos2unix -ud f; echo "rc=$?"; bb dos2unix -du f; echo "rc=$?"
## dos2unix binary and NUL bytes
printf 'a\000b\r\n\377\n' > f; bb dos2unix f; od -c f
## dos2unix keeps mode
printf 'a\r\n' > f; chmod 751 f; bb dos2unix f; stat -c %a f
## dos2unix keeps mode of read-only file
printf 'a\r\n' > f; chmod 444 f; bb dos2unix f; stat -c %a f; od -c f; chmod 644 f
## dos2unix follows symlink
printf 'a\r\n' > real; ln -s real link; bb dos2unix link; ls -l link | sed 's/.*link/link/'; od -c real
## dos2unix follows relative symlink in subdir
mkdir d; printf 'a\r\n' > d/real; ln -s real d/link; bb dos2unix d/link; od -c d/real; ls d
## dos2unix follows absolute symlink
printf 'a\r\n' > real; ln -s "$PWD/real" link; bb dos2unix link; od -c real; readlink link | sed "s|.*/||"; rm link
## dos2unix dangling symlink
ln -s nowhere link; bb dos2unix link; echo "rc=$?"; ls
## dos2unix symlink loop
ln -s l2 l1; ln -s l1 l2; bb dos2unix l1 2>/dev/null; echo "rc=$?"
## dos2unix missing file
bb dos2unix nofile; echo "rc=$?"
## dos2unix directory
mkdir d; bb dos2unix d 2>err; echo "rc=$?"; sed -E "s/'d[A-Za-z0-9]{6}'/'dTEMP'/" err; rm -f err ./d??????; ls
## dos2unix stdin dash is a file name
printf 'a\r\n' | bb dos2unix - ; echo "rc=$?"
## dos2unix unreadable file
printf 'a\r\n' > f; chmod 000 f; bb dos2unix f; echo "rc=$?"; chmod 644 f
## dos2unix read-only directory cannot create temp
mkdir d; printf 'a\r\n' > d/f; chmod 555 d; bb dos2unix d/f 2>err; echo "rc=$?"; sed -E "s/'d\/f[A-Za-z0-9]{6}'/'TEMP'/" err; rm -f err; chmod 755 d; od -c d/f
## dos2unix failing in the middle continues? no, dies
printf 'a\r\n' > a; printf 'b\r\n' > c; bb dos2unix a nofile c; echo "rc=$?"; od -c a c
## dos2unix large file
seq 1 50000 | sed 's/$/\r/' > f; bb dos2unix f; md5sum < f; seq 1 50000 | bb dos2unix | md5sum
## dos2unix long line
head -c 200000 /dev/zero | tr '\0' 'x' | sed 's/$/\r/' > f; bb dos2unix f; wc -c < f
## dos2unix bad option
bb dos2unix -x; echo "rc=$?"
## dos2unix --help
bb dos2unix --help; echo "rc=$?"
## dos2unix -- operand
printf 'a\r\n' > ./-u; bb dos2unix -- -u; od -c ./-u
## dos2unix to /dev/full
printf 'a\r\n' | bb dos2unix > /dev/full; echo "rc=$?"
## dos2unix leaves no temp files
printf 'a\r\n' > f; bb dos2unix f; ls
