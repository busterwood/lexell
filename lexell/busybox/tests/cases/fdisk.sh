# fdisk cases: images are sparse files made by `truncate` and the ent() helper (a table entry writer, python3).
# `w` ends in the failing BLKRRPART ioctl on an image file (rc=1 and a warning, in both).
## fdisk -l on a blank image
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
fd -l img
## fdisk -l on a tiny blank image
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 512 img
fd -l img
truncate -s 1024 img
fd -l img
## fdisk -l on a one byte short image
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 511 img
fd -l img
## fdisk -l on an empty file
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
: > img
fd -l img
## fdisk -l on a missing file
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
fd -l nothere
fd -l nothere nothere2
## fdisk -l on a directory
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
mkdir d
fd -l d
## fdisk -l on an unreadable file
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 1M img; chmod 000 img
fd -l img
## fdisk -l on the upstream testsuite image
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
echo H4sIAAAAAAAC/+3ZOw7CMBAE0A1gQjYfXwFukBT8DkJByQ0QoqGm4C6ckklo3CHTrXZGssZuUsR+LhIRxmIer8157JkEiVJg1v3xlNObb9J25vLEGPe/mNYLnIeAUyHT+L3/18vtvu63yvbZFGQ7Af5D4n+JVYlbIM//Ttk+m4Jsp4T/MvG/gv8Kt0Ce/72yfTYF2U4F/1XiX+G/xi2Q5/+gbJ9NQbZTw3+d+G/gvxXN9H9Uts+mINtp4b9N/HfT9+Amz//QK9tnU5DtRPiPif/c/z/fczAo22dTkO98ADq41VEAIAAA | base64 -d | gunzip > img
fd -l img
fd -lu img
## fdisk -l -u -C -H -S geometry options
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
echo H4sIAAAAAAAC/+3ZOw7CMBAE0A1gQjYfXwFukBT8DkJByQ0QoqGm4C6ckklo3CHTrXZGssZuUsR+LhIRxmIer8157JkEiVJg1v3xlNObb9J25vLEGPe/mNYLnIeAUyHT+L3/18vtvu63yvbZFGQ7Af5D4n+JVYlbIM//Ttk+m4Jsp4T/MvG/gv8Kt0Ce/72yfTYF2U4F/1XiX+G/xi2Q5/+gbJ9NQbZTw3+d+G/gvxXN9H9Uts+mINtp4b9N/HfT9+Amz//QK9tnU5DtRPiPif/c/z/fczAo22dTkO98ADq41VEAIAAA | base64 -d | gunzip > img
fd -l -u -H 4 -S 8 img
fd -l -C 7 -H 255 -S 63 img
fd -l -H 300 img
fd -l -S 64 img
fd -l -H 0 -S 0 img
## fdisk -l lists several images in order
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 3M a b
ent a 0 0 80 83 1 4000
ent b 0 0 00 82 63 2000
fd -l a nothere b
## fdisk -l shows boot flags, types and sizes
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 4T img
ent img 0 0 80 83 2048 20480
ent img 0 1 00 82 22528 1048576
ent img 0 2 01 0b 1071104 4194304
ent img 0 3 7f ee 5265408 4294967295
fd -l img
## fdisk -l shows every size suffix
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 4T img
for sz in 1 2 99 100 199 200 1000 199999 200000 2000000 2147483648 4294967295; do ent img 0 0 00 83 1 $sz; fd -l img | tail -3 | head -1; done
## fdisk -l names partitions of a device ending in a digit
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 3M img1
ent img1 0 0 00 83 1 100
fd -l img1
mkdir d; truncate -s 3M d/longer-image-name.img9
ent d/longer-image-name.img9 0 0 80 07 1 100
fd -l d/longer-image-name.img9
## fdisk -l unknown partition types
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 3M img
for t in 00 01 04 05 06 07 0a 0b 0c 0e 0f 11 12 14 16 17 1b 1c 1e 3c 41 42 63 80 81 82 83 84 85 86 87 8e 9f a0 a5 a6 a8 a9 ab af b7 b8 be eb ee ef f0 f2 f8 fd 02 ff 2a; do ent img 0 0 00 $t 1 100; fd -l img | tail -1; done
## fdisk -l warns about physical and logical CHS mismatch
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 83 2048 4000 0 0 1 1 1 1
ent img 0 1 00 83 8048 4000 5 3 20 6 7 9
fd -l img
fd -lu img
## fdisk -l tells unordered partitions
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 83 10000 4000
ent img 0 1 00 83 2000 4000
ent img 0 2 00 83 20000 4000
ent img 0 3 00 83 500 40
fd -l img
## fdisk -l with an extended chain
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 83 63 1000
ent img 0 1 00 05 2048 20000
ent img 2048 0 00 83 63 1000
ent img 2048 1 00 05 2000 5000
ent img 4048 0 00 82 63 1000
ent img 4048 1 00 05 4000 4000
ent img 8048 0 00 83 63 1000
fd -l img
fd -lu img
## fdisk -l extended chain with a bad link (beyond the image)
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 1M img
ent img 0 0 00 05 100 5000
ent img 100 1 00 05 70000 100
fd -l img
fd -l nothere img
## fdisk -l warns about an extra pointer and a zero offset
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 05 0 5000
fd -l img
ent img 0 0 00 05 100 5000
ent img 100 0 00 83 1 10
ent img 100 1 00 83 2 10
ent img 100 2 00 05 200 10
ent img 100 3 00 05 300 10
fd -l img
## fdisk -l with two extended partitions
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 05 100 5000
ent img 0 1 00 0f 6000 5000
ent img 100 0 00 83 1 10
fd -l img
## fdisk -l on a table with a bad 55AA in an extended sector
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 05 100 5000
ent img 100 0 00 83 1 10
printf "\0\0" | dd of=img bs=1 seek=$((100*512+510)) conv=notrunc 2>/dev/null
fd -l img
## fdisk -l with a long chain of logical partitions [timeout=30]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 05 100 30000
n=0
for s in $(seq 0 100 4900); do
  ent img $((100+s)) 0 00 83 1 50
  ent img $((100+s)) 1 00 05 $((s+100)) 90
