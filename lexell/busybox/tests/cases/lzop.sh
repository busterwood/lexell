## lzop stdin to stdout small
printf 'hello\nworld\n' | bb lzop | od -An -tx1; echo "rc=${PIPESTATUS[1]}"
## lzop empty input
: | bb lzop | od -An -tx1
## lzop one byte
printf 'a' | bb lzop | od -An -tx1
## lzop 13 bytes
printf 'abcdefghijklm' | bb lzop | od -An -tx1
## lzop 14 bytes
printf 'abcdefghijklmn' | bb lzop | od -An -tx1
## lzop 20 repeats
printf 'aaaaaaaaaaaaaaaaaaaa' | bb lzop | od -An -tx1
## lzop 300 same bytes
python3 -c "import sys; sys.stdout.buffer.write(b'x'*300)" | bb lzop | od -An -tx1
## lzop long run 100000
python3 -c "import sys; sys.stdout.buffer.write(b'z'*100000)" | bb lzop | od -An -tx1
## lzop seq 1
seq 1 20000 | bb lzop -1 | od -An -tx1 | md5sum
## lzop seq default
seq 1 20000 | bb lzop | md5sum
## lzop seq -2
seq 1 20000 | bb lzop -2 | md5sum
## lzop seq -3
seq 1 20000 | bb lzop -3 | md5sum
## lzop seq -4
seq 1 20000 | bb lzop -4 | md5sum
## lzop seq -5
seq 1 20000 | bb lzop -5 | md5sum
## lzop seq -6
seq 1 20000 | bb lzop -6 | md5sum
## lzop seq -1 size
seq 0 99999 | bb lzop -1 | wc -c
## lzop seq -6 size
seq 0 99999 | bb lzop -6 | wc -c
## lzop -C adds compressed adler
seq 1 20000 | bb lzop -C | md5sum
## lzop -F drops adler
seq 1 20000 | bb lzop -F | md5sum
## lzop -CF
seq 1 20000 | bb lzop -CF | md5sum
## lzop -1C
seq 1 20000 | bb lzop -1C | md5sum
## lzop -1F
seq 1 20000 | bb lzop -1F | md5sum
## lzop -C on incompressible
python3 -c "
import random,sys
r=random.Random(5); sys.stdout.buffer.write(bytes(r.getrandbits(8) for _ in range(5000)))" | bb lzop -C | md5sum
## lzop random incompressible exact bytes
python3 -c "
import random,sys
r=random.Random(7); sys.stdout.buffer.write(bytes(r.getrandbits(8) for _ in range(3000)))" | bb lzop | md5sum
## lzop multi-block 700000 bytes text
python3 -c "
import sys
for i in range(100000): sys.stdout.write('line %d of some text %d\n' % (i, i*7))" | bb lzop | md5sum
## lzop multi-block random-ish
python3 -c "
import random,sys
r=random.Random(11)
b=bytearray()
for i in range(40000):
    b+=bytes([r.getrandbits(3)+65])*r.randint(1,9)
    b+=bytes(r.getrandbits(8) for _ in range(r.randint(0,4)))
