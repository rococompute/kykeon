/* Interactive model-free thread. The Kykeon shell executes each line in
 * the guest, giving operators the same terminal/inbox path as model CLIs. */
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <string.h>

int main(void) {
    char *line = NULL;
    size_t size = 0;
    while (fputs("$ ", stdout), fflush(stdout), getline(&line, &size, stdin) > 0) {
        /* exit ends the session, so the guest checkpoints a kept workspace. */
        if (strcmp(line, "exit\n") == 0 || strcmp(line, "exit\r\n") == 0) break;
        if (system(line) < 0) perror("sh");
    }
    free(line);
    return 0;
}
