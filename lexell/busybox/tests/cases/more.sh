## more file to pipe
printf 'one\ntwo\n\tthree\x01\x80\n\nlast no newline' > f; bb more f | od -c; echo rc=${PIPESTATUS[0]}
## more file to pipe cat
printf 'one\ntwo\n\tthree\x01\x80\n\nlast no newline' > f; bb more f | cat; echo rc=$?
## more stdin to pipe
printf 'a\nb\n' | bb more | cat; echo rc=$?
## more stdin dash is a file name or stdin
printf 'a\nb\n' | bb more - | cat; echo rc=$?
## more two files
printf 'a\n' > f; printf 'b\n' > g; bb more f g | cat
## more missing file
printf 'a\n' > f; bb more nofile f 2>&1 | cat; echo rc=${PIPESTATUS[0]}
## more missing file only
bb more nofile 2>&1 | cat; echo rc=${PIPESTATUS[0]}
## more directory
mkdir d; printf 'a\n' > f; bb more d f 2>&1 | cat; echo rc=${PIPESTATUS[0]}
## more empty file
: > f; bb more f | od -c; echo rc=${PIPESTATUS[0]}
## more redirect to file
printf 'a\nb\n' > f; bb more f > o; echo rc=$?; cat o
## more redirect stdout and stdin
printf 'a\nb\n' > f; bb more < f > o; echo rc=$?; cat o
## more large file
seq 1 50000 > f; bb more f | md5sum; echo rc=${PIPESTATUS[0]}
## more binary file
head -c 3000 /dev/urandom > /dev/null; printf '\x00\x01\xff\xfe\n\x1b[31m' > f; bb more f | od -c
## more no stdin no file
bb more < /dev/null | cat; echo rc=${PIPESTATUS[0]}
## more closed stdout
printf 'a\n' > f; bb more f >&- 2>/dev/null; echo rc=$?
## more stdout full
printf 'a\n' > f; bb more f > /dev/full 2>&1; echo rc=$?
## more help
bb more --help 2>&1 | head -30; echo rc=${PIPESTATUS[0]}
## more bad option
bb more -z 2>&1 | head -30; echo rc=${PIPESTATUS[0]}
## more ignored options
printf 'a\nb\n' > f; bb more -d -e -f -l -s -u f | cat; bb more -defls f | cat
## more -- ends options
printf 'a\n' > ./-d; bb more -- -d | cat
## more dash is a file name
printf 'a\n' > ./-; printf 'in\n' | bb more - | cat
