// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for setsockopt(2), getsockopt(2), sendmmsg(2), and recvmmsg(2).
 */

#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

#include "kselftest_harness.h"

static uint64_t now_ms(void)
{
	struct timespec ts;

	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)(ts.tv_nsec / 1000000L);
}

static int make_udp_loopback_pair(int *srv_out, int *cli_out, int nonblock)
{
	struct sockaddr_in addr;
	socklen_t alen = sizeof(addr);
	int srv, cli;
	int type = SOCK_DGRAM | (nonblock ? SOCK_NONBLOCK : 0);

	srv = socket(AF_INET, type, IPPROTO_UDP);
	if (srv < 0)
		return -1;

	memset(&addr, 0, sizeof(addr));
	addr.sin_family = AF_INET;
	addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	addr.sin_port = htons(0);
	if (bind(srv, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
		close(srv);
		return -1;
	}
	if (getsockname(srv, (struct sockaddr *)&addr, &alen) < 0) {
		close(srv);
		return -1;
	}

	cli = socket(AF_INET, type, IPPROTO_UDP);
	if (cli < 0) {
		close(srv);
		return -1;
	}
	if (connect(cli, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
		close(cli);
		close(srv);
		return -1;
	}

	*srv_out = srv;
	*cli_out = cli;
	return 0;
}

TEST(sockopt_sol_socket_tcp_and_errors)
{
	int tcp_fd, udp_fd, pfd[2], val, errv;
	socklen_t len;
	struct timeval tv_set, tv_get;
	struct sockaddr_in addr;
	socklen_t alen;
	char buf[8];

	tcp_fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
	ASSERT_GE(tcp_fd, 0);
	udp_fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
	ASSERT_GE(udp_fd, 0);

	/* SO_TYPE */
	val = -1;
	len = sizeof(val);
	EXPECT_EQ(getsockopt(tcp_fd, SOL_SOCKET, SO_TYPE, &val, &len), 0);
	EXPECT_EQ(val, SOCK_STREAM);
	val = -1;
	len = sizeof(val);
	EXPECT_EQ(getsockopt(udp_fd, SOL_SOCKET, SO_TYPE, &val, &len), 0);
	EXPECT_EQ(val, SOCK_DGRAM);
	errno = 0;
	EXPECT_EQ(setsockopt(tcp_fd, SOL_SOCKET, SO_TYPE, &val, sizeof(val)), -1);
	EXPECT_EQ(errno, ENOPROTOOPT);

	/* SO_REUSEADDR */
	val = 1;
	EXPECT_EQ(setsockopt(tcp_fd, SOL_SOCKET, SO_REUSEADDR, &val, sizeof(val)), 0);
	val = 0;
	len = sizeof(val);
	EXPECT_EQ(getsockopt(tcp_fd, SOL_SOCKET, SO_REUSEADDR, &val, &len), 0);
	EXPECT_EQ(val, 1);

	/* SO_KEEPALIVE */
	val = 1;
	EXPECT_EQ(setsockopt(tcp_fd, SOL_SOCKET, SO_KEEPALIVE, &val, sizeof(val)), 0);
	val = 0;
	len = sizeof(val);
	EXPECT_EQ(getsockopt(tcp_fd, SOL_SOCKET, SO_KEEPALIVE, &val, &len), 0);
	EXPECT_EQ(val, 1);

	/* SO_RCVBUF / SO_SNDBUF */
	val = 65536;
	EXPECT_EQ(setsockopt(tcp_fd, SOL_SOCKET, SO_RCVBUF, &val, sizeof(val)), 0);
	val = 0;
	len = sizeof(val);
	EXPECT_EQ(getsockopt(tcp_fd, SOL_SOCKET, SO_RCVBUF, &val, &len), 0);
	EXPECT_GT(val, 0);

	val = 65536;
	EXPECT_EQ(setsockopt(tcp_fd, SOL_SOCKET, SO_SNDBUF, &val, sizeof(val)), 0);
	val = 0;
	len = sizeof(val);
	EXPECT_EQ(getsockopt(tcp_fd, SOL_SOCKET, SO_SNDBUF, &val, &len), 0);
	EXPECT_GT(val, 0);

	/* TCP_NODELAY */
	val = 1;
	EXPECT_EQ(setsockopt(tcp_fd, IPPROTO_TCP, TCP_NODELAY, &val, sizeof(val)), 0);
	val = 0;
	len = sizeof(val);
	EXPECT_EQ(getsockopt(tcp_fd, IPPROTO_TCP, TCP_NODELAY, &val, &len), 0);
	EXPECT_EQ(val, 1);

	/* SO_RCVTIMEO / SO_SNDTIMEO */
	tv_set.tv_sec = 0;
	tv_set.tv_usec = 50000;
	EXPECT_EQ(setsockopt(udp_fd, SOL_SOCKET, SO_RCVTIMEO, &tv_set, sizeof(tv_set)), 0);
	memset(&tv_get, 0, sizeof(tv_get));
	len = sizeof(tv_get);
	EXPECT_EQ(getsockopt(udp_fd, SOL_SOCKET, SO_RCVTIMEO, &tv_get, &len), 0);
	EXPECT_EQ(tv_get.tv_sec, 0);
	EXPECT_GE(tv_get.tv_usec, 40000);

	EXPECT_EQ(setsockopt(udp_fd, SOL_SOCKET, SO_SNDTIMEO, &tv_set, sizeof(tv_set)), 0);
	memset(&tv_get, 0, sizeof(tv_get));
	len = sizeof(tv_get);
	EXPECT_EQ(getsockopt(udp_fd, SOL_SOCKET, SO_SNDTIMEO, &tv_get, &len), 0);
	EXPECT_EQ(tv_get.tv_sec, 0);
	EXPECT_GE(tv_get.tv_usec, 40000);

	/* Verify SO_RCVTIMEO actually times out on empty bound UDP socket */
	memset(&addr, 0, sizeof(addr));
	addr.sin_family = AF_INET;
	addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	ASSERT_EQ(bind(udp_fd, (struct sockaddr *)&addr, sizeof(addr)), 0);
	uint64_t t0 = now_ms();
	errno = 0;
	EXPECT_EQ(recvfrom(udp_fd, buf, sizeof(buf), 0, NULL, NULL), -1);
	EXPECT_TRUE(errno == EAGAIN || errno == EWOULDBLOCK);
	EXPECT_GE(now_ms() - t0, 30ULL);

	/* SO_ERROR on clean socket == 0; after ECONNREFUSED on nonblocking TCP == ECONNREFUSED then 0 */
	errv = -1;
	len = sizeof(errv);
	EXPECT_EQ(getsockopt(tcp_fd, SOL_SOCKET, SO_ERROR, &errv, &len), 0);
	EXPECT_EQ(errv, 0);

	int probe = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
	ASSERT_GE(probe, 0);
	alen = sizeof(addr);
	ASSERT_EQ(bind(probe, (struct sockaddr *)&addr, sizeof(addr)), 0);
	ASSERT_EQ(getsockname(probe, (struct sockaddr *)&addr, &alen), 0);
	close(probe);

	int nb = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, IPPROTO_TCP);
	ASSERT_GE(nb, 0);
	if (connect(nb, (struct sockaddr *)&addr, sizeof(addr)) == -1 && errno == EINPROGRESS) {
		struct timespec ts = { 0, 20000000L };
		nanosleep(&ts, NULL);
		errv = 0;
		len = sizeof(errv);
		EXPECT_EQ(getsockopt(nb, SOL_SOCKET, SO_ERROR, &errv, &len), 0);
		EXPECT_EQ(errv, ECONNREFUSED);
		errv = -1;
		len = sizeof(errv);
		EXPECT_EQ(getsockopt(nb, SOL_SOCKET, SO_ERROR, &errv, &len), 0);
		EXPECT_EQ(errv, 0);
	}
	close(nb);

	/* Invalid level / optname / optlen / EBADF / ENOTSOCK */
	errno = 0;
	EXPECT_EQ(setsockopt(tcp_fd, 9999, SO_REUSEADDR, &val, sizeof(val)), -1);
	EXPECT_TRUE(errno == ENOPROTOOPT || errno == EOPNOTSUPP);

	errno = 0;
	EXPECT_EQ(getsockopt(tcp_fd, 9999, SO_REUSEADDR, &val, &len), -1);
	EXPECT_TRUE(errno == ENOPROTOOPT || errno == EOPNOTSUPP);

	errno = 0;
	EXPECT_EQ(setsockopt(tcp_fd, SOL_SOCKET, 99999, &val, sizeof(val)), -1);
	EXPECT_EQ(errno, ENOPROTOOPT);

	errno = 0;
	EXPECT_EQ(getsockopt(tcp_fd, SOL_SOCKET, 99999, &val, &len), -1);
	EXPECT_EQ(errno, ENOPROTOOPT);

	errno = 0;
	EXPECT_EQ(setsockopt(tcp_fd, SOL_SOCKET, SO_REUSEADDR, &val, 1), -1);
	EXPECT_EQ(errno, EINVAL);

	ASSERT_EQ(pipe(pfd), 0);
	errno = 0;
	EXPECT_EQ(getsockopt(pfd[0], SOL_SOCKET, SO_TYPE, &val, &len), -1);
	EXPECT_EQ(errno, ENOTSOCK);
	errno = 0;
	EXPECT_EQ(setsockopt(-1, SOL_SOCKET, SO_REUSEADDR, &val, sizeof(val)), -1);
	EXPECT_EQ(errno, EBADF);
	close(pfd[0]);
	close(pfd[1]);

	close(udp_fd);
	close(tcp_fd);
}

TEST(sendmmsg_and_recvmmsg_batch_and_partial)
{
	int srv, cli;
	struct mmsghdr smsg[3], rmsg[4];
	struct iovec siov[3], riov[4];
	char sdata[3][8] = { "m0", "m11", "m222" };
	char rdata[4][16];
	int i;

	ASSERT_EQ(make_udp_loopback_pair(&srv, &cli, 1), 0);

	/* vlen == 0 -> 0 */
	EXPECT_EQ(sendmmsg(cli, NULL, 0, 0), 0);
	EXPECT_EQ(recvmmsg(srv, NULL, 0, 0, NULL), 0);

	/* Batch send 3 datagrams */
	memset(smsg, 0, sizeof(smsg));
	for (i = 0; i < 3; i++) {
		siov[i].iov_base = sdata[i];
		siov[i].iov_len = strlen(sdata[i]);
		smsg[i].msg_hdr.msg_iov = &siov[i];
		smsg[i].msg_hdr.msg_iovlen = 1;
	}
	ASSERT_EQ(sendmmsg(cli, smsg, 3, 0), 3);
	EXPECT_EQ(smsg[0].msg_len, 2u);
	EXPECT_EQ(smsg[1].msg_len, 3u);
	EXPECT_EQ(smsg[2].msg_len, 4u);

	/* Request 4 messages on nonblocking socket -> returns 3 (stops at EAGAIN) */
	memset(rmsg, 0, sizeof(rmsg));
	memset(rdata, 0, sizeof(rdata));
	for (i = 0; i < 4; i++) {
		riov[i].iov_base = rdata[i];
		riov[i].iov_len = sizeof(rdata[i]);
		rmsg[i].msg_hdr.msg_iov = &riov[i];
		rmsg[i].msg_hdr.msg_iovlen = 1;
	}
	int got = recvmmsg(srv, rmsg, 4, MSG_DONTWAIT, NULL);
	EXPECT_EQ(got, 3);
	if (got >= 1) {
		EXPECT_EQ(rmsg[0].msg_len, 2u);
		EXPECT_STREQ(rdata[0], "m0");
	}
	if (got >= 3) {
		EXPECT_EQ(rmsg[1].msg_len, 3u);
		EXPECT_EQ(rmsg[2].msg_len, 4u);
		EXPECT_STREQ(rdata[1], "m11");
		EXPECT_STREQ(rdata[2], "m222");
	}

	/* Empty queue -> -1 EAGAIN */
	errno = 0;
	EXPECT_EQ(recvmmsg(srv, rmsg, 2, MSG_DONTWAIT, NULL), -1);
	EXPECT_EQ(errno, EAGAIN);

	close(cli);
	close(srv);
}

TEST(recvmmsg_timeout_waitforone_and_errors)
{
	int srv, cli, pfd[2];
	struct mmsghdr rmsg[4], smsg[1];
	struct iovec riov[4], siov[1];
	char rdata[4][16];
	struct timespec ts;
	struct timeval rcvto = { .tv_sec = 0, .tv_usec = 30000 };
	int i;

	ASSERT_EQ(make_udp_loopback_pair(&srv, &cli, 0), 0);
	EXPECT_EQ(setsockopt(srv, SOL_SOCKET, SO_RCVTIMEO, &rcvto, sizeof(rcvto)), 0);

	/* Bounded timeout with SO_RCVTIMEO on empty socket -> EAGAIN */
	memset(rmsg, 0, sizeof(rmsg));
	for (i = 0; i < 4; i++) {
		riov[i].iov_base = rdata[i];
		riov[i].iov_len = sizeof(rdata[i]);
		rmsg[i].msg_hdr.msg_iov = &riov[i];
		rmsg[i].msg_hdr.msg_iovlen = 1;
	}
	ts.tv_sec = 0;
	ts.tv_nsec = 40000000L;
	uint64_t t0 = now_ms();
	errno = 0;
	EXPECT_EQ(recvmmsg(srv, rmsg, 2, 0, &ts), -1);
	EXPECT_TRUE(errno == EAGAIN || errno == ETIMEDOUT);
	EXPECT_GE(now_ms() - t0, 20ULL);

	/* Partial count after 1 message + SO_RCVTIMEO/timeout expiry -> returns 1 */
	memset(smsg, 0, sizeof(smsg));
	siov[0].iov_base = "part";
	siov[0].iov_len = 4;
	smsg[0].msg_hdr.msg_iov = &siov[0];
	smsg[0].msg_hdr.msg_iovlen = 1;
	ASSERT_EQ(sendmmsg(cli, smsg, 1, 0), 1);

	memset(rdata, 0, sizeof(rdata));
	ts.tv_sec = 0;
	ts.tv_nsec = 40000000L;
	EXPECT_EQ(recvmmsg(srv, rmsg, 2, 0, &ts), 1);
	EXPECT_EQ(rmsg[0].msg_len, 4u);
	EXPECT_STREQ(rdata[0], "part");

	/* MSG_WAITFORONE: receives 1 and returns immediately without waiting */
	siov[0].iov_base = "one";
	siov[0].iov_len = 3;
	ASSERT_EQ(sendmmsg(cli, smsg, 1, 0), 1);

	memset(rdata, 0, sizeof(rdata));
	ts.tv_sec = 2;
	ts.tv_nsec = 0;
	t0 = now_ms();
	EXPECT_EQ(recvmmsg(srv, rmsg, 4, MSG_WAITFORONE, &ts), 1);
	EXPECT_LT(now_ms() - t0, 500ULL);
	EXPECT_EQ(rmsg[0].msg_len, 3u);
	EXPECT_STREQ(rdata[0], "one");

	/* Invalid timeout -> EINVAL */
	ts.tv_sec = -1;
	ts.tv_nsec = 0;
	errno = 0;
	EXPECT_EQ(recvmmsg(srv, rmsg, 1, MSG_DONTWAIT, &ts), -1);
	EXPECT_EQ(errno, EINVAL);

	ts.tv_sec = 0;
	ts.tv_nsec = 1000000000L;
	errno = 0;
	EXPECT_EQ(recvmmsg(srv, rmsg, 1, MSG_DONTWAIT, &ts), -1);
	EXPECT_EQ(errno, EINVAL);

	/* Bad timeout pointer -> EFAULT */
	errno = 0;
	EXPECT_EQ((int)syscall(SYS_recvmmsg, srv, rmsg, 1, MSG_DONTWAIT, (void *)0x1), -1);
	EXPECT_EQ(errno, EFAULT);

	/* EBADF / ENOTSOCK */
	ASSERT_EQ(pipe(pfd), 0);
	errno = 0;
	EXPECT_EQ(sendmmsg(-1, smsg, 1, 0), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(sendmmsg(pfd[1], smsg, 1, 0), -1);
	EXPECT_EQ(errno, ENOTSOCK);
	errno = 0;
	EXPECT_EQ(recvmmsg(-1, rmsg, 1, 0, NULL), -1);
	EXPECT_EQ(errno, EBADF);
	errno = 0;
	EXPECT_EQ(recvmmsg(pfd[0], rmsg, 1, 0, NULL), -1);
	EXPECT_EQ(errno, ENOTSOCK);
	close(pfd[0]);
	close(pfd[1]);

	close(cli);
	close(srv);
}

TEST_HARNESS_MAIN
