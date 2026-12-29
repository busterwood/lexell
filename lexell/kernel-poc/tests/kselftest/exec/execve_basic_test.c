// SPDX-License-Identifier: GPL-2.0
/*
 * Focused conformance tests for execve(2) and execveat(2) across VFS (/tmp)
 * and ext4 (/mnt), self-contained without requiring /bin/bash or /bin/true.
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
#include <sys/wait.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_execve
#define SYS_execve 59
#endif
#ifndef SYS_execveat
#define SYS_execveat 322
#endif

static char g_self_path[PATH_MAX];

static int raw_execve(const char *path, char *const argv[], char *const envp[])
{
	return (int)syscall(SYS_execve, path, argv, envp);
}

static int raw_execveat(int dirfd, const char *path, char *const argv[],
			char *const envp[], int flags)
{
	return (int)syscall(SYS_execveat, dirfd, path, argv, envp, flags);
}

static int copy_file(const char *src, const char *dst, mode_t mode)
{
	int sfd = open(src, O_RDONLY);
	if (sfd < 0)
		return -1;
	unlink(dst);
	int dfd = open(dst, O_WRONLY | O_CREAT | O_TRUNC, mode);
	if (dfd < 0) {
		int e = errno;
		close(sfd);
		errno = e;
		return -1;
	}
	char buf[4096];
	ssize_t n;
	while ((n = read(sfd, buf, sizeof(buf))) > 0) {
		ssize_t off = 0;
		while (off < n) {
			ssize_t w = write(dfd, buf + off, (size_t)(n - off));
			if (w <= 0) {
				int e = errno;
				close(sfd);
				close(dfd);
				errno = e;
				return -1;
			}
			off += w;
		}
	}
	close(sfd);
	fchmod(dfd, mode);
	close(dfd);
	return n < 0 ? -1 : 0;
}

FIXTURE(exec_fs)
{
	char base[PATH_MAX];
	int dfd;
};

FIXTURE_VARIANT(exec_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(exec_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(exec_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(exec_fs)
{
	char bin_p[PATH_MAX], noexec_p[PATH_MAX], empty_p[PATH_MAX];
	char badelf_p[PATH_MAX], script_p[PATH_MAX];

	snprintf(self->base, sizeof(self->base), "%s/ksft_exec.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);

	snprintf(bin_p, sizeof(bin_p), "%s/app", self->base);
	snprintf(noexec_p, sizeof(noexec_p), "%s/noexec", self->base);
	snprintf(empty_p, sizeof(empty_p), "%s/empty", self->base);
	snprintf(badelf_p, sizeof(badelf_p), "%s/badelf", self->base);
	snprintf(script_p, sizeof(script_p), "%s/script", self->base);

	ASSERT_EQ(copy_file(g_self_path, bin_p, 0755), 0);
	ASSERT_EQ(copy_file(g_self_path, noexec_p, 0644), 0);

	int fd = open(empty_p, O_CREAT | O_WRONLY | O_TRUNC, 0755);
	ASSERT_GE(fd, 0);
	fchmod(fd, 0755);
	close(fd);

	fd = open(badelf_p, O_CREAT | O_WRONLY | O_TRUNC, 0755);
	ASSERT_GE(fd, 0);
	fchmod(fd, 0755);
	ASSERT_EQ(write(fd, "NOT_AN_ELF", 10), 10);
	close(fd);

	fd = open(script_p, O_CREAT | O_WRONLY | O_TRUNC, 0755);
	ASSERT_GE(fd, 0);
	fchmod(fd, 0755);
	dprintf(fd, "#!%s --exec-shebang\n", bin_p);
	close(fd);

	ASSERT_EQ(mkdirat(self->dfd, "sub", 0755), 0);
	ASSERT_EQ(symlinkat("app", self->dfd, "sym_app"), 0);
	ASSERT_EQ(symlinkat("loop_b", self->dfd, "loop_a"), 0);
	ASSERT_EQ(symlinkat("loop_a", self->dfd, "loop_b"), 0);
}

FIXTURE_TEARDOWN(exec_fs)
{
	const char *names[] = {
		"app", "noexec", "empty", "badelf", "script",
		"sym_app", "loop_a", "loop_b", "sub"
	};
	for (size_t i = 0; i < ARRAY_SIZE(names); i++) {
		unlinkat(self->dfd, names[i], 0);
		unlinkat(self->dfd, names[i], AT_REMOVEDIR);
	}
	if (self->dfd >= 0)
		close(self->dfd);
	rmdir(self->base);
}

TEST_F(exec_fs, execve_argv_envp_cloexec_shebang)
{
	char bin_p[PATH_MAX], script_p[PATH_MAX];
	int open_fd, clo_fd, st;
	char fd_arg[32], clo_arg[32];
	pid_t pid;

	snprintf(bin_p, sizeof(bin_p), "%s/app", self->base);
	snprintf(script_p, sizeof(script_p), "%s/script", self->base);

	open_fd = openat(self->dfd, "noexec", O_RDONLY);
	ASSERT_GE(open_fd, 0);
	clo_fd = openat(self->dfd, "noexec", O_RDONLY | O_CLOEXEC);
	ASSERT_GE(clo_fd, 0);
	snprintf(fd_arg, sizeof(fd_arg), "%d", open_fd);
	snprintf(clo_arg, sizeof(clo_arg), "%d", clo_fd);

	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		char *argv[] = { "custom_argv0", "--exec-child", fd_arg, clo_arg, NULL };
		char *envp[] = { "KSFT_EXEC_ENV=OK42", NULL };
		raw_execve(bin_p, argv, envp);
		_exit(127);
	}
	ASSERT_EQ(waitpid(pid, &st, 0), pid);
	ASSERT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 42);

	/* Shebang script using self as interpreter via execve */
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		char *argv[] = { "ignored_argv0", "tail_arg", NULL };
		char *envp[] = { "KSFT_EXEC_ENV=SHEBANG_OK", NULL };
		raw_execve(script_p, argv, envp);
		_exit(127);
	}
	ASSERT_EQ(waitpid(pid, &st, 0), pid);
	ASSERT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 43);

	/* execveat via dirfd relative path */
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		char *argv[] = { "custom_argv0", "--exec-child", fd_arg, clo_arg, NULL };
		char *envp[] = { "KSFT_EXEC_ENV=OK42", NULL };
		raw_execveat(self->dfd, "app", argv, envp, 0);
		_exit(127);
	}
	ASSERT_EQ(waitpid(pid, &st, 0), pid);
	ASSERT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 42);

	/* execveat via O_PATH fd + AT_EMPTY_PATH */
	int opath_fd = openat(self->dfd, "app", O_PATH);
	ASSERT_GE(opath_fd, 0);
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		char *argv[] = { "custom_argv0", "--exec-child", fd_arg, clo_arg, NULL };
		char *envp[] = { "KSFT_EXEC_ENV=OK42", NULL };
		raw_execveat(opath_fd, "", argv, envp, AT_EMPTY_PATH);
		_exit(127);
	}
	ASSERT_EQ(waitpid(pid, &st, 0), pid);
	ASSERT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 42);
	close(opath_fd);
	close(open_fd);
	close(clo_fd);
}

