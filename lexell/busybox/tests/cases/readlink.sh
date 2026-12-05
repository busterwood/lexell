## readlink a symlink
ln -s target l; bb readlink l
## readlink -n
ln -s target l; bb readlink -n l | od -c | head -2
## readlink not a symlink is silent
touch f; bb readlink f; echo "rc=$?"
## readlink -v not a symlink
touch f; bb readlink -v f; echo "rc=$?"
## readlink -v missing
bb readlink -v nofile; echo "rc=$?"
## readlink missing is silent
bb readlink nofile; echo "rc=$?"
## readlink no operand
bb readlink; echo "rc=$?"
## readlink two operands
bb readlink a b; echo "rc=$?"
## readlink -f resolves
mkdir d; ln -s d l; ln -s l m; bb readlink -f m | sed "s|^.*/d$|d|"
## readlink -f missing last component
mkdir d; bb readlink -f d/new | sed "s|^.*/d/new$|d/new|"
## readlink -f missing directory
bb readlink -f nodir/new; echo "rc=$?"
## readlink -f dangling symlink
ln -s missing l; bb readlink -f l | sed "s|^.*/missing$|missing|"
## readlink -f dangling symlink absolute
ln -s /tmp/bb_nonexistent_zz l; bb readlink -f l
## readlink -f .. and slashes
mkdir -p a/b; bb readlink -f a//b/../b/ | sed "s|^.*/a/b$|a/b|"
## readlink -f /
bb readlink -f /; bb readlink -f //; bb readlink -f /.
## readlink -f -n
mkdir d; bb readlink -fn d | sed "s|^.*/d$|d|" | od -c | head -2
## readlink -fv missing
bb readlink -fv nodir/x; echo "rc=$?"
## readlink -s -q are accepted
ln -s t l; bb readlink -s l; bb readlink -q l; bb readlink -sq nofile; echo "rc=$?"
## readlink relative link text
mkdir d; ln -s ../x d/l; bb readlink d/l
## readlink long target
t=$(printf 'x%.0s' $(seq 1 500)); ln -s $t l; bb readlink l | wc -c
## readlink -f loop
ln -s a b; ln -s b a; bb readlink -f a; echo "rc=$?"
## readlink bad option
bb readlink -z l; echo "rc=$?"
## readlink -f empty
bb readlink -f ""; echo "rc=$?"
## readlink -f trailing slash on file
touch f; bb readlink -f f/; echo "rc=$?"
## readlink trailing slash on link
mkdir d; ln -s d l; bb readlink l/; echo "rc=$?"
## readlink -f missing path with doubled slashes
mkdir d; bb readlink -f d//new// | sed "s|^.*/d/new$|d/new|"
