/* userspace/exec_target.c
 * Compile on standard Linux host with:
 *   musl-gcc -static -O2 userspace/exec_target.c -o build/exec_target.elf
 *
 * Target binary for Phase 7B Gate 7 `execve("/bin/mod2", ...)` verification.
 */
#include <stdio.h>
#include <unistd.h>

int main(int argc, char **argv) {
    (void)argc;
    (void)argv;
    printf("[exec_target] pid=%d ppid=%d execve ok!\n", (int)getpid(), (int)getppid());
    fflush(stdout);
    return 77;
}