done
fd -l img | tail -4
## fdisk -l a table with more than 60 partitions [timeout=30]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 05 100 30000
for s in $(seq 0 100 6900); do
  ent img $((100+s)) 0 00 83 1 50
  ent img $((100+s)) 1 00 05 $((s+100)) 90
done
fd -l img | tail -4
## fdisk -l when the total size is larger than 2^32 sectors
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 3T img
fd -l img
fd -s img
## fdisk -l with a sparse 3T file and a partition table
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 3T img
ent img 0 0 80 83 2048 2000000000
fd -l img
## fdisk -l without operands lists /proc/partitions [timeout=30]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M sdx; ent sdx 0 0 80 83 2048 20480
cp sdx vdb; cp sdx hdd; cp sdx hdc; chmod 444 hdc
printf 'major minor  #blocks  name\n\n 259 0 100 sdx\n 259 1 50 sdx1\n 8 16 4096 vdb\n 259 2 5 nvme0n1\n 3 0 5 hdc\n 3 64 5 hdd\n 8 32 5 sdz\n garbage line here\n 1 2 x y\n' > fakeparts
: > nullbind
unshare -rm sh -c 'mount --bind /dev/null nullbind && mount -t tmpfs none /dev && for f in sdx vdb hdd hdc; do cp -p $f /dev/$f; done && : > /dev/null && mount --bind nullbind /dev/null && mount --bind fakeparts /proc/partitions && "$BB_LINKS"/fdisk -l; echo "rc=$?"' 2>&1
## fdisk -lu without operands [timeout=30]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M sdx; ent sdx 0 0 80 83 2048 20480
cp sdx vdb; cp sdx hdd; cp sdx hdc; chmod 444 hdc
printf 'major minor  #blocks  name\n\n 259 0 100 sdx\n 259 1 50 sdx1\n 8 16 4096 vdb\n 259 2 5 nvme0n1\n 3 0 5 hdc\n 3 64 5 hdd\n 8 32 5 sdz\n garbage line here\n 1 2 x y\n' > fakeparts
: > nullbind
unshare -rm sh -c 'mount --bind /dev/null nullbind && mount -t tmpfs none /dev && for f in sdx vdb hdd hdc; do cp -p $f /dev/$f; done && : > /dev/null && mount --bind nullbind /dev/null && mount --bind fakeparts /proc/partitions && "$BB_LINKS"/fdisk -lu; echo "rc=$?"' 2>&1
## fdisk -s without operands is usage
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
fd -s </dev/null
## fdisk -s prints the size in 1K blocks
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M a; truncate -s 1025 b; truncate -s 3T c
fd -s a
fd -s b
fd -s c
fd -s a b c
## fdisk -s needs an operand
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
fd -s
fd -s nothere
fd -s -l
fd -l -s
## fdisk -s ignores -b
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M a
fd -s -b 4096 a
fd -sb 100 a
## fdisk -s and -l: the last one wins
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M a
fd -s -l a
fd -l -s a
fd -ls a
fd -sl a
## fdisk without operands prints usage
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
fd
fd -x
fd -l -x img
## fdisk interactive with two devices prints usage
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 1M a b
fd a b </dev/null
## fdisk -b sector size checks
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
for b in 0 1 100 256 511 512 513 1000 1024 2048 4096 65536 65537 131072 -1 abc; do echo "b=$b"; fd -l -b $b img | head -5; done
## fdisk -l -b 1024 and 2048 on a table
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 83 10 100
fd -l -b 1024 img
fd -l -b 2048 img
fd -lu -b 1024 img
## fdisk -t is accepted
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
fd -l -t dos img
fd -t gpt -l img
## fdisk interactive: menu and unknown commands
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'm
z
?
M
q
' > in
fd  img < in
## fdisk interactive: quit at once
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'q
' > in
fd  img < in
## fdisk interactive: end of input at the prompt
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf '' > in
fd  img < in
## fdisk interactive: end of input in a prompt
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
' > in
fd  img < in
## fdisk interactive: blank lines and spaces before commands
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf '

  p
		q
