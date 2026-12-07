## bunzip2 a file removes the .bz2
printf 'hello\nworld\n' | bzip2 > f.bz2; bb bunzip2 f.bz2; echo "rc=$?"; cat f; ls
## bunzip2 -c to stdout keeps the file
printf 'hello\n' | bzip2 > f.bz2; bb bunzip2 -c f.bz2; echo "rc=$?"; ls
## bunzip2 -k keeps the source
printf 'hello\n' | bzip2 > f.bz2; bb bunzip2 -k f.bz2; echo "rc=$?"; ls; cat f
## bunzip2 from stdin
printf 'stdin data\n' | bzip2 | bb bunzip2
## bunzip2 - from stdin
printf 'stdin data\n' | bzip2 | bb bunzip2 -
## bunzip2 -f accepted on stdin
printf 'x\n' | bzip2 | bb bunzip2 -f
## bunzip2 not bzip2 data
printf 'plain data here\n' | bb bunzip2; echo "rc=$?"
## bunzip2 not bzip2 data in file
printf 'plain data here\n' > f.bz2; bb bunzip2 f.bz2; echo "rc=$?"; ls
## bunzip2 unknown suffix
printf 'x\n' | bzip2 > f.bad; bb bunzip2 f.bad; echo "rc=$?"; ls
## bunzip2 file without extension
printf 'x\n' | bzip2 > f; bb bunzip2 f; echo "rc=$?"; ls
## bunzip2 missing file
bb bunzip2 nofile.bz2; echo "rc=$?"
## bunzip2 missing then good file
printf 'ok\n' | bzip2 > a.bz2; bb bunzip2 nofile.bz2 a.bz2; echo "rc=$?"; ls; cat a
## bunzip2 output exists
printf 'x\n' | bzip2 > f.bz2; printf 'old\n' > f; bb bunzip2 f.bz2; echo "rc=$?"; ls; cat f
## bunzip2 -f overwrites
printf 'new\n' | bzip2 > f.bz2; printf 'old\n' > f; bb bunzip2 -f f.bz2; echo "rc=$?"; ls; cat f
## bunzip2 -t good
printf 'x\n' | bzip2 > f.bz2; bb bunzip2 -t f.bz2; echo "rc=$?"; ls
## bunzip2 -t corrupt body
seq 1 5000 | bzip2 > f.bz2; printf '\xff\xff' | dd of=f.bz2 bs=1 seek=100 conv=notrunc 2>/dev/null; bb bunzip2 -t f.bz2; echo "rc=$?"; ls
## bunzip2 truncated
seq 1 50000 | bzip2 > f.bz2; head -c 3000 f.bz2 > g.bz2; bb bunzip2 -c g.bz2 | wc -c; echo "rc=${PIPESTATUS[0]}"
## bunzip2 bad block crc
seq 1 100 | bzip2 > f.bz2; printf '\x00' | dd of=f.bz2 bs=1 seek=12 conv=notrunc 2>/dev/null; bb bunzip2 -c f.bz2; echo "rc=$?"
## bunzip2 bad stream crc
seq 1 100 | bzip2 > f.bz2; sz=$(stat -c %s f.bz2); head -c $((sz-4)) f.bz2 > g.bz2; printf '\x01\x02\x03\x04' >> g.bz2; bb bunzip2 -c g.bz2; echo "rc=$?"
## bunzip2 concatenated streams
printf 'one\n' | bzip2 > f.bz2; printf 'two\n' | bzip2 >> f.bz2; printf 'three\n' | bzip2 >> f.bz2; bb bunzip2 -c f.bz2; echo "rc=$?"
## bunzip2 trailing garbage
printf 'one\n' | bzip2 > f.bz2; printf 'garbage garbage' >> f.bz2; bb bunzip2 -c f.bz2; echo "rc=$?"
## bunzip2 trailing BZ garbage
printf 'one\n' | bzip2 > f.bz2; printf 'BZgarbage garbage' >> f.bz2; bb bunzip2 -c f.bz2; echo "rc=$?"
## bunzip2 empty input
: > f.bz2; bb bunzip2 -c f.bz2; echo "rc=$?"
## bunzip2 empty data
: | bzip2 > f.bz2; bb bunzip2 -c f.bz2; echo "rc=$?"
## bunzip2 header only
printf 'BZh9' > f.bz2; bb bunzip2 -c f.bz2; echo "rc=$?"
## bunzip2 bad level digit
printf 'BZh0\x17\x72\x45\x38\x50\x90\x00\x00\x00\x00' > f.bz2; bb bunzip2 -c f.bz2; echo "rc=$?"
## bunzip2 levels 1 to 9
for l in 1 5 9; do seq 1 20000 | bzip2 -$l | bb bunzip2 | md5sum; done
## bunzip2 -d -v -q accepted
printf 'x\n' | bzip2 > f.bz2; bb bunzip2 -d -q -c f.bz2; echo "rc=$?"; bb bunzip2 -v -k f.bz2; echo "rc=$?"; ls
## bunzip2 --help
bb bunzip2 --help; echo "rc=$?"
## bunzip2 bad option
bb bunzip2 -Z; echo "rc=$?"
## bunzip2 large file md5
seq 1 400000 | bzip2 | bb bunzip2 | md5sum
## bunzip2 long run of zeros
head -c 2000000 /dev/zero | bzip2 | bb bunzip2 | md5sum
## bunzip2 random data
python3 -c "import random,sys;random.seed(3);sys.stdout.buffer.write(random.randbytes(300000))" > r; bzip2 -c r > r.bz2; bb bunzip2 -c r.bz2 | cmp - r; echo "rc=$?"
## bunzip2 repeated bytes runs
python3 -c "
import sys
sys.stdout.buffer.write(b'a'*4+b'b'*5+b'c'*255+b'd'*256+b'e'*3+b'f'*259+b'\x00'*1000)" | bzip2 | bb bunzip2 | md5sum
## bunzip2 directory operand
mkdir d.bz2; bb bunzip2 d.bz2; echo "rc=$?"
## bunzip2 to closed pipe
seq 1 300000 | bzip2 > f.bz2; bb bunzip2 -c f.bz2 | head -1
## bunzip2 mtime not restored
printf 'm\n' | bzip2 > m.bz2; bb bunzip2 m.bz2; echo "rc=$?"; ls
## bzcat file
printf 'bzcat data\n' | bzip2 > f.bz2; bb bzcat f.bz2; echo "rc=$?"; ls
## bzcat stdin
printf 'bzcat stdin\n' | bzip2 | bb bzcat
## bzcat multiple files
printf 'a\n' | bzip2 > a.bz2; printf 'b\n' | bzip2 > b.bz2; bb bzcat a.bz2 b.bz2; echo "rc=$?"
## bzcat missing file
bb bzcat nofile; echo "rc=$?"
## bzcat any suffix
printf 'x\n' | bzip2 > f.dat; bb bzcat f.dat; echo "rc=$?"
## bzcat corrupt stops
seq 1 3000 | bzip2 > f.bz2; printf 'XX' | dd of=f.bz2 bs=1 seek=40 conv=notrunc 2>/dev/null; bb bzcat f.bz2 | wc -c; echo "rc=${PIPESTATUS[0]}"
## bzcat --help
bb bzcat --help; echo "rc=$?"
