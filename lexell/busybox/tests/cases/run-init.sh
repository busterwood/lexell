# run-init cases. run-init is switch_root's other applet (same C file): with
# -n it needs no PID 1, but it still acts on "/" and checks /init and the root
# filesystem type, so the cases build a chroot holding the applet and its
# libraries. Cases that reach the real switch run under `unshare -rmpf` and
# exec the applet, as in switch_root.sh.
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
# A chroot on a tmpfs, the applet inside, and /init as a regular file.
tmproot() {
  mkdir -p "$1"
  mount -t tmpfs none "$1"
  prep "$1"
  cp "$BB_LINKS/busybox" "$1/run-init"
  printf '#!/bin/sh\necho old-init\n' > "$1/init"
  chmod +x "$1/init"
}
## run-init needs two operands
bb run-init; echo "rc=$?"
## run-init with one operand
bb run-init onlyone; echo "rc=$?"
## run-init with a bad option
bb run-init -x /newroot /init; echo "rc=$?"
## run-init --help
bb run-init --help
## run-init -n when NEW_ROOT is not a mountpoint shows usage
ns <<'EOS'
mkdir -p root
tmproot root
exec chroot root /run-init -n / /init
EOS
## run-init without -n and not PID 1 shows usage
ns <<'EOS'
mkdir -p root root/newroot
tmproot root
mount -t tmpfs none root/newroot
exec chroot root /run-init /newroot /init
EOS
## run-init -n without a regular /init in the old root
ns <<'EOS'
mkdir -p root root/newroot
mount -t tmpfs none root
prep root
cp "$BB_LINKS/busybox" root/run-init
mkdir -p root/init
mount -t tmpfs none root/newroot
exec chroot root /run-init -n /newroot /newinit
EOS
## run-init -n with /init a directory
ns <<'EOS'
mkdir -p root root/newroot
mount -t tmpfs none root
prep root
cp "$BB_LINKS/busybox" root/run-init
mkdir -p root/init
mount -t tmpfs none root/newroot
exec chroot root /run-init -n /newroot /newinit
EOS
## run-init -n when / is not ramfs or tmpfs
ns <<'EOS'
mkdir -p b b/nr
printf '#!/bin/sh\necho old-init\n' > b/init
prep b
cp "$BB_LINKS/busybox" b/run-init
mount -t tmpfs none b/nr
exec chroot b /run-init -n /nr /init
EOS
rm -rf b
## run-init -n succeeds when NEW_INIT is executable
ns <<'EOS'
mkdir -p root root/newroot
tmproot root
mount -t tmpfs none root/newroot
printf '#!/bin/sh\nexit 3\n' > root/newroot/myinit
chmod +x root/newroot/myinit
exec chroot root /run-init -n /newroot /myinit
EOS
## run-init -n with a missing NEW_INIT
ns <<'EOS'
mkdir -p root root/newroot
tmproot root
mount -t tmpfs none root/newroot
exec chroot root /run-init -n /newroot /noinit
EOS
## run-init -n with a NEW_INIT that is not executable
ns <<'EOS'
mkdir -p root root/newroot
tmproot root
mount -t tmpfs none root/newroot
: > root/newroot/myinit
exec chroot root /run-init -n /newroot /myinit
EOS
## run-init -n with a NEW_INIT that is a directory
ns <<'EOS'
mkdir -p root root/newroot
tmproot root
mount -t tmpfs none root/newroot
mkdir -p root/newroot/myinit
exec chroot root /run-init -n /newroot /myinit
EOS
## run-init -n -c redirects stdio to a device after the chroot
ns <<'EOS'
mkdir -p root root/newroot
tmproot root
mount -t tmpfs none root/newroot
printf '#!/bin/sh\nexit 3\n' > root/newroot/myinit
chmod +x root/newroot/myinit
: > root/newroot/console
chroot root /run-init -n -c /console /newroot /noinit
echo "rc=$?"
od -c root/newroot/console
EOS
## run-init -n -c a console that cannot be opened
ns <<'EOS'
mkdir -p root root/newroot
tmproot root
mount -t tmpfs none root/newroot
printf '#!/bin/sh\nexit 3\n' > root/newroot/myinit
chmod +x root/newroot/myinit
exec chroot root /run-init -n -c /noconsole /newroot /myinit
EOS
## run-init -d with an unknown capability
bb run-init -d foo -n . /init; echo "rc=$?"
## run-init -d cap_41 is out of range
bb run-init -d cap_41 -n . /init; echo "rc=$?"
## run-init -d chown drops the capability and continues
ns <<'EOS'
mkdir -p root root/newroot
tmproot root
mount -t tmpfs none root/newroot
exec chroot root /run-init -d chown -n /newroot /noinit
EOS
## run-init -d with a list of capabilities
ns <<'EOS'
mkdir -p root root/newroot
tmproot root
mount -t tmpfs none root/newroot
exec chroot root /run-init -d chown,setuid,cap_5 -n /newroot /noinit
EOS
## run-init -d with an empty list
ns <<'EOS'
mkdir -p root root/newroot
tmproot root
mount -t tmpfs none root/newroot
exec chroot root /run-init -d '' -n /newroot /noinit
EOS
## run-init -d with a trailing comma
ns <<'EOS'
mkdir -p root root/newroot
tmproot root
mount -t tmpfs none root/newroot
exec chroot root /run-init -d 'chown,' -n /newroot /noinit
EOS
## run-init into a missing NEW_ROOT
bb run-init -n nodir /init; echo "rc=$?"
## run-init into a regular file as NEW_ROOT
: > f
bb run-init -n f /init; echo "rc=$?"
## run-init switches root and executes NEW_INIT with its arguments
nsp <<'EOS'
mkdir -p root root/newroot/bin
mount -t tmpfs none root
prep root
cp "$BB_LINKS/busybox" root/run-init
prep root/newroot
cp "$BB_LINKS/busybox" root/newroot/bin/busybox
ln -s busybox root/newroot/bin/sh
printf '#!/bin/sh\necho init-ran\necho args: $*\n' > root/newroot/init
chmod +x root/newroot/init
printf '#!/bin/sh\necho old-init\n' > root/init
exec chroot root /run-init /newroot /init hello world
EOS
