## lsusb default
bb lsusb | sort; echo "rc=$?"
## lsusb options are not parsed
bb lsusb -v | sort
## lsusb extra operands
bb lsusb foo bar | sort | head -2
## lsusb line shape
bb lsusb | sed -E 's/^Bus [0-9]+ Device [0-9]+: ID [0-9a-f]{4}:[0-9a-f]{4} .*$/DEV/' | sort | uniq -c | sed -E 's/[0-9]+/N/'
## lsusb root hubs count
bb lsusb | grep -c 'ID 1d6b:' | sed -E 's/^[1-9][0-9]*$/some/'
## lsusb --help is a plain operand
bb lsusb --help | sort | head -2; echo "rc=$?"
## lsusb bus numbers are zero padded
bb lsusb | grep -vc '^Bus [0-9]\{3\} Device [0-9]\{3\}: ID '
## lsusb through a closed pipe
bb lsusb | head -1 | wc -l
