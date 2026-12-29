/* boot/trap.S -- Single-stack x86_64 syscall, timer preemption, VirtIO IRQ & TCB resume */
.intel_syntax noprefix

/* LXL_STATE_MARK, of this kernel's sources (scripts/state_mark.py). */
.include "state_mark.inc"

.extern onSyscallTrap
.extern onTimerPreempt
.extern onVirtioBlkIrq
.extern onUserFault
.extern onIpiWakeFromUser

/* CoreLocal prefix offsets (must match kernel/tcb.lxl CoreLocal) */
.equ CL_TICKS,         0
.equ CL_KERNEL_RSP,    8
.equ CL_ACTIVE_TCB,    16
.equ CL_SCRATCH_RSP,   24
.equ CL_ACTIVE_CR3,    32
.equ CL_ACTIVE_FS,     40
.equ CL_TX_RING_PTR,   48
.equ CL_RX_RING_PTR,   56
.equ CL_LAST_FPU_TCB,        64
.equ CL_FPU_POOL_PTR,        72
.equ CL_CORE_ID,             140
.equ CL_ACTIVE_IDX,          142
.equ CL_BOOT_CORE_ID,        143
.equ CL_SCHEMA_VERSION,      144
.equ CL_IN_RECOVERY,         148
.equ CL_IN_COMMIT_SECTION,   149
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
.equ CL_NVME_IRQS,           240
.equ CL_HAS_XSAVEOPT,        252
.equ CL_VFIO_IRQ_PENDING,      254
.equ CL_HAS_PCID,              255
.equ CL_VFIO_IRQS,           264
.equ CL_LAST_TSC,            272
.equ CL_NEXT_QUANTUM_TSC,    280
.equ CL_MWAIT_ADDR,          288
.equ CL_MWAIT_HINT,          296
.equ CL_MWAIT_EXPECTED,      300
.equ CL_ARMED_DEADLINE_TSC,  304
.equ CL_HHDM_BASE,           112
.equ CL_IN_USER_MODE,        424
.equ CL_PENDING_INVLPG_CR3,  432
.equ CL_PENDING_INVLPG_VA,   440
.equ CL_PENDING_INVLPG_CNT,  568
.equ CL_FAST_CLK_VCPU_VA,    576
.equ CL_FAST_CLK_BOOT_NS,    584
.equ CL_FAST_CLK_LAST_NS,    592
.equ CL_SIG_FPU_HVA0,        600
.equ CL_SIG_FPU_HVA1,        608
.equ CL_LEXVM_TABLE_PHYS,    616
.equ CL_LEXVM_VMEXITS,       624
.equ CL_INPUT_IRQ_PENDING,   632
.equ CL_LEXVM_PENDING_EXIT,  633
.equ CL_ACTIVE_GS,           640
.equ CL_RESUME_TSC,    648     /* when a thread was last given the CPU */

/* SavedRegs / Tcb prefix offsets (must match kernel/tcb.lxl SavedRegs & Tcb) */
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
.equ REG_FSBASE,       144
.equ REG_CR3,          152
.equ TCB_ENTRY_MODE,   160
.equ TCB_FPU_USED,     161
.equ TCB_FPU_PTR,      192
/* The trampoline of a live swap and its data page (lxl_swap_tramp below). */
.equ SWAP_CODE_VA, 0xffffffff83000000
.equ SWAP_DATA_VA, 0xffffffff83001000
.equ TCB_PCID_VALID,   201
.equ TCB_PCID,         202
.equ TCB_GSBASE,       608

.section .text

.macro RDTSC_STORE
    rdtsc; shl rdx, 32; or rax, rdx; mov qword ptr gs:[CL_LAST_TSC], rax
.endm

.macro EOI_X2APIC
    mov ecx, 0x0000080b; xor eax, eax; xor edx, edx; wrmsr
.endm

/* =========================================================================
 * 1. FAST SYSCALL ENTRY (Ring 3 `syscall` -> MSR_LSTAR)
 * ========================================================================= */
/* What the kernel's own code cannot name: kernel/hotswap.lxl reads these four words from
   just below syscall_entry. */
.align 16
lxl_swap_info:
    .quad LXL_STATE_MARK
    .quad lxl_swap_tramp
    .quad lxl_swap_tramp_end - lxl_swap_tramp
    .long lxl_swap_tramp_nmi - lxl_swap_tramp
    .long lxl_swap_tramp_halt - lxl_swap_tramp

.global syscall_entry
.align 16
syscall_entry:
    swapgs
    cmp rax, 228
    je .Lfast_clk_check
.Lnormal_syscall:
    mov dword ptr gs:[CL_IN_USER_MODE], 0
    mov qword ptr gs:[CL_SCRATCH_RSP], rsp
    mov rsp, qword ptr gs:[CL_KERNEL_RSP]
    mov qword ptr gs:[CL_LAST_SYSCALL_NO], rax
    mov byte ptr  gs:[CL_IN_COMMIT_SECTION], 0

    push r15
    mov r15, qword ptr gs:[CL_ACTIVE_TCB]

    mov qword ptr [r15 + REG_RAX],    rax
    mov qword ptr [r15 + REG_RBX],    rbx
    mov qword ptr [r15 + REG_RCX],    rcx
    mov qword ptr [r15 + REG_RDX],    rdx
    RDTSC_STORE
    mov qword ptr [r15 + REG_RSI],    rsi
    mov qword ptr [r15 + REG_RDI],    rdi
    mov qword ptr [r15 + REG_RBP],    rbp
    mov qword ptr [r15 + REG_R8],     r8
    mov qword ptr [r15 + REG_R9],     r9
    mov qword ptr [r15 + REG_R10],    r10
    mov qword ptr [r15 + REG_R11],    r11
    mov qword ptr [r15 + REG_R12],    r12
    mov qword ptr [r15 + REG_R13],    r13
    mov qword ptr [r15 + REG_R14],    r14
    mov qword ptr [r15 + REG_RIP],    rcx
    mov qword ptr [r15 + REG_RFLAGS], r11

    mov rax, qword ptr gs:[CL_SCRATCH_RSP]
    mov qword ptr [r15 + REG_RSP],    rax
    pop rax
    mov qword ptr [r15 + REG_R15],    rax

    mov byte ptr  [r15 + TCB_ENTRY_MODE], 1 /* MODE_SYSRET = 1 */

    rdgsbase rdi
    mov rsi, qword ptr [rdi + CL_TX_RING_PTR]
    mov rdx, qword ptr [rdi + CL_RX_RING_PTR]
    and rsp, -16
    call onSyscallTrap

.Lfast_clk_check:
    cmp rdi, 1
    jne .Lnormal_syscall
    test rsi, 7
    jnz .Lnormal_syscall
    mov qword ptr gs:[CL_SCRATCH_RSP], rsp
    mov rsp, qword ptr gs:[CL_KERNEL_RSP]
    push rcx; push rdx; push r8; push r9; push r10
    mov ecx, esi; and ecx, 0xfff
    cmp ecx, 4080; ja .Lclk_fallback
    mov r8, qword ptr gs:[CL_FAST_CLK_VCPU_VA]
    test r8, r8; jz .Lclk_fallback
    /* Walk 4-level user PT for rsi -> writable 4K phys page */
    mov r10, qword ptr gs:[CL_ACTIVE_TCB]
    mov r9, qword ptr [r10 + REG_CR3]
    mov r10, qword ptr gs:[CL_HHDM_BASE]
    mov rax, rsi; shr rax, 47
    test rax, rax; jnz .Lclk_fallback
    mov rax, rsi; shr rax, 39
    add r9, r10
    mov rax, qword ptr [r9 + rax * 8]
    mov edx, eax; and edx, 5; cmp edx, 5; jne .Lclk_fallback
    movabs rcx, 0x000ffffffffff000
    and rax, rcx; add rax, r10
    mov r9, rsi; shr r9, 30; and r9d, 511
    mov rax, qword ptr [rax + r9 * 8]
    mov edx, eax; and edx, 0x85; cmp edx, 5; jne .Lclk_fallback
    and rax, rcx; add rax, r10
    mov r9, rsi; shr r9, 21; and r9d, 511
    mov rax, qword ptr [rax + r9 * 8]
    mov edx, eax; and edx, 0x85; cmp edx, 5; jne .Lclk_fallback
    and rax, rcx; add rax, r10
    mov r9, rsi; shr r9, 12; and r9d, 511
    mov rax, qword ptr [rax + r9 * 8]
    mov edx, eax; and edx, 0x687; cmp edx, 7; jne .Lclk_fallback
    and rax, rcx
    add r10, rax
    /* r8 = vcpu_time_info, r10 = writable user page HHDM */
    mov r9d, dword ptr [r8 + 0]
    test r9d, 1; jnz .Lclk_fallback
    rdtsc; shl rdx, 32; or rax, rdx
    mov qword ptr gs:[CL_LAST_TSC], rax
    sub rax, qword ptr [r8 + 8]; jae .Lclk_sh; xor eax, eax
