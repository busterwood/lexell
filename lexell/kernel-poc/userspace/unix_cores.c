/* Gate 64: Unix sockets by path when the threads of a process, or the process itself,
 * are on other cores than core 0, where the file system is. Each thread listens on its
 * own path, connects to the next thread's and to the main thread's, and a forked process
 * connects to the main thread's too. On LexFS (/mnt) and on the root file system. Prints
 * the main thread's core; exits 0 if every byte arrived. */
#define _GNU_SOURCE
#include <errno.h>
#include <pthread.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

#define N 8

static const char *dir;
static pthread_barrier_t listening, connected;
static int bad, elsewhere, main_cpu;

static void failed(const char *what, int who) {
    printf("[unix_cores] FAIL %s %s thread=%d cpu=%d errno=%d\n", dir, what, who, sched_getcpu(), errno);
    __atomic_add_fetch(&bad, 1, __ATOMIC_SEQ_CST);
}

static socklen_t name(struct sockaddr_un *a, int who) {
    memset(a, 0, sizeof(*a));
    a->sun_family = AF_UNIX;
    snprintf(a->sun_path, sizeof(a->sun_path), "%s/u%d.sock", dir, who);
    return sizeof(*a);
}

static int listener(int who) {
    struct sockaddr_un a;
    socklen_t l = name(&a, who);
    unlink(a.sun_path);
    int s = socket(AF_UNIX, SOCK_STREAM, 0);
    if (s < 0) failed("socket", who);
    else if (bind(s, (void *)&a, l)) failed("bind", who);
    else if (listen(s, 16)) failed("listen", who);
    return s;
}

/* Connects to who's listener and sends one byte. */
static void send_to(int who, char byte, int from) {
    struct sockaddr_un a;
    socklen_t l = name(&a, who);
    int s = socket(AF_UNIX, SOCK_STREAM, 0);
    if (s < 0 || connect(s, (void *)&a, l)) failed("connect", from);
    else if (write(s, &byte, 1) != 1) failed("write", from);
    close(s);
}

static int take(int s, int who) {
    char byte = 0;
    int c = accept(s, NULL, NULL);
    if (c < 0 || read(c, &byte, 1) != 1) failed("accept", who);
    close(c);
    return byte;
}

static void *run(void *arg) {
    int me = (int)(long)arg;
    for (volatile int i = 0; i < 3000000; i++) {}   /* time to be taken by an idle core */
    if (sched_getcpu() != main_cpu) __atomic_add_fetch(&elsewhere, 1, __ATOMIC_SEQ_CST);
    int s = listener(me);
    pthread_barrier_wait(&listening);
    send_to((me + 1) % N, 'a' + me, me);
    send_to(N, 'A' + me, me);
    pthread_barrier_wait(&connected);
    if (!bad && take(s, me) != 'a' + (me + N - 1) % N) failed("byte", me);
    close(s);
    return NULL;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    alarm(30);
    main_cpu = sched_getcpu();
    printf("[unix_cores] main cpu=%d\n", main_cpu);
    mkdir("/mnt/ux", 0755);
    static const char *dirs[2] = { "/mnt/ux", "/tmp" };
    for (int k = 0; k < 2 && !bad; k++) {
        dir = dirs[k];
        int s = listener(N), go[2];
        if (pipe(go)) return 2;
        pid_t child = fork();
        if (child == 0) {
            char c;
            if (read(go[0], &c, 1) != 1) _exit(2);
            bad = 0;
            send_to(N, '!', -1);
            _exit(bad);
        }
        pthread_t t[N];
        pthread_barrier_init(&listening, NULL, N);
        pthread_barrier_init(&connected, NULL, N);
        for (int i = 0; i < N; i++) if (pthread_create(&t[i], NULL, run, (void *)(long)i)) return 2;
        if (write(go[1], "g", 1) != 1) return 2;
        int seen = 0;
        for (int i = 0; i < N + 1 && !bad; i++) {
            int c = take(s, N);
            seen |= c == '!' ? 1 << N : 1 << (c - 'A');
        }
        for (int i = 0; i < N; i++) pthread_join(t[i], NULL);
        int st = 0;
        if (waitpid(child, &st, 0) != child || st) failed("child", -1);
        if (!bad && seen != (1 << (N + 1)) - 1) failed("seen", N);
        close(s);
        close(go[0]);
        close(go[1]);
        for (int i = 0; i <= N; i++) {
            struct sockaddr_un a;
            name(&a, i);
            unlink(a.sun_path);
        }
    }
    if (!elsewhere) { printf("[unix_cores] FAIL no thread ran on another core\n"); bad++; }
    if (!bad) printf("[unix_cores] PASS cpu=%d threads_elsewhere=%d\n", main_cpu, elsewhere);
    return bad ? 1 : 0;
}
