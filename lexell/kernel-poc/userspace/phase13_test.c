#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <ucontext.h>
#include <unistd.h>

static volatile sig_atomic_t g_usr1_count = 0;
static volatile sig_atomic_t g_usr1_signo = 0;
static volatile sig_atomic_t g_usr1_uc_ok = 0;
static volatile sig_atomic_t g_usr2_count = 0;
static volatile sig_atomic_t g_alrm_count = 0;
static volatile sig_atomic_t g_chld_count = 0;
static volatile pid_t g_chld_reaped_pid = 0;
static volatile int g_chld_reaped_status = -1;

static void sigusr1_handler(int sig, siginfo_t *si, void *uctx) {
    (void)sig;
    g_usr1_count++;
    if (si != NULL) {
        g_usr1_signo = si->si_signo;
    }
    if (uctx != NULL) {
        ucontext_t *uc = (ucontext_t *)uctx;
        if (uc->uc_mcontext.gregs[REG_RSP] != 0 && uc->uc_mcontext.gregs[REG_RIP] != 0) {
            g_usr1_uc_ok = 1;
        }
    }
}

static void sigusr2_handler(int sig) {
    (void)sig;
    g_usr2_count++;
}

static void sigalrm_handler(int sig) {
    (void)sig;
    g_alrm_count++;
}

static void sigchld_handler(int sig) {
    (void)sig;
    g_chld_count++;
    int st = 0;
    pid_t pid = waitpid(-1, &st, WNOHANG);
    if (pid > 0) {
        g_chld_reaped_pid = pid;
        if (WIFEXITED(st)) {
            g_chld_reaped_status = WEXITSTATUS(st);
        }
    }
}

static void sleep_ms(int ms) {
    struct timespec ts;
    ts.tv_sec = ms / 1000;
    ts.tv_nsec = (long)(ms % 1000) * 1000000L;
    nanosleep(&ts, NULL);
}

static int fail(const char *msg) {
    fprintf(stderr, "[phase13 @ core 0] FAIL: %s (errno=%d: %s)\n", msg, errno, strerror(errno));
    fflush(stderr);
    return 1;
}