.Lclk_sh:
    mov cl, byte ptr [r8 + 28]; test cl, cl; js .Lclk_rsh
    shl rax, cl; jmp .Lclk_mul
.Lclk_rsh:
    neg cl; shr rax, cl
.Lclk_mul:
    push r10
    mov r10d, dword ptr [r8 + 24]
    mul r10
    shrd rax, rdx, 32
    add rax, qword ptr [r8 + 16]
    cmp r9d, dword ptr [r8 + 0]; jne .Lclk_fallback_pop
    cmp rax, qword ptr gs:[CL_FAST_CLK_LAST_NS]; jae .Lclk_upd
    mov rax, qword ptr gs:[CL_FAST_CLK_LAST_NS]; jmp .Lclk_sub
.Lclk_upd:
    mov qword ptr gs:[CL_FAST_CLK_LAST_NS], rax
.Lclk_sub:
    sub rax, qword ptr gs:[CL_FAST_CLK_BOOT_NS]; jae .Lclk_div; xor eax, eax
.Lclk_div:
    xor edx, edx; mov r10d, 1000000000; div r10
    pop r9
    mov ecx, esi; and ecx, 0xfff
    mov qword ptr [r9 + rcx], rax
    mov qword ptr [r9 + rcx + 8], rdx
    pop r10; pop r9; pop r8; pop rdx; pop rcx
    mov rsp, qword ptr gs:[CL_SCRATCH_RSP]
    xor eax, eax
    swapgs
    sysretq
.Lclk_fallback_pop:
    pop r10
.Lclk_fallback:
    pop r10; pop r9; pop r8; pop rdx; pop rcx
    mov rsp, qword ptr gs:[CL_SCRATCH_RSP]
    mov eax, 228
    jmp .Lnormal_syscall

/* =========================================================================
 * 2. VECTOR 0x20: x2APIC 1 ms PERIODIC TIMER
 * ========================================================================= */
.global isr_apic_timer
.align 16
isr_apic_timer:
    test byte ptr [rsp + 8], 3
    jnz .Ltimer_from_user

    /* Interrupted Ring 0 `sti; hlt; cli` idle wait */
    push rax; push rcx; push rdx
    RDTSC_STORE
    mov qword ptr gs:[CL_ARMED_DEADLINE_TSC], 0
    EOI_X2APIC
    pop rdx; pop rcx; pop rax
    iretq

.Ltimer_from_user:
    swapgs
    cld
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

    mov rax, qword ptr [rsp + 0]
    mov qword ptr [r15 + REG_RIP], rax
    mov rax, qword ptr [rsp + 16]
    mov qword ptr [r15 + REG_RFLAGS], rax
    mov rax, qword ptr [rsp + 24]
    mov qword ptr [r15 + REG_RSP], rax
    mov byte ptr  [r15 + TCB_ENTRY_MODE], 0 /* MODE_IRET = 0 */

    mov rsp, qword ptr gs:[CL_KERNEL_RSP]
    RDTSC_STORE
    EOI_X2APIC

    rdgsbase rdi
    mov rsi, qword ptr [rdi + CL_TX_RING_PTR]
    mov rdx, qword ptr [rdi + CL_RX_RING_PTR]
    and rsp, -16
    call onTimerPreempt

/* =========================================================================
 * 2B. VECTOR 0x21: IPI_WAKE_VECTOR (cross-core tickless idle wakeup)
 * ========================================================================= */
.global isr_ipi_wake
.align 16
isr_ipi_wake:
    test byte ptr [rsp + 8], 3
    jnz .Lipi_wake_from_user
    push rax; push rcx; push rdx
    RDTSC_STORE
    EOI_X2APIC
    pop rdx; pop rcx; pop rax
    iretq
.Lipi_wake_from_user:
    swapgs
    mov dword ptr gs:[CL_IN_USER_MODE], 0
    push rbp
    push rax
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    RDTSC_STORE
    EOI_X2APIC
    cld
    rdgsbase rdi
    mov rbp, rsp
    mov rsi, qword ptr [rbp + 80]   /* the interrupted rip, above the ten pushes */
    and rsp, -16
    call onIpiWakeFromUser
    mov r10d, eax
    rdgsbase rdi
    mov ecx, dword ptr [rdi + CL_PENDING_INVLPG_CNT]
    test ecx, ecx
    jz .Lipi_no_invlpg
    mov dword ptr [rdi + CL_PENDING_INVLPG_CNT], 0
    mov rax, qword ptr [rdi + CL_PENDING_INVLPG_CR3]
    cmp rax, qword ptr [rdi + CL_ACTIVE_CR3]
    jne .Lipi_no_invlpg
    cmp ecx, 16
    ja .Lipi_no_invlpg
    xor r8d, r8d
.Lipi_invlpg_loop:
    mov r9, qword ptr [rdi + r8 * 8 + CL_PENDING_INVLPG_VA]
    invlpg [r9]
    inc r8d
    cmp r8d, ecx
    jb .Lipi_invlpg_loop
.Lipi_no_invlpg:
    test r10d, r10d
    jnz .Lipi_preempt_user
    mov dword ptr gs:[CL_IN_USER_MODE], 1
    rdtsc; shl rdx, 32; or rax, rdx; mov qword ptr gs:[CL_RESUME_TSC], rax   /* both restored below */
    mov rsp, rbp
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rax
    pop rbp
    swapgs
    iretq
.Lipi_preempt_user:
    cmp qword ptr gs:[CL_ACTIVE_TCB], 0
    jz .Lipi_enter_sched
    mov rsp, rbp
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rax
    pop rbp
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
    mov rax, qword ptr [rsp + 0]
    mov qword ptr [r15 + REG_RIP], rax
    mov rax, qword ptr [rsp + 16]
    mov qword ptr [r15 + REG_RFLAGS], rax
    mov rax, qword ptr [rsp + 24]
    mov qword ptr [r15 + REG_RSP], rax
    mov byte ptr  [r15 + TCB_ENTRY_MODE], 0 /* MODE_IRET = 0 */
.Lipi_enter_sched:
    mov rsp, qword ptr gs:[CL_KERNEL_RSP]
    rdgsbase rdi
    mov rsi, qword ptr [rdi + CL_TX_RING_PTR]
    mov rdx, qword ptr [rdi + CL_RX_RING_PTR]
    mov ecx, 0x21
    xor r8d, r8d
    xor r9d, r9d
    and rsp, -16
    call onUserFault

/* =========================================================================
 * 3. VECTOR 0x30: PER-CORE VIRTIO-BLK MSI-X COMPLETION
 * ========================================================================= */
