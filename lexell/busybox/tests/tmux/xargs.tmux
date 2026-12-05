## xargs -p asks for each command
run printf 'a b c\n' | bb xargs -p -n1 echo
sleep 0.3
snap
type y
keys Enter
sleep 0.3
snap
type n
keys Enter
sleep 0.3
snap
type Yes
keys Enter
wait
## xargs -p answers: blank first, then y
run printf 'a b\n' | bb xargs -p -n1 echo
sleep 0.3
keys Space
type yes
keys Enter
sleep 0.3
snap
keys Enter
wait
## xargs -p declining everything
run printf 'a b\n' | bb xargs -p echo
sleep 0.3
type no
keys Enter
wait
## xargs -o gives the command the terminal as stdin
run printf 'a\n' | bb xargs -o sh -c 'read x; echo "typed: $x"'
sleep 0.3
type hello
keys Enter
wait
## xargs -t shows the command on the terminal
run printf 'a b\n' | bb xargs -t -n1 echo
wait
## xargs -p with -t both echo
run printf 'a\n' | bb xargs -pt echo hi
sleep 0.3
type y
keys Enter
wait
