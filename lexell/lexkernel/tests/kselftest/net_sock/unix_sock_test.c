// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for AF_UNIX sockets and socket core syscalls:
 * socket(2), socketpair(2), bind(2), listen(2), accept(2), accept4(2),
 * connect(2), getsockname(2), getpeername(2), shutdown(2),
 * sendto(2), recvfrom(2), sendmsg(2), recvmsg(2), and SCM_RIGHTS.
 */

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

#include "kselftest_harness.h"

#ifndef MSG_CMSG_CLOEXEC
#define MSG_CMSG_CLOEXEC 0x40000000
#endif

static socklen_t make_unix_path_addr(struct sockaddr_un *addr, const char *path)
{
	memset(addr, 0, sizeof(*addr));
	addr->sun_family = AF_UNIX;
	snprintf(addr->sun_path, sizeof(addr->sun_path), "%s", path);
	return (socklen_t)(offsetof(struct sockaddr_un, sun_path) + strlen(addr->sun_path) + 1);
}

static socklen_t make_unix_abs_addr(struct sockaddr_un *addr, const char *name)
{
	size_t nlen = strlen(name);

	memset(addr, 0, sizeof(*addr));
	addr->sun_family = AF_UNIX;
	addr->sun_path[0] = '\0';
	memcpy(addr->sun_path + 1, name, nlen);
	return (socklen_t)(offsetof(struct sockaddr_un, sun_path) + 1 + nlen);
}

