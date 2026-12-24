/* boot/boot.S -- Freestanding x86_64 Limine dynamic N-core (up to 255) bootstrap for LexellKernel */
.intel_syntax noprefix

.extern bspMain
.extern ap1Main
.extern isr_apic_timer
.extern isr_ipi_wake
.extern isr_virtio_blk
.extern isr_nvme_irq
.extern isr_vfio_irq
.extern isr_vfio_irq1
.extern isr_vfio_irq2
.extern isr_vfio_irq3
.extern isr_vfio_irq4
.extern isr_vfio_irq5
.extern isr_vfio_irq6
.extern isr_vfio_irq7
.extern isr_i8042
.extern onUserFault
.extern lex_vvar_page
.extern lex_vdso_page

/* CoreLocal & SavedRegs/Tcb offsets for Ring-3 exception isolation (must match trap.S & tcb.lxl) */
.equ CL_KERNEL_RSP,    8
.equ CL_ACTIVE_TCB,    16
.equ CL_TX_RING_PTR,   48
.equ CL_RX_RING_PTR,   56
.equ CL_FPU_POOL_PTR,        72
.equ CL_ACTIVE_IDX,          142
.equ CL_BOOT_CORE_ID,        143
.equ CL_SCHEMA_VERSION,      144
.equ CL_IN_RECOVERY,         148
.equ CL_LAST_SYSCALL_NO,     152
.equ CL_SOFT_TRAP_MSG_PTR,   160
.equ CL_SOFT_TRAP_MSG_LEN,   168
.equ CL_SOFT_TRAP_WHERE_PTR, 176
.equ CL_IDT_VADDR,           184
.equ CL_HOTSWAP_ENTER_RIP,   192
.equ CL_HOTSWAP_SYSCALL_RIP, 200
.equ CL_HOTSWAP_TIMER_RIP,   208
.equ CL_HOTSWAP_BLK_RIP,     216
.equ CL_HOTSWAP_UPDATE_IDT,  224
.equ CL_TCBS_PHYS,           312
.equ CL_SOCKETS_PHYS,        320
.equ CL_VFS_NODES_PHYS,      328
.equ CL_PEER_TABLE_VA,       336
.equ CL_IN_USER_MODE,        424
.equ PEER_TABLE_STRIDE,      24576
.equ TCB_SLAB_BYTES,         0x80000
.equ SOCK_SLAB_BYTES,        0x10000
.equ VFS_SLAB_BYTES,         0x10000
.equ FPU_SLAB_BYTES,         0x40000
.equ SLAB_PER_CORE,          0xe0000

.equ REG_RAX,          0
.equ REG_RBX,          8
.equ REG_RCX,          16
.equ REG_RDX,          24
.equ REG_RSI,          32
.equ REG_RDI,          40
.equ REG_RBP,          48
.equ REG_R8,           56
.equ REG_R9,           64
.equ REG_R10,          72
.equ REG_R11,          80
.equ REG_R12,          88
.equ REG_R13,          96
.equ REG_R14,          104
.equ REG_R15,          112
.equ REG_RIP,          120
.equ REG_RSP,          128
.equ REG_RFLAGS,       136
.equ TCB_ENTRY_MODE,   160

/* =========================================================================
 * 1. LIMINE BOOT PROTOCOL REQUESTS (Base Revision 3)
 * ========================================================================= */
.section .limine_requests_start, "a", @progbits
    .quad 0xf6b8f4b39de7d1ae, 0xfab91a6940fcb9cf
    .quad 0x785c6ed015d3e316, 0x181e920a7852b9d9

.section .limine_requests, "aw", @progbits
    .align 8
limine_base_rev:
    .quad 0xf9562b2d5c95a6c8, 0x6a7b384944536bdc
    .quad 3

    /* Higher-Half Direct Map (HHDM) Request */
    .align 8
limine_hhdm_req:
    .quad 0xc7b1dd30df4c8b88, 0x0a82e883a194f07b
    .quad 0x48dcf1cb8ad2b852, 0x63984e959a98244b
    .quad 0
limine_hhdm_resp:
    .quad 0

    /* Memory Map Request */
    .align 8
limine_memmap_req:
    .quad 0xc7b1dd30df4c8b88, 0x0a82e883a194f07b
    .quad 0x67cf3d9d378a806f, 0xe304acdfc50c3c62
    .quad 0
limine_memmap_resp:
    .quad 0

    /* Boot Modules Request (carries hello_wc_musl.elf & lexell_ring_worker.elf) */
    .align 8
limine_module_req:
    .quad 0xc7b1dd30df4c8b88, 0x0a82e883a194f07b
    .quad 0x3e7e279702be32af, 0xca1c4f3bd1280cee
    .quad 0
limine_module_resp:
    .quad 0

    /* SMP Multi-Processor Request (flags = 1 -> enable x2APIC if supported) */
    .align 8
limine_smp_req:
    .quad 0xc7b1dd30df4c8b88, 0x0a82e883a194f07b
    .quad 0x95a67b819a1b857e, 0xa0b61b723b6a73e0
    .quad 0
limine_smp_resp:
    .quad 0
    .quad 1

    /* Framebuffer Request */
    .align 8
limine_fb_req:
    .quad 0xc7b1dd30df4c8b88, 0x0a82e883a194f07b
    .quad 0x9d5827dcd881dd75, 0xa3148604f6fab11b
    .quad 0
limine_fb_resp:
    .quad 0

    /* RSDP Request */
    .align 8
limine_rsdp_req:
    .quad 0xc7b1dd30df4c8b88, 0x0a82e883a194f07b
    .quad 0xc5e77b6b397e7b43, 0x27637845accdcf3c
    .quad 0
limine_rsdp_resp:
    .quad 0

.section .limine_requests_end, "a", @progbits
    .quad 0xadc0e0531bb10d03, 0x9572709f31764c62

/* =========================================================================
 * 2. GDT TEMPLATE & SHARED IDTR (Copied per-core into dynamic 256 KiB arenas)
 *    0x08 = Kernel Code, 0x10 = Kernel Data, 0x18 = User Data, 0x20 = User Code
 * ========================================================================= */
.section .data
.align 16
gdt_template:
    .quad 0x0000000000000000 /* 0x00: Null */
    .quad 0x00af9a000000ffff /* 0x08: Kernel 64-bit Code */
    .quad 0x00cf92000000ffff /* 0x10: Kernel Data */
    .quad 0x00cff2000000ffff /* 0x18: User Data   (RPL 3 -> 0x1b) */
    .quad 0x00affa000000ffff /* 0x20: User 64-bit Code (RPL 3 -> 0x23) */
    .quad 0, 0               /* 0x28: 16-byte TSS descriptor */

.align 16
idtr_shared:
    .word (256 * 16 - 1)
    .quad idt_table

/* =========================================================================
 * 3. BSS: TINY 4 KiB PRE-CARVE BOOT STACK, BootInfo (256 B), SHARED IDT
 * ========================================================================= */
.section .bss
.align 4096
boot_stack_bottom:
    .skip 4096
boot_stack_top:

/* BootInfo handoff struct populated from Limine pointers before calling bspMain */
.align 64
.global KernelBootInfo
KernelBootInfo:
    .skip 512

.align 4096
idt_table:
    .skip (256 * 16)

.align 64
boot_apic_ids:
    .skip 1024

/* =========================================================================
 * 4. BOOT HELPERS & ENTRY POINTS
 * ========================================================================= */
.section .text

install_tss:
    mov qword ptr [rdi + 4], rdx        /* tss.rsp0 = core_stack_top */
    mov word ptr  [rdi + 102], 104      /* iopb_offset = sizeof(TSS) */
    mov rax, rdi
    mov word ptr  [rsi + 0], 103
    mov word ptr  [rsi + 2], ax
    shr rax, 16
    mov byte ptr  [rsi + 4], al
    mov byte ptr  [rsi + 5], 0x89       /* Present=1, 64-bit Available TSS */
    mov byte ptr  [rsi + 6], 0x00
    mov byte ptr  [rsi + 7], ah
    shr rax, 16
    mov dword ptr [rsi + 8], eax
    mov dword ptr [rsi + 12], 0
    ret

