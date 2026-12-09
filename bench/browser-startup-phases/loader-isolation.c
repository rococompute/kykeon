#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static int64_t monotonic_ns(void)
{
    struct timespec now;
    if (clock_gettime(CLOCK_MONOTONIC, &now)) exit(2);
    return (int64_t)now.tv_sec * 1000000000 + now.tv_nsec;
}

static int measure(int listing, int round, int direct_loader)
{
    static const char binary[] = "/opt/chromium/chrome";
    int fd = open("/tmp/loader-isolation.out", O_RDWR | O_CREAT | O_TRUNC, 0600);
    if (fd < 0) return 3;
    int64_t start = monotonic_ns();
    pid_t pid = fork();
    if (pid < 0) return 4;
    if (!pid) {
        if (dup2(fd, STDOUT_FILENO) < 0 || close(fd)) _exit(5);
        if (listing && !direct_loader && setenv("LD_TRACE_LOADED_OBJECTS", "1", 1)) _exit(6);
        if (direct_loader) {
            const char *loader = "/lib/ld-linux-aarch64.so.1";
            if (listing) execl(loader, loader, "--list", binary, (char *)NULL);
            else execl(loader, loader, binary, "--version", (char *)NULL);
        } else {
            execl(binary, binary, "--version", (char *)NULL);
        }
        _exit(7);
    }
    int status;
    pid_t child;
    do child = waitpid(pid, &status, 0); while (child < 0 && errno == EINTR);
    int64_t elapsed = monotonic_ns() - start;
    if (child != pid || !WIFEXITED(status) || WEXITSTATUS(status)) return 8;
    char buf[32768];
    ssize_t size = pread(fd, buf, sizeof(buf)-1, 0);
    if (size < 1 || size == sizeof(buf)-1 || close(fd)) return 9;
    buf[size] = 0;
    int resolved = 0;
    for (char *p = buf; (p = strstr(p, " => /")); p += 5) ++resolved;
    if (listing) {
        if (!strstr(buf, "libglib-2.0.so.0 => /") || resolved < 70 || strstr(buf, "not found")) return 10;
    } else if (!strstr(buf, "Chromium 156.0.8078.79")) return 11;
    printf("LOADER %d %d %lld %d\n", round, listing, (long long)elapsed, resolved);
    return fflush(stdout) ? 12 : 0;
}

int main(int argc, char **argv)
{
    int direct_loader = argc == 2 && !strcmp(argv[1], "--loader");
    if (argc > 1 && !direct_loader) return 1;
    for (int round = 0; round < 24; ++round) {
        for (int step = 0; step < 2; ++step) {
            int error = measure((round + step) % 2, round, direct_loader);
            if (error) return error;
        }
    }
    return 0;
}
