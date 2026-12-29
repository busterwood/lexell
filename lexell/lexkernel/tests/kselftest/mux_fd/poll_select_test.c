// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for poll(2), ppoll(2), select(2), and pselect6(2).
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
#include <sys/eventfd.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_poll
#define SYS_poll 7
#endif
#ifndef SYS_select
#define SYS_select 23
#endif
#ifndef SYS_pselect6
#define SYS_pselect6 270
#endif
#ifndef SYS_ppoll
#define SYS_ppoll 271
#endif

static uint64_t now_ms(void)
{
	struct timespec ts;

	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)(ts.tv_nsec / 1000000L);
}

static volatile sig_atomic_t sig_count;

static void usr1_handler(int sig)
{
	(void)sig;
	sig_count++;
}

TEST(poll_readiness_hup_err_nval_and_timeout)
{
	int pfd[2], sfd[2], efd;
	struct pollfd fds[4];
	char buf[8];
	uint64_t t0, elapsed;

	ASSERT_EQ(pipe(pfd), 0);
	ASSERT_EQ(socketpair(AF_UNIX, SOCK_STREAM, 0, sfd), 0);
	efd = eventfd(0, EFD_NONBLOCK);
	ASSERT_GE(efd, 0);

	/* Initially: pipe & socket & eventfd writable, none readable */
	memset(fds, 0, sizeof(fds));
	fds[0].fd = pfd[0];
	fds[0].events = POLLIN;
	fds[1].fd = pfd[1];
	fds[1].events = POLLOUT;
	fds[2].fd = efd;
	fds[2].events = POLLIN | POLLOUT;
	fds[3].fd = -5; /* negative fd must be ignored */
	fds[3].events = POLLIN | POLLOUT;
	fds[3].revents = 0x7fff;

	EXPECT_EQ(poll(fds, 4, 0), 2);
	EXPECT_EQ(fds[0].revents, 0);
	EXPECT_NE(fds[1].revents & POLLOUT, 0);
	EXPECT_EQ(fds[2].revents & POLLIN, 0);
	EXPECT_NE(fds[2].revents & POLLOUT, 0);
	EXPECT_EQ(fds[3].revents, 0);

	/* Write to pipe & socketpair -> POLLIN ready */
	ASSERT_EQ(write(pfd[1], "ab", 2), 2);
	ASSERT_EQ(write(sfd[1], "cd", 2), 2);
	fds[0].fd = pfd[0];
	fds[0].events = POLLIN;
	fds[1].fd = sfd[0];
	fds[1].events = POLLIN;
	EXPECT_EQ(poll(fds, 2, 0), 2);
	EXPECT_NE(fds[0].revents & POLLIN, 0);
	EXPECT_NE(fds[1].revents & POLLIN, 0);

	/* Drain pipe and close write end -> POLLHUP */
	ASSERT_EQ(read(pfd[0], buf, sizeof(buf)), 2);
	close(pfd[1]);
	fds[0].fd = pfd[0];
	fds[0].events = POLLIN;
	EXPECT_EQ(poll(fds, 1, 0), 1);
	EXPECT_NE(fds[0].revents & POLLHUP, 0);
	close(pfd[0]);

	/* Pipe with read end closed -> write end reports POLLERR */
	ASSERT_EQ(pipe(pfd), 0);
	close(pfd[0]);
	fds[0].fd = pfd[1];
	fds[0].events = POLLOUT;
	EXPECT_EQ(poll(fds, 1, 0), 1);
	EXPECT_NE(fds[0].revents & POLLERR, 0);
	close(pfd[1]);

	/* Invalid fd -> POLLNVAL */
	int badfd = dup(sfd[0]);
	ASSERT_GE(badfd, 0);
	close(badfd);
	fds[0].fd = badfd;
	fds[0].events = POLLIN;
	EXPECT_EQ(poll(fds, 1, 0), 1);
	EXPECT_EQ(fds[0].revents, POLLNVAL);

	/* Short timeout expiry (~25ms) */
	fds[0].fd = sfd[1];
	fds[0].events = POLLIN;
	t0 = now_ms();
	EXPECT_EQ(poll(fds, 1, 25), 0);
	elapsed = now_ms() - t0;
	EXPECT_GE(elapsed, (uint64_t)10);

	close(efd);
	close(sfd[0]);
	close(sfd[1]);
}