static int test_nonblock_poll_select(void) {
    int pfd[2];
    if (pipe2(pfd, O_NONBLOCK | O_CLOEXEC) != 0) {
        return fail("pipe2(O_NONBLOCK) failed");
    }

    int fl = fcntl(pfd[0], F_GETFL, 0);
    if (fl < 0 || (fl & O_NONBLOCK) == 0) {
        return fail("fcntl F_GETFL missing O_NONBLOCK");
    }

    char buf[64];
    errno = 0;
    ssize_t r = read(pfd[0], buf, sizeof(buf));
    if (r != -1 || errno != EAGAIN) {
        return fail("nonblock read on empty pipe did not return EAGAIN");
    }

    struct pollfd p;
    p.fd = pfd[0];
    p.events = POLLIN;
    p.revents = 0x1234;
    int pr = poll(&p, 1, 15);
    if (pr != 0 || p.revents != 0) {
        return fail("poll timeout(15ms) expected 0");
    }

    pid_t pid = fork();
    if (pid < 0) {
        return fail("fork for poll failed");
    }
    if (pid == 0) {
        close(pfd[0]);
        sleep_ms(20);
        const char *msg = "PIPE_POLL_OK";
        if (write(pfd[1], msg, strlen(msg)) != (ssize_t)strlen(msg)) {
            _exit(2);
        }
        close(pfd[1]);
        _exit(0);
    }

    close(pfd[1]);
    p.fd = pfd[0];
    p.events = POLLIN;
    p.revents = 0;
    pr = poll(&p, 1, 2000);
    if (pr != 1 || (p.revents & POLLIN) == 0) {
        return fail("poll wake on child pipe write failed");
    }

    memset(buf, 0, sizeof(buf));
    r = read(pfd[0], buf, sizeof(buf));
    if (r != 12 || memcmp(buf, "PIPE_POLL_OK", 12) != 0) {
        return fail("pipe read after poll wake mismatch");
    }
    close(pfd[0]);

    int st = 0;
    if (waitpid(pid, &st, 0) != pid || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        return fail("waitpid after poll child failed");
    }

    /* Now test select() */
    int sp[2];
    if (pipe2(sp, O_NONBLOCK) != 0) {
        return fail("pipe2 for select failed");
    }
    fd_set rfds;
    FD_ZERO(&rfds);
    FD_SET(sp[0], &rfds);
    struct timeval tv;
    tv.tv_sec = 0;
    tv.tv_usec = 10000;
    int sr = select(sp[0] + 1, &rfds, NULL, NULL, &tv);
    if (sr != 0 || FD_ISSET(sp[0], &rfds)) {
        return fail("select timeout expected 0");
    }

    pid_t spid = fork();
    if (spid < 0) {
        return fail("fork for select failed");
    }
    if (spid == 0) {
        close(sp[0]);
        sleep_ms(20);
        const char *smsg = "SELECT_OK";
        if (write(sp[1], smsg, 9) != 9) {
            _exit(2);
        }
        close(sp[1]);
        _exit(0);
    }
    close(sp[1]);
    FD_ZERO(&rfds);
    FD_SET(sp[0], &rfds);
    tv.tv_sec = 2;
    tv.tv_usec = 0;
    sr = select(sp[0] + 1, &rfds, NULL, NULL, &tv);
    if (sr != 1 || !FD_ISSET(sp[0], &rfds)) {
        return fail("select wake on child pipe write failed");
    }
    memset(buf, 0, sizeof(buf));
    if (read(sp[0], buf, sizeof(buf)) != 9 || memcmp(buf, "SELECT_OK", 9) != 0) {
        return fail("select pipe read mismatch");
    }
    close(sp[0]);
    if (waitpid(spid, &st, 0) != spid || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        return fail("waitpid after select child failed");
    }

    printf("[phase13 @ core 0] PASS: O_NONBLOCK pipe + poll + select\n");
    fflush(stdout);
    return 0;
}

static int test_eventfd_and_epoll(void) {
    int pfd[2];
    if (pipe2(pfd, O_NONBLOCK | O_CLOEXEC) != 0) {
        return fail("pipe2 for epoll failed");
    }
    int efd = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
    if (efd < 0) {
        return fail("eventfd2 failed");
    }

    uint64_t ev_val = 0;
    errno = 0;
    if (read(efd, &ev_val, sizeof(ev_val)) != -1 || errno != EAGAIN) {
        return fail("nonblock read on empty eventfd expected EAGAIN");
    }

    int epfd = epoll_create1(EPOLL_CLOEXEC);
    if (epfd < 0) {
        return fail("epoll_create1 failed");
    }

    const uint64_t pipe_cookie = 0x1122334455667788ULL;
    const uint64_t efd_cookie  = 0xdeadbeefcafebabeULL;

    struct epoll_event ev;
    memset(&ev, 0, sizeof(ev));
    ev.events = EPOLLIN;
    ev.data.u64 = pipe_cookie;
    if (epoll_ctl(epfd, EPOLL_CTL_ADD, pfd[0], &ev) != 0) {
        return fail("epoll_ctl ADD pipe failed");
    }

    memset(&ev, 0, sizeof(ev));
    ev.events = EPOLLIN;
    ev.data.u64 = efd_cookie;
    if (epoll_ctl(epfd, EPOLL_CTL_ADD, efd, &ev) != 0) {
        return fail("epoll_ctl ADD eventfd failed");
    }

    struct epoll_event out[4];
    int n = epoll_wait(epfd, out, 4, 10);
    if (n != 0) {
        return fail("epoll_wait empty expected 0");
    }

    uint64_t add_v = 5;
    if (write(efd, &add_v, sizeof(add_v)) != 8) {
        return fail("eventfd write failed");
    }
    if (write(pfd[1], "EPOLL_PIPE", 10) != 10) {
        return fail("pipe write for epoll failed");
    }

    memset(out, 0, sizeof(out));
    n = epoll_wait(epfd, out, 4, 1000);
    if (n != 2) {
        return fail("epoll_wait expected 2 events");
    }

    int saw_pipe = 0;
    int saw_efd = 0;
    for (int i = 0; i < n; i++) {
        if ((out[i].events & EPOLLIN) == 0) {
            return fail("epoll_wait missing EPOLLIN");
        }
        if (out[i].data.u64 == pipe_cookie) {
            saw_pipe = 1;
        } else if (out[i].data.u64 == efd_cookie) {
            saw_efd = 1;
        } else {
            return fail("epoll_wait unexpected 64-bit data cookie");
        }
    }
    if (!saw_pipe || !saw_efd) {
        return fail("epoll_wait did not return both pipe and eventfd cookies");
    }

    if (read(efd, &ev_val, sizeof(ev_val)) != 8 || ev_val != 5) {
        return fail("eventfd read value mismatch");
    }
    char pbuf[16];
    memset(pbuf, 0, sizeof(pbuf));
    if (read(pfd[0], pbuf, sizeof(pbuf)) != 10 || memcmp(pbuf, "EPOLL_PIPE", 10) != 0) {
        return fail("pipe read after epoll mismatch");
    }

    if (epoll_ctl(epfd, EPOLL_CTL_DEL, efd, NULL) != 0) {
        return fail("epoll_ctl DEL eventfd failed");
    }
    if (epoll_ctl(epfd, EPOLL_CTL_DEL, pfd[0], NULL) != 0) {
        return fail("epoll_ctl DEL pipe failed");
    }

    close(epfd);
    close(efd);
    close(pfd[0]);
    close(pfd[1]);

    printf("[phase13 @ core 0] PASS: eventfd2 + epoll_create1/ctl/wait (12-byte packed events + u64 cookies)\n");
    fflush(stdout);
    return 0;
}

