## du default
mkdir d; head -c 5000 /dev/zero > d/a; bb du d
## du default dot
head -c 5000 /dev/zero > a; mkdir s; head -c 9000 /dev/zero > s/b; bb du | sort -k2
## du subdirectories
mkdir -p d/e/f d/g; head -c 5000 /dev/zero > d/e/f/x; head -c 100 /dev/zero > d/g/y; bb du d | sort -k2
## du -a
mkdir -p d/e; head -c 5000 /dev/zero > d/a; head -c 100 /dev/zero > d/e/b; bb du -a d | sort -k2
## du -s
mkdir -p d/e; head -c 5000 /dev/zero > d/a; head -c 100 /dev/zero > d/e/b; bb du -s d
## du -s several
mkdir d e; head -c 5000 /dev/zero > d/a; head -c 100 /dev/zero > e/b; bb du -s d e
## du -sk
mkdir d; head -c 5000 /dev/zero > d/a; bb du -sk d
## du -sm
mkdir d; head -c 3000000 /dev/zero > d/a; bb du -sm d
## du -sm rounds up
mkdir d; head -c 1100000 /dev/zero > d/a; bb du -sm d; bb du -sk d
## du -sh
mkdir d; head -c 3000000 /dev/zero > d/a; bb du -sh d
## du -h small
mkdir d; head -c 5000 /dev/zero > d/a; head -c 100 /dev/zero > d/b; bb du -ah d | sort -k2
## du -h zero
: > a; bb du -h a
## du -b
mkdir d; head -c 5000 /dev/zero > d/a; head -c 100 /dev/zero > d/b; bb du -ab d | sort -k2
## du -b sizes
head -c 5000 /dev/zero > a; bb du -b a
## du -bh
head -c 5000 /dev/zero > a; head -c 3000 /dev/zero > b; bb du -bh a b
## du -bk
head -c 5000 /dev/zero > a; bb du -bk a
## du -bm
head -c 5000000 /dev/zero > a; bb du -bm a
## du -k -h last wins
head -c 5000 /dev/zero > a; bb du -k -h a; bb du -h -k a
## du -m -k last wins
head -c 5000000 /dev/zero > a; bb du -m -k a; bb du -k -m a
## du -h -m
head -c 5000000 /dev/zero > a; bb du -h -m a; bb du -m -h a
## du -c
mkdir d; head -c 5000 /dev/zero > d/a; head -c 100 /dev/zero > b; bb du -c d b
## du -c alone
head -c 5000 /dev/zero > a; bb du -c a
## du -sc
mkdir d e; head -c 5000 /dev/zero > d/a; head -c 9000 /dev/zero > e/b; bb du -sc d e
## du -d 0
mkdir -p d/e/f; head -c 5000 /dev/zero > d/e/f/x; bb du -d 0 d
## du -d 1
mkdir -p d/e/f d/g; head -c 5000 /dev/zero > d/e/f/x; bb du -d 1 d | sort -k2
## du -d 2
mkdir -p d/e/f d/g; head -c 5000 /dev/zero > d/e/f/x; bb du -d 2 d | sort -k2
## du -d attached
mkdir -p d/e/f; bb du -d1 d | sort -k2
## du -d with -a
mkdir -p d/e; head -c 5000 /dev/zero > d/a; head -c 5000 /dev/zero > d/e/b; bb du -a -d 1 d | sort -k2
## du -d bad number
mkdir d; bb du -d x d; echo "rc=$?"
## du -d negative
mkdir d; bb du -d -1 d; echo "rc=$?"
## du -d missing number
mkdir d; bb du -d; echo "rc=$?"
## du -s -d last wins
mkdir -p d/e; head -c 5000 /dev/zero > d/e/b; bb du -s -d 1 d | sort -k2; bb du -d 1 -s d
## du -d 0 and -a on file
head -c 5000 /dev/zero > a; bb du -d 0 a
## du file args
head -c 5000 /dev/zero > a; head -c 9000 /dev/zero > b; bb du a b
## du dir arg trailing slash
mkdir d; head -c 5000 /dev/zero > d/a; bb du d/
## du dir arg double slash
mkdir d; bb du -a d//
## du missing file
bb du nofile; echo "rc=$?"
## du missing and present
head -c 5000 /dev/zero > a; bb du nofile a; echo "rc=$?"
## du -c with missing
head -c 5000 /dev/zero > a; bb du -c nofile a; echo "rc=$?"
## du unreadable directory
mkdir -p d/e; chmod 000 d/e; head -c 5000 /dev/zero > d/a; bb du d; echo "rc=$?"; chmod 755 d/e
## du unreadable dir -a
mkdir -p d/e; chmod 000 d/e; head -c 5000 /dev/zero > d/a; bb du -a d | sort -k2; echo "rc=$?"; chmod 755 d/e
## du hard links counted once
mkdir d; head -c 5000 /dev/zero > d/a; ln d/a d/b; bb du -a d | awk '{print $1}' | sort | uniq -c
## du hard links across args
head -c 5000 /dev/zero > a; ln a b; bb du a b
## du -l hard links counted each time
head -c 5000 /dev/zero > a; ln a b; bb du -l a b
## du -l inside dir
mkdir d; head -c 5000 /dev/zero > d/a; ln d/a d/b; bb du -ls d
## du hard links total
mkdir d; head -c 5000 /dev/zero > d/a; ln d/a d/b; bb du -s d
## du same file twice
head -c 5000 /dev/zero > a; bb du a a
## du same dir twice
mkdir d; head -c 5000 /dev/zero > d/a; bb du d d | wc -l
## du symlink not followed
mkdir d e; head -c 5000 /dev/zero > e/a; ln -s ../e d/l; bb du d
## du symlink to file not followed
head -c 5000 /dev/zero > a; ln -s a l; bb du l; bb du -b l
## du -L symlinks
mkdir d e; head -c 5000 /dev/zero > e/a; ln -s ../e d/l; bb du -L d | sort -k2
## du -L symlink arg
mkdir e; head -c 5000 /dev/zero > e/a; ln -s e l; bb du -L l
## du -H symlink arg
mkdir e; head -c 5000 /dev/zero > e/a; ln -s e l; bb du -H l; bb du l
## du -H symlink arg dir with inner symlink (converts -H to -L)
mkdir e f; head -c 5000 /dev/zero > f/a; ln -s ../f e/l; ln -s e l; bb du -H l | sort -k2
## du -H no args
mkdir e; head -c 5000 /dev/zero > e/a; bb du -H
## du -H second argument
mkdir e f; head -c 5000 /dev/zero > e/a; ln -s e l; ln -s e m; bb du -H l m
## du -L broken symlink
ln -s nowhere l; bb du -L l; echo "rc=$?"
## du -H broken symlink
ln -s nowhere l; bb du -H l; echo "rc=$?"
## du broken symlink
ln -s nowhere l; bb du -b l
## du -L -H last wins
mkdir e; head -c 5000 /dev/zero > e/a; ln -s e l; bb du -L -H l; bb du -H -L l
## du -x same filesystem
mkdir d; head -c 5000 /dev/zero > d/a; bb du -x d
## du -x /proc/self (other fs below)
bb du -xs /proc/self/cwd 2>/dev/null | wc -l
## du -a with files only
head -c 5000 /dev/zero > a; head -c 100 /dev/zero > b; bb du -a . | sort -k2
## du -s dot
head -c 5000 /dev/zero > a; bb du -s
## du -sh dot
head -c 5000 /dev/zero > a; bb du -sh
## du -h units
head -c 1023 /dev/zero > a; head -c 1024 /dev/zero > b; head -c 1048576 /dev/zero > c; head -c 1073741824 /dev/zero > d; bb du -hb a b c d
## du -h sparse huge
truncate -s 5T sparse; bb du -hb sparse; bb du -h sparse; rm sparse
## du -b sparse
truncate -s 5000000000 sparse; bb du -b sparse; bb du -m sparse; rm sparse
## du -m of tiny
head -c 100 /dev/zero > a; bb du -m a; bb du -sk a
## du -k explicit
head -c 5000 /dev/zero > a; bb du -k a
## du POSIXLY_CORRECT
head -c 5000 /dev/zero > a; POSIXLY_CORRECT=1 bb du a; POSIXLY_CORRECT=1 bb du -k a; POSIXLY_CORRECT=1 bb du -m a
## du POSIXLY_CORRECT -h
head -c 5000 /dev/zero > a; POSIXLY_CORRECT=1 bb du -h a
## du POSIXLY_CORRECT empty value
head -c 5000 /dev/zero > a; POSIXLY_CORRECT= bb du a
## du bad option
bb du -Z; echo "rc=$?"
## du -- file
head -c 5000 /dev/zero > ./-a; bb du -- -a
## du file with spaces
mkdir 'a b'; head -c 5000 /dev/zero > 'a b/c d'; bb du -a 'a b' | sort -k2
## du file with newline
head -c 5000 /dev/zero > "$(printf 'a\nb')"; bb du -a . | sort -k2 | wc -l
## du empty dir
mkdir d; bb du d
## du empty file
: > a; bb du a; bb du -b a
## du absolute path
mkdir d; head -c 5000 /dev/zero > d/a; bb du -s "$PWD/d" | sed "s#$PWD#PWD#"
## du dotdot
mkdir d; head -c 5000 /dev/zero > d/a; cd d; bb du -s ..
## du special files
mkfifo p; bb du -b p
## du device
bb du -b /dev/null
## du total in -h
head -c 3000000 /dev/zero > a; head -c 5000 /dev/zero > b; bb du -hc a b
## du deep tree
mkdir -p a/b/c/d/e/f; head -c 5000 /dev/zero > a/b/c/d/e/f/x; bb du a | sort -k2
## du -a deep tree
mkdir -p a/b/c; head -c 5000 /dev/zero > a/b/c/x; head -c 10 /dev/zero > a/y; bb du -a a | sort -k2
## du write error
head -c 5000 /dev/zero > a; bb du a > /dev/full; echo "rc=$?"
## du -s -a (a ignored)
mkdir d; head -c 5000 /dev/zero > d/a; bb du -sa d
## du -a -s
mkdir d; head -c 5000 /dev/zero > d/a; bb du -as d
## du -ch
head -c 5000 /dev/zero > a; bb du -ch a
## du -hh
head -c 5000 /dev/zero > a; bb du -hh a
## du -d attached with -h
mkdir -p d/e; head -c 5000 /dev/zero > d/e/a; bb du -hd1 d | sort -k2
## du -d 2147483647
mkdir -p d/e; bb du -d 2147483647 d | sort -k2
## du -d 2147483648
mkdir -p d/e; bb du -d 2147483648 d; echo "rc=$?"
