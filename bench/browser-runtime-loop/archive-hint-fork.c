#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>

enum { page_size = 4096, pages = 48, length = page_size * pages };

static uint8_t original(unsigned i)
{
    return (uint8_t)((i * 17u + i / 257u) & 255);
}

static int check_child(uint8_t *mapped, unsigned changed, unsigned position)
{
    pid_t child = fork();
    if (child < 0) return 0;
    if (!child) {
        for (unsigned i = 0; i < length; i++)
            if (mapped[i] != (original(i) ^ (i == position ? changed : 0))) _exit(1);
        mapped[position] ^= 93;
        _exit(mapped[position] != (original(position) ^ changed ^ 93));
    }
    int status;
    pid_t done;
    do done = waitpid(child, &status, 0); while (done < 0 && errno == EINTR);
    return done == child && WIFEXITED(status) && WEXITSTATUS(status) == 0 &&
           mapped[position] == (original(position) ^ changed);
}

int main(void)
{
    int fd = open("/payload", O_RDONLY);
    if (fd < 0) return 1;
    for (unsigned pass = 0; pass < 2; pass++) {
        uint8_t *mapped = mmap(NULL, length, PROT_READ | PROT_WRITE, MAP_PRIVATE, fd, 0);
        if (mapped == MAP_FAILED) return 2;
        unsigned position = page_size * (13 + pass) + (pass ? 0 : page_size - 1);
        mapped[position] ^= 7;
        if (!check_child(mapped, 7, position) || !check_child(mapped, 7, position)) return 3;
        mapped[position] ^= 7;
        if (!check_child(mapped, 0, position)) return 4;
        if (munmap(mapped, length)) return 5;
    }
    close(fd);
    puts("Verified modified, restored and remapped archive contents");
    return 0;
}
