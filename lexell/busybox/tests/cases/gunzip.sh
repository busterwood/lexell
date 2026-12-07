## gunzip a file removes the .gz
printf 'hello\nworld\n' | gzip > f.gz; bb gunzip f.gz; echo "rc=$?"; cat f; ls
## gunzip -c to stdout keeps the file
printf 'hello\nworld\n' | gzip > f.gz; bb gunzip -c f.gz; echo "rc=$?"; ls
## gunzip -k keeps the source
printf 'hello\n' | gzip > f.gz; bb gunzip -k f.gz; echo "rc=$?"; ls; cat f
## gunzip from stdin
printf 'stdin data\n' | gzip | bb gunzip
## gunzip - from stdin
printf 'stdin data\n' | gzip | bb gunzip -
## gunzip -f from stdin
printf 'x\n' | gzip | bb gunzip -f
## gunzip stdin is a tty-like refuse without -f is not testable; plain data refuses
printf 'plain\n' > f.gz; bb gunzip -c f.gz; echo "rc=$?"
## gunzip not gzip data to stdout
printf 'plain data here\n' | bb gunzip; echo "rc=$?"
## gunzip unknown suffix
printf 'x\n' | gzip > f.bad; bb gunzip f.bad; echo "rc=$?"; ls
## gunzip file without extension
printf 'x\n' | gzip > f; bb gunzip f; echo "rc=$?"; ls
## gunzip missing file
bb gunzip nofile.gz; echo "rc=$?"
## gunzip missing file continues with next
printf 'ok\n' | gzip > a.gz; bb gunzip nofile.gz a.gz; echo "rc=$?"; ls; cat a
## gunzip output exists
printf 'x\n' | gzip > f.gz; printf 'old\n' > f; bb gunzip f.gz; echo "rc=$?"; ls; cat f
## gunzip -f overwrites
printf 'new\n' | gzip > f.gz; printf 'old\n' > f; bb gunzip -f f.gz; echo "rc=$?"; ls; cat f
## gunzip .tgz becomes .tar
printf 'tarcontent\n' | gzip > f.tgz; bb gunzip f.tgz; echo "rc=$?"; ls; cat f.tar
## gunzip -t good
printf 'x\n' | gzip > f.gz; bb gunzip -t f.gz; echo "rc=$?"; ls
## gunzip -t corrupt
printf 'xyzxyzxyz\n' | gzip > f.gz; printf '\xff' | dd of=f.gz bs=1 seek=14 conv=notrunc 2>/dev/null; bb gunzip -t f.gz; echo "rc=$?"; ls
## gunzip truncated input
seq 1 10000 | gzip > f.gz; head -c 5000 f.gz > g.gz; bb gunzip -c g.gz | wc -c; echo "rc=${PIPESTATUS[0]}"
## gunzip truncated before trailer
seq 1 10 | gzip > f.gz; sz=$(stat -c %s f.gz); head -c $((sz-4)) f.gz > g.gz; bb gunzip -c g.gz; echo "rc=$?"
## gunzip bad crc
seq 1 10 | gzip > f.gz; sz=$(stat -c %s f.gz); head -c $((sz-8)) f.gz > g.gz; printf '\x01\x02\x03\x04' >> g.gz; tail -c 4 f.gz >> g.gz; bb gunzip -c g.gz; echo "rc=$?"
## gunzip bad length
seq 1 10 | gzip > f.gz; sz=$(stat -c %s f.gz); head -c $((sz-4)) f.gz > g.gz; printf '\x01\x02\x03\x04' >> g.gz; bb gunzip -c g.gz; echo "rc=$?"
## gunzip concatenated members
printf 'one\n' | gzip > f.gz; printf 'two\n' | gzip >> f.gz; printf 'three\n' | gzip >> f.gz; bb gunzip -c f.gz; echo "rc=$?"
## gunzip trailing garbage ignored
printf 'one\n' | gzip > f.gz; printf 'garbage garbage' >> f.gz; bb gunzip -c f.gz; echo "rc=$?"
## gunzip empty input
: > f.gz; bb gunzip -c f.gz; echo "rc=$?"
## gunzip empty data
: | gzip > f.gz; bb gunzip -c f.gz; echo "rc=$?"
## gunzip header only
printf '\x1f\x8b\x08\x00\x00\x00\x00\x00\x00\x03' > f.gz; bb gunzip -c f.gz; echo "rc=$?"
## gunzip bad method
printf '\x1f\x8b\x07\x00\x00\x00\x00\x00\x00\x03xxxxxxxxxxxxxxxxxxxx' > f.gz; bb gunzip -c f.gz; echo "rc=$?"
## gunzip -n and -d accepted
printf 'x\n' | gzip > f.gz; bb gunzip -n -d -c f.gz; echo "rc=$?"
## gunzip long options
printf 'x\n' | gzip > f.gz; bb gunzip --stdout f.gz; bb gunzip --to-stdout f.gz; bb gunzip --test f.gz; echo "rc=$?"; bb gunzip --force --no-name -c f.gz
## gunzip --keep not an option
printf 'x\n' | gzip > f.gz; bb gunzip --keep f.gz; echo "rc=$?"
## gunzip bad option
bb gunzip -Z; echo "rc=$?"
## gunzip --help
bb gunzip --help; echo "rc=$?"
## gunzip header with name, comment, extra and header crc
printf 'named\n' > file1; gzip -N -c file1 > f.gz; bb gunzip -c f.gz
## gunzip stored block
python3 -c "
import zlib,sys
d=b'stored data block\n'*10
c=zlib.compressobj(0,zlib.DEFLATED,-15)
raw=c.compress(d)+c.flush()
import struct
sys.stdout.buffer.write(b'\x1f\x8b\x08\x00\x00\x00\x00\x00\x00\x03'+raw+struct.pack('<II',zlib.crc32(d),len(d)))" > f.gz; bb gunzip -c f.gz
## gunzip fixed huffman block
python3 -c "
import zlib,sys,struct
d=b'abcabcabcabc fixed fixed fixed\n'
c=zlib.compressobj(9,zlib.DEFLATED,-15,9,zlib.Z_FIXED)
raw=c.compress(d)+c.flush()
sys.stdout.buffer.write(b'\x1f\x8b\x08\x00\x00\x00\x00\x00\x00\x03'+raw+struct.pack('<II',zlib.crc32(d),len(d)))" > f.gz; bb gunzip -c f.gz
## gunzip large file md5
seq 1 300000 | gzip > f.gz; bb gunzip -c f.gz | md5sum
## gunzip random data
python3 -c "import random,sys;random.seed(7);sys.stdout.buffer.write(random.randbytes(300000))" > r; gzip -c r > r.gz; bb gunzip -c r.gz | cmp - r; echo "rc=$?"
## gunzip highly repetitive
head -c 3000000 /dev/zero | gzip -9 > z.gz; bb gunzip -c z.gz | md5sum
## gunzip -c then mtime of output file
printf 'm\n' > m; touch -d '2001-02-03 04:05:06 UTC' m; gzip -c m > m.gz; bb gunzip m.gz; ls -l --time-style=+%s m 2>/dev/null | awk '{print $6}'
## gunzip restore mtime [mtime]
printf 'm\n' > m; touch -d '2001-02-03 04:05:06 UTC' m; gzip -c m > m.gz; rm m; bb gunzip m.gz; ls
## gunzip -v verbose
printf 'verbose data verbose data\n' | gzip > f.gz; bb gunzip -v f.gz; echo "rc=$?"; ls
## gunzip -q quiet accepted
printf 'x\n' | gzip > f.gz; bb gunzip -q f.gz; echo "rc=$?"; ls
## gunzip directory operand
mkdir d.gz; bb gunzip d.gz; echo "rc=$?"
## gunzip to closed pipe
seq 1 200000 | gzip > f.gz; bb gunzip -c f.gz | head -1
## gunzip unreadable file [skip - running as the owner reads anything; covered by directory case]
## zcat file
printf 'zcat data\n' | gzip > f.gz; bb zcat f.gz; echo "rc=$?"; ls
## zcat stdin
printf 'zcat stdin\n' | gzip | bb zcat
## zcat multiple files
printf 'a\n' | gzip > a.gz; printf 'b\n' | gzip > b.gz; bb zcat a.gz b.gz; echo "rc=$?"
## zcat missing file
bb zcat nofile; echo "rc=$?"
## zcat uncompressed refuses
printf 'plain\n' > f; bb zcat f; echo "rc=$?"
## zcat stdin uncompressed refuses
printf 'plain\n' | bb zcat; echo "rc=$?"
## zcat reads bzip2 seamlessly
printf 'bz data\n' | bzip2 > f.bz2; bb zcat f.bz2; echo "rc=$?"
## zcat reads xz seamlessly
printf 'xz data\n' | xz > f.xz; bb zcat f.xz; echo "rc=$?"
## zcat reads lzma by extension
printf 'lzma data\n' | xz --format=lzma > f.lzma; bb zcat f.lzma; echo "rc=$?"
## zcat any file name suffix
printf 'x\n' | gzip > f.dat; bb zcat f.dat
## zcat --help
bb zcat --help; echo "rc=$?"
