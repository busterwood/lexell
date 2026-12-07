## od default
printf 'hello world\n0123456789abcdef' > f; bb od f
## od stdin
printf 'hello world\n' | bb od; printf 'hello world\n' | bb od -
## od empty input
: > f; bb od f; echo "rc=$?"; bb od < f
## od short inputs
for n in 1 2 3 4 5 7 8 9 15 16 17 31 32 33; do head -c $n /dev/zero | tr '\0' 'z' | bb od; done
## od -A radix
printf 'hello world\n0123456789' > f; bb od -A d f; bb od -A o f; bb od -A x f; bb od -A n f; bb od -Ax -tx1 f
## od -A bad
printf 'a' > f; bb od -A q f; echo "rc=$?"; bb od -A dd f; echo "rc=$?"
## od -t formats
printf 'hello world\n\377\200\001' > f; for t in a c o1 o2 o4 o8 d1 d2 d4 d8 u1 u2 u4 u8 x1 x2 x4 x8 oC oS oI oL dC dS dI dL uC uS uI uL xC xS xI xL; do echo "== $t"; bb od -t $t f; done
## od -t floats
printf '\000\000\200\077\000\000\000\100\315\314\214\077\000\000\000\000\000\000\360\077\000\000\000\000\000\000\000\100' > f; for t in f f4 fF f8 fD f16 fL; do echo "== $t"; bb od -t $t f; done
## od -t float special values
printf '\000\000\300\177\000\000\300\377\000\000\200\177\000\000\200\377\000\000\000\200\001\000\000\000' > f; bb od -t fF f; printf '\000\000\000\000\000\000\370\177\000\000\000\000\000\000\370\377\000\000\000\000\000\000\360\177\000\000\000\000\000\000\360\377\001\000\000\000\000\000\000\000\000\000\000\000\000\000\020\000' > f; bb od -t fD f
## od -t long double values
printf '\000\000\000\000\000\000\000\200\377\077\000\000\000\000\000\000\000\000\000\000\000\000\000\240\000\100\000\000\000\000\000\000\000\000\000\000\000\000\000\200\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\200\377\277\000\000\000\000\000\000' > f; bb od -t fL f; bb od -t f16 f
## od -t long double specials
printf '\000\000\000\000\000\000\000\300\377\177\000\000\000\000\000\000\000\000\000\000\000\000\000\200\377\177\000\000\000\000\000\000\000\000\000\000\000\000\000\200\377\377\000\000\000\000\000\000\001\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\377\377\377\377\377\377\377\377\376\177\000\000\000\000\000\000' > f; bb od -t fL f
## od -t long double rounding
printf '\001\000\000\000\000\000\000\200\377\077\000\000\000\000\000\000\377\377\377\377\377\377\377\377\377\077\000\000\000\000\000\000\000\000\000\000\000\000\000\200\000\100\000\000\000\000\000\000\343\051\147\126\070\216\072\240\040\100\000\000\000\000\000\000' > f; bb od -t fL f
## od -t long double extreme exponents
printf '\000\000\000\000\000\000\000\200\376\177\000\000\000\000\000\000\001\000\000\000\000\000\000\000\001\000\000\000\000\000\000\000\377\377\377\377\377\377\377\177\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\200\001\000\000\000\000\000\000\000' > f; bb od -t fL f
## od -t bad
printf 'a' > f; bb od -t q f; echo "rc=$?"; bb od -t d3 f; echo "rc=$?"; bb od -t f3 f; echo "rc=$?"; bb od -t d9 f; echo "rc=$?"; bb od -t d99999999999 f; echo "rc=$?"; bb od -t d4x f; echo "rc=$?"; bb od -t '' f; echo "rc=$?"; bb od -t d4a f; echo "rc=$?"
## od -t sizes with hex/octal prefixes
printf 'abcdefgh' > f; bb od -t d0x4 f; bb od -t d010 f; bb od -t x0x2 f; bb od -t x08 f
## od -t multiple formats in one and several -t
printf 'abcdefghijklmnop' > f; bb od -t x1d1 f; bb od -t x1 -t c f; bb od -t ax1c f; bb od -t o2 -t u4 -t d8 f
## od -t z trailer
printf 'hello world 12345' > f; bb od -t x1z f; bb od -t x2z f; bb od -t cz f; bb od -t d4z f; bb od -tx1z -tx2 f
## od short options
printf 'hello world\n\377\200\001 xyz' > f; for o in -a -b -c -d -D -f -h -H -i -I -l -L -o -O -B -x -X -s; do echo "== $o"; bb od $o f; done
## od multiple options combine
printf 'hello world\n\377\200\001 xyz' > f; bb od -bc f; bb od -ax f; bb od -dD f; bb od -o -x -t u1 f
## od -v
head -c 200 /dev/zero > f; bb od f; bb od -v f
## od duplicate suppression
(head -c 64 /dev/zero; printf 'x'; head -c 64 /dev/zero; head -c 16 /dev/zero | tr '\0' 'a') > f; bb od f; bb od -c f; bb od -t x4 f
## od duplicate suppression last partial block
(head -c 48 /dev/zero; head -c 5 /dev/zero) > f; bb od f; bb od -v f
## od -N
printf '0123456789abcdefghijklmnopqrstuvwxyz' > f; bb od -N 5 f; bb od -N 0 f; bb od -N 16 f; bb od -N 100 f; bb od -N5 -c f; bb od -N 0x10 f
## od -N suffixes
head -c 3000 /dev/zero | tr '\0' 'k' > f; bb od -N 1k f | tail -2; bb od -N 1b f | tail -2; bb od -N 1m f | tail -2
## od -N bad
printf 'a' > f; bb od -N x f; echo "rc=$?"; bb od -N -1 f; echo "rc=$?"; bb od -N 1z f; echo "rc=$?"
## od -j skip
printf '0123456789abcdefghijklmnopqrstuvwxyz' > f; bb od -j 5 f; bb od -j 0 f; bb od -j 36 f; bb od -j 100 f; echo "rc=$?"; bb od -j5 -N 7 -c f
## od -j from stdin
printf '0123456789abcdefghijklmnopqrstuvwxyz' | bb od -j 20 -c; printf '0123456789abcdef' | bb od -j 100; echo "rc=$?"
## od -j across files
printf '0123456789' > a; printf 'abcdefghij' > b; printf 'KLMNOPQRST' > c; bb od -c -j 15 a b c; bb od -c -j 25 a b c; bb od -c -j 30 a b c; echo "rc=$?"; bb od -c -j 31 a b c; echo "rc=$?"
## od -j bad
printf 'a' > f; bb od -j x f; echo "rc=$?"; bb od -j -1 f; echo "rc=$?"
## od -j and -N together
printf '0123456789abcdefghijklmnopqrstuvwxyz' > f; bb od -j 10 -N 10 -c f; bb od -j 10 -N 0 -c f; bb od -j 30 -N 100 -c f
## od -j and -N overflow
printf 'a' > f; bb od -j 9223372036854775807 -N 1 f; echo "rc=$?"
## od -w width
head -c 64 /dev/zero | tr '\0' 'w' > f; bb od -w 8 f; bb od -w8 -c f; bb od -w 32 -t x1 f; bb od -w4 -t x4 f
## od -w invalid
head -c 40 /dev/zero > f; bb od -w 7 -t x4 f; bb od -w 0 f; bb od -w 3 -t x2 f; bb od -w f; bb od --width f; bb od -w -t x1 f
## od --width and long options
printf '0123456789abcdefghij' > f; bb od --width=4 f; bb od --width f; bb od --skip-bytes=3 --read-bytes=5 -c f; bb od --address-radix=x --format=x1 f; bb od --output-duplicates f
## od -S strings
printf 'abc\000hello world\000xy\000\001longer string here\n\000end\000' > f; bb od -S 3 f; bb od -S 5 f; bb od -S 1 f; bb od -S3 -A d f; bb od -S 3 -N 20 f
## od --strings
printf 'abc\000hello world\000xy\000\001longer string here\n\000end\000' > f; bb od --strings f; bb od --strings=5 f; bb od --strings 5 f
## od -S with escapes
printf 'a\tb\a\b\f\r\vz\000' > f; bb od -S 3 f
## od -S bad
printf 'a' > f; bb od -S x f; echo "rc=$?"; bb od -S f; echo "rc=$?"
## od -S across files
printf 'abc' > a; printf 'def\000' > b; bb od -S 3 a b; printf 'abcd\000ef' > a; printf 'ghi\000' > b; bb od -S 3 a b
## od -s
printf '\001\000\377\377\000\200' > f; bb od -s f
## od several files concatenated
printf '0123456' > a; printf '789abcdefghij' > b; bb od -c a b; bb od -c a - b < a; bb od -c b a
## od stdin twice
printf '0123456789' | bb od -c - -; printf '0123456789' | bb od -c -N 3 - -
## od missing file
printf 'abc' > a; bb od nofile; echo "rc=$?"; bb od nofile a; echo "rc=$?"; bb od a nofile a; echo "rc=$?"
## od directory
mkdir d; bb od d; echo "rc=$?"; printf 'abc' > a; bb od a d a; echo "rc=$?"
## od -j on directory
mkdir d; bb od -j 5 d; echo "rc=$?"
## od bad option
bb od -x -y; echo "rc=$?"; bb od -P; echo "rc=$?"; bb od -p; echo "rc=$?"
## od --help
bb od --help; echo "rc=$?"
## od -- operand
printf 'abc' > ./-c; bb od -- -c
## od --traditional
printf '0123456789abcdefghijklmnop' > f; bb od --traditional f; bb od --traditional f 5; bb od --traditional f +5; bb od --traditional f 5. ; bb od --traditional f 0x5; bb od --traditional f 1b | head -2
## od --traditional offset only
printf '0123456789abcdefghijklmnop' > f; bb od --traditional 5 < f; bb od --traditional +5 < f; bb od --traditional 10. < f
## od --traditional with label
printf '0123456789abcdefghijklmnop' > f; bb od --traditional f 4 100; bb od --traditional f 4. 0x10; bb od --traditional 4 100 < f; bb od -A n --traditional f 4 100; bb od -c --traditional f 3 7
## od --traditional errors
printf 'abc' > f; bb od --traditional f x; echo "rc=$?"; bb od --traditional f 1 x; echo "rc=$?"; bb od --traditional f 1 2 3; echo "rc=$?"; bb od --traditional
## od --traditional suffixes
head -c 1100 /dev/zero > f; bb od --traditional f 2b | head -2; bb od --traditional f 1B | head -2
## od -b -c -x on all bytes
for i in $(seq 0 255); do printf "\\$(printf %03o $i)"; done > f; bb od -b f; bb od -c f; bb od -x f; bb od -t a f
## od -t a and c with 0x7f and high bytes
printf '\177\200\377\037 ~a' > f; bb od -t a f; bb od -t c f
## od large file
seq 1 20000 > f; bb od f | md5sum; bb od -c f | md5sum; bb od -t x8 f | md5sum; bb od -v -t u4 f | md5sum
## od -t u8 and d8 big values
printf '\377\377\377\377\377\377\377\377\000\000\000\000\000\000\000\200\377\377\377\377\377\377\377\177' > f; bb od -t u8 f; bb od -t d8 f; bb od -t x8 f; bb od -t o8 f
## od -t d4 u4 big values
printf '\377\377\377\377\000\000\000\200\377\377\377\177' > f; bb od -t d4 f; bb od -t u4 f; bb od -t o4 f; bb od -t x4 f
## od -t d1 d2 sign extension
printf '\377\200\177\001\377\377\000\200' > f; bb od -t d1 f; bb od -t d2 f; bb od -t u1 f; bb od -t u2 f
## od partial last block padded for wider formats
printf 'abcde' > f; bb od -t x4 f; bb od -t x8 f; bb od -t d2 -t x1 f; bb od -t f8 f; bb od -t fL f
## od to /dev/full
printf 'abc' > f; bb od f > /dev/full; echo "rc=$?"
## od address wide offsets
head -c 100 /dev/zero > f; bb od -j 99 -A x f; bb od -A d -j 1 -N 3 f
## od mixed address and many specs
printf '0123456789abcdefghij' > f; bb od -A x -t x1 -t c -t d1 f; bb od -A n -t x1 -t c f
## od -t fL pseudo-denormal, unnormal and pseudo-infinity
printf '\070\101\106\015\073\152\241\346\000\000\000\000\000\000\000\000\001\000\000\000\000\000\000\000\001\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\377\177\000\000\000\000\000\000\000\000\000\000\000\000\000\200\000\200\000\000\000\000\000\000' > f; bb od -v -t fL f
## od -t f4 NaN payloads keep their sign
printf '\001\000\200\177\001\000\200\377\000\000\300\377\377\377\377\177' > f; bb od -t f4 f; bb od -t f f
