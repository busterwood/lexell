## taskset -p self
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset -p $$ | sed "s/$$/PID/"
## taskset -pc self
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset -pc $$ | sed "s/$$/PID/"
## taskset -p child
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -p $! | sed "s/$!/PID/"; wait
## taskset -c command
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset -c 0 sh -c 'bb() { :; }; cat /proc/self/status | grep Cpus_allowed_list'
## taskset mask command
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset 1 sh -c 'grep Cpus_allowed: /proc/self/status | tr -d "\t"'
## taskset 0x mask command
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset 0x3 sh -c 'grep Cpus_allowed_list /proc/self/status'
## taskset set child mask
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -p 1 $! | sed "s/$!/PID/"; wait
## taskset set child list
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -pc 0,2 $! | sed "s/$!/PID/"; wait
## taskset list range
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -pc 0-3 $! | sed "s/$!/PID/"; wait
## taskset list stride
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -pc 0-7:2 $! | sed "s/$!/PID/"; wait
## taskset list mixed
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -pc 1,3,5-7 $! | sed "s/$!/PID/"; wait
## taskset list with big index ignored
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -pc 0,1000 $! | sed "s/$!/PID/"; wait
## taskset long hex mask
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -p 1fff0000000000000000000000ff $! | sed "s/$!/PID/"; wait
## taskset upper hex
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -p 0XFF $! | sed "s/$!/PID/"; wait
## taskset bad hex
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -p xyz $! 2>&1 | n; echo "rc=${PIPESTATUS[0]}"; wait
## taskset bad list
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -pc 1-x $! 2>&1 | n; echo "rc=${PIPESTATUS[0]}"; wait
## taskset list reversed range
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -pc 5-1 $! 2>&1 | n; echo "rc=${PIPESTATUS[0]}"; wait
## taskset list zero stride
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -pc 0-3:0 $! 2>&1 | n; echo "rc=${PIPESTATUS[0]}"; wait
## taskset list empty element
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -pc 1,,2 $! 2>&1 | n; echo "rc=${PIPESTATUS[0]}"; wait
## taskset list trailing comma
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -pc 1, $! 2>&1 | n; echo "rc=${PIPESTATUS[0]}"; wait
## taskset list leading space
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -pc ' 1' $! 2>&1 | n; echo "rc=${PIPESTATUS[0]}"; wait
## taskset list huge
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -pc 99999999999 $! 2>&1 | n; echo "rc=${PIPESTATUS[0]}"; wait
## taskset empty mask
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -p 0 $! 2>&1 | n; echo "rc=${PIPESTATUS[0]}"; wait
## taskset cpu not present
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -pc 100 $! 2>&1 | n; echo "rc=${PIPESTATUS[0]}"; wait
## taskset -a all threads
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -ap $! | sed "s/$!/PID/g"; wait
## taskset -apc all threads set
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -apc 0,1 $! | sed "s/$!/PID/g"; wait
## taskset -a missing task dir
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset -ap 99999999; echo "rc=$?"
## taskset -p bad pid
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset -p abc; echo "rc=$?"
## taskset -p zero pid
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset -p 0; echo "rc=$?"
## taskset -p negative pid
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset -p -- -1; echo "rc=$?"
## taskset -p nonexistent pid
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset -p 99999999; echo "rc=$?"
## taskset -p nonexistent pid with mask
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset -p 1 99999999; echo "rc=$?"
## taskset no arguments
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset; echo "rc=$?"
## taskset mask only
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset 1; echo "rc=$?"
## taskset program not found
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset 1 /nonexistent/prog; echo "rc=$?"
## taskset bad option
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset -z 1 echo; echo "rc=$?"
## taskset --help
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset --help; echo "rc=$?"
## taskset options after the mask belong to the program
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset 1 echo -p
## taskset -pa extra args ignored
n() { sed -E "s/pid [0-9]+/pid N/g"; }
sleep 1 & bb taskset -p 1 $! extra | sed "s/$!/PID/g"; wait
## taskset -c command bad list
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset -c x echo; echo "rc=$?"
## taskset command bad mask
n() { sed -E "s/pid [0-9]+/pid N/g"; }
bb taskset zz echo; echo "rc=$?"
