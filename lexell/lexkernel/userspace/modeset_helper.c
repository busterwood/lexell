/*
 * modeset_helper: DP 1.4 MST KMS helper for the headless LexLPAR appliance.
 *
 * Real path (inside the LexLPAR micro-VM as PID 1 /init with drm/amdgpu):
 *   1. When running as PID 1 (or --init), mounts /dev (devtmpfs), /proc, /sys,
 *      attaches stdin/stdout/stderr to /dev/console (fallback /dev/ttyS0), and
 *      installs a SIGCHLD zombie reaper.
 *   2. Waits up to --wait-ms for /dev/dri/card0 and downstream MST connectors,
 *      enables DRM_CLIENT_CAP_UNIVERSAL_PLANES and DRM_CLIENT_CAP_ATOMIC, and
 *      allocates a distinct unused (CRTC, primary plane) pair per head via
 *      DRM_IOCTL_MODE_GETPLANE possible_crtcs masks.
 *   3. Allocates linear 32bpp XRGB8888 dumb scanout buffers, commits atomic
 *      modesets, resolves host-physical scanout base (/proc/self/pagemap +
 *      host_phys_base from CLI / LEXLPAR_HOST_PHYS_BASE / /proc/cmdline), and
 *      publishes descriptors over /dev/lexlink0 (32-byte binary) or serial
 *      COM2 /dev/ttyS1 (framed ASCII LEXLINK_DESC lines).
 *   4. Sleeps in poll() on the DRM fd at 0% CPU waiting for DP hotplug events
 *      (and never returns from PID 1 unless powering off cleanly under --once).
 *
 * Simulation path (host LexKernel/desktop E2E):
 *   modeset_helper --simulate --once
 * publishes two descriptors with LEXLINK_FLAG_ALLOC; kernel/lpar.lxl allocates
 * the synthetic linear scanout pages so LexDesk exercises the identical
 * LexLink hot-attach + WC mmap + dirty-tile composite path without a GPU.
 */
#define _GNU_SOURCE
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "lexlink_display.h"

#define DRM_IOCTL_BASE 'd'
#define DRM_IO(nr) _IO(DRM_IOCTL_BASE, nr)
#define DRM_IOW(nr, type) _IOW(DRM_IOCTL_BASE, nr, type)
#define DRM_IOWR(nr, type) _IOWR(DRM_IOCTL_BASE, nr, type)

struct drm_set_client_cap {
    uint64_t capability;
    uint64_t value;
};

struct drm_mode_modeinfo {
    uint32_t clock;
    uint16_t hdisplay, hsync_start, hsync_end, htotal, hskew;
    uint16_t vdisplay, vsync_start, vsync_end, vtotal, vscan;
    uint32_t vrefresh, flags, type;
    char name[32];
};

struct drm_mode_card_res {
    uint64_t fb_id_ptr, crtc_id_ptr, connector_id_ptr, encoder_id_ptr;
    uint32_t count_fbs, count_crtcs, count_connectors, count_encoders;
    uint32_t min_width, max_width, min_height, max_height;
};

struct drm_mode_get_encoder {
    uint32_t encoder_id;
    uint32_t encoder_type;
    uint32_t crtc_id;
    uint32_t possible_crtcs;
    uint32_t possible_clones;
};

struct drm_mode_get_connector {
    uint64_t encoders_ptr, modes_ptr, props_ptr, prop_values_ptr;
    uint32_t count_modes, count_props, count_encoders;
    uint32_t encoder_id, connector_id, connector_type, connector_type_id;
    uint32_t connection, mm_width, mm_height, subpixel, pad;
};

struct drm_mode_crtc {
    uint64_t set_connectors_ptr;
    uint32_t count_connectors, crtc_id, fb_id, x, y, gamma_size, mode_valid;
    struct drm_mode_modeinfo mode;
};

struct drm_mode_create_dumb {
    uint32_t height, width, bpp, flags, handle, pitch;
    uint64_t size;
};

struct drm_mode_map_dumb {
    uint32_t handle, pad;
    uint64_t offset;
};

struct drm_mode_fb_cmd2 {
    uint32_t fb_id, width, height, pixel_format, flags;
    uint32_t handles[4], pitches[4], offsets[4];
    uint64_t modifier[4];
};

struct drm_mode_get_property {
    uint64_t values_ptr, enum_blob_ptr;
    uint32_t prop_id, flags;
    char name[32];
    uint32_t count_values, count_enum_blobs;
};

struct drm_mode_obj_get_properties {
    uint64_t props_ptr, prop_values_ptr;
    uint32_t count_props, obj_id, obj_type;
};

struct drm_mode_create_blob {
    uint64_t data;
    uint32_t length, blob_id;
};

struct drm_mode_atomic {
    uint32_t flags, count_objs;
    uint64_t objs_ptr, count_props_ptr, props_ptr, prop_values_ptr;
    uint64_t reserved, user_data;
};

struct drm_mode_get_plane_res {
    uint64_t plane_id_ptr;
    uint32_t count_planes;
};

struct drm_mode_get_plane {
    uint32_t plane_id, crtc_id, fb_id, possible_crtcs, gamma_size, count_format_types;
    uint64_t format_type_ptr;
};

#define DRM_IOCTL_SET_CLIENT_CAP          DRM_IOW(0x0D, struct drm_set_client_cap)
#define DRM_IOCTL_MODE_GETRESOURCES       DRM_IOWR(0xA0, struct drm_mode_card_res)
#define DRM_IOCTL_MODE_GETCRTC            DRM_IOWR(0xA1, struct drm_mode_crtc)
#define DRM_IOCTL_MODE_SETCRTC            DRM_IOWR(0xA2, struct drm_mode_crtc)
#define DRM_IOCTL_MODE_GETENCODER         DRM_IOWR(0xA6, struct drm_mode_get_encoder)
#define DRM_IOCTL_MODE_GETCONNECTOR       DRM_IOWR(0xA7, struct drm_mode_get_connector)
#define DRM_IOCTL_MODE_GETPROPERTY        DRM_IOWR(0xAA, struct drm_mode_get_property)
#define DRM_IOCTL_MODE_CREATE_DUMB        DRM_IOWR(0xB2, struct drm_mode_create_dumb)
#define DRM_IOCTL_MODE_MAP_DUMB           DRM_IOWR(0xB3, struct drm_mode_map_dumb)
#define DRM_IOCTL_MODE_GETPLANE_RESOURCES DRM_IOWR(0xB5, struct drm_mode_get_plane_res)
#define DRM_IOCTL_MODE_GETPLANE           DRM_IOWR(0xB6, struct drm_mode_get_plane)
#define DRM_IOCTL_MODE_ADDFB2             DRM_IOWR(0xB8, struct drm_mode_fb_cmd2)
#define DRM_IOCTL_MODE_OBJ_GETPROPERTIES  DRM_IOWR(0xB9, struct drm_mode_obj_get_properties)
#define DRM_IOCTL_MODE_ATOMIC             DRM_IOWR(0xBC, struct drm_mode_atomic)
#define DRM_IOCTL_MODE_CREATEPROPBLOB     DRM_IOWR(0xBD, struct drm_mode_create_blob)

