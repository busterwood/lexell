// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for chmod(2), fchmod(2), fchmodat(2), fchmodat2(2),
 * chown(2), fchown(2), lchown(2), fchownat(2), and umask(2)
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

#ifndef SYS_chmod
#define SYS_chmod 90
#endif
#ifndef SYS_fchmod
#define SYS_fchmod 91
#endif
#ifndef SYS_chown
#define SYS_chown 92
#endif
#ifndef SYS_fchown
#define SYS_fchown 93
#endif
#ifndef SYS_lchown
#define SYS_lchown 94
#endif
#ifndef SYS_umask
#define SYS_umask 95
#endif
#ifndef SYS_fchownat
#define SYS_fchownat 260
#endif
#ifndef SYS_fchmodat
#define SYS_fchmodat 268
#endif
#ifndef SYS_fchmodat2
#define SYS_fchmodat2 452
#endif

static int raw_chmod(const char *path, mode_t mode)
{
	return (int)syscall(SYS_chmod, path, mode);
}

static int raw_fchmod(int fd, mode_t mode)
{
	return (int)syscall(SYS_fchmod, fd, mode);
}

static int raw_fchmodat(int dfd, const char *path, mode_t mode)
{
	return (int)syscall(SYS_fchmodat, dfd, path, mode);
}

static int raw_fchmodat2(int dfd, const char *path, mode_t mode, int flags)
{
	return (int)syscall(SYS_fchmodat2, dfd, path, mode, flags);
}

static int raw_chown(const char *path, uid_t uid, gid_t gid)
{
	return (int)syscall(SYS_chown, path, uid, gid);
}

static int raw_fchown(int fd, uid_t uid, gid_t gid)
{
	return (int)syscall(SYS_fchown, fd, uid, gid);
}

static int raw_lchown(const char *path, uid_t uid, gid_t gid)
{
	return (int)syscall(SYS_lchown, path, uid, gid);
}

static int raw_fchownat(int dfd, const char *path, uid_t uid, gid_t gid, int flags)
{
	return (int)syscall(SYS_fchownat, dfd, path, uid, gid, flags);
}

static mode_t raw_umask(mode_t mask)
{
	return (mode_t)syscall(SYS_umask, mask);
}

FIXTURE(perm_fs)
{
	char base[PATH_MAX];
	int dfd;
};

