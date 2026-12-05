## mkdir simple
bb mkdir d; ls -ld d | cut -c1-10
## mkdir several
bb mkdir a b c; ls
## mkdir existing
mkdir d; bb mkdir d; echo "rc=$?"
## mkdir existing continues
mkdir d; bb mkdir d e; echo "rc=$?"; ls
## mkdir missing parent
bb mkdir a/b/c; echo "rc=$?"
## mkdir -p creates parents
bb mkdir -p a/b/c; find . | sort
## mkdir -p existing is fine
mkdir -p a/b; bb mkdir -p a/b; echo "rc=$?"
## mkdir -p over a file
touch f; bb mkdir -p f; echo "rc=$?"; bb mkdir -p f/g; echo "rc=$?"
## mkdir -p trailing slashes and doubled slashes
bb mkdir -p a//b///c//; find . | sort
## mkdir -p . and /
bb mkdir -p . / ; echo "rc=$?"
## mkdir -m octal
bb mkdir -m 700 d; bb mkdir -m 0755 e; bb mkdir -m 1777 t; bb mkdir -m 2755 s; ls -ld d e t s | cut -c1-10
## mkdir -m symbolic
bb mkdir -m u=rwx,g=rx,o= d; bb mkdir -m a+rwx e; bb mkdir -m g-w,o+t f; ls -ld d e f | cut -c1-10
## mkdir -m invalid
bb mkdir -m 999 d; echo "rc=$?"; bb mkdir -m u=z d; echo "rc=$?"; bb mkdir -m 77777 d; echo "rc=$?"; ls
## mkdir -m with -p applies to last component only
umask 022; bb mkdir -p -m 700 a/b/c; ls -ld a a/b a/b/c | cut -c1-10
## mkdir -p with umask 077 intermediate dirs
umask 077; bb mkdir -p a/b/c; ls -ld a a/b a/b/c | cut -c1-10
## mkdir -p with umask 0777
umask 0777; bb mkdir -p a/b/c; echo "rc=$?"; chmod -R u+rwx a 2>/dev/null; find a | sort
## mkdir umask is applied
umask 077; bb mkdir d; ls -ld d | cut -c1-10
## mkdir -v
bb mkdir -v a b; bb mkdir -pv x/y/z x/y/w
## mkdir --verbose --parents --mode
bb mkdir --verbose --parents --mode=750 q/r; ls -ld q q/r | cut -c1-10
## mkdir -p -v existing prints nothing
mkdir -p a/b; bb mkdir -pv a/b/c
## mkdir without operands
bb mkdir; echo "rc=$?"
## mkdir bad option
bb mkdir -z d; echo "rc=$?"
## mkdir -m without argument
bb mkdir -m; echo "rc=$?"
## mkdir permission denied
mkdir ro; chmod 555 ro; bb mkdir ro/x; echo "rc=$?"
## mkdir -p permission denied midway
mkdir ro; chmod 555 ro; bb mkdir -p ro/x/y; echo "rc=$?"
## mkdir empty name
bb mkdir ""; echo "rc=$?"; bb mkdir -p ""; echo "rc=$?"
## mkdir dangling symlink
ln -s nowhere l; bb mkdir l; echo "rc=$?"; bb mkdir -p l; echo "rc=$?"
## mkdir -p through symlink to directory
mkdir real; ln -s real l; bb mkdir -p l/sub; ls real
## mkdir -m on -p existing does not chmod
mkdir -m 700 d; bb mkdir -p -m 755 d; ls -ld d | cut -c1-10
## mkdir -- dash name
bb mkdir -- -d; ls
## mkdir long name
n=$(printf 'x%.0s' $(seq 1 300)); bb mkdir $n; echo "rc=$?"
## mkdir -m setgid via 2000
bb mkdir -m 2770 sg; ls -ld sg | cut -c1-10
## mkdir -p -m for existing last component under a new parent
bb mkdir -p -m 711 a/b/c; ls -ld a a/b a/b/c | cut -c1-10
