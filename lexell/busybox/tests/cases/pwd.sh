## pwd prints the directory
mkdir -p a/b; cd a/b; bb pwd | sed "s|^.*/a/b$|OK|"
## pwd -P resolves symlinks
mkdir real; ln -s real link; cd link; bb pwd -P | sed 's|^.*/real$|real|'
## pwd -L keeps PWD when valid
mkdir real; ln -s real link; cd link; bb pwd -L | sed 's|^.*/link$|link|'; bb pwd | sed 's|^.*/link$|link|'
## pwd -L with bad PWD
mkdir d; cd d; PWD=/nonexistent bb pwd -L | sed 's|^.*/d$|d|'
## pwd -L with dot component in PWD
mkdir d; cd d; PWD="$PWD/../d" bb pwd -L | sed 's|^.*/d$|d|'
## pwd -L relative PWD
mkdir d; cd d; PWD=d bb pwd -L | sed 's|^.*/d$|d|'
## pwd -L unset PWD
mkdir d; cd d; env -u PWD "$(command -v bash)" -c 'true' ; (unset PWD; bb pwd -L) | sed 's|^.*/d$|d|'
## pwd -L PWD with dotfile name
mkdir .d; cd .d; bb pwd -L | sed 's|^.*/\.d$|dotd|'
## pwd -L PWD with dotdot-ish names
mkdir ..x; cd ..x; bb pwd -L | sed 's|^.*/\.\.x$|dotdotx|'
## pwd -L ending in slash dot
mkdir d; cd d; PWD="$PWD/." bb pwd -L | sed 's|^.*/d$|d|'
## pwd deleted directory
mkdir d; cd d; rmdir ../d; bb pwd; echo "rc=$?"
## pwd bad option
bb pwd -x; echo "rc=$?"
## pwd extra operand is ignored
bb pwd extra | sed 's|^.*$|ok|'
## pwd -LP
bb pwd -LP | sed 's|^.*$|ok|'
## pwd to /dev/full
bb pwd > /dev/full; echo "rc=$?"
## pwd --help
bb pwd --help; echo "rc=$?"
