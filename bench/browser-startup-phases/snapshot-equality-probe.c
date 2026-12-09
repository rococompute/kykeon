#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/mman.h>
static __attribute__((noinline)) int staged(const uint64_t *a, const uint64_t *b)
{
    typedef uint64_t pair __attribute__((vector_size(16)));
    for (size_t i = 0; i < 512; i += 16) {
        pair difference = {0, 0};
        for (size_t j = 0; j < 16; j += 2) {
            pair left, right;
            __builtin_memcpy(&left, a + i + j, sizeof(left));
            __builtin_memcpy(&right, b + i + j, sizeof(right));
            difference |= left ^ right;
        }
        if (difference[0] | difference[1]) return 0;
    }
    return 1;
}

static __attribute__((noinline)) int wide(const uint64_t *a, const uint64_t *b)
{
    for (size_t i = 0; i < 512; i += 32) {
        uint64_t different = 0;
        for (size_t j = 0; j < 32; ++j)
            different |= a[i + j] ^ b[i + j];
        if (different) return 0;
    }
    return 1;
}
static __attribute__((noinline)) int prefix(const uint64_t *a, const uint64_t *b)
{
    uint64_t prefix = 0;
    for (size_t i = 0; i < 8; ++i)
        prefix |= a[i] ^ b[i];
    if (prefix) return 0;
    for (size_t i = 8; i < 488; i += 32) {
        uint64_t different = 0;
        for (size_t j = 0; j < 32; ++j)
            different |= a[i + j] ^ b[i + j];
        if (different) return 0;
    }
    uint64_t tail = 0;
    for (size_t i = 488; i < 512; ++i)
        tail |= a[i] ^ b[i];
    return tail == 0;
}

#include <time.h>
#include <inttypes.h>
static uint64_t now(void) {
    struct timespec t;
    if(clock_gettime(CLOCK_MONOTONIC,&t)) abort();
    return (uint64_t)t.tv_sec*1000000000+t.tv_nsec;
}
int main(void){
    enum {pages=1024,passes=8};
    size_t size=(size_t)pages*4096;
    uint64_t *a,*b;
    if(posix_memalign((void**)&a,4096,size)||posix_memalign((void**)&b,4096,size))return 1;
    for(size_t i=0;i<size/8;i++) a[i]=UINT64_C(0x9e3779b97f4a7c15)*(i+1);
    int (*fn[])(const uint64_t*,const uint64_t*)={staged,wide,prefix};
    const unsigned order[6][3]={{0,1,2},{1,2,0},{2,0,1},{2,1,0},{1,0,2},{0,2,1}};
    for(unsigned shape=0;shape<4;shape++){
        memcpy(b,a,size);
        unsigned equal=0;
        for(unsigned p=0;p<pages;p++){
            unsigned kind=shape==3?p%4:shape;
            if(kind==0 || kind==3){equal++;continue;}
            unsigned word=kind==1?p%8:8+(p*31)%504;
            b[512*p+word]^=UINT64_C(1)<<(p%64);
        }
        for(unsigned trial=0;trial<6;trial++) for(unsigned j=0;j<3;j++){
            unsigned which=order[trial][j], count=0;
            uint64_t start=now();
            for(unsigned pass=0;pass<passes;pass++)for(unsigned i=0;i<pages;i++){
                size_t pos=512*((i*509+pass*37)%pages);
                count+=fn[which](a+pos,b+pos);
            }
            uint64_t duration=now()-start;
            if(count!=equal*passes)return 2;
            printf("PAGE %u %u %u %u %" PRIu64 "\n",shape,trial,which,count,duration);
        }
    }
    free(a);free(b);puts("PAGE_DONE");
}
