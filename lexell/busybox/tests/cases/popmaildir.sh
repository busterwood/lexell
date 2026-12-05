mask() { sed -E 's/boundary="[0-9-]+"/boundary="B"/; s/^--[0-9]+-[0-9]+-[0-9]+/--B/; s/BusyBox v1.39.0.git \([^)]*\)/BusyBox v1.39.0.git (DATE)/'; }
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
cat > "$D/pop3d.py" <<'PYEOF2'
#!/usr/bin/env python3
# pop3d.py TRANSCRIPT : a tiny POP3 server on stdin/stdout; POP_MODE has comma separated quirks
import hashlib, os, sys, time
modes = set(filter(None, os.environ.get('POP_MODE', '').split(',')))
tr = open(sys.argv[1], 'a')
def log(x): tr.write(repr(x) + '\n'); tr.flush()
rf = sys.stdin.buffer; wf = os.fdopen(1, 'wb', buffering=0)
def w(s): wf.write(s.encode() if isinstance(s, str) else s)
msgs = [
  b"From: a@b\r\nSubject: one\r\n\r\nfirst message\r\n.dot line\r\n..two dots\r\nlast line\r\n",
  b"From: c@d\r\nSubject: two\r\n\r\nsecond\r\n",
  b"Subject: three\r\n\r\n" + b"x" * 100 + b"\r\nbody three\r\n",
]
if 'one' in modes: msgs = msgs[:1]
if 'none' in modes: msgs = []
stamp = '<1896.697170952@test>'
if 'noapop' in modes: w('+OK pop ready\r\n')
else: w('+OK pop ready %s\r\n' % stamp)
deleted = set()
user = None
while True:
    line = rf.readline()
    if not line: log('EOF'); break
    log(line)
    t = line.decode('latin1').strip().split(' ')
    c = t[0].upper()
    if c == 'USER': user = t[1] if len(t) > 1 else ''; w('+OK user\r\n')
    elif c == 'PASS':
        w('-ERR bad password\r\n' if (len(t) > 1 and t[1] == 'bad') else '+OK logged in\r\n')
    elif c == 'APOP':
        want = hashlib.md5((stamp + 'secret').encode()).hexdigest()
        w('+OK apop ok\r\n' if len(t) > 2 and t[2] == want else '-ERR apop denied\r\n')
    elif c == 'STAT': w('+OK %d %d\r\n' % (len(msgs), sum(len(m) for m in msgs)))
    elif c == 'RETR':
        n = int(t[1])
        if n < 1 or n > len(msgs): w('-ERR no such message\r\n'); continue
        w('+OK %d octets\r\n' % len(msgs[n-1])); w(msgs[n-1]); w('.\r\n')
    elif c == 'TOP':
        n = int(t[1]); k = int(t[2])
        m = msgs[n-1]; head, _, body = m.partition(b'\r\n\r\n')
        lines = body.split(b'\r\n')[:k]
        w('+OK top follows\r\n'); w(head + b'\r\n\r\n' + b'\r\n'.join(lines) + b'\r\n'); w('.\r\n')
    elif c == 'DELE': deleted.add(int(t[1])); w('+OK deleted\r\n')
    elif c == 'QUIT': w('+OK bye now\r\n'); break
    else: w('-ERR what\r\n')
log(('deleted', sorted(deleted)))
PYEOF2
POP="python3 $D/pop3d.py $PWD/tr.txt"
mkdir -p md/tmp md/new md/cur
show() { echo "-- new:"; for f in $(ls md/new); do echo "[$f]" | sed -E 's/[0-9]+\.[0-9]+\.[^]]*/NAME/'; cat -A md/new/$f; done; echo "-- tmp: $(ls md/tmp | wc -l)"; echo "-- transcript:"; cat tr.txt 2>&1; rm -f tr.txt md/new/* md/tmp/*; }
## popmaildir fetches and deletes the messages
printf 'bob\nsecret\n' | bb popmaildir md $POP; echo rc=$?; show
## popmaildir -k keeps them
printf 'bob\nsecret\n' | bb popmaildir -k md $POP; echo rc=$?; show
## popmaildir -s skips authorization
bb popmaildir -s md $POP; echo rc=$?; show
## popmaildir -T -H asks for the top of each message
printf 'bob\nsecret\n' | bb popmaildir -k -T -H 1 md $POP; echo rc=$?; show
## popmaildir -a uses APOP when the server has a stamp
printf 'bob\nsecret\n' | bb popmaildir -a md $POP; echo rc=$?; show
printf 'bob\nwrong\n' | bb popmaildir -a md $POP; echo rc=$?; show
printf 'bob\nsecret\n' | POP_MODE=noapop bb popmaildir -a md $POP; echo rc=$?; show
## popmaildir with a bad password
printf 'bob\nbad\n' | bb popmaildir md $POP; echo rc=$?; show
## popmaildir without credentials
bb popmaildir md $POP </dev/null; echo rc=$?
printf 'bob\n' | bb popmaildir md $POP; echo rc=$?
printf '\nsecret\n' | bb popmaildir md $POP; echo rc=$?
## popmaildir with a password without a newline
printf 'bob\nsecret' | bb popmaildir -k md $POP; echo rc=$?; show
## popmaildir with an empty and a one message mailbox
printf 'bob\nsecret\n' | POP_MODE=none bb popmaildir md $POP; echo rc=$?; show
printf 'bob\nsecret\n' | POP_MODE=one bb popmaildir md $POP; echo rc=$?; show
## popmaildir -M delivers through a program and leaves the messages on the server
printf 'bob\nsecret\n' | bb popmaildir -M 'cat >> $PWD/delivered; echo "$FILENAME" | sed -E "s/[0-9]+\.[0-9]+\.[^ ]*/N/" >> $PWD/names' md $POP; echo rc=$?; cat -A delivered names; rm -f delivered names; show
## popmaildir -F is the same as -M
printf 'bob\nsecret\n' | bb popmaildir -F 'cat > /dev/null' md $POP; echo rc=$?; show
## popmaildir with a missing maildir, tmp or new
printf 'bob\nsecret\n' | bb popmaildir nodir $POP; echo rc=$?
mkdir nt; printf 'bob\nsecret\n' | bb popmaildir -k nt $POP 2>&1 | sed -E 's/[0-9]+\.[0-9]+\.[^ :]*/N/'; echo rc=${PIPESTATUS[1]}; rm -f tr.txt
mkdir nn nn/tmp; printf 'bob\nsecret\n' | bb popmaildir -k nn $POP 2>&1 | sed -E 's/[0-9]+\.[0-9]+\.[^ :']*/N/g'; echo rc=${PIPESTATUS[1]}; ls nn/tmp | wc -l
## popmaildir -t is accepted
printf 'bob\nsecret\n' | bb popmaildir -t 5 md $POP; echo rc=$?; show
## popmaildir usage
bb popmaildir </dev/null 2>&1 | mask | head -4
