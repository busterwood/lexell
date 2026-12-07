## hush -c runs a command
bb hush -c 'echo hi; exit 3'; echo "rc=$?"
## hush -c with arguments sets $0 and $@
bb hush -c 'echo "$0 $1 $2 $#"' zero one two; echo "rc=$?"
## hush -c without an argument
bb hush -c; echo "rc=$?"
## hush -c with an empty command
bb hush -c ''; echo "rc=$?"
## hush -s reads commands from stdin and sets parameters
printf 'echo "$1 $2 $#"\n' | bb hush -s a b; echo "rc=$?"
## hush reads a script file
printf 'echo script "$0" "$@"\nexit 4\n' > s.sh; bb hush s.sh x y; echo "rc=$?"
## hush script that does not exist
bb hush nosuch.sh; echo "rc=$?"
## hush stdin script
printf 'echo one\necho two\n' | bb hush; echo "rc=$?"
## hush invalid option
bb hush -Z -c 'echo x'; echo "rc=$?"
## hush -e stops at the first failure
bb hush -e -c 'echo a; false; echo b'; echo "rc=$?"
## hush -e is not triggered in conditions
bb hush -e -c 'if false; then :; fi; false || echo ok; ! false; echo end'; echo "rc=$?"
## hush -x traces commands
bb hush -x -c 'a=1; echo "x y" $a; for i in 1 2; do :; done' 2>&1
## hush -x with PS4
bb hush -c 'PS4="+ $LINENO: "; set -x; f() { echo in f; }; f; set +x; echo done' 2>&1
## hush -n only checks syntax
bb hush -n -c 'echo should not run'; echo "rc=$?"
## hush -u fails on unset variables
bb hush -u -c 'echo $nosuch'; echo "rc=$?"
## hush -f disables globbing
touch a b; bb hush -f -c 'echo *'; bb hush -c 'echo *'
## hush set -o and the option list
bb hush -c 'set -o; set +o' | head -30
## hush HUSH_VERSION is read-only
bb hush -c 'echo ${HUSH_VERSION:+set}; HUSH_VERSION=x; echo $?'
## hush simple variables, quoting and expansion
bb hush -c 'a=1 b="x y"; echo $a "$b" '"'"'$a'"'"' "\$a" \$a ${a}${b}'
## hush parameter expansion operators
bb hush -c 'v=abcabc; echo ${v#a*b} ${v##a*b} ${v%b*c} ${v%%b*c} ${v/b/X} ${v//b/X} ${#v} ${v:1:3} ${v:2} ${nov:-def} ${nov:=set} $nov ${v:+alt} ${nov2:?x}' 2>&1
## hush ${var^^} ${var,,} bash case conversions
bb hush -c 'v=Hello; echo ${v^^} ${v,,} ${v^} ${v,}' 2>&1
## hush special parameters
bb hush -c 'echo $# "$@" "$*" $? $$ >/dev/null; set -- a b c; echo $# "$@" "$*" $1 ${2} ${3}; shift; echo $@; shift 5; echo $?'
## hush $@ and $* quoting with IFS
bb hush -c 'set -- "a b" c; IFS=:; echo "$*"; for x in "$@"; do echo "[$x]"; done; for x in $*; do echo "<$x>"; done'
## hush field splitting
bb hush -c 'v="  a   b  c "; set -- $v; echo $#; IFS=:; w=":a::b:"; set -- $w; echo $#; for x in $w; do echo "[$x]"; done'
## hush arithmetic
bb hush -c 'echo $((1+2*3)) $((7/2)) $((7%3)) $((1<<4)) $((2**10)) $((x=5, x+1)) $((0x10)) $((010)) $((1?2:3)) $((-3)) $((!0)) $((~0))'
## hush arithmetic errors
bb hush -c 'echo $((1/0)); echo rc=$?; echo $((1+)); echo rc=$?' 2>&1
## hush arithmetic with variables and assignment ops
bb hush -c 'i=3; echo $((i++)) $i $((++i)) $((i+=4)) $((i*=2)) $i'
## hush brace expansion
bb hush -c 'echo {a,b,c} x{1..4}y {a,b}{1,2} {5..1} {a..e} {01..03} a{,b}'
## hush tilde expansion
HOME=/home/x bb hush -c 'echo ~ ~/y ~root "~" a~'
## hush glob patterns
mkdir d; touch d/a1 d/a2 d/b1 d/.h; bb hush -c 'echo d/* d/a? d/[ab]1 d/[!a]1 d/.* d/nomatch*; echo "d/*"'
## hush command substitution
bb hush -c 'echo $(echo a b) `echo c d` "$(echo "x  y")" $(echo $(echo nested)); echo $(exit 5)$?'
## hush command substitution strips trailing newlines
bb hush -c 'x=$(printf "a\n\n\n"); echo "[$x]"; y=$(printf "\n\na"); echo "[$y]"'
## hush if, elif, else
bb hush -c 'if false; then echo 1; elif true; then echo 2; else echo 3; fi; if false; then echo no; fi; echo $?'
## hush while, until and break, continue
bb hush -c 'i=0; while [ $i -lt 5 ]; do i=$((i+1)); [ $i = 2 ] && continue; [ $i = 4 ] && break; echo $i; done; until [ $i -ge 6 ]; do i=$((i+1)); done; echo $i'
## hush break and continue with levels
bb hush -c 'for i in 1 2 3; do for j in a b c; do [ $j = b ] && continue 2; echo $i$j; done; done; for i in 1 2; do for j in a b; do break 2; done; done; echo end'
## hush for loops
bb hush -c 'for i in a b "c d"; do echo "[$i]"; done; for i; do echo no; done; set -- x y; for i; do echo $i; done; for i in; do echo no; done'
## hush case
bb hush -c 'for w in apple banana cherry x; do case $w in a*) echo A;; b*|c*) echo BC;; "x") echo X;; *) echo other;; esac; done; case a in b) echo b;; esac; echo $?'
## hush case with ;& and ;;&
bb hush -c 'case a in a) echo 1;& b) echo 2;;& *) echo 3;; esac' 2>&1
## hush functions, return values and local
bb hush -c 'f() { local x=in; echo "f:$1:$x"; return 3; }; x=out; f arg; echo $? $x; g() { echo $#; }; g a b c; f; echo $?'
## hush function redefinition and unset -f
bb hush -c 'f() { echo one; }; f; f() { echo two; }; f; unset -f f; f; echo $?' 2>&1
## hush recursive function
bb hush -c 'fact() { if [ $1 -le 1 ]; then r=1; else fact $(($1-1)); r=$(($1*r)); fi; }; fact 6; echo $r'
## hush function with a group and a loop in the body
bb hush -c 'f() { { echo a; echo b; } | cat; for i in 1 2; do echo $i; done; ( echo sub ); }; f'
## hush local without a value, and dynamic scope
bb hush -c 'x=g; f() { local x; echo "[$x]"; x=l; h; }; h() { echo $x; }; f; echo $x'
## hush return outside a function
bb hush -c 'return 4; echo after'; echo "rc=$?"
## hush subshell and group
bb hush -c 'x=1; (x=2; echo $x); echo $x; { x=3; echo $x; }; echo $x; (exit 7); echo $?'
## hush pipelines and exit status
bb hush -c 'echo a | cat; false | true; echo $?; true | false; echo $?; ! true | true; echo $?'
## hush set -o pipefail
bb hush -c 'set -o pipefail; false | true; echo $?; true | true; echo $?'
## hush && and || lists
bb hush -c 'true && echo a; false && echo b; false || echo c; true || echo d; false || false || echo e; true && false || echo f'
## hush redirections
bb hush -c 'echo a > f; echo b >> f; cat f; cat < f; echo c 2>&1 >g; cat g; echo err >&2' 2>&1
## hush redirection of a builtin and fd duplication
bb hush -c 'echo out; echo err >&2' >o 2>e; cat o e
## hush redirection with exec and fd numbers
bb hush -c 'exec 3>f; echo x >&3; exec 3>&-; cat f; exec 4<f; read l <&4; echo "[$l]"; exec 4<&-'
## hush exec with a redirection only keeps them
bb hush -c 'exec >out; echo hidden; echo shown >&2' 2>&1; cat out
## hush redirect to a bad file
bb hush -c 'cat < /nonexistent; echo rc=$?; echo x > /nonexistent/y; echo rc=$?' 2>&1
## hush noclobber
echo old > f; bb hush -c 'set -C; echo new > f; echo rc=$?; echo new >| f; cat f' 2>&1
## hush here document
bb hush -c 'x=val; cat <<EOF
a $x $(echo sub) $((1+1))
EOF
cat <<"EOF"
a $x
EOF
cat <<-EOF
	tab stripped
	EOF
