// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for readv(2), writev(2), preadv(2), pwritev(2),
 * preadv2(2), and pwritev2(2) across VFS (/tmp) and ext4 (/mnt).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <sys/uio.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_readv
#define SYS_readv 19
#endif
#ifndef SYS_writev
#define SYS_writev 20
#endif
#ifndef SYS_preadv
#define SYS_preadv 295
#endif
#ifndef SYS_pwritev
#define SYS_pwritev 296
#endif
#ifndef SYS_preadv2
#define SYS_preadv2 327
#endif
#ifndef SYS_pwritev2
#define SYS_pwritev2 328
#endif

#ifndef UIO_MAXIOV
#define UIO_MAXIOV 1024
#endif

#ifndef RWF_HIPRI
#define RWF_HIPRI 0x00000001
#endif
#ifndef RWF_DSYNC
#define RWF_DSYNC 0x00000002
#endif
#ifndef RWF_SYNC
#define RWF_SYNC 0x00000004
#endif
#ifndef RWF_NOWAIT
#define RWF_NOWAIT 0x00000008
#endif
#ifndef RWF_APPEND
#define RWF_APPEND 0x00000010
#endif

static ssize_t raw_readv(int fd, const struct iovec *iov, int iovcnt)
{
	return (ssize_t)syscall(SYS_readv, fd, iov, iovcnt);
}

static ssize_t raw_writev(int fd, const struct iovec *iov, int iovcnt)
{
	return (ssize_t)syscall(SYS_writev, fd, iov, iovcnt);
}

static ssize_t raw_preadv(int fd, const struct iovec *iov, int iovcnt, off_t off)
{
	return (ssize_t)syscall(SYS_preadv, fd, iov, iovcnt, (unsigned long)off, 0UL);
}

static ssize_t raw_pwritev(int fd, const struct iovec *iov, int iovcnt, off_t off)
{
	return (ssize_t)syscall(SYS_pwritev, fd, iov, iovcnt, (unsigned long)off, 0UL);
}

static ssize_t raw_preadv2(int fd, const struct iovec *iov, int iovcnt, off_t off, int flags)
{
	return (ssize_t)syscall(SYS_preadv2, fd, iov, iovcnt, (unsigned long)off, 0UL, flags);
}

static ssize_t raw_pwritev2(int fd, const struct iovec *iov, int iovcnt, off_t off, int flags)
{
	return (ssize_t)syscall(SYS_pwritev2, fd, iov, iovcnt, (unsigned long)off, 0UL, flags);
}

FIXTURE(vio_fs)
{
	char base[PATH_MAX];
	int dfd;
};

FIXTURE_VARIANT(vio_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(vio_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(vio_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(vio_fs)
{
	snprintf(self->base, sizeof(self->base), "%s/ksft_vio.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);
}

FIXTURE_TEARDOWN(vio_fs)
{
	unlinkat(self->dfd, "vec", 0);
	unlinkat(self->dfd, "vec2", 0);
	if (self->dfd >= 0)
		close(self->dfd);
	rmdir(self->base);
}

TEST_F(vio_fs, scatter_gather_readv_writev_preadv_pwritev)
{
	char a[4] = {0}, b[4] = {0}, c[8] = {0};
	struct iovec wiov[4] = {
		{ "hel", 3 },
		{ NULL, 0 },
		{ "lo ", 3 },
		{ "world!", 6 },
	};
	struct iovec riov[3] = {
		{ a, 3 },
		{ b, 3 },
		{ c, 6 },
	};
	int fd;

	fd = openat(self->dfd, "vec", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);

	/* writev with mixed lengths including 0-len iovec */
	EXPECT_EQ(raw_writev(fd, wiov, 4), 12);
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 12);

	/* readv from offset 0 */
	ASSERT_EQ(lseek(fd, 0, SEEK_SET), 0);
	EXPECT_EQ(raw_readv(fd, riov, 3), 12);
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 12);
	EXPECT_EQ(memcmp(a, "hel", 3), 0);
	EXPECT_EQ(memcmp(b, "lo ", 3), 0);
	EXPECT_EQ(memcmp(c, "world!", 6), 0);

	/* Move offset to 2 and verify preadv/pwritev preserve offset */
	ASSERT_EQ(lseek(fd, 2, SEEK_SET), 2);
	memset(a, 0, sizeof(a));
	memset(b, 0, sizeof(b));
	struct iovec piov_r[2] = { { a, 2 }, { b, 3 } };
	EXPECT_EQ(raw_preadv(fd, piov_r, 2, 6), 5);
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 2);
	EXPECT_EQ(memcmp(a, "wo", 2), 0);
	EXPECT_EQ(memcmp(b, "rld", 3), 0);

	struct iovec piov_w[2] = { { "XY", 2 }, { "Z", 1 } };
	EXPECT_EQ(raw_pwritev(fd, piov_w, 2, 3), 3);
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 2);

	char full[16] = {0};
	struct iovec full_iov = { full, sizeof(full) };
	EXPECT_EQ(raw_preadv(fd, &full_iov, 1, 0), 12);
	EXPECT_STREQ(full, "helXYZworld!");

	close(fd);
}

