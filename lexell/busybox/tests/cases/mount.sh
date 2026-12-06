# mount cases. Everything that touches the mount table runs under
# `unshare -rm`: root in a user namespace and a private mount namespace, so
# the host is untouched and each side starts from the same state. A case that
# needs a controlled mount table replaces /proc with a tmpfs of its own (the
# reference's bb_path_mtab_file is /proc/mounts in this build), and -T or a
# bind mount over /etc/fstab gives a private fstab.
ns() {
  { printf 'set +e\nbb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }\ncd "$BB_CASE" || exit 99\n'; cat; } > .ns.sh
  unshare -rm bash .ns.sh
}
## mount with no arguments lists the mount table
ns <<'EOS'
mount -t tmpfs none /proc
: > /proc/filesystems
printf 'srcA /mnt/a tmpfs rw,relatime 0 0\nsrcB /mnt/b ext4 rw,size=1m 0 0\nrootfs / rootfs rw 0 0\n' > /proc/mounts
bb mount; echo "rc=$?"
EOS
## mount without /proc/mounts says so; a directory reads as an empty table
ns <<'EOS'
mount -t tmpfs none /proc
: > /proc/filesystems
bb mount; echo "rc=$?"
mkdir /proc/mounts
bb mount; echo "rc=$?"
EOS
## mount autodetect prefers /etc/filesystems over /proc/filesystems
ns <<'EOS'
mkdir -p d
mount -t tmpfs none /etc
printf 'tmpfs\next4\n' > /etc/filesystems
printf 'ext4\n' > /proc/filesystems
bb mount -f -vv none d; echo "rc=$?"
rm /etc/filesystems
bb mount -f -vv none d; echo "rc=$?"
EOS
## mount -t filters the table listing
ns <<'EOS'
mount -t tmpfs none /proc
: > /proc/filesystems
printf 'srcA /mnt/a tmpfs rw,relatime 0 0\nsrcB /mnt/b ext4 rw,size=1m 0 0\n' > /proc/mounts
bb mount -t tmpfs; echo "rc=$?"
bb mount -t ext4; echo "rc=$?"
bb mount -t ext4,tmpfs; echo "rc=$?"
bb mount -t nosuch; echo "rc=$?"
EOS
## mount fstab entry with only two fields has an empty type and options
ns <<'EOS'
mkdir -p d
printf 'none d\n' > f
bb mount -a -T f -f -vv; echo "rc=$?"
EOS
## mount fstab decodes \\040, \\011, \\012 and \\134 only
ns <<'EOS'
printf 'a\\040b d\\011x tmpfs\\134t o\\012p 0 0\nx\\\\y d tmpfs o\nz\\101w d tmpfs o\n' > f
bb mount -a -T f -f -vv 2>&1 | cat -v; echo "rc=${PIPESTATUS[0]}"
EOS
## mount fstab skips comments, blank lines and leading blanks
ns <<'EOS'
printf '# comment\n\n   \n  # indented comment\n   none  d   tmpfs  defaults  0 0\n' > f
bb mount -a -T f -f -vv; echo "rc=$?"
EOS
## mount fstab line longer than the 1k getmntent buffer is cut
ns <<'EOS'
python3 -c "open('f','w').write('none ' + 'd'*1500 + ' tmpfs defaults 0 0\nnone e tmpfs defaults 0 0\n')"
bb mount -a -T f -f -vv | cut -c1-100; echo "rc=${PIPESTATUS[0]}"
EOS
## mount -a skips noauto and swap
ns <<'EOS'
mkdir -p a b c d
printf 'none a tmpfs defaults 0 0\nnone b tmpfs noauto 0 0\nnone c swap defaults 0 0\nnone d tmpfs ro,user 0 0\n' > f
bb mount -a -T f -f -vv; echo "rc=$?"
EOS
## mount -a -O filters by fstab options
ns <<'EOS'
mkdir -p a b c
printf 'none a tmpfs a,c 0 0\nnone b tmpfs a,b,c 0 0\nnone c tmpfs a 0 0\n' > f
bb mount -a -T f -f -vv -O a,c; echo "rc=$?"
bb mount -a -T f -f -vv -O nob; echo "rc=$?"
bb mount -a -T f -f -vv -O a,nob; echo "rc=$?"
bb mount -a -T f -f -vv -O no; echo "rc=$?"
EOS
## mount -a type lists, including the "no" prefix
ns <<'EOS'
mkdir -p a
printf 'none a ext4 defaults 0 0\n' > f
bb mount -a -T f -f -vv -t ext4,tmpfs; echo "rc=$?"
bb mount -a -T f -f -vv -t notmpfs; echo "rc=$?"
bb mount -a -T f -f -vv -t noext4; echo "rc=$?"
bb mount -a -T f -f -vv -t ,ext4; echo "rc=$?"
EOS
## mount -a counts failed mounts and reports each
ns <<'EOS'
mkdir -p a; : > file
printf 'none nodir tmpfs defaults 0 0\nnone file tmpfs defaults 0 0\nnone a tmpfs defaults 0 0\n' > f
bb mount -a -T f; echo "rc=$?"
EOS
## mount -a says what is already mounted with -v
ns <<'EOS'
mkdir -p a b
mount -t tmpfs none /proc
: > /proc/filesystems
printf 'srcA a tmpfs rw 0 0\n' > /proc/mounts
printf 'none a tmpfs defaults 0 0\nnone b tmpfs defaults 0 0\n' > f
bb mount -a -T f -v; echo "rc=$?"
EOS
## mount -f -vv prints flags and data of every option
ns <<'EOS'
mkdir -p d
bb mount -f -vv -t tmpfs none d; echo "rc=$?"
bb mount -f -vv -t tmpfs -o nosuid,nodev,noexec,sync,dirsync,noatime,nodiratime,relatime,strictatime,lazytime,nosymfollow,mand,loud none d; echo "rc=$?"
bb mount -f -vv -t tmpfs -o defaults,user,users,nofail,_netdev,comment=x none d; echo "rc=$?"
bb mount -f -vv -t tmpfs -o huge=never,x=1,y=2 none d; echo "rc=$?"
EOS
## mount -r and -w set the read-only flag, last one in the option string wins
ns <<'EOS'
mkdir -p d
bb mount -f -vv -r -t tmpfs none d; echo "rc=$?"
bb mount -f -vv -w -t tmpfs none d; echo "rc=$?"
bb mount -f -vv -r -w -t tmpfs none d; echo "rc=$?"
bb mount -f -vv -o ro -o rw -t tmpfs none d; echo "rc=$?"
bb mount -f -vv -o rw,ro -t tmpfs none d; echo "rc=$?"
EOS
## mount merges repeated -o options without duplicates
ns <<'EOS'
mkdir -p d
bb mount -f -vv -o x=1 -o y=2 -t tmpfs none d; echo "rc=$?"
bb mount -f -vv -o x=1,x=1 -o y=2 -t tmpfs none d; echo "rc=$?"
bb mount -f -vv --bind --make-private d; echo "rc=$?"
bb mount -f -vv -o bind -o move d; echo "rc=$?"
EOS
## mount -f with an fstab entry merges the fstab options and -o
ns <<'EOS'
mkdir -p a
printf 'none a tmpfs x=1 0 0\n' > f
bb mount -T f -f -vv -o y=2 a; echo "rc=$?"
bb mount -T f -f -vv -o ro a; echo "rc=$?"
EOS
## mount bind, rbind, move really move a mount
ns <<'EOS'
mkdir -p a b c
echo hi > a/f
bb mount -o bind a b; echo "rc=$?"
cat b/f
bb mount -o rbind a c; echo "rc=$?"
cat c/f
mkdir d
bb mount -o move b d; echo "rc=$?"
cat d/f
bb umount d; echo "rc=$?"
EOS
## mount --bind and --move long options
ns <<'EOS'
mkdir -p a b c
echo hi > a/f
bb mount --bind a b; echo "rc=$?"
cat b/f
bb mount --move b c; echo "rc=$?"
cat c/f
bb umount c; echo "rc=$?"
EOS
## mount --make-private and -o make-rshared on a mountpoint
ns <<'EOS'
mkdir -p a
bb mount -t tmpfs none a; echo "rc=$?"
bb mount --make-private a; echo "rc=$?"
bb mount -o make-rshared a; echo "rc=$?"
bb mount -o make-unbindable a; echo "rc=$?"
bb umount a; echo "rc=$?"
EOS
## mount shared subtree with no operand passes NULL to mount(2)
ns <<'EOS'
bb mount -a -o make-private; echo "rc=$?"
bb mount -o make-shared; echo "rc=$?"
EOS
## mount on a missing or non-directory mountpoint
ns <<'EOS'
mkdir -p a; : > file
bb mount -t tmpfs none nodir; echo "rc=$?"
bb mount -t tmpfs none file; echo "rc=$?"
bb mount -o bind a nodir; echo "rc=$?"
bb mount -o bind nodir a; echo "rc=$?"
EOS
## mount autodetects the first block-backed type of /proc/filesystems
ns <<'EOS'
mkdir -p d
mount -t tmpfs none /proc
printf 'nodev\tsysfs\n  # comment\n*tmpfs\n\ntmpfs\next4\n' > /proc/filesystems
bb mount -f -vv none d; echo "rc=$?"
bb mount -f -vv -t auto none d; echo "rc=$?"
: > /proc/filesystems
bb mount -f -vv none d; echo "rc=$?"
bb mount -vv none d; echo "rc=$?"
EOS
## mount -T of a missing file and of an unreadable one
ns <<'EOS'
mkdir -p a
bb mount -a -T missing -f; echo "rc=$?"
mkdir dir
bb mount -a -T dir -f; echo "rc=$?"
EOS
## mount one operand not in fstab, and the default /etc/fstab
ns <<'EOS'
mkdir -p d
printf 'none d tmpfs defaults 0 0\n' > fake
bb mount nosuchthing -f; echo "rc=$?"
mount --bind fake /etc/fstab || { echo no-etc-fstab; exit 0; }
bb mount -f -vv d; echo "rc=$?"
bb mount -f -vv d/; echo "rc=$?"
bb mount -f -vv /nope; echo "rc=$?"
bb mount -a -f -vv -O defaults; echo "rc=$?"
EOS
## mount remount takes its options from /proc/mounts
ns <<'EOS'
mkdir -p a b
bb mount -t tmpfs none a; echo "rc=$?"
bb mount -t tmpfs none b; echo "rc=$?"
mount -t tmpfs none /proc
: > /proc/filesystems
printf 'srcA a tmpfs rw,x=1 0 0\nsrcB b tmpfs rw 0 0\n' > /proc/mounts
bb mount -o remount,size=2m a; echo "rc=$?"
bb mount -o remount -f -vv; echo "rc=$?"
bb mount -o remount,ro b; echo "rc=$?"
EOS
## mount LABEL= and UUID= that resolve to nothing keep the name
ns <<'EOS'
mkdir -p d
bb mount -f -vv -t tmpfs LABEL=nosuch d; echo "rc=$?"
bb mount -f -vv -t tmpfs UUID=1234-5678 d; echo "rc=$?"
bb mount -t tmpfs UUID=1234-5678 d; echo "rc=$?"
EOS
## mount cifs names that cannot be parsed fail without an errno text
ns <<'EOS'
mkdir -p d
for f in //host //host/ ///s // '//host/'; do
  echo "[$f]"
  bb mount -vv -t cifs "$f" d; echo "rc=$?"
done
EOS
## mount cifs and nfs get their address options; the kernel refuses them [timeout=30]
ns <<'EOS'
mkdir -p d e
bb mount -vv -t cifs //localhost/share d; echo "rc=$?"
bb mount -vv -t nfs localhost:/x d; echo "rc=$?"
bb mount -vv localhost:/x e; echo "rc=$?"
bb mount -f -vv -t nfs localhost:/x d; echo "rc=$?"
EOS
## mount --help and bad usage
bb mount --help; echo "rc=$?"
## mount bad option and too many operands
bb mount -x; echo "rc=$?"
bb mount a b c; echo "rc=$?"
## mount -T without an argument
bb mount -T; echo "rc=$?"
