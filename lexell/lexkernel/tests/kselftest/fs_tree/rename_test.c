// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for rename(2), renameat(2), and renameat2(2)
 * across VFS (/tmp), ext4 (/mnt), and cross-FS EXDEV.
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

#ifndef SYS_rename
#define SYS_rename 82
#endif
#ifndef SYS_renameat
#define SYS_renameat 264
#endif
#ifndef SYS_renameat2
#define SYS_renameat2 316
#endif

#ifndef RENAME_NOREPLACE
#define RENAME_NOREPLACE (1 << 0)
#endif
#ifndef RENAME_EXCHANGE
#define RENAME_EXCHANGE (1 << 1)
#endif

static int raw_rename(const char *oldp, const char *newp)
{
	return (int)syscall(SYS_rename, oldp, newp);
}

static int raw_renameat(int olddfd, const char *oldp,
			int newdfd, const char *newp)
{
	return (int)syscall(SYS_renameat, olddfd, oldp, newdfd, newp);
}

static int raw_renameat2(int olddfd, const char *oldp,
			 int newdfd, const char *newp, unsigned int flags)
{
	return (int)syscall(SYS_renameat2, olddfd, oldp, newdfd, newp, flags);
}

static void write_str(int dfd, const char *name, const char *s)
{
	int fd = openat(dfd, name, O_CREAT | O_WRONLY | O_TRUNC, 0644);
	if (fd >= 0) {
		(void)write(fd, s, strlen(s));
		close(fd);
	}
}

static int read_str(int dfd, const char *name, char *buf, size_t sz)
{
	int fd = openat(dfd, name, O_RDONLY);
	if (fd < 0)
		return -1;
	ssize_t n = read(fd, buf, sz - 1);
	close(fd);
	if (n < 0)
		return -1;
	buf[n] = '\0';
	return (int)n;
}

FIXTURE(rename_fs)
{
	char base[PATH_MAX];
	int dfd;
};

