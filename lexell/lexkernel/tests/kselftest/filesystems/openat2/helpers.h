// SPDX-License-Identifier: GPL-2.0-or-later
#ifndef __OPENAT2_KSELFTEST_HELPERS_H
#define __OPENAT2_KSELFTEST_HELPERS_H

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/types.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

#if defined(__has_include)
#if __has_include(<linux/openat2.h>)
#include <linux/openat2.h>
#endif
#endif

#ifndef RESOLVE_NO_XDEV
struct open_how {
	__u64 flags;
	__u64 mode;
	__u64 resolve;
};

#define OPENAT2_REGULAR		((__u64)1 << 32)
#define RESOLVE_NO_XDEV		0x01
#define RESOLVE_NO_MAGICLINKS	0x02
#define RESOLVE_NO_SYMLINKS	0x04
#define RESOLVE_BENEATH		0x08
#define RESOLVE_IN_ROOT		0x10
#define RESOLVE_CACHED		0x20
#endif

#ifndef OPEN_HOW_SIZE_VER0
#define OPEN_HOW_SIZE_VER0	24
#endif

#ifndef __NR_openat2
#define __NR_openat2		437
#endif

#ifndef O_PATH
#define O_PATH			0x200000
#endif

#ifndef O_TMPFILE
#define O_TMPFILE		(020000000 | O_DIRECTORY)
#endif

#ifndef ARRAY_SIZE
#define ARRAY_SIZE(a)		(sizeof(a) / sizeof((a)[0]))
#endif

struct __test_metadata;

static inline int raw_openat2(int dfd, const char *path, void *how, size_t size)
{
	long ret = syscall(__NR_openat2, dfd, path, how, size);
	return ret < 0 ? -errno : (int)ret;
}

static inline int sys_openat2(int dfd, const char *path, struct open_how *how)
{
	return raw_openat2(dfd, path, how, sizeof(*how));
}

static inline bool _openat2_is_supported(void)
{
	struct open_how how = { .flags = O_PATH };
	int fd = raw_openat2(AT_FDCWD, ".", &how, sizeof(how));
	if (fd >= 0) {
		close(fd);
		return true;
	}
	return fd != -ENOSYS;
}
#define openat2_supported (_openat2_is_supported())

static inline int touchat(int dfd, const char *path)
{
	int fd = openat(dfd, path, O_CREAT | O_WRONLY | O_CLOEXEC, 0644);
	if (fd >= 0) {
		close(fd);
		return 0;
	}
	return -1;
}

static inline char *fdreadlink(struct __test_metadata *_metadata, int fd)
{
	char proc[64];
	char buf[4096];
	ssize_t n;
	(void)_metadata;
	snprintf(proc, sizeof(proc), "/proc/self/fd/%d", fd);
	n = readlink(proc, buf, sizeof(buf) - 1);
	if (n < 0)
		return strdup("<unknown>");
	buf[n] = '\0';
	return strdup(buf);
}

static inline bool fdequal(struct __test_metadata *_metadata, int fd, int dfd, const char *path)
{
	struct stat st1, st2;
	(void)_metadata;
	if (fstat(fd, &st1) < 0)
		return false;
	if (!path) {
		if (fstat(dfd, &st2) < 0)
			return false;
	} else {
		if (fstatat(dfd, path, &st2, AT_SYMLINK_NOFOLLOW) < 0)
			return false;
	}
	return st1.st_dev == st2.st_dev && st1.st_ino == st2.st_ino;
}

#endif /* __OPENAT2_KSELFTEST_HELPERS_H */
