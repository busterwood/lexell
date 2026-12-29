// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for scheduling, CPU affinity, and process/I/O priorities:
 * sched_yield(2), sched_setscheduler(2), sched_getscheduler(2),
 * sched_setparam(2), sched_getparam(2), sched_get_priority_max(2),
 * sched_get_priority_min(2), sched_setaffinity(2), sched_getaffinity(2),
 * getcpu(2), getpriority(2), setpriority(2), ioprio_set(2), ioprio_get(2).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_sched_yield
#define SYS_sched_yield 24
#endif
#ifndef SYS_getpriority
#define SYS_getpriority 140
#endif
#ifndef SYS_setpriority
#define SYS_setpriority 141
#endif
#ifndef SYS_sched_setparam
#define SYS_sched_setparam 142
#endif
#ifndef SYS_sched_getparam
#define SYS_sched_getparam 143
#endif
#ifndef SYS_sched_setscheduler
#define SYS_sched_setscheduler 144
#endif
#ifndef SYS_sched_getscheduler
#define SYS_sched_getscheduler 145
#endif
#ifndef SYS_sched_get_priority_max
#define SYS_sched_get_priority_max 146
#endif
#ifndef SYS_sched_get_priority_min
#define SYS_sched_get_priority_min 147
#endif
#ifndef SYS_sched_setaffinity
#define SYS_sched_setaffinity 203
#endif
#ifndef SYS_sched_getaffinity
#define SYS_sched_getaffinity 204
#endif
#ifndef SYS_ioprio_set
#define SYS_ioprio_set 251
#endif
#ifndef SYS_ioprio_get
#define SYS_ioprio_get 252
#endif
#ifndef SYS_getcpu
#define SYS_getcpu 309
#endif

#define IOPRIO_WHO_PROCESS 1
#define IOPRIO_WHO_PGRP    2
#define IOPRIO_WHO_USER    3
#define IOPRIO_CLASS_RT    1
#define IOPRIO_CLASS_BE    2
#define IOPRIO_CLASS_IDLE  3
#define IOPRIO_PRIO_VALUE(cls, data) (((cls) << 13) | (data))
#define IOPRIO_PRIO_CLASS(mask) ((mask) >> 13)
#define IOPRIO_PRIO_DATA(mask) ((mask) & 0x1fff)

