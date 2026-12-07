## tee no files
printf 'hello\nworld\n' | bb tee
## tee one file
printf 'hello\nworld\n' | bb tee a; cat a
## tee two files
printf 'hello\n' | bb tee a b; cat a b
## tee truncates
echo old > a; printf 'new\n' | bb tee a; cat a
## tee -a appends
echo old > a; printf 'new\n' | bb tee -a a; cat a
## tee -a creates
printf 'new\n' | bb tee -a a; cat a
## tee -i
printf 'x\n' | bb tee -i a; cat a
## tee -ia
echo old > a; printf 'x\n' | bb tee -ia a; cat a
## tee dash is stdout
printf 'x\n' | bb tee -; echo "rc=$?"
## tee dash and file
printf 'x\n' | bb tee - a; cat a
## tee file and dash
printf 'x\n' | bb tee a -; cat a
## tee dash twice
printf 'x\n' | bb tee - -
## tee same file twice
printf 'x\n' | bb tee a a; cat a
## tee same file twice -a
printf 'x\n' | bb tee -a a a; cat a
## tee empty input
: | bb tee a; echo "rc=$?"; wc -c < a
## tee empty input no files
: | bb tee; echo "rc=$?"
## tee binary data
seq 1 100000 | head -c 5000 > in; bb tee a < in > out; cmp in a && cmp in out && echo same
## tee large data
seq 1 100000 | head -c 300000 > in; bb tee a b < in > out; cmp in a && cmp in b && cmp in out && echo same
## tee no trailing newline
printf 'abc' | bb tee a | od -c; od -c a
## tee nul bytes
printf 'a\0b\0' | bb tee a | od -c; od -c a
## tee unwritable file
printf 'x\n' | bb tee nodir/a; echo "rc=$?"
## tee unwritable and good file
printf 'x\n' | bb tee nodir/a b; echo "rc=$?"; cat b
## tee unwritable between good files
printf 'x\n' | bb tee a nodir/b c; echo "rc=$?"; cat a c
## tee directory
mkdir d; printf 'x\n' | bb tee d; echo "rc=$?"
## tee directory -a
mkdir d; printf 'x\n' | bb tee -a d; echo "rc=$?"
## tee read-only file
echo old > a; chmod 444 a; printf 'x\n' | bb tee a; echo "rc=$?"; cat a
## tee /dev/null
printf 'x\n' | bb tee /dev/null; echo "rc=$?"
## tee /dev/full
printf 'x\n' | bb tee /dev/full; echo "rc=$?"
## tee /dev/full among others
printf 'x\n' | bb tee a /dev/full b; echo "rc=$?"; cat a b
## tee /dev/full and unwritable
printf 'x\n' | bb tee nodir/a /dev/full; echo "rc=$?"
## tee stdout to /dev/full
printf 'x\n' | bb tee a > /dev/full; echo "rc=$?"; cat a
## tee stdout to /dev/full with dash
printf 'x\n' | bb tee - a > /dev/full; echo "rc=$?"; cat a
## tee stdout closed
printf 'x\n' | bb tee a >&-; echo "rc=$?"; cat a
## tee stdin closed
bb tee a <&-; echo "rc=$?"; wc -c < a
## tee stdin is a directory
mkdir d; bb tee a < d; echo "rc=$?"
## tee stdout is a closed pipe
(sleep 0.3; printf 'x\n') | bb tee a | true; echo "rc=${PIPESTATUS[1]}"
## tee -a mode of created file
umask 022; printf 'x\n' | bb tee -a a; ls -l a | cut -c1-10
## tee mode of created file
umask 077; printf 'x\n' | bb tee a; ls -l a | cut -c1-10
## tee existing mode kept
echo old > a; chmod 640 a; printf 'x\n' | bb tee a; ls -l a | cut -c1-10
## tee bad option
bb tee -z a; echo "rc=$?"
## tee -- file
printf 'x\n' | bb tee -- -a; ls
## tee file named dash-a via path
printf 'x\n' | bb tee ./-a; ls
## tee many files
printf 'x\n' | bb tee f1 f2 f3 f4 f5 f6 f7 f8 f9 f10; cat f1 f10
## tee file with spaces
printf 'x\n' | bb tee 'a b'; cat 'a b'
## tee empty file name
printf 'x\n' | bb tee ''; echo "rc=$?"
## tee symlink target
echo old > t; ln -s t l; printf 'x\n' | bb tee l; cat t
## tee dangling symlink creates target
ln -s newt l; printf 'x\n' | bb tee l; cat newt
## tee fifo reader
mkfifo p; (cat p > got &) ; printf 'x\n' | bb tee p; sleep 0.2; cat got
## tee -i ignores SIGINT
sh -c 'sleep 0.3; kill -INT $$ 2>/dev/null' & printf 'x\n' | bb tee -i a; wait; cat a
## tee multiple blocks interleaved
(printf 'a\n'; sleep 0.2; printf 'b\n') | bb tee a; cat a
## tee proc file
printf 'x\n' | bb tee /proc/version; echo "rc=$?"
## tee -a /dev/full
printf 'x\n' | bb tee -a /dev/full; echo "rc=$?"
## tee dash is not a file
printf 'x\n' | bb tee -a -; ls
## tee -ai
printf 'x\n' | bb tee -ai a; cat a