sys.stdout.buffer.write(bytes(b))" | bb lzop | md5sum
## lzop exactly one block 262144
python3 -c "import sys; sys.stdout.buffer.write((b'abcdefg\n'*40000)[:262144])" | bb lzop | md5sum
## lzop 262145 bytes
python3 -c "import sys; sys.stdout.buffer.write((b'abcdefg\n'*40000)[:262145])" | bb lzop | md5sum
## lzop far matches beyond 16k
python3 -c "
import random,sys
r=random.Random(3)
a=bytes(r.getrandbits(8) for _ in range(20000))
sys.stdout.buffer.write(a+b'--'+a+b'--'+a[:5000])" | bb lzop | md5sum
## lzop far matches beyond 48k
python3 -c "
import random,sys
r=random.Random(4)
a=bytes(r.getrandbits(8) for _ in range(60000))
sys.stdout.buffer.write(a+a[:30000])" | bb lzop | md5sum
## lzop binary data all bytes
python3 -c "import sys; sys.stdout.buffer.write(bytes(range(256))*50)" | bb lzop | md5sum
## lzop -1 binary data
python3 -c "import sys; sys.stdout.buffer.write(bytes(range(256))*50)" | bb lzop -1 | md5sum
## lzop file removes source, adds .lzo
seq 1 1000 > f; bb lzop f; echo "rc=$?"; ls; md5sum f.lzo
## lzop -k keeps the source
seq 1 1000 > f; bb lzop -k f; echo "rc=$?"; ls; md5sum f.lzo
## lzop -c file to stdout keeps source
seq 1 1000 > f; bb lzop -c f | md5sum; ls
## lzop -c two files
seq 1 100 > a; seq 1 200 > b; bb lzop -c a b | md5sum; ls
## lzop two files
seq 1 100 > a; seq 1 200 > b; bb lzop a b; echo "rc=$?"; ls; md5sum a.lzo b.lzo
## lzop output exists
seq 1 100 > f; echo old > f.lzo; bb lzop f; echo "rc=$?"; ls; cat f.lzo
## lzop -f overwrites output
seq 1 100 > f; echo old > f.lzo; bb lzop -f f; echo "rc=$?"; ls; md5sum f.lzo
## lzop missing file
bb lzop nofile; echo "rc=$?"
## lzop missing then good
seq 1 100 > g; bb lzop nofile g; echo "rc=$?"; ls
## lzop - means stdin
printf 'data\n' | bb lzop - | md5sum
## lzop -v verbose
seq 1 1000 > f; bb lzop -v f; echo "rc=$?"; ls
## lzop -q
seq 1 1000 > f; bb lzop -q f; echo "rc=$?"; ls
## lzop -U accepted
seq 1 1000 > f; bb lzop -U f; echo "rc=$?"; ls
## lzop -7 not compiled
seq 1 100 | bb lzop -7; echo "rc=$?"
## lzop -8 not compiled
seq 1 100 | bb lzop -8; echo "rc=$?"
## lzop -9 not compiled
seq 1 100 | bb lzop -9; echo "rc=$?"
## lzop bad option
seq 1 10 | bb lzop -x; echo "rc=$?"
## lzop file mode preserved
seq 1 100 > f; chmod 600 f; bb lzop f; ls -l f.lzo | cut -c1-10
## lzop -d roundtrip stdin
seq 1 5000 | bb lzop | bb lzop -d | md5sum
## lzop -d roundtrip multi-block
python3 -c "
import sys
for i in range(100000): sys.stdout.write('line %d of some text %d\n' % (i, i*7))" > big; bb lzop -c big | bb lzop -dc | cmp - big; echo "rc=$?"
## lzop -d roundtrip -1
python3 -c "
import sys
for i in range(100000): sys.stdout.write('line %d of some text %d\n' % (i, i*7))" > big; bb lzop -1c big | bb lzop -dc | cmp - big; echo "rc=$?"
## lzop -d roundtrip -C
seq 1 20000 | bb lzop -C | bb lzop -d | md5sum
## lzop -d roundtrip -F
seq 1 20000 | bb lzop -F | bb lzop -d | md5sum
## lzop -d roundtrip incompressible
python3 -c "
import random,sys
r=random.Random(9); sys.stdout.buffer.write(bytes(r.getrandbits(8) for _ in range(9000)))" > r; bb lzop -c r | bb lzop -dc | cmp - r; echo "rc=$?"
## lzop -d roundtrip empty
: | bb lzop | bb lzop -d | wc -c
## lzop -d file strips .lzo
seq 1 100 > f; bb lzop f; bb lzop -d f.lzo; echo "rc=$?"; ls; md5sum f
## lzop -d keeps with -k
seq 1 100 > f; bb lzop f; bb lzop -dk f.lzo; echo "rc=$?"; ls
## lzop -d unknown suffix appends .out
seq 1 100 | bb lzop > f.bad; bb lzop -d f.bad; echo "rc=$?"; ls; md5sum f.bad.out
## lzop -d no extension
seq 1 100 | bb lzop > f; bb lzop -d f; echo "rc=$?"; ls
## lzop -d output exists
seq 1 100 > f; bb lzop f; echo old > f; bb lzop -d f.lzo; echo "rc=$?"; ls; cat f
## lzop -d -f overwrites
seq 1 100 > f; bb lzop f; echo old > f; bb lzop -df f.lzo; echo "rc=$?"; ls; md5sum f
## lzop -dc file
seq 1 100 > f; bb lzop f; bb lzop -dc f.lzo | md5sum; ls
## lzop -t good
seq 1 100 > f; bb lzop f; bb lzop -t f.lzo; echo "rc=$?"; ls
## lzop -t stdin
seq 1 100 | bb lzop | bb lzop -t; echo "rc=$?"
## lzop -dt
seq 1 100 | bb lzop | bb lzop -dt; echo "rc=$?"
## lzop -d missing file
bb lzop -d nofile.lzo; echo "rc=$?"
## lzop -d not lzop data
printf 'this is not lzop data at all, really\n' | bb lzop -d; echo "rc=$?"
## lzop -d not lzop data file
printf 'this is not lzop data at all, really\n' > f.lzo; bb lzop -d f.lzo; echo "rc=$?"; ls
## lzop -d empty input
: | bb lzop -d; echo "rc=$?"
## lzop -d short magic
printf '\x89LZO' | bb lzop -d; echo "rc=$?"
## lzop -d truncated header
seq 1 100 | bb lzop | head -c 20 | bb lzop -d; echo "rc=$?"
## lzop -d truncated after header
seq 1 100 | bb lzop | head -c 40 | bb lzop -d | wc -c; echo "rc=${PIPESTATUS[3]}"
## lzop -d truncated body
seq 1 20000 | bb lzop | head -c 5000 | bb lzop -d | wc -c; echo "rc=${PIPESTATUS[3]}"
## lzop -d missing end marker
seq 1 100 | bb lzop > f.lzo; sz=$(stat -c %s f.lzo); head -c $((sz-4)) f.lzo | bb lzop -d | wc -c; echo "rc=${PIPESTATUS[1]}"
## lzop -d trailing garbage ignored
seq 1 100 | bb lzop > f.lzo; printf 'garbage' >> f.lzo; bb lzop -dc f.lzo | md5sum; echo "rc=${PIPESTATUS[0]}"
## lzop -d corrupt header checksum
seq 1 100 | bb lzop > f.lzo; printf '\x55' | dd of=f.lzo bs=1 seek=40 conv=notrunc 2>/dev/null; bb lzop -dc f.lzo; echo "rc=$?"
## lzop -d corrupt header byte
seq 1 100 | bb lzop > f.lzo; printf '\x55' | dd of=f.lzo bs=1 seek=20 conv=notrunc 2>/dev/null; bb lzop -dc f.lzo; echo "rc=$?"
## lzop -d corrupt body adler
seq 1 20000 | bb lzop > f.lzo; printf '\x55' | dd of=f.lzo bs=1 seek=200 conv=notrunc 2>/dev/null; bb lzop -dc f.lzo | wc -c; echo "rc=${PIPESTATUS[0]}"
## lzop -d corrupt body -f ignores checksums
seq 1 20000 | bb lzop > f.lzo; printf '\x55' | dd of=f.lzo bs=1 seek=200 conv=notrunc 2>/dev/null; bb lzop -dcf f.lzo | md5sum; echo "rc=${PIPESTATUS[0]}"
## lzop -d corrupt stored adler
seq 1 20000 | bb lzop > f.lzo; printf '\x55' | dd of=f.lzo bs=1 seek=45 conv=notrunc 2>/dev/null; bb lzop -dc f.lzo | wc -c; echo "rc=${PIPESTATUS[0]}"
## lzop -d corrupt -C compressed adler
seq 1 20000 | bb lzop -C > f.lzo; printf '\x55' | dd of=f.lzo bs=1 seek=50 conv=notrunc 2>/dev/null; bb lzop -dc f.lzo | wc -c; echo "rc=${PIPESTATUS[0]}"
## lzop -d each corrupted byte of a small file
seq 1 30 | bb lzop > f.lzo; n=$(stat -c %s f.lzo); for i in $(seq 0 $((n-1))); do cp f.lzo g.lzo; printf '\xa5' | dd of=g.lzo bs=1 seek=$i conv=notrunc 2>/dev/null; echo "byte $i: $(bb lzop -dc g.lzo 2>&1 | od -An -tx1 | md5sum | cut -c1-8) $(bb lzop -dc g.lzo >/dev/null 2>&1; echo $?)"; done
## lzop -d each corrupted byte of a small file with -f
seq 1 30 | bb lzop > f.lzo; n=$(stat -c %s f.lzo); for i in $(seq 0 $((n-1))); do cp f.lzo g.lzo; printf '\xa5' | dd of=g.lzo bs=1 seek=$i conv=notrunc 2>/dev/null; echo "byte $i: $(bb lzop -dcf g.lzo 2>&1 | od -An -tx1 | md5sum | cut -c1-8) $(bb lzop -dcf g.lzo >/dev/null 2>&1; echo $?)"; done
## lzop -d each corrupted byte of -C file with -f
seq 1 2000 | bb lzop -C > f.lzo; for i in $(seq 40 8 700); do cp f.lzo g.lzo; printf '\xa5' | dd of=g.lzo bs=1 seek=$i conv=notrunc 2>/dev/null; echo "byte $i: $(bb lzop -dcf g.lzo 2>&1 | od -An -tx1 | md5sum | cut -c1-8) $(bb lzop -dcf g.lzo >/dev/null 2>&1; echo $?)"; done
## lzop -d zeroed bytes in body -f
seq 1 5000 | bb lzop -F > f.lzo; for i in $(seq 40 15 600); do cp f.lzo g.lzo; printf '\x00\x00\x00' | dd of=g.lzo bs=1 seek=$i conv=notrunc 2>/dev/null; echo "z $i: $(bb lzop -dc g.lzo 2>&1 | od -An -tx1 | md5sum | cut -c1-8) $(bb lzop -dc g.lzo >/dev/null 2>&1; echo $?)"; done
## lzop -d ff bytes in body -F
seq 1 5000 | bb lzop -F > f.lzo; for i in $(seq 40 15 600); do cp f.lzo g.lzo; printf '\xff\xff\xff' | dd of=g.lzo bs=1 seek=$i conv=notrunc 2>/dev/null; echo "f $i: $(bb lzop -dc g.lzo 2>&1 | od -An -tx1 | md5sum | cut -c1-8) $(bb lzop -dc g.lzo >/dev/null 2>&1; echo $?)"; done
## lzop -d hand-built: version too old
python3 - <<'PY'
import struct, zlib, sys
magic=b'\x89LZO\0\r\n\x1a\n'
def hdr(version=0x1010, lib=0x2030, need=0x0940, method=1, level=5, flags=0x03000001, mode=0o100644, mtime=0, gmt=0, name=b'', extra=None):
    h=struct.pack('>HHHBBIIIIB', version, lib, need, method, level, flags, mode, mtime, gmt, len(name))+name
    ad=zlib.adler32(h)&0xffffffff
    out=h+struct.pack('>I', ad)
    return out
