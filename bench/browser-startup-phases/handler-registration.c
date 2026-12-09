#define _GNU_SOURCE
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
__attribute__((constructor)) static void register_handler(void) {
    char name[128];
    ssize_t n=readlink("/proc/self/exe",name,sizeof(name)-1);
    if(n<0)return;
    name[n]=0;
    if(strcmp(name,"/opt/chromium/chrome_crashpad_handler"))return;
    const char *file=getenv("HANDLER_PIDS");
    if(!file)return;
    int fd=open(file,O_WRONLY|O_APPEND|O_CLOEXEC|O_NOFOLLOW);
    if(fd>=0){pid_t pid=getpid();(void)write(fd,&pid,sizeof pid);close(fd);}
}
