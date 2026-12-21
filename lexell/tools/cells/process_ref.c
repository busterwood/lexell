// process_ref.c: two-process POSIX-pipe reference for the Cells ping-pong, worker
// and 1 MiB ArenaBuf pipeline benchmarks.
//
// Build:
//     gcc -O2 -std=gnu11 -Wall -Wextra -o /tmp/cells_process_ref lexell/tools/cells/process_ref.c
//
// Subcommands (each verifies every checksum/count and exits 1 on a mismatch, 2 on
// bad arguments):
//     process_ref pingpong [roundtrips]        (default 1000000)
//     process_ref worker [messages] [reps]     (defaults 200000 and 1)
//     process_ref pipe [chunks] [chunk_bytes]  (defaults 1024 and 1048576)
//
// pingpong sends one int64_t seq and waits for its echo over two OS pipes, one
// message in flight, with the parent pinned to CPU 4 and the child to CPU 5.
// worker forks one child per rep, writes `messages` fixed 16-byte records on one
// pipe and reads the child's count/checksum summary on another; it does not pin
// internally and is meant to be run under `taskset -c 4,5` beside
// tools/cells/worker.lxl. pipe streams `chunks` buffers of `chunk_bytes` bytes
// (default 1 MiB) from a parent writer on CPU 4 to a child reader on CPU 5,
// which checks sample bytes and signals a done byte on a summary pipe.
#define _GNU_SOURCE

#include <errno.h>
#include <inttypes.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

enum {
    PINGPONG_PARENT_CPU = 4,
    PINGPONG_CHILD_CPU = 5,
    PIPE_PARENT_CPU = 4,
    PIPE_CHILD_CPU = 5,
};

typedef struct {
    int64_t seq;
    int64_t value;
} Msg;

typedef struct {
    int64_t count;
    int64_t checksum;
} Summary;

_Static_assert(sizeof(Msg) == 16, "Msg must be 16 bytes");

static void usage(void) {
    fprintf(stderr,
        "usage: process_ref pingpong [roundtrips]\n"
        "       process_ref worker [messages] [reps]\n"
        "       process_ref pipe [chunks] [chunk_bytes]\n");
}

static void die(const char *what) {
    fprintf(stderr, "process_ref: %s: %s\n", what, strerror(errno));
    exit(1);
}

static void report_read_error(const char *what) {
    if (errno != 0) {
        fprintf(stderr, "process_ref: %s: %s\n", what, strerror(errno));
    } else {
        fprintf(stderr, "process_ref: %s: unexpected EOF\n", what);
    }
}

static int64_t parse_positive(const char *s, const char *name) {
    errno = 0;
    char *end = NULL;
    long long v = strtoll(s, &end, 10);
    if (errno != 0 || s[0] < '0' || s[0] > '9' || end == s || *end != '\0' || v <= 0) {
        fprintf(stderr, "process_ref: invalid %s '%s': expected a positive integer\n", name, s);
        exit(2);
    }
    return (int64_t)v;
}

// Checks that a computed checksum or count fits in int64; exits 2 when the
// user's arguments would overflow.
static int64_t check_i64(__int128 v, const char *what) {
    if (v < 0 || v > INT64_MAX) {
        fprintf(stderr, "process_ref: %s overflows int64\n", what);
        exit(2);
    }
    return (int64_t)v;
}

static int64_t now_ns(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        die("clock_gettime");
    }
    return (int64_t)ts.tv_sec * 1000000000LL + (int64_t)ts.tv_nsec;
}

static void pin_cpu(int cpu, const char *what) {
    cpu_set_t set;
    CPU_ZERO(&set);
    CPU_SET(cpu, &set);
    if (sched_setaffinity(0, sizeof set, &set) != 0) {
        die(what);
    }
}

static void make_pipe(int fds[2], const char *what) {
    if (pipe(fds) != 0) {
        die(what);
    }
}