TEST(unix_errors_and_invalid_args)
{
	int sv[2], pfd[2], fd, srv, ret;
	struct sockaddr_un addr;
	socklen_t alen;
	char buf[8];
	char path[96];
	struct iovec iov = { .iov_base = buf, .iov_len = sizeof(buf) };
	struct msghdr msg = { .msg_iov = &iov, .msg_iovlen = 1 };

	/* Invalid domain / type / protocol */
	errno = 0;
	EXPECT_EQ(socket(AF_MAX, SOCK_STREAM, 0), -1);
	EXPECT_EQ(errno, EAFNOSUPPORT);

	errno = 0;
	EXPECT_EQ(socket(AF_UNIX, 999, 0), -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(socket(AF_UNIX, SOCK_STREAM, 999), -1);
	EXPECT_EQ(errno, EPROTONOSUPPORT);

	errno = 0;
	EXPECT_EQ(socketpair(AF_INET, SOCK_STREAM, 0, sv), -1);
	EXPECT_TRUE(errno == EOPNOTSUPP || errno == EAFNOSUPPORT);

	errno = 0;
	EXPECT_EQ(socketpair(AF_UNIX, SOCK_STREAM | 0x00400000, 0, sv), -1);
	EXPECT_EQ(errno, EINVAL);

	/* EBADF and ENOTSOCK across socket syscalls */
	ASSERT_EQ(pipe(pfd), 0);
	snprintf(path, sizeof(path), "/tmp/ksft_err_%d.sock", (int)getpid());
	unlink(path);
	alen = make_unix_path_addr(&addr, path);

	errno = 0;
	EXPECT_EQ(bind(-1, (struct sockaddr *)&addr, alen), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(bind(pfd[0], (struct sockaddr *)&addr, alen), -1);
	EXPECT_EQ(errno, ENOTSOCK);

	errno = 0;
	EXPECT_EQ(listen(pfd[0], 1), -1);
	EXPECT_EQ(errno, ENOTSOCK);

	errno = 0;
	EXPECT_EQ(accept(pfd[0], NULL, NULL), -1);
	EXPECT_EQ(errno, ENOTSOCK);

	errno = 0;
	EXPECT_EQ(accept4(pfd[0], NULL, NULL, 0), -1);
	EXPECT_EQ(errno, ENOTSOCK);

	errno = 0;
	EXPECT_EQ(connect(pfd[0], (struct sockaddr *)&addr, alen), -1);
	EXPECT_EQ(errno, ENOTSOCK);

	alen = sizeof(addr);
	errno = 0;
	EXPECT_EQ(getsockname(pfd[0], (struct sockaddr *)&addr, &alen), -1);
	EXPECT_EQ(errno, ENOTSOCK);

	alen = sizeof(addr);
	errno = 0;
	EXPECT_EQ(getpeername(pfd[0], (struct sockaddr *)&addr, &alen), -1);
	EXPECT_EQ(errno, ENOTSOCK);

	errno = 0;
	EXPECT_EQ(shutdown(pfd[0], SHUT_RDWR), -1);
	EXPECT_EQ(errno, ENOTSOCK);

	errno = 0;
	EXPECT_EQ(sendto(pfd[1], "a", 1, 0, NULL, 0), -1);
	EXPECT_EQ(errno, ENOTSOCK);

	errno = 0;
	EXPECT_EQ(recvfrom(pfd[0], buf, sizeof(buf), 0, NULL, NULL), -1);
	EXPECT_EQ(errno, ENOTSOCK);

	errno = 0;
	EXPECT_EQ(sendmsg(pfd[1], &msg, 0), -1);
	EXPECT_EQ(errno, ENOTSOCK);

	errno = 0;
	EXPECT_EQ(recvmsg(pfd[0], &msg, 0), -1);
	EXPECT_EQ(errno, ENOTSOCK);

	close(pfd[0]);
	close(pfd[1]);

	/* getpeername on unconnected socket -> ENOTCONN */
	fd = socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK, 0);
	ASSERT_GE(fd, 0);
	alen = sizeof(addr);
	errno = 0;
	EXPECT_EQ(getpeername(fd, (struct sockaddr *)&addr, &alen), -1);
	EXPECT_EQ(errno, ENOTCONN);

	/* accept4 invalid flags -> EINVAL (SOCK_NONBLOCK prevents hang if flags aren't validated) */
	alen = make_unix_path_addr(&addr, path);
	ASSERT_EQ(bind(fd, (struct sockaddr *)&addr, alen), 0);
	ASSERT_EQ(listen(fd, 2), 0);
	errno = 0;
	EXPECT_EQ(accept4(fd, NULL, NULL, 0x1234), -1);
	EXPECT_EQ(errno, EINVAL);
	close(fd);
	unlink(path);

	/* shutdown invalid how -> EINVAL, connect on connected stream -> EISCONN */
	srv = socket(AF_UNIX, SOCK_STREAM, 0);
	ASSERT_GE(srv, 0);
	alen = make_unix_path_addr(&addr, path);
	ASSERT_EQ(bind(srv, (struct sockaddr *)&addr, alen), 0);
	ASSERT_EQ(listen(srv, 2), 0);

	ASSERT_EQ(socketpair(AF_UNIX, SOCK_STREAM, 0, sv), 0);
	errno = 0;
	ret = shutdown(sv[0], 99);
	EXPECT_EQ(ret, -1);
	EXPECT_EQ(errno, EINVAL);

	errno = 0;
	EXPECT_EQ(connect(sv[0], (struct sockaddr *)&addr, alen), -1);
	EXPECT_EQ(errno, EISCONN);
	close(sv[0]);
	close(sv[1]);
	close(srv);
	unlink(path);
}

TEST(unix_socketpair_stream_dgram_seqpacket)
{
	int sv[2];
	char buf[32];
	struct sockaddr_un peer;
	socklen_t plen;

	/* SOCK_STREAM + SOCK_CLOEXEC + SOCK_NONBLOCK */
	ASSERT_EQ(socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0, sv), 0);
	EXPECT_EQ(fcntl(sv[0], F_GETFD), FD_CLOEXEC);
	EXPECT_EQ(fcntl(sv[1], F_GETFD), FD_CLOEXEC);
	EXPECT_NE(fcntl(sv[0], F_GETFL) & O_NONBLOCK, 0);
	EXPECT_NE(fcntl(sv[1], F_GETFL) & O_NONBLOCK, 0);

	errno = 0;
	EXPECT_EQ(recvfrom(sv[1], buf, sizeof(buf), 0, NULL, NULL), -1);
	EXPECT_EQ(errno, EAGAIN);

	plen = sizeof(peer);
	memset(&peer, 0, sizeof(peer));
	EXPECT_EQ(getsockname(sv[0], (struct sockaddr *)&peer, &plen), 0);
	EXPECT_EQ(peer.sun_family, AF_UNIX);

	plen = sizeof(peer);
	memset(&peer, 0, sizeof(peer));
	EXPECT_EQ(getpeername(sv[0], (struct sockaddr *)&peer, &plen), 0);
	EXPECT_EQ(peer.sun_family, AF_UNIX);

	ASSERT_EQ(sendto(sv[0], "hello", 5, 0, NULL, 0), 5);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(recvfrom(sv[1], buf, 3, MSG_PEEK, NULL, NULL), 3);
	EXPECT_STREQ(buf, "hel");
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(recvfrom(sv[1], buf, sizeof(buf), 0, NULL, NULL), 5);
	EXPECT_STREQ(buf, "hello");
	close(sv[0]);
	close(sv[1]);

	/* SOCK_DGRAM: preserves record boundaries & MSG_TRUNC */
	int r_dgram = socketpair(AF_UNIX, SOCK_DGRAM | SOCK_NONBLOCK, 0, sv);
	EXPECT_EQ(r_dgram, 0);
	if (r_dgram == 0) {
		ASSERT_EQ(sendto(sv[0], "abcde", 5, 0, NULL, 0), 5);
		ASSERT_EQ(sendto(sv[0], "xyz", 3, 0, NULL, 0), 3);

		memset(buf, 0, sizeof(buf));
		EXPECT_EQ(recvfrom(sv[1], buf, 2, MSG_TRUNC, NULL, NULL), 5);
		EXPECT_EQ(memcmp(buf, "ab", 2), 0);
		memset(buf, 0, sizeof(buf));
		EXPECT_EQ(recvfrom(sv[1], buf, sizeof(buf), 0, NULL, NULL), 3);
		EXPECT_STREQ(buf, "xyz");
		close(sv[0]);
		close(sv[1]);
	}

	/* SOCK_SEQPACKET: preserves boundaries + MSG_TRUNC */
	int r_seq = socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_NONBLOCK, 0, sv);
	EXPECT_EQ(r_seq, 0);
	if (r_seq == 0) {
		ASSERT_EQ(sendto(sv[0], "alpha", 5, 0, NULL, 0), 5);
		ASSERT_EQ(sendto(sv[0], "beta", 4, 0, NULL, 0), 4);

		struct iovec iov = { .iov_base = buf, .iov_len = sizeof(buf) };
		struct msghdr msg = { .msg_iov = &iov, .msg_iovlen = 1 };
		memset(buf, 0, sizeof(buf));
		EXPECT_EQ(recvmsg(sv[1], &msg, 0), 5);
		EXPECT_STREQ(buf, "alpha");

		iov.iov_len = 2;
		memset(buf, 0, sizeof(buf));
		memset(&msg, 0, sizeof(msg));
		msg.msg_iov = &iov;
		msg.msg_iovlen = 1;
		EXPECT_EQ(recvmsg(sv[1], &msg, MSG_TRUNC), 4);
		EXPECT_EQ(memcmp(buf, "be", 2), 0);
		EXPECT_NE(msg.msg_flags & MSG_TRUNC, 0);

		close(sv[0]);
		close(sv[1]);
	}
}

