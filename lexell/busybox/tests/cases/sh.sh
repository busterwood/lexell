## sh -c runs a command
bb sh -c 'echo hi; exit 3'; echo "rc=$?"
## sh reads a script and names it in errors
printf 'echo one\nnosuch\necho two\n' > s.sh; bb sh s.sh 2>&1; echo "rc=$?"
## sh error messages use the applet name
bb sh -c 'nosuch' 2>&1; echo "rc=$?"; bb sh -c 'cd /nonexistent' 2>&1; echo "rc=$?"; bb sh -c 'echo (' 2>&1; echo "rc=$?"
## sh invalid option usage
bb sh -Z 2>&1; echo "rc=$?"
## sh -c without an argument
bb sh -c 2>&1; echo "rc=$?"
## sh reads stdin
printf 'echo from stdin\nexit 2\n' | bb sh; echo "rc=$?"
## sh -s sets parameters
printf 'echo "$#:$1:$2"\n' | bb sh -s x y
## sh options and $-
bb sh -c 'echo "$-"'; bb sh -e -c 'echo "$-"; false; echo no'; echo "rc=$?"
## sh -x traces to stderr
bb sh -x -c 'echo a b' 2>&1
## sh special parameters
bb sh -c 'echo "$0"; set a b; echo "$#:$*:$@"; shift; echo $1'
## sh printf and echo builtins usage in sh
bb sh -c 'printf; echo "rc=$?"' 2>&1
## sh test errors return 2
bb sh -c '[ 1 -eq x ]; echo "rc=$?"; [ 1 -eq ]; echo "rc=$?"' 2>&1
## sh kill builtin
bb sh -c 'kill -l | head -2; sleep 5 & kill $!; wait $!; echo "rc=$?"' 2>&1
## sh trap and exit status
bb sh -c 'trap "echo exit trap" EXIT; trap "echo got usr1" USR1; kill -USR1 $$; exit 5'; echo "rc=$?"
## sh job control messages with -m
bb sh -m -c 'sleep 0.2 & jobs; wait' 2>&1 | sed 's#^[^ ]*sh:#sh:#; s/[0-9][0-9]*/N/g'
## sh here document and redirections
bb sh -c 'cat <<EOF > f
text $((1+1))
EOF
cat f; cat < f >&2' 2>&1
## sh functions, local and return
bb sh -c 'f() { local v=$1; echo "$v"; return 4; }; f arg; echo "rc=$?"'
## sh read and ulimit builtins
printf 'a b\n' | bb sh -c 'read x y; echo "$x/$y"; ulimit -n >/dev/null; echo "rc=$?"'
## sh login shell by argv[0]
printf 'echo profile\n' > .profile; mkdir l; ln -s "$BB_LINKS/sh" l/-sh; HOME=$PWD l/-sh -c 'echo cmd'; rm -r l
## sh interactive prompts without a tty
printf 'echo a\n' | PS1='sh> ' bb sh -i 2>&1 | sed '1s#^.*job control turned off#off#'
## sh applets found when PATH is empty
bb sh -c 'PATH=; echo a; printf b; echo; test 1 = 1 && echo t'
