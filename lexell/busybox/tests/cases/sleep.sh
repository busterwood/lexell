## sleep zero
bb sleep 0; echo "rc=$?"
## sleep a fraction
s=$(date +%s%N); bb sleep 0.2; e=$(date +%s%N); [ $((e-s)) -ge 190000000 ] && [ $((e-s)) -lt 1500000000 ] && echo ok
## sleep with suffix s
s=$(date +%s%N); bb sleep 0.1s; e=$(date +%s%N); [ $((e-s)) -ge 90000000 ] && [ $((e-s)) -lt 1500000000 ] && echo ok
## sleep fractional minutes is not tried long: zero fraction
bb sleep 0m; bb sleep 0.0h; bb sleep 0d; echo "rc=$?"
## sleep sums its arguments
s=$(date +%s%N); bb sleep 0.1 0.1 0.1; e=$(date +%s%N); [ $((e-s)) -ge 290000000 ] && [ $((e-s)) -lt 1500000000 ] && echo ok
## sleep with -- first
bb sleep -- 0; echo "rc=$?"
## sleep with -- only
bb sleep --; echo "rc=$?"
## sleep no arguments
bb sleep; echo "rc=$?"
## sleep bad suffix
bb sleep 1x; echo "rc=$?"
## sleep bad number
bb sleep abc; echo "rc=$?"
## sleep negative
bb sleep -1; echo "rc=$?"
## sleep empty
bb sleep ''; echo "rc=$?"
## sleep plus sign
bb sleep +0; echo "rc=$?"
## sleep two dots
bb sleep 1.2.3; echo "rc=$?"
## sleep lone dot
bb sleep .; echo "rc=$?"
## sleep dot with bad suffix
bb sleep 0.5x; echo "rc=$?"
## sleep dot suffix only
bb sleep 0.m; bb sleep .0s; echo "rc=$?"
## sleep exponent not accepted
bb sleep 1e1; echo "rc=$?"
## sleep hex not accepted
bb sleep 0x1; echo "rc=$?"
## sleep bad second argument
bb sleep 0 x; echo "rc=$?"
## sleep a later usage error after valid arguments
bb sleep 0 1.2.3; echo "rc=$?"
## sleep too large
bb sleep 99999999999999999999999; echo "rc=$?"
## sleep --help
bb sleep --help; echo "rc=$?"
## sleep option-like argument
bb sleep -x; echo "rc=$?"
## sleep killed by a signal
bb sleep 30 & p=$!; sleep 0.3; kill -TERM $p; wait $p; echo "rc=$?"
## sleep infinity killed
bb sleep inf & p=$!; sleep 0.3; kill -TERM $p; wait $p; echo "rc=$?"
## sleep Infinity upper case killed
bb sleep INFINITY & p=$!; sleep 0.3; kill -TERM $p; wait $p; echo "rc=$?"
## sleep infxyz is infinity too
bb sleep infxyz & p=$!; sleep 0.3; kill -TERM $p; wait $p; echo "rc=$?"
## sleep ignores sigint when asked to
(trap '' INT; bb sleep 0.2; echo "done rc=$?")
## sleep interrupted by a handled signal does not resume
(trap 'echo got' USR1; bb sleep 5 & p=$!; sleep 0.3; kill -USR1 $p; wait $p; echo "rc=$?") 2>&1 | head -3
## sleep more than a day suffix
bb sleep 0d 0h 0m 0s; echo "rc=$?"