set_idt_gate:
    shl rdi, 4
    lea rdx, [rip + idt_table]
    add rdx, rdi
    mov rax, rsi
    mov word ptr  [rdx + 0], ax
    mov word ptr  [rdx + 2], 0x08       /* Kernel CS */
    mov byte ptr  [rdx + 4], 0          /* IST = 0 (single per-core stack) */
    mov byte ptr  [rdx + 5], 0x8e       /* Present, Ring 0, 64-bit Interrupt Gate */
    shr rax, 16
    mov word ptr  [rdx + 6], ax
    shr rax, 16
    mov dword ptr [rdx + 8], eax
    mov dword ptr [rdx + 12], 0
    ret

/* rdi = &gdtr, rsi = &CoreNLocal, rdx = core_stack_top */
load_cpu_features_and_gs:
    lgdt [rdi]
    push 0x08
    lea rax, [rip + .Lreload_cs]
    push rax
    retfq
.Lreload_cs:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    xor ax, ax
    mov fs, ax
    mov gs, ax
    mov ax, 0x28
    ltr ax
    lidt [rip + idtr_shared]

    /* Record kernelRsp at CoreLocal + 8, activeIdx = 0xff, and idtVaddr before cpuid/rdmsr clobber rdx */
    mov qword ptr [rsi + 8], rdx
    mov byte ptr  [rsi + CL_ACTIVE_IDX], 0xff
    lea rax, [rip + idt_table]
    mov qword ptr [rsi + CL_IDT_VADDR], rax

    /* Enable SSE/XMM for Ring-3 payloads (kernel uses -mgeneral-regs-only, 0 XMM) */
    mov rax, cr0
    and rax, ~((1 << 2) | (1 << 3))
    or  rax, ((1 << 1) | (1 << 5))
    mov cr0, rax

    mov rax, cr4
    or  rax, ((1 << 9) | (1 << 10))
    mov cr4, rax

    /* Probe CPUID leaves & enable CR4.FSGSBASE, CR4.PGE, CR4.SMEP, CR4.UMIP, CR4.OSXSAVE, CR4.PCID */
    push rbx
    xor eax, eax
    cpuid
    mov r8d, eax                        /* r8d = max basic CPUID leaf */
    xor r9d, r9d                        /* r9d = saved CPUID.1:ECX */
    cmp r8d, 1
    jb .Lskip_leaf1_cr4
    mov eax, 1
    xor ecx, ecx
    cpuid
    mov r9d, ecx
    test edx, (1 << 13)                 /* PGE */
    jz .Lskip_pge_cr4
    mov rax, cr4
    or  rax, (1 << 7)
    mov cr4, rax
.Lskip_pge_cr4:
    test r9d, (1 << 26)                 /* OSXSAVE */
    jz .Lskip_xsave
    mov rax, cr4
    or  rax, (1 << 18)
    mov cr4, rax
    mov eax, 0x0d
    xor ecx, ecx
    cpuid
    mov r10d, eax
    and r10d, 0xe4
    cmp r10d, 0xe4
    jne .Lxcr0_avx_only
    cmp ecx, 4096
    ja  .Lxcr0_avx_only
    and eax, 0xe7
    jmp .Lxcr0_set
.Lxcr0_avx_only:
    and eax, 7
.Lxcr0_set:
    or  eax, 3
    xor edx, edx
    xor ecx, ecx
    xsetbv
.Lskip_xsave:
.Lskip_leaf1_cr4:
    cmp r8d, 7
    jb .Lskip_leaf7_cr4
    mov eax, 7
    xor ecx, ecx
    cpuid
    mov r10d, edx                       /* save CPUID.7.0:EDX (bit 15 = Hybrid) */
    mov rax, cr4
    test ebx, 1                         /* FSGSBASE (bit 16) */
    jz .Lno_fsgsbase_bit
    or  rax, (1 << 16)
.Lno_fsgsbase_bit:
    test ebx, (1 << 7)                  /* SMEP (bit 20) */
    jz .Lno_smep_bit
    or  rax, (1 << 20)
.Lno_smep_bit:
    test ecx, (1 << 2)                  /* UMIP (bit 11) */
    jz .Lno_umip_bit
    or  rax, (1 << 11)
.Lno_umip_bit:
    mov cr4, rax
    /* Probe Intel Hybrid core type (CPUID 0x1A EAX[31:24]: 0x40=P-core, 0x20=E-core) -> CoreLocal.coreType (+253) */
    test r10d, (1 << 15)
    jz .Lskip_leaf7_cr4
    cmp r8d, 0x1a
    jb .Lskip_leaf7_cr4
    mov eax, 0x1a
    xor ecx, ecx
    cpuid
    shr eax, 24
    mov byte ptr [rsi + 253], al
.Lskip_leaf7_cr4:
    /* Enable CR4.PCID (bit 17) ONLY after verifying CR3[11:0] == 0 */
    test r9d, (1 << 17)
    jz .Lskip_pcid_cr4
    mov rax, cr3
    test eax, 0xfff
    jz .Lcr3_pcid0_clean
    and rax, -4096
    mov cr3, rax
.Lcr3_pcid0_clean:
    mov rax, cr4
    or  rax, (1 << 17)
    mov cr4, rax
.Lskip_pcid_cr4:
    pop rbx

    /* Enable IA32_EFER.NXE (bit 11) + SCE (bit 0) */
    mov ecx, 0xc0000080
    rdmsr
    or  eax, ((1 << 11) | 1)
    wrmsr

    /* Program IA32_PAT (MSR 0x277): PA0=WB(06), PA1=WC(01), PA2=UC-(07), PA3=UC(00), PA4..7 same */
    mov ecx, 0x00000277
    mov eax, 0x00070106
    mov edx, 0x00070106
    wrmsr

    /* Point MSR_GS_BASE to &CoreNLocal and zero MSR_KERNEL_GS_BASE to match activeGsBase == 0 */
    mov rax, rsi
    mov rdx, rax
    shr rdx, 32
    mov ecx, 0xc0000101                 /* MSR_GS_BASE */
    wrmsr
    xor eax, eax
    xor edx, edx
    mov ecx, 0xc0000102                 /* MSR_KERNEL_GS_BASE */
    wrmsr
    ret

.macro EXC_NOERR vec
.align 8
isr_exc_\vec:
    push 0
    push \vec
    jmp isr_exception_common
.endm

.macro EXC_ERR vec
.align 8
isr_exc_\vec:
    push \vec
    jmp isr_exception_common
.endm

EXC_NOERR 0
EXC_NOERR 1
EXC_NOERR 2
EXC_NOERR 3
EXC_NOERR 4
EXC_NOERR 5
EXC_NOERR 6
EXC_NOERR 7
EXC_ERR   8
EXC_NOERR 9
EXC_ERR   10
EXC_ERR   11
EXC_ERR   12
EXC_ERR   13
EXC_ERR   14
EXC_NOERR 15
EXC_NOERR 16
EXC_ERR   17
EXC_NOERR 18
EXC_NOERR 19
EXC_NOERR 20
EXC_ERR   21
EXC_NOERR 22
EXC_NOERR 23
EXC_NOERR 24
EXC_NOERR 25
EXC_NOERR 26
EXC_NOERR 27
EXC_NOERR 28
EXC_ERR   29
EXC_ERR   30
EXC_NOERR 31

.align 16
isr_exception_common:
    cli
    cld
    test byte ptr [rsp + 24], 3
    jnz .Lexc_from_user

    mov r12, qword ptr [rsp + 0]        /* vec */
    mov r13, qword ptr [rsp + 8]        /* err */
    mov r14, qword ptr [rsp + 16]       /* rip */
    mov r15, qword ptr [rsp + 24]       /* cs */
    mov rbx, qword ptr [rsp + 40]       /* rsp */
    mov rbp, cr2                        /* cr2 */

    lea rsi, [rip + msg_exc_prefix]
    call .Luart_puts_z
    mov rdi, r12
    mov ecx, 2
    call .Luart_put_hex_n

    lea rsi, [rip + msg_exc_err]
    call .Luart_puts_z
    mov rdi, r13
    mov ecx, 16
    call .Luart_put_hex_n

    lea rsi, [rip + msg_exc_rip]
    call .Luart_puts_z
    mov rdi, r14
    mov ecx, 16
    call .Luart_put_hex_n

    lea rsi, [rip + msg_exc_cr2]
    call .Luart_puts_z
    mov rdi, rbp
    mov ecx, 16
    call .Luart_put_hex_n

    lea rsi, [rip + msg_exc_cs]
    call .Luart_puts_z
    mov rdi, r15
    mov ecx, 2
    call .Luart_put_hex_n

    lea rsi, [rip + msg_exc_rsp]
    call .Luart_puts_z
    mov rdi, rbx
    mov ecx, 16
    call .Luart_put_hex_n

    lea rsi, [rip + msg_exc_end]
    call .Luart_puts_z

