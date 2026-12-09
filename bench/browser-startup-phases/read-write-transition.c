#define _GNU_SOURCE
#include <stdint.h>
#include <stdio.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

static uint64_t ns(void)
{
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t)) _exit(20);
    return (uint64_t)t.tv_sec * 1000000000 + t.tv_nsec;
}

int main(void)
{
    const size_t size = 4096;
    uint32_t *page = mmap(NULL, size, PROT_READ | PROT_WRITE,
                          MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (page == MAP_FAILED) return 1;
    unsigned (*read_value)(void) = (void *)page;
    uint64_t rw = 0, rx = 0;
    for (unsigned i = 0; i < 1000; i++) {
        uint64_t before = ns();
        if (mprotect(page, size, PROT_READ | PROT_WRITE)) return 2;
        rw += ns() - before;
        page[0] = 0x52800000u | (i << 5); /* mov w0, #i */
        page[1] = 0xd65f03c0; /* ret */
        __builtin___clear_cache((char *)page, (char *)(page + 2));
        before = ns();
        if (mprotect(page, size, PROT_READ | PROT_EXEC)) return 3;
        rx += ns() - before;
        if (read_value() != i) return 4;
    }
    if (munmap(page, size)) return 5;
    printf("PERMISSIONS 1000 %llu %llu\n",
           (unsigned long long)rw, (unsigned long long)rx);
    return 0;
}
