#include <stdio.h>
#include <unistd.h>
int main(int argc, char **argv, char **envp) {
  printf("hello from linux/aarch64 inside a unikernel: argc=%d argv0=%s\n", argc, argv[0]);
  for (char **e = envp; *e; e++) printf("env %s\n", *e);
  return 7;
}
