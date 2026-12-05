## chmod octal
touch f; bb chmod 600 f; ls -l f | cut -c1-10; bb chmod 0755 f; ls -l f | cut -c1-10; bb chmod 7777 f; ls -l f | cut -c1-10
## chmod symbolic
touch f; bb chmod u+x f; ls -l f | cut -c1-10; bb chmod go-r f; ls -l f | cut -c1-10; bb chmod a=rw f; ls -l f | cut -c1-10
## chmod comma clauses
touch f; bb chmod u=rwx,g=rx,o= f; ls -l f | cut -c1-10; bb chmod u+s,g+s,o+t f; ls -l f | cut -c1-10
## chmod copy permissions
touch f; chmod 640 f; bb chmod o=g f; ls -l f | cut -c1-10; bb chmod g+u f; ls -l f | cut -c1-10; bb chmod u=o f; ls -l f | cut -c1-10
## chmod X on files and directories
touch f; mkdir d; chmod 644 f; chmod 644 d; bb chmod a+X f d; ls -ld f d | cut -c1-10; chmod u+x f; bb chmod a+X f; ls -l f | cut -c1-10
## chmod uses umask when who is missing
umask 022; touch f; bb chmod +w f; ls -l f | cut -c1-10; chmod 000 f; bb chmod +rwx f; ls -l f | cut -c1-10
## chmod = without who clears all
umask 077; touch f; chmod 777 f; bb chmod = f; ls -l f | cut -c1-10; bb chmod =rw f; ls -l f | cut -c1-10
## chmod - without who respects umask
umask 022; touch f; chmod 777 f; bb chmod -w f; ls -l f | cut -c1-10
## chmod -R
mkdir -p d/e; touch d/f d/e/g; bb chmod -R 700 d; find d -exec ls -ld {} + | cut -c1-10 | sort | uniq -c
## chmod -R symbolic
mkdir -p d/e; touch d/f d/e/g; bb chmod -R go-rwx,u+x d; find d | sort | xargs ls -ld | cut -c1-10
## chmod -R does not follow symlinks below the top
mkdir -p d x; touch x/f; ln -s ../x d/l; chmod 644 x/f; bb chmod -R 750 d; ls -l x/f | cut -c1-10
## chmod follows a symlink given on the command line
touch t; ln -s t l; bb chmod 600 l; ls -l t | cut -c1-10
## chmod -R of a symlink to a directory operand
mkdir d; touch d/f; ln -s d l; chmod 644 d/f; bb chmod -R 750 l; ls -l d/f | cut -c1-10
## chmod -v
touch f; bb chmod -v 600 f; bb chmod -v 600 f; bb chmod -v u+x f
## chmod -c reports only changes
touch f; bb chmod -c 600 f; bb chmod -c 600 f; bb chmod -c a+r f
## chmod -vc -R
mkdir d; touch d/f; bb chmod -vR 755 d | sort
## chmod -f hides errors
bb chmod -f 600 nofile; echo "rc=$?"; bb chmod 600 nofile; echo "rc=$?"
## chmod missing file continues
touch f; bb chmod 600 nofile f; echo "rc=$?"; ls -l f | cut -c1-10
## chmod invalid mode
touch f; bb chmod 888 f; echo "rc=$?"; bb chmod u+q f; echo "rc=$?"; bb chmod 77777 f; echo "rc=$?"; bb chmod u f; echo "rc=$?"
## chmod invalid mode on missing file
bb chmod z+x nofile; echo "rc=$?"
## chmod option-like mode -w
touch f; chmod 666 f; bb chmod -w f; ls -l f | cut -c1-10
## chmod option-like mode with -R before
mkdir d; chmod 777 d; bb chmod -R -w d; ls -ld d | cut -c1-10
## chmod -rwx style modes
touch f; chmod 777 f; bb chmod -rwx f; ls -l f | cut -c1-10
## chmod mode after file is not a mode
touch f; bb chmod 600 f -r; echo "rc=$?"
## chmod -- before mode
touch f; bb chmod -- 600 f; ls -l f | cut -c1-10
## chmod -- with option-like mode
touch f; chmod 777 f; bb chmod -- -w f; echo "rc=$?"; ls -l f | cut -c1-10
## chmod no operands
bb chmod; echo "rc=$?"; bb chmod 600; echo "rc=$?"
## chmod bad option
bb chmod -z 600 f; echo "rc=$?"
## chmod empty clause and empty mode
touch f; chmod 640 f; bb chmod "" f; echo "rc=$?"; bb chmod "," f; ls -l f | cut -c1-10; bb chmod "u+x,,g+w," f; ls -l f | cut -c1-10
## chmod multiple ops in one clause
touch f; bb chmod u+x-w+r f; ls -l f | cut -c1-10; bb chmod a+r-w=x f; ls -l f | cut -c1-10
## chmod who list repeats
touch f; bb chmod uug=rw f; ls -l f | cut -c1-10; bb chmod ao+x f; ls -l f | cut -c1-10
## chmod s and t on directory
mkdir d; bb chmod g+s,o+t d; ls -ld d | cut -c1-10; bb chmod g-s,o-t d; ls -ld d | cut -c1-10
## chmod setuid with u only
touch f; bb chmod u+s f; ls -l f | cut -c1-10; bb chmod g+s f; ls -l f | cut -c1-10; bb chmod +s f; ls -l f | cut -c1-10
## chmod permission denied on read-only fs path component
mkdir d; touch d/f; chmod 000 d; bb chmod 600 d/f; echo "rc=$?"; chmod 755 d
## chmod -R directory unreadable
mkdir -p d/e; chmod 000 d/e; bb chmod -R 755 d; echo "rc=$?"; chmod 755 d/e; ls -ld d d/e | cut -c1-10
## chmod -R on missing
bb chmod -R 755 nodir; echo "rc=$?"
## chmod octal with leading zeros and 8
touch f; bb chmod 0000755 f; echo "rc=$?"; bb chmod 08 f; echo "rc=$?"
## chmod -c -v -f combined letters
touch f; bb chmod -vcf 600 f; bb chmod -fc 700 nofile f
## chmod mode equals mode of directory (S_IFDIR with X)
mkdir d; chmod 600 d; bb chmod u+X d; ls -ld d | cut -c1-10
## chmod to a fifo and symlink -R below
mkfifo p; bb chmod 600 p; ls -l p | cut -c1-10
