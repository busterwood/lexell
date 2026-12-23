/* userspace/driver_m2_vfio_test.c
 * Gate 27 (Driver M2): Intel VT-d IOMMU DMA Fencing + LexVFIO Ring-3 Driver Framework
 *   1. Read /proc/pci -> locate free NVMe controller (class=0x010802), assert msix=1, flr=1
 *   2. Claim via SYS_LEXELL_VFIO_CLAIM + SYS_LEXELL_SETUP_RINGS + SYS_LEXELL_VFIO_BIND_IRQ
 *   3. Ring-3 NVMe Identify Controller -> wait for LXL_CQE_IRQ with 0 syscalls -> verify "VFIO0001"
 *   4. Rogue DMA attack to unfenced phys 0x00200000 -> verify VT-d faultCount>=1, addr, sid
 *   5. Release -> fork() child claim (gen2=gen1+1) + init + SIGSEGV -> waitpid -> re-claim
 *      (gen3=gen2+1, flrCount>=2) -> re-run Identify Controller -> verify "VFIO0001" -> clean exit
 */
#include <errno.h>
#include <fcntl.h>
#include <sched.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

#define SYS_LEXELL_SETUP_RINGS      1450L
#define SYS_LEXELL_VFIO_CLAIM       1460L
#define SYS_LEXELL_VFIO_BIND_IRQ    1461L
#define SYS_LEXELL_VFIO_RELEASE     1462L
#define SYS_LEXELL_VFIO_POLL_FAULTS 1463L

#define LXL_CQE_F_IRQ (1U << 0)
#define CQ_RING_SIZE  256U
#define CQ_RING_MASK  255U

struct RingCtrlPage {
    volatile uint32_t sqTail;
    volatile uint32_t needWakeup;
    volatile uint32_t defaultPipeHandle;
    uint8_t pad0[52];

    volatile uint32_t sqHead;
    volatile uint32_t cqTail;
    uint8_t pad1[56];

    volatile uint32_t cqHead;
    uint8_t pad2[60];
};

struct CqEntry {
    uint64_t coroPtr;
    int32_t  result;
    uint32_t flags;
};

struct VfioDeviceInfo {
    uint64_t bar0_va;
    uint64_t bar0_size;
    uint64_t dma_va;
    uint64_t dma_iova;
    uint32_t dma_size;
    uint32_t handle;
    uint16_t bdf;
    uint16_t vendor_id;
    uint16_t device_id;
    uint16_t generation;
    uint32_t class_code;
    uint8_t  has_msix;
    uint8_t  has_flr;
    uint16_t domain_id;
    uint64_t bar0_mapped;
};

struct VfioFaultInfo {
    uint64_t fault_count;
    uint64_t last_fault_addr;
    uint64_t irq_count;
    uint32_t flr_count;
    uint16_t last_fault_sid;
    uint8_t  last_fault_reason;
    uint8_t  iommu_enabled;
};

_Static_assert(sizeof(struct VfioDeviceInfo) == 64, "VfioDeviceInfo size");
_Static_assert(offsetof(struct VfioDeviceInfo, handle) == 36, "handle offset");
_Static_assert(offsetof(struct VfioDeviceInfo, bdf) == 40, "bdf offset");
_Static_assert(offsetof(struct VfioDeviceInfo, generation) == 46, "generation offset");
_Static_assert(sizeof(struct VfioFaultInfo) == 32, "VfioFaultInfo size");
_Static_assert(offsetof(struct VfioFaultInfo, flr_count) == 24, "flr_count offset");
_Static_assert(offsetof(struct VfioFaultInfo, last_fault_sid) == 28, "last_fault_sid offset");

static inline uint32_t mmio_r32(uint64_t addr) {
    return *(volatile uint32_t *)(uintptr_t)addr;
}

static inline void mmio_w32(uint64_t addr, uint32_t v) {
    *(volatile uint32_t *)(uintptr_t)addr = v;
}

static inline void mmio_w64(uint64_t addr, uint64_t v) {
    mmio_w32(addr, (uint32_t)(v & 0xffffffffULL));
    mmio_w32(addr + 4, (uint32_t)(v >> 32));
}

