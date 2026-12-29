// Guest program of urgent_latency.py, which says how to run it.  -DNODE=1|2 [-DSEAL]
// [-DPLACE_CORE0] [-DONLY="b0,no1up"] [-DQUIET]
//
// Node 1 serves an urgent echo (LatencySla) and two bulk services (BatchBg, normal), each in a
// process of its own behind a VIP. Node 2 times the urgent round trip, 1 byte and 1 KiB, while
// a second process of its own sends bulk, one way or both ways, on 1 or 8 connections.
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
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
struct vip{uint32_t vip_ip;uint16_t vip_port,flags;uint32_t target_ip;uint16_t target_port;uint8_t qos,enclave;
 uint32_t service_id,generation;uint16_t weight,owner_team;uint32_t rsv;uint64_t teams;};
#define N1 0x0a2a000bu
#define N2 0x0a2a000cu
#define VIP 0x64400001u
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec*1e6+t.tv_nsec/1e3;}
static void die(const char*w){printf("DIE %s errno=%d\n",w,errno);exit(1);}
static void setip(uint32_t ip){struct ifreq r;memset(&r,0,sizeof r);strcpy(r.ifr_name,"eth0");struct sockaddr_in*a=(void*)&r.ifr_addr;
 a->sin_family=AF_INET;a->sin_addr.s_addr=htonl(ip);int s=socket(AF_INET,SOCK_DGRAM,0);if(ioctl(s,0x8916,&r))die("setip");
 a->sin_addr.s_addr=htonl(0xffffff00);ioctl(s,0x891c,&r);close(s);}
static struct sockaddr_in ad(uint32_t ip,int p){struct sockaddr_in s={.sin_family=AF_INET,.sin_port=htons(p)};s.sin_addr.s_addr=htonl(ip);return s;}
// The cluster's nodes, as lexplex names them: a table of external addresses with no ranges.
static void name_nodes(void){static unsigned char h[397312];uint32_t n=2,a=N1,b=N2;memcpy(h,&n,4);memcpy(h+64,&a,4);memcpy(h+68,&b,4);
 if(syscall(1473,h,0L,0L,1L<<8))die("nodes");while(syscall(1473,0L,0L,0L,4L<<8)){if(errno!=EAGAIN)die("nodes");usleep(1000);}}
// Kernels before the blocking calls waited from every core answered EAGAIN: the baselines
// compared with need this.
static long rio(int c,char*b,long n){for(;;){long r=read(c,b,n);if(r>=0||errno!=EAGAIN)return r;struct pollfd p={c,POLLIN,0};poll(&p,1,5);}}
static long wio(int c,const char*b,long n){for(;;){long r=write(c,b,n);if(r>=0||errno!=EAGAIN)return r;struct pollfd p={c,POLLOUT,0};poll(&p,1,5);}}
static int rd(int c,char*b,int n){int g=0;while(g<n){long r=rio(c,b+g,n-g);if(r<=0)return -1;g+=r;}return 0;}
static int wr(int c,const char*b,int n){int g=0;while(g<n){long r=wio(c,b+g,n-g);if(r<=0)return -1;g+=r;}return 0;}
// 0 urgent (LatencySla), 1 bulk BatchBg, 2 bulk normal
static const int PORT[3]={8080,8081,8082},WIRE[3]={30007,30008,30009},QOS[3]={1,3,2};
static void setclass(int q){ // ioprio: IDLE is BatchBg
 if(q==3&&syscall(251,1,0,3<<13))die("ioprio");}
static void*duplex_w(void*p){int c=(int)(long)p;static __thread char b[65536];while(wio(c,b,65536)>0){}return 0;}
// first byte: 'e' echo (first 2 bytes: size), 's' sink, 'd' duplex
static void*conn(void*p){int c=(int)(long)p,one=1;setsockopt(c,IPPROTO_TCP,TCP_NODELAY,&one,sizeof one);char m,*b=malloc(65536);memset(b,'z',65536);
 if(read(c,&m,1)==1&&write(c,&m,1)==1){
  if(m=='e'){for(;;){unsigned short n;if(rd(c,(char*)&n,2)||rd(c,b,n)||wr(c,b,n))break;}}
  else if(m=='s'){for(;;){long r=rio(c,b,65536);if(r<=0)break;}}
  else if(m=='d'){pthread_t t;pthread_create(&t,0,duplex_w,(void*)(long)c);for(;;){long r=rio(c,b,65536);if(r<=0)break;}
   shutdown(c,SHUT_WR);pthread_join(t,0);}}
 close(c);free(b);return 0;}
