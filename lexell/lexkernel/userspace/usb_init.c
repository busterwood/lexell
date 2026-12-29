/* userspace/usb_init.c
 * Static musl bring-up init for a UEFI USB LexellKernel image.
 *
 * Boot order:
 *   1. start /bin/xhci_drv (mod0's initrd) and wait for its READY line
 *   2. start /bin/lexfsd /dev/sda and wait for /mnt/etc/hostname
 *   3. run /mnt/etc/usb_init.exec (if present), else an interactive shell
 *   4. on exit, stop lexfsd and xhci_drv quietly
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static long mono_ms_now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (long)ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

static void sleep_ms(long ms) {
    struct timespec ts;
    ts.tv_sec = ms / 1000;
    ts.tv_nsec = (ms % 1000) * 1000000L;
    nanosleep(&ts, NULL);
}

static int read_ready_line(int fd, char *out, size_t max_len) {
    int fl = fcntl(fd, F_GETFL, 0);
    if (fl >= 0) (void)fcntl(fd, F_SETFL, fl | O_NONBLOCK);
    size_t pos = 0;
    long deadline = mono_ms_now() + 15000L;
    while (pos + 1 < max_len) {
        char ch = 0;
        ssize_t r = read(fd, &ch, 1);
        if (r > 0) {
            out[pos++] = ch;
            if (ch == '\n') break;
            continue;
        }
        if (r == 0) break;
        if (errno == EAGAIN || errno == EWOULDBLOCK) {
            if (mono_ms_now() >= deadline) break;
            sleep_ms(5);
            continue;
        }
        break;
    }
    out[pos] = '\0';
    return pos > 0 ? 0 : -1;
}

static int read_first_line_file(const char *path, char *out, size_t max_len) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    size_t pos = 0;
    while (pos + 1 < max_len) {
        char ch = 0;
        ssize_t r = read(fd, &ch, 1);
        if (r <= 0) break;
        if (ch == '\n' || ch == '\r') break;
        out[pos++] = ch;
    }
    close(fd);
    out[pos] = '\0';
    return pos > 0 ? 0 : -1;
}

int main(int argc, char **argv) {
    (void)argc;
    (void)argv;
    setvbuf(stdout, NULL, _IONBF, 0);
    setvbuf(stderr, NULL, _IONBF, 0);
    char *const empty_env[] = { NULL };
    printf("[usb_init] starting LexellKernel USB bring-up\n");

    /* 1. xHCI driver: owns the Ring-3 USB host controller + block server. */
    int x_ready[2], x_stop[2];
    if (pipe(x_ready) != 0 || pipe(x_stop) != 0) {
        printf("[usb_init] FAIL: pipe errno=%d\n", errno);
        return 1;
    }
    /* Do not leak the stop-pipe writer across exec into lexfsd/shell children. */
    (void)fcntl(x_stop[1], F_SETFD, FD_CLOEXEC);
    pid_t xhci_pid = fork();
    if (xhci_pid < 0) {
        printf("[usb_init] FAIL: fork xhci_drv errno=%d\n", errno);
        return 1;
    }
    if (xhci_pid == 0) {
        close(x_ready[0]);
        close(x_stop[1]);
        char rfd[16], sfd[16];
        snprintf(rfd, sizeof(rfd), "%d", x_ready[1]);
        snprintf(sfd, sizeof(sfd), "%d", x_stop[0]);
        char *const xargv[] = { "/bin/xhci_drv", rfd, sfd, "--require-boot-id", NULL };
        execve("/bin/xhci_drv", xargv, empty_env);
        printf("[usb_init] FAIL: execve(/bin/xhci_drv) errno=%d\n", errno);
        _exit(127);
    }
    close(x_ready[1]);
    close(x_stop[0]);
    char msg[64];
    if (read_ready_line(x_ready[0], msg, sizeof(msg)) != 0 || strncmp(msg, "READY", 5) != 0) {
        printf("[usb_init] FAIL: xhci_drv did not report READY (got '%s')\n", msg);
        return 1;
    }
    close(x_ready[0]);

    /* 2. lexfsd: mount GPT Partition 2 of the USB stick at /mnt. */
    pid_t fs_pid = fork();
    if (fs_pid < 0) {
        printf("[usb_init] FAIL: fork lexfsd errno=%d\n", errno);
        return 1;
    }
    if (fs_pid == 0) {
        close(x_stop[1]);
        char *const fargv[] = { "/bin/lexfsd", "/dev/sda", NULL };
        execve("/bin/lexfsd", fargv, empty_env);
        printf("[usb_init] FAIL: execve(/bin/lexfsd) errno=%d\n", errno);
        _exit(127);
    }

    int mounted = 0;
    for (int i = 0; i < 500; i++) {
        struct stat st;
        if (stat("/mnt/etc/hostname", &st) == 0) {
            mounted = 1;
            break;
        }
        sleep_ms(10);
    }
    if (!mounted) {
        printf("[usb_init] FAIL: /mnt did not mount from /dev/sda\n");
    } else {
        printf("[usb_init] USB root filesystem mounted at /mnt\n");
    }

    /* 3. Run a configured program or an interactive shell on the inherited TTY. */
    int child_status = 1;
    int have_child_status = 0;
    int launch_failed = 0;
    pid_t run_pid = -1;
    if (mounted) {
        char exec_path[128];
        if (read_first_line_file("/mnt/etc/usb_init.exec", exec_path, sizeof(exec_path)) == 0 &&
            exec_path[0] == '/' && access(exec_path, X_OK) == 0) {
            printf("[usb_init] exec %s\n", exec_path);
            run_pid = fork();
            if (run_pid == 0) {
                close(x_stop[1]);
                char *const cargv[] = { exec_path, NULL };
                char *const cenv[] = { "PATH=/mnt/bin:/bin", "HOME=/home", "TERM=linux", NULL };
                execve(exec_path, cargv, cenv);
                printf("[usb_init] FAIL: execve(%s) errno=%d\n", exec_path, errno);
                _exit(127);
            }
            if (run_pid < 0) launch_failed = 1;
        } else if (access("/mnt/bin/busybox", X_OK) == 0) {
            run_pid = fork();
            if (run_pid == 0) {
                close(x_stop[1]);
                char *const sargv[] = { "busybox", "sh", NULL };
                char *const senv[] = { "PATH=/mnt/bin:/bin", "HOME=/home", "TERM=linux", NULL };
                execve("/mnt/bin/busybox", sargv, senv);
                printf("[usb_init] FAIL: execve(/mnt/bin/busybox) errno=%d\n", errno);
                _exit(127);
            }
            if (run_pid < 0) launch_failed = 1;
        } else if (access("/bin/mini_sh", X_OK) == 0) {
            run_pid = fork();
            if (run_pid == 0) {
                close(x_stop[1]);
                char *const sargv[] = { "/bin/mini_sh", NULL };
                execve("/bin/mini_sh", sargv, empty_env);
                _exit(127);
            }
            if (run_pid < 0) launch_failed = 1;
        } else {
            launch_failed = 1;
        }
    }
    if (run_pid > 0) {
        pid_t wr = waitpid(run_pid, &child_status, 0);
        if (wr == run_pid) have_child_status = 1;
        else launch_failed = 1;
    } else if (mounted && !launch_failed) {
        launch_failed = 1;
    }
    if (mounted && launch_failed) {
        printf("[usb_init] FAIL: no usable foreground program/shell could be launched\n");
    }

    /* 4. Explicit shutdown ordering: stop and reap lexfsd while the block
     * driver is still alive (so its final sync_tx(1) can flush), then close the
     * stop-pipe writer to ask xhci_drv to release controllers, and reap it. */
    int exit_rc = 0;
    if (!mounted) exit_rc = 1;
    if (launch_failed || !have_child_status) {
        exit_rc = 1;
    } else if (!WIFEXITED(child_status)) {
        exit_rc = 1;
    } else if (WEXITSTATUS(child_status) != 0) {
        exit_rc = WEXITSTATUS(child_status);
    }
    if (fs_pid > 0) {
        (void)kill(fs_pid, SIGTERM);
        int st = 0;
        pid_t wr = waitpid(fs_pid, &st, 0);
        if (wr != fs_pid || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
            printf("[usb_init] FAIL: lexfsd exited abnormally st=0x%x\n", st);
            exit_rc = 1;
        }
    }
    close(x_stop[1]);
    if (xhci_pid > 0) {
        int st = 0;
        pid_t wr = waitpid(xhci_pid, &st, 0);
        if (wr != xhci_pid || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
            printf("[usb_init] FAIL: xhci_drv exited abnormally st=0x%x\n", st);
            exit_rc = 1;
        }
    }
    printf("[usb_init] session complete\n");
    return exit_rc;
}
