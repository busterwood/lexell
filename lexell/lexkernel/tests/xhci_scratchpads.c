/* Host regression: musl-gcc -O2 tests/xhci_scratchpads.c -o /tmp/test-sp */
#include <assert.h>
#define main xhci_driver_main
#include "../userspace/xhci_drv.c"
#undef main

int main(void) {
    static _Alignas(4096) uint64_t arena[524288 / 8];
    struct xhci_ctrl xc = {0};
    xc.info.dma_va = (uintptr_t)arena;
    xc.info.dma_iova = 0x10000000;
    xc.info.dma_size = sizeof(arena);
    assert(scratchpad_count(0x10000000U) == 2); /* previously decoded as 64 */
    assert(scratchpad_count(2U << 21) == 64);
    assert(scratchpad_count((11U << 27) | (1U << 21)) == 43); /* Dell 34-buffer class */
    assert(scratchpad_count(1U << 26) == 0);
    assert(scratchpad_count(0xffffffffU) == 1023);
    /* Dell raw 0x10200000: corrected decode=34, legacy decode=65. */
    assert(scratchpad_count(0x10200000U) == 34);
    assert(scratchpad_count_legacy(0x10200000U) == 65);
    assert(MAX_SP_SUPPORTED == 112);
    assert((sizeof(arena) - DMA_OFF_SP_BASE) / SP_PAGE_BYTES == MAX_SP_SUPPORTED);
    for (unsigned n = 0; n <= MAX_SP_SUPPORTED + 1; ++n) {
        memset(arena, 0, sizeof(arena));
        xc.max_slots = MAX_SLOTS_SUPPORTED;
        int rc = setup_scratchpads(&xc, n, 1);
        if (!n || n > MAX_SP_SUPPORTED) {
            assert((rc == 0) == (n == 0));
            assert(!arena[0] && xc.max_slots == MAX_SLOTS_SUPPORTED);
            continue;
        }
        assert(rc == 0 && xc.max_slots == MAX_SLOTS_SUPPORTED);
        assert(arena[0] == 0x10000800);
        for (unsigned i = 0; i < n; ++i)
            assert(arena[0x800 / 8 + i] == 0x10000000 + DMA_OFF_SP_BASE + i * 4096);
        if (n < 256) assert(!arena[0x800 / 8 + n]);
    }
    /* Dell Latitude 5590 class: allocate the 65-page conservative hedge
     * (correct HCSPARAMS2 decode 34, historical swap decode 65). */
    memset(arena, 0, sizeof(arena));
    xc.max_slots = MAX_SLOTS_SUPPORTED;
    assert(setup_scratchpads(&xc, 65, 1) == 0 && xc.max_slots == MAX_SLOTS_SUPPORTED);
    assert(arena[0x800 / 8 + 64] == 0x10000000 + DMA_OFF_SP_BASE + 64 * 4096);
    xc.max_slots = 3;
    assert(setup_scratchpads(&xc, 2, 2) < 0);
    assert(setup_scratchpads(&xc, MAX_SP_SUPPORTED + 1, 1) < 0);
    assert(setup_scratchpads(&xc, 2, 1) == 0 && xc.max_slots == 3);
    /* A legacy 64 KiB arena cannot hold scratchpads and must fail closed. */
    xc.info.dma_size = 65536U;
    assert(setup_scratchpads(&xc, 1, 1) < 0);
    xc.info.dma_size = sizeof(arena);
    /* Every scratchpad page stays inside the DMA arena and disjoint. */
    for (unsigned i = 0; i < 65; ++i) {
        uint64_t iova = arena[0x800 / 8 + i] - 0x10000000;
        assert(iova >= DMA_OFF_SP_BASE && iova + 4096 <= sizeof(arena));
    }
    puts("PASS xHCI scratchpad decoding and DMA layout (up to 112 pages)");
}
