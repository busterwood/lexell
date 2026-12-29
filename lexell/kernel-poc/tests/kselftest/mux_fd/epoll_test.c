// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for epoll_create(2), epoll_create1(2), epoll_ctl(2),
 * epoll_wait(2), epoll_pwait(2), and epoll_pwait2(2).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_epoll_create
#define SYS_epoll_create 213
#endif
#ifndef SYS_epoll_wait
#define SYS_epoll_wait 232
#endif
#ifndef SYS_epoll_ctl
#define SYS_epoll_ctl 233
#endif
#ifndef SYS_epoll_pwait
#define SYS_epoll_pwait 281
#endif
#ifndef SYS_epoll_create1
#define SYS_epoll_create1 291
#endif
#ifndef SYS_epoll_pwait2
#define SYS_epoll_pwait2 441
#endif

static uint64_t now_ms(void)
{
	struct timespec ts;

	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)(ts.tv_nsec / 1000000L);
}

static volatile sig_atomic_t sig_seen;

static void usr1_handler(int sig)
{
	(void)sig;
	sig_seen++;
}

static int check_epoll_create_neg1(void)
{
	pid_t c = fork();
	int st = -1;

	if (c < 0)
		return -1;
	if (c == 0) {
		errno = 0;
		int r = (int)syscall(SYS_epoll_create, -1);
		_exit((r == -1 && errno == EINVAL) ? 0 : 1);
	}
	while (waitpid(c, &st, 0) < 0 && errno == EINTR)
		;
	return (WIFEXITED(st) && WEXITSTATUS(st) == 0) ? 0 : -1;
}

