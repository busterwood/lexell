## chown to self by number [root]
touch f; bb chown 0 f; echo "rc=$?"; bb chown 0:0 f; echo "rc=$?"; bb chown :0 f; echo "rc=$?"; bb chown 0: f; echo "rc=$?"
## chown by name [root]
touch f; bb chown root f; echo "rc=$?"; bb chown root:root f; echo "rc=$?"; bb chown :root f; echo "rc=$?"; bb chown root: f; echo "rc=$?"
## chown unknown user
touch f; bb chown nosuchuserzz f; echo "rc=$?"; bb chown nosuchuserzz:root f; echo "rc=$?"
## chown unknown group
touch f; bb chown root:nosuchgroupzz f; echo "rc=$?"; bb chown :nosuchgroupzz f; echo "rc=$?"
## chown numeric ids that do not exist [root]
touch f; bb chown 12345 f; echo "rc=$?"; bb chown 12345:23456 f; echo "rc=$?"; bb chown :23456 f; echo "rc=$?"
## chown 4294967295 and larger numbers
touch f; bb chown 4294967295 f; echo "rc=$?"; bb chown 4294967296 f; echo "rc=$?"; bb chown 99999999999 f; echo "rc=$?"
## chown -v [root]
touch f; bb chown -v 0 f; bb chown -v 0:0 f; bb chown -v :0 f
## chown -c reports only changes [root]
touch f; bb chown -c 0 f; bb chown -c 0:0 f
## chown -R [root]
mkdir -p d/e; touch d/f d/e/g; bb chown -Rv 0:0 d | sort
## chown -R -c [root]
mkdir -p d/e; touch d/f; bb chown -Rc 0 d; echo "rc=$?"
## chown -h on a symlink [root]
touch t; ln -s t l; bb chown -hv 0 l; bb chown -v 0 l
## chown -R -h, -P, -L, -H with symlinks [root]
mkdir d x; touch x/f; ln -s ../x d/l; ln -s d top; bb chown -Rv 0 d | sort; echo --; bb chown -RLv 0 d | sort; echo --; bb chown -RHv 0 top | sort; echo --; bb chown -RPv 0 top | sort
## chown -R on a symlink to dir operand default [root]
mkdir d; touch d/f; ln -s d top; bb chown -Rv 0 top | sort
## chown --recursive --verbose --changes [root]
mkdir d; touch d/f; bb chown --recursive --verbose 0 d | sort; bb chown --changes 0 d
## chown --no-dereference --dereference [root]
touch t; ln -s t l; bb chown --no-dereference -v 0 l; bb chown --dereference -v 0 l
## chown -f hides errors
bb chown -f 0 nofile; echo "rc=$?"; bb chown 0 nofile; echo "rc=$?"; bb chown --silent 0 nofile; echo "rc=$?"; bb chown --quiet 0 nofile; echo "rc=$?"
## chown missing file continues [root]
touch f; bb chown 0 nofile f; echo "rc=$?"
## chown no operands
bb chown; echo "rc=$?"; bb chown 0; echo "rc=$?"
## chown bad option
bb chown -z 0 f; echo "rc=$?"
## chown permission denied for other user id
touch f; bb chown 1 f; echo "rc=$?"
## chown with colon only
touch f; bb chown : f; echo "rc=$?"
## chown depth first order [root]
mkdir -p d/e; touch d/e/f; bb chown -Rv 0 d
## chown dangling symlink [root]
ln -s nowhere l; bb chown 0 l; echo "rc=$?"; bb chown -h 0 l; echo "rc=$?"
## chown -R dangling symlink in tree [root]
mkdir d; ln -s nowhere d/l; bb chown -Rv 0 d | sort; echo "rc=$?"
## chown user name that is numeric string with group name [root]
touch f; bb chown 0:root f; echo "rc=$?"; bb chown root:0 f; echo "rc=$?"
## chown -R unreadable directory [root]
mkdir -p d/e; chmod 000 d/e; bb chown -R 0 d; echo "rc=$?"; chmod 755 d/e