TEST_F(vio_fs, preadv2_pwritev2_flags)
{
	char buf[32];
	struct iovec iov = { buf, sizeof(buf) };
	int fd;

	fd = openat(self->dfd, "vec2", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);

	/* pwritev2 with offset == -1 uses and updates current file offset */
	struct iovec w1[2] = { { "abc", 3 }, { "def", 3 } };
	EXPECT_EQ(raw_pwritev2(fd, w1, 2, (off_t)-1, 0), 6);
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 6);

	/* preadv2 with offset == -1 uses and updates current file offset */
	ASSERT_EQ(lseek(fd, 1, SEEK_SET), 1);
	memset(buf, 0, sizeof(buf));
	struct iovec r1 = { buf, 3 };
	EXPECT_EQ(raw_preadv2(fd, &r1, 1, (off_t)-1, 0), 3);
	EXPECT_STREQ(buf, "bcd");
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 4);

	/* pwritev2 with RWF_APPEND appends at EOF without altering fd offset when offset >= 0 */
	struct iovec w2 = { "GHI", 3 };
	EXPECT_EQ(raw_pwritev2(fd, &w2, 1, 0, RWF_APPEND), 3);
	EXPECT_EQ(lseek(fd, 0, SEEK_CUR), 4);

	/* preadv2 with RWF_NOWAIT on resident file */
	memset(buf, 0, sizeof(buf));
	ssize_t nr = raw_preadv2(fd, &iov, 1, 0, RWF_NOWAIT);
	EXPECT_EQ(nr, 9);
	EXPECT_STREQ(buf, "abcdefGHI");

	/* pwritev2 with RWF_DSYNC / RWF_SYNC */
	struct iovec w3 = { "!", 1 };
	EXPECT_EQ(raw_pwritev2(fd, &w3, 1, 9, RWF_DSYNC), 1);
	EXPECT_EQ(raw_pwritev2(fd, &w3, 1, 10, RWF_SYNC), 1);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(raw_preadv2(fd, &iov, 1, 0, 0), 11);
	EXPECT_STREQ(buf, "abcdefGHI!!");

	/* Unknown flag -> EOPNOTSUPP */
	errno = 0;
	EXPECT_EQ(raw_preadv2(fd, &r1, 1, 0, 0x40000000), -1);
	EXPECT_EQ(errno, EOPNOTSUPP);
	errno = 0;
	EXPECT_EQ(raw_pwritev2(fd, &w2, 1, 0, 0x40000000), -1);
	EXPECT_EQ(errno, EOPNOTSUPP);

	close(fd);
}

