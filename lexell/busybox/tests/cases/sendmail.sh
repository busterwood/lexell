mask() { sed -E 's/boundary="[0-9-]+"/boundary="B"/; s/^--[0-9]+-[0-9]+-[0-9]+/--B/; s/BusyBox v1.39.0.git \([^)]*\)/BusyBox v1.39.0.git (DATE)/'; }
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
cat > "$D/smtpd.py" <<'PYEOF2'
#!/usr/bin/env python3
# smtpd.py (--tcp PORT | --stdio) TRANSCRIPT : a tiny SMTP responder; SMTP_MODE has comma separated quirks
import os, socket, sys, time
modes = set(filter(None, os.environ.get('SMTP_MODE', '').split(',')))
if sys.argv[1] == '--tcp':
    ls = socket.socket(); ls.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    ls.bind(('127.0.0.1', int(sys.argv[2]))); ls.listen(1)
    open(sys.argv[3] + '.ready', 'w').close()
    conn, _ = ls.accept()
    rf = conn.makefile('rb'); wf = conn.makefile('wb', buffering=0)
    tr = open(sys.argv[3], 'a')
else:
    rf = sys.stdin.buffer; wf = os.fdopen(1, 'wb', buffering=0)
    tr = open(sys.argv[2], 'a')
def log(x): tr.write(repr(x) + '\n'); tr.flush()
def w(s):
    wf.write(s.encode())
if 'slowgreet' in modes: time.sleep(5)
if 'nogreet' not in modes: w('220 test ESMTP\r\n')
indata = False
while True:
    line = rf.readline()
    if not line: log('EOF'); break
    log(line)
    if indata:
        if line == b'.\r\n': indata = False; w('250 queued\r\n')
        continue
    u = line.strip().upper()
    if u.startswith(b'EHLO'):
        if 'noehlo' in modes: w('502 no\r\n')
        else: w('250-test\r\n250-SIZE 1000\r\n250 AUTH LOGIN PLAIN\r\n')
    elif u.startswith(b'HELO'): w('250 test\r\n')
    elif u.startswith(b'NOOP'): w('250 ok\r\n')
    elif u.startswith(b'MAIL'): w('250 ok\r\n' if 'nomail' not in modes else '553 no\r\n')
    elif u.startswith(b'RCPT'): w('550 rejected\r\n' if b'BAD' in u or 'rejectall' in modes else '250 ok\r\n')
    elif u.startswith(b'DATA'): 
        if 'nodata' in modes: w('554 no\r\n')
        else: w('354 go\r\n'); indata = True
    elif u.startswith(b'AUTH PLAIN'):
        w('334 \r\n'); l = rf.readline(); log(l); w('235 ok\r\n')
    elif u.startswith(b'AUTH LOGIN'):
        w('334 VXNlcm5hbWU6\r\n'); l = rf.readline(); log(l); w('334 UGFzc3dvcmQ6\r\n'); l = rf.readline(); log(l); w('235 ok\r\n')
    elif u.startswith(b'QUIT'): w('221 bye\r\n'); break
    elif 'hang' in modes and u.startswith(b'MAIL'): time.sleep(5)
    else: w('500 what\r\n')
