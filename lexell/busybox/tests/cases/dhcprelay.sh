# The cases below run the relay in the case's netns, a DHCP client in a
# client netns on c1 and a server in a server netns on s1.  Replies go to the
# giaddr (the relay's address on the client interface), as RFC 1542 says.
mksrv() {
cat > srv.py <<'EOF_SRV'
import socket,struct,sys
mode=sys.argv[1] if len(sys.argv)>1 else "normal"
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.setsockopt(socket.SOL_SOCKET,25,b"s1\0")
s.bind(("0.0.0.0",67)); s.settimeout(20)
def o(c,d): return bytes([c,len(d)])+d
def build(xid,mac,mt,yi,gi,ci,op=2):
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",op,1,6,0,xid,0,0,socket.inet_aton(ci),socket.inet_aton(yi),socket.inet_aton("10.30.0.2"),socket.inet_aton(gi),mac+bytes(10),b"",b"",0x63825363)
 return p+o(53,bytes([mt]))+o(54,socket.inet_aton("10.30.0.2"))+o(51,struct.pack("!I",600))+b"\xff"
log.write("ready\n")
while True:
 try: d,a=s.recvfrom(4096)
 except socket.timeout: break
 if len(d)<240: continue
 xid=struct.unpack("!I",d[4:8])[0]; mac=d[28:34]; gi=d[24:28]; ci=d[12:16]
 i=240; opts={}
 while i<len(d) and d[i]!=255:
  c=d[i]
  if c==0: i+=1; continue
  l=d[i+1]; opts[c]=d[i+2:i+2+l]; i+=2+l
 mt=opts.get(53,b"\0")[0]
 log.write("type=%d xid=%08x giaddr=%s ciaddr=%s chaddr=%s\n"%(mt,xid,socket.inet_ntoa(gi),socket.inet_ntoa(ci),mac.hex()))
 gi_s=socket.inet_ntoa(gi)
 dst=gi_s if gi!=b"\0\0\0\0" else "255.255.255.255"
 if mode=="silent": continue
 if mode=="unknown-xid":
  s.sendto(build(xid^1,mac,2,"10.20.0.9",gi_s,socket.inet_ntoa(ci)),(dst,67)); log.write("sent type=2 to %s:67 xid=%08x\n"%(dst,xid^1)); continue
 if mode=="badop":
  s.sendto(build(xid,mac,2,"10.20.0.9",gi_s,socket.inet_ntoa(ci),op=3),(dst,67)); log.write("sent badop\n"); continue
 if mode=="wrongtype":
  s.sendto(build(xid,mac,8,"10.20.0.9",gi_s,socket.inet_ntoa(ci)),(dst,67)); log.write("sent type=8\n"); continue
 if mt==1: s.sendto(build(xid,mac,2,"10.20.0.9",gi_s,socket.inet_ntoa(ci)),(dst,67)); log.write("sent type=2 to %s:67\n"%dst)
 elif mt==3:
  if mode=="nak": s.sendto(build(xid,mac,6,"0.0.0.0",gi_s,socket.inet_ntoa(ci)),(dst,67)); log.write("sent type=6 to %s:67\n"%dst)
  else: s.sendto(build(xid,mac,5,"10.20.0.9",gi_s,socket.inet_ntoa(ci)),(dst,67)); log.write("sent type=5 to %s:67\n"%dst)
 elif mt==8:
  s.sendto(build(xid,mac,5,"0.0.0.0",gi_s,socket.inet_ntoa(ci)),(dst,67)); log.write("sent type=5 to %s:67\n"%dst)
EOF_SRV
cat > cli.py <<'EOF_CLI'
import socket,struct,sys
mode=sys.argv[1]; xid=int(sys.argv[2],16); mac=bytes.fromhex(sys.argv[3])
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",68)); s.settimeout(2)
def o(c,d): return bytes([c,len(d)])+d
def build(mt,extra=b"",ci="0.0.0.0",op=1,cookie=0x63825363):
 return struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",op,1,6,0,xid,0,0,socket.inet_aton(ci),socket.inet_aton("0.0.0.0"),socket.inet_aton("0.0.0.0"),socket.inet_aton("0.0.0.0"),mac+bytes(10),b"",b"",cookie)+o(53,bytes([mt]))+extra+b"\xff"
def recv(label):
 try: d,a=s.recvfrom(4096)
 except socket.timeout: print(label,"TIMEOUT"); return None
 i=240; opts={}
 while i<len(d) and d[i]!=255:
  c=d[i]
  if c==0: i+=1; continue
  l=d[i+1]; opts[c]=d[i+2:i+2+l]; i+=2+l
 print(label,"op=%d yiaddr=%s giaddr=%s xid=%08x opts=%s"%(d[0],socket.inet_ntoa(d[16:20]),socket.inet_ntoa(d[24:28]),struct.unpack("!I",d[4:8])[0],[(k,opts[k].hex()) for k in sorted(opts)]))
 return d,opts
if mode=="basic":
 s.sendto(build(1),("255.255.255.255",67)); r=recv("OFFER")
 if r:
  d,opts=r; s.sendto(build(3,o(50,d[16:20])+o(54,opts[54])),("255.255.255.255",67)); recv("ACK")
 s.sendto(build(8,ci="10.20.0.2"),("255.255.255.255",67)); recv("ACK-INFORM")
elif mode=="request":
 s.sendto(build(3,o(50,bytes.fromhex("0a140009"))),("255.255.255.255",67)); recv("NAK")
elif mode=="wrongtypes":
 s.sendto(build(2),("255.255.255.255",67))                       # an OFFER from a client: not forwarded
 s.sendto(build(0,op=2),("255.255.255.255",67))                   # a BOOTREPLY with no message type
 s.sendto(build(1,cookie=0xdeadbeef),("255.255.255.255",67))      # wrong magic: dropped on receipt
 s.sendto(b"short",("255.255.255.255",67))
 s.sendto(build(1),("255.255.255.255",67)); r=recv("OFFER")
 if r:
  d,opts=r; s.sendto(build(3,o(50,d[16:20])+o(54,opts[54])),("255.255.255.255",67)); recv("ACK")
elif mode=="noop":
 s.sendto(build(1),("255.255.255.255",67)); recv("OFFER")
EOF_CLI
cat > srv3.py <<'EOF_SRV3'
import socket,struct,sys
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1); s.setsockopt(socket.SOL_SOCKET,25,b"s1\0")
s.bind(("0.0.0.0",67)); s.settimeout(20)
def o(c,d): return bytes([c,len(d)])+d
def build(xid,mac,mt,yi,gi,ci):
 p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",2,1,6,0,xid,0,0,socket.inet_aton(ci),socket.inet_aton(yi),socket.inet_aton("10.30.0.2"),socket.inet_aton(gi),mac+bytes(10),b"",b"",0x63825363)
 return p+o(53,bytes([mt]))+o(54,socket.inet_aton("10.30.0.2"))+o(51,struct.pack("!I",600))+b"\xff"