.Lhalt_trap:
    hlt
    jmp .Lhalt_trap

.Lexc_from_user:
    swapgs
    mov dword ptr gs:[CL_IN_USER_MODE], 0
    push r15
    mov r15, qword ptr gs:[CL_ACTIVE_TCB]

    mov qword ptr [r15 + REG_RAX], rax
    mov qword ptr [r15 + REG_RBX], rbx
    mov qword ptr [r15 + REG_RCX], rcx
    mov qword ptr [r15 + REG_RDX], rdx
    mov qword ptr [r15 + REG_RSI], rsi
    mov qword ptr [r15 + REG_RDI], rdi
    mov qword ptr [r15 + REG_RBP], rbp
    mov qword ptr [r15 + REG_R8],  r8
    mov qword ptr [r15 + REG_R9],  r9
    mov qword ptr [r15 + REG_R10], r10
    mov qword ptr [r15 + REG_R11], r11
    mov qword ptr [r15 + REG_R12], r12
    mov qword ptr [r15 + REG_R13], r13
    mov qword ptr [r15 + REG_R14], r14
    pop rax
    mov qword ptr [r15 + REG_R15], rax

    mov rax, qword ptr [rsp + 16]
    mov qword ptr [r15 + REG_RIP], rax
    mov rax, qword ptr [rsp + 32]
    mov qword ptr [r15 + REG_RFLAGS], rax
    mov rax, qword ptr [rsp + 40]
    mov qword ptr [r15 + REG_RSP], rax
    mov byte ptr  [r15 + TCB_ENTRY_MODE], 0 /* MODE_IRET = 0 */

    mov rcx, qword ptr [rsp + 0]        /* arg4: vec */
    mov r8,  qword ptr [rsp + 8]        /* arg5: err */
    mov r9,  cr2                        /* arg6: cr2 */

    mov rsp, qword ptr gs:[CL_KERNEL_RSP]
    and rsp, -16

    rdgsbase rdi                        /* arg1: &CoreLocal */
    mov rsi, qword ptr [rdi + CL_TX_RING_PTR]
    mov rdx, qword ptr [rdi + CL_RX_RING_PTR]
    call onUserFault

/* -------------------------------------------------------------------------
 * CORE 0 ENTRY (_start_bsp)
 * ------------------------------------------------------------------------- */
.global _start_bsp
_start_bsp:
    cli
    cld
    lea rsp, [rip + boot_stack_top]

    /* Early COM1 init (8N1, 115200, FIFO enabled) for exception diagnostics */
    mov dx, 0x3f9
    xor eax, eax
    out dx, al
    mov dx, 0x3fb
    mov al, 0x80
    out dx, al
    mov dx, 0x3f8
    mov al, 1
    out dx, al
    inc dx
    xor eax, eax
    out dx, al
    mov dx, 0x3fb
    mov al, 3
    out dx, al
    dec dx
    mov al, 0xc7
    out dx, al

    /* Populate IDT vectors 0..31 -> exception diagnostics, 0x20 -> APIC timer, 0x30 -> VirtIO-Blk MSI-X */
    xor ebx, ebx
    lea r12, [rip + exc_stub_table]
.Lfill_exc:
    mov rdi, rbx
    mov rsi, qword ptr [r12 + rbx * 8]
    call set_idt_gate
    inc ebx
    cmp ebx, 32
    jl .Lfill_exc

    mov rdi, 0x20
    lea rsi, [rip + isr_apic_timer]
    call set_idt_gate

    mov rdi, 0x21
    lea rsi, [rip + isr_ipi_wake]
    call set_idt_gate

    mov rdi, 0x30
    lea rsi, [rip + isr_virtio_blk]
    call set_idt_gate

    mov rdi, 0x34
    lea rsi, [rip + isr_nvme_irq]
    call set_idt_gate

    mov rdi, 0x35
    lea rsi, [rip + isr_vfio_irq]
    call set_idt_gate

    mov rdi, 0x36
    lea rsi, [rip + isr_vfio_irq1]
    call set_idt_gate

    mov rdi, 0x37
    lea rsi, [rip + isr_vfio_irq2]
    call set_idt_gate

    mov rdi, 0x38
    lea rsi, [rip + isr_vfio_irq3]
    call set_idt_gate

    /* i8042 PS/2 keyboard (IRQ1) + mouse (IRQ12) -> vectors 0x3a / 0x39 */
    mov rdi, 0x39
    lea rsi, [rip + isr_i8042]
    call set_idt_gate

    mov rdi, 0x3a
    lea rsi, [rip + isr_i8042]
    call set_idt_gate

    mov rdi, 0x3b
    lea rsi, [rip + isr_vfio_irq4]
    call set_idt_gate

    mov rdi, 0x3c
    lea rsi, [rip + isr_vfio_irq5]
    call set_idt_gate

    mov rdi, 0x3d
    lea rsi, [rip + isr_vfio_irq6]
    call set_idt_gate

    mov rdi, 0x3e
    lea rsi, [rip + isr_vfio_irq7]
    call set_idt_gate

    /* Extract Limine responses into KernelBootInfo (+0..+159) */
    lea rbx, [rip + KernelBootInfo]

    mov rax, qword ptr [rip + limine_hhdm_resp]
    mov rcx, qword ptr [rax + 8]
    mov qword ptr [rbx + 0], rcx        /* hhdmBase */

    mov rax, cr3
    and rax, -4096
    mov qword ptr [rbx + 8], rax        /* kernelCr3 */

    lea rax, [rip + lex_vvar_page]
    mov qword ptr [rbx + 440], rax      /* vdsoVvarVaddr */
    lea rax, [rip + lex_vdso_page]
    mov qword ptr [rbx + 448], rax      /* vdsoCodeVaddr */

    /* Scan Limine memmap for largest USABLE (type == 0) region */
    mov rax, qword ptr [rip + limine_memmap_resp]
    mov qword ptr [rbx + 392], rax      /* memmapRespVaddr */
    test rax, rax
    jz .Ldone_memmap
    mov rcx, qword ptr [rax + 8]        /* entry_count */
    mov rsi, qword ptr [rax + 16]       /* entries** */
    xor r8d, r8d                        /* best_len = 0 */
    xor r9d, r9d                        /* best_base = 0 */
    xor edx, edx
.Lscan_mm:
    cmp rdx, rcx
    jge .Lsave_mm
    mov rdi, qword ptr [rsi + rdx * 8]  /* entry* : [0]=base, [8]=len, [16]=type */
    cmp qword ptr [rdi + 16], 0         /* LIMINE_MEMMAP_USABLE == 0 */
    jne .Lnext_mm
    mov r10, qword ptr [rdi + 8]
    cmp r10, r8
    jbe .Lnext_mm
    mov r8,  r10
    mov r9,  qword ptr [rdi + 0]
.Lnext_mm:
    inc rdx
    jmp .Lscan_mm
.Lsave_mm:
    mov qword ptr [rbx + 16], r9        /* usablePhysBase */
    mov qword ptr [rbx + 24], r8        /* usablePhysLen */
    mov qword ptr [rbx + 400], r9       /* carvedPhysBase (orig base before arena carve) */
.Ldone_memmap:

    /* Extract Limine boot modules (mod0/mod1/mod2 + optional mod3 "lexfsd") */
    mov qword ptr [rbx + 32], 0
    mov qword ptr [rbx + 40], 0
    mov qword ptr [rbx + 48], 0
    mov qword ptr [rbx + 56], 0
    mov byte ptr [rbx + 66], 0
    mov qword ptr [rbx + 72], 0
    mov qword ptr [rbx + 80], 0
    mov qword ptr [rbx + 160], 0
    mov qword ptr [rbx + 168], 0
    mov dword ptr [rbx + 260], 0

    mov rax, qword ptr [rip + limine_module_resp]
    test rax, rax
    jz .Ldone_mods
    mov rcx, qword ptr [rax + 8]        /* module_count */
    mov rsi, qword ptr [rax + 16]       /* modules** */
    xor r10d, r10d
