// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for statfs(2), fstatfs(2), and all 12 xattr syscalls
 * (setxattr/lsetxattr/fsetxattr, getxattr/lgetxattr/fgetxattr,
 *  listxattr/llistxattr/flistxattr, removexattr/lremovexattr/fremovexattr)
 * across VFS (/tmp) and ext4 (/mnt).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/statfs.h>
#include <sys/syscall.h>
#include <sys/xattr.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_statfs
#define SYS_statfs 137
#endif
#ifndef SYS_fstatfs
#define SYS_fstatfs 138
#endif
#ifndef SYS_setxattr
#define SYS_setxattr 188
#endif
#ifndef SYS_lsetxattr
#define SYS_lsetxattr 189
#endif
#ifndef SYS_fsetxattr
#define SYS_fsetxattr 190
#endif
#ifndef SYS_getxattr
#define SYS_getxattr 191
#endif
#ifndef SYS_lgetxattr
#define SYS_lgetxattr 192
#endif
#ifndef SYS_fgetxattr
#define SYS_fgetxattr 193
#endif
#ifndef SYS_listxattr
#define SYS_listxattr 194
#endif
#ifndef SYS_llistxattr
#define SYS_llistxattr 195
#endif
#ifndef SYS_flistxattr
#define SYS_flistxattr 196
#endif
#ifndef SYS_removexattr
#define SYS_removexattr 197
#endif
#ifndef SYS_lremovexattr
#define SYS_lremovexattr 198
#endif
#ifndef SYS_fremovexattr
#define SYS_fremovexattr 199
#endif

static int raw_statfs(const char *path, struct statfs *buf)
{
	return (int)syscall(SYS_statfs, path, buf);
}

static int raw_fstatfs(int fd, struct statfs *buf)
{
	return (int)syscall(SYS_fstatfs, fd, buf);
}

static int raw_setxattr(const char *path, const char *name,
			const void *val, size_t size, int flags)
{
	return (int)syscall(SYS_setxattr, path, name, val, size, flags);
}

static int raw_lsetxattr(const char *path, const char *name,
			 const void *val, size_t size, int flags)
{
	return (int)syscall(SYS_lsetxattr, path, name, val, size, flags);
}

static int raw_fsetxattr(int fd, const char *name,
			 const void *val, size_t size, int flags)
{
	return (int)syscall(SYS_fsetxattr, fd, name, val, size, flags);
}

static ssize_t raw_getxattr(const char *path, const char *name,
			    void *val, size_t size)
{
	return (ssize_t)syscall(SYS_getxattr, path, name, val, size);
}

static ssize_t raw_lgetxattr(const char *path, const char *name,
			     void *val, size_t size)
{
	return (ssize_t)syscall(SYS_lgetxattr, path, name, val, size);
}

static ssize_t raw_fgetxattr(int fd, const char *name,
			     void *val, size_t size)
{
	return (ssize_t)syscall(SYS_fgetxattr, fd, name, val, size);
}

static ssize_t raw_listxattr(const char *path, char *list, size_t size)
{
	return (ssize_t)syscall(SYS_listxattr, path, list, size);
}

static ssize_t raw_llistxattr(const char *path, char *list, size_t size)
{
	return (ssize_t)syscall(SYS_llistxattr, path, list, size);
}

static ssize_t raw_flistxattr(int fd, char *list, size_t size)
{
	return (ssize_t)syscall(SYS_flistxattr, fd, list, size);
}

static int raw_removexattr(const char *path, const char *name)
{
	return (int)syscall(SYS_removexattr, path, name);
}

static int raw_lremovexattr(const char *path, const char *name)
{
	return (int)syscall(SYS_lremovexattr, path, name);
}

static int raw_fremovexattr(int fd, const char *name)
{
	return (int)syscall(SYS_fremovexattr, fd, name);
}

static bool list_contains(const char *list, ssize_t len, const char *name)
{
	for (const char *p = list; p < list + len; p += strlen(p) + 1) {
		if (strcmp(p, name) == 0)
			return true;
	}
	return false;
}

FIXTURE(sx_fs)
{
	char base[PATH_MAX];
	int dfd;
};

