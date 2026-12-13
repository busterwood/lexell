/* userspace/u_wc.c
 * Minimal POSIX /bin/wc compiled with:
 *   musl-gcc -static -O2 userspace/u_wc.c -o wc
 */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static int is_ws(unsigned char c) {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\v' || c == '\f';
}

static int wc_fd(int fd, unsigned long long *out_lines, unsigned long long *out_words, unsigned long long *out_bytes) {
    unsigned char buf[4096];
    unsigned long long lines = 0;
    unsigned long long words = 0;
    unsigned long long bytes = 0;
    int in_word = 0;

    for (;;) {
        ssize_t n = read(fd, buf, sizeof(buf));
        if (n < 0) {
            if (errno == EINTR) continue;
            perror("wc: read");
            return -1;
        }
        if (n == 0) break;

        bytes += (unsigned long long)n;
        for (ssize_t i = 0; i < n; i++) {
            unsigned char c = buf[i];
            if (c == '\n') {
                lines++;
            }
            if (is_ws(c)) {
                in_word = 0;
            } else if (!in_word) {
                in_word = 1;
                words++;
            }
        }
    }

    *out_lines = lines;
    *out_words = words;
    *out_bytes = bytes;
    return 0;
}

int main(int argc, char **argv) {
    int lines_only = 0;
    const char *path = NULL;

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "-l") == 0) {
            lines_only = 1;
        } else {
            path = argv[i];
        }
    }

    int fd = STDIN_FILENO;
    if (path != NULL && strcmp(path, "-") != 0) {
        fd = open(path, O_RDONLY);
        if (fd < 0) {
            perror("wc: open");
            return 1;
        }
    }

    unsigned long long lines = 0, words = 0, bytes = 0;
    int rc = wc_fd(fd, &lines, &words, &bytes);
    if (fd != STDIN_FILENO) {
        close(fd);
    }
    if (rc < 0) {
        return 1;
    }

    if (lines_only) {
        printf("%llu\n", lines);
    } else {
        printf("%llu %llu %llu\n", lines, words, bytes);
    }
    fflush(stdout);
    return 0;
}