TEST(unix_bind_listen_accept4_connect_pathname_and_abstract)
{
	char path[96];
	char absname[64];
	struct sockaddr_un srv_addr, got_addr, peer_addr;
	socklen_t srv_len, got_len, peer_len;
	int srv, cli, acc, dup_fd;
	char buf[16];

	/* Pathname AF_UNIX */
	snprintf(path, sizeof(path), "/tmp/ksft_unix_%d.sock", (int)getpid());
	unlink(path);
	srv_len = make_unix_path_addr(&srv_addr, path);

	srv = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
	ASSERT_GE(srv, 0);
	ASSERT_EQ(bind(srv, (struct sockaddr *)&srv_addr, srv_len), 0);

	/* Duplicate bind -> EADDRINUSE */
	dup_fd = socket(AF_UNIX, SOCK_STREAM, 0);
	ASSERT_GE(dup_fd, 0);
	errno = 0;
	EXPECT_EQ(bind(dup_fd, (struct sockaddr *)&srv_addr, srv_len), -1);
	EXPECT_EQ(errno, EADDRINUSE);
	close(dup_fd);

	got_len = sizeof(got_addr);
	memset(&got_addr, 0, sizeof(got_addr));
	ASSERT_EQ(getsockname(srv, (struct sockaddr *)&got_addr, &got_len), 0);
	EXPECT_EQ(got_addr.sun_family, AF_UNIX);
	EXPECT_STREQ(got_addr.sun_path, path);

	ASSERT_EQ(listen(srv, 4), 0);

	cli = socket(AF_UNIX, SOCK_STREAM, 0);
	ASSERT_GE(cli, 0);
	ASSERT_EQ(connect(cli, (struct sockaddr *)&srv_addr, srv_len), 0);

	peer_len = sizeof(peer_addr);
	acc = accept4(srv, (struct sockaddr *)&peer_addr, &peer_len,
		      SOCK_CLOEXEC | SOCK_NONBLOCK);
	ASSERT_GE(acc, 0);
	EXPECT_EQ(fcntl(acc, F_GETFD), FD_CLOEXEC);
	EXPECT_NE(fcntl(acc, F_GETFL) & O_NONBLOCK, 0);

	peer_len = sizeof(peer_addr);
	memset(&peer_addr, 0, sizeof(peer_addr));
	EXPECT_EQ(getpeername(cli, (struct sockaddr *)&peer_addr, &peer_len), 0);
	EXPECT_EQ(peer_addr.sun_family, AF_UNIX);
	EXPECT_STREQ(peer_addr.sun_path, path);

	ASSERT_EQ(sendto(cli, "path", 4, 0, NULL, 0), 4);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(recvfrom(acc, buf, sizeof(buf), 0, NULL, NULL), 4);
	EXPECT_STREQ(buf, "path");

	close(acc);
	close(cli);
	close(srv);
	unlink(path);

	/* Connect to nonexistent pathname -> ENOENT */
	cli = socket(AF_UNIX, SOCK_STREAM, 0);
	ASSERT_GE(cli, 0);
	errno = 0;
	EXPECT_EQ(connect(cli, (struct sockaddr *)&srv_addr, srv_len), -1);
	EXPECT_EQ(errno, ENOENT);
	close(cli);

	/* Abstract AF_UNIX */
	snprintf(absname, sizeof(absname), "ksft_abs_%d", (int)getpid());
	srv_len = make_unix_abs_addr(&srv_addr, absname);

	srv = socket(AF_UNIX, SOCK_SEQPACKET, 0);
	ASSERT_GE(srv, 0);
	int r_abs = bind(srv, (struct sockaddr *)&srv_addr, srv_len);
	EXPECT_EQ(r_abs, 0);
	if (r_abs == 0) {
		dup_fd = socket(AF_UNIX, SOCK_SEQPACKET, 0);
		ASSERT_GE(dup_fd, 0);
		errno = 0;
		EXPECT_EQ(bind(dup_fd, (struct sockaddr *)&srv_addr, srv_len), -1);
		EXPECT_EQ(errno, EADDRINUSE);
		close(dup_fd);

		got_len = sizeof(got_addr);
		memset(&got_addr, 0, sizeof(got_addr));
		ASSERT_EQ(getsockname(srv, (struct sockaddr *)&got_addr, &got_len), 0);
		EXPECT_EQ(got_len, srv_len);
		EXPECT_EQ(memcmp(&got_addr, &srv_addr, srv_len), 0);

		ASSERT_EQ(listen(srv, 2), 0);
		cli = socket(AF_UNIX, SOCK_SEQPACKET, 0);
		ASSERT_GE(cli, 0);
		ASSERT_EQ(connect(cli, (struct sockaddr *)&srv_addr, srv_len), 0);

		acc = accept(srv, NULL, NULL);
		ASSERT_GE(acc, 0);

		peer_len = sizeof(peer_addr);
		memset(&peer_addr, 0, sizeof(peer_addr));
		EXPECT_EQ(getpeername(cli, (struct sockaddr *)&peer_addr, &peer_len), 0);
		EXPECT_EQ(peer_len, srv_len);
		EXPECT_EQ(memcmp(&peer_addr, &srv_addr, srv_len), 0);

		ASSERT_EQ(sendto(cli, "abst", 4, 0, NULL, 0), 4);
		memset(buf, 0, sizeof(buf));
		EXPECT_EQ(recvfrom(acc, buf, sizeof(buf), 0, NULL, NULL), 4);
		EXPECT_STREQ(buf, "abst");

		close(acc);
		close(cli);
	}
	close(srv);
}

