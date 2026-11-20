/* Shared Linux/ARM64 regressions exposed by Pi and Prime startup. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <signal.h>
#include <string.h>
#include <sys/syscall.h>
#include <sys/socket.h>
#include <sys/ioctl.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

static volatile sig_atomic_t signals;
static void handler(int signo) { if (signo == SIGUSR1) ++signals; }

int main(void) {
  char marker, line[256], bytes[8];
  unsigned long low, high, stack = (unsigned long)&marker;
  int found = 0;
  FILE *maps = fopen("/proc/self/maps", "r");
  if (!maps) return 1;
  while (fgets(line, sizeof line, maps)) {
    if (sscanf(line, "%lx-%lx", &low, &high) == 2 && low <= stack && stack < high)
      found = 1;
  }
  fclose(maps);
  if (!found) { puts("pi-syscalls: stack missing from maps"); return 2; }
  int null = open("/dev/null", O_RDWR);
  memset(bytes, 'x', sizeof bytes);
  if (null < 0 || pread(null, bytes, sizeof bytes, 17) != 0 || bytes[0] != 'x') return 3;
  if (pwrite(null, "abc", 3, 17) != 3 || lseek(null, 17, SEEK_SET) != 0) return 4;
  close(null);
  int zero = open("/dev/zero", O_RDWR);
  if (zero < 0 || pread(zero, bytes, sizeof bytes, 17) != sizeof bytes) return 5;
  for (unsigned i = 0; i < sizeof bytes; ++i) if (bytes[i]) return 6;
  close(zero);
  int ends[2];
  if (pipe(ends)) return 7;
  errno = 0;
  if (pread(ends[0], bytes, sizeof bytes, 0) != -1 || errno != ESPIPE) return 8;
  close(ends[0]); close(ends[1]);
  int terminal_copy = dup(STDERR_FILENO);
  if (terminal_copy < 0 || ioctl(terminal_copy, FIOCLEX) ||
      !(fcntl(terminal_copy, F_GETFD) & FD_CLOEXEC)) return 17;
  if (ioctl(terminal_copy, FIONCLEX) || (fcntl(terminal_copy, F_GETFD) & FD_CLOEXEC)) return 18;
  close(terminal_copy);
  /* CPython's socket(fileno=...) introspects a socketpair before asyncio
     can use it as its wakeup pipe. Test Linux's unnamed AF_UNIX contract. */
  if (socketpair(AF_UNIX, SOCK_STREAM, 0, ends)) return 11;
  for (int i = 0; i < 2; ++i) {
    struct sockaddr_un address;
    socklen_t length = sizeof address;
    if (getsockname(ends[i], (struct sockaddr *)&address, &length) ||
        length != sizeof(sa_family_t) || address.sun_family != AF_UNIX) return 12;
    length = sizeof address;
    if (getpeername(ends[i], (struct sockaddr *)&address, &length) ||
        length != sizeof(sa_family_t) || address.sun_family != AF_UNIX) return 13;
    int value = -1;
    length = sizeof value;
    if (getsockopt(ends[i], SOL_SOCKET, SO_TYPE, &value, &length) ||
        value != SOCK_STREAM || length != sizeof value) return 14;
    if (getsockopt(ends[i], SOL_SOCKET, SO_DOMAIN, &value, &length) || value != AF_UNIX) return 15;
    struct ucred cred;
    length = sizeof cred;
    if (getsockopt(ends[i], SOL_SOCKET, SO_PEERCRED, &cred, &length) ||
        length != sizeof cred || cred.pid != getpid() || cred.uid != getuid() || cred.gid != getgid()) return 19;
    /* A short caller buffer must not be overwritten or reported as full. */
    unsigned char short_value[8];
    memset(short_value, 0xcc, sizeof short_value);
    length = 1;
    if (getsockopt(ends[i], SOL_SOCKET, SO_TYPE, short_value, &length) ||
        length != 1 || short_value[0] != SOCK_STREAM || short_value[1] != 0xcc) return 20;
    length = sizeof value;
    errno = 0;
    if (getsockopt(ends[i], SOL_SOCKET, 0x7fffffff, &value, &length) != -1 || errno != ENOPROTOOPT) return 21;
  }
  pid_t creator = getpid(), child = fork();
  if (child < 0) return 22;
  if (!child) {
    struct ucred cred;
    socklen_t length = sizeof cred;
    _exit(getsockopt(ends[0], SOL_SOCKET, SO_PEERCRED, &cred, &length) ||
          length != sizeof cred || cred.pid != creator);
  }
  int status;
  if (waitpid(child, &status, 0) != child || !WIFEXITED(status) || WEXITSTATUS(status)) return 23;
  if (write(ends[0], "ok", 2) != 2 || read(ends[1], bytes, 2) != 2 || memcmp(bytes, "ok", 2)) return 16;
  close(ends[0]); close(ends[1]);
  /* Use the raw arm64 ABI so musl cannot add its own SA_RESTORER trampoline.
     This reproduces glibc's sigaction contract inside a tiny static guest. */
  struct { void (*handler)(int); unsigned long flags; void *restorer; unsigned long mask; }
    action = { handler, 0, NULL, 0 };
  if (syscall(SYS_rt_sigaction, SIGUSR1, &action, NULL, 8)) return 9;
  if (kill(getpid(), SIGUSR1) || signals != 1) return 10;
  puts("pi-syscalls: ok (stack maps, null/zero positional I/O, pipe ESPIPE, socketpair metadata, signal return)");
  return 0;
}