TEST(sched_policy_param_and_yield)
{
	struct sched_param sp;
	int pol, min_o, max_o, min_f, max_f, min_r, max_r;

	EXPECT_EQ(syscall(SYS_sched_yield), 0);

	min_o = (int)syscall(SYS_sched_get_priority_min, SCHED_OTHER);
	max_o = (int)syscall(SYS_sched_get_priority_max, SCHED_OTHER);
	EXPECT_EQ(min_o, 0);
	EXPECT_EQ(max_o, 0);

	min_f = (int)syscall(SYS_sched_get_priority_min, SCHED_FIFO);
	max_f = (int)syscall(SYS_sched_get_priority_max, SCHED_FIFO);
	EXPECT_GE(min_f, 1);
	EXPECT_GE(max_f, min_f);

	min_r = (int)syscall(SYS_sched_get_priority_min, SCHED_RR);
	max_r = (int)syscall(SYS_sched_get_priority_max, SCHED_RR);
	EXPECT_GE(min_r, 1);
	EXPECT_GE(max_r, min_r);

	errno = 0;
	EXPECT_EQ(syscall(SYS_sched_get_priority_max, 99), -1);
	EXPECT_EQ(errno, EINVAL);

	pol = (int)syscall(SYS_sched_getscheduler, 0);
	EXPECT_GE(pol, 0);

	memset(&sp, 0xff, sizeof(sp));
	ASSERT_EQ(syscall(SYS_sched_getparam, 0, &sp), 0);
	EXPECT_GE(sp.sched_priority, 0);

	/* Test SCHED_FIFO / SCHED_RR / sched_setparam in child and restore */
	pid_t child = fork();
	ASSERT_GE(child, 0);
	if (child == 0) {
		struct sched_param p = { .sched_priority = min_f };
		if (syscall(SYS_sched_setscheduler, 0, SCHED_FIFO, &p) == 0) {
			if (syscall(SYS_sched_getscheduler, 0) != SCHED_FIFO)
				_exit(10);
			struct sched_param p2 = { .sched_priority = min_f + 1 <= max_f ? min_f + 1 : min_f };
			if (syscall(SYS_sched_setparam, 0, &p2) != 0)
				_exit(11);
			struct sched_param got = { 0 };
			if (syscall(SYS_sched_getparam, 0, &got) != 0 || got.sched_priority != p2.sched_priority)
				_exit(12);
			p.sched_priority = min_r;
			if (syscall(SYS_sched_setscheduler, 0, SCHED_RR, &p) != 0)
				_exit(13);
			if (syscall(SYS_sched_getscheduler, 0) != SCHED_RR)
				_exit(14);
			p.sched_priority = 0;
			if (syscall(SYS_sched_setscheduler, 0, SCHED_OTHER, &p) != 0)
				_exit(15);
		} else if (errno != EPERM) {
			_exit(16);
		}

		/* SCHED_OTHER with non-zero priority must fail with EINVAL */
		p.sched_priority = 1;
		errno = 0;
		if (syscall(SYS_sched_setscheduler, 0, SCHED_OTHER, &p) != -1 || errno != EINVAL)
			_exit(17);

		/* Invalid pid -> ESRCH */
		p.sched_priority = 0;
		errno = 0;
		if (syscall(SYS_sched_getscheduler, 999999) != -1 || errno != ESRCH)
			_exit(18);
		_exit(0);
	}
	int st = 0;
	ASSERT_EQ(waitpid(child, &st, 0), child);
	EXPECT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 0);
}