#define DRM_CLIENT_CAP_UNIVERSAL_PLANES 2ULL
#define DRM_CLIENT_CAP_ATOMIC           3ULL

#define DRM_MODE_CONNECTED 1
#define DRM_MODE_OBJECT_CRTC 0xccccccccu
#define DRM_MODE_OBJECT_CONNECTOR 0xc0c0c0c0u
#define DRM_MODE_OBJECT_PLANE 0xeeeeeeeeu
#define DRM_MODE_ATOMIC_ALLOW_MODESET 0x0400u
#define DRM_MODE_PLANE_TYPE_PRIMARY 1u
#define DRM_FORMAT_XRGB8888 0x34325258u

#define DEFAULT_DRI_DEV "/dev/dri/card0"
#define DEFAULT_SERIAL_DEV "/dev/ttyS1"
#define DEFAULT_WAIT_MS 10000
#define DEFAULT_MAX_HEADS 2

enum transport_mode {
    TRANSPORT_AUTO = 0,
    TRANSPORT_LEXLINK = 1,
    TRANSPORT_SERIAL = 2
};

struct helper_cfg {
    int is_init;
    int sim;
    int once;
    int live;
    int wait_ms;
    int wait_ms_set;
    int max_heads;
    int max_heads_set;
    uint64_t host_phys_base;
    int host_phys_base_set;
    enum transport_mode transport;
    int transport_set;
    const char *dri_dev;
    const char *lexlink_path;
    char dri_dev_buf[128];
    char lexlink_buf[128];
};

struct lexlink_tx {
    int fd;
    int is_serial;
    const char *path;
};

static void sigchld_reaper(int sig) {
    (void)sig;
    int saved = errno;
    while (waitpid(-1, NULL, WNOHANG) > 0) {
    }
    errno = saved;
}

static int mount_pseudo(const char *src, const char *target, const char *fstype) {
    if (mkdir(target, 0755) != 0 && errno != EEXIST) {
        return errno;
    }
    if (mount(src, target, fstype, 0, NULL) != 0) {
        if (errno == EBUSY || errno == EEXIST) {
            return 0;
        }
        return errno;
    }
    return 0;
}

static void attach_stdio_console(void) {
    int need = 0;
    for (int fd = 0; fd <= 2; fd++) {
        if (fcntl(fd, F_GETFD) < 0) {
            need = 1;
            break;
        }
    }
    if (!need) return;

    int cfd = open("/dev/console", O_RDWR | O_NOCTTY);
    if (cfd < 0) {
        cfd = open("/dev/ttyS0", O_RDWR | O_NOCTTY);
    }
    if (cfd < 0) return;

    for (int fd = 0; fd <= 2; fd++) {
        if (fcntl(fd, F_GETFD) < 0) {
            (void)dup2(cfd, fd);
        }
    }
    if (cfd > 2) {
        close(cfd);
    }
}

static void init_pid1_env(void) {
    int e_dev = mount_pseudo("devtmpfs", "/dev", "devtmpfs");
    int e_proc = mount_pseudo("proc", "/proc", "proc");
    int e_sys = mount_pseudo("sysfs", "/sys", "sysfs");

    attach_stdio_console();

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = sigchld_reaper;
    sa.sa_flags = SA_RESTART | SA_NOCLDSTOP;
    (void)sigaction(SIGCHLD, &sa, NULL);
    (void)signal(SIGPIPE, SIG_IGN);

    printf("[modeset_helper] init_pid1_env pid=%d /dev=%d /proc=%d /sys=%d\n",
           (int)getpid(), e_dev, e_proc, e_sys);
    fflush(stdout);
}

static uint64_t monotonic_ms(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        return 0;
    }
    return (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)ts.tv_nsec / 1000000ULL;
}

static int parse_transport_str(const char *s, enum transport_mode *out) {
    if (strcmp(s, "auto") == 0) {
        *out = TRANSPORT_AUTO;
        return 0;
    }
    if (strcmp(s, "lexlink") == 0) {
        *out = TRANSPORT_LEXLINK;
        return 0;
    }
    if (strcmp(s, "serial") == 0) {
        *out = TRANSPORT_SERIAL;
        return 0;
    }
    return -1;
}

static int parse_u64_strict(const char *s, uint64_t *out) {
    if (!s || *s == '\0') return -1;
    if (isspace((unsigned char)*s) || *s == '-' || *s == '+') return -1;
    errno = 0;
    char *end = NULL;
    unsigned long long v = strtoull(s, &end, 0);
    if (errno != 0 || !end || end == s || *end != '\0') return -1;
    *out = (uint64_t)v;
    return 0;
}

static int parse_i64_strict(const char *s, int64_t *out) {
    if (!s || *s == '\0') return -1;
    if (isspace((unsigned char)*s)) return -1;
    errno = 0;
    char *end = NULL;
    long long v = strtoll(s, &end, 0);
    if (errno != 0 || !end || end == s || *end != '\0') return -1;
    *out = (int64_t)v;
    return 0;
}

static int pid1_finish(int is_pid1, int once, int rc) {
    if (!is_pid1) return rc;
    if (once) {
        printf("[modeset_helper] PID 1 once-mode complete (rc=%d), powering off\n", rc);
        fflush(stdout);
        fflush(stderr);
        sync();
        (void)reboot(RB_POWER_OFF);
        for (;;) (void)pause();
    }
    printf("[modeset_helper] PID 1 parking (rc=%d) to avoid kernel panic\n", rc);
    fflush(stdout);
    fflush(stderr);
    for (;;) (void)poll(NULL, 0, -1);
}

static void parse_proc_cmdline(struct helper_cfg *cfg) {
    int fd = open("/proc/cmdline", O_RDONLY);
    if (fd < 0) return;
    char buf[4096];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return;
    buf[n] = '\0';

    char *p = buf;
    while (*p) {
        while (*p && isspace((unsigned char)*p)) p++;
        if (!*p) break;
        char *tok = p;
        while (*p && !isspace((unsigned char)*p)) p++;
        if (*p) *p++ = '\0';

        if (strncmp(tok, "lexlpar.host_phys_base=", 23) == 0 && !cfg->host_phys_base_set) {
            uint64_t v = 0;
            if (parse_u64_strict(tok + 23, &v) == 0) {
                cfg->host_phys_base = v;
                cfg->host_phys_base_set = 1;
            }
        } else if (strncmp(tok, "lexlpar.wait_ms=", 16) == 0 && !cfg->wait_ms_set) {
            int64_t v = 0;
            if (parse_i64_strict(tok + 16, &v) == 0 && v >= 0 && v <= 600000) {
                cfg->wait_ms = (int)v;
                cfg->wait_ms_set = 1;
            }
        } else if (strcmp(tok, "lexlpar.once=1") == 0 || strcmp(tok, "lexlpar.once") == 0) {
            cfg->once = 1;
        } else if (strncmp(tok, "lexlpar.max_heads=", 18) == 0 && !cfg->max_heads_set) {
            int64_t v = 0;
            if (parse_i64_strict(tok + 18, &v) == 0 && v >= 1 && v <= LEXLINK_MAX_HEADS) {
                cfg->max_heads = (int)v;
                cfg->max_heads_set = 1;
            }
        } else if (strncmp(tok, "lexlpar.dri_dev=", 16) == 0 && !cfg->dri_dev) {
            const char *val = tok + 16;
            if (val[0] != '\0') {
                snprintf(cfg->dri_dev_buf, sizeof(cfg->dri_dev_buf), "%s", val);
                cfg->dri_dev = cfg->dri_dev_buf;
            }
        } else if (strncmp(tok, "lexlpar.lexlink=", 16) == 0 && !cfg->lexlink_path) {
            const char *val = tok + 16;
            if (val[0] != '\0') {
                snprintf(cfg->lexlink_buf, sizeof(cfg->lexlink_buf), "%s", val);
                cfg->lexlink_path = cfg->lexlink_buf;
            }
        } else if (strncmp(tok, "lexlpar.transport=", 18) == 0 && !cfg->transport_set) {
            enum transport_mode tm;
            if (parse_transport_str(tok + 18, &tm) == 0) {
                cfg->transport = tm;
                cfg->transport_set = 1;
            }
        }
    }
}

