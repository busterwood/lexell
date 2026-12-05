## stat no arguments
bb stat; echo "rc=$?"
## stat bad option
bb stat -Z f; echo "rc=$?"
## stat missing file
bb stat nofile; echo "rc=$?"
## stat -c missing argument
bb stat -c; echo "rc=$?"
## stat default format
echo hello > f; touch -d '2001-02-03 04:05:06.123456789 UTC' f; TZ=UTC bb stat f | sed 's/Device: .*Inode: [0-9]* /Device: X Inode: N /; /^Change/d; s/Uid: .*//'
## stat default format uid gid names
echo hello > f; bb stat f | grep '^Access: (' | sed 's/Access: ([0-9/rwx-]*)  //' | sed "s/$(id -un)/USER/; s/$(id -gn)/GROUP/"
## stat default format size blocks
head -c 5000 /dev/zero > f; bb stat f | sed -n 2p
## stat empty file
: > f; bb stat f | sed -n 2p
## stat directory
mkdir d; bb stat d | sed -n '1p;2p' | sed 's/Size: [0-9]* *Blocks: [0-9]* *IO Block: [0-9]*/SIZE/'
## stat symlink
echo x > f; ln -s f l; bb stat l | sed -n '1p;2p' | sed 's/Blocks: [0-9]* *IO Block: [0-9]*/B/'
## stat -L symlink
echo x > f; ln -s f l; bb stat -L l | sed -n '1p;2p' | sed 's/Blocks: [0-9]* *IO Block: [0-9]*/B/'
## stat dangling symlink
ln -s nowhere l; bb stat l | sed -n '1p;2p' | sed 's/Blocks: [0-9]* *IO Block: [0-9]*/B/'
## stat -L dangling symlink
ln -s nowhere l; bb stat -L l; echo "rc=$?"
## stat fifo
mkfifo p; bb stat p | sed -n 2p | sed 's/Blocks: [0-9]* *IO Block: [0-9]*/B/'
## stat char device
bb stat /dev/null | sed -n '1,4p' | sed 's/Device: .*Inode: [0-9]* *Links: /Device: X Inode: N Links: /'
## stat block-ish device type line
bb stat /dev/zero | sed -n 3p | sed 's/Device: .*Inode: [0-9]* /X /'
## stat socket
python3 -c 'import socket; s=socket.socket(socket.AF_UNIX); s.bind("sock")'; bb stat sock | sed -n 2p | sed 's/Blocks: [0-9]* *IO Block: [0-9]*/B/'
## stat -t
echo hello > f; touch -d '2001-02-03 04:05:06' f; bb stat -t f | awk '{print $1, $2, $3, $4, $5=="'$(id -u)'", $6=="'$(id -g)'", $9, $10, $11, $13, $15}'
## stat -t symlink
echo hello > f; ln -s f l; bb stat -t l | awk '{print $1, $2, $4}'
## stat -c names
echo hello > f; bb stat -c 'name=%n' f
## stat -c size
head -c 1234 /dev/zero > f; bb stat -c '%s' f
## stat -c mode
echo hello > f; chmod 640 f; bb stat -c '%a %A %f' f
## stat -c mode forms
echo hello > f; chmod 4755 f; bb stat -c '%a|%04a|%10.10A|%#a|%A' f
## stat -c type
echo hello > f; mkdir d; : > e; bb stat -c '%F' f d e /dev/null
## stat -c type of everything
mkfifo p; ln -s f l; bb stat -c '%F' p l
## stat -c links
echo hello > f; ln f g; bb stat -c '%h' f
## stat -c owner
echo hello > f; bb stat -c '%u %g' f | awk '{print ($1=="'$(id -u)'"), ($2=="'$(id -g)'")}'
## stat -c owner names
echo hello > f; bb stat -c '%U %G' f | awk '{print ($1=="'$(id -un)'"), ($2=="'$(id -gn)'")}'
## stat -c unknown owner [root]
echo hello > f; chown 54321:54322 f; bb stat -c '%u %g %U %G' f
## stat -c times
echo hello > f; touch -d '2001-02-03 04:05:06.5 UTC' f; TZ=UTC bb stat -c '%y|%Y' f
## stat -c atime
echo hello > f; touch -a -d '2001-02-03 04:05:06.25 UTC' f; TZ=UTC bb stat -c '%x|%X' f
## stat -c times other zone
echo hello > f; touch -d '2001-02-03 04:05:06 UTC' f; TZ=Asia/Kolkata bb stat -c '%y' f
## stat -c times before epoch
echo hello > f; touch -d '1960-02-03 04:05:06 UTC' f; TZ=UTC bb stat -c '%y|%Y' f
## stat -c blocks
head -c 5000 /dev/zero > f; bb stat -c '%b %B %o' f
## stat -c device numbers
bb stat -c '%t %T' /dev/null /dev/zero /dev/tty
## stat -c device number widths
bb stat -c '%5t|%-5T|%05t' /dev/null
## stat -c dev and inode
echo hello > f; bb stat -c '%d %D %i' f | awk '{print ($1 > 0), ($2 != ""), ($3 > 0)}'
## stat -c %N plain file
echo hello > f; bb stat -c '%N' f
## stat -c %N symlink
ln -s f l; bb stat -c '%N' l
## stat -c %N symlink with width
ln -s f l; bb stat -c '%20N|' l
## stat -c %N symlink target gone
ln -s "$(printf 'a%.0s' $(seq 1 100))" l; bb stat -c '%N' l | wc -c
## stat -c percent
echo x > f; bb stat -c '100%%' f
## stat -c trailing percent
echo x > f; bb stat -c 'abc%' f | od -c
## stat -c lone percent
echo x > f; bb stat -c '%' f | od -c
## stat -c percent then modifiers then end
echo x > f; bb stat -c '%5' f | od -c
## stat -c unknown specifier
echo x > f; bb stat -c '%q|%5q|%-5q|%.2q|%05q' f
## stat -c unknown uppercase
echo x > f; bb stat -c '%C|%H|%j' f
## stat -c empty format
echo x > f; bb stat -c '' f | od -c
## stat -c multiple files
echo x > f; echo yy > g; bb stat -c '%n=%s' f g
## stat -c one missing
echo x > f; bb stat -c '%n' f nofile f; echo "rc=$?"
## stat -c width on strings
echo x > f; bb stat -c '[%10n][%-10n][%.1n][%5.2n]' f
## stat -c zero flag on string
echo x > f; bb stat -c '[%010n]' f
## stat -c zero flag on numbers
echo x > f; bb stat -c '[%010s][%-010s][%010.4s]' f
## stat -c plus and space flags
echo x > f; bb stat -c '[%+s][% s][%+Y][% Y]' f
## stat -c plus on negative time
echo x > f; touch -d '1960-01-01 UTC' f; bb stat -c '[%+Y][% Y][%12Y][%-12Y][%012Y]' f
## stat -c alt flags
echo x > f; chmod 755 f; bb stat -c '[%#s][%#a][%#f][%#t]' f
## stat -c precision on numbers
echo x > f; bb stat -c '[%.5s][%.0s][%8.5s][%-8.5s|][%08.5s]' f
## stat -c precision zero on zero
: > f; bb stat -c '[%.0s][%#.0a]' f
## stat -c I flag
echo x > f; bb stat -c '[%Is][%I5s]' f
## stat -c bad modifier order
echo x > f; bb stat -c '[%5-s][%.3.3s][%-+ s]' f
## stat -c huge width
echo x > f; bb stat -c '[%99999999999s]' f | od -c
## stat -c width over limit prints nothing
echo x > f; bb stat -c '[%9999999999999999999s]' f | od -c
## stat -c escapes are not interpreted
echo x > f; bb stat -c '\n%s\t' f
## stat -c %n with percent in name
echo x > 'a%b'; bb stat -c '%n' 'a%b'
## stat -c %n with spaces
echo x > 'a b'; bb stat -c '[%n]' 'a b'
## stat -c newline in name
touch "$(printf 'a\nb')"; bb stat -c '%n' "$(printf 'a\nb')"
## stat -c %n dash name
touch ./-x; bb stat -c '%n' -- -x
## stat -c %a on dirs
mkdir d; chmod 1777 d; bb stat -c '%a %A' d
## stat -c %A symlink
ln -s f l; bb stat -c '%A' l
## stat -c %F empty directory name
bb stat -c '%n' ''; echo "rc=$?"
## stat -L -c
echo x > f; ln -s f l; bb stat -L -c '%F' l; bb stat -c '%F' l
## stat -Lt
echo x > f; ln -s f l; bb stat -Lt l | awk '{print $1, $2}'
## stat -tc (c wins)
echo x > f; bb stat -t -c '%n' f
## stat -c -t
echo x > f; bb stat -c '%n' -t f
## stat -f root
bb stat -f / | sed -n '1p;4p' | sed 's/Block size: *[0-9]*/Block size: N/'
## stat -f format lines
bb stat -f / | sed 's/[0-9][0-9]*/N/g; s/Type: .*/Type: T/; s/ID: [0-9a-fN]* /ID: I /'
## stat -f -t
bb stat -f -t / | awk '{print NF, $1}'
## stat -f proc
bb stat -f -c '%T|%t|%l' /proc
## stat -f tmpfs
bb stat -f -c '%T|%t' /dev/shm
## stat -f -c fields
bb stat -f -c '%n|%S|%s' / | sed 's/[0-9][0-9]*/N/g'
## stat -f -c all letters
bb stat -f -c '%n %i %l %t %T %s %S %b %f %a %c %d' / | awk '{print NF}'
## stat -f -c unknown letters
bb stat -f -c '%q|%C|%N|%F' / 
## stat -f missing
bb stat -f nofile; echo "rc=$?"
## stat -f file
echo x > f; bb stat -f -c '%n' f
## stat -f several
bb stat -f -c '%n' / /proc nofile /dev; echo "rc=$?"
## stat -f -c widths
bb stat -f -c '[%10n][%-10T|][%.2T]' /proc
## stat -f -c fsid
bb stat -f -c '%i' / | awk '{print ($1 ~ /^[0-9a-f]+$/)}'
## stat -f -c %T unknown type
bb stat -f -c '%T' /sys
## stat -f -L
bb stat -f -L -c '%n' /proc
## stat -f with dangling link
ln -s nowhere l; bb stat -f l; echo "rc=$?"
## stat -c %Z and %z exist
echo x > f; bb stat -c '%Z %z' f | awk '{print ($1 > 1000000000), ($2 ~ /^20/)}'
## stat directory trailing slash
mkdir d; bb stat -c '%n %F' d/
## stat symlink trailing slash
mkdir d; ln -s d l; bb stat -c '%n %F' l l/
## stat long output multiple files
echo a > f; echo b > g; bb stat f g | grep -c 'File:'
## stat output to full device
echo a > f; bb stat f > /dev/full; echo "rc=$?"
