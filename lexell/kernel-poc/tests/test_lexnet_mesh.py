#!/usr/bin/env python3
"""Two KVM nodes whose traffic is sealed (docs/LEXNET_MESH.md), with a hostile network between them.

Every frame passes through a relay in this test, which reads, alters, replays, drops and
forges, also from an address that is no node's (both nodes are told which two are). Node 2
runs the cases against node 1: TCP and UDP through a VIP (LexWire) and to
the node's own ports. The forged packets are sent once before sealing begins, when they
must have their effect: else their refusal later would prove nothing. The process that
seals is killed under load, and given new keys. No frame may show what a service sent.
"""

from __future__ import annotations

import os
from pathlib import Path
import random
import select
import shutil
import socket
import struct
import subprocess
import sys
import tarfile
import tempfile
import threading
import time

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

import test_kvm_e2e as e2e  # noqa: E402

MARK = b"SeCrEt-0123456789"
IP1, IP2 = bytes([10, 42, 0, 11]), bytes([10, 42, 0, 12])
MAC1, MAC2 = bytes.fromhex("525400420011"), bytes.fromhex("525400420012")
STRANGER, STRANGER_MAC = bytes([10, 42, 0, 99]), bytes.fromhex("525400420063")     # no node of the cluster

PROBE_C = r"""
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <net/if.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/sysinfo.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#define N1 0x0a2a000bu
#define N2 0x0a2a000cu
#define VIP 0x64400001u
struct vip{uint32_t vip_ip;uint16_t vip_port,flags;uint32_t target_ip;uint16_t target_port;uint8_t qos,enclave;
 uint32_t service_id,generation;uint16_t weight,owner_team;uint32_t rsv;uint64_t teams;};
static const char MARK[]="SeCrEt-0123456789";
static int bad;
static void die(const char*w){printf("DIE %s errno=%d\n",w,errno);exit(1);}
static void check(const char*n,int ok){printf("CASE %s %s\n",n,ok?"ok":"FAIL");if(!ok)bad=1;}
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec+t.tv_nsec/1e9;}
static struct sockaddr_in ad(uint32_t ip,int p){struct sockaddr_in s={.sin_family=AF_INET,.sin_port=htons(p)};s.sin_addr.s_addr=htonl(ip);return s;}
static void setip(uint32_t ip){struct ifreq r;memset(&r,0,sizeof r);strcpy(r.ifr_name,"eth0");struct sockaddr_in*a=(void*)&r.ifr_addr;
 a->sin_family=AF_INET;a->sin_addr.s_addr=htonl(ip);int s=socket(AF_INET,SOCK_DGRAM,0);if(ioctl(s,0x8916,&r))die("setip");
 a->sin_addr.s_addr=htonl(0xffffff00);ioctl(s,0x891c,&r);close(s);}
static int rd(int c,char*b,int n){int g=0;while(g<n){long r=read(c,b+g,n-g);if(r<=0)return -1;g+=r;}return 0;}
static int wr(int c,const char*b,int n){int g=0;while(g<n){long r=write(c,b+g,n-g);if(r<=0)return -1;g+=r;}return 0;}

// ---- the sealing process
static int meshIn=-1,meshOut=-1;static pid_t meshPid;static uint32_t me,peer;
static void line(char*b){int g=0;while(g<200){if(read(meshOut,b+g,1)!=1){g=0;break;}if(b[g]=='\n')break;g++;}b[g]=0;}
static void mesh_run(void){int a[2],b[2];if(pipe(a)||pipe(b))die("pipe");
 meshPid=fork();if(!meshPid){dup2(a[0],0);dup2(b[1],1);close(a[0]);close(a[1]);close(b[0]);close(b[1]);char ip[32];sprintf(ip,"10.42.0.%d",me&255);
  execl("/bin/lexplex","lexplex","mesh",ip,(char*)0);die("exec");}
 close(a[0]);close(b[1]);meshIn=a[1];meshOut=b[0];char l[256];line(l);if(strcmp(l,"ready"))die("mesh did not start");}
static void mesh_key(const char*how,int k){int from=how[0]=='r'?peer&255:me&255,to=how[0]=='r'?me&255:peer&255;char l[256],h[80],w[256];
 for(int i=0;i<32;i++)sprintf(h+2*i,"%02x",(from*31+to*7+i*13+k*101)&255);
 sprintf(l,"%s %u %u %s\n",how,peer,k*1000+to,h);if(write(meshIn,l,strlen(l))<0)die("mesh input");line(l);sprintf(w,"ok %s %u %u",how,peer,k*1000+to);
 if(strcmp(l,w)){printf("mesh said '%s', not '%s'\n",l,w);exit(1);}}
static void mesh_kill(void){kill(meshPid,SIGKILL);waitpid(meshPid,0,0);close(meshIn);close(meshOut);}
static void seal(int on){if(syscall(1473,&peer,(long)on,0L,5L<<8))die("sealed nodes");}
// The cluster's nodes, as lexplex names them: a table of external addresses with no ranges.
static void name_nodes(void){static unsigned char h[397312];uint32_t n=2,a=N1,b=N2;memcpy(h,&n,4);memcpy(h+64,&a,4);memcpy(h+68,&b,4);
 if(syscall(1473,h,0L,0L,1L<<8))die("nodes");while(syscall(1473,0L,0L,0L,4L<<8)){if(errno!=EAGAIN)die("nodes");usleep(1000);}}

// ---- node 1
static void*echo(void*p){int c=(int)(long)p;char*b=malloc(65536);for(;;){long r=read(c,b,65536);if(r<=0||wr(c,b,r))break;}close(c);free(b);return 0;}
static void*lst(void*p){int l=socket(AF_INET,SOCK_STREAM,0),one=1;setsockopt(l,SOL_SOCKET,SO_REUSEADDR,&one,sizeof one);struct sockaddr_in a=ad(0,(int)(long)p);
 if(bind(l,(void*)&a,sizeof a)||listen(l,64))die("listen");for(;;){int c=accept(l,0,0);if(c<0)continue;pthread_t t;pthread_create(&t,0,echo,(void*)(long)c);pthread_detach(t);}}
static void*udp(void*p){int s=socket(AF_INET,SOCK_DGRAM,0);struct sockaddr_in a=ad(0,(int)(long)p);if(bind(s,(void*)&a,sizeof a))die("ubind");char b[2000];
 for(;;){struct sockaddr_in f;socklen_t n=sizeof f;long r=recvfrom(s,b,sizeof b,0,(void*)&f,&n);if(r>0)sendto(s,b,r,0,(void*)&f,n);}}
// One command per connection, on a port that is never sealed.
static void control(void){int l=socket(AF_INET,SOCK_STREAM,0);struct sockaddr_in a=ad(0,9444);if(bind(l,(void*)&a,sizeof a)||listen(l,8))die("control");puts("SERVING");
 for(;;){int c=accept(l,0,0);if(c<0)continue;char b[64]={0};if(read(c,b,63)>0){int k=atoi(b+1);
  if(b[0]=='r')mesh_key("recv",k);if(b[0]=='s')mesh_key("send",k);if(b[0]=='n')seal(k);wr(c,"ok",2);}close(c);}}

// ---- node 2
static void ask(const char*f,int k){char b[32];int n=sprintf(b,"%s%d",f,k);struct sockaddr_in a=ad(N1,9444);
 for(int i=0;i<100;i++){int c=socket(AF_INET,SOCK_STREAM,0);if(!connect(c,(void*)&a,sizeof a)){if(wr(c,b,n)||rd(c,b,2))die("ask");close(c);return;}close(c);usleep(50000);}die("no control");}
// Tells the relay what to do. Frames stay in order, so it holds for all that follow.
static void relay(const char*f,int port){char b[64];int n=sprintf(b,"RELAY %s %d",f,port),s=socket(AF_INET,SOCK_DGRAM,0),one=1;setsockopt(s,SOL_SOCKET,SO_BROADCAST,&one,sizeof one);
 struct sockaddr_in a=ad(0x0a2a00ff,9441);if(sendto(s,b,n,0,(void*)&a,sizeof a)!=n)die("relay");close(s);usleep(60000);}
static int dial(uint32_t ip,int p){int c=socket(AF_INET,SOCK_STREAM,0),one=1;struct sockaddr_in a=ad(ip,p);if(connect(c,(void*)&a,sizeof a)){close(c);return -1;}setsockopt(c,IPPROTO_TCP,TCP_NODELAY,&one,sizeof one);return c;}
static void fill(char*b,int n,int seed){for(int i=0;i<n;i++)b[i]=MARK[(i+seed)%17];for(int i=0;i+40<n;i+=40)memcpy(b+i,&seed,4);}
static int talk(int c,int n,int seed){char*b=malloc(n),*g=malloc(n);fill(b,n,seed);int ok=1;for(int o=0;o<n&&ok;o+=16384){int k=n-o<16384?n-o:16384;errno=0;ok=!wr(c,b+o,k)&&!rd(c,g+o,k);if(!ok)printf("INFO connection %d broke at %d of %d, errno %d\n",c,o,n,errno);}
 ok=ok&&!memcmp(b,g,n);free(b);free(g);return ok;}
// Answers to `n` numbered datagrams: how many came, and whether any came twice or spoilt.
static int datagrams(uint32_t ip,int port,int n,int size,int*twice){int s=socket(AF_INET,SOCK_DGRAM,0),got=0;struct sockaddr_in a=ad(ip,port);char b[2000],g[2000];*twice=0;static char seen[4096];memset(seen,0,sizeof seen);
 for(int i=0;i<n;i++){fill(b,size,i);memcpy(b,&i,4);if(sendto(s,b,size,0,(void*)&a,sizeof a)!=size)die("udp send");struct pollfd p={s,POLLIN,0};
  while(poll(&p,1,60)==1){int r=recv(s,g,sizeof g,0),k;memcpy(&k,g,4);if(r!=size||k<0||k>=n||seen[k]){*twice+=1;continue;}seen[k]=1;got++;if(k==i)break;}}
 struct pollfd p={s,POLLIN,0};while(poll(&p,1,100)==1){recv(s,g,sizeof g,0);*twice+=1;}close(s);return got;}
static volatile int loadStop,loadBad;static volatile long loadN;
static struct load{int fd;volatile long n;}loads[4];
static void*load(void*p){struct load*l=p;for(int i=0;!loadStop;i++){if(!talk(l->fd,20000,i)){loadBad=1;break;}l->n++;loadN++;}return 0;}
// Has every connection made two exchanges since `was`? Not just some: one that is left
// behind from kill to kill is given up after its sixth retransmission.
static int allMoved(const long*was){for(int i=0;i<4;i++)if(loads[i].n<was[i]+2)return 0;return 1;}
// Sends the forged packets, and says which had an effect: 1 the datagram, 4 the reset, 8 the
// notice that the service has moved. (The relay looks for an answer to the SYN. A sealed one
// it cannot read, so it counts whatever this idle node sends while forged packets arrive.)
static int forged(void){int s=socket(AF_INET,SOCK_DGRAM,0),l=socket(AF_INET,SOCK_STREAM,0),one=1,e=0;char g[64];struct sockaddr_in a=ad(0,7000);bind(s,(void*)&a,sizeof a);
 setsockopt(l,SOL_SOCKET,SO_REUSEADDR,&one,sizeof one);a=ad(0,8099);if(bind(l,(void*)&a,sizeof a)||listen(l,4))die("8099");
 int c=dial(N1,8081),v=dial(VIP,8080);if(c<0||v<0||!talk(c,100,1)||!talk(v,100,1))die("forged: dial");struct sockaddr_in m;socklen_t n=sizeof m;getsockname(c,(void*)&m,&n);
 usleep(20000);relay("forge",ntohs(m.sin_port));usleep(150000);relay("forged",0);
 struct pollfd p={s,POLLIN,0};if(poll(&p,1,0)==1&&recv(s,g,64,0)>0)e|=1;
 struct tcp_info t;n=sizeof t;
 if(!talk(c,100,2))e|=4;if(!talk(v,100,2))e|=8;close(c);close(v);close(s);close(l);return e;}
static unsigned long freeram(void){struct sysinfo i;sysinfo(&i);return i.freeram*i.mem_unit/4096;}
static void newkeys(int k){ask("r",k);mesh_key("recv",k);ask("s",k);mesh_key("send",k);}

int main(void){setvbuf(stdout,0,_IOLBF,0);signal(SIGPIPE,SIG_IGN);me=NODE==1?N1:N2;peer=NODE==1?N2:N1;setip(me);
 struct vip v={VIP,8080,0,N1,30007,1,0,11,1,1000,1,0,0x7};if(syscall(1473,&v,1L,0L,0L))die("vip");
 name_nodes();mesh_run();
 if(NODE==1){unsigned char x[38]={0};uint32_t svc=11,gen=1;uint16_t tasks=64,wire=30007;uint32_t vv=VIP;memcpy(x,&svc,4);memcpy(x+4,&gen,4);memcpy(x+8,&vv,4);memcpy(x+12,&wire,2);memcpy(x+28,&tasks,2);
  pthread_t t;pthread_create(&t,0,udp,(void*)8082L);pthread_create(&t,0,lst,(void*)8081L);
  int p=fork();if(!p){if(syscall(1474,0x53564358ffffffffULL,x,38,0,0))die("svc");pthread_create(&t,0,udp,(void*)8080L);lst((void*)8080L);}
  control();}
 alarm(100);ask("n",0);int two,e;
 int before=dial(N1,8081),beforeV=dial(VIP,8080);check("clear traffic works",before>=0&&beforeV>=0&&talk(before,50000,1)&&talk(beforeV,50000,2));
 e=forged();printf("INFO forged packets in the clear had effect %d\n",e);check("forged packets work while nothing is sealed",(e&1)&&(e&4)&&(e&8));
 close(beforeV);beforeV=dial(VIP,8080);if(beforeV<0)die("vip again");
 relay("sealed",0);ask("r",1);mesh_key("recv",1);ask("s",1);mesh_key("send",1);
 // From here the relay counts every frame that is not sealed.
 seal(1);ask("n",1);relay("watch",0);
 check("connections from before go on",talk(before,200000,3)&&talk(beforeV,200000,4));
 int c=dial(N1,8081),w=dial(VIP,8080);check("new connections",c>=0&&w>=0&&talk(c,400000,5)&&talk(w,400000,6));
 check("datagrams",datagrams(N1,8082,100,600,&two)==100&&!two&&datagrams(VIP,8080,100,600,&two)==100&&!two);
 check("largest datagram",datagrams(N1,8082,5,1416,&two)==5);
 {char b[1500]={0};struct sockaddr_in a=ad(N1,8082);int s=socket(AF_INET,SOCK_DGRAM,0);check("larger one is refused",sendto(s,b,1417,0,(void*)&a,sizeof a)==-1&&errno==EMSGSIZE);close(s);}
 e=forged();check("forged packets have no effect",e==0);
 relay("alter",0);check("altered packets are not taken",talk(c,300000,7)&&talk(w,300000,8));int got=datagrams(N1,8082,60,600,&two);check("altered datagrams are lost, not spoilt",got>0&&got<60&&!two);
 relay("replay",0);check("replayed packets are not taken twice",talk(c,300000,9)&&datagrams(N1,8082,60,600,&two)==60&&!two);
 relay("shuffle",0);check("packets out of order",talk(c,300000,10)&&talk(w,300000,11));
 relay("watch",0);
 pthread_t t[4];int k=2;for(int i=0;i<4;i++){int x=dial(i&1?VIP:N1,i&1?8080:8081);if(x<0)die("load");loads[i].fd=x;pthread_create(&t[i],0,load,&loads[i]);}
 for(int i=0;i<5;i++){usleep(100000);newkeys(k++);}long n0=loadN;usleep(200000);check("new keys under load",loadN>n0&&!loadBad);
 unsigned long f0=0;
 for(int i=0;i<12;i++){mesh_kill();if(i==0){usleep(30000);long n=loadN;usleep(400000);check("nothing moves without the process",loadN==n&&!loadBad);}
  mesh_run();newkeys(k++);double t0=now();long was[4];for(int j=0;j<4;j++)was[j]=loads[j].n;while(!allMoved(was)&&now()-t0<5&&!loadBad)usleep(2000);if(i==0)printf("INFO traffic back %.0f ms after new keys\n",(now()-t0)*1e3);
  if(!allMoved(was)||loadBad){check("traffic returns",0);break;}if(i==3)f0=freeram();}
 if(bad){relay("end",0);puts("MESH_FAIL");return 1;}            // a dead connection is never joined
 loadStop=1;for(int i=0;i<4;i++)pthread_join(t[i],0);check("killed 12 times under load",!loadBad);
 usleep(300000);long lost=(long)f0-(long)freeram();printf("INFO pages lost over 8 kills: %ld\n",lost);check("no memory lost",lost<64);
 // The SYN goes nowhere: the connection stays under way until this kernel gives it up.
 mesh_kill();relay("watch",0);{int s=socket(AF_INET,SOCK_STREAM|SOCK_NONBLOCK,0),se=0;socklen_t sl=sizeof se;struct sockaddr_in a=ad(N1,8081);int under=connect(s,(void*)&a,sizeof a)==-1&&errno==EINPROGRESS;
  struct pollfd p={s,POLLOUT,0};int q=poll(&p,1,500);getsockopt(s,SOL_SOCKET,SO_ERROR,&se,&sl);check("no process, no connection",under&&(q==0||se==ETIMEDOUT));close(s);}
 relay("end",0);puts(bad?"MESH_FAIL":"MESH_PASS");return bad;}
"""


