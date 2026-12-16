/*
 * modeset_helper: DP 1.4 MST KMS helper for the headless LexLPAR appliance.
 *
 * Real path (inside the LexLPAR micro-VM with drm/amdgpu):
 *   1. Enumerates DRM connectors/CRTCs via raw DRM_IOCTL_MODE_* ioctls.
 *   2. For each connected downstream MST HDMI sink (up to 2), allocates a
 *      linear 32bpp XRGB8888 dumb scanout buffer, creates a framebuffer, and
 *      commits an atomic KMS modeset (connector CRTC_ID + CRTC MODE_ID/ACTIVE
 *      + primary plane FB_ID/CRTC_ID/SRC/CRTC rectangle). The amdgpu kernel
 *      driver performs DPCD AUX discovery, DP 1.4 MST VCPI allocation and
 *      DCN 3.1.4 CRTC stream enablement for the MST branch hub.
 *   3. Resolves the contiguous host-physical scanout base (pagemap PFN plus
 *      optional LEXLPAR_HOST_PHYS_BASE translation supplied by LexVM/LexLink)
 *      and publishes {headIdx,width,height,pitch,hostPhysBase} through
 *      /dev/lexlink0 (kernel/lpar.lxl).
 *   4. Sleeps in poll() on the DRM fd at 0% CPU waiting for DP hotplug events.
 *
 * Simulation path (host LexKernel/desktop E2E):
 *   modeset_helper --simulate --once
 * publishes two descriptors with LEXLINK_FLAG_ALLOC; kernel/lpar.lxl allocates
 * the synthetic linear scanout pages so LexDesk exercises the identical
 * LexLink hot-attach + WC mmap + dirty-tile composite path without a GPU.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

#include "lexlink_display.h"

#define DRM_IOCTL_BASE 'd'
#define DRM_IOWR(nr, type) _IOWR(DRM_IOCTL_BASE, nr, type)
#define DRM_IO(nr) _IO(DRM_IOCTL_BASE, nr)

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

#define DRM_IOCTL_MODE_GETRESOURCES DRM_IOWR(0xA0, struct drm_mode_card_res)
#define DRM_IOCTL_MODE_GETCRTC DRM_IOWR(0xA1, struct drm_mode_crtc)
#define DRM_IOCTL_MODE_SETCRTC DRM_IOWR(0xA2, struct drm_mode_crtc)
#define DRM_IOCTL_MODE_GETCONNECTOR DRM_IOWR(0xA7, struct drm_mode_get_connector)
#define DRM_IOCTL_MODE_GETPROPERTY DRM_IOWR(0xAA, struct drm_mode_get_property)
#define DRM_IOCTL_MODE_CREATE_DUMB DRM_IOWR(0xB2, struct drm_mode_create_dumb)
#define DRM_IOCTL_MODE_MAP_DUMB DRM_IOWR(0xB3, struct drm_mode_map_dumb)
#define DRM_IOCTL_MODE_ADDFB2 DRM_IOWR(0xB8, struct drm_mode_fb_cmd2)
#define DRM_IOCTL_MODE_OBJ_GETPROPERTIES DRM_IOWR(0xB9, struct drm_mode_obj_get_properties)
#define DRM_IOCTL_MODE_ATOMIC DRM_IOWR(0xBC, struct drm_mode_atomic)
#define DRM_IOCTL_MODE_CREATEPROPBLOB DRM_IOWR(0xBD, struct drm_mode_create_blob)
#define DRM_IOCTL_MODE_GETPLANE_RESOURCES DRM_IOWR(0xB5, struct drm_mode_get_plane_res)

#define DRM_MODE_CONNECTED 1
#define DRM_MODE_OBJECT_CRTC 0xccccccccu
#define DRM_MODE_OBJECT_CONNECTOR 0xc0c0c0c0u
#define DRM_MODE_OBJECT_PLANE 0xeeeeeeeeu
#define DRM_MODE_ATOMIC_ALLOW_MODESET 0x0400u
#define DRM_MODE_PLANE_TYPE_PRIMARY 1u
#define DRM_FORMAT_XRGB8888 0x34325258u

static void log_lexlink_descriptors(void) {
    int rfd = open(LEXLINK_DISPLAY_DEVICE, O_RDONLY);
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

static int publish_desc(int lfd, const struct lexlink_head_desc *d) {
    ssize_t n = write(lfd, d, sizeof(*d));
    if (n != (ssize_t)sizeof(*d)) {
        fprintf(stderr, "modeset_helper: write(/dev/lexlink0) failed errno=%d\n", errno);
        return -1;
    }
    return 0;
}

static int simulate_mode(int once) {
    int lfd = open(LEXLINK_DISPLAY_DEVICE, O_RDWR);
    if (lfd < 0) {
        fprintf(stderr, "modeset_helper: open(%s) failed errno=%d\n", LEXLINK_DISPLAY_DEVICE, errno);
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
    if (publish_desc(lfd, &d1) != 0 || publish_desc(lfd, &d2) != 0) {
        close(lfd);
        return 1;
    }
    printf("[modeset_helper] simulate DP1.4 MST: heads=1,2 640x400/480x320 flags=ALLOC\n");
    fflush(stdout);
    log_lexlink_descriptors();
    if (once) {
        /* Let LexDesk hot-attach + composite frames; then verify steady-state
         * physical frame usage does not grow between subsequent intervals. */
        log_live_pages();
        usleep(800000);
        log_live_pages();
        usleep(800000);
        log_live_pages();
        close(lfd);
        return 0;
    }
    log_live_pages();
    for (;;) {
        struct pollfd pfd = { .fd = lfd, .events = POLLIN };
        int pr = poll(&pfd, 1, -1);
        if (pr < 0 && errno != EINTR) break;
    }
    close(lfd);
    return 0;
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
    int found = -1;
    for (uint32_t i = 0; i < gp.count_props; i++) {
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

static uint64_t resolve_host_phys(void *va, size_t bytes) {
    (void)bytes;
    /* LexLPAR host-physical translation hook: guest RAM may be host-identity
     * (delta 0) or relocated by LexVM/LexLink via LEXLPAR_HOST_PHYS_BASE. */
    const char *base_env = getenv("LEXLPAR_HOST_PHYS_BASE");
    uint64_t delta = base_env ? strtoull(base_env, NULL, 0) : 0;
    uint64_t guest_phys = 0;
    int pm = open("/proc/self/pagemap", O_RDONLY);
    if (pm >= 0) {
        uint64_t off = ((uint64_t)(uintptr_t)va / 4096) * 8;
        uint64_t ent = 0;
        if (pread(pm, &ent, 8, (off_t)off) == 8 && (ent & (1ULL << 63))) {
            uint64_t pfn = ent & ((1ULL << 55) - 1);
            guest_phys = pfn * 4096ULL;
        }
        close(pm);
    }
    if (guest_phys == 0) guest_phys = (uint64_t)(uintptr_t)va;
    return guest_phys + delta;
}

static int find_primary_plane(int fd, uint32_t *plane_id_out, uint32_t *crtc_id_out) {
    struct drm_mode_get_plane_res pr;
    memset(&pr, 0, sizeof(pr));
    if (ioctl(fd, DRM_IOCTL_MODE_GETPLANE_RESOURCES, &pr) != 0 || pr.count_planes == 0) return -1;
    uint32_t n = pr.count_planes;
    uint32_t *planes = calloc(n, sizeof(uint32_t));
    if (!planes) return -1;
    pr.plane_id_ptr = (uint64_t)(uintptr_t)planes;
    if (ioctl(fd, DRM_IOCTL_MODE_GETPLANE_RESOURCES, &pr) != 0) { free(planes); return -1; }
    int rc = -1;
    for (uint32_t i = 0; i < n; i++) {
        uint64_t ptype = 0;
        if (obj_prop(fd, planes[i], DRM_MODE_OBJECT_PLANE, "type", NULL, &ptype) != 0) continue;
        if (ptype != DRM_MODE_PLANE_TYPE_PRIMARY) continue;
        uint64_t crtc = 0;
        if (obj_prop(fd, planes[i], DRM_MODE_OBJECT_PLANE, "CRTC_ID", NULL, &crtc) != 0) continue;
        *plane_id_out = planes[i];
        *crtc_id_out = (uint32_t)crtc;
        rc = 0;
        break;
    }
    free(planes);
    return rc;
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

static int drm_mode(int once) {
    int fd = open("/dev/dri/card0", O_RDWR);
    if (fd < 0) {
        fprintf(stderr, "modeset_helper: open(/dev/dri/card0) failed errno=%d (use --simulate)\n", errno);
        return 1;
    }
    int lfd = open(LEXLINK_DISPLAY_DEVICE, O_RDWR);
    if (lfd < 0) {
        fprintf(stderr, "modeset_helper: open(%s) failed errno=%d\n", LEXLINK_DISPLAY_DEVICE, errno);
        close(fd);
        return 1;
    }
    struct drm_mode_card_res res;
    memset(&res, 0, sizeof(res));
    if (ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &res) != 0) {
        fprintf(stderr, "modeset_helper: GETRESOURCES errno=%d\n", errno);
        close(lfd); close(fd); return 1;
    }
    uint32_t nc = res.count_connectors, nr = res.count_crtcs;
    if (nc == 0 || nr == 0) { close(lfd); close(fd); return 1; }
    uint32_t *conns = calloc(nc, sizeof(uint32_t));
    uint32_t *crtcs = calloc(nr, sizeof(uint32_t));
    res.connector_id_ptr = (uint64_t)(uintptr_t)conns;
    res.crtc_id_ptr = (uint64_t)(uintptr_t)crtcs;
    res.count_connectors = nc;
    res.count_crtcs = nr;
    if (ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &res) != 0) {
        free(conns); free(crtcs); close(lfd); close(fd); return 1;
    }
    int published = 0;
    for (uint32_t i = 0; i < nc && published < 2; i++) {
        struct drm_mode_get_connector gc;
        memset(&gc, 0, sizeof(gc));
        gc.connector_id = conns[i];
        if (ioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &gc) != 0) continue;
        if (gc.connection != DRM_MODE_CONNECTED || gc.count_modes == 0) continue;
        uint32_t nm = gc.count_modes;
        struct drm_mode_modeinfo *modes = calloc(nm, sizeof(*modes));
        if (!modes) continue;
        gc.modes_ptr = (uint64_t)(uintptr_t)modes;
        if (ioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &gc) != 0 || gc.count_modes == 0) {
            free(modes); continue;
        }
        struct drm_mode_modeinfo *mode = &modes[0];
        for (uint32_t m = 0; m < gc.count_modes; m++) {
            if (modes[m].type & (1u << 3)) { mode = &modes[m]; break; }
        }
        uint32_t width = mode->hdisplay, height = mode->vdisplay;
        struct drm_mode_create_dumb cd;
        memset(&cd, 0, sizeof(cd));
        cd.width = width; cd.height = height; cd.bpp = 32;
        if (ioctl(fd, DRM_IOCTL_MODE_CREATE_DUMB, &cd) != 0) {
            fprintf(stderr, "modeset_helper: CREATE_DUMB %ux%u errno=%d\n", width, height, errno);
            free(modes); continue;
        }
        struct drm_mode_map_dumb md;
        memset(&md, 0, sizeof(md));
        md.handle = cd.handle;
        if (ioctl(fd, DRM_IOCTL_MODE_MAP_DUMB, &md) != 0) {
            free(modes); continue;
        }
        void *map = mmap(NULL, cd.size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, (off_t)md.offset);
        if (map != MAP_FAILED) memset(map, 0, cd.size);
        struct drm_mode_fb_cmd2 fb;
        memset(&fb, 0, sizeof(fb));
        fb.width = width; fb.height = height;
        fb.pixel_format = DRM_FORMAT_XRGB8888;
        fb.handles[0] = cd.handle;
        fb.pitches[0] = cd.pitch;
        if (ioctl(fd, DRM_IOCTL_MODE_ADDFB2, &fb) != 0) {
            fprintf(stderr, "modeset_helper: ADDFB2 errno=%d\n", errno);
            free(modes); continue;
        }
        uint32_t plane_id = 0, plane_crtc = 0;
        if (find_primary_plane(fd, &plane_id, &plane_crtc) != 0) {
            free(modes); continue;
        }
        uint32_t crtc_id = plane_crtc;
        if (crtc_id == 0) crtc_id = crtcs[published % nr];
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
            free(modes); continue;
        }
        uint64_t phys = map == MAP_FAILED ? 0 : resolve_host_phys(map, cd.size);
        struct lexlink_head_desc d;
        memset(&d, 0, sizeof(d));
        d.head_idx = (uint32_t)head_idx;
        d.width = width; d.height = height; d.pitch = cd.pitch;
        d.host_phys_base = phys;
        d.flags = 0;
        if (publish_desc(lfd, &d) == 0) {
            printf("[modeset_helper] MST head=%d %ux%u pitch=%u phys=0x%llx\n",
                   head_idx, width, height, cd.pitch, (unsigned long long)phys);
            published++;
        }
        free(modes);
    }
    fflush(stdout);
    free(conns); free(crtcs);
    if (once) {
        close(lfd); close(fd);
        return published > 0 ? 0 : 1;
    }
    /* Steady state: 0% CPU, wake only on DRM hotplug/event. */
    for (;;) {
        struct pollfd pfd = { .fd = fd, .events = POLLIN };
        int pr = poll(&pfd, 1, -1);
        if (pr < 0 && errno != EINTR) break;
    }
    close(lfd); close(fd);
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
    log_lexlink_descriptors();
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
    log_lexlink_descriptors();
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

