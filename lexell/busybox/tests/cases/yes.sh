## yes default is y
bb yes | bb head -n 3
## yes with one argument
bb yes hello | bb head -n 2
## yes joins arguments with spaces
bb yes a b  c | bb head -n 2
## yes empty argument
bb yes '' | bb head -n 2 | od -c
## yes empty arguments joined
bb yes '' '' | bb head -n 1 | od -c
## yes long argument
bb yes "$(seq 1 20000)" | bb head -n 2 | wc -c
## yes volume
bb yes | bb head -c 1000000 | md5sum
## yes volume with arg
bb yes abc | bb head -c 1000001 | md5sum
## yes option-like arguments are text
bb yes -n | bb head -n 2; bb yes --help | bb head -n 1
## yes to /dev/full
bb yes > /dev/full; echo "rc=$?"
## yes to closed stdout
bb yes >&-; echo "rc=$?"
## yes ignoring SIGPIPE reports the error
(trap '' PIPE; bb yes 2>&1 >&3 | od -c) 3>&1 | bb head -n 1 | wc -c
