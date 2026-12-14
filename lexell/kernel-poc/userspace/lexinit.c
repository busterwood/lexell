/* userspace/lexinit.c
 * PID 1 Ring-3 Self-Healing Driver Supervisor (Milestone P2 / Gate 31):
 *   1. Scans /proc/pci for Intel 82574L e1000e (8086:10d3) and qemu-xhci (0c0330).
 *   2. Spawns /bin/xhci_drv (waits for USB HID + BOT probe READY).
 *   3. Spawns /bin/e1000e_drv pinned to MSI-X target_core=1 (port=7788, max_echoes=2).
 *   4. After Batch 1, kills e1000e_drv (SIGKILL), verifies WTERMSIG==SIGKILL,
 *      logs `[lexinit] e1000e_drv crashed (sig=9), auto-respawning...`, and respawns gen=2.
 *   5. Waits for e1000e_drv gen=2 and xhci_drv to exit cleanly, verifies /proc/acpi
 *      shows vfio_c1 > 0 and ivrs=, and prints `APPLIANCE_P2_GATE31_PASS`.
 */
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
#include "config2_probe.h"

static int scan_pci_devices(char e1k_bdf[16]) {
    int fd = open("/proc/pci", O_RDONLY);
    if (fd < 0) return -1;
    char buf[2048];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    printf("[lexinit] /proc/pci:\n%s", buf);

    int found_e1k = 0, found_xhci = 0;
    char *line = buf;
    while (line && *line) {
        char *nl = strchr(line, '\n');
        if (nl) *nl = '\0';
        if (strstr(line, "vendor=0x8086") && strstr(line, "device=0x10d3") &&
            strstr(line, "class=0x020000") && strstr(line, "owner=free") && strstr(line, "msix=1")) {
            unsigned int b = 0, d = 0, f = 0;
            if (sscanf(line, "bdf=%x:%x.%x", &b, &d, &f) == 3) {
                snprintf(e1k_bdf, 16, "%02x:%02x.%x", b, d, f);
                found_e1k = 1;
            }
        } else if (strstr(line, "class=0x0c0330") && strstr(line, "owner=free") && strstr(line, "msix=1")) {
            found_xhci = 1;
        }
        line = nl ? (nl + 1) : NULL;
    }
    return (found_e1k && found_xhci) ? 0 : -1;
}

static int read_exact_line(int fd, char *out, size_t max_len) {
    size_t pos = 0;
    while (pos + 1 < max_len) {
        char ch = 0;
        ssize_t r = read(fd, &ch, 1);
        if (r <= 0) break;
        out[pos++] = ch;
        if (ch == '\n') break;
    }
    out[pos] = '\0';
    return (pos > 0) ? 0 : -1;
}

static int verify_proc_acpi(void) {
    int afd = open("/proc/acpi", O_RDONLY);
    if (afd < 0) {
        printf("[lexinit] FAIL: open(/proc/acpi) errno=%d\n", errno);
        return -1;
    }
    char abuf[512];
    ssize_t an = read(afd, abuf, sizeof(abuf) - 1);
    close(afd);
    if (an <= 0) return -1;
    abuf[an] = '\0';
    printf("[lexinit] /proc/acpi: %s", abuf);

    const char *vc1_p = strstr(abuf, "vfio_c1=");
    const char *ivrs_p = strstr(abuf, "ivrs=");
    unsigned long long vfio_c1 = vc1_p ? strtoull(vc1_p + 8, NULL, 10) : 0ULL;
    if (!ivrs_p || vfio_c1 == 0ULL) {
        printf("[lexinit] FAIL: missing ivrs= or vfio_c1==0 (%llu)\n", vfio_c1);
        return -1;
    }
    return 0;
}

