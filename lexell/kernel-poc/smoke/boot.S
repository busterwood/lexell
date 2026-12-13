/* Limine protocol markers, base revision, and opt-in MP request. */
.section .limine_requests,"aw",@progbits
.balign 8
.quad 0xf6b8f4b39de7d1ae, 0xfab91a6940fcb9cf
.quad 0x785c6ed015d3e316, 0x181e920a7852b9d9
.quad 0xf9562b2d5c95a6c8, 0x6a7b384944536bdc
base_revision:
    .quad 3
#ifdef SMOKE_SMP
/* Limine MP feature (revision 0), x86-64 layout from limine-protocol. */
.quad 0xc7b1dd30df4c8b88, 0x0a82e883a194f07b
.quad 0x95a67b819a1b857e, 0xa0b61b723b6a73e0
.quad 0                             /* revision */
mp_response:
    .quad 0                         /* response pointer */
.quad 0                             /* flags: no x2APIC request */

.equ MP_BSP_LAPIC_ID, 12
.equ MP_CPU_COUNT, 16
.equ MP_CPUS, 24
.equ MP_CPU_LAPIC_ID, 4
.equ MP_CPU_GOTO_ADDRESS, 16
.equ AP_RETURNED, 1
.equ AP_PANICKED, 2
.equ AP_WAIT_POLLS, 10000000
#endif
.quad 0xadc0e0531bb10d03, 0x9572709f31764c62

.intel_syntax noprefix
.section .text
.global _start
.type _start, @function
_start:
    cli
    cld
    lea rsp, [rip + stack_top]         /* 16-byte aligned before SysV calls */

    /* COM1: disable IRQs, set divisor 1, use 8N1 and enable FIFO. */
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
    mov al, 7
    out dx, al

    cmp qword ptr [rip + base_revision], 0
    jne .Lbad_revision
#ifdef SMOKE_SMP
    mov rax, [rip + mp_response]
    test rax, rax
    jz .Lbad_mp
    cmp qword ptr [rax + MP_CPU_COUNT], 2
    jne .Lbad_mp
    mov ecx, [rax + MP_BSP_LAPIC_ID]
    mov rax, [rax + MP_CPUS]
    mov rdx, [rax]
    mov rax, [rax + 8]
    /* Put the BSP descriptor in RAX, regardless of array order. */
    cmp [rax + MP_CPU_LAPIC_ID], ecx
    je .Lselected_ap
    xchg rax, rdx
.Lselected_ap:
    cmp [rax + MP_CPU_LAPIC_ID], ecx
    jne .Lbad_mp
    cmp [rdx + MP_CPU_LAPIC_ID], ecx
    je .Lbad_mp
    lea rax, [rip + ap_start]
    /* Aligned x86-64 store: atomic and release-ordered for Limine. */
    mov [rdx + MP_CPU_GOTO_ADDRESS], rax
#endif
#ifdef SMOKE_OVERFLOW
    movabs rdi, 0x7fffffffffffffff
    call kernel_entry
    lea rsi, [rip + overflow_returned]
#else
    /* Exercise the full 64-bit argument and result, not just the low word. */
    movabs rdi, 0x100000000
    call kernel_entry
    movabs rcx, 0x100000001
    cmp rax, rcx
    lea rsi, [rip + wrong_result]
    jne .Lfail
#ifdef SMOKE_SMP
    mov ecx, AP_WAIT_POLLS
.Lwait_ap:
    /* Acquire on x86-64: the AP publishes the result before this state. */
    mov eax, [rip + ap_state]
    test eax, eax
    jnz .Lap_done
    pause
    dec ecx
    jnz .Lwait_ap
    lea rsi, [rip + ap_timeout]
    jmp .Lfail
.Lap_done:
    cmp eax, AP_RETURNED
    lea rsi, [rip + ap_panicked]
    jne .Lfail
    movabs rax, 0x200000001
    cmp [rip + ap_result], rax
    lea rsi, [rip + ap_wrong_result]
    jne .Lfail
#endif
    lea rsi, [rip + passed]
    mov edi, 0x10
    jmp .Lreport
#endif
.Lfail:
    mov edi, 0x11
    jmp .Lreport
.Lbad_revision:
    lea rsi, [rip + bad_revision]
    jmp .Lfail
#ifdef SMOKE_SMP
.Lbad_mp:
    lea rsi, [rip + bad_mp]
    jmp .Lfail
#endif
.size _start, . - _start

#ifdef SMOKE_SMP
.type ap_start, @function
ap_start:
    cli
    cld
    lea rsp, [rip + ap_stack_top]      /* separate, 16-byte aligned stack */
    movabs rdi, 0x200000000
    call kernel_entry
    mov [rip + ap_result], rax
    /* Publish once, with x86-64 store/store ordering. No AP I/O. */
    mov dword ptr [rip + ap_state], AP_RETURNED
    jmp .Lhalt
.size ap_start, . - ap_start
#endif

/* _Noreturn void rt_kernel_panic(const uint8_t *, size_t, const char *).
 * There is only one checked operation here, so report a fixed marker. */
.global rt_kernel_panic
.type rt_kernel_panic, @function
rt_kernel_panic:
#ifdef SMOKE_SMP
    /* A panic on the AP stack must never touch COM1 or debug-exit. */
    lea rax, [rip + ap_stack]
    cmp rsp, rax
    jb .Lbsp_panic
    lea rax, [rip + ap_stack_top]
    cmp rsp, rax
    jae .Lbsp_panic
    mov dword ptr [rip + ap_state], AP_PANICKED
    jmp .Lhalt
.Lbsp_panic:
#endif
    lea rsi, [rip + panicked]
    mov edi, 0x12
.size rt_kernel_panic, . - rt_kernel_panic

/* Print the NUL-terminated status on COM1. Wait for the last byte to drain
 * before exiting via QEMU's isa-debug-exit port. Never return. */
.Lreport:
    lodsb
    test al, al
    jz .Ldrain
    mov cl, al
    mov dx, 0x3fd
.Ltx_ready:
    in al, dx
    test al, 0x20
    jz .Ltx_ready
    mov dx, 0x3f8
    mov al, cl
    out dx, al
    jmp .Lreport
.Ldrain:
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

.section .rodata
#ifdef SMOKE_SMP
passed:            .asciz "Stage 0 SMP PASS: BSP 0x100000000 -> 0x100000001; AP 0x200000000 -> 0x200000001\r\n"
bad_mp:            .asciz "Stage 0 SMP FAIL: expected a Limine MP response with one BSP and one AP\r\n"
ap_timeout:        .asciz "Stage 0 SMP FAIL: AP did not complete\r\n"
ap_panicked:       .asciz "Stage 0 SMP FAIL: AP panicked\r\n"
ap_wrong_result:   .asciz "Stage 0 SMP FAIL: wrong AP result\r\n"
#else
passed:            .asciz "Stage 0 PASS\r\n"
#endif
panicked:          .asciz "Stage 0 PANIC: integer overflow\r\n"
wrong_result:      .asciz "Stage 0 FAIL: wrong result\r\n"
overflow_returned: .asciz "Stage 0 FAIL: overflow returned\r\n"
bad_revision:      .asciz "Stage 0 FAIL: unsupported Limine base revision\r\n"

.section .bss,"aw",@nobits
.balign 16
.skip 4096
stack_top:
#ifdef SMOKE_SMP
ap_stack:
.skip 4096
ap_stack_top:
ap_result: .skip 8
ap_state:  .skip 4
#endif

.section .note.GNU-stack,"",@progbits
