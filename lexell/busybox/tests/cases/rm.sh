## rm a file
touch f; bb rm f; ls
## rm several
touch a b c; bb rm a b c; ls
## rm missing file
bb rm nofile; echo "rc=$?"
## rm -f missing file
bb rm -f nofile; echo "rc=$?"
## rm -f no operands
bb rm -f; echo "rc=$?"
## rm no operands
bb rm; echo "rc=$?"
## rm directory without -r
mkdir d; bb rm d; echo "rc=$?"; ls
## rm -r directory tree
mkdir -p d/e/f; touch d/a d/e/b d/e/f/c; bb rm -r d; echo "rc=$?"; ls
## rm -R is the same
mkdir -p d/e; touch d/a; bb rm -R d; ls
## rm -rf missing and present
mkdir d; touch d/f; bb rm -rf d nothing; echo "rc=$?"; ls
## rm . and ..
mkdir d; cd d; bb rm -r .; echo "rc=$?"; bb rm -r ..; echo "rc=$?"; bb rm -rf ./; echo "rc=$?"; bb rm -rf ../d/.; echo "rc=$?"; bb rm -rf x/..; echo "rc=$?"
## rm -v
touch a; mkdir d; touch d/b; bb rm -v a; bb rm -rv d
## rm -i yes
touch f; echo y | bb rm -i f; echo "rc=$?"; ls
## rm -i no
touch f; echo n | bb rm -i f; echo "rc=$?"; ls
## rm -i empty stdin answers no
touch f; bb rm -i f < /dev/null; echo "rc=$?"; ls
## rm -i answer with leading blanks and capital
touch f g; printf '  Yes please\nYES\n' | bb rm -i f g; ls
## rm -i two files one stdin
touch a b c; printf 'y\nn\ny\n' | bb rm -i a b c; ls
## rm -ri directory
mkdir -p d/e; touch d/a d/e/b; printf 'y\ny\ny\ny\ny\ny\n' | bb rm -ri d; echo "rc=$?"; ls
## rm -ri declining directory removal keeps it
mkdir -p d/e; touch d/a; printf 'y\nn\ny\n' | bb rm -ri d; echo "rc=$?"; find . | sort
## rm -ri not descending
mkdir -p d; touch d/a; echo n | bb rm -ri d; echo "rc=$?"; find . | sort
## rm -f overrides -i (last wins)
touch f; echo n | bb rm -i -f f; echo "rc=$?"; ls
## rm -i overrides -f (last wins)
touch f; echo n | bb rm -f -i f; echo "rc=$?"; ls
## rm read-only file not on a tty removes silently
touch f; chmod 400 f; bb rm f; echo "rc=$?"; ls
## rm symlink removes link only
touch t; ln -s t l; bb rm l; ls
## rm dangling symlink
ln -s nowhere l; bb rm l; ls
## rm symlink to directory does not descend
mkdir d; touch d/f; ln -s d l; bb rm -r l; find . | sort
## rm directory not readable
mkdir d; touch d/f; chmod 000 d; bb rm -r d; echo "rc=$?"; chmod 755 d; ls d
## rm file in unwritable directory
mkdir d; touch d/f; chmod 555 d; bb rm d/f; echo "rc=$?"; chmod 755 d; ls d
## rm -rf unwritable subdirectory
mkdir -p d/s; touch d/s/f; chmod 555 d/s; bb rm -rf d; echo "rc=$?"; chmod 755 d/s; find . | sort
## rm file as directory component
touch f; bb rm f/x; echo "rc=$?"
## rm -- dash name
touch ./-x; bb rm -- -x; ls
## rm bad option
bb rm -z f; echo "rc=$?"
## rm -rv many entries sorted
mkdir d; for i in 1 2 3 4 5 6 7 8; do touch d/f$i; done; bb rm -rv d | sort
## rm deep tree
p=d; for i in $(seq 1 60); do p=$p/d; done; mkdir -p $p; touch $p/f; bb rm -r d; ls
## rm -r trailing slash on directory
mkdir d; touch d/f; bb rm -r d/; echo "rc=$?"; ls
## rm trailing slash on a file
touch f; bb rm f/; echo "rc=$?"; ls
## rm empty operand
bb rm ""; echo "rc=$?"; bb rm -f ""; echo "rc=$?"
## rm after a failure continues
touch a; bb rm nofile a; echo "rc=$?"; ls
## rm of a fifo and a socket-like special file
mkfifo p; bb rm p; ls
