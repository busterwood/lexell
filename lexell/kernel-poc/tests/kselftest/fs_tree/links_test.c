// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for link(2), linkat(2), unlink(2), unlinkat(2),
 * symlink(2), symlinkat(2), readlink(2), and readlinkat(2)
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

#ifndef SYS_link
#define SYS_link 86
#endif
#ifndef SYS_unlink
#define SYS_unlink 87
#endif
#ifndef SYS_symlink
#define SYS_symlink 88
#endif
#ifndef SYS_readlink
#define SYS_readlink 89
#endif
#ifndef SYS_unlinkat
#define SYS_unlinkat 263
#endif
#ifndef SYS_linkat
#define SYS_linkat 265
#endif
#ifndef SYS_symlinkat
#define SYS_symlinkat 266
#endif
#ifndef SYS_readlinkat
#define SYS_readlinkat 267
#endif

static int raw_link(const char *oldp, const char *newp)
{
	return (int)syscall(SYS_link, oldp, newp);
}

static int raw_linkat(int olddfd, const char *oldp,
		      int newdfd, const char *newp, int flags)
{
	return (int)syscall(SYS_linkat, olddfd, oldp, newdfd, newp, flags);
}

static int raw_unlink(const char *path)
{
	return (int)syscall(SYS_unlink, path);
}

static int raw_unlinkat(int dfd, const char *path, int flags)
{
	return (int)syscall(SYS_unlinkat, dfd, path, flags);
}

static int raw_symlink(const char *target, const char *linkpath)
{
	return (int)syscall(SYS_symlink, target, linkpath);
}

static int raw_symlinkat(const char *target, int dfd, const char *linkpath)
{
	return (int)syscall(SYS_symlinkat, target, dfd, linkpath);
}

static ssize_t raw_readlink(const char *path, char *buf, size_t bufsiz)
{
	return (ssize_t)syscall(SYS_readlink, path, buf, bufsiz);
}

static ssize_t raw_readlinkat(int dfd, const char *path, char *buf, size_t bufsiz)
{
	return (ssize_t)syscall(SYS_readlinkat, dfd, path, buf, bufsiz);
}

FIXTURE(links_fs)
{
	char base[PATH_MAX];
	int dfd;
};

