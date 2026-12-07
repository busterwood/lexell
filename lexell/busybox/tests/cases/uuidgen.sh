## uuidgen format
bb uuidgen | grep -cE '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
## uuidgen -r
bb uuidgen -r | grep -cE '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
## uuidgen is different each time
a=$(bb uuidgen); b=$(bb uuidgen); [ "$a" != "$b" ] && echo different
## uuidgen length
bb uuidgen | wc -c
## uuidgen with an operand
bb uuidgen x; echo "rc=$?"
## uuidgen bad option
bb uuidgen -x; echo "rc=$?"
## uuidgen --random
bb uuidgen --random | wc -c
## uuidgen --help
bb uuidgen --help; echo "rc=$?"
