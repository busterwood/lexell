## cpio -o creates newc
mkdir d; printf 'hello\n' > d/a; printf 'world!\n' > d/b; touch -d '2001-02-03 04:05:06' d d/a d/b; printf 'd\nd/a\nd/b\n' | bb cpio -o -H newc --renumber-inodes --ignore-devno > t.cpio; echo "rc=$?"; md5sum t.cpio; od -c t.cpio | head -20
## cpio -o without format shows usage
mkdir d; printf 'd\n' | bb cpio -o 2>&1 | head -3; echo "rc=$?"
## cpio -o with wrong format
printf 'd\n' | bb cpio -o -H crc 2>&1 | head -3
## cpio -o --create long options
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | bb cpio --create --format newc --renumber-inodes --ignore-devno | md5sum
## cpio -o -F file
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | bb cpio -o -H newc -F out.cpio --renumber-inodes --ignore-devno; echo "rc=$?"; md5sum out.cpio
## cpio -o --file long
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | bb cpio -o -H newc --file=out.cpio --renumber-inodes --ignore-devno; md5sum out.cpio
## cpio -o missing file
printf 'a\n' > a; printf 'a\nnofile\nb\n' | bb cpio -o -H newc --renumber-inodes --ignore-devno > t.cpio; echo "rc=$?"
## cpio -o skips ./ prefixes and empty names
printf 'a\n' > a; mkdir d; touch -d '2001-02-03 04:05:06' a d; printf './a\n.//d\n./\n\n././a\n' | bb cpio -o -H newc --renumber-inodes --ignore-devno | bb cpio -t
## cpio -o NUL terminated
printf 'a\n' > a; printf 'b\n' > b; touch -d '2001-02-03 04:05:06' a b; printf 'a\0b\0' | bb cpio -o0 -H newc --renumber-inodes --ignore-devno | md5sum
## cpio -o --null with newline in name
printf 'x\n' > 'a
b'; touch -d '2001-02-03 04:05:06' 'a
b'; printf 'a\nb\0' | bb cpio --null -o -H newc --renumber-inodes --ignore-devno | md5sum
## cpio -o NUL terminated without a final NUL
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a' | bb cpio -o0 -H newc --renumber-inodes --ignore-devno | md5sum
## cpio -o last line without newline
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a' | bb cpio -o -H newc --renumber-inodes --ignore-devno | md5sum
## cpio -o symlinks
printf 'a\n' > a; ln -s a l; touch -d '2001-02-03 04:05:06' a; touch -h -d '2001-02-03 04:05:06' l; printf 'a\nl\n' | bb cpio -o -H newc --renumber-inodes --ignore-devno | md5sum
## cpio -o -L dereferences
printf 'a\n' > a; ln -s a l; touch -d '2001-02-03 04:05:06' a l; printf 'l\n' | bb cpio -oL -H newc --renumber-inodes --ignore-devno | md5sum
## cpio -o --dereference is not an option
printf 'l\n' | bb cpio -o --dereference -H newc 2>&1 | head -2
## cpio -o hard links
printf 'a\n' > a; ln a b; ln a c; printf 'z\n' > z; touch -d '2001-02-03 04:05:06' a z; printf 'a\nz\nb\nc\n' | bb cpio -o -H newc --renumber-inodes --ignore-devno > t.cpio; md5sum t.cpio; bb cpio -tv < t.cpio | awk '{print $1, $2, $5, $NF}'
## cpio -o hard links without renumbering
printf 'a\n' > a; ln a b; touch -d '2001-02-03 04:05:06' a; printf 'a\nb\n' | bb cpio -o -H newc --ignore-devno > t.cpio; bb cpio -tv < t.cpio | awk '{print $1, $2, $5, $NF}'; rm t.cpio
## cpio -o fifo
mkfifo ff; touch -d '2001-02-03 04:05:06' ff; printf 'ff\n' | bb cpio -o -H newc --renumber-inodes --ignore-devno | md5sum
## cpio -o directory
mkdir -p d/e; touch -d '2001-02-03 04:05:06' d d/e; printf 'd\nd/e\n' | bb cpio -o -H newc --renumber-inodes --ignore-devno | md5sum
## cpio -o -R sets owner
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | bb cpio -o -H newc -R 1000:2000 --renumber-inodes --ignore-devno | bb cpio -tv | awk '{print $2, $3}'
## cpio -o --owner long
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | bb cpio -o -H newc --owner=5 --renumber-inodes --ignore-devno | od -An -c | head -3
## cpio -o --owner with a group only
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | bb cpio -o -H newc -R :7 --renumber-inodes --ignore-devno | od -An -c | head -3
## cpio -o -R unknown user
printf 'a\n' > a; printf 'a\n' | bb cpio -o -H newc -R nosuchuser:x 2>&1 | head -2; echo "rc=$?"
## cpio -o -R unknown user without group
printf 'a\n' > a; printf 'a\n' | bb cpio -o -H newc -R nosuchuser 2>&1 | head -2
## cpio -o -R root
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | bb cpio -o -H newc -R root:root --renumber-inodes --ignore-devno | od -An -c | head -3
## cpio -o empty file and large file
: > e; seq 1 100000 > big; touch -d '2001-02-03 04:05:06' e big; printf 'e\nbig\n' | bb cpio -o -H newc --renumber-inodes --ignore-devno | md5sum
## cpio -o with odd sized names for padding
for n in a ab abc abcd abcde; do printf 'x' > $n; touch -d '2001-02-03 04:05:06' $n; done; printf 'a\nab\nabc\nabcd\nabcde\n' | bb cpio -o -H newc --renumber-inodes --ignore-devno | md5sum
## cpio -o with devno kept
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | bb cpio -o -H newc --renumber-inodes | md5sum | sed 's/ .*//' | wc -c
## cpio -o no input
bb cpio -o -H newc < /dev/null | od -c | head -5; echo "rc=$?"
## cpio -o only the trailer is 124 bytes + padding
bb cpio -o -H newc < /dev/null | wc -c
## cpio -o to a full device
printf 'a\n' > a; printf 'a\n' | bb cpio -o -H newc > /dev/full; echo "rc=$?"
## cpio -t lists
mkdir d; printf 'hello\n' > d/a; touch -d '2001-02-03 04:05:06' d d/a; printf 'd\nd/a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; bb cpio -t < t.cpio 2>&1
## cpio -t prints the blocks count
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; bb cpio -t < t.cpio
## cpio -t --quiet
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; bb cpio -t --quiet < t.cpio
## cpio -tv long list
mkdir d; printf 'hello\n' > d/a; ln -s a d/l; touch -d '2001-02-03 04:05:06' d d/a; touch -h -d '2001-02-03 04:05:06' d/l; printf 'd\nd/a\nd/l\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; bb cpio -tv < t.cpio 2>&1
## cpio -t -F archive
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; bb cpio -t -F t.cpio; bb cpio -t --file t.cpio
## cpio -t missing -F file
bb cpio -t -F nofile.cpio; echo "rc=$?"
## cpio -t selected members
mkdir d; printf 'a\n' > d/a; printf 'b\n' > d/b; printf 'd\nd/a\nd/b\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; bb cpio -t d/b < t.cpio; bb cpio -t 'd/*' < t.cpio
## cpio -i extracts
mkdir d; printf 'hello\n' > d/a; printf 'd\nd/a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm -r d; bb cpio -i < t.cpio; echo "rc=$?"; ls -R; cat d/a
## cpio -i creates leading directories only with -d
mkdir d; printf 'hello\n' > d/a; printf 'd/a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm -r d; bb cpio -i < t.cpio; echo "rc=$?"; ls
## cpio -id creates leading directories
mkdir d; printf 'hello\n' > d/a; printf 'd/a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm -r d; bb cpio -id < t.cpio; echo "rc=$?"; ls -R
## cpio -i --extract
mkdir d; printf 'hello\n' > d/a; printf 'd\nd/a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm -r d; bb cpio --extract < t.cpio; ls -R
## cpio -iv verbose
mkdir d; printf 'hello\n' > d/a; printf 'd\nd/a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm -r d; bb cpio -iv < t.cpio 2>&1
## cpio -itv is long listing
mkdir d; printf 'hello\n' > d/a; touch -d '2001-02-03 04:05:06' d d/a; printf 'd\nd/a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm -r d; bb cpio -itv < t.cpio 2>&1
## cpio -it extracts nothing
mkdir d; printf 'hello\n' > d/a; printf 'd\nd/a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm -r d; bb cpio -it < t.cpio >/dev/null 2>&1; ls
## cpio -m restores mtime
mkdir d; printf 'hello\n' > d/a; touch -d '2001-02-03 04:05:06' d d/a; printf 'd\nd/a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm -r d; bb cpio -im < t.cpio; stat -c '%Y' d/a
## cpio -i without -m uses the current time
mkdir d; printf 'hello\n' > d/a; touch -d '2001-02-03 04:05:06' d d/a; printf 'd\nd/a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm -r d; bb cpio -i < t.cpio; stat -c '%Y' d/a | awk '{print ($1 > 1000000000 && $1 != 981173106) ? "now" : "old"}'
## cpio -i does not overwrite newer files
mkdir d; printf 'new\n' > d/a; touch -d '2001-02-03 04:05:06' d/a d; printf 'd\nd/a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; printf 'old\n' > d/a; bb cpio -i < t.cpio 2>&1; echo "rc=$?"; cat d/a
## cpio -i overwrites older files
mkdir d; printf 'new\n' > d/a; touch -d '2001-02-03 04:05:06' d/a; printf 'd/a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; printf 'old\n' > d/a; touch -d '2000-01-01' d/a; bb cpio -i < t.cpio 2>&1; echo "rc=$?"; cat d/a
## cpio -iu overwrites unconditionally
mkdir d; printf 'new\n' > d/a; touch -d '2001-02-03 04:05:06' d/a; printf 'd/a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; printf 'old\n' > d/a; touch -d '2010-01-01' d/a; bb cpio -iu < t.cpio 2>&1; echo "rc=$?"; cat d/a
## cpio -i selected members
mkdir d; printf 'a\n' > d/a; printf 'b\n' > d/b; printf 'd\nd/a\nd/b\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm -r d; bb cpio -id d/b < t.cpio; ls -R
## cpio -i member not in the archive
mkdir d; printf 'a\n' > d/a; printf 'd/a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm -r d; bb cpio -id nothing < t.cpio; echo "rc=$?"; ls
## cpio -i symlinks
mkdir d; printf 'a\n' > d/a; ln -s a d/l; ln -s /etc/passwd d/abs; ln -s ../x d/up; printf 'd\nd/a\nd/l\nd/abs\nd/up\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm -r d; bb cpio -i < t.cpio; ls -l d | awk '{print $9, $10, $11}'
## cpio -i hard links
printf 'a\n' > a; ln a b; ln a c; printf 'a\nb\nc\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm a b c; bb cpio -i < t.cpio; echo "rc=$?"; ls -i a b c | awk '{print ($1 == prev) ? "same" : "diff"; prev=$1}'; cat a b c
## cpio -i hard links listing
printf 'a\n' > a; ln a b; ln a c; touch -d '2001-02-03 04:05:06' a; printf 'a\nb\nc\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; bb cpio -itv < t.cpio
## cpio -i zero size hard links created last
printf 'a\n' > a; ln a b; printf 'a\nb\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm a b; bb cpio -iv < t.cpio 2>&1; ls -i a b | awk '{print ($1 == prev) ? "same" : "diff"; prev=$1}'
## cpio -i hard link members selected partially
printf 'a\n' > a; ln a b; ln a c; printf 'a\nb\nc\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm a b c; bb cpio -i b < t.cpio; echo "rc=$?"; ls
## cpio -i fifo and device files
mkfifo ff; printf 'ff\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm ff; bb cpio -i < t.cpio; stat -c '%F' ff
## cpio -i crc format
printf 'hello\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H crc --reproducible 2>/dev/null > t.cpio; bb cpio -itv < t.cpio; bb cpio -i < t.cpio; cat a
## cpio -i odc format is refused
printf 'hello\n' > a; printf 'a\n' | command cpio -o -H odc --reproducible 2>/dev/null > t.cpio; bb cpio -it < t.cpio; echo "rc=$?"
## cpio -i bin format is refused
printf 'hello\n' > a; printf 'a\n' | command cpio -o -H bin --reproducible 2>/dev/null > t.cpio; bb cpio -it < t.cpio; echo "rc=$?"
## cpio -i garbage
head -c 300 /dev/zero | tr '\0' 'x' > t.cpio; bb cpio -it < t.cpio; echo "rc=$?"
## cpio -i short header
printf '07070100000000' > t.cpio; bb cpio -it < t.cpio; echo "rc=$?"
## cpio -i empty input
: > t.cpio; bb cpio -it < t.cpio; echo "rc=$?"
## cpio -i damaged header
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; printf 'G' | dd of=t.cpio bs=1 seek=10 conv=notrunc 2>/dev/null; bb cpio -it < t.cpio; echo "rc=$?"
## cpio -i header with spaces in a field
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; printf ' ' | dd of=t.cpio bs=1 seek=6 conv=notrunc 2>/dev/null; bb cpio -it < t.cpio; echo "rc=$?"
## cpio -i header with a sign in a field
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; printf '+' | dd of=t.cpio bs=1 seek=6 conv=notrunc 2>/dev/null; bb cpio -it < t.cpio; echo "rc=$?"
## cpio -i header with a 0x prefix
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; printf '0x' | dd of=t.cpio bs=1 seek=6 conv=notrunc 2>/dev/null; bb cpio -it < t.cpio; echo "rc=$?"
## cpio -i truncated in the data
seq 1 1000 > a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; head -c 500 t.cpio > u.cpio; bb cpio -it < u.cpio; echo "rc=$?"; bb cpio -i < u.cpio; echo "rc=$?"
## cpio -i truncated in the name
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; head -c 111 t.cpio > u.cpio; bb cpio -it < u.cpio; echo "rc=$?"
## cpio -i trailing garbage after the trailer
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; printf 'garbage' >> t.cpio; bb cpio -it < t.cpio; echo "rc=$?"
## cpio -i without trailer
printf 'a\n' > a; printf 'a\n' | bb cpio -o -H newc --renumber-inodes > full.cpio; head -c 116 full.cpio > t.cpio; bb cpio -t < t.cpio; echo "rc=$?"
## cpio -i leading slash is removed
mkdir d; printf 'a\n' > d/a; printf '/abs/x\n' > /dev/null; python3 - <<'PY'
def hdr(name, data, mode=0o100644, nlink=1):
    n = name.encode() + b'\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (1, mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
    h += n
    h += b'\0' * ((-len(h)) & 3)
    h += data + b'\0' * ((-len(data)) & 3)
    return h
open('t.cpio', 'wb').write(hdr('///abs/x', b'hi\n') + hdr('../up', b'u\n') + hdr('TRAILER!!!', b''))
PY
bb cpio -t < t.cpio; echo "rc=$?"
## cpio -i path traversal members
python3 - <<'PY'
def hdr(name, data, mode=0o100644, nlink=1):
    n = name.encode() + b'\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (1, mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
    h += n
    h += b'\0' * ((-len(h)) & 3)
    h += data + b'\0' * ((-len(data)) & 3)
    return h
open('t.cpio', 'wb').write(hdr('a/../../up', b'u\n') + hdr('ok/x', b'hi\n') + hdr('TRAILER!!!', b''))
PY
mkdir out; cd out; bb cpio -idv < ../t.cpio 2>&1; echo "rc=$?"; cd ..; find . -type f | sort
## cpio -i symlink with a long target
python3 - <<'PY'
def hdr(name, data, mode=0o100644, nlink=1):
    n = name.encode() + b'\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (1, mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
    h += n
    h += b'\0' * ((-len(h)) & 3)
    h += data + b'\0' * ((-len(data)) & 3)
    return h
open('t.cpio', 'wb').write(hdr('l', b'a' * 100, 0o120777) + hdr('TRAILER!!!', b''))
PY
bb cpio -i < t.cpio; ls -l l | awk '{print length($NF)}'
## cpio -i name with namesize bigger than the real name
python3 - <<'PY'
n = b'abc\0\0\0\0\0'
h = b'070701' + b''.join(b'%08X' % v for v in (1, 0o100644, 0, 0, 1, 1000000000, 3, 0, 0, 0, 0, len(n), 0))
h += n + b'\0' * ((-(110 + len(n))) & 3) + b'hi\n\0'
t = b'TRAILER!!!\0'
h2 = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
h2 += b'\0' * ((-len(h2)) & 3)
open('t.cpio', 'wb').write(h + h2)
PY
bb cpio -itv < t.cpio; bb cpio -i < t.cpio; ls
## cpio -R on extract (non root only the mode)
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm a; bb cpio -i -R 0 < t.cpio 2>&1; echo "rc=$?"; ls
## cpio -tv with -R shows the owner
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; bb cpio -tv -R 1234:5678 < t.cpio
## cpio -tv with -R group only
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; bb cpio -tv --owner :5678 < t.cpio
## cpio -tv with -R user: (empty group)
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; bb cpio -tv -R 1:  < t.cpio
## cpio -i --to-stdout
mkdir d; printf 'hello\n' > d/a; printf 'world\n' > d/b; printf 'd/a\nd/b\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; bb cpio -i --to-stdout < t.cpio; echo "rc=$?"
## cpio -iv --to-stdout lists on stderr
mkdir d; printf 'hello\n' > d/a; printf 'd/a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; bb cpio -iv --to-stdout < t.cpio 2>err; echo "rc=$?"; cat err
## cpio -p copies
mkdir src dst; printf 'hello\n' > src/a; mkdir src/s; printf 'x\n' > src/s/b; touch -d '2001-02-03 04:05:06' src/a src/s src/s/b; (cd src; printf 'a\ns\ns/b\n' | bb cpio -p ../dst 2>&1); echo "rc=$?"; find dst | sort; cat dst/a
## cpio -pd creates the destination
mkdir src; printf 'hello\n' > src/a; (cd src; printf 'a\n' | bb cpio -pd ../newdst/deep 2>&1); echo "rc=$?"; find newdst | sort
## cpio -p without the destination
printf 'a\n' > a; printf 'a\n' | bb cpio -p 2>&1 | head -3; echo "rc=$?"
## cpio -p missing destination
printf 'a\n' > a; printf 'a\n' | bb cpio -p nodst 2>&1; echo "rc=$?"
## cpio -pm preserves mtimes
mkdir src dst; printf 'hello\n' > src/a; touch -d '2001-02-03 04:05:06' src/a; (cd src; printf 'a\n' | bb cpio -pm ../dst 2>/dev/null); stat -c '%Y' dst/a
## cpio -pv verbose
mkdir src dst; printf 'hello\n' > src/a; (cd src; printf 'a\n' | bb cpio -pv ../dst 2>&1)
## cpio -p --pass-through --quiet
mkdir src dst; printf 'hello\n' > src/a; (cd src; printf 'a\n' | bb cpio --pass-through --quiet ../dst 2>&1); ls dst
## cpio -p hard links
mkdir src dst; printf 'hello\n' > src/a; ln src/a src/b; (cd src; printf 'a\nb\n' | bb cpio -p ../dst 2>/dev/null); ls -i dst/a dst/b | awk '{print ($1 == prev) ? "same" : "diff"; prev=$1}'
## cpio -p symlinks
mkdir src dst; printf 'hello\n' > src/a; ln -s a src/l; (cd src; printf 'a\nl\n' | bb cpio -p ../dst 2>/dev/null); ls -l dst | awk '{print $9, $10, $11}'
## cpio -pL dereferences
mkdir src dst; printf 'hello\n' > src/a; ln -s a src/l; (cd src; printf 'l\n' | bb cpio -pL ../dst 2>/dev/null); ls -l dst | awk '{print $1, $9, $10, $11}'
## cpio -p -F reads names from a file
mkdir src dst; printf 'hello\n' > src/a; printf 'a\n' > src/list; (cd src; bb cpio -p -F list ../dst 2>/dev/null); ls dst
## cpio -p -0
mkdir src dst; printf 'hello\n' > src/a; printf 'b\n' > src/b; (cd src; printf 'a\0b\0' | bb cpio -p0 ../dst 2>/dev/null); ls dst
## cpio -p a missing source
mkdir src dst; printf 'hello\n' > src/a; (cd src; printf 'a\nnofile\n' | bb cpio -p ../dst 2>&1); echo "rc=$?"; ls dst
## cpio -p -R
mkdir src dst; printf 'hello\n' > src/a; (cd src; printf 'a\n' | bb cpio -p -R $(id -u):$(id -g) ../dst 2>/dev/null); ls dst
## cpio -p selected members
mkdir src dst; printf 'hello\n' > src/a; printf 'b\n' > src/b; (cd src; printf 'a\nb\n' | bb cpio -p ../dst b 2>/dev/null); ls dst
## cpio -p absolute destination
mkdir src dst; printf 'hello\n' > src/a; (cd src; printf 'a\n' | bb cpio -p "$OLDPWD/dst" 2>/dev/null); ls dst
## cpio -p with absolute source names
mkdir dst; printf 'hello\n' > a; printf '%s/a\n' "$PWD" | bb cpio -pd dst 2>&1 | sed "s|$PWD|PWD|"; find dst -type f | sed 's|^dst/||; s|[^/]*$||' | sed "s|$(echo ${PWD#/} | tr / .)||" | wc -l; rm -rf dst
## cpio -p blocks count with directories
mkdir src dst; mkdir src/s; touch src/s/x; (cd src; printf 's\ns/x\n' | bb cpio -p ../dst 2>&1)
## cpio -o -H newc -v
printf 'a\n' > a; printf 'a\n' | bb cpio -ov -H newc --renumber-inodes --ignore-devno 2>&1 >/dev/null | head
## cpio unknown option
bb cpio --nonexistent 2>&1 | head -3
## cpio no action
bb cpio < /dev/null 2>&1 | head -3; echo "rc=$?"
## cpio -H with extract
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; bb cpio -it -H newc < t.cpio
## cpio abbreviated long options
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; bb cpio --li < t.cpio; bb cpio --ver --li < t.cpio
## cpio -F twice
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; cp t.cpio u.cpio; bb cpio -t -F nofile -F t.cpio
## cpio 4GB check can not be produced cheaply; sparse file
truncate -s 5G big; touch -d '2001-02-03 04:05:06' big; printf 'big\n' | bb cpio -o -H newc --renumber-inodes --ignore-devno 2>&1 | head -c 200; echo "rc=$?"
## cpio -o a file that shrinks cannot be tested; a directory as a regular file name
mkdir d; touch -d '2001-02-03 04:05:06' d; printf 'd\n' | bb cpio -o -H newc --renumber-inodes --ignore-devno | od -An -c | head -8
## cpio -o a socket
python3 -c "import socket; s=socket.socket(socket.AF_UNIX); s.bind('sock')"; touch -d '2001-02-03 04:05:06' sock; printf 'sock\n' | bb cpio -o -H newc --renumber-inodes --ignore-devno | od -An -c | head -8
## cpio -i extracts files owned by the cpio uid as non root
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm a; bb cpio -i < t.cpio; stat -c '%u:%g' a | awk -F: -v u=$(id -u) -v g=$(id -g) '{print ($1 == u && $2 == g) ? "me" : "other"}'
## cpio -i as root restores owner [root]
printf 'a\n' > a; chown 1234:5678 a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm a; bb cpio -i < t.cpio; stat -c '%u:%g' a
## cpio -i as root with -R [root]
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm a; bb cpio -i -R 99:98 < t.cpio; stat -c '%u:%g' a
## cpio -i setuid bits [root]
printf 'a\n' > a; chmod 4755 a; printf 'a\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm a; bb cpio -i < t.cpio; stat -c '%a' a
## cpio -i device nodes [root]
mknod c1 c 1 3; printf 'c1\n' | command cpio -o -H newc --reproducible 2>/dev/null > t.cpio; rm c1; bb cpio -i < t.cpio; stat -c '%F %t %T' c1
## cpio -o device nodes [root]
mknod c1 c 1 3; touch -d '2001-02-03 04:05:06' c1; printf 'c1\n' | bb cpio -o -H newc --renumber-inodes --ignore-devno | md5sum
