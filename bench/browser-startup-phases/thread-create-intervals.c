#define _GNU_SOURCE
#include <pthread.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <errno.h>
#include <time.h>
#include <unistd.h>

static uint64_t stamp(void)
{
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t))
        _exit(124);
    return (uint64_t)t.tv_sec * 1000000000 + t.tv_nsec;
}

int pthread_create(pthread_t *thread, const pthread_attr_t *attr,
                   void *(*entry)(void *), void *arg)
{
    int saved = errno;
    int (*create)(pthread_t *, const pthread_attr_t *, void *(*)(void *), void *);
    create = dlsym(RTLD_NEXT, "pthread_create");
    if (!create)
        _exit(125);
    const char *value = getenv("START_NS");
    uint64_t origin = value ? strtoull(value, NULL, 10) : 0;
    errno = saved;
    uint64_t begin = stamp();
    int rc = create(thread, attr, entry, arg);
    saved = errno;
    uint64_t end = stamp();
    if (origin && begin >= origin && end >= begin) {
        char line[128];
        int len = snprintf(line, sizeof line, "THREAD_INTERVAL %d %d %llu %llu\n",
                           (int)getpid(), rc, (unsigned long long)(begin-origin),
                           (unsigned long long)(end-origin));
        if (len > 0 && (size_t)len < sizeof line)
            write(2, line, (size_t)len);
    }
    errno = saved;
    return rc;
}
