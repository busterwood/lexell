// SPDX-License-Identifier: GPL-2.0
/*
 * Conformance tests for INET/INET6 TCP & UDP loopback sockets:
 * socket(2), bind(2), listen(2), accept4(2), connect(2), getsockname(2),
 * getpeername(2), shutdown(2), sendto(2), recvfrom(2).
 */

#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

#include "kselftest_harness.h"

TEST(ipv4_tcp_loopback_lifecycle)
{
	struct sockaddr_in addr, bound, peer, cself;
	socklen_t alen, plen, clen;
	int srv, cli, acc, dup_fd;
	char buf[32];
	void (*old_sig)(int);

	old_sig = signal(SIGPIPE, SIG_IGN);

	srv = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, IPPROTO_TCP);
	ASSERT_GE(srv, 0);
	EXPECT_EQ(fcntl(srv, F_GETFD), FD_CLOEXEC);

	memset(&addr, 0, sizeof(addr));
	addr.sin_family = AF_INET;
	addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	addr.sin_port = htons(0);
	ASSERT_EQ(bind(srv, (struct sockaddr *)&addr, sizeof(addr)), 0);

	alen = sizeof(bound);
	memset(&bound, 0, sizeof(bound));
	ASSERT_EQ(getsockname(srv, (struct sockaddr *)&bound, &alen), 0);
	EXPECT_EQ(alen, (socklen_t)sizeof(bound));
	EXPECT_EQ(bound.sin_family, AF_INET);
	EXPECT_EQ(bound.sin_addr.s_addr, htonl(INADDR_LOOPBACK));
	EXPECT_GT(ntohs(bound.sin_port), 0);

	ASSERT_EQ(listen(srv, 4), 0);

	/* Second socket binding same port without SO_REUSEADDR -> EADDRINUSE */
	dup_fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
	ASSERT_GE(dup_fd, 0);
	errno = 0;
	EXPECT_EQ(bind(dup_fd, (struct sockaddr *)&bound, sizeof(bound)), -1);
	EXPECT_EQ(errno, EADDRINUSE);
	close(dup_fd);

	cli = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
	ASSERT_GE(cli, 0);

	/* getpeername before connect -> ENOTCONN */
	plen = sizeof(peer);
	errno = 0;
	EXPECT_EQ(getpeername(cli, (struct sockaddr *)&peer, &plen), -1);
	EXPECT_EQ(errno, ENOTCONN);

	ASSERT_EQ(connect(cli, (struct sockaddr *)&bound, sizeof(bound)), 0);

	plen = sizeof(peer);
	memset(&peer, 0, sizeof(peer));
	acc = accept4(srv, (struct sockaddr *)&peer, &plen,
		      SOCK_CLOEXEC | SOCK_NONBLOCK);
	ASSERT_GE(acc, 0);
	EXPECT_EQ(fcntl(acc, F_GETFD), FD_CLOEXEC);
	EXPECT_NE(fcntl(acc, F_GETFL) & O_NONBLOCK, 0);
	EXPECT_EQ(peer.sin_family, AF_INET);
	EXPECT_EQ(peer.sin_addr.s_addr, htonl(INADDR_LOOPBACK));
	EXPECT_GT(ntohs(peer.sin_port), 0);

	clen = sizeof(cself);
	ASSERT_EQ(getsockname(cli, (struct sockaddr *)&cself, &clen), 0);
	EXPECT_EQ(cself.sin_port, peer.sin_port);

	plen = sizeof(peer);
	memset(&peer, 0, sizeof(peer));
	ASSERT_EQ(getpeername(cli, (struct sockaddr *)&peer, &plen), 0);
	EXPECT_EQ(peer.sin_port, bound.sin_port);
	EXPECT_EQ(peer.sin_addr.s_addr, htonl(INADDR_LOOPBACK));

	/* Second connect on connected TCP socket -> EISCONN */
	errno = 0;
	EXPECT_EQ(connect(cli, (struct sockaddr *)&bound, sizeof(bound)), -1);
	EXPECT_EQ(errno, EISCONN);

	/* Bidirectional sendto/recvfrom */
	ASSERT_EQ(sendto(cli, "ping", 4, 0, NULL, 0), 4);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(recvfrom(acc, buf, sizeof(buf), 0, NULL, NULL), 4);
	EXPECT_STREQ(buf, "ping");

	ASSERT_EQ(sendto(acc, "pong", 4, 0, NULL, 0), 4);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(recvfrom(cli, buf, sizeof(buf), 0, NULL, NULL), 4);
	EXPECT_STREQ(buf, "pong");

	/* shutdown(SHUT_WR) -> peer EOF, local EPIPE */
	ASSERT_EQ(shutdown(cli, SHUT_WR), 0);
	EXPECT_EQ(recvfrom(acc, buf, sizeof(buf), 0, NULL, NULL), 0);
	errno = 0;
	EXPECT_EQ(sendto(cli, "x", 1, 0, NULL, 0), -1);
	EXPECT_EQ(errno, EPIPE);

	close(acc);
	close(cli);
	close(srv);
	signal(SIGPIPE, old_sig);
}

