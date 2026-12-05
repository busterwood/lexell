## ionice shows own
bb ionice
## ionice -p self
bb ionice -p $$
## ionice operand pid
bb ionice $$
## ionice -c 3 runs program
bb ionice -c 3 sh -c 'bb() { :; }; cat /proc/self/stat >/dev/null; echo ran'
## ionice -c 2 -n 4 then query via -p of child
bb ionice -c 2 -n 4 sleep 1 & sleep 0.3; bb ionice -p $!; wait
## ionice -c 3 child class
bb ionice -c 3 sleep 1 & sleep 0.3; bb ionice -p $!; wait
## ionice -c 2 -n 0
bb ionice -c 2 -n 0 sleep 1 & sleep 0.3; bb ionice -p $!; wait
## ionice -c 2 -n 7
bb ionice -c 2 -n 7 sleep 1 & sleep 0.3; bb ionice -p $!; wait
## ionice -c 0 
bb ionice -c 0 sleep 1 & sleep 0.3; bb ionice -p $!; wait
## ionice -n only
bb ionice -n 5 sleep 1 & sleep 0.3; bb ionice -p $!; wait
## ionice -c 1 needs privileges
bb ionice -c 1 echo hi; echo "rc=$?"
## ionice -c 1 -t ignores failure
bb ionice -t -c 1 echo hi; echo "rc=$?"
## ionice bad class
bb ionice -c 4 echo hi; echo "rc=$?"
## ionice bad priority
bb ionice -n 8 echo hi; echo "rc=$?"
## ionice -n negative
bb ionice -n -1 echo hi; echo "rc=$?"
## ionice bad -p
bb ionice -p x; echo "rc=$?"
## ionice nonexistent pid
bb ionice -p 99999999; echo "rc=$?"
## ionice program not found
bb ionice -c 2 /nonexistent/prog; echo "rc=$?"
## ionice no program with -c
bb ionice -c 2; echo "rc=$?"
## ionice -p with -c sets for pid
sleep 1 & p=$!; bb ionice -c 3 -p $p; bb ionice -p $p; wait
## ionice bad option
bb ionice -x; echo "rc=$?"
## ionice options after program are program's
bb ionice -c 2 echo -c 3
## ionice -c non numeric
bb ionice -c x echo; echo "rc=$?"
