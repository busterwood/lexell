## ln hard link
echo hi > a; bb ln a b; cat b; ls -li a b | awk '{print $2}' | sort -u | wc -l
## ln -s symbolic
echo hi > a; bb ln -s a b; cat b; readlink b
## ln -s dangling target
bb ln -s nowhere l; ls -l l | sed 's/.* l/l/'
## ln existing destination
touch a b; bb ln a b; echo "rc=$?"
## ln -f replaces
echo A > a; echo B > b; bb ln -f a b; cat b
## ln -sf replaces symlink
touch a b; bb ln -s a l; bb ln -sf b l; readlink l
## ln into a directory
touch a; mkdir d; bb ln a d; ls d; bb ln -s a d/s2; readlink d/s2
## ln several into a directory
touch a b c; mkdir d; bb ln a b c d; ls d
## ln several into a non-directory
touch a b c d; bb ln a b c d; echo "rc=$?"
## ln single operand links in cwd
mkdir d; touch d/f; bb ln d/f; ls; cd d; bb ln -s ../d/f ; ls -l | cut -c1-1
## ln single operand with trailing slash
mkdir -p d/e; cd d; bb ln -s e/ ; ls -l | cut -c1-1
## ln single operand to existing name
touch a; bb ln a; echo "rc=$?"
## ln -n does not dereference
mkdir d; ln -s d l; touch a; bb ln -n a l; echo "rc=$?"; bb ln -nf a l; echo "rc=$?"; ls -l l | cut -c1-1
## ln without -n follows symlink to directory
mkdir d; ln -s d l; touch a; bb ln a l; echo "rc=$?"; ls d
## ln -T
mkdir d; touch a; bb ln -T a d; echo "rc=$?"; bb ln -T a b; ls
## ln -T three operands
touch a b c; bb ln -T a b c; echo "rc=$?"
## ln -b backup
echo A > a; echo B > b; bb ln -b a b; echo "rc=$?"; ls; cat b b~
## ln -bS suffix
echo A > a; echo B > b; bb ln -b -S .bak a b; ls; cat b.bak
## ln -S alone
echo A > a; echo B > b; bb ln -fS .x a b; ls
## ln -v
touch a; bb ln -v a b; bb ln -sv a c; bb ln -sfv a c
## ln missing source hard
bb ln nofile x; echo "rc=$?"
## ln missing source symbolic ok
bb ln -s nofile x; echo "rc=$?"; readlink x
## ln hard link to a dangling symlink works
ln -s nowhere dl; bb ln dl hl; echo "rc=$?"; ls -l hl | cut -c1-1
## ln hard link to directory fails
mkdir d; bb ln d e; echo "rc=$?"
## ln no operands
bb ln; echo "rc=$?"
## ln bad option
bb ln -x a b; echo "rc=$?"
## ln to unwritable directory
touch a; mkdir d; chmod 555 d; bb ln a d/b; echo "rc=$?"; chmod 755 d
## ln -s relative path into directory
mkdir d; touch a; bb ln -s ../a d/l; readlink d/l; ls d
## ln -s with a directory target name using trailing slashes
touch a; mkdir d; bb ln -s a d/; ls d
## ln into dir from a path with slashes strips to last component
mkdir -p x/y d; touch x/y/f; bb ln x/y/f d; ls d; bb ln -s x/y/ d; ls d
## ln -sT
mkdir d; bb ln -sT a d; echo "rc=$?"
## ln source symlink hard-links the target
echo t > t; ln -s t s; bb ln s h; ls -l h | cut -c1-1; cat h
## ln -f same file
echo t > t; bb ln -f t t; echo "rc=$?"; ls; cat t 2>&1
## ln empty operand
bb ln -s "" l; echo "rc=$?"
## ln -- dash
touch ./-a; bb ln -- -a b; ls
## ln -i is not an option in this BusyBox
touch a; bb ln -i a b; echo "rc=$?"