.global isr_virtio_blk
.align 16
isr_virtio_blk:
    test byte ptr [rsp + 8], 3
    jnz .Lvirtio_from_user

    /* Fired during Ring 0 `sti; hlt; cli` idle wait: send EOI and return to scheduleNext loop! */
    push rax; push rcx; push rdx
    RDTSC_STORE
    EOI_X2APIC
    pop rdx; pop rcx; pop rax
    iretq

.Lvirtio_from_user:
    swapgs
    cld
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

    mov rax, qword ptr [rsp + 0]
    mov qword ptr [r15 + REG_RIP], rax
    mov rax, qword ptr [rsp + 16]
    mov qword ptr [r15 + REG_RFLAGS], rax
    mov rax, qword ptr [rsp + 24]
    mov qword ptr [r15 + REG_RSP], rax
    mov byte ptr  [r15 + TCB_ENTRY_MODE], 0

    mov rsp, qword ptr gs:[CL_KERNEL_RSP]
    EOI_X2APIC
    RDTSC_STORE
    rdgsbase rdi
    mov rsi, qword ptr [rdi + CL_TX_RING_PTR]
    mov rdx, qword ptr [rdi + CL_RX_RING_PTR]
    and rsp, -16
    call onVirtioBlkIrq

/* =========================================================================
 * 3B. VECTOR 0x34: PER-CORE NVME MSI-X COMPLETION
 * ========================================================================= */
.global isr_nvme_irq
.align 16
isr_nvme_irq:
    test byte ptr [rsp + 8], 3
    jnz .Lnvme_from_user

    push rax; push rcx; push rdx
    RDTSC_STORE
    inc qword ptr gs:[CL_NVME_IRQS]
    EOI_X2APIC
    pop rdx; pop rcx; pop rax
    iretq

.Lnvme_from_user:
    swapgs
    push rax; push rcx; push rdx
    RDTSC_STORE
    inc qword ptr gs:[CL_NVME_IRQS]
    EOI_X2APIC
    pop rdx; pop rcx; pop rax
    swapgs
    iretq

/* =========================================================================
 * 3C. VECTORS 0x35..0x38 & 0x3b..0x3e: LEXVFIO RING-3 MSI/MSI-X FORWARDING
 * Each VFIO device slot (0..7) gets a distinct LAPIC vector so kernel IRQ
 * accounting and LXL_CQE_IRQ routing identify the exact controller/device.
 * ========================================================================= */
.macro VFIO_ISR_STUB vec, slot, sym
.global \sym
.align 16
\sym:
    test byte ptr [rsp + 8], 3
    jnz .Lvfio_user\@

    /* Fired during Ring 0 `sti; hlt; cli` idle wait: record pending mask bit, ACK EOI, return to scheduleNext */
    push rax; push rcx; push rdx
    RDTSC_STORE
    inc qword ptr gs:[CL_VFIO_IRQS]
    mov al, (1 << \slot)
    or byte ptr gs:[CL_VFIO_IRQ_PENDING], al
    EOI_X2APIC
    pop rdx; pop rcx; pop rax
    iretq

.Lvfio_user\@:
    swapgs
    cld
    mov dword ptr gs:[CL_IN_USER_MODE], 0
    inc qword ptr gs:[CL_VFIO_IRQS]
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

    mov rax, qword ptr [rsp + 0]
    mov qword ptr [r15 + REG_RIP], rax
    mov rax, qword ptr [rsp + 16]
    mov qword ptr [r15 + REG_RFLAGS], rax
    mov rax, qword ptr [rsp + 24]
    mov qword ptr [r15 + REG_RSP], rax
    mov byte ptr  [r15 + TCB_ENTRY_MODE], 0

    mov rsp, qword ptr gs:[CL_KERNEL_RSP]
    EOI_X2APIC
    RDTSC_STORE
    rdgsbase rdi
    mov rsi, qword ptr [rdi + CL_TX_RING_PTR]
    mov rdx, qword ptr [rdi + CL_RX_RING_PTR]
    mov ecx, \vec
    xor r8d, r8d
    xor r9d, r9d
    and rsp, -16
    call onUserFault
.endm

VFIO_ISR_STUB 0x35, 0, isr_vfio_irq
VFIO_ISR_STUB 0x36, 1, isr_vfio_irq1
VFIO_ISR_STUB 0x37, 2, isr_vfio_irq2
VFIO_ISR_STUB 0x38, 3, isr_vfio_irq3
VFIO_ISR_STUB 0x3b, 4, isr_vfio_irq4
VFIO_ISR_STUB 0x3c, 5, isr_vfio_irq5
VFIO_ISR_STUB 0x3d, 6, isr_vfio_irq6
VFIO_ISR_STUB 0x3e, 7, isr_vfio_irq7

/* =========================================================================
 * 3D. VECTORS 0x39/0x3a: i8042 PS/2 keyboard + mouse IRQ pending latch.
 * The scheduler drains the i8042 output buffer on Core 0 after EOI.
 * ========================================================================= */
.global isr_i8042
.align 16
isr_i8042:
    test byte ptr [rsp + 8], 3
    jnz .Li8042_user
    push rax; push rcx; push rdx
    mov byte ptr gs:[CL_INPUT_IRQ_PENDING], 1
    EOI_X2APIC
    pop rdx; pop rcx; pop rax
    iretq
.Li8042_user:
    swapgs
    push rax; push rcx; push rdx
    mov byte ptr gs:[CL_INPUT_IRQ_PENDING], 1
    EOI_X2APIC
    pop rdx; pop rcx; pop rax
    swapgs
    iretq

/* =========================================================================
 * 4. RESUME TCB: lxl_resume_tcb(rdi = &CoreLocal, rsi = &Tcb): never
 * ========================================================================= */
.global lxl_resume_tcb
.align 16
lxl_resume_tcb:
    cli
    test rsi, rsi
    jz lxl_recover_to_scheduler
    cmp rsi, 1
    je lxl_do_hotswap
    cmp rsi, 2
    je lxl_do_mwait_idle
    cmp rsi, 3
    je lxl_acpi_poweroff
    cmp rsi, 4
    je lxl_do_svm_vmrun
    cmp rsi, 5
    je lxl_drain_and_resume
    cmp rsi, 6
    je lxl_replay_syscall
    mov qword ptr [rdi + CL_ACTIVE_TCB], rsi

    mov ecx, dword ptr [rdi + CL_PENDING_INVLPG_CNT]
    test ecx, ecx
    jz .Lno_pending_invlpg
    mov dword ptr [rdi + CL_PENDING_INVLPG_CNT], 0
    mov rax, qword ptr [rdi + CL_PENDING_INVLPG_CR3]
    cmp rax, qword ptr [rdi + CL_ACTIVE_CR3]
    jne .Lno_pending_invlpg
    cmp ecx, 16
    ja .Lno_pending_invlpg
    xor r8d, r8d
.Lresume_invlpg_loop:
    mov r9, qword ptr [rdi + r8 * 8 + CL_PENDING_INVLPG_VA]
    invlpg [r9]
    inc r8d
    cmp r8d, ecx
    jb .Lresume_invlpg_loop
.Lno_pending_invlpg:

    mov rax, qword ptr [rsi + REG_CR3]
    cmp byte ptr [rdi + CL_HAS_PCID], 0
    je  .Lcheck_cr3
    movzx ecx, byte ptr [rsi + TCB_PCID]
    and rcx, 0xfff
    or  rax, rcx
    cmp byte ptr [rsi + TCB_PCID_VALID], 0
    je  .Lwrite_cr3_flush_pcid
.Lcheck_cr3:
    cmp rax, qword ptr [rdi + CL_ACTIVE_CR3]
    je .Lsame_cr3
    mov qword ptr [rdi + CL_ACTIVE_CR3], rax
    cmp byte ptr [rdi + CL_HAS_PCID], 0
    je  .Lwrite_cr3_plain
    mov rcx, 1
    shl rcx, 63
    or  rax, rcx
    jmp .Lwrite_cr3_plain
