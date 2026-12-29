// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for dup(2), dup2(2), dup3(2), pipe(2), pipe2(2),
 * and ioctl(2) (FIONREAD, FIONBIO, TIOCGWINSZ, error cases).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <termios.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_ioctl
#define SYS_ioctl 16
#endif
#ifndef SYS_pipe
#define SYS_pipe 22
#endif
#ifndef SYS_dup
#define SYS_dup 32
#endif
#ifndef SYS_dup2
#define SYS_dup2 33
#endif
#ifndef SYS_dup3
#define SYS_dup3 292
#endif
#ifndef SYS_pipe2
#define SYS_pipe2 293
#endif

static int raw_dup(int oldfd)
{
	return (int)syscall(SYS_dup, oldfd);
}

static int raw_dup2(int oldfd, int newfd)
{
	return (int)syscall(SYS_dup2, oldfd, newfd);
}

static int raw_dup3(int oldfd, int newfd, int flags)
{
	return (int)syscall(SYS_dup3, oldfd, newfd, flags);
}

static int raw_pipe(int pipefd[2])
{
	return (int)syscall(SYS_pipe, pipefd);
}

static int raw_pipe2(int pipefd[2], int flags)
{
	return (int)syscall(SYS_pipe2, pipefd, flags);
}

TEST(dup_semantics_and_errors)
{
	char template[] = "/tmp/ksft_dup.XXXXXX";
	char buf[16];
	int fd, d1, d2, low;

	fd = mkstemp(template);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(write(fd, "abcdef", 6), 6);
	ASSERT_EQ(lseek(fd, 1, SEEK_SET), 1);

	/* FD_CLOEXEC on original fd is NOT inherited by dup() */
	ASSERT_EQ(fcntl(fd, F_SETFD, FD_CLOEXEC), 0);
	EXPECT_EQ(fcntl(fd, F_GETFD), FD_CLOEXEC);

	d1 = raw_dup(fd);
	ASSERT_GE(d1, 0);
	EXPECT_NE(d1, fd);
	EXPECT_EQ(fcntl(d1, F_GETFD), 0);

	/* dup shares file offset and status flags */
	EXPECT_EQ(lseek(d1, 0, SEEK_CUR), 1);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(read(d1, buf, 2), 2);
	EXPECT_STREQ(buf, "bc");
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 3);

	/* dup picks lowest available fd */
	d2 = raw_dup(fd);
	ASSERT_GE(d2, 0);
	close(d1);
	low = raw_dup(fd);
	EXPECT_EQ(low, d1);

	/* EBADF on invalid / closed fd */
	close(low);
	close(d2);
	close(fd);
	unlink(template);
	errno = 0;
	EXPECT_EQ(raw_dup(-1), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_dup(fd), -1);
	EXPECT_EQ(errno, EBADF);
}

TEST(dup2_and_dup3_semantics)
{
	int pfd[2], target, ret;

	ASSERT_EQ(raw_pipe(pfd), 0);
	ASSERT_EQ(fcntl(pfd[0], F_SETFD, FD_CLOEXEC), 0);

	/* Choose an open target fd and verify dup2 atomically replaces it */
	target = raw_dup(pfd[1]);
	ASSERT_GE(target, 0);
	ASSERT_EQ(fcntl(target, F_SETFD, FD_CLOEXEC), 0);

	/* dup2 clears FD_CLOEXEC on target even if source has FD_CLOEXEC */
	ret = raw_dup2(pfd[0], target);
	EXPECT_EQ(ret, target);
	EXPECT_EQ(fcntl(target, F_GETFD), 0);

	/* dup2(fd, fd) is a no-op and preserves FD_CLOEXEC */
	EXPECT_EQ(raw_dup2(pfd[0], pfd[0]), pfd[0]);
	EXPECT_EQ(fcntl(pfd[0], F_GETFD), FD_CLOEXEC);

	/* dup2 error cases */
	errno = 0;
	EXPECT_EQ(raw_dup2(-1, target), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_dup2(pfd[0], -1), -1);
	EXPECT_EQ(errno, EBADF);

	/* dup3(fd, fd, ...) always fails with EINVAL */
	errno = 0;
	EXPECT_EQ(raw_dup3(pfd[0], pfd[0], 0), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_dup3(pfd[0], pfd[0], O_CLOEXEC), -1);
	EXPECT_EQ(errno, EINVAL);

	/* dup3 with O_CLOEXEC sets FD_CLOEXEC */
	ret = raw_dup3(pfd[0], target, O_CLOEXEC);
	EXPECT_EQ(ret, target);
	EXPECT_EQ(fcntl(target, F_GETFD), FD_CLOEXEC);

	/* dup3 with flags=0 clears FD_CLOEXEC even if source has it */
	ret = raw_dup3(pfd[0], target, 0);
	EXPECT_EQ(ret, target);
	EXPECT_EQ(fcntl(target, F_GETFD), 0);

	/* dup3 invalid flags -> EINVAL */
	errno = 0;
	EXPECT_EQ(raw_dup3(pfd[0], target, O_NONBLOCK), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_dup3(pfd[0], target, 0x1), -1);
	EXPECT_EQ(errno, EINVAL);

	/* dup3 invalid fds -> EBADF */
	errno = 0;
	EXPECT_EQ(raw_dup3(-1, target, 0), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_dup3(pfd[0], -1, 0), -1);
	EXPECT_EQ(errno, EBADF);

	close(target);
	close(pfd[0]);
	close(pfd[1]);
}

