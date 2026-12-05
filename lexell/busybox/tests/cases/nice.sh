## nice with no arguments prints the niceness
bb nice
## nice default adjustment is 10
"$BB_LINKS/nice" "$BB_LINKS/nice"
## nice -n 5
"$BB_LINKS/nice" -n 5 "$BB_LINKS/nice"
## nice -n5 attached
"$BB_LINKS/nice" -n5 "$BB_LINKS/nice"
## nice -5 is -n 5
"$BB_LINKS/nice" -5 "$BB_LINKS/nice"
## nice -n 0
"$BB_LINKS/nice" -n 0 "$BB_LINKS/nice"
## nice nested adds up
"$BB_LINKS/nice" -n 3 "$BB_LINKS/nice" -n 4 "$BB_LINKS/nice"
## nice negative needs privileges
"$BB_LINKS/nice" -n -5 "$BB_LINKS/nice"; echo "rc=$?"
## nice negative short form
"$BB_LINKS/nice" --5 "$BB_LINKS/nice"; echo "rc=$?"
## nice -n -0 is allowed
"$BB_LINKS/nice" -n -0 "$BB_LINKS/nice"; echo "rc=$?"
## nice to the maximum
"$BB_LINKS/nice" -n 19 "$BB_LINKS/nice"; "$BB_LINKS/nice" -n 100 "$BB_LINKS/nice"; echo "rc=$?"
## nice huge adjustments
"$BB_LINKS/nice" -n 1073741823 "$BB_LINKS/nice"; "$BB_LINKS/nice" -n 1073741824 true; echo "rc=$?"
## nice out of range
bb nice -n 1073741824 true; echo "rc=$?"; bb nice -n -1073741825 true; echo "rc=$?"
## nice number syntax errors
bb nice -n x true; echo "rc=$?"; bb nice -n 5x true; echo "rc=$?"; bb nice -n '' true; echo "rc=$?"; bb nice -n ' 5' true; echo "rc=$?"
## nice number over the int range
bb nice -n 2147483648 true; echo "rc=$?"; bb nice -n 4294967296 true; echo "rc=$?"; bb nice -n -2147483649 true; echo "rc=$?"; bb nice -n 99999999999999999999 true; echo "rc=$?"
## nice missing program
bb nice -n 5; echo "rc=$?"
## nice missing number
bb nice -n; echo "rc=$?"
## nice lone dash
bb nice -; echo "rc=$?"
## nice lone dash and program
bb nice - true; echo "rc=$?"
## nice program not found
bb nice -n 1 /nonexistent/prog; echo "rc=$?"
## nice program name not found
bb nice nonexistent-prog-xyz; echo "rc=$?"
## nice program is a directory
bb nice /; echo "rc=$?"
## nice program not executable
: > f; chmod 644 f; bb nice ./f; echo "rc=$?"
## nice passes arguments
bb nice sh -c 'echo "$1 $2"' sh a b
## nice program exit status
bb nice sh -c 'exit 5'; echo "rc=$?"
## nice a program starting with a dash needs --
bb nice -- true; echo "rc=$?"
## nice option after the program is the program's
bb nice sh -c 'echo "$1"' sh -n
## nice -n with a plus sign
bb nice -n +3 true; echo "rc=$?"
## nice bad option shape
bb nice -x true; echo "rc=$?"; bb nice -nx true; echo "rc=$?"
## nice --help
bb nice --help; echo "rc=$?"
## nice no arguments to /dev/full
bb nice > /dev/full; echo "rc=$?"
## nice program with a long argument list
bb nice sh -c 'echo $#' sh $(seq 1 1000)
## nice keeps the environment
A=1 bb nice sh -c 'echo "$A"'
## nice keeps stdin
echo hello | bb nice cat
## nice setpriority failure names the priority
bb nice -n -10 true; echo "rc=$?"
