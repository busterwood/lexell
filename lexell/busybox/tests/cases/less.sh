## less file to pipe
printf 'one\ntwo\n\tthree\x01\x80\n\nlast no newline' > f; bb less f | od -c; echo rc=${PIPESTATUS[0]}
## less file to pipe cat
printf 'one\ntwo\n\tthree\x01\x80\n\nlast no newline' > f; bb less f | cat; echo rc=$?
## less stdin to pipe
printf 'a\nb\n' | bb less | cat; echo rc=$?
## less stdin dash is a file name or stdin
printf 'a\nb\n' | bb less - | cat; echo rc=$?
## less two files
printf 'a\n' > f; printf 'b\n' > g; bb less f g | cat
## less missing file
printf 'a\n' > f; bb less nofile f 2>&1 | cat; echo rc=${PIPESTATUS[0]}
## less missing file only
bb less nofile 2>&1 | cat; echo rc=${PIPESTATUS[0]}
## less directory
mkdir d; printf 'a\n' > f; bb less d f 2>&1 | cat; echo rc=${PIPESTATUS[0]}
## less empty file
: > f; bb less f | od -c; echo rc=${PIPESTATUS[0]}
## less redirect to file
printf 'a\nb\n' > f; bb less f > o; echo rc=$?; cat o
## less redirect stdout and stdin
printf 'a\nb\n' > f; bb less < f > o; echo rc=$?; cat o
## less large file
seq 1 50000 > f; bb less f | md5sum; echo rc=${PIPESTATUS[0]}
## less binary file
printf '\x00\x01\xff\xfe\n\x1b[31m' > f; bb less f | od -c
## less no stdin no file
bb less < /dev/null | cat; echo rc=${PIPESTATUS[0]}
## less closed stdout
printf 'a\n' > f; bb less f >&- 2>/dev/null; echo rc=$?
## less stdout full
printf 'a\n' > f; bb less f > /dev/full 2>&1; echo rc=$?
## less help
bb less --help 2>&1 | head -30; echo rc=${PIPESTATUS[0]}
## less bad option
bb less -z 2>&1 | head -30; echo rc=${PIPESTATUS[0]}
## less bad option with file
printf 'a\n' > f; bb less -h f 2>&1 | head -30; echo rc=${PIPESTATUS[0]}
## less options with pipe
printf 'a\nb\n' > f; bb less -N -M -S -R -E -F -I -~ f | cat; echo rc=${PIPESTATUS[0]}
## less options combined
printf 'a\nb\n' > f; bb less -NMSREFI~ f | cat
## less -T takes an argument
printf 'a\nb\n' > f; bb less -T tags f | cat; bb less -Ttags f | cat
## less -T missing argument
bb less -T 2>&1 | head -5; echo rc=${PIPESTATUS[0]}
## less LESS env
printf 'a\n' > f; LESS=FRSXMK bb less f | cat
## less -- ends options
printf 'a\n' > ./-N; bb less -- -N | cat
## less option after file
printf 'a\n' > f; bb less f -N | cat; echo rc=${PIPESTATUS[0]}
## less no args tty free stdin pipe
seq 1 3 | bb less | cat
