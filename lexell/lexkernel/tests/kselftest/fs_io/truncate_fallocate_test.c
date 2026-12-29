// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for truncate(2), ftruncate(2), and fallocate(2)
 * across VFS (/tmp) and ext4 (/mnt).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_truncate
#define SYS_truncate 76
#endif
#ifndef SYS_ftruncate
#define SYS_ftruncate 77
#endif
#ifndef SYS_fallocate
#define SYS_fallocate 285
#endif

#ifndef FALLOC_FL_KEEP_SIZE
#define FALLOC_FL_KEEP_SIZE 0x01
#endif
#ifndef FALLOC_FL_PUNCH_HOLE
#define FALLOC_FL_PUNCH_HOLE 0x02
#endif
#ifndef FALLOC_FL_ZERO_RANGE
#define FALLOC_FL_ZERO_RANGE 0x10
#endif

static int raw_truncate(const char *path, off_t length)
{
	return (int)syscall(SYS_truncate, path, length);
}

static int raw_ftruncate(int fd, off_t length)
{
	return (int)syscall(SYS_ftruncate, fd, length);
}

static int raw_fallocate(int fd, int mode, off_t offset, off_t len)
{
	return (int)syscall(SYS_fallocate, fd, mode, offset, len);
}

FIXTURE(trunc_fs)
{
	char base[PATH_MAX];
	int dfd;
};

