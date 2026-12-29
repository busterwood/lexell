// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for timer_create(2), timer_settime(2), timer_gettime(2),
 * timer_getoverrun(2), and timer_delete(2).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_timer_create
#define SYS_timer_create 222
#endif
#ifndef SYS_timer_settime
#define SYS_timer_settime 223
#endif
#ifndef SYS_timer_gettime
#define SYS_timer_gettime 224
#endif
#ifndef SYS_timer_getoverrun
#define SYS_timer_getoverrun 225
#endif
#ifndef SYS_timer_delete
#define SYS_timer_delete 226
#endif
#ifndef SYS_gettid
#define SYS_gettid 186
#endif

#ifndef SIGEV_THREAD_ID
#define SIGEV_THREAD_ID 4
#endif
#ifndef SI_TIMER
#define SI_TIMER -2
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

struct sig_stats {
	volatile int count;
	volatile int last_sig;
	volatile int last_code;
	volatile int last_tid;
	volatile int last_overrun;
	volatile void *last_ptr;
	volatile int last_int;
	volatile long last_handler_tid;
};

static struct sig_stats g_stats;

static void stats_handler(int sig, siginfo_t *si, void *uc)
{
	(void)uc;
	g_stats.count++;
	g_stats.last_sig = sig;
	g_stats.last_handler_tid = syscall(SYS_gettid);
	if (si) {
		g_stats.last_code = si->si_code;
		g_stats.last_tid = si->si_timerid;
		g_stats.last_overrun = si->si_overrun;
		g_stats.last_ptr = si->si_ptr;
		g_stats.last_int = si->si_int;
	}
}

static void install_handler(int sig)
{
	struct sigaction sa;

	memset(&sa, 0, sizeof(sa));
	sa.sa_sigaction = stats_handler;
	sa.sa_flags = SA_SIGINFO | SA_RESTART;
	sigemptyset(&sa.sa_mask);
	sigaction(sig, &sa, NULL);
}