static void log_lexlink_descriptors(const char *dev_path) {
    const char *path = dev_path ? dev_path : LEXLINK_DISPLAY_DEVICE;
    int rfd = open(path, O_RDONLY);
    if (rfd < 0) return;
    char buf[512];
    ssize_t n = read(rfd, buf, sizeof(buf) - 1);
    close(rfd);
    if (n <= 0) return;
    buf[n] = '\0';
    int cfd = open("/dev/console", O_WRONLY);
    if (cfd >= 0) {
        const char *pfx = "[modeset_helper] ";
        ssize_t w1 = write(cfd, pfx, strlen(pfx));
        ssize_t w2 = write(cfd, buf, (size_t)n);
        (void)w1; (void)w2;
        close(cfd);
    }
}

static void log_live_pages(void) {
    int fd = open("/proc/lexkernel", O_RDONLY);
    if (fd < 0) return;
    char buf[2048];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return;
    buf[n] = '\0';
    char *p = strstr(buf, "live_pages=");
    if (!p) return;
    p += strlen("live_pages=");
    char *e = p;
    while (*e >= '0' && *e <= '9') e++;
    if (e == p) return;
    int cfd = open("/dev/console", O_WRONLY);
    if (cfd >= 0) {
        const char *pfx = "[modeset_helper] live_pages=";
        ssize_t w1 = write(cfd, pfx, strlen(pfx));
        ssize_t w2 = write(cfd, p, (size_t)(e - p));
        ssize_t w3 = write(cfd, "\n", 1);
        (void)w1; (void)w2; (void)w3;
        close(cfd);
    }
}

static int write_all(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t done = 0;
    while (done < len) {
        ssize_t n = write(fd, p + done, len - done);
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (n == 0) return -1;
        done += (size_t)n;
    }
    return 0;
}

static int open_lexlink_tx(const struct helper_cfg *cfg, struct lexlink_tx *tx) {
    memset(tx, 0, sizeof(*tx));
    tx->fd = -1;

    if (cfg->transport == TRANSPORT_LEXLINK) {
        const char *path = cfg->lexlink_path ? cfg->lexlink_path : LEXLINK_DISPLAY_DEVICE;
        int fd = open(path, O_RDWR);
        if (fd < 0) {
            fprintf(stderr, "modeset_helper: open(%s) failed errno=%d\n", path, errno);
            return -1;
        }
        tx->fd = fd;
        tx->is_serial = 0;
        tx->path = path;
        return 0;
    }

    if (cfg->transport == TRANSPORT_SERIAL) {
        const char *path = cfg->lexlink_path ? cfg->lexlink_path : DEFAULT_SERIAL_DEV;
        int fd = open(path, O_WRONLY | O_NOCTTY);
        if (fd < 0) {
            fprintf(stderr, "modeset_helper: open(%s) failed errno=%d\n", path, errno);
            return -1;
        }
        tx->fd = fd;
        tx->is_serial = 1;
        tx->path = path;
        return 0;
    }

    /* TRANSPORT_AUTO */
    if (cfg->lexlink_path) {
        int looks_serial = (strstr(cfg->lexlink_path, "tty") != NULL);
        int fd = open(cfg->lexlink_path, looks_serial ? (O_WRONLY | O_NOCTTY) : O_RDWR);
        if (fd < 0) {
            fprintf(stderr, "modeset_helper: open(%s) failed errno=%d\n", cfg->lexlink_path, errno);
            return -1;
        }
        tx->fd = fd;
        tx->is_serial = looks_serial;
        tx->path = cfg->lexlink_path;
        return 0;
    }

    int fd = open(LEXLINK_DISPLAY_DEVICE, O_RDWR);
    if (fd >= 0) {
        tx->fd = fd;
        tx->is_serial = 0;
        tx->path = LEXLINK_DISPLAY_DEVICE;
        return 0;
    }

    fd = open(DEFAULT_SERIAL_DEV, O_WRONLY | O_NOCTTY);
    if (fd >= 0) {
        tx->fd = fd;
        tx->is_serial = 1;
        tx->path = DEFAULT_SERIAL_DEV;
        printf("[modeset_helper] %s absent; using serial transport %s\n",
               LEXLINK_DISPLAY_DEVICE, DEFAULT_SERIAL_DEV);
        fflush(stdout);
        return 0;
    }

    fprintf(stderr, "modeset_helper: failed to open %s or %s (errno=%d)\n",
            LEXLINK_DISPLAY_DEVICE, DEFAULT_SERIAL_DEV, errno);
    return -1;
}

static int publish_desc_tx(const struct lexlink_tx *tx, const struct lexlink_head_desc *d) {
    if (!tx->is_serial) {
        ssize_t n = write(tx->fd, d, sizeof(*d));
        if (n != (ssize_t)sizeof(*d)) {
            fprintf(stderr, "modeset_helper: write(%s) failed errno=%d\n", tx->path, errno);
            return -1;
        }
        return 0;
    }
    char line[192];
    int len = snprintf(line, sizeof(line),
                       "LEXLINK_DESC head=%u width=%u height=%u pitch=%u phys=0x%llx flags=%u\n",
                       d->head_idx, d->width, d->height, d->pitch,
                       (unsigned long long)d->host_phys_base, d->flags);
    if (len <= 0 || (size_t)len >= sizeof(line)) {
        return -1;
    }
    if (write_all(tx->fd, line, (size_t)len) != 0) {
        fprintf(stderr, "modeset_helper: serial write(%s) failed errno=%d\n", tx->path, errno);
        return -1;
    }
    return 0;
}

static int publish_desc(int lfd, const struct lexlink_head_desc *d) {
    struct lexlink_tx tx = { .fd = lfd, .is_serial = 0, .path = LEXLINK_DISPLAY_DEVICE };
    return publish_desc_tx(&tx, d);
}

