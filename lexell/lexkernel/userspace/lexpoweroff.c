/* userspace/lexpoweroff.c -- request ACPI S5 poweroff on LexKernel (SYS_REBOOT=169). */
#include <stdint.h>
typedef long i64;
static i64 sys4(i64 n, i64 a, i64 b, i64 c, i64 d) {
    i64 r;
    register i64 r10 __asm__("r10") = d;
    __asm__ volatile("syscall" : "=a"(r) : "a"(n), "D"(a), "S"(b), "d"(c), "r"(r10)
                     : "rcx", "r11", "memory");
    return r;
}
int main(void) {
    sys4(169, 0xfee1dead, 672274793, 0x4321fedc, 0);
    sys4(169, 0xfee1dead, 672274793, 0xcdef0123, 0);
    return 1;
}