' > in
fd  img < in
## fdisk interactive: list types
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'l
q
' > in
fd  img < in
## fdisk interactive: print an empty table
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'p
q
' > in
fd  img < in
## fdisk interactive: create one primary partition
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
1


p
v
q
' > in
fd  img < in
## fdisk interactive: create four primary partitions with sizes
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
1

+1M
n
p
2

+2M
n
p
3

+3M
n
p


p
v
n
q
' > in
fd  img < in
## fdisk interactive: sizes with suffixes
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
1

+1000K
n
p
2

+1m
n
p
3

+2000
n
p
4

+1g
p
q
' > in
fd  img < in
## fdisk interactive: out of range and junk answers
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
9
0
x
1
-3
+0
+junk
+1K
5M

q
' > in
fd  img < in
## fdisk interactive: first sector prompt answers
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
1
0
1
3
999999
100
+3M
p
q
' > in
fd  img < in
## fdisk interactive: extended then logical partitions
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 40M img
printf 'n
e
1

+10M
n
l

+2M
n
l

+2M
n
l


p
v
x
e
p
d
r
q
' > in
fd  img < in
## fdisk interactive: logical partitions in cylinders
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 40M img
printf 'u
n
e
1

+2
n
l

+1
n
l


p
v
u
p
q
' > in
fd  img < in
## fdisk interactive: delete partitions of every kind
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 40M img
printf 'n
e
1

+10M
n
l

+2M
n
l

+2M
n
l


d
5
p
d
6
p
d
5
p
d
5
p
d
1
p
d
q
' > in
fd  img < in
## fdisk interactive: delete the first logical of a long chain
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 40M img
printf 'n
e
1


n
l

+2M
n
l

+2M
n
l

+2M
n
l


d
5
p
x
e
r
v
q
' > in
fd  img < in
## fdisk interactive: delete the middle logical partition
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 40M img
printf 'n
e
1


n
l

+2M
n
l

+2M
n
l


d
6
p
x
d
r
q
' > in
fd  img < in
## fdisk interactive: delete with no partition and with one
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'd
n
p
1


d
d
q
' > in
fd  img < in
## fdisk interactive: delete asks which when several exist
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
1

+1M
n
p
2

+1M
d
2
d
q
' > in
fd  img < in
## fdisk interactive: change types
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
1

+1M
n
p
2

+1M
t
1
82
t
2
L

7
p
t
1
0
t
1
zz
83
t
2
100
ff
q
' > in
fd  img < in
## fdisk interactive: type changes into and from extended are refused
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 40M img
printf 'n
e
1

+5M
n
p
2

+1M
t
1
83
t
2
5
t
2
85
t
1
85
p
q
' > in
fd  img < in
## fdisk interactive: toggle active flags
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 40M img
printf 'n
e
1

+5M
n
p
2

+1M
a
1
p
a
1
a
2
a
2
p
q
' > in
fd  img < in
## fdisk interactive: toggle the dos compatibility flag
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'c
c
n
p
1

+1M
c
p
q
' > in
fd  img < in
## fdisk interactive: switch units
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 40M img
printf 'u
n
p
1

+1
u
n
p
2

+1M
u
p
q
' > in
fd  img < in
## fdisk interactive: create a new empty label
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
1

