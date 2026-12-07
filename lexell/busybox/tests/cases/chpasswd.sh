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

## plain password, one user
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
mask_shadow() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="!" || $2=="*" || $2=="") a=$2; else a="other"; print $1, a, "DATE", $4, $5, $6, $7, $8, $9 }' /etc/shadow
}
mask_passwd() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="x" || $2=="*" || $2=="!" || $2=="") a=$2; else a="other"; print $1, a, $3, $4, $5, $6, $7 }' /etc/passwd
}

printf 'alice:newpass\n' | chpasswd
echo "rc=$?"
mask_shadow
EOS

## plain password updates passwd when shadow is missing
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
mask_shadow() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="!" || $2=="*" || $2=="") a=$2; else a="other"; print $1, a, "DATE", $4, $5, $6, $7, $8, $9 }' /etc/shadow
}
mask_passwd() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="x" || $2=="*" || $2=="!" || $2=="") a=$2; else a="other"; print $1, a, $3, $4, $5, $6, $7 }' /etc/passwd
}

rm /etc/shadow
printf 'alice:newpass\n' | chpasswd
echo "rc=$?"
mask_passwd
ls /etc/shadow 2>&1
EOS

## encrypted password is stored verbatim
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf 'alice:$6$salt$hash\nbob:$1$xx$yy\n' | chpasswd -e
echo "rc=$?"
cat /etc/shadow
cat /etc/passwd
EOS

## encrypted password, no final newline
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf 'alice:$6$salt$hash' | chpasswd -e
echo "rc=$?"
cat /etc/shadow
EOS

## several lines, same user twice
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
mask_shadow() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="!" || $2=="*" || $2=="") a=$2; else a="other"; print $1, a, "DATE", $4, $5, $6, $7, $8, $9 }' /etc/shadow
}
mask_passwd() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="x" || $2=="*" || $2=="!" || $2=="") a=$2; else a="other"; print $1, a, $3, $4, $5, $6, $7 }' /etc/passwd
}

printf 'alice:one\nbob:two\nalice:three\n' | chpasswd
echo "rc=$?"
mask_shadow
EOS

## unknown user stops at that line
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
mask_shadow() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="!" || $2=="*" || $2=="") a=$2; else a="other"; print $1, a, "DATE", $4, $5, $6, $7, $8, $9 }' /etc/shadow
}
mask_passwd() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="x" || $2=="*" || $2=="!" || $2=="") a=$2; else a="other"; print $1, a, $3, $4, $5, $6, $7 }' /etc/passwd
}

printf 'alice:one\nnobody:two\nbob:three\n' | chpasswd
echo "rc=$?"
mask_shadow
EOS

## line without a colon
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf 'alice\n' | chpasswd
echo "rc=$?"
cat /etc/shadow
EOS

## empty line
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf '\n' | chpasswd
echo "rc=$?"
EOS

## empty input
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
chpasswd < /dev/null
echo "rc=$?"
cat /etc/shadow
EOS

## empty new password
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
mask_shadow() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="!" || $2=="*" || $2=="") a=$2; else a="other"; print $1, a, "DATE", $4, $5, $6, $7, $8, $9 }' /etc/shadow
}
mask_passwd() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="x" || $2=="*" || $2=="!" || $2=="") a=$2; else a="other"; print $1, a, $3, $4, $5, $6, $7 }' /etc/passwd
}

printf 'alice:\n' | chpasswd
echo "rc=$?"
mask_shadow
EOS

## -m uses md5
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
mask_shadow() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="!" || $2=="*" || $2=="") a=$2; else a="other"; print $1, a, "DATE", $4, $5, $6, $7, $8, $9 }' /etc/shadow
}
mask_passwd() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="x" || $2=="*" || $2=="!" || $2=="") a=$2; else a="other"; print $1, a, $3, $4, $5, $6, $7 }' /etc/passwd
}

printf 'alice:pw\n' | chpasswd -m
echo "rc=$?"
mask_shadow
EOS

## -c des
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
mask_shadow() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="!" || $2=="*" || $2=="") a=$2; else a="other"; print $1, a, "DATE", $4, $5, $6, $7, $8, $9 }' /etc/shadow
}
mask_passwd() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="x" || $2=="*" || $2=="!" || $2=="") a=$2; else a="other"; print $1, a, $3, $4, $5, $6, $7 }' /etc/passwd
}

printf 'alice:pw\n' | chpasswd -c des
echo "rc=$?"
mask_shadow
EOS

## -c sha256
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
mask_shadow() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="!" || $2=="*" || $2=="") a=$2; else a="other"; print $1, a, "DATE", $4, $5, $6, $7, $8, $9 }' /etc/shadow
}
mask_passwd() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="x" || $2=="*" || $2=="!" || $2=="") a=$2; else a="other"; print $1, a, $3, $4, $5, $6, $7 }' /etc/passwd
}

printf 'alice:pw\n' | chpasswd -c sha256
echo "rc=$?"
mask_shadow
EOS

