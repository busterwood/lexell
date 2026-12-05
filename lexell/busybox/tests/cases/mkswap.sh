## mkswap on a file (uuid masked)
truncate -s 256k img
bb mkswap img | sed -E 's/^UUID=.*/UUID=X/'; echo "rc=${PIPESTATUS[0]}"
dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null
od -An -tx1 -N64 -j1024 img; od -An -c -j4086 -N10 img
## mkswap prints a well formed uuid
truncate -s 128k img
bb mkswap img | sed -n 2p | grep -cE '^UUID=[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
## mkswap uuid is stored in the header
truncate -s 128k img
bb mkswap img | sed -n 2p | sed 's/UUID=//; s/-//g' > u
od -An -tx1 -N16 -j1036 img | tr -d ' \n' > v; echo >> v
cmp u v && echo same
## mkswap -L label
truncate -s 128k img
bb mkswap -L mylabel img >/dev/null
od -An -c -j1052 -N16 img
## mkswap -L long label is truncated to 15 characters
truncate -s 128k img
bb mkswap -L 0123456789abcdefXYZ img >/dev/null
od -An -c -j1052 -N16 img
## mkswap -L empty label
truncate -s 128k img
bb mkswap -L "" img >/dev/null; od -An -c -j1052 -N16 img
## mkswap size operand grows the file
: > img
bb mkswap img 200 | sed -E 's/^UUID=.*/UUID=X/'; echo "rc=${PIPESTATUS[0]}"; stat -c %s img
## mkswap size operand on a larger file keeps the size
truncate -s 1m img
bb mkswap img 100 | sed -E 's/^UUID=.*/UUID=X/'; stat -c %s img
## mkswap size operand too small
: > img
bb mkswap img 4; echo "rc=$?"; stat -c %s img
## mkswap size operand 8 is the minimum
: > img
bb mkswap img 8 | sed -E 's/^UUID=.*/UUID=X/'; echo "rc=${PIPESTATUS[0]}"; stat -c %s img
## mkswap size operand bad number
: > img
bb mkswap img abc; echo "rc=$?"
## mkswap size operand negative
: > img
bb mkswap img -5; echo "rc=$?"
## mkswap size operand huge
: > img
bb mkswap img 9223372036854775807; echo "rc=$?"
## mkswap size operand overflow
: > img
bb mkswap img 99999999999999999999999; echo "rc=$?"
## mkswap file too small
truncate -s 4k img
bb mkswap img; echo "rc=$?"
## mkswap empty file
: > img
bb mkswap img; echo "rc=$?"
## mkswap exactly two pages
truncate -s 8k img
bb mkswap img | sed -E 's/^UUID=.*/UUID=X/'; echo "rc=${PIPESTATUS[0]}"
## mkswap erases an old signature
truncate -s 128k img
printf 'MSDOS5.0 FAT signature here' | dd of=img conv=notrunc 2>/dev/null
printf '\x55\xaa' | dd of=img bs=1 seek=510 conv=notrunc 2>/dev/null
bb mkswap img >/dev/null
od -An -tx1 -N32 img; od -An -tx1 -j508 -N4 img
## mkswap odd sized file
truncate -s 100001 img
bb mkswap img | sed -E 's/^UUID=.*/UUID=X/'; echo "rc=$?"
## mkswap missing file
bb mkswap nofile; echo "rc=$?"
## mkswap no arguments
bb mkswap; echo "rc=$?"
## mkswap bad option
bb mkswap -x img; echo "rc=$?"
## mkswap --help
bb mkswap --help 2>&1 | head -3
## mkswap directory
mkdir d
bb mkswap d; echo "rc=$?"
## mkswap read only file
truncate -s 64k img; chmod 444 img
bb mkswap img; echo "rc=$?"
## mkswap pagesize position of signature
truncate -s 64k img
bb mkswap img >/dev/null
dd if=/dev/zero of=img bs=1 seek=1036 count=16 conv=notrunc 2>/dev/null
od -An -c -j4086 -N10 img; od -An -tx1 -j0 -N4 img; md5sum < img
## mkswap with sizes in kb
: > img
bb mkswap img 64 | sed -E 's/^UUID=.*/UUID=X/'; stat -c %s img
## mkswap second operand ignored extras
: > img
bb mkswap img 64 extra | sed -E 's/^UUID=.*/UUID=X/'; stat -c %s img
## mkswap on /dev/null
bb mkswap /dev/null; echo "rc=$?"
## mkswap on a fifo [timeout=5]
mkfifo ff
timeout 2 "$BB_LINKS/mkswap" ff; echo "rc=$?"