TEST(sched_affinity_and_getcpu)
{
	cpu_set_t orig, set, cur;
	unsigned int cpu = 0xdeadbeefU, node = 0xdeadbeefU;

	ASSERT_EQ(syscall(SYS_getcpu, &cpu, &node, NULL), 0);
	EXPECT_LT(cpu, 1024U);
	EXPECT_LT(node, 1024U);
	ASSERT_EQ(syscall(SYS_getcpu, NULL, NULL, NULL), 0);

	CPU_ZERO(&orig);
	ASSERT_GE(syscall(SYS_sched_getaffinity, 0, sizeof(orig), &orig), 0);
	int ncpus = CPU_COUNT(&orig);
	EXPECT_GE(ncpus, 1);

	/* Pin to the first online CPU found in orig, verify, and restore */
	int first_cpu = -1;
	for (int i = 0; i < CPU_SETSIZE; i++) {
		if (CPU_ISSET(i, &orig)) {
			first_cpu = i;
			break;
		}
	}
	ASSERT_GE(first_cpu, 0);

	CPU_ZERO(&set);
	CPU_SET(first_cpu, &set);
	ASSERT_EQ(syscall(SYS_sched_setaffinity, 0, sizeof(set), &set), 0);

	CPU_ZERO(&cur);
	ASSERT_GE(syscall(SYS_sched_getaffinity, 0, sizeof(cur), &cur), 0);
	EXPECT_TRUE(CPU_ISSET(first_cpu, &cur));
	EXPECT_EQ(CPU_COUNT(&cur), 1);

	ASSERT_EQ(syscall(SYS_getcpu, &cpu, &node, NULL), 0);
	EXPECT_EQ((int)cpu, first_cpu);

	/* Restore original mask */
	ASSERT_EQ(syscall(SYS_sched_setaffinity, 0, sizeof(orig), &orig), 0);

	/* Empty mask -> EINVAL */
	CPU_ZERO(&set);
	errno = 0;
	EXPECT_EQ(syscall(SYS_sched_setaffinity, 0, sizeof(set), &set), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Invalid pid -> ESRCH */
	errno = 0;
	EXPECT_EQ(syscall(SYS_sched_getaffinity, 999999, sizeof(cur), &cur), -1);
	EXPECT_EQ(errno, ESRCH);
}

TEST(priority_and_ioprio)
{
	/* Note: glibc/Linux getpriority(2) adjusts raw syscall return (20 - nice) */
	errno = 0;
	int p_proc = getpriority(PRIO_PROCESS, 0);
	EXPECT_EQ(errno, 0);
	EXPECT_GE(p_proc, -20);
	EXPECT_LE(p_proc, 19);

	errno = 0;
	(void)getpriority(PRIO_PGRP, 0);
	EXPECT_EQ(errno, 0);

	errno = 0;
	(void)getpriority(PRIO_USER, 0);
	EXPECT_EQ(errno, 0);

	errno = 0;
	EXPECT_EQ(syscall(SYS_getpriority, 99, 0), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Test setpriority in child (raise nice to 5, and lower to -5 if privileged) */
	pid_t child = fork();
	ASSERT_GE(child, 0);
	if (child == 0) {
		if (syscall(SYS_setpriority, PRIO_PROCESS, 0, 5) != 0)
			_exit(10);
		errno = 0;
		if (getpriority(PRIO_PROCESS, 0) != 5 || errno != 0)
			_exit(11);

		if (syscall(SYS_setpriority, PRIO_PROCESS, 0, -5) == 0) {
			errno = 0;
			if (getpriority(PRIO_PROCESS, 0) != -5 || errno != 0)
				_exit(12);
		} else if (errno != EACCES && errno != EPERM) {
			_exit(13);
		}
		_exit(0);
	}
	int st = 0;
	ASSERT_EQ(waitpid(child, &st, 0), child);
	EXPECT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 0);

	/* ioprio_get / ioprio_set */
	long iop = syscall(SYS_ioprio_get, IOPRIO_WHO_PROCESS, 0);
	EXPECT_GE(iop, 0L);

	long iop_pg = syscall(SYS_ioprio_get, IOPRIO_WHO_PGRP, 0);
	EXPECT_GE(iop_pg, 0L);

	long iop_usr = syscall(SYS_ioprio_get, IOPRIO_WHO_USER, 0);
	EXPECT_GE(iop_usr, 0L);

	child = fork();
	ASSERT_GE(child, 0);
	if (child == 0) {
		int be3 = IOPRIO_PRIO_VALUE(IOPRIO_CLASS_BE, 3);
		if (syscall(SYS_ioprio_set, IOPRIO_WHO_PROCESS, 0, be3) != 0)
			_exit(20);
		long got = syscall(SYS_ioprio_get, IOPRIO_WHO_PROCESS, 0);
		if (got < 0 || IOPRIO_PRIO_CLASS(got) != IOPRIO_CLASS_BE ||
		    IOPRIO_PRIO_DATA(got) != 3)
			_exit(21);

		int rt1 = IOPRIO_PRIO_VALUE(IOPRIO_CLASS_RT, 1);
		if (syscall(SYS_ioprio_set, IOPRIO_WHO_PROCESS, 0, rt1) == 0) {
			got = syscall(SYS_ioprio_get, IOPRIO_WHO_PROCESS, 0);
			if (got < 0 || IOPRIO_PRIO_CLASS(got) != IOPRIO_CLASS_RT ||
			    IOPRIO_PRIO_DATA(got) != 1)
				_exit(22);
		} else if (errno != EPERM) {
			_exit(23);
		}

		/* Invalid which -> EINVAL */
		errno = 0;
		if (syscall(SYS_ioprio_get, 99, 0) != -1 || errno != EINVAL)
			_exit(24);
		_exit(0);
	}
	st = 0;
	ASSERT_EQ(waitpid(child, &st, 0), child);
	EXPECT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 0);
}

TEST_HARNESS_MAIN
