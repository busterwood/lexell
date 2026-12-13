#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static int run_cmd_capture(
    const char *tag,
    char *const argv[],
    char *out_buf,
    size_t out_cap
) {
    int pfd[2];
    if (pipe(pfd) != 0) {
        fprintf(stderr, "[phase17] pipe failed for %s\n", tag);
        return -1;
    }

    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "[phase17] fork failed for %s\n", tag);
        close(pfd[0]);
        close(pfd[1]);
        return -1;
    }
    if (pid == 0) {
        close(pfd[0]);
        if (dup2(pfd[1], STDOUT_FILENO) < 0) {
            _exit(126);
        }
        close(pfd[1]);
        char *const envp[] = {
            "PATH=/bin:/usr/bin",
            "HOME=/tmp",
            "LD_LIBRARY_PATH=/lib:/usr/lib",
            NULL
        };
        execve(argv[0], argv, envp);
        fprintf(stderr, "[phase17] execve(%s) failed errno=%d\n", argv[0], errno);
        _exit(127);
    }

    close(pfd[1]);
    size_t total = 0;
    while (total + 1 < out_cap) {
        ssize_t n = read(pfd[0], out_buf + total, out_cap - 1 - total);
        if (n < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (n == 0) break;
        total += (size_t)n;
    }
    out_buf[total] = '\0';
    close(pfd[0]);

    int status = 0;
    if (waitpid(pid, &status, 0) != pid) {
        fprintf(stderr, "[phase17] waitpid failed for %s\n", tag);
        return -1;
    }
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        fprintf(stderr, "[phase17] %s exited abnormally (status=0x%x) out=%s\n", tag, status, out_buf);
        return -1;
    }
    return (int)total;
}

static int test_cow_fork(void) {
    const size_t n_pages = 1024;
    const size_t map_len = n_pages * 4096;
    uint8_t *buf = mmap(NULL, map_len, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (buf == MAP_FAILED) {
        fprintf(stderr, "[phase17] mmap 4 MiB failed\n");
        return -1;
    }

    for (size_t p = 0; p < n_pages; p++) {
        uint32_t *w = (uint32_t *)(buf + p * 4096);
        w[0]    = (uint32_t)(0xA5000000u ^ (uint32_t)p);
        w[1023] = (uint32_t)(0x5A000000u ^ (uint32_t)(p * 17u));
    }

    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "[phase17] COW fork failed\n");
        munmap(buf, map_len);
        return -1;
    }

    if (pid == 0) {
        for (size_t p = 0; p < n_pages; p++) {
            uint32_t *w = (uint32_t *)(buf + p * 4096);
            if (w[0] != (uint32_t)(0xA5000000u ^ (uint32_t)p) ||
                w[1023] != (uint32_t)(0x5A000000u ^ (uint32_t)(p * 17u))) {
                _exit(10);
            }
        }
        /* Mutate ONLY pages 0 and 1023 to trigger COW copy on just 2 pages */
        uint32_t *p0 = (uint32_t *)(buf + 0 * 4096);
        uint32_t *p1 = (uint32_t *)(buf + 1023 * 4096);
        p0[0]    = 0xCAFE0000u;
        p0[1023] = 0xCAFE0001u;
        p1[0]    = 0xBEEF0000u;
        p1[1023] = 0xBEEF0001u;

        if (p0[0] != 0xCAFE0000u || p0[1023] != 0xCAFE0001u ||
            p1[0] != 0xBEEF0000u || p1[1023] != 0xBEEF0001u) {
            _exit(11);
        }
        /* Neighbor pages must remain untouched */
        uint32_t *p_mid = (uint32_t *)(buf + 512 * 4096);
        if (p_mid[0] != (0xA5000000u ^ 512u)) {
            _exit(12);
        }
        _exit(0);
    }

    int status = 0;
    if (waitpid(pid, &status, 0) != pid || !WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        fprintf(stderr, "[phase17] COW child failed status=0x%x\n", status);
        munmap(buf, map_len);
        return -1;
    }

    /* Verify parent's pages 0 and 1023 still hold original values (100% COW isolation) */
    for (size_t p = 0; p < n_pages; p++) {
        uint32_t *w = (uint32_t *)(buf + p * 4096);
        if (w[0] != (uint32_t)(0xA5000000u ^ (uint32_t)p) ||
            w[1023] != (uint32_t)(0x5A000000u ^ (uint32_t)(p * 17u))) {
            fprintf(stderr, "[phase17] COW isolation violated on page %zu!\n", p);
            munmap(buf, map_len);
            return -1;
        }
    }

    if (munmap(buf, map_len) != 0) {
        fprintf(stderr, "[phase17] munmap 4 MiB failed\n");
        return -1;
    }
    printf("[phase17 @ core 0] COW fork() 4 MiB isolation PASS\n");
    fflush(stdout);
    return 0;
}

static void fill_ext2_block(uint8_t *blk, uint32_t blk_idx) {
    uint32_t tag = 0x4C584500u + blk_idx;
    uint32_t *w = (uint32_t *)blk;
    for (int i = 0; i < 1024; i++) {
        w[i] = tag ^ (uint32_t)(i * 0x01010101u);
    }
}

static int verify_ext2_block(const uint8_t *blk, uint32_t blk_idx) {
    uint32_t tag = 0x4C584500u + blk_idx;
    const uint32_t *w = (const uint32_t *)blk;
    for (int i = 0; i < 1024; i++) {
        uint32_t exp = tag ^ (uint32_t)(i * 0x01010101u);
        if (w[i] != exp) {
            fprintf(stderr, "[phase17] ext2 block %u word %d mismatch: got=0x%x exp=0x%x\n",
                    blk_idx, i, w[i], exp);
            return -1;
        }
    }
    return 0;
}

