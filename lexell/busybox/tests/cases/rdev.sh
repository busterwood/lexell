# rdev cases. rdev prints the /dev node whose st_rdev equals the st_dev of "/".
# A user namespace cannot mknod a device node (the kernel asks for CAP_MKNOD in
# the initial namespace), so the success path cannot be exercised here: those
# cases are skipped with that reason, and the reachable cases are the failure
# path, an empty /dev, and the option handling.
## rdev with no block device behind /
bb rdev; echo "rc=$?"
## rdev ignores operands
bb rdev /dev/null extra; echo "rc=$?"
## rdev with an empty /dev finds nothing
{ printf 'set +e\nbb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }\ncd "$BB_CASE" || exit 99\n'; cat; } > .ns.sh
cat >> .ns.sh <<'EOS'
mkdir -p dev
mount -t tmpfs none /dev
bb rdev; echo "rc=$?"
EOS
unshare -rm bash .ns.sh
## rdev --help
bb rdev --help
## rdev prints the node when /dev has one for the root filesystem [skip]
# mknod of a block device needs CAP_MKNOD in the initial user namespace, which
# an unprivileged user namespace does not have (mknod returns EPERM).
bb rdev