def blk(data, flags=0x03000001):
    return struct.pack('>II', len(data), len(data))+(struct.pack('>I', zlib.adler32(data)&0xffffffff) if flags&1 else b'')+data
def put(name, b): open(name,'wb').write(b)
flags=0x03000001
put('v0.lzo', magic+hdr(version=0x0900)+blk(b'hi\n')+b'\0\0\0\0')
put('n0.lzo', magic+hdr(need=0x0900)+blk(b'hi\n')+b'\0\0\0\0')
put('n1.lzo', magic+hdr(need=0x1011)+blk(b'hi\n')+b'\0\0\0\0')
put('m0.lzo', magic+hdr(method=0)+blk(b'hi\n')+b'\0\0\0\0')
put('m1.lzo', magic+hdr(method=1, level=0)+blk(b'hi\n')+b'\0\0\0\0')
put('m2.lzo', magic+hdr(method=2, level=0)+blk(b'hi\n')+b'\0\0\0\0')
put('m3.lzo', magic+hdr(method=3, level=0)+blk(b'hi\n')+b'\0\0\0\0')
put('m4.lzo', magic+hdr(method=4)+blk(b'hi\n')+b'\0\0\0\0')
put('l10.lzo', magic+hdr(level=10)+blk(b'hi\n')+b'\0\0\0\0')
put('filt.lzo', magic+hdr(flags=0x03000001|0x800)+blk(b'hi\n')+b'\0\0\0\0')
put('res.lzo', magic+hdr(flags=0x03000001|0x4000)+blk(b'hi\n')+b'\0\0\0\0')
put('name.lzo', magic+hdr(name=b'orig.txt')+blk(b'hi\n')+b'\0\0\0\0')
put('ok.lzo', magic+hdr()+blk(b'hi\n')+b'\0\0\0\0')
# header crc32 flag
def hdrc(flags, name=b''):
    h=struct.pack('>HHHBBIIIIB', 0x1010, 0x2030, 0x0940, 1, 5, flags, 0o100644, 0, 0, len(name))+name
    return h+struct.pack('>I', zlib.crc32(h)&0xffffffff)
