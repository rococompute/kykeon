#include <assert.h>
#include <sys/mman.h>
#include <stdint.h>
#include <unistd.h>
#include <string.h>
#include <stdio.h>
static __attribute__((noinline)) int original(const uint64_t *data)
{
    unsigned count = 4096 / 64, bits;
    __asm__ volatile (
        "movi v0.16b, #0\n movi v1.16b, #0\n"
        "movi v2.16b, #0\n movi v3.16b, #0\n"
        "1: ldp q4, q5, [%[data]], #32\n ldp q6, q7, [%[data]], #32\n"
        "orr v0.16b, v0.16b, v4.16b\n orr v1.16b, v1.16b, v5.16b\n"
        "orr v2.16b, v2.16b, v6.16b\n orr v3.16b, v3.16b, v7.16b\n"
        "subs %w[n], %w[n], #1\n b.ne 1b\n"
        "orr v0.16b, v0.16b, v1.16b\n orr v2.16b, v2.16b, v3.16b\n"
        "orr v0.16b, v0.16b, v2.16b\n umaxv b0, v0.16b\n umov %w[result], v0.b[0]"
        : [data]"+&r"(data), [n]"+&r"(count), [result]"=r"(bits)
        : : "v0","v1","v2","v3","v4","v5","v6","v7","cc","memory");
    return bits == 0;
}

static __attribute__((noinline)) int snapshot_is_zero(const uint64_t *data)
{
    /* Four independent accumulators cover 256 bytes per loop iteration. */
    typedef uint64_t lanes __attribute__((vector_size(16)));
    lanes a = {0, 0}, b = {0, 0}, c = {0, 0}, d = {0, 0};
    for (size_t offset = 0; offset < 512; offset += 32) {
        lanes chunk[16];
        __builtin_memcpy(chunk, data + offset, sizeof(chunk));
        a |= chunk[0] | chunk[4] | chunk[8] | chunk[12];
        b |= chunk[1] | chunk[5] | chunk[9] | chunk[13];
        c |= chunk[2] | chunk[6] | chunk[10] | chunk[14];
        d |= chunk[3] | chunk[7] | chunk[11] | chunk[15];
    }
    lanes combined = (a | b) | (c | d);
    return (combined[0] | combined[1]) == 0;
}


#include <stdlib.h>
#include <time.h>
#include <inttypes.h>
static uint64_t now(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts)) abort();
    return (uint64_t)ts.tv_sec*1000000000+ts.tv_nsec;
}
int main(void) {
    const unsigned pages=4096, passes=4;
    unsigned char *bytes=NULL;
    if(posix_memalign((void **)&bytes,4096,(size_t)pages*4096)) return 1;
    memset(bytes,0,(size_t)pages*4096);
    for(unsigned p=1;p<pages;p+=2) bytes[(size_t)p*4096+(p*73%4096)]=1;
    for(unsigned trial=0;trial<6;trial++) for(unsigned j=0;j<2;j++) {
        unsigned candidate=(j+trial)%2, count=0;
        uint64_t start=now();
        for(unsigned pass=0;pass<passes;pass++)
            for(unsigned i=0;i<pages;i++){
                unsigned p=(i*509+pass*37)%pages;
                const uint64_t *words=(const uint64_t *)(bytes+(size_t)p*4096);
                count+=candidate?snapshot_is_zero(words):original(words);
            }
        uint64_t duration=now()-start;
        if(count!=pages*passes/2) return 2;
        printf("ZERO %u %u %u %" PRIu64 "\n",trial,candidate,count,duration);
    }
    free(bytes);
    puts("ZERO_DONE");
    return 0;
}
