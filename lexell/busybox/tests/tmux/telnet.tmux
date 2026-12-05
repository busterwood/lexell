## telnet character mode when the server echoes
$ cat > srv.py <<'EOF'
$ import socket, sys, os, signal, time
$ signal.alarm(25)
$ mode = sys.argv[1]
$ s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
$ s.bind(('127.0.0.1', 23)); s.listen(1)
$ open('ready', 'w').close()
$ c, _ = s.accept()
$ IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
$ if mode == 'char':
$     c.sendall(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 31]) + b'login: ')
$ else:
$     c.sendall(b'login: ')
$ rx = b''
$ while True:
$     d = c.recv(4096)
$     if not d: break
$     rx += d
$     plain = bytes(b for b in d if b >= 32 or b in (10, 13))
$     if mode == 'char':
$         c.sendall(plain)
$     elif b'\n' in d:
$         c.sendall(b'got: ' + plain.strip() + b'\r\n')
$     if b'q' in d and mode == 'char': break
$     if b'quit' in d: break
$ open('rx.log', 'wb').write(rx)
$ c.close()
$ EOF
run unshare -rn bash -c 'ip link set lo up; python3 srv.py char & while [ ! -e ready ]; do sleep 0.05; done; "$BB_LINKS/telnet" 127.0.0.1; echo rc=$?; wait; od -An -c rx.log | head -5'
sleep 1
snap
type hello
sleep 0.3
snap
type q
wait
sleep 0.5
snap
## telnet line mode when the server does not echo
$ cat > srv.py <<'EOF'
$ import socket, sys, os, signal, time
$ signal.alarm(25)
$ mode = sys.argv[1]
$ s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
$ s.bind(('127.0.0.1', 23)); s.listen(1)
$ open('ready', 'w').close()
$ c, _ = s.accept()
$ IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
$ if mode == 'char':
$     c.sendall(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 31]) + b'login: ')
$ else:
$     c.sendall(b'login: ')
$ rx = b''
$ while True:
$     d = c.recv(4096)
$     if not d: break
$     rx += d
$     plain = bytes(b for b in d if b >= 32 or b in (10, 13))
$     if mode == 'char':
$         c.sendall(plain)
$     elif b'\n' in d:
$         c.sendall(b'got: ' + plain.strip() + b'\r\n')
$     if b'q' in d and mode == 'char': break
$     if b'quit' in d: break
$ open('rx.log', 'wb').write(rx)
$ c.close()
$ EOF
run unshare -rn bash -c 'ip link set lo up; python3 srv.py line & while [ ! -e ready ]; do sleep 0.05; done; "$BB_LINKS/telnet" 127.0.0.1; echo rc=$?; wait; od -An -c rx.log | head -5'
sleep 1
snap
type hi there
keys Enter
sleep 0.3
snap
type quit
keys Enter
wait
sleep 0.5
snap
## telnet escape key opens the console menu and e exits
$ cat > srv.py <<'EOF'
$ import socket, sys, os, signal, time
$ signal.alarm(25)
$ mode = sys.argv[1]
$ s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
$ s.bind(('127.0.0.1', 23)); s.listen(1)
$ open('ready', 'w').close()
$ c, _ = s.accept()
$ IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
$ if mode == 'char':
$     c.sendall(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 31]) + b'login: ')
$ else:
$     c.sendall(b'login: ')
$ rx = b''
$ while True:
$     d = c.recv(4096)
$     if not d: break
$     rx += d
$     plain = bytes(b for b in d if b >= 32 or b in (10, 13))
$     if mode == 'char':
$         c.sendall(plain)
$     elif b'\n' in d:
$         c.sendall(b'got: ' + plain.strip() + b'\r\n')
$     if b'q' in d and mode == 'char': break
$     if b'quit' in d: break
$ open('rx.log', 'wb').write(rx)
$ c.close()
$ EOF
run unshare -rn bash -c 'ip link set lo up; python3 srv.py char & while [ ! -e ready ]; do sleep 0.05; done; "$BB_LINKS/telnet" 127.0.0.1; echo rc=$?; wait; od -An -c rx.log | head -5'
sleep 1
type ab
sleep 0.3
keys C-]
sleep 0.3
snap
type e
wait
sleep 0.5
snap
## telnet console menu: l switches to line mode, c back
$ cat > srv.py <<'EOF'
$ import socket, sys, os, signal, time
$ signal.alarm(25)
$ mode = sys.argv[1]
$ s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
$ s.bind(('127.0.0.1', 23)); s.listen(1)
$ open('ready', 'w').close()
$ c, _ = s.accept()
$ IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
$ if mode == 'char':
$     c.sendall(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 31]) + b'login: ')
$ else:
$     c.sendall(b'login: ')
$ rx = b''
$ while True:
$     d = c.recv(4096)
$     if not d: break
$     rx += d
$     plain = bytes(b for b in d if b >= 32 or b in (10, 13))
$     if mode == 'char':
$         c.sendall(plain)
$     elif b'\n' in d:
$         c.sendall(b'got: ' + plain.strip() + b'\r\n')
$     if b'q' in d and mode == 'char': break
$     if b'quit' in d: break
$ open('rx.log', 'wb').write(rx)
$ c.close()
$ EOF
run unshare -rn bash -c 'ip link set lo up; python3 srv.py char & while [ ! -e ready ]; do sleep 0.05; done; "$BB_LINKS/telnet" 127.0.0.1; echo rc=$?; wait; od -An -c rx.log | head -5'
sleep 1
keys C-]
sleep 0.3
type l
sleep 0.3
snap
keys C-]
sleep 0.3
type c
sleep 0.3
snap
type q
wait
sleep 0.5
snap
## telnet console menu: unknown key continues
$ cat > srv.py <<'EOF'
$ import socket, sys, os, signal, time
$ signal.alarm(25)
$ mode = sys.argv[1]
$ s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
$ s.bind(('127.0.0.1', 23)); s.listen(1)
$ open('ready', 'w').close()
$ c, _ = s.accept()
$ IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
$ if mode == 'char':
$     c.sendall(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 31]) + b'login: ')
$ else:
$     c.sendall(b'login: ')
$ rx = b''
$ while True:
$     d = c.recv(4096)
$     if not d: break
$     rx += d
$     plain = bytes(b for b in d if b >= 32 or b in (10, 13))
$     if mode == 'char':
$         c.sendall(plain)
$     elif b'\n' in d:
$         c.sendall(b'got: ' + plain.strip() + b'\r\n')
$     if b'q' in d and mode == 'char': break
$     if b'quit' in d: break
$ open('rx.log', 'wb').write(rx)
$ c.close()
$ EOF
run unshare -rn bash -c 'ip link set lo up; python3 srv.py char & while [ ! -e ready ]; do sleep 0.05; done; "$BB_LINKS/telnet" 127.0.0.1; echo rc=$?; wait; od -An -c rx.log | head -5'
sleep 1
keys C-]
sleep 0.3
type x
sleep 0.3
snap
type q
wait
sleep 0.5
snap
## telnet Ctrl-C in line mode opens the menu
$ cat > srv.py <<'EOF'
$ import socket, sys, os, signal, time
$ signal.alarm(25)
$ mode = sys.argv[1]
$ s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
$ s.bind(('127.0.0.1', 23)); s.listen(1)
$ open('ready', 'w').close()
$ c, _ = s.accept()
$ IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
$ if mode == 'char':
$     c.sendall(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 31]) + b'login: ')
$ else:
$     c.sendall(b'login: ')
$ rx = b''
$ while True:
$     d = c.recv(4096)
$     if not d: break
$     rx += d
$     plain = bytes(b for b in d if b >= 32 or b in (10, 13))
$     if mode == 'char':
$         c.sendall(plain)
$     elif b'\n' in d:
$         c.sendall(b'got: ' + plain.strip() + b'\r\n')
$     if b'q' in d and mode == 'char': break
$     if b'quit' in d: break
$ open('rx.log', 'wb').write(rx)
$ c.close()
$ EOF
run unshare -rn bash -c 'ip link set lo up; python3 srv.py line & while [ ! -e ready ]; do sleep 0.05; done; "$BB_LINKS/telnet" 127.0.0.1; echo rc=$?; wait; od -An -c rx.log | head -5'
sleep 1
keys C-c
sleep 0.3
snap
type e
wait
sleep 0.5
snap
## telnet Ctrl-C in character mode is sent to the server
$ cat > srv.py <<'EOF'
$ import socket, sys, os, signal, time
$ signal.alarm(25)
$ mode = sys.argv[1]
$ s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
$ s.bind(('127.0.0.1', 23)); s.listen(1)
$ open('ready', 'w').close()
$ c, _ = s.accept()
$ IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
$ if mode == 'char':
$     c.sendall(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 31]) + b'login: ')
$ else:
$     c.sendall(b'login: ')
$ rx = b''
$ while True:
$     d = c.recv(4096)
$     if not d: break
$     rx += d
$     plain = bytes(b for b in d if b >= 32 or b in (10, 13))
$     if mode == 'char':
$         c.sendall(plain)
$     elif b'\n' in d:
$         c.sendall(b'got: ' + plain.strip() + b'\r\n')
$     if b'q' in d and mode == 'char': break
$     if b'quit' in d: break
$ open('rx.log', 'wb').write(rx)
$ c.close()
$ EOF
run unshare -rn bash -c 'ip link set lo up; python3 srv.py char & while [ ! -e ready ]; do sleep 0.05; done; "$BB_LINKS/telnet" 127.0.0.1; echo rc=$?; wait; od -An -c rx.log | head -5'
sleep 1
keys C-c
sleep 0.3
type q
wait
sleep 0.5
snap
## telnet SIGINT opens the menu in line mode
$ cat > srv.py <<'EOF'
$ import socket, sys, os, signal, time
$ signal.alarm(25)
$ mode = sys.argv[1]
$ s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
$ s.bind(('127.0.0.1', 23)); s.listen(1)
$ open('ready', 'w').close()
$ c, _ = s.accept()
$ IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
$ if mode == 'char':
$     c.sendall(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 31]) + b'login: ')
$ else:
$     c.sendall(b'login: ')
$ rx = b''
$ while True:
$     d = c.recv(4096)
$     if not d: break
$     rx += d
$     plain = bytes(b for b in d if b >= 32 or b in (10, 13))
$     if mode == 'char':
$         c.sendall(plain)
$     elif b'\n' in d:
$         c.sendall(b'got: ' + plain.strip() + b'\r\n')
$     if b'q' in d and mode == 'char': break
$     if b'quit' in d: break
$ open('rx.log', 'wb').write(rx)
$ c.close()
$ EOF
run unshare -rn bash -c 'ip link set lo up; python3 srv.py line & while [ ! -e ready ]; do sleep 0.05; done; "$BB_LINKS/telnet" 127.0.0.1; echo rc=$?; wait; od -An -c rx.log | head -5'
sleep 1
signal INT telnet
sleep 0.3
snap
type e
wait
sleep 0.5
snap
## telnet SIGINT opens the menu in character mode
$ cat > srv.py <<'EOF'
$ import socket, sys, os, signal, time
$ signal.alarm(25)
$ mode = sys.argv[1]
$ s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
$ s.bind(('127.0.0.1', 23)); s.listen(1)
$ open('ready', 'w').close()
$ c, _ = s.accept()
$ IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
$ if mode == 'char':
$     c.sendall(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 31]) + b'login: ')
$ else:
$     c.sendall(b'login: ')
$ rx = b''
$ while True:
$     d = c.recv(4096)
$     if not d: break
$     rx += d
$     plain = bytes(b for b in d if b >= 32 or b in (10, 13))
$     if mode == 'char':
$         c.sendall(plain)
$     elif b'\n' in d:
$         c.sendall(b'got: ' + plain.strip() + b'\r\n')
$     if b'q' in d and mode == 'char': break
$     if b'quit' in d: break
$ open('rx.log', 'wb').write(rx)
$ c.close()
$ EOF
run unshare -rn bash -c 'ip link set lo up; python3 srv.py char & while [ ! -e ready ]; do sleep 0.05; done; "$BB_LINKS/telnet" 127.0.0.1; echo rc=$?; wait; od -An -c rx.log | head -5'
sleep 1
signal INT telnet
sleep 0.3
snap
type l
sleep 0.3
snap
type q
wait
sleep 0.5
snap
## telnet SIGWINCH sends the window size again
$ cat > srv.py <<'EOF'
$ import socket, sys, os, signal, time
$ signal.alarm(25)
$ mode = sys.argv[1]
$ s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
$ s.bind(('127.0.0.1', 23)); s.listen(1)
$ open('ready', 'w').close()
$ c, _ = s.accept()
$ IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
$ if mode == 'char':
$     c.sendall(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 31]) + b'login: ')
$ else:
$     c.sendall(b'login: ')
$ rx = b''
$ while True:
$     d = c.recv(4096)
$     if not d: break
$     rx += d
$     plain = bytes(b for b in d if b >= 32 or b in (10, 13))
$     if mode == 'char':
$         c.sendall(plain)
$     elif b'\n' in d:
$         c.sendall(b'got: ' + plain.strip() + b'\r\n')
$     if b'q' in d and mode == 'char': break
$     if b'quit' in d: break
$ open('rx.log', 'wb').write(rx)
$ c.close()
$ EOF
run unshare -rn bash -c 'ip link set lo up; python3 srv.py char & while [ ! -e ready ]; do sleep 0.05; done; "$BB_LINKS/telnet" 127.0.0.1; echo rc=$?; wait; od -An -c rx.log | head -5'
sleep 1
signal WINCH telnet
sleep 0.5
type q
wait
sleep 0.5
snap
## telnet SIGWINCH before NAWS is negotiated sends nothing
$ cat > srv.py <<'EOF'
$ import socket, sys, os, signal, time
$ signal.alarm(25)
$ mode = sys.argv[1]
$ s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
$ s.bind(('127.0.0.1', 23)); s.listen(1)
$ open('ready', 'w').close()
$ c, _ = s.accept()
$ IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
$ if mode == 'char':
$     c.sendall(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 31]) + b'login: ')
$ else:
$     c.sendall(b'login: ')
$ rx = b''
$ while True:
$     d = c.recv(4096)
$     if not d: break
$     rx += d
$     plain = bytes(b for b in d if b >= 32 or b in (10, 13))
$     if mode == 'char':
$         c.sendall(plain)
$     elif b'\n' in d:
$         c.sendall(b'got: ' + plain.strip() + b'\r\n')
$     if b'q' in d and mode == 'char': break
$     if b'quit' in d: break
$ open('rx.log', 'wb').write(rx)
$ c.close()
$ EOF
run unshare -rn bash -c 'ip link set lo up; python3 srv.py line & while [ ! -e ready ]; do sleep 0.05; done; "$BB_LINKS/telnet" 127.0.0.1; echo rc=$?; wait; od -An -c rx.log | head -5'
sleep 1
signal WINCH telnet
sleep 0.5
type quit
keys Enter
wait
sleep 0.5
snap
