
#include <stdatomic.h>
typedef void (*browser_timing_hook)(void);
extern _Atomic(browser_timing_hook) caml_minor_gc_begin_hook, caml_minor_gc_end_hook;
extern _Atomic(browser_timing_hook) caml_major_slice_begin_hook, caml_major_slice_end_hook;
static uint64_t start_tick[2], total_ticks[2], collections[2], overlap_ticks, overlap_begin;
static unsigned depth[2];
static uint64_t gc_counter(void) {
  uint64_t t;
  __asm__ volatile("isb; mrs %0, cntvct_el0; isb" : "=r"(t) :: "memory");
  return t;
}
static void begin_gc(unsigned k) {
  uint64_t t = gc_counter();
  if (depth[k]++ == 0) {
    start_tick[k] = t;
    if (depth[1-k]) overlap_begin = t;
  }
}
static void end_gc(unsigned k) {
  uint64_t t = gc_counter();
  if (!depth[k]) abort();
  if (--depth[k] == 0) {
    total_ticks[k] += t - start_tick[k];
    collections[k]++;
    if (depth[1-k]) overlap_ticks += t - overlap_begin;
  }
}
static void minor_begin(void) { begin_gc(0); }
static void major_begin(void) { begin_gc(1); }
static void minor_end(void) { end_gc(0); }
static void major_end(void) { end_gc(1); }
value browser_gc_setup(value u) {
  (void)u;
  if (caml_minor_gc_begin_hook || caml_minor_gc_end_hook ||
      caml_major_slice_begin_hook || caml_major_slice_end_hook) abort();
  caml_minor_gc_begin_hook = minor_begin; caml_minor_gc_end_hook = minor_end;
  caml_major_slice_begin_hook = major_begin; caml_major_slice_end_hook = major_end;
  return Val_unit;
}
value browser_gc_read(value field) {
  uint64_t freq;
  __asm__ volatile("mrs %0, cntfrq_el0" : "=r"(freq));
  uint64_t v[] = {collections[0],total_ticks[0],collections[1],total_ticks[1],overlap_ticks,freq};
  return Val_long(v[Int_val(field)]);
}
