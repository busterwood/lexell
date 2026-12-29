// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for alarm(2), getitimer(2), and setitimer(2).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_getitimer
#define SYS_getitimer 36
#endif
#ifndef SYS_alarm
#define SYS_alarm 37
#endif
#ifndef SYS_setitimer
#define SYS_setitimer 38
#endif

static volatile sig_atomic_t g_alrm_hits;
static volatile sig_atomic_t g_vtalrm_hits;
static volatile sig_atomic_t g_prof_hits;

static void on_alrm(int sig)
{
	(void)sig;
	g_alrm_hits++;
}

static void on_vtalrm(int sig)
{
	(void)sig;
	g_vtalrm_hits++;
}

static void on_prof(int sig)
{
	(void)sig;
	g_prof_hits++;
}

static void sleep_ms(int ms)
{
	struct timespec ts = {
		.tv_sec = ms / 1000,
		.tv_nsec = (long)(ms % 1000) * 1000000L,
	};
	while (nanosleep(&ts, &ts) == -1 && errno == EINTR)
		;
}

TEST(itimer_real_periodic_cancel_and_errors)
{
	struct sigaction sa;
	struct itimerval itv, old, cur, zero;
	int i;

	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = on_alrm;
	ASSERT_EQ(sigaction(SIGALRM, &sa, NULL), 0);

	/* Initially disarmed */
	memset(&cur, 0xff, sizeof(cur));
	ASSERT_EQ(syscall(SYS_getitimer, ITIMER_REAL, &cur), 0);
	EXPECT_EQ(cur.it_value.tv_sec, 0);
	EXPECT_EQ(cur.it_value.tv_usec, 0);

	/* Validation errors */
	memset(&itv, 0, sizeof(itv));
	itv.it_value.tv_usec = 1000000;
	errno = 0;
	EXPECT_EQ(syscall(SYS_setitimer, ITIMER_REAL, &itv, NULL), -1);
	EXPECT_EQ(errno, EINVAL);

	itv.it_value.tv_usec = -1;
	errno = 0;
	EXPECT_EQ(syscall(SYS_setitimer, ITIMER_REAL, &itv, NULL), -1);
	EXPECT_EQ(errno, EINVAL);

	itv.it_value.tv_usec = 0;
	itv.it_value.tv_sec = -1;
	errno = 0;
	EXPECT_EQ(syscall(SYS_setitimer, ITIMER_REAL, &itv, NULL), -1);
	EXPECT_EQ(errno, EINVAL);

	itv.it_value.tv_sec = 0;
	itv.it_interval.tv_usec = 1000000;
	errno = 0;
	EXPECT_EQ(syscall(SYS_setitimer, ITIMER_REAL, &itv, NULL), -1);
	EXPECT_EQ(errno, EINVAL);

	memset(&itv, 0, sizeof(itv));
	itv.it_value.tv_usec = 50000;
	errno = 0;
	EXPECT_EQ(syscall(SYS_setitimer, 99, &itv, NULL), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_getitimer, 99, &cur), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_getitimer, ITIMER_REAL, (void *)1), -1);
	EXPECT_EQ(errno, EFAULT);

	/* Arm periodic 25ms ITIMER_REAL */
	g_alrm_hits = 0;
	memset(&itv, 0, sizeof(itv));
	itv.it_value.tv_usec = 25000;
	itv.it_interval.tv_usec = 25000;
	memset(&old, 0xff, sizeof(old));
	ASSERT_EQ(syscall(SYS_setitimer, ITIMER_REAL, &itv, &old), 0);
	EXPECT_EQ(old.it_value.tv_sec, 0);
	EXPECT_EQ(old.it_value.tv_usec, 0);

	for (i = 0; i < 60 && g_alrm_hits < 3; i++)
		sleep_ms(10);
	EXPECT_GE(g_alrm_hits, 3);

	/* getitimer reports active periodic timer */
	memset(&cur, 0, sizeof(cur));
	ASSERT_EQ(syscall(SYS_getitimer, ITIMER_REAL, &cur), 0);
	EXPECT_EQ(cur.it_interval.tv_usec, 25000);
	EXPECT_TRUE(cur.it_value.tv_sec > 0 || cur.it_value.tv_usec > 0);

	/* Cancel via zero it_value returns previous remaining & stops deliveries */
	memset(&zero, 0, sizeof(zero));
	memset(&old, 0, sizeof(old));
	ASSERT_EQ(syscall(SYS_setitimer, ITIMER_REAL, &zero, &old), 0);
	EXPECT_EQ(old.it_interval.tv_usec, 25000);
	EXPECT_TRUE(old.it_value.tv_sec > 0 || old.it_value.tv_usec > 0);

	int hits_at_cancel = g_alrm_hits;
	sleep_ms(60);
	EXPECT_EQ(g_alrm_hits, hits_at_cancel);

	ASSERT_EQ(syscall(SYS_getitimer, ITIMER_REAL, &cur), 0);
	EXPECT_EQ(cur.it_value.tv_sec, 0);
	EXPECT_EQ(cur.it_value.tv_usec, 0);
}

