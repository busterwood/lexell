#include <stddef.h>

int dyn_magic(void) {
    return 0x1337CAFE;
}

int dyn_fib(int n) {
    if (n <= 1) {
        return n;
    }
    int a = 0;
    int b = 1;
    for (int i = 2; i <= n; i++) {
        int c = a + b;
        a = b;
        b = c;
    }
    return b;
}

unsigned long dyn_checksum(const unsigned char *buf, size_t n) {
    unsigned long h = 5381UL;
    for (size_t i = 0; i < n; i++) {
        h = ((h << 5) + h) ^ buf[i];
    }
    return h;
}
