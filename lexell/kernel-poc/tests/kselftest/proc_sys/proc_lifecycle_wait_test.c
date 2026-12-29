// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for process/thread lifecycle and wait syscalls:
 * fork(2), vfork(2), clone(2), set_tid_address(2), exit(2), exit_group(2),
 * wait4(2), waitid(2), getpid(2), getppid(2), gettid(2).
 */

#define _GNU_SOURCE
#include <asm/prctl.h>
#include <errno.h>
#include <linux/futex.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_fork
#define SYS_fork 57
#endif
#ifndef SYS_exit
#define SYS_exit 60
#endif
#ifndef SYS_wait4
#define SYS_wait4 61
#endif
#ifndef SYS_getpid
#define SYS_getpid 39
#endif
#ifndef SYS_getppid
#define SYS_getppid 110
#endif
#ifndef SYS_arch_prctl
#define SYS_arch_prctl 158
#endif
#ifndef SYS_gettid
#define SYS_gettid 186
#endif
#ifndef SYS_futex
#define SYS_futex 202
#endif
#ifndef SYS_set_tid_address
#define SYS_set_tid_address 218
#endif
#ifndef SYS_exit_group
#define SYS_exit_group 231
#endif
#ifndef SYS_waitid
#define SYS_waitid 247
#endif
#ifndef SYS_pidfd_open
#define SYS_pidfd_open 434
#endif
#ifndef P_PIDFD
#define P_PIDFD 3
#endif

static int wait_child_bounded(pid_t pid, int *status_out, int max_ms)
{
	int elapsed = 0;

	while (elapsed < max_ms) {
		int st = 0;
		pid_t w = waitpid(pid, &st, WNOHANG);
		if (w == pid) {
			if (status_out)
				*status_out = st;
			return 0;
		}
		if (w < 0)
			return -errno;
		struct timespec ts = { 0, 10000000L };
		nanosleep(&ts, NULL);
		elapsed += 10;
	}
	kill(pid, SIGKILL);
	waitpid(pid, NULL, 0);
	return -ETIMEDOUT;
}

TEST(fork_vfork_pid_ppid_tid_and_wait4)
{
	pid_t self_pid = (pid_t)syscall(SYS_getpid);
	pid_t self_ppid = (pid_t)syscall(SYS_getppid);
	pid_t self_tid = (pid_t)syscall(SYS_gettid);
	volatile int cow_val = 0x11223344;
	struct rusage ru;
	int st = 0;
	pid_t pid;

	EXPECT_GT(self_pid, 0);
	EXPECT_GT(self_ppid, 0);
	EXPECT_EQ(self_tid, self_pid);

	/* wait4 with no children -> ECHILD */
	errno = 0;
	EXPECT_EQ(syscall(SYS_wait4, -1, &st, WNOHANG, NULL), -1);
	EXPECT_EQ(errno, ECHILD);

	/* wait4 invalid options -> EINVAL */
	errno = 0;
	EXPECT_EQ(syscall(SYS_wait4, -1, &st, 0x12340000, NULL), -1);
	EXPECT_EQ(errno, EINVAL);

	/* fork + COW + SYS_exit + wait4 with rusage */
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		pid_t cpid = (pid_t)syscall(SYS_getpid);
		pid_t cppid = (pid_t)syscall(SYS_getppid);
		pid_t ctid = (pid_t)syscall(SYS_gettid);

		if (cpid <= 0 || cpid == self_pid)
			syscall(SYS_exit, 10);
		if (cppid != self_pid)
			syscall(SYS_exit, 11);
		if (ctid != cpid)
			syscall(SYS_exit, 12);
		cow_val = 0x55667788;
		syscall(SYS_exit, 42);
	}

	memset(&ru, 0, sizeof(ru));
	st = 0;
	ASSERT_EQ(syscall(SYS_wait4, pid, &st, 0, &ru), pid);
	EXPECT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 42);
	EXPECT_EQ(cow_val, 0x11223344);
	EXPECT_GE(ru.ru_maxrss, 0);

	/* Nonexistent pid -> ECHILD */
	errno = 0;
	EXPECT_EQ(syscall(SYS_wait4, pid, &st, 0, NULL), -1);
	EXPECT_EQ(errno, ECHILD);

	/* vfork + _exit(37) */
	pid = vfork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		if ((pid_t)syscall(SYS_getpid) == self_pid)
			_exit(20);
		if ((pid_t)syscall(SYS_getppid) != self_pid)
			_exit(21);
		_exit(37);
	}
	st = 0;
	ASSERT_EQ(syscall(SYS_wait4, pid, &st, 0, NULL), pid);
	EXPECT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 37);
	EXPECT_EQ((pid_t)syscall(SYS_getpid), self_pid);
}

