#define _GNU_SOURCE
#include <errno.h>
#include <linux/futex.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

static int *word;
static int ready[2], finish[2];

static void *wait_on_word(void *unused) {
    (void)unused;
    if (write(ready[1], "r", 1) != 1) _exit(11);
    int rc = syscall(SYS_futex, word, FUTEX_WAIT, 0, NULL, NULL, 0);
    _exit(rc == 0 ? 0 : 12);
}

int main(void) {
    word = mmap(NULL, 4096, PROT_READ | PROT_WRITE,
                MAP_ANONYMOUS | MAP_SHARED, -1, 0);
    if (word == MAP_FAILED || pipe(ready) || pipe(finish)) return 1;
    pid_t old = fork();
    char mark;
    if (old < 0) return 2;
    if (old == 0) {
        pthread_t t;
        if (pthread_create(&t, NULL, wait_on_word, NULL)) _exit(3);
        if (read(finish[0], &mark, 1) != 1) _exit(4);
        _exit(0);
    }
    if (read(ready[0], &mark, 1) != 1) return 5;
    usleep(50000);
    if (write(finish[1], "x", 1) != 1) return 6;
    int status;
    if (waitpid(old, &status, 0) != old || status != 0) return 7;
    int stale = syscall(SYS_futex, word, FUTEX_WAKE, 1, NULL, NULL, 0);
    pid_t live = fork();
    if (live < 0) return 8;
    if (live == 0) wait_on_word(NULL);
    if (read(ready[0], &mark, 1) != 1) return 9;
    usleep(50000);
    int woke = syscall(SYS_futex, word, FUTEX_WAKE, 1, NULL, NULL, 0);
    if (woke != 1) kill(live, SIGKILL);
    if (waitpid(live, &status, 0) != live) return 10;
    printf("WAITER_RESULT stale=%d live=%d status=%d\n", stale, woke, status);
    return stale || woke != 1 || status != 0;
}
