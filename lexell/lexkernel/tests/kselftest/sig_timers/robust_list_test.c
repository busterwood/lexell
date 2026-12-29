// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for set_robust_list(2) and get_robust_list(2).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <linux/futex.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_set_robust_list
#define SYS_set_robust_list 273
#endif
#ifndef SYS_get_robust_list
#define SYS_get_robust_list 274
#endif
#ifndef SYS_futex
#define SYS_futex 202
#endif
#ifndef SYS_gettid
#define SYS_gettid 186
#endif

_Static_assert(sizeof(struct robust_list_head) == 24,
	       "struct robust_list_head must be 24 bytes on x86_64");

struct lock_node {
	_Atomic(uint32_t) futex;
	struct robust_list list;
};

static long k_set_robust_list(struct robust_list_head *head, size_t len)
{
	return syscall(SYS_set_robust_list, head, len);
}

static long k_get_robust_list(int pid, struct robust_list_head **head, size_t *len)
{
	return syscall(SYS_get_robust_list, pid, head, len);
}

static int check_get_robust_list_neg1(void)
{
	pid_t c = fork();
	int st = -1;

	if (c < 0)
		return -1;
	if (c == 0) {
		struct robust_list_head *h = NULL;
		size_t l = 0;
		errno = 0;
		long r = k_get_robust_list(-1, &h, &l);
		_exit((r == -1 && (errno == ESRCH || errno == EINVAL)) ? 0 : 1);
	}
	while (waitpid(c, &st, 0) < 0 && errno == EINTR)
		;
	return (WIFEXITED(st) && WEXITSTATUS(st) == 0) ? 0 : -1;
}

