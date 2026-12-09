#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    if (!strcmp(argv[1], "notify") || !strcmp(argv[1], "poll")) {
        struct timespec ts;
        char ns[32];
        if (clock_gettime(CLOCK_MONOTONIC, &ts)) return 2;
        snprintf(ns, sizeof ns, "%lld", (long long)ts.tv_sec * 1000000000 + ts.tv_nsec);
        if (setenv("START_NS", ns, 1)) return 3;
        execl("/bin/sh", "sh", !strcmp(argv[1], "poll") ? "/diag/poll" : "/diag/notify", (char *)NULL);
        return 4;
    }
    if (strcmp(argv[1], "server")) return 5;
    int ends[2];
    if (pipe(ends)) return 6;
    pid_t child = fork();
    if (child < 0) return 7;
    if (!child) {
        close(ends[0]);
        char fd[32];
        snprintf(fd, sizeof fd, "%d", ends[1]);
        execl("/usr/bin/Xvfb", "Xvfb", ":0", "-screen", "0", "800x600x24",
              "-nolisten", "tcp", "-nolisten", "local", "-noreset", "-displayfd", fd, (char *)NULL);
        _exit(8);
    }
    close(ends[1]);
    char expected[] = "0\n";
    for (int i = 0; i < 2; ++i) {
        char c;
        ssize_t n;
        do { n = read(ends[0], &c, 1); } while (n < 0 && errno == EINTR);
        if (n != 1 || c != expected[i]) return 9;
    }
    close(ends[0]);
    return 0;
}
