#ifndef KYKEON_X86_PROCESS_H
#define KYKEON_X86_PROCESS_H
#include <stdint.h>
#include <solo5.h>
#include "layout.h"
#include "rootfs.h"
#include "memfile.h"

#define PAGE PAGE_BYTES
#define USER_LIMIT (1UL << 47)
#define INTERP_BASE (USER_TEXT + (1UL << 32))
#define STACK_TOP (USER_LIMIT - PAGE)
#define STACK_SIZE (8 * 1024 * 1024)
#define CHROME "/opt/chromium/chrome"
uint64_t guest_data_limit(void);
struct memory_file *process_maps(void);
void guest_memory(uint64_t *total, uint64_t *free);
void install_guest_fault_handler(void);
void init_memory(const struct solo5_start_info *si);
int activate_process(void);
int map_elf_segment(struct disk_file file, uint64_t offset, uint64_t filesz,
                    uintptr_t va, size_t len, int writable, int executable);
uint8_t *map_segment(uintptr_t va, size_t len, int writable, int executable);
int user_range(uintptr_t address, size_t size);
int user_copy(uintptr_t address, void *bytes, size_t len, int to_user);
long console_write(uintptr_t va, size_t count);
long mmap_user(uintptr_t hint, size_t len, unsigned prot, unsigned flags,
               const struct disk_file *file, struct memory_file *ram, int read_only, uint64_t offset);
uintptr_t shared_futex_key(uintptr_t address);
long advise(uintptr_t address, size_t len, unsigned advice);
long protect(uintptr_t address, size_t len, unsigned prot);
long unmap(uintptr_t address, size_t len);
extern int trace_syscalls;
void guest_log(const char *s);
void log_number(uint64_t value);
int string_equal(const char *a, const char *b);
int random_word_pair(uint8_t *p);
#endif
