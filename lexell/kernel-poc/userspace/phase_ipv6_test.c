#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/uio.h>
#include <sys/wait.h>
#include <unistd.h>

#define CHECK(cond, msg)                                                                  \
    do {                                                                                  \
        if (!(cond)) {                                                                    \
            fprintf(stderr, "FAIL %s (line %d, errno=%d: %s)\n", (msg), __LINE__, errno,  \
                    strerror(errno));                                                     \
            _exit(1);                                                                     \
        }                                                                                 \
    } while (0)

static int is_v4mapped_loopback(const struct in6_addr *a) {
    static const uint8_t exp[16] = {
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff, 127, 0, 0, 1
    };
    return memcmp(a->s6_addr, exp, 16) == 0;
}

static int is_v6_loopback(const struct in6_addr *a) {
    return memcmp(a->s6_addr, &in6addr_loopback, 16) == 0;
}

static void write_all(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t off = 0;
    while (off < len) {
        ssize_t n = send(fd, p + off, len - off, 0);
        if (n < 0 && errno == EAGAIN) continue;
        CHECK(n > 0, "write_all send");
        off += (size_t)n;
    }
}

static void read_all(int fd, void *buf, size_t len) {
    uint8_t *p = (uint8_t *)buf;
    size_t off = 0;
    while (off < len) {
        ssize_t n = recv(fd, p + off, len - off, 0);
        if (n < 0 && errno == EAGAIN) continue;
        CHECK(n > 0, "read_all recv");
        off += (size_t)n;
    }
}

static void test_native_v6_loopback_and_sockopts(void) {
    int lst = socket(AF_INET6, SOCK_STREAM, 0);
    CHECK(lst >= 0, "socket AF_INET6 STREAM");

    int val = -1;
    socklen_t vlen = sizeof(val);
    CHECK(getsockopt(lst, SOL_SOCKET, SO_DOMAIN, &val, &vlen) == 0 && val == AF_INET6, "SO_DOMAIN == AF_INET6");
    CHECK(getsockopt(lst, SOL_SOCKET, SO_TYPE, &val, &vlen) == 0 && val == SOCK_STREAM, "SO_TYPE == SOCK_STREAM");
    CHECK(getsockopt(lst, IPPROTO_IPV6, IPV6_V6ONLY, &val, &vlen) == 0 && val == 0, "default IPV6_V6ONLY == 0");
    CHECK(getsockopt(lst, IPPROTO_IPV6, IPV6_UNICAST_HOPS, &val, &vlen) == 0 && val == 64, "default IPV6_UNICAST_HOPS == 64");

    int hops = 128;
    CHECK(setsockopt(lst, IPPROTO_IPV6, IPV6_UNICAST_HOPS, &hops, sizeof(hops)) == 0, "set IPV6_UNICAST_HOPS=128");
    CHECK(getsockopt(lst, IPPROTO_IPV6, IPV6_UNICAST_HOPS, &val, &vlen) == 0 && val == 128, "get IPV6_UNICAST_HOPS==128");
    hops = -1;
    CHECK(setsockopt(lst, IPPROTO_IPV6, IPV6_UNICAST_HOPS, &hops, sizeof(hops)) == 0, "reset IPV6_UNICAST_HOPS=-1");
    CHECK(getsockopt(lst, IPPROTO_IPV6, IPV6_UNICAST_HOPS, &val, &vlen) == 0 && val == 64, "get IPV6_UNICAST_HOPS==64");

    int tc = 0x2e;
    CHECK(setsockopt(lst, IPPROTO_IPV6, IPV6_TCLASS, &tc, sizeof(tc)) == 0, "set IPV6_TCLASS=0x2e");
    CHECK(getsockopt(lst, IPPROTO_IPV6, IPV6_TCLASS, &val, &vlen) == 0 && val == 0x2e, "get IPV6_TCLASS==0x2e");

    struct sockaddr_in6 bind_addr;
    memset(&bind_addr, 0, sizeof(bind_addr));
    bind_addr.sin6_family = AF_INET6;
    bind_addr.sin6_addr = in6addr_loopback;
    bind_addr.sin6_port = 0;
    CHECK(bind(lst, (struct sockaddr *)&bind_addr, sizeof(bind_addr)) == 0, "bind [::1]:0");

    struct sockaddr_in6 sn;
    socklen_t sn_len = sizeof(sn);
    memset(&sn, 0, sizeof(sn));
    CHECK(getsockname(lst, (struct sockaddr *)&sn, &sn_len) == 0, "getsockname [::1]");
    CHECK(sn_len == sizeof(struct sockaddr_in6) && sn.sin6_family == AF_INET6, "getsockname len/family");
    CHECK(is_v6_loopback(&sn.sin6_addr) && ntohs(sn.sin6_port) > 0, "getsockname [::1]:port");

    CHECK(listen(lst, 8) == 0, "listen [::1]");

    int cli = socket(AF_INET6, SOCK_STREAM, 0);
    CHECK(cli >= 0, "cli socket AF_INET6");
    CHECK(connect(cli, (struct sockaddr *)&sn, sizeof(sn)) == 0, "connect [::1]");

    struct sockaddr_in6 peer;
    socklen_t peer_len = sizeof(peer);
    memset(&peer, 0, sizeof(peer));
    int srv = accept(lst, (struct sockaddr *)&peer, &peer_len);
    CHECK(srv >= 0, "accept [::1]");
    CHECK(peer_len == sizeof(struct sockaddr_in6) && peer.sin6_family == AF_INET6, "accept peer len/family");
    CHECK(is_v6_loopback(&peer.sin6_addr) && ntohs(peer.sin6_port) > 0, "accept peer [::1]");

    struct sockaddr_in6 gp;
    socklen_t gp_len = sizeof(gp);
    CHECK(getpeername(cli, (struct sockaddr *)&gp, &gp_len) == 0, "getpeername cli");
    CHECK(gp_len == sizeof(struct sockaddr_in6) && gp.sin6_family == AF_INET6 && is_v6_loopback(&gp.sin6_addr) && gp.sin6_port == sn.sin6_port, "getpeername matches [::1]:port");

    const char *m1 = "ping-ipv6";
    const char *m2 = "pong-ipv6";
    char buf[32];
    write_all(cli, m1, strlen(m1));
    read_all(srv, buf, strlen(m1));
    CHECK(memcmp(buf, m1, strlen(m1)) == 0, "srv recv ping-ipv6");
    write_all(srv, m2, strlen(m2));
    read_all(cli, buf, strlen(m2));
    CHECK(memcmp(buf, m2, strlen(m2)) == 0, "cli recv pong-ipv6");

    close(cli);
    close(srv);
    close(lst);
    printf("[ipv6_test] PASS Test 1: native [::1] TCP + getsockname/getpeername + IPPROTO_IPV6 sockopts\n");
}