static pid_t spawn_child(const char *what) {
    pid_t pid = fork();
    if (pid < 0) {
        die(what);
    }
    return pid;
}

// Writes all len bytes, retrying on EINTR and partial writes.
static int write_full(int fd, const void *buf, size_t len) {
    const unsigned char *p = buf;
    while (len > 0) {
        ssize_t n = write(fd, p, len);
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            return -1;
        }
        if (n == 0) {
            errno = EIO;
            return -1;
        }
        p += (size_t)n;
        len -= (size_t)n;
    }
    return 0;
}

// Reads exactly len bytes. Returns 0 on success, 1 on clean EOF before any byte
// when allow_eof is nonzero, and -1 on a syscall error (errno set) or an
// unexpected short EOF (errno cleared).
static int read_full(int fd, void *buf, size_t len, int allow_eof) {
    unsigned char *p = buf;
    size_t got = 0;
    while (got < len) {
        ssize_t n = read(fd, p + got, len - got);
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            return -1;
        }
        if (n == 0) {
            if (got == 0 && allow_eof) {
                return 1;
            }
            errno = 0;
            return -1;
        }
        got += (size_t)n;
    }
    return 0;
}

static void write_all(int fd, const void *buf, size_t len, const char *what) {
    if (write_full(fd, buf, len) != 0) {
        die(what);
    }
}

static void read_all(int fd, void *buf, size_t len, const char *what) {
    if (read_full(fd, buf, len, 0) != 0) {
        if (errno != 0) {
            die(what);
        }
        fprintf(stderr, "process_ref: %s: unexpected EOF\n", what);
        exit(1);
    }
}

static void wait_ok(pid_t pid, const char *what) {
    int status = 0;
    for (;;) {
        pid_t w = waitpid(pid, &status, 0);
        if (w < 0) {
            if (errno == EINTR) {
                continue;
            }
            die(what);
        }
        if (w != pid) {
            errno = ECHILD;
            die(what);
        }
        break;
    }
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        if (WIFSIGNALED(status)) {
            fprintf(stderr, "process_ref: %s: child terminated by signal %d\n",
                what, WTERMSIG(status));
        } else {
            fprintf(stderr, "process_ref: %s: child exited with status %d\n",
                what, WEXITSTATUS(status));
        }
        exit(1);
    }
}

