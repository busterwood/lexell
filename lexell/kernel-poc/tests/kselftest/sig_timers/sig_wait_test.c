// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for pause(2), rt_sigsuspend(2), rt_sigtimedwait(2),
 * and rt_sigpending(2).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_pause
#define SYS_pause 34
#endif
#ifndef SYS_rt_sigpending
#define SYS_rt_sigpending 127
#endif
#ifndef SYS_rt_sigtimedwait
#define SYS_rt_sigtimedwait 128
#endif
#ifndef SYS_rt_sigqueueinfo
#define SYS_rt_sigqueueinfo 129
#endif
#ifndef SYS_rt_sigsuspend
#define SYS_rt_sigsuspend 130
#endif
#ifndef SYS_rt_sigprocmask
#define SYS_rt_sigprocmask 14
#endif

static volatile sig_atomic_t g_usr1_hits;
static volatile sig_atomic_t g_usr2_hits;
static volatile sig_atomic_t g_alrm_hits;
static volatile sig_atomic_t g_suspend_usr1_blocked = -1;
static volatile sig_atomic_t g_suspend_usr2_blocked = -1;
static volatile sig_atomic_t g_suspend_rtmin_blocked = -1;

static void sleep_ms(int ms)
{
	struct timespec ts = {
		.tv_sec = ms / 1000,
		.tv_nsec = (long)(ms % 1000) * 1000000L,
	};
	while (nanosleep(&ts, &ts) == -1 && errno == EINTR)
		;
}

static void on_usr1(int sig)
{
	(void)sig;
	g_usr1_hits++;
}

static void on_usr2(int sig)
{
	(void)sig;
	g_usr2_hits++;
}

static void on_alrm(int sig)
{
	(void)sig;
	g_alrm_hits++;
}

static void on_usr1_inspect_mask(int sig)
{
	sigset_t cur;

	(void)sig;
	g_usr1_hits++;
	sigemptyset(&cur);
	if (syscall(SYS_rt_sigprocmask, SIG_BLOCK, NULL, &cur, 8) == 0) {
		g_suspend_usr1_blocked = sigismember(&cur, SIGUSR1) ? 1 : 0;
		g_suspend_usr2_blocked = sigismember(&cur, SIGUSR2) ? 1 : 0;
		g_suspend_rtmin_blocked = sigismember(&cur, SIGRTMIN) ? 1 : 0;
	}
}

TEST(pause_wake_ignore_and_fatal)
{
	struct sigaction sa;
	struct itimerval itv;
	sigset_t blk, old;
	pid_t pid, fpid;
	int st = 0;

	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = on_alrm;
	ASSERT_EQ(sigaction(SIGALRM, &sa, NULL), 0);

	g_alrm_hits = 0;
	memset(&itv, 0, sizeof(itv));
	itv.it_value.tv_usec = 20000;
	ASSERT_EQ(setitimer(ITIMER_REAL, &itv, NULL), 0);

	errno = 0;
	EXPECT_EQ(syscall(SYS_pause), -1);
	EXPECT_EQ(errno, EINTR);
	EXPECT_EQ(g_alrm_hits, 1);

	/* Blocked SIGUSR1 and SIG_IGN SIGUSR2 must NOT wake pause */
	sa.sa_handler = on_usr1;
	ASSERT_EQ(sigaction(SIGUSR1, &sa, NULL), 0);
	sa.sa_handler = SIG_IGN;
	ASSERT_EQ(sigaction(SIGUSR2, &sa, NULL), 0);

	sigemptyset(&blk);
	sigaddset(&blk, SIGUSR1);
	ASSERT_EQ(sigprocmask(SIG_BLOCK, &blk, &old), 0);

	g_usr1_hits = 0;
	g_alrm_hits = 0;
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		pid_t pp = getppid();

		sleep_ms(10);
		kill(pp, SIGUSR1); /* blocked */
		kill(pp, SIGUSR2); /* ignored */
		sleep_ms(15);
		kill(pp, SIGALRM); /* caught */
		_exit(0);
	}

	errno = 0;
	EXPECT_EQ(syscall(SYS_pause), -1);
	EXPECT_EQ(errno, EINTR);
	EXPECT_EQ(g_alrm_hits, 1);
	EXPECT_EQ(g_usr1_hits, 0);

	ASSERT_EQ(waitpid(pid, &st, 0), pid);
	EXPECT_TRUE(WIFEXITED(st) && WEXITSTATUS(st) == 0);

	/* Unblocking delivers the pending SIGUSR1 */
	ASSERT_EQ(sigprocmask(SIG_SETMASK, &old, NULL), 0);
	EXPECT_EQ(g_usr1_hits, 1);

	/* Fatal default signal terminates process inside pause */
	fpid = fork();
	ASSERT_GE(fpid, 0);
	if (fpid == 0) {
		sa.sa_handler = SIG_DFL;
		sigaction(SIGTERM, &sa, NULL);
		syscall(SYS_pause);
		_exit(99);
	}
	sleep_ms(15);
	ASSERT_EQ(kill(fpid, SIGTERM), 0);
	ASSERT_EQ(waitpid(fpid, &st, 0), fpid);
	EXPECT_TRUE(WIFSIGNALED(st) && WTERMSIG(st) == SIGTERM);
}

