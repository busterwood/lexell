# fsck cases. fsck is a front-end that runs fsck.<type>; the cases put stub
# programs in PATH and point FSTAB_FILE at fixtures. Every execution case uses
# -s (one filesystem at a time) so the order of the stubs' output is fixed.
# The stubs are created in every case, so the trees the two sides leave behind
# are identical.
mkdir -p bin
PATH="$PWD/bin:$PATH"; export PATH
stub() { mkdir -p bin; { printf '#!/bin/sh\n'; cat; } > "bin/fsck.$1"; chmod +x "bin/fsck.$1"; }
stub ext2 <<'EOS'
echo "ext2 $*"
exit 0
EOS
stub minix <<'EOS'
echo "minix $*"
exit 2
EOS
stub bad <<'EOS'
echo "bad $*"
exit 4
EOS
stub err <<'EOS'
echo "err $*"
exit 8
EOS
stub one <<'EOS'
echo "one $*"
exit 1
EOS
stub sig <<'EOS'
kill -TERM $$
EOS
stub int <<'EOS'
kill -INT $$
EOS
cat > fstab <<'EOS'
/dev/sda1 / ext2 rw 0 1
/dev/sda2 /home ext2 rw 0 2
/dev/sdb1 /data minix rw 0 2
/dev/sdc1 none swap sw 0 0
proc /proc proc defaults 0 0
EOS
## fsck -A checks the fstab in pass order
bb fsck -T -s; echo "rc=$?"
## fsck without devices is -A
bb fsck -T -s; echo "rc=$?"
## fsck -A explicitly
bb fsck -T -s -A; echo "rc=$?"
## fsck -V prints the checking line and each command
bb fsck -T -s -V; echo "rc=$?"
## fsck -V -V prints waiting and finished lines
bb fsck -T -s -V -V; echo "rc=$?"
## fsck -VVV explains the type choice
bb fsck -T -s -VVV; echo "rc=$?"
## fsck -N prints what would be run without running it
bb fsck -T -N; echo "rc=$?"
## fsck -N -V with the build title
bb fsck -N -V; echo "rc=$?"
## fsck -T suppresses the title
bb fsck -T -N; echo "rc=$?"
## fsck -R skips the root filesystem
bb fsck -T -s -R; echo "rc=$?"
## fsck -P with -N checks root in the pass order
bb fsck -T -N -P; echo "rc=$?"
## fsck -s serializes the checks
bb fsck -T -s; echo "rc=$?"
## fsck -t picks one type
bb fsck -T -s -t minix; echo "rc=$?"
## fsck -t noTYPE excludes a type
bb fsck -T -s -t noext2; echo "rc=$?"
## fsck -t with a list
bb fsck -T -s -t ext2,minix; echo "rc=$?"
## fsck -t !TYPE is the same as noTYPE
bb fsck -T -s -t '!ext2'; echo "rc=$?"
## fsck -t opts=OPTS matches mount options
bb fsck -T -s -t opts=rw; echo "rc=$?"
## fsck -t opts=OPTS that no entry has
bb fsck -T -s -t opts=noauto; echo "rc=$?"
## fsck -t noopts=OPTS
bb fsck -T -s -t noopts=rw; echo "rc=$?"
## fsck -t loop is short-hand for opts=loop
bb fsck -T -N -t loop; echo "rc=$?"
## fsck -t mixing negated and plain types is an error
bb fsck -T -N -t ext2,nofoo; echo "rc=$?"
## fsck -t twice is a usage error
bb fsck -T -t ext2 -t minix; echo "rc=$?"
## fsck -t without an argument
bb fsck -T -t; echo "rc=$?"
## fsck with an unknown option
bb fsck -T -x; echo "rc=$?"
## fsck --help
bb fsck --help
## fsck passes a bare -y through to fsck.<type>
bb fsck -T -s -y /dev/sda1; echo "rc=$?"
## fsck passes grouped options through as one argument
bb fsck -T -s -yf /dev/sda1; echo "rc=$?"
## fsck keeps an option after the device
bb fsck -T -s /dev/sda1 -f; echo "rc=$?"
## fsck after -- treats -y as a filesystem option
bb fsck -T -N -- -y /dev/sda1; echo "rc=$?"
## fsck treats a relative operand as a filesystem option
bb fsck -T -N sda1; echo "rc=$?"
## fsck treats an argument with = as a device
bb fsck -T -N x=1; echo "rc=$?"
## fsck resolves a device through its fstab mount point
bb fsck -T -s /home; echo "rc=$?"
## fsck LABEL= and UUID= are unresolved here and passed through
bb fsck -T -N LABEL=x UUID=y; echo "rc=$?"
## fsck with a device absent from fstab and no fsck.auto
bb fsck -T /dev/nosuch; echo "rc=$?"
## fsck ORs the exit codes of the checks
cat > fstab <<'EOS'
/dev/sda1 / ext2 rw 0 1
/dev/sdb1 /data bad rw 0 1
/dev/sdc1 /x err rw 0 1
/dev/sdd1 /y one rw 0 1
EOS
bb fsck -T -s; echo "rc=$?"
## fsck warns about a child killed by SIGTERM
cat > fstab <<'EOS'
/dev/sda1 / ext2 rw 0 1
/dev/sdb1 /data sig rw 0 1
EOS
bb fsck -T -s; echo "rc=$?"
## fsck treats a child killed by SIGINT as an uncorrected error
cat > fstab <<'EOS'
/dev/sda1 / ext2 rw 0 1
/dev/sdb1 /data int rw 0 1
EOS
bb fsck -T -s; echo "rc=$?"
## fsck ignores pass number 0, ignored types and missing fields
cat > fstab <<'EOS'
# comment

