## env runs a command that reads the terminal
run bb env A=1 sh -c 'read x; echo "A=$A x=$x"'
type hello
keys Enter
wait
snap
## env command interrupted by C-c
run bb env sleep 30; echo "rc=$?"
sleep 0.5
keys C-c
wait
snap
## env on a terminal
run bb env -i A=1 B=2; echo "rc=$?"
wait
snap
