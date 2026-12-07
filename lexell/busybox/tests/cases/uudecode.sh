## uudecode stdin to named file
printf 'hello world\n' | bb uuencode out > u; bb uudecode < u; cat out; ls
## uudecode file operand
printf 'hello world\n' | bb uuencode out > u; bb uudecode u; cat out
## uudecode -o
printf 'hello world\n' | bb uuencode out > u; bb uudecode -o other u; cat other; ls
## uudecode to stdout with -o -
printf 'hello world\n' | bb uuencode out > u; bb uudecode -o - u; bb uudecode -o /dev/stdout u; ls
## uudecode name from file is /dev/stdout
printf 'hello world\n' | bb uuencode /dev/stdout > u; bb uudecode u
## uudecode base64
printf 'hello world\n' | bb uuencode -m out > u; bb uudecode u; cat out
## uudecode base64 to stdout
printf 'hello world\n' | bb uuencode -m out > u; bb uudecode -o - u
## uudecode mode applied
printf 'hello' > src; chmod 755 src; bb uuencode src out > u; bb uudecode u; stat -c %a out
## uudecode mode 600 and 644
printf 'hello' > src; for m in 600 644 400 000; do chmod $m src; bb uuencode src out$m > u; rm -f out$m; bb uudecode u; stat -c %a out$m; chmod 600 out$m; done; chmod 600 src
## uudecode overwrites existing file keeping its prior mode bits changed
printf 'old content' > out; chmod 600 out; printf 'new' | bb uuencode out > u; chmod 644 out; bb uudecode u; cat out; stat -c %a out
## uudecode all lengths
for n in 0 1 2 3 4 5 44 45 46 47 90 91 92 200; do seq 1 300 | tr '0-9' '\200-\311' | head -c $n > s$n; bb uuencode s$n o$n > u; bb uudecode u; cmp s$n o$n && echo ok$n; bb uuencode -m s$n m$n > u; bb uudecode u; cmp s$n m$n && echo okm$n; done
## uudecode skips text before begin
printf 'junk\nmore junk\n' > u; printf 'abc' | bb uuencode out >> u; bb uudecode u; cat out
## uudecode no begin line
printf 'nothing here\n' | bb uudecode; echo "rc=$?"; : | bb uudecode; echo "rc=$?"
## uudecode begin without name
printf 'begin 644\n' | bb uudecode; echo "rc=$?"; printf 'begin 644 \n' | bb uudecode; echo "rc=$?"; printf 'begin 644   \r\n' | bb uudecode; echo "rc=$?"
## uudecode begin with only name
printf 'begin x y\n`\nend\n' | bb uudecode; echo "rc=$?"; ls
## uudecode name trimmed
printf 'begin 644   spaced name  \r\n`\nend\n' | bb uudecode; echo "rc=$?"; ls | od -c | head -3
## uudecode bad mode
printf 'begin zz out\n`\nend\n' | bb uudecode; echo "rc=$?"; stat -c %a out; chmod 600 out; printf 'begin 9 out2\n`\nend\n' | bb uudecode; stat -c %a out2; printf 'begin 7777 out3\n`\nend\n' | bb uudecode; stat -c %a out3; printf 'begin 12abc out4\n`\nend\n' | bb uudecode; stat -c %a out4
## uudecode short file
printf 'begin 644 o\n#86)C\n' | bb uudecode; echo "rc=$?"; cat o; echo; printf 'begin 644 o\n' | bb uudecode; echo "rc=$?"
## uudecode short line
printf 'begin 644 o\n#86\nend\n' | bb uudecode; echo "rc=$?"
## uudecode line too long
printf 'begin 644 o\nM%s\nend\n' "$(head -c 100 /dev/zero | tr '\0' 'A')" | bb uudecode; echo "rc=$?"
## uudecode end line missing
printf 'begin 644 o\n#86)C\n`\n' | bb uudecode; echo "rc=$?"; cat o; echo
## uudecode CRLF
printf 'begin 644 o\r\n#86)C\r\n`\r\nend\r\n' | bb uudecode; echo "rc=$?"; od -c o
## uudecode space padding
printf 'begin 644 o\n#86)C\nend\n' | bb uudecode; od -c o; printf 'begin 644 o\n#86) \nend\n' | bb uudecode; od -c o
## uudecode data after end ignored
printf 'abc' | bb uuencode o > u; printf 'trailing junk\n' >> u; bb uudecode u; echo "rc=$?"; cat o
## uudecode two begin blocks only first used
(printf 'a' | bb uuencode o1; printf 'b' | bb uuencode o2) > u; bb uudecode u; ls; cat o1
## uudecode base64 truncated
printf 'begin-base64 644 o\nYWJj' | bb uudecode; echo "rc=$?"; cat o; echo; printf 'begin-base64 644 o\nYWJ\n====\n' | bb uudecode; echo "rc=$?"
## uudecode base64 with stop line
printf 'begin-base64 644 o\nYWJj\n====\nignored\n' | bb uudecode; cat o; echo
## uudecode base64 padding and chunks
seq 1 1000 | tr '0-9' '\200-\311' | head -c 1000 > s; bb uuencode -m s o > u; bb uudecode u; cmp s o && echo same
## uudecode output to unwritable path
printf 'abc' | bb uuencode /nonexistent/dir/o > u; bb uudecode u; echo "rc=$?"
## uudecode -o unwritable
printf 'abc' | bb uuencode o > u; bb uudecode -o /nonexistent/dir/x u; echo "rc=$?"
## uudecode missing input
bb uudecode nofile; echo "rc=$?"
## uudecode directory input
mkdir d; bb uudecode d; echo "rc=$?"
## uudecode two operands
printf 'a' > a; bb uudecode a a; echo "rc=$?"
## uudecode bad option
bb uudecode -x; echo "rc=$?"
## uudecode --help
bb uudecode --help; echo "rc=$?"
## uudecode -- operand
printf 'abc' | bb uuencode o > ./-u; bb uudecode -- -u; cat o
## uudecode NUL inside the data line
printf 'begin 644 o\n#86\000)C\nend\n' | bb uudecode; echo "rc=$?"; od -c o
## uudecode stdout write failure
printf 'abc' | bb uuencode o > u; bb uudecode -o - u > /dev/full; echo "rc=$?"
## uudecode very long line
(printf 'begin 644 o\n'; head -c 70000 /dev/zero | tr '\0' 'A'; printf '\nend\n') | bb uudecode; echo "rc=$?"; wc -c < o
