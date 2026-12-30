// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for stat(2), fstat(2), lstat(2), newfstatat(2), and statx(2)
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
#include <sys/statfs.h>
#include <sys/syscall.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_stat
#define SYS_stat 4
#endif
#ifndef SYS_fstat
#define SYS_fstat 5
#endif
#ifndef SYS_lstat
#define SYS_lstat 6
#endif
#ifndef SYS_newfstatat
#define SYS_newfstatat 262
#endif
#ifndef SYS_statx
#define SYS_statx 332
#endif

#ifndef AT_SYMLINK_NOFOLLOW
#define AT_SYMLINK_NOFOLLOW 0x100
#endif
#ifndef AT_EMPTY_PATH
#define AT_EMPTY_PATH 0x1000
#endif
#ifndef STATX_BASIC_STATS
#define STATX_BASIC_STATS 0x000007ffU
#endif
#ifndef STATX_BTIME
#define STATX_BTIME 0x00000800U
#endif
#ifndef STATX__RESERVED
#define STATX__RESERVED 0x80000000U
#endif

static int raw_stat(const char *path, struct stat *st)
{
	return (int)syscall(SYS_stat, path, st);
}

static int raw_fstat(int fd, struct stat *st)
{
	return (int)syscall(SYS_fstat, fd, st);
}

static int raw_lstat(const char *path, struct stat *st)
{
	return (int)syscall(SYS_lstat, path, st);
}

static int raw_newfstatat(int dirfd, const char *path, struct stat *st, int flags)
{
	return (int)syscall(SYS_newfstatat, dirfd, path, st, flags);
}

static int raw_statx(int dirfd, const char *path, int flags, unsigned int mask,
		     struct statx *sx)
{
	return (int)syscall(SYS_statx, dirfd, path, flags, mask, sx);
}

FIXTURE(stat_fs)
{
	char base[PATH_MAX];
	int dfd;
};

