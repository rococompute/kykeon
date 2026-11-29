/* Guest executable entrypoints for the real, pinned JavaScript tool CLIs. */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

extern char **environ;

int main(int argc, char **argv) {
    const char *name = strrchr(argv[0], '/');
    name = name ? name + 1 : argv[0];
    const struct { const char *name, *script; } tools[] = {
        {"npm", "/opt/kykeon/node/lib/node_modules/npm/bin/npm-cli.js"},
        {"npx", "/opt/kykeon/node/lib/node_modules/npm/bin/npx-cli.js"},
        {"next", "/home/agent/node_modules/next/dist/bin/next"},
        {"tsc", "/home/agent/node_modules/typescript/bin/tsc"},
        {"tsserver", "/home/agent/node_modules/typescript/bin/tsserver"},
    };
    const char *script = NULL;
    for (size_t i = 0; i < sizeof tools / sizeof tools[0]; i++)
        if (strcmp(name, tools[i].name) == 0) script = tools[i].script;
    if (!script) { fprintf(stderr, "Unknown Node tool: %s\n", name); return 127; }
    char **arguments = calloc((size_t)argc + 2, sizeof *arguments);
    if (!arguments) { perror("Node tool arguments"); return 1; }
    arguments[0] = "/opt/kykeon/node/bin/node";
    arguments[1] = (char *)script;
    for (int i = 1; i < argc; i++) arguments[i + 1] = argv[i];
    execve(arguments[0], arguments, environ);
    int error = errno;
    perror("Node tool execve");
    free(arguments);
    return error == ENOENT ? 127 : 126;
}
