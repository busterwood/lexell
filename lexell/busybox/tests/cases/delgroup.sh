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

## delete a group
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
delgroup empty
echo "rc=$?"
cat /etc/group /etc/gshadow
EOS

## delete a group with members
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
delgroup other
echo "rc=$?"
cat /etc/group /etc/gshadow
EOS

## delete a group that is a primary group
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
delgroup users
echo "rc=$?"
delgroup wheel
echo "rc=$?"
cat /etc/group
EOS

## remove a user from a group (first member)
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
delgroup alice other
echo "rc=$?"
cat /etc/group /etc/gshadow
EOS

## remove a user from a group (middle member)
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
delgroup bob other
echo "rc=$?"
delgroup bob users
echo "rc=$?"
cat /etc/group /etc/gshadow
EOS

## remove the only member
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
delgroup alice wheel
echo "rc=$?"
cat /etc/group /etc/gshadow
EOS

## remove a user twice
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf 'dups:x:13:alice,alice\n' >> /etc/group
delgroup alice dups
echo "rc=$?"
cat /etc/group
EOS

## member name is a prefix of another member
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf 'prefix:x:14:alice,alicia,bo\n' >> /etc/group
delgroup alice prefix
echo "rc=$?"
cat /etc/group
EOS

## user not in the group
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
delgroup carol users
echo "rc=$?"
cat /etc/group /etc/gshadow
EOS

## unknown user with a group
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
delgroup nosuchuser users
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
delgroup nosuchgroup
echo "rc=$?"
EOS

## unknown group with a user
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
delgroup alice nosuchgroup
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
delgroup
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
delgroup alice users other
echo "rc=$?"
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
delgroup empty
echo "rc=$?"
cat /etc/group
ls /etc/gshadow 2>&1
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
delgroup empty
echo "rc=$?"
ls /etc
EOS

## --remove-home is a group name
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
delgroup --remove-home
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
delgroup --help
echo "rc=$?"
EOS

## group with a trailing comma
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf 'comma:x:15:alice,\n' >> /etc/group
delgroup alice comma
echo "rc=$?"
cat /etc/group
EOS

## non-root is refused [skip]
echo "needs a non-root uid"
echo "rc=1"

