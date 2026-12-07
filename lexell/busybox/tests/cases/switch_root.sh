# switch_root cases. switch_root acts on "/", must be PID 1 and needs a
# ramfs/tmpfs root with a regular /init, so the cases build a small chroot:
# a tmpfs (or a plain directory, for the ramfs check) holding a copy of the
# applet and the libraries it needs. They run under `unshare -rmpf` (user,
# mount and PID namespace, forked so the applet is PID 1) and the script
# ends with exec so the applet itself is PID 1.
NS_PRELUDE='set +e
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
prep() {
  local d=$1
  mkdir -p "$d/lib64" "$d/usr/lib"
  cp /usr/lib64/ld-linux-x86-64.so.2 "$d/lib64/"
  for f in $(ldd "$BB_LINKS/busybox" | sed -n "s/.*=> \(\/[^ ]*\).*/\1/p"); do
    cp -L --parents "$f" "$d/"
  done
}
cd "$BB_CASE" || exit 99
'
ns() { { printf '%s' "$NS_PRELUDE"; cat; } > .ns.sh; unshare -rm bash .ns.sh; }
nsp() { { printf '%s' "$NS_PRELUDE"; cat; } > .ns.sh; unshare -rmpf bash .ns.sh; }
## switch_root needs two operands
bb switch_root; echo "rc=$?"
## switch_root with one operand
bb switch_root onlyone; echo "rc=$?"
## switch_root NEW_ROOT that is not a mountpoint shows usage
nsp <<'EOS'
mkdir -p d
exec "$BB_LINKS/switch_root" d /init
EOS
## switch_root without a regular /init in the old root
nsp <<'EOS'
mkdir -p root root/newroot
mount -t tmpfs none root
prep root
cp "$BB_LINKS/busybox" root/switch_root
mount -t tmpfs none root/newroot
mkdir -p root/init
exec chroot root /switch_root /newroot /init
EOS
## switch_root when / is not ramfs or tmpfs
nsp <<'EOS'
mkdir -p b b/nr
printf '#!/bin/sh\necho old-init\n' > b/init
prep b
cp "$BB_LINKS/busybox" b/switch_root
mount -t tmpfs none b/nr
exec chroot b /switch_root /nr /init
EOS
rm -rf b
## switch_root moves the new root in place and executes its init
nsp <<'EOS'
mkdir -p root root/newroot/bin
mount -t tmpfs none root
prep root
cp "$BB_LINKS/busybox" root/switch_root
prep root/newroot
cp "$BB_LINKS/busybox" root/newroot/bin/busybox
ln -s busybox root/newroot/bin/sh
printf '#!/bin/sh\necho init-ran\necho args: $*\n' > root/newroot/init
chmod +x root/newroot/init
printf '#!/bin/sh\necho old-init\n' > root/init
exec chroot root /switch_root /newroot /init hello world
EOS
## switch_root -c reopens stdio on a device in the new root
nsp <<'EOS'
mkdir -p root root/newroot/bin
mount -t tmpfs none root
prep root
cp "$BB_LINKS/busybox" root/switch_root
prep root/newroot
cp "$BB_LINKS/busybox" root/newroot/bin/busybox
ln -s busybox root/newroot/bin/sh
printf '#!/bin/sh\necho init-ran\n' > root/newroot/init
chmod +x root/newroot/init
printf '#!/bin/sh\necho old-init\n' > root/init
exec chroot root /switch_root -c /dev/console /newroot /init
EOS
## switch_root whose NEW_INIT is missing after the move
nsp <<'EOS'
mkdir -p root root/newroot
mount -t tmpfs none root
prep root
cp "$BB_LINKS/busybox" root/switch_root
prep root/newroot
printf '#!/bin/sh\necho old-init\n' > root/init
exec chroot root /switch_root /newroot /init
EOS
## switch_root with a bad option
bb switch_root -x /newroot /init; echo "rc=$?"
