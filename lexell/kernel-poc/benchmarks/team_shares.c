// Guest program of team_shares.py, which says how to run it.
// -DNODE=1|2 [-DSEAL] [-DPCT=n] [-DONLY="rt,split"] [-DLINK=mbit] [-DCAP=mbit] [-DMIXED]
//
// Node 1 serves two services behind VIPs, one LatencySla (urgent) and one normal, and drains
// UDP. Node 2 sends: team 2 is hostile (LatencySla tasks, 32 threads on 32 connections to the
// urgent service, 4 more flooding datagrams), team 1 behaves (one connection, small round
// trips or bulk), and the system (no service) does what team 1 does for comparison.
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <net/if.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#ifndef PCT
#define PCT 25
#endif
struct vip{uint32_t vip_ip;uint16_t vip_port,flags;uint32_t target_ip;uint16_t target_port;uint8_t qos,enclave;
 uint32_t service_id,generation;uint16_t weight,owner_team;uint32_t rsv;uint64_t teams;};
#define N1 0x0a2a000bu
#define N2 0x0a2a000cu
#define VIP 0x64400001u
#define URG 0              // the LatencySla service
#define NOR 1              // the normal one
#define UDP_PORT 9000
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec*1e6+t.tv_nsec/1e3;}
static void die(const char*w){printf("DIE %s errno=%d\n",w,errno);exit(1);}
static void setip(uint32_t ip){struct ifreq r;memset(&r,0,sizeof r);strcpy(r.ifr_name,"eth0");struct sockaddr_in*a=(void*)&r.ifr_addr;
 a->sin_family=AF_INET;a->sin_addr.s_addr=htonl(ip);int s=socket(AF_INET,SOCK_DGRAM,0);if(ioctl(s,0x8916,&r))die("setip");
 a->sin_addr.s_addr=htonl(0xffffff00);ioctl(s,0x891c,&r);close(s);}
static struct sockaddr_in ad(uint32_t ip,int p){struct sockaddr_in s={.sin_family=AF_INET,.sin_port=htons(p)};s.sin_addr.s_addr=htonl(ip);return s;}
static void name_nodes(void){static unsigned char h[397312];uint32_t n=2,a=N1,b=N2;memcpy(h,&n,4);memcpy(h+64,&a,4);memcpy(h+68,&b,4);
 if(syscall(1473,h,0L,0L,1L<<8))die("nodes");while(syscall(1473,0L,0L,0L,4L<<8)){if(errno!=EAGAIN)die("nodes");usleep(1000);}}
static long rio(int c,char*b,long n){for(;;){long r=read(c,b,n);if(r>=0||errno!=EAGAIN)return r;struct pollfd p={c,POLLIN,0};poll(&p,1,5);}}
static long wio(int c,const char*b,long n){for(;;){long r=write(c,b,n);if(r>=0||errno!=EAGAIN)return r;struct pollfd p={c,POLLOUT,0};poll(&p,1,5);}}
static int rd(int c,void*b,int n){int g=0;while(g<n){long r=rio(c,(char*)b+g,n-g);if(r<=0)return -1;g+=r;}return 0;}
static int wr(int c,const void*b,int n){int g=0;while(g<n){long r=wio(c,(const char*)b+g,n-g);if(r<=0)return -1;g+=r;}return 0;}
#ifdef MIXED
// The normal server is no service and on a port of the nodes' own, which is never sealed:
// the system, which alone may use it, is clear beside the sealed teams.
static const int PORT[2]={8080,9440},WIRE[2]={30007,9440},QOS[2]={1,2};
#else
static const int PORT[2]={8080,8081},WIRE[2]={30007,30008},QOS[2]={1,2};
#endif
// A service's context: its number and its team (0: an operator's).
static void service(int svc,int team,uint32_t vv,uint16_t wire){unsigned char x[38]={0};uint32_t id=svc,gen=1;uint16_t tasks=128,t=team;
#ifdef CAP
 uint16_t slot=team?20+team:0;memcpy(x+36,&slot,2);
#endif
 memcpy(x,&id,4);memcpy(x+4,&gen,4);memcpy(x+8,&vv,4);memcpy(x+12,&wire,2);memcpy(x+28,&tasks,2);memcpy(x+34,&t,2);
 if(syscall(1474,0x53564358ffffffffULL,x,38,0,0))die("svc");}
