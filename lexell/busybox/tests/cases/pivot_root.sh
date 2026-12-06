# pivot_root cases. A successful pivot_root changes the namespace's root, so
# each case runs under `unshare -rm` and anything after the pivot uses shell
# builtins only (the host's absolute paths are gone then).
ns() {
  { printf 'set +e\nbb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }\ncd "$BB_CASE" || exit 99\n'; cat; } > .ns.sh
  unshare -rm bash .ns.sh
}
## pivot_root needs exactly two operands
bb pivot_root; echo "rc=$?"
## pivot_root with one operand
bb pivot_root NEW_ROOT; echo "rc=$?"
## pivot_root with three operands
ns <<'EOS'
mkdir -p a b c
bb pivot_root a b c; echo "rc=$?"
EOS
## pivot_root of a directory that is not a mountpoint
ns <<'EOS'
mkdir -p new new/put
bb pivot_root new new/put; echo "rc=$?"
EOS
## pivot_root with a missing NEW_ROOT or PUT_OLD
ns <<'EOS'
mkdir -p new new/put
mount -t tmpfs none new
bb pivot_root nodir new/put; echo "rc=$?"
bb pivot_root new nodir; echo "rc=$?"
EOS
## pivot_root of a file
ns <<'EOS'
mkdir -p new new/put
mount -t tmpfs none new
: > new/file
bb pivot_root new/file new/put; echo "rc=$?"
EOS
## pivot_root succeeds and moves the old root under PUT_OLD
ns <<'EOS'
mkdir -p new new/put
mount -t tmpfs none new
mkdir -p new/put
printf 'new-root-file\n' > new/file
bb pivot_root new new/put; echo "rc=$?"
[ -f /file ] && echo "file ok"
read line < /file; echo "line=$line"
[ -d /put ] && echo "put ok"
[ -d /put/tmp ] && echo "old root ok"
[ -e /put/usr/bin ] && echo "old usr ok"
EOS