static int simulate_mode(const struct helper_cfg *cfg) {
    struct lexlink_tx tx;
    if (open_lexlink_tx(cfg, &tx) != 0) {
        return 1;
    }
    struct lexlink_head_desc d1 = {
        .head_idx = 1, .width = 640, .height = 400, .pitch = 640 * 4,
        .host_phys_base = 0, .flags = LEXLINK_FLAG_ALLOC, .seq = 0
    };
    struct lexlink_head_desc d2 = {
        .head_idx = 2, .width = 480, .height = 320, .pitch = 480 * 4,
        .host_phys_base = 0, .flags = LEXLINK_FLAG_ALLOC, .seq = 0
    };
    if (publish_desc_tx(&tx, &d1) != 0 || publish_desc_tx(&tx, &d2) != 0) {
        close(tx.fd);
        return 1;
    }
    printf("[modeset_helper] simulate DP1.4 MST: heads=1,2 640x400/480x320 flags=ALLOC\n");
    fflush(stdout);
    if (!tx.is_serial) {
        log_lexlink_descriptors(tx.path);
    }
    if (cfg->once) {
        /* Let LexDesk hot-attach + warm up its 1 Hz telemetry/sparkline cycle,
         * then verify steady-state physical frame usage does not grow across a
         * full subsequent interval. */
        log_live_pages();
        usleep(1200000);
        log_live_pages();
        usleep(1200000);
        log_live_pages();
        close(tx.fd);
        return 0;
    }
    log_live_pages();
    for (;;) {
        struct pollfd pfd = { .fd = tx.fd, .events = POLLIN };
        int pr = poll(&pfd, 1, -1);
        if (pr < 0 && errno != EINTR) break;
    }
    close(tx.fd);
    return 0;
}

static int set_client_cap(int fd, uint64_t cap, uint64_t val) {
    struct drm_set_client_cap req;
    memset(&req, 0, sizeof(req));
    req.capability = cap;
    req.value = val;
    return ioctl(fd, DRM_IOCTL_SET_CLIENT_CAP, &req);
}

static int obj_prop(int fd, uint32_t obj_id, uint32_t obj_type, const char *name,
                    uint32_t *prop_id, uint64_t *prop_val) {
    struct drm_mode_obj_get_properties gp;
    memset(&gp, 0, sizeof(gp));
    gp.obj_id = obj_id;
    gp.obj_type = obj_type;
    if (ioctl(fd, DRM_IOCTL_MODE_OBJ_GETPROPERTIES, &gp) != 0) return -1;
    uint32_t n = gp.count_props;
    if (n == 0 || n > 128) return -1;
    uint32_t *ids = calloc(n, sizeof(uint32_t));
    uint64_t *vals = calloc(n, sizeof(uint64_t));
    if (!ids || !vals) { free(ids); free(vals); return -1; }
    gp.props_ptr = (uint64_t)(uintptr_t)ids;
    gp.prop_values_ptr = (uint64_t)(uintptr_t)vals;
    if (ioctl(fd, DRM_IOCTL_MODE_OBJ_GETPROPERTIES, &gp) != 0) {
        free(ids); free(vals); return -1;
    }
    uint32_t count = gp.count_props < n ? gp.count_props : n;
    int found = -1;
    for (uint32_t i = 0; i < count; i++) {
        struct drm_mode_get_property pr;
        memset(&pr, 0, sizeof(pr));
        pr.prop_id = ids[i];
        if (ioctl(fd, DRM_IOCTL_MODE_GETPROPERTY, &pr) != 0) continue;
        if (strcmp(pr.name, name) == 0) {
            if (prop_id) *prop_id = ids[i];
            if (prop_val) *prop_val = vals[i];
            found = 0;
            break;
        }
    }
    free(ids); free(vals);
    return found;
}

static uint64_t resolve_host_phys(void *va, size_t bytes, uint64_t host_phys_base) {
    (void)bytes;
    uint64_t guest_phys = 0;
    int pm = open("/proc/self/pagemap", O_RDONLY);
    if (pm >= 0) {
        uint64_t off = ((uint64_t)(uintptr_t)va / 4096ULL) * 8ULL;
        uint64_t ent = 0;
        if (pread(pm, &ent, 8, (off_t)off) == 8 && (ent & (1ULL << 63))) {
            uint64_t pfn = ent & ((1ULL << 55) - 1);
            guest_phys = pfn * 4096ULL;
        }
        close(pm);
    }
    if (guest_phys == 0) guest_phys = (uint64_t)(uintptr_t)va;
    return guest_phys + host_phys_base;
}

static uint32_t connector_possible_crtcs(int fd, const struct drm_mode_get_connector *gc) {
    if (gc->count_encoders == 0 || gc->encoders_ptr == 0) {
        return ~0u;
    }
    const uint32_t *encs = (const uint32_t *)(uintptr_t)gc->encoders_ptr;
    uint32_t mask = 0;
    for (uint32_t i = 0; i < gc->count_encoders; i++) {
        struct drm_mode_get_encoder enc;
        memset(&enc, 0, sizeof(enc));
        enc.encoder_id = encs[i];
        if (ioctl(fd, DRM_IOCTL_MODE_GETENCODER, &enc) == 0) {
            mask |= enc.possible_crtcs;
        }
    }
    return mask != 0 ? mask : ~0u;
}

static int alloc_crtc_and_plane(int fd,
                                const uint32_t *crtcs, uint32_t nr,
                                const uint32_t *planes, uint32_t nplanes,
                                uint32_t conn_possible_crtcs,
                                uint8_t *used_crtc, uint8_t *used_plane,
                                uint32_t *crtc_idx_out, uint32_t *plane_idx_out) {
    for (uint32_t ci = 0; ci < nr && ci < 32; ci++) {
        if (used_crtc[ci]) continue;
        if ((conn_possible_crtcs & (1u << ci)) == 0) continue;

        for (uint32_t pi = 0; pi < nplanes; pi++) {
            if (used_plane[pi]) continue;
            uint64_t ptype = 0;
            if (obj_prop(fd, planes[pi], DRM_MODE_OBJECT_PLANE, "type", NULL, &ptype) != 0) {
                continue;
            }
            if (ptype != DRM_MODE_PLANE_TYPE_PRIMARY) continue;

            struct drm_mode_get_plane gp;
            memset(&gp, 0, sizeof(gp));
            gp.plane_id = planes[pi];
            if (ioctl(fd, DRM_IOCTL_MODE_GETPLANE, &gp) != 0) continue;
            if ((gp.possible_crtcs & (1u << ci)) == 0) continue;

            (void)crtcs;
            used_crtc[ci] = 1;
            used_plane[pi] = 1;
            *crtc_idx_out = ci;
            *plane_idx_out = pi;
            return 0;
        }
    }
    return -1;
}

