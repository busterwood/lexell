// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for inotify_init(2), inotify_init1(2),
 * inotify_add_watch(2), and inotify_rm_watch(2) across VFS (/tmp) and ext4 (/mnt).
 */

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/inotify.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef SYS_inotify_init
#define SYS_inotify_init 253
#endif
#ifndef SYS_inotify_add_watch
#define SYS_inotify_add_watch 254
#endif
#ifndef SYS_inotify_rm_watch
#define SYS_inotify_rm_watch 255
#endif
#ifndef SYS_inotify_init1
#define SYS_inotify_init1 294
#endif

static int drain_events(int ifd, char *buf, size_t sz, size_t *out_len)
{
	ssize_t n;
	size_t total = 0;

	for (int i = 0; i < 8; i++) {
		n = read(ifd, buf + total, sz - total);
		if (n < 0) {
			if (errno == EAGAIN)
				break;
			return -1;
		}
		if (n == 0)
			break;
		total += (size_t)n;
		if (total >= sz)
			break;
	}
	*out_len = total;
	return 0;
}

static const struct inotify_event *find_event(const char *buf, size_t len,
					      int wd, uint32_t mask,
					      const char *name)
{
	size_t off = 0;

	while (off + sizeof(struct inotify_event) <= len) {
		const struct inotify_event *ev =
			(const struct inotify_event *)(buf + off);
		if ((wd < 0 || ev->wd == wd) && (ev->mask & mask) == mask) {
			if (!name || (ev->len > 0 && strcmp(ev->name, name) == 0))
				return ev;
		}
		off += sizeof(struct inotify_event) + ev->len;
	}
	return NULL;
}

FIXTURE(inotify_fs)
{
	char base[PATH_MAX];
	int dfd;
};

FIXTURE_VARIANT(inotify_fs)
{
	const char *prefix;
};

FIXTURE_VARIANT_ADD(inotify_fs, vfs)
{
	.prefix = "/tmp",
};

FIXTURE_VARIANT_ADD(inotify_fs, ext4)
{
	.prefix = "/mnt",
};

FIXTURE_SETUP(inotify_fs)
{
	if (access(variant->prefix, W_OK | X_OK) != 0)
		SKIP(return, "prefix %s not writable (errno=%d)",
		     variant->prefix, errno);

	snprintf(self->base, sizeof(self->base), "%s/ksft_inotify.XXXXXX",
		 variant->prefix);
	ASSERT_NE(mkdtemp(self->base), NULL);
	self->dfd = open(self->base, O_RDONLY | O_DIRECTORY);
	ASSERT_GE(self->dfd, 0);
}

FIXTURE_TEARDOWN(inotify_fs)
{
	if (self->dfd >= 0) {
		unlinkat(self->dfd, "alpha", 0);
		unlinkat(self->dfd, "beta", 0);
		unlinkat(self->dfd, "oneshot", 0);
		close(self->dfd);
		rmdir(self->base);
	}
}