FIXTURE_VARIANT(perm_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(perm_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(perm_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(perm_fs)
{
	int fd;

	if (access(variant->prefix, W_OK | X_OK) != 0)
		SKIP(return, "prefix %s not writable (errno=%d)",
		     variant->prefix, errno);

	snprintf(self->base, sizeof(self->base), "%s/ksft_perm.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);

	fd = openat(self->dfd, "reg", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	close(fd);
	ASSERT_EQ(symlinkat("reg", self->dfd, "sym"), 0);
}

FIXTURE_TEARDOWN(perm_fs)
{
	const char *files[] = { "reg", "sym", "umask_f" };
	if (self->dfd >= 0) {
		for (size_t i = 0; i < ARRAY_SIZE(files); i++)
			unlinkat(self->dfd, files[i], 0);
		unlinkat(self->dfd, "umask_d", AT_REMOVEDIR);
		close(self->dfd);
		rmdir(self->base);
	}
}

TEST_F(perm_fs, chmod_fchmod_fchmodat_fchmodat2)
{
	char p_reg[PATH_MAX], p_sym[PATH_MAX], p_bad[PATH_MAX];
	struct stat st;
	int fd;

	snprintf(p_reg, sizeof(p_reg), "%s/reg", self->base);
	snprintf(p_sym, sizeof(p_sym), "%s/sym", self->base);

	/* chmod follows symlink and modifies target */
	ASSERT_EQ(raw_chmod(p_reg, 0751), 0);
	ASSERT_EQ(stat(p_reg, &st), 0);
	EXPECT_EQ(st.st_mode & 07777, 0751);

	ASSERT_EQ(raw_chmod(p_sym, 0640), 0);
	ASSERT_EQ(stat(p_reg, &st), 0);
	EXPECT_EQ(st.st_mode & 07777, 0640);

	/* fchmod on open fd + bad fd */
	fd = open(p_reg, O_RDONLY);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(raw_fchmod(fd, 0600), 0);
	ASSERT_EQ(fstat(fd, &st), 0);
	EXPECT_EQ(st.st_mode & 07777, 0600);
	close(fd);

	errno = 0;
	EXPECT_EQ(raw_fchmod(-1, 0644), -1);
	EXPECT_EQ(errno, EBADF);

	/* fchmodat relative to dfd */
	ASSERT_EQ(raw_fchmodat(self->dfd, "reg", 0755), 0);
	ASSERT_EQ(fstatat(self->dfd, "reg", &st, 0), 0);
	EXPECT_EQ(st.st_mode & 07777, 0755);

	/* fchmodat2 with 0, AT_SYMLINK_NOFOLLOW on reg, and invalid flags */
	ASSERT_EQ(raw_fchmodat2(self->dfd, "reg", 0640, 0), 0);
	ASSERT_EQ(fstatat(self->dfd, "reg", &st, 0), 0);
	EXPECT_EQ(st.st_mode & 07777, 0640);

	ASSERT_EQ(raw_fchmodat2(self->dfd, "reg", 0600, AT_SYMLINK_NOFOLLOW), 0);
	ASSERT_EQ(fstatat(self->dfd, "reg", &st, 0), 0);
	EXPECT_EQ(st.st_mode & 07777, 0600);

	/* fchmodat2(sym, AT_SYMLINK_NOFOLLOW) must NOT alter target reg */
	int r = raw_fchmodat2(self->dfd, "sym", 0777, AT_SYMLINK_NOFOLLOW);
	EXPECT_TRUE(r == 0 || (r == -1 && errno == EOPNOTSUPP));
	ASSERT_EQ(fstatat(self->dfd, "reg", &st, 0), 0);
	EXPECT_EQ(st.st_mode & 07777, 0600);

	errno = 0;
	EXPECT_EQ(raw_fchmodat2(self->dfd, "reg", 0644, 0x8000), -1);
	EXPECT_EQ(errno, EINVAL);

	/* ENOENT / ENOTDIR */
	snprintf(p_bad, sizeof(p_bad), "%s/reg/child", self->base);
	errno = 0;
	EXPECT_EQ(raw_chmod(p_bad, 0644), -1);
	EXPECT_EQ(errno, ENOTDIR);

	errno = 0;
	EXPECT_EQ(raw_fchmodat(self->dfd, "missing", 0644), -1);
	EXPECT_EQ(errno, ENOENT);
}

TEST_F(perm_fs, chown_fchown_lchown_fchownat)
{
	char p_reg[PATH_MAX], p_sym[PATH_MAX];
	struct stat st_reg, st_sym;
	int fd;

	snprintf(p_reg, sizeof(p_reg), "%s/reg", self->base);
	snprintf(p_sym, sizeof(p_sym), "%s/sym", self->base);

	if (geteuid() == 0) {
		/* Root: test full uid/gid modifications + symlink vs target */
		ASSERT_EQ(raw_chown(p_reg, 1234, 5678), 0);
		ASSERT_EQ(stat(p_reg, &st_reg), 0);
		EXPECT_EQ(st_reg.st_uid, (uid_t)1234);
		EXPECT_EQ(st_reg.st_gid, (gid_t)5678);

		/* -1 preserves existing uid or gid */
		ASSERT_EQ(raw_chown(p_reg, (uid_t)-1, 4321), 0);
		ASSERT_EQ(stat(p_reg, &st_reg), 0);
		EXPECT_EQ(st_reg.st_uid, (uid_t)1234);
		EXPECT_EQ(st_reg.st_gid, (gid_t)4321);

		/* fchown */
		fd = open(p_reg, O_RDONLY);
		ASSERT_GE(fd, 0);
		ASSERT_EQ(raw_fchown(fd, 1111, 2222), 0);
		ASSERT_EQ(fstat(fd, &st_reg), 0);
		EXPECT_EQ(st_reg.st_uid, (uid_t)1111);
		EXPECT_EQ(st_reg.st_gid, (gid_t)2222);
		close(fd);

		/* chown on symlink follows to target; lchown modifies symlink only */
		ASSERT_EQ(raw_lchown(p_sym, 3333, 4444), 0);
		ASSERT_EQ(lstat(p_sym, &st_sym), 0);
		EXPECT_EQ(st_sym.st_uid, (uid_t)3333);
		EXPECT_EQ(st_sym.st_gid, (gid_t)4444);
		ASSERT_EQ(stat(p_reg, &st_reg), 0);
		EXPECT_EQ(st_reg.st_uid, (uid_t)1111);
		EXPECT_EQ(st_reg.st_gid, (gid_t)2222);

		ASSERT_EQ(raw_chown(p_sym, 5555, 6666), 0);
		ASSERT_EQ(stat(p_reg, &st_reg), 0);
		EXPECT_EQ(st_reg.st_uid, (uid_t)5555);
		EXPECT_EQ(st_reg.st_gid, (gid_t)6666);
		ASSERT_EQ(lstat(p_sym, &st_sym), 0);
		EXPECT_EQ(st_sym.st_uid, (uid_t)3333);
		EXPECT_EQ(st_sym.st_gid, (gid_t)4444);

		/* fchownat with AT_SYMLINK_NOFOLLOW vs 0 */
		ASSERT_EQ(raw_fchownat(self->dfd, "sym", 7777, 8888,
				       AT_SYMLINK_NOFOLLOW), 0);
		ASSERT_EQ(lstat(p_sym, &st_sym), 0);
		EXPECT_EQ(st_sym.st_uid, (uid_t)7777);
		EXPECT_EQ(st_sym.st_gid, (gid_t)8888);
		ASSERT_EQ(stat(p_reg, &st_reg), 0);
		EXPECT_EQ(st_reg.st_uid, (uid_t)5555);
	} else {
		/* Non-root host sanity check: same-uid no-ops + EPERM on uid 0 */
		uid_t u = getuid();
		gid_t g = getgid();
		EXPECT_EQ(raw_chown(p_reg, u, g), 0);
		fd = open(p_reg, O_RDONLY);
		ASSERT_GE(fd, 0);
		EXPECT_EQ(raw_fchown(fd, u, g), 0);
		close(fd);
		EXPECT_EQ(raw_lchown(p_sym, u, g), 0);
		EXPECT_EQ(raw_fchownat(self->dfd, "sym", u, g, AT_SYMLINK_NOFOLLOW), 0);

		errno = 0;
		EXPECT_EQ(raw_chown(p_reg, 0, 0), -1);
		EXPECT_EQ(errno, EPERM);
	}

	/* Invalid fchownat flags & bad fd */
	errno = 0;
	EXPECT_EQ(raw_fchownat(self->dfd, "reg", getuid(), getgid(), 0x8000), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(raw_fchown(-1, getuid(), getgid()), -1);
	EXPECT_EQ(errno, EBADF);
}

TEST_F(perm_fs, umask_open_and_mkdir_masking)
{
	mode_t orig_mask, prev;
	struct stat st;
	int fd;

	orig_mask = raw_umask(0027);

	fd = openat(self->dfd, "umask_f", O_CREAT | O_WRONLY | O_TRUNC, 0666);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(fstat(fd, &st), 0);
	EXPECT_EQ(st.st_mode & 0777, 0640);
	close(fd);

	ASSERT_EQ(mkdirat(self->dfd, "umask_d", 0777), 0);
	ASSERT_EQ(fstatat(self->dfd, "umask_d", &st, 0), 0);
	EXPECT_EQ(st.st_mode & 0777, 0750);

	/* Second umask call returns previous 0027 */
	prev = raw_umask(0077);
	EXPECT_EQ(prev, (mode_t)0027);

	unlinkat(self->dfd, "umask_f", 0);
	fd = openat(self->dfd, "umask_f", O_CREAT | O_WRONLY | O_TRUNC, 0666);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(fstat(fd, &st), 0);
	EXPECT_EQ(st.st_mode & 0777, 0600);
	close(fd);

	/* Restore original umask */
	prev = raw_umask(orig_mask);
	EXPECT_EQ(prev, (mode_t)0077);
}

TEST_HARNESS_MAIN
