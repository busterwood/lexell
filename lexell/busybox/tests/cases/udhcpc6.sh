# The cases below run a DHCPv6 server in its own netns on v1 and the client
# on v0.  Every case body runs under `unshare -rn` (start6 creates the veth).
mksrv() {
cat > srv6.py <<'EOF_SRV'
import socket,struct,sys
# A small DHCPv6 server for the udhcpc6 cases. It listens on v1 in its own
# netns with an AF_PACKET socket and answers over a kernel UDP socket, so
# what it logs is a deterministic summary of the client's messages.
mode=sys.argv[1] if len(sys.argv)>1 else "normal"
srv_mac=bytes.fromhex("020000000002")
log=open("server.log","a",buffering=1)
s=socket.socket(socket.AF_PACKET,socket.SOCK_DGRAM,socket.htons(0x86dd))
s.bind(("v1",0)); s.settimeout(30)
u=socket.socket(socket.AF_INET6,socket.SOCK_DGRAM,17)
u.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
u.setsockopt(socket.SOL_SOCKET,25,b"v1\0")
u.bind(("::",547))
v1idx=socket.if_nametoindex("v1")
def o(code,data): return struct.pack("!HH",code,len(data))+data
def dname(n):
 out=b""
 for lab in n.split("."): out+=bytes([len(lab)])+lab.encode()
 return out+b"\0"
def parse(d):
 src=d[8:24]
 plen=struct.unpack("!H",d[4:6])[0]
 p=d[48:48+plen-8]
 i=4; opts=[]
 while i+4<=len(p):
  code,ln=struct.unpack("!HH",p[i:i+4]); opts.append((code,p[i+4:i+4+ln])); i+=4+ln
 return src,struct.unpack("!I",p[0:4])[0],p,opts
def send_reply(client,payload):
 u.sendto(payload,(socket.inet_ntop(socket.AF_INET6,client),546,0,v1idx))
def reply(req,typ,opts,xid):
 p=bytes([typ])+struct.pack("!I",xid)[1:]
 return p+b"".join(opts)
def sid(): return o(2,bytes.fromhex("00030001")+srv_mac)
def cid(reqopts):
 for c,d in reqopts:
  if c==1: return o(1,d)
 return o(1,bytes.fromhex("00030001")+bytes.fromhex("020000000001"))
def iaid_of(reqopts):
 for c,d in reqopts:
  if c in (3,25): return d[0:4]
 return bytes(4)
def ia_na(reqopts, preferred=300, valid=600, short=False, noaddr=False):
 iaid=iaid_of(reqopts)
 if short: return o(3,iaid)
 body=iaid+struct.pack("!II",0,0)
 if not noaddr:
  body+=o(5,socket.inet_pton(socket.AF_INET6,"2001:db8::100")+struct.pack("!II",preferred,valid))
 return o(3,body)
def ia_pd(reqopts, preferred=300, valid=600):
 iaid=iaid_of(reqopts)
 body=iaid+struct.pack("!II",0,0)
 body+=o(26,struct.pack("!II",preferred,valid)+bytes([64])+socket.inet_pton(socket.AF_INET6,"2001:db8:1::"))
 return o(25,body)
def extras(broken_fqdn=False):
 x=o(23,socket.inet_pton(socket.AF_INET6,"2001:db8::53")+socket.inet_pton(socket.AF_INET6,"2001:db8::54"))
 x+=o(24,dname("corp.example.com"))
 if broken_fqdn: x+=o(39,b"host.example.com")
 else: x+=o(39,b"\0"+dname("host.example.com"))
 x+=o(41,b"EST5EDT4,M3.2.0/2,M11.1.0/2")
 x+=o(42,b"America/New_York")
 x+=o(59,b"tftp://[2001:db8::1]/boot")
 x+=o(60,b"console=ttyS0")
 x+=o(0xd1,b"pxe.conf")
 x+=o(0xd2,b"pxe/path")
 return x
seen=0; replied_status=0
log.write("ready\n")
while True:
 try: d,a=s.recvfrom(4096)
 except socket.timeout: break
 if len(d)<48 or d[6]!=17: continue
 if struct.unpack("!H",d[42:44])[0]!=547 or struct.unpack("!H",d[40:42])[0]!=546: continue
 src,xid,p,opts=parse(d)
 typ=p[0]
 names={1:"SOLICIT",3:"REQUEST",5:"RENEW",6:"REBIND",8:"RELEASE",11:"INFO-REQUEST"}
 extra=[]
 for c,dd in opts:
  if c in (3,25): extra.append("IA%d:%s"%(c,dd.hex()))
  elif c==6: extra.append("ORO:"+dd.hex())
  elif c==1: extra.append("CID:"+dd.hex())
  elif c==39: extra.append("FQDN:"+dd.hex())
  elif c==8: pass
  else: extra.append("OPT%d:%s"%(c,dd.hex()))
 log.write(names.get(typ,"TYPE%d"%typ)+(" "+" ".join(sorted(extra)) if extra else "")+"\n")
 if typ==11:
  send_reply(src,reply(p,7,[sid(),cid(opts),extras()],xid)); log.write("REPLY\n"); continue
 if typ==1:
  seen+=1
  if mode=="silent": continue
  if mode=="rapid":
   send_reply(src,reply(p,7,[sid(),cid(opts),ia_na(opts),extras()],xid)); log.write("REPLY\n"); continue
  if mode=="nosid" and seen==1:
   send_reply(src,reply(p,2,[cid(opts),ia_na(opts),extras()],xid)); log.write("ADVERTISE-nosid\n"); continue
  if mode=="badxid":
   send_reply(src,reply(p,2,[sid(),cid(opts),ia_na(opts),extras()],xid^1)); log.write("ADVERTISE-badxid\n"); continue
  ropts=[sid(),cid(opts)]
  if mode=="noia": pass
  elif mode=="shortia": ropts.append(ia_na(opts,short=True))
  elif mode=="noaddr": ropts.append(ia_na(opts,noaddr=True))
  else: ropts.append(ia_na(opts,valid=0 if mode=="revoke" else (6 if mode=="short" else 600)))
  if mode=="prefix": ropts.append(ia_pd(opts,valid=6 if mode=="short" else 600))
  ropts.append(extras(broken_fqdn=(mode=="brokenfqdn")))
  send_reply(src,reply(p,2,ropts,xid)); log.write("ADVERTISE\n"); continue
 if typ in (3,5,6):
  if mode=="status1":
   if replied_status==0:
    replied_status=1
    send_reply(src,reply(p,7,[sid(),cid(opts),o(13,struct.pack("!H",2)+b"No addresses available")],xid)); log.write("REPLY-status\n")
   continue
  if mode=="statusbad":
   send_reply(src,reply(p,7,[sid(),cid(opts),o(13,b"\x01")],xid)); log.write("REPLY-statusbad\n"); continue
  ropts=[sid(),cid(opts)]
  if mode=="noia": ropts.append(ia_na(opts,valid=0 if mode=="revoke" else 600))
  else: ropts.append(ia_na(opts,valid=0 if mode=="revoke" else (6 if mode=="short" else 600)))
  if mode=="prefix": ropts.append(ia_pd(opts,valid=6 if mode=="short" else 600))
  ropts.append(extras(broken_fqdn=(mode=="brokenfqdn")))
  send_reply(src,reply(p,7,ropts,xid)); log.write("REPLY\n"); continue
 if typ==8:
  log.write("RELEASEd\n"); continue
EOF_SRV
cat > script.sh <<'EOF_SCRIPT'
#!/bin/sh
echo "script $1" >> calls.log
env | grep -E '^(interface|ipv6|preferred_lifetime|lease|ipv6prefix|ipv6prefix_lease|dns|search|fqdn|tz|tz_name|bootfile_url|bootfile_param|pxeconffile|pxepathprefix)=' | sort >> calls.log
echo "---" >> calls.log
EOF_SCRIPT
cat > inner.sh <<'EOF_INNER'
ip link set lo up
for i in $(seq 200); do ip link show v1 >/dev/null 2>&1 && break; sleep 0.05; done
ip link set v1 up; ip addr add 2001:db8::1/64 dev v1
for i in $(seq 200); do ip -6 addr show dev v1 2>/dev/null | grep -q 'scope link' && ! ip -6 addr show dev v1 2>/dev/null | grep -q tentative && break; sleep 0.05; done
exec python3 srv6.py "$1"
EOF_INNER
chmod +x script.sh
}
mksrv
cat > helpers.sh <<'EOF_H'
start6() { # $1: server mode
    ip link set lo up
    ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
    ip link set v0 up
    ip addr add 2001:db8::100/64 dev v0
    unshare -n bash inner.sh "$1" >srv.out 2>srv.err &
    SP=$!
    for i in $(seq 200); do
        [ "$(readlink /proc/$SP/ns/net 2>/dev/null)" != "$(readlink /proc/self/ns/net)" ] && break
        sleep 0.05
    done
    for i in $(seq 200); do ip link set v1 netns $SP 2>/dev/null && break; sleep 0.05; done
    for i in $(seq 200); do grep -q ready server.log 2>/dev/null && break; sleep 0.05; done
    for i in $(seq 200); do
        ip -6 addr show dev v0 2>/dev/null | grep -q 'scope link' &&
        ! ip -6 addr show dev v0 2>/dev/null | grep -q tentative && break
        sleep 0.05
    done
}
stop6() {
    kill $SP 2>/dev/null
    wait $SP 2>/dev/null
    echo "=== server"; grep -v '^ready$' server.log
    echo "=== err"; grep -v -E 'unrelated/bogus|waiting [0-9]+ seconds' cli.err | sed 's/^udhcpc6: //'
    echo "=== calls"; cat calls.log
}
run6() { timeout 25 "$BB_LINKS/udhcpc6" -f -i v0 -s ./script.sh -T 1 "$@" > cli.out 2> cli.err; echo rc=$?; }
EOF_H
netcase() { # the case body, run as root in a user and network namespace
    printf '. ./helpers.sh\n%s\n' "$1" > t_inner.sh
    unshare -rn bash t_inner.sh
}

