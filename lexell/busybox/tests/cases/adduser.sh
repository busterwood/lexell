# Fixtures and helpers for every case. The applets run as uid 0 in a private
# user+mount namespace (unshare -rm) with a tmpfs /etc and /home, so they see
# only these files and cannot touch the machine. The applet binaries are
# copied out of the case directory (the two sides' binaries differ, and the
# case tree is compared) before /home is hidden.
mkdir -p fx/skel/d
printf 'root:x:0:0:root:/root:/bin/sh\nalice:x:1001:1001:Alice:/home/alice:/bin/sh\nbob:x:1002:1002::/home/bob:/bin/bash\ncarol:x:1003:1003::/home/carol:/bin/sh\n' > fx/passwd
printf 'root:*:19000:0:99999:7:::\nalice:$6$abc$def:19000:0:99999:7:::\nbob:!:19000:0:99999:7:::\ncarol:!:19000:0:99999:7:::\n' > fx/shadow
printf 'root:x:0:\nnogroup:x:65534:\nusers:x:100:alice,bob\nwheel:x:10:alice\nother:x:11:bob,alice,carol\nalice:x:1001:\nbob:x:1002:\ncarol:x:1003:\nempty:x:12:\n' > fx/group
printf 'root:*::\nnogroup:!::\nusers:!::alice,bob\nwheel:!::alice\nother:!::bob,alice,carol\nalice:!::\nbob:!::\ncarol:!::\nempty:!::\n' > fx/gshadow
printf '/bin/sh\n/bin/bash\n/usr/bin/zsh\n' > fx/shells
printf 'skel file\n' > fx/skel/f
printf 'nested\n' > fx/skel/d/x
BB_BIN=$(mktemp -d /tmp/bbacct.XXXXXX)
trap 'rm -rf "$BB_BIN"' EXIT
cp "$BB_LINKS/adduser" "$BB_BIN/busybox"
for a in adduser addgroup deluser delgroup chpasswd add-shell remove-shell; do ln -s busybox "$BB_BIN/$a"; done
export BB_BIN
# ns: run the heredoc script in the namespace described above.
ns() { cat > .ns.sh; unshare -rm bash .ns.sh; }

## regular user, home and skeleton
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D u1
echo "rc=$?"
cat /etc/passwd /etc/shadow /etc/group /etc/gshadow
ls -la /home
find /home/u1 | sort
cat /home/u1/f /home/u1/d/x
stat -c '%a %U %G' /home/u1 /home/u1/f
EOS

## second regular user takes the next uid
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D u1
echo "rc=$?"
adduser -D u2
echo "rc=$?"
cat /etc/passwd /etc/group
EOS

## system user
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -S -D s1
echo "rc=$?"
cat /etc/passwd /etc/shadow /etc/group /etc/gshadow
EOS

## system user in an existing group
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -S -D -G users s1
echo "rc=$?"
cat /etc/passwd /etc/group /etc/gshadow
EOS

## system user with a shell
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -S -D -s /bin/sh s1
echo "rc=$?"
cat /etc/passwd
EOS

## -u fixed uid
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D -u 4242 u1
echo "rc=$?"
cat /etc/passwd
EOS

## -u in use
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D -u 1001 u1
echo "rc=$?"
cat /etc/passwd
EOS

## -u out of range
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D -u 70000 u1
echo "rc=$?"
EOS

## name in use
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D alice
echo "rc=$?"
EOS

## group name in use without -G
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf 'dave:x:2000:\n' >> /etc/group
adduser -D dave
echo "rc=$?"
EOS

## -G existing group
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D -G users u1
echo "rc=$?"
cat /etc/passwd /etc/group /etc/gshadow
EOS

## -G unknown group
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D -G nosuchgroup u1
echo "rc=$?"
EOS

## -G empty is an unknown group
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D -G '' u1
echo "rc=$?"
EOS

## -h custom home
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D -h /home/custom/u1 u1
echo "rc=$?"
cat /etc/passwd
ls -la /home /home/custom 2>&1
EOS

## -h existing directory
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
mkdir -p /home/u1
adduser -D -h /home/u1 u1
echo "rc=$?"
cat /etc/passwd
ls -la /home/u1
EOS

## -H no home
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D -H u1
echo "rc=$?"
cat /etc/passwd
ls -la /home
EOS

## -k custom skeleton
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
mkdir -p /skel
printf 'custom\n' > /skel/c
adduser -D -k /skel u1
echo "rc=$?"
find /home/u1 | sort
cat /home/u1/c
EOS

## -k missing skeleton reports errors
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D -k /nosuchskel u1
echo "rc=$?"
cat /etc/passwd
ls -la /home
EOS

## missing default skeleton is silent
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
rm -rf /etc/skel
adduser -D u1
echo "rc=$?"
ls -la /home/u1
EOS

## -g gecos
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D -g 'A B,C' u1
echo "rc=$?"
cat /etc/passwd
EOS

## -s shell
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D -s /bin/zsh u1
echo "rc=$?"
cat /etc/passwd
EOS

## two operands without options adds a user to a group
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser alice users
echo "rc=$?"
cat /etc/passwd /etc/group /etc/gshadow
EOS

## two operands with an option creates the user
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D u1 users
echo "rc=$?"
cat /etc/passwd /etc/group
EOS

## bad option
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -Z u1
echo "rc=$?"
EOS

## no operands
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser
echo "rc=$?"
EOS

## three operands
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D a b c
echo "rc=$?"
EOS

## missing shadow file
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
rm /etc/shadow
adduser -D u1
echo "rc=$?"
cat /etc/passwd
ls /etc/shadow 2>&1
EOS

## missing group file
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
rm /etc/group
adduser -D u1
echo "rc=$?"
cat /etc/passwd
ls /etc/group 2>&1
EOS

## no -D runs passwd, which is not in PATH
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
env PATH="$BB_BIN" "$BB_BIN/adduser" u1
echo "rc=$?"
cat /etc/passwd
ls -la /home/u1
EOS

## no -D runs passwd with the new name
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf '#!/bin/sh\necho "passwd $*"\n' > "$BB_BIN/passwd"
chmod +x "$BB_BIN/passwd"
adduser u1
echo "rc=$?"
cat /etc/passwd
EOS

## long options
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser --disabled-password --gecos 'Long G' --shell /bin/zsh --home /home/l1 --uid 4243 l1
echo "rc=$?"
cat /etc/passwd
EOS

## --help
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser --help
echo "rc=$?"
EOS

## empty home directory name
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D -h '' u1
echo "rc=$?"
cat /etc/passwd
EOS

## non-root is refused [skip]
echo "needs a non-root uid"
echo "rc=1"


## SHELL unset falls back to the passwd entry shell
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
unset SHELL
sed -i 's#:/bin/sh$#:/bin/zsh#' /etc/passwd
adduser -D u1
echo "rc=$?"
cat /etc/passwd
EOS

## relative home directory
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
adduser -D -h relhome u1
echo "rc=$?"
cat /etc/passwd
find relhome | sort
EOS

## -S implies -D (no passwd is executed)
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
env PATH="$BB_BIN" "$BB_BIN/adduser" -S s1
echo "rc=$?"
cat /etc/passwd /etc/group /etc/gshadow
EOS
