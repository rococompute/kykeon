#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

#ifdef RESIDENT_LAUNCHER
int main(void) {
    write(2, "launcher: before fork\n", 22);
    pid_t child = fork();
    if (child < 0) return 2;
    if (child == 0) {
        write(2, "launcher: child before exec\n", 28);
        execl("./heap-probe", "./heap-probe", (char *)0);
        _exit(3);
    }
    int result;
    if (waitpid(child, &result, 0) != child || !WIFEXITED(result)) return 4;
    write(2, "launcher: child returned\n", 25);
    return WEXITSTATUS(result);
}
#else
static int check_heap(size_t length) {
    write(2, "heap: before malloc\n", 20);
    unsigned char *buffer = malloc(length);
    if (!buffer) return 5;
    memset(buffer, 0x5a, length);
    write(2, "heap: before fork\n", 18);
    pid_t child = fork();
    if (child < 0) return 6;
    if (child == 0) {
        write(2, "heap: child started\n", 20);
        memset(buffer, 0xa5, length);
        write(2, "heap: child before free\n", 24);
        free(buffer);
        _exit(0);
    }
    int result;
    write(2, "heap: parent waiting\n", 21);
    if (waitpid(child, &result, 0) != child || !WIFEXITED(result) || WEXITSTATUS(result)) return 7;
    for (size_t i = 0; i < length; ++i) {
        if (buffer[i] != 0x5a) {
            fprintf(stderr, "FAIL: fork child changed parent heap: size=%zu offset=%zu value=%02x\n", length, i, buffer[i]);
            /* Do not free a block whose allocator metadata may also be corrupt. */
            return 42;
        }
    }
    free(buffer);
    printf("PASS: parent heap preserved: size=%zu\n", length);
    return 0;
}
int main(void) {
    write(2, "heap: started\n", 14);
    int result = check_heap(65536);
    if (result) return result;
    return check_heap(2097152);
}
#endif