TEST(ipv4_tcp_econnrefused)
{
	struct sockaddr_in addr;
	socklen_t alen = sizeof(addr);
	int probe, cli;

	/* Reserve then close an ephemeral port so connect hits ECONNREFUSED */
	probe = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
	ASSERT_GE(probe, 0);
	memset(&addr, 0, sizeof(addr));
	addr.sin_family = AF_INET;
	addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	addr.sin_port = htons(0);
	ASSERT_EQ(bind(probe, (struct sockaddr *)&addr, sizeof(addr)), 0);
	ASSERT_EQ(getsockname(probe, (struct sockaddr *)&addr, &alen), 0);
	close(probe);

	cli = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
	ASSERT_GE(cli, 0);
	errno = 0;
	EXPECT_EQ(connect(cli, (struct sockaddr *)&addr, sizeof(addr)), -1);
	EXPECT_EQ(errno, ECONNREFUSED);
	close(cli);
}

TEST(ipv4_udp_loopback_sendto_recvfrom_peek_trunc)
{
	struct sockaddr_in srv_addr, bound, src, dup_addr;
	socklen_t alen, slen;
	int srv, cli, dup_fd;
	char buf[32];

	srv = socket(AF_INET, SOCK_DGRAM | SOCK_NONBLOCK, IPPROTO_UDP);
	ASSERT_GE(srv, 0);
	memset(&srv_addr, 0, sizeof(srv_addr));
	srv_addr.sin_family = AF_INET;
	srv_addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	srv_addr.sin_port = htons(0);
	ASSERT_EQ(bind(srv, (struct sockaddr *)&srv_addr, sizeof(srv_addr)), 0);

	alen = sizeof(bound);
	ASSERT_EQ(getsockname(srv, (struct sockaddr *)&bound, &alen), 0);
	EXPECT_GT(ntohs(bound.sin_port), 0);

	/* EADDRINUSE on same UDP port */
	dup_fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
	ASSERT_GE(dup_fd, 0);
	dup_addr = bound;
	errno = 0;
	EXPECT_EQ(bind(dup_fd, (struct sockaddr *)&dup_addr, sizeof(dup_addr)), -1);
	EXPECT_EQ(errno, EADDRINUSE);
	close(dup_fd);

	cli = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
	ASSERT_GE(cli, 0);
	ASSERT_EQ(sendto(cli, "hello-udp", 9, 0,
			 (struct sockaddr *)&bound, sizeof(bound)), 9);

	/* MSG_PEEK leaves datagram in queue and returns src address */
	slen = sizeof(src);
	memset(&src, 0, sizeof(src));
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(recvfrom(srv, buf, 4, MSG_PEEK, (struct sockaddr *)&src, &slen), 4);
	EXPECT_STREQ(buf, "hell");
	EXPECT_EQ(src.sin_family, AF_INET);
	EXPECT_EQ(src.sin_addr.s_addr, htonl(INADDR_LOOPBACK));
	EXPECT_GT(ntohs(src.sin_port), 0);

	/* Consume peeked datagram */
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(recvfrom(srv, buf, sizeof(buf), 0, NULL, NULL), 9);
	EXPECT_STREQ(buf, "hello-udp");

	/* Fresh datagram to test MSG_TRUNC independently */
	ASSERT_EQ(sendto(cli, "trunc-udp", 9, 0,
			 (struct sockaddr *)&bound, sizeof(bound)), 9);

	/* MSG_TRUNC returns real datagram length (9) and consumes it */
	slen = sizeof(src);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(recvfrom(srv, buf, 4, MSG_TRUNC, (struct sockaddr *)&src, &slen), 9);
	EXPECT_EQ(memcmp(buf, "trun", 4), 0);

	errno = 0;
	EXPECT_EQ(recvfrom(srv, buf, sizeof(buf), 0, NULL, NULL), -1);
	EXPECT_EQ(errno, EAGAIN);

	/* Connected UDP socket */
	ASSERT_EQ(connect(cli, (struct sockaddr *)&bound, sizeof(bound)), 0);
	slen = sizeof(src);
	ASSERT_EQ(getpeername(cli, (struct sockaddr *)&src, &slen), 0);
	EXPECT_EQ(src.sin_port, bound.sin_port);

	ASSERT_EQ(sendto(cli, "conn", 4, 0, NULL, 0), 4);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(recvfrom(srv, buf, sizeof(buf), 0, NULL, NULL), 4);
	EXPECT_STREQ(buf, "conn");

	close(cli);
	close(srv);
}

