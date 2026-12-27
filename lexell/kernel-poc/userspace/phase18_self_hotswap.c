/* userspace/phase18_self_hotswap.c
 * Phase 18 (Gate 23B): In-guest self-compile + assemble + link + live self-hot-swap!
 *   1. Copies /src/kernel/*.lxl -> /tmp/src/kernel/*.lxl, patching
 *      "0.1.0-shared-nothing" -> "0.3.0-self-compiled-in-guest" in sched.lxl.
 *   2. Runs static /bin/lxlc /tmp/src/kernel/boot.lxl -L /src/lib --kernel --emit-obj -o /tmp/kernel_v2.o
 *   3. Runs host /usr/bin/as --64 on trap.S and hotswap_v2.S
 *   4. Runs host /usr/bin/ld with kernel_v2.ld -> /tmp/kernel_v2.elf
 *   5. Calls SYS_LEXELL_KEXEC_CORE(1456, "/tmp/kernel_v2.elf") and verifies uname().release!
 */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define SYS_LEXELL_KEXEC_CORE 1456

static inline int64_t raw_syscall1(uint64_t n, uint64_t a1) {
    int64_t ret;
    __asm__ volatile("syscall" : "=a"(ret) : "a"(n), "D"(a1) : "rcx", "r11", "memory");
    return ret;
}

static uint64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)(ts.tv_nsec / 1000000L);
}

static int run_cmd(const char *tag, char *const argv[], char *const envp[]) {
    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "FAIL: fork(%s) errno=%d\n", tag, errno);
        return -1;
    }
    if (pid == 0) {
        execve(argv[0], argv, envp);
        fprintf(stderr, "FAIL: execve(%s) errno=%d\n", argv[0], errno);
        _exit(127);
    }
    int st = 0;
    if (waitpid(pid, &st, 0) != pid) {
        fprintf(stderr, "FAIL: waitpid(%s) errno=%d\n", tag, errno);
        return -1;
    }
    if (!WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        fprintf(stderr, "FAIL: %s exited with status=0x%x\n", tag, st);
        return -1;
    }
    return 0;
}

static int read_entire_file(const char *path, char **out_buf, size_t *out_len) {
    struct stat st;
    if (stat(path, &st) != 0) {
        return -1;
    }
    size_t sz = (size_t)st.st_size;
    char *buf = malloc(sz + 1);
    if (!buf) {
        return -1;
    }
    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        free(buf);
        return -1;
    }
    size_t got = 0;
    while (got < sz) {
        ssize_t n = read(fd, buf + got, sz - got);
        if (n < 0) {
            if (errno == EINTR) continue;
            close(fd);
            free(buf);
            return -1;
        }
        if (n == 0) break;
        got += (size_t)n;
    }
    close(fd);
    buf[got] = '\0';
    *out_buf = buf;
    *out_len = got;
    return 0;
}

static int write_entire_file(const char *path, const char *buf, size_t len) {
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) {
        return -1;
    }
    size_t off = 0;
    while (off < len) {
        ssize_t n = write(fd, buf + off, len - off);
        if (n <= 0) {
            if (n < 0 && errno == EINTR) continue;
            close(fd);
            return -1;
        }
        off += (size_t)n;
    }
    close(fd);
    return 0;
}

static int prepare_patched_kernel_src(void) {
    if (mkdir("/tmp/src", 0755) != 0 && errno != EEXIST) return -1;
    if (mkdir("/tmp/src/kernel", 0755) != 0 && errno != EEXIST) return -1;

    DIR *d = opendir("/src/kernel");
    if (!d) {
        fprintf(stderr, "FAIL: opendir(/src/kernel) errno=%d\n", errno);
        return -1;
    }

    int patched_sched = 0;
    int copied = 0;
    struct dirent *ent;
    while ((ent = readdir(d)) != NULL) {
        if (strcmp(ent->d_name, ".") == 0 || strcmp(ent->d_name, "..") == 0) {
            continue;
        }
        char src_path[128];
        char dst_path[128];
        snprintf(src_path, sizeof(src_path), "/src/kernel/%s", ent->d_name);
        snprintf(dst_path, sizeof(dst_path), "/tmp/src/kernel/%s", ent->d_name);

        char *data = NULL;
        size_t len = 0;
        if (read_entire_file(src_path, &data, &len) != 0) {
            closedir(d);
            return -1;
        }

        if (strcmp(ent->d_name, "sched.lxl") == 0) {
            const char *v1 = "\"0.1.0-shared-nothing\"";
            const char *v2 = "\"0.3.0-self-compiled-in-guest\"";
            char *pos = strstr(data, v1);
            if (!pos) {
                fprintf(stderr, "FAIL: %s not found in /src/kernel/sched.lxl\n", v1);
                free(data);
                closedir(d);
                return -1;
            }
            size_t v1_len = strlen(v1);
            size_t v2_len = strlen(v2);
            size_t new_len = len - v1_len + v2_len;
            char *patched = malloc(new_len + 1);
            if (!patched) {
                free(data);
                closedir(d);
                return -1;
            }
            size_t prefix = (size_t)(pos - data);
            memcpy(patched, data, prefix);
            memcpy(patched + prefix, v2, v2_len);
            memcpy(patched + prefix + v2_len, pos + v1_len, len - prefix - v1_len);
            patched[new_len] = '\0';
            if (write_entire_file(dst_path, patched, new_len) != 0) {
                free(patched);
                free(data);
                closedir(d);
                return -1;
            }
            free(patched);
            patched_sched = 1;
        } else {
            if (write_entire_file(dst_path, data, len) != 0) {
                free(data);
                closedir(d);
                return -1;
            }
        }
        free(data);
        copied++;
    }
    closedir(d);

    if (!patched_sched || copied == 0) {
        fprintf(stderr, "FAIL: patched_sched=%d copied=%d\n", patched_sched, copied);
        return -1;
    }
    return 0;
}

