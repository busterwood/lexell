/* userspace/gate47_init.c -- Gate 47: 3-VM LexPlex Init & OpenStack config-2 Bootstrap */
#include "config2_probe.h"
#include <stdlib.h>
#include <sys/wait.h>

static char *const LEXPLEX_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/lib:/usr/lib",
    "LXL_URING=0",
    "LXL_HELPERS=0",
    "LXL_PAR=0",
    NULL
};

static int copy_file_sync(const char *src, const char *dst) {
    int in_fd = open(src, O_RDONLY);
    if (in_fd < 0) return -1;
    int out_fd = open(dst, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (out_fd < 0) {
        close(in_fd);
        return -1;
    }
    char buf[4096];
    ssize_t n;
    while ((n = read(in_fd, buf, sizeof(buf))) > 0) {
        ssize_t off = 0;
        while (off < n) {
            ssize_t w = write(out_fd, buf + off, (size_t)(n - off));
            if (w <= 0) {
                if (w < 0 && errno == EINTR) continue;
                close(in_fd);
                close(out_fd);
                return -1;
            }
            off += w;
        }
    }
    close(in_fd);
    if (fsync(out_fd) != 0) {
        close(out_fd);
        return -1;
    }
    close(out_fd);
    return (n < 0) ? -1 : 0;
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
        fprintf(stderr, "[gate47_init] timeout waiting for /mnt/lost+found\n");
        return 1;
    }

    (void)mkdir("/mnt/etc", 0755);
    (void)mkdir("/mnt/lexplex.db", 0755);

    struct config2_result cfg;
    if (cfg2_apply("/dev/vdb", "/mnt/etc/cloud_provisioned.txt", &cfg) != 0) {
        fprintf(stderr, "[gate47_init] cfg2_apply(/dev/vdb) failed\n");
        return 2;
    }
    printf("[gate47_init] %s provisioned ip=%s netmask=%s gw=%s in %ld us\n",
           cfg.hostname, cfg.ip, cfg.netmask, cfg.gateway, cfg.provision_us);

    if (copy_file_sync("/etc/lexplex.conf", "/mnt/etc/lexplex.conf") != 0) {
        fprintf(stderr, "[gate47_init] failed to copy /etc/lexplex.conf\n");
        return 3;
    }
    int is_gate48 = (stat("/etc/gate48", &st) == 0);
    int is_gate49 = (stat("/etc/gate49", &st) == 0);
    int is_gate50 = (stat("/etc/gate50", &st) == 0);
    int is_gate51 = (stat("/etc/gate51", &st) == 0);
    int is_gate52 = (stat("/etc/gate52", &st) == 0);
    int is_gate56 = (stat("/etc/gate56", &st) == 0);
    int is_gate57 = (stat("/etc/gate57", &st) == 0);
    int is_gate59 = (stat("/etc/gate59", &st) == 0);
    int is_gate61 = (stat("/etc/gate61", &st) == 0);
    int is_gate61_cnsa2 = (stat("/etc/gate61_cnsa2", &st) == 0);
    int is_gate62a = (stat("/etc/gate62a", &st) == 0);
    int is_gate62b = (stat("/etc/gate62b", &st) == 0);
    int is_gate68 = (stat("/etc/gate68", &st) == 0);    /* with gate49, which sets it up */
    if (is_gate59 && stat("/etc/gate59_gc.txt", &st) == 0) {
        (void)copy_file_sync("/etc/gate59_gc.txt", "/mnt/etc/gate59_gc.txt");
    }
    if (is_gate48 && stat("/etc/gate48_manifest.txt", &st) == 0) {
        (void)copy_file_sync("/etc/gate48_manifest.txt", "/mnt/etc/gate48_manifest.txt");
    }
    if (is_gate51 && stat("/etc/gate51_manifests.txt", &st) == 0) {
        (void)copy_file_sync("/etc/gate51_manifests.txt", "/mnt/etc/gate51_manifests.txt");
    }
    if (is_gate52 && stat("/etc/gate52_manifests.txt", &st) == 0) {
        (void)copy_file_sync("/etc/gate52_manifests.txt", "/mnt/etc/gate52_manifests.txt");
    }
    if (is_gate56 && stat("/etc/gate56_joiner.txt", &st) == 0) {
        (void)copy_file_sync("/etc/gate56_joiner.txt", "/mnt/etc/gate56_joiner.txt");
    }
    if (is_gate49) {
        if (stat("/etc/gate49_echo_manifest.txt", &st) == 0) {
            (void)copy_file_sync("/etc/gate49_echo_manifest.txt", "/mnt/etc/gate49_echo_manifest.txt");
        }
        if (stat("/etc/gate49_ledger_manifest.txt", &st) == 0) {
            (void)copy_file_sync("/etc/gate49_ledger_manifest.txt", "/mnt/etc/gate49_ledger_manifest.txt");
        }
    }
    if (stat("/run/secrets/operator_root.pub", &st) == 0 &&
        stat("/run/secrets/node_seed.key", &st) == 0) {
        printf("[gate47_init] %s /run/secrets/operator_root.pub + node_seed.key verified in tmpfs (0 secrets on /mnt)\n",
               cfg.hostname);
    } else if (is_gate50) {
        fprintf(stderr, "[gate47_init] missing /run/secrets/* in tmpfs!\n");
        return 8;
    }

    /* Gate 63: the test's hands on this node, next to lexplex */
    if (stat("/bin/gate_agent", &st) == 0 && fork() == 0) {
        char *const argv[] = { "/bin/gate_agent", NULL };
        execve("/bin/gate_agent", argv, LEXPLEX_ENVP);
        _exit(127);
    }

    pid_t daemon_pid = fork();
    if (daemon_pid < 0) return 4;
    if (daemon_pid == 0) {
        if (is_gate61_cnsa2) {
            char *const argv[] = { "/bin/lexplex", "--conf", "/mnt/etc/lexplex.conf", "--crypto-profile=cnsa2-strict", NULL };
            execve("/bin/lexplex", argv, LEXPLEX_ENVP);
        } else {
            char *const argv[] = { "/bin/lexplex", "--conf", "/mnt/etc/lexplex.conf", NULL };
            execve("/bin/lexplex", argv, LEXPLEX_ENVP);
        }
        fprintf(stderr, "[gate47_init] execve /bin/lexplex failed errno=%d\n", errno);
        _exit(127);
    }

    pid_t probe_pid = -1;
    /* scripts/lexplex-dev: a cluster to work with, no probe */
    int is_dev = (stat("/etc/lexplex-dev", &st) == 0);
    if (!is_dev && strcmp(cfg.hostname, "lexplex-node0") == 0) {
        usleep(150000);
        probe_pid = fork();
        if (probe_pid < 0) return 5;
        if (probe_pid == 0) {
            char *probe_flag = is_gate68 ? "--probe68" : is_gate62b ? "--probe62b" : (is_gate62a ? "--probe62a" : (is_gate61_cnsa2 ? "--probe61-cnsa2" : (is_gate61 ? "--probe61" : (is_gate59 ? "--probe59" : (is_gate57 ? "--probe57" : (is_gate56 ? "--probe56" : (is_gate52 ? "--probe52" : (is_gate51 ? "--probe51" : (is_gate50 ? "--probe50" : (is_gate49 ? "--probe49" : (is_gate48 ? "--probe48" : "--probe")))))))))));
            char *const argv[] = { "/bin/lexplex_probe", probe_flag, "--conf", "/mnt/etc/lexplex.conf", NULL };
            execve("/bin/lexplex_probe", argv, LEXPLEX_ENVP);
            fprintf(stderr, "[gate47_init] execve /bin/lexplex_probe %s failed errno=%d\n", probe_flag, errno);
            _exit(127);
        }
        int pst = 0;
        if (waitpid(probe_pid, &pst, 0) != probe_pid || !WIFEXITED(pst) || WEXITSTATUS(pst) != 0) {
            fprintf(stderr, "[gate47_init] probe failed st=0x%x\n", pst);
            (void)kill(daemon_pid, SIGKILL);
            return 6;
        }
    }

    int dst = 0;
    if (waitpid(daemon_pid, &dst, 0) != daemon_pid || !WIFEXITED(dst) || WEXITSTATUS(dst) != 0) {
        fprintf(stderr, "[gate47_init] lexplex daemon exited abnormally st=0x%x\n", dst);
        return 7;
    }

    const char *exit_tag =
        is_gate62b ? "GATE62B_NODE_CLEAN_EXIT" :
        is_gate62a ? "GATE62A_NODE_CLEAN_EXIT" :
        (is_gate61 || is_gate61_cnsa2) ? "GATE61_NODE_CLEAN_EXIT" :
        is_gate59 ? "GATE59_NODE_CLEAN_EXIT" :
        is_gate57 ? "GATE57_NODE_CLEAN_EXIT" :
        is_gate56 ? "GATE56_NODE_CLEAN_EXIT" :
        is_gate52 ? "GATE52_NODE_CLEAN_EXIT" :
        is_gate51 ? "GATE51_NODE_CLEAN_EXIT" :
        is_gate50 ? "GATE50_NODE_CLEAN_EXIT" :
        is_gate49 ? "GATE49_NODE_CLEAN_EXIT" :
        is_gate48 ? "GATE48_NODE_CLEAN_EXIT" : "GATE47_NODE_CLEAN_EXIT";
    printf("[gate47_init] %s %s\n", cfg.hostname, exit_tag);
    return 0;
}
