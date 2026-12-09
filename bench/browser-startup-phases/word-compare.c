#include <stdint.h>
#include <string.h>

int memcmp(const void *left, const void *right, size_t count)
{
    const unsigned char *a = left;
    const unsigned char *b = right;
    while (count >= sizeof(uint64_t)) {
        uint64_t x, y;
        __builtin_memcpy(&x, a, sizeof(x));
        __builtin_memcpy(&y, b, sizeof(y));
        if (x != y) break;
        a += sizeof(x);
        b += sizeof(y);
        count -= sizeof(x);
    }
    while (count) {
        int difference = (int)*a++ - (int)*b++;
        if (difference) return difference;
        --count;
    }
    return 0;
}
