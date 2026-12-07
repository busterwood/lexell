## unxz a file removes the .xz
printf 'hello\nworld\n' | xz > f.xz; bb unxz f.xz; echo "rc=$?"; cat f; ls
## unxz -c to stdout keeps the file
printf 'hello\n' | xz > f.xz; bb unxz -c f.xz; echo "rc=$?"; ls
## unxz -k keeps the source
printf 'hello\n' | xz > f.xz; bb unxz -k f.xz; echo "rc=$?"; ls; cat f
## unxz from stdin
printf 'stdin data\n' | xz | bb unxz
## unxz - from stdin
printf 'stdin data\n' | xz | bb unxz -
## unxz not xz data
printf 'plain data here\n' | bb unxz; echo "rc=$?"
## unxz not xz data in file
printf 'plain data here\n' > f.xz; bb unxz f.xz; echo "rc=$?"; ls
## unxz unknown suffix
printf 'x\n' | xz > f.bad; bb unxz f.bad; echo "rc=$?"; ls
## unxz missing file
bb unxz nofile.xz; echo "rc=$?"
## unxz output exists
printf 'x\n' | xz > f.xz; printf 'old\n' > f; bb unxz f.xz; echo "rc=$?"; ls; cat f
## unxz -f overwrites
printf 'new\n' | xz > f.xz; printf 'old\n' > f; bb unxz -f f.xz; echo "rc=$?"; ls; cat f
## unxz -t good
printf 'x\n' | xz > f.xz; bb unxz -t f.xz; echo "rc=$?"; ls
## unxz -t corrupt body
seq 1 5000 | xz > f.xz; printf '\xff\xff' | dd of=f.xz bs=1 seek=40 conv=notrunc 2>/dev/null; bb unxz -t f.xz; echo "rc=$?"; ls
## unxz truncated
seq 1 50000 | xz > f.xz; head -c 3000 f.xz > g.xz; bb unxz -c g.xz | wc -c; echo "rc=${PIPESTATUS[0]}"
## unxz truncated at the index
seq 1 100 | xz > f.xz; sz=$(stat -c %s f.xz); head -c $((sz-20)) f.xz > g.xz; bb unxz -c g.xz | wc -c; echo "rc=${PIPESTATUS[0]}"
## unxz bad block crc
seq 1 100 | xz > f.xz; sz=$(stat -c %s f.xz); printf '\x00\x00\x00\x00' | dd of=f.xz bs=1 seek=$((sz-30)) conv=notrunc 2>/dev/null; bb unxz -c f.xz > /dev/null; echo "rc=$?"
## unxz bad footer
seq 1 100 | xz > f.xz; sz=$(stat -c %s f.xz); printf 'XX' | dd of=f.xz bs=1 seek=$((sz-2)) conv=notrunc 2>/dev/null; bb unxz -c f.xz | wc -c; echo "rc=${PIPESTATUS[0]}"
## unxz concatenated streams
printf 'one\n' | xz > f.xz; printf 'two\n' | xz >> f.xz; printf 'three\n' | xz >> f.xz; bb unxz -c f.xz; echo "rc=$?"
## unxz concatenated with stream padding
printf 'one\n' | xz > f.xz; printf '\0\0\0\0' >> f.xz; printf 'two\n' | xz >> f.xz; bb unxz -c f.xz; echo "rc=$?"
## unxz trailing zero padding only
printf 'one\n' | xz > f.xz; printf '\0\0\0\0' >> f.xz; bb unxz -c f.xz; echo "rc=$?"
## unxz trailing garbage
printf 'one\n' | xz > f.xz; printf 'garbage garbage' >> f.xz; bb unxz -c f.xz; echo "rc=$?"
## unxz empty input
: > f.xz; bb unxz -c f.xz; echo "rc=$?"
## unxz empty data
: | xz > f.xz; bb unxz -c f.xz; echo "rc=$?"
## unxz header only
printf '\xfd7zXZ\x00\x00\x01\x69\x22\xde\x36' > f.xz; bb unxz -c f.xz; echo "rc=$?"
## unxz check none
seq 1 1000 | xz --check=none | bb unxz | md5sum
## unxz check crc32
seq 1 1000 | xz --check=crc32 | bb unxz | md5sum
## unxz check crc64 unsupported but skipped
seq 1 1000 | xz --check=crc64 | bb unxz | md5sum
## unxz check sha256 unsupported but skipped
seq 1 1000 | xz --check=sha256 | bb unxz | md5sum
## unxz several blocks
seq 1 200000 | xz --block-size=100000 | bb unxz | md5sum
## unxz levels
for l in 0 1 3 6 9; do seq 1 30000 | xz -$l | bb unxz | md5sum; done
## unxz extreme
seq 1 30000 | xz -9e | bb unxz | md5sum
## unxz dictionary bigger than the 64 MiB limit
seq 1 3000 | xz --lzma2=dict=128MiB | bb unxz | md5sum; echo "rc=${PIPESTATUS[1]}"
## unxz incompressible data uses uncompressed chunks
python3 -c "import random,sys;random.seed(5);sys.stdout.buffer.write(random.randbytes(300000))" > r; xz -c r > r.xz; bb unxz -c r.xz | cmp - r; echo "rc=$?"
## unxz delta filter unsupported
seq 1 1000 | xz --delta=dist=1 --lzma2 | bb unxz | md5sum; echo "rc=${PIPESTATUS[1]}"
## unxz bcj filter unsupported
seq 1 1000 | xz --x86 --lzma2 | bb unxz | md5sum; echo "rc=${PIPESTATUS[1]}"
## unxz -d -v -q accepted
printf 'x\n' | xz > f.xz; bb unxz -d -q -c f.xz; echo "rc=$?"; bb unxz -v -k f.xz; echo "rc=$?"; ls
## unxz --help
bb unxz --help; echo "rc=$?"
## unxz bad option
bb unxz -Z; echo "rc=$?"
## unxz large file md5
seq 1 600000 | xz | bb unxz | md5sum
## unxz long run of zeros
head -c 3000000 /dev/zero | xz | bb unxz | md5sum
## unxz directory operand
mkdir d.xz; bb unxz d.xz; echo "rc=$?"
## unxz to closed pipe
seq 1 300000 | xz > f.xz; bb unxz -c f.xz | head -1
## xzcat file
printf 'xzcat data\n' | xz > f.xz; bb xzcat f.xz; echo "rc=$?"; ls
## xzcat stdin
printf 'xzcat stdin\n' | xz | bb xzcat
## xzcat multiple files
printf 'a\n' | xz > a.xz; printf 'b\n' | xz > b.xz; bb xzcat a.xz b.xz; echo "rc=$?"
## xzcat missing file
bb xzcat nofile; echo "rc=$?"
## xzcat any suffix
printf 'x\n' | xz > f.dat; bb xzcat f.dat; echo "rc=$?"
## xz -d decompresses
printf 'xz -d\n' | xz > f.xz; bb xz -d f.xz; echo "rc=$?"; cat f; ls
## xz -dc
printf 'xz -dc\n' | xz > f.xz; bb xz -dc f.xz; echo "rc=$?"; ls
## xz -t
printf 'xz -t\n' | xz > f.xz; bb xz -t f.xz; echo "rc=$?"; ls
## xz without -d or -t shows usage
printf 'x\n' > f; bb xz f; echo "rc=$?"
## xz no arguments shows usage
bb xz; echo "rc=$?"
## xz --help
bb xz --help; echo "rc=$?"
## xz -dk from stdin
printf 'xz stdin\n' | xz | bb xz -d
## unxz many small files
for i in 1 2 3; do printf "file $i\n" | xz > f$i.xz; done; bb unxz f1.xz f2.xz f3.xz; echo "rc=$?"; cat f1 f2 f3; ls
