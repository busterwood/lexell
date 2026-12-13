#include <stddef.h>
#include <stdint.h>

extern int64_t kernel_entry(int64_t a);

/* Linux x86_64: exit(60) and write(1), with no CRT or libc wrappers. */
static _Noreturn void exit_host(int status) {
    __asm__ volatile("syscall" : : "a"(60L), "D"((long)status)
                     : "rcx", "r11", "memory");
    __builtin_trap();
}

static void write_stderr(const void *buf, size_t len) {
    long written;
    __asm__ volatile("syscall" : "=a"(written) : "0"(1L), "D"(2L), "S"(buf), "d"(len)
                     : "rcx", "r11", "memory");
    if (written != (long)len)
        exit_host(101);
}

_Noreturn void rt_kernel_panic(const uint8_t *msg, size_t len, const char *where) {
    /* Exercise all three ABI arguments, with a bounded scan of the C string. */
    if (!msg || len == 0 || len > 1024 || !where)
        exit_host(102);
    size_t n = 0;
    while (n < 4096 && where[n] != '\0')
        ++n;
    if (n == 0 || n == 4096)
        exit_host(103);
    write_stderr(msg, len);
    write_stderr("\n", 1);
    write_stderr(where, n);
    write_stderr("\n", 1);
    exit_host(91);
}

_Noreturn void smoke_start(long argc) {
    if (argc == 1) {
        /* Test sign and width, including the largest non-overflowing addition. */
        if (kernel_entry(-42) != -41 || kernel_entry(41) != 42 ||
            kernel_entry(INT64_C(0x100000000)) != INT64_C(0x100000001) ||
            kernel_entry(INT64_MAX - 1) != INT64_MAX)
            exit_host(100);
        exit_host(0);
    }
    (void)kernel_entry(INT64_MAX);
    exit_host(104); /* Unexpected return after overflow. */
}
