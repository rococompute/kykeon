#define _GNU_SOURCE
#include <stdlib.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/mman.h>
#include <unistd.h>

#define CHECK(expr) do { if (!(expr)) { fprintf(stderr, "check failed on line %d: %s (errno %d)\n", __LINE__, #expr, errno); exit(1); } } while (0)

static char buffer[8192] __attribute__((aligned(4096)));
static int calls;
static int descriptors;

static ssize_t receive(int fd, char *dst, size_t n, int flags) {
    struct iovec vec = {dst, n};
    union { struct cmsghdr align; char bytes[CMSG_SPACE(sizeof(int))]; } control;
    struct msghdr hdr = {.msg_iov = &vec, .msg_iovlen = 1,
        .msg_control = control.bytes, .msg_controllen = sizeof(control.bytes)};
    ssize_t bytes = recvmsg(fd, &hdr, flags | MSG_CMSG_CLOEXEC);
    CHECK(bytes >= 0 && !(hdr.msg_flags & MSG_CTRUNC));
    for (struct cmsghdr *c = CMSG_FIRSTHDR(&hdr); c; c = CMSG_NXTHDR(&hdr, c)) {
        CHECK(c->cmsg_level == SOL_SOCKET && c->cmsg_type == SCM_RIGHTS);
        int copy;
        memcpy(&copy, CMSG_DATA(c), sizeof(copy));
        int fd_flags = fcntl(copy, F_GETFD);
        CHECK(fd_flags >= 0 && (fd_flags & FD_CLOEXEC));
        close(copy);
        descriptors++;
    }
    calls++;
    return bytes;
}

static void send_fd(int fd, int file) {
    struct iovec v = {(void *)"X", 1};
    union { struct cmsghdr align; char bytes[CMSG_SPACE(sizeof(int))]; } c = {0};
    struct msghdr h = {.msg_iov = &v, .msg_iovlen = 1, .msg_control = c.bytes, .msg_controllen = sizeof(c.bytes)};
    struct cmsghdr *p = CMSG_FIRSTHDR(&h);
    p->cmsg_level = SOL_SOCKET; p->cmsg_type = SCM_RIGHTS; p->cmsg_len = CMSG_LEN(sizeof(file));
    memcpy(CMSG_DATA(p), &file, sizeof(file));
    CHECK(sendmsg(fd, &h, 0) == 1);
}

int main(void) {
    int sv[2];
    CHECK(socketpair(AF_UNIX, SOCK_STREAM, 0, sv) == 0);
    for (int i = 0; i < 64; ++i) CHECK(write(sv[0], "abc", 3) == 3);
    CHECK(receive(sv[1], buffer, 2, MSG_PEEK) == 2 && !memcmp(buffer, "ab", 2));
    calls = 0;
    for (size_t pos = 0; pos < 192;) {
        ssize_t n = receive(sv[1], buffer + pos, 17 < 192-pos ? 17 : 192-pos, 0);
        CHECK(n > 0); pos += n;
    }
    int data_calls = calls;
    for (int i = 0; i < 192; ++i) CHECK(buffer[i] == "abc"[i%3]);
    CHECK(write(sv[0], "left", 4) == 4);
    int file = memfd_create("batch-probe", 0); CHECK(file >= 0);
    send_fd(sv[0], file); close(file);
    CHECK(write(sv[0], "right", 5) == 5);
    for (size_t pos=0; pos<10;) {
        ssize_t n = receive(sv[1], buffer + 4094 + pos, 10-pos, 0);
        CHECK(n > 0); pos += n;
    }
    CHECK(!memcmp(buffer+4094, "leftXright", 10) && descriptors == 1);
    /* The first plain write fits on the page; descriptor delivery forms the next boundary. */
    CHECK(write(sv[0], "abc", 3) == 3);
    file = memfd_create("second", 0); CHECK(file >= 0);
    send_fd(sv[0], file); close(file);
    CHECK(write(sv[0], "def", 3) == 3);
    for (size_t pos = 0; pos < 7;) {
        ssize_t n = receive(sv[1], buffer + pos, 7-pos, MSG_DONTWAIT);
        CHECK(n > 0); pos += n;
    }
    CHECK(!memcmp(buffer, "abcXdef", 7) && descriptors == 2);
    struct iovec vec = {buffer, 32};
    struct msghdr empty = {.msg_iov = &vec, .msg_iovlen = 1};
    CHECK(recvmsg(sv[1], &empty, MSG_DONTWAIT) == -1 && errno == EAGAIN);
    int yes = 1;
    CHECK(setsockopt(sv[1], SOL_SOCKET, SO_PASSCRED, &yes, sizeof(yes)) == 0);
    CHECK(write(sv[0], "ab", 2) == 2 && write(sv[0], "cd", 2) == 2);
    for (size_t pos = 0; pos < 4;) {
        union { struct cmsghdr align; char bytes[CMSG_SPACE(sizeof(struct ucred))]; } c = {0};
        struct iovec data = {buffer + pos, 4 - pos};
        struct msghdr h = {.msg_iov = &data, .msg_iovlen = 1, .msg_control = c.bytes, .msg_controllen = sizeof(c.bytes)};
        ssize_t n = recvmsg(sv[1], &h, 0);
        struct cmsghdr *cred = CMSG_FIRSTHDR(&h);
        CHECK(n > 0 && cred && cred->cmsg_type == SCM_CREDENTIALS);
        struct ucred sender;
        memcpy(&sender, CMSG_DATA(cred), sizeof(sender)); CHECK(sender.pid == getpid());
        pos += n;
    }
    CHECK(!memcmp(buffer, "abcd", 4));
    int no = 0;
    CHECK(setsockopt(sv[1], SOL_SOCKET, SO_PASSCRED, &no, sizeof(no)) == 0);
    close(sv[0]); CHECK(receive(sv[1], buffer, 8, 0) == 0); close(sv[1]);
    CHECK(socketpair(AF_UNIX, SOCK_SEQPACKET, 0, sv) == 0);
    CHECK(write(sv[0], "one", 3)==3 && write(sv[0], "two", 3)==3);
    CHECK(receive(sv[1],buffer,32,0)==3 && !memcmp(buffer,"one",3));
    CHECK(receive(sv[1],buffer,32,0)==3 && !memcmp(buffer,"two",3));
    close(sv[0]);close(sv[1]);
    printf("PASS stream and record semantics, payload receives %d\n", data_calls);
    return 0;
}