TEST(ipv6_loopback_tcp_udp)
{
	struct sockaddr_in6 addr, bound, peer;
	socklen_t alen, plen;
	int srv, cli, acc;
	char buf[16];

	srv = socket(AF_INET6, SOCK_STREAM, IPPROTO_TCP);
	if (srv < 0 && errno == EAFNOSUPPORT)
		SKIP(return, "AF_INET6 unsupported");
	ASSERT_GE(srv, 0);

	memset(&addr, 0, sizeof(addr));
	addr.sin6_family = AF_INET6;
	addr.sin6_addr = in6addr_loopback;
	addr.sin6_port = htons(0);
	ASSERT_EQ(bind(srv, (struct sockaddr *)&addr, sizeof(addr)), 0);

	alen = sizeof(bound);
	ASSERT_EQ(getsockname(srv, (struct sockaddr *)&bound, &alen), 0);
	EXPECT_EQ(bound.sin6_family, AF_INET6);
	EXPECT_GT(ntohs(bound.sin6_port), 0);
	ASSERT_EQ(listen(srv, 2), 0);

	cli = socket(AF_INET6, SOCK_STREAM, IPPROTO_TCP);
	ASSERT_GE(cli, 0);
	ASSERT_EQ(connect(cli, (struct sockaddr *)&bound, sizeof(bound)), 0);

	plen = sizeof(peer);
	acc = accept4(srv, (struct sockaddr *)&peer, &plen, SOCK_CLOEXEC);
	ASSERT_GE(acc, 0);
	EXPECT_EQ(peer.sin6_family, AF_INET6);

	ASSERT_EQ(sendto(cli, "v6", 2, 0, NULL, 0), 2);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(recvfrom(acc, buf, sizeof(buf), 0, NULL, NULL), 2);
	EXPECT_STREQ(buf, "v6");

	close(acc);
	close(cli);
	close(srv);

	/* IPv6 UDP */
	srv = socket(AF_INET6, SOCK_DGRAM, IPPROTO_UDP);
	ASSERT_GE(srv, 0);
	memset(&addr, 0, sizeof(addr));
	addr.sin6_family = AF_INET6;
	addr.sin6_addr = in6addr_loopback;
	ASSERT_EQ(bind(srv, (struct sockaddr *)&addr, sizeof(addr)), 0);
	alen = sizeof(bound);
	ASSERT_EQ(getsockname(srv, (struct sockaddr *)&bound, &alen), 0);

	cli = socket(AF_INET6, SOCK_DGRAM, IPPROTO_UDP);
	ASSERT_GE(cli, 0);
	ASSERT_EQ(sendto(cli, "u6", 2, 0, (struct sockaddr *)&bound, sizeof(bound)), 2);
	memset(buf, 0, sizeof(buf));
	EXPECT_EQ(recvfrom(srv, buf, sizeof(buf), 0, NULL, NULL), 2);
	EXPECT_STREQ(buf, "u6");

	close(cli);
	close(srv);
}

TEST_HARNESS_MAIN
