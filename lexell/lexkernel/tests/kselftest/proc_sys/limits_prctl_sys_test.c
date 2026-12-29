// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for system introspection, limits, prctl, arch_prctl,
 * hostname, reboot validation, and getrandom:
 * uname(2), sysinfo(2), times(2), getrusage(2), getrlimit(2), setrlimit(2),
 * prlimit64(2), prctl(2), arch_prctl(2), sethostname(2), reboot(2), getrandom(2).
 */

#define _GNU_SOURCE
#include <asm/prctl.h>
#include <errno.h>
#include <linux/random.h>
#include <linux/reboot.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/resource.h>
#include <sys/syscall.h>
#include <sys/sysinfo.h>
#include <sys/times.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_uname
#define SYS_uname 63
#endif
#ifndef SYS_getrlimit
#define SYS_getrlimit 97
#endif
#ifndef SYS_getrusage
#define SYS_getrusage 98
#endif
#ifndef SYS_sysinfo
#define SYS_sysinfo 99
#endif
#ifndef SYS_times
#define SYS_times 100
#endif
#ifndef SYS_prctl
#define SYS_prctl 157
#endif
#ifndef SYS_arch_prctl
#define SYS_arch_prctl 158
#endif
#ifndef SYS_setrlimit
#define SYS_setrlimit 160
#endif
#ifndef SYS_reboot
#define SYS_reboot 169
#endif
#ifndef SYS_sethostname
#define SYS_sethostname 170
#endif
#ifndef SYS_prlimit64
#define SYS_prlimit64 302
#endif
#ifndef SYS_getrandom
#define SYS_getrandom 318
#endif

#ifndef ARCH_SET_GS
#define ARCH_SET_GS 0x1001
#endif
#ifndef ARCH_SET_FS
#define ARCH_SET_FS 0x1002
#endif
#ifndef ARCH_GET_FS
#define ARCH_GET_FS 0x1003
#endif
#ifndef ARCH_GET_GS
#define ARCH_GET_GS 0x1004
#endif

TEST(uname_sysinfo_times_getrusage)
{
	struct utsname uts;
	struct sysinfo si;
	struct tms t1, t2;
	struct rusage ru_self, ru_child, ru_thread;
	clock_t c1, c2;

	memset(&uts, 0, sizeof(uts));
	ASSERT_EQ(syscall(SYS_uname, &uts), 0);
	EXPECT_GT(strlen(uts.sysname), 0u);
	EXPECT_GT(strlen(uts.nodename), 0u);
	EXPECT_GT(strlen(uts.release), 0u);
	EXPECT_GT(strlen(uts.machine), 0u);
	errno = 0;
	EXPECT_EQ(syscall(SYS_uname, NULL), -1);
	EXPECT_EQ(errno, EFAULT);

	memset(&si, 0, sizeof(si));
	ASSERT_EQ(syscall(SYS_sysinfo, &si), 0);
	EXPECT_GT(si.totalram, 0UL);
	EXPECT_GE(si.procs, 1);
	EXPECT_GE(si.mem_unit, 1U);
	errno = 0;
	EXPECT_EQ(syscall(SYS_sysinfo, NULL), -1);
	EXPECT_EQ(errno, EFAULT);

	memset(&t1, 0xff, sizeof(t1));
	c1 = (clock_t)syscall(SYS_times, &t1);
	EXPECT_NE(c1, (clock_t)-1);
	EXPECT_GE(t1.tms_utime, 0);
	EXPECT_GE(t1.tms_stime, 0);

	/* Burn a little CPU and fork a child */
	volatile unsigned long spin = 0;
	for (unsigned long i = 0; i < 200000UL; i++)
		spin += i;
	(void)spin;

	pid_t child = fork();
	ASSERT_GE(child, 0);
	if (child == 0) {
		volatile unsigned long s2 = 0;
		for (unsigned long i = 0; i < 100000UL; i++)
			s2 += i;
		(void)s2;
		_exit(0);
	}
	ASSERT_EQ(waitpid(child, NULL, 0), child);

	c2 = (clock_t)syscall(SYS_times, &t2);
	EXPECT_NE(c2, (clock_t)-1);
	EXPECT_GE(t2.tms_utime, t1.tms_utime);

	memset(&ru_self, 0xff, sizeof(ru_self));
	ASSERT_EQ(syscall(SYS_getrusage, RUSAGE_SELF, &ru_self), 0);
	EXPECT_GE(ru_self.ru_utime.tv_sec, 0);
	EXPECT_GE(ru_self.ru_maxrss, 0);

	memset(&ru_child, 0xff, sizeof(ru_child));
	ASSERT_EQ(syscall(SYS_getrusage, RUSAGE_CHILDREN, &ru_child), 0);
	EXPECT_GE(ru_child.ru_utime.tv_sec, 0);

	memset(&ru_thread, 0xff, sizeof(ru_thread));
	ASSERT_EQ(syscall(SYS_getrusage, RUSAGE_THREAD, &ru_thread), 0);
	EXPECT_GE(ru_thread.ru_utime.tv_sec, 0);

	errno = 0;
	EXPECT_EQ(syscall(SYS_getrusage, 99, &ru_self), -1);
	EXPECT_EQ(errno, EINVAL);
}

