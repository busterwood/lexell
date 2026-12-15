/* musl-gcc -O2 tests/xhci_hid.c -o /tmp/test-hid && /tmp/test-hid */
#include <assert.h>
#include <stdarg.h>
#include <unistd.h>
static long capture(long number, ...);
#define syscall capture
#define main xhci_driver_main
#include "../userspace/xhci_drv.c"
#undef main
#undef syscall

static struct input_event captured[32];
static size_t count;
static long tty;
static long capture(long number, ...) {
    va_list args;
    va_start(args, number);
    size_t bytes = 0;
    if (number == SYS_LEXELL_INPUT_PUSH) {
        struct input_event *events = va_arg(args, struct input_event *);
        bytes = va_arg(args, size_t);
        assert(bytes % 16 == 0 && count + bytes / 16 <= 32);
        memcpy(captured + count, events, bytes);
        count += bytes / 16;
    } else {
        assert(number == SYS_LEXELL_TTY_INJECT);
        tty = va_arg(args, long);
    }
    va_end(args);
    return bytes;
}

int main(void) {
    const uint8_t down[8] = {0x80, 0, 0x1f, 4}; /* right GUI, 2, A */
    const uint8_t up[8] = {0};
    g_desktop_input = 1;
    hid_process_report(down, 8);
    assert(count == 3 && !tty && captured[0].code == 126);
    assert(captured[1].kind == KEY_DOWN && captured[1].mods == 8 && captured[1].code == 3);
    assert(captured[2].code == 30);
    hid_process_report((uint8_t[8]){0x80, 0, 4, 0x1f}, 8);
    hid_process_report((uint8_t[8]){0, 0, 1}, 8); /* rollover */
    hid_process_report(up, 7);
    assert(count == 3);
    hid_mouse_report((uint8_t[]){1, 0xff, 2}, 3);
    assert(count == 5 && captured[3].kind == MOUSE_REL && captured[3].mods == 8);
    assert(captured[3].x == -1 && captured[3].y == 2);
    assert(captured[4].kind == MOUSE_BTN && captured[4].code == 1);
    hid_mouse_report((uint8_t[]){1, 0, 0}, 3);
    hid_mouse_report(up, 2);
    assert(count == 5);
    hid_mouse_report((uint8_t[]){0, 0, 0, 1}, 4);
    assert(count == 7 && captured[5].code == 0 && captured[6].kind == WHEEL && captured[6].y == -1);
    hid_process_report(up, 8);
    assert(count == 10 && captured[9].kind == KEY_UP && !captured[9].mods);
    assert(hid_mods(0xf0) == 15 && hid_mods(0x0f) == 15);
    assert(hid_interval_to_xhci(3, 1) == 0 && hid_interval_to_xhci(2, 10) == 6);
    g_desktop_input = 0;
    hid_process_report((uint8_t[8]){2, 0, 4}, 8);
    assert(tty == 'A' && count == 10);
    puts("PASS USB keyboard, mouse and console reports");
}
