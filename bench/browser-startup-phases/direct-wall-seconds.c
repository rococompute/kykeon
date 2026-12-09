
#include <solo5.h>
#include <caml/alloc.h>
CAMLprim value browser_wall_seconds(value unused)
{
    (void)unused;
    uint64_t ns = solo5_clock_wall();
    uint64_t seconds = ns / 1000000000;
    uint64_t picoseconds = (ns % 1000000000) * 1000;
    return caml_copy_double((double)seconds + (double)picoseconds * 1e-12);
}
