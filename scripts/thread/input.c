/* Both architectures consume the same authenticated, byte-oriented inbox. */
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

#define WAKE_RECEIPT "/tmp/.agora-browser-wake"
#define WAKE_ID_SIZE 32

static int write_all(int output, const char *bytes, size_t length) {
    for (size_t sent=0; sent<length;) {
        ssize_t count=write(output,bytes+sent,length-sent);
        if (count<0 && errno==EINTR) continue;
        if (count<=0) return 1;
        sent+=(size_t)count;
    }
    return 0;
}

static int poll_keys(struct sockaddr_in *addr, const char *token, int output) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    struct timeval bound = {.tv_sec = 1};
    if (fd < 0) return 1;
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &bound, sizeof bound);
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &bound, sizeof bound);
    if (connect(fd, (struct sockaddr *)addr, sizeof *addr)) {
        close(fd);
        return 1;
    }
    FILE *s = fdopen(fd, "r+");
    if (!s) { close(fd); return 1; }
    char line[512];
    int failed = 1;
    char ack[WAKE_ID_SIZE+1] = "", wake[WAKE_ID_SIZE+1] = "";
    FILE *receipt = fopen(WAKE_RECEIPT, "r");
    if (receipt) {
        if (fscanf(receipt,"%32[0123456789abcdef]",ack)!=1) ack[0]=0;
        fclose(receipt);
    }
    if (fprintf(s, "GET /input HTTP/1.0\r\nAuthorization: Bearer %s\r\nX-Agora-Browser-Ack: %s\r\n\r\n", token, ack) < 0 ||
        fflush(s) || !fgets(line,sizeof line,s) || !strstr(line," 200 ")) goto done;
    unsigned length = 0;
    while (fgets(line,sizeof line,s) && strcmp(line,"\r\n")) {
        sscanf(line,"Content-Length: %u",&length);
        sscanf(line,"X-Agora-Browser-Wake: %32[0123456789abcdef]",wake);
#ifdef KYKEON_TERMINAL
        struct winsize ws = {0};
        if (sscanf(line,"X-Terminal-Size: %hu %hu",&ws.ws_row,&ws.ws_col)==2 &&
            ws.ws_row && ws.ws_col) ioctl(STDIN_FILENO,TIOCSWINSZ,&ws);
#endif
    }
    if (wake[0]) {
        if (strlen(wake)!=WAKE_ID_SIZE || !length || length>sizeof line ||
            fread(line,1,length,s)!=length) goto done;
        if (strcmp(ack,wake)) {
            if (write_all(output,line,length)) goto done;
            receipt=fopen(WAKE_RECEIPT ".tmp","w");
            if (!receipt) goto done;
            int saved = fputs(wake,receipt)>=0;
            if (fclose(receipt) || !saved || rename(WAKE_RECEIPT ".tmp",WAKE_RECEIPT)) goto done;
        }
        failed=0;
        goto done;
    }
    size_t n;
    while ((n=fread(line,1,sizeof line,s))) {
        if (write_all(output,line,n)) goto done;
    }
    failed=ferror(s);
done:
    fclose(s);
    return failed;
}

int main(int argc, char **argv) {
    char ip[16], token[96];
    unsigned port;
    FILE *config = fopen("/etc/kykeon/thread", "r");
    if (!config || fscanf(config, "%15[0-9.]:%u %95s", ip, &port, token) != 3) return 1;
    fclose(config);
    struct sockaddr_in addr = {.sin_family=AF_INET,.sin_port=htons(port)};
    if (inet_pton(AF_INET,ip,&addr.sin_addr)!=1) return 1;
#ifdef KYKEON_TERMINAL
    if (argc<2) return 1;
    int keys=open("/dev/kykeon-keyboard",O_WRONLY|O_CLOEXEC);
    if (keys<0) { perror("keyboard"); return 1; }
    pid_t child=fork();
    if (child<0) { perror("keyboard fork"); return 1; }
    if (!child) {
        for (;;) {
            poll_keys(&addr,token,keys);
            usleep(100000);
        }
    }
    close(keys);
    execv(argv[1],argv+1);
    perror("terminal exec");
    return 1;
#else
    (void)argc; (void)argv;
    return poll_keys(&addr,token,STDOUT_FILENO);
#endif
}
