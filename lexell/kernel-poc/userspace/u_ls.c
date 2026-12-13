/* userspace/u_ls.c
 * Minimal POSIX /bin/ls compiled with:
 *   musl-gcc -static -O2 userspace/u_ls.c -o ls
 */
#include <dirent.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int cmp_str_ptr(const void *a, const void *b) {
    const char *sa = *(const char *const *)a;
    const char *sb = *(const char *const *)b;
    return strcmp(sa, sb);
}

int main(int argc, char **argv) {
    const char *path = (argc > 1) ? argv[1] : ".";
    DIR *dir = opendir(path);
    if (!dir) {
        perror("ls");
        return 1;
    }

    size_t cap = 16;
    size_t count = 0;
    char **names = malloc(cap * sizeof(char *));
    if (!names) {
        closedir(dir);
        return 1;
    }

    struct dirent *ent;
    while ((ent = readdir(dir)) != NULL) {
        if (strcmp(ent->d_name, ".") == 0 || strcmp(ent->d_name, "..") == 0) {
            continue;
        }
        if (count == cap) {
            cap *= 2;
            char **tmp = realloc(names, cap * sizeof(char *));
            if (!tmp) {
                for (size_t i = 0; i < count; i++) free(names[i]);
                free(names);
                closedir(dir);
                return 1;
            }
            names = tmp;
        }
        size_t len = strlen(ent->d_name);
        names[count] = malloc(len + 1);
        if (!names[count]) {
            for (size_t i = 0; i < count; i++) free(names[i]);
            free(names);
            closedir(dir);
            return 1;
        }
        memcpy(names[count], ent->d_name, len + 1);
        count++;
    }
    closedir(dir);

    if (count > 1) {
        qsort(names, count, sizeof(char *), cmp_str_ptr);
    }

    for (size_t i = 0; i < count; i++) {
        printf("%s\n", names[i]);
        free(names[i]);
    }
    free(names);
    fflush(stdout);
    return 0;
}
