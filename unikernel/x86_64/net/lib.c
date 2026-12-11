#include "string.h"
#include "stdlib.h"
#include <stdint.h>
void *memmove(void *dst,const void *src,size_t size)
{
    if ((uintptr_t)dst <= (uintptr_t)src || (uintptr_t)dst-(uintptr_t)src>=size)
        return memcpy(dst,src,size);
    volatile unsigned char *d=dst;
    const unsigned char *s=src;
    while(size) { --size; d[size]=s[size]; }
    return dst;
}
int memcmp(const void *left,const void *right,size_t size)
{
    const uint8_t *a=left,*b=right;
    for (size_t i=0;i<size;++i) if(a[i]!=b[i]) return a[i]-b[i];
    return 0;
}
size_t strlen(const char *s) { size_t n=0; while(s[n]) ++n; return n; }
int strncmp(const char *a,const char *b,size_t n)
{
    while(n && *a && *a==*b) { ++a; ++b; --n; }
    return n ? (unsigned char)*a-(unsigned char)*b : 0;
}
char *strncpy(char *dst,const char *src,size_t n)
{
    size_t i=0;
    for (;i<n && src[i];++i) dst[i]=src[i];
    for (;i<n;++i) dst[i]=0;
    return dst;
}
int atoi(const char *s)
{
    int n=0;
    while (*s>='0' && *s<='9') n=n*10+(*s++-'0');
    return n;
}
int strcmp(const char *a,const char *b)
{
    while (*a && *a==*b) { ++a; ++b; }
    return (unsigned char)*a-(unsigned char)*b;
}
