## link creates a hard link
echo data > a; bb link a b; cat b; ls -l a | awk '{print $2}'
## link missing source
bb link nofile b; echo "rc=$?"
## link existing target
touch a b; bb link a b; echo "rc=$?"
## link to a directory
mkdir d; bb link d e; echo "rc=$?"
## link needs two operands
bb link; echo "rc=$?"; bb link a; echo "rc=$?"; bb link a b c; echo "rc=$?"
## link bad option
bb link -x a b; echo "rc=$?"
## link into directory does not append name
mkdir d; touch a; bb link a d; echo "rc=$?"
## link symlink source
touch t; ln -s t l; bb link l m; ls -l m | cut -c1-1
## link -- operands
touch ./-a; bb link -- -a b; ls
## link permission denied
mkdir d; touch a; chmod 555 d; bb link a d/b; echo "rc=$?"; chmod 755 d
