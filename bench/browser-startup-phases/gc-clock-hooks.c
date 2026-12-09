#include <stdio.h>
#include <caml/gc_ctrl.h>
struct gc_interval { uint64_t begin, end; };
static struct gc_interval gc_spans[2][1024];
static unsigned gc_count[2], gc_active, gc_installed;
static uint64_t gc_anchor, gc_begin[2];
static caml_timing_hook gc_previous[4];
static uint64_t gc_ticks(void) {
    uint64_t ticks;
    __asm__ volatile("mrs %0,cntvct_el0" : "=r"(ticks));
    return ticks;
}
static void span_begin(unsigned type) {
    if (gc_previous[2*type]) gc_previous[2*type]();
    if (gc_active) gc_begin[type] = gc_ticks();
}
static void span_end(unsigned type) {
    if (gc_active) {
        unsigned n = gc_count[type]++;
        if (n < 1024) gc_spans[type][n] = (struct gc_interval){gc_begin[type],gc_ticks()};
    }
    if (gc_previous[2*type+1]) gc_previous[2*type+1]();
}
static void minor_begin(void) {span_begin(0);}
static void minor_end(void) {span_end(0);}
static void major_begin(void) {span_begin(1);}
static void major_end(void) {span_end(1);}
static void gc_checkpoint(unsigned launch,unsigned start) {
    if (!gc_installed) {
        gc_previous[0] = atomic_exchange(&caml_minor_gc_begin_hook,minor_begin);
        gc_previous[1] = atomic_exchange(&caml_minor_gc_end_hook,minor_end);
        gc_previous[2] = atomic_exchange(&caml_major_slice_begin_hook,major_begin);
        gc_previous[3] = atomic_exchange(&caml_major_slice_end_hook,major_end);
        gc_installed = 1;
    }
    if (start) {
        gc_count[0] = gc_count[1] = 0;
        gc_anchor = gc_ticks();
        gc_active = launch;
    } else if (gc_active == launch) {
        gc_active = 0;
        uint64_t hz;
        __asm__ volatile("mrs %0,cntfrq_el0" : "=r"(hz));
        printf("GCCLOCK %u %llu %llu\n",launch,(unsigned long long)gc_anchor,(unsigned long long)hz);
        for (unsigned type=0;type<2;type++) {
            printf("GCTOTAL %u %u %u\n",launch,type,gc_count[type]);
            for (unsigned i=0;i<gc_count[type] && i<1024;i++) {
                struct gc_interval v=gc_spans[type][i];
                if (!(i%12)) printf("GCSPAN %u %u",launch,type);
                printf(" %llu+%llu",(unsigned long long)(v.begin-gc_anchor),(unsigned long long)(v.end-v.begin));
                if (i%12==11 || i+1==gc_count[type]) putchar('\n');
            }
        }
        fflush(stdout);
    }
}