.Lwrite_cr3_flush_pcid:
    mov qword ptr [rdi + CL_ACTIVE_CR3], rax
    mov byte ptr [rsi + TCB_PCID_VALID], 1
.Lwrite_cr3_plain:
    mov cr3, rax
.Lsame_cr3:

    mov rax, qword ptr [rsi + REG_FSBASE]
    cmp rax, qword ptr [rdi + CL_ACTIVE_FS]
    je .Lsame_fs
    mov qword ptr [rdi + CL_ACTIVE_FS], rax
    wrfsbase rax
.Lsame_fs:

    mov rax, qword ptr [rsi + TCB_GSBASE]
    cmp rax, qword ptr [rdi + CL_ACTIVE_GS]
    je .Lsame_gs
    mov qword ptr [rdi + CL_ACTIVE_GS], rax
    mov rdx, rax
    shr rdx, 32
    mov ecx, 0xc0000102                 /* MSR_KERNEL_GS_BASE */
    wrmsr
.Lsame_gs:

    /* Save live FPU/XMM/AVX XSAVE state into user rt_sigframe if a signal handler is being entered */
    mov r8, qword ptr [rdi + CL_SIG_FPU_HVA0]
    test r8, r8
    jz .Lno_sig_fpu
    mov qword ptr [rdi + CL_SIG_FPU_HVA0], 0
    mov r9, qword ptr [rdi + CL_SIG_FPU_HVA1]
    mov qword ptr [rdi + CL_SIG_FPU_HVA1], 0
    mov r11, qword ptr [rsi + TCB_FPU_PTR]
    test r11, r11
    jz .Lno_sig_fpu
    cld
    push rdi
    push rsi
    lea rdi, [r11 + 512]
    xor eax, eax
    mov ecx, 40
    rep stosq
    stosd
    mov eax, 7
    xor edx, edx
    xsave64 [r11]
    lea rdi, [r11 + 464]
    xor eax, eax
    mov ecx, 6
    rep stosq
    xor ecx, ecx
    xgetbv
    and eax, 7
    mov dword ptr [r11 + 464], 0x46505853
    test eax, 4
    jz .Lsig_fpu_no_avx
    mov dword ptr [r11 + 468], 836
    mov qword ptr [r11 + 472], 7
    mov dword ptr [r11 + 480], 832
    mov dword ptr [r11 + 832], 0x46505845
    mov r10d, 836
    jmp .Lsig_fpu_copy
.Lsig_fpu_no_avx:
    mov dword ptr [r11 + 468], 580
    mov qword ptr [r11 + 472], 3
    mov dword ptr [r11 + 480], 576
    mov dword ptr [r11 + 576], 0x46505845
    mov r10d, 580
.Lsig_fpu_copy:
    mov rax, r8
    and rax, 0xfff
    mov rcx, 4096
    sub rcx, rax
    cmp rcx, r10
    jb .Lsig_fpu_split
    mov rdi, r8
    mov rsi, r11
    mov rcx, r10
    shr rcx, 2
    rep movsd
    jmp .Lsig_fpu_copied
.Lsig_fpu_split:
    mov rdx, rcx
    shr rcx, 2
    mov rdi, r8
    mov rsi, r11
    rep movsd
    test r9, r9
    jz .Lsig_fpu_copied
    mov rcx, r10
    sub rcx, rdx
    shr rcx, 2
    mov rdi, r9
    rep movsd
.Lsig_fpu_copied:
    pop rsi
    pop rdi
    mov qword ptr [rdi + CL_LAST_FPU_TCB], 0
.Lno_sig_fpu:

    /* Lazy per-TCB FPU/SSE/AVX XSAVE context save/restore (0 XMM/YMM registers touched) */
    cmp rsi, qword ptr [rdi + CL_LAST_FPU_TCB]
    je .Lsame_fpu

    mov r8, qword ptr [rdi + CL_LAST_FPU_TCB]
    test r8, r8
    jz .Lload_new_fpu
    mov rcx, qword ptr [r8 + TCB_FPU_PTR]
    test rcx, rcx
    jz .Lload_new_fpu
    mov eax, 0xe7
    xor edx, edx
    cmp byte ptr [rdi + CL_HAS_XSAVEOPT], 0
    je .Lsave_fpu_plain
    xsaveopt64 [rcx]
    jmp .Lsave_fpu_done
.Lsave_fpu_plain:
    xsave64 [rcx]
.Lsave_fpu_done:
    mov byte ptr [r8 + TCB_FPU_USED], 1

.Lload_new_fpu:
    mov rcx, qword ptr [rsi + TCB_FPU_PTR]
    test rcx, rcx
    jz .Ldone_fpu
    cmp byte ptr [rsi + TCB_FPU_USED], 0
    je .Linit_new_fpu
    mov rax, qword ptr [rcx + 512]
    test rax, -4
    jz .Lxrstor_ready
    push rcx
    xor ecx, ecx
    xgetbv
    pop rcx
    and eax, 0xe7
    and qword ptr [rcx + 512], rax
.Lxrstor_ready:
    mov eax, 0xe7
    xor edx, edx
    xrstor64 [rcx]
    jmp .Ldone_fpu

.Linit_new_fpu:
    lea rcx, [rip + default_xsave_zero]
    mov eax, 0xe7
    xor edx, edx
    xrstor64 [rcx]
    ldmxcsr dword ptr [rip + default_mxcsr]

.Ldone_fpu:
    mov qword ptr [rdi + CL_LAST_FPU_TCB], rsi
.Lsame_fpu:

    mov rsp, qword ptr [rdi + CL_KERNEL_RSP]

    mov rcx, qword ptr [rdi + CL_NEXT_QUANTUM_TSC]
    test rcx, rcx
    jz .Lskip_arm_deadline
    rdtsc
    shl rdx, 32
    or  rax, rdx
    mov qword ptr [rdi + CL_LAST_TSC], rax
    mov qword ptr [rdi + CL_RESUME_TSC], rax
    mov r8, qword ptr [rdi + CL_ARMED_DEADLINE_TSC]
    test r8, r8
    jz .Larm_new_deadline
    cmp rax, r8
    jb .Lskip_arm_deadline
.Larm_new_deadline:
    add rax, rcx
    mov qword ptr [rdi + CL_ARMED_DEADLINE_TSC], rax
    mov rdx, rax
    shr rdx, 32
    mov ecx, 0x000006e0
    wrmsr
.Lskip_arm_deadline:
    mov dword ptr [rdi + CL_IN_USER_MODE], 1
    cmp byte ptr [rsi + TCB_ENTRY_MODE], 1
    je .Lexit_via_sysret

    /* Full iretq exit */
    push 0x1b
    push qword ptr [rsi + REG_RSP]
    mov rax, qword ptr [rsi + REG_RFLAGS]
    or  rax, 0x200
    push rax
    push 0x23
    push qword ptr [rsi + REG_RIP]

    mov rax, qword ptr [rsi + REG_RAX]
    mov rbx, qword ptr [rsi + REG_RBX]
    mov rcx, qword ptr [rsi + REG_RCX]
    mov rdx, qword ptr [rsi + REG_RDX]
    mov rdi, qword ptr [rsi + REG_RDI]
    mov rbp, qword ptr [rsi + REG_RBP]
    mov r8,  qword ptr [rsi + REG_R8]
    mov r9,  qword ptr [rsi + REG_R9]
    mov r10, qword ptr [rsi + REG_R10]
    mov r11, qword ptr [rsi + REG_R11]
    mov r12, qword ptr [rsi + REG_R12]
    mov r13, qword ptr [rsi + REG_R13]
    mov r14, qword ptr [rsi + REG_R14]
    mov r15, qword ptr [rsi + REG_R15]
    mov rsi, qword ptr [rsi + REG_RSI]

    swapgs
    iretq

