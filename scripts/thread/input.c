/* Called by the opt-in Kykeon TTY driver. stdout contains raw input bytes.
   One second is longer than the host's empty poll. The option is best-effort:
   a guest that rejects it must still be able to read operator input. */
#include <arpa/inet.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>
int main(void) {
    char ip[16], token[96], line[512];
    unsigned port;
    FILE *config = fopen("/etc/kykeon/thread", "r");
    if (!config || fscanf(config, "%15[0-9.]:%u %95s", ip, &port, token) != 3) return 1;
    fclose(config);
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    struct timeval bound = {.tv_sec = 1};
    struct sockaddr_in addr = {.sin_family = AF_INET, .sin_port = htons(port)};
    if (fd < 0) return 1;
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &bound, sizeof bound);
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &bound, sizeof bound);
    if (inet_pton(AF_INET, ip, &addr.sin_addr) != 1 ||
        connect(fd, (struct sockaddr *)&addr, sizeof addr)) return 1;
    FILE *s = fdopen(fd, "r+");
    if (!s || fprintf(s, "GET /input HTTP/1.0\r\nAuthorization: Bearer %s\r\n\r\n", token) < 0 ||
        fflush(s) || !fgets(line,sizeof line,s) || !strstr(line," 200 ")) return 1;
    while (fgets(line,sizeof line,s) && strcmp(line,"\r\n")) {}
    size_t n;
    while ((n=fread(line,1,sizeof line,s))) fwrite(line,1,n,stdout);
    return ferror(s) || ferror(stdout);
}
