## adjtimex prints the timex fields [root]
# the values move between the two runs; compare the shape (numbers masked)
bb adjtimex | sed -E 's/-?[0-9]+/N/g'; echo "rc=$?"
## adjtimex -q prints nothing [root]
bb adjtimex -q; echo "rc=$?"
## adjtimex status names [root]
bb adjtimex | grep -E 'status:|return value:' | sed -E 's/[0-9]+/N/g'
## adjtimex -o without a value [root]
bb adjtimex -o; echo "rc=$?"
## adjtimex -o is EPERM in a user namespace [root]
bb adjtimex -o 100; echo "rc=$?"
## adjtimex -f is EPERM [root]
bb adjtimex -f 65536; echo "rc=$?"
## adjtimex -p is EPERM [root]
bb adjtimex -p 7; echo "rc=$?"
## adjtimex -t is EPERM [root]
bb adjtimex -t 10000; echo "rc=$?"
## adjtimex -q with a write is still EPERM [root]
bb adjtimex -q -o 100; echo "rc=$?"
## adjtimex -o -1 takes the negative value [root]
bb adjtimex -o -1; echo "rc=$?"
## adjtimex -o with a bad number [root]
bb adjtimex -o xx; echo "rc=$?"
## adjtimex -f with a bad number [root]
bb adjtimex -f 12x; echo "rc=$?"
## adjtimex -t with a bad number [root]
bb adjtimex -t 1.5; echo "rc=$?"
## adjtimex rejects operands [root]
bb adjtimex foo; echo "rc=$?"
## adjtimex rejects an unknown option [root]
bb adjtimex -z; echo "rc=$?"
## adjtimex --help [root]
bb adjtimex --help; echo "rc=$?"
## adjtimex --help wins over a write [root]
bb adjtimex --help -o 1; echo "rc=$?"
