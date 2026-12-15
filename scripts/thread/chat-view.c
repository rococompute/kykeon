/* Keep the transcript of a one-turn CLI in the thread's terminal. */
#include <errno.h>
#include <stdio.h>
#include <sys/wait.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc < 4) return 2;
    printf("\033[2J\033[H\033[1m%s\033[0m  ·  Chat view\n\n\033[1mYou\033[0m\n", argv[1]);
    for (const unsigned char *p = (const unsigned char *)argv[argc-1]; *p; ++p)
        if (*p >= 32 && *p != 127) putchar(*p);
    fputs("\n\n", stdout);
    fflush(stdout);

    pid_t child = fork();
    if (child < 0) { perror("chat view fork"); return 1; }
    if (!child) {
        execv(argv[2], argv+2);
        perror("chat view exec");
        _exit(127);
    }
    int status;
    while (waitpid(child, &status, 0) < 0) {
        if (errno == EINTR) continue;
        perror("chat view wait");
        return 1;
    }
    if (WIFSIGNALED(status))
        printf("\nAgent ended on signal %d.\n", WTERMSIG(status));
    else if (WEXITSTATUS(status))
        printf("\nAgent exited with status %d.\n", WEXITSTATUS(status));
    else
        puts("\nTurn complete.");
    puts("Read-only chat view");
    fflush(stdout);
    /* Exiting would make the durable supervisor submit the original goal again. */
    for (;;) sleep(3600);
}
