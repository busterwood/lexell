## dmesg unprivileged
bb dmesg; echo "rc=$?"
## dmesg raw unprivileged
bb dmesg -r; echo "rc=$?"
## dmesg clear unprivileged
bb dmesg -c; echo "rc=$?"
## dmesg size unprivileged
bb dmesg -s 100; echo "rc=$?"
## dmesg size too small unprivileged
bb dmesg -s 1; echo "rc=$?"
## dmesg size huge unprivileged
bb dmesg -s 99999999999; echo "rc=$?"
## dmesg level unprivileged
bb dmesg -n 3; echo "rc=$?"
## dmesg level not a number
bb dmesg -n x; echo "rc=$?"
## dmesg size not a number
bb dmesg -s x; echo "rc=$?"
## dmesg level and size
bb dmesg -n 4 -s 100; echo "rc=$?"
## dmesg bad option
bb dmesg -z; echo "rc=$?"
## dmesg extra operand
bb dmesg extra; echo "rc=$?"
## dmesg --help
bb dmesg --help; echo "rc=$?"
## dmesg as root pretty has no level prefixes [root]
bb dmesg | grep -c '^<[0-9]*>'; echo "rc=$?"
## dmesg as root raw has level prefixes [root]
bb dmesg -r | grep -c '^<[0-9]*>' | sed 's/^[1-9][0-9]*$/some/'; echo "rc=$?"
## dmesg as root line counts agree [root]
a=$(bb dmesg | wc -l); b=$(bb dmesg -r | wc -l); [ "$a" = "$b" ] && echo same
## dmesg as root small buffer [root]
bb dmesg -s 16384 | wc -l | sed 's/^[1-9][0-9]*$/some/'
## dmesg as root set console level back [root]
bb dmesg -n 7; echo "rc=$?"
