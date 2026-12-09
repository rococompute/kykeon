#include <stdio.h>
#include <caml/domain_state.h>
#include <caml/shared_heap.h>
#include <caml/gc_ctrl.h>
static unsigned gc_phase, hooks_installed;
static uint64_t totals[2], starts[2], entries[2];
static caml_timing_hook previous[4];
static uint64_t gc_ticks(void) { uint64_t n; __asm__ volatile("mrs %0,cntvct_el0":"=r"(n));return n; }
static void minor_begin(void){ if(previous[0])previous[0](); if(gc_phase){starts[0]=gc_ticks();++entries[0];}}
static void minor_end(void){ if(gc_phase)totals[0]+=gc_ticks()-starts[0]; if(previous[1])previous[1]();}
static void major_begin(void){ if(previous[2])previous[2](); if(gc_phase){starts[1]=gc_ticks();++entries[1];}}
static void major_end(void){ if(gc_phase)totals[1]+=gc_ticks()-starts[1]; if(previous[3])previous[3]();}
static void gc_checkpoint(unsigned launch,unsigned begin) {
    static uint64_t base[4],start_tick;
    if(!hooks_installed) {
        previous[0]=atomic_exchange(&caml_minor_gc_begin_hook,minor_begin);
        previous[1]=atomic_exchange(&caml_minor_gc_end_hook,minor_end);
        previous[2]=atomic_exchange(&caml_major_slice_begin_hook,major_begin);
        previous[3]=atomic_exchange(&caml_major_slice_end_hook,major_end);
        hooks_installed=1;
    }
    uint64_t value[]={Caml_state->stat_minor_words+(Caml_state->young_end-Caml_state->young_ptr),
        Caml_state->stat_major_words+Caml_state->allocated_words,
        Caml_state->stat_promoted_words,caml_major_cycles_completed};
    if(begin){
        for(int j=0;j<4;j++)base[j]=value[j];
        totals[0]=totals[1]=entries[0]=entries[1]=0;gc_phase=launch;start_tick=gc_ticks();
    }else if(gc_phase==launch){
        uint64_t elapsed=gc_ticks()-start_tick,freq;
        __asm__ volatile("mrs %0,cntfrq_el0":"=r"(freq));
        gc_phase=0;
        printf("GCAGE %u %llu %llu",launch,(unsigned long long)elapsed,(unsigned long long)freq);
        for(int j=0;j<2;j++)printf(" %llu %llu",(unsigned long long)entries[j],(unsigned long long)totals[j]);
        for(int j=0;j<4;j++)printf(" %llu",(unsigned long long)(value[j]-base[j]));
        printf(" %llu\n",(unsigned long long)caml_heap_size(Caml_state->shared_heap));fflush(stdout);
    }
}
