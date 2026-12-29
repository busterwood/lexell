// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for read(2), write(2), pread64(2), and pwrite64(2)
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

#ifndef SYS_read
#define SYS_read 0
#endif
#ifndef SYS_write
#define SYS_write 1
#endif
#ifndef SYS_pread64
#define SYS_pread64 17
#endif
#ifndef SYS_pwrite64
#define SYS_pwrite64 18
#endif

static ssize_t raw_read(int fd, void *buf, size_t count)
{
	return (ssize_t)syscall(SYS_read, fd, buf, count);
}

static ssize_t raw_write(int fd, const void *buf, size_t count)
{
	return (ssize_t)syscall(SYS_write, fd, buf, count);
}

static ssize_t raw_pread64(int fd, void *buf, size_t count, off_t offset)
{
	return (ssize_t)syscall(SYS_pread64, fd, buf, count, offset);
}

static ssize_t raw_pwrite64(int fd, const void *buf, size_t count, off_t offset)
{
	return (ssize_t)syscall(SYS_pwrite64, fd, buf, count, offset);
}

FIXTURE(rw_fs)
{
	char base[PATH_MAX];
	int dfd;
};

FIXTURE_VARIANT(rw_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(rw_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(rw_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(rw_fs)
{
	snprintf(self->base, sizeof(self->base), "%s/ksft_rw.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);
}

FIXTURE_TEARDOWN(rw_fs)
{
	const char *names[] = { "reg", "app", "hole", "zero" };
	for (size_t i = 0; i < ARRAY_SIZE(names); i++)
		unlinkat(self->dfd, names[i], 0);
	if (self->dfd >= 0)
		close(self->dfd);
	rmdir(self->base);
}

TEST_F(rw_fs, read_write_offset_and_eof)
{
	char buf[32];
	int fd;

	fd = openat(self->dfd, "reg", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);

	/* 0-byte write and read */
	EXPECT_EQ(raw_write(fd, "x", 0), 0);
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 0);
	EXPECT_EQ(raw_read(fd, buf, 0), 0);
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 0);

	/* Sequential write advances offset */
	EXPECT_EQ(raw_write(fd, "hello ", 6), 6);
	EXPECT_EQ(raw_write(fd, "world", 5), 5);
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 11);

	/* Read at EOF returns 0 */
	EXPECT_EQ(raw_read(fd, buf, sizeof(buf)), 0);

	/* Rewind and partial reads */
	ASSERT_EQ(lseek(fd, 0, SEEK_SET), 0);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(raw_read(fd, buf, 5), 5);
	EXPECT_STREQ(buf, "hello");
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 5);

	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(raw_read(fd, buf, sizeof(buf)), 6);
	EXPECT_STREQ(buf, " world");
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 11);

	close(fd);
}

TEST_F(rw_fs, pread64_pwrite64_offset_preservation)
{
	char buf[32];
	int fd;

	fd = openat(self->dfd, "reg", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(raw_write(fd, "0123456789", 10), 10);
	ASSERT_EQ(lseek(fd, 3, SEEK_SET), 3);

	/* pread64 reads from given offset without changing fd offset */
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(raw_pread64(fd, buf, 4, 5), 4);
	EXPECT_STREQ(buf, "5678");
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 3);

	/* pwrite64 writes at given offset without changing fd offset */
	EXPECT_EQ(raw_pwrite64(fd, "ABCD", 4, 2), 4);
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 3);

	/* pwrite64 beyond EOF zero-fills gap */
	EXPECT_EQ(raw_pwrite64(fd, "Z", 1, 12), 1);
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 3);

	/* 0-byte pread64 / pwrite64 */
	EXPECT_EQ(raw_pread64(fd, buf, 0, 1), 0);
	EXPECT_EQ(raw_pwrite64(fd, "x", 0, 1), 0);
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 3);

	/* Verify entire contents: "01ABCD6789\0\0Z" */
	memset(buf, 0x5a, sizeof(buf));
	EXPECT_EQ(raw_pread64(fd, buf, 16, 0), 13);
	EXPECT_EQ(memcmp(buf, "01ABCD6789\0\0Z", 13), 0);

	/* pread64 past EOF returns 0 */
	EXPECT_EQ(raw_pread64(fd, buf, 8, 100), 0);

	close(fd);
}