static int cmd_pingpong(int argc, char **argv) {
    int64_t roundtrips = 1000000;
    if (argc > 1) {
        usage();
        return 2;
    }
    if (argc == 1) {
        roundtrips = parse_positive(argv[0], "roundtrips");
    }
    int64_t expected_main = check_i64((__int128)roundtrips * (roundtrips + 1) / 2,
        "pingpong main checksum");
    int64_t expected_worker = check_i64((__int128)roundtrips * (roundtrips - 1) / 2,
        "pingpong worker checksum");

    int to_child[2];
    int from_child[2];
    make_pipe(to_child, "pingpong pipe");
    make_pipe(from_child, "pingpong pipe");
    pid_t child = spawn_child("pingpong fork");
    if (child == 0) {
        close(to_child[1]);
        close(from_child[0]);
        pin_cpu(PINGPONG_CHILD_CPU, "pingpong child sched_setaffinity");
        unsigned char ready = 1;
        write_all(from_child[1], &ready, 1, "pingpong child ready");
        int64_t checksum = 0;
        for (int64_t seq = 0; seq < roundtrips; seq++) {
            int64_t got = 0;
            read_all(to_child[0], &got, sizeof got, "pingpong child read");
            checksum += got;
            int64_t echo = got + 1;
            write_all(from_child[1], &echo, sizeof echo, "pingpong child write");
        }
        write_all(from_child[1], &checksum, sizeof checksum, "pingpong child checksum");
        close(to_child[0]);
        close(from_child[1]);
        _exit(0);
    }

    close(to_child[0]);
    close(from_child[1]);
    pin_cpu(PINGPONG_PARENT_CPU, "pingpong parent sched_setaffinity");

    unsigned char ready = 0;
    if (read_full(from_child[0], &ready, 1, 0) != 0) {
        report_read_error("pingpong parent ready");
        close(to_child[1]);
        close(from_child[0]);
        wait_ok(child, "pingpong waitpid");
        return 1;
    }
    if (ready != 1) {
        fprintf(stderr, "process_ref: pingpong parent ready byte %u, expected 1\n",
            (unsigned)ready);
        close(to_child[1]);
        close(from_child[0]);
        wait_ok(child, "pingpong waitpid");
        return 1;
    }

    int64_t t0 = now_ns();
    int64_t checksum = 0;
    int ok = 1;
    for (int64_t seq = 0; seq < roundtrips; seq++) {
        if (write_full(to_child[1], &seq, sizeof seq) != 0) {
            fprintf(stderr, "process_ref: pingpong parent write: %s\n", strerror(errno));
            ok = 0;
            break;
        }
        int64_t echo = 0;
        if (read_full(from_child[0], &echo, sizeof echo, 0) != 0) {
            report_read_error("pingpong parent read");
            ok = 0;
            break;
        }
        if (echo != seq + 1) {
            fprintf(stderr,
                "process_ref: pingpong seq %" PRId64 ": got %" PRId64 ", expected %" PRId64 "\n",
                seq, echo, seq + 1);
            ok = 0;
            break;
        }
        checksum += echo;
    }
    int64_t elapsed_ns = 0;
    int64_t worker_checksum = 0;
    if (ok) {
        elapsed_ns = now_ns() - t0;
        if (read_full(from_child[0], &worker_checksum, sizeof worker_checksum, 0) != 0) {
            report_read_error("pingpong parent worker checksum");
            ok = 0;
        }
    }
    close(to_child[1]);
    close(from_child[0]);
    wait_ok(child, "pingpong waitpid");
    if (!ok) {
        return 1;
    }
    if (checksum != expected_main || worker_checksum != expected_worker) {
        fprintf(stderr,
            "process_ref: pingpong verification failed: checksum %" PRId64
            " expected %" PRId64 ", worker_checksum %" PRId64 " expected %" PRId64 "\n",
            checksum, expected_main, worker_checksum, expected_worker);
        return 1;
    }

    printf("isolation none\n");
    printf("processes 2\n");
    printf("verified roundtrips %" PRId64 " checksum %" PRId64 " worker_checksum %" PRId64 "\n",
        roundtrips, checksum, worker_checksum);
    printf("elapsed_ns %" PRId64 "\n", elapsed_ns);
    return 0;
}

