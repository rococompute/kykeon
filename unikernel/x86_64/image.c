/* Native bring-up image. Run only the build-time fixture on a single HVT CPU. */
#include <solo5.h>
#include <stdint.h>
#include "layout.h"

#define PAGE __attribute__((aligned(PAGE_BYTES)))
#define PRESENT 1
#define WRITABLE 2
#define USER 4
#define NX (UINT64_C(1) << 63)
static uint64_t root[512] PAGE;
static uint64_t pdpt[512] PAGE, directory[512] PAGE, table[512] PAGE;
static uint8_t text[PAGE_BYTES] PAGE, stack[PAGE_BYTES] PAGE;
extern const uint8_t _binary_fixture_bin_start[], _binary_fixture_bin_end[];
static int contains(uintptr_t base, uintptr_t address, size_t length)
{
    return address >= base && address - base <= PAGE_BYTES &&
           length <= PAGE_BYTES - (address - base);
}

long linux_dispatch(uint64_t number, int fd, uintptr_t address, size_t count)
{
    if (number != 1) return -38; /* ENOSYS */
    if (fd != 1 && fd != 2) return -9; /* EBADF */
    if (count == 0) return 0;
    const uint8_t *buffer;
    if (contains(USER_TEXT, address, count)) buffer = text + (address - USER_TEXT);
    else if (contains(USER_STACK, address, count)) buffer = stack + (address - USER_STACK);
    else return -14; /* EFAULT */
    solo5_console_write((const char *)buffer, count);
    return (long)count;
}

int solo5_app_main(const struct solo5_start_info *si)
{
    (void)si;
    size_t size = (uintptr_t)_binary_fixture_bin_end - (uintptr_t)_binary_fixture_bin_start;
    if (!size || size > PAGE_BYTES) return 1;
    for (size_t i = 0; i < size; i++) text[i] = _binary_fixture_bin_start[i];
    table[0] = (uintptr_t)text | PRESENT | USER;
    table[2] = (uintptr_t)stack | PRESENT | USER | WRITABLE | NX;
    directory[0] = (uintptr_t)table | PRESENT | USER | WRITABLE;
    pdpt[0] = (uintptr_t)directory | PRESENT | USER | WRITABLE;
    root[USER_TEXT >> 39] = (uintptr_t)pdpt | PRESENT | USER | WRITABLE;
    if (activate_user_root(root)) return 1;
    return enter_user(USER_TEXT, USER_STACK + PAGE_BYTES);
}
