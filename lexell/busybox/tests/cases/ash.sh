## ash -c runs a command
bb ash -c 'echo hi; exit 3'; echo "rc=$?"
## ash -c with arguments sets $0 and $@
bb ash -c 'echo "$0 $1 $2 $#"' zero one two; echo "rc=$?"
## ash -c without an argument
bb ash -c; echo "rc=$?"
## ash -c with an empty command
bb ash -c ''; echo "rc=$?"
## ash -s reads commands from stdin and sets parameters
printf 'echo "$1 $2 $#"\n' | bb ash -s a b; echo "rc=$?"
## ash -sc runs only the command
printf 'echo from stdin\n' | bb ash -sc 'echo "$-"'; echo "rc=$?"
## ash reads a script file
printf 'echo script "$0" "$@"\nexit 4\n' > s.sh; bb ash s.sh x y; echo "rc=$?"
## ash script that does not exist
bb ash nosuch.sh; echo "rc=$?"
## ash script is a directory
mkdir d; bb ash d; echo "rc=$?"
## ash stdin script
printf 'echo one\necho two\n' | bb ash; echo "rc=$?"
## ash invalid option
bb ash -Z -c 'echo x'; echo "rc=$?"
## ash invalid long option
bb ash -o nosuch -c 'echo x'; echo "rc=$?"
## ash -o shows the options
bb ash -o | head -30
## ash +o shows the options as commands
bb ash +o | head -30
## ash set -o and set +o
bb ash -c 'set -o errexit; set -o | grep errexit; set +o errexit; set -o | grep errexit'
## ash -e stops at the first failure
bb ash -e -c 'echo a; false; echo b'; echo "rc=$?"
## ash -e is not triggered in conditions
bb ash -e -c 'if false; then :; fi; false || echo ok; ! false; echo end'; echo "rc=$?"
## ash -x traces commands
bb ash -x -c 'a=1; echo "x y" $a; for i in 1 2; do :; done' 2>&1
## ash -x with PS4 and functions
bb ash -c 'PS4="+ $LINENO: "; set -x; f() { echo in f; }; f; set +x; echo done' 2>&1
## ash -x on a here document and redirection
bb ash -xc 'cat <<EOF >out
hi
EOF
cat out' 2>&1
## ash -n only checks syntax
bb ash -n -c 'echo should not run'; echo "rc=$?"
## ash -n reports a syntax error
bb ash -n -c 'if then'; echo "rc=$?"
## ash -u fails on unset variables
bb ash -u -c 'echo $nosuch'; echo "rc=$?"
## ash -u allows $@ and $*
bb ash -u -c 'echo "$@" "$*"; echo ok'; echo "rc=$?"
## ash -f disables globbing
touch a b; bb ash -f -c 'echo *'; bb ash -c 'echo *'
## ash -C refuses to overwrite files
echo x > f; bb ash -C -c 'echo y > f'; echo "rc=$?"; cat f; bb ash -C -c 'echo y >| f'; cat f
## ash -v echoes input
printf 'echo a\necho b\n' > s.sh; bb ash -v s.sh 2>&1
## ash -a exports assigned variables
bb ash -a -c 'v=exp; bb ash -c "echo \$v"'
## ash -h and hashing
bb ash -c 'set -o | grep -i hash; hash -r; hash; echo rc=$?'
## ash -l is a login shell and reads the profile
printf 'echo home profile\n' > .profile; HOME=$PWD bb ash -l -c 'echo cmd'; echo "rc=$?"
## ash argv[0] starting with a dash is a login shell
printf 'echo home profile\n' > .profile; mkdir -p l; ln -s "$BB_LINKS/ash" l/-ash; HOME=$PWD l/-ash -c 'echo cmd; echo "$0"'; echo "rc=$?"; rm -r l
## ash ENV is read only when interactive
printf 'echo env ran\n' > envf; ENV=envf bb ash -c 'echo cmd'; echo "rc=$?"
## ash -i without a terminal
printf 'echo hi\nexit 5\n' | bb ash -i 2>&1; echo "rc=$?"
## ash -i prints prompts on stderr
printf 'echo hi\n' | PS1='P> ' bb ash -i 2>&1; echo "rc=$?"
## ash $- reports the options
bb ash -c 'echo "$-"'; bb ash -eu -c 'echo "$-"'; bb ash -x -c 'echo "$-"' 2>/dev/null
## ash $0 $$ $PPID and SHLVL
bb ash -c 'echo "$0"; [ "$$" -gt 0 ] && echo pid; [ "$PPID" -gt 0 ] && echo ppid; echo "$SHLVL"'
## ash SHLVL increases in nested shells
SHLVL=3 bb ash -c 'echo $SHLVL; bb ash -c "echo \$SHLVL"' 2>&1
## ash PWD and OLDPWD
mkdir sub; bb ash -c 'echo "$PWD" | sed "s#$(pwd -P)#P#"; cd sub; echo "${PWD##*/}"; cd - ; echo "${OLDPWD##*/}"' 2>&1
## ash exit status of the last command
bb ash -c 'false'; echo "rc=$?"; bb ash -c 'true'; echo "rc=$?"; bb ash -c 'exit 300'; echo "rc=$?"; bb ash -c 'exit -1'; echo "rc=$?"
## ash exit with a bad argument
bb ash -c 'exit abc'; echo "rc=$?"
## ash command not found
bb ash -c 'nosuchcmd; echo "rc=$?"; echo ok'; echo "rc=$?"
## ash command not found at top level
bb ash -c 'nosuchcmd'; echo "rc=$?"
## ash not executable
: > nx; bb ash -c './nx'; echo "rc=$?"; chmod 755 nx; bb ash -c './nx'; echo "rc=$?"
## ash executing a directory
mkdir dd; bb ash -c './dd'; echo "rc=$?"
## ash script without a shebang is run by the shell
printf 'echo plain script "$1"\n' > p; chmod 755 p; bb ash -c './p arg'; echo "rc=$?"
## ash syntax errors in a script
printf 'echo before\nif true; then\necho x\n' > s.sh; bb ash s.sh; echo "rc=$?"
## ash syntax error messages
for c in 'echo (' 'echo )' 'fi' 'done' 'esac' 'if true; fi' 'case x in' 'for' 'for a in' 'while' 'echo &&' '| x' 'echo "unterminated' "echo 'unterminated" '${' '$(' '`' 'a=(1)' '>' 'f() {' 'echo ${a b}' 'echo $((1+))' '{ echo; ' 'x=1 y'; do bb ash -c "$c" 2>&1; echo "rc=$?"; done
## ash line numbers in errors
printf 'echo 1\n\necho 2 | |\n' > s.sh; bb ash s.sh 2>&1; echo "rc=$?"
## ash errors in functions mention the line
printf 'f() {\n nosuch\n}\nf\n' > s.sh; bb ash s.sh 2>&1; echo "rc=$?"
## ash special builtin errors exit a non-interactive shell
bb ash -c 'readonly x=1; x=2; echo not reached'; echo "rc=$?"
bb ash -c 'set -z 2>/dev/null; echo reached'; echo "rc=$?"
bb ash -c 'exec nosuchcmd; echo not reached'; echo "rc=$?"
bb ash -c 'command exec nosuchcmd; echo not reached'; echo "rc=$?"
bb ash -c 'break 2>/dev/null; echo reached'; echo "rc=$?"
## ash redirection error
bb ash -c 'echo x > /nonexistent/f; echo "rc=$?"'; bb ash -c '< /nonexistent/f cat; echo "rc=$?"'
## ash redirection error on a special builtin
bb ash -c ': > /nonexistent/f; echo not reached'; echo "rc=$?"
## ash redirections
bb ash -c 'echo a > f; echo b >> f; cat f; cat < f; echo c 2>&1 >g; cat g; echo d >&2' 2>&1
## ash fd redirections
bb ash -c 'exec 3>f; echo x >&3; exec 3>&-; cat f; echo y >&3' 2>&1; echo "rc=$?"
## ash redirect duplicates and closes
bb ash -c 'ls /nonexistent 2>&1 | head -1; echo err >&2 2>/dev/null; cat <&0 </dev/null; echo ok'
## ash here documents
bb ash -c 'a=1; cat <<EOF
v=$a $(echo sub) `echo bq` \$x
EOF
cat <<"EOF"
v=$a $(echo sub)
EOF
cat <<-EOF
	tab stripped
	EOF
