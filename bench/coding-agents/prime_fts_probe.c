/* Darwin benchmark helper. stdout is the archive fingerprint byte stream.
 * stderr carries the ordered NUL-delimited guest paths of regular files.
 * Discard both streams on failure and use the portable Python traversal. */
#include <fts.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <stdint.h>
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <libkern/OSByteOrder.h>

static int order(const FTSENT **a, const FTSENT **b) {
    return strcmp((*a)->fts_name, (*b)->fts_name);
}

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    char *paths[] = { argv[1], NULL };
    FTS *tree = fts_open(paths, FTS_LOGICAL | FTS_NOCHDIR, order);
    if (!tree) return 1;
    setvbuf(stderr, NULL, _IOFBF, 65536);
    size_t root_len = strlen(argv[1]);
    FTSENT *e;
    while ((errno = 0, e = fts_read(tree))) {
        if (e->fts_info == FTS_DP) { putchar(0); continue; }
        if (e->fts_info == FTS_DC || e->fts_info == FTS_DNR || e->fts_info == FTS_ERR ||
            e->fts_info == FTS_NS || e->fts_info == FTS_SLNONE) return 1;
        const char *name = e->fts_level ? e->fts_name : ".";
        for (const unsigned char *p = (const unsigned char *)name; *p; ++p)
            if (*p >= 128) return 1;  /* defer non-ASCII collation to Python */
        const struct stat *s = e->fts_statp;
        uint64_t fields[] = {s->st_dev, s->st_ino, s->st_mode, s->st_size,
            (uint64_t)s->st_mtimespec.tv_sec * 1000000000 + s->st_mtimespec.tv_nsec,
            (uint64_t)s->st_ctimespec.tv_sec * 1000000000 + s->st_ctimespec.tv_nsec};
        for (int i = 0; i < 6; ++i) fields[i] = OSSwapHostToBigInt64(fields[i]);
        fwrite(name, 1, strlen(name)+1, stdout);
        fwrite(fields, sizeof(fields), 1, stdout);
        e->fts_number = e->fts_level ? e->fts_parent->fts_number : 0;
        if (e->fts_info == FTS_D && e->fts_level) {
            struct stat ls;
            if (lstat(e->fts_accpath, &ls)) return 1;
            if (S_ISLNK(ls.st_mode)) e->fts_number = 1;
        }
        if (S_ISREG(s->st_mode) && !e->fts_number) {
            const char *rel = e->fts_path + root_len;
            fwrite(rel, 1, strlen(rel)+1, stderr);
        }
    }
    if (errno || fts_close(tree) || fflush(stdout) || fflush(stderr)) return 1;
    return 0;
}
