# The netns cases below run a DHCP server in its own netns on v1 and an
# AF_INET UDP client on v0, as root in a user and network namespace.
cat > helpers.sh <<'EOF_H'
mkcli() {
cat > cli.py <<'EOF_CLI'
import socket,struct,sys,time
A=bytes.fromhex("02000000000001")   # v0's own MAC: unicast replies reach v0
B=bytes.fromhex("020000000000bb")
xid=0x12345678
def o(c,d): return bytes([c,len(d)])+d
def build(mac,mt,extra=b"",ci="0.0.0.0",flags=0x8000,msgtype=True):
    p=struct.pack("!BBBBIHH4s4s4s4s16s64s128sI",1,1,6,0,xid,0,flags,
        socket.inet_aton(ci),socket.inet_aton("0.0.0.0"),socket.inet_aton("0.0.0.0"),socket.inet_aton("0.0.0.0"),
        mac+bytes(10),b"",b"",0x63825363)
    if msgtype: p+=o(53,bytes([mt]))
    return p+extra+b"\xff"
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
s.bind(("0.0.0.0",68)); s.settimeout(2)
def send(p): s.sendto(p,("255.255.255.255",67))
def recv(tag):
    try: d,a=s.recvfrom(4096)
    except socket.timeout:
        print(tag,"TIMEOUT"); return None
    i=240; opts={}
    while i<len(d) and d[i]!=255:
        c=d[i]
        if c==0: i+=1; continue
        l=d[i+1]; opts[c]=d[i+2:i+2+l]; i+=2+l
    print(tag,"op=%d"%d[0],"yi="+socket.inet_ntoa(d[16:20]),"si="+socket.inet_ntoa(d[20:24]),
        "sname="+d[44:108].split(b"\0")[0].decode(),"file="+d[108:236].split(b"\0")[0].decode())
    print(tag," ".join("%d:%s"%(k,opts[k].hex()) for k in sorted(opts)))
    return d,opts
host=o(12,b"myhost")
def basic():
    send(build(A,1,host+o(55,bytes([1,3,6,12,15,28,51]))))
    r=recv("OFFER")
    if not r: return
    d,opts=r; yi=d[16:20]
    send(build(A,3,o(50,yi)+o(54,opts[54])+host))
    recv("ACK")
    send(build(A,3,host,ci=socket.inet_ntoa(yi)))          # renew: ciaddr
    recv("RENEW")
    send(build(A,8,b"",ci="10.9.0.99"))                    # inform
    recv("INFORM")
    send(build(A,7,o(54,opts[54]),ci=socket.inet_ntoa(yi)))  # release
    time.sleep(.2)
mode=sys.argv[1]
if mode=="basic": basic()
elif mode=="requested":
    send(build(A,1,o(50,bytes.fromhex("0a09000c"))))
    r=recv("OFFER-req")
    if r:
        d,opts=r
        send(build(A,3,o(50,bytes.fromhex("0a09000d"))+o(54,opts[54])))
        recv("NAK-wrong")
        send(build(A,3,o(50,d[16:20])))                    # INIT-REBOOT, no server id
        recv("ACK-initreboot")
elif mode=="static":
    send(build(A,1,host))
    recv("OFFER-static")
    send(build(A,0,msgtype=False))                         # old BOOTP client
    recv("BOOTP")
elif mode=="bootp":
    send(build(B,0,msgtype=False))
    recv("BOOTP-unknown")
elif mode=="decline":
    send(build(A,1))
    r=recv("OFFER")
    if r:
        d,opts=r
        send(build(A,3,o(50,d[16:20])+o(54,opts[54])))
        recv("ACK")
        send(build(A,4,o(50,d[16:20])+o(54,opts[54])))
        time.sleep(.2)
        send(build(B,1))
        recv("OFFER-B")
elif mode=="release":
    send(build(A,1))
    r=recv("OFFER")
    if r:
        d,opts=r
        send(build(A,3,o(50,d[16:20])+o(54,opts[54])))
        recv("ACK")
        send(build(B,1))
        recv("OFFER-B-full")
        send(build(A,7,o(54,opts[54]),ci=socket.inet_ntoa(d[16:20])))
        time.sleep(1.2)
        send(build(B,1))
        recv("OFFER-B-after-release")
elif mode=="full":
    send(build(A,1)); recv("OFFER-A")
    send(build(B,1)); recv("OFFER-B")
elif mode=="renew-only":
    send(build(A,3,host,ci="10.9.0.10"))
    recv("RENEW-unknown")
EOF_CLI
}
# Write a lease file: written_at=now-AGE, then "mac ip hostname rel" records.
mkleases() {
cat > mkleases.py <<'EOF_ML'
import struct,sys,socket,time
age=int(sys.argv[1])
now=int(time.time())-age
b=struct.pack("!Q",now)
for rec in sys.argv[2:]:
    mac,ip,host,rel=rec.split(",")
    b+=struct.pack("!I",int(rel))+socket.inet_aton(ip)+bytes.fromhex(mac)
    b+=host.encode().ljust(20,b"\0")+b"\0\0"
open("leases","wb").write(b)
EOF_ML
}
showleases() {
cat > showleases.py <<'EOF_SL'
import struct,socket
try: b=open("leases","rb").read()
except FileNotFoundError:
    print("no leases file"); raise SystemExit
print("hdr",len(b)>=8)
i=8
while i+36<=len(b):
    rec=b[i:i+36]; i+=36
    rel=struct.unpack("!I",rec[0:4])[0]
    ip=socket.inet_ntoa(rec[4:8]); mac=":".join("%02x"%x for x in rec[8:14])
    host=rec[14:34].split(b"\0")[0].decode()
    bucket="expired" if rel==0 else ("0-59" if rel<60 else ("60-199" if rel<200 else ("200-500" if rel<500 else "500+")))
    print(mac,ip,host,bucket)
EOF_SL
}
startserver() { # $1=config, rest: udhcpd options
    cat > srv_inner.sh <<EOF_SI
ip link set lo up
for i in \$(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
ip link set v1 up
ip addr add 10.9.0.1/24 dev v1
exec "\$BB_LINKS/udhcpd" -f $* $1
EOF_SI
    ip link set lo up
    ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
    ip link set v0 up
    ip addr add 10.9.0.2/24 dev v0
    ip route add 255.255.255.255/32 dev v0
    ip addr add 10.9.0.10/24 dev v0
    ip addr add 10.9.0.11/24 dev v0
    ip addr add 10.9.0.12/24 dev v0
    ip addr add 10.9.0.99/24 dev v0
    unshare -n bash srv_inner.sh >srv.err 2>&1 &
    SP=$!
    for i in $(seq 200); do
        [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break
        sleep 0.05
    done
    for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
    for i in $(seq 200); do grep -q started srv.err 2>/dev/null && break; sleep 0.05; done
    sleep 0.3
}
stopserver() {
    kill $SP 2>/dev/null
    wait $SP 2>/dev/null
    echo "=== server"; cat srv.err
    echo "=== leases"; showleases
    rm -f leases
}
runcli() { timeout 20 python3 cli.py "$@"; }
EOF_H
netcase() {
    printf '. ./helpers.sh\n%s\n' "$1" > t_inner.sh
    unshare -rn bash t_inner.sh
}

## udhcpd --help (no long help option: usage)
bb udhcpd --help
## udhcpd bad option
bb udhcpd -X
## udhcpd bad -a number
bb udhcpd -f -a x
## udhcpd bad -I address
bb udhcpd -f -I 1.2.3.999
## udhcpd missing config file: defaults, then the socket error
bb udhcpd -f nope.conf
## udhcpd bad start/end range in the config
printf 'start 10.0.0.5\nend 10.0.0.1\n' > c.conf
bb udhcpd -f c.conf
## udhcpd config line with one token; unknown keywords are ignored; case-insensitive keywords
printf 'start\nSTART 10.0.0.5\nEnd 10.0.0.6\nbogus 1\n' > c.conf
bb udhcpd -f c.conf
## udhcpd unparsable static_lease and option values reset to the defaults
printf 'start 10.0.0.5\nend 10.0.0.6\nstatic_lease zz 10.0.0.5\noption dns nosuch\noption lease xx\n' > c.conf
bb udhcpd -f c.conf
## udhcpd unknown option name in the config is fatal
printf 'start 10.0.0.5\nend 10.0.0.6\noption nosuch:1\n' > c.conf
bb udhcpd -f c.conf
## udhcpd malformed hex value for a numeric option is fatal
printf 'start 10.0.0.5\nend 10.0.0.6\noption 0x99:zz\n' > c.conf
bb udhcpd -f c.conf

## udhcpd discover/offer/request/ack, renew, inform, release; options, siaddr, sname, boot_file [timeout=40]
cat > c.conf <<'EOF_C'
start 10.9.0.10
end 10.9.0.20
interface v1
lease_file leases
pidfile udhcpd.pid
option subnet 255.255.255.0
opt router 10.9.0.1
option dns 10.9.0.53 10.9.0.54
option lease 120
option hostname confighost
sname servername
boot_file pxelinux.0
siaddr 10.9.0.5
EOF_C
netcase 'mkcli
startserver c.conf -v -a 0
runcli basic; echo rc=$?
sleep 0.2
stopserver'
## udhcpd static lease (and its hostname), and a BOOTP client [timeout=40]
cat > c.conf <<'EOF_C'
start 10.9.0.10
end 10.9.0.12
interface v1
lease_file leases
pidfile udhcpd.pid
static_lease 02:00:00:00:00:01 10.9.0.50 statichost
option subnet 255.255.255.0
option hostname confighost
EOF_C
netcase 'mkcli
startserver c.conf -v -a 0
runcli static; echo rc=$?
sleep 0.2
stopserver'
## udhcpd BOOTP client without a static lease gets nothing [timeout=40]
cat > c.conf <<'EOF_C'
start 10.9.0.10
end 10.9.0.12
interface v1
lease_file leases
pidfile udhcpd.pid
static_lease 02:00:00:00:00:01 10.9.0.50 statichost
EOF_C
netcase 'mkcli
startserver c.conf -v -a 0
runcli bootp; echo rc=$?
sleep 0.2
stopserver'
## udhcpd requested IP in range is offered; a wrong IP is NAKed; INIT-REBOOT works [timeout=40]
cat > c.conf <<'EOF_C'
start 10.9.0.10
end 10.9.0.12
interface v1
lease_file leases
pidfile udhcpd.pid
option subnet 255.255.255.0
EOF_C
netcase 'mkcli
startserver c.conf -v -a 0
runcli requested; echo rc=$?
sleep 0.2
stopserver'
## udhcpd DECLINE marks the address unavailable [timeout=40]
cat > c.conf <<'EOF_C'
start 10.9.0.10
end 10.9.0.12
interface v1
lease_file leases
pidfile udhcpd.pid
option subnet 255.255.255.0
EOF_C
netcase 'mkcli
startserver c.conf -v -a 0
runcli decline; echo rc=$?
sleep 0.2
stopserver'
## udhcpd RELEASE frees the address for the next client [timeout=50]
cat > c.conf <<'EOF_C'
start 10.9.0.10
end 10.9.0.10
interface v1
lease_file leases
pidfile udhcpd.pid
option subnet 255.255.255.0
EOF_C
netcase 'mkcli
startserver c.conf -v -a 0
runcli release; echo rc=$?
sleep 0.2
stopserver'
## udhcpd no free IP addresses: the offer is abandoned [timeout=40]
cat > c.conf <<'EOF_C'
start 10.9.0.10
end 10.9.0.10
interface v1
lease_file leases
pidfile udhcpd.pid
option subnet 255.255.255.0
EOF_C
netcase 'mkcli
startserver c.conf -v -a 0
runcli full; echo rc=$?
sleep 0.2
stopserver'
## udhcpd a renewal from an unknown client is not answered [timeout=40]
cat > c.conf <<'EOF_C'
start 10.9.0.10
end 10.9.0.12
interface v1
lease_file leases
pidfile udhcpd.pid
EOF_C
netcase 'mkcli
startserver c.conf -v -a 0
runcli renew-only; echo rc=$?
sleep 0.2
stopserver'
## udhcpd reads its lease file, SIGUSR1 rewrites it, SIGTERM writes it and exits [timeout=40]
mkleases 0 020000000000aa,10.9.0.11,loadedA,600 020000000000bb,10.9.0.99,outside,700 020000000000cc,10.9.0.50,staticconf,800 020000000000dd,10.9.0.12,expired,0
cat > c.conf <<'EOF_C'
start 10.9.0.10
end 10.9.0.12
interface v1
lease_file leases
pidfile udhcpd.pid
static_lease 02:00:00:00:00:01 10.9.0.50 statichost
option subnet 255.255.255.0
EOF_C
netcase 'mkcli
startserver c.conf -v -a 0
runcli static; echo rc=$?
sleep 0.2
kill -USR1 $SP; sleep 0.3
kill -TERM $SP; sleep 0.2
wait $SP; echo "server rc=$?"
echo "=== server"; cat srv.err
echo "=== leases"; showleases
rm -f leases'
## udhcpd a lease file written more than 12 hours ago is ignored [timeout=40]
mkleases 50000 020000000000aa,10.9.0.11,oldlease,600
cat > c.conf <<'EOF_C'
start 10.9.0.10
end 10.9.0.12
interface v1
lease_file leases
pidfile udhcpd.pid
EOF_C
netcase 'mkcli
startserver c.conf -v -a 0
runcli full; echo rc=$?
sleep 0.2
stopserver'
## udhcpd auto_time writes the lease file with no traffic [timeout=40]
cat > c.conf <<'EOF_C'
start 10.9.0.10
end 10.9.0.12
interface v1
lease_file leases
pidfile udhcpd.pid
auto_time 1
EOF_C
netcase 'mkcli
startserver c.conf -v -a 0
sleep 1.5
ls leases
stopserver'
## udhcpd notify_file runs with the lease file after a write [timeout=40]
cat > notify.sh <<'EOF_N'
#!/bin/sh
echo "notify $1" >> notify.log
EOF_N
chmod +x notify.sh
cat > c.conf <<'EOF_C'
start 10.9.0.10
end 10.9.0.12
interface v1
lease_file leases
pidfile udhcpd.pid
notify_file ./notify.sh
option subnet 255.255.255.0
EOF_C
netcase 'mkcli
startserver c.conf -v -a 0
runcli full; echo rc=$?
sleep 0.2
kill -USR1 $SP; sleep 0.3
stopserver
cat notify.log'
## udhcpd -I sets the server identifier; no address on the server interface [timeout=40]
cat > c.conf <<'EOF_C'
start 10.9.0.10
end 10.9.0.12
interface v1
lease_file leases
pidfile udhcpd.pid
option subnet 255.255.255.0
EOF_C
netcase 'mkcli
startserver c.conf -v -a 0 -I 10.9.0.77
runcli full; echo rc=$?
sleep 0.2
stopserver'
## udhcpd config option types: strings, numbers, pairs, static routes, search, numeric hex [timeout=40]
cat > c.conf <<'EOF_C'
start 10.9.0.10
end 10.9.0.12
interface v1
lease_file leases
pidfile udhcpd.pid
option subnet 255.255.255.0
option timezone -3600
option ipttl 64
option mtu 1400
option routes 10.0.0.0/8 10.9.0.1
option search corp.example.com
option 0x99:deadbeef
option 0x9a:"quoted value"
option broadcast 10.9.0.255
option wins 10.9.0.60 10.9.0.61
EOF_C
netcase 'mkcli
startserver c.conf -v -a 0
runcli full; echo rc=$?
sleep 0.2
stopserver'
## udhcpd an option value that does not parse is skipped but the line is not fatal [timeout=40]
cat > c.conf <<'EOF_C'
start 10.9.0.10
end 10.9.0.12
interface v1
lease_file leases
pidfile udhcpd.pid
option dns not-an-ip
option subnet 255.255.255.0
EOF_C
netcase 'mkcli
startserver c.conf -v -a 0
runcli full; echo rc=$?
sleep 0.2
stopserver'
## udhcpd -vv packet dump (skipped: the dump prints the random transaction id) [skip]
## udhcpd without -f daemonizes (skipped: the daemon calls setsid and outlives the case process group) [skip]
## udhcpd -S logs to syslog (skipped: the case has no syslog socket to observe, on either side) [skip]