def ipsum(b: bytes) -> int:
    s = sum(struct.unpack(f"!{(len(b) + 1) // 2}H", b + b"\0" * (len(b) & 1)))
    while s >> 16:
        s = (s & 0xFFFF) + (s >> 16)
    return ~s & 0xFFFF


def frame(proto: int, l4: bytes) -> bytes:
    """From node 1 to node 2, or so it says."""
    ip = struct.pack("!BBHHHBBH4s4s", 0x45, 0, 20 + len(l4), 7, 0x4000, 64, proto, 0, IP1, IP2)
    return MAC2 + MAC1 + b"\x08\x00" + ip[:10] + struct.pack("!H", ipsum(ip)) + ip[12:] + l4


def udp(sport: int, dport: int, data: bytes) -> bytes:
    return frame(17, struct.pack("!HHHH", sport, dport, 8 + len(data), 0) + data)


def tcp(sport: int, dport: int, seq: int, ack: int, flags: int) -> bytes:
    h = struct.pack("!HHIIBBHHH", sport, dport, seq, ack, 0x50, flags, 65535, 0, 0)
    c = ipsum(IP1 + IP2 + struct.pack("!BBH", 0, 6, 20) + h)
    return frame(6, h[:16] + struct.pack("!H", c) + h[18:])


