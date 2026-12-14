/* userspace/gate40_launcher.c -- Gate 40: Real httpd.lxl + lexdb.lxl on Ring-3 ext4 */
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static char *const HTTPD_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/lib:/usr/lib",
    "LXL_URING=0",
    "LXL_HELPERS=0",
    NULL
};

static char *const LEXDB_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/lib:/usr/lib",
    "LXL_URING=0",
    "LXL_LEXRING=1",
    "LXL_HELPERS=0",
    "LEXDB_CACHE_MB=16",
    "LEXDB_SEG_KB=512",
    "LEXDB_CKPT_KB=256",
    "LEXDB_AUTOANALYZE=off",
    "LEXDB_MV_FOLD=off",
    NULL
};

static char *const LEXDB_RAW_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/lib:/usr/lib",
    "LXL_URING=0",
    "LXL_LEXRING=1",
    "LEXDB_LEXRING_RAW=1",
    "LEXDB_RAW_LBA=32768",
    "LXL_HELPERS=0",
    "LEXDB_CACHE_MB=16",
    "LEXDB_SEG_KB=512",
    "LEXDB_CKPT_KB=256",
    "LEXDB_AUTOANALYZE=off",
    "LEXDB_MV_FOLD=off",
    NULL
};

static int write_file_exact(const char *path, const char *data, size_t len) {
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) {
        fprintf(stderr, "[gate40] open(%s) failed errno=%d\n", path, errno);
        return -1;
    }
    size_t off = 0;
    while (off < len) {
        ssize_t w = write(fd, data + off, len - off);
        if (w <= 0) {
            if (w < 0 && errno == EINTR) continue;
            close(fd);
            return -1;
        }
        off += (size_t)w;
    }
    if (fsync(fd) != 0) {
        fprintf(stderr, "[gate40] fsync(%s) failed errno=%d\n", path, errno);
        close(fd);
        return -1;
    }
    close(fd);
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    struct stat st;
    int mounted = 0;
    for (int i = 0; i < 400; i++) {
        if (stat("/mnt/lost+found", &st) == 0) {
            mounted = 1;
            break;
        }
        usleep(10000);
    }
    if (!mounted) {
        fprintf(stderr, "[gate40] timeout waiting for /mnt/lost+found\n");
        return 1;
    }

    if (mkdir("/mnt/www", 0755) != 0 && errno != EEXIST) {
        fprintf(stderr, "[gate40] mkdir /mnt/www failed errno=%d\n", errno);
        return 2;
    }
    if (mkdir("/mnt/db", 0755) != 0 && errno != EEXIST) {
        fprintf(stderr, "[gate40] mkdir /mnt/db failed errno=%d\n", errno);
        return 2;
    }
    if (mkdir("/mnt/db_raw", 0755) != 0 && errno != EEXIST) {
        fprintf(stderr, "[gate40] mkdir /mnt/db_raw failed errno=%d\n", errno);
        return 2;
    }

    const char *hello_body = "LexellKernel Ring-3 ext4 + httpd.lxl Gate 40 OK!\n";
    if (write_file_exact("/mnt/www/hello.txt", hello_body, strlen(hello_body)) != 0) {
        return 3;
    }

    printf("[gate40 @ core 0] launching /bin/httpd --root /mnt/www 10.0.2.15:8080\n");
    pid_t httpd_pid = fork();
    if (httpd_pid < 0) {
        fprintf(stderr, "[gate40] fork httpd failed errno=%d\n", errno);
        return 4;
    }
    if (httpd_pid == 0) {
        char *const argv[] = { "/bin/httpd", "--root", "/mnt/www", "10.0.2.15:8080", NULL };
        execve("/bin/httpd", argv, HTTPD_ENVP);
        fprintf(stderr, "[gate40] execve /bin/httpd failed errno=%d\n", errno);
        _exit(127);
    }

    int wst = 0;
    if (waitpid(httpd_pid, &wst, 0) != httpd_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate40] httpd exited abnormally: 0x%x\n", wst);
        return 5;
    }
    printf("[gate40 @ core 0] PART_A_HTTPD_PASS\n");

    int stop_srv = socket(AF_INET, SOCK_STREAM, 0);
    if (stop_srv < 0) {
        fprintf(stderr, "[gate40] socket(8081) failed errno=%d\n", errno);
        return 6;
    }
    int one = 1;
    setsockopt(stop_srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in sa;
    memset(&sa, 0, sizeof(sa));
    sa.sin_family = AF_INET;
    sa.sin_port = htons(8081);
    sa.sin_addr.s_addr = htonl(INADDR_ANY);
    if (bind(stop_srv, (struct sockaddr *)&sa, sizeof(sa)) != 0 || listen(stop_srv, 2) != 0) {
        fprintf(stderr, "[gate40] bind/listen(8081) failed errno=%d\n", errno);
        close(stop_srv);
        return 6;
    }

    printf("[gate40 @ core 0] launching LXL_LEXRING=1 /bin/lexdb /mnt/db 10.0.2.15:5433\n");
    pid_t db_pid = fork();
    if (db_pid < 0) {
        fprintf(stderr, "[gate40] fork lexdb failed errno=%d\n", errno);
        close(stop_srv);
        return 7;
    }
    if (db_pid == 0) {
        char *const argv[] = { "/bin/lexdb", "/mnt/db", "10.0.2.15:5433", NULL };
        execve("/bin/lexdb", argv, LEXDB_ENVP);
        fprintf(stderr, "[gate40] execve /bin/lexdb failed errno=%d\n", errno);
        _exit(127);
    }

    int cli = accept(stop_srv, NULL, NULL);
    if (kill(db_pid, SIGTERM) != 0) {
        fprintf(stderr, "[gate40] kill(lexdb, SIGTERM) failed errno=%d\n", errno);
        return 8;
    }
    if (waitpid(db_pid, &wst, 0) != db_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate40] lexdb exited abnormally: 0x%x\n", wst);
        return 9;
    }
    if (cli >= 0) {
        const char *ack = "STOP_OK\n";
        (void)write(cli, ack, strlen(ack));
        close(cli);
    }
    printf("[gate40 @ core 0] PART_B_LEXDB_PASS\n");

    printf("[gate40 @ core 0] launching RAW LXL_LEXRING=1 /bin/lexdb /mnt/db_raw 10.0.2.15:5433 (LBA=32768)\n");
    pid_t raw_pid1 = fork();
    if (raw_pid1 < 0) {
        close(stop_srv);
        return 10;
    }
    if (raw_pid1 == 0) {
        char *const argv[] = { "/bin/lexdb", "/mnt/db_raw", "10.0.2.15:5433", NULL };
        execve("/bin/lexdb", argv, LEXDB_RAW_ENVP);
        _exit(127);
    }

    int cli2 = accept(stop_srv, NULL, NULL);
    if (kill(raw_pid1, SIGKILL) != 0) {
        fprintf(stderr, "[gate40] kill(raw1, SIGKILL) failed errno=%d\n", errno);
        return 11;
    }
    if (waitpid(raw_pid1, &wst, 0) != raw_pid1) {
        fprintf(stderr, "[gate40] waitpid(raw1) failed\n");
        return 12;
    }
    if (cli2 >= 0) {
        const char *ack = "CRASH_OK\n";
        (void)write(cli2, ack, strlen(ack));
        close(cli2);
    }

    printf("[gate40 @ core 0] restarting RAW LXL_LEXRING=1 /bin/lexdb /mnt/db_raw (WAL replay)\n");
    pid_t raw_pid2 = fork();
    if (raw_pid2 < 0) {
        close(stop_srv);
        return 13;
    }
    if (raw_pid2 == 0) {
        char *const argv[] = { "/bin/lexdb", "/mnt/db_raw", "10.0.2.15:5433", NULL };
        execve("/bin/lexdb", argv, LEXDB_RAW_ENVP);
        _exit(127);
    }

    int cli3 = accept(stop_srv, NULL, NULL);
    close(stop_srv);
    if (kill(raw_pid2, SIGTERM) != 0) {
        fprintf(stderr, "[gate40] kill(raw2, SIGTERM) failed errno=%d\n", errno);
        return 14;
    }
    if (waitpid(raw_pid2, &wst, 0) != raw_pid2 || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate40] raw2 exited abnormally: 0x%x\n", wst);
        return 15;
    }
    if (cli3 >= 0) {
        const char *ack = "STOP2_OK\n";
        (void)write(cli3, ack, strlen(ack));
        close(cli3);
    }

    printf("[gate40 @ core 0] PART_C_LEXRING_RAW_WAL_PASS\n");
    printf("[gate40 @ core 0] ALL GATE 40 CHECKS PASSED!\n");
    return 0;
}