TEST_F(inotify_fs, init_flags_and_errors)
{
	int ifd, ifd0, wd;
	char buf[512];

	/* Legacy inotify_init() clears FD_CLOEXEC */
	ifd0 = (int)syscall(SYS_inotify_init);
	ASSERT_GE(ifd0, 0);
	EXPECT_EQ(fcntl(ifd0, F_GETFD), 0);
	close(ifd0);

	/* Invalid flags -> EINVAL */
	errno = 0;
	EXPECT_EQ((int)syscall(SYS_inotify_init1, 0x1), -1);
	EXPECT_EQ(errno, EINVAL);

	/* IN_NONBLOCK | IN_CLOEXEC */
	ifd = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
	ASSERT_GE(ifd, 0);
	EXPECT_EQ(fcntl(ifd, F_GETFD), FD_CLOEXEC);
	EXPECT_NE(fcntl(ifd, F_GETFL) & O_NONBLOCK, 0);

	/* Empty nonblock read -> EAGAIN */
	errno = 0;
	EXPECT_EQ(read(ifd, buf, sizeof(buf)), -1);
	EXPECT_EQ(errno, EAGAIN);

	/* Bad paths / masks / fds */
	errno = 0;
	EXPECT_EQ(inotify_add_watch(ifd, "/no/such/path/xyz", IN_CREATE), -1);
	EXPECT_EQ(errno, ENOENT);

	errno = 0;
	EXPECT_EQ(inotify_add_watch(ifd, self->base, 0), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(inotify_add_watch(-1, self->base, IN_CREATE), -1);
	EXPECT_EQ(errno, EBADF);

	errno = 0;
	EXPECT_EQ(inotify_add_watch(self->dfd, self->base, IN_CREATE), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(inotify_rm_watch(ifd, 9999), -1);
	EXPECT_EQ(errno, EINVAL);

	wd = inotify_add_watch(ifd, self->base, IN_CREATE);
	ASSERT_GE(wd, 0);
	EXPECT_EQ(inotify_rm_watch(ifd, wd), 0);

	/* IN_IGNORED emitted on rm_watch */
	size_t len = 0;
	ASSERT_EQ(drain_events(ifd, buf, sizeof(buf), &len), 0);
	EXPECT_NE(find_event(buf, len, wd, IN_IGNORED, NULL), (const struct inotify_event *)NULL);

	/* Removing already removed watch -> EINVAL */
	errno = 0;
	EXPECT_EQ(inotify_rm_watch(ifd, wd), -1);
	EXPECT_EQ(errno, EINVAL);

	close(ifd);
}

TEST_F(inotify_fs, dir_events_create_modify_move_delete)
{
	char p_a[PATH_MAX], p_b[PATH_MAX], buf[2048];
	int ifd, wd, fd;
	size_t len = 0;
	struct pollfd pfd;
	const struct inotify_event *ev_from, *ev_to;

	snprintf(p_a, sizeof(p_a), "%s/alpha", self->base);
	snprintf(p_b, sizeof(p_b), "%s/beta", self->base);

	ifd = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
	ASSERT_GE(ifd, 0);

	wd = inotify_add_watch(ifd, self->base,
			       IN_CREATE | IN_MODIFY | IN_DELETE |
			       IN_MOVED_FROM | IN_MOVED_TO);
	ASSERT_GE(wd, 0);

	pfd.fd = ifd;
	pfd.events = POLLIN;
	EXPECT_EQ(poll(&pfd, 1, 0), 0);

	/* Create + Modify */
	fd = open(p_a, O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);
	ASSERT_EQ(write(fd, "hello", 5), 5);
	close(fd);

	EXPECT_EQ(poll(&pfd, 1, 0), 1);
	EXPECT_NE(pfd.revents & POLLIN, 0);
	ASSERT_EQ(drain_events(ifd, buf, sizeof(buf), &len), 0);
	EXPECT_NE(find_event(buf, len, wd, IN_CREATE, "alpha"),
		  (const struct inotify_event *)NULL);
	EXPECT_NE(find_event(buf, len, wd, IN_MODIFY, "alpha"),
		  (const struct inotify_event *)NULL);

	/* Drained -> poll returns 0 */
	EXPECT_EQ(poll(&pfd, 1, 0), 0);

	/* Rename within watched dir -> IN_MOVED_FROM + IN_MOVED_TO with matching cookie */
	ASSERT_EQ(rename(p_a, p_b), 0);
	ASSERT_EQ(drain_events(ifd, buf, sizeof(buf), &len), 0);
	ev_from = find_event(buf, len, wd, IN_MOVED_FROM, "alpha");
	ev_to = find_event(buf, len, wd, IN_MOVED_TO, "beta");
	ASSERT_NE(ev_from, (const struct inotify_event *)NULL);
	ASSERT_NE(ev_to, (const struct inotify_event *)NULL);
	EXPECT_NE(ev_from->cookie, 0u);
	EXPECT_EQ(ev_from->cookie, ev_to->cookie);

	/* Unlink -> IN_DELETE */
	ASSERT_EQ(unlink(p_b), 0);
	ASSERT_EQ(drain_events(ifd, buf, sizeof(buf), &len), 0);
	EXPECT_NE(find_event(buf, len, wd, IN_DELETE, "beta"),
		  (const struct inotify_event *)NULL);

	EXPECT_EQ(inotify_rm_watch(ifd, wd), 0);
	close(ifd);
}

TEST_F(inotify_fs, file_watch_and_oneshot)
{
	char p_f[PATH_MAX], buf[1024];
	int ifd, wd, fd;
	size_t len = 0;

	snprintf(p_f, sizeof(p_f), "%s/oneshot", self->base);
	fd = open(p_f, O_CREAT | O_RDWR | O_TRUNC, 0644);
	ASSERT_GE(fd, 0);

	ifd = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
	ASSERT_GE(ifd, 0);

	wd = inotify_add_watch(ifd, p_f, IN_MODIFY | IN_ONESHOT);
	ASSERT_GE(wd, 0);

	/* First write emits IN_MODIFY and IN_IGNORED (from IN_ONESHOT) */
	ASSERT_EQ(write(fd, "1", 1), 1);
	ASSERT_EQ(drain_events(ifd, buf, sizeof(buf), &len), 0);
	EXPECT_NE(find_event(buf, len, wd, IN_MODIFY, NULL),
		  (const struct inotify_event *)NULL);
	EXPECT_NE(find_event(buf, len, wd, IN_IGNORED, NULL),
		  (const struct inotify_event *)NULL);

	/* Second write emits nothing */
	ASSERT_EQ(write(fd, "2", 1), 1);
	ASSERT_EQ(drain_events(ifd, buf, sizeof(buf), &len), 0);
	EXPECT_EQ(len, (size_t)0);

	close(fd);
	close(ifd);
}

TEST_HARNESS_MAIN