FIXTURE_VARIANT(sx_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(sx_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(sx_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(sx_fs)
{
	int fd;

	if (access(variant->prefix, W_OK | X_OK) != 0)
		SKIP(return, "prefix %s not writable (errno=%d)",
		     variant->prefix, errno);

	snprintf(self->base, sizeof(self->base), "%s/ksft_sx.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);

	fd = openat(self->dfd, "reg", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	close(fd);
	ASSERT_EQ(symlinkat("reg", self->dfd, "sym"), 0);
}

FIXTURE_TEARDOWN(sx_fs)
{
	if (self->dfd >= 0) {
		unlinkat(self->dfd, "sym", 0);
		unlinkat(self->dfd, "reg", 0);
		close(self->dfd);
		rmdir(self->base);
	}
}

TEST_F(sx_fs, statfs_and_fstatfs)
{
	char p_reg[PATH_MAX], p_bad[PATH_MAX];
	struct statfs sf_path, sf_fd;
	int fd;

	snprintf(p_reg, sizeof(p_reg), "%s/reg", self->base);

	ASSERT_EQ(raw_statfs(self->base, &sf_path), 0);
	ASSERT_EQ(raw_fstatfs(self->dfd, &sf_fd), 0);

	EXPECT_NE(sf_path.f_type, 0);
	EXPECT_EQ(sf_path.f_type, sf_fd.f_type);
	EXPECT_GT(sf_path.f_bsize, 0);
	EXPECT_EQ(sf_path.f_bsize, sf_fd.f_bsize);
	EXPECT_GE(sf_path.f_namelen, 128);
	EXPECT_GE(sf_path.f_blocks, sf_path.f_bfree);
	EXPECT_GE(sf_path.f_blocks, sf_path.f_bavail);

	fd = open(p_reg, O_RDONLY);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(raw_fstatfs(fd, &sf_fd), 0);
	EXPECT_EQ(sf_fd.f_type, sf_path.f_type);
	close(fd);

	/* Error cases */
	snprintf(p_bad, sizeof(p_bad), "%s/missing", self->base);
	errno = 0;
	EXPECT_EQ(raw_statfs(p_bad, &sf_path), -1);
	EXPECT_EQ(errno, ENOENT);

	snprintf(p_bad, sizeof(p_bad), "%s/reg/child", self->base);
	errno = 0;
	EXPECT_EQ(raw_statfs(p_bad, &sf_path), -1);
	EXPECT_EQ(errno, ENOTDIR);

	errno = 0;
	EXPECT_EQ(raw_fstatfs(-1, &sf_fd), -1);
	EXPECT_EQ(errno, EBADF);
}

TEST_F(sx_fs, xattr_all_12_syscalls)
{
	char p_reg[PATH_MAX], p_sym[PATH_MAX], val[64], list[256];
	ssize_t len, llen;
	int fd;

	snprintf(p_reg, sizeof(p_reg), "%s/reg", self->base);
	snprintf(p_sym, sizeof(p_sym), "%s/sym", self->base);

	/* Check whether filesystem supports user.* xattrs */
	if (raw_setxattr(p_reg, "user.probe", "v", 1, 0) < 0 &&
	    errno == EOPNOTSUPP) {
		SKIP(return, "user.* xattrs not supported on %s", variant->prefix);
	}
	ASSERT_EQ(raw_removexattr(p_reg, "user.probe"), 0);

	/* XATTR_REPLACE on absent attribute -> ENODATA */
	errno = 0;
	EXPECT_EQ(raw_setxattr(p_reg, "user.k1", "val1", 4, XATTR_REPLACE), -1);
	EXPECT_EQ(errno, ENODATA);

	/* XATTR_CREATE on absent succeeds; duplicate XATTR_CREATE -> EEXIST */
	ASSERT_EQ(raw_setxattr(p_reg, "user.k1", "val1", 4, XATTR_CREATE), 0);
	errno = 0;
	EXPECT_EQ(raw_setxattr(p_reg, "user.k1", "val2", 4, XATTR_CREATE), -1);
	EXPECT_EQ(errno, EEXIST);

	/* XATTR_REPLACE updates value */
	ASSERT_EQ(raw_setxattr(p_reg, "user.k1", "updated", 7, XATTR_REPLACE), 0);

	/* Size probe (len=0) returns 7; small buffer -> ERANGE; full buffer -> 7 */
	EXPECT_EQ(raw_getxattr(p_reg, "user.k1", NULL, 0), 7);
	errno = 0;
	EXPECT_EQ(raw_getxattr(p_reg, "user.k1", val, 3), -1);
	EXPECT_EQ(errno, ERANGE);

	memset(val, 0, sizeof(val));
	EXPECT_EQ(raw_getxattr(p_reg, "user.k1", val, sizeof(val)), 7);
	EXPECT_EQ(memcmp(val, "updated", 7), 0);

	/* fd-based fsetxattr / fgetxattr / flistxattr / fremovexattr */
	fd = open(p_reg, O_RDWR);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(raw_fsetxattr(fd, "user.k2", "fdval", 5, 0), 0);
	ASSERT_EQ(raw_fsetxattr(fd, "user.empty", "", 0, XATTR_CREATE), 0);

	memset(val, 0, sizeof(val));
	EXPECT_EQ(raw_fgetxattr(fd, "user.k2", val, sizeof(val)), 5);
	EXPECT_EQ(memcmp(val, "fdval", 5), 0);
	EXPECT_EQ(raw_fgetxattr(fd, "user.empty", val, sizeof(val)), 0);

	/* listxattr & flistxattr size probe, ERANGE, and NUL-separated entries */
	len = raw_listxattr(p_reg, NULL, 0);
	ASSERT_GT(len, 0);
	errno = 0;
	EXPECT_EQ(raw_listxattr(p_reg, list, 2), -1);
	EXPECT_EQ(errno, ERANGE);

	memset(list, 0, sizeof(list));
	llen = raw_flistxattr(fd, list, sizeof(list));
	EXPECT_EQ(llen, len);
	EXPECT_TRUE(list_contains(list, llen, "user.k1"));
	EXPECT_TRUE(list_contains(list, llen, "user.k2"));
	EXPECT_TRUE(list_contains(list, llen, "user.empty"));

	/* Symlink vs target difference for l*xattr vs *xattr */
	/* Path-following getxattr/listxattr on symlink sees target's attributes */
	memset(val, 0, sizeof(val));
	EXPECT_EQ(raw_getxattr(p_sym, "user.k1", val, sizeof(val)), 7);
	EXPECT_EQ(memcmp(val, "updated", 7), 0);

	/* lgetxattr/llistxattr on symlink does NOT follow to target */
	errno = 0;
	EXPECT_EQ(raw_lgetxattr(p_sym, "user.k1", val, sizeof(val)), -1);
	EXPECT_EQ(errno, ENODATA);

	llen = raw_llistxattr(p_sym, list, sizeof(list));
	ASSERT_GE(llen, 0);
	EXPECT_FALSE(list_contains(list, llen, "user.k1"));

	/* lsetxattr on regular file works directly */
	ASSERT_EQ(raw_lsetxattr(p_reg, "user.lreg", "123", 3, 0), 0);
	memset(val, 0, sizeof(val));
	EXPECT_EQ(raw_lgetxattr(p_reg, "user.lreg", val, sizeof(val)), 3);
	EXPECT_EQ(memcmp(val, "123", 3), 0);

	/* lremovexattr on symlink does NOT remove target's user.k1 */
	EXPECT_EQ(raw_lremovexattr(p_sym, "user.k1"), -1);
	EXPECT_EQ(raw_getxattr(p_reg, "user.k1", val, sizeof(val)), 7);

	/* lremovexattr on regular file removes user.lreg */
	ASSERT_EQ(raw_lremovexattr(p_reg, "user.lreg"), 0);
	errno = 0;
	EXPECT_EQ(raw_lgetxattr(p_reg, "user.lreg", val, sizeof(val)), -1);
	EXPECT_EQ(errno, ENODATA);

	/* fremovexattr & removexattr remove remaining attributes */
	ASSERT_EQ(raw_fremovexattr(fd, "user.k2"), 0);
	errno = 0;
	EXPECT_EQ(raw_fgetxattr(fd, "user.k2", val, sizeof(val)), -1);
	EXPECT_EQ(errno, ENODATA);

	ASSERT_EQ(raw_removexattr(p_reg, "user.k1"), 0);
	ASSERT_EQ(raw_removexattr(p_reg, "user.empty"), 0);
	errno = 0;
	EXPECT_EQ(raw_removexattr(p_reg, "user.k1"), -1);
	EXPECT_EQ(errno, ENODATA);

	close(fd);
}

TEST_HARNESS_MAIN
