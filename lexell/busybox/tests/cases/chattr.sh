# chattr cases. A, d, S, C work unprivileged on btrfs and tmpfs; i and a need CAP_LINUX_IMMUTABLE and fail with
# EPERM in both. ext4 itself cannot be mounted unprivileged. -v and -p are rejected by btrfs/tmpfs (ENOTTY or
# EOPNOTSUPP), the same in both.
## chattr without arguments prints usage
bb chattr 2>&1 | head -4; echo rc=${PIPESTATUS[0]}
## chattr with only options and no file prints usage
bb chattr +A 2>&1 | head -4; echo rc=${PIPESTATUS[0]}
bb chattr -R 2>&1 | head -4; echo rc=${PIPESTATUS[0]}
## chattr needs -, + or =
touch f; bb chattr f; echo rc=$?; bb chattr f f; echo rc=$?
## chattr: = is incompatible with - and +
touch f; bb chattr =A +d f; echo rc=$?; bb chattr =A -d f; echo rc=$?; bb chattr -d =A f; echo rc=$?
## chattr: = with -R is fine
touch f; bb chattr =A -R f; echo rc=$?; bb lsattr f
## chattr can't set and unset a flag
touch f; bb chattr +A-A f; echo rc=$?; bb chattr +A -A f; echo rc=$?; bb chattr -A +A f; echo rc=$?
## chattr must use -v, -p, =, - or +
touch f; bb chattr -R f; echo rc=$?; bb chattr -f f; echo rc=$?; bb chattr -V f; echo rc=$?; bb chattr -RfV f; echo rc=$?
## chattr adds, removes and sets flags
touch f; bb chattr +A f; bb lsattr f; bb chattr +d f; bb lsattr f; bb chattr -A f; bb lsattr f; bb chattr =S f; bb lsattr f; bb chattr = f; bb lsattr f
## chattr with several flags in one word
touch f; bb chattr +AdS f; bb lsattr f; bb chattr -dS f; bb lsattr f; bb chattr -Ad f; bb lsattr f
## chattr with several operands
touch a b c; bb chattr +A a b c; bb lsattr a b c; bb chattr -A a nofile c; echo rc=$?; bb lsattr a b c
## chattr with several modifiers
touch f; bb chattr +A +d -S f; bb lsattr f; bb chattr -S -d +S f; echo rc=$?; bb lsattr f
## chattr rejects unknown flag letters with usage
touch f; bb chattr +z f 2>&1 | head -3; echo rc=${PIPESTATUS[0]}; bb chattr -z f 2>&1 | head -3; echo rc=${PIPESTATUS[0]}; bb chattr =z f 2>&1 | head -3
## chattr: s (secure deletion) is not accepted, nor are the lower-case letters that are not flags
touch f; for c in s b g h k l m n o q r w x y 0 1 ' ' % '*' '?'; do bb chattr "+$c" f 2>&1 | head -1; done
## chattr accepts every ext2 flag letter on the command line
touch f; for c in A a C c D d E e F I i j N P S T t u V; do echo "flag $c"; bb chattr "-$c" f 2>&1; echo rc=$?; done
## chattr + every flag letter (the kernel decides)
touch f; for c in A a C c D d E e F I i j N P S T t u V; do echo "flag $c"; bb chattr "+$c" f 2>&1; echo rc=$?; bb lsattr f 2>&1; done
## chattr =A on a file
touch f; bb chattr +d f; bb chattr =A f; bb lsattr f
## chattr on a directory
mkdir d; bb chattr +A d; bb lsattr -d d; bb chattr +D d; bb lsattr -d d; bb chattr -A d; bb lsattr -d d
## chattr clears DIRSYNC on a non-directory (+ and -)
touch f; bb chattr +D f; echo rc=$?; bb lsattr f
## chattr -R recurses
mkdir -p d/s1/s2 d/s3; touch d/a d/s1/b d/s1/s2/c d/s3/.hid; bb chattr -R +A d; bb lsattr -Ra d
## chattr -R with = and a symlink in the tree
mkdir -p d/s; touch d/a d/s/b; ln -s a d/l; ln -s s d/ls; bb chattr -R +A d; echo rc=$?; bb lsattr -Ra d | sort
## chattr -R on a file
touch f; bb chattr -R +A f; bb lsattr f
## chattr -R on a missing path and an unreadable directory
bb chattr -R +A nofile; echo rc=$?; mkdir -p d/s; touch d/s/x; chmod 000 d/s; bb chattr -R +A d; echo rc=$?; chmod 700 d/s; bb lsattr -Ra d
## chattr -R on an unreadable directory (not even stat works inside)
mkdir -p d/s; touch d/s/x; chmod 000 d; bb chattr -R +A d; echo rc=$?; chmod 700 d
## chattr -R with the option after the flags
mkdir d; touch d/a; bb chattr +A -R d; bb lsattr -R d
## chattr on a symlink fails to open it
touch f; ln -s f l; bb chattr +A l; echo rc=$?; bb lsattr f
## chattr on a dangling symlink
ln -s nowhere l; bb chattr +A l; echo rc=$?
## chattr on a fifo and a device is silently skipped
mkfifo p; bb chattr +A p /dev/null; echo rc=$?
## chattr on a missing file
bb chattr +A nofile; echo rc=$?
## chattr on a file that cannot be opened
touch f; chmod 000 f; bb chattr +A f; echo rc=$?; chmod 600 f
## chattr -v with a version
touch f; bb chattr -v 5 f; echo rc=$?; bb chattr -v 0 f; echo rc=$?; bb chattr -v 4294967295 f; echo rc=$?
## chattr -v with a bad number
touch f; bb chattr -v abc f; echo rc=$?; bb chattr -v -1 f; echo rc=$?; bb chattr -v 4294967296 f; echo rc=$?; bb chattr -v '' f; echo rc=$?; bb chattr -v 0x10 f; echo rc=$?
## chattr -v without a value
touch f; bb chattr -v 2>&1 | head -2; echo rc=${PIPESTATUS[0]}; bb chattr -RV -v 2>&1 | head -2; echo rc=${PIPESTATUS[0]}
## chattr -p with a project id
touch f; bb chattr -p 7 f; echo rc=$?; bb chattr -p 0 f; echo rc=$?; bb chattr -p x f; echo rc=$?; bb chattr -p 2>&1 | head -2
## chattr -p and -v together, and with flags
touch f; bb chattr -p 7 -v 3 f; echo rc=$?; bb chattr -v 3 -p 7 +A f; echo rc=$?; bb lsattr f
## chattr -vp takes two operands in order
touch f; bb chattr -vp 3 7 f; echo rc=$?; bb chattr -pv 7 3 f; echo rc=$?; bb chattr -vv 1 2 f; echo rc=$?
## chattr -Rv takes the version after the word
mkdir d; touch d/a; bb chattr -Rv 3 d; echo rc=$?; bb chattr -v3 d; echo rc=$?
## chattr -v then flags
touch f; bb chattr -v 5 +A f; echo rc=$?; bb lsattr f
## chattr keeps going after an error
touch a b; bb chattr +A a nofile b; echo rc=$?; bb lsattr a b
## chattr with an empty argument
touch f; bb chattr +A '' f; echo rc=$?; bb chattr '' +A f 2>&1 | head -2; echo rc=${PIPESTATUS[0]}
## chattr: a file named like an option after the flags
touch ./-x ./+y; bb chattr +A -- ./-x; echo rc=$?; bb lsattr ./-x
## chattr in a private tmpfs
mkdir m; unshare -rm sh -c "mount -t tmpfs none m && cd m && touch f && mkdir d && touch d/g && $BB_LINKS/chattr +A f && $BB_LINKS/lsattr -l f; $BB_LINKS/chattr -R +dA d; $BB_LINKS/lsattr -R .| sort; $BB_LINKS/chattr +a f; $BB_LINKS/chattr +i f; $BB_LINKS/chattr =A f; $BB_LINKS/lsattr f; $BB_LINKS/chattr -v 3 f; $BB_LINKS/chattr -p 3 f" 2>&1
