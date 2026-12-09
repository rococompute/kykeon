#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

typedef int (*clock_fn)(clockid_t, struct timespec *);
static _Atomic(clock_fn) libc_clock;
static _Atomic int use_wall, emit_marker;
static atomic_flag reported = ATOMIC_FLAG_INIT;

__attribute__((constructor)) static void configure(void)
{
    const char *mode = getenv("BENCH_CPU_WALL");
    atomic_store(&use_wall, mode && mode[0] == '1');
    atomic_store(&emit_marker, getenv("BENCH_CPU_MARK") != NULL);
    clock_fn next = (clock_fn)dlsym(RTLD_NEXT, "clock_gettime");
    if (!next) _exit(117);
    atomic_store(&libc_clock, next);
}

int clock_gettime(clockid_t id, struct timespec *out)
{
    if (id == CLOCK_THREAD_CPUTIME_ID || id == CLOCK_PROCESS_CPUTIME_ID) {
        if (atomic_load(&emit_marker) && !atomic_flag_test_and_set(&reported)) {
            static const char message[] = "BENCH_CPU_CLOCK_HIT\n";
            (void)write(STDERR_FILENO, message, sizeof(message)-1);
        }
        if (atomic_load(&use_wall)) id = CLOCK_MONOTONIC;
    }
    clock_fn next = atomic_load(&libc_clock);
    return next ? next(id, out) : (int)syscall(SYS_clock_gettime, id, out);
}
