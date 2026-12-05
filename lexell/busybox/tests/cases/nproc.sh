## nproc prints a number
bb nproc | grep -Eq '^[1-9][0-9]*$' && echo ok
## nproc equals the system tool
[ "$(bb nproc)" = "$(nproc)" ] && echo same
## nproc --all equals the system tool
[ "$(bb nproc --all)" = "$(nproc --all)" ] && echo same
## nproc --ignore
a=$(bb nproc); b=$(bb nproc --ignore=1); [ "$b" = "$((a>1?a-1:1))" ] && echo ok
## nproc --ignore separate argument
a=$(bb nproc); b=$(bb nproc --ignore 1); [ "$b" = "$((a>1?a-1:1))" ] && echo ok
## nproc --ignore more than there are
bb nproc --ignore=100000
## nproc --ignore zero
[ "$(bb nproc --ignore=0)" = "$(bb nproc)" ] && echo ok
## nproc --ignore negative
a=$(bb nproc); [ "$(bb nproc --ignore=-1)" = "$((a+1))" ] && echo ok
## nproc --ignore bad number
bb nproc --ignore=x; echo "rc=$?"
## nproc --ignore missing argument
bb nproc --ignore; echo "rc=$?"
## nproc --all and --ignore
a=$(bb nproc --all); b=$(bb nproc --all --ignore=1); [ "$b" = "$((a>1?a-1:1))" ] && echo ok
## nproc bad option
bb nproc -x; echo "rc=$?"
## nproc with an operand
bb nproc x; echo "rc=$?"
## nproc --help
bb nproc --help; echo "rc=$?"
## nproc restricted to one cpu
taskset -c 0 "$BB_LINKS/nproc"; taskset -c 0 "$BB_LINKS/nproc" --all | grep -Eq '^[0-9]+$' && echo ok
## nproc restricted to two cpus
c=$(nproc --all); [ "$c" -ge 2 ] && taskset -c 0,1 "$BB_LINKS/nproc" || echo 2
## nproc ignore with a restricted set
taskset -c 0 "$BB_LINKS/nproc" --ignore=5
## nproc long option prefix
bb nproc --al | grep -Eq '^[0-9]+$' && echo ok; bb nproc --ig=1 | grep -Eq '^[0-9]+$' && echo ok
## nproc to /dev/full
bb nproc > /dev/full; echo "rc=$?"
## nproc ignore with a large number
bb nproc --ignore=2147483647; echo "rc=$?"; bb nproc --ignore=2147483648; echo "rc=$?"