static int cmd_worker(int argc, char **argv) {
    int64_t messages = 200000;
    int64_t reps = 1;
    if (argc > 2) {
        usage();
        return 2;
    }
    if (argc > 0) {
        messages = parse_positive(argv[0], "messages");
    }
    if (argc > 1) {
        reps = parse_positive(argv[1], "reps");
    }
    // value = seq * 3 + 7, so the checksum is 134 * sum(seq) + 7 * n.
    int64_t expected_rep = check_i64(
        (__int128)134 * messages * (messages - 1) / 2 + (__int128)7 * messages,
        "worker checksum");
    int64_t expected_total_count = check_i64((__int128)messages * reps, "worker total count");
    int64_t expected_total_checksum = check_i64((__int128)expected_rep * reps,
        "worker total checksum");

    int64_t t0 = now_ns();
    int64_t total_count = 0;
    int64_t total_checksum = 0;
    for (int64_t rep = 0; rep < reps; rep++) {
        int input[2];
        int summary[2];
        make_pipe(input, "worker input pipe");
        make_pipe(summary, "worker summary pipe");
        pid_t child = spawn_child("worker fork");
        if (child == 0) {
            close(input[1]);
            close(summary[0]);
            int64_t count = 0;
            int64_t checksum = 0;
            for (;;) {
                Msg m;
                int r = read_full(input[0], &m, sizeof m, 1);
                if (r == 1) {
                    break;
                }
                if (r != 0) {
                    if (errno != 0) {
                        die("worker child read");
                    }
                    fprintf(stderr, "process_ref: worker child read: unexpected EOF\n");
                    _exit(1);
                }
                count += 1;
                checksum += m.seq * 131 + m.value;
            }
            Summary out = {count, checksum};
            write_all(summary[1], &out, sizeof out, "worker child summary");
            close(input[0]);
            close(summary[1]);
            _exit(0);
        }

        close(input[0]);
        close(summary[1]);
        int ok = 1;
        for (int64_t seq = 0; seq < messages; seq++) {
            Msg m = {seq, seq * 3 + 7};
            if (write_full(input[1], &m, sizeof m) != 0) {
                fprintf(stderr, "process_ref: worker rep %" PRId64 " parent write: %s\n",
                    rep, strerror(errno));
                ok = 0;
                break;
            }
        }
        close(input[1]);
        Summary out = {0, 0};
        if (ok && read_full(summary[0], &out, sizeof out, 0) != 0) {
            report_read_error("worker parent summary");
            ok = 0;
        }
        close(summary[0]);
        wait_ok(child, "worker waitpid");
        if (!ok) {
            return 1;
        }
        if (out.count != messages || out.checksum != expected_rep) {
            fprintf(stderr,
                "process_ref: worker rep %" PRId64 " got count %" PRId64
                " checksum %" PRId64 ", expected count %" PRId64 " checksum %" PRId64 "\n",
                rep, out.count, out.checksum, messages, expected_rep);
            return 1;
        }
        total_count += out.count;
        total_checksum += out.checksum;
    }
    int64_t elapsed_ns = now_ns() - t0;
    if (total_count != expected_total_count || total_checksum != expected_total_checksum) {
        fprintf(stderr,
            "process_ref: worker verification failed: count %" PRId64 " expected %" PRId64
            ", checksum %" PRId64 " expected %" PRId64 "\n",
            total_count, expected_total_count, total_checksum, expected_total_checksum);
        return 1;
    }

    printf("isolation none\n");
    printf("processes 2\n");
    printf("verified count %" PRId64 " checksum %" PRId64 "\n", total_count, total_checksum);
    printf("elapsed_ns %" PRId64 "\n", elapsed_ns);
    return 0;
}

