mask() { sed -E 's/boundary="[0-9-]+"/boundary="B"/; s/^--[0-9]+-[0-9]+-[0-9]+/--B/; s/BusyBox v1.39.0.git \([^)]*\)/BusyBox v1.39.0.git (DATE)/'; }
bbu() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
printf 'hello\nworld\n' > f1; printf 'x' > 'f 2.txt'; seq 1 300 | base64 -w0 > f3; mkdir d
## makemime with one file
bb makemime f1 | mask
## makemime with several files and -c and -C
bb makemime -c text/plain -C utf-8 f1 'f 2.txt' f3 | mask
## makemime -o writes a file
bb makemime -o out -c text/plain f1; echo rc=$?; mask < out | cat -A; rm -f out
## makemime reads standard input
echo hi | bb makemime | mask
printf 'hi' | bb makemime - f1 | mask
## makemime -a adds headers in order
echo hi | bb makemime -a "From: x" -a "Date: y" -a "" - | mask
## makemime ignores -e -N
bb makemime -C latin1 -N nm -e base64 f1 | mask
## makemime base64 line pieces of 57 bytes
for n in 0 1 56 57 58 113 114 115; do head -c $n /dev/zero | bb makemime | mask | md5sum; done
## makemime with a missing file and a directory
bb makemime d /dev/null | mask; echo rc=$?
bb makemime nofile 2>&1 | mask; echo rc=$?
## makemime strips trailing slashes from the name and the path
bb makemime ./f1/ 2>&1 | mask; mkdir -p a/b; bb makemime a/b/ 2>&1 | mask
## makemime -o to an unwritable place loses the output
bb makemime -o /nonexistent/x f1; echo rc=$?
## makemime usage
bb makemime --nope 2>&1 | mask | head -3; bb makemime -c 2>&1 | mask | head -2
