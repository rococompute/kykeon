#define _XOPEN_SOURCE 700
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <sys/stat.h>
static unsigned char bytes[131072];
static int check_size(int fd, int len) {
    struct stat st;
    return fstat(fd, &st) == 0 && st.st_size == len;
}
static int run(int fd, int reader, int initial) {
    memset(bytes, 0x7b, initial);
    if (pwrite(fd, bytes, initial, 0) != initial || ftruncate(fd, initial/2)) return 1;
    if (!check_size(reader, initial/2) || pread(reader, bytes, 1, initial/2-1) != 1 || bytes[0] != 0x7b) return 2;
    if (lseek(fd, initial, SEEK_SET) != initial || ftruncate(fd, 0) || ftruncate(fd, 0)) return 3;
    if (!check_size(reader, 0) || pread(reader, bytes, 1, 0) != 0 || lseek(fd, 0, SEEK_CUR) != initial) return 4;
    if (write(fd,"Z",1)!=1 || pread(reader,bytes,initial+1,0)!=initial+1 || bytes[initial]!='Z') return 5;
    for (int i=0;i<initial;i++) if (bytes[i]) return 6;
    return ftruncate(fd,0) != 0;
}
int main(void) {
    int fd=open("/tmp/truncate-test",O_CREAT|O_RDWR|O_EXCL,0600);
    int rd=open("/tmp/truncate-test",O_RDONLY);
    if(fd<0 || rd<0) return 7;
    int sizes[]={4095,4096,4097,8192,32768,65536};
    for (unsigned i=0;i<sizeof sizes/sizeof sizes[0];i++) {
        int rc=run(fd,rd,sizes[i]);
        if(rc) {printf("FAIL size=%d step=%d\n",sizes[i],rc);return rc;}
    }
    puts("TRUNCATE PASS");return 0;
}
