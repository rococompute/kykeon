/* Keep low guest mappings occupied while a second executable starts, as
 * happens when the Codex TUI spawns a thread command. */
#include <stdio.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>

int main(void) {
    for (int i = 0; i < 32; i++) {
        if (mmap(NULL, 64UL << 20, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS,
                 -1, 0) == MAP_FAILED) {
            perror("reserve test window");
            return 1;
        }
    }
    pid_t child = fork();
    if (child == 0) {
        execl("/usr/bin/thread", "thread", "plan", (char *)NULL);
        _exit(127);
    }
    int status;
    if (child < 0 || waitpid(child, &status, 0) < 0) {
        perror("start thread client");
        return 1;
    }
    /* The fixture has no plan cache. A normal client error exits 1;
     * Go runtime startup failure exits 2 before reaching the plan code. */
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 1) return 1;
    puts("thread client started under pressure");
    return 0;
}
