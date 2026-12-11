#include <stddef.h>

/* Compiler-generated calls for aggregate assignment in the freestanding guest. */
void *memcpy(void *dest, const void *src, size_t len)
{
    volatile unsigned char *out=dest;
    const unsigned char *in=src;
    for (size_t i=0; i<len; ++i) out[i]=in[i];
    return dest;
}

void *memset(void *dest, int value, size_t len)
{
    volatile unsigned char *out=dest;
    for (size_t i=0; i<len; ++i) out[i]=(unsigned char)value;
    return dest;
}
