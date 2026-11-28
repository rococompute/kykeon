#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

int main(int argc, char **argv) {
    if (setenv("KYKEON_FORK_TEST", "parent", 1) != 0)
        return 2;

    pid_t child = fork();
    if (child < 0)
        return 3;

    if (child == 0) {
        if (argc == 1) {
            execl(argv[0], argv[0], "second-instance", (char *)0);
            _exit(4);
        }
        static char entry[] = "KYKEON_FORK_TEST=child";
        static char *child_environment[] = {entry, NULL};
        environ = child_environment;
        _exit(0);
    }

    int status;
    if (waitpid(child, &status, 0) != child ||
        !WIFEXITED(status) || WEXITSTATUS(status) != 0)
        return 5;

    const char *value = getenv("KYKEON_FORK_TEST");
    if (!value || strcmp(value, "parent") != 0) {
        fprintf(stderr, "Nested child environment write reached its parent\n");
        return 6;
    }
    puts("Fork preserved the parent environment");
    return 0;
}