static void cleanup_tmp_src(void) {
    DIR *d = opendir("/tmp/src/kernel");
    if (d) {
        struct dirent *ent;
        while ((ent = readdir(d)) != NULL) {
            if (strcmp(ent->d_name, ".") == 0 || strcmp(ent->d_name, "..") == 0) {
                continue;
            }
            char path[128];
            snprintf(path, sizeof(path), "/tmp/src/kernel/%s", ent->d_name);
            unlink(path);
        }
        closedir(d);
    }
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    struct utsname u1;
    if (uname(&u1) != 0) {
        fprintf(stderr, "FAIL: initial uname() failed\n");
        return 1;
    }
    if (strcmp(u1.release, "0.1.0-shared-nothing") != 0) {
        fprintf(stderr, "FAIL: unexpected v1 release=%s\n", u1.release);
        return 2;
    }

    if (prepare_patched_kernel_src() != 0) {
        return 3;
    }

    char *const lxlc_env[] = {
        "PATH=/bin:/usr/bin",
        "LXL_LIB=/src/std",
        NULL
    };
    char *const binutils_env[] = {
        "PATH=/usr/bin:/bin",
        "LD_LIBRARY_PATH=/usr/lib:/lib",
        NULL
    };

    uint64_t t0 = now_ms();
    char *const lxlc_argv[] = {
        "/bin/lxlc",
        "/tmp/src/kernel/boot.lxl",
        "-L", "/src/lib",
        "--kernel",
        "--emit-obj",
        "-o", "/tmp/kernel_v2.o",
        NULL
    };
    if (run_cmd("lxlc", lxlc_argv, lxlc_env) != 0) {
        return 4;
    }
    uint64_t t_compile = now_ms() - t0;

    uint64_t t1 = now_ms();
    char *const as_trap_argv[] = {
        "/usr/bin/as", "--64", "-I", "/src/boot", "/src/boot/trap.S", "-o", "/tmp/trap.o", NULL
    };
    if (run_cmd("as_trap", as_trap_argv, binutils_env) != 0) {
        return 5;
    }
    char *const as_hs_argv[] = {
        "/usr/bin/as", "--64", "-I", "/src/boot", "/src/boot/hotswap_v2.S", "-o", "/tmp/hotswap_v2.o", NULL
    };
    if (run_cmd("as_hotswap", as_hs_argv, binutils_env) != 0) {
        return 6;
    }
    uint64_t t_as = now_ms() - t1;

    uint64_t t2 = now_ms();
    char *const ld_argv[] = {
        "/usr/bin/ld",
        "-m", "elf_x86_64",
        "-nostdlib",
        "-static",
        "--no-undefined",
        "-z", "max-page-size=0x1000",
        "-T", "/src/boot/kernel_v2.ld",
        "/tmp/hotswap_v2.o",
        "/tmp/trap.o",
        "/tmp/kernel_v2.o",
        "-o", "/tmp/kernel_v2.elf",
        NULL
    };
    if (run_cmd("ld", ld_argv, binutils_env) != 0) {
        return 7;
    }
    uint64_t t_ld = now_ms() - t2;

    uint64_t t3 = now_ms();
    int64_t kret = raw_syscall1(SYS_LEXELL_KEXEC_CORE, (uint64_t)(uintptr_t)"/tmp/kernel_v2.elf");
    uint64_t t_swap = now_ms() - t3;
    if (kret != 0) {
        fprintf(stderr, "FAIL: SYS_LEXELL_KEXEC_CORE returned %ld\n", (long)kret);
        return 8;
    }

    struct utsname u2;
    if (uname(&u2) != 0) {
        fprintf(stderr, "FAIL: post-swap uname() failed\n");
        return 9;
    }
    if (strcmp(u2.release, "0.3.0-self-compiled-in-guest") != 0) {
        fprintf(stderr, "FAIL: unexpected v2 release=%s\n", u2.release);
        return 10;
    }

    unlink("/tmp/kernel_v2.o");
    unlink("/tmp/trap.o");
    unlink("/tmp/hotswap_v2.o");
    unlink("/tmp/kernel_v2.elf");
    cleanup_tmp_src();

    printf("[phase18_self_hotswap @ core 0] PASS: v1=%s -> v2=%s compile_ms=%llu as_ms=%llu ld_ms=%llu swap_ms=%llu\n",
           u1.release, u2.release,
           (unsigned long long)t_compile, (unsigned long long)t_as,
           (unsigned long long)t_ld, (unsigned long long)t_swap);
    printf("PHASE18_SELF_HOTSWAP_PASS\n");
    return 0;
}