.Lmod_loop:
    cmp r10, rcx
    jge .Ldone_mods
    mov rdi, qword ptr [rsi + r10 * 8]  /* limine_file* */
    mov rax, qword ptr [rdi + 32]       /* limine_file.string (module_cmdline) */
    test rax, rax
    jz .Lmod_regular

    /* Check "fbsim" -> BootInfo.fbSimCount (+260) */
    cmp byte ptr [rax + 0], 'f'
    jne .Lmod_chk_lexfsd
    cmp byte ptr [rax + 1], 'b'
    jne .Lmod_chk_lexfsd
    cmp byte ptr [rax + 2], 's'
    jne .Lmod_chk_lexfsd
    cmp byte ptr [rax + 3], 'i'
    jne .Lmod_chk_lexfsd
    cmp byte ptr [rax + 4], 'm'
    jne .Lmod_chk_lexfsd
    mov dword ptr [rbx + 260], 1
    jmp .Lmod_next

.Lmod_chk_lexfsd:
    /* Check "lexfsd" -> mod3 (+160/+168) */
    cmp byte ptr [rax + 0], 'l'
    jne .Lmod_chk_initrd
    cmp byte ptr [rax + 1], 'e'
    jne .Lmod_chk_initrd
    cmp byte ptr [rax + 2], 'x'
    jne .Lmod_chk_initrd
    cmp byte ptr [rax + 3], 'f'
    jne .Lmod_chk_initrd
    cmp byte ptr [rax + 4], 's'
    jne .Lmod_chk_initrd
    cmp byte ptr [rax + 5], 'd'
    jne .Lmod_chk_initrd
    mov r8, qword ptr [rdi + 8]
    mov qword ptr [rbx + 160], r8
    mov r8, qword ptr [rdi + 16]
    mov qword ptr [rbx + 168], r8
    jmp .Lmod_next

.Lmod_chk_initrd:
    cmp byte ptr [rax + 0], 'i'
    jne .Lmod_chk_exec
    cmp byte ptr [rax + 1], 'n'
    jne .Lmod_chk_exec
    cmp byte ptr [rax + 2], 'i'
    jne .Lmod_chk_exec
    cmp byte ptr [rax + 3], 't'
    jne .Lmod_chk_exec
    cmp byte ptr [rax + 4], 'r'
    jne .Lmod_chk_exec
    cmp byte ptr [rax + 5], 'd'
    jne .Lmod_chk_exec
    mov r8, qword ptr [rdi + 8]
    mov qword ptr [rbx + 72], r8
    mov r8, qword ptr [rdi + 16]
    mov qword ptr [rbx + 80], r8
    mov byte ptr [rbx + 66], 2          /* mod2NoSpawn = 2 ("initrd") */
    jmp .Lmod_next

.Lmod_chk_exec:
    cmp byte ptr [rax + 0], 'e'
    jne .Lmod_regular
    cmp byte ptr [rax + 1], 'x'
    jne .Lmod_regular
    cmp byte ptr [rax + 2], 'e'
    jne .Lmod_regular
    cmp byte ptr [rax + 3], 'c'
    jne .Lmod_regular
    mov r8, qword ptr [rdi + 8]
    mov qword ptr [rbx + 72], r8
    mov r8, qword ptr [rdi + 16]
    mov qword ptr [rbx + 80], r8
    mov byte ptr [rbx + 66], 1          /* mod2NoSpawn = 1 ("exec") */
    jmp .Lmod_next

.Lmod_regular:
    cmp qword ptr [rbx + 32], 0
    jne .Lmod_try1
    mov r8, qword ptr [rdi + 8]
    mov qword ptr [rbx + 32], r8
    mov r8, qword ptr [rdi + 16]
    mov qword ptr [rbx + 40], r8
    jmp .Lmod_next
.Lmod_try1:
    cmp qword ptr [rbx + 48], 0
    jne .Lmod_try2
    mov r8, qword ptr [rdi + 8]
    mov qword ptr [rbx + 48], r8
    mov r8, qword ptr [rdi + 16]
    mov qword ptr [rbx + 56], r8
    jmp .Lmod_next
.Lmod_try2:
    cmp qword ptr [rbx + 72], 0
    jne .Lmod_next
    mov r8, qword ptr [rdi + 8]
    mov qword ptr [rbx + 72], r8
    mov r8, qword ptr [rdi + 16]
    mov qword ptr [rbx + 80], r8

.Lmod_next:
    inc r10
    jmp .Lmod_loop
.Ldone_mods:

    /* Extract up to MAX_FB_HEADS=4 Limine linear framebuffers.
     * Legacy head-0 fields stay at +112..132; multi-head metadata lives at
     * +256 (fbCount), +264 (FbHeadInfo[4], 32 bytes each). */
    mov dword ptr [rbx + 256], 0
    mov rax, qword ptr [rip + limine_fb_resp]
    test rax, rax
    jz .Ldone_fb
    mov rcx, qword ptr [rax + 8]        /* framebuffer_count */
    test rcx, rcx
    jz .Ldone_fb
    cmp rcx, 4
    jbe .Lfb_count_clamped
    mov rcx, 4
.Lfb_count_clamped:
    mov rsi, qword ptr [rax + 16]       /* framebuffers** */
    xor r8d, r8d
.Lfb_head_loop:
    cmp r8, rcx
    jae .Ldone_fb
    mov rdi, qword ptr [rsi + r8 * 8]
    test rdi, rdi
    jz .Ldone_fb
    mov r9, r8
    shl r9, 5                           /* head * 32 */
    lea r10, [rbx + 264]
    add r10, r9
    mov rax, qword ptr [rdi + 0]        /* address / physBase */
    mov qword ptr [r10 + 0], rax
    mov eax, dword ptr [rdi + 8]        /* width */
    mov dword ptr [r10 + 8], eax
    mov eax, dword ptr [rdi + 16]       /* height */
    mov dword ptr [r10 + 12], eax
    mov eax, dword ptr [rdi + 24]       /* pitch */
    mov dword ptr [r10 + 16], eax
    mov ax, word ptr [rdi + 32]         /* bpp */
    mov word ptr [r10 + 20], ax
    mov al, byte ptr [rdi + 36]         /* red_mask_shift */
    mov byte ptr [r10 + 22], al
    mov al, byte ptr [rdi + 38]         /* green_mask_shift */
    mov byte ptr [r10 + 23], al
    mov al, byte ptr [rdi + 40]         /* blue_mask_shift */
    mov byte ptr [r10 + 24], al
    test r8, r8
    jnz .Lfb_not_head0
    /* Legacy head 0 fields for console and existing ABI. */
    mov rax, qword ptr [r10 + 0]
    mov qword ptr [rbx + 112], rax
    mov eax, dword ptr [r10 + 8]
    mov dword ptr [rbx + 120], eax
    mov eax, dword ptr [r10 + 12]
    mov dword ptr [rbx + 124], eax
    mov eax, dword ptr [r10 + 16]
    mov dword ptr [rbx + 128], eax
    mov ax, word ptr [r10 + 20]
    mov word ptr [rbx + 132], ax
.Lfb_not_head0:
    inc r8
    mov dword ptr [rbx + 256], r8d
    jmp .Lfb_head_loop
.Ldone_fb:

    /* Extract Limine RSDP physical address into KernelBootInfo + 152 */
    mov qword ptr [rbx + 152], 0
    mov rax, qword ptr [rip + limine_rsdp_resp]
    test rax, rax
    jz .Ldone_rsdp
    mov rax, qword ptr [rax + 8]        /* rsdp_resp->address */
    mov rcx, qword ptr [rbx + 0]        /* hhdmBase */
    cmp rax, rcx
    jb .Lsave_rsdp
    sub rax, rcx
.Lsave_rsdp:
    mov qword ptr [rbx + 152], rax
.Ldone_rsdp:

    /* Probe CPUID leaves for PM1 (TSC calibration, MWAIT, TSC-Deadline, HWP/CPPC) */
    mov r14, rbx
    push rbx
    mov dword ptr [r14 + 456], 0
    mov dword ptr [r14 + 460], 0
    mov dword ptr [r14 + 464], 0
    mov dword ptr [r14 + 468], 0
    mov dword ptr [r14 + 472], 0
    mov dword ptr [r14 + 480], 0
    mov dword ptr [r14 + 484], 0
    xor eax, eax; cpuid; mov r15d, eax
    cmp r15d, 1; jb .Lcpuid_kvm
    mov eax, 1; xor ecx, ecx; cpuid; mov dword ptr [r14 + 176], ecx
    cmp r15d, 6; jb .Lcpuid_kvm
    mov eax, 6; xor ecx, ecx; cpuid; mov dword ptr [r14 + 180], eax
    cmp r15d, 0x15; jb .Lcpuid_kvm
    mov eax, 0x15; xor ecx, ecx; cpuid
    mov dword ptr [r14 + 184], eax; mov dword ptr [r14 + 188], ebx; mov dword ptr [r14 + 192], ecx
    cmp r15d, 0x16; jb .Lcpuid_kvm
    mov eax, 0x16; xor ecx, ecx; cpuid; mov dword ptr [r14 + 196], eax