TEST_F(vio_fs, iovcnt_fault_and_pipe_errors)
{
	char buf[16];
	struct iovec good = { buf, 4 };
	struct iovec zero = { NULL, 0 };
	struct iovec bad = { (void *)0x10, 4 };
	int fd, fd_ro, pfd[2];

	fd = openat(self->dfd, "vec", O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(write(fd, "12345678", 8), 8);
	ASSERT_EQ(lseek(fd, 0, SEEK_SET), 0);

	fd_ro = openat(self->dfd, "vec", O_RDONLY, 0);
	ASSERT_GE(fd_ro, 0);

	/* iovcnt == 0 returns 0 on valid fd with appropriate mode */
	EXPECT_EQ(raw_readv(fd_ro, &zero, 0), 0);
	EXPECT_EQ(raw_writev(fd, &zero, 0), 0);
	EXPECT_EQ(raw_preadv(fd_ro, &zero, 0, 0), 0);
	EXPECT_EQ(raw_pwritev(fd, &zero, 0, 0), 0);
	EXPECT_EQ(raw_preadv2(fd_ro, &zero, 0, 0, 0), 0);
	EXPECT_EQ(raw_pwritev2(fd, &zero, 0, 0, 0), 0);

	/* writev(iovcnt=0) on O_RDONLY -> EBADF */
	errno = 0;
	EXPECT_EQ(raw_writev(fd_ro, &zero, 0), -1);
	EXPECT_EQ(errno, EBADF);

	/* iovcnt < 0 or iovcnt > UIO_MAXIOV -> EINVAL */
	errno = 0;
	EXPECT_EQ(raw_readv(fd_ro, &good, -1), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_writev(fd, &good, -1), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_readv(fd_ro, &good, UIO_MAXIOV + 1), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_writev(fd, &good, UIO_MAXIOV + 1), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_preadv(fd_ro, &good, UIO_MAXIOV + 1, 0), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_pwritev2(fd, &good, UIO_MAXIOV + 1, 0, 0), -1);
	EXPECT_EQ(errno, EINVAL);

	/* EFAULT on invalid iov pointer or invalid iov_base */
	errno = 0;
	EXPECT_EQ(raw_readv(fd_ro, (const struct iovec *)0x10, 1), -1);
	EXPECT_EQ(errno, EFAULT);
	errno = 0;
	EXPECT_EQ(raw_readv(fd_ro, &bad, 1), -1);
	EXPECT_EQ(errno, EFAULT);
	errno = 0;
	EXPECT_EQ(raw_writev(fd, &bad, 1), -1);
	EXPECT_EQ(errno, EFAULT);
	errno = 0;
	EXPECT_EQ(raw_preadv(fd_ro, &bad, 1, 0), -1);
	EXPECT_EQ(errno, EFAULT);
	errno = 0;
	EXPECT_EQ(raw_pwritev2(fd, &bad, 1, 0, 0), -1);
	EXPECT_EQ(errno, EFAULT);

	/* Negative offset on preadv/pwritev (< 0) and preadv2/pwritev2 (< -1) -> EINVAL */
	errno = 0;
	EXPECT_EQ(raw_preadv(fd_ro, &good, 1, -1), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_pwritev(fd, &good, 1, -2), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(raw_preadv2(fd_ro, &good, 1, -2, 0), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Pipe: preadv/pwritev -> ESPIPE; empty pipe + RWF_NOWAIT -> EAGAIN */
	ASSERT_EQ(pipe(pfd), 0);
	errno = 0;
	EXPECT_EQ(raw_preadv(pfd[0], &good, 1, 0), -1);
	EXPECT_EQ(errno, ESPIPE);
	errno = 0;
	EXPECT_EQ(raw_pwritev(pfd[1], &good, 1, 0), -1);
	EXPECT_EQ(errno, ESPIPE);
	errno = 0;
	EXPECT_EQ(raw_preadv2(pfd[0], &good, 1, 0, 0), -1);
	EXPECT_EQ(errno, ESPIPE);
	errno = 0;
	EXPECT_EQ(raw_preadv2(pfd[0], &good, 1, (off_t)-1, RWF_NOWAIT), -1);
	EXPECT_EQ(errno, EAGAIN);

	close(pfd[0]);
	close(pfd[1]);
	close(fd_ro);
	close(fd);
}

TEST_HARNESS_MAIN
