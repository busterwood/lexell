// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for pidfd, process group/session, credentials, and capabilities:
 * pidfd_open(2), pidfd_send_signal(2), pidfd_getfd(2),
 * setpgid(2), getpgid(2), getpgrp(2), setsid(2), getsid(2),
 * getuid(2), getgid(2), geteuid(2), getegid(2), getresuid(2), getresgid(2),
 * getgroups(2), capget(2), capset(2).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/capability.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_getuid
#define SYS_getuid 102
#endif
#ifndef SYS_getgid
#define SYS_getgid 104
#endif
#ifndef SYS_geteuid
#define SYS_geteuid 107
#endif
#ifndef SYS_getegid
#define SYS_getegid 108
#endif
#ifndef SYS_setpgid
#define SYS_setpgid 109
#endif
#ifndef SYS_getpgrp
#define SYS_getpgrp 111
#endif
#ifndef SYS_setsid
#define SYS_setsid 112
#endif
#ifndef SYS_getgroups
#define SYS_getgroups 115
#endif
#ifndef SYS_getresuid
#define SYS_getresuid 118
#endif
#ifndef SYS_getresgid
#define SYS_getresgid 120
#endif
#ifndef SYS_getpgid
#define SYS_getpgid 121
#endif
#ifndef SYS_getsid
#define SYS_getsid 124
#endif
#ifndef SYS_capget
#define SYS_capget 125
#endif
#ifndef SYS_capset
#define SYS_capset 126
#endif
#ifndef SYS_pidfd_send_signal
#define SYS_pidfd_send_signal 424
#endif
#ifndef SYS_pidfd_open
#define SYS_pidfd_open 434
#endif
#ifndef SYS_pidfd_getfd
#define SYS_pidfd_getfd 438
#endif

#ifndef PIDFD_NONBLOCK
#define PIDFD_NONBLOCK O_NONBLOCK
#endif

static volatile sig_atomic_t g_child_got_usr1;

static void on_child_usr1(int sig)
{
	(void)sig;
	g_child_got_usr1 = 1;
}

TEST(pidfd_open_signal_and_getfd)
{
	int pfd_sync[2], pfd_data[2];
	pid_t pid;
	int pidfd, dup_fd, st = 0;

	/* pidfd_open validation */
	errno = 0;
	EXPECT_EQ(syscall(SYS_pidfd_open, -1, 0), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(syscall(SYS_pidfd_open, 999999, 0), -1);
	EXPECT_EQ(errno, ESRCH);

	errno = 0;
	EXPECT_EQ(syscall(SYS_pidfd_open, getpid(), ~PIDFD_NONBLOCK), -1);
	EXPECT_EQ(errno, EINVAL);

	/* PIDFD_NONBLOCK sets O_NONBLOCK and FD_CLOEXEC */
	pidfd = (int)syscall(SYS_pidfd_open, getpid(), PIDFD_NONBLOCK);
	ASSERT_GE(pidfd, 0);
	EXPECT_NE(fcntl(pidfd, F_GETFD) & FD_CLOEXEC, 0);
	EXPECT_NE(fcntl(pidfd, F_GETFL) & O_NONBLOCK, 0);
	close(pidfd);

	ASSERT_EQ(pipe(pfd_sync), 0);
	ASSERT_EQ(pipe(pfd_data), 0);

	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		struct sigaction sa;
		char c = 0;

		close(pfd_sync[0]);
		close(pfd_data[0]);

		memset(&sa, 0, sizeof(sa));
		sa.sa_handler = on_child_usr1;
		sigaction(SIGUSR1, &sa, NULL);

		int target_fd = pfd_data[1];
		if (write(pfd_sync[1], &target_fd, sizeof(target_fd)) != sizeof(target_fd))
			_exit(2);

		/* Wait for parent to signal SIGUSR1 or close sync */
		for (int i = 0; i < 200 && !g_child_got_usr1; i++) {
			struct timespec ts = { 0, 10000000L };
			nanosleep(&ts, NULL);
		}
		if (!g_child_got_usr1)
			_exit(3);
		(void)write(pfd_data[1], "Z", 1);
		close(pfd_sync[1]);
		close(pfd_data[1]);
		(void)c;
		_exit(44);
	}

	close(pfd_sync[1]);
	close(pfd_data[1]);

	int child_target_fd = -1;
	ASSERT_EQ(read(pfd_sync[0], &child_target_fd, sizeof(child_target_fd)),
		  (ssize_t)sizeof(child_target_fd));
	close(pfd_sync[0]);
	ASSERT_GE(child_target_fd, 0);

	pidfd = (int)syscall(SYS_pidfd_open, pid, 0);
	ASSERT_GE(pidfd, 0);
	EXPECT_NE(fcntl(pidfd, F_GETFD) & FD_CLOEXEC, 0);

	/* pidfd_getfd errors */
	errno = 0;
	EXPECT_EQ(syscall(SYS_pidfd_getfd, pidfd, child_target_fd, 0x100), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_pidfd_getfd, pidfd, 9999, 0), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(syscall(SYS_pidfd_getfd, pfd_data[0], 0, 0), -1);
	EXPECT_EQ(errno, EBADF);

	/* pidfd_getfd duplicates child's write pipe fd with O_CLOEXEC */
	dup_fd = (int)syscall(SYS_pidfd_getfd, pidfd, child_target_fd, 0);
	ASSERT_GE(dup_fd, 0);
	EXPECT_NE(fcntl(dup_fd, F_GETFD) & FD_CLOEXEC, 0);
	ASSERT_EQ(write(dup_fd, "A", 1), 1);
	close(dup_fd);

	/* pidfd_send_signal validation + liveness + SIGUSR1 delivery */
	EXPECT_EQ(syscall(SYS_pidfd_send_signal, pidfd, 0, NULL, 0), 0);
	errno = 0;
	EXPECT_EQ(syscall(SYS_pidfd_send_signal, pidfd, 0, NULL, 0x80000000U), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_pidfd_send_signal, pidfd, 999, NULL, 0), -1);
	EXPECT_EQ(errno, EINVAL);
	errno = 0;
	EXPECT_EQ(syscall(SYS_pidfd_send_signal, pfd_data[0], 0, NULL, 0), -1);
	EXPECT_EQ(errno, EBADF);

	ASSERT_EQ(syscall(SYS_pidfd_send_signal, pidfd, SIGUSR1, NULL, 0), 0);

	ASSERT_EQ(waitpid(pid, &st, 0), pid);
	EXPECT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 44);

	char buf[2] = { 0, 0 };
	size_t got = 0;
	while (got < sizeof(buf)) {
		ssize_t n = read(pfd_data[0], buf + got, sizeof(buf) - got);
		ASSERT_GT(n, 0);
		got += (size_t)n;
	}
	EXPECT_EQ(buf[0], 'A');
	EXPECT_EQ(buf[1], 'Z');
	close(pfd_data[0]);

	/* Sending to reaped pidfd -> ESRCH */
	errno = 0;
	EXPECT_EQ(syscall(SYS_pidfd_send_signal, pidfd, 0, NULL, 0), -1);
	EXPECT_EQ(errno, ESRCH);

	close(pidfd);
}

