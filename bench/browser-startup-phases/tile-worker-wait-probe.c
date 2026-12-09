#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <sys/syscall.h>
#include <unistd.h>

#include <time.h>
#include <stdlib.h>
static _Thread_local int tile_worker;
/* Linux arm64 passes all prctl arguments in integer registers. */
int prctl(int option, unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    int ret = syscall(SYS_prctl, option, a, b, c, d);
    if (option == 15 && a && !ret) {
        const char *name = (const char *)a;
        tile_worker = !strcmp(name, "CompositorTileWorker1");
    }
    return ret;
}

int pthread_cond_wait(pthread_cond_t *cond, pthread_mutex_t *mutex) {
    if (!tile_worker || getenv("TILE_CONTROL")) {
        int (*original)(pthread_cond_t *, pthread_mutex_t *) = dlsym(RTLD_NEXT, "pthread_cond_wait");
        return original(cond, mutex);
    }
    int (*clock_wait)(pthread_cond_t *, pthread_mutex_t *, clockid_t, const struct timespec *) =
        dlsym(RTLD_NEXT, "pthread_cond_clockwait");
    if (!clock_wait) return ENOSYS;
    struct timespec deadline;
    if (clock_gettime(CLOCK_MONOTONIC, &deadline)) return errno;
    deadline.tv_nsec += 32000000;
    if (deadline.tv_nsec >= 1000000000) { deadline.tv_sec++; deadline.tv_nsec -= 1000000000; }
    int result = clock_wait(cond, mutex, CLOCK_MONOTONIC, &deadline);
    if (result == ETIMEDOUT) {
        static _Thread_local int reported;
        if (!reported) {
            static const char marker[] = "TILE_WAIT_TIMEOUT\n";
            write(2, marker, sizeof marker - 1);
            reported = 1;
        }
        return 0;
    }
    return result;
}
