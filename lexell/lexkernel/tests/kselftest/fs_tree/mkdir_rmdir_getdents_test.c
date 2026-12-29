// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for mkdir(2), mkdirat(2), rmdir(2), and getdents64(2)
 * across VFS (/tmp) and ext4 (/mnt).
 */

#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_mkdir
#define SYS_mkdir 83
#endif
#ifndef SYS_rmdir
#define SYS_rmdir 84
#endif
#ifndef SYS_getdents64
#define SYS_getdents64 217
#endif
#ifndef SYS_mkdirat
#define SYS_mkdirat 258
#endif

struct k_dirent64 {
	uint64_t d_ino;
	int64_t  d_off;
	unsigned short d_reclen;
	unsigned char  d_type;
	char           d_name[];
};

static int raw_mkdir(const char *path, mode_t mode)
{
	return (int)syscall(SYS_mkdir, path, mode);
}

static int raw_mkdirat(int dirfd, const char *path, mode_t mode)
{
	return (int)syscall(SYS_mkdirat, dirfd, path, mode);
}

static int raw_rmdir(const char *path)
{
	return (int)syscall(SYS_rmdir, path);
}

static long raw_getdents64(int fd, void *dirp, unsigned int count)
{
	return syscall(SYS_getdents64, fd, dirp, count);
}

FIXTURE(dir_fs)
{
	char base[PATH_MAX];
	int dfd;
};

