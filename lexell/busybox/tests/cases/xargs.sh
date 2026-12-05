## xargs default echo
printf 'a b\nc\n' | bb xargs
## xargs with command
printf 'a b\nc\n' | bb xargs echo x
## xargs empty input runs once
printf '' | bb xargs echo none
## xargs -r empty input
printf '' | bb xargs -r echo none; echo "rc=$?"
## xargs --no-run-if-empty
printf '' | bb xargs --no-run-if-empty echo none; echo "rc=$?"
## xargs blank input with -r
printf '  \n\n\t\n' | bb xargs -r echo none; echo "rc=$?"
## xargs -n 1
printf 'a b c\nd\n' | bb xargs -n1 echo
## xargs -n 2
printf 'a b c d e\n' | bb xargs -n 2 echo
## xargs -n 0 is an error
printf 'a\n' | bb xargs -n 0 echo; echo "rc=$?"
## xargs -n x is an error
printf 'a\n' | bb xargs -n x echo; echo "rc=$?"
## xargs -s limits command size
printf 'aaa bbb ccc ddd\n' | bb xargs -s 12 echo
## xargs -s too small
printf 'aaa\n' | bb xargs -s 3 echo; echo "rc=$?"
## xargs -s with long word
printf 'aaaaaaaaaaaaaaaaaaaaaaaaaaaa\n' | bb xargs -s 20 echo; echo "rc=$?"
## xargs -s bad number
printf 'a\n' | bb xargs -s 0 echo; echo "rc=$?"
## xargs -t verbose
printf 'a b\n' | bb xargs -t echo hi; echo "rc=$?"
## xargs -t with -n
printf 'a b c\n' | bb xargs -t -n2 echo
## xargs quotes
printf "'a b' \"c d\" e\\\\ f\n" | bb xargs -n1 printf '[%s]\n'
## xargs backslash newline
printf 'a\\\nb c\n' | bb xargs -n1 printf '[%s]\n'
## xargs unmatched single quote
printf "'abc\n" | bb xargs echo; echo "rc=$?"
## xargs unmatched double quote
printf '"abc\n' | bb xargs echo; echo "rc=$?"
## xargs quote inside word
printf 'a"b c"d\n' | bb xargs -n1 printf '[%s]\n'
## xargs empty quoted argument
printf "'' x\n" | bb xargs printf '[%s]\n'
## xargs -0
printf 'a b\0c\nd\0' | bb xargs -0 -n1 printf '[%s]\n'
## xargs -0 without final NUL
printf 'a b\0c' | bb xargs -0 -n1 printf '[%s]\n'
## xargs -0 keeps quotes and backslashes
printf "'a'\\\\b\0\"c\"\0" | bb xargs -0 -n1 printf '[%s]\n'
## xargs -0 empty input
printf '' | bb xargs -0 echo none; echo "rc=$?"
## xargs -0 empty items
printf 'a\0\0b\0' | bb xargs -0 -n1 printf '[%s]\n'
## xargs -E eof string
printf 'a b STOP c d\n' | bb xargs -E STOP echo
## xargs -E empty string
printf 'a b _ c\n' | bb xargs -E '' echo
## xargs -e with argument
printf 'a b STOP c d\n' | bb xargs -eSTOP echo
## xargs -e without argument
printf 'a b c\n' | bb xargs -e echo
## xargs eof string on its own line
printf 'a\nSTOP\nb\n' | bb xargs -E STOP echo
## xargs -I replace
printf 'a\nb c\n' | bb xargs -I X echo "<X>" X
## xargs -I attached
printf 'a\nb\n' | bb xargs -IX echo "[X]"
## xargs -I replaces in command name args and many times
printf 'one\n' | bb xargs -I{} echo {}-{}-{}
## xargs -I default string via -i
printf 'one\ntwo\n' | bb xargs -i echo "[{}]"
## xargs -i with attached string
printf 'one\n' | bb xargs -iQ echo "[Q]"
## xargs -I skips leading blanks and empty lines
printf '  a b  \n\n\t\nc\n' | bb xargs -I% echo "[%]"
## xargs -I implies -r
printf '' | bb xargs -I% echo "[%]"; echo "rc=$?"
## xargs -I overlapping replacement
printf 'x\n' | bb xargs -Iaa echo aaa
## xargs -I with the replacement in the command name
printf 'echo\n' | bb xargs -I% % hi
## xargs -I no replacement string in the command
printf 'a\nb\n' | bb xargs -I% echo fixed
## xargs -I with -0
printf 'a b\0c\0' | bb xargs -0 -I% echo "[%]"
## xargs -I with -n is ignored
printf 'a\nb\n' | bb xargs -n2 -I% echo "[%]"
## xargs -I with no final newline
printf 'a\nb' | bb xargs -I% echo "[%]"
## xargs -I quotes are not processed
printf "'a b'\n" | bb xargs -I% echo "[%]"
## xargs -I and -i later wins
printf 'a\n' | bb xargs -I X -i echo "X {}"
## xargs -i and -I later wins
printf 'a\n' | bb xargs -i -I X echo "X {}"
## xargs -e and -E later wins
printf 'a STOP b\n' | bb xargs -E STOP -e echo
## xargs -a file
printf 'a b\nc\n' > list; bb xargs -a list echo
## xargs -a missing file
bb xargs -a nofile echo; echo "rc=$?"
## xargs -a with stdin ignored
printf 'a\n' > list; printf 'zzz\n' | bb xargs -a list echo
## xargs exit status 1-125 gives 123
printf 'a b\n' | bb xargs -n1 sh -c 'exit 3'; echo "rc=$?"
## xargs continues after exit 1
printf 'a b c\n' | bb xargs -n1 sh -c 'echo "$0"; exit 1'; echo "rc=$?"
## xargs exit 255 aborts
printf 'a b c\n' | bb xargs -n1 sh -c 'echo "$0"; exit 255'; echo "rc=$?"
## xargs command not found
printf 'a\n' | bb xargs /nonexistent/cmd; echo "rc=$?"
## xargs command not found in PATH
printf 'a\n' | bb xargs no_such_command_xyz; echo "rc=$?"
## xargs command not executable
: > noexec; printf 'a\n' | bb xargs ./noexec; echo "rc=$?"
## xargs directory as command
mkdir d; printf 'a\n' | bb xargs ./d; echo "rc=$?"
## xargs command killed by a signal
printf 'a\n' | bb xargs sh -c 'kill -9 $$'; echo "rc=$?"
## xargs command killed by SIGTERM
printf 'a\n' | bb xargs sh -c 'kill -15 $$'; echo "rc=$?"
## xargs -P parallel
printf '1\n2\n3\n4\n' | bb xargs -n1 -P2 sh -c 'echo "$0"' | sort
## xargs -P 0
printf '1\n2\n3\n4\n5\n6\n' | bb xargs -n1 -P0 sh -c 'echo "$0"' | sort
## xargs -P exit status
printf '1\n2\n3\n' | bb xargs -n1 -P3 sh -c 'exit 1'; echo "rc=$?"
## xargs -P waits for all children
printf '1\n2\n' | bb xargs -n1 -P2 sh -c 'sleep 0.2; echo "$0"' | sort; echo done
## xargs -P with failure of a command
printf '1\n2\n' | bb xargs -n1 -P2 /nonexistent/cmd; echo "rc=$?"
## xargs -P bad number
printf '1\n' | bb xargs -P x echo; echo "rc=$?"
## xargs -P with 255
printf '1\n2\n3\n' | bb xargs -n1 -P2 sh -c 'exit 255'; echo "rc=$?"
## xargs -x is accepted
printf 'a b\n' | bb xargs -x echo
## xargs -x with -n
printf 'a b c\n' | bb xargs -x -n2 echo
## xargs -p without a terminal
printf 'a\n' | bb xargs -p echo; echo "rc=$?"
## xargs -o without a terminal
printf 'a\n' | bb xargs -o echo; echo "rc=$?"
## xargs child reads no stdin input
printf 'a\nb\n' | bb xargs -n1 sh -c 'cat >/dev/null; echo "$0"'
## xargs unknown option
bb xargs -z echo; echo "rc=$?"
## xargs --help
bb xargs --help; echo "rc=$?"
## xargs options stop at the command
printf 'a\n' | bb xargs echo -n; echo
## xargs -- ends options
printf 'a\n' | bb xargs -- echo -n; echo
## xargs large input in chunks
seq 1 20000 | bb xargs echo | wc -l
## xargs large input chunk sizes
seq 1 20000 | bb xargs echo | awk '{print NF}' | sort -n | uniq -c
## xargs large input with -s
seq 1 2000 | bb xargs -s 100 echo | wc -l
## xargs word split across the buffer boundary
seq 1 8000 | tr '\n' ' ' | bb xargs sh -c 'echo $#; echo "$@" | md5sum'
## xargs very long argument
head -c 20000 /dev/zero | tr '\0' 'a' | bb xargs sh -c 'echo ${#1}'
## xargs argument longer than the buffer
head -c 40000 /dev/zero | tr '\0' 'a' | bb xargs sh -c 'echo ${#1}'; echo "rc=$?"
## xargs argument longer than the buffer after others
(echo a; head -c 40000 /dev/zero | tr '\0' 'b') | bb xargs sh -c 'echo $#'; echo "rc=$?"
## xargs with the command's own fixed arguments
printf 'x y\n' | bb xargs printf '%s-%s\n' first
## xargs tab and vertical whitespace
printf 'a\tb\vc\fd\re\n' | bb xargs -n1 printf '[%s]\n'
## xargs non-ASCII bytes
printf '\xc3\xa9 \xff\n' | bb xargs -n1 printf '%s\n' | od -c
## xargs -n with last partial
printf '1 2 3 4 5\n' | bb xargs -n 2 echo
## xargs -E with -n
printf 'a b c STOP d e\n' | bb xargs -n2 -E STOP echo
## xargs -r with -0
printf '' | bb xargs -0r echo x; echo "rc=$?"
## xargs -t with -I
printf 'a\nb\n' | bb xargs -t -I% echo "%"
## xargs -t quoting in the trace
printf 'a\n' | bb xargs -t echo "x y"
## xargs stdin is dash file
printf 'a\n' > list; bb xargs echo < list
## xargs closed stdin
bb xargs echo <&-; echo "rc=$?"
## xargs tail of buffer with quote state
printf "'a b'\n'c d'\n" | bb xargs -n1 -s 20 printf '[%s]\n'
## xargs leaves unread input for the next reader of a seekable stdin
printf '1\n2\n3\n' > in; (bb xargs -n1 sh -c 'echo "$0"; exit 255'; echo ---; cat) < in; echo "rc=$?"
## xargs child reads the rest of a seekable stdin
printf '1\n2\n3\n' > in; bb xargs -n1 sh -c 'echo "got $0"; cat' < in