.Lcpuid_kvm:
    test dword ptr [r14 + 176], (1 << 31); jz .Lcpuid_ext
    mov eax, 0x40000000; xor ecx, ecx; cpuid
    mov r8d, eax
    cmp ebx, 0x4b4d564b; jne .Lhv_chk_vmware
    cmp ecx, 0x564b4d56; jne .Lhv_chk_vmware
    cmp edx, 0x0000004d; jne .Lhv_chk_vmware
    mov byte ptr [r14 + 67], 1
    jmp .Lhv_leaves
.Lhv_chk_vmware:
    cmp ebx, 0x61774d56; jne .Lhv_chk_hyperv
    cmp ecx, 0x4d566572; jne .Lhv_chk_hyperv
    cmp edx, 0x65726177; jne .Lhv_chk_hyperv
    mov byte ptr [r14 + 67], 2
    jmp .Lhv_leaves
.Lhv_chk_hyperv:
    cmp ebx, 0x7263694d; jne .Lhv_leaves
    cmp ecx, 0x666f736f; jne .Lhv_leaves
    cmp edx, 0x76482074; jne .Lhv_leaves
    mov byte ptr [r14 + 67], 3
.Lhv_leaves:
    cmp r8d, 0x40000001; jb .Lcpuid_ext; cmp r8d, 0x40000100; ja .Lcpuid_ext
    cmp byte ptr [r14 + 67], 1; jne .Lhv_tsc_freq
    mov eax, 0x40000001; xor ecx, ecx; cpuid; mov dword ptr [r14 + 68], eax
.Lhv_tsc_freq:
    cmp r8d, 0x40000010; jb .Lcpuid_ext
    mov eax, 0x40000010; xor ecx, ecx; cpuid; mov dword ptr [r14 + 200], eax
.Lcpuid_ext:
    mov eax, 0x80000000; xor ecx, ecx; cpuid; cmp eax, 0x80000008; jb .Lcpuid_done
    mov eax, 0x80000008; xor ecx, ecx; cpuid; mov dword ptr [r14 + 204], ebx
.Lcpuid_done:
    /* Probe security & TRNG CPUID flags into KernelBootInfo (+248..253) */
    cmp r15d, 1
    jb .Lsec_flags_done
    mov eax, 1
    xor ecx, ecx
    cpuid
    test edx, (1 << 13)                 /* PGE */
    jz .Lno_pge_flag
    mov byte ptr [r14 + 253], 1
.Lno_pge_flag:
    test ecx, (1 << 17)                 /* PCID */
    jz .Lno_pcid_flag
    mov byte ptr [r14 + 250], 1
.Lno_pcid_flag:
    test ecx, (1 << 30)                 /* RDRAND */
    jz .Lno_rdrand_flag
    mov byte ptr [r14 + 251], 1
.Lno_rdrand_flag:
    cmp r15d, 7
    jb .Lsec_flags_done
    mov eax, 7
    xor ecx, ecx
    cpuid
    mov dword ptr [r14 + 456], ecx      /* cpuid7Ecx: WAITPKG bit 5 */
    mov dword ptr [r14 + 468], ebx      /* cpuid7Ebx: INVPCID bit 10, SMEP bit 7, RDSEED bit 18, RDT-A bit 15 */
    test ebx, (1 << 7)                  /* SMEP */
    jz .Lno_smep_flag
    mov byte ptr [r14 + 248], 1
.Lno_smep_flag:
    test ebx, (1 << 18)                 /* RDSEED */
    jz .Lno_rdseed_flag
    mov byte ptr [r14 + 252], 1
.Lno_rdseed_flag:
    test ecx, (1 << 2)                  /* UMIP */
    jz .Lchk_hybrid_flag
    mov byte ptr [r14 + 249], 1
.Lchk_hybrid_flag:
    test edx, (1 << 15)                 /* Intel Hybrid P/E cores */
    jz .Lchk_rdt_cat
    mov byte ptr [r14 + 413], 1
.Lchk_rdt_cat:
    test ebx, (1 << 15)                 /* RDT-A / PQoS */
    jz .Lsec_flags_done
    cmp r15d, 0x10
    jb .Lsec_flags_done
    mov eax, 0x10
    xor ecx, ecx
    cpuid
    test ebx, (1 << 1)                  /* L3 CAT */
    jz .Lsec_flags_done
    mov eax, 0x10
    mov ecx, 1
    cpuid
    and eax, 0x1f
    inc eax
    mov byte ptr [r14 + 135], al        /* catCbmLen */
    and edx, 0xffff
    inc edx
    cmp edx, 255
    jbe .Lcat_cos_ok
    mov edx, 255
.Lcat_cos_ok:
    mov byte ptr [r14 + 255], dl        /* catCosCount */
    mov byte ptr [r14 + 134], 1         /* catCapable */
.Lsec_flags_done:
    /* Probe RDTSCP (0x80000001 EDX[27]) + AMD-V SVM (0x80000001 ECX[2]) + 4-level NPT (0x8000000A EDX[0]) */
    mov eax, 0x80000000
    xor ecx, ecx
    cpuid
    mov r8d, eax
    cmp r8d, 0x80000001
    jb .Lsvm_probe_done
    mov eax, 0x80000001
    xor ecx, ecx
    cpuid
    mov dword ptr [r14 + 460], ecx      /* cpuid80000001Ecx: MWAITX bit 29 */
    mov dword ptr [r14 + 472], edx      /* cpuid80000001Edx: PDPE1GB bit 26, RDTSCP bit 27 */
    test edx, (1 << 27)
    jz .Lno_rdtscp_flag
    mov byte ptr [r14 + 409], 1         /* hasRdtscp */
.Lno_rdtscp_flag:
    cmp r8d, 0x8000000a
    jb .Lsvm_probe_done
    test ecx, (1 << 2)
    jz .Lsvm_probe_done
    mov eax, 0x8000000a
    xor ecx, ecx
    cpuid
    mov dword ptr [r14 + 464], edx      /* cpuid8000000aEdx: tsc_rate_msr(4), vmcb_clean(5), flush_by_asid(6), pause_filter(10), v_gif(16), x2avic(18) */
    test edx, 1
    jz .Lsvm_probe_done
    mov byte ptr [r14 + 254], 1         /* svmCapable */
.Lsvm_probe_done:
    /* Probe AMD extended PMU / LBR v2 leaf 0x80000022 only when max ext leaf advertises it */
    mov eax, 0x80000000
    xor ecx, ecx
    cpuid
    cmp eax, 0x80000022
    jb .Lcpuid_80000022_done
    mov eax, 0x80000022
    xor ecx, ecx
    cpuid
    mov dword ptr [r14 + 480], eax      /* cpuid80000022Eax: bit1 lbr_v2, bit2 lbr_pmc_freeze */
    mov dword ptr [r14 + 484], ebx      /* cpuid80000022Ebx: bits 9:4 lbr_v2_stack_size */
.Lcpuid_80000022_done:
    /* Probe XSAVEOPT via CPUID leaf 0x0d subleaf 1 EAX[0] -> hasXsaveopt (+410) */
    mov byte ptr [r14 + 410], 0
    cmp r15d, 0x0d
    jb .Lno_xsaveopt_flag
    mov eax, 1
    xor ecx, ecx
    cpuid
    test ecx, (1 << 26)
    jz .Lno_xsaveopt_flag
    mov eax, 0x0d
    mov ecx, 1
    cpuid
    test eax, 1
    jz .Lno_xsaveopt_flag
    mov byte ptr [r14 + 410], 1
.Lno_xsaveopt_flag:
    /* Probe L3/CCD (+408), L2 (+412), and SMT (+411) sharing shifts via CPUID */
    mov byte ptr [r14 + 408], 0xff      /* l3Shift */
    mov byte ptr [r14 + 411], 0xff      /* smtShift */
    mov byte ptr [r14 + 412], 0xff      /* l2Shift */
    mov eax, 0x80000000
    xor ecx, ecx
    cpuid
    mov r9d, eax                        /* max ext leaf */
    cmp r15d, 4
    jb .Lcache_try_amd
    xor r8d, r8d                        /* subleaf index */