## -c sha512
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
mask_shadow() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="!" || $2=="*" || $2=="") a=$2; else a="other"; print $1, a, "DATE", $4, $5, $6, $7, $8, $9 }' /etc/shadow
}
mask_passwd() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="x" || $2=="*" || $2=="!" || $2=="") a=$2; else a="other"; print $1, a, $3, $4, $5, $6, $7 }' /etc/passwd
}

printf 'alice:pw\n' | chpasswd -c sha512
echo "rc=$?"
mask_shadow
EOS

## -c yescrypt
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
mask_shadow() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="!" || $2=="*" || $2=="") a=$2; else a="other"; print $1, a, "DATE", $4, $5, $6, $7, $8, $9 }' /etc/shadow
}
mask_passwd() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="x" || $2=="*" || $2=="!" || $2=="") a=$2; else a="other"; print $1, a, $3, $4, $5, $6, $7 }' /etc/passwd
}

printf 'alice:pw\n' | chpasswd -c yescrypt
echo "rc=$?"
mask_shadow
EOS

## shadow line without change date
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
mask_shadow() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="!" || $2=="*" || $2=="") a=$2; else a="other"; print $1, a, "DATE", $4, $5, $6, $7, $8, $9 }' /etc/shadow
}
mask_passwd() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="x" || $2=="*" || $2=="!" || $2=="") a=$2; else a="other"; print $1, a, $3, $4, $5, $6, $7 }' /etc/passwd
}

printf 'carol:!:19000\n' > /etc/shadow
printf 'carol:$6$s$h\n' | chpasswd -e
echo "rc=$?"
awk -F: '{print $1, $2, "DATE"}' /etc/shadow
EOS

## -m and -e conflict
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf 'alice:x\n' | chpasswd -m -e
echo "rc=$?"
EOS

## -c and -e conflict
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf 'alice:x\n' | chpasswd -e -c md5
echo "rc=$?"
EOS

## -c and -m conflict
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf 'alice:x\n' | chpasswd -c md5 -m
echo "rc=$?"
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
printf 'alice:x\n' | chpasswd -Z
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
mask_shadow() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="!" || $2=="*" || $2=="") a=$2; else a="other"; print $1, a, "DATE", $4, $5, $6, $7, $8, $9 }' /etc/shadow
}
mask_passwd() {
  awk -F: '{ if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$6\$/) a="sha512"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="x" || $2=="*" || $2=="!" || $2=="") a=$2; else a="other"; print $1, a, $3, $4, $5, $6, $7 }' /etc/passwd
}

printf 'alice:pw\n' | chpasswd --crypt-method sha256
echo "rc=$?"
mask_shadow
printf "alice:\$6\$s\$h\n" | chpasswd --encrypted
echo "rc=$?"
cat /etc/shadow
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
chpasswd --help
echo "rc=$?"
EOS

## input from a file operand is ignored (stdin only)
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf 'alice:$6$s$h\n' > in
printf 'alice:$6$t$h\n' | chpasswd -e in
echo "rc=$?"
awk -F: '{print $1, $2, "DATE"}' /etc/shadow
EOS

## missing shadow and passwd stays x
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
printf 'alice:$6$s$h\n' | chpasswd -e
echo "rc=$?"
cat /etc/passwd
EOS

## -R chroots before reading the user database
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
mkdir -p "$BB_BIN/chroot/etc"
cp /etc/passwd /etc/shadow "$BB_BIN/chroot/etc/"
printf 'alice:newpw\n' | chpasswd -R "$BB_BIN/chroot"
echo "rc=$?"
sed -E 's/^([^:]+:)[^:]+:/\1PASS:/' "$BB_BIN/chroot/etc/shadow"
EOS

## -R with a missing directory
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf 'alice:newpw\n' | chpasswd -R nosuchdir
echo "rc=$?"
EOS

## -R to an empty directory
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
mkdir -p empty
printf 'alice:newpw\n' | chpasswd -R empty
echo "rc=$?"
EOS

## non-root is refused [skip]
echo "needs a non-root uid; -R/PAM paths need real root"
echo "rc=1"


## backup files and modes after a change
ns <<'EOS'
set +e
mount -t tmpfs tmpfs /etc || exit 99
mount -t tmpfs tmpfs /home || exit 99
cp -a "$BB_CASE/fx/." /etc/
chmod 640 /etc/shadow /etc/gshadow
export PATH="$BB_BIN:/usr/bin:/bin"
export SHELL=/bin/sh
cd "$BB_CASE"
printf 'alice:$6$s$h\n' | chpasswd -e
echo "rc=$?"
stat -c '%a' /etc/passwd /etc/shadow /etc/passwd- /etc/shadow-
ls /etc | sort
EOS

## symlinked passwd file is followed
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
printf 'alice:x:1001:1001::/home/alice:/bin/sh\n' > /etc/passwd.real
ln -s /etc/passwd.real /etc/passwd
printf 'alice:$6$s$h\n' | chpasswd -e
echo "rc=$?"
ls -l /etc/passwd /etc/passwd.real
awk -F: '{print $1, $2, "DATE"}' /etc/passwd.real
ls /etc | sort
EOS
