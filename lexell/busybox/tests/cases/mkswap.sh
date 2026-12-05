## mkswap on a file (uuid masked)
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
truncate -s 256k img
bb mkswap img | sed -E 's/^UUID=.*/UUID=X/'; echo "rc=${PIPESTATUS[0]}"
dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null
od -An -tx1 -N64 -j1024 img; od -An -c -j4086 -N10 img
zu
## mkswap prints a well formed uuid
truncate -s 128k img
bb mkswap img | sed -n 2p | grep -cE '^UUID=[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
rm -f img
## mkswap uuid is stored in the header
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
truncate -s 128k img
bb mkswap img | sed -n 2p | sed 's/UUID=//; s/-//g' > u
od -An -tx1 -N16 -j1036 img | tr -d ' \n' > v; echo >> v
cmp u v && echo same
zu; rm -f u v
## mkswap -L label
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
truncate -s 128k img
bb mkswap -L mylabel img >/dev/null
od -An -c -j1052 -N16 img
zu
## mkswap -L long label is truncated to 15 characters
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
truncate -s 128k img
bb mkswap -L 0123456789abcdefXYZ img >/dev/null
od -An -c -j1052 -N16 img
zu
## mkswap -L empty label
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
truncate -s 128k img
bb mkswap -L "" img >/dev/null; od -An -c -j1052 -N16 img
zu
## mkswap size operand grows the file
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
: > img
bb mkswap img 200 | sed -E 's/^UUID=.*/UUID=X/'; echo "rc=${PIPESTATUS[0]}"; stat -c %s img
zu
## mkswap size operand on a larger file keeps the size
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
truncate -s 1m img
bb mkswap img 100 | sed -E 's/^UUID=.*/UUID=X/'; stat -c %s img
zu
## mkswap size operand too small
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
: > img
bb mkswap img 4; echo "rc=$?"; stat -c %s img
zu
## mkswap size operand 8 is the minimum
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
: > img
bb mkswap img 8 | sed -E 's/^UUID=.*/UUID=X/'; echo "rc=${PIPESTATUS[0]}"; stat -c %s img
zu
## mkswap size operand bad number
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
: > img
bb mkswap img abc; echo "rc=$?"
zu
## mkswap size operand negative
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
: > img
bb mkswap img -5; echo "rc=$?"
zu
## mkswap size operand huge
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
: > img
bb mkswap img 9223372036854775807; echo "rc=$?"
zu
## mkswap size operand overflow
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
: > img
bb mkswap img 99999999999999999999999; echo "rc=$?"
zu
## mkswap file too small
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
truncate -s 4k img
bb mkswap img; echo "rc=$?"
zu
## mkswap empty file
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
: > img
bb mkswap img; echo "rc=$?"
zu
## mkswap exactly two pages
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
truncate -s 8k img
bb mkswap img | sed -E 's/^UUID=.*/UUID=X/'; echo "rc=${PIPESTATUS[0]}"
zu
## mkswap erases an old signature
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
truncate -s 128k img
printf 'MSDOS5.0 FAT signature here' | dd of=img conv=notrunc 2>/dev/null
printf '\x55\xaa' | dd of=img bs=1 seek=510 conv=notrunc 2>/dev/null
bb mkswap img >/dev/null
od -An -tx1 -N32 img; od -An -tx1 -j508 -N4 img
zu
## mkswap odd sized file
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
truncate -s 100001 img
bb mkswap img | sed -E 's/^UUID=.*/UUID=X/'; echo "rc=$?"
zu
## mkswap missing file
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
bb mkswap nofile; echo "rc=$?"
zu
## mkswap no arguments
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
bb mkswap; echo "rc=$?"
zu
## mkswap bad option
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
bb mkswap -x img; echo "rc=$?"
zu
## mkswap --help
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
bb mkswap --help 2>&1 | head -3
zu
## mkswap directory
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
mkdir d
bb mkswap d; echo "rc=$?"
zu
## mkswap read only file
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
truncate -s 64k img; chmod 444 img
bb mkswap img; echo "rc=$?"
zu
## mkswap pagesize position of signature
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
truncate -s 64k img
bb mkswap img >/dev/null
dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null
od -An -c -j4086 -N10 img; od -An -tx1 -j0 -N4 img; md5sum < img
zu
## mkswap with sizes in kb
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
: > img
bb mkswap img 64 | sed -E 's/^UUID=.*/UUID=X/'; stat -c %s img
zu
## mkswap second operand ignored extras
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
: > img
bb mkswap img 64 extra | sed -E 's/^UUID=.*/UUID=X/'; stat -c %s img
zu
## mkswap on /dev/null
zu() { [ "$(stat -c %s img 2>/dev/null || echo 0)" -ge 8192 ] && dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null; }
bb mkswap /dev/null; echo "rc=$?"
zu
## mkswap on a fifo [timeout=5]
mkfifo ff
timeout 2 "$BB_LINKS/mkswap" ff; echo "rc=$?"