.Lcache_intel_loop:
    mov eax, 4
    mov ecx, r8d
    cpuid
    mov edx, eax
    and edx, 0x1f                       /* cache type */
    jz .Lcache_try_amd
    mov edx, eax
    shr edx, 5
    and edx, 7                          /* cache level */
    cmp edx, 2
    je .Lcache_intel_l2
    cmp edx, 3
    jne .Lcache_intel_next
    cmp byte ptr [r14 + 408], 0xff
    jne .Lcache_intel_next
    shr eax, 14
    and eax, 0xfff
    inc eax                             /* maxSharing = ((EAX >> 14) & 0xfff) + 1 */
    xor cl, cl
    mov edx, 1
.Ll3i_shift:
    cmp edx, eax
    jae .Ll3i_store
    shl edx, 1
    inc cl
    cmp cl, 16
    jb .Ll3i_shift
.Ll3i_store:
    mov byte ptr [r14 + 408], cl        /* l3Shift */
    jmp .Lcache_intel_next
.Lcache_intel_l2:
    cmp byte ptr [r14 + 412], 0xff
    jne .Lcache_intel_next
    shr eax, 14
    and eax, 0xfff
    inc eax
    xor cl, cl
    mov edx, 1
.Ll2i_shift:
    cmp edx, eax
    jae .Ll2i_store
    shl edx, 1
    inc cl
    cmp cl, 16
    jb .Ll2i_shift
.Ll2i_store:
    mov byte ptr [r14 + 412], cl        /* l2Shift */
.Lcache_intel_next:
    inc r8d
    cmp r8d, 16
    jl .Lcache_intel_loop
.Lcache_try_amd:
    cmp byte ptr [r14 + 408], 0xff
    je .Lcache_amd_go
    cmp byte ptr [r14 + 412], 0xff
    jne .Lcache_probe_done
.Lcache_amd_go:
    cmp r9d, 0x8000001d
    jb .Lcache_probe_done
    xor r8d, r8d
.Lcache_amd_loop:
    mov eax, 0x8000001d
    mov ecx, r8d
    cpuid
    mov edx, eax
    and edx, 0x1f
    jz .Lcache_probe_done
    mov edx, eax
    shr edx, 5
    and edx, 7
    cmp edx, 2
    je .Lcache_amd_l2
    cmp edx, 3
    jne .Lcache_amd_next
    cmp byte ptr [r14 + 408], 0xff
    jne .Lcache_amd_next
    shr eax, 14
    and eax, 0xfff
    inc eax
    xor cl, cl
    mov edx, 1
.Ll3a_shift:
    cmp edx, eax
    jae .Ll3a_store
    shl edx, 1
    inc cl
    cmp cl, 16
    jb .Ll3a_shift
.Ll3a_store:
    mov byte ptr [r14 + 408], cl        /* l3Shift */
    jmp .Lcache_amd_next
.Lcache_amd_l2:
    cmp byte ptr [r14 + 412], 0xff
    jne .Lcache_amd_next
    shr eax, 14
    and eax, 0xfff
    inc eax
    xor cl, cl
    mov edx, 1
.Ll2a_shift:
    cmp edx, eax
    jae .Ll2a_store
    shl edx, 1
    inc cl
    cmp cl, 16
    jb .Ll2a_shift
.Ll2a_store:
    mov byte ptr [r14 + 412], cl        /* l2Shift */
.Lcache_amd_next:
    inc r8d
    cmp r8d, 16
    jl .Lcache_amd_loop
.Lcache_probe_done:
    /* Probe SMT shift -> smtShift (+411) via CPUID 0x1F, 0x0B, or AMD 0x8000001E */
    cmp r15d, 0x1f
    jb .Lsmt_try_0b
    mov eax, 0x1f
    xor ecx, ecx
    cpuid
    test ebx, 0xffff
    jz .Lsmt_try_0b
    mov edx, ecx
    shr edx, 8
    and edx, 0xff
    cmp edx, 1
    jne .Lsmt_try_0b
    and eax, 0x1f
    mov byte ptr [r14 + 411], al
    jmp .Lsmt_probe_done
.Lsmt_try_0b:
    cmp r15d, 0x0b
    jb .Lsmt_try_amd
    mov eax, 0x0b
    xor ecx, ecx
    cpuid
    test ebx, 0xffff
    jz .Lsmt_try_amd
    mov edx, ecx
    shr edx, 8
    and edx, 0xff
    cmp edx, 1
    jne .Lsmt_try_amd
    and eax, 0x1f
    mov byte ptr [r14 + 411], al
    jmp .Lsmt_probe_done
.Lsmt_try_amd:
    cmp r9d, 0x8000001e
    jb .Lsmt_probe_done
    mov eax, 0x8000001e
    xor ecx, ecx
    cpuid
    shr ebx, 8
    and ebx, 0xff
    inc ebx                             /* threadsPerCore = EBX[15:8] + 1 */
    xor cl, cl
    mov edx, 1
.Lsmt_amd_shift:
    cmp edx, ebx
    jae .Lsmt_amd_store
    shl edx, 1
    inc cl
    cmp cl, 8
    jb .Lsmt_amd_shift
.Lsmt_amd_store:
    mov byte ptr [r14 + 411], cl
.Lsmt_probe_done:
    /* Harvest 256 bits of hardware TRNG entropy (RDSEED/RDRAND + RDTSC) into hwEntropy[0..3] (+216..247) */
    xor r8d, r8d
.Lentropy_loop:
    xor r9d, r9d
    cmp byte ptr [r14 + 252], 0
    je .Ltry_rdrand_boot
    mov ecx, 32
.Lrdseed_retry_boot:
    rdseed rax
    jc .Lhave_hw_rand_boot
    pause
    dec ecx
    jnz .Lrdseed_retry_boot
.Ltry_rdrand_boot:
    cmp byte ptr [r14 + 251], 0
    je .Lmix_rdtsc_boot
    mov ecx, 16
.Lrdrand_retry_boot:
    rdrand rax
    jc .Lhave_hw_rand_boot
    pause
    dec ecx
    jnz .Lrdrand_retry_boot
    jmp .Lmix_rdtsc_boot
.Lhave_hw_rand_boot:
    mov r9, rax
.Lmix_rdtsc_boot:
    rdtsc
    shl rdx, 32
    or  rax, rdx
    xor r9, rax
    mov qword ptr [r14 + 216 + r8 * 8], r9
    inc r8d
    cmp r8d, 4
    jl .Lentropy_loop
    pop rbx

    /* Pass 1: Count CPUs (clamped 1..255) and record LAPIC IDs */
    mov dword ptr [rbx + 88], 1
    mov rax, qword ptr [rip + limine_smp_resp]
    test rax, rax
    jz .Ldone_smp_count
    mov edx, dword ptr [rax + 12]       /* bsp_lapic_id */
    mov byte ptr [rbx + 64], dl
    mov dword ptr [rbx + 136], edx      /* BootInfo.apicIds[0] (u32) */
    mov dword ptr [rip + boot_apic_ids], edx
    mov rcx, qword ptr [rax + 16]       /* cpu_count */
    cmp rcx, 2
    jl .Ldone_smp_count
    mov r8, qword ptr [rax + 24]        /* cpus** */
    xor r9d, r9d
    mov r12d, 1                         /* discovered cpuCount (BSP = 1) */
    lea r11, [rip + boot_apic_ids]
.Lcount_ap:
    cmp r12d, 255
    jge .Lsave_smp_count
    mov r10, qword ptr [r8 + r9 * 8]
    mov eax, dword ptr [r10 + 4]        /* lapic_id */
    cmp eax, edx
    je .Lnext_count_ap
    mov dword ptr [r11 + r12 * 4], eax  /* boot_apic_ids[k] (u32) */
    cmp r12d, 4
    jge .Lchk_ap1_id
    mov dword ptr [rbx + r12 * 4 + 136], eax  /* BootInfo.apicIds[k] (0..3, u32) */
.Lchk_ap1_id:
    cmp r12d, 1
    jne .Lchk_ap2_id
    mov byte ptr [rbx + 65], al         /* ap1ApicId */
.Lchk_ap2_id:
    cmp r12d, 2
    jne .Lchk_ap3_id
    mov byte ptr [rbx + 92], al         /* ap2ApicId */
