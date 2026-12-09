#define _XOPEN_SOURCE 700
#include <ftw.h>
#include <limits.h>
#include <errno.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/wait.h>
#include <time.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>

static int remove_entry(const char *path, const struct stat *st, int type, struct FTW *visit)
{
    (void)st;
    (void)type;
    (void)visit;
    return remove(path);
}

static int stamp(uint64_t *result)
{
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t) < 0) return -1;
    *result = (uint64_t)t.tv_sec * 1000000000 + t.tv_nsec;
    return 0;
}

/* Called by the launch driver while its direct Chromium child is running. */
#include <dirent.h>
static void sample_files(pid_t pid, const char *role, int iteration, unsigned sample)
{
    char path[64], line[1024], name[768];
    snprintf(path, sizeof(path), "/proc/%d/smaps", (int)pid);
    FILE *input = fopen(path, "r");
    if (!input) {
        printf("SKIP %d %u %d %s %d\n", iteration, sample, (int)pid, role, errno);
        return;
    }
    unsigned long size[5] = {0}, rss[5] = {0}, referenced[5] = {0}, kb;
    int group = -1;
    while (fgets(line, sizeof(line), input)) {
        unsigned long lo, hi;
        if (sscanf(line, "%lx-%lx ", &lo, &hi) == 2) {
            group = -1;
            if (sscanf(line, "%*s %*s %*s %*s %*s %767s", name) != 1 || name[0] != '/') continue;
            const char *base = strrchr(name, '/') + 1;
            if (!strcmp(base, "resources.pak")) group = 0;
            else if (!strcmp(base, "icudtl.dat")) group = 1;
            else if (!strcmp(base, "libvk_swiftshader.so")) group = 2;
            else if (!strcmp(base, "chrome")) group = 3;
            else if (strstr(base, ".so")) group = 4;
        } else if (group >= 0) {
            if (sscanf(line, "Size: %lu kB", &kb) == 1) size[group] += kb;
            else if (sscanf(line, "Rss: %lu kB", &kb) == 1) rss[group] += kb;
            else if (sscanf(line, "Referenced: %lu kB", &kb) == 1) referenced[group] += kb;
        }
    }
    fclose(input);
    for (int i = 0; i < 5; i++)
        if (size[i]) printf("SMAPS %d %u %d %s %d %lu %lu %lu\n",
                            iteration, sample, (int)pid, role, i, size[i], rss[i], referenced[i]);
}

static void sample_chromium(int iteration, unsigned sample, pid_t main_pid)
{
    DIR *dir = opendir("/proc");
    if (!dir) return;
    struct dirent *entry;
    while ((entry = readdir(dir))) {
        char *end;
        long id = strtol(entry->d_name, &end, 10);
        if (*end || id <= 0 || id > INT_MAX) continue;
        char path[64], args[8192];
        snprintf(path, sizeof(path), "/proc/%ld/cmdline", id);
        FILE *input = fopen(path, "rb");
        if (!input) continue;
        size_t n = fread(args, 1, sizeof(args)-1, input);
        fclose(input);
        args[n] = 0;
        if (!n) continue;
        snprintf(path, sizeof(path), "/proc/%ld/exe", id);
        char exe[PATH_MAX];
        ssize_t length = readlink(path, exe, sizeof(exe)-1);
        if (length < 0) length = 0;
        exe[length] = 0;
        for (size_t i = 0; i < n; i++) if (!args[i]) args[i] = ' ';
        char *flag = strstr(args, " --type=");
        if (strcmp(exe, "/opt/chromium/chrome") &&
            strncmp(args, "/opt/chromium/chrome ", 21) &&
            !(flag && !strncmp(args, "/proc/self/exe ", 15))) continue;
        char *role = id == main_pid ? "browser" : "unknown";
        if (flag) {
            role = flag+8;
            role[strcspn(role, " ")] = 0;
        }
        sample_files((pid_t)id, role, iteration, sample);
    }
    closedir(dir);
}

