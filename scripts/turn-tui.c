// Run one native terminal turn. The provider's completion hook touches a
// guest-local marker; exiting init lets Kykeon checkpoint the workspace.
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

#define DONE "/tmp/kykeon-turn-done"
#define FAILED "/tmp/kykeon-turn-error"

int main(int argc, char **argv) {
    if (argc < 2) return 2;
    if (!strcmp(argv[1], "done") || !strcmp(argv[1], "failed")) {
        // Codex may also notify while tools are still running. Only a
        // callback after the requested artifact exists can settle the turn.
        const char *reply = getenv("KYKEON_TURN_REPLY");
        if (!strcmp(argv[1], "done") && reply) {
            struct stat st;
            if (stat(reply, &st) || !S_ISREG(st.st_mode) || st.st_size == 0) return 0;
        }
        int fd = creat(!strcmp(argv[1], "done") ? DONE : FAILED, 0600);
        if (fd < 0) return 1;
        close(fd);
        return 0;
    }

    pid_t child = fork();
    if (child < 0) { perror("fork terminal"); return 1; }
    if (child == 0) {
        execvp(argv[1], argv + 1);
        perror("start terminal");
        _exit(127);
    }
    for (;;) {
        int status;
        pid_t ended = waitpid(child, &status, WNOHANG);
        if (ended == child) return WIFEXITED(status) ? WEXITSTATUS(status) : 1;
        if (ended < 0 && errno != EINTR) { perror("wait for terminal"); return 1; }
        if (access(FAILED, F_OK) == 0) return 1;
        if (access(DONE, F_OK) == 0) return 0;
        usleep(200000);
    }
}