echo after'
## hush here document in a function and loop
bb hush -c 'f() { cat <<EOF
in f $1
EOF
}; for i in 1 2; do f $i; done'
## hush two here documents on one line
bb hush -c 'cat <<A; cat <<B
first
A
second
B'
## hush here string
bb hush -c 'cat <<<"a b"; x=v; cat <<<$x' 2>&1
## hush process substitution is not supported
bb hush -c 'cat <(echo x)' 2>&1; echo "rc=$?"
## hush read builtin
printf 'one two three\nfour\n' | bb hush -c 'read a b; echo "$a|$b"; read c; echo "$c"; read d; echo "rc=$?"'
## hush read options
printf 'a:b:c\n' | bb hush -c 'IFS=: read -r x y z; echo $x $y $z'; printf 'a\\\nb\n' | bb hush -c 'read x; echo "$x"; '; printf 'a\\\nb\n' | bb hush -c 'read -r x; echo "$x"'
## hush read -n -d -t
printf 'abcdef' | bb hush -c 'read -n 3 x; echo $x'; printf 'a,b' | bb hush -c 'read -d , x; echo $x'; bb hush -c 'read -t 1 x; echo rc=$?' </dev/null
## hush read into REPLY
printf 'hello\n' | bb hush -c 'read; echo "$REPLY"'
## hush echo options
bb hush -c 'echo -n a; echo b; echo -e "x\ty\\\\n"; echo -E "a\tb"; echo -- x'
## hush printf
bb hush -c 'printf "%s-%d-%x\n" abc 42 255; printf "%5s|%-5s|\n" a b; printf "%c%c\n" xy z'
## hush test and [ and [[
bb hush -c 'test 1 -eq 1 && echo y; [ -n "" ] || echo n; [ a = a ] && echo eq; [[ abc == a* ]] && echo glob; [[ abc =~ ^a.c$ ]] && echo re; [[ -z "" && 1 -lt 2 ]] && echo and; [[ ! -e /nonexistent ]] && echo ne'
## hush [[ with unquoted variables is not split
bb hush -c 'x="a b"; [[ $x == "a b" ]] && echo ok; [[ -n $x ]] && echo nonempty'
## hush type
bb hush -c 'f() { :; }; type echo f cat nosuch; type -t echo' 2>&1
## hush command -v and -V
bb hush -c 'f() { :; }; command -v echo f cat nosuch; command -V echo f; echo $?' 2>&1
## hush command skips functions
bb hush -c 'echo() { printf "func\n"; }; echo x; command echo y; unset -f echo; echo z'
## hush alias
bb hush -c 'alias ll="echo long"; ll; alias; unalias ll; ll; echo $?' 2>&1
## hush alias with a trailing space
bb hush -c 'alias e="echo "; alias w=hello; e w; alias'
## hush alias expansion needs a new line
bb hush -c 'alias a="echo x"; a; { a; }' 2>&1
## hush export, readonly and unset
bb hush -c 'export A=1; B=2; readonly C=3; env | grep -E "^[ABC]="; C=4; echo rc=$?; unset C; echo rc=$?; unset A B; echo "${A-unset}"' 2>&1
## hush export -p and readonly -p
bb hush -c 'export X=1; readonly Y=2; export -p | grep -E " [XY]=" ; readonly -p | grep " Y="'
## hush env assignment prefix
bb hush -c 'A=1 env | grep ^A=; echo "[$A]"; A=2; A=3 true; echo $A; f() { echo "[$A]"; }; A=4 f; echo $A'
## hush assignment only and exit status
bb hush -c 'a=$(exit 3); echo $?; a=1 b=2; echo $a$b'
## hush eval
bb hush -c 'eval "x=1; echo \$x"; eval echo a "b c"; eval "exit 5"; echo not'; echo "rc=$?"
## hush exec replaces the shell
bb hush -c 'exec echo replaced; echo not'; echo "rc=$?"
## hush exec of a missing command
bb hush -c 'exec /nonexistent; echo not'; echo "rc=$?"
## hush command not found and permission denied
printf 'x\n' > nox; bb hush -c 'nosuchcmd; echo $?; ./nox; echo $?; /; echo $?' 2>&1
## hush source and dot
printf 'x=sourced\necho in $1\nreturn 3\necho no\n' > lib; bb hush -c '. ./lib a; echo $? $x; source ./lib b' 2>&1
## hush source searches PATH
mkdir bin; echo 'echo from path' > bin/lib; PATH=$PWD/bin:$PATH bb hush -c '. lib'
## hush cd and pwd
mkdir -p a/b; bb hush -c 'cd a; pwd; cd b; pwd; cd ..; pwd; cd -; pwd; echo $PWD $OLDPWD; cd /nonexistent; echo $?' 2>&1
## hush cd with symlinks and pwd -P
mkdir real; ln -s real link; bb hush -c 'cd link; pwd; pwd -P; pwd -L; echo $PWD'
## hush pwd after the directory is removed
bb hush -c 'mkdir x; cd x; rmdir ../x; pwd; echo $?' 2>&1
## hush umask
bb hush -c 'umask; umask 027; umask; umask -S'
## hush ulimit
bb hush -c 'ulimit -c; ulimit -n 100; ulimit -n; ulimit -S -n; ulimit -a | head -3' 2>&1
## hush times
bb hush -c 'times' | head -2 | sed 's/[0-9]/N/g'
## hush trap on EXIT and signals
bb hush -c 'trap "echo exiting" EXIT; trap "echo got usr1" USR1; kill -USR1 $$; echo mid; trap; exit 2'; echo "rc=$?"
## hush trap on a real-time signal
bb hush -c 'trap "echo rt" 34; kill -34 $$; echo after'
bb hush -c 'trap "echo rt" 64; kill -64 $$; echo after'
## hush trap on a real-time signal during read [timeout=30]
(sleep 1.0; echo data) | bb hush -c 'trap "echo rt" 34; (sleep 0.3; kill -34 $$) & read x; echo "rc=$? x=[$x]"; echo after'
## hush real-time signal ignored and untrapped [timeout=30]
bb hush -c 'trap "" 34; kill -34 $$; echo survived; trap - 34; echo reset'
{ bb hush -c 'kill -34 $$; echo after'; } 2>/dev/null; echo "rc=$?"
## hush trap -p
bb hush -c 'trap "echo x" INT; trap -p; trap - INT; trap -p; trap "" TERM; trap' | head
## hush trap with an invalid signal
bb hush -c 'trap "echo x" NOSUCH; echo rc=$?' 2>&1
## hush trap ERR
bb hush -c 'trap "echo err" ERR; false; true; false' 2>&1
## hush trap in a subshell
bb hush -c 'trap "echo parent" EXIT; (trap; echo in sub); (trap "echo subexit" EXIT; true)'
## hush trap that exits
bb hush -c 'trap "echo T; exit 9" TERM; kill $$; echo not'; echo "rc=$?"
## hush kill builtin
bb hush -c 'sleep 5 & kill $!; wait $!; echo $?; kill -l | head -3; kill -0 $$; echo $?; kill -9 99999999; echo $?' 2>&1
## hush kill -l with number and name
bb hush -c 'kill -l 9; kill -l KILL; kill -l 137'
## hush background jobs and wait
bb hush -c 'sleep 0.1 & p=$!; (exit 3) & q=$!; wait $q; echo $?; wait $p; echo $?; wait; echo $?; wait 99999; echo $?' 2>&1
## hush wait with no children and wait -n
bb hush -c 'wait; echo $?; (sleep 0.3; exit 4) & (sleep 0.1; exit 5) & wait -n; echo $?; wait; echo $?'
## hush wait for a job spec
bb hush -c 'sleep 0.2 & wait %1; echo $?; wait %5; echo $?; wait %%' 2>&1
## hush jobs builtin in a script
bb hush -c 'sleep 1 & sleep 1 & jobs; kill %1 %2 2>/dev/null; wait' 2>&1 | sed 's/[0-9][0-9]* /PID /'
## hush fg and bg need job control
bb hush -c 'sleep 0.1 & fg; echo $?; bg; echo $?' 2>&1
## hush $$ in subshells
bb hush -c 'echo $$ > p1; (echo $$ > p2); cmp -s p1 p2 && echo same; echo "$$" | grep -cE "^[0-9]+$"; rm p1 p2'
## hush $BASHPID is the subshell pid
bb hush -c '(echo $BASHPID) > b1; echo $BASHPID > b2; cmp -s b1 b2 || echo differ'
## hush RANDOM and SECONDS
bb hush -c 'a=$RANDOM; b=$RANDOM; [ "$a" != "$b" ] && echo ok; [ $RANDOM -lt 32768 ] && echo range; echo $((SECONDS < 5))'
## hush $LINENO
printf 'echo $LINENO\n\necho $LINENO\nf() {\n echo $LINENO\n}\nf\n' > s.sh; bb hush s.sh
## hush error messages carry the script name and line
printf 'echo a\nfi\n' > s.sh; bb hush s.sh 2>&1; echo "rc=$?"
## hush syntax errors
bb hush -c 'if then' 2>&1; echo "rc=$?"; bb hush -c 'echo (' 2>&1; echo "rc=$?"; bb hush -c 'echo "unclosed' 2>&1; echo "rc=$?"
## hush syntax error in a script discards the rest of the line only
printf 'echo a; fi; echo b\necho c\n' > s.sh; bb hush s.sh 2>&1; echo "rc=$?"
## hush unterminated constructs at the end of input
bb hush -c 'for i in a; do echo $i' 2>&1; echo "rc=$?"; bb hush -c 'echo $(' 2>&1; echo "rc=$?"
## hush comments and line continuation
printf 'echo a # comment\n# only comment\necho b \\\nc\necho "x#y" z#w\n' > s.sh; bb hush s.sh
## hush set -- and shift
bb hush -c 'set -- a b c; echo $@; set --; echo $#; set -- -x; echo $1; set a b; echo $2'
## hush set -o noglob and the flags in $-
bb hush -c 'set -o noglob; echo *; set +o noglob; set -e; true; echo $-; set +e; echo $-'
## hush getopts
bb hush -c 'while getopts "ab:" o -a -b val rest; do echo "$o:$OPTARG:$OPTIND"; done; echo $OPTIND'
## hush getopts errors
bb hush -c 'while getopts "a" o -z; do echo "$o"; done; while getopts ":a" o -z; do echo "$o $OPTARG"; done' 2>&1
## hush help
bb hush -c 'help' | head -20
## hush help for a builtin
bb hush -c 'help cd; help nosuch' 2>&1 | head
## hush history in a script
bb hush -c 'history; echo $?'
## hush local outside a function
bb hush -c 'local x=1; echo rc=$?' 2>&1
## hush break outside a loop
bb hush -c 'break; echo rc=$?; continue; echo rc=$?' 2>&1
## hush loop variable keeps its value
bb hush -c 'for i in 1 2 3; do :; done; echo $i; while false; do :; done; echo $?'
## hush exit status of various compounds
bb hush -c 'for i in 1; do false; done; echo $?; while false; do :; done; echo $?; if true; then false; fi; echo $?; case x in x) false;; esac; echo $?; { false; }; echo $?'
## hush set -e with various compounds
bb hush -e -c 'f() { false; echo in f; }; f || echo handled; (false; echo sub) || echo subfail; echo end'
## hush set -e and command substitution
bb hush -e -c 'x=$(false; echo no); echo "[$x]"; echo end'; echo "rc=$?"
## hush set -x output for compound commands and redirections
bb hush -x -c 'if true; then echo a >/dev/null; fi; for i in 1; do echo $i; done; x=$(echo sub)' 2>&1
## hush special characters in variable names and values
bb hush -c 'a_1=x; echo $a_1 ${a_1}y; 1a=bad; echo rc=$?; echo $1a' 2>&1
## hush empty and unset variable expansion
bb hush -c 'e=; echo "[$e]" "[${e-d}]" "[${e:-d}]" "[${u-d}]" "[${u:-d}]" "[${e+a}]" "[${e:+a}]"; echo $e$e x $e'
## hush quoting inside parameter expansion
bb hush -c 'v="a b"; echo "${v#"a "}" ${v#"a "} "${u:-"x y"}" "${u:-'"'"'s q'"'"'}"'
## hush backslash handling
bb hush -c 'echo a\ b "a\ b" '"'"'a\ b'"'"' "\\" "\$" "\`" "\""; echo \* "\*"'
## hush globbing is not done in quotes or assignments
touch g1 g2; bb hush -c 'x=g*; echo "$x" $x; echo "g*" '"'"'g*'"'"' g\*'
## hush large pipeline
bb hush -c 'i=0; while [ $i -lt 2000 ]; do echo $i; i=$((i+1)); done | wc -l'
## hush deep recursion
bb hush -c 'f() { [ $1 -gt 0 ] && f $(($1-1)); echo -n; }; f 100; echo ok'
## hush stdin is passed to children
printf 'line1\nline2\n' | bb hush -c 'head -n1; cat'
## hush reading a script from stdin leaves the rest to commands
printf 'echo one\ncat\nthree\n' | bb hush; echo "rc=$?"
## hush environment is passed to children
FOO=bar bb hush -c 'env | grep ^FOO=; unset FOO; env | grep -c ^FOO='
## hush the environment of a function call
bb hush -c 'f() { env | grep ^V=; }; V=1 f; f'
## hush PATH lookup
mkdir b1 b2; printf '#!/bin/sh\necho b1\n' > b1/prog; printf '#!/bin/sh\necho b2\n' > b2/prog; chmod +x b1/prog b2/prog; PATH=$PWD/b1:$PWD/b2:$PATH bb hush -c 'prog; PATH=$PWD/b2:$PATH; prog'
## hush shebang script run from hush
printf '#!/bin/sh\necho "run $1"\n' > sc; chmod +x sc; bb hush -c './sc arg'
## hush script without a shebang is run by the shell
printf 'echo "noshebang $0"\n' > sc; chmod +x sc; bb hush -c './sc'
## hush IFS and read with a trailing delimiter
bb hush -c 'IFS=,; echo "a,b,,c," | { read -r a b c; echo "[$a][$b][$c]"; }'
## hush while read loop over a file
printf 'a 1\nb 2\n' > in; bb hush -c 'while read k v; do echo "$k=$v"; done < in; echo done'
## hush a loop with a redirection and a pipe on done
bb hush -c 'for i in 1 2 3; do echo $i; done | sort -r; for i in a b; do echo $i; done > f; cat f'
## hush heredoc as the input of a loop
bb hush -c 'while read l; do echo "got $l"; done <<EOF
x
y
EOF'
## hush the last command of a pipeline runs in a subshell
bb hush -c 'x=1; echo 2 | read x; echo $x'
## hush exit in a pipeline element and in a subshell
bb hush -c '(exit 3) | (exit 4); echo $?; echo a | { exit 5; }; echo $?'
## hush exit with a trap and a value
bb hush -c 'trap "echo bye" EXIT; exit 12'; echo "rc=$?"
## hush exit with an invalid number
bb hush -c 'exit abc'; echo "rc=$?"; bb hush -c 'exit 256'; echo "rc=$?"; bb hush -c 'exit -1'; echo "rc=$?"
## hush SIGPIPE in a pipeline
bb hush -c 'yes | head -n 2; echo "${?}"'
## hush write error on a closed stdout
bb hush -c 'echo x' >&-; echo "rc=$?"
## hush umask and file creation
bb hush -c 'umask 077; echo x > f; umask 022; echo y > g'; stat -c '%a' f g
## hush many arguments
bb hush -c 'set -- $(seq 1 3000); echo $#; echo $3000'
## hush nested command substitutions and quotes
bb hush -c 'echo "$(echo "$(echo "a b" | tr a-z A-Z)")"'
## hush case patterns with quotes and brackets
bb hush -c 'case "a b" in "a b") echo q;; esac; case x in [a-z]) echo br;; esac; case "*" in \*) echo lit;; esac; case abc in a"b"c) echo mid;; esac'
## hush quoted keywords are commands
bb hush -c 'echo if then fi; "if" 2>&1; echo done'; bb hush -c 'f() { echo f; }; "f"; "echo" q' 2>&1
## hush reserved words only at command position
bb hush -c 'echo while; for i in do done; do echo $i; done' 2>&1
## hush negation and the status of a negated pipeline
bb hush -c '! false; echo $?; ! true; echo $?; ! false | false; echo $?; if ! false; then echo neg; fi'
## hush time is not a keyword
bb hush -c 'time echo x' 2>&1 | head -2
## hush eval builds a command with redirection
bb hush -c 'cmd="echo hi > ev.out"; eval $cmd; cat ev.out; eval "cat <<E
heredoc
E"'
## hush eval and positional parameters
bb hush -c 'set -- a b; eval "set -- \$@ c"; echo $@'
## hush select is not supported
bb hush -c 'select x in a b; do echo $x; done' 2>&1 | head -3
## hush arithmetic for is not supported
bb hush -c 'for ((i=0;i<2;i++)); do echo $i; done' 2>&1 | head -3
## hush arrays are not supported
bb hush -c 'a=(1 2 3); echo ${a[1]}' 2>&1 | head -3
## hush -l reads the profile
mkdir -p home; printf 'echo profile\n' > home/.profile; HOME=$PWD/home bb hush -l -c 'echo cmd'
## hush read from an fd made by exec (3 and 4 stay free for the script)
printf 'x\n' > f
bb hush -c 'exec 3>g; echo y >&3; exec 3>&-; cat g; exec 4<f; read l <&4; echo "[$l]"; exec 4<&-'
## hush ignore is inherited across exec
bb hush -c 'trap "" INT; bb hush -c "kill -INT \$\$; echo alive"'
## hush a fatal signal to the shell itself
bb hush -c 'bb hush -c "kill -TERM \$\$"; echo "rc=$?"' 2>&1