log.write("ready\n")
while True:
 try: d,a=s.recvfrom(4096)
 except socket.timeout: break
 if len(d)<240: continue
 xid=struct.unpack("!I",d[4:8])[0]; mac=d[28:34]; gi=d[24:28]; ci=d[12:16]
 i=240; opts={}
 while i<len(d) and d[i]!=255:
  c=d[i]
  if c==0: i+=1; continue
  l=d[i+1]; opts[c]=d[i+2:i+2+l]; i+=2+l
 mt=opts.get(53,b"\0")[0]
 gi_s=socket.inet_ntoa(gi)
 log.write("type=%d xid=%08x giaddr=%s chaddr=%s\n"%(mt,xid,gi_s,mac.hex()))
 dst=gi_s if gi!=b"\0\0\0\0" else "255.255.255.255"
 # the last giaddr byte picks the client subnet
 yi="10.%s.0.9" % gi_s.split(".")[1]
 if mt==1: s.sendto(build(xid,mac,2,yi,gi_s,socket.inet_ntoa(ci)),(dst,67)); log.write("sent type=2 %s to %s:67\n"%(yi,dst))
 elif mt==3: s.sendto(build(xid,mac,5,yi,gi_s,socket.inet_ntoa(ci)),(dst,67)); log.write("sent type=5 %s to %s:67\n"%(yi,dst))