TEST(alarm_arm_rearm_cancel_and_delivery)
{
	struct sigaction sa;
	struct itimerval cur;
	long rem;
	int i;

	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = on_alrm;
	ASSERT_EQ(sigaction(SIGALRM, &sa, NULL), 0);

	/* Initially 0 */
	EXPECT_EQ(syscall(SYS_alarm, 0), 0);

	/* Arm 2s, replace with 5s -> returns remaining ~1-2s */
	EXPECT_EQ(syscall(SYS_alarm, 2), 0);
	rem = syscall(SYS_alarm, 5);
	EXPECT_TRUE(rem >= 1 && rem <= 2);

	/* getitimer(ITIMER_REAL) reflects alarm(5) */
	ASSERT_EQ(syscall(SYS_getitimer, ITIMER_REAL, &cur), 0);
	EXPECT_TRUE(cur.it_value.tv_sec >= 4 && cur.it_value.tv_sec <= 5);

	/* Cancel with alarm(0) -> returns remaining <= 5 and clears ITIMER_REAL */
	rem = syscall(SYS_alarm, 0);
	EXPECT_TRUE(rem >= 4 && rem <= 5);
	ASSERT_EQ(syscall(SYS_getitimer, ITIMER_REAL, &cur), 0);
	EXPECT_EQ(cur.it_value.tv_sec, 0);
	EXPECT_EQ(cur.it_value.tv_usec, 0);

	/* alarm(1) actually delivers SIGALRM */
	g_alrm_hits = 0;
	EXPECT_EQ(syscall(SYS_alarm, 1), 0);
	for (i = 0; i < 250 && g_alrm_hits == 0; i++)
		sleep_ms(10);
	EXPECT_EQ(g_alrm_hits, 1);
}

TEST(itimer_virtual_and_prof)
{
	struct sigaction sa;
	struct itimerval itv, zero, old;
	int rc;

	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = on_vtalrm;
	ASSERT_EQ(sigaction(SIGVTALRM, &sa, NULL), 0);
	sa.sa_handler = on_prof;
	ASSERT_EQ(sigaction(SIGPROF, &sa, NULL), 0);

	memset(&zero, 0, sizeof(zero));
	memset(&itv, 0, sizeof(itv));
	itv.it_value.tv_usec = 20000;
	itv.it_interval.tv_usec = 20000;

	/* ITIMER_VIRTUAL */
	g_vtalrm_hits = 0;
	errno = 0;
	rc = (int)syscall(SYS_setitimer, ITIMER_VIRTUAL, &itv, NULL);
	if (rc == -1 && errno == EINVAL) {
		SKIP(return, "ITIMER_VIRTUAL not supported (EINVAL)");
	}
	ASSERT_EQ(rc, 0);
	for (volatile unsigned long spin = 0; spin < 500000000UL && g_vtalrm_hits < 2; spin++)
		;
	EXPECT_GE(g_vtalrm_hits, 1);
	ASSERT_EQ(syscall(SYS_setitimer, ITIMER_VIRTUAL, &zero, &old), 0);

	/* ITIMER_PROF */
	g_prof_hits = 0;
	errno = 0;
	rc = (int)syscall(SYS_setitimer, ITIMER_PROF, &itv, NULL);
	if (rc == -1 && errno == EINVAL) {
		SKIP(return, "ITIMER_PROF not supported (EINVAL)");
	}
	ASSERT_EQ(rc, 0);
	for (int iter = 0; iter < 500000 && g_prof_hits < 2; iter++)
		getpid();
	EXPECT_GE(g_prof_hits, 1);
	ASSERT_EQ(syscall(SYS_setitimer, ITIMER_PROF, &zero, &old), 0);
}

TEST_HARNESS_MAIN
