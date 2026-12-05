## echo plain
bb echo hello world
## echo no args
bb echo
## echo -n
bb echo -n hello; echo "|"
## echo -e escapes
bb echo -e 'a\tb\nc\\d\x41\101\0101\e[0m\a\b\f\r\v' | od -c
## echo -e with \c
bb echo -e 'one\ctwo' three; echo "|"
## echo -e \c in later arg
bb echo -e one 'two\c' three; echo "|"
## echo -ne
bb echo -ne 'x\ty\n'
## echo -en and -E
bb echo -en 'x\ty\n'; bb echo -E 'a\tb'; bb echo -neE 'a\tb'; echo
## echo -eE disables? (last wins in order)
bb echo -e -E 'a\tb'; bb echo -E -e 'a\tb'
## echo invalid option is echoed
bb echo -x hello; bb echo -nx hello; bb echo -ne -x
## echo single dash
bb echo -; bb echo - -n; bb echo -n -
## echo -- is echoed
bb echo -- foo; bb echo -n -- foo; echo
## echo --help is echoed
bb echo --help; bb echo -n --help; echo
## echo option stops at first non-option
bb echo a -n b; bb echo -n a -n b; echo
## echo bad escapes
bb echo -e '\q \x \xzz \x4 \x41g \8 \09 \0 \00 \000 \0000 \1234' | od -c
## echo trailing backslash
bb echo -e 'abc\'; bb echo -e '\'
## echo hex escapes
bb echo -e '\x41\x4a\xFF\x1' | od -An -tx1
## echo octal edge cases
bb echo -e '\0\01\012\0123\377\400' | od -An -tx1
## echo empty argument
bb echo "" "" ; bb echo -n ""; echo "|"
## echo many args and spaces
bb echo "  a  " b "  c"
## echo to closed stdout
bb echo hi >&-; echo "rc=$?"
## echo to /dev/full
bb echo hi > /dev/full; echo "rc=$?"
## echo to closed pipe
(trap '' PIPE; sleep 0.3; bb echo hi; echo "rc=$?" >&2) | true
## echo -e octal \1 \12
bb echo -e 'a\1b\12c' | od -c
## echo -e backslash-newline passes
bb echo -e 'a\
b'
## echo large
bb echo $(seq 1 20000) | md5sum
