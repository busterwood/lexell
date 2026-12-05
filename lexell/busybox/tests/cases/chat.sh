## chat expect and send [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['ogin', 'root', 'ssword', 'secret'], [('send', b'login: '), ('wait', 0.3), ('send', b'Password: '), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat sends a carriage return after each command [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['x', 'hello'], [('send', b'x'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat \c suppresses the carriage return [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['x', 'hello\\c'], [('send', b'x'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat empty expect sends at once [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['', 'AT'], [('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat empty send just expects [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['OK', ''], [('send', b'OK'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat expect times out [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['TIMEOUT', '1', 'never', 'x'], [('send', b'something else'), ('wait', 1.6)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat TIMEOUT 0 means the default [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['TIMEOUT', '0', 'a', 'b'], [('send', b'a'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat TIMEOUT -1 waits for ever [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['TIMEOUT', '-1', 'a', 'b'], [('wait', 0.5), ('send', b'a'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat ABORT string stops with 4 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['ABORT', 'BUSY', 'OK', 'next'], [('send', b'BUSY'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat second ABORT string gives 5 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['ABORT', 'BUSY', 'ABORT', 'NO CARRIER', 'OK', 'next'], [('send', b'NO CARRIER'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat third ABORT gives 6 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['ABORT', 'A', 'ABORT', 'B', 'ABORT', 'C', 'OK', 'next'], [('send', b'xxC'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat CLR_ABORT removes an abort [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['ABORT', 'BUSY', 'CLR_ABORT', 'BUSY', 'OK', 'next'], [('send', b'BUSY OK'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat CLR_ABORT keeps the others [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['ABORT', 'BUSY', 'ABORT', 'FAIL', 'CLR_ABORT', 'BUSY', 'OK', 'next'], [('send', b'FAIL'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat ECHO ON shows the input on stderr [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['ECHO', 'ON', 'OK', 'next'], [('send', b'abcOK'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat ECHO OFF [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['ECHO', 'ON', 'ECHO', 'OFF', 'OK', 'next'], [('send', b'abcOK'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat SAY prints on stderr [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['SAY', 'hello there\\n', 'OK', 'x'], [('send', b'OK'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat RECORD writes the input to a file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['RECORD', 'rec.txt', 'OK', 'x'], [('send', b'abcOK'), ('wait', 0.3)]); print(open('rec.txt','rb').read())
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat RECORD OFF [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['RECORD', 'rec.txt', 'a', '', 'RECORD', 'OFF', 'b', 'x'], [('send', b'a'), ('wait', 0.2), ('send', b'b'), ('wait', 0.3)]); print(open('rec.txt','rb').read())
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat HANGUP OFF [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['HANGUP', 'OFF', 'OK', 'x'], [('send', b'OK'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat directive without an argument shows usage [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['ECHO'], [('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat unknown expect mixes with directives [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['ABORT', 'X', 'TIMEOUT', '2', 'a', 'b', 'c', 'd'], [('send', b'a'), ('wait', 0.3), ('send', b'c'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat \s is a space and \N a NUL [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['a\\sb', 'x\\Ny'], [('send', b'a b'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat escape sequences in send [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['', 'a\\tb\\x41\\101\\\\'], [('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat ^A control characters [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['', '^A^M^['], [('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat expect with an escape [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['a\\x41', 'ok'], [('send', b'aA'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat send delays with \p [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['', 'a\\pb\\pc'], [('wait', 0.5)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat send delay \d takes a second [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['', 'a\\db'], [('wait', 1.6)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat \K sends a break (not a tty) [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['', 'a\\Kb'], [('wait', 0.4)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat send @file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
open('cmd.txt','w').write('from file\\n'); run(['', '@cmd.txt'], [('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat send @file missing [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['', '@nosuchfile'], [('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat send @ with spaces before the name [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
open('cmd.txt','w').write('abc'); run(['', '@  cmd.txt'], [('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat nofail: expect starting with a dash [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['--', '-x', 'a', 'OK', 'b'], [('send', b'OK'), ('wait', 0.5)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat nofail skips the send when matched [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['--', '-OK', 'resend', 'OK', 'done'], [('send', b'OK'), ('wait', 0.5)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat nofail times out and goes on [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['--', 'TIMEOUT', '1', '-never', 'poke', 'OK', 'done'], [('wait', 1.5), ('send', b'OK'), ('wait', 0.5)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat expect too long [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['x' * 1100, 'a'], [('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat expect just under the buffer [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['x' * 1000, 'a'], [('send', b'x' * 1000), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat input longer than the buffer [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['END', 'a'], [('send', b'y' * 3000 + b'END'), ('wait', 0.5)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat ABORT string longer than the expect [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['ABORT', 'a-very-long-abort-string', 'OK', 'x'], [('send', b'a-very-long-abort-string'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat the device closes while expecting [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['OK', 'x'], [('close',), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat the device closes while sending [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['', 'x'], [('close',), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat input ends after the first expect [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['a', 'b', 'c', 'd'], [('send', b'a'), ('wait', 0.2), ('close',), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat no arguments [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run([], [('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat swallowed options [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['-v', '-V', '-s', '-S', '-E', 'a', 'b'], [('send', b'a'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat unknown option [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
run(['-z', 'a', 'b'], [('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat TERM while expecting [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
import signal
run(['never', 'x'], [('wait', 0.4), ('sig', signal.SIGTERM), ('wait', 0.5)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat TERM while expecting with TIMEOUT 2 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
import signal
run(['TIMEOUT', '2', 'never', 'x'], [('wait', 0.4), ('sig', signal.SIGTERM), ('wait', 0.5)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat INT while expecting [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
import signal
run(['never', 'x'], [('wait', 0.4), ('sig', signal.SIGINT), ('wait', 0.5)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat INT while expecting with TIMEOUT 2 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
import signal
run(['TIMEOUT', '2', 'never', 'x'], [('wait', 0.4), ('sig', signal.SIGINT), ('wait', 0.5)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat HUP while expecting [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
import signal
run(['never', 'x'], [('wait', 0.4), ('sig', signal.SIGHUP), ('wait', 0.5)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat HUP while expecting with TIMEOUT 2 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
import signal
run(['TIMEOUT', '2', 'never', 'x'], [('wait', 0.4), ('sig', signal.SIGHUP), ('wait', 0.5)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat PIPE while expecting [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
import signal
run(['never', 'x'], [('wait', 0.4), ('sig', signal.SIGPIPE), ('wait', 0.5)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat PIPE while expecting with TIMEOUT 2 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
import signal
run(['TIMEOUT', '2', 'never', 'x'], [('wait', 0.4), ('sig', signal.SIGPIPE), ('wait', 0.5)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat HUP is ignored after HANGUP OFF [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
import signal
run(['HANGUP', 'OFF', 'never', 'x'], [('wait', 0.4), ('sig', signal.SIGHUP), ('wait', 0.4), ('send', b'never'), ('wait', 0.3)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat HANGUP ON restores the signal [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
import signal
run(['HANGUP', 'OFF', 'HANGUP', 'ON', 'never', 'x'], [('wait', 0.4), ('sig', signal.SIGHUP), ('wait', 0.5)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat USR1 kills it [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
import signal
run(['never', 'x'], [('wait', 0.4), ('sig', signal.SIGUSR1), ('wait', 0.5)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## chat TERM during a send delay [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > m.py <<'EOF_M'
import os, subprocess, sys, time, select, signal
chat = os.environ['BB_LINKS'] + '/chat'
def run(args, steps, timeout=6, sig=None, stdin_close=False):
    p = subprocess.Popen([chat] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_DFL))
    got = b''
    fd = p.stdout.fileno()
    def rd(wait):
        nonlocal got
        end = time.time() + wait
        while time.time() < end:
            r, _, _ = select.select([fd], [], [], 0.05)
            if r:
                d = os.read(fd, 1000)
                if not d: return False
                got += d
        return True
    for st in steps:
        if st[0] == 'send':
            try: p.stdin.write(st[1]); p.stdin.flush()
            except Exception as e: got += b'<<send failed>>'
        elif st[0] == 'wait': rd(st[1])
        elif st[0] == 'close': p.stdin.close()
        elif st[0] == 'sig': p.send_signal(st[1])
    rd(0.3)
    try: p.wait(timeout)
    except Exception:
        p.kill(); p.wait(); got += b'<<killed>>'
    err = p.stderr.read()
    import re
    err = re.sub(rb'BusyBox v[^\n]*multi-call binary', b'BANNER multi-call binary', err)
    print('rc=%s' % p.returncode)
    print('out=%r' % got)
    print('err=%r' % err)
EOF_M
python3 - <<'EOF_P'
exec(open('m.py').read())
import signal
run(['', 'a\\d\\db'], [('wait', 0.4), ('sig', signal.SIGTERM), ('wait', 1.0)])
EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
