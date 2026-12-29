// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for utime(2), utimes(2), futimesat(2), and utimensat(2)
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
#include <sys/time.h>
#include <time.h>
#include <unistd.h>
#include <utime.h>

#include "kselftest_harness.h"

#ifndef SYS_utime
#define SYS_utime 132
#endif
#ifndef SYS_utimes
#define SYS_utimes 235
#endif
#ifndef SYS_futimesat
#define SYS_futimesat 261
#endif
#ifndef SYS_utimensat
#define SYS_utimensat 280
#endif

#ifndef UTIME_NOW
#define UTIME_NOW ((1l << 30) - 1l)
#endif
#ifndef UTIME_OMIT
#define UTIME_OMIT ((1l << 30) - 2l)
#endif

static int raw_utime(const char *path, const struct utimbuf *times)
{
	return (int)syscall(SYS_utime, path, times);
}

static int raw_utimes(const char *path, const struct timeval times[2])
{
	return (int)syscall(SYS_utimes, path, times);
}

static int raw_futimesat(int dfd, const char *path, const struct timeval times[2])
{
	return (int)syscall(SYS_futimesat, dfd, path, times);
}

static int raw_utimensat(int dfd, const char *path,
			 const struct timespec times[2], int flags)
{
	return (int)syscall(SYS_utimensat, dfd, path, times, flags);
}

FIXTURE(time_fs)
{
	char base[PATH_MAX];
	int dfd;
};

