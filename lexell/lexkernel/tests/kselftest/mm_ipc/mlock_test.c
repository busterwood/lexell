// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for mlock(2), munlock(2), mlockall(2), and munlockall(2).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#include "kselftest_harness.h"

TEST(mlock_munlock_roundtrip_and_errors)
{
	size_t ps = (size_t)sysconf(_SC_PAGESIZE);
	unsigned char *p;

	p = mmap(NULL, 3 * ps, PROT_READ | PROT_WRITE,
		 MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	ASSERT_NE(p, MAP_FAILED);

	/* Basic lock and unlock */
	EXPECT_EQ(mlock(p, 2 * ps), 0);
	p[0] = 0x12;
	p[ps] = 0x34;
	EXPECT_EQ(p[0], 0x12);
	EXPECT_EQ(p[ps], 0x34);
	EXPECT_EQ(munlock(p, 2 * ps), 0);

	/* Unlocking an already-unlocked mapped range succeeds */
	EXPECT_EQ(munlock(p, 2 * ps), 0);

	/* Unaligned address/length within mapped range rounds to pages */
	EXPECT_EQ(mlock(p + 17, ps), 0);
	EXPECT_EQ(munlock(p + 17, ps), 0);

	/* Zero length on mapped address succeeds */
	EXPECT_EQ(mlock(p, 0), 0);
	EXPECT_EQ(munlock(p, 0), 0);

	/* Unmapped hole inside range -> ENOMEM */
	ASSERT_EQ(munmap(p + ps, ps), 0);

	errno = 0;
	EXPECT_EQ(mlock(p + ps, ps), -1);
	EXPECT_EQ(errno, ENOMEM);

	errno = 0;
	EXPECT_EQ(mlock(p, 3 * ps), -1);
	EXPECT_EQ(errno, ENOMEM);

	errno = 0;
	EXPECT_EQ(munlock(p + ps, ps), -1);
	EXPECT_EQ(errno, ENOMEM);

	errno = 0;
	EXPECT_EQ(munlock(p, 3 * ps), -1);
	EXPECT_EQ(errno, ENOMEM);

	EXPECT_EQ(munmap(p, ps), 0);
	EXPECT_EQ(munmap(p + 2 * ps, ps), 0);
}

TEST(mlockall_munlockall_flags_and_roundtrip)
{
	size_t ps = (size_t)sysconf(_SC_PAGESIZE);
	unsigned char *p;

	/* mlockall(0) and unknown flags -> EINVAL */
	errno = 0;
	EXPECT_EQ(mlockall(0), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(mlockall(0x1000), -1);
	EXPECT_EQ(errno, EINVAL);

	/* MCL_CURRENT -> munlockall */
	EXPECT_EQ(mlockall(MCL_CURRENT), 0);
	EXPECT_EQ(munlockall(), 0);

	/* MCL_FUTURE -> new mapping -> munlockall */
	EXPECT_EQ(mlockall(MCL_FUTURE), 0);
	p = mmap(NULL, ps, PROT_READ | PROT_WRITE,
		 MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	ASSERT_NE(p, MAP_FAILED);
	p[0] = 0x55;
	EXPECT_EQ(p[0], 0x55);
	EXPECT_EQ(munlockall(), 0);
	EXPECT_EQ(munmap(p, ps), 0);

	/* MCL_CURRENT | MCL_FUTURE -> munlockall -> idempotent munlockall */
	EXPECT_EQ(mlockall(MCL_CURRENT | MCL_FUTURE), 0);
	EXPECT_EQ(munlockall(), 0);
	EXPECT_EQ(munlockall(), 0);
}

TEST_HARNESS_MAIN
