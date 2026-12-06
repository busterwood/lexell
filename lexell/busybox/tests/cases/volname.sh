## volname default device is missing
bb volname
echo "rc=$?"

## volname reads the name at offset 32808
dd if=/dev/zero of=iso bs=1 count=32840 status=none
printf 'MYVOL' | dd of=iso bs=1 seek=32808 conv=notrunc status=none
bb volname iso | od -c

## volname trailing spaces are padded, not trimmed
dd if=/dev/zero of=iso bs=1 count=32840 status=none
printf 'A B ' | dd of=iso bs=1 seek=32808 conv=notrunc status=none
bb volname iso | od -c

## volname a full 32-byte name
dd if=/dev/zero of=iso bs=1 count=32840 status=none
printf '0123456789abcdefghijklmnopqrstuv' | dd of=iso bs=1 seek=32808 conv=notrunc status=none
bb volname iso

## volname a name cut short by a NUL
dd if=/dev/zero of=iso bs=1 count=32840 status=none
printf 'AB\000CD' | dd of=iso bs=1 seek=32808 conv=notrunc status=none
bb volname iso | od -c

## volname short file
printf 'hello\n' > small
bb volname small
echo "rc=$?"

## volname missing file
bb volname nope
echo "rc=$?"

## volname a directory
mkdir d
bb volname d
echo "rc=$?"

## volname two operands is usage
bb volname a b
echo "rc=$?"

## volname --help
bb volname --help
echo "rc=$?"