TEST(rlimit_and_prlimit64)
{
	struct rlimit rl_orig, rl_cur, rl_new;

	ASSERT_EQ(syscall(SYS_getrlimit, RLIMIT_NOFILE, &rl_orig), 0);
	EXPECT_LE(rl_orig.rlim_cur, rl_orig.rlim_max);
	EXPECT_GT(rl_orig.rlim_max, 0UL);

	ASSERT_EQ(syscall(SYS_getrlimit, RLIMIT_DATA, &rl_cur), 0);
	EXPECT_LE(rl_cur.rlim_cur, rl_cur.rlim_max);
	ASSERT_EQ(syscall(SYS_getrlimit, RLIMIT_AS, &rl_cur), 0);
	EXPECT_LE(rl_cur.rlim_cur, rl_cur.rlim_max);
	ASSERT_EQ(syscall(SYS_getrlimit, RLIMIT_STACK, &rl_cur), 0);
	EXPECT_LE(rl_cur.rlim_cur, rl_cur.rlim_max);

	/* Lower soft limit in a child via setrlimit and prlimit64 */
	pid_t child = fork();
	ASSERT_GE(child, 0);
	if (child == 0) {
		struct rlimit64 old64, new64;
		struct rlimit r;

		if (syscall(SYS_getrlimit, RLIMIT_NOFILE, &r) != 0)
			_exit(10);
		if (r.rlim_max < 32)
			_exit(11);

		/* soft > hard must fail with EINVAL */
		rl_new.rlim_cur = r.rlim_max + 1;
		rl_new.rlim_max = r.rlim_max;
		if (r.rlim_max != RLIM_INFINITY) {
			errno = 0;
			if (syscall(SYS_setrlimit, RLIMIT_NOFILE, &rl_new) != -1 || errno != EINVAL)
				_exit(12);
		}

		/* setrlimit lowers soft limit */
		rl_new.rlim_cur = 32;
		rl_new.rlim_max = r.rlim_max;
		if (syscall(SYS_setrlimit, RLIMIT_NOFILE, &rl_new) != 0)
			_exit(13);
		if (syscall(SYS_getrlimit, RLIMIT_NOFILE, &r) != 0 || r.rlim_cur != 32)
			_exit(14);

		/* prlimit64 queries & updates */
		new64.rlim_cur = 24;
		new64.rlim_max = r.rlim_max;
		memset(&old64, 0, sizeof(old64));
		if (syscall(SYS_prlimit64, 0, RLIMIT_NOFILE, &new64, &old64) != 0)
			_exit(15);
		if (old64.rlim_cur != 32)
			_exit(16);

		memset(&old64, 0, sizeof(old64));
		if (syscall(SYS_prlimit64, 0, RLIMIT_NOFILE, NULL, &old64) != 0)
			_exit(17);
		if (old64.rlim_cur != 24)
			_exit(18);
		_exit(0);
	}
	int st = 0;
	ASSERT_EQ(waitpid(child, &st, 0), child);
	EXPECT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 0);

	/* Invalid resource -> EINVAL */
	errno = 0;
	EXPECT_EQ(syscall(SYS_getrlimit, 999, &rl_cur), -1);
	EXPECT_EQ(errno, EINVAL);
}

