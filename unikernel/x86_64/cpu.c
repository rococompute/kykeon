#include <stdint.h>
#include "layout.h"

#define EFER 0xc0000080u
#define STAR 0xc0000081u
#define LSTAR 0xc0000082u
#define FMASK 0xc0000084u

static uint64_t gdt[7];
struct descriptor { uint16_t limit; uintptr_t address; } __attribute__((packed));
extern void linux_syscall_entry(void);

static uint64_t read_msr(uint32_t index)
{
    uint32_t lo, hi;
    __asm__ volatile("rdmsr" : "=a"(lo), "=d"(hi) : "c"(index));
    return ((uint64_t)hi << 32) | lo;
}

static void write_msr(uint32_t index, uint64_t value)
{
    __asm__ volatile("wrmsr" :: "a"((uint32_t)value), "d"((uint32_t)(value >> 32)),
                     "c"(index) : "memory");
}

int activate_user_root(uint64_t *root)
{
    uintptr_t cr3;
    struct descriptor old;
    __asm__ volatile("mov %%cr3,%0" : "=r"(cr3));
    __asm__ volatile("sgdt %0" : "=m"(old));
    /* Solo5 HVT leaves the bootstrap tables unmapped. Reuse its supervisor
     * PDPT by physical address in our private root (hvt_cpu_x86_64.h). */
#ifdef KYKEON_VIRTIO
    root[0] = ((const uint64_t *)cr3)[0];
    if (!(root[0] & 1) || (root[0] & 4)) return 1;
#else
    if (cr3 != 0x2000) return 1;
    if (!root[0]) root[0] = 0x3000 | 3;
#endif
    /* Preserve the HVT code/data and two-slot TSS descriptors. Only the
     * fixture's new branch of the identity-mapped page tables is user visible. */
    if (old.limit + 1u != 5 * sizeof(uint64_t)) return 1;
    for (unsigned i = 0; i < 5; i++) gdt[i] = ((const uint64_t *)old.address)[i];
    gdt[USER_DS >> 3] = UINT64_C(0x00cff3000000ffff);
    gdt[USER_CS >> 3] = UINT64_C(0x00affb000000ffff);
    struct descriptor extended = { sizeof(gdt) - 1, (uintptr_t)gdt };
    __asm__ volatile("lgdt %0" :: "m"(extended) : "memory");
    uint64_t efer = read_msr(EFER);
    write_msr(EFER, efer | 1 | (1u << 11)); /* syscall enable, NX enable */
    __asm__ volatile("mov %0,%%cr3" :: "r"((uintptr_t)root) : "memory");
    /* HVT kernel CS=8 and SS=16. IRET supplies the user selectors. */
    write_msr(STAR, UINT64_C(8) << 32);
    write_msr(LSTAR, (uintptr_t)linux_syscall_entry);
    write_msr(FMASK, 0x47700); /* Clear TF, IF, DF, IOPL, NT and AC. */
    return 0;
}