static int cmd_pipe(int argc, char **argv) {
    int64_t chunks = 1024;
    int64_t chunk_bytes_i = 1048576;
    if (argc > 2) {
        usage();
        return 2;
    }
    if (argc > 0) {
        chunks = parse_positive(argv[0], "chunks");
    }
    if (argc > 1) {
        chunk_bytes_i = parse_positive(argv[1], "chunk_bytes");
    }
    size_t chunk_bytes = (size_t)chunk_bytes_i;
    if ((int64_t)chunk_bytes != chunk_bytes_i) {
        fprintf(stderr, "process_ref: chunk_bytes %" PRId64 " is too large for this platform\n",
            chunk_bytes_i);
        return 2;
    }
    unsigned char *parent_buf = malloc(chunk_bytes);
    if (parent_buf == NULL) {
        die("pipe malloc");
    }
    memset(parent_buf, 0x5a, chunk_bytes);

    int data[2];
    int summary[2];
    make_pipe(data, "pipe data");
    make_pipe(summary, "pipe summary");
    pid_t child = spawn_child("pipe fork");
    if (child == 0) {
        close(data[1]);
        close(summary[0]);
        unsigned char *buf = malloc(chunk_bytes);
        if (buf == NULL) {
            die("pipe child malloc");
        }
        pin_cpu(PIPE_CHILD_CPU, "pipe child sched_setaffinity");
        unsigned char ready = 1;
        write_all(summary[1], &ready, 1, "pipe child ready");
        int64_t count = 0;
        for (int64_t c = 0; c < chunks; c++) {
            if (read_full(data[0], buf, chunk_bytes, 0) != 0) {
                if (errno != 0) {
                    die("pipe child read");
                }
                fprintf(stderr,
                    "process_ref: pipe child chunk %" PRId64 ": unexpected EOF\n", c);
                _exit(1);
            }
            unsigned char first = buf[0];
            unsigned char middle = buf[chunk_bytes / 2];
            unsigned char last = buf[chunk_bytes - 1];
            if (first != 0x5a || middle != 0x5a || last != 0x5a) {
                fprintf(stderr,
                    "process_ref: pipe child chunk %" PRId64
                    ": sample bytes %02x %02x %02x, expected 5a\n",
                    c, (unsigned)first, (unsigned)middle, (unsigned)last);
                _exit(1);
            }
            count += 1;
        }
        if (count != chunks) {
            fprintf(stderr, "process_ref: pipe child count %" PRId64 " expected %" PRId64 "\n",
                count, chunks);
            _exit(1);
        }
        unsigned char done = 2;
        write_all(summary[1], &done, 1, "pipe child done");
        close(data[0]);
        close(summary[1]);
        free(buf);
        _exit(0);
    }

    close(data[0]);
    close(summary[1]);
    pin_cpu(PIPE_PARENT_CPU, "pipe parent sched_setaffinity");
    unsigned char msg = 0;
    if (read_full(summary[0], &msg, 1, 0) != 0) {
        report_read_error("pipe parent ready");
        close(data[1]);
        close(summary[0]);
        free(parent_buf);
        wait_ok(child, "pipe waitpid");
        return 1;
    }
    if (msg != 1) {
        fprintf(stderr, "process_ref: pipe parent ready byte %u, expected 1\n", (unsigned)msg);
        close(data[1]);
        close(summary[0]);
        free(parent_buf);
        wait_ok(child, "pipe waitpid");
        return 1;
    }

    int64_t t0 = now_ns();
    int ok = 1;
    for (int64_t c = 0; c < chunks; c++) {
        if (write_full(data[1], parent_buf, chunk_bytes) != 0) {
            fprintf(stderr, "process_ref: pipe parent write chunk %" PRId64 ": %s\n",
                c, strerror(errno));
            ok = 0;
            break;
        }
    }
    int64_t elapsed_ns = 0;
    if (ok) {
        msg = 0;
        if (read_full(summary[0], &msg, 1, 0) != 0) {
            report_read_error("pipe parent done");
            ok = 0;
        } else if (msg != 2) {
            fprintf(stderr, "process_ref: pipe parent done byte %u, expected 2\n", (unsigned)msg);
            ok = 0;
        } else {
            elapsed_ns = now_ns() - t0;
        }
    }
    close(data[1]);
    close(summary[0]);
    free(parent_buf);
    wait_ok(child, "pipe waitpid");
    if (!ok) {
        return 1;
    }

    printf("isolation none\n");
    printf("processes 2\n");
    printf("verified chunks %" PRId64 " chunk_bytes %" PRId64 "\n", chunks, chunk_bytes_i);
    printf("elapsed_ns %" PRId64 "\n", elapsed_ns);
    return 0;
}

int main(int argc, char **argv) {
    signal(SIGPIPE, SIG_IGN);
    if (argc < 2) {
        usage();
        return 2;
    }
    const char *cmd = argv[1];
    int sub_argc = argc - 2;
    char **sub_argv = argv + 2;
    if (strcmp(cmd, "pingpong") == 0) {
        return cmd_pingpong(sub_argc, sub_argv);
    }
    if (strcmp(cmd, "worker") == 0) {
        return cmd_worker(sub_argc, sub_argv);
    }
    if (strcmp(cmd, "pipe") == 0) {
        return cmd_pipe(sub_argc, sub_argv);
    }
    usage();
    return 2;
}
