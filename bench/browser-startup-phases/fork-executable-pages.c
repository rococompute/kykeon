#define _GNU_SOURCE
#include <stdint.h>
#include <stdio.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>

enum { pages = 96, stride = 4096, rounds = 8 };

static int write_code(unsigned char *memory, unsigned generation)
{
    if (mprotect(memory, pages * stride, PROT_READ | PROT_WRITE))
        return 1;
    for (unsigned i = 0; i < pages; ++i) {
        uint32_t *code = (uint32_t *)(memory + i * stride);
        code[0] = 0x52800000u | ((generation * pages + i) << 5); /* mov w0, imm */
        code[1] = 0xd65f03c0u; /* ret */
        __builtin___clear_cache((char *)code, (char *)(code + 2));
    }
    return mprotect(memory, pages * stride, PROT_READ | PROT_EXEC) != 0;
}

static int check_code(unsigned char *memory, unsigned generation)
{
    for (unsigned i = 0; i < pages; ++i) {
        int (*entry)(void) = (int (*)(void))(memory + i * stride);
        if (entry() != (int)(generation * pages + i))
            return 1;
    }
    return 0;
}

int main(void)
{
    unsigned char *memory = mmap(NULL, pages * stride, PROT_READ | PROT_WRITE,
                                 MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (memory == MAP_FAILED)
        return 1;
    for (unsigned r = 0; r < rounds; ++r) {
        unsigned generation = 2 * r;
        if (write_code(memory, generation) || check_code(memory, generation))
            return 2;
        pid_t child = fork();
        if (child < 0)
            return 3;
        if (child == 0)
            _exit(check_code(memory, generation) || write_code(memory, generation + 1) ||
                  check_code(memory, generation + 1));
        int status;
        if (waitpid(child, &status, 0) != child || !WIFEXITED(status) ||
            WEXITSTATUS(status) || check_code(memory, generation))
            return 4;
    }
    puts("96 executable pages passed 8 parent/child generations");
    return munmap(memory, pages * stride) != 0;
}
