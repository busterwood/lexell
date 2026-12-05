## ps default columns
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.3
bb ps > $O; sed -E 's/[0-9]+:[0-9]+/T:T/' $O | grep -v '/ps$'
kill $p; wait
rm -f $O
EOS
## ps default header and column count
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
bb ps | head -1
bb ps > $O; awk 'NR>1{print NF >= 4}' $O | sort -u
rm -f $O
EOS
## ps -o pid,comm
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.3
bb ps -o pid,comm > $O; grep -v ' ps$' $O
kill $p; wait
rm -f $O
EOS
## ps -o every column
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.3
bb ps -o pid,ppid,pgid,sid,user,group,ruser,rgroup,nice,stat,tty,time,comm > $O; grep -e PID -e uqa $O
kill $p; wait
rm -f $O
EOS
## ps -o vsz and rss
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.3
bb ps -o vsz,rss,comm > $O; grep -v ' ps *$' $O | sed -E 's/[0-9]/N/g'
kill $p; wait
rm -f $O
EOS
## ps -o args
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.3
bb ps -o pid,args > $O; grep -v ' ps$' $O | grep -v 'ps -o'
kill $p; wait
rm -f $O
EOS
## ps -o with headers
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.3
bb ps -o pid=ID,comm=NAME > $O; grep -v ' ps$' $O
kill $p; wait
rm -f $O
EOS
## ps -o with long headers
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.3
bb ps -o pid=PROCESSIDENTIFIER,comm=C,ppid=PARENT > $O; grep -v ' ps *$' $O
kill $p; wait
rm -f $O
EOS
## ps -o with short headers
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.3
bb ps -o pid=P,ppid=Q,comm=C > $O; grep -v ' ps *$' $O
kill $p; wait
rm -f $O
EOS
## ps -o with empty headers hides the header line
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.3
bb ps -o pid=,comm= > $O; grep -v ' ps *$' $O
kill $p; wait
rm -f $O
EOS
## ps -o with one empty header keeps the header line
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
bb ps -o pid=,comm | head -3 > $O; grep -v 'ps$' $O
rm -f $O
EOS
## ps -o with a header containing spaces
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o pid="PROCESS ID",comm="THE NAME" | head -1
EOS
## ps -o headers separated by commas
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o pid=A,user=B,comm=C | head -1
EOS
## ps several -o options
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o pid -o comm | head -2
EOS
## ps -o with comma list and a later header
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o pid,comm=NAME | head -1
EOS
## ps -o with an equals sign before the comma
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o pid=X,ppid | head -1
EOS
## ps -o unknown column
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o foo; echo "rc=$?"
EOS
## ps -o empty
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o ''; echo "rc=$?"
EOS
## ps -o with a trailing comma
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o pid,; echo "rc=$?"
EOS
## ps -o with a space
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o 'pid, comm'; echo "rc=$?"
EOS
## ps -o abbreviation of a long name is accepted up to 6 characters
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o rgroupxyz | head -1; bb ps -o rgrou; echo "rc=$?"
EOS
## ps -o without argument
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o; echo "rc=$?"
EOS
## ps -o args then another column is cut
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o args,pid | head -1
EOS
## ps -o args last
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o pid,args | head -1
EOS
## ps -o a long list of columns
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o user,group,comm,args,pid | head -1
EOS
## ps -o long columns are cut
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o user,group,comm,pid,ppid,pgid,etime,nice,rgroup,ruser,time,tty,vsz,sid,stat,rss,args | head -1
EOS
## ps -o nice of a niced process
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
nice -n 5 ./uqa 1000 & p=$!; sleep 0.3
bb ps -o pid,nice,stat,comm > $O; grep uqa $O
kill $p; wait
rm -f $O
EOS
## ps stat of a stopped process
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.3; kill -STOP $p; sleep 0.2
bb ps -o pid,stat,comm > $O; grep uqa $O
kill -CONT $p; kill $p; wait
rm -f $O
EOS
## ps stat of a zombie
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
sh -c 'sleep 0 & exec sleep 30' & p=$!; sleep 0.5
bb ps -o ppid,stat,vsz,rss,comm,args > $O; grep -e ' Z ' -e PPID $O | sed -E 's/[0-9]{3,}/N/g'
kill $p; wait
rm -f $O
EOS
## ps args of a process with a different argv0
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
bash -c 'exec -a uqother sleep 1000' & p=$!; sleep 0.3
bb ps -o pid,comm,args > $O; grep -v ' ps\b' $O
kill $p; wait
rm -f $O
EOS
## ps args shows control characters as question marks
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
bash -c 'exec -a "$(printf "uq\001\002x")" sleep 1000' & p=$!; sleep 0.3
bb ps -o pid,args > $O; grep -v '/ps -o' $O | od -c | head
kill $p; wait
rm -f $O
EOS
## ps args with a leading dash
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
bash -c 'exec -a -uqdash sleep 1000' & p=$!; sleep 0.3
bb ps -o pid,args > $O; grep -v ' ps\b' $O
kill $p; wait
rm -f $O
EOS
## ps args of a process with a long command line
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 $(seq 1 600 | tr '\n' ' ') & p=$!; sleep 0.3
bb ps -o args | awk '{print length($0)}' | sort -n | tail -1
kill $p; wait
EOS
## ps comm is cut at 15 characters
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqabcdefghijklmnopq
./uqabcdefghijklmnopq 1000 & p=$!; sleep 0.3
bb ps -o pid,comm | grep uqab
bb ps -o comm=NAME | head -1
kill $p; wait
EOS
## ps time and etime of a fresh process
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.3
bb ps -o pid,time,etime,comm > $O; grep uqa $O | sed -E 's/[0-9]:[0-9]+ +[0-9]:[0-9]+/T E/'
kill $p; wait
rm -f $O
EOS
## ps pgid and sid of a session leader
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
setsid ./uqa 1000 & p=$!; sleep 0.3
bb ps -o pid,ppid,pgid,sid,comm > $O; grep -v ' ps$' $O
kill $p; wait
rm -f $O
EOS
## ps tty
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.3
bb ps -o tty,comm > $O; grep -v ' ps$' $O
kill $p; wait
rm -f $O
EOS
## ps -T lists threads
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
cat > thr.py <<'PY'
import threading, time
for i in range(3):
    threading.Thread(target=time.sleep, args=(1000,), daemon=True).start()
