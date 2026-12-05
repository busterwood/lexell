## ed print all
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' ',p
q
' | bb ed f; echo rc=$?; cat f
## ed print one
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2p
q
' | bb ed f; echo rc=$?; cat f
## ed print range
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2,4p
q
' | bb ed f; echo rc=$?; cat f
## ed print last
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '$p
q
' | bb ed f; echo rc=$?; cat f
## ed print dot
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '.p
q
' | bb ed f; echo rc=$?; cat f
## ed print current after open
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'p
q
' | bb ed f; echo rc=$?; cat f
## ed empty command advances
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '


q
' | bb ed f; echo rc=$?; cat f
## ed number alone
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '3
q
' | bb ed f; echo rc=$?; cat f
## ed minus
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '3
-
-
q
' | bb ed f; echo rc=$?; cat f
## ed dot command
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2
.
q
' | bb ed f; echo rc=$?; cat f
## ed dot with address error
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2.
q
' | bb ed f; echo rc=$?; cat f
## ed line number =
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '=
$=
3=
q
' | bb ed f; echo rc=$?; cat f
## ed , alone
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' ',
q
' | bb ed f; echo rc=$?; cat f
## ed 2, alone
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2,
q
' | bb ed f; echo rc=$?; cat f
## ed ,3
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' ',3p
q
' | bb ed f; echo rc=$?; cat f
## ed address arithmetic
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '$-1p
2+1p
.+1p
$-2,$p
q
' | bb ed f; echo rc=$?; cat f
## ed address spaces
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' ' 2 , 3 p
q
' | bb ed f; echo rc=$?; cat f
## ed address plus minus chain
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '1+2-1p
q
' | bb ed f; echo rc=$?; cat f
## ed search address
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '/thr/p
q
' | bb ed f; echo rc=$?; cat f
## ed search address closing slash
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '/thr/,/fou/p
q
' | bb ed f; echo rc=$?; cat f
## ed search not found
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '/zzz/p
q
' | bb ed f; echo rc=$?; cat f
## ed search empty reuse
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '/two/p
//p
q
' | bb ed f; echo rc=$?; cat f
## ed search empty none
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '//p
q
' | bb ed f; echo rc=$?; cat f
## ed search wraps no
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '4
/one/p
q
' | bb ed f; echo rc=$?; cat f
## ed search then substitute empty
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '/two/s//2/
,p
q
' | bb ed f; echo rc=$?; cat f
## ed mark
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2ka
4kb
'\''ap
'\''a,'\''bp
'\''bp
q
' | bb ed f; echo rc=$?; cat f
## ed mark bad
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'kA
k
q
' | bb ed f; echo rc=$?; cat f
## ed mark use bad
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' ''\''Ap
'\''
q
' | bb ed f; echo rc=$?; cat f
## ed mark unset
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' ''\''zp
q
' | bb ed f; echo rc=$?; cat f
## ed bad range
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '0p
9p
3,2p
q
' | bb ed f; echo rc=$?; cat f
## ed bad range comma
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '1,9p
0,2p
q
' | bb ed f; echo rc=$?; cat f
## ed line does not exist
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '9
q
' | bb ed f; echo rc=$?; cat f
## ed unimplemented command
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'x
q
' | bb ed f; echo rc=$?; cat f
## ed unimplemented j
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '1,2j
q
' | bb ed f; echo rc=$?; cat f
## ed list
printf 'a\tb\nc\001\377d\x7f\n\xc3\xa9\n' > f
printf 'l\n1,$l\nq\n' | bb ed f; echo rc=$?
## ed list no trailing newline
printf 'ab' > f
printf ',l\nq\n' | bb ed f; echo rc=$?
## ed list esc
printf '\033[1m \x9b\n' > f
printf ',l\nq\n' | bb ed f; echo rc=$?
## ed delete
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2d
,p
q
' | bb ed f; echo rc=$?; cat f
## ed delete range
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2,3d
,p
q
' | bb ed f; echo rc=$?; cat f
## ed delete current moves
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '3d
.p
q
' | bb ed f; echo rc=$?; cat f
## ed delete last
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '$d
.p
q
' | bb ed f; echo rc=$?; cat f
## ed delete all
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' ',d
.p
=
p
q
' | bb ed f; echo rc=$?; cat f
## ed delete bad range
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '0d
9d
q
' | bb ed f; echo rc=$?; cat f
## ed delete then write
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2d
w
q
' | bb ed f; echo rc=$?; cat f
## ed append
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2a
new
.
,p
q
' | bb ed f; echo rc=$?; cat f
## ed append two lines
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'a
x
y
.
,p
q
' | bb ed f; echo rc=$?; cat f
## ed append at 0
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '0a
new
.
,p
q
' | bb ed f; echo rc=$?; cat f
## ed append eof ends
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'a
x
y
' | bb ed f; echo rc=$?; cat f
## ed append on empty
printf 'a\nx\n.\n,p\nq\n' | bb ed; echo rc=$?
## ed insert
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2i
new
.
,p
q
' | bb ed f; echo rc=$?; cat f
## ed insert at start
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '1i
new
.
,p
q
' | bb ed f; echo rc=$?; cat f
## ed insert on empty
printf 'i\nx\n.\n,p\nq\n' | bb ed; echo rc=$?
## ed insert uses dot
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '3
i
new
.
,p
q
' | bb ed f; echo rc=$?; cat f
## ed change
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2c
TWO
.
,p
q
' | bb ed f; echo rc=$?; cat f
## ed change range
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2,3c
X
Y
Z
.
,p
q
' | bb ed f; echo rc=$?; cat f
## ed dot alone ends input only
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'a
.
,p
q
' | bb ed f; echo rc=$?; cat f
## ed dot with spaces is text
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'a
 . 
