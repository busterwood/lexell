## usleep zero
bb usleep 0; echo "rc=$?"
## usleep short
s=$(date +%s%N); bb usleep 200000; e=$(date +%s%N); [ $((e-s)) -ge 190000000 ] && [ $((e-s)) -lt 1500000000 ] && echo ok
## usleep one second
s=$(date +%s%N); bb usleep 1000000; e=$(date +%s%N); [ $((e-s)) -ge 990000000 ] && [ $((e-s)) -lt 2500000000 ] && echo ok
## usleep no arguments
bb usleep; echo "rc=$?"
## usleep bad number
bb usleep abc; echo "rc=$?"
## usleep negative
bb usleep -1; echo "rc=$?"
## usleep too large
bb usleep 4294967296; echo "rc=$?"
## usleep fraction
bb usleep 1.5; echo "rc=$?"
## usleep suffix
bb usleep 1s; echo "rc=$?"
## usleep extra arguments ignored
bb usleep 0 abc; echo "rc=$?"
## usleep --help
bb usleep --help; echo "rc=$?"
## usleep option
bb usleep -x; echo "rc=$?"
## usleep empty
bb usleep ''; echo "rc=$?"
## usleep leading blanks and plus
bb usleep ' 5'; bb usleep +5; echo "rc=$?"
## usleep killed
bb usleep 30000000 & p=$!; sleep 0.3; kill -TERM $p; wait $p; echo "rc=$?"
