## rmdir simple
mkdir d; bb rmdir d; ls
## rmdir several
mkdir a b c; bb rmdir a b c; ls
## rmdir missing
bb rmdir nodir; echo "rc=$?"
## rmdir not empty
mkdir d; touch d/f; bb rmdir d; echo "rc=$?"; ls d
## rmdir continues after an error
mkdir a c; bb rmdir a nodir c; echo "rc=$?"; ls
## rmdir file
touch f; bb rmdir f; echo "rc=$?"
## rmdir -p
mkdir -p a/b/c; bb rmdir -p a/b/c; echo "rc=$?"; ls
## rmdir -p stops at non-empty parent
mkdir -p a/b/c; touch a/f; bb rmdir -p a/b/c; echo "rc=$?"; find . | sort
## rmdir -p with trailing slash
mkdir -p a/b; bb rmdir -p a/b/; echo "rc=$?"; ls
## rmdir -p with one component
mkdir a; bb rmdir -p a; echo "rc=$?"; ls
## rmdir -p absolute path stops at /
mkdir -p a/b; bb rmdir -p "$PWD/a/b"; echo "rc=$?" | sed "s|$PWD||"
## rmdir -v
mkdir -p a/b; bb rmdir -v a/b a; echo "rc=$?"
## rmdir -pv
mkdir -p a/b/c; bb rmdir -pv a/b/c
## rmdir --ignore-fail-on-non-empty
mkdir d; touch d/f; bb rmdir --ignore-fail-on-non-empty d; echo "rc=$?"; ls d
## rmdir --ignore-fail-on-non-empty still fails on other errors
bb rmdir --ignore-fail-on-non-empty nodir; echo "rc=$?"
## rmdir --parents --verbose
mkdir -p a/b; bb rmdir --parents --verbose a/b
## rmdir no operands
bb rmdir; echo "rc=$?"
## rmdir bad option
bb rmdir -x d; echo "rc=$?"
## rmdir symlink to dir
mkdir d; ln -s d l; bb rmdir l; echo "rc=$?"; ls
## rmdir current dir
mkdir d; cd d; bb rmdir .; echo "rc=$?"
## rmdir dotdot
mkdir d; cd d; bb rmdir ..; echo "rc=$?"
## rmdir empty string
bb rmdir ""; echo "rc=$?"
## rmdir -p relative with dot
mkdir -p a/b; bb rmdir -p ./a/b; echo "rc=$?"; ls
## rmdir -p permission denied on parent
mkdir -p a/b; chmod 555 a; bb rmdir -p a/b; echo "rc=$?"; chmod 755 a; find . | sort
