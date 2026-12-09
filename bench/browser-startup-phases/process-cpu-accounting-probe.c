#define _GNU_SOURCE
#include <errno.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <time.h>
#include <sys/resource.h>
#include <unistd.h>

static long long clock_ns(clockid_t id) {
    struct timespec t;
    if (clock_gettime(id,&t)) return -errno;
    return (long long)t.tv_sec*1000000000+t.tv_nsec;
}
static long long usage_us(int who) {
    struct rusage r;
    if (getrusage(who,&r)) return -errno;
    return (long long)(r.ru_utime.tv_sec+r.ru_stime.tv_sec)*1000000+r.ru_utime.tv_usec+r.ru_stime.tv_usec;
}
static void sample(const char *stage) {
    char path[80],buf[1024];snprintf(path,sizeof path,"/proc/%ld/stat",(long)getpid());
    FILE *f=fopen(path,"r");
    long long user=-1,system=-1;
    int error=0;
    if(!f) error=errno;
    else {
        if(fgets(buf,sizeof(buf),f)) {
            char *p=strrchr(buf,')');
            if(!p || sscanf(p+1,"%*s %*s %*s %*s %*s %*s %*s %*s %*s %*s %*s %lld %lld",&user,&system)!=2) error=EINVAL;
        } else error=ferror(f)?errno:ENODATA;
        fclose(f);
    }
    printf("ACCOUNT %s %lld %lld %lld %lld %lld %lld %lld %d\n",stage,clock_ns(CLOCK_MONOTONIC),clock_ns(CLOCK_PROCESS_CPUTIME_ID),clock_ns(CLOCK_THREAD_CPUTIME_ID),usage_us(RUSAGE_SELF),usage_us(RUSAGE_THREAD),user,system,error);
}
int main(void) {
    volatile uint64_t work=1;
    sample("start");
    long long start=clock_ns(CLOCK_MONOTONIC);
    do {
        for(int i=0;i<1024;i++) work=work*6364136223846793005ULL+1;
    } while(clock_ns(CLOCK_MONOTONIC)-start<300000000);
    sample("busy");
    struct timespec t={0,300000000};while(nanosleep(&t,&t) && errno==EINTR) {}
    sample("idle");
    return 0;
}
