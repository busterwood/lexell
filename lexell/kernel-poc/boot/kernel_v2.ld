/* boot/kernel_v2.ld -- Higher-half (-2 GiB + 32 MiB) live hot-swap ELF64 linker script */
OUTPUT_FORMAT(elf64-x86-64)
ENTRY(lxl_hotswap_enter)

PHDRS {
    hotswap_hdr PT_LOAD FLAGS(4); /* R-- */
    text        PT_LOAD FLAGS(5); /* R-X */
    rodata      PT_LOAD FLAGS(4); /* R-- */
    data        PT_LOAD FLAGS(6); /* RW- */
}

SECTIONS {
    . = 0xffffffff82000000;

    .hotswap_hdr : {
        KEEP(*(.hotswap_hdr))
    } :hotswap_hdr

    . = ALIGN(0x1000);
    .text : {
        *(.text .text.*)
    } :text

    . = ALIGN(0x1000);
    .rodata : {
        *(.rodata .rodata.*)
    } :rodata

    . = ALIGN(0x1000);
    .data : {
        *(.data .data.*)
    } :data

    . = ALIGN(0x1000);
    .bss : {
        *(COMMON)
        *(.bss .bss.*)
    } :data

    /DISCARD/ : {
        *(.eh_frame*)
        *(.note .note.*)
        *(.comment)
    }
}
