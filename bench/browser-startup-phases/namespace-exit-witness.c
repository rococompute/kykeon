#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/capability.h>
#include <poll.h>
#include <sched.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

static int held[2],ready[2];
static int setfile(const char *path,const char *value) {
    int fd=open(path,O_WRONLY);
    if(fd<0)return -1;
    ssize_t n=write(fd,value,strlen(value));
    return close(fd) || n!=(ssize_t)strlen(value);
}
static int child(void *unused) {
    (void)unused;
    if(getpid()!=1 || setfile("/proc/self/setgroups","deny") ||
       setfile("/proc/self/gid_map","1000 1000 1") ||
       setfile("/proc/self/uid_map","1000 1000 1"))return 10;
    struct __user_cap_header_struct h={.version=_LINUX_CAPABILITY_VERSION_3};
    struct __user_cap_data_struct caps[2]={0};
    if(syscall(SYS_capset,&h,caps)||syscall(SYS_capget,&h,caps)||
       caps[0].effective||caps[1].effective||caps[0].permitted||caps[1].permitted||
       geteuid()!=1000||getegid()!=1000)return 11;
    close(held[0]);pid_t pid=fork();if(pid<0)return 12;
    if(pid==0){ close(ready[0]); if(write(ready[1],"y",1)!=1)_exit(13);sleep(5);_exit(0); }
    close(held[1]);close(ready[1]);char c;
    return read(ready[0],&c,1)!=1;
}
int main(void) {
    static _Alignas(16) char stack[65536];
    if(pipe(held)||pipe(ready))return 1;
    pid_t init=clone(child,stack+sizeof(stack),CLONE_NEWUSER|CLONE_NEWPID|SIGCHLD,NULL);
    if(init<0){perror("clone user+pid");return 2;}
    close(held[1]);close(ready[0]);close(ready[1]);int status;
    if(waitpid(init,&status,0)!=init||status){printf("namespace init status %d\n",status);return 3;}
    struct pollfd p={.fd=held[0],.events=POLLIN};int rc=poll(&p,1,1000);
    printf("namespace init exited; poll=%d revents=%d\n",rc,p.revents);
    return rc==1 && (p.revents&POLLHUP) ? 0 : 4;
}
