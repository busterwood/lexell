## udhcpc --help (no long help option: usage)
bb udhcpc --help
## udhcpc bad option
bb udhcpc -X
## udhcpc bad -r address
bb udhcpc -r 1.2.3.999
## udhcpc unknown -x option name
bb udhcpc -x nosuch:1
## udhcpc malformed -x hex string
bb udhcpc -x 0x99:zz
## udhcpc unknown -O option name
bb udhcpc -O nosuch
## udhcpc bad -T number
bb udhcpc -T x
## udhcpc discover/offer/request/ack and the full bound environment [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py rich 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc -n exits 1 when there is no lease [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py silent 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -n -t 1 -T 1 -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc -t/-T retries and gives up [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py silent 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -n -t 2 -T 1 -v -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc discover retries, then a lease (tryagain wait) [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py offer3 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -t 1 -T 1 -A 1 -v -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc request retries then leasefail [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py noack 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -n -t 1 -T 1 -v -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc DHCPNAK restarts negotiation, then -n fails [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py nak1 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -n -t 1 -T 1 -v -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc offer without a server ID uses 0.0.0.0 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py nosid 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -v -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc default lease time [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py nolease 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -v -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc short lease is raised to 30 seconds [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py normal 10
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc -R -q releases on exit [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py normal 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -R -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc SIGTERM exits 0 without a release [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py normal 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -i v0 -s ./script.sh >out 2>err & P=$!
waitlog "script bound"
kill -TERM $P
wait $P; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc SIGTERM with -R releases [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py normal 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -R -i v0 -s ./script.sh >out 2>err & P=$!
waitlog "script bound"
kill -TERM $P
wait $P; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc SIGUSR1 renews [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py normal 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -i v0 -s ./script.sh >out 2>err & P=$!
waitlog "script bound"
kill -USR1 $P
waitlog "script renew"
kill -TERM $P
wait $P; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc SIGUSR2 releases and deconfigures [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py normal 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -i v0 -s ./script.sh >out 2>err & P=$!
waitlog "script bound"
kill -USR2 $P
waitmore "script deconfig"
sleep 0.2
kill -TERM $P
wait $P; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc SIGUSR2 then SIGUSR1 acquires a lease again [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py normal 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -i v0 -s ./script.sh >out 2>err & P=$!
waitlog "script bound"
kill -USR2 $P
waitmore "script deconfig"
kill -USR1 $P
waitmore "script bound"
kill -TERM $P
wait $P; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc -p pidfile holds our pid and is removed [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py normal 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -p ./u.pid "$@" >out 2>err & P=$!
waitlog "script bound"
kill -TERM $P
wait $P; echo rc=$?
echo "pidfile left: $(test -e u.pid && echo yes || echo no)"
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc -C leaves out the client identifier [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py normal 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -C -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc -V, -F and -r change the sent options [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py normal 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -V myvendor -F my.fqdn.example -r 10.0.0.7 -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc -x hostname, numeric hex and a quoted string [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py normal 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -x hostname:bbox -x 0x99:0102ff -x 14:'"dumpfile"' -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc default parameter request list [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py normal 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -v -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc -o drops the default list [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py normal 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -o -v -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc -O dns -O 42 -O 0x99 with -o [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py normal 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -o -O dns -O 42 -O 0x99 -v -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc hostname options are sanitized [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py badnames 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc RFC3396 option concatenation [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py concat 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc malformed options give empty or partial values [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py malformed 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc option overload scans the file field [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py overload 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc list options, 6rd, SIP-by-name and odd lengths [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py moreopts 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc -a declines an address that answers ARP [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py badip 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -n -t 1 -T 1 -a 100 -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc -a accepts an unused address [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py normal 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -a 100 -i v0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc missing -s script still runs [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py normal 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -q -i v0 -s ./nosuch.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc bad interface [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
ip link set lo up
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v0 up
ip addr add 10.0.0.2/24 dev v0
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
if [ -f u.pid ]; then
  if [ "$(cat u.pid)" = "$PPID" ]; then echo "pidfile ok" >> calls.log; else echo "pidfile BAD" >> calls.log; fi
fi
env | grep -E '^(interface|ip|siaddr|giaddr|boot_file|sname|mask|subnet|timezone|router|dns|hostname|bootsize|domain|swapsrv|rootpath|ipttl|mtu|broadcast|routes|nisdomain|nissrv|ntpsrv|wins|lease|serverid|message|vendor|tftp|bootfile|tzstr|tzdbstr|search|sipsrv|staticroutes|vlanid|vlanpriority|pxeconffile|pxepathprefix|reboottime|ip6rd|msstaticroutes|wpad|opt[0-9]+)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
chmod +x script.sh
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1]; lease=int(sys.argv[2])
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",67)); s.settimeout(.2)
def nip(a): return socket.inet_aton(a)
def o(c,d): return bytes([c,len(d)])+d
def u32(v): return struct.pack("!I",v&0xffffffff)
def s32(v): return struct.pack("!i",v)
def u16(v): return struct.pack("!H",v&0xffff)
RICH=(o(1,nip("255.255.255.0"))+o(2,s32(-3600))+o(3,nip("10.0.0.1"))+
 o(6,nip("10.0.0.1")+nip("8.8.8.8"))+o(12,b"myhost")+o(13,u16(8192))+
 o(15,b"example.com")+o(16,nip("10.0.0.9"))+o(17,b"/srv/root")+o(23,b"\x40")+
 o(26,u16(1500))+o(28,nip("10.0.0.255"))+
 o(33,nip("10.0.0.1")+nip("10.0.0.2"))+o(40,b"nis.example")+o(41,nip("10.0.0.3"))+
 o(42,nip("10.0.0.4"))+o(44,nip("10.0.0.5"))+o(56,b"hello message")+
 o(60,b"testvendor")+o(66,b"tftp.example")+o(67,b"pxelinux.0")+
 o(0x77,b"\x04corp\x07example\x03com\x00")+o(0x78,b"\x01"+nip("10.0.0.7"))+
 o(0x79,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0x84,u16(42))+o(0x85,b"\x05")+o(0xd1,b"pxe.conf")+
 o(0xd2,b"pxe/path")+o(0xd3,u32(0))+
 o(0xd4,bytes([0,32])+bytes(16)+nip("10.0.0.1"))+
 o(0xf9,bytes([24])+nip("10.0.0.0")[:3]+nip("10.0.0.1"))+
 o(0xfc,b"http://wpad/wpad.dat")+o(0x99,b"\xde\xad"))
def extra():
 if mode=="rich": return RICH
 if mode=="badnames": return o(12,b"-bad")+o(15,b"bad domain")+o(40,b"ok_host.name")+o(66,b"tftp_ok")+o(0x42,b"-srv")
 if mode=="concat": return o(6,nip("10.0.0.1")+nip("10.0.0.2"))+o(6,nip("10.0.0.3")+nip("10.0.0.4"))+o(0x99,b"\xde")+o(0x99,b"\xad")
 if mode=="malformed": return (o(0x79,bytes([33])+nip("10.0.0.0")[:4]+nip("10.0.0.1"))+
  o(0xd4,bytes([0,10])+bytes(16))+o(0x77,b"\xc0\xff")+o(0x78,b"\x02abc")+
  o(0x21,b"\x01\x02\x03")+o(0x0d,b"\x01"))
 return b""
def build(xid,mac,mt,yi,sid=True,lease=True):
 f=b"bootfile.bin"
 if mode=="overload": f=o(12,b"filehost")+o(0x99,b"\xaa")+b"\xff"
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,nip("0.0.0.0"),nip(yi),
  nip("10.0.0.5"),nip("10.0.0.6"),mac+bytes(10),b"srvname",f,0x63825363)
 p+=o(53,bytes([mt]))
 if sid: p+=o(54,nip("10.0.0.1"))
 if lease: p+=o(51,u32(lease))
 if mode=="overload": p+=o(52,b"\x01")
 return p+extra()+b"\xff"
def send(p):
 try: s.sendto(p,("10.0.0.255",68))
 except OSError as e: log.write("send error %s\n"%e)
dis=0
reqs=0
log.write("ready\n")
while True:
 try: data,addr=s.recvfrom(4096)
 except socket.timeout: continue
 except KeyboardInterrupt: break
 if len(data)<240: continue
 xid=struct.unpack("!I",data[4:8])[0]; mac=data[28:34]
 i=240; d={}
 while i<len(data) and data[i]!=255:
  c=data[i]
  if c==0: i+=1; continue
  l=data[i+1]; d[c]=data[i+2:i+2+l]; i+=2+l
 mt=d.get(53,b"\0")[0]
 name={1:"DISCOVER",3:"REQUEST",4:"DECLINE",7:"RELEASE"}.get(mt,"TYPE%d"%mt)
 parts=[]
 for c in (6,12,14,15,50,54,55,60,61,81,99):
  if c in d: parts.append("%d=%s"%(c,d[c].hex() if c in (6,55,81,99) else d[c].decode("latin1")))
 log.write(name+(" "+" ".join(parts) if parts else "")+"\n")
 if mode=="silent": continue
 if mt==1:
  dis+=1
  if mode=="nooffer" or (mode=="offer2" and dis==1) or (mode=="offer3" and dis<=2) or (mode=="nak1" and dis>1): continue
  if mode=="badip" and dis>1: continue
  send(build(xid,mac,2,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("OFFER\n")
 elif mt==3:
  if mode=="noack": continue
  reqs+=1
  if mode=="nak1" and reqs>1: continue
  if mode=="nak" or mode=="nak1": send(build(xid,mac,6,"0.0.0.0")); log.write("NAK\n")
  else: send(build(xid,mac,5,"10.0.0.1" if mode=="badip" else "10.0.0.2",sid=mode!="nosid",lease=mode!="nolease")); log.write("ACK\n")
EOF_SRV
unshare -n bash -c '
  ip link set lo up
  for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
  ip link set v1 up
  ip addr add 10.0.0.1/24 dev v1
  exec python3 srv.py silent 3600
' &
SP=$!
for i in $(seq 200); do [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
waitlog() {
  for i in $(seq 300); do grep -q -- "$1" calls.log 2>/dev/null && return 0; sleep 0.05; done
  echo "TIMEOUT waiting for $1"
  return 1
}
waitmore() {
  local n=$(grep -c -- "$1" calls.log 2>/dev/null)
  for i in $(seq 300); do
    local c=$(grep -c -- "$1" calls.log 2>/dev/null)
    [ "$c" -gt "$n" ] && return 0
    sleep 0.05
  done
  echo "TIMEOUT waiting for another $1"
  return 1
}
run() { timeout 20 "$BB_LINKS/udhcpc" "$@"; }

run -f -n -t 1 -i nosuch0 -s ./script.sh >out 2>err; echo rc=$?
sleep 0.3
kill $SP 2>/dev/null
wait $SP 2>/dev/null
echo "=== calls"
cat calls.log 2>/dev/null
echo "=== out"
cat out 2>/dev/null
echo "=== err"
cat err 2>/dev/null
echo "=== server"
cat server.log 2>/dev/null
unshare -rn bash t_inner.sh
## udhcpc -b backgrounds after leasefail (skipped: the daemon calls setsid and outlives the case process group, so it cannot be reaped) [skip]
# bb udhcpc -f -b ...
## udhcpc -vv packet dump (skipped: the dump prints the random transaction id) [skip]
# bb udhcpc -f -q -vv ...
