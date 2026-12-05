## install a file
echo A > a; bb install a b; cat b; ls -l b | cut -c1-10
## install -m
echo A > a; bb install -m 600 a b; ls -l b | cut -c1-10; bb install -m u=rwx,g=rx a c; ls -l c | cut -c1-10
## install -m invalid mode
echo A > a; bb install -m 999 a b; echo "rc=$?"; ls -l b | cut -c1-10
## install mode ignores umask
umask 077; echo A > a; bb install a b; ls -l b | cut -c1-10
## install into directory
echo A > a; mkdir d; bb install a d; ls d; ls -l d/a | cut -c1-10
## install several into directory
touch a b; mkdir d; bb install a b d; ls d
## install several into non-directory
touch a b c; bb install a b c; echo "rc=$?"
## install over existing file
echo A > a; echo B > b; chmod 400 b; bb install a b; echo "rc=$?"; cat b; ls -l b | cut -c1-10
## install missing source
bb install nofile b; echo "rc=$?"; ls
## install a directory without -d fails
mkdir d; bb install d e; echo "rc=$?"
## install -d creates directories
bb install -d a/b/c; find . | sort; ls -ld a a/b a/b/c | cut -c1-10
## install -d existing
mkdir a; bb install -d a; echo "rc=$?"
## install -d with mode
bb install -d -m 700 a; ls -ld a | cut -c1-10
## install -d several and failure
touch f; bb install -d x f/y z; echo "rc=$?"; ls
## install -D creates leading directories
echo A > a; bb install -D a x/y/b; find . | sort
## install -D into existing dir name
echo A > a; mkdir -p d; bb install -D a d/; echo "rc=$?"; find . | sort
## install -D -t
echo A > a; bb install -D -t x/y a; find . | sort
## install -t
mkdir d; touch a b; bb install -t d a b; ls d
## install -t not a directory
touch a b; bb install -t b a; echo "rc=$?"
## install --target-directory
mkdir d; touch a; bb install --target-directory=d a; ls d
## install -t and -d conflict
mkdir d; touch a; bb install -t d -d a; echo "rc=$?"
## install -s and -d conflict
bb install -s -d a; echo "rc=$?"
## install -p preserves times
echo A > a; touch -d '2001-02-03 04:05:06' a; bb install -p a b; stat -c %Y b; bb install a c; test "$(stat -c %Y c)" != 981173106 && echo different
## install -c and -b are accepted
echo A > a; bb install -c a b; bb install -b a c; ls
## install -v
echo A > a; bb install -v a b; mkdir d; bb install -v a d; bb install -dv x/y
## install --verbose --directory --preserve-timestamps --mode --owner --group
echo A > a; bb install --verbose --preserve-timestamps --mode=640 a b; ls -l b | cut -c1-10; bb install --directory --mode=700 --verbose q/r; ls -ld q q/r | cut -c1-10
## install -o -g own ids [root]
echo A > a; bb install -o 0 -g 0 a b; echo "rc=$?"; bb install -o root -g root a c; echo "rc=$?"
## install -o unknown user
echo A > a; bb install -o nosuchuserzz a b; echo "rc=$?"; bb install -g nosuchgroupzz a c; echo "rc=$?"
## install -o numeric not permitted
echo A > a; bb install -o 12345 a b; echo "rc=$?"; ls
## install -o another numeric id [root]
echo A > a; bb install -o 12345 -g 12345 a b; echo "rc=$?"
## install -s runs strip
cp /bin/true t; bb install -s t u; echo "rc=$?"; test -x u && echo ok
## install -s on a non-binary reports strip failure
echo A > a; bb install -s a b 2>&1 | sed 's/^strip: .*/STRIPMSG/'; echo "rc=$?"
## install onto itself
echo A > a; bb install a a; echo "rc=$?"; cat a
## install symlink source copies the target
echo A > t; ln -s t l; bb install l c; ls -l c | cut -c1-1; cat c
## install onto a symlink
echo A > a; echo B > t; ln -s t l; bb install a l; echo "rc=$?"; ls -l l t | cut -c1-1
## install onto a symlink to a directory
echo A > a; mkdir d; ln -s d l; bb install a l; ls d
## install no operands
bb install; echo "rc=$?"; bb install a; echo "rc=$?"
## install -d no operand
bb install -d; echo "rc=$?"
## install bad option
bb install -z a b; echo "rc=$?"
## install -D with -v
echo A > a; bb install -Dv a x/y/b
## install into unwritable directory
echo A > a; mkdir d; chmod 555 d; bb install a d; echo "rc=$?"; chmod 755 d
## install -m 4755 setuid
echo A > a; bb install -m 4755 a b; ls -l b | cut -c1-10
## install file with the mode of the source ignored
echo A > a; chmod 600 a; bb install a b; ls -l b | cut -c1-10
## install -m u+s relative to 0755
echo A > a; bb install -m u+s a b; ls -l b | cut -c1-10
## install -d existing file
touch f; bb install -d f; echo "rc=$?"
## install source hard links stay copies
echo A > a; ln a b; mkdir d; bb install a b d; ls -i d/a d/b | awk '{print $1}' | uniq | wc -l
## install -D to a path with a file component
touch f; echo A > a; bb install -D a f/x/y; echo "rc=$?"
## install -- dash
echo A > ./-a; bb install -- -a b; ls
