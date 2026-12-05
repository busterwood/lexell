## cp a file
echo hi > a; bb cp a b; cat b; ls -l a b | cut -c1-10
## cp keeps source and applies umask
umask 077; echo hi > a; chmod 755 a; bb cp a b; ls -l b | cut -c1-10
## cp over existing file keeps its mode
echo A > a; echo B > b; chmod 600 b; bb cp a b; cat b; ls -l b | cut -c1-10
## cp same file
echo A > a; bb cp a a; echo "rc=$?"; bb cp a ./a; echo "rc=$?"
## cp same file through hard link
echo A > a; ln a b; bb cp a b; echo "rc=$?"
## cp missing source
bb cp nofile b; echo "rc=$?"
## cp missing destination directory
echo A > a; bb cp a nodir/b; echo "rc=$?"
## cp into directory
echo A > a; mkdir d; bb cp a d; ls d; cat d/a
## cp several into directory
touch a b c; mkdir d; bb cp a b c d; ls d
## cp several into non-directory
touch a b c d; bb cp a b c d; echo "rc=$?"
## cp several into missing
touch a b c; bb cp a b c nodir; echo "rc=$?"
## cp directory without -r
mkdir d; touch d/f; bb cp d e; echo "rc=$?"; ls
## cp -r directory
mkdir -p d/e; echo A > d/f; echo B > d/e/g; bb cp -r d x; find x | sort; cat x/e/g
## cp -R directory into existing directory
mkdir -p d/e; touch d/f; mkdir x; bb cp -R d x; find x | sort
## cp -r directory trailing slash
mkdir d; touch d/f; bb cp -r d/ x; find x | sort
## cp -r directory to a file
mkdir d; touch f; bb cp -r d f; echo "rc=$?"
## cp -r into itself
mkdir -p d; touch d/f; bb cp -r d d/sub; echo "rc=$?"; find . | sort
## cp -r preserves nothing by default (mode with umask)
umask 022; mkdir d; chmod 700 d; touch d/f; chmod 600 d/f; bb cp -r d x; ls -ld x x/f | cut -c1-10
## cp -p preserves mode and time
echo A > a; chmod 640 a; touch -d '2001-02-03 04:05:06' a; bb cp -p a b; ls -l b | cut -c1-10; stat -c %Y b
## cp -p directory
mkdir d; chmod 750 d; touch -d '2001-02-03 04:05:06' d; bb cp -rp d x; ls -ld x | cut -c1-10; stat -c %Y x
## cp -a
mkdir -p d/e; touch d/f; ln -s f d/l; chmod 750 d/e; bb cp -a d x; ls -lR x | cut -c1-10,45-; ls -ld x/e | cut -c1-10
## cp -d keeps symlinks
echo A > t; ln -s t l; bb cp -d l m; ls -l m | cut -c1-1; readlink m
## cp default follows symlinks
echo A > t; ln -s t l; bb cp l m; ls -l m | cut -c1-1; cat m
## cp -P (same as -d)
echo A > t; ln -s t l; bb cp -P l m; readlink m
## cp -L follows
echo A > t; ln -s t l; bb cp -L l m; ls -l m | cut -c1-1
## cp -R does not follow symlinks
mkdir d; echo A > d/f; ln -s f d/l; bb cp -R d x; ls -l x | cut -c1-1
## cp -RL follows symlinks
mkdir d; echo A > d/f; ln -s f d/l; bb cp -RL d x; ls -l x | cut -c1-1
## cp -RH follows command line symlinks only
mkdir d; echo A > d/f; ln -s f d/l; ln -s d top; bb cp -RH top x; ls -l x | cut -c1-1; bb cp -RH d y; ls -l y | cut -c1-1
## cp -R of a symlink to dir without -H
mkdir d; touch d/f; ln -s d top; bb cp -R top x; ls -l x | cut -c1-1
## cp dangling symlink
ln -s nowhere l; bb cp l m; echo "rc=$?"; bb cp -d l m; echo "rc=$?"; ls -l m | cut -c1-1
## cp -f over unwritable file
echo A > a; echo B > b; chmod 400 b; bb cp a b; echo "rc=$?"; bb cp -f a b; echo "rc=$?"; cat b; ls -l b | cut -c1-10
## cp over a read-only file by non-force
echo A > a; echo B > b; chmod 400 b; bb cp a b; echo "rc=$?"; cat b; ls -l b | cut -c1-10
## cp -i yes
echo A > a; echo B > b; echo y | bb cp -i a b; echo "rc=$?"; cat b
## cp -i no
echo A > a; echo B > b; echo n | bb cp -i a b; echo "rc=$?"; cat b
## cp -n does not overwrite
echo A > a; echo B > b; bb cp -n a b; echo "rc=$?"; cat b
## cp -n then -i last wins
echo A > a; echo B > b; echo y | bb cp -n -i a b; cat b; echo B > b; bb cp -i -n a b; cat b
## cp -u only newer
echo A > a; echo B > b; touch -d '2000-01-01' b; bb cp -u a b; cat b; echo C > c; touch -d '2000-01-01' c; echo D > d; touch -d '2010-01-01' d; bb cp -u c d; cat d
## cp -v
echo A > a; bb cp -v a b; mkdir d; touch d/f; bb cp -rv d e | sort
## cp -l hard link
echo A > a; bb cp -l a b; ls -li a b | awk '{print $1}' | sort -u | wc -l
## cp -s symbolic link
echo A > a; bb cp -s a b; readlink b
## cp -s relative into directory
echo A > a; mkdir d; bb cp -s ../a d/; readlink d/a
## cp -l and -s conflict
echo A > a; bb cp -l -s a b; echo "rc=$?"
## cp -l -f replaces
echo A > a; echo B > b; bb cp -lf a b; cat b; ls -i a b | awk '{print $1}' | uniq | wc -l
## cp -lr tree
mkdir -p d/e; touch d/f d/e/g; bb cp -lr d x; ls -i d/f x/f | awk '{print $1}' | uniq | wc -l
## cp -s dangling source
bb cp -s nowhere l; echo "rc=$?"; readlink l
## cp hard links in the tree are preserved
mkdir d; echo A > d/a; ln d/a d/b; bb cp -R d x; ls -i x/a x/b | awk '{print $1}' | uniq | wc -l
## cp a b with hard links among operands
echo A > a; ln a b; mkdir d; bb cp a b d; ls -i d/a d/b | awk '{print $1}' | uniq | wc -l
## cp -T
mkdir d; echo A > a; bb cp -T a d; echo "rc=$?"; bb cp -T a b; cat b
## cp -T with directories
mkdir d e; touch d/f; bb cp -rT d e; ls e; bb cp -rT d x; ls x
## cp -T three operands
touch a b c; bb cp -T a b c; echo "rc=$?"
## cp -t
mkdir d; touch a b; bb cp -t d a b; ls d
## cp -t single source
mkdir d; touch a; bb cp -t d a; ls d; bb cp -t d; echo "rc=$?"
## cp -t not a directory
touch a b; bb cp -t b a; echo "rc=$?"
## cp --target-directory=
mkdir d; touch a; bb cp --target-directory=d a; ls d
## cp -T and -t
mkdir d; touch a; bb cp -T -t d a; echo "rc=$?"
## cp --parents
mkdir -p a/b d; echo X > a/b/f; bb cp --parents a/b/f d; find d | sort
## cp --parents to non-directory
mkdir -p a/b; echo X > a/b/f; touch d; bb cp --parents a/b/f d; echo "rc=$?"
## cp --parents with several
mkdir -p a/b c d; touch a/b/f c/g; bb cp --parents a/b/f c/g d; find d | sort
## cp --remove-destination
echo A > a; echo B > b; ln b c; bb cp --remove-destination a b; cat b c
## cp --remove-destination over symlink
echo A > a; echo B > t; ln -s t l; bb cp --remove-destination a l; cat t; ls -l l | cut -c1-1
## cp long options
echo A > a; mkdir d; bb cp --force --verbose --recursive --no-clobber a d; bb cp --archive --interactive --link --symbolic-link --dereference --no-dereference --update --no-target-directory a b < /dev/null; echo "rc=$?"
## cp --reflink=auto
echo A > a; bb cp --reflink=auto a b; cat b
## cp --reflink=always on non-btrfs fails
echo A > a; bb cp --reflink=always a b; echo "rc=$?"; bb cp --reflink a c; echo "rc=$?"
## cp --reflink=bogus
echo A > a; bb cp --reflink=bogus a b; echo "rc=$?"
## cp --sparse=always is accepted
echo A > a; bb cp --sparse=always a b; cat b; bb cp --sparse=bogus a c; echo "rc=$?"
## cp sparse file keeps content
dd if=/dev/zero of=s bs=1 count=1 seek=100000 2>/dev/null; bb cp s t; cmp s t && echo same
## cp large file
seq 1 300000 > big; bb cp big copy; cmp big copy && echo same
## cp empty file
: > e; bb cp e f; ls -l f | awk '{print $5}'
## cp from fifo
mkfifo p; (echo data > p &); bb cp p f; cat f
## cp -R of a fifo copies the fifo
mkfifo p; bb cp -R p q; ls -l q | cut -c1-1
## cp -a of a fifo
mkfifo p; bb cp -a p q; ls -l q | cut -c1-1
## cp /dev/null creates empty file
bb cp /dev/null n; ls -l n | cut -c1-10,20-30
## cp -R of device /dev/null [root]
bb cp -R /dev/null n; echo "rc=$?"
## cp unreadable source
echo A > a; chmod 000 a; bb cp a b; echo "rc=$?"; ls
## cp into unwritable directory
echo A > a; mkdir d; chmod 555 d; bb cp a d; echo "rc=$?"; chmod 755 d
## cp -r unreadable subdirectory
mkdir -p d/e; chmod 000 d/e; bb cp -r d x; echo "rc=$?"; chmod 755 d/e; find x | sort
## cp -r tree with a file in an unreadable directory
mkdir -p d/e; touch d/e/f d/g; chmod 000 d/e; bb cp -rp d x; echo "rc=$?"; chmod 755 d/e x/e; find x | sort
## cp -r into an existing tree overwrites
mkdir -p d x; echo NEW > d/f; echo OLD > x/f; echo KEEP > x/g; bb cp -r d/. x; cat x/f x/g
## cp -r dir over file in tree
mkdir -p d/s x; touch x/s; bb cp -r d x2; bb cp -r d/. x; echo "rc=$?"
## cp file over directory
touch a; mkdir b; bb cp a b/; ls b
## cp file onto directory name with trailing slash missing
touch a; bb cp a nodir/; echo "rc=$?"
## cp file to trailing slash on file
touch a b; bb cp a b/; echo "rc=$?"
## cp no operands
bb cp; echo "rc=$?"; bb cp a; echo "rc=$?"
## cp bad option
bb cp -z a b; echo "rc=$?"
## cp -p with owner keeps ownership [root]
echo A > a; bb cp -p a b; stat -c %u:%g b
## cp -a symlinks inside tree to directories
mkdir -p d/s; ln -s s d/l; bb cp -a d x; ls -l x | cut -c1-1
## cp -rL tree with symlink loop
mkdir d; ln -s . d/self; bb cp -rL d x; echo "rc=$?"
## cp recursion with symlink to parent
mkdir -p d/e; ln -s .. d/e/up; bb cp -r d x; echo "rc=$?"; ls -l x/e | cut -c1-1
## cp source and dest are the same file via dir
mkdir d; touch d/f; bb cp d/f d; echo "rc=$?"
## cp directory onto itself
mkdir d; bb cp -r d d; echo "rc=$?"
## cp with spaces and newlines in names
echo A > 'a b'; bb cp 'a b' 'c d'; cat 'c d'; printf 'x' > "$(printf 'n\nl')"; bb cp "$(printf 'n\nl')" m; cat m
## cp -- dash file
echo A > ./-a; bb cp -- -a b; cat b
## cp -rv nested ordering independent
mkdir -p d/e/f; touch d/a d/e/b d/e/f/c; bb cp -rv d x | sort
## cp -i with unwritable existing file asks nothing without -i
echo A > a; echo B > b; chmod 400 b; echo n | bb cp -i a b; echo "rc=$?"; cat b
## cp -fi both: last wins
echo A > a; echo B > b; echo n | bb cp -f -i a b; cat b
## cp -p time preserved for directory contents
mkdir d; touch -d '2001-01-01' d/f; bb cp -rp d x; stat -c %Y x/f
## cp -pr preserves mode of unwritable directory
mkdir d; touch d/f; chmod 555 d; bb cp -pr d x; echo "rc=$?"; ls -ld x | cut -c1-10; chmod 755 d x
## cp -r source dir mode 000 is copied with umask [root]
mkdir d; chmod 000 d; bb cp -r d x; echo "rc=$?"; ls -ld x | cut -c1-10; chmod 755 d x
