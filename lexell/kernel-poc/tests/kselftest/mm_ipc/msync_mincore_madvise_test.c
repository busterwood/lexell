// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for msync(2), mincore(2), and madvise(2).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef MADV_FREE
#define MADV_FREE 8
#endif

static int make_temp_file(size_t size, char *path_out, size_t path_cap)
{
	int fd;

	snprintf(path_out, path_cap, "/tmp/ksft_mm_file.XXXXXX");
	fd = mkstemp(path_out);
	if (fd < 0)
		return -1;
	if (ftruncate(fd, (off_t)size) != 0) {
		close(fd);
		unlink(path_out);
		return -1;
	}
	return fd;
}

TEST(msync_modes_and_errors)
{
	size_t ps = (size_t)sysconf(_SC_PAGESIZE);
	char fpath[64];
	int fd = make_temp_file(2 * ps, fpath, sizeof(fpath));
	unsigned char *p, *hole;
	unsigned char buf[16];

	ASSERT_GE(fd, 0);
	p = mmap(NULL, 2 * ps, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	ASSERT_NE(p, MAP_FAILED);

	memcpy(p, "msync_test_data", 15);
	EXPECT_EQ(msync(p, ps, MS_SYNC), 0);

	/* Written data must be visible via pread after MS_SYNC */
	memset(buf, 0, sizeof(buf));
	ASSERT_EQ(pread(fd, buf, 15, 0), 15);
	EXPECT_EQ(memcmp(buf, "msync_test_data", 15), 0);

	/* MS_ASYNC, MS_INVALIDATE, and MS_SYNC | MS_INVALIDATE succeed */
	p[ps] = 0x5A;
	EXPECT_EQ(msync(p + ps, ps, MS_ASYNC), 0);
	EXPECT_EQ(msync(p, 2 * ps, MS_INVALIDATE), 0);
	EXPECT_EQ(msync(p, 2 * ps, MS_SYNC | MS_INVALIDATE), 0);

	/* Zero length on mapped page succeeds */
	EXPECT_EQ(msync(p, 0, MS_SYNC), 0);

	/* Mutually exclusive MS_SYNC | MS_ASYNC -> EINVAL */
	errno = 0;
	EXPECT_EQ(msync(p, ps, MS_SYNC | MS_ASYNC), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Unknown flag bits -> EINVAL */
	errno = 0;
	EXPECT_EQ(msync(p, ps, 0x1000), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Unaligned address -> EINVAL */
	errno = 0;
	EXPECT_EQ(msync(p + 1, ps, MS_SYNC), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Unmapped range -> ENOMEM */
	hole = mmap(NULL, ps, PROT_READ | PROT_WRITE,
		    MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	ASSERT_NE(hole, MAP_FAILED);
	ASSERT_EQ(munmap(hole, ps), 0);

	errno = 0;
	EXPECT_EQ(msync(hole, ps, MS_SYNC), -1);
	EXPECT_EQ(errno, ENOMEM);

	EXPECT_EQ(munmap(p, 2 * ps), 0);
	close(fd);
	unlink(fpath);
}

TEST(mincore_anon_file_and_errors)
{
	size_t ps = (size_t)sysconf(_SC_PAGESIZE);
	char fpath[64];
	unsigned char *anon, *file_map;
	unsigned char vec[4];
	int fd;

	anon = mmap(NULL, 3 * ps, PROT_READ | PROT_WRITE,
		    MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	ASSERT_NE(anon, MAP_FAILED);

	/* Initially untouched anonymous pages are not resident */
	memset(vec, 0xff, sizeof(vec));
	ASSERT_EQ(mincore(anon, 3 * ps, vec), 0);
	EXPECT_EQ(vec[0] & 1, 0);
	EXPECT_EQ(vec[1] & 1, 0);
	EXPECT_EQ(vec[2] & 1, 0);

	/* Touch page 1 only; page 1 becomes resident while 0 & 2 stay 0 */
	anon[ps] = 0x42;
	memset(vec, 0xff, sizeof(vec));
	ASSERT_EQ(mincore(anon, 3 * ps, vec), 0);
	EXPECT_EQ(vec[0] & 1, 0);
	EXPECT_EQ(vec[1] & 1, 1);
	EXPECT_EQ(vec[2] & 1, 0);

	/* File-backed mapping: touched page is resident */
	fd = make_temp_file(2 * ps, fpath, sizeof(fpath));
	ASSERT_GE(fd, 0);
	ASSERT_EQ(pwrite(fd, "ABCD", 4, 0), 4);
	file_map = mmap(NULL, 2 * ps, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	ASSERT_NE(file_map, MAP_FAILED);
	EXPECT_EQ(file_map[0], 'A');
	memset(vec, 0, sizeof(vec));
	ASSERT_EQ(mincore(file_map, 2 * ps, vec), 0);
	EXPECT_EQ(vec[0] & 1, 1);

	/* Unaligned address -> EINVAL */
	errno = 0;
	EXPECT_EQ(mincore(anon + 1, ps, vec), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Bad vec pointer -> EFAULT */
	errno = 0;
	EXPECT_EQ(mincore(anon, ps, NULL), -1);
	EXPECT_EQ(errno, EFAULT);

	/* Unmapped hole -> ENOMEM */
	ASSERT_EQ(munmap(anon + ps, ps), 0);
	errno = 0;
	EXPECT_EQ(mincore(anon, 3 * ps, vec), -1);
	EXPECT_EQ(errno, ENOMEM);

	EXPECT_EQ(munmap(anon, ps), 0);
	EXPECT_EQ(munmap(anon + 2 * ps, ps), 0);
	EXPECT_EQ(munmap(file_map, 2 * ps), 0);
	close(fd);
	unlink(fpath);
}

TEST(madvise_behaviors_and_errors)
{
	size_t ps = (size_t)sysconf(_SC_PAGESIZE);
	char fpath[64];
	unsigned char *anon, *shmap;
	int fd;

	anon = mmap(NULL, 2 * ps, PROT_READ | PROT_WRITE,
		    MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	ASSERT_NE(anon, MAP_FAILED);

	/* Standard hint flags succeed */
	EXPECT_EQ(madvise(anon, 2 * ps, MADV_NORMAL), 0);
	EXPECT_EQ(madvise(anon, 2 * ps, MADV_RANDOM), 0);
	EXPECT_EQ(madvise(anon, 2 * ps, MADV_SEQUENTIAL), 0);
	EXPECT_EQ(madvise(anon, 2 * ps, MADV_WILLNEED), 0);
	EXPECT_EQ(madvise(anon, 2 * ps, MADV_FREE), 0);

	/* MADV_DONTNEED on private anonymous mapping discards and zero-refaults */
	memset(anon, 0xAA, 2 * ps);
	EXPECT_EQ(anon[0], 0xAA);
	EXPECT_EQ(anon[ps + 17], 0xAA);
	ASSERT_EQ(madvise(anon, 2 * ps, MADV_DONTNEED), 0);
	EXPECT_EQ(anon[0], 0);
	EXPECT_EQ(anon[ps + 17], 0);

	/* MADV_DONTNEED on MAP_SHARED file mapping preserves underlying data */
	fd = make_temp_file(ps, fpath, sizeof(fpath));
	ASSERT_GE(fd, 0);
	shmap = mmap(NULL, ps, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	ASSERT_NE(shmap, MAP_FAILED);
	memset(shmap, 0xBB, ps);
	ASSERT_EQ(msync(shmap, ps, MS_SYNC), 0);
	ASSERT_EQ(madvise(shmap, ps, MADV_DONTNEED), 0);
	EXPECT_EQ(shmap[0], 0xBB);
	EXPECT_EQ(shmap[ps - 1], 0xBB);

	/* MADV_FREE on MAP_SHARED file mapping is rejected with EINVAL */
	errno = 0;
	EXPECT_EQ(madvise(shmap, ps, MADV_FREE), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Unaligned address -> EINVAL */
	errno = 0;
	EXPECT_EQ(madvise(anon + 1, ps, MADV_NORMAL), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Invalid advice -> EINVAL */
	errno = 0;
	EXPECT_EQ(madvise(anon, ps, 0x7fff), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Unmapped range -> ENOMEM */
	ASSERT_EQ(munmap(anon + ps, ps), 0);
	errno = 0;
	EXPECT_EQ(madvise(anon, 2 * ps, MADV_DONTNEED), -1);
	EXPECT_EQ(errno, ENOMEM);

	EXPECT_EQ(munmap(anon, ps), 0);
	EXPECT_EQ(munmap(shmap, ps), 0);
	close(fd);
	unlink(fpath);
}

TEST_HARNESS_MAIN