static int test_ext2_5mib_multigroup(void) {
    const uint32_t total_blks = 1280; /* 5,242,880 bytes = 5 MiB */
    const size_t total_bytes = (size_t)total_blks * 4096u;
    const char *path = "/mnt/big5m.bin";

    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) {
        fprintf(stderr, "[phase17] open %s for write failed errno=%d\n", path, errno);
        return -1;
    }

    uint8_t blk[4096];
    for (uint32_t b = 0; b < total_blks; b++) {
        fill_ext2_block(blk, b);
        size_t off = 0;
        while (off < sizeof(blk)) {
            ssize_t w = write(fd, blk + off, sizeof(blk) - off);
            if (w <= 0) {
                fprintf(stderr, "[phase17] write failed at blk=%u errno=%d\n", b, errno);
                close(fd);
                return -1;
            }
            off += (size_t)w;
        }
    }
    close(fd);

    fd = open(path, O_RDONLY);
    if (fd < 0) {
        fprintf(stderr, "[phase17] open %s for read failed errno=%d\n", path, errno);
        return -1;
    }
    struct stat st;
    if (fstat(fd, &st) != 0 || (size_t)st.st_size != total_bytes) {
        fprintf(stderr, "[phase17] big5m.bin fstat size=%lld expected=%zu\n",
                (long long)st.st_size, total_bytes);
        close(fd);
        return -1;
    }

    const uint32_t check_blks[] = { 0, 11, 12, 1035, 1036, 1279 };
    for (size_t i = 0; i < sizeof(check_blks) / sizeof(check_blks[0]); i++) {
        uint32_t b = check_blks[i];
        if (lseek(fd, (off_t)b * 4096, SEEK_SET) != (off_t)b * 4096) {
            fprintf(stderr, "[phase17] lseek blk=%u failed\n", b);
            close(fd);
            return -1;
        }
        size_t off = 0;
        while (off < sizeof(blk)) {
            ssize_t r = read(fd, blk + off, sizeof(blk) - off);
            if (r <= 0) {
                fprintf(stderr, "[phase17] read blk=%u failed errno=%d\n", b, errno);
                close(fd);
                return -1;
            }
            off += (size_t)r;
        }
        if (verify_ext2_block(blk, b) != 0) {
            close(fd);
            return -1;
        }
    }
    close(fd);

    /* Create and cleanly unlink a temporary file on multi-group ext2 */
    int tfd = open("/mnt/tmp_unlink.dat", O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (tfd < 0) {
        fprintf(stderr, "[phase17] create tmp_unlink.dat failed\n");
        return -1;
    }
    const char *tmp_msg = "temp-ext2-multigroup\n";
    if (write(tfd, tmp_msg, strlen(tmp_msg)) != (ssize_t)strlen(tmp_msg)) {
        close(tfd);
        return -1;
    }
    close(tfd);
    if (unlink("/mnt/tmp_unlink.dat") != 0) {
        fprintf(stderr, "[phase17] unlink tmp_unlink.dat failed\n");
        return -1;
    }

    printf("[phase17 @ core 0] ext2 5 MiB double-indirect + multi-group PASS\n");
    fflush(stdout);
    return 0;
}

int main(void) {
    printf("[phase17 @ core 0] starting Gate 22 COW fork + bash + Python 3.14 + 5 MiB ext2...\n");
    fflush(stdout);

    if (test_cow_fork() != 0) {
        return 1;
    }

    char out[1024];
    char *const bash_argv[] = {
        "/usr/bin/bash",
        "-c",
        "sum=0; for i in 1 2 3 4 5; do sum=$((sum + i)); echo \"line_$i\"; done | /bin/wc -l",
        NULL
    };
    int blen = run_cmd_capture("host_bash", bash_argv, out, sizeof(out));
    if (blen < 0) {
        return 2;
    }
    /* Trim trailing whitespace */
    while (blen > 0 && (out[blen - 1] == '\n' || out[blen - 1] == '\r' || out[blen - 1] == ' ')) {
        out[--blen] = '\0';
    }
    if (strcmp(out, "5") != 0) {
        fprintf(stderr, "[phase17] bash pipeline output mismatch: got=%s expected=5\n", out);
        return 2;
    }
    printf("[phase17 @ core 0] host /usr/bin/bash pipeline output=%s PASS\n", out);
    fflush(stdout);

    const char *py_code =
        "import json, math, os; "
        "data={'kernel':'LexellKernel','fib10':55,'sqrt':round(math.sqrt(144))}; "
        "open('/mnt/py_out.json','w').write(json.dumps(data,sort_keys=True)); "
        "loaded=json.loads(open('/mnt/py_out.json').read()); "
        "print('PY314_OK', loaded['kernel'], loaded['fib10'], loaded['sqrt'])";
    char *const py_argv[] = {
        "/usr/bin/python3",
        "-I",
        "-S",
        "-c",
        (char *)py_code,
        NULL
    };
    int plen = run_cmd_capture("host_python3", py_argv, out, sizeof(out));
    if (plen < 0) {
        return 3;
    }
    printf("%s", out);
    if (strstr(out, "PY314_OK LexellKernel 55 12") == NULL) {
        fprintf(stderr, "[phase17] python3 output mismatch: %s\n", out);
        return 3;
    }

    if (test_ext2_5mib_multigroup() != 0) {
        return 4;
    }

    printf("PHASE17_GATE22_PASS\n");
    fflush(stdout);
    return 0;
}