TEST(prctl_and_arch_prctl)
{
	char name_orig[16], name_get[16];
	int pdeath = -1;
	unsigned long orig_fs = 0, orig_gs = 0, cur_gs = 0;

	/* PR_GET_NAME / PR_SET_NAME */
	memset(name_orig, 0, sizeof(name_orig));
	ASSERT_EQ(syscall(SYS_prctl, PR_GET_NAME, name_orig, 0, 0, 0), 0);
	ASSERT_EQ(syscall(SYS_prctl, PR_SET_NAME, "lex_batch9_nm", 0, 0, 0), 0);
	memset(name_get, 0, sizeof(name_get));
	ASSERT_EQ(syscall(SYS_prctl, PR_GET_NAME, name_get, 0, 0, 0), 0);
	EXPECT_STREQ(name_get, "lex_batch9_nm");
	ASSERT_EQ(syscall(SYS_prctl, PR_SET_NAME, name_orig, 0, 0, 0), 0);

	/* PR_SET_PDEATHSIG / PR_GET_PDEATHSIG */
	ASSERT_EQ(syscall(SYS_prctl, PR_SET_PDEATHSIG, SIGUSR1, 0, 0, 0), 0);
	ASSERT_EQ(syscall(SYS_prctl, PR_GET_PDEATHSIG, &pdeath, 0, 0, 0), 0);
	EXPECT_EQ(pdeath, SIGUSR1);
	ASSERT_EQ(syscall(SYS_prctl, PR_SET_PDEATHSIG, 0, 0, 0, 0), 0);

	/* PR_SET_NO_NEW_PRIVS / PR_GET_NO_NEW_PRIVS in forked child */
	pid_t child = fork();
	ASSERT_GE(child, 0);
	if (child == 0) {
		long v = syscall(SYS_prctl, PR_GET_NO_NEW_PRIVS, 0, 0, 0, 0);
		if (v < 0)
			_exit(10);
		if (syscall(SYS_prctl, PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0)
			_exit(11);
		if (syscall(SYS_prctl, PR_GET_NO_NEW_PRIVS, 0, 0, 0, 0) != 1)
			_exit(12);
		_exit(0);
	}
	int st = 0;
	ASSERT_EQ(waitpid(child, &st, 0), child);
	EXPECT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 0);

	/* Invalid prctl option -> EINVAL */
	errno = 0;
	EXPECT_EQ(syscall(SYS_prctl, 99999, 0, 0, 0, 0), -1);
	EXPECT_EQ(errno, EINVAL);

	/* arch_prctl ARCH_GET_FS / ARCH_GET_GS / ARCH_SET_GS */
	ASSERT_EQ(syscall(SYS_arch_prctl, ARCH_GET_FS, &orig_fs), 0);
	EXPECT_NE(orig_fs, 0UL);
	ASSERT_EQ(syscall(SYS_arch_prctl, ARCH_GET_GS, &orig_gs), 0);

	uint64_t gs_scratch[4] = { 0x1122334455667788ULL, 0, 0, 0 };
	ASSERT_EQ(syscall(SYS_arch_prctl, ARCH_SET_GS, (unsigned long)(uintptr_t)gs_scratch), 0);
	ASSERT_EQ(syscall(SYS_arch_prctl, ARCH_GET_GS, &cur_gs), 0);
	EXPECT_EQ(cur_gs, (unsigned long)(uintptr_t)gs_scratch);
	ASSERT_EQ(syscall(SYS_arch_prctl, ARCH_SET_GS, orig_gs), 0);

	errno = 0;
	EXPECT_EQ(syscall(SYS_arch_prctl, 0x9999, 0), -1);
	EXPECT_EQ(errno, EINVAL);
}

