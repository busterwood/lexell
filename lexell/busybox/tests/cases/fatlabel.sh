## fatlabel --help
bb fatlabel --help
echo "rc=$?"

## fatlabel with no operands is usage
bb fatlabel
echo "rc=$?"

## fatlabel with three operands is usage
bb fatlabel a b c
echo "rc=$?"

## fatlabel shows the label mkfs wrote
truncate -s 33M a.img
mkfs.vfat -F 32 a.img 2>/dev/null
dd if=/dev/zero of=a.img bs=1 seek=67 count=4 conv=notrunc status=none
dd if=/dev/zero of=a.img bs=1 seek=3139 count=4 conv=notrunc status=none
bb fatlabel a.img
echo "rc=$?"

## fatlabel sets and reads back a label
truncate -s 33M a.img
mkfs.vfat -F 32 a.img 2>/dev/null
dd if=/dev/zero of=a.img bs=1 seek=67 count=4 conv=notrunc status=none
dd if=/dev/zero of=a.img bs=1 seek=3139 count=4 conv=notrunc status=none
bb fatlabel a.img HELLO
echo "rc=$?"
bb fatlabel a.img

## fatlabel truncates a long label to 11 bytes and pads
truncate -s 33M a.img
mkfs.vfat -F 32 a.img 2>/dev/null
dd if=/dev/zero of=a.img bs=1 seek=67 count=4 conv=notrunc status=none
dd if=/dev/zero of=a.img bs=1 seek=3139 count=4 conv=notrunc status=none
bb fatlabel a.img 0123456789ABCDEFGHI
echo "rc=$?"
bb fatlabel a.img | od -c

## fatlabel a label of spaces prints nothing
truncate -s 33M a.img
mkfs.vfat -F 32 a.img 2>/dev/null
dd if=/dev/zero of=a.img bs=1 seek=67 count=4 conv=notrunc status=none
dd if=/dev/zero of=a.img bs=1 seek=3139 count=4 conv=notrunc status=none
bb fatlabel a.img '   '
echo "rc=$?"
bb fatlabel a.img | od -c

## fatlabel an empty label
truncate -s 33M a.img
mkfs.vfat -F 32 a.img 2>/dev/null
dd if=/dev/zero of=a.img bs=1 seek=67 count=4 conv=notrunc status=none
dd if=/dev/zero of=a.img bs=1 seek=3139 count=4 conv=notrunc status=none
bb fatlabel a.img ''
echo "rc=$?"
bb fatlabel a.img | od -c

## fatlabel label with a space inside
truncate -s 33M a.img
mkfs.vfat -F 32 a.img 2>/dev/null
dd if=/dev/zero of=a.img bs=1 seek=67 count=4 conv=notrunc status=none
dd if=/dev/zero of=a.img bs=1 seek=3139 count=4 conv=notrunc status=none
bb fatlabel a.img 'A B'
bb fatlabel a.img

## fatlabel with backup boot sector disabled
truncate -s 33M a.img
mkfs.vfat -F 32 a.img 2>/dev/null
dd if=/dev/zero of=a.img bs=1 seek=67 count=4 conv=notrunc status=none
dd if=/dev/zero of=a.img bs=1 seek=3139 count=4 conv=notrunc status=none
printf '\000\000' | dd of=a.img bs=1 seek=50 conv=notrunc status=none
bb fatlabel a.img NOCPY
echo "rc=$?"
bb fatlabel a.img

## fatlabel backup boot sector mismatch
truncate -s 33M a.img
mkfs.vfat -F 32 a.img 2>/dev/null
dd if=/dev/zero of=a.img bs=1 seek=67 count=4 conv=notrunc status=none
dd if=/dev/zero of=a.img bs=1 seek=3139 count=4 conv=notrunc status=none
printf 'Z' | dd of=a.img bs=1 seek=3139 conv=notrunc status=none
bb fatlabel a.img
echo "rc=$?"

## fatlabel backup boot sector mismatch, value written anyway no
truncate -s 33M a.img
mkfs.vfat -F 32 a.img 2>/dev/null
dd if=/dev/zero of=a.img bs=1 seek=67 count=4 conv=notrunc status=none
dd if=/dev/zero of=a.img bs=1 seek=3139 count=4 conv=notrunc status=none
printf 'Z' | dd of=a.img bs=1 seek=3139 conv=notrunc status=none
bb fatlabel a.img X
echo "rc=$?"

## fatlabel mounted-now bit differs from the backup copy
truncate -s 33M a.img
mkfs.vfat -F 32 a.img 2>/dev/null
dd if=/dev/zero of=a.img bs=1 seek=67 count=4 conv=notrunc status=none
dd if=/dev/zero of=a.img bs=1 seek=3139 count=4 conv=notrunc status=none
printf '\001' | dd of=a.img bs=1 seek=65 conv=notrunc status=none
bb fatlabel a.img
echo "rc=$?"

## fatlabel a plain file is not FAT32
printf 'x' > plain
bb fatlabel plain
echo "rc=$?"

## fatlabel an empty file is short
: > empty
bb fatlabel empty
echo "rc=$?"

## fatlabel a zeroed 512-byte sector is not FAT32
dd if=/dev/zero of=zero.img bs=512 count=1 status=none
bb fatlabel zero.img
echo "rc=$?"

## fatlabel a FAT12 image is not FAT32
truncate -s 2M f12.img
mkfs.vfat -F 12 f12.img 2>/dev/null
dd if=/dev/zero of=f12.img bs=1 seek=39 count=4 conv=notrunc status=none
bb fatlabel f12.img
echo "rc=$?"

## fatlabel a FAT16 image is not FAT32
truncate -s 8M f16.img
mkfs.vfat -F 16 f16.img 2>/dev/null
dd if=/dev/zero of=f16.img bs=1 seek=39 count=4 conv=notrunc status=none
bb fatlabel f16.img
echo "rc=$?"

## fatlabel missing file
bb fatlabel nope
echo "rc=$?"

## fatlabel a directory
mkdir d
bb fatlabel d
echo "rc=$?"

## fatlabel cannot write a read-only image
truncate -s 33M a.img
mkfs.vfat -F 32 a.img 2>/dev/null
dd if=/dev/zero of=a.img bs=1 seek=67 count=4 conv=notrunc status=none
dd if=/dev/zero of=a.img bs=1 seek=3139 count=4 conv=notrunc status=none
chmod 444 a.img
bb fatlabel a.img RO
echo "rc=$?"
chmod 644 a.img

## fatlabel bad option
bb fatlabel -Z a.img
echo "rc=$?"