static int test_epoll_tcp_server(void) {
    int listen_fd = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (listen_fd < 0) {
        return fail("socket(SOCK_NONBLOCK) failed");
    }

    int one = 1;
    setsockopt(listen_fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    addr.sin_port = htons(8081);

    if (bind(listen_fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        return fail("bind(8081) failed");
    }
    if (listen(listen_fd, 8) != 0) {
        return fail("listen(8081) failed");
    }

    /* Non-blocking accept must return EAGAIN before client connects */
    errno = 0;
    if (accept(listen_fd, NULL, NULL) != -1 || errno != EAGAIN) {
        return fail("nonblock accept expected EAGAIN");
    }

    int epfd = epoll_create1(EPOLL_CLOEXEC);
    if (epfd < 0) {
        return fail("epoll_create1 for TCP failed");
    }

    const uint64_t LISTEN_COOKIE = 0xaaaa000000000001ULL;
    const uint64_t CLIENT_COOKIE = 0xbbbb000000000002ULL;

    struct epoll_event ev;
    memset(&ev, 0, sizeof(ev));
    ev.events = EPOLLIN;
    ev.data.u64 = LISTEN_COOKIE;
    if (epoll_ctl(epfd, EPOLL_CTL_ADD, listen_fd, &ev) != 0) {
        return fail("epoll_ctl ADD listen_fd failed");
    }

    printf("[phase13 @ core 0] epoll TCP server listening on 0.0.0.0:8081\n");
    fflush(stdout);

    int client_fd = -1;
    int served = 0;
    while (!served) {
        struct epoll_event events[8];
        int n = epoll_wait(epfd, events, 8, 10000);
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            return fail("epoll_wait TCP failed");
        }
        if (n == 0) {
            return fail("epoll_wait TCP timed out waiting for host client");
        }
        for (int i = 0; i < n; i++) {
            if (events[i].data.u64 == LISTEN_COOKIE) {
                struct sockaddr_in cli_addr;
                socklen_t cli_len = sizeof(cli_addr);
                client_fd = accept4(listen_fd, (struct sockaddr *)&cli_addr, &cli_len, SOCK_NONBLOCK | SOCK_CLOEXEC);
                if (client_fd < 0) {
                    return fail("accept4 failed after epoll_wait");
                }
                struct epoll_event cev;
                memset(&cev, 0, sizeof(cev));
                cev.events = EPOLLIN;
                cev.data.u64 = CLIENT_COOKIE;
                if (epoll_ctl(epfd, EPOLL_CTL_ADD, client_fd, &cev) != 0) {
                    return fail("epoll_ctl ADD client_fd failed");
                }
            } else if (events[i].data.u64 == CLIENT_COOKIE && client_fd >= 0) {
                char req[1024];
                memset(req, 0, sizeof(req));
                ssize_t rn = recv(client_fd, req, sizeof(req) - 1, 0);
                if (rn <= 0) {
                    return fail("recv on client_fd after epoll_wait failed");
                }
                if (strstr(req, "GET /epoll") == NULL) {
                    return fail("expected GET /epoll request");
                }
                /* Verify non-blocking recv with empty rx buffer returns EAGAIN */
                char tmp[16];
                errno = 0;
                if (recv(client_fd, tmp, sizeof(tmp), 0) != -1 || errno != EAGAIN) {
                    return fail("nonblock recv on empty socket expected EAGAIN");
                }
                const char *resp =
                    "HTTP/1.1 200 OK\r\n"
                    "Content-Type: text/plain\r\n"
                    "Content-Length: 13\r\n"
                    "Connection: close\r\n"
                    "\r\n"
                    "EPOLL_NET_OK\n";
                size_t rlen = strlen(resp);
                if (send(client_fd, resp, rlen, 0) != (ssize_t)rlen) {
                    return fail("send HTTP response failed");
                }
                epoll_ctl(epfd, EPOLL_CTL_DEL, client_fd, NULL);
                close(client_fd);
                client_fd = -1;
                served = 1;
                break;
            }
        }
    }

    close(listen_fd);
    close(epfd);
    printf("[phase13 @ core 0] PASS: live virtio-net epoll_wait TCP server served GET /epoll\n");
    fflush(stdout);
    return 0;
}

static int test_signals(void) {
    /* 4a: SA_SIGINFO + SIGUSR1 + rt_sigreturn preservation */
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_sigaction = sigusr1_handler;
    sa.sa_flags = SA_SIGINFO;
    sigemptyset(&sa.sa_mask);
    if (sigaction(SIGUSR1, &sa, NULL) != 0) {
        return fail("sigaction(SIGUSR1) failed");
    }

    register uint64_t r_guard1 asm("r12") = 0x123456789abcdef0ULL;
    register uint64_t r_guard2 asm("r13") = 0x0fedcba987654321ULL;
    uint64_t local_guard = 0xcafebabe11223344ULL;

    if (kill(getpid(), SIGUSR1) != 0) {
        return fail("kill(SIGUSR1) failed");
    }
    if (g_usr1_count != 1 || g_usr1_signo != SIGUSR1 || g_usr1_uc_ok != 1) {
        return fail("SIGUSR1 SA_SIGINFO handler check failed");
    }
    if (r_guard1 != 0x123456789abcdef0ULL || r_guard2 != 0x0fedcba987654321ULL ||
        local_guard != 0xcafebabe11223344ULL) {
        return fail("rt_sigreturn corrupted caller registers or locals");
    }

    /* 4b: sigprocmask SIG_BLOCK / SIG_UNBLOCK with SIGUSR2 */
    struct sigaction sa2;
    memset(&sa2, 0, sizeof(sa2));
    sa2.sa_handler = sigusr2_handler;
    sigemptyset(&sa2.sa_mask);
    if (sigaction(SIGUSR2, &sa2, NULL) != 0) {
        return fail("sigaction(SIGUSR2) failed");
    }

    sigset_t set, oldset;
    sigemptyset(&set);
    sigaddset(&set, SIGUSR2);
    if (sigprocmask(SIG_BLOCK, &set, &oldset) != 0) {
        return fail("sigprocmask(SIG_BLOCK) failed");
    }
    if (kill(getpid(), SIGUSR2) != 0) {
        return fail("kill(SIGUSR2) while blocked failed");
    }
    if (g_usr2_count != 0) {
        return fail("SIGUSR2 fired while masked");
    }
    if (sigprocmask(SIG_UNBLOCK, &set, NULL) != 0) {
        return fail("sigprocmask(SIG_UNBLOCK) failed");
    }
    if (g_usr2_count != 1) {
        return fail("SIGUSR2 did not fire immediately on SIG_UNBLOCK");
    }

    /* 4c: setitimer(ITIMER_REAL, 20ms) -> SIGALRM interrupts poll(NULL, 0, 5000) with EINTR */
    struct sigaction sa_alrm;
    memset(&sa_alrm, 0, sizeof(sa_alrm));
    sa_alrm.sa_handler = sigalrm_handler;
    sigemptyset(&sa_alrm.sa_mask);
    if (sigaction(SIGALRM, &sa_alrm, NULL) != 0) {
        return fail("sigaction(SIGALRM) failed");
    }

    struct itimerval itv;
    memset(&itv, 0, sizeof(itv));
    itv.it_value.tv_sec = 0;
    itv.it_value.tv_usec = 20000;
    if (setitimer(ITIMER_REAL, &itv, NULL) != 0) {
        return fail("setitimer(ITIMER_REAL) failed");
    }

    errno = 0;
    int pr = poll(NULL, 0, 5000);
    if (pr != -1 || errno != EINTR || g_alrm_count != 1) {
        return fail("setitimer SIGALRM did not interrupt poll with EINTR");
    }

    /* 4d: SIGCHLD + waitpid(-1, &st, WNOHANG) */
    struct sigaction sa_chld;
    memset(&sa_chld, 0, sizeof(sa_chld));
    sa_chld.sa_handler = sigchld_handler;
    sigemptyset(&sa_chld.sa_mask);
    if (sigaction(SIGCHLD, &sa_chld, NULL) != 0) {
        return fail("sigaction(SIGCHLD) failed");
    }

    pid_t cpid = fork();
    if (cpid < 0) {
        return fail("fork for SIGCHLD failed");
    }
    if (cpid == 0) {
        sleep_ms(15);
        _exit(42);
    }

    /* Wait for SIGCHLD to arrive and reap child */
    for (int i = 0; i < 20 && g_chld_reaped_pid == 0; i++) {
        poll(NULL, 0, 20);
    }
    if (g_chld_count < 1 || g_chld_reaped_pid != cpid || g_chld_reaped_status != 42) {
        return fail("SIGCHLD handler + waitpid(WNOHANG) failed");
    }

    /* 4e: SIGPIPE with SIG_IGN on broken pipe returns -1 / EPIPE without killing process */
    struct sigaction sa_pipe;
    memset(&sa_pipe, 0, sizeof(sa_pipe));
    sa_pipe.sa_handler = SIG_IGN;
    sigemptyset(&sa_pipe.sa_mask);
    if (sigaction(SIGPIPE, &sa_pipe, NULL) != 0) {
        return fail("sigaction(SIGPIPE, SIG_IGN) failed");
    }
    int bp[2];
    if (pipe(bp) != 0) {
        return fail("pipe for SIGPIPE failed");
    }
    close(bp[0]);
    errno = 0;
    ssize_t wr = write(bp[1], "X", 1);
    if (wr != -1 || errno != EPIPE) {
        return fail("broken pipe write with SIG_IGN expected -1/EPIPE");
    }
    close(bp[1]);

    printf("[phase13 @ core 0] PASS: Ring-3 signals (SA_SIGINFO, rt_sigreturn, sigprocmask, setitimer/SIGALRM, SIGCHLD, SIGPIPE)\n");
    fflush(stdout);
    return 0;
}

int main(void) {
    if (test_nonblock_poll_select() != 0) {
        return 1;
    }
    if (test_eventfd_and_epoll() != 0) {
        return 1;
    }
    if (test_epoll_tcp_server() != 0) {
        return 1;
    }
    if (test_signals() != 0) {
        return 1;
    }
    printf("PHASE13_GATE14_PASS\n");
    fflush(stdout);
    return 0;
}