static volatile sig_atomic_t got_sigpipe;

static void sigpipe_handler(int sig)
{
	(void)sig;
	got_sigpipe = 1;
}

TEST(pipe_and_pipe2_flags_eof_epipe)
{
	int pfd[2];
	char buf[64];
	struct sigaction sa, old_sa;
	ssize_t n;

	/* Basic pipe() */
	ASSERT_EQ(raw_pipe(pfd), 0);
	EXPECT_EQ(fcntl(pfd[0], F_GETFD), 0);
	EXPECT_EQ(fcntl(pfd[1], F_GETFD), 0);
	EXPECT_EQ(fcntl(pfd[0], F_GETFL) & O_NONBLOCK, 0);
	EXPECT_EQ(fcntl(pfd[1], F_GETFL) & O_NONBLOCK, 0);

	ASSERT_EQ(write(pfd[1], "ping", 4), 4);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(read(pfd[0], buf, sizeof(buf)), 4);
	EXPECT_STREQ(buf, "ping");

	/* Closing write end yields EOF (0) */
	close(pfd[1]);
	EXPECT_EQ(read(pfd[0], buf, sizeof(buf)), 0);
	close(pfd[0]);

	/* Closing read end triggers SIGPIPE and EPIPE on write */
	ASSERT_EQ(raw_pipe(pfd), 0);
	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = sigpipe_handler;
	ASSERT_EQ(sigaction(SIGPIPE, &sa, &old_sa), 0);
	got_sigpipe = 0;
	close(pfd[0]);
	errno = 0;
	EXPECT_EQ(write(pfd[1], "x", 1), -1);
	EXPECT_EQ(errno, EPIPE);
	EXPECT_EQ(got_sigpipe, 1);
	sigaction(SIGPIPE, &old_sa, NULL);
	close(pfd[1]);

	/* pipe2 with O_NONBLOCK | O_CLOEXEC */
	ASSERT_EQ(raw_pipe2(pfd, O_NONBLOCK | O_CLOEXEC), 0);
	EXPECT_EQ(fcntl(pfd[0], F_GETFD), FD_CLOEXEC);
	EXPECT_EQ(fcntl(pfd[1], F_GETFD), FD_CLOEXEC);
	EXPECT_NE(fcntl(pfd[0], F_GETFL) & O_NONBLOCK, 0);
	EXPECT_NE(fcntl(pfd[1], F_GETFL) & O_NONBLOCK, 0);

	/* Non-blocking empty read -> EAGAIN */
	errno = 0;
	EXPECT_EQ(read(pfd[0], buf, sizeof(buf)), -1);
	EXPECT_EQ(errno, EAGAIN);

	/* Fill pipe until EAGAIN (bounded loop) */
	char big[4096];
	memset(big, 'A', sizeof(big));
	size_t total = 0;
	int hit_eagain = 0;
	for (int i = 0; i < 1024; i++) {
		n = write(pfd[1], big, sizeof(big));
		if (n < 0) {
			EXPECT_EQ(errno, EAGAIN);
			hit_eagain = 1;
			break;
		}
		total += (size_t)n;
	}
	EXPECT_EQ(hit_eagain, 1);
	EXPECT_GT(total, (size_t)0);
	close(pfd[0]);
	close(pfd[1]);

	/* pipe2 with O_DIRECT packet mode */
	int dpipe_rc = raw_pipe2(pfd, O_DIRECT | O_NONBLOCK);
	EXPECT_EQ(dpipe_rc, 0);
	if (dpipe_rc == 0) {
		ASSERT_EQ(write(pfd[1], "AA", 2), 2);
		ASSERT_EQ(write(pfd[1], "BBB", 3), 3);
		memset(buf, 0, sizeof(buf));
		EXPECT_EQ(read(pfd[0], buf, sizeof(buf)), 2);
		EXPECT_STREQ(buf, "AA");
		memset(buf, 0, sizeof(buf));
		EXPECT_EQ(read(pfd[0], buf, sizeof(buf)), 3);
		EXPECT_STREQ(buf, "BBB");
		close(pfd[0]);
		close(pfd[1]);
	}

	/* pipe2 invalid flags -> EINVAL */
	errno = 0;
	EXPECT_EQ(raw_pipe2(pfd, 0x1), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_pipe2(pfd, O_APPEND), -1);
	EXPECT_EQ(errno, EINVAL);
}