time.sleep(1000)
PY
python3 thr.py & p=$!; sleep 0.5
bb ps -T -o pid,comm > $O; grep -v ' ps$' $O | sed -E 's/[0-9]+/N/'
bb ps -o pid,comm > $O; grep -v ' ps$' $O | sed -E 's/[0-9]+/N/'
kill $p; wait
rm -f $O
EOS
## ps -T default columns
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -T | head -1
EOS
## ps ignores -e -A -a -d -f -l -Z
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -e -o pid,comm | head -2; bb ps -A -a -d -f -l -Z -o pid | head -2
EOS
## ps ignores operands
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps foo -o pid | head -2
EOS
## ps bad option
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -x; echo "rc=$?"
EOS
## ps --help
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps --help; echo "rc=$?"
EOS
## ps -o group of root
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o pid,group,user,rgroup,ruser | head -2
EOS
## ps shows itself
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o comm | grep -c '^ps$'
EOS
## ps output with hyphen for an empty value
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb ps -o comm,args | head -1
EOS
## ps -o ppid of init
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
bb ps -o pid,ppid,comm > $O; awk '$1 == 1 || NR == 1' $O
rm -f $O
EOS
## ps never prints more than the terminal width (not a tty)
bb ps -o args | awk '{ if (length($0) > 2048) print "long" }' | head -1
## ps column widths (user, group cut at 8)
bb ps -o user=USERNAMEHEADERLONG | head -1
