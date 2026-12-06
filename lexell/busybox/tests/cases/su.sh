# su's non-interactive paths. The setgroups shim stands in for the privileged
# operation an unprivileged user namespace denies; both sides call it (the
# reference's own initgroups and glibc's), so change_identity gets to setgid.
SHIM=$(mktemp -d)
trap 'rm -rf "$SHIM"' EXIT
cat > "$SHIM/sg.c" <<'SG'
#include <grp.h>
#include <stddef.h>
int setgroups(size_t n, const gid_t *l) { (void)n; (void)l; return 0; }
int initgroups(const char *u, gid_t g) { (void)u; (void)g; return 0; }
SG
cc -shared -fPIC -O2 -o "$SHIM/sg.so" "$SHIM/sg.c"
export LD_PRELOAD="$SHIM/sg.so"

## su without setuid root dies (as the reference does)
bb su -c 'echo hi' root
## su -x shows usage (as root) [root]
bb su -x
## su -c with no argument shows usage (as root) [root]
bb su -c
## su --help (as root) [root]
bb su --help
## su -c runs the command through the shell [root]
bb su -c 'echo uid=$(id -u) home=$HOME shell=$SHELL' root
## su -l clears the environment and changes to the home directory [root]
HOME=/keep bb su -l -c 'echo home=$HOME shell=$SHELL' root
## su -m keeps the environment [root]
HOME=/keep bb su -m -c 'echo home=$HOME' root
## su -s chooses the shell [root]
bb su -s /bin/sh -c 'echo shell=$0' root
## su passes -c its operands [root]
bb su -s /bin/sh -c 'echo $0:$1' root one two
## su propagates the command's exit status [root]
bb su -c 'exit 7' root
echo "rc=$?"
## su with no command runs the shell [root]
bb su root < /dev/null
echo "rc=$?"
## su - runs a login shell [root]
bb su - root < /dev/null
echo "rc=$?"
## su reports an unknown user [root]
bb su -c 'echo hi' nosuch
## su reports a shell it cannot execute [root]
bb su -s /nonexistent -c 'echo hi' root
## su to an unmapped uid fails at setuid [root]
bb su -c 'echo hi' bob