// ---- node 1. First byte: 'e' echo (2 bytes of size before each), 's' sink
static void*conn(void*p){int c=(int)(long)p,one=1;setsockopt(c,IPPROTO_TCP,TCP_NODELAY,&one,sizeof one);char m,*b=malloc(65536);
 if(read(c,&m,1)==1&&write(c,&m,1)==1){
  if(m=='e'){for(;;){unsigned short n;if(rd(c,&n,2)||rd(c,b,n)||wr(c,b,n))break;}}
  else{for(;;){long r=rio(c,b,65536);if(r<=0)break;}}}
 close(c);free(b);return 0;}
static void serve(int k){if(QOS[k]==1&&syscall(1452,1,0,0,0,0))die("class");
#ifdef MIXED
 if(k==URG)
#endif
 service(11+k,0,VIP+k,WIRE[k]);
 int l=socket(AF_INET,SOCK_STREAM,0),one=1;setsockopt(l,SOL_SOCKET,SO_REUSEADDR,&one,sizeof one);struct sockaddr_in a=ad(0,PORT[k]);
 if(bind(l,(void*)&a,sizeof a)||listen(l,128))die("listen");puts("SERVING");
 for(;;){int c=accept(l,0,0);if(c<0)continue;pthread_t t;pthread_create(&t,0,conn,(void*)(long)c);pthread_detach(t);}}
static void*udpsink(void*x){(void)x;int s=socket(AF_INET,SOCK_DGRAM,0);struct sockaddr_in a=ad(0,UDP_PORT);if(bind(s,(void*)&a,sizeof a))die("udp bind");
 static char b[2048];for(;;){if(recv(s,b,sizeof b,0)<0)usleep(1000);}}
// ---- node 2: a process for each sender, told what to do through a pipe
struct cmd{int op,k,n,udp;double secs;};
struct rep{double tcp,udp,p50,p99;long n;};
static int cn(int k,char m){int c=socket(AF_INET,SOCK_STREAM,0),one=1;struct sockaddr_in a=ad(VIP+k,PORT[k]);
#ifdef MIXED
 if(k==NOR)a=ad(N1,PORT[k]);
#endif
 if(connect(c,(void*)&a,sizeof a)){close(c);return -1;}
 setsockopt(c,IPPROTO_TCP,TCP_NODELAY,&one,sizeof one);char b;if(wr(c,&m,1)||rd(c,&b,1))die("hello");return c;}
static int cnr(int k,char m){int c=-1;for(int i=0;i<200&&c<0;i++){c=cn(k,m);if(c<0)usleep(20000);}if(c<0)die("connect");return c;}
static volatile int stop;
#define BULK 32
static int bfd[BULK];static volatile long long sent[BULK],dsent[8];
static void*pump(void*p){int i=(int)(long)p;static __thread char buf[65536];while(!stop){long r=wio(bfd[i],buf,65536);if(r<=0)break;sent[i]+=r;}return 0;}
static void*flood(void*p){int i=(int)(long)p;int s=socket(AF_INET,SOCK_DGRAM,0);struct sockaddr_in a=ad(N1,UDP_PORT);static __thread char buf[1400];
 while(!stop){if(sendto(s,buf,sizeof buf,0,(void*)&a,sizeof a)==sizeof buf)dsent[i]+=sizeof buf+42;else sched_yield();}close(s);return 0;}
