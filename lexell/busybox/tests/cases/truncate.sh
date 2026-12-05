## truncate no arguments
bb truncate; echo "rc=$?"
## truncate no size
echo x > f; bb truncate f; echo "rc=$?"
## truncate no file
bb truncate -s 5; echo "rc=$?"
## truncate shrink
echo hello > f; bb truncate -s 3 f; od -c f
## truncate extend
echo hello > f; bb truncate -s 10 f; od -c f
## truncate to zero
echo hello > f; bb truncate -s 0 f; wc -c < f
## truncate creates
bb truncate -s 5 f; od -c f
## truncate -c does not create
bb truncate -c -s 5 f; echo "rc=$?"; ls
## truncate -c existing
echo hello > f; bb truncate -c -s 2 f; od -c f
## truncate -c missing then existing
echo hello > f; bb truncate -c -s 2 nofile f; echo "rc=$?"; od -c f
## truncate several
bb truncate -s 4 a b c; ls -l a b c | awk '{print $5, $NF}'
## truncate k suffix
bb truncate -s 1k f; wc -c < f
## truncate K suffix
bb truncate -s 1K f; wc -c < f
## truncate m suffix
bb truncate -s 1m f; wc -c < f
## truncate M suffix
bb truncate -s 2M f; wc -c < f
## truncate g suffix
bb truncate -s 1g f; wc -c < f; rm f
## truncate G suffix
bb truncate -s 1G f; wc -c < f; rm f
## truncate kB suffix
bb truncate -s 1kB f; wc -c < f
## truncate KB suffix
bb truncate -s 1KB f; wc -c < f
## truncate MB suffix
bb truncate -s 1MB f; wc -c < f
## truncate GB suffix
bb truncate -s 1GB f; wc -c < f; rm f
## truncate KD suffix
bb truncate -s 3KD f; wc -c < f
## truncate b suffix not accepted
bb truncate -s 1b f; echo "rc=$?"; ls
## truncate c suffix not accepted
bb truncate -s 1c f; echo "rc=$?"; ls
## truncate w suffix not accepted
bb truncate -s 1w f; echo "rc=$?"; ls
## truncate suffix only
bb truncate -s k f; echo "rc=$?"; ls
## truncate bad number
bb truncate -s abc f; echo "rc=$?"; ls
## truncate empty size
bb truncate -s '' f; echo "rc=$?"; ls
## truncate negative size
bb truncate -s -5 f; echo "rc=$?"; ls
## truncate plus size
bb truncate -s +5 f; echo "rc=$?"; ls
## truncate trailing junk
bb truncate -s 5x f; echo "rc=$?"; ls
## truncate space in size
bb truncate -s ' 5' f; echo "rc=$?"; ls
## truncate huge number
bb truncate -s 99999999999999999999999 f; echo "rc=$?"; ls
## truncate u64 max
bb truncate -s 18446744073709551615 f; echo "rc=$?"; ls
## truncate over off_t max
bb truncate -s 9223372036854775808 f; echo "rc=$?"; ls
## truncate off_t max
bb truncate -s 9223372036854775807 f; echo "rc=$?"; rm -f f
## truncate hex number
bb truncate -s 0x10 f; echo "rc=$?"; wc -c < f
## truncate octal-looking number
bb truncate -s 010 f; echo "rc=$?"; wc -c < f
## truncate suffix overflow
bb truncate -s 17000000000G f; echo "rc=$?"; ls
## truncate missing file dir
bb truncate -s 5 nodir/f; echo "rc=$?"
## truncate -c missing file dir
bb truncate -c -s 5 nodir/f; echo "rc=$?"
## truncate directory
mkdir d; bb truncate -s 5 d; echo "rc=$?"
## truncate -c directory
mkdir d; bb truncate -c -s 5 d; echo "rc=$?"
## truncate read-only file
echo x > f; chmod 444 f; bb truncate -s 0 f; echo "rc=$?"; cat f
## truncate read-only file [root]
echo x > f; chmod 444 f; bb truncate -s 0 f; echo "rc=$?"; wc -c < f
## truncate device
bb truncate -s 0 /dev/null; echo "rc=$?"
## truncate fifo
mkfifo p; bb truncate -s 0 p; echo "rc=$?"
## truncate proc file
bb truncate -s 0 /proc/version; echo "rc=$?"
## truncate several one fails
echo x > a; bb truncate -s 2 a nodir/b c; echo "rc=$?"; ls
## truncate symlink follows
echo hello > f; ln -s f l; bb truncate -s 2 l; od -c f
## truncate dangling symlink creates target
ln -s newf l; bb truncate -s 3 l; echo "rc=$?"; ls -l newf | awk '{print $5}'
## truncate -c dangling symlink
ln -s newf l; bb truncate -c -s 3 l; echo "rc=$?"; ls
## truncate new file mode
umask 022; bb truncate -s 1 f; ls -l f | cut -c1-10
## truncate new file mode umask 077
umask 077; bb truncate -s 1 f; ls -l f | cut -c1-10
## truncate keeps content when extending
printf 'abc' > f; bb truncate -s 6 f; od -c f
## truncate same size
printf 'abc' > f; bb truncate -s 3 f; od -c f
## truncate -s twice
printf 'abc' > f; bb truncate -s 1 -s 5 f; wc -c < f
## truncate -cs
printf 'abc' > f; bb truncate -cs 1 f; wc -c < f
## truncate -s attached
printf 'abc' > f; bb truncate -s1 f; wc -c < f
## truncate -- file
bb truncate -s 1 -- -f; ls
## truncate bad option
bb truncate -Z -s 1 f; echo "rc=$?"
## truncate -s missing arg
bb truncate -s; echo "rc=$?"
## truncate sparse file blocks
bb truncate -s 1M f; ls -ls f | awk '{print $1, $6}'
## truncate on write error to full
bb truncate -s 1 /dev/full; echo "rc=$?"
## truncate empty filename
bb truncate -s 1 ''; echo "rc=$?"
## truncate file named dash
bb truncate -s 1 ./-s; ls