.Lchk_ap3_id:
    cmp r12d, 3
    jne .Linc_k_count
    mov byte ptr [rbx + 93], al         /* ap3ApicId */
.Linc_k_count:
    inc r12d
.Lnext_count_ap:
    inc r9
    cmp r9, rcx
    jl .Lcount_ap
.Lsave_smp_count:
    mov dword ptr [rbx + 88], r12d
.Ldone_smp_count:

    /* Dynamic N-core arena, adaptive all-to-all N*(N-1)/2 SPSC rings, CorePeerTables & per-core slabs */
    mov eax, dword ptr [rbx + 88]       /* cpuCount (1..255) */
    mov r12, rax
    mov dword ptr [rbx + 428], 256      /* ringSlots = 256 for <= 64 cores */
    mov r11d, 16576                     /* ringStride = 192 + 256 * 64 */
    cmp r12d, 64
    jbe .Lring_stride_ok
    mov dword ptr [rbx + 428], 64       /* ringSlots = 64 for 65..255 cores */
    mov r11d, 4288                      /* ringStride = 192 + 64 * 64 */
.Lring_stride_ok:
    mov dword ptr [rbx + 432], r11d     /* BootInfo.ringStride */
    mov dword ptr [rbx + 424], PEER_TABLE_STRIDE
    mov r13, r12
    shl r13, 18                         /* coreBytes = cpuCount * 262144 */
    mov rcx, r12
    dec rcx
    imul rcx, r12
    shr rcx, 1                          /* numPairs = cpuCount * (cpuCount - 1) / 2 */
    test rcx, rcx
    jnz .Lhave_ring_cnt
    mov ecx, 1                          /* ensure >= 1 ring pair even on 1-CPU boot */
.Lhave_ring_cnt:
    lea rax, [r11 + r11]                /* pairStride = 2 * ringStride */
    imul rcx, rax                       /* ringBytes = max(numPairs, 1) * pairStride */
    lea r14, [r13 + rcx + 4095]
    and r14, -4096                      /* ringsEndOff rounded up to 4096 */
    imul rax, r12, PEER_TABLE_STRIDE    /* peerBytes = cpuCount * 24576 (4096-aligned) */
    lea rdx, [r14 + rax]                /* peersEndOff (4096-aligned) */
    imul rax, r12, SLAB_PER_CORE        /* slabBytes = cpuCount * 480 KiB */
    lea r10, [rdx + rax]                /* totalCarved (4096-aligned) */

    mov r15, qword ptr [rbx + 16]       /* dynPhys = usablePhysBase */
    add qword ptr [rbx + 16], r10       /* usablePhysBase += totalCarved */
    sub qword ptr [rbx + 24], r10       /* usablePhysLen -= totalCarved */

    mov r8, qword ptr [rbx + 0]         /* hhdmBase */
    add r8, r15                         /* r8 = dynArenaBase */
    mov qword ptr [rbx + 96], r8        /* info.dynArenaBase */
    lea r9, [r8 + r13]                  /* r9 = dynRingBase */
    mov qword ptr [rbx + 104], r9       /* info.dynRingBase */
    lea rax, [r8 + r14]                 /* dynPeerBase = dynArenaBase + ringsEndOff */
    mov qword ptr [rbx + 416], rax      /* info.dynPeerBase */

    /* Zero entire carved arena + SPSC rings + peer tables + per-core slabs */
    mov rdi, r8
    mov rcx, r10
    shr rcx, 3
    xor eax, eax
    rep stosq

    add r15, rdx                        /* r15 = dynSlabPhys = dynPhys + peersEndOff */

    /* Initialize per-core GDT, GDTR, TSS, fpuPoolPtr, slabs, peerTableVa/apicIds, bootCoreId, activeIdx, tx/rx rings */
    xor r13d, r13d                      /* k = 0 */
.Linit_core_loop:
    mov r14, r13
    shl r14, 18
    add r14, r8                         /* r14 = coreArena(k) */

    lea rsi, [rip + gdt_template]
    lea rdi, [r14 + 245760]
    mov ecx, 7
    rep movsq

    lea rax, [r14 + 245760]
    mov word ptr  [r14 + 245936], 55
    mov qword ptr [r14 + 245938], rax

    lea rdi, [r14 + 245824]             /* tss_k */
    lea rsi, [r14 + 245800]             /* gdt_k + 0x28 */
    lea rdx, [r14 + 245760]             /* stack_top_k */
    push r8
    push r9
    call install_tss
    pop r9
    pop r8

    mov byte ptr  [r14 + CL_BOOT_CORE_ID], r13b
    mov byte ptr  [r14 + CL_ACTIVE_IDX], 0xff

    imul rax, r13, SLAB_PER_CORE
    add rax, r15
    mov qword ptr [r14 + CL_TCBS_PHYS], rax
    add rax, TCB_SLAB_BYTES
    mov qword ptr [r14 + CL_SOCKETS_PHYS], rax
    add rax, SOCK_SLAB_BYTES
    mov qword ptr [r14 + CL_VFS_NODES_PHYS], rax
    add rax, VFS_SLAB_BYTES
    add rax, qword ptr [rbx + 0]
    mov qword ptr [r14 + CL_FPU_POOL_PTR], rax

    imul rdi, r13, PEER_TABLE_STRIDE
    add rdi, qword ptr [rbx + 416]      /* peerTable(k) */
    mov qword ptr [r14 + CL_PEER_TABLE_VA], rdi
    lea rsi, [rip + boot_apic_ids]
    mov ecx, 128                        /* 1024 B = 256 u32 APIC IDs */
    rep movsq

    mov edx, dword ptr [rbx + 432]      /* ringStride */
    mov r10d, dword ptr [rbx + 428]     /* ringSlots */
    dec r10d                            /* ringMask */
    test r13, r13
    jz .Linit_core0_rings
    mov rax, r13
    dec rax
    lea rcx, [rdx + rdx]                /* pairStride = 2 * ringStride */
    imul rax, rcx
    add rax, r9                         /* Ring0ToK */
    lea rcx, [rax + rdx]                /* RingKTo0 */
    mov qword ptr [r14 + CL_TX_RING_PTR], rcx
    mov qword ptr [r14 + CL_RX_RING_PTR], rax
    mov dword ptr [rax + 16], r10d      /* Ring0ToK.ringMask */
    mov dword ptr [rcx + 16], r10d      /* RingKTo0.ringMask */
    jmp .Lnext_init_core
.Linit_core0_rings:
    mov qword ptr [r14 + CL_TX_RING_PTR], r9
    lea rcx, [r9 + rdx]
    mov qword ptr [r14 + CL_RX_RING_PTR], rcx
    mov dword ptr [r9 + 16], r10d       /* Ring0To1.ringMask */
    mov dword ptr [rcx + 16], r10d      /* Ring1To0.ringMask */
.Lnext_init_core:
    inc r13
    cmp r13, r12
    jl .Linit_core_loop

    /* Switch BSP stack to coreArena(0) + 245760 and load GDT/IDT/GS */
    mov r14, qword ptr [rbx + 96]
    lea rsp, [r14 + 245760]
    lea rdi, [r14 + 245936]
    mov rsi, r14
    lea rdx, [r14 + 245760]
    call load_cpu_features_and_gs
    rdtsc; shl rdx, 32; or rax, rdx; mov qword ptr [rbx + 208], rax

    /* Pass 2: Wake every AP k = 1..cpuCount-1 via unified _start_ap */
    mov rax, qword ptr [rip + limine_smp_resp]
    test rax, rax
    jz .Lcall_bsp
    mov edx, dword ptr [rax + 12]       /* bsp_lapic_id */
    mov rcx, qword ptr [rax + 16]       /* cpu_count */
    cmp rcx, 2
    jl .Lcall_bsp
    mov r8, qword ptr [rax + 24]        /* cpus** */
    xor r9d, r9d
    mov r12d, 1                         /* k = 1..cpuCount-1 */
    mov r13d, dword ptr [rbx + 88]
.Lwake_ap_loop:
    cmp r12d, r13d
    jge .Lcall_bsp
    mov r10, qword ptr [r8 + r9 * 8]
    mov eax, dword ptr [r10 + 4]        /* lapic_id */
    cmp eax, edx
    je .Lnext_wake_ap
    mov qword ptr [r10 + 24], r12       /* extra_argument = k */
    lea r11, [rip + _start_ap]
    mov qword ptr [r10 + 16], r11       /* goto_address = _start_ap */
    inc r12d