FIXTURE_VARIANT(links_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(links_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(links_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(links_fs)
{
	if (access(variant->prefix, W_OK | X_OK) != 0)
		SKIP(return, "prefix %s not writable (errno=%d)",
		     variant->prefix, errno);

	snprintf(self->base, sizeof(self->base), "%s/ksft_lnk.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);
}

FIXTURE_TEARDOWN(links_fs)
{
	const char *files[] = {
		"orig", "hard1", "hard2", "sym", "sym_hard", "sym_follow",
		"dangling", "loop_a", "loop_b", "unlinked_open", "nonempty/f"
	};
	const char *dirs[] = {
		"dir", "nonempty"
	};
	if (self->dfd >= 0) {
		for (size_t i = 0; i < ARRAY_SIZE(files); i++)
			raw_unlinkat(self->dfd, files[i], 0);
		for (size_t i = 0; i < ARRAY_SIZE(dirs); i++)
			raw_unlinkat(self->dfd, dirs[i], AT_REMOVEDIR);
		close(self->dfd);
		rmdir(self->base);
	}
}

TEST_F(links_fs, hardlinks)
{
	char p_orig[PATH_MAX], p_hard[PATH_MAX], p_dir[PATH_MAX];
	struct stat st1, st2;
	int fd;

	snprintf(p_orig, sizeof(p_orig), "%s/orig", self->base);
	snprintf(p_hard, sizeof(p_hard), "%s/hard1", self->base);
	snprintf(p_dir, sizeof(p_dir), "%s/dir", self->base);

	fd = open(p_orig, O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(write(fd, "linkdata", 8), 8);
	close(fd);

	/* link increments st_nlink 1 -> 2 */
	ASSERT_EQ(raw_link(p_orig, p_hard), 0);
	ASSERT_EQ(stat(p_orig, &st1), 0);
	ASSERT_EQ(stat(p_hard, &st2), 0);
	EXPECT_EQ(st1.st_ino, st2.st_ino);
	EXPECT_EQ(st1.st_nlink, (nlink_t)2);

	/* linkat adds a 3rd hardlink -> st_nlink == 3 */
	ASSERT_EQ(raw_linkat(self->dfd, "orig", self->dfd, "hard2", 0), 0);
	ASSERT_EQ(fstatat(self->dfd, "hard2", &st1, 0), 0);
	EXPECT_EQ(st1.st_nlink, (nlink_t)3);

	/* link to existing target -> EEXIST */
	errno = 0;
	EXPECT_EQ(raw_link(p_orig, p_hard), -1);
	EXPECT_EQ(errno, EEXIST);

	/* link to directory -> EPERM */
	ASSERT_EQ(mkdir(p_dir, 0755), 0);
	errno = 0;
	EXPECT_EQ(raw_linkat(self->dfd, "dir", self->dfd, "dir_hard", 0), -1);
	EXPECT_EQ(errno, EPERM);

	/* linkat invalid flags -> EINVAL */
	errno = 0;
	EXPECT_EQ(raw_linkat(self->dfd, "orig", self->dfd, "bad_flag", 0x8000), -1);
	EXPECT_EQ(errno, EINVAL);

	/* unlink decrements st_nlink */
	ASSERT_EQ(raw_unlink(p_orig), 0);
	ASSERT_EQ(stat(p_hard, &st1), 0);
	EXPECT_EQ(st1.st_nlink, (nlink_t)2);

	ASSERT_EQ(raw_unlinkat(self->dfd, "hard2", 0), 0);
	ASSERT_EQ(stat(p_hard, &st1), 0);
	EXPECT_EQ(st1.st_nlink, (nlink_t)1);
}

TEST_F(links_fs, unlink_and_unlinkat)
{
	char p_open[PATH_MAX], p_dir[PATH_MAX], buf[32];
	int fd, fd_open;

	snprintf(p_open, sizeof(p_open), "%s/unlinked_open", self->base);
	snprintf(p_dir, sizeof(p_dir), "%s/dir", self->base);

	/* unlink last link while open fd exists preserves readable data */
	fd_open = open(p_open, O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd_open, 0);
	ASSERT_EQ(write(fd_open, "linkdata", 8), 8);
	ASSERT_EQ(lseek(fd_open, 0, SEEK_SET), 0);

	ASSERT_EQ(raw_unlink(p_open), 0);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(read(fd_open, buf, 8), 8);
	EXPECT_EQ(memcmp(buf, "linkdata", 8), 0);
	close(fd_open);

	/* unlink / unlinkat directory rules */
	ASSERT_EQ(mkdir(p_dir, 0755), 0);
	errno = 0;
	EXPECT_EQ(raw_unlink(p_dir), -1);
	EXPECT_EQ(errno, EISDIR);

	errno = 0;
	EXPECT_EQ(raw_unlinkat(self->dfd, "dir", 0), -1);
	EXPECT_EQ(errno, EISDIR);

	ASSERT_EQ(raw_unlinkat(self->dfd, "dir", AT_REMOVEDIR), 0);

	ASSERT_EQ(mkdirat(self->dfd, "nonempty", 0755), 0);
	fd = openat(self->dfd, "nonempty/f", O_CREAT | O_WRONLY, 0644);
	ASSERT_GE(fd, 0);
	close(fd);
	errno = 0;
	EXPECT_EQ(raw_unlinkat(self->dfd, "nonempty", AT_REMOVEDIR), -1);
	EXPECT_EQ(errno, ENOTEMPTY);

	errno = 0;
	EXPECT_EQ(raw_unlinkat(self->dfd, "nonempty/f", AT_REMOVEDIR), -1);
	EXPECT_EQ(errno, ENOTDIR);

	errno = 0;
	EXPECT_EQ(raw_unlinkat(self->dfd, "nonempty/f", 0x8000), -1);
	EXPECT_EQ(errno, EINVAL);
}

TEST_F(links_fs, symlinks_readlink_dangling_and_eloop)
{
	char p_orig[PATH_MAX], p_sym[PATH_MAX], buf[128];
	struct stat st_orig, st_sym;
	ssize_t n;
	int fd;

	snprintf(p_orig, sizeof(p_orig), "%s/orig", self->base);
	snprintf(p_sym, sizeof(p_sym), "%s/sym", self->base);

	fd = open(p_orig, O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(write(fd, "symtarget", 9), 9);
	close(fd);

	/* symlink & readlink */
	ASSERT_EQ(raw_symlink("orig", p_sym), 0);
	memset(buf, 0x55, sizeof(buf));
	n = raw_readlink(p_sym, buf, sizeof(buf));
	EXPECT_EQ(n, (ssize_t)4);
	EXPECT_EQ(memcmp(buf, "orig", 4), 0);
	/* readlink must NOT NUL-terminate */
	EXPECT_EQ((unsigned char)buf[4], 0x55);

	/* Small buffer truncation returns bufsiz without NUL */
	memset(buf, 0x55, sizeof(buf));
	n = raw_readlinkat(self->dfd, "sym", buf, 2);
	EXPECT_EQ(n, (ssize_t)2);
	EXPECT_EQ(memcmp(buf, "or", 2), 0);
	EXPECT_EQ((unsigned char)buf[2], 0x55);

	/* readlink on regular file -> EINVAL, nonexistent -> ENOENT */
	errno = 0;
	EXPECT_EQ(raw_readlink(p_orig, buf, sizeof(buf)), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(raw_readlinkat(self->dfd, "missing", buf, sizeof(buf)), -1);
	EXPECT_EQ(errno, ENOENT);

	/* Unlinking symlink removes only the symlink, target stays */
	ASSERT_EQ(raw_unlink(p_sym), 0);
	EXPECT_EQ(fstatat(self->dfd, "orig", &st_orig, 0), 0);

	/* Dangling symlink & ELOOP chain */
	ASSERT_EQ(raw_symlinkat("no_such_target", self->dfd, "dangling"), 0);
	ASSERT_EQ(fstatat(self->dfd, "dangling", &st_sym, AT_SYMLINK_NOFOLLOW), 0);
	EXPECT_TRUE(S_ISLNK(st_sym.st_mode));
	errno = 0;
	EXPECT_EQ(openat(self->dfd, "dangling", O_RDONLY), -1);
	EXPECT_EQ(errno, ENOENT);

	ASSERT_EQ(raw_symlinkat("loop_b", self->dfd, "loop_a"), 0);
	ASSERT_EQ(raw_symlinkat("loop_a", self->dfd, "loop_b"), 0);
	errno = 0;
	EXPECT_EQ(openat(self->dfd, "loop_a", O_RDONLY), -1);
	EXPECT_EQ(errno, ELOOP);
}

TEST_F(links_fs, linkat_symlink_follow)
{
	struct stat st_orig, st_sym, st_hard;
	int fd;

	fd = openat(self->dfd, "orig", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	close(fd);
	ASSERT_EQ(raw_symlinkat("orig", self->dfd, "sym"), 0);

	ASSERT_EQ(fstatat(self->dfd, "orig", &st_orig, 0), 0);
	ASSERT_EQ(fstatat(self->dfd, "sym", &st_sym, AT_SYMLINK_NOFOLLOW), 0);
	ASSERT_NE(st_orig.st_ino, st_sym.st_ino);

	/* linkat(0) links symlink itself; linkat(AT_SYMLINK_FOLLOW) links target */
	ASSERT_EQ(raw_linkat(self->dfd, "sym", self->dfd, "sym_hard", 0), 0);
	ASSERT_EQ(fstatat(self->dfd, "sym_hard", &st_hard, AT_SYMLINK_NOFOLLOW), 0);
	EXPECT_TRUE(S_ISLNK(st_hard.st_mode));
	EXPECT_EQ(st_hard.st_ino, st_sym.st_ino);

	ASSERT_EQ(raw_linkat(self->dfd, "sym", self->dfd, "sym_follow",
			     AT_SYMLINK_FOLLOW), 0);
	ASSERT_EQ(fstatat(self->dfd, "sym_follow", &st_hard, AT_SYMLINK_NOFOLLOW), 0);
	EXPECT_TRUE(S_ISREG(st_hard.st_mode));
	EXPECT_EQ(st_hard.st_ino, st_orig.st_ino);
}

TEST(link_cross_fs_exdev)
{
	char vfs_dir[] = "/tmp/ksft_lnk_xdev_v.XXXXXX";
	char ext4_dir[] = "/mnt/ksft_lnk_xdev_e.XXXXXX";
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
	EXPECT_EQ(raw_link(p_src, p_dst), -1);
	EXPECT_EQ(errno, EXDEV);

	unlink(p_src);
	rmdir(vfs_dir);
	rmdir(ext4_dir);
}

TEST_HARNESS_MAIN
