## chpst runs a program
bb chpst /bin/echo hi; echo "rc=$?"
## chpst passes arguments
bb chpst sh -c 'echo "$1|$2"' sh a b; echo "rc=$?"
## chpst passes exit status
bb chpst sh -c 'exit 7'; echo "rc=$?"
## chpst without program
bb chpst; echo "rc=$?"
## chpst options only
bb chpst -v; echo "rc=$?"
## chpst unknown program
bb chpst /nonexistent/prog; echo "rc=$?"
## chpst unknown program in PATH
bb chpst nosuchprogram_xyz; echo "rc=$?"
## chpst bad option
bb chpst -k true; echo "rc=$?"
## chpst -o limits open files
bb chpst -o 17 sh -c 'ulimit -n'; echo "rc=$?"
## chpst -o 0
bb chpst -o 0 sh -c 'ulimit -n'; echo "rc=$?"
## chpst -o bad number
bb chpst -o x true; echo "rc=$?"
## chpst -o negative
bb chpst -o -5 true; echo "rc=$?"
## chpst -o huge is clamped to the hard limit
bb chpst -o 2147483647 sh -c 'ulimit -n'; echo "rc=$?"
## chpst -f limits file size
bb chpst -f 4096 sh -c 'ulimit -f'; echo "rc=$?"
## chpst -c limits core size
bb chpst -c 0 sh -c 'ulimit -c'; echo "rc=$?"
## chpst -d limits data segment
bb chpst -d 99999999 sh -c 'ulimit -d'; echo "rc=$?"
## chpst -m limits data stack and locked memory
bb chpst -m 99999999 sh -c 'ulimit -d; ulimit -s; ulimit -l'; echo "rc=$?"
## chpst -p limits processes
bb chpst -p 9999 sh -c 'ulimit -u'; echo "rc=$?"
## chpst -e sets environment from a directory
mkdir env; printf 'hello\n' > env/FOO; printf 'x  \n\n' > env/BAR; printf 'noeol' > env/BAZ
bb chpst -e env /usr/bin/env FOO=old | grep -E '^(FOO|BAR|BAZ)='; echo "rc=$?"
## chpst -e removes variables with empty files
mkdir env; : > env/GONE
GONE=1 bb chpst -e env sh -c 'echo "[${GONE-unset}]"'; echo "rc=$?"
## chpst -e only first line and trailing blanks
mkdir env; printf 'first  \t \nsecond\n' > env/V
bb chpst -e env sh -c 'echo "[$V]"'; echo "rc=$?"
## chpst -e ignores dotfiles
mkdir env; echo x > env/.hidden; echo y > env/shown
bb chpst -e env sh -c 'echo "[${hidden-unset}][$shown]"; /usr/bin/env | grep -c "^.hidden"'; echo "rc=$?"
## chpst -e missing directory
bb chpst -e nodir true; echo "rc=$?"
## chpst -e directory inside is an error
mkdir -p env/sub; echo a > env/A
bb chpst -e env true; echo "rc=$?"
## chpst -e -v directory inside
mkdir -p env/sub
bb chpst -v -e env true; echo "rc=$?"
## chpst -e value with NUL byte [skip: the reference segfaults on a NUL in the file]
mkdir env; printf 'ab\0cd\n' > env/N
bb chpst -e env sh -c 'echo "[$N]"'; echo "rc=$?"
## chpst -e value longer than the buffer
mkdir env; head -c 400 /dev/zero | tr '\0' 'a' > env/L
bb chpst -e env sh -c 'echo ${#L}'; echo "rc=$?"
## chpst -P new process group
sh -c "$BB_LINKS/chpst -P sh -c 'echo \$\$ = \$(ps -o sid= -p \$\$ | tr -d \" \")' | awk '{print (\$1==\$3)}'"
## chpst -0 closes stdin
echo data | bb chpst -0 sh -c 'cat 2>&1 | head -c 100'; echo "rc=$?"
## chpst -1 closes stdout
bb chpst -1 sh -c 'echo hi 2>&1; echo err >&2'; echo "rc=$?"
## chpst -2 closes stderr
bb chpst -2 sh -c 'echo out; echo err >&2' 2>&1; echo "rc=$?"
## chpst -n nice
bb chpst -n 3 sh -c 'nice' ; echo "rc=$?"
## chpst -n negative needs privilege
bb chpst -n -5 true; echo "rc=$?"
## chpst -n bad value
bb chpst -n x true; echo "rc=$?"
## chpst -u own user
bb chpst -u "$(id -un)" sh -c 'id -u'; echo "rc=$?"
## chpst -u numeric
bb chpst -u "$(id -u):$(id -g)" sh -c 'id -u'; echo "rc=$?"
## chpst -u unknown user
bb chpst -u nosuchuser_zz true; echo "rc=$?"
## chpst -U sets UID and GID
bb chpst -U "$(id -un)" sh -c 'echo "$UID $GID"' ; echo "rc=$?"
## chpst -U numeric
bb chpst -U 1234:4321 sh -c 'echo "$UID $GID"'; echo "rc=$?"
## chpst -u and -U last wins
bb chpst -U 1234:4321 -u "$(id -un)" sh -c 'echo "$UID $GID"'; echo "rc=$?"
## chpst -u as root in a user namespace
bb chpst -u 1:2 sh -c 'id -u; id -g; id -G'; echo "rc=$?"
## chpst -u as root unknown group [root]
bb chpst -u 1:nosuchgroup_zz true; echo "rc=$?"
## chpst -/ chroot as root [root]
mkdir r; bb chpst -/ r /nonexistent; echo "rc=$?"
## chpst -/ not root
bb chpst -/ / true; echo "rc=$?"
## chpst -/ bad dir
bb chpst -/ nodir true; echo "rc=$?"
## chpst options after program are not options
bb chpst echo -o 5; echo "rc=$?"
## chpst -o with attached number
bb chpst -o17 sh -c 'ulimit -n'; echo "rc=$?"
## chpst --help
bb chpst --help 2>&1 | head -3; echo "rc=$?"
## softlimit no args
bb softlimit; echo "rc=$?"
## softlimit -a
bb softlimit -a 999999999 sh -c 'ulimit -v'; echo "rc=$?"
## softlimit -a too small
bb softlimit -a 100 /bin/true; echo "rc=$?"
## softlimit -c -f -o -p -t -r
bb softlimit -c 0 -f 8192 -o 33 -t 99 sh -c 'ulimit -c; ulimit -f; ulimit -n; ulimit -t'; echo "rc=$?"
## softlimit -r
bb softlimit -r 99999999 sh -c 'ulimit -m'; echo "rc=$?"
## softlimit -s -l -d
bb softlimit -s 8000000 -l 77777 -d 88888888 sh -c 'ulimit -s; ulimit -l; ulimit -d'; echo "rc=$?"
## softlimit -m
bb softlimit -m 123456789 sh -c 'ulimit -v; ulimit -d; ulimit -s; ulimit -l'; echo "rc=$?"
## softlimit -m before and after other limit
bb softlimit -m 123456789 -d 5555555 sh -c 'ulimit -v; ulimit -d'; echo "rc=$?"
## softlimit program
bb softlimit sh -c 'echo $1' x y; echo "rc=$?"
## softlimit bad number
bb softlimit -t abc true; echo "rc=$?"
## softlimit --help
bb softlimit --help 2>&1 | head -3
## envdir sets variables
mkdir env; echo val > env/AA
bb envdir env sh -c 'echo $AA'; echo "rc=$?"
## envdir no program
mkdir env; bb envdir env; echo "rc=$?"
## envdir no args
bb envdir; echo "rc=$?"
## envdir missing dir
bb envdir nodir true; echo "rc=$?"
## envdir dir inside
mkdir -p env/sub; bb envdir env true; echo "rc=$?"
## envdir does not accept options
mkdir env; echo val > env/AA
bb envdir -v env true; echo "rc=$?"
## envdir unsets on empty files
mkdir env; : > env/HOME
bb envdir env sh -c 'echo "[${HOME-unset}]"'; echo "rc=$?"
## envdir many files
mkdir env; for i in 1 2 3 4 5 6 7 8; do echo "v$i" > env/V$i; done
bb envdir env sh -c 'echo $V1$V2$V3$V4$V5$V6$V7$V8'; echo "rc=$?"
## envdir trailing spaces and tabs only line
mkdir env; printf '  \t\n' > env/WS; printf ' lead\n' > env/LEAD
bb envdir env sh -c 'echo "[$WS][$LEAD]"'; echo "rc=$?"
## envdir unreadable file
mkdir env; echo x > env/NOPE; chmod 0 env/NOPE
bb envdir env true 2>&1 | sed 's/^.*Permission/Permission/'; echo "rc=$?"
## envdir --help
bb envdir --help 2>&1 | head -3
## setuidgid own user
bb setuidgid "$(id -un)" sh -c 'id -u'; echo "rc=$?"
## setuidgid unknown user
bb setuidgid nosuchuser_zz true; echo "rc=$?"
## setuidgid numeric ids
bb setuidgid "$(id -u):$(id -g)" sh -c 'id -u'; echo "rc=$?"
## setuidgid without program
bb setuidgid root; echo "rc=$?"
## setuidgid no args
bb setuidgid; echo "rc=$?"
## setuidgid to another user as root [root]
bb setuidgid 5:6 sh -c 'id -u; id -g'; echo "rc=$?"
## setuidgid --help
bb setuidgid --help 2>&1 | head -3
## envuidgid sets UID and GID
bb envuidgid "$(id -un)" sh -c 'echo "$UID $GID"'; echo "rc=$?"
## envuidgid numeric
bb envuidgid 11:22 sh -c 'echo "$UID $GID"'; echo "rc=$?"
## envuidgid unknown user
bb envuidgid nosuchuser_zz true; echo "rc=$?"
## envuidgid without program
bb envuidgid root; echo "rc=$?"
## envuidgid no args
bb envuidgid; echo "rc=$?"
## envuidgid --help
bb envuidgid --help 2>&1 | head -3
## envuidgid root
bb envuidgid root sh -c 'echo "$UID $GID"'; echo "rc=$?"