TEST_F(rw_fs, o_append_behavior)
{
	char buf[32];
	int fd;

	fd = openat(self->dfd, "app", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(raw_write(fd, "ABCD", 4), 4);
	close(fd);

	fd = openat(self->dfd, "app", O_RDWR | O_APPEND, 0);
	ASSERT_GE(fd, 0);

	/* write ignores lseek(0) and appends at EOF */
	ASSERT_EQ(lseek(fd, 0, SEEK_SET), 0);
	EXPECT_EQ(raw_write(fd, "EF", 2), 2);
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 6);

	/* Linux pwrite64 on O_APPEND also appends at EOF regardless of offset */
	EXPECT_EQ(raw_pwrite64(fd, "GH", 2, 1), 2);

	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(raw_pread64(fd, buf, sizeof(buf), 0), 8);
	EXPECT_STREQ(buf, "ABCDEFGH");

	close(fd);
}

TEST_F(rw_fs, error_handling)
{
	char buf[16];
	int fd_ro, fd_wo, dfd2, pfd[2];

	fd_ro = openat(self->dfd, "reg", O_CREAT | O_RDONLY, 0644);
	ASSERT_GE(fd_ro, 0);
	fd_wo = openat(self->dfd, "reg", O_WRONLY, 0);
	ASSERT_GE(fd_wo, 0);

	/* Bad fd / wrong open mode -> EBADF */
	errno = 0;
	EXPECT_EQ(raw_read(-1, buf, 4), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_write(-1, "a", 1), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_pread64(-1, buf, 4, 0), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_pwrite64(-1, "a", 1, 0), -1);
	EXPECT_EQ(errno, EBADF);

	errno = 0;
	EXPECT_EQ(raw_write(fd_ro, "a", 1), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_pwrite64(fd_ro, "a", 1, 0), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_read(fd_wo, buf, 1), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_pread64(fd_wo, buf, 1, 0), -1);
	EXPECT_EQ(errno, EBADF);

	/* Negative offset on pread64/pwrite64 -> EINVAL */
	errno = 0;
	EXPECT_EQ(raw_pread64(fd_ro, buf, 1, -1), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_pwrite64(fd_wo, "a", 1, -5), -1);
	EXPECT_EQ(errno, EINVAL);

	/* EFAULT on bad user pointer */
	ASSERT_EQ(raw_write(fd_wo, "abcd", 4), 4);
	errno = 0;
	EXPECT_EQ(raw_read(fd_ro, (void *)0x10, 4), -1);
	EXPECT_EQ(errno, EFAULT);
	errno = 0;
	EXPECT_EQ(raw_write(fd_wo, (const void *)0x10, 4), -1);
	EXPECT_EQ(errno, EFAULT);
	errno = 0;
	EXPECT_EQ(raw_pread64(fd_ro, (void *)0x10, 4, 0), -1);
	EXPECT_EQ(errno, EFAULT);
	errno = 0;
	EXPECT_EQ(raw_pwrite64(fd_wo, (const void *)0x10, 4, 0), -1);
	EXPECT_EQ(errno, EFAULT);

	/* read on directory -> EISDIR */
	dfd2 = openat(self->dfd, ".", O_RDONLY | O_DIRECTORY);
	ASSERT_GE(dfd2, 0);
	errno = 0;
	EXPECT_EQ(raw_read(dfd2, buf, 4), -1);
	EXPECT_EQ(errno, EISDIR);
	close(dfd2);

	/* pread64/pwrite64 on pipe -> ESPIPE */
	ASSERT_EQ(pipe(pfd), 0);
	ASSERT_EQ(raw_write(pfd[1], "hi", 2), 2);
	errno = 0;
	EXPECT_EQ(raw_pread64(pfd[0], buf, 2, 0), -1);
	EXPECT_EQ(errno, ESPIPE);
	errno = 0;
	EXPECT_EQ(raw_pwrite64(pfd[1], "hi", 2, 0), -1);
	EXPECT_EQ(errno, ESPIPE);

	/* Regular read/write on pipe works */
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(raw_read(pfd[0], buf, 2), 2);
	EXPECT_STREQ(buf, "hi");

	close(pfd[0]);
	close(pfd[1]);
	close(fd_ro);
	close(fd_wo);
}

TEST_HARNESS_MAIN
