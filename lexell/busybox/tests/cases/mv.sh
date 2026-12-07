## mv rename a file
echo A > a; bb mv a b; ls; cat b
## mv over existing file
echo A > a; echo B > b; bb mv a b; ls; cat b
## mv missing source
bb mv nofile b; echo "rc=$?"
## mv missing destination directory
echo A > a; bb mv a nodir/b; echo "rc=$?"; ls
## mv into directory
echo A > a; mkdir d; bb mv a d; ls . d
## mv several into directory
touch a b c; mkdir d; bb mv a b c d; ls . d
## mv several into non-directory
touch a b c d; bb mv a b c d; echo "rc=$?"; ls
## mv several into missing
touch a b; bb mv a b nodir; echo "rc=$?"
## mv directory
mkdir -p d/e; touch d/e/f; bb mv d x; find . | sort
## mv directory into directory
mkdir -p d x; touch d/f; bb mv d x; find . | sort
## mv directory over file
mkdir d; touch f; bb mv d f; echo "rc=$?"; ls
## mv file over directory moves into it
mkdir d; touch f; bb mv f d; ls d
## mv directory into itself
mkdir d; bb mv d d; echo "rc=$?"; bb mv d d/e; echo "rc=$?"
## mv same file
echo A > a; bb mv a a; echo "rc=$?"; ls; bb mv a ./a; echo "rc=$?"
## mv hard links same inode
echo A > a; ln a b; bb mv a b; echo "rc=$?"; ls
## mv -f over unwritable
echo A > a; echo B > b; chmod 400 b; bb mv a b; echo "rc=$?"; cat b
## mv -n does not overwrite
echo A > a; echo B > b; bb mv -n a b; echo "rc=$?"; ls; cat b
## mv -n with missing destination moves
echo A > a; bb mv -n a b; ls
## mv -i yes
echo A > a; echo B > b; echo y | bb mv -i a b; echo "rc=$?"; ls; cat b
## mv -i no
echo A > a; echo B > b; echo n | bb mv -i a b; echo "rc=$?"; ls
## mv -i eof
echo A > a; echo B > b; bb mv -i a b < /dev/null; echo "rc=$?"; ls
## mv -i with missing destination does not ask
echo A > a; bb mv -i a b < /dev/null; ls
## mv -i into directory
echo A > a; mkdir d; echo B > d/a; echo y | bb mv -i a d; ls . d; cat d/a
## mv -f -i last wins
echo A > a; echo B > b; echo n | bb mv -f -i a b; ls; echo A > a; echo n | bb mv -i -f a b; ls
## mv -n -i last wins
echo A > a; echo B > b; echo y | bb mv -n -i a b; ls; echo A > a; echo B > b; echo y | bb mv -i -n a b; ls
## mv -v
echo A > a; bb mv -v a b; mkdir d; bb mv -v b d; touch x y; bb mv -v x y d
## mv -v with failure still prints
bb mv -v nofile b; echo "rc=$?"
## mv -T
mkdir d; touch a; bb mv -T a d; echo "rc=$?"; bb mv -T a b; ls
## mv -T directories
mkdir d e; touch d/f; bb mv -T d e; echo "rc=$?"; find . | sort
## mv -T three operands
touch a b c; bb mv -T a b c; echo "rc=$?"
## mv -t
mkdir d; touch a b; bb mv -t d a b; ls . d
## mv -t single
mkdir d; touch a; bb mv -t d a; ls . d
## mv -t not a directory
touch a b; bb mv -t b a; echo "rc=$?"
## mv --target-directory= --no-target-directory
mkdir d; touch a; bb mv --target-directory=d a; ls d
## mv -T and -t conflict
mkdir d; touch a; bb mv -T -t d a; echo "rc=$?"
## mv --force --interactive --no-clobber --verbose
echo A > a; echo B > b; bb mv --force --verbose a b; ls; echo A > a; bb mv --no-clobber a b; ls
## mv no operands
bb mv; echo "rc=$?"; bb mv a; echo "rc=$?"
## mv bad option
bb mv -z a b; echo "rc=$?"
## mv symlink moves the link
echo A > t; ln -s t l; bb mv l m; ls -l m | cut -c1-1; readlink m
## mv dangling symlink
ln -s nowhere l; bb mv l m; ls -l m | cut -c1-1
## mv symlink to directory into itself path
mkdir d; ln -s d l; bb mv l d; ls -l d | cut -c1-1
## mv destination symlink to directory goes into the directory
mkdir d; ln -s d l; touch f; bb mv f l; ls d
## mv trailing slashes on source
echo A > a; bb mv a/ b; echo "rc=$?"; mkdir d; bb mv d/ e; ls
## mv trailing slashes into directory
mkdir x; touch a; mkdir d; bb mv d/ x; ls x
## mv unwritable directory contents
mkdir d; touch d/f; chmod 555 d; bb mv d/f g; echo "rc=$?"; chmod 755 d; ls . d
## mv to an unwritable directory
touch a; mkdir d; chmod 555 d; bb mv a d; echo "rc=$?"; chmod 755 d
## mv read-only file keeps mode
echo A > a; chmod 400 a; bb mv a b; ls -l b | cut -c1-10
## mv a directory keeps its mode and time
mkdir d; chmod 750 d; touch -d '2001-02-03 04:05:06' d; bb mv d e; ls -ld e | cut -c1-10; stat -c %Y e
## mv across file systems
echo A > a; d=$(mktemp -d /dev/shm/bbmvXXXXXX); bb mv a $d/b; echo "rc=$?"; cat $d/b; ls; rm -rf $d
## mv across file systems keeps mode, time and symlinks
d=$(mktemp -d /dev/shm/bbmvXXXXXX); mkdir t; echo A > t/f; chmod 640 t/f; touch -d '2001-02-03 04:05:06' t/f; ln -s f t/l; bb mv t $d/t; echo "rc=$?"; ls -l $d/t | cut -c1-10; stat -c %Y $d/t/f; ls; rm -rf $d
## mv across file systems directory over file
d=$(mktemp -d /dev/shm/bbmvXXXXXX); touch $d/x; mkdir t; bb mv t $d/x; echo "rc=$?"; ls; rm -rf $d
## mv across file systems file over directory goes inside
d=$(mktemp -d /dev/shm/bbmvXXXXXX); mkdir $d/x; echo A > f; bb mv f $d/x; echo "rc=$?"; ls $d/x; rm -rf $d
## mv across file systems over existing file
d=$(mktemp -d /dev/shm/bbmvXXXXXX); echo OLD > $d/x; echo A > f; bb mv f $d/x; echo "rc=$?"; cat $d/x; ls; rm -rf $d
## mv across file systems directory over directory -T
d=$(mktemp -d /dev/shm/bbmvXXXXXX); mkdir $d/x t; touch t/f; bb mv -T t $d/x 2>&1 | sed 's|/dev/shm/bbmv[A-Za-z0-9]*|SHM|g'; echo "rc=$?"; ls $d/x; ls; rm -rf $d
## mv across file systems file over directory with -T fails
d=$(mktemp -d /dev/shm/bbmvXXXXXX); mkdir $d/x; echo A > f; bb mv -T f $d/x 2>&1 | sed 's|/dev/shm/bbmv[A-Za-z0-9]*|SHM|g'; echo "rc=$?"; ls; rm -rf $d
## mv across file systems -i
d=$(mktemp -d /dev/shm/bbmvXXXXXX); echo OLD > $d/x; echo A > f; echo n | bb mv -i f $d/x 2>&1 | sed 's|/dev/shm/bbmv[A-Za-z0-9]*|SHM|g'; echo "rc=$?"; cat $d/x; ls; rm -rf $d
## mv across file systems -v
d=$(mktemp -d /dev/shm/bbmvXXXXXX); echo A > f; bb mv -v f $d/g 2>&1 | sed 's|/dev/shm/bbmv[A-Za-z0-9]*|SHM|g'; ls; rm -rf $d
## mv across file systems hard links preserved
d=$(mktemp -d /dev/shm/bbmvXXXXXX); mkdir t; echo A > t/a; ln t/a t/b; bb mv t $d/t; ls -i $d/t/a $d/t/b | awk '{print $1}' | uniq | wc -l; rm -rf $d
## mv across file systems fifo
d=$(mktemp -d /dev/shm/bbmvXXXXXX); mkfifo p; bb mv p $d/p; echo "rc=$?"; ls -l $d/p | cut -c1-1; ls; rm -rf $d
## mv across file systems unreadable file
d=$(mktemp -d /dev/shm/bbmvXXXXXX); echo A > f; chmod 000 f; bb mv f $d/f; echo "rc=$?"; ls -l f $d/f 2>&1 | cut -c1-10; rm -rf $d
## mv across file systems missing source
d=$(mktemp -d /dev/shm/bbmvXXXXXX); bb mv nofile $d/x; echo "rc=$?"; rm -rf $d
## mv across file systems into missing directory
echo A > f; bb mv f /dev/shm/bbmv_nodir_zz/x; echo "rc=$?"; ls
## mv -- dash file
echo A > ./-a; bb mv -- -a b; ls
## mv names with spaces
echo A > 'a b'; bb mv 'a b' 'c d'; ls
## mv several, one missing
touch a c; mkdir d; bb mv a nofile c d; echo "rc=$?"; ls . d
## mv a file named like the destination dir content
mkdir d; echo OLD > d/a; echo NEW > a; bb mv a d; cat d/a; ls
## mv read-only target, answer prompt on non-tty stdin does not ask
echo A > a; echo B > b; chmod 400 b; bb mv a b; echo "rc=$?"; ls; cat b