static int commit_head(int fd, uint32_t crtc_id, uint32_t connector_id, uint32_t plane_id,
                       uint32_t fb_id, uint32_t width, uint32_t height,
                       const struct drm_mode_modeinfo *mode) {
    uint32_t conn_crtc_prop = 0, crtc_mode_prop = 0, crtc_active_prop = 0;
    uint32_t plane_fb_prop = 0, plane_crtc_prop = 0;
    uint32_t plane_srcx = 0, plane_srcy = 0, plane_srcw = 0, plane_srch = 0;
    uint32_t plane_crtcx = 0, plane_crtcy = 0, plane_crtcw = 0, plane_crtch = 0;
    if (obj_prop(fd, connector_id, DRM_MODE_OBJECT_CONNECTOR, "CRTC_ID", &conn_crtc_prop, NULL) != 0 ||
        obj_prop(fd, crtc_id, DRM_MODE_OBJECT_CRTC, "MODE_ID", &crtc_mode_prop, NULL) != 0 ||
        obj_prop(fd, crtc_id, DRM_MODE_OBJECT_CRTC, "ACTIVE", &crtc_active_prop, NULL) != 0 ||
        obj_prop(fd, plane_id, DRM_MODE_OBJECT_PLANE, "FB_ID", &plane_fb_prop, NULL) != 0 ||
        obj_prop(fd, plane_id, DRM_MODE_OBJECT_PLANE, "CRTC_ID", &plane_crtc_prop, NULL) != 0 ||
        obj_prop(fd, plane_id, DRM_MODE_OBJECT_PLANE, "SRC_X", &plane_srcx, NULL) != 0 ||
        obj_prop(fd, plane_id, DRM_MODE_OBJECT_PLANE, "SRC_Y", &plane_srcy, NULL) != 0 ||
        obj_prop(fd, plane_id, DRM_MODE_OBJECT_PLANE, "SRC_W", &plane_srcw, NULL) != 0 ||
        obj_prop(fd, plane_id, DRM_MODE_OBJECT_PLANE, "SRC_H", &plane_srch, NULL) != 0 ||
        obj_prop(fd, plane_id, DRM_MODE_OBJECT_PLANE, "CRTC_X", &plane_crtcx, NULL) != 0 ||
        obj_prop(fd, plane_id, DRM_MODE_OBJECT_PLANE, "CRTC_Y", &plane_crtcy, NULL) != 0 ||
        obj_prop(fd, plane_id, DRM_MODE_OBJECT_PLANE, "CRTC_W", &plane_crtcw, NULL) != 0 ||
        obj_prop(fd, plane_id, DRM_MODE_OBJECT_PLANE, "CRTC_H", &plane_crtch, NULL) != 0) {
        return -1;
    }
    struct drm_mode_create_blob cb;
    memset(&cb, 0, sizeof(cb));
    cb.data = (uint64_t)(uintptr_t)mode;
    cb.length = sizeof(*mode);
    if (ioctl(fd, DRM_IOCTL_MODE_CREATEPROPBLOB, &cb) != 0) {
        fprintf(stderr, "modeset_helper: CREATEPROPBLOB errno=%d\n", errno);
        return -1;
    }
    uint32_t objs[3] = { connector_id, crtc_id, plane_id };
    uint32_t counts[3] = { 1, 2, 10 };
    uint32_t props2[13] = {
        conn_crtc_prop,
        crtc_mode_prop, crtc_active_prop,
        plane_crtc_prop, plane_fb_prop,
        plane_srcx, plane_srcy, plane_srcw, plane_srch,
        plane_crtcx, plane_crtcy, plane_crtcw, plane_crtch
    };
    uint64_t vals2[13] = {
        crtc_id,
        cb.blob_id, 1,
        crtc_id, fb_id,
        0, 0, (uint64_t)width << 16, (uint64_t)height << 16,
        0, 0, width, height
    };
    struct drm_mode_atomic at;
    memset(&at, 0, sizeof(at));
    at.flags = DRM_MODE_ATOMIC_ALLOW_MODESET;
    at.count_objs = 3;
    at.objs_ptr = (uint64_t)(uintptr_t)objs;
    at.count_props_ptr = (uint64_t)(uintptr_t)counts;
    at.props_ptr = (uint64_t)(uintptr_t)props2;
    at.prop_values_ptr = (uint64_t)(uintptr_t)vals2;
    if (ioctl(fd, DRM_IOCTL_MODE_ATOMIC, &at) != 0) {
        fprintf(stderr, "modeset_helper: ATOMIC commit crtc=%u conn=%u errno=%d\n",
                crtc_id, connector_id, errno);
        return -1;
    }
    return 0;
}

static int count_connected_outputs(int fd, const uint32_t *conns, uint32_t nc) {
    int connected = 0;
    for (uint32_t i = 0; i < nc; i++) {
        struct drm_mode_get_connector gc;
        memset(&gc, 0, sizeof(gc));
        gc.connector_id = conns[i];
        if (ioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &gc) != 0) continue;
        if (gc.connection == DRM_MODE_CONNECTED && gc.count_modes > 0) {
            connected++;
        }
    }
    return connected;
}