/dev/sda1 / ext2 rw 0 1
devtmpfs /dev devtmpfs rw 0 0
proc /proc proc defaults 0 0
tmpfs /tmp tmpfs defaults 0 0
/dev/sdb1 /home ignore rw 0 1
/dev/sdc1 /x ext2 rw
EOS
bb fsck -T -N -V; echo "rc=$?"
## fsck with two root entries: the second is skipped
cat > fstab <<'EOS'
/dev/sda1 / ext2 rw 0 1
/dev/sda2 / ext2 rw 0 1
EOS
bb fsck -T -N -V; echo "rc=$?"
## fsck -R skips every root entry
cat > fstab <<'EOS'
/dev/sda1 / ext2 rw 0 1
/dev/sda2 / ext2 rw 0 1
EOS
bb fsck -T -N -V -R; echo "rc=$?"
## fsck checks root even when its pass number is 2
cat > fstab <<'EOS'
/dev/sda1 /home ext2 rw 0 1
/dev/sda2 / ext2 rw 0 2
EOS
bb fsck -T -s -V; echo "rc=$?"
## fsck decodes escaped spaces in fstab
printf '/dev/aa\\040bb /m\\040nt ext2 rw 0 1\n' > fstab
bb fsck -T -N -V; echo "rc=$?"
## fsck splits a very long fstab line at the 1023-byte buffer
python3 -c "print('/dev/sda1 / ' + 'x'*1100 + ' ext2 rw 0 1')" > fstab
bb fsck -T -N -V; echo "rc=$?"
## fsck with a missing fstab only warns
rm -f fstab
bb fsck -T -N; echo "rc=$?"
## fsck with a directory as the fstab reads no entries
mkdir fd
FSTAB_FILE="$PWD/fd" bb fsck -T -N; echo "rc=$?"
## fsck with an empty FSTAB_FILE path
FSTAB_FILE= bb fsck -T -N; echo "rc=$?"
## fsck honours FSCK_MAX_INST
cat > fstab <<'EOS'
/dev/sda1 / ext2 rw 0 1
/dev/sdb1 /data ext2 rw 0 1
/dev/sdc1 /x ext2 rw 0 1
EOS
FSCK_MAX_INST=1 bb fsck -T -s -V; echo "rc=$?"
## fsck honours FSCK_FORCE_ALL_PARALLEL
FSCK_FORCE_ALL_PARALLEL=1 bb fsck -T -s -V; echo "rc=$?"
## fsck with a bad FSCK_MAX_INST
FSCK_MAX_INST=abc bb fsck -T -N; echo "rc=$?"
