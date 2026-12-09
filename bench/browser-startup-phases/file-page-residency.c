#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <glob.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
static unsigned long sizes[2], before[2], after[2], files[2];
static ino_t inodes[1024];
static dev_t devices[1024];
static unsigned seen;
static long page;
static unsigned long count(void *addr, size_t size, unsigned char *v,
                           size_t n) {
  if (mincore(addr, size, v)) {
    perror("mincore");
    exit(2);
  }
  unsigned long sum = 0;
  for (size_t j = 0; j < n; j++)
    sum += v[j] & 1;
  return sum;
}
static void inspect(const char *path, int group, int evict) {
  int fd = open(path, O_RDONLY);
  if (fd < 0) {
    perror(path);
    exit(2);
  }
  struct stat st;
  if (fstat(fd, &st)) {
    perror("fstat");
    exit(2);
  }
  if (!S_ISREG(st.st_mode) || !st.st_size) {
    close(fd);
    return;
  }
  for (unsigned j = 0; j < seen; j++)
    if (inodes[j] == st.st_ino && devices[j] == st.st_dev) {
      close(fd);
      return;
    }
  if (seen == 1024)
    exit(2);
  inodes[seen] = st.st_ino;
  devices[seen++] = st.st_dev;
  size_t size = st.st_size, n = (size + page - 1) / page;
  void *addr = mmap(NULL, size, PROT_READ, MAP_PRIVATE, fd, 0);
  if (addr == MAP_FAILED) {
    perror("mmap");
    exit(2);
  }
  unsigned char *v = malloc(n);
  if (!v)
    exit(2);
  before[group] += count(addr, size, v, n);
  if (evict) {
    int rc = posix_fadvise(fd, 0, 0, POSIX_FADV_DONTNEED);
    if (rc) {
      fprintf(stderr, "fadvise %s\n", strerror(rc));
      exit(2);
    }
  }
  after[group] += count(addr, size, v, n);
  sizes[group] += n;
  files[group]++;
  free(v);
  munmap(addr, size);
  close(fd);
}
int main(int argc, char **argv) {
  if (argc != 2)
    return 2;
  page = sysconf(_SC_PAGESIZE);
  const char *fixed[] = {"/opt/chromium/chrome", "/opt/chromium/icudtl.dat",
                         "/opt/chromium/v8_context_snapshot.bin",
                         "/usr/bin/Xvfb", NULL};
  for (int i = 0; fixed[i]; i++)
    inspect(fixed[i], 0, !strcmp(argv[1], "evict"));
  glob_t paths;
  if (glob("/lib/aarch64-linux-gnu/*.so*", 0, NULL, &paths))
    return 2;
  for (size_t j = 0; j < paths.gl_pathc; j++)
    inspect(paths.gl_pathv[j], 1, !strcmp(argv[1], "evict"));
  globfree(&paths);
  for (int g = 0; g < 2; g++)
    printf("FILE_PAGES %d %ld %lu %lu %lu %lu\n", g, page, files[g], sizes[g],
           before[g], after[g]);
  return 0;
}
