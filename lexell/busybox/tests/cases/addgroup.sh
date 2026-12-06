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

## add a group
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
addgroup testgrp
echo "rc=$?"
cat /etc/group
cat /etc/gshadow
EOS

## -g fixed gid
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
addgroup -g 42 testgrp
echo "rc=$?"
cat /etc/group /etc/gshadow
EOS

## -S system group takes the first free gid
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
addgroup -S sys1
echo "rc=$?"
addgroup -S sys2
echo "rc=$?"
cat /etc/group /etc/gshadow
EOS

## regular group starts at LAST_SYSTEM_ID+1
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
addgroup reg1
echo "rc=$?"
cat /etc/group
EOS

## group name in use
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
addgroup users
echo "rc=$?"
cat /etc/group
EOS

## -g in use
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
addgroup -g 100 x
echo "rc=$?"
EOS

## -g out of range
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
addgroup -g 70000 x
echo "rc=$?"
addgroup -g 60000 x
echo "rc=$?"
cat /etc/group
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
addgroup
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
addgroup a b c
echo "rc=$?"
EOS

## add a user to a group
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
addgroup carol users
echo "rc=$?"
cat /etc/group /etc/gshadow
EOS

## add a user to a group whose list is empty
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
addgroup carol empty
echo "rc=$?"
cat /etc/group /etc/gshadow
EOS

## user already in the group
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
addgroup alice users
echo "rc=$?"
cat /etc/group /etc/gshadow
EOS

## unknown user
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
addgroup nosuchuser users
echo "rc=$?"
EOS

## unknown group
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
addgroup alice nosuchgroup
echo "rc=$?"
EOS

## -g with USER GROUP is usage
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
addgroup -g 5 carol users
echo "rc=$?"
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
addgroup --gid 42 one
echo "rc=$?"
addgroup --system two
echo "rc=$?"
cat /etc/group /etc/gshadow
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
addgroup x
echo "rc=$?"
ls /etc
EOS

## missing gshadow file
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
rm /etc/gshadow
addgroup x
echo "rc=$?"
cat /etc/group
ls /etc/gshadow 2>&1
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
addgroup -Z x
echo "rc=$?"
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
addgroup --help
echo "rc=$?"
EOS

## gid 0 is in use
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
addgroup -g 0 zero
echo "rc=$?"
EOS

## numeric group name
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
addgroup 12345
echo "rc=$?"
cat /etc/group
EOS

## non-root is refused [skip]
echo "needs a non-root uid"
echo "rc=1"


## file mode is preserved and a backup is left
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
chmod 600 /etc/group
addgroup x
echo "rc=$?"
stat -c '%a' /etc/group /etc/group-
ls /etc | sort
EOS

## symlinked group file is followed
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
printf 'root:x:0:\n' > /etc/group.real
ln -s /etc/group.real /etc/group
addgroup x
echo "rc=$?"
ls -l /etc/group /etc/group.real
cat /etc/group.real
ls /etc | sort
EOS
