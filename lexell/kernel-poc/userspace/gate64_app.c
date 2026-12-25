/* userspace/gate64_app.c -- the service of tests/test_lexplex_recovery.py: an HTTP
 * responder that can be told how to end.
 *   GET /            "ok port <port> pid <pid> uid <uid> ver <the file /version> tag <argv[2]>"
 *   GET /exit/<n>    exit with status n
 *   GET /crash       die of SIGSEGV
 *   GET /break       exit with status 1, and again at every start on this port */
#include <arpa/inet.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

int main(int argc, char **argv) {
    int port = argc > 1 ? atoi(argv[1]) : 8080, one = 1;
    char broken[64], ver[16] = "-";
    const char *tag = argc > 2 && argv[2][0] ? argv[2] : "-";
    FILE *v = fopen("/version", "r");
    if (v) {
        if (fscanf(v, "%15s", ver) != 1) ver[0] = 0;
        fclose(v);
    }
    snprintf(broken, sizeof(broken), "/tmp/broken-%d", port);
    if (access(broken, F_OK) == 0) return 1;
    int srv = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons((uint16_t)port) };
    if (srv < 0) return 90;
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    if (bind(srv, (struct sockaddr *)&a, sizeof(a)) || listen(srv, 64)) return 91;
    printf("listening on %d pid %d\n", port, (int)getpid());
    fflush(stdout);
    for (;;) {
        int c = accept(srv, NULL, NULL);
        if (c < 0) continue;
        struct timeval tv = { .tv_sec = 2 };
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        char q[1024], body[128], r[288];
        ssize_t len = read(c, q, sizeof(q) - 1);
        if (len <= 0) { close(c); continue; }
        q[len] = 0;
        int n = snprintf(body, sizeof(body), "ok port %d pid %d uid %d ver %s tag %.20s\n",
                         port, (int)getpid(), (int)getuid(), ver, tag);
        int m = snprintf(r, sizeof(r), "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\n"
                         "Content-Length: %d\r\nConnection: close\r\n\r\n%s", n, body);
        if (write(c, r, (size_t)m) != m) perror("write");
        close(c);
        int status;
        if (sscanf(q, "GET /exit/%d", &status) == 1) return status;
        if (!strncmp(q, "GET /crash", 10)) *(volatile int *)0 = 1;
        if (!strncmp(q, "GET /break", 10)) {
            FILE *f = fopen(broken, "w");
            if (f) fclose(f);
            return 1;
        }
    }
}
