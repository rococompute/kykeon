#define _GNU_SOURCE
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

static int query(struct pollfd *fds, int n, long ns)
{
    struct timespec timeout = {0, ns};
    return syscall(SYS_ppoll, fds, n, &timeout, NULL, 0);
}
static int64_t stamp(void)
{
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t)) return -1;
    return (int64_t)t.tv_sec * 1000000000 + t.tv_nsec;
}
int main(void)
{
    int p[2];
    if (pipe(p)) return 1;
    struct pollfd one = {p[0], POLLIN, -1};
    if (query(&one, 1, 1000000) != 0 || one.revents != 0) return 2;
    if (write(p[1], "x", 1) != 1) return 3;
    if (query(&one, 1, 100000000) != 1 || one.revents != POLLIN) return 4;
    struct pollfd special[] = {{p[0], POLLIN, -1}, {-1, POLLIN, -1},
                               {p[0], 0, -1}, {100000, POLLIN, -1}};
    if (query(special, 4, 0) != 2 || special[0].revents != POLLIN ||
        special[1].revents || special[2].revents || special[3].revents != POLLNVAL) return 5;
    if (query(NULL, 0, 0) != 0) return 6;
    struct pollfd fds[16];
    const int widths[] = {0, 1, 2, 4, 8, 16};
    for (int round = 0; round < 12; ++round) {
        for (int j = 0; j < 6; ++j) {
            int n = widths[(round + j) % 6];
            for (int i = 0; i < n; ++i) fds[i] = (struct pollfd){p[0], POLLIN, -1};
            int64_t start = stamp();
            for (int k = 0; k < 128; ++k) {
                if (query(fds, n, 0) != n) return 7;
                for (int i = 0; i < n; ++i) if (fds[i].revents != POLLIN) return 8;
            }
            int64_t end = stamp();
            if (start < 0 || end < start) return 9;
            printf("POLL %d %d %lld\n", round, n, (long long)(end-start));
        }
    }
    if (close(p[1]) || close(p[0])) return 10;
    puts("POLL_DONE");
    return 0;
}
