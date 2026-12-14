/* userspace/cloud_guest_test.c -- Gate 44: Enterprise Cloud Guest (KVM pvclock, MQ virtio-net, virtio-rng, config-2, ACPI powerdown) */
#include "config2_probe.h"
#include <signal.h>
#include <stdlib.h>
#include <sys/utsname.h>

static volatile sig_atomic_t g_sigterm = 0;

static void on_sigterm(int sig) {
    (void)sig;
    g_sigterm = 1;
}

static int parse_u64_field(const char *buf, const char *key, uint64_t *out) {
    const char *p = strstr(buf, key);
    if (!p) return -1;
    p += strlen(key);
    char *endp = NULL;
    *out = strtoull(p, &endp, 10);
    return (endp != p) ? 0 : -1;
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
        printf("[cloud_guest_test] FAIL: timeout waiting for /mnt/lost+found\n");
        return 1;
    }

    /* 1. Verify /proc/lexkernel reports hv=kvm, pvclock=1, net_mq_pairs=2, virtio_rng=1 */
    int lk_fd = open("/proc/lexkernel", O_RDONLY);
    if (lk_fd < 0) {
        printf("[cloud_guest_test] FAIL: open /proc/lexkernel errno=%d\n", errno);
        return 2;
    }
    char lk_buf[1024];
    ssize_t lk_n = read(lk_fd, lk_buf, sizeof(lk_buf) - 1);
    close(lk_fd);
    if (lk_n <= 0) return 2;
    lk_buf[lk_n] = '\0';
    printf("[cloud_guest_test @ core 0] /proc/lexkernel: %s", lk_buf);

    uint64_t pvclock_val = 0, pvclock_ns = 0, mq_pairs = 0, rng_val = 0;
    if (!strstr(lk_buf, "hv=kvm") ||
        parse_u64_field(lk_buf, "pvclock=", &pvclock_val) != 0 || pvclock_val != 1 ||
        parse_u64_field(lk_buf, "pvclock_ns=", &pvclock_ns) != 0 || pvclock_ns == 0 ||
        parse_u64_field(lk_buf, "net_mq_pairs=", &mq_pairs) != 0 || mq_pairs != 2 ||
        parse_u64_field(lk_buf, "virtio_rng=", &rng_val) != 0 || rng_val != 1) {
        printf("[cloud_guest_test] FAIL: unexpected /proc/lexkernel flags\n");
        return 3;
    }

    /* 2. Verify monotonic CLOCK_MONOTONIC via pvclock (zero backward jumps) + CLOCK_REALTIME */
    struct timespec prev_ts, cur_ts, rt_ts;
    if (clock_gettime(CLOCK_MONOTONIC, &prev_ts) != 0 || clock_gettime(CLOCK_REALTIME, &rt_ts) != 0) {
        printf("[cloud_guest_test] FAIL: clock_gettime\n");
        return 4;
    }
    uint64_t t_first = (uint64_t)prev_ts.tv_sec * 1000000000ULL + (uint64_t)prev_ts.tv_nsec;
    uint64_t t_prev = t_first;
    for (int i = 0; i < 200; i++) {
        if ((i % 40) == 0) usleep(1000);
        if (clock_gettime(CLOCK_MONOTONIC, &cur_ts) != 0) return 4;
        uint64_t t_cur = (uint64_t)cur_ts.tv_sec * 1000000000ULL + (uint64_t)cur_ts.tv_nsec;
        if (t_cur < t_prev) {
            printf("[cloud_guest_test] FAIL: CLOCK_MONOTONIC jumped backward!\n");
            return 4;
        }
        t_prev = t_cur;
    }
    if (t_prev <= t_first || rt_ts.tv_sec < 1700000000L) {
        printf("[cloud_guest_test] FAIL: pvclock did not advance or realtime invalid (rt=%ld)\n",
               (long)rt_ts.tv_sec);
        return 4;
    }
    printf("[cloud_guest_test @ core 0] pvclock CLOCK_MONOTONIC delta_ns=%llu CLOCK_REALTIME=%ld OK\n",
           (unsigned long long)(t_prev - t_first), (long)rt_ts.tv_sec);

    /* 3. Zero-Python OpenStack config-2 provisioning from /dev/vdb */
    struct config2_result cfg;
    if (cfg2_apply("/dev/vdb", "/mnt/etc/cloud_provisioned.txt", &cfg) != 0) {
        printf("[cloud_guest_test] FAIL: cfg2_apply(/dev/vdb) failed\n");
        return 5;
    }
    struct utsname uts;
    if (uname(&uts) != 0 || strcmp(uts.nodename, cfg.hostname) != 0) {
        printf("[cloud_guest_test] FAIL: sethostname mismatch (%s vs %s)\n", uts.nodename, cfg.hostname);
        return 5;
    }
    if (cfg.provision_us >= 50000L) {
        printf("[cloud_guest_test] FAIL: provisioning took %ld us (>= 50ms)\n", cfg.provision_us);
        return 5;
    }

    uint8_t rnd[32] = { 0 };
    if (syscall(SYS_getrandom, rnd, sizeof(rnd), 0) != (long)sizeof(rnd)) {
        printf("[cloud_guest_test] FAIL: getrandom\n");
        return 5;
    }
    uint64_t rnd_acc = 0;
    for (size_t i = 0; i < sizeof(rnd); i++) rnd_acc |= rnd[i];
    if (rnd_acc == 0) {
        printf("[cloud_guest_test] FAIL: zero RNG output\n");
        return 5;
    }

    char ok_line[256];
    int ok_len = snprintf(ok_line, sizeof(ok_line),
                          "CLOUD_GUEST_OK hostname=%s uuid=%s ip=%s provision_us=%ld\n",
                          cfg.hostname, cfg.uuid, cfg.ip, cfg.provision_us);
    int ok_fd = open("/mnt/cloud_ok.txt", O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (ok_fd < 0 || write(ok_fd, ok_line, (size_t)ok_len) != ok_len || fsync(ok_fd) != 0) {
        printf("[cloud_guest_test] FAIL: write/fsync /mnt/cloud_ok.txt errno=%d\n", errno);
        if (ok_fd >= 0) close(ok_fd);
        return 6;
    }
    close(ok_fd);
    printf("[cloud_guest_test @ core 0] config-2 provisioned in %ld us: %s", cfg.provision_us, ok_line);

    /* 4. Install SIGTERM handler & wait for ACPI power button (QEMU system_powerdown) */
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_sigterm;
    sigaction(SIGTERM, &sa, NULL);

    printf("CLOUD_GUEST_READY_FOR_POWERDOWN\n");
    fflush(stdout);

    while (!g_sigterm) {
        usleep(10000);
    }

    printf("[cloud_guest_test @ core 0] caught SIGTERM; flushing lexfsd (ext4) before ACPI power-off...\n");
    (void)kill(2, SIGTERM);
    for (int i = 0; i < 200; i++) {
        if (stat("/mnt/lost+found", &st) != 0 && kill(2, 0) != 0) break;
        usleep(5000);
    }

    syscall(SYS_reboot, 0xfee1deadUL, 0x28121969UL, 0x4321fedcUL, 0UL);
    return 0;
}