.Lexit_via_sysret:
    /* Defuse Intel CVE-2012-0217 non-canonical RCX privilege-escalation trap */
    mov rcx, qword ptr [rsi + REG_RIP]
    mov rax, rcx
    sar rax, 47
    jnz .Lforce_iret_fallback

    mov r11, qword ptr [rsi + REG_RFLAGS]
    or  r11, 0x200

    mov rax, qword ptr [rsi + REG_RAX]
    mov rbx, qword ptr [rsi + REG_RBX]
    mov rdx, qword ptr [rsi + REG_RDX]
    mov rdi, qword ptr [rsi + REG_RDI]
    mov rbp, qword ptr [rsi + REG_RBP]
    mov r8,  qword ptr [rsi + REG_R8]
    mov r9,  qword ptr [rsi + REG_R9]
    mov r10, qword ptr [rsi + REG_R10]
    mov r12, qword ptr [rsi + REG_R12]
    mov r13, qword ptr [rsi + REG_R13]
    mov r14, qword ptr [rsi + REG_R14]
    mov r15, qword ptr [rsi + REG_R15]
    mov rsp, qword ptr [rsi + REG_RSP]
    mov rsi, qword ptr [rsi + REG_RSI]

    swapgs
    sysretq

.Lforce_iret_fallback:
    mov byte ptr [rsi + TCB_ENTRY_MODE], 0
    jmp lxl_resume_tcb

.global lxl_recover_to_scheduler
.align 16
lxl_recover_to_scheduler:
    cli
    mov rsp, qword ptr [rdi + CL_KERNEL_RSP]
    mov rsi, qword ptr [rdi + CL_TX_RING_PTR]
    mov rdx, qword ptr [rdi + CL_RX_RING_PTR]
    mov rcx, 0xff
    xor r8d, r8d
    xor r9d, r9d
    and rsp, -16
    call onUserFault

.align 16
lxl_drain_and_resume:
    cli
    mov rsp, qword ptr [rdi + CL_KERNEL_RSP]
    mov rsi, qword ptr [rdi + CL_TX_RING_PTR]
    mov rdx, qword ptr [rdi + CL_RX_RING_PTR]
    mov rcx, 0x21
    xor r8d, r8d
    xor r9d, r9d
    and rsp, -16
    call onUserFault

.align 16
lxl_replay_syscall:
    cli
    mov rsp, qword ptr [rdi + CL_KERNEL_RSP]
    mov rsi, qword ptr [rdi + CL_TX_RING_PTR]
    mov rdx, qword ptr [rdi + CL_RX_RING_PTR]
    and rsp, -16
    call onSyscallTrap

.global lxl_do_mwait_idle
.align 16
lxl_do_mwait_idle:
    cli
    mov rax, qword ptr [rdi + CL_MWAIT_ADDR]
    xor ecx, ecx
    xor edx, edx
    monitor
    mov ecx, dword ptr [rax]
    cmp ecx, dword ptr [rdi + CL_MWAIT_EXPECTED]
    jne .Lmwait_done
    mov eax, dword ptr [rdi + CL_MWAIT_HINT]
    mov ecx, 1
    sti
    mwait
    cli
.Lmwait_done:
    rdtsc
    shl rdx, 32
    or  rax, rdx
    mov qword ptr [rdi + CL_LAST_TSC], rax
    jmp lxl_recover_to_scheduler

.global lxl_do_hotswap
.align 16
lxl_do_hotswap:
    cli
    mov rsp, qword ptr [rdi + CL_KERNEL_RSP]
    mov rsi, qword ptr [rdi + CL_TX_RING_PTR]
    mov rdx, qword ptr [rdi + CL_RX_RING_PTR]
    and rsp, -16
    mov rax, SWAP_CODE_VA
    jmp rax

/* -------------------------------------------------------------------------
 * The switch to another kernel (kernel/hotswap.lxl, docs/LEXNET_PLAN.md 11).
 * This code is not run here: it is copied to a page of its own at SWAP_CODE_VA,
 * outside every kernel image, so it is position independent. Every core comes
 * here with interrupts off, rdi = its CoreLocal, rsi and rdx = its rings, and
 * leaves for the new kernel with them. Core 0 rewrites the page directory
 * entries of the image's addresses while the others wait. Nothing here can fail.
 * The data page is hotswap.SwapBlock.
 * ------------------------------------------------------------------------- */
.equ SW_SEQ,      0
.equ SW_CPUS,     4
.equ SW_PD_VA,    8
.equ SW_NEW_PD,   16
.equ SW_ENTER,    80
.equ SW_SYSCALL,  88
.equ SW_IDTR,     96
.equ SW_SWITCHED, 120
.equ SW_ARRIVED,  256
.equ SW_FLUSHED,  512

.align 32
lxl_swap_tramp:
    cli
    cld
    mov rbx, SWAP_DATA_VA
    mov r14, rsi
    mov r15, rdx
    movzx r8d, byte ptr [rdi + CL_CORE_ID]
    mov r9b, byte ptr [rbx + SW_SEQ]      /* this swap's flags are this, never 0 */
    lidt [rbx + SW_IDTR]                  /* an NMI must not go into an image that is changing */
    mov byte ptr [rbx + SW_ARRIVED + r8], r9b
    test r8d, r8d
    jnz .Lsw_follow
    mov ecx, 1
.Lsw_arrivals:
    cmp ecx, dword ptr [rbx + SW_CPUS]
    jae .Lsw_switch
.Lsw_arrival:
    cmp byte ptr [rbx + SW_ARRIVED + rcx], r9b
    je .Lsw_arrived
    pause
    jmp .Lsw_arrival
.Lsw_arrived:
    inc ecx
    jmp .Lsw_arrivals
.Lsw_switch:
    mov rax, qword ptr [rbx + SW_PD_VA]
    xor ecx, ecx
.Lsw_entries:
    mov rdx, qword ptr [rbx + SW_NEW_PD + rcx * 8]
    mov qword ptr [rax + rcx * 8], rdx
    inc ecx
    cmp ecx, 8
    jb .Lsw_entries
    mfence
    mov byte ptr [rbx + SW_SWITCHED], r9b
    jmp .Lsw_flush
.Lsw_follow:
    cmp byte ptr [rbx + SW_SWITCHED], r9b
    je .Lsw_flush
    pause
    jmp .Lsw_follow
.Lsw_flush:
    /* Changing CR4.PGE drops every translation, global ones and every PCID's, and
       serializes, so what is fetched next is the new image. */
    mov rax, cr4
    mov rcx, rax
    xor rcx, 0x80
    mov cr4, rcx
    mov cr4, rax
    mov byte ptr [rbx + SW_FLUSHED + r8], r9b
    test r8d, r8d
    jnz .Lsw_enter
    /* Core 0 frees the old image's frames, which no core may still translate to. */
    mov ecx, 1
.Lsw_flushes:
    cmp ecx, dword ptr [rbx + SW_CPUS]
    jae .Lsw_enter
.Lsw_flushed:
    cmp byte ptr [rbx + SW_FLUSHED + rcx], r9b
    je .Lsw_next_flush
    pause
    jmp .Lsw_flushed
.Lsw_next_flush:
    inc ecx
    jmp .Lsw_flushes
.Lsw_enter:
    mov rax, qword ptr [rbx + SW_SYSCALL]
    mov rdx, rax
    shr rdx, 32
    mov ecx, 0xc0000082                   /* MSR_LSTAR */
    wrmsr
    mov rsi, r14
    mov rdx, r15
    jmp qword ptr [rbx + SW_ENTER]
lxl_swap_tramp_nmi:
    iretq
lxl_swap_tramp_halt:
    cli
    hlt
    jmp lxl_swap_tramp_halt