static void serve(int k){unsigned char x[38]={0};uint32_t svc=11+k,gen=1;uint16_t tasks=64,wire=WIRE[k];uint32_t vv=VIP+k;
 memcpy(x,&svc,4);memcpy(x+4,&gen,4);memcpy(x+8,&vv,4);memcpy(x+12,&wire,2);memcpy(x+28,&tasks,2);
 if(QOS[k]==1&&syscall(1452,1,0,0,0,0))die("class"); // the urgent one as deployed: the class before the service
 if(syscall(1474,0x53564358ffffffffULL,x,38,0,0))die("svc");
 if(QOS[k]==3)setclass(3);
 int l=socket(AF_INET,SOCK_STREAM,0),one=1;setsockopt(l,SOL_SOCKET,SO_REUSEADDR,&one,sizeof one);struct sockaddr_in a=ad(0,PORT[k]);
 if(bind(l,(void*)&a,sizeof a)||listen(l,64))die("listen");puts("SERVING");
 for(;;){int c=accept(l,0,0);if(c<0)continue;pthread_t t;pthread_create(&t,0,conn,(void*)(long)c);pthread_detach(t);}}
static int cn(int k,char m){int c=socket(AF_INET,SOCK_STREAM,0),one=1;struct sockaddr_in a=ad(VIP+k,PORT[k]);if(connect(c,(void*)&a,sizeof a)){close(c);return -1;}
 setsockopt(c,IPPROTO_TCP,TCP_NODELAY,&one,sizeof one);char b;if(wr(c,&m,1)||rd(c,&b,1))die("hello");return c;}
// ---- the bulk client process
static volatile int bstop;static volatile long long up[16],down[16];
struct bc{int fd;int i;};
static void*pump(void*p){struct bc*b=p;static __thread char buf[65536];while(!bstop){long r=wio(b->fd,buf,65536);if(r<=0)break;up[b->i]+=r;}shutdown(b->fd,SHUT_WR);return 0;}
static void*drain(void*p){struct bc*b=p;static __thread char buf[65536];for(;;){long r=rio(b->fd,buf,65536);if(r<=0)break;down[b->i]+=r;}return 0;}
static void bulk_child(int cmd,int rep){
 for(;;){char c[4];if(rd(cmd,c,4))exit(0); // 'n', count, class(1|2), duplex
  int n=c[1],k=c[2],dup=c[3];static struct bc bc[16];pthread_t tw[16],tr[16];bstop=0;
  memset((void*)up,0,sizeof up);memset((void*)down,0,sizeof down);
  if(QOS[k]==3)setclass(3);else syscall(251,1,0,(2<<13)|4);
  for(int i=0;i<n;i++){bc[i].i=i;double t0=now();bc[i].fd=cn(k,dup?'d':'s');for(int t=0;t<20&&bc[i].fd<0;t++){printf("RETRY bulk connect errno=%d after %.0f ms\n",errno,(now()-t0)/1e3);usleep(100000);t0=now();bc[i].fd=cn(k,dup?'d':'s');}if(bc[i].fd<0)die("bulk cn");pthread_create(&tw[i],0,pump,&bc[i]);if(dup)pthread_create(&tr[i],0,drain,&bc[i]);}
  if(write(rep,"g",1)!=1)exit(1);
  for(;;){char q;if(rd(cmd,&q,1))exit(0);if(q=='x')break;long long s[2]={0,0};for(int i=0;i<n;i++){s[0]+=up[i];s[1]+=down[i];}if(wr(rep,(char*)s,sizeof s))exit(1);}
  bstop=1;for(int i=0;i<n;i++){pthread_join(tw[i],0);if(dup)pthread_join(tr[i],0);close(bc[i].fd);}
  if(write(rep,"d",1)!=1)exit(1);}}
static double lat[600000];
static void*idler(void*x){(void)x;for(;;)sleep(1);}
static int cmpd(const void*a,const void*b){double x=*(const double*)a,y=*(const double*)b;return x<y?-1:x>y;}
static int ping(int c,int size,double secs,double *out){static char b[4096];unsigned short n=size;char m[4096];memcpy(m,&n,2);memset(m+2,'q',size);
 double t0=now(),e=t0;int N=0;while((e-t0)<secs*1e6&&N<600000){double a=e;if(wr(c,m,size+2)||rd(c,b,size))die("rt");e=now();out[N++]=e-a;}return N;}
#ifdef SEAL
static int meshIn=-1,meshOut=-1,meshPid;
static void key(char*o,int from,int to){for(int i=0;i<32;i++)sprintf(o+2*i,"%02x",(from*31+to*7+i*13)&255);}
static void say(const char*l){char b[256];int g=0;if(write(meshIn,l,strlen(l))<0)die("meshw");while(g<255){if(read(meshOut,b+g,1)!=1)die("mesh died");if(b[g]=='\n')break;g++;}b[g]=0;if(strncmp(b,"ok",2)){printf("mesh said %s\n",b);exit(1);}}
static void mesh_start(uint32_t me,uint32_t peer){int a[2],b[2];if(pipe(a)||pipe(b))die("pipe");
 meshPid=fork();if(!meshPid){dup2(a[0],0);dup2(b[1],1);close(a[1]);close(b[0]);char ip[32];sprintf(ip,"10.42.0.%d",me&255);
if(syscall(1452,1,0,0,0,0))die("class"); // as the service that seals is started
execl("/bin/lexplex","lexplex","mesh",ip,(char*)0);die("exec");}
 close(a[0]);close(b[1]);meshIn=a[1];meshOut=b[0];char c,l[256],k[80];int n=0;while(read(meshOut,&c,1)==1&&c!='\n')n++;if(n!=5)die("mesh not ready");
 key(k,peer&255,me&255);sprintf(l,"recv %u %u %s\n",peer,100+(me&255),k);say(l);
 key(k,me&255,peer&255);sprintf(l,"send %u %u %s\n",peer,100+(peer&255),k);say(l);
 if(syscall(1473,&peer,1L,0L,5L<<8))die("nodes");puts("SEALING");}
