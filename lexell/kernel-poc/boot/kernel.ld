/* boot/kernel.ld -- Higher-half (-2 GiB) x86_64 ELF64 linker script */
OUTPUT_FORMAT(elf64-x86-64)
ENTRY(_start_bsp)

PHDRS {
    limine_reqs PT_LOAD FLAGS(6); /* RW- */
    text        PT_LOAD FLAGS(5); /* R-X */
    rodata      PT_LOAD FLAGS(4); /* R-- */
    data        PT_LOAD FLAGS(6); /* RW- */
}

SECTIONS {
    . = 0xffffffff80000000;

    .limine_requests : {
        KEEP(*(.limine_requests_start))
        KEEP(*(.limine_requests))
        KEEP(*(.limine_requests_end))
    } :limine_reqs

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
