## chrt -m
bb chrt -m; echo "rc=$?"
## chrt -p self
bb chrt -p $$ | sed "s/$$/PID/"
## chrt -p zero is self
bb chrt -p 0 | sed "s/pid [0-9]*/pid N/"
## chrt -p child
sleep 1 & bb chrt -p $! | sed "s/$!/PID/g"; wait
## chrt other policy on child
sleep 1 & bb chrt -o -p 0 $! | sed "s/$!/PID/g"; wait
## chrt batch policy on child
sleep 1 & bb chrt -b -p 0 $! | sed "s/$!/PID/g"; wait
## chrt idle policy on child
sleep 1 & bb chrt -i -p 0 $! | sed "s/$!/PID/g"; wait
## chrt batch with reset-on-fork
sleep 1 & bb chrt -b -R -p 0 $! | sed "s/$!/PID/g"; wait
## chrt run with other policy
bb chrt -o 0 echo ran
## chrt run batch
bb chrt -b 0 echo ran
## chrt run idle
bb chrt -i 0 echo ran
## chrt rt policy needs privileges
bb chrt -f 10 echo ran; echo "rc=$?"
## chrt rr needs privileges
bb chrt 10 echo ran; echo "rc=$?"
## chrt -r explicit
bb chrt -r 10 echo ran; echo "rc=$?"
## chrt fifo as root [root]
bb chrt -f 10 echo ran; echo "rc=$?"
## chrt rr set on child [root]
sleep 1 & bb chrt -r -p 10 $! 2>&1 | sed "s/$!/PID/g"; wait
## chrt priority out of range
bb chrt -f 100 echo ran; echo "rc=$?"
## chrt priority out of range other
bb chrt -o 1 echo ran; echo "rc=$?"
## chrt priority not a number
bb chrt -f x echo ran; echo "rc=$?"
## chrt priority too big
bb chrt -f 4294967296 echo ran; echo "rc=$?"
## chrt priority negative
bb chrt -f -1 echo ran; echo "rc=$?"
## chrt priority hex
bb chrt -o 0x0 echo ran
## chrt conflicting policies
bb chrt -f -r 1 echo; echo "rc=$?"
## chrt no arguments
bb chrt; echo "rc=$?"
## chrt only priority
bb chrt -f 1; echo "rc=$?"
## chrt -p without pid
bb chrt -p; echo "rc=$?"
## chrt -p bad pid
bb chrt -p abc; echo "rc=$?"
## chrt -p nonexistent pid
bb chrt -p 99999999; echo "rc=$?"
## chrt -p set nonexistent pid
bb chrt -o -p 0 99999999; echo "rc=$?"
## chrt program not found
bb chrt -o 0 /nonexistent/prog; echo "rc=$?"
## chrt bad option
bb chrt -z 1 echo; echo "rc=$?"
## chrt --help
bb chrt --help; echo "rc=$?"
## chrt options after program belong to the program
bb chrt -o 0 echo -f -p
## chrt -p with extra arguments ignored
sleep 1 & bb chrt -p $! extra | sed "s/$!/PID/g"; wait
## chrt -p priority for init (permission)
bb chrt -o -p 0 1; echo "rc=$?"