TEST(ppoll_timeout_sigmask_and_eintr)
{
	int pfd[2];
	struct pollfd fds[1];
	struct timespec ts;
	sigset_t block, orig, unblocked;
	struct sigaction sa, old_sa;
	pid_t pid;

	ASSERT_EQ(pipe(pfd), 0);

	/* Timeout expiry */
	fds[0].fd = pfd[0];
	fds[0].events = POLLIN;
	ts.tv_sec = 0;
	ts.tv_nsec = 20 * 1000 * 1000L;
	uint64_t t0 = now_ms();
	EXPECT_EQ(ppoll(fds, 1, &ts, NULL), 0);
	EXPECT_GE(now_ms() - t0, (uint64_t)10);

	/* Atomic sigmask unmasking during ppoll and restoration afterwards */
	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = usr1_handler;
	ASSERT_EQ(sigaction(SIGUSR1, &sa, &old_sa), 0);
	sig_count = 0;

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

	ts.tv_sec = 2;
	ts.tv_nsec = 0;
	errno = 0;
	EXPECT_EQ(ppoll(fds, 1, &ts, &unblocked), -1);
	EXPECT_EQ(errno, EINTR);
	EXPECT_EQ(sig_count, 1);

	/* Verify SIGUSR1 is still blocked in caller's signal mask */
	sigset_t cur;
	ASSERT_EQ(sigprocmask(SIG_SETMASK, NULL, &cur), 0);
	EXPECT_EQ(sigismember(&cur, SIGUSR1), 1);

	int status = 0;
	while (waitpid(pid, &status, 0) < 0 && errno == EINTR)
		;
	sigprocmask(SIG_SETMASK, &orig, NULL);
	sigaction(SIGUSR1, &old_sa, NULL);
	close(pfd[0]);
	close(pfd[1]);
}

