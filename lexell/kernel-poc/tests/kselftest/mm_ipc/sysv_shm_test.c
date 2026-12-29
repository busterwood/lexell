// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for shmget(2), shmat(2), shmctl(2), and shmdt(2).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ipc.h>
#include <sys/shm.h>
#include <sys/wait.h>
#include <unistd.h>

#include "kselftest_harness.h"

#define MAX_CLEANUP_IDS 8

FIXTURE(sysv_shm) {
	int ids[MAX_CLEANUP_IDS];
	int count;
};

FIXTURE_SETUP(sysv_shm)
{
	for (int i = 0; i < MAX_CLEANUP_IDS; i++)
		self->ids[i] = -1;
	self->count = 0;
}

FIXTURE_TEARDOWN_PARENT(sysv_shm)
{
	for (int i = 0; i < self->count; i++) {
		if (self->ids[i] >= 0)
			shmctl(self->ids[i], IPC_RMID, NULL);
	}
}

static int track_shm(FIXTURE_DATA(sysv_shm) *self, int shmid)
{
	if (shmid >= 0 && self->count < MAX_CLEANUP_IDS)
		self->ids[self->count++] = shmid;
	return shmid;
}

TEST_F(sysv_shm, shmget_create_excl_stat_set_rmid)
{
	size_t ps = (size_t)sysconf(_SC_PAGESIZE);
	key_t key = (key_t)(0x4c580000 | (getpid() & 0xffff));
	struct shmid_ds ds;
	int id1, id2;

	/* Zero size on new segment -> EINVAL */
	errno = 0;
	EXPECT_EQ(shmget(IPC_PRIVATE, 0, IPC_CREAT | 0600), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Non-existent key without IPC_CREAT -> ENOENT */
	errno = 0;
	EXPECT_EQ(shmget(key, ps, 0), -1);
	EXPECT_EQ(errno, ENOENT);

	/* IPC_PRIVATE creates unique segments */
	id1 = track_shm(self, shmget(IPC_PRIVATE, ps, IPC_CREAT | 0600));
	ASSERT_GE(id1, 0);
	id2 = track_shm(self, shmget(IPC_PRIVATE, ps, IPC_CREAT | 0600));
	ASSERT_GE(id2, 0);
	EXPECT_NE(id1, id2);

	/* Cleanup stale key if any, then create with IPC_CREAT | IPC_EXCL */
	int stale = shmget(key, 0, 0);
	if (stale >= 0)
		shmctl(stale, IPC_RMID, NULL);

	int kid = track_shm(self, shmget(key, ps, IPC_CREAT | IPC_EXCL | 0600));
	ASSERT_GE(kid, 0);

	/* Duplicate IPC_CREAT | IPC_EXCL -> EEXIST */
	errno = 0;
	EXPECT_EQ(shmget(key, ps, IPC_CREAT | IPC_EXCL | 0600), -1);
	EXPECT_EQ(errno, EEXIST);

	/* Lookup existing key succeeds, requesting larger size -> EINVAL */
	EXPECT_EQ(shmget(key, ps, 0), kid);
	errno = 0;
	EXPECT_EQ(shmget(key, ps * 2, 0), -1);
	EXPECT_EQ(errno, EINVAL);

	/* IPC_STAT checks initial metadata */
	memset(&ds, 0, sizeof(ds));
	ASSERT_EQ(shmctl(kid, IPC_STAT, &ds), 0);
	EXPECT_EQ((size_t)ds.shm_segsz, ps);
	EXPECT_EQ(ds.shm_cpid, getpid());
	EXPECT_EQ((int)ds.shm_nattch, 0);
	EXPECT_EQ(ds.shm_perm.mode & 0777, 0600);

	/* IPC_SET updates mode */
	ds.shm_perm.mode = 0640;
	ASSERT_EQ(shmctl(kid, IPC_SET, &ds), 0);
	memset(&ds, 0, sizeof(ds));
	ASSERT_EQ(shmctl(kid, IPC_STAT, &ds), 0);
	EXPECT_EQ(ds.shm_perm.mode & 0777, 0640);

	/* IPC_RMID removes key lookup */
	ASSERT_EQ(shmctl(id1, IPC_RMID, NULL), 0);
	ASSERT_EQ(shmctl(id2, IPC_RMID, NULL), 0);
	ASSERT_EQ(shmctl(kid, IPC_RMID, NULL), 0);
	self->count = 0;

	errno = 0;
	EXPECT_EQ(shmget(key, 0, 0), -1);
	EXPECT_EQ(errno, ENOENT);
}

TEST_F(sysv_shm, shmat_fork_shared_writes_and_rdonly)
{
	size_t ps = (size_t)sysconf(_SC_PAGESIZE);
	struct shmid_ds ds;
	unsigned char *p;
	int shmid;
	pid_t pid;
	int st = 0;

	shmid = track_shm(self, shmget(IPC_PRIVATE, ps, IPC_CREAT | 0600));
	ASSERT_GE(shmid, 0);

	p = shmat(shmid, NULL, 0);
	ASSERT_NE(p, (void *)-1);

	ASSERT_EQ(shmctl(shmid, IPC_STAT, &ds), 0);
	EXPECT_EQ((int)ds.shm_nattch, 1);
	EXPECT_EQ(ds.shm_lpid, getpid());

	memcpy(p, "parent_msg", 11);

	/* Child attaches via shmat, reads parent write, writes reply */
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		unsigned char *cp = shmat(shmid, NULL, 0);
		if (cp == (void *)-1)
			_exit(1);
		if (memcmp(cp, "parent_msg", 11) != 0)
			_exit(2);
		memcpy(cp + 64, "child_reply", 12);
		if (shmdt(cp) != 0)
			_exit(3);
		_exit(0);
	}
	while (waitpid(pid, &st, 0) < 0 && errno == EINTR)
		;
	ASSERT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 0);
	EXPECT_EQ(memcmp(p + 64, "child_reply", 12), 0);

	/* SHM_RDONLY: readable, write faults with SIGSEGV */
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		volatile unsigned char *rp = shmat(shmid, NULL, SHM_RDONLY);
		if (rp == (void *)-1)
			_exit(1);
		if (rp[0] != 'p')
			_exit(2);
		rp[0] = 'X'; /* Must SIGSEGV */
		_exit(0);
	}
	while (waitpid(pid, &st, 0) < 0 && errno == EINTR)
		;
	EXPECT_TRUE(WIFSIGNALED(st));
	EXPECT_EQ(WTERMSIG(st), SIGSEGV);

	/* Detach and verify nattch == 0 */
	ASSERT_EQ(shmdt(p), 0);
	ASSERT_EQ(shmctl(shmid, IPC_STAT, &ds), 0);
	EXPECT_EQ((int)ds.shm_nattch, 0);

	ASSERT_EQ(shmctl(shmid, IPC_RMID, NULL), 0);
	self->count = 0;
}

