/* caml_compare uses total ordering, including physical equality. */
#include <caml/mlvalues.h>
extern value __real_caml_compare(value left, value right);
value __wrap_caml_compare(value left, value right)
{
    if (left == right) return Val_int(0);
    if (Is_long(left) && Is_long(right))
        return left < right ? Val_int(-1) : Val_int(1);
    return __real_caml_compare(left, right);
}
