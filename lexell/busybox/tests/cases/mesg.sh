## mesg not a tty
bb mesg </dev/null; echo "rc=$?"
## mesg y not a tty
bb mesg y </dev/null; echo "rc=$?"
## mesg bad argument
bb mesg x; echo "rc=$?"
## mesg too many arguments
bb mesg y n; echo "rc=$?"
## mesg empty argument
bb mesg ''; echo "rc=$?"
## mesg yes is not y
bb mesg yes; echo "rc=$?"
## mesg --help
bb mesg --help; echo "rc=$?"