TEST(rt_sigsuspend_validation_and_mask_restore)
{
	struct sigaction sa;
	sigset_t m, orig, susp, after;
	pid_t wpid;
	int st = 0;

	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = on_usr1_inspect_mask;
	ASSERT_EQ(sigaction(SIGUSR1, &sa, NULL), 0);
	sa.sa_handler = on_usr2;
	ASSERT_EQ(sigaction(SIGUSR2, &sa, NULL), 0);

	sigemptyset(&m);
	errno = 0;
	EXPECT_EQ(syscall(SYS_rt_sigsuspend, &m, 4), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_rt_sigsuspend, NULL, 8), -1);
	EXPECT_EQ(errno, EFAULT);
	errno = 0;
	EXPECT_EQ(syscall(SYS_rt_sigsuspend, (void *)1, 8), -1);
	EXPECT_EQ(errno, EFAULT);

	sigemptyset(&orig);
	sigaddset(&orig, SIGUSR1);
	sigaddset(&orig, SIGUSR2);
	sigaddset(&orig, SIGRTMIN);
	ASSERT_EQ(sigprocmask(SIG_SETMASK, &orig, NULL), 0);

	g_usr1_hits = 0;
	g_suspend_usr1_blocked = -1;
	g_suspend_usr2_blocked = -1;
	g_suspend_rtmin_blocked = -1;

	ASSERT_EQ(kill(getpid(), SIGUSR1), 0);
	EXPECT_EQ(g_usr1_hits, 0);

	sigemptyset(&susp);
	sigaddset(&susp, SIGUSR2); /* unblocks SIGUSR1 and SIGRTMIN */

	errno = 0;
	EXPECT_EQ(syscall(SYS_rt_sigsuspend, &susp, 8), -1);
	EXPECT_EQ(errno, EINTR);
	EXPECT_EQ(g_usr1_hits, 1);
	EXPECT_EQ(g_suspend_usr1_blocked, 1);
	EXPECT_EQ(g_suspend_usr2_blocked, 1);
	EXPECT_EQ(g_suspend_rtmin_blocked, 0);

	sigemptyset(&after);
	ASSERT_EQ(sigprocmask(SIG_BLOCK, NULL, &after), 0);
	EXPECT_EQ(sigismember(&after, SIGUSR1), 1);
	EXPECT_EQ(sigismember(&after, SIGUSR2), 1);
	EXPECT_EQ(sigismember(&after, SIGRTMIN), 1);

	/* Blocking rt_sigsuspend woken by child signal + mask restoration */
	wpid = fork();
	ASSERT_GE(wpid, 0);
	if (wpid == 0) {
		sleep_ms(20);
		kill(getppid(), SIGUSR1);
		_exit(0);
	}

	g_usr1_hits = 0;
	g_suspend_rtmin_blocked = -1;
	errno = 0;
	EXPECT_EQ(syscall(SYS_rt_sigsuspend, &susp, 8), -1);
	EXPECT_EQ(errno, EINTR);
	EXPECT_EQ(g_usr1_hits, 1);
	EXPECT_EQ(g_suspend_rtmin_blocked, 0);

	sigemptyset(&after);
	ASSERT_EQ(sigprocmask(SIG_BLOCK, NULL, &after), 0);
	EXPECT_EQ(sigismember(&after, SIGUSR1), 1);
	EXPECT_EQ(sigismember(&after, SIGUSR2), 1);
	EXPECT_EQ(sigismember(&after, SIGRTMIN), 1);

	ASSERT_EQ(waitpid(wpid, &st, 0), wpid);
	EXPECT_TRUE(WIFEXITED(st) && WEXITSTATUS(st) == 0);

	sigemptyset(&orig);
	ASSERT_EQ(sigprocmask(SIG_SETMASK, &orig, NULL), 0);
}

