## gzip file replaces it with .gz
printf 'hello\nworld\n' > f; bb gzip f; echo "rc=$?"; ls; od -An -tx1 f.gz | head -3
## gzip -c to stdout keeps the file
printf 'hello\nworld\n' > f; bb gzip -c f | od -An -tx1; echo "rc=$?"; ls
## gzip -k keeps the source
printf 'hello\n' > f; bb gzip -k f; echo "rc=$?"; ls; od -An -tx1 f.gz
## gzip from stdin
printf 'stdin data\n' | bb gzip | od -An -tx1
## gzip - from stdin
printf 'stdin data\n' | bb gzip - | od -An -tx1
## gzip -f from stdin
printf 'x\n' | bb gzip -f | od -An -tx1
## gzip -c - dash and file
printf 'a\n' > f; printf 'b\n' | bb gzip -c f - | od -An -tx1
## gzip empty file
: > f; bb gzip f; echo "rc=$?"; ls; od -An -tx1 f.gz
## gzip one byte
printf 'a' > f; bb gzip -c f | od -An -tx1
## gzip text lots
seq 1 100000 > f; bb gzip -c f | md5sum
## gzip text repeated
python3 -c "
import sys
sys.stdout.write(''.join('line %d hello world the quick brown fox\n' % (i % 977) for i in range(100000)))" > f; bb gzip -c f | md5sum; bb gzip -c f | wc -c
## gzip incompressible data is stored
python3 -c "
import random,sys
random.seed(11)
sys.stdout.buffer.write(bytes(random.randrange(256) for _ in range(300000)))" > f; bb gzip -c f | md5sum; bb gzip -c f | wc -c
## gzip binary all byte values
python3 -c "
import sys
sys.stdout.buffer.write(bytes(range(256))*50)" > f; bb gzip -c f | md5sum
## gzip long runs of zeros
head -c 1000000 /dev/zero > f; bb gzip -c f | md5sum; bb gzip -c f | wc -c
## gzip large mixed over several window slides
python3 -c "
import random,sys
random.seed(5)
words=[''.join(random.choice('abcdefghij') for _ in range(random.randrange(2,9))) for _ in range(500)]
sys.stdout.write(' '.join(random.choice(words) for _ in range(400000)))" > f; bb gzip -c f | md5sum; bb gzip -c f | wc -c
## gzip round trip with host gunzip
seq 1 5000 > f; bb gzip -c f | gunzip | cmp - f; echo "rc=$?"
## gzip file with a path
mkdir d; printf 'x\n' > d/f; bb gzip d/f; echo "rc=$?"; ls d
## gzip multiple files
printf 'a\n' > a; printf 'b\n' > b; bb gzip a b; echo "rc=$?"; ls; od -An -tx1 b.gz
## gzip missing file continues
printf 'a\n' > a; bb gzip nofile a; echo "rc=$?"; ls
## gzip already has .gz suffix
printf 'x\n' > f.gz; bb gzip f.gz; echo "rc=$?"; ls
## gzip output exists
printf 'x\n' > f; printf 'old\n' > f.gz; bb gzip f; echo "rc=$?"; ls; cat f.gz
## gzip -f overwrites
printf 'new\n' > f; printf 'old\n' > f.gz; bb gzip -f f; echo "rc=$?"; ls; od -An -tx1 f.gz
## gzip directory
mkdir d; bb gzip d; echo "rc=$?"; ls
## gzip -c directory
mkdir d; bb gzip -c d; echo "rc=$?"
## gzip symlink
printf 'x\n' > f; ln -s f l; bb gzip l; echo "rc=$?"; ls -l | sed 's/^[^ ]* *[0-9]* *[^ ]* *[^ ]* *[0-9]* *[A-Za-z]* *[0-9]* *[0-9:]* //'
## gzip -f symlink
printf 'x\n' > f; ln -s f l; bb gzip -f l; echo "rc=$?"; ls
## gzip preserves mode
printf 'x\n' > f; chmod 640 f; bb gzip f; stat -c %a f.gz
## gzip preserves mtime
printf 'x\n' > f; touch -d '2001-02-03 04:05:06' f; bb gzip f; stat -c %Y f.gz
## gzip -d
printf 'hello\n' | bb gzip > f.gz; bb gzip -d f.gz; echo "rc=$?"; ls; cat f
## gzip -dc
printf 'hello\n' | bb gzip > f.gz; bb gzip -dc f.gz; echo "rc=$?"; ls
## gzip -d stdin
printf 'hello\n' | bb gzip | bb gzip -d
## gzip -t good
printf 'hello\n' | bb gzip > f.gz; bb gzip -t f.gz; echo "rc=$?"; ls
## gzip -t corrupt
printf 'xyzxyzxyz\n' | gzip > f.gz; printf '\xff' | dd of=f.gz bs=1 seek=14 conv=notrunc 2>/dev/null; bb gzip -t f.gz; echo "rc=$?"
## gzip -d bad suffix
printf 'x\n' | gzip > f.bad; bb gzip -d f.bad; echo "rc=$?"; ls
## gzip long options
printf 'x\n' > f; bb gzip --stdout f | od -An -tx1; bb gzip --to-stdout f | od -An -tx1; bb gzip --force --no-name --quiet --verbose -c f | od -An -tx1
## gzip --decompress --uncompress --test
printf 'x\n' | gzip > f.gz; bb gzip --decompress -c f.gz; bb gzip --uncompress -c f.gz; bb gzip --test f.gz; echo "rc=$?"
## gzip --fast --best
printf 'x\n' > f; bb gzip --fast -c f | od -An -tx1; bb gzip --best -c f | od -An -tx1
## gzip levels are ignored (FEATURE_GZIP_LEVELS off)
seq 1 20000 > f; for l in 1 2 3 4 5 6 7 8 9; do bb gzip -$l -c f | md5sum; done
## gzip -n
printf 'x\n' > f; bb gzip -n -c f | od -An -tx1
## gzip -v
printf 'hello hello hello hello\n' > f; bb gzip -v f; echo "rc=$?"; ls
## gzip -v stdout
printf 'hello hello hello hello\n' > f; bb gzip -vc f | od -An -tx1; echo "rc=$?"
## gzip -q
printf 'x\n' > f; bb gzip -q nofile; echo "rc=$?"
## gzip unknown option
bb gzip -Z; echo "rc=$?"
## gzip stdin is a tty is not testable; no tty here
printf 'x\n' | bb gzip -c | bb gzip -dc
## gzip nonexistent in -c mode
bb gzip -c nofile; echo "rc=$?"
## gzip unreadable file
printf 'x\n' > f; chmod 000 f; bb gzip f; echo "rc=$?"; ls; chmod 644 f
## gzip -f then -d round trip multi files
printf 'a\n' > a; printf 'b\n' > b; bb gzip a b; bb gzip -d a.gz b.gz; echo "rc=$?"; ls; cat a b
## gzip decompress to existing file
printf 'x\n' | bb gzip > f.gz; printf 'old\n' > f; bb gzip -d f.gz; echo "rc=$?"; ls; cat f
## gzip -dk keeps
printf 'x\n' | bb gzip > f.gz; bb gzip -dk f.gz; echo "rc=$?"; ls
## gzip file to host gzip -l
printf 'abc\n' > f; bb gzip f; gzip -l f.gz | tail -1 | awk '{print $1,$2}'
## gzip write error on full device
printf 'x\n' > f; bb gzip -c f > /dev/full; echo "rc=$?"
## gzip file name with spaces
printf 'x\n' > 'a b'; bb gzip 'a b'; echo "rc=$?"; ls
## gzip hard link
printf 'x\n' > f; ln f g; bb gzip f; echo "rc=$?"; ls
## gzip hard link -f
printf 'x\n' > f; ln f g; bb gzip -f f; echo "rc=$?"; ls
## gzip stdin closed
bb gzip -c <&-; echo "rc=$?"
