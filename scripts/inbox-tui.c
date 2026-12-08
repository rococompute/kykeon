// Keep the VM and its terminal, but give each Pantheon request a new model
// conversation. Only the supervisor waits for work. A completed or expired
// inbox request ends its CLI even when that CLI stays at an interactive prompt.
#include <dirent.h>
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>

static int valid_id(const char *s) {
    size_t digits = strspn(s, "0123456789");
    return digits && s[digits] == '-' && s[digits + 1] &&
        s[digits + 1 + strspn(s + digits + 1, "0123456789abcdef")] == 0;
}

// Return 1 for a request, 0 on an empty wait and 2 on market completion.
static int next(char *id, char *kind) {
    FILE *pipe = popen("pantheon-inbox wait 30", "r");
    if (!pipe) return -1;
    char line[1024];
    int result = 0;
    while (fgets(line, sizeof(line), pipe)) {
        if (result) continue; // Drain the full prompt without interpreting it.
        if (sscanf(line, "request %95[^: ]: %15[^,],", id, kind) == 2 &&
            valid_id(id) && (!strcmp(kind, "answer") || !strcmp(kind, "patch")))
            result = 1;
        else if (!strncmp(line, "the market finished:", 20)) result = 2;
    }
    return pclose(pipe) == 0 ? result : -1;
}

static int still_open(const char *id) {
    FILE *pipe = popen("pantheon-inbox list", "r");
    if (!pipe) return -1;
    char line[256];
    int open = 0;
    while (fgets(line, sizeof(line), pipe))
        if (!strncmp(line, id, strlen(id)) && line[strlen(id)] == ' ') open = 1;
    return pclose(pipe) == 0 ? open : -1;
}

// Each Codex invocation is a new conversation. Its SQLite connections and WAL
// files must not carry over when a previous interactive process is stopped.
static void remove_databases(const char *path) {
    DIR *dir = opendir(path);
    if (!dir) return;
    struct dirent *entry;
    while ((entry = readdir(dir))) {
        if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, "..")) continue;
        if (unlinkat(dirfd(dir), entry->d_name, 0) < 0) perror("remove session database");
    }
    closedir(dir);
    if (rmdir(path) < 0) perror("remove database directory");
}

int main(int argc, char **argv) {
    if (argc < 2) return 2;
    char **command = calloc((size_t)argc + 1, sizeof(*command));
    if (!command) return 1;
    memcpy(command, argv + 1, (argc - 1) * sizeof(*command));
    char prompt[768], id[96], kind[16];
    command[argc - 1] = prompt;
    for (;;) {
        int result = next(id, kind);
        if (result == 2) { puts("Market finished."); for (;;) pause(); }
        if (result != 1) { if (result < 0) sleep(3); continue; }
        const char *role = !strcmp(kind, "patch") ? "implementer" : "leader";
        printf("\r\n[Pantheon] %s session for %s\r\n", role, id);
        fflush(stdout);
        snprintf(prompt, sizeof prompt,
            "You are the monopoly %s. Read /home/agent/work/INSTRUCTIONS.md and run "
            "pantheon-inbox request %s. Handle only that request. Return after handing it in.",
            role, id);
        struct termios saved;
        int terminal = tcgetattr(STDIN_FILENO, &saved) == 0;
        char databases[] = "/tmp/codex-inbox-XXXXXX";
        const char *name = strrchr(command[0], '/');
        int codex = !strcmp(name ? name + 1 : command[0], "codex");
        if (codex && !mkdtemp(databases)) { perror("create Codex database directory"); return 1; }
        pid_t child = fork();
        if (child < 0) return 1;
        if (child == 0) {
            if (codex && setenv("CODEX_SQLITE_HOME", databases, 1) < 0) {
                perror("set Codex database directory");
                _exit(1);
            }
            execvp(command[0], command);
            perror("start role session");
            _exit(127);
        }
        for (;;) {
            int status;
            pid_t ended = waitpid(child, &status, WNOHANG);
            if (ended == child) {
                if (still_open(id) != 0) return 1; // worker recovers the claimed request
                break;
            }
            if (ended < 0 && errno != EINTR) return 1;
            if (still_open(id) == 0) {
                kill(child, SIGKILL);
                while (waitpid(child, NULL, 0) < 0 && errno == EINTR) {}
                break;
            }
            sleep(2);
        }
        if (codex) remove_databases(databases);
        if (terminal) tcsetattr(STDIN_FILENO, TCSANOW, &saved);
        fputs("\033[?1049l\033[?25h", stdout);
        fflush(stdout);
    }
}
