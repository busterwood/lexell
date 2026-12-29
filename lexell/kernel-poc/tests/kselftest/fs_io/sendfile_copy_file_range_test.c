// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for sendfile(2) and copy_file_range(2)
 * across VFS (/tmp), ext4 (/mnt), and cross-FS (VFS <-> ext4).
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

#ifndef SYS_sendfile
#define SYS_sendfile 40
#endif
#ifndef SYS_copy_file_range
#define SYS_copy_file_range 326
#endif

static ssize_t raw_sendfile(int out_fd, int in_fd, off_t *offset, size_t count)
{
	return (ssize_t)syscall(SYS_sendfile, out_fd, in_fd, offset, count);
}

static ssize_t raw_copy_file_range(int fd_in, off_t *off_in,
				   int fd_out, off_t *off_out,
				   size_t len, unsigned int flags)
{
	return (ssize_t)syscall(SYS_copy_file_range, fd_in, off_in,
				fd_out, off_out, len, flags);
}

FIXTURE(copy_fs)
{
	char base[PATH_MAX];
	int dfd;
};

FIXTURE_VARIANT(copy_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(copy_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(copy_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(copy_fs)
{
	snprintf(self->base, sizeof(self->base), "%s/ksft_copy.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);
}

FIXTURE_TEARDOWN(copy_fs)
{
	unlinkat(self->dfd, "src", 0);
	unlinkat(self->dfd, "dst", 0);
	unlinkat(self->dfd, "app", 0);
	unlinkat(self->dfd, "sub", AT_REMOVEDIR);
	if (self->dfd >= 0)
		close(self->dfd);
	rmdir(self->base);
}

TEST_F(copy_fs, sendfile_offsets_and_pipe)
{
	char buf[32];
	off_t off;
	int in_fd, out_fd, pfd[2];

	in_fd = openat(self->dfd, "src", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(in_fd, 0);
	ASSERT_EQ(write(in_fd, "0123456789ABCDEF", 16), 16);
	ASSERT_EQ(lseek(in_fd, 2, SEEK_SET), 2);

	out_fd = openat(self->dfd, "dst", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(out_fd, 0);

	/* Explicit &off: reads from off, updates *off, preserves in_fd offset, updates out_fd offset */
	off = 4;
	EXPECT_EQ(raw_sendfile(out_fd, in_fd, &off, 5), 5);
	EXPECT_EQ(off, 9);
	EXPECT_EQ(lseek(in_fd, 0, SEEK_CUR), 2);
	EXPECT_EQ(lseek(out_fd, 0, SEEK_CUR), 5);

	/* NULL offset: uses and updates in_fd offset */
	EXPECT_EQ(raw_sendfile(out_fd, in_fd, NULL, 3), 3);
	EXPECT_EQ(lseek(in_fd, 0, SEEK_CUR), 5);
	EXPECT_EQ(lseek(out_fd, 0, SEEK_CUR), 8);

	/* Request past EOF returns remaining bytes, then 0 at EOF */
	off = 14;
	EXPECT_EQ(raw_sendfile(out_fd, in_fd, &off, 100), 2);
	EXPECT_EQ(off, 16);
	EXPECT_EQ(raw_sendfile(out_fd, in_fd, &off, 10), 0);

	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(pread(out_fd, buf, sizeof(buf), 0), 10);
	EXPECT_STREQ(buf, "45678234EF");

	/* sendfile into a pipe */
	ASSERT_EQ(pipe(pfd), 0);
	off = 0;
	ssize_t n_sf = raw_sendfile(pfd[1], in_fd, &off, 4);
	EXPECT_EQ(n_sf, 4);
	EXPECT_EQ(off, 4);
	close(pfd[1]);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(read(pfd[0], buf, 4), 4);
	EXPECT_STREQ(buf, "0123");

	close(pfd[0]);
	close(in_fd);
	close(out_fd);
}

TEST_F(copy_fs, copy_file_range_offsets_and_same_file)
{
	char buf[32];
	off_t off_in, off_out;
	int in_fd, out_fd;

	in_fd = openat(self->dfd, "src", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(in_fd, 0);
	ASSERT_EQ(write(in_fd, "ABCDEFGHIJKLMNOP", 16), 16);
	ASSERT_EQ(lseek(in_fd, 1, SEEK_SET), 1);

	out_fd = openat(self->dfd, "dst", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(out_fd, 0);
	ASSERT_EQ(write(out_fd, "xxxxxxxxxx", 10), 10);
	ASSERT_EQ(lseek(out_fd, 2, SEEK_SET), 2);

	/* Explicit off_in and off_out preserve both fd offsets */
	off_in = 4;
	off_out = 3;
	EXPECT_EQ(raw_copy_file_range(in_fd, &off_in, out_fd, &off_out, 4, 0), 4);
	EXPECT_EQ(off_in, 8);
	EXPECT_EQ(off_out, 7);
	EXPECT_EQ(lseek(in_fd, 0, SEEK_CUR), 1);
	EXPECT_EQ(lseek(out_fd, 0, SEEK_CUR), 2);

	/* NULL off_in and NULL off_out update both fd offsets */
	EXPECT_EQ(raw_copy_file_range(in_fd, NULL, out_fd, NULL, 2, 0), 2);
	EXPECT_EQ(lseek(in_fd, 0, SEEK_CUR), 3);
	EXPECT_EQ(lseek(out_fd, 0, SEEK_CUR), 4);

	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(pread(out_fd, buf, sizeof(buf), 0), 10);
	/* out started as "xxxxxxxxxx", wrote "EFGH" at [3..7), "BC" at [2..4) -> "xxBCFGHxxx" */
	EXPECT_STREQ(buf, "xxBCFGHxxx");

	/* Same-file non-overlapping copy succeeds */
	off_in = 0;
	off_out = 8;
	EXPECT_EQ(raw_copy_file_range(in_fd, &off_in, in_fd, &off_out, 4, 0), 4);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(pread(in_fd, buf, 16, 0), 16);
	EXPECT_STREQ(buf, "ABCDEFGHABCDMNOP");

	/* Same-file overlapping copy -> EINVAL */
	off_in = 0;
	off_out = 2;
	errno = 0;
	EXPECT_EQ(raw_copy_file_range(in_fd, &off_in, in_fd, &off_out, 4, 0), -1);
	EXPECT_EQ(errno, EINVAL);

	close(in_fd);
	close(out_fd);
}

TEST_F(copy_fs, errors_and_validation)
{
	off_t neg = -5;
	int fd_ro, fd_wo, fd_app, dir_fd, pfd[2];

	fd_ro = openat(self->dfd, "src", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd_ro, 0);
	ASSERT_EQ(write(fd_ro, "abcdefgh", 8), 8);
	close(fd_ro);

	fd_ro = openat(self->dfd, "src", O_RDONLY, 0);
	ASSERT_GE(fd_ro, 0);
	fd_wo = openat(self->dfd, "dst", O_CREAT | O_WRONLY | O_TRUNC, 0644);
	ASSERT_GE(fd_wo, 0);
	fd_app = openat(self->dfd, "app", O_CREAT | O_WRONLY | O_APPEND, 0644);
	ASSERT_GE(fd_app, 0);
	ASSERT_EQ(mkdirat(self->dfd, "sub", 0755), 0);
	dir_fd = openat(self->dfd, "sub", O_RDONLY | O_DIRECTORY);
	ASSERT_GE(dir_fd, 0);
	ASSERT_EQ(pipe(pfd), 0);

	/* Bad FDs / wrong open modes */
	errno = 0;
	EXPECT_EQ(raw_sendfile(-1, fd_ro, NULL, 4), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_sendfile(fd_ro, fd_ro, NULL, 4), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_sendfile(fd_wo, fd_wo, NULL, 4), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_sendfile(fd_app, fd_ro, NULL, 4), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(raw_copy_file_range(-1, NULL, fd_wo, NULL, 4, 0), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_copy_file_range(fd_wo, NULL, fd_wo, NULL, 4, 0), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_copy_file_range(fd_ro, NULL, fd_ro, NULL, 4, 0), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_copy_file_range(fd_ro, NULL, fd_app, NULL, 4, 0), -1);
	EXPECT_EQ(errno, EBADF);

	/* Directories */
	errno = 0;
	EXPECT_EQ(raw_sendfile(fd_wo, dir_fd, NULL, 4), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_copy_file_range(dir_fd, NULL, fd_wo, NULL, 4, 0), -1);
	EXPECT_EQ(errno, EISDIR);
	errno = 0;
	EXPECT_EQ(raw_copy_file_range(fd_ro, NULL, dir_fd, NULL, 4, 0), -1);
	EXPECT_EQ(errno, EISDIR);

	/* Negative offsets / bad flags / pipe on copy_file_range / EFAULT */
	errno = 0;
	EXPECT_EQ(raw_sendfile(fd_wo, fd_ro, &neg, 4), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_sendfile(fd_wo, fd_ro, (off_t *)0x10, 4), -1);
	EXPECT_EQ(errno, EFAULT);

	neg = -5;
	errno = 0;
	EXPECT_EQ(raw_copy_file_range(fd_ro, &neg, fd_wo, NULL, 4, 0), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_copy_file_range(fd_ro, NULL, fd_wo, &neg, 4, 0), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_copy_file_range(fd_ro, NULL, fd_wo, NULL, 4, 1), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_copy_file_range(pfd[0], NULL, fd_wo, NULL, 4, 0), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_copy_file_range(fd_ro, (off_t *)0x10, fd_wo, NULL, 4, 0), -1);
	EXPECT_EQ(errno, EFAULT);

	close(pfd[0]);
	close(pfd[1]);
	close(dir_fd);
	close(fd_app);
	close(fd_wo);
	close(fd_ro);
}

TEST(cross_fs_sendfile_and_copy_file_range)
{
	char d_vfs[] = "/tmp/ksft_xfs_v.XXXXXX";
	char d_ext4[] = "/mnt/ksft_xfs_e.XXXXXX";
	char p_v[PATH_MAX], p_e[PATH_MAX], buf[32];
	int fd_v, fd_e;
	off_t off;

	if (access("/mnt", W_OK) != 0 && geteuid() != 0)
		SKIP(return, "/mnt not writable as non-root");

	ASSERT_NE(mkdtemp(d_vfs), NULL);
	ASSERT_NE(mkdtemp(d_ext4), NULL);
	snprintf(p_v, sizeof(p_v), "%s/vfs_file", d_vfs);
	snprintf(p_e, sizeof(p_e), "%s/ext4_file", d_ext4);

	fd_v = open(p_v, O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd_v, 0);
	fd_e = open(p_e, O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd_e, 0);

	ASSERT_EQ(write(fd_v, "VFS_PAYLOAD_1234", 16), 16);

	/* VFS -> ext4 via sendfile */
	off = 4;
	EXPECT_EQ(raw_sendfile(fd_e, fd_v, &off, 7), 7);
	EXPECT_EQ(off, 11);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(pread(fd_e, buf, sizeof(buf), 0), 7);
	EXPECT_STREQ(buf, "PAYLOAD");

	/* ext4 -> VFS via copy_file_range */
	off = 0;
	off_t off_v = 16;
	EXPECT_EQ(raw_copy_file_range(fd_e, &off, fd_v, &off_v, 7, 0), 7);
	EXPECT_EQ(off, 7);
	EXPECT_EQ(off_v, 23);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(pread(fd_v, buf, sizeof(buf), 0), 23);
	EXPECT_STREQ(buf, "VFS_PAYLOAD_1234PAYLOAD");

	/* VFS -> ext4 via copy_file_range */
	ASSERT_EQ(ftruncate(fd_e, 0), 0);
	off_v = 0;
	off = 0;
	EXPECT_EQ(raw_copy_file_range(fd_v, &off_v, fd_e, &off, 11, 0), 11);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(pread(fd_e, buf, sizeof(buf), 0), 11);
	EXPECT_STREQ(buf, "VFS_PAYLOAD");

	/* ext4 -> VFS via sendfile */
	ASSERT_EQ(ftruncate(fd_v, 0), 0);
	ASSERT_EQ(lseek(fd_v, 0, SEEK_SET), 0);
	off = 4;
	EXPECT_EQ(raw_sendfile(fd_v, fd_e, &off, 7), 7);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(pread(fd_v, buf, sizeof(buf), 0), 7);
	EXPECT_STREQ(buf, "PAYLOAD");

	close(fd_v);
	close(fd_e);
	unlink(p_v);
	unlink(p_e);
	rmdir(d_vfs);
	rmdir(d_ext4);
}

TEST_HARNESS_MAIN
