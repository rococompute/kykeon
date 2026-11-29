#include <pthread.h>
#include <stdio.h>
#include <sys/wait.h>
#include <unistd.h>

static pthread_rwlock_t lock = PTHREAD_RWLOCK_INITIALIZER;
static void *idle(void *unused) { return unused; }

int main(int argc, char **argv) {
    pthread_t thread;
    if (pthread_create(&thread, NULL, idle, NULL) || pthread_join(thread, NULL))
        return 2;
    if (pthread_rwlock_wrlock(&lock))
        return 3;
    pid_t child = fork();
    if (child < 0)
        return 4;
    if (child == 0) {
        if (argc == 1) {
            execl(argv[0], argv[0], "remapped", (char *)NULL);
            _exit(9);
        }
        _exit(0);
    }
    if (pthread_rwlock_unlock(&lock))
        return 5;
    int result = pthread_rwlock_trywrlock(&lock);
    if (result) {
        fprintf(stderr, "Parent lost rwlock ownership across fork: %d\n", result);
        return 6;
    }
    if (pthread_rwlock_unlock(&lock))
        return 7;
    int status;
    if (waitpid(child, &status, 0) != child || status)
        return 8;
    puts("Fork preserved parent rwlock ownership");
}
