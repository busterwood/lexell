## cttyhack no arguments prints the console or fails
bb cttyhack; echo "rc=$?"
## cttyhack no arguments without a controlling terminal
setsid -w "$BB_LINKS/cttyhack" </dev/null 2>&1; echo "rc=$?"
## cttyhack runs a program
bb cttyhack echo hello world; echo "rc=$?"
## cttyhack passes the exit status
bb cttyhack sh -c 'exit 7'; echo "rc=$?"
## cttyhack program not found
bb cttyhack /nonexistent/prog; echo "rc=$?"
bb cttyhack nosuchprog-xyz; echo "rc=$?"
## cttyhack program not executable
: > nx; bb cttyhack ./nx; echo "rc=$?"
## cttyhack in a new session without a terminal
setsid -w "$BB_LINKS/cttyhack" echo in session </dev/null 2>&1; echo "rc=$?"
## cttyhack keeps the working directory and environment
mkdir sub; cd sub; V=kept bb cttyhack sh -c 'echo "$V"; pwd | sed "s#.*/##"'
## cttyhack with options-like arguments
bb cttyhack echo -n x; echo; bb cttyhack echo -- y
## cttyhack in a pipeline
bb cttyhack echo piped | cat
## cttyhack with the active console from sysfs
cat /sys/class/tty/console/active >/dev/null 2>&1; setsid -w "$BB_LINKS/cttyhack" </dev/null 2>&1 | head -2; echo "rc=$?"
