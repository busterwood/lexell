// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for lseek(2) across VFS (/tmp) and ext4 (/mnt).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_lseek
#define SYS_lseek 8
#endif
#ifndef SEEK_DATA
#define SEEK_DATA 3
#endif
#ifndef SEEK_HOLE
#define SEEK_HOLE 4
#endif

static off_t raw_lseek(int fd, off_t offset, int whence)
{
	return (off_t)syscall(SYS_lseek, fd, offset, whence);
}

FIXTURE(lseek_fs)
{
	char base[PATH_MAX];
	int dfd;
};

FIXTURE_VARIANT(lseek_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(lseek_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(lseek_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(lseek_fs)
{
	snprintf(self->base, sizeof(self->base), "%s/ksft_lseek.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);
}

FIXTURE_TEARDOWN(lseek_fs)
{
	unlinkat(self->dfd, "f", 0);
	unlinkat(self->dfd, "sparse", 0);
	if (self->dfd >= 0)
		close(self->dfd);
	rmdir(self->base);
}

TEST_F(lseek_fs, set_cur_end_and_sparse_extend)
{
	char buf[32];
	int fd;

	fd = openat(self->dfd, "f", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(write(fd, "0123456789", 10), 10);

	/* SEEK_SET */
	EXPECT_EQ(raw_lseek(fd, 4, SEEK_SET), 4);
	EXPECT_EQ(raw_lseek(fd, 0, SEEK_CUR), 4);

	/* SEEK_CUR positive and negative */
	EXPECT_EQ(raw_lseek(fd, 3, SEEK_CUR), 7);
	EXPECT_EQ(raw_lseek(fd, -5, SEEK_CUR), 2);

	/* SEEK_END */
	EXPECT_EQ(raw_lseek(fd, 0, SEEK_END), 10);
	EXPECT_EQ(raw_lseek(fd, -3, SEEK_END), 7);

	/* Seek past EOF does not extend size until write */
	struct stat st;
	EXPECT_EQ(raw_lseek(fd, 5, SEEK_END), 15);
	ASSERT_EQ(fstat(fd, &st), 0);
	EXPECT_EQ(st.st_size, 10);

	EXPECT_EQ(write(fd, "Z", 1), 1);
	ASSERT_EQ(fstat(fd, &st), 0);
	EXPECT_EQ(st.st_size, 16);

	ASSERT_EQ(raw_lseek(fd, 10, SEEK_SET), 10);
	memset(buf, 0x55, sizeof(buf));
	EXPECT_EQ(read(fd, buf, 6), 6);
	EXPECT_EQ(memcmp(buf, "\0\0\0\0\0Z", 6), 0);

	/* Large offset > 2GiB and > 4GiB */
	EXPECT_EQ(raw_lseek(fd, (off_t)0x100000001LL, SEEK_SET), (off_t)0x100000001LL);
	EXPECT_EQ(raw_lseek(fd, 0, SEEK_CUR), (off_t)0x100000001LL);

	close(fd);
}

TEST_F(lseek_fs, seek_data_and_seek_hole)
{
	int fd;
	off_t d_off, h_off;

	fd = openat(self->dfd, "sparse", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);

	/* Empty file: SEEK_DATA / SEEK_HOLE at 0 -> ENXIO */
	errno = 0;
	EXPECT_EQ(raw_lseek(fd, 0, SEEK_DATA), -1);
	EXPECT_EQ(errno, ENXIO);
	errno = 0;
	EXPECT_EQ(raw_lseek(fd, 0, SEEK_HOLE), -1);
	EXPECT_EQ(errno, ENXIO);

	/* Create a file with a large hole at start (64KiB) and data after */
	ASSERT_EQ(raw_lseek(fd, 65536, SEEK_SET), 65536);
	ASSERT_EQ(write(fd, "DATA", 4), 4);

	/* SEEK_HOLE at 0 finds hole (0 on sparse FS, or EOF if non-sparse) */
	h_off = raw_lseek(fd, 0, SEEK_HOLE);
	EXPECT_GE(h_off, 0);
	EXPECT_LE(h_off, 65540);

	/* SEEK_DATA at 0 finds data at <= 65536 */
	d_off = raw_lseek(fd, 0, SEEK_DATA);
	EXPECT_GE(d_off, 0);
	EXPECT_LE(d_off, 65536);

	/* SEEK_HOLE inside data returns EOF (65540) */
	EXPECT_EQ(raw_lseek(fd, 65536, SEEK_HOLE), 65540);

	/* SEEK_DATA / SEEK_HOLE at or past EOF -> ENXIO */
	errno = 0;
	EXPECT_EQ(raw_lseek(fd, 65540, SEEK_DATA), -1);
	EXPECT_EQ(errno, ENXIO);
	errno = 0;
	EXPECT_EQ(raw_lseek(fd, 65540, SEEK_HOLE), -1);
	EXPECT_EQ(errno, ENXIO);

	close(fd);
}

TEST_F(lseek_fs, errors_and_unseekable)
{
	int fd, pfd[2];

	fd = openat(self->dfd, "f", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(write(fd, "abc", 3), 3);

	/* Negative resulting offset -> EINVAL, offset unchanged */
	ASSERT_EQ(raw_lseek(fd, 2, SEEK_SET), 2);
	errno = 0;
	EXPECT_EQ(raw_lseek(fd, -1, SEEK_SET), -1);
	EXPECT_EQ(errno, EINVAL);
	EXPECT_EQ(raw_lseek(fd, 0, SEEK_CUR), 2);

	errno = 0;
	EXPECT_EQ(raw_lseek(fd, -5, SEEK_CUR), -1);
	EXPECT_EQ(errno, EINVAL);
	EXPECT_EQ(raw_lseek(fd, 0, SEEK_CUR), 2);

	errno = 0;
	EXPECT_EQ(raw_lseek(fd, -10, SEEK_END), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Invalid whence -> EINVAL */
	errno = 0;
	EXPECT_EQ(raw_lseek(fd, 0, 999), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Bad fd -> EBADF */
	errno = 0;
	EXPECT_EQ(raw_lseek(-1, 0, SEEK_SET), -1);
	EXPECT_EQ(errno, EBADF);

	/* Pipe -> ESPIPE */
	ASSERT_EQ(pipe(pfd), 0);
	errno = 0;
	EXPECT_EQ(raw_lseek(pfd[0], 0, SEEK_SET), -1);
	EXPECT_EQ(errno, ESPIPE);
	errno = 0;
	EXPECT_EQ(raw_lseek(pfd[1], 0, SEEK_CUR), -1);
	EXPECT_EQ(errno, ESPIPE);

	close(pfd[0]);
	close(pfd[1]);
	close(fd);
}

TEST_HARNESS_MAIN