static int nvme_init_ctrl(const struct VfioDeviceInfo *info, uint32_t *dstrd_bytes_out) {
    uint64_t bar0 = info->bar0_va;
    uint32_t cap_hi = mmio_r32(bar0 + 0x04);
    uint32_t dstrd = cap_hi & 0x0fU;
    *dstrd_bytes_out = 4U << dstrd;

    /* Disable controller and wait CSTS.RDY == 0 */
    mmio_w32(bar0 + 0x14, 0);
    for (int i = 0; i < 10000000; i++) {
        if ((mmio_r32(bar0 + 0x1c) & 1U) == 0) {
            break;
        }
        __builtin_ia32_pause();
    }
    if ((mmio_r32(bar0 + 0x1c) & 1U) != 0) {
        return -1;
    }

    memset((void *)(uintptr_t)info->dma_va, 0, 16384);
    /* AQA: 64-entry ASQ + 64-entry ACQ */
    mmio_w32(bar0 + 0x24, (63U << 16) | 63U);
    /* ASQ = IOVA + 0x0000, ACQ = IOVA + 0x1000 */
    mmio_w64(bar0 + 0x28, info->dma_iova + 0x0000ULL);
    mmio_w64(bar0 + 0x30, info->dma_iova + 0x1000ULL);
    /* CC: IOCQES=4, IOSQES=6, EN=1 */
    mmio_w32(bar0 + 0x14, (4U << 20) | (6U << 16) | 1U);

    for (int i = 0; i < 10000000; i++) {
        if ((mmio_r32(bar0 + 0x1c) & 1U) != 0) {
            return 0;
        }
        __builtin_ia32_pause();
    }
    return -2;
}

static void submit_admin_identify(
    const struct VfioDeviceInfo *info,
    uint32_t sq_idx,
    uint16_t cid,
    uint64_t prp1
) {
    volatile uint32_t *sq = (volatile uint32_t *)(uintptr_t)(info->dma_va + (uint64_t)sq_idx * 64ULL);
    for (int i = 0; i < 16; i++) {
        sq[i] = 0;
    }
    sq[6] = (uint32_t)(prp1 & 0xffffffffULL);
    sq[7] = (uint32_t)(prp1 >> 32);
    sq[10] = 1U; /* CNS = 1: Identify Controller */
    __atomic_store_n(&sq[0], 0x06U | ((uint32_t)cid << 16), __ATOMIC_RELEASE);
    mmio_w32(info->bar0_va + 0x1000ULL, sq_idx + 1U);
}

static int run_identify_and_verify(
    const struct VfioDeviceInfo *info,
    struct RingCtrlPage *ctrl,
    struct CqEntry *cq_ring,
    uint64_t expected_cookie,
    uint32_t dstrd_bytes
) {
    /* Drain any stale CQEs before submitting */
    uint32_t tail = __atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE);
    __atomic_store_n(&ctrl->cqHead, tail, __ATOMIC_RELEASE);

    memset((void *)(uintptr_t)(info->dma_va + 0x2000ULL), 0, 4096);
    submit_admin_identify(info, 0, 0x0011, info->dma_iova + 0x2000ULL);

    /* Wait for hardware MSI-X to arrive in lexring CQ with 0 syscalls */
    int got_irq = 0;
    for (int tries = 0; tries < 50000000; tries++) {
        uint32_t cur_tail = __atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE);
        uint32_t cur_head = ctrl->cqHead;
        if (cur_head != cur_tail) {
            struct CqEntry cqe = cq_ring[cur_head & CQ_RING_MASK];
            __atomic_store_n(&ctrl->cqHead, cur_head + 1U, __ATOMIC_RELEASE);
            if ((cqe.flags & LXL_CQE_F_IRQ) != 0 && cqe.coroPtr == expected_cookie &&
                (uint32_t)cqe.result == info->handle) {
                got_irq = 1;
                break;
            }
        }
        __builtin_ia32_pause();
    }
    if (!got_irq) {
        printf("[driver_m2] FAIL: timed out waiting for LXL_CQE_IRQ (cookie=0x%llx)\n",
               (unsigned long long)expected_cookie);
        return -1;
    }

    /* Verify NVMe Admin CQ entry 0 status == 0 and ring CQ doorbell */
    volatile uint32_t *acq = (volatile uint32_t *)(uintptr_t)(info->dma_va + 0x1000ULL);
    uint32_t dw3 = __atomic_load_n(&acq[3], __ATOMIC_ACQUIRE);
    if (((dw3 >> 16) & 1U) != 1U || (dw3 >> 17) != 0U) {
        printf("[driver_m2] FAIL: NVMe Identify ACQ dw3=0x%08x\n", dw3);
        return -2;
    }
    mmio_w32(info->bar0_va + 0x1000ULL + dstrd_bytes, 1U);

    /* Check Serial Number (bytes 4..23) contains "VFIO0001" */
    const char *id_bytes = (const char *)(uintptr_t)(info->dma_va + 0x2000ULL);
    char sn[21];
    memcpy(sn, id_bytes + 4, 20);
    sn[20] = '\0';
    if (strstr(sn, "VFIO0001") == NULL) {
        printf("[driver_m2] FAIL: Identify SN='%s' does not contain 'VFIO0001'\n", sn);
        return -3;
    }
    printf("[driver_m2 @ core 0] Ring-3 NVMe Identify verified SN='%.20s' via LXL_CQE_IRQ (0 syscalls)\n", sn);
    return 0;
}

