/* userspace/u_cat.c
 * Minimal POSIX /bin/cat compiled with:
 *   musl-gcc -static -O2 userspace/u_cat.c -o cat
 */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static int write_all(int fd, const unsigned char *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t w = write(fd, buf + off, len - off);
        if (w < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        off += (size_t)w;
    }
    return 0;
}

static int cat_fd(int fd) {
    unsigned char buf[4096];
    for (;;) {
        ssize_t n = read(fd, buf, sizeof(buf));
        if (n < 0) {
            if (errno == EINTR) continue;
            perror("cat: read");
            return -1;
        }
        if (n == 0) break;
        if (write_all(STDOUT_FILENO, buf, (size_t)n) < 0) {
            perror("cat: write");
            return -1;
        }
    }
    return 0;
}

int main(int argc, char **argv) {
    if (argc <= 1) {
        return (cat_fd(STDIN_FILENO) < 0) ? 1 : 0;
    }

    int rc = 0;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "-") == 0) {
            if (cat_fd(STDIN_FILENO) < 0) rc = 1;
            continue;
        }
        int fd = open(argv[i], O_RDONLY);
        if (fd < 0) {
            perror("cat: open");
            rc = 1;
            continue;
        }
        if (cat_fd(fd) < 0) rc = 1;
        close(fd);
    }
    return rc;
}