static void test_dual_stack_and_v6only(void) {
    // Dual-stack listener on [::] (default IPV6_V6ONLY=0)
    int dual = socket(AF_INET6, SOCK_STREAM, 0);
    CHECK(dual >= 0, "dual socket");
    struct sockaddr_in6 a6;
    memset(&a6, 0, sizeof(a6));
    a6.sin6_family = AF_INET6;
    a6.sin6_addr = in6addr_any;
    a6.sin6_port = htons(19001);
    CHECK(bind(dual, (struct sockaddr *)&a6, sizeof(a6)) == 0, "bind [::]:19001");
    CHECK(listen(dual, 8) == 0, "listen [::]:19001");

    // Binding IPv4 0.0.0.0:19001 while [::]:19001 has V6ONLY=0 must fail with EADDRINUSE
    int conflict4 = socket(AF_INET, SOCK_STREAM, 0);
    CHECK(conflict4 >= 0, "conflict4 socket");
    struct sockaddr_in a4;
    memset(&a4, 0, sizeof(a4));
    a4.sin_family = AF_INET;
    a4.sin_addr.s_addr = htonl(INADDR_ANY);
    a4.sin_port = htons(19001);
    CHECK(bind(conflict4, (struct sockaddr *)&a4, sizeof(a4)) < 0 && errno == EADDRINUSE, "IPv4 bind conflicts with dual-stack [::]");
    close(conflict4);

    // 1. Plain IPv4 127.0.0.1 client connects to dual-stack [::]:19001
    int c4 = socket(AF_INET, SOCK_STREAM, 0);
    CHECK(c4 >= 0, "c4 socket");
    a4.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    CHECK(connect(c4, (struct sockaddr *)&a4, sizeof(a4)) == 0, "IPv4 connect to dual-stack [::]");

    struct sockaddr_in6 peer;
    socklen_t plen = sizeof(peer);
    memset(&peer, 0, sizeof(peer));
    int s4 = accept(dual, (struct sockaddr *)&peer, &plen);
    CHECK(s4 >= 0, "accept IPv4 on dual-stack");
    CHECK(plen == sizeof(struct sockaddr_in6) && peer.sin6_family == AF_INET6, "dual accept family=AF_INET6");
    CHECK(is_v4mapped_loopback(&peer.sin6_addr), "dual accept peer == ::ffff:127.0.0.1");

    char buf[32];
    write_all(c4, "v4-to-v6", 8);
    read_all(s4, buf, 8);
    CHECK(memcmp(buf, "v4-to-v6", 8) == 0, "dual v4->v6 payload");
    write_all(s4, "v6-to-v4", 8);
    read_all(c4, buf, 8);
    CHECK(memcmp(buf, "v6-to-v4", 8) == 0, "dual v6->v4 payload");
    close(c4);
    close(s4);

    // 2. AF_INET6 client connecting to ::ffff:127.0.0.1:19001
    int cm = socket(AF_INET6, SOCK_STREAM, 0);
    CHECK(cm >= 0, "cm socket");
    struct sockaddr_in6 mapped;
    memset(&mapped, 0, sizeof(mapped));
    mapped.sin6_family = AF_INET6;
    mapped.sin6_port = htons(19001);
    mapped.sin6_addr.s6_addr[10] = 0xff;
    mapped.sin6_addr.s6_addr[11] = 0xff;
    mapped.sin6_addr.s6_addr[12] = 127;
    mapped.sin6_addr.s6_addr[15] = 1;
    CHECK(connect(cm, (struct sockaddr *)&mapped, sizeof(mapped)) == 0, "connect ::ffff:127.0.0.1");
    plen = sizeof(peer);
    int sm = accept(dual, (struct sockaddr *)&peer, &plen);
    CHECK(sm >= 0 && is_v4mapped_loopback(&peer.sin6_addr), "accept ::ffff:127.0.0.1");
    write_all(cm, "mapped!", 7);
    read_all(sm, buf, 7);
    CHECK(memcmp(buf, "mapped!", 7) == 0, "mapped payload");
    close(cm);
    close(sm);

    // 3. Native AF_INET6 [::1] client connecting to dual-stack [::]:19001
    int c6 = socket(AF_INET6, SOCK_STREAM, 0);
    CHECK(c6 >= 0, "c6 socket");
    a6.sin6_addr = in6addr_loopback;
    CHECK(connect(c6, (struct sockaddr *)&a6, sizeof(a6)) == 0, "connect [::1] to dual-stack");
    plen = sizeof(peer);
    int s6 = accept(dual, (struct sockaddr *)&peer, &plen);
    CHECK(s6 >= 0 && is_v6_loopback(&peer.sin6_addr), "accept [::1] on dual-stack");
    close(c6);
    close(s6);
    close(dual);

    // 4. IPV6_V6ONLY=1 listener on [::]:19002 rejects IPv4 connect & accepts [::1]
    int v6o = socket(AF_INET6, SOCK_STREAM, 0);
    CHECK(v6o >= 0, "v6o socket");
    int one = 1;
    CHECK(setsockopt(v6o, IPPROTO_IPV6, IPV6_V6ONLY, &one, sizeof(one)) == 0, "set IPV6_V6ONLY=1");
    int chk = 0;
    socklen_t clen = sizeof(chk);
    CHECK(getsockopt(v6o, IPPROTO_IPV6, IPV6_V6ONLY, &chk, &clen) == 0 && chk == 1, "get IPV6_V6ONLY==1");
    a6.sin6_addr = in6addr_any;
    a6.sin6_port = htons(19002);
    CHECK(bind(v6o, (struct sockaddr *)&a6, sizeof(a6)) == 0, "bind v6only [::]:19002");
    CHECK(listen(v6o, 8) == 0, "listen v6only [::]:19002");

    int rej4 = socket(AF_INET, SOCK_STREAM, 0);
    CHECK(rej4 >= 0, "rej4 socket");
    a4.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    a4.sin_port = htons(19002);
    CHECK(connect(rej4, (struct sockaddr *)&a4, sizeof(a4)) < 0 && errno == ECONNREFUSED, "IPv4 rejected by IPV6_V6ONLY=1");
    close(rej4);

    // Co-binding IPv4 on same port 19002 succeeds when IPv6 listener is V6ONLY=1!
    int co4 = socket(AF_INET, SOCK_STREAM, 0);
    CHECK(co4 >= 0, "co4 socket");
    a4.sin_addr.s_addr = htonl(INADDR_ANY);
    a4.sin_port = htons(19002);
    CHECK(bind(co4, (struct sockaddr *)&a4, sizeof(a4)) == 0, "co-bind IPv4 alongside V6ONLY=1");
    close(co4);

    // V6ONLY=1 client rejects ::ffff:127.0.0.1 connect with ENETUNREACH
    int c6o = socket(AF_INET6, SOCK_STREAM, 0);
    CHECK(c6o >= 0, "c6o socket");
    CHECK(setsockopt(c6o, IPPROTO_IPV6, IPV6_V6ONLY, &one, sizeof(one)) == 0, "cli set IPV6_V6ONLY=1");
    mapped.sin6_port = htons(19002);
    CHECK(connect(c6o, (struct sockaddr *)&mapped, sizeof(mapped)) < 0 && errno == ENETUNREACH, "V6ONLY client rejects v4-mapped");
    a6.sin6_addr = in6addr_loopback;
    a6.sin6_port = htons(19002);
    CHECK(connect(c6o, (struct sockaddr *)&a6, sizeof(a6)) == 0, "V6ONLY client connects [::1]");
    int s6o = accept(v6o, NULL, NULL);
    CHECK(s6o >= 0, "V6ONLY accept [::1]");
    close(c6o);
    close(s6o);
    close(v6o);
    printf("[ipv6_test] PASS Test 2 & 3: dual-stack [::] (IPv4 ::ffff:127.0.0.1 + [::1]) & IPV6_V6ONLY=1\n");
}

