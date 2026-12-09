#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/prctl.h>
#include <sys/wait.h>
#include <unistd.h>
static pid_t wait_one(pid_t pid,int *status,int flags){
    pid_t rc;do rc=waitpid(pid,status,flags);while(rc<0 && errno==EINTR);return rc;
}
int main(int argc,char **argv){
    char path[]="/tmp/handler-pids-XXXXXX";
    if(argc<2 || prctl(PR_SET_CHILD_SUBREAPER,1L,0L,0L,0L)<0)return 10;
    int fd=mkstemp(path);
    if(fd<0 || fcntl(fd,F_SETFD,FD_CLOEXEC)<0 || setenv("HANDLER_PIDS",path,1)<0)return 11;
    pid_t child=fork();if(child<0)return 12;
    if(!child){execv(argv[1],argv+1);_exit(127);}
    int status,tmp;
    if(wait_one(child,&status,0)!=child)return 13;
    if(unlink(path)<0 || lseek(fd,0,SEEK_SET)<0)return 14;
    int entries=0,adopted=0,signaled=0;pid_t pid;ssize_t bytes;
    while((bytes=read(fd,&pid,sizeof pid))==sizeof pid){
        if(pid<=1)return 15;
        entries++;
        pid_t result=wait_one(pid,&tmp,WNOHANG);
        if(result<0 && errno==ECHILD)continue;
        if(result<0)return 16;
        adopted++;
        if(result==0){
            if(kill(pid,SIGTERM)<0 && errno!=ESRCH)return 17;
            signaled++;
            if(wait_one(pid,&tmp,0)!=pid)return 18;
        }
    }
    close(fd);
    if(bytes!=0)return 19;
    pid_t remaining;
    do remaining=wait_one(-1,&tmp,WNOHANG);while(remaining>0);
    int empty=(remaining<0 && errno==ECHILD);
    printf("HANDLER_CLEAN entries=%d adopted=%d signaled=%d empty=%d\n",entries,adopted,signaled,empty);
    if(!empty)return 20;
    return WIFEXITED(status)?WEXITSTATUS(status):128+WTERMSIG(status);
}