TEST_F(exec_fs, execve_null_argv_handling)
{
	char bin_p[PATH_MAX];
	int st;
	pid_t pid;

	snprintf(bin_p, sizeof(bin_p), "%s/app", self->base);

	/* Linux 5.18+ replaces NULL argv with {"", NULL} */
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		char *envp[] = { "KSFT_NULL_ARGV_CHILD=1", NULL };
		raw_execve(bin_p, NULL, envp);
		_exit(127);
	}
	ASSERT_EQ(waitpid(pid, &st, 0), pid);
	ASSERT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 0);

	/* Empty argv {NULL} also becomes {"", NULL} */
	pid = fork();
	ASSERT_GE(pid, 0);
	if (pid == 0) {
		char *empty_argv[] = { NULL };
		char *envp[] = { "KSFT_NULL_ARGV_CHILD=1", NULL };
		raw_execve(bin_p, empty_argv, envp);
		_exit(127);
	}
	ASSERT_EQ(waitpid(pid, &st, 0), pid);
	ASSERT_TRUE(WIFEXITED(st));
	EXPECT_EQ(WEXITSTATUS(st), 0);
}

TEST_F(exec_fs, execve_and_execveat_errors)
{
	char noexec_p[PATH_MAX], sub_p[PATH_MAX], empty_p[PATH_MAX];
	char badelf_p[PATH_MAX], loop_p[PATH_MAX], notdir_p[PATH_MAX];
	char *argv[] = { "test", NULL };
	char *envp[] = { NULL };

	snprintf(noexec_p, sizeof(noexec_p), "%s/noexec", self->base);
	snprintf(sub_p, sizeof(sub_p), "%s/sub", self->base);
	snprintf(empty_p, sizeof(empty_p), "%s/empty", self->base);
	snprintf(badelf_p, sizeof(badelf_p), "%s/badelf", self->base);
	snprintf(loop_p, sizeof(loop_p), "%s/loop_a", self->base);
	snprintf(notdir_p, sizeof(notdir_p), "%s/noexec/child", self->base);

	/* ENOENT */
	errno = 0;
	EXPECT_EQ(raw_execve("/no/such/binary", argv, envp), -1);
	EXPECT_EQ(errno, ENOENT);
	errno = 0;
	EXPECT_EQ(raw_execve("", argv, envp), -1);
	EXPECT_EQ(errno, ENOENT);

	/* EACCES: non-executable & directory */
	errno = 0;
	EXPECT_EQ(raw_execve(noexec_p, argv, envp), -1);
	EXPECT_EQ(errno, EACCES);
	errno = 0;
	EXPECT_EQ(raw_execve(sub_p, argv, envp), -1);
	EXPECT_EQ(errno, EACCES);

	/* ENOEXEC: empty file & invalid ELF header */
	errno = 0;
	EXPECT_EQ(raw_execve(empty_p, argv, envp), -1);
	EXPECT_EQ(errno, ENOEXEC);
	errno = 0;
	EXPECT_EQ(raw_execve(badelf_p, argv, envp), -1);
	EXPECT_EQ(errno, ENOEXEC);

	/* ELOOP: symlink loop and AT_SYMLINK_NOFOLLOW */
	errno = 0;
	EXPECT_EQ(raw_execve(loop_p, argv, envp), -1);
	EXPECT_EQ(errno, ELOOP);
	errno = 0;
	EXPECT_EQ(raw_execveat(self->dfd, "sym_app", argv, envp, AT_SYMLINK_NOFOLLOW), -1);
	EXPECT_EQ(errno, ELOOP);

	/* ENOTDIR, EFAULT, EBADF, EINVAL */
	errno = 0;
	EXPECT_EQ(raw_execve(notdir_p, argv, envp), -1);
	EXPECT_EQ(errno, ENOTDIR);
	errno = 0;
	EXPECT_EQ(raw_execve(NULL, argv, envp), -1);
	EXPECT_EQ(errno, EFAULT);
	errno = 0;
	EXPECT_EQ(raw_execveat(9999, "app", argv, envp, 0), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(raw_execveat(self->dfd, "app", argv, envp, 0xFFFF), -1);
	EXPECT_EQ(errno, EINVAL);
}

int main(int argc, char **argv)
{
	if (getenv("KSFT_NULL_ARGV_CHILD")) {
		if (argc < 1 || argv[0] == NULL || argv[0][0] != '\0')
			return 55;
		return 0;
	}
	if (argc >= 4 && strcmp(argv[1], "--exec-child") == 0) {
		int open_fd = atoi(argv[2]);
		int clo_fd = atoi(argv[3]);
		const char *env = getenv("KSFT_EXEC_ENV");
		if (strcmp(argv[0], "custom_argv0") != 0)
			return 11;
		if (!env || strcmp(env, "OK42") != 0)
			return 12;
		if (fcntl(open_fd, F_GETFD) < 0)
			return 13;
		if (fcntl(clo_fd, F_GETFD) != -1 || errno != EBADF)
			return 14;
		return 42;
	}
	if (argc >= 4 && strcmp(argv[1], "--exec-shebang") == 0) {
		const char *env = getenv("KSFT_EXEC_ENV");
		if (!env || strcmp(env, "SHEBANG_OK") != 0)
			return 21;
		if (strcmp(argv[3], "tail_arg") != 0)
			return 22;
		return 43;
	}

	if (realpath(argv[0], g_self_path) == NULL)
		snprintf(g_self_path, sizeof(g_self_path), "%s", "/mnt/app/target");

	return test_harness_run(argc, argv);
}
