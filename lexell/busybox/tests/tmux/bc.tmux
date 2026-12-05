## bc interactive shows banner and evaluates
run bb bc; echo "rc=$?"
sleep 0.4
snap
type 1+2
keys Enter
sleep 0.2
snap
keys C-d
wait
snap
## bc interactive quiet
run bb bc -q; echo "rc=$?"
sleep 0.4
type 2^10
keys Enter
sleep 0.2
snap
type quit
keys Enter
wait
snap
## bc interactive continues after an error
run bb bc -q; echo "rc=$?"
sleep 0.4
type 1/0
keys Enter
sleep 0.2
type 5*5
keys Enter
sleep 0.2
snap
type 1 +
keys Enter
sleep 0.2
type a=3
keys Enter
type a*a
keys Enter
sleep 0.2
snap
keys C-d
wait
## bc interactive syntax error then recover
run bb bc -q; echo "rc=$?"
sleep 0.4
type (((
keys Enter
sleep 0.2
type 7
keys Enter
sleep 0.2
snap
keys C-d
wait
## bc interactive line editing
run bb bc -q; echo "rc=$?"
sleep 0.4
type 12+3
keys Left Left BSpace
type 9
keys Enter
sleep 0.2
snap
keys C-d
wait
## bc interactive history
run bb bc -q; echo "rc=$?"
sleep 0.4
type 6*7
keys Enter
sleep 0.2
keys Up
sleep 0.2
snap
keys Enter
sleep 0.2
snap
keys C-d
wait
## bc interactive function definition over lines
run bb bc -q; echo "rc=$?"
sleep 0.4
type define f(x) {
keys Enter
type return x*2
keys Enter
type }
keys Enter
sleep 0.2
type f(21)
keys Enter
sleep 0.2
snap
keys C-d
wait
## bc interactive state kept across errors
run bb bc -q; echo "rc=$?"
sleep 0.4
type x=5
keys Enter
type x/0
keys Enter
sleep 0.2
type x
keys Enter
sleep 0.2
snap
keys C-d
wait
## bc interactive read
run bb bc -q; echo "rc=$?"
sleep 0.4
type read()+1
keys Enter
sleep 0.2
type 41
keys Enter
sleep 0.2
snap
keys C-d
wait
## bc interactive halt
run bb bc -q; echo "rc=$?"
sleep 0.4
type halt
keys Enter
wait
snap
## bc interactive ctrl-c at the prompt
run bb bc -q; echo "rc=$?"
sleep 0.4
type 1+1
keys Enter
sleep 0.2
keys C-c
sleep 0.5
snap
## bc interactive wrapped number
run bb bc -q; echo "rc=$?"
sleep 0.4
type 2^300
keys Enter
sleep 0.2
snap
keys C-d
wait
## bc interactive file then prompt
$ printf 'x=10\n' > a.bc
run bb bc -q a.bc; echo "rc=$?"
sleep 0.4
type x*x
keys Enter
sleep 0.2
snap
keys C-d
wait
## bc interactive error in file then prompt
$ printf '1/0\n' > a.bc
run bb bc -q a.bc; echo "rc=$?"
sleep 0.4
type 3
keys Enter
sleep 0.2
snap
keys C-d
wait
snap
## bc interactive illegal character
run bb bc -q; echo "rc=$?"
sleep 0.4
type a
keys C-v C-a
type b
keys Enter
sleep 0.2
type 4
keys Enter
sleep 0.2
snap
keys C-d
wait
## bc interactive history up down and ctrl-p ctrl-n
run bb bc -q; echo "rc=$?"
sleep 0.4
type 1+1
keys Enter
type 2+2
keys Enter
type 3+3
keys Enter
sleep 0.2
keys Up Up
sleep 0.2
snap
keys Down
sleep 0.2
snap
keys C-p C-p C-p
snap
keys C-n C-n C-n C-n
snap
keys C-d
wait
## bc interactive history edit then enter
run bb bc -q; echo "rc=$?"
sleep 0.4
type 10*10
keys Enter
sleep 0.2
keys Up BSpace BSpace
type 5
keys Enter
sleep 0.2
snap
keys Up
sleep 0.2
snap
keys C-d
wait
## bc interactive reverse search
run bb bc -q; echo "rc=$?"
sleep 0.4
type 111*2
keys Enter
type 222*2
keys Enter
type 333*2
keys Enter
sleep 0.2
keys C-r
type 22
sleep 0.2
snap
keys C-r
sleep 0.2
snap
keys Enter
sleep 0.2
snap
keys C-d
wait
## bc interactive reverse search without match
run bb bc -q; echo "rc=$?"
sleep 0.4
type 5
keys Enter
sleep 0.2
keys C-r
type zz
sleep 0.2
snap
keys C-g
sleep 0.2
snap
keys C-d
wait
## bc interactive duplicate lines are remembered once
run bb bc -q; echo "rc=$?"
sleep 0.4
type 1
keys Enter
type 2
keys Enter
type 2
keys Enter
sleep 0.2
keys Up Up
sleep 0.2
snap
keys C-d
wait
## bc interactive other editing keys
run bb bc -q; echo "rc=$?"
sleep 0.4
type 12345
keys Home
type 9
keys End
keys C-a
keys C-k
type 77
keys C-b C-b
keys C-e
type +1
keys Enter
sleep 0.2
snap
keys C-d
wait
## bc ctrl-c interrupts a calculation and returns to the prompt
run bb bc -q; echo "rc=$?"
sleep 0.4
type while(1){}
keys Enter
sleep 0.5
keys C-c
sleep 0.3
type 6*7
keys Enter
sleep 0.2
snap
keys C-d
wait
snap
# Not tested: SIGINT sent to bc waiting at its prompt (not typed). The reference spins at 100% CPU
# without output from then on (read_line_input keeps failing); the port says "interrupted execution"
# at the next line.
## bc ctrl-c in a script given on the command line ends bc
$ printf 'print "start\\n"\nwhile(1){}\nprint "after\\n"\n' > s.bc
run bb bc -q s.bc; echo "rc=$?"
sleep 0.5
keys C-c
sleep 0.3
snap
keys C-d
wait
snap
## bc ctrl-c at the prompt ends bc as end of input
run bb bc -q; echo "rc=$?"
sleep 0.4
type 3+3
keys C-c
wait
snap
## bc SIGTERM kills it as in C
run bb bc -q; echo "rc=$?"
sleep 0.4
signal TERM bc
wait
snap
## bc SIGHUP kills it as in C
run { bb bc -q; } 2>/dev/null; echo "rc=$?"
sleep 0.4
signal HUP bc
wait
snap
