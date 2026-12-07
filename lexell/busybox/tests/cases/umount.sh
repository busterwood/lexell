# umount cases. Like mount.sh, each case that touches the mount table runs
# under `unshare -rm` (root in a user namespace, private mount namespace).
# Fixtures that must carry absolute paths go into the case directory and are
# removed before the block ends, so the compared tree stays the same on both
# sides; a fake /proc is a tmpfs of the case's own.
ns() {
  { printf 'set +e\nbb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }\ncd "$BB_CASE" || exit 99\n'; cat; } > .ns.sh
  unshare -rm bash .ns.sh
}
## umount without arguments shows usage
bb umount; echo "rc=$?"
## umount a tmpfs by directory, then again
ns <<'EOS'
mkdir -p a
bb mount -t tmpfs none a; echo "mount=$?"
bb umount a; echo "rc=$?"
bb umount a; echo "rc=$?"
EOS
## umount a trailing slash and an absolute path
ns <<'EOS'
mkdir -p a b
bb mount -t tmpfs none a; echo "mount=$?"
bb umount a/; echo "rc=$?"
bb mount -t tmpfs none b; echo "mount=$?"
bb umount "$PWD/b"; echo "rc=$?"
EOS
## umount a subdirectory of a mountpoint is not looked up in /proc/mounts
ns <<'EOS'
mkdir -p a/sub
bb mount -t tmpfs none a; echo "mount=$?"
bb umount a/sub; echo "rc=$?"
mkdir -p plain
bb umount plain; echo "rc=$?"
EOS
## umount of something never mounted
ns <<'EOS'
bb umount nodir; echo "rc=$?"
: > file
bb umount file; echo "rc=$?"
EOS
## umount a mountpoint from inside it is busy
ns <<'EOS'
mkdir -p a b
bb mount -t tmpfs none a; echo "mount=$?"
( cd a && bb umount "$PWD" 2>&1; echo "busy=$?" )
( cd a && bb umount -l "$PWD" 2>&1; echo "lazy=$?" )
EOS
## umount -l and -f detach a mount
ns <<'EOS'
mkdir -p a b
bb mount -t tmpfs none a; echo "mount=$?"
bb umount -l a; echo "rc=$?"
bb mount -t tmpfs none b; echo "mount=$?"
bb umount -f b; echo "rc=$?"
EOS
## umount -r remounts a busy mount read-only
ns <<'EOS'
mkdir -p a
bb mount -t tmpfs none a; echo "mount=$?"
( cd a && bb umount -r "$PWD" 2>&1; echo "rc=$?" )
bb umount a; echo "rc=$?"
EOS
## umount -r on a mount that is not busy just unmounts it
ns <<'EOS'
mkdir -p a
bb mount -t tmpfs none a; echo "mount=$?"
bb umount -r a; echo "rc=$?"
EOS
## umount -d on a mount that is not a loop device
ns <<'EOS'
mkdir -p a
bb mount -t tmpfs none a; echo "mount=$?"
bb umount -d a; echo "rc=$?"
EOS
## umount -a with a private table unmounts the most recent entries first
ns <<'EOS'
mkdir -p a b c
for x in a b c; do bb mount -t tmpfs none $x || echo "mount $x failed"; done
mount -t tmpfs none /proc; : > /proc/filesystems
printf 'none %s/a tmpfs rw 0 0\nnone %s/b tmpfs rw 0 0\nnone %s/c tmpfs rw,size=1m 0 0\nnone %s/nodir tmpfs rw 0 0\n' "$PWD" "$PWD" "$PWD" "$PWD" > /proc/mounts
bb umount -a; echo "rc=$?"
EOS
## umount -a of an empty table and of a table that cannot be read as a file
ns <<'EOS'
mount -t tmpfs none /proc; : > /proc/filesystems
: > /proc/mounts
bb umount -a; echo "rc=$?"
rm /proc/mounts; mkdir /proc/mounts
bb umount -a; echo "dir_rc=$?"
bb umount -t tmpfs -a; echo "t_rc=$?"
EOS
## umount -a -t and -O select entries
ns <<'EOS'
mkdir -p a b c
for x in a b c; do bb mount -t tmpfs none $x || echo "mount $x failed"; done
mount -t tmpfs none /proc; : > /proc/filesystems
printf 'none %s/a tmpfs rw 0 0\nnone %s/b ext4 rw,x=1 0 0\nnone %s/c tmpfs ro,x=1 0 0\n' "$PWD" "$PWD" "$PWD" > /proc/mounts
bb umount -t ext4 -a; echo "rc=$?"
bb umount -O x=1 -a; echo "rc=$?"
bb umount -O nox=1 -a; echo "rc=$?"
EOS
## umount looks the argument up in the table, by directory and by device
ns <<'EOS'
mkdir -p a b c d
for x in b c d; do bb mount -t tmpfs none $x || echo "mount $x failed"; done
mount -t tmpfs none /proc; : > /proc/filesystems
printf '%s b tmpfs rw 0 0\n%s c tmpfs rw 0 0\n%s d tmpfs rw 0 0\n' "$PWD/a" "$PWD/a" "$PWD/a" > /proc/mounts
# "a" is the device of three entries: the C unmounts the first two, then
# compares the last directory with the device name and stops.
bb umount "$PWD/a"; echo "rc=$?"
bb mountpoint -q b; echo "b=$?"
bb mountpoint -q c; echo "c=$?"
bb mountpoint -q d; echo "d=$?"
printf '%s b tmpfs rw 0 0\n%s c tmpfs rw 0 0\n' "$PWD" "$PWD" > /proc/mounts
bb umount b; echo "b_rc=$?"
bb umount "$PWD/c"; echo "c_rc=$?"
EOS
## umount of a bind-mounted file
ns <<'EOS'
mkdir -p d
echo hi > f1
echo bye > f2
bb mount -o bind f1 f2; echo "mount=$?"
cat f2
bb umount f2; echo "rc=$?"
cat f2
EOS
## umount with several operands keeps going after an error
ns <<'EOS'
mkdir -p a b
bb mount -t tmpfs none a; echo "mount=$?"
bb mount -t tmpfs none b; echo "mount=$?"
bb umount a nodir b; echo "rc=$?"
bb mountpoint -q b; echo "b=$?"
bb umount b; echo "rc=$?"
EOS
## umount -n is accepted and ignored
ns <<'EOS'
mkdir -p a
bb mount -t tmpfs none a; echo "mount=$?"
bb umount -n a; echo "rc=$?"
EOS
## umount a table with escapes and short lines
ns <<'EOS'
mkdir -p 'a b'
bb mount -t tmpfs none 'a b'; echo "mount=$?"
mount -t tmpfs none /proc; : > /proc/filesystems
printf 'none %s/a\\040b tmpfs rw 0 0\nq r\n' "$PWD" > /proc/mounts
bb umount -a; echo "rc=$?"
EOS
## umount --help and bad usage
bb umount --help; echo "rc=$?"
## umount bad option and missing -O argument
bb umount -x; echo "rc=$?"
bb umount -O; echo "rc=$?"