static int find_free_nvme(uint32_t *bdf_arg_out, uint16_t *sid_out) {
    int fd = open("/proc/pci", O_RDONLY);
    if (fd < 0) {
        printf("[driver_m2] FAIL: open(/proc/pci) errno=%d\n", errno);
        return -1;
    }
    char buf[2048];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) {
        printf("[driver_m2] FAIL: read(/proc/pci) n=%ld\n", (long)n);
        return -1;
    }
    buf[n] = '\0';
    printf("[driver_m2 @ core 0] /proc/pci:\n%s", buf);

    char *line = buf;
    while (line && *line) {
        char *nl = strchr(line, '\n');
        if (nl) *nl = '\0';
        if (strstr(line, "class=0x010802") && strstr(line, "owner=free")) {
            unsigned int bus = 0, dev = 0, func = 0;
            if (sscanf(line, "bdf=%x:%x.%x", &bus, &dev, &func) == 3) {
                if (!strstr(line, "msix=1") || !strstr(line, "flr=1")) {
                    printf("[driver_m2] FAIL: free NVMe missing msix=1 or flr=1: %s\n", line);
                    return -1;
                }
                *bdf_arg_out = ((bus & 0xffU) << 16) | ((dev & 0xffU) << 8) | (func & 0xffU);
                *sid_out     = (uint16_t)(((bus & 0xffU) << 8) | ((dev & 0x1fU) << 3) | (func & 0x07U));
                return 0;
            }
        }
        line = nl ? (nl + 1) : NULL;
    }
    printf("[driver_m2] FAIL: no free class=0x010802 device in /proc/pci\n");
    return -1;
}

