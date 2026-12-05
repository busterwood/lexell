## split default
seq 1 2500 > in; bb split in; ls; wc -l xaa xab xac
## split default pieces
seq 1 2500 | bb split; cat xaa | tail -1; cat xab | head -1; cat xac | tail -1
## split -l
seq 1 25 > in; bb split -l 10 in; ls; wc -l xaa xab xac
## split -l 1
seq 1 5 > in; bb split -l 1 in; ls; cat xab
## split -l exact multiple
seq 1 20 > in; bb split -l 10 in; ls
## split -l no trailing newline
printf 'a\nb\nc' > in; bb split -l 2 in; ls; od -c xab
## split -l empty lines
printf '\n\n\n\n\n' > in; bb split -l 2 in; ls; wc -c xaa xab xac
## split -l 0
seq 1 5 > in; bb split -l 0 in; ls; wc -l xaa
## split -l bad number
seq 1 5 > in; bb split -l x in; echo "rc=$?"; ls
## split -l negative
seq 1 5 > in; bb split -l -1 in; echo "rc=$?"; ls
## split -l huge
seq 1 5 > in; bb split -l 99999999999999999999 in; echo "rc=$?"; ls
## split -l too large for off_t
seq 1 5 > in; bb split -l 9223372036854775808 in; echo "rc=$?"; ls
## split -l suffix not allowed
seq 1 5 > in; bb split -l 1k in; echo "rc=$?"; ls
## split -b
head -c 25 /dev/zero > in; bb split -b 10 in; ls; wc -c xaa xab xac
## split -b data
printf 'abcdefghijklmnopqrstuvwxy' > in; bb split -b 10 in; cat xaa; echo; cat xab; echo; cat xac; echo
## split -b exact multiple
head -c 20 /dev/zero > in; bb split -b 10 in; ls
## split -b 1
printf 'abc' > in; bb split -b 1 in; ls; cat xab
## split -b suffixes
head -c 5000 /dev/zero > in; bb split -b 1k in; ls; wc -c xae
## split -b b suffix
head -c 5000 /dev/zero > in; bb split -b 1b in; ls | wc -l
## split -b m suffix
head -c 5000 /dev/zero > in; bb split -b 1m in; ls; wc -c xaa
## split -b g suffix
head -c 5000 /dev/zero > in; bb split -b 1g in; ls; wc -c xaa
## split -b K suffix not accepted
head -c 5000 /dev/zero > in; bb split -b 1K in; echo "rc=$?"; ls
## split -b kB not accepted
head -c 5000 /dev/zero > in; bb split -b 1kB in; echo "rc=$?"; ls
## split -b bad number
head -c 5 /dev/zero > in; bb split -b x in; echo "rc=$?"; ls
## split -b 0 exhausts suffixes
head -c 5 /dev/zero > in; bb split -b 0 in; echo "rc=$?"; ls | wc -l; ls | tail -1
## split -b 0 small suffix
head -c 5 /dev/zero > in; bb split -b 0 -a 1 in; echo "rc=$?"; ls | wc -l
## split -b binary data
seq 1 100000 | head -c 10000 > in; bb split -b 3000 in; cat xaa xab xac xad | cmp - in && echo same; ls
## split -l and -b last wins
seq 1 25 > in; bb split -l 5 -b 20 in; ls | wc -l; wc -c xaa
## split -b and -l last wins
seq 1 25 > in; bb split -b 20 -l 5 in; ls | wc -l; wc -l xaa
## split -l5 -b20 attached
seq 1 25 > in; bb split -l5 -b20 in; ls | wc -l
## split -b20 -l5 attached
seq 1 25 > in; bb split -b20 -l5 in; ls | wc -l
## split prefix
seq 1 25 > in; bb split -l 10 in pre; ls
## split prefix with directory
mkdir d; seq 1 25 > in; bb split -l 10 in d/pre; ls d
## split prefix with missing directory
seq 1 25 > in; bb split -l 10 in nodir/pre; echo "rc=$?"
## split stdin dash
seq 1 25 | bb split -l 10 -; ls
## split stdin dash with prefix
seq 1 25 | bb split -l 10 - p; ls
## split stdin default
seq 1 25 | bb split -l 10; ls
## split stdin prefix needs dash
seq 1 25 > in; bb split -l 10 in p < /dev/null; ls
## split -a
seq 1 25 > in; bb split -a 3 -l 10 in; ls
## split -a 1
seq 1 25 > in; bb split -a 1 -l 10 in; ls
## split -a 1 exhausted
seq 1 300 > in; bb split -a 1 -l 10 in; echo "rc=$?"; ls | wc -l; ls | tail -1
## split -a 1 exactly all letters
seq 1 26 > in; bb split -a 1 -l 1 in; echo "rc=$?"; ls | wc -l; ls | tail -1
## split -a 1 one more than letters
seq 1 27 > in; bb split -a 1 -l 1 in; echo "rc=$?"; ls | wc -l
## split -a 2 carry
seq 1 700 > in; bb split -l 1 in; echo "rc=$?"; ls | wc -l; ls | tail -1
## split -a 2 full
seq 1 676 > in; bb split -l 1 in; echo "rc=$?"; ls | wc -l; ls | tail -1; ls | sed -n 27,28p
## split -a 0
seq 1 5 > in; bb split -a 0 -l 2 in; echo "rc=$?"; ls
## split -a bad
seq 1 5 > in; bb split -a x -l 2 in; echo "rc=$?"; ls
## split -a negative
seq 1 5 > in; bb split -a -1 -l 2 in; echo "rc=$?"; ls
## split -a huge
seq 1 5 > in; bb split -a 300 -l 2 in; echo "rc=$?"; ls
## split suffix too long
seq 1 5 > in; bb split -l 2 in "$(printf 'p%.0s' $(seq 1 254))"; echo "rc=$?"; ls | wc -l
## split suffix just fits
seq 1 5 > in; bb split -l 2 in "$(printf 'p%.0s' $(seq 1 253))"; echo "rc=$?"; ls | wc -l
## split name too long for the fs
seq 1 5 > in; bb split -l 2 in "$(printf 'p%.0s' $(seq 1 254))" -a 0; echo "rc=$?"
## split missing input
bb split nofile; echo "rc=$?"; ls
## split directory input
mkdir d; bb split d; echo "rc=$?"; ls
## split unreadable input
seq 1 5 > in; chmod 000 in; bb split in; echo "rc=$?"; ls
## split too many args
seq 1 5 > in; bb split in a b; echo "rc=$?"; ls
## split bad option
seq 1 5 > in; bb split -z in; echo "rc=$?"; ls
## split -l missing arg
bb split -l; echo "rc=$?"
## split empty input
: > in; bb split in; echo "rc=$?"; ls
## split single byte
printf 'x' > in; bb split in; echo "rc=$?"; ls; od -c xaa
## split overwrites existing
echo old > xaa; seq 1 5 > in; bb split in; cat xaa
## split read-only existing output
echo old > xaa; chmod 444 xaa; seq 1 5 > in; bb split in; echo "rc=$?"
## split output is directory
mkdir xaa; seq 1 5 > in; bb split in; echo "rc=$?"
## split -- name
seq 1 5 > ./-x; bb split -l 2 -- -x; ls
## split output mode
umask 022; seq 1 5 > in; bb split in; ls -l xaa | cut -c1-10
## split output mode umask 077
umask 077; seq 1 5 > in; bb split in; ls -l xaa | cut -c1-10
## split long lines
head -c 5000 /dev/zero | tr '\0' a > in; echo >> in; echo b >> in; bb split -l 1 in; wc -c xaa xab
## split lines across read boundaries
for i in $(seq 1 400); do echo "line number $i"; done > in; bb split -l 37 in; cat x* | cmp - in && echo same; ls | wc -l; wc -l xaa xaj xak
## split bytes across read boundaries
seq 1 100000 | head -c 100000 > in; bb split -b 12345 in; cat x* | cmp - in && echo same; ls | wc -l; wc -c xai
## split -b larger than input
head -c 100 /dev/zero > in; bb split -b 1000 in; ls; wc -c xaa
## split -l larger than input
seq 1 5 > in; bb split -l 1000 in; ls; wc -l xaa
## split from pipe slow
(printf 'a\nb\n'; sleep 0.2; printf 'c\nd\n') | bb split -l 3 -; cat xaa; echo --; cat xab
## split from pipe bytes slow
(printf 'abcdef'; sleep 0.2; printf 'ghij') | bb split -b 4 -; cat xaa; echo; cat xab; echo; cat xac; echo
## split stdin closed
bb split -l 1 <&-; echo "rc=$?"; ls
## split stdout closed
seq 1 5 > in; bb split -l 2 in >&-; echo "rc=$?"; ls
## split file named x
seq 1 5 > in; bb split -l 2 in x; ls
## split numeric-looking prefix
seq 1 5 > in; bb split -l 2 in 9; ls
## split prefix ending with z
seq 1 5 > in; bb split -l 2 in z; ls
## split uppercase prefix
seq 1 5 > in; bb split -l 2 in ZZ; ls
## split -a 1 prefix
seq 1 5 > in; bb split -a 1 -l 2 in q; ls
