## test no arguments
bb test; echo "rc=$?"; bb '[' ']'; echo "rc=$?"; bb '[[' ']]'; echo "rc=$?"
## test one argument
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run a; run ''; run 0; run -n; run -z; run '!'; run '('; run ')'; run -f; run -e; run -a; run -o; run =
## test missing closing bracket
bb '[' a; echo "rc=$?"; bb '[' ; echo "rc=$?"; bb '[' a ']]'; echo "rc=$?"; bb '[[' a ']'; echo "rc=$?"; bb '[[' a; echo "rc=$?"; bb '[[' ; echo "rc=$?"; bb '[' a b; echo "rc=$?"
## test bracket as lone operand
bb '[' ']' ']'; echo "rc=$?"; bb '[' ']' = ']' ']'; echo "rc=$?"; bb '[[' ']]' = ']]' ']]'; echo "rc=$?"; bb test ']' ; echo "rc=$?"
## test string unary
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run -z ''; run -z a; run -n ''; run -n a; run -z -z; run -n -n; run -z '!'; run -n '('; run -n ' ' 
## test string binary
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run a = a; run a = b; run a == a; run a == b; run a != a; run a != b; run '' = ''; run a = ''; run a '<' b; run b '<' a; run a '>' b; run b '>' a; run a '<' a; run abc '<' abd; run 10 '<' 9; run B '<' a
## test string compare bytes
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run "$(printf '\377')" '>' a; run "$(printf '\200')" '<' "$(printf '\201')"; run 'é' '>' z
## test integer comparisons
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run 1 -eq 1; run 1 -eq 2; run 1 -ne 2; run 1 -ne 1; run 2 -gt 1; run 1 -gt 2; run 2 -ge 2; run 1 -ge 2; run 1 -lt 2; run 2 -lt 1; run 2 -le 2; run 3 -le 2
## test integer formats
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run ' 5' -eq 5; run '5 ' -eq 5; run +5 -eq 5; run -5 -lt 0; run 007 -eq 7; run 0x10 -eq 16; run 5 -eq 5.0; run '' -eq 0; run a -eq 0; run 5 -eq ''; run '- 5' -eq -5; run '5 5' -eq 5
## test integer limits
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run 9223372036854775807 -gt 0; run 9223372036854775808 -gt 0; run -9223372036854775808 -lt 0; run -9223372036854775809 -lt 0; run 99999999999999999999 -gt 0; run 9223372036854775807 -eq 9223372036854775807
## test file existence and types
mkdir d; : > f; ln -s f l; ln -s nowhere dl; mkfifo p; run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
for op in -e -f -d -h -L -p -S -b -c -s -r -w -x -u -g -k -O -G; do for n in f d l dl p nofile /dev/null /dev/zero; do echo "== $op $n"; run $op $n; done; done
## test file size
printf 'x' > one; : > zero; run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; }
run -s one; run -s zero; run -s nofile; run -s .
## test file permission bits
for m in 000 400 200 100 600 700 755 644 4755 2755 1755 7777; do : > f$m; chmod $m f$m; done; run() { bb test "$@" 2>&1; echo "test rc=$?"; }
for m in 000 400 200 100 600 700 755 644 4755 2755 1755 7777; do echo "== $m"; for op in -r -w -x -u -g -k; do run $op f$m; done; done; chmod 600 f*
## test file permission on directories
mkdir d1 d2 d3; chmod 000 d1; chmod 500 d2; chmod 700 d3; run() { bb test "$@" 2>&1; echo "test rc=$?"; }
for d in d1 d2 d3; do for op in -r -w -x -d; do run $op $d; done; done; chmod 700 d1 d2
## test file newer older same
: > a; : > b; touch -d '2020-01-01 00:00:00' a; touch -d '2021-01-01 00:00:00' b; ln b b2; ln -s b bl; run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; }
run a -nt b; run b -nt a; run a -ot b; run b -ot a; run a -nt nofile; run nofile -nt a; run nofile -ot a; run a -ot nofile; run nofile -ot nofile2; run nofile -nt nofile2; run b -ef b2; run b -ef bl; run a -ef b; run b -ef b; run nofile -ef nofile; run a -ef nofile; run a -nt a; run a -ot a
## test file -t
run() { bb test "$@" 2>&1; echo "test rc=$?"; }
run -t 0 < /dev/null; run -t 1 > /dev/null; run -t 2 2>/dev/null; run -t 99; run -t x; run -t ''; run -t -1; run -t 4294967296; run -t 9999999999999999999; run -t; run -t 0 1
## test not operator
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run '!' a; run '!' ''; run '!' '!' a; run '!' '!' ''; run '!' -n a; run '!' -z a; run '!' a = a; run '!' a = b; run '!' 1 -lt 2; run '!' '!' '!' a; run '!' ; run a -a '!'; run a -o '!' 
## test not with three args
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run '!' a b; run '!' a = a; run '!' -n ''; run '!' '!' a; run a = '!'; run '!' = '!'; run '!' = a
## test and or
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run a -a b; run a -a ''; run '' -a b; run '' -o b; run a -o ''; run '' -o ''; run a -a b -a c; run '' -o '' -o c; run a -o b -a ''; run '' -a b -o c; run a -a '' -o c
## test and or with comparisons
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run 1 -lt 2 -a 3 -gt 2; run 1 -lt 2 -a 3 -lt 2; run 1 -gt 2 -o 3 -gt 2; run 1 -gt 2 -o 3 -lt 2; run a = a -a b = b; run a = a -a b = c; run a = b -o b = b; run '!' a = b -a c = c
## test bash and or in [[
bb '[[' a '&&' b ']]'; echo "rc=$?"; bb '[[' a '&&' '' ']]'; echo "rc=$?"; bb '[[' '' '||' b ']]'; echo "rc=$?"; bb '[[' '' '||' '' ']]'; echo "rc=$?"; bb '[[' a -a b ']]' 2>&1; echo "rc=$?"; bb '[[' a -o b ']]' 2>&1; echo "rc=$?"; bb '[' a '&&' b ']' 2>&1; echo "rc=$?"; bb '[' a '||' b ']' 2>&1; echo "rc=$?"; bb test a '&&' b 2>&1; echo "rc=$?"
## test double bracket glob match
bb '[[' abc == 'a*' ']]'; echo "rc=$?"; bb '[[' abc = 'a?c' ']]'; echo "rc=$?"; bb '[[' abc == 'x*' ']]'; echo "rc=$?"; bb '[[' abc != 'a*' ']]'; echo "rc=$?"; bb '[[' abc != 'x*' ']]'; echo "rc=$?"; bb '[[' abc == '[a-c]bc' ']]'; echo "rc=$?"; bb '[[' 'a*' == 'a\*' ']]'; echo "rc=$?"; bb '[[' '' == '' ']]'; echo "rc=$?"; bb '[[' '' == '*' ']]'; echo "rc=$?"; bb '[' abc == 'a*' ']'; echo "rc=$?"; bb test abc = 'a*'; echo "rc=$?"
## test double bracket regex
bb '[[' abc =~ 'b' ']]'; echo "rc=$?"; bb '[[' abc =~ '^a.c$' ']]'; echo "rc=$?"; bb '[[' abc =~ 'x' ']]'; echo "rc=$?"; bb '[[' abc =~ '(' ']]'; echo "rc=$?"; bb '[[' abc =~ '*' ']]'; echo "rc=$?"; bb '[[' abc =~ 'a|x' ']]'; echo "rc=$?"; bb '[[' 'a b' =~ 'a b' ']]'; echo "rc=$?"; bb '[[' abc =~ '' ']]'; echo "rc=$?"; bb '[' abc =~ b ']' 2>&1; echo "rc=$?"; bb test abc =~ b 2>&1; echo "rc=$?"
## test double bracket numbers
bb '[[' 1 -lt 2 ']]'; echo "rc=$?"; bb '[[' 2 -lt 1 ']]'; echo "rc=$?"; bb '[[' a -lt 1 ']]' 2>&1; echo "rc=$?"; bb '[[' -n a ']]'; echo "rc=$?"; bb '[[' -z a ']]'; echo "rc=$?"
## test parentheses
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run '(' a ')'; run '(' '' ')'; run '(' a = a ')'; run '(' a = b ')'; run '(' -n a ')'; run '(' ')' ; run '(' a; run a ')'; run '(' '(' a ')' ')'; run '(' a -a b ')' -o c; run '!' '(' a = b ')'; run '(' '!' a ')'; run '(' '!' ')'; run '(' a = a ')' -a '(' b = b ')'; run '(' a = a ')' -a '(' b = c ')' 
## test parentheses special cases
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run '(' = '('; run ')' = ')'; run '(' = ')'; run '(' '!' -e ')'; run '(' -n x ')'; run '(' x ')'; run '(' ')' = ')'; run '(' '(' ')' ')' 
## test paren stripping four args
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run '(' a = a ')'; run '(' -f nofile ')'; run '(' -n '' ')'; run '(' '' ')' ; run '!' '(' a ')' 
## test missing operand errors
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run a = ; run -f; run 1 -lt; run a -a; run a -o; run -a a; run -o a; run a b; run a b c; run a b c d; run a = b c; run 1 -lt 2 3; run -n a b; run '(' a b ')' 
## test unknown operand
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run 3 -lt 5 6; run -t 1 2; run a = a b; run a b c d e; run -f a b
## test syntax errors
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run -eq 1; run 1 -eq; run 1 -eq 2 -eq 3; run a -eq b; run 1 -xx 2; run '(' a b c ')'; run '(' a = b; run a = b ')'; run '!' '!' ; run ')' ')' ; run -x -x -x
## test dash operators as operands
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run -f -f; run -n -f; run -z -f; run -f = -f; run -a = -a; run -o -a -o; run -o = -o -a x = x; run ! = !; run -e -e -e
## test equals and not equals as unary operands
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run = ; run = =; run = = =; run == ; run != ; run '<'; run '>'; run '<' '<' '<'; run -eq; run -eq -eq -eq
## test numeric strings as strings
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run 01 = 1; run 01 -eq 1; run 1.0 = 1; run ' 1' = 1
## test empty arguments
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run '' = ''; run '' != ''; run '' -a ''; run '' -o ''; run '' '' ''; run -n '' ''; run '' -eq 0; run '' = '' = ''; run '' '' '' ''; run -z '' -a -z ''; run '' '!' ''; run '!' '' ''; run ''  -o -n x
## test long chains
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run a -a b -a c -a d -a e -a f; run '' -o '' -o '' -o '' -o f; run a -a '' -o b -a c -o ''; run 1 -eq 1 -a 2 -eq 2 -a 3 -eq 3 -a 4 -eq 4; run '(' 1 -eq 1 ')' -a '(' 2 -eq 2 ')' -a '(' 3 -eq 4 ')' 
## test glob not expanded in test
touch a.c b.c; bb '[' '*.c' = '*.c' ']'; echo "rc=$?"; bb '[[' a.c == '*.c' ']]'; echo "rc=$?"
## test messages use the invoked name
bb test -x -y 2>&1; bb '[' -x -y ']' 2>&1; bb '[[' -x -y ']]' 2>&1; bb test 1 -eq 2>&1; bb '[' 1 -eq a ']' 2>&1; bb '[' '(' ']' 2>&1
## test options are not special
run() { bb test "$@" 2>&1; echo "test rc=$?"; bb '[' "$@" ']' 2>&1; echo "[ rc=$?"; bb '[[' "$@" ']]' 2>&1; echo "[[ rc=$?"; }
run --help; run -h; run --version; run -- ; run -- a; run '--' = '--' 
## test to /dev/full
bb test a > /dev/full; echo "rc=$?"; bb test a b c > /dev/full 2>&1; echo "rc=$?"
## test symlink loop
ln -s l2 l1; ln -s l1 l2; run() { bb test "$@" 2>&1; echo "test rc=$?"; }; run -e l1; run -L l1; run -h l1; run -f l1; run -d l1; run -r l1
## test device and special files
run() { bb test "$@" 2>&1; echo "test rc=$?"; }; run -c /dev/null; run -b /dev/null; run -c /dev/zero; run -r /dev/null; run -w /dev/null; run -x /dev/null; run -d /dev; run -d /dev/null; run -p /dev/null; run -S /dev/log; run -e /proc/self; run -d /proc/self; run -L /proc/self; run -x /bin/sh; run -x /etc/passwd; run -r /etc/shadow
## test directories and trailing slash
mkdir d; : > f; run() { bb test "$@" 2>&1; echo "test rc=$?"; }; run -d d/; run -d d/.; run -f f/; run -e f/; run -d .; run -d ..; run -e ''; run -d ''; run -f /
## test group member and owner checks
run() { bb test "$@" 2>&1; echo "test rc=$?"; }; : > f; run -O f; run -G f; run -O /; run -G /; run -O /etc/passwd; run -G /etc/passwd; run -O nofile; run -G nofile
## test root permission rules
run() { bb test "$@" 2>&1; echo "test rc=$?"; }; : > f; chmod 000 f; run -r f; run -w f; run -x f; chmod 100 f; run -x f; chmod 010 f; run -x f; chmod 001 f; run -x f; chmod 600 f
