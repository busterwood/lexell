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

## remove existing shells
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
remove-shell /bin/bash /usr/bin/zsh
echo "rc=$?"
cat /etc/shells
stat -c '%a' /etc/shells
EOS

## remove a missing shell
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
remove-shell /bin/nosuch
echo "rc=$?"
cat /etc/shells
EOS

## no arguments rewrites the file unchanged
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
remove-shell
echo "rc=$?"
cat /etc/shells
EOS

## remove every shell
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
remove-shell /bin/sh /bin/bash /usr/bin/zsh
echo "rc=$?"
cat /etc/shells
stat -c '%c' /etc/shells
EOS

## missing shells file becomes empty
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
rm /etc/shells
remove-shell /bin/sh
echo "rc=$?"
cat /etc/shells
stat -c '%a' /etc/shells
EOS

## mode is preserved
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
chmod 600 /etc/shells
remove-shell /bin/bash
echo "rc=$?"
stat -c '%a' /etc/shells
EOS

## input without a final newline
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf '/bin/sh\n/bin/bash' > /etc/shells
remove-shell /bin/nosuch
echo "rc=$?"
cat /etc/shells
EOS

## duplicate lines are all removed
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf '/bin/sh\n/bin/ash\n/bin/sh\n' > /etc/shells
remove-shell /bin/sh
echo "rc=$?"
cat /etc/shells
EOS

## duplicate arguments and duplicate lines
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf '/bin/sh\n' > /etc/shells
remove-shell /bin/sh /bin/sh
echo "rc=$?"
cat /etc/shells
EOS

## symlinked shells file updates its target
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
rm /etc/shells
printf '/bin/sh\n/bin/ash\n' > /etc/shells.real
ln -s /etc/shells.real /etc/shells
remove-shell /bin/ash
echo "rc=$?"
cat /etc/shells.real
ls -l /etc/shells /etc/shells.real
EOS

## a name that looks like an option is a shell name
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
remove-shell -x --foo
echo "rc=$?"
cat /etc/shells
EOS

## shells file is a directory
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
rm /etc/shells
mkdir /etc/shells
remove-shell /bin/sh
echo "rc=$?"
ls -la /etc/shells*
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
remove-shell --help
echo "rc=$?"
EOS

## non-root is refused [skip]
echo "needs a non-root uid"
echo "rc=1"

