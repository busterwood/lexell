#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static int run_cmd(const char *tag, char *const argv[]) {
    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "[phase12] fork failed for %s\n", tag);
        return -1;
    }
    if (pid == 0) {
        char *const envp[] = {
            "PATH=/bin:/usr/bin",
            "HOME=/tmp",
            "LD_LIBRARY_PATH=/lib:/usr/lib",
            NULL
        };
        execve(argv[0], argv, envp);
        fprintf(stderr, "[phase12] execve(%s) failed\n", argv[0]);
        _exit(127);
    }
    int status = 0;
    if (waitpid(pid, &status, 0) != pid) {
        fprintf(stderr, "[phase12] waitpid failed for %s\n", tag);
        return -1;
    }
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        fprintf(stderr, "[phase12] %s exited abnormally (status=0x%x)\n", tag, status);
        return -1;
    }
    return 0;
}

int main(void) {
    printf("[phase12 @ core 0] starting Gate 13 dynamic ELF + unmodified host Lua & SQLite3 suite...\n");
    fflush(stdout);

    /* 1. Dynamically linked musl binary + libdynmath.so */
    char *const dyn_argv[] = { "/bin/dyn_musl_test", NULL };
    if (run_cmd("dyn_musl_test", dyn_argv) != 0) {
        return 1;
    }

    /* 2. Unmodified Arch Linux host /usr/bin/lua */
    const char *lua_script =
        "local function fib(n) return n < 2 and n or fib(n-1)+fib(n-2) end; "
        "local t = {9, 3, 7, 1, 5}; table.sort(t); "
        "local s = table.concat(t, ','); "
        "local v = math.floor(math.sin(math.pi / 2) * 1000 + 0.5); "
        "print(string.format('[lua @ core 0] fib(15)=%d sorted=%s sin=%d', fib(15), s, v)); "
        "assert(fib(15) == 610 and s == '1,3,5,7,9' and v == 1000)";
    char *const lua_argv[] = {
        "/usr/bin/lua",
        "-e",
        (char *)lua_script,
        NULL
    };
    if (run_cmd("host_lua", lua_argv) != 0) {
        return 2;
    }

    /* 3. Unmodified Arch Linux host /usr/bin/sqlite3 writing persistent ext2 /mnt/gate13.db */
    char *const sql_write_argv[] = {
        "/usr/bin/sqlite3",
        "/mnt/gate13.db",
        "CREATE TABLE items(id INTEGER PRIMARY KEY, name TEXT, qty INT);"
        "INSERT INTO items(name, qty) VALUES('alpha', 10),('beta', 25),('gamma', 17);"
        "SELECT name || ':' || qty FROM items ORDER BY id;"
        "SELECT 'SUM=' || SUM(qty) FROM items;",
        NULL
    };
    if (run_cmd("host_sqlite3_write", sql_write_argv) != 0) {
        return 3;
    }

    /* 4. Second /usr/bin/sqlite3 process verifying persistence on /mnt/gate13.db */
    char *const sql_read_argv[] = {
        "/usr/bin/sqlite3",
        "/mnt/gate13.db",
        "SELECT COUNT(*) || '|' || SUM(qty) FROM items;",
        NULL
    };
    if (run_cmd("host_sqlite3_read", sql_read_argv) != 0) {
        return 4;
    }

    printf("PHASE12_GATE13_PASS\n");
    fflush(stdout);
    return 0;
}