lxl_swap_tramp_end:

.global lxl_acpi_poweroff
.align 16
lxl_acpi_poweroff:
    cli
    mov eax, edi
    mov edx, edi
    shr edx, 16
    test dx, dx
    jz .Lpo_qemu_fallback
    out dx, ax
.Lpo_qemu_fallback:
    mov dx, 0x0604
    mov ax, 0x2000
    out dx, ax
    mov dx, 0xb004
    out dx, ax
.Lpo_halt:
    hlt
    jmp .Lpo_halt

.global lxl_do_svm_vmrun
.align 16
lxl_do_svm_vmrun:
    cli
    mov r8, qword ptr [rdi + CL_LAST_FPU_TCB]
    test r8, r8
    jz .Lsvm_fpu_clean
    mov rcx, qword ptr [r8 + TCB_FPU_PTR]
    test rcx, rcx
    jz .Lsvm_clear_fpu
    mov eax, 0xe7
    xor edx, edx
    cmp byte ptr [rdi + CL_HAS_XSAVEOPT], 0
    je .Lsvm_save_fpu_plain
    xsaveopt64 [rcx]
    jmp .Lsvm_save_fpu_done
.Lsvm_save_fpu_plain:
    xsave64 [rcx]
.Lsvm_save_fpu_done:
    mov byte ptr [r8 + TCB_FPU_USED], 1
.Lsvm_clear_fpu:
    mov qword ptr [rdi + CL_LAST_FPU_TCB], 0
.Lsvm_fpu_clean:

    mov rsp, qword ptr [rdi + CL_KERNEL_RSP]
    mov r15, qword ptr [rdi + CL_LEXVM_TABLE_PHYS]
    add r15, qword ptr [rdi + CL_HHDM_BASE]
    mov rbx, qword ptr [r15 + 0]
    mov rcx, qword ptr [r15 + 8]
    mov rdx, qword ptr [r15 + 16]

    push rdi
    push rbx
    push rcx
    push rdx

    clgi
    mov rax, rdx
    vmsave rax
    mov rax, rbx
    vmload rax

    mov rbx, qword ptr [rcx + 8]
    mov rdx, qword ptr [rcx + 24]
    mov rsi, qword ptr [rcx + 32]
    mov rdi, qword ptr [rcx + 40]
    mov rbp, qword ptr [rcx + 48]
    mov r8,  qword ptr [rcx + 56]
    mov r9,  qword ptr [rcx + 64]
    mov r10, qword ptr [rcx + 72]
    mov r11, qword ptr [rcx + 80]
    mov r12, qword ptr [rcx + 88]
    mov r13, qword ptr [rcx + 96]
    mov r14, qword ptr [rcx + 104]
    mov r15, qword ptr [rcx + 112]
    mov rcx, qword ptr [rcx + 16]

    vmrun rax

    vmsave rax

    push rcx
    mov rcx, qword ptr [rsp + 16]
    mov qword ptr [rcx + 8],   rbx
    mov qword ptr [rcx + 24],  rdx
    mov qword ptr [rcx + 32],  rsi
    mov qword ptr [rcx + 40],  rdi
    mov qword ptr [rcx + 48],  rbp
    mov qword ptr [rcx + 56],  r8
    mov qword ptr [rcx + 64],  r9
    mov qword ptr [rcx + 72],  r10
    mov qword ptr [rcx + 80],  r11
    mov qword ptr [rcx + 88],  r12
    mov qword ptr [rcx + 96],  r13
    mov qword ptr [rcx + 104], r14
    mov qword ptr [rcx + 112], r15
    pop rax
    mov qword ptr [rcx + 16],  rax

    pop rax
    vmload rax
    stgi

    add rsp, 16
    pop rdi
    inc qword ptr [rdi + CL_LEXVM_VMEXITS]
    mov byte ptr [rdi + CL_LEXVM_PENDING_EXIT], 1
    rdtsc
    shl rdx, 32
    or  rax, rdx
    mov qword ptr [rdi + CL_LAST_TSC], rax
    jmp lxl_recover_to_scheduler

/* -------------------------------------------------------------------------
 * The interrupt vectors. Both kernel images link this file: boot.S and
 * lxl_hotswap_enter (hotswap_v2.S) write the IDT from the one list below.
 * A swap to an image without that is refused (elf.lxl), so a kernel never
 * runs on vectors of the image before it.
 * ------------------------------------------------------------------------- */

/* r8 = the IDT. Writes every gate of lxl_vectors; clobbers rax, rcx, r9, r10, r11 only.
   All cores share the IDT and others may be running, so a gate changes by aligned 8-byte
   stores: first the upper half (the same for every kernel image, or the gate is not
   present yet), then the word with the present bit and the rest of the address. A core
   that takes the vector meanwhile finds the old handler or the new one. */
.global lxl_install_vectors
lxl_install_vectors:
    lea r9, [rip + lxl_vectors]
    lea r10, [rip + lxl_vectors_end]
.Lvec_next:
    mov rcx, qword ptr [r9]             /* vector */
    shl rcx, 4
    add rcx, r8                         /* its gate */
    mov rax, qword ptr [r9 + 8]         /* handler */
    mov r11, rax
    shr r11, 32
    mov qword ptr [rcx + 8], r11
    mov r11, rax
    shr r11, 16
    shl r11, 48                         /* handler bits 16..31 */
    and eax, 0xffff
    or  rax, r11
    mov r11, 0x00008e0000080000         /* present, ring 0 interrupt gate, IST 0, CS 0x08 */
    or  rax, r11
    mov qword ptr [rcx], rax
    add r9, 16
    cmp r9, r10
    jb .Lvec_next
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
    call lxl_uart_puts_z
    mov rdi, r12
    mov ecx, 2
    call lxl_uart_put_hex_n

    lea rsi, [rip + msg_exc_err]
    call lxl_uart_puts_z
    mov rdi, r13
    mov ecx, 16
    call lxl_uart_put_hex_n

    lea rsi, [rip + msg_exc_rip]
    call lxl_uart_puts_z
    mov rdi, r14
    mov ecx, 16
    call lxl_uart_put_hex_n

    lea rsi, [rip + msg_exc_cr2]
    call lxl_uart_puts_z
    mov rdi, rbp
    mov ecx, 16
    call lxl_uart_put_hex_n

    lea rsi, [rip + msg_exc_cs]
    call lxl_uart_puts_z
    mov rdi, r15
    mov ecx, 2
    call lxl_uart_put_hex_n

    lea rsi, [rip + msg_exc_rsp]
    call lxl_uart_puts_z
    mov rdi, rbx
    mov ecx, 16
    call lxl_uart_put_hex_n

    lea rsi, [rip + msg_exc_end]
    call lxl_uart_puts_z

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

/* Write byte in AL to COM1 (Core 0 only). Preserves RDI/RSI/RDX/RCX/RBX. */
.global lxl_uart_putc
lxl_uart_putc:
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
.global lxl_uart_puts_z
lxl_uart_puts_z:
    lodsb
    test al, al
    jz .Luart_puts_z_done
    call lxl_uart_putc
    jmp lxl_uart_puts_z
.Luart_puts_z_done:
    ret

/* Print ECX hex nibbles of RDI (MSB first) to COM1. Preserves RBX, RBP, R12..R15. */
lxl_uart_put_hex_n:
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
    call lxl_uart_putc
    test r8d, r8d
    jnz .Lhex_loop
.Lhex_done:
    ret

/* The Lexell code is linked after this. The compiler puts its functions on 64-byte
   boundaries of its own object, whose .text asks for only 16: without this, where they
   fall in a cache line follows the size of this file. A change of 32 bytes here made
   fork 1.6 % slower. */
.balign 64, 0x90

.section .rodata
/* (vector, handler): a new vector goes here and nowhere else. */
.align 8
lxl_vectors:
.irp n, 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
    .quad \n, isr_exc_\n