TEST(posix_timer_basic_abstime_sigev_none_and_rearm)
{
	int tid = -1;
	struct itimerspec its, old, cur;
	struct sigevent sev;
	struct timespec now;
	int marker = 0x55aa;
	int i;

	install_handler(SIGALRM);
	install_handler(SIGUSR1);

	/* 1. NULL sigevent defaults to SIGALRM; test rearm + old_value + one-shot */
	memset((void *)&g_stats, 0, sizeof(g_stats));
	ASSERT_EQ(syscall(SYS_timer_create, CLOCK_MONOTONIC, NULL, &tid), 0);
	ASSERT_GE(tid, 0);

	memset(&its, 0, sizeof(its));
	its.it_interval.tv_nsec = 200000000L;
	its.it_value.tv_nsec = 500000000L;
	ASSERT_EQ(syscall(SYS_timer_settime, tid, 0, &its, NULL), 0);

	its.it_interval.tv_nsec = 0;
	its.it_value.tv_nsec = 35000000L;
	memset(&old, 0, sizeof(old));
	ASSERT_EQ(syscall(SYS_timer_settime, tid, 0, &its, &old), 0);
	EXPECT_EQ(old.it_interval.tv_nsec, 200000000L);
	EXPECT_TRUE(old.it_value.tv_sec == 0 && old.it_value.tv_nsec > 0 &&
		    old.it_value.tv_nsec <= 500000000L);

	for (i = 0; i < 60 && g_stats.count == 0; i++)
		sleep_ms(10);
	EXPECT_EQ(g_stats.count, 1);
	EXPECT_EQ(g_stats.last_sig, SIGALRM);
	EXPECT_EQ(g_stats.last_code, SI_TIMER);
	EXPECT_EQ(g_stats.last_tid, tid);
	EXPECT_EQ(g_stats.last_overrun, 0);
	EXPECT_EQ(syscall(SYS_timer_getoverrun, tid), 0);

	memset(&cur, 0xff, sizeof(cur));
	ASSERT_EQ(syscall(SYS_timer_gettime, tid, &cur), 0);
	EXPECT_EQ(cur.it_value.tv_sec, 0);
	EXPECT_EQ(cur.it_value.tv_nsec, 0);
	ASSERT_EQ(syscall(SYS_timer_delete, tid), 0);

	/* Post-delete operations return EINVAL */
	errno = 0;
	EXPECT_EQ(syscall(SYS_timer_gettime, tid, &cur), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_timer_delete, tid), -1);
	EXPECT_EQ(errno, EINVAL);

	/* 2. CLOCK_REALTIME + SIGEV_SIGNAL + sival_ptr + TIMER_ABSTIME (past & future) */
	memset((void *)&g_stats, 0, sizeof(g_stats));
	memset(&sev, 0, sizeof(sev));
	sev.sigev_notify = SIGEV_SIGNAL;
	sev.sigev_signo = SIGUSR1;
	sev.sigev_value.sival_ptr = &marker;
	ASSERT_EQ(syscall(SYS_timer_create, CLOCK_REALTIME, &sev, &tid), 0);

	ASSERT_EQ(clock_gettime(CLOCK_REALTIME, &now), 0);
	memset(&its, 0, sizeof(its));
	its.it_value.tv_sec = (now.tv_sec > 1) ? (now.tv_sec - 1) : 0;
	ASSERT_EQ(syscall(SYS_timer_settime, tid, TIMER_ABSTIME, &its, NULL), 0);
	for (i = 0; i < 20 && g_stats.count == 0; i++)
		sleep_ms(5);
	EXPECT_EQ(g_stats.count, 1);
	EXPECT_EQ(g_stats.last_sig, SIGUSR1);
	EXPECT_EQ(g_stats.last_ptr, &marker);

	memset((void *)&g_stats, 0, sizeof(g_stats));
	ASSERT_EQ(clock_gettime(CLOCK_REALTIME, &now), 0);
	its.it_value.tv_sec = now.tv_sec + (now.tv_nsec + 30000000L) / 1000000000L;
	its.it_value.tv_nsec = (now.tv_nsec + 30000000L) % 1000000000L;
	ASSERT_EQ(syscall(SYS_timer_settime, tid, TIMER_ABSTIME, &its, NULL), 0);
	for (i = 0; i < 60 && g_stats.count == 0; i++)
		sleep_ms(10);
	EXPECT_EQ(g_stats.count, 1);
	ASSERT_EQ(syscall(SYS_timer_delete, tid), 0);

	/* 3. SIGEV_NONE delivers no signals, reports remaining time, and disarms */
	memset((void *)&g_stats, 0, sizeof(g_stats));
	memset(&sev, 0, sizeof(sev));
	sev.sigev_notify = SIGEV_NONE;
	ASSERT_EQ(syscall(SYS_timer_create, CLOCK_MONOTONIC, &sev, &tid), 0);
	its.it_value.tv_sec = 0;
	its.it_value.tv_nsec = 40000000L;
	its.it_interval.tv_sec = 0;
	its.it_interval.tv_nsec = 40000000L;
	ASSERT_EQ(syscall(SYS_timer_settime, tid, 0, &its, NULL), 0);
	sleep_ms(95);
	EXPECT_EQ(g_stats.count, 0);
	ASSERT_EQ(syscall(SYS_timer_gettime, tid, &cur), 0);
	EXPECT_EQ(cur.it_interval.tv_nsec, 40000000L);
	EXPECT_TRUE(cur.it_value.tv_sec > 0 || cur.it_value.tv_nsec > 0);
	memset(&its, 0, sizeof(its));
	ASSERT_EQ(syscall(SYS_timer_settime, tid, 0, &its, NULL), 0);
	ASSERT_EQ(syscall(SYS_timer_gettime, tid, &cur), 0);
	EXPECT_EQ(cur.it_value.tv_sec, 0);
	EXPECT_EQ(cur.it_value.tv_nsec, 0);
	ASSERT_EQ(syscall(SYS_timer_delete, tid), 0);
}

TEST(posix_timer_overrun_and_errors)
{
	sigset_t set;
	struct sigevent sev;
	struct itimerspec its;
	int tid = -1;
	long over;

	install_handler(SIGUSR1);

	/* Error cases */
	errno = 0;
	EXPECT_EQ(syscall(SYS_timer_create, -1, NULL, &tid), -1);
	EXPECT_EQ(errno, EINVAL);

	memset(&sev, 0, sizeof(sev));
	sev.sigev_notify = 99;
	errno = 0;
	EXPECT_EQ(syscall(SYS_timer_create, CLOCK_MONOTONIC, &sev, &tid), -1);
	EXPECT_EQ(errno, EINVAL);

	sev.sigev_notify = SIGEV_SIGNAL;
	sev.sigev_signo = 999;
	errno = 0;
	EXPECT_EQ(syscall(SYS_timer_create, CLOCK_MONOTONIC, &sev, &tid), -1);
	EXPECT_EQ(errno, EINVAL);

	sev.sigev_notify = SIGEV_THREAD_ID;
	sev.sigev_signo = SIGUSR1;
	sev._sigev_un._tid = 999999;
	errno = 0;
	EXPECT_EQ(syscall(SYS_timer_create, CLOCK_MONOTONIC, &sev, &tid), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(syscall(SYS_timer_gettime, -1, &its), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_timer_getoverrun, 99999), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_timer_delete, 99999), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Overrun accumulation while SIGUSR1 is blocked */
	sigemptyset(&set);
	sigaddset(&set, SIGUSR1);
	ASSERT_EQ(sigprocmask(SIG_BLOCK, &set, NULL), 0);

	memset((void *)&g_stats, 0, sizeof(g_stats));
	memset(&sev, 0, sizeof(sev));
	sev.sigev_notify = SIGEV_SIGNAL;
	sev.sigev_signo = SIGUSR1;
	sev.sigev_value.sival_int = 42;
	ASSERT_EQ(syscall(SYS_timer_create, CLOCK_MONOTONIC, &sev, &tid), 0);

	/* Bad itimerspec -> EINVAL */
	memset(&its, 0, sizeof(its));
	its.it_value.tv_nsec = 1000000000L;
	errno = 0;
	EXPECT_EQ(syscall(SYS_timer_settime, tid, 0, &its, NULL), -1);
	EXPECT_EQ(errno, EINVAL);

	its.it_value.tv_nsec = 20000000L;
	its.it_interval.tv_nsec = 20000000L;
	ASSERT_EQ(syscall(SYS_timer_settime, tid, 0, &its, NULL), 0);
	sleep_ms(125);
	EXPECT_EQ(g_stats.count, 0);

	ASSERT_EQ(sigprocmask(SIG_UNBLOCK, &set, NULL), 0);
	over = syscall(SYS_timer_getoverrun, tid);
	EXPECT_GE(g_stats.count, 1);
	EXPECT_GE(over, 3);
	EXPECT_GE(g_stats.last_overrun, 3);
	EXPECT_EQ(g_stats.last_int, 42);
	ASSERT_EQ(syscall(SYS_timer_delete, tid), 0);
}

