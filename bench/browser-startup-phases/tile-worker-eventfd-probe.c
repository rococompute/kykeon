#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <sys/eventfd.h>
#include <sys/syscall.h>
#include <unistd.h>

/* Bench probe for Chromium's single named worker, in the arm64 fixture. */
static _Thread_local int worker;
static _Atomic(pthread_cond_t *) waiting_on;
static _Atomic int owner_pid;
static _Atomic int event_fd = -1;

#ifdef TILE_TRACE_STAGES
#define STAGE(name) do { \
    static _Atomic int shown; \
    if (!atomic_exchange(&shown, 1)) write(2, name "\n", sizeof(name)); \
} while (0)
#else
#define STAGE(name) ((void)0)
#endif

int prctl(int option, unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    int result = syscall(SYS_prctl, option, a, b, c, d);
    if (option == 15 && a && result == 0)
        worker = strcmp((char *)a, "CompositorTileWorker1") == 0;
    if (option == 15 && worker) STAGE("TILE_NAMED");
    return result;
}

int pthread_cond_wait(pthread_cond_t *condition, pthread_mutex_t *mutex) {
    if (worker && !getenv("TILE_CONTROL")) {
        int pid = getpid();
        if (atomic_load(&owner_pid) != pid) {
            int fd = eventfd(0, EFD_CLOEXEC);
            if (fd >= 0) {
                atomic_store(&event_fd, fd);
                atomic_store(&owner_pid, pid);
            }
        }
        if (atomic_load(&owner_pid) == pid) {
            int fd = atomic_load(&event_fd);
            atomic_store(&waiting_on, condition);
            STAGE("TILE_PUBLISHED");
            int result = pthread_mutex_unlock(mutex);
            if (result != 0) {
                atomic_store(&waiting_on, NULL);
                return result;
            }
            STAGE("TILE_UNLOCKED");
            eventfd_t value;
            int received;
            do { received = eventfd_read(fd, &value); } while (received < 0 && errno == EINTR);
            int error = received < 0 ? errno : 0;
            STAGE("TILE_READ_RETURN");
            atomic_store(&waiting_on, NULL);
            result = pthread_mutex_lock(mutex);
            if (error) write(2, "TILE_EVENT_READ_ERROR\n", 22);
            static _Thread_local int reported;
            if (!error && !reported) {
                write(2, "TILE_EVENT_RECEIVED\n", 20);
                reported = 1;
            }
            return result ? result : error;
        }
    }
    int (*original)(pthread_cond_t *, pthread_mutex_t *) = dlsym(RTLD_NEXT, "pthread_cond_wait");
    return original(condition, mutex);
}

static void notify_worker(pthread_cond_t *condition) {
    if (atomic_load(&waiting_on) != condition || atomic_load(&owner_pid) != getpid()) return;
    STAGE("TILE_NOTIFY_BEGIN");
    int saved = errno;
    int result;
    do { result = eventfd_write(atomic_load(&event_fd), 1); } while (result < 0 && errno == EINTR);
    STAGE("TILE_NOTIFY_RETURN");
    if (result < 0) write(2, "TILE_EVENT_WRITE_ERROR\n", 23);
    errno = saved;
}

int pthread_cond_signal(pthread_cond_t *condition) {
    int (*original)(pthread_cond_t *) = dlsym(RTLD_NEXT, "pthread_cond_signal");
    int result = original(condition);
    if (!result) notify_worker(condition);
    return result;
}

int pthread_cond_broadcast(pthread_cond_t *condition) {
    int (*original)(pthread_cond_t *) = dlsym(RTLD_NEXT, "pthread_cond_broadcast");
    int result = original(condition);
    if (!result) notify_worker(condition);
    return result;
}
