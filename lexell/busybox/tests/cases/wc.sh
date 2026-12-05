## wc default counts
printf 'hello world\nsecond line here\n' > f; bb wc f
## wc stdin no operand
printf 'a b\nc\n' | bb wc
## wc stdin dash
printf 'a b\nc\n' | bb wc -
## wc stdin dash with file
printf 'a b\n' > f; printf 'x\n' | bb wc f - f
## wc -l
printf 'a\nb\nc' > f; bb wc -l f; bb wc -l < f
## wc -w
printf ' a  b\tc\nd\n\ne ' > f; bb wc -w f; bb wc -w < f
## wc -c
printf 'abc\n\000\377' > f; bb wc -c f; bb wc -c < f
## wc -m utf8
printf 'h\303\251llo \342\202\254 \360\237\230\200\n' > f; bb wc -m f; bb wc -c f; bb wc -mc f
## wc -m invalid utf8 continuation bytes
printf '\200\200\200abc\277' > f; bb wc -m f
## wc -L
printf 'short\nthe longest line\nmid line\n' > f; bb wc -L f; bb wc -L < f
## wc -L with tabs
printf 'a\tb\n\t\tc\n12345678\t1\n' > f; bb wc -L f
## wc -L with control chars
printf 'ab\rcdefg\n\fxyz\n\v12\n' > f; bb wc -L f; printf 'abc\vde\n' | bb wc -L
## wc -L no newline
printf 'abcdef' > f; bb wc -L f; bb wc -lL f
## wc combination order is fixed
printf 'one two\nthree\n' > f; bb wc -cwl f; bb wc -Lmcwl f; bb wc -lc f
## wc several files and total
printf 'a\n' > a; printf 'b c\nd\n' > b; printf 'xyz' > c; bb wc a b c
## wc total with -L is the max
printf 'a\n' > a; printf 'much longer line\n' > b; bb wc -L a b; bb wc -L b a; bb wc -lL a b
## wc single option several files
printf 'a\n' > a; printf 'b c\nd\n' > b; bb wc -l a b; bb wc -c a b
## wc missing file
printf 'a\n' > a; bb wc nofile; echo "rc=$?"; bb wc a nofile a; echo "rc=$?"
## wc only missing files prints total
bb wc nofile nofile2; echo "rc=$?"
## wc one missing one good
printf 'a\n' > a; bb wc nofile a; echo "rc=$?"
## wc directory operand
mkdir d; bb wc d; echo "rc=$?"; bb wc -l d; echo "rc=$?"
## wc empty file
: > f; bb wc f; bb wc -c f; bb wc < f
## wc empty stdin
bb wc < /dev/null; printf '' | bb wc -w
## wc no trailing newline words
printf 'last word' > f; bb wc f
## wc binary data
printf '\000\001\002 \200\201 a\n\377' > f; bb wc f; bb wc -m f
## wc whitespace classes
printf 'a\vb\fc\rd\te f\n' > f; bb wc f; bb wc -L f
## wc non-printable bytes do not split words
printf 'a\001b \200c\n' > f; bb wc -w f
## wc long file
seq 1 100000 > f; bb wc f; bb wc < f; seq 1 100000 | bb wc -lw
## wc very long line
printf '%0200000d\n' 1 > f; bb wc f; bb wc -L f
## wc bad option
bb wc -x; echo "rc=$?"
## wc --help
bb wc --help; echo "rc=$?"
## wc -- then dash file
printf 'a\n' > ./-l; bb wc -- -l
## wc option clusters
printf 'a b\n' > f; bb wc -lw f; bb wc -wl f; bb wc -lwmcL f
## wc repeated options
printf 'a b\n' > f; bb wc -l -l f
## wc file named dash with stdin mixed
printf 'in\n' | bb wc - -
## wc to /dev/full
printf 'a\n' > f; bb wc f > /dev/full; echo "rc=$?"
## wc counts big numbers padded
seq 1 2000000 > f; bb wc f
## wc unreadable
printf 'a\n' > a; touch u; chmod 000 u; bb wc u a; echo "rc=$?"; chmod 644 u
## wc file with names containing spaces
printf 'a\n' > 'x y'; bb wc 'x y' 'x y'
## wc stdin position after reading a seekable file
printf 'one\ntwo\n' > f; (bb wc -l; bb wc -l) < f
