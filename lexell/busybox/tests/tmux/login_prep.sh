#!/bin/bash
# login_prep.sh PROFILE: build the chroot the getty/login/su/passwd/sulogin
# tmux cases run in. The directory is $(dirname "$PWD")/root, outside the case
# tree (tmuxtest compares that tree), and is rebuilt for each side from that
# side's binary. Run from a case's "$ " setup lines, where BB_LINKS and
# BB_TMUX_DIR are set.
set -e
R=$(dirname "$PWD")/root
rm -rf "$R"
mkdir -p "$R/proc" "$R/bin" "$R/dev" "$R/etc" "$R/root" "$R/tmp" "$R/var/run" "$R/var/log" "$R/lib" \
    "$R/lib64" "$R/usr/lib" "$R/usr/bin"

# The side's multi-call binary (the links are all symlinks to it) and the
# applet links the cases use.
cp -L "$BB_LINKS/sh" "$R/bin/busybox"
for a in sh getty login su passwd sulogin who sed cat echo printf env test true false sleep id ls \
    grep awk head tail wc; do
    ln -s busybox "$R/bin/$a"
done

# Its loader and libraries.
cp -L /usr/lib64/ld-linux-x86-64.so.2 "$R/lib64/"
for f in $(ldd "$BB_LINKS/sh" | sed -n "s/.*=> \(\/[^ ]*\).*/\1/p"); do
    mkdir -p "$R$(dirname "$f")"
    cp -L "$f" "$R$f"
done

# A deterministic hash of "secret" ($5$ sha256).
HASH='$5$abcdefghijklmnop$i7zHaTeYqXlesRXJ8dXj6o.MEFQdzfIJpJpcWAtszs6'
printf 'root:x:0:0:root:/root:/bin/sh\nalice:x:0:0:Alice:/root:/bin/sh\nbob:x:1000:1000::/root:/bin/sh\ncarol:!:0:0::/root:/bin/sh\ndave:%s:0:0::/root:/bin/sh\n' "$HASH" > "$R/etc/passwd"
printf 'root:%s:19000:0:99999:7:::\nalice:%s:19000:0:99999:7:::\nbob:%s:19000:0:99999:7:::\ncarol:!:19000:0:99999:7:::\n' \
    "$HASH" "$HASH" "$HASH" > "$R/etc/shadow"
printf 'root:x:0:\nalice:x:0:\nbob:x:1000:\n' > "$R/etc/group"
printf 'root:*::\nalice:*::\nbob:*::\n' > "$R/etc/gshadow"
printf '/bin/sh\n/bin/ash\n' > "$R/etc/shells"
printf 'passwd: files\ngroup: files\nshadow: files\n' > "$R/etc/nsswitch.conf"
printf 'Welcome to \\s\\n' > "$R/etc/issue"
printf 'Test motd\nsecond line of motd\n' > "$R/etc/motd"
printf "PS1='$ '\nPATH=/bin\nexport PS1 PATH\n" > "$R/etc/profile"
printf '#!/bin/sh\necho "pre-suid: $LOGIN_USER ${LOGIN_TTY%/*}/N $LOGIN_SHELL"\n' > "$R/bin/prel"
chmod 755 "$R/bin/prel"
chmod 755 "$R/root"
chmod 640 "$R/etc/shadow"
: > "$R/etc/securetty"

case "$1" in
  insecure) printf 'ttyS0\ntty1\n' > "$R/etc/securetty" ;;
  nologin) printf 'Closed for maintenance\n' > "$R/etc/nologin" ;;
  hushlogin) : > "$R/root/.hushlogin" ;;
  locked) sed -i 's,^alice:\([^:]*\),alice:!\1,' "$R/etc/shadow" ;;
  nopw) sed -i 's,^root:[^:]*:,root:,' "$R/etc/shadow" ;;
esac

# Unprivileged user namespaces deny setgroups(2). The reference's internal
# initgroups and glibc's (used by the port) both call it; return success so
# login/su reach setgid/setuid. The group list cannot be applied either way.
cat > "$R/tmp/sg.c" <<'EOF'
#include <grp.h>
#include <stddef.h>
int setgroups(size_t n, const gid_t *l) { (void)n; (void)l; return 0; }
int initgroups(const char *u, gid_t g) { (void)u; (void)g; return 0; }
EOF
cc -shared -fPIC -O2 -o "$R/lib/sg.so" "$R/tmp/sg.c"
rm -f "$R/tmp/sg.c"
