// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for timerfd_create(2), timerfd_settime(2), and
 * timerfd_gettime(2).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/syscall.h>
#include <sys/timerfd.h>
#include <time.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_timerfd_create
#define SYS_timerfd_create 283
#endif
#ifndef SYS_timerfd_settime
#define SYS_timerfd_settime 286
#endif
#ifndef SYS_timerfd_gettime
#define SYS_timerfd_gettime 287
#endif

static void sleep_ms(int ms)
{
	struct timespec ts = {
		.tv_sec = ms / 1000,
		.tv_nsec = (long)(ms % 1000) * 1000000L,
	};
	while (nanosleep(&ts, &ts) == -1 && errno == EINTR)
		;
}

TEST(timerfd_flags_and_errors)
{
	int tfd, pfd[2];
	struct itimerspec its, cur;

	/* Invalid clockid / flags -> EINVAL */
	errno = 0;
	EXPECT_EQ(syscall(SYS_timerfd_create, -1, 0), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_timerfd_create, CLOCK_THREAD_CPUTIME_ID, 0), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_timerfd_create, CLOCK_MONOTONIC, 0x1234), -1);
	EXPECT_EQ(errno, EINVAL);

	/* TFD_CLOEXEC and TFD_NONBLOCK */
	tfd = (int)syscall(SYS_timerfd_create, CLOCK_MONOTONIC, TFD_CLOEXEC | TFD_NONBLOCK);
	ASSERT_GE(tfd, 0);
	EXPECT_EQ(fcntl(tfd, F_GETFD) & FD_CLOEXEC, FD_CLOEXEC);
	EXPECT_EQ(fcntl(tfd, F_GETFL) & O_NONBLOCK, O_NONBLOCK);

	/* Non-blocking read before arming -> EAGAIN */
	uint64_t exp = 0;
	errno = 0;
	EXPECT_EQ(read(tfd, &exp, sizeof(exp)), -1);
	EXPECT_EQ(errno, EAGAIN);

	/* Invalid settime flags / timespec -> EINVAL */
	memset(&its, 0, sizeof(its));
	its.it_value.tv_nsec = 1000000000L;
	errno = 0;
	EXPECT_EQ(syscall(SYS_timerfd_settime, tfd, 0, &its, NULL), -1);
	EXPECT_EQ(errno, EINVAL);

	its.it_value.tv_nsec = 0;
	its.it_value.tv_sec = -1;
	errno = 0;
	EXPECT_EQ(syscall(SYS_timerfd_settime, tfd, 0, &its, NULL), -1);
	EXPECT_EQ(errno, EINVAL);

	its.it_value.tv_sec = 0;
	its.it_value.tv_nsec = 10000000L;
	errno = 0;
	EXPECT_EQ(syscall(SYS_timerfd_settime, tfd, 0x1234, &its, NULL), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Small read buffer (< 8 bytes) -> EINVAL */
	uint32_t small = 0;
	errno = 0;
	EXPECT_EQ(read(tfd, &small, sizeof(small)), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Bad fd / non-timerfd fd */
	errno = 0;
	EXPECT_EQ(syscall(SYS_timerfd_gettime, -1, &cur), -1);
	EXPECT_EQ(errno, EBADF);
	ASSERT_EQ(pipe(pfd), 0);
	errno = 0;
	EXPECT_EQ(syscall(SYS_timerfd_gettime, pfd[0], &cur), -1);
	EXPECT_EQ(errno, EINVAL);
	close(pfd[0]);
	close(pfd[1]);
	close(tfd);
}

TEST(timerfd_periodic_poll_epoll_and_disarm)
{
	int tfd, epfd;
	struct itimerspec its, old, cur;
	struct pollfd pfd;
	struct epoll_event ev, out;
	uint64_t exp = 0;

	tfd = (int)syscall(SYS_timerfd_create, CLOCK_MONOTONIC, TFD_NONBLOCK | TFD_CLOEXEC);
	ASSERT_GE(tfd, 0);

	pfd.fd = tfd;
	pfd.events = POLLIN;
	EXPECT_EQ(poll(&pfd, 1, 0), 0);

	epfd = epoll_create1(EPOLL_CLOEXEC);
	ASSERT_GE(epfd, 0);
	memset(&ev, 0, sizeof(ev));
	ev.events = EPOLLIN;
	ev.data.fd = tfd;
	ASSERT_EQ(epoll_ctl(epfd, EPOLL_CTL_ADD, tfd, &ev), 0);
	EXPECT_EQ(epoll_wait(epfd, &out, 1, 0), 0);

	/* Arm periodic 20ms initial + 20ms interval */
	its.it_value.tv_sec = 0;
	its.it_value.tv_nsec = 20000000L;
	its.it_interval.tv_sec = 0;
	its.it_interval.tv_nsec = 20000000L;
	memset(&old, 0xff, sizeof(old));
	ASSERT_EQ(syscall(SYS_timerfd_settime, tfd, 0, &its, &old), 0);
	EXPECT_EQ(old.it_value.tv_sec, 0);
	EXPECT_EQ(old.it_value.tv_nsec, 0);

	/* timerfd_gettime reports armed remaining + interval */
	memset(&cur, 0, sizeof(cur));
	ASSERT_EQ(syscall(SYS_timerfd_gettime, tfd, &cur), 0);
	EXPECT_EQ(cur.it_interval.tv_nsec, 20000000L);
	EXPECT_TRUE(cur.it_value.tv_sec > 0 || cur.it_value.tv_nsec > 0);

	/* Sleep ~85ms so >=3 expirations accumulate */
	sleep_ms(85);
	EXPECT_EQ(poll(&pfd, 1, 0), 1);
	EXPECT_TRUE((pfd.revents & POLLIN) != 0);
	EXPECT_EQ(epoll_wait(epfd, &out, 1, 0), 1);
	EXPECT_EQ(out.data.fd, tfd);

	ASSERT_EQ(read(tfd, &exp, sizeof(exp)), (ssize_t)sizeof(exp));
	EXPECT_GE(exp, 3ULL);

	/* Reading clears readiness until next interval */
	errno = 0;
	EXPECT_EQ(read(tfd, &exp, sizeof(exp)), -1);
	EXPECT_EQ(errno, EAGAIN);
	EXPECT_EQ(poll(&pfd, 1, 0), 0);

	/* Wait for next periodic tick via epoll_wait */
	EXPECT_EQ(epoll_wait(epfd, &out, 1, 200), 1);
	exp = 0;
	ASSERT_EQ(read(tfd, &exp, sizeof(exp)), (ssize_t)sizeof(exp));
	EXPECT_GE(exp, 1ULL);

	/* Disarm -> returns old_value, clears gettime, no more readiness */
	memset(&its, 0, sizeof(its));
	memset(&old, 0, sizeof(old));
	ASSERT_EQ(syscall(SYS_timerfd_settime, tfd, 0, &its, &old), 0);
	EXPECT_EQ(old.it_interval.tv_nsec, 20000000L);
	ASSERT_EQ(syscall(SYS_timerfd_gettime, tfd, &cur), 0);
	EXPECT_EQ(cur.it_value.tv_sec, 0);
	EXPECT_EQ(cur.it_value.tv_nsec, 0);
	EXPECT_EQ(cur.it_interval.tv_sec, 0);
	EXPECT_EQ(cur.it_interval.tv_nsec, 0);

	sleep_ms(40);
	EXPECT_EQ(poll(&pfd, 1, 0), 0);

	close(epfd);
	close(tfd);
}

TEST(timerfd_abstime_future_and_past)
{
	int tfd;
	struct timespec now;
	struct itimerspec its;
	struct pollfd pfd;
	uint64_t exp = 0;

	/* Future TFD_TIMER_ABSTIME on CLOCK_MONOTONIC */
	tfd = (int)syscall(SYS_timerfd_create, CLOCK_MONOTONIC, TFD_NONBLOCK);
	ASSERT_GE(tfd, 0);
	ASSERT_EQ(clock_gettime(CLOCK_MONOTONIC, &now), 0);
	memset(&its, 0, sizeof(its));
	its.it_value.tv_sec = now.tv_sec + (now.tv_nsec + 30000000L) / 1000000000L;
	its.it_value.tv_nsec = (now.tv_nsec + 30000000L) % 1000000000L;
	ASSERT_EQ(syscall(SYS_timerfd_settime, tfd, TFD_TIMER_ABSTIME, &its, NULL), 0);

	pfd.fd = tfd;
	pfd.events = POLLIN;
	EXPECT_EQ(poll(&pfd, 1, 500), 1);
	ASSERT_EQ(read(tfd, &exp, sizeof(exp)), (ssize_t)sizeof(exp));
	EXPECT_EQ(exp, 1ULL);
	close(tfd);

	/* Past TFD_TIMER_ABSTIME on CLOCK_REALTIME -> expires immediately */
	tfd = (int)syscall(SYS_timerfd_create, CLOCK_REALTIME, TFD_NONBLOCK);
	ASSERT_GE(tfd, 0);
	ASSERT_EQ(clock_gettime(CLOCK_REALTIME, &now), 0);
	memset(&its, 0, sizeof(its));
	its.it_value.tv_sec = (now.tv_sec > 1) ? (now.tv_sec - 1) : 0;
	ASSERT_EQ(syscall(SYS_timerfd_settime, tfd, TFD_TIMER_ABSTIME, &its, NULL), 0);

	pfd.fd = tfd;
	pfd.events = POLLIN;
	EXPECT_EQ(poll(&pfd, 1, 0), 1);
	exp = 0;
	ASSERT_EQ(read(tfd, &exp, sizeof(exp)), (ssize_t)sizeof(exp));
	EXPECT_EQ(exp, 1ULL);
	close(tfd);
}

TEST_HARNESS_MAIN
