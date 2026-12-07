## tar create and list
mkdir d; printf 'hello\n' > d/a; printf 'world\n' > d/b; touch -d '2001-02-03 04:05:06' d d/a d/b; bb tar cf t.tar d; echo "rc=$?"; bb tar tf t.tar; md5sum t.tar
## tar -cv lists as it goes
mkdir -p d/e; printf 'x\n' > d/e/f; touch -d '2001-02-03 04:05:06' d d/e d/e/f; bb tar cvf t.tar d; md5sum t.tar
## tar -tv long listing
mkdir d; printf 'hello\n' > d/a; ln -s a d/l; chmod 640 d/a; touch -d '2001-02-03 04:05:06' d d/a; touch -h -d '2001-02-03 04:05:06' d/l; bb tar cf t.tar d; bb tar tvf t.tar
## tar -tvv same as -tv
mkdir d; printf 'hello\n' > d/a; touch -d '2001-02-03 04:05:06' d d/a; bb tar cf t.tar d; bb tar tvvf t.tar
## tar extract
mkdir d; printf 'hello\n' > d/a; bb tar cf t.tar d; rm -r d; bb tar xf t.tar; echo "rc=$?"; ls -R; cat d/a
## tar extract verbose
mkdir d; printf 'hello\n' > d/a; bb tar cf t.tar d; rm -r d; bb tar xvf t.tar; echo "rc=$?"
## tar extract very verbose
mkdir d; printf 'hello\n' > d/a; touch -d '2001-02-03 04:05:06' d d/a; bb tar cf t.tar d; rm -r d; bb tar xvvf t.tar
## tar old style options
mkdir d; printf 'hello\n' > d/a; bb tar cf t.tar d; rm -r d; bb tar xvf t.tar; bb tar tf t.tar
## tar old style options with f in the middle
mkdir d; printf 'hello\n' > d/a; bb tar cvfz t.tgz d; bb tar tzf t.tgz; bb tar xvfz t.tgz 2>&1; echo "rc=$?"
## tar extract keeps mode and mtime
mkdir d; printf 'hello\n' > d/a; chmod 640 d/a; touch -d '2001-02-03 04:05:06' d/a; bb tar cf t.tar d; rm -r d; bb tar xf t.tar; stat -c '%a %Y' d/a
## tar extract overwrites existing files
mkdir d; printf 'new\n' > d/a; bb tar cf t.tar d; printf 'old\n' > d/a; bb tar xf t.tar; cat d/a
## tar -k keeps existing files
mkdir d; printf 'new\n' > d/a; bb tar cf t.tar d; printf 'old\n' > d/a; bb tar xkf t.tar; echo "rc=$?"; cat d/a
## tar --overwrite
mkdir d; printf 'new\n' > d/a; bb tar cf t.tar d; printf 'old\n' > d/a; bb tar --overwrite -xf t.tar; echo "rc=$?"; cat d/a
## tar -m does not restore times
mkdir d; printf 'x\n' > d/a; touch -d '2001-02-03 04:05:06' d/a; bb tar cf t.tar d; rm -r d; bb tar xmf t.tar; stat -c '%Y' d/a | awk '{print ($1 > 1000000000 && $1 != 981173106) ? "now" : "old"}'
## tar --touch
mkdir d; printf 'x\n' > d/a; touch -d '2001-02-03 04:05:06' d/a; bb tar cf t.tar d; rm -r d; bb tar --touch -xf t.tar; stat -c '%Y' d/a | awk '{print ($1 > 1000000000 && $1 != 981173106) ? "now" : "old"}'
## tar extract selected files
mkdir d; printf 'a\n' > d/a; printf 'b\n' > d/b; bb tar cf t.tar d; rm -r d; bb tar xf t.tar d/b; ls -R; echo "rc=$?"
## tar extract missing member
mkdir d; printf 'a\n' > d/a; bb tar cf t.tar d; rm -r d; bb tar xf t.tar d/nope; echo "rc=$?"
## tar list selected members
mkdir d; printf 'a\n' > d/a; printf 'b\n' > d/b; bb tar cf t.tar d; bb tar tf t.tar d/a; bb tar tf t.tar d/c; echo "rc=$?"
## tar list with wildcard
mkdir d; printf 'a\n' > d/a.txt; printf 'b\n' > d/b.c; bb tar cf t.tar d; bb tar tf t.tar 'd/*.txt'
## tar -C extracts elsewhere
mkdir d out; printf 'a\n' > d/a; bb tar cf t.tar d; bb tar xf t.tar -C out; echo "rc=$?"; ls -R out
## tar -C on create
mkdir d; printf 'a\n' > d/a; bb tar cf t.tar -C d a; bb tar tf t.tar
## tar -C missing directory
mkdir d; printf 'a\n' > d/a; bb tar cf t.tar d; bb tar xf t.tar -C nodir; echo "rc=$?"
## tar --directory long option
mkdir d out; printf 'a\n' > d/a; bb tar cf t.tar d; bb tar -x --directory out -f t.tar; ls -R out
## tar -O to stdout
mkdir d; printf 'a\n' > d/a; printf 'b\n' > d/b; bb tar cf t.tar d; bb tar xOf t.tar; echo "rc=$?"
## tar -xvO lists to stderr
mkdir d; printf 'a\n' > d/a; bb tar cf t.tar d; bb tar xvOf t.tar 2>err; echo "rc=$?"; cat err
## tar -tO
mkdir d; printf 'a\n' > d/a; bb tar cf t.tar d; bb tar tOf t.tar 2>err; echo "rc=$?"; cat err
## tar from stdin
mkdir d; printf 'a\n' > d/a; bb tar cf t.tar d; rm -r d; cat t.tar | bb tar x; ls -R
## tar to stdout
mkdir d; printf 'a\n' > d/a; touch -d '2001-02-03 04:05:06' d d/a; bb tar c d | md5sum
## tar -f - explicit
mkdir d; printf 'a\n' > d/a; touch -d '2001-02-03 04:05:06' d d/a; bb tar cf - d | bb tar tf -
## tar -cv to stdout puts the listing on stderr
mkdir d; printf 'a\n' > d/a; bb tar cvf - d 2>err | wc -c; cat err
## tar empty archive error
mkdir d; bb tar cf t.tar; echo "rc=$?"
## tar demands an action
bb tar f x.tar; echo "rc=$?"
## tar demands only one action
bb tar -tx -f x.tar; echo "rc=$?"
## tar -c and -t
bb tar -ct; echo "rc=$?"
## tar missing archive
bb tar xf nofile.tar; echo "rc=$?"
## tar missing file to archive
bb tar cf t.tar nofile; echo "rc=$?"; ls
## tar missing file among others
printf 'a\n' > a; bb tar cf t.tar nofile a; echo "rc=$?"; bb tar tf t.tar
## tar the archive itself is skipped
printf 'a\n' > a; bb tar cf t.tar a t.tar; echo "rc=$?"; bb tar tf t.tar
## tar -h dereferences symlinks
printf 'a\n' > a; ln -s a l; touch -d '2001-02-03 04:05:06' a; bb tar chf t.tar l; bb tar tvf t.tar
## tar symlinks are stored as links
printf 'a\n' > a; ln -s a l; touch -h -d '2001-02-03 04:05:06' l; bb tar cf t.tar l; bb tar tvf t.tar
## tar --dereference
printf 'a\n' > a; ln -s a l; bb tar --dereference -cf t.tar l; bb tar tvf t.tar | awk '{print $1, $3}'
## tar hard links
printf 'a\n' > a; ln a b; ln a c; touch -d '2001-02-03 04:05:06' a; bb tar cf t.tar a b c; bb tar tvf t.tar; md5sum t.tar
## tar extract hard links
printf 'a\n' > a; ln a b; bb tar cf t.tar a b; rm a b; bb tar xf t.tar; ls -i a b | awk '{print ($1 == prev) ? "same" : "diff"; prev=$1}'
## tar hard link to a file outside the extraction
printf 'a\n' > a; ln a b; bb tar cf t.tar b a; rm a b; bb tar xf t.tar; echo "rc=$?"; cat a b
## tar --no-recursion
mkdir d; printf 'a\n' > d/a; bb tar --no-recursion -cf t.tar d; bb tar tf t.tar
## tar fifo and device-free special files
mkfifo ff; touch -d '2001-02-03 04:05:06' ff; bb tar cf t.tar ff; bb tar tvf t.tar; rm ff; bb tar xf t.tar; stat -c '%F' ff
## tar socket is ignored
python3 -c "import socket; s=socket.socket(socket.AF_UNIX); s.bind('sock')"; bb tar cf t.tar sock; echo "rc=$?"; bb tar tf t.tar
## tar long names use GNU extensions
d=$(python3 -c "print('/'.join(['abcdefghij']*12))"); mkdir -p $d; printf 'x\n' > $d/file; touch -d '2001-02-03 04:05:06' $(echo $d | cut -d/ -f1); bb tar cf t.tar abcdefghij; bb tar tf t.tar | tail -2; md5sum t.tar; rm -r abcdefghij; bb tar xf t.tar; find . -name file | wc -l
## tar long link names
d=$(python3 -c "print('/'.join(['abcdefghij']*12))"); mkdir -p $d; ln -s $d/file l; touch -h -d '2001-02-03 04:05:06' l; bb tar cf t.tar l; bb tar tvf t.tar | cut -c40-; md5sum t.tar
## tar long hard link names
d=$(python3 -c "print('/'.join(['abcdefghij']*12))"); mkdir -p $d; printf 'x\n' > $d/file; ln $d/file h; touch -d '2001-02-03 04:05:06' $d/file; bb tar cf t.tar $d/file h; bb tar tvf t.tar | cut -c40-; md5sum t.tar
## tar exactly 100 byte name
n=$(python3 -c "print('a'*100)"); printf 'x\n' > $n; touch -d '2001-02-03 04:05:06' $n; bb tar cf t.tar $n; md5sum t.tar; bb tar tf t.tar | wc -c
## tar directory with a 100 byte name
n=$(python3 -c "print('a'*99)"); mkdir $n; touch -d '2001-02-03 04:05:06' $n; bb tar cf t.tar $n; md5sum t.tar; bb tar tf t.tar | wc -c
## tar a file bigger than 8 GiB sparse is stored with the size in base 256
truncate -s 9G big; touch -d '2001-02-03 04:05:06' big; bb tar cf - big | head -c 512 | od -An -c | sed -n 8,9p
## tar GNU tar archive
mkdir d; printf 'hello\n' > d/a; ln -s a d/l; command tar --format=gnu --mtime=@0 --owner=root --group=root -cf g.tar d; rm -r d; bb tar xvf g.tar; ls -lR d | awk '{print $1,$NF}'
## tar pax archive
mkdir d; printf 'hello\n' > d/a; command tar --format=pax --mtime=@0 -cf p.tar d; rm -r d; bb tar xvf p.tar; ls -R; rm p.tar
## tar pax long names
n=$(python3 -c "print('x'*150)"); printf 'hello\n' > $n; command tar --format=pax -cf p.tar $n; rm $n; bb tar tf p.tar | wc -c; bb tar xf p.tar; ls | wc -l; rm p.tar
## tar posix ustar archive with a prefix
d=$(python3 -c "print('/'.join(['abcdefghij']*8))"); mkdir -p $d; printf 'x\n' > $d/file; command tar --format=ustar --mtime=@0 -cf u.tar abcdefghij; rm -r abcdefghij; bb tar tf u.tar | tail -1; bb tar xf u.tar; find . -name file | wc -l
## tar v7 archive
mkdir d; printf 'hello\n' > d/a; command tar --format=v7 --mtime=@0 -cf v.tar d; bb tar tvf v.tar
## tar gnu sparse is skipped with a warning
python3 -c "
f=open('sp','wb'); f.seek(1000000); f.write(b'x'); f.close()"; command tar --sparse --mtime=@0 -cf s.tar sp 2>/dev/null; bb tar tf s.tar; echo "rc=$?"
## tar bad checksum
mkdir d; printf 'a\n' > d/a; touch -d '2001-02-03 04:05:06' d d/a; bb tar cf t.tar d; printf 'Z' | dd of=t.tar bs=1 seek=10 conv=notrunc 2>/dev/null; bb tar tf t.tar; echo "rc=$?"
## tar bad magic
python3 -c "import random,sys; random.seed(4); sys.stdout.buffer.write(bytes(random.choice(b'abcdefgh') for _ in range(2048)))" > t.tar; bb tar tf t.tar; echo "rc=$?"
## tar truncated archive
mkdir d; seq 1 1000 > d/a; bb tar cf t.tar d; head -c 700 t.tar > u.tar; bb tar tf u.tar; echo "rc=$?"; bb tar xf u.tar; echo "rc=$?"
## tar truncated in the data
seq 1 1000 > a; bb tar cf t.tar a; head -c 1000 t.tar > u.tar; bb tar xf u.tar; echo "rc=$?"
## tar empty input
: > t.tar; bb tar tf t.tar; echo "rc=$?"
## tar two zero blocks
head -c 1024 /dev/zero > t.tar; bb tar tf t.tar; echo "rc=$?"
## tar one zero block
head -c 512 /dev/zero > t.tar; bb tar tf t.tar; echo "rc=$?"
## tar trailing garbage after the end blocks
mkdir d; printf 'a\n' > d/a; bb tar cf t.tar d; printf 'garbage' >> t.tar; bb tar tf t.tar; echo "rc=$?"
## tar leading slash is stripped on create
printf 'a\n' > a; bb tar cf t.tar "$PWD/a" 2>err; echo "rc=$?"; sed "s|$PWD|PWD|" err; bb tar tf t.tar | sed "s|${PWD#/}|PWD|"; rm t.tar
## tar dot-dot is stripped on create
mkdir d; printf 'a\n' > a; cd d; bb tar cf ../t.tar ../a 2>err; echo "rc=$?"; cat err; bb tar tf ../t.tar
## tar strips leading slash and dot-dot on extract
mkdir d; printf 'a\n' > d/a; python3 - <<'PY'
import tarfile, io
t = tarfile.open('e.tar', 'w')
for n in ['/abs/file', '../up/file', 'ok/../../x', 'a/b/../c']:
    i = tarfile.TarInfo(n); i.size = 2; t.addfile(i, io.BytesIO(b'x\n'))