cat <<EOF1 <<EOF2
one
EOF1
two
EOF2'
## ash here document with a missing terminator
printf 'cat <<EOF\nline\n' > s.sh; bb ash s.sh 2>&1; echo "rc=$?"
## ash here document in a function and in a loop
bb ash -c 'f() { cat <<EOF
in $1
EOF
}; f one; for i in 1 2; do cat <<E
loop $i
E
done'
## ash large here document
bb ash -c 'cat <<EOF | wc -c
'"$(head -c 70000 /dev/zero | tr '\0' x)"'
EOF'
## ash here string and bash-style redirections
bb ash -c 'cat <<< "here string"; echo to both &> f; cat f'
## ash process substitution
bb ash -c 'cat <(echo one) <(echo two)' 2>&1
## ash noclobber and >|
echo x > f; bb ash -c 'set -C; echo y > f; echo "rc=$?"; echo z >| f; cat f'
## ash read from a closed descriptor
bb ash -c 'exec 0<&-; read x; echo "rc=$?"'
## ash pipes and pipefail
bb ash -c 'false | true; echo "rc=$?"; set -o pipefail; false | true; echo "rc=$?"; true | false | true; echo "rc=$?"'
## ash pipeline status and negation
bb ash -c '! true; echo "rc=$?"; ! false; echo "rc=$?"; ! false | false; echo "rc=$?"'
## ash and-or lists
bb ash -c 'true && echo a || echo b; false && echo c || echo d; false || false || echo e; true && false || echo f'
## ash subshells and groups
bb ash -c 'x=1; (x=2; echo $x); echo $x; { x=3; }; echo $x; (exit 2); echo $?'
## ash background jobs and wait
bb ash -c 'sleep 0.1 & echo bg; wait; echo "rc=$?"; (exit 3) & wait $!; echo "rc=$?"'
## ash wait with no children and bad pids
bb ash -c 'wait; echo "rc=$?"; wait 99999; echo "rc=$?"; wait abc; echo "rc=$?"' 2>&1
## ash $! and $?
bb ash -c 'true & p=$!; wait $p; [ -n "$p" ] && echo set; false; echo $?; echo $?'
## ash functions
bb ash -c 'f() { echo "f: $1 $#"; return 5; }; f a b; echo "rc=$?"; unset -f f; f; echo "rc=$?"' 2>&1
## ash function recursion and return
bb ash -c 'f() { [ $1 -le 0 ] && return 0; echo $1; f $(($1-1)); }; f 3'
## ash local variables
bb ash -c 'x=g; f() { local x=l y; echo $x ${y-unset}; x=m; }; f; echo $x'
## ash local outside a function
bb ash -c 'local x=1; echo "rc=$?"' 2>&1
## ash function redefinition while running
bb ash -c 'f() { echo one; f() { echo two; }; }; f; f'
## ash return outside a function
bb ash -c 'return 3; echo after'; echo "rc=$?"
## ash return in a sourced file
printf 'echo in; return 7; echo not\n' > inc; bb ash -c '. ./inc; echo "rc=$?"'
## ash dot command
printf 'v=sourced; echo "args: $@"\n' > inc; bb ash -c '. ./inc a b; echo $v'
## ash dot with PATH search and errors
printf 'echo found\n' > inc; PATH=.:$PATH bb ash -c '. inc'; bb ash -c '. nosuchfile; echo not reached'; echo "rc=$?"
## ash dot without a file name
bb ash -c '.'; echo "rc=$?"
## ash source and bash compat
printf 'echo src\n' > inc; bb ash -c 'source ./inc'
## ash eval
bb ash -c 'x="echo hi"; eval $x; eval "a=1; echo \$a"; eval; echo "rc=$?"; eval "exit 4"'; echo "rc=$?"
## ash eval syntax error
bb ash -c 'eval "if"; echo "rc=$?"' 2>&1
## ash exec
bb ash -c 'exec echo replaced; echo not reached'; echo "rc=$?"
## ash exec with redirections only
bb ash -c 'exec 3>f; echo x >&3; exec 3>&-; cat f'
## ash exec -a is not supported
bb ash -c 'exec -a name echo hi' 2>&1; echo "rc=$?"
## ash trap EXIT
bb ash -c 'trap "echo bye" EXIT; echo hi'; echo "rc=$?"
bb ash -c 'trap "echo bye" 0; exit 3'; echo "rc=$?"
bb ash -c 'trap "echo bye; exit 9" EXIT; exit 3'; echo "rc=$?"
## ash trap with signals
bb ash -c 'trap "echo got USR1" USR1; kill -USR1 $$; echo after'
bb ash -c 'trap "echo got TERM" TERM; kill $$; echo after'
bb ash -c 'trap "echo got INT" INT; kill -INT $$; echo after'
## ash trap on a real-time signal
bb ash -c 'trap "echo rt" 34; kill -34 $$; echo after'
bb ash -c 'trap "echo rt" 64; kill -64 $$; echo after'
## ash trap on a real-time signal during read [timeout=30]
(sleep 1.0; echo data) | bb ash -c 'trap "echo rt" 34; (sleep 0.3; kill -34 $$) & read x; echo "rc=$? x=[$x]"; echo after'
## ash real-time signal ignored and untrapped [timeout=30]
bb ash -c 'trap "" 34; kill -34 $$; echo survived; trap - 34; echo reset'
{ bb ash -c 'kill -34 $$; echo after'; } 2>/dev/null; echo "rc=$?"
## ash trap listing and reset
bb ash -c 'trap "echo a" INT; trap "echo b" USR1; trap; trap - INT; trap; trap "" HUP; trap'
## ash trap -p and signal names
bb ash -c 'trap "echo x" EXIT USR2; trap -p; trap -l' | head -20
## ash trap with a bad signal
bb ash -c 'trap "echo x" NOSUCH; echo "rc=$?"; trap "echo x" 9999; echo "rc=$?"' 2>&1
## ash trap ignoring a signal
bb ash -c 'trap "" TERM; kill $$; echo survived; trap - TERM; echo reset'
## ash trap ERR
bb ash -c 'trap "echo ERR \$?" ERR; false; true; false || true; echo end'
bb ash -c 'trap "echo ERR" ERR; f() { false; echo in f; }; f; echo end'
## ash trap DEBUG is not supported
bb ash -c 'trap "echo dbg" DEBUG; echo x' 2>&1
## ash trap in a subshell and command substitution
bb ash -c 'trap "echo parent" EXIT; (echo sub; trap); echo "$(trap)"'
## ash trap runs after the foreground command
bb ash -c 'trap "echo trapped" USR1; sleep 0.3 & kill -USR1 $$; wait; echo done'
## ash signals: kill a child
bb ash -c 'sleep 30 & kill $!; wait $!; echo "rc=$?"' 2>&1
bb ash -c 'sleep 30 & kill -9 $!; wait $!; echo "rc=$?"' 2>&1
## ash a child killed by a signal prints a message
bb ash -c 'bb ash -c "kill -SEGV \$\$"; echo "rc=$?"' 2>&1
bb ash -c 'bb ash -c "kill -TERM \$\$"; echo "rc=$?"' 2>&1
## ash kill builtin
bb ash -c 'kill -l | head -3; kill -l 9; kill -l TERM; kill -0 $$; echo "rc=$?"; kill -s NOSUCH $$; echo "rc=$?"; kill 99999; echo "rc=$?"' 2>&1
## ash kill with job specs
bb ash -c 'set -m; sleep 30 & kill %1; wait; echo "rc=$?"; kill %5; echo "rc=$?"' 2>&1
## ash jobs and job messages in a script with -m
bb ash -m -c 'sleep 0.2 & jobs; wait; jobs; echo done' 2>&1
bb ash -m -c 'sleep 30 & sleep 31 & jobs -l | sed "s/[0-9][0-9]*/N/g"; jobs -p | wc -l; kill %1 %2; wait; echo done' 2>&1
bb ash -m -c 'sleep 30 & kill %1; wait %1; echo "rc=$?"; jobs' 2>&1
## ash fg bg without a terminal
bb ash -m -c 'sleep 0.1 & fg; echo "rc=$?"; bg; echo "rc=$?"; fg %9; echo "rc=$?"' 2>&1
## ash jobs -n -r -s
bb ash -m -c 'sleep 30 & jobs -r | sed "s/[0-9][0-9]*/N/g"; jobs -s; jobs -n; kill %1; wait' 2>&1
## ash wait -n
bb ash -c 'sleep 0.3 & sleep 0.1 & wait -n; echo "rc=$?"; wait' 2>&1
## ash disown is not a builtin
bb ash -c 'disown; echo "rc=$?"' 2>&1
## ash umask
bb ash -c 'umask 022; umask; umask -S; umask u=rwx,g=rx,o=; umask; umask 0777; umask; umask 8; echo "rc=$?"' 2>&1
## ash cd and pwd
mkdir -p a/b; bb ash -c 'cd a/b; pwd; pwd -P; pwd -L; cd ..; pwd; cd /; pwd; cd nosuch; echo "rc=$?"; cd -; echo "rc=$?"' 2>&1 | sed "s#$PWD#CASE#"
## ash cd with CDPATH and symlinks
mkdir -p t/real; ln -s real t/link; bb ash -c 'CDPATH=t cd real; pwd | sed "s#.*/##"; cd; cd t/link; pwd -L | sed "s#.*/##"; pwd -P | sed "s#.*/##"; cd -P ../link; pwd | sed "s#.*/##"' 2>&1
## ash cd to a file and an empty name
: > f; bb ash -c 'cd f; echo "rc=$?"; cd "" ; echo "rc=$?"' 2>&1
## ash cd with too many arguments
bb ash -c 'cd a b; echo "rc=$?"' 2>&1
## ash read
printf 'a b c\n' | bb ash -c 'read x y; echo "[$x][$y]"'
printf 'a b c\n' | bb ash -c 'read -r x; echo "[$x]"'
printf 'a\\\nb\n' | bb ash -c 'read x; echo "[$x]"; read y; echo "rc=$?"'
printf 'a\\\nb\n' | bb ash -c 'read -r x; echo "[$x]"'
printf 'a:b:c\n' | bb ash -c 'IFS=: read x y; echo "[$x][$y]"'
printf 'abc' | bb ash -c 'read x; echo "rc=$? [$x]"'
bb ash -c 'read x </dev/null; echo "rc=$? [$x]"'
## ash read options
printf 'abcdef\n' | bb ash -c 'read -n 3 x; echo "[$x]"'
printf 'a,b\n' | bb ash -c 'read -d , x; echo "[$x]"'
printf 'x y\n' | bb ash -c 'read -a arr 2>&1; echo "rc=$?"'
bb ash -c 'read -t 0.2 x; echo "rc=$?"' 2>&1 < /dev/null
bb ash -c 'sleep 5 | read -t 1 x; echo "rc=$?"' 2>&1
bb ash -c 'read -t abc x; echo "rc=$?"' 2>&1
bb ash -c 'read -p prompt x; echo "rc=$?"' 2>&1 </dev/null
bb ash -c 'read -s x; echo "rc=$?"' 2>&1 </dev/null
bb ash -c 'read -u 5 x; echo "rc=$?"' 2>&1 </dev/null
bb ash -c 'read 1x; echo "rc=$?"' 2>&1 </dev/null
bb ash -c 'read; echo "rc=$? [$REPLY]"' 2>&1 <<< "reply line"
## ash read with a here document and many fields
bb ash -c 'read a b c <<EOF
1 2 3 4 5
EOF
echo "[$a][$b][$c]"'
## ash ulimit
bb ash -c 'ulimit -n; ulimit -c; ulimit -Sn; ulimit -Hn >/dev/null; echo "rc=$?"'
bb ash -c 'ulimit -n 64; ulimit -n; ulimit -n 1000000; echo "rc=$?"' 2>&1
bb ash -c 'ulimit -a' | sed 's/[0-9][0-9]*$/N/' | head -20
bb ash -c 'ulimit -x; echo "rc=$?"; ulimit -n abc; echo "rc=$?"; ulimit -n unlimited; echo "rc=$?"' 2>&1
bb ash -c 'ulimit -f 100; ulimit -f; ulimit -c 0; ulimit -c; ulimit -s; echo "rc=$?"' 2>&1 | sed 's/^[0-9]\{5,\}$/BIG/'
bb ash -c 'ulimit -t unlimited; ulimit -t; ulimit -v unlimited; ulimit -v' 2>&1
## ash times
bb ash -c 'times' | sed 's/[0-9]*m[0-9.]*s/T/g'
## ash type, command -v and -V
bb ash -c 'type echo; type cd; type nosuch; echo "rc=$?"; f() { :; }; type f; alias a=b; type a; command -v echo; command -v nosuch; echo "rc=$?"; command -V echo; command -V f; command -V a; command -v if' 2>&1
## ash type finds files in PATH
mkdir bin; printf '#!/bin/sh\n' > bin/prog; chmod +x bin/prog; PATH=$PWD/bin bb ash -c 'type prog | sed "s#$PWD#CASE#"; command -v prog | sed "s#$PWD#CASE#"; hash; hash -r; hash; echo "rc=$?"' 2>&1
## ash hash
mkdir bin; printf '#!/bin/sh\necho prog\n' > bin/prog; chmod +x bin/prog; PATH=$PWD/bin bb ash -c 'hash prog; hash | sed "s#$PWD#CASE#"; prog; hash -v prog 2>&1 | sed "s#$PWD#CASE#"; hash nosuch; echo "rc=$?"; hash -r; hash; echo "rc=$?"' 2>&1
## ash command builtin
bb ash -c 'echo() { printf "func\n"; }; echo x; command echo x; command -p ls / >/dev/null; echo "rc=$?"; command; echo "rc=$?"' 2>&1
## ash command skips functions and special builtin errors
bb ash -c 'exit() { echo func exit; }; command exit 3; echo not reached'; echo "rc=$?"
bb ash -c 'command set -z; echo "rc=$?"' 2>&1
## ash alias and unalias
bb ash -c 'alias ll="echo long"; alias; ll; alias ll; unalias ll; alias ll; echo "rc=$?"; unalias nosuch; echo "rc=$?"; alias -p; alias a=b c=d; alias; unalias -a; alias; echo end' 2>&1
## ash alias expansion in a script
printf 'alias e="echo aliased"\ne one\nalias e2="e two"\ne2\n' > s.sh; bb ash s.sh
## ash alias with a trailing blank
bb ash -c 'alias e="echo "; alias w=world; eval "e w"'
## ash set and positional parameters
bb ash -c 'set a b c; echo $# $1 $3; shift; echo $# $1; shift 5; echo "rc=$?"; set --; echo $#; set -- -x; echo $1; set -- a "b c"; for i in "$@"; do echo "[$i]"; done' 2>&1
## ash set with no arguments lists variables
bb ash -c 'a=1; b="x y"; set | grep -E "^(a|b)="'
## ash set -o options
bb ash -c 'set -o noglob; echo *; set +o noglob; set -o nounset; echo $x' 2>&1; echo "rc=$?"
bb ash -c 'set -o vi; echo "rc=$?"; set -o emacs; echo "rc=$?"; set -o posix; echo "rc=$?"' 2>&1
## ash shift errors
bb ash -c 'shift abc; echo "rc=$?"; set a; shift 2; echo "rc=$?"; shift -1; echo "rc=$?"' 2>&1
## ash unset
bb ash -c 'x=1; unset x; echo "[${x-unset}]"; f() { :; }; unset -f f; unset -v x; unset 1x; echo "rc=$?"; readonly r=1; unset r; echo "rc=$?"; unset PATH; echo "rc=$?"' 2>&1
## ash export and readonly
bb ash -c 'export A=1 B; readonly C=2; export -p | grep -E " (A|B|C)(=|$)"; readonly -p | grep " C="; export A; unset A; export -n B; echo "rc=$?"' 2>&1
bb ash -c 'readonly x=1; x=2; echo "rc=$?"' 2>&1
bb ash -c 'readonly x=1; (x=2; echo sub) 2>&1; echo "rc=$?"; readonly x; export 1a; echo "rc=$?"' 2>&1
## ash assignment before commands
bb ash -c 'x=1 bb ash -c "echo \$x"; x=1; x=2 :; echo $x; x=3 true; echo $x; f() { echo $x; }; x=4 f; echo $x' 2>&1
## ash assignment before special builtins persists
bb ash -c 'x=1 :; echo "[$x]"; y=2 eval :; echo "[$y]"; z=3 true; echo "[$z]"; w=4 f=x command :; echo "[$w]"'
## ash variable expansions
bb ash -c 'v=hello; echo ${v} ${v:-d} ${u:-d} ${v:+alt} ${u:+alt} ${#v} ${v#he} ${v##h*l} ${v%lo} ${v%%l*} ${u=assigned} $u ${v:1:3} ${v:1} ${v: -2}' 2>&1
## ash variable expansion errors
bb ash -c 'echo ${u:?missing}; echo not reached'; echo "rc=$?"
bb ash -c 'echo ${u?}; echo not reached'; echo "rc=$?"
bb ash -c 'echo ${1x}' 2>&1; echo "rc=$?"
bb ash -c 'echo ${!x}' 2>&1; echo "rc=$?"
## ash bash-compat expansions
bb ash -c 'v=hello; echo ${v/l/L} ${v//l/L} ${v/#h/H} ${v/%o/O} ${v^} ${v^^} ${v,,} ${v:0:2}'
## ash special parameters
bb ash -c 'set a "b c" d; echo "$*"; echo "$@"; IFS=:; echo "$*"; echo $*; echo "$#" $$ | wc -w; echo $-; echo ${#@} ${#*}' 2>&1
## ash field splitting
bb ash -c 'x="a  b   c"; set -- $x; echo $#; IFS=" b"; set -- $x; echo $#; IFS=; set -- $x; echo $#; IFS=":"; y=":a::b:"; set -- $y; echo $#; for i in $y; do echo "[$i]"; done'
## ash quoting
bb ash -c "echo 'a b' \"c d\" e\\ f \"\\\$x\" '\$x' \"\\\\\" \"a\\\"b\" \$'tab\\there' \$'\\x41\\101\\n' \"\`echo q\`\""
## ash tilde expansion
HOME=/home/x bb ash -c 'echo ~ ~/a ~root "~" x=~ y=~/z:~/w; a=~; echo $a; echo ~+ | sed "s#$(pwd)#P#"; echo ~nosuchuser'
## ash arithmetic
bb ash -c 'echo $((1+2*3)) $((7/2)) $((7%3)) $((-5/2)) $((2**10)) $((1<<4)) $((0xff)) $((010)) $((1?2:3)) $((5>3&&2>1)) $((!0)) $((~0)); x=5; echo $((x++)) $x $((++x)) $((x+=3)) $x'
## ash arithmetic errors
bb ash -c 'echo $((1/0))' 2>&1; echo "rc=$?"
bb ash -c 'echo $((1+))' 2>&1; echo "rc=$?"
bb ash -c 'echo $((a b))' 2>&1; echo "rc=$?"
bb ash -c 'echo $((09))' 2>&1; echo "rc=$?"
bb ash -c 'echo $(( 1 + ' 2>&1; echo "rc=$?"
bb ash -c 'echo $((x=1, x+1)) $((RANDOM>=0)) $(( 1 == 1.5 ))' 2>&1; echo "rc=$?"
## ash let
bb ash -c 'let "a=1+2" b=a*2; echo $a $b; let 0; echo "rc=$?"; let; echo "rc=$?"' 2>&1
## ash RANDOM, SECONDS and LINENO
bb ash -c 'a=$RANDOM; b=$RANDOM; [ "$a" != "$b" ] && echo differ; [ "$RANDOM" -lt 32768 ] && echo range; echo $LINENO; echo $LINENO; RANDOM=5; x=$RANDOM; RANDOM=5; [ $x = $RANDOM ] && echo seeded' 2>&1
## ash EPOCHSECONDS and HOSTNAME
bb ash -c '[ "$EPOCHSECONDS" -gt 1000000 ] && echo epoch; [ -n "$HOSTNAME" ] && echo host; [ "$EPOCHREALTIME" != "" ] && echo real' 2>&1
## ash command substitution
bb ash -c 'echo $(echo a; echo b) "$(echo "x  y")" `echo bq` $(exit 3); echo "rc=$?"; x=$(exit 4); echo "rc=$?"; echo "$(printf "a\n\n\n")|"; echo $(echo $(echo nested))'
## ash command substitution does not change the shell
bb ash -c 'x=1; echo $(x=2; echo $x); echo $x; echo $(cd /; pwd); pwd | wc -l'
## ash command substitution with here document and syntax error
bb ash -c 'echo $(cat <<EOF
inner
EOF
)'; bb ash -c 'echo $(echo (' 2>&1; echo "rc=$?"
## ash pathname expansion
mkdir -p g/sub; touch g/a.txt g/b.txt g/.hidden g/sub/c.txt; bb ash -c 'cd g; echo *; echo .*; echo *.txt; echo [ab].txt; echo ?.txt; echo */c.txt; echo nomatch*; echo "*"; echo \*; echo sub/*; echo [!a]*; echo *.nosuch'
## ash glob special cases
mkdir g; touch g/a g/b; bb ash -c 'cd g; echo [a-b] [[:alpha:]] [^a] a* */ ./*; set -f; echo *; set +f; echo \[a-b\]; echo {a,b}'
## ash for loops
bb ash -c 'for i in 1 2 3; do echo $i; done; for i; do echo "arg $i"; done; for i in; do echo never; done; for i in a b; do for j in x y; do echo $i$j; done; done' 2>&1
## ash for with bad names
bb ash -c 'for 1x in a; do :; done' 2>&1; echo "rc=$?"
## ash while and until
bb ash -c 'i=0; while [ $i -lt 3 ]; do echo $i; i=$((i+1)); done; until [ $i -le 0 ]; do i=$((i-1)); done; echo $i; while false; do :; done; echo "rc=$?"'
## ash break and continue
bb ash -c 'for i in 1 2 3; do [ $i = 2 ] && continue; echo $i; done; for i in 1 2; do for j in a b; do echo $i$j; break 2; done; done; while true; do break; done; echo done'
bb ash -c 'break; echo "rc=$?"; continue; echo "rc=$?"; for i in 1; do break 0; done; echo "rc=$?"; for i in 1; do break x; done; echo "rc=$?"' 2>&1
## ash case
bb ash -c 'for w in foo bar baz ""; do case $w in foo) echo F;; ba[rz]) echo B;; "") echo empty;; *) echo other;; esac; done; case x in x|y) echo xy;; esac; case a in b) echo b;; esac; echo "rc=$?"; case $u in "") echo unset;; esac'
bb ash -c 'case "a b" in "a b") echo quoted;; esac; case abc in a*c) echo glob;; esac; case a in a) echo one;& b) echo two;; esac' 2>&1; echo "rc=$?"
## ash if
bb ash -c 'if true; then echo t; fi; if false; then echo t; else echo f; fi; if false; then echo a; elif true; then echo b; else echo c; fi; if true; then :; fi; echo "rc=$?"; if false; then :; fi; echo "rc=$?"'
## ash the test builtin
bb ash -c '[ 1 -eq 1 ] && echo eq; [ a = a ] && echo seq; [ -z "" ] && echo z; [ -n x ] && echo n; [ -f /etc/passwd ] && echo file; [ -d / ] && echo dir; [ ! -e /nonexistent ] && echo ne; test 3 -lt 10 && echo lt; [ a ] && echo single; [ ] || echo empty; [ 1 -eq x ]; echo "rc=$?"' 2>&1
## ash test errors
bb ash -c '[ 1 -eq ]; echo "rc=$?"; [ -f ; echo "rc=$?"; test a b c; echo "rc=$?"; [ ( ]; echo "rc=$?"' 2>&1
## ash double bracket
bb ash -c '[[ a == a ]] && echo eq; [[ abc == a* ]] && echo glob; [[ -n x && -z "" ]] && echo and; [[ a < b ]] && echo lt; [[ a == b || c == c ]] && echo or; [[ ! a == b ]] && echo not; [[ abc =~ b.c ]] && echo re' 2>&1
## ash echo builtin options
bb ash -c 'echo -n a; echo -e "b\tc\n"; echo -E "d\te"; echo -- -n; echo; echo "-n"; echo -nex x'
## ash printf builtin
bb ash -c 'printf "%s|%d|%5.2f|%x|%c|%%\n" str 42 3.14159 255 xyz; printf "%s\n" a b c; printf "no newline"; echo; printf "%b\n" "a\tb"; printf "%q\n" "a b" 2>&1; printf "%d\n" abc; echo "rc=$?"; printf; echo "rc=$?"' 2>&1
## ash help
bb ash -c 'help' | head -8
bb ash -c 'help cd' 2>&1 | head -3
## ash history builtin without a terminal
bb ash -c 'history; echo "rc=$?"' 2>&1
## ash getopts
bb ash -c 'while getopts "ab:c" o; do echo "o=$o arg=$OPTARG ind=$OPTIND"; done; shift $((OPTIND-1)); echo "rest: $@"' -- -a -b val -c rest1 rest2
bb ash -c 'getopts "a" o -z; echo "rc=$? o=$o"; getopts ":a" o -z; echo "rc=$? o=$o arg=$OPTARG"; OPTIND=1; getopts "a:" o -a; echo "rc=$? o=$o arg=[$OPTARG]"; getopts; echo "rc=$?"' 2>&1
bb ash -c 'f() { OPTIND=1; while getopts "xy:" o; do echo $o; done; }; f -x -y 1 -x' 2>&1
## ash exit status of builtins and syntax
bb ash -c ':; echo "rc=$?"; true; echo "rc=$?"; false; echo "rc=$?"; : ${x:=1}; echo $x' 2>&1
## ash colon with redirection and expansion side effects
bb ash -c ': ${y:=set}; echo $y; : > f; ls f; : $(echo side > g); cat g'
## ash line continuation and comments
printf 'echo a \\\n b # comment\n# only comment\necho c#d\necho "x\\\ny"\n' > s.sh; bb ash s.sh
## ash empty commands and double semicolons
bb ash -c ';' 2>&1; echo "rc=$?"; bb ash -c 'echo a;; echo b' 2>&1; echo "rc=$?"
## ash reserved words as arguments
bb ash -c 'echo if then else fi; echo {; echo }; echo !; echo [[ ]]' 2>&1
## ash functions with redirections and subshell bodies
bb ash -c 'f() { echo out; echo err >&2; } >o 2>e; f; cat o e; g() ( exit 3 ); g; echo "rc=$?"'
## ash function names and bad definitions
bb ash -c 'f-g() { echo dash; }; f-g' 2>&1; echo "rc=$?"
bb ash -c 'f() echo no braces' 2>&1; echo "rc=$?"
bb ash -c 'f() { :; } extra' 2>&1; echo "rc=$?"
## ash a function named like a builtin
bb ash -c 'cd() { echo my cd; command cd /; }; cd; pwd; unset -f cd' 2>&1
## ash PATH lookup and the hash table
mkdir b1 b2; printf '#!/bin/sh\necho one\n' > b1/p; printf '#!/bin/sh\necho two\n' > b2/p; chmod +x b1/p b2/p; bb ash -c "PATH=$PWD/b1:$PWD/b2; p; PATH=$PWD/b2:$PWD/b1; p; hash -r; p; PATH=; p; echo \"rc=\$?\"" 2>&1
## ash PATH with empty components
mkdir b1; printf '#!/bin/sh\necho here\n' > b1/q; chmod +x b1/q; cd b1; PATH=:/nonexistent bb ash -c 'q'; PATH=/nonexistent: bb ash -c 'q'; cd ..
## ash executing with a slash and relative names
printf '#!/bin/sh\necho rel "$0"\n' > r; chmod +x r; bb ash -c './r; $PWD/r | sed "s#$PWD#P#"'
## ash environment passing
bb ash -c 'export E1=a; E2=b; env | grep -E "^E[12]="; E3=c env | grep -E "^E3="; unset E1; env | grep -c "^E1="'
## ash imports the environment and exports on assignment
E=imported bb ash -c 'echo $E; E=changed; env | grep "^E="; export E; readonly E; env | grep "^E="'
## ash invalid environment names
env 'a-b=1' bb ash -c 'echo ok; env | grep "^a-b="' 2>&1
## ash IFS, OPTIND, PS1 defaults
bb ash -c 'echo "[$IFS]" | od -c | head -2; echo $OPTIND; echo "[$PS1]" "[$PS2]" "[$PS4]"'
## ash SIGQUIT is ignored when not interactive
bb ash -c 'kill -QUIT $$; echo survived' 2>&1; echo "rc=$?"
## ash non-interactive INT kills the shell
bb ash -c 'kill -INT $$; echo survived' 2>&1; echo "rc=$?"
## ash exit codes from children
bb ash -c 'bb ash -c "exit 7"; echo "rc=$?"'
## ash SIGPIPE
bb ash -c 'yes | head -1; echo "rc=$?"' 2>&1
## ash stdout closed
bb ash -c 'echo hi' >&-; echo "rc=$?"
## ash writes to a full device
bb ash -c 'echo hi' > /dev/full; echo "rc=$?"
bb ash -c 'echo hi; echo there' > /dev/full 2>&1; echo "rc=$?"
## ash stdin closed
bb ash -c 'echo hi' <&-; echo "rc=$?"
bb ash <&-; echo "rc=$?"
## ash reads a script from a pipe with a command that reads stdin
printf 'cat\nthis is not run\n' | bb ash
printf 'head -c 3 >/dev/null\necho next\n' | bb ash
## ash script with CRLF line endings
printf 'echo hi\r\n' > s.sh; bb ash s.sh 2>&1 | od -c | head -3
## ash script with a NUL byte
printf 'echo a\0b\necho c\n' > s.sh; bb ash s.sh 2>&1
## ash very long lines and many arguments
bb ash -c "echo $(head -c 20000 /dev/zero | tr '\0' x)" | wc -c
bb ash -c 'set -- $(seq 1 3000); echo $#; echo "$@" | wc -c'
## ash deeply nested constructs
bb ash -c 'echo $(echo $(echo $(echo $(echo deep))))'; bb ash -c "$(printf '(%.0s' $(seq 1 50))echo nested$(printf ')%.0s' $(seq 1 50))" 2>&1
## ash unbounded recursion in a function (Lexell stack overflow exits 4, C dies of SIGSEGV: 139) [skip]
bb ash -c 'f() { f; }; f' >/dev/null 2>&1; echo "rc=$?"
## ash eval in loops and break out of eval
bb ash -c 'for i in 1 2 3; do eval "[ $i = 2 ] && break"; echo $i; done; echo end'
## ash exit in a subshell and a pipeline
bb ash -c '(exit 3) | cat; echo "rc=$?"; echo a | (read x; echo "got $x"; exit 5); echo "rc=$?"'
## ash variables assigned in a pipeline do not persist
bb ash -c 'echo val | read x; echo "[$x]"; read y <<EOF
here
EOF
echo "[$y]"; echo z | { read w; echo "[$w]"; }; echo "[$w]"'
## ash while read loops
printf 'a 1\nb 2\n' | bb ash -c 'while read k v; do echo "$k=$v"; done; echo "end $k"'
printf 'one\ntwo' | bb ash -c 'while read l; do echo "[$l]"; done; echo "last [$l]"'
## ash loops reading a file
printf 'l1\nl2\n' > in; bb ash -c 'while read l; do echo "got $l"; done < in; for f in in; do cat < $f; done'
## ash redirect on compound commands
bb ash -c '{ echo a; echo b; } > f; cat f; for i in 1 2; do echo $i; done > g; cat g; if true; then echo t; fi >h; cat h; (echo sub) > i; cat i; case x in x) echo c;; esac > j; cat j; while false; do :; done < f; echo "rc=$?"'
## ash redirect to a missing file for a compound command
bb ash -c '{ echo a; } > /nonexistent/f; echo "rc=$?"' 2>&1
## ash redirect with variable file names
bb ash -c 'f=out; echo x > $f; cat $f; echo y > "$f.2"; cat out.2; echo z > $nosuch; echo "rc=$?"' 2>&1
## ash redirect with spaces in the name
bb ash -c 'f="a b"; echo x > $f; echo "rc=$?"' 2>&1; ls
## ash redirect with a descriptor number above 9
bb ash -c 'exec 12>f; echo x >&12; exec 12>&-; cat f; echo y >&99' 2>&1; echo "rc=$?"
## ash redirect read and write
echo old > f; bb ash -c 'exec 3<>f; read x <&3; echo "[$x]"; echo new >&3; exec 3>&-; cat f'
## ash saved descriptors are not leaked to children
bb ash -c 'exec 3>f; ls /proc/self/fd | wc -l' | sed 's/[0-9][0-9]*/N/'
## ash applets as builtins
bb ash -c 'type echo test printf kill [ [[' 2>&1
## ash builtin names found without PATH
bb ash -c 'PATH=; echo hi; printf x; echo; test 1 = 1 && echo yes; true; :; cd /; pwd; command -v echo; ls' 2>&1
## ash external commands found through PATH
bb ash -c 'PATH=/bin:/usr/bin; ls / >/dev/null && echo found'
## ash ignores empty commands and sets a status
bb ash -c '""; echo "rc=$?"; "" x; echo "rc=$?"; $nosuch; echo "rc=$?"; $nosuch x; echo "rc=$?"' 2>&1
## ash bash-style function keyword is not supported
bb ash -c 'function f { echo hi; }; f' 2>&1; echo "rc=$?"
## ash select is not supported
bb ash -c 'select x in a b; do break; done' 2>&1; echo "rc=$?"
## ash arrays are not supported
bb ash -c 'a=(1 2 3); echo ${a[1]}' 2>&1; echo "rc=$?"
## ash brace expansion is not supported
bb ash -c 'echo {a,b,c} {1..3}'
## ash prompts without a tty
printf 'echo a\n' | PS1='\w\$ ' PS2='> ' bb ash -i 2>&1 | sed "s#$PWD#CASE#"
## ash PS1 expansion
printf ':\n' | PS1='\u \h \$ \W [\!] \# \j \s \v \a|\e|\r|\n|\\|\x41|\101' bb ash -i 2>&1 | sed '1s#^.*job control turned off##' | od -c | head -8
## ash PS1 with command substitution and parameter expansion
printf ':\n:\n' | PS1='$(echo cmd)$((1+2))${HOME:+h}> ' bb ash -i 2>&1
## ash PS2 for continued lines
printf 'if true; then\necho in\nfi\n' | PS1='1$ ' PS2='2> ' bb ash -i 2>&1
## ash PS4 with variables
bb ash -c 'PS4="[\$((n=n+1))] "; set -x; echo a; echo b' 2>&1
## ash MAIL checks
printf 'echo mail\n' > mbox; printf ':\n:\n' | MAIL=mbox MAILCHECK=0 PS1='$ ' bb ash -i 2>&1
## ash interactive errors do not exit
printf 'echo (\nnosuch\necho still\n' | PS1='' bb ash -i 2>&1; echo "rc=$?"
## ash interactive: errors in special builtins do not exit
printf 'readonly x=1\nx=2\necho alive\n' | PS1='' bb ash -i 2>&1; echo "rc=$?"
## ash interactive exit with a background job
printf 'sleep 0.1 &\nexit\n' | PS1='' bb ash -i 2>&1; echo "rc=$?"
## ash interactive monitor mode needs a terminal
printf 'echo $-\nset -m\necho $-\n' | PS1='' bb ash -i 2>&1
## ash cannot access tty message
printf 'echo hi\n' | bb ash -im 2>&1; echo "rc=$?"
## ash set -m job messages
printf 'sleep 0.2 &\nsleep 0.5\njobs\nsleep 30 &\nkill %%2\nsleep 0.3\njobs\necho end\n' | bb ash -m 2>&1 | sed 's/[0-9][0-9]*/N/g'
## ash -m job done messages
printf 'sleep 0.1 &\nsleep 0.4\nfalse &\nsleep 0.4\n(exit 3) &\nsleep 0.4\necho end\n' | bb ash -im 2>&1 | sed 's#^[^ ]*ash:#ash:#; s/[0-9][0-9]*/N/g'
## ash noninteractive does not print job messages
bb ash -c 'sleep 0.1 & sleep 0.4; false & sleep 0.2; echo end' 2>&1
## ash wait returns the status of a killed job
bb ash -c 'sleep 30 & p=$!; kill -TERM $p; wait $p; echo "rc=$?"; sleep 30 & p=$!; kill -KILL $p; wait $p; echo "rc=$?"' 2>&1
## ash subshell and traps are reset
bb ash -c 'trap "echo trap" USR1; (echo sub); echo main; trap "" USR2; (trap) ; echo x'
## ash umask and redirection file modes
bb ash -c 'umask 077; echo x > f; umask 000; echo y > g'; ls -l f g | awk '{print $1}'
## ash arithmetic variables
bb ash -c 'x=3; y=x*2; echo $((y)); echo $((x + $x)); echo $(( x = 4 )) $x; unset x; echo $((x+1))' 2>&1
## ash positional parameters beyond nine
bb ash -c 'set a b c d e f g h i j k; echo $10 ${10} ${11}; shift 9; echo $1'
## ash empty positional parameters
bb ash -c 'set a b; echo "$@" | od -c | head -1; echo "${@:-none}"; set --; echo "${@:-none}"; echo "$#"'
## ash substrings of positional parameters
bb ash -c 'set a b c d; echo ${@:2} ${@:2:2} ${*:3} "${@:1:1}"' 2>&1
## ash dollar-quote
bb ash -c "echo \$'a\\tb' \$'\\\\' \$'\\''x" 2>&1
## ash expansion of a quoted empty string
bb ash -c 'set -- "" a ""; echo $#; for i in "$@"; do echo "[$i]"; done; x=; echo "[$x]" [$x]'
## ash word splitting of command substitution results
bb ash -c 'for w in $(printf "a b\nc\n"); do echo "[$w]"; done; for w in "$(printf "a b\nc\n")"; do echo "[$w]"; done'
## ash bad substitution
bb ash -c 'echo ${a:b:c:d}' 2>&1; echo "rc=$?"; bb ash -c 'echo ${a%' 2>&1; echo "rc=$?"; bb ash -c 'echo ${}' 2>&1; echo "rc=$?"
## ash backquote edge cases
bb ash -c 'echo `echo \`echo nested\``; echo `echo "a b"`; echo "`echo "x"`"; echo `echo \$0 | wc -c`' 2>&1
## ash unterminated here document at the end of -c
bb ash -c 'cat <<EOF
text' 2>&1; echo "rc=$?"
## ash exec with a closed stdout
bb ash -c 'exec >&-; echo hidden; exit 4'; echo "rc=$?"
## ash large output and pipes
bb ash -c 'seq 1 20000 | wc -l; seq 1 20000 | tail -1; i=0; while [ $i -lt 2000 ]; do echo $i; i=$((i+1)); done | tail -1'
## ash echo to a closed pipe
bb ash -c 'echo hi | true; echo "rc=$?"; (echo a; echo b) | head -1'
## ash many background jobs and wait
bb ash -c 'for i in 1 2 3 4 5 6 7 8; do (sleep 0.05; exit $i) & done; wait; echo "rc=$?"; for i in 1 2 3; do (exit $i) & p=$!; wait $p; echo $?; done'
## ash job control builtins in a non-interactive shell
bb ash -c 'sleep 30 & kill %1; wait; jobs; echo "rc=$?"; fg 2>&1; echo "rc=$?"' 2>&1
## ash sh is the same shell
bb sh -c 'echo "$0"'
## ash stops reading a -c string at exit
bb ash -c 'echo a; exit; echo b'; echo "rc=$?"
## ash errors name the script in messages
printf 'nosuch\n' > s.sh; bb ash ./s.sh 2>&1; echo "rc=$?"; bb ash -c 'nosuch' 2>&1; echo "rc=$?"; bb ash -c 'nosuch' arg0 2>&1
## ash errors with a function name and line
printf 'f() {\n  nosuch_in_f\n}\nf\n' > s.sh; bb ash s.sh 2>&1; echo "rc=$?"
## ash -c uses lineno 0 for the first line
bb ash -c 'echo $LINENO
echo $LINENO
nosuch' 2>&1
## ash read from an fd made by exec (3 and 4 stay free for the script)
printf 'x\n' > f
bb ash -c 'exec 3>g; echo y >&3; exec 3>&-; cat g; exec 4<f; read l <&4; echo "[$l]"; exec 4<&-'
## ash ignore is inherited across exec
bb ash -c 'trap "" INT; bb ash -c "kill -INT \$\$; echo alive"'
## ash a fatal signal to the shell itself
bb ash -c 'bb ash -c "kill -TERM \$\$"; echo "rc=$?"' 2>&1
