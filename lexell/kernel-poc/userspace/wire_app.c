/* userspace/wire_app.c -- the service of tests/test_lexplex_wire.py. It reads the team
 * secret WIRE_KEY and logs it backwards once a second: a log line that no client sends,
 * so the test can look for it on the wire. `app show` prints the secret, for exec. */
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static size_t secret(char *s, size_t max) {
    FILE *f = fopen("/run/team-secrets/WIRE_KEY", "r");
    if (!f) return 0;
    size_t n = fread(s, 1, max - 1, f);
    fclose(f);
    s[n] = 0;
    return n;
}

int main(int argc, char **argv) {
    char s[128], back[128];
    if (argc > 1 && !strcmp(argv[1], "show")) {
        if (!secret(s, sizeof s)) return 1;
        puts(s);
        return 0;
    }
    for (;;) {
        size_t n = secret(s, sizeof s);
        for (size_t i = 0; i < n; i++) back[i] = s[n - 1 - i];
        back[n] = 0;
        if (n) printf("line:%s\n", back);
        else puts("no secret");
        fflush(stdout);
        sleep(1);
    }
}