TEST(unix_shutdown_epipe_and_eof)
{
	int sv[2];
	char buf[8];
	void (*old_sig)(int);

	old_sig = signal(SIGPIPE, SIG_IGN);

	/* SHUT_WR -> local EPIPE on send, peer EOF on recv */
	ASSERT_EQ(socketpair(AF_UNIX, SOCK_STREAM, 0, sv), 0);
	ASSERT_EQ(shutdown(sv[0], SHUT_WR), 0);
	EXPECT_EQ(recvfrom(sv[1], buf, sizeof(buf), 0, NULL, NULL), 0);
	errno = 0;
	EXPECT_EQ(sendto(sv[0], "x", 1, 0, NULL, 0), -1);
	EXPECT_EQ(errno, EPIPE);
	close(sv[0]);
	close(sv[1]);

	/* SHUT_RD -> local EOF on recv, peer EPIPE on send */
	ASSERT_EQ(socketpair(AF_UNIX, SOCK_STREAM, 0, sv), 0);
	ASSERT_EQ(shutdown(sv[0], SHUT_RD), 0);
	EXPECT_EQ(recvfrom(sv[0], buf, sizeof(buf), 0, NULL, NULL), 0);
	errno = 0;
	EXPECT_EQ(sendto(sv[1], "x", 1, 0, NULL, 0), -1);
	EXPECT_EQ(errno, EPIPE);
	close(sv[0]);
	close(sv[1]);

	/* SHUT_RDWR -> both directions EOF & EPIPE */
	ASSERT_EQ(socketpair(AF_UNIX, SOCK_STREAM, 0, sv), 0);
	ASSERT_EQ(shutdown(sv[0], SHUT_RDWR), 0);
	EXPECT_EQ(recvfrom(sv[0], buf, sizeof(buf), 0, NULL, NULL), 0);
	EXPECT_EQ(recvfrom(sv[1], buf, sizeof(buf), 0, NULL, NULL), 0);
	errno = 0;
	EXPECT_EQ(sendto(sv[0], "x", 1, 0, NULL, 0), -1);
	EXPECT_EQ(errno, EPIPE);
	errno = 0;
	EXPECT_EQ(sendto(sv[1], "x", 1, 0, NULL, 0), -1);
	EXPECT_EQ(errno, EPIPE);
	close(sv[0]);
	close(sv[1]);

	signal(SIGPIPE, old_sig);
}

