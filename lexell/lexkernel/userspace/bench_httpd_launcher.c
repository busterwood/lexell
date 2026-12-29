/* userspace/bench_httpd_launcher.c
 * Suite 8B: Launches identical compiled lexell/cmd/httpd.lxl binary on both
 * LexKernel and Linux 7.3.6 serving /www/payload.bin (4 KiB) over 10.0.2.15:8080.
 */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <net/if.h>
#include <net/route.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#ifndef __NR_finit_module
#define __NR_finit_module 313
#endif

static char *const HTTPD_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/lib:/usr/lib",
    "LXL_URING=0",
    "LXL_HELPERS=0",
    NULL
};

static int load_kmod(const char *path) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    long rc = syscall(__NR_finit_module, fd, "", 0);
    int saved = errno;
    close(fd);
    if (rc != 0 && saved != EEXIST) return -1;
    return 0;
}

static int setup_net_eth0(void) {
    int sock = socket(AF_INET, SOCK_DGRAM, 0);
    if (sock < 0) return -1;
    struct ifreq ifr;
    memset(&ifr, 0, sizeof(ifr));
    strncpy(ifr.ifr_name, "eth0", IFNAMSIZ - 1);
    int found = 0;
    for (int i = 0; i < 100; i++) {
        if (ioctl(sock, SIOCGIFFLAGS, &ifr) == 0) { found = 1; break; }
        struct timespec ts = {0, 10000000L};
        nanosleep(&ts, NULL);
    }
    if (!found) { close(sock); return -1; }

    struct sockaddr_in *sin;
    memset(&ifr, 0, sizeof(ifr));
    strncpy(ifr.ifr_name, "eth0", IFNAMSIZ - 1);
    sin = (struct sockaddr_in *)&ifr.ifr_addr;
    sin->sin_family = AF_INET;
    inet_pton(AF_INET, "10.0.2.15", &sin->sin_addr);
    if (ioctl(sock, SIOCSIFADDR, &ifr) != 0) { close(sock); return -1; }

    memset(&ifr, 0, sizeof(ifr));
    strncpy(ifr.ifr_name, "eth0", IFNAMSIZ - 1);
    sin = (struct sockaddr_in *)&ifr.ifr_netmask;
    sin->sin_family = AF_INET;
    inet_pton(AF_INET, "255.255.255.0", &sin->sin_addr);
    if (ioctl(sock, SIOCSIFNETMASK, &ifr) != 0) { close(sock); return -1; }

    memset(&ifr, 0, sizeof(ifr));
    strncpy(ifr.ifr_name, "eth0", IFNAMSIZ - 1);
    if (ioctl(sock, SIOCGIFFLAGS, &ifr) != 0) { close(sock); return -1; }
    ifr.ifr_flags |= IFF_UP | IFF_RUNNING;
    if (ioctl(sock, SIOCSIFFLAGS, &ifr) != 0) { close(sock); return -1; }

    struct rtentry rt;
    memset(&rt, 0, sizeof(rt));
    ((struct sockaddr_in *)&rt.rt_dst)->sin_family = AF_INET;
    ((struct sockaddr_in *)&rt.rt_genmask)->sin_family = AF_INET;
    ((struct sockaddr_in *)&rt.rt_gateway)->sin_family = AF_INET;
    inet_pton(AF_INET, "10.0.2.2", &((struct sockaddr_in *)&rt.rt_gateway)->sin_addr);
    rt.rt_flags = RTF_UP | RTF_GATEWAY;
    rt.rt_dev = "eth0";
    (void)ioctl(sock, SIOCADDRT, &rt);
    close(sock);
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    struct utsname u;
    memset(&u, 0, sizeof(u));
    (void)uname(&u);
    int is_linux = (strcmp(u.sysname, "Linux") == 0);

    if (is_linux) {
        struct rlimit rl = {65536, 65536};
        (void)setrlimit(RLIMIT_NOFILE, &rl);
        mkdir("/proc", 0755);
        mkdir("/sys", 0755);
        mkdir("/dev", 0755);
        mkdir("/tmp", 0777);
        mount("proc", "/proc", "proc", 0, NULL);
        mount("sysfs", "/sys", "sysfs", 0, NULL);
        mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);
        load_kmod("/lib/modules/failover.ko");
        load_kmod("/lib/modules/net_failover.ko");
        load_kmod("/lib/modules/virtio_net.ko");
        if (setup_net_eth0() != 0) {
            fprintf(stderr, "FAIL: setup_net_eth0\n");
            sync();
            reboot(RB_POWER_OFF);
            return 1;
        }
    }

    pid_t pid = fork();
    if (pid < 0) {
        if (is_linux) { sync(); reboot(RB_POWER_OFF); }
        return 2;
    }
    if (pid == 0) {
        char *const argv[] = { "/bin/httpd", "--root", "/www", "10.0.2.15:8080", NULL };
        execve("/bin/httpd", argv, HTTPD_ENVP);
        fprintf(stderr, "FAIL: execve /bin/httpd errno=%d\n", errno);
        _exit(127);
    }

    int st = 0;
    if (waitpid(pid, &st, 0) != pid || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        fprintf(stderr, "FAIL: httpd exit status=0x%x\n", st);
        if (is_linux) { sync(); reboot(RB_POWER_OFF); }
        return 3;
    }

    printf("HTTPD_BENCH_EXIT_OK os=%s\n", is_linux ? "linux" : "lexkernel");
    if (is_linux) {
        fflush(stdout);
        struct timespec end_ts = {0, 20000000L};
        nanosleep(&end_ts, NULL);
        sync();
        reboot(RB_POWER_OFF);
    }
    return 0;
}
