#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>

/* Keep a parent mapping live while the child replaces its image often enough
   to exhaust a 4 GiB guest if the old process allocations are forgotten. */
int main(int argc, char **argv) {
    const size_t length = 16 * 1024 * 1024;
    unsigned char *pages = mmap(NULL, length, PROT_READ | PROT_WRITE,
                                MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (pages == MAP_FAILED) {
        perror("mmap");
        return 1;
    }

    unsigned step = argc > 1 ? (unsigned)atoi(argv[1]) : 0;
    memset(pages, (unsigned char)step, length);
    if (argc == 1) {
        pid_t child = fork();
        if (child < 0) return 2;
        if (child > 0) {
            int status;
            if (waitpid(child, &status, 0) != child || !WIFEXITED(status) ||
                WEXITSTATUS(status) != 0) return 3;
            for (size_t i = 0; i < length; i++) {
                if (pages[i] != 0) return 4;
            }
            puts("PASS: exec reclaimed child mappings and preserved the parent");
            return 0;
        }
    }
    if (step == 256) return 0;

    char next[16];
    snprintf(next, sizeof(next), "%u", step + 1);
    execl(argv[0], argv[0], next, (char *)NULL);
    perror("exec");
    return 5;
}