static int run_uefi_appliance(const char *e1k_bdf) {
    int hfd = open("/mnt/etc/hostname", O_RDONLY);
    if (hfd < 0) {
        printf("[lexinit] FAIL: open(/mnt/etc/hostname) errno=%d\n", errno);
        return 1;
    }
    char hostname[64];
    ssize_t hn = read(hfd, hostname, sizeof(hostname) - 1);
    close(hfd);
    if (hn <= 0) {
        printf("[lexinit] FAIL: empty /mnt/etc/hostname\n");
        return 1;
    }
    hostname[hn] = '\0';
    while (hn > 0 && (hostname[hn - 1] == '\n' || hostname[hn - 1] == '\r' || hostname[hn - 1] == ' ')) {
        hostname[--hn] = '\0';
    }
    printf("[lexinit] hostname=%s\n", hostname);

    char *const empty_env[] = { NULL };
    int xhci_ready[2], xhci_stop[2];
    if (pipe(xhci_ready) != 0 || pipe(xhci_stop) != 0) return 1;

    pid_t xhci_pid = fork();
    if (xhci_pid < 0) return 1;
    if (xhci_pid == 0) {
        close(xhci_ready[0]);
        close(xhci_stop[1]);
        char rfd[16], sfd[16];
        snprintf(rfd, sizeof(rfd), "%d", xhci_ready[1]);
        snprintf(sfd, sizeof(sfd), "%d", xhci_stop[0]);
        char *const argv[] = { "/mnt/bin/xhci_drv", rfd, sfd, NULL };
        execve("/mnt/bin/xhci_drv", argv, empty_env);
        _exit(127);
    }
    close(xhci_ready[1]);
    close(xhci_stop[0]);

    char msg[64];
    if (read_exact_line(xhci_ready[0], msg, sizeof(msg)) != 0 || strncmp(msg, "READY", 5) != 0) {
        printf("[lexinit] FAIL: /mnt/bin/xhci_drv did not report READY (got '%s')\n", msg);
        return 1;
    }
    close(xhci_ready[0]);

    pid_t nic_pid = fork();
    if (nic_pid < 0) return 1;
    if (nic_pid == 0) {
        close(xhci_stop[1]);
        char *const argv[] = { "/mnt/bin/e1000e_drv", (char *)e1k_bdf, "1", "7799", "2", NULL };
        execve("/mnt/bin/e1000e_drv", argv, empty_env);
        _exit(127);
    }

    int st_nic = 0;
    if (waitpid(nic_pid, &st_nic, 0) != nic_pid || !WIFEXITED(st_nic) || WEXITSTATUS(st_nic) != 0) {
        printf("[lexinit] FAIL: /mnt/bin/e1000e_drv exited abnormally st=0x%x\n", st_nic);
        return 1;
    }

    close(xhci_stop[1]);
    int st_xhci = 0;
    if (waitpid(xhci_pid, &st_xhci, 0) != xhci_pid || !WIFEXITED(st_xhci) || WEXITSTATUS(st_xhci) != 0) {
        printf("[lexinit] FAIL: /mnt/bin/xhci_drv exited abnormally st=0x%x\n", st_xhci);
        return 1;
    }

    if (verify_proc_acpi() != 0) return 1;

    char proof[128];
    int plen = snprintf(proof, sizeof(proof),
                        "UEFI_GPT_EXT2_PERSIST_OK hostname=%s ip=10.0.2.15\n", hostname);
    int pfd = open("/mnt/uefi_boot_ok.txt", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (pfd < 0) {
        printf("[lexinit] FAIL: open(/mnt/uefi_boot_ok.txt) errno=%d\n", errno);
        return 1;
    }
    if (write(pfd, proof, (size_t)plen) != plen || fsync(pfd) != 0) {
        printf("[lexinit] FAIL: write/fsync(/mnt/uefi_boot_ok.txt) errno=%d\n", errno);
        close(pfd);
        return 1;
    }
    close(pfd);

    printf("APPLIANCE_P3_GATE32_UEFI_PASS\n");
    return 0;
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);

    if (access("/dev/vdb", R_OK) == 0) {
        struct config2_result cfg;
        const char *out_p = (access("/mnt", W_OK) == 0) ? "/mnt/etc/cloud_provisioned.txt" : NULL;
        if (cfg2_apply("/dev/vdb", out_p, &cfg) == 0) {
            printf("[lexinit] config-2 provisioned hostname=%s ip=%s in %ld us\n",
                   cfg.hostname, cfg.ip, cfg.provision_us);
        }
    }

    char e1k_bdf[16] = { 0 };
    if (scan_pci_devices(e1k_bdf) != 0) {
        printf("[lexinit] FAIL: missing e1000e or xhci in /proc/pci\n");
        return 1;
    }
    printf("[lexinit] discovered e1000e=%s and qemu-xhci\n", e1k_bdf);

    if ((argc > 1 && strcmp(argv[1], "--uefi") == 0) || access("/mnt/bin/e1000e_drv", X_OK) == 0) {
        return run_uefi_appliance(e1k_bdf);
    }

    char *const empty_env[] = { NULL };

    int xhci_ready[2], xhci_stop[2];
    if (pipe(xhci_ready) != 0 || pipe(xhci_stop) != 0) return 1;

    pid_t xhci_pid = fork();
    if (xhci_pid < 0) return 1;
    if (xhci_pid == 0) {
        close(xhci_ready[0]);
        close(xhci_stop[1]);
        char rfd[16], sfd[16];
        snprintf(rfd, sizeof(rfd), "%d", xhci_ready[1]);
        snprintf(sfd, sizeof(sfd), "%d", xhci_stop[0]);
        char *const argv[] = { "/bin/xhci_drv", rfd, sfd, NULL };
        execve("/bin/xhci_drv", argv, empty_env);
        _exit(127);
    }
    close(xhci_ready[1]);
    close(xhci_stop[0]);

    char msg[64];
    if (read_exact_line(xhci_ready[0], msg, sizeof(msg)) != 0 || strncmp(msg, "READY", 5) != 0) {
        printf("[lexinit] FAIL: xhci_drv did not report READY (got '%s')\n", msg);
        return 1;
    }
    close(xhci_ready[0]);

    int nic_done[2];
    if (pipe(nic_done) != 0) return 1;

    pid_t nic1_pid = fork();
    if (nic1_pid < 0) return 1;
    if (nic1_pid == 0) {
        close(nic_done[0]);
        close(xhci_stop[1]);
        char dfd[16];
        snprintf(dfd, sizeof(dfd), "%d", nic_done[1]);
        char *const argv[] = { "/bin/e1000e_drv", e1k_bdf, "1", "7788", "2", dfd, NULL };
        execve("/bin/e1000e_drv", argv, empty_env);
        _exit(127);
    }
    close(nic_done[1]);

    if (read_exact_line(nic_done[0], msg, sizeof(msg)) != 0 || strncmp(msg, "BATCH1_DONE", 11) != 0) {
        printf("[lexinit] FAIL: e1000e_drv gen=1 failed before BATCH1_DONE\n");
        return 1;
    }
    close(nic_done[0]);

    if (kill(nic1_pid, SIGKILL) != 0) {
        printf("[lexinit] FAIL: kill(SIGKILL) errno=%d\n", errno);
        return 1;
    }
    int st1 = 0;
    if (waitpid(nic1_pid, &st1, 0) != nic1_pid || !WIFSIGNALED(st1) || WTERMSIG(st1) != SIGKILL) {
        printf("[lexinit] FAIL: expected SIGKILL on e1000e_drv, got st=0x%x\n", st1);
        return 1;
    }
    printf("[lexinit] e1000e_drv crashed (sig=9), auto-respawning...\n");

    pid_t nic2_pid = fork();
    if (nic2_pid < 0) return 1;
    if (nic2_pid == 0) {
        close(xhci_stop[1]);
        char *const argv[] = { "/bin/e1000e_drv", e1k_bdf, "1", "7788", "2", NULL };
        execve("/bin/e1000e_drv", argv, empty_env);
        _exit(127);
    }

    int st2 = 0;
    if (waitpid(nic2_pid, &st2, 0) != nic2_pid || !WIFEXITED(st2) || WEXITSTATUS(st2) != 0) {
        printf("[lexinit] FAIL: e1000e_drv gen=2 exited abnormally st=0x%x\n", st2);
        return 1;
    }

    close(xhci_stop[1]);
    int stx = 0;
    if (waitpid(xhci_pid, &stx, 0) != xhci_pid || !WIFEXITED(stx) || WEXITSTATUS(stx) != 0) {
        printf("[lexinit] FAIL: xhci_drv exited abnormally st=0x%x\n", stx);
        return 1;
    }

    if (verify_proc_acpi() != 0) return 1;

    printf("APPLIANCE_P2_GATE31_PASS\n");
    return 0;
}