+1M
o
p
n
p


+1M
p
q
' > in
fd  img < in
## fdisk interactive: verify finds problems
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 40M img
printf 'n
p
1

+1M
n
p
2

+1M
x
h
10
s
10
c
3
v
r
v
q
' > in
fd  img < in
## fdisk interactive: verify on an overlapping table
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 83 100 5000
ent img 0 1 00 83 2000 5000
ent img 0 2 00 83 100000 100
ent img 0 3 00 05 40000 10
printf 'v
q
' > in
fd  img < in
## fdisk interactive: expert menu and commands
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'x
m
z
p
e
d
v
f
r
q
' > in
fd  img < in
## fdisk interactive: expert geometry changes
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'x
c
99
h
16
s
32
p
r
n
p
1

+1M
x
p
r
p
q
' > in
fd  img < in
## fdisk interactive: expert geometry out of range
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'x
c
0
c
2000000
c
5
h
0
h
300
h
256
s
0
s
64
s
63
q
' > in
fd  img < in
## fdisk interactive: expert quit
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'x
q
' > in
fd  img < in
## fdisk interactive: expert fix partition order
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 83 10000 4000
ent img 0 1 00 83 2000 4000
ent img 0 2 00 83 20000 4000
ent img 0 3 00 83 500 40
printf 'x
f
r
p
x
f
r
p
q
' > in
fd  img < in
## fdisk interactive: expert fix the order of logical partitions
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 05 100 30000
ent img 100 0 00 83 1 50
ent img 100 1 00 05 400 50
ent img 500 0 00 83 1 50
ent img 500 1 00 05 200 50
ent img 300 0 00 83 1 50
ent img 300 1 00 05 600 50
ent img 700 0 00 83 1 50
printf 'x
f
r
p
x
e
r
q
' > in
fd  img < in
## fdisk interactive: expert move beginning of data
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 83 2 5000
ent img 0 1 00 05 6000 1000
printf 'x
b
1
5
Y
p
b
1
7
n
r
p
q
' > in
fd  img < in
## fdisk interactive: expert move beginning of an extended partition
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 83 2 5000
ent img 0 1 00 05 6000 1000
printf 'x
b
2
b
3
b
5
q
' > in
fd  img < in
## fdisk interactive: print raw data
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 83 2 5000
ent img 0 1 00 05 6000 1000
ent img 6000 0 00 83 1 10
printf 'x
d
r
q
' > in
fd  img < in
## fdisk interactive: the maximum number of logical partitions (56) [timeout=30]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 100M img
printf 'n
e
1


n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
p
v
q
' > in
fd  img < in
## fdisk interactive: a 57th logical partition (the C writes past ptes[60]: it crashes, the port reports an index error)  [skip]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 100M img
printf 'n
e
1


n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
n
l

+1
p
q
' > in
fd  img < in
## fdisk interactive: no free primary partition and no extended
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
1

+1M
n
p
2

+1M
n
p
3

+1M
n
p

+1M
n
q
' > in
fd  img < in
## fdisk interactive: space runs out
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 4M img
printf 'n
p
1


n
p
2

q
' > in
fd  img < in
## fdisk interactive: re-adding a defined partition
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
1

+1M
n
p
1
2

+1M
q
' > in
fd  img < in
## fdisk interactive: extended when one exists
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 40M img
printf 'n
e
1

+5M
n
e
q
' > in
fd  img < in
## fdisk interactive: ignoring a second extended partition
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 05 100 5000
ent img 0 1 00 0f 6000 5000
printf 'p
q
' > in
fd  img < in
## fdisk interactive: a table with a bad extended sector signature [timeout=20]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 05 100 5000
ent img 100 0 00 83 1 10
printf "\0\0" | dd of=img bs=1 seek=$((100*512+510)) conv=notrunc 2>/dev/null
printf 'p
w
' > in
fd  img < in
## fdisk interactive: write a new table [timeout=20]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
1

+1M
n
e
2

+5M
n
l

+1M
w
' > in
fd  img < in
## fdisk interactive: write without changes [timeout=20]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 83 2 5000
printf 'w
' > in
fd  img < in
## fdisk interactive: write after toggling a flag [timeout=20]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 83 2 5000
printf 'a
1
w
' > in
fd  img < in
## fdisk interactive: write after deleting logical partitions [timeout=20]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 00 05 100 5000
ent img 100 0 00 83 1 10
ent img 100 1 00 05 200 10
ent img 300 0 00 83 1 10
printf 'd
5
w
' > in
fd  img < in
## fdisk interactive: expert write [timeout=20]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
1

