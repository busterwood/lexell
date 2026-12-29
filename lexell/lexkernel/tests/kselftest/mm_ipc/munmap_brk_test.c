// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for munmap(2) and brk(2).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_brk
#define SYS_brk 12
#endif

static int expect_segv_read(volatile unsigned char *addr)
{
	pid_t pid = fork();
	int st = 0;

	if (pid < 0)
		return -1;
	if (pid == 0) {
		volatile unsigned char v = *addr;
		(void)v;
		_exit(0);
	}
	while (waitpid(pid, &st, 0) < 0 && errno == EINTR)
		;
	return (WIFSIGNALED(st) && WTERMSIG(st) == SIGSEGV) ? 0 : -1;
}

TEST(munmap_split_and_preserve)
{
	size_t ps = (size_t)sysconf(_SC_PAGESIZE);
	unsigned char *p;

	p = mmap(NULL, 3 * ps, PROT_READ | PROT_WRITE,
		 MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	ASSERT_NE(p, MAP_FAILED);

	p[0] = 0x11;
	p[ps - 1] = 0x22;
	p[ps] = 0x33;
	p[2 * ps] = 0x44;
	p[3 * ps - 1] = 0x55;

	/* Unmap interior middle page, splitting into [0..ps) and [2*ps..3*ps). */
	ASSERT_EQ(munmap(p + ps, ps), 0);

	/* Outer pages remain accessible with preserved contents. */
	EXPECT_EQ(p[0], 0x11);
	EXPECT_EQ(p[ps - 1], 0x22);
	EXPECT_EQ(p[2 * ps], 0x44);
	EXPECT_EQ(p[3 * ps - 1], 0x55);

	/* Middle page is unmapped and faults with SIGSEGV. */
	EXPECT_EQ(expect_segv_read(p + ps), 0);

	/* Unmap remaining outer pages. */
	EXPECT_EQ(munmap(p, ps), 0);
	EXPECT_EQ(munmap(p + 2 * ps, ps), 0);
	EXPECT_EQ(expect_segv_read(p), 0);
	EXPECT_EQ(expect_segv_read(p + 2 * ps), 0);
}

TEST(munmap_errors_and_holes)
{
	size_t ps = (size_t)sysconf(_SC_PAGESIZE);
	unsigned char *p;

	p = mmap(NULL, 2 * ps, PROT_READ | PROT_WRITE,
		 MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	ASSERT_NE(p, MAP_FAILED);

	/* Unaligned address -> EINVAL */
	errno = 0;
	EXPECT_EQ(munmap(p + 1, ps), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Zero length -> EINVAL */
	errno = 0;
	EXPECT_EQ(munmap(p, 0), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Unaligned length rounds up to page size on Linux */
	p[ps] = 0x77;
	EXPECT_EQ(munmap(p, 1), 0);
	EXPECT_EQ(p[ps], 0x77);
	EXPECT_EQ(expect_segv_read(p), 0);

	/* Unmapping an already-unmapped hole is a no-op (returns 0) */
	EXPECT_EQ(munmap(p, ps), 0);

	/* Partial overlap with unmapped hole succeeds and unmaps second page */
	EXPECT_EQ(munmap(p, 2 * ps), 0);
	EXPECT_EQ(expect_segv_read(p + ps), 0);
}

TEST(brk_query_grow_shrink)
{
	size_t ps = (size_t)sysconf(_SC_PAGESIZE);
	uintptr_t orig_brk, aligned_base, grown_brk, shrunk_brk, regrown_brk;
	unsigned char *base;

	orig_brk = (uintptr_t)syscall(SYS_brk, 0);
	ASSERT_NE(orig_brk, (uintptr_t)0);

	/* Page-align start so we know exact newly mapped full pages */
	aligned_base = (orig_brk + ps - 1) & ~(ps - 1);
	grown_brk = (uintptr_t)syscall(SYS_brk, aligned_base + 4 * ps);
	ASSERT_GE(grown_brk, aligned_base + 4 * ps);

	base = (unsigned char *)aligned_base;
	/* Newly mapped pages must be zero-initialized and writable */
	for (size_t i = 0; i < 4 * ps; i++) {
		if (base[i] != 0) {
			EXPECT_EQ(base[i], 0);
			break;
		}
	}
	base[0] = 0xA5;
	base[2 * ps] = 0x5A;
	base[4 * ps - 1] = 0xC3;
	EXPECT_EQ(base[0], 0xA5);
	EXPECT_EQ(base[2 * ps], 0x5A);
	EXPECT_EQ(base[4 * ps - 1], 0xC3);

	/* Shrink back to aligned_base + ps: pages [1..4) must become unmapped */
	shrunk_brk = (uintptr_t)syscall(SYS_brk, aligned_base + ps);
	EXPECT_EQ(shrunk_brk, aligned_base + ps);
	EXPECT_EQ(base[0], 0xA5);
	EXPECT_EQ(expect_segv_read(base + 2 * ps), 0);

	/* Re-grow must yield fresh zero-initialized pages */
	regrown_brk = (uintptr_t)syscall(SYS_brk, aligned_base + 4 * ps);
	ASSERT_GE(regrown_brk, aligned_base + 4 * ps);
	EXPECT_EQ(base[2 * ps], 0);
	EXPECT_EQ(base[4 * ps - 1], 0);

	/* Restore original break */
	EXPECT_EQ((uintptr_t)syscall(SYS_brk, orig_brk), orig_brk);
}

TEST(brk_rlimit_data)
{
	pid_t pid;
	int st = 0;

	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		size_t ps = (size_t)sysconf(_SC_PAGESIZE);
		uintptr_t cur = (uintptr_t)syscall(SYS_brk, 0);
		struct rlimit rl = { .rlim_cur = 0, .rlim_max = 0 };

		if (setrlimit(RLIMIT_DATA, &rl) != 0)
			_exit(2);

		/* Exceeding RLIMIT_DATA must fail to raise the program break */
		uintptr_t target = cur + 64 * ps;
		uintptr_t res = (uintptr_t)syscall(SYS_brk, target);
		_exit((res == cur) ? 0 : 1);
	}
	while (waitpid(pid, &st, 0) < 0 && errno == EINTR)
		;
	ASSERT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 0);
}

TEST_HARNESS_MAIN
