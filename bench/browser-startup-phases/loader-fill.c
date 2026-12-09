#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
typedef void *(*fill_function)(void *, int, size_t);
static uint64_t now(void) {
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t) != 0) exit(3);
    return (uint64_t)t.tv_sec * 1000000000 + t.tv_nsec;
}
int main(void) {
    unsigned char *buffer = NULL;
    if (posix_memalign((void **)&buffer, 4096, 2 * 1024 * 1024)) return 1;
    fill_function fill = (fill_function)dlsym(RTLD_DEFAULT, "memset");
    if (!fill) return 2;
    fill(buffer, 37, 2 * 1024 * 1024);
    const unsigned sizes[] = {64, 256, 4096, 65536};
    for (unsigned round = 0; round < 6; round++) {
        for (unsigned i = 0; i < 4; i++) {
            unsigned size = sizes[(round & 1) ? 3 - i : i];
            unsigned regions = (2 * 1024 * 1024) / size;
            unsigned calls = (32 * 1024 * 1024) / size;
            for (unsigned pass = 0; pass < 2; pass++) {
                unsigned val = ((round + pass) & 1) ? 171 : 0;
                uint64_t start = now();
                for (unsigned j = 0; j < calls; j++)
                    fill(buffer + (j % regions) * size, val, size);
                uint64_t elapsed = now() - start;
                for (unsigned j = 0; j < 2 * 1024 * 1024; j++)
                    if (buffer[j] != val) return 4;
                printf("FILL %u %u %u %u %llu\n", round, size, val, calls, (unsigned long long)elapsed);
            }
        }
    }
    free(buffer);
    return 0;
}