.Lnext_wake_ap:
    inc r9
    cmp r9, rcx
    jl .Lwake_ap_loop

.Lcall_bsp:
    /* bspMain(mut &CoreLocal(0), mut &Ring0To1, mut &Ring1To0, &KernelBootInfo) */
    mov rdi, qword ptr [rbx + 96]
    mov rsi, qword ptr [rbx + 104]
    mov eax, dword ptr [rbx + 432]      /* ringStride */
    lea rdx, [rsi + rax]
    mov rcx, rbx
    and rsp, -16
    call bspMain

/* -------------------------------------------------------------------------
 * UNIFIED AP ENTRY (_start_ap, rdi = struct limine_smp_info *)
 * ------------------------------------------------------------------------- */
.global _start_ap
_start_ap:
    cli
    cld
    mov r12, qword ptr [rdi + 24]       /* k = extra_argument */
    shl r12, 18                         /* k * 262144 */
    lea rbx, [rip + KernelBootInfo]
    add r12, qword ptr [rbx + 96]       /* r12 = coreArena(k) */
    rdtsc; shl rdx, 32; or rax, rdx; mov qword ptr [r12 + 272], rax
    lea rsp, [r12 + 245760]

    lea rdi, [r12 + 245936]
    mov rsi, r12
    lea rdx, [r12 + 245760]
    call load_cpu_features_and_gs
    mov rdi, r12
    mov rsi, qword ptr [r12 + CL_TX_RING_PTR]
    mov rdx, qword ptr [r12 + CL_RX_RING_PTR]
    mov rcx, rbx
    and rsp, -16
    call ap1Main

/* =========================================================================
 * 5. FREESTANDING PANIC & GPR-ONLY MEMORY PRIMITIVES (0 SSE/XMM, 0 LOCK)
 * ========================================================================= */
/* Write byte in AL to COM1 (Core 0 only). Preserves RDI/RSI/RDX/RCX/RBX. */
.Luart_putc:
    push rdx
    push rcx
    mov cl, al
    mov dx, 0x3fd
.Ltx_ready:
    in al, dx
    test al, 0x20
    jz .Ltx_ready
    mov dx, 0x3f8
    mov al, cl
    out dx, al
    pop rcx
    pop rdx
    ret

/* Print NUL-terminated string in RSI on COM1 (Core 0 only). */
.Luart_puts_z:
    lodsb
    test al, al
    jz .Luart_puts_z_done
    call .Luart_putc
    jmp .Luart_puts_z
.Luart_puts_z_done:
    ret

/* Print ECX hex nibbles of RDI (MSB first) to COM1. Preserves RBX, RBP, R12..R15. */
.Luart_put_hex_n:
    test ecx, ecx
    jz .Lhex_done
    mov r8d, ecx
    shl r8d, 2
.Lhex_loop:
    sub r8d, 4
    mov rax, rdi
    mov cl, r8b
    shr rax, cl
    and al, 0x0f
    cmp al, 10
    jb .Lhex_digit
    add al, ('a' - 10)
    jmp .Lhex_emit
.Lhex_digit:
    add al, '0'
.Lhex_emit:
    call .Luart_putc
    test r8d, r8d
    jnz .Lhex_loop
.Lhex_done:
    ret

/* _Noreturn void rt_kernel_panic(const uint8_t *msg, size_t len, const char *where) */
.global rt_kernel_panic
.type rt_kernel_panic, @function
rt_kernel_panic:
    cli
    mov r12, rdi                    /* msg */
    mov r13, rsi                    /* len */
    mov r14, rdx                    /* where */

    /* Check IA32_GS_BASE for task-context soft-trap Functional Recovery (FRR) */
    mov ecx, 0xc0000101
    rdmsr
    shl rdx, 32
    or  rax, rdx
    test rax, rax
    jz .Lhard_panic
    cmp dword ptr [rax + CL_SCHEMA_VERSION], 3
    jne .Lhard_panic
    cmp qword ptr [rax + CL_KERNEL_RSP], 0
    je .Lhard_panic
    cmp byte ptr [rax + CL_ACTIVE_IDX], 0xff
    je .Lhard_panic
    cmp byte ptr [rax + CL_IN_RECOVERY], 0
    jne .Lhard_panic

    mov qword ptr [rax + CL_SOFT_TRAP_MSG_PTR], r12
    mov qword ptr [rax + CL_SOFT_TRAP_MSG_LEN], r13
    mov qword ptr [rax + CL_SOFT_TRAP_WHERE_PTR], r14
    mov rsp, qword ptr [rax + CL_KERNEL_RSP]
    mov rdi, rax
    mov rsi, qword ptr [rax + CL_TX_RING_PTR]
    mov rdx, qword ptr [rax + CL_RX_RING_PTR]
    mov rcx, 0xfe
    mov r8,  r13
    mov r9,  r12
    and rsp, -16
    call onUserFault

.Lhard_panic:
    /* If called from any AP (CL_BOOT_CORE_ID != 0), never touch COM1; just halt. */
    test rax, rax
    jz .Lbsp_panic
    cmp byte ptr [rax + CL_BOOT_CORE_ID], 0
    je .Lbsp_panic
.Lap_panic_halt:
    hlt
    jmp .Lap_panic_halt

.Lbsp_panic:
    lea rsi, [rip + msg_panic_prefix]
    call .Luart_puts_z

    xor ebx, ebx
.Lpanic_msg_loop:
    cmp rbx, r13
    jae .Lpanic_msg_done
    mov al, byte ptr [r12 + rbx]
    call .Luart_putc
    inc rbx
    jmp .Lpanic_msg_loop
.Lpanic_msg_done:
    test r14, r14
    jz .Lpanic_eol
    lea rsi, [rip + msg_panic_at]
    call .Luart_puts_z
    mov rsi, r14
    call .Luart_puts_z
.Lpanic_eol:
    lea rsi, [rip + msg_crlf]
    call .Luart_puts_z
.Lbsp_panic_halt:
    hlt
    jmp .Lbsp_panic_halt
.size rt_kernel_panic, . - rt_kernel_panic

.global memcpy
.type memcpy, @function
memcpy:
    cld
    mov rax, rdi
    mov rcx, rdx
    rep movsb
    ret
.size memcpy, . - memcpy

.global memset
.type memset, @function
memset:
    cld
    mov r8, rdi
    mov eax, esi
    mov rcx, rdx
    rep stosb
    mov rax, r8
    ret
.size memset, . - memset

.global memmove
.type memmove, @function
memmove:
    mov rax, rdi
    test rdx, rdx
    jz .Lmemmove_done
    cmp rdi, rsi
    je .Lmemmove_done
    jb .Lmemmove_fwd
    lea rcx, [rsi + rdx]
    cmp rdi, rcx
    jae .Lmemmove_fwd
    lea rdi, [rdi + rdx - 1]
    lea rsi, [rsi + rdx - 1]
    mov rcx, rdx
    std
    rep movsb
    cld
    ret
.Lmemmove_fwd:
    cld
    mov rcx, rdx
    rep movsb
.Lmemmove_done:
    ret
.size memmove, . - memmove

.section .rodata
.align 8
exc_stub_table:
    .quad isr_exc_0,  isr_exc_1,  isr_exc_2,  isr_exc_3
    .quad isr_exc_4,  isr_exc_5,  isr_exc_6,  isr_exc_7
    .quad isr_exc_8,  isr_exc_9,  isr_exc_10, isr_exc_11
    .quad isr_exc_12, isr_exc_13, isr_exc_14, isr_exc_15
    .quad isr_exc_16, isr_exc_17, isr_exc_18, isr_exc_19
    .quad isr_exc_20, isr_exc_21, isr_exc_22, isr_exc_23
    .quad isr_exc_24, isr_exc_25, isr_exc_26, isr_exc_27
    .quad isr_exc_28, isr_exc_29, isr_exc_30, isr_exc_31

msg_exc_prefix:   .asciz "[EXC vec=0x"
msg_exc_err:      .asciz " err=0x"
msg_exc_rip:      .asciz " rip=0x"
msg_exc_cr2:      .asciz " cr2=0x"
msg_exc_cs:       .asciz " cs=0x"
msg_exc_rsp:      .asciz " rsp=0x"
msg_exc_end:      .asciz "]\r\n"
msg_panic_prefix: .asciz "PANIC: "
msg_panic_at:     .asciz " at "
msg_crlf:         .asciz "\r\n"
