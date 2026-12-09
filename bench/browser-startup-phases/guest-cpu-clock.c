#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
static uint64_t stamp(clockid_t id) {
    struct timespec t;
    if (clock_gettime(id, &t)) exit(3);
    return (uint64_t)t.tv_sec*1000000000 + t.tv_nsec;
}
int main(void) {
    uint64_t state = 3;
    for (int round=0;round<4;round++) {
        for (int busy=0;busy<2;busy++) {
            uint64_t wall=stamp(CLOCK_MONOTONIC),proc=stamp(CLOCK_PROCESS_CPUTIME_ID),thread=stamp(CLOCK_THREAD_CPUTIME_ID);
            if (busy) {
                do {
                    for (unsigned i=0;i<1000;i++) state=state*6364136223846793005ULL + 1;
                } while (stamp(CLOCK_MONOTONIC)-wall<30000000);
            } else {
                struct timespec req={0,30000000};if(nanosleep(&req,NULL))return 2;
            }
            uint64_t t=stamp(CLOCK_THREAD_CPUTIME_ID)-thread,p=stamp(CLOCK_PROCESS_CPUTIME_ID)-proc,w=stamp(CLOCK_MONOTONIC)-wall;
            printf("CLOCK %d %d %llu %llu %llu\n",round,busy,(unsigned long long)w,(unsigned long long)p,(unsigned long long)t);
        }
    }
    printf("DONE %llu\n",(unsigned long long)state);
    return 0;
}
