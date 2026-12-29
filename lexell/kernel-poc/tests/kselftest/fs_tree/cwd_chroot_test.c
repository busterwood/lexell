// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for getcwd(2), chdir(2), fchdir(2), and chroot(2)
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
#include <sys/wait.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_getcwd
#define SYS_getcwd 79
#endif
#ifndef SYS_chdir
#define SYS_chdir 80
#endif
#ifndef SYS_fchdir
#define SYS_fchdir 81
#endif
#ifndef SYS_chroot
#define SYS_chroot 161
#endif

static long raw_getcwd(char *buf, size_t size)
{
	return syscall(SYS_getcwd, buf, size);
}

static int raw_chdir(const char *path)
{
	return (int)syscall(SYS_chdir, path);
}

static int raw_fchdir(int fd)
{
	return (int)syscall(SYS_fchdir, fd);
}

static int raw_chroot(const char *path)
{
	return (int)syscall(SYS_chroot, path);
}

FIXTURE(cwd_fs)
{
	char base[PATH_MAX];
	int orig_cwd_fd;
	int dfd;
};

FIXTURE_VARIANT(cwd_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(cwd_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(cwd_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(cwd_fs)
{
	int fd;

	if (access(variant->prefix, W_OK | X_OK) != 0)
		SKIP(return, "prefix %s not writable (errno=%d)",
		     variant->prefix, errno);

	self->orig_cwd_fd = open(".", O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->orig_cwd_fd, 0);

	snprintf(self->base, sizeof(self->base), "%s/ksft_cwd.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);

	ASSERT_EQ(mkdirat(self->dfd, "sub", 0755), 0);
	ASSERT_EQ(mkdirat(self->dfd, "sub/deep", 0755), 0);
	fd = openat(self->dfd, "reg", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(write(fd, "out", 3), 3);
	close(fd);

	fd = openat(self->dfd, "sub/inside", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(write(fd, "hello", 5), 5);
	close(fd);

	ASSERT_EQ(symlinkat("sub", self->dfd, "sym_dir"), 0);
}

FIXTURE_TEARDOWN(cwd_fs)
{
	if (self->orig_cwd_fd >= 0) {
		raw_fchdir(self->orig_cwd_fd);
		close(self->orig_cwd_fd);
	}
	if (self->dfd >= 0) {
		unlinkat(self->dfd, "sym_dir", 0);
		unlinkat(self->dfd, "sub/inside", 0);
		unlinkat(self->dfd, "sub/deep", AT_REMOVEDIR);
		unlinkat(self->dfd, "sub", AT_REMOVEDIR);
		unlinkat(self->dfd, "reg", 0);
		close(self->dfd);
		rmdir(self->base);
	}
}

TEST_F(cwd_fs, getcwd_chdir_fchdir)
{
	char expected[PATH_MAX], buf[PATH_MAX], small[4];
	int sub_fd, reg_fd;
	long ret;

	/* chdir to base and check getcwd exact length & buffer */
	ASSERT_EQ(raw_chdir(self->base), 0);
	memset(buf, 0xaa, sizeof(buf));
	ret = raw_getcwd(buf, sizeof(buf));
	ASSERT_GT(ret, 0);
	EXPECT_EQ(ret, (long)(strlen(self->base) + 1));
	EXPECT_STREQ(buf, self->base);

	/* Small buffer and size=0 -> ERANGE */
	errno = 0;
	EXPECT_EQ(raw_getcwd(small, sizeof(small)), -1);
	EXPECT_EQ(errno, ERANGE);

	errno = 0;
	EXPECT_EQ(raw_getcwd(buf, 0), -1);
	EXPECT_EQ(errno, ERANGE);

	/* Exact buffer size succeeds */
	size_t exact = strlen(self->base) + 1;
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(raw_getcwd(buf, exact), (long)exact);
	EXPECT_STREQ(buf, self->base);

	/* Exact - 1 -> ERANGE */
	errno = 0;
	EXPECT_EQ(raw_getcwd(buf, exact - 1), -1);
	EXPECT_EQ(errno, ERANGE);

	/* chdir into relative subdir, then symlink to dir, then .. */
	ASSERT_EQ(raw_chdir("sub/deep"), 0);
	snprintf(expected, sizeof(expected), "%s/sub/deep", self->base);
	ASSERT_GT(raw_getcwd(buf, sizeof(buf)), 0);
	EXPECT_STREQ(buf, expected);

	ASSERT_EQ(raw_chdir("../.."), 0);
	ASSERT_GT(raw_getcwd(buf, sizeof(buf)), 0);
	EXPECT_STREQ(buf, self->base);

	ASSERT_EQ(raw_chdir("sym_dir"), 0);
	snprintf(expected, sizeof(expected), "%s/sub", self->base);
	ASSERT_GT(raw_getcwd(buf, sizeof(buf)), 0);
	EXPECT_STREQ(buf, expected);

	/* fchdir to self->dfd and sub_fd */
	ASSERT_EQ(raw_fchdir(self->dfd), 0);
	ASSERT_GT(raw_getcwd(buf, sizeof(buf)), 0);
	EXPECT_STREQ(buf, self->base);

	sub_fd = openat(self->dfd, "sub/deep", O_RDONLY | O_DIRECTORY);
	ASSERT_GE(sub_fd, 0);
	ASSERT_EQ(raw_fchdir(sub_fd), 0);
	snprintf(expected, sizeof(expected), "%s/sub/deep", self->base);
	ASSERT_GT(raw_getcwd(buf, sizeof(buf)), 0);
	EXPECT_STREQ(buf, expected);
	close(sub_fd);

	/* Error cases for chdir & fchdir */
	ASSERT_EQ(raw_fchdir(self->dfd), 0);

	errno = 0;
	EXPECT_EQ(raw_chdir("reg"), -1);
	EXPECT_EQ(errno, ENOTDIR);

	errno = 0;
	EXPECT_EQ(raw_chdir("reg/child"), -1);
	EXPECT_EQ(errno, ENOTDIR);

	errno = 0;
	EXPECT_EQ(raw_chdir("no_such_dir"), -1);
	EXPECT_EQ(errno, ENOENT);

	reg_fd = openat(self->dfd, "reg", O_RDONLY);
	ASSERT_GE(reg_fd, 0);
	errno = 0;
	EXPECT_EQ(raw_fchdir(reg_fd), -1);
	EXPECT_EQ(errno, ENOTDIR);
	close(reg_fd);

	errno = 0;
	EXPECT_EQ(raw_fchdir(-1), -1);
	EXPECT_EQ(errno, EBADF);
}

TEST_F(cwd_fs, chroot_forked)
{
	char sub_path[PATH_MAX], reg_path[PATH_MAX], missing_path[PATH_MAX];
	pid_t pid;
	int status = 0;

	snprintf(sub_path, sizeof(sub_path), "%s/sub", self->base);
	snprintf(reg_path, sizeof(reg_path), "%s/reg", self->base);
	snprintf(missing_path, sizeof(missing_path), "%s/nope", self->base);

	if (geteuid() != 0) {
		errno = 0;
		EXPECT_EQ(raw_chroot(sub_path), -1);
		EXPECT_EQ(errno, EPERM);
		SKIP(return, "chroot requires uid 0 (host uid=%u)", (unsigned)geteuid());
	}

	/* Error cases in child/parent before chroot */
	errno = 0;
	EXPECT_EQ(raw_chroot(reg_path), -1);
	EXPECT_EQ(errno, ENOTDIR);

	errno = 0;
	EXPECT_EQ(raw_chroot(missing_path), -1);
	EXPECT_EQ(errno, ENOENT);

	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		char cwdbuf[PATH_MAX], data[16];
		int fd;

		if (raw_chroot(sub_path) != 0)
			_exit(10);
		if (raw_chdir("/") != 0)
			_exit(11);
		if (raw_getcwd(cwdbuf, sizeof(cwdbuf)) <= 0 ||
		    strcmp(cwdbuf, "/") != 0)
			_exit(12);
		/* Escaping root with .. must stay at / */
		if (raw_chdir("..") != 0)
			_exit(13);
		if (raw_getcwd(cwdbuf, sizeof(cwdbuf)) <= 0 ||
		    strcmp(cwdbuf, "/") != 0)
			_exit(14);
		/* /inside is visible */
		fd = open("/inside", O_RDONLY);
		if (fd < 0)
			_exit(15);
		if (read(fd, data, 5) != 5 || memcmp(data, "hello", 5) != 0) {
			close(fd);
			_exit(16);
		}
		close(fd);
		/* /reg (outside chroot) must not be visible */
		errno = 0;
		fd = open("/reg", O_RDONLY);
		if (fd >= 0 || errno != ENOENT) {
			if (fd >= 0)
				close(fd);
			_exit(17);
		}
		_exit(0);
	}

	ASSERT_EQ(waitpid(pid, &status, 0), pid);
	ASSERT_TRUE(WIFEXITED(status));
	EXPECT_EQ(WEXITSTATUS(status), 0);
}

TEST_HARNESS_MAIN