static int check_neg_pgid_sid_fork(void)
{
	int st = 0;
	pid_t c = fork();
	if (c < 0)
		return -1;
	if (c == 0) {
		errno = 0;
		if (syscall(SYS_getpgid, -1) != -1 || (errno != ESRCH && errno != EINVAL))
			_exit(1);
		errno = 0;
		if (syscall(SYS_getsid, -1) != -1 || (errno != ESRCH && errno != EINVAL))
			_exit(2);
		_exit(0);
	}
	while (waitpid(c, &st, 0) < 0 && errno == EINTR)
		;
	return (WIFEXITED(st) && WEXITSTATUS(st) == 0) ? 0 : -1;
}

TEST(pgid_and_sid_transitions)
{
	pid_t self_pid = getpid();
	pid_t pgrp = (pid_t)syscall(SYS_getpgrp);
	pid_t pgid0 = (pid_t)syscall(SYS_getpgid, 0);
	pid_t sid0 = (pid_t)syscall(SYS_getsid, 0);
	int pfd[2];
	pid_t c1, c2;
	int st = 0;

	EXPECT_EQ(pgrp, pgid0);
	EXPECT_EQ((pid_t)syscall(SYS_getpgid, self_pid), pgid0);
	EXPECT_EQ((pid_t)syscall(SYS_getsid, self_pid), sid0);
	EXPECT_GT(sid0, 0);

	/* Fork-guard negative PIDs against LexKernel trap=12 conversion out of range */
	EXPECT_EQ(check_neg_pgid_sid_fork(), 0);

	/* Child sets its own pgid; as pgid leader, setsid() must fail with EPERM */
	ASSERT_EQ(pipe(pfd), 0);
	c1 = fork();
	ASSERT_GE(c1, 0);
	if (c1 == 0) {
		char ok = 1;
		close(pfd[0]);
		if (syscall(SYS_setpgid, 0, 0) != 0)
			_exit(10);
		if ((pid_t)syscall(SYS_getpgid, 0) != getpid())
			_exit(11);
		if ((pid_t)syscall(SYS_getpgrp) != getpid())
			_exit(12);
		errno = 0;
		if (syscall(SYS_setsid) != -1 || errno != EPERM)
			_exit(13);
		(void)write(pfd[1], &ok, 1);
		close(pfd[1]);
		struct timespec ts = { 0, 100000000L };
		nanosleep(&ts, NULL);
		_exit(0);
	}
	close(pfd[1]);
	char b = 0;
	ASSERT_EQ(read(pfd[0], &b, 1), 1);
	close(pfd[0]);
	EXPECT_EQ((pid_t)syscall(SYS_getpgid, c1), c1);
	ASSERT_EQ(waitpid(c1, &st, 0), c1);
	EXPECT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 0);

	/* Non-leader child calls setsid() successfully */
	c2 = fork();
	ASSERT_GE(c2, 0);
	if (c2 == 0) {
		pid_t nsid = (pid_t)syscall(SYS_setsid);
		if (nsid != getpid())
			_exit(20);
		if ((pid_t)syscall(SYS_getsid, 0) != nsid)
			_exit(21);
		if ((pid_t)syscall(SYS_getpgid, 0) != nsid)
			_exit(22);
		_exit(0);
	}
	ASSERT_EQ(waitpid(c2, &st, 0), c2);
	EXPECT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 0);
}

