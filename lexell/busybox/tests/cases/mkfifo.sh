## mkfifo creates a fifo
bb mkfifo p; ls -l p | cut -c1-10
## mkfifo several
bb mkfifo a b c; ls -l | cut -c1-1 | sort | uniq -c
## mkfifo -m
bb mkfifo -m 600 p; ls -l p | cut -c1-10
## mkfifo -m symbolic
bb mkfifo -m u=rw,g=r,o= p; ls -l p | cut -c1-10
## mkfifo -m with umask applies exactly
umask 077; bb mkfifo -m 666 p; ls -l p | cut -c1-10
## mkfifo umask without -m
umask 077; bb mkfifo p; ls -l p | cut -c1-10
## mkfifo invalid mode
bb mkfifo -m 9z p; echo "rc=$?"; ls
## mkfifo existing
touch f; bb mkfifo f; echo "rc=$?"
## mkfifo continues after error
touch f; bb mkfifo f g; echo "rc=$?"; ls
## mkfifo no operands
bb mkfifo; echo "rc=$?"
## mkfifo bad option
bb mkfifo -x p; echo "rc=$?"
## mkfifo missing directory
bb mkfifo nodir/p; echo "rc=$?"
## mkfifo works as a pipe
bb mkfifo p; (echo hello > p &) ; cat p
## mkfifo empty name
bb mkfifo ""; echo "rc=$?"
## mkfifo -m without argument
bb mkfifo -m; echo "rc=$?"
## mkfifo -- dash name
bb mkfifo -- -p; ls
