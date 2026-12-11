#include "process.h"
#include "memfile.h"

/* Sparse groups of physical pages. The file and each shared PTE own a
 * reference separately, so closing the last descriptor leaves mappings live. */
struct group {
    struct group *next;
    uint64_t number;
    void *page[510];
};
_Static_assert(sizeof(struct group) == PAGE, "frame group size");
struct memory_file {
    unsigned references, seals;
    size_t size;
    struct group *pages;
};

struct memory_file *memfile_new(int allow_seals)
{
    struct memory_file *f = alloc_frame();
    if (f) { f->references = 1; f->seals = allow_seals ? 0 : 1; }
    return f;
}
unsigned memfile_seals(const struct memory_file *f) { return f->seals; }
int memfile_add_seals(struct memory_file *f, unsigned seals)
{
    if (seals & ~31u) return -22;
    if (f->seals & 1) return -1;
    if ((seals & 8) && !(f->seals & 8)) {
        for (struct group *g = f->pages; g; g = g->next)
            for (unsigned i = 0; i < 510; ++i)
                if (g->page[i] && frame_references(g->page[i]) > 1) return -16;
    }
    f->seals |= seals;
    return 0;
}
void memfile_get(struct memory_file *f) { ++f->references; }
void memfile_put(struct memory_file *f)
{
    if (--f->references) return;
    while (f->pages) {
        struct group *g = f->pages;
        f->pages = g->next;
        for (unsigned i = 0; i < 510; ++i) if (g->page[i]) release_frame(g->page[i]);
        release_frame(g);
    }
    release_frame(f);
}
size_t memfile_size(const struct memory_file *f) { return f->size; }
int memfile_resize(struct memory_file *f, size_t size)
{
    /* Truncating live aliases requires SIGBUS beyond the new end. */
    if (size < f->size) {
        if (f->seals & 2) return -1;
        for (struct group *g = f->pages; g; g = g->next)
            for (unsigned i = 0; i < 510; ++i)
                if ((g->number * 510 + i + 1) * PAGE > size && g->page[i] &&
                    frame_references(g->page[i]) > 1) return -95;
        for (struct group *g = f->pages; g; g = g->next) {
            for (unsigned i = 0; i < 510; ++i) {
                uint64_t start = (g->number * 510 + i) * PAGE;
                uint8_t *page = g->page[i];
                if (!page || start + PAGE <= size) continue;
                if (start >= size) {
                    release_frame(page);
                    g->page[i] = 0;
                } else {
                    for (size_t j = size-start; j < PAGE; ++j) page[j] = 0;
                }
            }
        }
    }
    if (size > f->size && (f->seals & 4)) return -1;
    if (size > INT64_MAX) return -22;
    f->size = size;
    return 0;
}
void *memfile_page(struct memory_file *f, uint64_t index)
{
    if (!f->size || index > (f->size - 1) / PAGE) return 0;
    struct group *g = f->pages;
    while (g && g->number != index / 510) g = g->next;
    if (!g) {
        g = alloc_frame();
        if (!g) return 0;
        g->number = index / 510;
        g->next = f->pages;
        f->pages = g;
    }
    void **p = &g->page[index % 510];
    if (!*p) *p = alloc_frame();
    return *p;
}

int memfile_write_page(struct memory_file *f, uint64_t end, uint8_t **page)
{
    size_t old = f->size;
    if (end > old) {
        int error = memfile_resize(f, end);
        if (error) return error;
    }
    *page = memfile_page(f, (end-1)/PAGE);
    if (*page) return 0;
    f->size = old;
    return -12;
}