.endr
    .quad 0x20, isr_apic_timer
    .quad 0x21, isr_ipi_wake
    .quad 0x30, isr_virtio_blk
    .quad 0x34, isr_nvme_irq
    .quad 0x35, isr_vfio_irq
    .quad 0x36, isr_vfio_irq1
    .quad 0x37, isr_vfio_irq2
    .quad 0x38, isr_vfio_irq3
    .quad 0x39, isr_i8042               /* PS/2 mouse (IRQ12) */
    .quad 0x3a, isr_i8042               /* PS/2 keyboard (IRQ1) */
    .quad 0x3b, isr_vfio_irq4
    .quad 0x3c, isr_vfio_irq5
    .quad 0x3d, isr_vfio_irq6
    .quad 0x3e, isr_vfio_irq7
lxl_vectors_end:

msg_exc_prefix:   .asciz "[EXC vec=0x"
msg_exc_err:      .asciz " err=0x"
msg_exc_rip:      .asciz " rip=0x"
msg_exc_cr2:      .asciz " cr2=0x"
msg_exc_cs:       .asciz " cs=0x"
msg_exc_rsp:      .asciz " rsp=0x"
msg_exc_end:      .asciz "]\r\n"

.align 4
default_mxcsr:
    .long 0x1f80
.align 64
default_xsave_zero:
    .zero 3072

/* =========================================================================
 * 5. RING-3 ELF64 vDSO (4 KiB .rodata.vdso) + vvar PAGE (4 KiB .bss)
 *    Exports __vdso_clock_gettime/clock_gettime, __vdso_gettimeofday/
 *    gettimeofday, __vdso_time/time, __vdso_getcpu/getcpu with LINUX_2.6
 *    symbol versioning (0 LOCK, 0 mem-xchg, 0 XMM/YMM/ZMM, 0 relocations).
 *    Mapped at VDSO_VVAR_VA = 0x7fffff000000, VDSO_CODE_VA = 0x7fffff001000.
 * ========================================================================= */
.section .bss
.balign 4096
.global lex_vvar_page
lex_vvar_page:
    .zero 4096

.section .rodata.vdso, "a", @progbits
.balign 4096
.global lex_vdso_page
lex_vdso_page:
.Lvdso_start:
    /* Elf64_Ehdr (64 bytes) */
    .byte 0x7f, 'E', 'L', 'F'
    .byte 2, 1, 1, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0
    .word 3                                     /* ET_DYN */
    .word 62                                    /* EM_X86_64 */
    .long 1                                     /* EV_CURRENT */
    .quad 0                                     /* e_entry */
    .quad .Lvdso_phdr - .Lvdso_start            /* e_phoff = 64 */
    .quad 0                                     /* e_shoff = 0 */
    .long 0                                     /* e_flags */
    .word 64                                    /* e_ehsize */
    .word 56                                    /* e_phentsize */
    .word 3                                     /* e_phnum */
    .word 0                                     /* e_shentsize */
    .word 0                                     /* e_shnum */
    .word 0                                     /* e_shstrndx */

    /* Elf64_Phdr[3] (168 bytes) */
.Lvdso_phdr:
    /* PT_LOAD (R-X, 4096 B at vaddr 0) */
    .long 1, 5
    .quad 0, 0, 0, 4096, 4096, 4096
    /* PT_DYNAMIC (R--) */
    .long 2, 4
    .quad .Lvdso_dynamic - .Lvdso_start
    .quad .Lvdso_dynamic - .Lvdso_start
    .quad .Lvdso_dynamic - .Lvdso_start
    .quad .Lvdso_dynamic_end - .Lvdso_dynamic
    .quad .Lvdso_dynamic_end - .Lvdso_dynamic
    .quad 8
    /* PT_GNU_STACK (RW-) */
    .long 0x6474e551, 6
    .quad 0, 0, 0, 0, 0, 8

    /* .dynamic */
.balign 8
.Lvdso_dynamic:
    .quad 14, .Lvdso_str_soname - .Lvdso_dynstr         /* DT_SONAME */
    .quad 4,  .Lvdso_hash - .Lvdso_start                /* DT_HASH */
    .quad 5,  .Lvdso_dynstr - .Lvdso_start              /* DT_STRTAB */
    .quad 6,  .Lvdso_dynsym - .Lvdso_start              /* DT_SYMTAB */
    .quad 10, .Lvdso_dynstr_end - .Lvdso_dynstr         /* DT_STRSZ */
    .quad 11, 24                                        /* DT_SYMENT */
    .quad 0x6ffffff0, .Lvdso_versym - .Lvdso_start      /* DT_VERSYM */
    .quad 0x6ffffffc, .Lvdso_verdef - .Lvdso_start      /* DT_VERDEF */
    .quad 0x6ffffffd, 2                                 /* DT_VERDEFNUM */
    .quad 0,  0                                         /* DT_NULL */
.Lvdso_dynamic_end:

    /* .hash (SysV ELF hash: nbucket=1, nchain=10) */
.balign 4
.Lvdso_hash:
    .long 1, 10
    .long 1
    .long 0, 2, 3, 4, 5, 6, 7, 8, 9, 0

    /* .dynsym (10 Elf64_Sym entries) */
.balign 8
.Lvdso_dynsym:
    /* [0] STN_UNDEF */
    .long 0; .byte 0, 0; .word 0; .quad 0; .quad 0
    /* [1] __vdso_clock_gettime */
    .long .Lvdso_str_vcg - .Lvdso_dynstr; .byte 0x12, 0; .word 1
    .quad .Lvdso_clock_gettime - .Lvdso_start
    .quad .Lvdso_clock_gettime_end - .Lvdso_clock_gettime
    /* [2] clock_gettime (WEAK) */
    .long .Lvdso_str_cg - .Lvdso_dynstr; .byte 0x22, 0; .word 1
    .quad .Lvdso_clock_gettime - .Lvdso_start
    .quad .Lvdso_clock_gettime_end - .Lvdso_clock_gettime
    /* [3] __vdso_gettimeofday */
    .long .Lvdso_str_vgtod - .Lvdso_dynstr; .byte 0x12, 0; .word 1
    .quad .Lvdso_gettimeofday - .Lvdso_start
    .quad .Lvdso_gettimeofday_end - .Lvdso_gettimeofday
    /* [4] gettimeofday (WEAK) */
    .long .Lvdso_str_gtod - .Lvdso_dynstr; .byte 0x22, 0; .word 1
    .quad .Lvdso_gettimeofday - .Lvdso_start
    .quad .Lvdso_gettimeofday_end - .Lvdso_gettimeofday
    /* [5] __vdso_time */
    .long .Lvdso_str_vtime - .Lvdso_dynstr; .byte 0x12, 0; .word 1
    .quad .Lvdso_time - .Lvdso_start
    .quad .Lvdso_time_end - .Lvdso_time
    /* [6] time (WEAK) */
    .long .Lvdso_str_time - .Lvdso_dynstr; .byte 0x22, 0; .word 1
    .quad .Lvdso_time - .Lvdso_start
    .quad .Lvdso_time_end - .Lvdso_time
    /* [7] __vdso_getcpu */
    .long .Lvdso_str_vgetcpu - .Lvdso_dynstr; .byte 0x12, 0; .word 1
    .quad .Lvdso_getcpu - .Lvdso_start
    .quad .Lvdso_getcpu_end - .Lvdso_getcpu
    /* [8] getcpu (WEAK) */
    .long .Lvdso_str_getcpu - .Lvdso_dynstr; .byte 0x22, 0; .word 1
    .quad .Lvdso_getcpu - .Lvdso_start
    .quad .Lvdso_getcpu_end - .Lvdso_getcpu
    /* [9] LINUX_2.6 (ABS) */
    .long .Lvdso_str_ver - .Lvdso_dynstr; .byte 0x11, 0; .word 0xfff1
    .quad 0; .quad 0

    /* .gnu.version */
