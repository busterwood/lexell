/* userspace/scsi_cdb.h -- SCSI READ/WRITE CDB builder (10/16-byte selection).
 * Shared by xhci_drv and host-side boundary tests. */
#ifndef LEXELL_SCSI_CDB_H
#define LEXELL_SCSI_CDB_H

#include <stdint.h>
#include <string.h>

static inline uint8_t scsi_build_rw_cdb(uint8_t op_read, uint64_t lba, uint32_t blocks, uint32_t sector_size, uint8_t cdb[16]) {
    (void)sector_size;
    memset(cdb, 0, 16U);
    int fits10 = (lba <= 0xffffffffULL) && (blocks <= 0xffffU) &&
                 (blocks > 0U) && ((uint64_t)(blocks - 1U) <= (0xffffffffULL - lba));
    if (fits10) {
        uint32_t l = (uint32_t)lba;
        cdb[0] = op_read ? 0x28U : 0x2aU; /* READ(10)/WRITE(10) */
        cdb[2] = (uint8_t)((l >> 24) & 0xffU);
        cdb[3] = (uint8_t)((l >> 16) & 0xffU);
        cdb[4] = (uint8_t)((l >> 8) & 0xffU);
        cdb[5] = (uint8_t)(l & 0xffU);
        cdb[7] = (uint8_t)((blocks >> 8) & 0xffU);
        cdb[8] = (uint8_t)(blocks & 0xffU);
        return 10U;
    }
    cdb[0] = op_read ? 0x88U : 0x8aU; /* READ(16)/WRITE(16) */
    for (int b = 0; b < 8; b++) cdb[2 + b] = (uint8_t)((lba >> (56 - b * 8)) & 0xffU);
    for (int b = 0; b < 4; b++) cdb[10 + b] = (uint8_t)(((uint64_t)blocks >> (24 - b * 8)) & 0xffU);
    return 16U;
}

#endif
