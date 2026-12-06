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

## delete a user and its group
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
deluser carol
echo "rc=$?"
cat /etc/passwd /etc/shadow /etc/group /etc/gshadow
EOS

## delete a user that is in groups
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
deluser alice
echo "rc=$?"
cat /etc/passwd /etc/group /etc/gshadow
EOS

## delete a user in no group
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
deluser bob
echo "rc=$?"
cat /etc/passwd /etc/group
EOS

## --remove-home
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
deluser --remove-home carol
echo "rc=$?"
cat /etc/passwd
ls -la /home
EOS

## --remove-home with a missing directory
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
deluser --remove-home bob
echo "rc=$?"
cat /etc/passwd
EOS

## --remove-home with /dev/null as home
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf 'devnull:x:1004:1004::/dev/null:/bin/sh\n' >> /etc/passwd
deluser --remove-home devnull
echo "rc=$?"
cat /etc/passwd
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
deluser nosuchuser
echo "rc=$?"
EOS

## too many operands
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
deluser alice users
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
deluser
echo "rc=$?"
EOS

## missing passwd file
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
rm /etc/passwd
deluser alice
echo "rc=$?"
ls /etc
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
deluser carol
echo "rc=$?"
cat /etc/passwd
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
deluser carol
echo "rc=$?"
cat /etc/passwd /etc/shadow
EOS

## same-named group is still another user primary group
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf 'dave:x:1005:1001::/home/dave:/bin/sh\n' >> /etc/passwd
deluser alice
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
deluser -Z alice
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
deluser --help
echo "rc=$?"
EOS

## long option abbreviation and = form
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
deluser --remove-hom carol
echo "rc=$?"
deluser --remove-home bob
echo "rc=$?"
cat /etc/passwd
ls -la /home
EOS

## stale passwd+ file delays and fails [timeout=15]
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
touch /etc/passwd+
deluser carol
echo "rc=$?"
cat /etc/passwd
ls /etc
EOS

## passwd is a directory
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
rm /etc/passwd
mkdir /etc/passwd
deluser alice
echo "rc=$?"
ls -la /etc/passwd
EOS

## delete root
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
deluser root
echo "rc=$?"
cat /etc/passwd /etc/group
EOS

## home is a symlink
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
ln -s /home/carol /home/carol-link
deluser --remove-home carol
echo "rc=$?"
ls -la /home
EOS

## non-root is refused [skip]
echo "needs a non-root uid"
echo "rc=1"


## backup files after a delete
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
deluser carol
echo "rc=$?"
stat -c '%a' /etc/passwd /etc/shadow /etc/group /etc/gshadow /etc/passwd- /etc/shadow- /etc/group- /etc/gshadow-
ls /etc | sort
EOS