static int drm_mode(const struct helper_cfg *cfg) {
    const char *dri_dev = cfg->dri_dev ? cfg->dri_dev : DEFAULT_DRI_DEV;
    uint64_t t0 = monotonic_ms();
    int fd = -1;
    int last_err = 0;

    printf("[modeset_helper] starting DRM MST probe dev=%s wait_ms=%d max_heads=%d host_phys_base=0x%llx\n",
           dri_dev, cfg->wait_ms, cfg->max_heads, (unsigned long long)cfg->host_phys_base);
    fflush(stdout);

    for (;;) {
        fd = open(dri_dev, O_RDWR);
        if (fd >= 0) break;
        last_err = errno;
        if (cfg->wait_ms <= 0) break;
        uint64_t elapsed = monotonic_ms() - t0;
        if (elapsed >= (uint64_t)cfg->wait_ms) break;
        usleep(100000);
    }
    if (fd < 0) {
        fprintf(stderr, "[modeset_helper] no DRM device at %s after %dms (errno=%d; use --simulate on host)\n",
                dri_dev, cfg->wait_ms, last_err);
        fflush(stderr);
        return 1;
    }

    if (set_client_cap(fd, DRM_CLIENT_CAP_UNIVERSAL_PLANES, 1) != 0) {
        fprintf(stderr, "[modeset_helper] WARN: DRM_CLIENT_CAP_UNIVERSAL_PLANES failed errno=%d\n", errno);
    }
    if (set_client_cap(fd, DRM_CLIENT_CAP_ATOMIC, 1) != 0) {
        fprintf(stderr, "[modeset_helper] WARN: DRM_CLIENT_CAP_ATOMIC failed errno=%d\n", errno);
    }

    struct drm_mode_card_res res;
    uint32_t *conns = NULL, *crtcs = NULL;
    uint32_t nc = 0, nr = 0;

    for (;;) {
        free(conns); free(crtcs);
        conns = NULL; crtcs = NULL;
        nc = 0; nr = 0;
        memset(&res, 0, sizeof(res));
        if (ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &res) == 0 &&
            res.count_connectors > 0 && res.count_crtcs > 0) {
            uint32_t alloc_nc = res.count_connectors;
            uint32_t alloc_nr = res.count_crtcs;
            conns = calloc(alloc_nc, sizeof(uint32_t));
            crtcs = calloc(alloc_nr, sizeof(uint32_t));
            if (!conns || !crtcs) {
                free(conns); free(crtcs); close(fd);
                return 1;
            }
            memset(&res, 0, sizeof(res));
            res.connector_id_ptr = (uint64_t)(uintptr_t)conns;
            res.crtc_id_ptr = (uint64_t)(uintptr_t)crtcs;
            res.count_connectors = alloc_nc;
            res.count_crtcs = alloc_nr;
            res.count_fbs = 0;
            res.count_encoders = 0;
            if (ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &res) == 0) {
                if (res.count_connectors > alloc_nc || res.count_crtcs > alloc_nr) {
                    /* Hotplug grew resource tables between queries; retry. */
                    continue;
                }
                nc = res.count_connectors < alloc_nc ? res.count_connectors : alloc_nc;
                nr = res.count_crtcs < alloc_nr ? res.count_crtcs : alloc_nr;
                if (count_connected_outputs(fd, conns, nc) > 0) {
                    break;
                }
            }
        }
        if (cfg->wait_ms <= 0 || (monotonic_ms() - t0) >= (uint64_t)cfg->wait_ms) {
            break;
        }
        usleep(100000);
    }

    if (nc == 0 || nr == 0 || !conns || !crtcs) {
        fprintf(stderr, "[modeset_helper] no DRM connectors/CRTCs available on %s\n", dri_dev);
        free(conns); free(crtcs); close(fd);
        return 1;
    }

    uint32_t *planes = NULL;
    uint32_t nplanes = 0;
    for (int attempt = 0; attempt < 3; attempt++) {
        struct drm_mode_get_plane_res pres;
        memset(&pres, 0, sizeof(pres));
        if (ioctl(fd, DRM_IOCTL_MODE_GETPLANE_RESOURCES, &pres) != 0 || pres.count_planes == 0) {
            break;
        }
        uint32_t alloc_planes = pres.count_planes;
        uint32_t *pbuf = calloc(alloc_planes, sizeof(uint32_t));
        if (!pbuf) break;
        pres.plane_id_ptr = (uint64_t)(uintptr_t)pbuf;
        pres.count_planes = alloc_planes;
        if (ioctl(fd, DRM_IOCTL_MODE_GETPLANE_RESOURCES, &pres) != 0) {
            free(pbuf);
            break;
        }
        if (pres.count_planes > alloc_planes) {
            free(pbuf);
            continue;
        }
        planes = pbuf;
        nplanes = pres.count_planes < alloc_planes ? pres.count_planes : alloc_planes;
        break;
    }
    if (nplanes == 0 || !planes) {
        fprintf(stderr, "[modeset_helper] no DRM planes available on %s\n", dri_dev);
        free(planes); free(conns); free(crtcs); close(fd);
        return 1;
    }

    uint8_t *used_crtc = calloc(nr, sizeof(uint8_t));
    uint8_t *used_plane = calloc(nplanes, sizeof(uint8_t));
    if (!used_crtc || !used_plane) {
        free(used_crtc); free(used_plane); free(planes); free(conns); free(crtcs); close(fd);
        return 1;
    }

    struct lexlink_tx tx;
    if (open_lexlink_tx(cfg, &tx) != 0) {
        free(used_crtc); free(used_plane); free(planes); free(conns); free(crtcs); close(fd);
        return 1;
    }

    int published = 0;
    for (uint32_t i = 0; i < nc && published < cfg->max_heads; i++) {
        struct drm_mode_get_connector gc;
        memset(&gc, 0, sizeof(gc));
        gc.connector_id = conns[i];
        if (ioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &gc) != 0) continue;
        if (gc.connection != DRM_MODE_CONNECTED || gc.count_modes == 0) continue;

        uint32_t alloc_nm = gc.count_modes;
        uint32_t alloc_ne = gc.count_encoders;
        struct drm_mode_modeinfo *modes = calloc(alloc_nm, sizeof(*modes));
        uint32_t *encs = alloc_ne > 0 ? calloc(alloc_ne, sizeof(uint32_t)) : NULL;
        if (!modes || (alloc_ne > 0 && !encs)) {
            free(modes); free(encs);
            continue;
        }
        memset(&gc, 0, sizeof(gc));
        gc.connector_id = conns[i];
        gc.modes_ptr = (uint64_t)(uintptr_t)modes;
        gc.count_modes = alloc_nm;
        gc.encoders_ptr = (uint64_t)(uintptr_t)encs;
        gc.count_encoders = alloc_ne;
        gc.count_props = 0;
        if (ioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &gc) != 0 ||
            gc.connection != DRM_MODE_CONNECTED || gc.count_modes == 0) {
            free(modes); free(encs);
            continue;
        }
        if (gc.count_modes > alloc_nm) gc.count_modes = alloc_nm;
        if (gc.count_encoders > alloc_ne) gc.count_encoders = alloc_ne;

        uint32_t conn_crtcs = connector_possible_crtcs(fd, &gc);
        uint32_t crtc_idx = 0, plane_idx = 0;
        if (alloc_crtc_and_plane(fd, crtcs, nr, planes, nplanes, conn_crtcs,
                                 used_crtc, used_plane, &crtc_idx, &plane_idx) != 0) {
            fprintf(stderr, "[modeset_helper] no unused (CRTC, primary plane) for connector=%u\n",
                    conns[i]);
            free(modes); free(encs);
            continue;
        }
        uint32_t crtc_id = crtcs[crtc_idx];
        uint32_t plane_id = planes[plane_idx];

        struct drm_mode_modeinfo *mode = &modes[0];
        for (uint32_t m = 0; m < gc.count_modes; m++) {
            if (modes[m].type & (1u << 3)) {
                mode = &modes[m];
                break;
            }
        }
        uint32_t width = mode->hdisplay, height = mode->vdisplay;

        struct drm_mode_create_dumb cd;
        memset(&cd, 0, sizeof(cd));
        cd.width = width; cd.height = height; cd.bpp = 32;
        if (ioctl(fd, DRM_IOCTL_MODE_CREATE_DUMB, &cd) != 0) {
            fprintf(stderr, "modeset_helper: CREATE_DUMB %ux%u errno=%d\n", width, height, errno);
            used_crtc[crtc_idx] = 0; used_plane[plane_idx] = 0;
            free(modes); free(encs);
            continue;
        }
        struct drm_mode_map_dumb md;
        memset(&md, 0, sizeof(md));
        md.handle = cd.handle;
        if (ioctl(fd, DRM_IOCTL_MODE_MAP_DUMB, &md) != 0) {
            used_crtc[crtc_idx] = 0; used_plane[plane_idx] = 0;
            free(modes); free(encs);
            continue;
        }
        void *map = mmap(NULL, cd.size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, (off_t)md.offset);
        if (map == MAP_FAILED) {
            fprintf(stderr, "modeset_helper: mmap dumb buffer errno=%d\n", errno);
            used_crtc[crtc_idx] = 0; used_plane[plane_idx] = 0;
            free(modes); free(encs);
            continue;
        }
        memset(map, 0, cd.size);

        struct drm_mode_fb_cmd2 fb;
        memset(&fb, 0, sizeof(fb));
        fb.width = width; fb.height = height;
        fb.pixel_format = DRM_FORMAT_XRGB8888;
        fb.handles[0] = cd.handle;
        fb.pitches[0] = cd.pitch;
        if (ioctl(fd, DRM_IOCTL_MODE_ADDFB2, &fb) != 0) {
            fprintf(stderr, "modeset_helper: ADDFB2 errno=%d\n", errno);
            munmap(map, cd.size);
            used_crtc[crtc_idx] = 0; used_plane[plane_idx] = 0;
            free(modes); free(encs);
            continue;
        }

        int head_idx = 1 + published;
        struct drm_mode_crtc cr;
        memset(&cr, 0, sizeof(cr));
        cr.crtc_id = crtc_id;
        cr.fb_id = fb.fb_id;
        cr.mode_valid = 1;
        cr.mode = *mode;
        uint32_t conn_arg = conns[i];
        cr.set_connectors_ptr = (uint64_t)(uintptr_t)&conn_arg;
        cr.count_connectors = 1;
        (void)ioctl(fd, DRM_IOCTL_MODE_SETCRTC, &cr);
        if (commit_head(fd, crtc_id, conns[i], plane_id, fb.fb_id, width, height, mode) != 0) {
            munmap(map, cd.size);
            used_crtc[crtc_idx] = 0; used_plane[plane_idx] = 0;
            free(modes); free(encs);
            continue;
        }

        uint64_t phys = resolve_host_phys(map, cd.size, cfg->host_phys_base);
        struct lexlink_head_desc d;
        memset(&d, 0, sizeof(d));
        d.head_idx = (uint32_t)head_idx;
        d.width = width; d.height = height; d.pitch = cd.pitch;
        d.host_phys_base = phys;
        d.flags = 0;
        if (publish_desc_tx(&tx, &d) == 0) {
            printf("[modeset_helper] MST head=%d conn=%u crtc=%u plane=%u %ux%u pitch=%u phys=0x%llx via=%s\n",
                   head_idx, conns[i], crtc_id, plane_id, width, height, cd.pitch,
                   (unsigned long long)phys, tx.path);
            published++;
        } else {
            munmap(map, cd.size);
            used_crtc[crtc_idx] = 0; used_plane[plane_idx] = 0;
        }
        free(modes); free(encs);
    }

    fflush(stdout);
    free(used_crtc); free(used_plane); free(planes); free(conns); free(crtcs);
    if (cfg->once) {
        close(tx.fd); close(fd);
        return published > 0 ? 0 : 1;
    }
    /* Steady state: 0% CPU, wake only on DRM hotplug/event. */
    for (;;) {
        struct pollfd pfd = { .fd = fd, .events = POLLIN };
        int pr = poll(&pfd, 1, -1);
        if (pr < 0 && errno != EINTR) break;
    }
    close(tx.fd); close(fd);
    return 0;
}

