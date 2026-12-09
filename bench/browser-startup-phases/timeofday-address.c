#define _GNU_SOURCE
#include <stdint.h>
#include <stdio.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

static int64_t ticks(clockid_t clock)
{
    struct timespec ts;
    if (clock_gettime(clock, &ts)) return -1;
    return (int64_t)ts.tv_sec * 1000000000 + ts.tv_nsec;
}

int main(void)
{
    struct {
        uint64_t before;
        struct timeval tv;
        uint64_t after;
    } value = {0x123456789abcdef0ULL, {0, 0}, 0xfedcba9876543210ULL};
    for (int round = 0; round < 24; ++round) {
        for (int j = 0; j < 2; ++j) {
            int write_time = (round + j) % 2;
            int64_t lower = ticks(CLOCK_REALTIME);
            int64_t start = ticks(CLOCK_MONOTONIC);
            int64_t earliest = INT64_MAX, latest = 0;
            for (int i = 0; i < 1024; ++i) {
                value.tv = (struct timeval){-1, -1};
                if (syscall(SYS_gettimeofday, write_time ? &value.tv : NULL, NULL)) return 1;
                if (write_time) {
                    if (value.tv.tv_sec < 0 || value.tv.tv_usec < 0 || value.tv.tv_usec >= 1000000) return 2;
                    int64_t ns = (int64_t)value.tv.tv_sec * 1000000000 + value.tv.tv_usec * 1000;
                    if (ns < earliest) earliest = ns;
                    if (ns > latest) latest = ns;
                } else if (value.tv.tv_sec != -1 || value.tv.tv_usec != -1) return 3;
                if (value.before != 0x123456789abcdef0ULL || value.after != 0xfedcba9876543210ULL) return 4;
            }
            int64_t end = ticks(CLOCK_MONOTONIC), upper = ticks(CLOCK_REALTIME);
            if (lower < 0 || upper < 0 || start < 0 || end < start) return 5;
            if (write_time && (earliest < lower-1000000 || latest > upper+1000000)) return 6;
            printf("TIMEOFDAY %d %d %lld\n", round, write_time, (long long)(end-start));
        }
    }
    puts("TIMEOFDAY_DONE");
    return 0;
}
