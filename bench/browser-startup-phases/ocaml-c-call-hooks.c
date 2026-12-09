#include <stdint.h>
#include <stdio.h>
struct bridge_sample { uint64_t ticks; uintptr_t target, caller, bytes; };
static struct bridge_sample bridge_samples[32768] __attribute__((used));
static unsigned bridge_count __attribute__((used));
static unsigned bridge_remaining __attribute__((used));
static unsigned bridge_seed __attribute__((used)) = 34921;
static unsigned bridge_enabled __attribute__((used));
static uint64_t bridge_anchor;
static void bridge_checkpoint(unsigned launch, unsigned start)
{
    if (start) {
        bridge_count = 0;
        bridge_remaining = 1 + (bridge_seed & 2047);
        __asm__ volatile("mrs %0,cntvct_el0" : "=r"(bridge_anchor));
        bridge_enabled = 1;
    } else {
        bridge_enabled = 0;
        printf("BRIDGE %u %lu %u\n", launch, (unsigned long)bridge_anchor, bridge_count);
        for (unsigned i=0; i<bridge_count && i<32768; i++)
            printf("BC %lu %lx %lx %lu\n",(unsigned long)(bridge_samples[i].ticks-bridge_anchor),
                   (unsigned long)bridge_samples[i].target, (unsigned long)bridge_samples[i].caller,
                   (unsigned long)bridge_samples[i].bytes);
    }
}