TEST(ioctl_pipe_and_tty_queries)
{
	int pfd[2], avail = -1, nonblock = 1, devnull;
	struct winsize ws;
	char buf[16];

	ASSERT_EQ(raw_pipe(pfd), 0);

	/* FIONREAD on empty pipe */
	EXPECT_EQ(syscall(SYS_ioctl, pfd[0], FIONREAD, &avail), 0);
	EXPECT_EQ(avail, 0);

	/* FIONREAD after writing 11 bytes */
	ASSERT_EQ(write(pfd[1], "hello world", 11), 11);
	avail = -1;
	EXPECT_EQ(syscall(SYS_ioctl, pfd[0], FIONREAD, &avail), 0);
	EXPECT_EQ(avail, 11);

	/* Drain 5 bytes -> 6 remaining */
	ASSERT_EQ(read(pfd[0], buf, 5), 5);
	EXPECT_EQ(syscall(SYS_ioctl, pfd[0], FIONREAD, &avail), 0);
	EXPECT_EQ(avail, 6);

	/* FIONBIO toggles O_NONBLOCK */
	nonblock = 1;
	EXPECT_EQ(syscall(SYS_ioctl, pfd[0], FIONBIO, &nonblock), 0);
	EXPECT_NE(fcntl(pfd[0], F_GETFL) & O_NONBLOCK, 0);
	ASSERT_EQ(read(pfd[0], buf, 6), 6);
	errno = 0;
	EXPECT_EQ(read(pfd[0], buf, 1), -1);
	EXPECT_EQ(errno, EAGAIN);

	nonblock = 0;
	EXPECT_EQ(syscall(SYS_ioctl, pfd[0], FIONBIO, &nonblock), 0);
	EXPECT_EQ(fcntl(pfd[0], F_GETFL) & O_NONBLOCK, 0);

	/* TIOCGWINSZ on pipe / /dev/null -> ENOTTY */
	errno = 0;
	EXPECT_EQ(syscall(SYS_ioctl, pfd[0], TIOCGWINSZ, &ws), -1);
	EXPECT_EQ(errno, ENOTTY);

	devnull = open("/dev/null", O_RDONLY);
	ASSERT_GE(devnull, 0);
	errno = 0;
	EXPECT_EQ(syscall(SYS_ioctl, devnull, TIOCGWINSZ, &ws), -1);
	EXPECT_EQ(errno, ENOTTY);
	close(devnull);

	/* Invalid fd -> EBADF */
	errno = 0;
	EXPECT_EQ(syscall(SYS_ioctl, -1, FIONREAD, &avail), -1);
	EXPECT_EQ(errno, EBADF);

	close(pfd[0]);
	close(pfd[1]);
}

TEST_HARNESS_MAIN
