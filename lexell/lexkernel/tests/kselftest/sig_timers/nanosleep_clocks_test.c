// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for nanosleep(2), clock_nanosleep(2), time(2),
 * and gettimeofday(2).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_nanosleep
#define SYS_nanosleep 35
#endif
#ifndef SYS_gettimeofday
#define SYS_gettimeofday 96
#endif
#ifndef SYS_time
#define SYS_time 201
#endif
#ifndef SYS_clock_nanosleep
#define SYS_clock_nanosleep 230
#endif

static volatile sig_atomic_t g_alrm_hits;

static void on_alrm(int sig)
{
	(void)sig;
	g_alrm_hits++;
}

static int64_t ts_diff_ns(const struct timespec *a, const struct timespec *b)
{
	return ((int64_t)b->tv_sec - (int64_t)a->tv_sec) * 1000000000LL +
	       ((int64_t)b->tv_nsec - (int64_t)a->tv_nsec);
}

static struct timespec ts_add_ns(struct timespec ts, int64_t ns)
{
	ts.tv_nsec += ns;
	while (ts.tv_nsec >= 1000000000L) {
		ts.tv_nsec -= 1000000000L;
		ts.tv_sec++;
	}
	return ts;
}

static int run_realtime_abstime_with_watchdog(void)
{
	pid_t pid = fork();
	if (pid < 0)
		return -1;
	if (pid == 0) {
		struct timespec t0, t1, target;

		if (clock_gettime(CLOCK_REALTIME, &t0) != 0)
			_exit(2);
		target = ts_add_ns(t0, 25000000LL);
		if (syscall(SYS_clock_nanosleep, CLOCK_REALTIME, TIMER_ABSTIME, &target, NULL) != 0)
			_exit(3);
		if (clock_gettime(CLOCK_REALTIME, &t1) != 0)
			_exit(4);
		if (ts_diff_ns(&target, &t1) < 0LL)
			_exit(5);
		_exit(0);
	}
	for (int i = 0; i < 40; i++) {
		int st = 0;
		pid_t w = waitpid(pid, &st, WNOHANG);
		if (w == pid)
			return (WIFEXITED(st) && WEXITSTATUS(st) == 0) ? 0 : -1;
		struct timespec slp = { 0, 10000000L };
		nanosleep(&slp, NULL);
	}
	kill(pid, SIGKILL);
	waitpid(pid, NULL, 0);
	return -1;
}

TEST(nanosleep_and_clock_nanosleep_basic_and_errors)
{
	struct timespec t0, t1, req, rem, target;

	/* Invalid timespec -> EINVAL */
	struct timespec bad1 = { -1, 0 };
	struct timespec bad2 = { 0, -1 };
	struct timespec bad3 = { 0, 1000000000L };

	errno = 0;
	EXPECT_EQ(syscall(SYS_nanosleep, &bad1, NULL), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_nanosleep, &bad2, NULL), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_nanosleep, &bad3, NULL), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_nanosleep, NULL, NULL), -1);
	EXPECT_EQ(errno, EFAULT);

	errno = 0;
	EXPECT_EQ(syscall(SYS_clock_nanosleep, CLOCK_MONOTONIC, 0, &bad1, NULL), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_clock_nanosleep, CLOCK_MONOTONIC, 0, &bad3, NULL), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_clock_nanosleep, CLOCK_MONOTONIC, 0, NULL, NULL), -1);
	EXPECT_EQ(errno, EFAULT);

	/* Invalid clockid -> EINVAL or EOPNOTSUPP */
	req.tv_sec = 0;
	req.tv_nsec = 1000000L;
	errno = 0;
	EXPECT_EQ(syscall(SYS_clock_nanosleep, (clockid_t)-1, 0, &req, NULL), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_clock_nanosleep, CLOCK_THREAD_CPUTIME_ID, 0, &req, NULL), -1);
	EXPECT_TRUE(errno == EINVAL || errno == EOPNOTSUPP);

	/* Relative nanosleep advances CLOCK_MONOTONIC */
	req.tv_sec = 0;
	req.tv_nsec = 25000000L;
	memset(&rem, 0xaa, sizeof(rem));
	ASSERT_EQ(clock_gettime(CLOCK_MONOTONIC, &t0), 0);
	ASSERT_EQ(syscall(SYS_nanosleep, &req, &rem), 0);
	ASSERT_EQ(clock_gettime(CLOCK_MONOTONIC, &t1), 0);
	EXPECT_GE(ts_diff_ns(&t0, &t1), 20000000LL);

	/* clock_nanosleep TIMER_ABSTIME future (CLOCK_MONOTONIC & CLOCK_REALTIME) */
	ASSERT_EQ(clock_gettime(CLOCK_MONOTONIC, &t0), 0);
	target = ts_add_ns(t0, 25000000LL);
	ASSERT_EQ(syscall(SYS_clock_nanosleep, CLOCK_MONOTONIC, TIMER_ABSTIME, &target, NULL), 0);
	ASSERT_EQ(clock_gettime(CLOCK_MONOTONIC, &t1), 0);
	EXPECT_GE(ts_diff_ns(&target, &t1), 0LL);

	/* Guard CLOCK_REALTIME TIMER_ABSTIME against infinite hang */
	EXPECT_EQ(run_realtime_abstime_with_watchdog(), 0);

	/* TIMER_ABSTIME in the past returns immediately */
	ASSERT_EQ(clock_gettime(CLOCK_MONOTONIC, &t0), 0);
	target = t0;
	if (target.tv_sec > 0)
		target.tv_sec -= 1;
	else
		target.tv_nsec = 0;
	ASSERT_EQ(syscall(SYS_clock_nanosleep, CLOCK_MONOTONIC, TIMER_ABSTIME, &target, NULL), 0);
	ASSERT_EQ(clock_gettime(CLOCK_MONOTONIC, &t1), 0);
	EXPECT_LT(ts_diff_ns(&t0, &t1), 20000000LL);
}

