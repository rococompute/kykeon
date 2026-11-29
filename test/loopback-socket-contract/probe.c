#include <arpa/inet.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <unistd.h>

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "%s:%d: %s (errno=%d)\n", __FILE__, __LINE__, #condition, errno); \
    exit(1); } } while (0)

static struct sockaddr_in loopback(unsigned port) {
    return (struct sockaddr_in){.sin_family = AF_INET,
        .sin_addr.s_addr = htonl(INADDR_LOOPBACK), .sin_port = htons(port)};
}

static int stream(void) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    CHECK(fd >= 0);
    int reuse = 1;
    CHECK(setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof reuse) == 0);
    return fd;
}

static unsigned address(int fd, int peer) {
    struct sockaddr_in result = {0};
    socklen_t size = sizeof result;
    CHECK((peer ? getpeername(fd, (void *)&result, &size)
                : getsockname(fd, (void *)&result, &size)) == 0);
    CHECK(size == sizeof result && result.sin_family == AF_INET);
    CHECK(result.sin_addr.s_addr == htonl(INADDR_LOOPBACK));
    CHECK(ntohs(result.sin_port) != 0);
    return ntohs(result.sin_port);
}

static unsigned bind_local(int fd) {
    struct sockaddr_in local = loopback(0);
    CHECK(bind(fd, (void *)&local, sizeof local) == 0);
    return address(fd, 0);
}

static void read_text(int fd, const char *expected) {
    for (; *expected; ++expected) {
        char value;
        CHECK(read(fd, &value, 1) == 1 && value == *expected);
    }
}

int main(void) {
    int listener = stream();
    unsigned port = bind_local(listener);
    CHECK(listen(listener, 4) == 0);
    struct sockaddr_in destination = loopback(port);

    /* An unbound client and a simultaneous explicitly bound client. */
    int first = stream();
    CHECK(connect(first, (void *)&destination, sizeof destination) == 0);
    int client = stream();
    unsigned source = bind_local(client);
    CHECK(connect(client, (void *)&destination, sizeof destination) == 0);
    CHECK(address(client, 0) == source);
    CHECK(address(client, 1) == port);
    errno = 0;
    CHECK(connect(client, (void *)&destination, sizeof destination) == -1 && errno == EISCONN);

    int accepted_first = accept(listener, NULL, NULL);
    CHECK(accepted_first >= 0);
    CHECK(address(accepted_first, 0) == port);
    CHECK(address(accepted_first, 1) == address(first, 0));
    struct sockaddr_in peer = {0};
    socklen_t size = sizeof peer;
    int accepted = accept(listener, (void *)&peer, &size);
    CHECK(accepted >= 0);
    CHECK(size == sizeof peer && ntohs(peer.sin_port) == source);
    CHECK(peer.sin_addr.s_addr == htonl(INADDR_LOOPBACK));
    CHECK(address(accepted, 0) == port && address(accepted, 1) == source);

    /* A peer's write shutdown leaves the reverse direction writable. */
    CHECK(write(client, "ping", 4) == 4);
    CHECK(shutdown(client, SHUT_WR) == 0);
    read_text(accepted, "ping");
    char byte;
    CHECK(read(accepted, &byte, 1) == 0);
    CHECK(write(accepted, "pong", 4) == 4);
    read_text(client, "pong");

    /* Duplicates share endpoint metadata and the bound-port reservation. */
    int server_copy = dup(accepted);
    CHECK(server_copy >= 0 && close(accepted) == 0);
    CHECK(address(server_copy, 0) == port && address(server_copy, 1) == source);
    int client_copy = dup(client);
    CHECK(client_copy >= 0 && close(client) == 0);
    int contender = socket(AF_INET, SOCK_STREAM, 0);
    CHECK(contender >= 0);
    struct sockaddr_in reserved = loopback(source);
    errno = 0;
    CHECK(bind(contender, (void *)&reserved, sizeof reserved) == -1 && errno == EADDRINUSE);
    CHECK(close(contender) == 0);

    CHECK(close(server_copy) == 0 && close(client_copy) == 0);
    int replacement = stream();
    CHECK(bind(replacement, (void *)&reserved, sizeof reserved) == 0);
    CHECK(address(replacement, 0) == source);
    CHECK(close(replacement) == 0);
    CHECK(close(accepted_first) == 0 && close(first) == 0 && close(listener) == 0);
    puts("Loopback socket contract passed");
    return 0;
}
