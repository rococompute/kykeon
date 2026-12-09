/* Emit the Darwin Prime archive metadata walk. Frame lengths are big-endian;
 * bit 31 identifies complete, NUL-terminated paths for the ELF inventory.
 * A zero tag ends a successful walk. The caller discards incomplete output. */
#include <errno.h>
#include <fts.h>
#include <libkern/OSByteOrder.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

struct frame {
    uint32_t size;
    uint32_t kind;
    unsigned char data[32768];
};

static struct frame metadata;
static struct frame inventory;

static void flush_frame(struct frame *frame)
{
    if (!frame->size)
        return;
    uint32_t tag = OSSwapHostToBigInt32(frame->size | (frame->kind << 31));
    if (fwrite(&tag, sizeof(tag), 1, stdout) != 1 ||
        fwrite(frame->data, 1, frame->size, stdout) != frame->size)
        exit(1);
    frame->size = 0;
}

static void append(struct frame *frame, const void *data, size_t length)
{
    if (length > sizeof(frame->data))
        exit(1);
    if (frame->size + length > sizeof(frame->data))
        flush_frame(frame);
    memcpy(frame->data + frame->size, data, length);
    frame->size += length;
}

static int compare_names(const FTSENT **a, const FTSENT **b)
{
    return strcmp((*a)->fts_name, (*b)->fts_name);
}

static int64_t nanoseconds(struct timespec stamp)
{
    int64_t result;
    if (__builtin_mul_overflow(stamp.tv_sec, INT64_C(1000000000), &result) ||
        __builtin_add_overflow(result, stamp.tv_nsec, &result))
        exit(1);
    return result;
}

int main(int argc, char **argv)
{
    if (argc != 2)
        return 1;
    char *paths[] = {argv[1], NULL};
    FTS *tree = fts_open(paths, FTS_LOGICAL | FTS_NOCHDIR, compare_names);
    if (!tree)
        return 1;
    inventory.kind = 1;
    size_t root_length = strlen(argv[1]);
    FTSENT *entry;
    while ((errno = 0, entry = fts_read(tree))) {
        if (entry->fts_info == FTS_DP) {
            append(&metadata, "", 1);
            continue;
        }
        if (entry->fts_info == FTS_DC || entry->fts_info == FTS_DNR ||
            entry->fts_info == FTS_ERR || entry->fts_info == FTS_NS ||
            entry->fts_info == FTS_SLNONE)
            return 1;
        const char *name = entry->fts_level ? entry->fts_name : ".";
        /* Leave non-ASCII filename ordering to the portable implementation. */
        for (const unsigned char *p = (const unsigned char *)name; *p; ++p)
            if (*p >= 128)
                return 1;
        const struct stat *s = entry->fts_statp;
        if (s->st_dev < 0 || s->st_size < 0)
            return 1;
        uint64_t fields[] = {s->st_dev, s->st_ino, s->st_mode, s->st_size,
                             nanoseconds(s->st_mtimespec), nanoseconds(s->st_ctimespec)};
        for (size_t i = 0; i < sizeof(fields) / sizeof(fields[0]); ++i)
            fields[i] = OSSwapHostToBigInt64(fields[i]);
        append(&metadata, name, strlen(name) + 1);
        append(&metadata, fields, sizeof(fields));

        /* Directory symlinks contribute to the fingerprint but their children
         * are excluded from ELF discovery, as in the Python walk. */
        entry->fts_number = entry->fts_level ? entry->fts_parent->fts_number : 0;
        if (entry->fts_info == FTS_D && entry->fts_level) {
            struct stat link;
            if (lstat(entry->fts_accpath, &link))
                return 1;
            if (S_ISLNK(link.st_mode))
                entry->fts_number = 1;
        }
        if (S_ISREG(s->st_mode) && !entry->fts_number) {
            const char *relative = entry->fts_path + root_length;
            append(&inventory, relative, strlen(relative) + 1);
        }
    }
    if (errno || fts_close(tree))
        return 1;
    flush_frame(&metadata);
    flush_frame(&inventory);
    uint32_t end = 0;
    return fwrite(&end, sizeof(end), 1, stdout) != 1 || fflush(stdout) == EOF;
}