TEST(nanosleep_eintr_remaining_time)
{
	struct sigaction sa;
	struct itimerval itv;
	struct timespec req, rem, t0, target;

	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = on_alrm;
	ASSERT_EQ(sigaction(SIGALRM, &sa, NULL), 0);

	/* Relative nanosleep interrupted -> EINTR + remaining time in (0, req) */
	g_alrm_hits = 0;
	memset(&itv, 0, sizeof(itv));
	itv.it_value.tv_usec = 25000;
	ASSERT_EQ(setitimer(ITIMER_REAL, &itv, NULL), 0);

	req.tv_sec = 0;
	req.tv_nsec = 250000000L;
	memset(&rem, 0, sizeof(rem));
	errno = 0;
	EXPECT_EQ(syscall(SYS_nanosleep, &req, &rem), -1);
	EXPECT_EQ(errno, EINTR);
	EXPECT_EQ(g_alrm_hits, 1);
	EXPECT_TRUE(rem.tv_sec == 0 && rem.tv_nsec > 0 && rem.tv_nsec < req.tv_nsec);

	/* Relative clock_nanosleep interrupted -> EINTR + remaining time */
	g_alrm_hits = 0;
	itv.it_value.tv_usec = 25000;
	ASSERT_EQ(setitimer(ITIMER_REAL, &itv, NULL), 0);

	memset(&rem, 0, sizeof(rem));
	errno = 0;
	EXPECT_EQ(syscall(SYS_clock_nanosleep, CLOCK_MONOTONIC, 0, &req, &rem), -1);
	EXPECT_EQ(errno, EINTR);
	EXPECT_EQ(g_alrm_hits, 1);
	EXPECT_TRUE(rem.tv_sec == 0 && rem.tv_nsec > 0 && rem.tv_nsec < req.tv_nsec);

	/* TIMER_ABSTIME interrupted -> EINTR and does NOT clobber rem */
	g_alrm_hits = 0;
	itv.it_value.tv_usec = 25000;
	ASSERT_EQ(setitimer(ITIMER_REAL, &itv, NULL), 0);
	ASSERT_EQ(clock_gettime(CLOCK_MONOTONIC, &t0), 0);
	target = ts_add_ns(t0, 250000000LL);
	rem.tv_sec = 123;
	rem.tv_nsec = 456;
	errno = 0;
	EXPECT_EQ(syscall(SYS_clock_nanosleep, CLOCK_MONOTONIC, TIMER_ABSTIME, &target, &rem), -1);
	EXPECT_EQ(errno, EINTR);
	EXPECT_EQ(g_alrm_hits, 1);
	EXPECT_EQ(rem.tv_sec, 123);
	EXPECT_EQ(rem.tv_nsec, 456);
}

TEST(time_and_gettimeofday_consistency)
{
	struct timeval tv0, tv1;
	struct timespec ts, req = { 0, 25000000L };
	time_t t_ret, t_out = 0;
	int64_t diff_us;

	ASSERT_EQ(syscall(SYS_gettimeofday, &tv0, NULL), 0);
	ASSERT_EQ(clock_gettime(CLOCK_REALTIME, &ts), 0);

	/* time(NULL) vs time(&t) consistency */
	t_ret = (time_t)syscall(SYS_time, NULL);
	EXPECT_GT(t_ret, 0);
	EXPECT_EQ((time_t)syscall(SYS_time, &t_out), t_out);
	EXPECT_LE(llabs((long long)(t_out - t_ret)), 1LL);
	EXPECT_LE(llabs((long long)(t_out - tv0.tv_sec)), 1LL);
	EXPECT_LE(llabs((long long)(tv0.tv_sec - ts.tv_sec)), 1LL);
	EXPECT_GE(tv0.tv_usec, 0);
	EXPECT_LT(tv0.tv_usec, 1000000);

	/* Bad pointers -> EFAULT */
	errno = 0;
	EXPECT_EQ(syscall(SYS_time, (time_t *)1), -1);
	EXPECT_EQ(errno, EFAULT);
	errno = 0;
	EXPECT_EQ(syscall(SYS_gettimeofday, (struct timeval *)1, NULL), -1);
	EXPECT_EQ(errno, EFAULT);

	/* gettimeofday advances across sleep */
	ASSERT_EQ(syscall(SYS_nanosleep, &req, NULL), 0);
	ASSERT_EQ(syscall(SYS_gettimeofday, &tv1, NULL), 0);
	diff_us = ((int64_t)tv1.tv_sec - (int64_t)tv0.tv_sec) * 1000000LL +
		  ((int64_t)tv1.tv_usec - (int64_t)tv0.tv_usec);
	EXPECT_GE(diff_us, 15000LL);
}

TEST_HARNESS_MAIN
