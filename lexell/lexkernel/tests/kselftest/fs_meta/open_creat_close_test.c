// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for open(2), openat(2), creat(2), and close(2)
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

#ifndef SYS_open
#define SYS_open 2
#endif
#ifndef SYS_close
#define SYS_close 3
#endif
#ifndef SYS_creat
#define SYS_creat 85
#endif
#ifndef SYS_openat
#define SYS_openat 257
#endif

static int raw_open(const char *path, int flags, mode_t mode)
{
	return (int)syscall(SYS_open, path, flags, mode);
}

static int raw_openat(int dirfd, const char *path, int flags, mode_t mode)
{
	return (int)syscall(SYS_openat, dirfd, path, flags, mode);
}

static int raw_creat(const char *path, mode_t mode)
{
	return (int)syscall(SYS_creat, path, mode);
}

static int raw_close(int fd)
{
	return (int)syscall(SYS_close, fd);
}

FIXTURE(open_fs)
{
	char base[PATH_MAX];
	int dfd;
};

FIXTURE_VARIANT(open_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(open_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(open_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(open_fs)
{
	snprintf(self->base, sizeof(self->base), "%s/ksft_open.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = raw_open(self->base, O_RDONLY | O_DIRECTORY, 0);
	ASSERT_GE(self->dfd, 0);
}

FIXTURE_TEARDOWN(open_fs)
{
	char cmd_path[PATH_MAX];
	const char *names[] = {
		"f1", "f2", "creat_f", "trunc_f", "app_f",
		"sym_f", "sym_d", "dangling", "sub", "cloexec_f"
	};
	for (size_t i = 0; i < ARRAY_SIZE(names); i++) {
		snprintf(cmd_path, sizeof(cmd_path), "%s/%s", self->base, names[i]);
		unlink(cmd_path);
		rmdir(cmd_path);
	}
	if (self->dfd >= 0)
		raw_close(self->dfd);
	rmdir(self->base);
}

TEST_F(open_fs, open_creat_excl_trunc_append)
{
	char p1[PATH_MAX], p2[PATH_MAX];
	char buf[32];
	int fd;

	snprintf(p1, sizeof(p1), "%s/f1", self->base);
	snprintf(p2, sizeof(p2), "%s/trunc_f", self->base);

	/* open(O_CREAT|O_EXCL) creates new file, second attempt -> EEXIST */
	fd = raw_open(p1, O_CREAT | O_EXCL | O_RDWR, 0644);
	ASSERT_GE(fd, 0);
	EXPECT_EQ(write(fd, "abc", 3), 3);
	EXPECT_EQ(raw_close(fd), 0);

	errno = 0;
	EXPECT_EQ(raw_open(p1, O_CREAT | O_EXCL | O_RDWR, 0644), -1);
	EXPECT_EQ(errno, EEXIST);

	/* openat(AT_FDCWD) and dirfd with O_TRUNC */
	fd = raw_openat(AT_FDCWD, p2, O_CREAT | O_WRONLY, 0644);
	ASSERT_GE(fd, 0);
	EXPECT_EQ(write(fd, "hello world", 11), 11);
	EXPECT_EQ(raw_close(fd), 0);

	fd = raw_openat(self->dfd, "trunc_f", O_RDWR | O_TRUNC, 0);
	ASSERT_GE(fd, 0);
	EXPECT_EQ(read(fd, buf, sizeof(buf)), 0);
	EXPECT_EQ(write(fd, "hi", 2), 2);
	EXPECT_EQ(raw_close(fd), 0);

	/* O_APPEND appends even after lseek(0) */
	fd = raw_openat(self->dfd, "trunc_f", O_RDWR | O_APPEND, 0);
	ASSERT_GE(fd, 0);
	EXPECT_EQ(lseek(fd, 0, SEEK_SET), 0);
	EXPECT_EQ(write(fd, "!", 1), 1);
	EXPECT_EQ(lseek(fd, 0, SEEK_SET), 0);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(read(fd, buf, sizeof(buf)), 3);
	EXPECT_STREQ(buf, "hi!");
	EXPECT_EQ(raw_close(fd), 0);
}

TEST_F(open_fs, creat_semantics)
{
	char p[PATH_MAX], dirp[PATH_MAX];
	char buf[16];
	int fd;
	struct stat st;

	snprintf(p, sizeof(p), "%s/creat_f", self->base);
	snprintf(dirp, sizeof(dirp), "%s/sub", self->base);
	ASSERT_EQ(mkdir(dirp, 0755), 0);

	/* SYS_creat creates file as O_WRONLY|O_CREAT|O_TRUNC */
	fd = raw_creat(p, 0640);
	ASSERT_GE(fd, 0);
	EXPECT_EQ(write(fd, "123456", 6), 6);
	errno = 0;
	EXPECT_EQ(read(fd, buf, sizeof(buf)), -1);
	EXPECT_EQ(errno, EBADF);
	EXPECT_EQ(raw_close(fd), 0);

	/* SYS_creat on existing file truncates to 0 */
	fd = raw_creat(p, 0640);
	ASSERT_GE(fd, 0);
	EXPECT_EQ(fstat(fd, &st), 0);
	EXPECT_EQ(st.st_size, 0);
	EXPECT_EQ(raw_close(fd), 0);

	/* SYS_creat on existing directory -> EISDIR */
	errno = 0;
	EXPECT_EQ(raw_creat(dirp, 0644), -1);
	EXPECT_EQ(errno, EISDIR);
}

TEST_F(open_fs, directory_nofollow_cloexec)
{
	char fp[PATH_MAX], dp[PATH_MAX], symf[PATH_MAX], symd[PATH_MAX], dang[PATH_MAX];
	int fd;

	snprintf(fp, sizeof(fp), "%s/f1", self->base);
	snprintf(dp, sizeof(dp), "%s/sub", self->base);
	snprintf(symf, sizeof(symf), "%s/sym_f", self->base);
	snprintf(symd, sizeof(symd), "%s/sym_d", self->base);
	snprintf(dang, sizeof(dang), "%s/dangling", self->base);

	fd = raw_openat(self->dfd, "f1", O_CREAT | O_RDWR, 0644);
	ASSERT_GE(fd, 0);
	EXPECT_EQ(raw_close(fd), 0);
	ASSERT_EQ(mkdir(dp, 0755), 0);
	ASSERT_EQ(symlink("f1", symf), 0);
	ASSERT_EQ(symlink("sub", symd), 0);
	ASSERT_EQ(symlink("missing_target", dang), 0);

	/* O_DIRECTORY on dir succeeds, on file -> ENOTDIR */
	fd = raw_openat(self->dfd, "sub", O_RDONLY | O_DIRECTORY, 0);
	ASSERT_GE(fd, 0);
	EXPECT_EQ(raw_close(fd), 0);

	errno = 0;
	EXPECT_EQ(raw_openat(self->dfd, "f1", O_RDONLY | O_DIRECTORY, 0), -1);
	EXPECT_EQ(errno, ENOTDIR);

	/* O_NOFOLLOW on symlink -> ELOOP (both file and dir symlinks) */
	errno = 0;
	EXPECT_EQ(raw_openat(self->dfd, "sym_f", O_RDONLY | O_NOFOLLOW, 0), -1);
	EXPECT_EQ(errno, ELOOP);

	errno = 0;
	EXPECT_EQ(raw_openat(self->dfd, "sym_d", O_RDONLY | O_NOFOLLOW | O_DIRECTORY, 0), -1);
	EXPECT_EQ(errno, ELOOP);

	/* O_CREAT|O_EXCL on dangling symlink -> EEXIST */
	errno = 0;
	EXPECT_EQ(raw_openat(self->dfd, "dangling", O_CREAT | O_EXCL | O_RDWR, 0644), -1);
	EXPECT_EQ(errno, EEXIST);

	/* O_CLOEXEC sets FD_CLOEXEC; without it FD_CLOEXEC is 0 */
	fd = raw_openat(self->dfd, "f1", O_RDONLY | O_CLOEXEC, 0);
	ASSERT_GE(fd, 0);
	EXPECT_EQ(fcntl(fd, F_GETFD) & FD_CLOEXEC, FD_CLOEXEC);
	EXPECT_EQ(raw_close(fd), 0);

	fd = raw_openat(self->dfd, "f1", O_RDONLY, 0);
	ASSERT_GE(fd, 0);
	EXPECT_EQ(fcntl(fd, F_GETFD) & FD_CLOEXEC, 0);
	EXPECT_EQ(raw_close(fd), 0);

	/* open(dir, O_WRONLY) / open(dir, O_RDWR) -> EISDIR */
	errno = 0;
	EXPECT_EQ(raw_open(dp, O_WRONLY, 0), -1);
	EXPECT_EQ(errno, EISDIR);
	errno = 0;
	EXPECT_EQ(raw_open(dp, O_RDWR, 0), -1);
	EXPECT_EQ(errno, EISDIR);
}

TEST_F(open_fs, dirfd_and_errnos)
{
	char fp[PATH_MAX], nested[PATH_MAX];
	int fd, ffd;

	snprintf(fp, sizeof(fp), "%s/f1", self->base);
	snprintf(nested, sizeof(nested), "%s/f1/child", self->base);

	ffd = raw_open(fp, O_CREAT | O_RDWR, 0644);
	ASSERT_GE(ffd, 0);

	/* Absolute path ignores invalid dirfd */
	fd = raw_openat(9999, fp, O_RDONLY, 0);
	ASSERT_GE(fd, 0);
	EXPECT_EQ(raw_close(fd), 0);

	/* Relative path with bad dirfd -> EBADF */
	errno = 0;
	EXPECT_EQ(raw_openat(9999, "f1", O_RDONLY, 0), -1);
	EXPECT_EQ(errno, EBADF);

	/* Relative path with non-dir fd -> ENOTDIR */
	errno = 0;
	EXPECT_EQ(raw_openat(ffd, "child", O_RDONLY, 0), -1);
	EXPECT_EQ(errno, ENOTDIR);

	/* Traversal through regular file -> ENOTDIR */
	errno = 0;
	EXPECT_EQ(raw_open(nested, O_RDONLY, 0), -1);
	EXPECT_EQ(errno, ENOTDIR);

	/* Missing file / empty path -> ENOENT, NULL -> EFAULT */
	errno = 0;
	EXPECT_EQ(raw_openat(self->dfd, "does_not_exist", O_RDONLY, 0), -1);
	EXPECT_EQ(errno, ENOENT);
	errno = 0;
	EXPECT_EQ(raw_openat(self->dfd, "", O_RDONLY, 0), -1);
	EXPECT_EQ(errno, ENOENT);
	errno = 0;
	EXPECT_EQ(raw_openat(self->dfd, NULL, O_RDONLY, 0), -1);
	EXPECT_EQ(errno, EFAULT);

	/* close valid -> 0, double close -> EBADF, close(-1) -> EBADF */
	EXPECT_EQ(raw_close(ffd), 0);
	errno = 0;
	EXPECT_EQ(raw_close(ffd), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_close(-1), -1);
	EXPECT_EQ(errno, EBADF);
}

TEST_HARNESS_MAIN
