/* Stage 1 two-core Limine Base Revision 3 MP bootstrap + SPSC rings. */
.section .limine_requests,"aw",@progbits
.balign 8
.quad 0xf6b8f4b39de7d1ae, 0xfab91a6940fcb9cf
.quad 0x785c6ed015d3e316, 0x181e920a7852b9d9
.quad 0xf9562b2d5c95a6c8, 0x6a7b384944536bdc
base_revision:
    .quad 3
/* Limine MP feature (revision 0), x86-64 layout from limine-protocol. */
.quad 0xc7b1dd30df4c8b88, 0x0a82e883a194f07b
.quad 0x95a67b819a1b857e, 0xa0b61b723b6a73e0
.quad 0                             /* revision */
mp_response:
    .quad 0                         /* response pointer */
.quad 0                             /* flags: no x2APIC request */
.quad 0xadc0e0531bb10d03, 0x9572709f31764c62

.equ MP_BSP_LAPIC_ID,     12
.equ MP_CPU_COUNT,        16
.equ MP_CPUS,             24
.equ MP_CPU_LAPIC_ID,     4
.equ MP_CPU_GOTO_ADDRESS, 16
.equ SPSC_RING_BYTES,     16512
.equ STACK_BYTES,         16384

.intel_syntax noprefix
.section .text

.extern bspMain
.extern ap1Main

/* Enable CR4.FSGSBASE if CPUID leaf 7 EBX[0] == 1, plus EFER.NXE | EFER.SCE.
 * Never touches COM1 (safe for both BSP and AP). */
.type enable_cpu_features, @function
enable_cpu_features:
    push rbx
    xor eax, eax
    cpuid
    cmp eax, 7
    jb .Lskip_fsgsbase
    mov eax, 7
    xor ecx, ecx
    cpuid
    test ebx, 1
    jz .Lskip_fsgsbase
    mov rax, cr4
    or rax, (1 << 16)
    mov cr4, rax
.Lskip_fsgsbase:
    mov ecx, 0xc0000080             /* IA32_EFER */
    rdmsr
    or eax, ((1 << 11) | 1)         /* NXE | SCE */
    wrmsr
    pop rbx
    ret
.size enable_cpu_features, . - enable_cpu_features

.global _start
.type _start, @function
_start:
    cli
    cld
    lea rsp, [rip + core0_stack_top]

    /* Early COM1 init (8N1, divisor 1, FIFO enabled) for diagnostics/panic. */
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

    call enable_cpu_features

    cmp qword ptr [rip + base_revision], 0
    jne .Lbad_revision

    mov rax, [rip + mp_response]
    test rax, rax
    jz .Lbad_mp
    cmp qword ptr [rax + MP_CPU_COUNT], 2
    jne .Lbad_mp

    mov ecx, [rax + MP_BSP_LAPIC_ID]
    mov rax, [rax + MP_CPUS]
    mov rdx, [rax]
    mov rax, [rax + 8]
    /* Put BSP descriptor in RAX and AP descriptor in RDX. */
    cmp [rax + MP_CPU_LAPIC_ID], ecx
    je .Lselected_ap
    xchg rax, rdx
.Lselected_ap:
    cmp [rax + MP_CPU_LAPIC_ID], ecx
    jne .Lbad_mp
    cmp [rdx + MP_CPU_LAPIC_ID], ecx
    je .Lbad_mp

    lea rax, [rip + ap_start]
    /* Release write to goto_address wakes Core 1 onto core1_stack_top. */
    mov [rdx + MP_CPU_GOTO_ADDRESS], rax

    lea rdi, [rip + Ring0To1]
    lea rsi, [rip + Ring1To0]
    call bspMain

    test rax, rax
    jnz .Lbsp_nonzero
    mov edi, 0x10                   /* QEMU exit status (0x10 << 1) | 1 = 33 */
    jmp .Ldrain_and_exit
.Lbsp_nonzero:
    mov edi, 0x11
    jmp .Ldrain_and_exit

.Lbad_revision:
    lea rsi, [rip + msg_bad_revision]
    mov edi, 0x11
    jmp .Lreport_and_exit

.Lbad_mp:
    lea rsi, [rip + msg_bad_mp]
    mov edi, 0x11
    jmp .Lreport_and_exit
.size _start, . - _start

.type ap_start, @function
ap_start:
    cli
    cld
    lea rsp, [rip + core1_stack_top]
    call enable_cpu_features

    lea rdi, [rip + Ring1To0]
    lea rsi, [rip + Ring0To1]
    call ap1Main
.Lap_halt:
    hlt
    jmp .Lap_halt
.size ap_start, . - ap_start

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

.Lreport_and_exit:
    call .Luart_puts_z
.Ldrain_and_exit:
    mov dx, 0x3fd
.Ltx_empty:
    in al, dx
    test al, 0x40
    jz .Ltx_empty
    mov dx, 0xf4
    mov eax, edi
    out dx, eax
.Lhalt:
    hlt
    jmp .Lhalt

/* _Noreturn void rt_kernel_panic(const uint8_t *msg, size_t len, const char *where) */
.global rt_kernel_panic
.type rt_kernel_panic, @function
rt_kernel_panic:
    cli
    /* If called from Core 1 stack, never touch COM1 or debug-exit. */
    lea rax, [rip + core1_stack]
    cmp rsp, rax
    jb .Lbsp_panic
    lea rax, [rip + core1_stack_top]
    cmp rsp, rax
    ja .Lbsp_panic
.Lap_panic_halt:
    hlt
    jmp .Lap_panic_halt

.Lbsp_panic:
    mov r12, rdi                    /* msg */
    mov r13, rsi                    /* len */
    mov r14, rdx                    /* where */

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
    mov edi, 0x12
    jmp .Ldrain_and_exit
.size rt_kernel_panic, . - rt_kernel_panic

/* Freestanding GPR-only memory primitives (zero SSE, zero LOCK). */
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
msg_bad_revision: .asciz "Stage 1 FAIL: unsupported Limine base revision\r\n"
msg_bad_mp:       .asciz "Stage 1 FAIL: expected Limine MP response with 2 CPUs\r\n"
msg_panic_prefix: .asciz "PANIC: "
msg_panic_at:     .asciz " at "
msg_crlf:         .asciz "\r\n"

.section .bss,"aw",@nobits
.balign 4096
core0_stack:
    .skip STACK_BYTES
core0_stack_top:

.balign 4096
core1_stack:
    .skip STACK_BYTES
core1_stack_top:

.balign 64
.global Ring0To1
Ring0To1:
    .skip SPSC_RING_BYTES

.balign 64
.global Ring1To0
Ring1To0:
    .skip SPSC_RING_BYTES

.section .note.GNU-stack,"",@progbits