TEST(unix_scm_rights_fd_passing)
{
	int sv[2], pfd[2], tmpfd;
	int send_fds[2], recv_fds[2];
	char tmpl[] = "/tmp/ksft_scm_file.XXXXXX";
	char cmsg_send[CMSG_SPACE(sizeof(send_fds))];
	char cmsg_recv[CMSG_SPACE(sizeof(recv_fds))];
	char sbuf[] = "fdpass";
	char rbuf[16];
	struct iovec siov = { .iov_base = sbuf, .iov_len = sizeof(sbuf) - 1 };
	struct iovec riov = { .iov_base = rbuf, .iov_len = sizeof(rbuf) };
	struct msghdr smsg = { 0 }, rmsg = { 0 };
	struct cmsghdr *cmsg;

	ASSERT_EQ(socketpair(AF_UNIX, SOCK_STREAM, 0, sv), 0);
	ASSERT_EQ(pipe(pfd), 0);
	ASSERT_EQ(write(pfd[1], "magic", 5), 5);
	close(pfd[1]);

	tmpfd = mkstemp(tmpl);
	ASSERT_GE(tmpfd, 0);
	ASSERT_EQ(write(tmpfd, "filedata", 8), 8);
	ASSERT_EQ(lseek(tmpfd, 0, SEEK_SET), 0);

	send_fds[0] = pfd[0];
	send_fds[1] = tmpfd;

	memset(cmsg_send, 0, sizeof(cmsg_send));
	smsg.msg_iov = &siov;
	smsg.msg_iovlen = 1;
	smsg.msg_control = cmsg_send;
	smsg.msg_controllen = sizeof(cmsg_send);
	cmsg = CMSG_FIRSTHDR(&smsg);
	cmsg->cmsg_level = SOL_SOCKET;
	cmsg->cmsg_type = SCM_RIGHTS;
	cmsg->cmsg_len = CMSG_LEN(sizeof(send_fds));
	memcpy(CMSG_DATA(cmsg), send_fds, sizeof(send_fds));

	ASSERT_EQ(sendmsg(sv[0], &smsg, 0), 6);

	/* First peek with MSG_PEEK | MSG_CMSG_CLOEXEC */
	memset(rbuf, 0, sizeof(rbuf));
	memset(cmsg_recv, 0, sizeof(cmsg_recv));
	rmsg.msg_iov = &riov;
	rmsg.msg_iovlen = 1;
	rmsg.msg_control = cmsg_recv;
	rmsg.msg_controllen = sizeof(cmsg_recv);
	ssize_t pr = recvmsg(sv[1], &rmsg, MSG_PEEK | MSG_CMSG_CLOEXEC);
	EXPECT_EQ(pr, 6);
	if (pr == 6) {
		EXPECT_EQ(memcmp(rbuf, "fdpass", 6), 0);
		cmsg = CMSG_FIRSTHDR(&rmsg);
		EXPECT_NE(cmsg, NULL);
		if (cmsg != NULL) {
			EXPECT_EQ(cmsg->cmsg_level, SOL_SOCKET);
			EXPECT_EQ(cmsg->cmsg_type, SCM_RIGHTS);
			EXPECT_EQ(cmsg->cmsg_len, CMSG_LEN(sizeof(recv_fds)));
			if (cmsg->cmsg_len == CMSG_LEN(sizeof(recv_fds))) {
				memcpy(recv_fds, CMSG_DATA(cmsg), sizeof(recv_fds));
				EXPECT_EQ(fcntl(recv_fds[0], F_GETFD), FD_CLOEXEC);
				EXPECT_EQ(fcntl(recv_fds[1], F_GETFD), FD_CLOEXEC);
				close(recv_fds[0]);
				close(recv_fds[1]);
			}
		}
	}

	/* Now actually consume message with MSG_CMSG_CLOEXEC */
	close(pfd[0]);
	close(tmpfd);
	memset(rbuf, 0, sizeof(rbuf));
	memset(cmsg_recv, 0, sizeof(cmsg_recv));
	memset(&rmsg, 0, sizeof(rmsg));
	rmsg.msg_iov = &riov;
	rmsg.msg_iovlen = 1;
	rmsg.msg_control = cmsg_recv;
	rmsg.msg_controllen = sizeof(cmsg_recv);
	ASSERT_EQ(recvmsg(sv[1], &rmsg, MSG_CMSG_CLOEXEC), 6);
	cmsg = CMSG_FIRSTHDR(&rmsg);
	ASSERT_NE(cmsg, NULL);
	ASSERT_EQ(cmsg->cmsg_len, CMSG_LEN(sizeof(recv_fds)));
	memcpy(recv_fds, CMSG_DATA(cmsg), sizeof(recv_fds));
	EXPECT_EQ(fcntl(recv_fds[0], F_GETFD), FD_CLOEXEC);
	EXPECT_EQ(fcntl(recv_fds[1], F_GETFD), FD_CLOEXEC);

	memset(rbuf, 0, sizeof(rbuf));
	EXPECT_EQ(read(recv_fds[0], rbuf, 5), 5);
	EXPECT_STREQ(rbuf, "magic");

	memset(rbuf, 0, sizeof(rbuf));
	EXPECT_EQ(read(recv_fds[1], rbuf, 8), 8);
	EXPECT_STREQ(rbuf, "filedata");
	close(recv_fds[0]);
	close(recv_fds[1]);
	unlink(tmpl);

	/* Test MSG_CTRUNC on stream */
	ASSERT_EQ(pipe(pfd), 0);
	close(pfd[1]);
	send_fds[0] = pfd[0];
	send_fds[1] = pfd[0];
	memset(cmsg_send, 0, sizeof(cmsg_send));
	cmsg = CMSG_FIRSTHDR(&smsg);
	cmsg->cmsg_level = SOL_SOCKET;
	cmsg->cmsg_type = SCM_RIGHTS;
	cmsg->cmsg_len = CMSG_LEN(sizeof(send_fds));
	memcpy(CMSG_DATA(cmsg), send_fds, sizeof(send_fds));
	ASSERT_EQ(sendmsg(sv[0], &smsg, 0), 6);
	close(pfd[0]);

	char small_cmsg[4];
	memset(rbuf, 0, sizeof(rbuf));
	memset(&rmsg, 0, sizeof(rmsg));
	rmsg.msg_iov = &riov;
	rmsg.msg_iovlen = 1;
	rmsg.msg_control = small_cmsg;
	rmsg.msg_controllen = sizeof(small_cmsg);
	EXPECT_EQ(recvmsg(sv[1], &rmsg, 0), 6);
	EXPECT_NE(rmsg.msg_flags & MSG_CTRUNC, 0);

	close(sv[0]);
	close(sv[1]);

	/* Test MSG_TRUNC + MSG_CTRUNC on SOCK_DGRAM if supported */
	int r_dg = socketpair(AF_UNIX, SOCK_DGRAM, 0, sv);
	EXPECT_EQ(r_dg, 0);
	if (r_dg == 0) {
		ASSERT_EQ(pipe(pfd), 0);
		close(pfd[1]);
		send_fds[0] = pfd[0];
		send_fds[1] = pfd[0];
		memcpy(CMSG_DATA(cmsg), send_fds, sizeof(send_fds));
		ASSERT_EQ(sendmsg(sv[0], &smsg, 0), 6);
		close(pfd[0]);

		char small_buf[2];
		struct iovec tiny_iov = { .iov_base = small_buf, .iov_len = sizeof(small_buf) };
		memset(&rmsg, 0, sizeof(rmsg));
		rmsg.msg_iov = &tiny_iov;
		rmsg.msg_iovlen = 1;
		rmsg.msg_control = small_cmsg;
		rmsg.msg_controllen = sizeof(small_cmsg);
		EXPECT_EQ(recvmsg(sv[1], &rmsg, 0), 2);
		EXPECT_NE(rmsg.msg_flags & MSG_TRUNC, 0);
		EXPECT_NE(rmsg.msg_flags & MSG_CTRUNC, 0);

		close(sv[0]);
		close(sv[1]);
	}
}

TEST_HARNESS_MAIN