static void test_udp6_and_dual_stack_udp(void) {
    int usrv = socket(AF_INET6, SOCK_DGRAM, 0);
    CHECK(usrv >= 0, "udp6 srv socket");
    struct sockaddr_in6 a6;
    memset(&a6, 0, sizeof(a6));
    a6.sin6_family = AF_INET6;
    a6.sin6_addr = in6addr_any;
    a6.sin6_port = htons(19053);
    CHECK(bind(usrv, (struct sockaddr *)&a6, sizeof(a6)) == 0, "bind udp6 [::]:19053");

    // 1. Native IPv6 UDP sendto/recvfrom on [::1]
    int u6 = socket(AF_INET6, SOCK_DGRAM, 0);
    CHECK(u6 >= 0, "udp6 cli socket");
    a6.sin6_addr = in6addr_loopback;
    CHECK(sendto(u6, "udp6-msg", 8, 0, (struct sockaddr *)&a6, sizeof(a6)) == 8, "sendto [::1]");

    char buf[64];
    struct sockaddr_in6 from;
    socklen_t flen = sizeof(from);
    memset(&from, 0, sizeof(from));
    ssize_t n = recvfrom(usrv, buf, sizeof(buf), 0, (struct sockaddr *)&from, &flen);
    CHECK(n == 8 && memcmp(buf, "udp6-msg", 8) == 0, "recvfrom udp6-msg");
    CHECK(flen == sizeof(struct sockaddr_in6) && from.sin6_family == AF_INET6 && is_v6_loopback(&from.sin6_addr), "recvfrom src == [::1]");

    // 2. IPv4 UDP sent to 127.0.0.1:19053 received on dual-stack [::] as ::ffff:127.0.0.1
    int u4 = socket(AF_INET, SOCK_DGRAM, 0);
    CHECK(u4 >= 0, "udp4 cli socket");
    struct sockaddr_in a4;
    memset(&a4, 0, sizeof(a4));
    a4.sin_family = AF_INET;
    a4.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    a4.sin_port = htons(19053);
    CHECK(sendto(u4, "udp4-msg", 8, 0, (struct sockaddr *)&a4, sizeof(a4)) == 8, "sendto 127.0.0.1");

    flen = sizeof(from);
    memset(&from, 0, sizeof(from));
    n = recvfrom(usrv, buf, sizeof(buf), 0, (struct sockaddr *)&from, &flen);
    CHECK(n == 8 && memcmp(buf, "udp4-msg", 8) == 0, "recvfrom udp4-msg");
    CHECK(flen == sizeof(struct sockaddr_in6) && from.sin6_family == AF_INET6 && is_v4mapped_loopback(&from.sin6_addr), "recvfrom src == ::ffff:127.0.0.1");

    // 3. sendmsg / recvmsg with sockaddr_in6
    struct iovec siov = { .iov_base = (void *)"msg6-ok", .iov_len = 7 };
    struct msghdr smsg;
    memset(&smsg, 0, sizeof(smsg));
    smsg.msg_name = &a6;
    smsg.msg_namelen = sizeof(a6);
    smsg.msg_iov = &siov;
    smsg.msg_iovlen = 1;
    CHECK(sendmsg(u6, &smsg, 0) == 7, "sendmsg udp6");

    memset(buf, 0, sizeof(buf));
    memset(&from, 0, sizeof(from));
    struct iovec riov = { .iov_base = buf, .iov_len = sizeof(buf) };
    struct msghdr rmsg;
    memset(&rmsg, 0, sizeof(rmsg));
    rmsg.msg_name = &from;
    rmsg.msg_namelen = sizeof(from);
    rmsg.msg_iov = &riov;
    rmsg.msg_iovlen = 1;
    n = recvmsg(usrv, &rmsg, 0);
    CHECK(n == 7 && memcmp(buf, "msg6-ok", 7) == 0, "recvmsg udp6");
    CHECK(rmsg.msg_namelen == sizeof(struct sockaddr_in6) && from.sin6_family == AF_INET6 && is_v6_loopback(&from.sin6_addr), "recvmsg src == [::1]");

    close(u4);
    close(u6);
    close(usrv);
    printf("[ipv6_test] PASS Test 4: AF_INET6 UDP loopback, dual-stack IPv4->IPv6 UDP & sendmsg/recvmsg\n");
}

/* Datagrams wait in turn: none replaces the one before it, each keeps its sender, and one
 * that finds no room is dropped, not one that waits. */
static void test_udp_queue(void) {
    int srv = socket(AF_INET6, SOCK_DGRAM, 0), c4 = socket(AF_INET, SOCK_DGRAM, 0), c6 = socket(AF_INET6, SOCK_DGRAM, 0);
    CHECK(srv >= 0 && c4 >= 0 && c6 >= 0, "queue sockets");
    struct sockaddr_in6 any = { .sin6_family = AF_INET6, .sin6_addr = IN6ADDR_ANY_INIT, .sin6_port = htons(19054) };
    struct sockaddr_in6 to6 = any, from;
    to6.sin6_addr = in6addr_loopback;
    struct sockaddr_in to4 = { .sin_family = AF_INET, .sin_port = htons(19054) };
    to4.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    CHECK(bind(srv, (struct sockaddr *)&any, sizeof(any)) == 0, "bind the queue's socket");
    CHECK(sendto(c4, "one", 3, 0, (struct sockaddr *)&to4, sizeof(to4)) == 3, "queue one");
    CHECK(sendto(c6, "twotwo", 6, 0, (struct sockaddr *)&to6, sizeof(to6)) == 6, "queue two");
    CHECK(sendto(c4, "three", 5, 0, (struct sockaddr *)&to4, sizeof(to4)) == 5, "queue three");

    char buf[1024];
    int avail = 0;
    socklen_t flen = sizeof(from);
    CHECK(ioctl(srv, FIONREAD, &avail) == 0 && avail == 3, "FIONREAD is the next datagram's length");
    ssize_t n = recvfrom(srv, buf, sizeof(buf), MSG_DONTWAIT, (struct sockaddr *)&from, &flen);
    CHECK(n == 3 && memcmp(buf, "one", 3) == 0 && is_v4mapped_loopback(&from.sin6_addr), "the first, from IPv4");
    struct pollfd p = { .fd = srv, .events = POLLIN };
    CHECK(poll(&p, 1, 0) == 1 && (p.revents & POLLIN), "readable while more wait");

    struct iovec iov = { .iov_base = buf, .iov_len = sizeof(buf) };
    struct msghdr m = { .msg_name = &from, .msg_iov = &iov, .msg_iovlen = 1 };
    for (int flags = MSG_PEEK; ; flags = 0) {
        m.msg_namelen = sizeof(from);
        n = recvmsg(srv, &m, flags | MSG_DONTWAIT);
        CHECK(n == 6 && memcmp(buf, "twotwo", 6) == 0 && is_v6_loopback(&from.sin6_addr), "the second, from IPv6");
        if (!flags) break;
    }
    flen = sizeof(from);
    n = recvfrom(srv, buf, sizeof(buf), MSG_DONTWAIT, (struct sockaddr *)&from, &flen);
    CHECK(n == 5 && memcmp(buf, "three", 5) == 0 && is_v4mapped_loopback(&from.sin6_addr), "the third, from IPv4");
    CHECK(recv(srv, buf, sizeof(buf), MSG_DONTWAIT) == -1 && errno == EAGAIN, "nothing more");

    /* Far more than there is room for: the first ones are kept, whole and in order. */
    for (int i = 0; i < 100; i++) {
        memset(buf, 'a' + i % 26, 1000);
        buf[0] = (char)i;
        CHECK(sendto(c4, buf, 1000, 0, (struct sockaddr *)&to4, sizeof(to4)) == 1000, "flood");
    }
    int got = 0;
    while (poll(&p, 1, 0) == 1 && read(srv, buf, sizeof(buf)) == 1000) {
        CHECK(buf[0] == (char)got && buf[1] == 'a' + got % 26 && buf[999] == 'a' + got % 26, "flood: whole and in order");
        got++;
    }
    CHECK(got >= 8 && got < 100, "flood: some wait, the rest are dropped");
    CHECK(sendto(c6, "after", 5, 0, (struct sockaddr *)&to6, sizeof(to6)) == 5, "after the flood");
    CHECK(recv(srv, buf, sizeof(buf), MSG_DONTWAIT) == 5 && memcmp(buf, "after", 5) == 0, "taken again after the flood");
    close(srv);
    close(c4);
    close(c6);
    printf("[ipv6_test] PASS Test 4b: UDP datagrams wait in turn (%d of 100 x 1000 B held)\n", got);
}

struct srv_ctx {
    volatile int ready;
    uint16_t port;
};

static void *cross_core_v6_server(void *arg) {
    struct srv_ctx *ctx = (struct srv_ctx *)arg;
    int lst = socket(AF_INET6, SOCK_STREAM | SOCK_NONBLOCK, 0);
    CHECK(lst >= 0, "cc srv socket");
    struct sockaddr_in6 a6;
    memset(&a6, 0, sizeof(a6));
    a6.sin6_family = AF_INET6;
    a6.sin6_addr = in6addr_any; // dual-stack [::]
    a6.sin6_port = htons(ctx->port);
    CHECK(bind(lst, (struct sockaddr *)&a6, sizeof(a6)) == 0, "cc srv bind");
    CHECK(listen(lst, 8) == 0, "cc srv listen");

    int ep = epoll_create1(0);
    CHECK(ep >= 0, "cc epoll_create1");
    struct epoll_event ev;
    memset(&ev, 0, sizeof(ev));
    ev.events = EPOLLIN;
    ev.data.fd = lst;
    CHECK(epoll_ctl(ep, EPOLL_CTL_ADD, lst, &ev) == 0, "cc epoll_ctl add lst");

    __sync_synchronize();
    ctx->ready = 1;

    // Serve 2 connections: #1 native [::1], #2 dual-stack 127.0.0.1
    uint8_t buf[4096];
    for (int k = 0; k < 2; k++) {
        struct epoll_event out;
        int nready = epoll_wait(ep, &out, 1, 5000);
        CHECK(nready == 1 && out.data.fd == lst, "cc epoll_wait lst");

        struct sockaddr_in6 peer;
        socklen_t plen = sizeof(peer);
        memset(&peer, 0, sizeof(peer));
        int conn = accept4(lst, (struct sockaddr *)&peer, &plen, 0);
        CHECK(conn >= 0, "cc accept4");
        CHECK(plen == sizeof(struct sockaddr_in6) && peer.sin6_family == AF_INET6, "cc accept4 family");
        if (k == 0) {
            CHECK(is_v6_loopback(&peer.sin6_addr), "cc conn0 peer == [::1]");
        } else {
            CHECK(is_v4mapped_loopback(&peer.sin6_addr), "cc conn1 peer == ::ffff:127.0.0.1");
        }

        read_all(conn, buf, sizeof(buf));
        for (size_t i = 0; i < sizeof(buf); i++) buf[i] ^= 0x5a;
        write_all(conn, buf, sizeof(buf));
        close(conn);
    }

    close(ep);
    close(lst);
    return NULL;
}

static void test_cross_core_v6_and_epoll(void) {
    struct srv_ctx ctx = { .ready = 0, .port = 19090 };
    pthread_t th;
    CHECK(pthread_create(&th, NULL, cross_core_v6_server, &ctx) == 0, "pthread_create cc srv");
    while (!ctx.ready) {
        usleep(1000);
    }

    uint8_t send_buf[4096];
    uint8_t recv_buf[4096];
    for (size_t i = 0; i < sizeof(send_buf); i++) send_buf[i] = (uint8_t)(i * 13u + 7u);

    // Client #1: native AF_INET6 [::1]
    int c6 = socket(AF_INET6, SOCK_STREAM, 0);
    CHECK(c6 >= 0, "cc cli6 socket");
    struct sockaddr_in6 a6;
    memset(&a6, 0, sizeof(a6));
    a6.sin6_family = AF_INET6;
    a6.sin6_addr = in6addr_loopback;
    a6.sin6_port = htons(ctx.port);
    CHECK(connect(c6, (struct sockaddr *)&a6, sizeof(a6)) == 0, "cc cli6 connect [::1]");
    write_all(c6, send_buf, sizeof(send_buf));
    read_all(c6, recv_buf, sizeof(recv_buf));
    for (size_t i = 0; i < sizeof(send_buf); i++) {
        CHECK(recv_buf[i] == (uint8_t)(send_buf[i] ^ 0x5a), "cc cli6 payload verify");
    }
    close(c6);

    // Client #2: plain AF_INET 127.0.0.1 -> cross-core dual-stack [::]
    int c4 = socket(AF_INET, SOCK_STREAM, 0);
    CHECK(c4 >= 0, "cc cli4 socket");
    struct sockaddr_in a4;
    memset(&a4, 0, sizeof(a4));
    a4.sin_family = AF_INET;
    a4.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    a4.sin_port = htons(ctx.port);
    CHECK(connect(c4, (struct sockaddr *)&a4, sizeof(a4)) == 0, "cc cli4 connect 127.0.0.1");
    write_all(c4, send_buf, sizeof(send_buf));
    read_all(c4, recv_buf, sizeof(recv_buf));
    for (size_t i = 0; i < sizeof(send_buf); i++) {
        CHECK(recv_buf[i] == (uint8_t)(send_buf[i] ^ 0x5a), "cc cli4 payload verify");
    }
    close(c4);

    CHECK(pthread_join(th, NULL) == 0, "pthread_join cc srv");
    printf("[ipv6_test] PASS Test 5: 2-vCPU cross-core [::1] + dual-stack TCP loopback + epoll_wait (4 KiB x2)\n");
}

static void test_tcp_info_cubic_and_bufs(void) {
    int s = socket(AF_INET6, SOCK_STREAM, 0);
    CHECK(s >= 0, "tcp_info socket");

    char cc[16];
    socklen_t cclen = sizeof(cc);
    memset(cc, 0, sizeof(cc));
    CHECK(getsockopt(s, IPPROTO_TCP, TCP_CONGESTION, cc, &cclen) == 0, "getsockopt TCP_CONGESTION");
    CHECK(strcmp(cc, "cubic") == 0, "TCP_CONGESTION == cubic");
    CHECK(setsockopt(s, IPPROTO_TCP, TCP_CONGESTION, "cubic", 6) == 0, "setsockopt TCP_CONGESTION cubic");
    CHECK(setsockopt(s, IPPROTO_TCP, TCP_CONGESTION, "bogus", 6) < 0 && errno == ENOENT, "setsockopt unknown CC fails ENOENT");

    int req = 262144;
    CHECK(setsockopt(s, SOL_SOCKET, SO_RCVBUF, &req, sizeof(req)) == 0, "setsockopt SO_RCVBUF 256K");
    CHECK(setsockopt(s, SOL_SOCKET, SO_SNDBUF, &req, sizeof(req)) == 0, "setsockopt SO_SNDBUF 256K");
    int got = 0;
    socklen_t glen = sizeof(got);
    CHECK(getsockopt(s, SOL_SOCKET, SO_RCVBUF, &got, &glen) == 0 && got == 262144, "getsockopt SO_RCVBUF == 256K");
    glen = sizeof(got);
    CHECK(getsockopt(s, SOL_SOCKET, SO_SNDBUF, &got, &glen) == 0 && got == 262144, "getsockopt SO_SNDBUF == 256K");

    struct tcp_info ti;
    socklen_t tilen = sizeof(ti);
    memset(&ti, 0, sizeof(ti));
    CHECK(getsockopt(s, IPPROTO_TCP, TCP_INFO, &ti, &tilen) == 0, "getsockopt TCP_INFO");
    CHECK(tilen >= 104, "TCP_INFO len >= 104");
    CHECK(ti.tcpi_snd_cwnd >= 10 && ti.tcpi_rto >= 20000 && ti.tcpi_snd_mss >= 1300, "TCP_INFO IW10/RTO/MSS");

    close(s);
    printf("[ipv6_test] PASS Test 6: TCP_CONGESTION=cubic, SO_RCVBUF/SO_SNDBUF=256KiB & TCP_INFO (cwnd=%u rto=%uus mss=%u)\n",
           ti.tcpi_snd_cwnd, ti.tcpi_rto, ti.tcpi_snd_mss);
}

struct nl_sockaddr {
    uint16_t nl_family;
    uint16_t nl_pad;
    uint32_t nl_pid;
    uint32_t nl_groups;
};

struct nl_hdr {
    uint32_t nlmsg_len;
    uint16_t nlmsg_type;
    uint16_t nlmsg_flags;
    uint32_t nlmsg_seq;
    uint32_t nlmsg_pid;
};

struct nl_ifinfo {
    uint8_t  ifi_family;
    uint8_t  ifi_pad;
    uint16_t ifi_type;
    int32_t  ifi_index;
    uint32_t ifi_flags;
    uint32_t ifi_change;
};

struct nl_ifaddr {
    uint8_t  ifa_family;
    uint8_t  ifa_prefixlen;
    uint8_t  ifa_flags;
    uint8_t  ifa_scope;
    uint32_t ifa_index;
};

struct nl_rtmsg {
    uint8_t  rtm_family;
    uint8_t  rtm_dst_len;
    uint8_t  rtm_src_len;
    uint8_t  rtm_tos;
    uint8_t  rtm_table;
    uint8_t  rtm_protocol;
    uint8_t  rtm_scope;
    uint8_t  rtm_type;
    uint32_t rtm_flags;
};

struct nl_rta {
    uint16_t rta_len;
    uint16_t rta_type;
};

#define LXL_AF_NETLINK   16
#define LXL_NL_ROUTE     0
#define LXL_NLMSG_ERROR  2
#define LXL_NLMSG_DONE   3
#define LXL_NLM_F_REQ    0x0001
#define LXL_NLM_F_MULTI  0x0002
#define LXL_NLM_F_DUMP   0x0300
#define LXL_RTM_NEWLINK  16
#define LXL_RTM_GETLINK  18
#define LXL_RTM_NEWADDR  20
#define LXL_RTM_GETADDR  22
#define LXL_RTM_NEWROUTE 24
#define LXL_RTM_GETROUTE 26
#define LXL_NL_ALIGN(x)  (((x) + 3u) & ~3u)

static void test_netlink_rtnetlink(void) {
    // 1. Socket creation, error check, SO_DOMAIN / SO_TYPE
    int bad = socket(LXL_AF_NETLINK, SOCK_RAW, 99);
    CHECK(bad < 0 && errno == EPROTONOSUPPORT, "netlink unknown proto EPROTONOSUPPORT");

    int sdg = socket(LXL_AF_NETLINK, SOCK_DGRAM, LXL_NL_ROUTE);
    CHECK(sdg >= 0, "netlink SOCK_DGRAM socket");
    int styp = 0;
    socklen_t slen = sizeof(styp);
    CHECK(getsockopt(sdg, SOL_SOCKET, SO_TYPE, &styp, &slen) == 0 && styp == SOCK_DGRAM, "netlink SO_TYPE DGRAM");
    close(sdg);

    int nl = socket(LXL_AF_NETLINK, SOCK_RAW, LXL_NL_ROUTE);
    CHECK(nl >= 0, "netlink SOCK_RAW socket");
    int sdom = 0;
    slen = sizeof(sdom);
    CHECK(getsockopt(nl, SOL_SOCKET, SO_DOMAIN, &sdom, &slen) == 0 && sdom == LXL_AF_NETLINK, "netlink SO_DOMAIN == 16");
    slen = sizeof(styp);
    CHECK(getsockopt(nl, SOL_SOCKET, SO_TYPE, &styp, &slen) == 0 && styp == SOCK_RAW, "netlink SO_TYPE RAW");

    // 2. bind(nl_pid=0 -> auto-assigned) + getsockname + getpeername
    struct nl_sockaddr sa;
    memset(&sa, 0, sizeof(sa));
    sa.nl_family = LXL_AF_NETLINK;
    sa.nl_pid = 0;
    sa.nl_groups = 0;
    CHECK(bind(nl, (struct sockaddr *)&sa, sizeof(sa)) == 0, "netlink bind");

    struct nl_sockaddr bound;
    memset(&bound, 0, sizeof(bound));
    socklen_t blen = sizeof(bound);
    CHECK(getsockname(nl, (struct sockaddr *)&bound, &blen) == 0, "netlink getsockname");
    CHECK(blen == sizeof(struct nl_sockaddr) && bound.nl_family == LXL_AF_NETLINK && bound.nl_pid != 0,
          "netlink getsockname pid assigned");

    struct nl_sockaddr peer;
    memset(&peer, 0xff, sizeof(peer));
    socklen_t plen = sizeof(peer);
    CHECK(getpeername(nl, (struct sockaddr *)&peer, &plen) == 0, "netlink getpeername");
    CHECK(plen == sizeof(struct nl_sockaddr) && peer.nl_family == LXL_AF_NETLINK && peer.nl_pid == 0 && peer.nl_groups == 0,
          "netlink getpeername kernel");

    // Poll before send: writable, not readable
    struct pollfd pfd = { .fd = nl, .events = POLLIN | POLLOUT, .revents = 0 };
    CHECK(poll(&pfd, 1, 0) == 1 && (pfd.revents & POLLOUT) != 0 && (pfd.revents & POLLIN) == 0, "netlink poll before send");

    struct nl_sockaddr kdst;
    memset(&kdst, 0, sizeof(kdst));
    kdst.nl_family = LXL_AF_NETLINK;

    // 3. RTM_GETLINK dump (lo + eth0 + NLMSG_DONE)
    struct {
        struct nl_hdr h;
        struct nl_ifinfo ifi;
    } req_link;
    memset(&req_link, 0, sizeof(req_link));
    req_link.h.nlmsg_len = sizeof(req_link);
    req_link.h.nlmsg_type = LXL_RTM_GETLINK;
    req_link.h.nlmsg_flags = LXL_NLM_F_REQ | LXL_NLM_F_DUMP;
    req_link.h.nlmsg_seq = 1;
    CHECK(sendto(nl, &req_link, sizeof(req_link), 0, (struct sockaddr *)&kdst, sizeof(kdst)) == (ssize_t)sizeof(req_link),
          "netlink sendto RTM_GETLINK");

    pfd.revents = 0;
    CHECK(poll(&pfd, 1, 0) == 1 && (pfd.revents & POLLIN) != 0, "netlink poll readable after send");

    uint8_t buf[4096];
    struct nl_sockaddr from;
    socklen_t flen = sizeof(from);
    memset(&from, 0xff, sizeof(from));
    ssize_t n = recvfrom(nl, buf, sizeof(buf), 0, (struct sockaddr *)&from, &flen);
    CHECK(n > 0, "netlink recvfrom RTM_GETLINK");
    CHECK(flen == sizeof(struct nl_sockaddr) && from.nl_family == LXL_AF_NETLINK && from.nl_pid == 0, "netlink recvfrom kernel src");

    int seen_lo = 0, seen_eth0 = 0, seen_done = 0;
    for (size_t off = 0; off + sizeof(struct nl_hdr) <= (size_t)n; ) {
        struct nl_hdr h;
        memcpy(&h, buf + off, sizeof(h));
        CHECK(h.nlmsg_len >= sizeof(h) && off + h.nlmsg_len <= (size_t)n, "link nlmsg_len bounds");
        CHECK(h.nlmsg_seq == 1 && h.nlmsg_pid == bound.nl_pid, "link seq/pid match");
        if (h.nlmsg_type == LXL_RTM_NEWLINK) {
            struct nl_ifinfo ifi;
            memcpy(&ifi, buf + off + sizeof(h), sizeof(ifi));
            char ifname[16] = {0};
            uint32_t mtu = 0;
            uint8_t oper = 255;
            size_t aoff = off + sizeof(h) + sizeof(ifi);
            while (aoff + sizeof(struct nl_rta) <= off + h.nlmsg_len) {
                struct nl_rta rta;
                memcpy(&rta, buf + aoff, sizeof(rta));
                if (rta.rta_len < sizeof(rta) || aoff + rta.rta_len > off + h.nlmsg_len) break;
                const uint8_t *val = buf + aoff + sizeof(rta);
                size_t vlen = rta.rta_len - sizeof(rta);
                if (rta.rta_type == 3 && vlen < sizeof(ifname)) memcpy(ifname, val, vlen);
                else if (rta.rta_type == 4 && vlen == 4) memcpy(&mtu, val, 4);
                else if (rta.rta_type == 16 && vlen == 1) oper = val[0];
                aoff += LXL_NL_ALIGN(rta.rta_len);
            }
            if (ifi.ifi_index == 1 && strcmp(ifname, "lo") == 0 && mtu == 65536) seen_lo = 1;
            if (ifi.ifi_index == 2 && strcmp(ifname, "eth0") == 0 && mtu == 1500 && oper == 6) seen_eth0 = 1;
        } else if (h.nlmsg_type == LXL_NLMSG_DONE) {
            seen_done = 1;
        }
        off += LXL_NL_ALIGN(h.nlmsg_len);
    }
    CHECK(seen_lo && seen_eth0 && seen_done, "RTM_GETLINK saw lo + eth0 + NLMSG_DONE");

    // 4. RTM_GETADDR (AF_UNSPEC) via sendmsg/recvmsg: 127.0.0.1, 10.0.2.15, ::1, fec0::15, fe80::...
    struct {
        struct nl_hdr h;
        struct nl_ifaddr ifa;
    } req_addr;
    memset(&req_addr, 0, sizeof(req_addr));
    req_addr.h.nlmsg_len = sizeof(req_addr);
    req_addr.h.nlmsg_type = LXL_RTM_GETADDR;
    req_addr.h.nlmsg_flags = LXL_NLM_F_REQ | LXL_NLM_F_DUMP;
    req_addr.h.nlmsg_seq = 2;
    req_addr.ifa.ifa_family = AF_UNSPEC;

    struct iovec siov = { .iov_base = &req_addr, .iov_len = sizeof(req_addr) };
    struct msghdr smsg;
    memset(&smsg, 0, sizeof(smsg));
    smsg.msg_name = &kdst;
    smsg.msg_namelen = sizeof(kdst);
    smsg.msg_iov = &siov;
    smsg.msg_iovlen = 1;
    CHECK(sendmsg(nl, &smsg, 0) == (ssize_t)sizeof(req_addr), "netlink sendmsg RTM_GETADDR");

    struct iovec riov = { .iov_base = buf, .iov_len = sizeof(buf) };
    struct msghdr rmsg;
    memset(&rmsg, 0, sizeof(rmsg));
    memset(&from, 0xff, sizeof(from));
    rmsg.msg_name = &from;
    rmsg.msg_namelen = sizeof(from);
    rmsg.msg_iov = &riov;
    rmsg.msg_iovlen = 1;
    n = recvmsg(nl, &rmsg, 0);
    CHECK(n > 0 && rmsg.msg_namelen == sizeof(from) && from.nl_family == LXL_AF_NETLINK && from.nl_pid == 0,
          "netlink recvmsg RTM_GETADDR");

    int seen_127 = 0, seen_10 = 0, seen_v6lo = 0, seen_fec0 = 0, seen_fe80 = 0;
    char v6_global_str[INET6_ADDRSTRLEN] = "none";
    seen_done = 0;
    uint8_t exp_127[4] = {127, 0, 0, 1};
    uint8_t exp_10[4]  = {10, 0, 2, 15};
    for (size_t off = 0; off + sizeof(struct nl_hdr) <= (size_t)n; ) {
        struct nl_hdr h;
        memcpy(&h, buf + off, sizeof(h));
        CHECK(h.nlmsg_seq == 2 && h.nlmsg_pid == bound.nl_pid, "addr seq/pid match");
        if (h.nlmsg_type == LXL_RTM_NEWADDR) {
            struct nl_ifaddr ifa;
            memcpy(&ifa, buf + off + sizeof(h), sizeof(ifa));
            size_t aoff = off + sizeof(h) + sizeof(ifa);
            while (aoff + sizeof(struct nl_rta) <= off + h.nlmsg_len) {
                struct nl_rta rta;
                memcpy(&rta, buf + aoff, sizeof(rta));
                if (rta.rta_len < sizeof(rta) || aoff + rta.rta_len > off + h.nlmsg_len) break;
                const uint8_t *val = buf + aoff + sizeof(rta);
                size_t vlen = rta.rta_len - sizeof(rta);
                if (rta.rta_type == 1) {
                    if (ifa.ifa_family == AF_INET && vlen == 4) {
                        if (memcmp(val, exp_127, 4) == 0 && ifa.ifa_index == 1 && ifa.ifa_prefixlen == 8) seen_127 = 1;
                        if (memcmp(val, exp_10, 4) == 0 && ifa.ifa_index == 2 && ifa.ifa_prefixlen == 24) seen_10 = 1;
                    } else if (ifa.ifa_family == AF_INET6 && vlen == 16) {
                        if (memcmp(val, &in6addr_loopback, 16) == 0 && ifa.ifa_index == 1 && ifa.ifa_prefixlen == 128) seen_v6lo = 1;
                        if (val[0] == 0xfe && val[1] == 0xc0 && ifa.ifa_index == 2 && ifa.ifa_scope == 0 && ifa.ifa_prefixlen == 64) {
                            seen_fec0 = 1;
                            inet_ntop(AF_INET6, val, v6_global_str, sizeof(v6_global_str));
                        }
                        if (val[0] == 0xfe && val[1] == 0x80 && ifa.ifa_index == 2 && ifa.ifa_scope == 253 && ifa.ifa_prefixlen == 64) seen_fe80 = 1;
                    }
                }
                aoff += LXL_NL_ALIGN(rta.rta_len);
            }
        } else if (h.nlmsg_type == LXL_NLMSG_DONE) {
            seen_done = 1;
        }
        off += LXL_NL_ALIGN(h.nlmsg_len);
    }
    CHECK(seen_127 && seen_10 && seen_v6lo && seen_fec0 && seen_fe80 && seen_done,
          "RTM_GETADDR saw 127.0.0.1 + 10.0.2.15 + ::1 + fec0::/64 + fe80::/64 + NLMSG_DONE");

    // 5. RTM_GETROUTE (AF_UNSPEC): IPv4 & IPv6 default routes + NLMSG_DONE
    struct {
        struct nl_hdr h;
        struct nl_rtmsg rt;
    } req_rt;
    memset(&req_rt, 0, sizeof(req_rt));
    req_rt.h.nlmsg_len = sizeof(req_rt);
    req_rt.h.nlmsg_type = LXL_RTM_GETROUTE;
    req_rt.h.nlmsg_flags = LXL_NLM_F_REQ | LXL_NLM_F_DUMP;
    req_rt.h.nlmsg_seq = 3;
    req_rt.rt.rtm_family = AF_UNSPEC;
    CHECK(sendto(nl, &req_rt, sizeof(req_rt), 0, (struct sockaddr *)&kdst, sizeof(kdst)) == (ssize_t)sizeof(req_rt),
          "netlink sendto RTM_GETROUTE");

    n = recvfrom(nl, buf, sizeof(buf), 0, NULL, NULL);
    CHECK(n > 0, "netlink recvfrom RTM_GETROUTE");
    int seen_def4 = 0, seen_def6 = 0;
    char v6_gw_str[INET6_ADDRSTRLEN] = "none";
    seen_done = 0;
    uint8_t exp_gw4[4]  = {10, 0, 2, 2};
    for (size_t off = 0; off + sizeof(struct nl_hdr) <= (size_t)n; ) {
        struct nl_hdr h;
        memcpy(&h, buf + off, sizeof(h));
        CHECK(h.nlmsg_seq == 3 && h.nlmsg_pid == bound.nl_pid, "route seq/pid match");
        if (h.nlmsg_type == LXL_RTM_NEWROUTE) {
            struct nl_rtmsg rt;
            memcpy(&rt, buf + off + sizeof(h), sizeof(rt));
            uint32_t oif = 0;
            int gw4_ok = 0, gw6_ok = 0;
            size_t aoff = off + sizeof(h) + sizeof(rt);
            while (aoff + sizeof(struct nl_rta) <= off + h.nlmsg_len) {
                struct nl_rta rta;
                memcpy(&rta, buf + aoff, sizeof(rta));
                if (rta.rta_len < sizeof(rta) || aoff + rta.rta_len > off + h.nlmsg_len) break;
                const uint8_t *val = buf + aoff + sizeof(rta);
                size_t vlen = rta.rta_len - sizeof(rta);
                if (rta.rta_type == 4 && vlen == 4) memcpy(&oif, val, 4);
                else if (rta.rta_type == 5 && vlen == 4 && memcmp(val, exp_gw4, 4) == 0) gw4_ok = 1;
                else if (rta.rta_type == 5 && vlen == 16 && val[0] == 0xfe && (val[1] == 0xc0 || val[1] == 0x80)) {
                    gw6_ok = 1;
                    inet_ntop(AF_INET6, val, v6_gw_str, sizeof(v6_gw_str));
                }
                aoff += LXL_NL_ALIGN(rta.rta_len);
            }
            if (rt.rtm_family == AF_INET && rt.rtm_dst_len == 0 && gw4_ok && oif == 2) seen_def4 = 1;
            if (rt.rtm_family == AF_INET6 && rt.rtm_dst_len == 0 && gw6_ok && oif == 2) seen_def6 = 1;
        } else if (h.nlmsg_type == LXL_NLMSG_DONE) {
            seen_done = 1;
        }
        off += LXL_NL_ALIGN(h.nlmsg_len);
    }
    CHECK(seen_def4 && seen_def6 && seen_done, "RTM_GETROUTE saw IPv4+IPv6 default routes + NLMSG_DONE");

    close(nl);
    printf("[ipv6_test] PASS Test 7: AF_NETLINK NETLINK_ROUTE (pid=%u, lo+eth0, v6=%s gw6=%s, RTM_GETLINK/GETADDR/GETROUTE + NLMSG_DONE)\n",
           bound.nl_pid, v6_global_str, v6_gw_str);
}

static uint16_t icmp_be16(const uint8_t *p) {
    return (uint16_t)(((uint16_t)p[0] << 8) | p[1]);
}

static void put_be16(uint8_t *p, uint16_t v) {
    p[0] = (uint8_t)(v >> 8);
    p[1] = (uint8_t)(v & 0xff);
}

static void test_icmp_and_icmpv6_ping(void) {
    // 1. IPv4 SOCK_RAW ICMP ping to 127.0.0.1 AND live external QEMU gateway 10.0.2.2
    int raw4 = socket(AF_INET, SOCK_RAW, IPPROTO_ICMP);
    CHECK(raw4 >= 0, "socket AF_INET SOCK_RAW IPPROTO_ICMP");
    int optv = 0;
    socklen_t optl = sizeof(optv);
    CHECK(getsockopt(raw4, SOL_SOCKET, SO_TYPE, &optv, &optl) == 0 && optv == SOCK_RAW, "raw4 SO_TYPE");
    optl = sizeof(optv);
    CHECK(getsockopt(raw4, SOL_SOCKET, SO_PROTOCOL, &optv, &optl) == 0 && optv == IPPROTO_ICMP, "raw4 SO_PROTOCOL");

    uint8_t req[24];
    memset(req, 0, sizeof(req));
    req[0] = 8; req[1] = 0;
    put_be16(req + 4, 0x1122);
    put_be16(req + 6, 1);
    memcpy(req + 8, "LEXPING4_LO_TEST", 16);

    struct sockaddr_in dst4;
    memset(&dst4, 0, sizeof(dst4));
    dst4.sin_family = AF_INET;
    dst4.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    CHECK(sendto(raw4, req, sizeof(req), 0, (struct sockaddr *)&dst4, sizeof(dst4)) == (ssize_t)sizeof(req),
          "raw4 sendto 127.0.0.1");

    struct pollfd pfd = { .fd = raw4, .events = POLLIN | POLLOUT, .revents = 0 };
    CHECK(poll(&pfd, 1, 1000) == 1 && (pfd.revents & POLLIN) != 0 && (pfd.revents & POLLOUT) != 0,
          "raw4 poll loopback");

    uint8_t rbuf[128];
    struct sockaddr_in from4;
    socklen_t flen4 = sizeof(from4);
    memset(&from4, 0, sizeof(from4));
    ssize_t n = recvfrom(raw4, rbuf, sizeof(rbuf), 0, (struct sockaddr *)&from4, &flen4);
    CHECK(n == 44 && from4.sin_family == AF_INET && ntohl(from4.sin_addr.s_addr) == INADDR_LOOPBACK,
          "raw4 recvfrom 127.0.0.1 len/src");
    CHECK(rbuf[0] == 0x45 && rbuf[9] == IPPROTO_ICMP, "raw4 20B IPv4 header");
    CHECK(rbuf[20] == 0 && rbuf[21] == 0 && icmp_be16(rbuf + 24) == 0x1122 && icmp_be16(rbuf + 26) == 1,
          "raw4 loopback Echo Reply hdr");
    CHECK(memcmp(rbuf + 28, "LEXPING4_LO_TEST", 16) == 0, "raw4 loopback payload");

    // Live external ICMP Echo to QEMU SLIRP gateway 10.0.2.2 over VirtIO-net
    put_be16(req + 4, 0x3344);
    put_be16(req + 6, 2);
    memcpy(req + 8, "LEXPING4_GW_TEST", 16);
    dst4.sin_addr.s_addr = htonl(0x0a000202u); // 10.0.2.2
    CHECK(sendto(raw4, req, sizeof(req), 0, (struct sockaddr *)&dst4, sizeof(dst4)) == (ssize_t)sizeof(req),
          "raw4 sendto 10.0.2.2");
    pfd.events = POLLIN;
    pfd.revents = 0;
    CHECK(poll(&pfd, 1, 3000) == 1 && (pfd.revents & POLLIN) != 0, "raw4 poll 10.0.2.2 reply");
    flen4 = sizeof(from4);
    n = recvfrom(raw4, rbuf, sizeof(rbuf), 0, (struct sockaddr *)&from4, &flen4);
    CHECK(n == 44 && ntohl(from4.sin_addr.s_addr) == 0x0a000202u, "raw4 recvfrom 10.0.2.2 len/src");
    CHECK(rbuf[0] == 0x45 && rbuf[9] == IPPROTO_ICMP && rbuf[20] == 0 && rbuf[21] == 0, "raw4 gw Echo Reply");
    CHECK(icmp_be16(rbuf + 24) == 0x3344 && icmp_be16(rbuf + 26) == 2 &&
          memcmp(rbuf + 28, "LEXPING4_GW_TEST", 16) == 0, "raw4 gw id/seq/payload");
    close(raw4);

    // 2. IPv4 SOCK_DGRAM unprivileged ping to 127.0.0.1 + getsockname ICMP ID
    int dg4 = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP);
    CHECK(dg4 >= 0, "socket AF_INET SOCK_DGRAM IPPROTO_ICMP");
    put_be16(req + 4, 0xdead);
    put_be16(req + 6, 5);
    memcpy(req + 8, "LEXDGRAM4_PING!!", 16);
    dst4.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    CHECK(sendto(dg4, req, sizeof(req), 0, (struct sockaddr *)&dst4, sizeof(dst4)) == (ssize_t)sizeof(req),
          "dg4 sendto 127.0.0.1");
    struct sockaddr_in bound4;
    socklen_t blen4 = sizeof(bound4);
    memset(&bound4, 0, sizeof(bound4));
    CHECK(getsockname(dg4, (struct sockaddr *)&bound4, &blen4) == 0 && ntohs(bound4.sin_port) != 0,
          "dg4 getsockname assigned ICMP id");
    uint16_t dg4_id = ntohs(bound4.sin_port);
    flen4 = sizeof(from4);
    n = recvfrom(dg4, rbuf, sizeof(rbuf), 0, (struct sockaddr *)&from4, &flen4);
    CHECK(n == 24 && rbuf[0] == 0 && rbuf[1] == 0 && icmp_be16(rbuf + 4) == dg4_id && icmp_be16(rbuf + 6) == 5,
          "dg4 recvfrom Echo Reply without IPv4 hdr + kernel ID");
    CHECK(memcmp(rbuf + 8, "LEXDGRAM4_PING!!", 16) == 0, "dg4 payload");
    close(dg4);

    // 3. IPv6 SOCK_RAW & SOCK_DGRAM ICMPv6 ping to ::1 + poll()
    int raw6 = socket(AF_INET6, SOCK_RAW, IPPROTO_ICMPV6);
    CHECK(raw6 >= 0, "socket AF_INET6 SOCK_RAW IPPROTO_ICMPV6");
    req[0] = 128; req[1] = 0; // ICMPv6 Echo Request
    put_be16(req + 4, 0x5566);
    put_be16(req + 6, 3);
    memcpy(req + 8, "LEXPING6_RAW_LO!", 16);
    struct sockaddr_in6 dst6;
    memset(&dst6, 0, sizeof(dst6));
    dst6.sin6_family = AF_INET6;
    dst6.sin6_addr = in6addr_loopback;
    CHECK(sendto(raw6, req, sizeof(req), 0, (struct sockaddr *)&dst6, sizeof(dst6)) == (ssize_t)sizeof(req),
          "raw6 sendto ::1");
    pfd.fd = raw6; pfd.revents = 0;
    CHECK(poll(&pfd, 1, 1000) == 1 && (pfd.revents & POLLIN) != 0, "raw6 poll ::1");
    struct sockaddr_in6 from6;
    socklen_t flen6 = sizeof(from6);
    n = recvfrom(raw6, rbuf, sizeof(rbuf), 0, (struct sockaddr *)&from6, &flen6);
    CHECK(n == 24 && is_v6_loopback(&from6.sin6_addr) && rbuf[0] == 129 && rbuf[1] == 0 &&
          icmp_be16(rbuf + 4) == 0x5566 && icmp_be16(rbuf + 6) == 3 &&
          memcmp(rbuf + 8, "LEXPING6_RAW_LO!", 16) == 0, "raw6 ::1 Echo Reply");
    close(raw6);

    int dg6 = socket(AF_INET6, SOCK_DGRAM, IPPROTO_ICMPV6);
    CHECK(dg6 >= 0, "socket AF_INET6 SOCK_DGRAM IPPROTO_ICMPV6");
    put_be16(req + 4, 0xbeef);
    put_be16(req + 6, 4);
    memcpy(req + 8, "LEXDGRAM6_PING!!", 16);
    CHECK(sendto(dg6, req, sizeof(req), 0, (struct sockaddr *)&dst6, sizeof(dst6)) == (ssize_t)sizeof(req),
          "dg6 sendto ::1");
    struct sockaddr_in6 bound6;
    socklen_t blen6 = sizeof(bound6);
    memset(&bound6, 0, sizeof(bound6));
    CHECK(getsockname(dg6, (struct sockaddr *)&bound6, &blen6) == 0 && ntohs(bound6.sin6_port) != 0,
          "dg6 getsockname assigned ICMPv6 id");
    uint16_t dg6_id = ntohs(bound6.sin6_port);
    flen6 = sizeof(from6);
    n = recvfrom(dg6, rbuf, sizeof(rbuf), 0, (struct sockaddr *)&from6, &flen6);
    CHECK(n == 24 && is_v6_loopback(&from6.sin6_addr) && rbuf[0] == 129 && rbuf[1] == 0 &&
          icmp_be16(rbuf + 4) == dg6_id && icmp_be16(rbuf + 6) == 4 &&
          memcmp(rbuf + 8, "LEXDGRAM6_PING!!", 16) == 0, "dg6 ::1 Echo Reply + kernel ID");
    close(dg6);

    // 4. Non-root child: SOCK_RAW -> EPERM, unprivileged SOCK_DGRAM ICMP/ICMPv6 ping -> OK!
    pid_t pid = fork();
    CHECK(pid >= 0, "fork non-root ping check");
    if (pid == 0) {
        CHECK(setuid(1000) == 0, "child setuid(1000)");
        int r4 = socket(AF_INET, SOCK_RAW, IPPROTO_ICMP);
        CHECK(r4 < 0 && errno == EPERM, "non-root AF_INET SOCK_RAW EPERM");
        int r6 = socket(AF_INET6, SOCK_RAW, IPPROTO_ICMPV6);
        CHECK(r6 < 0 && errno == EPERM, "non-root AF_INET6 SOCK_RAW EPERM");

        int u4 = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP);
        CHECK(u4 >= 0, "non-root SOCK_DGRAM IPPROTO_ICMP");
        req[0] = 8; req[1] = 0; put_be16(req + 6, 9);
        CHECK(sendto(u4, req, sizeof(req), 0, (struct sockaddr *)&dst4, sizeof(dst4)) == (ssize_t)sizeof(req),
              "non-root dg4 sendto");
        CHECK(recvfrom(u4, rbuf, sizeof(rbuf), 0, NULL, NULL) == 24 && rbuf[0] == 0, "non-root dg4 recvfrom");
        close(u4);

        int u6 = socket(AF_INET6, SOCK_DGRAM, IPPROTO_ICMPV6);
        CHECK(u6 >= 0, "non-root SOCK_DGRAM IPPROTO_ICMPV6");
        req[0] = 128; req[1] = 0; put_be16(req + 6, 10);
        CHECK(sendto(u6, req, sizeof(req), 0, (struct sockaddr *)&dst6, sizeof(dst6)) == (ssize_t)sizeof(req),
              "non-root dg6 sendto");
        CHECK(recvfrom(u6, rbuf, sizeof(rbuf), 0, NULL, NULL) == 24 && rbuf[0] == 129, "non-root dg6 recvfrom");
        close(u6);
        _exit(0);
    }
    int st = 0;
    CHECK(waitpid(pid, &st, 0) == pid && WIFEXITED(st) && WEXITSTATUS(st) == 0, "non-root child exit 0");

    printf("[ipv6_test] PASS Test 8: ICMP/ICMPv6 SOCK_RAW (127.0.0.1 + live 10.0.2.2 + ::1) & unprivileged SOCK_DGRAM ping (id4=%u id6=%u, non-root SOCK_RAW=EPERM)\n",
           dg4_id, dg6_id);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    test_native_v6_loopback_and_sockopts();
    test_dual_stack_and_v6only();
    test_udp6_and_dual_stack_udp();
    test_udp_queue();
    test_cross_core_v6_and_epoll();
    test_tcp_info_cubic_and_bufs();
    test_netlink_rtnetlink();
    test_icmp_and_icmpv6_ping();
    printf("GATE IPV6 PASS: AF_INET6 + dual-stack + V6ONLY + UDP6 + 2-vCPU cross-core epoll OK\n");
    return 0;
}