TEST(sethostname_reboot_einval_and_getrandom)
{
	struct utsname uts_orig, uts_new;
	uint8_t buf1[64], buf2[64];
	ssize_t r;

	/* sethostname: test and restore, or cleanly handle EPERM on unprivileged host */
	ASSERT_EQ(syscall(SYS_uname, &uts_orig), 0);
	const char *tmp_host = "lex-b9-host";
	if (syscall(SYS_sethostname, tmp_host, strlen(tmp_host)) == 0) {
		ASSERT_EQ(syscall(SYS_uname, &uts_new), 0);
		EXPECT_STREQ(uts_new.nodename, tmp_host);
		/* Restore original hostname */
		ASSERT_EQ(syscall(SYS_sethostname, uts_orig.nodename,
				  strlen(uts_orig.nodename)), 0);
		errno = 0;
		EXPECT_EQ(syscall(SYS_sethostname, tmp_host, 4096), -1);
		EXPECT_EQ(errno, EINVAL);
	} else {
		EXPECT_EQ(errno, EPERM);
	}

	/*
	 * reboot(2): NEVER pass RESTART/HALT/POWER_OFF!
	 * Only test invalid magic1 and invalid cmd returning EINVAL (or EPERM if non-root).
	 */
	errno = 0;
	EXPECT_EQ(syscall(SYS_reboot, 0xdeadbeefU, LINUX_REBOOT_MAGIC2, 0x11111111U, NULL), -1);
	if (geteuid() == 0) {
		EXPECT_EQ(errno, EINVAL);
	} else {
		EXPECT_TRUE(errno == EINVAL || errno == EPERM);
	}

	errno = 0;
	EXPECT_EQ(syscall(SYS_reboot, LINUX_REBOOT_MAGIC1, 0x12345678U, 0x11111111U, NULL), -1);
	if (geteuid() == 0) {
		EXPECT_EQ(errno, EINVAL);
	} else {
		EXPECT_TRUE(errno == EINVAL || errno == EPERM);
	}

	/* getrandom: GRND_NONBLOCK, GRND_RANDOM, invalid flags, NULL buf, distinctness */
	memset(buf1, 0, sizeof(buf1));
	memset(buf2, 0, sizeof(buf2));
	r = syscall(SYS_getrandom, buf1, sizeof(buf1), GRND_NONBLOCK);
	ASSERT_EQ(r, (ssize_t)sizeof(buf1));
	r = syscall(SYS_getrandom, buf2, sizeof(buf2), 0);
	ASSERT_EQ(r, (ssize_t)sizeof(buf2));
	EXPECT_NE(memcmp(buf1, buf2, sizeof(buf1)), 0);

	int nonzero = 0;
	for (size_t i = 0; i < sizeof(buf1); i++)
		nonzero |= (buf1[i] != 0);
	EXPECT_NE(nonzero, 0);

	r = syscall(SYS_getrandom, buf1, 16, GRND_RANDOM | GRND_NONBLOCK);
	EXPECT_TRUE(r == 16 || (r == -1 && errno == EAGAIN));

	errno = 0;
	EXPECT_EQ(syscall(SYS_getrandom, buf1, sizeof(buf1), 0x80000000U), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(syscall(SYS_getrandom, NULL, 16, 0), -1);
	EXPECT_EQ(errno, EFAULT);
}

TEST_HARNESS_MAIN
