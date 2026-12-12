/* Connect the child Pi's stdio to this VM's authenticated host inbox.
 * Keep diagnostics on the guest console. Nothing listens inside the VM. */
#include <arpa/inet.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

int main(int argc, char **argv) {
    char ip[16], token[96], response[2048];
    unsigned port;
    FILE *config = fopen("/etc/kykeon/thread", "r");
    if (argc < 2 || !config ||
        fscanf(config, "%15[0-9.]:%u %95s", ip, &port, token) != 3 ||
        port == 0 || port > 65535) return 1;
    fclose(config);
    struct sockaddr_in addr = {.sin_family = AF_INET, .sin_port = htons(port)};
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0 || inet_pton(AF_INET, ip, &addr.sin_addr) != 1 ||
        connect(fd, (struct sockaddr *)&addr, sizeof addr) < 0 ||
        dprintf(fd, "POST /gizmo-rpc HTTP/1.0\r\nAuthorization: Bearer %s\r\nContent-Length: 0\r\n\r\n", token) < 0)
        return 1;
    /* Do not buffer past the headers: the next bytes belong to Pi. */
    size_t n = 0;
    while (n < sizeof(response) - 1) {
        if (read(fd, response + n, 1) != 1) return 1;
        n++;
        if (n >= 4 && !memcmp(response + n - 4, "\r\n\r\n", 4)) break;
    }
    response[n] = 0;
    if (n == sizeof(response) - 1 || strncmp(response, "HTTP/1.0 200 ", 13)) {
        fputs("Gizmo RPC connection refused\n", stderr);
        return 1;
    }
    if (dup2(fd, STDIN_FILENO) < 0 || dup2(fd, STDOUT_FILENO) < 0) return 1;
    if (fd > STDERR_FILENO) close(fd);
    execv(argv[1], argv + 1);
    perror("exec Pi");
    return 1;
}