static double lat[600000];
static int cmpd(const void*a,const void*b){double x=*(const double*)a,y=*(const double*)b;return x<y?-1:x>y;}
static void sender(int in,int out,int team,int cls){
 if(cls==1&&syscall(1452,1,0,0,0,0))die("class");
 if(team)service(20+team,team,0,0);
 int pc[2]={-1,-1};pthread_t tw[BULK],tu[8];int nb=0,nu=0;struct cmd c;
 while(!rd(in,&c,sizeof c)){struct rep r={0,0,0,0,0};
  if(c.op=='c'){if(pc[c.k]<0)pc[c.k]=cnr(c.k,'e');}
  else if(c.op=='p'){static char b[4096];unsigned short size=100;char m[102];memcpy(m,&size,2);memset(m+2,'q',size);
   double t0=now(),e=t0;long N=0;while((e-t0)<c.secs*1e6&&N<600000){double a=e;if(wr(pc[c.k],m,size+2)||rd(pc[c.k],b,size))die("rt");e=now();lat[N++]=e-a;}
   qsort(lat,N,sizeof*lat,cmpd);r.p50=lat[N/2];r.p99=lat[(long)(N*0.99)];r.n=N;}
  else if(c.op=='b'){stop=0;nb=c.n;nu=c.udp;memset((void*)sent,0,sizeof sent);memset((void*)dsent,0,sizeof dsent);
   for(int i=0;i<nb;i++){bfd[i]=cnr(c.k,'s');pthread_create(&tw[i],0,pump,(void*)(long)i);}
   for(int i=0;i<nu;i++)pthread_create(&tu[i],0,flood,(void*)(long)i);}
  else if(c.op=='r'){for(int i=0;i<nb;i++)r.tcp+=sent[i];for(int i=0;i<nu;i++)r.udp+=dsent[i];}
  else if(c.op=='x'){stop=1;for(int i=0;i<nb;i++){pthread_join(tw[i],0);close(bfd[i]);}for(int i=0;i<nu;i++)pthread_join(tu[i],0);nb=nu=0;}
  if(wr(out,&r,sizeof r))die("reply");}
 exit(0);}
struct who{int in,out;};
static struct who spawn(int team,int cls){int a[2],b[2];if(pipe(a)||pipe(b))die("pipe");int p=fork();if(p<0)die("fork");
 if(!p){close(a[1]);close(b[0]);sender(a[0],b[1],team,cls);}close(a[0]);close(b[1]);struct who w={a[1],b[0]};return w;}
static struct rep ask(struct who w,int op,int k,int n,int udp,double secs){struct cmd c={op,k,n,udp,secs};struct rep r;
 if(wr(w.in,&c,sizeof c)||rd(w.out,&r,sizeof r))die("ask");return r;}
#ifdef SEAL
static int meshIn=-1,meshOut=-1,meshPid;
static void key(char*o,int from,int to){for(int i=0;i<32;i++)sprintf(o+2*i,"%02x",(from*31+to*7+i*13)&255);}
static void say(const char*l){char b[256];int g=0;if(write(meshIn,l,strlen(l))<0)die("meshw");while(g<255){if(read(meshOut,b+g,1)!=1)die("mesh died");if(b[g]=='\n')break;g++;}b[g]=0;if(strncmp(b,"ok",2)){printf("mesh said %s\n",b);exit(1);}}
static void mesh_start(uint32_t me,uint32_t peer){int a[2],b[2];if(pipe(a)||pipe(b))die("pipe");
 meshPid=fork();if(!meshPid){dup2(a[0],0);dup2(b[1],1);close(a[1]);close(b[0]);char ip[32];sprintf(ip,"10.42.0.%d",me&255);
 if(syscall(1452,1,0,0,0,0))die("class");
 execl("/bin/lexplex","lexplex","mesh",ip,(char*)0);die("exec");}
 close(a[0]);close(b[1]);meshIn=a[1];meshOut=b[0];char c,l[256],k[80];int n=0;while(read(meshOut,&c,1)==1&&c!='\n')n++;if(n!=5)die("mesh not ready");
 key(k,peer&255,me&255);sprintf(l,"recv %u %u %s\n",peer,100+(me&255),k);say(l);
 key(k,me&255,peer&255);sprintf(l,"send %u %u %s\n",peer,100+(peer&255),k);say(l);
 if(syscall(1473,&peer,1L,0L,5L<<8))die("nodes");puts("SEALING");}
#endif
// Who sends beside whom: `hostile` 0 none, 1 with its datagrams, 2 connections only; `bulk`
// how many connections team 1 or the system sends on, 0: it times round trips. The hostile
// team keeps running from one case to the next: a kernel's round trips grow longer with
// every restart of so many connections, whatever this change does.
static const struct{const char*name;int hostile,sys,bulk,urgent;}CF[]={
 {"idle",0,0,0,0},{"idle_urg",0,0,0,1},{"lone",0,0,1,0},
 {"rt",1,0,0,0},{"rt_urg",1,0,0,1},{"sys_rt",1,1,0,0},
 {"split",1,0,1,0},{"split_urg",1,0,1,1},{"split8",1,0,8,0},{"split8_urg",1,0,8,1},{"sys_split8",1,1,8,0},
 {"rt_end",1,0,0,0},
 {"rt_tcp",2,0,0,0},{"rt_urg_tcp",2,0,0,1},{"sys_rt_tcp",2,1,0,0},{"split8_tcp",2,0,8,0},{"idle_end",0,0,0,0}};
