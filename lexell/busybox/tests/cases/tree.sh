## tree empty directory
mkdir d; bb tree d
## tree dot
mkdir d; touch a b; bb tree
## tree single file
touch f; bb tree
## tree sorted
touch b a c B A _x 1; bb tree
## tree hides dotfiles
touch a .h; mkdir .hd; touch .hd/x; bb tree
## tree nested
mkdir -p a/b/c d; touch a/b/c/f a/g d/h; bb tree
## tree last entry branches
mkdir -p a/x a/y b; touch a/x/1 a/y/2 b/3; bb tree
## tree symlinks
touch f; ln -s f l; ln -s nowhere dang; mkdir d; ln -s d ld; bb tree
## tree symlink to dir is not followed
mkdir -p d/sub; touch d/sub/x; ln -s d l; bb tree
## tree absolute symlink
ln -s /etc/passwd l; bb tree
## tree directory argument
mkdir -p d/e; touch d/f d/e/g; bb tree d
## tree several arguments
mkdir -p d e; touch d/1 e/2; bb tree d e
## tree argument with trailing slash
mkdir -p d/e; touch d/f; bb tree d/
## tree argument with path
mkdir -p d/e/f; touch d/e/f/x; bb tree d/e
## tree missing argument
bb tree nodir; echo "rc=$?"
## tree missing and present
mkdir d; touch d/f; bb tree nodir d; echo "rc=$?"
## tree file argument
touch f; bb tree f; echo "rc=$?"
## tree unreadable directory
mkdir -p d/e; touch d/f; chmod 000 d/e; bb tree d; echo "rc=$?"; chmod 755 d/e
## tree unreadable top directory
mkdir d; chmod 000 d; bb tree d; echo "rc=$?"; chmod 755 d
## tree unsearchable directory
mkdir -p d/e; touch d/e/f; chmod 600 d/e; bb tree d; echo "rc=$?"; chmod 755 d/e
## tree counts
mkdir -p a/b c; touch a/1 a/b/2 c/3 4; ln -s 4 l; bb tree | tail -2
## tree counts of symlink to directory
mkdir d; ln -s d l; bb tree | tail -1
## tree option as file name
mkdir d; touch d/f; bb tree -a d; echo "rc=$?"
## tree dash dash
mkdir d; bb tree -- d; echo "rc=$?"
## tree names with spaces
mkdir 'a b'; touch 'a b/c d'; bb tree
## tree names with newlines
touch "$(printf 'a\nb')"; bb tree
## tree names with unicode
mkdir 'é'; touch 'é/日本'; bb tree
## tree names that are options
touch ./-x; bb tree
## tree deep nesting
d=a; for i in 1 2 3 4 5 6 7 8; do mkdir -p $d/b; d=$d/b; done; touch $d/f; bb tree | head -30
## tree very deep nesting stops
d=a; for i in $(seq 1 200); do d=$d/b; done; mkdir -p $d; bb tree | wc -l
## tree hidden argument
mkdir .h; touch .h/x; bb tree .h
## tree dot argument explicit
touch a; bb tree .
## tree dotdot
mkdir d; touch d/a; cd d; bb tree ..
## tree relative path with dots
mkdir -p d/e; touch d/e/f; bb tree ./d/../d
## tree absolute path
mkdir d; touch d/f; bb tree "$PWD/d" | sed "s#$PWD#PWD#"
## tree fifo and socket
mkfifo p; python3 -c 'import socket; s=socket.socket(socket.AF_UNIX); s.bind("sock")'; bb tree
## tree device
bb tree /dev/null; echo "rc=$?"
## tree many entries
for i in $(seq 1 120); do touch f$i; done; bb tree | tail -3
## tree sorts digits as strings
touch f1 f10 f2 f100; bb tree
## tree symlink long target
ln -s "$(printf 'a%.0s' $(seq 1 300))" l; bb tree | wc -c
## tree write error
touch f; bb tree > /dev/full; echo "rc=$?"
## tree restores cwd
mkdir -p a/b; bb tree >/dev/null; pwd | sed "s#$PWD#PWD#"
## tree with empty argument
bb tree ''; echo "rc=$?"
## tree directory with only hidden files
mkdir d; touch d/.a; bb tree d
## tree directory removed while listing is not testable; permission-only dir
mkdir -p d/e; chmod 000 d/e; bb tree; echo "rc=$?"; chmod 755 d/e
