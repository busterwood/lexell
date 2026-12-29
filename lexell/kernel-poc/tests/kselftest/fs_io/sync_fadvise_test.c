// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for fsync(2), fdatasync(2), sync(2), syncfs(2),
 * sync_file_range(2), and fadvise64(2) across VFS (/tmp) and ext4 (/mnt).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_fsync
#define SYS_fsync 74
#endif
#ifndef SYS_fdatasync
#define SYS_fdatasync 75
#endif
#ifndef SYS_sync
#define SYS_sync 162
#endif
#ifndef SYS_fadvise64
#define SYS_fadvise64 221
#endif
#ifndef SYS_sync_file_range
#define SYS_sync_file_range 277
#endif
#ifndef SYS_syncfs
#define SYS_syncfs 306
#endif

#ifndef SYNC_FILE_RANGE_WAIT_BEFORE
#define SYNC_FILE_RANGE_WAIT_BEFORE 1
#endif
#ifndef SYNC_FILE_RANGE_WRITE
#define SYNC_FILE_RANGE_WRITE 2
#endif
#ifndef SYNC_FILE_RANGE_WAIT_AFTER
#define SYNC_FILE_RANGE_WAIT_AFTER 4
#endif

#ifndef POSIX_FADV_NORMAL
#define POSIX_FADV_NORMAL 0
#define POSIX_FADV_RANDOM 1
#define POSIX_FADV_SEQUENTIAL 2
#define POSIX_FADV_WILLNEED 3
#define POSIX_FADV_DONTNEED 4
#define POSIX_FADV_NOREUSE 5
#endif

static int raw_fsync(int fd)
{
	return (int)syscall(SYS_fsync, fd);
}

static int raw_fdatasync(int fd)
{
	return (int)syscall(SYS_fdatasync, fd);
}

static long raw_sync(void)
{
	return syscall(SYS_sync);
}

static int raw_syncfs(int fd)
{
	return (int)syscall(SYS_syncfs, fd);
}

static int raw_sync_file_range(int fd, off_t offset, off_t nbytes, unsigned int flags)
{
	return (int)syscall(SYS_sync_file_range, fd, offset, nbytes, flags);
}

static int raw_fadvise64(int fd, off_t offset, off_t len, int advice)
{
	return (int)syscall(SYS_fadvise64, fd, offset, len, advice);
}

FIXTURE(sync_fs)
{
	char base[PATH_MAX];
	int dfd;
};

FIXTURE_VARIANT(sync_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(sync_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(sync_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(sync_fs)
{
	snprintf(self->base, sizeof(self->base), "%s/ksft_sync.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);
}

FIXTURE_TEARDOWN(sync_fs)
{
	unlinkat(self->dfd, "f", 0);
	if (self->dfd >= 0)
		close(self->dfd);
	rmdir(self->base);
}

TEST_F(sync_fs, fsync_fdatasync_sync_syncfs)
{
	int fd, fd_ro, pfd[2], mfd;

	fd = openat(self->dfd, "f", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(write(fd, "syncdata", 8), 8);

	/* Regular file RW and RO, plus directory FD */
	EXPECT_EQ(raw_fsync(fd), 0);
	EXPECT_EQ(raw_fdatasync(fd), 0);
	EXPECT_EQ(raw_syncfs(fd), 0);
	EXPECT_EQ(raw_fsync(self->dfd), 0);
	EXPECT_EQ(raw_syncfs(self->dfd), 0);

	fd_ro = openat(self->dfd, "f", O_RDONLY, 0);
	ASSERT_GE(fd_ro, 0);
	EXPECT_EQ(raw_fsync(fd_ro), 0);
	EXPECT_EQ(raw_fdatasync(fd_ro), 0);

	/* sync() succeeds */
	EXPECT_EQ(raw_sync(), 0);

	/* memfd fsync */
	mfd = memfd_create("ksft_sync_mem", 0);
	if (mfd >= 0) {
		EXPECT_EQ(write(mfd, "x", 1), 1);
		EXPECT_EQ(raw_fsync(mfd), 0);
		EXPECT_EQ(raw_fdatasync(mfd), 0);
		close(mfd);
	}

	/* Pipe -> EINVAL on fsync / fdatasync */
	ASSERT_EQ(pipe(pfd), 0);
	errno = 0;
	EXPECT_EQ(raw_fsync(pfd[0]), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_fdatasync(pfd[1]), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Bad FDs -> EBADF */
	errno = 0;
	EXPECT_EQ(raw_fsync(-1), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_fdatasync(-1), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_syncfs(-1), -1);
	EXPECT_EQ(errno, EBADF);

	close(pfd[0]);
	close(pfd[1]);
	close(fd_ro);
	close(fd);
}

TEST_F(sync_fs, sync_file_range_and_fadvise64)
{
	int fd, pfd[2];
	const int advices[] = {
		POSIX_FADV_NORMAL,
		POSIX_FADV_RANDOM,
		POSIX_FADV_SEQUENTIAL,
		POSIX_FADV_WILLNEED,
		POSIX_FADV_DONTNEED,
		POSIX_FADV_NOREUSE,
	};

	fd = openat(self->dfd, "f", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(write(fd, "0123456789abcdef", 16), 16);

	/* sync_file_range valid calls */
	EXPECT_EQ(raw_sync_file_range(fd, 0, 0, 0), 0);
	EXPECT_EQ(raw_sync_file_range(fd, 0, 16,
		SYNC_FILE_RANGE_WAIT_BEFORE | SYNC_FILE_RANGE_WRITE | SYNC_FILE_RANGE_WAIT_AFTER), 0);

	/* sync_file_range errors */
	errno = 0;
	EXPECT_EQ(raw_sync_file_range(-1, 0, 4, 0), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_sync_file_range(fd, -1, 4, 0), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_sync_file_range(fd, 0, -1, 0), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_sync_file_range(fd, 0, 4, 0x100), -1);
	EXPECT_EQ(errno, EINVAL);

	/* fadvise64 valid advices */
	for (size_t i = 0; i < ARRAY_SIZE(advices); i++)
		EXPECT_EQ(raw_fadvise64(fd, 0, 16, advices[i]), 0);
	EXPECT_EQ(raw_fadvise64(fd, 4, 0, POSIX_FADV_WILLNEED), 0);

	/* fadvise64 errors */
	errno = 0;
	EXPECT_EQ(raw_fadvise64(-1, 0, 0, POSIX_FADV_NORMAL), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_fadvise64(fd, 0, 0, 99), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_fadvise64(fd, 0, -5, POSIX_FADV_NORMAL), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Pipe -> ESPIPE on sync_file_range and fadvise64 */
	ASSERT_EQ(pipe(pfd), 0);
	errno = 0;
	EXPECT_EQ(raw_sync_file_range(pfd[0], 0, 1, 0), -1);
	EXPECT_EQ(errno, ESPIPE);
	errno = 0;
	EXPECT_EQ(raw_fadvise64(pfd[0], 0, 0, POSIX_FADV_NORMAL), -1);
	EXPECT_EQ(errno, ESPIPE);

	close(pfd[0]);
	close(pfd[1]);
	close(fd);
}

TEST_HARNESS_MAIN
