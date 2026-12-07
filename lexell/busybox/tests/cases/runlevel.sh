# a utmp entry: type, pid (runlevels packed as prev*256+cur), line
mkutmp() {
    python3 - "$@" <<'PY'
import struct, sys
out = sys.argv[1]
recs = []
for spec in sys.argv[2:]:
    t, pid = spec.split(':')
    b = bytearray(384)
    struct.pack_into('<h', b, 0, int(t))
    struct.pack_into('<i', b, 4, int(pid))
    b[8:12] = b'tty1'
    recs.append(bytes(b))
open(out, 'wb').write(b''.join(recs))
PY
}

## runlevel finds the RUN_LVL record
mkutmp u 7:0 1:20018 1:20019
bb runlevel u; echo "rc=$?"
## runlevel: no RUN_LVL record
mkutmp u 7:0 2:0
bb runlevel u; echo "rc=$?"
## runlevel: previous runlevel zero is N
mkutmp u 1:50
bb runlevel u; echo "rc=$?"
## runlevel: previous runlevel 1
mkutmp u 1:12594
bb runlevel u; echo "rc=$?"
## runlevel: the first RUN_LVL record wins
mkutmp u 1:20018 1:13106
bb runlevel u; echo "rc=$?"
## runlevel: an empty utmp file
: > u
bb runlevel u; echo "rc=$?"
## runlevel: a truncated record is ignored
mkutmp u 1:20018
head -c 100 u > short
bb runlevel short; echo "rc=$?"
## runlevel: a missing file
bb runlevel nope; echo "rc=$?"
## runlevel: a directory as the file
mkdir d
bb runlevel d; echo "rc=$?"
## runlevel: extra operands are ignored
mkutmp u 1:20018
bb runlevel u ignored; echo "rc=$?"
## runlevel: an argument starting with - is a file name
bb runlevel -x; echo "rc=$?"
## runlevel: the previous runlevel byte is cut to a char
mkutmp u 1:76850
bb runlevel u | od -An -tx1; echo "rc=$?"
## runlevel: a 0xff previous runlevel
mkutmp u 1:65330
bb runlevel u | od -An -tx1; echo "rc=$?"
## runlevel reads /var/run/utmp by default
mkutmp u 7:0 1:20018
unshare -rm sh -c 'mount -t tmpfs t /run && cp u /run/utmp && "$BB_LINKS/runlevel"'; echo "rc=$?"
## runlevel: no /var/run/utmp in a private /run
unshare -rm sh -c 'mount -t tmpfs t /run && "$BB_LINKS/runlevel"'; echo "rc=$?"
## runlevel --help
bb runlevel --help; echo "rc=$?"
