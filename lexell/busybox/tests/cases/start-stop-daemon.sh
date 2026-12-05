## ssd start a program
cp /bin/echo ./e; bb start-stop-daemon -S -x $PWD/e -- hello; echo "rc=$?"
## ssd start with startas
cp /bin/echo ./e; bb start-stop-daemon -S -x $PWD/e -a other -- hello; echo "rc=$?"
## ssd start with a program found in the path
cp /bin/echo ./e; bb start-stop-daemon -S -x $PWD/e -- via path; echo "rc=$?"
## ssd start with argv0 as the program
cp /bin/echo ./e; bb start-stop-daemon -S $PWD/e first second; echo "rc=$?"
## ssd start with startas only
cp /bin/echo ./e; bb start-stop-daemon -S -a $PWD/e -- from startas; echo "rc=$?"
## ssd start missing program
bb start-stop-daemon -S -x /nonexistent/prog; echo "rc=$?"
## ssd start with neither exec nor name
bb start-stop-daemon -S; echo "rc=$?"
## ssd neither start nor stop
cp /bin/echo ./e; bb start-stop-daemon -x $PWD/e; echo "rc=$?"
## ssd both start and stop
cp /bin/echo ./e; bb start-stop-daemon -S -K -x $PWD/e; echo "rc=$?"
## ssd stop without a selector
bb start-stop-daemon -K; echo "rc=$?"
## ssd make pidfile needs pidfile
cp /bin/echo ./e; bb start-stop-daemon -S -m -x $PWD/e; echo "rc=$?"
## ssd make pidfile
bb start-stop-daemon -S -m -p pf -x /bin/sh -- -c 'cat pf | sed s/[0-9]*/PID/'; echo "rc=$?"; rm -f pf
## ssd output redirect
bb start-stop-daemon -S -O out -x /bin/sh -- -c 'echo to out; echo err >&2'; cat out
## ssd output appends
cp /bin/echo ./e; echo old > out; bb start-stop-daemon -S -O out -x $PWD/e -- new; cat out | sed "s|$PWD|CASE|g"
## ssd output captures exec errors
bb start-stop-daemon -S -O out -x /nonexistent/prog; echo "rc=$?"; sed 's/^[^:]*: //' out
## ssd chdir
mkdir d; bb start-stop-daemon -S -d d -x /bin/pwd | sed "s|$PWD|CASE|"
## ssd chdir missing
bb start-stop-daemon -S -d nonexistent -x /bin/pwd; echo "rc=$?"
## ssd chuid numeric [root]
bb start-stop-daemon -S -c 0 -x /usr/bin/id; echo "rc=$?"
## ssd chuid unknown user [root]
bb start-stop-daemon -S -c nosuchuser99 -x /bin/true; echo "rc=$?"
## ssd nicelevel
bb start-stop-daemon -S -N 5 -x /usr/bin/nice; echo "rc=$?"
## ssd nicelevel negative needs privileges
bb start-stop-daemon -S -N -5 -x /usr/bin/nice; echo "rc=$?"
## ssd nicelevel bad
bb start-stop-daemon -S -N x -x /bin/true; echo "rc=$?"
## ssd background
bb start-stop-daemon -S -b -O out -x /bin/sh -- -c 'echo background'; sleep 0.5; cat out
## ssd background with a pidfile
bb start-stop-daemon -S -b -m -p pf -x /bin/sleep -- 3; sleep 0.3; test -s pf && echo pidfile; kill $(cat pf); rm -f pf
## ssd stop by pidfile
sleep 30 & echo $! > pf; bb start-stop-daemon -K -p pf | sed -E 's/[0-9]+/PID/'; echo "rc=$?"; { wait; } 2>/dev/null; rm -f pf
## ssd stop quiet
sleep 30 & echo $! > pf; bb start-stop-daemon -K -q -p pf; echo "rc=$?"; { wait; } 2>/dev/null; rm -f pf
## ssd stop with a signal
(sleep 30 & echo $! > pf); bb start-stop-daemon -K -s KILL -q -p pf; echo "rc=$?"; sleep 0.2; kill -0 $(cat pf) 2>/dev/null || echo gone; rm -f pf
## ssd stop with a numeric signal
(sleep 30 & echo $! > pf); bb start-stop-daemon -K -s 9 -q -p pf; echo "rc=$?"; sleep 0.2; kill -0 $(cat pf) 2>/dev/null || echo gone; rm -f pf
## ssd stop with a bad signal
bb start-stop-daemon -K -s NOSUCH -p pf; echo "rc=$?"; rm -f pf
## ssd stop test mode does not kill
sleep 30 & p=$!; echo $p > pf; bb start-stop-daemon -K -t -p pf | sed -E 's/[0-9]+/PID/'; kill -0 $p && echo alive; kill $p; rm -f pf
## ssd stop missing pidfile
bb start-stop-daemon -K -p nonexistent; echo "rc=$?"
## ssd stop missing pidfile quiet
bb start-stop-daemon -K -q -p nonexistent; echo "rc=$?"
## ssd stop oknodo
bb start-stop-daemon -K -o -p nonexistent; echo "rc=$?"
## ssd stop stale pidfile
echo 99999999 > pf; bb start-stop-daemon -K -p pf; echo "rc=$?"; rm -f pf
## ssd stop by unique name
cp /usr/bin/sleep ./uniqname; ./uniqname 30 & echo $! > pf; sleep 0.2; bb start-stop-daemon -K -n uniqname | sed -E 's/[0-9]+/PID/'; { wait; } 2>/dev/null; rm -f pf
## ssd stop by exec
cp /usr/bin/sleep ./uniqexec; ./uniqexec 30 & sleep 0.2; bb start-stop-daemon -K -x $PWD/uniqexec | sed -E 's|[^ ]*/uniqexec|CASE/uniqexec|;s/[0-9]+/PID/'; { wait; } 2>/dev/null
## ssd stop name not found
bb start-stop-daemon -K -n nosuchprocname; echo "rc=$?"
## ssd stop by user finds nothing for a bogus uid
bb start-stop-daemon -K -u 4000000 -t; echo "rc=$?"
## ssd stop unknown user
bb start-stop-daemon -K -u nosuchuser99; echo "rc=$?"
## ssd already running
cp /usr/bin/sleep ./uniqrun; ./uniqrun 30 & sleep 0.2; bb start-stop-daemon -S -n uniqrun -x $PWD/uniqrun -- 1 | sed "s|$PWD|CASE|"; echo "rc=$?"; kill %1; { wait; } 2>/dev/null
## ssd already running quiet
cp /usr/bin/sleep ./uniqrun; ./uniqrun 30 & sleep 0.2; bb start-stop-daemon -S -q -n uniqrun -x $PWD/uniqrun -- 1; echo "rc=$?"; kill %1; { wait; } 2>/dev/null
## ssd already running with oknodo
cp /usr/bin/sleep ./uniqrun; ./uniqrun 30 & sleep 0.2; bb start-stop-daemon -S -o -n uniqrun -x $PWD/uniqrun -- 1 | sed "s|$PWD|CASE|"; echo "rc=$?"; kill %1; { wait; } 2>/dev/null
## ssd long options
bb start-stop-daemon --start --quiet --exec /bin/echo -- long
## ssd long stop options
sleep 30 & echo $! > pf; bb start-stop-daemon --stop --quiet --pidfile pf; echo "rc=$?"; { wait; } 2>/dev/null; rm -f pf
## ssd retry is accepted and ignored
sleep 30 & echo $! > pf; bb start-stop-daemon -K -q -R 5 -p pf; echo "rc=$?"; { wait; } 2>/dev/null; rm -f pf
## ssd verbose is accepted
cp /bin/echo ./e; bb start-stop-daemon -S -v -x $PWD/e -- verbose | sed "s|$PWD|CASE|g"
## ssd bad option
bb start-stop-daemon -z; echo "rc=$?"
## ssd --help
bb start-stop-daemon --help; echo "rc=$?"

## ssd chuid user and group [root]
bb start-stop-daemon -S -c 0:0 -x /usr/bin/id; echo "rc=$?"
## ssd chuid group only [root]
bb start-stop-daemon -S -c :0 -x /usr/bin/id; echo "rc=$?"
## ssd chuid unknown group [root]
bb start-stop-daemon -S -c 0:nosuchgroup99 -x /bin/true; echo "rc=$?"
## ssd nicelevel negative as root [root]
bb start-stop-daemon -S -N -5 -x /usr/bin/nice; echo "rc=$?"
