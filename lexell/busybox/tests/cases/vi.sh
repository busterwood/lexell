## help -H
bb vi -H; echo rc=$?
## help -h
bb vi -h; echo rc=$?
## help --help
bb vi --help; echo rc=$?
## bad option
bb vi -z; echo rc=$?
## -c needs argument
bb vi -c; echo rc=$?
## stdin eof
printf 'abc\n' > f; bb vi f < /dev/null; echo rc=$?
## stdin eof new file
bb vi < /dev/null; echo rc=$?
## quit
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ':q' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## quit bang after change
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ix ESC ':q!' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## insert and write
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'ihello ' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## append and write
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT Aend ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## open line below
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'onew line' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## open line above
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'Onew line' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## delete words
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'dwdw:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## dd and p
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'ddjp:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## yy and P
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'yyGP:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## x X
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT '3x$X:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## cw
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT cwNEW ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## cc
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT jccchanged ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## C
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT wCtail ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## D
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'wD:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## J
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT '3J:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## r
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'rXlrY3rZ:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## R
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT Rabc ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## tilde
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT '5~:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## undo
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'ddddu:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## undo all
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'ddddxuuu:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## dot
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'dw..:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## dot insert
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'ihi ' ESC 'j.:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## shift
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT '>>j>>j<<:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## search
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT '/fiveix' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## search backward
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'G?oneix' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## search n N
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT '/ennNix' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## marks
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'jmaG'"'"'add:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## registers
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT '"ayyj"byyG"ap"bp:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## colon s
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ':%s/e/E/g:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## colon d
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ':2,3d:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## colon y put
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ':2,3yGp:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## colon r
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
printf 'inserted\n' > g
vk WAIT WAIT ':r g:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## colon w other
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ':w g:q' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat g
## colon e
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
printf 'other\n' > g
vk WAIT WAIT ':e gix' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f g
## colon set
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ':set ai5jAxy' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## colon list
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ':2l:q' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## colon shell
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ':!echo hi:q' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## goto line
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ':3ix' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## G gg
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT Gix ESC ggiy ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## scrolling
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
seq 1 100 > f
vk WAIT WAIT 'ix' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## scroll G
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
seq 1 100 > f
vk WAIT WAIT Gix ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## half page scroll
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
seq 1 100 > f
vk WAIT WAIT 'ix' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## H M L
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
seq 1 100 > f
vk WAIT WAIT Lix ESC Hix ESC Mix ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## long lines
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
python3 -c "print('x'*200 + 'END')" > f
vk WAIT WAIT '$ix' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## tabs
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'a\tb\n\tc\n' > f
vk WAIT WAIT '$ix' ESC jix ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## control chars
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'a\x01b\n' > f
vk WAIT WAIT '$ix' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## new file
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
vk WAIT WAIT ihello ESC ':wq' | bb vi newf
echo "rc=${PIPESTATUS[1]}"
cat newf
## no file name
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
vk WAIT WAIT ihello ESC ':w:q!' | bb vi
echo "rc=${PIPESTATUS[1]}"
cat f
## several files
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
printf 'second\n' > g
vk WAIT WAIT 'x:wqx:wq' | bb vi f g
echo "rc=${PIPESTATUS[1]}"
cat f g
## next
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
printf 'second\n' > g
vk WAIT WAIT ':nx:wq' | bb vi f g
echo "rc=${PIPESTATUS[1]}"
cat f g
## ZZ
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT xZZ | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## ZQ
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT xZQ | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## -c commands
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ':wq' | bb vi -c '2' -c 's/four/FOUR/' f
echo "rc=${PIPESTATUS[1]}"
cat f
## -R
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'x:wq:q!' | bb vi -R f
echo "rc=${PIPESTATUS[1]}"
cat f
## EXINIT
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT '5jAxy' ESC ':wq' | EXINIT='set ai' bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## readonly file
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
chmod 444 f
vk WAIT WAIT 'x:w:q!' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## window size from terminal reply
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk '[30;100R' WAIT WAIT ':q' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## window size reply then edit
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk '[10;40R' WAIT WAIT Gix ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## ctrl chars cmds
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ':q' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## unknown commands
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'K&*:q' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## cursor keys
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT '[B[C[A[D' WAIT ix ESC ':q!' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## insert special keys
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'i' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## ctrl-v and enter
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'ix' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## backspace insert
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'A123' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## ctrl-h in colon
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ':qq!' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## percent
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'f(a, (b))\n' > f
vk WAIT WAIT 'f(%ix' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## paragraph
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT '}ix' ESC '{iy' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## word motions
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT wwbeEBWix ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## f t
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'fe;,ttix' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## counts
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT '3j2l2dw:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## G with count
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
seq 1 50 > f
vk WAIT WAIT '25Gdd:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## pipe to cat
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ':1,2!cat:q!' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## write range
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ':2,3w part:q' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat part
## substitute with status
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ':%s/o/0/g:q!' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## many changes
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
seq 1 200 > f
vk WAIT WAIT '100Gdd50GpGxggJu:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## undo queue
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'iabcde' ESC 'u:wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## replace mode backspace
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT 'Rabc' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## autoindent
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ':set ai5jAx' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## expandtab
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT ':set eti	x' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
## mark context
vk() { local a; for a in "$@"; do case "$a" in ESC) sleep 0.2; printf '\033'; sleep 0.2;; WAIT) sleep 0.2;; *) printf '%s' "$a";; esac; done; sleep 0.1; }
printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
vk WAIT WAIT '3G5G'"'"''"'"'ix' ESC ':wq' | bb vi f
echo "rc=${PIPESTATUS[1]}"
cat f