TEST(epoll_create_and_ctl_errors)
{
	int efd, pfd[2], regfd;
	struct epoll_event ev;
	char tmpl[] = "/tmp/ksft_epoll_reg.XXXXXX";

	/* epoll_create(0) and epoll_create(-1) -> EINVAL (fork guard in case kernel traps on -1) */
	errno = 0;
	EXPECT_EQ((int)syscall(SYS_epoll_create, 0), -1);
	EXPECT_EQ(errno, EINVAL);
	EXPECT_EQ(check_epoll_create_neg1(), 0);

	/* epoll_create(1) clears FD_CLOEXEC */
	efd = (int)syscall(SYS_epoll_create, 1);
	ASSERT_GE(efd, 0);
	EXPECT_EQ(fcntl(efd, F_GETFD), 0);
	close(efd);

	/* epoll_create1 invalid flags -> EINVAL */
	errno = 0;
	EXPECT_EQ((int)syscall(SYS_epoll_create1, 0x1234), -1);
	EXPECT_EQ(errno, EINVAL);

	/* epoll_create1(EPOLL_CLOEXEC) sets FD_CLOEXEC */
	efd = (int)syscall(SYS_epoll_create1, EPOLL_CLOEXEC);
	ASSERT_GE(efd, 0);
	EXPECT_EQ(fcntl(efd, F_GETFD), FD_CLOEXEC);

	ASSERT_EQ(pipe(pfd), 0);
	memset(&ev, 0, sizeof(ev));
	ev.events = EPOLLIN;
	ev.data.u64 = 0x1122334455667788ULL;

	/* Self-add -> EINVAL */
	errno = 0;
	EXPECT_EQ(epoll_ctl(efd, EPOLL_CTL_ADD, efd, &ev), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Regular file -> EPERM */
	regfd = mkstemp(tmpl);
	ASSERT_GE(regfd, 0);
	unlink(tmpl);
	errno = 0;
	EXPECT_EQ(epoll_ctl(efd, EPOLL_CTL_ADD, regfd, &ev), -1);
	EXPECT_EQ(errno, EPERM);
	close(regfd);

	/* Bad fd -> EBADF */
	errno = 0;
	EXPECT_EQ(epoll_ctl(efd, EPOLL_CTL_ADD, -1, &ev), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(epoll_ctl(-1, EPOLL_CTL_ADD, pfd[0], &ev), -1);
	EXPECT_EQ(errno, EBADF);

	/* MOD/DEL before ADD -> ENOENT */
	errno = 0;
	EXPECT_EQ(epoll_ctl(efd, EPOLL_CTL_MOD, pfd[0], &ev), -1);
	EXPECT_EQ(errno, ENOENT);
	errno = 0;
	EXPECT_EQ(epoll_ctl(efd, EPOLL_CTL_DEL, pfd[0], NULL), -1);
	EXPECT_EQ(errno, ENOENT);

	/* ADD, then duplicate ADD -> EEXIST */
	ASSERT_EQ(epoll_ctl(efd, EPOLL_CTL_ADD, pfd[0], &ev), 0);
	errno = 0;
	EXPECT_EQ(epoll_ctl(efd, EPOLL_CTL_ADD, pfd[0], &ev), -1);
	EXPECT_EQ(errno, EEXIST);

	/* MOD updates data.u64 */
	ev.data.u64 = 0xdeadbeefULL;
	ASSERT_EQ(epoll_ctl(efd, EPOLL_CTL_MOD, pfd[0], &ev), 0);
	ASSERT_EQ(write(pfd[1], "x", 1), 1);
	struct epoll_event out;
	EXPECT_EQ(epoll_wait(efd, &out, 1, 0), 1);
	EXPECT_EQ(out.data.u64, 0xdeadbeefULL);
	EXPECT_NE(out.events & EPOLLIN, 0u);

	/* DEL removes fd, second DEL -> ENOENT */
	ASSERT_EQ(epoll_ctl(efd, EPOLL_CTL_DEL, pfd[0], NULL), 0);
	EXPECT_EQ(epoll_wait(efd, &out, 1, 0), 0);
	errno = 0;
	EXPECT_EQ(epoll_ctl(efd, EPOLL_CTL_DEL, pfd[0], NULL), -1);
	EXPECT_EQ(errno, ENOENT);

	/* maxevents <= 0 -> EINVAL */
	errno = 0;
	EXPECT_EQ((int)syscall(SYS_epoll_wait, efd, &out, 0, 0), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ((int)syscall(SYS_epoll_wait, efd, &out, -1, 0), -1);
	EXPECT_EQ(errno, EINVAL);

	close(pfd[0]);
	close(pfd[1]);
	close(efd);
}

TEST(epoll_lt_et_oneshot_and_rdhup)
{
	int efd, pfd[2], sfd[2];
	struct epoll_event ev, out;
	char buf[8];

	efd = epoll_create1(EPOLL_CLOEXEC);
	ASSERT_GE(efd, 0);
	ASSERT_EQ(pipe(pfd), 0);

	/* Level-triggered: fires twice until drained */
	ev.events = EPOLLIN;
	ev.data.fd = pfd[0];
	ASSERT_EQ(epoll_ctl(efd, EPOLL_CTL_ADD, pfd[0], &ev), 0);
	ASSERT_EQ(write(pfd[1], "ab", 2), 2);
	EXPECT_EQ(epoll_wait(efd, &out, 1, 0), 1);
	EXPECT_EQ(epoll_wait(efd, &out, 1, 0), 1);

	/* Switch to EPOLLET: fires once until new write arrives */
	ev.events = EPOLLIN | EPOLLET;
	ASSERT_EQ(epoll_ctl(efd, EPOLL_CTL_MOD, pfd[0], &ev), 0);
	EXPECT_EQ(epoll_wait(efd, &out, 1, 0), 1);
	EXPECT_EQ(epoll_wait(efd, &out, 1, 0), 0);
	ASSERT_EQ(write(pfd[1], "c", 1), 1);
	EXPECT_EQ(epoll_wait(efd, &out, 1, 0), 1);
	ASSERT_EQ(read(pfd[0], buf, sizeof(buf)), 3);

	/* EPOLLONESHOT: fires once, disabled even after new data, until MOD */
	ev.events = EPOLLIN | EPOLLONESHOT;
	ASSERT_EQ(epoll_ctl(efd, EPOLL_CTL_MOD, pfd[0], &ev), 0);
	ASSERT_EQ(write(pfd[1], "d", 1), 1);
	EXPECT_EQ(epoll_wait(efd, &out, 1, 0), 1);
	EXPECT_EQ(epoll_wait(efd, &out, 1, 0), 0);
	ASSERT_EQ(write(pfd[1], "e", 1), 1);
	EXPECT_EQ(epoll_wait(efd, &out, 1, 0), 0);

	/* Rearm with MOD */
	ASSERT_EQ(epoll_ctl(efd, EPOLL_CTL_MOD, pfd[0], &ev), 0);
	EXPECT_EQ(epoll_wait(efd, &out, 1, 0), 1);

	/* EPOLLHUP when write end closes */
	ASSERT_EQ(read(pfd[0], buf, sizeof(buf)), 2);
	close(pfd[1]);
	ev.events = EPOLLIN;
	ASSERT_EQ(epoll_ctl(efd, EPOLL_CTL_MOD, pfd[0], &ev), 0);
	EXPECT_EQ(epoll_wait(efd, &out, 1, 0), 1);
	EXPECT_NE(out.events & EPOLLHUP, 0u);
	ASSERT_EQ(epoll_ctl(efd, EPOLL_CTL_DEL, pfd[0], NULL), 0);
	close(pfd[0]);

	/* EPOLLRDHUP on UNIX socketpair peer shutdown */
	ASSERT_EQ(socketpair(AF_UNIX, SOCK_STREAM, 0, sfd), 0);
	ev.events = EPOLLIN | EPOLLRDHUP;
	ev.data.fd = sfd[0];
	ASSERT_EQ(epoll_ctl(efd, EPOLL_CTL_ADD, sfd[0], &ev), 0);
	ASSERT_EQ(shutdown(sfd[1], SHUT_WR), 0);
	EXPECT_EQ(epoll_wait(efd, &out, 1, 50), 1);
	EXPECT_NE(out.events & EPOLLRDHUP, 0u);

	close(sfd[0]);
	close(sfd[1]);
	close(efd);
}

TEST(epoll_pwait_and_pwait2_timeout_and_sigmask)
{
	int efd, pfd[2];
	struct epoll_event ev, out;
	struct timespec ts;
	sigset_t block, orig, unblocked, cur;
	struct sigaction sa, old_sa;
	pid_t pid;

	efd = epoll_create1(EPOLL_CLOEXEC);
	ASSERT_GE(efd, 0);
	ASSERT_EQ(pipe(pfd), 0);
	ev.events = EPOLLIN;
	ev.data.fd = pfd[0];
	ASSERT_EQ(epoll_ctl(efd, EPOLL_CTL_ADD, pfd[0], &ev), 0);

	/* epoll_wait short timeout */
	uint64_t t0 = now_ms();
	EXPECT_EQ(epoll_wait(efd, &out, 1, 20), 0);
	EXPECT_GE(now_ms() - t0, (uint64_t)10);

	/* epoll_pwait2 nanosecond timeout */
	ts.tv_sec = 0;
	ts.tv_nsec = 20 * 1000 * 1000L;
	t0 = now_ms();
	EXPECT_EQ(syscall(SYS_epoll_pwait2, efd, &out, 1, &ts, NULL, 8), 0);
	EXPECT_GE(now_ms() - t0, (uint64_t)10);

	/* epoll_pwait sigmask atomicity & restoration */
	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = usr1_handler;
	ASSERT_EQ(sigaction(SIGUSR1, &sa, &old_sa), 0);
	sig_seen = 0;

	sigemptyset(&block);
	sigaddset(&block, SIGUSR1);
	ASSERT_EQ(sigprocmask(SIG_BLOCK, &block, &orig), 0);
	unblocked = orig;
	sigdelset(&unblocked, SIGUSR1);

	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		usleep(20000);
		kill(getppid(), SIGUSR1);
		_exit(0);
	}
	errno = 0;
	EXPECT_EQ(epoll_pwait(efd, &out, 1, 2000, &unblocked), -1);
	EXPECT_EQ(errno, EINTR);
	EXPECT_EQ(sig_seen, 1);
	ASSERT_EQ(sigprocmask(SIG_SETMASK, NULL, &cur), 0);
	EXPECT_EQ(sigismember(&cur, SIGUSR1), 1);
	int status = 0;
	while (waitpid(pid, &status, 0) < 0 && errno == EINTR)
		;

	/* epoll_pwait2 sigmask atomicity & restoration */
	sig_seen = 0;
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		usleep(20000);
		kill(getppid(), SIGUSR1);
		_exit(0);
	}
	ts.tv_sec = 2;
	ts.tv_nsec = 0;
	errno = 0;
	EXPECT_EQ(syscall(SYS_epoll_pwait2, efd, &out, 1, &ts, &unblocked, 8), -1);
	EXPECT_EQ(errno, EINTR);
	EXPECT_EQ(sig_seen, 1);
	ASSERT_EQ(sigprocmask(SIG_SETMASK, NULL, &cur), 0);
	EXPECT_EQ(sigismember(&cur, SIGUSR1), 1);
	while (waitpid(pid, &status, 0) < 0 && errno == EINTR)
		;

	/* epoll_pwait2 readiness when data is present */
	ASSERT_EQ(write(pfd[1], "Z", 1), 1);
	ts.tv_sec = 0;
	ts.tv_nsec = 0;
	EXPECT_EQ(syscall(SYS_epoll_pwait2, efd, &out, 1, &ts, &unblocked, 8), 1);
	EXPECT_EQ(out.data.fd, pfd[0]);

	sigprocmask(SIG_SETMASK, &orig, NULL);
	sigaction(SIGUSR1, &old_sa, NULL);
	close(pfd[0]);
	close(pfd[1]);
	close(efd);
}

TEST_HARNESS_MAIN
