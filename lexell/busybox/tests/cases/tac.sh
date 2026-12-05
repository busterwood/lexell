## tac reverses lines
printf '1\n2\n3\n' > f; bb tac f
## tac stdin
printf '1\n2\n3\n' | bb tac; printf '1\n2\n3\n' | bb tac -
## tac no final newline
printf '1\n2\n3' > f; bb tac f | od -c
## tac several files last first
printf '1\n2\n' > a; printf '3\n4\n' > b; bb tac a b
## tac files without final newline
printf '1\n2' > a; printf '3\n4' > b; bb tac a b | od -c
## tac empty file
: > f; bb tac f; echo "rc=$?"
## tac empty lines
printf '\n\n1\n\n' | bb tac | od -c
## tac single line
printf 'x\n' | bb tac; printf 'x' | bb tac | od -c
## tac missing file
printf '1\n' > a; bb tac nofile a; echo "rc=$?"; bb tac a nofile; echo "rc=$?"
## tac directory
mkdir d; printf '1\n' > a; bb tac d a; echo "rc=$?"
## tac bad option
bb tac -x; echo "rc=$?"
## tac --help
bb tac --help; echo "rc=$?"
## tac -- operand
printf '1\n2\n' > ./-s; bb tac -- -s
## tac binary and NUL
printf 'a\000b\n\000\nc' | bb tac | od -c
## tac CRLF
printf 'a\r\nb\r\n' | bb tac | od -c
## tac long line
printf '%0100000d\n2\n' 1 | bb tac | wc -c
## tac large input
seq 1 200000 | bb tac | md5sum
## tac to /dev/full
printf '1\n' > a; bb tac a > /dev/full; echo "rc=$?"
## tac dash twice
printf '1\n2\n' | bb tac - -