TEST(rt_sigpending_and_rt_sigtimedwait)
{
	sigset_t set, pend, orig;
	struct sigaction sa;
	struct timespec zts = { 0, 0 };
	struct timespec short_ts = { 0, 20000000L };
	struct timespec bad_ts1 = { -1, 0 };
	struct timespec bad_ts2 = { 0, 1000000000L };
	struct timespec bad_ts3 = { 0, -5 };
	siginfo_t si;
	void *ro;
	pid_t pid;
	int st = 0;

	/* rt_sigpending validation */
	sigemptyset(&pend);
	errno = 0;
	EXPECT_EQ(syscall(SYS_rt_sigpending, &pend, 16), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_rt_sigpending, NULL, 8), -1);
	EXPECT_EQ(errno, EFAULT);
	errno = 0;
	EXPECT_EQ(syscall(SYS_rt_sigpending, (void *)1, 8), -1);
	EXPECT_EQ(errno, EFAULT);

	sigemptyset(&set);
	sigaddset(&set, SIGUSR1);
	sigaddset(&set, SIGUSR2);
	sigaddset(&set, SIGRTMIN);
	ASSERT_EQ(sigprocmask(SIG_BLOCK, &set, &orig), 0);

	/* rt_sigtimedwait validation */
	errno = 0;
	EXPECT_EQ(syscall(SYS_rt_sigtimedwait, &set, &si, &zts, 4), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_rt_sigtimedwait, NULL, &si, &zts, 8), -1);
	EXPECT_EQ(errno, EFAULT);

	ro = mmap(NULL, 4096, PROT_READ, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	ASSERT_NE(ro, MAP_FAILED);

	/* Zero timeout with nothing pending -> EAGAIN */
	errno = 0;
	EXPECT_EQ(syscall(SYS_rt_sigtimedwait, &set, (siginfo_t *)ro, &zts, 8), -1);
	EXPECT_EQ(errno, EAGAIN);

	/* Positive timeout expires -> EAGAIN */
	errno = 0;
	EXPECT_EQ(syscall(SYS_rt_sigtimedwait, &set, &si, &short_ts, 8), -1);
	EXPECT_EQ(errno, EAGAIN);

	/* Queue SIGUSR1 and check rt_sigpending */
	ASSERT_EQ(kill(getpid(), SIGUSR1), 0);
	sigemptyset(&pend);
	ASSERT_EQ(syscall(SYS_rt_sigpending, &pend, 8), 0);
	EXPECT_EQ(sigismember(&pend, SIGUSR1), 1);
	EXPECT_EQ(sigismember(&pend, SIGUSR2), 0);

	/* Unblocked SIG_IGN signal is discarded and must not appear in rt_sigpending */
	sigset_t unblk_u2;
	sigemptyset(&unblk_u2);
	sigaddset(&unblk_u2, SIGUSR2);
	ASSERT_EQ(sigprocmask(SIG_UNBLOCK, &unblk_u2, NULL), 0);
	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = SIG_IGN;
	ASSERT_EQ(sigaction(SIGUSR2, &sa, NULL), 0);
	ASSERT_EQ(kill(getpid(), SIGUSR2), 0);
	sigemptyset(&pend);
	ASSERT_EQ(syscall(SYS_rt_sigpending, &pend, 8), 0);
	EXPECT_EQ(sigismember(&pend, SIGUSR2), 0);
	ASSERT_EQ(sigprocmask(SIG_BLOCK, &unblk_u2, NULL), 0);

	/* Invalid timespecs return EINVAL even when a signal is pending */
	errno = 0;
	EXPECT_EQ(syscall(SYS_rt_sigtimedwait, &set, &si, &bad_ts1, 8), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_rt_sigtimedwait, &set, &si, &bad_ts2, 8), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_rt_sigtimedwait, &set, &si, &bad_ts3, 8), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Unwritable uinfo with pending signal -> EFAULT */
	errno = 0;
	EXPECT_EQ(syscall(SYS_rt_sigtimedwait, &set, (siginfo_t *)ro, &zts, 8), -1);
	EXPECT_EQ(errno, EFAULT);
	munmap(ro, 4096);

	/* Re-queue SIGUSR1 and consume via rt_sigtimedwait -> cleared from rt_sigpending */
	ASSERT_EQ(kill(getpid(), SIGUSR1), 0);
	memset(&si, 0, sizeof(si));
	EXPECT_EQ(syscall(SYS_rt_sigtimedwait, &set, &si, &zts, 8), SIGUSR1);
	EXPECT_EQ(si.si_signo, SIGUSR1);
	EXPECT_EQ(si.si_code, SI_USER);
	EXPECT_EQ(si.si_pid, getpid());

	sigemptyset(&pend);
	ASSERT_EQ(syscall(SYS_rt_sigpending, &pend, 8), 0);
	EXPECT_EQ(sigismember(&pend, SIGUSR1), 0);

	/* Queued RT signals: two SIGRTMIN stay pending until both consumed */
	union sigval sv1 = { .sival_int = 111 };
	union sigval sv2 = { .sival_int = 222 };
	errno = 0;
	int sq1 = sigqueue(getpid(), SIGRTMIN, sv1);
	EXPECT_EQ(sq1, 0);
	if (sq1 == 0) {
		ASSERT_EQ(sigqueue(getpid(), SIGRTMIN, sv2), 0);

		sigemptyset(&pend);
		ASSERT_EQ(syscall(SYS_rt_sigpending, &pend, 8), 0);
		EXPECT_EQ(sigismember(&pend, SIGRTMIN), 1);

		memset(&si, 0, sizeof(si));
		EXPECT_EQ(syscall(SYS_rt_sigtimedwait, &set, &si, &zts, 8), SIGRTMIN);
		EXPECT_EQ(si.si_code, SI_QUEUE);
		EXPECT_EQ(si.si_int, 111);

		sigemptyset(&pend);
		ASSERT_EQ(syscall(SYS_rt_sigpending, &pend, 8), 0);
		EXPECT_EQ(sigismember(&pend, SIGRTMIN), 1);

		memset(&si, 0, sizeof(si));
		EXPECT_EQ(syscall(SYS_rt_sigtimedwait, &set, &si, &zts, 8), SIGRTMIN);
		EXPECT_EQ(si.si_code, SI_QUEUE);
		EXPECT_EQ(si.si_int, 222);

		sigemptyset(&pend);
		ASSERT_EQ(syscall(SYS_rt_sigpending, &pend, 8), 0);
		EXPECT_EQ(sigismember(&pend, SIGRTMIN), 0);
	}

	/* Blocking rt_sigtimedwait woken by child kill, and EINTR by unblocked SIGALRM */
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		sleep_ms(20);
		kill(getppid(), SIGUSR1);
		_exit(0);
	}
	struct timespec long_ts = { 1, 0 };
	memset(&si, 0, sizeof(si));
	EXPECT_EQ(syscall(SYS_rt_sigtimedwait, &set, &si, &long_ts, 8), SIGUSR1);
	EXPECT_EQ(si.si_code, SI_USER);
	EXPECT_EQ(si.si_pid, pid);
	ASSERT_EQ(waitpid(pid, &st, 0), pid);
	EXPECT_TRUE(WIFEXITED(st) && WEXITSTATUS(st) == 0);

	/* Unblocked SIGALRM interrupts blocking rt_sigtimedwait with EINTR */
	sa.sa_handler = on_alrm;
	ASSERT_EQ(sigaction(SIGALRM, &sa, NULL), 0);
	g_alrm_hits = 0;
	struct itimerval itv = { .it_value = { 0, 20000 } };
	ASSERT_EQ(setitimer(ITIMER_REAL, &itv, NULL), 0);
	errno = 0;
	EXPECT_EQ(syscall(SYS_rt_sigtimedwait, &set, &si, &long_ts, 8), -1);
	EXPECT_EQ(errno, EINTR);
	EXPECT_EQ(g_alrm_hits, 1);

	ASSERT_EQ(sigprocmask(SIG_SETMASK, &orig, NULL), 0);
}

TEST_HARNESS_MAIN