static int simulate_set_mode(uint32_t head, uint32_t w, uint32_t h) {
    if (w < 8 || h < 10 || w > 16384 || h > 16384) {
        fprintf(stderr, "modeset_helper: invalid mode %ux%u (must be 8..16384 x 10..16384)\n", w, h);
        return 2;
    }
    int lfd = open(LEXLINK_DISPLAY_DEVICE, O_RDWR);
    if (lfd < 0) {
        fprintf(stderr, "modeset_helper: open(%s) failed errno=%d\n", LEXLINK_DISPLAY_DEVICE, errno);
        return 1;
    }
    struct lexlink_head_desc d = {
        .head_idx = head, .width = w, .height = h, .pitch = w * 4,
        .host_phys_base = 0, .flags = LEXLINK_FLAG_ALLOC, .seq = 0
    };
    if (publish_desc(lfd, &d) != 0) {
        close(lfd);
        return 1;
    }
    printf("[modeset_helper] simulate mode-change head=%u %ux%u pitch=%u\n", head, w, h, w * 4);
    fflush(stdout);
    log_lexlink_descriptors(LEXLINK_DISPLAY_DEVICE);
    log_live_pages();
    usleep(800000);
    log_live_pages();
    usleep(800000);
    log_live_pages();
    close(lfd);
    return 0;
}

static int simulate_detach_head(uint32_t head) {
    int lfd = open(LEXLINK_DISPLAY_DEVICE, O_RDWR);
    if (lfd < 0) {
        fprintf(stderr, "modeset_helper: open(%s) failed errno=%d\n", LEXLINK_DISPLAY_DEVICE, errno);
        return 1;
    }
    struct lexlink_head_desc d = {
        .head_idx = head, .width = 0, .height = 0, .pitch = 0,
        .host_phys_base = 0, .flags = LEXLINK_FLAG_DETACH, .seq = 0
    };
    if (publish_desc(lfd, &d) != 0) {
        close(lfd);
        return 1;
    }
    printf("[modeset_helper] simulate detach head=%u\n", head);
    fflush(stdout);
    log_lexlink_descriptors(LEXLINK_DISPLAY_DEVICE);
    log_live_pages();
    usleep(800000);
    log_live_pages();
    usleep(800000);
    log_live_pages();
    close(lfd);
    return 0;
}

static int fb_set_mode(uint32_t fb_idx, uint32_t w, uint32_t h) {
    if (w < 8 || h < 10 || w > 16384 || h > 16384) {
        fprintf(stderr, "modeset_helper: invalid fb mode %ux%u (must be 8..16384 x 10..16384)\n", w, h);
        return 2;
    }
    char path[32];
    snprintf(path, sizeof(path), "/dev/fb%u", fb_idx);
    int fd = open(path, O_RDWR);
    if (fd < 0) {
        fprintf(stderr, "modeset_helper: open(%s) failed errno=%d\n", path, errno);
        return 1;
    }
    uint32_t vinfo[40];
    memset(vinfo, 0, sizeof(vinfo));
    if (ioctl(fd, 0x4600, vinfo) != 0) {
        fprintf(stderr, "modeset_helper: FBIOGET_VSCREENINFO(%s) failed errno=%d\n", path, errno);
        close(fd);
        return 1;
    }
    vinfo[0] = w;
    vinfo[1] = h;
    vinfo[2] = w;
    vinfo[3] = h;
    if (ioctl(fd, 0x4601, vinfo) != 0) {
        fprintf(stderr, "modeset_helper: FBIOPUT_VSCREENINFO(%s) failed errno=%d\n", path, errno);
        close(fd);
        return 1;
    }
    close(fd);
    printf("[modeset_helper] fb mode-change %s %ux%u\n", path, w, h);
    fflush(stdout);
    return 0;
}

static void print_usage(void) {
    printf("usage: modeset_helper [--init] [--simulate] [--once] [--live-pages]\n"
           "                      [--dri-dev PATH] [--lexlink PATH]\n"
           "                      [--host-phys-base HEX] [--wait-ms N] [--max-heads N]\n"
           "                      [--transport auto|lexlink|serial]\n"
           "                      [--simulate-mode HEAD W H] [--simulate-detach HEAD]\n"
           "                      [--fb-mode FB W H]\n");
}