+1M
x
w
' > in
fd  img < in
## fdisk interactive: write with dos compatibility [timeout=20]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'c
n
p
1

+1M
n
e
2

+5M
n
l

+1M
w
' > in
fd  img < in
## fdisk interactive: write in cylinders [timeout=20]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'u
n
p
1

+1
w
' > in
fd  img < in
## fdisk interactive: -b 1024 sectors [timeout=20]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
1

+1M
p
v
w
' > in
fd -b 1024 img < in
## fdisk interactive: -b 2048 sectors and expert raw dump [timeout=20]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
1

+1M
x
d
r
w
' > in
fd -b 2048 img < in
## fdisk interactive: geometry options
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
1

+1M
p
x
p
r
q
' > in
fd -H 16 -S 32 img < in
## fdisk interactive: geometry options and units
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
1

+1
p
q
' > in
fd -u -H 16 -S 32 img < in
## fdisk interactive: -C geometry
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 1M img
printf 'x
p
r
q
' > in
fd -C 99 img < in
## fdisk interactive: many cylinders warning
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 10G img
printf 'p
x
c
1025
r
q
' > in
fd  img < in
## fdisk interactive: a disk of 3T
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 3T img
printf 'n
p
1

+1T
p
q
' > in
fd  img < in
## fdisk interactive: a disk with more than 2^32 sectors
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 3T img
printf 'n
p
1

+5T
p
q
' > in
fd  img < in
## fdisk interactive: unknown commands print the lowered character
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'A
@
[
Z
Q
q
' > in
fd  img < in
## fdisk interactive: junk bytes as commands
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'Ã©
ÿ
q
' > in
fd  img < in
## fdisk interactive: long lines
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
pppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp
q
' > in
fd  img < in
## fdisk interactive: type listing prompt
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
printf 'n
p
1

+1M
t
l
L
l
83
q
' > in
fd  img < in
## fdisk interactive: a small disk
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20k img
printf 'n
p
1


p
v
q
' > in
fd  img < in
## fdisk interactive: a disk that has only the first sector
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 512 img
printf 'n
p
1

p
q
' > in
fd  img < in
## fdisk interactive: delete in an unknown geometry
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 1M img
printf 'n
p
1

+1K
x
c
0
r
d
v
n
q
' > in
fd  img < in
## fdisk on a missing file
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
fd nothere </dev/null
fd nothere <<< q
## fdisk on an empty file
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
: > img
fd img <<< q
fd img <<< q | head -3
## fdisk on a file shorter than a sector
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 100 img
fd img <<< q
## fdisk on a directory
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
mkdir d
fd d <<< q
## fdisk on a read-only file [timeout=20]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
chmod 444 img
fd img <<< $'p\nq'
fd img <<< $'n\np\n1\n\n+1M\nw'
ls -l img | cut -c1-10
## fdisk reads the table of a read-write image and writes it [timeout=20]
ent() { python3 -c "$ENTPY" "$@"; }
ENTPY=$(cat <<'PYEOF'

import sys
f, sec, idx, boot, typ, start, nr = sys.argv[1:8]
chs = sys.argv[8:]
sec = int(sec); idx = int(idx); start = int(start); nr = int(nr)
H, S = 255, 63
def c(lba):
    if lba >= 1024 * H * S: return (1023, H - 1, S)
    return (lba // (H * S), lba // S % H, lba % S + 1)
def pack(cy, h, s): return bytes([h, (s & 0x3f) | ((cy >> 2) & 0xc0), cy & 0xff])
base = sec * 512
d = open(f, 'r+b')
d.seek(base + 510); d.write(b'\x55\xaa')
if len(chs) == 6:
    a = pack(int(chs[0]), int(chs[1]), int(chs[2])); b = pack(int(chs[3]), int(chs[4]), int(chs[5]))
else:
    first = start if sec == 0 or True else start
    a = pack(*c(first)); b = pack(*c(first + nr - 1)) if nr else pack(0, 0, 0)
e = bytes([int(boot, 16)]) + a + bytes([int(typ, 16)]) + b + start.to_bytes(4, 'little') + nr.to_bytes(4, 'little')
d.seek(base + 0x1be + 16 * idx); d.write(e)

PYEOF
)
fd() { bb fdisk "$@" 2>&1; echo "rc=$?"; }
truncate -s 20M img
ent img 0 0 80 83 2 5000
fd img <<< $'w'
ls -l img | cut -d" " -f5