TEST(uids_gids_groups_and_caps)
{
	uid_t uid = (uid_t)syscall(SYS_getuid);
	uid_t euid = (uid_t)syscall(SYS_geteuid);
	gid_t gid = (gid_t)syscall(SYS_getgid);
	gid_t egid = (gid_t)syscall(SYS_getegid);
	uid_t ruid = (uid_t)-1, euid2 = (uid_t)-1, suid = (uid_t)-1;
	gid_t rgid = (gid_t)-1, egid2 = (gid_t)-1, sgid = (gid_t)-1;

	ASSERT_EQ(syscall(SYS_getresuid, &ruid, &euid2, &suid), 0);
	EXPECT_EQ(ruid, uid);
	EXPECT_EQ(euid2, euid);

	ASSERT_EQ(syscall(SYS_getresgid, &rgid, &egid2, &sgid), 0);
	EXPECT_EQ(rgid, gid);
	EXPECT_EQ(egid2, egid);

	int ngroups = (int)syscall(SYS_getgroups, 0, NULL);
	EXPECT_GE(ngroups, 0);
	if (ngroups > 0 && ngroups <= 256) {
		gid_t list[256];
		int got = (int)syscall(SYS_getgroups, ngroups, list);
		EXPECT_EQ(got, ngroups);
		if (ngroups > 1) {
			errno = 0;
			EXPECT_EQ(syscall(SYS_getgroups, 1, list), -1);
			EXPECT_EQ(errno, EINVAL);
		}
	}
	errno = 0;
	EXPECT_EQ(syscall(SYS_getgroups, -1, NULL), -1);
	EXPECT_EQ(errno, EINVAL);

	/* capget / capset in a forked child so parent capabilities remain intact */
	struct __user_cap_header_struct hdr;
	struct __user_cap_data_struct data[2];

	memset(&hdr, 0, sizeof(hdr));
	hdr.version = 0xdeadbeefU;
	errno = 0;
	EXPECT_EQ(syscall(SYS_capget, &hdr, data), -1);
	EXPECT_EQ(errno, EINVAL);
	EXPECT_EQ(hdr.version, (__u32)_LINUX_CAPABILITY_VERSION_3);

	pid_t child = fork();
	ASSERT_GE(child, 0);
	if (child == 0) {
		struct __user_cap_header_struct chdr = {
			.version = _LINUX_CAPABILITY_VERSION_3,
			.pid = 0,
		};
		struct __user_cap_data_struct cdata[2];
		memset(cdata, 0, sizeof(cdata));
		if (syscall(SYS_capget, &chdr, cdata) != 0)
			_exit(30);

		/* Drop all effective & permitted caps */
		struct __user_cap_data_struct zero[2];
		memset(zero, 0, sizeof(zero));
		if (syscall(SYS_capset, &chdr, zero) != 0)
			_exit(31);

		memset(cdata, 0xff, sizeof(cdata));
		if (syscall(SYS_capget, &chdr, cdata) != 0)
			_exit(32);
		if (cdata[0].effective != 0 || cdata[0].permitted != 0)
			_exit(33);

		/* Attempting to raise a capability not in permitted must fail with EPERM */
		cdata[0].effective = 1;
		cdata[0].permitted = 1;
		errno = 0;
		if (syscall(SYS_capset, &chdr, cdata) != -1 || errno != EPERM)
			_exit(34);
		_exit(0);
	}
	int st = 0;
	ASSERT_EQ(waitpid(child, &st, 0), child);
	EXPECT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 0);
}

TEST_HARNESS_MAIN