int main(int argc, char **argv) {
    int sim = 0, once = 0, live = 0;
    int do_sim_mode = 0, do_sim_detach = 0, do_fb_mode = 0;
    uint32_t arg_head = 0, arg_w = 0, arg_h = 0;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--simulate") == 0) sim = 1;
        else if (strcmp(argv[i], "--once") == 0) once = 1;
        else if (strcmp(argv[i], "--live-pages") == 0) live = 1;
        else if (strcmp(argv[i], "--simulate-mode") == 0) {
            if (i + 3 >= argc) {
                fprintf(stderr, "modeset_helper: --simulate-mode requires HEAD W H\n");
                return 2;
            }
            do_sim_mode = 1;
            arg_head = (uint32_t)strtoul(argv[i + 1], NULL, 0);
            arg_w = (uint32_t)strtoul(argv[i + 2], NULL, 0);
            arg_h = (uint32_t)strtoul(argv[i + 3], NULL, 0);
            i += 3;
        } else if (strcmp(argv[i], "--simulate-detach") == 0) {
            if (i + 1 >= argc) {
                fprintf(stderr, "modeset_helper: --simulate-detach requires HEAD\n");
                return 2;
            }
            do_sim_detach = 1;
            arg_head = (uint32_t)strtoul(argv[i + 1], NULL, 0);
            i += 1;
        } else if (strcmp(argv[i], "--fb-mode") == 0) {
            if (i + 3 >= argc) {
                fprintf(stderr, "modeset_helper: --fb-mode requires FB W H\n");
                return 2;
            }
            do_fb_mode = 1;
            arg_head = (uint32_t)strtoul(argv[i + 1], NULL, 0);
            arg_w = (uint32_t)strtoul(argv[i + 2], NULL, 0);
            arg_h = (uint32_t)strtoul(argv[i + 3], NULL, 0);
            i += 3;
        } else if (strcmp(argv[i], "--help") == 0) {
            printf("usage: modeset_helper [--simulate] [--once] [--live-pages]\n"
                   "                      [--simulate-mode HEAD W H] [--simulate-detach HEAD]\n"
                   "                      [--fb-mode FB W H]\n");
            return 0;
        }
    }
    if (live) { log_live_pages(); return 0; }
    if (do_sim_mode) return simulate_set_mode(arg_head, arg_w, arg_h);
    if (do_sim_detach) return simulate_detach_head(arg_head);
    if (do_fb_mode) return fb_set_mode(arg_head, arg_w, arg_h);
    return sim ? simulate_mode(once) : drm_mode(once);
}
