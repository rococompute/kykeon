#define _GNU_SOURCE
#include <fcntl.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

static uint64_t now(void)
{
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t)) exit(1);
    return (uint64_t)t.tv_sec * 1000000000 + t.tv_nsec;
}

int main(int argc, char **argv)
{
    if (argc != 3) return 2;
    for (int file = 1; file < argc; ++file) {
        int fd = open(argv[file], O_RDONLY);
        struct stat st;
        if (fd < 0 || fstat(fd, &st) || st.st_size <= 0) return 3;
        size_t size = st.st_size;
        uint8_t *expected = malloc(size);
        if (!expected || pread(fd, expected, size, 0) != (ssize_t)size) return 4;
        unsigned sums[2] = {expected[0], 0};
        for (size_t i = 0; i < size; i += 4096) sums[1] += expected[i];
        free(expected);
        for (int round = 0; round < 24; ++round) {
            for (int j = 0; j < 4; ++j) {
                int mode = (j + round) % 4;
                int execute = mode / 2, scan = mode % 2;
                uint64_t a = now();
                volatile uint8_t *page = mmap(NULL, size, PROT_READ | (execute ? PROT_EXEC : 0),
                                              MAP_PRIVATE, fd, 0);
                if (page == MAP_FAILED) return 5;
                uint64_t b = now();
                unsigned sum = 0;
                for (size_t i = 0; i < (scan ? size : 1); i += 4096) sum += page[i];
                uint64_t c = now();
                if (sum != sums[scan] || munmap((void *)page, size)) return 6;
                uint64_t end = now();
                printf("MAPMODE %d %zu %d %d %d %u %" PRIu64 " %" PRIu64 " %" PRIu64 "\n",
                       file,size,round,execute,scan,sum,b-a,c-b,end-c);
            }
        }
        if (close(fd)) return 7;
    }
    puts("MAPMODE_DONE");
    return 0;
}