FIXTURE_VARIANT(rename_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(rename_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(rename_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(rename_fs)
{
	if (access(variant->prefix, W_OK | X_OK) != 0)
		SKIP(return, "prefix %s not writable (errno=%d)",
		     variant->prefix, errno);

	snprintf(self->base, sizeof(self->base), "%s/ksft_ren.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);
}

FIXTURE_TEARDOWN(rename_fs)
{
	const char *files[] = {
		"a", "b", "c", "h1", "h2", "d1/x", "d2/x", "d2/y",
		"nonempty/inner", "self", "x_src", "missing", "f1", "f2"
	};
	const char *dirs[] = {
		"d1/sub", "d1", "d2", "empty", "nonempty", "dir_a", "dir_b"
	};
	if (self->dfd >= 0) {
		for (size_t i = 0; i < ARRAY_SIZE(files); i++)
			unlinkat(self->dfd, files[i], 0);
		for (size_t i = 0; i < ARRAY_SIZE(dirs); i++)
			unlinkat(self->dfd, dirs[i], AT_REMOVEDIR);
		close(self->dfd);
		rmdir(self->base);
	}
}

TEST_F(rename_fs, rename_and_renameat_semantics)
{
	char p1[PATH_MAX], p2[PATH_MAX], buf[32];
	struct stat st1, st2;
	int d1_fd, d2_fd;

	/* Basic rename preserving inode & content */
	write_str(self->dfd, "a", "alpha");
	ASSERT_EQ(fstatat(self->dfd, "a", &st1, 0), 0);

	snprintf(p1, sizeof(p1), "%s/a", self->base);
	snprintf(p2, sizeof(p2), "%s/b", self->base);
	ASSERT_EQ(raw_rename(p1, p2), 0);

	errno = 0;
	EXPECT_EQ(fstatat(self->dfd, "a", &st2, 0), -1);
	EXPECT_EQ(errno, ENOENT);

	ASSERT_EQ(fstatat(self->dfd, "b", &st2, 0), 0);
	EXPECT_EQ(st1.st_ino, st2.st_ino);
	ASSERT_GT(read_str(self->dfd, "b", buf, sizeof(buf)), 0);
	EXPECT_STREQ(buf, "alpha");

	/* Overwrite existing regular file */
	write_str(self->dfd, "c", "gamma");
	snprintf(p1, sizeof(p1), "%s/c", self->base);
	ASSERT_EQ(raw_rename(p2, p1), 0);
	ASSERT_GT(read_str(self->dfd, "c", buf, sizeof(buf)), 0);
	EXPECT_STREQ(buf, "alpha");

	/* Self-rename */
	ASSERT_EQ(raw_rename(p1, p1), 0);
	ASSERT_EQ(fstatat(self->dfd, "c", &st2, 0), 0);

	/* Cross-directory renameat */
	ASSERT_EQ(mkdirat(self->dfd, "d1", 0755), 0);
	ASSERT_EQ(mkdirat(self->dfd, "d2", 0755), 0);
	d1_fd = openat(self->dfd, "d1", O_RDONLY | O_DIRECTORY);
	d2_fd = openat(self->dfd, "d2", O_RDONLY | O_DIRECTORY);
	ASSERT_GE(d1_fd, 0);
	ASSERT_GE(d2_fd, 0);

	write_str(d1_fd, "x", "crossdir");
	ASSERT_EQ(raw_renameat(d1_fd, "x", d2_fd, "y"), 0);
	ASSERT_GT(read_str(d2_fd, "y", buf, sizeof(buf)), 0);
	EXPECT_STREQ(buf, "crossdir");

	/* Directory overwrite empty dir succeeds, non-empty -> ENOTEMPTY */
	ASSERT_EQ(mkdirat(self->dfd, "empty", 0755), 0);
	ASSERT_EQ(mkdirat(self->dfd, "dir_a", 0755), 0);
	ASSERT_EQ(raw_renameat(self->dfd, "dir_a", self->dfd, "empty"), 0);
	EXPECT_EQ(fstatat(self->dfd, "dir_a", &st1, 0), -1);
	EXPECT_EQ(fstatat(self->dfd, "empty", &st1, 0), 0);

	ASSERT_EQ(mkdirat(self->dfd, "nonempty", 0755), 0);
	write_str(self->dfd, "nonempty/inner", "keep");
	errno = 0;
	EXPECT_EQ(raw_renameat(self->dfd, "empty", self->dfd, "nonempty"), -1);
	EXPECT_EQ(errno, ENOTEMPTY);

	/* Type mismatches & parent-into-child */
	errno = 0;
	EXPECT_EQ(raw_renameat(self->dfd, "c", self->dfd, "empty"), -1);
	EXPECT_EQ(errno, EISDIR);

	errno = 0;
	EXPECT_EQ(raw_renameat(self->dfd, "empty", self->dfd, "c"), -1);
	EXPECT_EQ(errno, ENOTDIR);

	errno = 0;
	EXPECT_EQ(raw_renameat(self->dfd, "d1", self->dfd, "d1/sub"), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(raw_renameat(self->dfd, "no_such", self->dfd, "z"), -1);
	EXPECT_EQ(errno, ENOENT);

	close(d1_fd);
	close(d2_fd);

	/* Hardlink self-rename leaves both links intact */
	write_str(self->dfd, "h1", "hard");
	if (linkat(self->dfd, "h1", self->dfd, "h2", 0) == 0) {
		EXPECT_EQ(raw_renameat(self->dfd, "h1", self->dfd, "h2"), 0);
		EXPECT_EQ(fstatat(self->dfd, "h1", &st1, 0), 0);
		EXPECT_EQ(fstatat(self->dfd, "h2", &st2, 0), 0);
		EXPECT_EQ(st1.st_ino, st2.st_ino);
	} else {
		TH_LOG("hardlink unsupported on %s (errno=%d)", variant->prefix, errno);
	}
}

TEST_F(rename_fs, renameat2_flags)
{
	char buf[32];
	struct stat st_a, st_b, st_cur;

	write_str(self->dfd, "a", "one");
	write_str(self->dfd, "b", "two");
	ASSERT_EQ(fstatat(self->dfd, "a", &st_a, 0), 0);
	ASSERT_EQ(fstatat(self->dfd, "b", &st_b, 0), 0);

	/* RENAME_NOREPLACE fails with EEXIST if target exists */
	errno = 0;
	EXPECT_EQ(raw_renameat2(self->dfd, "a", self->dfd, "b", RENAME_NOREPLACE), -1);
	EXPECT_EQ(errno, EEXIST);

	/* RENAME_NOREPLACE succeeds if target absent */
	ASSERT_EQ(raw_renameat2(self->dfd, "a", self->dfd, "c", RENAME_NOREPLACE), 0);
	ASSERT_EQ(fstatat(self->dfd, "c", &st_cur, 0), 0);
	EXPECT_EQ(st_cur.st_ino, st_a.st_ino);

	/* RENAME_EXCHANGE swaps two regular files */
	EXPECT_EQ(raw_renameat2(self->dfd, "c", self->dfd, "b", RENAME_EXCHANGE), 0);
	if (read_str(self->dfd, "c", buf, sizeof(buf)) > 0) {
		EXPECT_STREQ(buf, "two");
	} else {
		TH_LOG("c missing after RENAME_EXCHANGE (errno=%d)", errno);
		_metadata->exit_code = KSFT_FAIL;
	}
	if (read_str(self->dfd, "b", buf, sizeof(buf)) > 0) {
		EXPECT_STREQ(buf, "one");
	} else {
		TH_LOG("b missing after RENAME_EXCHANGE (errno=%d)", errno);
		_metadata->exit_code = KSFT_FAIL;
	}
	if (fstatat(self->dfd, "c", &st_cur, 0) == 0)
		EXPECT_EQ(st_cur.st_ino, st_b.st_ino);

	/* RENAME_EXCHANGE swaps regular file with directory */
	ASSERT_EQ(mkdirat(self->dfd, "dir_a", 0755), 0);
	EXPECT_EQ(raw_renameat2(self->dfd, "b", self->dfd, "dir_a", RENAME_EXCHANGE), 0);
	if (fstatat(self->dfd, "b", &st_cur, 0) == 0)
		EXPECT_TRUE(S_ISDIR(st_cur.st_mode));
	if (fstatat(self->dfd, "dir_a", &st_cur, 0) == 0)
		EXPECT_TRUE(S_ISREG(st_cur.st_mode));
	/* Swap back if needed so teardown cleans cleanly */
	(void)raw_renameat2(self->dfd, "b", self->dfd, "dir_a", RENAME_EXCHANGE);

	/* RENAME_EXCHANGE with missing target -> ENOENT */
	write_str(self->dfd, "x_src", "keep");
	errno = 0;
	EXPECT_EQ(raw_renameat2(self->dfd, "x_src", self->dfd, "missing", RENAME_EXCHANGE), -1);
	EXPECT_EQ(errno, ENOENT);

	/* Invalid flags -> EINVAL */
	write_str(self->dfd, "f1", "1");
	write_str(self->dfd, "f2", "2");
	errno = 0;
	EXPECT_EQ(raw_renameat2(self->dfd, "f1", self->dfd, "f2",
				RENAME_NOREPLACE | RENAME_EXCHANGE), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(raw_renameat2(self->dfd, "f1", self->dfd, "f2", 0x80000000U), -1);
	EXPECT_EQ(errno, EINVAL);
}

TEST(rename_cross_fs_exdev)
{
	char vfs_dir[] = "/tmp/ksft_xdev_v.XXXXXX";
	char ext4_dir[] = "/mnt/ksft_xdev_e.XXXXXX";
	char p_src[PATH_MAX], p_dst[PATH_MAX];
	int fd;

	if (access("/mnt", W_OK | X_OK) != 0)
		SKIP(return, "/mnt not writable (errno=%d)", errno);

	ASSERT_NE(mkdtemp(vfs_dir), NULL);
	ASSERT_NE(mkdtemp(ext4_dir), NULL);

	snprintf(p_src, sizeof(p_src), "%s/src", vfs_dir);
	snprintf(p_dst, sizeof(p_dst), "%s/dst", ext4_dir);
	fd = open(p_src, O_CREAT | O_WRONLY, 0644);
	ASSERT_GE(fd, 0);
	close(fd);

	errno = 0;
	EXPECT_EQ(raw_rename(p_src, p_dst), -1);
	EXPECT_EQ(errno, EXDEV);

	errno = 0;
	EXPECT_EQ(raw_renameat(AT_FDCWD, p_src, AT_FDCWD, p_dst), -1);
	EXPECT_EQ(errno, EXDEV);

	errno = 0;
	EXPECT_EQ(raw_renameat2(AT_FDCWD, p_src, AT_FDCWD, p_dst, 0), -1);
	EXPECT_EQ(errno, EXDEV);

	errno = 0;
	EXPECT_EQ(raw_renameat2(AT_FDCWD, p_src, AT_FDCWD, p_dst, RENAME_NOREPLACE), -1);
	EXPECT_EQ(errno, EXDEV);

	fd = open(p_dst, O_CREAT | O_WRONLY, 0644);
	ASSERT_GE(fd, 0);
	close(fd);
	errno = 0;
	EXPECT_EQ(raw_renameat2(AT_FDCWD, p_src, AT_FDCWD, p_dst, RENAME_EXCHANGE), -1);
	EXPECT_EQ(errno, EXDEV);

	unlink(p_src);
	unlink(p_dst);
	rmdir(vfs_dir);
	rmdir(ext4_dir);
}

TEST_HARNESS_MAIN
