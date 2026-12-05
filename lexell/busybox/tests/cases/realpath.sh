## realpath of dot
bb realpath . | sed "s|^.*$|cwd|"
## realpath of relative path
mkdir -p a/b; bb realpath a/b | sed "s|^.*/a/b$|a/b|"
## realpath of .. components
mkdir -p a/b; bb realpath a/b/../b/. | sed "s|^.*/a/b$|a/b|"
## realpath resolves symlinks
mkdir d; ln -s d l; bb realpath l | sed "s|^.*/d$|d|"
## realpath missing last component
mkdir d; bb realpath d/new | sed "s|^.*/d/new$|d/new|"
## realpath missing directory
bb realpath nodir/new; echo "rc=$?"
## realpath several operands with failure
mkdir d; bb realpath d nodir/x d | sed "s|^.*/d$|d|"; echo "rc=$?"
## realpath no operand
bb realpath; echo "rc=$?"
## realpath -- (BusyBox does not parse options)
bb realpath -- ; echo "rc=$?"
## realpath root
bb realpath /; bb realpath //; bb realpath /./
## realpath dangling symlink
ln -s missing l; bb realpath l | sed "s|^.*/missing$|missing|"
## realpath dangling symlink to missing directory
ln -s nodir/x l; bb realpath l; echo "rc=$?"
## realpath empty
bb realpath ""; echo "rc=$?"
## realpath symlink loop
ln -s a b; ln -s b a; bb realpath a; echo "rc=$?"
## realpath file with trailing slash
touch f; bb realpath f/; echo "rc=$?"
## realpath missing path with trailing slashes
mkdir d; bb realpath d/new/// | sed "s|^.*/d/new$|d/new|"
## realpath missing with leading double slash
bb realpath //tmp/zz_not_here_1; bb realpath //nodir_zz/x; echo "rc=$?"
## realpath absolute missing top-level
bb realpath /zz_not_here_2
## realpath to /dev/full
bb realpath . > /dev/full; echo "rc=$?"
