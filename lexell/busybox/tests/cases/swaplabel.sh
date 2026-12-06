# swaplabel cases. A swap image is made by the port's/reference's own mkswap and
# then given a fixed UUID and (usually) no label, so the images the cases leave
# behind compare byte for byte. swaplabel reads the magic at page size - 10 and
# the UUID at 1036; -L writes the label at 1052.
mkimg() {
  truncate -s 128k "$1"
  bb mkswap "$1" >/dev/null
  printf '0123456789abcdef' | dd of="$1" bs=1 seek=1036 conv=notrunc 2>/dev/null
  dd if=/dev/zero of="$1" bs=1 seek=1052 count=16 conv=notrunc 2>/dev/null
}
## swaplabel shows the uuid and no LABEL line without a label
mkimg img
bb swaplabel img; echo "rc=$?"
## swaplabel shows a label set by mkswap -L
truncate -s 128k img
bb mkswap -L mylabel img >/dev/null
printf '0123456789abcdef' | dd of=img bs=1 seek=1036 conv=notrunc 2>/dev/null
bb swaplabel img; echo "rc=$?"
## swaplabel -L sets the label
mkimg img
bb swaplabel -L newlabel img; echo "rc=$?"
bb swaplabel img; echo "rc=$?"
od -An -c -j1052 -N16 img
## swaplabel -L on a label of exactly 15 characters stores 15 plus NUL
mkimg img
bb swaplabel -L 0123456789abcde img; echo "rc=$?"
od -An -c -j1052 -N16 img
bb swaplabel img
## swaplabel -L on a longer label fills all 16 bytes without a NUL
mkimg img
bb swaplabel -L 0123456789abcdefXYZ img; echo "rc=$?"
od -An -c -j1052 -N16 img
bb swaplabel img
## swaplabel -L with an empty label clears it
mkimg img
bb swaplabel -L old img >/dev/null
bb swaplabel -L '' img; echo "rc=$?"
od -An -c -j1052 -N16 img
bb swaplabel img
## swaplabel -L with spaces
mkimg img
bb swaplabel -L 'a b' img; echo "rc=$?"
bb swaplabel img
## swaplabel with the last of two -L options winning
mkimg img
bb swaplabel -L one -L two img; echo "rc=$?"
bb swaplabel img
## swaplabel on a file that is not a swap partition
printf 'not a swap image at all, just some bytes\n' > f
bb swaplabel f; echo "rc=$?"
## swaplabel -L on a non-swap file leaves it alone
printf 'not a swap image at all, just some bytes\n' > f
bb swaplabel -L lbl f; echo "rc=$?"
od -An -c f
## swaplabel on an empty file (short read)
: > f
bb swaplabel f; echo "rc=$?"
## swaplabel on a file without a swap signature at page size - 10
mkimg img
printf 'SWAPSPACE2' | dd of=img bs=1 seek=$(( $(getconf PAGESIZE) - 11 )) conv=notrunc 2>/dev/null
bb swaplabel img; echo "rc=$?"
## swaplabel with SWAPSPACE2 but a truncated UUID area
truncate -s 4096 f
printf 'SWAPSPACE2' | dd of=f bs=1 seek=$(( $(getconf PAGESIZE) - 10 )) conv=notrunc 2>/dev/null
bb swaplabel f; echo "rc=$?"
## swaplabel on a missing file
bb swaplabel nosuch; echo "rc=$?"
## swaplabel on a directory
mkdir d
bb swaplabel d; echo "rc=$?"
## swaplabel with no operands
bb swaplabel; echo "rc=$?"
## swaplabel with two operands
mkimg a; mkimg b
bb swaplabel a b; echo "rc=$?"
## swaplabel -L without an argument
bb swaplabel -L; echo "rc=$?"
## swaplabel with an unknown option
bb swaplabel -x img; echo "rc=$?"
## swaplabel --help
bb swaplabel --help
## swaplabel reading a read-only image
mkimg img
chmod 444 img
bb swaplabel img; echo "rc=$?"
## swaplabel -L on a read-only image cannot open it for writing
mkimg img
chmod 444 img
bb swaplabel -L lbl img; echo "rc=$?"