def stranger(data: bytes) -> bytes:
    """A LexWire datagram to node 1 from an address that is none of the cluster's."""
    l4 = struct.pack("!HHHH", 9445, 9445, 8 + len(data), 0) + data
    ip = struct.pack("!BBHHHBBH4s4s", 0x45, 0, 20 + len(l4), 7, 0x4000, 64, 17, 0, STRANGER, IP1)
    return MAC1 + STRANGER_MAC + b"\x08\x00" + ip[:10] + struct.pack("!H", ipsum(ip)) + ip[12:] + l4


def stranger_syn(slot: int) -> bytes:
    """A connection to the VIP's service: the caller's slot is whatever it says."""
    h = struct.pack("!HHIIBBHHH", 50000, 30007, 1, 0, 0x50, 0x02, 65535, 0, 0)
    c = ipsum(STRANGER + IP1 + struct.pack("!BBH", 0, 6, 20) + h)
    return stranger(struct.pack("!HBBHHII", 0x4C58, 1, 0, 0, slot, 11, 1) + h[:16] + struct.pack("!H", c) + h[18:])


class Relay(threading.Thread):
    def __init__(self, tmp: Path) -> None:
        super().__init__(daemon=True)
        self.tmp, self.mode, self.rng, self.halt = tmp, "clear", random.Random(7), False
        self.socks = {}
        for n in (1, 2):
            s = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
            s.bind(str(tmp / f"r{n}"))
            s.setblocking(False)
            self.socks[s] = n
        self.by = {n: s for s, n in self.socks.items()}
        self.exposed: list[str] = []
        self.sealed = self.altered = self.replayed = self.reordered = 0
        self.old: list[tuple[int, bytes]] = []
        self.held: list[tuple[int, bytes]] = []
        self.rst_seq = 0
        self.synacks = 0
        self.to_stranger: list[str] = []
        self.forging, self.answers = False, 0
        self.modes: list[str] = []

    def put(self, to: int, f: bytes) -> None:
        # A real network drops what a node does not take in time.
        try:
            select.select([], [self.by[to]], [], 0.02)
            self.by[to].sendto(f, str(self.tmp / f"l{to}"))
        except OSError:
            pass

    def forge(self, port: int) -> None:
        for slot in (0, 0x8000 | 10):
            self.put(1, stranger_syn(slot))
        self.put(1, stranger(struct.pack("!HBBHHII", 0x4C58, 0x80, 0, 0, 0, 11, 1)))
        self.put(2, udp(8080, 7000, b"FORGED"))
        self.put(2, tcp(5555, 8099, 1000, 0, 0x02))
        self.put(2, tcp(8081, port, self.rst_seq, 0, 0x04))
        self.put(2, udp(9445, 9445, struct.pack("!HBBHHII", 0x4C58, 0x80, 0, 0, 0, 11, 1)))
        for i in range(50):
            junk = struct.pack("!HBBIQ", 0x4C58, 2, 0, self.rng.choice([1012, i]), i + 1) + self.rng.randbytes(self.rng.randrange(0, 1400))
            self.put(2, udp(9445, 9445, junk))
        for to, f in self.old[-200:]:
            self.put(to, f)

    def run(self) -> None:
        while not self.halt:
            # A frame that is held waits some milliseconds: longer and this tests timeouts, not order.
            for s in select.select(list(self.socks), [], [], 0.002 if self.held else 0.05)[0]:
                while True:
                    try:
                        f = s.recv(4096)
                    except OSError:
                        break
                    self.one(3 - self.socks[s], f)
            while self.held and (len(self.held) > 6 or self.mode != "shuffle" or self.rng.random() < 0.2):
                i = self.rng.randrange(len(self.held))
                to, f = self.held.pop(i)
                self.reordered += any(t == to for t, _ in self.held[:i])     # it has overtaken one
                self.put(to, f)

    def one(self, to: int, f: bytes) -> None:
        if len(f) < 42 or f[12:14] != b"\x08\x00":
            self.put(to, f)
            return
        ihl = 14 + (f[14] & 15) * 4
        if f[30:34] == STRANGER:
            self.to_stranger.append(self.mode)
        proto, l4 = f[23], f[ihl:]
        sport, dport = struct.unpack("!HH", l4[:4])
        if proto == 17 and l4[8:14] == b"RELAY ":
            mode, port = l4[14:].split(b"\0")[0].decode().split()[:2]
            self.modes.append(mode)
            if mode == "forge":
                self.forging = True
                self.forge(int(port))
            elif mode == "forged":
                self.forging = False
            else:
                self.mode = mode
            return
        is_sealed = proto == 17 and sport == dport == 9445 and l4[8:11] == b"\x4c\x58\x02"
        exempt = 9440 <= dport <= 9444 or (proto == 6 and 9440 <= sport <= 9444)
        if self.mode == "clear" and proto == 6 and to == 2 and sport == 8081:
            # Where node 2 expects the next byte: a reset there is taken.
            n = len(l4) - (l4[12] >> 4) * 4
            self.rst_seq = (struct.unpack("!I", l4[4:8])[0] + struct.unpack("!H", f[16:18])[0] + 14 - ihl - (l4[12] >> 4) * 4) & 0xFFFFFFFF
        if self.mode not in ("clear", "sealed"):
            if proto in (6, 17) and not is_sealed and not exempt:
                self.exposed.append(f"{self.mode}: to node {to}, protocol {proto}, ports {sport} {dport}")
            if any(MARK[i:] + MARK[:i] in f for i in range(len(MARK))):
                self.exposed.append(f"{self.mode}: a service's bytes, ports {sport} {dport}")
        if proto == 6 and to == 1 and sport == 8099:
            self.synacks += 1
        if not is_sealed:
            self.put(to, f)
            return
        self.sealed += 1
        self.answers += self.forging and to == 1
        if self.mode == "alter" and self.rng.random() < 0.1:
            at = self.rng.randrange(ihl + 8, len(f))
            f = f[:at] + bytes([f[at] ^ (1 << self.rng.randrange(8))]) + f[at + 1 :]
            self.altered += 1
        self.old.append((to, f))
        if len(self.old) > 3000:
            del self.old[:1000]
        if self.mode == "shuffle":
            self.held.append((to, f))
            return
        self.put(to, f)
        if self.mode == "replay":
            self.put(to, f)
            self.put(*self.rng.choice(self.old))
            self.replayed += 2