put('hc.lzo', magic+hdrc(0x03000001|0x1000)+blk(b'hi\n')+b'\0\0\0\0')
# crc32 data flag
fl=0x03000000|0x100
d=b'crc data\n'
put('dcrc.lzo', magic+hdrc(fl)+struct.pack('>III', len(d), len(d), zlib.crc32(d)&0xffffffff)+d+b'\0\0\0\0')
bad=struct.pack('>III', len(d), len(d), (zlib.crc32(d)+1)&0xffffffff)+d
put('dcrcbad.lzo', magic+hdrc(fl)+bad+b'\0\0\0\0')
# no checksums
put('nock.lzo', magic+hdrc(0x03000000)+struct.pack('>II', len(d), len(d))+d+b'\0\0\0\0')
# extra field
fl=0x03000001|0x40
h=struct.pack('>HHHBBIIIIB', 0x1010, 0x2030, 0x0940, 1, 5, fl, 0o100644, 0, 0, 0)
x=h+struct.pack('>I', zlib.adler32(h)&0xffffffff)
ex=struct.pack('>I', 3)+b'abc'
x+=ex+struct.pack('>I', zlib.adler32(ex)&0xffffffff)
put('extra.lzo', magic+x+blk(b'hi\n')+b'\0\0\0\0')
x=h+struct.pack('>I', zlib.adler32(h)&0xffffffff)+ex+struct.pack('>I', 12345)
put('extrabad.lzo', magic+x+blk(b'hi\n')+b'\0\0\0\0')
# srcLen > dstLen, zero srcLen, huge dstLen
put('big.lzo', magic+hdr()+struct.pack('>II', 3, 10)+b'x'*14+b'\0\0\0\0')
put('src0.lzo', magic+hdr()+struct.pack('>II', 10, 0)+b'\0\0\0\0')
put('huge.lzo', magic+hdr()+struct.pack('>II', 0x7fffffff, 5)+b'\0'*20)
put('huge2.lzo', magic+hdr()+struct.pack('>II', 0x4000001, 5)+b'\0'*20)
put('edge.lzo', magic+hdr()+struct.pack('>II', 0x4000000, 0x4000000)[:4]+struct.pack('>I', 3)+b'\0'*20)
PY
for f in v0 n0 n1 m0 m1 m2 m3 m4 l10 filt res name ok hc dcrc dcrcbad nock extra extrabad big src0 huge huge2 edge; do echo "== $f"; bb lzop -dc $f.lzo | od -An -c; echo "rc=${PIPESTATUS[0]}"; done
## lzop -d hand-built compressed stream with literal and matches
python3 - <<'PY'
import struct, zlib
magic=b'\x89LZO\0\r\n\x1a\n'
h=struct.pack('>HHHBBIIIIB', 0x1010, 0x2030, 0x0940, 1, 5, 0x03000001, 0o100644, 0, 0, 0)
hh=h+struct.pack('>I', zlib.adler32(h)&0xffffffff)
def mk(name, raw, comp, dst=None, adler=None):
    dst = len(raw) if dst is None else dst
    ad = zlib.adler32(raw)&0xffffffff if adler is None else adler
    open(name,'wb').write(magic+hh+struct.pack('>III', dst, len(comp), ad)+comp+b'\0\0\0\0')
