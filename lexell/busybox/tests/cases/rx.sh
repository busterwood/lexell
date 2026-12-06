# rx cases. rx speaks XMODEM on stdin and writes the received bytes to its
# one operand. The cases feed canned frames on stdin (no pty): at EOF every
# read is a timeout, so the give-up path (C x10, NAK x9, CAN x5, BS x5) is
# deterministic. A real sender's checksum fallback is not reachable from a
# canned stream (it needs ten interrupted reads before the next byte).
mkframe() {
  python3 - "$@" <<'PY'
import sys
mode = sys.argv[1]
data = (sys.argv[2].encode() if len(sys.argv) > 2 else b"hello world")
def crc(b):
    e = 0
    for x in b:
        e ^= x << 8
        for _ in range(8):
            e = ((e << 1) ^ 0x1021) & 0xffff if e & 0x8000 else (e << 1) & 0xffff
    return e
def blk(no, payload, n=128, badcrc=False, badones=False):
    b = bytearray(payload[:n].ljust(n, b'\x1a'))
    c = crc(b) ^ (1 if badcrc else 0)
    ones = (255 - no) & 0xff if not badones else 0
    return bytes([1 if n == 128 else 2, no & 0xff, ones]) + bytes(b) + bytes([c >> 8, c & 0xff])
if mode == 'ok128': pass
elif mode == 'ok1024': pass
elif mode == 'eot': pass
elif mode == 'pad': pass
elif mode == 'badones': pass
elif mode == 'block2': pass
elif mode == 'badcrc': pass
elif mode == 'repeat': pass
elif mode == 'block0': pass
elif mode == 'short': pass
if mode == 'ok128': sys.stdout.buffer.write(blk(1, data))
elif mode == 'ok1024': sys.stdout.buffer.write(blk(1, data, 1024))
elif mode == 'pad': sys.stdout.buffer.write(blk(1, data + b'\x1a' * 5))
elif mode == 'badones': sys.stdout.buffer.write(blk(1, data, badones=True))
elif mode == 'block2': sys.stdout.buffer.write(blk(2, data))
elif mode == 'badcrc': sys.stdout.buffer.write(blk(1, data, badcrc=True))
elif mode == 'repeat': sys.stdout.buffer.write(blk(1, data) + blk(1, data))
elif mode == 'block0': sys.stdout.buffer.write(blk(0, data))
elif mode == 'short': sys.stdout.buffer.write(b'\x01')
sys.stdout.buffer.write(b'\x04')
PY
}
## rx receives a 128-byte XMODEM block
mkframe ok128 hello > frame
bb rx out < frame; echo "rc=$?"
od -An -c out
## rx receives a 1024-byte STX block
mkframe ok1024 'a longer payload' > frame
bb rx out < frame; echo "rc=$?"
stat -c %s out; head -c 20 out; echo
## rx with EOT first writes an empty file
mkframe eot > frame
bb rx out < frame; echo "rc=$?"
stat -c %s out
## rx strips trailing ^Z padding from the last block
mkframe pad padded > frame
bb rx out < frame; echo "rc=$?"
od -An -c out
## rx ignores an initial block 0 (metadata)
mkframe block0 meta > frame
bb rx out < frame; echo "rc=$?"
stat -c %s out
## rx ignores a repeated block
mkframe repeat data > frame
bb rx out < frame; echo "rc=$?"
stat -c %s out
## rx reports a bad block number complement
mkframe badones x > frame
bb rx out < frame; echo "rc=$?"
stat -c %s out
## rx reports an unexpected block number
mkframe block2 x > frame
bb rx out < frame; echo "rc=$?"
stat -c %s out
## rx reports a CRC error
mkframe badcrc x > frame
bb rx out < frame; echo "rc=$?"
stat -c %s out
## rx on a truncated frame
mkframe short x > frame
bb rx out < frame; echo "rc=$?"
stat -c %s out
## rx from an empty stdin asks for CRC then gives up
: > empty
bb rx out < empty; echo "rc=$?"
stat -c %s out
## rx truncates an existing file before receiving
printf 'old contents\n' > out
: > empty
bb rx out < empty; echo "rc=$?"
stat -c %s out
## rx writes binary bytes unchanged
mkframe ok128 hello > frame
bb rx out < frame >/dev/null; echo "rc=$?"
od -An -tx1 out | head -2
## rx with a missing operand
bb rx; echo "rc=$?"
## rx with two operands
bb rx a b; echo "rc=$?"
## rx with an operand that starts with a dash is a file name
: > empty
bb rx -x < empty >/dev/null; echo "rc=$?"
stat -c %s ./-x
## rx cannot open a directory as the output
mkdir d
bb rx d < empty; echo "rc=$?"
## rx cannot open an output whose directory is missing
bb rx nodir/out < empty; echo "rc=$?"
## rx on a read-only output file
printf 'x' > out; chmod 444 out
bb rx out < empty; echo "rc=$?"
## rx reports a write error on /dev/full
mkframe ok128 hello > frame
bb rx /dev/full < frame; echo "rc=$?"
## rx --help
bb rx --help