.
,p
q
' | bb ed f; echo rc=$?; cat f
## ed substitute
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 's/two/2/
,p
q
' | bb ed f; echo rc=$?; cat f
## ed substitute line
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2s/two/2/
.p
q
' | bb ed f; echo rc=$?; cat f
## ed substitute range
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '1,5s/o/0/
,p
q
' | bb ed f; echo rc=$?; cat f
## ed substitute global
printf 'aaa\nbab\n' > f
printf ',s/a/X/g\n,p\nq\n' | bb ed f; echo rc=$?
## ed substitute print
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2s/two/2/p
q
' | bb ed f; echo rc=$?; cat f
## ed substitute gp
printf 'aaa\n' > f
printf 's/a/X/gp\nq\n' | bb ed f; echo rc=$?
## ed substitute longer
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2s/two/TWOTWO/
,p
q
' | bb ed f; echo rc=$?; cat f
## ed substitute longer global
printf 'aaa\n' > f
printf 's/a/bb/g\n,p\nq\n' | bb ed f; echo rc=$?
## ed substitute shorter global
printf 'aaaa\n' > f
printf 's/aa/b/g\n,p\nq\n' | bb ed f; echo rc=$?
## ed substitute delete
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2s/two//
,p
q
' | bb ed f; echo rc=$?; cat f
## ed substitute other delim
printf 'a/b\n' > f
printf 's,/,-,\n,p\nq\n' | bb ed f; echo rc=$?
## ed substitute missing 2nd delim
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 's/two
q
' | bb ed f; echo rc=$?; cat f
## ed substitute missing 3rd delim
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2s/two/2
,p
q
' | bb ed f; echo rc=$?; cat f
## ed substitute bad delim
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 's two 2
q
' | bb ed f; echo rc=$?; cat f
## ed substitute empty cmd
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 's
q
' | bb ed f; echo rc=$?; cat f
## ed substitute unknown option
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 's/one/1/x
q
' | bb ed f; echo rc=$?; cat f
## ed substitute not found
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 's/zzz/1/
q
' | bb ed f; echo rc=$?; cat f
## ed substitute empty reuse
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '/two/
s//2/
,p
q
' | bb ed f; echo rc=$?; cat f
## ed substitute empty no prev
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 's//2/
q
' | bb ed f; echo rc=$?; cat f
## ed substitute no match in range prints
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '1,5s/o/0/p
q
' | bb ed f; echo rc=$?; cat f
## ed substitute print only changed
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' ',s/t/T/p
q
' | bb ed f; echo rc=$?; cat f
## ed substitute regex is literal
printf 'a.b\naxb\n' > f
printf ',s/./X/\n,p\nq\n' | bb ed f; echo rc=$?
## ed substitute newline in replacement unsupported
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2s/two/a\nb/
,p
q
' | bb ed f; echo rc=$?; cat f
## ed substitute moves dot
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '1,3s/o/0/
.p
q
' | bb ed f; echo rc=$?; cat f
## ed substitute with repl containing match
printf 'abab\n' > f
printf 's/ab/abab/g\n,p\nq\n' | bb ed f; echo rc=$?
## ed write
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2d
w
q
' | bb ed f; echo rc=$?; cat f
## ed write other file
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'w g
q
' | bb ed f; echo rc=$?; cat g
## ed write range
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2,3w g
q
' | bb ed f; echo rc=$?; cat g
## ed write no name
printf 'a\n' | bb ed; echo rc=$?
## ed write no name with text
printf 'a\nx\n.\nw\nq\n' | bb ed; echo rc=$?
## ed w bad command
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'wg
q
' | bb ed f; echo rc=$?; cat f
## ed write -s
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'w g
q
' | bb ed -s f; echo rc=$?; cat g
## ed write bad range
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '5,9w g
q
' | bb ed f; echo rc=$?; ls
## ed write unwritable
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'w /nonexistent/x
q
' | bb ed f; echo rc=$?; cat f
## ed write clean after
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'a
x
.
w
q
' | bb ed f; echo rc=$?; cat f
## ed write sets file name
printf 'x\n' > g
printf 'a\nnew\n.\nf g\nw\nq\n' | bb ed; echo rc=$?; cat g
## ed read
printf 'a\nb\n' > g
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf 'r g\n,p\nq\n' | bb ed f; echo rc=$?
## ed read at line
printf 'a\nb\n' > g
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '2r g\n,p\nq\n' | bb ed f; echo rc=$?
## ed read at 0
printf 'a\nb\n' > g
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '0r g\n,p\nq\n' | bb ed f; echo rc=$?
## ed read -s
printf 'a\nb\n' > g
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf 'r g\n,p\nq\n' | bb ed -s f; echo rc=$?
## ed read missing
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'r nonexist
q
' | bb ed f; echo rc=$?; cat f
## ed read no name
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'r
q
' | bb ed f; echo rc=$?; cat f
## ed read bad cmd
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'rg
q
' | bb ed f; echo rc=$?; cat f
## ed read no newline at end
printf 'a\nb' > g
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf 'r g\n,p\nq\n' | bb ed f; echo rc=$?
## ed read dir
mkdir d
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf 'r d\nq\n' | bb ed f; echo rc=$?
## ed read into empty
printf 'x\ny\n' > g
printf 'r g\n,p\nq\n' | bb ed; echo rc=$?
## ed read sets file name
printf 'x\ny\n' > g
printf 'r g\nf\nq\n' | bb ed; echo rc=$?
## ed open missing file
printf 'q\n' | bb ed nonexist; echo rc=$?
## ed open file prints count
printf 'abc\n' > f; printf 'q\n' | bb ed f; echo rc=$?
## ed open -s no count
printf 'abc\n' > f; printf 'q\n' | bb ed -s f; echo rc=$?
## ed open empty file
: > f; printf 'p\n,p\na\nx\n.\n,p\nq\n' | bb ed f; echo rc=$?
## ed open no trailing newline
printf 'abc' > f; printf ',p\nq\n' | bb ed f; echo rc=$?
## ed open dir
mkdir d; printf 'q\n' | bb ed d; echo rc=$?
## ed file name command
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'f
q
' | bb ed f; echo rc=$?; cat f
## ed file name none
printf 'f\nq\n' | bb ed; echo rc=$?
## ed file name set
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'f other
f
w
q
' | bb ed f; echo rc=$?; cat other
## ed file name bad
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'fx
q
' | bb ed f; echo rc=$?; cat f
## ed quit dirty answer y
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'd
q
y
' | bb ed f; echo rc=$?; cat f
## ed quit dirty answer n then q
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'd
q
n
q
y
' | bb ed f; echo rc=$?; cat f
## ed quit dirty eof
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'd
q
' | bb ed f; echo rc=$?; cat f
## ed quit with address
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '1q
q
' | bb ed f; echo rc=$?; cat f
## ed quit with args
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'q x
q
' | bb ed f; echo rc=$?; cat f
## ed quit clean
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'q
' | bb ed f; echo rc=$?; cat f
## ed quit no newline
printf 'q' | bb ed; echo rc=$?
## ed eof ends
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '' | bb ed f; echo rc=$?; cat f
## ed eof after commands
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'p
' | bb ed f; echo rc=$?; cat f
## ed no final newline last command
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '1p
2p' | bb ed f; echo rc=$?; cat f
## ed prompt -p
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'p
q
' | bb ed -p '*' f; echo rc=$?; cat f
## ed prompt -p with escapes
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'p
q
' | bb ed -p '\\a>\\x41\\101 ' f; echo rc=$?; cat f
## ed prompt -p dollar
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'q
' | bb ed -p '\\$ ' f; echo rc=$?; cat f
## ed prompt in append
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'a
x
.
q
y
' | bb ed -p '> ' f; echo rc=$?; cat f
## ed prompt quit really
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' 'd
q
y
' | bb ed -p '> ' f; echo rc=$?; cat f
## ed z
seq 1 60 > f
printf 'z\n.p\nz.\n.p\nz-\n.p\nq\n' | bb ed f; echo rc=$?
## ed z from start
seq 1 60 > f
printf '1\nz\n.p\nq\n' | bb ed f; echo rc=$?
## ed z near end
seq 1 30 > f
printf '25\nz\n.p\nq\n' | bb ed f; echo rc=$?
## ed c then undo none
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2c
X
.
u
q
y
' | bb ed f; echo rc=$?; cat f
## ed large file
seq 1 5000 > f
printf '2500p\n$p\n1,3d\n1p\nw\nq\n' | bb ed f; echo rc=$?; md5sum f
## ed long line
head -c 3000 /dev/zero | tr '\0' a > f; echo >> f
printf 'p\nq\n' | bb ed f | wc -c
## ed long typed line truncation
printf 'a\n' > f
printf 'a\n'"$(head -c 1500 /dev/zero | tr '\0' b)"'\n.\nw g\nq\n' | bb ed f; echo rc=$?; wc -c g
## ed NUL in command line
printf 'a\n' > f; printf 'p\0x\nq\n' | bb ed f; echo rc=$?
## ed NUL in file
printf 'a\0b\nc\n' > f; printf ',p\nq\n' | bb ed f | od -c | head; echo rc=$?
## ed CRLF commands
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2p
q
' | bb ed f; echo rc=$?; cat f
## ed trailing spaces in command
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2p   
q
' | bb ed f; echo rc=$?; cat f
## ed leading spaces in command
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '   2p
q
' | bb ed f; echo rc=$?; cat f
## ed command letters uppercase unsupported
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2P
q
' | bb ed f; echo rc=$?; cat f
## ed bad option
bb ed -x 2>&1 | head -2; echo rc=$?
## ed dash dash file
printf 'a\n' > ./-f; printf ',p\nq\n' | bb ed -- -f; echo rc=$?
## ed set dot after addresses
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '2,3p
.p
q
' | bb ed f; echo rc=$?; cat f
## ed search sets dot
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '/four/
.p
q
' | bb ed f; echo rc=$?; cat f
## ed search in range start from dot
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '3
/o/p
/o/p
q
' | bb ed f; echo rc=$?; cat f
## ed unterminated search addr
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '/two
q
' | bb ed f; echo rc=$?; cat f
## ed addr then no command prints
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '/two/
q
' | bb ed f; echo rc=$?; cat f
## ed double comma
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '1,2,3p
q
' | bb ed f; echo rc=$?; cat f
## ed negative number arithmetic
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '3-5p
q
' | bb ed f; echo rc=$?; cat f
## ed big number
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '99999999999p
q
' | bb ed f; echo rc=$?; cat f
## ed append after dirty quit prompt
printf 'one\ntwo\nthree\nfour\nfive\n' > f
printf '%s' '1a
x
.
q
n
q
y
' | bb ed f; echo rc=$?; cat f
