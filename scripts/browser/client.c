/* Guest-side browser command. The launcher installs this flag-free command
 * alongside a credential specific to this agent's allocation service. */
#include <arpa/inet.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    if (argc != 1) {
        int help = argc == 2 && (!strcmp(argv[1], "--help") || !strcmp(argv[1], "-h"));
        FILE *out = help ? stdout : stderr;
        fputs("usage: browser\nPrint the paired Chromium WebSocket endpoint.\n", out);
        if (access("/usr/bin/bs", X_OK) == 0)
            fputs("Drive the page with bs --endpoint \"$(browser)\" test.bs. See bs --help.\n", out);
        return help ? 0 : 2;
    }
    char ip[16], token[65], reply[512];
    unsigned port;
    FILE *config = fopen("/etc/kykeon/browser", "r");
    if (!config || fscanf(config, "%15s %u %64s", ip, &port, token) != 3 ||
        port == 0 || port > 65535) {
        fprintf(stderr, "browser: missing or invalid launcher configuration\n");
        return 1;
    }
    fclose(config);
    struct sockaddr_in addr = {.sin_family = AF_INET, .sin_port = htons(port)};
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    alarm(55);
    if (fd < 0 || inet_pton(AF_INET, ip, &addr.sin_addr) != 1 ||
        connect(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        perror("browser: allocation service");
        return 1;
    }
    FILE *stream = fdopen(fd, "r+");
    if (!stream || fprintf(stream, "%s\n", token) < 0 || fflush(stream) ||
        !fgets(reply, sizeof(reply), stream)) {
        fprintf(stderr, "browser: allocation service closed the connection\n");
        return 1;
    }
    fclose(stream);
    if (strncmp(reply, "ws://", 5)) {
        fprintf(stderr, "browser: %s", reply);
        return 1;
    }
    fputs(reply, stdout);
    return 0;
}
