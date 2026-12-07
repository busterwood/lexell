# passwd's non-interactive paths and the deterministic interactive failures.
# Each case runs in a private user+mount namespace with a tmpfs /etc, like
# chpasswd's cases; the random-salt successes mask the hash by shape.
mkdir -p fx
HASH='$5$abcdefghijklmnop$i7zHaTeYqXlesRXJ8dXj6o.MEFQdzfIJpJpcWAtszs6'
printf 'root:x:0:0:root:/root:/bin/sh\nalice:x:0:0:Alice:/root:/bin/sh\nbob:!:0:0::/root:/bin/sh\ncarol:x:0:0::/root:/bin/sh\ndave:%s:0:0::/root:/bin/sh\n' "$HASH" > fx/passwd
printf 'root:%s:19000:0:99999:7:::\nalice:%s:19000:0:99999:7:::\nbob:!:19000:0:99999:7:::\ncarol:!%s:19000:0:99999:7:::\n' "$HASH" "$HASH" "$HASH" > fx/shadow
printf 'root:x:0:\nalice:x:0:\nbob:x:0:\ncarol:x:0:\ndave:x:0:\n' > fx/group
mask_shadow() {
  awk -F: '{ if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="!" || $2=="") a=$2; else if ($2 ~ /^!/) a="!"; else a="other"; print $1, a, "DATE", $4, $5, $6, $7, $8, $9 }' /etc/shadow
}
mask_passwd() {
  awk -F: '{ if ($2 ~ /^\$5\$/) a="sha256"; else if ($2 ~ /^\$1\$/) a="md5"; else if ($2 ~ /^\$y\$/) a="yescrypt"; else if (length($2)==13) a="des"; else if ($2=="x" || $2=="!" || $2=="") a=$2; else a="other"; print $1, a, $3, $4, $5, $6, $7 }' /etc/passwd
}
ns() {
  { echo 'set +e'
    echo 'bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }'
    echo 'mount -t tmpfs tmpfs /etc || exit 99'
    echo 'cp -a fx/. /etc/'
    echo 'chmod 640 /etc/shadow'
    cat
  } > .ns.sh
  unshare -rm bash .ns.sh
}

## passwd without setuid root dies (as the reference does)
bb passwd -l alice
## passwd -x shows usage [root]
bb passwd -x
## passwd -l without a user shows usage [root]
bb passwd -l
## passwd -a without an argument shows usage [root]
bb passwd -a
## passwd --help [root]
bb passwd --help

## passwd -l locks an account
ns <<'EOS'
bb passwd -l alice; echo "rc=$?"
mask_shadow
EOS
## passwd -l on an already locked account fails
ns <<'EOS'
bb passwd -l bob; echo "rc=$?"
mask_shadow
EOS
## passwd -u unlocks an account
ns <<'EOS'
bb passwd -u carol; echo "rc=$?"
mask_shadow
EOS
## passwd -u on an unlocked account fails
ns <<'EOS'
bb passwd -u alice; echo "rc=$?"
mask_shadow
EOS
## passwd -d clears a shadow password
ns <<'EOS'
bb passwd -d alice; echo "rc=$?"
mask_shadow
EOS
## passwd -d clears a password kept in /etc/passwd
ns <<'EOS'
bb passwd -d dave; echo "rc=$?"
mask_shadow
mask_passwd
EOS
## passwd -d for an unknown user
ns <<'EOS'
bb passwd -d nosuch; echo "rc=$?"
EOS
## passwd -d with no /etc/shadow
ns <<'EOS'
rm /etc/shadow
bb passwd -d alice; echo "rc=$?"
mask_passwd
EOS
## passwd reports a retype mismatch and leaves the password unchanged
ns <<'EOS'
printf 'newsecret\nother\n' | bb passwd alice
echo "rc=$?"
mask_shadow
EOS
## passwd warns root about a weak password but accepts it
ns <<'EOS'
printf 'abc\nabc\n' | bb passwd alice
echo "rc=$?"
mask_shadow
EOS
## passwd -a sha256 uses the requested algorithm (hash shape)
ns <<'EOS'
printf 'Str0ng!pass\nStr0ng!pass\n' | bb passwd -a sha256 alice
echo "rc=$?"
mask_shadow
EOS
## passwd with no user changes root's password (mismatch path)
ns <<'EOS'
printf 'newsecret\nother\n' | bb passwd
echo "rc=$?"
mask_shadow
EOS
## passwd reports a user missing from /etc/shadow
ns <<'EOS'
bb passwd -l dave; echo "rc=$?"
mask_shadow
mask_passwd
EOS