static int measure(const char *mode, int iteration)
{
    char output_path[64], profile[64];
    snprintf(output_path, sizeof(output_path), "/tmp/browser-output-%d", iteration);
    int reap_children = !strcmp(mode, "dom-reap-children");
    int no_shader_cache = reap_children || !strcmp(mode, "dom-no-shader-cache");
    int cleanup = !strcmp(mode, "dom-cleanup");
    char directory[] = "/tmp/profile-XXXXXX";
    if (cleanup) {
        if (!mkdtemp(directory)) return 132;
        snprintf(profile, sizeof(profile), "--user-data-dir=%s", directory);
    } else {
        snprintf(profile, sizeof(profile), "--user-data-dir=/tmp/profile-%d", iteration);
    }
    char *dom[] = {"/opt/chromium/chrome", "--headless",
        "--disable-features=WebUIOmniboxPopup,WebUIOmniboxAimPopup",
        profile, "--dump-dom", "file:///fixtures/calc.html",
        no_shader_cache ? "--disable-gpu-shader-disk-cache" : NULL, NULL};
    char *version[] = {"/opt/chromium/chrome", "--version", NULL};
    int render = cleanup || no_shader_cache || !strcmp(mode, "dom");
    int list = strcmp(mode, "libraries") == 0;
    int output = open(output_path, O_RDWR|O_CREAT|O_EXCL, 0600);
    if (output < 0) return 127;
    int fd[2];
    if (pipe(fd) < 0) return 121;
    pid_t pid = fork();
    if (pid < 0) return 122;
    if (pid == 0) {
        close(fd[0]);
        if (dup2(output, 1) < 0) _exit(128);
        close(output);
        if (list && setenv("LD_TRACE_LOADED_OBJECTS", "1", 1) < 0) _exit(129);
        uint64_t start;
        if (stamp(&start) < 0 || write(fd[1], &start, sizeof(start)) != sizeof(start)) _exit(123);
        close(fd[1]);
        execv(version[0], render ? dom : version);
        _exit(124);
    }
    close(fd[1]);
    int status;
    pid_t done;
    unsigned sample = 0;
    do {
        done = waitpid(pid, &status, WNOHANG);
        if (!done) {
            sample_chromium(iteration, ++sample, pid);
            struct timespec gap = {.tv_nsec = 4000000};
            nanosleep(&gap, NULL);
        }
    } while (!done || (done < 0 && errno == EINTR));
    uint64_t start, end;
    if (done != pid || stamp(&end) < 0 || read(fd[0], &start, sizeof(start)) != sizeof(start) || end < start)
        return 125;
    close(fd[0]);
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) return 126;
    if (reap_children) {
        unsigned int count = 0;
        for (;;) {
            pid_t child = waitpid(-1, &status, WNOHANG);
            if (child > 0) {
                ++count;
                continue;
            }
            if (child < 0 && errno == EINTR) continue;
            if (child < 0 && errno != ECHILD) return 134;
            break;
        }
        if (stamp(&end) < 0 || end < start) return 125;
        printf("REAPED %d %u\n", iteration, count);
    }
    char text[16384];
    ssize_t n=pread(output,text,sizeof(text)-1,0);
    if (n<1 || n==sizeof(text)-1) return 130;
    close(output);
    text[n]=0;
    if (!strstr(text,list ? "libglib-2.0.so.0 =>" : render ? "<output>42</output>" : "Chromium 156.0.8078.79") || strstr(text,"not found")) return 131;

    if (cleanup && (nftw(directory, remove_entry, 16, FTW_DEPTH | FTW_PHYS) || unlink(output_path))) {
        perror("clean guest profile");
        return 133;
    }
    printf("RUN %d %" PRIu64 "\n", iteration, end-start);
    fflush(stdout);
    return 0;
}

static void checkpoint(int n) {
    printf("REST %d\n", n); fflush(stdout);
    struct timespec delay = {.tv_nsec=250000000};
    while(nanosleep(&delay,&delay)<0 && errno==EINTR) {}
    printf("RESUME %d\n", n); fflush(stdout);
}
int main(int argc, char **argv)
{
    if (argc != 2 && argc != 3) return 120;
    long launches = 64;
    if (argc == 3) {
        char *end;
        launches = strtol(argv[2], &end, 10);
        if (*end || launches < 1 || launches >= INT_MAX) return 120;
    }
    checkpoint(0);
    for (int i = 1; i <= launches; ++i) {
        int status = measure(argv[1], i);
        if (status) return status;
        if ((i & (i-1)) == 0 || i==48) checkpoint(i);
    }
    return 0;
}