EOF_SRV3
cat > inner_cli.sh <<'EOF_IC'
ip link set lo up
for i in $(seq 200); do ip link show c1 >/dev/null 2>&1 && break; sleep 0.05; done
ip link set c1 up; ip addr add 10.20.0.2/24 dev c1; ip route add 255.255.255.255/32 dev c1
sleep 1
exec python3 cli.py "$1" 11223344 0200000000aa
EOF_IC
cat > inner_srv.sh <<'EOF_IS'
ip link set lo up
for i in $(seq 200); do ip link show s1 >/dev/null 2>&1 && break; sleep 0.05; done
ip link set s1 up; ip addr add 10.30.0.2/24 dev s1; ip route add 10.20.0.0/24 via 10.30.0.1
exec python3 srv.py "$1"
EOF_IS
cat > inner_srv3.sh <<'EOF_IS3'
ip link set lo up
for i in $(seq 200); do ip link show s1 >/dev/null 2>&1 && break; sleep 0.05; done
ip link set s1 up; ip addr add 10.30.0.2/24 dev s1
ip route add 10.20.0.0/24 via 10.30.0.1; ip route add 10.21.0.0/24 via 10.30.0.1
exec python3 srv3.py
EOF_IS3
}
mksrv
cat > helpers.sh <<'EOF_H'
# One client iface c0, one server iface s0.
onecl() { # $1 server mode, $2 client mode, rest: relay args
    rm -f server.log
    ip link set lo up
    ip link add c0 address 02:00:00:00:00:01 type veth peer name c1 address 02:00:00:00:00:02
    ip link add s0 address 02:00:00:00:00:11 type veth peer name s1 address 02:00:00:00:00:12
    ip link set c0 up; ip addr add 10.20.0.1/24 dev c0
    ip link set s0 up; ip addr add 10.30.0.1/24 dev s0; ip route add 255.255.255.255/32 dev s0
    unshare -n bash inner_cli.sh "$2" > cli.out 2> cli.err &
    CL=$!
    for i in $(seq 200); do [ "$(readlink /proc/$CL/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
    for i in $(seq 200); do ip link set c1 netns $CL 2>/dev/null && break; sleep 0.05; done
    unshare -n bash inner_srv.sh "$1" > srv.out 2> srv.err &
    SV=$!
    for i in $(seq 200); do [ "$(readlink /proc/$SV/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
    for i in $(seq 200); do ip link set s1 netns $SV 2>/dev/null && break; sleep 0.05; done
    for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
    shift 2
    timeout 15 "$BB_LINKS/dhcprelay" c0 s0 "$@" > relay.out 2> relay.err &
    RL=$!
    wait $CL; echo client_rc=$?
    sleep 0.3
    kill $RL $SV 2>/dev/null
    wait $RL $SV 2>/dev/null
    echo "=== server"; cat server.log
    echo "=== client"; cat cli.out
    echo "=== relay"; cat relay.err
}
# Two client ifaces c0,d0 and two clients on 10.20.0.0/24 and 10.21.0.0/24.
twocl() {
    rm -f server.log
    ip link set lo up
    ip link add c0 address 02:00:00:00:00:01 type veth peer name c1 address 02:00:00:00:00:02
    ip link add d0 address 02:00:00:00:00:21 type veth peer name d1 address 02:00:00:00:00:22
    ip link add s0 address 02:00:00:00:00:11 type veth peer name s1 address 02:00:00:00:00:12
    ip link set c0 up; ip addr add 10.20.0.1/24 dev c0
    ip link set d0 up; ip addr add 10.21.0.1/24 dev d0
    ip link set s0 up; ip addr add 10.30.0.1/24 dev s0; ip route add 255.255.255.255/32 dev s0
    unshare -n bash -c 'ip link set lo up
for i in $(seq 200); do ip link show c1 >/dev/null 2>&1 && break; sleep 0.05; done
ip link set c1 up; ip addr add 10.20.0.2/24 dev c1; ip route add 255.255.255.255/32 dev c1
sleep 1
exec python3 cli.py basic 11223344 0200000000aa' > cli1.out 2> cli1.err &
    C1=$!
    for i in $(seq 200); do [ "$(readlink /proc/$C1/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
    for i in $(seq 200); do ip link set c1 netns $C1 2>/dev/null && break; sleep 0.05; done
    unshare -n bash -c 'ip link set lo up
for i in $(seq 200); do ip link show d1 >/dev/null 2>&1 && break; sleep 0.05; done
ip link set d1 up; ip addr add 10.21.0.2/24 dev d1; ip route add 255.255.255.255/32 dev d1
sleep 1
exec python3 cli.py basic aabbccdd 0200000000bb' > cli2.out 2> cli2.err &
    C2=$!
    for i in $(seq 200); do [ "$(readlink /proc/$C2/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
    for i in $(seq 200); do ip link set d1 netns $C2 2>/dev/null && break; sleep 0.05; done
    unshare -n bash inner_srv3.sh > srv.out 2> srv.err &
    SV=$!
    for i in $(seq 200); do [ "$(readlink /proc/$SV/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break; sleep 0.05; done
    for i in $(seq 200); do ip link set s1 netns $SV 2>/dev/null && break; sleep 0.05; done
    for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
    timeout 20 "$BB_LINKS/dhcprelay" c0,d0 s0 > relay.out 2> relay.err &
    RL=$!
    wait $C1 $C2; echo clients_done
    sleep 0.3
    kill $RL $SV 2>/dev/null
    wait $RL $SV 2>/dev/null
    echo "=== server"; cat server.log
    echo "=== client1"; cat cli1.out
    echo "=== client2"; cat cli2.out
    echo "=== relay"; cat relay.err
}
EOF_H
netcase() {
    printf '. ./helpers.sh\n%s\n' "$1" > t_inner.sh
    unshare -rn bash t_inner.sh
}

## dhcprelay --help
bb dhcprelay --help
## dhcprelay with no operands shows usage and exits 1
bb dhcprelay
## dhcprelay bad server IP
bb dhcprelay lo lo badip
## dhcprelay an unknown interface
bb dhcprelay c0 noexist
## dhcprelay forwards discover/offer/request/ack and inform [timeout=40]
netcase 'onecl normal basic'
## dhcprelay forwards a NAK [timeout=40]
netcase 'onecl nak request'
## dhcprelay drops packets that are not client requests [timeout=40]
netcase 'onecl normal wrongtypes'
## dhcprelay drops a reply with an unknown xid [timeout=40]
netcase 'onecl unknown-xid noop'
## dhcprelay drops a reply that is not a BOOTREPLY [timeout=40]
netcase 'onecl badop noop'
## dhcprelay drops a reply that is not OFFER/ACK/NAK [timeout=40]
netcase 'onecl wrongtype noop'
## dhcprelay SERVER_IP sends requests by unicast [timeout=40]
netcase 'onecl normal basic 10.30.0.2'
## dhcprelay two client interfaces route each reply to its client [timeout=50]
netcase 'twocl'
## dhcprelay expired xid entries (skipped: an entry lives 120 s, too slow for a case) [skip]
## dhcprelay the 15 s select timeout (skipped: nothing observable happens) [skip]
