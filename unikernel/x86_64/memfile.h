#ifndef KYKEON_X86_MEMFILE_H
#define KYKEON_X86_MEMFILE_H
#include <stddef.h>
#include <stdint.h>

struct memory_file;
struct memory_file *memfile_new(int allow_seals);
unsigned memfile_seals(const struct memory_file *f);
int memfile_add_seals(struct memory_file *f, unsigned seals);
unsigned frame_references(void *page);
void memfile_get(struct memory_file *f);
void memfile_put(struct memory_file *f);
size_t memfile_size(const struct memory_file *f);
int memfile_resize(struct memory_file *f, size_t size);
int memfile_write_page(struct memory_file *f, uint64_t end, uint8_t **page);
void *memfile_page(struct memory_file *f, uint64_t page_index);
void *alloc_frame(void);
void retain_frame(void *page);
void release_frame(void *page);
#endif