#endif
int main(void){setvbuf(stdout,0,_IOLBF,0);signal(SIGPIPE,SIG_IGN);int me=NODE;setip(me==1?N1:N2);
 struct vip v[3]={{VIP,8080,0,N1,30007,1,0,11,1,1000,1,0,0x7},{VIP+1,8081,0,N1,30008,3,0,12,1,1000,1,0,0x7},{VIP+2,8082,0,N1,30009,2,0,13,1,1000,1,0,0x7}};
 if(syscall(1473,v,3L,0L,0L))die("vip");
 name_nodes();
#ifdef SEAL
 mesh_start(me==1?N1:N2,me==1?N2:N1);
#endif
#ifdef PLACE_CORE0
 // one more thread on node 1 moves where the later ones are placed: the urgent one to core 0,
 // which also serves the card
 if(me==1){pthread_t et;pthread_create(&et,0,idler,0);}
#endif
 if(me==1){for(int k=1;k<3;k++){int p=fork();if(!p)serve(k);}
 serve(0);}
 // node 2: the bulk client is a process of its own, as another service would be
 int cmd[2],rep[2];if(pipe(cmd)||pipe(rep))die("pipe");if(!fork()){close(cmd[1]);close(rep[0]);bulk_child(cmd[0],rep[1]);}
 close(cmd[0]);close(rep[1]);
 int c=-1;for(int i=0;i<100&&c<0;i++){c=cn(0,'e');if(c<0)usleep(100000);}if(c<0)die("no peer");
 for(int k=1;k<3;k++){int t=-1;for(int i=0;i<100&&t<0;i++){t=cn(k,'s');if(t<0)usleep(100000);}if(t<0)die("no bulk peer");close(t);}
 ping(c,1,0.2,lat);
 static const struct{const char*name;int n,k,dup;}cf[]={{"b0",0,1,0},
  {"bg1up",1,1,0},{"bg8up",8,1,0},{"bg1both",1,1,1},{"bg8both",8,1,1},
  {"no1up",1,2,0},{"no8up",8,2,0},{"no1both",1,2,1},{"no8both",8,2,1},{"b0end",0,1,0}};
 for(unsigned i=0;i<sizeof cf/sizeof*cf;i++){
#ifdef ONLY
  if(!strstr(ONLY,cf[i].name))continue;
#endif
  printf("CFG %s\n",cf[i].name);
  if(cf[i].n){char m[4]={'n',(char)cf[i].n,(char)cf[i].k,(char)cf[i].dup};char g;if(wr(cmd[1],m,4)||rd(rep[0],&g,1))die("start");usleep(250000);}
#ifdef QUIET
  if(cf[i].n){long long s0[2],s1[2];char q='r';
   usleep(1500000);   // by now nothing is urgent: a second has passed since the last of it
   if(wr(cmd[1],&q,1)||rd(rep[0],(char*)s0,16))die("read");
   double t0=now();usleep(2000000);double dt=now()-t0;
   if(wr(cmd[1],&q,1)||rd(rep[0],(char*)s1,16))die("read");
   printf("R %s up=%.0f down=%.0f\n",cf[i].name,(s1[0]-s0[0])*8/dt,(s1[1]-s0[1])*8/dt);}
#else
  for(int size=1;size<=1024;size*=1024){
   long long s0[2]={0,0},s1[2]={0,0};char q='r';if(cf[i].n){if(wr(cmd[1],&q,1)||rd(rep[0],(char*)s0,16))die("read");}
   double t0=now();int N=ping(c,size,1.2,lat);double dt=now()-t0;
   if(cf[i].n){if(wr(cmd[1],&q,1)||rd(rep[0],(char*)s1,16))die("read");}
   qsort(lat,N,sizeof*lat,cmpd);
   printf("R %s_%d p50=%.1f p99=%.1f p999=%.1f max=%.1f n=%d up=%.0f down=%.0f\n",cf[i].name,size,lat[N/2],lat[(int)(N*0.99)],lat[(int)(N*0.999)],lat[N-1],N,
    (s1[0]-s0[0])*8/dt,(s1[1]-s0[1])*8/dt);}
#endif
  if(cf[i].n){char q='x',d;if(wr(cmd[1],&q,1)||rd(rep[0],&d,1))die("stop");usleep(100000);}
 }
 puts("BENCH_DONE");return 0;}
