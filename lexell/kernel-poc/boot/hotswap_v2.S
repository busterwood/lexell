/* boot/hotswap_v2.S -- Hot-swap header, entry trampoline & GPR-only runtime stubs for kernel_v2.elf */
.intel_syntax noprefix

.include "state_mark.inc"

.extern onUserFault
.extern syscall_entry
.extern isr_apic_timer
.extern isr_virtio_blk
.extern lxl_install_vectors

/* CoreLocal prefix offsets (must match kernel/tcb.lxl CoreLocal) */
.equ CL_KERNEL_RSP,          8
.equ CL_TX_RING_PTR,         48
.equ CL_RX_RING_PTR,         56
.equ CL_ACTIVE_IDX,          142
.equ CL_SCHEMA_VERSION,      144
.equ CL_IN_RECOVERY,         148
.equ CL_SOFT_TRAP_MSG_PTR,   160
.equ CL_SOFT_TRAP_MSG_LEN,   168
.equ CL_SOFT_TRAP_WHERE_PTR, 176
.equ CL_IDT_VADDR,           184

/* Header flags (+48), see kernel/elf.lxl. */
.equ HOTSWAP_OWN_VECTORS,    1

.section .hotswap_hdr, "a"
.align 8
.global hotswap_header
hotswap_header:
    .quad 0x4c584c4853574150      /* +0:  "LXLHSWAP" */
    .long 4                       /* +8:  HOTSWAP_HDR_VERSION; earlier kernels want 3 */
    .long 2                       /* +12: versionTag = 2 */
    .quad lxl_hotswap_enter       /* +16: enterRip */
    .quad syscall_entry           /* +24: syscallRip */
    .quad isr_apic_timer          /* +32: timerRip */
    .quad isr_virtio_blk          /* +40: blkRip */
    .quad HOTSWAP_OWN_VECTORS     /* +48: flags */
    .quad LXL_STATE_MARK          /* +56: what this kernel reads of the one before it */

.section .text

.global lxl_hotswap_enter
.align 16
lxl_hotswap_enter:
    cli
    mov rsp, qword ptr [rdi + CL_KERNEL_RSP]
    and rsp, -16
    /* This image's vectors, before this core can take one. Every core writes the same
       gates on its way in, with interrupts off: whoever is first in, no core runs the
       new kernel while a gate still leads to the old one. rdi, rsi, rdx are kept. */
    mov r8, qword ptr [rdi + CL_IDT_VADDR]
    call lxl_install_vectors
    /* Back from the trampoline's IDT to the shared one. */
    sub rsp, 16
    mov word ptr [rsp], 0xfff
    mov qword ptr [rsp + 2], r8
    lidt [rsp]
    add rsp, 16
    mov rcx, 0xfd
    xor r8d, r8d
    xor r9d, r9d
    call onUserFault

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
    jz .Lv2_hard_panic
    cmp dword ptr [rax + CL_SCHEMA_VERSION], 3
    jne .Lv2_hard_panic
    cmp qword ptr [rax + CL_KERNEL_RSP], 0
    je .Lv2_hard_panic
    cmp byte ptr [rax + CL_ACTIVE_IDX], 0xff
    je .Lv2_hard_panic
    cmp byte ptr [rax + CL_IN_RECOVERY], 0
    jne .Lv2_hard_panic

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

.Lv2_hard_panic:
    hlt
    jmp .Lv2_hard_panic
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
    jz .Lv2_memmove_done
    cmp rdi, rsi
    je .Lv2_memmove_done
    jb .Lv2_memmove_fwd
    lea rcx, [rsi + rdx]
    cmp rdi, rcx
    jae .Lv2_memmove_fwd
    lea rdi, [rdi + rdx - 1]
    lea rsi, [rsi + rdx - 1]
    mov rcx, rdx
    std
    rep movsb
    cld
    ret
.Lv2_memmove_fwd:
    cld
    mov rcx, rdx
    rep movsb
.Lv2_memmove_done:
    ret
.size memmove, . - memmove

.global memcmp
.type memcmp, @function
memcmp:
    xor eax, eax
    test rdx, rdx
    jz .Lv2_memcmp_done
.Lv2_memcmp_loop:
    movzx ecx, byte ptr [rdi]
    movzx r8d, byte ptr [rsi]
    cmp ecx, r8d
    jne .Lv2_memcmp_diff
    inc rdi
    inc rsi
    dec rdx
    jnz .Lv2_memcmp_loop
    ret
.Lv2_memcmp_diff:
    sub ecx, r8d
    mov eax, ecx
.Lv2_memcmp_done:
    ret
.size memcmp, . - memcmp
