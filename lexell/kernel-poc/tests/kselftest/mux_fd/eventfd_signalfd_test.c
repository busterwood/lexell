// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for eventfd(2), eventfd2(2), signalfd(2), and signalfd4(2).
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
#include <sys/signalfd.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_signalfd
#define SYS_signalfd 282
#endif
#ifndef SYS_eventfd
#define SYS_eventfd 284
#endif
#ifndef SYS_signalfd4
#define SYS_signalfd4 289
#endif
#ifndef SYS_eventfd2
#define SYS_eventfd2 290
#endif

TEST(eventfd_and_eventfd2_semantics)
{
	int efd;
	uint64_t val;
	uint32_t small = 1;
	struct pollfd pfd;

	/* Legacy eventfd(initval=5, flags=0) */
	efd = (int)syscall(SYS_eventfd, 5, 0);
	ASSERT_GE(efd, 0);
	EXPECT_EQ(fcntl(efd, F_GETFD), 0);
	EXPECT_EQ(read(efd, &val, sizeof(val)), (ssize_t)sizeof(val));
	EXPECT_EQ(val, 5ULL);
	close(efd);

	/* eventfd2 flags, invalid flags, and 4-byte EINVAL */
	errno = 0;
	EXPECT_EQ((int)syscall(SYS_eventfd2, 0, 0x8000), -1);
	EXPECT_EQ(errno, EINVAL);

	efd = (int)syscall(SYS_eventfd2, 0, EFD_NONBLOCK | EFD_CLOEXEC);
	ASSERT_GE(efd, 0);
	EXPECT_EQ(fcntl(efd, F_GETFD), FD_CLOEXEC);
	EXPECT_NE(fcntl(efd, F_GETFL) & O_NONBLOCK, 0);

	/* Counter is 0 -> EAGAIN on read, POLLOUT on poll */
	errno = 0;
	EXPECT_EQ(read(efd, &val, sizeof(val)), -1);
	EXPECT_EQ(errno, EAGAIN);

	pfd.fd = efd;
	pfd.events = POLLIN | POLLOUT;
	EXPECT_EQ(poll(&pfd, 1, 0), 1);
	EXPECT_EQ(pfd.revents, POLLOUT);

	/* < 8 byte read/write -> EINVAL */
	errno = 0;
	EXPECT_EQ(write(efd, &small, sizeof(small)), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Writing UINT64_MAX -> EINVAL */
	val = UINT64_MAX;
	errno = 0;
	EXPECT_EQ(write(efd, &val, sizeof(val)), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Saturation at UINT64_MAX - 1 */
	val = UINT64_MAX - 2ULL;
	ASSERT_EQ(write(efd, &val, sizeof(val)), (ssize_t)sizeof(val));
	val = 1;
	ASSERT_EQ(write(efd, &val, sizeof(val)), (ssize_t)sizeof(val));

	/* Now counter == UINT64_MAX - 1 -> write(1) fails EAGAIN, poll has POLLIN only */
	pfd.events = POLLIN | POLLOUT;
	EXPECT_EQ(poll(&pfd, 1, 0), 1);
	EXPECT_EQ(pfd.revents, POLLIN);

	val = 1;
	errno = 0;
	EXPECT_EQ(write(efd, &val, sizeof(val)), -1);
	EXPECT_EQ(errno, EAGAIN);

	/* Drain and check semaphore mode */
	EXPECT_EQ(read(efd, &val, sizeof(val)), (ssize_t)sizeof(val));
	EXPECT_EQ(val, UINT64_MAX - 1ULL);
	close(efd);

	efd = (int)syscall(SYS_eventfd2, 3, EFD_SEMAPHORE | EFD_NONBLOCK);
	ASSERT_GE(efd, 0);
	for (int i = 0; i < 3; i++) {
		val = 0;
		EXPECT_EQ(read(efd, &val, sizeof(val)), (ssize_t)sizeof(val));
		EXPECT_EQ(val, 1ULL);
	}
	errno = 0;
	EXPECT_EQ(read(efd, &val, sizeof(val)), -1);
	EXPECT_EQ(errno, EAGAIN);
	close(efd);
}

TEST(signalfd_and_signalfd4_semantics)
{
	sigset_t mask, mask2, orig;
	struct signalfd_siginfo si;
	struct pollfd pfd;
	int sfd, sfd2;

	sigemptyset(&mask);
	sigaddset(&mask, SIGUSR1);
	ASSERT_EQ(sigprocmask(SIG_BLOCK, &mask, &orig), 0);

	/* Invalid flags in signalfd4 -> EINVAL */
	errno = 0;
	EXPECT_EQ((int)syscall(SYS_signalfd4, -1, &mask, 8, 0x1), -1);
	EXPECT_EQ(errno, EINVAL);

	/* signalfd(-1, ...) clears FD_CLOEXEC */
	sfd2 = (int)syscall(SYS_signalfd, -1, &mask, 8);
	ASSERT_GE(sfd2, 0);
	EXPECT_EQ(fcntl(sfd2, F_GETFD), 0);
	close(sfd2);

	/* signalfd4 with SFD_NONBLOCK | SFD_CLOEXEC */
	sfd = signalfd(-1, &mask, SFD_NONBLOCK | SFD_CLOEXEC);
	ASSERT_GE(sfd, 0);
	EXPECT_EQ(fcntl(sfd, F_GETFD), FD_CLOEXEC);
	EXPECT_NE(fcntl(sfd, F_GETFL) & O_NONBLOCK, 0);

	/* Initially empty -> EAGAIN, poll=0 */
	errno = 0;
	EXPECT_EQ(read(sfd, &si, sizeof(si)), -1);
	EXPECT_EQ(errno, EAGAIN);
	pfd.fd = sfd;
	pfd.events = POLLIN;
	EXPECT_EQ(poll(&pfd, 1, 0), 0);

	/* Send SIGUSR1 and verify poll + signalfd_siginfo */
	ASSERT_EQ(kill(getpid(), SIGUSR1), 0);
	EXPECT_EQ(poll(&pfd, 1, 0), 1);
	EXPECT_NE(pfd.revents & POLLIN, 0);

	/* Short read buffer -> EINVAL */
	char tiny[16];
	errno = 0;
	EXPECT_EQ(read(sfd, tiny, sizeof(tiny)), -1);
	EXPECT_EQ(errno, EINVAL);

	memset(&si, 0, sizeof(si));
	ASSERT_EQ(read(sfd, &si, sizeof(si)), (ssize_t)sizeof(si));
	EXPECT_EQ(si.ssi_signo, (uint32_t)SIGUSR1);
	EXPECT_EQ(si.ssi_pid, (uint32_t)getpid());

	/* Consumed -> EAGAIN */
	errno = 0;
	EXPECT_EQ(read(sfd, &si, sizeof(si)), -1);
	EXPECT_EQ(errno, EAGAIN);

	/* Update mask on existing sfd to SIGUSR2 */
	sigemptyset(&mask2);
	sigaddset(&mask2, SIGUSR2);
	ASSERT_EQ(sigprocmask(SIG_BLOCK, &mask2, NULL), 0);
	EXPECT_EQ(signalfd(sfd, &mask2, SFD_NONBLOCK | SFD_CLOEXEC), sfd);

	ASSERT_EQ(kill(getpid(), SIGUSR1), 0);
	EXPECT_EQ(poll(&pfd, 1, 0), 0);

	ASSERT_EQ(kill(getpid(), SIGUSR2), 0);
	EXPECT_EQ(poll(&pfd, 1, 0), 1);
	memset(&si, 0, sizeof(si));
	ASSERT_EQ(read(sfd, &si, sizeof(si)), (ssize_t)sizeof(si));
	EXPECT_EQ(si.ssi_signo, (uint32_t)SIGUSR2);

	/* Drain pending SIGUSR1 before restoring mask */
	struct timespec z = { 0, 0 };
	sigtimedwait(&mask, NULL, &z);
	sigprocmask(SIG_SETMASK, &orig, NULL);
	close(sfd);
}

TEST_HARNESS_MAIN
