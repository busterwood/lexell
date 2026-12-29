// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for access(2), faccessat(2), and faccessat2(2)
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

#ifndef SYS_access
#define SYS_access 21
#endif
#ifndef SYS_faccessat
#define SYS_faccessat 269
#endif
#ifndef SYS_faccessat2
#define SYS_faccessat2 439
#endif

#ifndef AT_EACCESS
#define AT_EACCESS 0x200
#endif
#ifndef AT_SYMLINK_NOFOLLOW
#define AT_SYMLINK_NOFOLLOW 0x100
#endif
#ifndef AT_EMPTY_PATH
#define AT_EMPTY_PATH 0x1000
#endif

static int raw_access(const char *path, int mode)
{
	return (int)syscall(SYS_access, path, mode);
}

static int raw_faccessat(int dirfd, const char *path, int mode)
{
	return (int)syscall(SYS_faccessat, dirfd, path, mode);
}

static int raw_faccessat2(int dirfd, const char *path, int mode, int flags)
{
	return (int)syscall(SYS_faccessat2, dirfd, path, mode, flags);
}

FIXTURE(access_fs)
{
	char base[PATH_MAX];
	int dfd;
};

FIXTURE_VARIANT(access_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(access_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(access_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(access_fs)
{
	snprintf(self->base, sizeof(self->base), "%s/ksft_acc.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);

	int fd = openat(self->dfd, "rw_file", O_CREAT | O_RDWR, 0644);
	ASSERT_GE(fd, 0);
	fchmod(fd, 0644);
	close(fd);

	fd = openat(self->dfd, "exec_file", O_CREAT | O_RDWR, 0755);
	ASSERT_GE(fd, 0);
	fchmod(fd, 0755);
	close(fd);

	ASSERT_EQ(mkdirat(self->dfd, "sub", 0755), 0);
	ASSERT_EQ(symlinkat("rw_file", self->dfd, "sym_rw"), 0);
	ASSERT_EQ(symlinkat("no_such_target", self->dfd, "sym_dangling"), 0);
}

FIXTURE_TEARDOWN(access_fs)
{
	unlinkat(self->dfd, "rw_file", 0);
	unlinkat(self->dfd, "exec_file", 0);
	unlinkat(self->dfd, "sym_rw", 0);
	unlinkat(self->dfd, "sym_dangling", 0);
	unlinkat(self->dfd, "sub", AT_REMOVEDIR);
	if (self->dfd >= 0)
		close(self->dfd);
	rmdir(self->base);
}

TEST_F(access_fs, basic_modes)
{
	char p_rw[PATH_MAX], p_exec[PATH_MAX], p_sub[PATH_MAX];

	snprintf(p_rw, sizeof(p_rw), "%s/rw_file", self->base);
	snprintf(p_exec, sizeof(p_exec), "%s/exec_file", self->base);
	snprintf(p_sub, sizeof(p_sub), "%s/sub", self->base);

	/* 0644 file: F_OK, R_OK, W_OK, R_OK|W_OK pass; X_OK -> EACCES even as root */
	EXPECT_EQ(raw_access(p_rw, F_OK), 0);
	EXPECT_EQ(raw_access(p_rw, R_OK | W_OK), 0);
	errno = 0;
	EXPECT_EQ(raw_access(p_rw, X_OK), -1);
	EXPECT_EQ(errno, EACCES);
	errno = 0;
	EXPECT_EQ(raw_access(p_rw, R_OK | X_OK), -1);
	EXPECT_EQ(errno, EACCES);

	/* 0755 file: F_OK|R_OK|W_OK|X_OK pass */
	EXPECT_EQ(raw_access(p_exec, F_OK | R_OK | W_OK | X_OK), 0);

	/* 0755 dir: F_OK|R_OK|W_OK|X_OK pass */
	EXPECT_EQ(raw_access(p_sub, F_OK | R_OK | W_OK | X_OK), 0);

	/* faccessat mirrors access */
	EXPECT_EQ(raw_faccessat(self->dfd, "rw_file", R_OK | W_OK), 0);
	errno = 0;
	EXPECT_EQ(raw_faccessat(self->dfd, "rw_file", X_OK), -1);
	EXPECT_EQ(errno, EACCES);
	EXPECT_EQ(raw_faccessat(self->dfd, "exec_file", X_OK), 0);
}

TEST_F(access_fs, faccessat2_flags)
{
	int fd;

	errno = 0;
	if (raw_faccessat2(self->dfd, "rw_file", F_OK, 0) == -1 && errno == ENOSYS)
		SKIP(return, "faccessat2 returned ENOSYS");

	EXPECT_EQ(raw_faccessat2(self->dfd, "rw_file", R_OK | W_OK, 0), 0);
	EXPECT_EQ(raw_faccessat2(self->dfd, "rw_file", R_OK | W_OK, AT_EACCESS), 0);
	errno = 0;
	EXPECT_EQ(raw_faccessat2(self->dfd, "rw_file", X_OK, AT_EACCESS), -1);
	EXPECT_EQ(errno, EACCES);

	/* Symlink resolution vs AT_SYMLINK_NOFOLLOW */
	EXPECT_EQ(raw_faccessat2(self->dfd, "sym_rw", F_OK, 0), 0);
	EXPECT_EQ(raw_faccessat2(self->dfd, "sym_rw", F_OK, AT_SYMLINK_NOFOLLOW), 0);
	errno = 0;
	EXPECT_EQ(raw_faccessat2(self->dfd, "sym_dangling", F_OK, 0), -1);
	EXPECT_EQ(errno, ENOENT);
	EXPECT_EQ(raw_faccessat2(self->dfd, "sym_dangling", F_OK, AT_SYMLINK_NOFOLLOW), 0);

	/* AT_EMPTY_PATH */
	fd = openat(self->dfd, "rw_file", O_RDONLY);
	ASSERT_GE(fd, 0);
	errno = 0;
	EXPECT_EQ(raw_faccessat2(fd, "", F_OK, 0), -1);
	EXPECT_EQ(errno, ENOENT);
	EXPECT_EQ(raw_faccessat2(fd, "", F_OK | R_OK, AT_EMPTY_PATH), 0);
	close(fd);

	/* Invalid flags -> EINVAL */
	errno = 0;
	EXPECT_EQ(raw_faccessat2(self->dfd, "rw_file", F_OK, 0x8000), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_faccessat2(self->dfd, "rw_file", F_OK, 0x1), -1);
	EXPECT_EQ(errno, EINVAL);
}

TEST_F(access_fs, invalid_mode_and_errnos)
{
	char p_rw[PATH_MAX], p_missing[PATH_MAX], p_notdir[PATH_MAX];
	int fd;

	snprintf(p_rw, sizeof(p_rw), "%s/rw_file", self->base);
	snprintf(p_missing, sizeof(p_missing), "%s/no_such", self->base);
	snprintf(p_notdir, sizeof(p_notdir), "%s/rw_file/child", self->base);

	/* Invalid mode bits -> EINVAL */
	errno = 0;
	EXPECT_EQ(raw_access(p_rw, 0x10), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_faccessat(self->dfd, "rw_file", ~0), -1);
	EXPECT_EQ(errno, EINVAL);
	if (!(raw_faccessat2(self->dfd, "rw_file", F_OK, 0) == -1 && errno == ENOSYS)) {
		errno = 0;
		EXPECT_EQ(raw_faccessat2(self->dfd, "rw_file", 0x10, 0), -1);
		EXPECT_EQ(errno, EINVAL);
	}

	/* Missing path -> ENOENT */
	errno = 0;
	EXPECT_EQ(raw_access(p_missing, F_OK), -1);
	EXPECT_EQ(errno, ENOENT);
	errno = 0;
	EXPECT_EQ(raw_faccessat(self->dfd, "no_such", F_OK), -1);
	EXPECT_EQ(errno, ENOENT);

	/* Bad dirfd -> EBADF, non-dir dirfd -> ENOTDIR, abs path ignores bad dirfd */
	EXPECT_EQ(raw_faccessat(9999, p_rw, F_OK), 0);
	errno = 0;
	EXPECT_EQ(raw_faccessat(9999, "rw_file", F_OK), -1);
	EXPECT_EQ(errno, EBADF);

	fd = openat(self->dfd, "rw_file", O_RDONLY);
	ASSERT_GE(fd, 0);
	errno = 0;
	EXPECT_EQ(raw_faccessat(fd, "child", F_OK), -1);
	EXPECT_EQ(errno, ENOTDIR);
	close(fd);

	errno = 0;
	EXPECT_EQ(raw_access(p_notdir, F_OK), -1);
	EXPECT_EQ(errno, ENOTDIR);

	/* NULL path -> EFAULT */
	errno = 0;
	EXPECT_EQ(raw_access(NULL, F_OK), -1);
	EXPECT_EQ(errno, EFAULT);
	errno = 0;
	EXPECT_EQ(raw_faccessat(self->dfd, NULL, F_OK), -1);
	EXPECT_EQ(errno, EFAULT);
}

TEST_HARNESS_MAIN
