#define _GNU_SOURCE
#include <errno.h>
#include <inttypes.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static uint64_t now_ns(void) {
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t)) _exit(31);
    return (uint64_t)t.tv_sec * 1000000000 + t.tv_nsec;
}

static int measure(int width) {
    int gate[2], pids[32];
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, gate)) return 1;
    for (int i = 0; i < width; ++i) {
        pids[i] = fork();
        if (pids[i] == 0) {
            char byte;
            _exit(read(gate[0], &byte, 1) == 1 ? 42 : 30);
        }
        if (pids[i] < 0) return 2;
    }
    siginfo_t info;
    uint64_t start = now_ns();
    for (int i = 0; i < 2048; ++i) {
        if (waitid(P_ALL, 0, &info, WEXITED | WNOHANG) || info.si_pid || info.si_signo) return 3;
    }
    uint64_t elapsed = now_ns() - start;
    char bytes[32] = {0};
    if (write(gate[1], bytes, width) != width) return 4;
    for (int i = 0; i < width; ++i) {
        if (waitid(P_ALL, 0, &info, WEXITED) || info.si_code != CLD_EXITED || info.si_status != 42) return 5;
        int j = 0;
        while (j < width && pids[j] != info.si_pid) ++j;
        if (j == width) return 6;
        pids[j] = -1;
    }
    if (waitid(P_ALL, 0, &info, WEXITED | WNOHANG) != -1 || errno != ECHILD) return 7;
    close(gate[0]);
    close(gate[1]);
    printf("WAITWIDTH %d 2048 %" PRIu64 "\n", width, elapsed);
    fflush(stdout);
    return 0;
}
static int nested(void *unused) {
    (void)unused;
    for (int width = 1; width <= 32; width *= 4) {
        int rc = measure(width);
        if (rc) return rc;
    }
    return measure(32);
}
int main(void) {
    static char stack[1 << 16] __attribute__((aligned(16)));
    int pid = clone(nested, stack + sizeof(stack), CLONE_NEWUSER | CLONE_NEWPID | SIGCHLD, NULL);
    int status;
    if (pid < 0 || waitpid(pid, &status, 0) != pid || !WIFEXITED(status)) return 8;
    return WEXITSTATUS(status);
}
