/* userspace/ext4_jbd2_test.c -- Gate 34: Ring-3 ext4 (extents + metadata_csum + JBD2) E2E test */
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static int fail(const char *msg) {
    printf("[ext4_jbd2_test @ core 0] FAIL: %s (errno=%d: %s)\n", msg, errno, strerror(errno));
    return 1;
}

static pid_t spawn_lexfsd(void) {
    pid_t pid = fork();
    if (pid < 0) return -1;
    if (pid == 0) {
        char *const argv[] = { "/sbin/lexfsd", NULL };
        char *const envp[] = { NULL };
        execve("/sbin/lexfsd", argv, envp);
        _exit(127);
    }
    return pid;
}

/* lexfsd commits one more transaction and dies before writing any of them home. */
static int crash_after_commit(pid_t fs_pid, const char *msg) {
    int cfd = open("/mnt/.lexfs_test_jbd2_crash", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (cfd < 0) return fail("open /.lexfs_test_jbd2_crash");
    ssize_t cw = write(cfd, msg, strlen(msg));
    if (cw != -1 || errno != EIO) {
        close(cfd);
        return fail("expected EIO when lexfsd crashed mid-commit");
    }
    close(cfd);
    int status = 0;
    if (waitpid(fs_pid, &status, 0) != fs_pid || !WIFEXITED(status) || WEXITSTATUS(status) != 99) {
        return fail("waitpid crashed lexfsd != 99");
    }
    return 0;
}

#define REUSE_BYTES (16 * 4096)
static unsigned char reuse_want[REUSE_BYTES], reuse_got[REUSE_BYTES];

static int wait_for_mount(void) {
    struct stat st;
    for (int i = 0; i < 400; i++) {
        if (stat("/mnt/seed.txt", &st) == 0) return 0;
        usleep(10000);
    }
    return -1;
}

int main(void) {
    printf("[ext4_jbd2_test @ core 0] Part A: spawning /sbin/lexfsd...\n");
    pid_t fs_pid = spawn_lexfsd();
    if (fs_pid < 0) return fail("fork /sbin/lexfsd");
    if (wait_for_mount() != 0) return fail("timeout waiting for /mnt/seed.txt");

    /* 1. Read seeded file */
    int fd = open("/mnt/seed.txt", O_RDONLY);
    if (fd < 0) return fail("open /mnt/seed.txt");
    char sbuf[128];
    ssize_t sn = read(fd, sbuf, sizeof(sbuf) - 1);
    close(fd);
    if (sn <= 0) return fail("read /mnt/seed.txt");
    sbuf[sn] = '\0';
    if (strcmp(sbuf, "EXT4_SEED_HELLO\n") != 0) return fail("seed.txt content mismatch");
    printf("[ext4_jbd2_test @ core 0] /mnt/seed.txt verified (%zd bytes)\n", sn);

    /* 2. Nested mkdir */
    if (mkdir("/mnt/dir", 0755) != 0) return fail("mkdir /mnt/dir");
    if (mkdir("/mnt/dir/sub", 0755) != 0) return fail("mkdir /mnt/dir/sub");

    /* 3. Write 1 MiB extent-backed file & verify readback */
    const size_t ONE_MB = 1024 * 1024;
    uint8_t *wbuf = malloc(ONE_MB);
    uint8_t *rbuf = malloc(ONE_MB);
    if (!wbuf || !rbuf) return fail("malloc 1 MiB");
    for (size_t i = 0; i < ONE_MB; i++) {
        wbuf[i] = (uint8_t)((i * 131U + (i >> 8)) & 0xffU);
    }
    int efd = open("/mnt/extent_1m.bin", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (efd < 0) return fail("open /mnt/extent_1m.bin");
    size_t done = 0;
    while (done < ONE_MB) {
        ssize_t w = write(efd, wbuf + done, ONE_MB - done);
        if (w <= 0) return fail("write /mnt/extent_1m.bin");
        done += (size_t)w;
    }
    if (fsync(efd) != 0) return fail("fsync /mnt/extent_1m.bin");
    close(efd);

    efd = open("/mnt/extent_1m.bin", O_RDONLY);
    if (efd < 0) return fail("re-open /mnt/extent_1m.bin");
    done = 0;
    while (done < ONE_MB) {
        ssize_t r = read(efd, rbuf + done, ONE_MB - done);
        if (r <= 0) return fail("read /mnt/extent_1m.bin");
        done += (size_t)r;
    }
    close(efd);
    if (memcmp(wbuf, rbuf, ONE_MB) != 0) return fail("1 MiB extent_1m.bin mismatch");
    free(wbuf);
    free(rbuf);
    printf("[ext4_jbd2_test @ core 0] 1 MiB extent_1m.bin write + readback verified\n");

    /* 4. Symlink + readlink + follow */
    if (symlink("/mnt/seed.txt", "/mnt/link.txt") != 0) return fail("symlink /mnt/link.txt");
    char lbuf[128];
    ssize_t ln = readlink("/mnt/link.txt", lbuf, sizeof(lbuf) - 1);
    if (ln <= 0) return fail("readlink /mnt/link.txt");
    lbuf[ln] = '\0';
    if (strcmp(lbuf, "/mnt/seed.txt") != 0) return fail("readlink target mismatch");
    int lfd = open("/mnt/link.txt", O_RDONLY);
    if (lfd < 0) return fail("open symlink /mnt/link.txt");
    sn = read(lfd, sbuf, sizeof(sbuf) - 1);
    close(lfd);
    if (sn <= 0) return fail("read via symlink");
    sbuf[sn] = '\0';
    if (strcmp(sbuf, "EXT4_SEED_HELLO\n") != 0) return fail("symlink read content mismatch");
    printf("[ext4_jbd2_test @ core 0] symlink + readlink verified\n");

    /* 5. Rename */
    int ofd = open("/mnt/old.txt", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (ofd < 0) return fail("open /mnt/old.txt");
    if (write(ofd, "RENAME_OK\n", 10) != 10) return fail("write /mnt/old.txt");
    close(ofd);
    if (rename("/mnt/old.txt", "/mnt/renamed.txt") != 0) return fail("rename old->renamed");
    struct stat st;
    if (stat("/mnt/old.txt", &st) == 0 || errno != ENOENT) return fail("old.txt still exists after rename");
    if (stat("/mnt/renamed.txt", &st) != 0 || st.st_size != 10) return fail("stat renamed.txt");
    printf("[ext4_jbd2_test @ core 0] rename verified\n");

    /* 6. Truncate + unlink + fsync */
    int tfd = open("/mnt/tmp_trunc.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (tfd < 0) return fail("open /mnt/tmp_trunc.bin");
    char zbuf[512];
    memset(zbuf, 'A', sizeof(zbuf));
    for (int i = 0; i < 16; i++) {
        if (write(tfd, zbuf, sizeof(zbuf)) != (ssize_t)sizeof(zbuf)) return fail("write tmp_trunc");
    }
    if (ftruncate(tfd, 128) != 0) return fail("ftruncate 128");
    if (fstat(tfd, &st) != 0 || st.st_size != 128) return fail("fstat size != 128");
    if (fsync(tfd) != 0) return fail("fsync tmp_trunc");
    close(tfd);
    if (unlink("/mnt/tmp_trunc.bin") != 0) return fail("unlink tmp_trunc.bin");
    printf("[ext4_jbd2_test @ core 0] truncate + unlink + fsync verified\n");

    /* Part B: Live JBD2 crash & replay */
    printf("[ext4_jbd2_test @ core 0] Part B: triggering JBD2 committed-but-uncheckpointed crash...\n");
    const char *rec_msg = "JBD2_REPLAY_OK_42\n";
    if (crash_after_commit(fs_pid, rec_msg) != 0) return 1;
    int status = 0;
    printf("[ext4_jbd2_test @ core 0] lexfsd exited with 99; checking -EIO while unmounted...\n");

    int ufd = open("/mnt/seed.txt", O_RDONLY);
    if (ufd >= 0 || errno != EIO) {
        if (ufd >= 0) close(ufd);
        return fail("expected -EIO on /mnt while unmounted");
    }

    printf("[ext4_jbd2_test @ core 0] respawning /sbin/lexfsd for JBD2 replay...\n");
    fs_pid = spawn_lexfsd();
    if (fs_pid < 0) return fail("respawn /sbin/lexfsd");
    if (wait_for_mount() != 0) return fail("timeout waiting for /mnt remount");

    int rfd = open("/mnt/recovered_from_jbd2.txt", O_RDONLY);
    if (rfd < 0) return fail("open /mnt/recovered_from_jbd2.txt after JBD2 replay");
    char rmsg[64];
    ssize_t rn = read(rfd, rmsg, sizeof(rmsg) - 1);
    close(rfd);
    if (rn <= 0) return fail("read /mnt/recovered_from_jbd2.txt");
    rmsg[rn] = '\0';
    if (strcmp(rmsg, rec_msg) != 0) return fail("recovered_from_jbd2.txt content mismatch");
    printf("[ext4_jbd2_test @ core 0] PASS: JBD2 recovered /mnt/recovered_from_jbd2.txt = %s", rmsg);

    /* Part C: a block that was a directory's, and is in the journal as that, is file
     * data by the time of the crash. Replay must leave the data alone. */
    if (mkdir("/mnt/reuse_dir", 0755) != 0) return fail("mkdir /mnt/reuse_dir");
    /* Only the new directory's own fsync commits it: nothing else of it is dirty. */
    int dfd = open("/mnt/reuse_dir", O_RDONLY);
    if (dfd < 0 || fsync(dfd) != 0) return fail("commit the new directory");
    close(dfd);
    if (rmdir("/mnt/reuse_dir") != 0) return fail("rmdir /mnt/reuse_dir");
    for (size_t i = 0; i < REUSE_BYTES; i++) reuse_want[i] = (unsigned char)(i * 7 + (i >> 12) + 1);
    int ufd2 = open("/mnt/reused.bin", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (ufd2 < 0) return fail("open /mnt/reused.bin");
    if (write(ufd2, reuse_want, REUSE_BYTES) != REUSE_BYTES) return fail("write /mnt/reused.bin");
    if (fsync(ufd2) != 0) return fail("fsync /mnt/reused.bin");
    close(ufd2);
    if (crash_after_commit(fs_pid, rec_msg) != 0) return 1;
    fs_pid = spawn_lexfsd();
    if (fs_pid < 0) return fail("respawn /sbin/lexfsd (part C)");
    if (wait_for_mount() != 0) return fail("timeout waiting for /mnt remount (part C)");
    ufd2 = open("/mnt/reused.bin", O_RDONLY);
    if (ufd2 < 0) return fail("open /mnt/reused.bin after replay");
    size_t got = 0;
    while (got < REUSE_BYTES) {
        ssize_t r = read(ufd2, reuse_got + got, REUSE_BYTES - got);
        if (r <= 0) return fail("read /mnt/reused.bin");
        got += (size_t)r;
    }
    close(ufd2);
    for (size_t i = 0; i < REUSE_BYTES; i++) {
        if (reuse_got[i] != reuse_want[i]) {
            printf("[ext4_jbd2_test @ core 0] FAIL: replay changed byte %zu of /mnt/reused.bin (block %zu of it)\n", i, i / 4096);
            return 1;
        }
    }
    printf("[ext4_jbd2_test @ core 0] PASS: replay left a reused block's data alone\n");

    /* Cleanly stop lexfsd before exiting */
    kill(fs_pid, SIGTERM);
    waitpid(fs_pid, &status, 0);
    printf("[ext4_jbd2_test @ core 0] ALL GATE 34 EXT4 + JBD2 REPLAY CHECKS PASSED!\n");
    return 0;
}
