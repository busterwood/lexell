/* Linux x86_64 process entry: argc is at the initial stack pointer. */
.text
.globl _start
.type _start, @function
_start:
    mov (%rsp), %rdi
    and $-16, %rsp
    call smoke_start
    ud2 /* smoke_start must exit via syscall. */
.size _start, .-_start
.section .note.GNU-stack,"",@progbits
