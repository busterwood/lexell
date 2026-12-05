## dirname simple
bb dirname /usr/bin/foo
## dirname relative
bb dirname a/b; bb dirname a/b/c/; bb dirname a
## dirname root and slashes
bb dirname /; bb dirname //; bb dirname ///; bb dirname /a; bb dirname //a; bb dirname ///a; bb dirname a//b; bb dirname a//; bb dirname /a//; bb dirname /a//b///
## dirname empty
bb dirname ""
## dirname dot cases
bb dirname .; bb dirname ..; bb dirname ./a; bb dirname ../a
## dirname no arguments
bb dirname; echo "rc=$?"
## dirname too many arguments
bb dirname a b; echo "rc=$?"
## dirname -- operand
bb dirname -- /a/b; bb dirname -- -x/y; bb dirname -- ; echo "rc=$?"
## dirname dash option
bb dirname -x; echo "rc=$?"
## dirname with spaces and newline
bb dirname "a b/c d"; bb dirname "$(printf 'a\nb/c')"
## dirname long
p=$(printf 'dir/%.0s' $(seq 1 700)); bb dirname "${p}x"
## dirname to /dev/full
bb dirname /a/b > /dev/full; echo "rc=$?"
## dirname --help
bb dirname --help; echo "rc=$?"
