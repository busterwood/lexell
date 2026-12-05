## hostid prints eight hex digits
bb hostid | grep -Eq '^[0-9a-f]{8}$' && echo ok
## hostid matches the system tool
[ "$(bb hostid)" = "$(hostid)" ] && echo same
## hostid with an argument
bb hostid x; echo "rc=$?"
## hostid with an option
bb hostid -x; echo "rc=$?"
## hostid --help
bb hostid --help; echo "rc=$?"
## hostid to /dev/full
bb hostid > /dev/full; echo "rc=$?"
## hostid value
bb hostid | od -c | head -2
