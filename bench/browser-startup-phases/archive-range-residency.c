/* macOS host probe. Range offsets and lengths are in native host pages. */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

static size_t resident(char *base, size_t count, size_t page, char *flags)
{
    if (mincore(base, count * page, flags) != 0) {
        perror("mincore");
        exit(1);
    }
    size_t pages = 0;
    for (size_t i = 0; i < count; ++i)
        pages += (flags[i] & MINCORE_INCORE) != 0;
    return pages;
}

int main(int argc, char **argv)
{
    if (argc != 4 || (strcmp(argv[3], "observe") && strcmp(argv[3], "touch"))) {
        fprintf(stderr, "usage: %s ARCHIVE RANGES observe|touch\n", argv[0]);
        return 2;
    }
    int touch = strcmp(argv[3], "touch") == 0;
    int fd = open(argv[1], O_RDONLY);
    struct stat st;
    if (fd < 0 || fstat(fd, &st) || st.st_size <= 0) {
        perror(argv[1]);
        return 1;
    }
    FILE *ranges = fopen(argv[2], "r");
    if (!ranges) { perror(argv[2]); return 1; }
    char *base = mmap(NULL, st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
    if (base == MAP_FAILED) { perror("mmap"); return 1; }

    size_t page = (size_t)getpagesize(), max_pages = st.st_size / page;
    size_t first, count, last = 0, total = 0, before = 0, after = 0;
    int fields;
    while ((fields = fscanf(ranges, "%zu %zu", &first, &count)) == 2) {
        if (!count || first < last || first >= max_pages || count > max_pages - first) {
            fprintf(stderr, "invalid or overlapping archive range\n");
            return 1;
        }
        char *start = base + first * page;
        char *flags = malloc(count);
        if (!flags) { perror("malloc"); return 1; }
        before += resident(start, count, page, flags);
        if (touch)
            for (size_t i = 0; i < count; ++i)
                (void)*(volatile unsigned char *)(start + i * page);
        after += resident(start, count, page, flags);
        last = first + count;
        total += count;
        free(flags);
    }
    if (fields != EOF || ferror(ranges) || !total) return 1;
    printf("%zu,%zu,%zu,%zu\n", page, total, before, after);
    munmap(base, st.st_size);
    fclose(ranges);
    close(fd);
    return 0;
}
