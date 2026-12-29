OUTPUT_FORMAT(elf64-x86-64)
ENTRY(_start)

PHDRS {
    requests PT_LOAD FLAGS(6); /* Limine writes base revision and MP responses. */
    text     PT_LOAD FLAGS(5);
    rodata   PT_LOAD FLAGS(4);
    bss      PT_LOAD FLAGS(6);
}

SECTIONS {
    . = 0xffffffff80000000;
    .limine_requests : { KEEP(*(.limine_requests)) } :requests
    .text ALIGN(0x1000) : { *(.text .text.*) } :text
    .rodata ALIGN(0x1000) : { *(.rodata .rodata.*) } :rodata
    .bss ALIGN(0x1000) (NOLOAD) : { *(.bss .bss.*) } :bss
    /DISCARD/ : { *(.comment) *(.note .note.*) *(.eh_frame*) }
}
