## hexedit shows the file and quits with ctrl-x
$ printf 'Hello, hexedit!\nsecond line of data\n' > f; cp f g
run bb hexedit f; echo "rc=$?"
sleep 0.5
snap
keys C-x
wait
snap
## hexedit edits a byte
$ printf 'Hello, hexedit!\nsecond line of data\n' > f
run bb hexedit f; echo "rc=$?"
sleep 0.5
type 4
type 1
type 4
type 2
snap
keys C-x
wait
$ od -c f | head -3
snap
## hexedit cursor keys
$ seq 1 100 > f
run bb hexedit f
sleep 0.5
keys Down Down Right Right Right
snap
keys Left Left Left Left
snap
keys Up
snap
keys C-x
wait
snap
## hexedit page down and up [size=80x10]
$ seq 1 400 > f
run bb hexedit f
sleep 0.5
keys PageDown
snap
keys PageDown
snap
keys PageUp
snap
keys C-x
wait
snap
## hexedit goto
$ seq 1 2000 > f
run bb hexedit f
sleep 0.5
keys Enter
sleep 0.2
type 0x400
keys Enter
sleep 0.3
snap
keys C-x
wait
snap
## hexedit goto cancelled with ctrl-c exits
$ seq 1 100 > f
run bb hexedit f; echo "rc=$?"
sleep 0.5
keys Enter
sleep 0.2
keys C-c
wait
snap
## hexedit extends the file at the end
$ printf 'abc' > f
run bb hexedit f
sleep 0.5
keys Right Right Right Right Right Right
type 4
type 1
snap
keys C-x
wait
$ od -c f | head -2
snap
## hexedit missing file
run bb hexedit nonexistent; echo "rc=$?"
wait
snap
## hexedit ctrl-c leaves cleanly
$ printf 'x' > f
run bb hexedit f; echo "rc=$?"
sleep 0.5
keys C-c
wait
snap
## hexedit uppercase hex digits
$ printf 'zzzz' > f
run bb hexedit f
sleep 0.5
type A
type B
keys C-x
wait
$ od -An -tx1 f
snap
## hexedit SIGTERM restores the terminal and kills hexedit with the signal
$ printf 'Hello, hexedit!\nsecond line of data\n' > f
run { bb hexedit f; } 2>/dev/null; r=$?; stty -a | grep -ow -e -icanon -e icanon -e -echo -e echo -e -icrnl -e icrnl -e -ixon -e ixon | tr '\n' ' '; echo; echo "rc=$r"
sleep 0.5
snap
signal TERM hexedit
wait
snap
## hexedit SIGHUP after an edit restores the terminal and keeps the edit
$ printf 'Hello, hexedit!\nsecond line of data\n' > f
run { bb hexedit f; } 2>/dev/null; r=$?; stty -a | grep -ow -e -icanon -e icanon -e -echo -e echo -e -icrnl -e icrnl | tr '\n' ' '; echo; echo "rc=$r"; od -c f | head -2
sleep 0.5
type 41
snap
signal HUP hexedit
wait
snap
## hexedit SIGINT and SIGUSR1 end it like the other fatal signals
$ printf 'abc\n' > f
run { bb hexedit f; } 2>/dev/null; r=$?; stty -a | grep -ow -e -icanon -e icanon -e -echo -e echo | tr '\n' ' '; echo "rc=$r"; { bb hexedit f; } 2>/dev/null; r=$?; stty -a | grep -ow -e -icanon -e icanon -e -echo -e echo | tr '\n' ' '; echo "rc=$r"
sleep 0.5
signal INT hexedit
sleep 0.5
signal USR1 hexedit
wait
snap