int main(int argc, char **argv) {
    struct helper_cfg cfg;
    memset(&cfg, 0, sizeof(cfg));
    cfg.wait_ms = DEFAULT_WAIT_MS;
    cfg.max_heads = DEFAULT_MAX_HEADS;
    cfg.transport = TRANSPORT_AUTO;

    int is_pid1 = (getpid() == 1);
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--init") == 0) {
            cfg.is_init = 1;
        }
    }
    if (is_pid1 || cfg.is_init) {
        init_pid1_env();
    }

    /* Populate defaults from /proc/cmdline first (mounted above if PID 1). */
    parse_proc_cmdline(&cfg);

    /* Environment override for LEXLPAR_HOST_PHYS_BASE (takes precedence over /proc/cmdline). */
    const char *base_env = getenv("LEXLPAR_HOST_PHYS_BASE");
    if (base_env && base_env[0] != '\0') {
        uint64_t ev = 0;
        if (parse_u64_strict(base_env, &ev) == 0) {
            cfg.host_phys_base = ev;
            cfg.host_phys_base_set = 1;
        } else {
            fprintf(stderr, "modeset_helper: ignoring invalid LEXLPAR_HOST_PHYS_BASE='%s'\n", base_env);
        }
    }

    int do_sim_mode = 0, do_sim_detach = 0, do_fb_mode = 0;
    uint32_t arg_head = 0, arg_w = 0, arg_h = 0;

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--init") == 0) {
            cfg.is_init = 1;
        } else if (strcmp(argv[i], "--simulate") == 0) {
            cfg.sim = 1;
        } else if (strcmp(argv[i], "--once") == 0) {
            cfg.once = 1;
        } else if (strcmp(argv[i], "--live-pages") == 0) {
            cfg.live = 1;
        } else if (strcmp(argv[i], "--dri-dev") == 0) {
            if (i + 1 >= argc || argv[i + 1][0] == '\0') {
                fprintf(stderr, "modeset_helper: --dri-dev requires non-empty PATH\n");
                return pid1_finish(is_pid1, cfg.once, 2);
            }
            cfg.dri_dev = argv[++i];
        } else if (strcmp(argv[i], "--lexlink") == 0) {
            if (i + 1 >= argc || argv[i + 1][0] == '\0') {
                fprintf(stderr, "modeset_helper: --lexlink requires non-empty PATH\n");
                return pid1_finish(is_pid1, cfg.once, 2);
            }
            cfg.lexlink_path = argv[++i];
        } else if (strcmp(argv[i], "--host-phys-base") == 0) {
            uint64_t v = 0;
            if (i + 1 >= argc || parse_u64_strict(argv[i + 1], &v) != 0) {
                fprintf(stderr, "modeset_helper: --host-phys-base requires valid unsigned HEX/INT\n");
                return pid1_finish(is_pid1, cfg.once, 2);
            }
            cfg.host_phys_base = v;
            cfg.host_phys_base_set = 1;
            i++;
        } else if (strcmp(argv[i], "--wait-ms") == 0) {
            int64_t v = 0;
            if (i + 1 >= argc || parse_i64_strict(argv[i + 1], &v) != 0 || v < 0 || v > 600000) {
                fprintf(stderr, "modeset_helper: invalid --wait-ms (must be 0..600000)\n");
                return pid1_finish(is_pid1, cfg.once, 2);
            }
            cfg.wait_ms = (int)v;
            cfg.wait_ms_set = 1;
            i++;
        } else if (strcmp(argv[i], "--max-heads") == 0) {
            int64_t v = 0;
            if (i + 1 >= argc || parse_i64_strict(argv[i + 1], &v) != 0 ||
                v < 1 || v > LEXLINK_MAX_HEADS) {
                fprintf(stderr, "modeset_helper: --max-heads must be 1..%d\n", LEXLINK_MAX_HEADS);
                return pid1_finish(is_pid1, cfg.once, 2);
            }
            cfg.max_heads = (int)v;
            cfg.max_heads_set = 1;
            i++;
        } else if (strcmp(argv[i], "--transport") == 0) {
            if (i + 1 >= argc || parse_transport_str(argv[i + 1], &cfg.transport) != 0) {
                fprintf(stderr, "modeset_helper: --transport requires auto|lexlink|serial\n");
                return pid1_finish(is_pid1, cfg.once, 2);
            }
            cfg.transport_set = 1;
            i++;
        } else if (strcmp(argv[i], "--simulate-mode") == 0) {
            uint64_t h = 0, w = 0, ht = 0;
            if (i + 3 >= argc ||
                parse_u64_strict(argv[i + 1], &h) != 0 ||
                parse_u64_strict(argv[i + 2], &w) != 0 ||
                parse_u64_strict(argv[i + 3], &ht) != 0 ||
                h > UINT32_MAX || w > UINT32_MAX || ht > UINT32_MAX) {
                fprintf(stderr, "modeset_helper: --simulate-mode requires unsigned HEAD W H\n");
                return pid1_finish(is_pid1, cfg.once, 2);
            }
            do_sim_mode = 1;
            arg_head = (uint32_t)h;
            arg_w = (uint32_t)w;
            arg_h = (uint32_t)ht;
            i += 3;
        } else if (strcmp(argv[i], "--simulate-detach") == 0) {
            uint64_t h = 0;
            if (i + 1 >= argc || parse_u64_strict(argv[i + 1], &h) != 0 || h > UINT32_MAX) {
                fprintf(stderr, "modeset_helper: --simulate-detach requires unsigned HEAD\n");
                return pid1_finish(is_pid1, cfg.once, 2);
            }
            do_sim_detach = 1;
            arg_head = (uint32_t)h;
            i += 1;
        } else if (strcmp(argv[i], "--fb-mode") == 0) {
            uint64_t fb = 0, w = 0, ht = 0;
            if (i + 3 >= argc ||
                parse_u64_strict(argv[i + 1], &fb) != 0 ||
                parse_u64_strict(argv[i + 2], &w) != 0 ||
                parse_u64_strict(argv[i + 3], &ht) != 0 ||
                fb > UINT32_MAX || w > UINT32_MAX || ht > UINT32_MAX) {
                fprintf(stderr, "modeset_helper: --fb-mode requires unsigned FB W H\n");
                return pid1_finish(is_pid1, cfg.once, 2);
            }
            do_fb_mode = 1;
            arg_head = (uint32_t)fb;
            arg_w = (uint32_t)w;
            arg_h = (uint32_t)ht;
            i += 3;
        } else if (strcmp(argv[i], "--help") == 0 || strcmp(argv[i], "-h") == 0) {
            print_usage();
            return pid1_finish(is_pid1, cfg.once, 0);
        } else if (is_pid1 && argv[i][0] != '-') {
            /* Linux forwards unrecognized bare kernel cmdline tokens (e.g. quiet,
             * ro, lexlpar.once) into PID 1's argv; ignore them safely. */
            continue;
        } else {
            fprintf(stderr, "modeset_helper: unknown option '%s'\n", argv[i]);
            return pid1_finish(is_pid1, cfg.once, 2);
        }
    }

    int rc = 0;
    if (cfg.live) {
        log_live_pages();
        rc = 0;
    } else if (do_sim_mode) {
        rc = simulate_set_mode(arg_head, arg_w, arg_h);
    } else if (do_sim_detach) {
        rc = simulate_detach_head(arg_head);
    } else if (do_fb_mode) {
        rc = fb_set_mode(arg_head, arg_w, arg_h);
    } else {
        rc = cfg.sim ? simulate_mode(&cfg) : drm_mode(&cfg);
    }

    return pid1_finish(is_pid1, cfg.once, rc);
}