FIXTURE_VARIANT(stat_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(stat_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(stat_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(stat_fs)
{
	char payload[123];

	snprintf(self->base, sizeof(self->base), "%s/ksft_stat.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);

	memset(payload, 'A', sizeof(payload));
	int fd = openat(self->dfd, "reg", O_CREAT | O_RDWR | O_TRUNC, 0751);
	ASSERT_GE(fd, 0);
	fchmod(fd, 0751);
	ASSERT_EQ(write(fd, payload, sizeof(payload)), (ssize_t)sizeof(payload));
	close(fd);

	ASSERT_EQ(mkdirat(self->dfd, "sub", 0755), 0);
	ASSERT_EQ(symlinkat("reg", self->dfd, "sym"), 0);
	ASSERT_EQ(symlinkat("no_such_target", self->dfd, "dangling"), 0);
}

FIXTURE_TEARDOWN(stat_fs)
{
	unlinkat(self->dfd, "reg", 0);
	unlinkat(self->dfd, "sym", 0);
	unlinkat(self->dfd, "dangling", 0);
	unlinkat(self->dfd, "unlinked", 0);
	unlinkat(self->dfd, "sub", AT_REMOVEDIR);
	if (self->dfd >= 0)
		close(self->dfd);
	rmdir(self->base);
}

TEST_F(stat_fs, stat_fstat_newfstatat_statx_consistency)
{
	char p_reg[PATH_MAX], p_sub[PATH_MAX];
	struct stat st_s, st_f, st_n;
	struct statx sx;
	int fd;

	snprintf(p_reg, sizeof(p_reg), "%s/reg", self->base);
	snprintf(p_sub, sizeof(p_sub), "%s/sub", self->base);

	ASSERT_EQ(raw_stat(p_reg, &st_s), 0);
	fd = open(p_reg, O_RDONLY);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(raw_fstat(fd, &st_f), 0);
	ASSERT_EQ(raw_newfstatat(self->dfd, "reg", &st_n, 0), 0);
	memset(&sx, 0, sizeof(sx));
	ASSERT_EQ(raw_statx(self->dfd, "reg", 0, STATX_BASIC_STATS | STATX_BTIME, &sx), 0);

	/* Regular file metadata checks */
	EXPECT_TRUE(S_ISREG(st_s.st_mode));
	EXPECT_EQ(st_s.st_mode & 07777, 0751);
	EXPECT_EQ(st_s.st_size, 123);
	EXPECT_GE(st_s.st_nlink, 1);
	EXPECT_NE(st_s.st_ino, 0);
	EXPECT_GT(st_s.st_blksize, 0);
	EXPECT_GT(st_s.st_blocks, 0);
	EXPECT_GT(st_s.st_mtime, 0);
	EXPECT_GT(st_s.st_ctime, 0);

	/* Consistency across stat, fstat, newfstatat */
	EXPECT_EQ(st_s.st_ino, st_f.st_ino);
	EXPECT_EQ(st_s.st_ino, st_n.st_ino);
	EXPECT_EQ(st_s.st_mode, st_f.st_mode);
	EXPECT_EQ(st_s.st_mode, st_n.st_mode);
	EXPECT_EQ(st_s.st_size, st_f.st_size);
	EXPECT_EQ(st_s.st_size, st_n.st_size);
	EXPECT_EQ(st_s.st_nlink, st_f.st_nlink);

	/* Consistency with statx */
	EXPECT_EQ(sx.stx_mask & STATX_BASIC_STATS, STATX_BASIC_STATS);
	EXPECT_EQ(sx.stx_ino, st_s.st_ino);
	EXPECT_EQ(sx.stx_mode, st_s.st_mode);
	EXPECT_EQ(sx.stx_size, (uint64_t)st_s.st_size);
	EXPECT_EQ(sx.stx_nlink, st_s.st_nlink);
	EXPECT_EQ(sx.stx_blocks, (uint64_t)st_s.st_blocks);
	EXPECT_EQ(sx.stx_blksize, (uint32_t)st_s.st_blksize);
	EXPECT_EQ(sx.stx_mtime.tv_sec, st_s.st_mtim.tv_sec);
	EXPECT_EQ(sx.stx_ctime.tv_sec, st_s.st_ctim.tv_sec);

	/* AT_EMPTY_PATH on newfstatat and statx */
	struct stat st_ep;
	struct statx sx_ep;
	memset(&st_ep, 0, sizeof(st_ep));
	memset(&sx_ep, 0, sizeof(sx_ep));
	EXPECT_EQ(raw_newfstatat(fd, "", &st_ep, AT_EMPTY_PATH), 0);
	EXPECT_EQ(st_ep.st_ino, st_f.st_ino);
	EXPECT_EQ(st_ep.st_size, 123);
	EXPECT_EQ(raw_statx(fd, "", AT_EMPTY_PATH, STATX_BASIC_STATS, &sx_ep), 0);
	EXPECT_EQ(sx_ep.stx_ino, st_f.st_ino);
	EXPECT_EQ(sx_ep.stx_size, 123U);

	/* Empty path without AT_EMPTY_PATH -> ENOENT */
	errno = 0;
	EXPECT_EQ(raw_newfstatat(fd, "", &st_ep, 0), -1);
	EXPECT_EQ(errno, ENOENT);
	errno = 0;
	EXPECT_EQ(raw_statx(fd, "", 0, STATX_BASIC_STATS, &sx_ep), -1);
	EXPECT_EQ(errno, ENOENT);

	close(fd);

	/* Directory metadata: Btrfs directories always report st_nlink == 1; ext4/tmpfs report >= 2 */
	struct statfs sf_dir;
	ASSERT_EQ(statfs(p_sub, &sf_dir), 0);
	ASSERT_EQ(raw_stat(p_sub, &st_s), 0);
	EXPECT_TRUE(S_ISDIR(st_s.st_mode));
	if ((unsigned long long)sf_dir.f_type == 0x9123683eULL) {
		EXPECT_EQ(st_s.st_nlink, (nlink_t)1);
	} else {
		EXPECT_GE(st_s.st_nlink, (nlink_t)2);
	}

	/* fstat on pipe -> S_ISFIFO */
	int pfd[2];
	ASSERT_EQ(pipe(pfd), 0);
	ASSERT_EQ(raw_fstat(pfd[0], &st_f), 0);
	EXPECT_TRUE(S_ISFIFO(st_f.st_mode));
	close(pfd[0]);
	close(pfd[1]);
}

TEST_F(stat_fs, symlinks_and_lstat)
{
	char p_sym[PATH_MAX], p_dang[PATH_MAX];
	struct stat st;
	struct statx sx;

	snprintf(p_sym, sizeof(p_sym), "%s/sym", self->base);
	snprintf(p_dang, sizeof(p_dang), "%s/dangling", self->base);

	/* stat follows symlink -> reg (size 123) */
	ASSERT_EQ(raw_stat(p_sym, &st), 0);
	EXPECT_TRUE(S_ISREG(st.st_mode));
	EXPECT_EQ(st.st_size, 123);

	/* lstat / AT_SYMLINK_NOFOLLOW do not follow -> S_ISLNK, size == strlen("reg") */
	ASSERT_EQ(raw_lstat(p_sym, &st), 0);
	EXPECT_TRUE(S_ISLNK(st.st_mode));
	EXPECT_EQ(st.st_size, 3);

	ASSERT_EQ(raw_newfstatat(self->dfd, "sym", &st, AT_SYMLINK_NOFOLLOW), 0);
	EXPECT_TRUE(S_ISLNK(st.st_mode));
	EXPECT_EQ(st.st_size, 3);

	memset(&sx, 0, sizeof(sx));
	ASSERT_EQ(raw_statx(self->dfd, "sym", AT_SYMLINK_NOFOLLOW, STATX_BASIC_STATS, &sx), 0);
	EXPECT_TRUE(S_ISLNK(sx.stx_mode));
	EXPECT_EQ(sx.stx_size, 3U);

	/* Dangling symlink: stat -> ENOENT, lstat / NOFOLLOW -> S_ISLNK */
	errno = 0;
	EXPECT_EQ(raw_stat(p_dang, &st), -1);
	EXPECT_EQ(errno, ENOENT);

	ASSERT_EQ(raw_lstat(p_dang, &st), 0);
	EXPECT_TRUE(S_ISLNK(st.st_mode));
	EXPECT_EQ(st.st_size, (off_t)strlen("no_such_target"));

	ASSERT_EQ(raw_newfstatat(self->dfd, "dangling", &st, AT_SYMLINK_NOFOLLOW), 0);
	EXPECT_TRUE(S_ISLNK(st.st_mode));
}

TEST_F(stat_fs, unlinked_open_file_fstat)
{
	struct stat st;
	struct statx sx;
	int fd;

	fd = openat(self->dfd, "unlinked", O_CREAT | O_RDWR | O_EXCL, 0600);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(unlinkat(self->dfd, "unlinked", 0), 0);
	ASSERT_EQ(write(fd, "hello", 5), 5);

	ASSERT_EQ(raw_fstat(fd, &st), 0);
	EXPECT_EQ(st.st_size, 5);
	EXPECT_EQ(st.st_nlink, 0);

	memset(&sx, 0, sizeof(sx));
	ASSERT_EQ(raw_statx(fd, "", AT_EMPTY_PATH, STATX_BASIC_STATS, &sx), 0);
	EXPECT_EQ(sx.stx_size, 5U);
	EXPECT_EQ(sx.stx_nlink, 0U);

	close(fd);
}

TEST_F(stat_fs, errors_and_validation)
{
	char p_missing[PATH_MAX], p_reg[PATH_MAX], p_notdir[PATH_MAX];
	struct stat st;
	struct statx sx;
	int fd;

	snprintf(p_missing, sizeof(p_missing), "%s/no_such", self->base);
	snprintf(p_reg, sizeof(p_reg), "%s/reg", self->base);
	snprintf(p_notdir, sizeof(p_notdir), "%s/reg/child", self->base);

	/* ENOENT */
	errno = 0;
	EXPECT_EQ(raw_stat(p_missing, &st), -1);
	EXPECT_EQ(errno, ENOENT);
	errno = 0;
	EXPECT_EQ(raw_lstat(p_missing, &st), -1);
	EXPECT_EQ(errno, ENOENT);
	errno = 0;
	EXPECT_EQ(raw_newfstatat(self->dfd, "no_such", &st, 0), -1);
	EXPECT_EQ(errno, ENOENT);
	errno = 0;
	EXPECT_EQ(raw_statx(self->dfd, "no_such", 0, STATX_BASIC_STATS, &sx), -1);
	EXPECT_EQ(errno, ENOENT);

	/* EBADF */
	errno = 0;
	EXPECT_EQ(raw_fstat(-1, &st), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_newfstatat(9999, "reg", &st, 0), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_statx(9999, "reg", 0, STATX_BASIC_STATS, &sx), -1);
	EXPECT_EQ(errno, EBADF);

	/* ENOTDIR */
	errno = 0;
	EXPECT_EQ(raw_stat(p_notdir, &st), -1);
	EXPECT_EQ(errno, ENOTDIR);
	fd = open(p_reg, O_RDONLY);
	ASSERT_GE(fd, 0);
	errno = 0;
	EXPECT_EQ(raw_newfstatat(fd, "child", &st, 0), -1);
	EXPECT_EQ(errno, ENOTDIR);
	close(fd);

	/* Invalid flags / mask -> EINVAL */
	errno = 0;
	EXPECT_EQ(raw_newfstatat(self->dfd, "reg", &st, 0xFFFF), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_statx(self->dfd, "reg", 0xFFFF, STATX_BASIC_STATS, &sx), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_statx(self->dfd, "reg", 0, STATX__RESERVED, &sx), -1);
	EXPECT_EQ(errno, EINVAL);

	/* AT_FDCWD + "" + AT_EMPTY_PATH stats cwd */
	memset(&st, 0, sizeof(st));
	int rc_cwd = raw_newfstatat(AT_FDCWD, "", &st, AT_EMPTY_PATH);
	EXPECT_EQ(rc_cwd, 0);
	if (rc_cwd == 0)
		EXPECT_TRUE(S_ISDIR(st.st_mode));
	memset(&sx, 0, sizeof(sx));
	rc_cwd = raw_statx(AT_FDCWD, "", AT_EMPTY_PATH, STATX_BASIC_STATS, &sx);
	EXPECT_EQ(rc_cwd, 0);
	if (rc_cwd == 0)
		EXPECT_TRUE(S_ISDIR(sx.stx_mode));

	/* EFAULT */
	errno = 0;
	EXPECT_EQ(raw_stat(NULL, &st), -1);
	EXPECT_EQ(errno, EFAULT);
	errno = 0;
	EXPECT_EQ(raw_stat(p_reg, NULL), -1);
	EXPECT_EQ(errno, EFAULT);
	errno = 0;
	EXPECT_EQ(raw_lstat(NULL, &st), -1);
	EXPECT_EQ(errno, EFAULT);
	errno = 0;
	EXPECT_EQ(raw_newfstatat(AT_FDCWD, NULL, &st, 0), -1);
	EXPECT_EQ(errno, EFAULT);
	errno = 0;
	EXPECT_EQ(raw_statx(AT_FDCWD, NULL, 0, STATX_BASIC_STATS, &sx), -1);
	EXPECT_EQ(errno, EFAULT);
}

TEST_HARNESS_MAIN
