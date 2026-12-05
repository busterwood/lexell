## grep simple match
printf 'one\ntwo\nthree\n' > f; bb grep t f; echo "rc=$?"
## grep no match
printf 'one\ntwo\n' > f; bb grep zzz f; echo "rc=$?"
## grep stdin default
printf 'one\ntwo\n' | bb grep two; echo "rc=$?"
## grep stdin dash and file prefix
printf 'one\ntwo\n' > f; printf 'two\n' | bb grep two - f; echo "rc=$?"
## grep two files prefix
printf 'a1\nb\n' > f; printf 'a2\n' > g; bb grep a f g
## grep -h no prefix
printf 'a1\nb\n' > f; printf 'a2\n' > g; bb grep -h a f g
## grep -H single file
printf 'a1\nb\n' > f; bb grep -H a f
## grep -H then -h
printf 'a1\n' > f; bb grep -Hh a f; bb grep -hH a f
## grep -n line numbers
printf 'a\nb\na\n' > f; bb grep -n a f
## grep -n with prefix
printf 'a\nb\na\n' > f; bb grep -Hn a f
## grep -c counts
printf 'a\nb\na\n' > f; bb grep -c a f; bb grep -c z f; echo "rc=$?"
## grep -c two files
printf 'a\nb\na\n' > f; printf 'z\n' > g; bb grep -c a f g
## grep -l
printf 'a\n' > f; printf 'z\n' > g; bb grep -l a f g; echo "rc=$?"
## grep -L
printf 'a\n' > f; printf 'z\n' > g; bb grep -L a f g; echo "rc=$?"
## grep -L all match
printf 'a\n' > f; bb grep -L a f; echo "rc=$?"
## grep -q match
printf 'a\n' > f; bb grep -q a f; echo "rc=$?"
## grep -q no match
printf 'a\n' > f; bb grep -q z f; echo "rc=$?"
## grep -q with missing file still success
printf 'a\n' > f; bb grep -q a nofile f; echo "rc=$?"
## grep --quiet long option
printf 'a\n' > f; bb grep --quiet a f; echo "rc=$?"
## grep -s suppresses errors
printf 'a\n' > f; bb grep -s a nofile f; echo "rc=$?"
## grep missing file
bb grep a nofile; echo "rc=$?"
## grep missing file and a match
printf 'a\n' > f; bb grep a nofile f; echo "rc=$?"
## grep -v inverts
printf 'a\nb\nc\n' > f; bb grep -v b f
## grep -v all lines match
printf 'a\n' > f; bb grep -v a f; echo "rc=$?"
## grep -i ignore case
printf 'Hello\nhello\nHELLO\nx\n' > f; bb grep -i hello f
## grep -w whole words
printf 'foo bar\nfoobar\nbar_foo\nbar-foo\nfoo\n' > f; bb grep -w foo f
## grep -w with repeated tries
printf 'foobar foo\nxfoo foox foo\nfoofoo\n' > f; bb grep -w foo f
## grep -w zero length match
printf 'foo\n' > f; bb grep ^ f; bb grep -w ^ f; echo "rc=$?"
## grep -x whole line
printf 'foo\nfoo bar\nbar foo\n' > f; bb grep -x foo f
## grep -x with alternation
printf 'ab\na\nabc\n' > f; bb grep -xE 'a|ab' f
## grep -o only matching
printf 'foo bar foo\nxx\nfoofoo\n' > f; bb grep -o foo f
## grep -on
printf 'foo bar foo\nxx\nfoofoo\n' > f; bb grep -on foo f
## grep -o empty matches are not printed
printf 'test\n' > f; bb grep -o '' f; echo "rc=$?"; bb grep -o 'x*' f; echo "rc=$?"
## grep -o with star
printf 'aaa b aa\n' > f; bb grep -o 'a*' f
## grep -ov prints nothing
printf 'a\nb\n' > f; bb grep -ov a f; echo "rc=$?"; bb grep -ovn a f; echo "rc=$?"
## grep -oi
printf 'Foo fOO\n' > f; bb grep -oi foo f
## grep -ob anchors in -o
printf 'abab\n' > f; bb grep -o '^ab' f
## grep -ow
printf 'foo foobar foo\n' > f; bb grep -ow foo f
## grep -ox
printf 'foo\nfoo bar\n' > f; bb grep -ox foo f
## grep -F literal
printf 'a.b\naxb\n' > f; bb grep -F 'a.b' f; bb grep 'a.b' f
## grep -F special characters
printf 'a*b\n[x]\n\\d\n' > f; bb grep -F 'a*b' f; bb grep -F '[x]' f; bb grep -F '\d' f
## grep -Fi
printf 'Hello\nHELLO\nxx\n' > f; bb grep -Fi hello f
## grep -Fw
printf 'foo bar\nfoobar\nbar foo\nfoo_bar\n' > f; bb grep -Fw foo f
## grep -Fx
printf 'foo\nfoo bar\nfoo\n' > f; bb grep -Fx foo f
## grep -Fo
printf 'a foo b foo\nxx\n' > f; bb grep -Fo foo f
## grep -Fov
printf 'a foo\nxx\n' > f; bb grep -Fov foo f; echo "rc=$?"
## grep -Fc
printf 'foo\nfoo\nbar\n' > f; bb grep -Fc foo f
## grep -Fv
printf 'foo\nbar\n' > f; bb grep -Fv foo f
## grep -F empty pattern matches all
printf 'a\n\nb\n' > f; bb grep -cF '' f
## grep -E extended
printf 'ab\naab\nb\n' > f; bb grep -E 'a+b' f; bb grep -E 'a|b$' f
## grep -E intervals
printf 'aa\na\naaa\n' > f; bb grep -E 'a{2}' f; bb grep -Ex 'a{2,3}' f
## grep basic regex with escapes
printf 'aa\na\n' > f; bb grep 'a\{2\}' f; bb grep 'a\+' f; bb grep -c 'a\|b' f
## grep basic regex backreference
printf 'abab\nabba\n' > f; bb grep '\(ab\)\1' f
## grep bracket classes
printf 'a1\nb\n_\n' > f; bb grep '[[:digit:]]' f; bb grep '[^[:alnum:]]' f
## grep anchors
printf 'abc\nxabc\nabcx\n' > f; bb grep '^abc' f; bb grep 'abc$' f; bb grep '^abc$' f
## grep word boundaries gnu
printf 'foo bar\nfoobar\n' > f; bb grep '\<foo\>' f; bb grep '\bbar' f
## grep bad regex
printf 'a\n' > f; bb grep 'a\(' f; echo "rc=$?"
## grep bad regex bracket
printf 'a\n' > f; bb grep '[a' f; echo "rc=$?"
## grep bad regex only at first line
: > f; bb grep 'a\(' f; echo "rc=$?"
## grep -e multiple patterns
printf 'a\nb\nc\n' > f; bb grep -e a -e c f
## grep -e pattern from option and files
printf 'a\nb\nc\n' > f; bb grep -e b f
## grep -e with newline separated patterns
printf 'a\nb\nc\n' > f; bb grep -e 'a
c' f
## grep pattern with newline operand
printf 'a\nb\nc\n' > f; bb grep 'b
c' f
## grep trailing newline in pattern matches everything
printf 'a\nb\n' > f; bb grep 'x
' f
## grep -f patterns from file
printf 'a\nc\n' > p; printf 'a\nb\nc\n' > f; bb grep -f p f
## grep -f from stdin
printf 'a\n' | bb grep -f - f; printf 'a\nb\n' > f; printf 'b\n' | bb grep -f - f
## grep -f and -e
printf 'a\n' > p; printf 'a\nb\nc\n' > f; bb grep -f p -e c f
## grep -f empty file matches nothing
: > p; printf 'a\nb\n' > f; bb grep -f p f; echo "rc=$?"
## grep -f empty file with -v
: > p; printf 'a\nb\n' > f; bb grep -vf p f; echo "rc=$?"
## grep -f empty file with -x
: > p; printf 'a\n\nb\n' > f; bb grep -xf p f; echo "rc=$?"
## grep -f missing file
printf 'a\n' > f; bb grep -f nopat f; echo "rc=$?"
## grep -f pattern file with empty line matches all
printf 'zzz\n\n' > p; printf 'a\nb\n' > f; bb grep -f p f
## grep -o with several patterns shows the first that matches
printf 'abc\n' > f; bb grep -o -e ab -e abc f; bb grep -o -e abc -e ab f
## grep -m max count
printf 'a\na\na\nb\n' > f; bb grep -m2 a f; bb grep -m 1 -c a f
## grep -m 0
printf 'a\na\n' > f; bb grep -m0 a f; echo "rc=$?"
## grep -m negative
printf 'a\n' > f; bb grep -m -1 a f; echo "rc=$?"
## grep -m not a number
printf 'a\n' > f; bb grep -m x a f; echo "rc=$?"
## grep -A trailing context
printf '1\n2\nm\n4\n5\n6\n' > f; bb grep -A2 m f
## grep -B leading context
printf '1\n2\nm\n4\n5\n6\n' > f; bb grep -B2 m f
## grep -C context
printf '1\n2\n3\nm\n5\n6\n7\n' > f; bb grep -C1 m f
## grep context groups separated
printf 'm\n2\n3\n4\n5\nm\n7\n' > f; bb grep -A1 m f; bb grep -B1 m f
## grep context adjacent groups merge
printf 'm\n2\nm\n4\n' > f; bb grep -A1 m f; bb grep -C1 -n m f
## grep context overlapping before and after
printf 'a\nb\nm\nc\nd\nm\ne\n' > f; bb grep -n -A1 -B1 m f
## grep -A with -C override
printf '1\n2\n3\nm\n5\n6\n7\n' > f; bb grep -C1 -A2 m f; bb grep -A2 -C1 m f
## grep -B with -C override
printf '1\n2\n3\nm\n5\n6\n7\n' > f; bb grep -C1 -B2 m f
## grep context across files
printf 'm\nx\n' > f; printf 'y\nm\n' > g; bb grep -A1 m f g; bb grep -B1 m f g
## grep context separator across files with -h
printf 'x\nm\n' > f; printf 'y\nm\n' > g; bb grep -h -B1 m f g
## grep context with -v
printf 'a\nb\nc\nd\n' > f; bb grep -v -A1 a f
## grep context with -c ignores context
printf 'a\nm\nb\n' > f; bb grep -c -A1 m f; bb grep -l -B1 m f
## grep context with -m
printf 'm\nx\nm\ny\nm\n' > f; bb grep -m1 -A1 m f; bb grep -m2 -A1 m f
## grep context with -o
printf 'a\nfoo\nb\n' > f; bb grep -o -A1 foo f
## grep -A bad number
printf 'a\n' > f; bb grep -A x a f; echo "rc=$?"
## grep -A negative
printf 'a\n' > f; bb grep -A -1 a f; echo "rc=$?"
## grep -B large number
printf 'a\nm\n' > f; bb grep -B 1000000 m f
## grep -r directory
mkdir -p d/sub; printf 'hit\n' > d/a; printf 'miss\n' > d/b; printf 'hit2\n' > d/sub/c; bb grep -r hit d | sort
## grep -r with trailing slash
mkdir -p d/sub; printf 'hit\n' > d/a; printf 'hit2\n' > d/sub/c; bb grep -r hit d/ | sort
## grep -r on a file
printf 'hit\n' > f; bb grep -r hit f
## grep -rh
mkdir -p d; printf 'hit\n' > d/a; printf 'hit\n' > d/b; bb grep -rh hit d
## grep -rn
mkdir -p d; printf 'x\nhit\n' > d/a; bb grep -rn hit d
## grep -rl
mkdir -p d; printf 'hit\n' > d/a; printf 'no\n' > d/b; bb grep -rl hit d
## grep -rc
mkdir -p d; printf 'hit\n' > d/a; printf 'no\n' > d/b; bb grep -rc hit d | sort
## grep -r symlinks: -r follows only command-line links
mkdir -p d e; printf 'hit\n' > e/x; ln -s ../e d/link; ln -s e/x lf; bb grep -r hit d; echo "rc=$?"; bb grep -r hit lf; bb grep -r hit .  | sort
## grep -R follows symlinks
mkdir -p d e; printf 'hit\n' > e/x; ln -s ../e d/link; bb grep -R hit d
## grep -r no operand reads stdin
printf 'hit\n' | bb grep -r hit; echo "rc=$?"
## grep -r dangling symlink
mkdir d; ln -s nowhere d/dang; printf 'hit\n' > d/a; bb grep -R hit d; echo "rc=$?"; bb grep -r hit d; echo "rc=$?"
## grep -rs
mkdir d; ln -s nowhere d/dang; printf 'hit\n' > d/a; bb grep -Rs hit d; echo "rc=$?"
## grep directory without -r
mkdir d; bb grep a d; echo "rc=$?"
## grep unreadable file
printf 'a\n' > f; chmod 000 f; bb grep a f; echo "rc=$?"; chmod 644 f
## grep unreadable file as root-less -s
printf 'a\n' > f; chmod 000 f; bb grep -s a f; echo "rc=$?"; chmod 644 f
## grep empty file
: > f; bb grep a f; echo "rc=$?"; bb grep -c a f; bb grep -v a f; echo "rc=$?"
## grep last line without newline
printf 'a\nb' > f; bb grep b f | od -c
## grep empty lines
printf 'a\n\nb\n' > f; bb grep -n '^$' f; bb grep -c '' f
## grep binary data
printf 'a\0b\nc\n' > f; bb grep -c . f; bb grep b f | od -c
## grep NUL splits lines
printf 'ab\0cd\nef\n' > f; bb grep -n . f
## grep high bytes
printf '\xff\xfe\nplain\n' > f; bb grep -c . f; bb grep -a plain f; bb grep -o . f | od -c | head -3
## grep -i with high bytes
printf '\xc3\xa9\n\xc3\x89\n' > f; bb grep -i "$(printf '\xc3\xa9')" f | od -c
## grep long line
head -c 200000 /dev/zero | tr '\0' 'a' > f; echo >> f; bb grep -c 'a$' f; bb grep -o 'a*' f | wc -c
## grep many lines
seq 1 100000 > f; bb grep -c 9 f; bb grep -n '^5000' f | head -3
## grep -a and -I are accepted
printf 'a\n' > f; bb grep -a a f; bb grep -I a f
## grep --color is accepted and ignored
printf 'a\n' > f; bb grep --color a f; bb grep --color=always a f; bb grep --colour a f; echo "rc=$?"
## grep --color with option attached
printf 'a\n' > f; bb grep --color=never -n a f
## grep no pattern is usage
bb grep; echo "rc=$?"
## grep unknown option
bb grep -k a; echo "rc=$?"
## grep --help
bb grep --help; echo "rc=$?"
## grep -- ends options
printf -- '-a\n' > f; bb grep -- -a f
## grep pattern starting with dash via -e
printf -- '-a\n' > f; bb grep -e -a f
## grep option clusters
printf 'abc\nxyz\n' > f; bb grep -inH ABC f
## grep -y is not an option
printf 'a\n' > f; bb grep -y a f; echo "rc=$?"
## grep -c with -n -l -q ignore line numbers
printf 'a\n' > f; bb grep -cn a f; bb grep -ln a f; bb grep -qn a f; echo "rc=$?"
## grep -lc
printf 'a\n' > f; bb grep -lc a f; bb grep -Lc z f
## grep -E star at start
printf '*a\n' > f; bb grep -E '*a' f; echo "rc=$?"; bb grep '*a' f
## grep -E empty alternative
printf 'a\nb\n' > f; bb grep -cE 'a|' f
## grep -e empty pattern
printf 'a\n\n' > f; bb grep -c -e '' f
## grep multiple -e with -v
printf 'a\nb\nc\n' > f; bb grep -v -e a -e b f
## grep multiple -e with -w and -x
printf 'foo\nfoo bar\nbar\n' > f; bb grep -w -e foo -e bar f; bb grep -x -e foo -e bar f
## grep -n -o multiple per line with patterns
printf 'ab cd ab\n' > f; bb grep -on -e ab -e cd f
## grep -s only suppresses open errors for directories recursion
mkdir d; printf 'hit\n' > d/a; bb grep -rs hit d nofile; echo "rc=$?"
## grep -r several dirs
mkdir d e; printf 'hit\n' > d/a; printf 'hit\n' > e/b; bb grep -r hit d e | sort
## grep -r with file and dir mix prefix
mkdir d; printf 'hit\n' > d/a; printf 'hit\n' > f; bb grep -r hit f d | sort
## grep -rH one file
printf 'hit\n' > f; bb grep -rH hit f; bb grep -rh hit f
## grep egrep
printf 'ab\nb\n' > f; bb egrep 'a+b' f; bb egrep -c 'a|b' f
## grep egrep -F
printf 'a+b\n' > f; bb egrep -F 'a+b' f
## fgrep literal
printf 'a.b\naxb\n' > f; bb fgrep 'a.b' f
## fgrep -i -w
printf 'Foo bar\nfoobar\n' > f; bb fgrep -iw foo f
## fgrep -E leaves F on
printf 'a+b\n' > f; bb fgrep -E 'a+b' f
## egrep --help
bb egrep --help; echo "rc=$?"
## fgrep --help
bb fgrep --help; echo "rc=$?"
## egrep bad regex
printf 'a\n' > f; bb egrep 'a(' f; echo "rc=$?"
## grep -x -F empty pattern
printf 'a\n\n' > f; bb grep -xF '' f | od -c; bb grep -xc '' f
## grep -w empty regex pattern
printf 'a\n\n b\n' > f; bb grep -w '' f | od -c
## grep -c with -v
printf 'a\nb\n' > f; bb grep -vc a f
## grep -L with -v
printf 'a\n' > f; printf 'b\n' > g; bb grep -Lv a f g; echo "rc=$?"
## grep to a closed pipe
seq 1 100000 > f; bb grep 1 f | head -1
## grep stdin dash twice
printf 'a\nb\n' | bb grep a - -; echo "rc=$?"
## grep -h with -c two files
printf 'a\n' > f; printf 'a\na\n' > g; bb grep -hc a f g
## grep case sensitivity of classes
printf 'A\na\n' > f; bb grep -i '[a-c]' f; bb grep '[[:upper:]]' f
