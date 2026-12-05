## wall message reaches every logged-in line [root]
export -f bb; unshare -m bash -c 'mount -t tmpfs none /dev && for l in $(who | awk "{print \$2}"); do mkdir -p /dev/$(dirname $l); : > /dev/$l; done; echo "hello all" | bb wall; echo "rc=$?"; for l in $(who | awk "{print \$2}"); do echo "$l: $(cat /dev/$l)"; done | sort -u'
## wall message from a file [root]
export -f bb; printf 'from file\n' > m; unshare -m bash -c 'mount -t tmpfs none /dev && for l in $(who | awk "{print \$2}"); do mkdir -p /dev/$(dirname $l); : > /dev/$l; done; bb wall m; echo "rc=$?"; for l in $(who | awk "{print \$2}"); do echo "$l: $(cat /dev/$l)"; done | sort -u'
## wall empty message writes nothing [root]
export -f bb; unshare -m bash -c 'mount -t tmpfs none /dev && for l in $(who | awk "{print \$2}"); do mkdir -p /dev/$(dirname $l); : > /dev/$l; done; : | bb wall; echo "rc=$?"; for l in $(who | awk "{print \$2}"); do wc -c < /dev/$l; done | sort -u'
## wall message without a trailing newline [root]
export -f bb; unshare -m bash -c 'mount -t tmpfs none /dev && for l in $(who | awk "{print \$2}"); do mkdir -p /dev/$(dirname $l); : > /dev/$l; done; printf "no newline" | bb wall; for l in $(who | awk "{print \$2}"); do cat /dev/$l; echo; done | sort -u'
## wall long message [root]
export -f bb; unshare -m bash -c 'mount -t tmpfs none /dev && for l in $(who | awk "{print \$2}"); do mkdir -p /dev/$(dirname $l); : > /dev/$l; done; seq 1 5000 | bb wall; for l in $(who | awk "{print \$2}"); do wc -c < /dev/$l; done | sort -u'
## wall missing tty fails [root]
export -f bb; unshare -m bash -c 'mount -t tmpfs none /dev; echo hi | bb wall; echo "rc=$?"'
## wall missing message file
bb wall nonexistent; echo "rc=$?"
## wall message file is a directory
mkdir d; bb wall d; echo "rc=$?"
## wall stdin closed
bb wall <&-; echo "rc=$?"
## wall --help is a file name
bb wall --help; echo "rc=$?"