struct clone_thread_ctx {
	pid_t parent_pid;
	pid_t observed_pid;
	pid_t observed_tid;
	pid_t set_tid_ret;
	unsigned long observed_fs;
	void *expected_tls;
	int clear_tid;
};

static int clone_thread_fn(void *arg)
{
	struct clone_thread_ctx *ctx = (struct clone_thread_ctx *)arg;
	unsigned long fs = 0;

	/*
	 * Use raw syscalls only because CLONE_SETTLS points FS to a minimal
	 * custom buffer rather than a full glibc TCB.
	 */
	ctx->observed_pid = (pid_t)syscall(SYS_getpid);
	ctx->observed_tid = (pid_t)syscall(SYS_gettid);
	if (syscall(SYS_arch_prctl, ARCH_GET_FS, &fs) == 0)
		ctx->observed_fs = fs;
	ctx->set_tid_ret = (pid_t)syscall(SYS_set_tid_address, &ctx->clear_tid);

	syscall(SYS_exit, 0);
	return 0;
}

static void *sleeper_thread_fn(void *arg)
{
	(void)arg;
	struct timespec ts = { 5, 0 };
	nanosleep(&ts, NULL);
	return NULL;
}

TEST(clone_thread_tls_set_tid_address_and_exit_group)
{
	const size_t stack_sz = 64 * 1024;
	void *stack;
	uint64_t tls_buf[8];
	struct clone_thread_ctx ctx;
	pid_t ptid = -1, ctid = -1, tid;
	int flags;
	struct timespec timeout = { 2, 0 };

	stack = mmap(NULL, stack_sz, PROT_READ | PROT_WRITE,
		     MAP_PRIVATE | MAP_ANONYMOUS | MAP_STACK, -1, 0);
	ASSERT_NE(stack, MAP_FAILED);

	memset(tls_buf, 0, sizeof(tls_buf));
	tls_buf[0] = (uint64_t)(uintptr_t)tls_buf;

	memset(&ctx, 0, sizeof(ctx));
	ctx.parent_pid = getpid();
	ctx.expected_tls = tls_buf;
	ctx.clear_tid = 0x12345678;

	flags = CLONE_VM | CLONE_FS | CLONE_FILES | CLONE_SIGHAND |
		CLONE_THREAD | CLONE_PARENT_SETTID | CLONE_CHILD_SETTID |
		CLONE_SETTLS;

	tid = clone(clone_thread_fn, (char *)stack + stack_sz, flags,
		    &ctx, &ptid, tls_buf, &ctid);
	ASSERT_GT(tid, 0);

	while (__atomic_load_n(&ctx.clear_tid, __ATOMIC_ACQUIRE) == 0x12345678) {
		long r = syscall(SYS_futex, &ctx.clear_tid, FUTEX_WAIT,
				 0x12345678, &timeout, NULL, 0);
		if (r < 0 && errno == ETIMEDOUT)
			break;
	}

	EXPECT_EQ(__atomic_load_n(&ctx.clear_tid, __ATOMIC_ACQUIRE), 0);
	EXPECT_EQ(ptid, tid);
	EXPECT_EQ(ctid, tid);
	EXPECT_EQ(ctx.observed_pid, ctx.parent_pid);
	EXPECT_EQ(ctx.observed_tid, tid);
	EXPECT_NE(ctx.observed_tid, ctx.parent_pid);
	EXPECT_EQ(ctx.set_tid_ret, tid);
	EXPECT_EQ(ctx.observed_fs, (unsigned long)(uintptr_t)tls_buf);

	munmap(stack, stack_sz);

	/* exit_group terminates all threads in the child process with status 55 */
	pid_t child = fork();
	ASSERT_GE(child, 0);
	if (child == 0) {
		pthread_t th;
		if (pthread_create(&th, NULL, sleeper_thread_fn, NULL) != 0)
			syscall(SYS_exit_group, 99);
		struct timespec brief = { 0, 20000000L };
		nanosleep(&brief, NULL);
		syscall(SYS_exit_group, 55);
	}

	int st = 0;
	ASSERT_EQ(wait_child_bounded(child, &st, 2000), 0);
	EXPECT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 55);
}

