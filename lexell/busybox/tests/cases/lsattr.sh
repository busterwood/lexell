# lsattr cases. The flag ioctls work on btrfs and tmpfs files without privilege (A, d, S, C and the like);
# i and a need CAP_LINUX_IMMUTABLE (EPERM, in both). ext4 itself cannot be mounted unprivileged.
# The generation number of -v is the inode's, so it is masked.
gen() { sed -E 's/^( *[0-9]+ )?[0-9]+ +-/\1<gen> -/'; }
## lsattr lists the current directory
mkdir sub; touch b a .hid; mkdir .hdir
bb lsattr 2>&1 | sort; echo "rc=${PIPESTATUS[0]}"
## lsattr FILE and the -a, -d options
mkdir d; touch d/x d/.y f
bb lsattr f; bb lsattr -d d; bb lsattr d | sort; bb lsattr -a d | sort; bb lsattr -ad d | sort; echo rc=$?
## lsattr shows the flags that were set
touch f; bb chattr +Ad f; bb lsattr f; bb chattr -A f; bb lsattr f; bb chattr +S f; bb lsattr f; bb lsattr -l f
## lsattr -l names every flag
touch f; bb chattr +AdSC f 2>&1; bb lsattr -l f; bb chattr =A f; bb lsattr -l f; bb chattr =d f; bb lsattr -l f
## lsattr -l lines are padded to 28
touch f longname_longname_longname_longname_xx; bb chattr +A f longname_longname_longname_longname_xx; bb lsattr -l f longname_longname_longname_longname_xx
## lsattr -v shows the generation number
touch f; bb lsattr -v f | gen; bb lsattr -vl f | gen
## lsattr -p shows the project id
touch f; bb lsattr -p f; bb lsattr -pv f | gen; bb lsattr -pl f
## lsattr -R recurses and prints headers
mkdir -p d/s1/s2 d/s3; touch d/a d/s1/b d/s1/s2/c d/s3/.hid
bb lsattr -R d; bb lsattr -Ra d; bb lsattr -R d/s1 d/s3
## lsattr -R with no operand
mkdir -p d/s1; touch d/a d/s1/b
bb lsattr -R | sort
## lsattr -Rd does not read directories
mkdir -p d/s1; touch d/a
bb lsattr -Rd d; bb lsattr -Rd .
## lsattr on a missing file
bb lsattr nofile; echo rc=$?; touch f; bb lsattr f nofile f; echo rc=$?
## lsattr on a symlink, a fifo, a device
touch f; ln -s f l; mkfifo p; bb lsattr l p /dev/null; bb lsattr -d l p; mkdir d; ln -s f d/l; mkfifo d/p; bb lsattr d | sort
## lsattr on a dangling symlink and a link loop
ln -s nowhere l1; ln -s l2 l2; bb lsattr l1 l2; mkdir d; ln -s nowhere d/l1; bb lsattr d
## lsattr on an unreadable file and directory
touch f; chmod 000 f; bb lsattr f; echo rc=$?; mkdir d; touch d/x; chmod 000 d; bb lsattr d; echo rc=$?; bb lsattr -d d; chmod 700 d
## lsattr on a directory that cannot be listed with -R
mkdir -p d/s; touch d/s/x; chmod 000 d/s; bb lsattr -R d; echo rc=$?; chmod 700 d/s
## lsattr on a directory entry that vanishes (a name with a newline, a space and a dash)
touch 'a b' $'c\nd' -- -e; bb lsattr -- 'a b' $'c\nd' -e; bb lsattr | sort
## lsattr with a directory argument that has a trailing slash
mkdir d; touch d/x; bb lsattr d/ d// | sort; bb lsattr -d d/
## lsattr -R with a trailing slash
mkdir -p d/s; touch d/s/x; bb lsattr -R d/
## lsattr with a bad option
bb lsattr -z 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
## lsattr in an empty tmpfs (private mount namespace)
mkdir m; unshare -rm sh -c "mount -t tmpfs none m && cd m && touch f && mkdir d && touch d/g && $BB_LINKS/chattr +A f && $BB_LINKS/lsattr -l f && $BB_LINKS/lsattr -R . | sort; $BB_LINKS/chattr +a f; $BB_LINKS/lsattr f" 2>&1
## lsattr -a lists . and ..
bb lsattr -a . | sort | cut -c22-