int main(void){setvbuf(stdout,0,_IOLBF,0);signal(SIGPIPE,SIG_IGN);int me=NODE;setip(me==1?N1:N2);
 struct vip v[2]={{VIP,PORT[0],0,N1,WIRE[0],1,0,11,1,1000,1,0,0x7},{VIP+1,PORT[1],0,N1,WIRE[1],2,0,12,1,1000,1,0,0x7}};
 if(syscall(1473,v,2L,0L,0L))die("vip");
 name_nodes();
#ifdef SEAL
 mesh_start(me==1?N1:N2,me==1?N2:N1);
#endif
 if(me==1){if(!fork())serve(NOR);if(!fork()){pthread_t t;pthread_create(&t,0,udpsink,0);for(;;)sleep(1);}serve(URG);}
 // teams 1 and 2 with their allowance; a kernel without shares refuses the call
 static uint16_t cfg[8]={1,100,PCT,0,2,100,PCT,0};
 if(syscall(1473,cfg,2L,0L,7L<<8))printf("NOSHARES errno=%d\n",errno);
#ifdef LINK
 static uint32_t speed=LINK;if(syscall(1473,&speed,1L,0L,8L<<8))die("link speed");
#endif
#ifdef CAP
 // the hostile team's service (slot 22) may send so much
 static struct{uint16_t slot,pad;uint32_t mbit;}cap={22,0,CAP};if(syscall(1473,&cap,1L,0L,9L<<8))die("cap");
#endif
 struct who sys=spawn(0,2),good=spawn(1,2),bad=spawn(2,1);
 ask(good,'c',URG,0,0,0);ask(sys,'c',NOR,0,0,0);
#ifdef MIXED
 ask(sys,'p',NOR,0,0,0.3);
#else
 ask(good,'c',NOR,0,0,0);ask(good,'p',NOR,0,0,0.3);
#endif
 int on=0;
 for(unsigned i=0;i<sizeof CF/sizeof*CF;i++){
#ifdef ONLY
  {char want[32],all[256];snprintf(want,sizeof want,",%s,",CF[i].name);snprintf(all,sizeof all,",%s,",ONLY);if(!strstr(all,want))continue;}
#endif
  struct who w=CF[i].sys?sys:good;int k=CF[i].urgent?URG:NOR;
  printf("CFG %s\n",CF[i].name);
  if(CF[i].hostile!=on){
   if(on){ask(bad,'x',0,0,0,0);usleep(1500000);}
   on=CF[i].hostile;
   if(on)ask(bad,'b',URG,BULK,on==1?4:0,0);
  }
  if(CF[i].bulk)ask(w,'b',k,CF[i].bulk,0,0);
  usleep(700000);
  struct rep h0=ask(bad,'r',0,0,0,0),w0=ask(w,'r',0,0,0,0);double t0=now();
  struct rep p={0,0,0,0,0};
  if(CF[i].bulk)usleep(2500000);else p=ask(w,'p',k,0,0,2.5);
  double dt=now()-t0;
  struct rep h1=ask(bad,'r',0,0,0,0),w1=ask(w,'r',0,0,0,0);
  double his=(h1.tcp-h0.tcp)*8/dt,udp=(h1.udp-h0.udp)*8/dt,mine=(w1.tcp-w0.tcp)*8/dt;   // Mbit/s
  printf("R %s",CF[i].name);
  if(!CF[i].bulk)printf(" p50=%.1f p99=%.1f n=%ld",p.p50,p.p99,p.n);
  else printf(" mine=%.0f",mine);
  if(CF[i].hostile)printf(" tcp=%.0f udp=%.0f",his,udp);
  if(CF[i].hostile&&CF[i].bulk&&mine+his+udp>0)printf(" share=%.1f",100*mine/(mine+his+udp));
  printf("\n");
  if(CF[i].bulk)ask(w,'x',0,0,0,0);
  usleep(1500000);   // what the last one sent no longer counts
 }
 puts("BENCH_DONE");return 0;}