TEST(robust_list_abi_self_and_errors)
{
	struct robust_list_head head, *got_head = NULL;
	size_t got_len = 0;

	EXPECT_EQ(sizeof(struct robust_list_head), 24u);

	memset(&head, 0, sizeof(head));
	head.list.next = &head.list;

	/* Invalid lengths -> EINVAL */
	errno = 0;
	EXPECT_EQ(k_set_robust_list(&head, 0), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(k_set_robust_list(&head, 16), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(k_set_robust_list(&head, 23), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(k_set_robust_list(&head, 25), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(k_set_robust_list(&head, 48), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Valid registration + query self via pid=0 and pid=gettid() */
	ASSERT_EQ(k_set_robust_list(&head, sizeof(head)), 0);

	ASSERT_EQ(k_get_robust_list(0, &got_head, &got_len), 0);
	EXPECT_EQ(got_head, &head);
	EXPECT_EQ(got_len, 24u);

	got_head = NULL;
	got_len = 0;
	ASSERT_EQ(k_get_robust_list((int)syscall(SYS_gettid), &got_head, &got_len), 0);
	EXPECT_EQ(got_head, &head);
	EXPECT_EQ(got_len, 24u);

	/* Nonexistent PID -> ESRCH; negative PID -> EINVAL or ESRCH (fork-guarded) */
	errno = 0;
	EXPECT_EQ(k_get_robust_list(999999, &got_head, &got_len), -1);
	EXPECT_EQ(errno, ESRCH);

	EXPECT_EQ(check_get_robust_list_neg1(), 0);

	/* EFAULT on bad output pointers */
	errno = 0;
	EXPECT_EQ(k_get_robust_list(0, (struct robust_list_head **)1, &got_len), -1);
	EXPECT_EQ(errno, EFAULT);
	errno = 0;
	EXPECT_EQ(k_get_robust_list(0, &got_head, (size_t *)1), -1);
	EXPECT_EQ(errno, EFAULT);
}

struct query_thread_arg {
	pthread_barrier_t b1;
	pthread_barrier_t b2;
	long tid;
	struct robust_list_head head;
};

static void *query_thread_fn(void *arg)
{
	struct query_thread_arg *qa = (struct query_thread_arg *)arg;

	qa->tid = syscall(SYS_gettid);
	memset(&qa->head, 0, sizeof(qa->head));
	qa->head.list.next = &qa->head.list;
	if (k_set_robust_list(&qa->head, sizeof(qa->head)) != 0)
		return (void *)(intptr_t)1;

	pthread_barrier_wait(&qa->b1);
	pthread_barrier_wait(&qa->b2);
	return NULL;
}

TEST(robust_list_query_other_thread_and_eperm)
{
	struct query_thread_arg qa;
	pthread_t thr;
	struct robust_list_head parent_head, *got_head = NULL;
	size_t got_len = 0;
	pid_t cpid;
	int st = 0;

	memset(&parent_head, 0, sizeof(parent_head));
	parent_head.list.next = &parent_head.list;
	ASSERT_EQ(k_set_robust_list(&parent_head, sizeof(parent_head)), 0);

	ASSERT_EQ(pthread_barrier_init(&qa.b1, NULL, 2), 0);
	ASSERT_EQ(pthread_barrier_init(&qa.b2, NULL, 2), 0);
	ASSERT_EQ(pthread_create(&thr, NULL, query_thread_fn, &qa), 0);

	pthread_barrier_wait(&qa.b1);
	ASSERT_EQ(k_get_robust_list((int)qa.tid, &got_head, &got_len), 0);
	EXPECT_EQ(got_head, &qa.head);
	EXPECT_EQ(got_len, 24u);
	pthread_barrier_wait(&qa.b2);

	pthread_join(thr, NULL);
	pthread_barrier_destroy(&qa.b1);
	pthread_barrier_destroy(&qa.b2);

	/* Unprivileged query of another process -> EPERM */
	pid_t ppid = getpid();
	cpid = fork();
	ASSERT_GE(cpid, 0);
	if (cpid == 0) {
		struct robust_list_head *h = NULL;
		size_t l = 0;
		pid_t target = ppid;

		if (geteuid() == 0) {
			if (setgid(65534) != 0 || setuid(65534) != 0)
				_exit(2);
		} else {
			target = 1;
		}
		errno = 0;
		if (k_get_robust_list(target, &h, &l) == -1 && errno == EPERM)
			_exit(0);
		_exit(1);
	}
	ASSERT_EQ(waitpid(cpid, &st, 0), cpid);
	EXPECT_TRUE(WIFEXITED(st) && WEXITSTATUS(st) == 0);
}

struct dying_owner_arg {
	pthread_barrier_t barrier;
	struct lock_node *lock;
	struct robust_list_head head;
	int use_pending;
};

static void *dying_owner_fn(void *arg)
{
	struct dying_owner_arg *da = (struct dying_owner_arg *)arg;
	struct robust_list_head *head = &da->head;
	uint32_t zero = 0;
	pid_t tid = (pid_t)syscall(SYS_gettid);

	memset(head, 0, sizeof(*head));
	head->list.next = &head->list;
	head->futex_offset = (long)((char *)&da->lock->futex - (char *)&da->lock->list);

	if (k_set_robust_list(head, sizeof(*head)) != 0)
		return (void *)(intptr_t)1;

	head->list_op_pending = &da->lock->list;
	if (!atomic_compare_exchange_strong(&da->lock->futex, &zero, (uint32_t)tid))
		return (void *)(intptr_t)2;

	if (!da->use_pending) {
		da->lock->list.next = &head->list;
		head->list.next = &da->lock->list;
		head->list_op_pending = NULL;
	}

	pthread_barrier_wait(&da->barrier);
	/* Give waiter a moment to enter SYS_futex(FUTEX_WAIT) */
	struct timespec ts = { 0, 20000000L };
	nanosleep(&ts, NULL);
	/* Exit unexpectedly without unlocking! */
	return NULL;
}

TEST(robust_list_owner_died_wake_on_pthread_exit)
{
	for (int mode = 0; mode < 2; mode++) {
		struct lock_node lock = { .futex = 0 };
		struct dying_owner_arg da = {
			.lock = &lock,
			.use_pending = mode,
		};
		pthread_t thr;
		void *res = NULL;
		struct timespec to = { 2, 0 };
		uint32_t cur, wait_val;
		int rc;

		ASSERT_EQ(pthread_barrier_init(&da.barrier, NULL, 2), 0);
		ASSERT_EQ(pthread_create(&thr, NULL, dying_owner_fn, &da), 0);

		pthread_barrier_wait(&da.barrier);
		cur = atomic_load(&lock.futex);
		ASSERT_NE(cur, 0u);
		wait_val = cur | FUTEX_WAITERS;
		atomic_store(&lock.futex, wait_val);

		rc = (int)syscall(SYS_futex, &lock.futex, FUTEX_WAIT, wait_val, &to, NULL, 0);
		EXPECT_TRUE(rc == 0 || (rc == -1 && errno == EAGAIN));

		uint32_t after = atomic_load(&lock.futex);
		EXPECT_TRUE((after & FUTEX_OWNER_DIED) != 0);

		pthread_join(thr, &res);
		pthread_barrier_destroy(&da.barrier);
	}
}

TEST_HARNESS_MAIN
