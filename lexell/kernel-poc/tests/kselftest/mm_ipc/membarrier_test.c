// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for membarrier(2).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <linux/membarrier.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_membarrier
#define SYS_membarrier 324
#endif

static int sys_membarrier(int cmd, unsigned int flags)
{
	return (int)syscall(SYS_membarrier, cmd, flags);
}

TEST(membarrier_query_global_and_errors)
{
	int mask;

	mask = sys_membarrier(MEMBARRIER_CMD_QUERY, 0);
	ASSERT_GE(mask, 0);
	EXPECT_NE(mask & MEMBARRIER_CMD_GLOBAL, 0);

	/* Non-zero flags -> EINVAL */
	errno = 0;
	EXPECT_EQ(sys_membarrier(MEMBARRIER_CMD_QUERY, 1), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Invalid commands -> EINVAL */
	errno = 0;
	EXPECT_EQ(sys_membarrier(-1, 0), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(sys_membarrier(0x40000000, 0), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Global barrier succeeds with flags=0 and rejects flags!=0 */
	EXPECT_EQ(sys_membarrier(MEMBARRIER_CMD_GLOBAL, 0), 0);
	errno = 0;
	EXPECT_EQ(sys_membarrier(MEMBARRIER_CMD_GLOBAL, 1), -1);
	EXPECT_EQ(errno, EINVAL);
}

TEST(membarrier_private_expedited_and_fork)
{
	int mask = sys_membarrier(MEMBARRIER_CMD_QUERY, 0);
	pid_t pid;
	int st = 0;

	ASSERT_GE(mask, 0);
	if (!(mask & MEMBARRIER_CMD_PRIVATE_EXPEDITED) ||
	    !(mask & MEMBARRIER_CMD_REGISTER_PRIVATE_EXPEDITED))
		SKIP(return, "MEMBARRIER_CMD_PRIVATE_EXPEDITED not supported");

	/* Unregistered private expedited -> EPERM */
	errno = 0;
	EXPECT_EQ(sys_membarrier(MEMBARRIER_CMD_PRIVATE_EXPEDITED, 0), -1);
	EXPECT_EQ(errno, EPERM);

	/* Register and issue private expedited */
	ASSERT_EQ(sys_membarrier(MEMBARRIER_CMD_REGISTER_PRIVATE_EXPEDITED, 0), 0);
	EXPECT_EQ(sys_membarrier(MEMBARRIER_CMD_PRIVATE_EXPEDITED, 0), 0);

	/* Invalid flags on registered cmd -> EINVAL */
	errno = 0;
	EXPECT_EQ(sys_membarrier(MEMBARRIER_CMD_PRIVATE_EXPEDITED, 1), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Forked child inherits mm->membarrier_state registration across fork() */
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		if (sys_membarrier(MEMBARRIER_CMD_PRIVATE_EXPEDITED, 0) != 0)
			_exit(1);
		_exit(0);
	}
	while (waitpid(pid, &st, 0) < 0 && errno == EINTR)
		;
	ASSERT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 0);
}

TEST_HARNESS_MAIN