FIXTURE_VARIANT(trunc_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(trunc_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(trunc_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(trunc_fs)
{
	snprintf(self->base, sizeof(self->base), "%s/ksft_trunc.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);
}

FIXTURE_TEARDOWN(trunc_fs)
{
	unlinkat(self->dfd, "f", 0);
	unlinkat(self->dfd, "falloc", 0);
	unlinkat(self->dfd, "sub", AT_REMOVEDIR);
	if (self->dfd >= 0)
		close(self->dfd);
	rmdir(self->base);
}

TEST_F(trunc_fs, truncate_and_ftruncate_grow_shrink)
{
	char path[PATH_MAX], buf[32];
	struct stat st;
	int fd;

	snprintf(path, sizeof(path), "%s/f", self->base);
	fd = open(path, O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(write(fd, "HELLO", 5), 5);

	/* Grow with ftruncate -> zero-filled, fd offset unchanged */
	EXPECT_EQ(raw_ftruncate(fd, 10), 0);
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 5);
	ASSERT_EQ(fstat(fd, &st), 0);
	EXPECT_EQ(st.st_size, 10);

	memset(buf, 0x55, sizeof(buf));
	EXPECT_EQ(pread(fd, buf, 10, 0), 10);
	EXPECT_EQ(memcmp(buf, "HELLO\0\0\0\0\0", 10), 0);

	/* Shrink with truncate -> preserves prefix, fd offset unchanged */
	EXPECT_EQ(raw_truncate(path, 3), 0);
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 5);
	ASSERT_EQ(fstat(fd, &st), 0);
	EXPECT_EQ(st.st_size, 3);

	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(pread(fd, buf, 10, 0), 3);
	EXPECT_STREQ(buf, "HEL");

	/* Shrink to 0 and grow again */
	EXPECT_EQ(raw_ftruncate(fd, 0), 0);
	ASSERT_EQ(fstat(fd, &st), 0);
	EXPECT_EQ(st.st_size, 0);
	EXPECT_EQ(raw_truncate(path, 4), 0);
	memset(buf, 0x55, sizeof(buf));
	EXPECT_EQ(pread(fd, buf, 4, 0), 4);
	EXPECT_EQ(memcmp(buf, "\0\0\0\0", 4), 0);

	close(fd);
}

TEST_F(trunc_fs, fallocate_modes_and_preservation)
{
	char buf[32];
	struct stat st;
	int fd;

	fd = openat(self->dfd, "falloc", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);

	/* mode=0 extends empty file and zero-fills */
	EXPECT_EQ(raw_fallocate(fd, 0, 0, 12), 0);
	ASSERT_EQ(fstat(fd, &st), 0);
	EXPECT_EQ(st.st_size, 12);
	memset(buf, 0x55, sizeof(buf));
	EXPECT_EQ(pread(fd, buf, 12, 0), 12);
	for (int i = 0; i < 12; i++)
		EXPECT_EQ(buf[i], 0);

	/* Write pattern and verify fallocate(mode=0) smaller range does NOT shrink or overwrite */
	ASSERT_EQ(pwrite(fd, "0123456789AB", 12, 0), 12);
	EXPECT_EQ(raw_fallocate(fd, 0, 2, 4), 0);
	ASSERT_EQ(fstat(fd, &st), 0);
	EXPECT_EQ(st.st_size, 12);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(pread(fd, buf, 12, 0), 12);
	EXPECT_STREQ(buf, "0123456789AB");

	/* FALLOC_FL_KEEP_SIZE does not increase st_size */
	EXPECT_EQ(raw_fallocate(fd, FALLOC_FL_KEEP_SIZE, 12, 16), 0);
	ASSERT_EQ(fstat(fd, &st), 0);
	EXPECT_EQ(st.st_size, 12);

	/* FALLOC_FL_PUNCH_HOLE | FALLOC_FL_KEEP_SIZE zeroes range without shrinking */
	EXPECT_EQ(raw_fallocate(fd, FALLOC_FL_PUNCH_HOLE | FALLOC_FL_KEEP_SIZE, 4, 4), 0);
	ASSERT_EQ(fstat(fd, &st), 0);
	EXPECT_EQ(st.st_size, 12);
	memset(buf, 0x55, sizeof(buf));
	EXPECT_EQ(pread(fd, buf, 12, 0), 12);
	EXPECT_EQ(memcmp(buf, "0123\0\0\0\0" "89AB", 12), 0);

	/* FALLOC_FL_ZERO_RANGE zeroes range */
	EXPECT_EQ(raw_fallocate(fd, FALLOC_FL_ZERO_RANGE, 1, 2), 0);
	memset(buf, 0x55, sizeof(buf));
	EXPECT_EQ(pread(fd, buf, 12, 0), 12);
	EXPECT_EQ(memcmp(buf, "0\0\0" "3\0\0\0\0" "89AB", 12), 0);

	close(fd);
}

TEST_F(trunc_fs, error_handling)
{
	char path[PATH_MAX], dirp[PATH_MAX], miss[PATH_MAX], notdir[PATH_MAX];
	int fd, fd_ro, pfd[2];

	snprintf(path, sizeof(path), "%s/f", self->base);
	snprintf(dirp, sizeof(dirp), "%s/sub", self->base);
	snprintf(miss, sizeof(miss), "%s/no_such", self->base);
	snprintf(notdir, sizeof(notdir), "%s/f/child", self->base);

	fd = open(path, O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(write(fd, "abc", 3), 3);
	fd_ro = open(path, O_RDONLY, 0);
	ASSERT_GE(fd_ro, 0);
	ASSERT_EQ(mkdir(dirp, 0755), 0);
	ASSERT_EQ(pipe(pfd), 0);

	/* ftruncate errors */
	errno = 0;
	EXPECT_EQ(raw_ftruncate(-1, 0), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_ftruncate(fd_ro, 1), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_ftruncate(fd, -1), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_ftruncate(pfd[1], 1), -1);
	EXPECT_EQ(errno, EINVAL);

	/* truncate errors */
	errno = 0;
	EXPECT_EQ(raw_truncate(dirp, 0), -1);
	EXPECT_EQ(errno, EISDIR);
	errno = 0;
	EXPECT_EQ(raw_truncate(miss, 0), -1);
	EXPECT_EQ(errno, ENOENT);
	errno = 0;
	EXPECT_EQ(raw_truncate(notdir, 0), -1);
	EXPECT_EQ(errno, ENOTDIR);
	errno = 0;
	EXPECT_EQ(raw_truncate(path, -1), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_truncate(NULL, 0), -1);
	EXPECT_EQ(errno, EFAULT);

	/* fallocate errors */
	errno = 0;
	EXPECT_EQ(raw_fallocate(-1, 0, 0, 4), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_fallocate(fd_ro, 0, 0, 4), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_fallocate(fd, 0, -1, 4), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_fallocate(fd, 0, 0, 0), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_fallocate(fd, 0, 0, -4), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_fallocate(fd, FALLOC_FL_PUNCH_HOLE, 0, 4), -1);
	EXPECT_EQ(errno, EOPNOTSUPP);
	errno = 0;
	EXPECT_EQ(raw_fallocate(fd, 0x1000, 0, 4), -1);
	EXPECT_EQ(errno, EOPNOTSUPP);
	errno = 0;
	EXPECT_EQ(raw_fallocate(pfd[1], 0, 0, 4), -1);
	EXPECT_EQ(errno, ESPIPE);

	close(pfd[0]);
	close(pfd[1]);
	close(fd_ro);
	close(fd);
}

TEST_HARNESS_MAIN