static int check_shmctl_bad_id(void)
{
	pid_t c = fork();
	int st = -1;
	struct shmid_ds ds;

	if (c < 0)
		return -1;
	if (c == 0) {
		errno = 0;
		int r = shmctl(-1, IPC_STAT, &ds);
		_exit((r == -1 && errno == EINVAL) ? 0 : 1);
	}
	while (waitpid(c, &st, 0) < 0 && errno == EINTR)
		;
	return (WIFEXITED(st) && WEXITSTATUS(st) == 0) ? 0 : -1;
}

TEST_F(sysv_shm, shmat_deferred_rmid_and_errors)
{
	size_t ps = (size_t)sysconf(_SC_PAGESIZE);
	struct shmid_ds ds;
	unsigned char *p;
	int shmid;

	shmid = track_shm(self, shmget(IPC_PRIVATE, ps, IPC_CREAT | 0600));
	ASSERT_GE(shmid, 0);

	p = shmat(shmid, NULL, 0);
	ASSERT_NE(p, (void *)-1);
	p[0] = 0xDE;

	/* IPC_RMID while attached: existing mapping stays valid until shmdt */
	ASSERT_EQ(shmctl(shmid, IPC_RMID, NULL), 0);
	self->count = 0;
	EXPECT_EQ(p[0], 0xDE);
	p[1] = 0xAD;
	EXPECT_EQ(p[1], 0xAD);
	ASSERT_EQ(shmdt(p), 0);

	/* shmdt on invalid / unattached address -> EINVAL */
	errno = 0;
	EXPECT_EQ(shmdt((void *)0x1234000), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(shmdt(NULL), -1);
	EXPECT_EQ(errno, EINVAL);

	/* shmctl with invalid id / invalid cmd -> EINVAL (fork guard in case kernel traps on -1) */
	EXPECT_EQ(check_shmctl_bad_id(), 0);

	int shmid2 = track_shm(self, shmget(IPC_PRIVATE, ps, IPC_CREAT | 0600));
	ASSERT_GE(shmid2, 0);
	errno = 0;
	EXPECT_EQ(shmctl(shmid2, 0x7fff, &ds), -1);
	EXPECT_EQ(errno, EINVAL);

	ASSERT_EQ(shmctl(shmid2, IPC_RMID, NULL), 0);
	self->count = 0;
}

TEST_HARNESS_MAIN