struct tid_worker_arg {
	pthread_mutex_t mu;
	pthread_cond_t cv;
	long tid;
	int ready;
	int done;
};

static void *tid_worker_fn(void *arg)
{
	struct tid_worker_arg *w = (struct tid_worker_arg *)arg;
	sigset_t unblk;

	sigemptyset(&unblk);
	sigaddset(&unblk, SIGUSR2);
	pthread_sigmask(SIG_UNBLOCK, &unblk, NULL);

	pthread_mutex_lock(&w->mu);
	w->tid = syscall(SYS_gettid);
	w->ready = 1;
	pthread_cond_signal(&w->cv);
	while (!w->done)
		pthread_cond_wait(&w->cv, &w->mu);
	pthread_mutex_unlock(&w->mu);
	return NULL;
}

TEST(posix_timer_sigev_thread_id)
{
	struct tid_worker_arg w = {
		.mu = PTHREAD_MUTEX_INITIALIZER,
		.cv = PTHREAD_COND_INITIALIZER,
	};
	pthread_t thr;
	struct sigevent sev;
	struct itimerspec its;
	int tid = -1;
	int i;

	install_handler(SIGUSR2);

	/* Block SIGUSR2 on main thread so only target worker handles it */
	sigset_t set, old;
	sigemptyset(&set);
	sigaddset(&set, SIGUSR2);
	ASSERT_EQ(sigprocmask(SIG_BLOCK, &set, &old), 0);

	ASSERT_EQ(pthread_create(&thr, NULL, tid_worker_fn, &w), 0);
	pthread_mutex_lock(&w.mu);
	while (!w.ready)
		pthread_cond_wait(&w.cv, &w.mu);
	long target_tid = w.tid;
	pthread_mutex_unlock(&w.mu);

	memset((void *)&g_stats, 0, sizeof(g_stats));
	memset(&sev, 0, sizeof(sev));
	sev.sigev_notify = SIGEV_THREAD_ID;
	sev.sigev_signo = SIGUSR2;
	sev.sigev_value.sival_int = 99;
	sev._sigev_un._tid = (pid_t)target_tid;
	ASSERT_EQ(syscall(SYS_timer_create, CLOCK_MONOTONIC, &sev, &tid), 0);

	memset(&its, 0, sizeof(its));
	its.it_value.tv_nsec = 25000000L;
	ASSERT_EQ(syscall(SYS_timer_settime, tid, 0, &its, NULL), 0);

	for (i = 0; i < 60 && g_stats.count == 0; i++)
		sleep_ms(10);

	EXPECT_EQ(g_stats.count, 1);
	EXPECT_EQ(g_stats.last_sig, SIGUSR2);
	EXPECT_EQ(g_stats.last_int, 99);
	EXPECT_EQ(g_stats.last_handler_tid, target_tid);

	ASSERT_EQ(syscall(SYS_timer_delete, tid), 0);
	pthread_mutex_lock(&w.mu);
	w.done = 1;
	pthread_cond_signal(&w.cv);
	pthread_mutex_unlock(&w.mu);
	pthread_join(thr, NULL);
	ASSERT_EQ(sigprocmask(SIG_SETMASK, &old, NULL), 0);
}

TEST_HARNESS_MAIN
