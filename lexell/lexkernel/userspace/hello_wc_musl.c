/* userspace/hello_wc_musl.c
 * Compile on standard Linux host with:
 *   musl-gcc -static -O2 userspace/hello_wc_musl.c -o build/hello_wc_musl.elf
 *
 * Runs unmodified on Core 0 of LexellKernel, reading bytes streamed across the
 * lock-free cross-core SPSC pipe from Core 1's zero-syscall VirtIO-Blk worker!
 */
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>
#include <sys/utsname.h>

int main(int argc, char **argv) {
    printf("[musl user @ core 0] hello from unmodified static musl-libc ELF64! (argv[0]=%s)\n",
           argc > 0 ? argv[0] : "?");

    struct utsname u;
    if (uname(&u) == 0) {
        printf("[musl user @ core 0] uname: %s %s (%s)\n", u.sysname, u.release, u.machine);
    }
    fflush(stdout);

    unsigned char *buf = malloc(16384);
    if (!buf) {
        printf("[musl user @ core 0] malloc failed!\n");
        return 1;
    }

    struct timespec t0, t1;
    clock_gettime(CLOCK_MONOTONIC, &t0);

    unsigned long long total_bytes = 0;
    unsigned long long total_lines = 0;

    for (;;) {
        ssize_t n = read(0, buf, 16384);
        if (n < 0) {
            printf("[musl user @ core 0] stdin read error (%zd)\n", n);
            free(buf);
            return 2;
        }
        if (n == 0) {
            break; /* Clean POSIX EOF from Core 1 OP_PIPE_EOF! */
        }
        total_bytes += (unsigned long long)n;
        for (ssize_t i = 0; i < n; i++) {
            if (buf[i] == '\n') {
                total_lines++;
            }
        }
    }

    clock_gettime(CLOCK_MONOTONIC, &t1);
    long long elapsed_ms = (long long)(t1.tv_sec - t0.tv_sec) * 1000LL +
                           (long long)(t1.tv_nsec - t0.tv_nsec) / 1000000LL;
    if (elapsed_ms < 0) elapsed_ms = 0;

    printf("[musl user @ core 0] stream complete: %llu bytes, %llu lines counted via zero-lock cross-core pipe in %llu ms!\n",
           total_bytes, total_lines, (unsigned long long)elapsed_ms);
    fflush(stdout);
    free(buf);

    if (total_bytes != 67108864ULL) {
        printf("[musl user @ core 0] ERROR: expected 67108864 bytes, got %llu\n", total_bytes);
        return 3;
    }
    return 0;
}
