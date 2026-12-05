## find default current dir
mkdir -p d/e; touch d/a d/e/b c; bb find | sort
## find path operand
mkdir -p d/e; touch d/a d/e/b; bb find d | sort
## find several paths
mkdir -p d e; touch d/a e/b; bb find d e | sort
## find unsorted order is the same
mkdir -p d/e d/f; touch d/a d/e/b d/f/c d/z; bb find d
## find missing path
bb find nowhere; echo "rc=$?"
## find missing path and good path
mkdir d; touch d/a; bb find nowhere d; echo "rc=$?"
## find file operand
touch f; bb find f; bb find f -name f; echo "rc=$?"
## find trailing slash
mkdir -p d/e; touch d/a; bb find d/ | sort; bb find d// | sort
## find -name glob
mkdir -p d; touch d/a.c d/b.h d/.hidden.c d/ac; bb find d -name '*.c' | sort
## find -name bracket and question mark
mkdir -p d; touch d/a1 d/a2 d/b1 d/ab; bb find d -name 'a?' | sort; bb find d -name '[ab]1' | sort
## find -iname
mkdir -p d; touch d/Foo d/foo d/FOO d/bar; bb find d -iname 'fOo' | sort
## find -name on directory with trailing slash
mkdir -p d/e; bb find d/ -name d; bb find d/ -name 'd*'; bb find d// -name d
## find -name for root-like names
bb find / -maxdepth 0 -name /; echo "rc=$?"; bb find / -maxdepth 0 -name '*'; bb find // -maxdepth 0 -name /; bb find // -maxdepth 0 -name //; echo "rc=$?"
## find -name dot names
mkdir -p d; touch d/.a d/b; bb find d -name '*a' | sort; bb find d -name . ; bb find . -name .
## find -path
mkdir -p d/e d/f; touch d/e/x d/f/x; bb find d -path 'd/e/*' | sort; bb find d -path '*/x' | sort
## find -wholename and -ipath
mkdir -p d/E; touch d/E/x; bb find d -wholename 'd/E/*'; bb find d -ipath 'd/e/*'
## find -regex
mkdir -p d; touch d/a1 d/b22 d/c; bb find d -regex 'd/[a-z][0-9]*'| sort; bb find d -regex '.*[0-9]' | sort; bb find d -regex 'd/a'; echo "rc=$?"
## find -regex bad
bb find . -regex 'a\('; echo "rc=$?"
## find -type
mkdir -p d/dd; touch d/f; ln -s f d/l; mkfifo d/p; for t in f d l p; do bb find d -type $t | sort; done
## find -type c b s
bb find /dev/null -type c; bb find /dev/null -type b; bb find /dev/null -type s; echo "rc=$?"
## find -type invalid
bb find . -type x; echo "rc=$?"; bb find . -type ff; echo "rc=$?"
## find -maxdepth
mkdir -p d/e/f; touch d/a d/e/b d/e/f/c; bb find d -maxdepth 0; bb find d -maxdepth 1 | sort; bb find d -maxdepth 2 | sort
## find -mindepth
mkdir -p d/e/f; touch d/a d/e/b d/e/f/c; bb find d -mindepth 1 | sort; bb find d -mindepth 2 | sort; bb find d -mindepth 5
## find -mindepth and -maxdepth
mkdir -p d/e/f; touch d/a d/e/b d/e/f/c; bb find d -mindepth 1 -maxdepth 2 | sort
## find -maxdepth bad number
bb find . -maxdepth x; echo "rc=$?"; bb find . -maxdepth -1; echo "rc=$?"; bb find . -maxdepth; echo "rc=$?"
## find -depth
mkdir -p d/e; touch d/a d/e/b; bb find d -depth
## find -prune
mkdir -p d/skip d/keep; touch d/skip/x d/keep/y d/z; bb find d -name skip -prune -o -print | sort
## find -prune with -depth is a no-op
mkdir -p d/skip; touch d/skip/x; bb find d -depth -name skip -prune -o -print
## find -prune others
mkdir -p d/a d/b; touch d/a/x d/b/y; bb find d -name 'a' -o -prune | sort
## find -print explicit
mkdir -p d; touch d/a; bb find d -print; bb find d -name a -print -print
## find -print0
mkdir -p d; touch d/a d/b; bb find d -print0 | od -c | head -5
## find -a and -o
mkdir -p d; touch d/a d/b d/c; bb find d -name a -o -name b | sort; bb find d -name a -a -name b; bb find d -name a -and -name a
## find -or
mkdir -p d; touch d/a d/b d/c; bb find d -name a -or -name b | sort
## find not
mkdir -p d; touch d/a d/b d/c; bb find d ! -name a | sort; bb find d -not -name a | sort; bb find d ! ! -name a
## find parens
mkdir -p d; touch d/a d/b d/c d/ab; bb find d '(' -name 'a*' -o -name 'b' ')' -a -name '*b' | sort
## find nested parens
mkdir -p d; touch d/a d/b d/c; bb find d '(' '(' -name a -o -name b ')' -a ! -name b ')' ; bb find d '(' -name a ')' -o -name c | sort
## find unpaired paren
bb find . '(' -name a; echo "rc=$?"; bb find . -name a ')'; echo "rc=$?"
## find empty parens
mkdir d; touch d/a; bb find d '(' ')'; echo "rc=$?"
## find leading -o
mkdir d; touch d/a; bb find d -o -name a; echo "rc=$?"
## find -o with empty group
mkdir d; touch d/a; bb find d -name zz -o; echo "rc=$?"
## find -empty
mkdir -p d/empty d/full; touch d/zero d/full/x; printf x > d/nonzero; bb find d -empty | sort
## find -size
mkdir d; head -c 100 /dev/zero > d/a; head -c 1024 /dev/zero > d/b; head -c 1025 /dev/zero > d/c; : > d/z; bb find d -size 100c; bb find d -size +100c | sort; bb find d -size -101c | sort; bb find d -size 1k | sort; bb find d -size +1k; bb find d -size 0 -type f
## find -size blocks
mkdir d; head -c 512 /dev/zero > d/a; head -c 513 /dev/zero > d/b; bb find d -size 1 -type f; bb find d -size 1b -type f; bb find d -size 2 -type f;  bb find d -size +1 -type f; bb find d -size 256w -type f
## find -size bad
bb find . -size 5x; echo "rc=$?"; bb find . -size; echo "rc=$?"
## find -perm
mkdir d; touch d/a d/b d/c; chmod 644 d/a; chmod 755 d/b; chmod 600 d/c; bb find d -type f -perm 644; bb find d -type f -perm -600 | sort; bb find d -type f -perm /001; bb find d -type f -perm +111; bb find d -type f -perm 0755
## find -perm symbolic
mkdir d; touch d/a d/b; chmod 644 d/a; chmod 755 d/b; bb find d -type f -perm u=rwx,g=rx,o=rx; bb find d -type f -perm -u+x; bb find d -type f -perm /u=x,g=w
## find -perm invalid
bb find . -perm 999; echo "rc=$?"; bb find . -perm u=q; echo "rc=$?"; bb find . -perm 7777; echo "rc=$?"
## find -perm special bits
mkdir d; touch d/a d/b; chmod 4755 d/a; chmod 1644 d/b; bb find d -type f -perm 4755; bb find d -type f -perm -4000; bb find d -type f -perm -1000; bb find d -type f -perm /6000
## find -links
mkdir d; touch d/a; ln d/a d/b; touch d/c; bb find d -type f -links 2 | sort; bb find d -type f -links 1; bb find d -type f -links +1 | sort; bb find d -type f -links -2
## find -inum
mkdir d; touch d/a d/b; i=$(ls -i d/a | cut -d' ' -f1); bb find d -inum $i
## find -samefile
mkdir d; touch d/a; ln d/a d/b; bb find d -samefile d/a | sort; bb find d -samefile nofile; echo "rc=$?"
## find -samefile with symlink and -L
mkdir d; touch d/a; ln -s a d/s; bb find d -samefile d/s; bb find -L d -samefile d/s | sort
## find -newer
mkdir d; touch -d '2020-01-01' d/old; touch -d '2021-01-01' d/mid; touch -d '2022-01-01' d/new; bb find d -newer d/mid; bb find d -type f -newer d/old | sort; bb find d -newer nofile; echo "rc=$?"
## find -mtime
mkdir d; touch -d '3 days ago' d/a; touch d/b; touch -d '10 days ago' d/c; bb find d -type f -mtime 3; bb find d -type f -mtime +5; bb find d -type f -mtime -1; bb find d -type f -mtime 0
## find -mmin
mkdir d; touch -d '30 minutes ago' d/a; touch d/b; touch -d '3 hours ago' d/c; bb find d -type f -mmin +120; bb find d -type f -mmin -5; bb find d -type f -mmin 30; bb find d -type f -mmin -60 | sort
## find -atime and -ctime
mkdir d; touch -a -d '3 days ago' d/a; touch d/b; bb find d -type f -atime +1; bb find d -type f -ctime 0 | sort; bb find d -type f -amin +100; bb find d -type f -cmin -5 | sort
## find -mtime bad number
bb find . -mtime x; echo "rc=$?"; bb find . -mtime; echo "rc=$?"
## find -user and -group
mkdir d; touch d/a; bb find d -type f -user "$(id -un)"; bb find d -type f -user "$(id -u)"; bb find d -type f -group "$(id -gn)"; bb find d -type f -group "$(id -g)"; bb find d -user nosuchuser9; echo "rc=$?"; bb find d -group nosuchgroup9; echo "rc=$?"
## find -user other
mkdir d; touch d/a; bb find d -user root -type f; echo "rc=$?"
## find -executable
mkdir d; touch d/a d/b; chmod 755 d/a; bb find d -type f -executable
## find -exec with ;
mkdir d; touch d/a d/b; bb find d -type f -exec echo got {} ';' | sort
## find -exec with {} in the middle
mkdir d; touch d/a; bb find d -type f -exec echo "<{}>" ';'; bb find d -type f -exec echo {} {} ';'
## find -exec with +
mkdir d; touch d/a d/b d/c; bb find d -type f -exec echo files {} + | tr ' ' '\n' | sort
## find -exec + with several batches
mkdir d; for i in $(seq 1 30); do touch d/f$i; done; bb find d -type f -exec echo {} + | wc -l
## find -exec + only one {}
bb find . -exec echo {} {} +; echo "rc=$?"; bb find . -exec echo +; echo "rc=$?"
## find -exec exit status false
mkdir d; touch d/a d/b; bb find d -type f -exec false ';' -print; echo "rc=$?"
## find -exec true then print
mkdir d; touch d/a; bb find d -type f -exec true ';' -print
## find -exec + result in chain
mkdir d; touch d/a; bb find d -type f -exec true {} + -print; echo "rc=$?"
## find -exec + failing command gives status 1
mkdir d; touch d/a; bb find d -type f -exec false {} +; echo "rc=$?"
## find -exec missing terminator
bb find . -exec echo; echo "rc=$?"; bb find . -exec; echo "rc=$?"; bb find . -exec ';'; echo "rc=$?"
## find -exec command not found
mkdir d; touch d/a; bb find d -type f -exec /nonexistent/cmd {} ';'; echo "rc=$?"
## find -exec output order with find's own output
mkdir d; touch d/a d/b; bb find d -type f -print -exec echo exec {} ';' | sort
## find -ok declined
mkdir d; touch d/a; echo n | bb find d -type f -ok echo got {} ';'; echo "rc=$?"
## find -ok accepted
mkdir d; touch d/a; echo y | bb find d -type f -ok echo got {} ';'; echo "rc=$?"
## find -ok end of file
mkdir d; touch d/a d/b; bb find d -type f -ok echo got {} ';' < /dev/null; echo "rc=$?"
## find -ok with plus is not allowed
bb find . -ok echo {} +; echo "rc=$?"
## find -delete
mkdir -p d/e; touch d/a d/e/b; bb find d -delete; echo "rc=$?"; ls d 2>&1
## find -delete on files only
mkdir -p d/e; touch d/a d/e/b; bb find d -type f -delete; find d | sort
## find -delete of non-empty dir fails
mkdir -p d/e; touch d/e/b; bb find d/e -type d -delete; echo "rc=$?"; find d | sort
## find -delete of dot is skipped
mkdir d; touch d/a; cd d; bb find . -delete; echo "rc=$?"; ls -A
## find -quit
mkdir d; touch d/a d/b; bb find d -type f -print -quit | wc -l
## find -quit with exit status of earlier failure
mkdir d; touch d/a; bb find nowhere d -quit; echo "rc=$?"
## find -follow
mkdir -p d e; touch e/x; ln -s ../e d/l; bb find d | sort; bb find d -follow | sort
## find -L
mkdir -p d e; touch e/x; ln -s ../e d/l; ln -s nothing d/dangling; bb find -L d | sort; echo "rc=$?"
## find -H
mkdir -p d e; touch e/x; ln -s ../e d/l; ln -s d dl; bb find -H dl | sort; bb find dl | sort
## find -P
mkdir -p d e; touch e/x; ln -s ../e d/l; bb find -P d | sort
## find -HLP cluster
mkdir -p d e; touch e/x; ln -s ../e d/l; bb find -HP d | sort; bb find -LH d | sort
## find -- path
mkdir d; touch d/a; bb find -- d | sort
## find -- then ! as path
bb find -- -x; echo "rc=$?"
## find -xdev
mkdir -p d; touch d/a; bb find d -xdev | sort
## find dangling symlink
mkdir d; ln -s nowhere d/dang; bb find d | sort; bb find d -type l; bb find -L d -type l; echo "rc=$?"
## find permission denied dir
mkdir -p d/locked; touch d/locked/x d/a; chmod 000 d/locked; bb find d | sort; echo "rc=$?"; chmod 755 d/locked
## find unknown predicate
bb find . -foo; echo "rc=$?"
## find option missing argument
bb find . -name; echo "rc=$?"; bb find . -type; echo "rc=$?"; bb find . -newer; echo "rc=$?"
## find --help
bb find --help; echo "rc=$?"
## find -help is unrecognized
bb find -help; echo "rc=$?"
## find expression starts with a dash path-like
mkdir d; touch d/a; bb find d -name a -print -o -print
## find ! as first operand
mkdir d; touch d/a; bb find ! -name a | sort
## find ( as first operand
mkdir d; touch d/a; bb find '(' -name a ')' | sort
## find with only options
mkdir d; touch d/a; bb find -maxdepth 1 | sort; bb find -type f
## find -print then -exec
mkdir d; touch d/a; bb find d -type f -print -exec echo x ';'
## find -a precedence with -o
mkdir d; touch d/a d/b d/c; bb find d -type f -name a -o -name b -print
## find -depth with -delete in expression
mkdir -p d/e; touch d/e/f; bb find d -name f -delete; find d | sort
## find -name with slash in pattern
mkdir -p d/e; touch d/e/f; bb find d -name 'e/f'; echo "rc=$?"
## find many files
mkdir d; for i in $(seq 1 300); do touch d/f$i; done; bb find d | sort | md5sum; bb find d -type f | wc -l
## find deep tree
p=d; for i in $(seq 1 30); do p=$p/x; done; mkdir -p $p; touch $p/leaf; bb find d -name leaf | wc -c; bb find d | wc -l
## find -mindepth with -depth and -delete
mkdir -p d/e; touch d/e/f; bb find d -mindepth 1 -delete; find d
## find -empty on unreadable dir
mkdir d; chmod 000 d; bb find d -empty; echo "rc=$?"; chmod 755 d
## find symlink to dir -type d without -L
mkdir d; ln -s d l; bb find l -type d; bb find l/ -type d; bb find l -type l
## find -newer with the file itself
touch f; bb find f -newer f; echo "rc=$?"
## find -size on directory
mkdir d; bb find d -size 0; echo "rc=$?"
## find -print0 with names containing newline
mkdir d; touch "d/a
b"; bb find d -print0 | od -c | head -3
## find stdout closed pipe
mkdir d; for i in $(seq 1 200); do touch d/f$i; done; bb find d | head -2 | wc -l
