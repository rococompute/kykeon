#define _GNU_SOURCE
#include <pthread.h>
#include <stdlib.h>
#include <unistd.h>

__attribute__((constructor))
static void configure_thread_stacks(void)
{
    if (getenv("BENCH_STACK_4M") == NULL)
        return;

    pthread_attr_t defaults;
    if (pthread_getattr_default_np(&defaults) ||
        pthread_attr_setstacksize(&defaults, 4 * 1024 * 1024) ||
        pthread_setattr_default_np(&defaults) ||
        pthread_attr_destroy(&defaults))
        _exit(124);
}