eof=bytes([0x11,0,0])
# literal 'abcd' (17+4), M3 match len 33 off 4, eof
raw=b'abcd'+b'abcd'*8+b'a'
mk('m3.lzo', raw, bytes([21])+b'abcd'+bytes([0x3f,12,0])+eof)
# M2 matches (t>=64): length 8, offset 4, ten times
mk('m2.lzo', b'abcd'+b'abcd'*20, bytes([21])+b'abcd'+bytes([0xec,0])*10+eof)
# lookbehind overrun: offset 100 with 4 bytes of output
mk('lb.lzo', b'abcd'+b'x'*33, bytes([21])+b'abcd'+bytes([0x3f,(99&63)<<2,99>>6])+eof)
# truncated compressed data
mk('trunc.lzo', b'hello world'*10, bytes([17+11])+b'hello wor')
# no EOF marker
mk('noeof.lzo', b'abcd'+b'abcd'*8+b'a', bytes([21])+b'abcd'+bytes([0x3f,12,0]))
# bytes after the EOF marker
mk('extra.lzo', b'abcd'+b'abcd'*8+b'a', bytes([21])+b'abcd'+bytes([0x3f,12,0])+eof+b'\x09\x09')
# wrong output length
mk('badlen.lzo', b'abcd'+b'abcd'*8+b'a'+b'b', bytes([21])+b'abcd'+bytes([0x3f,12,0])+eof)
# long literal run: first byte 0, then length-18
lit=bytes(range(65,91))*3
mk('longlit.lzo', lit+(lit[-4:]*9)[:33], bytes([0, len(lit)-18])+lit+bytes([0x3f,12,0])+eof)
# literal run of 300 (0, then 255+..)
lit=bytes((i*7)%251 for i in range(300))
mk('longlit2.lzo', lit+(lit[-4:]*9)[:33], bytes([0,0,300-18-255])+lit+bytes([0x3f,12,0])+eof)
# match followed by 1..3 literals (state in low bits of the last offset byte)
mk('lits.lzo', b'abcd'+b'abcd'*8+b'a'+b'XYZ', bytes([21])+b'abcd'+bytes([0x3f,12|3,0])+b'XYZ'+eof)
PY
for f in m3 m2 lb trunc noeof extra badlen longlit longlit2 lits; do echo "== $f"; bb lzop -dc $f.lzo | od -An -c; echo "rc=${PIPESTATUS[0]}"; done
## lzop options combined -dkc
seq 1 100 | bb lzop | bb lzop -dkc | md5sum
## lzop -c with stdin and file
seq 1 100 > f; seq 1 50 | bb lzop -c - f | md5sum
## lzop output is not terminal check skipped for -f stdin
seq 1 10 | bb lzop -f | md5sum
## lzop mtime of source after -d unchanged name
seq 1 100 > f; touch -d '2001-02-03 04:05:06' f; bb lzop -k f; bb lzop -dkc f.lzo | md5sum; stat -c %Y f
## lzop -d file with .lzo only
seq 1 10 | bb lzop > .lzo; bb lzop -d .lzo; echo "rc=$?"; ls -A
## lzop -d name with dots
seq 1 10 | bb lzop > a.b.lzo; bb lzop -d a.b.lzo; echo "rc=$?"; ls
## lzop file name with trailing dot lzo uppercase
seq 1 10 | bb lzop > a.LZO; bb lzop -d a.LZO; echo "rc=$?"; ls
## lzop a directory
mkdir d; bb lzop d; echo "rc=$?"; ls
## lzop read-protected file
seq 1 10 > f; chmod 000 f; bb lzop f; echo "rc=$?"; chmod 644 f; ls