int main(void) {
    uint32_t claim_bdf = 0;
    uint16_t nvme1_sid = 0;
    if (find_free_nvme(&claim_bdf, &nvme1_sid) != 0) {
        return 1;
    }

    struct VfioDeviceInfo info1;
    memset(&info1, 0, sizeof(info1));
    long h1 = syscall(SYS_LEXELL_VFIO_CLAIM, (long)claim_bdf, (long)&info1, 0L);
    if (h1 < 0) {
        printf("[driver_m2] FAIL: SYS_LEXELL_VFIO_CLAIM errno=%d\n", errno);
        return 1;
    }
    if (info1.bdf != nvme1_sid || info1.has_msix != 1 || info1.has_flr != 1 ||
        info1.bar0_va != 0x630000000000ULL || info1.dma_va != 0x620000000000ULL ||
        info1.dma_iova != 0x10000000ULL) {
        printf("[driver_m2] FAIL: unexpected VfioDeviceInfo fields\n");
        return 1;
    }
    uint16_t gen1 = info1.generation;

    long ring_va = syscall(SYS_LEXELL_SETUP_RINGS);
    if (ring_va < 0) {
        printf("[driver_m2] FAIL: SYS_LEXELL_SETUP_RINGS errno=%d\n", errno);
        return 1;
    }
    struct RingCtrlPage *ctrl = (struct RingCtrlPage *)(uintptr_t)ring_va;
    struct CqEntry *cq_ring   = (struct CqEntry *)(uintptr_t)(ring_va + 0x2000UL);

    if (syscall(SYS_LEXELL_VFIO_BIND_IRQ, (long)info1.handle, 0L, 0x7777L) != 0) {
        printf("[driver_m2] FAIL: SYS_LEXELL_VFIO_BIND_IRQ errno=%d\n", errno);
        return 1;
    }

    uint32_t dstrd_bytes = 4;
    if (nvme_init_ctrl(&info1, &dstrd_bytes) != 0) {
        printf("[driver_m2] FAIL: nvme_init_ctrl(1) failed\n");
        return 1;
    }
    if (run_identify_and_verify(&info1, ctrl, cq_ring, 0x7777ULL, dstrd_bytes) != 0) {
        return 1;
    }

    /* 4. Rogue DMA attack to unfenced physical address 0x0020_0000 */
    submit_admin_identify(&info1, 1, 0x0022, 0x00200000ULL);
    struct VfioFaultInfo fi;
    memset(&fi, 0, sizeof(fi));
    for (int i = 0; i < 200; i++) {
        if (syscall(SYS_LEXELL_VFIO_POLL_FAULTS, (long)&fi) != 0) {
            printf("[driver_m2] FAIL: SYS_LEXELL_VFIO_POLL_FAULTS errno=%d\n", errno);
            return 1;
        }
        if (fi.fault_count >= 1) {
            break;
        }
        sched_yield();
    }
    /* QEMU 11.1.3 amd_iommu.c amdvi_log_pagetab_error() leaves evt[1]=0 for IO_PAGE_FAULT (reason=0x02) */
    int addr_ok = (fi.last_fault_addr == 0x00200000ULL) ||
                  (fi.last_fault_reason == 0x02 && fi.last_fault_addr == 0ULL);
    if (fi.fault_count < 1 || !addr_ok || fi.last_fault_sid != nvme1_sid) {
        printf("[driver_m2] FAIL: IOMMU rogue DMA check failed: count=%llu addr=0x%llx reason=0x%02x sid=0x%x (expected sid=0x%x)\n",
               (unsigned long long)fi.fault_count, (unsigned long long)fi.last_fault_addr,
               fi.last_fault_reason, fi.last_fault_sid, nvme1_sid);
        return 1;
    }
    printf("[driver_m2 @ core 0] VT-d blocked rogue DMA: faults=%llu addr=0x%llx sid=0x%04x reason=0x%02x\n",
           (unsigned long long)fi.fault_count, (unsigned long long)fi.last_fault_addr,
           fi.last_fault_sid, fi.last_fault_reason);

    /* 5. Release -> fork() child claim + init + SIGSEGV -> waitpid -> re-claim + FLR + Identify */
    if (syscall(SYS_LEXELL_VFIO_RELEASE, (long)info1.handle, (long)&fi) != 0) {
        printf("[driver_m2] FAIL: SYS_LEXELL_VFIO_RELEASE(1) errno=%d\n", errno);
        return 1;
    }

    pid_t pid = fork();
    if (pid < 0) {
        printf("[driver_m2] FAIL: fork() errno=%d\n", errno);
        return 1;
    }
    if (pid == 0) {
        struct VfioDeviceInfo info2;
        memset(&info2, 0, sizeof(info2));
        long h2 = syscall(SYS_LEXELL_VFIO_CLAIM, (long)claim_bdf, (long)&info2, 0L);
        if (h2 < 0 || info2.generation != (uint16_t)(gen1 + 1U)) {
            _exit(2);
        }
        uint32_t child_dstrd = 4;
        if (nvme_init_ctrl(&info2, &child_dstrd) != 0) {
            _exit(3);
        }
        /* Deliberately crash Ring-3 driver with SIGSEGV */
        *(volatile int *)0 = 1;
        _exit(4);
    }

    int wstatus = 0;
    if (waitpid(pid, &wstatus, 0) != pid) {
        printf("[driver_m2] FAIL: waitpid errno=%d\n", errno);
        return 1;
    }
    if (!WIFSIGNALED(wstatus) || WTERMSIG(wstatus) != 11) {
        printf("[driver_m2] FAIL: expected child SIGSEGV(11), got wstatus=0x%x\n", wstatus);
        return 1;
    }

    struct VfioDeviceInfo info3;
    memset(&info3, 0, sizeof(info3));
    long h3 = syscall(SYS_LEXELL_VFIO_CLAIM, (long)claim_bdf, (long)&info3, 0L);
    if (h3 < 0) {
        printf("[driver_m2] FAIL: re-claim after child SIGSEGV failed errno=%d\n", errno);
        return 1;
    }
    uint16_t gen2 = (uint16_t)(gen1 + 1U);
    if (info3.generation != (uint16_t)(gen2 + 1U)) {
        printf("[driver_m2] FAIL: expected gen3=%u, got %u\n", (unsigned)(gen2 + 1U), info3.generation);
        return 1;
    }
    if (syscall(SYS_LEXELL_VFIO_POLL_FAULTS, (long)&fi) != 0 || fi.flr_count < 2) {
        printf("[driver_m2] FAIL: expected flr_count >= 2, got %u\n", fi.flr_count);
        return 1;
    }
    if (syscall(SYS_LEXELL_VFIO_BIND_IRQ, (long)info3.handle, 0L, 0x8888L) != 0) {
        printf("[driver_m2] FAIL: SYS_LEXELL_VFIO_BIND_IRQ(3) errno=%d\n", errno);
        return 1;
    }
    if (nvme_init_ctrl(&info3, &dstrd_bytes) != 0) {
        printf("[driver_m2] FAIL: nvme_init_ctrl(3) after FLR failed\n");
        return 1;
    }
    if (run_identify_and_verify(&info3, ctrl, cq_ring, 0x8888ULL, dstrd_bytes) != 0) {
        return 1;
    }
    if (syscall(SYS_LEXELL_VFIO_RELEASE, (long)info3.handle, (long)&fi) != 0) {
        printf("[driver_m2] FAIL: SYS_LEXELL_VFIO_RELEASE(3) errno=%d\n", errno);
        return 1;
    }

    printf("[driver_m2 @ core 0] gen1=%u gen2=%u gen3=%u flr_count=%u irq_count=%llu\n",
           gen1, gen2, info3.generation, fi.flr_count, (unsigned long long)fi.irq_count);
    printf("DRIVER_M2_GATE27_PASS\n");
    return 0;
}
