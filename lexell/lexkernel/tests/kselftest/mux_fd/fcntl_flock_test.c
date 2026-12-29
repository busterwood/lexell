// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for fcntl(2) and flock(2) across VFS (/tmp) and ext4 (/mnt).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_fcntl
#define SYS_fcntl 72
#endif
#ifndef SYS_flock
#define SYS_flock 73
#endif

static int wait_child_status(pid_t pid)
{
	int status = -1;

	while (waitpid(pid, &status, 0) < 0 && errno == EINTR)
		;
	if (!WIFEXITED(status))
		return -1;
	return WEXITSTATUS(status);
}

FIXTURE(lock_fs)
{
	char base[PATH_MAX];
	char fpath[PATH_MAX + 32];
	int dfd;
};

FIXTURE_VARIANT(lock_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(lock_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(lock_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(lock_fs)
{
	int fd;

	if (access(variant->prefix, W_OK | X_OK) != 0)
		SKIP(return, "prefix %s not writable (errno=%d)",
		     variant->prefix, errno);

	snprintf(self->base, sizeof(self->base), "%s/ksft_lock.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);
	snprintf(self->fpath, sizeof(self->fpath), "%s/lockfile", self->base);
	fd = open(self->fpath, O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(write(fd, "0123456789abcdef0123456789abcdef", 32), 32);
	close(fd);
}

FIXTURE_TEARDOWN(lock_fs)
{
	if (self->dfd >= 0) {
		unlinkat(self->dfd, "lockfile", 0);
		close(self->dfd);
		rmdir(self->base);
	}
}

TEST_F(lock_fs, fcntl_fd_and_status_flags_and_dupfd)
{
	int fd, d1, d2, d3, fl;

	fd = open(self->fpath, O_RDWR | O_CLOEXEC);
	ASSERT_GE(fd, 0);
	EXPECT_EQ(fcntl(fd, F_GETFD), FD_CLOEXEC);
	EXPECT_EQ(fcntl(fd, F_GETFL) & O_ACCMODE, O_RDWR);

	/* F_DUPFD >= 40 clears FD_CLOEXEC */
	d1 = fcntl(fd, F_DUPFD, 40);
	ASSERT_GE(d1, 40);
	EXPECT_EQ(fcntl(d1, F_GETFD), 0);

	/* F_DUPFD_CLOEXEC >= 45 sets FD_CLOEXEC */
	d2 = fcntl(fd, F_DUPFD_CLOEXEC, 45);
	ASSERT_GE(d2, 45);
	EXPECT_EQ(fcntl(d2, F_GETFD), FD_CLOEXEC);

	/* F_SETFD modifies only the targeted fd */
	EXPECT_EQ(fcntl(d1, F_SETFD, FD_CLOEXEC), 0);
	EXPECT_EQ(fcntl(d1, F_GETFD), FD_CLOEXEC);
	d3 = fcntl(fd, F_DUPFD, 40);
	ASSERT_GE(d3, 40);
	EXPECT_EQ(fcntl(d3, F_GETFD), 0);

	/* F_SETFL shares status flags across dup'd fds and preserves O_ACCMODE */
	EXPECT_EQ(fcntl(fd, F_SETFL, O_APPEND | O_NONBLOCK | O_RDONLY), 0);
	fl = fcntl(d1, F_GETFL);
	EXPECT_NE(fl & O_APPEND, 0);
	EXPECT_NE(fl & O_NONBLOCK, 0);
	EXPECT_EQ(fl & O_ACCMODE, O_RDWR);

	/* Error cases */
	errno = 0;
	EXPECT_EQ(fcntl(-1, F_GETFD), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(fcntl(fd, F_DUPFD, -1), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(fcntl(fd, F_DUPFD_CLOEXEC, -1), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(fcntl(fd, 0x7fff, 0), -1);
	EXPECT_EQ(errno, EINVAL);

	close(d3);
	close(d2);
	close(d1);
	close(fd);
}

TEST_F(lock_fs, fcntl_posix_range_locks_across_fork)
{
	struct flock fl;
	pid_t pid;
	int fd;

	fd = open(self->fpath, O_RDWR);
	ASSERT_GE(fd, 0);

	/* Parent holds WRLCK on [0, 10) and RDLCK on [20, 10) */
	memset(&fl, 0, sizeof(fl));
	fl.l_type = F_WRLCK;
	fl.l_whence = SEEK_SET;
	fl.l_start = 0;
	fl.l_len = 10;
	ASSERT_EQ(fcntl(fd, F_SETLK, &fl), 0);

	memset(&fl, 0, sizeof(fl));
	fl.l_type = F_RDLCK;
	fl.l_whence = SEEK_SET;
	fl.l_start = 20;
	fl.l_len = 10;
	ASSERT_EQ(fcntl(fd, F_SETLK, &fl), 0);

	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		struct flock q;
		int cfd = open(self->fpath, O_RDWR);
		if (cfd < 0)
			_exit(10);

		/* Query conflicting write lock on [5, 5) -> sees F_WRLCK by ppid */
		memset(&q, 0, sizeof(q));
		q.l_type = F_WRLCK;
		q.l_whence = SEEK_SET;
		q.l_start = 5;
		q.l_len = 5;
		if (fcntl(cfd, F_GETLK, &q) != 0)
			_exit(11);
		if (q.l_type != F_WRLCK || q.l_pid != getppid())
			_exit(12);

		/* Query compatible read lock on [20, 5) -> F_UNLCK */
		memset(&q, 0, sizeof(q));
		q.l_type = F_RDLCK;
		q.l_whence = SEEK_SET;
		q.l_start = 20;
		q.l_len = 5;
		if (fcntl(cfd, F_GETLK, &q) != 0 || q.l_type != F_UNLCK)
			_exit(13);

		/* Query conflicting write lock on [22, 5) -> F_RDLCK by ppid */
		memset(&q, 0, sizeof(q));
		q.l_type = F_WRLCK;
		q.l_whence = SEEK_SET;
		q.l_start = 22;
		q.l_len = 5;
		if (fcntl(cfd, F_GETLK, &q) != 0)
			_exit(14);
		if (q.l_type != F_RDLCK || q.l_pid != getppid())
			_exit(15);

		/* Non-overlapping region [10, 10) can be locked by child */
		memset(&q, 0, sizeof(q));
		q.l_type = F_WRLCK;
		q.l_whence = SEEK_SET;
		q.l_start = 10;
		q.l_len = 10;
		if (fcntl(cfd, F_SETLK, &q) != 0)
			_exit(16);

		/* Conflicting [0, 10) fails with EAGAIN/EACCES */
		memset(&q, 0, sizeof(q));
		q.l_type = F_RDLCK;
		q.l_whence = SEEK_SET;
		q.l_start = 0;
		q.l_len = 10;
		errno = 0;
		if (fcntl(cfd, F_SETLK, &q) == 0 ||
		    (errno != EAGAIN && errno != EACCES))
			_exit(17);

		close(cfd);
		_exit(0);
	}
	EXPECT_EQ(wait_child_status(pid), 0);

	/* Unlock [0, 10), verify child can now acquire it */
	memset(&fl, 0, sizeof(fl));
	fl.l_type = F_UNLCK;
	fl.l_whence = SEEK_SET;
	fl.l_start = 0;
	fl.l_len = 10;
	ASSERT_EQ(fcntl(fd, F_SETLK, &fl), 0);

	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		struct flock q = {
			.l_type = F_WRLCK,
			.l_whence = SEEK_SET,
			.l_start = 0,
			.l_len = 10,
		};
		int cfd = open(self->fpath, O_RDWR);
		if (cfd < 0)
			_exit(20);
		if (fcntl(cfd, F_SETLK, &q) != 0)
			_exit(21);
		close(cfd);
		_exit(0);
	}
	EXPECT_EQ(wait_child_status(pid), 0);

	/* F_SETLKW blocks until child exits and releases lock (bounded by alarm) */
	int pfd[2];
	ASSERT_EQ(pipe(pfd), 0);
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		struct flock q = {
			.l_type = F_WRLCK,
			.l_whence = SEEK_SET,
			.l_start = 0,
			.l_len = 10,
		};
		int cfd = open(self->fpath, O_RDWR);
		close(pfd[0]);
		if (cfd < 0 || fcntl(cfd, F_SETLK, &q) != 0)
			_exit(30);
		write(pfd[1], "L", 1);
		close(pfd[1]);
		usleep(40000);
		close(cfd);
		_exit(0);
	}
	close(pfd[1]);
	char tok = 0;
	ASSERT_EQ(read(pfd[0], &tok, 1), 1);
	close(pfd[0]);

	alarm(3);
	memset(&fl, 0, sizeof(fl));
	fl.l_type = F_WRLCK;
	fl.l_whence = SEEK_SET;
	fl.l_start = 0;
	fl.l_len = 10;
	EXPECT_EQ(fcntl(fd, F_SETLKW, &fl), 0);
	alarm(0);
	EXPECT_EQ(wait_child_status(pid), 0);

	close(fd);
}

TEST_F(lock_fs, flock_shared_exclusive_upgrade_and_fork)
{
	int fd1, fd2, dup_fd;
	pid_t pid;

	fd1 = open(self->fpath, O_RDWR);
	ASSERT_GE(fd1, 0);
	fd2 = open(self->fpath, O_RDWR);
	ASSERT_GE(fd2, 0);
	dup_fd = dup(fd1);
	ASSERT_GE(dup_fd, 0);

	/* Shared lock allows concurrent LOCK_SH on separate open description */
	ASSERT_EQ(flock(fd1, LOCK_SH), 0);
	EXPECT_EQ(flock(fd2, LOCK_SH | LOCK_NB), 0);

	/* Exclusive lock conflicts while shared lock is held on fd2 */
	errno = 0;
	EXPECT_EQ(flock(fd1, LOCK_EX | LOCK_NB), -1);
	EXPECT_EQ(errno, EWOULDBLOCK);

	/* Unlock fd2 -> fd1 can upgrade LOCK_SH -> LOCK_EX */
	ASSERT_EQ(flock(fd2, LOCK_UN), 0);
	EXPECT_EQ(flock(fd1, LOCK_EX | LOCK_NB), 0);

	/* fd2 cannot take LOCK_SH or LOCK_EX */
	errno = 0;
	EXPECT_EQ(flock(fd2, LOCK_SH | LOCK_NB), -1);
	EXPECT_EQ(errno, EWOULDBLOCK);
	errno = 0;
	EXPECT_EQ(flock(fd2, LOCK_EX | LOCK_NB), -1);
	EXPECT_EQ(errno, EWOULDBLOCK);

	/* dup_fd shares the same open file description, so unlock via dup_fd unlocks fd1 */
	ASSERT_EQ(flock(dup_fd, LOCK_UN), 0);
	EXPECT_EQ(flock(fd2, LOCK_EX | LOCK_NB), 0);

	/* Across fork(): child opening separate fd sees EWOULDBLOCK */
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		int cfd = open(self->fpath, O_RDWR);
		if (cfd < 0)
			_exit(1);
		errno = 0;
		if (flock(cfd, LOCK_EX | LOCK_NB) == 0 || errno != EWOULDBLOCK)
			_exit(2);
		errno = 0;
		if (flock(cfd, LOCK_SH | LOCK_NB) == 0 || errno != EWOULDBLOCK)
			_exit(3);
		close(cfd);
		_exit(0);
	}
	EXPECT_EQ(wait_child_status(pid), 0);

	/* Downgrade LOCK_EX -> LOCK_SH on fd2 allows child LOCK_SH */
	EXPECT_EQ(flock(fd2, LOCK_SH | LOCK_NB), 0);
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		int cfd = open(self->fpath, O_RDONLY);
		if (cfd < 0)
			_exit(4);
		if (flock(cfd, LOCK_SH | LOCK_NB) != 0)
			_exit(5);
		close(cfd);
		_exit(0);
	}
	EXPECT_EQ(wait_child_status(pid), 0);

	ASSERT_EQ(flock(fd2, LOCK_UN), 0);

	/* Error cases */
	errno = 0;
	EXPECT_EQ(flock(-1, LOCK_EX), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(flock(fd1, 0), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(flock(fd1, 0x100), -1);
	EXPECT_EQ(errno, EINVAL);

	close(dup_fd);
	close(fd2);
	close(fd1);
}

TEST_HARNESS_MAIN