FIXTURE_VARIANT(dir_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(dir_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(dir_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(dir_fs)
{
	if (access(variant->prefix, W_OK | X_OK) != 0)
		SKIP(return, "prefix %s not writable (errno=%d)",
		     variant->prefix, errno);

	snprintf(self->base, sizeof(self->base), "%s/ksft_dir.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);
}

FIXTURE_TEARDOWN(dir_fs)
{
	const char *files[] = {
		"reg", "sym", "nonempty/inner", "gd/f1", "gd/f2", "gd/sym"
	};
	const char *dirs[] = {
		"d1", "d2", "d_slash", "nonempty", "gd/sub", "gd"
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

TEST_F(dir_fs, mkdir_mkdirat_rmdir)
{
	char p_d1[PATH_MAX], p_slash[PATH_MAX], p_reg[PATH_MAX], p_bad[PATH_MAX];
	struct stat st;
	mode_t old_mask;
	int fd;

	old_mask = umask(0022);
	snprintf(p_d1, sizeof(p_d1), "%s/d1", self->base);
	snprintf(p_slash, sizeof(p_slash), "%s/d_slash/", self->base);

	/* mkdir & mkdirat basic */
	ASSERT_EQ(raw_mkdir(p_d1, 0775), 0);
	ASSERT_EQ(stat(p_d1, &st), 0);
	EXPECT_TRUE(S_ISDIR(st.st_mode));
	EXPECT_EQ(st.st_mode & 0777, 0755);

	ASSERT_EQ(raw_mkdir(p_slash, 0750), 0);
	ASSERT_EQ(fstatat(self->dfd, "d_slash", &st, 0), 0);
	EXPECT_TRUE(S_ISDIR(st.st_mode));

	ASSERT_EQ(raw_mkdirat(self->dfd, "d2", 0700), 0);
	ASSERT_EQ(fstatat(self->dfd, "d2", &st, 0), 0);
	EXPECT_TRUE(S_ISDIR(st.st_mode));
	EXPECT_EQ(st.st_mode & 0777, 0700);
	umask(old_mask);

	/* Error cases for mkdir/mkdirat */
	errno = 0;
	EXPECT_EQ(raw_mkdir(p_d1, 0755), -1);
	EXPECT_EQ(errno, EEXIST);

	snprintf(p_reg, sizeof(p_reg), "%s/reg", self->base);
	fd = open(p_reg, O_CREAT | O_WRONLY | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	close(fd);

	errno = 0;
	EXPECT_EQ(raw_mkdirat(self->dfd, "reg", 0755), -1);
	EXPECT_EQ(errno, EEXIST);

	errno = 0;
	EXPECT_EQ(raw_mkdirat(self->dfd, "reg/child", 0755), -1);
	EXPECT_EQ(errno, ENOTDIR);

	errno = 0;
	EXPECT_EQ(raw_mkdirat(self->dfd, "no_parent/child", 0755), -1);
	EXPECT_EQ(errno, ENOENT);

	errno = 0;
	EXPECT_EQ(raw_mkdirat(self->dfd, "", 0755), -1);
	EXPECT_EQ(errno, ENOENT);

	/* rmdir on empty dirs succeeds */
	EXPECT_EQ(raw_rmdir(p_d1), 0);
	snprintf(p_bad, sizeof(p_bad), "%s/d2", self->base);
	EXPECT_EQ(raw_rmdir(p_bad), 0);

	/* rmdir on non-empty dir -> ENOTEMPTY */
	ASSERT_EQ(raw_mkdirat(self->dfd, "nonempty", 0755), 0);
	fd = openat(self->dfd, "nonempty/inner", O_CREAT | O_WRONLY, 0644);
	ASSERT_GE(fd, 0);
	close(fd);

	snprintf(p_bad, sizeof(p_bad), "%s/nonempty", self->base);
	errno = 0;
	EXPECT_EQ(raw_rmdir(p_bad), -1);
	EXPECT_EQ(errno, ENOTEMPTY);

	/* rmdir on reg file, reg/child, symlink, nonexistent */
	errno = 0;
	EXPECT_EQ(raw_rmdir(p_reg), -1);
	EXPECT_EQ(errno, ENOTDIR);

	snprintf(p_bad, sizeof(p_bad), "%s/reg/child", self->base);
	errno = 0;
	EXPECT_EQ(raw_rmdir(p_bad), -1);
	EXPECT_EQ(errno, ENOTDIR);

	ASSERT_EQ(symlinkat("d_slash", self->dfd, "sym"), 0);
	snprintf(p_bad, sizeof(p_bad), "%s/sym", self->base);
	errno = 0;
	EXPECT_EQ(raw_rmdir(p_bad), -1);
	EXPECT_EQ(errno, ENOTDIR);

	snprintf(p_bad, sizeof(p_bad), "%s/missing", self->base);
	errno = 0;
	EXPECT_EQ(raw_rmdir(p_bad), -1);
	EXPECT_EQ(errno, ENOENT);
}

TEST_F(dir_fs, getdents64_entries_and_offsets)
{
	char buf[4096], small_buf[16];
	int gd_fd, fd;
	long nread;
	bool seen_dot = false, seen_dotdot = false;
	bool seen_f1 = false, seen_f2 = false, seen_sub = false, seen_sym = false;
	int64_t mid_off = -1;
	int total_entries = 0;

	ASSERT_EQ(raw_mkdirat(self->dfd, "gd", 0755), 0);
	ASSERT_EQ(raw_mkdirat(self->dfd, "gd/sub", 0755), 0);
	fd = openat(self->dfd, "gd/f1", O_CREAT | O_WRONLY, 0644);
	ASSERT_GE(fd, 0);
	close(fd);
	fd = openat(self->dfd, "gd/f2", O_CREAT | O_WRONLY, 0644);
	ASSERT_GE(fd, 0);
	close(fd);
	ASSERT_EQ(symlinkat("f1", self->dfd, "gd/sym"), 0);

	gd_fd = openat(self->dfd, "gd", O_RDONLY | O_DIRECTORY);
	ASSERT_GE(gd_fd, 0);

	/* Error cases: buffer too small -> EINVAL, reg file -> ENOTDIR, bad fd -> EBADF */
	errno = 0;
	EXPECT_EQ(raw_getdents64(gd_fd, small_buf, 0), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(raw_getdents64(gd_fd, small_buf, sizeof(small_buf)), -1);
	EXPECT_EQ(errno, EINVAL);

	fd = openat(self->dfd, "gd/f1", O_RDONLY);
	ASSERT_GE(fd, 0);
	errno = 0;
	EXPECT_EQ(raw_getdents64(fd, buf, sizeof(buf)), -1);
	EXPECT_EQ(errno, ENOTDIR);
	close(fd);

	errno = 0;
	EXPECT_EQ(raw_getdents64(-1, buf, sizeof(buf)), -1);
	EXPECT_EQ(errno, EBADF);

	/* Read all entries with a tight buffer (~36 bytes) to force multiple calls */
	for (;;) {
		nread = raw_getdents64(gd_fd, buf, 36);
		ASSERT_GE(nread, 0);
		if (nread == 0)
			break;
		for (long pos = 0; pos < nread;) {
			struct k_dirent64 *d = (struct k_dirent64 *)(buf + pos);
			ASSERT_GT(d->d_reclen, 0);
			ASSERT_LE(pos + d->d_reclen, nread);

			total_entries++;
			if (total_entries == 2)
				mid_off = d->d_off;

			if (strcmp(d->d_name, ".") == 0) {
				seen_dot = true;
				EXPECT_EQ(d->d_type, DT_DIR);
			} else if (strcmp(d->d_name, "..") == 0) {
				seen_dotdot = true;
				EXPECT_EQ(d->d_type, DT_DIR);
			} else if (strcmp(d->d_name, "f1") == 0) {
				seen_f1 = true;
				EXPECT_TRUE(d->d_type == DT_REG || d->d_type == DT_UNKNOWN);
			} else if (strcmp(d->d_name, "f2") == 0) {
				seen_f2 = true;
				EXPECT_TRUE(d->d_type == DT_REG || d->d_type == DT_UNKNOWN);
			} else if (strcmp(d->d_name, "sub") == 0) {
				seen_sub = true;
				EXPECT_TRUE(d->d_type == DT_DIR || d->d_type == DT_UNKNOWN);
			} else if (strcmp(d->d_name, "sym") == 0) {
				seen_sym = true;
				EXPECT_TRUE(d->d_type == DT_LNK || d->d_type == DT_UNKNOWN);
			}
			pos += d->d_reclen;
		}
	}

	EXPECT_EQ(total_entries, 6);
	EXPECT_TRUE(seen_dot);
	EXPECT_TRUE(seen_dotdot);
	EXPECT_TRUE(seen_f1);
	EXPECT_TRUE(seen_f2);
	EXPECT_TRUE(seen_sub);
	EXPECT_TRUE(seen_sym);

	/* Rewind with lseek(0, SEEK_SET) and re-read full directory */
	ASSERT_EQ(lseek(gd_fd, 0, SEEK_SET), 0);
	int reread = 0;
	while ((nread = raw_getdents64(gd_fd, buf, sizeof(buf))) > 0) {
		for (long pos = 0; pos < nread;) {
			struct k_dirent64 *d = (struct k_dirent64 *)(buf + pos);
			reread++;
			pos += d->d_reclen;
		}
	}
	EXPECT_EQ(nread, 0);
	EXPECT_EQ(reread, 6);

	/* Seek to mid_off (after entry 2) and expect remaining 4 entries */
	ASSERT_NE(mid_off, -1);
	ASSERT_EQ(lseek(gd_fd, (off_t)mid_off, SEEK_SET), (off_t)mid_off);
	int tail_entries = 0;
	while ((nread = raw_getdents64(gd_fd, buf, sizeof(buf))) > 0) {
		for (long pos = 0; pos < nread;) {
			struct k_dirent64 *d = (struct k_dirent64 *)(buf + pos);
			tail_entries++;
			pos += d->d_reclen;
		}
	}
	EXPECT_EQ(tail_entries, 4);

	close(gd_fd);
}

TEST_HARNESS_MAIN
