/* A dedicated PML4 slot, above the HVT identity mapping. */
#define USER_TEXT  0x8000000000
#define USER_STACK 0x8000002000
#define PAGE_BYTES 4096
#define USER_DS    0x2b
#define USER_CS    0x33

#ifndef __ASSEMBLER__
int activate_user_root(uint64_t *root);
int enter_user(uintptr_t entry, uintptr_t sp);
#endif
