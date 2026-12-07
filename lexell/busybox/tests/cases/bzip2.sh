## bzip2 file replaces it with .bz2
printf 'hello\nworld\n' > f; bb bzip2 f; echo "rc=$?"; ls; od -An -tx1 f.bz2 | head -3
## bzip2 -c to stdout keeps the file
printf 'hello\nworld\n' > f; bb bzip2 -c f | od -An -tx1; echo "rc=$?"; ls
## bzip2 -k keeps the source
printf 'hello\n' > f; bb bzip2 -k f; echo "rc=$?"; ls; od -An -tx1 f.bz2
## bzip2 from stdin
printf 'stdin data\n' | bb bzip2 | od -An -tx1
## bzip2 - from stdin
printf 'stdin data\n' | bb bzip2 - | od -An -tx1
## bzip2 -f from stdin
printf 'x\n' | bb bzip2 -f | od -An -tx1
## bzip2 -c - dash and file
printf 'a\n' > f; printf 'b\n' | bb bzip2 -c f - | od -An -tx1
## bzip2 empty file
: > f; bb bzip2 f; echo "rc=$?"; ls; od -An -tx1 f.bz2
## bzip2 one byte
printf 'a' > f; bb bzip2 -c f | od -An -tx1
## bzip2 text lots
seq 1 100000 > f; bb bzip2 -c f | md5sum
## bzip2 text repeated [timeout=30]
python3 -c "
import sys
sys.stdout.write(''.join('line %d hello world the quick brown fox\n' % (i % 977) for i in range(100000)))" > f; bb bzip2 -c f | md5sum; bb bzip2 -c f | wc -c
## bzip2 incompressible data is stored
python3 -c "
import random,sys
random.seed(11)
sys.stdout.buffer.write(bytes(random.randrange(256) for _ in range(300000)))" > f; bb bzip2 -c f | md5sum; bb bzip2 -c f | wc -c
## bzip2 binary all byte values
python3 -c "
import sys
sys.stdout.buffer.write(bytes(range(256))*50)" > f; bb bzip2 -c f | md5sum
## bzip2 long runs of zeros
head -c 1000000 /dev/zero > f; bb bzip2 -c f | md5sum; bb bzip2 -c f | wc -c
## bzip2 large mixed over several window slides
python3 -c "
import random,sys
random.seed(5)
words=[''.join(random.choice('abcdefghij') for _ in range(random.randrange(2,9))) for _ in range(500)]
sys.stdout.write(' '.join(random.choice(words) for _ in range(400000)))" > f; bb bzip2 -c f | md5sum; bb bzip2 -c f | wc -c
## bzip2 round trip with host bunzip2
seq 1 5000 > f; bb bzip2 -c f | bunzip2 | cmp - f; echo "rc=$?"
## bzip2 file with a path
mkdir d; printf 'x\n' > d/f; bb bzip2 d/f; echo "rc=$?"; ls d
## bzip2 multiple files
printf 'a\n' > a; printf 'b\n' > b; bb bzip2 a b; echo "rc=$?"; ls; od -An -tx1 b.bz2
## bzip2 missing file continues
printf 'a\n' > a; bb bzip2 nofile a; echo "rc=$?"; ls
## bzip2 already has .bz2 suffix
printf 'x\n' > f.bz2; bb bzip2 f.bz2; echo "rc=$?"; ls
## bzip2 output exists
printf 'x\n' > f; printf 'old\n' > f.bz2; bb bzip2 f; echo "rc=$?"; ls; cat f.bz2
## bzip2 -f overwrites
printf 'new\n' > f; printf 'old\n' > f.bz2; bb bzip2 -f f; echo "rc=$?"; ls; od -An -tx1 f.bz2
## bzip2 directory
mkdir d; bb bzip2 d; echo "rc=$?"; ls
## bzip2 -c directory
mkdir d; bb bzip2 -c d; echo "rc=$?"
## bzip2 symlink
printf 'x\n' > f; ln -s f l; bb bzip2 l; echo "rc=$?"; ls -l | sed 's/^[^ ]* *[0-9]* *[^ ]* *[^ ]* *[0-9]* *[A-Za-z]* *[0-9]* *[0-9:]* //'
## bzip2 -f symlink
printf 'x\n' > f; ln -s f l; bb bzip2 -f l; echo "rc=$?"; ls
## bzip2 preserves mode
printf 'x\n' > f; chmod 640 f; bb bzip2 f; stat -c %a f.bz2
## bzip2 preserves mtime
printf 'x\n' > f; touch -d '2001-02-03 04:05:06' f; bb bzip2 f; stat -c %Y f.bz2
## bzip2 -d
printf 'hello\n' | bb bzip2 > f.bz2; bb bzip2 -d f.bz2; echo "rc=$?"; ls; cat f
## bzip2 -dc
printf 'hello\n' | bb bzip2 > f.bz2; bb bzip2 -dc f.bz2; echo "rc=$?"; ls
## bzip2 -d stdin
printf 'hello\n' | bb bzip2 | bb bzip2 -d
## bzip2 -t good
printf 'hello\n' | bb bzip2 > f.bz2; bb bzip2 -t f.bz2; echo "rc=$?"; ls
## bzip2 -d bad suffix
printf 'x\n' | bzip2 > f.bad; bb bzip2 -d f.bad; echo "rc=$?"; ls
## bzip2 -v
printf 'hello hello hello hello\n' > f; bb bzip2 -v f; echo "rc=$?"; ls
## bzip2 -v stdout
printf 'hello hello hello hello\n' > f; bb bzip2 -vc f | od -An -tx1; echo "rc=$?"
## bzip2 -q
printf 'x\n' > f; bb bzip2 -q nofile; echo "rc=$?"
## bzip2 unknown option
bb bzip2 -Z; echo "rc=$?"
## bzip2 stdin is a tty is not testable; no tty here
printf 'x\n' | bb bzip2 -c | bb bzip2 -dc
## bzip2 nonexistent in -c mode
bb bzip2 -c nofile; echo "rc=$?"
## bzip2 unreadable file
printf 'x\n' > f; chmod 000 f; bb bzip2 f; echo "rc=$?"; ls; chmod 644 f
## bzip2 -f then -d round trip multi files
printf 'a\n' > a; printf 'b\n' > b; bb bzip2 a b; bb bzip2 -d a.bz2 b.bz2; echo "rc=$?"; ls; cat a b
## bzip2 decompress to existing file
printf 'x\n' | bb bzip2 > f.bz2; printf 'old\n' > f; bb bzip2 -d f.bz2; echo "rc=$?"; ls; cat f
## bzip2 -dk keeps
printf 'x\n' | bb bzip2 > f.bz2; bb bzip2 -dk f.bz2; echo "rc=$?"; ls
## bzip2 write error on full device
printf 'x\n' > f; bb bzip2 -c f > /dev/full; echo "rc=$?"
## bzip2 file name with spaces
printf 'x\n' > 'a b'; bb bzip2 'a b'; echo "rc=$?"; ls
## bzip2 hard link
printf 'x\n' > f; ln f g; bb bzip2 f; echo "rc=$?"; ls
## bzip2 hard link -f
printf 'x\n' > f; ln f g; bb bzip2 -f f; echo "rc=$?"; ls
## bzip2 stdin closed
bb bzip2 -c <&-; echo "rc=$?"
## bzip2 levels
seq 1 300000 > f; for l in 1 2 3 4 5 6 7 8 9; do bb bzip2 -$l -c f | md5sum; done
## bzip2 -s means -2
seq 1 300000 > f; bb bzip2 -s -c f | md5sum; bb bzip2 -2 -c f | md5sum
## bzip2 last level wins
seq 1 300000 > f; bb bzip2 -1 -9 -c f | md5sum; bb bzip2 -9 -1 -c f | md5sum
## bzip2 -z accepted
printf 'x\n' > f; bb bzip2 -z -c f | od -An -tx1
## bzip2 long options are not supported
printf 'x\n' > f; bb bzip2 --stdout f; echo "rc=$?"
## bzip2 --fast is not supported
printf 'x\n' > f; bb bzip2 --fast f; echo "rc=$?"
## bzip2 multi block
python3 -c "
import random,sys
random.seed(21)
words=['w%d' % i for i in range(3000)]
sys.stdout.write(' '.join(random.choice(words) for _ in range(250000)))" > f; bb bzip2 -1 -c f | md5sum; bb bzip2 -c f | md5sum
## bzip2 degenerate data forces the fallback sort
head -c 1500000 /dev/zero > f; bb bzip2 -c f | md5sum; python3 -c "import sys; sys.stdout.write('ab'*400000)" > g; bb bzip2 -c g | md5sum
## bzip2 periodic data
python3 -c "import sys; sys.stdout.buffer.write((bytes(range(256))*50+b'x')*100)" > f; bb bzip2 -c f | md5sum; bb bzip2 -1 -c f | md5sum
## bzip2 runs of 4 to 260 identical bytes
python3 -c "
import sys
out=bytearray()
for n in list(range(1,300))*3:
    out += bytes([65 + n % 20]) * n
sys.stdout.buffer.write(bytes(out))" > f; bb bzip2 -c f | md5sum
## bzip2 round trip with host bunzip2
seq 1 50000 > f; bb bzip2 -c f | command bunzip2 | cmp - f; echo "rc=$?"
## bzip2 each byte value once
python3 -c "import sys; sys.stdout.buffer.write(bytes(range(256)))" > f; bb bzip2 -c f | md5sum
## bzip2 few distinct symbols
printf 'aaaabbbbaaaabbbb' > f; bb bzip2 -c f | od -An -tx1