TEST(select_readiness_nfds_timeout_and_errors)
{
	int pfd[2], sfd[2];
	fd_set rfds, wfds;
	struct timeval tv;

	ASSERT_EQ(pipe(pfd), 0);
	ASSERT_EQ(socketpair(AF_UNIX, SOCK_STREAM, 0, sfd), 0);

	/* nfds boundary: pfd[1] ignored when nfds == pfd[1] */
	FD_ZERO(&rfds);
	FD_ZERO(&wfds);
	FD_SET(pfd[0], &rfds);
	FD_SET(pfd[1], &wfds);
	tv.tv_sec = 0;
	tv.tv_usec = 0;
	EXPECT_EQ(select(pfd[1], &rfds, &wfds, NULL, &tv), 0);
	EXPECT_EQ(FD_ISSET(pfd[1], &wfds), 0);

	/* With nfds == pfd[1] + 1, pfd[1] is writable */
	FD_ZERO(&rfds);
	FD_ZERO(&wfds);
	FD_SET(pfd[0], &rfds);
	FD_SET(pfd[1], &wfds);
	tv.tv_sec = 0;
	tv.tv_usec = 0;
	EXPECT_EQ(select(pfd[1] + 1, &rfds, &wfds, NULL, &tv), 1);
	EXPECT_EQ(FD_ISSET(pfd[0], &rfds), 0);
	EXPECT_NE(FD_ISSET(pfd[1], &wfds), 0);

	/* Write data -> readable */
	ASSERT_EQ(write(pfd[1], "z", 1), 1);
	ASSERT_EQ(write(sfd[1], "q", 1), 1);
	int maxfd = pfd[0] > sfd[0] ? pfd[0] : sfd[0];
	FD_ZERO(&rfds);
	FD_SET(pfd[0], &rfds);
	FD_SET(sfd[0], &rfds);
	tv.tv_sec = 0;
	tv.tv_usec = 0;
	EXPECT_EQ(select(maxfd + 1, &rfds, NULL, NULL, &tv), 2);
	EXPECT_NE(FD_ISSET(pfd[0], &rfds), 0);
	EXPECT_NE(FD_ISSET(sfd[0], &rfds), 0);

	/* Short timeout expiry */
	FD_ZERO(&rfds);
	FD_SET(sfd[1], &rfds);
	tv.tv_sec = 0;
	tv.tv_usec = 20000;
	uint64_t t0 = now_ms();
	EXPECT_EQ(select(sfd[1] + 1, &rfds, NULL, NULL, &tv), 0);
	EXPECT_GE(now_ms() - t0, (uint64_t)10);

	/* Negative nfds -> EINVAL */
	errno = 0;
	EXPECT_EQ(select(-1, NULL, NULL, NULL, &tv), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Closed fd in fd_set -> EBADF */
	int badfd = dup(pfd[0]);
	ASSERT_GE(badfd, 0);
	close(badfd);
	FD_ZERO(&rfds);
	FD_SET(badfd, &rfds);
	tv.tv_sec = 0;
	tv.tv_usec = 0;
	errno = 0;
	EXPECT_EQ(select(badfd + 1, &rfds, NULL, NULL, &tv), -1);
	EXPECT_EQ(errno, EBADF);

	close(pfd[0]);
	close(pfd[1]);
	close(sfd[0]);
	close(sfd[1]);
}

TEST(pselect6_raw_and_sigmask_restore)
{
	int pfd[2];
	fd_set rfds;
	struct timespec ts;
	sigset_t block, orig, unblocked, cur;
	struct sigaction sa, old_sa;
	struct {
		const sigset_t *ss;
		size_t ss_len;
	} sigarg;
	pid_t pid;

	ASSERT_EQ(pipe(pfd), 0);

	/* Raw SYS_pselect6 updates ts to remaining time (0) on timeout, while libc pselect() preserves ts */
	FD_ZERO(&rfds);
	FD_SET(pfd[0], &rfds);
	ts.tv_sec = 0;
	ts.tv_nsec = 20 * 1000 * 1000L;
	uint64_t t0 = now_ms();
	EXPECT_EQ(pselect(pfd[0] + 1, &rfds, NULL, NULL, &ts, NULL), 0);
	EXPECT_GE(now_ms() - t0, (uint64_t)10);
	EXPECT_EQ(ts.tv_sec, 0);
	EXPECT_EQ(ts.tv_nsec, 20 * 1000 * 1000L);

	FD_ZERO(&rfds);
	FD_SET(pfd[0], &rfds);
	sigarg.ss = NULL;
	sigarg.ss_len = 8;
	t0 = now_ms();
	EXPECT_EQ(syscall(SYS_pselect6, pfd[0] + 1, &rfds, NULL, NULL, &ts, &sigarg), 0);
	EXPECT_GE(now_ms() - t0, (uint64_t)10);
	EXPECT_EQ(ts.tv_sec, 0);
	EXPECT_EQ(ts.tv_nsec, 0);

	/* Atomic sigmask unmasking + EINTR + mask restore via SYS_pselect6 */
	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = usr1_handler;
	ASSERT_EQ(sigaction(SIGUSR1, &sa, &old_sa), 0);
	sig_count = 0;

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

	FD_ZERO(&rfds);
	FD_SET(pfd[0], &rfds);
	ts.tv_sec = 2;
	ts.tv_nsec = 0;
	sigarg.ss = &unblocked;
	sigarg.ss_len = 8;
	errno = 0;
	EXPECT_EQ(syscall(SYS_pselect6, pfd[0] + 1, &rfds, NULL, NULL, &ts, &sigarg), -1);
	EXPECT_EQ(errno, EINTR);
	EXPECT_EQ(sig_count, 1);

	ASSERT_EQ(sigprocmask(SIG_SETMASK, NULL, &cur), 0);
	EXPECT_EQ(sigismember(&cur, SIGUSR1), 1);

	int status = 0;
	while (waitpid(pid, &status, 0) < 0 && errno == EINTR)
		;
	sigprocmask(SIG_SETMASK, &orig, NULL);
	sigaction(SIGUSR1, &old_sa, NULL);
	close(pfd[0]);
	close(pfd[1]);
}

TEST_HARNESS_MAIN
