# login's non-interactive paths: everything else needs a tty (tests/tmux/login.tmux).

## login without a terminal returns 1
bb login -- alice < /dev/null
echo "rc=$?"
## login with stdout redirected returns 1
bb login -- alice < /dev/null > out
echo "rc=$?"
## login -f without a terminal returns 1
bb login -f root < /dev/null
echo "rc=$?"
## login with a bad option shows usage
bb login -x
## login -h without an argument shows usage
bb login -h
## login with an invalid LOGIN_TIMEOUT
LOGIN_TIMEOUT=abc bb login
## login with a negative LOGIN_TIMEOUT
LOGIN_TIMEOUT=-1 bb login
## login with LOGIN_TIMEOUT=0 and no terminal
LOGIN_TIMEOUT=0 bb login < /dev/null
echo "rc=$?"
## login --help
bb login --help

## login without a terminal returns 1 (root) [root]
bb login -- alice < /dev/null
echo "rc=$?"
## login with stdout redirected returns 1 (root) [root]
bb login -- alice < /dev/null > out
echo "rc=$?"
## login -f without a terminal returns 1 (root) [root]
bb login -f root < /dev/null
echo "rc=$?"
## login with a bad option shows usage (root) [root]
bb login -x
## login -h without an argument shows usage (root) [root]
bb login -h
## login with an invalid LOGIN_TIMEOUT (root) [root]
LOGIN_TIMEOUT=abc bb login
## login with a negative LOGIN_TIMEOUT (root) [root]
LOGIN_TIMEOUT=-1 bb login
## login with LOGIN_TIMEOUT=0 and no terminal (root) [root]
LOGIN_TIMEOUT=0 bb login < /dev/null
echo "rc=$?"
## login an unknown user without a terminal still needs a tty (root) [root]
bb login -- nobody < /dev/null
echo "rc=$?"
## login --help (root) [root]
bb login --help