PYEOF2
# ns SCRIPT: a user, net and uts namespace with the loopback up and the host name localhost
ns() {
  NSCRIPT="$1" D="$D" BB_LINKS="$BB_LINKS" unshare --map-root-user -n -u -m sh -c 'ip link set lo up; hostname localhost; eval "$NSCRIPT"' 2>&1
}
PRE='
bb() { a=$1; shift; "$BB_LINKS/$a" "$@"; }
mask() { sed -E "s/BusyBox v1.39.0.git \([^)]*\)/BusyBox v1.39.0.git (DATE)/"; }
# t MODE ARGS: a fresh server in MODE, sendmail with ARGS reading ./msg, then the server transcript
t() {
  rm -f tr.txt tr.txt.ready
  SMTP_MODE=$1 python3 $D/smtpd.py --tcp 2525 tr.txt & sp=$!
  for i in $(seq 50); do [ -e tr.txt.ready ] && break; sleep 0.1; done
  shift
  SMTPHOST=127.0.0.1:2525 timeout 20 $BB_LINKS/sendmail "$@" < msg; echo "rc=$?"
  for i in $(seq 30); do kill -0 $sp 2>/dev/null || break; sleep 0.1; done; kill $sp 2>/dev/null; wait $sp 2>/dev/null
  cat tr.txt
}
'
## sendmail sends a message to the recipients of the command line
ns "$PRE
$(cat <<'XEOF'
printf 'Subject: hi\nFrom: me@x\n\nbody\n' > msg
t ok -f me@x a@b.c "B <b@d.e>"
XEOF
)"
## sendmail -t takes the recipients from To, Cc and Bcc
ns "$PRE
$(cat <<'XEOF'
printf 'To: a@b.c, "Q, R" <q@r.s>\nCc: c@d.e\nBcc: hidden@x.y\n  continued@x.z\nSubject: s\n continuation of subject\n\nbody\n' > msg
t ok -t -f f@g.h
t ok -t extra@x.y
XEOF
)"
## sendmail with a message without a To header
ns "$PRE
$(cat <<'XEOF'
printf 'Subject: s\n\nbody\n' > msg
t ok -f f@g.h a@b.c d@e.f g@h.i
XEOF
)"
## sendmail with headers only, an empty message, no recipients
ns "$PRE
$(cat <<'XEOF'
printf 'Subject: s\nX-A: 1' > msg
t ok -f f@g.h a@b.c
: > msg
t ok -f f@g.h a@b.c
printf 'Subject: s\n\nbody\n' > msg
t ok -f f@g.h
XEOF
)"
## sendmail doubles leading dots
ns "$PRE
$(cat <<'XEOF'
printf 'S: s\n\n.\n..\n.x\n...\nend\n' > msg
t ok -f f@g.h a@b.c
XEOF
)"
## sendmail sender: default, -f empty
ns "$PRE
$(cat <<'XEOF'
printf 'S: s\n\nb\n' > msg
t ok a@b.c
t ok -f "" a@b.c
XEOF
)"
## sendmail rejects bad addresses
ns "$PRE
$(cat <<'XEOF'
printf 'S: s\n\nb\n' > msg
t ok -f f@g.h 'bad;addr' ' sp@ce.com ' '<x@y.z>' 'a b@c.d'
XEOF
)"
## sendmail with rejected recipients
ns "$PRE
$(cat <<'XEOF'
printf 'S: s\n\nb\n' > msg
t ok -f f@g.h bad@x.y good@x.y
t ok -f f@g.h bad@x.y
XEOF
)"
## sendmail falls back to HELO and reports refusals
ns "$PRE
$(cat <<'XEOF'
printf 'S: s\n\nb\n' > msg
t noehlo -f f@g.h a@b.c
t nomail -f f@g.h a@b.c
t nodata -f f@g.h a@b.c
XEOF
)"
## sendmail AUTH LOGIN and AUTH PLAIN
ns "$PRE
$(cat <<'XEOF'
printf 'S: s\n\nb\n' > msg
t ok -amLOGIN -auuser -appass -f f@g.h a@b.c
t ok -amlogin -auuser -appass a@b.c
t ok -amPLAIN -auuser -appass -f f@g.h a@b.c
XEOF
)"
## sendmail reads the credentials from fd 4
ns "$PRE
$(cat <<'XEOF'
printf 'S: s\n\nb\n' > msg
printf 'fduser\nfdpass\n' > creds
t ok -a x -f f@g.h a@b.c 4<creds
t ok -amLOGIN -f f@g.h a@b.c 4<creds
t ok -amPLAIN -f f@g.h a@b.c 4<creds
t ok -amLOGIN -auonly -f f@g.h a@b.c 4<creds
t ok -amLOGIN -f f@g.h a@b.c 4</dev/null
XEOF
)"
## sendmail with an unsupported AUTH method, the auth name as sender
ns "$PRE
$(cat <<'XEOF'
printf 'S: s\n\nb\n' > msg
t ok -amCRAM-MD5 -f f@g.h a@b.c
t ok -amLOGIN -auwho -appw a@b.c
XEOF
)"
## sendmail -v shows the dialogue
ns "$PRE
$(cat <<'XEOF'
printf 'S: s\n\nb\n' > msg
t ok -v -f f@g.h a@b.c
t ok -vv -f f@g.h a@b.c
XEOF
)"
## sendmail -w times out on a silent server [timeout=60]
ns "$PRE
$(cat <<'XEOF'
printf 'S: s\n\nb\n' > msg
t slowgreet -w 1 -f f@g.h a@b.c
XEOF
)"
## sendmail with a refused connection and bad host names
ns "$PRE
$(cat <<'XEOF'
printf 'S: s\n\nb\n' > msg
SMTPHOST=127.0.0.1:2599 timeout 10 $BB_LINKS/sendmail -f a@b.c c@d.e < msg; echo rc=$?
SMTPHOST='[::1' timeout 10 $BB_LINKS/sendmail -f a@b.c c@d.e < msg; echo rc=$?
SMTPHOST='127.0.0.1:99999' timeout 10 $BB_LINKS/sendmail -f a@b.c c@d.e < msg; echo rc=$?
XEOF
)"
## sendmail -S names the server
ns "$PRE
$(cat <<'XEOF'
printf 'S: s\n\nb\n' > msg
rm -f tr.txt tr.txt.ready; python3 $D/smtpd.py --tcp 2526 tr.txt & sp=$!
for i in $(seq 50); do [ -e tr.txt.ready ] && break; sleep 0.1; done
SMTPHOST=127.0.0.1:1 timeout 10 $BB_LINKS/sendmail -S 127.0.0.1:2526 -f f@g.h a@b.c < msg; echo rc=$?
wait $sp; cat tr.txt
XEOF
)"
## sendmail -H runs a connection helper
ns "$PRE
$(cat <<'XEOF'
printf 'S: s\n\nb\n' > msg
rm -f tr.txt; timeout 10 $BB_LINKS/sendmail -H "python3 $D/smtpd.py --stdio tr.txt" -f f@g.h a@b.c < msg; echo rc=$?; cat tr.txt
rm -f tr.txt; timeout 10 $BB_LINKS/sendmail -v -H "python3 $D/smtpd.py --stdio tr.txt" a@b.c < msg 2>&1 | head -4
rm -f tr.txt; SMTP_MODE=noehlo timeout 10 $BB_LINKS/sendmail -H "python3 $D/smtpd.py --stdio tr.txt" -f f@g.h a@b.c < msg; echo rc=$?; cat tr.txt
timeout 10 $BB_LINKS/sendmail -H 'echo 250 hi; cat >/dev/null' -f f@g.h a@b.c < msg; echo rc=$?
XEOF
)"
## sendmail stops after 256 headers
ns "$PRE
$(cat <<'XEOF'
( for i in $(seq 1 300); do echo "X-H$i: v"; done; echo; echo body ) > msg
t ok -f f@g.h a@b.c | head -12
XEOF
)"
## sendmail ignores -o and -i, and complains about bad options
ns "$PRE
$(cat <<'XEOF'
printf 'S: s\n\nb\n' > msg
t ok -oi -o x -i -f f@g.h a@b.c
t ok -x 2>&1 | mask | head -3
t ok -w x 2>&1 | mask | head -3
t ok -w 5 -f f@g.h a@b.c
XEOF
)"
## sendmail with a server that never greets [timeout=60]
ns "$PRE
$(cat <<'XEOF'
printf 'S: s\n\nb\n' > msg
t nogreet -w 1 -f f@g.h a@b.c
XEOF
)"
