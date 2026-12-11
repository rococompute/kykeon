#include <stdint.h>
extern void guest_page_fault(void);
uintptr_t original_page_fault;

void install_guest_fault_handler(void)
{
    struct { uint16_t limit; uintptr_t base; } __attribute__((packed)) idt;
    struct gate { uint16_t low, cs; uint8_t ist, type; uint16_t middle; uint32_t high, reserved; };
    __asm__ volatile("sidt %0" : "=m"(idt));
    volatile struct gate *pf=(struct gate *)idt.base+14;
    original_page_fault=pf->low | ((uintptr_t)pf->middle<<16) | ((uintptr_t)pf->high<<32);
    uintptr_t entry=(uintptr_t)guest_page_fault;
    pf->low=entry;
    pf->middle=entry>>16;
    pf->high=entry>>32;
}
