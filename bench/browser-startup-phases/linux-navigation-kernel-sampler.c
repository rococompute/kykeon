#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/perf_event.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static void fail(const char *reason) { perror(reason); exit(1); }

static void drain(struct perf_event_mmap_page *meta, FILE *out) {
    uint64_t head = __atomic_load_n(&meta->data_head, __ATOMIC_ACQUIRE);
    uint64_t tail = meta->data_tail;
    size_t size = meta->data_size;
    if (head-tail > size) { fprintf(stderr,"perf ring overflow\n"); exit(2); }
    const char *data = (const char *)meta + meta->data_offset;
    while (tail < head) {
        size_t offset = tail % size;
        size_t n = size-offset;
        if (n > head-tail) n=head-tail;
        if (fwrite(data+offset,1,n,out) != n) fail("write");
        tail+=n;
    }
    __atomic_store_n(&meta->data_tail,tail,__ATOMIC_RELEASE);
}

int main(int argc,char **argv) {
    if (argc < 3) return 2;
    FILE *out = fopen(argv[1],"wb");
    if (!out) fail("open output");
    struct perf_event_attr a = { .size=sizeof(a), .type=PERF_TYPE_SOFTWARE,
        .config=PERF_COUNT_SW_CPU_CLOCK, .sample_period=500000,
        .sample_type=PERF_SAMPLE_IP | PERF_SAMPLE_TID | PERF_SAMPLE_TIME,
        .mmap=1, .task=1, .comm=1, .comm_exec=1, .sample_id_all=1,
        .disabled=1, .exclude_hv=1, .use_clockid=1, .clockid=CLOCK_MONOTONIC,
        .watermark=1, .wakeup_watermark=32768 };
    if (getenv("FAULT_SITES")) { a.config=PERF_COUNT_SW_PAGE_FAULTS; a.sample_period=61; a.sample_type |= PERF_SAMPLE_ADDR; } else { a.sample_type |= PERF_SAMPLE_CALLCHAIN; a.exclude_callchain_user=1; }
    int fd=syscall(SYS_perf_event_open,&a,-1,0,-1,PERF_FLAG_FD_CLOEXEC);
    if(fd<0) { a.exclude_kernel=1;fd=syscall(SYS_perf_event_open,&a,-1,0,-1,PERF_FLAG_FD_CLOEXEC); }
    if(fd<0) fail("perf_event_open");
    fprintf(stderr,"PERF exclude_kernel=%d\n", (int)a.exclude_kernel);
    size_t size=(size_t)sysconf(_SC_PAGESIZE)*1025;
    struct perf_event_mmap_page *meta=mmap(NULL,size,PROT_READ|PROT_WRITE,MAP_SHARED,fd,0);
    if(meta==MAP_FAILED) fail("mmap");
    if(ioctl(fd,PERF_EVENT_IOC_ENABLE,0)) fail("enable");
    pid_t child=fork();
    if(child<0) fail("fork");
    if(!child) { execvp(argv[2],argv+2);_exit(127); }
    int status;
    for(;;) {
        drain(meta,out);
        pid_t done=waitpid(child,&status,WNOHANG);
        if(done==child) break;
        if(done<0 && errno!=EINTR) fail("wait");
        struct pollfd p = {.fd=fd,.events=POLLIN};
        if(poll(&p,1,20)<0 && errno!=EINTR) fail("poll");
    }
    if(ioctl(fd,PERF_EVENT_IOC_DISABLE,0)) fail("disable");
    drain(meta,out);
    if(fclose(out)) fail("close output");
    return WIFEXITED(status)?WEXITSTATUS(status):1;
}