TEST(waitid_modes_and_errors)
{
	siginfo_t info;
	int pfd[2];
	pid_t pid;

	/* Error cases */
	memset(&info, 0, sizeof(info));
	errno = 0;
	EXPECT_EQ(syscall(SYS_waitid, 99, 0, &info, WEXITED, NULL), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(syscall(SYS_waitid, P_ALL, 0, &info, 0, NULL), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(syscall(SYS_waitid, P_ALL, 0, &info, WEXITED, NULL), -1);
	EXPECT_EQ(errno, ECHILD);

	/* P_PID + WNOHANG on live child, then P_PID + WEXITED */
	ASSERT_EQ(pipe(pfd), 0);
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		char b;
		close(pfd[1]);
		(void)read(pfd[0], &b, 1);
		close(pfd[0]);
		_exit(73);
	}
	close(pfd[0]);

	memset(&info, 0xff, sizeof(info));
	ASSERT_EQ(syscall(SYS_waitid, P_PID, pid, &info, WEXITED | WNOHANG, NULL), 0);
	EXPECT_EQ(info.si_pid, 0);

	close(pfd[1]);
	memset(&info, 0, sizeof(info));
	ASSERT_EQ(syscall(SYS_waitid, P_PID, pid, &info, WEXITED, NULL), 0);
	EXPECT_EQ(info.si_signo, SIGCHLD);
	EXPECT_EQ(info.si_code, CLD_EXITED);
	EXPECT_EQ(info.si_pid, pid);
	EXPECT_EQ(info.si_status, 73);

	/* P_ALL with SIGKILL */
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		pause();
		_exit(0);
	}
	ASSERT_EQ(kill(pid, SIGKILL), 0);
	memset(&info, 0, sizeof(info));
	ASSERT_EQ(syscall(SYS_waitid, P_ALL, 0, &info, WEXITED, NULL), 0);
	EXPECT_EQ(info.si_signo, SIGCHLD);
	EXPECT_EQ(info.si_code, CLD_KILLED);
	EXPECT_EQ(info.si_pid, pid);
	EXPECT_EQ(info.si_status, SIGKILL);

	/* P_PGID */
	ASSERT_EQ(pipe(pfd), 0);
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		char c = 'x';
		close(pfd[0]);
		setpgid(0, 0);
		(void)write(pfd[1], &c, 1);
		close(pfd[1]);
		_exit(19);
	}
	close(pfd[1]);
	char sync_b = 0;
	ASSERT_EQ(read(pfd[0], &sync_b, 1), 1);
	close(pfd[0]);

	memset(&info, 0, sizeof(info));
	ASSERT_EQ(syscall(SYS_waitid, P_PGID, pid, &info, WEXITED, NULL), 0);
	EXPECT_EQ(info.si_pid, pid);
	EXPECT_EQ(info.si_code, CLD_EXITED);
	EXPECT_EQ(info.si_status, 19);

	/* P_PIDFD */
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0)
		_exit(29);
	int pidfd = (int)syscall(SYS_pidfd_open, pid, 0);
	ASSERT_GE(pidfd, 0);
	memset(&info, 0, sizeof(info));
	ASSERT_EQ(syscall(SYS_waitid, P_PIDFD, pidfd, &info, WEXITED, NULL), 0);
	EXPECT_EQ(info.si_pid, pid);
	EXPECT_EQ(info.si_code, CLD_EXITED);
	EXPECT_EQ(info.si_status, 29);
	close(pidfd);
}

TEST_HARNESS_MAIN
