/* PID 1 for the disk-boot comparison. The root disk is private to this run. */
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <net/if.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static void fail(const char *op) {
    perror(op);
    reboot(RB_POWER_OFF);
    _exit(1);
}
static void configure(const char *name, const char *ip) {
    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    struct ifreq r = {0};
    snprintf(r.ifr_name, sizeof r.ifr_name, "%s", name);
    struct sockaddr_in *addr = (struct sockaddr_in *)&r.ifr_addr;
    addr->sin_family = AF_INET;
    inet_pton(AF_INET, ip, &addr->sin_addr);
    if (ioctl(fd, SIOCSIFADDR, &r)) fail(name);
    inet_pton(AF_INET, "255.255.255.0", &addr->sin_addr);
    if (ioctl(fd, SIOCSIFNETMASK, &r) || ioctl(fd, SIOCGIFFLAGS, &r)) fail(name);
    r.ifr_flags |= IFF_UP;
    if (ioctl(fd, SIOCSIFFLAGS, &r)) fail(name);
    close(fd);
}
int main(void) {
    mkdir("/dev", 0755);
    if (mount("devtmpfs","/dev","devtmpfs",0,NULL)) fail("devtmpfs");
    int console = open("/dev/console",O_RDWR);
    if(console >= 0) for(int i=0;i<3;i++) dup2(console,i);
    FILE *file = fopen("/command","r");
    char *command = NULL; size_t length = 0;
    if (!file || getline(&command,&length,file)<1) fail("command");
    fclose(file);
    mkdir("/disk",0755);
    int n=0;
    while (mount("/dev/vda","/disk","ext4",0,NULL)) {
        if (++n==200) fail("root disk");
        usleep(10000);
    }
    if (chdir("/disk") || chroot(".") || chdir("/")) fail("root");
    if (mount("devtmpfs","/dev","devtmpfs",0,NULL) || mount("proc","/proc","proc",0,NULL) ||
        mount("sysfs","/sys","sysfs",0,NULL)) fail("mount");
    mkdir("/dev/shm",01777);
    if(mount("tmpfs","/dev/shm","tmpfs",0,"mode=1777")) fail("shm");
    configure("lo","127.0.0.1"); configure("eth0","192.168.64.15");
    pid_t pid = fork();
    if (pid<0) fail("fork");
    if (!pid) {
        if (setgid(1000) || setuid(1000) || chdir("/home/agent/work")) fail("user");
        setenv("HOME","/home/agent",1); setenv("TERM","xterm-256color",1);
        setenv("PATH","/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",1);
        execl("/bin/sh","sh","-ec",command,NULL); fail("exec");
    }
    int status;
    for (;;) {
        pid_t child = wait(&status);
        if (child == pid) break;
        if (child < 0 && errno != EINTR) fail("wait");
    }
    printf("\nBENCH_AGENT_STATUS=%d\n",WIFEXITED(status)?WEXITSTATUS(status):255);
    fflush(stdout); sync(); reboot(RB_POWER_OFF); return 1;
}
