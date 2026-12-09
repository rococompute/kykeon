#define _GNU_SOURCE
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/wait.h>
#include <unistd.h>

static int status_is(pid_t selector, int expected)
{
    int status;
    pid_t result;
    do result = waitpid(selector, &status, 0); while (result < 0 && errno == EINTR);
    return result > 0 && WIFEXITED(status) && WEXITSTATUS(status) == expected;
}

static pid_t spawn(const char *file, const char *role, const char *gate,
                   const char *ready, pid_t parent)
{
    pid_t child = fork();
    if (!child) {
        char number[32];
        snprintf(number, sizeof(number), "%d", parent);
        execl(file, file, role, gate, ready, number, NULL);
        _exit(126);
    }
    return child;
}

int main(int argc, char **argv)
{
    if (argc == 5) {
        pid_t expected = atoi(argv[4]);
        if (!strcmp(argv[1], "leaf")) {
            char c;
            if (write(atoi(argv[3]), "R", 1) != 1 || read(atoi(argv[2]), &c, 1) != 1) return 10;
            return getppid() == expected ? 42 : 11;
        }
        int stays = !strcmp(argv[1], "stays");
        pid_t leaf = spawn(argv[0], "leaf", argv[2], argv[3], stays ? getpid() : expected);
        if (leaf < 0) return 12;
        return stays && !status_is(leaf, 42) ? 13 : 0;
    }
    if(argc==1){
        if(prctl(PR_SET_CHILD_SUBREAPER,1L,0L,0L,0L))return 20;
        pid_t child=fork();
        if(child==0){
            if(prctl(PR_SET_CHILD_SUBREAPER,1L,0L,0L,0L))_exit(21);
            execl(argv[0],argv[0],"registered-before-exec",(char*)NULL);
            _exit(22);
        }
        return child<0 || !status_is(child,0);
    }
    if(argc!=2 || strcmp(argv[1],"registered-before-exec"))return 23;
    for (int i = 0; i < 16; ++i) {
        int gate[2], ready[2];
        if (pipe(gate) || pipe(ready)) return 2;
        char g[20], r[20], c;
        snprintf(g, sizeof(g), "%d", gate[0]);
        snprintf(r, sizeof(r), "%d", ready[1]);
        pid_t leaves = spawn(argv[0], "leaves", g, r, getpid());
        pid_t stays = spawn(argv[0], "stays", g, r, getpid());
        if (leaves < 0 || stays < 0) return 3;
        if (read(ready[0], &c, 1) != 1 || read(ready[0], &c, 1) != 1) return 4;
        if (!status_is(leaves, 0) || write(gate[1], "GG", 2) != 2) return 5;
        if (!status_is(stays, 0) || !status_is(-1, 42)) return 6;
        int status;
        if (waitpid(-1, &status, WNOHANG) != -1 || errno != ECHILD) return 7;
        close(gate[0]); close(gate[1]); close(ready[0]); close(ready[1]);
    }
    puts("ADOPTION 16"); return 0;
}