FIXTURE_VARIANT(time_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(time_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(time_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(time_fs)
{
	int fd;

	if (access(variant->prefix, W_OK | X_OK) != 0)
		SKIP(return, "prefix %s not writable (errno=%d)",
		     variant->prefix, errno);

	snprintf(self->base, sizeof(self->base), "%s/ksft_time.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);

	fd = openat(self->dfd, "reg", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	close(fd);
	ASSERT_EQ(symlinkat("reg", self->dfd, "sym"), 0);
}

FIXTURE_TEARDOWN(time_fs)
{
	if (self->dfd >= 0) {
		unlinkat(self->dfd, "sym", 0);
		unlinkat(self->dfd, "reg", 0);
		close(self->dfd);
		rmdir(self->base);
	}
}

TEST_F(time_fs, utime_utimes_futimesat)
{
	char p_reg[PATH_MAX], p_bad[PATH_MAX];
	struct utimbuf utb;
	struct timeval tv[2];
	struct stat st;
	time_t now;

	snprintf(p_reg, sizeof(p_reg), "%s/reg", self->base);

	/* utime explicit */
	utb.actime = 1000000000L;
	utb.modtime = 1234567890L;
	ASSERT_EQ(raw_utime(p_reg, &utb), 0);
	ASSERT_EQ(stat(p_reg, &st), 0);
	EXPECT_EQ(st.st_atime, 1000000000L);
	EXPECT_EQ(st.st_mtime, 1234567890L);

	/* utime NULL sets current time */
	now = time(NULL);
	ASSERT_EQ(raw_utime(p_reg, NULL), 0);
	ASSERT_EQ(stat(p_reg, &st), 0);
	EXPECT_GE(st.st_atime, now - 2);
	EXPECT_GE(st.st_mtime, now - 2);

	/* utimes explicit & NULL */
	tv[0].tv_sec = 1111111111L;
	tv[0].tv_usec = 250000;
	tv[1].tv_sec = 1222222222L;
	tv[1].tv_usec = 500000;
	ASSERT_EQ(raw_utimes(p_reg, tv), 0);
	ASSERT_EQ(stat(p_reg, &st), 0);
	EXPECT_EQ(st.st_atim.tv_sec, 1111111111L);
	EXPECT_EQ(st.st_mtim.tv_sec, 1222222222L);
	EXPECT_EQ(st.st_atim.tv_nsec, 250000000L);
	EXPECT_EQ(st.st_mtim.tv_nsec, 500000000L);

	/* Invalid tv_usec >= 1e6 or < 0 -> EINVAL */
	tv[0].tv_usec = 1000000;
	errno = 0;
	EXPECT_EQ(raw_utimes(p_reg, tv), -1);
	EXPECT_EQ(errno, EINVAL);

	tv[0].tv_usec = -1;
	errno = 0;
	EXPECT_EQ(raw_utimes(p_reg, tv), -1);
	EXPECT_EQ(errno, EINVAL);

	/* futimesat relative to self->dfd and NULL */
	tv[0].tv_sec = 1333333333L;
	tv[0].tv_usec = 1000;
	tv[1].tv_sec = 1444444444L;
	tv[1].tv_usec = 2000;
	ASSERT_EQ(raw_futimesat(self->dfd, "reg", tv), 0);
	ASSERT_EQ(fstatat(self->dfd, "reg", &st, 0), 0);
	EXPECT_EQ(st.st_atim.tv_sec, 1333333333L);
	EXPECT_EQ(st.st_mtim.tv_sec, 1444444444L);

	tv[1].tv_usec = 1000000;
	errno = 0;
	EXPECT_EQ(raw_futimesat(self->dfd, "reg", tv), -1);
	EXPECT_EQ(errno, EINVAL);

	now = time(NULL);
	ASSERT_EQ(raw_futimesat(self->dfd, "reg", NULL), 0);
	ASSERT_EQ(fstatat(self->dfd, "reg", &st, 0), 0);
	EXPECT_GE(st.st_mtime, now - 2);

	/* Error paths */
	snprintf(p_bad, sizeof(p_bad), "%s/missing", self->base);
	errno = 0;
	EXPECT_EQ(raw_utime(p_bad, NULL), -1);
	EXPECT_EQ(errno, ENOENT);

	snprintf(p_bad, sizeof(p_bad), "%s/reg/child", self->base);
	errno = 0;
	EXPECT_EQ(raw_utime(p_bad, NULL), -1);
	EXPECT_EQ(errno, ENOTDIR);

	errno = 0;
	EXPECT_EQ(raw_futimesat(-1, "reg", NULL), -1);
	EXPECT_EQ(errno, EBADF);
}

TEST_F(time_fs, utimensat_now_omit_and_nofollow)
{
	struct timespec ts[2];
	struct stat st_reg, st_sym;
	time_t now;
	int fd;

	/* Explicit sec/nsec */
	ts[0].tv_sec = 1500000000L;
	ts[0].tv_nsec = 123456789L;
	ts[1].tv_sec = 1600000000L;
	ts[1].tv_nsec = 987654321L;
	ASSERT_EQ(raw_utimensat(self->dfd, "reg", ts, 0), 0);
	ASSERT_EQ(fstatat(self->dfd, "reg", &st_reg, 0), 0);
	EXPECT_EQ(st_reg.st_atim.tv_sec, 1500000000L);
	EXPECT_EQ(st_reg.st_atim.tv_nsec, 123456789L);
	EXPECT_EQ(st_reg.st_mtim.tv_sec, 1600000000L);
	EXPECT_EQ(st_reg.st_mtim.tv_nsec, 987654321L);

	/* UTIME_NOW for atime, UTIME_OMIT for mtime */
	now = time(NULL);
	ts[0].tv_sec = 0;
	ts[0].tv_nsec = UTIME_NOW;
	ts[1].tv_sec = 12345;
	ts[1].tv_nsec = UTIME_OMIT;
	ASSERT_EQ(raw_utimensat(self->dfd, "reg", ts, 0), 0);
	ASSERT_EQ(fstatat(self->dfd, "reg", &st_reg, 0), 0);
	EXPECT_GE(st_reg.st_atim.tv_sec, now - 2);
	EXPECT_EQ(st_reg.st_mtim.tv_sec, 1600000000L);
	EXPECT_EQ(st_reg.st_mtim.tv_nsec, 987654321L);

	/* UTIME_OMIT for atime, UTIME_NOW for mtime */
	ts[0].tv_sec = 0;
	ts[0].tv_nsec = 555L;
	ts[1].tv_sec = 777L;
	ts[1].tv_nsec = 888L;
	ASSERT_EQ(raw_utimensat(self->dfd, "reg", ts, 0), 0);

	now = time(NULL);
	ts[0].tv_sec = 99999;
	ts[0].tv_nsec = UTIME_OMIT;
	ts[1].tv_sec = 0;
	ts[1].tv_nsec = UTIME_NOW;
	ASSERT_EQ(raw_utimensat(self->dfd, "reg", ts, 0), 0);
	ASSERT_EQ(fstatat(self->dfd, "reg", &st_reg, 0), 0);
	EXPECT_EQ(st_reg.st_atim.tv_sec, 0);
	EXPECT_EQ(st_reg.st_atim.tv_nsec, 555L);
	EXPECT_GE(st_reg.st_mtim.tv_sec, now - 2);

	/* AT_SYMLINK_NOFOLLOW updates symlink timestamps without touching target */
	ts[0].tv_sec = 1700000000L;
	ts[0].tv_nsec = 111L;
	ts[1].tv_sec = 1700000001L;
	ts[1].tv_nsec = 222L;
	ASSERT_EQ(raw_utimensat(self->dfd, "sym", ts, AT_SYMLINK_NOFOLLOW), 0);
	ASSERT_EQ(fstatat(self->dfd, "sym", &st_sym, AT_SYMLINK_NOFOLLOW), 0);
	EXPECT_EQ(st_sym.st_atim.tv_sec, 1700000000L);
	EXPECT_EQ(st_sym.st_mtim.tv_sec, 1700000001L);

	ASSERT_EQ(fstatat(self->dfd, "reg", &st_reg, 0), 0);
	EXPECT_EQ(st_reg.st_atim.tv_sec, 0);

	/* Without AT_SYMLINK_NOFOLLOW updates target, not symlink */
	ts[0].tv_sec = 1711111111L;
	ts[0].tv_nsec = 0;
	ts[1].tv_sec = 1722222222L;
	ts[1].tv_nsec = 0;
	ASSERT_EQ(raw_utimensat(self->dfd, "sym", ts, 0), 0);
	ASSERT_EQ(fstatat(self->dfd, "reg", &st_reg, 0), 0);
	EXPECT_EQ(st_reg.st_atim.tv_sec, 1711111111L);
	EXPECT_EQ(st_reg.st_mtim.tv_sec, 1722222222L);
	ASSERT_EQ(fstatat(self->dfd, "sym", &st_sym, AT_SYMLINK_NOFOLLOW), 0);
	EXPECT_EQ(st_sym.st_atim.tv_sec, 1700000000L);

	/* fd-based utimensat(fd, NULL, ...) */
	fd = openat(self->dfd, "reg", O_RDONLY);
	ASSERT_GE(fd, 0);
	ts[0].tv_sec = 1400000000L;
	ts[0].tv_nsec = 333L;
	ts[1].tv_sec = 1400000001L;
	ts[1].tv_nsec = 444L;
	ASSERT_EQ(raw_utimensat(fd, NULL, ts, 0), 0);
	ASSERT_EQ(fstat(fd, &st_reg), 0);
	EXPECT_EQ(st_reg.st_atim.tv_sec, 1400000000L);
	EXPECT_EQ(st_reg.st_mtim.tv_sec, 1400000001L);
	close(fd);

	/* Invalid tv_nsec and invalid flags -> EINVAL */
	ts[0].tv_sec = 0;
	ts[0].tv_nsec = 1000000000L;
	ts[1].tv_sec = 0;
	ts[1].tv_nsec = 0;
	errno = 0;
	EXPECT_EQ(raw_utimensat(self->dfd, "reg", ts, 0), -1);
	EXPECT_EQ(errno, EINVAL);

	ts[0].tv_nsec = -1;
	errno = 0;
	EXPECT_EQ(raw_utimensat(self->dfd, "reg", ts, 0), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(raw_utimensat(self->dfd, "reg", NULL, 0x8000), -1);
	EXPECT_EQ(errno, EINVAL);
}

TEST_HARNESS_MAIN