.balign 2
.Lvdso_versym:
    .word 0
    .word 2, 2, 2, 2, 2, 2, 2, 2, 2

    /* .gnu.version_d */
.balign 4
.Lvdso_verdef:
    /* BASE: linux-vdso.so.1 (ndx=1) */
    .word 1, 1, 1, 1
    .long 0x0deebfa1, 20, 28
    .long .Lvdso_str_soname - .Lvdso_dynstr, 0
    /* LINUX_2.6 (ndx=2) */
    .word 1, 0, 2, 1
    .long 0x03ae75f6, 20, 0
    .long .Lvdso_str_ver - .Lvdso_dynstr, 0

    /* .dynstr */
.Lvdso_dynstr:
    .byte 0
.Lvdso_str_soname:
    .asciz "linux-vdso.so.1"
.Lvdso_str_ver:
    .asciz "LINUX_2.6"
.Lvdso_str_vcg:
    .asciz "__vdso_clock_gettime"
.Lvdso_str_cg:
    .asciz "clock_gettime"
.Lvdso_str_vgtod:
    .asciz "__vdso_gettimeofday"
.Lvdso_str_gtod:
    .asciz "gettimeofday"
.Lvdso_str_vtime:
    .asciz "__vdso_time"
.Lvdso_str_time:
    .asciz "time"
.Lvdso_str_vgetcpu:
    .asciz "__vdso_getcpu"
.Lvdso_str_getcpu:
    .asciz "getcpu"
.Lvdso_dynstr_end:

    /* Ring-3 vDSO code (GPR-only, 0 LOCK, 0 XMM, 0 relocations)
     * VvarData layout at [r8 = .Lvdso_start - 4096]:
     *   +0:  seq (u64, even = stable)
     *   +8:  baseTsc (u64)
     *   +16: tscMult (u64)
     *   +24: tscShift (i64, signed shift in low byte)
     *   +32: baseSysTime (u64)
     *   +40: bootNs (u64)
     *   +48: realOffsetSec (u64)
     *   +56: realOffsetNsec (u64, < 1_000_000_000)
     *   +64: ready (u64: bit 0 = mono valid, bit 1 = real valid)
     */
.balign 16, 0x90
.Lvdso_read_sec_ns:
.Lvdso_retry:
    mov r9, qword ptr [r8 + 0]
    test r9b, 1
    jnz .Lvdso_spin
    lfence
    rdtsc
    shl rdx, 32
    or  rax, rdx
    sub rax, qword ptr [r8 + 8]
    jae .Lvdso_pos
    xor eax, eax
.Lvdso_pos:
    mov cl, byte ptr [r8 + 24]
    test cl, cl
    jz  .Lvdso_mul
    js  .Lvdso_rsh
    shl rax, cl
    jmp .Lvdso_mul
.Lvdso_rsh:
    neg cl
    shr rax, cl
.Lvdso_mul:
    mul qword ptr [r8 + 16]
    shrd rax, rdx, 32
    add rax, qword ptr [r8 + 32]
    sub rax, qword ptr [r8 + 40]
    jae .Lvdso_mono_ok
    xor eax, eax
.Lvdso_mono_ok:
    test r11d, r11d
    jz .Lvdso_check_seq
    mov r10, qword ptr [r8 + 48]
    mov rcx, qword ptr [r8 + 56]
.Lvdso_check_seq:
    lfence
    cmp r9, qword ptr [r8 + 0]
    jne .Lvdso_retry

    xor edx, edx
    mov r9d, 1000000000
    div r9
    test r11d, r11d
    jz .Lvdso_done
    add rax, r10
    add rdx, rcx
    cmp rdx, r9
    jb .Lvdso_done
    sub rdx, r9
    inc rax
.Lvdso_done:
    ret
.Lvdso_spin:
    pause
    jmp .Lvdso_retry

.balign 16, 0x90
.Lvdso_clock_gettime:
    test rsi, rsi
    jz .Lvdso_cg_sys
    lea r8, [rip + .Lvdso_start - 4096]
    cmp edi, 1                          /* CLOCK_MONOTONIC */
    je .Lvdso_cg_mono
    cmp edi, 0                          /* CLOCK_REALTIME */
    je .Lvdso_cg_real
    cmp edi, 6                          /* CLOCK_MONOTONIC_COARSE */
    je .Lvdso_cg_mono
    cmp edi, 7                          /* CLOCK_BOOTTIME */
    je .Lvdso_cg_mono
    cmp edi, 4                          /* CLOCK_MONOTONIC_RAW */
    je .Lvdso_cg_mono
    cmp edi, 5                          /* CLOCK_REALTIME_COARSE */
    je .Lvdso_cg_real
.Lvdso_cg_sys:
    mov eax, 228
    syscall
    ret
.Lvdso_cg_mono:
    test byte ptr [r8 + 64], 1
    jz .Lvdso_cg_sys
    xor r11d, r11d
    call .Lvdso_read_sec_ns
    mov qword ptr [rsi + 0], rax
    mov qword ptr [rsi + 8], rdx
    xor eax, eax
    ret
.Lvdso_cg_real:
    test byte ptr [r8 + 64], 2
    jz .Lvdso_cg_sys
    mov r11d, 1
    call .Lvdso_read_sec_ns
    mov qword ptr [rsi + 0], rax
    mov qword ptr [rsi + 8], rdx
    xor eax, eax
    ret
.Lvdso_clock_gettime_end:

.balign 16, 0x90
.Lvdso_gettimeofday:
    lea r8, [rip + .Lvdso_start - 4096]
    test byte ptr [r8 + 64], 2
    jz .Lvdso_gtod_sys
    test rdi, rdi
    jz .Lvdso_gtod_tz
    mov r11d, 1
    call .Lvdso_read_sec_ns
    mov qword ptr [rdi + 0], rax
    mov rax, rdx
    xor edx, edx
    mov r9d, 1000
    div r9
    mov qword ptr [rdi + 8], rax
.Lvdso_gtod_tz:
    test rsi, rsi
    jz .Lvdso_gtod_ok
    mov qword ptr [rsi + 0], 0
.Lvdso_gtod_ok:
    xor eax, eax
    ret
.Lvdso_gtod_sys:
    mov eax, 96
    syscall
    ret
.Lvdso_gettimeofday_end:

.balign 16, 0x90
.Lvdso_time:
    lea r8, [rip + .Lvdso_start - 4096]
    test byte ptr [r8 + 64], 2
    jz .Lvdso_time_sys
    mov r11d, 1
    call .Lvdso_read_sec_ns
    test rdi, rdi
    jz .Lvdso_time_ret
    mov qword ptr [rdi], rax
.Lvdso_time_ret:
    ret
.Lvdso_time_sys:
    mov eax, 201
    syscall
    ret
.Lvdso_time_end:

.balign 16, 0x90
.Lvdso_getcpu:
    lea r8, [rip + .Lvdso_start - 4096]
    test byte ptr [r8 + 64], 4
    jz .Lvdso_getcpu_sys
    rdtscp
    test rdi, rdi
    jz .Lvdso_getcpu_node
    mov eax, ecx
    and eax, 0xfff
    mov dword ptr [rdi], eax
.Lvdso_getcpu_node:
    test rsi, rsi
    jz .Lvdso_getcpu_ok
    shr ecx, 12
    mov dword ptr [rsi], ecx
.Lvdso_getcpu_ok:
    xor eax, eax
    ret
.Lvdso_getcpu_sys:
    mov eax, 309
    syscall
    ret
.Lvdso_getcpu_end:

    .space 4096 - (. - .Lvdso_start), 0
.global lex_vdso_page_end
lex_vdso_page_end:
