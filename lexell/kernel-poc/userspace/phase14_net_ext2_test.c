#include <arpa/inet.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/uio.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

static int fail(const char *msg) {
    printf("[phase14_net_ext2 @ core 0] FAIL: %s (errno=%d: %s)\n", msg, errno, strerror(errno));
    fflush(stdout);
    return 1;
}

static int read_host_port(void) {
    int pfd = open("/etc/host_port", O_RDONLY);
    if (pfd >= 0) {
        char buf[32];
        ssize_t n = read(pfd, buf, sizeof(buf) - 1);
        close(pfd);
        if (n > 0) {
            buf[n] = '\0';
            int p = atoi(buf);
            if (p > 0) {
                return p;
            }
        }
    }
    const char *env = getenv("HOST_ECHO_PORT");
    if (env && atoi(env) > 0) {
        return atoi(env);
    }
    return -1;
}

static int test_outbound_tcp(int host_port) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) {
        return fail("outbound socket() failed");
    }

    struct sockaddr_in dst;
    memset(&dst, 0, sizeof(dst));
    dst.sin_family = AF_INET;
    dst.sin_port = htons((uint16_t)host_port);
    if (inet_pton(AF_INET, "10.0.2.2", &dst.sin_addr) != 1) {
        close(fd);
        return fail("inet_pton 10.0.2.2 failed");
    }

    if (connect(fd, (struct sockaddr *)&dst, sizeof(dst)) != 0) {
        close(fd);
        return fail("outbound connect(10.0.2.2) failed");
    }

    struct sockaddr_in local_sa;
    socklen_t local_len = sizeof(local_sa);
    memset(&local_sa, 0, sizeof(local_sa));
    if (getsockname(fd, (struct sockaddr *)&local_sa, &local_len) != 0) {
        close(fd);
        return fail("getsockname() failed");
    }
    if (local_sa.sin_family != AF_INET || local_sa.sin_port == 0 ||
        local_sa.sin_addr.s_addr != htonl(0x0a00020fU)) {
        close(fd);
        return fail("getsockname() unexpected local addr/port");
    }

    struct sockaddr_in peer_sa;
    socklen_t peer_len = sizeof(peer_sa);
    memset(&peer_sa, 0, sizeof(peer_sa));
    if (getpeername(fd, (struct sockaddr *)&peer_sa, &peer_len) != 0) {
        close(fd);
        return fail("getpeername() failed");
    }
    if (peer_sa.sin_family != AF_INET || peer_sa.sin_port != htons((uint16_t)host_port) ||
        peer_sa.sin_addr.s_addr != htonl(0x0a000202U)) {
        close(fd);
        return fail("getpeername() unexpected peer addr/port");
    }

    // Scatter sendmsg with 2 iovecs
    char p1[] = "HELLO_";
    char p2[] = "HOST_TCP";
    struct iovec siov[2];
    siov[0].iov_base = p1;
    siov[0].iov_len = sizeof(p1) - 1;
    siov[1].iov_base = p2;
    siov[1].iov_len = sizeof(p2) - 1;

    struct msghdr smsg;
    memset(&smsg, 0, sizeof(smsg));
    smsg.msg_iov = siov;
    smsg.msg_iovlen = 2;

    ssize_t sent = sendmsg(fd, &smsg, 0);
    if (sent != 14) {
        close(fd);
        return fail("sendmsg() did not send 14 bytes");
    }

    // Gather recvmsg with 2 iovecs for "ECHO:HELLO_HOST_TCP" (19 bytes)
    char r1[5];
    char r2[32];
    memset(r1, 0, sizeof(r1));
    memset(r2, 0, sizeof(r2));
    struct iovec riov[2];
    riov[0].iov_base = r1;
    riov[0].iov_len = 5;
    riov[1].iov_base = r2;
    riov[1].iov_len = sizeof(r2) - 1;

    struct msghdr rmsg;
    memset(&rmsg, 0, sizeof(rmsg));
    rmsg.msg_iov = riov;
    rmsg.msg_iovlen = 2;

    ssize_t recvd = recvmsg(fd, &rmsg, 0);
    if (recvd != 19) {
        printf("[phase14_net_ext2 @ core 0] recvmsg got=%zd (r1=%.5s r2=%s)\n", recvd, r1, r2);
        close(fd);
        return fail("recvmsg() unexpected length");
    }
    if (memcmp(r1, "ECHO:", 5) != 0 || memcmp(r2, "HELLO_HOST_TCP", 14) != 0) {
        close(fd);
        return fail("recvmsg() echo payload mismatch");
    }

    close(fd);
    printf("[phase14_net_ext2 @ core 0] PASS: outbound TCP connect(10.0.2.2:%d) + getsockname/getpeername + sendmsg/recvmsg\n", host_port);
    fflush(stdout);
    return 0;
}

static int test_loopback_tcp(void) {
    int lfd = socket(AF_INET, SOCK_STREAM, 0);
    if (lfd < 0) {
        return fail("loopback listen socket() failed");
    }
    int one = 1;
    setsockopt(lfd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons(9090);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);

    if (bind(lfd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        close(lfd);
        return fail("loopback bind(127.0.0.1:9090) failed");
    }
    if (listen(lfd, 4) != 0) {
        close(lfd);
        return fail("loopback listen() failed");
    }

    pid_t pid = fork();
    if (pid < 0) {
        close(lfd);
        return fail("fork() for loopback TCP failed");
    }
    if (pid == 0) {
        close(lfd);
        int cfd = socket(AF_INET, SOCK_STREAM, 0);
        if (cfd < 0) _exit(10);
        if (connect(cfd, (struct sockaddr *)&addr, sizeof(addr)) != 0) _exit(11);
        if (write(cfd, "LOOPBACK_TCP_OK", 15) != 15) _exit(12);
        char reply[16];
        memset(reply, 0, sizeof(reply));
        ssize_t rn = read(cfd, reply, 9);
        if (rn != 9 || memcmp(reply, "PONG_LOOP", 9) != 0) _exit(13);
        close(cfd);
        _exit(0);
    }

    struct sockaddr_in cli_sa;
    socklen_t cli_len = sizeof(cli_sa);
    memset(&cli_sa, 0, sizeof(cli_sa));
    int afd = accept(lfd, (struct sockaddr *)&cli_sa, &cli_len);
    if (afd < 0) {
        close(lfd);
        return fail("loopback accept() failed");
    }
    if (cli_sa.sin_family != AF_INET || cli_sa.sin_addr.s_addr != htonl(INADDR_LOOPBACK)) {
        close(afd);
        close(lfd);
        return fail("loopback accept() peer addr mismatch");
    }

    char buf[32];
    memset(buf, 0, sizeof(buf));
    ssize_t n = read(afd, buf, sizeof(buf) - 1);
    if (n != 15 || memcmp(buf, "LOOPBACK_TCP_OK", 15) != 0) {
        close(afd);
        close(lfd);
        return fail("loopback server read mismatch");
    }
    if (write(afd, "PONG_LOOP", 9) != 9) {
        close(afd);
        close(lfd);
        return fail("loopback server write mismatch");
    }
    close(afd);
    close(lfd);

    int st = 0;
    if (waitpid(pid, &st, 0) != pid || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        return fail("loopback TCP child exited with error");
    }

    printf("[phase14_net_ext2 @ core 0] PASS: 127.0.0.1:9090 loopback TCP client <-> server\n");
    fflush(stdout);
    return 0;
}

static int test_udp_loopback(void) {
    int rfd = socket(AF_INET, SOCK_DGRAM, 0);
    int sfd = socket(AF_INET, SOCK_DGRAM, 0);
    if (rfd < 0 || sfd < 0) {
        if (rfd >= 0) close(rfd);
        if (sfd >= 0) close(sfd);
        return fail("UDP socket(SOCK_DGRAM) failed");
    }

    struct sockaddr_in dst;
    memset(&dst, 0, sizeof(dst));
    dst.sin_family = AF_INET;
    dst.sin_port = htons(9091);
    dst.sin_addr.s_addr = htonl(INADDR_LOOPBACK);

    if (bind(rfd, (struct sockaddr *)&dst, sizeof(dst)) != 0) {
        close(rfd);
        close(sfd);
        return fail("UDP bind(127.0.0.1:9091) failed");
    }

    const char *msg = "UDP_DGRAM_OK";
    ssize_t sn = sendto(sfd, msg, strlen(msg), 0, (struct sockaddr *)&dst, sizeof(dst));
    if (sn != (ssize_t)strlen(msg)) {
        close(rfd);
        close(sfd);
        return fail("UDP sendto() failed");
    }

    char buf[64];
    memset(buf, 0, sizeof(buf));
    struct sockaddr_in src;
    socklen_t slen = sizeof(src);
    memset(&src, 0, sizeof(src));
    ssize_t rn = recvfrom(rfd, buf, sizeof(buf) - 1, 0, (struct sockaddr *)&src, &slen);
    if (rn != (ssize_t)strlen(msg) || memcmp(buf, msg, strlen(msg)) != 0) {
        close(rfd);
        close(sfd);
        return fail("UDP recvfrom() payload mismatch");
    }
    if (src.sin_family != AF_INET || src.sin_addr.s_addr != htonl(INADDR_LOOPBACK) || src.sin_port == 0) {
        close(rfd);
        close(sfd);
        return fail("UDP recvfrom() sender sockaddr mismatch");
    }

    close(rfd);
    close(sfd);
    printf("[phase14_net_ext2 @ core 0] PASS: UDP SOCK_DGRAM loopback sendto/recvfrom (src_port=%u)\n",
           (unsigned)ntohs(src.sin_port));
    fflush(stdout);
    return 0;
}

static int test_unix_socketpair(void) {
    int sv[2] = {-1, -1};
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, sv) != 0) {
        return fail("socketpair(AF_UNIX, SOCK_STREAM) failed");
    }

    pid_t pid = fork();
    if (pid < 0) {
        close(sv[0]);
        close(sv[1]);
        return fail("fork() for AF_UNIX failed");
    }
    if (pid == 0) {
        close(sv[0]);
        int ep = epoll_create1(0);
        if (ep < 0) _exit(20);
        struct epoll_event ev;
        ev.events = EPOLLIN;
        ev.data.u64 = 0x1111;
        if (epoll_ctl(ep, EPOLL_CTL_ADD, sv[1], &ev) != 0) _exit(21);
        struct epoll_event out[2];
        int ne = epoll_wait(ep, out, 2, 2000);
        if (ne != 1 || out[0].data.u64 != 0x1111 || (out[0].events & EPOLLIN) == 0) _exit(22);
        char buf[16];
        memset(buf, 0, sizeof(buf));
        if (read(sv[1], buf, 9) != 9 || memcmp(buf, "UNIX_PING", 9) != 0) _exit(23);
        if (write(sv[1], "UNIX_PONG", 9) != 9) _exit(24);
        close(ep);
        close(sv[1]);
        _exit(0);
    }

    close(sv[1]);
    if (write(sv[0], "UNIX_PING", 9) != 9) {
        close(sv[0]);
        return fail("parent write(AF_UNIX) failed");
    }

    int ep = epoll_create1(0);
    if (ep < 0) {
        close(sv[0]);
        return fail("parent epoll_create1 failed");
    }
    struct epoll_event ev;
    ev.events = EPOLLIN;
    ev.data.u64 = 0x2222;
    if (epoll_ctl(ep, EPOLL_CTL_ADD, sv[0], &ev) != 0) {
        close(ep);
        close(sv[0]);
        return fail("parent epoll_ctl failed");
    }
    struct epoll_event out[2];
    int ne = epoll_wait(ep, out, 2, 2000);
    if (ne != 1 || out[0].data.u64 != 0x2222 || (out[0].events & EPOLLIN) == 0) {
        close(ep);
        close(sv[0]);
        return fail("parent epoll_wait(AF_UNIX) failed");
    }

    char rbuf[16];
    memset(rbuf, 0, sizeof(rbuf));
    if (read(sv[0], rbuf, 9) != 9 || memcmp(rbuf, "UNIX_PONG", 9) != 0) {
        close(ep);
        close(sv[0]);
        return fail("parent read(AF_UNIX) mismatch");
    }
    close(ep);
    close(sv[0]);

    int st = 0;
    if (waitpid(pid, &st, 0) != pid || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        return fail("AF_UNIX child exited with error");
    }

    printf("[phase14_net_ext2 @ core 0] PASS: AF_UNIX socketpair + epoll_wait bidirectional IPC\n");
    fflush(stdout);
    return 0;
}

static int test_ext2_subdirs(void) {
    if (mkdir("/mnt/work", 0755) != 0) {
        return fail("mkdir(/mnt/work) failed");
    }
    if (mkdir("/mnt/work/sub", 0755) != 0) {
        return fail("mkdir(/mnt/work/sub) failed");
    }

    const char *text = "nested ext2 persistence ok\n";
    int fd = open("/mnt/work/sub/hello.txt", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (fd < 0) {
        return fail("open(/mnt/work/sub/hello.txt) for write failed");
    }
    ssize_t wn = write(fd, text, strlen(text));
    if (wn != (ssize_t)strlen(text)) {
        close(fd);
        return fail("write(/mnt/work/sub/hello.txt) failed");
    }
    if (fdatasync(fd) != 0) {
        close(fd);
        return fail("fdatasync(/mnt/work/sub/hello.txt) failed");
    }
    close(fd);

    fd = open("/mnt/work/sub/hello.txt", O_RDONLY);
    if (fd < 0) {
        return fail("re-open(/mnt/work/sub/hello.txt) failed");
    }
    char rbuf[64];
    memset(rbuf, 0, sizeof(rbuf));
    ssize_t rn = read(fd, rbuf, sizeof(rbuf) - 1);
    close(fd);
    if (rn != (ssize_t)strlen(text) || memcmp(rbuf, text, strlen(text)) != 0) {
        return fail("re-read(/mnt/work/sub/hello.txt) mismatch");
    }

    if (mkdir("/mnt/work/tmp_empty", 0755) != 0) {
        return fail("mkdir(/mnt/work/tmp_empty) failed");
    }
    if (rmdir("/mnt/work/tmp_empty") != 0) {
        return fail("rmdir(/mnt/work/tmp_empty) failed");
    }

    errno = 0;
    if (rmdir("/mnt/work") != -1 || errno != ENOTEMPTY) {
        return fail("rmdir(/mnt/work) expected -1/ENOTEMPTY");
    }

    DIR *d = opendir("/mnt/work/sub");
    if (!d) {
        return fail("opendir(/mnt/work/sub) failed");
    }
    int saw_hello = 0;
    struct dirent *de;
    while ((de = readdir(d)) != NULL) {
        if (strcmp(de->d_name, "hello.txt") == 0) {
            saw_hello = 1;
        }
    }
    closedir(d);
    if (!saw_hello) {
        return fail("readdir(/mnt/work/sub) did not see hello.txt");
    }

    printf("[phase14_net_ext2 @ core 0] PASS: persistent ext2 subdirs (mkdir/rmdir/ENOTEMPTY/nested file/readdir)\n");
    fflush(stdout);
    return 0;
}

static int test_unix_on_ext2(void) {
    const char *spath = "/mnt/pg.sock";
    unlink(spath);

    int lfd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (lfd < 0) return fail("socket(AF_UNIX) for /mnt/pg.sock failed");

    struct sockaddr_un sa;
    memset(&sa, 0, sizeof(sa));
    sa.sun_family = AF_UNIX;
    strcpy(sa.sun_path, spath);
    if (bind(lfd, (struct sockaddr *)&sa, sizeof(sa)) != 0) {
        close(lfd);
        return fail("bind(/mnt/pg.sock) failed");
    }

    struct stat st;
    if (stat(spath, &st) != 0 || !S_ISSOCK(st.st_mode)) {
        close(lfd);
        unlink(spath);
        return fail("stat(/mnt/pg.sock) did not report S_IFSOCK");
    }

    DIR *d = opendir("/mnt");
    if (!d) { close(lfd); unlink(spath); return fail("opendir(/mnt) failed"); }
    int saw_sock = 0;
    struct dirent *de;
    while ((de = readdir(d)) != NULL) {
        if (strcmp(de->d_name, "pg.sock") == 0 && de->d_type == DT_SOCK) {
            saw_sock = 1;
        }
    }
    closedir(d);
    if (!saw_sock) {
        close(lfd);
        unlink(spath);
        return fail("readdir(/mnt) did not see pg.sock with DT_SOCK");
    }

    if (listen(lfd, 4) != 0) {
        close(lfd);
        unlink(spath);
        return fail("listen(/mnt/pg.sock) failed");
    }

    pid_t pid = fork();
    if (pid < 0) { close(lfd); unlink(spath); return fail("fork() for /mnt/pg.sock failed"); }
    if (pid == 0) {
        close(lfd);
        int cfd = socket(AF_UNIX, SOCK_STREAM, 0);
        if (cfd < 0) _exit(30);
        if (connect(cfd, (struct sockaddr *)&sa, sizeof(sa)) != 0) _exit(31);
        if (write(cfd, "EXT2_PING", 9) != 9) _exit(32);
        char buf[16];
        memset(buf, 0, sizeof(buf));
        if (read(cfd, buf, 9) != 9 || memcmp(buf, "EXT2_PONG", 9) != 0) _exit(33);
        close(cfd);
        _exit(0);
    }

    int afd = accept(lfd, NULL, NULL);
    if (afd < 0) { close(lfd); unlink(spath); return fail("accept(/mnt/pg.sock) failed"); }
    char rbuf[16];
    memset(rbuf, 0, sizeof(rbuf));
    if (read(afd, rbuf, 9) != 9 || memcmp(rbuf, "EXT2_PING", 9) != 0) {
        close(afd); close(lfd); unlink(spath);
        return fail("server read(/mnt/pg.sock) mismatch");
    }
    if (write(afd, "EXT2_PONG", 9) != 9) {
        close(afd); close(lfd); unlink(spath);
        return fail("server write(/mnt/pg.sock) failed");
    }
    close(afd);
    close(lfd);

    int cstat = 0;
    if (waitpid(pid, &cstat, 0) != pid || !WIFEXITED(cstat) || WEXITSTATUS(cstat) != 0) {
        unlink(spath);
        return fail("client child for /mnt/pg.sock failed");
    }
    if (unlink(spath) != 0) {
        return fail("unlink(/mnt/pg.sock) failed");
    }
    if (stat(spath, &st) == 0 || errno != ENOENT) {
        return fail("stat(/mnt/pg.sock) after unlink expected ENOENT");
    }

    printf("[phase14_net_ext2 @ core 0] PASS: AF_UNIX S_IFSOCK on persistent ext2 (/mnt/pg.sock bind/stat/DT_SOCK/connect/accept/unlink)\n");
    fflush(stdout);
    return 0;
}

int main(void) {
    int host_port = read_host_port();
    if (host_port <= 0) {
        return fail("missing /etc/host_port or HOST_ECHO_PORT");
    }
    if (test_outbound_tcp(host_port) != 0) return 1;
    if (test_loopback_tcp() != 0) return 1;
    if (test_udp_loopback() != 0) return 1;
    if (test_unix_socketpair() != 0) return 1;
    if (test_ext2_subdirs() != 0) return 1;
    if (test_unix_on_ext2() != 0) return 1;

    printf("PHASE14_GATE16_PASS\n");
    fflush(stdout);
    return 0;
}
