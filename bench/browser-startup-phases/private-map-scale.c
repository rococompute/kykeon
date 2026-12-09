#define _POSIX_C_SOURCE 200809L
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

static int64_t now(void)
{
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t)) return -1;
    return (int64_t)t.tv_sec * 1000000000 + t.tv_nsec;
}

int main(void)
{
    size_t sizes[] = {4096, 65536, 1048576, 16777216, 67108864, 268435456};
    size_t count = sizeof(sizes) / sizeof(*sizes);
    int fd = open("/opt/chromium/chrome", O_RDONLY);
    struct stat st;
    if (fd < 0 || fstat(fd, &st) || st.st_size < (off_t)sizes[count-1]) return 2;
    unsigned char buffer[65536];
    for (size_t off = 0; off < sizes[count-1]; off += sizeof(buffer))
        if (pread(fd, buffer, sizeof(buffer), off) != (ssize_t)sizeof(buffer)) return 3;
    for (size_t round = 0; round < 12; ++round) {
        for (size_t j = 0; j < count; ++j) {
            size_t i = (round + (round % 2 ? count-1-j : j)) % count;
            size_t length = sizes[i];
            int64_t a = now();
            volatile unsigned char *p = mmap(NULL, length, PROT_READ | PROT_EXEC, MAP_PRIVATE, fd, 0);
            int64_t b = now();
            if (p == MAP_FAILED || p[0] != 0x7f) return 4;
            int64_t c = now();
            if (munmap((void *)p, length)) return 5;
            int64_t d = now();
            if (a < 0 || b < a || c < b || d < c) return 6;
            printf("SCALE %zu %zu %lld %lld %lld\n", round, length, (long long)(b-a),
                   (long long)(c-b), (long long)(d-c));
        }
    }
    return close(fd) ? 7 : 0;
}