t.close()
PY
bb tar xvf e.tar 2>&1; find . -type f | sort
## tar symlink to an absolute target is created at the end
python3 - <<'PY'
import tarfile, io
t = tarfile.open('e.tar', 'w')
i = tarfile.TarInfo('l'); i.type = tarfile.SYMTYPE; i.linkname = '/tmp/x'; t.addfile(i)
i = tarfile.TarInfo('m'); i.type = tarfile.SYMTYPE; i.linkname = 'ok'; t.addfile(i)
i = tarfile.TarInfo('n'); i.type = tarfile.SYMTYPE; i.linkname = '../up'; t.addfile(i)
t.close()
PY
bb tar xf e.tar; ls -l | awk '{print $9, $10, $11}'
## tar extract does not follow a symlink made earlier
mkdir out; python3 - <<'PY'
import tarfile, io
t = tarfile.open('e.tar', 'w')
i = tarfile.TarInfo('s'); i.type = tarfile.SYMTYPE; i.linkname = '/tmp'; t.addfile(i)
i = tarfile.TarInfo('s/bb_evil'); i.size = 2; t.addfile(i, io.BytesIO(b'x\n'))
t.close()
PY
bb tar xf e.tar -C out; echo "rc=$?"; ls out; ls /tmp/bb_evil 2>&1 | sed 's/.*No such.*/gone/'
## tar --strip-components
mkdir -p d/e; printf 'a\n' > d/e/f; bb tar cf t.tar d; rm -r d; mkdir out; bb tar xf t.tar --strip-components 1 -C out; ls -R out
## tar --strip-components too many
mkdir -p d/e; printf 'a\n' > d/e/f; bb tar cf t.tar d; rm -r d; mkdir out; bb tar xvf t.tar --strip-components=2 -C out; ls -R out
## tar --strip-components with hard link
mkdir d; printf 'a\n' > d/f; ln d/f d/g; bb tar cf t.tar d; rm -r d; mkdir out; bb tar xf t.tar --strip-components=1 -C out; ls -i out | awk '{print $1}' | sort -u | wc -l
## tar --strip-components bad number
bb tar xf t.tar --strip-components=x; echo "rc=$?"
## tar -X exclude file
mkdir d; printf 'a\n' > d/a; printf 'b\n' > d/b; printf 'd/b\n' > ex; bb tar cXf ex t.tar d; bb tar tf t.tar
## tar -X with multiple files
mkdir d; printf 'a\n' > d/a; printf 'b\n' > d/b; printf 'c\n' > d/c; printf 'd/b\n' > ex1; printf 'd/c\n' > ex2; bb tar cf t.tar -X ex1 -X ex2 d; bb tar tf t.tar
## tar --exclude
mkdir d; printf 'a\n' > d/a; printf 'b\n' > d/b; bb tar cf t.tar --exclude d/a d; bb tar tf t.tar
## tar --exclude pattern
mkdir d; printf 'a\n' > d/a.o; printf 'b\n' > d/b.c; bb tar cf t.tar --exclude '*.o' d; bb tar tf t.tar
## tar --exclude on extract
mkdir d; printf 'a\n' > d/a; printf 'b\n' > d/b; bb tar cf t.tar d; rm -r d; bb tar xf t.tar --exclude d/a; ls -R
## tar -T files list
printf 'a\n' > a; printf 'b\n' > b; printf 'a\nb\n' > list; bb tar cf t.tar -T list; bb tar tf t.tar
## tar -T with several files lists the last first
printf 'a\n' > a; printf 'b\n' > b; printf 'a\n' > l1; printf 'b\n' > l2; bb tar cf t.tar -T l1 -T l2; bb tar tf t.tar
## tar -T from stdin
printf 'a\n' > a; printf 'a\n' | bb tar cf t.tar -T -; bb tar tf t.tar
## tar -T trailing slash
mkdir d; printf 'a\n' > d/a; printf 'd/\n' > list; bb tar cf t.tar -T list; bb tar tf t.tar
## tar -T missing list file
bb tar cf t.tar -T nolist; echo "rc=$?"
## tar trailing slash in file argument
mkdir d; printf 'a\n' > d/a; bb tar cf t.tar d/; bb tar tf t.tar
## tar extract by directory name
mkdir -p d/e; printf 'a\n' > d/e/f; bb tar cf t.tar d; rm -r d; bb tar xf t.tar d/e; find . | sort
## tar -z create and list
printf 'hello\n' > a; bb tar czf t.tgz a; echo "rc=$?"; bb tar tzf t.tgz; command gzip -dc t.tgz | md5sum
## tar -z autodetect on list and extract
printf 'hello\n' > a; command tar czf t.tgz a; bb tar tf t.tgz; rm a; bb tar xf t.tgz; cat a
## tar -j
printf 'hello\n' > a; bb tar cjf t.tbz a; echo "rc=$?"; bb tar tjf t.tbz; bb tar tf t.tbz; command bzip2 -dc t.tbz | md5sum
## tar -J
printf 'hello\n' > a; command tar cJf t.txz a; bb tar tJf t.txz; bb tar tf t.txz
## tar --xz and --gzip --bzip2 long options
printf 'hello\n' > a; command tar czf t.tgz a; command tar cjf t.tbz a; command tar cJf t.txz a; bb tar --gzip -tf t.tgz; bb tar --bzip2 -tf t.tbz; bb tar --xz -tf t.txz
## tar --lzma
printf 'hello\n' > a; command tar --lzma -cf t.tlz a; bb tar --lzma -tf t.tlz; bb tar -tf t.tlz
## tar -a by extension
printf 'hello\n' > a; bb tar caf t.tar.gz a; command gzip -dc t.tar.gz | command tar tf -; bb tar caf t.tar.bz2 a; command bzip2 -dc t.tar.bz2 | command tar tf -
## tar -a with xz and lzma
printf 'hello\n' > a; bb tar caf t.tar.xz a; echo "rc=$?"; command xz -dc t.tar.xz | command tar tf -
## tar stdin gzip autodetect
printf 'hello\n' > a; command tar czf t.tgz a; cat t.tgz | bb tar t; cat t.tgz | bb tar tz
## tar -z on a non gzip file
printf 'hello\n' > a; command tar cf t.tar a; bb tar tzf t.tar; echo "rc=$?"
## tar gzip level of cz
seq 1 10000 > a; bb tar czf t.tgz a; command gzip -dc t.tgz | command tar tvf - | awk '{print $3}'
## tar tgz with a truncated stream
seq 1 100000 > a; command tar czf t.tgz a; head -c 20000 t.tgz > u.tgz; bb tar tzf u.tgz; echo "rc=$?"
## tar .lzma by name
printf 'hello\n' > a; command tar --lzma -cf t.tar.lzma a; bb tar tf t.tar.lzma
## tar with a compressed tar inside a pipe and file args
mkdir d; printf 'a\n' > d/a; printf 'b\n' > d/b; command tar czf t.tgz d; bb tar xzf t.tgz d/a; find . -type f | sort
## tar --to-command
mkdir d; printf 'abc\n' > d/a; printf 'defg\n' > d/b; bb tar cf t.tar d; bb tar xf t.tar --to-command 'echo "$TAR_FILENAME $TAR_SIZE $TAR_MODE $TAR_FILETYPE"; cat'
## tar --to-command env
mkdir d; printf 'abc\n' > d/a; bb tar cf t.tar d; bb tar xf t.tar --to-command 'echo "$TAR_REALNAME $TAR_UNAME $TAR_GNAME" | sed "s/$(id -un)/U/;s/$(id -gn)/G/"'
## tar --to-command failure status
printf 'abc\n' > a; bb tar cf t.tar a; bb tar xf t.tar --to-command 'exit 3'; echo "rc=$?"
## tar --to-command killed by signal
printf 'abc\n' > a; bb tar cf t.tar a; bb tar xf t.tar --to-command 'kill -9 $$'; echo "rc=$?"
## tar --to-command without reading
seq 1 100000 > a; bb tar cf t.tar a; bb tar xf t.tar --to-command 'true'; echo "rc=$?"
## tar --numeric-owner
printf 'a\n' > a; bb tar cf t.tar a; bb tar --numeric-owner -xf t.tar; echo "rc=$?"
## tar -o and -p accepted
printf 'a\n' > a; bb tar cf t.tar a; rm a; bb tar xopf t.tar; echo "rc=$?"; ls
## tar --no-same-owner --same-permissions --no-same-permissions
printf 'a\n' > a; bb tar cf t.tar a; rm a; bb tar --no-same-owner --same-permissions --no-same-permissions -xf t.tar; echo "rc=$?"; ls
## tar long options for all the short ones
mkdir d; printf 'a\n' > d/a; bb tar --create --verbose --file t.tar d; bb tar --list --file t.tar; bb tar --extract --keep-old --to-stdout --file t.tar
## tar --file= and --directory=
mkdir d out; printf 'a\n' > d/a; bb tar --create --file=t.tar d; bb tar --extract --file=t.tar --directory=out; ls -R out
## tar abbreviated long options
mkdir d; printf 'a\n' > d/a; bb tar --crea --file t.tar d; bb tar --lis --fi t.tar
## tar unknown option
bb tar --nonexistent; echo "rc=$?"
## tar -Z is not supported
bb tar tZf x; echo "rc=$?"
## tar no arguments
bb tar; echo "rc=$?"
## tar --version
bb tar --version
## tar extract into a read-only file
printf 'new\n' > a; bb tar cf t.tar a; printf 'old\n' > a; chmod 444 a; bb tar xf t.tar; echo "rc=$?"; cat a
## tar extract over a directory
mkdir d; printf 'x\n' > a; bb tar cf t.tar a; rm a; mkdir a; bb tar xf t.tar; echo "rc=$?"; ls -d a
## tar extract file where a file is the parent
mkdir d; printf 'x\n' > d/a; bb tar cf t.tar d; rm -r d; printf 'f\n' > d; bb tar xf t.tar; echo "rc=$?"
## tar extract creates leading directories
mkdir -p d/e; printf 'x\n' > d/e/f; bb tar cf t.tar d/e/f; rm -r d; bb tar xf t.tar; find . | sort
## tar extract directory modes
mkdir d; chmod 700 d; printf 'x\n' > d/a; bb tar cf t.tar d; rm -r d; bb tar xf t.tar; stat -c '%a' d
## tar create with unreadable file
printf 'a\n' > a; printf 'b\n' > b; chmod 000 b; bb tar cf t.tar a b; echo "rc=$?"; bb tar tf t.tar; chmod 644 b
## tar create with unreadable directory
mkdir d; printf 'a\n' > d/a; chmod 000 d; bb tar cf t.tar d; echo "rc=$?"; bb tar tf t.tar; chmod 755 d
## tar write error
printf 'a\n' > a; bb tar cf /dev/full a; echo "rc=$?"
## tar archive to a nonexistent directory
printf 'a\n' > a; bb tar cf nodir/t.tar a; echo "rc=$?"
## tar a file with a newline in its name is listed with a question mark
printf 'a\n' > 'a
b'; touch -d '2001-02-03 04:05:06' 'a
b'; bb tar cf t.tar 'a
b'; bb tar tf t.tar; bb tar tvf t.tar | cut -c40-
## tar utf-8 names
printf 'a\n' > 'caf'$'\xc3\xa9'; bb tar cf t.tar caf*; bb tar tf t.tar | od -An -c | head -2
## tar invalid utf-8 name is printed with a question mark
printf 'a\n' > $'x\xffy'; bb tar cf t.tar x*; bb tar tf t.tar
## tar uid and gid larger than the octal field
printf 'a\n' > a; touch -d '2001-02-03 04:05:06' a; python3 - <<'PY'
import tarfile
t = tarfile.open('b.tar', 'w', format=tarfile.GNU_FORMAT)
i = t.gettarinfo('a'); i.uid = 3000000; i.gid = 3000000; i.uname = ''; i.gname = ''
t.addfile(i, open('a', 'rb')); t.close()
PY
bb tar tvf b.tar
## tar base 256 size
python3 - <<'PY'
import tarfile, io
t = tarfile.open('b.tar', 'w', format=tarfile.GNU_FORMAT)
i = tarfile.TarInfo('big'); i.size = 3; i.mtime = 0
t.addfile(i, io.BytesIO(b'abc')); t.close()
d = bytearray(open('b.tar', 'rb').read())
d[124:136] = b'\x80\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x03'
# fix the checksum
d[148:156] = b'        '
s = sum(d[0:512]); d[148:156] = b'%06o\x00 ' % s
open('b.tar', 'wb').write(bytes(d))
PY
bb tar xvf b.tar; cat big
## tar corrupted octal
mkdir d; printf 'a\n' > d/a; bb tar cf t.tar d; printf '8' | dd of=t.tar bs=1 seek=124 conv=notrunc 2>/dev/null; python3 - <<'PY'
d = bytearray(open('t.tar', 'rb').read())
d[148:156] = b'        '
s = sum(d[0:512]); d[148:156] = b'%06o\x00 ' % s
open('t.tar', 'wb').write(bytes(d))
PY
bb tar tf t.tar; echo "rc=$?"
## tar unknown typeflag
python3 - <<'PY'
import tarfile, io
t = tarfile.open('b.tar', 'w')
i = tarfile.TarInfo('x'); i.type = b'Q'; t.addfile(i); t.close()
PY
bb tar tf b.tar; echo "rc=$?"
## tar skips unknown extension header V
python3 - <<'PY'
import tarfile, io
t = tarfile.open('b.tar', 'w')
i = tarfile.TarInfo('vol'); i.type = b'V'; t.addfile(i)
i = tarfile.TarInfo('x'); i.size = 2; t.addfile(i, io.BytesIO(b'x\n')); t.close()
PY
bb tar tf b.tar; echo "rc=$?"
## tar contiguous file type 7
python3 - <<'PY'
import tarfile, io
t = tarfile.open('b.tar', 'w')
i = tarfile.TarInfo('c'); i.type = b'7'; i.size = 2; t.addfile(i, io.BytesIO(b'x\n')); t.close()
PY
bb tar xvf b.tar; cat c
## tar pax global header is accepted
python3 - <<'PY'
import tarfile, io
t = tarfile.open('b.tar', 'w', format=tarfile.PAX_FORMAT, pax_headers={'comment': 'hi'})
i = tarfile.TarInfo('x'); i.size = 2; t.addfile(i, io.BytesIO(b'x\n')); t.close()
PY
bb tar xvf b.tar; cat x
## tar pax path with utf-8 and a long link
python3 - <<'PY'
import tarfile, io
t = tarfile.open('b.tar', 'w', format=tarfile.PAX_FORMAT)
i = tarfile.TarInfo('café-' + 'z' * 120); i.size = 2; t.addfile(i, io.BytesIO(b'x\n'))
i = tarfile.TarInfo('lnk'); i.type = tarfile.SYMTYPE; i.linkname = 'q' * 130; t.addfile(i)
t.close()
PY
bb tar tvf b.tar | cut -c40- | awk '{print length($0)}'
## tar malformed pax header
python3 - <<'PY'
import tarfile, io
data = b'zz path=abc\n'
t = tarfile.open('b.tar', 'w')
i = tarfile.TarInfo('pax'); i.type = b'x'; i.size = len(data); t.addfile(i, io.BytesIO(data))
i = tarfile.TarInfo('x'); i.size = 2; t.addfile(i, io.BytesIO(b'x\n')); t.close()
PY
bb tar tf b.tar; echo "rc=$?"
## tar huge GNU long name size
python3 - <<'PY'
import tarfile, io
t = tarfile.open('b.tar', 'w')
i = tarfile.TarInfo('././@LongLink'); i.type = b'L'; i.size = 5000; t.addfile(i, io.BytesIO(b'a' * 5000)); t.close()
PY
bb tar tf b.tar; echo "rc=$?"
## tar -xf with the archive name after the files
mkdir d; printf 'a\n' > d/a; bb tar cf t.tar d; rm -r d; bb tar x d/a -f t.tar; find . -type f
## tar bundled option with argument
mkdir d out; printf 'a\n' > d/a; bb tar cf t.tar d; bb tar xCf out t.tar; ls -R out
## tar -tvf reports a very old and a future date
python3 - <<'PY'
import tarfile, io
t = tarfile.open('b.tar', 'w')
for n, m in (('old', 0), ('new', 4000000000)):
    i = tarfile.TarInfo(n); i.mtime = m; t.addfile(i)
t.close()
PY
bb tar tvf b.tar
## tar extract mode with setuid bits as root [root]
printf 'a\n' > a; chmod 4755 a; bb tar cf t.tar a; rm a; bb tar xf t.tar; stat -c '%a' a
## tar extract preserves mode as root [root]
printf 'a\n' > a; chmod 640 a; bb tar cf t.tar a; rm a; umask 077; bb tar xf t.tar; stat -c '%a' a
## tar extract mode without root honours the umask
printf 'a\n' > a; chmod 666 a; bb tar cf t.tar a; rm a; umask 027; bb tar xf t.tar; stat -c '%a' a
## tar -p
printf 'a\n' > a; chmod 666 a; bb tar cf t.tar a; rm a; umask 027; bb tar xpf t.tar; stat -c '%a' a
## tar extract with the archive owner as root [root]
printf 'a\n' > a; bb tar cf t.tar a; rm a; bb tar xf t.tar; stat -c '%u' a