def lexplex_initrd(out: Path, lexplex: Path) -> None:
    with tarfile.open(out, "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, "bin/lexplex", lexplex.read_bytes(), 0o755)
        for name, real in sorted(e2e.collect_host_ldd_libs([lexplex]).items()):
            if name.endswith("ld-linux-x86-64.so.2"):
                e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real.read_bytes(), 0o755)
                e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
            else:
                e2e.add_tar_bytes(tf, name, real.read_bytes(), 0o755)


def run(tmp: Path, kernel: Path, lexplex: Path, smp: int) -> None:
    (tmp / "probe.c").write_text(PROBE_C)
    relay = Relay(tmp)
    relay.start()
    procs, logs = [], []
    for n in (1, 2):
        boot = tmp / f"n{n}" / "boot"
        boot.mkdir(parents=True)
        shutil.copy2(kernel, boot / "kernel.elf")
        e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-w", "-pthread", f"-DNODE={n}", str(tmp / "probe.c"), "-o", str(boot / "probe.elf")])
        lexplex_initrd(boot / "initrd.tar", lexplex)
        (boot / "limine.conf").write_text(
            "timeout: 0\n\n/LexellKernel\n    protocol: limine\n    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/probe.elf\n    module_cmdline: probe\n"
            "    module_path: boot():/boot/initrd.tar\n    module_cmdline: initrd\n"
        )
        iso = tmp / f"n{n}.iso"
        e2e.build_limine_iso(tmp / f"n{n}", iso)
        logs.append(tmp / f"o{n}")
        with open(logs[-1], "w") as out:
            procs.append(subprocess.Popen(
                [e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", str(smp), "-m", "512M", "-serial", "stdio", "-no-reboot",
                 "-display", "none", "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04", "-netdev",
                 f"dgram,id=n,local.type=unix,local.path={tmp}/l{n},remote.type=unix,remote.path={tmp}/r{n}",
                 "-device", f"virtio-net-pci,netdev=n,disable-legacy=on,mac=52:54:00:42:00:{0x10 + n:02x}", "-cdrom", str(iso)],
                stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT))
    try:
        procs[1].wait(110)
    except subprocess.TimeoutExpired:
        pass
    finally:
        for p in procs:
            p.kill()
            p.wait()
        relay.halt = True
        relay.join()
    out = logs[1].read_text(errors="replace")
    for ln in out.splitlines():
        if ln.startswith(("CASE", "INFO", "DIE", "mesh")):
            print("  " + ln)
    print(f"  relay: {relay.sealed} sealed frames, {relay.altered} altered, {relay.replayed} replayed, {relay.reordered} out of order")
    if relay.to_stranger:
        raise RuntimeError(f"{len(relay.to_stranger)} answers to LexWire from outside the cluster, first while {relay.to_stranger[0]}")
    if relay.exposed:
        raise RuntimeError(f"{len(relay.exposed)} frames in the clear, such as: " + "; ".join(relay.exposed[:4]))
    if "MESH_PASS" not in out or relay.modes[-1:] != ["end"]:
        raise RuntimeError("mesh probe failed\n" + out[-2500:] + "\n--- node 1\n" + logs[0].read_text(errors="replace")[-1500:])
    if relay.synacks != 1:
        raise RuntimeError(f"{relay.synacks} answers to a forged SYN: one is due, from before sealing began")
    if relay.answers:
        raise RuntimeError(f"{relay.answers} sealed frames from node 2 while it was forged at: it answered something")
    if relay.altered < 20 or relay.replayed < 100 or relay.reordered < 100:
        raise RuntimeError("the relay did too little to prove anything")


def main() -> int:
    if not os.path.exists("/dev/kvm"):
        print("SKIP test_lexnet_mesh: no /dev/kvm")
        return 0
    smps = [int(a) for a in sys.argv[1:]] or [2, 1]
    with tempfile.TemporaryDirectory(prefix="lexell-mesh-") as d:
        tmp = Path(d)
        user = e2e.KERNEL_POC / "user"
        kbuild = e2e.test_kernel_invariants(tmp)
        watch = [*user.glob("lex*.lxl"), e2e.LXLC, *e2e.LXL_LIB.glob("crypto*.lxl")]
        lexplex = e2e._compile_cached_lxl_bin(user / "lexplex.lxl", "lexplex_mesh", tmp / "lexplex", watch)
        for smp in smps:
            print(f"[mesh] two nodes of {smp} CPU")
            (tmp / f"s{smp}").mkdir()
            run(tmp / f"s{smp}", kbuild / "iso_root" / "boot" / "kernel.elf", lexplex, smp)
    print("PASS test_lexnet_mesh")
    return 0


if __name__ == "__main__":
    sys.exit(main())