## udhcpc6 --help (no long help option: usage)
bb udhcpc6 --help
## udhcpc6 bad option
bb udhcpc6 -X
## udhcpc6 bad -r address
bb udhcpc6 -r bogus
## udhcpc6 unknown -O option name
bb udhcpc6 -O nosuch
## udhcpc6 unknown -x option name and malformed hex value
bb udhcpc6 -x 0x9999:1
bb udhcpc6 -x 0x99:zz
## udhcpc6 bad -T number
bb udhcpc6 -T x
## udhcpc6 an interface without a link-local IPv6 address
bb udhcpc6 -f -i lo -n -t 1 -T 1
## udhcpc6 solicit/advertise/request/reply: options, DUID, IA_NA and the bound script [timeout=40]
netcase 'start6 normal
run6 -q
sleep 0.2
stop6'
## udhcpc6 rapid commit (a Reply to the Solicit) [timeout=40]
netcase 'start6 rapid
run6 -q
sleep 0.2
stop6'
## udhcpc6 -l information request [timeout=40]
netcase 'start6 normal
run6 -l -q
sleep 0.2
stop6'
## udhcpc6 -d prefix delegation [timeout=40]
netcase 'start6 prefix
run6 -d -q
sleep 0.2
stop6'
## udhcpc6 a broken server FQDN option is passed through as a string [timeout=40]
netcase 'start6 brokenfqdn
run6 -q
sleep 0.2
stop6'
## udhcpc6 -r ADDRESS is an IAADDR hint in the Solicit [timeout=40]
netcase 'start6 normal
run6 -q -r 2001:db8::42
sleep 0.2
stop6'
## udhcpc6 -r no sends no IA_NA [timeout=40]
netcase 'start6 normal
run6 -q -r no
sleep 0.2
stop6'
## udhcpc6 -O adds to the ORO [timeout=40]
netcase 'start6 normal
run6 -q -O 41 -O 42 -O dns
sleep 0.2
stop6'
## udhcpc6 -o sends none of the default options [timeout=40]
netcase 'start6 normal
run6 -q -o
sleep 0.2
stop6'
## udhcpc6 -x adds options to the sent packets [timeout=40]
netcase 'start6 normal
run6 -q -x bootfile_param:hello -x 0x3a:'"'"'"a b"'"'"'
sleep 0.2
stop6'
## udhcpc6 an Advertise without a server ID is ignored [timeout=40]
netcase 'start6 nosid
run6 -n -t 2
sleep 0.2
stop6'
## udhcpc6 an Advertise without IA_NA is ignored [timeout=40]
netcase 'start6 noia
run6 -n -t 1
sleep 0.2
stop6'
## udhcpc6 a too-short IA_NA is ignored [timeout=40]
netcase 'start6 shortia
run6 -n -t 1
sleep 0.2
stop6'
## udhcpc6 an IA_NA without IAADDR is ignored [timeout=40]
netcase 'start6 noaddr
run6 -n -t 1
sleep 0.2
stop6'
## udhcpc6 a nonzero status code runs the nak script and starts over [timeout=40]
netcase 'start6 status1
run6 -n -t 1
sleep 0.2
stop6'
## udhcpc6 a status code option shorter than 2 bytes is ignored [timeout=40]
netcase 'start6 statusbad
run6 -n -t 1
sleep 0.2
stop6'
## udhcpc6 a zero valid lifetime revokes the lease [timeout=40]
netcase 'start6 revoke
run6 -n -t 1
sleep 0.2
stop6'
## udhcpc6 a reply with the wrong xid is ignored [timeout=40]
netcase 'start6 badxid
run6 -n -t 1
sleep 0.2
stop6'
## udhcpc6 -n exits 1 when there is no lease [timeout=40]
netcase 'start6 silent
run6 -n -t 1
sleep 0.2
stop6'
## udhcpc6 renews at half the lease and runs the renew script [timeout=60]
netcase 'start6 short
run6
sleep 0.2
stop6'
## udhcpc6 SIGUSR1 renews, SIGUSR2 releases, SIGTERM exits; the pidfile goes [timeout=50]
netcase 'start6 normal
"$BB_LINKS/udhcpc6" -f -i v0 -s ./script.sh -T 1 -p client.pid > cli.out 2> cli.err &
CP=$!
for i in $(seq 300); do grep -q "script bound" calls.log 2>/dev/null && break; sleep 0.05; done
if [ "$(cat client.pid)" = "$CP" ]; then echo "pidfile ok"; else echo "pidfile BAD"; fi
kill -USR1 $CP
for i in $(seq 300); do grep -q "script renew" calls.log 2>/dev/null && break; sleep 0.05; done
kill -USR2 $CP
for i in $(seq 300); do [ "$(grep -c "script deconfig" calls.log 2>/dev/null)" -ge 2 ] && break; sleep 0.05; done
kill -TERM $CP
wait $CP; echo rc=$?
echo "pidfile-after=$(ls client.pid 2>&1)"
stop6'
## udhcpc6 -R releases on SIGTERM [timeout=50]
netcase 'start6 normal
"$BB_LINKS/udhcpc6" -f -i v0 -s ./script.sh -T 1 -R > cli.out 2> cli.err &
CP=$!
for i in $(seq 300); do grep -q "script bound" calls.log 2>/dev/null && break; sleep 0.05; done
kill -TERM $CP
wait $CP; echo rc=$?
stop6'
## udhcpc6 -vv packet dump (skipped: the dump prints the random transaction id) [skip]
## udhcpc6 without -f daemonizes (skipped: the daemon calls setsid and outlives the case process group) [skip]
